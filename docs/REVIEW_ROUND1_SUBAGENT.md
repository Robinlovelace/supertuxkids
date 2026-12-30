# SuperKidsKarts - Round 1 QA and Gameplay Review

Independent audit by `qa-reviewer-r1` covering headless and graphical test execution, full visual inspection (6 existing showcase PNGs plus 17 supplementary screenshots under `/tmp/qa_r1/shots/`), and line-by-line review of all 16 scripts in `game/scripts/`.

## Executive Summary

- P0 Critical: 4 findings (`R1-QA-01` to `R1-QA-04`)
- P1 Bug/UX: 9 findings (`R1-QA-05` to `R1-QA-13`)
- P2 Polish: 5 findings (`R1-QA-14` to `R1-QA-18`)
- Total: 18 verified findings with reproduction evidence

Overall, the core Ackermann simulation, procedural 3D art, Menu/HUD styling, and unit test coverage (187/187 passing) are strong. However, Round 1 QA uncovered four P0 blockers that must be fixed before release: Lesson 5's blue garage bay is completely hidden behind the bottom tutorial banner on 16:9 and 20:9 screens, boost chevron pads stay active during Lessons 1-5 (blasting kids past Lesson 1 Stop Pad 1), LAN races terminate immediately for all remote clients the moment the host crosses the finish line, and malformed/unauthenticated UDP packets can empty `world.karts` or mutate client state before validation fails.

## Verification Matrix

| Check | Result | Notes |
| :--- | :--- | :--- |
| Headless test suite (`res://tests/run_tests.gd`) | PASS (187/187) | 71 sim, 47 input/audio, 39 lessons/net, 30 integration (2682 ms), 0 headless leaks |
| Headless `--smoke-test` | PASS (exit 0) | `SMOKE_TEST_OK frames=120 moved=14.86 cam_mode=Elevated Driver's Stand gov=70%` |
| Graphical `--verbose --ci-fast --smoke-test` | WARN (exit 0) | 4 ObjectDB leaks on exit (`2x AudioStreamGenerator`, `2x AudioStreamGeneratorPlayback`) -> `R1-QA-12` |
| Existing 6 screenshots (`tests/screenshots/01..06_*.png`) | Audited | Caught Lesson 1 boost pad hazard, banner covering driver's stand/garage, gimbal `FWD` overlap, wall-hugging pileups |
| 17 extra graphical captures (`/tmp/qa_r1/shots/01..17_*.png`) | Audited | Covered `lesson_picker`, `race_setup`, `calibration`, `lan_lobby`, `parent_corner`, `results` (lesson + race), `pause`, `lesson2`, `lesson4`, `lesson5` (slalom + parking), Android 20:9 (`1600x720`), 16:9 (`1280x720`), and 4:3 tablet (`1024x768`) with Touch Gimbals ON |
| Wrong-way false-positive stress test (all 4 tracks, 30 s Turbo AI) | PASS | `0` false wrong-way ticks across Oval, Figure-8, Sunny Park, and Toyroom (3 laps each) |
| Parent Corner speed ceiling clamp (`1-4`, `G`, HUD tap, T12 Ch5) | PASS | All four inputs clamp cleanly to `speed_cap_ceiling` |
| Invalid IP rejection (`LanMultiplayer.join_room`) | PASS | `"not.an.ip"`, `"999.999.999.999"`, `"hello world"`, `""` return clean errors (`26`/`31`) without crashing |
| Audio motor silence on pause/title/results | PASS | Active peak `0.0777` decays cleanly to `0.000000` within 0.45 s after `stop_motor()` |
| Android 20:9 (`1600x720`) and 16:9 (`1280x720`) Touch HUD clearance | PASS with caveats | Left/right `204x204` gimbal wells and Power-Up button clear 1P and 4P bottom cards cleanly, see `R1-QA-01`, `R1-QA-13`, `R1-QA-16` |

---

## P0 Critical Findings

### R1-QA-01 [P0 Critical] - Lesson 5 Garage Bay is completely obscured by the Tutorial Prompt Banner on 16:9 and 20:9 screens

- Location: `game/scripts/ui/hud_overlay.gd:1288-1305`, `game/scripts/sim/track_data.gd:411-421`
- Evidence: Visually verified in `/tmp/qa_r1/shots/10_lesson5_parking.png` (1280x720) and `/tmp/qa_r1/shots/17_android_20x9_lesson5_parking.png` (1600x720). The bottom-centre stack (`offset_left = -310.0`, `offset_right = 310.0`, `offset_top = -170.0`, `offset_bottom = -10.0`) places the opaque Tutorial Prompt Banner directly over world `y ~ -12.5` to `-18.0`. Because Backyard Oval's painted blue Driveway Garage Bay sits at `(-5.5, -13.8)`, 90% to 100% of the garage bay (including the `P` emblem and glowing parking outline) is buried behind the banner on both 16:9 desktop and 20:9 Android phone screens. The same banner also obscures the timber RC Driver's Stand across Lessons 1-4 (`tests/screenshots/02_lesson1_straight.png`, `03_lesson3_flip.png`, `/tmp/qa_r1/shots/08_lesson4_figure8.png`).
- Recommended fix: Move the Tutorial Prompt Banner out of the south straight/garage sightline. A compact translucent banner docked cleanly just below the top-centre orientation pill (around `y = 62..136`, or shifted into the upper margin / infield clear zone) keeps the entire south straight, the Lesson 5 garage bay, and the timber driver's stand 100% visible across every desktop and mobile aspect ratio.

### R1-QA-02 [P0 Critical] - Boost chevron pads stay active and rendered during Lessons 1-5, sabotaging Lesson 1 stopping and overlapping Lesson 2/5 objectives

- Location: `game/scripts/sim/powerup_system.gd:267-309`, `game/scripts/sim/race_world.gd:112`, `game/scripts/render/track_renderer.gd:191,1013-1061`
- Evidence: `RaceWorld.setup_race()` sets `powerups.enabled = (mode != SimConstants.RaceState.TUTORIAL)` (line 112), which only gates gift-star pickups at `powerup_system.gd:267`. Boost chevron pads at `powerup_system.gd:291` run unconditionally (`if track != null:`). On Backyard Oval, boost pad #1 sits at `(-5.55, -9.0)`, directly between Lesson 1's spawn `(-8.0, -9.0)` and Green Stop Pad 1 `(-1.0, -9.0)` (visible in `tests/screenshots/02_lesson1_straight.png`). Headless probe driving straight from Lesson 1 spawn at gentle 55% throttle confirmed `hit_boost=true`, `boost_events=1`, and `max_spd=5.62 u/s` (`+25%` above the `4.50 u/s` Training Turtle cap), pushing beginners straight past Stop Pad 1. Visual checks further confirmed the north boost pad sits directly underneath Lesson 5 Cone #2 (`/tmp/qa_r1/shots/09_lesson5_slalom.png`) and Lesson 2 Star #7 (`/tmp/qa_r1/shots/16_lesson2_corners.png`), while the south boost pad sits directly in front of the Lesson 5 garage doorway (`/tmp/qa_r1/shots/10_lesson5_parking.png`).
- Recommended fix: Add `boost_pads_enabled: bool = true` to `PowerupSystem` (set to `mode != SimConstants.RaceState.TUTORIAL` in `RaceWorld.setup_race()`, and `true` in Lesson 6), gate `powerup_system.gd:291` on `boost_pads_enabled`, and toggle boost pad mesh visibility in `TrackRenderer.sync_world()` from `world.powerups.boost_pads_enabled`.

### R1-QA-03 [P0 Critical] - Host finishing a LAN race terminates the race immediately for all remote clients

- Location: `game/scripts/sim/race_world.gd:573-589`, `game/scripts/sim/race_world.gd:325`, `game/scripts/sim/ai_driver.gd:49`, `game/scripts/net/lan_multiplayer.gd:588`
- Evidence: `LanMultiplayer.host_start_match()` assigns `ControlType.HUMAN` to the host kart and `ControlType.REMOTE` to all joined Wi-Fi clients (`lan_multiplayer.gd:588`). However, `RaceWorld._check_race_finished()` only checks `if k.control_type == SimConstants.ControlType.HUMAN:` (line 581). Headless probe confirmed that when Kart 0 (Host) has `finished = true` while Kart 1 (`REMOTE` client) is still on Lap 1, `world.step()` immediately switches `race_state` to `RaceState.FINISHED` (2), cutting off every client's race early. The same `HUMAN`-only check also ignores `REMOTE` players in `RaceWorld.step()` Family Catch-Up (line 325) and `AIDriver.compute_rubberband_scale()` (`ai_driver.gd:49`).
- Recommended fix: Introduce a helper `is_player_controlled(control_type)` returning `true` for both `ControlType.HUMAN` and `ControlType.REMOTE`, and use it in `_check_race_finished()`, Family Catch-Up, and AI rubber-banding. Pair this with converting disconnected remote peers to `ControlType.AI` (`R1-QA-10`) so a dropped client cannot stall race completion.

### R1-QA-04 [P0 Critical] - Malformed or spoofed UDP packets can empty `world.karts`, partially corrupt state, bypass host checks, or trigger unbounded parsing

- Location: `game/scripts/sim/race_world.gd:699-778`, `game/scripts/net/lan_multiplayer.gd:304-370`, `1093-1110`, `1233-1248`, `1418-1431`
- Evidence: Verified via four headless probes:
  - Zero-kart snapshot: A 19-byte packet with valid header and `kart_count = 0` passes `race_world.gd:699` (which only checks `kart_count > SimConstants.MAX_KARTS`), returns `true`, and resizes `world.karts` to `0`, causing empty-kart failure modes.
  - Partial mutation on truncated confetti tail: A snapshot declaring `conf_count = 10` without the 50 payload bytes mutates `sim_tick` (`1 -> 999`), `race_state`, `karts`, and `item_pads` before returning `false` at `race_world.gd:774`. Meanwhile, `LanMultiplayer.parse_snapshot_sample()` never parses or validates the pad/confetti tail, returning `valid = true` for the exact same corrupt packet.
  - Unauthenticated client RX: `_poll_client_game_rx()` resets `_last_host_heard_s = _clock_s` at line 1239 before verifying `_game_udp.get_packet_ip() == connected_host_ip` or port, allowing any stray/spoofed LAN UDP packet to keep timeouts alive or inject `DISCONNECT`/`START_MATCH`.
  - Missing packet size and per-tick loop caps: `_decode_ctrl_packet()` accepted a 40 KB `SKKC` JSON payload (unlike `decode_beacon()` which caps at 1024 bytes), and both host and client RX loops drain `get_available_packet_count() > 0` without a per-frame cap.
- Recommended fix: Require `kart_count >= 1 and kart_count <= SimConstants.MAX_KARTS` and validate exact buffer length (including `conf_count * 5` and valid unique `kart_id < kart_count`) BEFORE mutating any state in both `apply_snapshot()` and `parse_snapshot_sample()`. Reject control packets > 2048 bytes and snapshots > 1024 bytes, cap per-tick RX reads (e.g. 64 packets), and verify sender IP/port in `_poll_client_game_rx()` before accepting packets or updating `_last_host_heard_s`.

---

## P1 Bug / UX Findings

### R1-QA-05 [P1 Bug/UX] - Keyboard `Space`, `C`, and `R` stop working when a T12/gamepad is on Slot 0, and saving Calibration with no controller breaks Slot 0

- Location: `game/scripts/input/t12_input.gd:837-845,1383-1420`, `game/scripts/app_main.gd:1081-1102`
- Evidence: `_merge_keyboard_p1_fallback()` (lines 1383-1420) merges `W/S/A/D`, `G`, and `1-4`, but completely omits `KEY_SPACE` (power-up), `KEY_C` (camera), and `KEY_R` (reset). Headless probe confirmed that with a T12 assigned to Slot 0, pressing `W + SPACE + C + R` produces `thr=1.00 powerup=false cam=false reset=false`. Furthermore, when 0 USB controllers are connected (`_selected_cal_device_id == -1`) and the user saves defaults in Calibration, `AppMain._on_save_calibration()` calls `t12_input.set_slot_profile(0, profile)` (line 1094), which overwrites Slot 0's `preset` from `KEYBOARD_P1` to `T12_TWIN_STICK` (`device_id = -1`), breaking keyboard `Space`, `C`, and `R` until restart.
- Recommended fix: Add edge-detected `KEY_SPACE`, `KEY_C`, and `KEY_R` support to `_merge_keyboard_p1_fallback()` using dedicated keyboard fallback edge booleans so they do not interfere with HID button edges. In `_on_save_calibration()`, only reassign Slot 0 to the HID preset when `_selected_cal_device_id >= 0`.

### R1-QA-06 [P1 Bug/UX] - Plugging in a T12 USB-C transmitter mid-lesson is ignored, and replugging mid-lesson hijacks the 25% Turtle speed governor

- Location: `game/scripts/app_main.gd:1190-1194`, `game/scripts/input/t12_input.gd:421,1325-1330`
- Evidence: The Title Screen tells parents `"Plug in T12 USB-C anytime"`, yet `_on_joypad_connected()` guards `t12_input.auto_assign_slots()` behind `if not is_playing_state():` (`app_main.gd:1191`). Headless probe confirmed starting Lesson 1 on keyboard and plugging in a T12 leaves Slot 0 stuck on `KEYBOARD_P1` (`throttle = 0.00` from T12). Conversely, unplugging and replugging an already-assigned T12 mid-lesson calls `slot.reset_edges()`, resetting `last_aux_gov = -1`. On the next physics tick, an unconfigured Aux Ch5 (`0.0`) decodes to `1` (`45% Cruiser != -1`) and silently overrides Lesson 1's `25% Training Turtle` cap to `45% Cruiser` (probe confirmed `gov = 1`).
- Recommended fix: When a controller connects during a 1P lesson or race while Slot 0 uses `KEYBOARD_P1` or `TOUCH_TWIN_STICK`, bind the controller to Slot 0 immediately (while keeping keyboard fallback active). Prime `slot.last_aux_gov` from the current Ch5 reading upon bind, reconnect, and calibration save so Aux Ch5 only triggers a governor change when the physical switch is moved.

### R1-QA-07 [P1 Bug/UX] - Calibration Wizard `"Next Step ->"` double-triggers across `MenuUI` and `AppMain`, and `apply_to_profile()` misses aux/reverse axis collisions

- Location: `game/scripts/ui/menu_ui.gd:623,1557-1565`, `game/scripts/app_main.gd:762-770,1062-1079`, `game/scripts/input/calibration_wizard.gd:450-452`
- Evidence: Three calibration defects verified in headless probes:
  - Double-trigger on `"Next Step ->"`: At Step 2 (`STIR_CIRCLES`), `MenuUI` calls `_cal_wizard_ref.confirm_step(true)` (advancing `step` to `2 = ASSIGN_THROTTLE`) and then emits `calibration_action("next")`. `AppMain._on_calibration_action()` then hits `elif calibration_wizard.step < TEST_DRIVE: calibration_wizard.apply_to_profile()`, prematurely populating `built_profile` and enabling `Save Profile` before throttle or steer have been assigned.
  - `"Skip (Use Defaults)"` at `HANDS_OFF` enables `Save Profile` while leaving `step == 0` (`"Step 1 of 4: Hands Off Sticks"`) instead of entering Step 4 (`TEST_DRIVE`).
  - `CalibrationWizard.apply_to_profile()` checks axis collision for `aux_governor_axis` (line 450), but ignores `aux_powerup_axis` (5), `reverse_axis_index` (6), and `aux_reset_axis` (7) (probe confirmed `thr=5 str=6` left `aux_pwr=5` and `rev_axis=6`). Also, unplugging the calibrated device mid-wizard never resets `_selected_cal_device_id` (`app_main.gd:763`) or hides `_cal_device_option` (`menu_ui.gd:623`).
- Recommended fix: Handle wizard state transitions exclusively in `AppMain._on_calibration_action()` (remove duplicate mutations from `MenuUI`), advance `"Skip"` cleanly to `Step.TEST_DRIVE`, clear all colliding aux/reverse axes in `apply_to_profile()`, and clear `_selected_cal_device_id` / `_cal_device_option` when the selected device disconnects.

### R1-QA-08 [P1 Bug/UX] - Turning onto the wrong branch at the Figure-8 crossover falsely promotes the kart to 1st place with `CP 0/6`

- Location: `game/scripts/sim/race_world.gd:556-565`, `game/scripts/sim/track_data.gd:206-226`
- Evidence: Headless probe drove Kart 0 into the Figure-8 crossover (`p ~ 0.11`) and turned left onto the NW branch, skipping the East loop completely. Once lateral distance exceeded `road_half_width * 2.2`, `project_point_with_hint()` fell back to global projection and snapped `track_progress` to `0.725`. Because `_compute_total_progress()` only adjusts `p` when `p > 0.75` (`race_world.gd:560`), `total_race_progress` jumped to `0.725` with `checkpoints_cleared = 0`, placing Kart 0 in **1st place** (`rank = 1`) with `wrong_way = false`. (Reversing past Start/Finish after clearing CP 1 produces a similar rank jump on any track.)
- Recommended fix: Compute `total_race_progress` strictly relative to `checkpoints_cleared` (base progress `float(checkpoints_cleared) / float(total_cps)` plus clamped fractional progress toward the next expected checkpoint `cps[checkpoints_cleared]`), preventing rank inflation from wrong branches or backward laps.

### R1-QA-09 [P1 Bug/UX] - Kart-vs-kart bumps next to foam walls push karts outside borders and cause repeated wall-hit oscillation

- Location: `game/scripts/sim/race_world.gd:391-421`, `game/scripts/sim/kart_physics.gd:295-348,353-395`
- Evidence: `RaceWorld.step()` resolves soft borders inside `KartPhysics.step_kart()` before running pairwise `resolve_kart_vs_kart()`, with no post-bump border clamp. Headless probe squeezing Kart 0 against the south wall with Kart 1 measured post-step wall penetration (`0.036 u`), `12` fresh `wall_hits`, and `12` `bumper_boing` events inside 1 second (60 ticks). Tight wall-pinning clusters were also visible in `tests/screenshots/04_track2_sunny_park.png` and `05_track3_toyroom.png`.
- Recommended fix: Run a position-only soft-border clamp pass after `resolve_kart_vs_kart()` in `RaceWorld.step()` so two karts can never push one another into a foam barrier, and add a short (`0.25 s`) per-kart-pair bump audio cooldown so side-by-side contact cannot flood the 8-voice SFX mixer.

### R1-QA-10 [P1 Bug/UX] - LAN Multiplayer session lifecycle gaps: frozen dropped-client kart, lost-`START_MATCH` restart stall, dead client `"Race Again"` button, missing client timers/SFX/cones, and unwired host lobby dropdowns

- Location: `game/scripts/net/lan_multiplayer.gd:579-610,738-755,1221-1231,1320-1325`, `game/scripts/app_main.gd:573-582,867-895,1279-1289`, `game/scripts/sim/race_world.gd:596-778`, `game/scripts/ui/menu_ui.gd:1651-1664,1755-1758,1991-2002`
- Evidence: Verified across headless probes and UI audit:
  - Mid-race disconnect: `_remove_peer()` erases the peer from `_peers`, leaving that `REMOTE` kart stopped dead on the track forever instead of falling back to AI control.
  - Restart stall: `host_start_match()` resets `world.sim_tick = 0` and sends `START_MATCH` once over unreliable UDP. If that packet is lost, `_handle_client_snapshot_packet()` drops all snapshots from the new race (`sample.sim_tick <= newest.sim_tick`, probe verified `500 -> 5` rejected).
  - Dead client `"Race Again"` button: On the Results screen, `restart_current_session()` calls `resume_game()` for LAN clients (`app_main.gd:578`), which is a no-op because `state == AppState.RESULTS != AppState.PAUSED`. Clicking `"Race Setup"` on Results (`menu_ui.gd:1997`) also leaves the LAN socket open without calling `lan_multiplayer.leave(true)`, and host disconnect while a client is `PAUSED` leaves the client on the Pause screen (`app_main.gd:1280`).
  - Missing client telemetry and audio: `pack_snapshot()` omits `lap_timer`, `best_lap_time`, `finish_time`, `magnet_target_id`, and `cones`, and clients never generate SFX events (`events = 0` in probe). LAN clients therefore see frozen `00:00.0` timers, `TOTAL RACING | BEST --:--.-` on the podium, missing Magnet arcs, upright cones, and silent gameplay (no countdown, pickup, boost, or lap SFX).
  - Unwired LAN Lobby UI controls: `_lan_track_option` and `_lan_gov_option` remain clickable while hosting (`/tmp/qa_r1/shots/04_lan_lobby.png`) but never call `lan_multiplayer.set_host_lobby_config()`. Leaving the manual port field empty evaluates `clampi(int(""), 1024, 65535) == 1024` (`menu_ui.gd:1756`), making `if port_val <= 0: port_val = 45872` dead code.
- Recommended fix: Convert dropped `REMOTE` peers to `ControlType.AI`. Include a `match_epoch: u8` byte in snapshots so clients reset `_snapshot_buffer` automatically on restart. Disable or hide `"Race Again"` for LAN clients on Results (or show `"Waiting for Host..."`), leave LAN cleanly when exiting Results to Race Setup, and handle `_on_lan_disconnected` from `PAUSED`/`RESULTS`. Transmit per-kart lap/best/finish timers in snapshots (or a final results packet) and synthesise client SFX from snapshot state transitions. Connect `item_selected` on host lobby dropdowns and validate `_lan_port_edit.text.is_valid_int()` before clamping.

### R1-QA-11 [P1 Bug/UX] - Lesson 6 power-up whitelist leaks into subsequent LAN races

- Location: `game/scripts/sim/powerup_system.gd:63-77`, `game/scripts/lessons/lesson_manager.gd:832-835`, `game/scripts/net/lan_multiplayer.gd:598`
- Evidence: Lesson 6 restricts items via `world.powerups.set_allowed_powerups([TURBO_STAR, BUBBLE_SHIELD])`. `PowerupSystem.setup_from_track()` never clears `allowed_powerups`. Headless probe confirmed that running `lan_multiplayer.host_start_match(world)` after Lesson 6 leaves `world.powerups.allowed_powerups == [1, 2]`, silently removing Confetti Slow and Friendly Magnet from LAN races.
- Recommended fix: Call `allowed_powerups.clear()` inside `PowerupSystem.setup_from_track()` so every new race starts with all four power-ups enabled unless explicitly restricted afterwards.

### R1-QA-12 [P1 Bug/UX] - Four `AudioStreamGenerator` / `AudioStreamGeneratorPlayback` ObjectDB leaks persist on graphical exit

- Location: `game/scripts/audio/sound_synth.gd:130-169`
- Evidence: Running `xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT_BIN" --verbose --path game -- --ci-fast --smoke-test` still logs:
  `WARNING: 4 ObjectDB instances were leaked at exit` with 2 `AudioStreamGenerator` and 2 `AudioStreamGeneratorPlayback` instances (`Reference count: 1`). Stopping players inside `_exit_tree()` during `get_tree().quit(0)` does not release `AudioServer` playback references before engine shutdown.
- Recommended fix: Provide a `shutdown()` method on `SoundSynth` that stops both `AudioStreamPlayer`s, clears `_motor_playback`/`_sfx_playback`, sets `stream = null`, and frees both players (invoked before `get_tree().quit()` and on `NOTIFICATION_WM_CLOSE_REQUEST` / `_exit_tree`), then re-verify `--verbose --ci-fast --smoke-test` exits with zero ObjectDB leaks.

### R1-QA-13 [P1 Bug/UX] - Android Touch Power-Up button double-fires on tap and stays visible in Lessons 1-5 when power-ups are disabled

- Location: `game/scripts/ui/hud_overlay.gd:602-625,680,1256-1268`
- Evidence: `_handle_multitouch_event()` emits `touch_powerup_pressed` on finger down (`InputEventScreenTouch(pressed=true)`), and `_touch_powerup_btn.pressed` emits `touch_powerup_pressed` a second time on finger lift. In addition, `_touch_powerup_btn.visible = _touch_visible` (line 680) ignores `world.powerups.enabled`, leaving a dead `"POWER-UP"` button on screen during Lessons 1-5 (visible in `/tmp/qa_r1/shots/15_tablet_4x3_lesson5_touch.png` and `17_android_20x9_lesson5_parking.png`). In 1P touch races (`/tmp/qa_r1/shots/12_android_20x9_1p_touch.png`), the held item is also duplicated in both the bottom-centre 1P power-up card and the right-hand touch button.
- Recommended fix: Set `_touch_powerup_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE` when driven by `_handle_multitouch_event()` (or suppress the `pressed` callback after touch down), show `_touch_powerup_btn` only when `_touch_visible and (world.powerups.enabled or primary_kart.held_powerup != PowerupType.NONE)`, and hide the redundant bottom-centre 1P power-up card while `_touch_visible` is true.

---

## P2 Polish Findings

### R1-QA-14 [P2 Polish] - Lesson 5 garage back-wall bump kicks the kart sideways at 1.6 u/s, and turning back toward the garage triggers `WRONG WAY!`

- Location: `game/scripts/sim/kart_physics.gd:341-343`, `game/scripts/sim/race_world.gd:540-553`
- Evidence: Headless probe showed gently touching the south back wall of the garage bay while parking nose-first triggers the anti-pinning rule (`WALL_ALIGN_THRESHOLD`), rotating yaw by `0.54 rad` (`31 deg`) and launching the kart sideways at `1.60 u/s`. Also, driving west along the south straight outside the bay to line up for parking (or looping back in Lesson 1 after overshooting a pad) triggers `is_wrong_way = true` (`WRONG WAY! TURN AROUND`).
- Recommended fix: Skip the `WALL_ALIGN_THRESHOLD` `1.6 u/s` anti-pinning kick when `proj.in_garage_bay` is true, and suppress wrong-way detection in non-lap tutorials (Lessons 1, 2, 3, and 5).

### R1-QA-15 [P2 Polish] - Non-lap tutorials display `LAP 1/3 / CP 0/4` on HUD, place Stop Pad 1 on the Start/Finish gantry, and play track checkpoint dings

- Location: `game/scripts/ui/hud_overlay.gd:738-747`, `game/scripts/sim/race_world.gd:462-509`, `game/scripts/lessons/lesson_manager.gd:494`
- Evidence: Visually verified in `tests/screenshots/02_lesson1_straight.png` and `03_lesson3_flip.png`. Top-left HUD shows `LAP 1/3  OOOO  CP 0/4` during Lessons 1, 2, 3, and 5 where laps are not the goal, Lesson 1 Green Stop Pad 1 overlaps the checkered Start/Finish strip and gantry shadow, and Backyard Oval's track checkpoints stay live and fire `checkpoint_ding` right over Lesson 3 Gate 2.
- Recommended fix: Display lesson objective progress (`PADS 1/3`, `STARS 3/8`, `PASS A - GATE 1/3`, `SLALOM 2/5`) in the top-left HUD for non-lap lessons, suppress track checkpoint events during non-lap tutorial steps, and shift Lesson 1 Stop Pad 1 slightly clear of `x = 0` (for example `x = -2.2` or `x = +2.0`).

### R1-QA-16 [P2 Polish] - Left gimbal `FWD` label is overlapped by the throttle stick dot at high throttle, and touch camera button shows `[C]`

- Location: `game/scripts/ui/hud_overlay.gd:410,794`
- Evidence: Visually confirmed in `tests/screenshots/02_lesson1_straight.png`, `04_track2_sunny_park.png`, `06_race_4p_powerups.png`, and `/tmp/qa_r1/shots/12_android_20x9_1p_touch.png`. Above ~65% throttle, the glowing white stick dot and green fill bar sit directly over `"FWD"`. In touch mode (`12..15`), the camera toggle button still displays `"[C] Fixed Overhead"`.
- Recommended fix: Reduce `travel_y` slightly (e.g. `0.34` instead of `0.39`) or draw `"FWD"` / `"BRK/REV"` outside the central vertical track so the stick dot never covers text, and drop the `"[C] "` prefix when `_touch_visible` is true.

### R1-QA-17 [P2 Polish] - 2-4P Party Race allows launching 3P/4P with fewer input devices connected, leaving unassigned karts unresponsive

- Location: `game/scripts/ui/menu_ui.gd:1532-1546`, `game/scripts/input/t12_input.gd:864-913`
- Evidence: On a desktop with 0 gamepads connected, selecting `3P` or `4P` assigns Slot 0 (`KEYBOARD_P1`), Slot 1 (`KEYBOARD_P2`), and Slots 2-3 (`Preset.NONE`) with no warning in Race Setup, so extra human karts sit immovable on the start grid.
- Recommended fix: Show a compact live device-assignment summary row in Race Setup (e.g. `P1: Keyboard WASD | P2: Keyboard IJKL | P3: Connect controller`) so families know which device drives each kart before pressing `"GO RACE!"`.

### R1-QA-18 [P2 Polish] - Figure-8 curved start grid ranks Player 2 ahead of Player 1 before launch

- Location: `game/scripts/sim/track_data.gd:921-936`
- Evidence: Visible in `/tmp/qa_r1/shots/13_android_20x9_4p_touch.png` and `14_android_16x9_4p_touch.png`: on Backyard Figure-8's curved start zone, grid slot 1 (`lat = +0.85`, inside of the curve) projects slightly ahead of slot 0 (`lat = -0.85`, outside of the curve), so Player 2 shows `1ST` and Player 1 shows `2ND` at `0.0 u/s` before race start.
- Recommended fix: Add a small longitudinal pole stagger (e.g. `+0.35 u` behind for slots 1 and 3) in `TrackData._build_start_grid()` so grid slot 0 always starts cleanly in 1st place on both straight and curved grids.

---

## Verified Strengths (No Action Needed)

- Headless deterministic simulation, input conditioning (5-stage spring and ratcheted throttle), procedural audio waveforms, lesson state machines, and LAN loopback tests all pass (`187/187`, `0` failures, `0` headless leaks).
- Orientation-flip sign math and Lesson 3 ghost stick vectors are accurate (`TOWARD - FLIP!` correctly guides Blue car-left to move screen-right).
- Wrong-way debounce produces zero false positives across all 4 tracks at 100% Turbo speed.
- Parent Corner speed cap ceiling properly clamps keyboard `1-4`, `G`, HUD tap, and T12 Aux Ch5 inputs.
- All 8 MenuUI screens (`title`, `lesson_picker`, `race_setup`, `calibration`, `lan_lobby`, `pause`, `results`, `parent_corner`) render cleanly at `1280x720` with legible contrast, crisp procedural vector stars/icons, and zero button overlap.
- Android landscape phone (`1600x720` / 20:9) and standard `1280x720` (16:9) Touch Gimbal layouts keep the `204x204` twin-stick wells and Power-Up button clear of the 4-player HUD cards.
