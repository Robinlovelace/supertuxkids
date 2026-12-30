class_name T12Input
extends RefCounted

## RadioMaster / Jumper T12 USB-HID, standard gamepad, multi-player keyboard,
## and Android multi-touch twin-stick input manager for SuperKidsKarts.
##
## Signal conditioning pipeline (deterministic 5 stages):
##   raw -> calibrate(min, centre, max) -> invert -> deadzone_rescale -> expo_curve -> dual_rate_cap
## Plus ratcheted non-spring-centred Mode 2 throttle support (bottom = stop, up = forward,
## optional reverse switch or momentary hold).

signal joypad_connected(device_id: int, device_name: String, is_rc_tx: bool)
signal joypad_disconnected(device_id: int, device_name: String)
signal slots_changed()

enum Preset {
	NONE = 0,
	T12_TWIN_STICK = 1,
	T12_SINGLE_STICK = 2,
	STANDARD_GAMEPAD = 3,
	KEYBOARD_P1 = 4,
	KEYBOARD_P2 = 5,
	TOUCH_TWIN_STICK = 6,
}

const MAX_LOCAL_PLAYERS: int = 4
const DEFAULT_AXIS_COUNT: int = 8

const MIN_DEADZONE: float = 0.0
const MAX_DEADZONE: float = 0.20
const DEFAULT_DEADZONE: float = 0.06

const MIN_EXPO: float = 0.0
const MAX_EXPO: float = 0.80
const DEFAULT_EXPO: float = 0.30

const DEFAULT_DUAL_RATE: float = 1.0
const GOVERNOR_CAPS: Array[float] = [0.25, 0.45, 0.70, 1.00]
const DEFAULT_PROFILES_PATH: String = "user://t12_profiles.json"

const RC_TX_KEYWORDS: Array[String] = [
	"t12",
	"radiomaster",
	"jumper",
	"edgetx",
	"opentx",
	"frsky",
	"flysky",
	"tx12",
	"tx16",
	"zorro",
	"boxer",
	"pocket",
	"t-lite",
	"t-pro",
]

const SURFACE_RC_KEYWORDS: Array[String] = [
	"mt12",
	"surface",
	"noble",
	"nb4",
	"gt5",
	"gt3",
	"rc4gs",
	"rc6gs",
]


class ControlFrame:
	extends RefCounted

	var throttle: float = 0.0
	var steer: float = 0.0
	var raw_throttle: float = 0.0
	var raw_steer: float = 0.0
	var powerup_pressed: bool = false
	var powerup_held: bool = false
	var camera_pressed: bool = false
	var reset_pressed: bool = false
	var governor_step: int = 0
	var governor_cycle: bool = false
	var governor_direct: int = -1
	var source_label: String = "NONE"
	var player_slot: int = 0
	var device_id: int = -1
	var connected: bool = false

	func duplicate_frame() -> ControlFrame:
		var copy := ControlFrame.new()
		copy.throttle = throttle
		copy.steer = steer
		copy.raw_throttle = raw_throttle
		copy.raw_steer = raw_steer
		copy.powerup_pressed = powerup_pressed
		copy.powerup_held = powerup_held
		copy.camera_pressed = camera_pressed
		copy.reset_pressed = reset_pressed
		copy.governor_step = governor_step
		copy.governor_cycle = governor_cycle
		copy.governor_direct = governor_direct
		copy.source_label = source_label
		copy.player_slot = player_slot
		copy.device_id = device_id
		copy.connected = connected
		return copy

	func to_dict() -> Dictionary:
		return {
			"throttle": throttle,
			"steer": steer,
			"raw_throttle": raw_throttle,
			"raw_steer": raw_steer,
			"powerup_pressed": powerup_pressed,
			"powerup_held": powerup_held,
			"camera_pressed": camera_pressed,
			"reset_pressed": reset_pressed,
			"governor_step": governor_step,
			"governor_cycle": governor_cycle,
			"governor_direct": governor_direct,
			"source_label": source_label,
			"player_slot": player_slot,
			"device_id": device_id,
			"connected": connected,
		}


class AxisCalibration:
	extends RefCounted

	var axis_index: int = 0
	var min_val: float = -1.0
	var center_val: float = 0.0
	var max_val: float = 1.0
	var inverted: bool = false
	var deadzone: float = DEFAULT_DEADZONE
	var expo: float = DEFAULT_EXPO
	var dual_rate: float = DEFAULT_DUAL_RATE

	func _init(
		p_axis: int = 0,
		p_inv: bool = false,
		p_dz: float = DEFAULT_DEADZONE,
		p_expo: float = DEFAULT_EXPO,
		p_dr: float = DEFAULT_DUAL_RATE
	) -> void:
		axis_index = p_axis
		inverted = p_inv
		deadzone = clampf(p_dz, MIN_DEADZONE, MAX_DEADZONE)
		expo = clampf(p_expo, MIN_EXPO, MAX_EXPO)
		dual_rate = clampf(p_dr, 0.0, 1.0)

	func clone() -> AxisCalibration:
		var c := AxisCalibration.new(axis_index, inverted, deadzone, expo, dual_rate)
		c.min_val = min_val
		c.center_val = center_val
		c.max_val = max_val
		return c

	func to_dict() -> Dictionary:
		return {
			"axis_index": axis_index,
			"min_val": min_val,
			"center_val": center_val,
			"max_val": max_val,
			"inverted": inverted,
			"deadzone": deadzone,
			"expo": expo,
			"dual_rate": dual_rate,
		}

	static func from_dict(d: Dictionary) -> AxisCalibration:
		var c := AxisCalibration.new()
		c.axis_index = int(d.get("axis_index", 0))
		c.min_val = float(d.get("min_val", -1.0))
		c.center_val = float(d.get("center_val", 0.0))
		c.max_val = float(d.get("max_val", 1.0))
		c.inverted = bool(d.get("inverted", false))
		c.deadzone = clampf(float(d.get("deadzone", DEFAULT_DEADZONE)), MIN_DEADZONE, MAX_DEADZONE)
		c.expo = clampf(float(d.get("expo", DEFAULT_EXPO)), MIN_EXPO, MAX_EXPO)
		c.dual_rate = clampf(float(d.get("dual_rate", DEFAULT_DUAL_RATE)), 0.0, 1.0)
		return c


class T12Profile:
	extends RefCounted

	var profile_key: String = ""
	var device_name: String = ""
	var device_guid: String = ""
	var preset: int = Preset.T12_TWIN_STICK
	var throttle_axis: AxisCalibration = AxisCalibration.new(2, false)
	var steer_axis: AxisCalibration = AxisCalibration.new(0, false)
	var alt_steer_axis_index: int = -1
	var ratcheted_throttle: bool = false
	var reverse_axis_index: int = -1
	var reverse_button: int = -1
	var aux_governor_axis: int = -1
	var aux_governor_positions: int = 3
	var aux_powerup_axis: int = -1
	var powerup_button: int = 0
	var camera_button: int = 3
	var aux_camera_axis: int = -1
	var reset_button: int = 6
	var aux_reset_axis: int = -1
	var gov_down_button: int = -1
	var gov_up_button: int = -1
	var use_gamepad_triggers: bool = false
	var calibrated: bool = false

	func clone() -> T12Profile:
		var p := T12Profile.new()
		p.profile_key = profile_key
		p.device_name = device_name
		p.device_guid = device_guid
		p.preset = preset
		p.throttle_axis = throttle_axis.clone()
		p.steer_axis = steer_axis.clone()
		p.alt_steer_axis_index = alt_steer_axis_index
		p.ratcheted_throttle = ratcheted_throttle
		p.reverse_axis_index = reverse_axis_index
		p.reverse_button = reverse_button
		p.aux_governor_axis = aux_governor_axis
		p.aux_governor_positions = aux_governor_positions
		p.aux_powerup_axis = aux_powerup_axis
		p.powerup_button = powerup_button
		p.camera_button = camera_button
		p.aux_camera_axis = aux_camera_axis
		p.reset_button = reset_button
		p.aux_reset_axis = aux_reset_axis
		p.gov_down_button = gov_down_button
		p.gov_up_button = gov_up_button
		p.use_gamepad_triggers = use_gamepad_triggers
		p.calibrated = calibrated
		return p

	func to_dict() -> Dictionary:
		return {
			"profile_key": profile_key,
			"device_name": device_name,
			"device_guid": device_guid,
			"preset": preset,
			"throttle_axis": throttle_axis.to_dict(),
			"steer_axis": steer_axis.to_dict(),
			"alt_steer_axis_index": alt_steer_axis_index,
			"ratcheted_throttle": ratcheted_throttle,
			"reverse_axis_index": reverse_axis_index,
			"reverse_button": reverse_button,
			"aux_governor_axis": aux_governor_axis,
			"aux_governor_positions": aux_governor_positions,
			"aux_powerup_axis": aux_powerup_axis,
			"powerup_button": powerup_button,
			"camera_button": camera_button,
			"aux_camera_axis": aux_camera_axis,
			"reset_button": reset_button,
			"aux_reset_axis": aux_reset_axis,
			"gov_down_button": gov_down_button,
			"gov_up_button": gov_up_button,
			"use_gamepad_triggers": use_gamepad_triggers,
			"calibrated": calibrated,
		}

	static func from_dict(d: Dictionary) -> T12Profile:
		var p := T12Profile.new()
		p.profile_key = String(d.get("profile_key", ""))
		p.device_name = String(d.get("device_name", ""))
		p.device_guid = String(d.get("device_guid", ""))
		p.preset = int(d.get("preset", Preset.T12_TWIN_STICK))
		var t_raw: Variant = d.get("throttle_axis", {})
		if t_raw is Dictionary:
			p.throttle_axis = AxisCalibration.from_dict(t_raw as Dictionary)
		var s_raw: Variant = d.get("steer_axis", {})
		if s_raw is Dictionary:
			p.steer_axis = AxisCalibration.from_dict(s_raw as Dictionary)
		p.alt_steer_axis_index = int(d.get("alt_steer_axis_index", -1))
		p.ratcheted_throttle = bool(d.get("ratcheted_throttle", false))
		p.reverse_axis_index = int(d.get("reverse_axis_index", -1))
		p.reverse_button = int(d.get("reverse_button", -1))
		p.aux_governor_axis = int(d.get("aux_governor_axis", -1))
		p.aux_governor_positions = clampi(int(d.get("aux_governor_positions", 3)), 3, 4)
		p.aux_powerup_axis = int(d.get("aux_powerup_axis", -1))
		p.powerup_button = int(d.get("powerup_button", 0))
		p.camera_button = int(d.get("camera_button", 3))
		p.aux_camera_axis = int(d.get("aux_camera_axis", -1))
		p.reset_button = int(d.get("reset_button", 6))
		p.aux_reset_axis = int(d.get("aux_reset_axis", -1))
		p.gov_down_button = int(d.get("gov_down_button", -1))
		p.gov_up_button = int(d.get("gov_up_button", -1))
		p.use_gamepad_triggers = bool(d.get("use_gamepad_triggers", false))
		p.calibrated = bool(d.get("calibrated", false))
		return p

	static func build_profile_key(p_device_name: String, p_device_guid: String = "") -> String:
		var clean_name: String = p_device_name.strip_edges()
		var clean_guid: String = p_device_guid.strip_edges()
		if clean_guid != "" and clean_name != "":
			return "%s::%s" % [clean_name, clean_guid]
		if clean_guid != "":
			return clean_guid
		return clean_name

	static func make_preset(
		p_preset: int,
		p_device_name: String = "",
		p_device_guid: String = ""
	) -> T12Profile:
		var p := T12Profile.new()
		p.preset = p_preset
		p.device_name = p_device_name
		p.device_guid = p_device_guid
		p.profile_key = build_profile_key(p_device_name, p_device_guid)
		match p_preset:
			Preset.T12_TWIN_STICK:
				if T12Input.is_surface_rc_transmitter_name(p_device_name):
					# Surface pistol-grip EdgeTX/RC default (e.g. RadioMaster MT12):
					# Ch1 (axis 0) = Steering wheel, Ch2 (axis 1) = Spring-centred trigger (pull=fwd, push=rev)
					p.throttle_axis = AxisCalibration.new(1, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
					p.steer_axis = AxisCalibration.new(0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
					p.alt_steer_axis_index = -1
					p.ratcheted_throttle = false
					p.reverse_axis_index = -1
					p.reverse_button = -1
				else:
					# EdgeTX / OpenTX AETR twin-stick default:
					# Ch1 Aileron (axis 0) = Steer, Ch3 Throttle (axis 2) = Throttle
					# Ch5 (axis 4) = 3-pos Speed Governor, Ch6 (axis 5) / btn 0 = Power-up
					p.throttle_axis = AxisCalibration.new(2, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
					p.steer_axis = AxisCalibration.new(0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
					p.alt_steer_axis_index = -1
					p.ratcheted_throttle = false
					p.reverse_axis_index = 6
					p.reverse_button = 3
				p.aux_governor_axis = 4
				p.aux_governor_positions = 3
				p.aux_powerup_axis = 5
				p.powerup_button = 0
				p.camera_button = 1
				p.aux_camera_axis = -1
				p.reset_button = 2
				p.aux_reset_axis = 7
				p.gov_down_button = -1
				p.gov_up_button = -1
				p.use_gamepad_triggers = false
			Preset.T12_SINGLE_STICK:
				# Left stick combined (Mode 2): Ch3 Throttle (axis 2) + Ch4 Rudder (axis 3)
				p.throttle_axis = AxisCalibration.new(2, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
				p.steer_axis = AxisCalibration.new(3, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
				p.alt_steer_axis_index = -1
				p.ratcheted_throttle = false
				p.reverse_axis_index = 6
				p.reverse_button = 3
				p.aux_governor_axis = 4
				p.aux_governor_positions = 3
				p.aux_powerup_axis = 5
				p.powerup_button = 0
				p.camera_button = 1
				p.aux_camera_axis = -1
				p.reset_button = 2
				p.aux_reset_axis = 7
				p.gov_down_button = -1
				p.gov_up_button = -1
				p.use_gamepad_triggers = false
			Preset.STANDARD_GAMEPAD:
				# Xbox / PlayStation / Switch Pro plug-and-play
				p.throttle_axis = AxisCalibration.new(JOY_AXIS_LEFT_Y, true, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
				p.steer_axis = AxisCalibration.new(JOY_AXIS_RIGHT_X, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
				p.alt_steer_axis_index = JOY_AXIS_LEFT_X
				p.ratcheted_throttle = false
				p.reverse_axis_index = -1
				p.reverse_button = -1
				p.aux_governor_axis = -1
				p.aux_governor_positions = 3
				p.aux_powerup_axis = -1
				p.powerup_button = JOY_BUTTON_A
				p.camera_button = JOY_BUTTON_Y
				p.aux_camera_axis = -1
				p.reset_button = JOY_BUTTON_START
				p.aux_reset_axis = -1
				p.gov_down_button = JOY_BUTTON_LEFT_SHOULDER
				p.gov_up_button = JOY_BUTTON_RIGHT_SHOULDER
				p.use_gamepad_triggers = true
			_:
				p.throttle_axis = AxisCalibration.new(0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
				p.steer_axis = AxisCalibration.new(1, false, DEFAULT_DEADZONE, DEFAULT_EXPO, 1.0)
				p.aux_governor_axis = -1
				p.aux_powerup_axis = -1
				p.powerup_button = -1
				p.camera_button = -1
				p.reset_button = -1
		return p


class VirtualJoypad:
	extends RefCounted

	var device_id: int = 0
	var name: String = ""
	var guid: String = ""
	var axes: PackedFloat32Array = PackedFloat32Array()
	var buttons: Dictionary = {}

	func _init(p_id: int = 0, p_name: String = "", p_guid: String = "", axis_count: int = DEFAULT_AXIS_COUNT) -> void:
		device_id = p_id
		name = p_name
		guid = p_guid
		axes.resize(maxi(axis_count, 1))
		axes.fill(0.0)


class PlayerSlot:
	extends RefCounted

	var slot_index: int = 0
	var preset: int = Preset.NONE
	var device_id: int = -1
	var disconnected_profile_key: String = ""
	var profile: T12Profile = null
	var throttle_dual_rate: float = DEFAULT_DUAL_RATE
	var steer_dual_rate: float = DEFAULT_DUAL_RATE

	# Edge-detection state per player slot
	var prev_powerup: bool = false
	var prev_camera: bool = false
	var prev_reset: bool = false
	var prev_kb_fallback_powerup: bool = false
	var prev_kb_fallback_camera: bool = false
	var prev_kb_fallback_reset: bool = false
	var prev_gov_down: bool = false
	var prev_gov_up: bool = false
	var prev_gov_cycle: bool = false
	var prev_gov_keys: Array[bool] = [false, false, false, false]
	var last_aux_gov: int = -1

	func _init(p_slot: int = 0) -> void:
		slot_index = p_slot

	func reset_edges() -> void:
		prev_powerup = false
		prev_camera = false
		prev_reset = false
		prev_kb_fallback_powerup = false
		prev_kb_fallback_camera = false
		prev_kb_fallback_reset = false
		prev_gov_down = false
		prev_gov_up = false
		prev_gov_cycle = false
		prev_gov_keys = [false, false, false, false]
		last_aux_gov = -1


# --- Instance State ---

var slots: Array[PlayerSlot] = []
var profiles: Dictionary = {} # profile_key: String -> T12Profile
var connected_devices: Dictionary = {} # device_id: int -> Dictionary{id, name, guid, is_rc_tx}

# Solo convenience fallback flags for Player 1 when no other slot owns KEYBOARD_P1 / TOUCH_TWIN_STICK
var allow_p1_keyboard_fallback: bool = true
var allow_p1_touch_fallback: bool = true

# Injectable virtual devices for headless unit testing & virtual T12 simulation
var use_virtual_devices: bool = false
var _virtual_joypads: Dictionary = {} # device_id: int -> VirtualJoypad
var _virtual_keys: Dictionary = {} # keycode: int -> bool

# Keyboard event tracking for distinguishing Right Shift on Player 2
var _has_seen_shift_location: bool = false
var _right_shift_held: bool = false

# Android / HUD multi-touch twin-stick state
var touch_throttle_active: bool = false
var touch_throttle_raw: float = 0.0
var touch_steer_active: bool = false
var touch_steer_raw: float = 0.0
var touch_powerup_held: bool = false
var _touch_powerup_queued: bool = false
var _touch_camera_queued: bool = false
var _touch_reset_queued: bool = false
var _touch_gov_direct_queued: int = -1
var _touch_gov_step_queued: int = 0

var _hotplug_bound: bool = false


func _init() -> void:
	slots.clear()
	for i: int in range(MAX_LOCAL_PLAYERS):
		slots.append(PlayerSlot.new(i))
	# Default solo setup: Player 1 ready on Keyboard P1 immediately
	assign_slot(0, Preset.KEYBOARD_P1, -1)


# ==============================================================================
# PURE STATIC SIGNAL CONDITIONING PIPELINE (5 STAGES + RATCHETED MODE)
# ==============================================================================

## Exact 5-stage deterministic signal conditioning pipeline for spring-centred axes:
##   1. calibrate(min_val, center_val, max_val) -> [-1.0, +1.0]
##   2. invert -> optional sign flip
##   3. deadzone_rescale(0%..20%, default 6%) -> smooth zero-jump rescale
##   4. expo_curve(0%..80%, default 30%) -> (1 - e) * x + e * x^3
##   5. dual_rate_cap(0%..100%) -> scales final output
static func condition_axis(
	raw: float,
	min_val: float,
	center_val: float,
	max_val: float,
	inverted: bool,
	deadzone: float = DEFAULT_DEADZONE,
	expo: float = DEFAULT_EXPO,
	dual_rate: float = DEFAULT_DUAL_RATE
) -> float:
	# Stage 1: Asymmetric calibration normalisation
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

	# Stage 3: Smooth deadzone rescale (no edge jump)
	var dz: float = clampf(deadzone, MIN_DEADZONE, MAX_DEADZONE)
	var abs_n: float = absf(norm)
	var dz_out: float = 0.0
	if abs_n > dz:
		dz_out = signf(norm) * (abs_n - dz) / (1.0 - dz)

	# Stage 4: Cubic RC expo curve (preserves +/-1.0 full deflection)
	var ex: float = clampf(expo, MIN_EXPO, MAX_EXPO)
	var expo_out: float = (1.0 - ex) * dz_out + ex * dz_out * dz_out * dz_out

	# Stage 5: Dual-rate / governor cap
	var dr: float = clampf(dual_rate, 0.0, 1.0)
	return clampf(expo_out * dr, -1.0, 1.0)


## 5-stage conditioning for ratcheted non-spring-centred Mode 2 RC throttles:
## Bottom = stop (0.0), Up = forward (0.0 -> +1.0), optional reverse_engaged flips to [0.0 -> -1.0].
static func condition_ratcheted_axis(
	raw: float,
	min_val: float,
	max_val: float,
	inverted: bool,
	deadzone: float = DEFAULT_DEADZONE,
	expo: float = DEFAULT_EXPO,
	dual_rate: float = DEFAULT_DUAL_RATE,
	reverse_engaged: bool = false
) -> float:
	# Stage 1: Unipolar calibration normalisation [min_val, max_val] -> [0.0, 1.0]
	var span: float = maxf(max_val - min_val, 0.0001)
	var u: float = clampf((raw - min_val) / span, 0.0, 1.0)

	# Stage 2: Channel inversion (if HID driver reports bottom as +1 and top as -1)
	if inverted:
		u = 1.0 - u

	# Stage 3: Smooth bottom-stop deadzone rescale [0..dz] -> 0.0, (dz..1] -> (0..1]
	var dz: float = clampf(deadzone, MIN_DEADZONE, MAX_DEADZONE)
	var dz_out: float = 0.0
	if u > dz:
		dz_out = (u - dz) / (1.0 - dz)

	# Stage 4: Cubic RC expo curve
	var ex: float = clampf(expo, MIN_EXPO, MAX_EXPO)
	var expo_out: float = (1.0 - ex) * dz_out + ex * dz_out * dz_out * dz_out

	# Stage 5: Dual-rate cap + optional reverse sign
	var dr: float = clampf(dual_rate, 0.0, 1.0)
	var mag: float = clampf(expo_out * dr, 0.0, 1.0)
	return -mag if reverse_engaged else mag


static func condition_with_cal(
	raw: float,
	cal: AxisCalibration,
	rate_override: float = -1.0
) -> float:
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


static func condition_profile_throttle(
	raw: float,
	profile: T12Profile,
	reverse_engaged: bool = false,
	rate_override: float = -1.0
) -> float:
	var cal: AxisCalibration = profile.throttle_axis
	var dr: float = cal.dual_rate if rate_override < 0.0 else rate_override
	if profile.ratcheted_throttle:
		return condition_ratcheted_axis(
			raw,
			cal.min_val,
			cal.max_val,
			cal.inverted,
			cal.deadzone,
			cal.expo,
			dr,
			reverse_engaged
		)
	return condition_with_cal(raw, cal, dr)


static func condition_profile_steer(
	raw: float,
	profile: T12Profile,
	rate_override: float = -1.0
) -> float:
	return condition_with_cal(raw, profile.steer_axis, rate_override)


## Decodes a T12 Aux 3-position (-1/0/+1 -> 0/1/2 = 25%/45%/70%) or 4-position switch/pot (0..3).
static func decode_aux_governor(axis_val: float, positions: int = 3) -> int:
	if positions >= 4:
		if axis_val < -0.5:
			return 0
		elif axis_val < 0.0:
			return 1
		elif axis_val < 0.5:
			return 2
		else:
			return 3
	if axis_val < -0.4:
		return 0
	elif axis_val > 0.4:
		return 2
	return 1


static func is_rc_transmitter_name(device_name: String) -> bool:
	var lower: String = device_name.to_lower()
	for kw: String in RC_TX_KEYWORDS:
		if lower.contains(kw):
			return true
	return false


static func is_surface_rc_transmitter_name(device_name: String) -> bool:
	var lower: String = device_name.to_lower()
	for kw: String in SURFACE_RC_KEYWORDS:
		if lower.contains(kw):
			return true
	return false


static func make_profile_key(device_name: String, device_guid: String = "") -> String:
	return T12Profile.build_profile_key(device_name, device_guid)


static func preset_label(p_preset: int) -> String:
	match p_preset:
		Preset.T12_TWIN_STICK:
			return "T12 HID"
		Preset.T12_SINGLE_STICK:
			return "T12 1-STICK"
		Preset.STANDARD_GAMEPAD:
			return "GAMEPAD"
		Preset.KEYBOARD_P1:
			return "KEYBOARD P1"
		Preset.KEYBOARD_P2:
			return "KEYBOARD P2"
		Preset.TOUCH_TWIN_STICK:
			return "TOUCH RC"
		_:
			return "NONE"


# ==============================================================================
# HOTPLUG & DEVICE DISCOVERY
# ==============================================================================

func bind_godot_hotplug() -> void:
	if not _hotplug_bound and not Input.joy_connection_changed.is_connected(on_joy_connection_changed):
		Input.joy_connection_changed.connect(on_joy_connection_changed)
		_hotplug_bound = true
	refresh_devices()


func unbind_godot_hotplug() -> void:
	if _hotplug_bound and Input.joy_connection_changed.is_connected(on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(on_joy_connection_changed)
		_hotplug_bound = false


func refresh_devices() -> Array[Dictionary]:
	var current_ids: PackedInt32Array = _get_connected_joypads()
	var seen: Dictionary = {}
	for dev_id: int in current_ids:
		seen[dev_id] = true
		if not connected_devices.has(dev_id):
			_register_detected_device(dev_id, false)

	var removed: Array[int] = []
	for existing_id: Variant in connected_devices.keys():
		var eid: int = int(existing_id)
		if not seen.has(eid):
			removed.append(eid)
	for rid: int in removed:
		_handle_device_removed(rid, false)

	return get_connected_device_list()


func get_connected_device_list() -> Array[Dictionary]:
	var ids: Array[int] = []
	for k: Variant in connected_devices.keys():
		ids.append(int(k))
	ids.sort()
	var result: Array[Dictionary] = []
	for dev_id: int in ids:
		var entry: Dictionary = (connected_devices[dev_id] as Dictionary).duplicate()
		result.append(entry)
	return result


func on_joy_connection_changed(device_id: int, connected: bool) -> void:
	if connected:
		_register_detected_device(device_id, true)
	else:
		_handle_device_removed(device_id, true)


func _register_detected_device(device_id: int, emit_signals: bool) -> void:
	var dev_name: String = _get_joy_name(device_id)
	var dev_guid: String = _get_joy_guid(device_id)
	var rc_tx: bool = is_rc_transmitter_name(dev_name)
	var suggested_preset: int = Preset.T12_TWIN_STICK if rc_tx else Preset.STANDARD_GAMEPAD
	connected_devices[device_id] = {
		"id": device_id,
		"name": dev_name,
		"guid": dev_guid,
		"is_rc_tx": rc_tx,
		"preset_suggested": suggested_preset,
	}

	# Rebind any slot waiting for this device profile key after a hotplug drop
	var pkey: String = make_profile_key(dev_name, dev_guid)
	var reconnected_slot: bool = false
	for slot: PlayerSlot in slots:
		if slot.device_id == -1 and slot.disconnected_profile_key != "":
			if slot.disconnected_profile_key == pkey or slot.disconnected_profile_key == dev_guid or slot.disconnected_profile_key == dev_name:
				slot.device_id = device_id
				slot.disconnected_profile_key = ""
				var saved: T12Profile = find_profile(dev_name, dev_guid)
				if saved != null:
					slot.profile = saved.clone()
					slot.preset = saved.preset
				slot.reset_edges()
				_prime_slot_aux_governor(slot)
				reconnected_slot = true
				break

	if emit_signals:
		joypad_connected.emit(device_id, dev_name, rc_tx)
		if reconnected_slot:
			slots_changed.emit()


func _handle_device_removed(device_id: int, emit_signals: bool) -> void:
	var dev_name: String = "Unknown"
	var dev_guid: String = ""
	if connected_devices.has(device_id):
		var info: Dictionary = connected_devices[device_id] as Dictionary
		dev_name = String(info.get("name", "Unknown"))
		dev_guid = String(info.get("guid", ""))
		connected_devices.erase(device_id)

	var changed_any: bool = false
	for slot: PlayerSlot in slots:
		if slot.device_id == device_id:
			slot.device_id = -1
			slot.disconnected_profile_key = make_profile_key(dev_name, dev_guid)
			slot.reset_edges()
			changed_any = true

	if emit_signals:
		joypad_disconnected.emit(device_id, dev_name)
		if changed_any:
			slots_changed.emit()


# ==============================================================================
# MULTI-PLAYER SLOT ASSIGNMENT (UP TO 4 LOCAL PLAYERS, CONFLICT-FREE)
# ==============================================================================

func assign_slot(
	slot_idx: int,
	p_preset: int,
	device_id: int = -1,
	custom_profile: T12Profile = null,
	steal_if_used: bool = false
) -> bool:
	if slot_idx < 0 or slot_idx >= MAX_LOCAL_PLAYERS:
		return false

	# Check conflicts with other player slots
	if p_preset != Preset.NONE:
		var is_hid: bool = _is_hid_preset(p_preset)
		if is_hid and device_id < 0:
			return false
		for other: PlayerSlot in slots:
			if other.slot_index == slot_idx or other.preset == Preset.NONE:
				continue
			var conflict: bool = false
			if is_hid and _is_hid_preset(other.preset) and other.device_id == device_id:
				conflict = true
			elif not is_hid and other.preset == p_preset:
				conflict = true
			if conflict:
				if steal_if_used:
					other.preset = Preset.NONE
					other.device_id = -1
					other.profile = null
					other.disconnected_profile_key = ""
					other.reset_edges()
				else:
					return false

	var slot: PlayerSlot = slots[slot_idx]
	slot.preset = p_preset
	slot.disconnected_profile_key = ""
	slot.reset_edges()

	if _is_hid_preset(p_preset):
		slot.device_id = device_id
		if custom_profile != null:
			slot.profile = custom_profile.clone()
		else:
			var dev_name: String = _get_joy_name(device_id)
			var dev_guid: String = _get_joy_guid(device_id)
			var saved: T12Profile = find_profile(dev_name, dev_guid)
			if saved != null:
				slot.profile = saved.clone()
				# Respect explicit preset override if caller requested single vs twin stick
				if p_preset != saved.preset and (p_preset == Preset.T12_TWIN_STICK or p_preset == Preset.T12_SINGLE_STICK):
					slot.profile.preset = p_preset
			else:
				slot.profile = T12Profile.make_preset(p_preset, dev_name, dev_guid)
	else:
		slot.device_id = -1
		slot.profile = custom_profile.clone() if custom_profile != null else T12Profile.make_preset(p_preset)

	_prime_slot_aux_governor(slot)
	slots_changed.emit()
	return true


func _prime_slot_aux_governor(slot: PlayerSlot) -> void:
	if slot == null:
		return
	if (
		_is_hid_preset(slot.preset)
		and slot.device_id >= 0
		and _is_device_connected(slot.device_id)
		and slot.profile != null
		and slot.profile.aux_governor_axis >= 0
	):
		var aux_v: float = _get_joy_axis(slot.device_id, slot.profile.aux_governor_axis)
		slot.last_aux_gov = decode_aux_governor(aux_v, slot.profile.aux_governor_positions)
	else:
		slot.last_aux_gov = -1


## Hotplug-binds a newly connected controller cleanly to Slot 0 when Slot 0 is
## currently using KEYBOARD_P1, TOUCH_TWIN_STICK, NONE, or a disconnected HID slot
## (device_id < 0), priming Aux Ch5 so an unmoved switch cannot override the active
## lesson/race governor and keeping keyboard fallback.
func try_hotplug_bind_primary(device_id: int) -> bool:
	if device_id < 0 or not _is_device_connected(device_id):
		return false
	if slots.is_empty():
		return false
	var slot0: PlayerSlot = slots[0]
	var slot0_replaceable: bool = (
		slot0.preset == Preset.NONE
		or slot0.preset == Preset.KEYBOARD_P1
		or slot0.preset == Preset.TOUCH_TWIN_STICK
		or (_is_hid_preset(slot0.preset) and slot0.device_id < 0)
	)
	if not slot0_replaceable:
		return false
	if not connected_devices.has(device_id):
		refresh_devices()
	var dev_name: String = _get_joy_name(device_id)
	var dev_guid: String = _get_joy_guid(device_id)
	var saved: T12Profile = find_profile(dev_name, dev_guid)
	var chosen_preset: int = (
		Preset.T12_TWIN_STICK
		if is_rc_transmitter_name(dev_name)
		else Preset.STANDARD_GAMEPAD
	)
	if saved != null and _is_hid_preset(saved.preset):
		chosen_preset = saved.preset
	return assign_slot(0, chosen_preset, device_id, saved, false)


func unassign_slot(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= MAX_LOCAL_PLAYERS:
		return
	var slot: PlayerSlot = slots[slot_idx]
	slot.preset = Preset.NONE
	slot.device_id = -1
	slot.profile = null
	slot.disconnected_profile_key = ""
	slot.reset_edges()
	slots_changed.emit()


func set_slot_profile(slot_idx: int, profile: T12Profile) -> bool:
	if slot_idx < 0 or slot_idx >= MAX_LOCAL_PLAYERS or profile == null:
		return false
	var slot: PlayerSlot = slots[slot_idx]
	slot.profile = profile.clone()
	slot.preset = profile.preset
	slot.reset_edges()
	_prime_slot_aux_governor(slot)
	slots_changed.emit()
	return true


func set_slot_dual_rates(slot_idx: int, throttle_dr: float, steer_dr: float = 1.0) -> void:
	if slot_idx < 0 or slot_idx >= MAX_LOCAL_PLAYERS:
		return
	slots[slot_idx].throttle_dual_rate = clampf(throttle_dr, 0.0, 1.0)
	slots[slot_idx].steer_dual_rate = clampf(steer_dr, 0.0, 1.0)


func get_slot(slot_idx: int) -> PlayerSlot:
	if slot_idx < 0 or slot_idx >= MAX_LOCAL_PLAYERS:
		return null
	return slots[slot_idx]


## Automatically assigns up to `player_count` local slots without conflicts,
## prioritising RadioMaster/Jumper T12 transmitters first, then gamepads,
## then touch (optional), then Keyboard P1 and Keyboard P2.
func auto_assign_slots(player_count: int = 1, include_touch: bool = false) -> void:
	var target_count: int = clampi(player_count, 1, MAX_LOCAL_PLAYERS)
	refresh_devices()

	for i: int in range(MAX_LOCAL_PLAYERS):
		slots[i].preset = Preset.NONE
		slots[i].device_id = -1
		slots[i].profile = null
		slots[i].disconnected_profile_key = ""
		slots[i].reset_edges()

	var devices: Array[Dictionary] = get_connected_device_list()
	var rc_devs: Array[Dictionary] = []
	var pad_devs: Array[Dictionary] = []
	for d: Dictionary in devices:
		if bool(d.get("is_rc_tx", false)):
			rc_devs.append(d)
		else:
			pad_devs.append(d)

	var ordered_hid: Array[Dictionary] = []
	ordered_hid.append_array(rc_devs)
	ordered_hid.append_array(pad_devs)

	var next_slot: int = 0
	for d: Dictionary in ordered_hid:
		if next_slot >= target_count:
			break
		var dev_id: int = int(d["id"])
		var dev_name: String = String(d["name"])
		var dev_guid: String = String(d["guid"])
		var saved: T12Profile = find_profile(dev_name, dev_guid)
		var chosen_preset: int = int(d["preset_suggested"])
		if saved != null:
			chosen_preset = saved.preset
		assign_slot(next_slot, chosen_preset, dev_id, saved)
		next_slot += 1

	if include_touch and next_slot < target_count:
		assign_slot(next_slot, Preset.TOUCH_TWIN_STICK, -1)
		next_slot += 1

	if next_slot < target_count:
		assign_slot(next_slot, Preset.KEYBOARD_P1, -1)
		next_slot += 1

	if next_slot < target_count:
		assign_slot(next_slot, Preset.KEYBOARD_P2, -1)
		next_slot += 1


func _is_preset_assigned_other(p_preset: int, exclude_slot: int) -> bool:
	for s: PlayerSlot in slots:
		if s.slot_index != exclude_slot and s.preset == p_preset:
			return true
	return false


static func _is_hid_preset(p_preset: int) -> bool:
	return (
		p_preset == Preset.T12_TWIN_STICK
		or p_preset == Preset.T12_SINGLE_STICK
		or p_preset == Preset.STANDARD_GAMEPAD
	)


# ==============================================================================
# PROFILE STORAGE & PERSISTENT JSON SAVE / LOAD
# ==============================================================================

func store_profile(profile: T12Profile) -> String:
	if profile == null:
		return ""
	var key: String = profile.profile_key.strip_edges()
	if key == "":
		key = make_profile_key(profile.device_name, profile.device_guid)
	if key == "":
		key = "default_%d" % profile.preset
	var copy: T12Profile = profile.clone()
	copy.profile_key = key
	profiles[key] = copy
	return key


func find_profile(device_name: String, device_guid: String = "") -> T12Profile:
	var exact_key: String = make_profile_key(device_name, device_guid)
	if exact_key != "" and profiles.has(exact_key):
		return profiles[exact_key] as T12Profile
	var clean_guid: String = device_guid.strip_edges()
	if clean_guid != "" and profiles.has(clean_guid):
		return profiles[clean_guid] as T12Profile
	var clean_name: String = device_name.strip_edges()
	if clean_name != "" and profiles.has(clean_name):
		return profiles[clean_name] as T12Profile
	# Fallback search by matching GUID or device_name fields
	for k: Variant in profiles.keys():
		var p: T12Profile = profiles[k] as T12Profile
		if clean_guid != "" and p.device_guid == clean_guid:
			return p
	for k: Variant in profiles.keys():
		var p: T12Profile = profiles[k] as T12Profile
		if clean_name != "" and p.device_name == clean_name:
			return p
	return null


func save_profiles(path: String = DEFAULT_PROFILES_PATH) -> Error:
	var serialized: Dictionary = {}
	for key: Variant in profiles.keys():
		var p: T12Profile = profiles[key] as T12Profile
		if p != null:
			serialized[String(key)] = p.to_dict()

	var payload: Dictionary = {
		"version": 1,
		"profiles": serialized,
	}
	var json_text: String = JSON.stringify(payload, "\t")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(json_text)
	file.close()
	return OK


func load_profiles(path: String = DEFAULT_PROFILES_PATH) -> Error:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()
	var text: String = file.get_as_text()
	file.close()

	var parser := JSON.new()
	var parse_err: Error = parser.parse(text)
	if parse_err != OK:
		return parse_err
	var root: Variant = parser.data
	if not (root is Dictionary):
		return ERR_PARSE_ERROR
	var root_dict: Dictionary = root as Dictionary
	var raw_profiles: Variant = root_dict.get("profiles", {})
	if not (raw_profiles is Dictionary):
		return ERR_PARSE_ERROR

	profiles.clear()
	var prof_dict: Dictionary = raw_profiles as Dictionary
	for key: Variant in prof_dict.keys():
		var entry: Variant = prof_dict[key]
		if entry is Dictionary:
			var loaded: T12Profile = T12Profile.from_dict(entry as Dictionary)
			if loaded.profile_key == "":
				loaded.profile_key = String(key)
			profiles[String(key)] = loaded

	# Refresh profiles on currently assigned HID slots if matching
	for slot: PlayerSlot in slots:
		if _is_hid_preset(slot.preset) and slot.device_id >= 0:
			var dname: String = _get_joy_name(slot.device_id)
			var dguid: String = _get_joy_guid(slot.device_id)
			var match_p: T12Profile = find_profile(dname, dguid)
			if match_p != null:
				slot.profile = match_p.clone()
				slot.preset = match_p.preset
				_prime_slot_aux_governor(slot)

	return OK


# ==============================================================================
# TOUCH TWIN-STICK & KEYBOARD EVENT INJECTION
# ==============================================================================

func set_touch_state(
	p_throttle_active: bool,
	p_throttle_val: float,
	p_steer_active: bool,
	p_steer_val: float
) -> void:
	touch_throttle_active = p_throttle_active
	touch_throttle_raw = clampf(p_throttle_val, -1.0, 1.0)
	touch_steer_active = p_steer_active
	touch_steer_raw = clampf(p_steer_val, -1.0, 1.0)


func set_touch_throttle(active: bool, raw_val: float) -> void:
	touch_throttle_active = active
	touch_throttle_raw = clampf(raw_val, -1.0, 1.0)


func set_touch_steer(active: bool, raw_val: float) -> void:
	touch_steer_active = active
	touch_steer_raw = clampf(raw_val, -1.0, 1.0)


func set_touch_powerup(pressed: bool) -> void:
	if pressed and not touch_powerup_held:
		_touch_powerup_queued = true
	touch_powerup_held = pressed


func trigger_touch_powerup() -> void:
	_touch_powerup_queued = true


func trigger_touch_camera() -> void:
	_touch_camera_queued = true


func trigger_touch_reset() -> void:
	_touch_reset_queued = true


func trigger_touch_governor_direct(gov_index: int) -> void:
	_touch_gov_direct_queued = clampi(gov_index, 0, 3)


func trigger_touch_governor_step(delta: int) -> void:
	_touch_gov_step_queued = clampi(delta, -1, 1)


## Optional event hook so Right Shift is strictly separated from Left Shift for Player 2.
func handle_input_event(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.keycode == KEY_SHIFT:
			_has_seen_shift_location = true
			if ke.location == KEY_LOCATION_RIGHT:
				_right_shift_held = ke.pressed


# ==============================================================================
# VIRTUAL HARDWARE INJECTION (HEADLESS TESTING & T12 SIMULATION)
# ==============================================================================

func register_virtual_joypad(
	device_id: int,
	device_name: String,
	device_guid: String = "",
	axis_count: int = DEFAULT_AXIS_COUNT
) -> VirtualJoypad:
	use_virtual_devices = true
	var vj := VirtualJoypad.new(device_id, device_name, device_guid, axis_count)
	_virtual_joypads[device_id] = vj
	on_joy_connection_changed(device_id, true)
	return vj


func unregister_virtual_joypad(device_id: int) -> void:
	if _virtual_joypads.has(device_id):
		_virtual_joypads.erase(device_id)
		on_joy_connection_changed(device_id, false)


func clear_virtual_joypads() -> void:
	var ids: Array[int] = []
	for k: Variant in _virtual_joypads.keys():
		ids.append(int(k))
	for id: int in ids:
		unregister_virtual_joypad(id)


func set_virtual_axes(device_id: int, axes: PackedFloat32Array) -> void:
	if not _virtual_joypads.has(device_id):
		return
	var vj: VirtualJoypad = _virtual_joypads[device_id] as VirtualJoypad
	vj.axes = axes.duplicate()


func set_virtual_axis(device_id: int, axis_idx: int, value: float) -> void:
	if not _virtual_joypads.has(device_id) or axis_idx < 0:
		return
	var vj: VirtualJoypad = _virtual_joypads[device_id] as VirtualJoypad
	if axis_idx >= vj.axes.size():
		var old_size: int = vj.axes.size()
		vj.axes.resize(axis_idx + 1)
		for i: int in range(old_size, vj.axes.size()):
			vj.axes[i] = 0.0
	vj.axes[axis_idx] = clampf(value, -1.0, 1.0)


func set_virtual_button(device_id: int, button_idx: int, pressed: bool) -> void:
	if not _virtual_joypads.has(device_id) or button_idx < 0:
		return
	var vj: VirtualJoypad = _virtual_joypads[device_id] as VirtualJoypad
	vj.buttons[button_idx] = pressed


func set_virtual_key(keycode: int, pressed: bool) -> void:
	_virtual_keys[keycode] = pressed


func clear_virtual_keys() -> void:
	_virtual_keys.clear()
	_right_shift_held = false


func get_raw_axes(device_id: int, axis_count: int = DEFAULT_AXIS_COUNT) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(maxi(axis_count, 1))
	out.fill(0.0)
	if device_id < 0:
		return out
	for i: int in range(out.size()):
		out[i] = _get_joy_axis(device_id, i)
	return out


# ==============================================================================
# POLLING (SINGLE SLOT & ALL 4 LOCAL SLOTS)
# ==============================================================================

func poll_all() -> Array[ControlFrame]:
	var frames: Array[ControlFrame] = []
	for i: int in range(MAX_LOCAL_PLAYERS):
		frames.append(poll_slot(i))
	return frames


func poll_slot(
	slot_idx: int,
	throttle_dr_override: float = -1.0,
	steer_dr_override: float = -1.0
) -> ControlFrame:
	var frame := ControlFrame.new()
	frame.player_slot = slot_idx
	if slot_idx < 0 or slot_idx >= MAX_LOCAL_PLAYERS:
		return frame

	var slot: PlayerSlot = slots[slot_idx]
	var t_dr: float = slot.throttle_dual_rate if throttle_dr_override < 0.0 else throttle_dr_override
	var s_dr: float = slot.steer_dual_rate if steer_dr_override < 0.0 else steer_dr_override

	match slot.preset:
		Preset.NONE:
			frame.source_label = "NONE"
			frame.connected = false
			return frame
		Preset.T12_TWIN_STICK, Preset.T12_SINGLE_STICK, Preset.STANDARD_GAMEPAD:
			_poll_hid_slot(slot, frame, t_dr, s_dr)
			# Solo convenience fallback on Slot 0 if no other slot owns Keyboard P1 / Touch
			if slot_idx == 0:
				if allow_p1_keyboard_fallback and not _is_preset_assigned_other(Preset.KEYBOARD_P1, 0):
					_merge_keyboard_p1_fallback(slot, frame, t_dr, s_dr)
				if allow_p1_touch_fallback and not _is_preset_assigned_other(Preset.TOUCH_TWIN_STICK, 0):
					_merge_touch_fallback(frame, t_dr, s_dr)
		Preset.KEYBOARD_P1:
			_poll_keyboard_p1(slot, frame, t_dr, s_dr)
			if slot_idx == 0 and allow_p1_touch_fallback and not _is_preset_assigned_other(Preset.TOUCH_TWIN_STICK, 0):
				_merge_touch_fallback(frame, t_dr, s_dr)
		Preset.KEYBOARD_P2:
			_poll_keyboard_p2(slot, frame, t_dr, s_dr)
		Preset.TOUCH_TWIN_STICK:
			_poll_touch(slot, frame, t_dr, s_dr)
			if slot_idx == 0 and allow_p1_keyboard_fallback and not _is_preset_assigned_other(Preset.KEYBOARD_P1, 0):
				_merge_keyboard_p1_fallback(slot, frame, t_dr, s_dr)

	return frame


func _poll_hid_slot(
	slot: PlayerSlot,
	frame: ControlFrame,
	t_dr: float,
	s_dr: float
) -> void:
	frame.source_label = preset_label(slot.preset)
	frame.device_id = slot.device_id
	if slot.device_id < 0 or not _is_device_connected(slot.device_id) or slot.profile == null:
		frame.connected = false
		return

	frame.connected = true
	var p: T12Profile = slot.profile
	var dev_id: int = slot.device_id

	# Reverse switch/hold for ratcheted Mode 2 T12 throttle
	var rev_engaged: bool = false
	if p.ratcheted_throttle:
		if p.reverse_axis_index >= 0 and _get_joy_axis(dev_id, p.reverse_axis_index) > 0.5:
			rev_engaged = true
		if p.reverse_button >= 0 and _is_joy_button_pressed(dev_id, p.reverse_button):
			rev_engaged = true

	var raw_t: float = _get_joy_axis(dev_id, p.throttle_axis.axis_index)
	var cond_t: float = condition_profile_throttle(raw_t, p, rev_engaged, t_dr)

	# Standard gamepad RT/LT analog trigger fallback when left stick Y is neutral
	if p.use_gamepad_triggers and absf(cond_t) < 0.001:
		var rt: float = clampf(_get_joy_axis(dev_id, JOY_AXIS_TRIGGER_RIGHT), 0.0, 1.0)
		var lt: float = clampf(_get_joy_axis(dev_id, JOY_AXIS_TRIGGER_LEFT), 0.0, 1.0)
		var trig_raw: float = rt - lt
		if absf(trig_raw) > 0.001:
			raw_t = trig_raw
			cond_t = condition_axis(
				trig_raw, -1.0, 0.0, 1.0, false,
				p.throttle_axis.deadzone, p.throttle_axis.expo, t_dr
			)

	var raw_s: float = _get_joy_axis(dev_id, p.steer_axis.axis_index)
	var cond_s: float = condition_profile_steer(raw_s, p, s_dr)

	# Optional alternate steer axis (e.g. Left Stick X on standard gamepad)
	if absf(cond_s) < 0.001 and p.alt_steer_axis_index >= 0:
		var alt_raw: float = _get_joy_axis(dev_id, p.alt_steer_axis_index)
		var alt_cond: float = condition_axis(
			alt_raw, -1.0, 0.0, 1.0, false,
			p.steer_axis.deadzone, p.steer_axis.expo, s_dr
		)
		if absf(alt_cond) > 0.001:
			raw_s = alt_raw
			cond_s = alt_cond

	frame.raw_throttle = raw_t
	frame.raw_steer = raw_s
	frame.throttle = cond_t
	frame.steer = cond_s

	# Power-up button or Aux Ch6 switch (rising edge + held)
	var pwr_now: bool = false
	if p.powerup_button >= 0 and _is_joy_button_pressed(dev_id, p.powerup_button):
		pwr_now = true
	if p.aux_powerup_axis >= 0 and _get_joy_axis(dev_id, p.aux_powerup_axis) > 0.5:
		pwr_now = true
	frame.powerup_held = pwr_now
	frame.powerup_pressed = pwr_now and not slot.prev_powerup
	slot.prev_powerup = pwr_now

	# Camera button or Aux switch
	var cam_now: bool = false
	if p.camera_button >= 0 and _is_joy_button_pressed(dev_id, p.camera_button):
		cam_now = true
	if p.aux_camera_axis >= 0 and _get_joy_axis(dev_id, p.aux_camera_axis) > 0.5:
		cam_now = true
	frame.camera_pressed = cam_now and not slot.prev_camera
	slot.prev_camera = cam_now

	# Reset button or Aux switch
	var rst_now: bool = false
	if p.reset_button >= 0 and _is_joy_button_pressed(dev_id, p.reset_button):
		rst_now = true
	if p.preset == Preset.STANDARD_GAMEPAD and _is_joy_button_pressed(dev_id, JOY_BUTTON_BACK):
		rst_now = true
	if p.aux_reset_axis >= 0 and _get_joy_axis(dev_id, p.aux_reset_axis) > 0.5:
		rst_now = true
	frame.reset_pressed = rst_now and not slot.prev_reset
	slot.prev_reset = rst_now

	# Shoulder buttons governor step (standard gamepads)
	var gd_now: bool = p.gov_down_button >= 0 and _is_joy_button_pressed(dev_id, p.gov_down_button)
	var gu_now: bool = p.gov_up_button >= 0 and _is_joy_button_pressed(dev_id, p.gov_up_button)
	if gu_now and not slot.prev_gov_up:
		frame.governor_step += 1
	if gd_now and not slot.prev_gov_down:
		frame.governor_step -= 1
	slot.prev_gov_down = gd_now
	slot.prev_gov_up = gu_now

	# T12 Aux Ch5 3-position / 4-position speed governor switch
	if p.aux_governor_axis >= 0:
		var aux_v: float = _get_joy_axis(dev_id, p.aux_governor_axis)
		var mapped: int = decode_aux_governor(aux_v, p.aux_governor_positions)
		if slot.last_aux_gov < 0:
			slot.last_aux_gov = mapped
		elif mapped != slot.last_aux_gov:
			frame.governor_direct = mapped
			slot.last_aux_gov = mapped


func _poll_keyboard_p1(
	slot: PlayerSlot,
	frame: ControlFrame,
	t_dr: float,
	s_dr: float
) -> void:
	frame.source_label = "KEYBOARD P1"
	frame.connected = true

	var kb_t: float = 0.0
	if _is_key_pressed(KEY_W) or _is_key_pressed(KEY_UP):
		kb_t += 1.0
	if _is_key_pressed(KEY_S) or _is_key_pressed(KEY_DOWN):
		kb_t -= 1.0

	var kb_s: float = 0.0
	if _is_key_pressed(KEY_D) or _is_key_pressed(KEY_RIGHT):
		kb_s += 1.0
	if _is_key_pressed(KEY_A) or _is_key_pressed(KEY_LEFT):
		kb_s -= 1.0

	frame.raw_throttle = kb_t
	frame.raw_steer = kb_s
	frame.throttle = condition_axis(kb_t, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, t_dr)
	frame.steer = condition_axis(kb_s, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, s_dr)

	var pwr_now: bool = _is_key_pressed(KEY_SPACE)
	frame.powerup_held = pwr_now
	frame.powerup_pressed = pwr_now and not slot.prev_powerup
	slot.prev_powerup = pwr_now

	var cam_now: bool = _is_key_pressed(KEY_C)
	frame.camera_pressed = cam_now and not slot.prev_camera
	slot.prev_camera = cam_now

	var rst_now: bool = _is_key_pressed(KEY_R)
	frame.reset_pressed = rst_now and not slot.prev_reset
	slot.prev_reset = rst_now

	var g_now: bool = _is_key_pressed(KEY_G)
	if g_now and not slot.prev_gov_cycle:
		frame.governor_step = 1
		frame.governor_cycle = true
	slot.prev_gov_cycle = g_now

	var gov_keys: Array[int] = [KEY_1, KEY_2, KEY_3, KEY_4]
	for idx: int in range(4):
		var pressed_now: bool = _is_key_pressed(gov_keys[idx])
		if pressed_now and not slot.prev_gov_keys[idx]:
			frame.governor_direct = idx
		slot.prev_gov_keys[idx] = pressed_now


func _merge_keyboard_p1_fallback(
	slot: PlayerSlot,
	frame: ControlFrame,
	t_dr: float,
	s_dr: float
) -> void:
	var kb_t: float = 0.0
	if _is_key_pressed(KEY_W) or _is_key_pressed(KEY_UP):
		kb_t += 1.0
	if _is_key_pressed(KEY_S) or _is_key_pressed(KEY_DOWN):
		kb_t -= 1.0

	var kb_s: float = 0.0
	if _is_key_pressed(KEY_D) or _is_key_pressed(KEY_RIGHT):
		kb_s += 1.0
	if _is_key_pressed(KEY_A) or _is_key_pressed(KEY_LEFT):
		kb_s -= 1.0

	if (absf(kb_t) > 0.001 or absf(kb_s) > 0.001) and absf(frame.throttle) < 0.001 and absf(frame.steer) < 0.001:
		frame.raw_throttle = kb_t
		frame.raw_steer = kb_s
		frame.throttle = condition_axis(kb_t, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, t_dr)
		frame.steer = condition_axis(kb_s, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, s_dr)
		frame.source_label = "KEYBOARD P1"
		frame.connected = true

	var kb_pwr_now: bool = _is_key_pressed(KEY_SPACE)
	if kb_pwr_now:
		frame.powerup_held = true
	if kb_pwr_now and not slot.prev_kb_fallback_powerup:
		frame.powerup_pressed = true
	slot.prev_kb_fallback_powerup = kb_pwr_now

	var kb_cam_now: bool = _is_key_pressed(KEY_C)
	if kb_cam_now and not slot.prev_kb_fallback_camera:
		frame.camera_pressed = true
	slot.prev_kb_fallback_camera = kb_cam_now

	var kb_rst_now: bool = _is_key_pressed(KEY_R)
	if kb_rst_now and not slot.prev_kb_fallback_reset:
		frame.reset_pressed = true
	slot.prev_kb_fallback_reset = kb_rst_now

	var g_now: bool = _is_key_pressed(KEY_G)
	if g_now and not slot.prev_gov_cycle:
		frame.governor_step = 1
		frame.governor_cycle = true
	slot.prev_gov_cycle = g_now

	var gov_keys: Array[int] = [KEY_1, KEY_2, KEY_3, KEY_4]
	for idx: int in range(4):
		var pressed_now: bool = _is_key_pressed(gov_keys[idx])
		if pressed_now and not slot.prev_gov_keys[idx]:
			frame.governor_direct = idx
		slot.prev_gov_keys[idx] = pressed_now


func _poll_keyboard_p2(
	slot: PlayerSlot,
	frame: ControlFrame,
	t_dr: float,
	s_dr: float
) -> void:
	frame.source_label = "KEYBOARD P2"
	frame.connected = true

	var kb_t: float = 0.0
	if _is_key_pressed(KEY_I):
		kb_t += 1.0
	if _is_key_pressed(KEY_K):
		kb_t -= 1.0

	var kb_s: float = 0.0
	if _is_key_pressed(KEY_L):
		kb_s += 1.0
	if _is_key_pressed(KEY_J):
		kb_s -= 1.0

	frame.raw_throttle = kb_t
	frame.raw_steer = kb_s
	frame.throttle = condition_axis(kb_t, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, t_dr)
	frame.steer = condition_axis(kb_s, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, s_dr)

	var pwr_now: bool = _is_right_shift_pressed()
	frame.powerup_held = pwr_now
	frame.powerup_pressed = pwr_now and not slot.prev_powerup
	slot.prev_powerup = pwr_now


func _poll_touch(
	slot: PlayerSlot,
	frame: ControlFrame,
	t_dr: float,
	s_dr: float
) -> void:
	frame.source_label = "TOUCH RC"
	frame.connected = true

	if touch_throttle_active:
		frame.raw_throttle = touch_throttle_raw
		frame.throttle = condition_axis(touch_throttle_raw, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, t_dr)
	if touch_steer_active:
		frame.raw_steer = touch_steer_raw
		frame.steer = condition_axis(touch_steer_raw, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, s_dr)

	var pwr_now: bool = touch_powerup_held or _touch_powerup_queued
	frame.powerup_held = touch_powerup_held
	frame.powerup_pressed = _touch_powerup_queued or (touch_powerup_held and not slot.prev_powerup)
	slot.prev_powerup = touch_powerup_held
	_touch_powerup_queued = false

	if _touch_camera_queued:
		frame.camera_pressed = true
		_touch_camera_queued = false
	if _touch_reset_queued:
		frame.reset_pressed = true
		_touch_reset_queued = false
	if _touch_gov_direct_queued >= 0:
		frame.governor_direct = _touch_gov_direct_queued
		_touch_gov_direct_queued = -1
	if _touch_gov_step_queued != 0:
		frame.governor_step = _touch_gov_step_queued
		_touch_gov_step_queued = 0


func _merge_touch_fallback(frame: ControlFrame, t_dr: float, s_dr: float) -> void:
	if touch_throttle_active or touch_steer_active:
		if touch_throttle_active:
			frame.raw_throttle = touch_throttle_raw
			frame.throttle = condition_axis(touch_throttle_raw, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, t_dr)
		if touch_steer_active:
			frame.raw_steer = touch_steer_raw
			frame.steer = condition_axis(touch_steer_raw, -1.0, 0.0, 1.0, false, DEFAULT_DEADZONE, DEFAULT_EXPO, s_dr)
		frame.source_label = "TOUCH RC"
		frame.connected = true

	if _touch_powerup_queued:
		frame.powerup_pressed = true
		frame.powerup_held = true
		_touch_powerup_queued = false
	if _touch_camera_queued:
		frame.camera_pressed = true
		_touch_camera_queued = false
	if _touch_reset_queued:
		frame.reset_pressed = true
		_touch_reset_queued = false
	if _touch_gov_direct_queued >= 0:
		frame.governor_direct = _touch_gov_direct_queued
		_touch_gov_direct_queued = -1
	if _touch_gov_step_queued != 0:
		frame.governor_step += _touch_gov_step_queued
		_touch_gov_step_queued = 0


# ==============================================================================
# LOW-LEVEL HARDWARE ABSTRACTION (VIRTUAL OR OS INPUT)
# ==============================================================================

func _get_connected_joypads() -> PackedInt32Array:
	if use_virtual_devices:
		var ids := PackedInt32Array()
		for k: Variant in _virtual_joypads.keys():
			ids.append(int(k))
		ids.sort()
		return ids
	return Input.get_connected_joypads()


func _is_device_connected(device_id: int) -> bool:
	if use_virtual_devices:
		return _virtual_joypads.has(device_id)
	return Input.get_connected_joypads().has(device_id)


func _get_joy_name(device_id: int) -> String:
	if use_virtual_devices:
		if _virtual_joypads.has(device_id):
			return (_virtual_joypads[device_id] as VirtualJoypad).name
		return "Unknown"
	return Input.get_joy_name(device_id)


func _get_joy_guid(device_id: int) -> String:
	if use_virtual_devices:
		if _virtual_joypads.has(device_id):
			return (_virtual_joypads[device_id] as VirtualJoypad).guid
		return ""
	return Input.get_joy_guid(device_id)


func _get_joy_axis(device_id: int, axis_idx: int) -> float:
	if axis_idx < 0:
		return 0.0
	if use_virtual_devices:
		if not _virtual_joypads.has(device_id):
			return 0.0
		var vj: VirtualJoypad = _virtual_joypads[device_id] as VirtualJoypad
		if axis_idx < vj.axes.size():
			return vj.axes[axis_idx]
		return 0.0
	return Input.get_joy_axis(device_id, axis_idx)


func _is_joy_button_pressed(device_id: int, button_idx: int) -> bool:
	if button_idx < 0:
		return false
	if use_virtual_devices:
		if not _virtual_joypads.has(device_id):
			return false
		var vj: VirtualJoypad = _virtual_joypads[device_id] as VirtualJoypad
		return bool(vj.buttons.get(button_idx, false))
	return Input.is_joy_button_pressed(device_id, button_idx)


func _is_key_pressed(keycode: int) -> bool:
	if _virtual_keys.has(keycode):
		return bool(_virtual_keys[keycode])
	if use_virtual_devices:
		return false
	return Input.is_key_pressed(keycode as Key)


func _is_right_shift_pressed() -> bool:
	if _virtual_keys.has(KEY_SHIFT):
		return bool(_virtual_keys[KEY_SHIFT])
	if use_virtual_devices:
		return false
	if _has_seen_shift_location:
		return _right_shift_held
	return Input.is_key_pressed(KEY_SHIFT)
