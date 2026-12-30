# Spike 3 Benchmark Report: Rust `1.100.0` + Bevy `0.20.1` (`03-rust-bevy`)

Measured on host `wsp24` (Ubuntu 26.04.1 LTS, Intel Core i9-14900K, 123 GiB RAM, NVIDIA GeForce RTX 5060 Ti with driver `595.112.13`, Mesa `26.2.4`) on `2026-12-30` with `CARGO_BUILD_JOBS=8`.

## 1. Acceptance Checklist Verification (8/8 Pass)

1. **Stationary Overhead & 3-Mode Camera (`C`)**: Launches straight into `Fixed Overhead` framing 100% of the track and timber driver's stand with zero blocking menu wall. `C` cycles `Fixed Overhead` -> `Elevated Driver's Stand` -> `Chase Cam`.
2. **Backyard Driveway Oval, Checkpoints & Soft Borders**: Procedural smooth stadium asphalt ring (`40 x 26` arena footprint, `18.0` straights, `9.0` semicircle ends, `6.5` road width), mowed-stripe grass lawn, alternating red/white soft foam rails, checkered start/finish line + gantry, 4 ordered anti-cheat checkpoints with glowing status beacons, and timber south-edge driver's stand. Backing over start/finish or crossing out of order is rejected; perpendicular wall hits bounce and glide cleanly without sticking.
3. **Expressive Player + AI Pace Kart with Orientation Cues**: Cherry-red player kart + yellow/teal AI pace kart ("Pip") with turning Ackermann front wheels, cornering body roll and accel/brake pitch, bright emissive white LED headlights + ground beam (brightening when `TOWARD - FLIP!`), red tail/brake lights, and car-attached 3D Blue (car-left) and Orange (car-right) ground turn arrows.
4. **Car-Relative Ackermann Steering (`FixedUpdate` 60 Hz)**: Exact `omega = -(v / L) * tan(delta)` with `L = 1.4`, `delta_max = 34 deg`, `4.8 rad/s` servo slew, `0.018` speed factor, and reverse yaw inversion verified by unit tests and live driving.
5. **Live Speed Governor (`1/2/3/4` or `G`)**: Instant switch between `25% Turtle` (`4.5 u/s`), `45% Cruiser` (`7.5 u/s`, default), `70% Club` (`11.5 u/s`), and `100% Turbo` (`15.5 u/s`), updating physics caps and HUD live.
6. **Input Stack (Keyboard + Direct Linux `/dev/input/js*` USB-HID)**: Full `WASD`/Arrows + `C`/`1-4`/`G`/`R` plus non-blocking Linux kernel `/dev/input/js0..js7` polling via minimal libc FFI (`struct js_event`, zero `libudev-dev`/`gilrs` build deps) wired through the deterministic 5-stage T12 calibration, invert, 6% smooth deadzone, 30% cubic expo, and governor pipeline.
7. **Crisp Bevy UI RC Trainer HUD**: Top telemetry strip (lap, `CP x/4`, lap timer, best lap, colour-coded `AWAY` / `SIDEWAYS` / `TOWARD - FLIP!` badge, speed `u/s`, active governor, camera mode, live FPS/ms, HID source) + bottom dual-stick T12 gimbal wells (left green/amber throttle, right Blue/Orange steering).
8. **Automated Verification & Visual Proof**: `cargo test --release` passes 7/7 deterministic tests in `0.00 s`. `--smoke-test` runs cleanly under `xvfb-run -a` on both hardware NVIDIA Vulkan and software Mesa Lavapipe, logs 10-second steady-state frame statistics, and writes a verified `1280 x 720` PNG to `screenshot.png` (`CP 2/4`, `TOWARD - FLIP!`, active steering deflection, both karts, headlights, and Blue/Orange ground arrows visually verified).

## 2. Mandatory Benchmark Metrics

| Metric | Measured Result | Notes / Method |
| :--- | :--- | :--- |
| Cold compile time (dev) | **170.86 s** | Clean `rm -rf target`, `CARGO_BUILD_JOBS=8 cargo build` |
| Cold compile time (release) | **158.22 s** | Clean `rm -rf target`, `CARGO_BUILD_JOBS=8 cargo build --release` (`opt-level = 3`, `lto = "thin"`, `codegen-units = 1`, `strip = true`) |
| Incremental edit-rebuild time | **3.34 s** (mean of 3) | 1-line edit (`SERVO_SLEW_RATE` in `src/sim.rs`), dev builds: `3.46 s`, `3.10 s`, `3.47 s` |
| Runtime FPS & frame-time (NVIDIA Vulkan) | **59.98 avg FPS**, **16.672 ms avg**, **21.339 ms p99** | 10.00 s steady-state @ `1280 x 720` (`601` frames, `16.618 ms` p50, `19.179 ms` p95) on RTX 5060 Ti Vulkan (`595.112.13`) under `xvfb-run -a`; Xvfb X11 Vulkan swapchain enforces 60 Hz FIFO pacing even with `AutoNoVsync` |
| Runtime FPS & frame-time (Mesa Lavapipe CPU) | **16.13 avg FPS**, **61.988 ms avg**, **270.332 ms p99** | 10.04 s steady-state @ `1280 x 720` (`162` frames, `56.053 ms` p50, `80.287 ms` p95) using `VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json` (`llvmpipe LLVM 22.1.2`) under `xvfb-run -a` |
| Stripped release binary size | **69.22 MiB** (`72.58 MB`, `72,582,784` bytes) | `target/release/superkidskarts-bevy` (ELF 64-bit PIE, stripped; includes `wgpu`, PBR shaders, `default_font`, and LUTs) |
| Code clarity and LOC (`tokei src/`) | **2,799 LOC** (`2,570` app + `229` unit tests) | 5 Rust files (`scene.rs` 921, `hud.rs` 545, `sim.rs` 508 + 150 tests, `input_hid.rs` 331 + 79 tests, `main.rs` 265); **1 direct dep** (`bevy 0.20.1`), **515 transitive external crates** (`516` packages in `Cargo.lock`) |
| T12 USB-HID input viability | **Pass** | Direct `/dev/input/js*` non-blocking Linux kernel reader + hotplug rescan + EdgeTX T12 AETR auto-mapping + 5-stage pipeline (`cargo test` verified). `bevy_gilrs` works on Win/Mac/CI Linux once `libudev-dev` is present; Android supports `Touches` + `GameActivity` gamepad events |
| Packaging viability: Linux | **Verified** | Stripped x86_64 binary runs locally with only 6 system libs (`libc`, `libm`, `libgcc_s`, `libwayland-client`, `libffi`, `ld-linux`; Vulkan & X11 `dlopen`'d). Full audio + `gilrs` re-enable on CI `ubuntu-latest` with `libasound2-dev libudev-dev` for `.deb`/`AppImage`/`Flatpak` |
| Packaging viability: Windows | **Easy** | Native DX12/Vulkan `.exe`/`.msi` on GitHub Actions `windows-latest` (or local unsigned cross-build via `cargo-xwin`/`cargo-zigbuild`) |
| Packaging viability: macOS | **Easy** | Native Metal universal `.app`/`.dmg` on GitHub Actions `macos-latest` |
| Packaging viability: Android | **Partial / Moderate** | `cargo check --target aarch64-linux-android --features bevy/android-game-activity` **PASSED in 16.00 s** locally using NDK 27 (`aarch64-linux-android34-clang`). Full APK requires switching binary entrypoint to `#[bevy_main]` `cdylib`, packaging via `cargo-ndk`/`xbuild` + Gradle `GameActivity` template, and adding on-screen `Touches` twin-stick controls |
| Developer ergonomics | **Mixed (High quality, slow cold builds)** | Strong type safety, clean ECS separation, and built-in PBR shadows + `Screenshot::primary_window()`. Offset by 2.6-2.9 min cold builds, 515 transitive crates, 72.6 MB binary size, verbose UI flexbox builder code, and Bevy `0.20` breaking API churn (`BorderRadius` inside `Node`, `FontSize::Px`, `DirectionalLight.shadow_maps_enabled`, `GlobalAmbientLight`, `MessageWriter<AppExit>`, `On<ScreenshotCaptured>`) |

## 3. Automated Test Summary

All 7 unit tests pass in `0.00 s` (`cargo test --release`):
- `sim::tests::ackermann_steering_equation_and_reverse_inversion`
- `sim::tests::orientation_flip_math_and_screen_direction`
- `sim::tests::checkpoint_anti_cheat_order_and_backing_rejection`
- `sim::tests::soft_borders_never_stick_on_perpendicular_impact`
- `sim::tests::governor_caps_speed_correctly`
- `input_hid::tests::five_stage_t12_pipeline_deadzone_expo_invert_and_governor`
- `input_hid::tests::virtual_t12_js_event_decoding_and_conditioning`

## 4. Android Cross-Compilation Verification Details

Verified locally with preinstalled `rustup` target `aarch64-linux-android` and Android NDK `27.0.12077973`:
- Without an Android activity feature (`default-features = false`), `android-activity 0.6.2` emits a clear compile-time error requesting either `game-activity` or `native-activity`.
- Enabling `--features bevy/android-game-activity` with `CC_aarch64_linux_android=$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android34-clang` passed full `cargo check --target aarch64-linux-android` in **16.00 s** with zero errors.
- To ship a playable Android APK/AAB:
  1. Add a `[lib]` target (`crate-type = ["cdylib"]`) with `#[bevy_main]` and `bevy/android-game-activity`.
  2. Compile `libsuperkidskarts_bevy.so` for `arm64-v8a` via `cargo ndk -t arm64-v8a build --release` (or `xbuild`).
  3. Wrap inside Bevy's official `mobile` Gradle `GameActivity` project using installed `ANDROID_HOME` (`android-34..36`) and JDK 21 (`./gradlew assembleRelease`).
  4. Wire Bevy's `Touches` resource to the twin-stick gimbal HUD wells for landscape multi-touch and keep Android `GameActivity` joystick axis events feeding the same 5-stage T12 conditioning pipeline.

## 5. Honest Assessment for SuperKidsKarts

Bevy `0.20.1` delivered crisp, toy-box-clean 3D PBR visuals with directional shadows, rock-solid fixed-step ECS simulation, smooth 60 Hz Vulkan presentation under headless Xvfb, clean built-in screenshot testing, and verified Rust `aarch64-linux-android` cross-checking. Its main costs compared to lighter engines (Odin/Zig + Raylib, Godot 4.8, or Bun + Three.js) are the **158-171 s** cold builds, **72.6 MB** stripped binary with **515** transitive crates, **16.1 FPS** CPU software Vulkan fallback under Lavapipe (whereas lighter OpenGL/WebGL spikes run faster in pure software CI), and heavier boilerplate for procedural UI and Android `GameActivity` Gradle wiring.
