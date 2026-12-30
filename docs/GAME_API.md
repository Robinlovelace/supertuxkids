# SuperKidsKarts Pure-Simulation Engine API Reference

This document lists every `class_name`, enum, constant, field, and method signature in `game/scripts/sim/`, together with the coordinate convention, input contract, event format, and LAN binary snapshot layout so `game-input-audio`, `game-lessons-net`, `game-render`, `game-ui`, and `game-integrator` plug in directly.

All six modules extend `RefCounted` using static-typed Godot 4.8 GDScript with zero `Node`, `Node3D`, `SceneTree`, `Input`, or `AudioServer` dependencies.

## Coordinate and Steering Convention

- 2D simulation plane: `+X` is East (screen right from the south camera) and `+Y` is North (screen up / away from the south camera).
- Heading angle `yaw` is in radians: `0.0` faces `+X` (East), `+PI/2` faces `+Y` (North, AWAY), `-PI/2` faces `-Y` (South, TOWARD).
- Car-relative steering input `steer` is in `[-1.0, +1.0]`: `+1.0` steers car-RIGHT (Orange, negative yaw rate when moving forward) and `-1.0` steers car-LEFT (Blue, positive yaw rate when moving forward).
- 3D world conversion helpers in `SimConstants`:
  - `SimConstants.sim_to_world(p: Vector2, elevation: float = 0.0) -> Vector3` returns `Vector3(p.x, elevation, -p.y)`.
  - `SimConstants.world_to_sim(v: Vector3) -> Vector2` returns `Vector2(v.x, -v.z)`.
  - `SimConstants.sim_yaw_to_world_rot_y(sim_yaw: float) -> float` returns `sim_yaw - PI * 0.5` (aligning Godot local `-Z` forward with `forward_2d()`).

---

## 1. `SimConstants` (`game/scripts/sim/sim_constants.gd`)

Authoritative simulation constants, enums, kart colour palettes, and conversion helpers.

### Enums

```gdscript
enum GovernorLevel { TURTLE = 0, CRUISER = 1, CLUB = 2, TURBO = 3 }
enum OrientationState { AWAY = 0, SIDEWAYS = 1, TOWARD = 2 }
enum RaceState { COUNTDOWN = 0, RACING = 1, FINISHED = 2, FREE_DRIVE = 3, TUTORIAL = 4 }
enum ControlType { HUMAN = 0, AI = 1, REMOTE = 2 }
enum CameraMode { FIXED_OVERHEAD = 0, DRIVERS_STAND = 1, CHASE_CAM = 2, FIRST_PERSON = 3 }
enum PowerupType { NONE = 0, TURBO_STAR = 1, BUBBLE_SHIELD = 2, CONFETTI_SLOW = 3, FRIENDLY_MAGNET = 4 }
```

### Key Constants

- Clock: `FIXED_HZ = 60`, `FIXED_DT = 1.0 / 60.0`, `MAX_FRAME_DT = 0.05`.
- Kart geometry and Ackermann steering: `KART_LENGTH = 1.8`, `KART_WIDTH = 1.15`, `WHEELBASE = 1.4`, `KART_RADIUS = 0.62`, `CONE_RADIUS = 0.32`, `MAX_STEER_DEG = 34.0`, `MAX_STEER_RAD = deg_to_rad(34.0)`, `SERVO_SLEW_RATE = 4.8`, `SPEED_STEER_FACTOR = 0.018`.
- Longitudinal ESC dynamics: `DRAG_BRAKE = 7.0`, `ACTIVE_BRAKE = 16.0`, `REVERSE_STOP_THRESHOLD = 0.3`, `REVERSE_ACCEL_RATIO = 0.75`.
- Visual lean bounds: `MAX_ROLL_RAD = deg_to_rad(7.0)`, `MAX_PITCH_RAD = deg_to_rad(5.0)`, `WHEEL_RADIUS = 0.24`.
- Soft foam borders and bumps: `WALL_RESTITUTION = 0.35`, `WALL_TANGENT_RETENTION = 0.75`, `WALL_ALIGN_THRESHOLD = 0.85`, `BOUNCE_DECAY_RATE = 14.0`, `KART_MIN_SEPARATION = KART_RADIUS * 2.05`, `KART_BUMP_IMPULSE = 1.6`, `BUBBLE_BUMP_IMPULSE = 4.2`.
- Speed governor tables (`DEFAULT_GOVERNOR = GovernorLevel.CRUISER`, 45%):
  - `GOVERNOR_PCT = [25, 45, 70, 100]`
  - `GOVERNOR_NAMES = ["Training Turtle", "Backyard Cruiser", "Club Racer", "Turbo"]`
  - `GOVERNOR_SHORT_NAMES = ["Turtle", "Cruiser", "Club", "Turbo"]`
  - `GOVERNOR_MAX_SPEED = [4.5, 7.5, 11.5, 15.5]`
  - `GOVERNOR_MAX_REVERSE = [2.5, 3.8, 5.0, 6.0]`
  - `GOVERNOR_ACCEL = [6.5, 10.5, 15.0, 20.0]`
  - `GOVERNOR_SLIP_FACTOR = [0.0, 0.0, 0.08, 0.14]`
- Orientation thresholds and arc colours: `ORIENTATION_AWAY_DOT = 0.25`, `ORIENTATION_TOWARD_DOT = -0.25`, `ARC_LEFT_COLOR = Color(0.15, 0.56, 0.98)` (Blue), `ARC_RIGHT_COLOR = Color(0.98, 0.52, 0.12)` (Orange).
- Power-up parameters: `ITEM_PAD_RESPAWN_TIME = 4.0`, `ITEM_PICKUP_RADIUS = 1.45`, `TURBO_DURATION = 2.5`, `TURBO_SPEED_MULT = 1.35`, `BUBBLE_DURATION = 6.0`, `CONFETTI_PATCH_DURATION = 8.0`, `CONFETTI_PATCH_RADIUS = 1.65`, `CONFETTI_SLOW_DURATION = 2.0`, `CONFETTI_SPEED_MULT = 0.65`, `MAGNET_DURATION = 3.0`, `MAGNET_SPEED_MULT = 1.15`, `MAGNET_PULL_RADIUS = 5.5`, `BOOST_PAD_DURATION = 1.0`, `BOOST_PAD_SPEED_MULT = 1.25`, `BOOST_PAD_RADIUS = 1.8`.
- Race, AI, and catch-up tuning: `COUNTDOWN_DURATION = 3.0`, `DEFAULT_LAPS = 3`, `MAX_KARTS = 4`, `WRONG_WAY_ANGLE_DEG = 120.0`, `WRONG_WAY_DOT_THRESHOLD = -0.5`, `WRONG_WAY_DEBOUNCE_SEC = 0.6`, `FAMILY_CATCHUP_MULT = 1.08`, `AI_BUDDY_NAMES = ["Pip", "Bumble", "Ziggy", "Sunny"]`, `AI_RUBBERBAND_MIN = 0.80`, `AI_RUBBERBAND_MAX = 1.05`, `AI_RUBBERBAND_DIST = 15.0`.
- Snapshot protocol: `SNAPSHOT_MAGIC = 0x534B`, `SNAPSHOT_VERSION = 1`.

### Static Helpers

- `get_kart_palette(slot_index: int) -> Dictionary` returns `{name, body, accent, trim, ring, number}` for Red (0), Blue (1), Yellow (2), Green (3).
- `get_all_kart_palettes() -> Array[Dictionary]`
- `governor_pct(index: int) -> int`, `governor_name(index: int) -> String`, `governor_short_name(index: int) -> String`
- `governor_max_speed(index: int) -> float`, `governor_max_reverse(index: int) -> float`, `governor_accel(index: int) -> float`, `governor_slip_factor(index: int) -> float`
- `powerup_name(kind: PowerupType) -> String`, `orientation_label(state: OrientationState) -> String`
- `sim_to_world(p: Vector2, elevation: float = 0.0) -> Vector3`, `world_to_sim(v: Vector3) -> Vector2`, `sim_yaw_to_world_rot_y(sim_yaw: float) -> float`

---

## 2. `TrackData` (`game/scripts/sim/track_data.gd`)

Declarative track definitions, uniform 256-sample closed-loop splines, fast exact corridor signed-distance queries, ordered checkpoints, start grids, pads, cones, garage bay pocket, and camera presets.

### Supported Track IDs (`TrackData.TRACK_IDS`)

| Track ID | Display Name | Theme | Arena | Road Width | Key Features |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `backyard_oval` | Backyard Driveway Oval | `backyard` | `40 x 26` | `6.5` | 4 checkpoints, openable south-west garage bay, cones, RC School infield |
| `backyard_figure8` | Backyard Figure-8 | `backyard` | `44 x 28` | `5.5` | Analytical circle-tangent Figure-8, 90-deg striped crossover at `(0, 0)`, 6 checkpoints |
| `sunny_park` | Sunny Park Courtyard | `sunny_park` | `46 x 30` | `5.5` | Central fountain island (`radius 3.8`), north S-bends, wide East hairpin, 5 checkpoints |
| `toyroom_circuit` | Toyroom Circuit | `toyroom` | `44 x 28` | `5.0` | Block borders, checkered north back straight, East chicane, tight south turnaround, 5 checkpoints |

### Inner Data Classes

- `TrackData.SplineSample`: `s: float`, `progress: float`, `pos: Vector2`, `tangent: Vector2`, `normal_left: Vector2`, `road_half_width: float`.
- `TrackData.ProjectionResult`: `s: float`, `progress: float`, `closest_point: Vector2`, `tangent: Vector2`, `distance: float`, `signed_lateral: float`, `inward_normal: Vector2`, `road_half_width: float`, `corridor_sdf: float` (`< 0` inside playable asphalt/garage, `> 0` outside wall), `wall_tangent: Vector2`, `in_garage_bay: bool`.
- `TrackData.CheckpointDef`: `id: int`, `s: float`, `progress: float`, `center: Vector2`, `forward: Vector2`, `p_left: Vector2`, `p_right: Vector2`, `half_width: float`, `is_lap_line: bool`.
- `TrackData.SpawnTransform`: `pos: Vector2`, `yaw: float`, `grid_slot: int`.
- `TrackData.PadDef`: `id: int`, `pos: Vector2`, `yaw: float`, `radius: float`, `s: float`.

### Fields

`track_id: String`, `display_name: String`, `theme: String`, `description: String`, `arena_size: Vector2`, `road_width: float`, `road_half_width: float`, `total_length: float`, `has_crossover: bool`, `crossover_center: Vector2`, `crossover_radius: float`, `fountain_center: Vector2`, `fountain_radius: float`, `driver_stand_pos: Vector2`, `spline_points: PackedVector2Array`, `spline_tangents: PackedVector2Array`, `spline_s: PackedFloat32Array`.

### Methods

- `static get_track_ids() -> Array[String]`
- `static create(id: String) -> TrackData`
- `sample_point(s: float) -> SplineSample`
- `sample_at_progress(progress: float) -> SplineSample`
- `project_point(pos: Vector2) -> ProjectionResult` (global union SDF across entire loop plus open garage bay; used for soft borders and seamless Figure-8 crossover)
- `project_point_with_hint(pos: Vector2, hint_s: float, window_fraction: float = 0.16) -> ProjectionResult` (branch-aware local projection for Figure-8 progress, AI, and wrong-way)
- `set_garage_bay_open(is_open: bool) -> void`, `is_garage_bay_open() -> bool`
- `is_point_in_garage_bay(pos: Vector2, margin: float = 0.0) -> bool`
- `get_checkpoints() -> Array[CheckpointDef]`
- `get_start_grid() -> Array[SpawnTransform]`
- `get_item_pads() -> Array[PadDef]`
- `get_boost_pads() -> Array[PadDef]`
- `get_cones() -> Array[Vector2]`
- `get_garage_bay() -> Dictionary` (`enabled`, `is_open`, `center`, `size`, `entry_yaw`, `open_side`)
- `get_camera_presets() -> Dictionary` (`overhead: {pos, target, fov}`, `drivers_stand: {pos, target, fov, pan_bounds}`, `chase: {distance, height, fov}`, `cam_forward_2d: Vector2`)
- `get_theme_metadata() -> Dictionary` (surface/ground/border colours, border style, crossover/fountain/mat hints for `game-render`)

---

## 3. `KartPhysics` (`game/scripts/sim/kart_physics.gd`)

Pure deterministic Ackermann bicycle physics, soft bouncy foam borders, elastic kart bumps, knockable cones, and orientation classification.

### Inner Classes

#### `KartPhysics.KartInput`

Expected per-kart control structure (also directly compatible with `T12Input.ControlFrame` and plain `Dictionary` maps passed to `RaceWorld.step()`):

- `throttle: float` (`[-1.0, 1.0]`, `+1.0` forward, `-1.0` brake/reverse)
- `steer: float` (`[-1.0, 1.0]`, `-1.0` car-left/Blue, `+1.0` car-right/Orange)
- `powerup_pressed: bool` (rising-edge activation trigger)
- `reset_pressed: bool` (rising-edge quick track reset)
- Static builders: `KartInput.from_values(throttle := 0.0, steer := 0.0, powerup := false, reset := false) -> KartInput`, `KartInput.from_dict(d: Dictionary) -> KartInput`.

#### `KartPhysics.KartState`

- Identity: `kart_id: int`, `display_name: String`, `control_type: SimConstants.ControlType`, `palette_index: int`.
- Kinematics: `pos: Vector2`, `yaw: float`, `speed: float`, `steer_angle: float`, `bounce_vel: Vector2`, `lateral_vel: Vector2`, `last_throttle: float`, `last_steer_input: float`.
- Visual telemetry: `wheel_spin: float`, `roll_rad: float`, `pitch_rad: float`, `braking: bool`.
- Orientation and contacts: `orientation: SimConstants.OrientationState`, `wall_hits: int`, `last_wall_contact: bool`, `cone_hits: int`.
- Race progress: `lap: int`, `checkpoints_cleared: int`, `track_s: float`, `track_progress: float`, `total_race_progress: float`, `rank: int` (`1..4`), `finished: bool`, `finish_time: float`, `lap_timer: float`, `last_lap_time: float`, `best_lap_time: float`, `wrong_way_timer: float`, `is_wrong_way: bool`.
- Power-ups: `held_powerup: SimConstants.PowerupType`, `turbo_timer: float`, `bubble_timer: float`, `confetti_slow_timer: float`, `magnet_timer: float`, `boost_pad_timer: float`, `magnet_target_id: int`.
- Helpers: `forward_2d() -> Vector2`, `right_2d() -> Vector2`, `left_2d() -> Vector2`, `velocity_2d() -> Vector2`, `has_bubble_shield() -> bool`, `is_boosted() -> bool`, `is_slowed() -> bool`, `get_speed_multiplier() -> float`, `reset_at(spawn_pos: Vector2, spawn_yaw: float, start_s: float = 0.0) -> void`.

#### `KartPhysics.ConeState`

- Fields: `cone_id: int`, `home_pos: Vector2`, `pos: Vector2`, `vel: Vector2`, `tipped: bool`, `was_knocked: bool`, `tip_angle: float` (`0.0` upright to `PI/2` tipped), `tip_dir: Vector2`, `hit_cooldown: float`.
- Method: `reset() -> void`.

### Static Methods

- `classify_orientation(car_fwd: Vector2, cam_fwd: Vector2 = Vector2(0.0, 1.0)) -> SimConstants.OrientationState`
- `step_kart(kart: KartState, input: KartInput, track: TrackData, governor_index: int, speed_scale: float = 1.0, dt: float = SimConstants.FIXED_DT, cam_fwd: Vector2 = Vector2(0.0, 1.0)) -> Dictionary` returns `{prev_pos, wall_hit_fresh, wall_impact_speed}`.
- `resolve_soft_borders(kart: KartState, track: TrackData, dt: float) -> Dictionary` returns `{fresh, impact_speed}`.
- `resolve_kart_vs_kart(a: KartState, b: KartState) -> Dictionary` returns `{collided, bubble_bounce, midpoint}`.
- `resolve_kart_vs_cone(kart: KartState, cone: ConeState) -> bool`
- `step_cones(cones: Array[ConeState], track: TrackData, dt: float) -> void`

---

## 4. `PowerupSystem` (`game/scripts/sim/powerup_system.gd`)

Deterministic gift-star pickups (4.0 s respawn), rank-weighted item rolls, boost chevron pads, and all 4 kid-friendly power-ups.

### Inner Classes

- `PowerupSystem.ItemPadState`: `pad_id: int`, `home_pos: Vector2`, `pos: Vector2`, `active: bool`, `respawn_timer: float`, `reset() -> void`.
- `PowerupSystem.ConfettiPatchState`: `patch_id: int`, `owner_kart_id: int`, `pos: Vector2`, `radius: float`, `remaining_time: float`, `grace_timer: float`.

### Fields and Methods

- Fields: `enabled: bool`, `allowed_powerups: Array[SimConstants.PowerupType]` (empty enables all 4; restrict for Lesson 6), `item_pads: Array[ItemPadState]`, `confetti_patches: Array[ConfettiPatchState]`, `rng: RandomNumberGenerator`.
- `set_seed(seed_val: int) -> void`
- `set_allowed_powerups(types: Array[SimConstants.PowerupType]) -> void`
- `setup_from_track(track: TrackData) -> void`, `reset() -> void`
- `static get_rank_weights(rank: int, total_karts: int) -> Dictionary`
- `roll_powerup_for_rank(rank: int, total_karts: int) -> SimConstants.PowerupType`
- `activate_powerup(kart: KartPhysics.KartState, all_karts: Array[KartPhysics.KartState], sim_tick: int, events: Array[Dictionary]) -> bool`
- `step(karts: Array[KartPhysics.KartState], track: TrackData, dt: float, sim_tick: int, events: Array[Dictionary]) -> void`

---

## 5. `AIDriver` (`game/scripts/sim/ai_driver.gd`)

Friendly named AI buddies (`"Pip"`, `"Bumble"`, `"Ziggy"`, `"Sunny"`) with pure-pursuit Ackermann steering, lane variation, confetti hazard avoidance, power-up usage, and gentle rubber-banding (`0.80` to `1.05`).

### Fields and Methods

- Fields: `kart_id: int`, `buddy_name: String`, `base_lane_offset: float`, `lane_phase: float`, `lookahead_base: float`, `base_skill: float`, `powerup_hold_timer: float`, `last_rubberband_scale: float`.
- Constructor: `_init(p_kart_id: int = 0, p_buddy_index: int = 0, p_custom_name: String = "")`
- `compute_rubberband_scale(ai_kart: KartPhysics.KartState, all_karts: Array[KartPhysics.KartState], track: TrackData) -> float`
- `compute_input(kart: KartPhysics.KartState, track: TrackData, powerups: PowerupSystem, all_karts: Array[KartPhysics.KartState], dt: float = SimConstants.FIXED_DT) -> KartPhysics.KartInput`

---

## 6. `RaceWorld` (`game/scripts/sim/race_world.gd`)

Authoritative pure-simulation world managing karts, track, cones, power-ups, AI drivers, countdown, ordered anti-cheat checkpoints, debounced wrong-way detection, standings, family catch-up, SFX/VFX event queue, and LAN snapshots.

### Fields

`track: TrackData`, `karts: Array[KartPhysics.KartState]`, `ai_drivers: Dictionary` (`int -> AIDriver`), `cones: Array[KartPhysics.ConeState]`, `powerups: PowerupSystem`, `race_state: SimConstants.RaceState`, `governor_index: int`, `target_laps: int`, `family_catchup_enabled: bool`, `sim_tick: int`, `race_elapsed: float`, `countdown_timer: float`, `camera_forward_2d: Vector2`, `events: Array[Dictionary]`.

### Setup and Control Methods

- `setup_race(track_id: String, kart_configs: Array[Dictionary], mode: SimConstants.RaceState = SimConstants.RaceState.COUNTDOWN, laps: int = SimConstants.DEFAULT_LAPS) -> void`
  Each entry in `kart_configs` accepts optional keys `"name": String`, `"control_type": SimConstants.ControlType`, and `"palette_index": int`.
- `setup_quick_race(track_id: String = "backyard_oval", human_count: int = 1, ai_count: int = 2, laps: int = SimConstants.DEFAULT_LAPS, start_countdown: bool = true) -> void`
- `setup_free_drive(track_id: String = "backyard_oval", human_count: int = 1) -> void`
- `setup_tutorial(track_id: String = "backyard_oval") -> void`
- `reset_race() -> void`
- `set_cones(positions: Array[Vector2]) -> void`, `reset_cones() -> void`
- `set_governor(index: int) -> void`, `cycle_governor() -> void`
- `set_family_catchup(is_enabled: bool) -> void`
- `set_garage_bay_open(is_open: bool) -> void`
- `set_camera_forward_2d(fwd: Vector2) -> void`
- `get_kart(kart_id: int) -> KartPhysics.KartState`
- `get_ai_driver(kart_id: int) -> AIDriver`
- `reset_kart_to_track(kart_id: int) -> void`
- `get_standings() -> Array[KartPhysics.KartState]`

### Simulation Tick and Event Queue

- `step(inputs_by_kart_id: Dictionary = {}, dt: float = SimConstants.FIXED_DT) -> void`
  `inputs_by_kart_id` maps `int kart_id` to any of `KartPhysics.KartInput`, `T12Input.ControlFrame`, or a `Dictionary` with keys `throttle`, `steer`, `powerup_pressed`, `reset_pressed`.
- `consume_events() -> Array[Dictionary]` and alias `drain_events() -> Array[Dictionary]` return all queued events and clear the queue.
- `peek_events() -> Array[Dictionary]` and `clear_events() -> void`.

Every queued event dictionary has the exact shape:

```gdscript
{
	"tick": int,          # simulation tick number
	"kind": String,       # matches SoundSynth SFX names directly
	"kart_id": int,       # -1 for global events such as countdown
	"pos": Vector2,       # 2D sim position for 3D VFX spawning
	"vfx": String,        # visual hint for game-render
	"extra": Dictionary,  # event-specific fields (lap, checkpoint, powerup, countdown_num)
}
```

Emitted `"kind"` values match `SoundSynth` directly: `"bumper_boing"`, `"cone_boing"`, `"star_collect"`, `"checkpoint_ding"`, `"lap_fanfare"`, `"countdown_beep"`, `"countdown_go"`, `"turbo_whoosh"`, `"bubble_pop"`, `"confetti_pop"`, `"magnet_hum"`.

### Compact Binary LAN Snapshot Methods

- `pack_snapshot() -> PackedByteArray`
- `apply_snapshot(data: PackedByteArray) -> bool`

Wire format (little-endian `StreamPeerBuffer`, ~119 bytes for 4 karts + 6 item pads + 1 confetti patch):
- Header (15 bytes): `u16 magic (0x534B)`, `u8 version (1)`, `u32 sim_tick`, `u8 race_state`, `u8 governor_index`, `u8 track_index`, `u16 countdown_ms`, `u16 race_elapsed_cs`, `u8 kart_count`.
- Per kart (25 bytes): `u8 kart_id`, `s16 pos.x*100`, `s16 pos.y*100`, `s16 yaw*10000`, `s16 speed*100`, `s16 steer_angle*10000`, `u8 lap`, `u8 checkpoints_cleared`, `u8 rank`, `u8 held_powerup`, `u8 flags`, `u8 turbo_ds`, `u8 bubble_ds`, `u8 confetti_slow_ds`, `u8 magnet_ds`, `u8 boost_pad_ds`, `s16 roll_mrad`, `s16 pitch_mrad`.
- Item pads (3 bytes): `u8 pad_count`, `u16 active_bitmask`.
- Confetti patches (`1 + 5*N` bytes): `u8 patch_count`, then per patch `s16 x*100`, `s16 y*100`, `u8 remaining_ds`.

---

## Integration Example (`game-integrator` / `game-lessons-net`)

```gdscript
var world := RaceWorld.new()
world.setup_quick_race("backyard_figure8", 1, 2, 3, true)
world.set_governor(SimConstants.GovernorLevel.CRUISER)

# Inside _physics_process(delta):
var frame: T12Input.ControlFrame = t12_input.poll_slot(0)
if frame.governor_direct >= 0:
	world.set_governor(frame.governor_direct)
elif frame.governor_cycle:
	world.cycle_governor()
elif frame.governor_step != 0:
	world.set_governor(world.governor_index + frame.governor_step)

world.step({0: frame}, SimConstants.FIXED_DT)
var evs: Array[Dictionary] = world.consume_events()
sound_synth.consume_sim_events(evs)
renderer.sync_from_world(world, evs)
```

## Headless Verification

```bash
$GODOT_BIN --headless --path game --import
$GODOT_BIN --headless --path game --script res://tests/test_sim.gd
```
