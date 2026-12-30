# SuperTuxKart (STK) Codebase Audit

This audit reviews the upstream SuperTuxKart codebase cloned into `/home/robin/.gemini/antigravity/scratch/stk-reference` (outside the SuperKidsKarts repository). The goal is to separate the arcade racing ideas worth keeping from the legacy C++ technical debt and design assumptions that work against young kids learning RC transmitters.

## 1. Codebase Scale and Architecture Overview

SuperTuxKart is a mature, heavily coupled C++ monolith built over two decades on top of customised forks of Irrlicht and Bullet.

Key measured numbers from the shallow clone of `stk-code`:
- `src/` contains 275,170 lines of C++ and headers across 26 subsystems (12 MB).
- `lib/` contains roughly 734,000 lines of vendored C/C++ libraries (33 MB), including forked Irrlicht (167,414 lines), Bullet (79,867 lines), AngelScript (85,346 lines), a custom `graphics_engine` (89,844 lines), `simd_wrapper` (239,057 lines), ENet (6,639 lines), WiiUse (9,584 lines), and MojoAL (5,822 lines).
- `data/` inside `stk-code` takes 58 MB on disk and still cannot run the game alone. As `INSTALL.md` specifies, building STK requires a separate Subversion checkout of `stk-assets` containing the tracks, karts, textures, models, and audio.
- UI code spans 51 `.stkgui` XML screen definitions in `data/gui/screens/` backed by 187 C++ files across `src/states_screens/` and `src/guiengine/`.

Building STK on Linux requires CMake plus more than a dozen native development libraries (OpenAL, Ogg, Vorbis, FreeType, HarfBuzz, libcurl, BlueZ, OpenSSL, mbedTLS, libpng, libjpeg, zlib, SDL2, and optional Shaderc for Vulkan). None of this dependency tree fits a lean, fast-iterating educational RC game.

## 2. Subsystem Findings

### Kart Physics (`src/karts/`, `src/physics/`, `data/kart_characteristics.xml`)

STK models each kart as a 350 kg rigid body driven by a custom Bullet raycast vehicle (`btKart` in `src/physics/btKart.cpp`) stepping at 120 Hz (`data/stk_config.xml`).

Steering uses a speed-indexed turn radius table in `data/kart_characteristics.xml`:
`radius="0:2.0 10:7.5 25:15 45:30"`. `Kart::getMaxSteerAngle` converts that radius to a steering angle scaled by wheelbase (`sin(1 / radius) * wheel_base`). On top of normal steering sits a complex drift system (`src/karts/skidding.cpp`) that separates visual chassis yaw from physical trajectory and awards timed turbo boosts after skidding above `min-speed="10"`.

Top speeds are very fast for young children. Base `max-speed` is 25 m/s (90 km/h), rising to 40 m/s with zippers. Even Easy difficulty scales speed by `*0.6`, which is still 15 m/s (54 km/h) on winding 3D tracks.

Wall collisions are a notable weak point for beginners. In `Kart::crashed` (`src/karts/kart.cpp`, lines 2365-2480), the `IMPULSE_NORMAL` wall bounce branch calculates an impulse vector and then explicitly zeroes it out (`impulse = Vec3(0, 0, 0)` and `m_vehicle->setTimedCentralImpulse(0, impulse)`). The alternative `IMPULSE_TO_DRIVELINE` mode is documented right inside `data/stk_config.xml` as causing severe off-track glitches, including a "zip-along-obstacle" effect. In practice, beginners frequently snag on fences or walls, lose all momentum, or trigger a 1.2-second `RescueAnimation` lift (`src/karts/rescue_animation.cpp`) that interrupts flow and clears attachments.

### Camera System (`src/graphics/camera/`, `src/graphics/irr_driver.cpp`)

STK's camera architecture assumes one trailing chase camera attached to each local player kart:
- `LocalPlayerController` (`src/karts/controller/local_player_controller.cpp`) unconditionally creates a `Camera` bound to its kart (`Camera::createCamera(kart, local_player_id)`).
- `CameraNormal` (`src/graphics/camera/camera_normal.cpp`) places the camera behind the kart (`camera_distance = -2.8 - 5.6 * ratio`) and rotates with both the kart's heading and its visual skid angle (`camera-follow-skid="true"`).
- Spectator modes exist (`CM_SPECTATOR_TOP_VIEW`, `CM_SPECTATOR_TV`, `CM_SPECTATOR_SOCCER`), but they sit behind spectator enum IDs (`>= 2000`), hard-cast `World` to `SoccerWorld` to track a soccer ball, and cannot be used as a normal player driving camera.
- Local multiplayer forces split-screen viewports through `IrrDriver::getSplitscreenWindow` (`src/graphics/irr_driver.cpp`, lines 341-374), slicing the window into grid cells with reduced FOVs (`fov-1="80"`, `fov-2="65"`, `fov-4="75"`).

Because the camera always sits behind the driver, STK never teaches RC orientation reversal. Turning right on screen is always turning right on the stick.

### Input and Gamepad Handling (`src/input/`)

STK reads controllers through SDL2 (`src/input/sdl_controller.cpp`) and translates them into legacy Irrlicht `SEvent::SJoystickEvent` structs, clamping axes and buttons to Irrlicht's internal limits.

Several design choices make STK poorly suited to RC transmitters such as a RadioMaster or Jumper T12 over USB HID:
- `GamepadConfig` (`src/input/gamepad_config.cpp`) maps each direction of an axis as a separate action (`PA_STEER_LEFT`, `PA_STEER_RIGHT`, `PA_ACCEL`, `PA_BRAKE`) rather than treating sticks as continuous signed channels.
- `GamePadDevice::processAndMapInput` (`src/input/gamepad_device.cpp`) clamps +/-32767 to +/-32766 just to distinguish analogue sticks from digital buttons, applies one fixed integer deadzone (default `4096`, about 12.5%), and offers only a single boolean `desensitize` switch (`x * |x|`).
- There is no per-channel min/centre/max calibration wizard (essential for OpenTX/EdgeTX USB HID radios whose endpoints and trim vary), no continuous expo slider, no live dual-rate/speed governor switch binding, and no on-screen stick visualiser.
- `MultitouchDevice` (`src/input/multitouch_device.cpp`) provides discrete virtual buttons and phone tilt/gyroscope steering, not twin-stick RC gimbals.

### Power-ups and Items (`src/items/`, `data/powerup.xml`)

STK implements 10 power-ups (`bubblegum`, `cake`, `bowling`, `zipper`, `plunger`, `switch`, `swatter`, `rubber-ball`, `parachute`, `anchor`) managed by `PowerupManager` (`src/items/powerup_manager.cpp`).

What works brilliantly is the rank-based probability system (`WeightsData` in `data/powerup.xml`). STK interpolates item weights smoothly across race rank and kart count, giving trailing players more speed boosts (`zipper`) and catch-up tools while leaders receive defensive items.

What does not work for young RC learners is the punishing nature of several items:
- `plunger` splashes across the screen for 3 to 4.5 seconds, blocking vision completely (meaningless and annoying in an overhead view).
- `cake` and `bowling` trigger a 1.5-second explosive launch into the air (`explosion duration="1.5"`).
- `swatter` squashes karts to 50% speed for 5 seconds.
- `switch` flips every track item type globally, confusing beginners who are still learning visual cues.

### Tracks, Checkpoints, and Wrong-Way Detection (`src/tracks/`, `src/modes/linear_world.cpp`)

STK's checkpoint and progress architecture is conceptually clean and worth preserving in simplified form:
- `CheckStructure` (`src/tracks/check_structure.hpp`) models an ordered activation graph (`CT_ACTIVATE` gates unlock the `CT_NEW_LAP` finish line, which deactivates itself once crossed). This stops lap cheating without invisible walls.
- `TrackSector` (`src/tracks/track_sector.hpp`) tracks distance along a driveline and lateral offset from the centre line.
- `LinearWorld::checkForWrongDirection` (`src/modes/linear_world.cpp`, lines 1045-1102) compares kart velocity against the local driveline vector. If the angle exceeds 120 degrees for more than 1.0 second (debounced smoothly with a clamped timer), it triggers a clear `WRONG WAY!` message.

The implementation itself is too heavy to reuse: tracks rely on custom quad graphs, Bullet triangle meshes, Blender exporter scripts, XML material tables, and a separate SVN asset library.

### AI Rubber-Banding (`src/karts/controller/ai_properties.cpp`, `skidding_ai.cpp`)

STK implements clean, transparent catch-up balancing for AI opponents via `AIProperties::getSpeedCap` (`src/karts/controller/ai_properties.cpp`, lines 129-136) and distance-to-cap tables in `data/stk_config.xml`:
- On `easy`, `first-speed-cap="-100:1.0 -50:0.9 0:0.85 100:0.65"` slows leading AI karts down to 65% speed when 100 m ahead of the player while keeping trailing AI near 90-100%.
- It avoids unfair speed-cheating above 100% (`stk_config.xml` explicitly notes values > 1 do not exceed max speed), keeping races close without feeling fake.

### Multiplayer (`src/network/`, `NETWORKING.md`)

STK's networking layer is enormous: 68 files in `src/network/` plus 18 protocol files in `src/network/protocols/`. It implements ENet UDP transport, deterministic Bullet state rewinding (`RewindManager` in `src/network/rewind_manager.hpp`), STUN NAT traversal, WAN account validation, AES-GCM/OpenSSL/mbedTLS/CryptoKit encryption wrappers, SQLite ban/stat tables, and a dedicated headless server binary (`-DSERVER_ONLY=ON`).

For SuperKidsKarts (living-room shared-screen play plus simple home Wi-Fi tablet/laptop LAN play), a rewind-based WAN server stack is pure overhead.

### Tutorial and Story Mode (`src/modes/tutorial_world.cpp`, `tutorial_utils.cpp`, `overworld.cpp`)

STK's tutorial support is minimal:
- `TutorialWorld` (`src/modes/tutorial_world.cpp`) is only 55 lines and merely picks the nearest start pad on rescue.
- `TutorialUtils::startTutorial` (`src/modes/tutorial_utils.cpp`) launches a single fixed track (`"tutorial"`) on Easy difficulty with 1 kart.
- On `data/gui/screens/main_menu.stkgui`, the Tutorial button is tucked into a small bottom bar alongside 13 other utility icons (including 6 debug test buttons in the XML), rather than presented as a welcoming first step.
- `data/grandprix/basic_drive.tutorial` still contains stale copy-pasted Grand Prix description text.
- `OverWorld` (`src/modes/overworld.hpp`) is a fun drivable hub for story challenges, but assumes the player already knows how to control a fast kart.

## 3. Keep vs Ditch Decision Matrix

### Worth Keeping Conceptually

- Joyful arcade spirit: bright colours, expressive karts that lean slightly into turns (`lean max="12.0"`), cheerful sound effects, and confetti/star particle bursts.
- Readable tracks with crisp visual landmarks: bold start/finish lines, high-contrast road borders, and unmistakable track flow.
- Ordered anti-cheat checkpoints: simple activation sequence so kids cannot accidentally trigger laps by backing across the start line.
- Debounced wrong-way indicator: friendly directional cue when driving backwards for >= 1 second.
- Rank-weighted fun power-ups: helping trailing players stay engaged while keeping leaders on their toes.
- Distance-based AI speed-cap rubber-banding: slowing ahead AI gently rather than teleporting or cheating above max speed.
- Party multiplayer energy: easy drop-in races for family and friends.

### Technical Debt and Poor Fits to Ditch Completely

- Chase-camera-only assumption and forced split-screen: incompatible with teaching real stationary-view RC driving and unnecessary when everyone can share one clear overhead view.
- Fast, unforgiving speeds (15-40 m/s) and complex drift-boost mechanics: overwhelms kids who are still learning smooth throttle modulation and car-relative steering.
- Massive legacy C++ stack (~1M combined lines across `src/` and vendored `lib/` forks of Irrlicht, Bullet, and AngelScript): slow builds, fragile cross-compilation, and steep maintenance cost.
- Complex 51-screen custom XML GUI (`guiengine`): far too cluttered for a young player or parent setting up a quick practice session.
- Punishing wall snagging and 1.2-second rescue interruptions: replace with smooth, bouncy foam borders where a kart never gets stuck.
- Separate giant SVN asset pipeline (`stk-assets` + custom `.spm` Blender workflow): replace with lean procedural/clean assets that live directly in Git and package cleanly to Linux, Windows, macOS, and Android.
- Hostile or vision-blocking power-ups (`plunger`, explosive `cake`/`bowling`, 5-second `swatter` squash): replace with playful, brief, kid-safe effects.
- Heavy WAN/rollback/STUN/SQLite networking stack: replace with zero-split shared-screen local play plus lightweight host-authoritative LAN/WebSocket sync.
- Barebones single-track tutorial: replace with a structured, interactive 6-lesson RC driving school featuring a live T12 gimbal visualiser.
