package superkidskarts

import "core:math"

// Shared Simulation Constants (docs/GAME_DESIGN.md - Spike Benchmark Specification)
WINDOW_WIDTH  :: 1280
WINDOW_HEIGHT :: 720

SIM_DT       :: f32(1.0 / 60.0)
MAX_FRAME_DT :: f32(0.05)

// Backyard Driveway Oval geometry (2D world units: +X East, +Y North)
// South straight at y = -9.0, north straight at y = +9.0, straight length = 18.0,
// semicircular ends radius = 9.0, road width = 6.5 (+/- 3.25 from centreline).
TRACK_HALF_STRAIGHT :: f32(9.0)
TRACK_RADIUS        :: f32(9.0)
TRACK_ROAD_WIDTH    :: f32(6.5)
TRACK_HALF_WIDTH    :: f32(3.25)
TRACK_OUTER_RADIUS  :: TRACK_RADIUS + TRACK_HALF_WIDTH // 12.25
TRACK_INNER_RADIUS  :: TRACK_RADIUS - TRACK_HALF_WIDTH // 5.75

// Kart geometry & Ackermann bicycle parameters
KART_LENGTH           :: f32(1.8)
KART_WIDTH            :: f32(1.15)
KART_WHEELBASE        :: f32(1.4)
KART_COLLISION_RADIUS :: f32(0.65)

STEER_MAX_RAD      :: f32(34.0 * math.RAD_PER_DEG) // 0.5934 rad
STEER_SLEW_RATE    :: f32(4.80)                     // rad/s
STEER_SPEED_FACTOR :: f32(0.018)

DRAG_BRAKE   :: f32(7.0)  // u/s^2
ACTIVE_BRAKE :: f32(16.0) // u/s^2

BORDER_RESTITUTION  :: f32(0.35)
BORDER_TANGENT_KEEP :: f32(0.75)

ORIENT_THRESHOLD :: f32(0.25)

Governor_Stop :: enum {
	Turtle_25,
	Cruiser_45,
	Club_70,
	Turbo_100,
}

Governor_Spec :: struct {
	percent: int,
	ratio:   f32,
	max_fwd: f32,
	accel:   f32,
	name:    string,
}

@(rodata)
GOVERNOR_SPECS := [Governor_Stop]Governor_Spec{
	.Turtle_25  = {percent = 25,  ratio = 0.25, max_fwd = 4.5,  accel = 6.5,  name = "Training Turtle"},
	.Cruiser_45 = {percent = 45,  ratio = 0.45, max_fwd = 7.5,  accel = 10.5, name = "Backyard Cruiser"},
	.Club_70    = {percent = 70,  ratio = 0.70, max_fwd = 11.5, accel = 15.0, name = "Club Racer"},
	.Turbo_100  = {percent = 100, ratio = 1.00, max_fwd = 15.5, accel = 20.0, name = "Turbo"},
}

Camera_Mode :: enum {
	Fixed_Overhead,
	Drivers_Stand,
	Chase,
}

@(rodata)
CAMERA_MODE_NAMES := [Camera_Mode]string{
	.Fixed_Overhead = "Fixed Overhead",
	.Drivers_Stand  = "Driver's Stand",
	.Chase          = "Chase Cam",
}

Orientation_State :: enum {
	Away,
	Sideways,
	Toward_Flip,
}

Checkpoint_Gate :: struct {
	id:          int,
	name:        string,
	center:      [2]f32,
	p0:          [2]f32,
	p1:          [2]f32,
	normal:      [2]f32, // Forward crossing direction (CCW around oval)
	is_lap_line: bool,
}

// 4 ordered checkpoints spaced evenly around the CCW loop: East -> North -> West -> South (Start/Finish)
@(rodata)
CHECKPOINTS := [4]Checkpoint_Gate{
	{
		id          = 1,
		name        = "East",
		center      = {18.0, 0.0},
		p0          = {14.5, 0.0},
		p1          = {21.5, 0.0},
		normal      = {0.0, 1.0},
		is_lap_line = false,
	},
	{
		id          = 2,
		name        = "North",
		center      = {0.0, 9.0},
		p0          = {0.0, 5.5},
		p1          = {0.0, 12.5},
		normal      = {-1.0, 0.0},
		is_lap_line = false,
	},
	{
		id          = 3,
		name        = "West",
		center      = {-18.0, 0.0},
		p0          = {-21.5, 0.0},
		p1          = {-14.5, 0.0},
		normal      = {0.0, -1.0},
		is_lap_line = false,
	},
	{
		id          = 4,
		name        = "Start/Finish",
		center      = {0.0, -9.0},
		p0          = {0.0, -12.5},
		p1          = {0.0, -5.5},
		normal      = {1.0, 0.0},
		is_lap_line = true,
	},
}

Kart :: struct {
	pos:            [2]f32,
	prev_pos:       [2]f32,
	heading:        f32, // Radians clockwise from +Y (North): 0 = North, +pi/2 = East, pi = South, -pi/2 = West
	speed:          f32, // Signed longitudinal speed (u/s)
	bounce_vel:     [2]f32,
	steer_angle:    f32, // Front wheel delta (rad), + = car-right, - = car-left
	throttle_input: f32, // Conditioned [-1, 1]
	steer_input:    f32, // Conditioned [-1, 1]
	body_roll:      f32, // Visual lean angle (rad)
	body_pitch:     f32, // Visual squat/dive angle (rad)
	wheel_spin:     f32, // Visual wheel rotation (rad)
	braking:        bool,
	wall_hit_timer: f32,
	wall_hits:      int,

	// Race progress
	lap:            int,
	next_cp:        int, // 0..3 index into CHECKPOINTS
	lap_timer:      f32,
	last_lap_time:  f32,
	best_lap_time:  f32,
	laps_completed: int,
}

World :: struct {
	player:        Kart,
	ai_kart:       Kart,
	governor:      Governor_Stop,
	camera_mode:   Camera_Mode,
	sim_time:      f32,
	ticks:         u64,
	orient_state:  Orientation_State,
	orient_dot:    f32,
	cam_fwd_2d:    [2]f32,
}

vec2_dot :: proc(a, b: [2]f32) -> f32 {
	return a.x * b.x + a.y * b.y
}

vec2_len :: proc(v: [2]f32) -> f32 {
	return math.sqrt(v.x * v.x + v.y * v.y)
}

vec2_norm :: proc(v: [2]f32) -> [2]f32 {
	l := vec2_len(v)
	if l < 1e-6 {
		return {0, 1}
	}
	return {v.x / l, v.y / l}
}

wrap_angle :: proc(a: f32) -> f32 {
	res := a
	for res > math.PI {
		res -= 2.0 * math.PI
	}
	for res < -math.PI {
		res += 2.0 * math.PI
	}
	return res
}

kart_forward_2d :: proc(heading: f32) -> [2]f32 {
	return {math.sin(heading), math.cos(heading)}
}

kart_right_2d :: proc(heading: f32) -> [2]f32 {
	return {math.cos(heading), -math.sin(heading)}
}

// Stationary south-facing camera looks +Y (north).
// dot < -0.25 -> TOWARD (FLIP!), > +0.25 -> AWAY, else SIDEWAYS.
classify_orientation :: proc(heading: f32, cam_fwd_2d: [2]f32) -> (Orientation_State, f32) {
	fwd := kart_forward_2d(heading)
	cam := vec2_norm(cam_fwd_2d)
	d := vec2_dot(fwd, cam)
	if d < -ORIENT_THRESHOLD {
		return .Toward_Flip, d
	}
	if d > ORIENT_THRESHOLD {
		return .Away, d
	}
	return .Sideways, d
}

// Exact stadium/capsule SDF distance from the oval medial spine [-9, 9] x {0}.
track_spine_sample :: proc(p: [2]f32) -> (spine_pt: [2]f32, dist: f32, radial_out: [2]f32) {
	qx := math.clamp(p.x, -TRACK_HALF_STRAIGHT, TRACK_HALF_STRAIGHT)
	spine_pt = {qx, 0.0}
	diff := p - spine_pt
	dist = vec2_len(diff)
	if dist < 1e-5 {
		radial_out = {0.0, -1.0}
	} else {
		radial_out = {diff.x / dist, diff.y / dist}
	}
	return
}

// Parameterise the oval loop by arc length s in [0, total_len), CCW starting at south start/finish (0, -9).
oval_total_length :: proc() -> f32 {
	return 4.0 * TRACK_HALF_STRAIGHT + 2.0 * math.PI * TRACK_RADIUS
}

oval_point_at_arc :: proc(s_in: f32, lane_offset: f32 = 0.0) -> (pos: [2]f32, tangent: [2]f32) {
	total := oval_total_length()
	s := math.mod(s_in, total)
	if s < 0 {
		s += total
	}
	r := TRACK_RADIUS + lane_offset
	half_arc := math.PI * TRACK_RADIUS

	// Segment 0: south straight east half [0, 9] -> (0, -9) to (9, -9)
	if s < TRACK_HALF_STRAIGHT {
		return {s, -r}, {1.0, 0.0}
	}
	s -= TRACK_HALF_STRAIGHT

	// Segment 1: east semicircle [0, pi*R] -> angle -pi/2 to +pi/2 around (+9, 0)
	if s < half_arc {
		ang := -0.5 * math.PI + (s / TRACK_RADIUS)
		pos = {TRACK_HALF_STRAIGHT + r * math.cos(ang), r * math.sin(ang)}
		tangent = {-math.sin(ang), math.cos(ang)}
		return pos, tangent
	}
	s -= half_arc

	// Segment 2: north straight [0, 18] -> (+9, +9) to (-9, +9)
	if s < 2.0 * TRACK_HALF_STRAIGHT {
		return {TRACK_HALF_STRAIGHT - s, r}, {-1.0, 0.0}
	}
	s -= 2.0 * TRACK_HALF_STRAIGHT

	// Segment 3: west semicircle [0, pi*R] -> angle +pi/2 to +3*pi/2 around (-9, 0)
	if s < half_arc {
		ang := 0.5 * math.PI + (s / TRACK_RADIUS)
		pos = {-TRACK_HALF_STRAIGHT + r * math.cos(ang), r * math.sin(ang)}
		tangent = {-math.sin(ang), math.cos(ang)}
		return pos, tangent
	}
	s -= half_arc

	// Segment 4: south straight west half [0, 9] -> (-9, -9) to (0, -9)
	return {-TRACK_HALF_STRAIGHT + s, -r}, {1.0, 0.0}
}

// Find approximate CCW arc-length coordinate s of an arbitrary position on the oval.
oval_arc_of_pos :: proc(p: [2]f32) -> f32 {
	half_arc := math.PI * TRACK_RADIUS
	if p.x > TRACK_HALF_STRAIGHT {
		ang := math.atan2(p.y, p.x - TRACK_HALF_STRAIGHT) // [-pi/2, +pi/2]
		return TRACK_HALF_STRAIGHT + (ang + 0.5 * math.PI) * TRACK_RADIUS
	}
	if p.x < -TRACK_HALF_STRAIGHT {
		ang := math.atan2(p.y, p.x + TRACK_HALF_STRAIGHT) // [pi/2, pi] or [-pi, -pi/2]
		if ang < 0 {
			ang += 2.0 * math.PI
		}
		return 3.0 * TRACK_HALF_STRAIGHT + half_arc + (ang - 0.5 * math.PI) * TRACK_RADIUS
	}
	if p.y >= 0.0 {
		// North straight heading West
		return TRACK_HALF_STRAIGHT + half_arc + (TRACK_HALF_STRAIGHT - p.x)
	}
	// South straight heading East
	if p.x >= 0.0 {
		return p.x
	}
	return 3.0 * TRACK_HALF_STRAIGHT + 2.0 * half_arc + (p.x + TRACK_HALF_STRAIGHT)
}

cross2d :: proc(a, b: [2]f32) -> f32 {
	return a.x * b.y - a.y * b.x
}

// Anti-cheat directed segment intersection against a checkpoint gate.
segment_crosses_gate :: proc(a0, a1: [2]f32, gate: Checkpoint_Gate) -> bool {
	move := a1 - a0
	if vec2_dot(move, gate.normal) <= 1e-5 {
		return false
	}
	r := move
	s := gate.p1 - gate.p0
	rxs := cross2d(r, s)
	if math.abs(rxs) < 1e-6 {
		return false
	}
	qp := gate.p0 - a0
	t := cross2d(qp, s) / rxs
	u := cross2d(qp, r) / rxs
	return t >= 0.0 && t <= 1.0 && u >= -0.02 && u <= 1.02
}

init_kart :: proc(pos: [2]f32, heading: f32) -> Kart {
	return Kart{
		pos      = pos,
		prev_pos = pos,
		heading  = heading,
		lap      = 1,
		next_cp  = 0,
	}
}

init_world :: proc() -> World {
	w := World{
		player      = init_kart({-2.2, -9.85}, 0.5 * math.PI), // South straight behind start line, facing East
		ai_kart     = init_kart({-2.2, -8.15}, 0.5 * math.PI), // Alongside player on inner lane
		governor    = .Cruiser_45,                             // Default 45% Backyard Cruiser
		camera_mode = .Fixed_Overhead,
		cam_fwd_2d  = {0.0, 1.0},
	}
	w.orient_state, w.orient_dot = classify_orientation(w.player.heading, w.cam_fwd_2d)
	return w
}

reset_player :: proc(w: ^World) {
	w.player = init_kart({-2.2, -9.85}, 0.5 * math.PI)
	w.orient_state, w.orient_dot = classify_orientation(w.player.heading, w.cam_fwd_2d)
}

cycle_governor :: proc(gov: Governor_Stop) -> Governor_Stop {
	switch gov {
	case .Turtle_25:  return .Cruiser_45
	case .Cruiser_45: return .Club_70
	case .Club_70:    return .Turbo_100
	case .Turbo_100:  return .Turtle_25
	}
	return .Cruiser_45
}

cycle_camera :: proc(mode: Camera_Mode) -> Camera_Mode {
	switch mode {
	case .Fixed_Overhead: return .Drivers_Stand
	case .Drivers_Stand:  return .Chase
	case .Chase:          return .Fixed_Overhead
	}
	return .Fixed_Overhead
}

step_kart :: proc(k: ^Kart, throttle_in, steer_in: f32, gov: Governor_Stop, dt: f32) {
	spec := GOVERNOR_SPECS[gov]
	throttle := math.clamp(throttle_in, -1.0, 1.0)
	steer := math.clamp(steer_in, -1.0, 1.0)

	k.throttle_input = throttle
	k.steer_input = steer
	k.prev_pos = k.pos

	// 1. Speed-sensitive steering limit + servo slew smoothing
	delta_eff := STEER_MAX_RAD / (1.0 + STEER_SPEED_FACTOR * k.speed * k.speed)
	target_delta := steer * delta_eff
	max_step := STEER_SLEW_RATE * dt
	diff_delta := target_delta - k.steer_angle
	if diff_delta > max_step {
		k.steer_angle += max_step
	} else if diff_delta < -max_step {
		k.steer_angle -= max_step
	} else {
		k.steer_angle = target_delta
	}

	// 2. Longitudinal dynamics (ESC drag brake, active brake, clean reverse transition)
	max_fwd := spec.max_fwd
	max_rev := 0.50 * max_fwd
	prev_speed := k.speed
	k.braking = false

	if math.abs(throttle) < 0.02 {
		// ESC drag brake to calm stop
		if k.speed > 0 {
			k.speed = max(0.0, k.speed - DRAG_BRAKE * dt)
		} else if k.speed < 0 {
			k.speed = min(0.0, k.speed + DRAG_BRAKE * dt)
		}
	} else if throttle > 0 {
		if k.speed < -0.3 {
			// Active brake out of reverse
			k.braking = true
			k.speed = min(0.0, k.speed + ACTIVE_BRAKE * dt)
		} else {
			if k.speed > max_fwd {
				// Smoothly govern down when switching to a lower speed stop
				k.speed = max(max_fwd, k.speed - DRAG_BRAKE * dt)
			} else {
				k.speed = min(max_fwd, k.speed + throttle * spec.accel * dt)
			}
		}
	} else {
		// throttle < 0: brake when moving forward, else reverse cleanly once |v| < 0.3
		if k.speed > 0.3 {
			k.braking = true
			k.speed = max(0.0, k.speed - ACTIVE_BRAKE * dt)
		} else {
			k.braking = true
			k.speed += throttle * (spec.accel * 0.75) * dt
			if k.speed < -max_rev {
				k.speed = -max_rev
			}
		}
	}
	long_accel := (k.speed - prev_speed) / max(dt, 1e-5)

	// 3. Deterministic planar Ackermann yaw integration: omega = (v / L) * tan(delta)
	omega := (k.speed / KART_WHEELBASE) * math.tan(k.steer_angle)
	k.heading = wrap_angle(k.heading + omega * dt)

	// 4. Integrate planar position with decaying soft-bounce velocity
	fwd := kart_forward_2d(k.heading)
	vel := fwd * k.speed + k.bounce_vel
	k.pos += vel * dt
	k.bounce_vel *= math.exp(-8.5 * dt)
	if vec2_len(k.bounce_vel) < 0.02 {
		k.bounce_vel = {0, 0}
	}

	// 5. Soft bouncy foam border response (exact stadium corridor SDF, zero wall sticking)
	spine_pt, d_spine, radial_out := track_spine_sample(k.pos)
	max_r := TRACK_OUTER_RADIUS - KART_COLLISION_RADIUS
	min_r := TRACK_INNER_RADIUS + KART_COLLISION_RADIUS

	hit_wall := false
	inward_n := [2]f32{0, 0}
	if d_spine > max_r {
		hit_wall = true
		k.pos = spine_pt + radial_out * max_r
		inward_n = -radial_out
	} else if d_spine < min_r {
		hit_wall = true
		k.pos = spine_pt + radial_out * min_r
		inward_n = radial_out
	}

	if hit_wall {
		if k.wall_hit_timer <= 0 {
			k.wall_hits += 1
		}
		k.wall_hit_timer = 0.22

		// Aligning yaw nudge toward wall tangent so nose-first impacts curve smoothly back onto track.
		// Choose the tangent aligned with forward motion (or CCW track flow if dead perpendicular).
		ccw_tangent := [2]f32{-radial_out.y, radial_out.x}
		wall_tangent := ccw_tangent
		if vec2_dot(fwd, ccw_tangent) < -0.15 {
			wall_tangent = -ccw_tangent
		}

		vel_now := fwd * k.speed + k.bounce_vel
		v_n := vec2_dot(vel_now, inward_n)
		vel_reflected := vel_now
		if v_n < 0 {
			vel_t := vel_now - inward_n * v_n
			vel_reflected = vel_t * BORDER_TANGENT_KEEP + inward_n * (-v_n * BORDER_RESTITUTION)
		}

		perp_factor := math.abs(vec2_dot(fwd, inward_n))
		if perp_factor > 0.30 || vec2_dot(fwd, inward_n) < -0.20 {
			target_h := math.atan2(wall_tangent.x, wall_tangent.y)
			dh := wrap_angle(target_h - k.heading)
			impact_nudge: f32 = 0.0
			if v_n < -0.4 && perp_factor > 0.65 {
				impact_nudge = math.clamp(dh, -0.55, 0.55)
			}
			nudge_rate: f32 = 5.5 if perp_factor <= 0.85 else 11.0
			step_nudge := math.clamp(dh - impact_nudge, -nudge_rate * dt, nudge_rate * dt)
			k.heading = wrap_angle(k.heading + impact_nudge + step_nudge)
		}

		// Project reflected velocity onto updated forward heading so deflected karts glide cleanly forward
		new_fwd := kart_forward_2d(k.heading)
		if v_n < 0 {
			proj_speed := vec2_dot(vel_reflected, new_fwd)
			if throttle > 0.2 && proj_speed < 2.2 {
				// Foam bumper redirects perpendicular energy into a gentle forward tangential glide
				k.speed = max(proj_speed, min(spec.max_fwd * 0.45, 2.2))
				k.bounce_vel = inward_n * (-v_n * BORDER_RESTITUTION)
			} else {
				k.speed = proj_speed
				k.bounce_vel = vel_reflected - new_fwd * k.speed
			}
		}
	} else if k.wall_hit_timer > 0 {
		k.wall_hit_timer = max(0.0, k.wall_hit_timer - dt)
	}

	// 6. Ordered anti-cheat checkpoint & lap timer update
	k.lap_timer += dt
	gate := CHECKPOINTS[k.next_cp]
	if segment_crosses_gate(k.prev_pos, k.pos, gate) {
		k.next_cp += 1
		if k.next_cp >= len(CHECKPOINTS) {
			k.last_lap_time = k.lap_timer
			if k.best_lap_time <= 0.0 || k.last_lap_time < k.best_lap_time {
				k.best_lap_time = k.last_lap_time
			}
			k.lap += 1
			k.laps_completed += 1
			k.lap_timer = 0.0
			k.next_cp = 0
		}
	}

	// 7. Expressive chassis body roll & pitch + wheel spin
	max_roll := f32(7.0 * math.RAD_PER_DEG)
	max_pitch := f32(3.5 * math.RAD_PER_DEG)
	lat_accel := omega * k.speed
	target_roll := math.clamp(lat_accel * 0.016, -max_roll, max_roll)
	target_pitch := math.clamp(long_accel * 0.0045, -max_pitch, max_pitch)
	k.body_roll += (target_roll - k.body_roll) * min(1.0, 10.0 * dt)
	k.body_pitch += (target_pitch - k.body_pitch) * min(1.0, 10.0 * dt)
	k.wheel_spin += (k.speed / 0.24) * dt
}

// Gentle kart-to-kart foam bumper separation so shared-screen racing feels playful, never clipping.
resolve_kart_pair :: proc(a, b: ^Kart) {
	min_dist := 2.0 * KART_COLLISION_RADIUS
	diff := a.pos - b.pos
	d := vec2_len(diff)
	if d > 1e-4 && d < min_dist {
		n := diff / d
		push := 0.5 * (min_dist - d)
		a.pos += n * push
		b.pos -= n * push
		a.bounce_vel += n * 1.1
		b.bounce_vel -= n * 1.1
	}
}

// Pure-pursuit looping controller for AI pace kart (and deterministic scripted smoke drive).
compute_pure_pursuit_input :: proc(k: ^Kart, lane_offset: f32, lookahead: f32, throttle_level: f32) -> (throttle, steer: f32) {
	s_now := oval_arc_of_pos(k.pos)
	target_pos, _ := oval_point_at_arc(s_now + lookahead, lane_offset)
	to_target := target_pos - k.pos
	fwd := kart_forward_2d(k.heading)
	right := kart_right_2d(k.heading)

	local_fwd := vec2_dot(to_target, fwd)
	local_right := vec2_dot(to_target, right)
	bearing := math.atan2(local_right, max(local_fwd, 0.2))

	steer = math.clamp(bearing * 1.55, -1.0, 1.0)
	// Slightly feather throttle into sharper curves for smooth kid-friendly pace
	throttle = throttle_level * (1.0 - 0.22 * math.abs(steer))
	return throttle, steer
}

step_world :: proc(w: ^World, player_throttle, player_steer: f32, dt: f32) {
	step_kart(&w.player, player_throttle, player_steer, w.governor, dt)

	// AI pace kart cruises gently on the inner-mid lane at Backyard Cruiser pace
	ai_t, ai_s := compute_pure_pursuit_input(&w.ai_kart, -1.05, 3.8, 0.86)
	step_kart(&w.ai_kart, ai_t, ai_s, .Cruiser_45, dt)

	resolve_kart_pair(&w.player, &w.ai_kart)

	w.sim_time += dt
	w.ticks += 1
	w.orient_state, w.orient_dot = classify_orientation(w.player.heading, w.cam_fwd_2d)
}
