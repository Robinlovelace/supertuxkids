# SuperKidsKarts Round 2 Code Review (Claude Reviewer)

Review date: 2026-12-30  
Reviewed revision: `43d9865` (`Apply Round 1 review fixes across sim, lessons, LAN, input/audio, UI/render, packaging, and screenshots`)  
Scope: Complete Round 1 closure verification (`R1-CC-01..20` and `R1-QA-01..18`) plus deep cross-module Round 2 static audit across `game/scripts/`, `packaging/`, `game/export_presets.cfg`, and `.github/workflows/ci-and-package.yml`.

> **Important Auth Notice (Independent Static Review Fallback)**  
> Claude Code CLI (`/home/robin/.local/bin/claude`, v2.1.358) remains unauthenticated in Round 2 (`loggedIn: false`, `ANTHROPIC_API_KEY` unset). Exact Round 2 CLI diagnostics are recorded below, and every closure verdict and new finding in this document comes from a direct, independent line-by-line static code audit verified verbatim against the repository files rather than simulated Claude CLI output.

---

## 1. Round 2 Claude Code CLI Authentication Diagnostics

Commands executed in `/home/robin/.gemini/antigravity/scratch/superkidskarts`:

1. `/home/robin/.local/bin/claude auth status`
   - Exit code: `1`
   - Output:
     ```json
     {
       "loggedIn": false,
       "authMethod": "none",
       "apiProvider": "firstParty",
       "analyticsDisabled": false,
       "projectsDirectory": "/home/robin/.claude/projects",
       "configDirectory": "/home/robin/.claude",
       "loginExpiresAt": null,
       "consoleProfileSignInOffered": true,
       "consoleProfileSignInFirst": true
     }
     ```
2. `/home/robin/.local/bin/claude --version` -> `2.1.358 (Claude Code)`
3. `/home/robin/.local/bin/claude -p --tools "Read,Glob,Grep" --allowedTools "Read,Glob,Grep" --permission-mode dontAsk --no-session-persistence "Reply OK"`
   - Exit code: `1`
   - Output: `Failed to authenticate: OAuth session expired and could not be refreshed`
4. Environment check: `ANTHROPIC_API_KEY` is unset.

---

## 2. Executive Summary

- **Round 1 Closure**: 16 of 20 `R1-CC` items (and all matching `R1-QA` items) are cleanly closed. 4 Round 1 fix areas (`R1-CC-01`/`07`, `R1-CC-09`, `R1-CC-11`/`18`, and `R1-CC-17`) landed with subtle cross-module regressions or residual gaps documented below.
- **Packaging, udev, and CI**: All Round 1 fixes (`R1-CC-03`, `R1-CC-15`, `R1-CC-20`) are verified clean (`bash -n`, `udevadm verify`, `desktop-file-validate`, and YAML validation all passed with zero new defects).
- **New Round 2 Findings**: **0 P0**, **7 P1**, **3 P2** (10 verified findings total).

| Severity | Count | IDs |
| :--- | :---: | :--- |
| P0 Critical | 0 | None |
| P1 Bug / UX / Regression | 7 | `R2-CC-01` .. `R2-CC-07` |
| P2 Polish / Edge Case | 3 | `R2-CC-08` .. `R2-CC-10` |
| **Total New Round 2** | **10** | Across Sim, LAN, Input, Calibration, Render, and AppMain |

---

## 3. Round 1 Fix Closure Verification (`43d9865`)

| Round 1 IDs | Status | Verification Summary |
| :--- | :--- | :--- |
| `R1-CC-01` | Closed (with new R2 follow-ups) | `LanMultiplayer.host_step_world()` (`lan_multiplayer.gd:760-769`) flushes immediately on `COUNTDOWN -> RACING` and `-> FINISHED`, `AppMain` flushes on transition (`app_main.gd:967`), and `host_broadcast_results_keepalive()` (`lan_multiplayer.gd:774-782`, `app_main.gd:232-238`) broadcasts at 5 Hz on `RESULTS`. Follow-ups: `R2-CC-01`, `R2-CC-05`. |
| `R1-CC-02`, `R1-QA-03` | Closed (with new R2 follow-up) | `SimConstants.is_player_controlled()` (`sim_constants.gd:232-233`) covers `HUMAN` and `REMOTE` in `_check_race_finished()`, Family Catch-Up, and `AIDriver.compute_rubberband_scale()`. `_remove_peer()` (`lan_multiplayer.gd:1388-1394`) converts dropped remote karts to `AI`. Follow-up: `R2-CC-03`. |
| `R1-CC-03` | Closed | `packaging/99-edgetx-t12.rules` deleted and replaced by `packaging/70-edgetx-t12.rules` (runs before `73-seat-late.rules`), scoped to `SUBSYSTEM=="input", KERNEL=="event*|js*"` with `ENV{ID_INPUT_JOYSTICK}="1"`, `GROUP="plugdev"` removed, all build/verify/doc/CI refs updated, `udevadm verify` passes. |
| `R1-CC-04`, `R1-QA-02` | Closed | `PowerupSystem.boost_pads_enabled` (`powerup_system.gd:40, 291`) defaults to `mode != TUTORIAL` in `race_world.gd:122`, enabled in Lesson 6, and synced to mesh visibility in `track_renderer.gd:192-201`. Confirmed visually in `02_lesson1_straight.png` and `07_lesson5_parking.png`. |
| `R1-CC-05`, `R1-QA-09` | Closed | `RaceWorld.step()` records `prev_positions` before stepping, runs `resolve_kart_vs_kart()` and `clamp_to_soft_borders()` before `_update_checkpoints()` and `_update_wrong_way()` (`race_world.gd:344-441`), and applies a 0.25 s per-pair `_bump_sfx_cooldowns` gate. |
| `R1-CC-06`, `R1-QA-14` | Closed | `KartPhysics.resolve_soft_borders()` (`kart_physics.gd:325-346`) gates anti-pinning yaw nudge and minimum-speed kick on `kart.last_throttle > 0.12` and `not proj.in_garage_bay`. Lessons 1, 2, 3, and 5 set `wrong_way_enabled = false`. |
| `R1-CC-07`, `R1-QA-04` | Closed (with new R2 follow-up) | Snapshot v2 (`SNAPSHOT_HEADER_BYTES = 16`, `SNAPSHOT_KART_BYTES = 32`) aligns byte-for-byte between `race_world.gd:664-948` and `lan_multiplayer.gd:328-420`, validates all bounds and exact packet length before mutating state, and carries `match_epoch`, `lap_timer`, `best_lap_time`, `finish_time`, and `magnet_target_id`. Follow-up: `R2-CC-01`. |
| `R1-CC-08`, `R1-QA-05` | Closed (with new R2 follow-up) | `T12Input._merge_keyboard_p1_fallback()` (`t12_input.gd:1395-1410`) adds rising-edge `KEY_SPACE`, `KEY_C`, and `KEY_R` using dedicated `prev_kb_fallback_*` booleans. Follow-up: `R2-CC-06` (`TOUCH_TWIN_STICK` still skips keyboard fallback). |
| `R1-CC-09`, `R1-QA-07` | Regressed in part (`R2-CC-04`) | Secondary colliding axes and `use_gamepad_triggers` / `alt_steer_axis_index` are cleared (`calibration_wizard.gd:462-479`), `skip_to_defaults()`/`skip_to_test_drive()` advances cleanly to `TEST_DRIVE`, `AppMain` owns step transitions, and no-device Save/disconnect are handled. However, the new `step_baseline` comparison introduces `R2-CC-04`. |
| `R1-CC-10` | Closed | Lesson 5 (`lesson_manager.gd:820-855`) checks all remaining gates forward and auto-skips missed gates once `rel_p > 0.032`, always unlocking Garage Bay parking while deducting missed gates from 3-star mastery. |
| `R1-CC-11`, `R1-QA-10` | Mostly closed (follow-ups `R2-CC-01`, `03`, `05`) | Mid-race `JOIN_REQ` rejected with `"Race in progress"`, peer inputs cleared in `host_start_match()`, host lobby dropdowns wired via `lan_lobby_config_changed`, empty port parsed safely with `is_valid_int()`, Results disables `"Race Again"` for clients and emits `lan_leave` on `"Race Setup"`, and `_on_lan_disconnected()` handles `PAUSED`/`RESULTS`. |
| `R1-CC-12` | Closed | `_poll_client_game_rx()` verifies sender IP and port (`lan_multiplayer.gd:1397-1425`) before refreshing `_last_host_heard_s`. Enforces `MAX_CTRL_PACKET_BYTES = 2048`, `MAX_SNAPSHOT_PACKET_BYTES = 1024`, `MAX_PACKETS_PER_POLL = 64`, `MAX_DISCOVERED_ROOMS = 16`, and `is_valid_ip_address()` in `join_room()`. |
| `R1-CC-13`, `R1-QA-13` | Closed | `HudOverlay._input()` returns early when `not _touch_visible` and marks handled touch events (`hud_overlay.gd:579-592`), `_touch_powerup_btn` uses `MOUSE_FILTER_IGNORE` with no `Button.pressed` callback, touch and desktop power-up panels hide in Lessons 1-5, and `AppMain` uses a single `trigger_touch_powerup()` path. |
| `R1-CC-14`, `R1-QA-01` | Closed (with P2 follow-up `R2-CC-08`) | Tutorial banner moved to top-centre below Orientation Pill (`hud_overlay.gd:1132-1215`) and Backyard Oval overhead camera adjusted (`camera_rig.gd:97-100`), leaving Garage Bay and Driver's Stand 100% clear (`07_lesson5_parking.png`). Paused LAN client sends neutral frames (`app_main.gd:216-219, 621-623`). |
| `R1-CC-15` | Closed | CI (`ci-and-package.yml:142-179`) always generates a separate `$RUNNER_TEMP/debug.keystore` alongside any decoded release keystore verified via `keytool -list`. `build_all.sh` isolates `XDG_CONFIG_HOME` in `mktemp -d` with `EXIT` cleanup, keeps ephemeral keystores out of `dist/`, and removes hardcoded `/home/robin/` paths. |
| `R1-CC-16`, `R1-QA-08`, `R1-QA-11` | Closed (with P2 polish `R2-CC-10`) | `_compute_total_progress()` (`race_world.gd:601-632`) anchors progress to `checkpoints_cleared`, blocking Figure-8 wrong-branch and reverse-from-grid rank jumps. `PowerupSystem.setup_from_track()` calls `allowed_powerups.clear()` (`powerup_system.gd:64`). |
| `R1-CC-17`, `R1-QA-06`, `R1-QA-17` | Regressed in part (`R2-CC-07`) | `_prime_slot_aux_governor()` prevents Ch5 from hijacking Lesson 1's 25% cap, `try_hotplug_bind_primary()` binds mid-play, and Race Setup shows a 2-4P controller note (`menu_ui.gd:2415-2434`). However, `_on_joypad_connected()` has a 2-4P Pause wipe bug (`R2-CC-07`). |
| `R1-CC-18`, `R1-QA-12` | Regressed in part (`R2-CC-02`) | `SoundSynth.shutdown()` eliminates the 4 graphical `AudioStreamGenerator` ObjectDB leaks, and `_env_note()` smooths arpeggio boundaries (`sound_synth.gd:155-204, 483-490`). However, overlapping client SFX implementations introduced double SFX (`R2-CC-02`). |
| `R1-CC-19`, `R1-QA-15`, `R1-QA-16` | Closed | `KartRenderer._apply_shadow_mode()` restores cached base shadow modes (`kart_renderer.gd:441, 1163-1182`), `DualGimbalPreviewWidget` caches `_box` (`menu_ui.gd:306-316`), non-lap lessons show objective HUD progress (`hud_overlay.gd:738-770`), Stop Pad 1 sits clear of Start/Finish (`lesson_manager.gd:505`), `FWD` label clears the stick dot (`08_android_touch_hud.png`), and touch mode drops `[C]`. |
| `R1-CC-20`, `R1-QA-18` | Closed | `verify_packages.sh:235-250` runs `--headless -- --smoke-test` (`SMOKE_TEST_OK`) by default, CI runs it across Linux/Windows/macOS (`ci-and-package.yml:204, 265-287, 300-314`), and `TrackData._build_start_grid()` (`track_data.gd:921-931`) adds `pole_stagger = 0.40`. |

---

## 4. P1 Findings (New Round 2 Bugs and Regressions)

### R2-CC-01 [P1 Regression] LAN clients always display `TOTAL RACING` (0.0 s) and stale best lap for the final finisher on the Results Podium
- **Files**: `game/scripts/net/lan_multiplayer.gd:1137-1174`, `game/scripts/app_main.gd:950-974`, `game/scripts/app_main.gd:219-225`, `game/scripts/ui/menu_ui.gd:2613-2615`
- **Problem**: In `LanMultiplayer.apply_interpolated_to_world()` (`lan_multiplayer.gd:1141-1174`), line 1142 calls `world.apply_snapshot(newest.raw_bytes)`, setting `world.race_state = FINISHED` and populating authoritative `k.finished = true`, `k.finish_time`, and `k.best_lap_time` from `newest`. Immediately afterward, lines 1147-1174 overwrite `k.finished`, `k.finish_time`, `k.best_lap_time`, `k.lap`, and `k.rank` using `get_interpolated_karts()`, which samples `_render_host_time_s = newest.host_time_s - 0.080` (two snapshots earlier, before the final human player crossed the line). Immediately after `lan_multiplayer.poll(dt, world)` returns, `AppMain._step_playing_lan()` (`app_main.gd:965-973`) sees `world.race_state == FINISHED`, calls `_build_race_results_context()` -> `world.get_standings()`, and transitions permanently to `AppState.RESULTS`. Because `world.race_state` is un-interpolated while per-kart `finished` and `finish_time` were rolled back 80 ms, the final finisher arrives on the Results Podium with `finished == false` and `finish_time == 0.0`, rendering `TOTAL RACING` instead of their actual finish time (and dropping any final-lap personal best) on every normal LAN race.
- **Recommended fix**: In `LanMultiplayer.apply_interpolated_to_world()`, when `newest.race_state == SimConstants.RaceState.FINISHED`, skip overwriting `finished`, `finish_time`, `best_lap_time`, `lap`, `checkpoints_cleared`, and `rank` from `interp_karts` (or skip interpolation completely once `newest.race_state == FINISHED` and apply `newest` directly, still updating `control_type`, `display_name`, and `palette_index`). Even during `RACING`, never let `interp_karts` regress `k.finished` from `true` back to `false` or zero out a non-zero `k.finish_time`.

### R2-CC-02 [P1 Regression] Double SFX (~80 ms apart) on LAN clients plus 4 unrecognised SFX names in `AppMain`'s fallback
- **Files**: `game/scripts/app_main.gd:957-959`, `game/scripts/app_main.gd:1461-1518`, `game/scripts/net/lan_multiplayer.gd:1145, 1550-1680`, `game/scripts/audio/sound_synth.gd:16-30, 267-275`
- **Problem**: Both Round 1 fixers independently implemented LAN client SFX synthesis, creating a cross-module bug:
  1. When a new snapshot arrives on tick `T`, `LanMultiplayer._synthesise_client_sfx(newest, world)` (`lan_multiplayer.gd:1145, 1550`) emits gameplay SFX events from the un-interpolated `newest` snapshot into `world.events`. `AppMain._step_playing_lan()` (`app_main.gd:957-959`) plays them via `_consume_all_audio_events(false)` and calls `_sync_or_synthesize_lan_client_sfx(false)` with `should_play = false`. However, `apply_interpolated_to_world()` has already overwritten `world.get_kart(local_idx)` with the 80 ms delayed interpolated kart state, so `_lan_prev_*` records the old pre-event values.
  2. About 80 ms (~5 physics ticks) later, when `_render_host_time_s` catches up and `world.events` is empty (`had_events == false`), `_sync_or_synthesize_lan_client_sfx(true)` sees `pk.checkpoints_cleared`, `pk.held_powerup`, `pk.turbo_timer`, `pk.bubble_timer`, and `pk.magnet_timer` step upward on the interpolated kart and fires `sound_synth.play_sfx()` a **second time** for every checkpoint, star pickup, Turbo Star, Bubble Shield, and Friendly Magnet.
  3. In addition, four SFX names passed directly to `sound_synth.play_sfx()` in `app_main.gd:1490, 1492, 1502, 1506` (`"race_finish"`, `"lap_complete"`, `"confetti_burst"`, `"boost_pad"`) are not in `SoundSynth.SUPPORTED_SFX` (`sound_synth.gd:16-30`, where `play_sfx()` does not call `resolve_event_to_sfx()`), so they silently return `false`.
- **Recommended fix**: Remove the duplicate `_sync_or_synthesize_lan_client_sfx()` tracker and `_lan_prev_*` fields from `AppMain` completely, relying exclusively on `LanMultiplayer._synthesise_client_sfx()` -> `world.events` -> `_consume_all_audio_events(false)` as the single source of truth for LAN client audio.

### R2-CC-03 [P1 Bug] Remaining LAN clients keep a stale `local_kart_id` when an earlier peer leaves before `host_start_match()`, breaking HUD, turn arcs, motor hum, and camera
- **Files**: `game/scripts/net/lan_multiplayer.gd:657-661`, `game/scripts/net/lan_multiplayer.gd:1431-1480`, `game/scripts/app_main.gd:984-986, 1414`
- **Problem**: Suppose Host (`kart_id = 0`), Client A (`peer_id = 1, kart_id = 1`), and Client B (`peer_id = 2, kart_id = 2`) join a lobby, and Client A leaves before the race starts (or drops during Race 1 before a rematch). When the host calls `host_start_match()` (`lan_multiplayer.gd:657-661`), it compacts `sorted_peers` so Client B is reassigned `p.kart_id = 1` and broadcasts `START_MATCH` with updated `players` entries. However, Client B only assigns `local_kart_id` inside `"JOIN_ACK"` (`lan_multiplayer.gd:1432`) and never refreshes `local_kart_id` from `"LOBBY_STATE"` (`lines 1451-1458`) or `"START_MATCH"` (`lines 1460-1480`). Client B stays stuck on `local_kart_id == 2` while `world.karts` has only indices `0` and `1`:
  - `apply_interpolated_to_world()` (`line 1178`) marks neither kart as `ControlType.HUMAN`, removing Blue/Orange ground turn arcs from Client B's kart.
  - `HudOverlay._find_primary_kart()` finds no `HUMAN` kart and falls back to `world.karts[0]`, displaying the **Host's** speed, lap, position, orientation, and power-up on Client B's HUD.
  - `AppMain.sync_visuals_and_audio()` (`app_main.gd:985-986, 1018`) calls `world.get_kart(2)` -> `null`, silencing Client B's electric motor audio permanently (and if the host enabled an AI kart at slot 2, Client B's Chase Cam tracks the AI kart instead of their own kart).
- **Recommended fix**: Inside `_apply_client_players_list()` (called by `JOIN_ACK`, `LOBBY_STATE`, and `START_MATCH`), scan entries for `int(entry.get("peer_id", -1)) == local_peer_id` and update `local_kart_id = int(entry.get("kart_id", local_kart_id))`.

### R2-CC-04 [P1 Regression] Calibration Wizard `step_baseline` falsely registers releasing a stick back to centre as an inverted axis and traps ratcheted throttles left high after Step 1
- **Files**: `game/scripts/input/calibration_wizard.gd:251-254`, `game/scripts/input/calibration_wizard.gd:265-345`, `game/scripts/input/calibration_wizard.gd:533-553`
- **Problem**: Round 1 added `_capture_step_baseline()` on `_enter_step(ASSIGN_THROTTLE)` and `_enter_step(ASSIGN_STEER)` and changed detection to compare `active_axes[i] - step_baseline[i]` alone (`calibration_wizard.gd:266-267, 312-313`). This creates two real-world hardware regressions:
  1. **Stick-release hijack (wrong/inverted axis)**: In Step 3 (`ASSIGN_THROTTLE`), pushing a twin-stick left gimbal UP often deflects left-stick X (Rudder, axis 3) slightly (e.g. `+0.50`). When Step 3 finishes after 0.35 s, `_enter_step(ASSIGN_STEER)` snapshots `step_baseline[3] = +0.50` while the thumb is still on the stick. As soon as the user releases the left stick and it springs back to rest (`0.0`), `delta = 0.0 - 0.50 = -0.50` (`abs >= 0.45`). Holding hands off for 0.35 s while moving a thumb to the right stick immediately locks `ASSIGN_STEER` onto **Rudder (axis 3) inverted** without touching the steering stick. The identical failure occurs when `auto_advance_stir = true` exits `STIR_CIRCLES` (`lines 251-254`) while sticks are deflected at extremes.
  2. **Ratcheted throttle trap**: On a non-spring-centred Mode 2 T12, if the child stops stirring circles with the ratcheted throttle stick near the top (e.g. `+0.70`), `_capture_step_baseline()` sets `step_baseline[2] = +0.70`. Pushing UP to `+1.0` yields only `+0.30 < ASSIGN_MOVE_THRESHOLD (0.45)` and never triggers. Pulling the stick DOWN to `-1.0` to try again yields `delta = -1.70`, and pausing 0.35 s at bottom locks throttle as **inverted** (`_candidate_sign < 0.0`), which also tricks `_classify_throttle_ratcheted()` into classifying it as **spring-centred (`false`)**!
- **Recommended fix**:
  1. In `_update_assign_throttle()` and `_update_assign_steer()`, require a candidate axis to move **away from `rest_values[i]`** (`absf(active_axes[i] - rest_values[i]) >= ASSIGN_MOVE_THRESHOLD`) AND either start near `rest_values[i]` or move strictly further away from `rest_values[i]` than `step_baseline[i]` (ignoring any motion returning toward `rest_values[i]`).
  2. When an axis moves back toward `rest_values[i]` during the step, ratchet `step_baseline[i]` toward `rest_values[i]` (`step_baseline[i] = active_axes[i]` whenever `absf(active_axes[i] - rest_values[i]) < absf(step_baseline[i] - rest_values[i])`). That way, lowering a ratcheted throttle back to bottom resets its baseline cleanly without triggering an inverted detection, and pushing UP from bottom always registers `+1.0` (`inverted = false`, `ratcheted = true`).

### R2-CC-05 [P1 Bug] Non-monotonic `match_epoch` check (`!=`) lets a delayed Epoch N keepalive snapshot revert an Epoch N+1 rematch
- **Files**: `game/scripts/net/lan_multiplayer.gd:652`, `game/scripts/net/lan_multiplayer.gd:1499-1518`
- **Problem**: While the host is on `AppState.RESULTS`, `host_broadcast_results_keepalive()` emits Epoch `N` `FINISHED` snapshots at 5 Hz. When the host starts a rematch, `host_start_match()` increments `_host_match_epoch` (`1..255` via `(_host_match_epoch % 255) + 1`) and sends `START_MATCH` (`epoch = N + 1`) plus Snapshot 0 of Epoch `N + 1`. In `_handle_client_snapshot_packet()` (`lan_multiplayer.gd:1499`), the client checks `sample.match_epoch != _client_match_epoch`. Because UDP packets can reorder on Wi-Fi, any delayed Epoch `N` `FINISHED` keepalive packet arriving right after `START_MATCH (epoch = N + 1)` matches `N != N + 1`, flips `_client_match_epoch` **backward** to `N`, clears `_snapshot_buffer`, applies `FINISHED` (kicking the client back to `RESULTS`), and then triggers a second `match_started` / 3D track rebuild when the next Epoch `N + 1` snapshot arrives.
- **Recommended fix**: Compare epochs directionally in modular `1..255` arithmetic (or `0..255` with `(_host_match_epoch + 1) & 0xFF`). For the current `1..255` space, compute `var fwd_diff: int = posmod(sample.match_epoch - _client_match_epoch, 255)`: accept `fwd_diff == 0` as current epoch, treat `fwd_diff >= 1 and fwd_diff <= 127` as a newer match epoch (handles `255 -> 1` wraparound cleanly), and **drop** `fwd_diff > 127` as a stale packet from an older match.

### R2-CC-06 [P1 Bug/UX] Keyboard controls break completely for Player 1 on touchscreen laptops/Chromebooks or whenever Touch Gimbals are turned ON
- **Files**: `game/scripts/input/t12_input.gd:953-955`, `game/scripts/input/t12_input.gd:1269-1270`, `game/scripts/app_main.gd:410-416`
- **Problem**: `AppMain.is_touch_mode_active()` (`app_main.gd:410-416`) returns `true` whenever `touch_gimbals_mode == "on"` OR (under the default `"auto"` setting) whenever `DisplayServer.is_touchscreen_available()` is `true`, which is true on Windows 2-in-1 laptops, Surface tablets, touchscreen ThinkPads, Chromebooks, and Android tablets with physical keyboards. When 0 USB controllers are connected, `T12Input.auto_assign_slots(1, true)` (`t12_input.gd:953-955`) assigns Slot 0 to `Preset.TOUCH_TWIN_STICK`. Inside `T12Input.poll_slot()` (`t12_input.gd:1269-1270`), `Preset.TOUCH_TWIN_STICK` calls only `_poll_touch()` and omits `_merge_keyboard_p1_fallback()` (unlike HID presets at `lines 1258-1260`). As a result, `WASD`, Arrow keys, `Space`, `C`, `R`, `G`, and `1-4` are completely dead for Player 1 on every touchscreen laptop and whenever a desktop user previews Touch Gimbals in Parent Corner.
- **Recommended fix**: In `T12Input.poll_slot()` (`t12_input.gd:1269-1270`), mirror the HID slot fallback check for Slot 0:
  ```gdscript
  Preset.TOUCH_TWIN_STICK:
      _poll_touch(slot, frame, t_dr, s_dr)
      if slot_idx == 0 and allow_p1_keyboard_fallback and not _is_preset_assigned_other(Preset.KEYBOARD_P1, 0):
          _merge_keyboard_p1_fallback(slot, frame, t_dr, s_dr)
  ```

### R2-CC-07 [P1 Regression] Hotplugging a controller while `PAUSED` in a 2-4P local party race wipes Players 2-4 to `Preset.NONE`, and `try_hotplug_bind_primary()` cannot replace a disconnected Slot 0 HID
- **Files**: `game/scripts/app_main.gd:1306-1315`, `game/scripts/input/t12_input.gd:857-859`
- **Problem**:
  1. In `AppMain._on_joypad_connected()` (`app_main.gd:1307-1315`), `is_playing_state()` returns `false` when `state == AppState.PAUSED` (or `CALIBRATION`). Plugging in (or replugging) any USB controller while paused during a 2P/3P/4P local party race falls through to the `else:` branch and executes `t12_input.auto_assign_slots(1, is_touch_mode_active())`, clearing Slots 1, 2, and 3 to `Preset.NONE`. When the family resumes the race, Players 2-4 are permanently unresponsive.
  2. In `T12Input.try_hotplug_bind_primary()` (`t12_input.gd:857-859`), Slot 0 is only eligible if `slot0.preset == KEYBOARD_P1 or slot0.preset == TOUCH_TWIN_STICK`. If a player unplugs their T12 mid-lesson (`slot0.preset` stays `T12_TWIN_STICK` with `slot0.device_id == -1`) and plugs in a different replacement controller (such as a gamepad or second T12 with a different GUID), `_register_detected_device()` does not match `disconnected_profile_key` and `try_hotplug_bind_primary()` returns `false`, leaving the replacement controller unbound.
- **Recommended fix**:
  1. In `AppMain._on_joypad_connected()`, check `var in_active_session: bool = is_playing_state() or state == AppState.PAUSED or (state == AppState.CALIBRATION and _calibration_return_state == AppState.PAUSED)`. During an active multi-player session (`local_humans > 1`), bind the newly connected controller only into an unassigned (`Preset.NONE`) or disconnected (`device_id == -1`) human slot rather than calling `auto_assign_slots(1, ...)`. Never call `auto_assign_slots(1)` while `state == AppState.CALIBRATION`.
  2. In `T12Input.try_hotplug_bind_primary()`, also allow binding when `slot0.preset == Preset.NONE` or (`_is_hid_preset(slot0.preset)` and `slot0.device_id < 0`).

---

## 5. P2 Findings (Polish and Hardening)

### R2-CC-08 [P2 LAN/UX] Paused LAN client accumulates undrained `world.events`, snaps Chase Cam to Host kart 0, and times out after 5 s in Calibration
- **Files**: `game/scripts/app_main.gd:204-207`, `game/scripts/app_main.gd:214-227`, `game/scripts/app_main.gd:984-986`
- **Problem**: Three related LAN pause edge cases:
  1. While a LAN client is `PAUSED` (`app_main.gd:219`), `lan_multiplayer.poll(dt, world)` runs `apply_interpolated_to_world(world)` -> `_synthesise_client_sfx()`, appending events to `world.events` on every snapshot without draining them. When the client unpauses, all accumulated events from the pause period play simultaneously in a burst.
  2. In `AppMain.sync_visuals_and_audio()` (`app_main.gd:984-986`), `primary_idx = lan_multiplayer.local_kart_id` is gated strictly on `state == AppState.PLAYING_LAN`. Pausing snaps `primary_idx` to `0` (Host kart), whipping Chase Cam away from the client's kart while paused.
  3. Opening `"T12 Setup"` from Pause during a LAN race transitions to `AppState.CALIBRATION` (`app_main.gd:204-207`), which never calls `lan_multiplayer.poll(dt)`. After `PEER_TIMEOUT_SEC` (5.0 s), the LAN connection drops with `"Connection timed out"`.
- **Recommended fix**: Call `world.clear_events()` inside the paused LAN client branch (`app_main.gd:219`), extend `app_main.gd:985` to include `(state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LAN)`, and poll `lan_multiplayer.poll(dt)` (plus send neutral input if client) in `AppState.CALIBRATION` whenever `_calibration_return_state == AppState.PAUSED and _resume_play_state == AppState.PLAYING_LAN`.

### R2-CC-09 [P2 Render/UX] Checkpoint 0 strip and beacon stay lit pulsing gold in non-lap RC School Lessons 1, 2, 3, and 5
- **Files**: `game/scripts/render/track_renderer.gd:165-190`, `game/scripts/sim/race_world.gd:123`
- **Problem**: Lessons 1, 2, 3, and 5 disable track checkpoints (`world.checkpoints_enabled = false`) and hide Lap/CP telemetry from the HUD, but `TrackRenderer.sync_world()` (`track_renderer.gd:165-190`) still illuminates Checkpoint 0 in pulsing gold on the East curve (visible in `tests/screenshots/02_lesson1_straight.png`, `03_lesson3_flip.png`, and `07_lesson5_parking.png`). On Lesson 1 and Lesson 5, this pulsing yellow strip draws attention away from the active green Stop Pads and Slalom/Garage objectives.
- **Recommended fix**: In `TrackRenderer.sync_world()`, check `world.checkpoints_enabled`: when `false`, render all checkpoint beacons and ground strips in dim neutral white/grey (or hide the glowing next-CP gold highlight).

### R2-CC-10 [P2 Sim] `RaceWorld._compute_total_progress()` distorts real metre distances by up to ~1.4x across Figure-8's unequal checkpoint segments
- **Files**: `game/scripts/sim/race_world.gd:601-632`, `game/scripts/sim/track_data.gd:575`
- **Problem**: `backyard_figure8` places 6 checkpoints at progress `[0.24, 0.36, 0.48, 0.72, 0.84, 0.0]`, giving segment lengths of `0.24` (25.8 m) and `0.12` (12.9 m). Line 632 computes `float(k.lap - 1) + (float(cleared) + seg_frac) / float(total_cps)`, assigning uniform `1/6` (`0.1667`) weight to every segment. Ranking order remains monotonic, but `lead_dist = (prog_a - prog_b) * track.total_length` in `AIDriver.compute_rubberband_scale()` and Family Catch-Up compresses gaps on the long crossover segments by `0.69x` and stretches gaps on the short apex segments by `1.39x`.
- **Recommended fix**: Replace line 632 with `return float(k.lap - 1) + prev_p + seg_frac * span`. Because `seg_frac` is clamped in `[0.0, 0.995]` (and `[-0.95, -0.001]` behind start when `cleared == 0`), this keeps the exact anti-cheat monotonicity guarantee while making `total_race_progress * track.total_length` equal true arc-length metres everywhere on all 4 tracks.

---

## 6. False Positives Checked and Filtered Out (Round 2)

The following Round 2 suspects were audited against source code and engine behaviour and confirmed **not** to be bugs:

1. **`_host_match_epoch` u8 wraparound (`255 -> 0`)** (`game/scripts/net/lan_multiplayer.gd:652`): `_host_match_epoch = (_host_match_epoch % 255) + 1` cycles strictly through `1..255` (`255 -> 1`, never `0` or `256`), and `pack_snapshot()` masks `match_epoch & 0xFF`. (The real epoch issue is non-monotonic UDP reordering, reported as `R2-CC-05`.)
2. **Snapshot v2 binary field alignment** (`game/scripts/sim/race_world.gd:664-948`, `game/scripts/net/lan_multiplayer.gd:328-420`, `game/scripts/sim/sim_constants.gd:173-179`): Verified byte-by-byte: 16-byte header, 32 bytes per kart (exact match on `u8`/`s16`/`u16`/`s8` types and scales), 3-byte item pad mask, and `1 + 5 * conf_count` confetti tail (`max 228 B <= 1024 B`).
3. **Windows CI `Start-Process -RedirectStandardOutput` on release GUI `.exe`** (`.github/workflows/ci-and-package.yml:265-287`, `game/export_presets.cfg:56`): Godot 4's `os_windows.cpp` preserves caller-redirected `STD_OUTPUT_HANDLE` file handles in `RedirectIOToConsole()`, and GDScript `print()` remains active in release templates, so `SMOKE_TEST_OK` reaches `$smokeOut` reliably.
4. **`packaging/build_all.sh` isolated `XDG_CONFIG_HOME` vs export template lookup** (`packaging/build_all.sh:154-174`): `build_all.sh` exports `XDG_DATA_HOME="$ORIG_XDG_DATA_HOME"` before overriding `XDG_CONFIG_HOME` to `$BUILD_TMP_DIR/xdg-config`, so Godot finds `~/.local/share/godot/export_templates/4.8.stable` while leaving `~/.config/godot/editor_settings-4.8.tres` untouched.
5. **`CameraRig._compute_driver_stand_goal()` filtering `ControlType.HUMAN` only** (`game/scripts/render/camera_rig.gd:316-322`): On LAN devices, each machine shows one local screen, so framing only local `HUMAN` kart(s) (rather than zooming out to remote players on other tablets) is the intended behaviour.
6. **`HudOverlay` touch power-up layout and 16:9 / 20:9 / Lesson 5 visibility** (`game/scripts/ui/hud_overlay.gd`, `tests/screenshots/02_lesson1_straight.png`, `07_lesson5_parking.png`, `08_android_touch_hud.png`): Verified clean single-trigger touch handling (`MOUSE_FILTER_IGNORE` + `set_input_as_handled()`), clean `FWD` label clearance at +90% throttle, hidden power-up controls in Lessons 1-5, and unobstructed Garage Bay and Timber Driver's Stand.
