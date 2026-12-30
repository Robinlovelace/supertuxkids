extends SceneTree

## Comprehensive headless unit test suite for SuperKidsKarts pure simulation engine.
## Run with:
##   $GODOT_BIN --headless --path game --script res://tests/test_sim.gd

var passed: int = 0
var failed: int = 0


func _init() -> void:
	var start_usec: int = Time.get_ticks_usec()
	print("=== SuperKidsKarts Pure-Simulation Headless Test Suite ===")

	_test_all_four_track_layouts()
	_test_ackermann_and_orientation_reversal()
	_test_all_four_speed_governors()
	_test_soft_borders_non_sticking()
	_test_kart_to_kart_and_bubble_bounce()
	_test_checkpoints_and_figure8_crossover()
	_test_wrong_way_debounced_detection()
	_test_powerups_and_rank_weighting()
	_test_knockable_cones()
	_test_ai_full_laps_all_tracks_and_rubberbanding()
	_test_countdown_family_catchup_and_events()
	_test_lan_snapshot_roundtrip()
	_test_round1_sim_regressions()
	_test_round2_sim_regressions()
	_test_super_kid_boost_handicap()
	_test_gold_coins_and_big_wheels()

	var elapsed_ms: float = float(Time.get_ticks_usec() - start_usec) / 1000.0
	print("\n=== Summary: %d passed, %d failed (%.1f ms) ===" % [passed, failed, elapsed_ms])
	quit(0 if failed == 0 else 1)


func _expect(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  [PASS] %s" % label)
	else:
		failed += 1
		print("  [FAIL] %s %s" % [label, ("(" + detail + ")") if detail != "" else ""])


func _test_all_four_track_layouts() -> void:
	print("\n[1] All 4 Track Layouts, Splines, Grids, Garage Bay & Figure-8 Crossover SDF")
	var expected_ids: Array[String] = [
		"backyard_oval",
		"backyard_figure8",
		"sunny_park",
		"toyroom_circuit",
	]
	_expect(TrackData.get_track_ids() == expected_ids, "TrackData registers all 4 playable track IDs")

	for tid: String in expected_ids:
		var td: TrackData = TrackData.create(tid)
		var grid: Array[TrackData.SpawnTransform] = td.get_start_grid()
		var cps: Array[TrackData.CheckpointDef] = td.get_checkpoints()
		var pads: Array[TrackData.PadDef] = td.get_item_pads()
		var boosts: Array[TrackData.PadDef] = td.get_boost_pads()
		var cones: Array[Vector2] = td.get_cones()
		var cams: Dictionary = td.get_camera_presets()

		var all_grid_on_road: bool = true
		for st: TrackData.SpawnTransform in grid:
			var proj: TrackData.ProjectionResult = td.project_point(st.pos)
			if proj.corridor_sdf + SimConstants.KART_RADIUS > 0.0:
				all_grid_on_road = false

		var samp0: TrackData.SplineSample = td.sample_point(0.0)
		var samp_wrap: TrackData.SplineSample = td.sample_point(td.total_length)
		var closed_ok: bool = samp0.pos.distance_to(samp_wrap.pos) < 0.01

		var lap_lines: int = 0
		for cp: TrackData.CheckpointDef in cps:
			if cp.is_lap_line:
				lap_lines += 1

		_expect(
			td.total_length > 80.0
			and grid.size() == 4
			and all_grid_on_road
			and cps.size() >= 4
			and lap_lines == 1
			and pads.size() >= 4
			and boosts.size() >= 2
			and cones.size() >= 4
			and cams.has("overhead") and cams.has("drivers_stand") and cams.has("chase")
			and closed_ok,
			"Track '%s' geometry, 4-slot grid, checkpoints, pads, cones, and cameras valid" % tid,
			"len=%.1f grid_ok=%s cps=%d pads=%d boosts=%d" % [
				td.total_length, str(all_grid_on_road), cps.size(), pads.size(), boosts.size()
			]
		)

	# Verify Backyard Oval garage bay doorway seamlessly opens for Lesson 5
	var oval: TrackData = TrackData.create("backyard_oval")
	var bay: Dictionary = oval.get_garage_bay()
	var bay_center: Vector2 = bay["center"]
	var doorway := Vector2(bay_center.x, -12.25)
	oval.set_garage_bay_open(false)
	var closed_sdf: float = oval.project_point(bay_center).corridor_sdf
	oval.set_garage_bay_open(true)
	var open_door_sdf: float = oval.project_point(doorway).corridor_sdf
	var open_bay_sdf: float = oval.project_point(bay_center).corridor_sdf
	_expect(
		closed_sdf > 0.5
		and open_door_sdf + SimConstants.KART_RADIUS < 0.0
		and open_bay_sdf + SimConstants.KART_RADIUS < 0.0
		and oval.is_point_in_garage_bay(bay_center),
		"Backyard Oval garage bay is closed during racing and seamlessly drivable when open",
		"closed=%.2f door=%.2f bay=%.2f" % [closed_sdf, open_door_sdf, open_bay_sdf]
	)

	# Verify Figure-8 crossover union SDF has zero phantom wall across the X-intersection
	var fig8: TrackData = TrackData.create("backyard_figure8")
	var cross_center_sdf: float = fig8.project_point(Vector2.ZERO).corridor_sdf
	var cross_edge_sdf: float = fig8.project_point(Vector2(1.4, -1.4)).corridor_sdf
	_expect(
		fig8.has_crossover
		and cross_center_sdf + SimConstants.KART_RADIUS < -1.5
		and cross_edge_sdf + SimConstants.KART_RADIUS < -1.5,
		"Figure-8 crossover at (0,0) has open SDF union with zero phantom walls",
		"center=%.2f edge=%.2f" % [cross_center_sdf, cross_edge_sdf]
	)


func _test_ackermann_and_orientation_reversal() -> void:
	print("\n[2] Ackermann Steering, Orientation Reversal, ESC Brake/Reverse & Telemetry")
	var oval: TrackData = TrackData.create("backyard_oval")
	var dt: float = SimConstants.FIXED_DT

	# Driving AWAY (+Y) + steer RIGHT (+1.0) moves screen-RIGHT (+X)
	var k_away := KartPhysics.KartState.new()
	k_away.reset_at(Vector2(18.0, -2.0), PI * 0.5)
	k_away.speed = 6.0
	var x0_away: float = k_away.pos.x
	for _i: int in range(25):
		KartPhysics.step_kart(k_away, KartPhysics.KartInput.from_values(0.8, 1.0), oval, 1, 1.0, dt)
	_expect(
		k_away.pos.x > x0_away + 0.15 and k_away.orientation == SimConstants.OrientationState.AWAY or k_away.pos.x > x0_away + 0.15,
		"Driving AWAY (+Y) + steer RIGHT moves screen-RIGHT (+X)",
		"x0=%.3f x1=%.3f" % [x0_away, k_away.pos.x]
	)

	# Driving TOWARD (-Y) + steer RIGHT (+1.0) moves screen-LEFT (-X)
	var k_toward := KartPhysics.KartState.new()
	k_toward.reset_at(Vector2(-18.0, 2.0), -PI * 0.5)
	k_toward.speed = 6.0
	var x0_toward: float = k_toward.pos.x
	for _i: int in range(25):
		KartPhysics.step_kart(k_toward, KartPhysics.KartInput.from_values(0.8, 1.0), oval, 1, 1.0, dt)
	_expect(
		k_toward.pos.x < x0_toward - 0.15,
		"Driving TOWARD (-Y) + steer RIGHT moves screen-LEFT (-X)",
		"x0=%.3f x1=%.3f" % [x0_toward, k_toward.pos.x]
	)

	# Exact single-step Ackermann yaw rate omega = -(v / L) * tan(delta)
	var k_eq := KartPhysics.KartState.new()
	k_eq.reset_at(Vector2(0.0, -9.0), 0.0)
	k_eq.speed = 5.0
	k_eq.steer_angle = 0.25
	var delta_eff: float = SimConstants.MAX_STEER_RAD / (1.0 + SimConstants.SPEED_STEER_FACTOR * 25.0)
	KartPhysics.step_kart(k_eq, KartPhysics.KartInput.from_values(0.0, 0.25 / delta_eff), oval, 1, 1.0, dt)
	var v_after: float = 5.0 - SimConstants.DRAG_BRAKE * dt
	var expected_yaw: float = -(v_after / SimConstants.WHEELBASE) * tan(0.25) * dt
	_expect(
		absf(k_eq.yaw - expected_yaw) < 0.0005,
		"Single-step Ackermann yaw matches omega = -(v / L) * tan(delta)",
		"got=%.6f expected=%.6f" % [k_eq.yaw, expected_yaw]
	)

	# Reversing inverts yaw rate direction (+omega when steer > 0 and v < 0)
	var k_rev := KartPhysics.KartState.new()
	k_rev.reset_at(Vector2(0.0, -9.0), PI * 0.5)
	k_rev.speed = -2.5
	k_rev.steer_angle = 0.35
	var yaw0: float = k_rev.yaw
	KartPhysics.step_kart(k_rev, KartPhysics.KartInput.from_values(-0.8, 1.0), oval, 1, 1.0, dt)
	_expect(
		k_rev.yaw > yaw0,
		"Reversing (v < 0) with car-right steer inverts yaw direction (+omega)",
		"yaw0=%.4f yaw1=%.4f" % [yaw0, k_rev.yaw]
	)

	# ESC drag brake & active brake-to-reverse transition + chassis roll/pitch telemetry
	var k_esc := KartPhysics.KartState.new()
	k_esc.reset_at(Vector2(0.0, -9.0), 0.0)
	k_esc.speed = 6.0
	for _i: int in range(60):
		k_esc.pos = Vector2(0.0, -9.0)
		KartPhysics.step_kart(k_esc, KartPhysics.KartInput.from_values(0.0, 0.0), oval, 1, 1.0, dt)
	_expect(absf(k_esc.speed) < 0.01, "ESC drag brake brings released kart smoothly to 0.0 u/s", "v=%.3f" % k_esc.speed)

	k_esc.speed = 5.0
	var saw_braking: bool = false
	for _i: int in range(45):
		k_esc.pos = Vector2(0.0, -9.0)
		KartPhysics.step_kart(k_esc, KartPhysics.KartInput.from_values(-1.0, 0.0), oval, 1, 1.0, dt)
		if k_esc.braking:
			saw_braking = true
	_expect(
		saw_braking and k_esc.speed < -1.0,
		"Active braking transitions smoothly into reverse once below 0.3 u/s",
		"v=%.2f" % k_esc.speed
	)

	# Orientation classification
	_expect(
		KartPhysics.classify_orientation(Vector2(0.0, 1.0)) == SimConstants.OrientationState.AWAY
		and KartPhysics.classify_orientation(Vector2(1.0, 0.0)) == SimConstants.OrientationState.SIDEWAYS
		and KartPhysics.classify_orientation(Vector2(0.0, -1.0)) == SimConstants.OrientationState.TOWARD,
		"Orientation classifies AWAY (+Y), SIDEWAYS (+/-X), and TOWARD (-Y)"
	)


func _test_all_four_speed_governors() -> void:
	print("\n[3] All 4 Speed Governors (25 / 45 / 70 / 100%)")
	var world := RaceWorld.new()
	_expect(world.governor_index == SimConstants.GovernorLevel.CRUISER, "Default governor is Backyard Cruiser (45%)")

	var oval: TrackData = TrackData.create("backyard_oval")
	var dt: float = SimConstants.FIXED_DT
	var expected_fwd: Array[float] = [4.5, 7.5, 11.5, 15.5]
	var expected_rev: Array[float] = [-2.5, -3.8, -5.0, -6.0]

	for idx: int in range(4):
		var kf := KartPhysics.KartState.new()
		kf.reset_at(Vector2(0.0, -9.0), 0.0)
		for _i: int in range(180):
			kf.pos = Vector2(0.0, -9.0)
			KartPhysics.step_kart(kf, KartPhysics.KartInput.from_values(1.0, 0.0), oval, idx, 1.0, dt)
		_expect(
			absf(kf.speed - expected_fwd[idx]) < 0.05,
			"%s (%d%%) caps forward speed at %.1f u/s" % [SimConstants.governor_name(idx), SimConstants.governor_pct(idx), expected_fwd[idx]],
			"got=%.3f" % kf.speed
		)

		var kr := KartPhysics.KartState.new()
		kr.reset_at(Vector2(0.0, -9.0), 0.0)
		for _i: int in range(180):
			kr.pos = Vector2(0.0, -9.0)
			KartPhysics.step_kart(kr, KartPhysics.KartInput.from_values(-1.0, 0.0), oval, idx, 1.0, dt)
		_expect(
			absf(kr.speed - expected_rev[idx]) < 0.05,
			"%s (%d%%) caps reverse speed at %.1f u/s" % [SimConstants.governor_name(idx), SimConstants.governor_pct(idx), expected_rev[idx]],
			"got=%.3f" % kr.speed
		)


func _test_soft_borders_non_sticking() -> void:
	print("\n[4] Soft Bouncy Foam Borders Non-Sticking from Perpendicular Impact (All 4 Tracks)")
	var dt: float = SimConstants.FIXED_DT
	for tid: String in TrackData.get_track_ids():
		var td: TrackData = TrackData.create(tid)
		var samp: TrackData.SplineSample = td.sample_at_progress(0.05)
		# Aim kart perpendicular straight into the right-hand outer foam rail at full throttle
		var out_dir: Vector2 = -samp.normal_left
		var k := KartPhysics.KartState.new()
		k.reset_at(samp.pos + out_dir * (td.road_half_width - 1.2), atan2(out_dir.y, out_dir.x))
		k.speed = 6.5

		var start_pos: Vector2 = k.pos
		var max_pen_err: float = 0.0
		for _i: int in range(150):
			KartPhysics.step_kart(k, KartPhysics.KartInput.from_values(1.0, 0.0), td, 1, 1.0, dt)
			var proj: TrackData.ProjectionResult = td.project_point(k.pos)
			max_pen_err = maxf(max_pen_err, proj.corridor_sdf + SimConstants.KART_RADIUS)

		var travel: float = k.pos.distance_to(start_pos)
		_expect(
			max_pen_err < 0.02 and k.wall_hits >= 1 and travel > 2.5 and absf(k.speed) > 1.5,
			"Track '%s': perpendicular full-throttle impact rebounds & glides cleanly" % tid,
			"pen=%.4f hits=%d travel=%.2f speed=%.2f" % [max_pen_err, k.wall_hits, travel, k.speed]
		)


func _test_kart_to_kart_and_bubble_bounce() -> void:
	print("\n[5] Gentle Kart-to-Kart Elastic Separation & Bubble Shield Bounce")
	var a := KartPhysics.KartState.new()
	var b := KartPhysics.KartState.new()
	a.kart_id = 0
	b.kart_id = 1
	a.reset_at(Vector2(0.0, -9.0), 0.0)
	b.reset_at(Vector2(0.5, -9.0), PI)
	a.speed = 4.0
	b.speed = 4.0

	var res: Dictionary = KartPhysics.resolve_kart_vs_kart(a, b)
	var sep: float = a.pos.distance_to(b.pos)
	_expect(
		bool(res["collided"]) and not bool(res["bubble_bounce"]) and sep >= SimConstants.KART_MIN_SEPARATION - 0.001,
		"Overlapping karts separate cleanly with gentle elastic bump",
		"sep=%.3f min=%.3f" % [sep, SimConstants.KART_MIN_SEPARATION]
	)

	# Bubble Shield rival bounce
	a.reset_at(Vector2(0.0, -9.0), 0.0)
	b.reset_at(Vector2(0.6, -9.0), PI)
	a.bubble_timer = 5.0
	var bres: Dictionary = KartPhysics.resolve_kart_vs_kart(a, b)
	_expect(
		bool(bres["collided"]) and bool(bres["bubble_bounce"]) and b.bounce_vel.length() > a.bounce_vel.length() * 3.0,
		"Bubble Shield bounces unshielded rival cleanly with stronger elastic impulse",
		"a_vel=%.2f b_vel=%.2f" % [a.bounce_vel.length(), b.bounce_vel.length()]
	)


func _test_checkpoints_and_figure8_crossover() -> void:
	print("\n[6] Anti-Cheat Checkpoint Ordering (Oval & Figure-8 Crossover)")
	# Case A: Backyard Oval
	var w_oval := RaceWorld.new()
	w_oval.setup_quick_race("backyard_oval", 1, 0, 2, false)
	var k: KartPhysics.KartState = w_oval.get_kart(0)
	var cps: Array[TrackData.CheckpointDef] = w_oval.track.get_checkpoints()

	# Early forward cross of Start/Finish (index 3) MUST NOT increment lap
	w_oval._update_checkpoints(k, cps[3].center - cps[3].forward * 0.5, cps[3].center + cps[3].forward * 0.5)
	_expect(k.lap == 1 and k.checkpoints_cleared == 0, "Oval: crossing Start/Finish early rejected")

	# Skipping CP 0 -> CP 1 rejected
	w_oval._update_checkpoints(k, cps[1].center - cps[1].forward * 0.5, cps[1].center + cps[1].forward * 0.5)
	_expect(k.checkpoints_cleared == 0, "Oval: skipping CP 0 to CP 1 rejected")

	# Clear CP 0, 1, 2 in order
	k.lap_timer = 11.25
	for i: int in range(3):
		w_oval._update_checkpoints(k, cps[i].center - cps[i].forward * 0.5, cps[i].center + cps[i].forward * 0.5)
	_expect(k.checkpoints_cleared == 3, "Oval: crossing CP 0 -> 1 -> 2 advances to 3/4")

	# Reversing over Start/Finish at CP 3/4 rejected
	w_oval._update_checkpoints(k, cps[3].center + cps[3].forward * 0.5, cps[3].center - cps[3].forward * 0.5)
	_expect(k.lap == 1 and k.checkpoints_cleared == 3, "Oval: reversing across Start/Finish rejected")

	# Forward cross completes Lap 1
	w_oval._update_checkpoints(k, cps[3].center - cps[3].forward * 0.5, cps[3].center + cps[3].forward * 0.5)
	_expect(
		k.lap == 2 and k.checkpoints_cleared == 0 and absf(k.last_lap_time - 11.25) < 0.01,
		"Oval: forward Start/Finish crossing completes Lap 1 cleanly",
		"lap=%d last=%.2f" % [k.lap, k.last_lap_time]
	)

	# Case B: Backyard Figure-8 crossover protection
	var w_f8 := RaceWorld.new()
	w_f8.setup_quick_race("backyard_figure8", 1, 0, 2, false)
	var kf: KartPhysics.KartState = w_f8.get_kart(0)
	var f_cps: Array[TrackData.CheckpointDef] = w_f8.track.get_checkpoints()
	_expect(f_cps.size() == 6, "Figure-8 defines 6 ordered checkpoints across East & West loops")

	# Crossing the (0,0) crossover centre in BOTH directions never advances or breaks checkpoints
	w_f8._update_checkpoints(kf, Vector2(-1.0, -1.0), Vector2(1.0, 1.0))
	w_f8._update_checkpoints(kf, Vector2(1.0, -1.0), Vector2(-1.0, 1.0))
	_expect(kf.checkpoints_cleared == 0 and kf.lap == 1, "Figure-8: crossing (0,0) centre never breaks checkpoints")

	# Clear East loop (CP 0, 1, 2), then try cheating by skipping West loop straight to Start/Finish (CP 5)
	for i: int in range(3):
		w_f8._update_checkpoints(kf, f_cps[i].center - f_cps[i].forward * 0.5, f_cps[i].center + f_cps[i].forward * 0.5)
	w_f8._update_checkpoints(kf, f_cps[5].center - f_cps[5].forward * 0.5, f_cps[5].center + f_cps[5].forward * 0.5)
	_expect(
		kf.checkpoints_cleared == 3 and kf.lap == 1,
		"Figure-8: looping East half and skipping West loop is rejected"
	)

	# Cross centre NW, clear West loop (CP 3, 4), then cross Start/Finish (CP 5) -> Lap 2!
	w_f8._update_checkpoints(kf, Vector2(1.0, -1.0), Vector2(-1.0, 1.0))
	for i: int in [3, 4, 5]:
		w_f8._update_checkpoints(kf, f_cps[i].center - f_cps[i].forward * 0.5, f_cps[i].center + f_cps[i].forward * 0.5)
	_expect(
		kf.lap == 2 and kf.checkpoints_cleared == 0,
		"Figure-8: full East -> crossover -> West -> Start/Finish increments to Lap 2"
	)


func _test_wrong_way_debounced_detection() -> void:
	print("\n[7] Debounced Wrong-Way Detection (>120 deg for 0.6 s)")
	var world := RaceWorld.new()
	world.setup_quick_race("backyard_oval", 1, 0, 3, false)
	var k: KartPhysics.KartState = world.get_kart(0)
	# Place on south straight (track tangent = +X) facing West (-X, 180 deg wrong way)
	k.pos = Vector2(3.0, -9.0)
	k.yaw = PI
	k.speed = 4.0

	# Step 0.40 s (24 ticks) -> must NOT trigger yet (debounced 0.6 s)
	for _i: int in range(24):
		k.pos = Vector2(3.0, -9.0)
		k.yaw = PI
		world.step({0: KartPhysics.KartInput.from_values(0.8, 0.0)}, SimConstants.FIXED_DT)
	_expect(not k.is_wrong_way, "Wrong-way stays debounced before 0.6 s threshold", "timer=%.2f" % k.wrong_way_timer)

	# Step another 0.30 s (18 ticks, total 0.70 s) -> MUST trigger is_wrong_way
	for _i: int in range(18):
		k.pos = Vector2(3.0, -9.0)
		k.yaw = PI
		world.step({0: KartPhysics.KartInput.from_values(0.8, 0.0)}, SimConstants.FIXED_DT)
	_expect(k.is_wrong_way, "Wrong-way triggers after >120 deg driving for >= 0.6 s", "timer=%.2f" % k.wrong_way_timer)

	# Turn back to +X (legal direction) -> clears cleanly
	k.yaw = 0.0
	for _i: int in range(30):
		k.pos = Vector2(3.0, -9.0)
		world.step({0: KartPhysics.KartInput.from_values(0.8, 0.0)}, SimConstants.FIXED_DT)
	_expect(not k.is_wrong_way, "Turning back to legal direction clears wrong-way flag")

	# Driving/parking inside open garage bay in Tutorial mode never falsely flags wrong-way
	var w_tut := RaceWorld.new()
	w_tut.setup_tutorial("backyard_oval")
	var kt: KartPhysics.KartState = w_tut.get_kart(0)
	var bay_c: Vector2 = w_tut.track.get_garage_bay()["center"]
	kt.pos = bay_c
	kt.yaw = PI
	kt.speed = 2.0
	for _i: int in range(45):
		kt.pos = bay_c
		kt.yaw = PI
		w_tut.step({0: KartPhysics.KartInput.from_values(0.5, 0.0)}, SimConstants.FIXED_DT)
	_expect(not kt.is_wrong_way, "Parking inside open garage bay does not falsely flag wrong-way")


func _test_powerups_and_rank_weighting() -> void:
	print("\n[8] All 4 Power-Ups, Rank Weighting, Boost Pads & 4s Respawn")
	# Exact rank-weighted probability tables from docs/GAME_DESIGN.md
	var w1: Dictionary = PowerupSystem.get_rank_weights(1, 4)
	var wm: Dictionary = PowerupSystem.get_rank_weights(2, 4)
	var wl: Dictionary = PowerupSystem.get_rank_weights(4, 4)
	_expect(
		absf(float(w1[SimConstants.PowerupType.BUBBLE_SHIELD]) - 0.60) < 0.001
		and absf(float(w1[SimConstants.PowerupType.CONFETTI_SLOW]) - 0.30) < 0.001
		and absf(float(w1[SimConstants.PowerupType.TURBO_STAR]) - 0.10) < 0.001,
		"1st-place rank weights match 60% Bubble / 30% Confetti / 10% Turbo"
	)
	_expect(
		absf(float(wm[SimConstants.PowerupType.TURBO_STAR]) - 0.35) < 0.001
		and absf(float(wm[SimConstants.PowerupType.BUBBLE_SHIELD]) - 0.30) < 0.001
		and absf(float(wm[SimConstants.PowerupType.CONFETTI_SLOW]) - 0.20) < 0.001
		and absf(float(wm[SimConstants.PowerupType.FRIENDLY_MAGNET]) - 0.15) < 0.001,
		"Middle-pack rank weights match 35% Turbo / 30% Bubble / 20% Confetti / 15% Magnet"
	)
	_expect(
		absf(float(wl[SimConstants.PowerupType.TURBO_STAR]) - 0.55) < 0.001
		and absf(float(wl[SimConstants.PowerupType.FRIENDLY_MAGNET]) - 0.30) < 0.001
		and absf(float(wl[SimConstants.PowerupType.BUBBLE_SHIELD]) - 0.15) < 0.001,
		"Last-place rank weights match 55% Turbo / 30% Magnet / 15% Bubble"
	)

	# Monte Carlo distribution verification (2000 deterministic rolls for 1st vs last)
	var ps := PowerupSystem.new()
	ps.set_seed(12345)
	var first_bubbles: int = 0
	var last_turbos: int = 0
	var last_magnets: int = 0
	for _i: int in range(2000):
		if ps.roll_powerup_for_rank(1, 4) == SimConstants.PowerupType.BUBBLE_SHIELD:
			first_bubbles += 1
		var r_last: SimConstants.PowerupType = ps.roll_powerup_for_rank(4, 4)
		if r_last == SimConstants.PowerupType.TURBO_STAR:
			last_turbos += 1
		elif r_last == SimConstants.PowerupType.FRIENDLY_MAGNET:
			last_magnets += 1
	_expect(
		absf(float(first_bubbles) / 2000.0 - 0.60) < 0.04
		and absf(float(last_turbos) / 2000.0 - 0.55) < 0.04
		and absf(float(last_magnets) / 2000.0 - 0.30) < 0.04,
		"Deterministic RNG rolls match rank-weighted item frequencies",
		"1st_bubble=%.2f last_turbo=%.2f last_magnet=%.2f" % [
			float(first_bubbles) / 2000.0, float(last_turbos) / 2000.0, float(last_magnets) / 2000.0
		]
	)

	# Gift-star pickup + 4.0 s respawn + allowed_powerups filter
	var world := RaceWorld.new()
	world.setup_quick_race("backyard_oval", 2, 0, 3, false)
	world.powerups.set_allowed_powerups([SimConstants.PowerupType.TURBO_STAR, SimConstants.PowerupType.BUBBLE_SHIELD])
	var k0: KartPhysics.KartState = world.get_kart(0)
	var k1: KartPhysics.KartState = world.get_kart(1)
	var pad0: PowerupSystem.ItemPadState = world.powerups.item_pads[0]
	k0.pos = pad0.home_pos
	world.step({}, SimConstants.FIXED_DT)
	var picked_ok: bool = (
		k0.held_powerup == SimConstants.PowerupType.TURBO_STAR
		or k0.held_powerup == SimConstants.PowerupType.BUBBLE_SHIELD
	)
	_expect(picked_ok and not pad0.active, "Gift-star pickup grants filtered power-up and disables pad")

	# Move kart away and advance 4.05 s -> pad respawns
	k0.pos = Vector2(0.0, -9.0)
	for _i: int in range(245):
		world.step({}, SimConstants.FIXED_DT)
	_expect(pad0.active, "Gift-star pad respawns cleanly after 4.0 s")

	# Turbo Star (+35% speed for 2.5 s)
	world.powerups.set_allowed_powerups([])
	k0.held_powerup = SimConstants.PowerupType.TURBO_STAR
	world.step({0: KartPhysics.KartInput.from_values(1.0, 0.0, true)}, SimConstants.FIXED_DT)
	_expect(
		absf(k0.turbo_timer - SimConstants.TURBO_DURATION) < 0.05
		and absf(k0.get_speed_multiplier() - 1.35) < 0.001,
		"Turbo Star activates 2.5 s +35% speed multiplier"
	)
	k0.turbo_timer = 0.0

	# Confetti Slow drops 8.0 s patch; slows unshielded rival to 65% for 2.0 s
	k0.pos = Vector2(2.0, -9.0)
	k0.yaw = 0.0
	k0.held_powerup = SimConstants.PowerupType.CONFETTI_SLOW
	world.step({0: KartPhysics.KartInput.from_values(0.0, 0.0, true)}, SimConstants.FIXED_DT)
	_expect(world.powerups.confetti_patches.size() == 1, "Confetti Slow drops party confetti patch behind kart")
	var patch_pos: Vector2 = world.powerups.confetti_patches[0].pos
	k1.pos = patch_pos
	k1.bubble_timer = 0.0
	world.step({}, SimConstants.FIXED_DT)
	_expect(
		k1.confetti_slow_timer > 1.9 and absf(k1.get_speed_multiplier() - 0.65) < 0.001,
		"Confetti patch slows unshielded kart to 65% speed for 2.0 s"
	)
	k1.confetti_slow_timer = 0.0

	# Bubble Shield (6.0 s) blocks Confetti Slow completely!
	k1.pos = Vector2(-6.0, -9.0)
	k0.held_powerup = SimConstants.PowerupType.CONFETTI_SLOW
	world.step({0: KartPhysics.KartInput.from_values(0.0, 0.0, true)}, SimConstants.FIXED_DT)
	var patch2_pos: Vector2 = world.powerups.confetti_patches[0].pos
	k1.held_powerup = SimConstants.PowerupType.BUBBLE_SHIELD
	world.step({1: KartPhysics.KartInput.from_values(0.0, 0.0, true)}, SimConstants.FIXED_DT)
	_expect(k1.bubble_timer > 5.9, "Bubble Shield activates for 6.0 s")
	k1.pos = patch2_pos
	world.step({}, SimConstants.FIXED_DT)
	_expect(
		k1.confetti_slow_timer == 0.0 and world.powerups.confetti_patches.is_empty(),
		"Bubble Shield blocks Confetti Slow patch with zero slowdown"
	)

	# Friendly Magnet (3.0 s, +15% catch-up & star attraction)
	k0.pos = Vector2(5.0, -9.0)
	k0.lap = 2
	k1.lap = 1
	k1.bubble_timer = 0.0
	k1.boost_pad_timer = 0.0
	k1.turbo_timer = 0.0
	k1.confetti_slow_timer = 0.0
	var pad1: PowerupSystem.ItemPadState = world.powerups.item_pads[1]
	pad1.reset()
	k1.pos = pad1.home_pos - Vector2(3.5, 0.0)
	k1.held_powerup = SimConstants.PowerupType.FRIENDLY_MAGNET
	world.step({1: KartPhysics.KartInput.from_values(0.0, 0.0, true)}, SimConstants.FIXED_DT)
	var dist_before: float = pad1.pos.distance_to(k1.pos)
	for _i: int in range(15):
		world.step({}, SimConstants.FIXED_DT)
	var dist_after: float = pad1.pos.distance_to(k1.pos)
	_expect(
		k1.magnet_timer > 2.5
		and absf(k1.get_speed_multiplier() - 1.15) < 0.001
		and k1.magnet_target_id == 0
		and (dist_after < dist_before or not pad1.active),
		"Friendly Magnet gives 3.0 s +15% catch-up, targets leader, and attracts nearby stars",
		"d0=%.2f d1=%.2f active=%s tgt=%d" % [dist_before, dist_after, str(pad1.active), k1.magnet_target_id]
	)

	# Boost chevron pad (+25% speed for 1.0 s)
	var bpad: TrackData.PadDef = world.track.get_boost_pads()[0]
	k0.pos = bpad.pos
	k0.turbo_timer = 0.0
	k0.magnet_timer = 0.0
	k0.confetti_slow_timer = 0.0
	world.step({}, SimConstants.FIXED_DT)
	_expect(
		k0.boost_pad_timer > 0.95 and absf(k0.get_speed_multiplier() - 1.25) < 0.001,
		"Boost chevron pad applies +25% speed boost for 1.0 s"
	)


func _test_knockable_cones() -> void:
	print("\n[9] Knockable Foam Cones (Harmless Tip & Bounce)")
	var world := RaceWorld.new()
	world.setup_free_drive("backyard_oval", 1)
	world.set_cones([Vector2(2.0, -9.0)])
	world.clear_events()

	var k: KartPhysics.KartState = world.get_kart(0)
	k.pos = Vector2(0.0, -9.0)
	k.yaw = 0.0
	k.speed = 6.0

	var saw_cone_boing: bool = false
	for _i: int in range(45):
		world.step({0: KartPhysics.KartInput.from_values(0.8, 0.0)}, SimConstants.FIXED_DT)
		for ev: Dictionary in world.consume_events():
			if String(ev["kind"]) == "cone_boing":
				saw_cone_boing = true

	var cone: KartPhysics.ConeState = world.cones[0]
	_expect(
		cone.tipped and cone.was_knocked and cone.tip_angle > 0.8
		and cone.pos.distance_to(cone.home_pos) > 0.5
		and k.cone_hits >= 1
		and k.speed > 4.0
		and saw_cone_boing,
		"Kart knocks foam cone cleanly (tips, bounces, emits cone_boing, zero kart snagging)",
		"tipped=%s angle=%.2f disp=%.2f k_spd=%.2f boing=%s" % [
			str(cone.tipped), cone.tip_angle, cone.pos.distance_to(cone.home_pos), k.speed, str(saw_cone_boing)
		]
	)


func _test_ai_full_laps_all_tracks_and_rubberbanding() -> void:
	print("\n[10] AI Full-Lap Completion on All 4 Tracks & STK Rubber-Banding")
	# Test AI completing a full valid lap on EVERY track (including Figure-8 crossover!)
	for tid: String in TrackData.get_track_ids():
		var w := RaceWorld.new()
		w.setup_quick_race(tid, 0, 2, 2, false)
		w.set_governor(SimConstants.GovernorLevel.CLUB)  # 70% Club Racer (~11.5 u/s)
		# Run up to 24 s (1440 ticks) so even 110 m loops complete comfortably with power-ups
		for _t: int in range(1440):
			w.step({}, SimConstants.FIXED_DT)
			if w.get_kart(0).lap >= 2 and w.get_kart(1).lap >= 2:
				break
		var k0: KartPhysics.KartState = w.get_kart(0)
		var k1: KartPhysics.KartState = w.get_kart(1)
		_expect(
			k0.lap >= 2 and k1.lap >= 2 and k0.best_lap_time > 5.0,
			"AI buddies ('%s', '%s') complete full valid lap on '%s'" % [k0.display_name, k1.display_name, tid],
			"k0_lap=%d k1_lap=%d best=%.2fs" % [k0.lap, k1.lap, k0.best_lap_time]
		)

	# Verify STK-inspired gentle speed-cap rubber-banding (0.80 ahead -> 1.00 even -> 1.05 behind)
	var wrb := RaceWorld.new()
	wrb.setup_quick_race("backyard_oval", 1, 1, 3, false)
	var human: KartPhysics.KartState = wrb.get_kart(0)
	var ai_k: KartPhysics.KartState = wrb.get_kart(1)
	var ai_drv: AIDriver = wrb.get_ai_driver(1)

	human.total_race_progress = 0.50
	ai_k.total_race_progress = 0.50 + (18.0 / wrb.track.total_length)  # 18 m ahead -> 0.80
	var rb_ahead: float = ai_drv.compute_rubberband_scale(ai_k, wrb.karts, wrb.track)

	ai_k.total_race_progress = 0.50  # even -> 1.00
	var rb_even: float = ai_drv.compute_rubberband_scale(ai_k, wrb.karts, wrb.track)

	ai_k.total_race_progress = 0.50 - (18.0 / wrb.track.total_length)  # 18 m behind -> 1.05
	var rb_behind: float = ai_drv.compute_rubberband_scale(ai_k, wrb.karts, wrb.track)

	_expect(
		absf(rb_ahead - 0.80) < 0.001
		and absf(rb_even - 1.00) < 0.001
		and absf(rb_behind - 1.05) < 0.001,
		"AI rubber-banding scales 0.80 (>=15m ahead) -> 1.00 (even) -> 1.05 (>=15m behind)",
		"ahead=%.3f even=%.3f behind=%.3f" % [rb_ahead, rb_even, rb_behind]
	)

	# Verify 1-lap race completes and transitions RaceState.RACING -> RaceState.FINISHED
	var w_fin := RaceWorld.new()
	w_fin.setup_quick_race("backyard_oval", 0, 1, 1, false)
	w_fin.set_governor(SimConstants.GovernorLevel.TURBO)
	for _t: int in range(900):
		w_fin.step({}, SimConstants.FIXED_DT)
		if w_fin.race_state == SimConstants.RaceState.FINISHED:
			break
	_expect(
		w_fin.race_state == SimConstants.RaceState.FINISHED and w_fin.get_kart(0).finished and w_fin.get_kart(0).finish_time > 3.0,
		"Completing target_laps transitions RaceWorld cleanly to RaceState.FINISHED",
		"state=%d finish_t=%.2f" % [int(w_fin.race_state), w_fin.get_kart(0).finish_time]
	)

	# Verify AI actively steers away from a confetti patch directly ahead on its line
	var w_haz := RaceWorld.new()
	w_haz.setup_quick_race("backyard_oval", 0, 1, 3, false)
	var kai: KartPhysics.KartState = w_haz.get_kart(0)
	var drv: AIDriver = w_haz.get_ai_driver(0)
	drv.base_lane_offset = 0.0
	drv.lane_phase = 0.0
	kai.pos = Vector2(-2.0, -9.0)
	kai.yaw = 0.0
	kai.speed = 6.0
	kai.track_s = w_haz.track.project_point(kai.pos).s
	var clear_inp: KartPhysics.KartInput = drv.compute_input(kai, w_haz.track, w_haz.powerups, w_haz.karts, SimConstants.FIXED_DT)
	var p := PowerupSystem.ConfettiPatchState.new()
	p.patch_id = 99
	p.owner_kart_id = 9
	p.pos = Vector2(2.0, -8.8)  # Slightly left of centreline right ahead of AI
	w_haz.powerups.confetti_patches.append(p)
	var avoid_inp: KartPhysics.KartInput = drv.compute_input(kai, w_haz.track, w_haz.powerups, w_haz.karts, SimConstants.FIXED_DT)
	_expect(
		avoid_inp.steer > clear_inp.steer + 0.15,
		"AI steers smoothly right away from confetti hazard on left of line ahead",
		"clear=%.3f avoid=%.3f" % [clear_inp.steer, avoid_inp.steer]
	)

	# Verify RaceWorld.step accepts plain Dictionary input (and duck-typed ControlFrame objects)
	var w_dict := RaceWorld.new()
	w_dict.setup_free_drive("backyard_oval", 1)
	var kd: KartPhysics.KartState = w_dict.get_kart(0)
	var x_before: float = kd.pos.x
	for _i: int in range(30):
		w_dict.step({0: {"throttle": 0.9, "steer": 0.0, "powerup_pressed": false, "reset_pressed": false}}, SimConstants.FIXED_DT)
	_expect(kd.pos.x > x_before + 0.5 and kd.speed > 2.0, "RaceWorld.step accepts Dictionary / ControlFrame-shaped inputs cleanly")


func _test_countdown_family_catchup_and_events() -> void:
	print("\n[11] Countdown 3-2-1-GO, Family Catch-Up (+8%) & Event Queue")
	var w := RaceWorld.new()
	w.setup_quick_race("sunny_park", 2, 0, 3, true)
	_expect(w.race_state == SimConstants.RaceState.COUNTDOWN, "Quick race starts in COUNTDOWN state")

	var beeps: int = 0
	var gos: int = 0
	for _i: int in range(190):  # 3.16 s
		w.step({
			0: KartPhysics.KartInput.from_values(1.0, 0.0),
			1: KartPhysics.KartInput.from_values(1.0, 0.0),
		}, SimConstants.FIXED_DT)
		for ev: Dictionary in w.drain_events():
			if String(ev["kind"]) == "countdown_beep":
				beeps += 1
			elif String(ev["kind"]) == "countdown_go":
				gos += 1

	_expect(
		w.race_state == SimConstants.RaceState.RACING and beeps == 3 and gos == 1 and w.peek_events().is_empty(),
		"Countdown emits 3 beeps + 1 GO and transitions cleanly to RACING",
		"state=%d beeps=%d gos=%d" % [int(w.race_state), beeps, gos]
	)

	# Family Catch-Up toggle gives +8% speed cap to trailing human
	w.set_family_catchup(true)
	var h0: KartPhysics.KartState = w.get_kart(0)
	var h1: KartPhysics.KartState = w.get_kart(1)
	h0.lap = 2
	h0.checkpoints_cleared = 1
	h0.pos = w.track.sample_at_progress(0.25).pos
	h0.yaw = atan2(w.track.sample_at_progress(0.25).tangent.y, w.track.sample_at_progress(0.25).tangent.x)
	h0.track_s = w.track.sample_at_progress(0.25).s
	h0.total_race_progress = 1.25

	h1.lap = 1
	h1.checkpoints_cleared = 0
	var s_south: TrackData.SplineSample = w.track.sample_at_progress(0.02)
	h1.pos = s_south.pos
	h1.yaw = atan2(s_south.tangent.y, s_south.tangent.x)
	h1.track_s = s_south.s
	h1.total_race_progress = 0.02
	h1.speed = 7.4

	for _i: int in range(60):
		h1.pos = s_south.pos
		h1.yaw = atan2(s_south.tangent.y, s_south.tangent.x)
		w.step({1: KartPhysics.KartInput.from_values(1.0, 0.0)}, SimConstants.FIXED_DT)
	var expected_boosted: float = SimConstants.governor_max_speed(w.governor_index) * SimConstants.FAMILY_CATCHUP_MULT
	_expect(
		absf(h1.speed - expected_boosted) < 0.08,
		"Family Catch-Up gives trailing human +8%% top-speed assist (%.2f u/s)" % expected_boosted,
		"got=%.3f" % h1.speed
	)


func _test_lan_snapshot_roundtrip() -> void:
	print("\n[12] Compact Binary LAN Snapshot pack_snapshot / apply_snapshot Roundtrip")
	var host := RaceWorld.new()
	host.setup_quick_race("toyroom_circuit", 2, 2, 3, false)
	host.set_governor(SimConstants.GovernorLevel.CLUB)

	# Drive 90 ticks + trigger powerups & drop a confetti patch for rich state
	var hk0: KartPhysics.KartState = host.get_kart(0)
	var hk1: KartPhysics.KartState = host.get_kart(1)
	hk0.held_powerup = SimConstants.PowerupType.CONFETTI_SLOW
	hk1.held_powerup = SimConstants.PowerupType.BUBBLE_SHIELD
	host.step({
		0: KartPhysics.KartInput.from_values(0.9, 0.25, true),
		1: KartPhysics.KartInput.from_values(0.8, -0.2, true),
	}, SimConstants.FIXED_DT)
	hk0.held_powerup = SimConstants.PowerupType.TURBO_STAR
	for _i: int in range(60):
		host.step({
			0: KartPhysics.KartInput.from_values(0.9, 0.15),
			1: KartPhysics.KartInput.from_values(0.85, -0.10),
		}, SimConstants.FIXED_DT)
	host.powerups.item_pads[0].active = false

	var snap: PackedByteArray = host.pack_snapshot()
	_expect(
		snap.size() > 80 and snap.size() < 160,
		"4-kart LAN snapshot is compact (%d bytes, fits tiny single UDP packet)" % snap.size()
	)

	var client := RaceWorld.new()
	client.setup_free_drive("backyard_oval", 1)
	var ok: bool = client.apply_snapshot(snap)
	_expect(
		ok
		and client.track.track_id == "toyroom_circuit"
		and client.sim_tick == host.sim_tick
		and client.governor_index == host.governor_index
		and client.race_state == host.race_state
		and client.karts.size() == 4,
		"apply_snapshot switches track and restores tick, state, governor, and 4 karts"
	)

	var all_karts_match: bool = true
	var max_pos_err: float = 0.0
	for i: int in range(4):
		var a: KartPhysics.KartState = host.karts[i]
		var b: KartPhysics.KartState = client.karts[i]
		var perr: float = a.pos.distance_to(b.pos)
		max_pos_err = maxf(max_pos_err, perr)
		if (
			perr > 0.02
			or absf(a.yaw - b.yaw) > 0.002
			or absf(a.speed - b.speed) > 0.02
			or a.lap != b.lap
			or a.checkpoints_cleared != b.checkpoints_cleared
			or a.rank != b.rank
			or a.held_powerup != b.held_powerup
			or absf(a.bubble_timer - b.bubble_timer) > 0.11
		):
			all_karts_match = false

	_expect(
		all_karts_match
		and not client.powerups.item_pads[0].active
		and client.powerups.confetti_patches.size() == host.powerups.confetti_patches.size(),
		"Snapshot roundtrip preserves all kart kinematics, items, pads, and confetti patches",
		"max_pos_err=%.4f conf=%d" % [max_pos_err, client.powerups.confetti_patches.size()]
	)

	# Corrupt & truncated buffer rejection
	var bad_magic := PackedByteArray([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15])
	var truncated := snap.slice(0, 10)
	_expect(
		not client.apply_snapshot(bad_magic) and not client.apply_snapshot(truncated),
		"apply_snapshot safely rejects invalid magic or truncated buffers"
	)


func _test_round1_sim_regressions() -> void:
	print("\n[13] Round 1 Regressions: Boost Gating, REMOTE Control, Collisions, Progress & Snapshot v2")

	# 1. Boost pads disabled in Tutorial mode, enabled in Racing, and allowed_powerups cleared on setup
	var w_tut := RaceWorld.new()
	w_tut.setup_tutorial("backyard_oval")
	w_tut.set_governor(SimConstants.GovernorLevel.TURTLE)
	var bpad0: TrackData.PadDef = w_tut.track.get_boost_pads()[1]  # south straight pad (-5.55, -9.0)
	var kt: KartPhysics.KartState = w_tut.get_kart(0)
	kt.reset_at(Vector2(-8.0, -9.0), 0.0)
	var max_tut_spd: float = 0.0
	var boost_evs: int = 0
	for _i: int in range(90):
		w_tut.step({0: KartPhysics.KartInput.from_values(0.7, 0.0)}, SimConstants.FIXED_DT)
		max_tut_spd = maxf(max_tut_spd, kt.speed)
		for ev: Dictionary in w_tut.consume_events():
			if String(ev.get("vfx", "")) == "boost_pad":
				boost_evs += 1
	_expect(
		not w_tut.powerups.boost_pads_enabled
		and kt.boost_pad_timer == 0.0
		and boost_evs == 0
		and max_tut_spd <= SimConstants.governor_max_speed(SimConstants.GovernorLevel.TURTLE) + 0.05
		and kt.pos.x > bpad0.pos.x,
		"Tutorial mode disables boost chevron pads (R1-QA-02 / R1-CC-04)",
		"enabled=%s timer=%.2f evs=%d max_spd=%.2f x=%.2f" % [
			str(w_tut.powerups.boost_pads_enabled), kt.boost_pad_timer, boost_evs, max_tut_spd, kt.pos.x
		]
	)

	w_tut.powerups.set_allowed_powerups([SimConstants.PowerupType.TURBO_STAR, SimConstants.PowerupType.BUBBLE_SHIELD])
	w_tut.setup_quick_race("backyard_oval", 1, 1, 3, false)
	_expect(
		w_tut.powerups.allowed_powerups.is_empty() and w_tut.powerups.boost_pads_enabled,
		"setup_race / setup_from_track clears allowed_powerups and enables boost pads (R1-QA-11 / R1-CC-16)"
	)

	# 2. SimConstants.is_player_controlled() & ControlType.REMOTE inclusion
	_expect(
		SimConstants.is_player_controlled(SimConstants.ControlType.HUMAN)
		and SimConstants.is_player_controlled(SimConstants.ControlType.REMOTE)
		and not SimConstants.is_player_controlled(SimConstants.ControlType.AI),
		"SimConstants.is_player_controlled() returns true for HUMAN and REMOTE, false for AI"
	)

	var w_lan := RaceWorld.new()
	w_lan.setup_race("backyard_oval", [
		{"name": "Host", "control_type": SimConstants.ControlType.HUMAN, "palette_index": 0},
		{"name": "RemoteKid", "control_type": SimConstants.ControlType.REMOTE, "palette_index": 1},
		{"name": "Pip", "control_type": SimConstants.ControlType.AI, "palette_index": 2},
	], SimConstants.RaceState.RACING, 1)
	var host_k: KartPhysics.KartState = w_lan.get_kart(0)
	var rem_k: KartPhysics.KartState = w_lan.get_kart(1)
	var ai_k: KartPhysics.KartState = w_lan.get_kart(2)
	host_k.finished = true
	host_k.finish_time = 10.0
	w_lan.step({}, SimConstants.FIXED_DT)
	var still_racing_while_remote_active: bool = (w_lan.race_state == SimConstants.RaceState.RACING)
	rem_k.finished = true
	rem_k.finish_time = 12.0
	w_lan.step({}, SimConstants.FIXED_DT)
	var finished_after_remote_done: bool = (w_lan.race_state == SimConstants.RaceState.FINISHED)
	_expect(
		still_racing_while_remote_active and finished_after_remote_done,
		"RaceWorld waits for ControlType.REMOTE karts before finishing (R1-QA-03 / R1-CC-02)"
	)

	# Family Catch-Up and AI rubber-banding include REMOTE players
	w_lan.setup_race("sunny_park", [
		{"name": "Host", "control_type": SimConstants.ControlType.HUMAN, "palette_index": 0},
		{"name": "RemoteKid", "control_type": SimConstants.ControlType.REMOTE, "palette_index": 1},
		{"name": "Pip", "control_type": SimConstants.ControlType.AI, "palette_index": 2},
	], SimConstants.RaceState.RACING, 3)
	w_lan.set_family_catchup(true)
	host_k = w_lan.get_kart(0)
	rem_k = w_lan.get_kart(1)
	ai_k = w_lan.get_kart(2)
	var ai_drv: AIDriver = w_lan.get_ai_driver(2)
	host_k.lap = 2
	host_k.checkpoints_cleared = 1
	host_k.pos = w_lan.track.sample_at_progress(0.25).pos
	host_k.track_s = w_lan.track.sample_at_progress(0.25).s
	host_k.total_race_progress = 1.25
	var s_rem: TrackData.SplineSample = w_lan.track.sample_at_progress(0.02)
	rem_k.lap = 1
	rem_k.checkpoints_cleared = 0
	rem_k.pos = s_rem.pos
	rem_k.yaw = atan2(s_rem.tangent.y, s_rem.tangent.x)
	rem_k.track_s = s_rem.s
	rem_k.total_race_progress = 0.02
	rem_k.speed = 7.4
	for _i: int in range(60):
		rem_k.pos = s_rem.pos
		rem_k.yaw = atan2(s_rem.tangent.y, s_rem.tangent.x)
		w_lan.step({1: KartPhysics.KartInput.from_values(1.0, 0.0)}, SimConstants.FIXED_DT)
	var expected_cu: float = SimConstants.governor_max_speed(w_lan.governor_index) * SimConstants.FAMILY_CATCHUP_MULT
	rem_k.total_race_progress = 0.10
	host_k.total_race_progress = 1.50
	ai_k.total_race_progress = 0.10 + (18.0 / w_lan.track.total_length)
	var rb_vs_remote: float = ai_drv.compute_rubberband_scale(ai_k, w_lan.karts, w_lan.track)
	_expect(
		absf(rem_k.speed - expected_cu) < 0.08 and absf(rb_vs_remote - 0.80) < 0.001,
		"Family Catch-Up and AI rubber-banding include REMOTE players",
		"rem_spd=%.3f expected=%.3f rb=%.3f" % [rem_k.speed, expected_cu, rb_vs_remote]
	)

	# 3. Post-bump soft-border clamp, 0.25 s bump SFX cooldown, and bump-across-checkpoint
	var w_col := RaceWorld.new()
	w_col.setup_quick_race("backyard_oval", 2, 0, 3, false)
	var c0: KartPhysics.KartState = w_col.get_kart(0)
	var c1: KartPhysics.KartState = w_col.get_kart(1)
	# Squeeze c0 right against south outer foam border (y = -9.0 - 3.25 = -12.25) with c1
	c0.reset_at(Vector2(2.0, -11.55), 0.0)
	c1.reset_at(Vector2(2.0, -10.55), 0.0)
	c1.bubble_timer = 5.0
	var max_wall_pen: float = 0.0
	var bump_sfx_count: int = 0
	for _i: int in range(60):
		c1.pos = c0.pos + Vector2(0.0, 0.90)  # Keep pressing c0 toward south wall
		w_col.step({
			0: KartPhysics.KartInput.from_values(0.0, 0.0),
			1: KartPhysics.KartInput.from_values(0.0, 0.0),
		}, SimConstants.FIXED_DT)
		var p_wall: TrackData.ProjectionResult = w_col.track.project_point(c0.pos)
		max_wall_pen = maxf(max_wall_pen, p_wall.corridor_sdf + SimConstants.KART_RADIUS)
		for ev: Dictionary in w_col.consume_events():
			if String(ev["kind"]) == "bumper_boing" or String(ev["kind"]) == "bubble_pop":
				bump_sfx_count += 1
	_expect(
		max_wall_pen <= 0.005 and bump_sfx_count <= 5,
		"Kart-vs-kart bumps near wall stay clamped inside corridor and throttle SFX (R1-QA-09 / R1-CC-05)",
		"max_pen=%.4f sfx_in_1s=%d" % [max_wall_pen, bump_sfx_count]
	)

	# Bump across checkpoint must count cleanly on the exact tick
	var w_cpb := RaceWorld.new()
	w_cpb.setup_quick_race("backyard_oval", 2, 0, 3, false)
	var cp0: TrackData.CheckpointDef = w_cpb.track.get_checkpoints()[0]
	var kb0: KartPhysics.KartState = w_cpb.get_kart(0)
	var kb1: KartPhysics.KartState = w_cpb.get_kart(1)
	var cp_yaw: float = atan2(cp0.forward.y, cp0.forward.x)
	kb0.reset_at(cp0.center - cp0.forward * 0.06, cp_yaw, cp0.s - 0.06)
	kb1.reset_at(cp0.center - cp0.forward * 0.55, cp_yaw, cp0.s - 0.55)
	w_cpb.step({}, SimConstants.FIXED_DT)
	_expect(
		kb0.checkpoints_cleared == 1,
		"Kart bumped forward across checkpoint gate still registers checkpoint (R1-CC-05)",
		"cp=%d" % kb0.checkpoints_cleared
	)

	# 4. Anti-pinning gated on active throttle & disabled in Lesson 5 garage bay
	var w_gar := RaceWorld.new()
	w_gar.setup_tutorial("backyard_oval")
	w_gar.set_garage_bay_open(true)
	var bay: Dictionary = w_gar.track.get_garage_bay()
	var bay_c: Vector2 = bay["center"]
	var kg: KartPhysics.KartState = w_gar.get_kart(0)
	# Touch south back wall of garage bay nose-first while coasting & with light throttle
	kg.reset_at(Vector2(bay_c.x, bay_c.y - 0.85), -PI * 0.5)
	kg.speed = 0.55
	var yaw_before_gar: float = kg.yaw
	for _i: int in range(10):
		KartPhysics.step_kart(kg, KartPhysics.KartInput.from_values(0.0, 0.0), w_gar.track, 0, 1.0, SimConstants.FIXED_DT)
	var yaw_shift_coast: float = absf(wrapf(kg.yaw - yaw_before_gar, -PI, PI))
	var max_spd_coast: float = absf(kg.speed)
	kg.reset_at(Vector2(bay_c.x, bay_c.y - 0.85), -PI * 0.5)
	kg.speed = 0.55
	KartPhysics.step_kart(kg, KartPhysics.KartInput.from_values(0.35, 0.0), w_gar.track, 0, 1.0, SimConstants.FIXED_DT)
	var yaw_shift_gar: float = absf(wrapf(kg.yaw - yaw_before_gar, -PI, PI))
	_expect(
		yaw_shift_coast < 0.02 and max_spd_coast < 0.6 and yaw_shift_gar < 0.02 and absf(kg.speed) < 0.8,
		"Soft-border anti-pinning does not twist/kick coasting or parking karts in garage bay (R1-QA-14 / R1-CC-06)",
		"dyaw_coast=%.3f spd_coast=%.2f dyaw_gar=%.3f spd_gar=%.2f" % [yaw_shift_coast, max_spd_coast, yaw_shift_gar, kg.speed]
	)

	# 5. Figure-8 curved start grid ranking & checkpoint-anchored progress anti-inflation
	var w_f8 := RaceWorld.new()
	w_f8.setup_quick_race("backyard_figure8", 4, 0, 3, true)
	var grid_ranks_ok: bool = (
		w_f8.get_kart(0).rank == 1
		and w_f8.get_kart(1).rank == 2
		and w_f8.get_kart(2).rank == 3
		and w_f8.get_kart(3).rank == 4
	)
	_expect(
		grid_ranks_ok,
		"Figure-8 start grid ranks Slot 0..3 strictly as 1st..4th (R1-QA-18)",
		"ranks=%d,%d,%d,%d" % [w_f8.get_kart(0).rank, w_f8.get_kart(1).rank, w_f8.get_kart(2).rank, w_f8.get_kart(3).rank]
	)

	# Wrong branch at Figure-8 crossover (p snaps to 0.725 with CP=0) never promotes to 1st
	var kf0: KartPhysics.KartState = w_f8.get_kart(0)
	var kf1: KartPhysics.KartState = w_f8.get_kart(1)
	kf0.checkpoints_cleared = 0
	kf0.track_progress = 0.725
	kf0.total_race_progress = w_f8._compute_total_progress(kf0)
	kf1.checkpoints_cleared = 0
	kf1.track_progress = 0.15
	kf1.total_race_progress = w_f8._compute_total_progress(kf1)
	_expect(
		kf0.total_race_progress < 0.0 and kf0.total_race_progress < kf1.total_race_progress,
		"Figure-8 wrong branch (p=0.725, CP=0) cannot jump ahead of forward racer (R1-QA-08)",
		"wrong=%.3f legal=%.3f" % [kf0.total_race_progress, kf1.total_race_progress]
	)

	# Reverse from start grid (p=0.74, CP=0) and reverse past Start/Finish after CP 1 (p=0.98, CP=1)
	var w_rev := RaceWorld.new()
	w_rev.setup_quick_race("backyard_oval", 2, 0, 3, false)
	var kr0: KartPhysics.KartState = w_rev.get_kart(0)
	kr0.checkpoints_cleared = 0
	kr0.track_progress = 0.74
	var rev_grid_prog: float = w_rev._compute_total_progress(kr0)
	kr0.checkpoints_cleared = 1
	kr0.track_progress = 0.98
	var rev_after_cp1_prog: float = w_rev._compute_total_progress(kr0)
	_expect(
		rev_grid_prog < 0.0 and absf(rev_after_cp1_prog - 0.25) < 0.001,
		"Reversing from grid or past Start/Finish after CP 1 never inflates race progress (R1-CC-16)",
		"rev_grid=%.3f rev_cp1=%.3f" % [rev_grid_prog, rev_after_cp1_prog]
	)

	# 6. Snapshot v2 timers/epoch/magnet_target_id roundtrip & atomic pre-mutation rejection
	var w_s_host := RaceWorld.new()
	w_s_host.setup_quick_race("backyard_oval", 2, 0, 3, false)
	w_s_host.match_epoch = 7
	w_s_host.sim_tick = 321
	var sh0: KartPhysics.KartState = w_s_host.get_kart(0)
	var sh1: KartPhysics.KartState = w_s_host.get_kart(1)
	sh0.lap_timer = 12.34
	sh0.best_lap_time = 23.45
	sh0.finish_time = 45.67
	sh0.finished = true
	sh1.magnet_timer = 2.5
	sh1.magnet_target_id = 0
	var v2_snap: PackedByteArray = w_s_host.pack_snapshot()

	var w_s_cli := RaceWorld.new()
	w_s_cli.setup_free_drive("sunny_park", 1)
	var applied_v2: bool = w_s_cli.apply_snapshot(v2_snap)
	var sc0: KartPhysics.KartState = w_s_cli.get_kart(0)
	var sc1: KartPhysics.KartState = w_s_cli.get_kart(1)
	_expect(
		applied_v2
		and w_s_cli.match_epoch == 7
		and absf(sc0.lap_timer - 12.34) < 0.02
		and absf(sc0.best_lap_time - 23.45) < 0.02
		and absf(sc0.finish_time - 45.67) < 0.02
		and sc1.magnet_target_id == 0,
		"Snapshot v2 preserves match_epoch, lap_timer, best_lap_time, finish_time & magnet_target_id (R1-CC-07)",
		"ok=%s ep=%d lap=%.2f best=%.2f fin=%.2f mag=%d" % [
			str(applied_v2), w_s_cli.match_epoch, sc0.lap_timer, sc0.best_lap_time, sc0.finish_time, sc1.magnet_target_id
		]
	)

	# Malformed packets MUST fail WITHOUT mutating sim_tick, karts.size(), or race_state!
	var saved_tick: int = w_s_cli.sim_tick
	var saved_karts: int = w_s_cli.karts.size()
	var saved_track: String = w_s_cli.track.track_id

	# (a) Zero-kart snapshot (kart_count = 0)
	var zero_sp := StreamPeerBuffer.new()
	zero_sp.big_endian = false
	zero_sp.put_u16(SimConstants.SNAPSHOT_MAGIC)
	zero_sp.put_u8(SimConstants.SNAPSHOT_VERSION)
	zero_sp.put_u8(7)
	zero_sp.put_u32(999)
	zero_sp.put_u8(1)
	zero_sp.put_u8(1)
	zero_sp.put_u8(0)
	zero_sp.put_u16(0)
	zero_sp.put_u16(0)
	zero_sp.put_u8(0)  # kart_count = 0 (INVALID)
	zero_sp.put_u8(0)
	zero_sp.put_u16(0)
	zero_sp.put_u8(0)
	var rej_zero: bool = not w_s_cli.apply_snapshot(zero_sp.data_array)

	# (b) Truncated confetti tail (declares conf_count = 10 with 0 payload bytes, sim_tick = 999)
	var trunc_conf: PackedByteArray = v2_snap.duplicate()
	trunc_conf[4] = 0xE7  # Change sim_tick low byte to detect partial mutation
	trunc_conf[trunc_conf.size() - 1] = 10  # conf_count = 10 without 50 bytes
	var rej_trunc_conf: bool = not w_s_cli.apply_snapshot(trunc_conf)

	# (c) Duplicate kart_id (both karts have kart_id = 0)
	var dup_id: PackedByteArray = v2_snap.duplicate()
	dup_id[SimConstants.SNAPSHOT_HEADER_BYTES + SimConstants.SNAPSHOT_KART_BYTES] = 0
	var rej_dup_id: bool = not w_s_cli.apply_snapshot(dup_id)

	# (d) Trailing garbage byte
	var extra_byte: PackedByteArray = v2_snap.duplicate()
	extra_byte.append(0xFF)
	var rej_extra: bool = not w_s_cli.apply_snapshot(extra_byte)

	_expect(
		rej_zero and rej_trunc_conf and rej_dup_id and rej_extra
		and w_s_cli.sim_tick == saved_tick
		and w_s_cli.karts.size() == saved_karts
		and w_s_cli.track.track_id == saved_track,
		"apply_snapshot validates all bounds/IDs/length atomically without mutating state (R1-QA-04 / R1-CC-07)",
		"zero=%s trunc=%s dup=%s extra=%s tick=%d karts=%d" % [
			str(rej_zero), str(rej_trunc_conf), str(rej_dup_id), str(rej_extra), w_s_cli.sim_tick, w_s_cli.karts.size()
		]
	)


func _test_round2_sim_regressions() -> void:
	print("\n[14] Round 2 Regressions: True Spline-Span Progress Weighting (R2-CC-10)")

	var w_f8 := RaceWorld.new()
	w_f8.setup_quick_race("backyard_figure8", 1, 1, 3, false)
	var k_h: KartPhysics.KartState = w_f8.get_kart(0)
	var k_ai: KartPhysics.KartState = w_f8.get_kart(1)
	var ai_drv: AIDriver = w_f8.get_ai_driver(1)
	var f8_len: float = w_f8.track.total_length

	# Figure-8 checkpoints sit at [0.24, 0.36, 0.48, 0.72, 0.84, 0.0]:
	#   Long crossover segment (CP=3): prev_p=0.48, span=0.24
	#   Short apex segment (CP=4):     prev_p=0.72, span=0.12
	#   Final segment (CP=5):          prev_p=0.84, span=0.16
	k_h.lap = 1
	k_h.checkpoints_cleared = 3
	k_h.track_progress = 0.50
	var p_cross_a: float = w_f8._compute_total_progress(k_h)
	k_h.track_progress = 0.70
	var p_cross_b: float = w_f8._compute_total_progress(k_h)
	var cross_gap_m: float = (p_cross_b - p_cross_a) * f8_len
	var expected_cross_gap_m: float = 0.20 * f8_len

	k_h.checkpoints_cleared = 4
	k_h.track_progress = 0.74
	var p_apex_a: float = w_f8._compute_total_progress(k_h)
	k_h.track_progress = 0.82
	var p_apex_b: float = w_f8._compute_total_progress(k_h)
	var apex_gap_m: float = (p_apex_b - p_apex_a) * f8_len
	var expected_apex_gap_m: float = 0.08 * f8_len

	k_h.checkpoints_cleared = 5
	k_h.track_progress = 0.92
	var p_final: float = w_f8._compute_total_progress(k_h)

	_expect(
		absf(p_cross_a - 0.50) < 0.001
		and absf(p_cross_b - 0.70) < 0.001
		and absf(cross_gap_m - expected_cross_gap_m) < 0.05
		and absf(p_apex_a - 0.74) < 0.001
		and absf(p_apex_b - 0.82) < 0.001
		and absf(apex_gap_m - expected_apex_gap_m) < 0.05
		and absf(p_final - 0.92) < 0.001,
		"Figure-8 _compute_total_progress() weights unequal CP segments by true spline span (R2-CC-10)",
		"cross=(%.4f,%.4f gap=%.2f/%.2fm) apex=(%.4f,%.4f gap=%.2f/%.2fm) final=%.4f" % [
			p_cross_a, p_cross_b, cross_gap_m, expected_cross_gap_m,
			p_apex_a, p_apex_b, apex_gap_m, expected_apex_gap_m, p_final
		]
	)

	# Verify AI rubber-banding sees accurate 15 m gap on Figure-8's long crossover segment
	var delta_15m: float = 15.0 / f8_len
	k_h.lap = 1
	k_h.checkpoints_cleared = 3
	k_h.track_progress = 0.50
	k_h.total_race_progress = w_f8._compute_total_progress(k_h)
	k_ai.lap = 1
	k_ai.checkpoints_cleared = 3
	k_ai.track_progress = 0.50 + delta_15m
	k_ai.total_race_progress = w_f8._compute_total_progress(k_ai)
	var rb_cross_15m: float = ai_drv.compute_rubberband_scale(k_ai, w_f8.karts, w_f8.track)
	_expect(
		absf(rb_cross_15m - SimConstants.AI_RUBBERBAND_MIN) < 0.005,
		"Figure-8 AI rubber-banding reaches exact 0.80 at 15 m lead on long crossover segment",
		"rb=%.4f lead_m=%.2f" % [rb_cross_15m, (k_ai.total_race_progress - k_h.total_race_progress) * f8_len]
	)

	# Verify strict monotonicity across a complete Figure-8 lap (Lap 1 -> Lap 2) with zero drops
	var cp_bounds: Array[float] = [0.24, 0.36, 0.48, 0.72, 0.84, 1.00]
	var prev_prog: float = -1.0
	var monotonic_drops: int = 0
	for seg_idx: int in range(cp_bounds.size()):
		var seg_start: float = 0.0 if seg_idx == 0 else cp_bounds[seg_idx - 1]
		var seg_end: float = cp_bounds[seg_idx]
		for step_i: int in range(10):
			k_h.lap = 1
			k_h.checkpoints_cleared = seg_idx
			k_h.track_progress = lerpf(seg_start, seg_end - 0.002, float(step_i) / 9.0)
			var cur_prog: float = w_f8._compute_total_progress(k_h)
			if cur_prog < prev_prog - 0.00001:
				monotonic_drops += 1
			prev_prog = cur_prog
	k_h.lap = 2
	k_h.checkpoints_cleared = 0
	k_h.track_progress = 0.005
	var lap2_prog: float = w_f8._compute_total_progress(k_h)
	if lap2_prog <= prev_prog:
		monotonic_drops += 1
	_expect(
		monotonic_drops == 0 and lap2_prog > 1.0,
		"Figure-8 spline-weighted progress is strictly monotonic across all 6 segments and Lap 2 crossing",
		"drops=%d prev=%.4f lap2=%.4f" % [monotonic_drops, prev_prog, lap2_prog]
	)


func _test_super_kid_boost_handicap() -> void:
	print("\n[15] Super Kid Boost multiplayer handicap (boosted speed/accel + confetti immunity + rival ease)")
	var w := RaceWorld.new()
	w.setup_quick_race("backyard_oval", 2, 0, 3, false)
	w.set_governor(SimConstants.GovernorLevel.CRUISER)
	w.set_kid_boost_kart(0)

	# Give both players identical full throttle and confetti slow timer; P0 must clear confetti & outrun P1 decisively
	w.get_kart(0).confetti_slow_timer = 1.5
	w.get_kart(1).confetti_slow_timer = 0.0
	for _i: int in range(90):
		w.step({
			0: KartPhysics.KartInput.from_values(1.0, 0.0),
			1: KartPhysics.KartInput.from_values(1.0, 0.0),
		}, SimConstants.FIXED_DT)

	var spd0: float = w.get_kart(0).speed
	var spd1: float = w.get_kart(1).speed
	_expect(
		w.get_kart(0).confetti_slow_timer == 0.0
		and spd0 > spd1 * 1.65,
		"Super Kid Boost makes chosen player dramatically faster (~1.8x) and immune to confetti slow",
		"spd0=%.2f spd1=%.2f ratio=%.2f" % [spd0, spd1, spd0 / maxf(spd1, 0.01)]
	)


func _test_gold_coins_and_big_wheels() -> void:
	print("\n[16] Gold Coins & Big Wheels / Mega Wheels progression (human-only pickups)")
	var w := RaceWorld.new()
	w.setup_quick_race("backyard_oval", 1, 1, 3, false)
	var kh: KartPhysics.KartState = w.get_kart(0)
	var kai: KartPhysics.KartState = w.get_kart(1)

	_expect(
		w.powerups.coins_enabled and w.powerups.gold_coins.size() == SimConstants.COIN_COUNT_PER_TRACK,
		"Race spawns 18 spinning gold coins around the track",
		"count=%d" % w.powerups.gold_coins.size()
	)

	# AI driving right over a coin must NOT steal it from human players
	var c0_pos: Vector2 = w.powerups.gold_coins[0].pos
	kai.pos = c0_pos
	w.powerups.step(w.karts, w.track, SimConstants.FIXED_DT, 1, w.events)
	_expect(
		kai.coins == 0 and w.powerups.gold_coins[0].active,
		"AI rivals do not steal gold coins from human players"
	)

	# Human collects 5 coins -> Big Wheels unlocked! Collects 10 -> Mega Wheels unlocked!
	var unlocked_t1: bool = false
	var unlocked_t2: bool = false
	var scale_at_5: float = 1.0
	for i: int in range(10):
		kh.pos = w.powerups.gold_coins[i].pos
		var evs: Array[Dictionary] = []
		w.powerups.step(w.karts, w.track, SimConstants.FIXED_DT, i + 2, evs)
		if i == 4:
			scale_at_5 = kh.wheel_scale
		for ev: Dictionary in evs:
			if String(ev.get("vfx", "")) == "big_wheels_unlock":
				var tier: int = int((ev.get("extra", {}) as Dictionary).get("tier", 0))
				if tier == 1:
					unlocked_t1 = true
				elif tier == 2:
					unlocked_t2 = true

	_expect(
		kh.coins == 10
		and unlocked_t1
		and unlocked_t2
		and scale_at_5 >= 1.65
		and kh.wheel_scale >= 2.15
		and kh.get_speed_multiplier() >= SimConstants.MEGA_WHEELS_SPEED_MULT - 0.001,
		"Collecting 5 gold coins unlocks Big Wheels (~1.68x) and 10 unlocks Mega Wheels (~2.20x + speed boost)",
		"coins=%d t1=%s t2=%s s5=%.2f s10=%.2f mult=%.2f" % [
			kh.coins, str(unlocked_t1), str(unlocked_t2), scale_at_5, kh.wheel_scale, kh.get_speed_multiplier()
		]
	)
