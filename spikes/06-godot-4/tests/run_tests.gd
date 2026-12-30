extends SceneTree

## Automated headless CLI verification suite for SuperKidsKarts Spike 6 (Godot 4.8)
## Run with:
##   $GODOT_BIN --headless --path spikes/06-godot-4 --script res://tests/run_tests.gd

const KartSimScript = preload("res://scripts/kart_sim.gd")
const RcInputScript = preload("res://scripts/rc_input.gd")

var passed: int = 0
var failed: int = 0


func _init() -> void:
	print("=== SuperKidsKarts Spike 6 (Godot 4.8) Headless Unit Test Suite ===")
	_test_ackermann_orientation_reversal()
	_test_speed_governors()
	_test_checkpoint_anticheat_order()
	_test_soft_border_non_sticking()
	_test_t12_signal_conditioning_pipeline()
	_test_orientation_classification()
	_test_full_deterministic_lap()

	print("=== Summary: %d passed, %d failed ===" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _expect(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  [PASS] %s" % label)
	else:
		failed += 1
		print("  [FAIL] %s %s" % [label, ("(" + detail + ")") if detail != "" else ""])


func _test_ackermann_orientation_reversal() -> void:
	print("\n[1] Ackermann steering & orientation reversal")
	var sim_away := KartSimScript.new()
	# Place kart on north-bound heading (yaw = +PI/2 = AWAY from south camera)
	sim_away.player.pos = Vector2(18.0, -2.0)
	sim_away.player.yaw = PI * 0.5
	sim_away.player.speed = 6.0
	var x0_away: float = sim_away.player.pos.x
	for _i: int in range(25):
		sim_away.step_kart(sim_away.player, 0.8, 1.0, 7.5, 10.5, KartSimScript.FIXED_DT)
	_expect(
		sim_away.player.pos.x > x0_away + 0.15,
		"Driving AWAY (+Y) + steer RIGHT moves screen-RIGHT (+X)",
		"x0=%.3f x1=%.3f" % [x0_away, sim_away.player.pos.x]
	)

	var sim_toward := KartSimScript.new()
	# Place kart on south-bound heading (yaw = -PI/2 = TOWARD south camera)
	sim_toward.player.pos = Vector2(-18.0, 2.0)
	sim_toward.player.yaw = -PI * 0.5
	sim_toward.player.speed = 6.0
	var x0_toward: float = sim_toward.player.pos.x
	for _i: int in range(25):
		sim_toward.step_kart(sim_toward.player, 0.8, 1.0, 7.5, 10.5, KartSimScript.FIXED_DT)
	_expect(
		sim_toward.player.pos.x < x0_toward - 0.15,
		"Driving TOWARD (-Y) + steer RIGHT moves screen-LEFT (-X)",
		"x0=%.3f x1=%.3f" % [x0_toward, sim_toward.player.pos.x]
	)

	# Verify exact single-step Ackermann yaw rate omega = -(v / L) * tan(delta)
	var sim_eq := KartSimScript.new()
	sim_eq.player.pos = Vector2(0.0, -9.0)
	sim_eq.player.yaw = 0.0
	sim_eq.player.speed = 5.0
	sim_eq.player.steer_angle = 0.25
	var dt: float = KartSimScript.FIXED_DT
	var expected_omega: float = -(5.0 / KartSimScript.WHEELBASE) * tan(0.25)
	# Hold steer_angle constant by passing matching target ratio
	var delta_eff: float = KartSimScript.MAX_STEER_RAD / (1.0 + KartSimScript.SPEED_STEER_FACTOR * 25.0)
	sim_eq.step_kart(sim_eq.player, 0.0, 0.25 / delta_eff, 7.5, 10.5, dt)
	# Speed drops slightly under drag brake over 1 tick, so verify within 1 tick tolerance
	var v_after: float = 5.0 - KartSimScript.DRAG_BRAKE * dt
	var exact_omega: float = -(v_after / KartSimScript.WHEELBASE) * tan(0.25)
	_expect(
		absf(sim_eq.player.yaw - exact_omega * dt) < 0.0005 and expected_omega < 0.0,
		"Ackermann yaw rate matches omega = -(v / L) * tan(delta)",
		"yaw=%.6f expected=%.6f" % [sim_eq.player.yaw, exact_omega * dt]
	)

	# Reverse yaw inversion check: reversing while steering right swings nose counter-clockwise (+yaw)
	var sim_rev := KartSimScript.new()
	sim_rev.player.pos = Vector2(0.0, -9.0)
	sim_rev.player.yaw = PI * 0.5
	sim_rev.player.speed = -2.5
	sim_rev.player.steer_angle = 0.35
	var yaw0: float = sim_rev.player.yaw
	sim_rev.step_kart(sim_rev.player, -0.8, 1.0, 7.5, 10.5, dt)
	_expect(
		sim_rev.player.yaw > yaw0,
		"Reversing (v < 0) with car-right steer inverts yaw direction (+omega)",
		"yaw0=%.4f yaw1=%.4f" % [yaw0, sim_rev.player.yaw]
	)


func _test_speed_governors() -> void:
	print("\n[2] Progressive speed governor stops (25 / 45 / 70 / 100%)")
	var sim := KartSimScript.new()
	_expect(sim.get_governor_pct() == 45, "Default launch governor is 45% (Backyard Cruiser)")

	var expected_caps: Array[float] = [4.5, 7.5, 11.5, 15.5]
	for idx: int in range(4):
		sim.reset()
		sim.set_governor(idx)
		for _i: int in range(180):
			# Keep kart centred on the south straight so longitudinal top speed is measured cleanly
			sim.player.pos = Vector2(0.0, -9.0)
			sim.step_kart(sim.player, 1.0, 0.0, sim.get_max_forward_speed(), sim.get_forward_accel(), KartSimScript.FIXED_DT)
		_expect(
			absf(sim.player.speed - expected_caps[idx]) < 0.05,
			"Governor %d%% caps forward speed at %.1f u/s" % [sim.get_governor_pct(), expected_caps[idx]],
			"got=%.3f" % sim.player.speed
		)
		# Also verify reverse speed cap = 50% of forward cap
		sim.reset()
		sim.set_governor(idx)
		for _i: int in range(180):
			sim.player.pos = Vector2(0.0, -9.0)
			sim.step_kart(sim.player, -1.0, 0.0, sim.get_max_forward_speed(), sim.get_forward_accel(), KartSimScript.FIXED_DT)
		_expect(
			absf(sim.player.speed - (-expected_caps[idx] * 0.5)) < 0.05,
			"Governor %d%% caps reverse speed at -%.2f u/s" % [sim.get_governor_pct(), expected_caps[idx] * 0.5],
			"got=%.3f" % sim.player.speed
		)


func _test_checkpoint_anticheat_order() -> void:
	print("\n[3] Ordered anti-cheat checkpoints (East -> North -> West -> South)")
	var sim := KartSimScript.new()
	sim.reset()

	# Attempt 1: Cross South start/finish line forward without clearing East/North/West
	sim.player.pos = Vector2(-0.5, -9.0)
	sim._update_checkpoints(sim.player, Vector2(-0.5, -9.0), Vector2(0.5, -9.0))
	_expect(sim.player.lap == 1 and sim.player.checkpoints_cleared == 0, "Crossing Start/Finish early does NOT increment lap")

	# Attempt 2: Back up over Start/Finish line
	sim._update_checkpoints(sim.player, Vector2(0.5, -9.0), Vector2(-0.5, -9.0))
	_expect(sim.player.lap == 1 and sim.player.checkpoints_cleared == 0, "Backing over Start/Finish does NOT increment lap")

	# Attempt 3: Try skipping CP1 (East) and crossing CP2 (North) directly
	sim._update_checkpoints(sim.player, Vector2(0.5, 9.0), Vector2(-0.5, 9.0))
	_expect(sim.player.checkpoints_cleared == 0, "Skipping CP1 to CP2 is rejected")

	# Valid ordered sequence: CP1 East -> CP2 North -> CP3 West -> CP4 South Start/Finish
	sim.player.lap_timer = 12.34
	sim._update_checkpoints(sim.player, Vector2(18.0, -0.4), Vector2(18.0, 0.4))
	_expect(sim.player.checkpoints_cleared == 1, "Crossing CP1 East advances to CP 1/4")

	sim._update_checkpoints(sim.player, Vector2(0.4, 9.0), Vector2(-0.4, 9.0))
	_expect(sim.player.checkpoints_cleared == 2, "Crossing CP2 North advances to CP 2/4")

	sim._update_checkpoints(sim.player, Vector2(-18.0, 0.4), Vector2(-18.0, -0.4))
	_expect(sim.player.checkpoints_cleared == 3, "Crossing CP3 West advances to CP 3/4")

	# Reversing across Start/Finish even with CP 3/4 must NOT count a lap
	sim._update_checkpoints(sim.player, Vector2(0.4, -9.0), Vector2(-0.4, -9.0))
	_expect(sim.player.lap == 1 and sim.player.checkpoints_cleared == 3, "Backing across Start/Finish at CP 3/4 does NOT count lap")

	# Forward crossing across Start/Finish completes lap cleanly
	sim._update_checkpoints(sim.player, Vector2(-0.4, -9.0), Vector2(0.4, -9.0))
	_expect(
		sim.player.lap == 2 and sim.player.checkpoints_cleared == 0 and absf(sim.player.last_lap_time - 12.34) < 0.01,
		"Forward Start/Finish crossing at CP 3/4 completes Lap 1 and records lap time",
		"lap=%d cp=%d last=%.2f" % [sim.player.lap, sim.player.checkpoints_cleared, sim.player.last_lap_time]
	)


func _test_soft_border_non_sticking() -> void:
	print("\n[4] Soft bouncy foam borders (zero wall sticking)")
	# Case A: Drive perpendicular straight into outer south rail holding full throttle
	var sim := KartSimScript.new()
	sim.player.pos = Vector2(0.0, -10.5)
	sim.player.yaw = -PI * 0.5  # Straight into south outer wall (y = -12.25)
	sim.player.speed = 6.5

	var start_x: float = sim.player.pos.x
	var max_penetration_err: float = 0.0
	for _i: int in range(150):
		sim.step_kart(sim.player, 1.0, 0.0, 7.5, 10.5, KartSimScript.FIXED_DT)
		var sp: Vector2 = KartSimScript.spine_point(sim.player.pos)
		var r: float = sim.player.pos.distance_to(sp)
		max_penetration_err = maxf(max_penetration_err, r - (KartSimScript.OUTER_BORDER_R - KartSimScript.KART_RADIUS))

	var lateral_travel: float = absf(sim.player.pos.x - start_x)
	_expect(
		max_penetration_err < 0.001,
		"Kart stays cleanly inside outer foam border corridor",
		"max_err=%.5f" % max_penetration_err
	)
	_expect(
		sim.player.wall_hits >= 1 and lateral_travel > 2.0 and absf(sim.player.speed) > 1.5,
		"Perpendicular full-throttle outer-wall impact rebounds & glides without sticking",
		"hits=%d travel=%.2f speed=%.2f" % [sim.player.wall_hits, lateral_travel, sim.player.speed]
	)

	# Case B: Drive straight into inner infield rail holding full throttle
	var sim_in := KartSimScript.new()
	sim_in.player.pos = Vector2(0.0, -7.2)
	sim_in.player.yaw = PI * 0.5  # Straight north into inner rail (y = -5.75)
	sim_in.player.speed = 6.5
	var start_x_in: float = sim_in.player.pos.x
	var min_r: float = 999.0
	for _i: int in range(150):
		sim_in.step_kart(sim_in.player, 1.0, 0.0, 7.5, 10.5, KartSimScript.FIXED_DT)
		var sp_in: Vector2 = KartSimScript.spine_point(sim_in.player.pos)
		min_r = minf(min_r, sim_in.player.pos.distance_to(sp_in))

	_expect(
		min_r >= (KartSimScript.INNER_BORDER_R + KartSimScript.KART_RADIUS) - 0.001,
		"Kart stays cleanly outside inner infield foam rail",
		"min_r=%.4f" % min_r
	)
	_expect(
		absf(sim_in.player.pos.x - start_x_in) > 2.0 and absf(sim_in.player.speed) > 1.5,
		"Perpendicular full-throttle inner-wall impact aligns & glides cleanly",
		"travel=%.2f speed=%.2f" % [absf(sim_in.player.pos.x - start_x_in), sim_in.player.speed]
	)


func _test_t12_signal_conditioning_pipeline() -> void:
	print("\n[5] T12 5-stage USB HID signal conditioning pipeline")
	# Deadzone 6%: inside [-0.06, +0.06] outputs exact 0.0
	var dz_in: float = RcInputScript.condition_axis(0.059, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	var dz_neg: float = RcInputScript.condition_axis(-0.06, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	_expect(dz_in == 0.0 and dz_neg == 0.0, "6% deadzone zeroes micro-drift inside +/-0.06")

	# Smooth deadzone edge: just outside 0.06 produces tiny value (no step jump)
	var dz_edge: float = RcInputScript.condition_axis(0.065, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	_expect(dz_edge > 0.0 and dz_edge < 0.01, "Deadzone edge rescales smoothly without jump", "got=%.6f" % dz_edge)

	# 30% cubic expo exact check at x_after_dz = 0.5 -> (0.7*0.5 + 0.3*0.125) = 0.3875
	var raw_half: float = 0.06 + 0.5 * (1.0 - 0.06)  # 0.53 maps to exact 0.5 after 6% deadzone
	var expo_half: float = RcInputScript.condition_axis(raw_half, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	_expect(
		absf(expo_half - 0.3875) < 0.0001,
		"30% RC expo softens mid-stick response (0.5 -> 0.3875)",
		"got=%.6f" % expo_half
	)

	# Full deflection preserves 100% lock regardless of expo
	var full_out: float = RcInputScript.condition_axis(1.0, -1.0, 0.0, 1.0, false, 0.06, 0.30, 1.0)
	_expect(absf(full_out - 1.0) < 0.0001, "Full deflection preserves 100% steering lock")

	# Asymmetric T12 trim calibration + inversion + 70% dual-rate cap
	# Raw range [-0.92, +0.96] with centre drift +0.04; raw = +0.96 -> norm = +1.0 -> inv = -1.0 -> dr 0.7 -> -0.7
	var trim_inv: float = RcInputScript.condition_axis(0.96, -0.92, 0.04, 0.96, true, 0.06, 0.30, 0.70)
	_expect(
		absf(trim_inv - (-0.70)) < 0.0001,
		"Asymmetric calibration + invert + dual-rate cap maps accurately",
		"got=%.6f" % trim_inv
	)


func _test_orientation_classification() -> void:
	print("\n[6] Orientation badge classification relative to south camera (+Y)")
	var away := KartSimScript.classify_orientation(Vector2(0.0, 1.0))
	var sideways := KartSimScript.classify_orientation(Vector2(1.0, 0.0))
	var toward := KartSimScript.classify_orientation(Vector2(0.0, -1.0))
	_expect(
		away == KartSimScript.OrientationState.AWAY
		and sideways == KartSimScript.OrientationState.SIDEWAYS
		and toward == KartSimScript.OrientationState.TOWARD_FLIP,
		"Orientation thresholds classify AWAY (+Y), SIDEWAYS (+/-X), and TOWARD - FLIP! (-Y)"
	)


func _test_full_deterministic_lap() -> void:
	print("\n[7] Deterministic full-lap closed-loop simulation")
	var sim := KartSimScript.new()
	sim.set_governor(2)  # 70% Club Racer (11.5 u/s)
	var saw_toward: bool = false
	var saw_away: bool = false

	# Run up to 15 seconds (900 ticks at 60 Hz)
	for _tick: int in range(900):
		var lane_r: float = KartSimScript.TURN_RADIUS + 0.7
		var s_now: float = KartSimScript.oval_progress_of(sim.player.pos, lane_r)
		var target: Vector2 = KartSimScript.oval_point_at_progress(s_now + 3.8, lane_r)
		var to_t: Vector2 = target - sim.player.pos
		var yaw_err: float = wrapf(atan2(to_t.y, to_t.x) - sim.player.yaw, -PI, PI)
		var steer_in: float = clampf(-yaw_err * 1.65, -1.0, 1.0)
		var throt_in: float = 0.92 if absf(yaw_err) < 0.6 else 0.65
		sim.step(throt_in, steer_in, KartSimScript.FIXED_DT)

		var o := KartSimScript.classify_orientation(sim.player.forward_2d())
		if o == KartSimScript.OrientationState.TOWARD_FLIP:
			saw_toward = true
		elif o == KartSimScript.OrientationState.AWAY:
			saw_away = true

	_expect(
		sim.player.lap >= 2 and sim.player.best_lap_time > 5.0 and saw_toward and saw_away,
		"Closed-loop oval run completes a valid lap and visits both AWAY and TOWARD - FLIP!",
		"lap=%d best=%.2fs away=%s toward=%s" % [sim.player.lap, sim.player.best_lap_time, str(saw_away), str(saw_toward)]
	)
