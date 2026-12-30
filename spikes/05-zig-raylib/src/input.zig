const std = @import("std");

/// Per-axis calibration and conditioning configuration for RadioMaster / Jumper T12
/// USB HID joysticks and standard gamepads.
pub const AxisConfig = struct {
    min: f32 = -1.0,
    centre: f32 = 0.0,
    max: f32 = 1.0,
    invert: bool = false,
    deadzone: f32 = 0.06,
    expo: f32 = 0.30,
    dual_rate: f32 = 1.0,
};

/// 5-stage deterministic RC transmitter signal conditioning pipeline:
/// raw -> calibrate(min, centre, max) -> invert -> deadzone_rescale -> expo_curve -> dual_rate_cap
pub fn conditionAxis(raw: f32, cfg: AxisConfig) f32 {
    // Stage 1: Asymmetric min/centre/max calibration normalisation
    var norm: f32 = 0.0;
    if (raw >= cfg.centre) {
        const span = cfg.max - cfg.centre;
        norm = if (span > 1e-5) (raw - cfg.centre) / span else 0.0;
    } else {
        const span = cfg.centre - cfg.min;
        norm = if (span > 1e-5) (raw - cfg.centre) / span else 0.0;
    }
    norm = std.math.clamp(norm, -1.0, 1.0);

    // Stage 2: Channel inversion (fixes EdgeTX / OS HID Y-axis flips)
    if (cfg.invert) {
        norm = -norm;
    }

    // Stage 3: Smooth deadzone rescale (zero inside |x| <= dz, smooth linear ramp outside)
    const dz = std.math.clamp(cfg.deadzone, 0.0, 0.5);
    const abs_val = @abs(norm);
    var rescaled: f32 = 0.0;
    if (abs_val > dz) {
        const sign: f32 = if (norm >= 0.0) 1.0 else -1.0;
        rescaled = sign * (abs_val - dz) / (1.0 - dz);
    }

    // Stage 4: Cubic RC expo curve: y = (1 - expo) * x + expo * x^3
    const expo = std.math.clamp(cfg.expo, 0.0, 0.8);
    const curved = (1.0 - expo) * rescaled + expo * rescaled * rescaled * rescaled;

    // Stage 5: Dual-rate / governor cap
    const rate = std.math.clamp(cfg.dual_rate, 0.0, 1.0);
    return std.math.clamp(curved * rate, -1.0, 1.0);
}

pub const T12Profile = struct {
    /// Mode 2 left stick vertical (Y axis inverted so stick-up = +1.0 forward)
    throttle: AxisConfig = .{
        .min = -1.0,
        .centre = 0.0,
        .max = 1.0,
        .invert = true,
        .deadzone = 0.06,
        .expo = 0.30,
        .dual_rate = 1.0,
    },
    /// Mode 2 right stick horizontal (-1.0 = Blue / car-left, +1.0 = Orange / car-right)
    steer: AxisConfig = .{
        .min = -1.0,
        .centre = 0.0,
        .max = 1.0,
        .invert = false,
        .deadzone = 0.06,
        .expo = 0.30,
        .dual_rate = 1.0,
    },
};

pub const DriveInput = struct {
    /// Conditioned throttle [-1.0 brake/rev, +1.0 forward]
    throttle: f32 = 0.0,
    /// Conditioned steering [-1.0 car-left / Blue, +1.0 car-right / Orange]
    steer: f32 = 0.0,
    /// Raw stick deflection for live dual-stick gimbal HUD display
    gimbal_throttle: f32 = 0.0,
    gimbal_steer: f32 = 0.0,
    /// True when driven by a connected USB HID gamepad / T12 transmitter
    using_gamepad: bool = false,
};

/// Condition raw HID throttle and steering axes through the full 5-stage T12 pipeline.
pub fn conditionT12(raw_throttle: f32, raw_steer: f32, profile: T12Profile, throttle_cap: f32) DriveInput {
    var thr_cfg = profile.throttle;
    thr_cfg.dual_rate = throttle_cap;
    const thr_unscaled = conditionAxis(raw_throttle, profile.throttle);
    const thr_capped = conditionAxis(raw_throttle, thr_cfg);
    const str_val = conditionAxis(raw_steer, profile.steer);
    return .{
        .throttle = thr_capped,
        .steer = str_val,
        .gimbal_throttle = thr_unscaled,
        .gimbal_steer = str_val,
        .using_gamepad = true,
    };
}

/// Map a 3-position T12 auxiliary switch axis (-1 / 0 / +1) to governor index (0, 1, 2).
pub fn auxSwitchToGovernor(raw_aux: f32) ?usize {
    if (raw_aux < -0.45) return 0; // 25% Training Turtle
    if (raw_aux > 0.45) return 2; // 70% Club Racer
    return 1; // 45% Backyard Cruiser
}

// -----------------------------------------------------------------------------
// Automated Unit Tests (T12 Calibration, Invert, Deadzone, Expo, Governor)
// -----------------------------------------------------------------------------

test "T12 deadzone eliminates noise inside 6% and rescales smoothly outside" {
    const cfg = AxisConfig{ .deadzone = 0.06, .expo = 0.0, .dual_rate = 1.0 };

    // Inside deadzone must be exact zero
    try std.testing.expectEqual(@as(f32, 0.0), conditionAxis(0.0, cfg));
    try std.testing.expectEqual(@as(f32, 0.0), conditionAxis(0.059, cfg));
    try std.testing.expectEqual(@as(f32, 0.0), conditionAxis(-0.06, cfg));

    // Just outside deadzone starts near zero (no discontinuity jump)
    const edge = conditionAxis(0.061, cfg);
    try std.testing.expect(edge > 0.0 and edge < 0.002);

    // Full deflection reaches exact +/-1.0
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), conditionAxis(1.0, cfg), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -1.0), conditionAxis(-1.0, cfg), 1e-5);
}

test "T12 30% cubic expo softens mid-stick while preserving full lock" {
    const cfg = AxisConfig{ .deadzone = 0.0, .expo = 0.30, .dual_rate = 1.0 };

    // At x = 0.5: y = 0.7 * 0.5 + 0.3 * 0.125 = 0.35 + 0.0375 = 0.3875
    try std.testing.expectApproxEqAbs(@as(f32, 0.3875), conditionAxis(0.5, cfg), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -0.3875), conditionAxis(-0.5, cfg), 1e-5);

    // Full deflection still reaches 1.0
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), conditionAxis(1.0, cfg), 1e-5);
}

test "T12 asymmetric calibration, inversion, and dual-rate cap compose deterministically" {
    const cfg = AxisConfig{
        .min = -0.80,
        .centre = 0.10,
        .max = 0.90,
        .invert = true,
        .deadzone = 0.06,
        .expo = 0.30,
        .dual_rate = 0.45,
    };

    // Resting at drifted centre (0.10) outputs 0.0
    try std.testing.expectEqual(@as(f32, 0.0), conditionAxis(0.10, cfg));

    // Max positive raw (0.90) -> norm +1.0 -> invert -1.0 -> dual_rate -0.45
    try std.testing.expectApproxEqAbs(@as(f32, -0.45), conditionAxis(0.90, cfg), 1e-5);

    // Min raw (-0.80) -> norm -1.0 -> invert +1.0 -> dual_rate +0.45
    try std.testing.expectApproxEqAbs(@as(f32, 0.45), conditionAxis(-0.80, cfg), 1e-5);
}

test "T12 conditionT12 inverts Mode-2 throttle stick and preserves Blue/Orange steering sign" {
    const profile = T12Profile{};
    // Pushing left stick UP on HID gives raw Y = -1.0 -> inverted to +1.0 forward
    // Pushing right stick RIGHT gives raw X = +1.0 -> +1.0 Orange / car-right
    const out = conditionT12(-1.0, 1.0, profile, 0.70);
    try std.testing.expectApproxEqAbs(@as(f32, 0.70), out.throttle, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), out.gimbal_throttle, 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), out.steer, 1e-5);
    try std.testing.expect(out.using_gamepad);
}
