package superkidskarts

import "core:fmt"
import "core:math"
import rl "vendor:raylib"

// 5-stage T12 signal conditioning configuration (docs/GAME_DESIGN.md Section 2)
// raw_axis -> calibrate(min, centre, max) -> invert -> deadzone_rescale -> expo_curve -> dual_rate_cap
Axis_Calib :: struct {
	min_val:    f32,
	centre_val: f32,
	max_val:    f32,
	invert:     bool,
	deadzone:   f32, // 0.0..0.20 (default 0.06 = 6%)
	expo:       f32, // 0.0..0.80 (default 0.30 = 30%)
}

Input_Source :: enum {
	Keyboard,
	Raylib_Gamepad,
	Linux_Joydev,
	Virtual_T12,
}

@(rodata)
INPUT_SOURCE_NAMES := [Input_Source]string{
	.Keyboard       = "KBD",
	.Raylib_Gamepad = "GAMEPAD",
	.Linux_Joydev   = "T12 HID",
	.Virtual_T12    = "T12 SIM",
}

// Matches Linux kernel `struct js_event` from /usr/include/linux/joystick.h
JS_EVENT_BUTTON :: u8(0x01)
JS_EVENT_AXIS   :: u8(0x02)
JS_EVENT_INIT   :: u8(0x80)

Js_Event :: struct {
	time:   u32,
	value:  i16,
	type:   u8,
	number: u8,
}
#assert(size_of(Js_Event) == 8)

Linux_Joydev :: struct {
	fd:           int,
	connected:    bool,
	device_index: int,
	scan_timer:   f32,
	axes:         [16]f32,
	buttons:      [32]bool,
	prev_buttons: [32]bool,
	axis_count:   int,
	last_aux_gov: int,
}

Input_State :: struct {
	throttle_calib: Axis_Calib,
	steer_calib:    Axis_Calib,
	joydev:         Linux_Joydev,
	source:         Input_Source,
	device_name:    string,

	// Latest frame outputs
	throttle:       f32, // Conditioned [-1, 1] stick signal (HUD & longitudinal drive)
	steer:          f32, // Conditioned [-1, 1] stick signal (HUD & Ackermann steering)
	throttle_capped: f32, // Stage-5 dual-rate capped throttle output (governor scaled)
	raw_throttle:   f32,
	raw_steer:      f32,

	// One-shot actions
	cycle_cam:      bool,
	reset_kart:     bool,
	cycle_gov:      bool,
	set_gov:        Maybe(Governor_Stop),
}

default_t12_throttle_calib :: proc() -> Axis_Calib {
	return Axis_Calib{
		min_val    = -1.0,
		centre_val = 0.0,
		max_val    = 1.0,
		invert     = true, // Standard HID Y-axis is -1 up, +1 down -> invert so up = +1 forward
		deadzone   = 0.06,
		expo       = 0.30,
	}
}

default_t12_steer_calib :: proc() -> Axis_Calib {
	return Axis_Calib{
		min_val    = -1.0,
		centre_val = 0.0,
		max_val    = 1.0,
		invert     = false,
		deadzone   = 0.06,
		expo       = 0.30,
	}
}

// Convert EdgeTX / OpenTX 988..2012 us PWM pulse width to raw [-1.0, +1.0].
t12_pwm_to_raw :: proc(pwm_us: f32) -> f32 {
	return math.clamp((pwm_us - 1500.0) / 512.0, -1.0, 1.0)
}

// Convert Linux joydev signed 16-bit axis sample to raw [-1.0, +1.0].
t12_i16_to_raw :: proc(val: i16) -> f32 {
	if val < 0 {
		return math.clamp(f32(val) / 32768.0, -1.0, 0.0)
	}
	return math.clamp(f32(val) / 32767.0, 0.0, 1.0)
}

// Stage 1: Asymmetric calibration normalisation [min, centre] -> [-1, 0], [centre, max] -> [0, +1].
calibrate_axis :: proc(raw, min_val, centre_val, max_val: f32) -> f32 {
	if raw >= centre_val {
		span := max_val - centre_val
		if span < 1e-4 {
			return 0.0
		}
		return math.clamp((raw - centre_val) / span, 0.0, 1.0)
	}
	span := centre_val - min_val
	if span < 1e-4 {
		return 0.0
	}
	return math.clamp((raw - centre_val) / span, -1.0, 0.0)
}

// Stage 3: Smooth deadzone rescale with zero step jump at |x| == dz.
apply_deadzone :: proc(x, dz: f32) -> f32 {
	d := math.clamp(dz, 0.0, 0.95)
	ax := math.abs(x)
	if ax <= d {
		return 0.0
	}
	scaled := (ax - d) / (1.0 - d)
	return x < 0 ? -scaled : scaled
}

// Stage 4: RC cubic expo curve: y = (1 - expo) * x + expo * x^3.
apply_expo :: proc(x, expo: f32) -> f32 {
	e := math.clamp(expo, 0.0, 0.95)
	return (1.0 - e) * x + e * x * x * x
}

// Complete 5-stage T12 signal conditioning pipeline.
condition_axis :: proc(raw: f32, cal: Axis_Calib, dual_rate: f32 = 1.0) -> f32 {
	// Stage 1: Calibration normalisation
	v := calibrate_axis(raw, cal.min_val, cal.centre_val, cal.max_val)
	// Stage 2: Channel inversion
	if cal.invert {
		v = -v
	}
	// Stage 3: Smooth deadzone rescale
	v = apply_deadzone(v, cal.deadzone)
	// Stage 4: RC expo curve
	v = apply_expo(v, cal.expo)
	// Stage 5: Dual-rate / speed governor cap
	return math.clamp(v * dual_rate, -1.0, 1.0)
}

init_input :: proc() -> Input_State {
	inp := Input_State{
		throttle_calib = default_t12_throttle_calib(),
		steer_calib    = default_t12_steer_calib(),
		source         = .Keyboard,
		device_name    = "Keyboard",
	}
	inp.joydev.fd = -1
	inp.joydev.last_aux_gov = -1
	return inp
}

shutdown_input :: proc(inp: ^Input_State) {
	shutdown_linux_joydev(&inp.joydev)
}

// Feed synthetic virtual T12 axes through the exact 5-stage pipeline (for smoke-test & test harness).
apply_virtual_t12_input :: proc(inp: ^Input_State, raw_throttle, raw_steer: f32, gov: Governor_Stop) {
	inp.source = .Virtual_T12
	inp.device_name = "Virtual T12"
	inp.raw_throttle = raw_throttle
	inp.raw_steer = raw_steer
	// Note: smoke driver passes intuitive +up throttle, so pass un-inverted into pipeline with same dz/expo
	cal_t := inp.throttle_calib
	cal_t.invert = false
	inp.throttle = condition_axis(raw_throttle, cal_t, 1.0)
	inp.steer = condition_axis(raw_steer, inp.steer_calib, 1.0)
	inp.throttle_capped = condition_axis(raw_throttle, cal_t, GOVERNOR_SPECS[gov].ratio)
	inp.cycle_cam = false
	inp.reset_kart = false
	inp.cycle_gov = false
	inp.set_gov = nil
}

poll_live_input :: proc(inp: ^Input_State, gov: Governor_Stop, dt: f32) {
	inp.cycle_cam = false
	inp.reset_kart = false
	inp.cycle_gov = false
	inp.set_gov = nil

	// 1. Keyboard actions
	if rl.IsKeyPressed(.C) { inp.cycle_cam = true }
	if rl.IsKeyPressed(.R) { inp.reset_kart = true }
	if rl.IsKeyPressed(.G) { inp.cycle_gov = true }
	if rl.IsKeyPressed(.ONE)   { inp.set_gov = .Turtle_25 }
	if rl.IsKeyPressed(.TWO)   { inp.set_gov = .Cruiser_45 }
	if rl.IsKeyPressed(.THREE) { inp.set_gov = .Club_70 }
	if rl.IsKeyPressed(.FOUR)  { inp.set_gov = .Turbo_100 }

	kbd_t: f32 = 0.0
	if rl.IsKeyDown(.W) || rl.IsKeyDown(.UP)    { kbd_t += 1.0 }
	if rl.IsKeyDown(.S) || rl.IsKeyDown(.DOWN)  { kbd_t -= 1.0 }

	kbd_s: f32 = 0.0
	if rl.IsKeyDown(.D) || rl.IsKeyDown(.RIGHT) { kbd_s += 1.0 }
	if rl.IsKeyDown(.A) || rl.IsKeyDown(.LEFT)  { kbd_s -= 1.0 }

	// 2. Native Raylib Gamepad (GLFW joystick / evdev / XInput / IOKit)
	has_pad := false
	raw_t: f32 = 0.0
	raw_s: f32 = 0.0

	if rl.IsGamepadAvailable(0) {
		has_pad = true
		inp.source = .Raylib_Gamepad
		name_c := rl.GetGamepadName(0)
		inp.device_name = string(name_c) if name_c != nil else "USB Gamepad"

		// Twin-stick RC mapping: Left Y = throttle, Right X = steer (fallback Left X if 2-axis)
		raw_t = rl.GetGamepadAxisMovement(0, .LEFT_Y)
		axis_count := int(rl.GetGamepadAxisCount(0))
		if axis_count >= 3 {
			rx := rl.GetGamepadAxisMovement(0, .RIGHT_X)
			lx := rl.GetGamepadAxisMovement(0, .LEFT_X)
			raw_s = rx if math.abs(rx) >= math.abs(lx) else lx
		} else {
			raw_s = rl.GetGamepadAxisMovement(0, .LEFT_X)
		}

		if rl.IsGamepadButtonPressed(0, .RIGHT_FACE_UP)   { inp.cycle_cam = true }
		if rl.IsGamepadButtonPressed(0, .RIGHT_TRIGGER_1) { inp.cycle_gov = true }
		if rl.IsGamepadButtonPressed(0, .MIDDLE_LEFT)     { inp.reset_kart = true }
	} else {
		// 3. Direct Linux /dev/input/js* fallback (catches unmapped EdgeTX/OpenTX T12 transmitters)
		poll_linux_joydev(&inp.joydev, dt)
		if inp.joydev.connected {
			has_pad = true
			inp.source = .Linux_Joydev
			inp.device_name = fmt.tprintf("/dev/input/js%d", inp.joydev.device_index)
			// Mode 2 twin-stick: Axis 1 (left Y) throttle, Axis 2 or 0 steering
			raw_t = inp.joydev.axes[1]
			if inp.joydev.axis_count >= 3 {
				rx := inp.joydev.axes[2]
				lx := inp.joydev.axes[0]
				raw_s = rx if math.abs(rx) >= math.abs(lx) else lx
			} else {
				raw_s = inp.joydev.axes[0]
			}
			// T12 Ch5 3-pos switch -> Speed Governor (low/med/high)
			if inp.joydev.axis_count >= 5 {
				aux := inp.joydev.axes[4]
				tier := 1
				if aux < -0.5 { tier = 0 } else if aux > 0.5 { tier = 2 }
				if inp.joydev.last_aux_gov >= 0 && tier != inp.joydev.last_aux_gov {
					switch tier {
					case 0: inp.set_gov = .Turtle_25
					case 1: inp.set_gov = .Cruiser_45
					case 2: inp.set_gov = .Club_70
					}
				}
				inp.joydev.last_aux_gov = tier
			}
			if inp.joydev.buttons[0] && !inp.joydev.prev_buttons[0] { inp.cycle_cam = true }
			if inp.joydev.buttons[1] && !inp.joydev.prev_buttons[1] { inp.reset_kart = true }
		}
	}

	// Combine analog HID (via 5-stage T12 pipeline) with keyboard override
	if has_pad && math.abs(kbd_t) < 0.01 && math.abs(kbd_s) < 0.01 {
		inp.raw_throttle = raw_t
		inp.raw_steer = raw_s
		inp.throttle = condition_axis(raw_t, inp.throttle_calib, 1.0)
		inp.steer = condition_axis(raw_s, inp.steer_calib, 1.0)
		inp.throttle_capped = condition_axis(raw_t, inp.throttle_calib, GOVERNOR_SPECS[gov].ratio)
	} else {
		if !has_pad {
			inp.source = .Keyboard
			inp.device_name = "Keyboard"
		}
		inp.raw_throttle = kbd_t
		inp.raw_steer = kbd_s
		// Keyboard passes cleanly through neutral/expo (1.0 stays 1.0, 0.0 stays 0.0)
		cal_kbd := Axis_Calib{min_val = -1, centre_val = 0, max_val = 1, invert = false, deadzone = 0.06, expo = 0.30}
		inp.throttle = condition_axis(kbd_t, cal_kbd, 1.0)
		inp.steer = condition_axis(kbd_s, cal_kbd, 1.0)
		inp.throttle_capped = condition_axis(kbd_t, cal_kbd, GOVERNOR_SPECS[gov].ratio)
	}
}
