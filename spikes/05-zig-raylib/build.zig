const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const raylib_dep = b.dependency("raylib_zig", .{
        .target = target,
        .optimize = optimize,
    });
    const raylib = raylib_dep.module("raylib");
    const raylib_artifact = raylib_dep.artifact("raylib");

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    exe_mod.linkLibrary(raylib_artifact);
    exe_mod.addImport("raylib", raylib);

    const exe = b.addExecutable(.{
        .name = "superkidskarts-zig",
        .root_module = exe_mod,
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    const run_step = b.step("run", "Run the SuperKidsKarts Zig + raylib spike");
    run_step.dependOn(&run_cmd.step);

    // Pure-Zig headless unit tests (no X11/OpenGL display required)
    const sim_test_mod = b.createModule(.{
        .root_source_file = b.path("src/sim.zig"),
        .target = target,
        .optimize = optimize,
    });
    const input_test_mod = b.createModule(.{
        .root_source_file = b.path("src/input.zig"),
        .target = target,
        .optimize = optimize,
    });

    const sim_tests = b.addTest(.{
        .name = "sim-tests",
        .root_module = sim_test_mod,
    });
    const input_tests = b.addTest(.{
        .name = "input-tests",
        .root_module = input_test_mod,
    });

    const test_step = b.step("test", "Run Ackermann, checkpoint, soft-border, and T12 input tests");
    test_step.dependOn(&b.addRunArtifact(sim_tests).step);
    test_step.dependOn(&b.addRunArtifact(input_tests).step);
}
