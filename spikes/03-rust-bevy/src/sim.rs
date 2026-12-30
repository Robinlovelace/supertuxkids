use bevy::math::Vec2;
use std::f32::consts::{FRAC_PI_2, PI, TAU};

// Shared Spike Benchmark Specification constants (docs/GAME_DESIGN.md)
pub const FIXED_HZ: f64 = 60.0;
pub const FIXED_DT: f32 = 1.0 / 60.0;
pub const MAX_FRAME_DELTA_SECS: f32 = 0.05;

// Backyard Driveway Oval geometry (centred at (0, 0), south y=-9, north y=+9)
pub const HALF_STRAIGHT: f32 = 9.0; // straight length = 18.0
pub const ARC_RADIUS: f32 = 9.0; // semicircular end radius = 9.0
pub const ROAD_WIDTH: f32 = 6.5;
pub const HALF_ROAD_WIDTH: f32 = ROAD_WIDTH * 0.5; // 3.25

// Kart geometry and Ackermann parameters
pub const KART_LENGTH: f32 = 1.8;
pub const KART_WIDTH: f32 = 1.15;
pub const WHEELBASE: f32 = 1.4;
pub const KART_COLLISION_RADIUS: f32 = 0.68;
pub const DELTA_MAX_RAD: f32 = 34.0 * PI / 180.0; // 0.59341195 rad
pub const SERVO_SLEW_RATE: f32 = 4.8; // rad/s
pub const SPEED_STEER_FACTOR: f32 = 0.018;

// Longitudinal dynamics
pub const BASE_ACCEL: f32 = 10.5; // u/s^2 at 45% Backyard Cruiser
pub const DRAG_BRAKE: f32 = 7.0; // u/s^2
pub const ACTIVE_BRAKE: f32 = 16.0; // u/s^2
pub const REVERSE_ENGAGE_THRESHOLD: f32 = 0.3;

// Soft bouncy border parameters
pub const BORDER_RESTITUTION: f32 = 0.35;
pub const BORDER_TANGENTIAL_RETENTION: f32 = 0.75;
pub const PERP_ALIGN_DOT: f32 = 0.85;

// Orientation classification threshold relative to stationary south-facing camera (+Y)
pub const ORIENTATION_THRESHOLD: f32 = 0.25;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GovernorLevel {
    Turtle25,
    Cruiser45,
    Club70,
    Turbo100,
}

impl Default for GovernorLevel {
    fn default() -> Self {
        Self::Cruiser45
    }
}

impl GovernorLevel {
    pub fn percent(self) -> u8 {
        match self {
            Self::Turtle25 => 25,
            Self::Cruiser45 => 45,
            Self::Club70 => 70,
            Self::Turbo100 => 100,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Turtle25 => "25% TURTLE",
            Self::Cruiser45 => "45% CRUISER",
            Self::Club70 => "70% CLUB",
            Self::Turbo100 => "100% TURBO",
        }
    }

    pub fn max_forward_speed(self) -> f32 {
        match self {
            Self::Turtle25 => 4.5,
            Self::Cruiser45 => 7.5,
            Self::Club70 => 11.5,
            Self::Turbo100 => 15.5,
        }
    }

    pub fn max_reverse_speed(self) -> f32 {
        0.5 * self.max_forward_speed()
    }

    pub fn forward_accel(self) -> f32 {
        BASE_ACCEL * (self.max_forward_speed() / 7.5)
    }

    pub fn dual_rate_scale(self) -> f32 {
        self.percent() as f32 / 100.0
    }

    pub fn next(self) -> Self {
        match self {
            Self::Turtle25 => Self::Cruiser45,
            Self::Cruiser45 => Self::Club70,
            Self::Club70 => Self::Turbo100,
            Self::Turbo100 => Self::Turtle25,
        }
    }

    pub fn from_aux_axis(v: f32) -> Self {
        if v < -0.45 {
            Self::Turtle25
        } else if v < 0.15 {
            Self::Cruiser45
        } else if v < 0.65 {
            Self::Club70
        } else {
            Self::Turbo100
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum CameraMode {
    #[default]
    FixedOverhead,
    ElevatedDriverStand,
    ChaseCam,
}

impl CameraMode {
    pub fn next(self) -> Self {
        match self {
            Self::FixedOverhead => Self::ElevatedDriverStand,
            Self::ElevatedDriverStand => Self::ChaseCam,
            Self::ChaseCam => Self::FixedOverhead,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::FixedOverhead => "FIXED OVERHEAD",
            Self::ElevatedDriverStand => "DRIVER'S STAND",
            Self::ChaseCam => "CHASE CAM",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OrientationState {
    Away,
    Sideways,
    TowardFlip,
}

impl OrientationState {
    pub fn label(self) -> &'static str {
        match self {
            Self::Away => "AWAY",
            Self::Sideways => "SIDEWAYS",
            Self::TowardFlip => "TOWARD - FLIP!",
        }
    }
}

pub fn classify_orientation(car_forward_2d: Vec2, cam_forward_2d: Vec2) -> OrientationState {
    let dot = car_forward_2d
        .normalize_or_zero()
        .dot(cam_forward_2d.normalize_or_zero());
    if dot < -ORIENTATION_THRESHOLD {
        OrientationState::TowardFlip
    } else if dot > ORIENTATION_THRESHOLD {
        OrientationState::Away
    } else {
        OrientationState::Sideways
    }
}

/// Sample on the C1-smooth stadium oval track.
#[derive(Debug, Clone, Copy)]
pub struct TrackSample {
    pub radial_dir: Vec2,
    pub radius: f32,
    pub tangent_ccw: Vec2,
}

pub fn sample_oval_track(pos: Vec2) -> TrackSample {
    let spine_pt = Vec2::new(pos.x.clamp(-HALF_STRAIGHT, HALF_STRAIGHT), 0.0);
    let d = pos - spine_pt;
    let radius = d.length();
    let radial_dir = if radius > 1e-4 {
        d / radius
    } else {
        Vec2::new(0.0, -1.0)
    };
    let tangent_ccw = Vec2::new(-radial_dir.y, radial_dir.x);
    TrackSample {
        radial_dir,
        radius,
        tangent_ccw,
    }
}

/// Sample a point on the CCW stadium oval at normalized progress `u` in `[0, 1)`
/// and radial offset `radial_offset` (0 = centreline, + = outward, - = inward).
pub fn oval_point_and_tangent(u: f32, radial_offset: f32) -> (Vec2, Vec2) {
    let straight_len = 2.0 * HALF_STRAIGHT; // 18.0
    let semi_len = PI * ARC_RADIUS; // 28.274334
    let total_len = 2.0 * straight_len + 2.0 * semi_len;
    let mut s = u.rem_euclid(1.0) * total_len;
    let r = ARC_RADIUS + radial_offset;

    // 0: South straight (-H -> +H), y = -r
    if s < straight_len {
        let x = -HALF_STRAIGHT + s;
        return (Vec2::new(x, -r), Vec2::new(1.0, 0.0));
    }
    s -= straight_len;

    // 1: East semicircle (-PI/2 -> +PI/2) around (+H, 0)
    if s < semi_len {
        let a = -FRAC_PI_2 + (s / semi_len) * PI;
        let radial = Vec2::new(a.cos(), a.sin());
        let pos = Vec2::new(HALF_STRAIGHT, 0.0) + radial * r;
        let tang = Vec2::new(-a.sin(), a.cos());
        return (pos, tang);
    }
    s -= semi_len;

    // 2: North straight (+H -> -H), y = +r
    if s < straight_len {
        let x = HALF_STRAIGHT - s;
        return (Vec2::new(x, r), Vec2::new(-1.0, 0.0));
    }
    s -= straight_len;

    // 3: West semicircle (+PI/2 -> +3*PI/2) around (-H, 0)
    let a = FRAC_PI_2 + (s / semi_len) * PI;
    let radial = Vec2::new(a.cos(), a.sin());
    let pos = Vec2::new(-HALF_STRAIGHT, 0.0) + radial * r;
    let tang = Vec2::new(-a.sin(), a.cos());
    (pos, tang)
}

pub fn oval_progress_u(pos: Vec2) -> f32 {
    let straight_len = 2.0 * HALF_STRAIGHT;
    let semi_len = PI * ARC_RADIUS;
    let total_len = 2.0 * straight_len + 2.0 * semi_len;

    let s = if pos.x >= HALF_STRAIGHT {
        let a = (pos.y).atan2(pos.x - HALF_STRAIGHT); // [-PI/2, PI/2]
        straight_len + ((a + FRAC_PI_2) / PI).clamp(0.0, 1.0) * semi_len
    } else if pos.x <= -HALF_STRAIGHT {
        let a = (pos.y).atan2(pos.x + HALF_STRAIGHT);
        let a_ccw = if a < 0.0 { a + TAU } else { a }; // [PI/2, 3*PI/2]
        2.0 * straight_len + semi_len + ((a_ccw - FRAC_PI_2) / PI).clamp(0.0, 1.0) * semi_len
    } else if pos.y <= 0.0 {
        (pos.x + HALF_STRAIGHT).clamp(0.0, straight_len)
    } else {
        straight_len + semi_len + (HALF_STRAIGHT - pos.x).clamp(0.0, straight_len)
    };
    (s / total_len).rem_euclid(1.0)
}

#[derive(Debug, Clone, Copy)]
pub struct CheckpointGate {
    pub center: Vec2,
    pub a: Vec2,
    pub b: Vec2,
    pub forward: Vec2,
    pub is_lap_line: bool,
}

pub const CHECKPOINT_GATES: [CheckpointGate; 4] = [
    // CP 0: East apex (heading North +Y)
    CheckpointGate {
        center: Vec2::new(HALF_STRAIGHT + ARC_RADIUS, 0.0),
        a: Vec2::new(HALF_STRAIGHT + ARC_RADIUS - HALF_ROAD_WIDTH, 0.0),
        b: Vec2::new(HALF_STRAIGHT + ARC_RADIUS + HALF_ROAD_WIDTH, 0.0),
        forward: Vec2::new(0.0, 1.0),
        is_lap_line: false,
    },
    // CP 1: North straight midpoint (heading West -X)
    CheckpointGate {
        center: Vec2::new(0.0, ARC_RADIUS),
        a: Vec2::new(0.0, ARC_RADIUS - HALF_ROAD_WIDTH),
        b: Vec2::new(0.0, ARC_RADIUS + HALF_ROAD_WIDTH),
        forward: Vec2::new(-1.0, 0.0),
        is_lap_line: false,
    },
    // CP 2: West apex (heading South -Y)
    CheckpointGate {
        center: Vec2::new(-(HALF_STRAIGHT + ARC_RADIUS), 0.0),
        a: Vec2::new(-(HALF_STRAIGHT + ARC_RADIUS) - HALF_ROAD_WIDTH, 0.0),
        b: Vec2::new(-(HALF_STRAIGHT + ARC_RADIUS) + HALF_ROAD_WIDTH, 0.0),
        forward: Vec2::new(0.0, -1.0),
        is_lap_line: false,
    },
    // CP 3: South Start/Finish line (heading East +X)
    CheckpointGate {
        center: Vec2::new(0.0, -ARC_RADIUS),
        a: Vec2::new(0.0, -ARC_RADIUS - HALF_ROAD_WIDTH),
        b: Vec2::new(0.0, -ARC_RADIUS + HALF_ROAD_WIDTH),
        forward: Vec2::new(1.0, 0.0),
        is_lap_line: true,
    },
];

fn cross2d(a: Vec2, b: Vec2) -> f32 {
    a.x * b.y - a.y * b.x
}

/// Returns true iff segment `prev -> curr` crosses gate `a -> b` in the gate's forward direction.
pub fn crossed_gate_forward(prev: Vec2, curr: Vec2, gate: &CheckpointGate) -> bool {
    let move_vec = curr - prev;
    if move_vec.dot(gate.forward) <= 1e-5 {
        return false;
    }

    // Check signed plane crossing along gate.forward and lateral projection inside segment.
    let d_prev = (prev - gate.center).dot(gate.forward);
    let d_curr = (curr - gate.center).dot(gate.forward);
    if !(d_prev <= 0.0 && d_curr > 0.0) {
        return false;
    }

    let t = (-d_prev) / (d_curr - d_prev);
    let hit = prev + move_vec * t;

    let gate_vec = gate.b - gate.a;
    let gate_len_sq = gate_vec.length_squared();
    let proj = (hit - gate.a).dot(gate_vec) / gate_len_sq;
    let perp = cross2d(hit - gate.a, gate_vec).abs() / gate_len_sq.sqrt();
    (-0.08..=1.08).contains(&proj) && perp <= 0.25
}

#[derive(Debug, Clone)]
pub struct RaceProgress {
    pub lap: u32,
    pub completed_laps: u32,
    pub next_cp: usize,
    pub cp_cleared: [bool; 4],
    pub lap_time: f32,
    pub last_lap_time: Option<f32>,
    pub best_lap_time: Option<f32>,
}

impl Default for RaceProgress {
    fn default() -> Self {
        Self {
            lap: 1,
            completed_laps: 0,
            next_cp: 0,
            cp_cleared: [false; 4],
            lap_time: 0.0,
            last_lap_time: None,
            best_lap_time: None,
        }
    }
}

impl RaceProgress {
    pub fn reset(&mut self) {
        *self = Self::default();
    }

    /// Advance lap timer and check ordered checkpoint progression.
    /// Returns `true` when a full valid lap is completed.
    pub fn update(&mut self, prev_pos: Vec2, curr_pos: Vec2, dt: f32) -> bool {
        self.lap_time += dt;
        let gate = &CHECKPOINT_GATES[self.next_cp];
        if crossed_gate_forward(prev_pos, curr_pos, gate) {
            self.cp_cleared[self.next_cp] = true;
            if gate.is_lap_line {
                let finished_time = self.lap_time;
                self.completed_laps += 1;
                self.lap += 1;
                self.last_lap_time = Some(finished_time);
                self.best_lap_time = Some(match self.best_lap_time {
                    Some(best) => best.min(finished_time),
                    None => finished_time,
                });
                self.lap_time = 0.0;
                self.next_cp = 0;
                self.cp_cleared = [false; 4];
                return true;
            } else {
                self.next_cp += 1;
            }
        }
        false
    }

    pub fn cleared_count(&self) -> usize {
        self.next_cp
    }
}

pub fn wrap_angle(mut a: f32) -> f32 {
    while a > PI {
        a -= TAU;
    }
    while a <= -PI {
        a += TAU;
    }
    a
}

#[derive(Debug, Clone)]
pub struct KartPhysics {
    pub pos: Vec2,
    pub yaw: f32,         // radians CCW from +X (East=0, North=+PI/2, West=PI, South=-PI/2)
    pub speed: f32,       // signed longitudinal speed along car_forward (u/s)
    pub steer_angle: f32, // front wheel angle delta in rad (+ = right / orange, - = left / blue)
    pub bounce_vel: Vec2, // transient wall bounce velocity for smooth elastic feel
    pub roll_rad: f32,    // visual chassis roll (rad)
    pub pitch_rad: f32,   // visual chassis pitch (rad)
    pub braking: bool,
    pub wall_hits: u32,
    pub last_throttle: f32,
    pub last_steer: f32,
}

impl KartPhysics {
    pub fn new(pos: Vec2, yaw: f32) -> Self {
        Self {
            pos,
            yaw,
            speed: 0.0,
            steer_angle: 0.0,
            bounce_vel: Vec2::ZERO,
            roll_rad: 0.0,
            pitch_rad: 0.0,
            braking: false,
            wall_hits: 0,
            last_throttle: 0.0,
            last_steer: 0.0,
        }
    }

    pub fn player_start() -> Self {
        // Just behind start/finish line on south straight, heading East (+X)
        Self::new(Vec2::new(-2.4, -ARC_RADIUS - 0.9), 0.0)
    }

    pub fn ai_start() -> Self {
        // Pace kart ahead on the outer lane of the south straight
        Self::new(Vec2::new(4.2, -ARC_RADIUS + 1.15), 0.0)
    }

    pub fn forward_2d(&self) -> Vec2 {
        Vec2::new(self.yaw.cos(), self.yaw.sin())
    }

    /// Deterministic fixed-timestep Ackermann bicycle + soft foam border step.
    /// `throttle` in `[-1.0, +1.0]` (+ = forward, - = brake/reverse).
    /// `steer` in `[-1.0, +1.0]` (+ = car right / Orange, - = car left / Blue).
    pub fn step(&mut self, throttle: f32, steer: f32, governor: GovernorLevel, dt: f32) -> bool {
        let throttle = throttle.clamp(-1.0, 1.0);
        let steer = steer.clamp(-1.0, 1.0);
        self.last_throttle = throttle;
        self.last_steer = steer;

        let max_fwd = governor.max_forward_speed();
        let max_rev = governor.max_reverse_speed();
        let fwd_accel = governor.forward_accel();
        let prev_speed = self.speed;

        // 1. Speed-sensitive Ackermann steering limit + RC servo slew rate
        let delta_eff = DELTA_MAX_RAD / (1.0 + SPEED_STEER_FACTOR * self.speed * self.speed);
        let target_delta = steer * delta_eff;
        let max_delta_step = SERVO_SLEW_RATE * dt;
        self.steer_angle += (target_delta - self.steer_angle).clamp(-max_delta_step, max_delta_step);

        // 2. Longitudinal ESC throttle, drag braking, active braking, smooth reverse transition
        self.braking = false;
        if throttle > 0.02 {
            if self.speed < -REVERSE_ENGAGE_THRESHOLD {
                self.speed = (self.speed + ACTIVE_BRAKE * dt).min(0.0);
                self.braking = true;
            } else {
                let target_v = throttle * max_fwd;
                if self.speed < target_v {
                    self.speed = (self.speed + fwd_accel * throttle * dt).min(target_v);
                } else {
                    self.speed = (self.speed - DRAG_BRAKE * dt).max(target_v);
                }
            }
        } else if throttle < -0.02 {
            if self.speed > REVERSE_ENGAGE_THRESHOLD {
                self.speed = (self.speed - ACTIVE_BRAKE * dt).max(0.0);
                self.braking = true;
            } else {
                let target_v = throttle * max_rev;
                if self.speed > target_v {
                    self.speed = (self.speed + fwd_accel * 0.75 * throttle * dt).max(target_v);
                } else {
                    self.speed = (self.speed + DRAG_BRAKE * dt).min(target_v);
                }
            }
        } else {
            // ESC drag brake to calm stop
            if self.speed.abs() <= DRAG_BRAKE * dt {
                self.speed = 0.0;
            } else {
                self.speed -= self.speed.signum() * DRAG_BRAKE * dt;
            }
        }
        self.speed = self.speed.clamp(-max_rev, max_fwd);

        // 3. Car-relative Ackermann yaw integration: omega = -(v / L) * tan(delta)
        // Positive delta = steer car-right -> clockwise yaw decrease.
        let omega = -(self.speed / WHEELBASE) * self.steer_angle.tan();
        self.yaw = wrap_angle(self.yaw + omega * dt);

        // 4. Planar position update
        let fwd = self.forward_2d();
        let vel = fwd * self.speed + self.bounce_vel;
        self.pos += vel * dt;
        self.bounce_vel *= (-9.5 * dt).exp();
        if self.bounce_vel.length_squared() < 1e-4 {
            self.bounce_vel = Vec2::ZERO;
        }

        // 5. Soft foam border collision response (zero wall snagging)
        let hit_border = self.resolve_soft_borders(dt);

        // 6. Expressive visual chassis lean & pitch (never perturbs 2D physics)
        let target_roll = (-omega * 0.11).clamp(-7.0_f32.to_radians(), 7.0_f32.to_radians());
        let accel = (self.speed - prev_speed) / dt.max(1e-4);
        let target_pitch = (accel * 0.0038).clamp(-3.5_f32.to_radians(), 3.5_f32.to_radians());
        let blend = (12.0 * dt).min(1.0);
        self.roll_rad += (target_roll - self.roll_rad) * blend;
        self.pitch_rad += (target_pitch - self.pitch_rad) * blend;

        hit_border
    }

    fn resolve_soft_borders(&mut self, _dt: f32) -> bool {
        let sample = sample_oval_track(self.pos);
        let max_r = ARC_RADIUS + HALF_ROAD_WIDTH - KART_COLLISION_RADIUS;
        let min_r = ARC_RADIUS - HALF_ROAD_WIDTH + KART_COLLISION_RADIUS;

        let (penetration, inward_normal) = if sample.radius > max_r {
            (sample.radius - max_r, -sample.radial_dir)
        } else if sample.radius < min_r {
            (min_r - sample.radius, sample.radial_dir)
        } else {
            return false;
        };

        // 1. Clean push-out along inward normal
        self.pos += inward_normal * penetration;
        self.wall_hits += 1;

        let fwd = self.forward_2d();
        let vel = fwd * self.speed + self.bounce_vel;
        let v_n = vel.dot(inward_normal);
        let v_t = vel - inward_normal * v_n;

        let vel_new = if v_n < -0.35 {
            inward_normal * (-BORDER_RESTITUTION * v_n) + v_t * BORDER_TANGENTIAL_RETENTION
        } else if v_n < 0.0 {
            inward_normal * (-BORDER_RESTITUTION * v_n) + v_t * 0.985
        } else {
            vel
        };

        // 2. Align yaw toward slightly-inward wall tangent so kids holding throttle peel cleanly off foam rails
        let fwd_dot_n = fwd.dot(inward_normal);
        let wall_tangent = if fwd.dot(sample.tangent_ccw) >= -0.15 || fwd_dot_n.abs() > PERP_ALIGN_DOT
        {
            sample.tangent_ccw
        } else {
            -sample.tangent_ccw
        };
        let escape_dir = (wall_tangent + inward_normal * 0.08).normalize();
        let target_yaw = escape_dir.y.atan2(escape_dir.x);
        let diff = wrap_angle(target_yaw - self.yaw);

        if fwd_dot_n.abs() > PERP_ALIGN_DOT {
            // Nearly perpendicular impact: decisive gentle curve toward track tangent
            let nudge = diff.signum() * diff.abs().clamp(0.24, 0.42);
            self.yaw = wrap_angle(self.yaw + nudge);
        } else if fwd_dot_n < 0.04 {
            // Nose still angling into or flush with the bumper: gently peel back onto track
            let nudge = diff.signum() * (diff.abs() * 0.35).clamp(0.05, 0.28);
            self.yaw = wrap_angle(self.yaw + nudge);
        }

        // 3. Project reflected velocity onto post-deflection heading, preserving tangential glide
        let new_fwd = self.forward_2d();
        let projected_speed = vel_new.dot(new_fwd);
        self.speed = if self.last_throttle > 0.1 && projected_speed < 0.6 {
            projected_speed.max(0.6)
        } else {
            projected_speed
        };
        self.bounce_vel = vel_new - new_fwd * self.speed;
        if fwd_dot_n.abs() > PERP_ALIGN_DOT {
            self.bounce_vel += inward_normal * 0.55;
        }

        true
    }
}

/// Pure-pursuit Ackermann controller for the looping AI pace kart and smoke-test autopilot.
pub fn pure_pursuit_control(
    kart: &KartPhysics,
    target_speed: f32,
    lane_offset: f32,
    lookahead_u: f32,
) -> (f32, f32) {
    let u = oval_progress_u(kart.pos);
    let (target_pt, _) = oval_point_and_tangent(u + lookahead_u, lane_offset);
    let to_target = target_pt - kart.pos;
    let desired_yaw = to_target.y.atan2(to_target.x);
    let heading_err = wrap_angle(desired_yaw - kart.yaw);

    // Positive steer = right (CW = negative yaw change), so negate heading_err
    let steer = (-heading_err * 1.85).clamp(-1.0, 1.0);
    let corner_slow = 1.0 - 0.18 * steer.abs();
    let desired_v = target_speed * corner_slow;
    let throttle = ((desired_v - kart.speed) * 0.45 + 0.55).clamp(0.0, 1.0);
    (throttle, steer)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ackermann_steering_equation_and_reverse_inversion() {
        let mut kart = KartPhysics::new(Vec2::new(0.0, -9.0), FRAC_PI_2); // Facing North (AWAY)
        kart.speed = 6.0;
        // Steer RIGHT (+1.0) while moving forward: yaw must decrease (turning East / screen-right)
        let prev_yaw = kart.yaw;
        kart.step(0.8, 1.0, GovernorLevel::Cruiser45, FIXED_DT);
        assert!(kart.steer_angle > 0.0, "right steer must give positive delta");
        let expected_omega = -(kart.speed / WHEELBASE) * kart.steer_angle.tan();
        assert!(expected_omega < 0.0);
        assert!(
            kart.yaw < prev_yaw,
            "forward + steer right must turn clockwise (screen-right when heading away)"
        );

        // Now reverse (v < 0) with the SAME right steer (+delta): yaw rate flips sign!
        let mut rev_kart = KartPhysics::new(Vec2::new(0.0, -9.0), FRAC_PI_2);
        rev_kart.speed = -2.5;
        rev_kart.steer_angle = 0.25;
        let rev_prev_yaw = rev_kart.yaw;
        rev_kart.step(-0.8, 1.0, GovernorLevel::Cruiser45, FIXED_DT);
        assert!(
            rev_kart.yaw > rev_prev_yaw,
            "reversing with right wheel lock must invert yaw direction"
        );
    }

    #[test]
    fn orientation_flip_math_and_screen_direction() {
        let cam_fwd = Vec2::new(0.0, 1.0); // Stationary south-edge camera looking North (+Y)

        // Heading AWAY (+Y)
        let away_fwd = Vec2::new(0.0, 1.0);
        assert_eq!(classify_orientation(away_fwd, cam_fwd), OrientationState::Away);

        // Heading SIDEWAYS (+X and -X)
        assert_eq!(
            classify_orientation(Vec2::new(1.0, 0.0), cam_fwd),
            OrientationState::Sideways
        );
        assert_eq!(
            classify_orientation(Vec2::new(-1.0, 0.24), cam_fwd),
            OrientationState::Sideways
        );

        // Heading TOWARD (-Y)
        let toward_fwd = Vec2::new(0.0, -1.0);
        assert_eq!(
            classify_orientation(toward_fwd, cam_fwd),
            OrientationState::TowardFlip
        );

        // Verify steering RIGHT moves screen-right (+X) when AWAY, and screen-left (-X) when TOWARD
        let mut away_kart = KartPhysics::new(Vec2::new(0.0, -9.0), FRAC_PI_2);
        away_kart.speed = 5.0;
        for _ in 0..20 {
            away_kart.step(0.7, 1.0, GovernorLevel::Cruiser45, FIXED_DT);
        }
        assert!(
            away_kart.pos.x > 0.2,
            "AWAY + steer right must move toward +X (screen right), got x={}",
            away_kart.pos.x
        );

        let mut toward_kart = KartPhysics::new(Vec2::new(0.0, 9.0), -FRAC_PI_2);
        toward_kart.speed = 5.0;
        for _ in 0..20 {
            toward_kart.step(0.7, 1.0, GovernorLevel::Cruiser45, FIXED_DT);
        }
        assert!(
            toward_kart.pos.x < -0.2,
            "TOWARD + steer right must move toward -X (screen left / flip!), got x={}",
            toward_kart.pos.x
        );
    }

    #[test]
    fn checkpoint_anti_cheat_order_and_backing_rejection() {
        let mut prog = RaceProgress::default();
        assert_eq!(prog.lap, 1);
        assert_eq!(prog.cleared_count(), 0);

        // Crossing Start/Finish immediately (forward or backward) must NOT count a lap
        assert!(!prog.update(Vec2::new(-1.0, -9.0), Vec2::new(1.0, -9.0), FIXED_DT));
        assert!(!prog.update(Vec2::new(1.0, -9.0), Vec2::new(-1.0, -9.0), FIXED_DT));
        assert_eq!(prog.lap, 1);
        assert_eq!(prog.cleared_count(), 0);

        // Skipping East and crossing North must NOT advance CP
        assert!(!prog.update(Vec2::new(1.0, 9.0), Vec2::new(-1.0, 9.0), FIXED_DT));
        assert_eq!(prog.cleared_count(), 0);

        // Crossing East backward (-Y) must NOT advance CP
        assert!(!prog.update(Vec2::new(18.0, 1.0), Vec2::new(18.0, -1.0), FIXED_DT));
        assert_eq!(prog.cleared_count(), 0);

        // Valid ordered lap: East -> North -> West -> South (Start/Finish)
        assert!(!prog.update(Vec2::new(18.0, -1.0), Vec2::new(18.0, 1.0), FIXED_DT));
        assert_eq!(prog.cleared_count(), 1);
        assert!(!prog.update(Vec2::new(1.0, 9.0), Vec2::new(-1.0, 9.0), FIXED_DT));
        assert_eq!(prog.cleared_count(), 2);
        assert!(!prog.update(Vec2::new(-18.0, 1.0), Vec2::new(-18.0, -1.0), FIXED_DT));
        assert_eq!(prog.cleared_count(), 3);

        // Backing over Start/Finish even at CP 3/4 must NOT count a lap
        assert!(!prog.update(Vec2::new(1.0, -9.0), Vec2::new(-1.0, -9.0), FIXED_DT));
        assert_eq!(prog.lap, 1);
        assert_eq!(prog.cleared_count(), 3);

        // Crossing Start/Finish forward completes Lap 1
        assert!(prog.update(Vec2::new(-1.0, -9.0), Vec2::new(1.0, -9.0), FIXED_DT));
        assert_eq!(prog.lap, 2);
        assert_eq!(prog.completed_laps, 1);
        assert_eq!(prog.cleared_count(), 0);
        assert!(prog.last_lap_time.is_some());
        assert!(prog.best_lap_time.is_some());
    }

    #[test]
    fn soft_borders_never_stick_on_perpendicular_impact() {
        // Drive nose-first directly into the south outer wall (-Y) at full throttle for 3 seconds
        let mut kart = KartPhysics::new(Vec2::new(0.0, -9.5), -FRAC_PI_2);
        let start_pos = kart.pos;
        let max_r = ARC_RADIUS + HALF_ROAD_WIDTH - KART_COLLISION_RADIUS;
        let min_r = ARC_RADIUS - HALF_ROAD_WIDTH + KART_COLLISION_RADIUS;

        for _ in 0..180 {
            kart.step(1.0, 0.0, GovernorLevel::Cruiser45, FIXED_DT);
            let s = sample_oval_track(kart.pos);
            assert!(
                s.radius <= max_r + 0.05 && s.radius >= min_r - 0.05,
                "kart escaped track corridor: r={} not in [{}, {}]",
                s.radius,
                min_r,
                max_r
            );
        }

        assert!(kart.wall_hits > 0, "kart should have contacted soft border");
        let moved = (kart.pos - start_pos).length();
        assert!(
            moved > 4.0 && kart.speed > 2.0,
            "kart must smoothly deflect and glide without sticking: moved={moved:.2}, speed={:.2}",
            kart.speed
        );
    }

    #[test]
    fn governor_caps_speed_correctly() {
        for level in [
            GovernorLevel::Turtle25,
            GovernorLevel::Cruiser45,
            GovernorLevel::Club70,
            GovernorLevel::Turbo100,
        ] {
            let mut kart = KartPhysics::new(Vec2::new(-8.5, -9.0), 0.0);
            let mut peak_speed = 0.0_f32;
            for _ in 0..75 {
                kart.step(1.0, 0.0, level, FIXED_DT);
                peak_speed = peak_speed.max(kart.speed);
                assert!(
                    kart.speed <= level.max_forward_speed() + 1e-3,
                    "{:?} exceeded speed cap: {} > {}",
                    level,
                    kart.speed,
                    level.max_forward_speed()
                );
            }
            assert!(
                peak_speed >= level.max_forward_speed() * 0.95,
                "{:?} failed to reach speed cap on straight: peak={} vs cap={}",
                level,
                peak_speed,
                level.max_forward_speed()
            );
        }
    }
}
