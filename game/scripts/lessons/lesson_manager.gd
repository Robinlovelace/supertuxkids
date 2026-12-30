class_name LessonManager
extends RefCounted

## 6-Lesson Interactive Tux RC Driving School for Super Tux Kids (STK).
##
## Drives RaceWorld cleanly with zero SceneTree / Node / Input dependencies:
##   Lesson 1: Straight and Stop (3 glowing green stop pads, hold < 0.4 u/s for 0.6 s)
##   Lesson 2: Gentle Corners (8 floating gold stars along a sweeping curve/chicane)
##   Lesson 3: The Flip! (3 progressive TOWARD passes x 3 staggered foam gates = 9 gates,
##             fading arcs 100% -> 50% -> 0%, Chase Cam / FPV blocked for 3-star mastery)
##   Lesson 4: Figure-8 Mastery (3 continuous smooth laps on backyard_figure8,
##             auto-fading arcs 100% -> 50% -> 0% across laps 1, 2, 3)
##   Lesson 5: Cone Slalom and Garage Parking (5 slalom gates/cones + 1.5 s garage bay hold)
##   Lesson 6: Backyard Fun Race (3-lap race vs Penny & Wilber, Turbo Star + Bubble Shield,
##             awards "Junior Tux Driver" badge)

const LESSON_COUNT: int = 6
const MAX_TOTAL_STARS: int = 18
const DEFAULT_PROGRESS_PATH: String = "user://progress.json"
const PROGRESS_VERSION: int = 1

# Lesson 1 tuning (forgiving for young beginners)
const L1_STOP_SPEED_MAX: float = 0.65
const L1_HOLD_DURATION_SEC: float = 0.45
const L1_PAD_RADIUS: float = 2.55

# Lesson 2 tuning
const L2_STAR_PICKUP_RADIUS: float = 2.25

# Lesson 3 tuning
const L3_GATE_WIDTH: float = 4.2
const L3_OFFLINE_LAT_THRESHOLD: float = 0.85
const L3_OFFLINE_YAW_THRESHOLD: float = 0.26

# Lesson 5 tuning
const L5_SLALOM_GATE_WIDTH: float = 3.1
const L5_GARAGE_SPEED_MAX: float = 0.65
const L5_GARAGE_HOLD_SEC: float = 1.0


class LessonHudState:
	extends RefCounted
	var lesson_id: int = 1
	var title: String = ""
	var prompt_text: String = ""
	var sub_prompt: String = ""
	var callout_text: String = ""
	var callout_sub: String = ""
	var callout_color: String = ""
	var callout_cue_id: String = ""
	var step_progress: float = 0.0
	var objectives_done: int = 0
	var objectives_total: int = 1
	var turn_arc_opacity: float = 1.0
	var ghost_active: bool = false
	var ghost_throttle: float = 0.0
	var ghost_steer: float = 0.0
	var chase_cam_allowed: bool = true
	var recommended_camera_mode: int = SimConstants.CameraMode.FIXED_OVERHEAD
	var world_markers: Array[Dictionary] = []
	var completed: bool = false
	var stars_earned: int = 0
	var wall_bumps: int = 0
	var cones_knocked: int = 0
	var elapsed_s: float = 0.0
	var pass_index: int = 0
	var pass_label: String = ""
	var chase_cam_used: bool = false
	var badge_just_awarded: bool = false
	var summary_note: String = ""

	func clone() -> LessonHudState:
		var c := LessonHudState.new()
		c.lesson_id = lesson_id
		c.title = title
		c.prompt_text = prompt_text
		c.sub_prompt = sub_prompt
		c.callout_text = callout_text
		c.callout_sub = callout_sub
		c.callout_color = callout_color
		c.callout_cue_id = callout_cue_id
		c.step_progress = step_progress
		c.objectives_done = objectives_done
		c.objectives_total = objectives_total
		c.turn_arc_opacity = turn_arc_opacity
		c.ghost_active = ghost_active
		c.ghost_throttle = ghost_throttle
		c.ghost_steer = ghost_steer
		c.chase_cam_allowed = chase_cam_allowed
		c.recommended_camera_mode = recommended_camera_mode
		c.world_markers = world_markers.duplicate(true)
		c.completed = completed
		c.stars_earned = stars_earned
		c.wall_bumps = wall_bumps
		c.cones_knocked = cones_knocked
		c.elapsed_s = elapsed_s
		c.pass_index = pass_index
		c.pass_label = pass_label
		c.chase_cam_used = chase_cam_used
		c.badge_just_awarded = badge_just_awarded
		c.summary_note = summary_note
		return c

	func to_dict() -> Dictionary:
		return {
			"lesson_id": lesson_id,
			"title": title,
			"prompt_text": prompt_text,
			"sub_prompt": sub_prompt,
			"callout_text": callout_text,
			"callout_sub": callout_sub,
			"callout_color": callout_color,
			"callout_cue_id": callout_cue_id,
			"step_progress": step_progress,
			"objectives_done": objectives_done,
			"objectives_total": objectives_total,
			"turn_arc_opacity": turn_arc_opacity,
			"ghost_active": ghost_active,
			"ghost_throttle": ghost_throttle,
			"ghost_steer": ghost_steer,
			"chase_cam_allowed": chase_cam_allowed,
			"recommended_camera_mode": recommended_camera_mode,
			"world_markers": world_markers.duplicate(true),
			"completed": completed,
			"stars_earned": stars_earned,
			"wall_bumps": wall_bumps,
			"cones_knocked": cones_knocked,
			"elapsed_s": elapsed_s,
			"pass_index": pass_index,
			"pass_label": pass_label,
			"chase_cam_used": chase_cam_used,
			"badge_just_awarded": badge_just_awarded,
			"summary_note": summary_note,
		}


# Active session state
var active_lesson_id: int = 0
var hud_state: LessonHudState = LessonHudState.new()
var events: Array[Dictionary] = []

# Persistent progress state
var best_stars: Dictionary = {1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0}
var junior_driver_badge: bool = false
var parent_unlock_all: bool = false
var progress_path: String = DEFAULT_PROGRESS_PATH

# Internal per-lesson runtime state
var _prev_kart_pos: Vector2 = Vector2.ZERO
var _stop_pads: Array[Dictionary] = []
var _active_pad_idx: int = 0
var _pad_hold_timer: float = 0.0
var _l1_was_in_pad: bool = false
var _l1_overshoot_timer: float = 0.0
var _l1_pad_clear_timer: float = 0.0

var _stars: Array[Dictionary] = []

var _flip_pass: int = 0  # 0 = Pass A (100%), 1 = Pass B (50%), 2 = Pass C (0%)
var _flip_gates: Array[Dictionary] = []
var _flip_pass_gate_idx: int = 0
var _flip_total_gates_done: int = 0
var _flip_pass_retries: int = 0
var _flip_spawn_pos: Vector2 = Vector2.ZERO
var _flip_spawn_yaw: float = -PI * 0.5
var _flip_notice_timer: float = 0.0

var _slalom_gates: Array[Dictionary] = []
var _slalom_gate_idx: int = 0
var _slalom_gates_cleared: int = 0
var _slalom_gates_skipped: int = 0
var _garage_phase: bool = false
var _garage_hold_timer: float = 0.0
var _garage_center: Vector2 = Vector2(-5.5, -13.8)
var _garage_entry_yaw: float = -PI * 0.5
var _garage_size: Vector2 = Vector2(4.4, 2.8)

var _last_fig8_lap: int = 1
var _lesson_tick: int = 0


func _init(p_progress_path: String = DEFAULT_PROGRESS_PATH) -> void:
	progress_path = p_progress_path


## Return metadata catalog for all 6 lessons (consumed by MenuUI lesson_picker).
func get_lesson_catalog() -> Array[Dictionary]:
	var defs: Array[Dictionary] = [
		{
			"id": 1,
			"title": "Lesson 1: Straight and Stop",
			"short_description": "Feather the throttle and stop neatly inside 3 glowing green pads.",
			"track_id": "backyard_oval",
			"default_governor": SimConstants.GovernorLevel.TURTLE,
			"chase_cam_allowed": true,
		},
		{
			"id": 2,
			"title": "Lesson 2: Gentle Corners",
			"short_description": "Hold smooth steering arcs to collect 8 floating gold stars.",
			"track_id": "backyard_oval",
			"default_governor": SimConstants.GovernorLevel.TURTLE,
			"chase_cam_allowed": true,
		},
		{
			"id": 3,
			"title": "Lesson 3: The Flip!",
			"short_description": "Drive toward the stand through 3 passes as colour aids fade away.",
			"track_id": "backyard_oval",
			"default_governor": SimConstants.GovernorLevel.TURTLE,
			"chase_cam_allowed": false,
		},
		{
			"id": 4,
			"title": "Lesson 4: Figure-8 Mastery",
			"short_description": "Flow through 3 continuous Figure-8 laps as aids fade 100% -> 50% -> 0%.",
			"track_id": "backyard_figure8",
			"default_governor": SimConstants.GovernorLevel.CRUISER,
			"chase_cam_allowed": true,
		},
		{
			"id": 5,
			"title": "Lesson 5: Cone Slalom & Garage",
			"short_description": "Weave around 5 foam cones and park gently in the blue garage bay.",
			"track_id": "backyard_oval",
			"default_governor": SimConstants.GovernorLevel.TURTLE,
			"chase_cam_allowed": true,
		},
		{
			"id": 6,
			"title": "Lesson 6: Backyard Fun Race",
			"short_description": "Race 3 cheerful laps vs Penny and Wilber to win your Junior Tux Driver badge!",
			"track_id": "backyard_oval",
			"default_governor": SimConstants.GovernorLevel.CRUISER,
			"chase_cam_allowed": true,
		},
	]
	for entry: Dictionary in defs:
		var lid: int = int(entry["id"])
		var stars: int = get_best_stars(lid)
		entry["best_stars"] = stars
		entry["completed"] = stars > 0
		entry["unlocked"] = is_lesson_unlocked(lid)
	return defs


func is_lesson_unlocked(lesson_id: int) -> bool:
	var lid: int = clampi(lesson_id, 1, LESSON_COUNT)
	if lid == 1 or parent_unlock_all:
		return true
	return get_best_stars(lid - 1) >= 1


func get_best_stars(lesson_id: int) -> int:
	return clampi(int(best_stars.get(lesson_id, 0)), 0, 3)


func get_total_stars() -> int:
	var total: int = 0
	for lid: int in range(1, LESSON_COUNT + 1):
		total += get_best_stars(lid)
	return total


func has_junior_driver_badge() -> bool:
	return junior_driver_badge


func set_parent_unlock_all(unlocked: bool) -> void:
	parent_unlock_all = unlocked


func get_parent_unlock_all() -> bool:
	return parent_unlock_all


## Return progress summary dictionary directly compatible with MenuUI.apply_progress_summary().
func get_progress_summary() -> Dictionary:
	var stars_arr: Array[int] = []
	for lid: int in range(1, LESSON_COUNT + 1):
		stars_arr.append(get_best_stars(lid))
	return {
		"lesson_stars": stars_arr,
		"best_stars": best_stars.duplicate(),
		"total_stars": get_total_stars(),
		"max_stars": MAX_TOTAL_STARS,
		"junior_driver_badge": junior_driver_badge,
		"parent_unlock_all": parent_unlock_all,
	}


## Return lesson celebration payload directly compatible with MenuUI.show_screen("results", ctx).
func get_results_context() -> Dictionary:
	return {
		"mode": "lesson",
		"lesson_id": hud_state.lesson_id,
		"title": hud_state.title,
		"stars_earned": hud_state.stars_earned,
		"elapsed_s": hud_state.elapsed_s,
		"wall_bumps": hud_state.wall_bumps,
		"cones_knocked": hud_state.cones_knocked,
		"badge_unlocked": hud_state.badge_just_awarded or (hud_state.lesson_id == 6 and junior_driver_badge),
		"message": hud_state.summary_note,
		"progress": get_progress_summary(),
	}


## Record camera mode switches so Lesson 3 enforces follow-cam (Chase Cam / First Person) exclusion for 3-star mastery.
func notify_camera_mode(cam_mode: int) -> void:
	var is_follow_cam: bool = (
		cam_mode == SimConstants.CameraMode.CHASE_CAM
		or cam_mode == SimConstants.CameraMode.FIRST_PERSON
	)
	if active_lesson_id == 3 and is_follow_cam and not hud_state.completed:
		hud_state.chase_cam_used = true


func get_hud_state() -> LessonHudState:
	return hud_state


func get_world_markers() -> Array[Dictionary]:
	return hud_state.world_markers


func consume_events() -> Array[Dictionary]:
	var out: Array[Dictionary] = events.duplicate(true)
	events.clear()
	return out


func drain_events() -> Array[Dictionary]:
	return consume_events()


func peek_events() -> Array[Dictionary]:
	return events.duplicate(true)


func clear_events() -> void:
	events.clear()


## Configure RaceWorld and internal objectives for lesson_id (1..6).
func start_lesson(lesson_id: int, world: RaceWorld) -> LessonHudState:
	var lid: int = clampi(lesson_id, 1, LESSON_COUNT)
	active_lesson_id = lid
	events.clear()
	_lesson_tick = 0

	hud_state = LessonHudState.new()
	hud_state.lesson_id = lid
	hud_state.completed = false
	hud_state.stars_earned = 0
	hud_state.wall_bumps = 0
	hud_state.cones_knocked = 0
	hud_state.elapsed_s = 0.0
	hud_state.chase_cam_used = false
	hud_state.badge_just_awarded = false

	_stop_pads.clear()
	_active_pad_idx = 0
	_pad_hold_timer = 0.0
	_l1_was_in_pad = false
	_l1_overshoot_timer = 0.0
	_l1_pad_clear_timer = 0.0
	_stars.clear()
	_flip_pass = 0
	_flip_gates.clear()
	_flip_pass_gate_idx = 0
	_flip_total_gates_done = 0
	_flip_pass_retries = 0
	_flip_notice_timer = 0.0
	_slalom_gates.clear()
	_slalom_gate_idx = 0
	_slalom_gates_cleared = 0
	_slalom_gates_skipped = 0
	_garage_phase = false
	_garage_hold_timer = 0.0
	_last_fig8_lap = 1

	match lid:
		1:
			_setup_lesson_1(world)
		2:
			_setup_lesson_2(world)
		3:
			_setup_lesson_3(world)
		4:
			_setup_lesson_4(world)
		5:
			_setup_lesson_5(world)
		6:
			_setup_lesson_6(world)

	var pk: KartPhysics.KartState = world.get_kart(0)
	if pk != null:
		_prev_kart_pos = pk.pos
	_refresh_hud(world, 0.0)
	return hud_state


## Step active lesson evaluation after world.step() has advanced by dt.
func update(world: RaceWorld, dt: float = SimConstants.FIXED_DT) -> LessonHudState:
	if active_lesson_id < 1 or active_lesson_id > LESSON_COUNT or world == null:
		return hud_state

	_lesson_tick += 1
	var pk: KartPhysics.KartState = world.get_kart(0)
	if pk == null:
		return hud_state

	if not hud_state.completed:
		hud_state.elapsed_s += dt
		hud_state.wall_bumps = pk.wall_hits
		hud_state.cones_knocked = pk.cone_hits

		match active_lesson_id:
			1:
				_update_lesson_1(world, pk, dt)
			2:
				_update_lesson_2(world, pk, dt)
			3:
				_update_lesson_3(world, pk, dt)
			4:
				_update_lesson_4(world, pk, dt)
			5:
				_update_lesson_5(world, pk, dt)
			6:
				_update_lesson_6(world, pk, dt)

	_prev_kart_pos = pk.pos
	_refresh_hud(world, dt)
	return hud_state


## Save progress to JSON (default user://progress.json; injectable path for headless tests).
func save_progress(path: String = "") -> Error:
	var target_path: String = path if path != "" else progress_path
	var star_map: Dictionary = {}
	for lid: int in range(1, LESSON_COUNT + 1):
		star_map[str(lid)] = get_best_stars(lid)

	var payload: Dictionary = {
		"version": PROGRESS_VERSION,
		"best_stars": star_map,
		"junior_driver_badge": junior_driver_badge,
		"parent_unlock_all": parent_unlock_all,
	}

	var f: FileAccess = FileAccess.open(target_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()
	return OK


## Load progress from JSON (returns ERR_FILE_NOT_FOUND cleanly when no save exists yet).
func load_progress(path: String = "") -> Error:
	var target_path: String = path if path != "" else progress_path
	if not FileAccess.file_exists(target_path):
		return ERR_FILE_NOT_FOUND

	var f: FileAccess = FileAccess.open(target_path, FileAccess.READ)
	if f == null:
		return FileAccess.get_open_error()
	var text: String = f.get_as_text()
	f.close()

	var json := JSON.new()
	if not text.strip_edges().begins_with("{") or json.parse(text) != OK:
		return ERR_PARSE_ERROR
	var parsed: Variant = json.data
	if not (parsed is Dictionary):
		return ERR_PARSE_ERROR

	var data: Dictionary = parsed as Dictionary
	var star_map: Variant = data.get("best_stars", {})
	if star_map is Dictionary:
		var sm: Dictionary = star_map as Dictionary
		for lid: int in range(1, LESSON_COUNT + 1):
			var raw_val: Variant = sm.get(str(lid), sm.get(lid, 0))
			best_stars[lid] = clampi(int(raw_val), 0, 3)

	junior_driver_badge = bool(data.get("junior_driver_badge", false))
	parent_unlock_all = bool(data.get("parent_unlock_all", false))
	return OK


## Reset all saved stars and badge progress (Parent Corner action).
func reset_progress(save_immediately: bool = false, path: String = "") -> void:
	for lid: int in range(1, LESSON_COUNT + 1):
		best_stars[lid] = 0
	junior_driver_badge = false
	parent_unlock_all = false
	if save_immediately:
		save_progress(path)


# ==============================================================================
# Lesson 1: Straight and Stop
# ==============================================================================

func _setup_lesson_1(world: RaceWorld) -> void:
	world.setup_tutorial("backyard_oval")
	world.set_governor(SimConstants.GovernorLevel.TURTLE)
	world.set_garage_bay_open(false)
	world.set_cones([])
	world.powerups.enabled = false
	world.powerups.boost_pads_enabled = false
	world.checkpoints_enabled = false
	world.wrong_way_enabled = false

	var spawn_pos := Vector2(-8.0, -9.0)
	var spawn_yaw: float = 0.0
	_place_player_kart(world, spawn_pos, spawn_yaw)

	# 3 glowing green stop pads spaced cleanly along south straight (clear of Start/Finish gantry at x=0) and East curve
	var east_ang: float = -PI * 0.25
	var pad3_pos := Vector2(9.0 + 9.0 * cos(east_ang), 9.0 * sin(east_ang))
	_stop_pads = [
		{"id": 0, "pos": Vector2(-2.8, -9.0), "yaw": 0.0, "radius": L1_PAD_RADIUS, "done": false},
		{"id": 1, "pos": Vector2(7.0, -9.0), "yaw": 0.0, "radius": L1_PAD_RADIUS, "done": false},
		{"id": 2, "pos": pad3_pos, "yaw": PI * 0.25, "radius": L1_PAD_RADIUS + 0.1, "done": false},
	]
	_active_pad_idx = 0
	_pad_hold_timer = 0.0

	hud_state.title = "Lesson 1: Straight and Stop"
	hud_state.objectives_total = _stop_pads.size()
	hud_state.turn_arc_opacity = 1.0
	hud_state.ghost_active = true
	hud_state.chase_cam_allowed = true
	hud_state.recommended_camera_mode = SimConstants.CameraMode.FIXED_OVERHEAD


func _update_lesson_1(world: RaceWorld, pk: KartPhysics.KartState, dt: float) -> void:
	if _l1_overshoot_timer > 0.0:
		_l1_overshoot_timer = maxf(0.0, _l1_overshoot_timer - dt)
	if _l1_pad_clear_timer > 0.0:
		_l1_pad_clear_timer = maxf(0.0, _l1_pad_clear_timer - dt)
	if _active_pad_idx >= _stop_pads.size():
		return

	var pad: Dictionary = _stop_pads[_active_pad_idx]
	var pad_pos: Vector2 = pad["pos"]
	var pad_rad: float = float(pad["radius"])
	var dist: float = pk.pos.distance_to(pad_pos)
	var inside: bool = dist <= pad_rad
	var slow_enough: bool = absf(pk.speed) < L1_STOP_SPEED_MAX and pk.velocity_2d().length() < (L1_STOP_SPEED_MAX + 0.12)

	if inside:
		_l1_was_in_pad = true
		_l1_overshoot_timer = 0.0
		if slow_enough:
			_pad_hold_timer += dt
			if _pad_hold_timer >= L1_HOLD_DURATION_SEC:
				pad["done"] = true
				_pad_hold_timer = 0.0
				_l1_was_in_pad = false
				_l1_pad_clear_timer = 1.2
				_active_pad_idx += 1
				_emit_event("star_collect", pk.kart_id, pad_pos, "pad_claimed", {"pad_id": int(pad["id"])})
				if _active_pad_idx >= _stop_pads.size():
					_complete_lesson(world, pk)
		else:
			_pad_hold_timer = maxf(0.0, _pad_hold_timer - dt * 1.2)
	else:
		if _l1_was_in_pad and absf(pk.speed) > 0.75:
			_l1_overshoot_timer = 2.8
		_l1_was_in_pad = false
		_pad_hold_timer = maxf(0.0, _pad_hold_timer - dt * 1.2)


# ==============================================================================
# Lesson 2: Gentle Corners
# ==============================================================================

func _setup_lesson_2(world: RaceWorld) -> void:
	world.setup_tutorial("backyard_oval")
	world.set_governor(SimConstants.GovernorLevel.TURTLE)
	world.set_garage_bay_open(false)
	world.set_cones([])
	world.powerups.enabled = false
	world.powerups.boost_pads_enabled = false
	world.checkpoints_enabled = false
	world.wrong_way_enabled = false

	# Spawn on south straight approaching the sweeping East U-bend and North chicane
	var spawn_samp: TrackData.SplineSample = world.track.sample_at_progress(0.97)
	var spawn_yaw: float = atan2(spawn_samp.tangent.y, spawn_samp.tangent.x)
	_place_player_kart(world, spawn_samp.pos, spawn_yaw)

	# 8 floating gold stars along a sweeping curve and wide chicane line
	var layout: Array[Dictionary] = [
		{"p": 0.05, "lat": 0.0},
		{"p": 0.12, "lat": -0.85},
		{"p": 0.19, "lat": 0.65},
		{"p": 0.26, "lat": 1.05},
		{"p": 0.33, "lat": 0.35},
		{"p": 0.40, "lat": -0.85},
		{"p": 0.47, "lat": 0.85},
		{"p": 0.54, "lat": 0.0},
	]
	_stars.clear()
	for i: int in range(layout.size()):
		var item: Dictionary = layout[i]
		var samp: TrackData.SplineSample = world.track.sample_at_progress(float(item["p"]))
		var pos: Vector2 = samp.pos + samp.normal_left * float(item["lat"])
		var yaw: float = atan2(samp.tangent.y, samp.tangent.x)
		_stars.append({
			"id": i,
			"pos": pos,
			"yaw": yaw,
			"radius": L2_STAR_PICKUP_RADIUS,
			"done": false,
		})

	hud_state.title = "Lesson 2: Gentle Corners"
	hud_state.objectives_total = _stars.size()
	hud_state.turn_arc_opacity = 1.0
	hud_state.ghost_active = true
	hud_state.chase_cam_allowed = true
	hud_state.recommended_camera_mode = SimConstants.CameraMode.FIXED_OVERHEAD


func _update_lesson_2(world: RaceWorld, pk: KartPhysics.KartState, _dt: float) -> void:
	var collected_now: bool = false
	for star: Dictionary in _stars:
		if bool(star["done"]):
			continue
		var spos: Vector2 = star["pos"]
		if _point_segment_distance(spos, _prev_kart_pos, pk.pos) <= float(star["radius"]):
			star["done"] = true
			collected_now = true
			_emit_event("star_collect", pk.kart_id, spos, "star_burst", {"star_id": int(star["id"])})

	if collected_now:
		var done_count: int = _count_done(_stars)
		if done_count >= _stars.size():
			_complete_lesson(world, pk)


# ==============================================================================
# Lesson 3: The Flip! (3 progressive TOWARD passes x 3 staggered wide foam gates)
# ==============================================================================

func _setup_lesson_3(world: RaceWorld) -> void:
	world.setup_tutorial("backyard_oval")
	world.set_governor(SimConstants.GovernorLevel.TURTLE)
	world.set_garage_bay_open(false)
	world.set_cones([])
	world.powerups.enabled = false
	world.powerups.boost_pads_enabled = false
	world.checkpoints_enabled = false
	world.wrong_way_enabled = false

	# West curve of backyard_oval: centre (-9, 0), radius 9.0.
	# Angle 128 deg -> 208 deg heads continuously SOUTH (TOWARD driver's stand, dot < -0.57!).
	var spawn_ang: float = deg_to_rad(128.0)
	_flip_spawn_pos = Vector2(-9.0 + 9.0 * cos(spawn_ang), 9.0 * sin(spawn_ang))
	var spawn_tang := Vector2(-sin(spawn_ang), cos(spawn_ang)).normalized()
	_flip_spawn_yaw = atan2(spawn_tang.y, spawn_tang.x)

	# 3 staggered wide foam gates per pass (normal_left points inward = +X = screen-right = car-left!)
	var gate_specs: Array[Dictionary] = [
		{"ang_deg": 152.0, "lat": 0.95},
		{"ang_deg": 180.0, "lat": -0.95},
		{"ang_deg": 208.0, "lat": 0.95},
	]
	_flip_gates.clear()
	for i: int in range(gate_specs.size()):
		var spec: Dictionary = gate_specs[i]
		var ang: float = deg_to_rad(float(spec["ang_deg"]))
		var c_pt := Vector2(-9.0 + 9.0 * cos(ang), 9.0 * sin(ang))
		var tang := Vector2(-sin(ang), cos(ang)).normalized()
		var n_left := Vector2(-tang.y, tang.x)
		var g_pos: Vector2 = c_pt + n_left * float(spec["lat"])
		var g_yaw: float = atan2(tang.y, tang.x)
		_flip_gates.append({
			"id": i,
			"pos": g_pos,
			"yaw": g_yaw,
			"forward": tang,
			"right": Vector2(tang.y, -tang.x),
			"width": L3_GATE_WIDTH,
			"done": false,
		})

	_flip_pass = 0
	_flip_pass_gate_idx = 0
	_flip_total_gates_done = 0
	_flip_pass_retries = 0
	_flip_notice_timer = 0.0
	_reset_flip_pass(world, false)

	hud_state.title = "Lesson 3: The Flip!"
	hud_state.objectives_total = 9
	hud_state.chase_cam_allowed = false
	hud_state.recommended_camera_mode = SimConstants.CameraMode.FIXED_OVERHEAD


func _reset_flip_pass(world: RaceWorld, preserve_counters: bool = true) -> void:
	var pk: KartPhysics.KartState = world.get_kart(0)
	var saved_wall_hits: int = pk.wall_hits if (pk != null and preserve_counters) else 0
	var saved_cone_hits: int = pk.cone_hits if (pk != null and preserve_counters) else 0

	_place_player_kart(world, _flip_spawn_pos, _flip_spawn_yaw)
	if pk != null and preserve_counters:
		pk.wall_hits = saved_wall_hits
		pk.cone_hits = saved_cone_hits
	if pk != null:
		_prev_kart_pos = pk.pos

	_flip_pass_gate_idx = 0
	for g: Dictionary in _flip_gates:
		g["done"] = false


func _update_lesson_3(world: RaceWorld, pk: KartPhysics.KartState, dt: float) -> void:
	if _flip_notice_timer > 0.0:
		_flip_notice_timer = maxf(0.0, _flip_notice_timer - dt)

	if _flip_pass_gate_idx >= _flip_gates.size():
		return

	var gate: Dictionary = _flip_gates[_flip_pass_gate_idx]
	if _check_gate_passed(_prev_kart_pos, pk.pos, gate):
		gate["done"] = true
		_flip_pass_gate_idx += 1
		_flip_total_gates_done += 1
		_emit_event("checkpoint_ding", pk.kart_id, gate["pos"], "gate_clear", {
			"pass": _flip_pass,
			"gate_in_pass": _flip_pass_gate_idx,
			"total_gates_done": _flip_total_gates_done,
		})

		if _flip_pass_gate_idx >= _flip_gates.size():
			if _flip_pass < 2:
				_flip_pass += 1
				_flip_notice_timer = 1.6
				_emit_event("star_collect", pk.kart_id, pk.pos, "pass_complete", {"next_pass": _flip_pass})
				_reset_flip_pass(world, true)
			else:
				_complete_lesson(world, pk)
		return

	# Gentle safety reset if the child drives completely past the West curve without clearing all 3 gates
	if pk.pos.y < -7.8 and pk.pos.x > -11.5:
		_flip_pass_retries += 1
		_flip_total_gates_done = _flip_pass * _flip_gates.size()
		_flip_notice_timer = 2.0
		_reset_flip_pass(world, true)


# ==============================================================================
# Lesson 4: Figure-8 Mastery (3 continuous smooth laps, fading arcs 100->50->0%)
# ==============================================================================

func _setup_lesson_4(world: RaceWorld) -> void:
	world.setup_tutorial("backyard_figure8")
	world.set_governor(SimConstants.GovernorLevel.CRUISER)
	world.set_garage_bay_open(false)
	world.powerups.enabled = false
	world.powerups.boost_pads_enabled = false
	world.checkpoints_enabled = true
	world.wrong_way_enabled = true
	_last_fig8_lap = 1

	hud_state.title = "Lesson 4: Figure-8 Mastery"
	hud_state.objectives_total = 3
	hud_state.turn_arc_opacity = 1.0
	hud_state.ghost_active = true
	hud_state.chase_cam_allowed = true
	hud_state.recommended_camera_mode = SimConstants.CameraMode.FIXED_OVERHEAD


func _update_lesson_4(world: RaceWorld, pk: KartPhysics.KartState, _dt: float) -> void:
	if pk.lap > _last_fig8_lap:
		_last_fig8_lap = pk.lap
		if pk.lap <= 3:
			_emit_event("star_collect", pk.kart_id, pk.pos, "lap_fade_step", {"lap": pk.lap})
	if pk.lap > 3:
		_complete_lesson(world, pk)


# ==============================================================================
# Lesson 5: Cone Slalom and Garage Parking
# ==============================================================================

func _setup_lesson_5(world: RaceWorld) -> void:
	world.setup_tutorial("backyard_oval")
	world.set_governor(SimConstants.GovernorLevel.TURTLE)
	world.set_garage_bay_open(true)
	world.powerups.enabled = false
	world.powerups.boost_pads_enabled = false
	world.checkpoints_enabled = false
	world.wrong_way_enabled = false

	var bay: Dictionary = world.track.get_garage_bay()
	_garage_center = bay.get("center", Vector2(-5.5, -13.8))
	_garage_entry_yaw = float(bay.get("entry_yaw", -PI * 0.5))
	_garage_size = bay.get("size", Vector2(4.4, 2.8))

	# Spawn at east end of North straight heading West (-X) into 5-cone slalom -> West bend -> Garage Bay
	var spawn_samp: TrackData.SplineSample = world.track.sample_at_progress(0.34)
	var spawn_yaw: float = atan2(spawn_samp.tangent.y, spawn_samp.tangent.x)
	_place_player_kart(world, spawn_samp.pos, spawn_yaw)

	# 5 classic centreline knockable foam cones spaced ~7.4 u apart (p = 0.40..0.72)
	# Wide alternating slalom gates sit 1.65 u left/right of each cone for calm, kid-friendly S-weaving
	var slalom_progs: Array[float] = [0.40, 0.48, 0.56, 0.64, 0.72]
	var cone_positions: Array[Vector2] = []
	_slalom_gates.clear()
	for i: int in range(slalom_progs.size()):
		var samp: TrackData.SplineSample = world.track.sample_at_progress(slalom_progs[i])
		var side: float = 1.0 if (i % 2 == 0) else -1.0
		var cone_pos: Vector2 = samp.pos
		var gate_pos: Vector2 = samp.pos + samp.normal_left * (1.65 * side)
		var gate_yaw: float = atan2(samp.tangent.y, samp.tangent.x)
		cone_positions.append(cone_pos)
		_slalom_gates.append({
			"id": i,
			"prog": slalom_progs[i],
			"pos": gate_pos,
			"yaw": gate_yaw,
			"forward": samp.tangent,
			"right": Vector2(samp.tangent.y, -samp.tangent.x),
			"width": L5_SLALOM_GATE_WIDTH,
			"side": side,
			"cone_pos": cone_pos,
			"done": false,
			"skipped": false,
		})

	world.set_cones(cone_positions)
	_slalom_gate_idx = 0
	_slalom_gates_cleared = 0
	_slalom_gates_skipped = 0
	_garage_phase = false
	_garage_hold_timer = 0.0

	hud_state.title = "Lesson 5: Cone Slalom & Garage"
	hud_state.objectives_total = _slalom_gates.size() + 1  # 5 slalom gates + 1 garage park
	hud_state.turn_arc_opacity = 0.65
	hud_state.ghost_active = true
	hud_state.chase_cam_allowed = true
	hud_state.recommended_camera_mode = SimConstants.CameraMode.FIXED_OVERHEAD


func _update_lesson_5(world: RaceWorld, pk: KartPhysics.KartState, dt: float) -> void:
	if not _garage_phase:
		# Check remaining gates forward from _slalom_gate_idx so passing a later gate
		# after weaving wide or knocking a cone never soft-locks the lesson.
		for k: int in range(_slalom_gate_idx, _slalom_gates.size()):
			var gate: Dictionary = _slalom_gates[k]
			if _check_gate_passed(_prev_kart_pos, pk.pos, gate, 0.0):
				for m: int in range(_slalom_gate_idx, k):
					_slalom_gates[m]["skipped"] = true
					_slalom_gates_skipped += 1
				gate["done"] = true
				_slalom_gates_cleared += 1
				_slalom_gate_idx = k + 1
				_emit_event("checkpoint_ding", pk.kart_id, gate["pos"], "slalom_clear", {
					"gate_id": int(gate["id"]),
					"cleared": _slalom_gates_cleared,
				})
				if _slalom_gate_idx >= _slalom_gates.size():
					_garage_phase = true
					_emit_event("star_collect", pk.kart_id, _garage_center, "garage_unlock", {})
				return

		# Also advance cleanly if the kart has clearly driven past a cone on the wrong side
		# (~3 m past its spline progress) so Lesson 5 always flows forward into garage parking.
		while _slalom_gate_idx < _slalom_gates.size():
			var curr_g: Dictionary = _slalom_gates[_slalom_gate_idx]
			var rel_p: float = wrapf(pk.track_progress - float(curr_g["prog"]), -0.5, 0.5)
			if rel_p > 0.032 and rel_p < 0.35:
				curr_g["skipped"] = true
				_slalom_gates_skipped += 1
				_slalom_gate_idx += 1
			else:
				break
		if _slalom_gate_idx >= _slalom_gates.size():
			_garage_phase = true
			_emit_event("star_collect", pk.kart_id, _garage_center, "garage_unlock", {})
		return

	# Phase 2: Park smoothly inside the painted blue Driveway Garage bay and hold for 1.0 s
	var in_bay: bool = world.track.is_point_in_garage_bay(pk.pos, 0.0)
	var slow_enough: bool = absf(pk.speed) < L5_GARAGE_SPEED_MAX and pk.velocity_2d().length() < (L5_GARAGE_SPEED_MAX + 0.12)

	if in_bay and slow_enough:
		_garage_hold_timer += dt
		if _garage_hold_timer >= L5_GARAGE_HOLD_SEC:
			_garage_hold_timer = L5_GARAGE_HOLD_SEC
			_complete_lesson(world, pk)
	else:
		_garage_hold_timer = maxf(0.0, _garage_hold_timer - dt * 1.5)


# ==============================================================================
# Lesson 6: Backyard Fun Race (3 laps vs Penny & Wilber, Turbo Star + Bubble Shield)
# ==============================================================================

func _setup_lesson_6(world: RaceWorld) -> void:
	var cfgs: Array[Dictionary] = [
		{"name": "Tux", "control_type": SimConstants.ControlType.HUMAN, "palette_index": 0},
		{"name": "Penny", "control_type": SimConstants.ControlType.AI, "palette_index": 1},
		{"name": "Wilber", "control_type": SimConstants.ControlType.AI, "palette_index": 2},
	]
	world.setup_race("backyard_oval", cfgs, SimConstants.RaceState.COUNTDOWN, 3)
	world.set_governor(SimConstants.GovernorLevel.CRUISER)
	world.set_garage_bay_open(false)
	world.powerups.enabled = true
	world.powerups.boost_pads_enabled = true
	world.powerups.coins_enabled = true
	world.checkpoints_enabled = true
	world.wrong_way_enabled = true
	world.powerups.set_allowed_powerups([
		SimConstants.PowerupType.TURBO_STAR,
		SimConstants.PowerupType.BUBBLE_SHIELD,
	])
	# Keep Lesson 6 AI buddies cheerful and beatable for young kids
	var penny_ai: AIDriver = world.get_ai_driver(1)
	if penny_ai != null:
		penny_ai.base_skill = 0.78
	var wilber_ai: AIDriver = world.get_ai_driver(2)
	if wilber_ai != null:
		wilber_ai.base_skill = 0.74

	hud_state.title = "Lesson 6: Backyard Fun Race"
	hud_state.objectives_total = 3
	hud_state.turn_arc_opacity = 0.0
	hud_state.ghost_active = false
	hud_state.chase_cam_allowed = true
	hud_state.recommended_camera_mode = SimConstants.CameraMode.FIXED_OVERHEAD


func _update_lesson_6(world: RaceWorld, pk: KartPhysics.KartState, _dt: float) -> void:
	if pk.finished or world.race_state == SimConstants.RaceState.FINISHED:
		_complete_lesson(world, pk)


# ==============================================================================
# Completion, Stars, and Badge Awarding
# ==============================================================================

func _complete_lesson(world: RaceWorld, pk: KartPhysics.KartState) -> void:
	if hud_state.completed:
		return

	hud_state.completed = true
	hud_state.wall_bumps = pk.wall_hits
	hud_state.cones_knocked = pk.cone_hits
	hud_state.stars_earned = _calculate_stars(active_lesson_id, pk)

	if hud_state.stars_earned > get_best_stars(active_lesson_id):
		best_stars[active_lesson_id] = hud_state.stars_earned

	if active_lesson_id == 6:
		if not junior_driver_badge:
			hud_state.badge_just_awarded = true
		junior_driver_badge = true

	hud_state.summary_note = _build_summary_note(active_lesson_id, pk, hud_state.stars_earned)
	_emit_event("lesson_complete", pk.kart_id, pk.pos, "lesson_fireworks", {
		"lesson_id": active_lesson_id,
		"stars_earned": hud_state.stars_earned,
		"junior_driver_badge": junior_driver_badge,
		"badge_just_awarded": hud_state.badge_just_awarded,
		"wall_bumps": hud_state.wall_bumps,
		"cones_knocked": hud_state.cones_knocked,
	})


func _calculate_stars(lid: int, pk: KartPhysics.KartState) -> int:
	var bumps: int = pk.wall_hits
	var knocked: int = pk.cone_hits
	match lid:
		1:
			if bumps <= 1:
				return 3
			if bumps <= 4:
				return 2
			return 1
		2:
			if bumps <= 2:
				return 3
			if bumps <= 5:
				return 2
			return 1
		3:
			if not hud_state.chase_cam_used and bumps <= 2 and _flip_pass_retries == 0:
				return 3
			if bumps <= 5:
				return 2
			return 1
		4:
			if bumps <= 4:
				return 3
			if bumps <= 8:
				return 2
			return 1
		5:
			if knocked == 0 and _slalom_gates_skipped == 0 and bumps <= 2:
				return 3
			if knocked <= 2 and _slalom_gates_skipped <= 2 and bumps <= 5:
				return 2
			return 1
		6:
			if pk.rank == 1 and bumps <= 5:
				return 3
			if pk.rank <= 2 or bumps <= 4:
				return 2
			return 1
	return 1


func _build_summary_note(lid: int, pk: KartPhysics.KartState, stars: int) -> String:
	if lid == 6:
		var rank_str: String = "1st" if pk.rank == 1 else ("2nd" if pk.rank == 2 else "3rd")
		return "Finished %s! Junior Tux Driver badge earned! (%d wall bumps)" % [rank_str, pk.wall_hits]
	if lid == 3 and hud_state.chase_cam_used:
		return "Great flip, Tux! Try without Chase Cam or First Person to earn all 3 stars."
	if lid == 5:
		if pk.cone_hits == 0 and _slalom_gates_skipped == 0 and pk.wall_hits <= 2:
			return "Super smooth slalom and spotless garage parking, Tux!"
		if _slalom_gates_skipped > 0:
			return "Parked cleanly! (%d gates missed, %d cones nudged - weave every gate for 3 stars!)" % [_slalom_gates_skipped, pk.cone_hits]
		return "Parked cleanly! (%d cones nudged, %d wall bumps)" % [pk.cone_hits, pk.wall_hits]
	if stars == 3:
		return "Smooth Tux RC control - 3-star mastery! (%d wall bumps)" % pk.wall_hits
	if stars == 2:
		return "Nice driving with Tux! A little smoother for 3 stars (%d wall bumps)." % pk.wall_hits
	return "Lesson complete! Try feathering the sticks gently next time, Tux!"


# ==============================================================================
# Dynamic HUD State, Ghost Stick Computation, and World Markers
# ==============================================================================

func _refresh_hud(world: RaceWorld, _dt: float) -> void:
	var pk: KartPhysics.KartState = world.get_kart(0)
	if pk == null:
		return

	hud_state.world_markers.clear()
	hud_state.ghost_throttle = 0.0
	hud_state.ghost_steer = 0.0
	hud_state.callout_text = ""
	hud_state.callout_sub = ""
	hud_state.callout_color = ""
	hud_state.callout_cue_id = ""

	match active_lesson_id:
		1:
			_refresh_hud_lesson_1(pk)
		2:
			_refresh_hud_lesson_2(pk)
		3:
			_refresh_hud_lesson_3(pk)
		4:
			_refresh_hud_lesson_4(world, pk)
		5:
			_refresh_hud_lesson_5(world, pk)
		6:
			_refresh_hud_lesson_6(world, pk)

	if hud_state.completed:
		hud_state.step_progress = 1.0
		hud_state.objectives_done = hud_state.objectives_total
		hud_state.ghost_active = false
		hud_state.ghost_throttle = 0.0
		hud_state.ghost_steer = 0.0
		hud_state.prompt_text = "Lesson Complete! %d / 3 Stars!" % hud_state.stars_earned
		hud_state.sub_prompt = hud_state.summary_note


func _refresh_hud_lesson_1(pk: KartPhysics.KartState) -> void:
	hud_state.objectives_done = mini(_active_pad_idx, _stop_pads.size())
	hud_state.objectives_total = _stop_pads.size()
	var hold_frac: float = clampf(_pad_hold_timer / L1_HOLD_DURATION_SEC, 0.0, 1.0)
	hud_state.step_progress = clampf(
		(float(hud_state.objectives_done) + hold_frac) / float(maxi(hud_state.objectives_total, 1)),
		0.0, 1.0
	)
	hud_state.turn_arc_opacity = 1.0
	hud_state.ghost_active = not hud_state.completed

	for i: int in range(_stop_pads.size()):
		var pad: Dictionary = _stop_pads[i]
		var is_active: bool = (i == _active_pad_idx) and not hud_state.completed
		hud_state.world_markers.append({
			"type": "stop_pad",
			"pos": pad["pos"],
			"yaw": float(pad["yaw"]),
			"radius": float(pad["radius"]),
			"width": float(pad["radius"]) * 2.0,
			"active": is_active,
			"done": bool(pad["done"]),
			"id": int(pad["id"]),
			"hold_progress": hold_frac if is_active else (1.0 if bool(pad["done"]) else 0.0),
			"label": "STOP %d" % (i + 1),
		})

	if _active_pad_idx < _stop_pads.size() and not hud_state.completed:
		var target_pad: Dictionary = _stop_pads[_active_pad_idx]
		var t_pos: Vector2 = target_pad["pos"]
		var t_rad: float = float(target_pad["radius"])
		var dist: float = pk.pos.distance_to(t_pos)
		var g: Vector2 = _compute_ghost_to_stop_point(pk, t_pos, t_rad, L1_STOP_SPEED_MAX)
		hud_state.ghost_throttle = g.x
		hud_state.ghost_steer = g.y

		if dist <= t_rad:
			if absf(pk.speed) < L1_STOP_SPEED_MAX:
				hud_state.prompt_text = "Hold still inside the green pad!"
				hud_state.sub_prompt = "Holding %.0f%%..." % (hold_frac * 100.0)
				hud_state.callout_text = "HOLD STILL! %.0f%%" % (hold_frac * 100.0)
				hud_state.callout_sub = "Awesome! Stay stopped in the green circle!"
				hud_state.callout_color = "green"
				hud_state.callout_cue_id = "hold_still"
			else:
				hud_state.prompt_text = "BRAKE! Stop completely inside green Pad %d!" % (_active_pad_idx + 1)
				hud_state.sub_prompt = "Release throttle or push brake to stop!"
				hud_state.callout_text = "BRAKE! STOP HERE!"
				hud_state.callout_sub = "Come to a full stop inside the green circle!"
				hud_state.callout_color = "red"
				hud_state.callout_cue_id = "brake_stop"
		else:
			var to_pad: Vector2 = t_pos - pk.pos
			var closing_speed: float = pk.velocity_2d().dot(to_pad.normalized()) if to_pad.length_squared() > 0.01 else 0.0
			if _l1_overshoot_timer > 0.0:
				hud_state.prompt_text = "Too fast! Come back and STOP inside green Pad %d!" % (_active_pad_idx + 1)
				hud_state.sub_prompt = "Reverse or drive around, then brake inside the glowing circle."
				hud_state.callout_text = "TOO FAST! STOP IN GREEN PAD!"
				hud_state.callout_sub = "Reverse or loop back and stop completely inside!"
				hud_state.callout_color = "red"
				hud_state.callout_cue_id = "too_fast"
			elif dist <= t_rad + 5.2 and closing_speed > 0.85:
				hud_state.prompt_text = "SLOW DOWN & BRAKE for green Pad %d!" % (_active_pad_idx + 1)
				hud_state.sub_prompt = "Release throttle early and stop right inside the circle!"
				hud_state.callout_text = "SLOW DOWN! BRAKE!"
				hud_state.callout_sub = "Stop inside green Pad %d!" % (_active_pad_idx + 1)
				hud_state.callout_color = "amber"
				hud_state.callout_cue_id = "slow_down"
			elif _l1_pad_clear_timer > 0.0:
				hud_state.prompt_text = "Nice stop! Now drive gently to green Pad %d!" % (_active_pad_idx + 1)
				hud_state.sub_prompt = "Remember to brake and stop inside the next glowing circle!"
				hud_state.callout_text = "GREAT STOP! NEXT PAD!"
				hud_state.callout_sub = "Drive gently to green Pad %d and stop!" % (_active_pad_idx + 1)
				hud_state.callout_color = "green"
				hud_state.callout_cue_id = "great_stop"
			else:
				hud_state.prompt_text = "Drive gently to green Pad %d and STOP inside!" % (_active_pad_idx + 1)
				hud_state.sub_prompt = "Release throttle / brake early to hold still inside the circle."


func _refresh_hud_lesson_2(pk: KartPhysics.KartState) -> void:
	var done_count: int = _count_done(_stars)
	hud_state.objectives_done = done_count
	hud_state.objectives_total = _stars.size()
	hud_state.step_progress = clampf(float(done_count) / float(maxi(_stars.size(), 1)), 0.0, 1.0)
	hud_state.turn_arc_opacity = 1.0
	hud_state.ghost_active = not hud_state.completed

	var next_idx: int = _find_first_undone(_stars)
	for i: int in range(_stars.size()):
		var star: Dictionary = _stars[i]
		hud_state.world_markers.append({
			"type": "star",
			"pos": star["pos"],
			"yaw": float(star["yaw"]),
			"radius": float(star["radius"]),
			"width": float(star["radius"]) * 1.4,
			"active": (i == next_idx) and not hud_state.completed,
			"done": bool(star["done"]),
			"id": int(star["id"]),
			"hold_progress": 1.0 if bool(star["done"]) else 0.0,
			"label": "STAR %d" % (i + 1),
		})

	if next_idx >= 0 and not hud_state.completed:
		var t_pos: Vector2 = _stars[next_idx]["pos"]
		var g: Vector2 = _compute_ghost_to_target(pk, t_pos, 0.72)
		hud_state.ghost_throttle = g.x
		hud_state.ghost_steer = g.y
		if g.y < -0.18:
			hud_state.prompt_text = "Hold gentle Blue (car-left) steering to collect the gold stars!"
		elif g.y > 0.18:
			hud_state.prompt_text = "Hold gentle Orange (car-right) steering to glide around the curve!"
		else:
			hud_state.prompt_text = "Smooth steady throttle through the sweeping stars!"
		hud_state.sub_prompt = "Stars collected: %d / %d" % [done_count, _stars.size()]
		if done_count == _stars.size() - 1:
			hud_state.callout_text = "LAST GOLD STAR!"
			hud_state.callout_sub = "Grab it to finish Lesson 2!"
			hud_state.callout_color = "gold"
			hud_state.callout_cue_id = "last_star"


func _refresh_hud_lesson_3(pk: KartPhysics.KartState) -> void:
	hud_state.objectives_done = _flip_total_gates_done
	hud_state.objectives_total = 9
	hud_state.step_progress = clampf(float(_flip_total_gates_done) / 9.0, 0.0, 1.0)
	hud_state.pass_index = _flip_pass
	hud_state.chase_cam_allowed = false

	# Progressive visual aid fade across Passes A (100%), B (50%), C (0%)
	if _flip_pass == 0:
		hud_state.turn_arc_opacity = 1.0
		hud_state.pass_label = "Pass A: Full Aids (100%)"
	elif _flip_pass == 1:
		hud_state.turn_arc_opacity = 0.5
		hud_state.pass_label = "Pass B: Half Aids (50%)"
	else:
		hud_state.turn_arc_opacity = 0.0
		hud_state.pass_label = "Pass C: Headlights Only (0%)"

	for i: int in range(_flip_gates.size()):
		var g_def: Dictionary = _flip_gates[i]
		hud_state.world_markers.append({
			"type": "gate",
			"pos": g_def["pos"],
			"yaw": float(g_def["yaw"]),
			"radius": float(g_def["width"]) * 0.5,
			"width": float(g_def["width"]),
			"active": (i == _flip_pass_gate_idx) and not hud_state.completed,
			"done": bool(g_def["done"]),
			"id": _flip_pass * 3 + i,
			"hold_progress": 1.0 if bool(g_def["done"]) else 0.0,
			"label": "GATE %d" % (i + 1),
		})

	if _flip_pass_gate_idx < _flip_gates.size() and not hud_state.completed:
		var target_gate: Dictionary = _flip_gates[_flip_pass_gate_idx]
		var t_pos: Vector2 = target_gate["pos"]
		var g: Vector2 = _compute_ghost_to_target(pk, t_pos, 0.65)
		hud_state.ghost_throttle = g.x
		hud_state.ghost_steer = g.y

		# Determine off-line state for Pass B conditional ghost stick
		var to_gate: Vector2 = t_pos - pk.pos
		var gate_right: Vector2 = target_gate["right"]
		var lat_err: float = absf(to_gate.dot(gate_right))
		var des_yaw: float = atan2(to_gate.y, to_gate.x)
		var yaw_err: float = absf(wrapf(des_yaw - pk.yaw, -PI, PI))
		var is_off_line: bool = (lat_err > L3_OFFLINE_LAT_THRESHOLD) or (yaw_err > L3_OFFLINE_YAW_THRESHOLD)

		if _flip_pass == 0:
			hud_state.ghost_active = true
			if g.y < -0.15:
				hud_state.prompt_text = "Coming at you! Steer Blue (car-left) to move toward screen-right!"
				hud_state.callout_text = "STEER BLUE! LEFT!"
				hud_state.callout_sub = "Follow the Blue arc on Tux's car!"
				hud_state.callout_color = "blue"
				hud_state.callout_cue_id = "steer_blue"
			elif g.y > 0.15:
				hud_state.prompt_text = "Coming at you! Steer Orange (car-right) to move toward screen-left!"
				hud_state.callout_text = "STEER ORANGE! RIGHT!"
				hud_state.callout_sub = "Follow the Orange arc on Tux's car!"
				hud_state.callout_color = "amber"
				hud_state.callout_cue_id = "steer_orange"
			else:
				hud_state.prompt_text = "Coming toward you! Look at the headlights and car colours!"
			hud_state.sub_prompt = "Pass A of 3 (Full arcs + ghost stick) - Gate %d / 3" % (_flip_pass_gate_idx + 1)
		elif _flip_pass == 1:
			hud_state.ghost_active = is_off_line
			hud_state.prompt_text = "Pass B: Colours are at 50%! Follow the car's Blue/Orange sides."
			hud_state.sub_prompt = "Ghost stick appears if you drift off-line - Gate %d / 3" % (_flip_pass_gate_idx + 1)
			if _flip_notice_timer > 0.0:
				hud_state.callout_text = "HALF AIDS! YOU CAN DO IT!"
				hud_state.callout_sub = "Drive through the 3 glowing gates!"
				hud_state.callout_color = "amber"
				hud_state.callout_cue_id = "pass_b"
		else:
			hud_state.ghost_active = false
			hud_state.prompt_text = "Pass C: Headlights only! You know the flip - steer through the gates!"
			hud_state.sub_prompt = "No ground arcs - Gate %d / 3" % (_flip_pass_gate_idx + 1)
			if _flip_notice_timer > 0.0:
				hud_state.callout_text = "FINAL PASS! HEADLIGHTS ONLY!"
				hud_state.callout_sub = "You've got this - drive through all 3 gates!"
				hud_state.callout_color = "gold"
				hud_state.callout_cue_id = "pass_c"

		if _flip_notice_timer > 0.0 and _flip_pass_retries > 0 and _flip_pass_gate_idx == 0:
			hud_state.sub_prompt = "Let's line up cleanly and try this pass again!"
			hud_state.callout_text = "TRY AGAIN! SLOW AND STEADY!"
			hud_state.callout_sub = "Steer gently through each glowing gate!"
			hud_state.callout_color = "amber"
			hud_state.callout_cue_id = "try_again"


func _refresh_hud_lesson_4(world: RaceWorld, pk: KartPhysics.KartState) -> void:
	var laps_done: int = clampi(pk.lap - 1, 0, 3)
	var cps: Array[TrackData.CheckpointDef] = world.track.get_checkpoints()
	var cp_total: int = maxi(cps.size(), 1)
	var cp_frac: float = float(pk.checkpoints_cleared) / float(cp_total)

	hud_state.objectives_done = laps_done
	hud_state.objectives_total = 3
	hud_state.step_progress = clampf((float(laps_done) + cp_frac) / 3.0, 0.0, 1.0)
	hud_state.pass_index = mini(laps_done, 2)

	# Auto-fade turn arcs 100% -> 50% -> 0% across laps 1, 2, 3
	if laps_done == 0:
		hud_state.turn_arc_opacity = 1.0
		hud_state.pass_label = "Lap 1 / 3: Full Aids (100%)"
	elif laps_done == 1:
		hud_state.turn_arc_opacity = 0.5
		hud_state.pass_label = "Lap 2 / 3: Half Aids (50%)"
	else:
		hud_state.turn_arc_opacity = 0.0
		hud_state.pass_label = "Lap 3 / 3: Headlights Only (0%)"

	# Pure-pursuit target along Figure-8 spline for ghost stick guidance
	var look_samp: TrackData.SplineSample = world.track.sample_point(pk.track_s + 4.4)
	var g: Vector2 = _compute_ghost_to_target(pk, look_samp.pos, 0.80)
	hud_state.ghost_throttle = g.x
	hud_state.ghost_steer = g.y
	hud_state.ghost_active = (laps_done == 0) and not hud_state.completed

	# Highlight next Figure-8 checkpoint gate cleanly
	if not cps.is_empty():
		var next_cp_idx: int = clampi(pk.checkpoints_cleared, 0, cps.size() - 1)
		var next_cp: TrackData.CheckpointDef = cps[next_cp_idx]
		hud_state.world_markers.append({
			"type": "gate",
			"pos": next_cp.center,
			"yaw": atan2(next_cp.forward.y, next_cp.forward.x),
			"radius": next_cp.half_width,
			"width": next_cp.half_width * 2.0,
			"active": not hud_state.completed,
			"done": false,
			"id": next_cp.id,
			"hold_progress": 0.0,
			"label": "CP %d" % (next_cp_idx + 1),
		})

	if laps_done == 0:
		hud_state.prompt_text = "Away, turn, toward, turn! Feel the Figure-8 rhythm!"
		hud_state.sub_prompt = "Lap 1 of 3 - Full Blue/Orange turn arcs."
	elif laps_done == 1:
		hud_state.prompt_text = "Smooth flow through the crossover! Turn arcs faded to 50%."
		hud_state.sub_prompt = "Lap 2 of 3 - Keep steady partial steering."
	else:
		hud_state.prompt_text = "Final lap - headlights only! You are mastering the Figure-8!"
		hud_state.sub_prompt = "Lap 3 of 3 - Zero ground aids."


func _refresh_hud_lesson_5(world: RaceWorld, pk: KartPhysics.KartState) -> void:
	var hold_frac: float = clampf(_garage_hold_timer / L5_GARAGE_HOLD_SEC, 0.0, 1.0)
	hud_state.objectives_total = _slalom_gates.size() + 1
	hud_state.objectives_done = _slalom_gate_idx + (1 if hud_state.completed else 0)
	hud_state.step_progress = clampf(
		(float(_slalom_gate_idx) + (hold_frac if _garage_phase else 0.0)) / float(hud_state.objectives_total),
		0.0, 1.0
	)
	hud_state.turn_arc_opacity = 0.65
	hud_state.ghost_active = not hud_state.completed

	for i: int in range(_slalom_gates.size()):
		var sg: Dictionary = _slalom_gates[i]
		hud_state.world_markers.append({
			"type": "gate",
			"pos": sg["pos"],
			"yaw": float(sg["yaw"]),
			"radius": float(sg["width"]) * 0.5,
			"width": float(sg["width"]),
			"active": (not _garage_phase) and (i == _slalom_gate_idx) and not hud_state.completed,
			"done": bool(sg["done"]),
			"id": int(sg["id"]),
			"hold_progress": 1.0 if bool(sg["done"]) else 0.0,
			"label": "SLALOM %d" % (i + 1),
		})

	# Always display the blue garage bay marker (pulsing active once slalom finishes)
	hud_state.world_markers.append({
		"type": "garage",
		"pos": _garage_center,
		"yaw": _garage_entry_yaw,
		"radius": _garage_size.x * 0.5,
		"width": _garage_size.x,
		"depth": _garage_size.y,
		"size": _garage_size,
		"active": _garage_phase and not hud_state.completed,
		"done": hud_state.completed,
		"id": 99,
		"hold_progress": hold_frac if _garage_phase else 0.0,
		"label": "GARAGE",
	})

	if not _garage_phase and _slalom_gate_idx < _slalom_gates.size():
		var target_sg: Dictionary = _slalom_gates[_slalom_gate_idx]
		var sg_pos: Vector2 = target_sg["pos"]
		var sg_fwd: Vector2 = target_sg["forward"]
		var along_d: float = (pk.pos - sg_pos).dot(sg_fwd)
		# Classic slalom line: shift laterally early (before the cone), then glide straight through
		var aim_pos: Vector2 = (sg_pos - sg_fwd * 1.65) if along_d < -1.8 else (sg_pos + sg_fwd * 0.45)
		var g: Vector2 = _compute_ghost_to_target(pk, aim_pos, 0.52)
		hud_state.ghost_throttle = g.x
		hud_state.ghost_steer = g.y
		hud_state.prompt_text = "Slow and steady around each cone (%d / 5)!" % (_slalom_gate_idx + 1)
		if _slalom_gates_skipped > 0:
			hud_state.sub_prompt = "Missed a gate - keep weaving forward to the next cone!"
		else:
			hud_state.sub_prompt = "Bumping a cone just tips it gently - keep weaving!"
	elif _garage_phase and not hud_state.completed:
		var in_bay: bool = world.track.is_point_in_garage_bay(pk.pos, 0.0)
		var dist_bay: float = pk.pos.distance_to(_garage_center)
		var approach_pt := Vector2(_garage_center.x - 2.4, -7.8)
		var steer_target: Vector2 = _garage_center
		# Guide to a comfortable turn-in point before swinging 90 deg south into the doorway
		if not in_bay and pk.pos.x < _garage_center.x - 2.6 and pk.pos.y > -10.5:
			steer_target = approach_pt
		var g_park: Vector2 = _compute_ghost_to_stop_point(pk, steer_target, 1.35, L5_GARAGE_SPEED_MAX)
		if in_bay:
			g_park = _compute_ghost_to_stop_point(pk, _garage_center, 1.6, L5_GARAGE_SPEED_MAX)
		hud_state.ghost_throttle = g_park.x
		hud_state.ghost_steer = g_park.y

		if in_bay and absf(pk.speed) < L5_GARAGE_SPEED_MAX:
			hud_state.prompt_text = "Nice parking! Hold still inside the blue garage..."
			hud_state.sub_prompt = "Parked %.1f / %.1f s" % [_garage_hold_timer, L5_GARAGE_HOLD_SEC]
			hud_state.callout_text = "HOLD STILL! %.0f%%" % (hold_frac * 100.0)
			hud_state.callout_sub = "Parked in the blue garage!"
			hud_state.callout_color = "green"
			hud_state.callout_cue_id = "hold_still"
		elif in_bay:
			hud_state.prompt_text = "BRAKE! Stop inside the blue garage!"
			hud_state.sub_prompt = "Hold still for 1 second to finish."
			hud_state.callout_text = "BRAKE! STOP IN GARAGE!"
			hud_state.callout_sub = "Come to a gentle stop inside the blue box!"
			hud_state.callout_color = "red"
			hud_state.callout_cue_id = "brake_garage"
		elif dist_bay < 6.5 and absf(pk.speed) > 0.9:
			hud_state.prompt_text = "Slow down and steer gently into the blue garage!"
			hud_state.sub_prompt = "Brake to a stop inside the blue parking bay."
			hud_state.callout_text = "SLOW DOWN! PARK HERE!"
			hud_state.callout_sub = "Steer into the blue garage and brake!"
			hud_state.callout_color = "amber"
			hud_state.callout_cue_id = "slow_park"
		else:
			hud_state.prompt_text = "Slalom done! Drive or reverse gently into the blue garage!"
			hud_state.sub_prompt = "South-west driveway bay - hold still for 1 s."
			hud_state.callout_text = "PARK IN THE BLUE GARAGE!"
			hud_state.callout_sub = "Drive gently into the blue 'P' bay and stop!"
			hud_state.callout_color = "blue"
			hud_state.callout_cue_id = "park_garage"


func _refresh_hud_lesson_6(world: RaceWorld, pk: KartPhysics.KartState) -> void:
	var laps_done: int = clampi(pk.lap - 1, 0, 3)
	var cps: Array[TrackData.CheckpointDef] = world.track.get_checkpoints()
	var cp_total: int = maxi(cps.size(), 1)
	var cp_frac: float = float(pk.checkpoints_cleared) / float(cp_total)

	hud_state.objectives_done = laps_done
	hud_state.objectives_total = 3
	hud_state.step_progress = clampf((float(laps_done) + cp_frac) / 3.0, 0.0, 1.0)
	hud_state.turn_arc_opacity = 0.0
	hud_state.ghost_active = false

	if world.race_state == SimConstants.RaceState.COUNTDOWN:
		hud_state.prompt_text = "Get ready to race Penny and Wilber!"
		hud_state.sub_prompt = "3 laps - collect Turbo Stars and Bubble Shields!"
	else:
		var rank_word: String = "1st" if pk.rank == 1 else ("2nd" if pk.rank == 2 else "3rd")
		hud_state.prompt_text = "Backyard Fun Race! Lap %d / 3 - %s Place!" % [mini(pk.lap, 3), rank_word]
		hud_state.sub_prompt = "Finish all 3 laps to win your Junior Tux Driver badge!"
		if pk.held_powerup != SimConstants.PowerupType.NONE:
			hud_state.callout_text = "USE %s!" % SimConstants.powerup_name(pk.held_powerup).to_upper()
			hud_state.callout_sub = "Press Space or your controller Power-Up button!"
			hud_state.callout_color = "gold"
			hud_state.callout_cue_id = "use_powerup"
		elif pk.lap == 3 and pk.checkpoints_cleared == 0:
			hud_state.callout_text = "FINAL LAP! GO TUX!"
			hud_state.callout_sub = "Finish strong for your Junior Tux Driver badge!"
			hud_state.callout_color = "green"
			hud_state.callout_cue_id = "final_lap"


# ==============================================================================
# Helpers: Placement, Gate Crossing, Ghost Stick Calculation, Events
# ==============================================================================

func _place_player_kart(world: RaceWorld, pos: Vector2, yaw: float) -> void:
	var pk: KartPhysics.KartState = world.get_kart(0)
	if pk == null or world.track == null:
		return
	var proj: TrackData.ProjectionResult = world.track.project_point(pos)
	pk.reset_at(pos, yaw, proj.s)
	pk.track_progress = proj.progress
	pk.orientation = KartPhysics.classify_orientation(pk.forward_2d(), world.camera_forward_2d)
	_prev_kart_pos = pos


## Compute recommended (ghost_throttle, ghost_steer) for driving smoothly toward target_pos.
## Returns Vector2(throttle, steer) where steer < 0 = Blue (car-left), steer > 0 = Orange (car-right).
static func _compute_ghost_to_target(
	pk: KartPhysics.KartState,
	target_pos: Vector2,
	cruise_throttle: float = 0.70
) -> Vector2:
	var to_target: Vector2 = target_pos - pk.pos
	if to_target.length_squared() < 0.01:
		return Vector2.ZERO
	var desired_yaw: float = atan2(to_target.y, to_target.x)
	var yaw_err: float = wrapf(desired_yaw - pk.yaw, -PI, PI)

	# Positive steer turns car-RIGHT (negative omega when moving forward)
	var steer: float = clampf(-yaw_err * 1.45, -1.0, 1.0)
	var abs_err: float = absf(yaw_err)
	var throttle: float = cruise_throttle
	if abs_err > 1.2:
		throttle = cruise_throttle * 0.48
	elif abs_err > 0.55:
		throttle = cruise_throttle * 0.72
	return Vector2(clampf(throttle, -1.0, 1.0), steer)


## Compute recommended (ghost_throttle, ghost_steer) for approaching and stopping cleanly at a pad/bay.
static func _compute_ghost_to_stop_point(
	pk: KartPhysics.KartState,
	target_pos: Vector2,
	stop_radius: float,
	stop_speed_max: float
) -> Vector2:
	var to_target: Vector2 = target_pos - pk.pos
	var dist: float = to_target.length()
	var fwd_dot: float = to_target.dot(pk.forward_2d())

	if dist <= stop_radius * 0.92:
		# Inside target zone: guide stick to neutral (or gentle counter-brake if still rolling fast)
		if pk.speed > stop_speed_max:
			return Vector2(-clampf(pk.speed * 0.25, 0.15, 0.55), 0.0)
		if pk.speed < -stop_speed_max:
			return Vector2(clampf(-pk.speed * 0.25, 0.15, 0.55), 0.0)
		return Vector2.ZERO

	# If target is directly behind us at short range, guide gentle reverse with inverted yaw steer
	if fwd_dot < -0.5 and dist < 5.5:
		var back_yaw: float = atan2(-to_target.y, -to_target.x)
		var back_err: float = wrapf(back_yaw - pk.yaw, -PI, PI)
		# While reversing (v < 0), omega = -(v/L)*tan(delta) = +(|v|/L)*tan(delta),
		# so positive steer increases yaw (flips sign relative to forward!)
		var rev_steer: float = clampf(back_err * 1.4, -1.0, 1.0)
		return Vector2(-0.40, rev_steer)

	var desired_yaw: float = atan2(to_target.y, to_target.x)
	var yaw_err: float = wrapf(desired_yaw - pk.yaw, -PI, PI)
	var steer: float = clampf(-yaw_err * 1.45, -1.0, 1.0)

	# Compute ESC drag-brake stopping distance: d_stop = v^2 / (2 * DRAG_BRAKE)
	var drag_stop_dist: float = (pk.speed * pk.speed) / (2.0 * SimConstants.DRAG_BRAKE)
	var throttle: float
	if dist <= drag_stop_dist + 0.55:
		throttle = 0.0 if pk.speed < 2.2 else -0.25
	elif dist < 4.0:
		throttle = 0.42
	else:
		throttle = 0.68
	return Vector2(clampf(throttle, -1.0, 1.0), steer)


static func _check_gate_passed(
	prev_pos: Vector2,
	curr_pos: Vector2,
	gate: Dictionary,
	min_fwd: float = -0.35
) -> bool:
	var g_pos: Vector2 = gate["pos"]
	var g_fwd: Vector2 = gate["forward"]
	var g_right: Vector2 = gate["right"]
	var half_w: float = float(gate["width"]) * 0.5 + 0.35

	if min_fwd <= 0.0:
		var p0: Vector2 = g_pos - g_right * half_w
		var p1: Vector2 = g_pos + g_right * half_w
		var move: Vector2 = curr_pos - prev_pos
		if move.length_squared() > 0.000001 and move.dot(g_fwd) > 0.0:
			if _segments_intersect(prev_pos, curr_pos, p0, p1):
				return true

	# Forgiving proximity zone through/past the gate plane
	var rel: Vector2 = curr_pos - g_pos
	var fwd_d: float = rel.dot(g_fwd)
	var lat_d: float = absf(rel.dot(g_right))
	return fwd_d >= min_fwd and fwd_d <= 1.65 and lat_d <= half_w


static func _segments_intersect(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> bool:
	var r: Vector2 = a1 - a0
	var s: Vector2 = b1 - b0
	var denom: float = r.x * s.y - r.y * s.x
	if absf(denom) < 0.000001:
		return false
	var qp: Vector2 = b0 - a0
	var t: float = (qp.x * s.y - qp.y * s.x) / denom
	var u: float = (qp.x * r.y - qp.y * r.x) / denom
	return t > 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0


static func _point_segment_distance(pt: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.000001:
		return pt.distance_to(a)
	var u: float = clampf((pt - a).dot(ab) / len_sq, 0.0, 1.0)
	return pt.distance_to(a + ab * u)


static func _count_done(items: Array[Dictionary]) -> int:
	var c: int = 0
	for it: Dictionary in items:
		if bool(it.get("done", false)):
			c += 1
	return c


static func _find_first_undone(items: Array[Dictionary]) -> int:
	for i: int in range(items.size()):
		if not bool(items[i].get("done", false)):
			return i
	return -1


func _emit_event(
	kind: String,
	kart_id: int,
	pos: Vector2,
	vfx: String,
	extra: Dictionary = {}
) -> void:
	events.append({
		"tick": _lesson_tick,
		"kind": kind,
		"kart_id": kart_id,
		"pos": pos,
		"vfx": vfx,
		"extra": extra,
	})
