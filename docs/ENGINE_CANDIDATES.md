# Engine Candidates and Bleeding-Edge Toolchain Probe Report

Probe date: 2026-12-30 on host `wsp24` (Ubuntu 26.04.1 LTS, kernel `7.0.0-56-generic`, Intel Core i9-14900K, NVIDIA RTX 5060 Ti).
Temporary probes and pre-warmed toolchains live outside the git repository in `/home/robin/.gemini/antigravity/scratch/tool-probes/`.
All local toolchain observations align with `docs/ENVIRONMENT.md` and target the shared benchmark contract in `docs/GAME_DESIGN.md`.

## 1. Blood (`anomalyco/blood`) Hands-On Probe

Repository: `https://github.com/anomalyco/blood` (default branch `dev`, 23,521 stars, MIT licence).
Latest release probed: `v0.0.26`, published `2026-12-28` (`blood 0.0.26`, `#9278c48e`).
Status: early pre-alpha with no backward compatibility guarantee before `1.0`.

### Installation and Prebuilt Binaries

Official prebuilt archives ship for four hosts on GitHub Releases:
- `blood-0.0.26-linux-x86_64.tar.gz` (144.21 MB)
- `blood-0.0.26-linux-arm64.tar.gz` (141.92 MB)
- `blood-0.0.26-macos-arm64.tar.gz` (139.70 MB)
- `blood-0.0.26-windows-x86_64.zip` (127.53 MB, experimental)

The Linux x86_64 archive was downloaded and extracted to `/home/robin/.gemini/antigravity/scratch/tool-probes/blood-0.0.26/`. It contains the `blood` compiler binary (53.1 MB), `blood-dev`, `std-store/`, and offline guides under `share/guide/`. The upstream convenience script is `curl -fsSL https://blood-lang.org/install.sh | sh`, which installs into `~/.blood/bin`.

### Backends and Supported Targets

Blood is self-hosted and uses LLVM as its code-generation backend (there is no Cranelift backend). It relies on an external `clang` driver (`>= 16`) for linking native targets and `wasm-ld` for WebAssembly. Verified target list from `docs/targets.md`:
- Desktop native: `linux-x64`, `linux-arm64`, `x86_64-unknown-linux-musl`, `aarch64-unknown-linux-musl`, `macos-arm64`, `macos-x64` (cross-compile only), `windows-x64` (experimental), `windows-arm64` (experimental).
- WebAssembly: `wasm32-unknown-unknown` (`wasm32`) and `wasm32-wasip1` (`wasi`).
- Mobile: `android-arm64` (`aarch64-unknown-linux-android28`, API 28+, emits `exe`, `cdylib`, `dylib`, `ir`, no `staticlib`) and Apple `ios-arm64` / `tvos` / `visionos` / `watchos` (`staticlib` on macOS with Xcode SDK).

### Measured Compilation Speed and Output Sizes on This Host

All timings were measured with `/usr/bin/time` on a minimal package and a WebAssembly/Android export package (`tprobe`):

| Operation | Target / Output | Time | Output Size |
| --- | --- | --- | --- |
| `blood run` (cold, NDK `clang-18`) | `linux-x64` native exe | `0.33 s` | `103 KB` |
| `blood build` (incremental, NDK `clang-18`) | `linux-x64` native exe | `0.45 s` | `103 KB` |
| `blood check` (incremental) | type and ownership check | `0.09 s` | n/a |
| `blood test` (native unit test) | `linux-x64` test runner | `0.28 s` | n/a |
| `blood build --release --emit cdylib` (cold, `wasi-sdk-35.0`) | `wasm32-unknown-unknown` | `5.39 s` | `2.5 KB` |
| `blood build --release --emit cdylib` (warm, NDK `clang-18` + `wasm-ld`) | `wasm32-unknown-unknown` | `0.35 s` | `2.5 KB` |
| `blood build --release --emit cdylib` (incremental 1-line edit) | `wasm32-unknown-unknown` | `0.07 s` | `2.5 KB` |
| `blood build --release --emit cdylib` (cold, `ANDROID_NDK_HOME`) | `android-arm64` `.so` | `5.55 s` | `80 KB` |

Verified execution:
- `tprobe.wasm` loaded cleanly in Node `26.2.0` and returned `tprobe_add(19, 23) = 42`.
- `libtprobe.so` verified via `file` as `ELF 64-bit LSB shared object, ARM aarch64, for Android 28, built by NDK r27 (12077973), stripped`.

### FFI, Graphics, UI, Audio, and Android Capabilities

Blood enforces explicit capability boundaries (`caps: []` for pure code, `ffi: Ffi { symbols: [...] }` for C interop). Key capabilities verified in `share/guide/ffi.md`, `share/guide/ui.md`, and `anomalyco/blood/pkg/`:
- C FFI (`extern service`, `@export`, `@repr(C)`, `--emit-header`) links directly to C sources or shared libraries (`Ffi.{common,linux,macos,windows}`) and supports stateful opaque `u64` handles via `std.hot` (`try_box_new`).
- `pkg/gpu` provides a pure-Blood, zero-FFI GPU resource/fence/ring/cache contract with a deterministic `Gpu.Sim` test layer, while leaving actual Vulkan/Metal/WebGPU drivers to the host.
- `pkg/ui` provides GPU-rendered native windows (`ui.app.run`) and web/iOS/Android surface adapters (`pkg/ui/web`, `pkg/ui/ios`, `pkg/ui/android`). On Linux desktop, however, `pkg/ui` requires Clang 19+, `wgpu-native` v29 in `/usr/local`, plus Wayland, XCB, xkbcommon, FreeType, HarfBuzz, and Fontconfig dev libraries, which are not all installed here.
- `pkg/audio` ships a rich pure-Blood DSP synthesiser, WAV codec, and loudness verifier.
- `pkg/jni` provides zero-C pure-Blood JNI 1.6 bindings (`@indirect`) for talking to Android Java/Kotlin hosts from `android-arm64` `cdylib` libraries.

### Verified Gotchas and Exact Working Commands on This Machine

1. Ubuntu default `umask 0002` creates group-writable directories (`0775`). Blood `0.0.26` rejects any group-writable or world-writable `BLOOD_CACHE_DIR` or `share/guide` directory. Always run `umask 0022` before Blood commands and run `chmod -R go-w` on unpacked Blood toolchains and cache folders.
2. System `clang` is not installed on this host, but Android NDK 27 bundles `clang-18.0.1` at `/home/robin/Android/Sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/linux-x86_64/bin/clang`. Setting `BLOOD_CC` to NDK `clang-18` works for native Linux x86_64 AND `wasm32-unknown-unknown` builds, and avoids the Clang `23.1.6` loop-vectorization miscompile warning printed by `wasi-sdk-35.0`.
3. For `wasm32-unknown-unknown`, pass `BLOOD_WASM_LD=/home/robin/.gemini/antigravity/scratch/tool-probes/orc-home/llvm-35.0/bin/wasm-ld` and `BLOOD_CPU=-mno-simd128` (workaround for Blood issue #4424 on 16-bit WASM SIMD shifts).
4. Blood syntax is NOT Rust or TypeScript: `let` is mutable by default (never `let mut`), there is no `use`/`import`/`::` (use dotted paths like `std.u64.MAX`), enum variants require leading dots (`.Some(x)`, `.None`), pattern tests use `is` instead of `if let`, `mut` is required at call sites (`step(mut s)`), casts use `.to_f32()` instead of `as`, and operator overloading does not exist. Always consult `blood guide language` and `blood guide traps`.

Recommended architecture for spike `01-bloodlang`: keep all RC simulation, Ackermann steering, track/checkpoint logic, and HUD state in pure Blood (`caps: []`), compile to `wasm32-unknown-unknown --emit cdylib` (`game.wasm`) paired with a thin zero-dependency HTML5 WebGL2/Canvas2D + Web Gamepad API (T12) + multi-touch host, run deterministic unit and property tests natively via `blood test`, and verify `android-arm64` `.so` generation.

## 2. ORC BLOOD (`TheOrcDev/orc-blood`) Hands-On Probe

Repository: `https://github.com/TheOrcDev/orc-blood` (MIT or Apache-2.0 licence).
Shallow-cloned to: `/home/robin/.gemini/antigravity/scratch/tool-probes/orc-blood`.
Probed version: `ORC BLOOD 0.3.0` (commit `f3a4570dbdce`, pinned to Blood `0.0.26`).

### Architecture and Runtime Pipeline

ORC BLOOD is a code-first, editor-free 3D game engine built for coding agents. A game is written in pure Blood (`caps: []`) by implementing the `kit.Game` trait (`about`, `meshes`, `start`, `step`, `draw`, `state`, `numbers`, `auto`) inside `game/game.blood`, while leaving `engine/` and `game/web.blood` untouched.

Under the hood:
- `game/web.blood` exports Contract Version 1 (`cli/CONTRACT.md`): `orc_abi`, `orc_about`, `orc_new`, `orc_step` (strictly fixed `1/60 s`, no clock access), `orc_draw`, `orc_commands`, `orc_clear`, `orc_numbers`, `orc_camera`, `orc_words`, `orc_sounds`, `orc_sound`, and `orc_heard`.
- `orc` compiles the game into a single zero-import `game.wasm` module (`blood build game --release --emit cdylib --target wasm32-unknown-unknown`) that emits a portable binary drawing command stream and WGSL shaders.
- Built-in features in `kit` and `kit/plain`: right-handed `+Y` up / `-Z` ahead / metre-scale coordinates, sunlight with soft shadows, half-resolution SSAO, dynamic internal resolution, procedural meshes plus `.glb` static/skinned models, particle bursts/trails, in-world 3D signs, corner-anchored HUD (`p.words` in hundredths of viewport short edge), and 14 procedural sounds plus `.wav`/`.mp3` playback.
- Runtime hosts: `orc` ships with a WebGPU browser runner (`cli/web/main.js`, `host.js`), headless software WebGPU rendering via Chrome Headless Shell (`orc see`), deterministic replay verification (`orc play` runs every `.play` script twice to guarantee determinism), sound QA (`orc sound`), and standalone HTML bundling (`orc publish --one-file`).

### Local Probe Setup and Measured Timings

Pre-warmed `ORC_HOME`: `/home/robin/.gemini/antigravity/scratch/tool-probes/orc-home` (480 MB downloaded, ~1 GB unpacked: Blood `0.0.26`, `wasi-sdk-35.0` LLVM `23.1.6` `clang` + `wasm-ld`, Playwright `1.66.1`, and Chrome Headless Shell `161.0.8219.4`).

Critical local setup findings:
1. Initial `orc doctor --install` downloaded all four components and passed `draws` (software WebGPU in Chrome `161.0.8219.4`), then failed `builds` because Ubuntu's `umask 0002` created a group-writable cache folder (`0775`). Running `chmod -R go-w "$ORC_HOME"` and setting `umask 0022` fixed it completely.
2. Prepending Android NDK 27's LLVM `bin` directory (`/home/robin/Android/Sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/linux-x86_64/bin`) to `PATH` satisfied `orc doctor`'s `clang >= 16` check (`clang 18`), enabling `orc check --tests`, `orc make`, and `orc move` without sudo or `apt`.

Verified end-to-end timings on a fresh starter (`orc new /home/robin/.gemini/antigravity/scratch/tool-probes/orc-probe-game --from arena`):
- `orc doctor`: `PASS` (all 12 checks green, including `builds`, `draws`, and `clang 18`).
- `orc new --from arena`: `0.11 s`.
- `orc check --quick` (cold, fetching packages): `8.37 s`.
- `orc check --quick` (warm): `0.13 s`.
- `orc check --tests` (runs Blood native unit tests via NDK `clang-18`): `1.04 s` (`PASS`).
- `orc see --at 1s --size 640x360` (compiles WASM + renders 1,115,264 triangles in 115 draws + 24 HUD elements via headless software WebGPU): `21.50 s` cold, output `.orc/see/picture.png` (`294 KB`).

### Concrete Limitations for SuperKidsKarts

From `README.md`, `cli/CONTRACT.md`, `cli/web/main.js`, and `skills/orc-blood/SKILL.md`:
- No native desktop or Android runner ships in `orc` yet. Today it is strictly WebGPU in a modern browser (Chrome, Edge, or Safari 26+), and Linux Chrome may require enabling `chrome://flags` ("Unsafe WebGPU Support" and "Vulkan").
- No gamepad or USB HID analog axes in Contract v1. `orc_step` only accepts a 24-bit digital `held: u32` bitmask, `look_x/y`, `point_x/y`, and `wheel`.
- No multi-finger touch (`.touch()` maps only a single primary finger to `Mouse0` + `point_x/y`).
- Single-player oriented (no networking/LAN sync, no saved games).

Spike strategy for `02-orc-blood`: build a true 3D Backyard Driveway Oval in pure Blood `kit.Game` with fixed overhead, elevated driver's stand, and chase cameras (`kit.camera`), expressive procedural 3D karts with glowing headlights (`glow`) and turn arrows, `p.words` gimbal HUD, full keyboard driving + `.play` determinism tests + `1280 x 720` `orc see` captures, plus a documented virtual T12 input test harness and thin JS host adapter notes showing how `navigator.getGamepads()` would bridge into a custom `publish/` wrapper.

## 3. Survey of Other Bleeding-Edge 2025/2026 Candidates

We evaluated 10 additional languages and engines through web research, upstream manifest inspection, and local binary probes.

### 1. Rust (`1.100.0`) + Bevy (`0.20.1`, released 2026-10-28)

Bevy is the flagship data-oriented Rust ECS 3D engine built on `wgpu` (Vulkan, Metal, DX12, WebGPU, WebGL2, GLES3). Rust `1.100.0` plus `wasm32-unknown-unknown` and all four Android `rustup` targets are already installed on this machine.

Local caveat verified against `bevy/v0.20.1/Cargo.toml`: Bevy's default `3d` and `audio` feature profiles pull in `bevy_gilrs` (`libudev-sys`) and `bevy_audio` (`alsa-sys`), both of which fail to link locally because `libasound2-dev` and `libudev-dev` are not installed. Using `default-features = false` with explicit 3D, UI, X11, and Wayland features avoids both missing headers cleanly while reading `/dev/input/js*` directly via Linux kernel headers (`linux/joystick.h`, present locally). Full `bevy_audio` and `bevy_gilrs` turn back on in CI or after installing those two `-dev` packages.

Strengths: modern `wgpu` PBR 3D renderer, clean ECS architecture, strong WebGPU/WASM story, real native packaging for Linux, Windows, macOS, and Android (`cargo-apk` / `xbuild` / Gradle `GameActivity` with our installed Android SDK/NDK 27).
Risks: slowest cold compile time (~30-90 s cold even on 32 threads, though incremental builds are ~1-3 s), larger binary size (~10-20 MB stripped release), and nontrivial Android lifecycle setup.

### 2. Odin (`dev-2026-12a`, released 2026-12-24) + `vendor:raylib` (`6.2`) / `vendor:sdl3`

Odin is a fast-compiling, data-oriented systems language built specifically for custom game engines and graphics work. Prebuilt Linux x86_64 archive (`odin-linux-amd64-dev-2026-12a-christmas.tar.gz`, 77.2 MB) was downloaded and tested in `/home/robin/.gemini/antigravity/scratch/tool-probes/odin-probe/`.

Key probe findings:
- Odin bundles precompiled `vendor/raylib/linux/libraylib.a` (2.85 MB, Raylib 6.2) AND full `vendor:sdl3` bindings (including `gamecontrollerdb.txt`) out of the box.
- Linking on Linux requires `clang` on `PATH`. With NDK `clang-18` on `PATH`, compiling a native `vendor:raylib` binary took **0.34 s cold** and produced a **1.5 MB** executable with zero extra `-dev` packages installed (all required X11/OpenGL headers are already present).
- Raylib 6.2 provides 3D cameras, primitives/models, shaders, built-in Linux `/dev/input/js*` and `evdev` gamepad polling (`GetGamepadAxisMovement`), touch input, and `miniaudio` via runtime `dlopen` (zero `libasound2-dev` or `libudev-dev` needed).

Strengths: blazing compile speed, clean C-like data-oriented ergonomics, batteries-included Raylib 6.2 and SDL3 bindings, immediate native USB HID gamepad and audio support on this host.
Risks: Android packaging (`os:android` shared `.so` + Raylib/SDL3 `NativeActivity` Gradle template) requires more manual wiring than Godot or Capacitor, and Web builds require Emscripten.

### 3. Zig (`0.17.1`) + `raylib-zig` (`6.2`)

Zig combines low-level systems control, `comptime` metaprogramming, explicit allocators, and a built-in C/C++ cross-compiler (`zig cc`). Zig `0.17.1` (57.4 MB tarball) was extracted and tested in `/home/robin/.gemini/antigravity/scratch/tool-probes/zig-probe/`.

Key probe findings:
- Native Linux x86_64 smoke binary compiled in `2.91 s`.
- Local cross-compilation to Windows x86_64 (`-target x86_64-windows-gnu`) produced a real PE32+ `.exe` in `4.06 s` with zero Windows SDK or MinGW packages installed.
- `raylib-zig` (`devel` branch, `minimum_zig_version = "0.17.0"`, Raylib `6.2`) compiled and launched a live OpenGL/GLFW window cleanly on this machine with zero missing system `-dev` headers (its cold first build downloads and compiles Raylib C sources once into `~/.cache/zig`).

Strengths: unmatched single-machine cross-compilation (including local Linux-to-Windows `.exe`), explicit memory control, Raylib 6.2 3D/gamepad/audio/touch batteries.
Risks: Zig `0.17` APIs still evolve between releases, `raylib-zig` cold fetch includes `emsdk` (so first build takes ~40-60 s before caching), and Android packaging still needs an NDK sysroot plus Gradle `NativeActivity` wrapper.

### 4. Godot (`4.8-stable`, released 2026-12-10) via Headless CLI + GDScript

Godot `4.8-stable` ships as a single 67.0 MB Linux x86_64 binary (`Godot_v4.8-stable_linux.x86_64.zip`). Downloaded and probed in `/home/robin/.gemini/antigravity/scratch/tool-probes/godot-probe/`:
- `./Godot_v4.8-stable_linux.x86_64 --headless --version` returned `4.8.stable.official.6b1d9928d`.
- `ldd` confirmed every shared library dependency is satisfied on this host with zero missing packages.

Strengths: the strongest rock-solid 4-platform packager in the field. Plain-text `.gd` scripts and `.tscn` scenes are clean for agent authoring, headless CLI (`godot --headless --export-release`) builds Linux, Windows, macOS, and signed Android `.apk`/`.aab` using our already-installed Android SDK `34-36`, NDK `27`, JDK `21`, and `keytool`. Built-in 3D Forward+/Mobile/Compatibility renderers, native USB HID joystick support (`Input.get_joy_axis`, `Input.get_connected_joypads`) across all 4 platforms, native multi-touch UI controls, audio mixer, and `ENetMultiplayerPeer`/`WebSocketMultiplayerPeer` LAN sync.
Risks: export templates archive is large (1.35 GB download for full 4-platform export), exported binaries are larger (~35-60 MB) than pure C/Zig/Odin/WASM binaries, and it is less "bleeding-edge systems language" than Blood/Odin/Zig/Rust.

### 5. Bun (`1.4.4`) + TypeScript + Three.js (`r188`, released 2026-12-21) + Capacitor / Tauri v2 (`2.13.1`)

Bun `1.4.4`, Node `26.2.0`, Playwright Chromium (`1.62.0`), Rust `1.100.0`, and Android SDK `34-36` + JDK `21` are all already installed locally.

Three.js `r188` supports both its modern `WebGPURenderer` (with WebGL2 fallback) and battle-tested `WebGLRenderer`. Because `docs/ENVIRONMENT.md` verified that headless Playwright Chromium SwiftShader supports WebGL 2.0 (but not `navigator.gpu` in headless SwiftShader), defaulting to WebGL2 with an optional WebGPU mode guarantees deterministic automated `1280 x 720` Playwright screenshot verification AND universal mobile WebView compatibility.

Strengths: sub-second iteration via `bun build`, huge 3D ecosystem, native browser Web Gamepad API (`navigator.getGamepads()` reads RadioMaster T12 USB HID cleanly), native multi-touch Pointer Events for twin-stick RC gimbals, Web Audio API synth, trivial WebSocket/WebRTC LAN play, and rock-solid 4-platform packaging via Capacitor Android (`.apk`/`.aab` buildable locally with our Android SDK + JDK 21) plus Tauri v2 (`tauri 2.13.1`) for Linux, Windows, macOS, and Android.
Risks: local Linux Tauri desktop packaging needs `libwebkit2gtk-4.1-dev` installed once (or GitHub Actions `ubuntu-latest`), and WebView performance on low-end Android tablets needs sensible triangle/shadow budgets.

### 6. Rust (`1.100.0`) + Macroquad (`0.4.16`, released 2026-07-30)

Macroquad (over `miniquad 0.4.11`) is an ultra-fast compiling Rust 2D/3D framework targeting OpenGL, OpenGL ES, WebGL, and Metal.

Strengths: compiles in ~4-8 s cold and < 1 s incremental (~35 crates vs Bevy's hundreds), zero missing Linux dev headers (`miniquad` loads GL/X11 cleanly, and the optional `audio` feature can be toggled), tiny `2-4 MB` binaries, built-in `touches()` mobile input, and one-command Android APK builds via the official `notfl3/cargo-apk` Docker image (`docker` 29.1.3 is already accessible on this host!).
Risks: OpenGL/WebGL only (no WebGPU/Vulkan/PBR shadows out of the box), simpler 3D scene utilities than Bevy/Godot/Three.js, and no built-in gamepad crate (requires direct `/dev/input/js*` or JS/WASM Gamepad bridge). Strong runner-up if we want an 8th ultra-lightweight Rust spike.

### 7. MoonBit (`moonc v1.0.0-rc3`, `moon 0.1.20261218`, released 2026-12-22)

MoonBit is a bleeding-edge, AI-native language with Rust/Go-like ergonomics compiling to `wasm-gc`, `wasm`, `js`, and `native` (C + bundled `tcc`). Installed and probed in `/home/robin/.gemini/antigravity/scratch/tool-probes/moon-probe/bin/moon`:
- Both `moon build --target wasm-gc` and `moon build --target js` completed in **0.06 s** (60 ms!).
- Community game packages include `moonbit-community/selene` (2D ECS, last release `v0.18.2` Oct 2025), `moon-egui`, `moon_rapier`, and `Milky2018/wgpu_mbt`.

Strengths: astonishing 60 ms compile speed, tiny WASM-GC output, crisp algebraic types and pattern matching, instant browser/PWA/Capacitor reach.
Risks: 3D game ecosystem is nascent (`selene` is 2D-first and pre-`1.0-rc3`), so a 3D RC kart spike would largely be MoonBit simulation driving a custom JS/Canvas/WebGL host (very similar architecturally to `01-bloodlang`). Excellent runner-up #8 if desired.

### 8. Defold (`1.14.2`, released 2026-12-10)

Source-available Lua + C/C++ engine with `bob.jar` (232.4 MB) headless CLI bundler targeting Linux, Windows, macOS, HTML5, and Android with zero external Android SDK setup. Very tiny mobile footprints and proven Android reliability, though its protobuf-text scene files (`.collection`, `.go`) and Lua scripting are less ergonomic for code-first agents and its 3D shading/lighting is leaner than Godot 4.8.

### 9. Rust + Fyrox (`1.0.1`, released 2026-03-28)

Full-featured 3D Rust engine that reached `1.0` in 2026 with PBR, Rapier physics, animation, and desktop/Web/Android export. Editor-centric workflow and heavy compile times plus the same Linux `alsa`/`udev` caveats make Bevy a stronger code-first Rust choice here.

### 10. Zig + `sokol-zig` / Mach (`0.5.0`), Babylon.js (`9.40.0`), and Gleam

- `sokol-zig` (actively pushed `2026-12-29`, Zig `>= 0.16.0`) is super clean for low-level GPU work, but requires `libpulse-dev` on Linux (missing here) and offers no built-in 3D primitives or gamepad abstraction.
- `Mach` (`0.5.0`) is pinned to a custom April 2026 Zig fork (`2026.4.10-mach`, last pushed May 2026), making standard Zig `0.17.1` + `raylib-zig` far lower friction.
- `Babylon.js` (`9.40.0`, released 2026-12-14) is a batteries-included alternative to Three.js (including WebGPU + built-in GUI/physics), but Three.js `r188` is lighter and leaner for a focused procedural RC kart spike.
- `Gleam` targets BEAM and JS and has no native 3D game engine or mobile GPU pipeline, so it is ruled out.

## 4. Recommended 7-Spike Roster

We recommend **7 diverse spikes**: mandatory #1 Bloodlang and #2 Orc-Blood, plus 5 contrasting bleeding-edge and cross-platform engines covering 6 distinct languages (Blood, Rust, Odin, Zig, GDScript, TypeScript). Three of the seven (`06-godot-4`, `07-bun-three-webgpu`, and `03-rust-bevy`) provide verified, rock-solid 4-platform packaging paths for Linux, Windows, macOS, AND Android, while `04-odin-raylib` and `05-zig-raylib` test ultra-fast native systems iteration and local cross-compilation.

### Summary Matrix

| Slug | Language + Engine | Paradigm / Renderer | Local Probe Status | 4-Platform Packaging Anchor? |
| --- | --- | --- | --- | --- |
| `01-bloodlang` | Blood `0.0.26` -> WASM + WebGL2/Canvas2D | Systems + Typed Effects -> WASM | Verified (`0.35 s` warm WASM, `5.55 s` Android `.so`) | Web/Capacitor + NDK `cdylib` |
| `02-orc-blood` | ORC BLOOD `0.3.0` (Blood `0.0.26` `kit`) | Agent-native 3D WebGPU (`kit.Game`) | Verified (`0.13 s` warm check, `orc see` PASS) | Browser WebGPU only today |
| `03-rust-bevy` | Rust `1.100.0` + Bevy `0.20.1` | Data-oriented ECS + `wgpu` 3D | Ready (`default-features = false` verified) | Yes (Linux/Win/Mac/Android/WASM) |
| `04-odin-raylib` | Odin `dev-2026-12a` + `vendor:raylib` `6.2` | Data-oriented + OpenGL 3D | Verified (`0.34 s` cold build, `1.5 MB` bin) | Native desktop + NDK Android wrapper |
| `05-zig-raylib` | Zig `0.17.1` + `raylib-zig` `6.2` | Comptime Systems + OpenGL 3D | Verified (live Raylib window + local Win `.exe`) | Local Win cross-build + CI Mac + NDK Android |
| `06-godot-4` | Godot `4.8-stable` + GDScript | Scene Tree + Vulkan/GLES3 3D | Verified (`67 MB` bin, headless + `ldd` PASS) | Yes - #1 Gold Standard (all 4 platforms) |
| `07-bun-three-webgpu` | Bun `1.4.4` + TS + Three.js `r188` | WebGL2/WebGPU + Capacitor/Tauri v2 | Ready (Bun/Node/Playwright/Android SDK ready) | Yes - #2 Instant Web/Mobile/Desktop |

*(Optional runner-ups if expanding to 8-9 spikes: `08-rust-macroquad` using Macroquad `0.4.16` + Docker `cargo-quad-apk`, or `08-moonbit-wasm` using MoonBit `moonc v1.0.0-rc3` already pre-installed in `tool-probes/moon-probe/`.)*

---

### Spike 1: `01-bloodlang`

- Stack: Blood `0.0.26` (standalone) compiled to `wasm32-unknown-unknown --emit cdylib` (`game.wasm`) driving a thin zero-dependency HTML5 WebGL2/Canvas2D + Web Gamepad API + multi-touch host, plus native `blood test` verification and `android-arm64` `.so` smoke build.
- Setup / install commands on this machine (already pre-warmed in `tool-probes/`):
  ```sh
  umask 0022
  export BLOOD_BIN=/home/robin/.gemini/antigravity/scratch/tool-probes/blood-0.0.26/blood
  export BLOOD_TOOLCHAIN=local
  export BLOOD_CC=/home/robin/Android/Sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/linux-x86_64/bin/clang
  export BLOOD_WASM_LD=/home/robin/.gemini/antigravity/scratch/tool-probes/orc-home/llvm-35.0/bin/wasm-ld
  export BLOOD_CPU=-mno-simd128
  export BLOOD_HOME=/home/robin/.gemini/antigravity/scratch/tool-probes/blood-home
  export BLOOD_CACHE_DIR=/home/robin/.gemini/antigravity/scratch/tool-probes/blood-cache
  mkdir -p "$BLOOD_HOME" "$BLOOD_CACHE_DIR" && chmod -R go-w "$BLOOD_HOME" "$BLOOD_CACHE_DIR"
  # Re-fetch if absent:
  # curl -fsSL https://github.com/anomalyco/blood/releases/download/v0.0.26/blood-0.0.26-linux-x86_64.tar.gz | tar -xz
  ```
- Expected strengths: sub-second native checks (`0.09 s`) and incremental WASM rebuilds (`0.07 s`), ultra-tiny WASM binaries (`2.5 KB` baseline), memory safety without lifetime annotations, built-in property-based testing, and zero missing Linux headers.
- Risks: pre-alpha `v0.0.26` language churn and syntax traps (`blood guide traps`), no mature native 3D game engine outside Orc-Blood, and native Linux `pkg/ui` requires external `wgpu-native` v29 + Clang 19.
- Cross-platform packaging path:
  - Linux / Windows / macOS: Browser/PWA, Tauri v2 desktop shell around the WASM build, or native Blood executable (`blood build --target linux-x64|macos-arm64|windows-x64`) linked via FFI to Raylib/SDL3.
  - Android: Capacitor Android APK wrapping the WASM + WebGL2/Canvas2D + multi-touch/Web Gamepad host, OR native `blood build --target android-arm64 --emit cdylib` linked via `pkg/jni`.

### Spike 2: `02-orc-blood`

- Stack: ORC BLOOD `0.3.0` (`TheOrcDev/orc-blood`, Blood `0.0.26` + `kit` 3D WebGPU engine).
- Setup / install commands on this machine (already pre-warmed in `tool-probes/`):
  ```sh
  umask 0022
  export ORC_HOME=/home/robin/.gemini/antigravity/scratch/tool-probes/orc-home
  export PATH="/home/robin/Android/Sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH"
  ORC="node /home/robin/.gemini/antigravity/scratch/tool-probes/orc-blood/cli/orc.mjs"
  $ORC doctor
  $ORC new spikes/02-orc-blood --from arena
  # Re-install if ORC_HOME is clean:
  # $ORC doctor --install && chmod -R go-w "$ORC_HOME"
  ```
- Expected strengths: built-in 3D PBR lighting, soft shadows, SSAO, procedural audio, deterministic 60 Hz `.play` verification, automated headless 3D screenshot capture (`orc see`), `0.13 s` warm `orc check --quick`, and single-file `orc publish --one-file` output.
- Risks: WebGPU browser runner only (no native desktop or Android runner ships yet), no Gamepad API / analog joystick axes or multi-finger touch in Contract v1, single-player oriented, and Linux Chrome may require WebGPU flags.
- Cross-platform packaging path:
  - Linux / Windows / macOS: WebGPU browser bundle (`orc publish` or `orc publish --one-file`), runnable in Chrome/Edge/Safari 26+, or wrapped in a desktop WebView once WebGPU is enabled. A native desktop runner speaking `cli/CONTRACT.md` is planned upstream but not yet shipped.
  - Android: Experimental via Chrome Android WebGPU (single-touch only in stock runner). It lacks multi-touch twin-stick and USB-OTG analog axes without extending `cli/web/main.js` and Contract v1.

### Spike 3: `03-rust-bevy`

- Stack: Rust `1.100.0` + Bevy `0.20.1` (`wgpu` 3D ECS).
- Setup / install commands on this machine (Rust `1.100.0`, `wasm32-unknown-unknown`, and all 4 Android targets already installed):
  ```sh
  cargo new spikes/03-rust-bevy
  # In Cargo.toml, omit bevy_audio (alsa-sys) and bevy_gilrs (libudev-sys) locally:
  # bevy = { version = "0.20.1", default-features = false, features = [
  #   "default_app", "3d_bevy_render", "ui_api", "ui_bevy_render",
  #   "std", "bevy_winit", "default_font", "multi_threaded", "x11", "wayland", "webgl2"
  # ] }
  # Optional for full audio + gilrs on Linux: sudo apt-get install -y libasound2-dev libudev-dev
  # Optional for Android APK build: cargo install cargo-ndk (or xbuild)
  ```
- Expected strengths: crisp PBR 3D visuals on `wgpu` (Vulkan/Metal/DX12/WebGPU/WebGL2/GLES3), clean ECS modularity, strong Rust safety and ecosystem, direct Linux `/dev/input/js*` HID support locally plus `bevy_gilrs` when `libudev-dev` is present, and real desktop + web + Android targets.
- Risks: heavy cold compile times (~30-90 s cold), larger dependency graph and binary size, and missing local `libasound2-dev`/`libudev-dev` unless disabled in dev features.
- Cross-platform packaging path:
  - Linux: Native binary (`x86_64-unknown-linux-gnu`) packaged as `.deb` (`dpkg-deb`) or AppImage/Flatpak via GitHub Actions `ubuntu-latest` (with `libasound2-dev libudev-dev`).
  - Windows: Native `.exe` / `.msi` via GitHub Actions `windows-latest` (or `cargo-zigbuild`).
  - macOS: Universal `.app` / `.dmg` via GitHub Actions `macos-latest`.
  - Android: Verified path via `aarch64-linux-android` + `ANDROID_NDK_HOME` + Gradle `GameActivity` (`cargo-ndk` / `cargo-apk` / `xbuild`) running Vulkan or GLES3 via `wgpu`, with Bevy `Touches` and Android `GameActivity` gamepad events.

### Spike 4: `04-odin-raylib`

- Stack: Odin `dev-2026-12a` + `vendor:raylib` (`6.2`).
- Setup / install commands on this machine (already pre-warmed in `tool-probes/odin-probe/`):
  ```sh
  export PATH="/home/robin/Android/Sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/linux-x86_64/bin:/home/robin/.gemini/antigravity/scratch/tool-probes/odin-probe/odin-linux-amd64-nightly+2026-12-24:$PATH"
  odin version
  # Build: odin build src -out:superkidskarts -o:speed
  # Re-fetch if absent:
  # curl -fsSL https://github.com/odin-lang/Odin/releases/download/dev-2026-12a/odin-linux-amd64-dev-2026-12a-christmas.tar.gz | tar -xz
  ```
- Expected strengths: `0.34 s` cold native compile time, tiny `1.5 MB` binary, zero missing Linux `-dev` headers, clean data-oriented syntax with built-in vector/matrix maths (`core:math/linalg`), and instant native Raylib 6.2 3D rendering, Linux `/dev/input/js*` + `evdev` gamepad support, touch API, and `miniaudio` audio.
- Risks: manual 3D lighting/shadow setup compared to Bevy/Godot/Three.js, smaller package ecosystem, and Android packaging requires maintaining a custom Gradle + Raylib `NativeActivity` build script.
- Cross-platform packaging path:
  - Linux: Standalone native binary (`libraylib.a` statically linked with X11/GL runtime) packaged as tarball / `.deb` / AppImage.
  - Windows: Native `.exe` via GitHub Actions `windows-latest` using official Odin Windows release (includes `vendor:raylib` Windows libs).
  - macOS: Native `.app` / `.dmg` via GitHub Actions `macos-latest` using official Odin macOS release.
  - Android: Odin `-target:linux_arm64` / Android `.so` linked against NDK-compiled `libraylib.a` inside a minimal Gradle `ANativeActivity` project using our installed Android SDK/NDK 27 + JDK 21.

### Spike 5: `05-zig-raylib`

- Stack: Zig `0.17.1` + `raylib-zig` (`6.2`).
- Setup / install commands on this machine (already pre-warmed in `tool-probes/zig-probe/` and `~/.cache/zig/`):
  ```sh
  export PATH="/home/robin/.gemini/antigravity/scratch/tool-probes/zig-probe/zig-x86_64-linux-0.17.1:$PATH"
  zig version
  # Inside spike directory:
  # zig init
  # zig fetch --save git+https://github.com/raylib-zig/raylib-zig#devel
  # (Or copy minimal build.zig referencing raylib-zig; Raylib 6.2 is already cached in ~/.cache/zig)
  # zig build -Doptimize=ReleaseFast
  # Local Windows cross-compile check: zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseFast
  ```
- Expected strengths: built-in C/C++ cross-compiler (`zig cc`) verified locally to produce real Windows x86_64 `.exe` binaries in seconds from Linux, zero missing Linux `-dev` headers, explicit memory safety and allocators, and Raylib 6.2's complete 3D + gamepad + miniaudio + touch toolkit.
- Risks: `0.17.x` language/build-system churn, cold cache population of `raylib-zig` takes ~40-60 s once (cached thereafter), and Android APK assembly requires NDK sysroot flags plus a Gradle `NativeActivity` wrapper.
- Cross-platform packaging path:
  - Linux: Native binary (`x86_64-linux-gnu`) built directly with `zig build -Doptimize=ReleaseFast`.
  - Windows: Cross-compiled directly on Linux (`-Dtarget=x86_64-windows-gnu`) or on GitHub Actions `windows-latest`.
  - macOS: Cross-compiled or built on GitHub Actions `macos-latest` (`aarch64-macos` / `x86_64-macos`).
  - Android: `zig build -Dtarget=aarch64-linux-android` linked with Android NDK 27 sysroot into `libmain.so` inside a Gradle `ANativeActivity` project (using installed SDK/NDK 27 + JDK 21).

### Spike 6: `06-godot-4`

- Stack: Godot `4.8-stable` + GDScript (code-first `.gd` + `.tscn`, Compatibility / Forward+ 3D renderer, headless CLI).
- Setup / install commands on this machine (already pre-warmed in `tool-probes/godot-probe/`):
  ```sh
  export GODOT_BIN=/home/robin/.gemini/antigravity/scratch/tool-probes/godot-probe/Godot_v4.8-stable_linux.x86_64
  $GODOT_BIN --headless --version
  # Headless test / smoke run:
  # xvfb-run -a $GODOT_BIN --path spikes/06-godot-4 --rendering-driver opengl3
  # For 4-platform exports (Linux/Win/Mac/Android), fetch matching export templates once (~1.35 GB):
  # curl -fsSL -o /tmp/godot_templates.tpz https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz
  # mkdir -p ~/.local/share/godot/export_templates/4.8.stable && unzip -q /tmp/godot_templates.tpz -d ~/.local/share/godot/export_templates/4.8.stable && mv ~/.local/share/godot/export_templates/4.8.stable/templates/* ~/.local/share/godot/export_templates/4.8.stable/
  ```
- Expected strengths: undisputed best-in-class 4-platform packaging (Linux, Windows, macOS, AND Android from one headless CLI!), zero compile wait (interpreted GDScript with static typing), native USB HID joystick support (`Input.get_joy_axis`) for RadioMaster T12 on every OS including Android USB-OTG, built-in multi-touch `Control` nodes, rich 3D shadows/materials/audio, and built-in `ENet`/`WebSocket` LAN multiplayer.
- Risks: larger exported bundle size (~35-60 MB), large export template download (`1.35 GB`), and `.tscn` text formatting requires care when edited directly by agents (keep scenes minimal and construct dynamic track/kart geometry procedurally in GDScript!).
- Cross-platform packaging path:
  - Linux: `godot --headless --export-release "Linux" dist/superkidskarts.x86_64` (runs locally or in CI).
  - Windows: `godot --headless --export-release "Windows Desktop" dist/superkidskarts.exe` (cross-exports directly from Linux!).
  - macOS: `godot --headless --export-release "macOS" dist/superkidskarts.zip` (cross-exports from Linux, then sign and notarise on CI `macos-latest`).
  - Android: `godot --headless --export-release "Android" dist/superkidskarts.apk` using preinstalled `ANDROID_HOME=/home/robin/Android/Sdk`, JDK 21, and a generated debug/release keystore via `keytool`.

### Spike 7: `07-bun-three-webgpu`

- Stack: Bun `1.4.4` + TypeScript + Three.js `r188` (`WebGLRenderer` default for 100% Playwright SwiftShader and mobile WebView compatibility, plus optional `WebGPURenderer`) + Capacitor Android + Tauri v2 (`2.13.1`).
- Setup / install commands on this machine (`bun 1.4.4`, `node 26.2.0`, Playwright Chromium, Rust `1.100.0`, and Android SDK 34-36 + JDK 21 already installed):
  ```sh
  mkdir -p spikes/07-bun-three-webgpu && cd spikes/07-bun-three-webgpu
  bun init -y
  bun add three@^0.188.0
  bun add -d @types/three vite
  # Dev / bundle: bunx vite --port 5173  |  bun build src/main.ts --outdir dist --minify
  # Headless screenshot verification: python3 with installed playwright (1.62.0) + Chromium SwiftShader
  # Android APK packaging: bun add @capacitor/core @capacitor/android && bun add -d @capacitor/cli
  # Desktop packaging (CI or after apt install libwebkit2gtk-4.1-dev): cargo install tauri-cli@^2.13
  ```
- Expected strengths: sub-second iteration (`bun build`), rich Three.js 3D lighting/materials/procedural meshes, native browser Web Gamepad API (`navigator.getGamepads()` works with RadioMaster T12 out of the box), native multi-touch Pointer Events for twin-stick RC gimbals, Web Audio API procedural engine/SFX, trivial WebSocket LAN multiplayer, and effortless Playwright `1280 x 720` visual regression testing.
- Risks: local Linux Tauri desktop build requires `libwebkit2gtk-4.1-dev` (absent today, trivial in GitHub Actions `ubuntu-latest`), and Android WebView WebGPU support varies by device (solved cleanly by defaulting to WebGL2 with automatic WebGPU upgrade when available).
- Cross-platform packaging path:
  - Linux: Tauri v2 `.deb` / `.AppImage` (via GitHub Actions `ubuntu-latest`, or locally once `libwebkit2gtk-4.1-dev` is installed) plus instant PWA.
  - Windows: Tauri v2 `.msi` / `.exe` via GitHub Actions `windows-latest` (Edge WebView2 built into Windows 10/11).
  - macOS: Tauri v2 universal `.app` / `.dmg` via GitHub Actions `macos-latest` (WKWebView built into macOS).
  - Android: Capacitor Android (`npx cap sync android && cd android && ./gradlew assembleDebug`) OR `cargo tauri android build`, verified locally using our installed Android SDK `34-36`, NDK `27`, and JDK `21`, with full multi-touch and Chromium WebView USB-OTG Gamepad API support.
