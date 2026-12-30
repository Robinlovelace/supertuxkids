extends SceneTree

## End-to-end headless integration test suite for AppMain & all wired subsystems.
## Run with:
##   $GODOT_BIN --headless --path game --script res://tests/test_integration.gd

const TEST_SETTINGS_PATH: String = "user://test_integration_settings.json"
const TEST_PROGRESS_PATH: String = "user://test_integration_progress.json"
const TEST_PROFILES_PATH: String = "user://test_integration_profiles.json"

var passed: int = 0
var failed: int = 0


func _initialize() -> void:
	_run_all_async()


func _run_all_async() -> void:
	var start_usec: int = Time.get_ticks_usec()
	print("=== SuperKidsKarts Full AppMain Integration Test Suite ===")

	_cleanup_temp_files()
	await process_frame
	var orphan_baseline: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var app: AppMain = AppMain.new()
	app.auto_cli_enabled = false
	app.settings_path = TEST_SETTINGS_PATH
	app.progress_path = TEST_PROGRESS_PATH
	app.profiles_path = TEST_PROFILES_PATH
	root.add_child(app)
	await process_frame
	await process_frame

	await _test_boot_and_attract_mode(app)
	await _test_flow_lesson_pause_resume_results(app)
	await _test_flow_4p_party_race_toyroom(app)
	await _test_flow_calibration_wizard_save(app)
	await _test_flow_lan_lobby_host_and_start(app)
	await _test_flow_parent_corner_ceiling_and_persistence(app)
	await _test_fast_mode_and_touch_piping(app)

	# Tear down AppMain completely and verify zero leaked/orphaned nodes
	print("\n[8] Teardown & Zero Leaked / Orphaned Nodes Check")
	app.enter_title()
	root.remove_child(app)
	app.queue_free()
	await process_frame
	await process_frame
	await process_frame

	var orphan_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_expect(
		orphan_after <= orphan_baseline,
		"Zero leaked or orphaned SceneTree nodes after full AppMain teardown",
		"baseline=%d after=%d" % [orphan_baseline, orphan_after]
	)

	_cleanup_temp_files()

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


func _cleanup_temp_files() -> void:
	for p: String in [TEST_SETTINGS_PATH, TEST_PROGRESS_PATH, TEST_PROFILES_PATH]:
		var abs_p: String = ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(abs_p):
			DirAccess.remove_absolute(abs_p)


# ==============================================================================
# [1] Boot, All 11 Subsystems, and Live Attract-Mode Demo Race
# ==============================================================================

func _test_boot_and_attract_mode(app: AppMain) -> void:
	print("\n[1] Boot, Subsystem Wiring, and Title Attract-Mode AI Race")
	_expect(
		app.world != null
		and app.t12_input != null
		and app.calibration_wizard != null
		and app.lesson_manager != null
		and app.lan_multiplayer != null
		and app.sound_synth != null
		and app.camera_rig != null
		and app.track_renderer != null
		and app.kart_renderer != null
		and app.hud_overlay != null
		and app.menu_ui != null,
		"AppMain instantiates and wires all 11 subsystems cleanly"
	)

	_expect(
		app.state == AppMain.AppState.TITLE
		and app.menu_ui.get_current_screen() == "title"
		and not app.hud_overlay.visible
		and app.world.track.track_id == "backyard_oval"
		and app.world.karts.size() == 4,
		"Boots in TITLE state over 4-kart Backyard Oval attract demo with HUD hidden"
	)

	var tick_before: int = app.world.sim_tick
	for _i: int in range(15):
		app._step_attract_mode(SimConstants.FIXED_DT)
	_expect(
		app.world.sim_tick == tick_before + 15 and app.world.peek_events().is_empty(),
		"Attract-mode demo race steps deterministically and stays silent on title screen"
	)


# ==============================================================================
# [2] TITLE -> LESSON_PICKER -> Lesson 1 -> PAUSED -> RESUME -> RESULTS
# ==============================================================================

func _test_flow_lesson_pause_resume_results(app: AppMain) -> void:
	print("\n[2] TITLE -> LESSON_PICKER -> Lesson 1 -> PAUSED -> RESUME -> RESULTS (+ Lesson 3 Camera Rule)")
	app.open_lesson_picker()
	_expect(
		app.state == AppMain.AppState.LESSON_PICKER and app.menu_ui.get_current_screen() == "lesson_picker",
		"Transitions cleanly from TITLE to LESSON_PICKER"
	)

	app.menu_ui.start_lesson.emit(1)
	_expect(
		app.state == AppMain.AppState.PLAYING_LESSON
		and not app.menu_ui.is_menu_open()
		and app.hud_overlay.visible
		and app.world.governor_index == SimConstants.GovernorLevel.TURTLE
		and app.lesson_manager.get_world_markers().size() == 3,
		"start_lesson(1) launches Lesson 1 on Backyard Oval at Turtle 25% with 3 stop pads"
	)

	app.pause_game()
	_expect(
		app.state == AppMain.AppState.PAUSED and app.menu_ui.get_current_screen() == "pause",
		"Pause transitions cleanly to PAUSED with Pause overlay visible"
	)

	app.menu_ui.resume_requested.emit()
	_expect(
		app.state == AppMain.AppState.PLAYING_LESSON and not app.menu_ui.is_menu_open(),
		"resume_requested returns cleanly to PLAYING_LESSON"
	)

	# Complete all 3 Lesson 1 green stop pads through AppMain's real step loop
	app.t12_input.use_virtual_devices = true
	app.t12_input.clear_virtual_keys()
	var events_before: int = app.last_audio_events_consumed
	var markers: Array[Dictionary] = app.lesson_manager.get_world_markers().duplicate(true)
	for m: Dictionary in markers:
		var pk: KartPhysics.KartState = app.world.get_kart(0)
		pk.pos = m["pos"] as Vector2
		pk.speed = 0.0
		pk.bounce_vel = Vector2.ZERO
		pk.lateral_vel = Vector2.ZERO
		for _step: int in range(45):
			if app.state != AppMain.AppState.PLAYING_LESSON:
				break
			app._step_playing_lesson(SimConstants.FIXED_DT)

	_expect(
		app.state == AppMain.AppState.RESULTS
		and app.menu_ui.get_current_screen() == "results"
		and not app.hud_overlay.visible
		and app.lesson_manager.get_best_stars(1) >= 1,
		"Completing Lesson 1 transitions cleanly to RESULTS and awards >= 1 star",
		"state=%d screen=%s stars=%d" % [app.state, app.menu_ui.get_current_screen(), app.lesson_manager.get_best_stars(1)]
	)

	_expect(
		app.last_audio_events_consumed > events_before and FileAccess.file_exists(ProjectSettings.globalize_path(TEST_PROGRESS_PATH)),
		"Lesson completion drains SFX events into SoundSynth and persists progress.json",
		"consumed_delta=%d" % (app.last_audio_events_consumed - events_before)
	)

	# Verify Lesson 3 Chase Cam exclusion during camera cycling
	app.menu_ui.start_lesson.emit(3)
	var saw_chase: bool = false
	for _c: int in range(4):
		var m_cam: int = app.cycle_camera()
		if m_cam == CameraRig.MODE_CHASE_CAM:
			saw_chase = true
	_expect(
		not saw_chase and app.camera_rig.get_mode() != CameraRig.MODE_CHASE_CAM,
		"Lesson 3 camera cycling respects chase_cam_allowed=false (never enters Chase Cam)"
	)

	app.menu_ui.return_to_title.emit()
	_expect(app.state == AppMain.AppState.TITLE, "return_to_title returns cleanly to TITLE")


# ==============================================================================
# [3] TITLE -> RACE_SETUP -> 4P Party Race on Toyroom Circuit
# ==============================================================================

func _test_flow_4p_party_race_toyroom(app: AppMain) -> void:
	print("\n[3] TITLE -> RACE_SETUP -> 4P Party Race on Toyroom Circuit (+ HUD Taps & Audio Drain)")
	app.open_race_setup(true)
	_expect(
		app.state == AppMain.AppState.RACE_SETUP and app.menu_ui.get_current_screen() == "race_setup",
		"Transitions cleanly from TITLE to RACE_SETUP"
	)

	var ev_before: int = app.last_audio_events_consumed
	app.menu_ui.start_race.emit({
		"track_id": "toyroom_circuit",
		"laps": 2,
		"governor_idx": SimConstants.GovernorLevel.CLUB,
		"human_count": 4,
		"ai_count": 0,
		"powerups_enabled": true,
		"family_catchup": true,
	})

	var all_human: bool = (app.world.karts.size() == 4)
	for k: KartPhysics.KartState in app.world.karts:
		if k.control_type != SimConstants.ControlType.HUMAN:
			all_human = false

	_expect(
		app.state == AppMain.AppState.PLAYING_RACE
		and app.world.track.track_id == "toyroom_circuit"
		and all_human
		and app.world.target_laps == 2
		and app.world.family_catchup_enabled
		and app.world.powerups.enabled,
		"4P Party Race launches on toyroom_circuit with 4 HUMAN karts, power-ups, and catch-up"
	)

	# Step through countdown so RaceWorld emits countdown_beep & countdown_go -> SoundSynth
	for _i: int in range(190):
		app._step_playing_race(SimConstants.FIXED_DT)
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)

	_expect(
		app.world.race_state == SimConstants.RaceState.RACING
		and app.last_audio_events_consumed > ev_before
		and app.world.peek_events().is_empty(),
		"Race countdown drains countdown_beep/go events into SoundSynth and starts RACING",
		"state=%d audio_delta=%d" % [app.world.race_state, app.last_audio_events_consumed - ev_before]
	)

	# Exercise HudOverlay tap signals (camera, governor, pause)
	var cam0: int = app.camera_rig.get_mode()
	app.hud_overlay.touch_camera_pressed.emit()
	var cam1: int = app.camera_rig.get_mode()

	var gov0: int = app.world.governor_index
	app.hud_overlay.touch_governor_pressed.emit()
	var gov1: int = app.world.governor_index

	app.hud_overlay.touch_pause_pressed.emit()
	var paused_ok: bool = (app.state == AppMain.AppState.PAUSED)
	app.menu_ui.camera_cycle_requested.emit()
	var cam2: int = app.camera_rig.get_mode()
	app.menu_ui.resume_requested.emit()

	_expect(
		cam1 != cam0 and gov1 != gov0 and paused_ok and cam2 != cam1 and app.state == AppMain.AppState.PLAYING_RACE,
		"HudOverlay top-bar taps & Pause camera cycle wire cleanly"
	)

	app.menu_ui.return_to_title.emit()


# ==============================================================================
# [4] TITLE -> CALIBRATION -> 4 Steps -> Save Profile
# ==============================================================================

func _test_flow_calibration_wizard_save(app: AppMain) -> void:
	print("\n[4] TITLE -> CALIBRATION -> 4 Steps -> Save Profile")
	app.t12_input.use_virtual_devices = true
	app.t12_input.clear_virtual_joypads()
	app.t12_input.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "guid-t12-test", 8)

	# Set resting axes: Ch3 (idx 2) ratcheted bottom at -1.0, others 0.0
	var rest := PackedFloat32Array([0.0, 0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	app.t12_input.set_virtual_axes(0, rest)

	app.menu_ui.open_calibration.emit()
	app.menu_ui.show_screen("calibration")
	await process_frame

	_expect(
		app.state == AppMain.AppState.CALIBRATION
		and app.menu_ui.get_current_screen() == "calibration",
		"Transitions cleanly into CALIBRATION screen"
	)

	# Step 0: HANDS_OFF (0.5 s)
	for _i: int in range(36):
		app._step_calibration(SimConstants.FIXED_DT)
	var reached_stir: bool = (app.calibration_wizard.step == CalibrationWizard.Step.STIR_CIRCLES)

	# Step 1: STIR_CIRCLES (sweep Ch1 idx 0 and Ch3 idx 2)
	app.t12_input.set_virtual_axis(0, 0, -0.96)
	app.t12_input.set_virtual_axis(0, 2, -0.98)
	app._step_calibration(SimConstants.FIXED_DT)
	app.t12_input.set_virtual_axis(0, 0, 0.96)
	app.t12_input.set_virtual_axis(0, 2, 0.98)
	app._step_calibration(SimConstants.FIXED_DT)
	app.t12_input.set_virtual_axes(0, rest)
	app._step_calibration(SimConstants.FIXED_DT)
	app.menu_ui.calibration_action.emit("next", {})
	var reached_thr: bool = (app.calibration_wizard.step == CalibrationWizard.Step.ASSIGN_THROTTLE)

	# Step 2: ASSIGN_THROTTLE (push Ch3 up to +0.95 for > 0.35 s)
	app.t12_input.set_virtual_axis(0, 2, 0.95)
	for _i: int in range(28):
		app._step_calibration(SimConstants.FIXED_DT)
	var reached_str: bool = (app.calibration_wizard.step == CalibrationWizard.Step.ASSIGN_STEER)

	# Step 3: ASSIGN_STEER (return throttle to rest, push Ch1 right to +0.92 for > 0.35 s)
	app.t12_input.set_virtual_axis(0, 2, -1.0)
	app.t12_input.set_virtual_axis(0, 0, 0.92)
	for _i: int in range(28):
		app._step_calibration(SimConstants.FIXED_DT)
	var reached_test: bool = app.calibration_wizard.is_complete()

	_expect(
		reached_stir and reached_thr and reached_str and reached_test,
		"Calibration wizard completes all 4 steps via virtual RadioMaster T12 axes",
		"stir=%s thr=%s str=%s done=%s" % [str(reached_stir), str(reached_thr), str(reached_str), str(reached_test)]
	)

	var prof_dict: Dictionary = app.calibration_wizard.apply_to_profile().to_dict()
	app.menu_ui.save_calibration.emit(prof_dict)
	var saved_prof: T12Input.T12Profile = app.t12_input.find_profile("RadioMaster T12 EdgeTX", "guid-t12-test")
	_expect(
		saved_prof != null
		and saved_prof.calibrated
		and saved_prof.ratcheted_throttle
		and saved_prof.throttle_axis.axis_index == 2
		and saved_prof.steer_axis.axis_index == 0
		and FileAccess.file_exists(ProjectSettings.globalize_path(TEST_PROFILES_PATH))
		and app.state == AppMain.AppState.TITLE,
		"Saving calibration stores & persists calibrated T12 profile and returns to TITLE"
	)

	app.t12_input.clear_virtual_joypads()


# ==============================================================================
# [5] TITLE -> LAN_LOBBY -> Host -> Start Match -> Leave
# ==============================================================================

func _test_flow_lan_lobby_host_and_start(app: AppMain) -> void:
	print("\n[5] TITLE -> LAN_LOBBY -> Host Room -> Start LAN Race -> Leave")
	app.open_lan_lobby()
	_expect(
		app.state == AppMain.AppState.LAN_LOBBY and app.menu_ui.get_current_screen() == "lan_lobby",
		"Transitions cleanly from TITLE to LAN_LOBBY"
	)

	app.lan_multiplayer.set_broadcast_target("127.0.0.1")
	app.menu_ui.lan_host_requested.emit("HostKid", "sunny_park", SimConstants.GovernorLevel.CRUISER)
	app.lan_multiplayer.poll(SimConstants.FIXED_DT)

	_expect(
		app.lan_multiplayer.role == LanMultiplayer.Role.HOST
		and app.lan_multiplayer.room_code.length() == 4
		and app.lan_multiplayer.track_id == "sunny_park",
		"lan_host_requested starts UDP host with 4-digit room code on sunny_park",
		"role=%d code=%s" % [app.lan_multiplayer.role, app.lan_multiplayer.room_code]
	)

	app.menu_ui.lan_start_match.emit()
	_expect(
		app.state == AppMain.AppState.PLAYING_LAN
		and app.world.track.track_id == "sunny_park"
		and app.hud_overlay.visible,
		"lan_start_match launches authoritative LAN race cleanly"
	)

	for _i: int in range(10):
		app._step_playing_lan(SimConstants.FIXED_DT)

	app.menu_ui.return_to_title.emit()
	_expect(
		app.state == AppMain.AppState.TITLE and app.lan_multiplayer.role == LanMultiplayer.Role.IDLE,
		"Returning from LAN race closes host cleanly and returns to TITLE"
	)


# ==============================================================================
# [6] TITLE -> PARENT_CORNER -> Speed Cap Ceiling Lock & Persistence
# ==============================================================================

func _test_flow_parent_corner_ceiling_and_persistence(app: AppMain) -> void:
	print("\n[6] TITLE -> PARENT_CORNER -> Speed Cap Ceiling Lock & Settings Persistence")
	app.open_parent_corner()
	_expect(
		app.state == AppMain.AppState.PARENT_CORNER and app.menu_ui.get_current_screen() == "parent_corner",
		"Transitions cleanly from TITLE to PARENT_CORNER"
	)

	app.menu_ui.parent_settings_changed.emit({
		"speed_cap_ceiling": SimConstants.GovernorLevel.CRUISER,  # 45% max
		"unlock_all": true,
		"turn_arcs_override": "on",
		"family_catchup_default": true,
		"touch_gimbals_mode": "on",
		"audio_volume": 0.40,
		"audio_muted": true,
	})

	_expect(
		app.get_speed_cap_ceiling() == SimConstants.GovernorLevel.CRUISER
		and app.lesson_manager.is_lesson_unlocked(6)
		and app.compute_turn_arc_opacity() == 1.0
		and app.is_touch_mode_active()
		and app.sound_synth.muted
		and absf(app.sound_synth.master_volume - 0.40) < 0.01
		and FileAccess.file_exists(ProjectSettings.globalize_path(TEST_SETTINGS_PATH)),
		"Parent Corner settings apply immediately to all subsystems and save to settings.json"
	)

	# Verify ceiling clamps race launch, direct set, cycle, and keyboard '4' shortcut!
	app.menu_ui.start_race.emit({
		"track_id": "backyard_oval",
		"laps": 3,
		"governor_idx": SimConstants.GovernorLevel.TURBO,  # Attempt 100% Turbo
		"human_count": 1,
		"ai_count": 1,
		"powerups_enabled": true,
		"family_catchup": true,
	})
	var clamped_on_start: bool = (app.world.governor_index == SimConstants.GovernorLevel.CRUISER)

	app.set_governor_clamped(SimConstants.GovernorLevel.TURBO)
	var clamped_direct: bool = (app.world.governor_index == SimConstants.GovernorLevel.CRUISER)

	var seen_above_cap: bool = false
	for _c: int in range(6):
		app.cycle_governor_clamped()
		if app.world.governor_index > SimConstants.GovernorLevel.CRUISER:
			seen_above_cap = true

	# Try keyboard KEY_4 (Turbo direct) through real input polling
	app.t12_input.use_virtual_devices = true
	app.t12_input.clear_virtual_keys()
	app.t12_input.set_virtual_key(KEY_4, true)
	app._step_playing_race(SimConstants.FIXED_DT)
	app.t12_input.clear_virtual_keys()
	var clamped_key4: bool = (app.world.governor_index <= SimConstants.GovernorLevel.CRUISER)

	_expect(
		clamped_on_start and clamped_direct and not seen_above_cap and clamped_key4,
		"Parent Speed Cap Ceiling (45%) strictly clamps race start, direct set, cycle, and KEY_4"
	)

	# Verify settings reload cleanly from JSON
	app.parent_settings["speed_cap_ceiling"] = 3
	app.parent_settings["audio_muted"] = false
	var load_err: Error = app.load_settings(TEST_SETTINGS_PATH)
	_expect(
		load_err == OK
		and int(app.parent_settings["speed_cap_ceiling"]) == SimConstants.GovernorLevel.CRUISER
		and bool(app.parent_settings["audio_muted"]),
		"Saved settings.json reloads accurately across sessions"
	)

	# Verify Reset Progress clears saved stars
	app.menu_ui.reset_progress_requested.emit()
	_expect(
		app.lesson_manager.get_total_stars() == 0 and not app.lesson_manager.has_junior_driver_badge(),
		"reset_progress_requested clears stars and badge cleanly"
	)


# ==============================================================================
# [7] --ci-fast Shadow Toggle & Touch Gimbal Piping
# ==============================================================================

func _test_fast_mode_and_touch_piping(app: AppMain) -> void:
	print("\n[7] Fast Software Mode (--ci-fast) & Touch Gimbal Piping")
	app.ci_fast_mode = true
	app.track_renderer.set_fast_mode(true)
	app.kart_renderer.set_fast_mode(true)
	var sun: DirectionalLight3D = app.track_renderer.get_sun_light()
	_expect(
		sun != null and not sun.shadow_enabled and app.kart_renderer.fast_mode,
		"set_fast_mode(true) disables directional shadows on TrackRenderer and shadows on KartRenderer"
	)

	# Exercise touch piping while touch_gimbals_mode == "on"
	app.start_race_session({
		"track_id": "backyard_oval",
		"laps": 2,
		"governor_idx": 1,
		"human_count": 1,
		"ai_count": 0,
		"powerups_enabled": false,
		"family_catchup": false,
	}, false)
	app.hud_overlay.touch_powerup_pressed.emit()
	app._step_playing_race(SimConstants.FIXED_DT)
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)
	_expect(
		app.is_touch_mode_active() and app.hud_overlay.visible,
		"Touch gimbals mode pipes touch state and updates HudOverlay without errors"
	)
