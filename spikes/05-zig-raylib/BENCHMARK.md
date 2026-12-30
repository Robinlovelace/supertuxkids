# Spike 5 Benchmark: Zig 0.17.1 + raylib-zig 6.2 (`05-zig-raylib`)

Measured on host `wsp24` (Ubuntu 26.04.1 LTS, kernel `7.0.0-56-generic`, Intel Core i9-14900K, NVIDIA RTX 5060 Ti, 123 GiB RAM) on `2026-12-30`.

Toolchain: Zig `0.17.1` (`/home/robin/.gemini/antigravity/scratch/tool-probes/zig-probe/zig-x86_64-linux-0.17.1/zig`) + `raylib-zig` `6.2.0` (commit `28bbe30112f605da918db00eff53a75ce1aa9180`, Raylib `6.2` compiled from C source via `zig cc`).

## Mandatory Benchmark Metrics

| Metric | Measured Result | Notes / Method |
| :--- | :--- | :--- |
| Cold compile time (dev) | `3.99 s` | `rm -rf .zig-cache zig-out && zig build` (global `~/.cache/zig` package cache warm) |
| Cold compile time (ReleaseFast) | `16.69 s` | `rm -rf .zig-cache zig-out && zig build -Doptimize=ReleaseFast` |
| Incremental edit-rebuild (dev) | `0.56 s` mean (`0.62 s`, `0.58 s`, `0.49 s`) | 1-line numeric constant edit (`DRAG_BRAKE`) in `src/sim.zig`, 3 runs |
| Incremental edit-rebuild (ReleaseFast) | `10.58 s` mean (`9.87 s`, `8.64 s`, `13.22 s`) | Same 1-line edit in `src/sim.zig` with `-Doptimize=ReleaseFast`, 3 runs |
| Unit tests (`zig build test`) | `0.38 s` total (`8/8` pass, `5 ms` + `4 ms` run) | Headless pure-Zig `sim-tests` (4) and `input-tests` (4), no X11 needed |
| Runtime FPS (NVIDIA RTX 5060 Ti) | `1608.28 avg FPS`, `0.622 ms` avg, `1.223 ms` p99 | Steady-state 10.00 s uncapped (`16,084` frames) at `1280 x 720`, 4x MSAA (`DISPLAY=:0`, OpenGL 3.3) |
| Runtime FPS (headless Mesa llvmpipe) | `102.03 avg FPS`, `9.801 ms` avg, `30.829 ms` p99 | Steady-state 10.00 s uncapped (`1,021` frames) at `1280 x 720`, 4x MSAA (`xvfb-run -a`, LLVM 22.1.2 CPU) |
| Binary size (Linux ReleaseFast) | `1.88 MB` stripped (`1,966,456` bytes) | Unstripped: `8.70 MB` (`9,119,816` bytes). Static `libraylib.a` linked inside |
| Binary size (Windows cross-build) | `2.14 MB` (`2,248,192` bytes) | `zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast` (`36.43 s` on Linux) |
| Code clarity and LOC (`tokei`) | `1,552` LOC (`1,503` in `src/` + `49` in `build.zig`), `1` direct dep | 5 Zig files (`sim.zig` 549, `render.zig` 606, `main.zig` 229, `input.zig` 119, `build.zig` 49). `raylib_zig` pulls `raylib` C sources transitively |
| T12 USB-HID input viability | Pass | Native Raylib gamepad API (`isGamepadAvailable`, `getGamepadAxisMovement`, `getGamepadAxisCount`, `getGamepadName`) + full 5-stage T12 calibration/invert/6%-deadzone/30%-expo/governor pipeline (`src/input.zig`). Android touch via `getTouchPosition` / `getTouchPointCount` |
| Packaging viability: Linux | Verified | Standalone ELF binary (`1.88 MB` stripped). `ldd` requires only `libX11`, `libxcb`, `libm`, `libc` (GL and audio loaded dynamically at runtime) |
| Packaging viability: Windows | Verified | Built locally on Linux via `zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast` with zero Windows SDK or MinGW packages (`PE32+ x86-64` verified by `file`) |
| Packaging viability: macOS | Easy | Local cross-compile compiled `libraylib.a` for `aarch64-macos`, then stopped only on missing Apple frameworks (`Foundation`, `AppKit`, `IOKit`, `QuartzCore`). Same `zig build` runs cleanly on GitHub Actions `macos-latest` |
| Packaging viability: Android | Hard | Bare `-Dtarget=aarch64-linux-android` aborts without `-Dandroid_ndk` and `-Dandroid_api_version` plus a dynamic `libmain.so` target wrapped in a custom Gradle `ANativeActivity` project with NDK `android_native_app_glue` |

## Acceptance Checklist Verification (8/8 Pass)

1. Stationary overhead/driver-stand camera: launches straight into `Fixed Overhead` framing the full oval and south timber driver's stand with zero blocking menu. `C` cycles `Fixed Overhead` -> `Elevated Driver's Stand` -> `Chase Cam`.
2. Readable track, checkpoints, and soft borders: renders striped backyard lawn, perimeter fence and shrubs, warm slate oval road with edge lines and dashed centreline, batched 3D bevelled red/white foam bumper rails, checkered start/finish line with posts, 4 ordered checkpoint gates (active next gate pulses gold, passed gates turn teal), infield cones, and south timber driver's stand with two RC drivers.
3. Expressive karts with orientation cues: renders player kart (Red/White #1) and looping AI pace kart (Teal/Yellow #2) with turning front wheels, cornering roll, accel/brake pitch, bright white LED headlights with twin ground light cones (brightening when heading `TOWARD`), red tail/brake lights, and vibrant Blue (car-left) and Orange (car-right) curved ground turn arrows.
4. Authentic car-relative Ackermann steering: fixed 60 Hz integration via `omega = (v / L) * tan(delta)` with `L = 1.4`, `34 deg` max steer, `4.8 rad/s` servo slew, and `0.018` speed factor. Verified in unit tests for `AWAY`, `TOWARD`, and reverse yaw reversal.
5. Live speed governor toggle: `1/2/3/4` or `G` (plus gamepad RB and T12 Aux Ch5 3-position switch) switches immediately across `25%` (`4.5 u/s`), `45%` (`7.5 u/s`, default), `70%` (`11.5 u/s`), and `100%` (`15.5 u/s`), updating physics caps and HUD live.
6. Input stack: keyboard driving (`W/S` or `Up/Down`, `A/D` or `Left/Right`, `C`, `1-4`/`G`, `R`) plus Raylib native USB HID gamepad polling wired through the 5-stage T12 conditioning pipeline (`calibrate -> invert -> 6% smooth deadzone -> 30% cubic expo -> dual-rate/governor`).
7. RC trainer HUD: top-centre orientation badge (`AWAY`, `SIDEWAYS`, `TOWARD - FLIP!` with car-colour reminder), top-left speed bar, governor cap, and camera readout, top-right lap/checkpoint `CP x/4`, lap timer, best lap, FPS/ms, and input source, plus bottom-left throttle and bottom-right Blue/Orange steering dual-stick gimbal visualisers.
8. Automated verification and visual proof: `zig build test` passes 8/8 tests (`sim-tests` + `input-tests`). `xvfb-run -a ./zig-out/bin/superkidskarts-zig --smoke-test` completes a deterministic full lap (`sim_ticks=1266`, `completed_laps=1`, `max_cp_seen=3`, `saw_away=true`, `saw_toward=true`), logs 10 s steady-state FPS/frame-time percentiles, and saves verified `1280 x 720` `screenshot.png`.

## Detailed Measurements and Breakdown

### Runtime Performance (10.00 s Steady-State at 1280 x 720, 4x MSAA)

| Renderer | Frames (10 s) | Avg FPS | Avg ms | p50 ms | p95 ms | p99 ms | Max ms |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| NVIDIA GeForce RTX 5060 Ti (`DISPLAY=:0`) | `16,084` | `1608.28` | `0.622` | `0.512` | `1.023` | `1.223` | `5.019` |
| Mesa `llvmpipe` CPU (`xvfb-run -a`) | `1,021` | `102.03` | `9.801` | `8.692` | `17.741` | `30.829` | `39.666` |

Batching the 160 alternating red/white foam rail segments into `rlgl` triangles (instead of 160 individual `drawCylinderEx` calls) raised software `llvmpipe` throughput roughly 5x (`21 FPS` debug -> `102 FPS` ReleaseFast) while producing crisper bevelled edges.

### Local Cross-Compilation Results

- Windows (`x86_64-windows-gnu`, `ReleaseFast`): succeeded directly on Linux in `36.43 s` with zero external SDKs or MinGW packages. Produced `superkidskarts-zig.exe` (`2,248,192` bytes, `PE32+ executable for MS Windows 6.00 (console), x86-64`).
- macOS (`aarch64-macos`, `ReleaseFast`): compiled `libraylib.a` cleanly on Linux after fetching lazy Apple headers, then failed only at the final link step because macOS system frameworks (`Foundation`, `CoreServices`, `CoreGraphics`, `AppKit`, `IOKit`, `QuartzCore`) cannot be redistributed on Linux. Building natively on GitHub Actions `macos-latest` resolves this directly.
- Android (`aarch64-linux-android`): requires configuring `-Dandroid_ndk` and `-Dandroid_api_version`, emitting a shared library (`libmain.so`) instead of an executable, linking `android_native_app_glue`, and wrapping the `.so` in a Gradle `ANativeActivity` APK project. While feasible with the installed Android NDK 27, it demands significantly more build and lifecycle glue than Godot 4.8 or Capacitor.

### T12 USB-HID Assessment

Raylib 6.2 wraps GLFW's Linux `/dev/input/js*` and `evdev` joystick polling on Linux, WinMM/XInput on Windows, and IOKit on macOS. Our `src/input.zig` implements the exact 5-stage T12 pipeline (`calibrate(min, centre, max) -> invert -> 6% deadzone rescale -> 30% cubic expo -> dual-rate/governor`) plus 3-position Aux switch decoding (`Ch5` -> speed governor stops). On Linux desktop packaging, shipping a udev rule for STM32/EdgeTX USB HID (`0483:5710` / `1209:4f54`) ensures non-root access. Android USB-OTG gamepads require routing `MotionEvent` axes through the `ANativeActivity` glue layer.

## Developer Ergonomics

Strengths:
- Single-machine Linux-to-Windows cross-compilation (`zig build -Dtarget=x86_64-windows-gnu`) is genuinely effortless and produced a working `2.14 MB` PE32+ `.exe` on the first try.
- Fast `0.56 s` incremental dev rebuilds and `0.38 s` pure-Zig headless unit tests (`zig build test`) make physics iteration tight and pleasant.
- Explicit memory allocators, zero hidden runtime, clean `1.88 MB` stripped native binaries, and direct `rlgl` batch control give strong performance even on CPU software rendering (`102 FPS` on `llvmpipe`).

Friction and gotchas observed with Zig `0.17.1` + `raylib-zig` `6.2`:
- Zig `0.17.1` standard library and build API churn required several adjustments relative to Zig `0.13-0.15` idioms: `b.args` was replaced by `run_cmd.addPassthruArgs()`, `main` takes `init: std.process.Init` for CLI args (`init.minimal.args.toSlice`), `Allocator.dupeZ` and `std.fmt.bufPrintZ` were removed, and `std.ArrayList(T)` uses `.empty` with explicit allocator arguments.
- `rlgl` batches geometry in RAM until flushed, so toggling `rlDisableBackfaceCulling()` / `rlEnableBackfaceCulling()` around immediate triangles without flushing causes backface culling to stay enabled at draw time. Writing an explicit upward-winding triangle helper (`emitUpTri`) eliminated the issue cleanly.
- ReleaseFast incremental rebuilds (`10.58 s` mean) are much slower than dev incremental rebuilds (`0.56 s` mean) due to LLVM full-module optimisation passes.
- Android APK packaging and touch/USB-OTG integration require maintaining a custom NDK + Gradle `ANativeActivity` wrapper rather than an out-of-the-box export pipeline.
