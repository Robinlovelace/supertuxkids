# Spike 1 Benchmark Report: `01-bloodlang`

- Engine / Stack: Standalone Blood `0.0.26` (`#9278c48e`, pure `caps: []` simulation) compiled to `wasm32-unknown-unknown --emit cdylib` (`skk.wasm`), paired with a thin zero-dependency HTML5 WebGL2 + Canvas2D + Web Gamepad API + Multi-Touch host (`web/`), native `blood test` verification, and an `android-arm64` `.so` smoke build (`dist/libskk.so`).
- Host: `wsp24` (Ubuntu 26.04.1 LTS, Intel Core i9-14900K, NVIDIA RTX 5060 Ti, Android NDK r27 `clang-18.0.1`, `wasi-sdk-35.0` `wasm-ld`, Python Playwright `1.62.0` + Chromium).
- Verification status: **PASS (8/8 acceptance criteria verified)**.

## Mandatory Benchmark Metrics

| Metric | Measured Result | Notes / Method |
| :--- | :--- | :--- |
| Cold compile time (dev) | `7.26 s` | Clean isolated `BLOOD_CACHE_DIR` + removed `.blood/`, `wasm32-unknown-unknown --dev --emit cdylib` (`167,532 B`) |
| Cold compile time (release) | `7.34 s` (WASM) / `6.51 s` (Android `.so`) | Clean isolated cache; `--release --emit cdylib` for `wasm32-unknown-unknown` and `android-arm64` |
| Incremental edit-rebuild time | `0.38 s` mean (`0.426`, `0.519`, `0.194 s`) | 1-line numeric constant edit in `src/kart.blood` -> `--release` WASM rebuild. `blood check`: `0.07 s` mean; native `blood test` (7 tests): `0.20 s` |
| Runtime FPS and frame-time (GPU) | `59.90 avg FPS`, `16.69 ms avg`, `16.80 ms p99` | 10 s steady-state @ `1280 x 720` (`599` frames, 60 Hz `rAF`), `ANGLE (NVIDIA GeForce RTX 5060 Ti, OpenGL ES 3.2)` |
| Runtime FPS and frame-time (Software) | `60.00 avg FPS`, `16.67 ms avg`, `16.80 ms p99` | 10 s steady-state @ `1280 x 720` (`600` frames, 60 Hz `rAF`), `ANGLE (SwiftShader Vulkan 1.3.0)`. Under heavy concurrent CPU contention during parallel swarm builds, SwiftShader dipped to `26.5-52.0 FPS` |
| Pure Blood WASM simulation cost | `1.21 us / tick` (`~829,000 ticks/s`) | 10,000 fixed 60 Hz steps + 48-float snapshot export in Node `26.2.0` (`12.06 ms` total) |
| Stripped binary / bundle size | `0.102 MB` total web+WASM (`107,208 B`); `0.046 MB` `skk.wasm` (`48,417 B`); `0.126 MB` `libskk.so` (`132,640 B`) | `skk.wasm` is already stripped (`wasm-strip` saves `0 B`). Zero external JS/WASM assets or deps |
| Code clarity and LOC | `2,401 LOC` app (`983` Blood + `1,418` web host) + `165 LOC` Blood tests; **0 external deps** | `tokei` counted `web/` (`1,367` JS + `17` HTML + `34` CSS) and `verify_playwright.py` (`194` Python), but lacks a `.blood` grammar; `.blood` non-blank/non-comment lines counted directly across 6 sim files + 1 test file |
| T12 USB-HID input viability | **Pass** (Web Gamepad API + Android touch; FFI-only on native desktop) | `navigator.getGamepads()` polls RadioMaster/Jumper T12 EdgeTX/OpenTX HID axes and standard gamepads directly; all 5 stages (calibration, invert, 6% deadzone, 30% cubic expo, dual-rate) run in pure Blood (`src/signal.blood`). Verified via virtual T12 harness in both native `blood test` and Playwright. Multi-touch twin-stick Pointer Events wired simultaneously. Native Linux HID would use `extern service` against `linux/joystick.h` or SDL3 |
| Packaging viability: Linux | **Easy** | Runs directly in any browser/PWA, packages cleanly via Tauri v2 around the `105 KB` web bundle, or compiles natively (`linux-x64`) if bridged via C FFI to Raylib/SDL3. Native Blood `pkg/ui` is blocked locally by missing Clang 19 and `wgpu-native` v29 |
| Packaging viability: Windows | **Easy** | Browser/PWA or Tauri v2 `.msi`/`.exe` using built-in Edge WebView2 on CI `windows-latest`. Native Blood `windows-x64` is still marked experimental in `0.0.26` |
| Packaging viability: macOS | **Easy** | Browser/PWA or Tauri v2 universal `.app`/`.dmg` using WKWebView on CI `macos-latest`. Native `macos-arm64` is officially supported by Blood `0.0.26` |
| Packaging viability: Android | **Easy** (`.so` verified locally) | Verified `blood build --release --emit cdylib --target android-arm64` produces a `132,640 B` stripped ARM64 Android 28 `libskk.so` (bindable via Blood `pkg/jni`), and the `105 KB` WebGL2 + multi-touch + Web Gamepad WASM app wraps cleanly in Capacitor Android using the local Android SDK/JDK 21 |
| Developer ergonomics | Fast checks, sharp diagnostics, pre-alpha rough edges | See detailed notes below |

## Acceptance Checklist Verification (8/8)

1. **Stationary overhead + 3 camera modes**: Launches directly into `Fixed Overhead` framing 100% of the Backyard Driveway Oval with zero blocking menus. Pressing `C` cycles `Fixed Overhead`, `Elevated Driver's Stand`, and `Chase Cam` (all camera eye/target/FOV maths live in `src/sim.blood`).
2. **Track, checkpoints, and soft borders**: Renders sunlit Backyard Driveway Oval (plus optional `F` toggle to C1-tangent Figure-8), green mowed lawn, alternating red/white 3D foam rails, checkered start/finish line, 4 ordered checkpoint gates with live green completion lamps, and timber driver's stand. Anti-cheat ordering blocks reverse-crossing exploits; soft borders rebound (`restitution = 0.35`, `0.75` tangential retention) with anti-pin yaw alignment and zero snagging.
3. **Expressive karts with orientation cues**: Player kart #1 (Crimson Red) and AI pace kart #2 (Sunshine Gold "Bumble") render with dynamic chassis roll/pitch, swivelling front wheels, bright white LED headlights with ground beams (boosted when `TOWARD - FLIP!`), glowing red brake/tail lights, and Blue (car-left) / Orange (car-right) curved ground turn arrows.
4. **Authentic car-relative Ackermann steering**: Uses `omega = -(v / L) * tan(delta)` in `(X=East, Y=North)` coordinates with `L = 1.4`, `delta_max = 34 deg`, `4.8 rad/s` servo slew, and `0.018` speed sensitivity. Unit tests and live Playwright runs confirm steering right moves screen-right when heading `AWAY` and screen-left when heading `TOWARD - FLIP!`.
5. **Live speed governor**: Keys `1`, `2`, `3`, `4` and `G` (plus clickable HUD pill) switch between `25%` (`4.5 u/s`), `45%` (`7.5 u/s` default), `70%` (`11.5 u/s`), and `100%` (`15.5 u/s`), immediately updating physics caps and HUD.
6. **Input stack + T12 signal conditioning**: Full keyboard (`WASD`/Arrows, `C`, `1-4`/`G`, `F`, `R`), Web Gamepad API (`navigator.getGamepads()` with EdgeTX/OpenTX T12 axis preset), simultaneous multi-touch twin-stick Pointer Events, and Blood-side 5-stage conditioning (calibration, invert, 6% deadzone, 30% expo, dual-rate).
7. **RC trainer HUD**: Crisp Canvas2D overlay with live dual-stick gimbal wells (left green/amber throttle, right Blue/Orange steering with raw-axis expo ghost ring), colour-coded orientation badge (`AWAY` / `SIDEWAYS` / `TOWARD - FLIP!`), speed `u/s`, governor pill, camera pill, lap, `CP x/4` pips, lap/best timer, input tag, and live FPS/ms.
8. **Automated verification and visual proof**: `blood test --engine native` passes `7/7` deterministic physics/input/AI tests in `0.20 s`, `blood lint` reports `0` findings, `verify_playwright.py` verifies live WASM execution + virtual T12 input + 10 s FPS and captures verified `1280 x 720` `screenshot.png`.

## Size and Source Breakdown

| File | Role | LOC (code) | Release Artifact Size |
| :--- | :--- | ---: | ---: |
| `package.blood` | Pure `caps: []` manifest (`skk_*` ABI) | 6 | - |
| `src/signal.blood` | 5-stage T12 RC signal conditioning | 66 | compiled into `skk.wasm` / `libskk.so` |
| `src/track.blood` | Oval & Figure-8 SDF walls + centreline sampler | 155 | compiled into `skk.wasm` / `libskk.so` |
| `src/kart.blood` | Ackermann steering, soft bumpers, checkpoints, AI | 325 | compiled into `skk.wasm` / `libskk.so` |
| `src/sim.blood` | `GameState`, 3 cameras, input priority, snapshot | 295 | compiled into `skk.wasm` / `libskk.so` |
| `src/wasm_abi.blood` | `@export("skk_*")` handle-based C/WASM ABI | 136 | `web/skk.wasm`: `48,417 B`; `dist/libskk.so`: `132,640 B` |
| `src/sim_tests.blood` | 7 deterministic native unit tests | 165 | test-only |
| `web/index.html` | Aspect-fitted dual-canvas shell | 51 | `1,368 B` |
| `web/renderer3d.js` | Zero-dep WebGL2 3D world, karts, lights, arcs | 739 | `33,334 B` |
| `web/hud.js` | Crisp Canvas2D telemetry & dual-stick gimbals | 331 | `12,076 B` |
| `web/main.js` | WASM loader, 60 Hz loop, KB/Gamepad/Multi-Touch | 297 | `12,013 B` |
| `verify_playwright.py` | Headless Playwright functional & 10 s FPS runner | 194 | test-only |

## Developer Ergonomics and Verified Gotchas

### What Worked Brilliantly
- **Sub-second feedback loop**: `blood check` (`74 ms`), `blood test --engine native` (`203 ms`), and incremental `--release` WASM rebuilds (`379 ms`) feel almost instantaneous.
- **High-signal diagnostics and linter**: `blood check --all-errors` and `blood lint` caught an untyped float array literal, an invalid callback mutation escape (`block_expand`), oversized `@derive(Copy)` structs (`> 64 B`), and boolean flag parameters with exact fixes on the first pass.
- **Tiny, zero-import WASM**: `skk.wasm` has `0` host imports (`Imports: []`), needs zero glue runtime beyond `blood_alloc`/`blood_free`, weighs `48 KB`, and steps the entire 2-kart physics + AI + camera simulation in `1.21 us`.
- **Clean capability isolation**: Keeping the entire simulation `caps: []` guarantees strict determinism across native Linux tests, browser WASM, and Android ARM64 `.so`.

### Concrete Gotchas Encountered
1. **`BLOOD_CPU=-mno-simd128` is target-specific**: Exporting `BLOOD_CPU=-mno-simd128` globally fixes WASM issue `#4424`, but breaks native `blood test --engine native` (`clang: error: unsupported option '-mno-simd128' for target 'x86_64-unknown-linux-gnu'`). Scope `BLOOD_CPU=-mno-simd128` strictly to `--target wasm32-unknown-unknown` invocations.
2. **Strict `umask 0022` / permissions**: Blood `0.0.26` refuses group-writable `BLOOD_CACHE_DIR` folders created under Ubuntu's default `umask 0002`. Always set `umask 0022` and `chmod -R go-w`.
3. **Stateful WASM exports with mutable output slices**: `std.hot.try_with_box` rejects closures capturing a `mut [f32]` caller slice (`block_expand`). Using `std.hot.try_box_take` -> write snapshot -> `std.hot.try_box_put` cleanly avoids copying `GameState` and passes `blood lint` with zero warnings.
4. **No built-in 3D engine in standalone Blood**: Unlike Godot, Bevy, or Raylib, standalone Blood required writing a `~1,418 LOC` custom WebGL2 + Canvas2D JS host (`web/`). The split works remarkably cleanly for a deterministic simulation core, though scaling to richer 3D tracks, audio, and UI means either growing the custom JS/WebGPU host or pairing Blood's WASM/`.so` core with a higher-level host shell.
5. **Pre-alpha tooling gaps**: `tokei` does not yet recognise `.blood` files, doc comments (`///`) cannot have blank lines before `@export`, and Blood `0.0.26` carries no pre-1.0 backwards-compatibility guarantee.
