# SuperKidsKarts - Spike 4: Odin + Raylib (`04-odin-raylib`)

Playable 3D RC kart trainer spike built with Odin (`dev-2026-12a`) and bundled `vendor:raylib` (`6.2`). Implements all 8 functional criteria and shared physics constants from [GAME_DESIGN.md](../../docs/GAME_DESIGN.md).

![SuperKidsKarts Odin + Raylib Screenshot](screenshot.png)

## Features Implemented

- 3D Backyard Driveway Oval rendered with a custom GLSL 330 sunlit directional + hemisphere shader: dark charcoal asphalt oval ribbon, white edge stripes, yellow centre dashes, mowed-stripe grass lawn, alternating red/white foam bumper rails, checkered Start/Finish line, 4 ordered anti-cheat checkpoint gates, timber RC driver's stand deck with driver, painted garage bay, orange training cones, and backyard fence.
- Expressive player kart (#1 red/white) and looping AI pace kart (#2 cyan/lime) featuring Ackermann-pivoting front wheels, cornering body roll and accel/brake pitch, glowing white LED headlights with ground beams, red brake/tail lights, and car-attached Blue (car-left) / Orange (car-right) ground turn arcs.
- Deterministic 60 Hz planar Ackermann bicycle model (`omega = (v / L) * tan(delta)`) with speed-sensitive steering, servo slew smoothing, ESC drag braking, clean reverse transition, 4 speed governor stops (`25 / 45 / 70 / 100%`), and exact stadium-corridor soft bouncy borders with zero wall sticking.
- Dual-backend USB HID input stack: native Raylib gamepad polling plus a direct Linux `/dev/input/js*` non-blocking hotplug fallback for raw 8-axis RadioMaster/Jumper T12 transmitters, all wired through the 5-stage T12 conditioning pipeline (asymmetric calibration, inversion, `6%` smooth deadzone, `30%` cubic expo, dual-rate governor cap).
- Crisp 2D RC Trainer HUD with live dual-stick T12 gimbal visualiser (left throttle box, right steering box with Blue L / Orange R zones), `AWAY` / `SIDEWAYS` / `TOWARD - FLIP!` badge, speed bar, camera mode, governor tier, lap/checkpoint progress, lap timer, and live FPS/frame-time.

## Controls

- `W` / `S` or `Up` / `Down`: Throttle forward and brake/reverse
- `A` / `D` or `Left` / `Right`: Car-relative steering (Blue = car-left, Orange = car-right)
- `1`, `2`, `3`, `4` or `G`: Switch speed governor (`25%`, `45%`, `70%`, `100%`)
- `C`: Cycle camera (`Fixed Overhead`, `Driver's Stand`, `Chase Cam`)
- `R`: Reset player kart to start grid
- USB Gamepad / T12 HID: Left stick Y = throttle, Right stick X = steering, Ch5 3-pos switch = governor (via `/dev/input/js*`)

## Build, Test, and Run

Ensure Odin `dev-2026-12a` and a `clang` linker (such as Android NDK 27 `clang`) are on `PATH`:

```sh
export PATH="/home/robin/Android/Sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/robin/.gemini/antigravity/scratch/tool-probes/odin-probe/odin-linux-amd64-nightly+2026-12-24:$PATH"

# 1. Run deterministic unit tests (Ackermann flip, checkpoints, soft borders, T12 pipeline, governors)
mkdir -p build
odin test src -out:build/sim_tests

# 2. Build and run interactively
odin build src -out:build/superkidskarts -o:speed
./build/superkidskarts

# 3. Run automated headless smoke test, 10s steady-state benchmark, and 1280x720 screenshot capture
xvfb-run -a -s "-screen 0 1280x720x24" ./build/superkidskarts --smoke-test --bench-seconds=10 --screenshot=screenshot.png
```

Optional smoke-test flags:
- `--camera=overhead|stand|chase`: choose starting camera mode
- `--bench-seconds=N`: duration in seconds for steady-state FPS benchmark (default `10`)
- `--screenshot=path.png`: output path for `1280 x 720` PNG capture

See [BENCHMARK.md](BENCHMARK.md) for measured compile times, binary sizes, FPS/p99 frame-times, LOC counts, and 4-platform packaging analysis.
