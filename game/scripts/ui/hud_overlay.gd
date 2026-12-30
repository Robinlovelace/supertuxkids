class_name HudOverlay
extends CanvasLayer

## Frosted-glass RC Trainer HUD & Android Multi-Touch Twin-Stick Overlay.
##
## Built 100% procedurally in static-typed GDScript (zero .tscn or font assets).
## Scales cleanly across 1280x720 desktop and Android phone/tablet landscape
## aspect ratios via Godot Control anchors (`canvas_items` / `expand`).
##
## Features:
## - Top-Left glass card: Mode/Track title, Position badge, Lap, visual emerald
##   Checkpoint dots (CP x/N), Lap Timer & Best Lap.
## - Top-Centre Orientation Status Pill: AWAY (emerald/teal), SIDEWAYS (amber),
##   TOWARD - FLIP! (FOLLOW CAR COLOURS) (bold pulsing red/orange), plus
##   debounced WRONG WAY! TURN AROUND warning pill below.
## - Top-Right glass card: Speed (u/s), 4-dot Speed Governor indicator
##   (25% Turtle / 45% Cruiser / 70% Club / 100% Turbo), Camera badge,
##   Input source badge, live FPS/ms, plus touch tap targets.
## - Bottom-Left & Bottom-Right custom-drawn T12 Dual-Stick Gimbal Visualisers
##   with raw-vs-conditioned feedback, pulsing golden tutorial ghost target ring
##   with directional chevron, and independent per-finger Android multi-touch.
## - Bottom-Centre Tutorial Prompt Banner (lesson title, prompt, progress bar,
##   vector star counter), 1P Held Power-Up Card, or 2-4P Shared-Screen Cards.
## - Centred animated 3 - 2 - 1 - GO! countdown overlay.

signal touch_powerup_pressed()
signal touch_governor_pressed()
signal touch_camera_pressed()
signal touch_pause_pressed()

const PANEL_BG := Color(0.08, 0.11, 0.16, 0.84)
const PANEL_BORDER := Color(0.54, 0.66, 0.82, 0.34)
const TEXT_PRIMARY := Color(0.95, 0.97, 1.0)
const TEXT_MUTED := Color(0.68, 0.77, 0.88)
const COLOR_EMERALD := Color(0.18, 0.84, 0.52)
const COLOR_TEAL := Color(0.14, 0.76, 0.78)
const COLOR_AMBER := Color(0.98, 0.68, 0.16)
const COLOR_RED := Color(0.94, 0.24, 0.18)
const COLOR_GOLD := Color(1.0, 0.82, 0.22)
const COLOR_CYAN := Color(0.24, 0.86, 0.98)


# ==============================================================================
# CUSTOM VECTOR WIDGETS (ZERO EXTERNAL IMAGES OR EMOJI GLYPHS)
# ==============================================================================

class StarRowWidget:
	extends Control
	var total_stars: int = 3
	var earned_stars: int = 0
	var star_radius: float = 10.0
	var star_spacing: float = 24.0

	func _init(p_total: int = 3, p_radius: float = 10.0, p_spacing: float = 24.0) -> void:
		total_stars = maxi(p_total, 1)
		star_radius = p_radius
		star_spacing = p_spacing
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_refresh_min_size()

	func _refresh_min_size() -> void:
		var w: float = float(total_stars - 1) * star_spacing + star_radius * 2.4
		var h: float = star_radius * 2.4
		custom_minimum_size = Vector2(w, h)

	func set_stars(p_earned: int, p_total: int = 3) -> void:
		var new_total: int = maxi(p_total, 1)
		var new_earned: int = clampi(p_earned, 0, new_total)
		if new_total != total_stars or new_earned != earned_stars:
			total_stars = new_total
			earned_stars = new_earned
			_refresh_min_size()
			queue_redraw()

	func _draw() -> void:
		var cy: float = size.y * 0.5
		var start_x: float = star_radius * 1.2
		for i: int in range(total_stars):
			var cx: float = start_x + float(i) * star_spacing
			var pts := _make_star_points(Vector2(cx, cy), star_radius, star_radius * 0.46)
			var filled: bool = i < earned_stars
			var fill_col: Color = Color(1.0, 0.84, 0.22, 1.0) if filled else Color(0.22, 0.28, 0.38, 0.85)
			var stroke_col: Color = Color(1.0, 0.96, 0.72, 0.95) if filled else Color(0.46, 0.56, 0.68, 0.65)
			if filled:
				draw_circle(Vector2(cx, cy), star_radius * 1.18, Color(1.0, 0.80, 0.16, 0.18))
			draw_colored_polygon(pts, fill_col)
			var loop_pts := pts.duplicate()
			loop_pts.append(pts[0])
			draw_polyline(loop_pts, stroke_col, 1.5, true)

	static func _make_star_points(center: Vector2, outer_r: float, inner_r: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		for k: int in range(10):
			var ang: float = -PI * 0.5 + float(k) * PI * 0.2
			var r: float = outer_r if (k % 2 == 0) else inner_r
			pts.append(center + Vector2(cos(ang), sin(ang)) * r)
		return pts


class CheckpointDotsWidget:
	extends Control
	var total_cps: int = 4
	var cleared_cps: int = 0

	func _init() -> void:
		custom_minimum_size = Vector2(76.0, 18.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_progress(p_cleared: int, p_total: int) -> void:
		var nt: int = clampi(p_total, 1, 8)
		var nc: int = clampi(p_cleared, 0, nt)
		if nt != total_cps or nc != cleared_cps:
			total_cps = nt
			cleared_cps = nc
			custom_minimum_size = Vector2(float(total_cps) * 16.0 + 4.0, 18.0)
			queue_redraw()

	func _draw() -> void:
		var cy: float = size.y * 0.5
		for i: int in range(total_cps):
			var cx: float = 8.0 + float(i) * 16.0
			var is_done: bool = i < cleared_cps
			if is_done:
				draw_circle(Vector2(cx, cy), 6.8, Color(0.18, 0.88, 0.54, 0.26))
				draw_circle(Vector2(cx, cy), 4.6, Color(0.20, 0.90, 0.54, 1.0))
				draw_arc(Vector2(cx, cy), 4.8, 0.0, TAU, 16, Color(0.76, 1.0, 0.88, 0.90), 1.2, true)
			else:
				draw_circle(Vector2(cx, cy), 4.2, Color(0.16, 0.22, 0.30, 0.92))
				draw_arc(Vector2(cx, cy), 4.5, 0.0, TAU, 16, Color(0.46, 0.56, 0.68, 0.72), 1.3, true)


class GovernorDotsWidget:
	extends Control
	var active_index: int = 1

	const DOT_COLORS: Array[Color] = [
		Color(0.22, 0.86, 0.52),  # 25% Turtle
		Color(0.26, 0.78, 1.0),   # 45% Cruiser
		Color(1.0, 0.72, 0.18),   # 70% Club
		Color(0.98, 0.32, 0.24),  # 100% Turbo
	]

	func _init() -> void:
		custom_minimum_size = Vector2(68.0, 18.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_level(idx: int) -> void:
		var clamped: int = clampi(idx, 0, 3)
		if clamped != active_index:
			active_index = clamped
			queue_redraw()

	func _draw() -> void:
		var cy: float = size.y * 0.5
		var accent: Color = DOT_COLORS[active_index]
		for i: int in range(4):
			var cx: float = 9.0 + float(i) * 16.5
			var lit: bool = i <= active_index
			if lit:
				draw_circle(Vector2(cx, cy), 7.2, Color(accent.r, accent.g, accent.b, 0.26))
				draw_circle(Vector2(cx, cy), 4.8, accent)
			else:
				draw_circle(Vector2(cx, cy), 4.4, Color(0.20, 0.26, 0.36, 0.90))
				draw_arc(Vector2(cx, cy), 4.6, 0.0, TAU, 16, Color(0.45, 0.55, 0.68, 0.60), 1.2, true)


class PowerupIconWidget:
	extends Control
	var powerup_type: int = SimConstants.PowerupType.NONE
	var pulse_phase: float = 0.0

	func _init(p_size: float = 34.0) -> void:
		custom_minimum_size = Vector2(p_size, p_size)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_state(p_type: int, p_phase: float) -> void:
		powerup_type = p_type
		pulse_phase = p_phase
		queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.42
		var pulse: float = 0.5 + 0.5 * sin(pulse_phase * 5.0)
		match powerup_type:
			SimConstants.PowerupType.TURBO_STAR:
				draw_circle(c, r * (1.05 + 0.14 * pulse), Color(1.0, 0.80, 0.16, 0.25))
				var pts := StarRowWidget._make_star_points(c, r, r * 0.45)
				draw_colored_polygon(pts, Color(1.0, 0.84, 0.18))
				var lp := pts.duplicate()
				lp.append(pts[0])
				draw_polyline(lp, Color(1.0, 0.98, 0.82), 1.6, true)
			SimConstants.PowerupType.BUBBLE_SHIELD:
				draw_circle(c, r * (1.02 + 0.10 * pulse), Color(0.28, 0.86, 1.0, 0.24))
				draw_circle(c, r * 0.88, Color(0.32, 0.86, 1.0, 0.36))
				draw_arc(c, r * 0.88, 0.0, TAU, 28, Color(0.72, 0.96, 1.0, 0.95), 2.2, true)
				draw_circle(c + Vector2(-r * 0.28, -r * 0.28), r * 0.22, Color(1.0, 1.0, 1.0, 0.72))
			SimConstants.PowerupType.CONFETTI_SLOW:
				var pieces: Array[Dictionary] = [
					{"off": Vector2(-0.42, -0.35), "col": Color(1.0, 0.32, 0.52)},
					{"off": Vector2(0.34, -0.40), "col": Color(1.0, 0.84, 0.20)},
					{"off": Vector2(-0.10, 0.02), "col": Color(0.24, 0.86, 1.0)},
					{"off": Vector2(0.42, 0.22), "col": Color(0.32, 0.94, 0.54)},
					{"off": Vector2(-0.36, 0.38), "col": Color(0.84, 0.44, 1.0)},
				]
				for p: Dictionary in pieces:
					var off: Vector2 = p["off"] as Vector2
					var col: Color = p["col"] as Color
					var pos: Vector2 = c + off * r
					draw_rect(Rect2(pos - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), col, true)
			SimConstants.PowerupType.FRIENDLY_MAGNET:
				draw_arc(c + Vector2(0.0, -r * 0.05), r * 0.65, PI, TAU, 20, Color(0.96, 0.28, 0.34), 4.5, true)
				draw_line(c + Vector2(-r * 0.65, -r * 0.05), c + Vector2(-r * 0.65, r * 0.55), Color(0.96, 0.28, 0.34), 4.5, true)
				draw_line(c + Vector2(r * 0.65, -r * 0.05), c + Vector2(r * 0.65, r * 0.55), Color(0.24, 0.72, 1.0), 4.5, true)
				draw_rect(Rect2(c + Vector2(-r * 0.82, r * 0.36), Vector2(r * 0.34, r * 0.34)), Color(0.90, 0.95, 1.0), true)
				draw_rect(Rect2(c + Vector2(r * 0.48, r * 0.36), Vector2(r * 0.34, r * 0.34)), Color(0.90, 0.95, 1.0), true)
			_:
				draw_circle(c, r * 0.78, Color(0.16, 0.22, 0.30, 0.75))
				draw_arc(c, r * 0.78, 0.0, TAU, 24, Color(0.42, 0.52, 0.64, 0.55), 1.6, true)


class GimbalWidget:
	extends Control
	var is_throttle: bool = true
	var conditioned_val: float = 0.0
	var raw_val: float = 0.0
	var ghost_active: bool = false
	var ghost_target: float = 0.0
	var pulse_time: float = 0.0
	var source_text: String = "KEYBOARD"
	var touch_mode_hint: bool = false

	# Independent multi-touch tracking
	var active_touch_id: int = -1
	var touch_value: float = 0.0
	var on_touch_changed: Callable

	var _outer_box: StyleBoxFlat
	var _well_box: StyleBoxFlat
	var _slot_a_box: StyleBoxFlat
	var _slot_b_box: StyleBoxFlat

	func _init(p_is_throttle: bool) -> void:
		is_throttle = p_is_throttle
		custom_minimum_size = Vector2(176.0, 176.0)
		size = Vector2(176.0, 176.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_init_styleboxes()

	func _init_styleboxes() -> void:
		_outer_box = StyleBoxFlat.new()
		_outer_box.bg_color = Color(0.08, 0.11, 0.16, 0.86)
		_outer_box.border_color = Color(0.56, 0.68, 0.84, 0.38)
		_outer_box.set_border_width_all(1)
		_outer_box.set_corner_radius_all(14)

		_well_box = StyleBoxFlat.new()
		_well_box.bg_color = Color(0.05, 0.08, 0.13, 0.94)
		_well_box.border_color = Color(0.42, 0.52, 0.66, 0.45)
		_well_box.set_border_width_all(1)
		_well_box.set_corner_radius_all(12)

		_slot_a_box = StyleBoxFlat.new()
		_slot_b_box = StyleBoxFlat.new()
		if is_throttle:
			_slot_a_box.bg_color = Color(0.14, 0.78, 0.40, 0.24)
			_slot_a_box.corner_radius_top_left = 8
			_slot_a_box.corner_radius_top_right = 8
			_slot_b_box.bg_color = Color(0.96, 0.62, 0.12, 0.24)
			_slot_b_box.corner_radius_bottom_left = 8
			_slot_b_box.corner_radius_bottom_right = 8
		else:
			_slot_a_box.bg_color = Color(0.15, 0.56, 0.98, 0.30)
			_slot_a_box.corner_radius_top_left = 8
			_slot_a_box.corner_radius_bottom_left = 8
			_slot_b_box.bg_color = Color(0.98, 0.52, 0.12, 0.32)
			_slot_b_box.corner_radius_top_right = 8
			_slot_b_box.corner_radius_bottom_right = 8

	func set_state(
		p_cond: float,
		p_raw: float,
		p_ghost_active: bool,
		p_ghost_target: float,
		p_source: String,
		p_time: float,
		p_touch_hint: bool
	) -> void:
		conditioned_val = clampf(p_cond, -1.0, 1.0)
		raw_val = clampf(p_raw, -1.0, 1.0)
		ghost_active = p_ghost_active
		ghost_target = clampf(p_ghost_target, -1.0, 1.0)
		source_text = p_source
		pulse_time = p_time
		touch_mode_hint = p_touch_hint
		queue_redraw()

	func is_touch_active() -> bool:
		return active_touch_id != -1

	func reset_touch() -> void:
		if active_touch_id != -1:
			active_touch_id = -1
			touch_value = 0.0
			if on_touch_changed.is_valid():
				on_touch_changed.call(false, 0.0)
			queue_redraw()

	func handle_touch_event(event: InputEvent) -> bool:
		if not is_visible_in_tree():
			return false
		var hit_rect: Rect2 = get_global_rect().grow(18.0)
		if event is InputEventScreenTouch:
			var te := event as InputEventScreenTouch
			if te.pressed:
				if active_touch_id == -1 and hit_rect.has_point(te.position):
					active_touch_id = te.index
					_update_touch_from_pos(te.position)
					return true
			else:
				if te.index == active_touch_id:
					active_touch_id = -1
					touch_value = 0.0
					if on_touch_changed.is_valid():
						on_touch_changed.call(false, 0.0)
					queue_redraw()
					return true
		elif event is InputEventScreenDrag:
			var de := event as InputEventScreenDrag
			if de.index == active_touch_id:
				_update_touch_from_pos(de.position)
				return true
		return false

	func _update_touch_from_pos(global_pos: Vector2) -> void:
		var rect: Rect2 = get_global_rect()
		var pad: float = 22.0
		if is_throttle:
			var cy: float = rect.position.y + rect.size.y * 0.5
			var half_h: float = maxf(rect.size.y * 0.5 - pad, 14.0)
			touch_value = clampf((cy - global_pos.y) / half_h, -1.0, 1.0)
		else:
			var cx: float = rect.position.x + rect.size.x * 0.5
			var half_w: float = maxf(rect.size.x * 0.5 - pad, 14.0)
			touch_value = clampf((global_pos.x - cx) / half_w, -1.0, 1.0)
		if on_touch_changed.is_valid():
			on_touch_changed.call(true, touch_value)
		queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var font: Font = ThemeDB.fallback_font

		# Outer frosted glass bezel (brightens border while actively touched)
		_outer_box.border_color = (
			Color(0.32, 0.88, 1.0, 0.88)
			if active_touch_id != -1
			else Color(0.56, 0.68, 0.84, 0.38)
		)
		_outer_box.set_border_width_all(2 if active_touch_id != -1 else 1)
		draw_style_box(_outer_box, Rect2(Vector2.ZERO, size))

		# Header row: title + numeric % readout
		var hdr_y: float = 17.0
		if is_throttle:
			draw_string(font, Vector2(11.0, hdr_y), "THROTTLE", HORIZONTAL_ALIGNMENT_LEFT, w - 22.0, 11, Color(0.84, 0.90, 0.98))
			var pct: int = int(round(conditioned_val * 100.0))
			var pct_str: String = ("%+d%%" % pct) if pct != 0 else "0%"
			var pct_col: Color = Color(0.45, 0.96, 0.62) if pct > 0 else (Color(1.0, 0.76, 0.34) if pct < 0 else Color(0.76, 0.84, 0.94))
			draw_string(font, Vector2(11.0, hdr_y), pct_str, HORIZONTAL_ALIGNMENT_RIGHT, w - 22.0, 11, pct_col)
		else:
			draw_string(font, Vector2(11.0, hdr_y), "STEER (L / R)", HORIZONTAL_ALIGNMENT_LEFT, w - 22.0, 11, Color(0.84, 0.90, 0.98))
			var spct: int = int(round(conditioned_val * 100.0))
			var spct_str: String = ("L %d%%" % absi(spct)) if spct < 0 else (("R %d%%" % spct) if spct > 0 else "0%")
			var spct_col: Color = Color(0.42, 0.82, 1.0) if spct < 0 else (Color(1.0, 0.68, 0.30) if spct > 0 else Color(0.76, 0.84, 0.94))
			draw_string(font, Vector2(11.0, hdr_y), spct_str, HORIZONTAL_ALIGNMENT_RIGHT, w - 22.0, 11, spct_col)

		# Inner rounded gimbal well
		var well := Rect2(Vector2(10.0, 23.0), Vector2(w - 20.0, h - 43.0))
		draw_style_box(_well_box, well)

		var cx: float = well.position.x + well.size.x * 0.5
		var cy: float = well.position.y + well.size.y * 0.5
		var ring_r: float = minf(well.size.x, well.size.y) * 0.40
		draw_arc(Vector2(cx, cy), ring_r, 0.0, TAU, 36, Color(0.58, 0.68, 0.82, 0.16), 1.4, true)
		draw_arc(Vector2(cx, cy), 10.0, 0.0, TAU, 20, Color(0.75, 0.84, 0.94, 0.22), 1.0, true)

		var travel_x: float = well.size.x * 0.40
		var travel_y: float = well.size.y * 0.29

		if is_throttle:
			var slot_w: float = 34.0
			var slot_h: float = well.size.y - 36.0
			var slot_top: float = well.position.y + 18.0
			draw_style_box(_slot_a_box, Rect2(Vector2(cx - slot_w * 0.5, slot_top), Vector2(slot_w, slot_h * 0.5)))
			draw_style_box(_slot_b_box, Rect2(Vector2(cx - slot_w * 0.5, cy), Vector2(slot_w, slot_h * 0.5)))

			# Active fill bar
			if absf(conditioned_val) > 0.01:
				var bar_h: float = absf(conditioned_val) * travel_y
				if conditioned_val > 0.0:
					draw_rect(Rect2(Vector2(cx - 10.0, cy - bar_h), Vector2(20.0, bar_h)), Color(0.20, 0.88, 0.48, 0.72), true)
				else:
					draw_rect(Rect2(Vector2(cx - 10.0, cy), Vector2(20.0, bar_h)), Color(0.98, 0.60, 0.14, 0.74), true)

			# Neutral bar
			draw_line(Vector2(well.position.x + 12.0, cy), Vector2(well.end.x - 12.0, cy), Color(0.84, 0.90, 0.96, 0.46), 1.6, true)

			draw_string(font, Vector2(well.position.x, well.position.y + 13.0), "FWD", HORIZONTAL_ALIGNMENT_CENTER, well.size.x, 11, Color(0.56, 0.96, 0.68))
			draw_string(font, Vector2(well.position.x, well.end.y - 4.0), "BRK/REV", HORIZONTAL_ALIGNMENT_CENTER, well.size.x, 10, Color(1.0, 0.78, 0.42))
		else:
			var slot_h: float = 36.0
			var slot_w: float = well.size.x - 18.0
			var slot_left: float = well.position.x + 9.0
			draw_style_box(_slot_a_box, Rect2(Vector2(slot_left, cy - slot_h * 0.5), Vector2(slot_w * 0.5, slot_h)))
			draw_style_box(_slot_b_box, Rect2(Vector2(cx, cy - slot_h * 0.5), Vector2(slot_w * 0.5, slot_h)))

			# Active fill bar
			if absf(conditioned_val) > 0.01:
				var bar_w: float = absf(conditioned_val) * travel_x
				if conditioned_val < 0.0:
					draw_rect(Rect2(Vector2(cx - bar_w, cy - 10.0), Vector2(bar_w, 20.0)), Color(0.22, 0.70, 1.0, 0.78), true)
				else:
					draw_rect(Rect2(Vector2(cx, cy - 10.0), Vector2(bar_w, 20.0)), Color(1.0, 0.58, 0.14, 0.80), true)

			# Centre tick
			draw_line(Vector2(cx, well.position.y + 12.0), Vector2(cx, well.end.y - 12.0), Color(0.84, 0.90, 0.96, 0.48), 1.6, true)

			draw_string(font, Vector2(well.position.x + 10.0, well.position.y + 20.0), "L", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.40, 0.80, 1.0))
			draw_string(font, Vector2(well.end.x - 20.0, well.position.y + 20.0), "R", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.68, 0.28))
			draw_string(font, Vector2(well.position.x + 8.0, well.end.y - 7.0), "CAR L", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.56, 0.86, 1.0))
			draw_string(font, Vector2(well.end.x - 42.0, well.end.y - 7.0), "CAR R", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.78, 0.48))

		var stick_pos: Vector2 = (
			Vector2(cx, cy - conditioned_val * travel_y)
			if is_throttle
			else Vector2(cx + conditioned_val * travel_x, cy)
		)
		var raw_pos: Vector2 = (
			Vector2(cx, cy - raw_val * travel_y)
			if is_throttle
			else Vector2(cx + raw_val * travel_x, cy)
		)

		# Pulsing golden tutorial ghost target ring + directional chevron
		if ghost_active:
			var ghost_pos: Vector2 = (
				Vector2(cx, cy - ghost_target * travel_y)
				if is_throttle
				else Vector2(cx + ghost_target * travel_x, cy)
			)
			var pulse: float = 0.5 + 0.5 * sin(pulse_time * 6.5)
			var ghost_r: float = 12.5 + 3.2 * pulse
			draw_circle(ghost_pos, ghost_r + 3.0, Color(1.0, 0.84, 0.20, 0.14 + 0.12 * pulse))
			draw_arc(ghost_pos, ghost_r, 0.0, TAU, 28, Color(1.0, 0.86, 0.24, 0.94), 2.6, true)
			draw_circle(ghost_pos, 3.2, Color(1.0, 0.94, 0.52, 0.92))

			# Directional chevron pointing from stick dot toward ghost target
			var delta: Vector2 = ghost_pos - stick_pos
			if delta.length() > 14.0:
				var dir: Vector2 = delta.normalized()
				var perp: Vector2 = Vector2(-dir.y, dir.x)
				var mid: Vector2 = stick_pos.lerp(ghost_pos, 0.52)
				var chev_sz: float = 6.5
				var tip: Vector2 = mid + dir * (chev_sz * 0.7)
				var left_wing: Vector2 = mid - dir * (chev_sz * 0.5) + perp * chev_sz
				var right_wing: Vector2 = mid - dir * (chev_sz * 0.5) - perp * chev_sz
				draw_polyline(PackedVector2Array([left_wing, tip, right_wing]), Color(1.0, 0.88, 0.28, 0.95), 2.4, true)

		# Subtle raw-input ring when expo/deadzone separates raw from conditioned
		if absf(raw_val - conditioned_val) > 0.025:
			draw_arc(raw_pos, 11.5, 0.0, TAU, 24, Color(1.0, 0.86, 0.36, 0.56), 1.6, true)

		# Glowing cyan/white conditioned stick dot
		var accent: Color = Color(0.24, 0.88, 0.98)
		if is_throttle:
			if conditioned_val > 0.03:
				accent = Color(0.24, 0.92, 0.52)
			elif conditioned_val < -0.03:
				accent = Color(1.0, 0.66, 0.16)
		else:
			if conditioned_val < -0.03:
				accent = Color(0.26, 0.76, 1.0)
			elif conditioned_val > 0.03:
				accent = Color(1.0, 0.58, 0.16)

		draw_circle(stick_pos, 15.0, Color(accent.r, accent.g, accent.b, 0.16))
		draw_circle(stick_pos, 11.5, Color(accent.r, accent.g, accent.b, 0.30))
		draw_circle(stick_pos, 9.0, Color(0.98, 0.99, 1.0, 0.98))
		draw_arc(stick_pos, 9.2, 0.0, TAU, 24, accent, 2.4, true)

		# Footer label
		var footer: String = "DRAG THUMB" if touch_mode_hint else source_text
		draw_string(font, Vector2(0.0, h - 5.0), footer, HORIZONTAL_ALIGNMENT_CENTER, w, 10, Color(0.66, 0.76, 0.88))


# ==============================================================================
# HUD STATE & NODE REFERENCES
# ==============================================================================

var _root: Control

# Top-Left card
var _tl_title_lbl: Label
var _tl_pos_panel: PanelContainer
var _tl_pos_style: StyleBoxFlat
var _tl_pos_lbl: Label
var _tl_lap_lbl: Label
var _tl_cp_dots: CheckpointDotsWidget
var _tl_cp_lbl: Label
var _tl_time_lbl: Label

# Top-Centre orientation & wrong-way pills
var _orient_panel: PanelContainer
var _orient_style: StyleBoxFlat
var _orient_lbl: Label
var _wrong_way_panel: PanelContainer
var _wrong_way_style: StyleBoxFlat
var _wrong_way_lbl: Label
var _callout_panel: PanelContainer
var _callout_style: StyleBoxFlat
var _callout_rtl: RichTextLabel
var _callout_sub_lbl: Label

# Top-Right card
var _tr_speed_lbl: Label
var _tr_gov_btn: Button
var _tr_gov_dots: GovernorDotsWidget
var _tr_cam_btn: Button
var _tr_input_lbl: Label
var _tr_perf_lbl: Label
var _tr_pause_btn: Button

# Bottom gimbals & touch power-up button
var _throttle_gimbal: GimbalWidget
var _steer_gimbal: GimbalWidget
var _touch_powerup_btn: Button
var _touch_powerup_style: StyleBoxFlat
var _touch_powerup_icon: PowerupIconWidget
var _touch_powerup_lbl: Label

# Bottom-centre stack: tutorial banner, 1P power-up card, 2-4P cards, hint strip
var _tutorial_panel: PanelContainer
var _tut_title_lbl: Label
var _tut_stars: StarRowWidget
var _tut_count_lbl: Label
var _tut_prompt_lbl: Label
var _tut_sub_lbl: Label
var _tut_progress_bar: ProgressBar

var _powerup_panel: PanelContainer
var _powerup_style: StyleBoxFlat
var _powerup_icon: PowerupIconWidget
var _powerup_name_lbl: Label
var _powerup_hint_lbl: Label

var _mp_cards_hbox: HBoxContainer
var _mp_cards: Array[Dictionary] = []

var _hint_panel: PanelContainer
var _hint_lbl: Label

# Countdown 3-2-1-GO overlay
var _countdown_panel: PanelContainer
var _countdown_style: StyleBoxFlat
var _countdown_num_lbl: Label
var _countdown_sub_lbl: Label

# Runtime animation & multi-touch state
var _anim_time: float = 0.0
var _touch_visible: bool = false
var _touch_powerups_allowed: bool = true
var _touch_powerup_finger: int = -1
var _touch_powerup_held: bool = false
var _touch_powerup_latched: bool = false
var _was_in_countdown: bool = false
var _go_banner_timer: float = 0.0
var _last_countdown_val: int = 0


func _ready() -> void:
	layer = 10
	_build_ui()


func _process(delta: float) -> void:
	_anim_time += clampf(delta, 0.0, 0.1)
	if _go_banner_timer > 0.0:
		_go_banner_timer = maxf(0.0, _go_banner_timer - delta)
		if _go_banner_timer <= 0.0 and _countdown_panel != null and not _was_in_countdown:
			_countdown_panel.visible = false


func _input(event: InputEvent) -> void:
	if not visible or not _touch_visible:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if _handle_multitouch_event(event):
			var vp: Viewport = get_viewport()
			if vp != null:
				vp.set_input_as_handled()


## Public entry point so automated tests or parent nodes can also route touch events.
func handle_touch_event(event: InputEvent) -> bool:
	return _handle_multitouch_event(event)


func _handle_multitouch_event(event: InputEvent) -> bool:
	if not _touch_visible:
		return false
	var handled: bool = false
	if _throttle_gimbal != null and _throttle_gimbal.handle_touch_event(event):
		handled = true
	if _steer_gimbal != null and _steer_gimbal.handle_touch_event(event):
		handled = true
	if _touch_powerup_btn != null and _touch_powerup_btn.is_visible_in_tree():
		var pu_rect: Rect2 = _touch_powerup_btn.get_global_rect().grow(10.0)
		if event is InputEventScreenTouch:
			var te := event as InputEventScreenTouch
			if te.pressed:
				if _touch_powerup_finger == -1 and pu_rect.has_point(te.position):
					_touch_powerup_finger = te.index
					_touch_powerup_held = true
					_touch_powerup_latched = true
					touch_powerup_pressed.emit()
					handled = true
			elif te.index == _touch_powerup_finger:
				_touch_powerup_finger = -1
				_touch_powerup_held = false
				handled = true
	return handled


func reset_touch_state() -> void:
	if _throttle_gimbal != null:
		_throttle_gimbal.reset_touch()
	if _steer_gimbal != null:
		_steer_gimbal.reset_touch()
	_touch_powerup_finger = -1
	_touch_powerup_held = false
	_touch_powerup_latched = false


## Returns live multi-touch twin-stick & power-up state for T12Input integration.
func get_touch_state() -> Dictionary:
	var t_active: bool = _throttle_gimbal != null and _throttle_gimbal.is_touch_active()
	var s_active: bool = _steer_gimbal != null and _steer_gimbal.is_touch_active()
	var t_val: float = _throttle_gimbal.touch_value if t_active else 0.0
	var s_val: float = _steer_gimbal.touch_value if s_active else 0.0
	var pu_pressed: bool = _touch_powerup_held or _touch_powerup_latched
	_touch_powerup_latched = false
	var any_active: bool = t_active or s_active or pu_pressed
	return {
		"throttle": t_val,
		"steer": s_val,
		"throttle_active": t_active,
		"steer_active": s_active,
		"powerup_pressed": pu_pressed,
		"powerup_held": _touch_powerup_held,
		"active": any_active,
	}


func set_touch_visible(p_visible: bool) -> void:
	if _touch_visible == p_visible:
		return
	_touch_visible = p_visible
	if not _touch_visible:
		reset_touch_state()
	_apply_touch_layout()


func _apply_touch_layout() -> void:
	if _throttle_gimbal == null or _steer_gimbal == null:
		return
	var g_sz: float = 204.0 if _touch_visible else 176.0
	_throttle_gimbal.custom_minimum_size = Vector2(g_sz, g_sz)
	_throttle_gimbal.offset_left = 16.0
	_throttle_gimbal.offset_right = 16.0 + g_sz
	_throttle_gimbal.offset_bottom = -14.0
	_throttle_gimbal.offset_top = -14.0 - g_sz

	_steer_gimbal.custom_minimum_size = Vector2(g_sz, g_sz)
	_steer_gimbal.offset_right = -16.0
	_steer_gimbal.offset_left = -16.0 - g_sz
	_steer_gimbal.offset_bottom = -14.0
	_steer_gimbal.offset_top = -14.0 - g_sz

	if _touch_powerup_btn != null:
		_touch_powerup_btn.visible = _touch_visible and _touch_powerups_allowed
		_touch_powerup_btn.offset_bottom = -26.0 - g_sz
		_touch_powerup_btn.offset_top = -84.0 - g_sz
	if _hint_panel != null:
		_hint_panel.visible = not _touch_visible
	if _tr_pause_btn != null:
		_tr_pause_btn.visible = true
	if _tr_gov_btn != null:
		_tr_gov_btn.custom_minimum_size = Vector2(0.0, 32.0 if _touch_visible else 24.0)
	if _tr_cam_btn != null:
		_tr_cam_btn.custom_minimum_size = Vector2(0.0, 32.0 if _touch_visible else 24.0)


# ==============================================================================
# PUBLIC PER-FRAME HUD UPDATE
# ==============================================================================

func update_hud(
	world: RaceWorld,
	frames: Array,
	camera_name: String,
	fps: float,
	frame_ms: float,
	lesson_hud: Variant = null,
	touch_visible: bool = false,
	voice_state: Dictionary = {}
) -> void:
	if _root == null:
		return
	set_touch_visible(touch_visible)
	if world == null or world.karts.is_empty():
		return

	var primary_kart: KartPhysics.KartState = _find_primary_kart(world)
	var primary_frame: Variant = frames[0] if frames.size() > 0 else null
	var cond_t: float = float(_read_prop(primary_frame, "throttle", primary_kart.last_throttle))
	var raw_t: float = float(_read_prop(primary_frame, "raw_throttle", cond_t))
	var cond_s: float = float(_read_prop(primary_frame, "steer", primary_kart.last_steer_input))
	var raw_s: float = float(_read_prop(primary_frame, "raw_steer", cond_s))
	var source_label: String = String(_read_prop(primary_frame, "source_label", "KEYBOARD"))
	if source_label.is_empty() or source_label == "NONE":
		source_label = "TOUCH RC" if _touch_visible else "KEYBOARD"

	var in_tutorial: bool = lesson_hud != null
	var is_race_mode: bool = (
		world.race_state == SimConstants.RaceState.RACING
		or world.race_state == SimConstants.RaceState.COUNTDOWN
		or world.race_state == SimConstants.RaceState.FINISHED
	)

	# --- TOP-LEFT CARD ---
	var track_title: String = world.track.display_name if world.track != null else "Backyard Oval"
	var lesson_id: int = int(_read_prop(lesson_hud, "lesson_id", 1)) if in_tutorial else 0
	var is_non_lap_lesson: bool = in_tutorial and (lesson_id == 1 or lesson_id == 2 or lesson_id == 3 or lesson_id == 5)
	if in_tutorial:
		_tl_title_lbl.text = "TUX SCHOOL  |  LESSON %d" % lesson_id
	elif world.kid_boost_kart_id == primary_kart.kart_id:
		_tl_title_lbl.text = "%s  |  SUPER KID!" % track_title.to_upper()
	else:
		_tl_title_lbl.text = track_title.to_upper()

	if is_non_lap_lesson:
		var l_done: int = int(_read_prop(lesson_hud, "objectives_done", 0))
		var l_total: int = maxi(int(_read_prop(lesson_hud, "objectives_total", 1)), 1)
		var l_elapsed: float = float(_read_prop(lesson_hud, "elapsed_s", 0.0))
		var l_bumps: int = int(_read_prop(lesson_hud, "wall_bumps", 0))
		match lesson_id:
			1:
				_tl_lap_lbl.text = "PADS %d/%d" % [l_done, l_total]
				_tl_cp_dots.set_progress(l_done, l_total)
				_tl_cp_lbl.text = "STOP & HOLD"
			2:
				_tl_lap_lbl.text = "STARS %d/%d" % [l_done, l_total]
				_tl_cp_dots.set_progress(l_done, l_total)
				_tl_cp_lbl.text = ""
			3:
				var p_idx: int = clampi(int(_read_prop(lesson_hud, "pass_index", 0)), 0, 2)
				var p_letters: Array[String] = ["A", "B", "C"]
				var gate_in_pass: int = clampi(l_done - p_idx * 3, 0, 3)
				_tl_lap_lbl.text = "PASS %s" % p_letters[p_idx]
				_tl_cp_dots.set_progress(gate_in_pass, 3)
				_tl_cp_lbl.text = "GATE %d/3" % gate_in_pass
			_:
				if l_done < 5:
					_tl_lap_lbl.text = "SLALOM %d/5" % l_done
					_tl_cp_dots.set_progress(l_done, 5)
					_tl_cp_lbl.text = "CONES"
				else:
					_tl_lap_lbl.text = "GARAGE BAY"
					_tl_cp_dots.set_progress(5, 5)
					_tl_cp_lbl.text = "HOLD 1s"
		_tl_time_lbl.text = "TIME %s   BUMPS %d" % [_format_time(l_elapsed), l_bumps]
	else:
		var total_cps: int = world.track.get_checkpoints().size() if world.track != null else 4
		if world.race_state == SimConstants.RaceState.FREE_DRIVE:
			_tl_lap_lbl.text = "LAP %d" % primary_kart.lap
		else:
			_tl_lap_lbl.text = "LAP %d/%d" % [mini(primary_kart.lap, world.target_laps), world.target_laps]

		_tl_cp_dots.set_progress(primary_kart.checkpoints_cleared, total_cps)
		_tl_cp_lbl.text = "CP %d/%d" % [primary_kart.checkpoints_cleared, total_cps]

		var best_str: String = "--:--.-" if primary_kart.best_lap_time <= 0.0 else _format_time(primary_kart.best_lap_time)
		if world.powerups != null and world.powerups.coins_enabled:
			var bw_tier: int = primary_kart.get_big_wheels_tier()
			var coin_tag: String
			if bw_tier >= 2:
				coin_tag = "MEGA WHEELS! (%d COINS)" % primary_kart.coins
			elif bw_tier == 1:
				coin_tag = "BIG WHEELS! (%d/%d COINS)" % [primary_kart.coins, SimConstants.MEGA_WHEELS_COINS]
			else:
				coin_tag = "COINS %d/%d -> BIG WHEELS" % [primary_kart.coins, SimConstants.BIG_WHEELS_COINS]
			_tl_time_lbl.text = "%s   |   %s" % [coin_tag, _format_time(primary_kart.lap_timer)]
			_tl_time_lbl.add_theme_color_override("font_color", COLOR_GOLD if primary_kart.coins > 0 else TEXT_MUTED)
		else:
			_tl_time_lbl.text = "TIME %s   BEST %s" % [_format_time(primary_kart.lap_timer), best_str]
			_tl_time_lbl.add_theme_color_override("font_color", TEXT_MUTED)

	# Position pill in multi-kart races
	var show_pos: bool = is_race_mode and world.karts.size() > 1
	_tl_pos_panel.visible = show_pos
	if show_pos:
		var rank_val: int = clampi(primary_kart.rank, 1, world.karts.size())
		_tl_pos_lbl.text = "%s / %d" % [_ordinal(rank_val), world.karts.size()]
		match rank_val:
			1:
				_tl_pos_style.bg_color = Color(0.76, 0.56, 0.08, 0.94)
				_tl_pos_style.border_color = Color(1.0, 0.88, 0.36, 1.0)
			2:
				_tl_pos_style.bg_color = Color(0.34, 0.42, 0.52, 0.92)
				_tl_pos_style.border_color = Color(0.82, 0.88, 0.96, 0.95)
			3:
				_tl_pos_style.bg_color = Color(0.58, 0.32, 0.14, 0.92)
				_tl_pos_style.border_color = Color(0.94, 0.62, 0.36, 0.95)
			_:
				_tl_pos_style.bg_color = Color(0.20, 0.28, 0.38, 0.90)
				_tl_pos_style.border_color = Color(0.56, 0.66, 0.78, 0.85)

	# --- TOP-CENTRE ORIENTATION STATUS PILL & WRONG-WAY WARNING ---
	_update_orientation_pill(primary_kart.orientation)
	var show_wrong_way: bool = (
		primary_kart.is_wrong_way
		and world.race_state != SimConstants.RaceState.COUNTDOWN
		and world.race_state != SimConstants.RaceState.FINISHED
	)
	_wrong_way_panel.visible = show_wrong_way
	if show_wrong_way:
		var ww_pulse: float = 0.5 + 0.5 * sin(_anim_time * 9.0)
		_wrong_way_style.bg_color = Color(0.78 + 0.18 * ww_pulse, 0.12, 0.10, 0.94)
		_wrong_way_style.border_color = Color(1.0, 0.76 + 0.20 * ww_pulse, 0.28, 1.0)

	# --- TOP-RIGHT CARD ---
	var spd_sign: String = "-" if primary_kart.speed < -0.15 else ""
	_tr_speed_lbl.text = "%s%.1f u/s" % [spd_sign, absf(primary_kart.speed)]

	var gov_idx: int = clampi(world.governor_index, 0, SimConstants.GOVERNOR_COUNT - 1)
	_tr_gov_btn.text = "%d%% %s" % [
		SimConstants.governor_pct(gov_idx),
		SimConstants.governor_short_name(gov_idx),
	]
	_tr_gov_dots.set_level(gov_idx)

	var cam_short: String = camera_name if not camera_name.is_empty() else "Fixed Overhead"
	_tr_cam_btn.text = cam_short if _touch_visible else ("[C] %s" % cam_short)
	_tr_input_lbl.text = source_label
	_tr_perf_lbl.text = "%d FPS | %.1f ms" % [int(round(fps)), frame_ms]

	# --- GIMBALS + TUTORIAL GHOST RING ---
	var ghost_on: bool = bool(_read_prop(lesson_hud, "ghost_active", false)) if in_tutorial else false
	var ghost_thr: float = float(_read_prop(lesson_hud, "ghost_throttle", 0.0)) if in_tutorial else 0.0
	var ghost_str: float = float(_read_prop(lesson_hud, "ghost_steer", 0.0)) if in_tutorial else 0.0
	_throttle_gimbal.set_state(cond_t, raw_t, ghost_on, ghost_thr, source_label, _anim_time, _touch_visible)
	_steer_gimbal.set_state(cond_s, raw_s, ghost_on, ghost_str, source_label, _anim_time, _touch_visible)

	# --- TOUCH POWER-UP BUTTON (hidden automatically when power-ups are disabled, e.g. Lessons 1-5) ---
	_touch_powerups_allowed = world.powerups.enabled or primary_kart.held_powerup != SimConstants.PowerupType.NONE
	var show_touch_pu: bool = _touch_visible and _touch_powerups_allowed
	if _touch_powerup_btn != null:
		_touch_powerup_btn.visible = show_touch_pu
		if not show_touch_pu:
			_touch_powerup_finger = -1
			_touch_powerup_held = false
			_touch_powerup_latched = false
		else:
			var held_pu: int = int(primary_kart.held_powerup)
			_touch_powerup_icon.set_state(held_pu, _anim_time)
			if held_pu != SimConstants.PowerupType.NONE:
				_touch_powerup_lbl.text = SimConstants.powerup_name(primary_kart.held_powerup).to_upper()
				var p_glow: float = 0.5 + 0.5 * sin(_anim_time * 7.0)
				_touch_powerup_style.bg_color = Color(0.14, 0.44 + 0.14 * p_glow, 0.34, 0.94)
				_touch_powerup_style.border_color = Color(1.0, 0.84, 0.24, 1.0)
			else:
				_touch_powerup_lbl.text = "POWER-UP"
				_touch_powerup_style.bg_color = Color(0.10, 0.14, 0.20, 0.78)
				_touch_powerup_style.border_color = Color(0.46, 0.56, 0.68, 0.42)

	# --- TOP-CENTRE TUTORIAL BANNER + BOTTOM-CENTRE 1P POWER-UP / 2-4P CARDS ---
	var human_karts: Array[KartPhysics.KartState] = []
	for k: KartPhysics.KartState in world.karts:
		if k.control_type == SimConstants.ControlType.HUMAN or k.control_type == SimConstants.ControlType.REMOTE:
			human_karts.append(k)

	_tutorial_panel.visible = in_tutorial
	if in_tutorial:
		_update_tutorial_banner(lesson_hud)
	_update_action_callout(lesson_hud, in_tutorial, show_wrong_way, world.race_state == SimConstants.RaceState.COUNTDOWN, voice_state)

	if human_karts.size() >= 2:
		_powerup_panel.visible = false
		_mp_cards_hbox.visible = true
		_update_multiplayer_cards(world, human_karts)
	else:
		_mp_cards_hbox.visible = false
		# Hide redundant bottom-centre 1P power-up card in touch mode (right-hand button shows it)
		_powerup_panel.visible = (not _touch_visible) and _touch_powerups_allowed
		if _powerup_panel.visible:
			_update_powerup_card(primary_kart)

	# --- COUNTDOWN 3 - 2 - 1 - GO! OVERLAY ---
	_update_countdown_overlay(world)


func _update_orientation_pill(orient: SimConstants.OrientationState) -> void:
	match orient:
		SimConstants.OrientationState.AWAY:
			_orient_lbl.text = "AWAY"
			_orient_lbl.add_theme_font_size_override("font_size", 15)
			_orient_style.bg_color = Color(0.06, 0.34, 0.28, 0.88)
			_orient_style.border_color = Color(0.24, 0.86, 0.64, 0.86)
			_orient_style.set_border_width_all(2)
			_orient_panel.custom_minimum_size = Vector2(210.0, 34.0)
		SimConstants.OrientationState.SIDEWAYS:
			_orient_lbl.text = "SIDEWAYS"
			_orient_lbl.add_theme_font_size_override("font_size", 15)
			_orient_style.bg_color = Color(0.46, 0.30, 0.06, 0.90)
			_orient_style.border_color = Color(0.98, 0.72, 0.20, 0.94)
			_orient_style.set_border_width_all(2)
			_orient_panel.custom_minimum_size = Vector2(226.0, 34.0)
		SimConstants.OrientationState.TOWARD:
			var pulse: float = 0.5 + 0.5 * sin(_anim_time * 8.5)
			_orient_lbl.text = "TOWARD - FLIP! (FOLLOW CAR COLOURS)"
			_orient_lbl.add_theme_font_size_override("font_size", 16)
			_orient_style.bg_color = Color(0.82 + 0.14 * pulse, 0.18 + 0.12 * pulse, 0.09, 0.96)
			_orient_style.border_color = Color(1.0, 0.80 + 0.16 * pulse, 0.22, 1.0)
			_orient_style.set_border_width_all(3)
			_orient_panel.custom_minimum_size = Vector2(416.0, 36.0)


func _update_tutorial_banner(lesson_hud: Variant) -> void:
	var title: String = String(_read_prop(lesson_hud, "title", "Tux RC School"))
	var prompt: String = String(_read_prop(lesson_hud, "prompt_text", "Drive smoothly and follow the golden ring!"))
	var sub: String = String(_read_prop(lesson_hud, "sub_prompt", ""))
	var prog: float = clampf(float(_read_prop(lesson_hud, "step_progress", 0.0)), 0.0, 1.0)
	var done_cnt: int = int(_read_prop(lesson_hud, "objectives_done", 0))
	var total_cnt: int = maxi(int(_read_prop(lesson_hud, "objectives_total", 1)), 1)
	var stars: int = int(_read_prop(lesson_hud, "stars_earned", 0))

	_tut_title_lbl.text = title
	_tut_count_lbl.text = "%d / %d" % [done_cnt, total_cnt]
	_tut_stars.set_stars(stars, 3)
	_tut_prompt_lbl.text = prompt
	_tut_sub_lbl.text = sub
	_tut_sub_lbl.visible = not sub.is_empty()
	_tut_progress_bar.value = prog * 100.0


func _update_action_callout(
	lesson_hud: Variant,
	in_tutorial: bool,
	showing_wrong_way: bool,
	in_countdown: bool,
	voice_state: Dictionary = {}
) -> void:
	if _callout_panel == null or _callout_rtl == null:
		return
	if in_countdown:
		_callout_panel.visible = false
		return

	var voice_speaking: bool = bool(voice_state.get("speaking", false))
	var voice_words_v: Variant = voice_state.get("words", PackedStringArray())
	var voice_words: PackedStringArray = voice_words_v as PackedStringArray if (voice_words_v is PackedStringArray) else PackedStringArray()
	var voice_word_idx: int = int(voice_state.get("word_index", -1))

	var text: String = ""
	var sub: String = ""
	var col_key: String = "amber"
	var use_read_along: bool = false

	if voice_speaking and not voice_words.is_empty():
		use_read_along = true
		text = String(voice_state.get("text", "")).strip_edges()
		sub = String(voice_state.get("sub", "")).strip_edges()
		col_key = String(voice_state.get("color", "amber")).to_lower()
	elif in_tutorial and not showing_wrong_way and lesson_hud != null:
		text = String(_read_prop(lesson_hud, "callout_text", "")).strip_edges()
		sub = String(_read_prop(lesson_hud, "callout_sub", "")).strip_edges()
		col_key = String(_read_prop(lesson_hud, "callout_color", "amber")).to_lower()

	if text.is_empty():
		_callout_panel.visible = false
		return

	var pulse: float = 0.5 + 0.5 * sin(_anim_time * 8.0)

	match col_key:
		"red":
			_callout_style.bg_color = Color(0.82 + 0.14 * pulse, 0.16 + 0.08 * pulse, 0.12, 0.95)
			_callout_style.border_color = Color(1.0, 0.84, 0.34, 1.0)
		"green":
			_callout_style.bg_color = Color(0.10, 0.56 + 0.12 * pulse, 0.28, 0.95)
			_callout_style.border_color = Color(0.56, 1.0, 0.72, 1.0)
		"blue":
			_callout_style.bg_color = Color(0.10, 0.38 + 0.10 * pulse, 0.78, 0.95)
			_callout_style.border_color = Color(0.52, 0.88, 1.0, 1.0)
		"gold":
			_callout_style.bg_color = Color(0.74, 0.52 + 0.10 * pulse, 0.06, 0.95)
			_callout_style.border_color = Color(1.0, 0.94, 0.44, 1.0)
		_:
			# Bright attention-grabbing amber ("SLOW DOWN! BRAKE!")
			_callout_style.bg_color = Color(0.88 + 0.10 * pulse, 0.42 + 0.12 * pulse, 0.06, 0.96)
			_callout_style.border_color = Color(1.0, 0.92, 0.38, 1.0)

	if use_read_along:
		_callout_rtl.text = VoiceCoach.format_read_along_bbcode(voice_words, voice_word_idx)
		_callout_sub_lbl.text = ("READ ALONG  |  %s" % sub) if not sub.is_empty() else "READ ALONG"
		_callout_sub_lbl.visible = true
	else:
		_callout_rtl.text = "[center][font_size=32][color=#FFFFFF]%s[/color][/font_size][/center]" % text
		_callout_sub_lbl.text = sub
		_callout_sub_lbl.visible = not sub.is_empty()
	_callout_panel.visible = true


func _update_powerup_card(kart: KartPhysics.KartState) -> void:
	var held: int = int(kart.held_powerup)
	_powerup_icon.set_state(held, _anim_time)

	var active_note: String = ""
	if kart.turbo_timer > 0.0:
		active_note = "TURBO BOOST %.1fs" % kart.turbo_timer
	elif kart.bubble_timer > 0.0:
		active_note = "BUBBLE SHIELD %.1fs" % kart.bubble_timer
	elif kart.magnet_timer > 0.0:
		active_note = "MAGNET ACTIVE %.1fs" % kart.magnet_timer
	elif kart.confetti_slow_timer > 0.0:
		active_note = "CONFETTI SHOWER %.1fs" % kart.confetti_slow_timer

	if held != SimConstants.PowerupType.NONE:
		_powerup_name_lbl.text = SimConstants.powerup_name(kart.held_powerup).to_upper()
		_powerup_hint_lbl.text = "TAP POWER-UP" if _touch_visible else "[SPACE] / [A] USE"
		var accent: Color = _powerup_accent_color(kart.held_powerup)
		_powerup_style.border_color = accent
		_powerup_style.bg_color = Color(0.10, 0.14, 0.22, 0.90)
	elif not active_note.is_empty():
		_powerup_name_lbl.text = active_note
		_powerup_hint_lbl.text = "ACTIVE!"
		_powerup_style.border_color = COLOR_GOLD
		_powerup_style.bg_color = Color(0.12, 0.16, 0.24, 0.88)
	else:
		_powerup_name_lbl.text = "READY"
		_powerup_hint_lbl.text = "DRIVE OVER A GOLD STAR"
		_powerup_style.border_color = PANEL_BORDER
		_powerup_style.bg_color = PANEL_BG


func _update_multiplayer_cards(world: RaceWorld, players: Array[KartPhysics.KartState]) -> void:
	for i: int in range(_mp_cards.size()):
		var entry: Dictionary = _mp_cards[i]
		var panel: PanelContainer = entry["panel"] as PanelContainer
		if i >= players.size():
			panel.visible = false
			continue
		panel.visible = true
		var k: KartPhysics.KartState = players[i]
		var pal: Dictionary = SimConstants.get_kart_palette(k.palette_index)
		var accent: Color = pal["ring"] as Color
		var style: StyleBoxFlat = entry["style"] as StyleBoxFlat
		style.border_color = Color(accent.r, accent.g, accent.b, 0.88)

		var badge_lbl: Label = entry["name_lbl"] as Label
		var rank_lbl: Label = entry["rank_lbl"] as Label
		var lap_lbl: Label = entry["lap_lbl"] as Label
		var pu_icon: PowerupIconWidget = entry["pu_icon"] as PowerupIconWidget
		var pu_lbl: Label = entry["pu_lbl"] as Label

		var def_name: String = "Player %d" % (k.kart_id + 1)
		var base_lbl: String = k.display_name if k.display_name == def_name else ("P%d %s" % [k.kart_id + 1, k.display_name])
		var is_kid_boosted: bool = (world.kid_boost_kart_id == k.kart_id)
		badge_lbl.text = ("%s [SUPER!]" % base_lbl) if is_kid_boosted else base_lbl
		badge_lbl.add_theme_color_override("font_color", COLOR_GOLD if is_kid_boosted else accent.lightened(0.22))
		if is_kid_boosted:
			style.border_color = COLOR_GOLD
		rank_lbl.text = _ordinal(k.rank)
		if world.powerups != null and world.powerups.coins_enabled:
			var bw_s: String = "MEGA" if k.get_big_wheels_tier() >= 2 else ("BIG" if k.get_big_wheels_tier() == 1 else "%dC" % k.coins)
			lap_lbl.text = "L%d/%d %s" % [mini(k.lap, world.target_laps), world.target_laps, bw_s]
		else:
			lap_lbl.text = "L%d/%d" % [mini(k.lap, world.target_laps), world.target_laps]
		pu_icon.set_state(int(k.held_powerup), _anim_time)
		pu_lbl.text = (
			_short_powerup_name(k.held_powerup)
			if k.held_powerup != SimConstants.PowerupType.NONE
			else "---"
		)


func _update_countdown_overlay(world: RaceWorld) -> void:
	if world.race_state == SimConstants.RaceState.COUNTDOWN:
		_was_in_countdown = true
		_go_banner_timer = 0.0
		var digit: int = clampi(int(ceil(world.countdown_timer)), 1, 3)
		var frac: float = clampf(float(digit) - world.countdown_timer, 0.0, 1.0)
		var pop: float = 1.0 + 0.16 * maxf(0.0, 1.0 - frac * 3.5)
		_countdown_panel.visible = true
		_countdown_panel.pivot_offset = _countdown_panel.size * 0.5
		_countdown_panel.scale = Vector2(pop, pop)
		_countdown_panel.modulate = Color(1.0, 1.0, 1.0, 1.0)
		_countdown_num_lbl.text = str(digit)
		_countdown_sub_lbl.text = "GET READY!" if digit >= 2 else "STEADY!"
		match digit:
			3:
				_countdown_style.bg_color = Color(0.78, 0.18, 0.16, 0.94)
				_countdown_style.border_color = Color(1.0, 0.66, 0.56, 1.0)
			2:
				_countdown_style.bg_color = Color(0.84, 0.46, 0.08, 0.94)
				_countdown_style.border_color = Color(1.0, 0.84, 0.36, 1.0)
			_:
				_countdown_style.bg_color = Color(0.78, 0.62, 0.06, 0.94)
				_countdown_style.border_color = Color(1.0, 0.96, 0.52, 1.0)
		_last_countdown_val = digit
	elif _was_in_countdown and world.race_state == SimConstants.RaceState.RACING:
		_was_in_countdown = false
		_go_banner_timer = 0.9
		_countdown_panel.visible = true
		_countdown_num_lbl.text = "GO!"
		_countdown_sub_lbl.text = "DRIVE SMOOTH!"
		_countdown_style.bg_color = Color(0.10, 0.66, 0.34, 0.96)
		_countdown_style.border_color = Color(0.62, 1.0, 0.78, 1.0)
	elif _go_banner_timer > 0.0:
		var t: float = 1.0 - (_go_banner_timer / 0.9)
		var sc: float = 1.0 + 0.18 * t
		var alpha: float = clampf(_go_banner_timer / 0.45, 0.0, 1.0)
		_countdown_panel.visible = true
		_countdown_panel.pivot_offset = _countdown_panel.size * 0.5
		_countdown_panel.scale = Vector2(sc, sc)
		_countdown_panel.modulate = Color(1.0, 1.0, 1.0, alpha)
	else:
		_was_in_countdown = false
		_countdown_panel.visible = false


# ==============================================================================
# PROCEDURAL UI CONSTRUCTION
# ==============================================================================

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "HudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_top_left_card()
	_build_top_center_pills()
	_build_top_right_card()
	_build_bottom_gimbals_and_touch()
	_build_bottom_center_stack()
	_build_countdown_overlay()


func _build_top_left_card() -> void:
	var panel := _make_glass_panel(14, 14, 8, 8)
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.offset_left = 14.0
	panel.offset_top = 12.0
	panel.offset_right = 342.0
	panel.offset_bottom = 92.0
	panel.custom_minimum_size = Vector2(316.0, 74.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)

	# Row 1: Mode/Track title + Race Position badge
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	row1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(row1)

	_tl_title_lbl = Label.new()
	_tl_title_lbl.text = "BACKYARD DRIVEWAY OVAL"
	_tl_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tl_title_lbl.add_theme_font_size_override("font_size", 11)
	_tl_title_lbl.add_theme_color_override("font_color", Color(0.56, 0.84, 1.0))
	row1.add_child(_tl_title_lbl)

	_tl_pos_panel = PanelContainer.new()
	_tl_pos_style = StyleBoxFlat.new()
	_tl_pos_style.bg_color = Color(0.76, 0.56, 0.08, 0.94)
	_tl_pos_style.border_color = Color(1.0, 0.88, 0.36, 1.0)
	_tl_pos_style.set_border_width_all(1)
	_tl_pos_style.set_corner_radius_all(8)
	_tl_pos_style.content_margin_left = 8
	_tl_pos_style.content_margin_right = 8
	_tl_pos_style.content_margin_top = 1
	_tl_pos_style.content_margin_bottom = 1
	_tl_pos_panel.add_theme_stylebox_override("panel", _tl_pos_style)
	_tl_pos_panel.visible = false
	row1.add_child(_tl_pos_panel)

	_tl_pos_lbl = Label.new()
	_tl_pos_lbl.text = "1ST / 4"
	_tl_pos_lbl.add_theme_font_size_override("font_size", 12)
	_tl_pos_lbl.add_theme_color_override("font_color", Color.WHITE)
	_tl_pos_panel.add_child(_tl_pos_lbl)

	# Row 2: Lap + Checkpoint emerald dots + CP x/4
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	row2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(row2)

	_tl_lap_lbl = Label.new()
	_tl_lap_lbl.text = "LAP 1/3"
	_tl_lap_lbl.add_theme_font_size_override("font_size", 17)
	_tl_lap_lbl.add_theme_color_override("font_color", TEXT_PRIMARY)
	row2.add_child(_tl_lap_lbl)

	_tl_cp_dots = CheckpointDotsWidget.new()
	_tl_cp_dots.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row2.add_child(_tl_cp_dots)

	_tl_cp_lbl = Label.new()
	_tl_cp_lbl.text = "CP 0/4"
	_tl_cp_lbl.add_theme_font_size_override("font_size", 13)
	_tl_cp_lbl.add_theme_color_override("font_color", Color(0.56, 0.96, 0.72))
	row2.add_child(_tl_cp_lbl)

	# Row 3: Lap Timer & Best Lap
	_tl_time_lbl = Label.new()
	_tl_time_lbl.text = "TIME 00:00.0   BEST --:--.-"
	_tl_time_lbl.add_theme_font_size_override("font_size", 12)
	_tl_time_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	vbox.add_child(_tl_time_lbl)


func _build_top_center_pills() -> void:
	var holder := VBoxContainer.new()
	holder.set_anchors_preset(Control.PRESET_CENTER_TOP)
	holder.grow_horizontal = Control.GROW_DIRECTION_BOTH
	holder.offset_left = -268.0
	holder.offset_right = 268.0
	holder.offset_top = 8.0
	holder.offset_bottom = 166.0
	holder.alignment = BoxContainer.ALIGNMENT_BEGIN
	holder.add_theme_constant_override("separation", 4)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(holder)

	var orient_center := CenterContainer.new()
	orient_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(orient_center)

	_orient_panel = PanelContainer.new()
	_orient_style = StyleBoxFlat.new()
	_orient_style.bg_color = Color(0.06, 0.34, 0.28, 0.88)
	_orient_style.border_color = Color(0.24, 0.86, 0.64, 0.86)
	_orient_style.set_border_width_all(2)
	_orient_style.set_corner_radius_all(18)
	_orient_style.content_margin_left = 18
	_orient_style.content_margin_right = 18
	_orient_style.content_margin_top = 4
	_orient_style.content_margin_bottom = 4
	_orient_panel.add_theme_stylebox_override("panel", _orient_style)
	_orient_panel.custom_minimum_size = Vector2(210.0, 34.0)
	_orient_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orient_center.add_child(_orient_panel)

	_orient_lbl = Label.new()
	_orient_lbl.text = "AWAY"
	_orient_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_orient_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_orient_lbl.add_theme_font_size_override("font_size", 15)
	_orient_lbl.add_theme_color_override("font_color", Color.WHITE)
	_orient_panel.add_child(_orient_lbl)

	# Compact frosted-glass Tutorial Prompt Banner docked cleanly beneath Orientation Pill
	# (keeps Lesson 5's blue Driveway Garage Bay & south Timber Driver's Stand 100% unobstructed!)
	_tutorial_panel = _make_glass_panel(12, 12, 5, 5)
	var tut_style := (_tutorial_panel.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
	tut_style.bg_color = Color(0.07, 0.11, 0.18, 0.86)
	tut_style.border_color = Color(1.0, 0.82, 0.24, 0.80)
	tut_style.set_border_width_all(2)
	tut_style.set_corner_radius_all(12)
	_tutorial_panel.add_theme_stylebox_override("panel", tut_style)
	_tutorial_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tutorial_panel.visible = false
	_tutorial_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_tutorial_panel)

	var tut_vbox := VBoxContainer.new()
	tut_vbox.add_theme_constant_override("separation", 2)
	tut_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tutorial_panel.add_child(tut_vbox)

	var tut_top := HBoxContainer.new()
	tut_top.add_theme_constant_override("separation", 8)
	tut_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_vbox.add_child(tut_top)

	_tut_title_lbl = Label.new()
	_tut_title_lbl.text = "Lesson 1: Straight and Stop"
	_tut_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tut_title_lbl.add_theme_font_size_override("font_size", 12)
	_tut_title_lbl.add_theme_color_override("font_color", COLOR_GOLD)
	tut_top.add_child(_tut_title_lbl)

	_tut_count_lbl = Label.new()
	_tut_count_lbl.text = "0 / 3"
	_tut_count_lbl.add_theme_font_size_override("font_size", 12)
	_tut_count_lbl.add_theme_color_override("font_color", COLOR_EMERALD)
	tut_top.add_child(_tut_count_lbl)

	_tut_stars = StarRowWidget.new(3, 6.5, 16.0)
	_tut_stars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tut_top.add_child(_tut_stars)

	_tut_prompt_lbl = Label.new()
	_tut_prompt_lbl.text = "Push the left stick up slowly and stop inside the green pad!"
	_tut_prompt_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_prompt_lbl.add_theme_font_size_override("font_size", 13)
	_tut_prompt_lbl.add_theme_color_override("font_color", Color.WHITE)
	tut_vbox.add_child(_tut_prompt_lbl)

	_tut_sub_lbl = Label.new()
	_tut_sub_lbl.text = ""
	_tut_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_sub_lbl.add_theme_font_size_override("font_size", 11)
	_tut_sub_lbl.add_theme_color_override("font_color", Color(0.68, 0.86, 1.0))
	_tut_sub_lbl.visible = false
	tut_vbox.add_child(_tut_sub_lbl)

	_tut_progress_bar = ProgressBar.new()
	_tut_progress_bar.min_value = 0.0
	_tut_progress_bar.max_value = 100.0
	_tut_progress_bar.value = 0.0
	_tut_progress_bar.show_percentage = false
	_tut_progress_bar.custom_minimum_size = Vector2(0.0, 6.0)
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color(0.16, 0.22, 0.30, 0.90)
	pb_bg.set_corner_radius_all(3)
	var pb_fill := StyleBoxFlat.new()
	pb_fill.bg_color = Color(0.22, 0.88, 0.56, 0.96)
	pb_fill.set_corner_radius_all(3)
	_tut_progress_bar.add_theme_stylebox_override("background", pb_bg)
	_tut_progress_bar.add_theme_stylebox_override("fill", pb_fill)
	tut_vbox.add_child(_tut_progress_bar)

	var ww_center := CenterContainer.new()
	ww_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(ww_center)

	_wrong_way_panel = PanelContainer.new()
	_wrong_way_style = StyleBoxFlat.new()
	_wrong_way_style.bg_color = Color(0.84, 0.14, 0.12, 0.94)
	_wrong_way_style.border_color = Color(1.0, 0.82, 0.30, 1.0)
	_wrong_way_style.set_border_width_all(2)
	_wrong_way_style.set_corner_radius_all(14)
	_wrong_way_style.content_margin_left = 18
	_wrong_way_style.content_margin_right = 18
	_wrong_way_style.content_margin_top = 4
	_wrong_way_style.content_margin_bottom = 4
	_wrong_way_panel.add_theme_stylebox_override("panel", _wrong_way_style)
	_wrong_way_panel.visible = false
	_wrong_way_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ww_center.add_child(_wrong_way_panel)

	_wrong_way_lbl = Label.new()
	_wrong_way_lbl.text = "WRONG WAY! TURN AROUND"
	_wrong_way_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wrong_way_lbl.add_theme_font_size_override("font_size", 14)
	_wrong_way_lbl.add_theme_color_override("font_color", Color.WHITE)
	_wrong_way_panel.add_child(_wrong_way_lbl)

	# Big high-contrast kid-friendly Action Callout ("SLOW DOWN! BRAKE!", "HOLD STILL!", etc.)
	var callout_center := CenterContainer.new()
	callout_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(callout_center)

	_callout_panel = PanelContainer.new()
	_callout_style = StyleBoxFlat.new()
	_callout_style.bg_color = Color(0.90, 0.44, 0.06, 0.96)
	_callout_style.border_color = Color(1.0, 0.92, 0.38, 1.0)
	_callout_style.set_border_width_all(3)
	_callout_style.set_corner_radius_all(18)
	_callout_style.content_margin_left = 26
	_callout_style.content_margin_right = 26
	_callout_style.content_margin_top = 8
	_callout_style.content_margin_bottom = 8
	_callout_panel.add_theme_stylebox_override("panel", _callout_style)
	_callout_panel.visible = false
	_callout_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	callout_center.add_child(_callout_panel)

	var callout_vbox := VBoxContainer.new()
	callout_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	callout_vbox.add_theme_constant_override("separation", 2)
	callout_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_panel.add_child(callout_vbox)

	_callout_rtl = RichTextLabel.new()
	_callout_rtl.bbcode_enabled = true
	_callout_rtl.fit_content = true
	_callout_rtl.scroll_active = false
	_callout_rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_callout_rtl.custom_minimum_size = Vector2(560.0, 44.0)
	_callout_rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_rtl.text = "[center][font_size=32][color=#FFFFFF]SLOW DOWN! BRAKE![/color][/font_size][/center]"
	_callout_rtl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	_callout_rtl.add_theme_constant_override("shadow_offset_y", 2)
	callout_vbox.add_child(_callout_rtl)

	_callout_sub_lbl = Label.new()
	_callout_sub_lbl.text = ""
	_callout_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout_sub_lbl.add_theme_font_size_override("font_size", 14)
	_callout_sub_lbl.add_theme_color_override("font_color", Color(1.0, 0.97, 0.84))
	callout_vbox.add_child(_callout_sub_lbl)


func _build_top_right_card() -> void:
	var panel := _make_glass_panel(12, 12, 8, 8)
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -14.0
	panel.offset_left = -354.0
	panel.offset_top = 12.0
	panel.offset_bottom = 96.0
	panel.custom_minimum_size = Vector2(336.0, 78.0)
	_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	panel.add_child(vbox)

	# Row 1: Speed + 4-dot Speed Governor tap button + Pause icon button
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	vbox.add_child(row1)

	_tr_speed_lbl = Label.new()
	_tr_speed_lbl.text = "0.0 u/s"
	_tr_speed_lbl.custom_minimum_size = Vector2(82.0, 0.0)
	_tr_speed_lbl.add_theme_font_size_override("font_size", 17)
	_tr_speed_lbl.add_theme_color_override("font_color", TEXT_PRIMARY)
	row1.add_child(_tr_speed_lbl)

	_tr_gov_dots = GovernorDotsWidget.new()
	_tr_gov_dots.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row1.add_child(_tr_gov_dots)

	_tr_gov_btn = _make_pill_button("45% Cruiser", Color(0.14, 0.24, 0.36, 0.90), Color(0.34, 0.72, 0.96, 0.70))
	_tr_gov_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tr_gov_btn.pressed.connect(func() -> void: touch_governor_pressed.emit())
	row1.add_child(_tr_gov_btn)

	_tr_pause_btn = _make_pill_button("||", Color(0.16, 0.20, 0.28, 0.92), Color(0.62, 0.72, 0.86, 0.55))
	_tr_pause_btn.custom_minimum_size = Vector2(34.0, 24.0)
	_tr_pause_btn.pressed.connect(func() -> void: touch_pause_pressed.emit())
	row1.add_child(_tr_pause_btn)

	# Row 2: Camera badge button + Input Source
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	vbox.add_child(row2)

	_tr_cam_btn = _make_pill_button("[C] Fixed Overhead", Color(0.12, 0.18, 0.26, 0.88), Color(0.46, 0.58, 0.72, 0.50))
	_tr_cam_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tr_cam_btn.pressed.connect(func() -> void: touch_camera_pressed.emit())
	row2.add_child(_tr_cam_btn)

	_tr_input_lbl = Label.new()
	_tr_input_lbl.text = "KEYBOARD"
	_tr_input_lbl.add_theme_font_size_override("font_size", 11)
	_tr_input_lbl.add_theme_color_override("font_color", COLOR_CYAN)
	row2.add_child(_tr_input_lbl)

	# Row 3: FPS / frame time
	_tr_perf_lbl = Label.new()
	_tr_perf_lbl.text = "60 FPS | 16.7 ms"
	_tr_perf_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tr_perf_lbl.add_theme_font_size_override("font_size", 11)
	_tr_perf_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	vbox.add_child(_tr_perf_lbl)


func _build_bottom_gimbals_and_touch() -> void:
	_throttle_gimbal = GimbalWidget.new(true)
	_throttle_gimbal.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_throttle_gimbal.offset_left = 16.0
	_throttle_gimbal.offset_right = 192.0
	_throttle_gimbal.offset_bottom = -14.0
	_throttle_gimbal.offset_top = -190.0
	_root.add_child(_throttle_gimbal)

	_steer_gimbal = GimbalWidget.new(false)
	_steer_gimbal.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_steer_gimbal.offset_right = -16.0
	_steer_gimbal.offset_left = -192.0
	_steer_gimbal.offset_bottom = -14.0
	_steer_gimbal.offset_top = -190.0
	_root.add_child(_steer_gimbal)

	# Large thumb-reachable Touch Power-Up button above right gimbal
	# Driven strictly by _handle_multitouch_event() so finger lift never double-fires via Button.pressed.
	_touch_powerup_btn = Button.new()
	_touch_powerup_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_touch_powerup_btn.offset_right = -16.0
	_touch_powerup_btn.offset_left = -182.0
	_touch_powerup_btn.offset_bottom = -230.0
	_touch_powerup_btn.offset_top = -288.0
	_touch_powerup_btn.custom_minimum_size = Vector2(166.0, 58.0)
	_touch_powerup_btn.focus_mode = Control.FOCUS_NONE
	_touch_powerup_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_powerup_btn.visible = false
	_touch_powerup_style = StyleBoxFlat.new()
	_touch_powerup_style.bg_color = Color(0.10, 0.14, 0.20, 0.84)
	_touch_powerup_style.border_color = Color(0.48, 0.60, 0.74, 0.55)
	_touch_powerup_style.set_border_width_all(2)
	_touch_powerup_style.set_corner_radius_all(16)
	_touch_powerup_btn.add_theme_stylebox_override("normal", _touch_powerup_style)
	_touch_powerup_btn.add_theme_stylebox_override("hover", _touch_powerup_style)
	_touch_powerup_btn.add_theme_stylebox_override("pressed", _touch_powerup_style)
	_root.add_child(_touch_powerup_btn)

	var pu_hbox := HBoxContainer.new()
	pu_hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	pu_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	pu_hbox.add_theme_constant_override("separation", 8)
	pu_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_powerup_btn.add_child(pu_hbox)

	_touch_powerup_icon = PowerupIconWidget.new(32.0)
	pu_hbox.add_child(_touch_powerup_icon)

	_touch_powerup_lbl = Label.new()
	_touch_powerup_lbl.text = "POWER-UP"
	_touch_powerup_lbl.add_theme_font_size_override("font_size", 14)
	_touch_powerup_lbl.add_theme_color_override("font_color", Color.WHITE)
	pu_hbox.add_child(_touch_powerup_lbl)


func _build_bottom_center_stack() -> void:
	var stack := VBoxContainer.new()
	stack.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	stack.grow_horizontal = Control.GROW_DIRECTION_BOTH
	stack.grow_vertical = Control.GROW_DIRECTION_BEGIN
	stack.offset_left = -310.0
	stack.offset_right = 310.0
	stack.offset_top = -120.0
	stack.offset_bottom = -6.0
	stack.alignment = BoxContainer.ALIGNMENT_END
	stack.add_theme_constant_override("separation", 6)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(stack)

	# 1. 1P Held Power-Up Card (desktop only; hidden during touch mode and Lessons 1-5)
	var pu_center := CenterContainer.new()
	pu_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(pu_center)

	_powerup_panel = _make_glass_panel(14, 14, 6, 6)
	_powerup_style = (_powerup_panel.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
	_powerup_style.set_border_width_all(2)
	_powerup_panel.add_theme_stylebox_override("panel", _powerup_style)
	_powerup_panel.custom_minimum_size = Vector2(268.0, 48.0)
	_powerup_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pu_center.add_child(_powerup_panel)

	var pu_row := HBoxContainer.new()
	pu_row.add_theme_constant_override("separation", 10)
	pu_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_powerup_panel.add_child(pu_row)

	_powerup_icon = PowerupIconWidget.new(32.0)
	_powerup_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pu_row.add_child(_powerup_icon)

	var pu_text := VBoxContainer.new()
	pu_text.add_theme_constant_override("separation", 1)
	pu_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pu_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pu_row.add_child(pu_text)

	_powerup_name_lbl = Label.new()
	_powerup_name_lbl.text = "READY"
	_powerup_name_lbl.add_theme_font_size_override("font_size", 14)
	_powerup_name_lbl.add_theme_color_override("font_color", Color.WHITE)
	pu_text.add_child(_powerup_name_lbl)

	_powerup_hint_lbl = Label.new()
	_powerup_hint_lbl.text = "[SPACE] / [A] USE"
	_powerup_hint_lbl.add_theme_font_size_override("font_size", 11)
	_powerup_hint_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	pu_text.add_child(_powerup_hint_lbl)

	# 3. 2-4P Shared-Screen Player Cards
	_mp_cards_hbox = HBoxContainer.new()
	_mp_cards_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_mp_cards_hbox.add_theme_constant_override("separation", 8)
	_mp_cards_hbox.visible = false
	_mp_cards_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_mp_cards_hbox)

	for slot: int in range(4):
		var mp_panel := _make_glass_panel(10, 10, 6, 6)
		var mp_style := (mp_panel.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
		mp_style.set_border_width_all(2)
		mp_panel.add_theme_stylebox_override("panel", mp_style)
		mp_panel.custom_minimum_size = Vector2(142.0, 56.0)
		mp_panel.visible = false
		mp_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mp_cards_hbox.add_child(mp_panel)

		var mv := VBoxContainer.new()
		mv.add_theme_constant_override("separation", 2)
		mv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mp_panel.add_child(mv)

		var mh1 := HBoxContainer.new()
		mh1.add_theme_constant_override("separation", 6)
		mh1.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mv.add_child(mh1)

		var n_lbl := Label.new()
		n_lbl.text = "P%d" % (slot + 1)
		n_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n_lbl.clip_text = true
		n_lbl.add_theme_font_size_override("font_size", 12)
		mh1.add_child(n_lbl)

		var r_lbl := Label.new()
		r_lbl.text = "1ST"
		r_lbl.add_theme_font_size_override("font_size", 12)
		r_lbl.add_theme_color_override("font_color", COLOR_GOLD)
		mh1.add_child(r_lbl)

		var mh2 := HBoxContainer.new()
		mh2.add_theme_constant_override("separation", 6)
		mh2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mv.add_child(mh2)

		var l_lbl := Label.new()
		l_lbl.text = "L1/3"
		l_lbl.add_theme_font_size_override("font_size", 11)
		l_lbl.add_theme_color_override("font_color", TEXT_PRIMARY)
		mh2.add_child(l_lbl)

		var pi := PowerupIconWidget.new(18.0)
		pi.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mh2.add_child(pi)

		var pl := Label.new()
		pl.text = "---"
		pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pl.clip_text = true
		pl.add_theme_font_size_override("font_size", 10)
		pl.add_theme_color_override("font_color", TEXT_MUTED)
		mh2.add_child(pl)

		_mp_cards.append({
			"panel": mp_panel,
			"style": mp_style,
			"name_lbl": n_lbl,
			"rank_lbl": r_lbl,
			"lap_lbl": l_lbl,
			"pu_icon": pi,
			"pu_lbl": pl,
		})

	# 4. Desktop Controls Hint Strip
	var hint_center := CenterContainer.new()
	hint_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(hint_center)

	_hint_panel = _make_glass_panel(12, 12, 2, 2)
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_center.add_child(_hint_panel)

	_hint_lbl = Label.new()
	_hint_lbl.text = "W/S Throttle  |  A/D Steer (Blue=L, Orange=R)  |  SPACE Item  |  1-4/G Speed  |  C Cam  |  R Reset"
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_font_size_override("font_size", 11)
	_hint_lbl.add_theme_color_override("font_color", Color(0.80, 0.88, 0.96))
	_hint_panel.add_child(_hint_lbl)


func _build_countdown_overlay() -> void:
	_countdown_panel = PanelContainer.new()
	_countdown_panel.set_anchors_preset(Control.PRESET_CENTER)
	_countdown_panel.offset_left = -120.0
	_countdown_panel.offset_right = 120.0
	_countdown_panel.offset_top = -82.0
	_countdown_panel.offset_bottom = 82.0
	_countdown_panel.custom_minimum_size = Vector2(240.0, 164.0)
	_countdown_panel.visible = false
	_countdown_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_countdown_style = StyleBoxFlat.new()
	_countdown_style.bg_color = Color(0.82, 0.20, 0.16, 0.94)
	_countdown_style.border_color = Color(1.0, 0.86, 0.34, 1.0)
	_countdown_style.set_border_width_all(4)
	_countdown_style.set_corner_radius_all(28)
	_countdown_style.content_margin_left = 20
	_countdown_style.content_margin_right = 20
	_countdown_style.content_margin_top = 12
	_countdown_style.content_margin_bottom = 12
	_countdown_panel.add_theme_stylebox_override("panel", _countdown_style)
	_root.add_child(_countdown_panel)

	var cv := VBoxContainer.new()
	cv.alignment = BoxContainer.ALIGNMENT_CENTER
	cv.add_theme_constant_override("separation", 2)
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_countdown_panel.add_child(cv)

	_countdown_num_lbl = Label.new()
	_countdown_num_lbl.text = "3"
	_countdown_num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_num_lbl.add_theme_font_size_override("font_size", 74)
	_countdown_num_lbl.add_theme_color_override("font_color", Color.WHITE)
	cv.add_child(_countdown_num_lbl)

	_countdown_sub_lbl = Label.new()
	_countdown_sub_lbl.text = "GET READY!"
	_countdown_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_sub_lbl.add_theme_font_size_override("font_size", 16)
	_countdown_sub_lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.82))
	cv.add_child(_countdown_sub_lbl)


# ==============================================================================
# HELPERS
# ==============================================================================

func _make_glass_panel(ml: int = 12, mr: int = 12, mt: int = 8, mb: int = 8) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.border_color = PANEL_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(12)
	style.content_margin_left = ml
	style.content_margin_right = mr
	style.content_margin_top = mt
	style.content_margin_bottom = mb
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _make_pill_button(label_text: String, bg: Color, border: Color) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", Color.WHITE)
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 8
	normal.content_margin_right = 8
	normal.content_margin_top = 3
	normal.content_margin_bottom = 3
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.14)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.12)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	return btn


static func _find_primary_kart(world: RaceWorld) -> KartPhysics.KartState:
	for k: KartPhysics.KartState in world.karts:
		if k.control_type == SimConstants.ControlType.HUMAN:
			return k
	return world.karts[0]


static func _read_prop(source: Variant, key: String, fallback: Variant) -> Variant:
	if source == null:
		return fallback
	if source is Dictionary:
		var d: Dictionary = source as Dictionary
		return d.get(key, fallback)
	if source is Object:
		var obj: Object = source as Object
		var val: Variant = obj.get(key)
		if val != null:
			return val
	return fallback


static func _format_time(seconds: float) -> String:
	var s: float = maxf(seconds, 0.0)
	var mins: int = int(floor(s / 60.0))
	var secs: int = int(floor(fmod(s, 60.0)))
	var tenths: int = int(floor(fmod(s * 10.0, 10.0)))
	return "%02d:%02d.%d" % [mins, secs, tenths]


static func _ordinal(rank_num: int) -> String:
	match rank_num:
		1:
			return "1ST"
		2:
			return "2ND"
		3:
			return "3RD"
		_:
			return "%dTH" % rank_num


static func _short_powerup_name(kind: SimConstants.PowerupType) -> String:
	match kind:
		SimConstants.PowerupType.TURBO_STAR:
			return "TURBO"
		SimConstants.PowerupType.BUBBLE_SHIELD:
			return "BUBBLE"
		SimConstants.PowerupType.CONFETTI_SLOW:
			return "CONFETTI"
		SimConstants.PowerupType.FRIENDLY_MAGNET:
			return "MAGNET"
		_:
			return "---"


static func _powerup_accent_color(kind: SimConstants.PowerupType) -> Color:
	match kind:
		SimConstants.PowerupType.TURBO_STAR:
			return Color(1.0, 0.84, 0.20, 0.96)
		SimConstants.PowerupType.BUBBLE_SHIELD:
			return Color(0.32, 0.86, 1.0, 0.96)
		SimConstants.PowerupType.CONFETTI_SLOW:
			return Color(0.98, 0.40, 0.68, 0.96)
		SimConstants.PowerupType.FRIENDLY_MAGNET:
			return Color(0.64, 0.56, 1.0, 0.96)
		_:
			return PANEL_BORDER
