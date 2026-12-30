# SuperKidsKarts Spike 5: Zig 0.17.1 + raylib-zig 6.2

Playable 3D RC kart trainer benchmark spike implementing the Backyard Driveway Oval, fixed 60 Hz Ackermann steering, 4-stop speed governor, soft bouncy foam borders, native USB HID joystick/gamepad input with 5-stage RadioMaster T12 conditioning, live dual-stick gimbal HUD, automated unit tests, headless `--smoke-test` screenshot/FPS harness, and Linux-to-Windows cross-compilation.

## Structure

- [build.zig](build.zig) and [build.zig.zon](build.zig.zon): Zig 0.17.1 build graph pinning `raylib_zig` `6.2.0` (`raylib` 6.2).
- [src/sim.zig](src/sim.zig): Pure deterministic 60 Hz simulation (oval SDF, soft borders, Ackermann bicycle model, 4 speed governors, 4 ordered anti-cheat checkpoints, AI pace kart, unit tests).
- [src/input.zig](src/input.zig): 5-stage RadioMaster/Jumper T12 signal conditioning pipeline (`calibrate -> invert -> 6% deadzone -> 30% cubic expo -> dual-rate`), Aux Ch5 switch mapping, and unit tests.
- [src/render.zig](src/render.zig): 3D Backyard Driveway Oval, bevelled red/white foam rails, timber driver's stand, 3D player and AI karts with turning front wheels, headlights, tail lights, Blue/Orange ground turn arcs, and 2D RC Trainer HUD with live dual-stick gimbal visualisers.
- [src/main.zig](src/main.zig): Raylib window, keyboard + USB HID gamepad polling, fixed 60 Hz loop, `--smoke-test` deterministic run, 10 s steady-state FPS/p99 profiler, and `1280 x 720` PNG capture.
- [BENCHMARK.md](BENCHMARK.md): Complete measured metrics, cross-compilation probes, and ergonomics report.
- [screenshot.png](screenshot.png): Verified `1280 x 720` capture from `--smoke-test`.

## Setup

Add Zig `0.17.1` to `PATH` (pre-warmed on this host):

```sh
export PATH="/home/robin/.gemini/antigravity/scratch/tool-probes/zig-probe/zig-x86_64-linux-0.17.1:$PATH"
```

## Build, Test, and Run

Run headless pure-Zig unit tests (Ackermann orientation flip, speed governor caps, checkpoint anti-cheat, soft-border non-sticking, and T12 deadzone/expo conditioning):

```sh
zig build test --summary all
```

Build and launch interactively:

```sh
zig build -Doptimize=ReleaseFast
./zig-out/bin/superkidskarts-zig
```

Run headless deterministic smoke test, 10-second steady-state FPS benchmark, and `1280 x 720` screenshot capture:

```sh
xvfb-run -a ./zig-out/bin/superkidskarts-zig --smoke-test --bench-seconds 10.0 --screenshot screenshot.png
```

Cross-compile a native Windows `x86_64` `.exe` directly from Linux:

```sh
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast
```

## Controls

- `W/S` or `Up/Down`: Throttle and brake/reverse (or Gamepad/T12 Left Stick Y)
- `A/D` or `Left/Right`: Car-relative steering, Blue = car left, Orange = car right (or Gamepad/T12 Right Stick X / Left Stick X)
- `1`, `2`, `3`, `4` or `G`: Speed governor caps (`25% / 45% / 70% / 100%`, default `45%`; also Gamepad RB or T12 Aux Ch5 3-pos switch)
- `C`: Cycle camera (`Fixed Overhead` -> `Elevated Driver's Stand` -> `Chase Cam`; also Gamepad Y/Triangle)
- `R`: Reset karts and lap timer (also Gamepad Back)
- `Esc`: Quit
