# SuperKidsKarts - Round 2 QA and Regression Verification

Independent Round 2 verification by `qa-reviewer-r2` against commit `43d9865` (combined Round 1 fixes from all four fixers). Verification covered the unified headless test suite, graphical `--verbose` smoke and exit-leak checks, a fresh 8-screenshot RTX 5060 Ti visual capture under `/tmp/qa_r2/shots/`, four supplementary graphical layout checks under `/tmp/qa_r2/extra_shots/`, packaging and CI static validation, and 98 targeted adversarial GDScript probes under `/tmp/qa_r2/probes/`. Zero game or packaging files were modified.

## Executive Summary

- Round 1 P0 closure: 7 of 7 P0 findings (`R1-QA-01..04`, `R1-CC-01..03`) are FIXED.
- Round 1 P1 closure: 19 of 21 P1 findings are FIXED, and 2 (`R1-QA-10`, `R1-CC-07`) are PARTIAL due to two new Round 2 LAN client integration regressions.
- New Round 2 findings: 0 P0 Critical, 3 P1 Bug/UX (`R2-QA-01` to `R2-QA-03`), 1 P2 Polish (`R2-QA-04`).
- Automated tests: 243/243 passed across 4 suites with 0 warnings, 0 errors, and 0 ObjectDB leaks in both headless and graphical runs.

The core fixes landed cleanly. Boost pads are gone from Lessons 1-5, Lesson 5's blue garage bay and timber driver's stand are 100% unobstructed across 16:9, 20:9, and 4:3 screens, `SoundSynth.shutdown()` eliminates all 4 graphical `AudioStreamGenerator` ObjectDB leaks, snapshot v2 atomic validation rejects every truncated/malformed packet with zero `RaceWorld` mutation, and T12 calibration/hotplug/keyboard fallback behave cleanly. However, adversarial testing caught three real P1 regressions in cross-module interactions (LAN client podium finish times overwritten by 80 ms interpolation, LAN client SFX double/triple-firing with four invalid SFX names, and `PAUSED` hotplug wiping 2P-4P player slots) plus one P2 visual polish issue in `07_lesson5_parking.png`.

## Verification Matrix

| Check | Result | Evidence |
| :--- | :--- | :--- |
| Unified headless suite (`res://tests/run_tests.gd`, normal + `--verbose`) | PASS (243/243) | `test_sim`: 84, `test_input`: 68, `test_lessons_net`: 51, `test_integration`: 40 (3377 ms), exit 0, 0 warnings, 0 leaks |
| Graphical smoke test (`xvfb-run -a $GODOT_BIN --verbose --path game -- --ci-fast --smoke-test`) | PASS (exit 0) | `SMOKE_TEST_OK frames=120 moved=14.90 cam_mode=Elevated Driver's Stand gov=70%`, **0 ObjectDB leaks** on exit |
| Graphical double `SoundSynth.shutdown()` under PulseAudio (`xvfb-run --verbose`) | PASS (exit 0) | Idempotent double shutdown, post-shutdown calls safe, **0 ObjectDB leaks** on exit |
| Combined 8-screenshot visual capture (`--capture-dir=/tmp/qa_r2/shots`, RTX 5060 Ti, `--verbose`) | PASS (8/8) | `VISUAL_CAPTURE_OK (8/8)`, **0 ObjectDB leaks** on exit, all 8 PNGs visually inspected via `read_file` |
| README `xvfb-run -a -s "-screen 0 1280x720x24"` Shot 8 resolution check | PASS | `08_android_touch_hud.png` exports cleanly at `1600 x 720` even under a `1280x720` Xvfb screen |
| Supplementary 4:3 tablet (`1024x768`) + 3P Race Setup + LAN Client Results captures (`/tmp/qa_r2/extra_shots/`) | PASS (4/4) | Confirmed zero HUD card overlap at `1024x768` in Lessons 3 and 5, clean 3P controller note, clean `"Waiting for Host..."` disabled button |
| Packaging and CI validation (`bash -n`, `udevadm verify`, `desktop-file-validate`, PyYAML) | PASS | `70-edgetx-t12.rules` passes `udevadm verify` (1 success, 0 fail), `99-edgetx-t12.rules` removed, zero stale `99-` references |
| Round 2 adversarial probes (`/tmp/qa_r2/probes/probe_r2*.gd`) | 3 P1 + 1 P2 caught | Verified all 89 v2 truncation cuts, `match_epoch` `255 -> 1` and `255 -> 0` rollovers, LAN finish/SFX/rematch/AI takeover, L5 reverse park, T12 hotplug, calibration, touch, and fast-mode shadows |

## Visual Capture Inspection (`/tmp/qa_r2/shots/` and `/tmp/qa_r2/extra_shots/`)

All 8 combined captures at `/tmp/qa_r2/shots/01..08_*.png` were visually audited via `read_file` alongside the committed `tests/screenshots/02_lesson1_straight.png` and `07_lesson5_parking.png`:

- `02_lesson1_straight.png` (1280x720): Boost chevron pads are completely hidden. Green Stop Pad 1 sits at `(-2.8, -9.0)`, well clear to the left of the checkered Start/Finish gantry. Top-centre Tutorial Banner sits cleanly under the `SIDEWAYS` pill, top-left HUD shows `PADS 0/3` instead of `LAP 1/3 / CP 0/4`, and the blue garage bay and timber driver's stand are 100% visible.
- `03_lesson3_flip.png` (1280x720) and `02_tablet_4x3_lesson3_flip.png` (1024x768): `TOWARD - FLIP! (FOLLOW CAR COLOURS)` pill, top-centre Tutorial Banner, `PASS A` / `GATE 0/3` HUD, kart headlights, Blue/Orange ground turn arcs, and right-gimbal yellow ghost target all render cleanly with zero card overlap.
- `07_lesson5_parking.png` (1280x720) and `01_tablet_4x3_lesson5_touch.png` (1024x768): Blue Driveway Garage Bay (`P` emblem and pulsing outline) and south timber driver's stand are 100% unobstructed, with zero boost pad before the garage doorway and Touch Power-Up button hidden in Lesson 5. However, Slalom Gate #5 on the west curve renders white instead of cleared teal due to `R2-QA-04`.
- `08_android_touch_hud.png` (1600x720, Android 20:9): Single right-hand `TURBO STAR` touch button (redundant bottom-centre 1P power-up card hidden), camera button reads `Fixed Overhead` without `[C]`, and at `+90%` throttle the `FWD` label remains completely clear of the stick dot (also confirmed clear at `+96%` in `04_track2_sunny_park.png`).
- `01_title.png`, `04_track2_sunny_park.png`, `05_track3_toyroom.png`, `06_race_4p_powerups.png`, `03_desktop_race_setup_3p.png`, and `04_desktop_results_lan_client.png`: Clean layout, legible text, and no overlap or clipping.

---

## Round 1 Verification Scorecard (All P0 and P1 Findings)

| ID | Severity | Summary | Round 2 Status | Verification Evidence |
| :--- | :--- | :--- | :---: | :--- |
| `R1-QA-01` | P0 | Lesson 5 garage bay and driver's stand hidden behind bottom banner | **FIXED** | Top-centre frosted banner leaves garage bay and stand 100% unobstructed on 16:9, 20:9, and 4:3 |
| `R1-QA-02` | P0 | Boost chevron pads active and rendered in Lessons 1-5 | **FIXED** | `boost_pads_enabled == false` in L1-L5 (`true` in L6/races), L1 probe `boost_evs=0`, `max_spd=4.50`, meshes hidden |
| `R1-QA-03` | P0 | Host finishing LAN race ends race immediately for `REMOTE` clients | **FIXED** | `SimConstants.is_player_controlled()` covers `HUMAN` and `REMOTE` in finish, Family Catch-Up (`8.10 > 7.50`), and AI rubber-banding (`0.800`) |
| `R1-QA-04` | P0 | Malformed/spoofed UDP packets corrupt state, zero `karts`, or bypass sender check | **FIXED** | All 89 v2 truncation cuts, extra trailing byte, `kart_count=0`, duplicate `kart_id`, bad `magnet_target_id`, 1025 B packet, and spoofed port `DISCONNECT` rejected cleanly with zero mutation |
| `R1-CC-01` | P0 | LAN host drops final `FINISHED` snapshot on transition to `RESULTS` | **FIXED** | Immediate flush on `COUNTDOWN -> RACING` and `-> FINISHED` plus ~5 Hz `host_broadcast_results_keepalive()` verified on loopback (see `R2-QA-01` for client podium values after arrival) |
| `R1-CC-02` | P0 | `RaceWorld` finish/catch-up and `AIDriver` ignore `ControlType.REMOTE` | **FIXED** | Verified alongside `R1-QA-03` plus mid-race disconnect converting dropped `REMOTE` kart to active `AI` (`moved=2.66`) |
| `R1-CC-03` | P0 | `99-edgetx-t12.rules` runs after `73-seat-late.rules`, breaking `uaccess` | **FIXED** | Replaced with `packaging/70-edgetx-t12.rules`, scoped `event*\|js*`, `ID_INPUT_JOYSTICK=1`, no `plugdev`, `udevadm verify` passed, all references updated |
| `R1-QA-05` | P1 | Keyboard `Space`/`C`/`R` broken with HID on Slot 0, 0-controller save breaks Slot 0 | **FIXED** | Probe verified rising-edge `Space`/`C`/`R` while T12 owns Slot 0 without colliding with HID button 0, and 0-controller save keeps `KEYBOARD_P1` |
| `R1-QA-06` | P1 | Mid-lesson T12 plug-in ignored, replug hijacks 25% Turtle via Aux Ch5 | **FIXED** | `try_hotplug_bind_primary()` binds mid-lesson immediately, Ch5 at `0.0` stays primed at 25% Turtle on both plug and replug, flipping Ch5 to `+1.0` changes to Club (see `R2-QA-03` for `PAUSED` 2-4P edge case) |
| `R1-QA-07` | P1 | Calibration Next double-trigger, Skip stuck, missing aux/reverse collisions | **FIXED** | Next from `STIR_CIRCLES` advances once to `ASSIGN_THROTTLE` (`built_profile == null`), Skip advances to `TEST_DRIVE`, colliding axes and triggers cleared, mid-wizard disconnect resets device and disables buttons |
| `R1-QA-08` | P1 | Figure-8 wrong-branch turn vaults kart to 1st with `CP 0/6` | **FIXED** | Wrong-branch `p=0.725` with `CP=0` yields `-0.1583` (`rank=4`), full lap progress strictly monotonic (`0` drops across Lap 1 -> Lap 2) |
| `R1-QA-09` | P1 | Kart-vs-kart bumps near walls cause penetration and bump SFX flood | **FIXED** | Post-bump `clamp_to_soft_borders()` gives `max_pen=0.00000`, 0.25 s per-pair cooldown cuts 1 s wall-squeeze SFX from 12 to 1 |
| `R1-QA-10` | P1 | LAN lifecycle gaps (dropped peer, restart stall, dead buttons, timers, SFX, lobby UI) | **PARTIAL** | Dropped-client AI takeover, `match_epoch` rollover (`255 -> 1` and `255 -> 0`), full Race 1 -> Race 2 rematch, disabled client `"Waiting for Host..."`, Results -> Race Setup socket close, pause neutral frame, host disconnect from `PAUSED`/`RESULTS`, lobby dropdowns, and empty port (`45872`) all pass. Client podium finish times and client SFX regress via `R2-QA-01` and `R2-QA-02` |
| `R1-QA-11` | P1 | Lesson 6 power-up whitelist leaks into LAN races | **FIXED** | `PowerupSystem.setup_from_track()` clears `allowed_powerups` cleanly |
| `R1-QA-12` | P1 | Four graphical `AudioStreamGenerator` ObjectDB leaks on exit | **FIXED** | `SoundSynth.shutdown()` verified idempotent with **0 ObjectDB leaks** across graphical smoke test, double-shutdown probe, and 8-shot capture |
| `R1-QA-13` | P1 | Android Touch Power-Up double-fires and stays visible in Lessons 1-5 | **FIXED** | Single fire per tap (`emits=1`, `MOUSE_FILTER_IGNORE`), hidden in Lessons 1-5, visible in Lesson 6/races, redundant 1P card hidden in touch mode |
| `R1-CC-04` | P1 | Boost pads active in Lessons 1-5 | **FIXED** | Verified alongside `R1-QA-02` |
| `R1-CC-05` | P1 | Kart-vs-kart after checkpoints/walls causes missed checkpoints and clipping | **FIXED** | Probe verified kart bumped across CP 0 by rival registers `checkpoints_cleared == 1` on that tick with `0.00000` wall penetration |
| `R1-CC-06` | P1 | Soft-border anti-pinning kicks parking karts inside Lesson 5 garage bay | **FIXED** | Both nose-first (`throttle=0.30`) and reverse (`throttle=-0.35`) garage back-wall contact produce `yaw_diff=0.0000` with no `1.6 u/s` kick, reverse park completes cleanly |
| `R1-CC-07` | P1 | `apply_snapshot()` pre-validation, bounds, and v2 timers/`magnet_target_id` | **PARTIAL** | Atomic pre-mutation validation, bounds, and v2 wire round-trip (`lap_timer`, `best_lap_time`, `finish_time`, `magnet_target_id`) all pass. However, client Results podium still receives `finished=false` and `finish_time=0.00` due to 80 ms interpolation overwrite in `R2-QA-01` |
| `R1-CC-08` | P1 | Keyboard fallback omits `Space`/`C`/`R` when HID owns Slot 0 | **FIXED** | Verified alongside `R1-QA-05` |
| `R1-CC-09` | P1 | Calibration axis collisions, stale Step 3/3b baseline, Skip, 0-controller save | **FIXED** | Verified displaced ratcheted throttle (`+0.75`) and flipped Ch5 (`+1.0`) do not hijack Step 3, generic `"STM32 Joystick"` clears triggers/alt-steer/aux/reverse |
| `R1-CC-10` | P1 | Lesson 5 cone slalom sequential soft-lock | **FIXED** | Wrong-side Cone 1 pass auto-advances (`idx=1, skipped=1`), remaining cones unlock garage and finish with 2 stars (see `R2-QA-04` for visual polish) |
| `R1-CC-11` | P1 | Mid-race joins collide with AI, rematch tick-drop freeze, stale peer inputs | **FIXED** | Mid-race `JOIN_REQ` rejected (`"Race in progress"`), peer inputs reset on `host_start_match()`, `match_epoch` rollover recovers cleanly when `START_MATCH` drops |
| `R1-CC-12` | P1 | Client sender check, unbounded RX loops/control JSON, unvalidated IP | **FIXED** | Verified sender IP/port check, `MAX_CTRL_PACKET_BYTES=2048`, `MAX_PACKETS_PER_POLL=64`, `MAX_DISCOVERED_ROOMS=16`, `is_valid_ip_address()` |
| `R1-CC-13` | P1 | Android Touch Power-Up double-trigger and touch capture when off | **FIXED** | Verified single trigger path (`touch_powerup_pressed -> trigger_touch_powerup()`), `set_input_as_handled()`, and `handle_touch_event() == false` when touch mode is off |
| `R1-CC-14` | P1 | Tutorial banner occlusion, dead client Race Again, leaked Results sockets, stuck pause throttle | **FIXED** | Verified banner unobstructed, `"Waiting for Host..."` disabled, Results -> Race Setup closes `_game_udp`, client pause immediately sends `(0.0, 0.0)` to host |
| `R1-CC-15` | P1 | CI Android keystore mismatch and `build_all.sh` mutating global editor settings | **FIXED** | CI always creates separate `$RUNNER_TEMP/debug.keystore` alongside optional release keystore (`keytool -list` check), `build_all.sh` isolates `XDG_CONFIG_HOME` in `mktemp -d` with `EXIT` trap and zero hardcoded `/home/robin/` paths |

Round 1 P2 summary: `R1-QA-14`..`R1-QA-18`, `R1-CC-16`, `R1-CC-17`, `R1-CC-19`, and `R1-CC-20` are all **FIXED** (verified Figure-8 grid rank `1, 2`, `KartRenderer.set_fast_mode(false)` restoring `54` shadow casters while keeping `168` VFX meshes off, cached `StyleBoxFlat` in `DualGimbalPreviewWidget`, arpeggio boundary delta `<= 0.035` across all 4 arpeggio SFX, non-lap HUD progress, and CI `--smoke-test` across Linux/Windows/macOS). `R1-CC-18` is **PARTIAL** because arpeggio clicks are fixed while LAN client SFX double-fires (`R2-QA-02`).

---

## New Round 2 Findings

### R2-QA-01 [P1 Bug/UX] - LAN Client Results podium loses `finished` and `finish_time` (`TOTAL RACING`) due to 80 ms interpolation overwrite

- Location: `game/scripts/net/lan_multiplayer.gd:1137-1174`, `game/scripts/app_main.gd:197-205,965-973`
- Evidence: Reproduced live in both loopback `LanMultiplayer` and full `AppMain` client probes (`/tmp/qa_r2/probes/probe_r2.gd`, `probe_r2_part2.gd`). When the host finishes a race (`k0.finished=true, finish_time=31.25`, `k1.finished=true, finish_time=33.80`) and immediately flushes the `FINISHED` snapshot, the client runs `apply_interpolated_to_world(world)`:
  1. Line `1142` calls `world.apply_snapshot(newest.raw_bytes)`, setting `world.race_state = RaceState.FINISHED` and setting both karts' `finished` and `finish_time` accurately from `newest`.
  2. Lines `1147-1174` then overwrite `k.finished`, `k.finish_time`, `k.best_lap_time`, `k.lap`, and `k.rank` from `get_interpolated_karts()`, which samples `_render_host_time_s` 80 ms behind `newest` (before the finish line crossing). Both karts are reverted to `finished = false` and `finish_time = 0.00`.
  3. On that exact tick, `AppMain._step_playing_lan()` (`app_main.gd:965`, and identically when `PAUSED` at `app_main.gd:199`) detects `world.race_state == SimConstants.RaceState.FINISHED` and opens the Results screen immediately. Observed `app.world.get_standings()` on the client Results screen: `k0(fin=false time=0.00) k1(fin=false time=0.00)`, so `MenuUI` renders `TOTAL RACING` instead of actual finish times and sorts by stale pre-finish progress.
- Recommended fix: In `LanMultiplayer.apply_interpolated_to_world()` (`lan_multiplayer.gd:1147-1175`), when `newest.race_state == SimConstants.RaceState.FINISHED`, skip overwriting kart state with `get_interpolated_karts()` so `world` keeps the authoritative `newest` snapshot values (while still applying `control_type`, `display_name`, `palette_index`, and `orientation`). Even while `RACING`, never downgrade `k.finished` from `true` back to `false` or zero a non-zero `finish_time` / `best_lap_time` already present in `newest`.

### R2-QA-02 [P1 Bug/UX] - LAN Client SFX fires 2x to 3x per event due to dual synthesis in `LanMultiplayer` and `AppMain`, plus four invalid fallback SFX names

- Location: `game/scripts/app_main.gd:92-103,957-959,1461-1517`, `game/scripts/net/lan_multiplayer.gd:1145,1550-1689`, `game/scripts/audio/sound_synth.gd:16-30,267-270`
- Evidence: Reproduced live in `/tmp/qa_r2/probes/probe_r2_part2.gd` by triggering one checkpoint, one star pickup, and one Turbo Star on the LAN client's kart and stepping 12 frames (200 ms):
  - `step=0`: `LanMultiplayer._synthesise_client_sfx(newest, world)` emits `checkpoint_ding`, `star_collect`, and `turbo_whoosh` into `world.events` (played once by `_consume_all_audio_events()`). Because `had_events == true`, `_sync_or_synthesize_lan_client_sfx(false)` does not play on `step=0`, but records `_lan_prev_*` from the 80 ms delayed interpolated kart (`cps=0`, `held=0`, `turbo=0.0`).
  - `step=5` (80 ms later, when `had_events == false` and the interpolated kart catches up): `_sync_or_synthesize_lan_client_sfx(true)` sees `cps: 0 -> 1`, `held: 0 -> 1`, and `turbo: 0.0 -> 0.96` and fires `checkpoint_ding` (2nd time), `star_collect` (2nd time), and `turbo_whoosh` (2nd time).
  - `step=6`: interpolated `turbo_timer` rises again from `0.96 -> 1.85` (`delta > 0.2`), firing `turbo_whoosh` a 3rd time.
  - Observed totals for a single event each: `checkpoint_ding = 2`, `star_collect = 2`, `turbo_whoosh = 3`.
  - In addition, four sound names passed to `sound_synth.play_sfx()` at `app_main.gd:1490,1492,1502,1506` (`"race_finish"`, `"lap_complete"`, `"confetti_burst"`, `"boost_pad"`) are not members of `SoundSynth.SUPPORTED_SFX` (`sound_synth.gd:16-30`). Because `play_sfx()` does not call `resolve_event_to_sfx()`, all four silently return `false`.
- Recommended fix: Remove the redundant `_sync_or_synthesize_lan_client_sfx()` method, its call at `app_main.gd:957-959`, and its 11 `_lan_prev_*` fields (`app_main.gd:92-103,1442`) completely. `LanMultiplayer._synthesise_client_sfx()` already acts as the single authoritative source of truth and emits canonical `SoundSynth.SUPPORTED_SFX` event kinds directly into `world.events`.

### R2-QA-03 [P1 Bug/UX] - Hotplugging a USB controller while `PAUSED` during a 2P-4P party race wipes Players 2-4 to `Preset.NONE`

- Location: `game/scripts/app_main.gd:1306-1318`
- Evidence: Reproduced in `/tmp/qa_r2/probes/probe_r2_part3.gd` (probe E2). Starting a 2P local race assigns `Slot 0 = KEYBOARD_P1` and `Slot 1 = KEYBOARD_P2`. Pausing the game (`state = AppState.PAUSED`, so `is_playing_state() == false`) and connecting a virtual T12 hits the `else:` branch at `app_main.gd:1315`, calling `t12_input.auto_assign_slots(1, is_touch_mode_active())`. That resets all 4 slots and leaves `Slot 0 = T12_TWIN_STICK (1)` and `Slot 1 = Preset.NONE (0)`. When the family resumes the race, Players 2-4 have no input mapping and sit immobile on track. The same wipe occurs if a controller reconnects while `Calibration` is opened from `PAUSED`.
- Recommended fix: In `AppMain._on_joypad_connected()` (`app_main.gd:1306-1318`), treat `state == AppState.PAUSED` (and `state == AppState.CALIBRATION` when `_calibration_return_state == AppState.PAUSED`) the same as active gameplay: only run `try_hotplug_bind_primary(device_id)` for 1P sessions, and never call `auto_assign_slots(1, ...)` while a multi-player session is paused (or preserve `_count_local_human_karts()` slots when re-assigning).

### R2-QA-04 [P2 Polish] - `smoke_visual.gd` skips Lesson 5 Slalom Gate #5 (`done=false`), rendering Gate #5 white in `07_lesson5_parking.png`

- Location: `game/tests/smoke_visual.gd:299-307`, `game/scripts/lessons/lesson_manager.gd:841-846,1249`
- Evidence: Visually spotted in both `/tmp/qa_r2/shots/07_lesson5_parking.png` and committed `tests/screenshots/07_lesson5_parking.png` (4 north slalom gates teal, 5th west-curve gate white), then confirmed in `/tmp/qa_r2/probes/probe_r2_part2.gd`. In `smoke_visual.gd:304`, `pk.reset_at(gate_pos - samp.tangent * 0.65, gate_yaw, samp.s)` resets `pk.track_progress` to `0.0` (`kart_physics.gd:127-140`). On `i = 4` (`prog = 0.72`), `lesson_manager.gd:842` computes `wrapf(0.0 - 0.72, -0.5, 0.5) = +0.28`, which satisfies `rel_p > 0.032 and rel_p < 0.35` and immediately marks Gate #5 `skipped = true, done = false` before the kart crosses it. Meanwhile, `lesson_manager.gd:1249` sets `hud_state.objectives_done = _slalom_gate_idx`, showing `5 / 6` and 5 green HUD dots even though `_slalom_gates_cleared == 4`.
- Recommended fix: Set `pk.track_progress = samp.progress` immediately after `pk.reset_at(...)` in `smoke_visual.gd:304` (and consider accepting an optional `start_progress` parameter in `KartState.reset_at()` or updating `track_progress` from `track.project_point()` in `LessonManager._update_lesson_5()` before checking `rel_p`), then re-capture `tests/screenshots/07_lesson5_parking.png` so all 5 cleared slalom gates render teal. Optionally display `_slalom_gates_cleared` (rather than `_slalom_gate_idx`) in the Lesson 5 HUD progress counter when gates are skipped.
