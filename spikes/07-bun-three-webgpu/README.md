# Spike 7: SuperKidsKarts RC Trainer (`07-bun-three-webgpu`)

Sunlit 3D Backyard Driveway Oval RC controller trainer built with Bun `1.4.4`, TypeScript, and Three.js `r188` (`WebGLRenderer` default with optional `?renderer=webgpu` `WebGPURenderer` upgrade).

![SuperKidsKarts Spike 7 Screenshot](screenshot.png)

## Module Layout

- `src/sim.ts` - Pure deterministic 60 Hz physics (`omega = (v / L) * tan(delta)`), stadium oval SDF, soft bouncy borders, 4 ordered anti-cheat checkpoints, 5-stage T12 RC signal conditioning pipeline, 4 speed governor stops, and pure-pursuit AI pace kart.
- `src/input.ts` - Keyboard controls, Web Gamepad API (`navigator.getGamepads()`) with RadioMaster/Jumper T12 EdgeTX/OpenTX auto-detection and Ch5 aux governor switch, plus multi-touch Pointer Events bound directly to the twin-stick gimbal wells.
- `src/scene.ts` - Three.js `r188` 3D Backyard Driveway Oval (mowed lawn, asphalt oval, 120 instanced red/white soft foam bumper rails, checkered Start/Finish, 4 colour-coded checkpoint gates, timber driver's stand, player + AI karts with turning front wheels, body roll, emissive headlights/tail lights, Blue/Orange ground turn arrows, and 3 camera modes).
- `src/hud.ts` - Live HTML5 Canvas dual-stick gimbal visualiser and RC telemetry bar (`AWAY` / `SIDEWAYS` / `TOWARD - FLIP!`, speed `u/s`, governor cap, camera mode, lap/CP progress, lap timer, FPS/ms).
- `src/main.ts` - Fixed 60 Hz accumulator loop, perf sampler, and verification bridge (`window.__superkidskarts`).
- `tests/sim.test.ts` - 14 deterministic `bun test` unit tests (446 assertions).
- `scripts/smoke_test.py` - Reproducible Playwright verification (keyboard, virtual T12 Gamepad API, full scripted lap, `1280 x 720` screenshot capture, and 10 s steady-state FPS benchmark).

## Controls

- `W` / `S` or `Up` / `Down`: Throttle and brake/reverse
- `A` / `D` or `Left` / `Right`: Car-relative steering (Blue = car left, Orange = car right)
- `1`, `2`, `3`, `4` or `G`: Switch speed governor (`25% / 45% / 70% / 100%`)
- `C`: Cycle camera (`Fixed Overhead` -> `Elevated Driver's Stand` -> `Chase Cam`)
- `R`: Reset karts and lap timer
- USB Gamepad / RadioMaster T12: Plug in over USB-C in USB Joystick (HID) mode (supports AETR T12 axes, Ch5 3-pos governor switch, and standard twin-stick gamepads)
- Touch / Pointer: Drag the left and right gimbal wells simultaneously

## Quick Commands

```sh
# Install dependencies (1 runtime dep: three)
bun install

# Typecheck (TypeScript 7 / bun check)
bun run typecheck

# Run deterministic unit tests
bun test

# Start local dev server (http://localhost:5173)
bun run dev
# Optional WebGPU renderer mode in a WebGPU-capable browser:
# http://localhost:5173/?renderer=webgpu

# Build minified, code-split production bundle into dist/
bun run build

# Run headless Playwright smoke test, virtual T12 test, 10s FPS benchmark, and screenshot capture
python3 scripts/smoke_test.py
```

## Packaging Recipes

See [BENCHMARK.md](BENCHMARK.md) for measured timings, exact byte sizes, hardware vs SwiftShader FPS numbers, and verified Capacitor Android (`9.2.1`) plus Tauri v2 (`2.13.1`) Linux/Windows/macOS build steps.
