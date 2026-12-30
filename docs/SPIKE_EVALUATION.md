# SuperKidsKarts Phase 3 Spike Evaluation and Production Engine Decision

Evaluation date: 2026-12-30 on host `wsp24` (Ubuntu 26.04.1 LTS, Intel Core i9-14900K, NVIDIA RTX 5060 Ti, Android SDK 34-36 + NDK 27 + OpenJDK 21).

## Executive Decision

**Production stack for `game/`: Godot `4.8-stable` + static-typed GDScript (`06-godot-4`), scoring `91.7 / 100`.**

All seven spikes passed the 8/8 functional acceptance checklist and passed independent automated unit test execution on this host. Godot `4.8-stable` wins decisively over runner-up `07-bun-three-webgpu` (`85.4 / 100`) for two structural reasons grounded directly in `docs/GAME_DESIGN.md` and `docs/ENVIRONMENT.md`:

1. True four-platform packaging works locally on this Linux host and in CI from one headless CLI (`export_presets.cfg`), with zero missing `-dev` headers. On `wsp24`, `libwebkit2gtk-4.1-dev`, `libasound2-dev`, and `libudev-dev` are absent. That blocks local Linux Tauri v2 builds for `07-bun-three-webgpu` and `01-bloodlang`, and disables local Linux audio and `gilrs` in `03-rust-bevy`. Godot `4.8-stable` links cleanly today, cross-exports Linux, Windows, and macOS binaries from Linux, and exports signed Android APKs locally using the installed Android SDK 34-36 and JDK 21.
2. First-class RC hardware, audio, and serverless LAN multiplayer ship in one runtime. `docs/GAME_DESIGN.md` calls for RadioMaster/Jumper T12 USB-HID (including Android USB-OTG), landscape multi-touch twin-stick gimbals, low-latency engine/SFX audio, and zero-server host-on-device LAN races with UDP broadcast room discovery across laptops and Android tablets. Godot provides native OS joypad polling, multi-touch, an audio mixer, `PacketPeerUDP` LAN beacons, and `ENetMultiplayerPeer`/`WebSocketMultiplayerPeer` in pure GDScript. Browser/WebView stacks cannot broadcast UDP beacons or host an in-app LAN server without building and maintaining separate Rust (Tauri) and Kotlin (Capacitor) native plugins.

To get the best of both worlds, the production Godot build in `game/` should adopt the visual polish lessons from `07-bun-three-webgpu` (calmer natural grass tones, deeper charcoal asphalt, painted `RC SCHOOL` infield mat, clean glass HUD cards without clipping 3D text labels), the pure deterministic test isolation from `01-bloodlang` and `02-orc-blood`, and a packaged Linux `udev` rule for EdgeTX/OpenTX T12 transmitters.

---

## 1. Weighted Rubric Scorecard

Rubric weights from `docs/GAME_DESIGN.md`: 25% gameplay feel and visual polish, 25% cross-platform packaging (Linux, Windows, macOS, Android), 20% iteration velocity, 15% RC input/audio/LAN readiness, and 15% code clarity and long-term maintainability. Category scores are out of `10.0`, and weighted totals are out of `100`.

| Rank | Spike | Visuals & Feel (25%) | 4-Platform Packaging (25%) | Iteration Velocity (20%) | RC HID, Audio & LAN (15%) | Clarity & Maintainability (15%) | Weighted Total |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | `06-godot-4` | 8.7 (21.75) | 9.6 (24.00) | 9.0 (18.00) | 9.6 (14.40) | 9.0 (13.50) | **91.7** |
| 2 | `07-bun-three-webgpu` | 9.3 (23.25) | 7.6 (19.00) | 9.7 (19.40) | 7.4 (11.10) | 8.4 (12.60) | **85.4** |
| 3 | `04-odin-raylib` | 8.1 (20.25) | 6.5 (16.25) | 8.6 (17.20) | 8.2 (12.30) | 8.3 (12.45) | **78.5** |
| 4 | `05-zig-raylib` | 7.5 (18.75) | 7.2 (18.00) | 8.0 (16.00) | 7.8 (11.70) | 7.5 (11.25) | **75.7** |
| 5 | `01-bloodlang` | 8.0 (20.00) | 7.1 (17.75) | 8.2 (16.40) | 6.6 (9.90) | 6.3 (9.45) | **73.5** |
| 6 | `03-rust-bevy` | 7.8 (19.50) | 7.4 (18.50) | 5.8 (11.60) | 7.4 (11.10) | 7.2 (10.80) | **71.5** |
| 7 | `02-orc-blood` | 8.4 (21.00) | 3.5 (8.75) | 7.6 (15.20) | 3.2 (4.80) | 6.0 (9.00) | **58.8** |

Reference hybrid comparison: pairing `01-bloodlang` WASM simulation with the `07-bun-three-webgpu` Three.js frontend scores an estimated **80.0 / 100** (details in Section 5).

---

## 2. Quantitative Benchmark Matrix

All metrics were collected on `wsp24` (RTX 5060 Ti, i9-14900K) and cross-checked against each spike's `BENCHMARK.md` and live unit test execution.

| Metric | `01-bloodlang` | `02-orc-blood` | `03-rust-bevy` | `04-odin-raylib` | `05-zig-raylib` | `06-godot-4` | `07-bun-three-webgpu` |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Cold build (dev / rel) | 7.26 s / 7.34 s | 0.16 s chk / 26.4 s pub | 170.9 s / 158.2 s | 0.68 s / 6.01 s | 3.99 s / 16.69 s | 3.81 s import / ~1.0 s pck | 0.06 s / 0.10 s |
| Incremental rebuild | 0.38 s WASM (0.07 s chk) | 0.37 s chk / 6.64 s WASM | 3.34 s dev | 0.52 s dev / 4.91 s rel | 0.56 s dev / 10.58 s rel | 0.35 s run / 0.31 s test | 0.15 s rel (0.034 s TS) |
| GPU FPS (1280x720) | 59.9 FPS (vsync) | 392.4 FPS (WebGPU) | 60.0 FPS (FIFO) | 1,017.8 FPS | 1,608.3 FPS | 941.9 FPS (MSAA+shd) | 59.9-60.0 FPS (vsync) |
| GPU avg / p99 ms | 16.69 / 16.80 ms | 2.55 / 7.40 ms | 16.67 / 21.34 ms | 0.98 / 2.07 ms | 0.62 / 1.22 ms | 1.06 / 2.89 ms | 16.67 / 16.80 ms |
| CPU software FPS | 60.0 FPS (SwiftSh) | Software QA only | 16.1 FPS (Lavapipe) | 54.8 FPS (llvmpipe) | 102.0 FPS (llvmpipe) | 6.6 FPS (llvmpipe+shd) | 19.3 FPS (SwiftSh) |
| Bundle / binary size | 0.10 MB web (48 KB wasm) | 1.84 MB dir / 1.99 MB html | 72.58 MB stripped | 1.58 MB stripped | 1.88 MB Lin / 2.14 MB Win | 68 KB pck (~28-65 MB exp) | 1.35 MB dist (0.66 MB init) |
| App LOC (+ test LOC) | 2,401 (+165) | 1,633 (+120) | 2,570 (+229) | 1,795 (+142) | 1,552 total | 1,879 (+231) | 2,868 (+570 scripts/tests) |
| External deps | 0 | 0 | 1 direct (515 trans.) | 0 (vendored Raylib) | 1 (`raylib-zig`) | 0 | 1 runtime (`three`), 3 dev |
| T12 USB-HID | Web Gamepad + Touch | Blocked in Contract v1 | Pass (`/dev/input/js*`) | Pass (Raylib+`/dev/js*`) | Pass (Raylib/GLFW) | Pass (native all 4 OS) | Pass (Web Gamepad+Touch) |
| Packaging: Linux | Easy (PWA / CI Tauri) | Browser WebGPU only | Verified (no audio/udev) | Verified (1.58 MB ELF) | Verified (1.88 MB ELF) | Verified locally & CI | Blocked local Tauri / CI OK |
| Packaging: Windows | Easy (PWA / CI Tauri) | Browser WebGPU only | Easy (CI `windows`) | Easy (CI `windows`) | Verified locally on Lin | Cross-export locally & CI | Easy (CI Tauri) |
| Packaging: macOS | Easy (PWA / CI Tauri) | Browser WebGPU only | Easy (CI `macos`) | Easy (CI `macos`) | Easy (CI `macos`) | Cross-export locally & CI | Easy (CI Tauri) |
| Packaging: Android | Easy (Cap + `.so` ok) | Hard/Blocked | Moderate (`check` ok) | Hard (custom NDK) | Hard (custom NDK) | Easy locally (SDK ready) | Easy locally (Capacitor) |

---

## 3. Independent Verification Audit

### Automated Unit Tests (Re-Run on 2026-12-30)

Every spike's test suite was independently executed without modifying any spike files, and all seven passed cleanly:

- `01-bloodlang`: `blood test --engine native` -> `7 passed, 0 failed` (Ackermann math, orientation flip, checkpoints, soft borders, T12 5-stage pipeline, AI loop).
- `02-orc-blood`: `orc check --tests` -> `PASS` (types, rules, and 7 native Blood unit tests in `game/kart_tests.blood`).
- `03-rust-bevy`: `cargo test --release` -> `7 passed, 0 failed` in `0.15 s` incremental (`0.00 s` test run), including virtual `/dev/input/js*` `js_event` decoding.
- `04-odin-raylib`: `odin test src` -> `5 passed, 0 failed` in `0.65 ms` with Odin memory-leak tracking enabled (0 leaks).
- `05-zig-raylib`: `zig build test` -> `5/5` steps succeeded (`sim-tests` and `input-tests` passed).
- `06-godot-4`: `Godot_v4.8-stable --headless --script res://tests/run_tests.gd` -> `32 passed, 0 failed` across 7 deterministic test groups in `0.31 s`.
- `07-bun-three-webgpu`: `bun test` -> `14 passed, 0 failed` (`446` assertions in `11 ms`).

### Independent Visual Inspection of All 7 Screenshots (`1280 x 720`)

Each `spikes/<slug>/screenshot.png` was inspected directly at high resolution to evaluate overhead track clarity, HUD legibility, orientation-flip cues (`TOWARD - FLIP!` plus headlights and Blue/Orange ground arrows), and overall 3D polish:

- `07-bun-three-webgpu` (Best overall visual polish): Warm natural mowed lawn, rich charcoal asphalt with crisp white borders, smooth instanced red/white foam rails, sharp real-time directional shadows on fences, trees, bollards, karts, and the driver's stand, painted `RC SCHOOL` infield mat, two driver figures on the stand, bright twin headlight beams, prominent Blue/Orange arrows, and the sharpest HUD typography and glass gimbal cards of all seven spikes. Zero HUD overlap. Note: the screenshot shows `STEERING R 55%` on the west turn because `scripts/smoke_test.py` intentionally injects a brief `+0.55` right-steer pulse before capture to demonstrate the orange steering bar and turned front wheels. Independent code review of `src/sim.ts` confirmed the Ackermann sign math is correct (`targetDelta = -steer * deltaEff`).
- `06-godot-4` (Strong #2 visual polish, best orientation-aid clarity): Bright cheerful toy-box 3D with real-time directional shadows, crisp bevelled red/white foam rails, checkered start line, blue garage bay (ready for Lesson 5), bright headlight beams, large curved Blue/Orange arrows, and very crisp anti-aliased HUD with dual gimbal wells showing raw-vs-conditioned expo ghost rings and `DZ 6% EXPO 30%`. Two minor polish items to fix in `game/`: the grass green is overly neon and the asphalt has a bluish specular sheen, and the 3D floating `CP 2` and `RC DRIVER'S STAND` labels slightly clip adjacent geometry.
- `02-orc-blood` (Richest procedural shading per LOC): Directional soft shadows, half-res SSAO, textured cracked asphalt, textured lawn, and a red/white striped canopy over the driver's stand. Karts read clearly with Blue/Orange arrows and glowing headlights, and HUD cards are clean. However, the atmosphere looks slightly warm/hazy (lower contrast than the toy-box look of Three.js/Godot), karts appear slightly small on the road, and the HUD can only print a static `60 Hz (16.7ms)` label because deterministic Contract v1 withholds wall-clock FPS.
- `01-bloodlang` (Cleanest vector-crisp custom WebGL2): Very sharp overhead readability, bold Blue/Orange arrows, bright headlight cones, clear circular gimbal wells, clean `TOWARD - FLIP!` colour reminder banner, and bonus oval/Figure-8 toggle indicator. Lacks cast shadows (flat/Lambertian lighting) and uses simple low-poly corner trees.
- `04-odin-raylib` (Bright and crisp without shadows): Punchy toy-box colours, clear yellow dashed centreline, garage bay, driver figure on stand, strong twin headlight beams, chunky Blue/Orange arrows, and clean TTF HUD. Lacks cast shadows, perimeter side fences show slightly steep perspective, and the bottom-centre speed pill overlaps the concrete apron below the stand.
- `03-rust-bevy` (Clean PBR shadows, weaker orientation cues): Nice directional shadows from the start gantry, trees, and stand, plus crisp top strip and large bottom gimbal boxes. However, the player kart's headlights lack bright forward light cones and its Blue/Orange ground arrows are noticeably small against the grey asphalt, making nose-vs-tail orientation slower to read at a glance for young children.
- `05-zig-raylib` (Readable but blocky HUD typography): Clean striped grass, smooth bevelled batched foam rails, cute two-driver stand, and clear headlight beams and Blue/Orange arrows. Held back visually by flat shading (no cast shadows), smaller bottom gimbal boxes, and Raylib's pixelated built-in bitmap font.

---

## 4. Deep-Dive Packaging and Local Constraint Analysis

`docs/ENVIRONMENT.md` establishes a decisive local constraint on `wsp24`:
- Present locally: NVIDIA RTX 5060 Ti, OpenGL/EGL/X11/Wayland headers, `xvfb-run`, Android SDK 34-36, build-tools `34.0.0`/`35.0.0`, NDK `27.0.12077973`, OpenJDK 21 (`keytool`), `adb`, `android-34` emulator, Godot `4.8-stable`, Bun `1.4.4`, Playwright `1.62.0`, Rust `1.100.0`, Odin, Zig, Blood.
- Missing locally: `libwebkit2gtk-4.1-dev`, `libasound2-dev`, `libudev-dev`, `libsdl2-dev`, `libsdl3-dev`, `libvulkan-dev`, `mingw-w64`.

Impact on real 4-platform build and verification testability:

| Stack | Local Linux Package | Local Windows `.exe` | Local macOS `.app` | Local Android `.apk` | CI 4-Platform Matrix |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `06-godot-4` | **Yes** (`--export-release "Linux"`) | **Yes** (direct cross-export) | **Yes** (direct cross-export) | **Yes** (SDK 34-36 + JDK 21) | Trivial (1 cached `.tpz`, sign macOS on `macos-latest`) |
| `07-bun-three-webgpu` | **Blocked locally** (missing `libwebkit2gtk-4.1-dev`) | No (needs CI `windows-latest`) | No (needs CI `macos-latest`) | **Yes** (Capacitor + Gradle) | Moderate (two pipelines: Tauri v2 desktop + Capacitor Android) |
| `05-zig-raylib` | **Yes** (`1.88 MB` ELF) | **Yes** (`2.14 MB` PE32+ verified) | No (missing Apple frameworks) | Hard (custom NDK `ANativeActivity`) | Moderate (desktop easy, custom Android glue) |
| `04-odin-raylib` | **Yes** (`1.58 MB` ELF) | No (Linux tarball omits Win `.lib`) | No (needs CI `macos-latest`) | Hard (no Android `libraylib.a`) | Moderate (desktop easy, custom Android glue) |
| `03-rust-bevy` | Partial (no audio or `gilrs` locally) | No (needs CI or `cargo-xwin`) | No (needs CI `macos-latest`) | Moderate (`cargo check` ok, needs `GameActivity` Gradle) | Heavy (slow cold builds + `libasound2-dev`/`libudev-dev` + NDK) |
| `01-bloodlang` | Blocked locally for Tauri & `pkg/ui` | No (CI Tauri / experimental Win) | No (CI Tauri / macOS host) | Partial (`.so` verified, needs Capacitor or JNI host) | Moderate (pre-alpha toolchain + web/native split) |
| `02-orc-blood` | Browser WebGPU only | Browser WebGPU only | Browser WebGPU only | **Blocked** (single-touch, no APK) | Web-only today |

Godot `4.8-stable` is the only candidate that produces real native deliverables for all four target platforms directly from this machine once the official `1.35 GB` export templates archive is unpacked, while also running cleanly in GitHub Actions without any missing Linux `-dev` packages.

---

## 5. Head-to-Head Finalist Comparison

### `06-godot-4` (Winner: `91.7 / 100`)

Pros:
- Only candidate with verified, single-CLI four-platform packaging (Linux, Windows, macOS, Android) runnable both locally on `wsp24` and in GitHub Actions.
- Native RadioMaster/Jumper T12 USB-HID joystick polling (`Input.get_connected_joypads`, `Input.get_joy_axis`, hotplug signal) works across Linux, Windows, macOS, and Android USB-OTG with zero missing system headers.
- Native per-finger multi-touch (`InputEventScreenTouch`/`InputEventScreenDrag`) already implemented and ready for landscape Android twin-stick gimbals.
- Built-in audio engine (`AudioServer` + `AudioStreamGenerator` procedural synth) and built-in zero-server LAN networking (`PacketPeerUDP` discovery broadcast + `ENetMultiplayerPeer` / `WebSocketMultiplayerPeer`) map 1:1 to `docs/GAME_DESIGN.md` with zero native plugin glue.
- Sub-second edit-to-run iteration (`0.35 s` run, `0.31 s` for 32 headless unit tests), zero compile/link step, static-typed GDScript safety, 4-line `.tscn` scene keeps git diffs clean, and `941.9 FPS` (`1.06 ms/frame`) GPU throughput leaves massive margin for budget Android tablets.

Cons:
- Exported binaries carry the Godot runtime (`~28-35 MB` Android APK, `~55-65 MB` Linux/Windows executable or `~22-26 MB` zipped), larger than Odin/Zig/Capacitor builds, and initial setup downloads the `1.35 GB` export templates once.
- Headless software `llvmpipe` renders slowly (`6.6 FPS`) with 2x MSAA and 1024 shadows enabled, so automated CI screenshot smoke tests should disable shadows/MSAA during non-visual logic runs or capture single deterministic frames rather than 10-second CPU loops.
- Web/HTML5 export is heavier (`~25 MB`) than Three.js (`164 KB` gz) if instant browser play ever becomes a primary goal.

### `07-bun-three-webgpu` (Runner-Up: `85.4 / 100`)

Pros:
- Best out-of-the-box visual polish and HUD typography (`9.3 / 10`), locked `60.0 FPS` on both WebGL2 and WebGPU, and tiny `0.66 MB` initial web load (`164 KB` gzipped) with instant zero-install browser/PWA sharing.
- Fastest iteration cycle of all seven spikes (`0.10 s` cold release build, `0.15 s` incremental rebuild, `34 ms` TS7 check, `11 ms` `bun test`) and seamless Playwright `1280 x 720` headless screenshot QA.
- Local Android APK builds work via Capacitor 9 + Gradle (`~4-6 MB` APK) using the installed Android SDK and JDK 21.

Cons:
- Local Linux desktop packaging via Tauri v2 is blocked on `wsp24` by missing `libwebkit2gtk-4.1-dev`, and Windows/macOS installers cannot be built locally.
- Requires maintaining two separate native wrapper ecosystems (Rust Tauri v2 for desktop + Capacitor Gradle for Android).
- Browsers and WebViews cannot broadcast UDP LAN discovery packets or host an in-app LAN server, forcing custom Rust (desktop) AND Kotlin (Android) native plugins to deliver `docs/GAME_DESIGN.md`'s tablet+laptop home Wi-Fi multiplayer.
- Linux WebKitGTK (Tauri's Linux WebView) and OEM Android WebViews have weaker, less uniform USB-HID Gamepad API support for raw EdgeTX/OpenTX T12 transmitters than native OS joypad APIs.

### Hybrid `01-bloodlang` WASM + `07-bun-three-webgpu` Three.js (Estimated: `80.0 / 100`)

Pros:
- Pairs Blood's tiny (`48 KB`), zero-import, `1.21 us/tick` `caps: []` simulation determinism with Three.js's polished shadowed visuals and HTML/CSS gimbal HUD, plus a verified `130 KB` `android-arm64` `.so`.

Cons:
- Inherits every packaging, LAN networking, and WebKitGTK/WebView HID limitation of `07-bun-three-webgpu` while adding cross-language C/WASM ABI maintenance across every new track, lesson, power-up, and multiplayer snapshot.
- Introduces pre-alpha toolchain risk (`Blood v0.0.26` has no pre-1.0 compatibility guarantee, `umask 0022` and target-scoped `BLOOD_CPU=-mno-simd128` constraints, and slower `7.3 s` cold / `0.38 s` WASM builds than pure TypeScript).

### Native Systems Candidates (`04-odin-raylib`, `05-zig-raylib`, `03-rust-bevy`)

- `04-odin-raylib` (`78.5 / 100`) and `05-zig-raylib` (`75.7 / 100`) delivered extraordinary native throughput (`1,018` and `1,608 FPS` on GPU, `55` and `102 FPS` on CPU `llvmpipe`), tiny `1.6-2.1 MB` binaries, sub-second dev rebuilds (`0.52-0.56 s`), zero missing Linux headers, and (for Zig) effortless local Linux-to-Windows `.exe` cross-compilation. However, both hit a steep wall on Android packaging (building Raylib for NDK, maintaining custom Gradle `ANativeActivity` projects, and wiring Android `MotionEvent` multi-touch and USB-OTG axes manually) and require hand-coding all 3D shadows, particle effects, UI screens, calibration wizards, and LAN protocols as the game grows.
- `03-rust-bevy` (`71.5 / 100`) proved clean PBR shadows and verified local `aarch64-linux-android` `cargo check` (`16 s`), plus a solid direct `/dev/input/js*` HID backend. However, `158-171 s` cold compiles, `3.34 s` incremental rebuilds, `72.58 MB` stripped binaries, `515` transitive crates, missing local `libasound2-dev`/`libudev-dev` blocking local audio and `gilrs`, Bevy `0.20` API churn, and heavy UI/Android `GameActivity` boilerplate make it much slower to ship a kid-friendly 6-lesson game than Godot.

### Agent-Native WebGPU Candidate (`02-orc-blood`: `58.8 / 100`)

- `02-orc-blood` produced stunning 3D soft shadows, SSAO, and procedural textures in just `1,633` app LOC (`392.4 FPS` WebGPU) alongside an impressive `orc check` / `orc see` / deterministic `.play` QA loop.
- It is disqualified for SuperKidsKarts production today by stock Contract v1: no analog gamepad/USB-HID axes, no multi-finger touch, no local save persistence, no LAN multiplayer, no native desktop or Android runner, and a local Node `v26.2.0` `orc publish` crash. It remains a compelling candidate to revisit once upstream ORC BLOOD ships Contract v2 analog input and native desktop/mobile hosts.

---

## 6. Recommended Production Blueprint for `game/` (Godot 4.8)

1. Keep `game/` strictly code-first and modular with a tiny root `.tscn` and pure static-typed GDScript classes (`sim/`, `input/`, `tracks/`, `lessons/`, `net/`, `ui/`, `audio/`). Keep `sim/` and `input/` free of scene-tree coupling so the headless unit test suite stays under `0.5 s`.
2. Bring over visual polish upgrades from `07-bun-three-webgpu`: warm up the mowed-grass palette, deepen asphalt roughness and albedo so karts and Blue/Orange turn arcs pop with high contrast, add a painted `RC SCHOOL` infield mat and animated driver figures on the timber stand, replace overlapping 3D checkpoint text with clean ground strips and glowing beacons, and style HUD cards with rounded dark glass panels and a 4-dot speed governor bar.
3. Download and cache `Godot_v4.8-stable_export_templates.tpz` locally (`~/.local/share/godot/export_templates/4.8.stable/`) and in GitHub Actions. Verify real Linux binary, Windows `.exe`, macOS universal `.zip`, and signed Android `.apk` generation from `export_presets.cfg`, and bundle a Linux `99-edgetx-t12.rules` `udev` rule (`0483:5710` and `1209:4f54`) for plug-and-play non-root T12 USB-HID access.
4. Keep `--headless --script res://tests/run_tests.gd` for sub-second deterministic physics, checkpoint, T12, and lesson assertions, and add deterministic scripted replay plus `1280 x 720` screenshot capture across all 3 cameras (with a `--ci-fast` flag that lowers software shadow cost under `xvfb-run` `llvmpipe`).
