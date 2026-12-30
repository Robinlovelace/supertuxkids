class_name KartPhysics
extends RefCounted

## Pure deterministic 2D planar Ackermann bicycle physics, soft bouncy foam
## track borders with anti-pinning tangent alignment, gentle elastic kart-to-kart
## separation, knockable foam cones, and RC orientation classification.
##
## Zero SceneTree / Node dependencies.


class KartInput:
	extends RefCounted
	var throttle: float = 0.0
	var steer: float = 0.0
	var powerup_pressed: bool = false
	var reset_pressed: bool = false

	static func from_values(
		p_throttle: float = 0.0,
		p_steer: float = 0.0,
		p_powerup: bool = false,
		p_reset: bool = false
	) -> KartInput:
		var inp := KartInput.new()
		inp.throttle = p_throttle
		inp.steer = p_steer
		inp.powerup_pressed = p_powerup
		inp.reset_pressed = p_reset
		return inp

	static func from_dict(d: Dictionary) -> KartInput:
		var inp := KartInput.new()
		inp.throttle = float(d.get("throttle", 0.0))
		inp.steer = float(d.get("steer", 0.0))
		inp.powerup_pressed = bool(d.get("powerup_pressed", false))
		inp.reset_pressed = bool(d.get("reset_pressed", false))
		return inp


class KartState:
	extends RefCounted
	# Identity
	var kart_id: int = 0
	var display_name: String = "Player 1"
	var control_type: SimConstants.ControlType = SimConstants.ControlType.HUMAN
	var palette_index: int = 0

	# Planar kinematics
	var pos: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var speed: float = 0.0
	var steer_angle: float = 0.0
	var bounce_vel: Vector2 = Vector2.ZERO
	var lateral_vel: Vector2 = Vector2.ZERO
	var last_throttle: float = 0.0
	var last_steer_input: float = 0.0

	# Visual chassis telemetry (deterministic, cosmetic)
	var wheel_spin: float = 0.0
	var roll_rad: float = 0.0
	var pitch_rad: float = 0.0
	var braking: bool = false

	# Orientation and contact counters
	var orientation: SimConstants.OrientationState = SimConstants.OrientationState.SIDEWAYS
	var wall_hits: int = 0
	var last_wall_contact: bool = false
	var cone_hits: int = 0

	# Race, lap, and wrong-way tracking
	var lap: int = 1
	var checkpoints_cleared: int = 0
	var track_s: float = 0.0
	var track_progress: float = 0.0
	var total_race_progress: float = 0.0
	var rank: int = 1
	var finished: bool = false
	var finish_time: float = 0.0
	var lap_timer: float = 0.0
	var last_lap_time: float = 0.0
	var best_lap_time: float = 0.0
	var wrong_way_timer: float = 0.0
	var is_wrong_way: bool = false

	# Power-up & boost timers
	var held_powerup: SimConstants.PowerupType = SimConstants.PowerupType.NONE
	var turbo_timer: float = 0.0
	var bubble_timer: float = 0.0
	var confetti_slow_timer: float = 0.0
	var magnet_timer: float = 0.0
	var boost_pad_timer: float = 0.0
	var magnet_target_id: int = -1

	# Gold coins & Big Wheels progression
	var coins: int = 0
	var wheel_scale: float = 1.0

	func forward_2d() -> Vector2:
		return Vector2(cos(yaw), sin(yaw))

	func right_2d() -> Vector2:
		return Vector2(sin(yaw), -cos(yaw))

	func left_2d() -> Vector2:
		return Vector2(-sin(yaw), cos(yaw))

	func velocity_2d() -> Vector2:
		return forward_2d() * speed + bounce_vel + lateral_vel

	func has_bubble_shield() -> bool:
		return bubble_timer > 0.0

	func is_boosted() -> bool:
		return turbo_timer > 0.0 or boost_pad_timer > 0.0

	func is_slowed() -> bool:
		return confetti_slow_timer > 0.0

	func get_big_wheels_tier() -> int:
		if coins >= SimConstants.MEGA_WHEELS_COINS:
			return 2
		if coins >= SimConstants.BIG_WHEELS_COINS:
			return 1
		return 0

	func recompute_wheel_scale() -> void:
		if coins >= SimConstants.MEGA_WHEELS_COINS:
			wheel_scale = 2.20
		elif coins >= SimConstants.BIG_WHEELS_COINS:
			wheel_scale = 1.68 + 0.06 * float(coins - SimConstants.BIG_WHEELS_COINS)
		else:
			wheel_scale = 1.0 + 0.08 * float(maxi(coins, 0))

	func get_speed_multiplier() -> float:
		var mult: float = 1.0
		var bw_tier: int = get_big_wheels_tier()
		if bw_tier >= 2:
			mult *= SimConstants.MEGA_WHEELS_SPEED_MULT
		elif bw_tier == 1:
			mult *= SimConstants.BIG_WHEELS_SPEED_MULT
		if turbo_timer > 0.0:
			mult = maxf(mult, SimConstants.TURBO_SPEED_MULT)
		if boost_pad_timer > 0.0:
			mult = maxf(mult, SimConstants.BOOST_PAD_SPEED_MULT)
		if magnet_timer > 0.0:
			mult *= SimConstants.MAGNET_SPEED_MULT
		if confetti_slow_timer > 0.0 and bubble_timer <= 0.0:
			mult *= SimConstants.CONFETTI_SPEED_MULT
		return mult

	func reset_at(spawn_pos: Vector2, spawn_yaw: float, start_s: float = 0.0) -> void:
		pos = spawn_pos
		yaw = spawn_yaw
		speed = 0.0
		steer_angle = 0.0
		bounce_vel = Vector2.ZERO
		lateral_vel = Vector2.ZERO
		last_throttle = 0.0
		last_steer_input = 0.0
		wheel_spin = 0.0
		roll_rad = 0.0
		pitch_rad = 0.0
		braking = false
		orientation = KartPhysics.classify_orientation(forward_2d())
		wall_hits = 0
		last_wall_contact = false
		cone_hits = 0
		lap = 1
		checkpoints_cleared = 0
		track_s = start_s
		track_progress = 0.0
		total_race_progress = 0.0
		rank = kart_id + 1
		finished = false
		finish_time = 0.0
		lap_timer = 0.0
		last_lap_time = 0.0
		best_lap_time = 0.0
		wrong_way_timer = 0.0
		is_wrong_way = false
		held_powerup = SimConstants.PowerupType.NONE
		turbo_timer = 0.0
		bubble_timer = 0.0
		confetti_slow_timer = 0.0
		magnet_timer = 0.0
		boost_pad_timer = 0.0
		magnet_target_id = -1
		coins = 0
		wheel_scale = 1.0


class ConeState:
	extends RefCounted
	var cone_id: int = 0
	var home_pos: Vector2 = Vector2.ZERO
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var tipped: bool = false
	var was_knocked: bool = false
	var tip_angle: float = 0.0
	var tip_dir: Vector2 = Vector2(1.0, 0.0)
	var hit_cooldown: float = 0.0

	func reset() -> void:
		pos = home_pos
		vel = Vector2.ZERO
		tipped = false
		was_knocked = false
		tip_angle = 0.0
		tip_dir = Vector2(1.0, 0.0)
		hit_cooldown = 0.0


## Classify kart orientation relative to stationary camera forward 2D vector (+Y North).
static func classify_orientation(
	car_fwd: Vector2,
	cam_fwd: Vector2 = Vector2(0.0, 1.0)
) -> SimConstants.OrientationState:
	var d: float = car_fwd.normalized().dot(cam_fwd.normalized())
	if d < SimConstants.ORIENTATION_TOWARD_DOT:
		return SimConstants.OrientationState.TOWARD
	if d > SimConstants.ORIENTATION_AWAY_DOT:
		return SimConstants.OrientationState.AWAY
	return SimConstants.OrientationState.SIDEWAYS


## Step one kart by dt using deterministic 2D Ackermann bicycle kinematics and soft borders.
## Returns telemetry dict: { "prev_pos": Vector2, "wall_hit_fresh": bool, "wall_impact_speed": float }
static func step_kart(
	kart: KartState,
	input: KartInput,
	track: TrackData,
	governor_index: int,
	speed_scale: float = 1.0,
	dt: float = SimConstants.FIXED_DT,
	cam_fwd: Vector2 = Vector2(0.0, 1.0)
) -> Dictionary:
	var t_in: float = clampf(input.throttle, -1.0, 1.0)
	var s_in: float = clampf(input.steer, -1.0, 1.0)
	kart.last_throttle = t_in
	kart.last_steer_input = s_in

	var power_mult: float = kart.get_speed_multiplier()
	var total_scale: float = maxf(speed_scale * power_mult, 0.25)
	var max_fwd_speed: float = SimConstants.governor_max_speed(governor_index) * total_scale
	var max_rev_speed: float = SimConstants.governor_max_reverse(governor_index) * minf(total_scale, 1.25)
	var fwd_accel: float = SimConstants.governor_accel(governor_index) * maxf(total_scale, 0.75)

	# 1. Speed-sensitive steering limit and RC servo slew
	var delta_eff: float = SimConstants.MAX_STEER_RAD / (1.0 + SimConstants.SPEED_STEER_FACTOR * kart.speed * kart.speed)
	var target_delta: float = s_in * delta_eff
	kart.steer_angle = move_toward(kart.steer_angle, target_delta, SimConstants.SERVO_SLEW_RATE * dt)

	# 2. Longitudinal acceleration, active brake-to-reverse transition, and ESC drag brake
	var prev_speed: float = kart.speed
	kart.braking = false
	if t_in > 0.02:
		if kart.speed < -SimConstants.REVERSE_STOP_THRESHOLD:
			kart.braking = true
			kart.speed = minf(0.0, kart.speed + SimConstants.ACTIVE_BRAKE * t_in * dt)
		else:
			kart.speed = minf(max_fwd_speed, kart.speed + fwd_accel * t_in * dt)
	elif t_in < -0.02:
		if kart.speed > SimConstants.REVERSE_STOP_THRESHOLD:
			kart.braking = true
			kart.speed = maxf(0.0, kart.speed - SimConstants.ACTIVE_BRAKE * (-t_in) * dt)
		else:
			kart.braking = true
			kart.speed = maxf(-max_rev_speed, kart.speed - (fwd_accel * SimConstants.REVERSE_ACCEL_RATIO) * (-t_in) * dt)
	else:
		kart.speed = move_toward(kart.speed, 0.0, SimConstants.DRAG_BRAKE * dt)

	# Immediately respect lowered speed caps (e.g. governor step down or confetti slow)
	if kart.speed > max_fwd_speed:
		kart.speed = move_toward(kart.speed, max_fwd_speed, SimConstants.ACTIVE_BRAKE * dt)
	elif kart.speed < -max_rev_speed:
		kart.speed = move_toward(kart.speed, -max_rev_speed, SimConstants.ACTIVE_BRAKE * dt)

	# 3. Deterministic Ackermann bicycle yaw integration: omega = -(v / L) * tan(delta)
	# Positive steer_angle = car-RIGHT -> clockwise (negative yaw rate) when moving forward.
	var omega: float = -(kart.speed / SimConstants.WHEELBASE) * tan(kart.steer_angle)
	kart.yaw = wrapf(kart.yaw + omega * dt, -PI, PI)

	# 4. Subtle lateral slip character on Club Racer and Turbo (never spins out)
	var slip_factor: float = SimConstants.governor_slip_factor(governor_index)
	if slip_factor > 0.0 and absf(kart.speed) > 4.0 and absf(omega) > 0.25:
		var slip_mag: float = clampf(kart.speed * omega * slip_factor * 0.22, -1.6, 1.6)
		var target_lat: Vector2 = -kart.right_2d() * slip_mag
		kart.lateral_vel = kart.lateral_vel.lerp(target_lat, clampf(6.0 * dt, 0.0, 1.0))
	else:
		kart.lateral_vel = kart.lateral_vel.move_toward(Vector2.ZERO, 12.0 * dt)

	# 5. Integrate planar position and decay soft-border bounce velocity
	var prev_pos: Vector2 = kart.pos
	var fwd: Vector2 = kart.forward_2d()
	kart.pos += (fwd * kart.speed + kart.bounce_vel + kart.lateral_vel) * dt
	kart.bounce_vel = kart.bounce_vel.move_toward(Vector2.ZERO, SimConstants.BOUNCE_DECAY_RATE * dt)

	# 6. Soft bouncy foam border collision with anti-pinning tangent nudge
	var wall_res: Dictionary = resolve_soft_borders(kart, track, dt)

	# 7. Expressive chassis roll, pitch, and wheel spin telemetry
	kart.wheel_spin = fposmod(kart.wheel_spin + (kart.speed / SimConstants.WHEEL_RADIUS) * dt, TAU)
	var long_accel: float = (kart.speed - prev_speed) / maxf(dt, 0.0001)
	var target_pitch: float = clampf(long_accel * 0.0045, -SimConstants.MAX_PITCH_RAD, SimConstants.MAX_PITCH_RAD)
	var target_roll: float = clampf((-kart.speed * omega) * 0.012, -SimConstants.MAX_ROLL_RAD, SimConstants.MAX_ROLL_RAD)
	kart.pitch_rad = lerpf(kart.pitch_rad, target_pitch, clampf(10.0 * dt, 0.0, 1.0))
	kart.roll_rad = lerpf(kart.roll_rad, target_roll, clampf(10.0 * dt, 0.0, 1.0))

	# 8. Orientation classification relative to stationary camera
	kart.orientation = classify_orientation(kart.forward_2d(), cam_fwd)

	return {
		"prev_pos": prev_pos,
		"wall_hit_fresh": bool(wall_res["fresh"]),
		"wall_impact_speed": float(wall_res["impact_speed"]),
	}


## Resolve soft bouncy foam border penetration for any track corridor SDF.
static func resolve_soft_borders(kart: KartState, track: TrackData, dt: float) -> Dictionary:
	if track == null:
		return {"fresh": false, "impact_speed": 0.0}

	var proj: TrackData.ProjectionResult = track.project_point(kart.pos)
	var penetration: float = proj.corridor_sdf + SimConstants.KART_RADIUS
	if penetration <= 0.0:
		kart.last_wall_contact = false
		return {"fresh": false, "impact_speed": 0.0}

	var normal: Vector2 = proj.inward_normal
	kart.pos += normal * penetration

	var fresh_hit: bool = not kart.last_wall_contact
	if fresh_hit:
		kart.wall_hits += 1
	kart.last_wall_contact = true

	var fwd: Vector2 = kart.forward_2d()
	var vel: Vector2 = kart.velocity_2d()
	var v_n: float = vel.dot(normal)
	var v_t: Vector2 = vel - normal * v_n

	# Pick wall tangent aligned with current travel (defaulting to track forward flow when head-on)
	var wall_t: Vector2 = proj.wall_tangent
	var chosen_tangent: Vector2 = wall_t if fwd.dot(wall_t) >= -0.15 else -wall_t

	# Anti-pinning yaw alignment nudge ONLY under active forward throttle and outside garage bay
	var nose_into_wall: float = -fwd.dot(normal)
	var active_fwd_throttle: bool = kart.last_throttle > 0.12
	if active_fwd_throttle and not proj.in_garage_bay and nose_into_wall > 0.04:
		var target_yaw: float = atan2(chosen_tangent.y, chosen_tangent.x)
		var yaw_diff: float = wrapf(target_yaw - kart.yaw, -PI, PI)
		var impact_nudge: float = (0.42 if (v_n < -1.0 and nose_into_wall > 0.55) else 0.0) + 7.5 * dt
		kart.yaw = wrapf(kart.yaw + clampf(yaw_diff, -impact_nudge, impact_nudge), -PI, PI)
		fwd = kart.forward_2d()

	var impact_speed: float = maxf(-v_n, 0.0)
	if v_n < 0.0:
		var tangent_keep: float = SimConstants.WALL_TANGENT_RETENTION if v_n < -0.6 else (1.0 - 1.2 * dt)
		var tangential_kept: Vector2 = v_t * tangent_keep
		var bounce_inward: Vector2 = normal * (-v_n * SimConstants.WALL_RESTITUTION)
		kart.speed = tangential_kept.dot(fwd)
		kart.bounce_vel = (tangential_kept - fwd * kart.speed) + bounce_inward
		kart.lateral_vel = Vector2.ZERO

		# Guarantee perpendicular head-on throttle smoothly glances free instead of pinning
		# Disabled while coasting/braking or gently parking inside the garage bay
		if active_fwd_throttle and not proj.in_garage_bay and nose_into_wall > SimConstants.WALL_ALIGN_THRESHOLD and absf(kart.speed) < 1.6:
			kart.speed = 1.6 * (1.0 if kart.speed >= -0.05 else -1.0)
			kart.bounce_vel += chosen_tangent * 1.15 + normal * 0.45

	return {
		"fresh": fresh_hit and impact_speed > 0.45,
		"impact_speed": impact_speed,
	}


## Position-only soft-border clamp applied after kart-vs-kart bumps so two karts
## can never push one another into a foam barrier or trigger wall-hit oscillation.
static func clamp_to_soft_borders(kart: KartState, track: TrackData) -> bool:
	if track == null:
		return false
	var proj: TrackData.ProjectionResult = track.project_point(kart.pos)
	var penetration: float = proj.corridor_sdf + SimConstants.KART_RADIUS
	if penetration <= 0.0:
		return false
	var normal: Vector2 = proj.inward_normal
	kart.pos += normal * penetration
	var bv_n: float = kart.bounce_vel.dot(normal)
	if bv_n < 0.0:
		kart.bounce_vel -= normal * bv_n
	return true


## Gentle elastic bump separation between two karts (never overlaps or snags).
## Bubble Shield gives a playful stronger knockback to unshielded rivals.
static func resolve_kart_vs_kart(a: KartState, b: KartState) -> Dictionary:
	var delta: Vector2 = a.pos - b.pos
	var min_dist: float = SimConstants.KART_MIN_SEPARATION
	var dist_sq: float = delta.length_squared()
	if dist_sq >= min_dist * min_dist:
		return {"collided": false, "bubble_bounce": false, "midpoint": Vector2.ZERO}

	var n: Vector2
	var dist: float
	if dist_sq < 0.00001:
		n = Vector2(1.0, 0.0)
		dist = 0.0
	else:
		dist = sqrt(dist_sq)
		n = delta / dist

	var overlap: float = (min_dist - dist) * 0.5 + 0.005
	a.pos += n * overlap
	b.pos -= n * overlap

	var a_shield: bool = a.has_bubble_shield()
	var b_shield: bool = b.has_bubble_shield()
	var bubble_bounce: bool = (a_shield != b_shield)

	var rel_vel: Vector2 = a.velocity_2d() - b.velocity_2d()
	var approaching_speed: float = maxf(-rel_vel.dot(n), 0.0)
	var base_impulse: float = SimConstants.KART_BUMP_IMPULSE + approaching_speed * 0.35

	if a_shield and not b_shield:
		a.bounce_vel += n * 0.6
		b.bounce_vel -= n * SimConstants.BUBBLE_BUMP_IMPULSE
	elif b_shield and not a_shield:
		a.bounce_vel += n * SimConstants.BUBBLE_BUMP_IMPULSE
		b.bounce_vel -= n * 0.6
	else:
		a.bounce_vel += n * base_impulse
		b.bounce_vel -= n * base_impulse

	return {
		"collided": true,
		"bubble_bounce": bubble_bounce,
		"midpoint": (a.pos + b.pos) * 0.5,
	}


## Harmless knockable foam cone collision: cone tips & bounces away cleanly without snagging kart.
static func resolve_kart_vs_cone(kart: KartState, cone: ConeState) -> bool:
	if cone.hit_cooldown > 0.0:
		return false
	var delta: Vector2 = cone.pos - kart.pos
	var min_dist: float = SimConstants.KART_RADIUS + SimConstants.CONE_RADIUS
	var dist_sq: float = delta.length_squared()
	if dist_sq >= min_dist * min_dist:
		return false

	var dist: float = sqrt(maxf(dist_sq, 0.00001))
	var push_dir: Vector2 = delta / dist if dist > 0.001 else kart.forward_2d()
	var overlap: float = min_dist - dist
	cone.pos += push_dir * (overlap + 0.08)

	var launch_speed: float = maxf(absf(kart.speed) * 0.95, 3.2)
	cone.vel = push_dir * launch_speed + kart.forward_2d() * 1.4
	cone.tip_dir = cone.vel.normalized() if cone.vel.length_squared() > 0.001 else push_dir
	if not cone.tipped:
		kart.cone_hits += 1
	cone.tipped = true
	cone.was_knocked = true
	cone.hit_cooldown = 0.25
	return true


## Step knockable cones (sliding friction, smooth tip animation, gentle outer arena bounds).
static func step_cones(cones: Array[ConeState], track: TrackData, dt: float) -> void:
	var half_x: float = (track.arena_size.x * 0.5 + 3.0) if track != null else 25.0
	var half_y: float = (track.arena_size.y * 0.5 + 3.0) if track != null else 18.0
	for cone: ConeState in cones:
		if cone.hit_cooldown > 0.0:
			cone.hit_cooldown = maxf(0.0, cone.hit_cooldown - dt)
		if cone.vel.length_squared() > 0.0001:
			cone.pos += cone.vel * dt
			cone.vel = cone.vel.move_toward(Vector2.ZERO, 9.5 * dt)
			if absf(cone.pos.x) > half_x:
				cone.pos.x = clampf(cone.pos.x, -half_x, half_x)
				cone.vel.x = -cone.vel.x * 0.45
			if absf(cone.pos.y) > half_y:
				cone.pos.y = clampf(cone.pos.y, -half_y, half_y)
				cone.vel.y = -cone.vel.y * 0.45
		if cone.tipped and cone.tip_angle < PI * 0.5:
			cone.tip_angle = minf(PI * 0.5, cone.tip_angle + 8.5 * dt)
