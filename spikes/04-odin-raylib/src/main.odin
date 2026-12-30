package superkidskarts

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"
import "vendor:raylib/rlgl"

Run_Config :: struct {
	smoke_test:      bool,
	screenshot_path: string,
	bench_seconds:   f64,
	start_camera:    Camera_Mode,
}

parse_cli_args :: proc() -> Run_Config {
	cfg := Run_Config{
		smoke_test      = false,
		screenshot_path = "screenshot.png",
		bench_seconds   = 10.0,
		start_camera    = .Fixed_Overhead,
	}

	for arg in os.args[1:] {
		if arg == "--smoke-test" {
			cfg.smoke_test = true
		} else if strings.has_prefix(arg, "--screenshot=") {
			cfg.screenshot_path = arg[len("--screenshot="):]
		} else if strings.has_prefix(arg, "--bench-seconds=") {
			if val, ok := strconv.parse_f64(arg[len("--bench-seconds="):]); ok && val >= 0.0 {
				cfg.bench_seconds = val
			}
		} else if strings.has_prefix(arg, "--camera=") {
			cam := arg[len("--camera="):]
			switch cam {
			case "overhead": cfg.start_camera = .Fixed_Overhead
			case "stand":    cfg.start_camera = .Drivers_Stand
			case "chase":    cfg.start_camera = .Chase
			}
		}
	}
	return cfg
}

run_smoke_test :: proc(cfg: Run_Config) -> int {
	rl.SetTraceLogLevel(.INFO)
	rl.SetConfigFlags({.MSAA_4X_HINT})
	rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, "SuperKidsKarts - Odin + Raylib Smoke Test")
	rl.SetTraceLogLevel(.WARNING)
	defer rl.CloseWindow()

	// Uncapped FPS so the 10-second steady-state benchmark measures true render capacity
	rl.SetTargetFPS(0)

	world := init_world()
	world.camera_mode = cfg.start_camera
	inp := init_input()
	defer shutdown_input(&inp)
	renderer := init_renderer(&world)
	defer unload_renderer(&renderer)
	hud := init_hud()
	defer unload_hud(&hud)

	fmt.printf("[smoke] GL version enum: %v\n", rlgl.GetVersion())

	// Phase 1: Deterministic scripted full-lap + TOWARD-FLIP verification drive (60 Hz)
	saw_away := false
	saw_sideways := false
	saw_toward_flip := false
	max_cp_seen := 0
	lap_completed := false

	// Drive cleanly until we complete Lap 1 AND reach the West curve heading TOWARD the stand on Lap 2
	// (so screenshot shows active TOWARD - FLIP!, steering & throttle gimbals, and Lap 2 progress!)
	target_screenshot_ready := false
	max_ticks := 60 * 40 // 40 sim seconds safety ceiling
	for tick in 0 ..< max_ticks {
		raw_t, raw_s := compute_pure_pursuit_input(&world.player, 0.35, 3.6, 0.92)
		apply_virtual_t12_input(&inp, raw_t, raw_s, world.governor)
		step_world(&world, inp.throttle, inp.steer, SIM_DT)
		update_camera(&renderer, &world, SIM_DT)

		if world.player.next_cp > max_cp_seen {
			max_cp_seen = world.player.next_cp
		}
		if world.player.laps_completed >= 1 {
			lap_completed = true
		}
		switch world.orient_state {
		case .Away:        saw_away = true
		case .Sideways:    saw_sideways = true
		case .Toward_Flip: saw_toward_flip = true
		}

		// Once Lap 1 is done, stop cleanly on dark asphalt just north of the West CP heading TOWARD the stand!
		if lap_completed && world.orient_state == .Toward_Flip && world.player.pos.y < 4.2 && world.player.pos.y > 1.8 && world.player.pos.x < -12.0 {
			target_screenshot_ready = true
			break
		}
	}

	// Render a short live warmup so the HUD displays real measured FPS/ms when capturing screenshot
	live_fps_shot: f32 = 60.0
	live_ms_shot: f32 = 16.67
	t_prev := rl.GetTime()
	for i in 0 ..< 16 {
		now := rl.GetTime()
		dt_s := now - t_prev
		t_prev = now
		if i > 2 && dt_s > 0.0001 {
			ms := f32(dt_s * 1000.0)
			live_ms_shot = live_ms_shot * 0.7 + ms * 0.3
			live_fps_shot = 1000.0 / max(live_ms_shot, 0.01)
		}
		rl.BeginDrawing()
		rl.ClearBackground({136, 198, 246, 255})
		render_scene_3d(&renderer, &world)
		draw_hud(&hud, &world, &inp, live_fps_shot, live_ms_shot)
		rl.EndDrawing()
		free_all(context.temp_allocator)
	}

	shot_cstr := fmt.ctprintf("%s", cfg.screenshot_path)
	rl.TakeScreenshot(shot_cstr)
	fmt.printf("[smoke] Captured screenshot -> %s (1280x720)\n", cfg.screenshot_path)

	// Verify all deterministic checks passed
	ok := true
	if !lap_completed {
		fmt.eprintln("[smoke] FAIL: player did not complete a full checkpoint-ordered lap")
		ok = false
	}
	if !saw_away || !saw_sideways || !saw_toward_flip {
		fmt.eprintf("[smoke] FAIL: missing orientation states (away=%v sideways=%v toward=%v)\n", saw_away, saw_sideways, saw_toward_flip)
		ok = false
	}
	if !target_screenshot_ready {
		fmt.eprintln("[smoke] WARN: did not reach ideal West-turn TOWARD-FLIP framing window")
	}

	fmt.printf(
		"[smoke] Sim verify: laps=%d last_lap=%.2fs best_lap=%.2fs wall_hits=%d orient=%v pos=(%.2f,%.2f)\n",
		world.player.laps_completed,
		world.player.last_lap_time,
		world.player.best_lap_time,
		world.player.wall_hits,
		world.orient_state,
		world.player.pos.x,
		world.player.pos.y,
	)

	// Phase 2: Steady-state 10-second 1280x720 benchmark (after 0.5 s warmup)
	if cfg.bench_seconds > 0.0 {
		frame_ms := make([dynamic]f64, 0, 16384)
		defer delete(frame_ms)

		warmup_end := rl.GetTime() + 0.5
		bench_end := warmup_end + cfg.bench_seconds
		acc: f32 = 0.0
		prev_t := rl.GetTime()

		for {
			now := rl.GetTime()
			if now >= bench_end {
				break
			}
			dt_sec := now - prev_t
			prev_t = now
			clamped_dt := min(f32(dt_sec), MAX_FRAME_DT)
			acc += clamped_dt
			for acc >= SIM_DT {
				raw_t, raw_s := compute_pure_pursuit_input(&world.player, 0.35, 3.6, 0.92)
				apply_virtual_t12_input(&inp, raw_t, raw_s, world.governor)
				step_world(&world, inp.throttle, inp.steer, SIM_DT)
				update_camera(&renderer, &world, SIM_DT)
				acc -= SIM_DT
			}

			live_ms := f32(dt_sec * 1000.0)
			live_fps := f32(1000.0 / max(live_ms, 0.01))

			rl.BeginDrawing()
			rl.ClearBackground({136, 198, 246, 255})
			render_scene_3d(&renderer, &world)
			draw_hud(&hud, &world, &inp, live_fps, live_ms)
			rl.EndDrawing()
			free_all(context.temp_allocator)

			if now >= warmup_end && dt_sec > 0.0 {
				append(&frame_ms, dt_sec * 1000.0)
			}
		}

		if len(frame_ms) > 0 {
			total_ms: f64 = 0.0
			for ms in frame_ms {
				total_ms += ms
			}
			avg_ms := total_ms / f64(len(frame_ms))
			avg_fps := 1000.0 / max(avg_ms, 1e-6)
			slice.sort(frame_ms[:])
			p50_idx := (len(frame_ms) - 1) * 50 / 100
			p99_idx := (len(frame_ms) - 1) * 99 / 100
			fmt.printf(
				"[bench] Steady-state %.1fs @ 1280x720: frames=%d avg_fps=%.2f avg_ms=%.3f p50_ms=%.3f p99_ms=%.3f max_ms=%.3f\n",
				cfg.bench_seconds,
				len(frame_ms),
				avg_fps,
				avg_ms,
				frame_ms[p50_idx],
				frame_ms[p99_idx],
				frame_ms[len(frame_ms)-1],
			)
		}
	}

	return 0 if ok else 1
}

main :: proc() {
	cfg := parse_cli_args()
	if cfg.smoke_test {
		code := run_smoke_test(cfg)
		os.exit(code)
	}

	rl.SetTraceLogLevel(.WARNING)
	rl.SetConfigFlags({.WINDOW_RESIZABLE, .MSAA_4X_HINT, .VSYNC_HINT})
	rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, "SuperKidsKarts - Backyard Driveway Oval (Odin + Raylib)")
	defer rl.CloseWindow()

	world := init_world()
	world.camera_mode = cfg.start_camera
	inp := init_input()
	defer shutdown_input(&inp)
	renderer := init_renderer(&world)
	defer unload_renderer(&renderer)
	hud := init_hud()
	defer unload_hud(&hud)

	acc: f32 = 0.0
	fps_smooth: f32 = 60.0
	ms_smooth: f32 = 16.67

	for !rl.WindowShouldClose() {
		raw_dt := rl.GetFrameTime()
		clamped_dt := min(raw_dt, MAX_FRAME_DT)

		if raw_dt > 0.0001 {
			ms := raw_dt * 1000.0
			ms_smooth = ms_smooth * 0.92 + ms * 0.08
			fps_smooth = 1000.0 / max(ms_smooth, 0.01)
		}

		poll_live_input(&inp, world.governor, clamped_dt)

		if inp.cycle_cam  { world.camera_mode = cycle_camera(world.camera_mode) }
		if inp.cycle_gov  { world.governor = cycle_governor(world.governor) }
		if g, has := inp.set_gov.?; has { world.governor = g }
		if inp.reset_kart { reset_player(&world) }

		acc += clamped_dt
		for acc >= SIM_DT {
			step_world(&world, inp.throttle, inp.steer, SIM_DT)
			update_camera(&renderer, &world, SIM_DT)
			acc -= SIM_DT
		}

		rl.BeginDrawing()
		rl.ClearBackground({136, 198, 246, 255})
		render_scene_3d(&renderer, &world)
		draw_hud(&hud, &world, &inp, fps_smooth, ms_smooth)
		rl.EndDrawing()
		free_all(context.temp_allocator)
	}
}
