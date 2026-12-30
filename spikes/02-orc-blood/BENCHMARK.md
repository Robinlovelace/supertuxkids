# Spike 2 Benchmark Report: ORC BLOOD (`02-orc-blood`)

Evaluation date: 2026-12-30 on host `wsp24` (Ubuntu 26.04.1 LTS, kernel `7.0.0-56-generic`, Intel Core i9-14900K, NVIDIA RTX 5060 Ti).
Stack: ORC BLOOD `0.3.0` (`TheOrcDev/orc-blood`, commit `f3a4570dbdce`) pinned to Blood `0.0.26` (`caps: []` pure Blood game compiled to `wasm32-unknown-unknown`) running on the built-in `kit` / `plain` 3D WebGPU engine.

## Functional Acceptance Checklist (8 / 8 Passed)

1. Stationary overhead/driver-stand camera: PASS. Launches straight into Fixed Overhead (`70 deg` downward pitch, `36.5 deg` FOV, zero menu wall). `C` cycles `Fixed Overhead` -> `Elevated Driver's Stand` -> `Chase Cam`.
2. Readable track, checkpoints, and soft borders: PASS. Pure Blood procedural Backyard Driveway Oval (`18 m` straights, `9 m` radius turns, `6.5 m` road width, stone/asphalt texture, dashed centreline, green lawn, alternating red/white rounded foam bumpers, checkered Start/Finish gantry, 4 ordered checkpoint gates, timber RC Driver's Stand). Anti-cheat checkpoint ordering and soft-bumper non-sticking verified via unit tests and deterministic `.play` scripts.
3. Expressive karts with orientation cues: PASS. Red player kart and Purple AI pace kart with sculpted bodies, driver helmets, rear wings, whip antennas, turning front wheels, glowing warm-white LED headlights (plus forward light pool), brake-boosted red tail lights, and car-attached Blue (car-left) / Orange (car-right) curved turn arrows.
4. Authentic car-relative Ackermann steering: PASS. Exact `omega = -(v / L) * tan(delta)` with `L = 1.4`, `delta_max = 34 deg`, `4.8 rad/s` servo slew, `0.018` speed-sensitive factor, and automatic reverse yaw inversion. Verified in `game/kart_tests.blood` (`AWAY` right steer moves `+X`; `TOWARD - FLIP!` right steer moves `-X`).
5. Live speed governor toggle: PASS. Keys `1/2/3/4` and `G` switch immediately across `25%` (`4.5 u/s`), `45%` (`7.5 u/s` default), `70%` (`11.5 u/s`), and `100%` (`15.5 u/s`), updating both physics caps and HUD readout/bar.
6. Input stack and T12 conditioning: PASS (with documented Contract v1 analog limitation). Full keyboard driving (`WASD` / Arrows, `C`, `1-4`/`G`, `T`, `R`) plus a complete 5-stage T12 analog signal conditioning pipeline (`game/input.blood`: asymmetric calibration, inversion, `6%` smooth deadzone, `30%` cubic expo, dual-rate cap, ratcheted throttle + reverse switch) verified by native Blood unit tests. Contract v1 exposes no native gamepad axes (details and Web Gamepad bridge path below).
7. RC trainer HUD: PASS. Resolution-independent `p.words` HUD showing live dual-stick T12 gimbal visualiser (left vertical throttle well, right Blue/Orange steering well with live cyan/white stick dots), colour-coded orientation badge (`AWAY`, `SIDEWAYS`, `TOWARD - FLIP!`), speed (`u/s`), governor mode + bar, camera mode, lap count, `CP x/4` pips, lap/best timer, and `60 Hz (16.7ms)` simulation cadence.
8. Automated verification and visual proof: PASS. Full `orc check` passes (`types`, `build`, `sounds`, `picture`, `4 render checkpoints`, `7/7 unit tests`, `3/3 deterministic double-run .play scripts` covering `28/28` assertions). Visually inspected `1280 x 720` WebGPU renders across Fixed Overhead (`screenshot.png`), Elevated Driver's Stand, Chase Cam, and close-up with zero `LOOK` warnings.

## Mandatory Benchmark Metrics

| Metric | Measured Result | Notes / Method |
| :--- | :--- | :--- |
| Cold compile time | `0.163 s` check (`8.37 s` cold pkg fetch); `0.873 s` WASM build+play; `6.520 s` `orc see`; `17.22 s` full `orc check`; `26.41 s` `orc publish` (folder); `36.22 s` `orc publish --one-file` | Project-clean (`rm -rf .orc .blood`) with warm `ORC_HOME` toolchain cache. True cold `ORC_HOME` package fetch measured at `8.37 s` in initial probe (`docs/ENGINE_CANDIDATES.md`). |
| Incremental edit-rebuild time | `0.368 s` `orc check --quick` (`0.418 / 0.379 / 0.306 s`); `0.892 s` `orc check --tests` (`0.902 / 1.025 / 0.748 s`); `6.637 s` release `game.wasm` + double replay (`6.638 / 6.877 / 6.397 s`) | Mean of 3 runs modifying `DRAG_BRAKE` in `game/physics.blood`. Type/test iteration is sub-second; full LLVM release WASM link (`--release`) takes ~6.6 s. |
| Runtime FPS and frame-time (`1280 x 720`) | **392.4 FPS** median (`336.9 / 392.4 / 516.1 FPS`), **2.55 ms** avg, **7.4 ms** p99, **0.6 ms** WASM step+draw+words (`32%` CPU at 60 FPS) | Measured via `orc speed two_laps --at 10s --level medium --size 1280x720 --json` on hardware **NVIDIA RTX 5060 Ti** (`nvidia blackwell`, WebGPU, 147,417 triangles, 56 draws, 25 passes, SSAO + soft shadows + bloom). Note: `orc see` uses software WebGPU for visual QA only, not FPS. |
| Binary / bundle size | **1.84 MB** (`1,843,658 B`) `publish/` folder (`1.57 MB` / `1,566,361 B` first visit); **1.99 MB** (`1,994,137 B` Node 24 / `1,989,757 B` Bun) `publish.html` (`--one-file`) | Raw release `game.wasm` is `2,653,745 B` (`2.65 MB`), gzipping cleanly to `885,026 B` (`0.89 MB`). Zero external models or audio files; only `assets/engine/surfaces/leaves.glb` (`323,780 B`) is bundled in `--one-file`. |
| Code clarity and LOC | **1,753 LOC** authored (`1,633` app + `120` unit tests) across 6 files; **1,812 LOC** total incl. untouched `web.blood` (53) + `package.blood` (6); **0** external deps | `tokei` currently lacks a `.blood` grammar (returns 0 files), so exact non-blank, non-comment LOC was counted directly in Python. Uses only vendored `engine/` (`kit`, `plain`). |
| T12 USB-HID input viability | **Partial / Blocked in stock Contract v1** | Contract v1 (`cli/CONTRACT.md`) only passes a 24-bit digital `held: u32` bitmask + `look_x/y` + `point_x/y` + `wheel`. No gamepad API, no USB HID analog axes, and no multi-finger touch in stock `cli/web/main.js`. Pure Blood 5-stage T12 conditioning (`game/input.blood`) is ready and unit-tested, awaiting a Contract v2 or `publish/` JS bridge. |
| Packaging viability: Linux | **Partial (Browser WebGPU only)** | No native Linux runner ships yet. Runs via `orc publish` / `publish.html` in Chrome/Edge; Linux Chrome often requires enabling `chrome://flags` ("Unsafe WebGPU Support" and "Vulkan"). |
| Packaging viability: Windows | **Easy (Browser WebGPU) / Blocked (Native)** | Double-clickable `publish.html` (1.99 MB) or static HTTPS web bundle works cleanly in Chrome/Edge WebGPU. No native `.exe` runner ships yet. |
| Packaging viability: macOS | **Easy (Browser WebGPU) / Blocked (Native)** | Works in Chrome, Edge, and Safari 26+ via WebGPU web bundle or `publish.html`. No native `.app`/`.dmg` runner ships yet. |
| Packaging viability: Android | **Hard / Blocked for SuperKidsKarts** | Experimental Chrome Android WebGPU only. Stock runner explicitly drops multi-finger touch (`.touch()` binds only the primary finger to `Mouse0`), lacks USB-OTG Gamepad API polling, and has no native APK/AAB runner. |
| Developer ergonomics | **High for 3D look-dev & AI QA; early alpha tooling caveats** | See detailed notes below. |

### Exact Source LOC Breakdown

| File | Total Lines | Code LOC | Comments | Blank | Role |
| :--- | ---: | ---: | ---: | ---: | :--- |
| `game/input.blood` | 136 | 103 | 18 | 15 | T12 5-stage pipeline, governors, stick smoothing |
| `game/physics.blood` | 426 | 333 | 59 | 34 | Ackermann model, oval SDF bumpers, checkpoints, AI |
| `game/meshes.blood` | 368 | 301 | 37 | 30 | 8 procedural 3D meshes (`kit.Mesh`, `leaves_on`, `tuft`) |
| `game/draw.blood` | 857 | 724 | 78 | 55 | 3 cameras, backyard scene, karts, `p.words` HUD |
| `game/game.blood` | 203 | 172 | 13 | 18 | `impl kit.Game`, actions, procedural audio, `auto()` |
| `game/kart_tests.blood` | 165 | 120 | 25 | 20 | 7 native Blood unit tests |
| `game/web.blood` (stock) | 56 | 53 | 2 | 1 | Unmodified Contract v1 WASM exports |
| `game/package.blood` (stock) | 6 | 6 | 0 | 0 | Unmodified package manifest (`caps: []`) |
| **Total (authored)** | **2,155** | **1,753** | **230** | **172** | **0 external dependencies** |

### Publish Bundle Breakdown (`publish/` and `publish.html`)

- `publish/` folder (14 files, `1,843,658 B` total, `1,566,361 B` loaded on first visit):
  - `game.wasm` (gzip): `885,026 B` (from `2,653,745 B` raw WASM)
  - `assets/engine/surfaces/leaves.glb`: `323,780 B` (loaded for `kit.Stuff.Leaves` trees)
  - `assets/engine/surfaces/limestone.glb`: `343,440 B` (not fetched at startup, omitted from `--one-file`)
  - `letters.ttf`: `109,772 B`
  - `licences.html`: `64,370 B`
  - JS runner (`main.js`, `game.js`, `sound.js`, `host.js`, `play.js`, `words.js`, `index.html`, workers): `117,270 B`
- `publish.html` (`--one-file`, `1,994,137 B` under Node 24 / `1,989,757 B` under Bun): embeds gzipped `game.wasm` (`1,180,036 B` base64), `leaves.glb` (`431,708 B` base64), and `382,393 B` page/JS/font/licence overhead into one offline double-clickable file.

## Contract v1 Limitations for SuperKidsKarts

Inspecting `cli/CONTRACT.md`, `cli/web/main.js`, and `engine/plain/plain.blood` reveals five structural blockers for shipping SuperKidsKarts directly on stock ORC BLOOD `0.3.0`:

1. **No USB-HID / Gamepad analog axes**: `orc_step(h, held: u32, look_x, look_y, point_x, point_y, wheel)` only exposes 24 digital action bits (`held`), pointer/look floats, and mouse wheel. Real RadioMaster/Jumper T12 transmitters expose 4 primary analog gimbal axes + 4 aux channels (8 axes total).
2. **No multi-finger touch**: `main.js` tracks a single `finger` pointer (`another(e)` explicitly ignores secondary pointers when `.touch()` is set), preventing simultaneous twin-stick throttle + steering thumbs on Android tablets.
3. **No native desktop or Android runner**: Today ORC BLOOD runs strictly inside a WebGPU browser host. Native desktop (`wgpu`) and Android hosts speaking `CONTRACT.md` are planned upstream but do not ship yet. Wrapping `publish/` in Capacitor or Tauri v2 would still require WebGPU support on target Android WebViews and Linux WebKitGTK (where WebGPU is unavailable or experimental).
4. **Single-player architecture (no LAN/multiplayer or saves)**: Pure `caps: []` WASM has zero networking (`UDP`/`WebSocket`) or local persistence for calibration profiles and tutorial star progress.
5. **No wall-clock FPS inside `kit.Game`**: `orc_took(h, between, work)` is consumed internally by `plain.Painter` for adaptive resolution pacing (`kit.Pace`) and never exposed to `kit.Game` to guarantee bit-exact determinism. Live FPS/GPU time is only readable outside WASM via `window.orcTook` or `orc speed`.

### Bridging `navigator.getGamepads()` in a Custom `publish/` Wrapper

If SuperKidsKarts were hosted via a custom post-processed `publish/` bundle without waiting for upstream Contract v2, two bridge paths exist:

1. **Zero-ABI-change hack (works with unmodified `game.wasm`)**:
   - Declare `.mouse(.Point)` in `kit.about(...)`.
   - Patch `publish/main.js` inside `frame()` (right before `game.step(...)`) to poll `navigator.getGamepads()`, read T12 AETR axes (`gp.axes[2]` throttle, `gp.axes[0]` steering), and pass them into `point_x` (steer `[-1, 1]`) and `point_y` (throttle `[-1, 1]`) while mapping T12 switches (`SA/SB/SC` buttons or stepped aux axes) onto the `held` bits (`ACT_GOV1..4`, `ACT_CAM`, `ACT_RESET`).
   - Inside `game/game.blood`, read `i.now.point_x` / `i.now.point_y` directly into `condition_t12(...)` whenever non-zero, falling back to keyboard `i.axis(...)` otherwise.
   - Multi-touch on Android tablets can use the exact same `point_x`/`point_y` hijack by adding two virtual HTML touch gimbal wells in `publish/index.html` tracking independent `PointerEvent.pointerId` thumbs!
2. **Clean Contract v2 extension (recommended upstream path)**:
   - Add an optional WASM export `orc_axes(h: u64, axes: [f32])` (8 float channels) in `game/web.blood` and `cli/web/game.js`, called right before `orc_step` so `orc play` can also record and replay deterministic analog `.play` traces without repurposing pointer coordinates.

## Developer Ergonomics and Gotchas

### Strengths
- **Best-in-class 3D visuals per LOC**: `kit` + `plain` delivers directional soft shadows, half-res SSAO, linear PBR + bloom, procedural surface materials (`.Stone`, `.Grass`, `.Wood`, `.Leaves`, `.Cloth`), 3D depth-tested `p.sign` billboards, and procedural Web Audio synth out of the box with zero shader boilerplate.
- **Superb AI/CLI QA loop**: `orc check` validates types, WASM exports, audio clipping/clicks, shader compilation, native unit tests, and deterministic double-run `.play` scripts in one command. `orc see` even caught a 4.5-unit HUD text overflow (`LOOK`) automatically!
- **Fast inner loop and crisp compiler errors**: `0.37 s` incremental type check and `0.89 s` native unit tests. Blood 0.0.26 diagnostics pinpoint exact fixes cleanly (for example rejecting `@derive(Copy)` on a struct holding `str`).
- **Real GPU benchmarking built in**: `orc speed` launched headless WebGPU on the NVIDIA RTX 5060 Ti with zero extra setup and reported hardware FPS, p99, WASM frame work, and CPU share.

### Gotchas Encountered Locally
1. **Node `v26.2.0` crash in `orc publish`**: Running `orc publish` and `orc publish --one-file` under Node `v26.2.0` aborted with glibc `double free or corruption (!prev)` (`exit 134`). Running the exact same CLI under **Node `v24.11.1` LTS** or **Bun `1.4.4`** succeeded cleanly (`exit 0`, passing full smoke-open verification).
2. **`umask 0022` and `clang >= 16` required**: Ubuntu's default `umask 0002` creates group-writable cache dirs that Blood `0.0.26` rejects. Native unit tests (`orc check --tests`) require `clang >= 16` on `PATH` (satisfied locally via Android NDK 27 `clang-18`).
3. **`tokei` has no `.blood` parser**: Standard LOC tooling cannot parse `.blood` files yet.
4. **Slow incremental WASM release link (`~6.6 s`)**: While `orc check --quick` is `0.37 s`, every `orc play` / `orc see` triggers a full `--release` LLVM WASM link (`~6.6 s` incremental).
5. **Backface culling on procedural meshes**: `kit` enables strict CCW backface culling (`cull: 1`), so reversed quad winding on procedural meshes (caught visually on our first foam bumper render via `orc see`) renders inside-out until verified in screenshots.
