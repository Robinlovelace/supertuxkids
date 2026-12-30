# SuperKidsKarts - Spike 2 (`02-orc-blood`)

ORC BLOOD (`0.3.0`, `TheOrcDev/orc-blood`) implementation of the SuperKidsKarts Spike Benchmark Specification in pure Blood (`0.0.26`, `caps: []`) using the `kit` 3D WebGPU engine.

## Features Implemented

- 3D Backyard Driveway Oval rendered from pure Blood procedural meshes (`game/meshes.blood`) with zero external `.glb` or audio assets: textured stone/asphalt road with white dashed centreline, green backyard lawn with manicured inner island, alternating red/white rounded foam bumper rails, painted checkered Start/Finish line with overhead gantry and 3D signs, 4 ordered anti-cheat checkpoint gates with pulsing gold/mint status beacons, orange training cones, perimeter wooden fence, procedural leafy trees (`kit.leaves_on`) and grass tufts (`kit.tuft`), plus a striped timber RC Driver's Stand landmark.
- Expressive 3D karts: Racing Red player kart and Royal Purple looping AI pace kart, both with sculpted wedge bodies, driver helmets with visors, rear wings, RC whip antennas, turning front wheels, glowing warm-white LED headlights (with ground light pool and extra glow during `TOWARD - FLIP!`), brake-boosted red tail lights, and car-attached Blue (car-left) / Orange (car-right) glowing curved turn arrows.
- Three live camera modes (`C` cycles): Fixed Overhead (70 deg downward pitch, default on launch with zero blocking menu), Elevated Driver's Stand (world-anchored rostrum with gentle target panning and zoom), and Chase Cam (smooth yaw-damped comparison view).
- Deterministic 60 Hz (`kit.STEP`) car-relative Ackermann bicycle physics (`omega = -(v / L) * tan(delta)`), speed-sensitive servo slewing (`4.8 rad/s`), ESC neutral drag braking (`7.0 u/s^2`), active braking (`16.0 u/s^2`), clean reverse gear yaw inversion, and SDF soft-bumper rails (`restitution = 0.35`, `0.75` impact tangential retention, gentle perpendicular yaw alignment so karts never snag).
- Four live speed governor stops (`1`, `2`, `3`, `4` or `G`): 25% Training Turtle (`4.5 u/s`), 45% Backyard Cruiser (`7.5 u/s`, default), 70% Club Racer (`11.5 u/s`), and 100% Turbo (`15.5 u/s`).
- Live `p.words` RC Trainer HUD: dual-stick T12 gimbal visualiser (left throttle vertical well, right Blue/Orange steering horizontal well with live cyan/white stick dots), colour-coded orientation badge (`AWAY`, `SIDEWAYS`, `TOWARD - FLIP!`), lap/checkpoint pips/timer, speed, active governor bar, camera mode, and fixed 60 Hz simulation cadence.
- Five-stage T12 analog signal conditioning module (`game/input.blood`: calibration normalisation, inversion, 6% smooth deadzone, 30% cubic expo, dual-rate cap) verified via native Blood unit tests alongside keyboard stick smoothing.

## Controls

| Key | Action |
| :--- | :--- |
| `W` / `ArrowUp` | Throttle forward |
| `S` / `ArrowDown` | Brake / Reverse |
| `A` / `ArrowLeft` | Steer car-left (Blue arrow) |
| `D` / `ArrowRight` | Steer car-right (Orange arrow) |
| `C` | Cycle camera (`Overhead` -> `Driver Stand` -> `Chase Cam`) |
| `1` / `2` / `3` / `4` | Select speed governor (`25%` / `45%` / `70%` / `100%`) |
| `G` | Cycle speed governor |
| `T` | Toggle car-attached Blue/Orange turn arrows |
| `R` | Quick reset kart and lap progress |
| `M` | Mute / unmute procedural Web Audio (built-in ORC BLOOD toggle) |

## File Layout

- `game/input.blood`: T12 5-stage analog signal conditioning, ratcheted throttle helper, governor stops, stick smoother.
- `game/physics.blood`: Shared benchmark constants, Ackermann bicycle physics, oval SDF soft-bumper corridor, anti-cheat checkpoint logic, orientation classifier, pure-pursuit autopilot.
- `game/meshes.blood`: Pure Blood procedural 3D meshes (oval road, foam bumper rail, cone, sculpted kart body, left/right curved turn arrows, leafy tree canopy, grass tuft).
- `game/draw.blood`: All 3 cameras, sunlit backyard scene, karts, and `p.words` RC trainer HUD.
- `game/game.blood`: `impl kit.Game for Play`, action bindings, procedural sound cues, deterministic telemetry, and `auto()` driver.
- `game/kart_tests.blood`: 7 native Blood unit tests (`orc check --tests`).
- `game/web.blood` and `engine/`: Unmodified ORC BLOOD 0.3.0 exports and vendored `kit`/`plain` packages.
- `plays/controls_and_anticheat.play`, `plays/two_laps.play`, `plays/cameras_showcase.play`: Deterministic double-run verification scripts.
- `screenshot.png`: Verified `1280 x 720` WebGPU render showing `TOWARD - FLIP!`, both karts, foam rails, driver's stand, and dual-stick HUD.
- `BENCHMARK.md`: Full measured metrics, Contract v1 limitations, and `navigator.getGamepads()` bridging plan.

## How to Run and Verify

Set environment isolation (pre-warmed local toolchain and NDK Clang 18):

```sh
umask 0022
export ORC_HOME=/home/robin/.gemini/antigravity/scratch/tool-probes/orc-home
export PATH="/home/robin/Android/Sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH"
NODE24=/home/robin/.nvm/versions/node/v24.11.1/bin/node
ORC="$NODE24 /home/robin/.gemini/antigravity/scratch/tool-probes/orc-blood/cli/orc.mjs"
```

Run checks, tests, deterministic plays, screenshot capture, and browser play from `spikes/02-orc-blood`:

```sh
# Fast type check + native Blood unit tests (7 tests)
$ORC check --tests

# Full verification (types, WASM build, procedural sounds, shaders, unit tests, 3 kept plays + 4 render checkpoints)
$ORC check

# Deterministic plays only (each runs twice to prove bit-exact determinism)
$ORC play plays/controls_and_anticheat.play plays/two_laps.play plays/cameras_showcase.play

# Render a 1280 x 720 headless WebGPU screenshot
$ORC see two_laps --at 10s --size 1280x720 --out screenshot.png

# Measure real GPU frame rate at 1280 x 720
$ORC speed two_laps --at 10s --level medium --size 1280x720

# Build standalone folder (publish/) or double-clickable single HTML file (publish.html)
# Note: use Node 24 LTS (or Bun 1.4.4); Node v26.2.0 hits a glibc double-free during orc publish.
$ORC publish --one-file

# Play live in a WebGPU browser (Chrome / Edge / Safari 26+)
$ORC open /home/robin/.gemini/antigravity/scratch/superkidskarts/spikes/02-orc-blood
```
