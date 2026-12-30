class_name RaceWorld
extends RefCounted

## Top-level deterministic pure-simulation world for SuperKidsKarts.
## Owns 1-4 karts (Human / AI / Remote), active TrackData, knockable cones,
## PowerupSystem, AIDrivers, ordered anti-cheat checkpoints, debounced wrong-way
## detection, standings, family catch-up, SFX/VFX event queue, and compact binary
## LAN snapshot pack/apply.
##
## 100% pure RefCounted GDScript with zero SceneTree / Node dependencies.

var track: TrackData = TrackData.create("backyard_oval")
var karts: Array[KartPhysics.KartState] = []
var ai_drivers: Dictionary = {}  # int kart_id -> AIDriver
var cones: Array[KartPhysics.ConeState] = []
var powerups: PowerupSystem = PowerupSystem.new()

var race_state: SimConstants.RaceState = SimConstants.RaceState.FREE_DRIVE
var governor_index: int = SimConstants.DEFAULT_GOVERNOR
var target_laps: int = SimConstants.DEFAULT_LAPS
var family_catchup_enabled: bool = false
var kid_boost_kart_id: int = -1
var checkpoints_enabled: bool = true
var wrong_way_enabled: bool = true
var match_epoch: int = 0

var sim_tick: int = 0
var race_elapsed: float = 0.0
var countdown_timer: float = 0.0
var last_countdown_digit: int = 0
var camera_forward_2d: Vector2 = Vector2(0.0, 1.0)

var events: Array[Dictionary] = []

const KART_BUMP_SFX_COOLDOWN_SEC: float = 0.25
var _bump_sfx_cooldowns: Dictionary = {}  # int pair_key -> float remaining seconds

var _last_setup_track_id: String = "backyard_oval"
var _last_setup_configs: Array[Dictionary] = []
var _last_setup_mode: SimConstants.RaceState = SimConstants.RaceState.FREE_DRIVE
var _last_setup_laps: int = SimConstants.DEFAULT_LAPS


func _init() -> void:
	setup_free_drive("backyard_oval", 1)


## Configure a new race, free-drive, or tutorial session on any of the 4 tracks.
## kart_configs: Array of Dictionaries, each with optional keys:
##   "name": String, "control_type": SimConstants.ControlType, "palette_index": int
func setup_race(
	track_id: String,
	kart_configs: Array[Dictionary],
	mode: SimConstants.RaceState = SimConstants.RaceState.COUNTDOWN,
	laps: int = SimConstants.DEFAULT_LAPS
) -> void:
	_last_setup_track_id = track_id
	_last_setup_configs = kart_configs.duplicate(true)
	_last_setup_mode = mode
	_last_setup_laps = maxi(laps, 1)

	track = TrackData.create(track_id)
	target_laps = maxi(laps, 1)
	race_state = mode
	sim_tick = 0
	race_elapsed = 0.0
	events.clear()

	# Open garage bay automatically in Free Drive and Tutorial modes
	var open_garage: bool = (mode == SimConstants.RaceState.FREE_DRIVE or mode == SimConstants.RaceState.TUTORIAL)
	track.set_garage_bay_open(open_garage)

	if mode == SimConstants.RaceState.COUNTDOWN:
		countdown_timer = SimConstants.COUNTDOWN_DURATION
		last_countdown_digit = int(ceil(countdown_timer)) + 1
	else:
		countdown_timer = 0.0
		last_countdown_digit = 0

	var grid: Array[TrackData.SpawnTransform] = track.get_start_grid()
	karts.clear()
	ai_drivers.clear()

	var count: int = clampi(kart_configs.size(), 1, SimConstants.MAX_KARTS)
	var ai_buddy_idx: int = 0
	for i: int in range(count):
		var cfg: Dictionary = kart_configs[i]
		var ctrl_type: SimConstants.ControlType = int(cfg.get("control_type", SimConstants.ControlType.HUMAN)) as SimConstants.ControlType
		var palette_idx: int = int(cfg.get("palette_index", i))
		var default_name: String
		if ctrl_type == SimConstants.ControlType.AI:
			default_name = SimConstants.AI_BUDDY_NAMES[posmod(ai_buddy_idx, SimConstants.AI_BUDDY_NAMES.size())]
		else:
			default_name = "Player %d" % (i + 1)

		var k := KartPhysics.KartState.new()
		k.kart_id = i
		k.control_type = ctrl_type
		k.palette_index = posmod(palette_idx, 4)
		k.display_name = String(cfg.get("name", default_name))

		var spawn: TrackData.SpawnTransform = grid[mini(i, grid.size() - 1)]
		var proj: TrackData.ProjectionResult = track.project_point(spawn.pos)
		k.reset_at(spawn.pos, spawn.yaw, proj.s)
		k.track_progress = proj.progress
		k.total_race_progress = _compute_total_progress(k)
		k.orientation = KartPhysics.classify_orientation(k.forward_2d(), camera_forward_2d)
		karts.append(k)

		if ctrl_type == SimConstants.ControlType.AI:
			ai_drivers[i] = AIDriver.new(i, ai_buddy_idx, k.display_name)
			ai_buddy_idx += 1

	# Populate cones from track defaults
	set_cones(track.get_cones())

	# Populate gift-star item pads, gold coins, & gate boost pads in tutorial mode
	powerups.setup_from_track(track)
	powerups.enabled = (mode != SimConstants.RaceState.TUTORIAL)
	powerups.boost_pads_enabled = (mode != SimConstants.RaceState.TUTORIAL)
	powerups.coins_enabled = (mode != SimConstants.RaceState.TUTORIAL)
	checkpoints_enabled = true
	wrong_way_enabled = true
	kid_boost_kart_id = -1
	_bump_sfx_cooldowns.clear()

	_update_standings()


## Convenience setup for a standard race (human_count + ai_count <= 4).
func setup_quick_race(
	track_id: String = "backyard_oval",
	human_count: int = 1,
	ai_count: int = 2,
	laps: int = SimConstants.DEFAULT_LAPS,
	start_countdown: bool = true
) -> void:
	var cfgs: Array[Dictionary] = []
	var h_clamped: int = clampi(human_count, 0, SimConstants.MAX_KARTS)
	var a_clamped: int = clampi(ai_count, 0, SimConstants.MAX_KARTS - h_clamped)
	if h_clamped == 0 and a_clamped == 0:
		h_clamped = 1
	for h: int in range(h_clamped):
		cfgs.append({
			"name": "Player %d" % (h + 1),
			"control_type": SimConstants.ControlType.HUMAN,
			"palette_index": h,
		})
	for a: int in range(a_clamped):
		cfgs.append({
			"name": SimConstants.AI_BUDDY_NAMES[posmod(a, SimConstants.AI_BUDDY_NAMES.size())],
			"control_type": SimConstants.ControlType.AI,
			"palette_index": h_clamped + a,
		})
	var mode: SimConstants.RaceState = SimConstants.RaceState.COUNTDOWN if start_countdown else SimConstants.RaceState.RACING
	setup_race(track_id, cfgs, mode, laps)


func setup_free_drive(track_id: String = "backyard_oval", human_count: int = 1) -> void:
	var cfgs: Array[Dictionary] = []
	var count: int = clampi(human_count, 1, SimConstants.MAX_KARTS)
	for i: int in range(count):
		cfgs.append({
			"name": "Player %d" % (i + 1),
			"control_type": SimConstants.ControlType.HUMAN,
			"palette_index": i,
		})
	setup_race(track_id, cfgs, SimConstants.RaceState.FREE_DRIVE, 99)


func setup_tutorial(track_id: String = "backyard_oval") -> void:
	var cfgs: Array[Dictionary] = [{
		"name": "Student",
		"control_type": SimConstants.ControlType.HUMAN,
		"palette_index": 0,
	}]
	setup_race(track_id, cfgs, SimConstants.RaceState.TUTORIAL, 3)


func reset_race() -> void:
	if _last_setup_configs.is_empty():
		setup_free_drive("backyard_oval", 1)
	else:
		setup_race(_last_setup_track_id, _last_setup_configs, _last_setup_mode, _last_setup_laps)


## Replace all cones on the track (used by Lesson 5 custom 5-cone slalom).
func set_cones(positions: Array[Vector2]) -> void:
	cones.clear()
	for i: int in range(positions.size()):
		var c := KartPhysics.ConeState.new()
		c.cone_id = i
		c.home_pos = positions[i]
		c.pos = positions[i]
		cones.append(c)


func reset_cones() -> void:
	for c: KartPhysics.ConeState in cones:
		c.reset()


func set_governor(index: int) -> void:
	governor_index = clampi(index, 0, SimConstants.GOVERNOR_COUNT - 1)


func cycle_governor() -> void:
	governor_index = (governor_index + 1) % SimConstants.GOVERNOR_COUNT


func set_family_catchup(is_enabled: bool) -> void:
	family_catchup_enabled = is_enabled


func set_kid_boost_kart(kart_id: int) -> void:
	kid_boost_kart_id = kart_id if kart_id >= 0 else -1


func set_garage_bay_open(is_open: bool) -> void:
	if track != null:
		track.set_garage_bay_open(is_open)


func set_camera_forward_2d(fwd: Vector2) -> void:
	if fwd.length_squared() > 0.0001:
		camera_forward_2d = fwd.normalized()


func get_kart(kart_id: int) -> KartPhysics.KartState:
	for k: KartPhysics.KartState in karts:
		if k.kart_id == kart_id:
			return k
	return null


func get_ai_driver(kart_id: int) -> AIDriver:
	if ai_drivers.has(kart_id):
		return ai_drivers[kart_id] as AIDriver
	return null


## Place a kart cleanly back onto the centreline near its current track_s (for 'R' reset).
func reset_kart_to_track(kart_id: int) -> void:
	var k: KartPhysics.KartState = get_kart(kart_id)
	if k == null or track == null:
		return
	var samp: TrackData.SplineSample = track.sample_point(k.track_s)
	k.pos = samp.pos
	k.yaw = atan2(samp.tangent.y, samp.tangent.x)
	k.speed = 0.0
	k.steer_angle = 0.0
	k.bounce_vel = Vector2.ZERO
	k.lateral_vel = Vector2.ZERO
	k.wrong_way_timer = 0.0
	k.is_wrong_way = false
	k.orientation = KartPhysics.classify_orientation(k.forward_2d(), camera_forward_2d)


## Return karts sorted 1st..Nth by race finish order then total_race_progress.
func get_standings() -> Array[KartPhysics.KartState]:
	var ordered: Array[KartPhysics.KartState] = karts.duplicate()
	ordered.sort_custom(func(a: KartPhysics.KartState, b: KartPhysics.KartState) -> bool:
		if a.finished and b.finished:
			if absf(a.finish_time - b.finish_time) > 0.0001:
				return a.finish_time < b.finish_time
			return a.kart_id < b.kart_id
		if a.finished != b.finished:
			return a.finished
		if absf(a.total_race_progress - b.total_race_progress) > 0.0001:
			return a.total_race_progress > b.total_race_progress
		return a.kart_id < b.kart_id
	)
	return ordered


## Consume and clear queued SFX/VFX events (primary method).
func consume_events() -> Array[Dictionary]:
	var out: Array[Dictionary] = events.duplicate(true)
	events.clear()
	return out


## Alias matching SoundSynth.consume_sim_events(race_world.drain_events()).
func drain_events() -> Array[Dictionary]:
	return consume_events()


func peek_events() -> Array[Dictionary]:
	return events.duplicate(true)


func clear_events() -> void:
	events.clear()


## Advance entire simulation by one fixed step (default 1/60 s).
## inputs_by_kart_id maps int kart_id -> KartPhysics.KartInput, T12Input.ControlFrame, or Dictionary.
func step(inputs_by_kart_id: Dictionary = {}, dt: float = SimConstants.FIXED_DT) -> void:
	sim_tick += 1

	# 1. Countdown state: hold karts on grid and emit 3-2-1-GO audio/VFX cues
	if race_state == SimConstants.RaceState.COUNTDOWN:
		countdown_timer = maxf(0.0, countdown_timer - dt)
		var curr_digit: int = int(ceil(countdown_timer))
		if curr_digit > 0 and curr_digit < last_countdown_digit:
			last_countdown_digit = curr_digit
			events.append({
				"tick": sim_tick,
				"kind": "countdown_beep",
				"kart_id": -1,
				"pos": Vector2.ZERO,
				"vfx": "countdown_tick",
				"extra": {"countdown_num": curr_digit},
			})

		# Allow steering wheel wiggle on start grid without moving
		for k: KartPhysics.KartState in karts:
			var inp: KartPhysics.KartInput = _resolve_input_for_kart(k, inputs_by_kart_id)
			var target_d: float = clampf(inp.steer, -1.0, 1.0) * SimConstants.MAX_STEER_RAD
			k.steer_angle = move_toward(k.steer_angle, target_d, SimConstants.SERVO_SLEW_RATE * dt)
			k.last_steer_input = inp.steer
			k.last_throttle = inp.throttle
			k.orientation = KartPhysics.classify_orientation(k.forward_2d(), camera_forward_2d)

		if countdown_timer <= 0.0:
			race_state = SimConstants.RaceState.RACING
			events.append({
				"tick": sim_tick,
				"kind": "countdown_go",
				"kart_id": -1,
				"pos": Vector2.ZERO,
				"vfx": "countdown_go",
				"extra": {"countdown_num": 0},
			})
		return

	# 2. Active driving states (RACING, FREE_DRIVE, TUTORIAL, FINISHED)
	if race_state == SimConstants.RaceState.RACING:
		race_elapsed += dt

	# Tick down per-pair kart bump SFX cooldowns
	if not _bump_sfx_cooldowns.is_empty():
		var expired_pairs: Array[int] = []
		for pair_key: Variant in _bump_sfx_cooldowns.keys():
			var rem: float = float(_bump_sfx_cooldowns[pair_key]) - dt
			if rem <= 0.0:
				expired_pairs.append(int(pair_key))
			else:
				_bump_sfx_cooldowns[pair_key] = rem
		for pk_id: int in expired_pairs:
			_bump_sfx_cooldowns.erase(pk_id)

	# Determine leading player progress for Family Catch-Up toggle (+8% for trailing human/remote players)
	var player_count: int = 0
	var lead_player_prog: float = -INF
	for k: KartPhysics.KartState in karts:
		if SimConstants.is_player_controlled(k.control_type):
			player_count += 1
			if k.total_race_progress > lead_player_prog:
				lead_player_prog = k.total_race_progress

	# 3. Record pre-step positions and step each kart's Ackermann kinematics + soft borders
	var n_karts: int = karts.size()
	var prev_positions: Array[Vector2] = []
	prev_positions.resize(n_karts)

	for idx: int in range(n_karts):
		var k: KartPhysics.KartState = karts[idx]
		var inp: KartPhysics.KartInput
		var speed_scale: float = 1.0

		if k.finished and race_state != SimConstants.RaceState.FREE_DRIVE and race_state != SimConstants.RaceState.TUTORIAL:
			# Gentle victory cruise on auto-pilot after finishing
			var cruise_ai: AIDriver = ai_drivers.get(k.kart_id, null) as AIDriver
			if cruise_ai == null:
				cruise_ai = AIDriver.new(k.kart_id, k.kart_id, k.display_name)
				ai_drivers[k.kart_id] = cruise_ai
			inp = cruise_ai.compute_input(k, track, powerups, karts, dt)
			inp.powerup_pressed = false
			speed_scale = 0.55
		elif k.control_type == SimConstants.ControlType.AI:
			var ai: AIDriver = ai_drivers.get(k.kart_id, null) as AIDriver
			if ai == null:
				ai = AIDriver.new(k.kart_id, k.kart_id, k.display_name)
				ai_drivers[k.kart_id] = ai
			inp = ai.compute_input(k, track, powerups, karts, dt)
			speed_scale = ai.compute_rubberband_scale(k, karts, track) * ai.base_skill
		else:
			inp = _resolve_input_for_kart(k, inputs_by_kart_id)
			if inp.reset_pressed:
				reset_kart_to_track(k.kart_id)
			if family_catchup_enabled and player_count >= 2 and track != null:
				var behind_m: float = (lead_player_prog - k.total_race_progress) * track.total_length
				if behind_m >= SimConstants.FAMILY_CATCHUP_MIN_GAP_M:
					speed_scale = SimConstants.FAMILY_CATCHUP_MULT

		# Optional Super Kid Boost handicap (boosts chosen kid kart & eases rivals)
		if kid_boost_kart_id >= 0 and race_state == SimConstants.RaceState.RACING and not k.finished:
			if k.kart_id == kid_boost_kart_id:
				speed_scale *= SimConstants.KID_BOOST_SPEED_MULT
				k.confetti_slow_timer = 0.0
			else:
				speed_scale *= SimConstants.KID_BOOST_RIVAL_SCALE

		# Power-up activation
		if inp.powerup_pressed and k.held_powerup != SimConstants.PowerupType.NONE:
			powerups.activate_powerup(k, karts, sim_tick, events)

		# Step Ackermann kinematics + soft foam borders
		var step_info: Dictionary = KartPhysics.step_kart(
			k,
			inp,
			track,
			governor_index,
			speed_scale,
			dt,
			camera_forward_2d
		)
		prev_positions[idx] = step_info["prev_pos"]

		if bool(step_info["wall_hit_fresh"]):
			events.append({
				"tick": sim_tick,
				"kind": "bumper_boing",
				"kart_id": k.kart_id,
				"pos": k.pos,
				"vfx": "wall_spark",
				"extra": {"impact_speed": float(step_info["wall_impact_speed"])},
			})

	# 4. Pairwise gentle elastic kart-vs-kart bump separation (BEFORE checkpoints & wrong-way)
	var displaced_karts: Dictionary = {}
	for i: int in range(n_karts):
		for j: int in range(i + 1, n_karts):
			var bump: Dictionary = KartPhysics.resolve_kart_vs_kart(karts[i], karts[j])
			if bool(bump["collided"]):
				displaced_karts[i] = true
				displaced_karts[j] = true
				var id_a: int = mini(karts[i].kart_id, karts[j].kart_id)
				var id_b: int = maxi(karts[i].kart_id, karts[j].kart_id)
				var pair_key: int = id_a * 16 + id_b
				if float(_bump_sfx_cooldowns.get(pair_key, 0.0)) <= 0.0:
					_bump_sfx_cooldowns[pair_key] = KART_BUMP_SFX_COOLDOWN_SEC
					var is_bubble: bool = bool(bump["bubble_bounce"])
					events.append({
						"tick": sim_tick,
						"kind": "bubble_pop" if is_bubble else "bumper_boing",
						"kart_id": karts[i].kart_id,
						"pos": bump["midpoint"],
						"vfx": "bubble_bounce" if is_bubble else "kart_bump",
						"extra": {"other_kart_id": karts[j].kart_id},
					})

	# Position-only soft-border re-clamp on any kart displaced by kart-vs-kart contact
	for d_idx: Variant in displaced_karts.keys():
		KartPhysics.clamp_to_soft_borders(karts[int(d_idx)], track)

	# 4b. Update spline projection, ordered anti-cheat checkpoints, wrong-way, and progress
	#     from final post-collision positions so bumps never skip gates or cause wall clipping.
	for idx: int in range(n_karts):
		var k: KartPhysics.KartState = karts[idx]
		var proj: TrackData.ProjectionResult = track.project_point_with_hint(k.pos, k.track_s)
		k.track_s = proj.s
		k.track_progress = proj.progress

		if not k.finished:
			k.lap_timer += dt
			if checkpoints_enabled:
				_update_checkpoints(k, prev_positions[idx], k.pos)
			if wrong_way_enabled:
				_update_wrong_way(k, proj, dt)
			else:
				k.wrong_way_timer = 0.0
				k.is_wrong_way = false
		else:
			k.wrong_way_timer = 0.0
			k.is_wrong_way = false

		k.total_race_progress = _compute_total_progress(k)

	# 5. Knockable foam cones (harmless bounce & tip)
	for k: KartPhysics.KartState in karts:
		for cone: KartPhysics.ConeState in cones:
			if KartPhysics.resolve_kart_vs_cone(k, cone):
				events.append({
					"tick": sim_tick,
					"kind": "cone_boing",
					"kart_id": k.kart_id,
					"pos": cone.pos,
					"vfx": "cone_tip",
					"extra": {"cone_id": cone.cone_id},
				})
	KartPhysics.step_cones(cones, track, dt)

	# 6. Power-ups, gift stars, boost pads, confetti patches
	powerups.step(karts, track, dt, sim_tick, events)

	# 7. Update standings & race completion transition
	_update_standings()
	_check_race_finished()


func _resolve_input_for_kart(k: KartPhysics.KartState, inputs_by_kart_id: Dictionary) -> KartPhysics.KartInput:
	if not inputs_by_kart_id.has(k.kart_id):
		return KartPhysics.KartInput.new()
	var raw_in: Variant = inputs_by_kart_id[k.kart_id]
	if raw_in is KartPhysics.KartInput:
		return raw_in as KartPhysics.KartInput
	if raw_in is Dictionary:
		return KartPhysics.KartInput.from_dict(raw_in as Dictionary)
	if raw_in is Object:
		# Seamless support for T12Input.ControlFrame or any duck-typed frame object
		var obj: Object = raw_in as Object
		var inp := KartPhysics.KartInput.new()
		var v_t: Variant = obj.get("throttle")
		var v_s: Variant = obj.get("steer")
		var v_p: Variant = obj.get("powerup_pressed")
		var v_r: Variant = obj.get("reset_pressed")
		inp.throttle = float(v_t) if v_t != null else 0.0
		inp.steer = float(v_s) if v_s != null else 0.0
		inp.powerup_pressed = bool(v_p) if v_p != null else false
		inp.reset_pressed = bool(v_r) if v_r != null else false
		return inp
	return KartPhysics.KartInput.new()


func _update_checkpoints(k: KartPhysics.KartState, prev_pos: Vector2, curr_pos: Vector2) -> void:
	if track == null:
		return
	var cps: Array[TrackData.CheckpointDef] = track.get_checkpoints()
	if cps.is_empty():
		return
	var move: Vector2 = curr_pos - prev_pos
	if move.length_squared() < 0.0000001:
		return

	var expected_idx: int = clampi(k.checkpoints_cleared, 0, cps.size() - 1)
	var cp: TrackData.CheckpointDef = cps[expected_idx]

	# Directional anti-cheat: movement must travel in the gate's legal forward direction
	if move.dot(cp.forward) <= 0.0:
		return

	if not _segments_intersect_forward(prev_pos, curr_pos, cp.p_left, cp.p_right):
		return

	if cp.is_lap_line:
		k.last_lap_time = k.lap_timer
		if k.best_lap_time <= 0.0 or k.last_lap_time < k.best_lap_time:
			k.best_lap_time = k.last_lap_time
		k.lap += 1
		k.checkpoints_cleared = 0
		k.lap_timer = 0.0
		events.append({
			"tick": sim_tick,
			"kind": "lap_fanfare",
			"kart_id": k.kart_id,
			"pos": k.pos,
			"vfx": "lap_confetti",
			"extra": {"lap": k.lap, "last_lap_time": k.last_lap_time},
		})
		if race_state == SimConstants.RaceState.RACING and k.lap > target_laps:
			k.finished = true
			k.finish_time = race_elapsed
			events.append({
				"tick": sim_tick,
				"kind": "lap_fanfare",
				"kart_id": k.kart_id,
				"pos": k.pos,
				"vfx": "finish_fireworks",
				"extra": {"finish_time": k.finish_time, "race_finished_kart": true},
			})
	else:
		k.checkpoints_cleared += 1
		events.append({
			"tick": sim_tick,
			"kind": "checkpoint_ding",
			"kart_id": k.kart_id,
			"pos": cp.center,
			"vfx": "checkpoint_flash",
			"extra": {"checkpoint": k.checkpoints_cleared, "total_checkpoints": cps.size()},
		})


## Strict segment crossing check: returns true when segment a0->a1 crosses gate b0->b1
## with parameter t in (0.0, 1.0] and u in [0.0, 1.0] so exact boundary landings trigger once.
static func _segments_intersect_forward(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> bool:
	var r: Vector2 = a1 - a0
	var s: Vector2 = b1 - b0
	var denom: float = r.x * s.y - r.y * s.x
	if absf(denom) < 0.000001:
		return false
	var qp: Vector2 = b0 - a0
	var t: float = (qp.x * s.y - qp.y * s.x) / denom
	var u: float = (qp.x * r.y - qp.y * r.x) / denom
	return t > 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0


func _update_wrong_way(k: KartPhysics.KartState, proj: TrackData.ProjectionResult, dt: float) -> void:
	if proj.in_garage_bay or (track != null and track.is_garage_bay_open() and track.is_point_in_garage_bay(k.pos)):
		k.wrong_way_timer = 0.0
		k.is_wrong_way = false
		return

	var facing_dot: float = k.forward_2d().dot(proj.tangent)
	if facing_dot < SimConstants.WRONG_WAY_DOT_THRESHOLD and k.speed > SimConstants.WRONG_WAY_MIN_SPEED:
		k.wrong_way_timer += dt
		if k.wrong_way_timer >= SimConstants.WRONG_WAY_DEBOUNCE_SEC:
			k.is_wrong_way = true
	else:
		k.wrong_way_timer = maxf(0.0, k.wrong_way_timer - dt * 2.5)
		if k.wrong_way_timer < 0.15:
			k.is_wrong_way = false


func _compute_total_progress(k: KartPhysics.KartState) -> float:
	var p: float = fposmod(k.track_progress, 1.0)
	if track == null:
		return float(k.lap - 1) + p
	var cps: Array[TrackData.CheckpointDef] = track.get_checkpoints()
	var total_cps: int = cps.size()
	if total_cps <= 0:
		return float(k.lap - 1) + p

	# Anchor progress strictly to checkpoints_cleared plus clamped fractional progress
	# toward the next expected checkpoint cps[cleared], preventing rank inflation from
	# Figure-8 wrong branches or reversing past Start/Finish.
	var cleared: int = clampi(k.checkpoints_cleared, 0, total_cps - 1)
	var prev_p: float = 0.0 if cleared == 0 else cps[cleared - 1].progress
	var next_cp: TrackData.CheckpointDef = cps[cleared]
	var next_p: float = 1.0 if next_cp.is_lap_line else next_cp.progress
	var span: float = maxf(next_p - prev_p, 0.001)
	var seg_frac: float = 0.0

	if cleared == 0:
		if p <= next_p + 0.03:
			seg_frac = clampf(p / span, 0.0, 0.995)
		else:
			seg_frac = clampf((p - 1.0) / span, -0.95, -0.001)
	else:
		var rel: float = wrapf(p - prev_p, -0.5, 0.5)
		if rel >= 0.0 and rel <= span + 0.03:
			seg_frac = clampf(rel / span, 0.0, 0.995)
		else:
			seg_frac = 0.0

	return float(k.lap - 1) + prev_p + seg_frac * span


func _update_standings() -> void:
	var ordered: Array[KartPhysics.KartState] = get_standings()
	for idx: int in range(ordered.size()):
		ordered[idx].rank = idx + 1


func _check_race_finished() -> void:
	if race_state != SimConstants.RaceState.RACING:
		return
	var has_player: bool = false
	var all_players_done: bool = true
	var all_karts_done: bool = true
	for k: KartPhysics.KartState in karts:
		if not k.finished:
			all_karts_done = false
		if SimConstants.is_player_controlled(k.control_type):
			has_player = true
			if not k.finished:
				all_players_done = false

	if (has_player and all_players_done) or (not has_player and all_karts_done):
		race_state = SimConstants.RaceState.FINISHED


# ==============================================================================
# Compact Binary LAN Snapshot v2 Serialization (32 bytes/kart, < 200 bytes total)
# ==============================================================================

## Serialize complete authoritative race state into a compact little-endian PackedByteArray.
func pack_snapshot() -> PackedByteArray:
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false

	var track_idx: int = maxi(TrackData.TRACK_IDS.find(track.track_id), 0)
	var cd_ms: int = clampi(int(round(countdown_timer * 1000.0)), 0, 65535)
	var elapsed_cs: int = clampi(int(round(race_elapsed * 100.0)), 0, 65535)

	# Header (16 bytes)
	sp.put_u16(SimConstants.SNAPSHOT_MAGIC)
	sp.put_u8(SimConstants.SNAPSHOT_VERSION)
	sp.put_u8(match_epoch & 0xFF)
	sp.put_u32(sim_tick)
	sp.put_u8(int(race_state))
	sp.put_u8(governor_index)
	sp.put_u8(track_idx)
	sp.put_u16(cd_ms)
	sp.put_u16(elapsed_cs)
	sp.put_u8(karts.size())

	# Per-kart compact record (32 bytes each)
	for k: KartPhysics.KartState in karts:
		sp.put_u8(k.kart_id)
		sp.put_16(clampi(int(round(k.pos.x * 100.0)), -32768, 32767))
		sp.put_16(clampi(int(round(k.pos.y * 100.0)), -32768, 32767))
		sp.put_16(clampi(int(round(k.yaw * 10000.0)), -32768, 32767))
		sp.put_16(clampi(int(round(k.speed * 100.0)), -32768, 32767))
		sp.put_16(clampi(int(round(k.steer_angle * 10000.0)), -32768, 32767))
		sp.put_u8(clampi(k.lap, 0, 255))
		sp.put_u8(clampi(k.checkpoints_cleared, 0, 255))
		sp.put_u8(clampi(k.rank, 1, 255))
		sp.put_u8(int(k.held_powerup))

		var flags: int = 0
		if k.finished:
			flags |= 1 << 0
		if k.braking:
			flags |= 1 << 1
		if k.is_wrong_way:
			flags |= 1 << 2
		if k.bubble_timer > 0.0:
			flags |= 1 << 3
		if k.turbo_timer > 0.0:
			flags |= 1 << 4
		if k.confetti_slow_timer > 0.0:
			flags |= 1 << 5
		if k.magnet_timer > 0.0:
			flags |= 1 << 6
		if k.boost_pad_timer > 0.0:
			flags |= 1 << 7
		sp.put_u8(flags)

		sp.put_u8(clampi(int(round(k.turbo_timer * 10.0)), 0, 255))
		sp.put_u8(clampi(int(round(k.bubble_timer * 10.0)), 0, 255))
		sp.put_u8(clampi(int(round(k.confetti_slow_timer * 10.0)), 0, 255))
		sp.put_u8(clampi(int(round(k.magnet_timer * 10.0)), 0, 255))
		sp.put_u8(clampi(int(round(k.boost_pad_timer * 10.0)), 0, 255))
		sp.put_16(clampi(int(round(k.roll_rad * 1000.0)), -32768, 32767))
		sp.put_16(clampi(int(round(k.pitch_rad * 1000.0)), -32768, 32767))
		sp.put_u16(clampi(int(round(maxf(k.lap_timer, 0.0) * 100.0)), 0, 65535))
		sp.put_u16(clampi(int(round(maxf(k.best_lap_time, 0.0) * 100.0)), 0, 65535))
		sp.put_u16(clampi(int(round(maxf(k.finish_time, 0.0) * 100.0)), 0, 65535))
		var mag_tgt: int = k.magnet_target_id if (k.magnet_target_id >= 0 and k.magnet_target_id < karts.size()) else -1
		sp.put_8(clampi(mag_tgt, -1, SimConstants.MAX_KARTS - 1))

	# Item pad active bitmask (3 bytes)
	var pad_count: int = mini(powerups.item_pads.size(), 16)
	var pad_mask: int = 0
	for i: int in range(pad_count):
		if powerups.item_pads[i].active:
			pad_mask |= (1 << i)
	sp.put_u8(pad_count)
	sp.put_u16(pad_mask)

	# Active confetti patches (1 + 5*N bytes)
	var conf_count: int = mini(powerups.confetti_patches.size(), SimConstants.SNAPSHOT_MAX_CONFETTI)
	sp.put_u8(conf_count)
	for i: int in range(conf_count):
		var patch: PowerupSystem.ConfettiPatchState = powerups.confetti_patches[i]
		sp.put_16(clampi(int(round(patch.pos.x * 100.0)), -32768, 32767))
		sp.put_16(clampi(int(round(patch.pos.y * 100.0)), -32768, 32767))
		sp.put_u8(clampi(int(round(patch.remaining_time * 10.0)), 0, 255))

	return sp.data_array


## Apply a binary LAN snapshot v2 received from the authoritative host.
## Validates ALL bounds, IDs, and exact packet length BEFORE mutating any RaceWorld state.
## Returns true on valid snapshot, false on corrupt/truncated/oversized data.
func apply_snapshot(data: PackedByteArray) -> bool:
	if data.size() < SimConstants.SNAPSHOT_HEADER_BYTES + 4 or data.size() > SimConstants.SNAPSHOT_MAX_BYTES:
		return false

	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.data_array = data

	var magic: int = sp.get_u16()
	var version: int = sp.get_u8()
	if magic != SimConstants.SNAPSHOT_MAGIC or version != SimConstants.SNAPSHOT_VERSION:
		return false

	var snap_epoch: int = sp.get_u8()
	var snap_tick: int = sp.get_u32()
	var snap_state: int = sp.get_u8()
	var snap_gov: int = sp.get_u8()
	var track_idx: int = sp.get_u8()
	var cd_ms: int = sp.get_u16()
	var elapsed_cs: int = sp.get_u16()
	var kart_count: int = sp.get_u8()

	if snap_state > int(SimConstants.RaceState.TUTORIAL):
		return false
	if snap_gov >= SimConstants.GOVERNOR_COUNT:
		return false
	if track_idx >= TrackData.TRACK_IDS.size():
		return false
	if kart_count < 1 or kart_count > SimConstants.MAX_KARTS:
		return false

	var base_bytes: int = SimConstants.SNAPSHOT_HEADER_BYTES + kart_count * SimConstants.SNAPSHOT_KART_BYTES + 4
	if data.size() < base_bytes:
		return false

	# Pre-parse all kart records and validate unique kart IDs in [0, kart_count)
	var parsed_karts: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	for _i: int in range(kart_count):
		var kid: int = sp.get_u8()
		if kid < 0 or kid >= kart_count or seen_ids.has(kid):
			return false
		seen_ids[kid] = true

		var px: float = float(sp.get_16()) / 100.0
		var py: float = float(sp.get_16()) / 100.0
		var yaw_val: float = float(sp.get_16()) / 10000.0
		var spd_val: float = float(sp.get_16()) / 100.0
		var str_val: float = float(sp.get_16()) / 10000.0
		var lap_val: int = sp.get_u8()
		var cp_val: int = sp.get_u8()
		var rank_val: int = sp.get_u8()
		var held_val: int = sp.get_u8()
		if held_val > int(SimConstants.PowerupType.FRIENDLY_MAGNET):
			return false
		var flags: int = sp.get_u8()
		var turbo_t: float = float(sp.get_u8()) / 10.0
		var bubble_t: float = float(sp.get_u8()) / 10.0
		var conf_t: float = float(sp.get_u8()) / 10.0
		var mag_t: float = float(sp.get_u8()) / 10.0
		var boost_t: float = float(sp.get_u8()) / 10.0
		var roll_v: float = float(sp.get_16()) / 1000.0
		var pitch_v: float = float(sp.get_16()) / 1000.0
		var lap_t: float = float(sp.get_u16()) / 100.0
		var best_t: float = float(sp.get_u16()) / 100.0
		var fin_t: float = float(sp.get_u16()) / 100.0
		var mag_tgt: int = sp.get_8()
		if mag_tgt < -1 or mag_tgt >= kart_count:
			return false

		parsed_karts.append({
			"kart_id": kid,
			"pos": Vector2(px, py),
			"yaw": yaw_val,
			"speed": spd_val,
			"steer_angle": str_val,
			"lap": lap_val,
			"checkpoints_cleared": cp_val,
			"rank": maxi(rank_val, 1),
			"held_powerup": held_val,
			"flags": flags,
			"turbo_timer": turbo_t,
			"bubble_timer": bubble_t,
			"confetti_slow_timer": conf_t,
			"magnet_timer": mag_t,
			"boost_pad_timer": boost_t,
			"roll_rad": roll_v,
			"pitch_rad": pitch_v,
			"lap_timer": lap_t,
			"best_lap_time": best_t,
			"finish_time": fin_t,
			"magnet_target_id": mag_tgt,
		})

	var pad_count: int = sp.get_u8()
	var pad_mask: int = sp.get_u16()
	if pad_count > 16:
		return false

	var conf_count: int = sp.get_u8()
	if conf_count > SimConstants.SNAPSHOT_MAX_CONFETTI:
		return false

	var exact_expected: int = base_bytes + conf_count * 5
	if data.size() != exact_expected:
		return false

	var parsed_confetti: Array[Dictionary] = []
	for _i: int in range(conf_count):
		var cx: float = float(sp.get_16()) / 100.0
		var cy: float = float(sp.get_16()) / 100.0
		var rem_t: float = float(sp.get_u8()) / 10.0
		parsed_confetti.append({
			"pos": Vector2(cx, cy),
			"remaining_time": rem_t,
		})

	# === All validations passed: commit state atomically ===
	var desired_track_id: String = TrackData.TRACK_IDS[track_idx]
	if track == null or track.track_id != desired_track_id:
		track = TrackData.create(desired_track_id)
		powerups.setup_from_track(track)
		set_cones(track.get_cones())

	match_epoch = snap_epoch
	sim_tick = snap_tick
	race_state = snap_state as SimConstants.RaceState
	governor_index = snap_gov
	countdown_timer = float(cd_ms) / 1000.0
	race_elapsed = float(elapsed_cs) / 100.0
	powerups.enabled = (race_state != SimConstants.RaceState.TUTORIAL)
	powerups.boost_pads_enabled = (race_state != SimConstants.RaceState.TUTORIAL)

	# Ensure kart array has matching slots
	while karts.size() < kart_count:
		var new_k := KartPhysics.KartState.new()
		new_k.kart_id = karts.size()
		new_k.palette_index = posmod(new_k.kart_id, 4)
		new_k.control_type = SimConstants.ControlType.REMOTE
		new_k.display_name = "Racer %d" % (new_k.kart_id + 1)
		karts.append(new_k)
	if karts.size() > kart_count:
		karts.resize(kart_count)

	for i: int in range(kart_count):
		var pk_d: Dictionary = parsed_karts[i]
		var k: KartPhysics.KartState = karts[i]
		k.kart_id = int(pk_d["kart_id"])
		k.pos = pk_d["pos"]
		k.yaw = float(pk_d["yaw"])
		k.speed = float(pk_d["speed"])
		k.steer_angle = float(pk_d["steer_angle"])
		k.lap = int(pk_d["lap"])
		k.checkpoints_cleared = int(pk_d["checkpoints_cleared"])
		k.rank = int(pk_d["rank"])
		k.held_powerup = int(pk_d["held_powerup"]) as SimConstants.PowerupType

		var flags: int = int(pk_d["flags"])
		k.finished = (flags & (1 << 0)) != 0
		k.braking = (flags & (1 << 1)) != 0
		k.is_wrong_way = (flags & (1 << 2)) != 0

		k.turbo_timer = float(pk_d["turbo_timer"])
		k.bubble_timer = float(pk_d["bubble_timer"])
		k.confetti_slow_timer = float(pk_d["confetti_slow_timer"])
		k.magnet_timer = float(pk_d["magnet_timer"])
		k.boost_pad_timer = float(pk_d["boost_pad_timer"])
		k.roll_rad = float(pk_d["roll_rad"])
		k.pitch_rad = float(pk_d["pitch_rad"])
		k.lap_timer = float(pk_d["lap_timer"])
		k.best_lap_time = float(pk_d["best_lap_time"])
		k.finish_time = float(pk_d["finish_time"])
		k.magnet_target_id = int(pk_d["magnet_target_id"])

		var proj: TrackData.ProjectionResult = track.project_point_with_hint(k.pos, k.track_s)
		k.track_s = proj.s
		k.track_progress = proj.progress
		k.total_race_progress = _compute_total_progress(k)
		k.orientation = KartPhysics.classify_orientation(k.forward_2d(), camera_forward_2d)

	# Restore item pad active states
	for i: int in range(mini(pad_count, powerups.item_pads.size())):
		powerups.item_pads[i].active = (pad_mask & (1 << i)) != 0

	# Restore active confetti patches
	powerups.confetti_patches.clear()
	for i: int in range(parsed_confetti.size()):
		var pc: Dictionary = parsed_confetti[i]
		var patch := PowerupSystem.ConfettiPatchState.new()
		patch.patch_id = i + 1
		patch.pos = pc["pos"]
		patch.remaining_time = float(pc["remaining_time"])
		patch.grace_timer = 0.0
		powerups.confetti_patches.append(patch)

	return true
