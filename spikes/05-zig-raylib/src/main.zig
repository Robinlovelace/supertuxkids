const std = @import("std");
const math = std.math;
const rl = @import("raylib");
const sim = @import("sim.zig");
const input = @import("input.zig");
const render = @import("render.zig");

const SCREEN_W: i32 = 1280;
const SCREEN_H: i32 = 720;

const CliOptions = struct {
    smoke_test: bool = false,
    screenshot_path: [:0]const u8 = "screenshot.png",
    bench_seconds: f64 = 10.0,
    camera_override: ?sim.CameraMode = null,
};

fn parseArgs(init: std.process.Init) !CliOptions {
    var opts = CliOptions{};
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--smoke-test")) {
            opts.smoke_test = true;
        } else if (std.mem.eql(u8, arg, "--screenshot") and i + 1 < args.len) {
            i += 1;
            opts.screenshot_path = args[i];
        } else if (std.mem.eql(u8, arg, "--bench-seconds") and i + 1 < args.len) {
            i += 1;
            opts.bench_seconds = std.fmt.parseFloat(f64, args[i]) catch 10.0;
        } else if (std.mem.eql(u8, arg, "--camera") and i + 1 < args.len) {
            i += 1;
            const cam_str = args[i];
            if (std.mem.eql(u8, cam_str, "stand")) {
                opts.camera_override = .driver_stand;
            } else if (std.mem.eql(u8, cam_str, "chase")) {
                opts.camera_override = .chase;
            } else {
                opts.camera_override = .fixed_overhead;
            }
        }
    }
    return opts;
}

/// Poll keyboard and native Raylib USB HID joystick/gamepad through the 5-stage T12 pipeline.
fn pollLiveInput(world: *sim.World, profile: input.T12Profile, last_aux_gov: *?usize) struct { drive: input.DriveInput, gp_name: ?[:0]const u8 } {
    // Keyboard controls
    if (rl.isKeyPressed(.c)) world.camera_mode = world.camera_mode.next();
    if (rl.isKeyPressed(.r)) world.reset();
    if (rl.isKeyPressed(.one)) world.governor = .turtle;
    if (rl.isKeyPressed(.two)) world.governor = .cruiser;
    if (rl.isKeyPressed(.three)) world.governor = .club;
    if (rl.isKeyPressed(.four)) world.governor = .turbo;
    if (rl.isKeyPressed(.g)) world.governor = world.governor.next();

    var kb_thr: f32 = 0.0;
    if (rl.isKeyDown(.w) or rl.isKeyDown(.up)) kb_thr += 1.0;
    if (rl.isKeyDown(.s) or rl.isKeyDown(.down)) kb_thr -= 1.0;

    var kb_str: f32 = 0.0;
    if (rl.isKeyDown(.a) or rl.isKeyDown(.left)) kb_str -= 1.0;
    if (rl.isKeyDown(.d) or rl.isKeyDown(.right)) kb_str += 1.0;

    var drive = input.DriveInput{
        .throttle = kb_thr,
        .steer = kb_str,
        .gimbal_throttle = kb_thr,
        .gimbal_steer = kb_str,
        .using_gamepad = false,
    };

    var gp_name: ?[:0]const u8 = null;
    if (rl.isGamepadAvailable(0)) {
        gp_name = rl.getGamepadName(0);
        const axis_count = rl.getGamepadAxisCount(0);

        // Gamepad buttons: Y/Triangle cycles camera, RB/LB adjust governor, Back resets
        if (rl.isGamepadButtonPressed(0, .right_face_up)) world.camera_mode = world.camera_mode.next();
        if (rl.isGamepadButtonPressed(0, .right_trigger_1)) world.governor = world.governor.next();
        if (rl.isGamepadButtonPressed(0, .middle_left)) world.reset();

        // T12 3-position Aux switch (Ch5 / axis 4) maps directly to speed governor on edge change
        if (axis_count >= 5) {
            const aux_raw = rl.getGamepadAxisMovement(0, .left_trigger);
            const aux_gov = input.auxSwitchToGovernor(aux_raw);
            if (aux_gov != null and aux_gov != last_aux_gov.*) {
                last_aux_gov.* = aux_gov;
                world.governor = @enumFromInt(@as(u8, @intCast(aux_gov.?)));
            }
        }

        // Read Mode 2 left stick Y (throttle) and right stick X (steer, fallback left X)
        const raw_thr = rl.getGamepadAxisMovement(0, .left_y);
        const raw_rx = rl.getGamepadAxisMovement(0, .right_x);
        const raw_lx = rl.getGamepadAxisMovement(0, .left_x);
        const raw_str = if (@abs(raw_rx) > 0.04) raw_rx else raw_lx;

        const t12 = input.conditionT12(raw_thr, raw_str, profile, 1.0);
        if (@abs(kb_thr) < 0.01 and @abs(kb_str) < 0.01) {
            drive = t12;
        }
    }

    return .{ .drive = drive, .gp_name = gp_name };
}

pub fn main(init: std.process.Init) !void {
    const opts = try parseArgs(init);

    rl.setTraceLogLevel(if (opts.smoke_test) .info else .warning);
    rl.setConfigFlags(.{
        .msaa_4x_hint = true,
        .window_resizable = !opts.smoke_test,
    });
    rl.initWindow(SCREEN_W, SCREEN_H, "SuperKidsKarts - Spike 5 (Zig 0.17.1 + raylib-zig 6.2)");
    defer rl.closeWindow();

    // Uncap FPS during smoke-test benchmark to measure true 10-second steady-state throughput
    rl.setTargetFPS(if (opts.smoke_test) 0 else 60);

    var world = sim.World.init();
    if (opts.camera_override) |cam_mode| {
        world.camera_mode = cam_mode;
    }

    const t12_profile = input.T12Profile{};
    var last_aux_gov: ?usize = null;

    var accumulator: f32 = 0.0;
    var active_drive = input.DriveInput{};
    var active_gp_name: ?[:0]const u8 = null;

    // Smoke-test deterministic verification & steady-state profiler state
    var frame_times: std.ArrayList(f64) = .empty;
    defer frame_times.deinit(init.gpa);

    const start_time = rl.getTime();
    var prev_time = start_time;
    const warmup_seconds: f64 = 1.0;
    var bench_start_time: ?f64 = null;
    var screenshot_saved = false;
    var saw_away = false;
    var saw_toward = false;
    var max_cp_seen: u8 = 0;

    // Keep default 45% Backyard Cruiser in smoke-test so the kart carves dead-centre through
    // the West corner with both Blue & Orange ground turn arcs cleanly framed on asphalt.
    if (opts.smoke_test) {
        world.governor = .cruiser;
    }

    while (!rl.windowShouldClose()) {
        const now = rl.getTime();
        const raw_dt_f64 = now - prev_time;
        prev_time = now;

        const dt: f32 = @floatCast(math.clamp(raw_dt_f64, 0.0001, @as(f64, sim.MAX_FRAME_DT)));

        if (opts.smoke_test) {
            // Deterministic scripted drive through the full 5-stage T12 pipeline
            // Keep kart centred in lane (-0.35 inward offset) so both Blue & Orange arcs shine cleanly on asphalt
            if (!screenshot_saved) {
                const cmd = sim.computeOvalAutopilot(world.player, -0.35, 3.8, 0.92);
                active_drive = input.conditionT12(-cmd.throttle, cmd.steer, t12_profile, 1.0);
                world.step(active_drive.throttle, active_drive.steer);
                const ori = sim.classifyOrientation(world.player.yaw);
                if (ori == .away) saw_away = true;
                if (ori == .toward) saw_toward = true;
                if (world.player.next_cp > max_cp_seen) max_cp_seen = world.player.next_cp;
            } else {
                accumulator += dt;
                while (accumulator >= sim.FIXED_DT) : (accumulator -= sim.FIXED_DT) {
                    const cmd = sim.computeOvalAutopilot(world.player, -0.35, 3.8, 0.92);
                    active_drive = input.conditionT12(-cmd.throttle, cmd.steer, t12_profile, 1.0);
                    world.step(active_drive.throttle, active_drive.steer);
                    const ori = sim.classifyOrientation(world.player.yaw);
                    if (ori == .away) saw_away = true;
                    if (ori == .toward) saw_toward = true;
                    if (world.player.next_cp > max_cp_seen) max_cp_seen = world.player.next_cp;
                }
            }
        } else {
            const polled = pollLiveInput(&world, t12_profile, &last_aux_gov);
            active_drive = polled.drive;
            active_gp_name = polled.gp_name;

            accumulator += dt;
            while (accumulator >= sim.FIXED_DT) : (accumulator -= sim.FIXED_DT) {
                world.step(active_drive.throttle, active_drive.steer);
            }
        }

        const display_ms: f32 = @floatCast(if (raw_dt_f64 > 0.00001) raw_dt_f64 * 1000.0 else 16.67);
        const display_fps: f32 = if (display_ms > 0.001) 1000.0 / display_ms else 60.0;

        render.drawFrame(&world, active_drive, .{
            .fps = if (opts.smoke_test) display_fps else @floatFromInt(rl.getFPS()),
            .frame_ms = display_ms,
            .gamepad_name = active_gp_name,
            .smoke_mode = opts.smoke_test,
        });

        if (opts.smoke_test) {
            // Capture crisp 1280x720 visual proof right as the player kart curves through the
            // West corner heading TOWARD the south driver's stand (TOWARD - FLIP! active, CP 2/4 or 3/4)
            if (!screenshot_saved and world.player.next_cp >= 2 and sim.classifyOrientation(world.player.yaw) == .toward and world.player.y < 1.5) {
                rl.takeScreenshot(opts.screenshot_path);
                screenshot_saved = true;
                bench_start_time = rl.getTime() + warmup_seconds;
            }

            // Record steady-state frame times across the full 10-second benchmark window
            if (bench_start_time) |b_start| {
                const t_now = rl.getTime();
                if (t_now >= b_start) {
                    try frame_times.append(init.gpa, raw_dt_f64 * 1000.0);
                    if (t_now - b_start >= opts.bench_seconds) {
                        break;
                    }
                }
            }
        }
    }

    if (opts.smoke_test) {
        if (frame_times.items.len == 0) {
            std.debug.print("SMOKE_FAIL: no benchmark frames collected\n", .{});
            return error.SmokeTestFailed;
        }
        var sum_ms: f64 = 0.0;
        for (frame_times.items) |ms| sum_ms += ms;
        const n_f64: f64 = @floatFromInt(frame_times.items.len);
        const avg_ms = sum_ms / n_f64;
        const avg_fps = if (avg_ms > 0.0) 1000.0 / avg_ms else 0.0;

        std.sort.pdq(f64, frame_times.items, {}, std.sort.asc(f64));
        const p50_idx = (frame_times.items.len * 50) / 100;
        const p95_idx = (frame_times.items.len * 95) / 100;
        const p99_idx = @min(frame_times.items.len - 1, (frame_times.items.len * 99) / 100);
        const p50_ms = frame_times.items[p50_idx];
        const p95_ms = frame_times.items[p95_idx];
        const p99_ms = frame_times.items[p99_idx];
        const max_ms = frame_times.items[frame_times.items.len - 1];

        std.debug.print(
            \\SMOKE_TEST_REPORT
            \\  screenshot_saved={any} path={s}
            \\  sim_ticks={d} completed_laps={d} max_cp_seen={d} saw_away={any} saw_toward={any}
            \\  bench_seconds={d:.2} frames={d}
            \\  avg_fps={d:.2} avg_ms={d:.3} p50_ms={d:.3} p95_ms={d:.3} p99_ms={d:.3} max_ms={d:.3}
            \\
        , .{
            screenshot_saved,
            opts.screenshot_path,
            world.sim_ticks,
            world.player.completed_laps,
            max_cp_seen,
            saw_away,
            saw_toward,
            opts.bench_seconds,
            frame_times.items.len,
            avg_fps,
            avg_ms,
            p50_ms,
            p95_ms,
            p99_ms,
            max_ms,
        });

        if (!screenshot_saved or !saw_away or !saw_toward or world.player.completed_laps < 1) {
            std.debug.print("SMOKE_FAIL: verification assertions did not all pass\n", .{});
            return error.SmokeTestFailed;
        }
    }
}
