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
