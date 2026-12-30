# SuperKidsKarts - Spike 6 (Godot 4.8-stable + GDScript)

Code-first procedural 3D RC controller trainer spike built on Godot `4.8-stable` (`gl_compatibility` OpenGL3 renderer) and static-typed GDScript with zero external dependencies.

## Layout

- `project.godot` - Project settings (`1280 x 720`, fixed 60 Hz physics, `gl_compatibility` renderer, 2x MSAA, 1024 directional shadows).
- `export_presets.cfg` - Verified 4-platform export presets (`Linux`, `Windows Desktop`, `macOS`, `Android`).
- `scenes/main.tscn` - Minimal 6-line root scene attaching `scripts/main.gd`.
- `scripts/kart_sim.gd` - Pure deterministic 60 Hz Ackermann bicycle model, Backyard Oval stadium SDF soft foam borders, 4 ordered anti-cheat checkpoints, speed governors, and AI pace kart controller.
- `scripts/rc_input.gd` - 5-stage T12 RC signal conditioning pipeline (trim calibration, invert, 6% smooth deadzone, 30% cubic expo, dual-rate) plus native Godot USB HID joypad/T12, keyboard, and multi-touch polling.
- `scripts/track_builder.gd` - Procedural 3D Backyard Driveway Oval (`SurfaceTool` mowed lawn, asphalt road, kerbs, dashed line, checkered start/finish, 106 alternating red/white foam bumper blocks, 4 checkpoint beacon gates, timber driver's stand, blue garage bay, cones, and directional sunlight).
- `scripts/kart_visual.gd` - Procedural 3D toy-box RC karts with turning front wheels, spinning tyres, chassis roll/pitch, emissive white headlights + ground cones, red brake lights, and Blue (car-left) / Orange (car-right) ground turn arrows.
- `scripts/hud.gd` - `CanvasLayer` RC trainer HUD with telemetry cards, orientation badge (`AWAY` / `SIDEWAYS` / `TOWARD - FLIP!`), and custom-drawn dual-stick T12 gimbal visualisers with built-in Android multi-touch support.
- `scripts/main.gd` - Scene orchestrator, 3 camera modes, and `--smoke-test` automated verification + screenshot runner.
- `tests/run_tests.gd` - Headless CLI unit test suite (32 assertions).

## Controls

- `W/S` or `Up/Down`: Throttle and brake/reverse (or Left Stick Y / T12 Ch3).
- `A/D` or `Left/Right`: Car-relative steering, Blue = car-left, Orange = car-right (or Right Stick X / T12 Ch1).
- `1`, `2`, `3`, `4` or `G`: Speed governor stops (`25% / 45% / 70% / 100%`; also gamepad `LB/RB` or T12 Ch5 3-pos switch).
- `C`: Cycle camera (`Fixed Overhead` -> `Elevated Driver's Stand` -> `Chase Cam`; also gamepad `Y`).
- `R`: Reset karts and lap timer (also gamepad `Start/Back`).
- Touchscreens: Drag inside the bottom-left Throttle well and bottom-right Steering well simultaneously.

## Quick Commands

Set the pre-warmed Godot `4.8-stable` binary path:

```sh
export GODOT_BIN=/home/robin/.gemini/antigravity/scratch/tool-probes/godot-probe/Godot_v4.8-stable_linux.x86_64
```

Play interactively (OpenGL3 Compatibility renderer):

```sh
$GODOT_BIN --path spikes/06-godot-4 --rendering-driver opengl3
```

Run headless import (once on a clean checkout) and unit test suite (`32/32` assertions):

```sh
$GODOT_BIN --headless --path spikes/06-godot-4 --import
$GODOT_BIN --headless --path spikes/06-godot-4 --script res://tests/run_tests.gd
```

Run automated headless visual smoke test + 10 s FPS benchmark + `1280 x 720` PNG capture (`screenshot.png`):

```sh
xvfb-run -a -s "-screen 0 1280x720x24" \
  $GODOT_BIN --path spikes/06-godot-4 --rendering-driver opengl3 --audio-driver Dummy --resolution 1280x720 -- --smoke-test
```

See `BENCHMARK.md` for full measured metrics and 4-platform headless export instructions.
