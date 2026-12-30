# SuperKidsKarts HUD and Menu UI API Reference

This document defines the exact classes, signals, screen names, `update_hud()` contract, and multi-touch API implemented in:

- `game/scripts/ui/hud_overlay.gd` (`class_name HudOverlay`, extends `CanvasLayer`, `layer = 10`)
- `game/scripts/ui/menu_ui.gd` (`class_name MenuUI`, extends `CanvasLayer`, `layer = 20`)

Both modules are built 100% procedurally in static-typed Godot 4.8 GDScript with zero external `.tscn`, texture, or font assets, and zero hard coupling to `app_main.gd`, `LessonManager`, or `LanMultiplayer`. All UI elements use Godot anchors so layouts remain overlap-free at `1280 x 720` and across Android landscape phone/tablet ratios under `canvas_items` / `expand`.

---

## 1. `HudOverlay` (`game/scripts/ui/hud_overlay.gd`)

Frosted-glass RC trainer HUD and landscape multi-touch twin-stick controller overlay.

### Signals

| Signal | Trigger |
| :--- | :--- |
| `touch_powerup_pressed()` | Fired when the on-screen touch `POWER-UP` button is tapped (multi-touch or click) |
| `touch_governor_pressed()` | Fired when the top-right Speed Governor pill (`45% Cruiser`) is tapped |
| `touch_camera_pressed()` | Fired when the top-right Camera badge (`[C] Fixed Overhead`) is tapped |
| `touch_pause_pressed()` | Fired when the top-right Pause button (`||`) is tapped |

### Public Methods

#### `update_hud(...) -> void`

```gdscript
func update_hud(
	world: RaceWorld,
	frames: Array,
	camera_name: String,
	fps: float,
	frame_ms: float,
	lesson_hud: Variant = null,
	touch_visible: bool = false
) -> void
```

- `world`: active `RaceWorld` instance. Reads primary kart speed, lap, `checkpoints_cleared`, `lap_timer`, `best_lap_time`, `rank`, `orientation`, `is_wrong_way`, `held_powerup`, active power-up timers, `world.governor_index`, `world.race_state`, `world.countdown_timer`, and `world.track`.
- `frames`: `Array` of `T12Input.ControlFrame` (or Dictionaries) for local players. Index `0` supplies conditioned `throttle`, `steer`, `raw_throttle`, `raw_steer`, and `source_label` for the bottom dual-gimbal visualisers and top-right input source readout.
- `camera_name`: active camera mode display string (e.g. `"Fixed Overhead"`, `"Elevated Driver's Stand"`, `"Chase Cam"`).
- `fps` / `frame_ms`: smoothed frames per second and frame time in milliseconds.
- `lesson_hud`: optional `LessonHudState` object OR `Dictionary` when in RC Driving School tutorial mode (`null` outside tutorial). Duck-typed fields read safely via `_read_prop`:
  - `lesson_id: int` (1..6)
  - `title: String`
  - `prompt_text: String`
  - `sub_prompt: String` (optional)
  - `step_progress: float` (`0.0..1.0`)
  - `objectives_done: int`, `objectives_total: int`
  - `ghost_active: bool`, `ghost_throttle: float` (`-1..1`), `ghost_steer: float` (`-1..1`)
  - `stars_earned: int` (`0..3`)
- `touch_visible`: when `true`, enlarges both gimbal wells (`204 x 204`) with `DRAG THUMB` hints, reveals the thumb-reachable `POWER-UP` button above the right steering gimbal, increases top-right Speed/Camera tap heights, and hides the desktop keyboard hint strip.

#### `get_touch_state() -> Dictionary`

Returns real-time independent per-finger multi-touch state tracked from `InputEventScreenTouch` and `InputEventScreenDrag`:

```gdscript
{
	"throttle": float,        # [-1.0, 1.0], +1.0 upward (FWD), -1.0 downward (BRK/REV)
	"steer": float,           # [-1.0, 1.0], -1.0 left (Blue), +1.0 right (Orange)
	"throttle_active": bool,  # true while a finger owns the left throttle gimbal
	"steer_active": bool,     # true while a finger owns the right steering gimbal
	"powerup_pressed": bool,  # true while held or latched for one read after a quick tap
	"powerup_held": bool,     # continuous hold state of the touch power-up button
	"active": bool,           # true if any touch control is currently active
}
```

Both gimbal wells track independent finger indices (`active_touch_id`), and the `POWER-UP` button tracks a third independent finger index so both thumbs and power-up taps never interfere.

#### Other Control Methods

- `set_touch_visible(p_visible: bool) -> void`: toggles touch sizing and touch buttons immediately.
- `reset_touch_state() -> void`: releases all tracked touch finger IDs (call on pause or screen transitions).
- `handle_touch_event(event: InputEvent) -> bool`: routes a touch event programmatically (useful for headless testing).

### Visual Layout Summary

- **Top-Left Glass Card**: Mode/track label, race rank badge (`1ST / 4`), `LAP x/y`, vector emerald checkpoint dots + `CP x/N`, `TIME` and `BEST`.
- **Top-Centre Orientation & Wrong-Way Pills**:
  - `AWAY`: subtle emerald/teal pill.
  - `SIDEWAYS`: warm amber pill.
  - `TOWARD - FLIP! (FOLLOW CAR COLOURS)`: bold pulsing red-orange pill.
  - Below when `kart.is_wrong_way` is true: pulsing `WRONG WAY! TURN AROUND` warning pill.
- **Top-Right Glass Card**: Speed (`7.5 u/s`), 4-dot visual Speed Governor indicator + tappable button (`25% Turtle` / `45% Cruiser` / `70% Club` / `100% Turbo`), tappable Camera badge, input source label, live `FPS | ms`, and Pause button (`||`).
- **Bottom-Left & Bottom-Right Gimbals**: Left vertical `THROTTLE` (`FWD` green / `BRK/REV` amber), right horizontal `STEER (L / R)` (`Blue L` / `Orange R`), raw-input feedback ring, glowing conditioned stick dot, and pulsing golden tutorial ghost target ring with directional chevron.
- **Bottom-Centre Stack**: Switches cleanly between the Tutorial Prompt Banner (`lesson_hud != null`), 2-4P Shared-Screen Colour-Coded Cards (`>= 2` human/remote players), and the 1P Held Power-Up Card (vector icon + name + `[SPACE] / [A]` hint), above the desktop controls hint bar.
- **Centred Countdown Overlay**: Animated `3`, `2`, `1`, and emerald `GO!` fade-out when transitioning from `RaceState.COUNTDOWN` to `RaceState.RACING`.

---

## 2. `MenuUI` (`game/scripts/ui/menu_ui.gd`)

Complete procedural menu system covering all 8 screens with frosted-glass panels and high-contrast kid-friendly buttons.

### Core Signals

| Signal | Arguments / Payload |
| :--- | :--- |
| `start_lesson(lesson_id: int)` | `1..6` |
| `start_race(config: Dictionary)` | `{track_id: String, laps: int, governor_idx: int, human_count: int, ai_count: int, powerups_enabled: bool, family_catchup: bool}` |
| `open_calibration()` | Fired when opening T12 Controller Setup from Title or Pause |
| `save_calibration(profile_dict: Dictionary)` | Serialised `T12Input.T12Profile.to_dict()` (or wizard status fallback) |
| `close_calibration()` | Fired when Back is pressed on the Calibration screen |
| `lan_host_requested(player_name: String, track_id: String, governor_idx: int)` | Fired on `Host Room` |
| `lan_join_requested(ip: String, port: int, player_name: String)` | Fired on discovered room `Join` or manual IP `Connect` |
| `lan_start_match()` | Fired when host clicks `Start LAN Race!` |
| `lan_leave()` | Fired when leaving or closing a LAN room |
| `resume_requested()` | Fired on Pause `Resume` |
| `restart_requested()` | Fired on Pause `Restart` or Results `Race Again` |
| `return_to_title()` | Fired on Pause or Results `Main Menu` |
| `parent_settings_changed(settings: Dictionary)` | Full settings dictionary on every Parent Corner edit |

### Supplementary Signals

- `camera_cycle_requested()`: Pause screen `Switch Camera` button.
- `reset_progress_requested()`: Parent Corner `Reset Progress` after 2-tap confirmation.
- `calibration_action(action: String, payload: Dictionary)`: `"next"`, `"restart"`, or `"select_device"` (`{"device_id": int}`).
- `ui_button_clicked()`: fired on every menu button press for one-line `SoundSynth.play_sfx("ui_click")` hookup.

### Public Methods

- `show_screen(screen_name: String, context: Dictionary = {}) -> void`
- `hide_all() -> void`
- `get_current_screen() -> String`
- `is_menu_open() -> bool`
- `get_parent_settings() -> Dictionary`
- `apply_progress_summary(progress: Dictionary) -> void`
  - Accepts `{"lesson_stars": Array[int] (len 6) or Dictionary, "junior_driver_badge": bool, "parent_unlock_all": bool}`.
- `apply_parent_settings(settings: Dictionary) -> void`
  - Exact `parent_settings` keys:
    ```gdscript
    {
    	"speed_cap_ceiling": int,       # 0..3 (default 3 = 100%)
    	"unlock_all": bool,             # default false
    	"turn_arcs_override": String,   # "auto" | "on" | "off"
    	"family_catchup_default": bool, # default false
    	"touch_gimbals_mode": String,   # "auto" | "on" | "off"
    	"audio_volume": float,          # 0.0..1.0 (default 0.75)
    	"audio_muted": bool,            # default false
    }
    ```
- `update_calibration(status_or_wizard: Variant, device_list: Array = [], selected_device_id: int = -1) -> void`
  - Accepts either a live `CalibrationWizard` instance or its `get_status_dict()` Dictionary.
- `update_lan_lobby(lobby_state: Dictionary) -> void`
  - Expected keys: `is_hosting: bool`, `is_joined: bool`, `room_code: String`, `local_ip: String`, `port: int`, `status_text: String`, `players: Array` (`[{name, is_host, ready}]`), `discovered_rooms: Array` (`[{room_code, host_name, track_id, player_count, max_players, ip, port}]`).

### Screen Names and `context` Keys

All screens accept optional `progress` and `parent_settings` dictionaries inside `context`.

| Screen Name | Purpose | Optional `context` Keys |
| :--- | :--- | :--- |
| `"title"` | Floating hero glass card over live 3D Backyard Oval | `controller_status: String` |
| `"lesson_picker"` | 3x2 grid of all 6 RC Driving School lessons with 3-star icons and lock status | `progress` |
| `"race_setup"` | Track, Speed Mode, 1-4P, 0-3 AI, Laps, Power-Ups, Family Catch-Up pickers | `party_mode: bool`, `track_id`, `governor_idx`, `human_count`, `ai_count`, `laps`, `powerups_enabled`, `family_catchup` |
| `"calibration"` | 4-step interactive T12 Calibration Wizard with live 8-axis bars & dual-gimbal preview | `wizard: CalibrationWizard` or `status: Dictionary`, `devices: Array`, `selected_device_id: int`, `device_label: String` |
| `"lan_lobby"` | Host Room (4-digit code, local IP, players, Start) + Join Room (discovered list + manual IP) | `player_name: String`, plus any `update_lan_lobby()` keys |
| `"pause"` | Clean pause overlay (`Resume`, `Restart`, `Switch Camera`, `T12 Setup`, `Main Menu`) | `subtitle: String`, `camera_name: String` |
| `"results"` | Race Podium (`mode = "race"`) OR Lesson Celebration (`mode = "lesson"`) | Race: `mode: "race"`, `track_name: String`, `standings: Array` (dicts or `KartState`). Lesson: `mode: "lesson"`, `lesson_id: int`, `title: String`, `stars_earned: int`, `elapsed_s: float`, `wall_bumps: int`, `cones_knocked: int`, `badge_unlocked: bool`, `message: String` |
| `"parent_corner"` | Calm parent settings (Speed Cap Ceiling, Unlock All, Turn Arcs, Catch-Up, Touch, Volume/Mute, Reset) | `parent_settings` |

---

## 3. Integration Example (`app_main.gd`)

```gdscript
var hud := HudOverlay.new()
var menu := MenuUI.new()
add_child(hud)
add_child(menu)

# Connect UI audio click + core navigation signals
menu.ui_button_clicked.connect(func() -> void: sound.play_sfx("ui_click"))
menu.start_lesson.connect(_on_start_lesson)
menu.start_race.connect(_on_start_race)
menu.open_calibration.connect(_on_open_calibration)
menu.save_calibration.connect(_on_save_calibration)
menu.close_calibration.connect(func() -> void: menu.show_screen("title"))
menu.lan_host_requested.connect(_on_lan_host)
menu.lan_join_requested.connect(_on_lan_join)
menu.lan_start_match.connect(_on_lan_start)
menu.lan_leave.connect(_on_lan_leave)
menu.resume_requested.connect(_on_resume)
menu.restart_requested.connect(_on_restart)
menu.return_to_title.connect(_on_return_to_title)
menu.parent_settings_changed.connect(_on_parent_settings_changed)
menu.camera_cycle_requested.connect(_on_cycle_camera)
menu.reset_progress_requested.connect(_on_reset_progress)

hud.touch_governor_pressed.connect(_on_cycle_governor)
hud.touch_camera_pressed.connect(_on_cycle_camera)
hud.touch_pause_pressed.connect(_on_pause_pressed)

# Each frame during gameplay:
var ts: Dictionary = hud.get_touch_state()
t12_input.set_touch_state(
	bool(ts["throttle_active"]),
	float(ts["throttle"]),
	bool(ts["steer_active"]),
	float(ts["steer"])
)
t12_input.set_touch_powerup(bool(ts["powerup_pressed"]))

var frames: Array[T12Input.ControlFrame] = t12_input.poll_all()
hud.update_hud(world, frames, camera_rig.get_mode_name(), fps, frame_ms, active_lesson_hud, touch_enabled)
```

---

## 4. Verification

```bash
$GODOT_BIN --headless --path game --check-only --script res://scripts/ui/hud_overlay.gd
$GODOT_BIN --headless --path game --check-only --script res://scripts/ui/menu_ui.gd
```
