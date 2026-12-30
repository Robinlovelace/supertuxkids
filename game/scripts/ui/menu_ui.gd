class_name MenuUI
extends CanvasLayer

## Kid-friendly Menu, RC School Picker, Race Setup, T12 Calibration Wizard,
## LAN Wi-Fi Lobby, Pause, Podium/Lesson Results, and Parent Corner UI.
##
## Built 100% procedurally in static-typed GDScript (zero external .tscn or font
## assets) using frosted dark translucent glass cards matching HudOverlay.
## Zero tight coupling to app_main.gd: emits clean signals for every action and
## exposes show_screen(screen_name, context) / hide_all() plus live update hooks.

# ==============================================================================
# SIGNALS (CONSUMED BY app_main.gd)
# ==============================================================================

signal start_lesson(lesson_id: int)
signal start_race(config: Dictionary)
signal open_calibration()
signal save_calibration(profile_dict: Dictionary)
signal close_calibration()
signal lan_host_requested(player_name: String, track_id: String, governor_idx: int)
signal lan_join_requested(ip: String, port: int, player_name: String)
signal lan_lobby_config_changed(track_id: String, governor_idx: int)
signal lan_start_match()
signal lan_leave()
signal resume_requested()
signal restart_requested()
signal return_to_title()
signal parent_settings_changed(settings: Dictionary)

# Supplementary convenience signals
signal camera_cycle_requested()
signal reset_progress_requested()
signal calibration_action(action: String, payload: Dictionary)
signal ui_button_clicked()

# ==============================================================================
# VISUAL THEME CONSTANTS
# ==============================================================================

const PANEL_BG := Color(0.08, 0.11, 0.16, 0.86)
const CARD_BG := Color(0.11, 0.15, 0.22, 0.90)
const PANEL_BORDER := Color(0.56, 0.68, 0.84, 0.36)
const TEXT_PRIMARY := Color(0.96, 0.98, 1.0)
const TEXT_MUTED := Color(0.70, 0.79, 0.90)

const ACCENT_GREEN := Color(0.14, 0.66, 0.38)
const ACCENT_BLUE := Color(0.16, 0.50, 0.88)
const ACCENT_ORANGE := Color(0.90, 0.46, 0.12)
const ACCENT_TEAL := Color(0.12, 0.58, 0.64)
const ACCENT_VIOLET := Color(0.38, 0.36, 0.76)
const ACCENT_SLATE := Color(0.20, 0.26, 0.36)
const ACCENT_RED := Color(0.78, 0.22, 0.20)
const ACCENT_GOLD := Color(1.0, 0.82, 0.22)
const DEFAULT_LAN_NAMES: Array[String] = ["Tux", "Penny", "Wilber", "Puffy"]

const LESSON_CATALOG: Array[Dictionary] = [
	{
		"id": 1,
		"title": "1. Straight and Stop",
		"desc": "Push the left stick slowly and stop inside 3 green star pads.",
		"tag": "25% Turtle  |  Throttle",
		"color": Color(0.18, 0.78, 0.46),
	},
	{
		"id": 2,
		"title": "2. Gentle Corners",
		"desc": "Hold smooth partial steering arcs to collect 8 curving gold stars.",
		"tag": "25-45%  |  Smooth Steer",
		"color": Color(0.22, 0.66, 0.98),
	},
	{
		"id": 3,
		"title": "3. The Flip!",
		"desc": "Drive toward you through foam gates! Follow Blue & Orange car colours.",
		"tag": "Headlights & Flip!",
		"color": Color(0.96, 0.46, 0.14),
	},
	{
		"id": 4,
		"title": "4. Figure-8 Mastery",
		"desc": "Flow smoothly through 3 continuous away-and-toward Figure-8 laps.",
		"tag": "45% Cruiser  |  Flow",
		"color": Color(0.62, 0.44, 0.96),
	},
	{
		"id": 5,
		"title": "5. Cone Slalom & Garage",
		"desc": "Weave around soft foam cones and park neatly inside the blue garage.",
		"tag": "Precision Park",
		"color": Color(0.14, 0.72, 0.74),
	},
	{
		"id": 6,
		"title": "6. Backyard Fun Race",
		"desc": "3-lap race vs Penny & Wilber with power-ups for your Junior Tux Driver badge!",
		"tag": "Junior Tux Driver",
		"color": Color(0.96, 0.72, 0.14),
	},
]

const TRACK_CATALOG: Array[Dictionary] = [
	{
		"id": "backyard_oval",
		"name": "Backyard Oval",
		"desc": "Wide sunlit driveway oval (6.5u road) - best for beginners!",
		"swatch": Color(0.28, 0.74, 0.36),
	},
	{
		"id": "backyard_figure8",
		"name": "Backyard Figure-8",
		"desc": "Crossing Figure-8 loop for continuous orientation mastery.",
		"swatch": Color(0.94, 0.42, 0.22),
	},
	{
		"id": "sunny_park",
		"name": "Sunny Park Courtyard",
		"desc": "Terracotta plaza, sparkling fountain island & boost pads.",
		"swatch": Color(0.18, 0.74, 0.78),
	},
	{
		"id": "toyroom_circuit",
		"name": "Toyroom Circuit",
		"desc": "Honey-oak floor, giant building blocks & checkered straight.",
		"swatch": Color(0.98, 0.74, 0.18),
	},
]


# ==============================================================================
# CUSTOM PROCEDURAL VECTOR WIDGETS (ZERO MISSING GLYPHS)
# ==============================================================================

class MenuStarRow:
	extends Control
	var total_stars: int = 3
	var earned_stars: int = 0
	var star_radius: float = 12.0
	var spacing: float = 28.0

	func _init(p_total: int = 3, p_radius: float = 12.0, p_spacing: float = 28.0) -> void:
		total_stars = maxi(p_total, 1)
		star_radius = p_radius
		spacing = p_spacing
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_update_size()

	func _update_size() -> void:
		custom_minimum_size = Vector2(
			float(total_stars - 1) * spacing + star_radius * 2.4,
			star_radius * 2.4
		)

	func set_stars(p_earned: int, p_total: int = 3) -> void:
		total_stars = maxi(p_total, 1)
		earned_stars = clampi(p_earned, 0, total_stars)
		_update_size()
		queue_redraw()

	func _draw() -> void:
		var cy: float = size.y * 0.5
		var start_x: float = star_radius * 1.2
		for i: int in range(total_stars):
			var cx: float = start_x + float(i) * spacing
			var pts := PackedVector2Array()
			for k: int in range(10):
				var ang: float = -PI * 0.5 + float(k) * PI * 0.2
				var r: float = star_radius if (k % 2 == 0) else star_radius * 0.46
				pts.append(Vector2(cx + cos(ang) * r, cy + sin(ang) * r))
			var filled: bool = i < earned_stars
			if filled:
				draw_circle(Vector2(cx, cy), star_radius * 1.2, Color(1.0, 0.80, 0.14, 0.22))
			draw_colored_polygon(
				pts,
				Color(1.0, 0.84, 0.22) if filled else Color(0.20, 0.26, 0.36, 0.85)
			)
			var lp := pts.duplicate()
			lp.append(pts[0])
			draw_polyline(
				lp,
				Color(1.0, 0.96, 0.72) if filled else Color(0.45, 0.55, 0.68, 0.65),
				1.6,
				true
			)


class TuxEmblemWidget:
	extends Control
	var _pill_style: StyleBoxFlat

	func _init() -> void:
		custom_minimum_size = Vector2(216.0, 78.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pill_style = StyleBoxFlat.new()
		_pill_style.bg_color = Color(0.07, 0.13, 0.24, 0.96)
		_pill_style.border_color = Color(1.0, 0.82, 0.22, 0.96)
		_pill_style.set_border_width_all(2)
		_pill_style.set_corner_radius_all(14)

	static func _ellipse_points(center: Vector2, rx: float, ry: float, segs: int = 24) -> PackedVector2Array:
		var pts := PackedVector2Array()
		for i: int in range(segs):
			var ang: float = TAU * float(i) / float(segs)
			pts.append(Vector2(center.x + cos(ang) * rx, center.y + sin(ang) * ry))
		return pts

	func _draw() -> void:
		var cx_all: float = size.x * 0.5
		var cy: float = size.y * 0.5

		# Left: cute vector Tux penguin face inside a sunny sky medal
		var face_c := Vector2(cx_all - 54.0, cy)
		draw_circle(face_c, 35.0, Color(0.24, 0.72, 0.98, 0.22))
		draw_circle(face_c, 31.5, Color(0.24, 0.72, 0.98, 0.95))
		draw_arc(face_c, 31.5, 0.0, TAU, 36, Color(1.0, 1.0, 1.0, 0.95), 2.4, true)

		# Little spiky penguin tuft on crown
		var tuft := PackedVector2Array([
			face_c + Vector2(-4.5, -21.0),
			face_c + Vector2(-1.0, -28.0),
			face_c + Vector2(2.5, -22.5),
			face_c + Vector2(6.5, -27.0),
			face_c + Vector2(7.0, -20.5),
		])
		draw_colored_polygon(tuft, Color(0.09, 0.12, 0.18))

		# Glossy black Tux head oval
		draw_colored_polygon(_ellipse_points(face_c + Vector2(0.0, 1.0), 22.5, 21.5, 28), Color(0.09, 0.12, 0.18))
		draw_arc(face_c + Vector2(0.0, -2.0), 17.0, -PI * 0.80, -PI * 0.20, 16, Color(0.32, 0.40, 0.52, 0.70), 2.0, true)

		# Snowy white lower cheeks / face mask
		draw_colored_polygon(_ellipse_points(face_c + Vector2(-8.8, 8.5), 10.2, 8.6, 20), Color(0.98, 0.99, 1.0))
		draw_colored_polygon(_ellipse_points(face_c + Vector2(8.8, 8.5), 10.2, 8.6, 20), Color(0.98, 0.99, 1.0))
		draw_colored_polygon(_ellipse_points(face_c + Vector2(0.0, 11.5), 13.5, 7.6, 20), Color(0.98, 0.99, 1.0))

		# Soft rosy cheeks
		draw_colored_polygon(_ellipse_points(face_c + Vector2(-14.5, 10.5), 3.0, 1.8, 12), Color(1.0, 0.55, 0.64, 0.65))
		draw_colored_polygon(_ellipse_points(face_c + Vector2(14.5, 10.5), 3.0, 1.8, 12), Color(1.0, 0.55, 0.64, 0.65))

		# Red racing goggles strap, frames, reflective icy lenses & friendly eyes
		draw_rect(Rect2(face_c + Vector2(-23.0, -7.0), Vector2(46.0, 7.0)), Color(0.56, 0.10, 0.14), true)
		draw_rect(Rect2(face_c + Vector2(-4.5, -6.0), Vector2(9.0, 5.2)), Color(0.86, 0.12, 0.18), true)
		var leye: Vector2 = face_c + Vector2(-10.2, -3.5)
		var reye: Vector2 = face_c + Vector2(10.2, -3.5)
		for ec: Vector2 in [leye, reye]:
			draw_circle(ec, 9.6, Color(0.94, 0.16, 0.24))
			draw_arc(ec, 9.6, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.95), 1.6, true)
			draw_circle(ec, 6.8, Color(0.84, 0.96, 1.0))
		# Friendly pupils + eye sparkles
		draw_circle(leye + Vector2(1.2, 0.5), 3.1, Color(0.06, 0.09, 0.16))
		draw_circle(reye + Vector2(-1.2, 0.5), 3.1, Color(0.06, 0.09, 0.16))
		draw_circle(leye + Vector2(2.3, -0.8), 1.2, Color.WHITE)
		draw_circle(reye + Vector2(-0.1, -0.8), 1.2, Color.WHITE)
		# Diagonal lens glints
		draw_line(leye + Vector2(-4.6, -2.5), leye + Vector2(-1.5, -5.0), Color(1.0, 1.0, 1.0, 0.92), 1.8, true)
		draw_line(reye + Vector2(-4.6, -2.5), reye + Vector2(-1.5, -5.0), Color(1.0, 1.0, 1.0, 0.92), 1.8, true)

		# Bright orange smiling penguin beak
		var beak_lower := PackedVector2Array([
			face_c + Vector2(-8.2, 9.5),
			face_c + Vector2(0.0, 18.2),
			face_c + Vector2(8.2, 9.5),
		])
		draw_colored_polygon(beak_lower, Color(0.90, 0.36, 0.04))
		var beak_upper := PackedVector2Array([
			face_c + Vector2(-10.5, 8.2),
			face_c + Vector2(0.0, 1.5),
			face_c + Vector2(10.5, 8.2),
			face_c + Vector2(0.0, 14.8),
		])
		draw_colored_polygon(beak_upper, Color(1.0, 0.58, 0.06))
		var beak_outline := beak_upper.duplicate()
		beak_outline.append(beak_upper[0])
		draw_polyline(beak_outline, Color(0.84, 0.30, 0.04), 1.3, true)
		draw_colored_polygon(_ellipse_points(face_c + Vector2(0.0, 6.2), 4.2, 1.6, 12), Color(1.0, 0.84, 0.36, 0.88))

		# Right: bold STK pill badge
		var pill_rect := Rect2(Vector2(cx_all - 6.0, cy - 22.0), Vector2(106.0, 44.0))
		draw_style_box(_pill_style, pill_rect)
		var font: Font = ThemeDB.fallback_font
		draw_string(
			font,
			Vector2(pill_rect.position.x, pill_rect.position.y + 27.0),
			"STK",
			HORIZONTAL_ALIGNMENT_CENTER,
			pill_rect.size.x,
			24,
			Color(1.0, 0.86, 0.28)
		)
		draw_string(
			font,
			Vector2(pill_rect.position.x, pill_rect.position.y + 39.0),
			"TUX RACING",
			HORIZONTAL_ALIGNMENT_CENTER,
			pill_rect.size.x,
			9,
			Color(0.76, 0.90, 1.0)
		)


class RacingStripeBar:
	extends Control
	func _init() -> void:
		custom_minimum_size = Vector2(260.0, 6.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var seg_w: float = size.x * 0.25
		var cols: Array[Color] = [
			Color(0.94, 0.22, 0.20),
			Color(0.18, 0.56, 0.98),
			Color(0.98, 0.80, 0.14),
			Color(0.18, 0.80, 0.40),
		]
		for i: int in range(4):
			draw_rect(Rect2(Vector2(float(i) * seg_w, 0.0), Vector2(seg_w - 3.0, size.y)), cols[i], true)


class AxisBarsWidget:
	extends Control
	var active_axes: PackedFloat32Array = PackedFloat32Array()
	var axis_min: PackedFloat32Array = PackedFloat32Array()
	var axis_max: PackedFloat32Array = PackedFloat32Array()
	var rest_values: PackedFloat32Array = PackedFloat32Array()
	var throttle_axis: int = -1
	var steer_axis: int = -1

	func _init() -> void:
		custom_minimum_size = Vector2(360.0, 212.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		active_axes.resize(8)
		axis_min.resize(8)
		axis_max.resize(8)
		rest_values.resize(8)

	func update_axes(
		p_active: PackedFloat32Array,
		p_min: PackedFloat32Array,
		p_max: PackedFloat32Array,
		p_rest: PackedFloat32Array,
		p_thr_axis: int,
		p_str_axis: int
	) -> void:
		active_axes = p_active
		axis_min = p_min
		axis_max = p_max
		rest_values = p_rest
		throttle_axis = p_thr_axis
		steer_axis = p_str_axis
		queue_redraw()

	func _draw() -> void:
		var font: Font = ThemeDB.fallback_font
		var count: int = mini(maxi(active_axes.size(), 4), 8)
		var row_h: float = size.y / float(count)
		var bar_left: float = 76.0
		var bar_w: float = maxf(size.x - bar_left - 56.0, 80.0)

		for i: int in range(count):
			var y: float = float(i) * row_h
			var cy: float = y + row_h * 0.5
			var val: float = clampf(active_axes[i], -1.0, 1.0) if i < active_axes.size() else 0.0
			var lo: float = clampf(axis_min[i], -1.0, 1.0) if i < axis_min.size() else val
			var hi: float = clampf(axis_max[i], -1.0, 1.0) if i < axis_max.size() else val
			var rest: float = clampf(rest_values[i], -1.0, 1.0) if i < rest_values.size() else 0.0

			var tag: String = "CH %d" % (i + 1)
			var tag_col: Color = TEXT_MUTED
			if i == throttle_axis:
				tag = "CH %d THR" % (i + 1)
				tag_col = Color(0.42, 0.96, 0.60)
			elif i == steer_axis:
				tag = "CH %d STR" % (i + 1)
				tag_col = Color(1.0, 0.70, 0.28)
			draw_string(font, Vector2(2.0, cy + 4.0), tag, HORIZONTAL_ALIGNMENT_LEFT, 72.0, 11, tag_col)

			# Background bar track
			var bar_rect := Rect2(Vector2(bar_left, cy - 7.0), Vector2(bar_w, 14.0))
			draw_rect(bar_rect, Color(0.06, 0.09, 0.14, 0.94), true)
			draw_rect(bar_rect, Color(0.36, 0.46, 0.58, 0.55), false, 1.0)

			# Measured [min, max] span highlight
			var lo_x: float = bar_left + (lo * 0.5 + 0.5) * bar_w
			var hi_x: float = bar_left + (hi * 0.5 + 0.5) * bar_w
			if hi_x > lo_x + 1.0:
				var span_col: Color = Color(0.20, 0.76, 0.46, 0.34) if i == throttle_axis else (
					Color(0.96, 0.56, 0.16, 0.36) if i == steer_axis else Color(0.24, 0.66, 0.96, 0.28)
				)
				draw_rect(Rect2(Vector2(lo_x, cy - 6.0), Vector2(hi_x - lo_x, 12.0)), span_col, true)

			# Centre + rest ticks
			var mid_x: float = bar_left + bar_w * 0.5
			draw_line(Vector2(mid_x, cy - 7.0), Vector2(mid_x, cy + 7.0), Color(0.70, 0.78, 0.88, 0.40), 1.0)
			var rest_x: float = bar_left + (rest * 0.5 + 0.5) * bar_w
			draw_line(Vector2(rest_x, cy - 6.0), Vector2(rest_x, cy + 6.0), Color(1.0, 0.86, 0.30, 0.70), 1.5)

			# Live needle dot
			var val_x: float = bar_left + (val * 0.5 + 0.5) * bar_w
			var dot_col: Color = Color(0.34, 0.96, 0.62) if i == throttle_axis else (
				Color(1.0, 0.68, 0.24) if i == steer_axis else Color(0.92, 0.97, 1.0)
			)
			draw_circle(Vector2(val_x, cy), 5.0, dot_col)

			draw_string(
				font,
				Vector2(bar_left + bar_w + 6.0, cy + 4.0),
				"%+.2f" % val,
				HORIZONTAL_ALIGNMENT_RIGHT,
				46.0,
				11,
				TEXT_PRIMARY
			)


class DualGimbalPreviewWidget:
	extends Control
	var throttle_val: float = 0.0
	var raw_throttle: float = 0.0
	var steer_val: float = 0.0
	var raw_steer: float = 0.0
	var _box: StyleBoxFlat

	func _init() -> void:
		custom_minimum_size = Vector2(310.0, 146.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box = StyleBoxFlat.new()
		_box.bg_color = Color(0.05, 0.08, 0.13, 0.96)
		_box.border_color = Color(0.46, 0.58, 0.72, 0.58)
		_box.set_border_width_all(1)
		_box.set_corner_radius_all(12)

	func set_values(p_thr: float, p_raw_thr: float, p_str: float, p_raw_str: float) -> void:
		throttle_val = clampf(p_thr, -1.0, 1.0)
		raw_throttle = clampf(p_raw_thr, -1.0, 1.0)
		steer_val = clampf(p_str, -1.0, 1.0)
		raw_steer = clampf(p_raw_str, -1.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		var font: Font = ThemeDB.fallback_font
		var gap: float = 16.0
		var box_w: float = (size.x - gap) * 0.5
		var box_h: float = size.y
		_draw_one(Rect2(Vector2.ZERO, Vector2(box_w, box_h)), true, throttle_val, raw_throttle, font)
		_draw_one(Rect2(Vector2(box_w + gap, 0.0), Vector2(box_w, box_h)), false, steer_val, raw_steer, font)

	func _draw_one(rect: Rect2, is_thr: bool, val: float, raw_v: float, font: Font) -> void:
		draw_style_box(_box, rect)
		var title: String = "THROTTLE" if is_thr else "STEER (L/R)"
		draw_string(font, Vector2(rect.position.x, rect.position.y + 16.0), title, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 11, TEXT_PRIMARY)

		var well := Rect2(rect.position + Vector2(12.0, 22.0), rect.size - Vector2(24.0, 34.0))
		var cx: float = well.position.x + well.size.x * 0.5
		var cy: float = well.position.y + well.size.y * 0.5
		draw_arc(Vector2(cx, cy), minf(well.size.x, well.size.y) * 0.42, 0.0, TAU, 28, Color(0.54, 0.66, 0.80, 0.22), 1.2, true)

		if is_thr:
			draw_rect(Rect2(Vector2(cx - 14.0, well.position.y), Vector2(28.0, well.size.y * 0.5)), Color(0.18, 0.82, 0.44, 0.26), true)
			draw_rect(Rect2(Vector2(cx - 14.0, cy), Vector2(28.0, well.size.y * 0.5)), Color(0.96, 0.60, 0.14, 0.26), true)
			draw_line(Vector2(well.position.x, cy), Vector2(well.end.x, cy), Color(0.80, 0.88, 0.96, 0.45), 1.2)
			draw_string(font, Vector2(rect.position.x, well.position.y + 11.0), "FWD", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 9, Color(0.55, 0.96, 0.68, 0.85))
			draw_string(font, Vector2(rect.position.x, well.end.y - 2.0), "REV", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 9, Color(1.0, 0.74, 0.36, 0.85))
		else:
			draw_rect(Rect2(Vector2(well.position.x, cy - 14.0), Vector2(well.size.x * 0.5, 28.0)), Color(0.15, 0.56, 0.98, 0.32), true)
			draw_rect(Rect2(Vector2(cx, cy - 14.0), Vector2(well.size.x * 0.5, 28.0)), Color(0.98, 0.52, 0.12, 0.34), true)
			draw_line(Vector2(cx, well.position.y), Vector2(cx, well.end.y), Color(0.80, 0.88, 0.96, 0.45), 1.2)

		var tx: float = well.size.x * 0.40
		var ty: float = well.size.y * 0.40
		var pos: Vector2 = Vector2(cx, cy - val * ty) if is_thr else Vector2(cx + val * tx, cy)
		var rpos: Vector2 = Vector2(cx, cy - raw_v * ty) if is_thr else Vector2(cx + raw_v * tx, cy)
		if absf(raw_v - val) > 0.03:
			draw_arc(rpos, 9.5, 0.0, TAU, 20, Color(1.0, 0.86, 0.30, 0.65), 1.5, true)
		var accent: Color = Color(0.24, 0.90, 0.54) if is_thr else (Color(0.26, 0.76, 1.0) if val < 0.0 else Color(1.0, 0.58, 0.16))
		draw_circle(pos, 8.0, Color.WHITE)
		draw_arc(pos, 8.4, 0.0, TAU, 20, accent, 2.2, true)


# ==============================================================================
# STATE & SCREEN CONTAINERS
# ==============================================================================

var _root: Control
var _backdrop: ColorRect
var _screens: Dictionary = {}  # String -> Control
var _current_screen: String = ""

# Persistent UI state mirrored from progress / parent settings
var _lesson_stars: Array[int] = [0, 0, 0, 0, 0, 0]
var _junior_driver_badge: bool = false
var _parent_settings: Dictionary = {
	"speed_cap_ceiling": 3,
	"unlock_all": false,
	"turn_arcs_override": "auto",
	"family_catchup_default": false,
	"touch_gimbals_mode": "auto",
	"audio_volume": 0.75,
	"audio_muted": false,
	"voice_coach_enabled": true,
	"voice_backend_label": "",
}

# Title screen refs
var _title_ctrl_lbl: Label
var _title_stars_lbl: Label
var _title_badge_panel: PanelContainer
var _title_badge_style: StyleBoxFlat
var _title_badge_lbl: Label

# Lesson picker refs
var _lp_total_stars_lbl: Label
var _lp_badge_lbl: Label
var _lp_cards: Array[Dictionary] = []

# Race setup state & refs
var _rs_title_lbl: Label
var _rs_track_id: String = "backyard_oval"
var _rs_governor_idx: int = SimConstants.GovernorLevel.CRUISER
var _rs_human_count: int = 1
var _rs_ai_count: int = 2
var _rs_laps: int = 3
var _rs_powerups_enabled: bool = true
var _rs_family_catchup: bool = false
var _rs_kid_boost_kart_id: int = -1
var _rs_track_btns: Dictionary = {}  # track_id -> Button
var _rs_gov_btns: Array[Button] = []
var _rs_human_btns: Array[Button] = []
var _rs_ai_btns: Array[Button] = []
var _rs_lap_btns: Dictionary = {}    # laps -> Button
var _rs_powerups_btn: Button
var _rs_catchup_btn: Button
var _rs_kid_boost_btn: Button
var _rs_cap_note_lbl: Label
var _rs_ctrl_note_lbl: Label
var _rs_connected_hid_count: int = 0
var _rs_touch_active: bool = false

# Calibration wizard refs
var _cal_wizard_ref: CalibrationWizard = null
var _cal_last_status: Dictionary = {}
var _cal_device_lbl: Label
var _cal_device_option: OptionButton
var _cal_device_ids: Array[int] = []
var _cal_step_pills: Array[PanelContainer] = []
var _cal_step_styles: Array[StyleBoxFlat] = []
var _cal_title_lbl: Label
var _cal_status_lbl: Label
var _cal_progress_bar: ProgressBar
var _cal_axis_bars: AxisBarsWidget
var _cal_gimbal_preview: DualGimbalPreviewWidget
var _cal_summary_lbl: Label
var _cal_tweak_row: HBoxContainer
var _cal_mode_btn: Button
var _cal_inv_thr_btn: Button
var _cal_inv_str_btn: Button
var _cal_next_btn: Button
var _cal_save_btn: Button

# LAN lobby refs & state
var _lan_name_edit: LineEdit
var _lan_track_option: OptionButton
var _lan_gov_option: OptionButton
var _lan_host_btn: Button
var _lan_host_active_box: VBoxContainer
var _lan_room_code_lbl: Label
var _lan_host_addr_lbl: Label
var _lan_players_vbox: VBoxContainer
var _lan_start_btn: Button
var _lan_rooms_vbox: VBoxContainer
var _lan_ip_edit: LineEdit
var _lan_port_edit: LineEdit
var _lan_status_lbl: Label
var _lan_leave_btn: Button
var _lan_is_hosting: bool = false
var _lan_is_joined: bool = false

# Pause screen refs
var _pause_subtitle_lbl: Label
var _pause_rst_btn: Button
var _pause_cam_btn: Button

# Results screen refs
var _res_title_lbl: Label
var _res_subtitle_lbl: Label
var _res_lesson_box: VBoxContainer
var _res_lesson_stars: MenuStarRow
var _res_lesson_msg_lbl: Label
var _res_badge_banner: PanelContainer
var _res_lesson_stats_lbl: Label
var _res_next_lesson_btn: Button
var _res_replay_lesson_btn: Button
var _res_lesson_map_btn: Button
var _res_race_box: VBoxContainer
var _res_podium_vbox: VBoxContainer
var _res_race_again_btn: Button
var _res_change_track_btn: Button
var _res_active_lesson_id: int = 1
var _res_is_lan: bool = false

# Parent corner refs
var _pc_cap_btns: Array[Button] = []
var _pc_unlock_btn: Button
var _pc_arcs_btns: Dictionary = {}   # "auto"|"on"|"off" -> Button
var _pc_catchup_btn: Button
var _pc_touch_btns: Dictionary = {}  # "auto"|"on"|"off" -> Button
var _pc_vol_slider: HSlider
var _pc_vol_lbl: Label
var _pc_mute_btn: Button
var _pc_voice_btn: Button
var _pc_voice_status_lbl: Label
var _pc_reset_btn: Button
var _pc_reset_armed: bool = false


func _ready() -> void:
	layer = 20
	_build_all_screens()
	hide_all()


# ==============================================================================
# PUBLIC API
# ==============================================================================

func show_screen(screen_name: String, context: Dictionary = {}) -> void:
	if _root == null:
		return
	var key: String = screen_name.to_lower().strip_edges()
	if not _screens.has(key):
		push_warning("MenuUI.show_screen: unknown screen '%s'" % screen_name)
		return

	_current_screen = key
	visible = true
	_root.visible = true

	# Light translucent backdrop on title so the live 3D Backyard Oval shines through!
	if key == "title":
		_backdrop.color = Color(0.03, 0.06, 0.11, 0.30)
	elif key == "pause":
		_backdrop.color = Color(0.03, 0.05, 0.09, 0.54)
	else:
		_backdrop.color = Color(0.03, 0.06, 0.11, 0.62)

	for s_name: String in _screens.keys():
		var ctrl: Control = _screens[s_name] as Control
		ctrl.visible = (s_name == key)

	# Apply optional shared context payloads
	if context.has("progress") and context["progress"] is Dictionary:
		apply_progress_summary(context["progress"] as Dictionary)
	if context.has("parent_settings") and context["parent_settings"] is Dictionary:
		apply_parent_settings(context["parent_settings"] as Dictionary)

	match key:
		"title":
			_populate_title_screen(context)
		"lesson_picker":
			_refresh_lesson_picker()
		"race_setup":
			_populate_race_setup(context)
		"calibration":
			_populate_calibration(context)
		"lan_lobby":
			_populate_lan_lobby(context)
		"pause":
			_populate_pause(context)
		"results":
			_populate_results(context)
		"parent_corner":
			_pc_reset_armed = false
			_refresh_parent_corner_ui()


func hide_all() -> void:
	_current_screen = ""
	visible = false
	if _root != null:
		_root.visible = false
	for s_name: String in _screens.keys():
		var ctrl: Control = _screens[s_name] as Control
		ctrl.visible = false


func get_current_screen() -> String:
	return _current_screen


func is_menu_open() -> bool:
	return visible and not _current_screen.is_empty()


func get_parent_settings() -> Dictionary:
	return _parent_settings.duplicate(true)


func apply_progress_summary(progress: Dictionary) -> void:
	var stars_arr: Variant = progress.get("lesson_stars", null)
	if stars_arr is Array:
		var arr: Array = stars_arr as Array
		for i: int in range(mini(arr.size(), 6)):
			_lesson_stars[i] = clampi(int(arr[i]), 0, 3)
	elif stars_arr is Dictionary:
		var d: Dictionary = stars_arr as Dictionary
		for i: int in range(6):
			var v: Variant = d.get(i + 1, d.get(str(i + 1), _lesson_stars[i]))
			_lesson_stars[i] = clampi(int(v), 0, 3)

	if progress.has("junior_driver_badge"):
		_junior_driver_badge = bool(progress["junior_driver_badge"])
	if progress.has("parent_unlock_all"):
		_parent_settings["unlock_all"] = bool(progress["parent_unlock_all"])

	_refresh_title_progress()
	_refresh_lesson_picker()


func apply_parent_settings(settings: Dictionary) -> void:
	if settings.has("speed_cap_ceiling"):
		_parent_settings["speed_cap_ceiling"] = clampi(int(settings["speed_cap_ceiling"]), 0, 3)
	if settings.has("unlock_all"):
		_parent_settings["unlock_all"] = bool(settings["unlock_all"])
	if settings.has("turn_arcs_override"):
		var mode: String = String(settings["turn_arcs_override"]).to_lower()
		if mode in ["auto", "on", "off"]:
			_parent_settings["turn_arcs_override"] = mode
	if settings.has("family_catchup_default"):
		_parent_settings["family_catchup_default"] = bool(settings["family_catchup_default"])
	if settings.has("touch_gimbals_mode"):
		var tm: String = String(settings["touch_gimbals_mode"]).to_lower()
		if tm in ["auto", "on", "off"]:
			_parent_settings["touch_gimbals_mode"] = tm
	if settings.has("audio_volume"):
		_parent_settings["audio_volume"] = clampf(float(settings["audio_volume"]), 0.0, 1.0)
	if settings.has("audio_muted"):
		_parent_settings["audio_muted"] = bool(settings["audio_muted"])
	if settings.has("voice_coach_enabled"):
		_parent_settings["voice_coach_enabled"] = bool(settings["voice_coach_enabled"])
	if settings.has("voice_backend_label"):
		_parent_settings["voice_backend_label"] = String(settings["voice_backend_label"])

	var cap: int = int(_parent_settings["speed_cap_ceiling"])
	if _rs_governor_idx > cap:
		_rs_governor_idx = cap
	_refresh_parent_corner_ui()
	_refresh_race_setup_buttons()
	_refresh_lesson_picker()


func update_race_setup_devices(hid_count: int, touch_active: bool = false) -> void:
	_rs_connected_hid_count = maxi(hid_count, 0)
	_rs_touch_active = touch_active
	_refresh_race_setup_buttons()


## Live update hook called each frame while `calibration` screen is open.
## Accepts either a CalibrationWizard instance OR its get_status_dict() Dictionary.
func update_calibration(
	status_or_wizard: Variant,
	device_list: Array = [],
	selected_device_id: int = -2
) -> void:
	if _cal_title_lbl == null:
		return

	if selected_device_id != -2 or not device_list.is_empty():
		_refresh_calibration_device_list(device_list, selected_device_id)

	var explicit_no_device: bool = (selected_device_id == -1)

	var st: Dictionary = {}
	if status_or_wizard is CalibrationWizard:
		_cal_wizard_ref = status_or_wizard as CalibrationWizard
		st = _cal_wizard_ref.get_status_dict()
		if explicit_no_device:
			_cal_device_lbl.text = "Controller: Plug in T12 USB-C (HID) or Gamepad"
		elif not _cal_wizard_ref.device_name.is_empty():
			_cal_device_lbl.text = "Controller: %s" % _cal_wizard_ref.device_name
	elif status_or_wizard is Dictionary:
		st = status_or_wizard as Dictionary
		if explicit_no_device:
			_cal_device_lbl.text = "Controller: Plug in T12 USB-C (HID) or Gamepad"
		elif st.has("device_name") and not String(st["device_name"]).is_empty():
			_cal_device_lbl.text = "Controller: %s" % String(st["device_name"])
	else:
		return

	_cal_last_status = st
	var step_idx: int = int(st.get("step", 0))
	var active_pill: int = 0
	if step_idx == 0:
		active_pill = 0
	elif step_idx == 1:
		active_pill = 1
	elif step_idx == 2 or step_idx == 3:
		active_pill = 2
	else:
		active_pill = 3

	for i: int in range(_cal_step_pills.size()):
		var pst: StyleBoxFlat = _cal_step_styles[i]
		if i < active_pill:
			pst.bg_color = Color(0.12, 0.46, 0.28, 0.92)
			pst.border_color = Color(0.42, 0.96, 0.64, 0.95)
		elif i == active_pill:
			pst.bg_color = Color(0.14, 0.42, 0.72, 0.96)
			pst.border_color = Color(0.46, 0.88, 1.0, 1.0)
		else:
			pst.bg_color = Color(0.12, 0.16, 0.24, 0.84)
			pst.border_color = Color(0.40, 0.50, 0.62, 0.45)

	_cal_title_lbl.text = String(st.get("title", "Step 1 of 4: Hands Off Sticks"))
	_cal_status_lbl.text = String(st.get("status", "Plug in your RadioMaster/Jumper T12 or gamepad."))
	_cal_progress_bar.value = clampf(float(st.get("progress", 0.0)), 0.0, 1.0) * 100.0

	var axes_v: Variant = st.get("active_axes", PackedFloat32Array())
	var min_v: Variant = st.get("axis_min", PackedFloat32Array())
	var max_v: Variant = st.get("axis_max", PackedFloat32Array())
	var rest_v: Variant = st.get("rest_values", PackedFloat32Array())
	var thr_ax: int = int(st.get("throttle_axis", -1))
	var str_ax: int = int(st.get("steer_axis", -1))

	_cal_axis_bars.update_axes(
		axes_v if axes_v is PackedFloat32Array else PackedFloat32Array(),
		min_v if min_v is PackedFloat32Array else PackedFloat32Array(),
		max_v if max_v is PackedFloat32Array else PackedFloat32Array(),
		rest_v if rest_v is PackedFloat32Array else PackedFloat32Array(),
		thr_ax,
		str_ax
	)

	var p_thr: float = float(st.get("preview_throttle", 0.0))
	var p_rthr: float = float(st.get("preview_raw_throttle", p_thr))
	var p_str: float = float(st.get("preview_steer", 0.0))
	var p_rstr: float = float(st.get("preview_raw_steer", p_str))
	_cal_gimbal_preview.set_values(p_thr, p_rthr, p_str, p_rstr)

	var thr_str: String = "Unassigned"
	if thr_ax >= 0:
		var inv_t: String = "Inverted" if bool(st.get("throttle_inverted", false)) else "Normal"
		var ratch: String = "Ratcheted" if bool(st.get("ratcheted_throttle", false)) else "Spring"
		thr_str = "CH %d (%s, %s)" % [thr_ax + 1, inv_t, ratch]
	var str_str: String = "Unassigned"
	if str_ax >= 0:
		var inv_s: String = "Inverted" if bool(st.get("steer_inverted", false)) else "Normal"
		str_str = "CH %d (%s)" % [str_ax + 1, inv_s]
	_cal_summary_lbl.text = "Throttle: %s   |   Steer: %s" % [thr_str, str_str]

	var is_done: bool = bool(st.get("is_complete", false))
	var can_adv: bool = bool(st.get("can_advance", false))
	if step_idx == int(CalibrationWizard.Step.STIR_CIRCLES):
		_cal_next_btn.text = "Next Step ->" if can_adv else "Skip Stir ->"
		_cal_next_btn.visible = true
	elif step_idx < int(CalibrationWizard.Step.TEST_DRIVE):
		_cal_next_btn.text = "Skip (Use Defaults)"
		_cal_next_btn.visible = true
	else:
		_cal_next_btn.visible = false

	_cal_next_btn.disabled = explicit_no_device
	_cal_save_btn.disabled = explicit_no_device or ((not is_done) and (_cal_wizard_ref == null or _cal_wizard_ref.built_profile == null))

	if _cal_tweak_row != null:
		var show_tweaks: bool = (not explicit_no_device) and (is_done or step_idx == int(CalibrationWizard.Step.TEST_DRIVE))
		_cal_tweak_row.visible = show_tweaks
		if show_tweaks:
			var is_ratch: bool = bool(st.get("ratcheted_throttle", false))
			var is_inv_t: bool = bool(st.get("throttle_inverted", false))
			var is_inv_s: bool = bool(st.get("steer_inverted", false))
			_cal_mode_btn.text = "Mode: Ratcheted" if is_ratch else "Mode: Spring (Fwd/Rev)"
			_cal_inv_thr_btn.text = "Throttle: Inverted" if is_inv_t else "Throttle: Normal"
			_cal_inv_str_btn.text = "Steer: Inverted" if is_inv_s else "Steer: Normal"


## Live update hook for LAN lobby state (host code, IP, players, discovered rooms).
func update_lan_lobby(lobby_state: Dictionary) -> void:
	if _lan_room_code_lbl == null:
		return

	_lan_is_hosting = bool(lobby_state.get("is_hosting", false))
	_lan_is_joined = bool(lobby_state.get("is_joined", false))

	var room_code: String = String(lobby_state.get("room_code", "----"))
	var local_ip: String = String(lobby_state.get("local_ip", "127.0.0.1"))
	var port: int = int(lobby_state.get("port", 45872))
	var status_msg: String = String(lobby_state.get("status_text", ""))

	_lan_host_btn.visible = not _lan_is_hosting
	_lan_host_active_box.visible = _lan_is_hosting
	_lan_room_code_lbl.text = "ROOM %s" % room_code
	_lan_host_addr_lbl.text = "Local Wi-Fi Address: %s : %d" % [local_ip, port]

	var client_locked: bool = _lan_is_joined and not _lan_is_hosting
	_lan_track_option.disabled = client_locked
	_lan_gov_option.disabled = client_locked
	if client_locked:
		var l_tid: String = String(lobby_state.get("track_id", ""))
		for ti: int in range(TRACK_CATALOG.size()):
			if String(TRACK_CATALOG[ti]["id"]) == l_tid:
				_lan_track_option.select(ti)
				break
		if lobby_state.has("governor_index"):
			_lan_gov_option.select(clampi(int(lobby_state["governor_index"]), 0, SimConstants.GOVERNOR_COUNT - 1))

	# Connected players list
	for child: Node in _lan_players_vbox.get_children():
		child.queue_free()
	var players: Array = lobby_state.get("players", []) as Array
	if players.is_empty():
		var empty_p := Label.new()
		empty_p.text = "Waiting for players to join..."
		empty_p.add_theme_font_size_override("font_size", 13)
		empty_p.add_theme_color_override("font_color", TEXT_MUTED)
		_lan_players_vbox.add_child(empty_p)
	else:
		for idx: int in range(players.size()):
			var p: Variant = players[idx]
			var pname: String = DEFAULT_LAN_NAMES[posmod(idx, DEFAULT_LAN_NAMES.size())]
			var role_tag: String = "HOST" if idx == 0 else "READY"
			if p is Dictionary:
				var pd: Dictionary = p as Dictionary
				pname = String(pd.get("name", pname))
				if bool(pd.get("is_host", idx == 0)):
					role_tag = "HOST"
				elif bool(pd.get("ready", true)):
					role_tag = "READY"
			elif p is String:
				pname = String(p)

			var pal: Dictionary = SimConstants.get_kart_palette(idx)
			var prow := HBoxContainer.new()
			prow.add_theme_constant_override("separation", 8)
			_lan_players_vbox.add_child(prow)

			var swatch := ColorRect.new()
			swatch.color = pal["body"] as Color
			swatch.custom_minimum_size = Vector2(14.0, 14.0)
			swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			prow.add_child(swatch)

			var nl := Label.new()
			nl.text = "P%d  %s" % [idx + 1, pname]
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.add_theme_font_size_override("font_size", 14)
			nl.add_theme_color_override("font_color", TEXT_PRIMARY)
			prow.add_child(nl)

			var rl := Label.new()
			rl.text = role_tag
			rl.add_theme_font_size_override("font_size", 11)
			rl.add_theme_color_override("font_color", ACCENT_GOLD if role_tag == "HOST" else Color(0.45, 0.95, 0.65))
			prow.add_child(rl)

	_lan_start_btn.disabled = not _lan_is_hosting

	# Discovered LAN rooms list
	for child: Node in _lan_rooms_vbox.get_children():
		child.queue_free()
	var rooms: Array = lobby_state.get("discovered_rooms", []) as Array
	if rooms.is_empty():
		var none_lbl := Label.new()
		none_lbl.text = "Searching home Wi-Fi for Super Tux Kids (STK) rooms..."
		none_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none_lbl.add_theme_font_size_override("font_size", 13)
		none_lbl.add_theme_color_override("font_color", TEXT_MUTED)
		_lan_rooms_vbox.add_child(none_lbl)
	else:
		for r_var: Variant in rooms:
			if not (r_var is Dictionary):
				continue
			var r: Dictionary = r_var as Dictionary
			var r_code: String = String(r.get("room_code", "----"))
			var r_host: String = String(r.get("host_name", "Host"))
			var r_track: String = _track_display_name(String(r.get("track_id", "backyard_oval")))
			var r_cnt: int = int(r.get("player_count", 1))
			var r_max: int = int(r.get("max_players", 4))
			var r_ip: String = String(r.get("ip", "127.0.0.1"))
			var r_port: int = int(r.get("port", 45872))

			var card := _make_sub_card()
			_lan_rooms_vbox.add_child(card)

			var rh := HBoxContainer.new()
			rh.add_theme_constant_override("separation", 10)
			card.add_child(rh)

			var info_v := VBoxContainer.new()
			info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info_v.add_theme_constant_override("separation", 2)
			rh.add_child(info_v)

			var l1 := Label.new()
			l1.text = "Room %s  -  %s" % [r_code, r_host]
			l1.add_theme_font_size_override("font_size", 14)
			l1.add_theme_color_override("font_color", Color.WHITE)
			info_v.add_child(l1)

			var l2 := Label.new()
			l2.text = "%s  |  %d / %d players  |  %s" % [r_track, r_cnt, r_max, r_ip]
			l2.add_theme_font_size_override("font_size", 11)
			l2.add_theme_color_override("font_color", TEXT_MUTED)
			info_v.add_child(l2)

			var jbtn := _make_button("Join", ACCENT_BLUE, 14, Vector2(82.0, 38.0))
			jbtn.pressed.connect(func() -> void:
				_click()
				lan_join_requested.emit(r_ip, r_port, _get_lan_player_name())
			)
			rh.add_child(jbtn)

	if not status_msg.is_empty():
		_lan_status_lbl.text = status_msg
	elif _lan_is_hosting:
		_lan_status_lbl.text = "Hosting Room %s on Wi-Fi - share the 4-digit code!" % room_code
	elif _lan_is_joined:
		_lan_status_lbl.text = "Connected! Waiting for Host to press Start Race..."
	else:
		_lan_status_lbl.text = "Ready to host or join a home Wi-Fi race."

	_lan_leave_btn.visible = _lan_is_joined or _lan_is_hosting


# ==============================================================================
# PROCEDURAL SCREEN CONSTRUCTION
# ==============================================================================

func _build_all_screens() -> void:
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.03, 0.06, 0.11, 0.34)
	_root.add_child(_backdrop)

	_screens["title"] = _build_title_screen()
	_screens["lesson_picker"] = _build_lesson_picker_screen()
	_screens["race_setup"] = _build_race_setup_screen()
	_screens["calibration"] = _build_calibration_screen()
	_screens["lan_lobby"] = _build_lan_lobby_screen()
	_screens["pause"] = _build_pause_screen()
	_screens["results"] = _build_results_screen()
	_screens["parent_corner"] = _build_parent_corner_screen()

	for s_name: String in _screens.keys():
		var ctrl: Control = _screens[s_name] as Control
		ctrl.visible = false
		_root.add_child(ctrl)


# ------------------------------------------------------------------------------
# 1. TITLE SCREEN
# ------------------------------------------------------------------------------

func _build_title_screen() -> Control:
	var container := Control.new()
	container.set_anchors_preset(Control.PRESET_FULL_RECT)

	# Top-left subtle controller status chip
	var ctrl_panel := _make_glass_panel(14, 14, 7, 7)
	ctrl_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ctrl_panel.offset_left = 18.0
	ctrl_panel.offset_top = 16.0
	container.add_child(ctrl_panel)

	_title_ctrl_lbl = Label.new()
	_title_ctrl_lbl.text = "Controller: Keyboard / Touch Ready"
	_title_ctrl_lbl.add_theme_font_size_override("font_size", 13)
	_title_ctrl_lbl.add_theme_color_override("font_color", Color(0.62, 0.88, 1.0))
	ctrl_panel.add_child(_title_ctrl_lbl)

	# Top-right subtle Parent Corner button
	var parent_btn := _make_button("Parent Corner", ACCENT_SLATE, 14, Vector2(148.0, 38.0))
	parent_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	parent_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	parent_btn.offset_right = -18.0
	parent_btn.offset_left = -166.0
	parent_btn.offset_top = 16.0
	parent_btn.offset_bottom = 54.0
	parent_btn.pressed.connect(func() -> void:
		_click()
		show_screen("parent_corner")
	)
	container.add_child(parent_btn)

	# Centred Hero Card
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(center)

	var card := _make_glass_panel(32, 32, 18, 22)
	card.custom_minimum_size = Vector2(580.0, 0.0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 10)
	card.add_child(vbox)

	var emblem_center := CenterContainer.new()
	emblem_center.add_child(TuxEmblemWidget.new())
	vbox.add_child(emblem_center)

	var title_lbl := Label.new()
	title_lbl.text = "Super Tux Kids"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 44)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	title_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.55))
	title_lbl.add_theme_constant_override("shadow_offset_y", 3)
	vbox.add_child(title_lbl)

	var stripe_center := CenterContainer.new()
	stripe_center.add_child(RacingStripeBar.new())
	vbox.add_child(stripe_center)

	var tagline := Label.new()
	tagline.text = "STK - Learn Real RC Driving & Race with Tux!"
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tagline.add_theme_font_size_override("font_size", 17)
	tagline.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
	vbox.add_child(tagline)

	# Star total & Junior Tux Driver Badge strip
	var prog_hbox := HBoxContainer.new()
	prog_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	prog_hbox.add_theme_constant_override("separation", 12)
	vbox.add_child(prog_hbox)

	var star_icon := MenuStarRow.new(1, 10.0, 22.0)
	star_icon.set_stars(1, 1)
	star_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prog_hbox.add_child(star_icon)

	_title_stars_lbl = Label.new()
	_title_stars_lbl.text = "0 / 18 Stars"
	_title_stars_lbl.add_theme_font_size_override("font_size", 15)
	_title_stars_lbl.add_theme_color_override("font_color", ACCENT_GOLD)
	prog_hbox.add_child(_title_stars_lbl)

	_title_badge_panel = PanelContainer.new()
	_title_badge_style = StyleBoxFlat.new()
	_title_badge_style.bg_color = Color(0.14, 0.19, 0.28, 0.90)
	_title_badge_style.border_color = Color(0.46, 0.56, 0.70, 0.55)
	_title_badge_style.set_border_width_all(1)
	_title_badge_style.set_corner_radius_all(12)
	_title_badge_style.content_margin_left = 12
	_title_badge_style.content_margin_right = 12
	_title_badge_style.content_margin_top = 4
	_title_badge_style.content_margin_bottom = 4
	_title_badge_panel.add_theme_stylebox_override("panel", _title_badge_style)
	prog_hbox.add_child(_title_badge_panel)

	_title_badge_lbl = Label.new()
	_title_badge_lbl.text = "Finish Tux RC School for Junior Tux Driver"
	_title_badge_lbl.add_theme_font_size_override("font_size", 12)
	_title_badge_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	_title_badge_panel.add_child(_title_badge_lbl)

	# Big inviting Primary CTA: Tux RC School
	var rc_btn := _make_button("Tux RC School (Learn to Drive!)", ACCENT_GREEN, 22, Vector2(0.0, 58.0))
	rc_btn.pressed.connect(func() -> void:
		_click()
		show_screen("lesson_picker")
	)
	vbox.add_child(rc_btn)

	# Secondary 2x2 Action Grid
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	vbox.add_child(grid)

	var quick_btn := _make_button("Quick Race", ACCENT_BLUE, 17, Vector2(246.0, 52.0))
	quick_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quick_btn.pressed.connect(func() -> void:
		_click()
		show_screen("race_setup", {"party_mode": false})
	)
	grid.add_child(quick_btn)

	var party_btn := _make_button("2-4P Party Race", ACCENT_ORANGE, 17, Vector2(246.0, 52.0))
	party_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_btn.pressed.connect(func() -> void:
		_click()
		show_screen("race_setup", {"party_mode": true})
	)
	grid.add_child(party_btn)

	var lan_btn := _make_button("LAN Wi-Fi Play", ACCENT_TEAL, 17, Vector2(246.0, 52.0))
	lan_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_btn.pressed.connect(func() -> void:
		_click()
		show_screen("lan_lobby")
	)
	grid.add_child(lan_btn)

	var cal_btn := _make_button("T12 Controller Setup", ACCENT_VIOLET, 17, Vector2(246.0, 52.0))
	cal_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cal_btn.pressed.connect(func() -> void:
		_click()
		open_calibration.emit()
		show_screen("calibration")
	)
	grid.add_child(cal_btn)

	return container


# ------------------------------------------------------------------------------
# 2. LESSON PICKER SCREEN (6 RC DRIVING SCHOOL LESSONS)
# ------------------------------------------------------------------------------

func _build_lesson_picker_screen() -> Control:
	var margin := _make_screen_margin()
	var card := _make_glass_panel(26, 26, 20, 20)
	margin.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 14)
	vbox.add_child(hdr)

	var back_btn := _make_button("<- Back", ACCENT_SLATE, 15, Vector2(104.0, 40.0))
	back_btn.pressed.connect(func() -> void:
		_click()
		show_screen("title")
	)
	hdr.add_child(back_btn)

	var title_lbl := Label.new()
	title_lbl.text = "Tux RC Driving School"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 28)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	hdr.add_child(title_lbl)

	var right_info := VBoxContainer.new()
	right_info.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_child(right_info)

	_lp_total_stars_lbl = Label.new()
	_lp_total_stars_lbl.text = "0 / 18 Stars"
	_lp_total_stars_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lp_total_stars_lbl.add_theme_font_size_override("font_size", 16)
	_lp_total_stars_lbl.add_theme_color_override("font_color", ACCENT_GOLD)
	right_info.add_child(_lp_total_stars_lbl)

	_lp_badge_lbl = Label.new()
	_lp_badge_lbl.text = "Earn stars to unlock all 6 lessons!"
	_lp_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lp_badge_lbl.add_theme_font_size_override("font_size", 12)
	_lp_badge_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	right_info.add_child(_lp_badge_lbl)

	# 3x2 Lesson Grid inside ScrollContainer for safe scaling
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	scroll.add_child(grid)

	_lp_cards.clear()
	for meta: Dictionary in LESSON_CATALOG:
		var lid: int = int(meta["id"])
		var accent: Color = meta["color"] as Color
		var lpanel := _make_sub_card()
		lpanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lpanel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lpanel.custom_minimum_size = Vector2(280.0, 200.0)
		var lstyle := (lpanel.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
		lstyle.border_color = Color(accent.r, accent.g, accent.b, 0.72)
		lstyle.set_border_width_all(2)
		lpanel.add_theme_stylebox_override("panel", lstyle)
		grid.add_child(lpanel)

		var lv := VBoxContainer.new()
		lv.add_theme_constant_override("separation", 8)
		lpanel.add_child(lv)

		var tag_lbl := Label.new()
		tag_lbl.text = String(meta["tag"]).to_upper()
		tag_lbl.add_theme_font_size_override("font_size", 11)
		tag_lbl.add_theme_color_override("font_color", accent.lightened(0.25))
		lv.add_child(tag_lbl)

		var ltitle := Label.new()
		ltitle.text = String(meta["title"])
		ltitle.add_theme_font_size_override("font_size", 18)
		ltitle.add_theme_color_override("font_color", Color.WHITE)
		lv.add_child(ltitle)

		var ldesc := Label.new()
		ldesc.text = String(meta["desc"])
		ldesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ldesc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		ldesc.add_theme_font_size_override("font_size", 13)
		ldesc.add_theme_color_override("font_color", TEXT_MUTED)
		lv.add_child(ldesc)

		var foot := HBoxContainer.new()
		foot.add_theme_constant_override("separation", 10)
		lv.add_child(foot)

		var stars_w := MenuStarRow.new(3, 10.5, 24.0)
		stars_w.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		foot.add_child(stars_w)

		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot.add_child(spacer)

		var play_btn := _make_button("DRIVE!", accent, 15, Vector2(106.0, 40.0))
		play_btn.pressed.connect(func() -> void:
			_click()
			start_lesson.emit(lid)
		)
		foot.add_child(play_btn)

		_lp_cards.append({
			"id": lid,
			"style": lstyle,
			"accent": accent,
			"stars": stars_w,
			"button": play_btn,
		})

	return margin


# ------------------------------------------------------------------------------
# 3. RACE SETUP SCREEN
# ------------------------------------------------------------------------------

func _build_race_setup_screen() -> Control:
	var margin := _make_screen_margin()
	var card := _make_glass_panel(26, 26, 20, 20)
	margin.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 14)
	vbox.add_child(hdr)

	var back_btn := _make_button("<- Back", ACCENT_SLATE, 15, Vector2(104.0, 40.0))
	back_btn.pressed.connect(func() -> void:
		_click()
		show_screen("title")
	)
	hdr.add_child(back_btn)

	_rs_title_lbl = Label.new()
	_rs_title_lbl.text = "Race Setup"
	_rs_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rs_title_lbl.add_theme_font_size_override("font_size", 28)
	_rs_title_lbl.add_theme_color_override("font_color", Color.WHITE)
	hdr.add_child(_rs_title_lbl)

	# Scrollable body
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	scroll.add_child(body)

	# Track Picker
	body.add_child(_make_section_label("1. Choose Track"))
	var track_grid := GridContainer.new()
	track_grid.columns = 4
	track_grid.add_theme_constant_override("h_separation", 10)
	track_grid.add_theme_constant_override("v_separation", 10)
	body.add_child(track_grid)

	_rs_track_btns.clear()
	for tm: Dictionary in TRACK_CATALOG:
		var tid: String = String(tm["id"])
		var tname: String = String(tm["name"])
		var tdesc: String = String(tm["desc"])
		var btn := _make_button("%s\n%s" % [tname, tdesc], ACCENT_SLATE, 13, Vector2(0.0, 86.0))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.pressed.connect(func() -> void:
			_click()
			_rs_track_id = tid
			_refresh_race_setup_buttons()
		)
		track_grid.add_child(btn)
		_rs_track_btns[tid] = btn

	# Speed Mode Picker
	var speed_hdr := HBoxContainer.new()
	speed_hdr.add_theme_constant_override("separation", 12)
	body.add_child(speed_hdr)
	speed_hdr.add_child(_make_section_label("2. Speed Mode (Governor Cap)"))

	_rs_cap_note_lbl = Label.new()
	_rs_cap_note_lbl.text = ""
	_rs_cap_note_lbl.add_theme_font_size_override("font_size", 12)
	_rs_cap_note_lbl.add_theme_color_override("font_color", ACCENT_GOLD)
	speed_hdr.add_child(_rs_cap_note_lbl)

	var gov_row := HBoxContainer.new()
	gov_row.add_theme_constant_override("separation", 10)
	body.add_child(gov_row)

	_rs_gov_btns.clear()
	for i: int in range(SimConstants.GOVERNOR_COUNT):
		var lbl: String = "%d%% %s" % [SimConstants.governor_pct(i), SimConstants.governor_short_name(i)]
		var gbtn := _make_button(lbl, ACCENT_SLATE, 15, Vector2(0.0, 48.0))
		gbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gbtn.pressed.connect(func() -> void:
			_click()
			_rs_governor_idx = i
			_refresh_race_setup_buttons()
		)
		gov_row.add_child(gbtn)
		_rs_gov_btns.append(gbtn)

	# Players, AI Buddies, and Laps
	var counts_row := HBoxContainer.new()
	counts_row.add_theme_constant_override("separation", 16)
	body.add_child(counts_row)

	# Local Players 1-4
	var p_card := _make_sub_card()
	p_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	counts_row.add_child(p_card)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	p_card.add_child(pv)
	pv.add_child(_make_section_label("3. Local Players (1-4)"))
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 8)
	pv.add_child(ph)
	_rs_human_btns.clear()
	for h: int in range(1, 5):
		var hb := _make_button("%dP" % h, ACCENT_SLATE, 15, Vector2(0.0, 42.0))
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.pressed.connect(func() -> void:
			_click()
			_rs_human_count = h
			_rs_ai_count = mini(_rs_ai_count, 4 - _rs_human_count)
			_refresh_race_setup_buttons()
		)
		ph.add_child(hb)
		_rs_human_btns.append(hb)

	# AI Buddies 0-3
	var ai_card := _make_sub_card()
	ai_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	counts_row.add_child(ai_card)
	var aiv := VBoxContainer.new()
	aiv.add_theme_constant_override("separation", 8)
	ai_card.add_child(aiv)
	aiv.add_child(_make_section_label("4. AI Buddies (0-3)"))
	var aih := HBoxContainer.new()
	aih.add_theme_constant_override("separation", 8)
	aiv.add_child(aih)
	_rs_ai_btns.clear()
	for a: int in range(0, 4):
		var ab := _make_button("%d AI" % a, ACCENT_SLATE, 15, Vector2(0.0, 42.0))
		ab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ab.pressed.connect(func() -> void:
			_click()
			_rs_ai_count = a
			_refresh_race_setup_buttons()
		)
		aih.add_child(ab)
		_rs_ai_btns.append(ab)

	# Laps 1 / 2 / 3 / 5
	var lap_card := _make_sub_card()
	lap_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	counts_row.add_child(lap_card)
	var lapv := VBoxContainer.new()
	lapv.add_theme_constant_override("separation", 8)
	lap_card.add_child(lapv)
	lapv.add_child(_make_section_label("5. Laps"))
	var laph := HBoxContainer.new()
	laph.add_theme_constant_override("separation", 8)
	lapv.add_child(laph)
	_rs_lap_btns.clear()
	for l_cnt: int in [1, 2, 3, 5]:
		var lb := _make_button("%d" % l_cnt, ACCENT_SLATE, 15, Vector2(0.0, 42.0))
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.pressed.connect(func() -> void:
			_click()
			_rs_laps = l_cnt
			_refresh_race_setup_buttons()
		)
		laph.add_child(lb)
		_rs_lap_btns[l_cnt] = lb

	# Friendly controller-count helper row for 2-4P shared-screen setup
	_rs_ctrl_note_lbl = Label.new()
	_rs_ctrl_note_lbl.text = ""
	_rs_ctrl_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rs_ctrl_note_lbl.add_theme_font_size_override("font_size", 13)
	_rs_ctrl_note_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	_rs_ctrl_note_lbl.visible = false
	body.add_child(_rs_ctrl_note_lbl)

	# Fun Toggles Row
	var toggles_row := HBoxContainer.new()
	toggles_row.add_theme_constant_override("separation", 12)
	body.add_child(toggles_row)

	_rs_powerups_btn = _make_button("Power-Ups: ON (Stars, Bubbles, Confetti, Magnet)", ACCENT_BLUE, 15, Vector2(0.0, 48.0))
	_rs_powerups_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rs_powerups_btn.pressed.connect(func() -> void:
		_click()
		_rs_powerups_enabled = not _rs_powerups_enabled
		_refresh_race_setup_buttons()
	)
	toggles_row.add_child(_rs_powerups_btn)

	_rs_catchup_btn = _make_button("Family Catch-Up: OFF (+8% for trailing players)", ACCENT_SLATE, 15, Vector2(0.0, 48.0))
	_rs_catchup_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rs_catchup_btn.pressed.connect(func() -> void:
		_click()
		_rs_family_catchup = not _rs_family_catchup
		_refresh_race_setup_buttons()
	)
	toggles_row.add_child(_rs_catchup_btn)

	# Super Kid Boost (overpowered speed/accel handicap for a young racer!)
	_rs_kid_boost_btn = _make_button("Super Kid Boost: OFF (Tap to make P1/P2/etc. SUPER OP!)", ACCENT_SLATE, 15, Vector2(0.0, 48.0))
	_rs_kid_boost_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rs_kid_boost_btn.pressed.connect(func() -> void:
		_click()
		if _rs_kid_boost_kart_id < 0:
			_rs_kid_boost_kart_id = 0
		elif _rs_kid_boost_kart_id + 1 < _rs_human_count:
			_rs_kid_boost_kart_id += 1
		else:
			_rs_kid_boost_kart_id = -1
		_refresh_race_setup_buttons()
	)
	body.add_child(_rs_kid_boost_btn)

	# Big Green GO RACE! CTA
	var go_btn := _make_button("GO RACE!", ACCENT_GREEN, 24, Vector2(0.0, 62.0))
	go_btn.pressed.connect(func() -> void:
		_click()
		var cap: int = int(_parent_settings["speed_cap_ceiling"])
		start_race.emit({
			"track_id": _rs_track_id,
			"laps": _rs_laps,
			"governor_idx": mini(_rs_governor_idx, cap),
			"human_count": _rs_human_count,
			"ai_count": mini(_rs_ai_count, 4 - _rs_human_count),
			"powerups_enabled": _rs_powerups_enabled,
			"family_catchup": _rs_family_catchup,
			"kid_boost_kart_id": _rs_kid_boost_kart_id if _rs_kid_boost_kart_id < _rs_human_count else -1,
		})
	)
	vbox.add_child(go_btn)

	_refresh_race_setup_buttons()
	return margin


# ------------------------------------------------------------------------------
# 4. T12 CALIBRATION WIZARD SCREEN
# ------------------------------------------------------------------------------

func _build_calibration_screen() -> Control:
	var margin := _make_screen_margin()
	var card := _make_glass_panel(26, 26, 20, 20)
	margin.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	vbox.add_child(hdr)

	var title_lbl := Label.new()
	title_lbl.text = "T12 Controller Calibration Wizard"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 24)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	hdr.add_child(title_lbl)

	_cal_device_lbl = Label.new()
	_cal_device_lbl.text = "Controller: Detecting USB HID..."
	_cal_device_lbl.add_theme_font_size_override("font_size", 13)
	_cal_device_lbl.add_theme_color_override("font_color", Color(0.56, 0.88, 1.0))
	hdr.add_child(_cal_device_lbl)

	_cal_device_option = OptionButton.new()
	_cal_device_option.custom_minimum_size = Vector2(210.0, 34.0)
	_cal_device_option.visible = false
	_cal_device_option.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < _cal_device_ids.size():
			calibration_action.emit("select_device", {"device_id": _cal_device_ids[idx]})
	)
	hdr.add_child(_cal_device_option)

	# 4-Step Indicator Bar
	var steps_row := HBoxContainer.new()
	steps_row.add_theme_constant_override("separation", 8)
	vbox.add_child(steps_row)

	var step_names: Array[String] = [
		"1. Hands Off",
		"2. Stir Circles",
		"3. Assign Sticks",
		"4. Test Drive",
	]
	_cal_step_pills.clear()
	_cal_step_styles.clear()
	for s_lbl: String in step_names:
		var sp := PanelContainer.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.12, 0.16, 0.24, 0.84)
		st.border_color = Color(0.40, 0.50, 0.62, 0.45)
		st.set_border_width_all(2)
		st.set_corner_radius_all(10)
		st.content_margin_left = 10
		st.content_margin_right = 10
		st.content_margin_top = 6
		st.content_margin_bottom = 6
		sp.add_theme_stylebox_override("panel", st)
		var lb := Label.new()
		lb.text = s_lbl
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.add_theme_font_size_override("font_size", 13)
		lb.add_theme_color_override("font_color", Color.WHITE)
		sp.add_child(lb)
		steps_row.add_child(sp)
		_cal_step_pills.append(sp)
		_cal_step_styles.append(st)

	# Active Step Instruction Card
	var prompt_card := _make_sub_card()
	vbox.add_child(prompt_card)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 6)
	prompt_card.add_child(pv)

	_cal_title_lbl = Label.new()
	_cal_title_lbl.text = "Step 1 of 4: Hands Off Sticks"
	_cal_title_lbl.add_theme_font_size_override("font_size", 20)
	_cal_title_lbl.add_theme_color_override("font_color", ACCENT_GOLD)
	pv.add_child(_cal_title_lbl)

	_cal_status_lbl = Label.new()
	_cal_status_lbl.text = "Plug in your RadioMaster / Jumper T12 over USB-C (USB Joystick HID) or gamepad."
	_cal_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cal_status_lbl.add_theme_font_size_override("font_size", 15)
	_cal_status_lbl.add_theme_color_override("font_color", Color.WHITE)
	pv.add_child(_cal_status_lbl)

	_cal_progress_bar = ProgressBar.new()
	_cal_progress_bar.min_value = 0.0
	_cal_progress_bar.max_value = 100.0
	_cal_progress_bar.value = 0.0
	_cal_progress_bar.show_percentage = false
	_cal_progress_bar.custom_minimum_size = Vector2(0.0, 12.0)
	var pbg := StyleBoxFlat.new()
	pbg.bg_color = Color(0.07, 0.10, 0.16, 0.94)
	pbg.set_corner_radius_all(6)
	var pfill := StyleBoxFlat.new()
	pfill.bg_color = Color(0.24, 0.84, 0.98)
	pfill.set_corner_radius_all(6)
	_cal_progress_bar.add_theme_stylebox_override("background", pbg)
	_cal_progress_bar.add_theme_stylebox_override("fill", pfill)
	pv.add_child(_cal_progress_bar)

	# Middle Split: Live 8-Axis Bars + Dual-Gimbal Preview
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	vbox.add_child(split)

	var left_card := _make_sub_card()
	left_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left_card)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left_card.add_child(lv)
	lv.add_child(_make_section_label("Live Controller Channels (Min / Rest / Max)"))
	_cal_axis_bars = AxisBarsWidget.new()
	_cal_axis_bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cal_axis_bars.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(_cal_axis_bars)

	var right_card := _make_sub_card()
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right_card)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right_card.add_child(rv)
	rv.add_child(_make_section_label("Live Dual-Gimbal Preview"))
	_cal_gimbal_preview = DualGimbalPreviewWidget.new()
	_cal_gimbal_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cal_gimbal_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_cal_gimbal_preview)

	_cal_summary_lbl = Label.new()
	_cal_summary_lbl.text = "Throttle: Unassigned   |   Steer: Unassigned"
	_cal_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cal_summary_lbl.add_theme_font_size_override("font_size", 12)
	_cal_summary_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	rv.add_child(_cal_summary_lbl)

	# Quick Test Drive toggles (Spring vs Ratcheted, Invert Throttle, Invert Steer)
	_cal_tweak_row = HBoxContainer.new()
	_cal_tweak_row.add_theme_constant_override("separation", 6)
	_cal_tweak_row.visible = false
	rv.add_child(_cal_tweak_row)

	_cal_mode_btn = _make_button("Mode: Spring (Fwd/Rev)", ACCENT_TEAL, 11, Vector2(0.0, 34.0))
	_cal_mode_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cal_mode_btn.pressed.connect(func() -> void:
		_click()
		calibration_action.emit("toggle_ratcheted", {})
	)
	_cal_tweak_row.add_child(_cal_mode_btn)

	_cal_inv_thr_btn = _make_button("Throttle: Normal", ACCENT_SLATE, 11, Vector2(0.0, 34.0))
	_cal_inv_thr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cal_inv_thr_btn.pressed.connect(func() -> void:
		_click()
		calibration_action.emit("toggle_invert_throttle", {})
	)
	_cal_tweak_row.add_child(_cal_inv_thr_btn)

	_cal_inv_str_btn = _make_button("Steer: Normal", ACCENT_SLATE, 11, Vector2(0.0, 34.0))
	_cal_inv_str_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cal_inv_str_btn.pressed.connect(func() -> void:
		_click()
		calibration_action.emit("toggle_invert_steer", {})
	)
	_cal_tweak_row.add_child(_cal_inv_str_btn)

	# Bottom Actions: Back / Restart / Skip-Next / Save Profile
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	vbox.add_child(actions)

	var back_btn := _make_button("<- Back", ACCENT_SLATE, 15, Vector2(120.0, 46.0))
	back_btn.pressed.connect(func() -> void:
		_click()
		close_calibration.emit()
	)
	actions.add_child(back_btn)

	var restart_btn := _make_button("Restart Wizard", ACCENT_SLATE, 15, Vector2(150.0, 46.0))
	restart_btn.pressed.connect(func() -> void:
		_click()
		calibration_action.emit("restart", {})
	)
	actions.add_child(restart_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)

	_cal_next_btn = _make_button("Next Step ->", ACCENT_BLUE, 15, Vector2(160.0, 46.0))
	_cal_next_btn.pressed.connect(func() -> void:
		_click()
		var step_idx: int = int(_cal_last_status.get("step", 0))
		if step_idx == int(CalibrationWizard.Step.STIR_CIRCLES):
			calibration_action.emit("next", {})
		else:
			calibration_action.emit("skip", {})
	)
	actions.add_child(_cal_next_btn)

	_cal_save_btn = _make_button("Save Profile", ACCENT_GREEN, 16, Vector2(170.0, 46.0))
	_cal_save_btn.pressed.connect(func() -> void:
		_click()
		var prof_dict: Dictionary = {}
		if _cal_wizard_ref != null and _cal_wizard_ref.built_profile != null:
			prof_dict = _cal_wizard_ref.built_profile.to_dict()
		elif not _cal_last_status.is_empty():
			prof_dict = _cal_last_status.duplicate(true)
		save_calibration.emit(prof_dict)
	)
	actions.add_child(_cal_save_btn)

	return margin


# ------------------------------------------------------------------------------
# 5. LAN WI-FI LOBBY SCREEN
# ------------------------------------------------------------------------------

func _build_lan_lobby_screen() -> Control:
	var margin := _make_screen_margin()
	var card := _make_glass_panel(26, 26, 20, 20)
	margin.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	# Header + Player Name
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	vbox.add_child(hdr)

	var back_btn := _make_button("<- Back", ACCENT_SLATE, 15, Vector2(104.0, 40.0))
	back_btn.pressed.connect(func() -> void:
		_click()
		lan_leave.emit()
		show_screen("title")
	)
	hdr.add_child(back_btn)

	var title_lbl := Label.new()
	title_lbl.text = "LAN Wi-Fi Play"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 26)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	hdr.add_child(title_lbl)

	var name_lbl := Label.new()
	name_lbl.text = "Your Name:"
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	hdr.add_child(name_lbl)

	_lan_name_edit = LineEdit.new()
	_lan_name_edit.text = DEFAULT_LAN_NAMES[0]
	_lan_name_edit.placeholder_text = "Tux, Penny, Wilber, Puffy"
	_lan_name_edit.max_length = 16
	_lan_name_edit.custom_minimum_size = Vector2(190.0, 38.0)
	hdr.add_child(_lan_name_edit)

	# Two-column Host / Join layout
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 16)
	vbox.add_child(cols)

	# LEFT: Host Room
	var host_card := _make_sub_card()
	host_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(host_card)

	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 10)
	host_card.add_child(hv)

	hv.add_child(_make_section_label("Host a Home Wi-Fi Room"))

	var host_cfg_row := HBoxContainer.new()
	host_cfg_row.add_theme_constant_override("separation", 10)
	hv.add_child(host_cfg_row)

	_lan_track_option = OptionButton.new()
	_lan_track_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_track_option.custom_minimum_size = Vector2(0.0, 38.0)
	for tm: Dictionary in TRACK_CATALOG:
		_lan_track_option.add_item(String(tm["name"]))
	_lan_track_option.item_selected.connect(func(_idx: int) -> void:
		if _lan_is_hosting:
			_emit_lan_lobby_config()
	)
	host_cfg_row.add_child(_lan_track_option)

	_lan_gov_option = OptionButton.new()
	_lan_gov_option.custom_minimum_size = Vector2(150.0, 38.0)
	for i: int in range(SimConstants.GOVERNOR_COUNT):
		_lan_gov_option.add_item("%d%% %s" % [SimConstants.governor_pct(i), SimConstants.governor_short_name(i)])
	_lan_gov_option.select(SimConstants.GovernorLevel.CRUISER)
	_lan_gov_option.item_selected.connect(func(_idx: int) -> void:
		if _lan_is_hosting:
			_emit_lan_lobby_config()
	)
	host_cfg_row.add_child(_lan_gov_option)

	_lan_host_btn = _make_button("Host Room", ACCENT_GREEN, 18, Vector2(0.0, 52.0))
	_lan_host_btn.pressed.connect(func() -> void:
		_click()
		var t_idx: int = clampi(_lan_track_option.selected, 0, TRACK_CATALOG.size() - 1)
		var tid: String = String(TRACK_CATALOG[t_idx]["id"])
		var g_idx: int = mini(clampi(_lan_gov_option.selected, 0, 3), int(_parent_settings["speed_cap_ceiling"]))
		lan_host_requested.emit(_get_lan_player_name(), tid, g_idx)
	)
	hv.add_child(_lan_host_btn)

	_lan_host_active_box = VBoxContainer.new()
	_lan_host_active_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lan_host_active_box.add_theme_constant_override("separation", 8)
	_lan_host_active_box.visible = false
	hv.add_child(_lan_host_active_box)

	var code_box := PanelContainer.new()
	var code_st := StyleBoxFlat.new()
	code_st.bg_color = Color(0.10, 0.24, 0.36, 0.94)
	code_st.border_color = ACCENT_GOLD
	code_st.set_border_width_all(2)
	code_st.set_corner_radius_all(12)
	code_st.content_margin_top = 8
	code_st.content_margin_bottom = 8
	code_box.add_theme_stylebox_override("panel", code_st)
	_lan_host_active_box.add_child(code_box)

	var code_v := VBoxContainer.new()
	code_box.add_child(code_v)

	_lan_room_code_lbl = Label.new()
	_lan_room_code_lbl.text = "ROOM ----"
	_lan_room_code_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lan_room_code_lbl.add_theme_font_size_override("font_size", 34)
	_lan_room_code_lbl.add_theme_color_override("font_color", ACCENT_GOLD)
	code_v.add_child(_lan_room_code_lbl)

	_lan_host_addr_lbl = Label.new()
	_lan_host_addr_lbl.text = "Local Wi-Fi Address: 127.0.0.1 : 45872"
	_lan_host_addr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lan_host_addr_lbl.add_theme_font_size_override("font_size", 12)
	_lan_host_addr_lbl.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
	code_v.add_child(_lan_host_addr_lbl)

	_lan_host_active_box.add_child(_make_section_label("Connected Players (1-4)"))
	_lan_players_vbox = VBoxContainer.new()
	_lan_players_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lan_players_vbox.add_theme_constant_override("separation", 6)
	_lan_host_active_box.add_child(_lan_players_vbox)

	_lan_start_btn = _make_button("Start LAN Race!", ACCENT_GREEN, 18, Vector2(0.0, 50.0))
	_lan_start_btn.pressed.connect(func() -> void:
		_click()
		lan_start_match.emit()
	)
	_lan_host_active_box.add_child(_lan_start_btn)

	# RIGHT: Join Room (Discovered + Manual IP fallback)
	var join_card := _make_sub_card()
	join_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(join_card)

	var jv := VBoxContainer.new()
	jv.add_theme_constant_override("separation", 10)
	join_card.add_child(jv)

	jv.add_child(_make_section_label("Join a Room on Home Wi-Fi"))

	var rooms_scroll := ScrollContainer.new()
	rooms_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rooms_scroll.custom_minimum_size = Vector2(0.0, 180.0)
	jv.add_child(rooms_scroll)

	_lan_rooms_vbox = VBoxContainer.new()
	_lan_rooms_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_rooms_vbox.add_theme_constant_override("separation", 8)
	rooms_scroll.add_child(_lan_rooms_vbox)

	jv.add_child(_make_section_label("Manual IP Fallback"))
	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 8)
	jv.add_child(ip_row)

	_lan_ip_edit = LineEdit.new()
	_lan_ip_edit.placeholder_text = "192.168.1.10"
	_lan_ip_edit.text = "127.0.0.1"
	_lan_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_ip_edit.custom_minimum_size = Vector2(0.0, 40.0)
	ip_row.add_child(_lan_ip_edit)

	_lan_port_edit = LineEdit.new()
	_lan_port_edit.text = "45872"
	_lan_port_edit.placeholder_text = "Port"
	_lan_port_edit.custom_minimum_size = Vector2(82.0, 40.0)
	ip_row.add_child(_lan_port_edit)

	var connect_btn := _make_button("Connect", ACCENT_BLUE, 15, Vector2(104.0, 40.0))
	connect_btn.pressed.connect(func() -> void:
		_click()
		var ip_str: String = _lan_ip_edit.text.strip_edges()
		if ip_str.is_empty():
			ip_str = "127.0.0.1"
		var port_str: String = _lan_port_edit.text.strip_edges()
		var port_val: int = 45872
		if port_str.is_valid_int():
			port_val = clampi(port_str.to_int(), 1024, 65535)
		lan_join_requested.emit(ip_str, port_val, _get_lan_player_name())
	)
	ip_row.add_child(connect_btn)

	# Bottom Status Bar + Leave Button
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	vbox.add_child(foot)

	_lan_status_lbl = Label.new()
	_lan_status_lbl.text = "Ready to host or join a home Wi-Fi race."
	_lan_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_status_lbl.add_theme_font_size_override("font_size", 14)
	_lan_status_lbl.add_theme_color_override("font_color", Color(0.68, 0.90, 1.0))
	foot.add_child(_lan_status_lbl)

	_lan_leave_btn = _make_button("Leave / Close Room", ACCENT_RED, 14, Vector2(170.0, 38.0))
	_lan_leave_btn.visible = false
	_lan_leave_btn.pressed.connect(func() -> void:
		_click()
		lan_leave.emit()
	)
	foot.add_child(_lan_leave_btn)

	return margin


# ------------------------------------------------------------------------------
# 6. PAUSE OVERLAY SCREEN
# ------------------------------------------------------------------------------

func _build_pause_screen() -> Control:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)

	var card := _make_glass_panel(28, 28, 24, 24)
	card.custom_minimum_size = Vector2(380.0, 0.0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 11)
	card.add_child(vbox)

	var title_lbl := Label.new()
	title_lbl.text = "Paused"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 32)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(title_lbl)

	_pause_subtitle_lbl = Label.new()
	_pause_subtitle_lbl.text = "Take a breather!"
	_pause_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_subtitle_lbl.add_theme_font_size_override("font_size", 14)
	_pause_subtitle_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	vbox.add_child(_pause_subtitle_lbl)

	var res_btn := _make_button("Resume", ACCENT_GREEN, 18, Vector2(0.0, 50.0))
	res_btn.pressed.connect(func() -> void:
		_click()
		resume_requested.emit()
	)
	vbox.add_child(res_btn)

	_pause_rst_btn = _make_button("Restart", ACCENT_BLUE, 17, Vector2(0.0, 46.0))
	_pause_rst_btn.pressed.connect(func() -> void:
		_click()
		restart_requested.emit()
	)
	vbox.add_child(_pause_rst_btn)

	_pause_cam_btn = _make_button("Switch Camera", ACCENT_TEAL, 17, Vector2(0.0, 46.0))
	_pause_cam_btn.pressed.connect(func() -> void:
		_click()
		camera_cycle_requested.emit()
	)
	vbox.add_child(_pause_cam_btn)

	var cal_btn := _make_button("T12 Setup", ACCENT_VIOLET, 17, Vector2(0.0, 46.0))
	cal_btn.pressed.connect(func() -> void:
		_click()
		open_calibration.emit()
		show_screen("calibration")
	)
	vbox.add_child(cal_btn)

	var menu_btn := _make_button("Main Menu", ACCENT_SLATE, 17, Vector2(0.0, 46.0))
	menu_btn.pressed.connect(func() -> void:
		_click()
		return_to_title.emit()
	)
	vbox.add_child(menu_btn)

	return center


# ------------------------------------------------------------------------------
# 7. RESULTS SCREEN (RACE PODIUM OR LESSON COMPLETE CELEBRATION)
# ------------------------------------------------------------------------------

func _build_results_screen() -> Control:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)

	var card := _make_glass_panel(30, 30, 24, 24)
	card.custom_minimum_size = Vector2(600.0, 0.0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	_res_title_lbl = Label.new()
	_res_title_lbl.text = "Race Finished!"
	_res_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_title_lbl.add_theme_font_size_override("font_size", 34)
	_res_title_lbl.add_theme_color_override("font_color", ACCENT_GOLD)
	vbox.add_child(_res_title_lbl)

	_res_subtitle_lbl = Label.new()
	_res_subtitle_lbl.text = "Backyard Oval"
	_res_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_subtitle_lbl.add_theme_font_size_override("font_size", 16)
	_res_subtitle_lbl.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
	vbox.add_child(_res_subtitle_lbl)

	# --- LESSON CELEBRATION BODY ---
	_res_lesson_box = VBoxContainer.new()
	_res_lesson_box.add_theme_constant_override("separation", 12)
	vbox.add_child(_res_lesson_box)

	var star_center := CenterContainer.new()
	_res_lesson_stars = MenuStarRow.new(3, 24.0, 62.0)
	star_center.add_child(_res_lesson_stars)
	_res_lesson_box.add_child(star_center)

	_res_lesson_msg_lbl = Label.new()
	_res_lesson_msg_lbl.text = "Superstar RC Driving!"
	_res_lesson_msg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_lesson_msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_res_lesson_msg_lbl.add_theme_font_size_override("font_size", 18)
	_res_lesson_msg_lbl.add_theme_color_override("font_color", Color.WHITE)
	_res_lesson_box.add_child(_res_lesson_msg_lbl)

	_res_badge_banner = PanelContainer.new()
	var b_st := StyleBoxFlat.new()
	b_st.bg_color = Color(0.54, 0.38, 0.06, 0.92)
	b_st.border_color = ACCENT_GOLD
	b_st.set_border_width_all(2)
	b_st.set_corner_radius_all(12)
	b_st.content_margin_top = 8
	b_st.content_margin_bottom = 8
	_res_badge_banner.add_theme_stylebox_override("panel", b_st)
	_res_badge_banner.visible = false
	var b_lbl := Label.new()
	b_lbl.text = "NEW BADGE UNLOCKED: JUNIOR TUX DRIVER!"
	b_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b_lbl.add_theme_font_size_override("font_size", 16)
	b_lbl.add_theme_color_override("font_color", Color(1.0, 0.95, 0.72))
	_res_badge_banner.add_child(b_lbl)
	_res_lesson_box.add_child(_res_badge_banner)

	var stats_card := _make_sub_card()
	_res_lesson_box.add_child(stats_card)
	_res_lesson_stats_lbl = Label.new()
	_res_lesson_stats_lbl.text = "Time: 00:32.1   |   Wall Bumps: 0   |   Smooth Control!"
	_res_lesson_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_lesson_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_res_lesson_stats_lbl.add_theme_font_size_override("font_size", 14)
	_res_lesson_stats_lbl.add_theme_color_override("font_color", TEXT_PRIMARY)
	stats_card.add_child(_res_lesson_stats_lbl)

	var l_btns := HBoxContainer.new()
	l_btns.add_theme_constant_override("separation", 10)
	_res_lesson_box.add_child(l_btns)

	_res_next_lesson_btn = _make_button("Next Lesson ->", ACCENT_GREEN, 16, Vector2(0.0, 50.0))
	_res_next_lesson_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_next_lesson_btn.pressed.connect(func() -> void:
		_click()
		start_lesson.emit(mini(_res_active_lesson_id + 1, 6))
	)
	l_btns.add_child(_res_next_lesson_btn)

	_res_replay_lesson_btn = _make_button("Replay", ACCENT_BLUE, 16, Vector2(0.0, 50.0))
	_res_replay_lesson_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_replay_lesson_btn.pressed.connect(func() -> void:
		_click()
		start_lesson.emit(_res_active_lesson_id)
	)
	l_btns.add_child(_res_replay_lesson_btn)

	_res_lesson_map_btn = _make_button("Lesson Map", ACCENT_SLATE, 16, Vector2(0.0, 50.0))
	_res_lesson_map_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_lesson_map_btn.pressed.connect(func() -> void:
		_click()
		show_screen("lesson_picker")
	)
	l_btns.add_child(_res_lesson_map_btn)

	# --- RACE PODIUM BODY ---
	_res_race_box = VBoxContainer.new()
	_res_race_box.add_theme_constant_override("separation", 12)
	vbox.add_child(_res_race_box)

	_res_podium_vbox = VBoxContainer.new()
	_res_podium_vbox.add_theme_constant_override("separation", 8)
	_res_race_box.add_child(_res_podium_vbox)

	var r_btns := HBoxContainer.new()
	r_btns.add_theme_constant_override("separation", 10)
	_res_race_box.add_child(r_btns)

	_res_race_again_btn = _make_button("Race Again", ACCENT_GREEN, 16, Vector2(0.0, 50.0))
	_res_race_again_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_race_again_btn.pressed.connect(func() -> void:
		_click()
		restart_requested.emit()
	)
	r_btns.add_child(_res_race_again_btn)

	_res_change_track_btn = _make_button("Race Setup", ACCENT_BLUE, 16, Vector2(0.0, 50.0))
	_res_change_track_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_change_track_btn.pressed.connect(func() -> void:
		_click()
		if _res_is_lan:
			_res_is_lan = false
			lan_leave.emit()
		show_screen("race_setup")
	)
	r_btns.add_child(_res_change_track_btn)

	var home_btn := _make_button("Main Menu", ACCENT_SLATE, 15, Vector2(0.0, 42.0))
	home_btn.pressed.connect(func() -> void:
		_click()
		return_to_title.emit()
	)
	vbox.add_child(home_btn)

	return center


# ------------------------------------------------------------------------------
# 8. PARENT CORNER SCREEN
# ------------------------------------------------------------------------------

func _build_parent_corner_screen() -> Control:
	var margin := _make_screen_margin()
	var card := _make_glass_panel(26, 26, 20, 20)
	margin.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 14)
	vbox.add_child(hdr)

	var back_btn := _make_button("<- Back", ACCENT_SLATE, 15, Vector2(104.0, 40.0))
	back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back_btn.pressed.connect(func() -> void:
		_click()
		show_screen("title")
	)
	hdr.add_child(back_btn)

	var title_v := VBoxContainer.new()
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_v)

	var title_lbl := Label.new()
	title_lbl.text = "Parent Corner"
	title_lbl.add_theme_font_size_override("font_size", 26)
	title_lbl.add_theme_color_override("font_color", Color.WHITE)
	title_v.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "Calm safety caps, learning aids, touch controls, and audio settings."
	sub_lbl.add_theme_font_size_override("font_size", 13)
	sub_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	title_v.add_child(sub_lbl)

	# Scrollable settings list
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	# 1. Speed Cap Ceiling Lock
	var cap_row := _make_setting_row(
		"Speed Cap Ceiling Lock",
		"Maximum speed stop children can select in races."
	)
	list.add_child(cap_row["panel"] as Control)
	var cap_ctrl: HBoxContainer = cap_row["controls"] as HBoxContainer
	_pc_cap_btns.clear()
	for i: int in range(SimConstants.GOVERNOR_COUNT):
		var b := _make_button("%d%%" % SimConstants.governor_pct(i), ACCENT_SLATE, 14, Vector2(72.0, 38.0))
		b.pressed.connect(func() -> void:
			_click()
			_parent_settings["speed_cap_ceiling"] = i
			_emit_parent_settings()
		)
		cap_ctrl.add_child(b)
		_pc_cap_btns.append(b)

	# 2. Unlock All Lessons & Tracks
	var unl_row := _make_setting_row(
		"Unlock All Lessons & Tracks",
		"Let kids jump into any RC Driving School lesson or track right away."
	)
	list.add_child(unl_row["panel"] as Control)
	_pc_unlock_btn = _make_button("OFF", ACCENT_SLATE, 14, Vector2(130.0, 38.0))
	_pc_unlock_btn.pressed.connect(func() -> void:
		_click()
		_parent_settings["unlock_all"] = not bool(_parent_settings["unlock_all"])
		_emit_parent_settings()
	)
	(unl_row["controls"] as HBoxContainer).add_child(_pc_unlock_btn)

	# 3. Orientation Turn Arcs Override
	var arc_row := _make_setting_row(
		"Orientation Turn Arcs (Blue L / Orange R)",
		"Auto fades arcs during lessons; override Always On or Always Off."
	)
	list.add_child(arc_row["panel"] as Control)
	var arc_ctrl: HBoxContainer = arc_row["controls"] as HBoxContainer
	_pc_arcs_btns.clear()
	for pair: Array in [["auto", "Auto"], ["on", "Always On"], ["off", "Always Off"]]:
		var m_key: String = String(pair[0])
		var m_lbl: String = String(pair[1])
		var ab := _make_button(m_lbl, ACCENT_SLATE, 13, Vector2(96.0, 38.0))
		ab.pressed.connect(func() -> void:
			_click()
			_parent_settings["turn_arcs_override"] = m_key
			_emit_parent_settings()
		)
		arc_ctrl.add_child(ab)
		_pc_arcs_btns[m_key] = ab

	# 4. Family Catch-Up Default
	var cu_row := _make_setting_row(
		"Family Catch-Up Default",
		"Gives trailing human players a gentle +8% speed boost in multiplayer."
	)
	list.add_child(cu_row["panel"] as Control)
	_pc_catchup_btn = _make_button("OFF", ACCENT_SLATE, 14, Vector2(130.0, 38.0))
	_pc_catchup_btn.pressed.connect(func() -> void:
		_click()
		_parent_settings["family_catchup_default"] = not bool(_parent_settings["family_catchup_default"])
		_emit_parent_settings()
	)
	(cu_row["controls"] as HBoxContainer).add_child(_pc_catchup_btn)

	# 5. On-Screen Touch Gimbals
	var tch_row := _make_setting_row(
		"On-Screen Touch Gimbals",
		"Auto enables twin-stick touch controls on tablets and phones."
	)
	list.add_child(tch_row["panel"] as Control)
	var tch_ctrl: HBoxContainer = tch_row["controls"] as HBoxContainer
	_pc_touch_btns.clear()
	for pair: Array in [["auto", "Auto"], ["on", "Always On"], ["off", "Off"]]:
		var t_key: String = String(pair[0])
		var t_lbl: String = String(pair[1])
		var tb := _make_button(t_lbl, ACCENT_SLATE, 13, Vector2(96.0, 38.0))
		tb.pressed.connect(func() -> void:
			_click()
			_parent_settings["touch_gimbals_mode"] = t_key
			_emit_parent_settings()
		)
		tch_ctrl.add_child(tb)
		_pc_touch_btns[t_key] = tb

	# 6. Audio Volume Slider + Mute Toggle
	var aud_row := _make_setting_row(
		"Audio Volume & Mute",
		"Adjust gentle RC electric motor hum and cheerful sound effects."
	)
	list.add_child(aud_row["panel"] as Control)
	var aud_ctrl: HBoxContainer = aud_row["controls"] as HBoxContainer

	_pc_vol_slider = HSlider.new()
	_pc_vol_slider.min_value = 0.0
	_pc_vol_slider.max_value = 100.0
	_pc_vol_slider.step = 5.0
	_pc_vol_slider.value = 75.0
	_pc_vol_slider.custom_minimum_size = Vector2(150.0, 28.0)
	_pc_vol_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pc_vol_slider.value_changed.connect(func(v: float) -> void:
		_parent_settings["audio_volume"] = clampf(v / 100.0, 0.0, 1.0)
		_pc_vol_lbl.text = "%d%%" % int(round(v))
		parent_settings_changed.emit(get_parent_settings())
	)
	aud_ctrl.add_child(_pc_vol_slider)

	_pc_vol_lbl = Label.new()
	_pc_vol_lbl.text = "75%"
	_pc_vol_lbl.custom_minimum_size = Vector2(44.0, 0.0)
	_pc_vol_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pc_vol_lbl.add_theme_font_size_override("font_size", 14)
	_pc_vol_lbl.add_theme_color_override("font_color", Color.WHITE)
	aud_ctrl.add_child(_pc_vol_lbl)

	_pc_mute_btn = _make_button("Sound ON", ACCENT_TEAL, 13, Vector2(104.0, 38.0))
	_pc_mute_btn.pressed.connect(func() -> void:
		_click()
		_parent_settings["audio_muted"] = not bool(_parent_settings["audio_muted"])
		_emit_parent_settings()
	)
	aud_ctrl.add_child(_pc_mute_btn)

	# 6b. Voice Coach & Read-Along Captions
	var vc_row := _make_setting_row(
		"Voice Coach & Read-Along",
		"Speaks short sight-word cues with word-by-word highlighting (optional voice pack or OS voice)."
	)
	list.add_child(vc_row["panel"] as Control)
	var vc_ctrl: HBoxContainer = vc_row["controls"] as HBoxContainer

	_pc_voice_status_lbl = Label.new()
	_pc_voice_status_lbl.text = "Native OS Voice"
	_pc_voice_status_lbl.add_theme_font_size_override("font_size", 11)
	_pc_voice_status_lbl.add_theme_color_override("font_color", Color(0.62, 0.88, 1.0))
	vc_ctrl.add_child(_pc_voice_status_lbl)

	_pc_voice_btn = _make_button("ON", ACCENT_GREEN, 14, Vector2(118.0, 38.0))
	_pc_voice_btn.pressed.connect(func() -> void:
		_click()
		_parent_settings["voice_coach_enabled"] = not bool(_parent_settings["voice_coach_enabled"])
		_emit_parent_settings()
	)
	vc_ctrl.add_child(_pc_voice_btn)

	# 7. Reset Progress (safe 2-click confirmation)
	var rst_row := _make_setting_row(
		"Reset Driving School Progress",
		"Clears earned stars and Junior Tux Driver badge for a fresh start."
	)
	list.add_child(rst_row["panel"] as Control)
	_pc_reset_btn = _make_button("Reset Progress", ACCENT_RED, 14, Vector2(200.0, 38.0))
	_pc_reset_btn.pressed.connect(func() -> void:
		_click()
		if not _pc_reset_armed:
			_pc_reset_armed = true
			_pc_reset_btn.text = "Tap Again to Confirm!"
			_style_button(_pc_reset_btn, Color(0.92, 0.16, 0.14))
		else:
			_pc_reset_armed = false
			_lesson_stars = [0, 0, 0, 0, 0, 0]
			_junior_driver_badge = false
			_refresh_title_progress()
			_refresh_lesson_picker()
			_pc_reset_btn.text = "Progress Cleared"
			_style_button(_pc_reset_btn, ACCENT_SLATE)
			reset_progress_requested.emit()
	)
	(rst_row["controls"] as HBoxContainer).add_child(_pc_reset_btn)

	_refresh_parent_corner_ui()
	return margin


# ==============================================================================
# SCREEN POPULATION & REFRESH HELPERS
# ==============================================================================

func _populate_title_screen(context: Dictionary) -> void:
	if context.has("controller_status"):
		_title_ctrl_lbl.text = String(context["controller_status"])
	_refresh_title_progress()


func _refresh_title_progress() -> void:
	if _title_stars_lbl == null:
		return
	var total: int = 0
	for s: int in _lesson_stars:
		total += s
	_title_stars_lbl.text = "%d / 18 Stars" % total
	if _junior_driver_badge:
		_title_badge_lbl.text = "JUNIOR TUX DRIVER BADGE"
		_title_badge_lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.72))
		_title_badge_style.bg_color = Color(0.56, 0.38, 0.06, 0.94)
		_title_badge_style.border_color = ACCENT_GOLD
	else:
		_title_badge_lbl.text = "Finish Lesson 6 for Junior Tux Driver"
		_title_badge_lbl.add_theme_color_override("font_color", TEXT_MUTED)
		_title_badge_style.bg_color = Color(0.14, 0.19, 0.28, 0.90)
		_title_badge_style.border_color = Color(0.46, 0.56, 0.70, 0.55)


func _refresh_lesson_picker() -> void:
	if _lp_cards.is_empty():
		return
	var total: int = 0
	for s: int in _lesson_stars:
		total += s
	_lp_total_stars_lbl.text = "%d / 18 Stars" % total
	var unlock_all: bool = bool(_parent_settings["unlock_all"])
	if _junior_driver_badge:
		_lp_badge_lbl.text = "Junior Tux Driver Badge Earned!"
	elif unlock_all:
		_lp_badge_lbl.text = "All lessons unlocked via Parent Corner"
	else:
		_lp_badge_lbl.text = "Complete each lesson to unlock the next!"

	for i: int in range(_lp_cards.size()):
		var entry: Dictionary = _lp_cards[i]
		var lid: int = int(entry["id"])
		var stars_earned: int = _lesson_stars[i]
		var unlocked: bool = unlock_all or lid == 1 or _lesson_stars[i - 1] > 0 or stars_earned > 0

		var sw: MenuStarRow = entry["stars"] as MenuStarRow
		sw.set_stars(stars_earned, 3)

		var btn: Button = entry["button"] as Button
		var accent: Color = entry["accent"] as Color
		btn.disabled = not unlocked
		if unlocked:
			btn.text = "REPLAY" if stars_earned > 0 else "DRIVE!"
			_style_button(btn, accent)
		else:
			btn.text = "LOCKED"
			_style_button(btn, Color(0.16, 0.20, 0.28))


func _populate_race_setup(context: Dictionary) -> void:
	var party: bool = bool(context.get("party_mode", false))
	_rs_title_lbl.text = "2-4P Party Race Setup" if party else "Quick Race Setup"
	if context.has("party_mode"):
		if party:
			_rs_human_count = clampi(int(context.get("human_count", 2)), 2, 4)
			_rs_ai_count = mini(int(context.get("ai_count", 1)), 4 - _rs_human_count)
		else:
			_rs_human_count = clampi(int(context.get("human_count", 1)), 1, 4)
			_rs_ai_count = mini(int(context.get("ai_count", 2)), 4 - _rs_human_count)
	if context.has("track_id"):
		_rs_track_id = String(context["track_id"])
	if context.has("governor_idx"):
		_rs_governor_idx = clampi(int(context["governor_idx"]), 0, 3)
	if context.has("laps"):
		_rs_laps = clampi(int(context["laps"]), 1, 5)
	if context.has("powerups_enabled"):
		_rs_powerups_enabled = bool(context["powerups_enabled"])
	if context.has("family_catchup"):
		_rs_family_catchup = bool(context["family_catchup"])
	elif context.has("party_mode"):
		_rs_family_catchup = bool(_parent_settings["family_catchup_default"])
	if context.has("kid_boost_kart_id"):
		_rs_kid_boost_kart_id = int(context["kid_boost_kart_id"])
	if context.has("connected_hid_count"):
		_rs_connected_hid_count = maxi(int(context["connected_hid_count"]), 0)
	else:
		_rs_connected_hid_count = Input.get_connected_joypads().size()
	if context.has("touch_active"):
		_rs_touch_active = bool(context["touch_active"])
	_refresh_race_setup_buttons()


func _refresh_race_setup_buttons() -> void:
	if _rs_track_btns.is_empty():
		return
	var cap: int = int(_parent_settings["speed_cap_ceiling"])
	if _rs_governor_idx > cap:
		_rs_governor_idx = cap

	for tid: String in _rs_track_btns.keys():
		var btn: Button = _rs_track_btns[tid] as Button
		var active: bool = (tid == _rs_track_id)
		_style_button(btn, ACCENT_BLUE if active else ACCENT_SLATE, active)

	_rs_cap_note_lbl.text = (
		"(Parent Speed Cap: max %d%%)" % SimConstants.governor_pct(cap)
		if cap < 3
		else ""
	)

	var gov_cols: Array[Color] = [ACCENT_GREEN, ACCENT_BLUE, ACCENT_ORANGE, ACCENT_RED]
	for i: int in range(_rs_gov_btns.size()):
		var gb: Button = _rs_gov_btns[i]
		var allowed: bool = i <= cap
		gb.disabled = not allowed
		var selected: bool = (i == _rs_governor_idx)
		_style_button(gb, gov_cols[i] if selected else ACCENT_SLATE, selected)

	for i: int in range(_rs_human_btns.size()):
		var hb: Button = _rs_human_btns[i]
		var sel: bool = ((i + 1) == _rs_human_count)
		_style_button(hb, ACCENT_ORANGE if sel else ACCENT_SLATE, sel)

	var max_ai: int = 4 - _rs_human_count
	for i: int in range(_rs_ai_btns.size()):
		var ab: Button = _rs_ai_btns[i]
		ab.disabled = i > max_ai
		var sel: bool = (i == _rs_ai_count)
		_style_button(ab, ACCENT_TEAL if sel else ACCENT_SLATE, sel)

	for l_cnt: int in _rs_lap_btns.keys():
		var lb: Button = _rs_lap_btns[l_cnt] as Button
		var sel: bool = (l_cnt == _rs_laps)
		_style_button(lb, ACCENT_VIOLET if sel else ACCENT_SLATE, sel)

	_rs_powerups_btn.text = (
		"Power-Ups: ON (Turbo, Bubble, Confetti, Magnet)"
		if _rs_powerups_enabled
		else "Power-Ups: OFF (Pure Driving)"
	)
	_style_button(_rs_powerups_btn, ACCENT_BLUE if _rs_powerups_enabled else ACCENT_SLATE, _rs_powerups_enabled)

	_rs_catchup_btn.text = (
		"Family Catch-Up: ON (+8% for trailing players)"
		if _rs_family_catchup
		else "Family Catch-Up: OFF"
	)
	_style_button(_rs_catchup_btn, ACCENT_GREEN if _rs_family_catchup else ACCENT_SLATE, _rs_family_catchup)

	if _rs_kid_boost_kart_id >= _rs_human_count:
		_rs_kid_boost_kart_id = -1
	if _rs_kid_boost_btn != null:
		if _rs_kid_boost_kart_id >= 0:
			var p_names: Array[String] = ["Tux", "Penny", "Wilber", "Puffy"]
			var pname: String = p_names[posmod(_rs_kid_boost_kart_id, p_names.size())]
			_rs_kid_boost_btn.text = "Super Kid Boost: P%d %s (SUPER OP! +45%% speed, slower rivals, no confetti slow)" % [
				_rs_kid_boost_kart_id + 1,
				pname,
			]
			_style_button(_rs_kid_boost_btn, ACCENT_ORANGE, true)
		else:
			_rs_kid_boost_btn.text = "Super Kid Boost: OFF (Click to give a kid a SUPER OP kart!)"
			_style_button(_rs_kid_boost_btn, ACCENT_SLATE, false)

	if _rs_ctrl_note_lbl != null:
		if _rs_human_count <= 1:
			_rs_ctrl_note_lbl.visible = false
		else:
			var available_inputs: int = _rs_connected_hid_count + 2 + (1 if _rs_touch_active else 0)
			_rs_ctrl_note_lbl.visible = true
			if _rs_human_count > available_inputs:
				var missing: int = _rs_human_count - available_inputs
				_rs_ctrl_note_lbl.text = "Controller Note: %d USB controller(s) connected (+2 keyboards). Plug in %d more T12 or gamepad(s) so all %d players can drive." % [
					_rs_connected_hid_count,
					missing,
					_rs_human_count,
				]
				_rs_ctrl_note_lbl.add_theme_color_override("font_color", ACCENT_GOLD)
			else:
				_rs_ctrl_note_lbl.text = "Controls Ready for %dP: %d USB controller(s) + Keyboard P1 (WASD) / P2 (IJKL)." % [
					_rs_human_count,
					_rs_connected_hid_count,
				]
				_rs_ctrl_note_lbl.add_theme_color_override("font_color", TEXT_MUTED)


func _populate_calibration(context: Dictionary) -> void:
	var devices: Array = context.get("devices", []) as Array
	var selected_id: int = int(context.get("selected_device_id", -1))
	if not devices.is_empty():
		_refresh_calibration_device_list(devices, selected_id)
	else:
		_cal_device_option.visible = false
		_cal_device_lbl.text = String(
			context.get("device_label", "Controller: Plug in T12 USB-C (HID) or Gamepad")
		)
	if context.has("wizard"):
		update_calibration(context["wizard"], devices, selected_id)
	elif context.has("status"):
		update_calibration(context["status"], devices, selected_id)


func _refresh_calibration_device_list(device_list: Array, selected_device_id: int) -> void:
	var ids: Array[int] = []
	for d_var: Variant in device_list:
		if d_var is Dictionary:
			ids.append(int((d_var as Dictionary).get("id", -1)))
	if ids != _cal_device_ids:
		_cal_device_ids = ids
		_cal_device_option.clear()
		for d_var: Variant in device_list:
			if d_var is Dictionary:
				var d: Dictionary = d_var as Dictionary
				var label: String = String(d.get("name", "Controller"))
				if bool(d.get("is_rc_tx", false)):
					label = "[T12 RC] %s" % label
				_cal_device_option.add_item(label)
	_cal_device_option.visible = not _cal_device_ids.is_empty()
	if selected_device_id >= 0:
		var pos: int = _cal_device_ids.find(selected_device_id)
		if pos >= 0:
			_cal_device_option.select(pos)


func _populate_lan_lobby(context: Dictionary) -> void:
	if context.has("player_name") and not String(context["player_name"]).is_empty():
		_lan_name_edit.text = String(context["player_name"])
	var cap: int = int(_parent_settings["speed_cap_ceiling"])
	for i: int in range(SimConstants.GOVERNOR_COUNT):
		_lan_gov_option.set_item_disabled(i, i > cap)
	if _lan_gov_option.selected > cap:
		_lan_gov_option.select(cap)
	if not context.is_empty():
		update_lan_lobby(context)


func _populate_pause(context: Dictionary) -> void:
	var sub: String = String(context.get("subtitle", "Take a breather!"))
	_pause_subtitle_lbl.text = sub
	var cam: String = String(context.get("camera_name", ""))
	_pause_cam_btn.text = ("Switch Camera (%s)" % cam) if not cam.is_empty() else "Switch Camera"
	var is_lan_client: bool = bool(context.get("is_lan_client", false))
	if _pause_rst_btn != null:
		_pause_rst_btn.disabled = is_lan_client
		_pause_rst_btn.text = "Restart (Host Controls)" if is_lan_client else "Restart"
		_style_button(_pause_rst_btn, ACCENT_SLATE if is_lan_client else ACCENT_BLUE)


func _populate_results(context: Dictionary) -> void:
	var mode: String = String(context.get("mode", "race")).to_lower()
	var is_lesson: bool = (mode == "lesson")
	_res_is_lan = bool(context.get("is_lan", false))
	_res_lesson_box.visible = is_lesson
	_res_race_box.visible = not is_lesson

	if is_lesson:
		_res_active_lesson_id = clampi(int(context.get("lesson_id", 1)), 1, 6)
		var ltitle: String = String(context.get("title", "Lesson %d" % _res_active_lesson_id))
		var stars: int = clampi(int(context.get("stars_earned", 1)), 1, 3)
		var elapsed: float = float(context.get("elapsed_s", 0.0))
		var bumps: int = int(context.get("wall_bumps", 0))
		var cones: int = int(context.get("cones_knocked", 0))
		var badge_new: bool = bool(context.get("badge_unlocked", false))

		_res_title_lbl.text = "Lesson Complete!"
		_res_subtitle_lbl.text = ltitle
		_res_lesson_stars.set_stars(stars, 3)
		_res_badge_banner.visible = badge_new

		if context.has("message"):
			_res_lesson_msg_lbl.text = String(context["message"])
		elif stars == 3:
			_res_lesson_msg_lbl.text = "Superstar RC Driver! Super smooth control!"
		elif stars == 2:
			_res_lesson_msg_lbl.text = "Awesome driving! Try again with fewer bumps for 3 gold stars!"
		else:
			_res_lesson_msg_lbl.text = "You did it! Practise smooth sticks to earn more stars!"

		var smooth_note: String = "Silky smooth!" if bumps == 0 else (
			"Steady driving!" if bumps <= 2 else "Gentle feathering helps avoid bumpers!"
		)
		var cone_part: String = ("   |   Cones Tipped: %d" % cones) if (cones > 0 or _res_active_lesson_id == 5) else ""
		_res_lesson_stats_lbl.text = "Time: %s   |   Wall Bumps: %d%s   |   %s" % [
			_format_time(elapsed),
			bumps,
			cone_part,
			smooth_note,
		]
		_res_next_lesson_btn.visible = (_res_active_lesson_id < 6)
	else:
		var track_name: String = String(context.get("track_name", _track_display_name(_rs_track_id)))
		var standings: Array = context.get("standings", []) as Array
		var is_lan_client: bool = bool(context.get("is_lan_client", false))
		_res_title_lbl.text = "Race Podium!"
		var winner_name: String = "Great Race!"
		if not standings.is_empty():
			winner_name = "%s Wins on %s!" % [_standing_name(standings[0], 0), track_name]
		_res_subtitle_lbl.text = winner_name

		if is_lan_client:
			_res_race_again_btn.text = "Waiting for Host..."
			_res_race_again_btn.disabled = true
			_style_button(_res_race_again_btn, ACCENT_SLATE)
		else:
			_res_race_again_btn.text = "Race Again"
			_res_race_again_btn.disabled = false
			_style_button(_res_race_again_btn, ACCENT_GREEN)

		for child: Node in _res_podium_vbox.get_children():
			child.queue_free()

		var medal_cols: Array[Color] = [
			Color(0.98, 0.78, 0.16),  # 1st Gold
			Color(0.76, 0.84, 0.94),  # 2nd Silver
			Color(0.90, 0.56, 0.28),  # 3rd Bronze
			Color(0.56, 0.68, 0.82),  # 4th Slate
		]
		for i: int in range(mini(standings.size(), 4)):
			var s_item: Variant = standings[i]
			var pname: String = _standing_name(s_item, i)
			var pal_idx: int = _standing_palette(s_item, i)
			var total_t: float = _standing_float(s_item, "finish_time", 0.0)
			var best_t: float = _standing_float(s_item, "best_lap_time", 0.0)
			var pal: Dictionary = SimConstants.get_kart_palette(pal_idx)

			var row_card := _make_sub_card()
			var rstyle := (row_card.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
			var mcol: Color = medal_cols[mini(i, 3)]
			rstyle.border_color = Color(mcol.r, mcol.g, mcol.b, 0.85)
			rstyle.set_border_width_all(2 if i == 0 else 1)
			row_card.add_theme_stylebox_override("panel", rstyle)
			_res_podium_vbox.add_child(row_card)

			var rh := HBoxContainer.new()
			rh.add_theme_constant_override("separation", 12)
			row_card.add_child(rh)

			var rank_lbl := Label.new()
			rank_lbl.text = _ordinal(i + 1)
			rank_lbl.custom_minimum_size = Vector2(46.0, 0.0)
			rank_lbl.add_theme_font_size_override("font_size", 18)
			rank_lbl.add_theme_color_override("font_color", mcol)
			rh.add_child(rank_lbl)

			var swatch := ColorRect.new()
			swatch.color = pal["body"] as Color
			swatch.custom_minimum_size = Vector2(16.0, 22.0)
			swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			rh.add_child(swatch)

			var name_lbl := Label.new()
			name_lbl.text = pname
			name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			name_lbl.add_theme_font_size_override("font_size", 17)
			name_lbl.add_theme_color_override("font_color", Color.WHITE)
			rh.add_child(name_lbl)

			var time_lbl := Label.new()
			var tot_str: String = _format_time(total_t) if total_t > 0.0 else "RACING"
			var bst_str: String = _format_time(best_t) if best_t > 0.0 else "--:--.-"
			time_lbl.text = "TOTAL %s   |   BEST %s" % [tot_str, bst_str]
			time_lbl.add_theme_font_size_override("font_size", 13)
			time_lbl.add_theme_color_override("font_color", TEXT_MUTED)
			rh.add_child(time_lbl)


func _refresh_parent_corner_ui() -> void:
	if _pc_cap_btns.is_empty():
		return
	var cap: int = int(_parent_settings["speed_cap_ceiling"])
	for i: int in range(_pc_cap_btns.size()):
		var sel: bool = (i == cap)
		_style_button(_pc_cap_btns[i], ACCENT_BLUE if sel else ACCENT_SLATE, sel)

	var unl: bool = bool(_parent_settings["unlock_all"])
	_pc_unlock_btn.text = "UNLOCKED" if unl else "OFF"
	_style_button(_pc_unlock_btn, ACCENT_GREEN if unl else ACCENT_SLATE, unl)

	var arc_mode: String = String(_parent_settings["turn_arcs_override"])
	for k: String in _pc_arcs_btns.keys():
		var sel: bool = (k == arc_mode)
		_style_button(_pc_arcs_btns[k] as Button, ACCENT_TEAL if sel else ACCENT_SLATE, sel)

	var cu: bool = bool(_parent_settings["family_catchup_default"])
	_pc_catchup_btn.text = "ON (+8%)" if cu else "OFF"
	_style_button(_pc_catchup_btn, ACCENT_GREEN if cu else ACCENT_SLATE, cu)

	var tm: String = String(_parent_settings["touch_gimbals_mode"])
	for k: String in _pc_touch_btns.keys():
		var sel: bool = (k == tm)
		_style_button(_pc_touch_btns[k] as Button, ACCENT_ORANGE if sel else ACCENT_SLATE, sel)

	var vol_pct: float = clampf(float(_parent_settings["audio_volume"]) * 100.0, 0.0, 100.0)
	_pc_vol_slider.set_value_no_signal(vol_pct)
	_pc_vol_lbl.text = "%d%%" % int(round(vol_pct))

	var muted: bool = bool(_parent_settings["audio_muted"])
	_pc_mute_btn.text = "MUTED" if muted else "Sound ON"
	_style_button(_pc_mute_btn, ACCENT_RED if muted else ACCENT_TEAL, muted)

	if _pc_voice_btn != null:
		var vc_on: bool = bool(_parent_settings.get("voice_coach_enabled", true))
		_pc_voice_btn.text = "ON" if vc_on else "OFF"
		_style_button(_pc_voice_btn, ACCENT_GREEN if vc_on else ACCENT_SLATE, vc_on)
	if _pc_voice_status_lbl != null:
		var blbl: String = String(_parent_settings.get("voice_backend_label", ""))
		_pc_voice_status_lbl.text = blbl if not blbl.is_empty() else "Optional Pack / OS Voice"

	if not _pc_reset_armed:
		_pc_reset_btn.text = "Reset Progress"
		_style_button(_pc_reset_btn, ACCENT_RED)


func _emit_parent_settings() -> void:
	_refresh_parent_corner_ui()
	_refresh_race_setup_buttons()
	_refresh_lesson_picker()
	parent_settings_changed.emit(get_parent_settings())


# ==============================================================================
# UI FACTORY HELPERS
# ==============================================================================

func _click() -> void:
	ui_button_clicked.emit()


func _get_lan_player_name() -> String:
	var n: String = _lan_name_edit.text.strip_edges() if _lan_name_edit != null else ""
	return DEFAULT_LAN_NAMES[0] if n.is_empty() else n


func _emit_lan_lobby_config() -> void:
	if _lan_track_option == null or _lan_gov_option == null:
		return
	var t_idx: int = clampi(_lan_track_option.selected, 0, TRACK_CATALOG.size() - 1)
	var tid: String = String(TRACK_CATALOG[t_idx]["id"])
	var g_idx: int = mini(clampi(_lan_gov_option.selected, 0, 3), int(_parent_settings["speed_cap_ceiling"]))
	lan_lobby_config_changed.emit(tid, g_idx)


func _make_screen_margin() -> MarginContainer:
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.add_theme_constant_override("margin_left", 42)
	m.add_theme_constant_override("margin_right", 42)
	m.add_theme_constant_override("margin_top", 26)
	m.add_theme_constant_override("margin_bottom", 26)
	return m


func _make_glass_panel(ml: int = 20, mr: int = 20, mt: int = 16, mb: int = 16) -> PanelContainer:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = PANEL_BG
	st.border_color = PANEL_BORDER
	st.set_border_width_all(1)
	st.set_corner_radius_all(14)
	st.content_margin_left = ml
	st.content_margin_right = mr
	st.content_margin_top = mt
	st.content_margin_bottom = mb
	p.add_theme_stylebox_override("panel", st)
	return p


func _make_sub_card() -> PanelContainer:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = CARD_BG
	st.border_color = Color(0.46, 0.58, 0.72, 0.34)
	st.set_border_width_all(1)
	st.set_corner_radius_all(12)
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", st)
	return p


func _make_section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.68, 0.88, 1.0))
	return l


func _make_setting_row(title: String, desc: String) -> Dictionary:
	var panel := _make_sub_card()
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	panel.add_child(hbox)

	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 2)
	hbox.add_child(tv)

	var tl := Label.new()
	tl.text = title
	tl.add_theme_font_size_override("font_size", 15)
	tl.add_theme_color_override("font_color", Color.WHITE)
	tv.add_child(tl)

	var dl := Label.new()
	dl.text = desc
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dl.add_theme_font_size_override("font_size", 12)
	dl.add_theme_color_override("font_color", TEXT_MUTED)
	tv.add_child(dl)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 8)
	controls.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(controls)

	return {"panel": panel, "controls": controls}


func _make_button(label_text: String, bg: Color, font_size: int = 16, min_sz: Vector2 = Vector2(0.0, 44.0)) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = min_sz
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color(0.95, 0.98, 1.0))
	btn.add_theme_color_override("font_disabled_color", Color(0.54, 0.60, 0.68))
	_style_button(btn, bg, false)
	return btn


func _style_button(btn: Button, bg: Color, highlighted: bool = false) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = Color(1.0, 0.92, 0.54, 0.95) if highlighted else bg.lightened(0.32)
	normal.set_border_width_all(2 if highlighted else 1)
	normal.set_corner_radius_all(12)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.14)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.14)

	var disabled_st := normal.duplicate() as StyleBoxFlat
	disabled_st.bg_color = Color(0.13, 0.16, 0.22, 0.72)
	disabled_st.border_color = Color(0.30, 0.36, 0.44, 0.45)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", disabled_st)


static func _track_display_name(track_id: String) -> String:
	for tm: Dictionary in TRACK_CATALOG:
		if String(tm["id"]) == track_id:
			return String(tm["name"])
	return track_id


static func _format_time(seconds: float) -> String:
	var s: float = maxf(seconds, 0.0)
	var mins: int = int(floor(s / 60.0))
	var secs: int = int(floor(fmod(s, 60.0)))
	var tenths: int = int(floor(fmod(s * 10.0, 10.0)))
	return "%02d:%02d.%d" % [mins, secs, tenths]


static func _ordinal(n: int) -> String:
	match n:
		1:
			return "1ST"
		2:
			return "2ND"
		3:
			return "3RD"
		_:
			return "%dTH" % n


static func _standing_name(item: Variant, fallback_idx: int) -> String:
	if item is Dictionary:
		var d: Dictionary = item as Dictionary
		return String(d.get("display_name", d.get("name", "Player %d" % (fallback_idx + 1))))
	if item is Object:
		var val: Variant = (item as Object).get("display_name")
		if val != null:
			return String(val)
	return "Player %d" % (fallback_idx + 1)


static func _standing_palette(item: Variant, fallback_idx: int) -> int:
	if item is Dictionary:
		return int((item as Dictionary).get("palette_index", fallback_idx))
	if item is Object:
		var val: Variant = (item as Object).get("palette_index")
		if val != null:
			return int(val)
	return fallback_idx


static func _standing_float(item: Variant, key: String, fallback: float) -> float:
	if item is Dictionary:
		return float((item as Dictionary).get(key, fallback))
	if item is Object:
		var val: Variant = (item as Object).get(key)
		if val != null:
			return float(val)
	return fallback
