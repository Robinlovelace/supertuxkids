class_name SmokeVisualDriver
extends Node

## Scripted 9-scene visual showcase capture driver for SuperKidsKarts.
## Invoked automatically by AppMain when launched with:
##   --capture-dir=/abs/path/to/screenshots
##
## Captures all 9 integrated showcase frames:
##   1. 01_title.png             - Title Screen over live animated Backyard Oval (1280x720)
##   2. 02_lesson1_straight.png  - Lesson 1: Straight & Stop (stop pads, ghost ring, top banner)
##   3. 03_lesson3_flip.png      - Lesson 3: The Flip! (TOWARD - FLIP!, headlights, Blue/Orange arcs, gimbals)
##   4. 04_track2_sunny_park.png - Track 2: Sunny Park Courtyard (fountain, flowerbeds, Driver's Stand cam)
##   5. 05_track3_toyroom.png    - Track 3: Toyroom Circuit (studded blocks, honey-oak floor, boost chevrons)
##   6. 06_race_4p_powerups.png  - 4P Shared-Screen Race (4 coloured numbered karts, all 4 power-up VFX, 4P HUD)
##   7. 07_lesson5_parking.png   - Lesson 5: Garage Bay & Driver's Stand 100% unobstructed (1280x720)
##   8. 08_android_touch_hud.png - Android 20:9 (1600x720) Multi-Touch Twin-Stick HUD & single Power-Up button
##   9. 09_first_person.png      - First-Person (FPV) bonnet/cockpit camera on Sunny Park Courtyard (1280x720)

var _app: AppMain = null
var _out_dir: String = ""
var _sim_time_s: float = 1.0


func run_capture(app: AppMain, target_dir: String) -> void:
	_app = app
	_out_dir = target_dir.rstrip("/")

	var dir_err: Error = DirAccess.make_dir_recursive_absolute(_out_dir)
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		push_error("SmokeVisualDriver: failed to create output dir '%s' (err %d)" % [_out_dir, dir_err])
		get_tree().quit(1)
		return

	# Ensure crisp 1280x720 viewport size
	var win: Window = get_window()
	if win != null:
		win.size = Vector2i(1280, 720)

	# Keep showcase settings clean and deterministic (auto arcs, desktop HUD)
	_app.apply_parent_settings({
		"speed_cap_ceiling": SimConstants.GovernorLevel.TURBO,
		"unlock_all": false,
		"turn_arcs_override": "auto",
		"family_catchup_default": false,
		"touch_gimbals_mode": "off",
		"audio_volume": 0.75,
		"audio_muted": true,
	}, false)

	var ok_count: int = 0
	var shots: Array[Callable] = [
		Callable(self, "_shot_01_title"),
		Callable(self, "_shot_02_lesson1_straight"),
		Callable(self, "_shot_03_lesson3_flip"),
		Callable(self, "_shot_04_track2_sunny_park"),
		Callable(self, "_shot_05_track3_toyroom"),
		Callable(self, "_shot_06_race_4p_powerups"),
		Callable(self, "_shot_07_lesson5_parking"),
		Callable(self, "_shot_08_android_touch_hud"),
		Callable(self, "_shot_09_first_person"),
	]

	for shot_fn: Callable in shots:
		var ok: bool = await shot_fn.call()
		if ok:
			ok_count += 1

	_app._shutdown_audio()
	if ok_count == shots.size():
		print("VISUAL_CAPTURE_OK (%d/%d) dir=%s" % [ok_count, shots.size(), _out_dir])
		await get_tree().process_frame
		get_tree().quit(0)
	else:
		push_error("VISUAL_CAPTURE_FAILED (%d/%d)" % [ok_count, shots.size()])
		await get_tree().process_frame
		get_tree().quit(1)


# ==============================================================================
# 6 SCRIPTED SHOWCASE SCENES
# ==============================================================================

func _shot_01_title() -> bool:
	_app.enter_title()
	# Position the 4 lively AI karts visibly around the outer oval perimeter (outside the hero card!)
	var title_progs: Array[float] = [0.22, 0.36, 0.68, 0.82]
	var title_lats: Array[float] = [-1.1, 1.0, -0.9, 1.1]
	for i: int in range(mini(_app.world.karts.size(), 4)):
		var k: KartPhysics.KartState = _app.world.karts[i]
		var samp: TrackData.SplineSample = _app.world.track.sample_at_progress(title_progs[i])
		var pos: Vector2 = samp.pos + samp.normal_left * title_lats[i]
		var yaw: float = atan2(samp.tangent.y, samp.tangent.x)
		k.reset_at(pos, yaw, samp.s)
		k.speed = 6.6
		k.steer_angle = 0.24
		k.roll_rad = 0.06
	# Step 18 ticks so steering, headlights, shadows, and AI flow look completely natural
	for _i: int in range(18):
		_app.world.step({}, SimConstants.FIXED_DT)
		_sim_time_s += SimConstants.FIXED_DT
	_app.world.drain_events()
	_app.camera_rig.snap_to_target(_app.world.karts, 0)
	_app.world.set_camera_forward_2d(_app.camera_rig.get_camera_forward_2d())
	_app.track_renderer.sync_world(_app.world, [], _sim_time_s)
	_app.kart_renderer.sync_karts(_app.world, 0.0, _sim_time_s)
	_app.hud_overlay.visible = false
	return await _capture_png("01_title.png", 0.0)


func _shot_02_lesson1_straight() -> bool:
	_app.start_lesson_session(1)
	# Drive gently partway toward Stop Pad 1 with smooth partial throttle
	var drive_frame := _make_frame(0.55, 0.0, 0.62, 0.0, "T12 HID")
	for _i: int in range(42):
		_app.world.step({0: drive_frame}, SimConstants.FIXED_DT)
		_app._active_lesson_hud = _app.lesson_manager.update(_app.world, SimConstants.FIXED_DT)
		_sim_time_s += SimConstants.FIXED_DT
	_app.world.drain_events()
	_app.lesson_manager.drain_events()

	_app.last_frames = [drive_frame]
	_sync_showcase_frame(0, _app._active_lesson_hud, _app._active_lesson_hud.turn_arc_opacity)
	return await _capture_png("02_lesson1_straight.png", _app._active_lesson_hud.turn_arc_opacity)


func _shot_03_lesson3_flip() -> bool:
	_app.start_lesson_session(3)
	# Drive straight TOWARD the south driver's stand with a crisp right (Orange) steer input
	var flip_frame := _make_frame(0.58, 0.45, 0.66, 0.56, "T12 HID")
	for _i: int in range(28):
		var step_f := _make_frame(0.58, 0.12 if _i < 16 else 0.48, 0.66, 0.18 if _i < 16 else 0.58, "T12 HID")
		_app.world.step({0: step_f}, SimConstants.FIXED_DT)
		_app._active_lesson_hud = _app.lesson_manager.update(_app.world, SimConstants.FIXED_DT)
		_sim_time_s += SimConstants.FIXED_DT
	_app.world.drain_events()
	_app.lesson_manager.drain_events()

	# Ensure kart is unmistakably facing TOWARD the south camera with visible orange right-steer
	var pk: KartPhysics.KartState = _app.world.get_kart(0)
	if pk != null:
		pk.orientation = SimConstants.OrientationState.TOWARD
		pk.steer_angle = 0.36
		pk.last_steer_input = 0.48

	_app.last_frames = [flip_frame]
	_sync_showcase_frame(0, _app._active_lesson_hud, 1.0)
	return await _capture_png("03_lesson3_flip.png", 1.0)


func _shot_04_track2_sunny_park() -> bool:
	_app.start_race_session({
		"track_id": "sunny_park",
		"laps": 3,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 1,
		"ai_count": 2,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)

	# Let AI autopilot drive Kart 0 too for a lively mid-lap courtyard composition
	var helper_ai := AIDriver.new(0, 0, "Player 1")
	var last_f := _make_frame(0.70, 0.0, 0.78, 0.0, "T12 HID")
	for _i: int in range(115):
		var ai_inp: KartPhysics.KartInput = helper_ai.compute_input(
			_app.world.karts[0], _app.world.track, _app.world.powerups, _app.world.karts, SimConstants.FIXED_DT
		)
		last_f = _make_frame(ai_inp.throttle, ai_inp.steer, ai_inp.throttle, ai_inp.steer, "T12 HID")
		_app.world.step({0: ai_inp}, SimConstants.FIXED_DT)
		_sim_time_s += SimConstants.FIXED_DT
	_app.world.drain_events()

	# Switch to Elevated Driver's Stand camera so central fountain, flowerbeds & courtyard shine!
	_app.camera_rig.set_mode(CameraRig.MODE_DRIVER_STAND, true)
	_app.camera_rig.snap_to_target(_app.world.karts, 0)
	_app.world.set_camera_forward_2d(_app.camera_rig.get_camera_forward_2d())

	_app.last_frames = [last_f]
	_sync_showcase_frame(0, null, 0.35)
	return await _capture_png("04_track2_sunny_park.png", 0.35)


func _shot_05_track3_toyroom() -> bool:
	_app.start_race_session({
		"track_id": "toyroom_circuit",
		"laps": 3,
		"governor_idx": SimConstants.GovernorLevel.CLUB,
		"human_count": 1,
		"ai_count": 3,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)

	var helper_ai := AIDriver.new(0, 0, "Player 1")
	var last_f := _make_frame(0.75, 0.0, 0.82, 0.0, "T12 HID")
	for _i: int in range(155):
		var ai_inp: KartPhysics.KartInput = helper_ai.compute_input(
			_app.world.karts[0], _app.world.track, _app.world.powerups, _app.world.karts, SimConstants.FIXED_DT
		)
		last_f = _make_frame(ai_inp.throttle, ai_inp.steer, ai_inp.throttle, ai_inp.steer, "T12 HID")
		_app.world.step({0: ai_inp}, SimConstants.FIXED_DT)
		_sim_time_s += SimConstants.FIXED_DT
	_app.world.drain_events()

	_app.camera_rig.set_mode(CameraRig.MODE_FIXED_OVERHEAD, true)
	_app.camera_rig.snap_to_target(_app.world.karts, 0)
	_app.world.set_camera_forward_2d(_app.camera_rig.get_camera_forward_2d())

	_app.last_frames = [last_f]
	_sync_showcase_frame(0, null, 0.0)
	return await _capture_png("05_track3_toyroom.png", 0.0)


func _shot_06_race_4p_powerups() -> bool:
	_app.start_race_session({
		"track_id": "backyard_figure8",
		"laps": 3,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 4,
		"ai_count": 0,
		"powerups_enabled": true,
		"family_catchup": true,
	}, false)

	# Place all 4 numbered coloured karts in a vibrant mid-race pack with active power-up VFX!
	var progs: Array[float] = [0.06, 0.14, 0.24, 0.86]
	var lat_offs: Array[float] = [-1.0, 1.0, -0.7, 0.8]
	var names: Array[String] = ["Tux", "Penny", "Wilber", "Puffy"]
	for i: int in range(mini(_app.world.karts.size(), 4)):
		var k: KartPhysics.KartState = _app.world.karts[i]
		k.display_name = names[i]
		var samp: TrackData.SplineSample = _app.world.track.sample_at_progress(progs[i])
		var pos: Vector2 = samp.pos + samp.normal_left * lat_offs[i]
		var yaw: float = atan2(samp.tangent.y, samp.tangent.x)
		k.reset_at(pos, yaw, samp.s)
		k.lap = 2
		k.checkpoints_cleared = 2 + (i % 2)
		k.lap_timer = 14.3
		k.best_lap_time = 21.8 + float(i) * 0.4
		k.speed = 6.8 + float(3 - i) * 0.6
		k.steer_angle = 0.22 if (i % 2 == 0) else -0.20
		k.roll_rad = 0.07 if (i % 2 == 0) else -0.07
		k.track_progress = samp.progress
		k.total_race_progress = 1.0 + samp.progress
		k.rank = i + 1

	# Showcase all 4 kid-friendly power-ups simultaneously:
	# P1 Red (#1): Active Turbo Star (twin flames + rainbow star trail) & held Bubble Shield
	_app.world.karts[0].turbo_timer = 2.0
	_app.world.karts[0].held_powerup = SimConstants.PowerupType.BUBBLE_SHIELD

	# P2 Blue (#2): Active Bubble Shield (iridescent pulsing soap bubble) & held Turbo Star
	_app.world.karts[1].bubble_timer = 4.5
	_app.world.karts[1].held_powerup = SimConstants.PowerupType.TURBO_STAR

	# P3 Yellow (#3): Active Confetti Slow (swirling colourful paper squares) + confetti patch on track
	_app.world.karts[2].confetti_slow_timer = 1.6
	_app.world.karts[2].held_powerup = SimConstants.PowerupType.FRIENDLY_MAGNET
	var patch := PowerupSystem.ConfettiPatchState.new()
	patch.patch_id = 1
	patch.owner_kart_id = 1
	patch.pos = _app.world.karts[2].pos - _app.world.karts[2].forward_2d() * 2.2
	patch.radius = SimConstants.CONFETTI_PATCH_RADIUS
	patch.remaining_time = 6.0
	patch.grace_timer = 0.0
	_app.world.powerups.confetti_patches.append(patch)

	# P4 Green (#4): Active Friendly Magnet beam arcing toward P1 + held Confetti Slow
	_app.world.karts[3].magnet_timer = 2.5
	_app.world.karts[3].magnet_target_id = 0
	_app.world.karts[3].held_powerup = SimConstants.PowerupType.CONFETTI_SLOW

	# Re-classify orientations against overhead camera
	_app.camera_rig.set_mode(CameraRig.MODE_FIXED_OVERHEAD, true)
	_app.camera_rig.snap_to_target(_app.world.karts, 0)
	var cam_fwd: Vector2 = _app.camera_rig.get_camera_forward_2d()
	_app.world.set_camera_forward_2d(cam_fwd)
	for k: KartPhysics.KartState in _app.world.karts:
		k.orientation = KartPhysics.classify_orientation(k.forward_2d(), cam_fwd)

	_app.last_frames = [
		_make_frame(0.88, 0.25, 0.92, 0.30, "T12 HID"),
		_make_frame(0.75, -0.22, 0.80, -0.25, "GAMEPAD"),
		_make_frame(0.60, 0.15, 0.60, 0.15, "KEYBOARD P1"),
		_make_frame(0.82, -0.18, 0.82, -0.18, "KEYBOARD P2"),
	]
	_sync_showcase_frame(0, null, 0.0)
	return await _capture_png("06_race_4p_powerups.png", 0.0)


func _shot_07_lesson5_parking() -> bool:
	var win: Window = get_window()
	if win != null:
		win.size = Vector2i(1280, 720)
	_app.apply_parent_settings({"touch_gimbals_mode": "off"}, false)
	_app.start_lesson_session(5)

	# Clear all 5 slalom gates cleanly so the blue Driveway Garage Bay unlocks naturally
	var slalom_progs: Array[float] = [0.40, 0.48, 0.56, 0.64, 0.72]
	var pk: KartPhysics.KartState = _app.world.get_kart(0)
	for i: int in range(slalom_progs.size()):
		var samp: TrackData.SplineSample = _app.world.track.sample_at_progress(slalom_progs[i])
		var side: float = 1.0 if (i % 2 == 0) else -1.0
		var gate_pos: Vector2 = samp.pos + samp.normal_left * (1.65 * side)
		var gate_yaw: float = atan2(samp.tangent.y, samp.tangent.x)
		pk.reset_at(gate_pos - samp.tangent * 0.65, gate_yaw, samp.s)
		var pre_proj: TrackData.ProjectionResult = _app.world.track.project_point(pk.pos)
		pk.track_s = pre_proj.s
		pk.track_progress = pre_proj.progress
		_app._active_lesson_hud = _app.lesson_manager.update(_app.world, SimConstants.FIXED_DT)
		pk.pos = gate_pos + samp.tangent * 0.65
		var post_proj: TrackData.ProjectionResult = _app.world.track.project_point(pk.pos)
		pk.track_s = post_proj.s
		pk.track_progress = post_proj.progress
		_app._active_lesson_hud = _app.lesson_manager.update(_app.world, SimConstants.FIXED_DT)

	# Position Kart 0 smoothly heading south toward the open glowing blue Driveway Garage Bay!
	var bay: Dictionary = _app.world.track.get_garage_bay()
	var bay_center: Vector2 = bay.get("center", Vector2(-5.5, -13.8)) as Vector2
	pk.reset_at(Vector2(bay_center.x, -10.3), -PI * 0.5, 0.0)
	var bay_proj: TrackData.ProjectionResult = _app.world.track.project_point(pk.pos)
	pk.track_s = bay_proj.s
	pk.track_progress = bay_proj.progress
	pk.speed = 1.65
	pk.steer_angle = 0.08
	var park_frame := _make_frame(0.36, 0.14, 0.42, 0.18, "T12 HID")
	for _s: int in range(6):
		_app.world.step({0: park_frame}, SimConstants.FIXED_DT)
		_app._active_lesson_hud = _app.lesson_manager.update(_app.world, SimConstants.FIXED_DT)
		_sim_time_s += SimConstants.FIXED_DT
	_app.world.drain_events()
	_app.lesson_manager.drain_events()

	_app.camera_rig.set_mode(CameraRig.MODE_FIXED_OVERHEAD, true)
	_app.camera_rig.snap_to_target(_app.world.karts, 0)
	_app.world.set_camera_forward_2d(_app.camera_rig.get_camera_forward_2d())
	pk.orientation = SimConstants.OrientationState.TOWARD

	_app.last_frames = [park_frame]
	_sync_showcase_frame(0, _app._active_lesson_hud, _app._active_lesson_hud.turn_arc_opacity, false)
	return await _capture_png("07_lesson5_parking.png", _app._active_lesson_hud.turn_arc_opacity, false)


func _shot_08_android_touch_hud() -> bool:
	var win: Window = get_window()
	if win != null:
		win.size = Vector2i(1600, 720)
	await get_tree().process_frame
	await get_tree().process_frame

	_app.apply_parent_settings({"touch_gimbals_mode": "on"}, false)
	_app.start_race_session({
		"track_id": "sunny_park",
		"laps": 3,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 1,
		"ai_count": 2,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)

	var helper_ai := AIDriver.new(0, 0, "Player 1")
	for _i: int in range(55):
		var ai_inp: KartPhysics.KartInput = helper_ai.compute_input(
			_app.world.karts[0], _app.world.track, _app.world.powerups, _app.world.karts, SimConstants.FIXED_DT
		)
		_app.world.step({0: ai_inp}, SimConstants.FIXED_DT)
		_sim_time_s += SimConstants.FIXED_DT
	_app.world.drain_events()

	var pk: KartPhysics.KartState = _app.world.get_kart(0)
	if pk != null:
		pk.held_powerup = SimConstants.PowerupType.TURBO_STAR

	_app.camera_rig.set_mode(CameraRig.MODE_FIXED_OVERHEAD, true)
	_app.camera_rig.snap_to_target(_app.world.karts, 0)
	_app.world.set_camera_forward_2d(_app.camera_rig.get_camera_forward_2d())

	# High throttle (+90%) verifies FWD label stays completely clear of stick dot in Android 20:9 HUD!
	var touch_frame := _make_frame(0.90, -0.45, 0.90, -0.45, "TOUCH RC")
	_app.last_frames = [touch_frame]
	_sync_showcase_frame(0, null, 0.35, true)
	var ok: bool = await _capture_png("08_android_touch_hud.png", 0.35, true)

	if win != null:
		win.size = Vector2i(1280, 720)
	return ok


func _shot_09_first_person() -> bool:
	var win: Window = get_window()
	if win != null:
		win.size = Vector2i(1280, 720)
	await get_tree().process_frame
	await get_tree().process_frame

	_app.apply_parent_settings({"touch_gimbals_mode": "off"}, false)
	_app.start_race_session({
		"track_id": "sunny_park",
		"laps": 3,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 1,
		"ai_count": 2,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)

	# Position Player 1 (#1 Red) heading cleanly down the Sunny Park Courtyard south straight
	# with Pip (#2 Blue) and Bumble (#3 Yellow) racing ahead through the start gantry & boost pad!
	var fpv_progs: Array[float] = [0.955, 0.025, 0.075]
	var fpv_lats: Array[float] = [-0.55, 0.72, -0.78]
	for i: int in range(mini(_app.world.karts.size(), 3)):
		var k: KartPhysics.KartState = _app.world.karts[i]
		var samp: TrackData.SplineSample = _app.world.track.sample_at_progress(fpv_progs[i])
		var pos: Vector2 = samp.pos + samp.normal_left * fpv_lats[i]
		var yaw: float = atan2(samp.tangent.y, samp.tangent.x)
		k.reset_at(pos, yaw, samp.s)
		k.lap = 1
		k.checkpoints_cleared = 0
		k.lap_timer = 11.4
		k.speed = 7.2 if i == 0 else (6.9 if i == 1 else 6.6)
		k.steer_angle = 0.24 if i == 0 else (-0.10 if i == 1 else 0.14)
		k.last_steer_input = 0.36 if i == 0 else 0.0
		k.roll_rad = 0.045 if i == 0 else 0.0
		k.pitch_rad = 0.015 if i == 0 else 0.0
		k.track_progress = samp.progress
		k.total_race_progress = samp.progress
		k.rank = 3 - i

	var pk: KartPhysics.KartState = _app.world.get_kart(0)
	if pk != null:
		pk.held_powerup = SimConstants.PowerupType.TURBO_STAR

	_app.set_camera_mode(CameraRig.MODE_FIRST_PERSON, true)
	var cam_fwd: Vector2 = _app.camera_rig.get_camera_forward_2d()
	_app.world.set_camera_forward_2d(cam_fwd)
	for k: KartPhysics.KartState in _app.world.karts:
		k.orientation = KartPhysics.classify_orientation(k.forward_2d(), cam_fwd)

	var fpv_frame := _make_frame(0.76, 0.36, 0.82, 0.44, "T12 HID")
	_app.last_frames = [fpv_frame]
	_sync_showcase_frame(0, null, 0.35, false)
	var ok: bool = await _capture_png("09_first_person.png", 0.35, false)

	# Restore stationary overhead mode & kart meshes cleanly after FPV capture
	_app.set_camera_mode(CameraRig.MODE_FIXED_OVERHEAD, true)
	return ok


# ==============================================================================
# HELPERS
# ==============================================================================

func _make_frame(
	thr: float,
	steer: float,
	raw_thr: float,
	raw_steer: float,
	src: String
) -> T12Input.ControlFrame:
	var f := T12Input.ControlFrame.new()
	f.throttle = thr
	f.steer = steer
	f.raw_throttle = raw_thr
	f.raw_steer = raw_steer
	f.source_label = src
	f.connected = true
	return f


func _sync_showcase_frame(
	primary_idx: int,
	lesson_hud: Variant,
	arc_opacity: float,
	touch_visible: bool = false
) -> void:
	_app.camera_rig.update_camera(0.0, _app.world.karts, primary_idx)
	_app.world.set_camera_forward_2d(_app.camera_rig.get_camera_forward_2d())
	_app._sync_fpv_kart_visibility(primary_idx)
	var markers: Array = lesson_hud.world_markers if lesson_hud != null else []
	_app.track_renderer.sync_world(_app.world, markers, _sim_time_s)
	_app.kart_renderer.sync_karts(_app.world, arc_opacity, _sim_time_s)
	_app.hud_overlay.visible = true
	_app.hud_overlay.update_hud(
		_app.world,
		_app.last_frames,
		_app.camera_rig.get_mode_name(),
		60.0,
		16.6,
		lesson_hud,
		touch_visible
	)


func _capture_png(
	filename: String,
	arc_opacity_override: float = -1.0,
	touch_visible: bool = false
) -> bool:
	# Wait several rendered frames so lighting, shadows, MSAA, and UI Control layouts settle crisply
	for _i: int in range(6):
		await get_tree().process_frame
		_sim_time_s += SimConstants.FIXED_DT
		if _app.hud_overlay.visible:
			var lh: Variant = _app._active_lesson_hud if _app.state == AppMain.AppState.PLAYING_LESSON else null
			var ao: float = arc_opacity_override if arc_opacity_override >= 0.0 else _app.compute_turn_arc_opacity()
			_sync_showcase_frame(0, lh, ao, touch_visible)
		else:
			_app.track_renderer.sync_world(_app.world, [], _sim_time_s)
			_app.kart_renderer.sync_karts(_app.world, 0.0, _sim_time_s)

	await RenderingServer.frame_post_draw
	var vp: Viewport = get_viewport()
	if vp == null:
		push_error("SmokeVisualDriver: viewport is null for %s" % filename)
		return false
	var img: Image = vp.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("SmokeVisualDriver: captured empty image for %s" % filename)
		return false

	var out_path: String = "%s/%s" % [_out_dir, filename]
	var err: Error = img.save_png(out_path)
	if err != OK:
		push_error("SmokeVisualDriver: failed to save %s (err %d)" % [out_path, err])
		return false

	print("  [CAPTURED] %s (%dx%d)" % [out_path, img.get_width(), img.get_height()])
	return true
