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
	print("=== Super Tux Kids (STK) Full AppMain Integration Test Suite ===")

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
	await _test_r1_render_ui_hud_app_regressions(app)
	await _test_r2_app_render_regressions(app)
	await _test_first_person_camera_mode(app)

	# Tear down AppMain completely and verify zero leaked/orphaned nodes
	print("\n[11] Teardown & Zero Leaked / Orphaned Nodes Check")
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


# ==============================================================================
# [8] Round 1 Render, HUD, Android Touch, Calibration & LAN Regressions
# ==============================================================================

func _test_r1_render_ui_hud_app_regressions(app: AppMain) -> void:
	print("\n[8] Round 1 Regressions: Top Banner, Boost Visibility, Shadow Restore, Touch Single-Fire, Cal & LAN")

	# 8a. Lesson 5 top-centre Tutorial Banner, hidden boost pads, and non-lap top-left HUD
	app.apply_parent_settings({"touch_gimbals_mode": "off"}, false)
	app.start_lesson_session(5)
	app.sync_visuals_and_audio(0.0)
	await process_frame
	await process_frame

	var tut_panel: Control = app.hud_overlay._tutorial_panel
	var tut_bottom: float = tut_panel.global_position.y + tut_panel.size.y
	_expect(
		tut_panel.visible and tut_panel.global_position.y < 80.0 and tut_bottom < 170.0,
		"R1-QA-01: Tutorial Banner docks cleanly at top-centre above track (clear of Lesson 5 garage bay)",
		"y=%.1f bottom=%.1f" % [tut_panel.global_position.y, tut_bottom]
	)

	var l5_lap_txt: String = app.hud_overlay._tl_lap_lbl.text
	app.start_lesson_session(1)
	app.sync_visuals_and_audio(0.0)
	var l1_lap_txt: String = app.hud_overlay._tl_lap_lbl.text
	app.start_lesson_session(4)
	app.sync_visuals_and_audio(0.0)
	var l4_lap_txt: String = app.hud_overlay._tl_lap_lbl.text
	_expect(
		l5_lap_txt.begins_with("SLALOM")
		and l1_lap_txt.begins_with("PADS")
		and l4_lap_txt.begins_with("LAP "),
		"R1-CC-19/R1-QA-15: Non-lap lessons show objective progress; lap lessons keep LAP x/y",
		"L5='%s' L1='%s' L4='%s'" % [l5_lap_txt, l1_lap_txt, l4_lap_txt]
	)

	# 8b. Boost chevron pad visibility in TrackRenderer (hidden in Lessons 1-5, visible in Races)
	app.start_lesson_session(1)
	app.sync_visuals_and_audio(0.0)
	var boost_nodes: Array = app.track_renderer._boost_pad_nodes
	var all_hidden_in_lesson: bool = not boost_nodes.is_empty()
	for bn: Variant in boost_nodes:
		if (bn as Node3D).visible:
			all_hidden_in_lesson = false

	app.start_race_session({
		"track_id": "backyard_oval",
		"laps": 2,
		"governor_idx": 1,
		"human_count": 1,
		"ai_count": 1,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)
	app.sync_visuals_and_audio(0.0)
	var all_visible_in_race: bool = not app.track_renderer._boost_pad_nodes.is_empty()
	for bn: Variant in app.track_renderer._boost_pad_nodes:
		if not (bn as Node3D).visible:
			all_visible_in_race = false

	_expect(
		all_hidden_in_lesson and all_visible_in_race,
		"R1-QA-02/R1-CC-04: TrackRenderer hides boost pads in Lessons 1-5 and shows them in Races",
		"lesson_hidden=%s race_visible=%s count=%d" % [str(all_hidden_in_lesson), str(all_visible_in_race), boost_nodes.size()]
	)

	# 8c. KartRenderer.set_fast_mode(false) restores shadows on chassis/wheels cleanly
	app.kart_renderer.set_fast_mode(true)
	var kart_root: Node3D = app.kart_renderer.get_kart_node(0)
	var off_casters: int = _count_shadow_casters(kart_root)
	app.kart_renderer.set_fast_mode(false)
	var restored_casters: int = _count_shadow_casters(kart_root)
	var num_plate: MeshInstance3D = kart_root.find_child("NumberPlate", true, false) as MeshInstance3D
	_expect(
		off_casters == 0
		and restored_casters > 0
		and num_plate != null
		and num_plate.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"R1-CC-19: KartRenderer.set_fast_mode(false) restores intended kart shadow casters cleanly",
		"off=%d restored=%d" % [off_casters, restored_casters]
	)

	# 8d. Android Touch Power-Up single-fire, disabled-mode guard, and Lessons 1-5 auto-hide
	app.apply_parent_settings({"touch_gimbals_mode": "off"}, false)
	app.sync_visuals_and_audio(0.0)
	var touch_off_ev := InputEventScreenTouch.new()
	touch_off_ev.index = 0
	touch_off_ev.pressed = true
	touch_off_ev.position = app.hud_overlay._throttle_gimbal.get_global_rect().get_center()
	var ignored_when_off: bool = not app.hud_overlay.handle_touch_event(touch_off_ev)

	app.apply_parent_settings({"touch_gimbals_mode": "on"}, false)
	app.start_lesson_session(1)
	app.sync_visuals_and_audio(0.0)
	var hidden_in_l1: bool = not app.hud_overlay._touch_powerup_btn.visible
	var cam_no_prefix: bool = not app.hud_overlay._tr_cam_btn.text.begins_with("[C] ")

	app.start_race_session({
		"track_id": "backyard_oval",
		"laps": 2,
		"governor_idx": 1,
		"human_count": 1,
		"ai_count": 0,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)
	app.sync_visuals_and_audio(0.0)
	await process_frame
	var pu_btn: Button = app.hud_overlay._touch_powerup_btn
	var pu_shown_in_race: bool = pu_btn.visible and not app.hud_overlay._powerup_panel.visible
	var pu_ignores_mouse: bool = (pu_btn.mouse_filter == Control.MOUSE_FILTER_IGNORE)

	var pu_fires: Array[int] = [0]
	var pu_cb: Callable = func() -> void: pu_fires[0] += 1
	app.hud_overlay.touch_powerup_pressed.connect(pu_cb)
	var pu_center: Vector2 = pu_btn.get_global_rect().get_center()
	var td := InputEventScreenTouch.new()
	td.index = 5
	td.pressed = true
	td.position = pu_center
	var tu := InputEventScreenTouch.new()
	tu.index = 5
	tu.pressed = false
	tu.position = pu_center
	app.hud_overlay.handle_touch_event(td)
	app.hud_overlay.handle_touch_event(tu)
	app.hud_overlay.touch_powerup_pressed.disconnect(pu_cb)

	# Verify single-fire propagation into T12Input (fires on poll 1, cleared on poll 2)
	app._pipe_touch_into_input()
	var f1: Array[T12Input.ControlFrame] = app.t12_input.poll_all()
	app._pipe_touch_into_input()
	var f2: Array[T12Input.ControlFrame] = app.t12_input.poll_all()
	var single_input_pulse: bool = (not f1.is_empty() and f1[0].powerup_pressed and not f2[0].powerup_pressed)

	_expect(
		ignored_when_off and hidden_in_l1 and cam_no_prefix and pu_shown_in_race and pu_ignores_mouse and pu_fires[0] == 1 and single_input_pulse,
		"R1-QA-13/R1-CC-13: Touch power-up hides in L1-5, ignores touch when OFF, hides 1P duplicate card, and single-fires",
		"off=%s l1=%s cam=%s race=%s mf=%s fires=%d pulse=%s" % [
			str(ignored_when_off), str(hidden_in_l1), str(cam_no_prefix), str(pu_shown_in_race),
			str(pu_ignores_mouse), pu_fires[0], str(single_input_pulse),
		]
	)
	app.apply_parent_settings({"touch_gimbals_mode": "off"}, false)

	# 8e. Calibration single source of truth, no-controller save guard, skip, and mid-wizard disconnect
	app.t12_input.use_virtual_devices = true
	app.t12_input.clear_virtual_joypads()
	app.t12_input.auto_assign_slots(1, false)
	var preset_before_save: int = app.t12_input.get_slot(0).preset
	app.open_calibration_screen()
	await process_frame
	app._step_calibration(SimConstants.FIXED_DT)
	var save_disabled_no_dev: bool = app.menu_ui._cal_save_btn.disabled
	app.menu_ui.save_calibration.emit({})
	var preset_after_save: int = app.t12_input.get_slot(0).preset
	_expect(
		preset_before_save == T12Input.Preset.KEYBOARD_P1
		and preset_after_save == T12Input.Preset.KEYBOARD_P1
		and save_disabled_no_dev,
		"R1-QA-05/R1-CC-09: Saving calibration with no USB controller preserves Slot 0 KEYBOARD_P1"
	)

	app.t12_input.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "guid-cal-r1", 8)
	app.t12_input.set_virtual_axes(0, PackedFloat32Array([0.0, 0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 0.0]))
	app.open_calibration_screen()
	await process_frame
	for _i: int in range(36):
		app._step_calibration(SimConstants.FIXED_DT)
	# Press Next via MenuUI button directly (proves zero duplicate step mutation across MenuUI + AppMain)
	app.menu_ui._cal_next_btn.pressed.emit()
	var single_step_ok: bool = (
		app.calibration_wizard.step == CalibrationWizard.Step.ASSIGN_THROTTLE
		and app.calibration_wizard.built_profile == null
	)
	# Skip advances cleanly to TEST_DRIVE
	app.menu_ui._cal_next_btn.pressed.emit()
	var skip_to_test_ok: bool = (
		app.calibration_wizard.step == CalibrationWizard.Step.TEST_DRIVE
		and app.calibration_wizard.built_profile != null
	)
	# Disconnect calibrated device mid-wizard
	app.t12_input.clear_virtual_joypads()
	app._step_calibration(SimConstants.FIXED_DT)
	var disconnect_reset_ok: bool = (
		app._selected_cal_device_id == -1
		and not app.menu_ui._cal_device_option.visible
		and app.menu_ui._cal_save_btn.disabled
	)
	_expect(
		single_step_ok and skip_to_test_ok and disconnect_reset_ok,
		"R1-QA-07/R1-CC-09: Calibration Next single-steps, Skip enters TEST_DRIVE, and disconnect resets UI cleanly",
		"next=%s skip=%s disc=%s" % [str(single_step_ok), str(skip_to_test_ok), str(disconnect_reset_ok)]
	)
	app.enter_title()

	# 8f. Mid-lesson T12 hotplug, 3P/4P controller helper note, and LAN lifecycle fixes
	app.t12_input.clear_virtual_joypads()
	app.start_lesson_session(1)
	var pre_hp_preset: int = app.t12_input.get_slot(0).preset
	app.t12_input.register_virtual_joypad(2, "RadioMaster T12 EdgeTX", "guid-hotplug-r1", 8)
	app._on_joypad_connected(2, "RadioMaster T12 EdgeTX", true)
	var post_hp_slot: T12Input.PlayerSlot = app.t12_input.get_slot(0)
	_expect(
		pre_hp_preset == T12Input.Preset.KEYBOARD_P1
		and post_hp_slot.device_id == 2
		and post_hp_slot.preset == T12Input.Preset.T12_TWIN_STICK,
		"R1-QA-06: Plugging in T12 USB-C mid-lesson binds Slot 0 immediately",
		"pre=%d post_id=%d post_preset=%d" % [pre_hp_preset, post_hp_slot.device_id, post_hp_slot.preset]
	)
	app.t12_input.clear_virtual_joypads()

	# 3-4P Race Setup friendly controller note
	app.open_race_setup(true)
	app.menu_ui._rs_human_btns[2].pressed.emit()  # Select 3P with 0 USB controllers
	_expect(
		app.menu_ui._rs_ctrl_note_lbl.visible
		and app.menu_ui._rs_ctrl_note_lbl.text.contains("3 players"),
		"R1-QA-17/R1-CC-17: 3-4P Race Setup displays friendly controller note when <N inputs connected"
	)

	# LAN lobby dropdown wiring, empty port fallback, client results/disconnect/race-setup cleanup
	app.apply_parent_settings({"speed_cap_ceiling": SimConstants.GovernorLevel.TURBO}, false)
	app.open_lan_lobby()
	app.lan_multiplayer.set_broadcast_target("127.0.0.1")
	app.menu_ui.lan_host_requested.emit("HostR1", "backyard_oval", SimConstants.GovernorLevel.CRUISER)
	app.menu_ui.update_lan_lobby(app.lan_multiplayer.get_lobby_state())
	app.menu_ui._lan_track_option.select(3)  # toyroom_circuit
	app.menu_ui._lan_track_option.item_selected.emit(3)
	app.menu_ui._lan_gov_option.select(SimConstants.GovernorLevel.CLUB)
	app.menu_ui._lan_gov_option.item_selected.emit(SimConstants.GovernorLevel.CLUB)
	var host_dropdown_ok: bool = (
		app.lan_multiplayer.track_id == "toyroom_circuit"
		and app.lan_multiplayer.governor_index == SimConstants.GovernorLevel.CLUB
	)

	var joined_ports: Array[int] = []
	var jp_cb: Callable = func(_ip: String, port: int, _name: String) -> void: joined_ports.append(port)
	app.menu_ui.lan_join_requested.connect(jp_cb)
	app.menu_ui._lan_port_edit.text = ""
	# Find the Connect button by simulating its logic via empty port
	var connect_btns: Array[Node] = app.menu_ui.find_children("*", "Button", true, false)
	for b_node: Node in connect_btns:
		var b: Button = b_node as Button
		if b.text == "Connect":
			b.pressed.emit()
			break
	app.menu_ui.lan_join_requested.disconnect(jp_cb)
	var empty_port_ok: bool = (not joined_ports.is_empty() and joined_ports[0] == 45872)

	# Simulate LAN client on Results -> disabled "Waiting for Host...", Race Setup leaves LAN, disconnect from PAUSED returns to lobby
	app.lan_multiplayer.leave(false)
	app.lan_multiplayer.role = LanMultiplayer.Role.CLIENT
	app._resume_play_state = AppMain.AppState.PLAYING_LAN
	app.state = AppMain.AppState.RESULTS
	app.menu_ui.show_screen("results", app._build_race_results_context())
	var client_res_disabled: bool = (
		app.menu_ui._res_race_again_btn.disabled
		and app.menu_ui._res_race_again_btn.text == "Waiting for Host..."
	)
	app.menu_ui._res_change_track_btn.pressed.emit()
	app._sync_state_from_menu()
	var left_lan_on_setup: bool = (
		app.state == AppMain.AppState.RACE_SETUP
		and app.lan_multiplayer.role == LanMultiplayer.Role.IDLE
	)

	app.lan_multiplayer.role = LanMultiplayer.Role.CLIENT
	app._resume_play_state = AppMain.AppState.PLAYING_LAN
	app.state = AppMain.AppState.PAUSED
	app._on_lan_disconnected("host left")
	var disc_from_paused_ok: bool = (app.state == AppMain.AppState.LAN_LOBBY)

	_expect(
		host_dropdown_ok and empty_port_ok and client_res_disabled and left_lan_on_setup and disc_from_paused_ok,
		"R1-QA-10/R1-CC-14: LAN lobby dropdowns, empty port=45872, client Results lock, Race Setup leave, and PAUSED disconnect work cleanly",
		"drop=%s port=%s res=%s setup=%s disc=%s" % [
			str(host_dropdown_ok), str(empty_port_ok), str(client_res_disabled), str(left_lan_on_setup), str(disc_from_paused_ok),
		]
	)

	app.enter_title()


# ==============================================================================
# [9] Round 2 Regressions: Single-Fire LAN SFX, 3P Pause Hotplug, Paused LAN & CP Dimming
# ==============================================================================

func _test_r2_app_render_regressions(app: AppMain) -> void:
	print("\n[9] Round 2 Regressions: Single-Fire LAN SFX, 3P Pause Hotplug, Paused LAN & Non-Lap Beacons")
	app.apply_parent_settings({
		"speed_cap_ceiling": SimConstants.GovernorLevel.TURBO,
		"touch_gimbals_mode": "off",
	}, false)

	# 9a. Single-fire LAN client SFX (zero duplicates, zero unknown SFX names)
	var host_lan := LanMultiplayer.new()
	var host_world := RaceWorld.new()
	host_lan.set_broadcast_target("127.0.0.1")
	var host_err: Error = host_lan.start_host(
		"HostR2", "backyard_oval", SimConstants.GovernorLevel.CRUISER, 2, 45931, 45932
	)
	app.open_lan_lobby()
	var join_err: Error = app.lan_multiplayer.join_room("127.0.0.1", 45931, "ClientR2")
	for _i: int in range(12):
		host_lan.poll(SimConstants.FIXED_DT)
		app.lan_multiplayer.poll(SimConstants.FIXED_DT)
		if app.lan_multiplayer.net_state == LanMultiplayer.NetState.LOBBY:
			break

	host_lan.host_start_match(host_world, false)
	for _i: int in range(12):
		host_lan.poll(SimConstants.FIXED_DT)
		host_lan.host_step_world(host_world, null, SimConstants.FIXED_DT)
		if app.state == AppMain.AppState.PLAYING_LAN:
			app._step_playing_lan(SimConstants.FIXED_DT)
		else:
			app.lan_multiplayer.poll(SimConstants.FIXED_DT)

	# Park both karts cleanly away from track triggers so only injected transitions fire
	var hk0: KartPhysics.KartState = host_world.get_kart(0)
	var hk1: KartPhysics.KartState = host_world.get_kart(1)
	if hk0 != null:
		hk0.reset_at(Vector2(6.0, -9.0), 0.0, 0.0)
	if hk1 != null:
		hk1.reset_at(Vector2(-5.5, 9.0), PI, 0.0)
	for _i: int in range(12):
		host_lan.poll(SimConstants.FIXED_DT)
		host_lan.host_step_world(host_world, null, SimConstants.FIXED_DT)
		app._step_playing_lan(SimConstants.FIXED_DT)

	# Trigger one checkpoint, one star pickup, one Turbo Star, and one Confetti Slow on client kart
	app.sound_synth._voices.clear()
	app.world.drain_events()
	if hk1 != null:
		hk1.checkpoints_cleared = 1
		hk1.held_powerup = SimConstants.PowerupType.TURBO_STAR
		hk1.turbo_timer = 2.4
		hk1.confetti_slow_timer = 1.8

	var sfx_counts: Dictionary = {}
	var unknown_sfx: Array[String] = []
	for _i: int in range(18):
		host_lan.poll(SimConstants.FIXED_DT)
		host_lan.host_step_world(host_world, null, SimConstants.FIXED_DT)
		app._step_playing_lan(SimConstants.FIXED_DT)
		for v: SoundSynth.SfxVoice in app.sound_synth._voices:
			sfx_counts[v.kind] = int(sfx_counts.get(v.kind, 0)) + 1
			if not SoundSynth.SUPPORTED_SFX.has(v.kind):
				unknown_sfx.append(v.kind)
		app.sound_synth._voices.clear()

	_expect(
		host_err == OK
		and join_err == OK
		and app.state == AppMain.AppState.PLAYING_LAN
		and app.lan_multiplayer.local_kart_id == 1
		and not app.has_method("_sync_or_synthesize_lan_client_sfx")
		and int(sfx_counts.get("checkpoint_ding", 0)) == 1
		and int(sfx_counts.get("star_collect", 0)) == 1
		and int(sfx_counts.get("turbo_whoosh", 0)) == 1
		and int(sfx_counts.get("confetti_pop", 0)) == 1
		and unknown_sfx.is_empty(),
		"R2-QA-02/R2-CC-02: LAN client SFX fires once per event with zero duplicates and zero unknown SFX names",
		"counts=%s unknown=%s" % [str(sfx_counts), str(unknown_sfx)]
	)

	# 9b. Paused LAN client keeps local_kart_id camera, drains events silently, and survives >5 s Calibration
	app.set_camera_mode(CameraRig.MODE_CHASE_CAM, true)
	app.camera_rig.snap_to_target(app.world.karts, app.lan_multiplayer.local_kart_id)
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)

	app.pause_game()
	app.sound_synth._voices.clear()
	if hk1 != null:
		hk1.checkpoints_cleared = 2
		hk1.bubble_timer = 3.5
		hk1.magnet_timer = 2.5

	for _i: int in range(30):
		host_lan.poll(SimConstants.FIXED_DT)
		host_lan.host_step_world(host_world, null, SimConstants.FIXED_DT)
		app._physics_process(SimConstants.FIXED_DT)
		app.sync_visuals_and_audio(0.05)

	var k0_world: Vector3 = SimConstants.sim_to_world(app.world.get_kart(0).pos, 0.0)
	var k1_world: Vector3 = SimConstants.sim_to_world(app.world.get_kart(1).pos, 0.0)
	var cam_pos: Vector3 = app.camera_rig.get_camera().global_position
	var cam_kept_local: bool = (
		cam_pos.distance_to(k1_world) < 8.0
		and cam_pos.distance_to(k1_world) < cam_pos.distance_to(k0_world) * 0.4
	)
	var paused_events_empty: bool = app.world.peek_events().is_empty()
	var paused_sfx_silent: bool = app.sound_synth._voices.is_empty()

	# Open Calibration from PAUSED during LAN match and hold > 5.5 s (past 5.0 s PEER_TIMEOUT_SEC)
	app.open_calibration_screen()
	for _i: int in range(340):
		host_lan.poll(SimConstants.FIXED_DT)
		host_lan.host_step_world(host_world, null, SimConstants.FIXED_DT)
		app._physics_process(SimConstants.FIXED_DT)
	var cal_survived_lan: bool = (
		app.state == AppMain.AppState.CALIBRATION
		and app.lan_multiplayer.role == LanMultiplayer.Role.CLIENT
		and app.world.peek_events().is_empty()
		and host_lan._peers.size() == 2
	)

	# Close calibration -> resume -> confirm zero buffered SFX burst on resume
	app._on_close_calibration()
	app.resume_game()
	app.sound_synth._voices.clear()
	app._step_playing_lan(SimConstants.FIXED_DT)
	var no_resume_burst: bool = app.sound_synth._voices.is_empty()

	_expect(
		cam_kept_local and paused_events_empty and paused_sfx_silent and cal_survived_lan and no_resume_burst,
		"R2-CC-08: Paused LAN client keeps local_kart_id camera, drains events silently without resume burst, and stays alive >5 s in Calibration",
		"cam=%s empty=%s silent=%s cal=%s no_burst=%s" % [
			str(cam_kept_local), str(paused_events_empty), str(paused_sfx_silent),
			str(cal_survived_lan), str(no_resume_burst),
		]
	)

	host_lan.leave(false)
	app.enter_title()

	# 9c. Hotplugging a USB controller while PAUSED (or in CALIBRATION) during a 3P local race preserves P2 & P3 slots
	app.t12_input.use_virtual_devices = true
	app.t12_input.clear_virtual_joypads()
	app.t12_input.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "guid-r2-p1", 8)
	app.start_race_session({
		"track_id": "backyard_oval",
		"laps": 2,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 3,
		"ai_count": 1,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)
	var p1_pre: int = app.t12_input.get_slot(0).preset
	var p2_pre: int = app.t12_input.get_slot(1).preset
	var p3_pre: int = app.t12_input.get_slot(2).preset

	app.pause_game()
	app.t12_input.register_virtual_joypad(3, "Xbox Wireless Controller", "guid-r2-extra", 8)
	app._on_joypad_connected(3, "Xbox Wireless Controller", false)
	var p1_paused: int = app.t12_input.get_slot(0).preset
	var p2_paused: int = app.t12_input.get_slot(1).preset
	var p3_paused: int = app.t12_input.get_slot(2).preset

	# Also verify connecting a device while CALIBRATION is opened from PAUSED never wipes P2/P3
	app.open_calibration_screen()
	app.t12_input.register_virtual_joypad(4, "Generic Gamepad", "guid-r2-cal", 8)
	app._on_joypad_connected(4, "Generic Gamepad", false)
	var p2_cal: int = app.t12_input.get_slot(1).preset
	var p3_cal: int = app.t12_input.get_slot(2).preset
	app._on_close_calibration()
	app.resume_game()

	# Start a 3P local race with 0 controllers (Slot 0=KB1, Slot 1=KB2, Slot 2=NONE), pause, then hotplug USB T12
	app.t12_input.clear_virtual_joypads()
	app.start_race_session({
		"track_id": "backyard_oval",
		"laps": 2,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 3,
		"ai_count": 0,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)
	app.pause_game()
	app.t12_input.register_virtual_joypad(5, "RadioMaster T12 EdgeTX", "guid-r2-p3slot", 8)
	app._on_joypad_connected(5, "RadioMaster T12 EdgeTX", true)
	var fill_p1_ok: bool = (app.t12_input.get_slot(0).preset == T12Input.Preset.KEYBOARD_P1)
	var fill_p2_ok: bool = (app.t12_input.get_slot(1).preset == T12Input.Preset.KEYBOARD_P2)
	var fill_p3_ok: bool = (
		app.t12_input.get_slot(2).preset == T12Input.Preset.T12_TWIN_STICK
		and app.t12_input.get_slot(2).device_id == 5
	)

	_expect(
		p1_pre == T12Input.Preset.T12_TWIN_STICK
		and p2_pre == T12Input.Preset.KEYBOARD_P1
		and p3_pre == T12Input.Preset.KEYBOARD_P2
		and p1_paused == p1_pre
		and p2_paused == p2_pre
		and p3_paused == p3_pre
		and p2_cal == p2_pre
		and p3_cal == p3_pre
		and fill_p1_ok
		and fill_p2_ok
		and fill_p3_ok,
		"R2-QA-03/R2-CC-07: Hotplugging a USB controller while PAUSED or in CALIBRATION preserves 3P slots and binds unassigned slots cleanly",
		"paused=(%d,%d,%d) cal=(%d,%d) fill=(%s,%s,%s)" % [
			p1_paused, p2_paused, p3_paused, p2_cal, p3_cal,
			str(fill_p1_ok), str(fill_p2_ok), str(fill_p3_ok),
		]
	)
	app.t12_input.clear_virtual_joypads()

	# 9d. Non-lap Lesson 1 checkpoint beacon stays neutral white (not pulsing gold); Lesson 4 stays pulsing gold
	app.start_lesson_session(1)
	app.track_renderer.sync_world(app.world, app.lesson_manager.get_world_markers(), 0.25)
	var cp0_bmat: StandardMaterial3D = app.track_renderer._checkpoint_beacon_mats[0]
	var cp0_smat: StandardMaterial3D = app.track_renderer._checkpoint_strip_mats[0]
	var l1_albedo_a: Color = cp0_bmat.albedo_color
	var l1_energy_a: float = cp0_bmat.emission_energy_multiplier
	var l1_strip_a: Color = cp0_smat.albedo_color if cp0_smat != null else Color.WHITE
	app.track_renderer.sync_world(app.world, app.lesson_manager.get_world_markers(), 1.0)
	var l1_energy_b: float = cp0_bmat.emission_energy_multiplier
	var l1_neutral: bool = (
		not app.world.checkpoints_enabled
		and l1_albedo_a.b > 0.75
		and l1_strip_a.b > 0.75
		and l1_energy_a < 0.5
		and absf(l1_energy_a - l1_energy_b) < 0.001
	)

	app.start_lesson_session(4)
	app.track_renderer.sync_world(app.world, app.lesson_manager.get_world_markers(), 0.25)
	var l4_bmat: StandardMaterial3D = app.track_renderer._checkpoint_beacon_mats[0]
	var l4_gold: bool = (
		app.world.checkpoints_enabled
		and l4_bmat.albedo_color.r > 0.9
		and l4_bmat.albedo_color.b < 0.3
		and l4_bmat.emission_energy_multiplier > 1.0
	)

	_expect(
		l1_neutral and l4_gold,
		"R2-CC-09: Non-lap Lesson 1 checkpoint beacons stay dim neutral white while lap Lesson 4 pulses gold",
		"l1_albedo=%s l1_e=%.2f/%.2f l4_albedo=%s l4_e=%.2f" % [
			str(l1_albedo_a), l1_energy_a, l1_energy_b, str(l4_bmat.albedo_color), l4_bmat.emission_energy_multiplier,
		]
	)

	# 9e. Lesson 5 slalom setup with track_progress updated from project_point marks all 5 gates done=true (R2-QA-04)
	app.start_lesson_session(5)
	var slalom_progs: Array[float] = [0.40, 0.48, 0.56, 0.64, 0.72]
	var l5_pk: KartPhysics.KartState = app.world.get_kart(0)
	for i: int in range(slalom_progs.size()):
		var samp: TrackData.SplineSample = app.world.track.sample_at_progress(slalom_progs[i])
		var side: float = 1.0 if (i % 2 == 0) else -1.0
		var gate_pos: Vector2 = samp.pos + samp.normal_left * (1.65 * side)
		var gate_yaw: float = atan2(samp.tangent.y, samp.tangent.x)
		l5_pk.reset_at(gate_pos - samp.tangent * 0.65, gate_yaw, samp.s)
		var pre_proj: TrackData.ProjectionResult = app.world.track.project_point(l5_pk.pos)
		l5_pk.track_s = pre_proj.s
		l5_pk.track_progress = pre_proj.progress
		app._active_lesson_hud = app.lesson_manager.update(app.world, SimConstants.FIXED_DT)
		l5_pk.pos = gate_pos + samp.tangent * 0.65
		var post_proj: TrackData.ProjectionResult = app.world.track.project_point(l5_pk.pos)
		l5_pk.track_s = post_proj.s
		l5_pk.track_progress = post_proj.progress
		app._active_lesson_hud = app.lesson_manager.update(app.world, SimConstants.FIXED_DT)

	var l5_markers: Array = app._active_lesson_hud.world_markers if app._active_lesson_hud != null else []
	var done_gates: int = 0
	for m: Variant in l5_markers:
		if m is Dictionary and String((m as Dictionary).get("type", "")) == "gate" and bool((m as Dictionary).get("done", false)):
			done_gates += 1
	_expect(
		done_gates == 5,
		"R2-QA-04: Lesson 5 slalom setup marks all 5 gates (including Gate #5) done=true",
		"done_gates=%d" % done_gates
	)

	app.enter_title()


# ==============================================================================
# [10] First-Person (FPV) Camera Mode, Mesh Hiding, Lesson 3 Lock & LAN Focus
# ==============================================================================

func _test_first_person_camera_mode(app: AppMain) -> void:
	print("\n[10] First-Person (FPV) Camera Mode, Mesh Hiding, HUD, Lesson 3 Lock & LAN Focus")
	app.apply_parent_settings({
		"speed_cap_ceiling": SimConstants.GovernorLevel.TURBO,
		"touch_gimbals_mode": "off",
	}, false)

	app.start_race_session({
		"track_id": "sunny_park",
		"laps": 3,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 1,
		"ai_count": 2,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)
	app.sync_visuals_and_audio(0.0)

	# 10a. Full 4-mode cycle: Fixed Overhead -> Elevated Driver's Stand -> Chase Cam -> First Person -> Fixed Overhead
	var modes: Array[int] = [app.camera_rig.get_mode()]
	var names: Array[String] = [app.camera_rig.get_mode_name()]
	for _i: int in range(4):
		modes.append(app.cycle_camera())
		names.append(app.camera_rig.get_mode_name())

	_expect(
		modes == [
			CameraRig.MODE_FIXED_OVERHEAD,
			CameraRig.MODE_DRIVER_STAND,
			CameraRig.MODE_CHASE_CAM,
			CameraRig.MODE_FIRST_PERSON,
			CameraRig.MODE_FIXED_OVERHEAD,
		]
		and names == [
			"Fixed Overhead",
			"Elevated Driver's Stand",
			"Chase Cam",
			"First Person",
			"Fixed Overhead",
		],
		"FPV camera cycle order is Fixed Overhead -> Elevated Driver's Stand -> Chase Cam -> First Person -> Fixed Overhead",
		"modes=%s names=%s" % [str(modes), str(names)]
	)

	# 10b. Verify FPV camera pose, near=0.12, FOV ~70, and orientation == AWAY even when heading South
	var pk: KartPhysics.KartState = app.world.get_kart(0)
	pk.reset_at(Vector2(-19.5, 0.0), -PI * 0.5, 0.0)  # Driving straight South (would be TOWARD in overhead!)
	pk.speed = 6.5
	pk.roll_rad = 0.06
	pk.pitch_rad = 0.03
	app.set_camera_mode(CameraRig.MODE_FIRST_PERSON, true)
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)
	app.world.step({}, SimConstants.FIXED_DT)
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)

	var cam: Camera3D = app.camera_rig.get_camera()
	var fpv_fwd_2d: Vector2 = app.camera_rig.get_camera_forward_2d()
	var dot_align: float = fpv_fwd_2d.dot(pk.forward_2d())
	var kart_world: Vector3 = SimConstants.sim_to_world(pk.pos, 0.0)
	var cam_rel_y: float = cam.global_position.y - kart_world.y
	var cam_horiz_dist: float = Vector2(cam.global_position.x - kart_world.x, cam.global_position.z - kart_world.z).length()

	_expect(
		absf(cam.near - CameraRig.FPV_NEAR) < 0.001
		and cam.fov >= 68.0 and cam.fov <= 72.0
		and cam_rel_y >= 0.90 and cam_rel_y <= 1.20
		and cam_horiz_dist <= 0.65
		and dot_align > 0.99
		and pk.orientation == SimConstants.OrientationState.AWAY,
		"FPV camera uses near=0.12, FOV 68-72, cockpit height, and aligns get_camera_forward_2d() with kart forward (no false TOWARD - FLIP!)",
		"near=%.3f fov=%.1f y=%.2f d=%.2f dot=%.3f orient=%d" % [
			cam.near, cam.fov, cam_rel_y, cam_horiz_dist, dot_align, int(pk.orientation)
		]
	)

	# 10c. HUD camera badge in desktop & touch modes + Pause menu camera button label
	var desktop_cam_label: String = app.hud_overlay._tr_cam_btn.text
	app.apply_parent_settings({"touch_gimbals_mode": "on"}, false)
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)
	var touch_cam_label: String = app.hud_overlay._tr_cam_btn.text
	app.apply_parent_settings({"touch_gimbals_mode": "off"}, false)
	app.pause_game()
	var pause_cam_label: String = app.menu_ui._pause_cam_btn.text
	app.resume_game()

	_expect(
		desktop_cam_label == "[C] First Person"
		and touch_cam_label == "First Person"
		and pause_cam_label == "Switch Camera (First Person)",
		"HUD badge shows '[C] First Person' / 'First Person' (touch) and Pause button shows 'Switch Camera (First Person)'",
		"desk='%s' touch='%s' pause='%s'" % [desktop_cam_label, touch_cam_label, pause_cam_label]
	)

	# 10d. FPV mesh hiding ONLY on primary kart (kart 0) including all 3D Tux Penguin driver parts,
	#      and full restoration on mode switch & track reset
	var k0_root: Node3D = app.kart_renderer.get_kart_node(0)
	var k1_root: Node3D = app.kart_renderer.get_kart_node(1)
	var hidden_names: Array[String] = [
		"DriverSeat", "TuxDriver", "TuxBody", "TuxBelly", "TuxScarf", "TuxScarfTail", "TuxScarfTrim",
		"TuxHead", "TuxCheekLeft", "TuxCheekRight", "TuxEyeWhiteLeft", "TuxEyeWhiteRight",
		"TuxEyePupilLeft", "TuxEyePupilRight", "TuxBeak", "DriverHelmet", "DriverHelmetStripe",
		"DriverVisor", "TuxGoggleLensLeft", "TuxGoggleLensRight",
		"TuxFlipperLeft", "TuxFlipperRight", "TuxSteeringWheel",
		"RollBarLeft", "RollBarRight", "RollBarTop",
		"SpoilerStrutLeft", "SpoilerStrutRight", "SpoilerWing",
		"SpoilerEndplateLeft", "SpoilerEndplateRight", "AntennaPivot",
	]
	var keep_visible_names: Array[String] = [
		"NumberPlate", "FrontLeftPivot", "FrontRightPivot",
		"HeadlightCones", "PlayerGroundRing",
	]

	var p0_hidden_ok: bool = (app.kart_renderer.get_first_person_kart() == 0)
	var p1_intact_ok: bool = true
	for n: String in hidden_names:
		var c0: Node3D = k0_root.find_child(n, true, false) as Node3D
		var c1: Node3D = k1_root.find_child(n, true, false) as Node3D
		if c0 == null or c0.visible:
			p0_hidden_ok = false
		if c1 == null or not c1.visible:
			p1_intact_ok = false
	var p0_front_visible_ok: bool = true
	for n: String in keep_visible_names:
		var f0: Node3D = k0_root.find_child(n, true, false) as Node3D
		if f0 == null or not f0.visible:
			p0_front_visible_ok = false

	# Verify Bubble Shield / Confetti / Magnet VFX sync cleanly in FPV without blinding or errors
	pk.bubble_timer = 4.0
	pk.confetti_slow_timer = 1.5
	pk.magnet_timer = 2.0
	pk.magnet_target_id = 1
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)
	var bubble_mi: MeshInstance3D = k0_root.find_child("BubbleShieldVFX", true, false) as MeshInstance3D
	var bubble_smat: ShaderMaterial = bubble_mi.material_override as ShaderMaterial if bubble_mi != null else null
	var bubble_fpv_alpha: float = float(bubble_smat.get_shader_parameter("alpha_scale")) if bubble_smat != null else 1.0
	var bubble_vfx_ok: bool = (bubble_mi != null and bubble_mi.visible and bubble_fpv_alpha <= 0.30)

	# Switch back to Fixed Overhead and verify ALL hidden meshes restore immediately!
	app.cycle_camera()
	var restored_immediately_ok: bool = (
		app.camera_rig.get_mode() == CameraRig.MODE_FIXED_OVERHEAD
		and app.kart_renderer.get_first_person_kart() == -1
		and absf(cam.near - CameraRig.DEFAULT_NEAR) < 0.001
	)
	for n: String in hidden_names:
		var c0: Node3D = k0_root.find_child(n, true, false) as Node3D
		if c0 == null or not c0.visible:
			restored_immediately_ok = false
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)
	var bubble_restored_alpha: float = float(bubble_smat.get_shader_parameter("alpha_scale")) if bubble_smat != null else 0.0

	# Re-enter FPV, then restart race on a different track and verify all meshes are visible!
	app.set_camera_mode(CameraRig.MODE_FIRST_PERSON, true)
	app.start_race_session({
		"track_id": "backyard_oval",
		"laps": 2,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 1,
		"ai_count": 1,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)
	var k0_after_reset: Node3D = app.kart_renderer.get_kart_node(0)
	var restored_after_track_change: bool = (app.kart_renderer.get_first_person_kart() == -1)
	for n: String in hidden_names:
		var c0_new: Node3D = k0_after_reset.find_child(n, true, false) as Node3D
		if c0_new == null or not c0_new.visible:
			restored_after_track_change = false

	_expect(
		p0_hidden_ok
		and p1_intact_ok
		and p0_front_visible_ok
		and bubble_vfx_ok
		and restored_immediately_ok
		and bubble_restored_alpha > 0.9
		and restored_after_track_change,
		"FPV hides cockpit/rear meshes ONLY on primary kart, softens Bubble Shield inside FPV, and restores 100% of meshes immediately on mode exit or track change",
		"p0_hid=%s p1_intact=%s front=%s bub=%.2f->%.2f rest=%s reset=%s" % [
			str(p0_hidden_ok), str(p1_intact_ok), str(p0_front_visible_ok),
			bubble_fpv_alpha, bubble_restored_alpha, str(restored_immediately_ok), str(restored_after_track_change),
		]
	)

	# 10e. Lesson 3 (chase_allowed=false) skips BOTH Chase Cam & First Person, and forcing FPV caps stars <= 2
	app.start_lesson_session(3)
	var saw_follow_cam: bool = false
	for _c: int in range(6):
		var cm: int = app.cycle_camera()
		if cm == CameraRig.MODE_CHASE_CAM or cm == CameraRig.MODE_FIRST_PERSON:
			saw_follow_cam = true
	var l3_cycle_blocked: bool = not saw_follow_cam

	# Forcing FPV during Lesson 3 records chase_cam_used = true and caps mastery <= 2 stars
	app.set_camera_mode(CameraRig.MODE_FIRST_PERSON, true)
	var l3_fpv_recorded: bool = app.lesson_manager.get_hud_state().chase_cam_used
	var l3_pk: KartPhysics.KartState = app.world.get_kart(0)
	l3_pk.wall_hits = 0
	var l3_stars_if_forced: int = app.lesson_manager._calculate_stars(3, l3_pk)
	_expect(
		l3_cycle_blocked and l3_fpv_recorded and l3_stars_if_forced <= 2,
		"Lesson 3 (chase_allowed=false) skips both Chase Cam and First Person, and forced FPV records follow-cam usage (stars <= 2)",
		"cycle_blk=%s recorded=%s stars=%d" % [str(l3_cycle_blocked), str(l3_fpv_recorded), l3_stars_if_forced]
	)

	# 10f. LAN Client focusing local_kart_id == 1 in FPV hides meshes ONLY on kart 1 (not kart 0)
	var host_lan := LanMultiplayer.new()
	var host_world := RaceWorld.new()
	host_lan.set_broadcast_target("127.0.0.1")
	host_lan.start_host("HostFPV", "backyard_oval", SimConstants.GovernorLevel.CRUISER, 2, 45941, 45942)
	app.open_lan_lobby()
	app.lan_multiplayer.join_room("127.0.0.1", 45941, "ClientFPV")
	for _i: int in range(12):
		host_lan.poll(SimConstants.FIXED_DT)
		app.lan_multiplayer.poll(SimConstants.FIXED_DT)
		if app.lan_multiplayer.net_state == LanMultiplayer.NetState.LOBBY:
			break
	host_lan.host_start_match(host_world, false)
	for _i: int in range(12):
		host_lan.poll(SimConstants.FIXED_DT)
		host_lan.host_step_world(host_world, null, SimConstants.FIXED_DT)
		if app.state == AppMain.AppState.PLAYING_LAN:
			app._step_playing_lan(SimConstants.FIXED_DT)
		else:
			app.lan_multiplayer.poll(SimConstants.FIXED_DT)

	var lan_k0: KartPhysics.KartState = host_world.get_kart(0)
	var lan_k1: KartPhysics.KartState = host_world.get_kart(1)
	if lan_k0 != null:
		lan_k0.reset_at(Vector2(8.0, -9.0), 0.0, 0.0)
	if lan_k1 != null:
		lan_k1.reset_at(Vector2(-8.0, 9.0), PI, 0.0)
	for _i: int in range(10):
		host_lan.poll(SimConstants.FIXED_DT)
		host_lan.host_step_world(host_world, null, SimConstants.FIXED_DT)
		app._step_playing_lan(SimConstants.FIXED_DT)

	app.set_camera_mode(CameraRig.MODE_FIRST_PERSON, true)
	app.sync_visuals_and_audio(SimConstants.FIXED_DT)
	var lan_cam_pos: Vector3 = app.camera_rig.get_camera().global_position
	var lan_k0_w: Vector3 = SimConstants.sim_to_world(app.world.get_kart(0).pos, 0.0)
	var lan_k1_w: Vector3 = SimConstants.sim_to_world(app.world.get_kart(1).pos, 0.0)
	var lan_k0_helmet: Node3D = app.kart_renderer.get_kart_node(0).find_child("DriverHelmet", true, false) as Node3D
	var lan_k1_helmet: Node3D = app.kart_renderer.get_kart_node(1).find_child("DriverHelmet", true, false) as Node3D

	_expect(
		app.lan_multiplayer.local_kart_id == 1
		and app.kart_renderer.get_first_person_kart() == 1
		and lan_cam_pos.distance_to(lan_k1_w) < 2.0
		and lan_cam_pos.distance_to(lan_k0_w) > 10.0
		and lan_k0_helmet != null and lan_k0_helmet.visible
		and lan_k1_helmet != null and not lan_k1_helmet.visible,
		"LAN client in FPV mounts camera on local_kart_id=1 and hides cockpit meshes ONLY on kart 1",
		"fpv_id=%d d1=%.2f d0=%.2f h0=%s h1=%s" % [
			app.kart_renderer.get_first_person_kart(),
			lan_cam_pos.distance_to(lan_k1_w),
			lan_cam_pos.distance_to(lan_k0_w),
			str(lan_k0_helmet.visible if lan_k0_helmet != null else false),
			str(lan_k1_helmet.visible if lan_k1_helmet != null else true),
		]
	)

	# 10g. Super Tux Kids (STK) default character names & TUX SCHOOL HUD header
	app.start_race_session({
		"track_id": "backyard_oval",
		"laps": 2,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 4,
		"ai_count": 0,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)
	var p4_names: Array[String] = []
	for k_p: KartPhysics.KartState in app.world.karts:
		p4_names.append(k_p.display_name)
	app.start_lesson_session(1)
	app.sync_visuals_and_audio(0.0)
	var tux_school_hdr: String = app.hud_overlay._tl_title_lbl.text
	var l1_driver_name: String = app.world.karts[0].display_name
	_expect(
		p4_names == ["Tux", "Penny", "Wilber", "Puffy"]
		and l1_driver_name == "Tux"
		and tux_school_hdr == "TUX SCHOOL  |  LESSON 1",
		"STK defaults assign Tux/Penny/Wilber/Puffy names and display 'TUX SCHOOL  |  LESSON 1' HUD header",
		"4p=%s l1=%s hdr='%s'" % [str(p4_names), l1_driver_name, tux_school_hdr]
	)

	host_lan.leave(false)
	app.enter_title()


func _count_shadow_casters(node: Node) -> int:
	if node == null:
		return 0
	var count: int = 0
	if node is GeometryInstance3D:
		if (node as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			count += 1
	for child: Node in node.get_children():
		count += _count_shadow_casters(child)
	return count
