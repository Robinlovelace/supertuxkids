# SuperKidsKarts Gameplay and Architecture Design

SuperKidsKarts is a kid-friendly RC controller trainer and party kart racer inspired by the arcade joy of SuperTuxKart, built from scratch around one core mission: helping kids master real RC car driving (especially with a RadioMaster or Jumper T12 transmitter) before and alongside driving real RC cars outdoors.

## 1. Core RC Learning Problem and Camera Design

### Why Real RC Driving Breaks Standard Kart-Game Habits

In Mario Kart and SuperTuxKart, the camera follows directly behind the kart. Pushing the steering stick right always moves the kart to the right side of the screen.

Real RC driving works from a stationary driver's stand or kerbside viewpoint. Steering is always **car-relative**, not screen-relative:
- When driving away from the stand (`dot(car_fwd, cam_fwd_2d) > 0`), steering right turns the car to the right side of the screen.
- When driving toward the stand (`dot(car_fwd, cam_fwd_2d) < 0`), steering right still turns the car toward its own right front wheel, which moves the car to the **LEFT** side of the screen.

When young drivers first face their RC car coming back toward them, they instinctively steer toward the side of the screen they want the car to move, steering straight into a kerb or their own ankles. SuperKidsKarts builds automatic muscle memory for this mental flip in a calm, forgiving playground.

### Camera Modes

Every track supports three camera modes, switchable live with a button (`C` on keyboard, shoulder or aux switch on controller) except when locked by a specific tutorial lesson.

#### Fixed Overhead (Default for Beginners and Local Multiplayer)

A stationary high-angle viewpoint (70 deg downward pitch, narrow 35 deg perspective FOV or orthographic projection) positioned along the south edge of the track looking slightly north. It frames 100% of the track at all times with zero camera pan or yaw rotation. This gives beginners a rock-solid spatial anchor and lets 2-4 local players race on a single full-resolution screen with zero split-screen confusion.

#### Elevated Driver's Stand (Dynamic Pan and Zoom)

A stationary world-anchored rostrum camera placed beside the south straight (height ~10 m, pitch 32-42 deg, 45 deg FOV), matching a real RC club driver's stand. It gently pans its look-at target and adjusts zoom within tight track bounds to keep active karts comfortable on screen. Critically, the camera never orbits behind the kart. Driving away down the far straight and returning toward the stand reproduces the exact perspective foreshortening and orientation flip of outdoor RC driving.

#### Chase Cam (Optional Transition Toggle)

A classic behind-the-kart camera (distance 4.5 m, height 2.2 m, smooth yaw damping). It serves as a "compare and verify" tool so kids can toggle Chase Cam briefly to confirm that car-left and car-right use the exact same thumb movements, then return to Overhead or Driver's Stand. Chase Cam is disabled for earning 3-star mastery in orientation-reversal tutorial lessons so muscle memory is genuinely tested.

## 2. RC Controller Support (RadioMaster / Jumper T12 and Beyond)

### T12 USB HID Behaviour

RadioMaster T12 and Jumper T12 transmitters running EdgeTX or OpenTX expose a standard USB HID Joystick when plugged in over USB-C and set to "USB Joystick (HID)". Typical output characteristics:
- 4 primary gimbal axes plus up to 4 auxiliary channels (8 axes total), normally mapped from 988-2012 us PWM to signed 16-bit `[-32768, 32767]` or float `[-1.0, 1.0]`.
- Channel order varies by radio default (commonly AETR: Ch1 Aileron, Ch2 Elevator, Ch3 Throttle, Ch4 Rudder, or TAER).
- Throttle sticks on Mode 2 radios are often non-spring-centred (ratcheted) unless modified, whereas right-stick or left-stick steering/elevator axes are spring-centred.
- Auxiliary 2-position and 3-position toggle switches (SA, SB, SC, SD) appear as stepped axes (`-1.0 / 0.0 / +1.0`) or HID buttons.

### Supported Control Presets

1. T12 Twin-Stick Surface (Recommended Mode 2 RC Car Default)
   - Left stick vertical handles throttle and brake/reverse. Right stick horizontal handles steering.
   - Supports both spring-centred throttle (centre = stop, up = forward, down = brake/reverse) and ratcheted throttle (bottom = stop, up = forward, with an optional switch or momentary button for reverse).

2. T12 Mode 2 Left-Stick Combined (or Single-Stick Right)
   - Left stick vertical drives throttle and left stick horizontal (yaw/rudder) drives steering, or both can be mapped to the right stick for single-hand play.
   - Every channel is freely remappable to any detected HID axis.

3. T12 Auxiliary Switch Bindings
   - Any 3-position switch channel (such as Ch5) can bind directly to the Speed Governor (Low / Medium / High), mirroring a real RC transmitter's dual-rate switch.
   - Any 2-position switch or momentary button (such as SH) can trigger a Power-Up or Instant Car Reset.

4. Standard Gamepads (Xbox, PlayStation, Switch Pro)
   - Plug-and-play via OS HID (`linux/joystick.h` / `hidraw` / DirectInput / XInput / IOKit), SDL GameController, Gilrs, or the Web Gamepad API.
   - Default mapping: Left stick Y (or RT/LT triggers) for throttle/brake, Right stick X or Left stick X for steering, A/Cross for power-up, Y/Triangle for camera mode, LB/RB for speed governor step.

5. Keyboard (Desktop Solo and 2-Player Quick Test)
   - Player 1 uses `W/S` or `Up/Down` for throttle and brake/reverse, `A/D` or `Left/Right` for car-relative steering, `Space` for power-up, `C` to cycle camera, `1/2/3/4` (or `G`) for speed governor, and `R` for quick reset.
   - Player 2 in local shared-screen mode uses `I/K` for throttle/brake, `J/L` for steering, and `Right Shift` for power-up.

6. Android Touch Twin-Stick RC Controller
   - Landscape multi-touch HUD recreating the two T12 gimbal wells in the lower left and lower right corners so both thumbs operate simultaneously without lifting.
   - Left well acts as a vertical throttle thumb slider with gentle spring-return-to-centre and a subtle haptic tick at neutral.
   - Right well acts as a horizontal steering thumb slider with a centre notch and Blue/Orange L/R edge tints matching the car's ground arrows.
   - Large thumb-reachable Power-Up button and top-bar Speed Cap pill keep controls clear for small hands.

### Signal Conditioning Pipeline

Every analogue axis passes through a deterministic 5-stage pipeline before reaching kart physics:

```text
raw_axis -> calibrate(min, centre, max) -> invert -> deadzone_rescale -> expo_curve -> dual_rate_cap
```

1. Calibration normalisation maps measured `[min, centre]` to `[-1.0, 0.0]` and `[centre, max]` to `[0.0, +1.0]`, eliminating radio trim drift.
2. Channel inversion applies a per-axis boolean flip (`out = -out`), which is essential because EdgeTX mixers and OS HID drivers frequently invert Y axes.
3. Smooth deadzone is configurable from `0%` to `20%` (default `6%`). Inside `|x| <= dz`, output is `0.0`. Outside, it rescales smoothly via `sign(x) * (|x| - dz) / (1.0 - dz)` so steering never jumps at the deadzone edge.
4. RC expo curve is configurable from `0%` to `80%` (default `30%` for beginners) using `y = (1.0 - expo) * x + expo * x * x * x`. This softens micro-twitching near centre while keeping 100% steering lock at full deflection.
5. Dual-rate and speed governor scales max throttle output (and optionally steering dual-rate `60%-100%`) across 4 stops: `25%`, `45%`, `70%`, `100%`.

### Interactive Calibration Wizard

A 4-step visual wizard takes under 20 seconds and saves a local JSON/TOML profile keyed by controller name/GUID:
1. "Hands off both sticks" captures resting centre values for 0.5 seconds and detects whether throttle rests at bottom or centre.
2. "Stir both sticks in big circles" records actual min and max bounds for every active axis.
3. "Push Throttle UP, then push Steer RIGHT" auto-assigns axis indices and detects whether either axis needs inversion.
4. "Drive test box" displays a live dual-gimbal readout beside a mini kart preview so parent and child verify response before racing.

## 3. Speed, Physics, and Handling

SuperKidsKarts uses a deterministic 2D planar Ackermann bicycle model running at a fixed 60 Hz (or 120 Hz) simulation step. Compared to STK's heavy 3D Bullet raycast vehicle, this gives predictable RC car handling, exact cross-engine parity, and zero wall-snagging bugs.

### World Scale and Kart Geometry

One world unit equals 1 metre in game-world scale, proportioned like a 1:10 RC car viewed on a backyard track. Each kart has a body footprint of length `1.8` units, width `1.15` units, and wheelbase `L = 1.4` units. The visual chassis leans gently into corners (up to 7 deg roll) and pitches subtly on acceleration and braking for expressive arcade personality without disturbing 2D physics determinism.

### Progressive Speed Modes (Governor Stops)

| Mode Name | Governor Cap | Max Forward Speed (u/s) | Max Reverse Speed (u/s) | Forward Accel (u/s^2) | Target Audience |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Training Turtle | 25% | 4.5 | 2.5 | 6.5 | First session, ages 4-6, Lessons 1-3 |
| Backyard Cruiser | 45% | 7.5 | 3.8 | 10.5 | Default learning mode, Lessons 3-6, family races |
| Club Racer | 70% | 11.5 | 5.0 | 15.0 | Confident RC drivers, Figure-8 mastery |
| Turbo | 100% | 15.5 | 6.0 | 20.0 | Fast arcade fun (still readable from overhead) |

Even Turbo (15.5 u/s) is much calmer and easier to track visually than STK's 25-40 m/s speeds.

### Ackermann Steering and Throttle Equations

Let `v` be signed longitudinal speed, `delta` be front wheel angle in radians, `L = 1.4` be wheelbase, and `delta_max = 34 deg` (`0.5934 rad`):
- Front wheels slew smoothly toward `target_delta = steer_input * delta_eff` at up to `4.8 rad/s`, simulating a real RC steering servo and smoothing digital keyboard taps.
- Speed-sensitive steering limit `delta_eff = delta_max / (1.0 + 0.018 * v * v)` prevents twitchy spin-outs at Turbo speed while preserving tight turns at parking speeds.
- Yaw rate integrates via `omega = (v / L) * tan(delta)`. Because `v` is signed, reversing automatically inverts yaw direction just like a real RC car.
- Releasing the throttle stick applies smooth ESC drag braking (`7.0 u/s^2`) so the car comes to a controlled stop instead of coasting into barriers. Pulling down while moving forward applies active braking (`16.0 u/s^2`) and transitions cleanly into reverse once `|v| < 0.3 u/s`.
- On Club Racer and Turbo modes, a subtle lateral slip blend adds playful cornering character without ever spinning out uncontrollably.

### Soft Bouncy Track Borders (Zero Wall Snagging)

Real beginner indoor RC tracks use foam RCP rails or pool-noodle bumpers so kids bounce off cleanly without breaking axles or getting stuck.

Every track boundary is modelled as a smooth signed-distance corridor or rounded capsule wall:
- When a kart's bounding circle or capsule penetrates a barrier, push it cleanly back along the inward normal `n`.
- Decompose velocity into normal (`v_n = dot(v, n)`) and tangential (`v_t = v - v_n * n`) components.
- If moving into the wall (`v_n < 0`), reflect softly with `restitution = 0.35` and retain `75%` of tangential speed so the kart glides around curved bumpers instead of stopping dead.
- If hitting nearly perpendicular at low speed (`|dot(fwd, n)| > 0.85`), apply a gentle aligning yaw nudge toward the wall tangent so a child holding throttle against a wall naturally curves back onto the track rather than pinning nose-first.

The result is zero stuck karts, zero 1.2-second rescue pauses, and zero frustration.

## 4. Interactive Tutorial Mode (RC Driving School)

The tutorial is a first-class mode placed prominently on the title screen ("RC School - Learn to Drive!").

### On-Screen T12 Dual-Stick Gimbal Visualiser

A clean translucent dual-gimbal overlay sits in the bottom HUD:
- The left gimbal box shows a vertical throttle gauge with a green forward zone, neutral bar, and amber brake/reverse zone.
- The right gimbal box shows a horizontal steering gauge with a Blue left tint, centre tick, and Orange right tint.
- A solid bright white/cyan dot tracks the player's real-time stick position.
- A pulsing golden ghost ring with a directional chevron shows the recommended thumb position for the current lesson step (for example, gentle half-throttle up, or steering toward Orange to turn car-right).

### Car-Attached Orientation Aids

To make the orientation flip intuitive rather than abstract:
- Bright white LED headlights at the front and red brake/tail lights at the rear make nose vs tail unmistakable at a glance.
- Two colour-coded ground arcs extend gently from the kart's front corners: a Blue arc on the car's left and an Orange arc on the car's right, matching the Blue/Orange halves of the steering gimbal.
- Whenever the kart faces toward the camera (`dot(car_fwd, cam_fwd_2d) < -0.25`), a friendly pill ("COMING AT YOU - FOLLOW THE CAR COLOURS!") highlights briefly and the headlights brighten.
- As the child progresses through stages, turn arcs fade automatically from 100% opacity -> 50% -> 0% (headlights only) so the child transitions smoothly to real outdoor RC driving without crutches.

### The 6 Progressive Lessons

Each lesson takes 45-90 seconds, gives short encouraging prompts (large readable text plus optional gentle voice-over/TTS), and awards 1 to 3 stars (1 star for completion, 2 stars for smooth control, 3 stars for mastery with minimal wall bumps).

1. Lesson 1: Straight and Stop
   - Drive away from the driver's stand down a wide straight lane and stop neatly inside three glowing green target pads.
   - Teaches smooth throttle feathering rather than slamming 100%, plus using drag brake and gentle reverse to settle on target.
   - Uses Fixed Overhead camera, Training Turtle (25%), 100% ghost stick, and full car arcs.
   - Sample prompt: "Push the left stick up slowly... ease off to stop inside the green star box!"

2. Lesson 2: Gentle Corners
   - Follow a sweeping U-bend and wide chicane while moving away or sideways, collecting floating gold stars along the ideal line.
   - Teaches holding steady partial steering arcs instead of tapping full left/right, combining throttle and steering smoothly.
   - Uses Fixed Overhead camera, 25% or 45% speed, ghost stick, and 100% L/R car arcs.
   - Sample prompt: "Hold a little orange steering to glide smoothly around the big curve!"

3. Lesson 3: The Flip!
   - Drive straight **toward** the driver's stand through 3 staggered wide foam gates across three progressive passes: Pass A uses full Blue/Orange car arcs and an active ghost stick, Pass B fades arcs to 50% with the ghost stick appearing only if drifting off-line, and Pass C uses headlights only (zero ground arcs).
   - Teaches reversed screen left/right when the car heads directly toward the driver.
   - Uses Fixed Overhead (with optional replay in Elevated Driver's Stand) at 25% to 45% speed.
   - Sample prompt: "Car is coming toward you! Look at the headlights and steer toward the Orange side of the car!"

4. Lesson 4: Figure-8 Mastery
   - Complete 3 continuous smooth laps on the Backyard Figure-8 loop without stopping, transitioning smoothly between away and toward sections.
   - Builds continuous fluid mental switching across both clockwise and counter-clockwise turns.
   - Uses Fixed Overhead or Elevated Driver's Stand at Backyard Cruiser (45%), fading ground aids automatically after lap 1.
   - Sample prompt: "Away, turn, toward, turn! Feel the figure-8 rhythm!"

5. Lesson 5: Cone Slalom and Garage Parking
   - Weave slowly through 5 soft knockable foam cones (which tip and bounce harmlessly with a playful boing sound if tapped), then pull forward or reverse cleanly into the painted Driveway Garage bay and hold still for 1.5 seconds.
   - Teaches precision low-speed throttle feathering, reverse steering logic, and spatial judgement.
   - Uses Fixed Overhead at Training Turtle (25%) or Backyard Cruiser (45%).
   - Sample prompt: "Slow and steady around each cone, then park inside the blue garage lines!"

6. Lesson 6: Backyard Fun Race
   - Put everything together in a cheerful 3-lap Backyard Oval race against 2 friendly AI karts ("Pip" and "Bumble") with Turbo Star and Bubble Shield power-ups enabled.
   - Practises safe overtaking and keeping orientation under playful race excitement, backed by gentle AI rubber-banding.
   - Uses Fixed Overhead or Elevated Driver's Stand at Backyard Cruiser (45%). Completing it awards the "Junior RC Driver" badge and unlocks all tracks and modes (parents can also unlock everything anytime from the Parent Corner).

## 5. Multiplayer Mode

### Shared-Screen Single-Camera Local Play (2-4 Players)

Because the camera is stationary, 2 to 4 local players share one crisp, full-resolution view of the track with zero split-screen disorientation:
- Mix any input devices freely, such as Player 1 on a T12 USB transmitter, Player 2 on an Xbox gamepad, and Player 3 on keyboard.
- Each kart has a distinct high-contrast colour palette (Red, Blue, Yellow, Green), bold roof number (`1-4`), matching ground ring, and compact corner HUD card showing lap count and held power-up.
- In Elevated Driver's Stand mode, the camera smoothly frames the bounding box of all active karts within the arena bounds.

### LAN and Multi-Device Play (Desktop + Android Tablets)

For families playing across a laptop and Android tablets on home Wi-Fi:
- One device acts as the authoritative host for the race simulation, avoiding any separate server binary, WAN accounts, or NAT/STUN setup.
- The host broadcasts a UDP LAN beacon (with a short 4-digit room code and local IP fallback) so tablets join in two taps.
- Native devices sync over lightweight UDP packets, with an optional host WebSocket endpoint so browser or hybrid builds can join the exact same room.
- Clients send compact 12-byte input frames (`tick, throttle_i16, steer_i16, buttons_u8`) at 60 Hz, and the host broadcasts compact state snapshots (`tick, kart_id, x, y, yaw, speed, steer, item_state`, roughly 24 bytes per kart) at 20-30 Hz. Clients apply smooth 80 ms interpolation without physics-rollback complexity.

### Kid-Friendly Power-Ups

Four cheerful, visually unmistakable items collected from glowing spinning gift stars on the track:
1. Turbo Star gives a 2.5 s golden speed boost (+35% top speed) with a rainbow star exhaust and a happy synth chime.
2. Bubble Shield wraps the kart in a shimmering soap bubble for 6.0 s, blocking Confetti Slow and gently bouncing close rival karts away with a playful pop sound.
3. Confetti Slow releases a burst of bright party confetti behind the kart (or arcs gently ahead). Driving into it triggers a joyful shower of paper squares and slows the kart to 65% speed for 2.0 s without spinning out or stopping dead.
4. Friendly Magnet projects a sparkling magnetic arc for 3.0 s that gently tugs the kart toward the racer ahead (+15% catch-up speed) and pulls nearby track stars inward, helping trailing kids stay in the fun.

### Subtle Rubber-Banding and Rank Weighting

Inspired by STK's `AIProperties::getSpeedCap` and rank-weighted item tables, catch-up assists stay gentle and fair:
- AI karts dynamically scale speed cap between `0.80` (when >= 15 m ahead of the trailing human) and `1.05` (when >= 15 m behind), keeping races close without teleporting or unfair speed cheats.
- Rank-weighted item probabilities give 1st place Bubble Shield (60%), Confetti Slow (30%), and Turbo Star (10%). Middle pack receives Turbo Star (35%), Bubble Shield (30%), Confetti Slow (20%), and Friendly Magnet (15%). Last place receives Turbo Star (55%), Friendly Magnet (30%), and Bubble Shield (15%).
- An optional Family Catch-Up toggle for human vs human races gives trailing players a mild +8% top-speed assist so a 5-year-old and a parent enjoy photo-finish races together.

## 6. Tracks and Clean Procedural Art Direction

All art targets a crisp, high-contrast, toy-box look built from procedural meshes, clean shaders, and lightweight textures (< 20 MB total game package, zero external SVN binary repos).

### Track 1: Backyard Driveway (Oval and Figure-8)

A sunlit suburban driveway with warm slate paving, bright green lawn, red-and-white foam bumper rails, painted white chalk markings, orange training cones, and a timber RC driver's stand along the south edge.
- Oval layout covers a wide 40 x 26 unit footprint with a generous 6.5-unit road width, a long south home straight ideal for learning away vs toward driving, and a painted side garage bay for Lesson 5.
- Figure-8 layout runs a smooth crossing loop within a 44 x 28 footprint featuring a brightly striped crossover zone (flat marked intersection with gentle crossing cues or optional low-slope overpass).

### Track 2: Sunny Park Courtyard

A warm terracotta and stone plaza surrounded by flowerbeds, soft teal-and-yellow foam kerbs, a sparkling central fountain island, and boost chevron pads. The layout runs ~46 x 30 units (road width 5.5 units) with sweeping S-bends and a wide hairpin. Perimeter trees sit strictly outside camera sightlines so karts are never hidden behind foliage.

### Track 3: Toyroom Circuit

A bright honey-oak playroom floor bordered by giant primary-coloured interlocking building blocks, checkered play-mat straightaways, chalk directional arrows, and oversized toy cones. The layout spans ~44 x 28 units (road width 5.0 units), mixing a fast back straight, sweeping chicane, and tight south turnaround right in front of the driver's stand.

### Declarative Track Schema

Each track lives in a clean JSON or TOML file defining:
- Closed centreline spline control points and per-segment road width.
- Ordered checkpoint gates (`id`, start/end line segment, `is_lap_line`).
- Four start-grid spawn transforms and power-up pad coordinates.
- Camera presets (`overhead_pos/target` and `driver_stand_pos/target`).
- Decorative perimeter props and surface friction tags.

---

## Spike Benchmark Specification

Every engine spike in `spikes/` MUST implement the exact minimum playable RC-kart slice defined below and report the exact benchmark metrics below. This gives a fair, apples-to-apples comparison across Bloodlang, Orc-Blood, and our other bleeding-edge engine candidates.

### Shared Simulation Constants (Use Across All Spikes)

- Window resolution: `1280 x 720` (resizable cleanly, or fixed canvas aspect-fitted).
- Fixed simulation timestep: `60 Hz` (`dt = 1.0 / 60.0 s`, clamped frame delta `<= 0.05 s`).
- Track (Backyard Driveway Oval, plus optional `F` toggle to Figure-8): outer arena `40.0 x 26.0` world units centred at `(0, 0)`, south straight at `y = -9.0`, north straight at `y = +9.0`, straight length `18.0`, semicircular ends radius `9.0`, road width `6.5` units, soft foam border at `+/- 3.25` units from centreline.
- Start/finish line at `(0, -9.0)` with 4 ordered anti-cheat checkpoints spaced evenly around the loop (south, east, north, west).
- Kart geometry and steering: length `1.8`, width `1.15`, wheelbase `L = 1.4`, max steering angle `34 deg` (`0.5934 rad`), servo slew rate `4.8 rad/s`, speed-sensitive factor `0.018`.
- Speed governor stops (`1/2/3/4` or `G`): `25%` (`4.5 u/s`), `45%` (`7.5 u/s`), `70%` (`11.5 u/s`), `100%` (`15.5 u/s`). Default on launch: `45%` (Backyard Cruiser).
- Longitudinal dynamics: acceleration `10.5 u/s^2` (scaled by governor), drag brake `7.0 u/s^2`, active brake `16.0 u/s^2`, reverse cap `50%` of current forward cap.
- Soft border response: normal push-out plus velocity reflection with `restitution = 0.35` and `0.75` tangential retention so the kart never snags or stops dead.
- Orientation classification relative to the stationary south-facing camera looking `+Y` (north): `dot(car_forward_2d, cam_forward_2d) < -0.25` -> `TOWARD (FLIP!)`, `> +0.25` -> `AWAY`, otherwise `SIDEWAYS`.

### Minimum Playable Feature Acceptance Checklist

A spike passes functional acceptance only when ALL 8 items work:

1. Stationary overhead/driver-stand camera launches directly into a fixed overhead or high-isometric view framing the entire track with no blocking menu wall. Pressing `C` cycles between `Fixed Overhead`, `Elevated Driver's Stand`, and `Chase Cam`.
2. Readable track, checkpoints, and soft borders render the Backyard Driveway Oval (visible road surface, grass surround, red/white foam bumpers, painted start/finish line, and 4 checkpoint gates). Crossing checkpoints in order increments lap count and records lap times, while backing over the start line does not count a lap. Driving into any border bounces and glides cleanly without getting stuck.
3. Expressive kart(s) with orientation cues render at least 1 player kart (plus 1 simple looping AI pace kart or Player-2 kart to prove shared-screen readability) featuring bright white headlights, red tail lights, turning front wheels, and colour-coded car-attached L/R turn arrows (Blue = car left, Orange = car right).
4. Authentic car-relative Ackermann steering uses `omega = (v / L) * tan(delta)`. Driving around the south and north straights clearly demonstrates that steering right moves the kart screen-right when heading away and screen-left when heading toward the camera.
5. Live speed governor toggle lets keys `1`, `2`, `3`, `4` (or `G` to cycle) switch speed caps (`25% / 45% / 70% / 100%`) immediately, updating both physics top speed and HUD readout.
6. Input stack supports full keyboard driving (`W/S` or `Up/Down`, `A/D` or `Left/Right`, `R` reset, `C` camera, `1-4`/`G` speed cap) plus real USB HID joystick/gamepad polling wired through deadzone (`6%`), expo (`30%`), and inversion config. On this Linux host, kernel headers `linux/joystick.h` and `linux/hidraw.h` (for native builds) and the Web Gamepad API (for web/Playwright builds) work without extra `-dev` packages. If a bleeding-edge language lacks direct HID bindings, document the exact FFI path and include a virtual T12 input test harness.
7. RC trainer HUD displays a live dual-stick gimbal visualiser (left box = throttle dot, right box = steering dot with Blue/Orange L/R tint), orientation status badge (`AWAY`, `SIDEWAYS`, `TOWARD - FLIP!`), speed in `u/s`, active speed governor mode (`25/45/70/100%`), camera mode name, current lap, checkpoint progress (`CP x/4`), lap timer, and live FPS/frame-time.
8. Automated verification and visual proof provide a reproducible CLI test or scripted run (such as `--smoke-test` under `xvfb-run` or headless Playwright) that steps physics deterministically (verifying checkpoint order, soft-border non-sticking, and orientation-flip math) and captures at least one `1280 x 720` PNG screenshot showing the track, kart(s), headlights/turn arcs, and gimbal HUD.

### Mandatory Benchmark Metrics Contract

Every spike MUST record these metrics in `spikes/<slug>/BENCHMARK.md` (measured on the same local Linux host):

| Metric | Measurement Method | Units / Format |
| :--- | :--- | :--- |
| Cold compile time | Clean build (`rm -rf` build/target dir, then timed build) | Seconds (dev and release) |
| Incremental edit-rebuild time | Change one numeric constant in physics/HUD, then timed rebuild | Seconds (mean of 3 runs) |
| Runtime FPS and frame-time | Steady-state 10-second run at `1280 x 720` (note GPU vs Mesa llvmpipe/SwiftShader) | Avg FPS, avg ms, p99 ms |
| Binary / bundle size | Stripped release binary (or total packaged web/WASM bundle + assets) | MB (exact bytes noted) |
| Code clarity and LOC | Non-blank, non-comment source lines implementing the full spec (`tokei`) | LOC + external dep count |
| T12 USB-HID input viability | Native axis reading, deadzone/expo, hotplug, Android touch support | Pass / Partial / FFI-only + notes |
| Packaging viability: Linux | AppImage / static binary / Flatpak / tarball buildability | Verified / Easy / Hard / Blocked |
| Packaging viability: Windows | Cross-compile or CI path to `.exe` / installer | Verified / Easy / Hard / Blocked |
| Packaging viability: macOS | Universal `.app` / `.dmg` build path | Verified / Easy / Hard / Blocked |
| Packaging viability: Android | APK / AAB build path + multi-touch + USB-OTG HID support | Verified / Easy / Hard / Blocked |
| Developer ergonomics | Compiler errors, hot-reload/debug loop, visual authoring friction | Concise notes |

### Scoring Rubric for Engine Selection

Evaluate completed spikes on weighted fitness for SuperKidsKarts:
- 25% Gameplay feel and visual polish: smooth 60+ FPS, crisp readable overhead visuals, responsive Ackermann handling, clean gimbal HUD.
- 25% Cross-platform packaging (Linux, Windows, macOS, Android): real, low-friction path to ship working builds on all 4 platforms, including Android multi-touch and USB-OTG controller support.
- 20% Iteration velocity: fast incremental rebuilds, clear compiler feedback, straightforward automated screenshot testing.
- 15% RC input, audio, and LAN sync readiness: first-class raw HID joystick/gamepad support, low-latency audio, simple UDP or WebSocket LAN multiplayer.
- 15% Code clarity and long-term maintainability: lean codebase free of fragile glue or unmaintained dependencies.
