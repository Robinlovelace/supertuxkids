class_name RcTrainerHud
extends CanvasLayer

## Crisp RC Trainer CanvasLayer HUD:
## - Top telemetry cards (Lap, CP x/4, Lap Timer, Speed u/s, Governor %, Camera Mode, FPS/ms)
## - Prominent Orientation Status Badge (AWAY / SIDEWAYS / TOWARD - FLIP!)
## - Live custom-drawn T12 Dual-Stick Gimbal Visualisers (Left Throttle + Right Blue/Orange Steer)
## - Built-in Android multi-touch twin-stick tracking directly inside both gimbal boxes

signal touch_throttle_changed(active: bool, value: float)
signal touch_steer_changed(active: bool, value: float)


class GimbalWidget:
	extends Control
	var is_throttle: bool = true
	var conditioned_val: float = 0.0
	var raw_val: float = 0.0
	var title_text: String = "THROTTLE"
	var subtitle_text: String = "KEYBOARD"
	var active_touch_id: int = -1
	var on_touch_update: Callable

	func _init(p_is_throttle: bool) -> void:
		is_throttle = p_is_throttle
		title_text = "THROTTLE" if is_throttle else "STEER (CAR L / R)"
		custom_minimum_size = Vector2(168, 168)
		size = Vector2(168, 168)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_values(p_cond: float, p_raw: float, p_sub: String) -> void:
		conditioned_val = clampf(p_cond, -1.0, 1.0)
		raw_val = clampf(p_raw, -1.0, 1.0)
		subtitle_text = p_sub
		queue_redraw()

	func handle_touch_event(event: InputEvent) -> bool:
		var rect: Rect2 = get_global_rect()
		if event is InputEventScreenTouch:
			var te := event as InputEventScreenTouch
			if te.pressed and active_touch_id == -1 and rect.has_point(te.position):
				active_touch_id = te.index
				_emit_touch_value(te.position, true)
				return true
			elif not te.pressed and te.index == active_touch_id:
				active_touch_id = -1
				if on_touch_update.is_valid():
					on_touch_update.call(false, 0.0)
				return true
		elif event is InputEventScreenDrag:
			var de := event as InputEventScreenDrag
			if de.index == active_touch_id:
				_emit_touch_value(de.position, true)
				return true
		return false

	func _emit_touch_value(global_pos: Vector2, active: bool) -> void:
		var rect: Rect2 = get_global_rect()
		var inner_pad: float = 20.0
		if is_throttle:
			var cy: float = rect.position.y + rect.size.y * 0.5
			var half_h: float = maxf(rect.size.y * 0.5 - inner_pad, 10.0)
			var val: float = clampf((cy - global_pos.y) / half_h, -1.0, 1.0)
			if on_touch_update.is_valid():
				on_touch_update.call(active, val)
		else:
			var cx: float = rect.position.x + rect.size.x * 0.5
			var half_w: float = maxf(rect.size.x * 0.5 - inner_pad, 10.0)
			var val: float = clampf((global_pos.x - cx) / half_w, -1.0, 1.0)
			if on_touch_update.is_valid():
				on_touch_update.call(active, val)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var font: Font = ThemeDB.fallback_font

		# Outer dark translucent RC transmitter bezel
		var outer := Rect2(Vector2.ZERO, size)
		draw_rect(outer, Color(0.07, 0.09, 0.13, 0.86), true)
		draw_rect(outer, Color(0.35, 0.42, 0.52, 0.90), false, 2.0)

		# Inner gimbal well
		var pad_top: float = 24.0
		var pad_bot: float = 22.0
		var pad_x: float = 14.0
		var well := Rect2(Vector2(pad_x, pad_top), Vector2(w - pad_x * 2.0, h - pad_top - pad_bot))
		draw_rect(well, Color(0.11, 0.14, 0.19, 0.94), true)

		var cx: float = well.position.x + well.size.x * 0.5
		var cy: float = well.position.y + well.size.y * 0.5

		if is_throttle:
			# Top half green (FWD), bottom half amber (BRK/REV)
			var top_rect := Rect2(well.position, Vector2(well.size.x, well.size.y * 0.5))
			var bot_rect := Rect2(Vector2(well.position.x, cy), Vector2(well.size.x, well.size.y * 0.5))
			draw_rect(top_rect, Color(0.12, 0.72, 0.34, 0.22), true)
			draw_rect(bot_rect, Color(0.95, 0.58, 0.12, 0.20), true)

			# Active fill bar from centre
			var bar_h: float = absf(conditioned_val) * (well.size.y * 0.44)
			if conditioned_val >= 0.0:
				draw_rect(Rect2(Vector2(cx - 10.0, cy - bar_h), Vector2(20.0, bar_h)), Color(0.20, 0.88, 0.44, 0.55), true)
			else:
				draw_rect(Rect2(Vector2(cx - 10.0, cy), Vector2(20.0, bar_h)), Color(0.98, 0.52, 0.14, 0.55), true)

			draw_string(font, Vector2(well.position.x + 6.0, well.position.y + 13.0), "FWD", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.55, 0.95, 0.65))
			draw_string(font, Vector2(well.position.x + 6.0, well.end.y - 5.0), "REV", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.74, 0.40))
		else:
			# Left half Blue (car-left), Right half Orange (car-right) matching car ground arcs
			var left_rect := Rect2(well.position, Vector2(well.size.x * 0.5, well.size.y))
			var right_rect := Rect2(Vector2(cx, well.position.y), Vector2(well.size.x * 0.5, well.size.y))
			draw_rect(left_rect, Color(0.12, 0.56, 1.0, 0.26), true)
			draw_rect(right_rect, Color(1.0, 0.52, 0.08, 0.26), true)

			# Active steer bar from centre
			var bar_w: float = absf(conditioned_val) * (well.size.x * 0.44)
			if conditioned_val < 0.0:
				draw_rect(Rect2(Vector2(cx - bar_w, cy - 10.0), Vector2(bar_w, 20.0)), Color(0.18, 0.66, 1.0, 0.65), true)
			elif conditioned_val > 0.0:
				draw_rect(Rect2(Vector2(cx, cy - 10.0), Vector2(bar_w, 20.0)), Color(1.0, 0.58, 0.14, 0.65), true)

			draw_string(font, Vector2(well.position.x + 6.0, well.position.y + 14.0), "L", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.45, 0.80, 1.0))
			draw_string(font, Vector2(well.end.x - 14.0, well.position.y + 14.0), "R", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.72, 0.34))

		# Gimbal crosshairs and well frame
		draw_line(Vector2(well.position.x, cy), Vector2(well.end.x, cy), Color(0.75, 0.82, 0.90, 0.42), 1.5)
		draw_line(Vector2(cx, well.position.y), Vector2(cx, well.end.y), Color(0.75, 0.82, 0.90, 0.42), 1.5)
		draw_rect(well, Color(0.45, 0.54, 0.66, 0.75), false, 1.5)

		# Subtle deadzone circle + raw ghost ring
		draw_arc(Vector2(cx, cy), 8.0, 0.0, TAU, 20, Color(0.8, 0.85, 0.92, 0.30), 1.0)
		var travel_x: float = well.size.x * 0.42
		var travel_y: float = well.size.y * 0.42
		var raw_pos: Vector2 = Vector2(cx, cy - raw_val * travel_y) if is_throttle else Vector2(cx + raw_val * travel_x, cy)
		var stick_pos: Vector2 = Vector2(cx, cy - conditioned_val * travel_y) if is_throttle else Vector2(cx + conditioned_val * travel_x, cy)

		draw_arc(raw_pos, 10.5, 0.0, TAU, 24, Color(1.0, 0.88, 0.35, 0.55), 1.5)
		# Crisp solid RC gimbal thumb dot
		draw_circle(stick_pos, 9.0, Color(0.96, 0.99, 1.0, 0.98))
		draw_arc(stick_pos, 9.5, 0.0, TAU, 24, Color(0.10, 0.82, 0.98, 1.0), 2.2)

		# Header and footer labels
		draw_string(font, Vector2(0.0, 17.0), title_text, HORIZONTAL_ALIGNMENT_CENTER, w, 12, Color(0.92, 0.96, 1.0))
		draw_string(font, Vector2(0.0, h - 6.0), subtitle_text, HORIZONTAL_ALIGNMENT_CENTER, w, 11, Color(0.68, 0.78, 0.88))


var left_panel_label: Label
var right_panel_label: Label
var perf_label: Label
var orient_panel: PanelContainer
var orient_label: Label
var orient_style: StyleBoxFlat
var throttle_gimbal: GimbalWidget
var steer_gimbal: GimbalWidget


func _ready() -> void:
	layer = 10
	_build_ui()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if throttle_gimbal != null and throttle_gimbal.handle_touch_event(event):
			return
		if steer_gimbal != null:
			steer_gimbal.handle_touch_event(event)


func _build_ui() -> void:
	var root := Control.new()
	root.name = "HudRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- TOP LEFT CARD: Lap, CP x/4, Lap Timer ---
	var tl_panel := _make_card_panel()
	tl_panel.position = Vector2(14, 12)
	tl_panel.custom_minimum_size = Vector2(310, 68)
	root.add_child(tl_panel)

	left_panel_label = Label.new()
	left_panel_label.add_theme_font_size_override("font_size", 14)
	left_panel_label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	tl_panel.add_child(left_panel_label)

	# --- TOP CENTRE BADGE: Orientation Status (AWAY / SIDEWAYS / TOWARD - FLIP!) ---
	orient_panel = PanelContainer.new()
	orient_style = StyleBoxFlat.new()
	orient_style.bg_color = Color(0.10, 0.56, 0.28, 0.94)
	orient_style.border_color = Color(0.45, 0.98, 0.62, 1.0)
	orient_style.set_border_width_all(2)
	orient_style.set_corner_radius_all(10)
	orient_style.content_margin_left = 16
	orient_style.content_margin_right = 16
	orient_style.content_margin_top = 6
	orient_style.content_margin_bottom = 6
	orient_panel.add_theme_stylebox_override("panel", orient_style)
	orient_panel.position = Vector2(390, 14)
	orient_panel.size = Vector2(490, 48)
	orient_panel.custom_minimum_size = Vector2(490, 48)
	root.add_child(orient_panel)

	orient_label = Label.new()
	orient_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	orient_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	orient_label.add_theme_font_size_override("font_size", 19)
	orient_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	orient_panel.add_child(orient_label)

	# --- TOP RIGHT CARD: Speed u/s, Speed Governor %, Camera Mode, FPS/ms ---
	var tr_panel := _make_card_panel()
	tr_panel.position = Vector2(902, 12)
	tr_panel.custom_minimum_size = Vector2(364, 68)
	root.add_child(tr_panel)

	var tr_vbox := VBoxContainer.new()
	tr_vbox.add_theme_constant_override("separation", 2)
	tr_panel.add_child(tr_vbox)

	right_panel_label = Label.new()
	right_panel_label.add_theme_font_size_override("font_size", 14)
	right_panel_label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	tr_vbox.add_child(right_panel_label)

	perf_label = Label.new()
	perf_label.add_theme_font_size_override("font_size", 12)
	perf_label.add_theme_color_override("font_color", Color(0.62, 0.90, 1.0))
	tr_vbox.add_child(perf_label)

	# --- BOTTOM LEFT: T12 Throttle Gimbal ---
	throttle_gimbal = GimbalWidget.new(true)
	throttle_gimbal.position = Vector2(16, 536)
	throttle_gimbal.on_touch_update = func(active: bool, val: float) -> void:
		touch_throttle_changed.emit(active, val)
	root.add_child(throttle_gimbal)

	# --- BOTTOM RIGHT: T12 Steering Gimbal (Blue L / Orange R) ---
	steer_gimbal = GimbalWidget.new(false)
	steer_gimbal.position = Vector2(1096, 536)
	steer_gimbal.on_touch_update = func(active: bool, val: float) -> void:
		touch_steer_changed.emit(active, val)
	root.add_child(steer_gimbal)

	# --- BOTTOM CENTRE: Controls Strip ---
	var hint_panel := _make_card_panel()
	hint_panel.position = Vector2(280, 682)
	hint_panel.custom_minimum_size = Vector2(720, 28)
	root.add_child(hint_panel)

	var hint_lbl := Label.new()
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.add_theme_font_size_override("font_size", 12)
	hint_lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.96))
	hint_lbl.text = "W/S Throttle  |  A/D Car-Relative Steer (Blue=L, Orange=R)  |  1-4/G Speed Cap  |  C Camera  |  R Reset"
	hint_panel.add_child(hint_lbl)


func _make_card_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.14, 0.84)
	style.border_color = Color(0.32, 0.40, 0.52, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	panel.add_theme_stylebox_override("panel", style)
	return panel


func update_hud(
	player: KartSim.KartState,
	governor_pct: int,
	governor_name: String,
	camera_name: String,
	orient_state: KartSim.OrientationState,
	cond_throttle: float,
	raw_throttle: float,
	cond_steer: float,
	raw_steer: float,
	input_source: String,
	fps: float,
	frame_ms: float
) -> void:
	var best_str: String = "--.--s" if player.best_lap_time <= 0.0 else ("%05.2fs" % player.best_lap_time)
	left_panel_label.text = (
		"SUPERKIDSKARTS  |  LAP %d   CP %d/4\n"
		+ "LAP TIME: %05.2fs   BEST: %s"
	) % [player.lap, player.checkpoints_cleared, player.lap_timer, best_str]

	right_panel_label.text = (
		"SPEED: %4.1f u/s   GOV: %d%% (%s)\n"
		+ "CAMERA: %s"
	) % [absf(player.speed), governor_pct, governor_name, camera_name]

	perf_label.text = "PERF: %5.1f FPS  (%4.2f ms)  |  INPUT: %s" % [fps, frame_ms, input_source]

	match orient_state:
		KartSim.OrientationState.AWAY:
			orient_label.text = "ORIENTATION: AWAY"
			orient_style.bg_color = Color(0.09, 0.52, 0.27, 0.94)
			orient_style.border_color = Color(0.42, 0.96, 0.62, 1.0)
		KartSim.OrientationState.SIDEWAYS:
			orient_label.text = "ORIENTATION: SIDEWAYS"
			orient_style.bg_color = Color(0.14, 0.34, 0.56, 0.94)
			orient_style.border_color = Color(0.48, 0.80, 1.0, 1.0)
		KartSim.OrientationState.TOWARD_FLIP:
			orient_label.text = "TOWARD - FLIP! (USE CAR COLOURS)"
			orient_style.bg_color = Color(0.84, 0.20, 0.12, 0.96)
			orient_style.border_color = Color(1.0, 0.82, 0.26, 1.0)

	throttle_gimbal.set_values(cond_throttle, raw_throttle, "%s  %.0f%%" % [input_source, cond_throttle * 100.0])
	steer_gimbal.set_values(cond_steer, raw_steer, "DZ 6%  EXPO 30%")
