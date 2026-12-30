# SuperKidsKarts Lessons and LAN Multiplayer API Reference

This document specifies all classes, enums, constants, signals, fields, methods, world marker schemas, and wire protocols implemented in:

- `game/scripts/lessons/lesson_manager.gd` (`class_name LessonManager`, extends `RefCounted`)
- `game/scripts/net/lan_multiplayer.gd` (`class_name LanMultiplayer`, extends `RefCounted`)

Both modules are pure static-typed Godot 4.8 GDScript with zero `Node`, `SceneTree`, `Input`, or `DisplayServer` dependencies, and align directly with `RaceWorld`, `TrackRenderer`, `KartRenderer`, `HudOverlay`, `MenuUI`, and `SoundSynth`.

---

## 1. `LessonManager` (`game/scripts/lessons/lesson_manager.gd`)

Drives all 6 progressive interactive RC Driving School lessons on top of `RaceWorld`, computes real-time dynamic ghost-stick guidance, exposes 3D world markers for `TrackRenderer`, emits canonical `SoundSynth` SFX events, and persists progress to JSON.

### Constants

- `LESSON_COUNT: int = 6`
- `MAX_TOTAL_STARS: int = 18`
- `DEFAULT_PROGRESS_PATH: String = "user://progress.json"`
- `PROGRESS_VERSION: int = 1`
- Lesson tuning: `L1_STOP_SPEED_MAX = 0.4`, `L1_HOLD_DURATION_SEC = 0.6`, `L1_PAD_RADIUS = 2.05`, `L2_STAR_PICKUP_RADIUS = 1.75`, `L3_GATE_WIDTH = 3.4`, `L3_OFFLINE_LAT_THRESHOLD = 0.85`, `L3_OFFLINE_YAW_THRESHOLD = 0.26`, `L5_SLALOM_GATE_WIDTH = 2.4`, `L5_GARAGE_SPEED_MAX = 0.35`, `L5_GARAGE_HOLD_SEC = 1.5`.

### The 6 Progressive Lessons

| ID | Title | Track | Default Speed | Turn Arcs & Ghost Stick | Objective & Completion |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | Lesson 1: Straight and Stop | `backyard_oval` | Turtle (25%) | 100% arcs + ghost always on | Stop inside 3 glowing green stop pads (`\|v\| < 0.4 u/s` for `0.6 s` each) |
| 2 | Lesson 2: Gentle Corners | `backyard_oval` | Turtle (25%) | 100% arcs + ghost always on | Collect 8 floating gold stars along a sweeping curve and chicane |
| 3 | Lesson 3: The Flip! | `backyard_oval` | Turtle (25%) | Pass A: 100% + ghost, Pass B: 50% + off-line ghost only, Pass C: 0% + no ghost | 3 passes heading TOWARD south driver's stand through 3 staggered wide foam gates (9 gates total); Chase Cam blocked for 3-star mastery |
| 4 | Lesson 4: Figure-8 Mastery | `backyard_figure8` | Cruiser (45%) | Auto-fade across laps: Lap 1 = 100%, Lap 2 = 50%, Lap 3 = 0% | Complete 3 continuous smooth Figure-8 laps |
| 5 | Lesson 5: Cone Slalom & Garage | `backyard_oval` (garage bay open) | Turtle (25%) | 65% arcs + early turn-in slalom & parking ghost | Weave around 5 knockable centreline foam cones (bumping a cone never fails the child), then drive or reverse into the painted blue garage bay and hold (`\|v\| < 0.35 u/s`) for `1.5 s` |
| 6 | Lesson 6: Backyard Fun Race | `backyard_oval` | Cruiser (45%) | 0% arcs, no ghost | 3-lap race vs AI buddies `"Pip"` and `"Bumble"` with `allowed_powerups = [TURBO_STAR, BUBBLE_SHIELD]`; awards `"Junior RC Driver"` badge |

### Inner Class: `LessonManager.LessonHudState` (`extends RefCounted`)

Directly accepted by `HudOverlay.update_hud(..., lesson_hud, ...)` and `TrackRenderer.sync_world(world, lesson_hud.world_markers, time_s)`:

| Field | Type | Description |
| :--- | :--- | :--- |
| `lesson_id` | `int` | Active lesson ID (`1..6`) |
| `title` | `String` | Display title (e.g. `"Lesson 3: The Flip!"`) |
| `prompt_text` | `String` | Main kid-friendly instruction banner text |
| `sub_prompt` | `String` | Secondary progress / tip text |
| `step_progress` | `float` | Smooth overall progress in `[0.0, 1.0]` |
| `objectives_done` | `int` | Completed count (pads, stars, gates, laps, or slalom + garage) |
| `objectives_total` | `int` | Total objectives for active lesson |
| `turn_arc_opacity` | `float` | Recommended car-attached L/R turn arc opacity (`0.0..1.0`) for `KartRenderer` |
| `ghost_active` | `bool` | Whether the pulsing golden ghost ring should appear on the HUD gimbals |
| `ghost_throttle` | `float` | Recommended throttle in `[-1.0, 1.0]` computed dynamically from player pose |
| `ghost_steer` | `float` | Recommended car-relative steer in `[-1.0, 1.0]` (`< 0` Blue/car-left, `> 0` Orange/car-right; flips naturally when driving TOWARD the stand) |
| `chase_cam_allowed` | `bool` | `false` in Lesson 3 to block Chase Cam during 3-star orientation-flip training |
| `recommended_camera_mode` | `int` | Default `SimConstants.CameraMode` (always `FIXED_OVERHEAD`) |
| `world_markers` | `Array[Dictionary]` | 3D marker descriptors for `TrackRenderer.sync_world()` |
| `completed` | `bool` | `true` once all objectives finish |
| `stars_earned` | `int` | `0` while active, `1..3` upon completion |
| `wall_bumps` | `int` | Mirrored from player kart `wall_hits` |
| `cones_knocked` | `int` | Mirrored from player kart `cone_hits` |
| `elapsed_s` | `float` | Active lesson elapsed time in seconds |
| `pass_index` | `int` | Current pass (`0..2` for Lesson 3 Passes A/B/C or Lesson 4 laps) |
| `pass_label` | `String` | Short stage label (e.g. `"Pass B: Half Aids (50%)"`) |
| `chase_cam_used` | `bool` | `true` if `notify_camera_mode(CHASE_CAM)` was called during Lesson 3 |
| `badge_just_awarded` | `bool` | `true` on first-time `"Junior RC Driver"` badge unlock in Lesson 6 |
| `summary_note` | `String` | Encouraging summary sentence for the Results screen |

Methods on `LessonHudState`: `clone() -> LessonHudState`, `to_dict() -> Dictionary`.

### World Marker Dictionary Format (`world_markers`)

Matches `TrackRenderer._sync_lesson_markers()` directly:

```gdscript
{
	"type": "stop_pad" | "star" | "gate" | "garage",
	"pos": Vector2,         # 2D sim position (convert via SimConstants.sim_to_world)
	"yaw": float,           # 2D sim heading in radians
	"radius": float,        # pad radius / star pickup radius / half gate width
	"width": float,         # gate width or garage width
	"depth": float,         # garage depth (included on "garage" markers)
	"size": Vector2,        # garage size Vector2(width, depth) (included on "garage" markers)
	"active": bool,         # true for the current next target
	"done": bool,           # true once claimed / cleared
	"id": int,              # stable marker index
	"hold_progress": float, # 0.0..1.0 fill progress for stop pads and garage parking hold
	"label": String,        # short tag such as "STOP 1", "STAR 3", "GATE 2", "GARAGE"
}
```

### Public Methods on `LessonManager`

- Constructor: `_init(p_progress_path: String = "user://progress.json")`
- Lesson lifecycle:
  - `start_lesson(lesson_id: int, world: RaceWorld) -> LessonHudState`
  - `update(world: RaceWorld, dt: float = SimConstants.FIXED_DT) -> LessonHudState` (call right after `world.step(...)`)
  - `notify_camera_mode(cam_mode: int) -> void` (enforces Lesson 3 Chase Cam mastery cap if switched)
  - `get_hud_state() -> LessonHudState`
  - `get_world_markers() -> Array[Dictionary]`
- Event queue (same dict shape `{tick, kind, kart_id, pos, vfx, extra}` as `RaceWorld.events`):
  - `consume_events() -> Array[Dictionary]` / alias `drain_events() -> Array[Dictionary]`
  - `peek_events() -> Array[Dictionary]`, `clear_events() -> void`
  - Emits canonical `SoundSynth` SFX names: `"star_collect"`, `"checkpoint_ding"`, `"lesson_complete"`.
- Progress persistence and UI helpers:
  - `save_progress(path: String = "") -> Error`
  - `load_progress(path: String = "") -> Error`
  - `reset_progress(save_immediately: bool = false, path: String = "") -> void`
  - `set_parent_unlock_all(unlocked: bool) -> void`, `get_parent_unlock_all() -> bool`
  - `is_lesson_unlocked(lesson_id: int) -> bool`
  - `get_best_stars(lesson_id: int) -> int`, `get_total_stars() -> int`
  - `has_junior_driver_badge() -> bool`
  - `get_lesson_catalog() -> Array[Dictionary]` (all 6 lessons with `id`, `title`, `short_description`, `track_id`, `default_governor`, `chase_cam_allowed`, `best_stars`, `completed`, `unlocked`)
  - `get_progress_summary() -> Dictionary` (passes straight into `MenuUI.apply_progress_summary()`)
  - `get_results_context() -> Dictionary` (passes straight into `MenuUI.show_screen("results", ctx)`)

---

## 2. `LanMultiplayer` (`game/scripts/net/lan_multiplayer.gd`)

Zero-server host-on-device LAN multiplayer over pure `PacketPeerUDP` with UDP discovery beacons, direct manual IP fallback, lobby ready/start handshake, exact 12-byte 60 Hz client input frames, authoritative host `RaceWorld` stepping, 25 Hz `RaceWorld.pack_snapshot()` broadcasts, and smooth 80 ms client interpolation.

### Signals

| Signal | Payload |
| :--- | :--- |
| `room_discovered(room: Dictionary)` | First discovery of a new LAN room beacon |
| `rooms_updated(rooms: Array[Dictionary])` | Fired whenever discovered rooms are added, refreshed, or expired |
| `lobby_updated(lobby: Dictionary)` | Fired on join, leave, ready toggle, or host lobby config change |
| `peer_joined(peer_id: int, player_name: String)` | Host-side notification when a client completes `JOIN_REQ` |
| `peer_left(peer_id: int, reason: String)` | Host-side notification on client disconnect or heartbeat timeout |
| `match_started(config: Dictionary)` | Fired on both host and clients when the match transitions to `IN_RACE` |
| `disconnected(reason: String)` | Client-side notification on `JOIN_REJECT`, host close, or `5.0 s` timeout |

### Enums and Key Constants

```gdscript
enum Role { IDLE = 0, HOST = 1, CLIENT = 2 }
enum NetState { DISCONNECTED = 0, DISCOVERING = 1, CONNECTING = 2, LOBBY = 3, IN_RACE = 4 }
```

- Ports: `DEFAULT_DISCOVERY_PORT = 45871`, `DEFAULT_GAME_PORT = 45872`.
- Rates and timers: `BEACON_INTERVAL_SEC = 0.5`, `BEACON_STALE_SEC = 3.0`, `INPUT_SEND_HZ = 60.0`, `SNAPSHOT_SEND_HZ = 25.0`, `INTERP_DELAY_SEC = 0.080`, `PEER_TIMEOUT_SEC = 5.0`, `HEARTBEAT_INTERVAL_SEC = 0.5`, `MAX_SNAPSHOT_BUFFER = 32`.
- Input button bitmask (`buttons_u8`): `BTN_POWERUP = 1`, `BTN_RESET = 2`, `BTN_CAMERA = 4`, `BTN_GOV_CYCLE = 8`, `GOV_UNCHANGED = 255`.

### Wire Protocols

1. **UDP LAN Discovery Beacon (Port 45871, every 0.5 s)**
   Compact UTF-8 JSON object:
   ```json
   {"m":"SKK1","code":"4829","host":"HostName","track":"backyard_oval","gov":1,"players":2,"max":4,"port":45872,"state":"lobby"}
   ```
   Clients expire rooms not seen for `3.0 s`.

2. **Client Input Frame (Port 45872, 60 Hz, exact 12 bytes little-endian)**
   | Offset | Size | Field | Encoding |
   | :--- | :--- | :--- | :--- |
   | `0` | 4 | `tick` | `u32` client input tick |
   | `4` | 2 | `throttle_i16` | `s16` `round(clamp(throttle, -1, 1) * 32767)` |
   | `6` | 2 | `steer_i16` | `s16` `round(clamp(steer, -1, 1) * 32767)` |
   | `8` | 1 | `buttons_u8` | bit0=powerup, bit1=reset, bit2=camera, bit3=gov_cycle |
   | `9` | 1 | `governor_u8` | `0..3` direct governor, `255` = unchanged |
   | `10` | 2 | `pad` | `u16` reserved / peer tag |

3. **Authoritative World Snapshot (Port 45872, 25 Hz)**
   Raw `RaceWorld.pack_snapshot()` binary payload (magic `0x534B`, version `1`, ~119 bytes for 4 karts + pads + confetti).

4. **Reliable-Lite Lobby & Heartbeat Control Messages (Port 45872)**
   Prefixed with 4-byte ASCII magic `"SKKC"` followed by UTF-8 JSON (`JOIN_REQ`, `JOIN_ACK`, `JOIN_REJECT`, `LOBBY_STATE`, `READY`, `START_MATCH`, `PING`, `PONG`, `DISCONNECT`).

### Public Methods on `LanMultiplayer`

- Static codecs & utilities:
  - `static encode_beacon(info: Dictionary) -> PackedByteArray`
  - `static decode_beacon(data: PackedByteArray) -> Dictionary`
  - `static pack_input_frame(tick: int, throttle: float, steer: float, buttons_u8: int = 0, governor_u8: int = 255, pad: int = 0) -> PackedByteArray`
  - `static unpack_input_frame(data: PackedByteArray) -> Dictionary`
  - `static parse_snapshot_sample(data: PackedByteArray, p_recv_time_s: float = 0.0) -> SnapshotSample`
  - `static generate_room_code() -> String`
  - `static get_local_ips() -> PackedStringArray`
- Host methods:
  - `start_host(p_host_name := "Host", p_track_id := "backyard_oval", p_governor_idx := 1, p_laps := 3, p_game_port := 45872, p_discovery_port := 45871, p_room_code_override := "") -> Error`
  - `set_broadcast_target(ip: String) -> void` (defaults to `"255.255.255.255"`; set `"127.0.0.1"` for loopback tests)
  - `set_host_lobby_config(p_track_id: String, p_governor_idx: int, p_laps := 3, p_ai_fill_count := 0) -> void`
  - `send_discovery_beacon_now() -> void`
  - `host_start_match(world: RaceWorld = null, start_countdown := true) -> Dictionary`
  - `host_step_world(world: RaceWorld, host_input: Variant = null, dt := SimConstants.FIXED_DT) -> void`
  - `broadcast_snapshot(world: RaceWorld) -> void`
- Client discovery & join methods:
  - `start_discovery(p_discovery_port := 45871) -> Error`
  - `stop_discovery() -> void`
  - `get_discovered_rooms() -> Array[Dictionary]`
  - `join_room(host_ip: String, p_game_port := 45872, p_player_name := "Player", p_room_code := "") -> Error` (empty `p_room_code` supports direct manual IP join fallback)
  - `set_local_ready(is_ready: bool) -> void`
  - `send_client_input(tick: int, throttle: float, steer: float, powerup_pressed := false, reset_pressed := false, governor_direct := -1, camera_pressed := false, governor_cycle := false) -> void`
  - `send_control_frame(frame: Variant, dt := SimConstants.FIXED_DT, force_send := false) -> bool` (rate-limited at 60 Hz; accepts `T12Input.ControlFrame`, `KartPhysics.KartInput`, or `Dictionary`)
- Shared loop, interpolation, and state inspection:
  - `poll(dt := SimConstants.FIXED_DT, world: RaceWorld = null) -> void`
  - `leave(notify_peers := true) -> void`
  - `get_lobby_state() -> Dictionary` (includes `is_hosting`, `is_joined`, `room_code`, `local_ip`, `port`, `status_text`, `players`, `discovered_rooms` directly matching `MenuUI.update_lan_lobby()`)
  - `get_interpolated_karts() -> Array[Dictionary]` (smooth 80 ms interpolated kinematics with angle-wrapped `yaw`)
  - `apply_interpolated_to_world(world: RaceWorld) -> bool` (applies latest authoritative world metadata via `world.apply_snapshot()` then blends 80 ms interpolated kart poses and lobby names into `world.karts`)
  - `get_peer_count() -> int`, `get_snapshot_buffer_size() -> int`, `get_render_host_time() -> float`

---

## 3. Integration Pattern (`game-integrator`)

```gdscript
# RC Driving School loop:
var lesson_mgr := LessonManager.new()
lesson_mgr.load_progress()
menu_ui.apply_progress_summary(lesson_mgr.get_progress_summary())

var hud_state: LessonManager.LessonHudState = lesson_mgr.start_lesson(lesson_id, world)
camera_rig.set_mode(hud_state.recommended_camera_mode)

# Inside _physics_process(delta):
world.step({0: p1_frame}, SimConstants.FIXED_DT)
hud_state = lesson_mgr.update(world, SimConstants.FIXED_DT)
sound.consume_sim_events(world.consume_events())
sound.consume_sim_events(lesson_mgr.consume_events())
track_renderer.sync_world(world, hud_state.world_markers, time_s)
kart_renderer.sync_karts(world, hud_state.turn_arc_opacity, time_s)
hud_overlay.update_hud(world, frames, camera_rig.get_mode_name(), fps, frame_ms, hud_state, touch_on)
if hud_state.completed:
	lesson_mgr.save_progress()
	menu_ui.show_screen("results", lesson_mgr.get_results_context())

# LAN Multiplayer loop:
var lan := LanMultiplayer.new()
# Host:
lan.poll(delta)
lan.host_step_world(world, p1_frame, SimConstants.FIXED_DT)
# Client:
lan.send_control_frame(p1_frame, delta)
lan.poll(delta, world)  # automatically applies smooth 80 ms interpolation into world
menu_ui.update_lan_lobby(lan.get_lobby_state())
```

---

## 4. Headless Verification

```bash
$GODOT_BIN --headless --path game --import
$GODOT_BIN --headless --path game --script res://tests/test_lessons_net.gd
```
