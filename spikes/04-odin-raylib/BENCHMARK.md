# Spike 4 Benchmark Report: Odin + Raylib (`04-odin-raylib`)

Measured on 2026-12-30 on host `wsp24` (Ubuntu 26.04.1 LTS, kernel `7.0.0-56-generic`, Intel Core i9-14900K, 123 GiB RAM, NVIDIA GeForce RTX 5060 Ti).

Toolchain:
- Compiler: Odin `dev-2026-12-nightly:0cb00f8` (`dev-2026-12a`)
- Renderer and input library: bundled `vendor:raylib` `6.2` (statically linked `libraylib.a`, OpenGL 3.3 + `rlgl` + GLFW + `miniaudio`)
- Linker: Android NDK 27 `clang-18.0.1` (`lld`) on `PATH`, zero extra Linux `-dev` packages required

## 1. Mandatory Benchmark Metrics

| Metric | Measured Result | Notes |
| :--- | :--- | :--- |
| Cold compile time (dev) | `0.68 s` | Clean `rm -rf build` then `odin build src -out:build/superkidskarts-dev` |
| Cold compile time (release `-o:speed`) | `6.01 s` | Clean `rm -rf build` then `odin build src -out:build/superkidskarts -o:speed` |
| Incremental 1-line edit-rebuild (dev) | `0.52 s` (mean of 3: `0.51`, `0.53`, `0.51 s`) | Edited `STEER_SLEW_RATE` in `src/sim.odin`. Odin compiles whole-package per build |
| Incremental 1-line edit-rebuild (release) | `4.91 s` (mean of 3: `5.40`, `4.18`, `5.14 s`) | Same 1-line edit with `-o:speed` LLVM optimisation |
| Runtime FPS and frame-time (Hardware GPU) | `1017.77` avg FPS, `0.983 ms` avg, `0.969 ms` p50, `2.071 ms` p99 (`8.202 ms` max) | 10.0 s steady-state @ `1280 x 720`, 4x MSAA, NVIDIA RTX 5060 Ti (`OpenGL 3.3.0`, 10,178 frames) |
| Runtime FPS and frame-time (Headless CPU) | `54.79` avg FPS, `18.250 ms` avg, `15.600 ms` p50, `47.954 ms` p99 (`59.703 ms` max) | 10.0 s steady-state @ `1280 x 720`, 4x MSAA, `xvfb-run` Mesa `llvmpipe` (`LLVM 22.1.2`, 548 frames) |
| Binary size (stripped release) | `1.58 MB` (`1.51 MiB`, `1,580,296` bytes) | Unstripped `-o:speed`: `1,780,432` bytes (`1.70 MiB`). Statically links `libraylib.a`, zero asset files |
| Code clarity and LOC (`tokei src`) | `1,937` code LOC across 8 Odin files (`0` external deps) | `1,795` app LOC + `142` unit test LOC (`173` comments, `292` blanks). Uses only `core:*` + bundled `vendor:raylib` |
| T12 USB-HID input viability | `Pass` | Native Raylib gamepad API + direct Linux `/dev/input/js*` non-blocking hotplug fallback + full 5-stage pipeline |
| Packaging viability: Linux | `Verified` | Native `x86_64` ELF links only `libX11`, `libm`, `libc` (`libGL` and `miniaudio` loaded via `dlopen`). Ready for tarball, `.deb`, or AppImage |
| Packaging viability: Windows | `Easy` | Official Odin Windows release bundles `vendor:raylib` Windows `.lib` files. Standard GitHub Actions `windows-latest` matrix produces standalone `.exe` (note: Linux Odin tarball leaves `vendor/raylib/windows/` empty, so cross-linking from Linux needs Windows `.lib` + MSVC/MinGW libs) |
| Packaging viability: macOS | `Easy` | Official Odin macOS release includes `vendor/raylib/macos/libraylib.a` (`4.8 MB`). Standard GitHub Actions `macos-latest` runner builds universal `.app` / `.dmg` |
| Packaging viability: Android | `Hard` | Odin supports `-target:linux_arm64 -subtarget:android -build-mode:shared` and Raylib supports `PLATFORM_ANDROID` (multi-touch + USB-OTG via `android_native_app_glue`), but no prebuilt Android `libraylib.a` ships in `vendor:raylib`. Requires compiling Raylib C sources with NDK 27 and maintaining a custom Gradle `NativeActivity` wrapper (or targeting `js_wasm32` + Emscripten + Capacitor) |
| Developer ergonomics | High for systems / code-first work | Fast `0.52 s` dev cycle, crisp compiler diagnostics, first-class matrix/vector types, clean built-in `odin test` runner (`0.25 ms` runtime with memory leak tracking). Manual 3D shader/mesh authoring takes more code than Godot or Three.js, though procedural primitives stay compact |

## 2. Code Breakdown (`tokei --files src`)

| File | Code LOC | Role |
| :--- | ---: | :--- |
| `src/render.odin` | `578` | GLSL 330 directional sun + hemisphere shader, procedural oval road mesh, foam bumpers, driver's stand, karts, turn arcs, 3 cameras |
| `src/sim.odin` | `487` | Shared constants, stadium corridor SDF, soft bouncy borders, 60 Hz Ackermann model, anti-cheat checkpoints, AI pace kart |
| `src/input.odin` | `244` | 5-stage T12 calibration/invert/6%-deadzone/30%-expo/governor pipeline, Raylib gamepad polling, keyboard, virtual T12 harness |
| `src/main.odin` | `236` | Fixed 60 Hz accumulator loop, CLI flags (`--smoke-test`, `--camera`, `--bench-seconds`), 10 s FPS bench, screenshot capture |
| `src/hud.odin` | `182` | Crisp TTF 2D RC Trainer HUD: dual-stick T12 gimbal visualiser, orientation badge, speed bar, lap/CP/FPS telemetry |
| `src/sim_test.odin` | `142` | 5 automated `odin test` suites covering orientation flip, checkpoints, soft borders, T12 pipeline, and governor speed caps |
| `src/joydev_linux.odin` | `64` | Direct Linux `/dev/input/js0..js3` non-blocking `js_event` reader (`#+build linux`) for raw 8-axis EdgeTX/OpenTX T12 sticks and switches |
| `src/joydev_other.odin` | `4` | Cross-platform no-op stub (`#+build !linux`) |
| **Total** | **`1,937`** | **8 files, 0 external packages** |

## 3. Acceptance Checklist Verification (8/8 Pass)

1. Stationary overhead/driver-stand camera: Launches directly into `Fixed Overhead` framing 100% of the oval and south timber driver's stand with no blocking menu. `C` cycles `Fixed Overhead`, `Driver's Stand`, and `Chase Cam` (all 3 visually verified).
2. Readable track, checkpoints, and soft borders: Sunlit dark charcoal asphalt oval, mowed-stripe grass, alternating red/white foam bumper rails, checkered start/finish line, and 4 ordered anti-cheat gates (East, North, West, Start/Finish). Backing over start/finish or skipping gates does not increment laps; nose-first wall hits deflect and glide cleanly with zero sticking.
3. Expressive karts with orientation cues: Red #1 player kart + Cyan/Lime #2 looping AI pace kart with turning front wheels, cornering body roll and pitch, bright white LED headlights with ground beams, glowing red brake/tail lights, and Blue (car-left) / Orange (car-right) ground turn arcs.
4. Authentic car-relative Ackermann steering: Fixed 60 Hz `omega = (v / L) * tan(delta)` with `L = 1.4`, `34 deg` max steer, `4.8 rad/s` servo slew, and `0.018` speed-sensitive limit. Verified both visually (`TOWARD - FLIP!` on the West curve) and via `test_ackermann_orientation_reversal`.
5. Live speed governor toggle: Keys `1`/`2`/`3`/`4` and `G` switch immediately across `25%` (`4.5 u/s`), `45%` (`7.5 u/s`, default), `70%` (`11.5 u/s`), and `100%` (`15.5 u/s`), updating physics caps and HUD pill.
6. Input stack: Full keyboard driving (`W/S`/`Up/Down`, `A/D`/`Left/Right`, `1-4`/`G`, `C`, `R`), native Raylib gamepad API (`IsGamepadAvailable`, `GetGamepadAxisMovement`), direct Linux `/dev/input/js*` non-blocking hotplug fallback (supporting T12 8-axis mode and Ch5 3-pos governor switch), and full 5-stage T12 signal conditioning (`6%` smooth deadzone, `30%` cubic expo, asymmetric calibration, inversion, dual-rate cap).
7. RC trainer HUD: Translucent dark HUD panels with live left-stick throttle gimbal box, right-stick steering gimbal box tinted Blue (L) / Orange (R), `AWAY` / `SIDEWAYS` / `TOWARD - FLIP!` status badge, speed in `u/s` with governor progress bar, camera mode, `LAP` / `CP x/4`, lap timer + best lap, and live FPS/ms readout.
8. Automated verification and visual proof: `odin test src` passes all 5 tests in `0.25 ms` with zero memory leaks (`Memory tracking` enabled). `--smoke-test` completes a full deterministic lap (`13.90 s`), verifies checkpoint ordering and orientation states, records 10 s steady-state FPS, and captures `screenshot.png` at `1280 x 720` (visually inspected).

## 4. Strengths, Risks, and Fit for SuperKidsKarts

Strengths:
- Fastest native compile-link-run loop among native 3D stacks (`0.52 s` dev rebuild, `1.58 MB` standalone stripped executable, `1,018 FPS` on desktop GPU, `55 FPS` even on headless software `llvmpipe`).
- Zero missing Linux `-dev` packages on this host because Odin bundles `vendor:raylib` `6.2` (`libraylib.a`) and Raylib dynamically loads OpenGL and `miniaudio`.
- First-class native USB HID story on desktop Linux: combining Raylib's gamepad API with 64 lines of direct `/dev/input/js*` POSIX code handles unmapped EdgeTX/OpenTX T12 transmitters with zero extra libraries.
- Built-in `odin test` runner with automatic leak tracking makes deterministic physics verification effortless (`0.25 ms` per run).

Risks and trade-offs:
- Android packaging is the main gap for SuperKidsKarts' 4-platform target: unlike Godot 4.8 or Capacitor/Three.js, shipping an Android `.apk`/`.aab` with multi-touch twin-stick UI and USB-OTG HID requires building Raylib C sources against NDK 27 and maintaining a custom Gradle `NativeActivity` project (plus Java/Kotlin glue for Android InputDevice axes if needed).
- Manual 3D authoring: lighting, shadows, particle effects, UI layout, and audio mixing must be hand-coded in GLSL/Odin rather than composed with higher-level PBR scene graphs, which adds work as the game grows to 3 tracks, 6 interactive lessons, and LAN multiplayer.
- Odin's `dev-*` monthly snapshots have occasional stdlib adjustments (for example `core:os` consolidation in `dev-2026-12a`), so pinning a toolchain version in CI is recommended.

## 5. Reproduction Commands

```sh
export PATH="/home/robin/Android/Sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/robin/.gemini/antigravity/scratch/tool-probes/odin-probe/odin-linux-amd64-nightly+2026-12-24:$PATH"
cd /home/robin/.gemini/antigravity/scratch/superkidskarts/spikes/04-odin-raylib

# Run deterministic unit tests
odin test src -out:build/sim_tests

# Build release binary
mkdir -p build
odin build src -out:build/superkidskarts -o:speed
strip build/superkidskarts

# Run automated smoke test + 10s steady-state benchmark + 1280x720 screenshot
xvfb-run -a -s "-screen 0 1280x720x24" ./build/superkidskarts --smoke-test --bench-seconds=10 --screenshot=screenshot.png

# Or run interactively on hardware GPU
./build/superkidskarts
```
