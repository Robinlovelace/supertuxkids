# Spike 3: Rust `1.100.0` + Bevy `0.20.1` (`03-rust-bevy`)

Minimum playable 3D RC-kart trainer slice implementing all 8 items of the SuperKidsKarts Spike Benchmark Specification in Rust `1.100.0` and Bevy `0.20.1` (`wgpu` Vulkan 3D ECS).

## Features Implemented

- **3D Backyard Driveway Oval** (`src/scene.rs`): procedural smooth stadium asphalt ring (`40 x 26` arena footprint, `18.0` straight length, `9.0` semicircle ends, `6.5` road width), mowed-stripe backyard lawn, alternating red/white soft foam bumper rails, checkered start/finish line + gantry, 4 ordered anti-cheat checkpoint gates with live status beacons (gold = next, emerald green = cleared), timber south-edge RC driver's stand deck with railing and stairs, and directional sunlight with shadows.
- **Expressive Karts and Orientation Cues** (`src/scene.rs`): cherry-red player kart + looping yellow/teal AI pace kart ("Pip") with turning Ackermann front wheels, cornering chassis roll and accel/brake pitch, bright emissive white LED headlights + ground beam (brightening when heading `TOWARD - FLIP!`), emissive red tail/brake lights, and car-attached 3D Blue (car-left) / Orange (car-right) ground turn arrows.
- **Fixed 60 Hz Ackermann Physics & Soft Borders** (`src/sim.rs`): `FixedUpdate` at 60 Hz (`dt = 1/60 s`, clamped frame delta `<= 0.05 s`), car-relative Ackermann yaw integration (`omega = -(v / L) * tan(delta)`), servo slew (`4.8 rad/s`), speed-sensitive steering (`0.018`), ESC drag/active brake + smooth reverse transition, and analytical C1 stadium soft borders (`restitution = 0.35`, `0.75` tangential impact retention, perpendicular tangent alignment nudge with zero wall sticking).
- **3 Camera Modes (`C`) & 4 Speed Governors (`1/2/3/4` or `G`)**: launches directly into `Fixed Overhead`, cycles cleanly through `Elevated Driver's Stand` and `Chase Cam`; instant switching between `25% Turtle` (`4.5 u/s`), `45% Cruiser` (`7.5 u/s`, default), `70% Club` (`11.5 u/s`), and `100% Turbo` (`15.5 u/s`), plus `R` quick reset.
- **Direct Linux `/dev/input/js*` USB-HID Polling + 5-Stage T12 Pipeline** (`src/input_hid.rs`): pure Rust with minimal libc FFI (`open`/`read`/`close`/`ioctl`) against `/usr/include/linux/joystick.h` (`struct js_event`) — zero `libudev-dev`, `libasound2-dev`, or `gilrs` build dependencies required locally. Auto-detects RadioMaster / Jumper T12 EdgeTX/OpenTX AETR channel order and runs every axis through calibration normalisation -> inversion -> 6% smooth deadzone -> 30% cubic RC expo -> governor/dual-rate cap.
- **Crisp Bevy UI RC Trainer HUD** (`src/hud.rs`): live top telemetry bar (lap, `CP x/4`, lap timer, best lap, colour-coded `AWAY` / `SIDEWAYS` / `TOWARD - FLIP!` badge, speed `u/s`, active governor, camera mode, live FPS/ms, HID source) and bottom dual-stick T12 gimbal wells (left green/amber throttle, right Blue/Orange steering).

## Local Build Feature Note

This Linux host lacks `libasound2-dev` and `libudev-dev`, so `Cargo.toml` sets `default-features = false` on `bevy 0.20.1` and enables explicit 3D PBR, UI, X11, Wayland, `default_font`, `multi_threaded`, and `png` features while omitting `bevy_audio` (`alsa-sys`) and `bevy_gilrs` (`libudev-sys`). Full `bevy_audio` and `bevy_gilrs` re-enable cleanly once `libasound2-dev` and `libudev-dev` are installed (or on Windows, macOS, and CI `ubuntu-latest`).

## Controls

- `W` / `S` or `Up` / `Down`: Throttle / Brake & Reverse
- `A` / `D` or `Left` / `Right`: Car-relative steering (Blue = Car Left, Orange = Car Right)
- `1` / `2` / `3` / `4` or `G`: Switch Speed Governor (`25% / 45% / 70% / 100%`)
- `C`: Cycle Camera (`Fixed Overhead` -> `Elevated Driver's Stand` -> `Chase Cam`)
- `R`: Quick reset to start grid
- USB-HID Joystick / T12 Transmitter: automatic hotplug polling on `/dev/input/js0..js7`

## Building, Testing, and Headless Smoke Verification

```bash
export CARGO_BUILD_JOBS=8

# Run deterministic unit tests (Ackermann, orientation flip, anti-cheat CPs, soft borders, T12 pipeline)
cargo test

# Run release binary interactively
cargo run --release

# Headless 10-second steady-state FPS benchmark + 1280x720 screenshot capture
env -u WAYLAND_DISPLAY WINIT_UNIX_BACKEND=x11 xvfb-run -a -s "-screen 0 1280x720x24" \
  ./target/release/superkidskarts-bevy --smoke-test --duration 10.0 --screenshot screenshot.png

# Software Vulkan fallback (Mesa Lavapipe)
env -u WAYLAND_DISPLAY WINIT_UNIX_BACKEND=x11 VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
  xvfb-run -a -s "-screen 0 1280x720x24" \
  ./target/release/superkidskarts-bevy --smoke-test --duration 10.0 --screenshot screenshot.png
```

## Module Layout

- `src/main.rs` - CLI args (`--smoke-test`, `--duration`, `--screenshot`), Bevy app setup, 60 Hz `FixedUpdate` + `Update` scheduling, input aggregation, smoke-test runner
- `src/sim.rs` - Pure deterministic 2D Ackermann bicycle physics, C1 oval soft borders, 4-CP anti-cheat tracker, orientation-flip classifier, AI pursuit controller, and unit tests
- `src/input_hid.rs` - Direct Linux `/dev/input/js*` non-blocking HID reader, 5-stage T12 signal conditioning pipeline, and virtual T12 unit tests
- `src/scene.rs` - Procedural 3D track & kart meshes, PBR materials, 3D turn arrows, lighting, and 3-mode camera rig
- `src/hud.rs` - Bevy UI top telemetry bar and dual-stick T12 gimbal visualiser
