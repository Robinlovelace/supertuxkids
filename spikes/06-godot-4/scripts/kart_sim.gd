class_name KartSim
extends RefCounted

## Pure deterministic 60 Hz 2D planar Ackermann RC kart simulation,
## Backyard Driveway Oval SDF soft borders, 4 ordered anti-cheat checkpoints,
## and looping AI pace kart controller.
##
## Coordinate convention:
##   sim_x = +East (screen right from south camera)
##   sim_y = +North (screen up / away from south camera)
##   yaw   = standard radians (0 = +X East, +PI/2 = +Y North, -PI/2 = -Y South)
##   steer = +1.0 = car-RIGHT (Orange, clockwise / decreasing yaw when v > 0)
##           -1.0 = car-LEFT  (Blue, counter-clockwise / increasing yaw when v > 0)

const FIXED_DT: float = 1.0 / 60.0

# Backyard Driveway Oval shared benchmark constants
const STRAIGHT_HALF_LEN: float = 9.0    # straight length = 18.0
const TURN_RADIUS: float = 9.0          # south y = -9.0, north y = +9.0
const ROAD_WIDTH: float = 6.5
const ROAD_HALF_WIDTH: float = 3.25
const OUTER_BORDER_R: float = TURN_RADIUS + ROAD_HALF_WIDTH  # 12.25
const INNER_BORDER_R: float = TURN_RADIUS - ROAD_HALF_WIDTH  # 5.75

# Kart geometry and Ackermann parameters
const KART_LENGTH: float = 1.8
const KART_WIDTH: float = 1.15
const WHEELBASE: float = 1.4
const KART_RADIUS: float = 0.62
const MAX_STEER_RAD: float = deg_to_rad(34.0)  # 0.593412 rad
const SERVO_SLEW_RATE: float = 4.8             # rad/s
const SPEED_STEER_FACTOR: float = 0.018

# Longitudinal dynamics
const BASE_ACCEL_45: float = 10.5
const DRAG_BRAKE: float = 7.0
const ACTIVE_BRAKE: float = 16.0
const REVERSE_RATIO: float = 0.5

# Soft foam border response
const WALL_RESTITUTION: float = 0.35
const WALL_TANGENT_RETENTION: float = 0.75
const WALL_ALIGN_THRESHOLD: float = 0.85

# Speed governor stops (keys 1/2/3/4 or G)
const GOVERNOR_PCT: Array[int] = [25, 45, 70, 100]
const GOVERNOR_NAMES: Array[String] = ["Turtle", "Cruiser", "Club", "Turbo"]
const GOVERNOR_MAX_SPEED: Array[float] = [4.5, 7.5, 11.5, 15.5]
const GOVERNOR_ACCEL: Array[float] = [6.5, 10.5, 15.0, 20.0]

# Orientation states relative to south-facing camera looking +Y (North)
enum OrientationState { AWAY, SIDEWAYS, TOWARD_FLIP }


class KartState:
	extends RefCounted
	var pos: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var speed: float = 0.0
	var steer_angle: float = 0.0
	var bounce_vel: Vector2 = Vector2.ZERO
	var wheel_spin: float = 0.0
	var roll_rad: float = 0.0
	var pitch_rad: float = 0.0
	var braking: bool = false
	var wall_hits: int = 0
	var last_wall_contact: bool = false

	# Race progress (4 ordered checkpoints: 0=East, 1=North, 2=West, 3=South/Lap)
	var lap: int = 1
	var checkpoints_cleared: int = 0
	var lap_timer: float = 0.0
	var last_lap_time: float = 0.0
	var best_lap_time: float = 0.0

	func forward_2d() -> Vector2:
		return Vector2(cos(yaw), sin(yaw))

	func right_2d() -> Vector2:
		return Vector2(sin(yaw), -cos(yaw))

	func left_2d() -> Vector2:
		return Vector2(-sin(yaw), cos(yaw))

	func velocity_2d() -> Vector2:
		return forward_2d() * speed + bounce_vel


var player: KartState = KartState.new()
var pace_kart: KartState = KartState.new()
var governor_index: int = 1  # Default 45% Backyard Cruiser
var sim_tick: int = 0


func _init() -> void:
	reset()


func reset() -> void:
	sim_tick = 0
	_reset_kart(player, Vector2(-1.8, -9.8), 0.0)
	_reset_kart(pace_kart, Vector2(9.0, -7.8), 0.0)
	pace_kart.speed = 4.8


func _reset_kart(k: KartState, start_pos: Vector2, start_yaw: float) -> void:
	k.pos = start_pos
	k.yaw = start_yaw
	k.speed = 0.0
	k.steer_angle = 0.0
	k.bounce_vel = Vector2.ZERO
	k.wheel_spin = 0.0
	k.roll_rad = 0.0
	k.pitch_rad = 0.0
	k.braking = false
	k.wall_hits = 0
	k.last_wall_contact = false
	k.lap = 1
	k.checkpoints_cleared = 0
	k.lap_timer = 0.0
	k.last_lap_time = 0.0
	k.best_lap_time = 0.0


func set_governor(index: int) -> void:
	governor_index = clampi(index, 0, GOVERNOR_PCT.size() - 1)


func cycle_governor() -> void:
	governor_index = (governor_index + 1) % GOVERNOR_PCT.size()


func get_governor_pct() -> int:
	return GOVERNOR_PCT[governor_index]


func get_governor_name() -> String:
	return GOVERNOR_NAMES[governor_index]


func get_max_forward_speed() -> float:
	return GOVERNOR_MAX_SPEED[governor_index]


func get_forward_accel() -> float:
	return GOVERNOR_ACCEL[governor_index]


## Classify kart orientation relative to a camera forward 2D vector (default +Y North).
static func classify_orientation(car_fwd: Vector2, cam_fwd: Vector2 = Vector2(0.0, 1.0)) -> OrientationState:
	var d: float = car_fwd.normalized().dot(cam_fwd.normalized())
	if d < -0.25:
		return OrientationState.TOWARD_FLIP
	if d > 0.25:
		return OrientationState.AWAY
	return OrientationState.SIDEWAYS


static func orientation_label(state: OrientationState) -> String:
	match state:
		OrientationState.AWAY:
			return "AWAY"
		OrientationState.SIDEWAYS:
			return "SIDEWAYS"
		OrientationState.TOWARD_FLIP:
			return "TOWARD - FLIP!"
	return "SIDEWAYS"


## Convert 2D simulation coordinates (x=East, y=North) to Godot 3D (x=East, y=Up, z=-North).
static func sim_to_world(p: Vector2, elevation: float = 0.0) -> Vector3:
	return Vector3(p.x, elevation, -p.y)


## Convert 2D simulation yaw to Godot Node3D Y rotation (where local -Z is forward).
static func sim_yaw_to_world_rot_y(sim_yaw: float) -> float:
	return sim_yaw - PI * 0.5


## Exact distance from stadium central spine segment [-9, 9] x {0}.
static func spine_point(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, -STRAIGHT_HALF_LEN, STRAIGHT_HALF_LEN), 0.0)


## Compute next pure-pursuit target on the oval loop at given radial offset (default centreline 9.0).
static func oval_point_at_progress(s: float, lane_radius: float = TURN_RADIUS) -> Vector2:
	var straight_len: float = STRAIGHT_HALF_LEN * 2.0
	var arc_len: float = PI * lane_radius
	var perimeter: float = 2.0 * straight_len + 2.0 * arc_len
	var d: float = fposmod(s, perimeter)

	# Segment 1: South straight (-9 -> +9, y = -lane_radius)
	if d < straight_len:
		return Vector2(-STRAIGHT_HALF_LEN + d, -lane_radius)
	d -= straight_len

	# Segment 2: East semicircle (-PI/2 -> +PI/2)
	if d < arc_len:
		var ang: float = -PI * 0.5 + (d / arc_len) * PI
		return Vector2(STRAIGHT_HALF_LEN + cos(ang) * lane_radius, sin(ang) * lane_radius)
	d -= arc_len

	# Segment 3: North straight (+9 -> -9, y = +lane_radius)
	if d < straight_len:
		return Vector2(STRAIGHT_HALF_LEN - d, lane_radius)
	d -= straight_len

	# Segment 4: West semicircle (+PI/2 -> +3*PI/2)
	var ang_w: float = PI * 0.5 + (d / arc_len) * PI
	return Vector2(-STRAIGHT_HALF_LEN + cos(ang_w) * lane_radius, sin(ang_w) * lane_radius)


## Compute arc-length progress along the CCW oval for pure-pursuit AI guidance.
static func oval_progress_of(p: Vector2, lane_radius: float = TURN_RADIUS) -> float:
	var straight_len: float = STRAIGHT_HALF_LEN * 2.0
	var arc_len: float = PI * lane_radius
	if p.x >= -STRAIGHT_HALF_LEN and p.x <= STRAIGHT_HALF_LEN:
		if p.y <= 0.0:
			return p.x + STRAIGHT_HALF_LEN
		return straight_len + arc_len + (STRAIGHT_HALF_LEN - p.x)
	if p.x > STRAIGHT_HALF_LEN:
		var ang_e: float = atan2(p.y, p.x - STRAIGHT_HALF_LEN)  # [-PI/2, +PI/2]
		return straight_len + ((ang_e + PI * 0.5) / PI) * arc_len
	var ang_w: float = atan2(p.y, p.x + STRAIGHT_HALF_LEN)
	if ang_w < 0.0:
		ang_w += TAU
	return 2.0 * straight_len + arc_len + ((ang_w - PI * 0.5) / PI) * arc_len


func step(throttle_input: float, steer_input: float, dt: float = FIXED_DT) -> void:
	sim_tick += 1
	step_kart(
		player,
		throttle_input,
		steer_input,
		get_max_forward_speed(),
		get_forward_accel(),
		dt
	)
	_step_ai_pace_kart(dt)
	_resolve_kart_vs_kart(player, pace_kart)


func _step_ai_pace_kart(dt: float) -> void:
	var lane_r: float = TURN_RADIUS - 1.15  # Runs cleanly on inner-mid lane (radius 7.85)
	var s_now: float = oval_progress_of(pace_kart.pos, lane_r)
	var target: Vector2 = oval_point_at_progress(s_now + 3.6, lane_r)
	var to_target: Vector2 = target - pace_kart.pos
	var desired_yaw: float = atan2(to_target.y, to_target.x)
	var yaw_err: float = wrapf(desired_yaw - pace_kart.yaw, -PI, PI)

	# Note sign: positive steer_input turns car-RIGHT (negative yaw_err), negative turns car-LEFT (positive yaw_err)
	var ai_steer: float = clampf(-yaw_err * 1.45, -1.0, 1.0)
	var ai_max_speed: float = clampf(get_max_forward_speed() * 0.82, 4.0, 9.2)
	var ai_throttle: float = 0.85 if absf(yaw_err) < 0.55 else 0.55
	step_kart(pace_kart, ai_throttle, ai_steer, ai_max_speed, 9.0, dt)


func step_kart(
	k: KartState,
	throttle_input: float,
	steer_input: float,
	max_fwd_speed: float,
	fwd_accel: float,
	dt: float
) -> void:
	var t_in: float = clampf(throttle_input, -1.0, 1.0)
	var s_in: float = clampf(steer_input, -1.0, 1.0)
	var max_rev_speed: float = max_fwd_speed * REVERSE_RATIO

	# 1. Speed-sensitive steering limit and servo slew
	var delta_eff: float = MAX_STEER_RAD / (1.0 + SPEED_STEER_FACTOR * k.speed * k.speed)
	var target_delta: float = s_in * delta_eff
	k.steer_angle = move_toward(k.steer_angle, target_delta, SERVO_SLEW_RATE * dt)

	# 2. Longitudinal acceleration, active braking, ESC drag braking, and clean reverse transition
	var prev_speed: float = k.speed
	k.braking = false
	if t_in > 0.02:
		if k.speed < -0.3:
			k.braking = true
			k.speed = minf(0.0, k.speed + ACTIVE_BRAKE * t_in * dt)
		else:
			k.speed = minf(max_fwd_speed, k.speed + fwd_accel * t_in * dt)
	elif t_in < -0.02:
		if k.speed > 0.3:
			k.braking = true
			k.speed = maxf(0.0, k.speed - ACTIVE_BRAKE * (-t_in) * dt)
		else:
			k.braking = true
			k.speed = maxf(-max_rev_speed, k.speed - (fwd_accel * 0.75) * (-t_in) * dt)
	else:
		# Smooth ESC drag braking when throttle stick is released
		k.speed = move_toward(k.speed, 0.0, DRAG_BRAKE * dt)

	# Respect speed governor immediately when lowered mid-drive
	if k.speed > max_fwd_speed:
		k.speed = move_toward(k.speed, max_fwd_speed, ACTIVE_BRAKE * dt)
	elif k.speed < -max_rev_speed:
		k.speed = move_toward(k.speed, -max_rev_speed, ACTIVE_BRAKE * dt)

	# 3. Deterministic Ackermann yaw integration: omega = (v / L) * tan(delta)
	# Positive steer_angle means car-right (clockwise -> negative yaw rate for v > 0)
	var omega: float = -(k.speed / WHEELBASE) * tan(k.steer_angle)
	k.yaw = wrapf(k.yaw + omega * dt, -PI, PI)

	# 4. Integrate planar position plus decaying soft-wall bounce velocity
	var prev_pos: Vector2 = k.pos
	var fwd: Vector2 = k.forward_2d()
	k.pos += (fwd * k.speed + k.bounce_vel) * dt
	k.bounce_vel = k.bounce_vel.move_toward(Vector2.ZERO, 14.0 * dt)

	# 5. Soft bouncy foam track borders (zero snagging)
	_resolve_soft_borders(k, dt)

	# 6. Visual body pitch, roll, and wheel spin (purely cosmetic, deterministic)
	k.wheel_spin = fposmod(k.wheel_spin + (k.speed / 0.24) * dt, TAU)
	var long_accel: float = (k.speed - prev_speed) / maxf(dt, 0.0001)
	var target_pitch: float = clampf(long_accel * 0.0045, deg_to_rad(-5.0), deg_to_rad(5.0))
	var target_roll: float = clampf((-k.speed * omega) * 0.012, deg_to_rad(-7.0), deg_to_rad(7.0))
	k.pitch_rad = lerpf(k.pitch_rad, target_pitch, clampf(10.0 * dt, 0.0, 1.0))
	k.roll_rad = lerpf(k.roll_rad, target_roll, clampf(10.0 * dt, 0.0, 1.0))

	# 7. Ordered anti-cheat checkpoint detection and lap timer
	k.lap_timer += dt
	_update_checkpoints(k, prev_pos, k.pos)


func _resolve_soft_borders(k: KartState, dt: float) -> void:
	var sp: Vector2 = spine_point(k.pos)
	var radial: Vector2 = k.pos - sp
	var dist: float = radial.length()
	var normal: Vector2 = Vector2.ZERO
	var penetration: float = 0.0

	if dist > OUTER_BORDER_R - KART_RADIUS:
		penetration = dist - (OUTER_BORDER_R - KART_RADIUS)
		normal = -(radial / maxf(dist, 0.0001))
	elif dist < INNER_BORDER_R + KART_RADIUS:
		penetration = (INNER_BORDER_R + KART_RADIUS) - dist
		normal = (radial / dist) if dist > 0.0001 else Vector2(0.0, -1.0)

	if penetration <= 0.0:
		k.last_wall_contact = false
		return

	# Push cleanly back onto the playable road corridor
	k.pos += normal * penetration
	if not k.last_wall_contact:
		k.wall_hits += 1
	k.last_wall_contact = true

	var fwd: Vector2 = k.forward_2d()
	var vel: Vector2 = fwd * k.speed + k.bounce_vel
	var v_n: float = vel.dot(normal)
	var v_t: Vector2 = vel - normal * v_n

	# Pick wall tangent aligned with travel (defaulting to CCW oval flow when head-on)
	var tangent_ccw: Vector2 = Vector2(normal.y, -normal.x) if dist > TURN_RADIUS else Vector2(-normal.y, normal.x)
	var fwd_dot_t: float = fwd.dot(tangent_ccw)
	var chosen_tangent: Vector2 = tangent_ccw if fwd_dot_t >= -0.15 else -tangent_ccw

	# Smooth foam-rail yaw alignment whenever nose points into the wall so kart glides free cleanly
	var nose_into_wall: float = -fwd.dot(normal)
	if nose_into_wall > 0.04:
		var target_yaw: float = atan2(chosen_tangent.y, chosen_tangent.x)
		var yaw_diff: float = wrapf(target_yaw - k.yaw, -PI, PI)
		var impact_nudge: float = (0.42 if (v_n < -1.0 and nose_into_wall > 0.55) else 0.0) + 7.5 * dt
		k.yaw = wrapf(k.yaw + clampf(yaw_diff, -impact_nudge, impact_nudge), -PI, PI)
		fwd = k.forward_2d()

	if v_n < 0.0:
		# Apply 0.75 tangential retention on fresh impacts, and light foam drag during grazing slides
		var tangent_keep: float = WALL_TANGENT_RETENTION if v_n < -0.6 else (1.0 - 1.2 * dt)
		var tangential_kept: Vector2 = v_t * tangent_keep
		var bounce_inward: Vector2 = normal * (-v_n * WALL_RESTITUTION)
		k.speed = tangential_kept.dot(fwd)
		k.bounce_vel = (tangential_kept - fwd * k.speed) + bounce_inward
		if nose_into_wall > WALL_ALIGN_THRESHOLD and absf(k.speed) < 1.5:
			k.speed = 1.5 * (1.0 if k.speed >= -0.05 else -1.0)
			k.bounce_vel += chosen_tangent * 1.1 + normal * 0.4


func _resolve_kart_vs_kart(a: KartState, b: KartState) -> void:
	var delta: Vector2 = a.pos - b.pos
	var min_dist: float = KART_RADIUS * 2.05
	var dist_sq: float = delta.length_squared()
	if dist_sq >= min_dist * min_dist or dist_sq < 0.00001:
		return
	var dist: float = sqrt(dist_sq)
	var n: Vector2 = delta / dist
	var overlap: float = (min_dist - dist) * 0.5
	a.pos += n * overlap
	b.pos -= n * overlap
	a.bounce_vel += n * 1.4
	b.bounce_vel -= n * 1.4


func _update_checkpoints(k: KartState, prev_pos: Vector2, curr_pos: Vector2) -> void:
	# Ordered anti-cheat checkpoints around CCW Backyard Oval:
	#   0 = East  (y = 0, x in [+14.5, +21.5], crossing +Y)
	#   1 = North (x = 0, y in [+5.5, +12.5],  crossing -X)
	#   2 = West  (y = 0, x in [-21.5, -14.5], crossing -Y)
	#   3 = South Start/Finish (x = 0, y in [-12.5, -5.5], crossing +X)
	match k.checkpoints_cleared:
		0:
			if prev_pos.y <= 0.0 and curr_pos.y > 0.0:
				var dy: float = curr_pos.y - prev_pos.y
				if dy > 0.00001:
					var t: float = (0.0 - prev_pos.y) / dy
					var hit_x: float = lerpf(prev_pos.x, curr_pos.x, t)
					if hit_x >= 14.2 and hit_x <= 21.8:
						k.checkpoints_cleared = 1
		1:
			if prev_pos.x >= 0.0 and curr_pos.x < 0.0:
				var dx: float = curr_pos.x - prev_pos.x
				if dx < -0.00001:
					var t: float = (0.0 - prev_pos.x) / dx
					var hit_y: float = lerpf(prev_pos.y, curr_pos.y, t)
					if hit_y >= 5.2 and hit_y <= 12.8:
						k.checkpoints_cleared = 2
		2:
			if prev_pos.y >= 0.0 and curr_pos.y < 0.0:
				var dy: float = curr_pos.y - prev_pos.y
				if dy < -0.00001:
					var t: float = (0.0 - prev_pos.y) / dy
					var hit_x: float = lerpf(prev_pos.x, curr_pos.x, t)
					if hit_x >= -21.8 and hit_x <= -14.2:
						k.checkpoints_cleared = 3
		3:
			if prev_pos.x <= 0.0 and curr_pos.x > 0.0:
				var dx: float = curr_pos.x - prev_pos.x
				if dx > 0.00001:
					var t: float = (0.0 - prev_pos.x) / dx
					var hit_y: float = lerpf(prev_pos.y, curr_pos.y, t)
					if hit_y >= -12.8 and hit_y <= -5.2:
						k.last_lap_time = k.lap_timer
						if k.best_lap_time <= 0.0 or k.last_lap_time < k.best_lap_time:
							k.best_lap_time = k.last_lap_time
						k.lap += 1
						k.checkpoints_cleared = 0
						k.lap_timer = 0.0
