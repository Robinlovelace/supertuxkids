package superkidskarts

import "core:fmt"
import "core:math"
import "core:os"
import rl "vendor:raylib"

Hud_Assets :: struct {
	font:        rl.Font,
	custom_font: bool,
}

init_hud :: proc() -> Hud_Assets {
	// Prefer crisp system sans-serif TTF if available on Linux; cleanly fall back to Raylib default font.
	font_candidates := []string{
		"/usr/share/fonts/truetype/freefont/FreeSansBold.ttf",
		"/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
	}
	for path in font_candidates {
		if os.exists(path) {
			cpath := fmt.ctprintf("%s", path)
			f := rl.LoadFontEx(cpath, 36, nil, 0)
			if f.texture.id != 0 {
				rl.SetTextureFilter(f.texture, .BILINEAR)
				return Hud_Assets{font = f, custom_font = true}
			}
		}
	}
	return Hud_Assets{font = rl.GetFontDefault(), custom_font = false}
}

unload_hud :: proc(h: ^Hud_Assets) {
	if h.custom_font {
		rl.UnloadFont(h.font)
		h.custom_font = false
	}
}

draw_ui_text :: proc(h: ^Hud_Assets, text: cstring, x, y, size: f32, col: rl.Color) {
	spacing: f32 = 1.0 if h.custom_font else 2.0
	rl.DrawTextEx(h.font, text, {x, y}, size, spacing, col)
}

measure_ui_text :: proc(h: ^Hud_Assets, text: cstring, size: f32) -> rl.Vector2 {
	spacing: f32 = 1.0 if h.custom_font else 2.0
	return rl.MeasureTextEx(h.font, text, size, spacing)
}

draw_panel :: proc(rect: rl.Rectangle, bg, border: rl.Color) {
	rl.DrawRectangleRounded(rect, 0.16, 8, bg)
	rl.DrawRectangleRoundedLinesEx(rect, 0.16, 8, 2.0, border)
}

format_lap_time :: proc(secs: f32) -> cstring {
	total_ms := int(max(0.0, secs) * 1000.0)
	mins := total_ms / 60000
	rem_s := (total_ms % 60000) / 1000
	centis := (total_ms % 1000) / 10
	return fmt.ctprintf("%02d:%02d.%02d", mins, rem_s, centis)
}

draw_hud :: proc(h: ^Hud_Assets, w: ^World, inp: ^Input_State, fps_display, frame_ms_display: f32) {
	sw := f32(rl.GetScreenWidth())
	sh := f32(rl.GetScreenHeight())

	panel_bg := rl.Color{16, 23, 35, 214}
	panel_border := rl.Color{92, 118, 152, 180}
	text_main := rl.Color{244, 248, 255, 255}
	text_dim := rl.Color{168, 186, 208, 255}

	// =========================================================================
	// TOP-LEFT: Title, Camera Mode, Speed Governor Pill
	// =========================================================================
	left_rect := rl.Rectangle{16, 14, 344, 78}
	draw_panel(left_rect, panel_bg, panel_border)

	draw_ui_text(h, "SUPERKIDSKARTS  |  ODIN + RAYLIB", 28, 21, 16, {126, 214, 255, 255})

	cam_txt := fmt.ctprintf("CAM: %s [C]", CAMERA_MODE_NAMES[w.camera_mode])
	draw_ui_text(h, cam_txt, 28, 42, 17, text_main)

	spec := GOVERNOR_SPECS[w.governor]
	gov_col: rl.Color
	switch w.governor {
	case .Turtle_25:  gov_col = {76, 212, 134, 255}
	case .Cruiser_45: gov_col = {74, 194, 252, 255}
	case .Club_70:    gov_col = {255, 188, 56, 255}
	case .Turbo_100:  gov_col = {252, 86, 86, 255}
	}
	gov_txt := fmt.ctprintf("GOV: %d%% %s [1-4/G]", spec.percent, spec.name)
	draw_ui_text(h, gov_txt, 28, 64, 17, gov_col)

	// =========================================================================
	// TOP-CENTRE: Orientation Status Badge (AWAY / SIDEWAYS / TOWARD - FLIP!)
	// =========================================================================
	orient_txt: cstring
	orient_sub: cstring
	orient_bg: rl.Color
	orient_border: rl.Color
	orient_fg: rl.Color

	switch w.orient_state {
	case .Away:
		orient_txt = "AWAY"
		orient_sub = "Normal steering (car-right = screen-right)"
		orient_bg = {20, 96, 56, 232}
		orient_border = {88, 234, 148, 255}
		orient_fg = {244, 255, 248, 255}
	case .Sideways:
		orient_txt = "SIDEWAYS"
		orient_sub = "Follow car Blue (L) / Orange (R) arcs"
		orient_bg = {24, 62, 108, 232}
		orient_border = {104, 190, 255, 255}
		orient_fg = {242, 248, 255, 255}
	case .Toward_Flip:
		pulse := 0.5 + 0.5 * math.sin(w.sim_time * 9.0)
		orient_txt = "TOWARD - FLIP!"
		orient_sub = "Coming at you! Steer by car Blue/Orange!"
		orient_bg = {224, u8(92 + 34 * pulse), 22, 242}
		orient_border = {255, 232, 118, 255}
		orient_fg = {255, 255, 255, 255}
	}

	badge_w: f32 = 342
	badge_rect := rl.Rectangle{(sw - badge_w) * 0.5, 14, badge_w, 66}
	draw_panel(badge_rect, orient_bg, orient_border)

	main_sz := measure_ui_text(h, orient_txt, 26)
	draw_ui_text(h, orient_txt, badge_rect.x + (badge_rect.width - main_sz.x) * 0.5, badge_rect.y + 8, 26, orient_fg)
	sub_sz := measure_ui_text(h, orient_sub, 14)
	draw_ui_text(h, orient_sub, badge_rect.x + (badge_rect.width - sub_sz.x) * 0.5, badge_rect.y + 42, 14, {245, 248, 255, 235})

	// =========================================================================
	// TOP-RIGHT: Lap, Checkpoint Progress, Lap Timer, Live FPS / Frame Time
	// =========================================================================
	right_rect := rl.Rectangle{sw - 348, 14, 332, 78}
	draw_panel(right_rect, panel_bg, panel_border)

	lap_txt := fmt.ctprintf("LAP %d   |   CP %d/4", w.player.lap, w.player.next_cp)
	draw_ui_text(h, lap_txt, right_rect.x + 14, 21, 20, {255, 224, 96, 255})

	time_txt := fmt.ctprintf("TIME %s", format_lap_time(w.player.lap_timer))
	if w.player.best_lap_time > 0.0 {
		time_txt = fmt.ctprintf("TIME %s  BEST %s", format_lap_time(w.player.lap_timer), format_lap_time(w.player.best_lap_time))
	}
	draw_ui_text(h, time_txt, right_rect.x + 14, 46, 16, text_main)

	perf_txt := fmt.ctprintf("%.0f FPS (%.2f ms)  |  %s", fps_display, frame_ms_display, INPUT_SOURCE_NAMES[inp.source])
	draw_ui_text(h, perf_txt, right_rect.x + 14, 67, 15, text_dim)

	// =========================================================================
	// BOTTOM-LEFT: T12 Left Stick Gimbal Visualiser (Throttle / Brake)
	// =========================================================================
	gimbal_w: f32 = 176
	gimbal_h: f32 = 152
	left_gimbal := rl.Rectangle{16, sh - gimbal_h - 14, gimbal_w, gimbal_h}
	draw_panel(left_gimbal, panel_bg, panel_border)

	draw_ui_text(h, "THROTTLE (L-STICK)", left_gimbal.x + 14, left_gimbal.y + 8, 14, text_dim)

	well_l := rl.Rectangle{left_gimbal.x + 22, left_gimbal.y + 30, gimbal_w - 44, gimbal_h - 52}
	rl.DrawRectangleRounded(well_l, 0.14, 6, {24, 32, 46, 240})

	// Upper green forward zone + lower amber brake/reverse zone
	half_h := well_l.height * 0.5
	rl.DrawRectangleRec({well_l.x + 4, well_l.y + 4, well_l.width - 8, half_h - 5}, {44, 178, 96, 56})
	rl.DrawRectangleRec({well_l.x + 4, well_l.y + half_h + 1, well_l.width - 8, half_h - 5}, {236, 142, 34, 56})

	// Crosshair & neutral bar
	cx_l := well_l.x + well_l.width * 0.5
	cy_l := well_l.y + well_l.height * 0.5
	rl.DrawLineEx({well_l.x + 8, cy_l}, {well_l.x + well_l.width - 8, cy_l}, 2.0, {160, 180, 204, 140})
	rl.DrawLineEx({cx_l, well_l.y + 6}, {cx_l, well_l.y + well_l.height - 6}, 1.5, {120, 142, 168, 90})
	rl.DrawRectangleRoundedLinesEx(well_l, 0.14, 6, 1.5, {104, 134, 170, 180})

	draw_ui_text(h, "FWD", well_l.x + 8, well_l.y + 6, 12, {118, 240, 162, 230})
	draw_ui_text(h, "REV", well_l.x + 8, well_l.y + well_l.height - 17, 12, {252, 182, 92, 230})

	// Live throttle puck
	dot_y := cy_l - inp.throttle * (half_h - 12.0)
	rl.DrawCircleV({cx_l, dot_y}, 11.0, {66, 224, 255, 90})
	rl.DrawCircleV({cx_l, dot_y}, 7.5, {245, 252, 255, 255})
	rl.DrawCircleLinesV({cx_l, dot_y}, 7.5, {56, 212, 255, 255})

	t_pct := fmt.ctprintf("THR %+.0f%%", inp.throttle * 100.0)
	draw_ui_text(h, t_pct, left_gimbal.x + 48, left_gimbal.y + gimbal_h - 19, 14, text_main)

	// =========================================================================
	// BOTTOM-RIGHT: T12 Right Stick Gimbal Visualiser (Car-Relative Blue L / Orange R)
	// =========================================================================
	right_gimbal := rl.Rectangle{sw - gimbal_w - 16, sh - gimbal_h - 14, gimbal_w, gimbal_h}
	draw_panel(right_gimbal, panel_bg, panel_border)

	draw_ui_text(h, "STEER (R-STICK)", right_gimbal.x + 26, right_gimbal.y + 8, 14, text_dim)

	well_r := rl.Rectangle{right_gimbal.x + 22, right_gimbal.y + 30, gimbal_w - 44, gimbal_h - 52}
	rl.DrawRectangleRounded(well_r, 0.14, 6, {24, 32, 46, 240})

	// Blue left-half tint & Orange right-half tint matching car ground arcs
	half_w := well_r.width * 0.5
	rl.DrawRectangleRec({well_r.x + 4, well_r.y + 4, half_w - 5, well_r.height - 8}, {38, 146, 255, 118})
	rl.DrawRectangleRec({well_r.x + half_w + 1, well_r.y + 4, half_w - 5, well_r.height - 8}, {255, 136, 24, 118})

	cx_r := well_r.x + well_r.width * 0.5
	cy_r := well_r.y + well_r.height * 0.5
	rl.DrawLineEx({cx_r, well_r.y + 8}, {cx_r, well_r.y + well_r.height - 8}, 2.0, {180, 198, 220, 160})
	rl.DrawLineEx({well_r.x + 6, cy_r}, {well_r.x + well_r.width - 6, cy_r}, 1.5, {120, 142, 168, 90})
	rl.DrawRectangleRoundedLinesEx(well_r, 0.14, 6, 1.5, {104, 134, 170, 180})

	draw_ui_text(h, "L", well_r.x + 9, well_r.y + 8, 16, {122, 198, 255, 255})
	draw_ui_text(h, "R", well_r.x + well_r.width - 19, well_r.y + 8, 16, {255, 190, 108, 255})

	// Live steering puck
	dot_x := cx_r + inp.steer * (half_w - 12.0)
	puck_halo := rl.Color{72, 170, 255, 110} if inp.steer < -0.05 else (rl.Color{255, 152, 48, 110} if inp.steer > 0.05 else rl.Color{200, 232, 255, 90})
	rl.DrawCircleV({dot_x, cy_r}, 11.5, puck_halo)
	rl.DrawCircleV({dot_x, cy_r}, 7.5, {245, 252, 255, 255})
	rl.DrawCircleLinesV({dot_x, cy_r}, 7.5, {255, 255, 255, 255})

	s_pct := fmt.ctprintf("STR %+.0f%%", inp.steer * 100.0)
	draw_ui_text(h, s_pct, right_gimbal.x + 50, right_gimbal.y + gimbal_h - 19, 14, text_main)

	// =========================================================================
	// BOTTOM-CENTRE: Speed Readout (u/s), Governor Bar, Key Hints
	// =========================================================================
	bot_w: f32 = 436
	bot_h: f32 = 66
	bot_rect := rl.Rectangle{(sw - bot_w) * 0.5, sh - bot_h - 14, bot_w, bot_h}
	draw_panel(bot_rect, panel_bg, panel_border)

	speed_txt := fmt.ctprintf("%5.1f u/s", math.abs(w.player.speed))
	draw_ui_text(h, speed_txt, bot_rect.x + 16, bot_rect.y + 10, 24, text_main)

	// Speed bar scaled against active governor max speed
	bar_x := bot_rect.x + 144
	bar_y := bot_rect.y + 14
	bar_w := bot_rect.width - 160
	bar_h: f32 = 16
	rl.DrawRectangleRounded({bar_x, bar_y, bar_w, bar_h}, 0.4, 6, {34, 44, 60, 255})
	fill_ratio := math.clamp(math.abs(w.player.speed) / max(spec.max_fwd, 0.1), 0.0, 1.0)
	if fill_ratio > 0.01 {
		rl.DrawRectangleRounded({bar_x, bar_y, bar_w * fill_ratio, bar_h}, 0.4, 6, gov_col)
	}
	cap_txt := fmt.ctprintf("MAX %.1f", spec.max_fwd)
	draw_ui_text(h, cap_txt, bar_x + bar_w - 66, bar_y + 1, 13, {245, 250, 255, 230})

	hint_txt: cstring = "WASD/Arrows: Drive   |   1-4/G: Speed   |   C: Cam   |   R: Reset"
	draw_ui_text(h, hint_txt, bot_rect.x + 18, bot_rect.y + 42, 13, text_dim)
}
