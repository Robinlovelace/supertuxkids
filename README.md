# SuperKidsKarts

SuperKidsKarts is a kid-friendly radio-control (RC) controller trainer and party kart racer inspired by SuperTuxKart. It is built in Godot 4.8-stable with static-typed GDScript and 100% procedural 3D art, UI, and audio, with zero external binary assets.

Real RC driving uses a stationary viewpoint from a driver's stand rather than a chase camera behind the car. When a car drives toward the driver, steering car-right moves it left on screen. SuperKidsKarts teaches that mental model gently before moving into 1-4 player shared-screen and home Wi-Fi LAN races.

## Highlights

- Three RC camera modes: Fixed Overhead (default), Elevated Driver's Stand (gentle pan/zoom across all human karts), and optional Chase Cam for comparison.
- Six progressive RC Driving School lessons (Straight and Stop, Gentle Corners, The Flip!, Figure-8 Mastery, Cone Slalom and Garage, and Backyard Fun Race) with fading Blue/Orange turn arcs, a live dual-stick ghost ring, star ratings, and a Junior RC Driver badge.
- Four tracks across three daylight themes: Backyard Driveway Oval, Backyard Figure-8, Sunny Park Courtyard, and Toyroom Circuit.
- Four kid-friendly power-ups (Turbo Star, Bubble Shield, Confetti Slow, Friendly Magnet), soft non-sticking foam borders, four speed governors (25% Turtle, 45% Cruiser, 70% Club, 100% Turbo), and a Parent Corner with speed-cap locks and persistent settings.
- Local shared-screen multiplayer for 1-4 players with mixed input devices and zero-server host-on-device Wi-Fi LAN multiplayer with UDP room discovery.

## Quick Start: Playing From Source

Install Godot 4.8-stable (GL Compatibility renderer) and launch the project in `game/`:

```bash
godot --path game
```

### Controls

- Keyboard P1: `W`/`S` or Up/Down for throttle and brake/reverse, `A`/`D` or Left/Right for car-relative steering (Blue = car-left, Orange = car-right), `Space` for power-up.
- Keyboard P2: `I`/`K` throttle, `J`/`L` steering, Right Shift for power-up.
- Gameplay shortcuts: `C` cycles camera mode, `1`/`2`/`3`/`4` or `G` changes the speed governor (clamped by Parent Corner ceiling), `R` resets the kart onto the track, and `Esc` or `P` pauses.
- Gamepads (Xbox, PlayStation, Switch Pro): Left Stick Y or RT/LT for throttle, Right or Left Stick X for steering, A for power-up, Y for camera, LB/RB for speed governor.
- Android tablets and phones: automatic landscape multi-touch twin-stick gimbals plus tappable Power-Up, Speed, Camera, and Pause buttons.

### Command-Line Flags

Pass game flags after `--`:

- `--ci-fast` disables directional shadow rendering for fast software OpenGL runs under `xvfb-run`.
- `--smoke-test` boots `game/scenes/main.tscn`, runs 120 deterministic frames in Quick Race, verifies physics movement and camera/governor switching, prints `SMOKE_TEST_OK`, and exits with code 0.
- `--capture-dir=/abs/path` captures eight `1280 x 720` / `1600 x 720` showcase PNG screenshots covering the title screen, Lessons 1, 3, and 5 (garage parking), Sunny Park Courtyard, Toyroom Circuit, a 4-player power-up race, and Android 20:9 multi-touch HUD.

## RadioMaster and Jumper T12 Controller Setup

SuperKidsKarts supports RadioMaster and Jumper T12 transmitters (EdgeTX and OpenTX) over USB-C on Linux, Windows, macOS, and Android USB-OTG.

1. Power on the transmitter, connect it over USB-C, and pick "USB Joystick (HID)" on the radio screen.
2. On Linux, install the bundled udev rule once so non-root desktop users can read EdgeTX/OpenTX HID devices without `sudo`:

```bash
sudo cp packaging/70-edgetx-t12.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger
```

Unplug and reconnect the transmitter. The rule covers USB IDs `0483:5710`, `1209:4f54`, `0483:5720`, and `1209:4f55`. Windows, macOS, and Android recognise standard EdgeTX HID joysticks automatically.

3. Open "T12 Controller Setup" from the Title or Pause screen and follow the 4-step calibration wizard (Hands Off, Stir Circles, Assign Throttle and Steer, Test Drive). The wizard detects Mode 2 ratcheted vs spring-centred throttles, channel inversion, asymmetric endpoints, deadzone (default 6%), and cubic RC expo (default 30%), saving profiles per controller GUID in `user://t12_profiles.json`.

Default AETR Twin-Stick mapping uses Channel 3 for throttle, Channel 1 for steering, Channel 5 (3-position switch) for speed governor (25% / 45% / 70%), and Channel 6 or Button 0 for power-ups.

## Running Automated Tests and Visual Capture

Import the Godot project once, then run the unified headless test suite (`game/tests/run_tests.gd`), which runs all four test suites (`test_sim.gd`, `test_input.gd`, `test_lessons_net.gd`, and `test_integration.gd`) in isolated processes:

```bash
GODOT_BIN=/path/to/Godot_v4.8-stable_linux.x86_64

"$GODOT_BIN" --headless --path game --import
"$GODOT_BIN" --headless --path game --script res://tests/run_tests.gd
"$GODOT_BIN" --headless --path game -- --smoke-test
```

To capture the eight showcase screenshots on a headless or desktop Linux host:

```bash
xvfb-run -a -s "-screen 0 1280x720x24" \
  "$GODOT_BIN" --path game --rendering-driver opengl3 -- --ci-fast \
  --capture-dir="$PWD/tests/screenshots"
```

Drop `--ci-fast` and `xvfb-run` on a desktop with a hardware GPU to capture full shadows and MSAA.

## Exploring the 7 Engine Spikes

Before building the production game in `game/`, seven playable prototypes were built in `spikes/` against a shared benchmark contract and evaluated in `docs/SPIKE_EVALUATION.md`:

- `spikes/06-godot-4` (Godot 4.8-stable + GDScript, 91.7 / 100 - selected production stack)
- `spikes/07-bun-three-webgpu` (Bun + Three.js + TypeScript, 85.4 / 100)
- `spikes/04-odin-raylib` (Odin + Raylib, 78.5 / 100)
- `spikes/05-zig-raylib` (Zig + Raylib, 75.7 / 100)
- `spikes/01-bloodlang` (Blood + WebGL2 WASM, 73.5 / 100)
- `spikes/03-rust-bevy` (Rust + Bevy, 71.5 / 100)
- `spikes/02-orc-blood` (Orc engine on Blood, 58.8 / 100)

Each spike folder includes its own `README.md`, `BENCHMARK.md`, automated tests, and `screenshot.png`.

## Building 4-Platform Packages

`packaging/build_all.sh` exports native packages for Linux (`x86_64`), Windows (`x86_64`), macOS (universal `arm64` + `x86_64`), and Android (`arm64-v8a` + `x86_64` signed APK) from `game/export_presets.cfg` into `dist/`:

```bash
# Export all four platforms (requires Godot 4.8 export templates, JDK 21, and Android SDK 36)
./packaging/build_all.sh

# Or export a single platform
./packaging/build_all.sh --platform linux
./packaging/build_all.sh --platform android

# Verify every exported artifact (ELF/PE/Mach-O/APK checks, signatures, and headless smoke test)
./packaging/verify_packages.sh --platform all --smoke-test
```

See `packaging/README.md` for full setup details, Android signing keystore variables, and platform installation notes. `.github/workflows/ci-and-package.yml` runs the unified headless test suite, builds and verifies all four packages, runs native smoke tests on Windows and macOS runners, and publishes GitHub Releases on `v*` tags.

## Repository Layout

- `game/` - production Godot 4.8 project (`scenes/main.tscn`, `scripts/{app_main,sim,input,audio,lessons,net,render,ui}`, `tests/`, `export_presets.cfg`)
- `docs/` - game design (`GAME_DESIGN.md`), subsystem API references (`GAME_API.md`, `INPUT_AUDIO_API.md`, `LESSONS_NET_API.md`, `RENDER_API.md`, `UI_API.md`), spike evaluation, and SuperTuxKart audit
- `packaging/` - 4-platform build and verification scripts, Linux `70-edgetx-t12.rules` udev rule, desktop entry, and install guide
- `spikes/` - the 7 playable engine evaluation prototypes
- `tests/screenshots/` - generated `1280 x 720` visual showcase screenshots
- `.github/workflows/` - automated CI and 4-platform release packaging pipeline
