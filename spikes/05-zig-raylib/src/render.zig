const std = @import("std");
const math = std.math;
const rl = @import("raylib");
const rlgl = rl.gl;
const sim = @import("sim.zig");
const input = @import("input.zig");

const RAD2DEG: f32 = 180.0 / math.pi;

// Palette tailored for high-contrast kid-friendly outdoor toy-box clarity
const COL_SKY = rl.Color.init(152, 206, 245, 255);
const COL_GRASS_A = rl.Color.init(96, 178, 78, 255);
const COL_GRASS_B = rl.Color.init(86, 166, 70, 255);
const COL_GRASS_INFIELD = rl.Color.init(104, 188, 84, 255);
const COL_ROAD = rl.Color.init(78, 84, 94, 255);
const COL_ROAD_EDGE = rl.Color.init(226, 228, 232, 255);
const COL_ROAD_DASH = rl.Color.init(244, 226, 152, 210);
const COL_FOAM_RED = rl.Color.init(228, 56, 56, 255);
const COL_FOAM_WHITE = rl.Color.init(246, 248, 252, 255);
const COL_WOOD_DECK = rl.Color.init(168, 118, 72, 255);
const COL_WOOD_DARK = rl.Color.init(118, 78, 44, 255);
const COL_WOOD_RAIL = rl.Color.init(212, 166, 114, 255);

const COL_BLUE_LEFT = rl.Color.init(26, 148, 255, 255);
const COL_BLUE_ARC = rl.Color.init(36, 164, 255, 215);
const COL_ORANGE_RIGHT = rl.Color.init(255, 138, 24, 255);
const COL_ORANGE_ARC = rl.Color.init(255, 148, 32, 215);

const COL_HUD_BG = rl.Color.init(15, 22, 34, 212);
const COL_HUD_BORDER = rl.Color.init(78, 98, 126, 210);

pub const HudMetrics = struct {
    fps: f32,
    frame_ms: f32,
    gamepad_name: ?[:0]const u8 = null,
    smoke_mode: bool = false,
};

/// Build the Raylib Camera3D corresponding to the active RC camera mode.
pub fn buildCamera(world: *const sim.World) rl.Camera3D {
    return switch (world.camera_mode) {
        .fixed_overhead => .{
            // Stationary ~68 deg downward pitch, narrow 37 deg FOV along south edge looking north.
            // Frames 100% of the oval AND the south timber driver's stand cleanly between HUD bars.
            .position = .init(0.0, 48.0, 21.8),
            .target = .init(0.0, 0.0, 1.5),
            .up = .init(0.0, 1.0, 0.0),
            .fovy = 37.5,
            .projection = .perspective,
        },
        .driver_stand => .{
            // Stationary rostrum camera atop the south timber driver's stand (~34 deg pitch).
            // Gently pans look-at within tight track bounds without ever orbiting behind the kart.
            .position = .init(0.0, 12.2, 21.5),
            .target = .init(world.stand_target_x, 0.4, -world.stand_target_y),
            .up = .init(0.0, 1.0, 0.0),
            .fovy = 44.0,
            .projection = .perspective,
        },
        .chase => blk: {
            const p = world.player;
            const fwd_x = @cos(world.chase_yaw);
            const fwd_z = -@sin(world.chase_yaw);
            break :blk .{
                .position = .init(p.x - fwd_x * 4.8, 2.5, -p.y - fwd_z * 4.8),
                .target = .init(p.x + fwd_x * 1.6, 0.55, -p.y + fwd_z * 1.6),
                .up = .init(0.0, 1.0, 0.0),
                .fovy = 52.0,
                .projection = .perspective,
            };
        },
    };
}

/// Render full 3D Backyard Driveway Oval scene + 2D RC Trainer HUD overlay.
pub fn drawFrame(world: *const sim.World, drive_in: input.DriveInput, metrics: HudMetrics) void {
    rl.beginDrawing();
    defer rl.endDrawing();

    rl.clearBackground(COL_SKY);

    const cam = buildCamera(world);
    {
        rl.beginMode3D(cam);
        defer rl.endMode3D();

        drawBackyardLawn();
        drawOvalRoad();
        drawStartFinishLine();
        drawCheckpoints(world.player.next_cp, world.sim_ticks);
        drawFoamBumpers();
        drawDriversStand();
        drawInfieldProps();

        // Draw AI pace kart ("Pip", Teal #2) and Player kart (Red #1)
        const ai_orient = sim.classifyOrientation(world.ai_pace.yaw);
        drawKart(world.ai_pace, rl.Color.init(24, 186, 178, 255), rl.Color.init(255, 224, 72, 255), false, ai_orient);

        const player_orient = sim.classifyOrientation(world.player.yaw);
        drawKart(world.player, rl.Color.init(234, 52, 56, 255), rl.Color.init(250, 250, 252, 255), true, player_orient);
    }

    drawTrainerHud(world, drive_in, metrics);
}

// -----------------------------------------------------------------------------
// 3D Track & Environment Geometry
// -----------------------------------------------------------------------------

fn drawBackyardLawn() void {
    // Broad lawn base with crisp mowed backyard stripes
    rl.drawPlane(.init(0.0, -0.04, 0.0), .init(110.0, 80.0), COL_GRASS_B);

    const stripe_count: i32 = 16;
    const stripe_w: f32 = 4.2;
    for (0..@intCast(stripe_count)) |idx| {
        const i: i32 = @intCast(idx);
        const x = (@as(f32, @floatFromInt(i)) - @as(f32, @floatFromInt(stripe_count)) * 0.5 + 0.5) * stripe_w;
        const col = if (@mod(i, 2) == 0) COL_GRASS_A else COL_GRASS_B;
        rl.drawPlane(.init(x, -0.02, 0.0), .init(stripe_w, 54.0), col);
    }

    // Subtle timber perimeter fence far behind north and sides (never blocking camera sightlines)
    const fence_col = rl.Color.init(162, 120, 78, 255);
    const post_col = rl.Color.init(122, 86, 52, 255);
    rl.drawCube(.init(0.0, 0.7, -17.5), 52.0, 1.3, 0.25, fence_col);
    rl.drawCube(.init(-26.0, 0.7, -2.0), 0.25, 1.3, 31.0, fence_col);
    rl.drawCube(.init(26.0, 0.7, -2.0), 0.25, 1.3, 31.0, fence_col);
    var fx: f32 = -24.0;
    while (fx <= 24.0) : (fx += 4.0) {
        rl.drawCube(.init(fx, 0.85, -17.5), 0.35, 1.6, 0.35, post_col);
    }

    // Cheerful low-poly backyard shrubs strictly outside north/east/west perimeter
    const bushes = [_][3]f32{
        .{ -22.8, 0.7, -14.8 }, .{ -17.5, 0.65, -15.6 }, .{ -9.5, 0.75, -15.8 },
        .{ 9.5, 0.75, -15.8 },  .{ 17.5, 0.65, -15.6 },  .{ 22.8, 0.7, -14.8 },
        .{ -24.2, 0.65, 8.5 },  .{ 24.2, 0.65, 8.5 },
    };
    for (bushes) |b| {
        rl.drawSphere(.init(b[0], b[1], b[2]), 1.25, rl.Color.init(56, 134, 52, 255));
        rl.drawSphere(.init(b[0] + 0.45, b[1] + 0.3, b[2] - 0.2), 0.85, rl.Color.init(74, 158, 62, 255));
    }
}

fn drawOvalRibbon(inner_r: f32, outer_r: f32, y_height: f32, col: rl.Color, dashed: bool) void {
    const segs: usize = 96;
    const total = sim.ovalTotalLength();

    rlgl.rlDisableBackfaceCulling();
    defer rlgl.rlEnableBackfaceCulling();

    _ = rlgl.rlCheckRenderBatchLimit(@intCast(segs * 6));
    rlgl.rlBegin(rlgl.rl_triangles);
    rlgl.rlColor4ub(col.r, col.g, col.b, col.a);

    for (0..segs) |i| {
        if (dashed and (i % 2 == 1)) continue;
        const s0 = (@as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(segs))) * total;
        const s1 = (@as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(segs))) * total;

        const p0 = sim.ovalPointAtArc(s0);
        const p1 = sim.ovalPointAtArc(s1);

        const n0x = @sin(p0.yaw);
        const n0y = -@cos(p0.yaw);
        const n1x = @sin(p1.yaw);
        const n1y = -@cos(p1.yaw);

        const a_x = p0.x + n0x * inner_r;
        const a_z = -(p0.y + n0y * inner_r);
        const b_x = p0.x + n0x * outer_r;
        const b_z = -(p0.y + n0y * outer_r);
        const c_x = p1.x + n1x * outer_r;
        const c_z = -(p1.y + n1y * outer_r);
        const d_x = p1.x + n1x * inner_r;
        const d_z = -(p1.y + n1y * inner_r);

        rlgl.rlVertex3f(a_x, y_height, a_z);
        rlgl.rlVertex3f(b_x, y_height, b_z);
        rlgl.rlVertex3f(c_x, y_height, c_z);

        rlgl.rlVertex3f(a_x, y_height, a_z);
        rlgl.rlVertex3f(c_x, y_height, c_z);
        rlgl.rlVertex3f(d_x, y_height, d_z);
    }
    rlgl.rlEnd();
}

fn drawOvalRoad() void {
    // Subtle outer gravel shoulder
    drawOvalRibbon(-sim.ROAD_HALF_WIDTH - 0.55, sim.ROAD_HALF_WIDTH + 0.55, 0.005, rl.Color.init(182, 174, 152, 255), false);
    // Warm slate paved oval road surface
    drawOvalRibbon(-sim.ROAD_HALF_WIDTH, sim.ROAD_HALF_WIDTH, 0.015, COL_ROAD, false);
    // Crisp painted white inner/outer road edge lines
    drawOvalRibbon(-sim.ROAD_HALF_WIDTH + 0.12, -sim.ROAD_HALF_WIDTH + 0.28, 0.022, COL_ROAD_EDGE, false);
    drawOvalRibbon(sim.ROAD_HALF_WIDTH - 0.28, sim.ROAD_HALF_WIDTH - 0.12, 0.022, COL_ROAD_EDGE, false);
    // Dashed centreline guide
    drawOvalRibbon(-0.10, 0.10, 0.023, COL_ROAD_DASH, true);

    // Bright green trimmed infield oval patch
    rl.drawPlane(.init(0.0, 0.002, 0.0), .init(18.0, 10.2), COL_GRASS_INFIELD);
}

fn drawFoamBumpers() void {
    // Batched 3D bevelled red/white soft foam bumper rails along inner & outer borders
    const segs: usize = 80;
    const total = sim.ovalTotalLength();
    const half_w: f32 = 0.24;
    const y0: f32 = 0.02;
    const y1: f32 = 0.42;

    rlgl.rlDisableBackfaceCulling();
    defer rlgl.rlEnableBackfaceCulling();

    const offsets = [2]f32{ -(sim.ROAD_HALF_WIDTH + 0.24), sim.ROAD_HALF_WIDTH + 0.24 };
    for (offsets) |off| {
        for (0..segs) |i| {
            const s0 = (@as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(segs))) * total;
            const s1 = (@as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(segs))) * total;
            const p0 = sim.ovalPointAtArc(s0);
            const p1 = sim.ovalPointAtArc(s1);

            const n0x = @sin(p0.yaw);
            const n0y = -@cos(p0.yaw);
            const n1x = @sin(p1.yaw);
            const n1y = -@cos(p1.yaw);

            const in0_x = p0.x + n0x * (off - half_w);
            const in0_z = -(p0.y + n0y * (off - half_w));
            const out0_x = p0.x + n0x * (off + half_w);
            const out0_z = -(p0.y + n0y * (off + half_w));
            const in1_x = p1.x + n1x * (off - half_w);
            const in1_z = -(p1.y + n1y * (off - half_w));
            const out1_x = p1.x + n1x * (off + half_w);
            const out1_z = -(p1.y + n1y * (off + half_w));

            const is_red = (i % 2 == 0);
            const top_col = if (is_red) COL_FOAM_RED else COL_FOAM_WHITE;
            const side_col = if (is_red) rl.Color.init(182, 34, 38, 255) else rl.Color.init(206, 212, 220, 255);

            _ = rlgl.rlCheckRenderBatchLimit(18);
            rlgl.rlBegin(rlgl.rl_triangles);
            // Bright top cap
            rlgl.rlColor4ub(top_col.r, top_col.g, top_col.b, top_col.a);
            rlgl.rlVertex3f(in0_x, y1, in0_z);
            rlgl.rlVertex3f(out0_x, y1, out0_z);
            rlgl.rlVertex3f(out1_x, y1, out1_z);
            rlgl.rlVertex3f(in0_x, y1, in0_z);
            rlgl.rlVertex3f(out1_x, y1, out1_z);
            rlgl.rlVertex3f(in1_x, y1, in1_z);

            // Shaded inner & outer walls for crisp 3D depth
            rlgl.rlColor4ub(side_col.r, side_col.g, side_col.b, side_col.a);
            rlgl.rlVertex3f(in0_x, y0, in0_z);
            rlgl.rlVertex3f(in0_x, y1, in0_z);
            rlgl.rlVertex3f(in1_x, y1, in1_z);
            rlgl.rlVertex3f(in0_x, y0, in0_z);
            rlgl.rlVertex3f(in1_x, y1, in1_z);
            rlgl.rlVertex3f(in1_x, y0, in1_z);

            rlgl.rlVertex3f(out0_x, y0, out0_z);
            rlgl.rlVertex3f(out0_x, y1, out0_z);
            rlgl.rlVertex3f(out1_x, y1, out1_z);
            rlgl.rlVertex3f(out0_x, y0, out0_z);
            rlgl.rlVertex3f(out1_x, y1, out1_z);
            rlgl.rlVertex3f(out1_x, y0, out1_z);
            rlgl.rlEnd();
        }
    }
}

fn drawStartFinishLine() void {
    // Checkered Start/Finish line painted across south straight at (0, -9.0) -> 3D (0, y, +9.0)
    const rows: usize = 2;
    const cols: usize = 10;
    const sq_x: f32 = 0.58;
    const sq_z: f32 = (sim.ROAD_WIDTH - 0.5) / @as(f32, @floatFromInt(cols));
    const start_z = sim.LOOP_RADIUS - (sim.ROAD_WIDTH - 0.5) * 0.5;

    for (0..rows) |r| {
        for (0..cols) |c| {
            const is_white = ((r + c) % 2) == 0;
            const x = (@as(f32, @floatFromInt(r)) - 0.5) * sq_x;
            const z = start_z + (@as(f32, @floatFromInt(c)) + 0.5) * sq_z;
            rl.drawCube(
                .init(x, 0.025, z),
                sq_x,
                0.014,
                sq_z,
                if (is_white) COL_FOAM_WHITE else rl.Color.init(28, 32, 38, 255),
            );
        }
    }

    // Side start posts (low, crisp checkered banner flags at left/right curbs)
    const post_z_inner = sim.LOOP_RADIUS - sim.ROAD_HALF_WIDTH - 0.45;
    const post_z_outer = sim.LOOP_RADIUS + sim.ROAD_HALF_WIDTH + 0.45;
    rl.drawCylinder(.init(0.0, 0.0, post_z_inner), 0.14, 0.16, 1.8, 10, COL_FOAM_WHITE);
    rl.drawCylinder(.init(0.0, 0.0, post_z_outer), 0.14, 0.16, 1.8, 10, COL_FOAM_WHITE);
    rl.drawCube(.init(0.0, 1.85, post_z_inner), 0.45, 0.35, 0.45, COL_FOAM_RED);
    rl.drawCube(.init(0.0, 1.85, post_z_outer), 0.45, 0.35, 0.45, COL_FOAM_RED);
}

fn drawCheckpoints(next_cp: u8, ticks: u64) void {
    const pulse: f32 = 0.5 + 0.5 * @sin(@as(f32, @floatFromInt(ticks)) * 0.12);

    for (sim.CHECKPOINTS, 0..) |cp, idx| {
        const is_next = (idx == next_cp);
        const is_passed = (idx < next_cp);

        const stripe_col = if (is_next)
            rl.Color.init(255, @intFromFloat(210.0 + 40.0 * pulse), 48, 225)
        else if (is_passed)
            rl.Color.init(64, 214, 152, 165)
        else
            rl.Color.init(186, 206, 232, 120);

        const pylon_col = if (is_next)
            rl.Color.init(255, 205, 28, 255)
        else if (is_passed)
            rl.Color.init(42, 198, 134, 255)
        else
            rl.Color.init(116, 148, 186, 255);

        // Gate direction perpendicular to forward normal
        const lat_x = -cp.ny;
        const lat_y = cp.nx;

        // Paint subtle checkpoint bar across the road (skip stripe on finish line so checkers shine)
        if (!cp.is_finish) {
            rlgl.rlPushMatrix();
            rlgl.rlTranslatef(cp.cx, 0.024, -cp.cy);
            const ang = math.atan2(cp.ny, cp.nx) * RAD2DEG;
            rlgl.rlRotatef(ang, 0.0, 1.0, 0.0);
            rl.drawCube(.init(0.0, 0.0, 0.0), 0.34, 0.012, sim.ROAD_WIDTH - 0.5, stripe_col);
            rlgl.rlPopMatrix();
        }

        // Side gate pylons marking the 4 anti-cheat checkpoints clearly
        const half_span = sim.ROAD_HALF_WIDTH + 0.55;
        const p1_x = cp.cx + lat_x * half_span;
        const p1_z = -(cp.cy + lat_y * half_span);
        const p2_x = cp.cx - lat_x * half_span;
        const p2_z = -(cp.cy - lat_y * half_span);

        const h: f32 = if (is_next) 1.35 + 0.18 * pulse else 0.95;
        rl.drawCylinder(.init(p1_x, 0.0, p1_z), 0.18, 0.24, h, 10, pylon_col);
        rl.drawCylinder(.init(p2_x, 0.0, p2_z), 0.18, 0.24, h, 10, pylon_col);
        if (is_next) {
            rl.drawSphere(.init(p1_x, h + 0.22, p1_z), 0.24, rl.Color.init(255, 245, 130, 255));
            rl.drawSphere(.init(p2_x, h + 0.22, p2_z), 0.24, rl.Color.init(255, 245, 130, 255));
        }
    }
}

fn drawDriversStand() void {
    // Timber RC driver's stand deck along the south edge at 2D (0, -14.2) -> 3D (0, y, +14.2)
    const sz: f32 = 14.3;
    // Deck platform & support legs
    rl.drawCube(.init(0.0, 0.85, sz), 8.2, 0.26, 2.5, COL_WOOD_DECK);
    rl.drawCubeWires(.init(0.0, 0.85, sz), 8.2, 0.26, 2.5, COL_WOOD_DARK);

    const leg_x = [_]f32{ -3.8, -1.3, 1.3, 3.8 };
    const leg_z = [_]f32{ sz - 1.05, sz + 1.05 };
    for (leg_x) |lx| {
        for (leg_z) |lz| {
            rl.drawCube(.init(lx, 0.42, lz), 0.24, 0.84, 0.24, COL_WOOD_DARK);
        }
    }

    // Front safety railing facing the track
    rl.drawCube(.init(0.0, 1.55, sz - 1.12), 8.2, 0.14, 0.14, COL_WOOD_RAIL);
    rl.drawCube(.init(0.0, 1.25, sz - 1.12), 8.2, 0.10, 0.10, COL_WOOD_RAIL);
    for (leg_x) |lx| {
        rl.drawCube(.init(lx, 1.28, sz - 1.12), 0.16, 0.72, 0.16, COL_WOOD_DARK);
    }

    // Side steps
    rl.drawCube(.init(4.6, 0.22, sz), 0.9, 0.20, 1.6, COL_WOOD_DECK);
    rl.drawCube(.init(4.3, 0.52, sz), 0.7, 0.20, 1.6, COL_WOOD_DECK);

    // Little RC driver figure standing on deck holding a T12 transmitter looking North
    rl.drawCube(.init(-0.9, 1.48, sz - 0.15), 0.52, 0.75, 0.34, rl.Color.init(52, 118, 224, 255));
    rl.drawSphere(.init(-0.9, 2.08, sz - 0.15), 0.24, rl.Color.init(244, 206, 174, 255));
    // T12 radio box in hands
    rl.drawCube(.init(-0.9, 1.52, sz - 0.52), 0.44, 0.24, 0.16, rl.Color.init(42, 46, 54, 255));
    // Second junior driver cheering beside them
    rl.drawCube(.init(1.1, 1.40, sz - 0.1), 0.44, 0.62, 0.30, rl.Color.init(234, 92, 68, 255));
    rl.drawSphere(.init(1.1, 1.92, sz - 0.1), 0.22, rl.Color.init(244, 206, 174, 255));
}

fn drawInfieldProps() void {
    // Soft orange RC training cones neatly decorating the infield grass
    const cones = [_][2]f32{
        .{ -6.2, -3.2 }, .{ 0.0, -3.2 }, .{ 6.2, -3.2 },
        .{ -6.2, 3.2 },  .{ 0.0, 3.2 },  .{ 6.2, 3.2 },
    };
    for (cones) |c| {
        rl.drawCube(.init(c[0], 0.04, c[1]), 0.62, 0.08, 0.62, rl.Color.init(248, 122, 24, 255));
        rl.drawCylinder(.init(c[0], 0.06, c[1]), 0.06, 0.24, 0.62, 10, rl.Color.init(255, 118, 18, 255));
        rl.drawCylinder(.init(c[0], 0.30, c[1]), 0.14, 0.17, 0.14, 10, COL_FOAM_WHITE);
    }

    // Painted chalk backyard driveway garage box in the infield centre
    rl.drawCube(.init(0.0, 0.015, 0.0), 4.4, 0.012, 2.8, rl.Color.init(94, 172, 78, 255));
    rl.drawCubeWires(.init(0.0, 0.025, 0.0), 4.4, 0.02, 2.8, rl.Color.init(235, 245, 232, 210));
}

// -----------------------------------------------------------------------------
// 3D Expressive RC Kart with Turning Front Wheels, Lights, and L/R Ground Arcs
// -----------------------------------------------------------------------------

/// Emit a horizontal triangle on plane Y guaranteed to wind CCW (front-facing from +Y above).
fn emitUpTri(x0: f32, z0: f32, x1: f32, z1: f32, x2: f32, z2: f32, y: f32) void {
    const cross_y = (z1 - z0) * (x2 - x0) - (x1 - x0) * (z2 - z0);
    if (cross_y >= 0.0) {
        rlgl.rlVertex3f(x0, y, z0);
        rlgl.rlVertex3f(x1, y, z1);
        rlgl.rlVertex3f(x2, y, z2);
    } else {
        rlgl.rlVertex3f(x0, y, z0);
        rlgl.rlVertex3f(x2, y, z2);
        rlgl.rlVertex3f(x1, y, z1);
    }
}

fn drawGroundTurnArc(is_left: bool, active_boost: f32) void {
    // Local kart frame: +X = front (nose), -Z = car-left (Blue), +Z = car-right (Orange)
    const sign: f32 = if (is_left) -1.0 else 1.0;
    const base_col = if (is_left) COL_BLUE_ARC else COL_ORANGE_ARC;
    const alpha: u8 = @intFromFloat(math.clamp(215.0 + 40.0 * active_boost, 210.0, 255.0));
    const col = rl.Color.init(base_col.r, base_col.g, base_col.b, alpha);

    const segs: usize = 10;
    const y: f32 = 0.085;
    const inner_r: f32 = 0.72;
    const outer_r: f32 = 1.12 + 0.14 * active_boost;
    const pivot_x: f32 = 0.35;
    const pivot_z: f32 = sign * 1.65;

    // Curved ribbon sweeping cleanly outward from front corner toward car-left (-Z) or car-right (+Z)
    _ = rlgl.rlCheckRenderBatchLimit(@intCast(segs * 6 + 6));
    rlgl.rlBegin(rlgl.rl_triangles);
    rlgl.rlColor4ub(col.r, col.g, col.b, col.a);

    var tip_inner_x: f32 = 0.0;
    var tip_inner_z: f32 = 0.0;
    var tip_outer_x: f32 = 0.0;
    var tip_outer_z: f32 = 0.0;
    var tip_dir_x: f32 = 0.0;
    var tip_dir_z: f32 = 0.0;

    for (0..segs) |i| {
        const t0 = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(segs));
        const t1 = @as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(segs));
        const a0 = 0.15 + t0 * 1.15;
        const a1 = 0.15 + t1 * 1.15;

        const x0_in = pivot_x + @sin(a0) * inner_r;
        const z0_in = pivot_z - sign * @cos(a0) * inner_r;
        const x0_out = pivot_x + @sin(a0) * outer_r;
        const z0_out = pivot_z - sign * @cos(a0) * outer_r;

        const x1_in = pivot_x + @sin(a1) * inner_r;
        const z1_in = pivot_z - sign * @cos(a1) * inner_r;
        const x1_out = pivot_x + @sin(a1) * outer_r;
        const z1_out = pivot_z - sign * @cos(a1) * outer_r;

        emitUpTri(x0_in, z0_in, x0_out, z0_out, x1_out, z1_out, y);
        emitUpTri(x0_in, z0_in, x1_out, z1_out, x1_in, z1_in, y);

        if (i == segs - 1) {
            tip_inner_x = x1_in;
            tip_inner_z = z1_in;
            tip_outer_x = x1_out;
            tip_outer_z = z1_out;
            tip_dir_x = @cos(a1);
            tip_dir_z = sign * @sin(a1);
        }
    }

    // Crisp directional arrowhead at the tip of the turn arc
    const mid_x = (tip_inner_x + tip_outer_x) * 0.5;
    const mid_z = (tip_inner_z + tip_outer_z) * 0.5;
    const rad_x = tip_outer_x - tip_inner_x;
    const rad_z = tip_outer_z - tip_inner_z;
    const tip_x = mid_x + tip_dir_x * 0.62;
    const tip_z = mid_z + tip_dir_z * 0.62;
    const wing_a_x = tip_inner_x - rad_x * 0.52;
    const wing_a_z = tip_inner_z - rad_z * 0.52;
    const wing_b_x = tip_outer_x + rad_x * 0.52;
    const wing_b_z = tip_outer_z + rad_z * 0.52;

    emitUpTri(wing_a_x, wing_a_z, wing_b_x, wing_b_z, tip_x, tip_z, y + 0.004);
    rlgl.rlEnd();
}

fn drawWheel(x: f32, y: f32, z: f32, steer_deg: f32) void {
    rlgl.rlPushMatrix();
    defer rlgl.rlPopMatrix();

    rlgl.rlTranslatef(x, y, z);
    if (steer_deg != 0.0) {
        rlgl.rlRotatef(steer_deg, 0.0, 1.0, 0.0);
    }
    // Tyre cylinder oriented along local Z axis
    rlgl.rlRotatef(90.0, 1.0, 0.0, 0.0);
    rl.drawCylinder(.init(0.0, -0.15, 0.0), 0.28, 0.28, 0.30, 10, rl.Color.init(28, 32, 38, 255));
    // Bright silver wheel rim
    rl.drawCylinder(.init(0.0, -0.16, 0.0), 0.14, 0.14, 0.32, 8, rl.Color.init(226, 232, 240, 255));
}

fn drawKart(kart: sim.Kart, body_col: rl.Color, accent_col: rl.Color, is_player: bool, orient: sim.Orientation) void {
    rlgl.rlPushMatrix();
    defer rlgl.rlPopMatrix();

    // Transform into kart world frame (+X = forward, +Y = up, -Z = car-left, +Z = car-right)
    rlgl.rlTranslatef(kart.x, 0.0, -kart.y);
    rlgl.rlRotatef(kart.yaw * RAD2DEG, 0.0, 1.0, 0.0);

    // 1. Soft dark oval contact shadow on asphalt
    rl.drawCylinder(.init(0.0, 0.025, 0.0), 0.96, 0.96, 0.01, 16, rl.Color.init(16, 20, 26, 115));

    // 2. Colour-coded car-attached ground turn arcs (Blue = car left, Orange = car right)
    const left_boost: f32 = if (kart.steer_angle > 0.05) @min(1.0, kart.steer_angle / sim.MAX_STEER_RAD) else 0.0;
    const right_boost: f32 = if (kart.steer_angle < -0.05) @min(1.0, -kart.steer_angle / sim.MAX_STEER_RAD) else 0.0;
    if (is_player) {
        drawGroundTurnArc(true, left_boost);
        drawGroundTurnArc(false, right_boost);
    } else {
        // Subtle smaller ground markers for AI pace kart too so both karts are unmistakable
        rl.drawCube(.init(0.75, 0.045, -0.78), 0.55, 0.015, 0.18, COL_BLUE_ARC);
        rl.drawCube(.init(0.75, 0.045, 0.78), 0.55, 0.015, 0.18, COL_ORANGE_ARC);
    }

    // 3. Headlight ground glow cones (brighten extra when coming TOWARD camera!)
    const cone_alpha: u8 = if (orient == .toward and is_player) 138 else 82;
    _ = rlgl.rlCheckRenderBatchLimit(6);
    rlgl.rlBegin(rlgl.rl_triangles);
    rlgl.rlColor4ub(255, 252, 212, cone_alpha);
    emitUpTri(0.92, -0.34, 3.35, -0.92, 3.35, -0.02, 0.058);
    emitUpTri(0.92, 0.34, 3.35, 0.02, 3.35, 0.92, 0.058);
    rlgl.rlEnd();

    // 4. Four rubber tyres with clearly visible steering front wheels
    const steer_deg = kart.steer_angle * RAD2DEG;
    drawWheel(0.70, 0.27, -0.65, steer_deg); // Front-left
    drawWheel(0.70, 0.27, 0.65, steer_deg); // Front-right
    drawWheel(-0.70, 0.27, -0.67, 0.0); // Rear-left
    drawWheel(-0.70, 0.27, 0.67, 0.0); // Rear-right

    // 5. Expressive chassis with body roll & accel/brake pitch
    rlgl.rlPushMatrix();
    defer rlgl.rlPopMatrix();

    rlgl.rlTranslatef(0.0, 0.28, 0.0);
    rlgl.rlRotatef(kart.body_roll * RAD2DEG, 1.0, 0.0, 0.0);
    rlgl.rlRotatef(kart.body_pitch * RAD2DEG, 0.0, 0.0, 1.0);

    // Dark rubber bumper skirt / undercarriage
    rl.drawCube(.init(0.0, 0.06, 0.0), sim.KART_LENGTH + 0.08, 0.14, sim.KART_WIDTH, rl.Color.init(40, 44, 52, 255));
    // Vibrant main kart body shell
    rl.drawCube(.init(-0.04, 0.22, 0.0), 1.62, 0.28, 0.96, body_col);
    // Tapered front nose fairing
    rl.drawCube(.init(0.74, 0.19, 0.0), 0.36, 0.20, 0.78, body_col);
    // Racing stripe across hood and roof
    rl.drawCube(.init(0.18, 0.37, 0.0), 1.38, 0.03, 0.26, accent_col);
    // Side pods with subtle Blue (car-left) and Orange (car-right) edge trim
    rl.drawCube(.init(-0.06, 0.20, -0.53), 0.92, 0.18, 0.14, COL_BLUE_LEFT);
    rl.drawCube(.init(-0.06, 0.20, 0.53), 0.92, 0.18, 0.14, COL_ORANGE_RIGHT);

    // Cockpit seat, steering wheel, and driver helmet
    rl.drawCube(.init(-0.18, 0.44, 0.0), 0.62, 0.22, 0.60, rl.Color.init(36, 42, 52, 255));
    rl.drawSphere(.init(-0.14, 0.68, 0.0), 0.23, accent_col);
    // Helmet visor facing forward (+X)
    rl.drawCube(.init(0.04, 0.69, 0.0), 0.14, 0.12, 0.28, rl.Color.init(28, 36, 48, 255));

    // Sporty rear spoiler wing
    rl.drawCube(.init(-0.82, 0.46, -0.34), 0.10, 0.26, 0.08, rl.Color.init(38, 42, 50, 255));
    rl.drawCube(.init(-0.82, 0.46, 0.34), 0.10, 0.26, 0.08, rl.Color.init(38, 42, 50, 255));
    rl.drawCube(.init(-0.86, 0.60, 0.0), 0.28, 0.07, 1.06, accent_col);

    // Bright white LED headlights on front nose (+X)
    const hl_col = if (orient == .toward and is_player)
        rl.Color.init(255, 255, 255, 255)
    else
        rl.Color.init(255, 252, 224, 255);
    rl.drawSphere(.init(0.94, 0.24, -0.32), 0.15, hl_col);
    rl.drawSphere(.init(0.94, 0.24, 0.32), 0.15, hl_col);

    // Bright red brake/tail lights on rear bumper (-X)
    const tl_col = if (kart.braking)
        rl.Color.init(255, 42, 42, 255)
    else
        rl.Color.init(224, 28, 38, 255);
    rl.drawCube(.init(-0.92, 0.24, -0.33), 0.14, 0.16, 0.26, tl_col);
    rl.drawCube(.init(-0.92, 0.24, 0.33), 0.14, 0.16, 0.26, tl_col);
}

// -----------------------------------------------------------------------------
// 2D RC Trainer HUD Overlay (Dual-Stick Gimbal + Orientation Badge + Telemetry)
// -----------------------------------------------------------------------------

fn fmtZ(buf: []u8, comptime fmt_str: []const u8, args: anytype) [:0]const u8 {
    const s = std.fmt.bufPrint(buf[0 .. buf.len - 1], fmt_str, args) catch {
        buf[0] = 0;
        return buf[0..0 :0];
    };
    buf[s.len] = 0;
    return buf[0..s.len :0];
}

fn drawTrainerHud(world: *const sim.World, drive_in: input.DriveInput, metrics: HudMetrics) void {
    const sw = rl.getScreenWidth();
    const sh = rl.getScreenHeight();
    var buf: [128]u8 = undefined;

    // 1. Top-Centre Orientation Status Badge (AWAY / SIDEWAYS / TOWARD - FLIP!)
    const orient = sim.classifyOrientation(world.player.yaw);
    const badge_w: i32 = if (orient == .toward) 360 else 250;
    const badge_h: i32 = if (orient == .toward) 54 else 40;
    const badge_x = @divTrunc(sw - badge_w, 2);
    const badge_y: i32 = 12;

    const badge_bg = switch (orient) {
        .away => rl.Color.init(20, 124, 72, 232),
        .sideways => rl.Color.init(36, 86, 148, 228),
        .toward => rl.Color.init(224, 82, 24, 244),
    };
    const badge_border = switch (orient) {
        .away => rl.Color.init(118, 242, 168, 255),
        .sideways => rl.Color.init(132, 198, 255, 255),
        .toward => rl.Color.init(255, 232, 92, 255),
    };

    const badge_rec = rl.Rectangle{
        .x = @floatFromInt(badge_x),
        .y = @floatFromInt(badge_y),
        .width = @floatFromInt(badge_w),
        .height = @floatFromInt(badge_h),
    };
    rl.drawRectangleRounded(badge_rec, 0.35, 10, badge_bg);
    rl.drawRectangleRoundedLinesEx(badge_rec, 0.35, 10, 2.5, badge_border);

    const ori_text = orient.label();
    const ori_tw = rl.measureText(ori_text, 22);
    rl.drawText(ori_text, badge_x + @divTrunc(badge_w - ori_tw, 2), badge_y + 8, 22, .white);
    if (orient == .toward) {
        const sub = "STEER BY CAR COLOURS: BLUE=L  ORANGE=R";
        const sub_w = rl.measureText(sub, 12);
        rl.drawText(sub, badge_x + @divTrunc(badge_w - sub_w, 2), badge_y + 34, 12, rl.Color.init(255, 245, 192, 255));
    }

    // 2. Top-Left Race & Speed Telemetry Card
    const tl_rec = rl.Rectangle{ .x = 14, .y = 12, .width = 278, .height = 104 };
    rl.drawRectangleRounded(tl_rec, 0.16, 8, COL_HUD_BG);
    rl.drawRectangleRoundedLinesEx(tl_rec, 0.16, 8, 1.5, COL_HUD_BORDER);

    const speed_str = fmtZ(&buf, "SPEED: {d:.1} u/s", .{@abs(world.player.speed)});
    rl.drawText(speed_str, 26, 22, 20, .white);

    // Compact speed bar
    const max_spd = world.governor.maxForwardSpeed();
    const spd_frac = math.clamp(@abs(world.player.speed) / max_spd, 0.0, 1.0);
    rl.drawRectangle(26, 48, 250, 9, rl.Color.init(38, 48, 66, 255));
    const bar_col = if (world.player.speed < -0.1)
        rl.Color.init(248, 178, 44, 255)
    else
        rl.Color.init(62, 224, 134, 255);
    rl.drawRectangle(26, 48, @intFromFloat(250.0 * spd_frac), 9, bar_col);

    const gov_str = fmtZ(&buf, "CAP: {s} ({d:.1} u/s)", .{ world.governor.label(), max_spd });
    rl.drawText(gov_str, 26, 65, 16, rl.Color.init(255, 220, 92, 255));

    const cam_str = fmtZ(&buf, "CAM: {s}", .{world.camera_mode.label()});
    rl.drawText(cam_str, 26, 88, 15, rl.Color.init(168, 214, 255, 255));

    // 3. Top-Right Lap / Checkpoint / FPS Telemetry Card
    const tr_w: i32 = 278;
    const tr_x = sw - tr_w - 14;
    const tr_rec = rl.Rectangle{ .x = @floatFromInt(tr_x), .y = 12, .width = @floatFromInt(tr_w), .height = 104 };
    rl.drawRectangleRounded(tr_rec, 0.16, 8, COL_HUD_BG);
    rl.drawRectangleRoundedLinesEx(tr_rec, 0.16, 8, 1.5, COL_HUD_BORDER);

    const lap_str = fmtZ(&buf, "LAP {d}   CP {d}/4", .{ world.player.lap, world.player.next_cp });
    const lap_col = if (world.player.lap_flash_timer > 0.0) rl.Color.init(118, 255, 162, 255) else rl.Color.white;
    rl.drawText(lap_str, tr_x + 14, 22, 20, lap_col);

    const timer_str = if (world.player.best_lap_time) |best|
        fmtZ(&buf, "TIME {d:.2}s  BEST {d:.2}s", .{ world.player.lap_timer, best })
    else
        fmtZ(&buf, "TIME {d:.2}s  BEST --", .{world.player.lap_timer});
    rl.drawText(timer_str, tr_x + 14, 50, 15, rl.Color.init(226, 234, 244, 255));

    const fps_str = fmtZ(&buf, "FPS {d:.0} ({d:.2} ms)", .{ metrics.fps, metrics.frame_ms });
    rl.drawText(fps_str, tr_x + 14, 72, 15, rl.Color.init(142, 232, 174, 255));

    const in_str = if (metrics.gamepad_name) |gname|
        fmtZ(&buf, "HID: {s}", .{gname[0..@min(gname.len, 22)]})
    else if (metrics.smoke_mode)
        "INPUT: SCRIPTED T12 DEMO"
    else
        "INPUT: KEYBOARD / T12 HID";
    rl.drawText(in_str, tr_x + 14, 92, 13, rl.Color.init(172, 192, 218, 255));

    // 4. Bottom-Left Throttle Gimbal Box & Bottom-Right Steering Gimbal Box
    const box_size: i32 = 136;
    const pad: i32 = 18;
    const box_y = sh - box_size - pad;

    drawThrottleGimbal(pad, box_y, box_size, drive_in.gimbal_throttle, world.governor.percent());
    drawSteeringGimbal(sw - box_size - pad, box_y, box_size, drive_in.gimbal_steer);

    // 5. Compact Bottom-Centre Controls Legend
    const help = "WASD/Arrows: Drive  |  C: Camera  |  1-4 / G: Speed Cap  |  R: Reset  |  T12 HID Ready";
    const help_w = rl.measureText(help, 14);
    const pill_w = help_w + 26;
    const pill_x = @divTrunc(sw - pill_w, 2);
    const pill_y = sh - 34;
    rl.drawRectangleRounded(
        .{ .x = @floatFromInt(pill_x), .y = @floatFromInt(pill_y), .width = @floatFromInt(pill_w), .height = 24 },
        0.4,
        8,
        rl.Color.init(15, 22, 34, 185),
    );
    rl.drawText(help, pill_x + 13, pill_y + 5, 14, rl.Color.init(224, 232, 242, 255));
}

fn drawThrottleGimbal(x: i32, y: i32, size: i32, val: f32, cap_pct: u8) void {
    const rec = rl.Rectangle{
        .x = @floatFromInt(x),
        .y = @floatFromInt(y),
        .width = @floatFromInt(size),
        .height = @floatFromInt(size),
    };
    rl.drawRectangleRounded(rec, 0.18, 10, COL_HUD_BG);
    rl.drawRectangleRoundedLinesEx(rec, 0.18, 10, 2.0, COL_HUD_BORDER);

    const cx = x + @divTrunc(size, 2);
    const cy = y + @divTrunc(size, 2) + 4;
    const travel: f32 = @as(f32, @floatFromInt(size)) * 0.34;

    // Forward (green) and Brake/Reverse (amber) vertical slot tints
    rl.drawRectangle(cx - 12, cy - @as(i32, @intFromFloat(travel)), 24, @as(i32, @intFromFloat(travel)), rl.Color.init(42, 186, 98, 92));
    rl.drawRectangle(cx - 12, cy, 24, @as(i32, @intFromFloat(travel)), rl.Color.init(236, 152, 38, 92));
    rl.drawRectangleLines(cx - 12, cy - @as(i32, @intFromFloat(travel)), 24, @as(i32, @intFromFloat(travel * 2.0)), rl.Color.init(140, 160, 188, 160));

    // Neutral crosshair
    rl.drawLine(x + 16, cy, x + size - 16, cy, rl.Color.init(210, 224, 242, 140));

    // Live throttle dot (up = forward)
    const dot_y = cy - @as(i32, @intFromFloat(math.clamp(val, -1.0, 1.0) * travel));
    rl.drawCircle(cx, dot_y, 12.0, rl.Color.init(40, 232, 244, 110));
    rl.drawCircle(cx, dot_y, 8.0, .white);

    // Header & percentage label
    var buf: [32]u8 = undefined;
    const title = fmtZ(&buf, "THROTTLE {d}%", .{cap_pct});
    const tw = rl.measureText(title, 12);
    rl.drawText(title, x + @divTrunc(size - tw, 2), y + 7, 12, rl.Color.init(214, 228, 246, 255));
    rl.drawText("FWD", cx + 18, cy - @as(i32, @intFromFloat(travel)) + 2, 11, rl.Color.init(122, 238, 158, 255));
    rl.drawText("REV", cx + 18, cy + @as(i32, @intFromFloat(travel)) - 13, 11, rl.Color.init(255, 194, 96, 255));
}

fn drawSteeringGimbal(x: i32, y: i32, size: i32, val: f32) void {
    const rec = rl.Rectangle{
        .x = @floatFromInt(x),
        .y = @floatFromInt(y),
        .width = @floatFromInt(size),
        .height = @floatFromInt(size),
    };
    rl.drawRectangleRounded(rec, 0.18, 10, COL_HUD_BG);
    rl.drawRectangleRoundedLinesEx(rec, 0.18, 10, 2.0, COL_HUD_BORDER);

    const cx = x + @divTrunc(size, 2);
    const cy = y + @divTrunc(size, 2) + 4;
    const travel: f32 = @as(f32, @floatFromInt(size)) * 0.34;
    const half_w: i32 = @intFromFloat(travel);

    // Blue (car-left) and Orange (car-right) horizontal slot tints matching the kart arcs
    rl.drawRectangle(cx - half_w, cy - 13, half_w, 26, rl.Color.init(28, 148, 255, 125));
    rl.drawRectangle(cx, cy - 13, half_w, 26, rl.Color.init(255, 138, 24, 125));
    rl.drawRectangleLines(cx - half_w, cy - 13, half_w * 2, 26, rl.Color.init(150, 170, 196, 175));

    // Centre notch
    rl.drawLine(cx, y + 26, cx, y + size - 16, rl.Color.init(224, 232, 246, 150));

    // Live steering dot (-1 = Blue left, +1 = Orange right)
    const dot_x = cx + @as(i32, @intFromFloat(math.clamp(val, -1.0, 1.0) * travel));
    const glow_col = if (val < -0.05) COL_BLUE_LEFT else if (val > 0.05) COL_ORANGE_RIGHT else rl.Color.init(40, 232, 244, 140);
    rl.drawCircle(dot_x, cy, 12.0, rl.fade(glow_col, 0.55));
    rl.drawCircle(dot_x, cy, 8.0, .white);

    // Labels
    const title = "STEER (CAR L/R)";
    const tw = rl.measureText(title, 12);
    rl.drawText(title, x + @divTrunc(size - tw, 2), y + 7, 12, rl.Color.init(214, 228, 246, 255));
    rl.drawText("L", cx - half_w + 4, cy + 18, 13, COL_BLUE_LEFT);
    rl.drawText("R", cx + half_w - 11, cy + 18, 13, COL_ORANGE_RIGHT);
}
