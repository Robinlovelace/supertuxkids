class_name AIDriver
extends RefCounted

## Friendly AI buddy controller ("Penny", "Wilber", "Puffy", "Konqi") with:
##   - Branch-aware pure-pursuit Ackermann steering (handles Figure-8 crossover cleanly)
##   - Smooth lane offset variation
##   - Confetti Slow hazard avoidance & polite rival overtaking
##   - Context-aware power-up usage
##   - STK-inspired gentle speed-cap rubber-banding (0.80 to 1.05 vs trailing human)
##
## 100% pure RefCounted GDScript with zero SceneTree / Node dependencies.

const AI_BUDDY_NAMES: Array[String] = ["Penny", "Wilber", "Puffy", "Konqi"]
const LANE_PRESETS: Array[float] = [-0.95, 0.90, -0.40, 1.05]
const SKILL_PRESETS: Array[float] = [0.95, 0.92, 0.96, 0.90]

var kart_id: int = 0
var buddy_name: String = "Penny"
var base_lane_offset: float = 0.0
var lane_phase: float = 0.0
var lookahead_base: float = 3.8
var base_skill: float = 0.94
var powerup_hold_timer: float = 0.0
var last_rubberband_scale: float = 1.0


static func get_buddy_name(p_buddy_index: int) -> String:
	return AI_BUDDY_NAMES[posmod(p_buddy_index, AI_BUDDY_NAMES.size())]


func _init(p_kart_id: int = 0, p_buddy_index: int = 0, p_custom_name: String = "") -> void:
	kart_id = p_kart_id
	var idx: int = posmod(p_buddy_index, AI_BUDDY_NAMES.size())
	buddy_name = p_custom_name if p_custom_name != "" else AI_BUDDY_NAMES[idx]
	base_lane_offset = LANE_PRESETS[idx]
	base_skill = SKILL_PRESETS[idx]
	lane_phase = float(idx) * 1.7


## STK-inspired gentle rubber-banding relative to the trailing human kart:
##   >= +15 m ahead of trailing human -> 0.80 speed cap
##   neck-and-neck (0 m)              -> 1.00 speed cap (scaled gently by base_skill)
##   >= -15 m behind trailing human   -> 1.05 speed cap
func compute_rubberband_scale(
	ai_kart: KartPhysics.KartState,
	all_karts: Array[KartPhysics.KartState],
	track: TrackData
) -> float:
	if track == null or track.total_length <= 0.001:
		last_rubberband_scale = 1.0
		return 1.0

	var found_player: bool = false
	var min_player_prog: float = INF
	for k: KartPhysics.KartState in all_karts:
		if SimConstants.is_player_controlled(k.control_type):
			found_player = true
			if k.total_race_progress < min_player_prog:
				min_player_prog = k.total_race_progress

	if not found_player:
		last_rubberband_scale = 1.0
		return 1.0

	var lead_dist: float = (ai_kart.total_race_progress - min_player_prog) * track.total_length
	var rb: float
	if lead_dist >= 0.0:
		var t_ahead: float = clampf(lead_dist / SimConstants.AI_RUBBERBAND_DIST, 0.0, 1.0)
		rb = lerpf(1.0, SimConstants.AI_RUBBERBAND_MIN, t_ahead)
	else:
		var t_behind: float = clampf((-lead_dist) / SimConstants.AI_RUBBERBAND_DIST, 0.0, 1.0)
		rb = lerpf(1.0, SimConstants.AI_RUBBERBAND_MAX, t_behind)

	last_rubberband_scale = clampf(rb, SimConstants.AI_RUBBERBAND_MIN, SimConstants.AI_RUBBERBAND_MAX)
	return last_rubberband_scale


func compute_input(
	kart: KartPhysics.KartState,
	track: TrackData,
	powerups: PowerupSystem,
	all_karts: Array[KartPhysics.KartState],
	dt: float = SimConstants.FIXED_DT
) -> KartPhysics.KartInput:
	var inp := KartPhysics.KartInput.new()
	if track == null or track.total_length <= 0.001:
		return inp

	lane_phase += dt * 0.45

	# 1. Branch-aware spline projection so Figure-8 crossover never confuses the AI
	var proj: TrackData.ProjectionResult = track.project_point_with_hint(kart.pos, kart.track_s)
	var max_lat: float = maxf(track.road_half_width - 1.15, 0.5)
	var desired_lat: float = clampf(base_lane_offset + sin(lane_phase) * 0.45, -max_lat, max_lat)

	# 2. Dynamic pure-pursuit lookahead scaled by speed
	var lookahead: float = clampf(lookahead_base + absf(kart.speed) * 0.24, 3.3, 6.8)
	var sample_target: TrackData.SplineSample = track.sample_point(proj.s + lookahead)
	var sample_far: TrackData.SplineSample = track.sample_point(proj.s + lookahead * 1.65)

	# 3. Confetti hazard avoidance: shift away from confetti patches lying ahead on our line
	if powerups != null and not powerups.confetti_patches.is_empty():
		var steer_away: float = 0.0
		for patch: PowerupSystem.ConfettiPatchState in powerups.confetti_patches:
			var d_ahead: float = patch.pos.distance_to(sample_target.pos)
			var d_kart: float = patch.pos.distance_to(kart.pos)
			if d_ahead < 3.6 or (d_kart < 5.2 and (patch.pos - kart.pos).dot(kart.forward_2d()) > 0.0):
				var patch_lat: float = (patch.pos - sample_target.pos).dot(sample_target.normal_left)
				if absf(patch_lat - desired_lat) < 2.2:
					# Shift smoothly to the clearer side of the track
					steer_away = -max_lat if patch_lat >= 0.0 else max_lat
					break
		if absf(steer_away) > 0.01:
			desired_lat = steer_away

	# 4. Gentle rival overtaking offset if another kart is directly ahead
	for other: KartPhysics.KartState in all_karts:
		if other.kart_id == kart.kart_id:
			continue
		var rel: Vector2 = other.pos - kart.pos
		var fwd_d: float = rel.dot(kart.forward_2d())
		if fwd_d > 0.4 and fwd_d < 3.2:
			var lat_d: float = rel.dot(kart.left_2d())
			if absf(lat_d) < 1.35:
				desired_lat = clampf(desired_lat + (-1.2 if lat_d >= 0.0 else 1.2), -max_lat, max_lat)

	var target_pos: Vector2 = sample_target.pos + sample_target.normal_left * desired_lat
	var to_target: Vector2 = target_pos - kart.pos
	var desired_yaw: float = atan2(to_target.y, to_target.x)
	var yaw_err: float = wrapf(desired_yaw - kart.yaw, -PI, PI)

	# Positive steer_input turns car-RIGHT (negative yaw rate when v > 0)
	inp.steer = clampf(-yaw_err * 1.60, -1.0, 1.0)

	# 5. Corner-aware smooth throttle modulation
	var upcoming_turn: float = 1.0 - clampf(sample_target.tangent.dot(sample_far.tangent), -1.0, 1.0)
	var abs_err: float = absf(yaw_err)
	if abs_err > 1.05:
		inp.throttle = 0.55
	elif abs_err > 0.50 or upcoming_turn > 0.22:
		inp.throttle = 0.78
	else:
		inp.throttle = 0.96

	# 6. Smart kid-friendly power-up usage
	if kart.held_powerup != SimConstants.PowerupType.NONE:
		powerup_hold_timer += dt
		var should_use: bool = false
		match kart.held_powerup:
			SimConstants.PowerupType.TURBO_STAR:
				should_use = (abs_err < 0.28 and upcoming_turn < 0.14) or powerup_hold_timer > 2.2
			SimConstants.PowerupType.BUBBLE_SHIELD:
				should_use = _has_nearby_rival(kart, all_karts, 6.5) or powerup_hold_timer > 1.5
			SimConstants.PowerupType.CONFETTI_SLOW:
				should_use = _has_rival_behind(kart, all_karts, 8.5) or powerup_hold_timer > 2.4
			SimConstants.PowerupType.FRIENDLY_MAGNET:
				should_use = kart.rank > 1 or powerup_hold_timer > 2.0
		if should_use:
			inp.powerup_pressed = true
			powerup_hold_timer = 0.0
	else:
		powerup_hold_timer = 0.0

	return inp


static func _has_nearby_rival(
	kart: KartPhysics.KartState,
	all_karts: Array[KartPhysics.KartState],
	radius: float
) -> bool:
	var r_sq: float = radius * radius
	for other: KartPhysics.KartState in all_karts:
		if other.kart_id == kart.kart_id:
			continue
		if kart.pos.distance_squared_to(other.pos) <= r_sq:
			return true
	return false


static func _has_rival_behind(
	kart: KartPhysics.KartState,
	all_karts: Array[KartPhysics.KartState],
	max_dist: float
) -> bool:
	var fwd: Vector2 = kart.forward_2d()
	for other: KartPhysics.KartState in all_karts:
		if other.kart_id == kart.kart_id:
			continue
		var rel: Vector2 = other.pos - kart.pos
		var d: float = rel.length()
		if d <= max_dist and rel.dot(fwd) < -0.5:
			return true
	return false
