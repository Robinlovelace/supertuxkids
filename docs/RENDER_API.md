# SuperKidsKarts 3D Renderer and Camera API Reference

This document specifies the exact `class_name`, constants, method signatures, and data contracts in `game/scripts/render/` so `game-integrator` and downstream tests plug directly into the procedural 3D world, kart/VFX renderer, and multi-mode RC camera rig.

All three modules extend `Node3D`, use static-typed Godot 4.8 GDScript targeting the `GL Compatibility` renderer, require zero external `.tscn`/texture/font assets, and run cleanly both inside a live `SceneTree` and during headless verification.

## Visual Polish and `--ci-fast` Support

- Warm toy-box daylight lighting uses neutral-warm ambient bounce (`AMBIENT_SOURCE_COLOR`), soft directional shadows (`SHADOW_ORTHOGONAL`), natural sunlit mowed lawn tones, and matte charcoal asphalt (`roughness >= 0.88`, specular disabled) to eliminate blue sky glare.
- Zero overlapping floating 3D checkpoint text labels: checkpoints render as crisp translucent ground strips paired with flanking pole light beacons (emerald green when passed, pulsing gold for next target, soft white for upcoming).
- Software CI fast mode (`fast_mode = true` or `set_fast_mode(true)`) disables directional shadow rendering on `TrackRenderer` and kart shadow casting on `KartRenderer` without altering scene layout, camera framing, or colour contrast.

---

## 1. `CameraRig` (`game/scripts/render/camera_rig.gd`)

`class_name CameraRig` (`extends Node3D`)

Owns the active `Camera3D` (`MainCamera`) and implements all four RC camera modes with smooth exponential transitions.

### Mode Constants

Matches `SimConstants.CameraMode` directly:

- `CameraRig.MODE_FIXED_OVERHEAD = 0` (`SimConstants.CameraMode.FIXED_OVERHEAD`) - Default. Stationary high-angle overhead viewpoint framing 100% of the active track from `TrackData.get_camera_presets()["overhead"]` with zero pan or yaw rotation. Automatically widens vertical FOV slightly on narrower-than-16:9 tablets so horizontal track borders never clip.
- `CameraRig.MODE_DRIVER_STAND = 1` (alias `MODE_DRIVERS_STAND = 1`, `SimConstants.CameraMode.DRIVERS_STAND`) - Stationary world-anchored elevated rostrum on the south edge (`presets["drivers_stand"]["pos"]`). Gently pans look-at target within `pan_bounds` and adjusts FOV (`38..62 deg`) to frame all active `HUMAN` karts (1-4 players) comfortably. Never orbits behind a kart.
- `CameraRig.MODE_CHASE_CAM = 2` (`SimConstants.CameraMode.CHASE_CAM`) - Classic behind-the-primary-kart camera (`CHASE_DISTANCE = 4.5`, `CHASE_HEIGHT = 2.2`, smooth yaw damping) for compare-and-verify RC orientation learning.
- `CameraRig.MODE_FIRST_PERSON = 3` (`SimConstants.CameraMode.FIRST_PERSON`) - Cockpit/bonnet First-Person (FPV) camera mounted on the primary kart (`FPV_HEIGHT = 1.08`, `FPV_FOV = 70.0 deg`, `FPV_NEAR = 0.12`, subtle damped chassis roll/pitch feel) framing the front nose, white racing stripe, turning front wheels, headlight beams, and track ahead with zero positional lag.

### Public Methods

- `set_track(track: TrackData) -> void`
  Loads `overhead`, `drivers_stand`, `chase`, and `cam_forward_2d` presets from `track.get_camera_presets()` and snaps stationary modes cleanly to the new track bounds.
- `cycle_mode(chase_allowed: bool = true) -> int`
  Cycles `FIXED_OVERHEAD -> DRIVER_STAND -> CHASE_CAM -> FIRST_PERSON -> FIXED_OVERHEAD` (or skips both `CHASE_CAM` and `FIRST_PERSON` when `chase_allowed == false`, e.g. Lesson 3 mastery). Returns the new mode integer.
- `set_mode(mode: int, immediate: bool = false) -> void`
  Switches directly to mode `0`, `1`, `2`, or `3`. Pass `immediate = true` to snap without transition blending.
- `sync_mode_forward(karts: Array, primary_idx: int = 0) -> void`
  Immediately synchronises the cached 2D camera forward vector after switching modes without skipping smooth camera transitions.
- `snap_to_target(karts: Array = [], primary_idx: int = 0) -> void`
  Immediately snaps the camera pose to the active mode's target (useful after track changes or race resets).
- `update_camera(dt: float, karts: Array, primary_idx: int = 0) -> void`
  Updates camera transform, look-at target, FOV, near clip, and cached 2D forward vector smoothly each frame. Accepts both typed `Array[KartPhysics.KartState]` (such as `world.karts`) and untyped `Array`.
- `get_camera_forward_2d() -> Vector2`
  Returns the normalised 2D simulation-plane forward vector for `RaceWorld.set_camera_forward_2d(...)` and `AWAY` / `SIDEWAYS` / `TOWARD` classification. In `MODE_FIRST_PERSON`, this aligns with the primary kart's forward heading so orientation stays `AWAY`.
- `get_mode() -> int`
  Returns the active mode index (`0..3`).
- `get_mode_name() -> String`
  Returns `"Fixed Overhead"`, `"Elevated Driver's Stand"`, `"Chase Cam"`, or `"First Person"` (from `SimConstants.CAMERA_MODE_NAMES`).
- `get_camera() -> Camera3D`
  Returns the owned `Camera3D` child node.

---

## 2. `TrackRenderer` (`game/scripts/render/track_renderer.gd`)

`class_name TrackRenderer` (`extends Node3D`)

Procedurally constructs all four track layouts across all three visual themes and synchronises dynamic world elements and tutorial markers every frame.

### Supported Layouts and Themes

1. `backyard_oval` (`theme: "backyard"`): natural mowed lawn stripes, matte charcoal asphalt ribbon, bevelled red-and-white foam bumper rails, wooden perimeter fence, checkered start/finish line and slim start gantry, painted blue Driveway Garage bay (whose south doorway bumper hides automatically whenever `world.track.is_garage_bay_open()` is `true`), painted blue-and-white `RC SCHOOL` infield mat, timber RC driver's stand with two animated drivers holding mini transmitters, and perimeter trees outside sightlines.
2. `backyard_figure8` (`theme: "backyard"`): continuous spline asphalt ribbon with a flat 90-degree striped crossover diamond pad (zero Z-fighting, automatic corridor-SDF border openings at all four intersection entries), perimeter fence, timber driver's stand with two animated drivers, boost chevrons, and gift-star pads.
3. `sunny_park` (`theme: "sunny_park"`): mowed park lawn framing a warm stone-tile courtyard plaza, paved park track, teal-and-yellow foam kerbs, lush multi-colour flowerbeds, sparkling turquoise central fountain island with animated concentric ripple rings and arcing water droplets, boost chevron pads, and perimeter park trees strictly outside sightlines.
4. `toyroom_circuit` (`theme: "toyroom"`): warm honey-oak wood-plank playroom floor, playroom baseboards, giant primary-coloured interlocking building-block borders with circular cylindrical studs on top, stacked corner block towers, checkered play-mat north back straightaway, painted white chalk directional arrows, and oversized toy cones.

### Public Methods

- `build_track(track: TrackData, fast_mode: bool = false) -> void`
  Clears any previous track and procedurally builds lighting, ground, road ribbon, markings, borders, checkpoints, start gantry, boost pads, driver's stand, theme landmarks, and dynamic object pools.
- `sync_world(world: RaceWorld, lesson_markers: Array = [], time_s: float = 0.0) -> void`
  Updates all dynamic track elements each visual frame:
  - Driveway Garage bay doorway bumper open/closed visibility from `world.track.is_garage_bay_open()`.
  - Checkpoint pole light beacons and ground strips from the primary human kart's `checkpoints_cleared` (emerald green passed, pulsing gold next, soft white upcoming).
  - Animated cyan-to-gold travelling wave on boost chevron pads.
  - Spinning tilted 3D golden gift stars over `world.powerups.item_pads` (tracks live `pad.pos` for Friendly Magnet pull, hides while respawning, grows back in the final `0.55 s`, hides cleanly when `world.powerups.enabled == false`).
  - Dynamic pool of knockable orange-and-white safety cones synced to `world.cones` (tilts cleanly along `cone.tip_dir` by `cone.tip_angle` with decaying wobble while sliding).
  - Dynamic pool of party `ConfettiPatchState` scattered paper-square clusters synced to `world.powerups.confetti_patches`, fading smoothly during their final `1.4 s`.
  - Pooled tutorial `lesson_markers` visuals.
  - Subtle head-tracking/bobbing animation on the two RC drivers and animated water rings/droplets on the Sunny Park fountain.
- `set_fast_mode(enabled: bool) -> void`
  Enables or disables directional shadows cleanly at runtime without rebuilding the track.
- `get_sun_light() -> DirectionalLight3D`
  Returns the active primary `DirectionalLight3D`.
- `clear_track() -> void`
  Frees all track geometry and resets dynamic pools.

### Expected `lesson_markers` Dictionary Schema

`sync_world()` accepts an `Array` (including `Array[Dictionary]` from `LessonManager.get_world_markers()`) where each dictionary uses these keys (all optional with safe defaults):

| Key | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `"type"` | `String` | `"stop_pad"` | One of `"stop_pad"` (pulsing green target pad), `"star"` (rotating floating gold star), `"gate"` (wide foam posts + glowing ground line), or `"garage"` (pulsing rectangular bay outline + corner beacons). Aliases `"beacon"` and `"target"` map to `"stop_pad"`. |
| `"pos"` | `Vector2` | `Vector2.ZERO` | 2D simulation-plane centre position. |
| `"yaw"` | `float` | `0.0` | 2D simulation-plane forward heading in radians (converted via `SimConstants.sim_yaw_to_world_rot_y()`). |
| `"radius"` | `float` | `1.5` | Pad radius (`"stop_pad"`) or scale hint (`"star"`). |
| `"width"` | `float` | `4.2` | Gate span between posts (`"gate"`) or bay width perpendicular to `yaw` (`"garage"`). |
| `"depth"` | `float` | `2.8` | Bay depth parallel to `yaw` (`"garage"`). Alternatively pass `"size": Vector2(width, depth)`. |
| `"active"` | `bool` | `true` | Highlights the current active target with pulsing glow. |
| `"done"` | `bool` | `false` | Turns completed pads/gates/garage calm emerald and hides collected `"star"` markers. |
| `"hold_progress"` | `float` | `0.0` | Optional `0.0..1.0` fill indicator for Lesson 1 stop-pad hold and Lesson 5 garage hold. |

---

## 3. `KartRenderer` (`game/scripts/render/kart_renderer.gd`)

`class_name KartRenderer` (`extends Node3D`)

Dynamically manages procedural 3D toy RC kart visuals and power-up VFX for up to 4 racers (`world.karts`).

### Kart Visual Features

- Chunky toy RC car silhouette styled from `SimConstants.get_kart_palette(kart.palette_index)` (Red `#1`, Blue `#2`, Yellow `#3`, Green `#4`): sculpted body tub, nose cone, foam bumpers, sidepods, white centre racing stripe, razor-sharp procedural `128 x 128` `ImageTexture` roof number roundel (`1-4`), helmeted driver with dark visor, black roll bar, rear spoiler with endplates, and a swaying silver RC antenna whip with a coloured tip.
- Four chunky spoked tyres outside the chassis lean pivot: front two turn visibly with `kart.steer_angle` and all four spin with `kart.wheel_spin`.
- Decoupled arcade chassis lean from `kart.roll_rad` and `kart.pitch_rad`.
- Bright emissive white LED headlights plus translucent additive twin light cones (`BLEND_MODE_ADD`) extending forward onto the track, brightening noticeably when `kart.orientation == SimConstants.OrientationState.TOWARD`.
- Emissive red rear tail/brake lights that flare brightly when `kart.braking` is `true` or `kart.speed < -0.1`.
- White-outlined curved car-attached ground turn arcs (`SimConstants.ARC_LEFT_COLOR` Blue on car-left, `SimConstants.ARC_RIGHT_COLOR` Orange on car-right) shown on `HUMAN` karts with explicit `render_priority` layering, smoothly modulated by `turn_arc_opacity` (`1.0 -> 0.5 -> 0.0`) and scaling/brightening on the actively steered side.
- Matching coloured ground ring beneath each kart for 2-4P shared-screen clarity.
- All four power-up VFX driven directly from `KartState` timers:
  1. `TURBO_STAR` (and boost pads): flickering twin golden rear exhaust flames plus a 5-star waving rainbow trail.
  2. `BUBBLE_SHIELD`: translucent iridescent fresnel soap-bubble sphere (`ShaderMaterial`) gently pulsing around the kart and flashing softly during its final `1.2 s`.
  3. `CONFETTI_SLOW`: 16 colourful fluttering confetti flakes swirling above and around the slowed kart.
  4. `FRIENDLY_MAGNET`: inward-pulsing cyan/magenta magnetic field rings plus a world-space arched cyan/magenta energy orb beam pointing toward `world.get_kart(kart.magnet_target_id)`.

### Public Methods

- `sync_karts(world: RaceWorld, turn_arc_opacity: float = 1.0, time_s: float = 0.0) -> void`
  Spawns, updates, or hides up to 4 kart visuals (rebuilding cleanly if a slot's `palette_index` changes) and synchronises all orientation cues and power-up VFX.
- `set_first_person_kart(kart_id: int) -> void`
  Hides cockpit/rear blocking meshes (seat, driver helmet, visor, roll bar, rear spoiler, and antenna) ONLY on the active First-Person kart while keeping the front bonnet, turning front wheels, headlights, ground ring, and turn arcs visible, and keeps Bubble Shield / Confetti / Magnet VFX clear of the cockpit lens. Passing `-1` restores all hidden meshes immediately.
- `get_first_person_kart() -> int`
  Returns the active First-Person `kart_id`, or `-1` when disabled.
- `set_fast_mode(enabled: bool) -> void`
  Disables kart shadow casting when `enabled == true` for `--ci-fast` software rendering.
- `get_kart_node(kart_id: int) -> Node3D`
  Returns the root `Node3D` for a given `kart_id`, or `null` if not currently built.
- `clear_karts() -> void`
  Removes and frees all active kart visuals and magnet energy arcs.

---

## Integration Example (`app_main.gd`)

```gdscript
var camera_rig := CameraRig.new()
var track_renderer := TrackRenderer.new()
var kart_renderer := KartRenderer.new()
add_child(camera_rig)
add_child(track_renderer)
add_child(kart_renderer)

# When starting a track or lesson:
track_renderer.build_track(world.track, ci_fast_mode)
kart_renderer.set_fast_mode(ci_fast_mode)
camera_rig.set_track(world.track)
camera_rig.snap_to_target(world.karts, 0)

# Inside _process(delta):
elapsed_s += delta
camera_rig.update_camera(delta, world.karts, 0)
world.set_camera_forward_2d(camera_rig.get_camera_forward_2d())

var markers: Array = lesson_hud.world_markers if lesson_hud != null else []
var arc_opacity: float = lesson_hud.turn_arc_opacity if lesson_hud != null else user_arc_opacity
track_renderer.sync_world(world, markers, elapsed_s)
kart_renderer.sync_karts(world, arc_opacity, elapsed_s)
```
