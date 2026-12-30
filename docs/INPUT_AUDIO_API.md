# SuperKidsKarts Input and Procedural Audio API Reference

This document specifies all classes, enums, signals, fields, and method signatures implemented in:

- `game/scripts/input/t12_input.gd` (`class_name T12Input`)
- `game/scripts/input/calibration_wizard.gd` (`class_name CalibrationWizard`)
- `game/scripts/audio/sound_synth.gd` (`class_name SoundSynth`)

All three modules are static-typed Godot 4.8 GDScript with zero external dependencies and zero external audio asset files. `T12Input` and `CalibrationWizard` extend `RefCounted` (pure, zero SceneTree coupling). `SoundSynth` extends `Node` and automatically runs as a safe AudioServer no-op under `--headless`.

## 1. `T12Input` (`game/scripts/input/t12_input.gd`)

Manages RadioMaster / Jumper T12 USB-HID transmitters, standard gamepads, 2-player desktop keyboards, and Android multi-touch twin-stick input across up to 4 local player slots.

### Signals

- `joypad_connected(device_id: int, device_name: String, is_rc_tx: bool)`
- `joypad_disconnected(device_id: int, device_name: String)`
- `slots_changed()`

### Enums and Constants

```gdscript
enum Preset {
	NONE = 0,
	T12_TWIN_STICK = 1,     # AETR default: Ch3 throttle, Ch1 steer, Ch5 3-pos gov, Ch6/btn0 powerup
	T12_SINGLE_STICK = 2,   # Mode 2 left stick combined: Ch3 throttle, Ch4 rudder steer
	STANDARD_GAMEPAD = 3,   # Xbox / PlayStation / Switch Pro (L-Stick Y + RT/LT, R/L-Stick X, A/Y/LB/RB/Start)
	KEYBOARD_P1 = 4,        # W/S or Arrows, A/D or Arrows, Space powerup, C cam, 1-4/G gov, R reset
	KEYBOARD_P2 = 5,        # I/K throttle, J/L steer, Right Shift powerup
	TOUCH_TWIN_STICK = 6,   # Normalised multi-touch HUD twin-stick state
}
```

- `MAX_LOCAL_PLAYERS: int = 4`
- `DEFAULT_AXIS_COUNT: int = 8`
- `MIN_DEADZONE: float = 0.0`, `MAX_DEADZONE: float = 0.20`, `DEFAULT_DEADZONE: float = 0.06`
- `MIN_EXPO: float = 0.0`, `MAX_EXPO: float = 0.80`, `DEFAULT_EXPO: float = 0.30`
- `DEFAULT_DUAL_RATE: float = 1.0`
- `GOVERNOR_CAPS: Array[float] = [0.25, 0.45, 0.70, 1.00]`
- `DEFAULT_PROFILES_PATH: String = "user://t12_profiles.json"`
- `RC_TX_KEYWORDS: Array[String]` (matches `t12`, `radiomaster`, `jumper`, `edgetx`, `opentx`, `frsky`, `flysky`, `tx12`, `tx16`, `zorro`, `boxer`, `pocket`, `t-lite`, `t-pro`)

### Inner Classes

#### `T12Input.ControlFrame` (`extends RefCounted`)

One frame of conditioned control output for a player slot:

| Field | Type | Description |
| :--- | :--- | :--- |
| `throttle` | `float` | Conditioned throttle in `[-1.0, 1.0]` (`+1.0` forward, `-1.0` brake/reverse) |
| `steer` | `float` | Conditioned car-relative steer in `[-1.0, 1.0]` (`-1.0` Blue/car-left, `+1.0` Orange/car-right) |
| `raw_throttle` | `float` | Raw unconditioned axis value in `[-1.0, 1.0]` (for HUD gimbal ghost ring) |
| `raw_steer` | `float` | Raw unconditioned axis value in `[-1.0, 1.0]` |
| `powerup_pressed` | `bool` | Rising-edge power-up activation trigger this poll |
| `powerup_held` | `bool` | Continuous power-up hold state |
| `camera_pressed` | `bool` | Rising-edge camera mode toggle |
| `reset_pressed` | `bool` | Rising-edge quick car reset |
| `governor_step` | `int` | `-1` step down, `+1` step up, `0` unchanged (LB/RB or `G`) |
| `governor_cycle` | `bool` | `true` when `G` key requests wrap-around cycle `(gov + 1) % 4` |
| `governor_direct` | `int` | `-1` if unchanged, `0..3` when set by T12 Aux Ch5 switch or keys `1-4` |
| `source_label` | `String` | Display badge (`"T12 HID"`, `"T12 1-STICK"`, `"GAMEPAD"`, `"KEYBOARD P1"`, `"KEYBOARD P2"`, `"TOUCH RC"`, `"NONE"`) |
| `player_slot` | `int` | Local slot index `0..3` |
| `device_id` | `int` | Connected HID joypad ID (`-1` for keyboard/touch/unassigned) |
| `connected` | `bool` | `true` if slot's input source is active and connected |

Methods: `duplicate_frame() -> ControlFrame`, `to_dict() -> Dictionary`.

#### `T12Input.AxisCalibration` (`extends RefCounted`)

- Fields: `axis_index: int`, `min_val: float`, `center_val: float`, `max_val: float`, `inverted: bool`, `deadzone: float`, `expo: float`, `dual_rate: float`
- Constructor: `_init(p_axis := 0, p_inv := false, p_dz := 0.06, p_expo := 0.30, p_dr := 1.0)`
- Methods: `clone() -> AxisCalibration`, `to_dict() -> Dictionary`, `static from_dict(d: Dictionary) -> AxisCalibration`

#### `T12Input.T12Profile` (`extends RefCounted`)

Complete calibrated profile persisted per controller name/GUID:

- Identity: `profile_key: String`, `device_name: String`, `device_guid: String`, `preset: int`, `calibrated: bool`
- Primary sticks: `throttle_axis: AxisCalibration`, `steer_axis: AxisCalibration`, `alt_steer_axis_index: int`
- Ratcheted throttle (Mode 2): `ratcheted_throttle: bool`, `reverse_axis_index: int`, `reverse_button: int`
- Aux switches and buttons: `aux_governor_axis: int`, `aux_governor_positions: int` (`3` or `4`), `aux_powerup_axis: int`, `powerup_button: int`, `camera_button: int`, `aux_camera_axis: int`, `reset_button: int`, `aux_reset_axis: int`, `gov_down_button: int`, `gov_up_button: int`, `use_gamepad_triggers: bool`
- Methods:
  - `clone() -> T12Profile`
  - `to_dict() -> Dictionary`
  - `static from_dict(d: Dictionary) -> T12Profile`
  - `static build_profile_key(p_device_name: String, p_device_guid: String = "") -> String`
  - `static make_preset(p_preset: int, p_device_name: String = "", p_device_guid: String = "") -> T12Profile`

#### `T12Input.PlayerSlot` (`extends RefCounted`)

- Fields: `slot_index: int`, `preset: int`, `device_id: int`, `disconnected_profile_key: String`, `profile: T12Profile`, `throttle_dual_rate: float`, `steer_dual_rate: float`
- Method: `reset_edges() -> void`

### Pure Static Conditioning and Detection Methods

- `static condition_axis(raw: float, min_val: float, center_val: float, max_val: float, inverted: bool, deadzone := 0.06, expo := 0.30, dual_rate := 1.0) -> float`
  Exact 5-stage pipeline for spring-centred axes: asymmetric `[min, centre, max]` calibration -> inversion -> smooth deadzone rescale (`0-20%`) -> cubic expo (`(1 - e) * x + e * x^3`, `0-80%`) -> dual-rate cap.
- `static condition_ratcheted_axis(raw: float, min_val: float, max_val: float, inverted: bool, deadzone := 0.06, expo := 0.30, dual_rate := 1.0, reverse_engaged := false) -> float`
  Mode 2 ratcheted throttle conditioning: unipolar `[min, max] -> [0, 1]` -> optional inversion -> bottom-stop deadzone rescale -> cubic expo -> dual-rate cap, negated when `reverse_engaged` is true (keeping bottom stop safely at `0.0`).
- `static condition_with_cal(raw: float, cal: AxisCalibration, rate_override := -1.0) -> float`
- `static condition_profile_throttle(raw: float, profile: T12Profile, reverse_engaged := false, rate_override := -1.0) -> float`
- `static condition_profile_steer(raw: float, profile: T12Profile, rate_override := -1.0) -> float`
- `static decode_aux_governor(axis_val: float, positions := 3) -> int`
  For 3-pos switches: `< -0.4 -> 0` (25%), `[-0.4, 0.4] -> 1` (45%), `> 0.4 -> 2` (70%). For 4-pos switches/pots: maps quartiles to `0..3`.
- `static is_rc_transmitter_name(device_name: String) -> bool`
- `static make_profile_key(device_name: String, device_guid := "") -> String`
- `static preset_label(p_preset: int) -> String`

### Device Discovery, Hotplug, and Multi-Player Slot Methods

- `bind_godot_hotplug() -> void` / `unbind_godot_hotplug() -> void`
- `refresh_devices() -> Array[Dictionary]`
- `get_connected_device_list() -> Array[Dictionary]` (each dict: `{id, name, guid, is_rc_tx, preset_suggested}`)
- `on_joy_connection_changed(device_id: int, connected: bool) -> void`
- `assign_slot(slot_idx: int, p_preset: int, device_id := -1, custom_profile: T12Profile = null, steal_if_used := false) -> bool`
- `unassign_slot(slot_idx: int) -> void`
- `set_slot_profile(slot_idx: int, profile: T12Profile) -> bool`
- `set_slot_dual_rates(slot_idx: int, throttle_dr: float, steer_dr := 1.0) -> void`
- `get_slot(slot_idx: int) -> PlayerSlot`
- `auto_assign_slots(player_count := 1, include_touch := false) -> void`
- `poll_slot(slot_idx: int, throttle_dr_override := -1.0, steer_dr_override := -1.0) -> ControlFrame`
- `poll_all() -> Array[ControlFrame]`
- `get_raw_axes(device_id: int, axis_count := 8) -> PackedFloat32Array`

Solo convenience properties (default `true`): `allow_p1_keyboard_fallback: bool`, `allow_p1_touch_fallback: bool`. These only apply to Slot 0 when no other slot (`1..3`) owns `KEYBOARD_P1` or `TOUCH_TWIN_STICK`.

### Persistent Profile Storage (JSON)

- `store_profile(profile: T12Profile) -> String`
- `find_profile(device_name: String, device_guid := "") -> T12Profile`
- `save_profiles(path := "user://t12_profiles.json") -> Error`
- `load_profiles(path := "user://t12_profiles.json") -> Error`

### Touch HUD and Keyboard Event Hooks

- `set_touch_state(p_throttle_active: bool, p_throttle_val: float, p_steer_active: bool, p_steer_val: float) -> void`
- `set_touch_throttle(active: bool, raw_val: float) -> void`
- `set_touch_steer(active: bool, raw_val: float) -> void`
- `set_touch_powerup(pressed: bool) -> void`
- `trigger_touch_powerup() -> void`, `trigger_touch_camera() -> void`, `trigger_touch_reset() -> void`
- `trigger_touch_governor_direct(gov_index: int) -> void`, `trigger_touch_governor_step(delta: int) -> void`
- `handle_input_event(event: InputEvent) -> void` (optional forward from `_input(event)` to strictly isolate Right Shift for `KEYBOARD_P2`)

### Virtual Hardware Injection (Headless Testing)

- `use_virtual_devices: bool`
- `register_virtual_joypad(device_id: int, device_name: String, device_guid := "", axis_count := 8) -> VirtualJoypad`
- `unregister_virtual_joypad(device_id: int) -> void`
- `clear_virtual_joypads() -> void`
- `set_virtual_axes(device_id: int, axes: PackedFloat32Array) -> void`
- `set_virtual_axis(device_id: int, axis_idx: int, value: float) -> void`
- `set_virtual_button(device_id: int, button_idx: int, pressed: bool) -> void`
- `set_virtual_key(keycode: int, pressed: bool) -> void`
- `clear_virtual_keys() -> void`

---

## 2. `CalibrationWizard` (`game/scripts/input/calibration_wizard.gd`)

Pure state machine driving the 4-step interactive controller calibration wizard plus live test-drive preview.

### Signals

- `step_changed(new_step: int, title: String)`
- `calibration_ready(profile: T12Input.T12Profile)`

### Enum `Step`

| Value | Name | Behaviour |
| :--- | :--- | :--- |
| `0` | `HANDS_OFF` | Averages resting values over `hands_off_duration` (`0.5 s`) and flags extreme-resting axes |
| `1` | `STIR_CIRCLES` | Tracks per-axis `[min, max]` extremes across all axes; `can_advance()` turns true when `>= 2` axes exceed `1.0` span |
| `2` | `ASSIGN_THROTTLE` | Detects dominant moved axis vs rest for "Push Throttle UP" (`0.35 s` hold), auto-detects inversion and ratcheted vs spring-centred mode |
| `3` | `ASSIGN_STEER` | Detects dominant moved axis (strictly excluding throttle axis) for "Push Steer RIGHT", auto-detects inversion, builds `built_profile` |
| `4` | `TEST_DRIVE` | Continuously computes live conditioned `preview_throttle` and `preview_steer` using `built_profile` |

### UI-Consumable Fields

- State: `step: Step`, `progress: float` (`[0.0, 1.0]`), `title_text: String`, `status_text: String`, `step_elapsed: float`
- Axis telemetry: `active_axes: PackedFloat32Array`, `rest_values: PackedFloat32Array`, `axis_min: PackedFloat32Array`, `axis_max: PackedFloat32Array`
- Detected results: `detected_throttle_axis: int`, `detected_throttle_inverted: bool`, `detected_ratcheted_throttle: bool`, `detected_steer_axis: int`, `detected_steer_inverted: bool`
- Live test-drive preview: `built_profile: T12Input.T12Profile`, `preview_raw_throttle: float`, `preview_raw_steer: float`, `preview_throttle: float`, `preview_steer: float`
- Tunables: `hands_off_duration: float = 0.5`, `assign_hold_duration: float = 0.35`, `auto_advance_stir: bool = false`

### Methods

- `start(p_device_name: String, p_device_guid := "", p_axis_count := 8, p_preset := -1) -> void`
- `reset() -> void`
- `restart_step() -> void`
- `update(raw_axes: PackedFloat32Array, dt: float) -> void`
- `confirm_step(force := false) -> bool` (advances from `STIR_CIRCLES` to `ASSIGN_THROTTLE`)
- `can_advance() -> bool`
- `get_stirred_axis_count() -> int`
- `is_complete() -> bool`
- `apply_to_profile(target_profile: T12Input.T12Profile = null) -> T12Input.T12Profile`
- `get_status_dict() -> Dictionary`

### Typical Integration Pattern (`game-ui` / `game-integrator`)

```gdscript
# Start wizard for connected joypad `dev_id`
var wizard := CalibrationWizard.new()
wizard.start(Input.get_joy_name(dev_id), Input.get_joy_guid(dev_id), 8)

# Each frame inside Calibration screen _process(delta):
wizard.update(t12_input.get_raw_axes(dev_id, 8), delta)
# Render wizard.title_text, wizard.status_text, wizard.progress, wizard.active_axes
# On Step 1 Next button press:
wizard.confirm_step()
# On Step 4 Save button press:
var profile := wizard.apply_to_profile()
t12_input.store_profile(profile)
t12_input.set_slot_profile(0, profile)
t12_input.save_profiles()
```

---

## 3. `SoundSynth` (`game/scripts/audio/sound_synth.gd`)

Zero-asset procedural audio synthesiser (`extends Node`) using Godot's built-in `AudioStreamGenerator` + `AudioStreamPlayer` (`MIX_RATE = 22050.0 Hz`, `BUFFER_LENGTH_SEC = 0.08 s`, up to 8 concurrent SFX voices).

### Properties

- `muted: bool = false`
- `master_volume: float = 0.75`
- `motor_volume: float = 0.45`
- `sfx_volume: float = 0.85`

### Supported One-Shot SFX Event Names (`SUPPORTED_SFX`)

1. `bumper_boing` - soft bouncy foam-border bounce
2. `cone_boing` - playful rubbery training cone tip
3. `star_collect` - bright 3-note major arpeggio chime (C6-E6-G6)
4. `checkpoint_ding` - warm two-note bell ding (G5-C6)
5. `lap_fanfare` - celebratory 4-note rising lap fanfare (C5-E5-G5-C6)
6. `countdown_beep` - gentle start-light beep (A4)
7. `countdown_go` - bright major-third GO chime (A5 + C#6)
8. `turbo_whoosh` - airy filtered noise sweep + rising synth shimmer
9. `bubble_pop` - glossy upward soap-bubble pop
10. `confetti_pop` - soft party-popper burst + sparkle ping
11. `magnet_hum` - warm oscillating magnetic shimmer
12. `lesson_complete` - joyful 5-note victory jingle (C5-E5-G5-B5-C6)
13. `ui_click` - crisp soft wooden/bubble UI tap

### Methods

- `static is_headless() -> bool` (`DisplayServer.get_name() == "headless"`)
- `static get_supported_sfx() -> PackedStringArray`
- `static resolve_event_to_sfx(event_name: String) -> String` (maps canonical SFX names or common sim event aliases such as `"wall_bump"`, `"cone_hit"`, `"item_pickup"`, `"checkpoint"`, `"lap_complete"`, `"boost_pad"` to canonical SFX names)
- `set_muted(value: bool) -> void`
- `set_master_volume(value: float) -> void`, `set_motor_volume(value: float) -> void`, `set_sfx_volume(value: float) -> void`
- `update_motor(speed_abs: float, max_speed := 15.5, throttle := 0.0, turbo_active := false) -> void`
- `stop_motor() -> void`
- `play_sfx(kind: String, volume_scale := 1.0) -> bool`
- `consume_sim_events(events: Array) -> int` (accepts `Array` of `String` or `Dictionary` with `"sfx"`, `"kind"`, or `"type"` keys)
- `get_active_voice_count() -> int`
- `clear_sfx() -> void`
- Pure headless-testable DSP generators:
  - `generate_motor_samples(frame_count: int) -> PackedVector2Array`
  - `generate_sfx_samples(frame_count: int) -> PackedVector2Array`
  - `render_sfx_buffer(kind: String, max_seconds := 1.5) -> PackedVector2Array`

### Typical Integration Pattern (`game-integrator`)

```gdscript
var sound := SoundSynth.new()
add_child(sound)

# In _physics_process or _process:
sound.update_motor(absf(player_kart.speed), max_speed, frame.throttle, player_kart.turbo_timer > 0.0)
sound.consume_sim_events(race_world.drain_events())
```

---

## 4. Automated Verification

Run the complete headless test suite under Godot 4.8:

```bash
$GODOT_BIN --headless --path game --script res://tests/test_input.gd
```

Or standalone without loading `project.godot`:

```bash
$GODOT_BIN --headless --script game/tests/test_input.gd
```
