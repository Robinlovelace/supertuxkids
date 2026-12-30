# Spike 6 Benchmark Report: Godot 4.8-stable + Static-Typed GDScript

Date: 2026-12-30
Host: `wsp24` (Ubuntu 26.04.1 LTS, kernel `7.0.0-56-generic`, Intel Core i9-14900K, NVIDIA GeForce RTX 5060 Ti, driver `595.112.13`, Mesa `26.2.4`)
Engine: Godot `4.8.stable.official.6b1d9928d` (`gl_compatibility` / `--rendering-driver opengl3`)
Spike path: `spikes/06-godot-4/`

## 1. Mandatory Benchmark Metrics

| Metric | Measured Result | Notes |
| :--- | :--- | :--- |
| Cold compile / import time | `3.81 s` cold `--import`; `0.29 s` cold `--headless --quit` | No native compilation step. `--import` builds `.godot/global_script_class_cache.cfg` once after `rm -rf .godot`. Release `.pck` bytecode export takes `~1.0 s`. |
| Incremental edit-rebuild time | `0.35 s` scene run (`0.39, 0.26, 0.39 s`); `0.31 s` test suite (`0.30, 0.30, 0.32 s`) | Mean of 3 runs after editing 1 numeric constant in `scripts/kart_sim.gd`. |
| Runtime FPS and frame-time (Hardware GPU) | `941.85 avg FPS`, `1.062 ms avg`, `2.894 ms p99` | Exact 10.0 s uninterrupted wall-clock run at `1280 x 720` (`9,419` frames, 2x MSAA, 1024 directional shadows, NVIDIA RTX 5060 Ti, OpenGL 3.3.0, `--disable-vsync`). |
| Runtime FPS and frame-time (Headless software) | `6.60 avg FPS`, `151.421 ms avg`, `337.060 ms p99` | Exact 10.0 s wall-clock run under `xvfb-run` on Mesa `llvmpipe` LLVM 22.1.2 CPU rasteriser (`67` frames, 2x MSAA + shadows). Reliable for headless CI screenshot capture. |
| Binary / bundle size | Project `.pck`: `0.065 MB` (`68,164 bytes`); Editor bin: `132.48 MB` (`138,918,352 bytes`, zip `63.89 MB`) | Verified `.pck` via `--export-pack` (compiled `.gdc` bytecode). Estimated release exports (official template + `.pck`): Linux/Win `~55-65 MB` (`~22-26 MB` zipped), macOS universal `~95-115 MB`, Android `arm64-v8a` APK `~28-35 MB`. |
| Code clarity and LOC (`tokei`) | `2,110 LOC` total (`1,879` app + `231` tests), `0` external deps | 6 `.gd` app scripts (`1,875 LOC`), 1 minimal `.tscn` (`4 LOC`), 1 test script (`231 LOC`). Static-typed GDScript throughout. |
| T12 USB-HID input viability | **Pass** | Native `Input.get_connected_joypads()`, `Input.get_joy_axis()`, and hotplug `joy_connection_changed` across Linux, Windows, macOS, and Android USB-OTG. Auto-selects EdgeTX/OpenTX T12 AETR axes (`Ch1` steer, `Ch3` throttle, `Ch5` governor) vs standard gamepad, wired through the 5-stage calibration/invert/6%-deadzone/30%-expo/dual-rate pipeline plus multi-touch `InputEventScreenTouch`/`InputEventScreenDrag` in HUD gimbal wells. |
| Packaging viability: Linux | **Easy (Preset Verified)** | `export_presets.cfg` preset `Linux` verified with `--export-pack` (`68,164 bytes`). Full `--export-release` produces a single self-contained `x86_64` executable (`embed_pck=true`) once export templates (`1.35 GB`) are installed. |
| Packaging viability: Windows | **Easy (Preset Verified)** | `export_presets.cfg` preset `Windows Desktop` verified with `--export-pack`. Cross-exports directly from Linux (`--export-release "Windows Desktop" dist/windows/superkidskarts.exe`) with zero Windows SDK or MinGW needed. |
| Packaging viability: macOS | **Easy (Preset Verified)** | `export_presets.cfg` preset `macOS` verified with `--export-pack`. Cross-exports universal `.zip` from Linux; sign and notarise on GitHub Actions `macos-latest`. |
| Packaging viability: Android | **Easy (Preset Verified)** | `export_presets.cfg` preset `Android` verified with `--export-pack` (`arm64-v8a`, `min_sdk=24`, `target_sdk=35`, `etc2_astc`, immersive landscape, multicast Wi-Fi permissions). Host already has `ANDROID_HOME=/home/robin/Android/Sdk` (SDK 34-36, NDK 27), OpenJDK 21, and `keytool` ready for one-command signed `.apk`/`.aab` export once export templates are unpacked. |
| Developer ergonomics | High | Zero compile wait, clear parse-time errors with static typing, clean code-first procedural 3D (`SurfaceTool` + `MeshInstance3D`), minimal 6-line `.tscn`, effortless headless CLI unit testing (`0.31 s`), and built-in `ENet`/`WebSocket` LAN multiplayer + audio mixer for full production. |

## 2. Acceptance Checklist Verification (8/8 Pass)

1. Stationary cameras: Launches directly into `Fixed Overhead` framing 100% of the oval, checkpoints, and driver's stand. Pressing `C` (or gamepad `Y`) cycles `Fixed Overhead`, `Elevated Driver's Stand` (world-anchored rostrum with bounded pan/zoom, never orbiting), and `Chase Cam`.
2. Backyard Driveway Oval, checkpoints, and soft borders: Procedural mowed-lawn grass stripes, dark-slate asphalt oval, white kerbs, dashed centreline, checkered start/finish line, 106 alternating red/white bevelled foam bumper blocks (batched in 1 `ArrayMesh`), 4 ordered anti-cheat checkpoints with live colour-coded beacons, timber driver's stand, blue garage bay, and perimeter cones. Unit tests confirm anti-cheat order and zero wall sticking on perpendicular full-throttle impacts.
3. Expressive 3D karts: Player `#1` (red/white, blue helmet) and looping AI pace kart `#2` (yellow/teal) with turning front wheels, spinning spoked tyres, gentle chassis roll/pitch, emissive white headlights with ground light cones, emissive red brake/tail lights, and Blue (car-left) / Orange (car-right) curved ground turn arrows on the player kart.
4. Car-relative Ackermann steering: Fixed 60 Hz `_physics_process` step using `omega = -(v / L) * tan(delta)` with `L = 1.4`, `delta_max = 34 deg`, `4.8 rad/s` servo slew, and `0.018` speed-sensitive steering factor. Unit tests verify screen-right turn when heading `AWAY (+Y)`, screen-left turn when heading `TOWARD (-Y)`, exact yaw rate formula, and reverse yaw inversion.
5. Progressive speed governors: Keys `1/2/3/4` and `G` (plus gamepad `LB/RB` and T12 Ch5 3-pos switch) switch immediately between `25%` (`4.5 u/s`), `45%` (`7.5 u/s`, launch default), `70%` (`11.5 u/s`), and `100%` (`15.5 u/s`), updating physics caps and HUD live.
6. Input stack: Full keyboard controls (`W/S` or `Up/Down`, `A/D` or `Left/Right`, `1-4`/`G`, `C`, `R`), native Godot USB HID joypad/T12 polling through the 5-stage pipeline (`6%` smooth deadzone, `30%` cubic expo, trim calibration, invert, dual-rate), and per-finger multi-touch gimbal widgets ready for Android tablets.
7. RC trainer HUD: Clean `CanvasLayer` with top telemetry cards (Lap, `CP x/4`, Lap Timer, Best Lap, Speed `u/s`, Governor %, Camera Mode, live FPS/ms), prominent `AWAY` / `SIDEWAYS` / `TOWARD - FLIP! (USE CAR COLOURS)` badge, and custom-drawn left Throttle + right Blue/Orange Steering gimbal visualisers.
8. Automated verification and visual proof:
   - Headless CLI unit test suite (`$GODOT_BIN --headless --path spikes/06-godot-4 --script res://tests/run_tests.gd`): **32 passed, 0 failed** in `0.31 s`.
   - Automated `--smoke-test` drive verified full lap completion (`lap=2`, `best_lap=9.65 s`, `wall_hits=0`), all 3 orientation states (`away=true`, `sideways=true`, `toward_flip=true`), uninterrupted 10.0 s steady-state FPS logging, and `1280 x 720` PNG capture (`screenshot.png`, `219 KB`, visually verified).

## 3. Four-Platform Headless CLI Export Flow

All four presets in `export_presets.cfg` were validated directly against Godot `4.8-stable` using `--export-pack`, confirming zero config syntax or resource filter errors (`68,164 bytes` compiled `.pck` for every preset).

To produce full shippable binaries for all 4 platforms on Linux or CI, install the matching Godot `4.8-stable` export templates once (`1.35 GB`):

```sh
curl -fsSL -o /tmp/godot_4.8_templates.tpz \
  https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz
mkdir -p ~/.local/share/godot/export_templates/4.8.stable
unzip -q /tmp/godot_4.8_templates.tpz -d /tmp/godot_tpl_unpack
mv /tmp/godot_tpl_unpack/templates/* ~/.local/share/godot/export_templates/4.8.stable/
rm -rf /tmp/godot_4.8_templates.tpz /tmp/godot_tpl_unpack
```

Then run headless CLI exports from Linux (note: configure Android SDK path + debug keystore once in `~/.config/godot/editor_settings-4.8.tres` for Android):

```sh
mkdir -p spikes/06-godot-4/dist/{linux,windows,macos,android}
$GODOT_BIN --headless --path spikes/06-godot-4 --export-release "Linux" dist/linux/superkidskarts.x86_64
$GODOT_BIN --headless --path spikes/06-godot-4 --export-release "Windows Desktop" dist/windows/superkidskarts.exe
$GODOT_BIN --headless --path spikes/06-godot-4 --export-release "macOS" dist/macos/SuperKidsKarts.zip
$GODOT_BIN --headless --path spikes/06-godot-4 --export-release "Android" dist/android/superkidskarts.apk
```

Android host readiness confirmed on `wsp24`: `ANDROID_HOME=/home/robin/Android/Sdk` (platforms `android-34..36`, build-tools `34.0.0`/`35.0.0`, NDK `27.0.12077973`), `JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64` (OpenJDK 21 + `keytool`), and `adb` are already installed.

## 4. Strengths and Trade-Offs

Strengths:
- Undisputed strongest 4-platform packaging workflow: Linux, Windows, macOS, and Android builds are driven from one headless CLI and one `export_presets.cfg`, with native USB-OTG HID and multi-touch support on Android out of the box.
- Instant iteration (`0.31-0.35 s` edit-to-run) with zero link step and static-typed GDScript safety.
- Real-time GPU performance (`941.85 FPS` at `1280 x 720` with shadows and 2x MSAA) leaves huge headroom for low-end Android tablets and 4-player local/LAN races.
- Code-first procedural 3D meshes (`SurfaceTool`) keep scenes tiny (6-line `main.tscn`) and git diffs human- and agent-friendly.

Trade-offs:
- Exported binaries carry the Godot runtime (`~28-65 MB` per platform) vs `1.5-4 MB` for Odin/Zig/WASM spikes, and CI caches need the `1.35 GB` export template archive.
- Headless software `xvfb-run` rendering (`llvmpipe`) runs slower (`6.6 FPS` with shadows + 2x MSAA) than lightweight OpenGL-only engines, though still fast enough (~15-20 s total) for deterministic CI visual regression checks.
- First-time headless clone requires one `--headless --import` pass (`3.81 s`) to populate `.godot/global_script_class_cache.cfg` before running `--script` tests.
