class_name AppMain
extends Node3D

## Top-level integrator for Super Tux Kids (STK).
## Wires RaceWorld, T12Input, CalibrationWizard, SoundSynth, LessonManager,
## LanMultiplayer, CameraRig, TrackRenderer, KartRenderer, HudOverlay, and MenuUI
## into a single deterministic 60 Hz gameplay loop with full CLI support
## (--ci-fast, --smoke-test, --capture-dir=<abs_path>).

enum AppState {
	TITLE = 0,
	LESSON_PICKER = 1,
	RACE_SETUP = 2,
	CALIBRATION = 3,
	LAN_LOBBY = 4,
	PLAYING_LESSON = 5,
	PLAYING_RACE = 6,
	PLAYING_LAN = 7,
	PAUSED = 8,
	RESULTS = 9,
	PARENT_CORNER = 10,
}

const DEFAULT_SETTINGS_PATH: String = "user://settings.json"
const SETTINGS_VERSION: int = 1
const SMOKE_TEST_TOTAL_FRAMES: int = 120
const STK_PLAYER_NAMES: Array[String] = ["Tux", "Penny", "Wilber", "Puffy"]
const STK_AI_NAMES: Array[String] = ["Penny", "Wilber", "Puffy", "Konqi"]

# Core subsystems (public for testing and visual showcase drivers)
var world: RaceWorld = null
var t12_input: T12Input = null
var calibration_wizard: CalibrationWizard = null
var lesson_manager: LessonManager = null
var lan_multiplayer: LanMultiplayer = null

var sound_synth: SoundSynth = null
var voice_coach: VoiceCoach = null
var camera_rig: CameraRig = null
var track_renderer: TrackRenderer = null
var kart_renderer: KartRenderer = null
var hud_overlay: HudOverlay = null
var menu_ui: MenuUI = null

# Configurable persistence paths & test switches
var settings_path: String = DEFAULT_SETTINGS_PATH
var progress_path: String = LessonManager.DEFAULT_PROGRESS_PATH
var profiles_path: String = T12Input.DEFAULT_PROFILES_PATH
var auto_cli_enabled: bool = true
var ci_fast_mode: bool = false

# Explicit top-level app state
var state: AppState = AppState.TITLE
var _resume_play_state: AppState = AppState.PLAYING_RACE
var _calibration_return_state: AppState = AppState.TITLE

# Parent Corner settings (canonical keys matching MenuUI.apply_parent_settings)
var parent_settings: Dictionary = {
	"speed_cap_ceiling": SimConstants.GovernorLevel.TURBO,
	"unlock_all": false,
	"turn_arcs_override": "auto",        # "auto" | "on" | "off"
	"family_catchup_default": false,
	"touch_gimbals_mode": "auto",        # "auto" | "on" | "off"
	"audio_volume": 0.75,
	"audio_muted": false,
	"voice_coach_enabled": true,
}

# Active session metadata
var _active_lesson_id: int = 1
var _active_lesson_hud: LessonManager.LessonHudState = null
var _last_race_config: Dictionary = {
	"track_id": "backyard_oval",
	"laps": 3,
	"governor_idx": SimConstants.GovernorLevel.CRUISER,
	"human_count": 1,
	"ai_count": 2,
	"powerups_enabled": true,
	"family_catchup": false,
	"kid_boost_kart_id": -1,
}

# Runtime state
var last_frames: Array[T12Input.ControlFrame] = []
var last_audio_events_consumed: int = 0
var _built_track_id: String = ""
var _attract_active: bool = false
var _selected_cal_device_id: int = -1
var _elapsed_s: float = 0.0
var _fps_smoothed: float = 60.0
var _frame_ms_smoothed: float = 16.67
var _lan_ui_refresh_accum: float = 0.0
var _lan_results_keepalive_accum: float = 0.0
var _subsystems_initialized: bool = false
var _last_voice_wrong_way: bool = false
var _last_voice_final_lap: bool = false
var _last_voice_callout_cue_id: String = ""

# CLI modes
var _smoke_test_active: bool = false
var _smoke_frames_done: int = 0
var _smoke_start_pos: Vector2 = Vector2.ZERO
var _smoke_cam_switched: bool = false
var _smoke_gov_switched: bool = false
var _capture_dir: String = ""
var _visual_driver: Node = null


func _ready() -> void:
	name = "AppMain"
	_init_subsystems()
	_load_persistent_state()
	_connect_signals()

	if auto_cli_enabled:
		_parse_cli_args()

	track_renderer.set_fast_mode(ci_fast_mode)
	kart_renderer.set_fast_mode(ci_fast_mode)

	if not _capture_dir.is_empty():
		enter_title()
		call_deferred("_launch_visual_capture", _capture_dir)
	elif _smoke_test_active:
		_begin_smoke_test()
	else:
		enter_title()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if lan_multiplayer != null:
			lan_multiplayer.leave(false)
			lan_multiplayer.stop_discovery()
		_shutdown_audio()


func _exit_tree() -> void:
	if t12_input != null:
		t12_input.unbind_godot_hotplug()
	if lan_multiplayer != null:
		lan_multiplayer.leave(false)
		lan_multiplayer.stop_discovery()
	_shutdown_audio()


func _shutdown_audio() -> void:
	if voice_coach != null:
		voice_coach.shutdown()
	if sound_synth != null:
		if sound_synth.has_method("shutdown"):
			sound_synth.call("shutdown")
		else:
			sound_synth.stop_motor()


func _input(event: InputEvent) -> void:
	if t12_input != null:
		t12_input.handle_input_event(event)


func _unhandled_input(event: InputEvent) -> void:
	if _smoke_test_active or _visual_driver != null:
		return
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE or kev.keycode == KEY_P:
				if is_playing_state():
					pause_game()
					get_viewport().set_input_as_handled()
				elif state == AppState.PAUSED:
					resume_game()
					get_viewport().set_input_as_handled()
				elif kev.keycode == KEY_ESCAPE:
					_handle_menu_escape()
					get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if not _subsystems_initialized:
		return

	if _visual_driver != null:
		# Visual showcase driver orchestrates deterministic simulation steps directly
		return

	_sync_state_from_menu()

	var dt: float = SimConstants.FIXED_DT
	match state:
		AppState.TITLE, AppState.LESSON_PICKER, AppState.RACE_SETUP, AppState.PARENT_CORNER:
			_step_attract_mode(dt)
		AppState.LAN_LOBBY:
			_step_attract_mode(dt)
			lan_multiplayer.poll(dt)
			_lan_ui_refresh_accum += dt
			if _lan_ui_refresh_accum >= 0.15:
				_lan_ui_refresh_accum = 0.0
				menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())
		AppState.CALIBRATION:
			if _calibration_return_state != AppState.PAUSED:
				_step_attract_mode(dt)
			_step_calibration(dt)
		AppState.PLAYING_LESSON:
			_step_playing_lesson(dt)
		AppState.PLAYING_RACE:
			_step_playing_race(dt)
		AppState.PLAYING_LAN:
			_step_playing_lan(dt)
		AppState.PAUSED:
			if _resume_play_state == AppState.PLAYING_LAN:
				_step_paused_lan_keepalive(dt, true)
		AppState.RESULTS:
			if _resume_play_state == AppState.PLAYING_LAN:
				lan_multiplayer.poll(dt)
				if lan_multiplayer.role == LanMultiplayer.Role.HOST:
					if lan_multiplayer.has_method("host_broadcast_results_keepalive"):
						lan_multiplayer.call("host_broadcast_results_keepalive", world, dt)
					else:
						_lan_results_keepalive_accum += dt
						if _lan_results_keepalive_accum >= 0.2:
							_lan_results_keepalive_accum = 0.0
							lan_multiplayer.broadcast_snapshot(world)

	if _smoke_test_active:
		_tick_smoke_test()


func _process(delta: float) -> void:
	if not _subsystems_initialized:
		return

	_elapsed_s += maxf(delta, 0.0)
	var inst_ms: float = clampf(delta * 1000.0, 0.1, 250.0)
	_frame_ms_smoothed = lerpf(_frame_ms_smoothed, inst_ms, 0.12)
	var eng_fps: float = float(Engine.get_frames_per_second())
	if eng_fps > 0.0:
		_fps_smoothed = lerpf(_fps_smoothed, eng_fps, 0.12)
	else:
		_fps_smoothed = 1000.0 / maxf(_frame_ms_smoothed, 0.1)

	if _visual_driver != null:
		return

	_sync_state_from_menu()
	sync_visuals_and_audio(delta)


# ==============================================================================
# INITIALISATION & SIGNAL WIRING
# ==============================================================================

func _init_subsystems() -> void:
	if _subsystems_initialized:
		return

	world = RaceWorld.new()
	t12_input = T12Input.new()
	calibration_wizard = CalibrationWizard.new()
	lesson_manager = LessonManager.new(progress_path)
	lan_multiplayer = LanMultiplayer.new()

	sound_synth = SoundSynth.new()
	sound_synth.name = "SoundSynth"
	add_child(sound_synth)

	voice_coach = VoiceCoach.new()
	voice_coach.name = "VoiceCoach"
	add_child(voice_coach)

	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)

	track_renderer = TrackRenderer.new()
	track_renderer.name = "TrackRenderer"
	add_child(track_renderer)

	kart_renderer = KartRenderer.new()
	kart_renderer.name = "KartRenderer"
	add_child(kart_renderer)

	hud_overlay = HudOverlay.new()
	hud_overlay.name = "HudOverlay"
	add_child(hud_overlay)

	menu_ui = MenuUI.new()
	menu_ui.name = "MenuUI"
	add_child(menu_ui)

	t12_input.bind_godot_hotplug()
	t12_input.auto_assign_slots(1, is_touch_mode_active())
	last_frames = t12_input.poll_all()
	_subsystems_initialized = true


func _load_persistent_state() -> void:
	t12_input.load_profiles(profiles_path)
	lesson_manager.load_progress(progress_path)
	load_settings(settings_path)
	apply_parent_settings(parent_settings, false)
	menu_ui.apply_progress_summary(lesson_manager.get_progress_summary())


func _connect_signals() -> void:
	# MenuUI: wire EVERY signal with zero dead buttons or unhandled signals
	menu_ui.start_lesson.connect(_on_start_lesson)
	menu_ui.start_race.connect(_on_start_race)
	menu_ui.open_calibration.connect(_on_open_calibration)
	menu_ui.save_calibration.connect(_on_save_calibration)
	menu_ui.close_calibration.connect(_on_close_calibration)
	menu_ui.calibration_action.connect(_on_calibration_action)
	menu_ui.lan_host_requested.connect(_on_lan_host_requested)
	menu_ui.lan_join_requested.connect(_on_lan_join_requested)
	menu_ui.lan_lobby_config_changed.connect(_on_lan_lobby_config_changed)
	menu_ui.lan_start_match.connect(_on_lan_start_match)
	menu_ui.lan_leave.connect(_on_lan_leave)
	menu_ui.resume_requested.connect(_on_resume_requested)
	menu_ui.restart_requested.connect(_on_restart_requested)
	menu_ui.return_to_title.connect(_on_return_to_title)
	menu_ui.parent_settings_changed.connect(_on_parent_settings_changed)
	menu_ui.camera_cycle_requested.connect(_on_camera_cycle_requested)
	menu_ui.reset_progress_requested.connect(_on_reset_progress_requested)
	menu_ui.ui_button_clicked.connect(_on_ui_button_clicked)

	# HudOverlay: wire all touch / top-bar tap signals
	hud_overlay.touch_powerup_pressed.connect(_on_hud_touch_powerup_pressed)
	hud_overlay.touch_governor_pressed.connect(_on_hud_touch_governor_pressed)
	hud_overlay.touch_camera_pressed.connect(_on_hud_touch_camera_pressed)
	hud_overlay.touch_pause_pressed.connect(_on_hud_touch_pause_pressed)

	# T12Input hotplug signals
	t12_input.joypad_connected.connect(_on_joypad_connected)
	t12_input.joypad_disconnected.connect(_on_joypad_disconnected)
	t12_input.slots_changed.connect(_refresh_title_controller_status)

	# LanMultiplayer signals
	lan_multiplayer.room_discovered.connect(_on_lan_room_discovered)
	lan_multiplayer.rooms_updated.connect(_on_lan_rooms_updated)
	lan_multiplayer.lobby_updated.connect(_on_lan_lobby_updated)
	lan_multiplayer.peer_joined.connect(_on_lan_peer_joined)
	lan_multiplayer.peer_left.connect(_on_lan_peer_left)
	lan_multiplayer.match_started.connect(_on_lan_match_started)
	lan_multiplayer.disconnected.connect(_on_lan_disconnected)


func _parse_cli_args() -> void:
	var all_args: PackedStringArray = PackedStringArray()
	for a: String in OS.get_cmdline_args():
		all_args.append(a)
	for u: String in OS.get_cmdline_user_args():
		all_args.append(u)

	var i: int = 0
	while i < all_args.size():
		var arg: String = all_args[i]
		if arg == "--ci-fast":
			ci_fast_mode = true
		elif arg == "--smoke-test":
			_smoke_test_active = true
		elif arg.begins_with("--capture-dir="):
			_capture_dir = arg.substr("--capture-dir=".length()).strip_edges()
		elif arg == "--capture-dir" and i + 1 < all_args.size():
			_capture_dir = all_args[i + 1].strip_edges()
			i += 1
		i += 1


# ==============================================================================
# PUBLIC STATE & NAVIGATION API
# ==============================================================================

func is_playing_state() -> bool:
	return (
		state == AppState.PLAYING_LESSON
		or state == AppState.PLAYING_RACE
		or state == AppState.PLAYING_LAN
	)


func get_speed_cap_ceiling() -> int:
	return clampi(int(parent_settings.get("speed_cap_ceiling", SimConstants.GovernorLevel.TURBO)), 0, 3)


func set_governor_clamped(index: int) -> int:
	var ceiling: int = get_speed_cap_ceiling()
	var clamped: int = clampi(index, 0, ceiling)
	if world != null:
		world.set_governor(clamped)
	return clamped


func cycle_governor_clamped() -> int:
	var ceiling: int = get_speed_cap_ceiling()
	var next_idx: int = (world.governor_index + 1) % (ceiling + 1)
	return set_governor_clamped(next_idx)


func is_touch_mode_active() -> bool:
	var mode: String = String(parent_settings.get("touch_gimbals_mode", "auto")).to_lower()
	if mode == "on" or mode == "always_on":
		return true
	if mode == "off" or mode == "always_off":
		return false
	return OS.has_feature("android") or DisplayServer.is_touchscreen_available()


func compute_turn_arc_opacity() -> float:
	var ov: String = String(parent_settings.get("turn_arcs_override", "auto")).to_lower()
	if ov == "on" or ov == "always_on":
		return 1.0
	if ov == "off" or ov == "always_off":
		return 0.0

	# Auto mode
	if (state == AppState.PLAYING_LESSON or (state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LESSON)) and _active_lesson_hud != null:
		return clampf(_active_lesson_hud.turn_arc_opacity, 0.0, 1.0)

	if is_playing_state() or state == AppState.PAUSED:
		if world != null:
			if world.governor_index == SimConstants.GovernorLevel.TURTLE:
				return 0.65
			if world.governor_index == SimConstants.GovernorLevel.CRUISER:
				return 0.35
	return 0.0


func get_controller_status_text() -> String:
	var devs: Array[Dictionary] = t12_input.get_connected_device_list()
	if not devs.is_empty():
		for d: Dictionary in devs:
			if bool(d.get("is_rc_tx", false)):
				return "Controller: [T12 RC] %s" % String(d.get("name", "T12 HID"))
		var first: Dictionary = devs[0]
		return "Controller: %s" % String(first.get("name", "Gamepad"))
	if is_touch_mode_active():
		return "Controller: Multi-Touch RC Gimbals Ready"
	return "Controller: Keyboard / Touch Ready (Plug in T12 USB-C anytime)"


func enter_title() -> void:
	if lan_multiplayer.role != LanMultiplayer.Role.IDLE:
		lan_multiplayer.leave(true)
	lan_multiplayer.stop_discovery()

	_active_lesson_hud = null
	hud_overlay.reset_touch_state()
	hud_overlay.visible = false
	sound_synth.stop_motor()
	if voice_coach != null:
		voice_coach.stop()

	_setup_attract_mode()
	state = AppState.TITLE
	menu_ui.show_screen("title", {
		"controller_status": get_controller_status_text(),
		"progress": lesson_manager.get_progress_summary(),
		"parent_settings": parent_settings,
	})


func open_lesson_picker() -> void:
	if lan_multiplayer.role != LanMultiplayer.Role.IDLE:
		lan_multiplayer.leave(true)
	lan_multiplayer.stop_discovery()
	if not _attract_active:
		_setup_attract_mode()
	hud_overlay.visible = false
	sound_synth.stop_motor()
	state = AppState.LESSON_PICKER
	menu_ui.show_screen("lesson_picker", {
		"progress": lesson_manager.get_progress_summary(),
		"parent_settings": parent_settings,
	})


func open_race_setup(party_mode: bool = false) -> void:
	if lan_multiplayer.role != LanMultiplayer.Role.IDLE:
		lan_multiplayer.leave(true)
	lan_multiplayer.stop_discovery()
	if not _attract_active:
		_setup_attract_mode()
	hud_overlay.visible = false
	sound_synth.stop_motor()
	state = AppState.RACE_SETUP
	menu_ui.show_screen("race_setup", {
		"party_mode": party_mode,
		"parent_settings": parent_settings,
		"connected_hid_count": t12_input.get_connected_device_list().size(),
		"touch_active": is_touch_mode_active(),
	})


func open_parent_corner() -> void:
	if lan_multiplayer.role != LanMultiplayer.Role.IDLE:
		lan_multiplayer.leave(true)
	lan_multiplayer.stop_discovery()
	if not _attract_active:
		_setup_attract_mode()
	hud_overlay.visible = false
	sound_synth.stop_motor()
	state = AppState.PARENT_CORNER
	menu_ui.show_screen("parent_corner", {
		"parent_settings": parent_settings,
	})


func open_lan_lobby() -> void:
	if not _attract_active:
		_setup_attract_mode()
	hud_overlay.visible = false
	sound_synth.stop_motor()
	state = AppState.LAN_LOBBY
	_enter_lan_lobby_network()
	var ctx: Dictionary = lan_multiplayer.get_lobby_state()
	ctx["parent_settings"] = parent_settings
	menu_ui.show_screen("lan_lobby", ctx)


func open_calibration_screen() -> void:
	_on_open_calibration()
	menu_ui.show_screen("calibration", _build_calibration_context())


func start_lesson_session(lesson_id: int) -> void:
	if lan_multiplayer.role != LanMultiplayer.Role.IDLE:
		lan_multiplayer.leave(true)
	lan_multiplayer.stop_discovery()

	_attract_active = false
	_active_lesson_id = clampi(lesson_id, 1, LessonManager.LESSON_COUNT)
	_active_lesson_hud = lesson_manager.start_lesson(_active_lesson_id, world)
	if not world.karts.is_empty() and world.karts[0].control_type == SimConstants.ControlType.HUMAN:
		world.karts[0].display_name = STK_PLAYER_NAMES[0]
	set_governor_clamped(world.governor_index)

	t12_input.auto_assign_slots(1, is_touch_mode_active())
	last_frames = t12_input.poll_all()

	_ensure_track_built(world.track, true)
	camera_rig.set_track(world.track)
	camera_rig.set_mode(_active_lesson_hud.recommended_camera_mode, true)
	camera_rig.snap_to_target(world.karts, 0)
	world.set_camera_forward_2d(camera_rig.get_camera_forward_2d())

	hud_overlay.reset_touch_state()
	hud_overlay.visible = true
	menu_ui.hide_all()

	state = AppState.PLAYING_LESSON
	_resume_play_state = AppState.PLAYING_LESSON
	_last_voice_wrong_way = false
	_last_voice_final_lap = false
	_last_voice_callout_cue_id = ""
	if voice_coach != null:
		voice_coach.stop()
		voice_coach.clear_cooldowns()
		voice_coach.speak_cue("lesson%d_start" % _active_lesson_id)
	sync_visuals_and_audio(0.0)


func start_race_session(config: Dictionary, start_countdown: bool = true) -> void:
	if lan_multiplayer.role != LanMultiplayer.Role.IDLE:
		lan_multiplayer.leave(true)
	lan_multiplayer.stop_discovery()

	_attract_active = false
	_active_lesson_hud = null

	var track_id: String = String(config.get("track_id", "backyard_oval"))
	if not (track_id in TrackData.get_track_ids()):
		track_id = "backyard_oval"
	var laps: int = clampi(int(config.get("laps", SimConstants.DEFAULT_LAPS)), 1, 10)
	var human_count: int = clampi(int(config.get("human_count", 1)), 1, SimConstants.MAX_KARTS)
	var ai_count: int = clampi(int(config.get("ai_count", 2)), 0, SimConstants.MAX_KARTS - human_count)
	var gov_idx: int = clampi(int(config.get("governor_idx", SimConstants.GovernorLevel.CRUISER)), 0, get_speed_cap_ceiling())
	var powerups_on: bool = bool(config.get("powerups_enabled", true))
	var family_catchup: bool = bool(config.get("family_catchup", parent_settings["family_catchup_default"]))
	var kid_boost_id: int = int(config.get("kid_boost_kart_id", -1))
	if kid_boost_id >= human_count:
		kid_boost_id = -1

	_last_race_config = {
		"track_id": track_id,
		"laps": laps,
		"governor_idx": gov_idx,
		"human_count": human_count,
		"ai_count": ai_count,
		"powerups_enabled": powerups_on,
		"family_catchup": family_catchup,
		"kid_boost_kart_id": kid_boost_id,
	}

	world.setup_quick_race(track_id, human_count, ai_count, laps, start_countdown)
	_assign_stk_default_names()
	set_governor_clamped(gov_idx)
	world.powerups.enabled = powerups_on
	world.powerups.set_allowed_powerups([])
	world.set_family_catchup(family_catchup)
	world.set_kid_boost_kart(kid_boost_id)

	t12_input.auto_assign_slots(human_count, is_touch_mode_active())
	last_frames = t12_input.poll_all()

	_ensure_track_built(world.track, true)
	camera_rig.set_track(world.track)
	camera_rig.set_mode(CameraRig.MODE_FIXED_OVERHEAD, true)
	camera_rig.snap_to_target(world.karts, 0)
	world.set_camera_forward_2d(camera_rig.get_camera_forward_2d())

	hud_overlay.reset_touch_state()
	hud_overlay.visible = true
	menu_ui.hide_all()

	state = AppState.PLAYING_RACE
	_resume_play_state = AppState.PLAYING_RACE
	_last_voice_wrong_way = false
	_last_voice_final_lap = false
	_last_voice_callout_cue_id = ""
	if voice_coach != null:
		voice_coach.stop()
		voice_coach.clear_cooldowns()
	sync_visuals_and_audio(0.0)


func pause_game() -> void:
	if not is_playing_state():
		return
	_resume_play_state = state
	state = AppState.PAUSED
	hud_overlay.reset_touch_state()
	sound_synth.stop_motor()
	if voice_coach != null:
		voice_coach.stop()
	if _resume_play_state == AppState.PLAYING_LAN and lan_multiplayer.role == LanMultiplayer.Role.CLIENT:
		var neutral := T12Input.ControlFrame.new()
		lan_multiplayer.send_control_frame(neutral, LanMultiplayer.INPUT_SEND_INTERVAL_SEC)
	menu_ui.show_screen("pause", _build_pause_context())


func resume_game() -> void:
	if state != AppState.PAUSED:
		return
	if _resume_play_state == AppState.PLAYING_LAN and lan_multiplayer.role == LanMultiplayer.Role.CLIENT:
		world.drain_events()
	menu_ui.hide_all()
	hud_overlay.reset_touch_state()
	hud_overlay.visible = true
	state = _resume_play_state


func restart_current_session() -> void:
	if _resume_play_state == AppState.PLAYING_LESSON:
		start_lesson_session(_active_lesson_id)
	elif _resume_play_state == AppState.PLAYING_LAN:
		if lan_multiplayer.role == LanMultiplayer.Role.HOST:
			lan_multiplayer.host_start_match(world, true)
		elif state == AppState.PAUSED:
			resume_game()
	else:
		start_race_session(_last_race_config, true)


func cycle_camera() -> int:
	var in_lesson: bool = (
		state == AppState.PLAYING_LESSON
		or (state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LESSON)
	)
	var chase_allowed: bool = true
	if in_lesson and _active_lesson_hud != null:
		chase_allowed = _active_lesson_hud.chase_cam_allowed

	var new_mode: int = camera_rig.cycle_mode(chase_allowed)
	if in_lesson:
		lesson_manager.notify_camera_mode(new_mode)
	var primary_idx: int = _get_primary_kart_idx()
	camera_rig.sync_mode_forward(world.karts, primary_idx)
	world.set_camera_forward_2d(camera_rig.get_camera_forward_2d())
	_sync_fpv_kart_visibility(primary_idx)

	if state == AppState.PAUSED:
		menu_ui.show_screen("pause", _build_pause_context())
	return new_mode


func set_camera_mode(mode: int, immediate: bool = false) -> void:
	var in_lesson: bool = (
		state == AppState.PLAYING_LESSON
		or (state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LESSON)
	)
	camera_rig.set_mode(mode, immediate)
	if in_lesson:
		lesson_manager.notify_camera_mode(camera_rig.get_mode())
	var primary_idx: int = _get_primary_kart_idx()
	if immediate:
		camera_rig.snap_to_target(world.karts, primary_idx)
	else:
		camera_rig.sync_mode_forward(world.karts, primary_idx)
	world.set_camera_forward_2d(camera_rig.get_camera_forward_2d())
	_sync_fpv_kart_visibility(primary_idx)


# ==============================================================================
# PARENT CORNER PERSISTENT SETTINGS (user://settings.json)
# ==============================================================================

func normalize_parent_settings(raw: Dictionary) -> Dictionary:
	var out: Dictionary = parent_settings.duplicate(true)
	if raw.has("speed_cap_ceiling"):
		out["speed_cap_ceiling"] = clampi(int(raw["speed_cap_ceiling"]), 0, 3)
	if raw.has("unlock_all"):
		out["unlock_all"] = bool(raw["unlock_all"])

	if raw.has("turn_arcs_override"):
		var ov: String = String(raw["turn_arcs_override"]).to_lower().strip_edges()
		if ov == "always_on" or ov == "on":
			out["turn_arcs_override"] = "on"
		elif ov == "always_off" or ov == "off":
			out["turn_arcs_override"] = "off"
		else:
			out["turn_arcs_override"] = "auto"

	if raw.has("family_catchup_default"):
		out["family_catchup_default"] = bool(raw["family_catchup_default"])
	elif raw.has("family_catchup"):
		out["family_catchup_default"] = bool(raw["family_catchup"])

	var touch_key: String = ""
	if raw.has("touch_gimbals_mode"):
		touch_key = String(raw["touch_gimbals_mode"]).to_lower().strip_edges()
	elif raw.has("touch_gimbals"):
		touch_key = String(raw["touch_gimbals"]).to_lower().strip_edges()
	if touch_key != "":
		if touch_key == "on" or touch_key == "always_on":
			out["touch_gimbals_mode"] = "on"
		elif touch_key == "off" or touch_key == "always_off":
			out["touch_gimbals_mode"] = "off"
		else:
			out["touch_gimbals_mode"] = "auto"

	if raw.has("audio_volume"):
		out["audio_volume"] = clampf(float(raw["audio_volume"]), 0.0, 1.0)
	elif raw.has("master_volume"):
		out["audio_volume"] = clampf(float(raw["master_volume"]), 0.0, 1.0)

	if raw.has("audio_muted"):
		out["audio_muted"] = bool(raw["audio_muted"])
	elif raw.has("muted"):
		out["audio_muted"] = bool(raw["muted"])

	if raw.has("voice_coach_enabled"):
		out["voice_coach_enabled"] = bool(raw["voice_coach_enabled"])

	return out


func apply_parent_settings(new_settings: Dictionary, save_to_disk: bool = true) -> void:
	parent_settings = normalize_parent_settings(new_settings)

	var cap: int = get_speed_cap_ceiling()
	if world != null and world.governor_index > cap:
		world.set_governor(cap)
	if int(_last_race_config.get("governor_idx", 1)) > cap:
		_last_race_config["governor_idx"] = cap

	if lesson_manager != null:
		lesson_manager.set_parent_unlock_all(bool(parent_settings["unlock_all"]))

	if sound_synth != null:
		sound_synth.set_master_volume(float(parent_settings["audio_volume"]))
		sound_synth.set_muted(bool(parent_settings["audio_muted"]))

	if voice_coach != null:
		voice_coach.set_enabled(bool(parent_settings.get("voice_coach_enabled", true)))
		voice_coach.set_master_volume(float(parent_settings["audio_volume"]))
		voice_coach.set_muted(bool(parent_settings["audio_muted"]))

	if hud_overlay != null:
		hud_overlay.set_touch_visible(is_touch_mode_active())

	if menu_ui != null:
		var ui_settings: Dictionary = parent_settings.duplicate(true)
		if voice_coach != null:
			ui_settings["voice_backend_label"] = voice_coach.get_backend_label()
		menu_ui.apply_parent_settings(ui_settings)
		if lesson_manager != null:
			menu_ui.apply_progress_summary(lesson_manager.get_progress_summary())

	if save_to_disk:
		save_settings(settings_path)


func save_settings(path: String = "") -> Error:
	var target: String = path if path != "" else settings_path
	var payload: Dictionary = parent_settings.duplicate(true)
	payload["version"] = SETTINGS_VERSION
	var file: FileAccess = FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	return OK


func load_settings(path: String = "") -> Error:
	var target: String = path if path != "" else settings_path
	if not FileAccess.file_exists(target):
		return ERR_FILE_NOT_FOUND
	var file: FileAccess = FileAccess.open(target, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()
	var text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return ERR_PARSE_ERROR
	parent_settings = normalize_parent_settings(parsed as Dictionary)
	return OK


# ==============================================================================
# FIXED 60 HZ SIMULATION & SUBSYSTEM STEPPING
# ==============================================================================

func _assign_stk_default_names() -> void:
	if world == null:
		return
	var used: Dictionary = {}
	var human_idx: int = 0
	for k: KartPhysics.KartState in world.karts:
		if k.control_type == SimConstants.ControlType.HUMAN:
			var h_name: String = STK_PLAYER_NAMES[posmod(human_idx, STK_PLAYER_NAMES.size())]
			k.display_name = h_name
			used[h_name] = true
			human_idx += 1
	var ai_idx: int = 0
	for k: KartPhysics.KartState in world.karts:
		if k.control_type == SimConstants.ControlType.AI:
			var picked: String = ""
			for cand: String in STK_AI_NAMES:
				if not used.has(cand):
					picked = cand
					break
			if picked.is_empty():
				picked = STK_AI_NAMES[posmod(ai_idx, STK_AI_NAMES.size())]
			k.display_name = picked
			used[picked] = true
			ai_idx += 1


func _setup_attract_mode() -> void:
	_attract_active = true
	var cfgs: Array[Dictionary] = [
		{"name": "Tux", "control_type": SimConstants.ControlType.AI, "palette_index": 0},
		{"name": "Penny", "control_type": SimConstants.ControlType.AI, "palette_index": 1},
		{"name": "Wilber", "control_type": SimConstants.ControlType.AI, "palette_index": 2},
		{"name": "Puffy", "control_type": SimConstants.ControlType.AI, "palette_index": 3},
	]
	world.setup_race("backyard_oval", cfgs, SimConstants.RaceState.RACING, 99)
	set_governor_clamped(mini(SimConstants.GovernorLevel.CRUISER, get_speed_cap_ceiling()))
	world.powerups.enabled = true
	world.powerups.set_allowed_powerups([])

	_ensure_track_built(world.track, false)
	camera_rig.set_track(world.track)
	camera_rig.set_mode(CameraRig.MODE_FIXED_OVERHEAD, true)
	camera_rig.snap_to_target(world.karts, 0)
	world.set_camera_forward_2d(camera_rig.get_camera_forward_2d())
	kart_renderer.set_first_person_kart(-1)

	# Pre-advance 45 ticks so karts start smoothly separated on the oval
	for _i: int in range(45):
		world.step({}, SimConstants.FIXED_DT)
	world.drain_events()
	sync_visuals_and_audio(0.0)


func _step_attract_mode(dt: float) -> void:
	if not _attract_active:
		return
	world.step({}, dt)
	world.drain_events()
	if world.race_state == SimConstants.RaceState.FINISHED:
		_setup_attract_mode()


func _step_calibration(dt: float) -> void:
	if _calibration_return_state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LAN:
		_step_paused_lan_keepalive(dt, false)

	var devices: Array[Dictionary] = t12_input.refresh_devices()
	if _selected_cal_device_id >= 0:
		var still_connected: bool = false
		for d: Dictionary in devices:
			if int(d.get("id", -1)) == _selected_cal_device_id:
				still_connected = true
				break
		if not still_connected:
			_selected_cal_device_id = _pick_default_calibration_device(devices)
			_restart_wizard_for_device(_selected_cal_device_id, devices)
	elif not devices.is_empty():
		_selected_cal_device_id = _pick_default_calibration_device(devices)
		_restart_wizard_for_device(_selected_cal_device_id, devices)

	if _selected_cal_device_id >= 0:
		var raw: PackedFloat32Array = t12_input.get_raw_axes(_selected_cal_device_id, T12Input.DEFAULT_AXIS_COUNT)
		calibration_wizard.update(raw, dt)
	menu_ui.update_calibration(calibration_wizard, devices, _selected_cal_device_id)


func _pipe_touch_into_input() -> void:
	var touch_on: bool = is_touch_mode_active()
	if touch_on:
		var ts: Dictionary = hud_overlay.get_touch_state()
		t12_input.set_touch_state(
			bool(ts.get("throttle_active", false)),
			float(ts.get("throttle", 0.0)),
			bool(ts.get("steer_active", false)),
			float(ts.get("steer", 0.0))
		)
	else:
		t12_input.set_touch_state(false, 0.0, false, 0.0)
		t12_input.set_touch_powerup(false)


func _apply_frame_shortcuts(frames: Array[T12Input.ControlFrame], allow_governor_change: bool = true) -> void:
	var cam_done: bool = false
	var gov_done: bool = false
	for frame: T12Input.ControlFrame in frames:
		if not cam_done and frame.camera_pressed:
			cycle_camera()
			sound_synth.play_sfx("ui_click")
			cam_done = true
		if allow_governor_change and not gov_done:
			if frame.governor_direct >= 0:
				set_governor_clamped(frame.governor_direct)
				sound_synth.play_sfx("ui_click")
				gov_done = true
			elif frame.governor_cycle:
				cycle_governor_clamped()
				sound_synth.play_sfx("ui_click")
				gov_done = true
			elif frame.governor_step != 0:
				set_governor_clamped(world.governor_index + frame.governor_step)
				sound_synth.play_sfx("ui_click")
				gov_done = true


func _consume_all_audio_events(include_lessons: bool) -> void:
	var world_evs: Array[Dictionary] = world.drain_events()
	if not world_evs.is_empty():
		last_audio_events_consumed += sound_synth.consume_sim_events(world_evs)
		_trigger_voice_from_events(world_evs)
	if include_lessons and lesson_manager != null:
		var lesson_evs: Array[Dictionary] = lesson_manager.drain_events()
		if not lesson_evs.is_empty():
			last_audio_events_consumed += sound_synth.consume_sim_events(lesson_evs)
			_trigger_voice_from_events(lesson_evs)


func _trigger_voice_from_events(evs: Array[Dictionary]) -> void:
	if voice_coach == null or _smoke_test_active or _visual_driver != null:
		return
	for ev: Dictionary in evs:
		var kind: String = String(ev.get("kind", ""))
		if kind == "countdown_beep":
			var extra: Variant = ev.get("extra", {})
			var digit: int = int((extra as Dictionary).get("countdown_num", 0)) if extra is Dictionary else 0
			if digit >= 1 and digit <= 3:
				voice_coach.speak_cue("countdown_%d" % digit, "", "", "", true)
		elif kind == "countdown_go":
			voice_coach.speak_cue("countdown_go", "", "", "", true)
		elif String(ev.get("vfx", "")) == "big_wheels_unlock":
			var extra_bw: Variant = ev.get("extra", {})
			var bw_tier: int = int((extra_bw as Dictionary).get("tier", 1)) if extra_bw is Dictionary else 1
			voice_coach.speak_cue("mega_wheels" if bw_tier >= 2 else "big_wheels", "", "", "", true)
		elif kind == "lesson_complete":
			voice_coach.speak_cue("lesson_complete", "", "", "", true)


func _update_voice_coach_gameplay() -> void:
	if voice_coach == null or _smoke_test_active or _visual_driver != null or world == null:
		return
	var pk: KartPhysics.KartState = world.get_kart(_get_primary_kart_idx())
	if pk == null:
		return

	if pk.is_wrong_way and world.race_state != SimConstants.RaceState.COUNTDOWN and world.race_state != SimConstants.RaceState.FINISHED:
		if not _last_voice_wrong_way:
			voice_coach.speak_cue("wrong_way")
		_last_voice_wrong_way = true
		return
	_last_voice_wrong_way = false

	if state == AppState.PLAYING_LESSON and _active_lesson_hud != null and not _active_lesson_hud.completed:
		var cid: String = _active_lesson_hud.callout_cue_id
		if cid != _last_voice_callout_cue_id:
			_last_voice_callout_cue_id = cid
			if not cid.is_empty():
				voice_coach.speak_cue(cid, "", _active_lesson_hud.callout_sub, _active_lesson_hud.callout_color)
	elif (state == AppState.PLAYING_RACE or state == AppState.PLAYING_LAN) and world.race_state == SimConstants.RaceState.RACING:
		_last_voice_callout_cue_id = ""
		if world.target_laps >= 2 and pk.lap == world.target_laps and not _last_voice_final_lap:
			_last_voice_final_lap = true
			voice_coach.speak_cue("final_lap")


func _step_playing_lesson(dt: float) -> void:
	_pipe_touch_into_input()
	last_frames = t12_input.poll_all()
	_apply_frame_shortcuts(last_frames, true)

	var p0: T12Input.ControlFrame = last_frames[0] if not last_frames.is_empty() else T12Input.ControlFrame.new()
	world.step({0: p0}, dt)
	_active_lesson_hud = lesson_manager.update(world, dt)
	_consume_all_audio_events(true)
	_update_voice_coach_gameplay()

	if _active_lesson_hud != null and _active_lesson_hud.completed:
		lesson_manager.save_progress(progress_path)
		menu_ui.apply_progress_summary(lesson_manager.get_progress_summary())
		sound_synth.stop_motor()
		hud_overlay.reset_touch_state()
		hud_overlay.visible = false
		state = AppState.RESULTS
		menu_ui.show_screen("results", lesson_manager.get_results_context())


func _step_playing_race(dt: float) -> void:
	_pipe_touch_into_input()
	last_frames = t12_input.poll_all()
	_apply_frame_shortcuts(last_frames, true)

	var inputs_by_id: Dictionary = {}
	var human_slot: int = 0
	for k: KartPhysics.KartState in world.karts:
		if k.control_type == SimConstants.ControlType.HUMAN:
			if human_slot < last_frames.size():
				inputs_by_id[k.kart_id] = last_frames[human_slot]
			human_slot += 1

	world.step(inputs_by_id, dt)
	_consume_all_audio_events(false)
	_update_voice_coach_gameplay()

	if world.race_state == SimConstants.RaceState.FINISHED:
		if voice_coach != null:
			voice_coach.speak_cue("race_finish", "", "", "", true)
		sound_synth.stop_motor()
		hud_overlay.reset_touch_state()
		hud_overlay.visible = false
		state = AppState.RESULTS
		menu_ui.show_screen("results", _build_race_results_context())


func _step_playing_lan(dt: float) -> void:
	_pipe_touch_into_input()
	last_frames = t12_input.poll_all()
	var is_host: bool = (lan_multiplayer.role == LanMultiplayer.Role.HOST)
	_apply_frame_shortcuts(last_frames, is_host)

	var p0: T12Input.ControlFrame = last_frames[0] if not last_frames.is_empty() else T12Input.ControlFrame.new()
	if is_host:
		lan_multiplayer.poll(dt)
		lan_multiplayer.host_step_world(world, p0, dt)
		set_governor_clamped(world.governor_index)
		_consume_all_audio_events(false)
	elif lan_multiplayer.role == LanMultiplayer.Role.CLIENT:
		lan_multiplayer.send_control_frame(p0, dt)
		lan_multiplayer.poll(dt, world)
		if world.track != null and world.track.track_id != _built_track_id:
			_ensure_track_built(world.track, true)
			camera_rig.set_track(world.track)
			camera_rig.snap_to_target(world.karts, maxi(lan_multiplayer.local_kart_id, 0))
		_consume_all_audio_events(false)
	else:
		# Fallback if disconnected mid-race
		open_lan_lobby()
		return

	if world.race_state == SimConstants.RaceState.FINISHED:
		if is_host:
			lan_multiplayer.broadcast_snapshot(world)
			_lan_results_keepalive_accum = 0.0
		sound_synth.stop_motor()
		hud_overlay.reset_touch_state()
		hud_overlay.visible = false
		state = AppState.RESULTS
		menu_ui.show_screen("results", _build_race_results_context())


func _step_paused_lan_keepalive(dt: float, allow_results_transition: bool) -> void:
	if lan_multiplayer.role == LanMultiplayer.Role.CLIENT:
		var neutral := T12Input.ControlFrame.new()
		lan_multiplayer.send_control_frame(neutral, dt)
		lan_multiplayer.poll(dt, world)
		world.drain_events()
		if allow_results_transition and world.race_state == SimConstants.RaceState.FINISHED:
			sound_synth.stop_motor()
			hud_overlay.reset_touch_state()
			hud_overlay.visible = false
			state = AppState.RESULTS
			menu_ui.show_screen("results", _build_race_results_context())
	elif lan_multiplayer.role == LanMultiplayer.Role.HOST:
		lan_multiplayer.poll(dt)


# ==============================================================================
# RENDERING, HUD & AUDIO SYNCHRONISATION
# ==============================================================================

func _get_primary_kart_idx() -> int:
	var in_lan_view: bool = (
		state == AppState.PLAYING_LAN
		or (state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LAN)
		or (state == AppState.CALIBRATION and _calibration_return_state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LAN)
	)
	if in_lan_view and lan_multiplayer.role == LanMultiplayer.Role.CLIENT and lan_multiplayer.local_kart_id >= 0:
		return lan_multiplayer.local_kart_id
	return 0


func _sync_fpv_kart_visibility(primary_idx: int = -1) -> void:
	if kart_renderer == null or camera_rig == null:
		return
	if camera_rig.get_mode() != CameraRig.MODE_FIRST_PERSON or world == null or world.karts.is_empty():
		kart_renderer.set_first_person_kart(-1)
		return
	var idx: int = primary_idx if primary_idx >= 0 else _get_primary_kart_idx()
	var pk: KartPhysics.KartState = world.get_kart(idx)
	if pk == null:
		pk = world.karts[clampi(idx, 0, world.karts.size() - 1)]
	kart_renderer.set_first_person_kart(pk.kart_id if pk != null else -1)


func sync_visuals_and_audio(delta: float) -> void:
	if world == null:
		return

	var primary_idx: int = _get_primary_kart_idx()

	camera_rig.update_camera(delta, world.karts, primary_idx)
	world.set_camera_forward_2d(camera_rig.get_camera_forward_2d())
	_sync_fpv_kart_visibility(primary_idx)

	var markers: Array = []
	var show_lesson_markers: bool = (
		state == AppState.PLAYING_LESSON
		or (state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LESSON)
	)
	if show_lesson_markers and _active_lesson_hud != null:
		markers = _active_lesson_hud.world_markers

	var arc_opacity: float = compute_turn_arc_opacity()
	track_renderer.sync_world(world, markers, _elapsed_s)
	kart_renderer.sync_karts(world, arc_opacity, _elapsed_s)

	if is_playing_state():
		hud_overlay.visible = true
		var lesson_hud_arg: Variant = _active_lesson_hud if state == AppState.PLAYING_LESSON else null
		var voice_state_arg: Dictionary = voice_coach.get_read_along_state() if voice_coach != null else {}
		hud_overlay.update_hud(
			world,
			last_frames,
			camera_rig.get_mode_name(),
			_fps_smoothed,
			_frame_ms_smoothed,
			lesson_hud_arg,
			is_touch_mode_active(),
			voice_state_arg
		)
		var base_vol: float = float(parent_settings.get("audio_volume", 0.75))
		var duck_mult: float = 0.62 if (voice_coach != null and voice_coach.is_speaking()) else 1.0
		sound_synth.set_master_volume(base_vol * duck_mult)
		var pk: KartPhysics.KartState = world.get_kart(primary_idx)
		if pk != null and world.race_state != SimConstants.RaceState.COUNTDOWN:
			var max_spd: float = SimConstants.governor_max_speed(world.governor_index)
			var thr: float = last_frames[0].throttle if not last_frames.is_empty() else 0.0
			var turbo_on: bool = (pk.turbo_timer > 0.0 or pk.boost_pad_timer > 0.0)
			sound_synth.update_motor(absf(pk.speed), max_spd, thr, turbo_on)
		else:
			sound_synth.stop_motor()
	elif state == AppState.PAUSED:
		hud_overlay.visible = true
		sound_synth.stop_motor()
	else:
		hud_overlay.visible = false
		sound_synth.stop_motor()


func _ensure_track_built(track: TrackData, force: bool = false) -> void:
	if track == null:
		return
	if force or _built_track_id != track.track_id:
		track_renderer.build_track(track, ci_fast_mode)
		kart_renderer.clear_karts()
		kart_renderer.set_fast_mode(ci_fast_mode)
		_built_track_id = track.track_id


# ==============================================================================
# MENU <-> APP STATE SYNCHRONISATION
# ==============================================================================

func _sync_state_from_menu() -> void:
	if menu_ui == null or not menu_ui.is_menu_open():
		return
	var scr: String = menu_ui.get_current_screen()
	var mapped: AppState = state
	match scr:
		"title":
			mapped = AppState.TITLE
		"lesson_picker":
			mapped = AppState.LESSON_PICKER
		"race_setup":
			mapped = AppState.RACE_SETUP
		"calibration":
			mapped = AppState.CALIBRATION
		"lan_lobby":
			mapped = AppState.LAN_LOBBY
		"pause":
			mapped = AppState.PAUSED
		"results":
			mapped = AppState.RESULTS
		"parent_corner":
			mapped = AppState.PARENT_CORNER

	if mapped == state:
		return

	var prev: AppState = state
	state = mapped

	if prev == AppState.LAN_LOBBY and mapped != AppState.PLAYING_LAN:
		lan_multiplayer.stop_discovery()

	if mapped == AppState.TITLE or mapped == AppState.LESSON_PICKER or mapped == AppState.RACE_SETUP or mapped == AppState.PARENT_CORNER:
		if lan_multiplayer.role != LanMultiplayer.Role.IDLE:
			lan_multiplayer.leave(true)
		lan_multiplayer.stop_discovery()

	if mapped == AppState.LAN_LOBBY:
		_enter_lan_lobby_network()
		menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())
	elif mapped == AppState.TITLE:
		if not _attract_active:
			_setup_attract_mode()
		_refresh_title_controller_status()
	elif mapped == AppState.RACE_SETUP:
		if not _attract_active:
			_setup_attract_mode()
		_refresh_race_setup_controller_note()
	elif mapped == AppState.LESSON_PICKER or mapped == AppState.PARENT_CORNER:
		if not _attract_active:
			_setup_attract_mode()


func _handle_menu_escape() -> void:
	match state:
		AppState.CALIBRATION:
			_on_close_calibration()
		AppState.LAN_LOBBY:
			_on_lan_leave()
			enter_title()
		AppState.LESSON_PICKER, AppState.RACE_SETUP, AppState.PARENT_CORNER, AppState.RESULTS:
			enter_title()
		_:
			pass


# ==============================================================================
# SIGNAL HANDLERS (MenuUI, HudOverlay, T12Input, LanMultiplayer)
# ==============================================================================

func _on_ui_button_clicked() -> void:
	sound_synth.play_sfx("ui_click")


func _on_start_lesson(lesson_id: int) -> void:
	start_lesson_session(lesson_id)


func _on_start_race(config: Dictionary) -> void:
	start_race_session(config, true)


func _on_open_calibration() -> void:
	if state == AppState.PAUSED:
		_calibration_return_state = AppState.PAUSED
	else:
		_calibration_return_state = AppState.TITLE
	state = AppState.CALIBRATION

	var devices: Array[Dictionary] = t12_input.refresh_devices()
	_selected_cal_device_id = _pick_default_calibration_device(devices)
	_restart_wizard_for_device(_selected_cal_device_id, devices)
	call_deferred("_push_calibration_ui")


func _push_calibration_ui() -> void:
	if state != AppState.CALIBRATION:
		return
	var devices: Array[Dictionary] = t12_input.get_connected_device_list()
	menu_ui.update_calibration(calibration_wizard, devices, _selected_cal_device_id)


func _on_calibration_action(action: String, payload: Dictionary) -> void:
	var devices: Array[Dictionary] = t12_input.refresh_devices()
	match action:
		"back":
			_on_close_calibration()
			return
		"restart":
			_restart_wizard_for_device(_selected_cal_device_id, devices)
		"next":
			if _selected_cal_device_id >= 0:
				if calibration_wizard.step == CalibrationWizard.Step.STIR_CIRCLES:
					calibration_wizard.confirm_step(true)
				elif calibration_wizard.step < CalibrationWizard.Step.TEST_DRIVE:
					_skip_calibration_to_test_drive()
		"skip":
			if _selected_cal_device_id >= 0 and calibration_wizard.step < CalibrationWizard.Step.TEST_DRIVE:
				_skip_calibration_to_test_drive()
		"select_device":
			var dev_id: int = int(payload.get("device_id", -1))
			if dev_id >= 0:
				_selected_cal_device_id = dev_id
				_restart_wizard_for_device(_selected_cal_device_id, devices)
		"toggle_ratcheted":
			if _selected_cal_device_id >= 0:
				calibration_wizard.toggle_ratcheted_throttle()
		"toggle_invert_throttle":
			if _selected_cal_device_id >= 0:
				calibration_wizard.toggle_throttle_inverted()
		"toggle_invert_steer":
			if _selected_cal_device_id >= 0:
				calibration_wizard.toggle_steer_inverted()
	menu_ui.update_calibration(calibration_wizard, devices, _selected_cal_device_id)


func _skip_calibration_to_test_drive() -> void:
	if calibration_wizard.has_method("skip_to_test_drive"):
		calibration_wizard.call("skip_to_test_drive")
	else:
		calibration_wizard.apply_to_profile()
		calibration_wizard.step = CalibrationWizard.Step.TEST_DRIVE
		calibration_wizard.progress = 1.0
		calibration_wizard.title_text = "Step 4 of 4: Test Drive"
		calibration_wizard.status_text = "Using default stick mapping! Test your sticks before saving."


func _on_save_calibration(profile_dict: Dictionary) -> void:
	if _selected_cal_device_id < 0:
		_on_close_calibration()
		return

	var profile: T12Input.T12Profile = null
	if calibration_wizard != null and calibration_wizard.built_profile != null:
		profile = calibration_wizard.apply_to_profile()
	elif not profile_dict.is_empty():
		profile = T12Input.T12Profile.from_dict(profile_dict)
	else:
		profile = T12Input.T12Profile.make_preset(T12Input.Preset.T12_TWIN_STICK, "T12 Calibrated")

	t12_input.store_profile(profile)
	t12_input.assign_slot(0, profile.preset, _selected_cal_device_id, profile, true)
	t12_input.save_profiles(profiles_path)
	sound_synth.play_sfx("checkpoint_ding")

	_on_close_calibration()


func _on_close_calibration() -> void:
	if _calibration_return_state == AppState.PAUSED:
		state = AppState.PAUSED
		menu_ui.show_screen("pause", _build_pause_context())
	else:
		enter_title()


func _on_lan_host_requested(player_name: String, track_id: String, governor_idx: int) -> void:
	var clamped_gov: int = clampi(governor_idx, 0, get_speed_cap_ceiling())
	var err: Error = lan_multiplayer.start_host(
		player_name,
		track_id,
		clamped_gov,
		SimConstants.DEFAULT_LAPS
	)
	if err == OK:
		sound_synth.play_sfx("checkpoint_ding")
	menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())


func _on_lan_join_requested(ip: String, port: int, player_name: String) -> void:
	var err: Error = lan_multiplayer.join_room(ip, port, player_name)
	if err == OK:
		sound_synth.play_sfx("ui_click")
	menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())


func _on_lan_lobby_config_changed(track_id: String, governor_idx: int) -> void:
	if lan_multiplayer.role != LanMultiplayer.Role.HOST:
		return
	var clamped_gov: int = clampi(governor_idx, 0, get_speed_cap_ceiling())
	lan_multiplayer.set_host_lobby_config(
		track_id,
		clamped_gov,
		lan_multiplayer.target_laps,
		lan_multiplayer.ai_fill_count
	)
	menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())


func _on_lan_start_match() -> void:
	if lan_multiplayer.role != LanMultiplayer.Role.HOST:
		return
	lan_multiplayer.governor_index = mini(lan_multiplayer.governor_index, get_speed_cap_ceiling())
	lan_multiplayer.host_start_match(world, true)


func _on_lan_leave() -> void:
	lan_multiplayer.leave(true)
	if state == AppState.LAN_LOBBY:
		lan_multiplayer.start_discovery()
		menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())


func _on_resume_requested() -> void:
	resume_game()


func _on_restart_requested() -> void:
	restart_current_session()


func _on_return_to_title() -> void:
	enter_title()


func _on_parent_settings_changed(settings: Dictionary) -> void:
	apply_parent_settings(settings, true)


func _on_camera_cycle_requested() -> void:
	cycle_camera()


func _on_reset_progress_requested() -> void:
	lesson_manager.reset_progress(true, progress_path)
	menu_ui.apply_progress_summary(lesson_manager.get_progress_summary())


func _on_hud_touch_powerup_pressed() -> void:
	t12_input.trigger_touch_powerup()


func _on_hud_touch_governor_pressed() -> void:
	if state == AppState.PLAYING_LAN and lan_multiplayer.role == LanMultiplayer.Role.CLIENT:
		return
	cycle_governor_clamped()
	sound_synth.play_sfx("ui_click")


func _on_hud_touch_camera_pressed() -> void:
	cycle_camera()
	sound_synth.play_sfx("ui_click")


func _on_hud_touch_pause_pressed() -> void:
	if is_playing_state():
		sound_synth.play_sfx("ui_click")
		pause_game()


func _on_joypad_connected(device_id: int, _device_name: String, _is_rc_tx: bool) -> void:
	var in_gameplay_session: bool = is_playing_state() or state == AppState.PAUSED
	if in_gameplay_session:
		var session_state: AppState = state if is_playing_state() else _resume_play_state
		var local_humans: int = _count_local_human_karts()
		if session_state == AppState.PLAYING_LESSON or session_state == AppState.PLAYING_LAN or local_humans <= 1:
			var bound: bool = false
			if t12_input.has_method("try_hotplug_bind_primary"):
				bound = bool(t12_input.call("try_hotplug_bind_primary", device_id))
			if not bound:
				_fallback_hotplug_bind_primary(device_id)
		else:
			_hotplug_bind_multiplayer_slot(device_id, local_humans)
	elif state == AppState.TITLE or state == AppState.LESSON_PICKER or state == AppState.PARENT_CORNER:
		t12_input.auto_assign_slots(1, is_touch_mode_active())
	_refresh_title_controller_status()
	_refresh_race_setup_controller_note()


func _on_joypad_disconnected(device_id: int, _device_name: String) -> void:
	if state == AppState.CALIBRATION and device_id == _selected_cal_device_id:
		var devices: Array[Dictionary] = t12_input.refresh_devices()
		_selected_cal_device_id = _pick_default_calibration_device(devices)
		_restart_wizard_for_device(_selected_cal_device_id, devices)
		menu_ui.update_calibration(calibration_wizard, devices, _selected_cal_device_id)
	_refresh_title_controller_status()
	_refresh_race_setup_controller_note()


func _count_local_human_karts() -> int:
	if world == null:
		return 1
	var cnt: int = 0
	for k: KartPhysics.KartState in world.karts:
		if k.control_type == SimConstants.ControlType.HUMAN:
			cnt += 1
	return maxi(cnt, 1)


static func _is_hid_slot_preset(p_preset: int) -> bool:
	return (
		p_preset == T12Input.Preset.T12_TWIN_STICK
		or p_preset == T12Input.Preset.T12_SINGLE_STICK
		or p_preset == T12Input.Preset.STANDARD_GAMEPAD
	)


func _is_device_assigned_to_any_slot(device_id: int) -> bool:
	if device_id < 0 or t12_input == null:
		return false
	for i: int in range(T12Input.MAX_LOCAL_PLAYERS):
		var s: T12Input.PlayerSlot = t12_input.get_slot(i)
		if s != null and _is_hid_slot_preset(s.preset) and s.device_id == device_id:
			return true
	return false


func _fallback_hotplug_bind_primary(device_id: int) -> void:
	if device_id < 0 or _is_device_assigned_to_any_slot(device_id):
		return
	var slot0: T12Input.PlayerSlot = t12_input.get_slot(0)
	if slot0 == null:
		return
	var slot0_open: bool = (
		slot0.preset == T12Input.Preset.KEYBOARD_P1
		or slot0.preset == T12Input.Preset.TOUCH_TWIN_STICK
		or slot0.preset == T12Input.Preset.NONE
		or (_is_hid_slot_preset(slot0.preset) and slot0.device_id < 0)
	)
	if not slot0_open:
		return
	var devices: Array[Dictionary] = t12_input.refresh_devices()
	for d: Dictionary in devices:
		if int(d.get("id", -1)) == device_id:
			var dname: String = String(d.get("name", "Controller"))
			var dguid: String = String(d.get("guid", ""))
			var saved: T12Input.T12Profile = t12_input.find_profile(dname, dguid)
			var chosen_preset: int = int(d.get("preset_suggested", T12Input.Preset.STANDARD_GAMEPAD))
			if saved != null and _is_hid_slot_preset(saved.preset):
				chosen_preset = saved.preset
			t12_input.assign_slot(0, chosen_preset, device_id, saved, false)
			return


func _hotplug_bind_multiplayer_slot(device_id: int, local_humans: int) -> bool:
	if device_id < 0 or t12_input == null:
		return false
	if _is_device_assigned_to_any_slot(device_id):
		return true
	var devices: Array[Dictionary] = t12_input.refresh_devices()
	var dev_info: Dictionary = {}
	for d: Dictionary in devices:
		if int(d.get("id", -1)) == device_id:
			dev_info = d
			break
	if dev_info.is_empty():
		return false

	var max_slots: int = clampi(local_humans, 1, T12Input.MAX_LOCAL_PLAYERS)
	var target_idx: int = -1
	# Priority 1: re-fill a disconnected HID slot among active local players
	for i: int in range(max_slots):
		var s: T12Input.PlayerSlot = t12_input.get_slot(i)
		if s != null and _is_hid_slot_preset(s.preset) and s.device_id < 0:
			target_idx = i
			break
	# Priority 2: bind into an unassigned (Preset.NONE) local human slot without touching P1-P4
	if target_idx < 0:
		for i: int in range(max_slots):
			var s: T12Input.PlayerSlot = t12_input.get_slot(i)
			if s != null and s.preset == T12Input.Preset.NONE:
				target_idx = i
				break
	if target_idx < 0:
		return false

	var dname: String = String(dev_info.get("name", "Controller"))
	var dguid: String = String(dev_info.get("guid", ""))
	var saved: T12Input.T12Profile = t12_input.find_profile(dname, dguid)
	var chosen_preset: int = int(dev_info.get("preset_suggested", T12Input.Preset.STANDARD_GAMEPAD))
	if saved != null and _is_hid_slot_preset(saved.preset):
		chosen_preset = saved.preset
	return t12_input.assign_slot(target_idx, chosen_preset, device_id, saved, false)


func _refresh_race_setup_controller_note() -> void:
	if menu_ui != null:
		menu_ui.update_race_setup_devices(
			t12_input.get_connected_device_list().size(),
			is_touch_mode_active()
		)


func _refresh_title_controller_status() -> void:
	if menu_ui != null and menu_ui.get_current_screen() == "title":
		menu_ui.show_screen("title", {
			"controller_status": get_controller_status_text(),
			"progress": lesson_manager.get_progress_summary(),
		})


func _on_lan_room_discovered(_room: Dictionary) -> void:
	if state == AppState.LAN_LOBBY:
		menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())


func _on_lan_rooms_updated(_rooms: Array[Dictionary]) -> void:
	if state == AppState.LAN_LOBBY:
		menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())


func _on_lan_lobby_updated(lobby: Dictionary) -> void:
	if state == AppState.LAN_LOBBY:
		menu_ui.update_lan_lobby(lobby)


func _on_lan_peer_joined(_peer_id: int, _player_name: String) -> void:
	sound_synth.play_sfx("checkpoint_ding")
	if state == AppState.LAN_LOBBY:
		menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())


func _on_lan_peer_left(_peer_id: int, _reason: String) -> void:
	if state == AppState.LAN_LOBBY:
		menu_ui.update_lan_lobby(lan_multiplayer.get_lobby_state())


func _on_lan_match_started(config: Dictionary) -> void:
	_attract_active = false
	_active_lesson_hud = null

	var tid: String = String(config.get("track_id", "backyard_oval"))
	var gov: int = clampi(int(config.get("governor_index", SimConstants.GovernorLevel.CRUISER)), 0, get_speed_cap_ceiling())
	var laps: int = clampi(int(config.get("laps", SimConstants.DEFAULT_LAPS)), 1, 10)

	# Client builds matching local RaceWorld shell before first snapshot arrives
	if lan_multiplayer.role == LanMultiplayer.Role.CLIENT:
		var players: Array = config.get("players", []) as Array
		var cfgs: Array[Dictionary] = []
		for i: int in range(maxi(players.size(), 1)):
			var p_entry: Variant = players[i] if i < players.size() else {}
			var fallback_name: String = STK_PLAYER_NAMES[posmod(i, STK_PLAYER_NAMES.size())]
			var pname: String = String((p_entry as Dictionary).get("name", fallback_name)) if p_entry is Dictionary else fallback_name
			var is_local: bool = (i == lan_multiplayer.local_kart_id)
			cfgs.append({
				"name": pname,
				"control_type": SimConstants.ControlType.HUMAN if is_local else SimConstants.ControlType.REMOTE,
				"palette_index": i % 4,
			})
		world.setup_race(tid, cfgs, SimConstants.RaceState.COUNTDOWN, laps)
		world.set_governor(gov)
	else:
		set_governor_clamped(gov)

	t12_input.auto_assign_slots(1, is_touch_mode_active())
	last_frames = t12_input.poll_all()

	_ensure_track_built(world.track, true)
	camera_rig.set_track(world.track)
	camera_rig.set_mode(CameraRig.MODE_FIXED_OVERHEAD, true)
	var p_idx: int = maxi(lan_multiplayer.local_kart_id, 0) if lan_multiplayer.role == LanMultiplayer.Role.CLIENT else 0
	camera_rig.snap_to_target(world.karts, p_idx)
	world.set_camera_forward_2d(camera_rig.get_camera_forward_2d())

	hud_overlay.reset_touch_state()
	hud_overlay.visible = true
	menu_ui.hide_all()

	state = AppState.PLAYING_LAN
	_resume_play_state = AppState.PLAYING_LAN
	_lan_results_keepalive_accum = 0.0
	sync_visuals_and_audio(0.0)


func _on_lan_disconnected(reason: String) -> void:
	var in_lan_session: bool = (
		state == AppState.PLAYING_LAN
		or ((state == AppState.PAUSED or state == AppState.RESULTS) and _resume_play_state == AppState.PLAYING_LAN)
		or (state == AppState.CALIBRATION and _calibration_return_state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LAN)
	)
	if in_lan_session:
		sound_synth.stop_motor()
		hud_overlay.reset_touch_state()
		hud_overlay.visible = false
		open_lan_lobby()
	var lobby: Dictionary = lan_multiplayer.get_lobby_state()
	lobby["status_text"] = "Disconnected: %s" % reason
	menu_ui.update_lan_lobby(lobby)


# ==============================================================================
# HELPERS (Calibration, LAN, Context Builders)
# ==============================================================================

func _enter_lan_lobby_network() -> void:
	if lan_multiplayer.role == LanMultiplayer.Role.IDLE and lan_multiplayer.net_state == LanMultiplayer.NetState.DISCONNECTED:
		lan_multiplayer.start_discovery()


func _pick_default_calibration_device(devices: Array[Dictionary]) -> int:
	for d: Dictionary in devices:
		if bool(d.get("is_rc_tx", false)):
			return int(d.get("id", -1))
	if not devices.is_empty():
		return int(devices[0].get("id", -1))
	return -1


func _restart_wizard_for_device(dev_id: int, devices: Array[Dictionary]) -> void:
	var dev_name: String = "No USB Controller Connected"
	var dev_guid: String = ""
	var preset: int = T12Input.Preset.T12_TWIN_STICK
	for d: Dictionary in devices:
		if int(d.get("id", -1)) == dev_id:
			dev_name = String(d.get("name", dev_name))
			dev_guid = String(d.get("guid", ""))
			preset = int(d.get("preset_suggested", preset))
			break
	calibration_wizard.start(dev_name, dev_guid, T12Input.DEFAULT_AXIS_COUNT, preset)


func _build_calibration_context() -> Dictionary:
	var devices: Array[Dictionary] = t12_input.get_connected_device_list()
	return {
		"wizard": calibration_wizard,
		"devices": devices,
		"selected_device_id": _selected_cal_device_id,
		"device_label": (
			"Controller: Plug in T12 USB-C (HID) or Gamepad"
			if devices.is_empty()
			else "Controller: %s" % calibration_wizard.device_name
		),
	}


func _build_pause_context() -> Dictionary:
	var sub: String = "Take a breather!"
	if _resume_play_state == AppState.PLAYING_LESSON and _active_lesson_hud != null:
		sub = _active_lesson_hud.title
	elif _resume_play_state == AppState.PLAYING_LAN:
		sub = "LAN Wi-Fi Race - %s" % world.track.display_name
	elif world != null and world.track != null:
		sub = "%s - %d%% %s" % [
			world.track.display_name,
			SimConstants.governor_pct(world.governor_index),
			SimConstants.governor_short_name(world.governor_index),
		]
	return {
		"subtitle": sub,
		"camera_name": camera_rig.get_mode_name(),
		"is_lan_client": (_resume_play_state == AppState.PLAYING_LAN and lan_multiplayer.role == LanMultiplayer.Role.CLIENT),
	}


func _build_race_results_context() -> Dictionary:
	var is_lan: bool = (_resume_play_state == AppState.PLAYING_LAN and lan_multiplayer.role != LanMultiplayer.Role.IDLE)
	return {
		"mode": "race",
		"track_name": world.track.display_name if world.track != null else "Backyard Oval",
		"standings": world.get_standings(),
		"progress": lesson_manager.get_progress_summary(),
		"is_lan": is_lan,
		"is_lan_client": (is_lan and lan_multiplayer.role == LanMultiplayer.Role.CLIENT),
	}


# ==============================================================================
# CLI AUTOMATION: --smoke-test & --capture-dir
# ==============================================================================

func _begin_smoke_test() -> void:
	t12_input.use_virtual_devices = true
	t12_input.clear_virtual_keys()
	start_race_session({
		"track_id": "backyard_oval",
		"laps": 3,
		"governor_idx": SimConstants.GovernorLevel.CRUISER,
		"human_count": 1,
		"ai_count": 2,
		"powerups_enabled": true,
		"family_catchup": false,
	}, false)
	var pk: KartPhysics.KartState = world.get_kart(0)
	_smoke_start_pos = pk.pos if pk != null else Vector2.ZERO
	_smoke_frames_done = 0
	_smoke_cam_switched = false
	_smoke_gov_switched = false
	t12_input.set_virtual_key(KEY_W, true)


func _tick_smoke_test() -> void:
	_smoke_frames_done += 1

	if _smoke_frames_done == 40:
		var prev_cam: int = camera_rig.get_mode()
		var new_cam: int = cycle_camera()
		_smoke_cam_switched = (new_cam != prev_cam)
	elif _smoke_frames_done == 70:
		var prev_gov: int = world.governor_index
		var new_gov: int = cycle_governor_clamped()
		_smoke_gov_switched = (new_gov != prev_gov)
	elif _smoke_frames_done == 95:
		t12_input.set_virtual_key(KEY_D, true)
	elif _smoke_frames_done == 110:
		t12_input.set_virtual_key(KEY_D, false)

	if _smoke_frames_done >= SMOKE_TEST_TOTAL_FRAMES:
		t12_input.clear_virtual_keys()
		var pk: KartPhysics.KartState = world.get_kart(0)
		var moved: float = pk.pos.distance_to(_smoke_start_pos) if pk != null else 0.0
		var ok: bool = (
			pk != null
			and moved > 2.0
			and world.sim_tick >= SMOKE_TEST_TOTAL_FRAMES
			and _smoke_cam_switched
			and _smoke_gov_switched
		)
		if ok:
			print("SMOKE_TEST_OK frames=%d moved=%.2f cam_mode=%s gov=%d%%" % [
				_smoke_frames_done,
				moved,
				camera_rig.get_mode_name(),
				SimConstants.governor_pct(world.governor_index),
			])
			_shutdown_audio()
			get_tree().quit(0)
		else:
			push_error("SMOKE_TEST_FAILED frames=%d moved=%.2f cam_ok=%s gov_ok=%s" % [
				_smoke_frames_done,
				moved,
				str(_smoke_cam_switched),
				str(_smoke_gov_switched),
			])
			_shutdown_audio()
			get_tree().quit(1)


func _launch_visual_capture(target_dir: String) -> void:
	var drv_script: Script = load("res://tests/smoke_visual.gd") as Script
	if drv_script == null:
		push_error("AppMain: could not load res://tests/smoke_visual.gd")
		_shutdown_audio()
		get_tree().quit(1)
		return
	_visual_driver = drv_script.new() as Node
	_visual_driver.name = "SmokeVisualDriver"
	add_child(_visual_driver)
	_visual_driver.call("run_capture", self, target_dir)
