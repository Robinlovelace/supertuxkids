class_name RcInput
extends RefCounted

## 5-stage T12 RC transmitter signal conditioning pipeline plus native Godot
## USB HID joypad, keyboard, and multi-touch twin-stick polling.

const DEFAULT_DEADZONE: float = 0.06
const DEFAULT_EXPO: float = 0.30

class AxisCalibration:
	extends RefCounted
	var axis_index: int = 0
	var min_val: float = -1.0
	var center_val: float = 0.0
	var max_val: float = 1.0
	var inverted: bool = false
	var deadzone: float = DEFAULT_DEADZONE
	var expo: float = DEFAULT_EXPO
	var dual_rate: float = 1.0

	func _init(
		p_axis: int = 0,
		p_inv: bool = false,
		p_dz: float = DEFAULT_DEADZONE,
		p_expo: float = DEFAULT_EXPO,
		p_dr: float = 1.0
	) -> void:
		axis_index = p_axis
		inverted = p_inv
		deadzone = p_dz
		expo = p_expo
		dual_rate = p_dr


var throttle_cal: AxisCalibration = AxisCalibration.new(JOY_AXIS_LEFT_Y, true, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
var steer_cal: AxisCalibration = AxisCalibration.new(JOY_AXIS_RIGHT_X, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
var alt_steer_axis: int = JOY_AXIS_LEFT_X
var aux_governor_axis: int = 4

var active_joy_id: int = -1
var active_joy_name: String = "None"
var is_t12_profile: bool = false
var last_aux_gov_index: int = -1

# Multi-touch twin-stick state injected by HUD on touchscreen devices
var touch_throttle_active: bool = false
var touch_throttle_raw: float = 0.0
var touch_steer_active: bool = false
var touch_steer_raw: float = 0.0


## Pure 5-stage RC signal conditioning pipeline:
## raw -> calibrate(min, center, max) -> invert -> deadzone_rescale -> expo -> dual_rate
static func condition_axis(
	raw: float,
	min_val: float,
	center_val: float,
	max_val: float,
	inverted: bool,
	deadzone: float,
	expo: float,
	dual_rate: float = 1.0
) -> float:
	# Stage 1: Calibration normalisation around measured [min, center, max]
	var norm: float = 0.0
	if raw >= center_val:
		var span_pos: float = maxf(max_val - center_val, 0.0001)
		norm = clampf((raw - center_val) / span_pos, 0.0, 1.0)
	else:
		var span_neg: float = maxf(center_val - min_val, 0.0001)
		norm = -clampf((center_val - raw) / span_neg, 0.0, 1.0)

	# Stage 2: Channel inversion
	if inverted:
		norm = -norm

	# Stage 3: Smooth deadzone rescale (no jump at deadzone edge)
	var dz: float = clampf(deadzone, 0.0, 0.45)
	var abs_n: float = absf(norm)
	var dz_out: float = 0.0
	if abs_n > dz:
		dz_out = signf(norm) * (abs_n - dz) / (1.0 - dz)

	# Stage 4: Cubic RC expo curve: (1 - expo) * x + expo * x^3
	var ex: float = clampf(expo, 0.0, 0.85)
	var expo_out: float = (1.0 - ex) * dz_out + ex * dz_out * dz_out * dz_out

	# Stage 5: Dual-rate / governor cap
	return clampf(expo_out * clampf(dual_rate, 0.0, 1.0), -1.0, 1.0)


static func condition_with_cal(raw: float, cal: AxisCalibration, rate_override: float = -1.0) -> float:
	var dr: float = cal.dual_rate if rate_override < 0.0 else rate_override
	return condition_axis(
		raw,
		cal.min_val,
		cal.center_val,
		cal.max_val,
		cal.inverted,
		cal.deadzone,
		cal.expo,
		dr
	)


func refresh_joypads() -> void:
	var pads: PackedInt32Array = Input.get_connected_joypads()
	if pads.is_empty():
		active_joy_id = -1
		active_joy_name = "None"
		is_t12_profile = false
		return

	# Prefer RadioMaster / Jumper T12 / EdgeTX / OpenTX transmitters if multiple HID devices exist
	var chosen: int = pads[0]
	for pad_id: int in pads:
		var pname: String = Input.get_joy_name(pad_id).to_lower()
		if _is_rc_tx_name(pname):
			chosen = pad_id
			break

	active_joy_id = chosen
	active_joy_name = Input.get_joy_name(chosen)
	is_t12_profile = _is_rc_tx_name(active_joy_name.to_lower())

	if is_t12_profile:
		# EdgeTX / OpenTX AETR USB HID default: Ch1 Aileron(0)=Steer, Ch3 Throttle(2)=Throttle
		throttle_cal.axis_index = 2
		throttle_cal.inverted = false
		steer_cal.axis_index = 0
		steer_cal.inverted = false
		alt_steer_axis = 3
		aux_governor_axis = 4
	else:
		# Standard twin-stick gamepad (Xbox / PlayStation / Switch Pro)
		throttle_cal.axis_index = JOY_AXIS_LEFT_Y
		throttle_cal.inverted = true
		steer_cal.axis_index = JOY_AXIS_RIGHT_X
		steer_cal.inverted = false
		alt_steer_axis = JOY_AXIS_LEFT_X
		aux_governor_axis = -1


static func _is_rc_tx_name(lower_name: String) -> bool:
	return (
		lower_name.contains("t12")
		or lower_name.contains("radiomaster")
		or lower_name.contains("jumper")
		or lower_name.contains("edgetx")
		or lower_name.contains("opentx")
		or lower_name.contains("frsky")
	)


func set_touch_throttle(active: bool, raw_val: float) -> void:
	touch_throttle_active = active
	touch_throttle_raw = clampf(raw_val, -1.0, 1.0)


func set_touch_steer(active: bool, raw_val: float) -> void:
	touch_steer_active = active
	touch_steer_raw = clampf(raw_val, -1.0, 1.0)


func poll(throttle_dual_rate: float = 1.0, steer_dual_rate: float = 1.0) -> Dictionary:
	var pads: PackedInt32Array = Input.get_connected_joypads()
	if (pads.is_empty() and active_joy_id != -1) or (not pads.is_empty() and not pads.has(active_joy_id)):
		refresh_joypads()

	var raw_t: float = 0.0
	var raw_s: float = 0.0
	var cond_t: float = 0.0
	var cond_s: float = 0.0
	var source: String = "KEYBOARD"
	var aux_gov_request: int = -1

	# 1. Native USB HID joystick / T12 transmitter polling
	if active_joy_id >= 0:
		var joy_raw_t: float = Input.get_joy_axis(active_joy_id, throttle_cal.axis_index)
		var joy_raw_s: float = Input.get_joy_axis(active_joy_id, steer_cal.axis_index)
		var joy_cond_t: float = condition_with_cal(joy_raw_t, throttle_cal, throttle_dual_rate)
		var joy_cond_s: float = condition_with_cal(joy_raw_s, steer_cal, steer_dual_rate)

		# Support single-stick fallback on standard gamepads (left stick X) if right stick is centred
		if absf(joy_cond_s) < 0.001 and alt_steer_axis >= 0:
			var alt_raw_s: float = Input.get_joy_axis(active_joy_id, alt_steer_axis)
			var alt_cond_s: float = condition_with_cal(alt_raw_s, steer_cal, steer_dual_rate)
			if absf(alt_cond_s) > 0.001:
				joy_raw_s = alt_raw_s
				joy_cond_s = alt_cond_s

		# Optional 3-position T12 Aux switch (Ch5) mapped to governor stops 25/45/70%
		if is_t12_profile and aux_governor_axis >= 0:
			var aux_v: float = Input.get_joy_axis(active_joy_id, aux_governor_axis)
			var mapped_gov: int = 0 if aux_v < -0.4 else (2 if aux_v > 0.4 else 1)
			if last_aux_gov_index >= 0 and mapped_gov != last_aux_gov_index:
				aux_gov_request = mapped_gov
			last_aux_gov_index = mapped_gov

		if absf(joy_cond_t) > 0.001 or absf(joy_cond_s) > 0.001:
			raw_t = joy_raw_t
			raw_s = joy_raw_s
			cond_t = joy_cond_t
			cond_s = joy_cond_s
			source = "T12 HID" if is_t12_profile else "GAMEPAD HID"

	# 2. Keyboard input (overrides idle joypad so desktop testing is always responsive)
	var kb_t: float = 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		kb_t += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		kb_t -= 1.0

	var kb_s: float = 0.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		kb_s += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		kb_s -= 1.0

	if absf(kb_t) > 0.001 or absf(kb_s) > 0.001:
		raw_t = kb_t
		raw_s = kb_s
		cond_t = condition_axis(kb_t, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, throttle_dual_rate)
		cond_s = condition_axis(kb_s, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, steer_dual_rate)
		source = "KEYBOARD"

	# 3. Android / touchscreen twin-stick overlay input
	if touch_throttle_active or touch_steer_active:
		if touch_throttle_active:
			raw_t = touch_throttle_raw
			cond_t = condition_axis(touch_throttle_raw, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, throttle_dual_rate)
		if touch_steer_active:
			raw_s = touch_steer_raw
			cond_s = condition_axis(touch_steer_raw, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, steer_dual_rate)
		source = "TOUCH RC"

	return {
		"raw_throttle": raw_t,
		"raw_steer": raw_s,
		"throttle": cond_t,
		"steer": cond_s,
		"source": source,
		"joypad_name": active_joy_name,
		"joypad_count": pads.size(),
		"aux_governor_index": aux_gov_request,
	}
