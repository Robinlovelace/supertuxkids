class_name CalibrationWizard
extends RefCounted

## Interactive 4-step (+ live test drive) RC transmitter calibration state machine.
##
## Steps (matching docs/GAME_DESIGN.md Section 2):
##   Step 0 HANDS_OFF:       Captures resting centre/bottom values over 0.5 s and
##                           flags potential ratcheted (non-spring-centred) axes.
##   Step 1 STIR_CIRCLES:    Records actual per-axis [min, max] bounds across all axes.
##   Step 2 ASSIGN_THROTTLE: Detects dominant moved axis for "Push Throttle UP",
##                           determines inversion, and detects ratcheted vs spring-centred.
##   Step 3 ASSIGN_STEER:    Detects dominant moved axis (excluding throttle axis) for
##                           "Push Steer RIGHT" and determines inversion.
##   Step 4 TEST_DRIVE:      Produces a live calibrated T12Profile + live conditioned
##                           throttle/steer preview ready to verify and save.

const T12 = preload("t12_input.gd")

signal step_changed(new_step: int, title: String)
signal calibration_ready(profile: T12.T12Profile)

enum Step {
	HANDS_OFF = 0,
	STIR_CIRCLES = 1,
	ASSIGN_THROTTLE = 2,
	ASSIGN_STEER = 3,
	TEST_DRIVE = 4,
}

const DEFAULT_HANDS_OFF_DURATION: float = 0.5
const DEFAULT_ASSIGN_HOLD_DURATION: float = 0.35
const ASSIGN_MOVE_THRESHOLD: float = 0.45
const RATCHET_HIGH_BASE_THRESHOLD: float = 0.80
const RATCHET_POLE_AWAY_GAIN: float = 0.15
const RATCHET_POLE_MIN_DIST: float = 1.25
const MIN_STIR_SPAN_READY: float = 1.0
const TARGET_STIR_SPAN: float = 1.5
const RATCHET_REST_FRACTION: float = 0.22
const RATCHET_RAW_REST_THRESHOLD: float = 0.65

# Configuration knobs
var hands_off_duration: float = DEFAULT_HANDS_OFF_DURATION
var assign_hold_duration: float = DEFAULT_ASSIGN_HOLD_DURATION
var auto_advance_stir: bool = false
var stir_auto_hold_duration: float = 0.35

# Target device metadata
var device_name: String = ""
var device_guid: String = ""
var axis_count: int = T12.DEFAULT_AXIS_COUNT
var base_preset: int = T12.Preset.T12_TWIN_STICK

# State machine readouts (directly consumable by UI)
var step: Step = Step.HANDS_OFF
var progress: float = 0.0
var title_text: String = ""
var status_text: String = ""
var step_elapsed: float = 0.0

# Live per-axis telemetry
var active_axes: PackedFloat32Array = PackedFloat32Array()
var rest_values: PackedFloat32Array = PackedFloat32Array()
var step_baseline: PackedFloat32Array = PackedFloat32Array()
var axis_min: PackedFloat32Array = PackedFloat32Array()
var axis_max: PackedFloat32Array = PackedFloat32Array()
var axis_rest_extreme_flags: Array[bool] = []

# Detected assignment results
var detected_throttle_axis: int = -1
var detected_throttle_inverted: bool = false
var detected_ratcheted_throttle: bool = false
var detected_steer_axis: int = -1
var detected_steer_inverted: bool = false

# Live Step 4 Test Drive preview
var built_profile: T12.T12Profile = null
var preview_raw_throttle: float = 0.0
var preview_raw_steer: float = 0.0
var preview_throttle: float = 0.0
var preview_steer: float = 0.0

# Internal accumulators
var _rest_sums: PackedFloat64Array = PackedFloat64Array()
var _rest_samples: int = 0
var _stir_full_hold: float = 0.0
var _candidate_axis: int = -1
var _candidate_sign: float = 0.0
var _assign_hold: float = 0.0


func _init() -> void:
	start("RC Controller", "", T12.DEFAULT_AXIS_COUNT)


func start(
	p_device_name: String,
	p_device_guid: String = "",
	p_axis_count: int = T12.DEFAULT_AXIS_COUNT,
	p_preset: int = -1
) -> void:
	device_name = p_device_name
	device_guid = p_device_guid
	axis_count = clampi(p_axis_count, 2, 16)
	if p_preset >= 0:
		base_preset = p_preset
	else:
		base_preset = (
			T12.Preset.T12_TWIN_STICK
			if T12.is_rc_transmitter_name(device_name)
			else T12.Preset.STANDARD_GAMEPAD
		)
	reset()


func reset() -> void:
	step = Step.HANDS_OFF
	progress = 0.0
	step_elapsed = 0.0

	active_axes.resize(axis_count)
	active_axes.fill(0.0)
	rest_values.resize(axis_count)
	rest_values.fill(0.0)
	step_baseline.resize(axis_count)
	step_baseline.fill(0.0)
	axis_min.resize(axis_count)
	axis_min.fill(0.0)
	axis_max.resize(axis_count)
	axis_max.fill(0.0)
	axis_rest_extreme_flags.clear()
	for _i: int in range(axis_count):
		axis_rest_extreme_flags.append(false)

	_rest_sums.resize(axis_count)
	_rest_sums.fill(0.0)
	_rest_samples = 0
	_stir_full_hold = 0.0
	_candidate_axis = -1
	_candidate_sign = 0.0
	_assign_hold = 0.0

	detected_throttle_axis = -1
	detected_throttle_inverted = false
	detected_ratcheted_throttle = false
	detected_steer_axis = -1
	detected_steer_inverted = false

	built_profile = null
	preview_raw_throttle = 0.0
	preview_raw_steer = 0.0
	preview_throttle = 0.0
	preview_steer = 0.0

	_refresh_step_copy()
	step_changed.emit(int(step), title_text)


func restart_step() -> void:
	step_elapsed = 0.0
	progress = 0.0
	_candidate_axis = -1
	_candidate_sign = 0.0
	_assign_hold = 0.0
	_stir_full_hold = 0.0
	match step:
		Step.HANDS_OFF:
			_rest_sums.fill(0.0)
			_rest_samples = 0
		Step.STIR_CIRCLES:
			for i: int in range(axis_count):
				axis_min[i] = rest_values[i]
				axis_max[i] = rest_values[i]
		Step.ASSIGN_THROTTLE:
			detected_throttle_axis = -1
			detected_throttle_inverted = false
			_capture_step_baseline()
		Step.ASSIGN_STEER:
			detected_steer_axis = -1
			detected_steer_inverted = false
			_capture_step_baseline()
		Step.TEST_DRIVE:
			pass
	_refresh_step_copy()


## Feeds one frame of raw controller axes (length >= 2) and timestep dt (seconds).
func update(raw_axes: PackedFloat32Array, dt: float) -> void:
	var safe_dt: float = clampf(dt, 0.0, 0.25)
	if raw_axes.size() > axis_count and step == Step.HANDS_OFF and _rest_samples == 0:
		axis_count = clampi(raw_axes.size(), 2, 16)
		reset()

	for i: int in range(axis_count):
		active_axes[i] = clampf(raw_axes[i], -1.0, 1.0) if i < raw_axes.size() else 0.0

	step_elapsed += safe_dt

	match step:
		Step.HANDS_OFF:
			_update_hands_off()
		Step.STIR_CIRCLES:
			_update_stir_circles(safe_dt)
		Step.ASSIGN_THROTTLE:
			_update_assign_throttle(safe_dt)
		Step.ASSIGN_STEER:
			_update_assign_steer(safe_dt)
		Step.TEST_DRIVE:
			_update_test_drive()


func _update_hands_off() -> void:
	_rest_samples += 1
	for i: int in range(axis_count):
		_rest_sums[i] += active_axes[i]
		rest_values[i] = float(_rest_sums[i] / float(_rest_samples))

	progress = clampf(step_elapsed / maxf(hands_off_duration, 0.01), 0.0, 1.0)
	status_text = "Hands off both sticks! Measuring centre... %d%%" % int(round(progress * 100.0))

	if step_elapsed >= hands_off_duration and _rest_samples >= 1:
		var any_extreme: bool = false
		for i: int in range(axis_count):
			axis_min[i] = rest_values[i]
			axis_max[i] = rest_values[i]
			var is_extreme: bool = absf(rest_values[i]) >= RATCHET_RAW_REST_THRESHOLD
			axis_rest_extreme_flags[i] = is_extreme
			if is_extreme:
				any_extreme = true
		# Preliminary hint before Step 2 identifies the exact throttle axis
		detected_ratcheted_throttle = any_extreme
		_enter_step(Step.STIR_CIRCLES)


func _update_stir_circles(dt: float) -> void:
	var spans: Array[float] = []
	spans.resize(axis_count)
	for i: int in range(axis_count):
		axis_min[i] = minf(axis_min[i], active_axes[i])
		axis_max[i] = maxf(axis_max[i], active_axes[i])
		spans[i] = axis_max[i] - axis_min[i]

	var sorted_spans: Array[float] = spans.duplicate()
	sorted_spans.sort()
	sorted_spans.reverse()
	var top1: float = sorted_spans[0] if sorted_spans.size() >= 1 else 0.0
	var top2: float = sorted_spans[1] if sorted_spans.size() >= 2 else 0.0
	var cov1: float = clampf(top1 / TARGET_STIR_SPAN, 0.0, 1.0)
	var cov2: float = clampf(top2 / TARGET_STIR_SPAN, 0.0, 1.0)
	progress = (cov1 + cov2) * 0.5

	var ready_axes: int = get_stirred_axis_count()
	if ready_axes >= 2:
		status_text = "Great! Full stick range recorded on %d axes. Click Next when ready." % ready_axes
		if auto_advance_stir and progress >= 0.95:
			_stir_full_hold += dt
			if _stir_full_hold >= stir_auto_hold_duration:
				_enter_step(Step.ASSIGN_THROTTLE)
	else:
		status_text = "Sweep full range on sticks (or wheel L/R + trigger pull & push forward) (%d%%)" % int(round(progress * 100.0))


func _find_dominant_assign_axis(exclude_axis: int, allow_ratchet_pole_nudge: bool) -> Dictionary:
	var best_idx: int = -1
	var best_gain: float = 0.0
	var best_sign: float = 0.0

	for i: int in range(axis_count):
		if i == exclude_axis:
			continue
		var rest_val: float = rest_values[i] if i < rest_values.size() else 0.0
		var base_val: float = step_baseline[i] if i < step_baseline.size() else rest_val
		var cur_val: float = active_axes[i]

		var val_from_rest: float = cur_val - rest_val
		var base_from_rest: float = base_val - rest_val
		var val_dist: float = absf(val_from_rest)
		var base_dist: float = absf(base_from_rest)

		# Reset baseline to rest if the axis crossed through Step 0 rest to the opposite side,
		# and ratchet baseline toward rest whenever a deflected stick is released/lowered.
		# This guarantees releasing a stick back to centre NEVER registers as an inverted move!
		if val_from_rest * base_from_rest < 0.0:
			if i < step_baseline.size():
				step_baseline[i] = rest_val
			base_from_rest = 0.0
			base_dist = 0.0
		elif val_dist < base_dist:
			if i < step_baseline.size():
				step_baseline[i] = cur_val
			base_from_rest = val_from_rest
			base_dist = val_dist

		if val_dist < ASSIGN_MOVE_THRESHOLD:
			continue

		var away_gain: float = val_dist - base_dist
		var required_gain: float = ASSIGN_MOVE_THRESHOLD
		if (
			allow_ratchet_pole_nudge
			and i < axis_rest_extreme_flags.size()
			and axis_rest_extreme_flags[i]
			and base_dist >= RATCHET_HIGH_BASE_THRESHOLD
			and val_dist >= RATCHET_POLE_MIN_DIST
		):
			# Ratcheted throttle left partially high after Step 1 has limited headroom to the opposite pole
			required_gain = RATCHET_POLE_AWAY_GAIN

		if away_gain >= required_gain and away_gain > best_gain:
			best_gain = away_gain
			best_idx = i
			best_sign = signf(val_from_rest)

	return {
		"axis": best_idx,
		"gain": best_gain,
		"sign": best_sign,
	}


func _update_assign_throttle(dt: float) -> void:
	_expand_bounds_from_active()
	var dom: Dictionary = _find_dominant_assign_axis(-1, true)
	var best_idx: int = int(dom["axis"])
	var dir_sign: float = float(dom["sign"])

	if best_idx >= 0 and dir_sign != 0.0:
		if best_idx == _candidate_axis and dir_sign == _candidate_sign:
			_assign_hold += dt
		else:
			_candidate_axis = best_idx
			_candidate_sign = dir_sign
			_assign_hold = dt

		progress = clampf(_assign_hold / maxf(assign_hold_duration, 0.01), 0.0, 1.0)
		status_text = "Hold Throttle UP on Axis %d... %d%%" % [best_idx + 1, int(round(progress * 100.0))]

		if _assign_hold >= assign_hold_duration:
			detected_throttle_axis = _candidate_axis
			# Pushing UP should map to +1.0; if raw moved negatively from rest, invert it
			detected_throttle_inverted = (_candidate_sign < 0.0)
			detected_ratcheted_throttle = _classify_throttle_ratcheted(
				detected_throttle_axis,
				detected_throttle_inverted
			)
			_enter_step(Step.ASSIGN_STEER)
	else:
		_candidate_axis = -1
		_candidate_sign = 0.0
		_assign_hold = 0.0
		progress = 0.0
		status_text = "Move THROTTLE to FORWARD (push stick UP or pull trigger) and hold briefly."


func _update_assign_steer(dt: float) -> void:
	_expand_bounds_from_active()
	var dom: Dictionary = _find_dominant_assign_axis(detected_throttle_axis, false)
	var best_idx: int = int(dom["axis"])
	var dir_sign: float = float(dom["sign"])

	if best_idx >= 0 and dir_sign != 0.0:
		if best_idx == _candidate_axis and dir_sign == _candidate_sign:
			_assign_hold += dt
		else:
			_candidate_axis = best_idx
			_candidate_sign = dir_sign
			_assign_hold = dt

		progress = clampf(_assign_hold / maxf(assign_hold_duration, 0.01), 0.0, 1.0)
		status_text = "Hold Steer RIGHT on Axis %d... %d%%" % [best_idx + 1, int(round(progress * 100.0))]

		if _assign_hold >= assign_hold_duration:
			detected_steer_axis = _candidate_axis
			# Pushing RIGHT should map to +1.0 (Orange); if raw moved negatively, invert it
			detected_steer_inverted = (_candidate_sign < 0.0)
			built_profile = apply_to_profile()
			_enter_step(Step.TEST_DRIVE)
			calibration_ready.emit(built_profile)
	else:
		_candidate_axis = -1
		_candidate_sign = 0.0
		_assign_hold = 0.0
		progress = 0.0
		status_text = "Now push your STEERING stick RIGHT (Orange) and hold briefly."


func _update_test_drive() -> void:
	if built_profile == null:
		built_profile = apply_to_profile()
	var t_idx: int = built_profile.throttle_axis.axis_index
	var s_idx: int = built_profile.steer_axis.axis_index
	preview_raw_throttle = active_axes[t_idx] if (t_idx >= 0 and t_idx < active_axes.size()) else 0.0
	preview_raw_steer = active_axes[s_idx] if (s_idx >= 0 and s_idx < active_axes.size()) else 0.0
	# Expand measured bounds if the user pushes further during Test Drive (e.g. reverse on pistol trigger)
	if t_idx >= 0 and t_idx < axis_count:
		axis_min[t_idx] = minf(axis_min[t_idx], preview_raw_throttle)
		axis_max[t_idx] = maxf(axis_max[t_idx], preview_raw_throttle)
		built_profile.throttle_axis.min_val = minf(built_profile.throttle_axis.min_val, preview_raw_throttle)
		built_profile.throttle_axis.max_val = maxf(built_profile.throttle_axis.max_val, preview_raw_throttle)
	if s_idx >= 0 and s_idx < axis_count:
		axis_min[s_idx] = minf(axis_min[s_idx], preview_raw_steer)
		axis_max[s_idx] = maxf(axis_max[s_idx], preview_raw_steer)
		built_profile.steer_axis.min_val = minf(built_profile.steer_axis.min_val, preview_raw_steer)
		built_profile.steer_axis.max_val = maxf(built_profile.steer_axis.max_val, preview_raw_steer)
	preview_throttle = T12.condition_profile_throttle(preview_raw_throttle, built_profile, false, 1.0)
	preview_steer = T12.condition_profile_steer(preview_raw_steer, built_profile, 1.0)
	progress = 1.0
	var mode_tag: String = "Ratcheted" if built_profile.ratcheted_throttle else "Spring Fwd/Rev"
	status_text = "Test drive! Try Forward, Reverse & Steer  |  Throttle (%s): %+d%%  |  Steer: %+d%%" % [
		mode_tag,
		int(round(preview_throttle * 100.0)),
		int(round(preview_steer * 100.0)),
	]


func toggle_throttle_inverted() -> void:
	detected_throttle_inverted = not detected_throttle_inverted
	if built_profile != null:
		built_profile.throttle_axis.inverted = detected_throttle_inverted
		_update_test_drive()


func toggle_steer_inverted() -> void:
	detected_steer_inverted = not detected_steer_inverted
	if built_profile != null:
		built_profile.steer_axis.inverted = detected_steer_inverted
		_update_test_drive()


func toggle_ratcheted_throttle() -> void:
	detected_ratcheted_throttle = not detected_ratcheted_throttle
	if built_profile != null:
		built_profile = apply_to_profile()
		_update_test_drive()


func _expand_bounds_from_active() -> void:
	for i: int in range(axis_count):
		axis_min[i] = minf(axis_min[i], active_axes[i])
		axis_max[i] = maxf(axis_max[i], active_axes[i])


func _classify_throttle_ratcheted(axis_idx: int, inverted: bool) -> bool:
	if axis_idx < 0 or axis_idx >= axis_count:
		return false
	var rest_val: float = rest_values[axis_idx]
	# A genuine ratcheted Mode 2 throttle rests physically at a pole (-1 or +1),
	# never near neutral centre (0.0). A spring-centred pistol-grip trigger (e.g.
	# RadioMaster MT12) or gamepad stick whose reverse half was not swept in Step 2
	# rests near 0.0 and MUST NOT be misclassified as ratcheted (which clamps reverse to 0).
	if absf(rest_val) < RATCHET_RAW_REST_THRESHOLD:
		return false
	var lo: float = axis_min[axis_idx]
	var hi: float = axis_max[axis_idx]
	var span: float = hi - lo
	if span < 0.25:
		return true
	var rest_frac: float = clampf((rest_val - lo) / span, 0.0, 1.0)
	if inverted:
		# Inverted axis: physical bottom stop sits near hi (rest_frac near 1.0)
		return rest_frac >= (1.0 - RATCHET_REST_FRACTION)
	# Non-inverted axis: physical bottom stop sits near lo (rest_frac near 0.0)
	return rest_frac <= RATCHET_REST_FRACTION


## Advances out of STIR_CIRCLES once >= 2 axes have meaningful travel (or force=true).
## On HANDS_OFF / ASSIGN_THROTTLE / ASSIGN_STEER with force=true (Skip), advances
## cleanly to TEST_DRIVE with a valid default/partial built_profile.
func confirm_step(force: bool = false) -> bool:
	if step == Step.STIR_CIRCLES:
		if force or can_advance():
			_enter_step(Step.ASSIGN_THROTTLE)
			return true
		return false
	if force and step < Step.TEST_DRIVE:
		skip_to_defaults()
		return true
	return false


## Skips remaining calibration steps, builds a valid default/partial profile,
## and advances cleanly to Step.TEST_DRIVE ready for live preview and saving.
func skip_to_defaults() -> T12.T12Profile:
	built_profile = apply_to_profile()
	if step != Step.TEST_DRIVE:
		_enter_step(Step.TEST_DRIVE)
	calibration_ready.emit(built_profile)
	return built_profile


## Alias for skip_to_defaults() for callers referencing Test Drive directly.
func skip_to_test_drive() -> T12.T12Profile:
	return skip_to_defaults()


func can_advance() -> bool:
	if step == Step.STIR_CIRCLES:
		return get_stirred_axis_count() >= 2
	return step == Step.TEST_DRIVE


func get_stirred_axis_count() -> int:
	var count: int = 0
	for i: int in range(axis_count):
		if (axis_max[i] - axis_min[i]) >= MIN_STIR_SPAN_READY:
			count += 1
	return count


func is_complete() -> bool:
	return step == Step.TEST_DRIVE and built_profile != null


## Builds or updates a T12Profile with all measured bounds, axis bindings,
## inversion flags, and ratcheted throttle detection.
func apply_to_profile(target_profile: T12.T12Profile = null) -> T12.T12Profile:
	var profile: T12.T12Profile = (
		target_profile
		if target_profile != null
		else T12.T12Profile.make_preset(base_preset, device_name, device_guid)
	)
	profile.device_name = device_name
	profile.device_guid = device_guid
	profile.profile_key = T12.make_profile_key(device_name, device_guid)
	profile.preset = base_preset

	if detected_throttle_axis >= 0 and detected_throttle_axis < axis_count:
		var t_idx: int = detected_throttle_axis
		var t_lo: float = axis_min[t_idx]
		var t_hi: float = axis_max[t_idx]
		var t_center: float = clampf(rest_values[t_idx], -1.0, 1.0)
		if (t_hi - t_lo) < 0.2:
			t_lo = -1.0
			t_hi = 1.0
		if not detected_ratcheted_throttle:
			# Ensure both forward and reverse halves of a spring-centred throttle have
			# a smooth calibration span even if only one direction was swept in Step 2.
			var pos_span: float = t_hi - t_center
			var neg_span: float = t_center - t_lo
			if neg_span < 0.30:
				t_lo = clampf(t_center - maxf(pos_span, 0.95), -1.0, t_center - 0.50)
			if pos_span < 0.30:
				t_hi = clampf(t_center + maxf(neg_span, 0.95), t_center + 0.50, 1.0)
		profile.throttle_axis.axis_index = t_idx
		profile.throttle_axis.min_val = t_lo
		profile.throttle_axis.max_val = t_hi
		profile.throttle_axis.center_val = clampf(t_center, t_lo, t_hi)
		profile.throttle_axis.inverted = detected_throttle_inverted
		profile.ratcheted_throttle = detected_ratcheted_throttle

	if detected_steer_axis >= 0 and detected_steer_axis < axis_count:
		var s_idx: int = detected_steer_axis
		var s_lo: float = axis_min[s_idx]
		var s_hi: float = axis_max[s_idx]
		var s_center: float = clampf(rest_values[s_idx], -1.0, 1.0)
		if (s_hi - s_lo) < 0.2:
			s_lo = -1.0
			s_hi = 1.0
		var s_pos_span: float = s_hi - s_center
		var s_neg_span: float = s_center - s_lo
		if s_neg_span < 0.30:
			s_lo = clampf(s_center - maxf(s_pos_span, 0.95), -1.0, s_center - 0.50)
		if s_pos_span < 0.30:
			s_hi = clampf(s_center + maxf(s_neg_span, 0.95), s_center + 0.50, 1.0)
		profile.steer_axis.axis_index = s_idx
		profile.steer_axis.min_val = s_lo
		profile.steer_axis.max_val = s_hi
		profile.steer_axis.center_val = clampf(s_center, s_lo, s_hi)
		profile.steer_axis.inverted = detected_steer_inverted

	# Guard against throttle/steer colliding when partially skipped after throttle assignment
	if detected_throttle_axis >= 0 and detected_steer_axis < 0 and profile.steer_axis.axis_index == detected_throttle_axis:
		profile.steer_axis.axis_index = 1 if detected_throttle_axis == 0 else 0

	var primary_t: int = profile.throttle_axis.axis_index
	var primary_s: int = profile.steer_axis.axis_index

	# Clear ALL secondary axis bindings colliding with throttle or steer
	if profile.aux_governor_axis == primary_t or profile.aux_governor_axis == primary_s:
		profile.aux_governor_axis = -1
	if profile.aux_powerup_axis == primary_t or profile.aux_powerup_axis == primary_s:
		profile.aux_powerup_axis = -1
	if profile.reverse_axis_index == primary_t or profile.reverse_axis_index == primary_s:
		profile.reverse_axis_index = -1
	if profile.aux_reset_axis == primary_t or profile.aux_reset_axis == primary_s:
		profile.aux_reset_axis = -1
	if profile.aux_camera_axis == primary_t or profile.aux_camera_axis == primary_s:
		profile.aux_camera_axis = -1
	if profile.alt_steer_axis_index == primary_t or profile.alt_steer_axis_index == primary_s:
		profile.alt_steer_axis_index = -1

	# Clear gamepad trigger & alt-steer shortcuts whenever calibrating custom axes,
	# an RC transmitter, or any non-gamepad profile (e.g. generic "STM32 Joystick")
	var custom_calibrated: bool = (detected_throttle_axis >= 0 or detected_steer_axis >= 0)
	if custom_calibrated or base_preset != T12.Preset.STANDARD_GAMEPAD or T12.is_rc_transmitter_name(device_name):
		profile.alt_steer_axis_index = -1
		profile.use_gamepad_triggers = false

	profile.calibrated = (detected_throttle_axis >= 0 and detected_steer_axis >= 0)
	built_profile = profile
	return profile


func get_status_dict() -> Dictionary:
	return {
		"step": int(step),
		"step_name": Step.keys()[int(step)],
		"title": title_text,
		"status": status_text,
		"progress": progress,
		"can_advance": can_advance(),
		"is_complete": is_complete(),
		"active_axes": active_axes.duplicate(),
		"axis_min": axis_min.duplicate(),
		"axis_max": axis_max.duplicate(),
		"rest_values": rest_values.duplicate(),
		"throttle_axis": detected_throttle_axis,
		"throttle_inverted": detected_throttle_inverted,
		"ratcheted_throttle": detected_ratcheted_throttle,
		"steer_axis": detected_steer_axis,
		"steer_inverted": detected_steer_inverted,
		"preview_throttle": preview_throttle,
		"preview_steer": preview_steer,
		"preview_raw_throttle": preview_raw_throttle,
		"preview_raw_steer": preview_raw_steer,
	}


func _capture_step_baseline() -> void:
	step_baseline = active_axes.duplicate()
	if step_baseline.size() != axis_count:
		var old_sz: int = step_baseline.size()
		step_baseline.resize(axis_count)
		for i: int in range(old_sz, axis_count):
			step_baseline[i] = 0.0


func _enter_step(next_step: Step) -> void:
	step = next_step
	step_elapsed = 0.0
	progress = 1.0 if next_step == Step.TEST_DRIVE else 0.0
	_candidate_axis = -1
	_candidate_sign = 0.0
	_assign_hold = 0.0
	_stir_full_hold = 0.0
	if next_step == Step.ASSIGN_THROTTLE or next_step == Step.ASSIGN_STEER:
		_capture_step_baseline()
	_refresh_step_copy()
	step_changed.emit(int(step), title_text)


func _refresh_step_copy() -> void:
	match step:
		Step.HANDS_OFF:
			title_text = "Step 1 of 4: Hands Off Controls"
			status_text = "Let go of sticks, wheel & trigger so we can measure resting centre."
		Step.STIR_CIRCLES:
			title_text = "Step 2 of 4: Full Range Sweep"
			status_text = "Move sticks in big circles (or full wheel L/R and trigger pull + push forward)."
		Step.ASSIGN_THROTTLE:
			title_text = "Step 3 of 4: Throttle FORWARD"
			status_text = "Move THROTTLE to FORWARD (push stick UP or pull trigger) and hold briefly."
		Step.ASSIGN_STEER:
			title_text = "Step 3b of 4: Steer RIGHT"
			status_text = "Now push your STEERING stick or turn wheel RIGHT (Orange) and hold briefly."
		Step.TEST_DRIVE:
			title_text = "Step 4 of 4: Test Drive"
			status_text = "Test Forward, Reverse, and Steer! Flip or switch mode below if needed, then Save."
