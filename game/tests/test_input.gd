extends SceneTree

## Automated headless unit test suite for SuperKidsKarts Input & Procedural Audio:
##   - game/scripts/input/t12_input.gd
##   - game/scripts/input/calibration_wizard.gd
##   - game/scripts/audio/sound_synth.gd
##
## Run standalone or inside the Godot project:
##   $GODOT_BIN --headless --script game/tests/test_input.gd
##   $GODOT_BIN --headless --path game --script res://tests/test_input.gd

const T12InputScript = preload("../scripts/input/t12_input.gd")
const CalibrationWizardScript = preload("../scripts/input/calibration_wizard.gd")
const SoundSynthScript = preload("../scripts/audio/sound_synth.gd")
const VoiceCoachScript = preload("../scripts/audio/voice_coach.gd")

var passed: int = 0
var failed: int = 0


func _init() -> void:
	print("=== SuperKidsKarts Input & Audio Headless Test Suite ===")
	_test_conditioning_pipeline_spring_centered()
	_test_conditioning_pipeline_ratcheted_throttle()
	_test_device_detection_and_hotplug()
	_test_aux_governor_switches_and_buttons()
	_test_multiplayer_slots_and_presets()
	_test_touch_twin_stick_injection()
	_test_json_profile_save_load_roundtrip()
	_test_calibration_wizard_ratcheted_t12()
	_test_calibration_wizard_inverted_gamepad()
	_test_sound_synth_motor_and_sfx()
	_test_r1_keyboard_fallback_buttons_with_hid()
	_test_r1_hotplug_and_aux_ch5_priming()
	_test_r1_calibration_wizard_hardening()
	_test_r1_sound_synth_shutdown_and_arpeggio_smoothness()
	_test_r2_touch_kb_fallback_and_hotplug()
	_test_r2_calibration_wizard_stick_release_and_ratchet()
	_test_mt12_surface_pistol_grip_calibration_and_preset()
	_test_voice_coach_read_along_and_priorities()

	print("=== Summary: %d passed, %d failed ===" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _expect(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  [PASS] %s" % label)
	else:
		failed += 1
		print("  [FAIL] %s %s" % [label, ("(" + detail + ")") if detail != "" else ""])


func _test_conditioning_pipeline_spring_centered() -> void:
	print("\n[1] 5-stage deterministic signal conditioning (spring-centred)")

	# Stage 3: Default 6% deadzone zeroes micro-drift inside [-0.06, +0.06]
	var dz_pos: float = T12InputScript.condition_axis(0.059, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	var dz_neg: float = T12InputScript.condition_axis(-0.06, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	_expect(dz_pos == 0.0 and dz_neg == 0.0, "6% deadzone zeroes drift inside +/-0.06")

	# Smooth deadzone rescaling with zero jump at deadzone edge
	var dz_edge: float = T12InputScript.condition_axis(0.064, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	_expect(
		dz_edge > 0.0 and dz_edge < 0.005,
		"Deadzone edge rescales smoothly without step jump",
		"got=%.6f" % dz_edge
	)

	# Deadzone clamping to [0%, 20%]
	var dz_max_inside: float = T12InputScript.condition_axis(0.20, -1.0, 0.0, 1.0, false, 0.50, 0.0, 1.0)
	var dz_max_outside: float = T12InputScript.condition_axis(0.25, -1.0, 0.0, 1.0, false, 0.50, 0.0, 1.0)
	_expect(
		dz_max_inside == 0.0 and dz_max_outside > 0.0,
		"Deadzone clamps safely to max 20%",
		"in=%.4f out=%.4f" % [dz_max_inside, dz_max_outside]
	)

	# Stage 4: 30% cubic RC expo softness at x_after_dz = 0.5 -> 0.7*0.5 + 0.3*0.125 = 0.3875
	var raw_half: float = 0.06 + 0.5 * (1.0 - 0.06)
	var expo_half: float = T12InputScript.condition_axis(raw_half, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	_expect(
		absf(expo_half - 0.3875) < 0.0001,
		"30% cubic RC expo softens mid-stick response (0.5 -> 0.3875)",
		"got=%.6f" % expo_half
	)

	# High expo (80%) still preserves exact +/-1.0 full deflection
	var full_pos: float = T12InputScript.condition_axis(1.0, -1.0, 0.0, 1.0, false, 0.06, 0.80, 1.0)
	var full_neg: float = T12InputScript.condition_axis(-1.0, -1.0, 0.0, 1.0, false, 0.06, 0.80, 1.0)
	_expect(
		absf(full_pos - 1.0) < 0.0001 and absf(full_neg - (-1.0)) < 0.0001,
		"Full deflection preserves exact +/-1.0 endpoints at 80% expo",
		"pos=%.5f neg=%.5f" % [full_pos, full_neg]
	)

	# Stage 1 + 2 + 5: Asymmetric calibration + inversion + dual-rate governor caps
	# Measured range [-0.88, +0.94] with centre drift +0.06
	var at_center: float = T12InputScript.condition_axis(0.06, -0.88, 0.06, 0.94, true, 0.06, 0.30, 1.0)
	var at_max_inv: float = T12InputScript.condition_axis(0.94, -0.88, 0.06, 0.94, true, 0.06, 0.30, 0.70)
	var at_min_inv: float = T12InputScript.condition_axis(-0.88, -0.88, 0.06, 0.94, true, 0.06, 0.30, 0.45)
	_expect(
		at_center == 0.0 and absf(at_max_inv - (-0.70)) < 0.0001 and absf(at_min_inv - 0.45) < 0.0001,
		"Asymmetric calibration + invert + dual-rate cap maps accurately",
		"ctr=%.4f max=%.4f min=%.4f" % [at_center, at_max_inv, at_min_inv]
	)


func _test_conditioning_pipeline_ratcheted_throttle() -> void:
	print("\n[2] Ratcheted non-spring-centred Mode 2 throttle conditioning")

	# Non-inverted ratcheted stick: mechanical range [-0.96, +0.98], bottom = stop (0.0), top = +1.0
	var at_bottom: float = T12InputScript.condition_ratcheted_axis(-0.96, -0.96, 0.98, false, 0.06, 0.30, 1.0, false)
	var near_bottom: float = T12InputScript.condition_ratcheted_axis(-0.88, -0.96, 0.98, false, 0.06, 0.30, 1.0, false)
	var at_top: float = T12InputScript.condition_ratcheted_axis(0.98, -0.96, 0.98, false, 0.06, 0.30, 1.0, false)
	_expect(
		at_bottom == 0.0 and near_bottom == 0.0 and absf(at_top - 1.0) < 0.0001,
		"Ratcheted throttle maps bottom stop + jitter to 0.0 and full up to +1.0",
		"bot=%.4f near=%.4f top=%.4f" % [at_bottom, near_bottom, at_top]
	)

	# Mid-travel ratcheted throttle with 30% expo and 45% governor cap
	# u = 0.06 + 0.5 * 0.94 = 0.53 -> raw = -0.96 + 0.53 * 1.94 = 0.0682
	var raw_mid: float = -0.96 + 0.53 * (0.98 - (-0.96))
	var mid_out: float = T12InputScript.condition_ratcheted_axis(raw_mid, -0.96, 0.98, false, 0.06, 0.30, 0.45, false)
	_expect(
		absf(mid_out - (0.3875 * 0.45)) < 0.0002,
		"Ratcheted throttle applies 30% expo and 45% dual-rate accurately",
		"got=%.5f expected=%.5f" % [mid_out, 0.3875 * 0.45]
	)

	# Reverse switch engaged: bottom still stays 0.0 (safe!), raising stick reverses smoothly to -1.0
	var rev_idle: float = T12InputScript.condition_ratcheted_axis(-0.96, -0.96, 0.98, false, 0.06, 0.30, 1.0, true)
	var rev_full: float = T12InputScript.condition_ratcheted_axis(0.98, -0.96, 0.98, false, 0.06, 0.30, 1.0, true)
	_expect(
		rev_idle == 0.0 and absf(rev_full - (-1.0)) < 0.0001,
		"Ratcheted throttle with reverse switch keeps idle safe at 0.0 and reaches -1.0",
		"idle=%.4f full=%.4f" % [rev_idle, rev_full]
	)

	# Inverted ratcheted axis (HID bottom = +0.95, top = -0.95)
	var inv_bot: float = T12InputScript.condition_ratcheted_axis(0.95, -0.95, 0.95, true, 0.06, 0.30, 1.0, false)
	var inv_top: float = T12InputScript.condition_ratcheted_axis(-0.95, -0.95, 0.95, true, 0.06, 0.30, 1.0, false)
	_expect(
		inv_bot == 0.0 and absf(inv_top - 1.0) < 0.0001,
		"Inverted ratcheted throttle maps +0.95 bottom to 0.0 and -0.95 top to +1.0",
		"bot=%.4f top=%.4f" % [inv_bot, inv_top]
	)


func _test_device_detection_and_hotplug() -> void:
	print("\n[3] EdgeTX / T12 auto-detection and hotplug connect/disconnect")

	var rc_names: Array[String] = [
		"RadioMaster T12 Joystick",
		"Jumper T12 EdgeTX HID",
		"OpenTX FrSky Taranis Joystick",
		"FlySky FS-i6X USB",
		"EdgeTX RadioMaster Pocket",
	]
	var all_rc_detected: bool = true
	for n: String in rc_names:
		if not T12InputScript.is_rc_transmitter_name(n):
			all_rc_detected = false
	_expect(all_rc_detected, "Auto-detects RadioMaster / Jumper / EdgeTX / OpenTX / FrSky / FlySky")

	var pad_names: Array[String] = [
		"Xbox Wireless Controller",
		"Sony DualSense Wireless Controller",
		"Nintendo Switch Pro Controller",
	]
	var no_false_pos: bool = true
	for n: String in pad_names:
		if T12InputScript.is_rc_transmitter_name(n):
			no_false_pos = false
	_expect(no_false_pos, "Standard gamepads are not misclassified as RC transmitters")

	# Hotplug connect -> assign -> disconnect -> reconnect lifecycle
	var inp = T12InputScript.new()
	var events: Array[String] = []
	inp.joypad_connected.connect(func(id: int, dname: String, is_rc: bool) -> void:
		events.append("conn:%d:%s:%s" % [id, dname, str(is_rc)])
	)
	inp.joypad_disconnected.connect(func(id: int, dname: String) -> void:
		events.append("disc:%d:%s" % [id, dname])
	)

	inp.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "guid-rm-t12-001", 8)
	inp.auto_assign_slots(1)
	var slot0 = inp.get_slot(0)
	_expect(
		slot0.preset == T12InputScript.Preset.T12_TWIN_STICK and slot0.device_id == 0,
		"Connected RadioMaster T12 auto-assigns to Player 1 as T12_TWIN_STICK"
	)

	# Simulate hotplug disconnect mid-race
	inp.unregister_virtual_joypad(0)
	var disc_frame = inp.poll_slot(0)
	_expect(
		not disc_frame.connected and disc_frame.throttle == 0.0 and disc_frame.steer == 0.0,
		"Unplugging T12 cleanly yields safe zeroed disconnected frame"
	)

	# Simulate hotplug reconnect on new OS device_id = 2 with matching GUID
	inp.register_virtual_joypad(2, "RadioMaster T12 EdgeTX", "guid-rm-t12-001", 8)
	inp.set_virtual_axis(2, 2, 1.0)  # Ch3 full forward
	var reconn_frame = inp.poll_slot(0)
	_expect(
		reconn_frame.connected and reconn_frame.device_id == 2 and absf(reconn_frame.throttle - 1.0) < 0.001,
		"Replugging T12 on new device_id auto-rebinds Player 1 cleanly",
		"conn=%s dev=%d throt=%.3f" % [str(reconn_frame.connected), reconn_frame.device_id, reconn_frame.throttle]
	)
	_expect(
		events.size() == 3 and events[0].ends_with(":true") and events[1].begins_with("disc:0:"),
		"Hotplug signals fire accurately for connect, disconnect, and reconnect",
		"events=%s" % str(events)
	)


func _test_aux_governor_switches_and_buttons() -> void:
	print("\n[4] Aux Ch5 3-pos / 4-pos speed governor switch & Ch6 power-up edge")

	# Direct pure decoder checks
	var g_low: int = T12InputScript.decode_aux_governor(-1.0, 3)
	var g_mid: int = T12InputScript.decode_aux_governor(0.0, 3)
	var g_high: int = T12InputScript.decode_aux_governor(1.0, 3)
	_expect(
		g_low == 0 and g_mid == 1 and g_high == 2,
		"Ch5 3-pos decoder maps -1 -> 0 (25%), 0 -> 1 (45%), +1 -> 2 (70%)"
	)

	var g4_0: int = T12InputScript.decode_aux_governor(-0.9, 4)
	var g4_1: int = T12InputScript.decode_aux_governor(-0.2, 4)
	var g4_2: int = T12InputScript.decode_aux_governor(0.25, 4)
	var g4_3: int = T12InputScript.decode_aux_governor(0.95, 4)
	_expect(
		g4_0 == 0 and g4_1 == 1 and g4_2 == 2 and g4_3 == 3,
		"4-pos Aux decoder maps cleanly across all 4 governor stops (0..3)"
	)

	# Live stateful polling with synthetic T12 HID axes
	var inp = T12InputScript.new()
	inp.allow_p1_keyboard_fallback = false
	inp.register_virtual_joypad(0, "Jumper T12 OpenTX", "guid-jumper-t12", 8)
	inp.assign_slot(0, T12InputScript.Preset.T12_TWIN_STICK, 0)

	# Start with Ch5 at -1.0 (25% Training Turtle)
	inp.set_virtual_axis(0, 4, -1.0)
	var f1 = inp.poll_slot(0)
	# Next frame unchanged -> governor_direct must be -1
	var f2 = inp.poll_slot(0)
	# Flip Ch5 to 0.0 (45% Backyard Cruiser)
	inp.set_virtual_axis(0, 4, 0.0)
	var f3 = inp.poll_slot(0)
	# Flip Ch5 to +1.0 (70% Club Racer) + trigger Ch6 power-up switch
	inp.set_virtual_axis(0, 4, 1.0)
	inp.set_virtual_axis(0, 5, 1.0)
	var f4 = inp.poll_slot(0)
	# Hold Ch6 high next frame -> powerup_pressed should be false, powerup_held true
	var f5 = inp.poll_slot(0)

	_expect(
		f1.governor_direct == 0 and f2.governor_direct == -1 and f3.governor_direct == 1 and f4.governor_direct == 2,
		"T12 Ch5 3-pos transitions emit 0 -> -1 -> 1 -> 2 on changes only",
		"got=[%d, %d, %d, %d]" % [f1.governor_direct, f2.governor_direct, f3.governor_direct, f4.governor_direct]
	)
	_expect(
		f4.powerup_pressed and f4.powerup_held and (not f5.powerup_pressed) and f5.powerup_held,
		"T12 Ch6 power-up switch emits clean rising edge on press and steady held flag"
	)


func _test_multiplayer_slots_and_presets() -> void:
	print("\n[5] 4-player local slot routing (T12 + Gamepad + Keyboard P1 + Keyboard P2)")

	var inp = T12InputScript.new()
	inp.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "guid-t12", 8)
	inp.register_virtual_joypad(1, "Xbox Wireless Controller", "guid-xbox", 6)

	inp.auto_assign_slots(4)
	_expect(
		inp.get_slot(0).preset == T12InputScript.Preset.T12_TWIN_STICK
		and inp.get_slot(1).preset == T12InputScript.Preset.STANDARD_GAMEPAD
		and inp.get_slot(2).preset == T12InputScript.Preset.KEYBOARD_P1
		and inp.get_slot(3).preset == T12InputScript.Preset.KEYBOARD_P2,
		"auto_assign_slots(4) mixes T12 + Gamepad + Keyboard P1 + Keyboard P2 cleanly"
	)

	# Conflict protection: cannot assign device 0 (already on slot 0) to slot 1 without steal
	var dup_ok: bool = inp.assign_slot(1, T12InputScript.Preset.T12_TWIN_STICK, 0, null, false)
	var dup_kb: bool = inp.assign_slot(3, T12InputScript.Preset.KEYBOARD_P1, -1, null, false)
	_expect(not dup_ok and not dup_kb, "Slot assignment rejects duplicate HID device or keyboard preset conflicts")

	# Simultaneous independent inputs across all 4 players
	# P0 (T12 AETR): Ch3 throttle = +1.0, Ch1 steer = -1.0 (car-left)
	inp.set_virtual_axis(0, 2, 1.0)
	inp.set_virtual_axis(0, 0, -1.0)

	# P1 (Xbox Gamepad): Left Stick Y = -1.0 (up, inverted -> +1.0), Right Stick X = +1.0, RB gov step up, Y cam
	inp.set_virtual_axis(1, JOY_AXIS_LEFT_Y, -1.0)
	inp.set_virtual_axis(1, JOY_AXIS_RIGHT_X, 1.0)
	inp.set_virtual_button(1, JOY_BUTTON_RIGHT_SHOULDER, true)
	inp.set_virtual_button(1, JOY_BUTTON_Y, true)

	# P2 (Keyboard P1): S reverse, D steer right, Space powerup, 3 direct governor, C cam, R reset
	inp.set_virtual_key(KEY_S, true)
	inp.set_virtual_key(KEY_D, true)
	inp.set_virtual_key(KEY_SPACE, true)
	inp.set_virtual_key(KEY_3, true)
	inp.set_virtual_key(KEY_C, true)
	inp.set_virtual_key(KEY_R, true)

	# P3 (Keyboard P2): I forward, J steer left, Right Shift powerup
	inp.set_virtual_key(KEY_I, true)
	inp.set_virtual_key(KEY_J, true)
	inp.set_virtual_key(KEY_SHIFT, true)

	var frames: Array = inp.poll_all()
	_expect(
		frames.size() == 4
		and absf(frames[0].throttle - 1.0) < 0.001
		and absf(frames[0].steer - (-1.0)) < 0.001
		and frames[0].source_label == "T12 HID",
		"Slot 0 (T12 HID) reads independent throttle/steer without keyboard bleed"
	)
	_expect(
		absf(frames[1].throttle - 1.0) < 0.001
		and absf(frames[1].steer - 1.0) < 0.001
		and frames[1].governor_step == 1
		and frames[1].camera_pressed
		and frames[1].source_label == "GAMEPAD",
		"Slot 1 (Xbox Gamepad) reads inverted Y, steer, RB gov step, and Y camera"
	)
	_expect(
		absf(frames[2].throttle - (-1.0)) < 0.001
		and absf(frames[2].steer - 1.0) < 0.001
		and frames[2].powerup_pressed
		and frames[2].governor_direct == 2
		and frames[2].camera_pressed
		and frames[2].reset_pressed
		and frames[2].source_label == "KEYBOARD P1",
		"Slot 2 (Keyboard P1) reads W/S/A/D, Space, 1-4, C, and R cleanly"
	)
	_expect(
		absf(frames[3].throttle - 1.0) < 0.001
		and absf(frames[3].steer - (-1.0)) < 0.001
		and frames[3].powerup_pressed
		and frames[3].source_label == "KEYBOARD P2",
		"Slot 3 (Keyboard P2) reads I/K/J/L and Right Shift independently"
	)

	# Verify T12_SINGLE_STICK preset (Ch3 throttle + Ch4 rudder steer)
	var single_inp = T12InputScript.new()
	single_inp.allow_p1_keyboard_fallback = false
	single_inp.register_virtual_joypad(0, "RadioMaster T12", "guid-s1", 8)
	single_inp.assign_slot(0, T12InputScript.Preset.T12_SINGLE_STICK, 0)
	single_inp.set_virtual_axis(0, 2, 1.0)
	single_inp.set_virtual_axis(0, 3, 1.0)  # Ch4 Rudder right
	var sf = single_inp.poll_slot(0)
	_expect(
		absf(sf.throttle - 1.0) < 0.001 and absf(sf.steer - 1.0) < 0.001 and sf.source_label == "T12 1-STICK",
		"T12_SINGLE_STICK preset maps Ch3 throttle + Ch4 rudder steering"
	)


func _test_touch_twin_stick_injection() -> void:
	print("\n[6] Android / HUD TOUCH_TWIN_STICK multi-touch state injection")

	var inp = T12InputScript.new()
	inp.assign_slot(0, T12InputScript.Preset.TOUCH_TWIN_STICK, -1)
	inp.set_touch_state(true, 1.0, true, -1.0)
	inp.trigger_touch_powerup()
	inp.trigger_touch_camera()
	inp.trigger_touch_governor_direct(1)

	var f1 = inp.poll_slot(0)
	var f2 = inp.poll_slot(0)
	_expect(
		f1.source_label == "TOUCH RC"
		and absf(f1.throttle - 1.0) < 0.001
		and absf(f1.steer - (-1.0)) < 0.001
		and f1.powerup_pressed
		and f1.camera_pressed
		and f1.governor_direct == 1,
		"TOUCH_TWIN_STICK reads injected throttle/steer/powerup/camera/governor"
	)
	_expect(
		not f2.powerup_pressed and not f2.camera_pressed and f2.governor_direct == -1,
		"One-shot touch triggers auto-clear after polling"
	)


func _test_json_profile_save_load_roundtrip() -> void:
	print("\n[7] Persistent JSON profile save/load roundtrip (user://)")

	var tmp_path: String = "user://test_t12_profiles_roundtrip.json"
	var writer = T12InputScript.new()

	var prof = T12InputScript.T12Profile.make_preset(
		T12InputScript.Preset.T12_TWIN_STICK,
		"RadioMaster T12 EdgeTX",
		"03000000830400001057000011010000"
	)
	prof.throttle_axis.min_val = -0.95
	prof.throttle_axis.center_val = -0.93
	prof.throttle_axis.max_val = 0.97
	prof.throttle_axis.deadzone = 0.08
	prof.throttle_axis.expo = 0.40
	prof.ratcheted_throttle = true
	prof.steer_axis.axis_index = 0
	prof.steer_axis.min_val = -0.92
	prof.steer_axis.center_val = 0.03
	prof.steer_axis.max_val = 0.96
	prof.steer_axis.inverted = true
	prof.calibrated = true

	var key: String = writer.store_profile(prof)
	var save_err: Error = writer.save_profiles(tmp_path)
	_expect(save_err == OK and key != "", "save_profiles() writes valid JSON to user://", "err=%d" % save_err)

	var reader = T12InputScript.new()
	var load_err: Error = reader.load_profiles(tmp_path)
	var loaded = reader.find_profile("RadioMaster T12 EdgeTX", "03000000830400001057000011010000")
	_expect(
		load_err == OK
		and loaded != null
		and loaded.calibrated
		and loaded.ratcheted_throttle
		and loaded.steer_axis.inverted
		and absf(loaded.throttle_axis.min_val - (-0.95)) < 0.0001
		and absf(loaded.throttle_axis.deadzone - 0.08) < 0.0001
		and absf(loaded.throttle_axis.expo - 0.40) < 0.0001
		and absf(loaded.steer_axis.center_val - 0.03) < 0.0001,
		"load_profiles() restores calibrated T12 profile fields accurately"
	)

	# Verify auto-apply on virtual device connect using saved GUID profile
	reader.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "03000000830400001057000011010000", 8)
	reader.auto_assign_slots(1)
	var bound_prof = reader.get_slot(0).profile
	_expect(
		bound_prof != null and bound_prof.ratcheted_throttle and bound_prof.steer_axis.inverted,
		"Loaded JSON profile auto-applies to matching T12 on auto_assign_slots()"
	)

	# Clean up temporary file
	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(abs_tmp)


func _test_calibration_wizard_ratcheted_t12() -> void:
	print("\n[8] 4-step CalibrationWizard walkthrough (noisy ratcheted T12 + inverted steer)")

	var wiz = CalibrationWizardScript.new()
	wiz.start("RadioMaster T12 EdgeTX", "guid-wiz-t12", 8)
	var dt: float = 1.0 / 60.0

	# Step 0: HANDS_OFF (0.5 s = 30 ticks) with realistic jitter:
	#   Ch1 (axis 0, steer): resting trim +0.05 +/- 0.01
	#   Ch3 (axis 2, ratcheted throttle): resting at bottom -0.94 +/- 0.01
	#   Ch5 (axis 4, 3-pos Aux switch): sitting untouched at -1.0
	for tick: int in range(32):
		var jitter: float = 0.01 if (tick % 2 == 0) else -0.01
		var axes := PackedFloat32Array([
			0.05 + jitter, 0.0, -0.94 + jitter, -0.02, -1.0, -1.0, 0.0, 0.0
		])
		wiz.update(axes, dt)

	_expect(
		wiz.step == CalibrationWizardScript.Step.STIR_CIRCLES
		and absf(wiz.rest_values[0] - 0.05) < 0.02
		and absf(wiz.rest_values[2] - (-0.94)) < 0.02,
		"Step 0 HANDS_OFF averages noisy rest values over 0.5 s and enters STIR_CIRCLES",
		"step=%d rest0=%.3f rest2=%.3f" % [int(wiz.step), wiz.rest_values[0], wiz.rest_values[2]]
	)

	# Step 1: STIR_CIRCLES sweeps full extremes on Ch1 [-0.92, +0.96] and Ch3 [-0.96, +0.97]
	for tick: int in range(40):
		var ang: float = (float(tick) / 39.0) * TAU
		var s_val: float = clampf(0.02 + sin(ang) * 0.94, -0.92, 0.96)
		var t_val: float = clampf(0.005 + cos(ang) * 0.965, -0.96, 0.97)
		var axes := PackedFloat32Array([s_val, 0.0, t_val, 0.0, -1.0, -1.0, 0.0, 0.0])
		wiz.update(axes, dt)
	# Return sticks to resting position before clicking Next
	wiz.update(PackedFloat32Array([0.05, 0.0, -0.94, -0.02, -1.0, -1.0, 0.0, 0.0]), dt)

	_expect(
		wiz.can_advance()
		and wiz.axis_min[2] <= -0.95
		and wiz.axis_max[2] >= 0.96
		and wiz.axis_min[0] <= -0.91
		and wiz.axis_max[0] >= 0.95,
		"Step 1 STIR_CIRCLES captures actual per-axis [min, max] bounds",
		"t=[%.2f,%.2f] s=[%.2f,%.2f]" % [wiz.axis_min[2], wiz.axis_max[2], wiz.axis_min[0], wiz.axis_max[0]]
	)

	var advanced: bool = wiz.confirm_step()
	_expect(advanced and wiz.step == CalibrationWizardScript.Step.ASSIGN_THROTTLE, "confirm_step() enters ASSIGN_THROTTLE")

	# Step 2: ASSIGN_THROTTLE — push Ch3 throttle UP (+0.95) for 0.4 s
	for _tick: int in range(25):
		var axes := PackedFloat32Array([0.05, 0.0, 0.95, -0.02, -1.0, -1.0, 0.0, 0.0])
		wiz.update(axes, dt)

	_expect(
		wiz.step == CalibrationWizardScript.Step.ASSIGN_STEER
		and wiz.detected_throttle_axis == 2
		and not wiz.detected_throttle_inverted
		and wiz.detected_ratcheted_throttle,
		"Step 2 ASSIGN_THROTTLE detects Ch3, non-inverted, AND ratcheted bottom-rest mode",
		"step=%d ax=%d inv=%s ratch=%s" % [
			int(wiz.step), wiz.detected_throttle_axis, str(wiz.detected_throttle_inverted), str(wiz.detected_ratcheted_throttle)
		]
	)

	# Step 3: ASSIGN_STEER — push Ch1 steer RIGHT, which outputs NEGATIVE raw (-0.91, inverted!)
	# Hold throttle slightly moved too to prove throttle axis is strictly excluded!
	for _tick: int in range(25):
		var axes := PackedFloat32Array([-0.91, 0.0, 0.40, -0.02, -1.0, -1.0, 0.0, 0.0])
		wiz.update(axes, dt)

	_expect(
		wiz.step == CalibrationWizardScript.Step.TEST_DRIVE
		and wiz.detected_steer_axis == 0
		and wiz.detected_steer_inverted
		and wiz.is_complete(),
		"Step 3 ASSIGN_STEER excludes throttle axis, detects Ch1 + auto-inversion, enters TEST_DRIVE",
		"step=%d ax=%d inv=%s" % [int(wiz.step), wiz.detected_steer_axis, str(wiz.detected_steer_inverted)]
	)

	# Step 4: TEST_DRIVE live preview verification
	# Case A: Throttle at bottom rest (-0.94), Steer at right extreme (-0.92 inverted -> +1.0 Orange)
	wiz.update(PackedFloat32Array([-0.92, 0.0, -0.94, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	var prev_idle_t: float = wiz.preview_throttle
	var prev_right_s: float = wiz.preview_steer
	# Case B: Throttle at top (+0.97 -> +1.0), Steer at left extreme (+0.96 inverted -> -1.0 Blue)
	wiz.update(PackedFloat32Array([0.96, 0.0, 0.97, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	var prev_full_t: float = wiz.preview_throttle
	var prev_left_s: float = wiz.preview_steer

	_expect(
		prev_idle_t == 0.0
		and absf(prev_full_t - 1.0) < 0.001
		and absf(prev_right_s - 1.0) < 0.001
		and absf(prev_left_s - (-1.0)) < 0.001,
		"Step 4 TEST_DRIVE produces accurate live calibrated preview for ratcheted + inverted T12",
		"t_idle=%.3f t_full=%.3f s_right=%.3f s_left=%.3f" % [prev_idle_t, prev_full_t, prev_right_s, prev_left_s]
	)

	var status_snap: Dictionary = wiz.get_status_dict()
	var profile = wiz.apply_to_profile()
	_expect(
		status_snap["is_complete"] == true
		and profile.calibrated
		and profile.ratcheted_throttle
		and profile.steer_axis.inverted
		and profile.aux_governor_axis == 4,
		"apply_to_profile() returns calibrated profile preserving Ch5 aux governor"
	)


func _test_calibration_wizard_inverted_gamepad() -> void:
	print("\n[9] CalibrationWizard walkthrough (spring-centred gamepad with inverted Y throttle)")

	var wiz = CalibrationWizardScript.new()
	wiz.start("Xbox Wireless Controller", "guid-wiz-xbox", 6)
	var dt: float = 1.0 / 60.0

	# Step 0: HANDS_OFF — spring-centred axes resting near 0.0
	for _i: int in range(32):
		wiz.update(PackedFloat32Array([0.01, 0.02, -0.02, 0.0, 0.0, 0.0]), dt)

	# Step 1: STIR_CIRCLES
	for i: int in range(36):
		var a: float = (float(i) / 35.0) * TAU
		wiz.update(PackedFloat32Array([0.0, sin(a), cos(a), 0.0, 0.0, 0.0]), dt)
	# Release spring sticks to centre before clicking Next
	wiz.update(PackedFloat32Array([0.01, 0.02, -0.02, 0.0, 0.0, 0.0]), dt)
	wiz.confirm_step()

	# Step 2: Push Left Stick Y (axis 1) UP -> raw = -0.98 (inverted Y!)
	for _i: int in range(25):
		wiz.update(PackedFloat32Array([0.01, -0.98, -0.02, 0.0, 0.0, 0.0]), dt)

	# Step 3: Push Right Stick X (axis 2) RIGHT -> raw = +0.98 (non-inverted!)
	for _i: int in range(25):
		wiz.update(PackedFloat32Array([0.01, 0.02, 0.98, 0.0, 0.0, 0.0]), dt)

	# Full forward + full right -> +1.0, +1.0
	wiz.update(PackedFloat32Array([0.01, -1.0, 1.0, 0.0, 0.0, 0.0]), dt)
	var fwd_t: float = wiz.preview_throttle
	var right_s: float = wiz.preview_steer
	# Full reverse + full left -> -1.0, -1.0
	wiz.update(PackedFloat32Array([0.01, 1.0, -1.0, 0.0, 0.0, 0.0]), dt)
	var rev_t: float = wiz.preview_throttle
	var left_s: float = wiz.preview_steer
	_expect(
		wiz.is_complete()
		and wiz.detected_throttle_axis == 1
		and wiz.detected_throttle_inverted
		and not wiz.detected_ratcheted_throttle
		and wiz.detected_steer_axis == 2
		and not wiz.detected_steer_inverted
		and absf(fwd_t - 1.0) < 0.001
		and absf(right_s - 1.0) < 0.001
		and absf(rev_t - (-1.0)) < 0.001
		and absf(left_s - (-1.0)) < 0.001,
		"Spring-centred inverted-Y gamepad auto-calibrates with ratcheted=false and inverted_y=true",
		"t_ax=%d t_inv=%s ratch=%s s_ax=%d fwd=(%.3f,%.3f) rev=(%.3f,%.3f)" % [
			wiz.detected_throttle_axis, str(wiz.detected_throttle_inverted), str(wiz.detected_ratcheted_throttle),
			wiz.detected_steer_axis, fwd_t, right_s, rev_t, left_s
		]
	)

	# Bonus check: Inverted ratcheted T12 (bottom rests at +0.94, push UP moves to -0.95)
	var wiz_ir = CalibrationWizardScript.new()
	wiz_ir.start("Jumper T12 HID", "guid-wiz-inv-ratch", 8)
	for _i: int in range(32):
		wiz_ir.update(PackedFloat32Array([0.0, 0.0, 0.94, 0.0, -1.0, 0.0, 0.0, 0.0]), dt)
	for i: int in range(36):
		var a: float = (float(i) / 35.0) * TAU
		wiz_ir.update(PackedFloat32Array([sin(a) * 0.95, 0.0, cos(a) * 0.95, 0.0, -1.0, 0.0, 0.0, 0.0]), dt)
	wiz_ir.update(PackedFloat32Array([0.0, 0.0, 0.94, 0.0, -1.0, 0.0, 0.0, 0.0]), dt)
	wiz_ir.confirm_step()
	for _i: int in range(25):
		wiz_ir.update(PackedFloat32Array([0.0, 0.0, -0.95, 0.0, -1.0, 0.0, 0.0, 0.0]), dt)
	for _i: int in range(25):
		wiz_ir.update(PackedFloat32Array([0.95, 0.0, 0.94, 0.0, -1.0, 0.0, 0.0, 0.0]), dt)
	wiz_ir.update(PackedFloat32Array([0.0, 0.0, 0.94, 0.0, -1.0, 0.0, 0.0, 0.0]), dt)
	var ir_idle: float = wiz_ir.preview_throttle
	wiz_ir.update(PackedFloat32Array([0.0, 0.0, -0.95, 0.0, -1.0, 0.0, 0.0, 0.0]), dt)
	var ir_full: float = wiz_ir.preview_throttle
	_expect(
		wiz_ir.is_complete()
		and wiz_ir.detected_throttle_axis == 2
		and wiz_ir.detected_throttle_inverted
		and wiz_ir.detected_ratcheted_throttle
		and ir_idle == 0.0
		and absf(ir_full - 1.0) < 0.001,
		"Inverted ratcheted T12 auto-detects both inversion and ratcheted bottom stop",
		"inv=%s ratch=%s idle=%.3f full=%.3f" % [
			str(wiz_ir.detected_throttle_inverted), str(wiz_ir.detected_ratcheted_throttle), ir_idle, ir_full
		]
	)


func _test_sound_synth_motor_and_sfx() -> void:
	print("\n[10] SoundSynth headless safety, RC motor hum, and all 13 procedural SFX")

	_expect(SoundSynthScript.is_headless(), "Detects headless display server cleanly")

	var synth = SoundSynthScript.new()
	# Exercise Node lifecycle hooks safely under headless
	root.add_child(synth)
	synth._process(1.0 / 60.0)

	# Idle motor should stay silent (zero peak)
	synth.update_motor(0.0, 15.5, 0.0, false)
	var idle_buf: PackedVector2Array = synth.generate_motor_samples(512)
	var idle_peak: float = _buffer_peak_and_validate(idle_buf)
	_expect(idle_buf.size() == 512 and idle_peak >= 0.0 and idle_peak < 0.0001, "Parked RC motor hum stays silent", "peak=%.6f" % idle_peak)

	# Driving motor hum generates gentle bounded samples in [-1, 1]
	synth.update_motor(11.5, 15.5, 0.85, true)
	# Warm up smoother slightly then inspect block
	var _warmup: PackedVector2Array = synth.generate_motor_samples(2048)
	var drive_buf: PackedVector2Array = synth.generate_motor_samples(1024)
	var drive_peak: float = _buffer_peak_and_validate(drive_buf)
	_expect(
		drive_peak > 0.01 and drive_peak <= 0.40,
		"Electric RC motor hum generates gentle, finite, bounded waveform",
		"peak=%.4f" % drive_peak
	)

	# Muted mode zeroes both motor and SFX output cleanly
	synth.set_muted(true)
	var muted_motor_peak: float = _buffer_peak_and_validate(synth.generate_motor_samples(512))
	synth.play_sfx("star_collect")
	var muted_sfx_peak: float = _buffer_peak_and_validate(synth.generate_sfx_samples(512))
	_expect(
		muted_motor_peak == 0.0 and muted_sfx_peak == 0.0,
		"Muted mode outputs exact silence for motor and SFX"
	)
	synth.set_muted(false)
	synth.clear_sfx()

	# Verify ALL 13 required SFX event names render finite audible waveforms in [-1, 1]
	var required_sfx: Array[String] = [
		"bumper_boing",
		"cone_boing",
		"star_collect",
		"checkpoint_ding",
		"lap_fanfare",
		"countdown_beep",
		"countdown_go",
		"turbo_whoosh",
		"bubble_pop",
		"confetti_pop",
		"magnet_hum",
		"lesson_complete",
		"ui_click",
	]
	var all_sfx_valid: bool = true
	var failed_sfx: Array[String] = []
	for kind: String in required_sfx:
		var buf: PackedVector2Array = synth.render_sfx_buffer(kind)
		var peak: float = _buffer_peak_and_validate(buf)
		if buf.is_empty() or peak < 0.02 or peak > 1.0:
			all_sfx_valid = false
			failed_sfx.append("%s(peak=%.4f)" % [kind, peak])
	_expect(
		all_sfx_valid and required_sfx.size() == 13,
		"All 13 kid-friendly procedural SFX render finite non-silent samples in [-1, 1]",
		"failed=%s" % str(failed_sfx)
	)

	# Polyphonic live SFX mixer & sim event consumer check (canonical + gameplay aliases)
	var consumed: int = synth.consume_sim_events([
		"star_collect",
		{"sfx": "bumper_boing"},
		{"kind": "bubble_pop"},
		{"type": "wall_bump"},
		{"type": "cone_hit"},
		"unknown_nonexistent_sfx",
	])
	var mix_buf: PackedVector2Array = synth.generate_sfx_samples(2048)
	var mix_peak: float = _buffer_peak_and_validate(mix_buf)
	_expect(
		consumed == 5 and not synth.play_sfx("invalid_sfx") and mix_peak > 0.05 and mix_peak <= 1.0,
		"Polyphonic SFX mixer and consume_sim_events() (with aliases) clamp safely inside [-1, 1]",
		"consumed=%d peak=%.4f" % [consumed, mix_peak]
	)

	synth.queue_free()


func _test_r1_keyboard_fallback_buttons_with_hid() -> void:
	print("\n[11] R1-QA-05 / R1-CC-08: Keyboard Space/C/R fallback while T12/gamepad owns Slot 0")

	var inp = T12InputScript.new()
	inp.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "guid-r1-kb-fb", 8)
	inp.auto_assign_slots(1)

	# Press W + SPACE + C + R while T12 owns Slot 0
	inp.set_virtual_key(KEY_W, true)
	inp.set_virtual_key(KEY_SPACE, true)
	inp.set_virtual_key(KEY_C, true)
	inp.set_virtual_key(KEY_R, true)
	var f1 = inp.poll_slot(0)
	_expect(
		absf(f1.throttle - 1.0) < 0.001
		and f1.powerup_pressed
		and f1.powerup_held
		and f1.camera_pressed
		and f1.reset_pressed,
		"Keyboard W + SPACE + C + R work on Slot 0 while T12 owns Slot 0",
		"thr=%.2f pwr=%s cam=%s rst=%s" % [f1.throttle, str(f1.powerup_pressed), str(f1.camera_pressed), str(f1.reset_pressed)]
	)

	# Next tick still held: rising edges must clear while powerup_held remains true
	var f2 = inp.poll_slot(0)
	_expect(
		not f2.powerup_pressed
		and f2.powerup_held
		and not f2.camera_pressed
		and not f2.reset_pressed,
		"Holding keyboard SPACE/C/R does not re-trigger rising edges"
	)

	# Independence from HID button edge states:
	# While KEY_SPACE/C/R are STILL held, press T12 HID buttons (btn 0 pwr, btn 1 cam, btn 2 rst)
	inp.set_virtual_button(0, 0, true)
	inp.set_virtual_button(0, 1, true)
	inp.set_virtual_button(0, 2, true)
	var f3 = inp.poll_slot(0)
	_expect(
		f3.powerup_pressed and f3.powerup_held and f3.camera_pressed and f3.reset_pressed,
		"HID buttons still fire rising edges while keyboard SPACE/C/R are held"
	)

	# Reverse direction: keep HID buttons held, release and re-press keyboard SPACE/C/R
	inp.set_virtual_key(KEY_SPACE, false)
	inp.set_virtual_key(KEY_C, false)
	inp.set_virtual_key(KEY_R, false)
	var f4 = inp.poll_slot(0)
	inp.set_virtual_key(KEY_SPACE, true)
	inp.set_virtual_key(KEY_C, true)
	inp.set_virtual_key(KEY_R, true)
	var f5 = inp.poll_slot(0)
	_expect(
		not f4.powerup_pressed
		and f4.powerup_held
		and f5.powerup_pressed
		and f5.camera_pressed
		and f5.reset_pressed,
		"Keyboard fallback SPACE/C/R fire rising edges independently while HID buttons are held"
	)


func _test_r1_hotplug_and_aux_ch5_priming() -> void:
	print("\n[12] R1-QA-06 / R1-CC-17: T12 hotplug bind & Aux Ch5 governor priming")

	# Case A: Slot 0 starts on KEYBOARD_P1 (e.g. Lesson 1 at 25% Turtle).
	# Plug in T12 with Ch5 unconfigured at 0.0 (which decodes to 1 = 45% Cruiser).
	var inp = T12InputScript.new()
	_expect(inp.get_slot(0).preset == T12InputScript.Preset.KEYBOARD_P1, "Default Slot 0 starts on KEYBOARD_P1")

	inp.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "guid-r1-hotplug", 8)
	inp.set_virtual_axis(0, 4, 0.0) # Ch5 resting at centre (would decode to Cruiser if unprimed)
	var bound_ok: bool = inp.try_hotplug_bind_primary(0)
	inp.set_virtual_axis(0, 2, 0.85) # Push T12 throttle
	var f_after_bind = inp.poll_slot(0)
	_expect(
		bound_ok
		and inp.get_slot(0).preset == T12InputScript.Preset.T12_TWIN_STICK
		and inp.get_slot(0).device_id == 0
		and f_after_bind.governor_direct == -1
		and f_after_bind.throttle > 0.5,
		"try_hotplug_bind_primary() binds over KEYBOARD_P1, reads throttle, and primes Ch5 (no governor hijack)",
		"ok=%s gov=%d thr=%.2f" % [str(bound_ok), f_after_bind.governor_direct, f_after_bind.throttle]
	)

	# Keyboard fallback remains active right after hotplug bind
	inp.set_virtual_axis(0, 2, 0.0)
	inp.set_virtual_key(KEY_SPACE, true)
	var f_kb = inp.poll_slot(0)
	inp.clear_virtual_keys()
	_expect(f_kb.powerup_pressed, "Keyboard fallback remains preserved after try_hotplug_bind_primary()")

	# Second controller plugging in must NOT steal Slot 0 from active T12
	inp.register_virtual_joypad(1, "Xbox Wireless Controller", "guid-r1-xbox2", 6)
	var steal_attempt: bool = inp.try_hotplug_bind_primary(1)
	_expect(
		not steal_attempt and inp.get_slot(0).device_id == 0,
		"try_hotplug_bind_primary() does not steal Slot 0 from an already bound HID controller"
	)

	# Case B: Unplug & replug T12 mid-lesson with Ch5 at +1.0 (70% Club) -> must NOT override Turtle!
	inp.unregister_virtual_joypad(0)
	var _disc = inp.poll_slot(0)
	# Register with Ch5 already high before poll (simulate real hardware reporting current switch state)
	var vj = inp.register_virtual_joypad(3, "RadioMaster T12 EdgeTX", "guid-r1-hotplug", 8)
	# On reconnect _register_detected_device already primed Ch5 at 0.0 (mapped 1).
	var f_reconn_unmoved = inp.poll_slot(0)
	_expect(
		f_reconn_unmoved.connected and f_reconn_unmoved.device_id == 3 and f_reconn_unmoved.governor_direct == -1,
		"Replugging T12 mid-lesson primes last_aux_gov so unmoved Ch5 never overrides 25% Turtle",
		"gov=%d" % f_reconn_unmoved.governor_direct
	)

	# Case C: Moving Ch5 physically after reconnect DOES emit the new governor level
	inp.set_virtual_axis(3, 4, 1.0)
	var f_ch5_moved = inp.poll_slot(0)
	_expect(
		f_ch5_moved.governor_direct == 2,
		"Physically moving Ch5 after reconnect emits governor_direct=2 cleanly",
		"gov=%d" % f_ch5_moved.governor_direct
	)

	# Case D: set_slot_profile() after calibration primes last_aux_gov from current Ch5 (+1.0 -> 2)
	var cal_prof = T12InputScript.T12Profile.make_preset(
		T12InputScript.Preset.T12_TWIN_STICK,
		"RadioMaster T12 EdgeTX",
		"guid-r1-hotplug"
	)
	inp.set_slot_profile(0, cal_prof)
	var f_post_cal = inp.poll_slot(0)
	_expect(
		f_post_cal.governor_direct == -1 and vj != null,
		"set_slot_profile() primes last_aux_gov so calibration save never hijacks Lesson 1 governor",
		"gov=%d" % f_post_cal.governor_direct
	)

	# Case E: try_hotplug_bind_primary() also binds cleanly over TOUCH_TWIN_STICK
	var touch_inp = T12InputScript.new()
	touch_inp.assign_slot(0, T12InputScript.Preset.TOUCH_TWIN_STICK, -1)
	touch_inp.register_virtual_joypad(0, "Jumper T12 HID", "guid-r1-touch-swap", 8)
	var bound_from_touch: bool = touch_inp.try_hotplug_bind_primary(0)
	var f_touch_swap = touch_inp.poll_slot(0)
	_expect(
		bound_from_touch
		and touch_inp.get_slot(0).preset == T12InputScript.Preset.T12_TWIN_STICK
		and f_touch_swap.governor_direct == -1,
		"try_hotplug_bind_primary() binds cleanly over TOUCH_TWIN_STICK with Ch5 primed"
	)


func _test_r1_calibration_wizard_hardening() -> void:
	print("\n[13] R1-QA-07 / R1-CC-09: CalibrationWizard step baselines, Skip, and collision clearing")
	var dt: float = 1.0 / 60.0

	# Subtest A: Flipping Aux Ch5 & leaving ratcheted throttle displaced during Step 2 cannot hijack Step 3/3b
	var wiz = CalibrationWizardScript.new()
	wiz.start("RadioMaster T12 EdgeTX", "guid-r1-cal-base", 8)
	# Step 0 HANDS_OFF: Ch3 ratcheted at -0.94, Ch5 at -1.0
	for _i: int in range(32):
		wiz.update(PackedFloat32Array([0.0, 0.0, -0.94, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	# Step 1 STIR_CIRCLES: stir Ch1 & Ch3, flip Aux Ch5 to +1.0, and leave ratcheted Ch3 parked mid-travel (0.0)
	for i: int in range(36):
		var a: float = (float(i) / 35.0) * TAU
		wiz.update(PackedFloat32Array([sin(a) * 0.95, 0.0, cos(a) * 0.96, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	# Leave Ch5 at +1.0 (delta +2.0 from Step 0!) and Ch3 displaced at 0.0 (delta +0.94 from Step 0!)
	wiz.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	wiz.confirm_step()
	# Sit stationary for 0.6 s -> must NOT hijack ASSIGN_THROTTLE!
	for _i: int in range(36):
		wiz.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	var no_hijack_thr: bool = (wiz.step == CalibrationWizardScript.Step.ASSIGN_THROTTLE and wiz.detected_throttle_axis == -1)

	# Now push Ch3 UP from 0.0 to +0.95 -> detects Ch3 and STILL classifies ratcheted from Step 0 rest_values
	for _i: int in range(25):
		wiz.update(PackedFloat32Array([0.0, 0.0, 0.95, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	var thr_ok: bool = (
		wiz.step == CalibrationWizardScript.Step.ASSIGN_STEER
		and wiz.detected_throttle_axis == 2
		and not wiz.detected_throttle_inverted
		and wiz.detected_ratcheted_throttle
	)

	# Sit stationary in ASSIGN_STEER with Ch5 STILL at +1.0 for 0.6 s -> must NOT hijack ASSIGN_STEER!
	for _i: int in range(36):
		wiz.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	var no_hijack_str: bool = (wiz.step == CalibrationWizardScript.Step.ASSIGN_STEER and wiz.detected_steer_axis == -1)

	# Push Ch1 RIGHT (+0.92) -> completes cleanly
	for _i: int in range(25):
		wiz.update(PackedFloat32Array([0.92, 0.0, 0.0, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	_expect(
		no_hijack_thr and thr_ok and no_hijack_str and wiz.is_complete() and wiz.detected_steer_axis == 0,
		"Fresh per-step baselines prevent flipped Aux Ch5 and displaced ratcheted throttle from hijacking Step 3/3b",
		"no_ht=%s thr_ok=%s no_hs=%s done=%s s_ax=%d" % [
			str(no_hijack_thr), str(thr_ok), str(no_hijack_str), str(wiz.is_complete()), wiz.detected_steer_axis
		]
	)

	# Subtest B: Skipping calibration advances cleanly to Step.TEST_DRIVE with valid built_profile
	var wiz_skip1 = CalibrationWizardScript.new()
	wiz_skip1.start("RadioMaster T12 EdgeTX", "guid-r1-skip1", 8)
	var ready_flag: Array[bool] = [false]
	wiz_skip1.calibration_ready.connect(func(_p) -> void: ready_flag[0] = true)
	var skip_prof = wiz_skip1.skip_to_defaults()
	_expect(
		wiz_skip1.step == CalibrationWizardScript.Step.TEST_DRIVE
		and wiz_skip1.is_complete()
		and wiz_skip1.built_profile != null
		and skip_prof == wiz_skip1.built_profile
		and ready_flag[0],
		"skip_to_defaults() advances cleanly from HANDS_OFF to Step.TEST_DRIVE with valid built_profile",
		"step=%d complete=%s fired=%s" % [int(wiz_skip1.step), str(wiz_skip1.is_complete()), str(ready_flag[0])]
	)

	var wiz_skip2 = CalibrationWizardScript.new()
	wiz_skip2.start("Xbox Wireless Controller", "guid-r1-skip2", 6)
	var force_ok: bool = wiz_skip2.confirm_step(true)
	_expect(
		force_ok
		and wiz_skip2.step == CalibrationWizardScript.Step.TEST_DRIVE
		and wiz_skip2.is_complete()
		and wiz_skip2.built_profile != null,
		"confirm_step(true) on Skip from HANDS_OFF advances cleanly to Step.TEST_DRIVE"
	)

	var wiz_skip3 = CalibrationWizardScript.new()
	wiz_skip3.start("RadioMaster T12 EdgeTX", "guid-r1-skip3", 8)
	wiz_skip3.step = CalibrationWizardScript.Step.ASSIGN_STEER
	wiz_skip3.detected_throttle_axis = 0  # collides with default steer axis 0
	var skip_prof3 = wiz_skip3.skip_to_test_drive()
	_expect(
		wiz_skip3.step == CalibrationWizardScript.Step.TEST_DRIVE
		and wiz_skip3.is_complete()
		and skip_prof3.throttle_axis.axis_index == 0
		and skip_prof3.steer_axis.axis_index != 0,
		"Partial skip from ASSIGN_STEER advances to TEST_DRIVE without throttle/steer axis collision"
	)

	# Subtest C: apply_to_profile() clears ALL colliding secondary axes (aux_gov, aux_pwr, rev, aux_rst, aux_cam)
	var wiz_col = CalibrationWizardScript.new()
	wiz_col.start("RadioMaster T12 EdgeTX", "guid-r1-col", 8)
	wiz_col.detected_throttle_axis = 5  # collides with aux_powerup_axis (5)
	wiz_col.detected_steer_axis = 6     # collides with reverse_axis_index (6)
	var p_col1 = wiz_col.apply_to_profile()
	_expect(
		p_col1.aux_powerup_axis == -1
		and p_col1.reverse_axis_index == -1
		and p_col1.aux_governor_axis == 4
		and p_col1.aux_reset_axis == 7,
		"apply_to_profile() clears colliding aux_powerup_axis(5) and reverse_axis_index(6) while preserving non-colliding aux axes",
		"pwr=%d rev=%d gov=%d rst=%d" % [p_col1.aux_powerup_axis, p_col1.reverse_axis_index, p_col1.aux_governor_axis, p_col1.aux_reset_axis]
	)

	var custom_target = T12InputScript.T12Profile.make_preset(
		T12InputScript.Preset.T12_TWIN_STICK,
		"RadioMaster T12 EdgeTX",
		"guid-r1-col2"
	)
	custom_target.aux_camera_axis = 4
	wiz_col.detected_throttle_axis = 7  # collides with aux_reset_axis (7)
	wiz_col.detected_steer_axis = 4     # collides with aux_governor_axis (4) AND aux_camera_axis (4)
	var p_col2 = wiz_col.apply_to_profile(custom_target)
	_expect(
		p_col2.aux_reset_axis == -1
		and p_col2.aux_governor_axis == -1
		and p_col2.aux_camera_axis == -1,
		"apply_to_profile() clears colliding aux_reset_axis(7), aux_governor_axis(4), and aux_camera_axis(4)"
	)

	# Subtest D: Generic HID RC transmitter ("STM32 Joystick") gets alt_steer=-1 & use_gamepad_triggers=false
	var wiz_stm = CalibrationWizardScript.new()
	wiz_stm.start("STM32 Joystick", "guid-stm32-hid", 8)
	for _i: int in range(32):
		wiz_stm.update(PackedFloat32Array([-0.95, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0]), dt)
	for i: int in range(36):
		var a: float = (float(i) / 35.0) * TAU
		wiz_stm.update(PackedFloat32Array([cos(a) * 0.95, sin(a) * 0.95, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0]), dt)
	wiz_stm.update(PackedFloat32Array([-0.95, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0]), dt)
	wiz_stm.confirm_step()
	# Assign axis 0 as throttle, axis 1 as steer
	for _i: int in range(25):
		wiz_stm.update(PackedFloat32Array([0.95, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0]), dt)
	for _i: int in range(25):
		wiz_stm.update(PackedFloat32Array([-0.95, 0.95, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0]), dt)
	var stm_prof = wiz_stm.apply_to_profile()

	# Poll STM32 Joystick with throttle at idle (-0.95) and resting Aux switches on axes 4/5 (+1.0, 0.0)
	var stm_inp = T12InputScript.new()
	stm_inp.allow_p1_keyboard_fallback = false
	stm_inp.register_virtual_joypad(0, "STM32 Joystick", "guid-stm32-hid", 8)
	stm_inp.assign_slot(0, stm_prof.preset, 0, stm_prof, true)
	stm_inp.set_virtual_axes(0, PackedFloat32Array([-0.95, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0]))
	var stm_idle = stm_inp.poll_slot(0)
	# Push throttle (axis 0) full up -> must throttle +1.0 and steer 0.0 (no alt_steer collision!)
	stm_inp.set_virtual_axes(0, PackedFloat32Array([0.95, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0]))
	var stm_fwd = stm_inp.poll_slot(0)
	_expect(
		stm_prof.alt_steer_axis_index == -1
		and not stm_prof.use_gamepad_triggers
		and stm_idle.throttle == 0.0
		and stm_idle.steer == 0.0
		and absf(stm_fwd.throttle - 1.0) < 0.001
		and stm_fwd.steer == 0.0,
		"Generic 'STM32 Joystick' clears alt_steer & gamepad triggers (zero phantom trigger throttle or duplicate steer)",
		"alt=%d trig=%s idle=(%.2f,%.2f) fwd=(%.2f,%.2f)" % [
			stm_prof.alt_steer_axis_index, str(stm_prof.use_gamepad_triggers),
			stm_idle.throttle, stm_idle.steer, stm_fwd.throttle, stm_fwd.steer
		]
	)


func _test_r1_sound_synth_shutdown_and_arpeggio_smoothness() -> void:
	print("\n[14] R1-QA-12 / R1-CC-18: SoundSynth shutdown() lifecycle & click-free arpeggios")

	var synth = SoundSynthScript.new()
	root.add_child(synth)
	synth.play_sfx("star_collect")
	synth.update_motor(10.0, 15.5, 0.8, false)
	synth.shutdown()
	# Idempotent second shutdown and safe _process() after shutdown
	synth.shutdown()
	synth._process(1.0 / 60.0)
	_expect(
		synth._shutdown
		and not synth._audio_active
		and synth.get_active_voice_count() == 0
		and synth._motor_player == null
		and synth._sfx_player == null
		and synth._motor_playback == null
		and synth._sfx_playback == null,
		"SoundSynth.shutdown() cleans players/playbacks, stops voices, and is safely idempotent"
	)

	# Verify click-free smooth note boundaries on all multi-note arpeggios
	var boundary_specs: Dictionary = {
		"star_collect": [0.09, 0.18],
		"checkpoint_ding": [0.11],
		"lap_fanfare": [0.13, 0.26, 0.39],
		"lesson_complete": [0.13, 0.26, 0.39, 0.52],
		"confetti_pop": [0.16],
	}
	var max_boundary_jump: float = 0.0
	var worst_spec: String = ""
	var all_audible: bool = true
	for kind: String in boundary_specs.keys():
		var buf: PackedVector2Array = synth.render_sfx_buffer(kind)
		var peak: float = _buffer_peak_and_validate(buf)
		if peak < 0.05 or peak > 1.0:
			all_audible = false
		var times: Array = boundary_specs[kind] as Array
		for bt: float in times:
			var center_idx: int = int(round(bt * SoundSynthScript.MIX_RATE))
			for k: int in range(maxi(center_idx - 2, 1), mini(center_idx + 3, buf.size())):
				var jump: float = absf(buf[k].x - buf[k - 1].x)
				if jump > max_boundary_jump:
					max_boundary_jump = jump
					worst_spec = "%s@%.2fs(%.4f)" % [kind, bt, jump]

	_expect(
		all_audible and max_boundary_jump < 0.03,
		"Arpeggio SFX note boundaries fade smoothly without clicks (max step jump < 0.03)",
		"max_jump=%.5f worst=%s audible=%s" % [max_boundary_jump, worst_spec, str(all_audible)]
	)

	root.remove_child(synth)
	synth.free()


func _test_r2_touch_kb_fallback_and_hotplug() -> void:
	print("\n[15] R2-CC-06 / R2-CC-07: Touch + Keyboard fallback & Disconnected Slot 0 hotplug")

	# R2-CC-06: Slot 0 on TOUCH_TWIN_STICK keeps WASD/Arrows/Space/C/R/1-4/G active alongside touch gimbals
	var inp = T12InputScript.new()
	inp.use_virtual_devices = true
	inp.assign_slot(0, T12InputScript.Preset.TOUCH_TWIN_STICK, -1)

	# Touch idle + Keyboard W/D/Space/C/R/3 pressed -> all active on Slot 0
	inp.set_touch_state(false, 0.0, false, 0.0)
	inp.set_virtual_key(KEY_W, true)
	inp.set_virtual_key(KEY_D, true)
	inp.set_virtual_key(KEY_SPACE, true)
	inp.set_virtual_key(KEY_C, true)
	inp.set_virtual_key(KEY_R, true)
	inp.set_virtual_key(KEY_3, true)
	var f_kb1 = inp.poll_slot(0)
	var f_kb2 = inp.poll_slot(0)  # Held next tick: edges must not re-fire
	inp.clear_virtual_keys()
	inp.set_virtual_key(KEY_UP, true)
	inp.set_virtual_key(KEY_LEFT, true)
	inp.set_virtual_key(KEY_G, true)
	var f_kb3 = inp.poll_slot(0)
	inp.clear_virtual_keys()
	_expect(
		absf(f_kb1.throttle - 1.0) < 0.001
		and absf(f_kb1.steer - 1.0) < 0.001
		and f_kb1.powerup_pressed
		and f_kb1.powerup_held
		and f_kb1.camera_pressed
		and f_kb1.reset_pressed
		and f_kb1.governor_direct == 2
		and not f_kb2.powerup_pressed
		and not f_kb2.camera_pressed
		and not f_kb2.reset_pressed
		and absf(f_kb3.throttle - 1.0) < 0.001
		and absf(f_kb3.steer - (-1.0)) < 0.001
		and f_kb3.governor_cycle,
		"TOUCH_TWIN_STICK Slot 0 merges WASD/Arrows/Space/C/R/1-4/G keyboard fallback (R2-CC-06)",
		"t=%.2f s=%.2f pwr=%s cam=%s rst=%s g=%d cyc=%s" % [
			f_kb1.throttle, f_kb1.steer, str(f_kb1.powerup_pressed), str(f_kb1.camera_pressed),
			str(f_kb1.reset_pressed), f_kb1.governor_direct, str(f_kb3.governor_cycle)
		]
	)

	# Touch gimbals still work when active, and Slot 0 must NOT bleed Keyboard P1 if Slot 1 owns KEYBOARD_P1
	inp.set_touch_state(true, 0.9, true, -0.8)
	var f_touch = inp.poll_slot(0)
	inp.set_touch_state(false, 0.0, false, 0.0)
	inp.assign_slot(1, T12InputScript.Preset.KEYBOARD_P1, -1)
	inp.set_virtual_key(KEY_W, true)
	inp.set_virtual_key(KEY_SPACE, true)
	var f_s0_2p = inp.poll_slot(0)
	var f_s1_2p = inp.poll_slot(1)
	inp.clear_virtual_keys()
	_expect(
		f_touch.source_label == "TOUCH RC"
		and f_touch.throttle > 0.5
		and f_s0_2p.throttle == 0.0
		and not f_s0_2p.powerup_pressed
		and absf(f_s1_2p.throttle - 1.0) < 0.001
		and f_s1_2p.powerup_pressed,
		"TOUCH_TWIN_STICK preserves touch input and avoids Keyboard P1 bleed when Slot 1 owns KEYBOARD_P1"
	)

	# R2-CC-07: try_hotplug_bind_primary() replaces a disconnected Slot 0 HID (device_id < 0) with a different controller
	var hp = T12InputScript.new()
	hp.register_virtual_joypad(0, "RadioMaster T12 EdgeTX", "guid-r2-t12-a", 8)
	hp.auto_assign_slots(1)
	hp.unregister_virtual_joypad(0)
	var slot0_disc = hp.get_slot(0)
	var was_disconnected_hid: bool = (
		slot0_disc.preset == T12InputScript.Preset.T12_TWIN_STICK
		and slot0_disc.device_id == -1
	)
	# Plug in a DIFFERENT replacement controller (gamepad, different GUID -> won't match disconnected_profile_key)
	hp.register_virtual_joypad(1, "Xbox Wireless Controller", "guid-r2-xbox-b", 6)
	var bound_replacement: bool = hp.try_hotplug_bind_primary(1)
	hp.set_virtual_axis(1, JOY_AXIS_LEFT_Y, -1.0)
	var f_rep = hp.poll_slot(0)
	_expect(
		was_disconnected_hid
		and bound_replacement
		and hp.get_slot(0).preset == T12InputScript.Preset.STANDARD_GAMEPAD
		and hp.get_slot(0).device_id == 1
		and f_rep.connected
		and absf(f_rep.throttle - 1.0) < 0.001,
		"try_hotplug_bind_primary() binds replacement controller into disconnected Slot 0 HID (R2-CC-07)",
		"disc=%s ok=%s preset=%d dev=%d thr=%.2f" % [
			str(was_disconnected_hid), str(bound_replacement), hp.get_slot(0).preset, hp.get_slot(0).device_id, f_rep.throttle
		]
	)

	# Also binds cleanly over Preset.NONE, and still refuses to steal a device already assigned to Slot 1
	hp.register_virtual_joypad(2, "Jumper T12 HID", "guid-r2-t12-c", 8)
	hp.assign_slot(1, T12InputScript.Preset.T12_TWIN_STICK, 2)
	hp.unassign_slot(0)
	var steal_s1: bool = hp.try_hotplug_bind_primary(2)
	hp.register_virtual_joypad(3, "Jumper T12 HID", "guid-r2-t12-d", 8)
	var bind_over_none: bool = hp.try_hotplug_bind_primary(3)
	_expect(
		not steal_s1
		and bind_over_none
		and hp.get_slot(0).device_id == 3
		and hp.get_slot(1).device_id == 2,
		"try_hotplug_bind_primary() binds over Preset.NONE without stealing another slot's controller"
	)


func _test_r2_calibration_wizard_stick_release_and_ratchet() -> void:
	print("\n[16] R2-CC-04: CalibrationWizard stick-release, auto_advance_stir & ratcheted-high fixes")
	var dt: float = 1.0 / 60.0

	# (a) Slight left-stick X (Rudder, axis 3) tilt (+0.50) during Step 3 released to centre on entering Step 3b
	var wiz_a = CalibrationWizardScript.new()
	wiz_a.start("RadioMaster T12 EdgeTX", "guid-r2-cal-a", 8)
	for _i: int in range(32):
		wiz_a.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	for i: int in range(36):
		var a: float = (float(i) / 35.0) * TAU
		wiz_a.update(PackedFloat32Array([sin(a) * 0.95, 0.0, cos(a) * 0.95, sin(a) * 0.95, -1.0, -1.0, 0.0, 0.0]), dt)
	wiz_a.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	wiz_a.confirm_step()
	# Push throttle (axis 2) UP to +0.95 while inadvertently tilting Rudder (axis 3) to +0.55
	for _i: int in range(25):
		wiz_a.update(PackedFloat32Array([0.0, 0.0, 0.95, 0.55, -1.0, -1.0, 0.0, 0.0]), dt)
	var entered_steer: bool = (
		wiz_a.step == CalibrationWizardScript.Step.ASSIGN_STEER
		and wiz_a.detected_throttle_axis == 2
		and not wiz_a.detected_throttle_inverted
	)
	# Release left stick back to centre rest (0.0) and hold hands off for 0.6 s -> MUST NOT register axis 3 inverted!
	for _i: int in range(36):
		wiz_a.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	var no_release_hijack: bool = (
		wiz_a.step == CalibrationWizardScript.Step.ASSIGN_STEER
		and wiz_a.detected_steer_axis == -1
	)
	# Now push right stick X (axis 0) RIGHT (+0.92) -> registers cleanly
	for _i: int in range(25):
		wiz_a.update(PackedFloat32Array([0.92, 0.0, 0.0, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	_expect(
		entered_steer
		and no_release_hijack
		and wiz_a.is_complete()
		and wiz_a.detected_steer_axis == 0
		and not wiz_a.detected_steer_inverted,
		"Releasing tilted Rudder stick back to centre in Step 3b never registers as inverted steer (R2-CC-04a)",
		"ent=%s no_hij=%s done=%s s_ax=%d s_inv=%s" % [
			str(entered_steer), str(no_release_hijack), str(wiz_a.is_complete()),
			wiz_a.detected_steer_axis, str(wiz_a.detected_steer_inverted)
		]
	)

	# (b) auto_advance_stir = true exits Step 1 while sticks are deflected at extremes; releasing never registers inverted!
	var wiz_b = CalibrationWizardScript.new()
	wiz_b.start("Xbox Wireless Controller", "guid-r2-cal-b", 6)
	wiz_b.auto_advance_stir = true
	for _i: int in range(32):
		wiz_b.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0]), dt)
	# Sweep min/max then hold sticks deflected at extremes until auto_advance_stir fires
	wiz_b.update(PackedFloat32Array([-0.95, -0.95, -0.95, 0.0, 0.0, 0.0]), dt)
	for _i: int in range(35):
		if wiz_b.step == CalibrationWizardScript.Step.ASSIGN_THROTTLE:
			break
		wiz_b.update(PackedFloat32Array([0.95, 0.95, 0.95, 0.0, 0.0, 0.0]), dt)
	var auto_advanced: bool = (wiz_b.step == CalibrationWizardScript.Step.ASSIGN_THROTTLE)
	# Release deflected sticks back to rest (0.0) and wait 0.6 s -> MUST NOT trigger inverted throttle!
	for _i: int in range(36):
		wiz_b.update(PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0]), dt)
	var no_auto_hijack: bool = (
		wiz_b.step == CalibrationWizardScript.Step.ASSIGN_THROTTLE
		and wiz_b.detected_throttle_axis == -1
	)
	# Push Left Stick Y (axis 1) UP (-0.95 inverted) -> registers cleanly
	for _i: int in range(25):
		wiz_b.update(PackedFloat32Array([0.0, -0.95, 0.0, 0.0, 0.0, 0.0]), dt)
	_expect(
		auto_advanced
		and no_auto_hijack
		and wiz_b.step == CalibrationWizardScript.Step.ASSIGN_STEER
		and wiz_b.detected_throttle_axis == 1
		and wiz_b.detected_throttle_inverted,
		"auto_advance_stir exiting Step 1 while sticks are deflected never hijacks Step 3 on release (R2-CC-04b)",
		"auto=%s no_hij=%s step=%d t_ax=%d t_inv=%s" % [
			str(auto_advanced), str(no_auto_hijack), int(wiz_b.step),
			wiz_b.detected_throttle_axis, str(wiz_b.detected_throttle_inverted)
		]
	)

	# (c1) Ratcheted throttle left partially high (+0.70) after Step 1: pushing UP to +0.96 registers non-inverted ratcheted!
	var wiz_c1 = CalibrationWizardScript.new()
	wiz_c1.start("RadioMaster T12 EdgeTX", "guid-r2-cal-c1", 8)
	for _i: int in range(32):
		wiz_c1.update(PackedFloat32Array([0.0, 0.0, -0.94, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	for i: int in range(36):
		var a: float = (float(i) / 35.0) * TAU
		wiz_c1.update(PackedFloat32Array([sin(a) * 0.95, 0.0, cos(a) * 0.96, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	# Stop with ratcheted Ch3 left high at +0.70 (and Aux Ch5 flipped at +1.0)
	wiz_c1.update(PackedFloat32Array([0.0, 0.0, 0.70, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	wiz_c1.confirm_step()
	# Sit stationary at +0.70 for 0.6 s -> must NOT trigger yet
	for _i: int in range(36):
		wiz_c1.update(PackedFloat32Array([0.0, 0.0, 0.70, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	var c1_wait_ok: bool = (wiz_c1.step == CalibrationWizardScript.Step.ASSIGN_THROTTLE)
	# Push Ch3 UP from +0.70 to +0.96 -> moves toward opposite pole and registers non-inverted ratcheted!
	for _i: int in range(25):
		wiz_c1.update(PackedFloat32Array([0.0, 0.0, 0.96, 0.0, 1.0, -1.0, 0.0, 0.0]), dt)
	_expect(
		c1_wait_ok
		and wiz_c1.step == CalibrationWizardScript.Step.ASSIGN_STEER
		and wiz_c1.detected_throttle_axis == 2
		and not wiz_c1.detected_throttle_inverted
		and wiz_c1.detected_ratcheted_throttle,
		"Ratcheted throttle left high (+0.70) after Step 1 registers UP push (+0.96) cleanly (R2-CC-04c1)",
		"wait=%s step=%d ax=%d inv=%s ratch=%s" % [
			str(c1_wait_ok), int(wiz_c1.step), wiz_c1.detected_throttle_axis,
			str(wiz_c1.detected_throttle_inverted), str(wiz_c1.detected_ratcheted_throttle)
		]
	)

	# (c2) Ratcheted throttle left high (+0.70) after Step 1: pulling DOWN to -0.94 resets baseline without inverted hijack, then UP registers cleanly!
	var wiz_c2 = CalibrationWizardScript.new()
	wiz_c2.start("RadioMaster T12 EdgeTX", "guid-r2-cal-c2", 8)
	for _i: int in range(32):
		wiz_c2.update(PackedFloat32Array([0.0, 0.0, -0.94, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	for i: int in range(36):
		var a: float = (float(i) / 35.0) * TAU
		wiz_c2.update(PackedFloat32Array([sin(a) * 0.95, 0.0, cos(a) * 0.96, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	wiz_c2.update(PackedFloat32Array([0.0, 0.0, 0.70, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	wiz_c2.confirm_step()
	# Pull Ch3 DOWN to bottom rest (-0.94) and pause 0.6 s -> MUST NOT register inverted!
	for _i: int in range(36):
		wiz_c2.update(PackedFloat32Array([0.0, 0.0, -0.94, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	var c2_no_inv: bool = (
		wiz_c2.step == CalibrationWizardScript.Step.ASSIGN_THROTTLE
		and wiz_c2.detected_throttle_axis == -1
	)
	# Now push Ch3 UP to +0.95 -> registers non-inverted ratcheted!
	for _i: int in range(25):
		wiz_c2.update(PackedFloat32Array([0.0, 0.0, 0.95, 0.0, -1.0, -1.0, 0.0, 0.0]), dt)
	_expect(
		c2_no_inv
		and wiz_c2.step == CalibrationWizardScript.Step.ASSIGN_STEER
		and wiz_c2.detected_throttle_axis == 2
		and not wiz_c2.detected_throttle_inverted
		and wiz_c2.detected_ratcheted_throttle,
		"Lowering left-high ratcheted throttle to bottom never triggers inverted; subsequent UP registers ratcheted (R2-CC-04c2)",
		"no_inv=%s step=%d ax=%d inv=%s ratch=%s" % [
			str(c2_no_inv), int(wiz_c2.step), wiz_c2.detected_throttle_axis,
			str(wiz_c2.detected_throttle_inverted), str(wiz_c2.detected_ratcheted_throttle)
		]
	)


func _test_mt12_surface_pistol_grip_calibration_and_preset() -> void:
	print("\n[17] RadioMaster MT12 surface pistol-grip preset & spring-centred reverse calibration")
	var dt: float = 1.0 / 60.0

	# (a) Default preset for EdgeTX Radiomaster MT12 Joystick maps Ch1 wheel (axis 0) + Ch2 spring trigger (axis 1)
	var mt12_name: String = "EdgeTX Radiomaster MT12 Joystick"
	_expect(
		T12InputScript.is_rc_transmitter_name(mt12_name)
		and T12InputScript.is_surface_rc_transmitter_name(mt12_name)
		and not T12InputScript.is_surface_rc_transmitter_name("RadioMaster T12 EdgeTX"),
		"Surface RC detection identifies RadioMaster MT12 without affecting twin-stick T12"
	)

	var inp = T12InputScript.new()
	inp.allow_p1_keyboard_fallback = false
	inp.register_virtual_joypad(0, mt12_name, "0300d5d809120000544f000011010000", 8)
	inp.auto_assign_slots(1)
	# Pull trigger -> +1.0 (forward), push trigger forward -> -1.0 (reverse)
	inp.set_virtual_axes(0, PackedFloat32Array([0.0, 1.0, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]))
	var f_fwd = inp.poll_slot(0)
	inp.set_virtual_axes(0, PackedFloat32Array([0.0, -1.0, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]))
	var f_rev = inp.poll_slot(0)
	_expect(
		absf(f_fwd.throttle - 1.0) < 0.001
		and absf(f_rev.throttle - (-1.0)) < 0.001
		and not inp.get_slot(0).profile.ratcheted_throttle,
		"MT12 default preset supports Ch2 spring-centred forward (+1.0) AND reverse (-1.0) out of the box",
		"fwd=%.3f rev=%.3f ratch=%s" % [f_fwd.throttle, f_rev.throttle, str(inp.get_slot(0).profile.ratcheted_throttle)]
	)

	# (b) CalibrationWizard regression: MT12 rests near 0.0; user ONLY pulls trigger (+0.985) in Step 2 (never pushes reverse).
	# Must NOT misclassify as ratcheted, and MUST mirror reverse span so pushing forward (-1.0) reverses smoothly!
	var wiz = CalibrationWizardScript.new()
	wiz.start(mt12_name, "0300d5d809120000544f000011010000", 8)
	# Step 0 HANDS_OFF: Ch1=-0.004, Ch2=-0.021, Ch3/4/7/8=-1.0
	for _i: int in range(32):
		wiz.update(PackedFloat32Array([-0.004, -0.021, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	# Step 1 STIR_CIRCLES: turn wheel full L/R [-0.999, +0.993], pull trigger only to +0.985 (never pushed negative!)
	wiz.update(PackedFloat32Array([-0.999, -0.021, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	wiz.update(PackedFloat32Array([0.993, 0.985, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	wiz.update(PackedFloat32Array([-0.004, -0.021, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	wiz.confirm_step()
	# Step 2 ASSIGN_THROTTLE: pull trigger (+0.985)
	for _i: int in range(25):
		wiz.update(PackedFloat32Array([-0.004, 0.985, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	# Step 3 ASSIGN_STEER: turn wheel right (+0.993)
	for _i: int in range(25):
		wiz.update(PackedFloat32Array([0.993, -0.021, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)

	# Step 4 TEST_DRIVE: push trigger forward halfway (-0.51) and full (-1.0)
	wiz.update(PackedFloat32Array([-0.004, -0.51, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	var half_rev: float = wiz.preview_throttle
	wiz.update(PackedFloat32Array([-0.004, -1.0, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	var full_rev: float = wiz.preview_throttle
	wiz.update(PackedFloat32Array([-0.004, 0.985, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	var full_fwd: float = wiz.preview_throttle
	var prof = wiz.apply_to_profile()
	_expect(
		wiz.is_complete()
		and wiz.detected_throttle_axis == 1
		and not wiz.detected_ratcheted_throttle
		and not prof.ratcheted_throttle
		and prof.throttle_axis.min_val <= -0.95
		and half_rev < -0.20 and half_rev > -0.65
		and absf(full_rev - (-1.0)) < 0.001
		and absf(full_fwd - 1.0) < 0.001,
		"MT12 calibration stays spring-centred and yields smooth proportional reverse even if reverse wasn't swept in Step 2",
		"ratch=%s min=%.3f half_rev=%.3f full_rev=%.3f full_fwd=%.3f" % [
			str(prof.ratcheted_throttle), prof.throttle_axis.min_val, half_rev, full_rev, full_fwd
		]
	)

	# (c) Step 4 manual toggle helpers work and persist through apply_to_profile()
	wiz.toggle_throttle_inverted()
	wiz.update(PackedFloat32Array([-0.004, -1.0, -1.0, -1.0, 0.0, 0.0, -1.0, -1.0]), dt)
	var inv_fwd: float = wiz.preview_throttle
	wiz.toggle_steer_inverted()
	var prof_inv = wiz.apply_to_profile()
	_expect(
		absf(inv_fwd - 1.0) < 0.001
		and prof_inv.throttle_axis.inverted
		and prof_inv.steer_axis.inverted,
		"Step 4 Invert Throttle / Invert Steer toggles take effect immediately and persist in apply_to_profile()",
		"inv_fwd=%.3f t_inv=%s s_inv=%s" % [inv_fwd, str(prof_inv.throttle_axis.inverted), str(prof_inv.steer_axis.inverted)]
	)


func _test_voice_coach_read_along_and_priorities() -> void:
	print("\n[18] VoiceCoach hybrid read-along word-highlighting, cooldowns & priority interrupts")

	var vc = VoiceCoachScript.new()
	root.add_child(vc)

	var started: bool = vc.speak_cue("slow_down")
	var st0: Dictionary = vc.get_read_along_state()
	var bb0: String = VoiceCoachScript.format_read_along_bbcode(st0["words"], int(st0["word_index"]))
	_expect(
		started
		and bool(st0["speaking"])
		and int(st0["word_index"]) == 0
		and (st0["words"] as PackedStringArray).size() == 3
		and bb0.contains("[color=#FFE84D][u]SLOW[/u][/color]"),
		"VoiceCoach starts 'SLOW DOWN! BRAKE!' and highlights first word in bright gold BBCode",
		"speaking=%s idx=%d bb=%s" % [str(st0["speaking"]), int(st0["word_index"]), bb0]
	)

	# Advance read-along halfway in normal frame steps -> word index should step forward through words
	for _i: int in range(8):
		vc.step_read_along(0.1)
	var st_mid: Dictionary = vc.get_read_along_state()
	_expect(
		bool(st_mid["speaking"]) and int(st_mid["word_index"]) >= 1,
		"Read-along word highlight advances cleanly across spoken words over time",
		"idx=%d" % int(st_mid["word_index"])
	)

	# Lower-priority cue cannot interrupt urgent cue, while higher-priority celebration CAN
	var low_blocked: bool = vc.speak_cue("lesson1_start")
	var high_allowed: bool = vc.speak_cue("great_stop")
	var st_hi: Dictionary = vc.get_read_along_state()
	_expect(
		(not low_blocked)
		and high_allowed
		and String(st_hi["cue_id"]) == "great_stop",
		"Higher-priority celebration cue interrupts cleanly while lower-priority cue is blocked",
		"low=%s high=%s active=%s" % [str(low_blocked), str(high_allowed), String(st_hi["cue_id"])]
	)

	# Complete utterance and verify cooldown blocks immediate re-trigger of too_fast (3.2 s cooldown > ~2.4 s speech)
	vc.stop()
	vc.clear_cooldowns()
	var tf_ok: bool = vc.speak_cue("too_fast")
	for _i: int in range(26):
		vc.step_read_along(0.1)
	var finished_cleanly: bool = not vc.is_speaking()
	var spam_allowed: bool = vc.speak_cue("too_fast")
	_expect(
		tf_ok and finished_cleanly and not spam_allowed,
		"VoiceCoach clears active read-along cleanly on completion and enforces cue cooldown",
		"tf=%s finished=%s spam_allowed=%s" % [str(tf_ok), str(finished_cleanly), str(spam_allowed)]
	)

	vc.shutdown()
	root.remove_child(vc)
	vc.free()


## Returns peak amplitude in [0, 1], or -1.0 if any sample is NaN/Inf or out of [-1, 1].
func _buffer_peak_and_validate(buf: PackedVector2Array) -> float:
	var peak: float = 0.0
	for s: Vector2 in buf:
		if not is_finite(s.x) or not is_finite(s.y):
			return -1.0
		if absf(s.x) > 1.00001 or absf(s.y) > 1.00001:
			return -1.0
		peak = maxf(peak, maxf(absf(s.x), absf(s.y)))
	return peak
