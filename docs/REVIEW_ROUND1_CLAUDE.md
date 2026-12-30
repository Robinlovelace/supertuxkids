# SuperKidsKarts Round 1 Code Review (Claude Reviewer)

Review date: 2026-12-30  
Scope: Full static code review across Pass A (Sim & Physics), Pass B (Input, Audio, Lessons, LAN), and Pass C (Render, UI, Integration & Packaging).

> **Important Auth Notice (Independent Static Review Fallback)**  
> Claude Code CLI (`/home/robin/.local/bin/claude`, v2.1.358) could not execute automated review passes because its local OAuth session is expired (`loggedIn: false`). Per coordinator instruction (#58), the exact CLI diagnostics are recorded below and all findings in this document come from a direct, line-by-line independent static code review (verified verbatim against every cited file and line number) rather than faked Claude Code CLI output.

---

## 1. Claude Code CLI Execution & Authentication Diagnostics

- **Binary & version**: `/home/robin/.local/bin/claude` -> `2.1.358 (Claude Code)` (native `linux-x64`, commit `f6d7097ae9a8`)
- **Verified non-interactive read-only flags** (from `claude --help`):
  `-p --tools "Read,Glob,Grep" --allowedTools "Read,Glob,Grep" --permission-mode dontAsk --no-session-persistence`
- **Commands executed in `/home/robin/.gemini/antigravity/scratch/superkidskarts`**:
  1. `/home/robin/.local/bin/claude -p --tools "Read,Glob,Grep" --allowedTools "Read,Glob,Grep" --permission-mode dontAsk --no-session-persistence "Read game/project.godot and reply with only OK and the config_version line."`  
     - Exit code: `1`  
     - Output: `Failed to authenticate: OAuth session expired and could not be refreshed`
  2. `/home/robin/.local/bin/claude -p --no-session-persistence "Reply OK"`  
     - Exit code: `1`  
     - Output: `Failed to authenticate: OAuth session expired and could not be refreshed`
  3. `/home/robin/.local/bin/claude auth status`  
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
  4. `/home/robin/.local/bin/claude doctor`  
     - Installation & API connectivity: OK (`api.anthropic.com` HTTP 200 in 122 ms, `platform.claude.com` HTTP 200 in 149 ms).  
     - Auth state: `Not signed in to claude.ai`, `claude.ai subscription auth not active`, `no usable credentials for the settings fetch`.  
     - Environment: `ANTHROPIC_API_KEY` is not set.
- **Remediation for Round 2**: Run `claude auth login` (or export `ANTHROPIC_API_KEY`) on the host before invoking Round 2 Claude Code CLI review passes.

---

## 2. Summary of Verified Findings

| Severity | Count | IDs |
| :--- | :---: | :--- |
| P0 Critical | 3 | `R1-CC-01` .. `R1-CC-03` |
| P1 Bug / UX / Security | 12 | `R1-CC-04` .. `R1-CC-15` |
| P2 Polish / Hardening | 5 | `R1-CC-16` .. `R1-CC-20` |
| **Total Verified** | **20** | Across Passes A, B, and C |

---

## 3. P0 Critical Findings

### R1-CC-01 [P0 Critical] LAN Host drops final `FINISHED` snapshot, freezing clients on track forever
- **Files**: `game/scripts/app_main.gd:188-190`, `game/scripts/app_main.gd:874-897`, `game/scripts/net/lan_multiplayer.gd:660-663`
- **Problem**: In `_step_playing_lan()`, the host runs `lan_multiplayer.host_step_world(world, p0, dt)`, which only calls `broadcast_snapshot(world)` at 25 Hz (`SNAPSHOT_SEND_INTERVAL_SEC = 0.04 s`) while physics ticks at 60 Hz (`0.0167 s`). Immediately afterward (`app_main.gd:892-897`), if `world.race_state == SimConstants.RaceState.FINISHED`, the host switches to `AppState.RESULTS`. In `AppState.RESULTS` (`app_main.gd:188-190`), `_physics_process()` calls `lan_multiplayer.poll(dt)` and never broadcasts another snapshot. On ~58% of ticks (and whenever a single UDP packet drops), the final `FINISHED` snapshot is never received by LAN clients, leaving clients stuck in `PLAYING_LAN` indefinitely without ever reaching the Results screen.
- **Recommended fix**:
  1. Immediately flush `lan_multiplayer.broadcast_snapshot(world)` whenever `world.race_state` transitions to `FINISHED` (and on `COUNTDOWN -> RACING`).
  2. While `state == AppState.RESULTS` and `lan_multiplayer.role == LanMultiplayer.Role.HOST`, keep broadcasting snapshots at ~5 Hz (or send a dedicated repeated `RACE_FINISHED` control message) so clients reliably transition even over lossy Wi-Fi.

### R1-CC-02 [P0 Critical] `RaceWorld._check_race_finished()` (plus Family Catch-Up and AI rubber-banding) ignores `ControlType.REMOTE` karts
- **Files**: `game/scripts/sim/race_world.gd:328`, `game/scripts/sim/race_world.gd:358-361`, `game/scripts/sim/race_world.gd:573-588`, `game/scripts/sim/ai_driver.gd:51-56`, `game/scripts/net/lan_multiplayer.gd:589`
- **Problem**: `LanMultiplayer.host_start_match()` assigns the host `ControlType.HUMAN` and all LAN clients `ControlType.REMOTE`. In `RaceWorld._check_race_finished()`, only `ControlType.HUMAN` karts are checked (`if k.control_type == SimConstants.ControlType.HUMAN`). The moment the host crosses the finish line, `has_human and all_humans_done` becomes true and immediately sets `race_state = FINISHED`, cutting off all remote LAN players before they finish. The same `HUMAN`-only filter prevents Family Catch-Up (`race_world.gd:328, 358-361`) and AI rubber-banding (`ai_driver.gd:51-56`) from considering remote LAN players.
- **Recommended fix**:
  1. Treat both `ControlType.HUMAN` and `ControlType.REMOTE` as human racers in `_check_race_finished()`, Family Catch-Up, and `AIDriver.compute_rubberband_scale()`.
  2. In `LanMultiplayer._remove_peer()` (`lan_multiplayer.gd:1221-1231`), convert a disconnected mid-race peer's kart on the host to `ControlType.AI` (or mark it finished) so an abandoned remote kart cannot prevent the race from completing.

### R1-CC-03 [P0 Critical] Linux udev rule `99-edgetx-t12.rules` runs after `73-seat-late.rules`, breaking `TAG+="uaccess"` for T12 USB-HID
- **Files**: `packaging/99-edgetx-t12.rules:1-30`, `packaging/build_all.sh:289`, `packaging/verify_packages.sh:158, 172`, `packaging/README.md:107-111`
- **Problem**: On `systemd-udevd` (verified directly on this Ubuntu 26.04 host in `/usr/lib/udev/rules.d/73-seat-late.rules`), `uaccess` ACLs are applied at priority `73` (`TAG=="uaccess|xaccess-*", ENV{MAJOR}!="", RUN{builtin}+="uaccess"`). Because `packaging/99-edgetx-t12.rules` is numbered `99-`, `TAG+="uaccess"` is added after `73-seat-late.rules` has already run and is silently ignored. Non-root Linux desktop users who are not in the `plugdev` group (including default users on Fedora, Arch, openSUSE, and many Ubuntu setups) cannot open T12 `/dev/hidraw*` or `/dev/input/*` nodes. Additionally, EdgeTX HID joysticks benefit from `ENV{ID_INPUT_JOYSTICK}="1"` so evdev/Godot reliably classifies them as joysticks rather than generic HID or pointer devices.
- **Recommended fix**:
  1. Rename `packaging/99-edgetx-t12.rules` to `packaging/70-edgetx-t12.rules` (runs before `73-seat-late.rules`).
  2. Scope input rules to `SUBSYSTEM=="input", KERNEL=="event*|js*"` and add `ENV{ID_INPUT_JOYSTICK}="1"`. Avoid hard failures on distros without a `plugdev` group (rely primarily on `TAG+="uaccess"`).
  3. Update references in `packaging/build_all.sh`, `packaging/verify_packages.sh`, and `packaging/README.md`.

---

## 4. P1 Bug, UX, and Security Findings

### R1-CC-04 [P1 Bug/UX] Boost chevron pads stay active during RC School Lessons 1-5, firing right before Lesson 1 Stop Pad 1 and Lesson 5 Garage Bay
- **Files**: `game/scripts/sim/powerup_system.gd:290-307`, `game/scripts/sim/track_data.gd:454-457`, `game/scripts/lessons/lesson_manager.gd:484, 542, 608, 758`, `game/scripts/render/track_renderer.gd:153-163`
- **Problem**: Lessons 1-5 set `world.powerups.enabled = false`, which disables Step 3 (gift-star pickups at `powerup_system.gd:265`), but Step 4 (boost chevron pads at `powerup_system.gd:290-307`) never checks `enabled` or a dedicated `boost_pads_enabled` flag. On Backyard Oval, boost pad `p = 0.94` sits at `(-5.55, -9.0)` with radius `1.8`, directly between Lesson 1 spawn `(-8.0, -9.0)` and Stop Pad 1 `(-1.0, -9.0)` (visually confirmed in `tests/screenshots/02_lesson1_straight.png`, where golden boost flames are firing mid-Lesson 1!). The same pad sits directly north of the Lesson 5 Garage Bay entrance `(-5.5, -13.8)`, giving a `+25%` surge right as a child slows down to park. Boost pad `p = 0.48` sits directly under Lesson 5 Cone #2 (`slalom_progs[1] = 0.48`) and between Lesson 2 stars.
- **Recommended fix**: Add `var boost_pads_enabled: bool = true` to `PowerupSystem` (set to `false` in `RaceWorld.setup_race()` when `mode == SimConstants.RaceState.TUTORIAL`, and set to `false` in Lessons 1-5). Gate `powerup_system.gd:291` on `if boost_pads_enabled and track != null:`, and hide/dim boost pad meshes in `TrackRenderer.sync_world()` when `not world.powerups.boost_pads_enabled`.

### R1-CC-05 [P1 Bug] Kart-vs-kart separation runs after checkpoint crossing and wall resolution, causing missed checkpoints and wall clipping
- **Files**: `game/scripts/sim/race_world.gd:368-419`
- **Problem**: Inside `RaceWorld.step()`, Step 3 moves each kart via `KartPhysics.step_kart()` (which runs `resolve_soft_borders()`) and immediately evaluates `_update_checkpoints(k, prev_pos, k.pos)` at line 397. Step 4 (`lines 406-419`) then runs `KartPhysics.resolve_kart_vs_kart()`, displacing both karts by `n * overlap`. Two bugs follow:
  1. If Step 4 nudges a kart across a checkpoint gate after Step 3 ended just short of it, `_update_checkpoints()` does not see that displacement on tick `T`, and on tick `T+1` `prev_pos` is already past the gate, permanently skipping the checkpoint and breaking lap counting.
  2. If a kart next to a foam wall is bumped outward (especially by Bubble Shield's `4.2` impulse), Step 4 pushes it past `corridor_sdf > 0` without re-running `resolve_soft_borders()`, causing single-frame wall penetration and spurious wall-hit re-triggers.
- **Recommended fix**: Record `prev_positions` for all karts before Step 3, run `resolve_kart_vs_kart()` in Step 4, re-run `resolve_soft_borders()` on any kart moved by a kart-vs-kart bump, and then update `track_s`, `_update_checkpoints(k, prev_positions[k.kart_id], k.pos)`, and `_update_wrong_way()` from final post-collision positions.

### R1-CC-06 [P1 Bug/UX] Soft-border anti-pinning kicks coasting or slowly parking karts sideways inside Lesson 5 Garage Bay
- **Files**: `game/scripts/sim/kart_physics.gd:323-343`
- **Problem**: In `KartPhysics.resolve_soft_borders()`, when `nose_into_wall > 0.85` and `v_n < 0.0` with `absf(kart.speed) < 1.6`, lines 341-343 unconditionally force `kart.speed = 1.6` and inject `bounce_vel += chosen_tangent * 1.15 + normal * 0.45`, while lines 324-329 twist `kart.yaw` toward the wall tangent. This triggers even when the driver has released throttle (`kart.last_throttle <= 0.02`) and gently touches the back wall of the Lesson 5 Garage Bay while parking at `0.5 u/s`, violently kicking the kart sideways into the garage side wall.
- **Recommended fix**: Gate the anti-pinning yaw nudge and minimum-speed kick (`lines 324-329, 341-343`) on active forward throttle (`kart.last_throttle > 0.12`) and disable the aggressive speed kick when `proj.in_garage_bay` is true.

### R1-CC-07 [P1 Bug/Security] `RaceWorld.apply_snapshot()` mutates state before bounds validation, allows `kart_count == 0` / 255 confetti patches, and omits lap/finish timers and `magnet_target_id`
- **Files**: `game/scripts/sim/race_world.gd:625-787`, `game/scripts/ui/hud_overlay.gd:746`, `game/scripts/ui/menu_ui.gd:2513-2515`, `game/scripts/render/kart_renderer.gd:821`
- **Problem**:
  1. **Partial corruption on malformed packets**: `apply_snapshot()` switches `track`, overwrites `sim_tick`/`race_state`/`governor_index`, resizes `karts`, mutates all karts, and updates `item_pads` before checking `sp.get_available_bytes() < conf_count * 5` at line 774. A truncated packet fails and returns `false` after already corrupting `RaceWorld`.
  2. **Missing bounds**: Line 699 allows `kart_count == 0` (emptying `world.karts` via `karts.resize(0)`), and line 773 allows `conf_count` up to `255` even though `pack_snapshot()` caps at `16`.
  3. **Missing gameplay fields**: `lap_timer`, `best_lap_time`, `finish_time`, and `magnet_target_id` are not packed. On LAN clients, HUD lap timers stay `TIME 00:00.0   BEST --:--.-`, every racer on the Race Podium shows `TOTAL RACING | BEST --:--.-`, and Friendly Magnet energy arcs never render (`magnet_target_id == -1`).
- **Recommended fix**: Validate `kart_count >= 1 and kart_count <= SimConstants.MAX_KARTS`, peek `conf_count <= 16`, and verify full packet byte length (`15 + kart_count * 25 + 4 + conf_count * 5`) before mutating any `RaceWorld` fields. Include `lap_timer_ds`, `best_lap_cs`, `finish_time_cs`, and `magnet_target_id` (s8) in snapshot v2 (or append cleanly with version bump).

### R1-CC-08 [P1 Bug/UX] Keyboard fallback omits `Space`, `C`, and `R` when a T12 transmitter or gamepad owns Slot 0
- **Files**: `game/scripts/input/t12_input.gd:1383-1420`, `game/scripts/app_main.gd:790-810`, `game/scripts/ui/hud_overlay.gd:1512`
- **Problem**: When a T12 USB transmitter or gamepad is assigned to Slot 0, `poll_slot(0)` runs `_merge_keyboard_p1_fallback()` for solo keyboard convenience. That helper merges `WASD`/Arrows, `G`, and `1-4`, but omits `KEY_SPACE` (power-up), `KEY_C` (camera cycle), and `KEY_R` (kart reset). Because `AppMain` reads those shortcuts strictly from `T12Input.poll_all()`, plugging in a T12 transmitter breaks keyboard `C`, `R`, and `Space` even though the HUD bar advertises `[C] Fixed Overhead` and `SPACE Item | C Cam | R Reset`.
- **Recommended fix**: Add rising-edge checks for `KEY_SPACE`, `KEY_C`, and `KEY_R` (using dedicated fallback edge booleans on `PlayerSlot` so they do not conflict with HID button edge states) inside `_merge_keyboard_p1_fallback()`.

### R1-CC-09 [P1 Bug/UX] Calibration Wizard has axis-collision bugs, stale Step 3/3b baseline, broken "Skip (Use Defaults)", and corrupts Slot 0 when saved without a controller
- **Files**: `game/scripts/input/calibration_wizard.gd:103-108, 254-345, 410-455`, `game/scripts/ui/menu_ui.gd:711-721, 1557-1565`, `game/scripts/app_main.gd:1062-1096`, `game/scripts/input/t12_input.gd:837-845`
- **Problem**: Four related defects affect the calibration flow:
  1. **Colliding secondary bindings**: `apply_to_profile()` (`calibration_wizard.gd:449-451`) only clears `aux_governor_axis` on collision. It does not clear colliding `aux_powerup_axis`, `reverse_axis_index`, `aux_reset_axis`, or `aux_camera_axis`. Worse, any USB-HID RC transmitter whose name does not match `RC_TX_KEYWORDS` (such as generic `"STM32 Joystick"` or `"HID-compliant game controller"`) falls back to `STANDARD_GAMEPAD` (`calibration_wizard.gd:107`), leaving `alt_steer_axis_index = 0` and `use_gamepad_triggers = true` (axes 4/5) active so calibrated throttle on axis 0 also steers and resting Aux switches on Ch5/Ch6 inject phantom throttle.
  2. **Stale Step 3/3b baseline**: `_update_assign_throttle()` and `_update_assign_steer()` compare `active_axes[i]` against Step 1 `rest_values[i]`. Flipping an aux switch or leaving a ratcheted throttle displaced during Step 2 (`STIR_CIRCLES`) immediately hijacks Step 3/3b detection in 0.35 s.
  3. **Broken Skip & double-step Next**: Clicking "Skip (Use Defaults)" (`menu_ui.gd:1562-1563`, `app_main.gd:1071-1072`) calls `apply_to_profile()` without transitioning `step` to `Step.TEST_DRIVE`, leaving the UI stuck on the current step. Clicking "Next Step" from `STIR_CIRCLES` advances in `MenuUI` (`confirm_step(true)`) and then emits `calibration_action("next")`, which enters `AppMain`'s `elif` branch for `ASSIGN_THROTTLE` and prematurely builds `built_profile`, enabling "Save Profile" before sticks are assigned.
  4. **Bogus profile saved with no USB controller**: When `_selected_cal_device_id == -1`, clicking Skip -> Save executes `t12_input.set_slot_profile(0, profile)` (`app_main.gd:1094`), switching Slot 0 from `KEYBOARD_P1` to disconnected `T12_TWIN_STICK` and persisting a `"No USB Controller Connected"` profile.
- **Recommended fix**:
  1. Clear all colliding aux/alt/trigger axis bindings in `apply_to_profile()`, and set `use_gamepad_triggers = false` and `alt_steer_axis_index = -1` whenever custom axes are calibrated.
  2. Snapshot a fresh per-step reference array on `_enter_step(Step.ASSIGN_THROTTLE)` and `_enter_step(Step.ASSIGN_STEER)` (still using Step 1 `rest_values` for ratcheted classification and final `center_val`).
  3. Add a dedicated `CalibrationWizard.skip_to_test_drive()` method that builds defaults and enters `Step.TEST_DRIVE`, remove duplicate state mutation from `MenuUI` (let `AppMain` own wizard transitions), and disable Skip/Save when `_selected_cal_device_id < 0`.

### R1-CC-10 [P1 Bug/UX] Lesson 5 Cone Slalom soft-locks if a child passes on the wrong side of any cone
- **Files**: `game/scripts/lessons/lesson_manager.gd:758-820`, `game/scripts/lessons/lesson_manager.gd:1234-1244`
- **Problem**: `_update_lesson_5()` only tests `_slalom_gates[_slalom_gate_idx]` strictly in order. If a child passes on the wrong side of Cone 1 (`lat = -1.65` instead of `+1.65`) and continues weaving through Cones 2-5 into the blue garage bay, `_slalom_gate_idx` remains `0`, later gates never count, `_garage_phase` never unlocks, and parking inside the garage does nothing. Meanwhile, the ghost stick (`lesson_manager.gd:1239`) aims back at Gate 1 behind the kart, nudging the child into wrong-way driving with no explanation.
- **Recommended fix**: Check remaining slalom gates forward from `_slalom_gate_idx`: if the child clears a later gate (`k > _slalom_gate_idx`), advance cleanly past skipped gates (counting missed gates against 3-star mastery rather than soft-locking), or detect passing past `p > 0.78` with incomplete gates and display a gentle "Missed a cone gate - circle around or tap R to try again!" prompt.

### R1-CC-11 [P1 Bug] LAN Host accepts mid-race joins (colliding with AI/missing karts) and client snapshot filter permanently freezes on dropped `START_MATCH` rematch
- **Files**: `game/scripts/net/lan_multiplayer.gd:579-627`, `game/scripts/net/lan_multiplayer.gd:1142-1185`, `game/scripts/net/lan_multiplayer.gd:1318-1321`
- **Problem**:
  1. In `_handle_host_ctrl_packet()`, `"JOIN_REQ"` never rejects new clients when `net_state == NetState.IN_RACE`. A late joiner receives a `kart_id` from `_find_free_kart_slot()` that either collides with an active AI kart (whose inputs are ignored because `control_type == AI`) or does not exist in `RaceWorld.karts`.
  2. In `_handle_client_snapshot_packet()` (`line 1320`), any snapshot with `sample.sim_tick <= newest.sim_tick` is discarded. When the host restarts a race (`host_start_match` resets `world.sim_tick = 0`), `START_MATCH` is sent once over unreliable UDP. If that packet drops, the client retains its previous race's `newest.sim_tick` (e.g. `4500`) and drops every snapshot of the new race for ~75 seconds.
  3. `host_start_match()` does not reset per-peer `last_input_tick`, `latest_input`, `pending_powerup`, or `pending_reset`, allowing stale throttle/buttons from Race 1 to bleed into Race 2.
- **Recommended fix**:
  1. Reject new `JOIN_REQ` packets while `net_state == NetState.IN_RACE` with `JOIN_REJECT` (`"Race already in progress"`).
  2. Reset each `PeerRecord`'s input fields in `host_start_match()`.
  3. Detect race restarts on the client (add a `match_epoch: u8` header or reset `_snapshot_buffer` and `_render_clock_ready` when `sample.sim_tick + 60 < newest.sim_tick` or `sample.race_state == COUNTDOWN` after `FINISHED`) and re-send `START_MATCH` a few times (or until client input arrives).

### R1-CC-12 [P1 Security/Stability] LAN UDP client lacks sender verification, receive loops and control JSON lack bounds, and manual IP join can stall on DNS
- **Files**: `game/scripts/net/lan_multiplayer.gd:511-555`, `game/scripts/net/lan_multiplayer.gd:1061-1108`, `game/scripts/net/lan_multiplayer.gd:1233-1247`, `game/scripts/net/lan_multiplayer.gd:1418-1430`
- **Problem**:
  1. `_poll_client_game_rx()` binds `0.0.0.0:0` and never verifies `_game_udp.get_packet_ip() == connected_host_ip` or `_game_udp.get_packet_port() == game_port`. It also refreshes `_last_host_heard_s = _clock_s` before validating the packet. Any host on the Wi-Fi LAN can spoof `DISCONNECT`, `START_MATCH`, or snapshots, and malformed UDP packets prevent timeout recovery.
  2. `_decode_ctrl_packet()` has no maximum byte size check (unlike `decode_beacon`'s `1024`-byte cap), allowing large JSON payloads to stall the main thread.
  3. `_poll_discovery_rx()`, `_poll_host_game_rx()`, and `_poll_client_game_rx()` loop unboundedly (`while get_available_packet_count() > 0`), and `_discovered_rooms` has no maximum entry cap.
  4. `join_room()` passes user-typed `host_ip` straight into `set_dest_address()` without `host_ip.is_valid_ip_address()`, risking a synchronous blocking DNS lookup on typoed input.
- **Recommended fix**: Verify sender IP/port in `_poll_client_game_rx()` (allowing `127.0.0.1` / loopback alias match) and update `_last_host_heard_s` only after valid packet decode; reject control packets `> 2048` bytes; cap packets processed per `poll()` (e.g. 64) and `_discovered_rooms` (e.g. 16); validate `connected_host_ip.is_valid_ip_address()` in `join_room()`.

### R1-CC-13 [P1 Bug/UX] Android Touch Power-Up button double-triggers on tap and `_input()` captures touch when touch mode is off
- **Files**: `game/scripts/ui/hud_overlay.gd:590-623`, `game/scripts/ui/hud_overlay.gd:1265-1268`, `game/scripts/app_main.gd:770-788, 1171-1172`, `game/project.godot:89`
- **Problem**: `HudOverlay._input()` intercepts `InputEventScreenTouch` inside `_touch_powerup_btn`, sets `_touch_powerup_latched = true`, and emits `touch_powerup_pressed` on touch-down without calling `get_viewport().set_input_as_handled()`. Because Godot's `emulate_mouse_from_touch` remains enabled on Android (only `emulate_touch_from_mouse=false` is set in `project.godot:89`), lifting the finger fires `_touch_powerup_btn.pressed` a second time. Furthermore, `AppMain` wires `touch_powerup_pressed` -> `t12_input.trigger_touch_powerup()` while `_pipe_touch_into_input()` also feeds `get_touch_state()["powerup_pressed"]` -> `t12_input.set_touch_powerup()`, queuing duplicate power-up triggers. Also `_input()` processes gimbal touches even when `_touch_visible == false` (lighting up the visualiser bezel when Parent Corner disabled touch controls).
- **Recommended fix**: Return early in `HudOverlay._input()` when `not _touch_visible`, call `get_viewport().set_input_as_handled()` when `_handle_multitouch_event()` returns `true`, set `_touch_powerup_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE` (or handle it exclusively via `InputEventScreenTouch` with mouse fallback only on desktop), and use a single path into `T12Input` (either `set_touch_powerup()` or `trigger_touch_powerup()`, not both).

### R1-CC-14 [P1 Bug/UX] Tutorial Prompt Banner obscures Driver's Stand & Lesson 5 Garage Bay; dead LAN Results buttons & stuck throttle on client pause
- **Files**: `game/scripts/ui/hud_overlay.gd:1288-1300`, `game/scripts/app_main.gd:185-187, 564-580, 969-1012`, `game/scripts/ui/menu_ui.gd:1983-1997`
- **Problem**:
  1. **HUD occlusion**: `HudOverlay._build_bottom_center_stack()` anchors the Tutorial Prompt Banner at bottom-centre (`offset_top = -170` to `-10`). In Fixed Overhead view on Backyard Oval (confirmed in `tests/screenshots/02_lesson1_straight.png`), this banner sits directly over the Timber RC Driver's Stand and the south-west Driveway Garage Bay (`(-5.5, -13.8)`), obscuring the parking box in Lesson 5.
  2. **Dead "Race Again" button for LAN Clients**: Clicking "Race Again" on the Results screen emits `restart_requested` -> `AppMain.restart_current_session()` (`app_main.gd:576-580`), which calls `resume_game()` for LAN clients. Because `state == AppState.RESULTS != AppState.PAUSED`, `resume_game()` returns immediately as a no-op.
  3. **Leaked LAN sockets from Results -> "Race Setup"**: Clicking "Race Setup" on Results (`menu_ui.gd:1993-1996`) calls `show_screen("race_setup")` directly without emitting `lan_leave`. `_sync_state_from_menu()` switches to `RACE_SETUP` without closing `lan_multiplayer` sockets.
  4. **Stuck client throttle on Pause**: When a LAN client pauses (`app_main.gd:185-187`), it stops calling `send_control_frame()` without sending a neutral `(0, 0)` frame, while still sending `PING` heartbeats via `poll(dt)`. The host keeps applying the client's last non-zero throttle indefinitely.
- **Recommended fix**:
  1. Move the Tutorial Prompt Banner to a sleek top-centre sub-banner (below the Orientation Pill) or compact single-row strip above the bottom edge, and/or slightly shift `backyard_oval` overhead camera `target.z` north so the Garage Bay and Driver's Stand sit cleanly above the bottom HUD margin.
  2. Hide or disable "Race Again" for LAN clients on Results (displaying "Waiting for Host..."), have "Race Setup" emit a signal or have `_sync_state_from_menu()` call `lan_multiplayer.leave(true)` whenever leaving `PLAYING_LAN`/`RESULTS` into a local screen, and send one neutral input frame `(0.0, 0.0)` when a LAN client enters `pause_game()`.

### R1-CC-15 [P1 Packaging/CI] CI Android keystore secret mismatch and `build_all.sh` mutating global Godot `editor_settings-4.8.tres`
- **Files**: `.github/workflows/ci-and-package.yml:139-161`, `packaging/build_all.sh:17-19, 214, 239-268`
- **Problem**:
  1. In `.github/workflows/ci-and-package.yml:159-161`, `GODOT_ANDROID_KEYSTORE_DEBUG_PATH` is always set to `$KS_PATH` with hardcoded `DEBUG_USER=androiddebugkey` and `DEBUG_PASSWORD=android`. When `ANDROID_KEYSTORE_BASE64` provides a production release keystore with a different alias/password, `GODOT_ANDROID_KEYSTORE_DEBUG_*` points to the production keystore with the wrong alias/password, failing debug exports and poisoning `editor_settings-4.8.tres`.
  2. `packaging/build_all.sh:239-268` unconditionally edits `${XDG_CONFIG_HOME:-$HOME/.config}/godot/editor_settings-4.8.tres` on the developer's machine, pointing `export/android/debug_keystore` to `$DIST_DIR/.ci-debug.keystore`. Cleaning `dist/` breaks future Godot editor exports. Also lines 17-19 hardcode `/home/robin/...` paths in a tracked script.
- **Recommended fix**:
  1. In CI, generate a separate `$RUNNER_TEMP/debug.keystore` for `GODOT_ANDROID_KEYSTORE_DEBUG_*` whenever `ANDROID_KEYSTORE_BASE64` is set.
  2. In `build_all.sh`, isolate Godot config via a temporary `XDG_CONFIG_HOME` (or restore `editor_settings-4.8.tres` on `EXIT` trap), place ephemeral debug keystores in `mktemp -d` instead of `dist/`, and remove hardcoded `/home/robin/` defaults (fall back to `$HOME` or `PATH` only).

---

## 5. P2 Polish and Hardening Findings

### R1-CC-16 [P2 Sim] Reverse-from-grid progress wrap grants 1st place, and `RaceWorld.setup_race()` does not reset `allowed_powerups`
- **Files**: `game/scripts/sim/race_world.gd:111-112, 556-564`, `game/scripts/sim/powerup_system.gd:63-76`, `game/scripts/lessons/lesson_manager.gd:836-839`
- **Problem**:
  1. `_compute_total_progress()` only subtracts `1.0` when `checkpoints_cleared == 0 and p > 0.75`. Reversing from the start grid past `p = 0.75` to `p = 0.74` jumps `total_race_progress` from `-0.25` to `+0.74`, falsely placing the reversing kart in 1st place (and distorting item rolls, Magnet targeting, and AI rubber-banding).
  2. `RaceWorld.setup_race()` and `PowerupSystem.setup_from_track()` never clear `powerups.allowed_powerups`. Although `AppMain.start_race_session()` and `_setup_attract_mode()` clear it manually, Lesson 6's `[TURBO_STAR, BUBBLE_SHIELD]` restriction leaks into any subsequent race created directly via `RaceWorld.setup_race()` or `LanMultiplayer.host_start_match()`.
- **Recommended fix**: Clamp `p` in `_compute_total_progress()` to the valid checkpoint progress window for `checkpoints_cleared` (so `checkpoints_cleared == 0` cannot exceed CP 0's progress), and call `allowed_powerups.clear()` inside `PowerupSystem.setup_from_track()` before Lesson 6 applies its override.

### R1-CC-17 [P2 Input/UX] T12 Aux Ch5 overrides governor on reconnect/calibration, mid-race hotplug is ignored, and 3-4P Race Setup allows unassigned slots
- **Files**: `game/scripts/input/t12_input.gd:702-730, 1322-1327`, `game/scripts/app_main.gd:1190-1193`, `game/scripts/ui/menu_ui.gd:1410-1435`
- **Problem**:
  1. After `slot.reset_edges()` (on hotplug reconnect or `assign_slot()` after Pause -> Calibration), `slot.last_aux_gov` is `-1`. On the next frame, `_poll_hid_slot()` emits `frame.governor_direct = mapped` (defaulting to `1` = 45% Cruiser when Ch5 is unmapped at `0.0`), silently bumping Lesson 1 from 25% Turtle to 45% Cruiser.
  2. `AppMain._on_joypad_connected()` skips `auto_assign_slots()` whenever `is_playing_state()` is true, so plugging in a new T12 mid-lesson or mid-race has no effect until returning to a menu.
  3. Race Setup lets users start a `3P` or `4P` local party race when 0 controllers are connected, leaving Slots 2-3 as `Preset.NONE` (immobile karts) without any UI notice.
- **Recommended fix**: Prime `slot.last_aux_gov` silently on the first poll after connect/calibration (only emitting `governor_direct` when the switch actually changes from its initial resting position); allow hotplugging a newly connected T12 into Slot 0 during single-player play if Slot 0 is on keyboard fallback; display a brief controller-count helper line in Race Setup when `human_count > connected_hid + 2`.

### R1-CC-18 [P2 Audio/LAN] LAN clients hear zero gameplay SFX, and multi-note SFX arpeggios click at note boundaries
- **Files**: `game/scripts/app_main.gd:886`, `game/scripts/net/lan_multiplayer.gd:1008-1054`, `game/scripts/audio/sound_synth.gd:405-440, 478-490`
- **Problem**:
  1. On LAN clients, `world.step()` never runs and `apply_interpolated_to_world()` does not populate `world.events`, so `_consume_all_audio_events(false)` always drains an empty array. Clients only hear the electric motor hum and miss countdown beeps, star pickups, checkpoint dings, lap fanfares, and power-up SFX.
  2. In `SoundSynth._sample_voice()`, `star_collect` switches notes every `0.09 s` while each note envelope lasts `0.18 s`, dropping envelope amplitude discontinuously from `0.25` to `0.0` at each note step (same in `checkpoint_ding` at `0.11 s` with `0.19 s` decay), producing subtle clicks.
- **Recommended fix**: Derive client-side SFX cues in `AppMain` (or `LanMultiplayer`) by diffing countdown digit, lap, checkpoints cleared, held power-up, and active effect timers between snapshots. In `SoundSynth`, match per-note envelope duration to `step_s` (or add a short 5 ms tail fade) so amplitude reaches `0.0` smoothly before the next note starts.

### R1-CC-19 [P2 Render/UI] `KartRenderer.set_fast_mode(false)` cannot re-enable shadows, per-frame `StyleBoxFlat` allocation in Calibration preview, and lap/CP clutter during non-lap lessons
- **Files**: `game/scripts/render/kart_renderer.gd:1138-1144`, `game/scripts/ui/menu_ui.gd:325-332`, `game/scripts/ui/hud_overlay.gd:736-745`
- **Problem**:
  1. `KartRenderer._apply_shadow_mode()` only handles `if not enabled:`, so toggling `set_fast_mode(false)` leaves shadows permanently off.
  2. `MenuUI.DualGimbalPreviewWidget._draw_one()` allocates 2 new `StyleBoxFlat` objects on every `_draw()` call (~120 allocations/s while calibrating).
  3. During Lessons 1, 2, 3, and 5, the HUD top-left card displays `LAP 1/3` and `CP 0/4` even though those lessons track stop pads, stars, foam gates, or slalom/garage progress rather than oval laps.
- **Recommended fix**: Restore intended shadow modes (or store caster flags) in `KartRenderer._apply_shadow_mode()`, cache `_box` in `DualGimbalPreviewWidget._init()`, and display lesson objective progress (e.g., `PAD 1/3`, `PASS A - GATE 1/3`) in the top-left HUD card during non-lap lessons.

### R1-CC-20 [P2 CI] CI workflow omits `--smoke-test` when verifying exported packages
- **Files**: `.github/workflows/ci-and-package.yml:174, 228, 250`
- **Problem**: `package-all` runs `./packaging/verify_packages.sh --platform all` without `--smoke-test`, and `verify-windows` / `verify-macos` launch exported binaries only with `--headless --quit`. That exits before `AppMain` executes any gameplay tick inside the exported PCK, missing runtime packaging regressions (such as missing resources or broken script bytecode).
- **Recommended fix**: Pass `--smoke-test` to `verify_packages.sh` on Linux and run `--headless -- --smoke-test` on `verify-windows` and `verify-macos` (with a timeout guard).

---

## 6. False Positives Checked and Filtered Out

During cross-checking against the source files, the following potential suspects were investigated and confirmed **not** to be bugs:

1. **Ghost stick steering signs during orientation flip and reverse parking** (`game/scripts/lessons/lesson_manager.gd:1349-1395`): Verified mathematically against `KartPhysics` (`omega = -(v / L) * tan(delta)`). Heading TOWARD (`yaw = -PI/2`) toward a screen-right (`+X`) gate produces `yaw_err > 0` -> `steer < 0` (Blue = car-left), matching both physics and on-screen prompts. Reversing (`v < 0`) flips yaw response and `rev_steer = clampf(back_err * 1.4, -1.0, 1.0)` correctly points the tail toward the target.
2. **Figure-8 coarse-to-fine spline projection** (`game/scripts/sim/track_data.gd:250-290`): On `backyard_figure8` (`total_length ~ 107.4 u`, `SPLINE_SAMPLES = 256`, `STRIDE = 8`), maximum coarse sample error is `1.68 u`, safely below the `+4.5 u` secondary-branch threshold, and opposite branches at the crossover are ~128 samples apart (`>> 24`).
3. **`debug/export_console_wrapper=1` on release Linux/Windows presets** (`game/export_presets.cfg:24, 56`): In Godot 4, value `1` corresponds to "Debug Only" (`0 = No`, `1 = Debug Only`, `2 = Debug and Release`), so release exports do not include a console wrapper.
4. **Client `wheel_spin` integration in `LanMultiplayer.apply_interpolated_to_world()`** (`game/scripts/net/lan_multiplayer.gd:1051`): Although hardcoded to `SimConstants.FIXED_DT`, `AppMain` calls `lan_multiplayer.poll(dt, world)` exclusively inside `_physics_process()` at fixed 60 Hz (`game/scripts/app_main.gd:184, 881`), so wheel spin speed is refresh-rate independent.
5. **`P` pause shortcut while typing in LAN Lobby `LineEdit`** (`game/scripts/app_main.gd:142-154`): Handled in `_unhandled_input()` and gated on `is_playing_state()`, so typing `"P"` in player name or IP inputs does not trigger pause.
