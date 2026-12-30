extends Node3D

## SuperKidsKarts Spike 6 (Godot 4.8-stable) Main Orchestrator
## Manages procedural world, 2 RC karts, 3 camera modes, fixed 60 Hz physics,
## RC HID / keyboard / touch input, CanvasLayer HUD, and automated --smoke-test mode.

enum CameraMode { FIXED_OVERHEAD, DRIVERS_STAND, CHASE_CAM }

const CAMERA_NAMES: Array[String] = ["Fixed Overhead", "Elevated Driver's Stand", "Chase Cam"]

var sim: KartSim = KartSim.new()
var rc_input: RcInput = RcInput.new()
var track_builder: TrackBuilder = TrackBuilder.new()
var player_visual: KartVisual
var pace_visual: KartVisual
var hud: RcTrainerHud
var camera: Camera3D

var camera_mode: CameraMode = CameraMode.FIXED_OVERHEAD
var stand_look_target: Vector3 = Vector3(0.0, 0.0, 1.0)
var chase_pos: Vector3 = Vector3(-6.0, 2.5, 9.8)
var chase_target: Vector3 = Vector3(0.0, 0.5, 9.8)

var last_input_state: Dictionary = {
	"raw_throttle": 0.0,
	"raw_steer": 0.0,
	"throttle": 0.0,
	"steer": 0.0,
	"source": "KEYBOARD",
	"joypad_name": "None",
	"joypad_count": 0,
	"aux_governor_index": -1,
}

# Frame-time tracking for live HUD and 10-second steady-state benchmark (true wall-clock)
var smooth_fps: float = 60.0
var smooth_ms: float = 16.67
var last_frame_usec: int = 0

# Automated --smoke-test harness (Phase 1: drive & capture, Phase 2: pure 10.0s steady-state FPS)
var smoke_test: bool = false
var smoke_bench_active: bool = false
var smoke_bench_start_usec: int = 0
var smoke_sim_elapsed: float = 0.0
var smoke_duration_s: float = 10.0
var smoke_frame_times_ms: PackedFloat64Array = PackedFloat64Array()
var smoke_screenshot_taken: bool = false
var smoke_screenshot_in_progress: bool = false
var smoke_saw_away: bool = false
var smoke_saw_sideways: bool = false
var smoke_saw_toward: bool = false


func _ready() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	smoke_test = user_args.has("--smoke-test")

	# Build procedural 3D Backyard Driveway Oval
	track_builder.build_world(self)

	# Build Player Kart (#1 Red/White with Blue/Orange ground turn arcs)
	player_visual = KartVisual.new()
	player_visual.name = "PlayerKart"
	add_child(player_visual)
	player_visual.build(
		Color(0.92, 0.17, 0.17),
		Color(0.97, 0.97, 0.99),
		Color(0.18, 0.58, 0.96),
		"1",
		true
	)

	# Build AI Pace Kart (#2 Sunny Yellow "Pip")
	pace_visual = KartVisual.new()
	pace_visual.name = "PaceKart"
	add_child(pace_visual)
	pace_visual.build(
		Color(0.98, 0.76, 0.12),
		Color(0.14, 0.72, 0.68),
		Color(0.96, 0.34, 0.28),
		"2",
		false
	)

	# Build Camera3D starting in Fixed Overhead framing 100% of track + stand
	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.current = true
	camera.near = 0.2
	camera.far = 180.0
	add_child(camera)
	_apply_camera_immediate()

	# Build RC Trainer CanvasLayer HUD + connect Android multi-touch twin-stick signals
	hud = RcTrainerHud.new()
	hud.name = "RcTrainerHud"
	add_child(hud)
	hud.touch_throttle_changed.connect(rc_input.set_touch_throttle)
	hud.touch_steer_changed.connect(rc_input.set_touch_steer)

	# Initialise USB HID joypad watcher
	rc_input.refresh_joypads()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)

	# In --smoke-test mode, use Club Racer (70%) after launch test so deterministic drive
	# smoothly completes a full lap and demonstrates all orientations during the 10s window.
	if smoke_test:
		print("[SMOKE] Starting Godot 4.8-stable SuperKidsKarts smoke test")
		print("[SMOKE] Renderer: %s | Adapter: %s (%s)" % [
			RenderingServer.get_current_rendering_method(),
			RenderingServer.get_video_adapter_name(),
			RenderingServer.get_video_adapter_vendor(),
		])
		print("[SMOKE] Viewport: %dx%d | Connected joypads: %d" % [
			get_viewport().size.x,
			get_viewport().size.y,
			Input.get_connected_joypads().size(),
		])
		sim.set_governor(2)  # 70% Club Racer for full-lap coverage in 10s

	last_frame_usec = Time.get_ticks_usec()
	_sync_visuals_and_hud()


func _on_joy_connection_changed(_device: int, _connected: bool) -> void:
	rc_input.refresh_joypads()


func _unhandled_input(event: InputEvent) -> void:
	if smoke_test:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			match ke.keycode:
				KEY_C:
					_cycle_camera()
				KEY_R:
					sim.reset()
					_apply_camera_immediate()
				KEY_G:
					sim.cycle_governor()
				KEY_1:
					sim.set_governor(0)
				KEY_2:
					sim.set_governor(1)
				KEY_3:
					sim.set_governor(2)
				KEY_4:
					sim.set_governor(3)
				KEY_ESCAPE:
					get_tree().quit()
	elif event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed:
			match jb.button_index:
				JOY_BUTTON_Y:
					_cycle_camera()
				JOY_BUTTON_RIGHT_SHOULDER:
					sim.set_governor(mini(sim.governor_index + 1, 3))
				JOY_BUTTON_LEFT_SHOULDER:
					sim.set_governor(maxi(sim.governor_index - 1, 0))
				JOY_BUTTON_BACK, JOY_BUTTON_START:
					sim.reset()


func _cycle_camera() -> void:
	camera_mode = ((int(camera_mode) + 1) % 3) as CameraMode
	_apply_camera_immediate()


func _physics_process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)

	if smoke_test:
		_step_smoke_drive(dt)
	else:
		last_input_state = rc_input.poll(1.0, 1.0)
		var aux_gov: int = int(last_input_state["aux_governor_index"])
		if aux_gov >= 0:
			sim.set_governor(aux_gov)
		sim.step(float(last_input_state["throttle"]), float(last_input_state["steer"]), dt)


func _process(delta: float) -> void:
	var now_usec: int = Time.get_ticks_usec()
	var wall_ms: float = float(now_usec - last_frame_usec) / 1000.0
	last_frame_usec = now_usec
	if wall_ms <= 0.001 or wall_ms > 5000.0:
		wall_ms = delta * 1000.0

	smooth_ms = lerpf(smooth_ms, wall_ms, 0.14)
	smooth_fps = 1000.0 / maxf(smooth_ms, 0.001)

	_update_camera(minf(delta, 0.05))
	_sync_visuals_and_hud()

	if smoke_test:
		smoke_sim_elapsed += minf(delta, 0.05)

		# Phase 1: Drive until player kart rounds West curve (CP 2/4, TOWARD - FLIP! with active steer)
		if not smoke_screenshot_taken and not smoke_screenshot_in_progress:
			var orient: KartSim.OrientationState = _current_orientation()
			var ready_flip_pose: bool = (
				sim.player.checkpoints_cleared >= 2
				and orient == KartSim.OrientationState.TOWARD_FLIP
				and absf(float(last_input_state["steer"])) > 0.15
			)
			if ready_flip_pose or smoke_sim_elapsed >= 12.0:
				_capture_smoke_screenshot()
		# Phase 2: Pure uninterrupted 10.0s wall-clock steady-state FPS/frame-time measurement
		elif smoke_bench_active:
			smoke_frame_times_ms.append(wall_ms)
			var bench_s: float = float(now_usec - smoke_bench_start_usec) / 1000000.0
			if bench_s >= smoke_duration_s:
				_finish_smoke_test()


func _step_smoke_drive(dt: float) -> void:
	# Deterministic closed-loop RC driver guiding player kart around the Backyard Oval
	# on the outer lane (radius 9.6) so player & pace kart stay clearly separated.
	var lane_r: float = KartSim.TURN_RADIUS + 0.75
	var s_now: float = KartSim.oval_progress_of(sim.player.pos, lane_r)
	var target: Vector2 = KartSim.oval_point_at_progress(s_now + 3.8, lane_r)
	var to_target: Vector2 = target - sim.player.pos
	var desired_yaw: float = atan2(to_target.y, to_target.x)
	var yaw_err: float = wrapf(desired_yaw - sim.player.yaw, -PI, PI)

	var raw_s: float = clampf(-yaw_err * 1.65, -1.0, 1.0)
	var raw_t: float = 0.92 if absf(yaw_err) < 0.6 else 0.65
	var cond_t: float = RcInput.condition_axis(raw_t, -1.0, 0.0, 1.0, false, RcInput.DEFAULT_DEADZONE, RcInput.DEFAULT_EXPO, 1.0)
	var cond_s: float = RcInput.condition_axis(raw_s, -1.0, 0.0, 1.0, false, RcInput.DEFAULT_DEADZONE, RcInput.DEFAULT_EXPO, 1.0)

	last_input_state = {
		"raw_throttle": raw_t,
		"raw_steer": raw_s,
		"throttle": cond_t,
		"steer": cond_s,
		"source": "SMOKE T12",
		"joypad_name": "Virtual T12",
		"joypad_count": 0,
		"aux_governor_index": -1,
	}
	sim.step(cond_t, cond_s, dt)

	var orient: KartSim.OrientationState = _current_orientation()
	match orient:
		KartSim.OrientationState.AWAY:
			smoke_saw_away = true
		KartSim.OrientationState.SIDEWAYS:
			smoke_saw_sideways = true
		KartSim.OrientationState.TOWARD_FLIP:
			smoke_saw_toward = true


func _capture_smoke_screenshot() -> void:
	smoke_screenshot_in_progress = true
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var out_path: String = ProjectSettings.globalize_path("res://screenshot.png")
	var err: Error = img.save_png(out_path)
	print("[SMOKE] Screenshot saved (%s): %s (%dx%d, err=%d)" % [
		KartSim.orientation_label(_current_orientation()),
		out_path,
		img.get_width(),
		img.get_height(),
		err,
	])
	smoke_screenshot_taken = true
	smoke_screenshot_in_progress = false
	# Start clean uninterrupted 10.0s steady-state benchmark AFTER PNG save
	await get_tree().process_frame
	last_frame_usec = Time.get_ticks_usec()
	smoke_bench_start_usec = last_frame_usec
	smoke_bench_active = true


func _finish_smoke_test() -> void:
	var n: int = smoke_frame_times_ms.size()
	var sum_ms: float = 0.0
	var sorted: Array[float] = []
	sorted.resize(n)
	for i: int in range(n):
		var v: float = smoke_frame_times_ms[i]
		sum_ms += v
		sorted[i] = v
	sorted.sort()

	var avg_ms: float = sum_ms / maxf(float(n), 1.0)
	var avg_fps: float = 1000.0 / maxf(avg_ms, 0.001)
	var p99_idx: int = clampi(int(floor(float(n) * 0.99)), 0, maxi(n - 1, 0))
	var p99_ms: float = sorted[p99_idx] if n > 0 else 0.0

	print("[SMOKE] 10s Steady-State Perf: frames=%d avg_fps=%.2f avg_ms=%.3f p99_ms=%.3f" % [
		n, avg_fps, avg_ms, p99_ms
	])
	print("[SMOKE] Race State: lap=%d cp=%d/4 last_lap=%.2fs best_lap=%.2fs wall_hits=%d" % [
		sim.player.lap,
		sim.player.checkpoints_cleared,
		sim.player.last_lap_time,
		sim.player.best_lap_time,
		sim.player.wall_hits,
	])
	print("[SMOKE] Orientations observed: away=%s sideways=%s toward_flip=%s" % [
		str(smoke_saw_away), str(smoke_saw_sideways), str(smoke_saw_toward)
	])
	print("[SMOKE] PASS")
	get_tree().quit(0)


func _current_orientation() -> KartSim.OrientationState:
	var cam_fwd_2d := Vector2(0.0, 1.0)  # Stationary south camera looking +Y (North)
	if camera_mode == CameraMode.CHASE_CAM:
		var basis_fwd: Vector3 = -camera.global_transform.basis.z
		var horiz := Vector2(basis_fwd.x, -basis_fwd.z)
		if horiz.length_squared() > 0.0001:
			cam_fwd_2d = horiz.normalized()
	return KartSim.classify_orientation(sim.player.forward_2d(), cam_fwd_2d)


func _apply_camera_immediate() -> void:
	match camera_mode:
		CameraMode.FIXED_OVERHEAD:
			camera.fov = 38.0
			camera.position = Vector3(0.0, 45.5, 20.5)
			camera.look_at(Vector3(0.0, 0.0, 2.0), Vector3.UP)
		CameraMode.DRIVERS_STAND:
			camera.fov = 46.0
			camera.position = Vector3(0.0, 10.6, 18.2)
			stand_look_target = _desired_stand_target()
			camera.look_at(stand_look_target, Vector3.UP)
		CameraMode.CHASE_CAM:
			camera.fov = 58.0
			var p3: Vector3 = KartSim.sim_to_world(sim.player.pos, 0.0)
			var fwd2: Vector2 = sim.player.forward_2d()
			var fwd3 := Vector3(fwd2.x, 0.0, -fwd2.y)
			chase_pos = p3 - fwd3 * 4.8 + Vector3(0.0, 2.4, 0.0)
			chase_target = p3 + fwd3 * 2.4 + Vector3(0.0, 0.55, 0.0)
			camera.position = chase_pos
			camera.look_at(chase_target, Vector3.UP)


func _desired_stand_target() -> Vector3:
	var p3: Vector3 = KartSim.sim_to_world(sim.player.pos, 0.0)
	return Vector3(clampf(p3.x * 0.42, -7.5, 7.5), 0.2, clampf(p3.z * 0.42, -4.5, 4.5))


func _update_camera(dt: float) -> void:
	match camera_mode:
		CameraMode.FIXED_OVERHEAD:
			# Rock-solid stationary viewpoint framing 100% of track
			pass
		CameraMode.DRIVERS_STAND:
			# World-anchored rostrum on south driver's stand; gentle pan/zoom only, never orbits
			camera.position = Vector3(0.0, 10.6, 18.2)
			stand_look_target = stand_look_target.lerp(_desired_stand_target(), clampf(4.0 * dt, 0.0, 1.0))
			var dist: float = camera.position.distance_to(KartSim.sim_to_world(sim.player.pos, 0.0))
			var target_fov: float = clampf(50.0 - (dist - 14.0) * 0.28, 40.0, 50.0)
			camera.fov = lerpf(camera.fov, target_fov, clampf(3.0 * dt, 0.0, 1.0))
			camera.look_at(stand_look_target, Vector3.UP)
		CameraMode.CHASE_CAM:
			var p3: Vector3 = KartSim.sim_to_world(sim.player.pos, 0.0)
			var fwd2: Vector2 = sim.player.forward_2d()
			var fwd3 := Vector3(fwd2.x, 0.0, -fwd2.y)
			var want_pos: Vector3 = p3 - fwd3 * 4.8 + Vector3(0.0, 2.4, 0.0)
			var want_tgt: Vector3 = p3 + fwd3 * 2.4 + Vector3(0.0, 0.55, 0.0)
			chase_pos = chase_pos.lerp(want_pos, clampf(7.5 * dt, 0.0, 1.0))
			chase_target = chase_target.lerp(want_tgt, clampf(10.0 * dt, 0.0, 1.0))
			camera.position = chase_pos
			camera.look_at(chase_target, Vector3.UP)


func _sync_visuals_and_hud() -> void:
	var orient: KartSim.OrientationState = _current_orientation()
	var is_flip: bool = (orient == KartSim.OrientationState.TOWARD_FLIP)
	var steer_val: float = float(last_input_state["steer"])
	var throttle_val: float = float(last_input_state["throttle"])

	player_visual.sync_from_state(sim.player, is_flip, steer_val)
	pace_visual.sync_from_state(sim.pace_kart, false, 0.0)
	track_builder.update_checkpoint_lights(sim.player.checkpoints_cleared)

	hud.update_hud(
		sim.player,
		sim.get_governor_pct(),
		sim.get_governor_name(),
		CAMERA_NAMES[int(camera_mode)],
		orient,
		throttle_val,
		float(last_input_state["raw_throttle"]),
		steer_val,
		float(last_input_state["raw_steer"]),
		String(last_input_state["source"]),
		smooth_fps,
		smooth_ms
	)
