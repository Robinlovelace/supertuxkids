const std = @import("std");
const math = std.math;

/// Shared Spike Benchmark Simulation Constants (from docs/GAME_DESIGN.md)
pub const FIXED_DT: f32 = 1.0 / 60.0;
pub const MAX_FRAME_DT: f32 = 0.05;

// Backyard Driveway Oval geometry (2D plane: +X = East, +Y = North)
pub const STRAIGHT_HALF_LEN: f32 = 9.0; // Total straight length = 18.0
pub const LOOP_RADIUS: f32 = 9.0; // South straight at y = -9.0, North straight at y = +9.0
pub const ROAD_WIDTH: f32 = 6.5;
pub const ROAD_HALF_WIDTH: f32 = ROAD_WIDTH * 0.5; // +/- 3.25 from centreline
pub const ARENA_WIDTH: f32 = 40.0;
pub const ARENA_HEIGHT: f32 = 26.0;

// Kart geometry and Ackermann steering parameters
pub const KART_LENGTH: f32 = 1.8;
pub const KART_WIDTH: f32 = 1.15;
pub const WHEELBASE: f32 = 1.4;
pub const KART_COLLISION_RADIUS: f32 = 0.65;
pub const MAX_STEER_RAD: f32 = 34.0 * math.pi / 180.0; // 0.5934119 rad
pub const SERVO_SLEW_RATE: f32 = 4.8; // rad/s
pub const SPEED_STEER_FACTOR: f32 = 0.018;

// Longitudinal dynamics
pub const BASE_ACCEL: f32 = 10.5; // Backyard Cruiser (45%) baseline
pub const DRAG_BRAKE: f32 = 7.0;
pub const ACTIVE_BRAKE: f32 = 16.0;

// Soft bouncy foam border parameters
pub const BORDER_RESTITUTION: f32 = 0.35;
pub const BORDER_TANGENTIAL_KEEP: f32 = 0.75;

pub const GovernorMode = enum(u8) {
    turtle = 0, // 25%
    cruiser = 1, // 45% (default)
    club = 2, // 70%
    turbo = 3, // 100%

    pub fn percent(self: GovernorMode) u8 {
        return switch (self) {
            .turtle => 25,
            .cruiser => 45,
            .club => 70,
            .turbo => 100,
        };
    }

    pub fn maxForwardSpeed(self: GovernorMode) f32 {
        return switch (self) {
            .turtle => 4.5,
            .cruiser => 7.5,
            .club => 11.5,
            .turbo => 15.5,
        };
    }

    pub fn maxReverseSpeed(self: GovernorMode) f32 {
        return self.maxForwardSpeed() * 0.5;
    }

    pub fn accel(self: GovernorMode) f32 {
        // Scales smoothly from 10.5 u/s^2 at Backyard Cruiser (7.5 u/s)
        return BASE_ACCEL * (self.maxForwardSpeed() / 7.5);
    }

    pub fn label(self: GovernorMode) [:0]const u8 {
        return switch (self) {
            .turtle => "25% TURTLE",
            .cruiser => "45% CRUISER",
            .club => "70% CLUB",
            .turbo => "100% TURBO",
        };
    }

    pub fn next(self: GovernorMode) GovernorMode {
        return @enumFromInt((@intFromEnum(self) + 1) % 4);
    }
};

pub const CameraMode = enum(u8) {
    fixed_overhead = 0,
    driver_stand = 1,
    chase = 2,

    pub fn next(self: CameraMode) CameraMode {
        return @enumFromInt((@intFromEnum(self) + 1) % 3);
    }

    pub fn label(self: CameraMode) [:0]const u8 {
        return switch (self) {
            .fixed_overhead => "FIXED OVERHEAD",
            .driver_stand => "DRIVER'S STAND",
            .chase => "CHASE CAM",
        };
    }
};

pub const Orientation = enum(u8) {
    away,
    sideways,
    toward,

    pub fn label(self: Orientation) [:0]const u8 {
        return switch (self) {
            .away => "AWAY",
            .sideways => "SIDEWAYS",
            .toward => "TOWARD - FLIP!",
        };
    }
};

pub const Vec2 = struct {
    x: f32,
    y: f32,

    pub fn dot(a: Vec2, b: Vec2) f32 {
        return a.x * b.x + a.y * b.y;
    }

    pub fn len(v: Vec2) f32 {
        return @sqrt(v.x * v.x + v.y * v.y);
    }
};

/// Ordered anti-cheat checkpoint gate around the Backyard Driveway Oval (CCW).
/// Player spawns on the south straight just behind (0, -9.0) heading East (+X):
/// CP 0 = East bend (18, 0) heading North
/// CP 1 = North straight (0, +9) heading West
/// CP 2 = West bend (-18, 0) heading South (TOWARD driver's stand!)
/// CP 3 = South Start/Finish (0, -9) heading East -> increments lap!
pub const Checkpoint = struct {
    cx: f32,
    cy: f32,
    nx: f32, // Forward crossing unit normal X
    ny: f32, // Forward crossing unit normal Y
    is_finish: bool,
};

pub const CHECKPOINTS = [4]Checkpoint{
    .{ .cx = STRAIGHT_HALF_LEN + LOOP_RADIUS, .cy = 0.0, .nx = 0.0, .ny = 1.0, .is_finish = false },
    .{ .cx = 0.0, .cy = LOOP_RADIUS, .nx = -1.0, .ny = 0.0, .is_finish = false },
    .{ .cx = -(STRAIGHT_HALF_LEN + LOOP_RADIUS), .cy = 0.0, .nx = 0.0, .ny = -1.0, .is_finish = false },
    .{ .cx = 0.0, .cy = -LOOP_RADIUS, .nx = 1.0, .ny = 0.0, .is_finish = true },
};

pub const TrackSample = struct {
    /// Signed distance from oval centreline (+ outside, - inside)
    offset: f32,
    /// Unit outward radial vector from the oval medial line segment
    out_nx: f32,
    out_ny: f32,
    /// Unit CCW tangent along the track at this position
    tan_x: f32,
    tan_y: f32,
};

/// Evaluate exact C1-smooth signed-distance corridor for the Backyard Driveway Oval.
pub fn sampleOval(x: f32, y: f32) TrackSample {
    const cx = math.clamp(x, -STRAIGHT_HALF_LEN, STRAIGHT_HALF_LEN);
    const dx = x - cx;
    const dy = y;
    const dist = @sqrt(dx * dx + dy * dy);
    const out_nx: f32 = if (dist > 1e-5) dx / dist else 0.0;
    const out_ny: f32 = if (dist > 1e-5) dy / dist else -1.0;
    // CCW tangent is 90 deg CCW from outward normal: (-out_ny, out_nx)
    return .{
        .offset = dist - LOOP_RADIUS,
        .out_nx = out_nx,
        .out_ny = out_ny,
        .tan_x = -out_ny,
        .tan_y = out_nx,
    };
}

/// Parametric CCW point along the Backyard Driveway Oval centreline, s in [0, totalLength).
pub fn ovalTotalLength() f32 {
    return 4.0 * STRAIGHT_HALF_LEN + 2.0 * math.pi * LOOP_RADIUS;
}

pub fn ovalPointAtArc(s_in: f32) struct { x: f32, y: f32, yaw: f32 } {
    const total = ovalTotalLength();
    var s = @mod(s_in, total);
    if (s < 0.0) s += total;

    const straight_len = 2.0 * STRAIGHT_HALF_LEN;
    const semi_len = math.pi * LOOP_RADIUS;

    // Segment 0: South straight from (-9, -9) -> (+9, -9), yaw = 0
    if (s < straight_len) {
        return .{ .x = -STRAIGHT_HALF_LEN + s, .y = -LOOP_RADIUS, .yaw = 0.0 };
    }
    s -= straight_len;

    // Segment 1: East semicircle centred at (+9, 0), angle from -pi/2 -> +pi/2
    if (s < semi_len) {
        const theta = -math.pi * 0.5 + (s / LOOP_RADIUS);
        return .{
            .x = STRAIGHT_HALF_LEN + LOOP_RADIUS * @cos(theta),
            .y = LOOP_RADIUS * @sin(theta),
            .yaw = theta + math.pi * 0.5,
        };
    }
    s -= semi_len;

    // Segment 2: North straight from (+9, +9) -> (-9, +9), yaw = pi
    if (s < straight_len) {
        return .{ .x = STRAIGHT_HALF_LEN - s, .y = LOOP_RADIUS, .yaw = math.pi };
    }
    s -= straight_len;

    // Segment 3: West semicircle centred at (-9, 0), angle from +pi/2 -> +3*pi/2
    const theta = math.pi * 0.5 + (s / LOOP_RADIUS);
    return .{
        .x = -STRAIGHT_HALF_LEN + LOOP_RADIUS * @cos(theta),
        .y = LOOP_RADIUS * @sin(theta),
        .yaw = theta + math.pi * 0.5,
    };
}

/// Classify kart orientation relative to stationary south-facing camera looking +Y (North).
pub fn classifyOrientation(yaw: f32) Orientation {
    const fwd_y = @sin(yaw); // dot(car_forward_2d, (0, 1))
    if (fwd_y < -0.25) return .toward;
    if (fwd_y > 0.25) return .away;
    return .sideways;
}

pub fn wrapAngle(a_in: f32) f32 {
    var a = a_in;
    while (a > math.pi) a -= 2.0 * math.pi;
    while (a < -math.pi) a += 2.0 * math.pi;
    return a;
}

pub const Kart = struct {
    x: f32,
    y: f32,
    /// Heading angle in radians: 0 = East (+X), +pi/2 = North (+Y, away), -pi/2 = South (-Y, toward)
    yaw: f32,
    /// Signed longitudinal speed in u/s
    speed: f32 = 0.0,
    /// Planar velocity vector (includes soft-border bounce component before decaying cleanly)
    vx: f32 = 0.0,
    vy: f32 = 0.0,
    /// Current front wheel steering angle in radians (+ = car-left / CCW, - = car-right / CW)
    steer_angle: f32 = 0.0,
    /// Visual chassis lean into corners (radians) and accel/brake pitch (radians)
    body_roll: f32 = 0.0,
    body_pitch: f32 = 0.0,
    /// Visual flags
    braking: bool = false,
    wall_contact: bool = false,
    wall_bounces: u32 = 0,
    /// Ordered checkpoint & lap state
    next_cp: u8 = 0,
    lap: u32 = 1,
    completed_laps: u32 = 0,
    lap_timer: f32 = 0.0,
    last_lap_time: ?f32 = null,
    best_lap_time: ?f32 = null,
    lap_flash_timer: f32 = 0.0,
    cp_flash_timer: f32 = 0.0,

    pub fn initPlayer() Kart {
        return .{
            .x = -1.6,
            .y = -LOOP_RADIUS - 0.85,
            .yaw = 0.0,
        };
    }

    pub fn initAiPace() Kart {
        return .{
            .x = 4.5,
            .y = -LOOP_RADIUS + 1.0,
            .yaw = 0.0,
            .speed = 4.0,
            .vx = 4.0,
            .vy = 0.0,
        };
    }

    pub fn forward(self: Kart) Vec2 {
        return .{ .x = @cos(self.yaw), .y = @sin(self.yaw) };
    }

    /// Step deterministic 60 Hz Ackermann dynamics, soft foam borders, and anti-cheat checkpoints.
    /// `throttle` in [-1, +1] (+ forward, - brake/reverse)
    /// `steer_input` in [-1, +1] (-1 = car-left / Blue, +1 = car-right / Orange)
    pub fn step(self: *Kart, throttle: f32, steer_input: f32, governor: GovernorMode, dt: f32) void {
        const prev_x = self.x;
        const prev_y = self.y;
        const prev_speed = self.speed;

        const max_fwd = governor.maxForwardSpeed();
        const max_rev = governor.maxReverseSpeed();
        const accel = governor.accel();

        // 1. Speed-sensitive Ackermann steering servo slew
        // steer_input > 0 (Orange / car-right) => negative delta (CW yaw)
        const delta_eff = MAX_STEER_RAD / (1.0 + SPEED_STEER_FACTOR * self.speed * self.speed);
        const target_delta = -math.clamp(steer_input, -1.0, 1.0) * delta_eff;
        const max_step = SERVO_SLEW_RATE * dt;
        const delta_diff = target_delta - self.steer_angle;
        if (@abs(delta_diff) <= max_step) {
            self.steer_angle = target_delta;
        } else {
            self.steer_angle += math.copysign(max_step, delta_diff);
        }

        // 2. Longitudinal throttle, ESC drag braking, active braking, and smooth reverse transition
        const thr = math.clamp(throttle, -1.0, 1.0);
        self.braking = false;
        if (thr > 0.02) {
            if (self.speed < -0.3) {
                self.braking = true;
                self.speed = @min(0.0, self.speed + ACTIVE_BRAKE * dt);
            } else {
                self.speed = @min(max_fwd, self.speed + thr * accel * dt);
            }
        } else if (thr < -0.02) {
            if (self.speed > 0.3) {
                self.braking = true;
                self.speed = @max(0.0, self.speed - ACTIVE_BRAKE * dt);
            } else {
                self.braking = true;
                self.speed = @max(-max_rev, self.speed + thr * accel * 0.75 * dt);
            }
        } else {
            // ESC drag braking brings kart cleanly to a stop
            const drag = DRAG_BRAKE * dt;
            if (@abs(self.speed) <= drag) {
                self.speed = 0.0;
            } else {
                self.speed -= math.copysign(drag, self.speed);
            }
        }

        // Enforce live governor speed cap immediately if player drops to a lower cap mid-straight
        if (self.speed > max_fwd) {
            self.speed = @max(max_fwd, self.speed - ACTIVE_BRAKE * dt);
        } else if (self.speed < -max_rev) {
            self.speed = @min(-max_rev, self.speed + ACTIVE_BRAKE * dt);
        }

        // 3. Ackermann bicycle yaw integration: omega = (v / L) * tan(delta)
        // Because speed is signed, reversing automatically inverts yaw direction.
        const omega = (self.speed / WHEELBASE) * @tan(self.steer_angle);
        self.yaw = wrapAngle(self.yaw + omega * dt);

        // Blend planar velocity cleanly toward forward heading (preserves crisp bounce impulses)
        const fwd = self.forward();
        const target_vx = fwd.x * self.speed;
        const target_vy = fwd.y * self.speed;
        const grip_blend: f32 = if (governor == .club or governor == .turbo) 10.0 else 16.0;
        const alpha = @min(1.0, grip_blend * dt);
        self.vx += (target_vx - self.vx) * alpha;
        self.vy += (target_vy - self.vy) * alpha;

        self.x += self.vx * dt;
        self.y += self.vy * dt;

        // 4. Soft bouncy foam border response (zero wall snagging)
        self.resolveSoftBorders(dt);

        // 5. Visual body roll (up to 7 deg) and accel/brake pitch
        const lat_accel = self.speed * omega;
        const max_roll = 7.0 * math.pi / 180.0;
        const target_roll = math.clamp(lat_accel * 0.015, -max_roll, max_roll);
        self.body_roll += (target_roll - self.body_roll) * @min(1.0, 10.0 * dt);

        const long_accel = (self.speed - prev_speed) / dt;
        const max_pitch = 4.0 * math.pi / 180.0;
        const target_pitch = math.clamp(-long_accel * 0.004, -max_pitch, max_pitch);
        self.body_pitch += (target_pitch - self.body_pitch) * @min(1.0, 12.0 * dt);

        // 6. Ordered anti-cheat checkpoint and lap tracking
        self.lap_timer += dt;
        if (self.lap_flash_timer > 0.0) self.lap_flash_timer = @max(0.0, self.lap_flash_timer - dt);
        if (self.cp_flash_timer > 0.0) self.cp_flash_timer = @max(0.0, self.cp_flash_timer - dt);

        self.checkCheckpoints(prev_x, prev_y);
    }

    fn resolveSoftBorders(self: *Kart, dt: f32) void {
        const sample = sampleOval(self.x, self.y);
        const max_offset = ROAD_HALF_WIDTH - KART_COLLISION_RADIUS;
        self.wall_contact = false;

        var nx: f32 = 0.0;
        var ny: f32 = 0.0;
        var pen: f32 = 0.0;

        if (sample.offset > max_offset) {
            // Hit outer foam rail -> push inward
            nx = -sample.out_nx;
            ny = -sample.out_ny;
            pen = sample.offset - max_offset;
        } else if (sample.offset < -max_offset) {
            // Hit inner foam rail -> push outward
            nx = sample.out_nx;
            ny = sample.out_ny;
            pen = -max_offset - sample.offset;
        } else {
            return;
        }

        self.wall_contact = true;
        self.wall_bounces += 1;

        // Push cleanly back inside corridor along inward normal
        self.x += nx * pen;
        self.y += ny * pen;

        // Decompose velocity into normal and tangential components
        const v_n = self.vx * nx + self.vy * ny;
        const vt_x = self.vx - v_n * nx;
        const vt_y = self.vy - v_n * ny;

        // Distinct impact vs continuous gentle rail-glide so foam bumpers bounce cleanly
        // without acting like sticky glue on sustained wall rubs.
        const tang_keep: f32 = if (v_n < -1.0) BORDER_TANGENTIAL_KEEP else 0.985;
        if (v_n < 0.0) {
            const bounce_n = -v_n * BORDER_RESTITUTION;
            self.vx = vt_x * tang_keep + nx * bounce_n;
            self.vy = vt_y * tang_keep + ny * bounce_n;
        } else {
            self.vx = vt_x * tang_keep + nx * v_n;
            self.vy = vt_y * tang_keep + ny * v_n;
        }

        // Choose wall tangent aligned with current heading or CCW track flow
        const fwd = self.forward();
        const fwd_dot_n = fwd.x * nx + fwd.y * ny;
        var tx = -ny;
        var ty = nx;
        const dot_curr = fwd.x * tx + fwd.y * ty;
        const dot_flow = sample.tan_x * tx + sample.tan_y * ty;
        if (dot_curr < -0.15 or (@abs(dot_curr) <= 0.15 and dot_flow < 0.0)) {
            tx = -tx;
            ty = -ty;
        }

        const target_yaw = math.atan2(ty, tx);
        const diff = wrapAngle(target_yaw - self.yaw);

        if (fwd_dot_n < -0.60 and self.speed >= 0.0) {
            // Nearly perpendicular nose-first hit: deflect heading toward wall tangent and glide cleanly
            const turn_step = math.clamp(diff * 0.55, -0.65, 0.65);
            self.yaw = wrapAngle(self.yaw + turn_step);

            const glide = @max(@abs(vt_x * tx + vt_y * ty) * BORDER_TANGENTIAL_KEEP, 2.4);
            const rebound = @max(-v_n * BORDER_RESTITUTION, 0.55);
            self.vx = tx * glide + nx * rebound;
            self.vy = ty * glide + ny * rebound;
            self.speed = @max(glide * 0.90, 2.0);
            return;
        } else if (fwd_dot_n > 0.60 and self.speed < 0.0) {
            // Reversing tail-first into barrier: softly rebound forward
            self.speed = @max(self.speed * 0.35, -1.0);
            return;
        }

        // Shallow rail glance: gently steer nose parallel to the curved foam bumper
        if (fwd_dot_n < -0.05 and self.speed > 0.2) {
            self.yaw = wrapAngle(self.yaw + diff * @min(1.0, 5.5 * dt));
        }

        const post_fwd = self.forward();
        const projected = self.vx * post_fwd.x + self.vy * post_fwd.y;
        self.speed = if (self.speed >= 0.0) @max(0.0, projected) else @min(0.0, projected);
    }

    fn checkCheckpoints(self: *Kart, prev_x: f32, prev_y: f32) void {
        const cp = CHECKPOINTS[self.next_cp];

        // Lateral distance from checkpoint centreline (must cross through the actual gate width)
        const rel_x = self.x - cp.cx;
        const rel_y = self.y - cp.cy;
        const prev_rel_x = prev_x - cp.cx;
        const prev_rel_y = prev_y - cp.cy;

        // Signed distance along checkpoint forward normal
        const prev_side = prev_rel_x * cp.nx + prev_rel_y * cp.ny;
        const curr_side = rel_x * cp.nx + rel_y * cp.ny;

        // Lateral distance perpendicular to forward normal
        const lat = @abs(-rel_x * cp.ny + rel_y * cp.nx);

        // Must cross in forward direction from negative side to >= 0 inside gate corridor
        if (prev_side < 0.0 and curr_side >= 0.0 and lat <= ROAD_HALF_WIDTH + 1.0) {
            if (cp.is_finish) {
                // Completed full ordered loop!
                self.completed_laps += 1;
                self.lap += 1;
                self.last_lap_time = self.lap_timer;
                if (self.best_lap_time == null or self.lap_timer < self.best_lap_time.?) {
                    self.best_lap_time = self.lap_timer;
                }
                self.lap_timer = 0.0;
                self.next_cp = 0;
                self.lap_flash_timer = 1.6;
            } else {
                self.next_cp += 1;
                self.cp_flash_timer = 0.65;
            }
        }
    }
};

/// Pure-pursuit autopilot for the friendly looping AI pace kart (and smoke-test demo).
pub fn computeOvalAutopilot(kart: Kart, lane_offset: f32, lookahead: f32, target_speed_frac: f32) struct { throttle: f32, steer: f32 } {
    // Project kart onto oval arc parameter s
    const total = ovalTotalLength();
    const straight_len = 2.0 * STRAIGHT_HALF_LEN;
    const semi_len = math.pi * LOOP_RADIUS;

    var s: f32 = 0.0;
    if (kart.x > STRAIGHT_HALF_LEN) {
        // East semicircle
        const theta = math.atan2(kart.y, kart.x - STRAIGHT_HALF_LEN); // [-pi/2, +pi/2]
        s = straight_len + (theta + math.pi * 0.5) * LOOP_RADIUS;
    } else if (kart.x < -STRAIGHT_HALF_LEN) {
        // West semicircle
        var theta = math.atan2(kart.y, kart.x + STRAIGHT_HALF_LEN);
        if (theta < 0.0) theta += 2.0 * math.pi; // [pi/2, 3*pi/2]
        s = straight_len + semi_len + straight_len + (theta - math.pi * 0.5) * LOOP_RADIUS;
    } else if (kart.y <= 0.0) {
        // South straight
        s = kart.x + STRAIGHT_HALF_LEN;
    } else {
        // North straight
        s = straight_len + semi_len + (STRAIGHT_HALF_LEN - kart.x);
    }

    const pt = ovalPointAtArc(@mod(s + lookahead, total));
    // Apply lateral lane offset along inward/outward normal (outward = right of CCW)
    const out_x = @sin(pt.yaw);
    const out_y = -@cos(pt.yaw);
    const aim_x = pt.x + out_x * lane_offset;
    const aim_y = pt.y + out_y * lane_offset;

    const dx = aim_x - kart.x;
    const dy = aim_y - kart.y;
    const desired_yaw = math.atan2(dy, dx);
    const err = wrapAngle(desired_yaw - kart.yaw);

    // err > 0 means target is to car-left (Blue -> steer_input < 0)
    // err < 0 means target is to car-right (Orange -> steer_input > 0)
    const steer = math.clamp(-err * 1.45, -1.0, 1.0);
    const corner_trim = 1.0 - 0.22 * @abs(steer);
    return .{
        .throttle = math.clamp(target_speed_frac * corner_trim, 0.25, 1.0),
        .steer = steer,
    };
}

pub const World = struct {
    player: Kart,
    ai_pace: Kart,
    governor: GovernorMode = .cruiser, // Default 45% Backyard Cruiser
    camera_mode: CameraMode = .fixed_overhead,
    sim_ticks: u64 = 0,
    /// Smoothly damped chase camera yaw and driver-stand look-at target
    chase_yaw: f32 = 0.0,
    stand_target_x: f32 = 0.0,
    stand_target_y: f32 = -2.0,

    pub fn init() World {
        const player = Kart.initPlayer();
        return .{
            .player = player,
            .ai_pace = Kart.initAiPace(),
            .chase_yaw = player.yaw,
            .stand_target_x = player.x * 0.25,
            .stand_target_y = player.y * 0.25,
        };
    }

    pub fn reset(self: *World) void {
        self.player = Kart.initPlayer();
        self.ai_pace = Kart.initAiPace();
        self.chase_yaw = self.player.yaw;
        self.stand_target_x = 0.0;
        self.stand_target_y = -2.0;
    }

    pub fn step(self: *World, throttle: f32, steer_input: f32) void {
        self.player.step(throttle, steer_input, self.governor, FIXED_DT);

        // Friendly looping AI pace kart running slightly gentler on the inner-middle lane
        const ai_cmd = computeOvalAutopilot(self.ai_pace, -1.1, 4.2, 0.84);
        self.ai_pace.step(ai_cmd.throttle, ai_cmd.steer, self.governor, FIXED_DT);

        // Smooth camera tracking state
        const yaw_diff = wrapAngle(self.player.yaw - self.chase_yaw);
        self.chase_yaw = wrapAngle(self.chase_yaw + yaw_diff * @min(1.0, 6.0 * FIXED_DT));

        // Driver's stand camera gently pans within tight track bounds without ever orbiting
        const goal_x = math.clamp(self.player.x * 0.38, -7.5, 7.5);
        const goal_y = math.clamp(self.player.y * 0.35, -4.5, 4.5);
        self.stand_target_x += (goal_x - self.stand_target_x) * @min(1.0, 4.0 * FIXED_DT);
        self.stand_target_y += (goal_y - self.stand_target_y) * @min(1.0, 4.0 * FIXED_DT);

        self.sim_ticks += 1;
    }
};

// -----------------------------------------------------------------------------
// Automated Unit Tests (Ackermann Reversal, Governor, Checkpoints, Soft Borders)
// -----------------------------------------------------------------------------

test "Ackermann steering reverses screen left/right between AWAY and TOWARD" {
    // 1. Driving AWAY (North on East bend, yaw = +pi/2): steering RIGHT (+1.0) moves kart screen-RIGHT (+X)
    const east_x = STRAIGHT_HALF_LEN + LOOP_RADIUS;
    var away_kart = Kart{ .x = east_x, .y = 0.0, .yaw = math.pi * 0.5, .speed = 6.0, .vx = 0.0, .vy = 6.0 };
    try std.testing.expectEqual(Orientation.away, classifyOrientation(away_kart.yaw));
    for (0..24) |_| {
        away_kart.step(0.8, 1.0, .cruiser, FIXED_DT);
    }
    try std.testing.expect(away_kart.x > east_x + 0.5);

    // 2. Driving TOWARD (South on West bend, yaw = -pi/2): steering RIGHT (+1.0) moves kart screen-LEFT (-X)
    const west_x = -(STRAIGHT_HALF_LEN + LOOP_RADIUS);
    var toward_kart = Kart{ .x = west_x, .y = 0.0, .yaw = -math.pi * 0.5, .speed = 6.0, .vx = 0.0, .vy = -6.0 };
    try std.testing.expectEqual(Orientation.toward, classifyOrientation(toward_kart.yaw));
    for (0..24) |_| {
        toward_kart.step(0.8, 1.0, .cruiser, FIXED_DT);
    }
    try std.testing.expect(toward_kart.x < west_x - 0.5);

    // 3. Reversing while facing North on East bend: signed v < 0 flips omega sign (real RC reverse!)
    var rev_kart = Kart{ .x = east_x, .y = 0.0, .yaw = math.pi * 0.5, .speed = -3.0, .vx = 0.0, .vy = -3.0 };
    const initial_yaw = rev_kart.yaw;
    for (0..20) |_| {
        rev_kart.step(-0.8, 1.0, .cruiser, FIXED_DT);
    }
    // Steering right while reversing swings nose left (+yaw) and tail right (+X)
    try std.testing.expect(rev_kart.yaw > initial_yaw + 0.1);
}

test "Speed governor stops cap forward and reverse speed accurately" {
    const modes = [_]GovernorMode{ .turtle, .cruiser, .club, .turbo };
    const expected_fwd = [_]f32{ 4.5, 7.5, 11.5, 15.5 };

    for (modes, expected_fwd) |mode, cap| {
        var kart = Kart{ .x = -8.0, .y = -LOOP_RADIUS, .yaw = 0.0 };
        for (0..180) |_| {
            kart.x = -8.0; // Hold position on straight to test pure speed saturation
            kart.step(1.0, 0.0, mode, FIXED_DT);
        }
        try std.testing.expectApproxEqAbs(cap, kart.speed, 0.05);

        // Verify reverse cap = 50% of forward cap
        var rev = Kart{ .x = 8.0, .y = -LOOP_RADIUS, .yaw = 0.0 };
        for (0..240) |_| {
            rev.x = 8.0;
            rev.step(-1.0, 0.0, mode, FIXED_DT);
        }
        try std.testing.expectApproxEqAbs(-cap * 0.5, rev.speed, 0.05);
    }
}

test "Anti-cheat checkpoint ordering ignores backing over finish and counts full ordered loop" {
    var world = World.init();

    // Backing up over Start/Finish (0, -9) must NOT increment lap or checkpoints
    world.player.x = 0.5;
    world.player.y = -LOOP_RADIUS;
    world.player.yaw = 0.0;
    for (0..90) |_| {
        world.player.step(-1.0, 0.0, .cruiser, FIXED_DT);
    }
    try std.testing.expectEqual(@as(u32, 0), world.player.completed_laps);
    try std.testing.expectEqual(@as(u8, 0), world.player.next_cp);

    // Driving forward over Start/Finish without crossing East/North/West must NOT increment lap
    world.reset();
    for (0..60) |_| {
        world.player.step(1.0, 0.0, .cruiser, FIXED_DT);
    }
    try std.testing.expectEqual(@as(u32, 0), world.player.completed_laps);

    // Full ordered CCW lap via autopilot completes 1 lap and records valid lap time
    world.reset();
    world.governor = .club;
    var saw_away = false;
    var saw_toward = false;
    for (0..1200) |_| {
        const cmd = computeOvalAutopilot(world.player, 0.0, 4.0, 1.0);
        world.step(cmd.throttle, cmd.steer);
        const ori = classifyOrientation(world.player.yaw);
        if (ori == .away) saw_away = true;
        if (ori == .toward) saw_toward = true;
        if (world.player.completed_laps >= 1) break;
    }
    try std.testing.expect(saw_away);
    try std.testing.expect(saw_toward);
    try std.testing.expectEqual(@as(u32, 1), world.player.completed_laps);
    try std.testing.expect(world.player.last_lap_time != null);
    try std.testing.expect(world.player.last_lap_time.? > 5.0 and world.player.last_lap_time.? < 20.0);
}

test "Soft bouncy foam borders never trap or snag a perpendicular nose-first kart" {
    // Drive straight South nose-first into the outer South foam rail at full throttle
    var kart = Kart{
        .x = 0.0,
        .y = -LOOP_RADIUS - 1.5,
        .yaw = -math.pi * 0.5,
        .speed = 6.0,
        .vx = 0.0,
        .vy = -6.0,
    };

    var bounces: u32 = 0;
    const start_x = kart.x;
    for (0..120) |_| {
        kart.step(1.0, 0.0, .cruiser, FIXED_DT);
        if (kart.wall_contact) bounces += 1;
        // Must stay strictly inside the foam corridor
        const sample = sampleOval(kart.x, kart.y);
        try std.testing.expect(@abs(sample.offset) <= ROAD_HALF_WIDTH - KART_COLLISION_RADIUS + 0.05);
    }

    // Must have bounced cleanly, aligned along the wall, and glided away instead of pinning
    try std.testing.expect(bounces > 0);
    try std.testing.expect(@abs(kart.x - start_x) > 3.0);
    try std.testing.expect(kart.speed > 1.5);
}
