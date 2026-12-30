extends SceneTree

## Comprehensive headless unit & loopback integration test suite for:
##   - LessonManager (all 6 interactive RC Driving School lessons + progress.json)
##   - LanMultiplayer (UDP discovery beacons, 12-byte input frames, localhost host/client
##     lobby handshake, authoritative RaceWorld stepping, 25 Hz snapshots, 80 ms interpolation)
##
## Run with:
##   $GODOT_BIN --headless --path game --script res://tests/test_lessons_net.gd

const TEST_PROGRESS_PATH: String = "user://test_lessons_progress_roundtrip.json"
const TEST_DISCOVERY_PORT: int = 45971
const TEST_GAME_PORT: int = 45972

var passed: int = 0
var failed: int = 0


func _init() -> void:
	var start_usec: int = Time.get_ticks_usec()
	print("=== Super Tux Kids (STK) Lessons & LAN Multiplayer Headless Test Suite ===")

	_test_lesson_1_straight_and_stop()
	_test_lesson_2_gentle_corners()
	_test_lesson_3_the_flip_and_ghost_signs()
	_test_lesson_4_figure8_mastery()
	_test_lesson_5_cone_slalom_and_garage()
	_test_lesson_6_backyard_fun_race_and_badge()
	_test_progress_save_load_and_unlocks()
	_test_lan_codecs_and_12byte_input_frame()
	_test_lan_localhost_loopback_end_to_end()
	_test_round1_lessons_and_lan_regressions()
	_test_round2_lan_regressions()

	var elapsed_ms: float = float(Time.get_ticks_usec() - start_usec) / 1000.0
	print("\n=== Summary: %d passed, %d failed (%.1f ms) ===" % [passed, failed, elapsed_ms])
	quit(0 if failed == 0 else 1)


func _expect(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  [PASS] %s" % label)
	else:
		failed += 1
		print("  [FAIL] %s %s" % [label, ("(" + detail + ")") if detail != "" else ""])


func _has_event(evs: Array[Dictionary], kind: String) -> bool:
	for e: Dictionary in evs:
		if String(e.get("kind", "")) == kind:
			return true
	return false


func _count_events(evs: Array[Dictionary], kind: String) -> int:
	var c: int = 0
	for e: Dictionary in evs:
		if String(e.get("kind", "")) == kind:
			c += 1
	return c


## Simple deterministic waypoint driver matching real car-relative Ackermann steering.
func _steer_toward(pk: KartPhysics.KartState, target: Vector2, gain: float = 1.65) -> float:
	var to_t: Vector2 = target - pk.pos
	if to_t.length_squared() < 0.0001:
		return 0.0
	var des_yaw: float = atan2(to_t.y, to_t.x)
	var err: float = wrapf(des_yaw - pk.yaw, -PI, PI)
	return clampf(-err * gain, -1.0, 1.0)


func _find_active_marker(markers: Array[Dictionary], mtype: String = "") -> Dictionary:
	for m: Dictionary in markers:
		if bool(m.get("active", false)):
			if mtype == "" or String(m.get("type", "")) == mtype:
				return m
	return {}


# ==============================================================================
# [1] Lesson 1: Straight and Stop
# ==============================================================================

func _test_lesson_1_straight_and_stop() -> void:
	print("\n[1] Lesson 1: Straight and Stop (3 green pads, < 0.4 u/s hold 0.6 s)")
	var world := RaceWorld.new()
	var mgr := LessonManager.new(TEST_PROGRESS_PATH)
	var hud: LessonManager.LessonHudState = mgr.start_lesson(1, world)

	_expect(
		world.track.track_id == "backyard_oval"
		and world.governor_index == SimConstants.GovernorLevel.TURTLE
		and hud.turn_arc_opacity == 1.0
		and hud.ghost_active
		and hud.objectives_total == 3
		and hud.world_markers.size() == 3,
		"Lesson 1 starts on backyard_oval at Turtle 25% with 3 stop_pad markers and 100% aids"
	)

	# Verify driving fast through Pad 1 without stopping does NOT claim it
	var pk: KartPhysics.KartState = world.get_kart(0)
	var pad0_pos: Vector2 = hud.world_markers[0]["pos"]
	var drove_through_fast: bool = false
	for _t: int in range(180):
		world.step({0: KartPhysics.KartInput.from_values(1.0, 0.0)}, SimConstants.FIXED_DT)
		hud = mgr.update(world, SimConstants.FIXED_DT)
		if pk.pos.x > pad0_pos.x + 2.5:
			drove_through_fast = true
			break
	_expect(
		drove_through_fast and hud.objectives_done == 0,
		"Lesson 1 does not claim a stop pad when blasting past above 0.4 u/s",
		"done=%d speed=%.2f" % [hud.objectives_done, pk.speed]
	)

	# Restart cleanly and drive smoothly into all 3 pads, stopping and holding 0.6 s in each
	hud = mgr.start_lesson(1, world)
	pk = world.get_kart(0)
	var all_events: Array[Dictionary] = []

	for _step: int in range(1800):
		if hud.completed:
			break
		var target_m: Dictionary = _find_active_marker(hud.world_markers, "stop_pad")
		var inp := KartPhysics.KartInput.new()
		if not target_m.is_empty():
			var tpos: Vector2 = target_m["pos"]
			var trad: float = float(target_m["radius"])
			var dist: float = pk.pos.distance_to(tpos)
			if dist <= trad * 0.72:
				inp.throttle = -0.5 if pk.speed > 0.25 else (0.25 if pk.speed < -0.25 else 0.0)
				inp.steer = 0.0
			else:
				inp.steer = _steer_toward(pk, tpos, 1.8)
				var stop_d: float = (pk.speed * pk.speed) / (2.0 * SimConstants.DRAG_BRAKE)
				inp.throttle = 0.0 if dist <= stop_d + 0.35 else (0.75 if dist > 3.0 else 0.42)
		world.step({0: inp}, SimConstants.FIXED_DT)
		hud = mgr.update(world, SimConstants.FIXED_DT)
		all_events.append_array(mgr.consume_events())

	_expect(
		hud.completed
		and hud.objectives_done == 3
		and hud.stars_earned == 3
		and _count_events(all_events, "star_collect") == 3
		and _has_event(all_events, "lesson_complete"),
		"Lesson 1 completes all 3 stop pads cleanly with 3 stars and SFX events",
		"done=%d/%d stars=%d bumps=%d" % [hud.objectives_done, hud.objectives_total, hud.stars_earned, hud.wall_bumps]
	)


# ==============================================================================
# [2] Lesson 2: Gentle Corners (8 gold stars)
# ==============================================================================

func _test_lesson_2_gentle_corners() -> void:
	print("\n[2] Lesson 2: Gentle Corners (8 floating gold stars)")
	var world := RaceWorld.new()
	var mgr := LessonManager.new(TEST_PROGRESS_PATH)
	var hud: LessonManager.LessonHudState = mgr.start_lesson(2, world)
	var pk: KartPhysics.KartState = world.get_kart(0)

	_expect(
		hud.objectives_total == 8
		and hud.world_markers.size() == 8
		and String(hud.world_markers[0]["type"]) == "star"
		and hud.turn_arc_opacity == 1.0
		and hud.ghost_active,
		"Lesson 2 spawns 8 floating gold stars with full turn arcs and ghost stick"
	)

	var all_events: Array[Dictionary] = []
	for _step: int in range(2400):
		if hud.completed:
			break
		var target_m: Dictionary = _find_active_marker(hud.world_markers, "star")
		var inp := KartPhysics.KartInput.new()
		if not target_m.is_empty():
			var tpos: Vector2 = target_m["pos"]
			inp.steer = _steer_toward(pk, tpos, 1.85)
			inp.throttle = 0.85 if absf(inp.steer) < 0.45 else 0.65
		world.step({0: inp}, SimConstants.FIXED_DT)
		hud = mgr.update(world, SimConstants.FIXED_DT)
		all_events.append_array(mgr.consume_events())

	_expect(
		hud.completed
		and hud.objectives_done == 8
		and hud.stars_earned == 3
		and _count_events(all_events, "star_collect") == 8
		and _has_event(all_events, "lesson_complete"),
		"Lesson 2 collects all 8 gold stars smoothly with 3 stars",
		"done=%d/%d stars=%d bumps=%d" % [hud.objectives_done, hud.objectives_total, hud.stars_earned, hud.wall_bumps]
	)


# ==============================================================================
# [3] Lesson 3: The Flip! (3 progressive TOWARD passes A/B/C + ghost sign test)
# ==============================================================================

func _test_lesson_3_the_flip_and_ghost_signs() -> void:
	print("\n[3] Lesson 3: The Flip! (TOWARD orientation, ghost stick signs, arc fade 1.0->0.5->0.0)")
	var world := RaceWorld.new()
	var mgr := LessonManager.new(TEST_PROGRESS_PATH)
	var hud: LessonManager.LessonHudState = mgr.start_lesson(3, world)
	var pk: KartPhysics.KartState = world.get_kart(0)

	_expect(
		pk.orientation == SimConstants.OrientationState.TOWARD
		and not hud.chase_cam_allowed
		and hud.objectives_total == 9
		and is_equal_approx(hud.turn_arc_opacity, 1.0)
		and hud.ghost_active,
		"Lesson 3 spawns facing TOWARD camera with Chase Cam blocked and Pass A = 100% aids",
		"orient=%d chase=%s arc=%.2f" % [int(pk.orientation), str(hud.chase_cam_allowed), hud.turn_arc_opacity]
	)

	# Explicit ghost-stick orientation reversal sign test while facing pure SOUTH (-Y, TOWARD):
	var south_kart := KartPhysics.KartState.new()
	south_kart.pos = Vector2(-18.0, 2.0)
	south_kart.yaw = -PI * 0.5  # Facing pure -Y (TOWARD driver's stand)
	var ghost_to_screen_left: Vector2 = LessonManager._compute_ghost_to_target(south_kart, Vector2(-19.6, -1.0), 0.7)
	var ghost_to_screen_right: Vector2 = LessonManager._compute_ghost_to_target(south_kart, Vector2(-16.4, -1.0), 0.7)
	_expect(
		ghost_to_screen_left.y > 0.25 and ghost_to_screen_right.y < -0.25,
		"TOWARD ghost stick flips correctly: screen-LEFT -> +steer (Orange/Right), screen-RIGHT -> -steer (Blue/Left)",
		"to_screen_left=%.3f to_screen_right=%.3f" % [ghost_to_screen_left.y, ghost_to_screen_right.y]
	)

	# Drive through all 3 progressive passes (A = 1.0, B = 0.5, C = 0.0)
	var saw_pass_a_arc: bool = false
	var saw_pass_b_arc: bool = false
	var saw_pass_b_ghost_off_when_aligned: bool = false
	var saw_pass_b_ghost_on_when_offline: bool = false
	var saw_pass_c_arc_zero: bool = false
	var saw_pass_c_ghost_off: bool = true
	var tested_pass_b_offline: bool = false
	var all_events: Array[Dictionary] = []

	for _step: int in range(3600):
		if hud.completed:
			break
		if hud.pass_index == 0 and is_equal_approx(hud.turn_arc_opacity, 1.0):
			saw_pass_a_arc = true
		elif hud.pass_index == 1:
			if is_equal_approx(hud.turn_arc_opacity, 0.5):
				saw_pass_b_arc = true
			if not hud.ghost_active:
				saw_pass_b_ghost_off_when_aligned = true
			# Briefly test Pass B off-line ghost activation by nudging heading off-line once
			if not tested_pass_b_offline and hud.objectives_done == 4:
				tested_pass_b_offline = true
				var saved_yaw: float = pk.yaw
				pk.yaw = wrapf(pk.yaw + 0.55, -PI, PI)
				hud = mgr.update(world, 0.0)
				if hud.ghost_active:
					saw_pass_b_ghost_on_when_offline = true
				pk.yaw = saved_yaw
				hud = mgr.update(world, 0.0)
		elif hud.pass_index == 2:
			if is_equal_approx(hud.turn_arc_opacity, 0.0):
				saw_pass_c_arc_zero = true
			if hud.ghost_active:
				saw_pass_c_ghost_off = false

		var target_m: Dictionary = _find_active_marker(hud.world_markers, "gate")
		var inp := KartPhysics.KartInput.new()
		if not target_m.is_empty():
			var tpos: Vector2 = target_m["pos"]
			inp.steer = _steer_toward(pk, tpos, 2.0)
			inp.throttle = 0.78
		world.step({0: inp}, SimConstants.FIXED_DT)
		hud = mgr.update(world, SimConstants.FIXED_DT)
		all_events.append_array(mgr.consume_events())

	_expect(
		saw_pass_a_arc and saw_pass_b_arc and saw_pass_c_arc_zero and saw_pass_c_ghost_off,
		"Lesson 3 fades turn arcs 1.0 -> 0.5 -> 0.0 across Passes A, B, C with zero ghost on Pass C",
		"A=%s B=%s C0=%s CghostOff=%s" % [str(saw_pass_a_arc), str(saw_pass_b_arc), str(saw_pass_c_arc_zero), str(saw_pass_c_ghost_off)]
	)
	_expect(
		saw_pass_b_ghost_off_when_aligned and saw_pass_b_ghost_on_when_offline,
		"Lesson 3 Pass B hides ghost stick when on-line and activates it when drifting off-line",
		"off_aligned=%s on_offline=%s" % [str(saw_pass_b_ghost_off_when_aligned), str(saw_pass_b_ghost_on_when_offline)]
	)
	_expect(
		hud.completed
		and hud.objectives_done == 9
		and hud.stars_earned == 3
		and _count_events(all_events, "checkpoint_ding") == 9
		and _has_event(all_events, "lesson_complete"),
		"Lesson 3 clears all 9 TOWARD gates with 3-star mastery",
		"done=%d/9 stars=%d bumps=%d" % [hud.objectives_done, hud.stars_earned, hud.wall_bumps]
	)

	# Verify Chase Cam usage blocks 3-star mastery in Lesson 3
	var mgr_chase := LessonManager.new(TEST_PROGRESS_PATH)
	hud = mgr_chase.start_lesson(3, world)
	pk = world.get_kart(0)
	mgr_chase.notify_camera_mode(SimConstants.CameraMode.CHASE_CAM)
	for _step: int in range(3600):
		if hud.completed:
			break
		var target_m: Dictionary = _find_active_marker(hud.world_markers, "gate")
		var inp := KartPhysics.KartInput.new()
		if not target_m.is_empty():
			inp.steer = _steer_toward(pk, target_m["pos"], 2.0)
			inp.throttle = 0.78
		world.step({0: inp}, SimConstants.FIXED_DT)
		hud = mgr_chase.update(world, SimConstants.FIXED_DT)
	_expect(
		hud.completed and hud.chase_cam_used and hud.stars_earned <= 2,
		"Lesson 3 caps stars at <= 2 when Chase Cam is used",
		"stars=%d chase_used=%s" % [hud.stars_earned, str(hud.chase_cam_used)]
	)


# ==============================================================================
# [4] Lesson 4: Figure-8 Mastery (3 continuous laps, auto-fade 100->50->0%)
# ==============================================================================

func _test_lesson_4_figure8_mastery() -> void:
	print("\n[4] Lesson 4: Figure-8 Mastery (3 continuous laps, auto-fade 1.0 -> 0.5 -> 0.0)")
	var world := RaceWorld.new()
	var mgr := LessonManager.new(TEST_PROGRESS_PATH)
	var hud: LessonManager.LessonHudState = mgr.start_lesson(4, world)
	var pk: KartPhysics.KartState = world.get_kart(0)

	_expect(
		world.track.track_id == "backyard_figure8"
		and world.governor_index == SimConstants.GovernorLevel.CRUISER
		and is_equal_approx(hud.turn_arc_opacity, 1.0),
		"Lesson 4 configures backyard_figure8 at Backyard Cruiser 45% with Lap 1 arcs = 100%"
	)

	var pilot := AIDriver.new(0, 0, "StudentPilot")
	pilot.base_lane_offset = 0.0
	var saw_lap1_100: bool = false
	var saw_lap2_50: bool = false
	var saw_lap3_0: bool = false
	var all_events: Array[Dictionary] = []

	for _step: int in range(6000):
		if hud.completed:
			break
		if pk.lap == 1 and is_equal_approx(hud.turn_arc_opacity, 1.0):
			saw_lap1_100 = true
		elif pk.lap == 2 and is_equal_approx(hud.turn_arc_opacity, 0.5):
			saw_lap2_50 = true
		elif pk.lap == 3 and is_equal_approx(hud.turn_arc_opacity, 0.0):
			saw_lap3_0 = true

		var inp: KartPhysics.KartInput = pilot.compute_input(pk, world.track, world.powerups, world.karts, SimConstants.FIXED_DT)
		world.step({0: inp}, SimConstants.FIXED_DT)
		hud = mgr.update(world, SimConstants.FIXED_DT)
		all_events.append_array(mgr.consume_events())

	_expect(
		hud.completed
		and saw_lap1_100 and saw_lap2_50 and saw_lap3_0
		and hud.objectives_done == 3
		and hud.stars_earned == 3
		and _has_event(all_events, "lesson_complete"),
		"Lesson 4 completes 3 Figure-8 laps fading arcs 1.0 -> 0.5 -> 0.0 with 3 stars",
		"done=%d/3 stars=%d l1=%s l2=%s l3=%s bumps=%d" % [
			hud.objectives_done, hud.stars_earned, str(saw_lap1_100), str(saw_lap2_50), str(saw_lap3_0), hud.wall_bumps
		]
	)


# ==============================================================================
# [5] Lesson 5: Cone Slalom & Garage Parking (5 cones + 1.5 s garage bay hold)
# ==============================================================================

func _test_lesson_5_cone_slalom_and_garage() -> void:
	print("\n[5] Lesson 5: Cone Slalom & Garage Parking (5 slalom gates + 1.5 s blue garage hold)")
	var world := RaceWorld.new()
	var mgr := LessonManager.new(TEST_PROGRESS_PATH)
	var hud: LessonManager.LessonHudState = mgr.start_lesson(5, world)
	var pk: KartPhysics.KartState = world.get_kart(0)

	_expect(
		world.track.track_id == "backyard_oval"
		and world.track.is_garage_bay_open()
		and world.cones.size() == 5
		and hud.objectives_total == 6,
		"Lesson 5 opens Driveway Garage bay and places 5 slalom cones (6 total objectives)"
	)

	var garage_center: Vector2 = world.track.get_garage_bay()["center"]
	var west_mid_wp := Vector2(-18.0, 0.0)
	var curve_exit_wp := Vector2(-11.2, -8.8)
	var turnin_waypoint := Vector2(garage_center.x - 2.3, -8.0)
	var entry_waypoint := Vector2(garage_center.x, -11.4)
	var park_stage: int = 0  # 0 = West apex, 1 = SW curve exit, 2 = turn-in, 3 = doorway, 4 = bay centre
	var all_events: Array[Dictionary] = []

	for _step: int in range(4800):
		if hud.completed:
			break
		var inp := KartPhysics.KartInput.new()
		var active_gate: Dictionary = _find_active_marker(hud.world_markers, "gate")
		if not active_gate.is_empty():
			# Phase 1: follow LessonManager's own slalom ghost stick (early turn-in around each cone!)
			inp.steer = hud.ghost_steer
			inp.throttle = 0.46
		else:
			# Phase 2: cruise around West bend into blue garage and hold stopped 1.5 s
			var in_bay: bool = world.track.is_point_in_garage_bay(pk.pos, 0.25)
			if in_bay:
				inp.steer = 0.0
				inp.throttle = -0.55 if pk.speed > 0.15 else (0.25 if pk.speed < -0.15 else 0.0)
			else:
				if park_stage == 0 and pk.pos.distance_to(west_mid_wp) < 2.2:
					park_stage = 1
				if park_stage == 1 and pk.pos.distance_to(curve_exit_wp) < 2.0:
					park_stage = 2
				if park_stage == 2 and pk.pos.distance_to(turnin_waypoint) < 1.35:
					park_stage = 3
				if park_stage == 3 and pk.pos.distance_to(entry_waypoint) < 1.15:
					park_stage = 4
				var nav_target: Vector2
				match park_stage:
					0:
						nav_target = west_mid_wp
					1:
						nav_target = curve_exit_wp
					2:
						nav_target = turnin_waypoint
					3:
						nav_target = entry_waypoint
					_:
						nav_target = garage_center
				inp.steer = _steer_toward(pk, nav_target, 2.4)
				inp.throttle = 0.55 if park_stage <= 2 else (0.28 if pk.speed < 1.4 else 0.0)
		world.step({0: inp}, SimConstants.FIXED_DT)
		hud = mgr.update(world, SimConstants.FIXED_DT)
		all_events.append_array(mgr.consume_events())

	_expect(
		hud.completed
		and hud.objectives_done == 6
		and hud.cones_knocked == 0
		and hud.stars_earned == 3
		and _count_events(all_events, "checkpoint_ding") == 5
		and _has_event(all_events, "lesson_complete"),
		"Lesson 5 clean slalom + 1.5 s garage bay parking completes with 0 cones knocked and 3 stars",
		"done=%d/6 cones=%d bumps=%d stars=%d" % [hud.objectives_done, hud.cones_knocked, hud.wall_bumps, hud.stars_earned]
	)

	# Verify knocking a cone emits cone_boing, penalises smoothness slightly, and NEVER fails the child
	var mgr_bump := LessonManager.new(TEST_PROGRESS_PATH)
	hud = mgr_bump.start_lesson(5, world)
	pk = world.get_kart(0)
	var sim_evs: Array[Dictionary] = []
	var aimed_first_cone: bool = false
	park_stage = 0

	for _step: int in range(4800):
		if hud.completed:
			break
		var inp := KartPhysics.KartInput.new()
		var active_gate: Dictionary = _find_active_marker(hud.world_markers, "gate")
		if not active_gate.is_empty():
			if not aimed_first_cone and pk.cone_hits == 0:
				# Intentionally nudge cone 0!
				inp.steer = _steer_toward(pk, world.cones[0].home_pos, 2.2)
				inp.throttle = 0.72
				if pk.cone_hits > 0:
					aimed_first_cone = true
			else:
				aimed_first_cone = true
				inp.steer = hud.ghost_steer
				inp.throttle = 0.46
		else:
			var in_bay: bool = world.track.is_point_in_garage_bay(pk.pos, 0.25)
			if in_bay:
				inp.steer = 0.0
				inp.throttle = -0.55 if pk.speed > 0.15 else (0.25 if pk.speed < -0.15 else 0.0)
			else:
				if park_stage == 0 and pk.pos.distance_to(west_mid_wp) < 2.2:
					park_stage = 1
				if park_stage == 1 and pk.pos.distance_to(curve_exit_wp) < 2.0:
					park_stage = 2
				if park_stage == 2 and pk.pos.distance_to(turnin_waypoint) < 1.35:
					park_stage = 3
				if park_stage == 3 and pk.pos.distance_to(entry_waypoint) < 1.15:
					park_stage = 4
				var nav_target: Vector2
				match park_stage:
					0:
						nav_target = west_mid_wp
					1:
						nav_target = curve_exit_wp
					2:
						nav_target = turnin_waypoint
					3:
						nav_target = entry_waypoint
					_:
						nav_target = garage_center
				inp.steer = _steer_toward(pk, nav_target, 2.4)
				inp.throttle = 0.55 if park_stage <= 2 else (0.28 if pk.speed < 1.4 else 0.0)
		world.step({0: inp}, SimConstants.FIXED_DT)
		sim_evs.append_array(world.consume_events())
		hud = mgr_bump.update(world, SimConstants.FIXED_DT)

	_expect(
		hud.completed
		and hud.cones_knocked >= 1
		and hud.stars_earned <= 2
		and hud.stars_earned >= 1
		and _has_event(sim_evs, "cone_boing"),
		"Lesson 5 cone bump emits cone_boing and reduces stars to <= 2 without ever failing the child",
		"completed=%s cones=%d stars=%d" % [str(hud.completed), hud.cones_knocked, hud.stars_earned]
	)

	# Verify reversing into the blue garage bay (facing +Y out of bay) also completes cleanly
	var mgr_rev := LessonManager.new(TEST_PROGRESS_PATH)
	hud = mgr_rev.start_lesson(5, world)
	pk = world.get_kart(0)
	mgr_rev._slalom_gate_idx = 5
	mgr_rev._garage_phase = true
	# Position kart just outside doorway facing NORTH (+PI/2) and reverse cleanly into bay
	pk.reset_at(Vector2(garage_center.x, -10.8), PI * 0.5, pk.track_s)
	for _step: int in range(420):
		if hud.completed:
			break
		var in_bay_r: bool = world.track.is_point_in_garage_bay(pk.pos, 0.35)
		var inp_r := KartPhysics.KartInput.new()
		if not in_bay_r:
			inp_r.throttle = -0.45
		else:
			inp_r.throttle = 0.45 if pk.speed < -0.15 else 0.0
		world.step({0: inp_r}, SimConstants.FIXED_DT)
		hud = mgr_rev.update(world, SimConstants.FIXED_DT)
	_expect(
		hud.completed and world.track.is_point_in_garage_bay(pk.pos),
		"Lesson 5 supports reversing cleanly into the blue garage bay and holding for 1.5 s",
		"completed=%s pos=%s speed=%.2f" % [str(hud.completed), str(pk.pos), pk.speed]
	)


# ==============================================================================
# [6] Lesson 6: Backyard Fun Race (vs Penny & Wilber + Junior Tux Driver badge)
# ==============================================================================

func _test_lesson_6_backyard_fun_race_and_badge() -> void:
	print("\n[6] Lesson 6: Backyard Fun Race (3 laps vs Penny & Wilber, Turbo/Bubble, Badge)")
	var world := RaceWorld.new()
	var mgr := LessonManager.new(TEST_PROGRESS_PATH)
	var hud: LessonManager.LessonHudState = mgr.start_lesson(6, world)

	var names_ok: bool = (
		world.karts.size() == 3
		and world.karts[0].display_name == "Tux"
		and world.karts[1].display_name == "Penny"
		and world.karts[2].display_name == "Wilber"
	)
	var allowed_ok: bool = (
		world.powerups.enabled
		and world.powerups.allowed_powerups.size() == 2
		and world.powerups.allowed_powerups.has(SimConstants.PowerupType.TURBO_STAR)
		and world.powerups.allowed_powerups.has(SimConstants.PowerupType.BUBBLE_SHIELD)
	)
	_expect(
		world.track.track_id == "backyard_oval"
		and world.governor_index == SimConstants.GovernorLevel.CRUISER
		and world.race_state == SimConstants.RaceState.COUNTDOWN
		and names_ok and allowed_ok,
		"Lesson 6 sets up 3-lap Backyard Cruiser race (Tux vs Penny & Wilber) with Turbo Star + Bubble Shield"
	)

	var pk: KartPhysics.KartState = world.get_kart(0)
	var race_pilot := AIDriver.new(0, 0, "Student")
	race_pilot.base_lane_offset = 0.0
	var all_events: Array[Dictionary] = []

	for _step: int in range(4200):
		if hud.completed:
			break
		var inp: KartPhysics.KartInput = race_pilot.compute_input(pk, world.track, world.powerups, world.karts, SimConstants.FIXED_DT)
		# Student uses full smooth throttle to outpace friendly AI buddies
		inp.throttle = clampf(inp.throttle * 1.05, 0.0, 1.0)
		world.step({0: inp}, SimConstants.FIXED_DT)
		hud = mgr.update(world, SimConstants.FIXED_DT)
		all_events.append_array(mgr.consume_events())

	_expect(
		hud.completed
		and pk.finished
		and hud.stars_earned >= 2
		and mgr.has_junior_driver_badge()
		and hud.badge_just_awarded
		and _has_event(all_events, "lesson_complete"),
		"Lesson 6 finishes 3 laps vs Penny & Wilber and unlocks Junior Tux Driver badge",
		"done=%s rank=%d stars=%d badge=%s" % [str(hud.completed), pk.rank, hud.stars_earned, str(mgr.has_junior_driver_badge())]
	)


# ==============================================================================
# [7] Persistent Progress Save/Load (progress.json) & Parent Unlock All
# ==============================================================================

func _test_progress_save_load_and_unlocks() -> void:
	print("\n[7] Persistent Progress (progress.json save/load roundtrip & Parent Unlock All)")
	var mgr := LessonManager.new(TEST_PROGRESS_PATH)
	mgr.reset_progress()
	_expect(
		mgr.is_lesson_unlocked(1) and not mgr.is_lesson_unlocked(2) and mgr.get_total_stars() == 0,
		"Fresh progress unlocks only Lesson 1 with 0 total stars"
	)

	mgr.best_stars[1] = 3
	mgr.best_stars[2] = 2
	mgr.best_stars[3] = 3
	mgr.best_stars[6] = 3
	mgr.junior_driver_badge = true
	_expect(
		mgr.is_lesson_unlocked(4) and not mgr.is_lesson_unlocked(5),
		"Completing Lessons 1-3 unlocks Lesson 4 while keeping Lesson 5 locked"
	)

	mgr.set_parent_unlock_all(true)
	_expect(
		mgr.is_lesson_unlocked(5) and mgr.is_lesson_unlocked(6),
		"parent_unlock_all unlocks all 6 lessons immediately"
	)

	var save_err: Error = mgr.save_progress(TEST_PROGRESS_PATH)
	var mgr2 := LessonManager.new(TEST_PROGRESS_PATH)
	var load_err: Error = mgr2.load_progress(TEST_PROGRESS_PATH)
	var catalog: Array[Dictionary] = mgr2.get_lesson_catalog()
	var summary: Dictionary = mgr2.get_progress_summary()

	_expect(
		save_err == OK
		and load_err == OK
		and mgr2.get_best_stars(1) == 3
		and mgr2.get_best_stars(2) == 2
		and mgr2.get_best_stars(3) == 3
		and mgr2.get_best_stars(6) == 3
		and mgr2.get_total_stars() == 11
		and mgr2.has_junior_driver_badge()
		and mgr2.get_parent_unlock_all()
		and catalog.size() == 6
		and (summary["lesson_stars"] as Array).size() == 6,
		"progress.json save/load roundtrip preserves stars, badge, parent_unlock_all, summary, and catalog",
		"save=%d load=%d total=%d badge=%s" % [save_err, load_err, mgr2.get_total_stars(), str(mgr2.has_junior_driver_badge())]
	)

	# Clean up test file
	var abs_test_path: String = ProjectSettings.globalize_path(TEST_PROGRESS_PATH)
	if FileAccess.file_exists(TEST_PROGRESS_PATH):
		DirAccess.remove_absolute(abs_test_path)


# ==============================================================================
# [8] LAN Static Codecs: Beacon JSON & Exact 12-Byte Client Input Frame
# ==============================================================================

func _test_lan_codecs_and_12byte_input_frame() -> void:
	print("\n[8] LAN Wire Codecs: Discovery Beacon & Exact 12-Byte Client Input Frame")
	var beacon_bytes: PackedByteArray = LanMultiplayer.encode_beacon({
		"room_code": "4829",
		"host_name": "LivingRoomPad",
		"track_id": "sunny_park",
		"governor_index": 2,
		"player_count": 3,
		"max_players": 4,
		"game_port": TEST_GAME_PORT,
		"state": "lobby",
	})
	var decoded_beacon: Dictionary = LanMultiplayer.decode_beacon(beacon_bytes)
	var bad_beacon: Dictionary = LanMultiplayer.decode_beacon("not-json".to_utf8_buffer())
	_expect(
		decoded_beacon.get("room_code", "") == "4829"
		and decoded_beacon.get("host_name", "") == "LivingRoomPad"
		and decoded_beacon.get("track_id", "") == "sunny_park"
		and int(decoded_beacon.get("player_count", 0)) == 3
		and int(decoded_beacon.get("game_port", 0)) == TEST_GAME_PORT
		and bad_beacon.is_empty(),
		"Discovery beacon encode/decode roundtrips cleanly and rejects corrupt packets"
	)

	var btns: int = LanMultiplayer.BTN_POWERUP | LanMultiplayer.BTN_GOV_CYCLE
	var frame_bytes: PackedByteArray = LanMultiplayer.pack_input_frame(123456, 0.75, -0.42, btns, 2, 777)
	var unpacked: Dictionary = LanMultiplayer.unpack_input_frame(frame_bytes)
	var bad_frame: Dictionary = LanMultiplayer.unpack_input_frame(PackedByteArray([1, 2, 3]))
	_expect(
		frame_bytes.size() == 12
		and int(unpacked.get("tick", 0)) == 123456
		and absf(float(unpacked.get("throttle", 0.0)) - 0.75) < 0.001
		and absf(float(unpacked.get("steer", 0.0)) - (-0.42)) < 0.001
		and bool(unpacked.get("powerup_pressed", false))
		and not bool(unpacked.get("reset_pressed", false))
		and bool(unpacked.get("governor_cycle", false))
		and int(unpacked.get("governor_direct", -1)) == 2
		and int(unpacked.get("pad", 0)) == 777
		and bad_frame.is_empty(),
		"12-byte client input frame packs exact 12 bytes and roundtrips every field",
		"size=%d tick=%s thr=%.4f str=%.4f" % [
			frame_bytes.size(), str(unpacked.get("tick", -1)), float(unpacked.get("throttle", 0.0)), float(unpacked.get("steer", 0.0))
		]
	)


# ==============================================================================
# [9] Real Localhost (127.0.0.1) LAN Host + Client Loopback Integration Test
# ==============================================================================

func _test_lan_localhost_loopback_end_to_end() -> void:
	print("\n[9] Real Localhost (127.0.0.1) LAN Host + Client Loopback Integration")
	var host := LanMultiplayer.new()
	var client := LanMultiplayer.new()

	# Bind client discovery listener first, then start host targeting 127.0.0.1 for loopback test
	var disc_err: Error = client.start_discovery(TEST_DISCOVERY_PORT)
	var host_err: Error = host.start_host(
		"HostTablet",
		"backyard_oval",
		SimConstants.GovernorLevel.CRUISER,
		3,
		TEST_GAME_PORT,
		TEST_DISCOVERY_PORT,
		"4829"
	)
	host.set_broadcast_target("127.0.0.1")

	_expect(
		disc_err == OK and host_err == OK and host.room_code == "4829",
		"Host binds UDP game port and client binds UDP discovery port on localhost",
		"disc_err=%d host_err=%d" % [disc_err, host_err]
	)

	# 1. Discovery beacon propagation over real localhost UDP
	host.send_discovery_beacon_now()
	var discovered: Array[Dictionary] = []
	for _i: int in range(10):
		host.poll(SimConstants.FIXED_DT)
		client.poll(SimConstants.FIXED_DT)
		discovered = client.get_discovered_rooms()
		if not discovered.is_empty():
			break
		OS.delay_msec(2)

	_expect(
		discovered.size() == 1
		and String(discovered[0].get("room_code", "")) == "4829"
		and String(discovered[0].get("host_name", "")) == "HostTablet"
		and int(discovered[0].get("game_port", 0)) == TEST_GAME_PORT,
		"Client discovers host UDP beacon on 127.0.0.1 with 4-digit room code 4829",
		"rooms=%d" % discovered.size()
	)

	# 2. Verify 3.0 s stale room expiry when beacons stop
	for _i: int in range(200):
		client.poll(0.02)
	_expect(
		client.get_discovered_rooms().is_empty(),
		"Discovery listener expires stale LAN rooms after 3.0 s without beacons"
	)
	client.stop_discovery()

	# 3. Direct IP join handshake + Ready toggle
	var join_err: Error = client.join_room("127.0.0.1", TEST_GAME_PORT, "KidTablet", "4829")
	for _i: int in range(20):
		host.poll(SimConstants.FIXED_DT)
		client.poll(SimConstants.FIXED_DT)
		if client.net_state == LanMultiplayer.NetState.LOBBY:
			break
		OS.delay_msec(2)

	_expect(
		join_err == OK
		and client.net_state == LanMultiplayer.NetState.LOBBY
		and client.local_kart_id == 1
		and host.get_peer_count() == 2,
		"Client joins 127.0.0.1 room, receives JOIN_ACK (kart_id=1), and enters LOBBY",
		"state=%d kart_id=%d peers=%d" % [int(client.net_state), client.local_kart_id, host.get_peer_count()]
	)

	client.set_local_ready(true)
	for _i: int in range(15):
		host.poll(SimConstants.FIXED_DT)
		client.poll(SimConstants.FIXED_DT)
		OS.delay_msec(1)
	var host_lobby_players: Array = host.get_lobby_state()["players"]
	var client_marked_ready: bool = host_lobby_players.size() == 2 and bool(host_lobby_players[1].get("ready", false))
	_expect(client_marked_ready, "Lobby ready handshake syncs client ready=true to host")

	# 4. Start authoritative RaceWorld match + stream 60 Hz client inputs + 25 Hz host snapshots
	var host_world := RaceWorld.new()
	var client_world := RaceWorld.new()
	host.host_start_match(host_world, false)

	var start_pos_k1: Vector2 = host_world.get_kart(1).pos
	var start_yaw_k1: float = host_world.get_kart(1).yaw

	for _i: int in range(10):
		host.poll(SimConstants.FIXED_DT)
		client.poll(SimConstants.FIXED_DT, client_world)
		OS.delay_msec(1)

	_expect(
		client.net_state == LanMultiplayer.NetState.IN_RACE,
		"Client transitions to IN_RACE on host START_MATCH broadcast"
	)

	# Run 75 fixed ticks (1.25 s at 60 Hz):
	# Host drives kart 0 forward gently; Client sends 12-byte input frames (throttle=0.85, steer=+0.28)
	var host_input := KartPhysics.KartInput.from_values(0.45, 0.0)
	var client_frame := KartPhysics.KartInput.from_values(0.85, 0.28)
	var saw_interp_between_snaps: bool = false

	for tick: int in range(1, 76):
		client.send_control_frame(client_frame, SimConstants.FIXED_DT, true)
		host.poll(SimConstants.FIXED_DT)
		host.host_step_world(host_world, host_input, SimConstants.FIXED_DT)
		client.poll(SimConstants.FIXED_DT, client_world)

		if tick > 25 and client.get_snapshot_buffer_size() >= 4:
			var auth_k1: KartPhysics.KartState = host_world.get_kart(1)
			var interp_karts: Array[Dictionary] = client.get_interpolated_karts()
			if interp_karts.size() >= 2:
				var ik1_pos: Vector2 = interp_karts[1]["pos"]
				# With 80 ms interpolation delay while accelerating forward, interpolated kart 1
				# smoothly trails behind host's current kart 1 position (never teleporting ahead!)
				var lag_dist: float = ik1_pos.distance_to(auth_k1.pos)
				if lag_dist > 0.05 and lag_dist < 1.5 and ik1_pos.distance_to(start_pos_k1) > 0.3:
					saw_interp_between_snaps = true
		OS.delay_msec(1)

	var final_host_k1: KartPhysics.KartState = host_world.get_kart(1)
	var final_client_k1: KartPhysics.KartState = client_world.get_kart(1)
	var k1_moved: float = final_host_k1.pos.distance_to(start_pos_k1)
	var k1_yaw_delta: float = wrapf(final_host_k1.yaw - start_yaw_k1, -PI, PI)

	_expect(
		host.input_frames_received >= 50
		and k1_moved > 3.0
		and k1_yaw_delta < -0.15,
		"Host receives 60 Hz 12-byte client inputs and steps authoritative kart 1 forward + car-right",
		"rx_in=%d moved=%.2f dyaw=%.3f" % [host.input_frames_received, k1_moved, k1_yaw_delta]
	)
	_expect(
		host.snapshots_sent >= 25
		and client.snapshots_received >= 20
		and client.get_snapshot_buffer_size() >= 4,
		"Host broadcasts 25 Hz RaceWorld snapshots and client buffers them cleanly",
		"sent=%d rx=%d buf=%d" % [host.snapshots_sent, client.snapshots_received, client.get_snapshot_buffer_size()]
	)
	_expect(
		saw_interp_between_snaps
		and final_client_k1 != null
		and final_client_k1.pos.distance_to(final_host_k1.pos) < 1.2
		and final_client_k1.display_name == "KidTablet",
		"Client applies smooth 80 ms interpolation onto client RaceWorld with lobby names preserved",
		"interp_ok=%s diff=%.3f name=%s" % [
			str(saw_interp_between_snaps),
			final_client_k1.pos.distance_to(final_host_k1.pos) if final_client_k1 != null else -1.0,
			final_client_k1.display_name if final_client_k1 != null else "null"
		]
	)

	# 5. Graceful disconnect handshake
	client.leave(true)
	for _i: int in range(15):
		host.poll(SimConstants.FIXED_DT)
		OS.delay_msec(1)
	_expect(
		host.get_peer_count() == 1,
		"Host gracefully removes peer on client DISCONNECT",
		"peers=%d" % host.get_peer_count()
	)

	# 5b. Mid-race JOIN_REJECT, wrong room code rejection & direct manual IP join fallback
	var late_client := LanMultiplayer.new()
	var late_reasons: Array[String] = []
	late_client.disconnected.connect(func(r: String) -> void:
		late_reasons.append(r)
	)
	late_client.join_room("127.0.0.1", TEST_GAME_PORT, "LateKid", "4829")
	for _i: int in range(15):
		host.poll(SimConstants.FIXED_DT)
		late_client.poll(SimConstants.FIXED_DT)
		if not late_reasons.is_empty():
			break
		OS.delay_msec(1)
	_expect(
		not late_reasons.is_empty() and late_reasons[0].to_lower().contains("progress")
		and late_client.net_state == LanMultiplayer.NetState.DISCONNECTED,
		"Host rejects mid-race JOIN_REQ cleanly with 'Race in progress' (R1-CC-11)",
		"reasons=%s" % str(late_reasons)
	)
	late_client.leave(false)

	# Return host to LOBBY before testing wrong code, manual IP join, and timeout
	host.host_return_to_lobby()

	var bad_client := LanMultiplayer.new()
	var reject_reasons: Array[String] = []
	bad_client.disconnected.connect(func(r: String) -> void:
		reject_reasons.append(r)
	)
	bad_client.join_room("127.0.0.1", TEST_GAME_PORT, "WrongCodeKid", "9999")
	for _i: int in range(15):
		host.poll(SimConstants.FIXED_DT)
		bad_client.poll(SimConstants.FIXED_DT)
		if not reject_reasons.is_empty():
			break
		OS.delay_msec(1)
	_expect(
		not reject_reasons.is_empty() and bad_client.net_state == LanMultiplayer.NetState.DISCONNECTED,
		"Host rejects mismatched 4-digit room code cleanly with JOIN_REJECT",
		"reasons=%s" % str(reject_reasons)
	)
	bad_client.leave(false)

	var manual_client := LanMultiplayer.new()
	manual_client.join_room("127.0.0.1", TEST_GAME_PORT, "ManualIPKid", "")
	for _i: int in range(15):
		host.poll(SimConstants.FIXED_DT)
		manual_client.poll(SimConstants.FIXED_DT)
		if manual_client.net_state == LanMultiplayer.NetState.IN_RACE or manual_client.net_state == LanMultiplayer.NetState.LOBBY:
			break
		OS.delay_msec(1)
	var manual_joined_ok: bool = manual_client.local_peer_id > 0 and manual_client.get_lobby_state()["is_joined"]
	_expect(
		manual_joined_ok,
		"Direct manual IP join fallback (no room code required) connects cleanly",
		"peer=%d state=%d" % [manual_client.local_peer_id, int(manual_client.net_state)]
	)
	manual_client.leave(true)
	for _i: int in range(10):
		host.poll(SimConstants.FIXED_DT)
		OS.delay_msec(1)

	# 5c. Verify angle-wrapped yaw interpolation across -PI / +PI boundary
	var interp_net := LanMultiplayer.new()
	var w_a := RaceWorld.new()
	w_a.setup_free_drive("backyard_oval", 1)
	w_a.sim_tick = 100
	w_a.get_kart(0).pos = Vector2(0.0, 0.0)
	w_a.get_kart(0).yaw = PI - 0.10
	var w_b := RaceWorld.new()
	w_b.setup_free_drive("backyard_oval", 1)
	w_b.sim_tick = 106  # +0.10 s later
	w_b.get_kart(0).pos = Vector2(10.0, 0.0)
	w_b.get_kart(0).yaw = -PI + 0.10
	interp_net._handle_client_snapshot_packet(w_a.pack_snapshot())
	interp_net._handle_client_snapshot_packet(w_b.pack_snapshot())
	interp_net._render_host_time_s = 103.0 * SimConstants.FIXED_DT  # Exact midpoint (alpha = 0.5)
	var mid_karts: Array[Dictionary] = interp_net.get_interpolated_karts()
	var mid_pos_x: float = float((mid_karts[0]["pos"] as Vector2).x) if not mid_karts.is_empty() else -1.0
	var mid_yaw_abs: float = absf(float(mid_karts[0]["yaw"])) if not mid_karts.is_empty() else 0.0
	_expect(
		absf(mid_pos_x - 5.0) < 0.05 and mid_yaw_abs > 3.05,
		"Client snapshot interpolation blends position linearly and wraps yaw across -PI/+PI cleanly",
		"mid_x=%.3f abs_yaw=%.3f" % [mid_pos_x, mid_yaw_abs]
	)

	# 6. Graceful client timeout when host goes silent
	var client2 := LanMultiplayer.new()
	client2.peer_timeout_sec = 0.40
	client2.join_room("127.0.0.1", TEST_GAME_PORT, "TimeoutKid", "4829")
	for _i: int in range(15):
		host.poll(SimConstants.FIXED_DT)
		client2.poll(SimConstants.FIXED_DT)
		if client2.net_state == LanMultiplayer.NetState.LOBBY:
			break
		OS.delay_msec(1)

	var timed_out_reason: Array[String] = []
	client2.disconnected.connect(func(r: String) -> void:
		timed_out_reason.append(r)
	)
	# Stop polling/responding on host silently (close sockets without notifying)
	host.leave(false)
	for _i: int in range(40):
		client2.poll(0.02)
		if not timed_out_reason.is_empty():
			break

	_expect(
		client2.net_state == LanMultiplayer.NetState.DISCONNECTED
		and not timed_out_reason.is_empty(),
		"Client cleanly times out and emits disconnected signal when host vanishes",
		"state=%d reason=%s" % [int(client2.net_state), str(timed_out_reason)]
	)

	client2.leave(false)
	host.leave(false)


# ==============================================================================
# [10] Round 1 Regressions: Lessons (Boost, L5 Slalom, L6 Leak) & LAN Security/Lifecycle/SFX
# ==============================================================================

func _test_round1_lessons_and_lan_regressions() -> void:
	print("\n[10] Round 1 Regressions: Lessons & LAN Security / Lifecycle / SFX")

	# 1. Boost pads disabled in Lessons 1-5 and enabled in Lesson 6; non-lap tutorials quiet
	var world := RaceWorld.new()
	var mgr := LessonManager.new(TEST_PROGRESS_PATH)
	var all_1_to_5_disabled: bool = true
	for lid: int in range(1, 6):
		mgr.start_lesson(lid, world)
		if world.powerups.boost_pads_enabled:
			all_1_to_5_disabled = false
	mgr.start_lesson(6, world)
	var l6_boost_on: bool = world.powerups.boost_pads_enabled
	_expect(
		all_1_to_5_disabled and l6_boost_on,
		"Boost pads stay disabled in Lessons 1-5 and enabled in Lesson 6 (R1-QA-02 / R1-CC-04)"
	)

	# Lesson 1 Stop Pad 1 sits clear of Start/Finish x=0 and driving across (-5.55, -9) never boosts
	var hud1: LessonManager.LessonHudState = mgr.start_lesson(1, world)
	var pk1: KartPhysics.KartState = world.get_kart(0)
	var pad0_x: float = float((hud1.world_markers[0]["pos"] as Vector2).x)
	var l1_max_spd: float = 0.0
	var l1_cp_dings: int = 0
	for _i: int in range(90):
		world.step({0: KartPhysics.KartInput.from_values(0.55, 0.0)}, SimConstants.FIXED_DT)
		mgr.update(world, SimConstants.FIXED_DT)
		l1_max_spd = maxf(l1_max_spd, pk1.speed)
		for ev: Dictionary in world.consume_events():
			if String(ev["kind"]) == "checkpoint_ding":
				l1_cp_dings += 1
	_expect(
		absf(pad0_x) > 2.0 and pk1.boost_pad_timer == 0.0 and l1_max_spd <= 4.55 and l1_cp_dings == 0,
		"Lesson 1 Pad 1 clears gantry, never hits boost pad, and suppresses track CP dings (R1-QA-02 / R1-QA-15)",
		"pad0_x=%.2f max_spd=%.2f cp_dings=%d" % [pad0_x, l1_max_spd, l1_cp_dings]
	)

	# Lesson 6 power-up whitelist never leaks into subsequent LAN race
	mgr.start_lesson(6, world)
	var h_leak := LanMultiplayer.new()
	h_leak.start_host("HostLeak", "backyard_oval", 1, 3, TEST_GAME_PORT + 10, TEST_DISCOVERY_PORT + 10, "5511")
	h_leak.host_start_match(world, false)
	_expect(
		world.powerups.allowed_powerups.is_empty() and world.powerups.boost_pads_enabled,
		"Lesson 6 allowed_powerups whitelist does not leak into subsequent LAN races (R1-QA-11 / R1-CC-16)"
	)
	h_leak.leave(false)

	# 2. Lesson 5 cone slalom never soft-locks when passing wrong side of Cone 1 (R1-CC-10)
	var hud5: LessonManager.LessonHudState = mgr.start_lesson(5, world)
	var pk5: KartPhysics.KartState = world.get_kart(0)
	# Drive past Cone 1 on the WRONG side (lat = -1.65 instead of +1.65), then follow remaining gates & park
	var cone0_wrong_side: Vector2 = world.track.sample_at_progress(0.40).pos + world.track.sample_at_progress(0.40).normal_left * (-1.65)
	var passed_cone0_wrong: bool = false
	var garage_center: Vector2 = world.track.get_garage_bay()["center"]
	var west_mid_wp := Vector2(-18.0, 0.0)
	var curve_exit_wp := Vector2(-11.2, -8.8)
	var turnin_wp := Vector2(garage_center.x - 2.3, -8.0)
	var entry_wp := Vector2(garage_center.x, -11.4)
	var park_stage: int = 0
	for _step: int in range(4800):
		if hud5.completed:
			break
		var inp := KartPhysics.KartInput.new()
		var active_gate: Dictionary = _find_active_marker(hud5.world_markers, "gate")
		if not active_gate.is_empty():
			if not passed_cone0_wrong:
				inp.steer = _steer_toward(pk5, cone0_wrong_side, 2.0)
				inp.throttle = 0.55
				if pk5.pos.distance_to(cone0_wrong_side) < 1.2:
					passed_cone0_wrong = true
			else:
				inp.steer = hud5.ghost_steer
				inp.throttle = 0.48
		else:
			var in_bay: bool = world.track.is_point_in_garage_bay(pk5.pos, 0.25)
			if in_bay:
				inp.steer = 0.0
				inp.throttle = -0.55 if pk5.speed > 0.15 else (0.25 if pk5.speed < -0.15 else 0.0)
			else:
				if park_stage == 0 and pk5.pos.distance_to(west_mid_wp) < 2.2:
					park_stage = 1
				if park_stage == 1 and pk5.pos.distance_to(curve_exit_wp) < 2.0:
					park_stage = 2
				if park_stage == 2 and pk5.pos.distance_to(turnin_wp) < 1.35:
					park_stage = 3
				if park_stage == 3 and pk5.pos.distance_to(entry_wp) < 1.15:
					park_stage = 4
				var nav_t: Vector2 = west_mid_wp if park_stage == 0 else (curve_exit_wp if park_stage == 1 else (turnin_wp if park_stage == 2 else (entry_wp if park_stage == 3 else garage_center)))
				inp.steer = _steer_toward(pk5, nav_t, 2.4)
				inp.throttle = 0.55 if park_stage <= 2 else (0.28 if pk5.speed < 1.4 else 0.0)
		world.step({0: inp}, SimConstants.FIXED_DT)
		hud5 = mgr.update(world, SimConstants.FIXED_DT)
	_expect(
		passed_cone0_wrong and hud5.completed and hud5.stars_earned <= 2 and hud5.stars_earned >= 1,
		"Lesson 5 wrong-side Cone 1 pass advances smoothly without soft-lock and parks cleanly (R1-CC-10)",
		"wrong_pass=%s completed=%s stars=%d" % [str(passed_cone0_wrong), str(hud5.completed), hud5.stars_earned]
	)

	# Lesson 5 driving west along south straight outside garage bay never triggers WRONG WAY (R1-QA-14)
	mgr.start_lesson(5, world)
	var pk5w: KartPhysics.KartState = world.get_kart(0)
	pk5w.reset_at(Vector2(2.0, -9.0), PI)
	pk5w.speed = 3.0
	for _i: int in range(50):
		pk5w.pos = Vector2(2.0, -9.0)
		pk5w.yaw = PI
		world.step({0: KartPhysics.KartInput.from_values(0.5, 0.0)}, SimConstants.FIXED_DT)
	_expect(
		not pk5w.is_wrong_way,
		"Lesson 5 suppresses false WRONG WAY when lining up for garage bay (R1-QA-14)"
	)

	# 3. LAN packet validation, control cap, invalid IP rejection & spoofed UDP sender rejection
	var w_bad := RaceWorld.new()
	w_bad.setup_quick_race("backyard_oval", 2, 0, 3, false)
	var good_snap: PackedByteArray = w_bad.pack_snapshot()
	var bad_trunc: PackedByteArray = good_snap.duplicate()
	bad_trunc[bad_trunc.size() - 1] = 10  # conf_count = 10 without payload
	var bad_dup: PackedByteArray = good_snap.duplicate()
	bad_dup[SimConstants.SNAPSHOT_HEADER_BYTES + SimConstants.SNAPSHOT_KART_BYTES] = 0
	var bad_big_ctrl: PackedByteArray = ("SKKC" + "{\"pad\":\"" + "A".repeat(2500) + "\"}").to_utf8_buffer()
	var tmp_cli := LanMultiplayer.new()
	var bad_ip_err1: Error = tmp_cli.join_room("not.an.ip", TEST_GAME_PORT)
	var bad_ip_err2: Error = tmp_cli.join_room("999.999.999.999", TEST_GAME_PORT)
	_expect(
		LanMultiplayer.parse_snapshot_sample(good_snap).valid
		and not LanMultiplayer.parse_snapshot_sample(bad_trunc).valid
		and not LanMultiplayer.parse_snapshot_sample(bad_dup).valid
		and LanMultiplayer._decode_ctrl_packet(bad_big_ctrl).is_empty()
		and bad_ip_err1 == ERR_INVALID_PARAMETER
		and bad_ip_err2 == ERR_INVALID_PARAMETER,
		"LAN parser/decoder enforces exact snapshot length, unique IDs, 2 KB ctrl cap & IP validation (R1-QA-04 / R1-CC-12)"
	)

	# 4. End-to-end LAN lifecycle: spoofed sender ignored, countdown/SFX synthesis, REMOTE race finish,
	#    FINISHED flush + results keepalive, match_epoch restart recovery, and dropped peer -> AI!
	var port_r1: int = TEST_GAME_PORT + 20
	var disc_r1: int = TEST_DISCOVERY_PORT + 20
	var host := LanMultiplayer.new()
	var cli := LanMultiplayer.new()
	host.start_host("R1Host", "backyard_oval", SimConstants.GovernorLevel.CRUISER, 1, port_r1, disc_r1, "7391")
	host.set_broadcast_target("127.0.0.1")
	cli.join_room("127.0.0.1", port_r1, "R1Client", "7391")
	for _i: int in range(20):
		host.poll(SimConstants.FIXED_DT)
		cli.poll(SimConstants.FIXED_DT)
		if cli.net_state == LanMultiplayer.NetState.LOBBY:
			break
		OS.delay_msec(1)

	# Spoofed DISCONNECT from a different local UDP port must be rejected & must NOT refresh heartbeat
	var cli_local_port: int = cli._game_udp.get_local_port()
	var rogue := PacketPeerUDP.new()
	rogue.bind(0, "127.0.0.1")
	rogue.set_dest_address("127.0.0.1", cli_local_port)
	var prev_heard: float = cli._last_host_heard_s
	cli.poll(0.10)  # advance client clock
	rogue.put_packet(LanMultiplayer._encode_ctrl_packet({"type": "DISCONNECT", "reason": "Spoofed"}))
	OS.delay_msec(2)
	cli.poll(SimConstants.FIXED_DT)
	var spoof_ignored: bool = (
		cli.net_state == LanMultiplayer.NetState.LOBBY
		and absf(cli._last_host_heard_s - prev_heard) < 0.001
	)
	rogue.close()
	_expect(
		spoof_ignored,
		"Client rejects spoofed UDP packets from non-host port and does not refresh timeout (R1-QA-04 / R1-CC-12)",
		"state=%d heard_delta=%.4f" % [int(cli.net_state), cli._last_host_heard_s - prev_heard]
	)

	# Start countdown match & verify client SFX synthesis + COUNTDOWN->RACING flush + v2 fields
	var hw := RaceWorld.new()
	var cw := RaceWorld.new()
	host.host_start_match(hw, true)
	var client_sfx_kinds: Dictionary = {}
	for _i: int in range(210):  # 3.5 s covers full 3-2-1-GO countdown + racing ticks
		host.poll(SimConstants.FIXED_DT, hw)
		host.host_step_world(hw, KartPhysics.KartInput.from_values(0.5, 0.0), SimConstants.FIXED_DT)
		cli.poll(SimConstants.FIXED_DT, cw)
		for ev: Dictionary in cw.drain_events():
			client_sfx_kinds[String(ev["kind"])] = int(client_sfx_kinds.get(String(ev["kind"]), 0)) + 1
		OS.delay_msec(1)

	# Trigger checkpoint, item pickup, turbo, magnet, and finish on host and sync to client
	var hk0: KartPhysics.KartState = hw.get_kart(0)
	var hk1: KartPhysics.KartState = hw.get_kart(1)
	hk0.lap = 2  # Keep Host clearly ahead of Client so Friendly Magnet targets kart 0
	hk1.checkpoints_cleared = 1
	hk1.held_powerup = SimConstants.PowerupType.TURBO_STAR
	hk1.turbo_timer = 2.0
	hk1.magnet_timer = 2.5
	hk1.magnet_target_id = 0
	hk1.lap_timer = 8.40
	hk1.best_lap_time = 19.25
	# Finish Host only first -> race MUST stay RACING because Remote client is still driving!
	hk0.finished = true
	hk0.finish_time = 21.50
	host.host_step_world(hw, KartPhysics.KartInput.new(), SimConstants.FIXED_DT)
	var stayed_racing_for_remote: bool = (hw.race_state == SimConstants.RaceState.RACING)

	# Broadcast twice so interpolation catches up with checkpoint + pickup + turbo + magnet
	host.broadcast_snapshot(hw)
	OS.delay_msec(2)
	for _i: int in range(6):
		cli.poll(SimConstants.FIXED_DT, cw)
		for ev: Dictionary in cw.drain_events():
			client_sfx_kinds[String(ev["kind"])] = int(client_sfx_kinds.get(String(ev["kind"]), 0)) + 1

	# Now finish Remote client too -> host immediately flushes FINISHED snapshot + keepalive works!
	hk1.finished = true
	hk1.finish_time = 23.80
	var snaps_before_fin: int = host.snapshots_sent
	host.host_step_world(hw, KartPhysics.KartInput.new(), SimConstants.FIXED_DT)
	var flushed_on_finish: bool = (hw.race_state == SimConstants.RaceState.FINISHED and host.snapshots_sent > snaps_before_fin)

	# Test host_broadcast_results_keepalive (~5 Hz)
	var snaps_before_ka: int = host.snapshots_sent
	for _i: int in range(15):  # 0.25 s
		host.host_broadcast_results_keepalive(hw, SimConstants.FIXED_DT)
	var keepalive_sent: bool = (host.snapshots_sent > snaps_before_ka)

	for _i: int in range(12):
		cli.poll(SimConstants.FIXED_DT, cw)
		for ev: Dictionary in cw.drain_events():
			client_sfx_kinds[String(ev["kind"])] = int(client_sfx_kinds.get(String(ev["kind"]), 0)) + 1
		OS.delay_msec(1)

	var ck0: KartPhysics.KartState = cw.get_kart(0)
	var ck1: KartPhysics.KartState = cw.get_kart(1)
	_expect(
		stayed_racing_for_remote and flushed_on_finish and keepalive_sent
		and cw.race_state == SimConstants.RaceState.FINISHED
		and absf(ck0.finish_time - 21.50) < 0.05
		and absf(ck1.best_lap_time - 19.25) < 0.05
		and ck1.magnet_target_id == 0,
		"LAN FINISHED flushes immediately, keepalive broadcasts at 5 Hz, and client gets v2 timers & magnet target (R1-CC-01 / R1-QA-10)",
		"stay=%s flush=%s ka=%s cli_state=%d fin=%.2f best=%.2f mag=%d" % [
			str(stayed_racing_for_remote), str(flushed_on_finish), str(keepalive_sent),
			int(cw.race_state), ck0.finish_time, ck1.best_lap_time, ck1.magnet_target_id
		]
	)
	_expect(
		int(client_sfx_kinds.get("countdown_beep", 0)) >= 2
		and int(client_sfx_kinds.get("countdown_go", 0)) >= 1
		and int(client_sfx_kinds.get("checkpoint_ding", 0)) >= 1
		and int(client_sfx_kinds.get("star_collect", 0)) >= 1
		and int(client_sfx_kinds.get("turbo_whoosh", 0)) >= 1
		and int(client_sfx_kinds.get("magnet_hum", 0)) >= 1
		and int(client_sfx_kinds.get("lap_fanfare", 0)) >= 1,
		"LAN client synthesises countdown, checkpoint, pickup, turbo, magnet & finish SFX (R1-CC-18)",
		"sfx=%s" % str(client_sfx_kinds)
	)

	# 5. Match-epoch rematch recovery when START_MATCH UDP packet is dropped (R1-QA-10 / R1-CC-11)
	var epoch_rematch_signals: Array[int] = []
	cli.match_started.connect(func(_c: Dictionary) -> void:
		epoch_rematch_signals.append(1)
	)
	var w_rematch := RaceWorld.new()
	w_rematch.setup_quick_race("sunny_park", 2, 0, 3, true)
	w_rematch.match_epoch = (hw.match_epoch % 255) + 1
	w_rematch.sim_tick = 5  # Much smaller than previous race's sim_tick > 200!
	var accepted_rematch: bool = cli._handle_client_snapshot_packet(w_rematch.pack_snapshot())
	_expect(
		accepted_rematch
		and cli.get_snapshot_buffer_size() == 1
		and cli._client_match_epoch == w_rematch.match_epoch
		and epoch_rematch_signals.size() == 1,
		"Client resets snapshot buffer automatically on match_epoch change even if START_MATCH dropped (R1-QA-10 / R1-CC-11)",
		"ok=%s buf=%d ep=%d sigs=%d" % [str(accepted_rematch), cli.get_snapshot_buffer_size(), cli._client_match_epoch, epoch_rematch_signals.size()]
	)

	# 6. Dropped mid-race REMOTE peer converts to AI on host so race never stalls (R1-QA-10 / R1-CC-02)
	host.host_start_match(hw, false)
	var pre_drop_type: int = int(hw.get_kart(1).control_type)
	cli.leave(true)
	for _i: int in range(15):
		host.poll(SimConstants.FIXED_DT, hw)
		OS.delay_msec(1)
	var post_drop_type: int = int(hw.get_kart(1).control_type)
	var has_ai_driver: bool = hw.get_ai_driver(1) != null
	hw.get_kart(0).finished = true
	hw.get_kart(0).finish_time = 30.0
	host.host_step_world(hw, KartPhysics.KartInput.new(), SimConstants.FIXED_DT)
	_expect(
		pre_drop_type == int(SimConstants.ControlType.REMOTE)
		and post_drop_type == int(SimConstants.ControlType.AI)
		and has_ai_driver
		and hw.race_state == SimConstants.RaceState.FINISHED,
		"Dropped mid-race REMOTE peer converts to AI so kart keeps driving and race can finish (R1-QA-10 / R1-CC-02)",
		"pre=%d post=%d ai=%s state=%d" % [pre_drop_type, post_drop_type, str(has_ai_driver), int(hw.race_state)]
	)

	cli.leave(false)
	host.leave(false)


# ==============================================================================
# [11] Round 2 Regressions: LAN Podium Preservation, Kart-ID Compaction & Epoch Ring
# ==============================================================================

func _test_round2_lan_regressions() -> void:
	print("\n[11] Round 2 Regressions: LAN Podium Times, Kart-ID Compaction & Modular Match Epoch")

	# 1. R2-QA-01 / R2-CC-01: Client podium preserves authoritative finished/finish_time/best_lap_time/rank/lap
	#    even on the exact arrival tick when 80 ms interpolation clock lags behind pre-finish samples!
	var p_cli := LanMultiplayer.new()
	p_cli.local_kart_id = 1
	p_cli._client_lobby_players = [
		{"peer_id": 0, "kart_id": 0, "name": "HostP", "palette_index": 0},
		{"peer_id": 1, "kart_id": 1, "name": "ClientP", "palette_index": 1},
	]
	var hw_p := RaceWorld.new()
	hw_p.setup_quick_race("backyard_oval", 2, 0, 3, false)
	hw_p.match_epoch = 1

	# Feed 4 pre-finish RACING snapshots (ticks 100, 102, 104, 106) so _render_host_time_s trails by 80 ms (~4.8 ticks)
	for t: int in [100, 102, 104, 106]:
		hw_p.sim_tick = t
		hw_p.get_kart(0).pos = Vector2(float(t - 100) * 0.5, -9.0)
		hw_p.get_kart(1).pos = Vector2(float(t - 100) * 0.4 - 2.0, -9.0)
		hw_p.get_kart(0).lap = 3
		hw_p.get_kart(1).lap = 3
		hw_p.get_kart(0).rank = 1
		hw_p.get_kart(1).rank = 2
		p_cli._handle_client_snapshot_packet(hw_p.pack_snapshot())
	p_cli._render_host_time_s = 102.0 * SimConstants.FIXED_DT  # Explicitly 80+ ms behind newest (108/110)

	# Sub-case A: Kart 0 finishes while race is STILL RACING (Kart 1 still driving)
	hw_p.sim_tick = 108
	hw_p.get_kart(0).pos = Vector2(5.0, -9.0)
	hw_p.get_kart(0).finished = true
	hw_p.get_kart(0).finish_time = 31.25
	hw_p.get_kart(0).best_lap_time = 10.15
	hw_p.get_kart(0).lap = 4
	hw_p.get_kart(0).rank = 1
	hw_p.get_kart(0).lap_timer = 0.0
	hw_p.get_kart(1).pos = Vector2(2.0, -9.0)
	p_cli._handle_client_snapshot_packet(hw_p.pack_snapshot())

	var cw_p := RaceWorld.new()
	p_cli.apply_interpolated_to_world(cw_p)
	var mid_k0: KartPhysics.KartState = cw_p.get_kart(0)
	var mid_k1: KartPhysics.KartState = cw_p.get_kart(1)
	_expect(
		cw_p.race_state == SimConstants.RaceState.RACING
		and mid_k0.finished
		and absf(mid_k0.finish_time - 31.25) < 0.02
		and absf(mid_k0.best_lap_time - 10.15) < 0.02
		and mid_k0.lap == 4
		and mid_k0.rank == 1
		and not mid_k1.finished
		and mid_k1.pos.x < 1.5,
		"Mid-race kart finish preserves authoritative finished/finish_time while unfinished karts interpolate (R2-QA-01)",
		"k0_fin=%s t=%.2f best=%.2f lap=%d k1_x=%.2f" % [
			str(mid_k0.finished), mid_k0.finish_time, mid_k0.best_lap_time, mid_k0.lap, mid_k1.pos.x
		]
	)

	# Sub-case B: Final finisher (Kart 1) crosses line -> race_state == FINISHED arrives while interp clock is still at tick 102!
	hw_p.sim_tick = 110
	hw_p.race_state = SimConstants.RaceState.FINISHED
	hw_p.get_kart(1).pos = Vector2(4.2, -9.0)
	hw_p.get_kart(1).finished = true
	hw_p.get_kart(1).finish_time = 33.80
	hw_p.get_kart(1).best_lap_time = 11.40
	hw_p.get_kart(1).lap = 4
	hw_p.get_kart(1).rank = 2
	hw_p.get_kart(1).lap_timer = 0.0
	p_cli._handle_client_snapshot_packet(hw_p.pack_snapshot())
	p_cli.apply_interpolated_to_world(cw_p)

	var fin_k0: KartPhysics.KartState = cw_p.get_kart(0)
	var fin_k1: KartPhysics.KartState = cw_p.get_kart(1)
	var standings: Array[KartPhysics.KartState] = cw_p.get_standings()
	_expect(
		cw_p.race_state == SimConstants.RaceState.FINISHED
		and fin_k0.finished and fin_k1.finished
		and absf(fin_k0.finish_time - 31.25) < 0.02
		and absf(fin_k1.finish_time - 33.80) < 0.02
		and absf(fin_k1.best_lap_time - 11.40) < 0.02
		and fin_k1.lap == 4
		and fin_k1.rank == 2
		and fin_k1.pos.distance_to(Vector2(4.2, -9.0)) < 0.05
		and fin_k1.control_type == SimConstants.ControlType.HUMAN
		and fin_k1.display_name == "ClientP"
		and standings.size() == 2 and standings[0].kart_id == 0 and standings[1].kart_id == 1,
		"FINISHED snapshot snaps client podium karts cleanly without 80 ms overwrite (R2-QA-01 / R2-CC-01)",
		"k0=(%s,%.2f) k1=(%s,%.2f,best=%.2f,lap=%d,pos=%s)" % [
			str(fin_k0.finished), fin_k0.finish_time, str(fin_k1.finished),
			fin_k1.finish_time, fin_k1.best_lap_time, fin_k1.lap, str(fin_k1.pos)
		]
	)

	# 2. R2-CC-03: Peer kart_id compaction syncs on LOBBY_STATE (peer leaves in lobby) AND START_MATCH (peer drops mid-race before rematch)
	var port_r2: int = TEST_GAME_PORT + 30
	var disc_r2: int = TEST_DISCOVERY_PORT + 30
	var h2 := LanMultiplayer.new()
	var c1 := LanMultiplayer.new()
	var c2 := LanMultiplayer.new()
	h2.start_host("CompHost", "backyard_oval", SimConstants.GovernorLevel.CRUISER, 2, port_r2, disc_r2, "6241")
	h2.set_broadcast_target("127.0.0.1")

	c1.join_room("127.0.0.1", port_r2, "PeerOne", "6241")
	for _i: int in range(20):
		h2.poll(SimConstants.FIXED_DT)
		c1.poll(SimConstants.FIXED_DT)
		if c1.net_state == LanMultiplayer.NetState.LOBBY:
			break
		OS.delay_msec(1)
	c2.join_room("127.0.0.1", port_r2, "PeerTwo", "6241")
	for _i: int in range(20):
		h2.poll(SimConstants.FIXED_DT)
		c1.poll(SimConstants.FIXED_DT)
		c2.poll(SimConstants.FIXED_DT)
		if c2.net_state == LanMultiplayer.NetState.LOBBY:
			break
		OS.delay_msec(1)
	var init_ids_ok: bool = (c1.local_kart_id == 1 and c2.local_kart_id == 2)

	# Sub-case A: Peer 1 leaves in LOBBY -> LOBBY_STATE immediately compacts Peer 2 from kart 2 -> kart 1!
	c1.leave(true)
	for _i: int in range(20):
		h2.poll(SimConstants.FIXED_DT)
		c2.poll(SimConstants.FIXED_DT)
		if c2.local_kart_id == 1:
			break
		OS.delay_msec(1)
	var compacted_in_lobby: bool = (c2.local_kart_id == 1)

	var hw2 := RaceWorld.new()
	var cw2 := RaceWorld.new()
	h2.host_start_match(hw2, false)
	for _i: int in range(20):
		h2.poll(SimConstants.FIXED_DT, hw2)
		h2.host_step_world(hw2, KartPhysics.KartInput.new(), SimConstants.FIXED_DT)
		c2.poll(SimConstants.FIXED_DT, cw2)
		if cw2.karts.size() == 2 and c2.get_snapshot_buffer_size() >= 1:
			break
		OS.delay_msec(1)
	var post_start_human_ok: bool = (
		cw2.karts.size() == 2
		and cw2.get_kart(1).control_type == SimConstants.ControlType.HUMAN
		and cw2.get_kart(1).display_name == "PeerTwo"
		and cw2.get_kart(0).control_type == SimConstants.ControlType.REMOTE
	)
	_expect(
		init_ids_ok and compacted_in_lobby and post_start_human_ok,
		"Peer 1 leaving in LOBBY compacts Peer 2 local_kart_id 2 -> 1 via LOBBY_STATE & matches HUMAN kart (R2-CC-03)",
		"init=%s lobby_kid=%d human_ok=%s" % [str(init_ids_ok), c2.local_kart_id, str(post_start_human_ok)]
	)

	# Sub-case B: Peer 3 joins after returning to lobby, Race 1 starts (PeerTwo=1, PeerThree=2),
	#             PeerTwo drops mid-race -> host starts Race 2 rematch directly -> START_MATCH compacts PeerThree 2 -> 1!
	h2.host_return_to_lobby()
	var c3 := LanMultiplayer.new()
	c3.join_room("127.0.0.1", port_r2, "PeerThree", "6241")
	for _i: int in range(20):
		h2.poll(SimConstants.FIXED_DT)
		c2.poll(SimConstants.FIXED_DT)
		c3.poll(SimConstants.FIXED_DT)
		if c3.net_state == LanMultiplayer.NetState.LOBBY:
			break
		OS.delay_msec(1)
	var c3_initial_kid: int = c3.local_kart_id
	h2.host_start_match(hw2, false)
	for _i: int in range(15):
		h2.poll(SimConstants.FIXED_DT, hw2)
		c2.poll(SimConstants.FIXED_DT)
		c3.poll(SimConstants.FIXED_DT)
		OS.delay_msec(1)
	# PeerTwo drops mid-race (kart 1 converts to AI; PeerThree keeps kart 2 during Race 1)
	c2.leave(true)
	for _i: int in range(15):
		h2.poll(SimConstants.FIXED_DT, hw2)
		c3.poll(SimConstants.FIXED_DT)
		OS.delay_msec(1)
	var c3_midrace_kid: int = c3.local_kart_id
	# Host triggers rematch directly via host_start_match() -> START_MATCH compacts PeerThree 2 -> 1!
	h2.host_start_match(hw2, false)
	for _i: int in range(20):
		h2.poll(SimConstants.FIXED_DT, hw2)
		c3.poll(SimConstants.FIXED_DT)
		if c3.local_kart_id == 1:
			break
		OS.delay_msec(1)
	_expect(
		c3_initial_kid == 2 and c3_midrace_kid == 2 and c3.local_kart_id == 1,
		"Mid-race peer drop followed by rematch START_MATCH compacts remaining peer local_kart_id 2 -> 1 (R2-CC-03)",
		"init=%d mid=%d rematch=%d" % [c3_initial_kid, c3_midrace_kid, c3.local_kart_id]
	)
	c3.leave(false)
	c2.leave(false)
	c1.leave(false)
	h2.leave(false)

	# 3. R2-CC-05: Forward-only modular match_epoch ring (1..255) ignores delayed older-epoch packets
	var ep_cli := LanMultiplayer.new()
	var ep_signals: Array[int] = []
	ep_cli.match_started.connect(func(c: Dictionary) -> void:
		ep_signals.append(int(c.get("match_epoch", -1)))
	)
	var w_ep := RaceWorld.new()
	w_ep.setup_quick_race("backyard_oval", 2, 0, 2, false)

	# Race 2 starts on epoch 2 (tick 10)
	w_ep.match_epoch = 2
	w_ep.sim_tick = 10
	w_ep.race_state = SimConstants.RaceState.RACING
	var acc_ep2: bool = ep_cli._handle_client_snapshot_packet(w_ep.pack_snapshot())

	# Delayed Race 1 FINISHED keepalive (epoch 1, tick 500) arrives late -> MUST BE DROPPED!
	var w_stale := RaceWorld.new()
	w_stale.setup_quick_race("backyard_oval", 2, 0, 2, false)
	w_stale.match_epoch = 1
	w_stale.sim_tick = 500
	w_stale.race_state = SimConstants.RaceState.FINISHED
	var rej_stale_ep1: bool = not ep_cli._handle_client_snapshot_packet(w_stale.pack_snapshot())
	var stayed_ep2: bool = (
		ep_cli._client_match_epoch == 2
		and ep_cli.get_snapshot_buffer_size() == 1
		and ep_signals.is_empty()
		and ep_cli._snapshot_buffer[0].race_state == int(SimConstants.RaceState.RACING)
	)

	# Also verify stale START_MATCH control message from epoch 1 is ignored while on epoch 2
	ep_cli._handle_client_ctrl_packet({
		"type": "START_MATCH",
		"match_epoch": 1,
		"track_id": "sunny_park",
		"governor_index": 1,
		"laps": 3,
		"players": [],
	})
	var ctrl_stale_ignored: bool = (ep_cli._client_match_epoch == 2 and ep_cli.get_snapshot_buffer_size() == 1 and ep_signals.is_empty())

	# Wraparound forward: 255 -> 1 accepted (diff = 1 <= 127), then delayed 255 rejected (diff = 254 > 127)
	ep_cli._client_match_epoch = 255
	ep_cli._snapshot_buffer.clear()
	w_ep.match_epoch = 1
	w_ep.sim_tick = 3
	var acc_wrap_fwd: bool = ep_cli._handle_client_snapshot_packet(w_ep.pack_snapshot())
	w_stale.match_epoch = 255
	w_stale.sim_tick = 900
	var rej_wrap_stale: bool = not ep_cli._handle_client_snapshot_packet(w_stale.pack_snapshot())

	# Exact half-ring boundary checks: diff=127 forward (+1), diff=128 stale (-1)
	var cmp_127: int = LanMultiplayer._compare_match_epoch(128, 1)
	var cmp_128: int = LanMultiplayer._compare_match_epoch(129, 1)
	var cmp_wrap_fwd: int = LanMultiplayer._compare_match_epoch(1, 255)
	var cmp_wrap_back: int = LanMultiplayer._compare_match_epoch(255, 1)

	_expect(
		acc_ep2 and rej_stale_ep1 and stayed_ep2 and ctrl_stale_ignored
		and acc_wrap_fwd and ep_cli._client_match_epoch == 1 and ep_signals == [1]
		and rej_wrap_stale
		and cmp_127 == 1 and cmp_128 == -1 and cmp_wrap_fwd == 1 and cmp_wrap_back == -1,
		"Forward-only modular match_epoch ring (1..255) accepts forward wrap and drops stale epochs (R2-CC-05)",
		"stale=%s stayed=%s ctrl=%s wrap_fwd=%s wrap_rej=%s sigs=%s cmps=[%d,%d,%d,%d]" % [
			str(rej_stale_ep1), str(stayed_ep2), str(ctrl_stale_ignored),
			str(acc_wrap_fwd), str(rej_wrap_stale), str(ep_signals),
			cmp_127, cmp_128, cmp_wrap_fwd, cmp_wrap_back
		]
	)
