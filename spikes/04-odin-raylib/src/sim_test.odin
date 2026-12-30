package superkidskarts

import "core:math"
import "core:testing"

@(test)
test_ackermann_orientation_reversal :: proc(t: ^testing.T) {
	cam_fwd := [2]f32{0.0, 1.0} // Stationary south camera looking North (+Y)

	// 1. Heading AWAY (North, heading = 0): steering right (+1) moves kart screen-RIGHT (+X)
	k_away := init_kart({0.0, 0.0}, 0.0)
	k_away.speed = 6.0
	st_away, dot_away := classify_orientation(k_away.heading, cam_fwd)
	testing.expect_value(t, st_away, Orientation_State.Away)
	testing.expect(t, dot_away > 0.99, "Expected dot > 0.99 when facing North")

	for _ in 0 ..< 30 {
		step_kart(&k_away, 0.8, +1.0, .Cruiser_45, SIM_DT)
	}
	testing.expect(t, k_away.pos.x > 0.4, "Steering right while driving AWAY must move kart screen-RIGHT (+X)")
	testing.expect(t, k_away.heading > 0.1, "Steering right while moving forward must increase CW heading")

	// 2. Heading TOWARD (South, heading = pi): steering right (+1) moves kart screen-LEFT (-X)!
	k_toward := init_kart({-18.0, 2.0}, math.PI)
	k_toward.speed = 6.0
	st_toward, dot_toward := classify_orientation(k_toward.heading, cam_fwd)
	testing.expect_value(t, st_toward, Orientation_State.Toward_Flip)
	testing.expect(t, dot_toward < -0.99, "Expected dot < -0.99 when facing South")

	start_x := k_toward.pos.x
	for _ in 0 ..< 25 {
		step_kart(&k_toward, 0.8, +1.0, .Cruiser_45, SIM_DT)
	}
	testing.expect(t, k_toward.pos.x < start_x - 0.3, "Steering right while driving TOWARD must move kart screen-LEFT (-X)")

	// 3. SIDEWAYS classification at East (+pi/2)
	st_side, dot_side := classify_orientation(0.5 * math.PI, cam_fwd)
	testing.expect_value(t, st_side, Orientation_State.Sideways)
	testing.expect(t, math.abs(dot_side) < 0.01, "Expected near-zero dot when facing East")

	// 4. Reverse inverts Ackermann yaw rate sign: omega = (v / L) * tan(delta)
	k_rev := init_kart({0.0, -9.0}, 0.0)
	k_rev.speed = -3.0
	k_rev.steer_angle = 0.4
	step_kart(&k_rev, -0.8, +1.0, .Cruiser_45, SIM_DT)
	testing.expect(t, k_rev.heading < 0.0, "Reversing with right steering must invert yaw direction")
}

@(test)
test_checkpoint_ordering_and_anti_cheat :: proc(t: ^testing.T) {
	// 1. Backing over Start/Finish at launch must NOT increment lap
	k := init_kart({0.5, -9.0}, 0.5 * math.PI)
	k.speed = -3.0
	for _ in 0 ..< 30 {
		step_kart(&k, -1.0, 0.0, .Cruiser_45, SIM_DT)
	}
	testing.expect_value(t, k.lap, 1)
	testing.expect_value(t, k.next_cp, 0)
	testing.expect_value(t, k.laps_completed, 0)

	// 2. Crossing Start/Finish forward without visiting East, North, West must NOT count a lap
	k2 := init_kart({-1.0, -9.0}, 0.5 * math.PI)
	k2.speed = 6.0
	for _ in 0 ..< 30 {
		step_kart(&k2, 1.0, 0.0, .Cruiser_45, SIM_DT)
	}
	testing.expect_value(t, k2.lap, 1)
	testing.expect_value(t, k2.next_cp, 0)

	// 3. Driving full ordered CCW lap via pure-pursuit triggers CP 1 -> 2 -> 3 -> Start/Finish -> Lap 2
	k3 := init_kart({-2.2, -9.0}, 0.5 * math.PI)
	saw_cp1 := false
	saw_cp2 := false
	saw_cp3 := false
	for _ in 0 ..< 60 * 25 {
		thr, str := compute_pure_pursuit_input(&k3, 0.0, 3.6, 0.95)
		step_kart(&k3, thr, str, .Cruiser_45, SIM_DT)
		if k3.next_cp == 1 { saw_cp1 = true }
		if k3.next_cp == 2 { saw_cp2 = true }
		if k3.next_cp == 3 { saw_cp3 = true }
		if k3.laps_completed == 1 { break }
	}
	testing.expect(t, saw_cp1, "Expected CP 1 (East) to trigger")
	testing.expect(t, saw_cp2, "Expected CP 2 (North) to trigger")
	testing.expect(t, saw_cp3, "Expected CP 3 (West) to trigger")
	testing.expect_value(t, k3.laps_completed, 1)
	testing.expect_value(t, k3.lap, 2)
	testing.expect_value(t, k3.next_cp, 0)
	testing.expect(t, k3.last_lap_time > 8.0 && k3.last_lap_time < 25.0, "Expected realistic lap time at 45% cruiser")
}

@(test)
test_soft_border_non_sticking :: proc(t: ^testing.T) {
	// Drive nose-first into outer and inner foam walls at full throttle; kart must bounce & glide, never stick or escape.
	Wall_Case :: struct {
		pos:     [2]f32,
		heading: f32,
	}
	cases := []Wall_Case{
		{{0.0, 10.2}, 0.0},              // Straight North into north outer border
		{{16.0, 0.0}, 0.5 * math.PI},    // Straight East into east outer border
		{{0.0, -7.2}, 0.0},              // Straight North into south inner island border
		{{-16.0, 0.0}, -0.5 * math.PI},  // Straight West into west outer border
	}

	for tc in cases {
		k := init_kart(tc.pos, tc.heading)
		k.speed = 6.0
		for _ in 0 ..< 180 { // 3.0 seconds holding full throttle
			step_kart(&k, 1.0, 0.0, .Cruiser_45, SIM_DT)
			_, d_spine, _ := track_spine_sample(k.pos)
			testing.expect(t, d_spine <= TRACK_OUTER_RADIUS - KART_COLLISION_RADIUS + 0.05, "Kart escaped outer border")
			testing.expect(t, d_spine >= TRACK_INNER_RADIUS + KART_COLLISION_RADIUS - 0.05, "Kart escaped inner border")
		}
		disp := vec2_len(k.pos - tc.pos)
		testing.expect(t, disp > 2.5, "Kart got stuck pinned against foam border")
		testing.expect(t, math.abs(k.speed) > 1.5, "Kart stopped dead against foam border instead of gliding")
	}
}

@(test)
test_t12_signal_conditioning_pipeline :: proc(t: ^testing.T) {
	cal := Axis_Calib{
		min_val    = -0.90,
		centre_val = 0.05,
		max_val    = 0.95,
		invert     = false,
		deadzone   = 0.06,
		expo       = 0.30,
	}

	// Stage 1 + 3: Centre drift (+0.05) and small noise within 6% deadzone must output exact 0.0
	testing.expect_value(t, condition_axis(0.05, cal), f32(0.0))
	testing.expect_value(t, condition_axis(0.05 + 0.05 * 0.90, cal), f32(0.0))

	// Stage 3 continuity: just outside 6% deadzone must be tiny & smooth, zero step jump
	just_out := condition_axis(0.05 + 0.07 * 0.90, cal)
	testing.expect(t, just_out > 0.0 && just_out < 0.02, "Deadzone edge must rescale smoothly without jump")

	// Stage 4: Full deflection maps to exact +/- 1.0 despite asymmetric bounds & 30% expo
	testing.expect(t, math.abs(condition_axis(0.95, cal) - 1.0) < 1e-4, "Max deflection must hit +1.0")
	testing.expect(t, math.abs(condition_axis(-0.90, cal) + 1.0) < 1e-4, "Min deflection must hit -1.0")

	// Exact cubic expo formula at post-deadzone x = 0.5: (1 - 0.3)*0.5 + 0.3*(0.5^3) = 0.35 + 0.0375 = 0.3875
	e_val := apply_expo(0.5, 0.30)
	testing.expect(t, math.abs(e_val - 0.3875) < 1e-5, "30% expo at x=0.5 must equal 0.3875")

	// Stage 2: Channel inversion flips sign cleanly
	cal_inv := default_t12_throttle_calib()
	testing.expect(t, condition_axis(-1.0, cal_inv) > 0.99, "Inverted throttle stick up (-1) must map to +1 forward")
	testing.expect(t, condition_axis(+1.0, cal_inv) < -0.99, "Inverted throttle stick down (+1) must map to -1 brake/rev")

	// Stage 5: Dual-rate / speed governor cap scales output cleanly
	testing.expect(t, math.abs(condition_axis(-1.0, cal_inv, 0.45) - 0.45) < 1e-5, "45% dual-rate must cap at 0.45")

	// EdgeTX PWM 988..2012 us helper
	testing.expect(t, math.abs(t12_pwm_to_raw(1500.0)) < 1e-5, "1500 us PWM must centre at 0.0")
	testing.expect(t, math.abs(t12_pwm_to_raw(2012.0) - 1.0) < 1e-5, "2012 us PWM must map to +1.0")
	testing.expect(t, math.abs(t12_pwm_to_raw(988.0) + 1.0) < 1e-5, "988 us PWM must map to -1.0")
}

@(test)
test_governor_speed_caps :: proc(t: ^testing.T) {
	for gov in Governor_Stop {
		spec := GOVERNOR_SPECS[gov]
		k := init_kart({-8.0, -9.0}, 0.5 * math.PI)
		for _ in 0 ..< 180 {
			// Keep kart on straight while checking longitudinal cap
			k.pos = {-8.0, -9.0}
			step_kart(&k, 1.0, 0.0, gov, SIM_DT)
		}
		testing.expect(t, math.abs(k.speed - spec.max_fwd) < 0.05, "Forward top speed must match governor stop")

		// Check reverse cap = 50% of forward cap
		k_rev := init_kart({0.0, -9.0}, 0.5 * math.PI)
		for _ in 0 ..< 180 {
			k_rev.pos = {0.0, -9.0}
			step_kart(&k_rev, -1.0, 0.0, gov, SIM_DT)
		}
		testing.expect(t, math.abs(k_rev.speed + 0.50 * spec.max_fwd) < 0.05, "Reverse top speed must be 50% of governor stop")
	}
}
