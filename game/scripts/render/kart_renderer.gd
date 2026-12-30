class_name KartRenderer
extends Node3D

## Procedural 3D toy RC kart & power-up VFX renderer for SuperKidsKarts.
## Manages up to 4 karts dynamically from RaceWorld.karts:
##   - Expressive chunky toy RC car silhouette (SimConstants Red/Blue/Yellow/Green palettes,
##     white racing stripe, razor-sharp procedural ImageTexture roof number 1-4, helmeted
##     driver, black roll bar, rear spoiler, silver RC antenna whip with coloured tip)
##   - 4 chunky tyres: front 2 turn visibly with kart.steer_angle; all 4 spin with wheel_spin
##   - Expressive decoupled visual chassis roll/pitch (kart.roll_rad, kart.pitch_rad)
##   - Bright emissive white LED headlights + translucent additive twin light cones
##     (brightening when orientation == TOWARD so nose direction is unmistakable!)
##   - Emissive red rear brake/tail lights flaring on braking/reverse
##   - Crisp white-outlined curved car-attached Blue (L) / Orange (R) ground turn arcs
##     smoothly modulated by turn_arc_opacity and highlighting active steer side
##   - Matching coloured subtle ground ring under each kart for 2-4P readability
##   - All 4 power-up VFX: TURBO_STAR flames & rainbow star trail, BUBBLE_SHIELD
##     iridescent pulsing soap bubble, CONFETTI_SLOW swirling confetti particles,
##     FRIENDLY_MAGNET glowing cyan/magenta rings & energy arc toward tugged target

const BUBBLE_SHADER_CODE: String = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;

uniform float pulse_time = 0.0;
uniform float alpha_scale = 1.0;

void fragment() {
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.2);
	float swirl = sin(NORMAL.x * 5.0 + pulse_time * 2.4) * cos(NORMAL.y * 5.0 - pulse_time * 1.9);
	vec3 cyan_col = vec3(0.32, 0.90, 1.0);
	vec3 pink_col = vec3(0.95, 0.56, 1.0);
	vec3 gold_col = vec3(1.0, 0.96, 0.78);
	vec3 irid = mix(cyan_col, pink_col, 0.5 + 0.5 * swirl);
	ALBEDO = mix(irid, gold_col, fresnel * 0.45);
	ALPHA = clamp((0.12 + fresnel * 0.66) * alpha_scale, 0.0, 0.85);
}
"""

var fast_mode: bool = false

# Active kart visuals indexed by kart_id (Dictionary int -> Dictionary)
var _kart_visuals: Dictionary = {}
var _magnet_arcs_root: Node3D = null

# Shared procedural meshes & textures created lazily once
var _shared_ready: bool = false
var _beam_mesh: ArrayMesh = null
var _beam_tex: ImageTexture = null
var _ring_mesh: ArrayMesh = null
var _left_arc_fill_mesh: ArrayMesh = null
var _left_arc_outline_mesh: ArrayMesh = null
var _right_arc_fill_mesh: ArrayMesh = null
var _right_arc_outline_mesh: ArrayMesh = null
var _flame_mesh: ArrayMesh = null
var _star_trail_mesh: ArrayMesh = null
var _bubble_shader: Shader = null


func _init() -> void:
	name = "KartRenderer"


## Toggle fast software-CI mode (disables kart shadow casting when true).
func set_fast_mode(enabled: bool) -> void:
	fast_mode = enabled
	for key: Variant in _kart_visuals.keys():
		var vis: Dictionary = _kart_visuals[key] as Dictionary
		_apply_shadow_mode(vis["root"] as Node3D, not fast_mode)


## Return the root Node3D for a given kart_id (or null if not present).
func get_kart_node(kart_id: int) -> Node3D:
	if _kart_visuals.has(kart_id):
		return (_kart_visuals[kart_id] as Dictionary)["root"] as Node3D
	return null


## Remove all active kart visuals cleanly.
func clear_karts() -> void:
	for key: Variant in _kart_visuals.keys():
		var vis: Dictionary = _kart_visuals[key] as Dictionary
		var root: Node3D = vis["root"] as Node3D
		if root != null:
			if root.get_parent() == self:
				remove_child(root)
			root.queue_free()
		var arc_root: Node3D = vis.get("magnet_arc_root", null) as Node3D
		if arc_root != null:
			if arc_root.get_parent() == _magnet_arcs_root:
				_magnet_arcs_root.remove_child(arc_root)
			arc_root.queue_free()
	_kart_visuals.clear()


## Synchronize all 1-4 karts and power-up VFX directly from authoritative RaceWorld state.
func sync_karts(world: RaceWorld, turn_arc_opacity: float = 1.0, time_s: float = 0.0) -> void:
	if world == null:
		return
	_ensure_shared_assets()

	var clamped_arc_op: float = clampf(turn_arc_opacity, 0.0, 1.0)
	var seen_ids: Dictionary = {}

	for kart: KartPhysics.KartState in world.karts:
		seen_ids[kart.kart_id] = true
		var vis: Dictionary = _ensure_kart_visual(kart)
		_update_kart_visual(vis, kart, world, clamped_arc_op, time_s)

	# Hide any visuals whose kart_id is no longer in world.karts
	for key: Variant in _kart_visuals.keys():
		if not seen_ids.has(key):
			var vis: Dictionary = _kart_visuals[key] as Dictionary
			(vis["root"] as Node3D).visible = false
			var arc_root: Node3D = vis["magnet_arc_root"] as Node3D
			arc_root.visible = false


# ==============================================================================
# Procedural Kart Construction
# ==============================================================================

func _ensure_kart_visual(kart: KartPhysics.KartState) -> Dictionary:
	if _kart_visuals.has(kart.kart_id):
		var existing: Dictionary = _kart_visuals[kart.kart_id] as Dictionary
		if int(existing["palette_index"]) == kart.palette_index:
			return existing
		# Palette changed (e.g. new race setup): rebuild cleanly
		var old_root: Node3D = existing["root"] as Node3D
		if old_root.get_parent() == self:
			remove_child(old_root)
		old_root.queue_free()
		var old_arc: Node3D = existing["magnet_arc_root"] as Node3D
		if old_arc.get_parent() == _magnet_arcs_root:
			_magnet_arcs_root.remove_child(old_arc)
		old_arc.queue_free()
		_kart_visuals.erase(kart.kart_id)

	var built: Dictionary = _build_kart_visual(kart.kart_id, kart.palette_index)
	_kart_visuals[kart.kart_id] = built
	return built


func _build_kart_visual(kart_id: int, palette_index: int) -> Dictionary:
	var pal: Dictionary = SimConstants.get_kart_palette(palette_index)
	var body_col: Color = pal["body"] as Color
	var accent_col: Color = pal["accent"] as Color
	var trim_col: Color = pal["trim"] as Color
	var ring_col: Color = pal["ring"] as Color
	var num_str: String = String(pal["number"])

	var root := Node3D.new()
	root.name = "Kart_%d" % kart_id
	add_child(root)

	var chassis := Node3D.new()
	chassis.name = "ChassisPivot"
	root.add_child(chassis)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = body_col
	body_mat.roughness = 0.30
	body_mat.metallic = 0.08

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.97, 0.98, 0.99)
	white_mat.roughness = 0.36

	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = accent_col
	accent_mat.roughness = 0.38

	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.14, 0.16, 0.20)
	dark_mat.roughness = 0.72

	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.84, 0.87, 0.92)
	metal_mat.metallic = 0.72
	metal_mat.roughness = 0.24

	var helmet_mat := StandardMaterial3D.new()
	helmet_mat.albedo_color = trim_col
	helmet_mat.roughness = 0.20
	helmet_mat.metallic = 0.06

	var visor_mat := StandardMaterial3D.new()
	visor_mat.albedo_color = Color(0.08, 0.11, 0.16)
	visor_mat.roughness = 0.14
	visor_mat.metallic = 0.55

	# 1. Chunky toy RC car body shell (local -Z = nose/forward, +Z = tail, -X = left, +X = right)
	_add_box(chassis, Vector3(0.94, 0.15, 1.70), Vector3(0.0, 0.21, 0.02), dark_mat, true)
	# Main sculptural tub
	_add_box(chassis, Vector3(0.88, 0.28, 1.24), Vector3(0.0, 0.37, 0.06), body_mat, true)
	# Tapered hood / nose cone
	_add_box(chassis, Vector3(0.64, 0.22, 0.56), Vector3(0.0, 0.33, -0.62), body_mat, true)
	# Protective front & rear foam bumpers
	_add_box(chassis, Vector3(1.00, 0.13, 0.15), Vector3(0.0, 0.22, -0.90), white_mat, true)
	_add_box(chassis, Vector3(0.96, 0.12, 0.14), Vector3(0.0, 0.22, 0.88), dark_mat, false)
	# Sidepods
	_add_box(chassis, Vector3(0.18, 0.20, 0.88), Vector3(-0.50, 0.31, 0.04), accent_mat, true)
	_add_box(chassis, Vector3(0.18, 0.20, 0.88), Vector3(0.50, 0.31, 0.04), accent_mat, true)
	# Crisp white centre racing stripe along hood & deck
	_add_box(chassis, Vector3(0.20, 0.024, 1.44), Vector3(0.0, 0.515, -0.10), white_mat, false)

	# 2. Razor-sharp procedural ImageTexture roof/hood number plate (1-4)
	var num_tex: ImageTexture = _make_kart_number_texture(num_str, body_col)
	var num_mat := StandardMaterial3D.new()
	num_mat.albedo_texture = num_tex
	num_mat.roughness = 0.42
	num_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var num_plane := PlaneMesh.new()
	num_plane.size = Vector2(0.56, 0.56)
	var num_mi := MeshInstance3D.new()
	num_mi.name = "NumberPlate"
	num_mi.mesh = num_plane
	num_mi.material_override = num_mat
	num_mi.position = Vector3(0.0, 0.532, -0.44)
	num_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chassis.add_child(num_mi)

	# 3. Cute helmeted driver head + cockpit seat + dark visor
	_add_box(chassis, Vector3(0.48, 0.34, 0.44), Vector3(0.0, 0.58, 0.20), dark_mat, true)
	var helmet_m := SphereMesh.new()
	helmet_m.radius = 0.24
	helmet_m.height = 0.46
	helmet_m.radial_segments = 16
	helmet_m.rings = 10
	var helmet := MeshInstance3D.new()
	helmet.mesh = helmet_m
	helmet.material_override = helmet_mat
	helmet.position = Vector3(0.0, 0.88, 0.14)
	chassis.add_child(helmet)
	_add_box(chassis, Vector3(0.32, 0.12, 0.12), Vector3(0.0, 0.89, -0.06), visor_mat, false)

	# 4. Black roll bar arching behind the helmet
	var roll_post_m := CylinderMesh.new()
	roll_post_m.top_radius = 0.036
	roll_post_m.bottom_radius = 0.040
	roll_post_m.height = 0.54
	roll_post_m.radial_segments = 8
	for rx: float in [-0.26, 0.26]:
		var rp := MeshInstance3D.new()
		rp.mesh = roll_post_m
		rp.material_override = dark_mat
		rp.position = Vector3(rx, 0.78, 0.42)
		chassis.add_child(rp)
	var roll_bar_m := CylinderMesh.new()
	roll_bar_m.top_radius = 0.038
	roll_bar_m.bottom_radius = 0.038
	roll_bar_m.height = 0.56
	roll_bar_m.radial_segments = 8
	var rb := MeshInstance3D.new()
	rb.mesh = roll_bar_m
	rb.material_override = dark_mat
	rb.position = Vector3(0.0, 1.04, 0.42)
	rb.rotation_degrees.z = 90.0
	chassis.add_child(rb)

	# 5. Chunky rear spoiler + wing struts + endplates
	_add_box(chassis, Vector3(0.07, 0.30, 0.14), Vector3(-0.34, 0.60, 0.72), dark_mat, true)
	_add_box(chassis, Vector3(0.07, 0.30, 0.14), Vector3(0.34, 0.60, 0.72), dark_mat, true)
	_add_box(chassis, Vector3(1.04, 0.08, 0.28), Vector3(0.0, 0.76, 0.76), body_mat, true)
	_add_box(chassis, Vector3(0.06, 0.20, 0.32), Vector3(-0.52, 0.76, 0.76), white_mat, false)
	_add_box(chassis, Vector3(0.06, 0.20, 0.32), Vector3(0.52, 0.76, 0.76), white_mat, false)

	# 6. Silver RC antenna whip with bright coloured tip (subtly sways with speed & steer!)
	var antenna_pivot := Node3D.new()
	antenna_pivot.name = "AntennaPivot"
	antenna_pivot.position = Vector3(-0.36, 0.50, 0.52)
	chassis.add_child(antenna_pivot)

	var whip_m := CylinderMesh.new()
	whip_m.top_radius = 0.012
	whip_m.bottom_radius = 0.020
	whip_m.height = 0.86
	whip_m.radial_segments = 6
	var whip := MeshInstance3D.new()
	whip.mesh = whip_m
	whip.material_override = metal_mat
	whip.position.y = 0.43
	whip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	antenna_pivot.add_child(whip)

	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = trim_col
	tip_mat.emission_enabled = true
	tip_mat.emission = trim_col
	tip_mat.emission_energy_multiplier = 0.9
	tip_mat.roughness = 0.25
	var tip_m := SphereMesh.new()
	tip_m.radius = 0.075
	tip_m.height = 0.15
	var tip := MeshInstance3D.new()
	tip.mesh = tip_m
	tip.material_override = tip_mat
	tip.position.y = 0.88
	tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	antenna_pivot.add_child(tip)

	# 7. Bright emissive white LED headlights + translucent additive twin light cones
	var headlight_mat := StandardMaterial3D.new()
	headlight_mat.albedo_color = Color(1.0, 1.0, 0.97)
	headlight_mat.emission_enabled = true
	headlight_mat.emission = Color(1.0, 0.98, 0.90)
	headlight_mat.emission_energy_multiplier = 2.8

	var lamp_m := SphereMesh.new()
	lamp_m.radius = 0.105
	lamp_m.height = 0.21
	for sx: float in [-0.26, 0.26]:
		var lamp := MeshInstance3D.new()
		lamp.mesh = lamp_m
		lamp.material_override = headlight_mat
		lamp.position = Vector3(sx, 0.35, -0.89)
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chassis.add_child(lamp)

	var beam_mat := StandardMaterial3D.new()
	beam_mat.albedo_texture = _beam_tex
	beam_mat.albedo_color = Color(1.0, 0.98, 0.86, 0.50)
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var beams := MeshInstance3D.new()
	beams.name = "HeadlightCones"
	beams.mesh = _beam_mesh
	beams.material_override = beam_mat
	beams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beams)

	# 8. Emissive red rear brake / tail lights
	var taillight_mat := StandardMaterial3D.new()
	taillight_mat.albedo_color = Color(1.0, 0.14, 0.10)
	taillight_mat.emission_enabled = true
	taillight_mat.emission = Color(1.0, 0.10, 0.08)
	taillight_mat.emission_energy_multiplier = 1.7
	for sx: float in [-0.30, 0.30]:
		_add_box(chassis, Vector3(0.20, 0.12, 0.09), Vector3(sx, 0.39, 0.86), taillight_mat, false)

	# 9. Four chunky tyres (front two turn with kart.steer_angle; all 4 spin with wheel_spin)
	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_color = Color(0.10, 0.11, 0.13)
	tyre_mat.roughness = 0.88

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.92, 0.94, 0.97)
	rim_mat.roughness = 0.28
	rim_mat.metallic = 0.35

	var wheel_spins: Array[Node3D] = []
	var fl_pivot := Node3D.new()
	fl_pivot.name = "FrontLeftPivot"
	fl_pivot.position = Vector3(-0.58, 0.24, -0.66)
	root.add_child(fl_pivot)
	wheel_spins.append(_build_wheel(fl_pivot, 0.24, 0.23, tyre_mat, rim_mat))

	var fr_pivot := Node3D.new()
	fr_pivot.name = "FrontRightPivot"
	fr_pivot.position = Vector3(0.58, 0.24, -0.66)
	root.add_child(fr_pivot)
	wheel_spins.append(_build_wheel(fr_pivot, 0.24, 0.23, tyre_mat, rim_mat))

	var rl_holder := Node3D.new()
	rl_holder.position = Vector3(-0.60, 0.26, 0.66)
	root.add_child(rl_holder)
	wheel_spins.append(_build_wheel(rl_holder, 0.26, 0.27, tyre_mat, rim_mat))

	var rr_holder := Node3D.new()
	rr_holder.position = Vector3(0.60, 0.26, 0.66)
	root.add_child(rr_holder)
	wheel_spins.append(_build_wheel(rr_holder, 0.26, 0.27, tyre_mat, rim_mat))

	# 10. Matching coloured subtle ground ring under kart (2-4P shared-screen clarity)
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(ring_col.r, ring_col.g, ring_col.b, 0.56)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var ground_ring := MeshInstance3D.new()
	ground_ring.name = "PlayerGroundRing"
	ground_ring.mesh = _ring_mesh
	ground_ring.material_override = ring_mat
	ground_ring.position.y = 0.044
	ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ground_ring)

	# 11. Crisp white-outlined Blue (L) and Orange (R) car-attached ground turn arcs
	# Explicit render_priority ensures the coloured fill ALWAYS draws cleanly over its white outline!
	var left_arc_group := Node3D.new()
	left_arc_group.name = "BlueLeftTurnArc"
	root.add_child(left_arc_group)

	var left_outline_mat: StandardMaterial3D = _make_unshaded_alpha_mat(Color(1.0, 1.0, 1.0, 0.92))
	left_outline_mat.render_priority = 0
	var left_fill_mat: StandardMaterial3D = _make_unshaded_alpha_mat(Color(SimConstants.ARC_LEFT_COLOR.r, SimConstants.ARC_LEFT_COLOR.g, SimConstants.ARC_LEFT_COLOR.b, 0.95))
	left_fill_mat.render_priority = 1
	var left_out_mi := MeshInstance3D.new()
	left_out_mi.mesh = _left_arc_outline_mesh
	left_out_mi.material_override = left_outline_mat
	left_out_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	left_arc_group.add_child(left_out_mi)
	var left_fill_mi := MeshInstance3D.new()
	left_fill_mi.mesh = _left_arc_fill_mesh
	left_fill_mi.material_override = left_fill_mat
	left_fill_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	left_arc_group.add_child(left_fill_mi)

	var right_arc_group := Node3D.new()
	right_arc_group.name = "OrangeRightTurnArc"
	root.add_child(right_arc_group)

	var right_outline_mat: StandardMaterial3D = _make_unshaded_alpha_mat(Color(1.0, 1.0, 1.0, 0.92))
	right_outline_mat.render_priority = 0
	var right_fill_mat: StandardMaterial3D = _make_unshaded_alpha_mat(Color(SimConstants.ARC_RIGHT_COLOR.r, SimConstants.ARC_RIGHT_COLOR.g, SimConstants.ARC_RIGHT_COLOR.b, 0.95))
	right_fill_mat.render_priority = 1
	var right_out_mi := MeshInstance3D.new()
	right_out_mi.mesh = _right_arc_outline_mesh
	right_out_mi.material_override = right_outline_mat
	right_out_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	right_arc_group.add_child(right_out_mi)
	var right_fill_mi := MeshInstance3D.new()
	right_fill_mi.mesh = _right_arc_fill_mesh
	right_fill_mi.material_override = right_fill_mat
	right_fill_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	right_arc_group.add_child(right_fill_mi)

	# 12. Power-up VFX subtrees (Turbo flames/rainbow trail, Bubble Shield, Confetti Slow, Magnet)
	var turbo_vfx: Dictionary = _build_turbo_vfx(root)
	var bubble_vfx: Dictionary = _build_bubble_vfx(root)
	var confetti_vfx: Dictionary = _build_confetti_slow_vfx(root)
	var magnet_vfx: Dictionary = _build_magnet_vfx(root)

	_cache_base_shadow_modes(root)
	if fast_mode:
		_apply_shadow_mode(root, false)

	return {
		"kart_id": kart_id,
		"palette_index": palette_index,
		"root": root,
		"chassis": chassis,
		"fl_pivot": fl_pivot,
		"fr_pivot": fr_pivot,
		"wheel_spins": wheel_spins,
		"antenna_pivot": antenna_pivot,
		"headlight_mat": headlight_mat,
		"beam_mat": beam_mat,
		"beams": beams,
		"taillight_mat": taillight_mat,
		"left_arc_group": left_arc_group,
		"right_arc_group": right_arc_group,
		"left_outline_mat": left_outline_mat,
		"left_fill_mat": left_fill_mat,
		"right_outline_mat": right_outline_mat,
		"right_fill_mat": right_fill_mat,
		"turbo_vfx": turbo_vfx,
		"bubble_vfx": bubble_vfx,
		"confetti_vfx": confetti_vfx,
		"magnet_vfx": magnet_vfx,
		"magnet_arc_root": magnet_vfx["arc_root"],
	}


# ==============================================================================
# Per-Frame Kart & Power-Up VFX Sync
# ==============================================================================

func _update_kart_visual(
	vis: Dictionary,
	kart: KartPhysics.KartState,
	world: RaceWorld,
	turn_arc_opacity: float,
	time_s: float
) -> void:
	var root: Node3D = vis["root"] as Node3D
	root.visible = true
	root.position = SimConstants.sim_to_world(kart.pos, 0.0)
	root.rotation.y = SimConstants.sim_yaw_to_world_rot_y(kart.yaw)

	# Expressive decoupled chassis lean (roll_rad, pitch_rad) + subtle idle vibration
	var chassis: Node3D = vis["chassis"] as Node3D
	var idle_bob: float = 0.006 * sin(time_s * 22.0 + float(kart.kart_id) * 1.9)
	chassis.position.y = idle_bob
	chassis.rotation.z = kart.roll_rad
	chassis.rotation.x = kart.pitch_rad

	# Front wheel Ackermann visual steering (+steer_angle = car-RIGHT => -Y rot)
	(vis["fl_pivot"] as Node3D).rotation.y = -kart.steer_angle
	(vis["fr_pivot"] as Node3D).rotation.y = -kart.steer_angle

	# Spin all 4 tyres around local X axis
	var wheel_spins: Array = vis["wheel_spins"] as Array
	for ws: Variant in wheel_spins:
		(ws as Node3D).rotation.x = -kart.wheel_spin

	# Playful RC antenna whip sway from speed & cornering
	var ant: Node3D = vis["antenna_pivot"] as Node3D
	ant.rotation.x = clampf(kart.speed * 0.032, -0.25, 0.45) + 0.04 * sin(time_s * 14.0 + float(kart.kart_id))
	ant.rotation.z = clampf(-kart.steer_angle * 0.45, -0.30, 0.30)

	# Headlights & additive twin light cones (brighten clearly when heading TOWARD camera!)
	var is_toward: bool = (kart.orientation == SimConstants.OrientationState.TOWARD)
	var headlight_mat: StandardMaterial3D = vis["headlight_mat"] as StandardMaterial3D
	var beam_mat: StandardMaterial3D = vis["beam_mat"] as StandardMaterial3D
	var beams: MeshInstance3D = vis["beams"] as MeshInstance3D
	headlight_mat.emission_energy_multiplier = 4.5 if is_toward else 2.6
	beam_mat.albedo_color.a = 0.72 if is_toward else 0.44
	beams.scale = Vector3(1.08, 1.0, 1.12) if is_toward else Vector3.ONE

	# Rear brake/tail lights flare brightly when braking or reversing
	var taillight_mat: StandardMaterial3D = vis["taillight_mat"] as StandardMaterial3D
	var brake_flare: bool = kart.braking or kart.speed < -0.1
	taillight_mat.emission_energy_multiplier = 4.8 if brake_flare else 1.6

	# Car-attached Blue (L) / Orange (R) ground turn arcs (humans only, modulated by turn_arc_opacity)
	var left_arc: Node3D = vis["left_arc_group"] as Node3D
	var right_arc: Node3D = vis["right_arc_group"] as Node3D
	var show_arcs: bool = (kart.control_type == SimConstants.ControlType.HUMAN) and turn_arc_opacity > 0.01
	left_arc.visible = show_arcs
	right_arc.visible = show_arcs
	if show_arcs:
		var steer_sig: float = kart.last_steer_input
		if absf(steer_sig) < 0.02 and absf(kart.steer_angle) > 0.02:
			steer_sig = clampf(kart.steer_angle / SimConstants.MAX_STEER_RAD, -1.0, 1.0)
		var left_active: float = clampf(-steer_sig, 0.0, 1.0)
		var right_active: float = clampf(steer_sig, 0.0, 1.0)

		left_arc.scale = Vector3.ONE * lerpf(1.0, 1.18, left_active)
		right_arc.scale = Vector3.ONE * lerpf(1.0, 1.18, right_active)

		var l_alpha: float = turn_arc_opacity * lerpf(0.80, 1.0, left_active)
		var r_alpha: float = turn_arc_opacity * lerpf(0.80, 1.0, right_active)
		(vis["left_outline_mat"] as StandardMaterial3D).albedo_color.a = l_alpha * 0.92
		(vis["left_fill_mat"] as StandardMaterial3D).albedo_color.a = l_alpha
		(vis["right_outline_mat"] as StandardMaterial3D).albedo_color.a = r_alpha * 0.92
		(vis["right_fill_mat"] as StandardMaterial3D).albedo_color.a = r_alpha

	# Sync all 4 power-up VFX
	_sync_turbo_vfx(vis["turbo_vfx"] as Dictionary, kart, time_s)
	_sync_bubble_vfx(vis["bubble_vfx"] as Dictionary, kart, time_s)
	_sync_confetti_slow_vfx(vis["confetti_vfx"] as Dictionary, kart, time_s)
	_sync_magnet_vfx(vis["magnet_vfx"] as Dictionary, kart, world, time_s)


# ==============================================================================
# Power-Up VFX Builders & Per-Frame Updaters
# ==============================================================================

func _build_turbo_vfx(root: Node3D) -> Dictionary:
	var vfx_root := Node3D.new()
	vfx_root.name = "TurboVFX"
	vfx_root.visible = false
	root.add_child(vfx_root)

	# Twin glowing golden rear boost flames behind the tailpipes (+Z)
	var flame_mat := StandardMaterial3D.new()
	flame_mat.albedo_color = Color(1.0, 0.84, 0.16, 0.94)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.56, 0.08)
	flame_mat.emission_energy_multiplier = 3.2
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var flames: Array[MeshInstance3D] = []
	for sx: float in [-0.26, 0.26]:
		var fmi := MeshInstance3D.new()
		fmi.mesh = _flame_mesh
		fmi.material_override = flame_mat
		fmi.position = Vector3(sx, 0.28, 0.94)
		fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vfx_root.add_child(fmi)
		flames.append(fmi)

	# 5-segment vibrant rainbow star trail trailing behind the kart (+Z)
	var rainbow_cols: Array[Color] = [
		Color.html("#ff3b3b"),
		Color.html("#ff9818"),
		Color.html("#ffe024"),
		Color.html("#22d3ee"),
		Color.html("#c084fc"),
	]
	var trail_stars: Array[MeshInstance3D] = []
	for i: int in range(rainbow_cols.size()):
		var tmat := StandardMaterial3D.new()
		var rc: Color = rainbow_cols[i]
		tmat.albedo_color = Color(rc.r, rc.g, rc.b, 0.92)
		tmat.emission_enabled = true
		tmat.emission = rc
		tmat.emission_energy_multiplier = 2.4
		tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tmat.cull_mode = BaseMaterial3D.CULL_DISABLED

		var smi := MeshInstance3D.new()
		smi.mesh = _star_trail_mesh
		smi.material_override = tmat
		smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vfx_root.add_child(smi)
		trail_stars.append(smi)

	return {"root": vfx_root, "flames": flames, "trail_stars": trail_stars}


func _sync_turbo_vfx(vfx: Dictionary, kart: KartPhysics.KartState, time_s: float) -> void:
	var vfx_root: Node3D = vfx["root"] as Node3D
	var active: bool = kart.turbo_timer > 0.0 or kart.boost_pad_timer > 0.0
	vfx_root.visible = active
	if not active:
		return

	var is_full_turbo: bool = kart.turbo_timer > 0.0
	var strength: float = 1.0 if is_full_turbo else 0.72
	var flicker: float = 0.85 + 0.30 * sin(time_s * 44.0 + float(kart.kart_id) * 2.3)

	var flames: Array = vfx["flames"] as Array
	for f_idx: int in range(flames.size()):
		var fmi: MeshInstance3D = flames[f_idx] as MeshInstance3D
		var phase: float = flicker + 0.12 * cos(time_s * 55.0 + float(f_idx) * 2.5)
		fmi.scale = Vector3(strength * 0.95, strength * 0.95, strength * phase * 1.15)

	var stars: Array = vfx["trail_stars"] as Array
	for s_idx: int in range(stars.size()):
		var smi: MeshInstance3D = stars[s_idx] as MeshInstance3D
		var t_dist: float = 1.55 + float(s_idx) * 0.54
		var wave_x: float = sin(time_s * 16.0 - float(s_idx) * 1.2) * (0.14 + float(s_idx) * 0.05)
		var wave_y: float = 0.36 + 0.10 * cos(time_s * 13.0 - float(s_idx) * 0.9)
		var sc: float = strength * lerpf(1.05, 0.48, float(s_idx) / float(maxi(stars.size() - 1, 1)))
		smi.position = Vector3(wave_x, wave_y, t_dist)
		smi.rotation.y = time_s * 6.0 + float(s_idx) * 0.8
		smi.rotation.z = time_s * 4.5
		smi.scale = Vector3.ONE * sc


func _build_bubble_vfx(root: Node3D) -> Dictionary:
	var smat := ShaderMaterial.new()
	smat.shader = _bubble_shader
	smat.render_priority = 2
	smat.set_shader_parameter("pulse_time", 0.0)
	smat.set_shader_parameter("alpha_scale", 1.0)

	var sphere_m := SphereMesh.new()
	sphere_m.radius = 1.32
	sphere_m.height = 2.48
	sphere_m.radial_segments = 24
	sphere_m.rings = 16

	var bubble := MeshInstance3D.new()
	bubble.name = "BubbleShieldVFX"
	bubble.mesh = sphere_m
	bubble.material_override = smat
	bubble.position = Vector3(0.0, 0.62, 0.0)
	bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bubble.visible = false
	root.add_child(bubble)

	return {"bubble": bubble, "shader_mat": smat}


func _sync_bubble_vfx(vfx: Dictionary, kart: KartPhysics.KartState, time_s: float) -> void:
	var bubble: MeshInstance3D = vfx["bubble"] as MeshInstance3D
	var active: bool = kart.bubble_timer > 0.0
	bubble.visible = active
	if not active:
		return

	var pulse: float = 1.0 + 0.045 * sin(time_s * 5.5 + float(kart.kart_id))
	bubble.scale = Vector3(pulse, 1.0 / sqrt(pulse), pulse)
	bubble.rotation.y = time_s * 0.8

	var alpha_sc: float = 1.0
	if kart.bubble_timer < 1.2:
		alpha_sc = 0.55 + 0.45 * sin(time_s * 18.0)
	var smat: ShaderMaterial = vfx["shader_mat"] as ShaderMaterial
	smat.set_shader_parameter("pulse_time", time_s)
	smat.set_shader_parameter("alpha_scale", alpha_sc)


func _build_confetti_slow_vfx(root: Node3D) -> Dictionary:
	var vfx_root := Node3D.new()
	vfx_root.name = "ConfettiSlowVFX"
	vfx_root.visible = false
	root.add_child(vfx_root)

	var cols: Array[Color] = [
		Color.html("#ff3b8d"),
		Color.html("#ffe028"),
		Color.html("#22d3ee"),
		Color.html("#4ade80"),
		Color.html("#fb923c"),
		Color.html("#a855f7"),
	]
	var flake_m := BoxMesh.new()
	flake_m.size = Vector3(0.18, 0.02, 0.14)

	var flakes: Array[MeshInstance3D] = []
	for i: int in range(16):
		var c: Color = cols[i % cols.size()]
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = c
		fmat.emission_enabled = true
		fmat.emission = c
		fmat.emission_energy_multiplier = 0.85
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		var fmi := MeshInstance3D.new()
		fmi.mesh = flake_m
		fmi.material_override = fmat
		fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vfx_root.add_child(fmi)
		flakes.append(fmi)

	return {"root": vfx_root, "flakes": flakes}


func _sync_confetti_slow_vfx(vfx: Dictionary, kart: KartPhysics.KartState, time_s: float) -> void:
	var vfx_root: Node3D = vfx["root"] as Node3D
	var active: bool = kart.confetti_slow_timer > 0.0
	vfx_root.visible = active
	if not active:
		return

	var fade: float = clampf(kart.confetti_slow_timer / 0.5, 0.25, 1.0)
	var flakes: Array = vfx["flakes"] as Array
	for i: int in range(flakes.size()):
		var fmi: MeshInstance3D = flakes[i] as MeshInstance3D
		var ang: float = time_s * 3.8 + float(i) * 0.785
		var r: float = 0.48 + 0.36 * sin(time_s * 2.5 + float(i) * 1.1)
		var fall_cycle: float = fposmod(time_s * 1.3 + float(i) * 0.19, 1.0)
		var y_pos: float = lerpf(2.15, 0.65, fall_cycle)
		fmi.position = Vector3(cos(ang) * r, y_pos, sin(ang) * r)
		fmi.rotation = Vector3(time_s * 5.0 + float(i), time_s * 3.5 + float(i) * 0.7, time_s * 4.2)
		fmi.scale = Vector3.ONE * fade


func _build_magnet_vfx(root: Node3D) -> Dictionary:
	var rings_root := Node3D.new()
	rings_root.name = "MagnetRingsVFX"
	rings_root.visible = false
	root.add_child(rings_root)

	var ring_nodes: Array[MeshInstance3D] = []
	var ring_mats: Array[StandardMaterial3D] = []
	var ring_cols: Array[Color] = [
		Color(0.16, 0.92, 1.0, 0.85),
		Color(0.96, 0.36, 0.96, 0.85),
	]
	for i: int in range(2):
		var rmat := _make_unshaded_alpha_mat(ring_cols[i])
		rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		var rmi := MeshInstance3D.new()
		rmi.mesh = _ring_mesh
		rmi.material_override = rmat
		rmi.position.y = 0.42 + float(i) * 0.12
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rings_root.add_child(rmi)
		ring_nodes.append(rmi)
		ring_mats.append(rmat)

	# World-space glowing cyan/magenta energy arc pointing toward the tugged target kart
	var arc_root := Node3D.new()
	arc_root.name = "MagnetEnergyArc"
	arc_root.visible = false
	_magnet_arcs_root.add_child(arc_root)

	var orb_m := SphereMesh.new()
	orb_m.radius = 0.18
	orb_m.height = 0.36
	orb_m.radial_segments = 10
	orb_m.rings = 6

	var arc_beads: Array[MeshInstance3D] = []
	for b: int in range(9):
		var bcol: Color = Color.html("#06d6f0") if (b % 2 == 0) else Color.html("#f02ad4")
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(bcol.r, bcol.g, bcol.b, 0.92)
		bmat.emission_enabled = true
		bmat.emission = bcol
		bmat.emission_energy_multiplier = 1.5
		bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bmat.roughness = 0.22
		var bmi := MeshInstance3D.new()
		bmi.mesh = orb_m
		bmi.material_override = bmat
		bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		arc_root.add_child(bmi)
		arc_beads.append(bmi)

	return {
		"rings_root": rings_root,
		"ring_nodes": ring_nodes,
		"ring_mats": ring_mats,
		"arc_root": arc_root,
		"arc_beads": arc_beads,
	}


func _sync_magnet_vfx(vfx: Dictionary, kart: KartPhysics.KartState, world: RaceWorld, time_s: float) -> void:
	var rings_root: Node3D = vfx["rings_root"] as Node3D
	var arc_root: Node3D = vfx["arc_root"] as Node3D
	var active: bool = kart.magnet_timer > 0.0
	rings_root.visible = active
	if not active:
		arc_root.visible = false
		return

	var ring_nodes: Array = vfx["ring_nodes"] as Array
	var ring_mats: Array = vfx["ring_mats"] as Array
	for i: int in range(ring_nodes.size()):
		var phase: float = fposmod(time_s * 1.9 + float(i) * 0.5, 1.0)
		var sc: float = lerpf(1.65, 0.72, phase)  # Inward magnetic pull wave!
		var rmi: MeshInstance3D = ring_nodes[i] as MeshInstance3D
		rmi.scale = Vector3(sc, 1.0, sc)
		rmi.rotation.y = time_s * (2.6 if i == 0 else -2.6)
		(ring_mats[i] as StandardMaterial3D).albedo_color.a = sin(phase * PI) * 0.90

	var target: KartPhysics.KartState = world.get_kart(kart.magnet_target_id) if kart.magnet_target_id >= 0 else null
	if target == null:
		arc_root.visible = false
		return

	arc_root.visible = true
	var p_start: Vector3 = SimConstants.sim_to_world(kart.pos, 0.65)
	var p_end: Vector3 = SimConstants.sim_to_world(target.pos, 0.65)
	var dist: float = p_start.distance_to(p_end)
	var arch_h: float = clampf(dist * 0.16, 0.55, 2.2)

	var beads: Array = vfx["arc_beads"] as Array
	var n_beads: int = beads.size()
	for b_idx: int in range(n_beads):
		var u: float = fposmod((float(b_idx) / float(n_beads)) + time_s * 1.35, 1.0)
		var p: Vector3 = p_start.lerp(p_end, u)
		p.y += sin(u * PI) * arch_h
		var bmi: MeshInstance3D = beads[b_idx] as MeshInstance3D
		bmi.position = p
		var sc_b: float = lerpf(0.65, 1.25, sin(u * PI))
		bmi.scale = Vector3.ONE * sc_b


# ==============================================================================
# Shared Geometry, Wheel, and Texture Helpers
# ==============================================================================

func _ensure_shared_assets() -> void:
	if _shared_ready:
		return
	_shared_ready = true

	_magnet_arcs_root = Node3D.new()
	_magnet_arcs_root.name = "MagnetArcs"
	add_child(_magnet_arcs_root)

	_beam_mesh = _build_headlight_cones_mesh()
	_beam_tex = _make_headlight_cone_texture()
	_ring_mesh = _build_annulus_mesh(0.92, 1.09, 28)
	_left_arc_outline_mesh = _build_turn_arc_mesh(-1.0, 0.068, 0.085)
	_left_arc_fill_mesh = _build_turn_arc_mesh(-1.0, 0.074, 0.0)
	_right_arc_outline_mesh = _build_turn_arc_mesh(1.0, 0.068, 0.085)
	_right_arc_fill_mesh = _build_turn_arc_mesh(1.0, 0.074, 0.0)
	_flame_mesh = _build_boost_flame_mesh()
	_star_trail_mesh = _build_small_star_mesh(0.28, 0.13, 0.08)

	_bubble_shader = Shader.new()
	_bubble_shader.code = BUBBLE_SHADER_CODE


func _build_wheel(
	parent_pivot: Node3D,
	radius: float,
	width: float,
	tyre_mat: Material,
	rim_mat: Material
) -> Node3D:
	var spin := Node3D.new()
	parent_pivot.add_child(spin)

	var tyre_cyl := CylinderMesh.new()
	tyre_cyl.top_radius = radius
	tyre_cyl.bottom_radius = radius
	tyre_cyl.height = width
	tyre_cyl.radial_segments = 16
	var tyre := MeshInstance3D.new()
	tyre.mesh = tyre_cyl
	tyre.material_override = tyre_mat
	tyre.rotation_degrees.z = 90.0
	spin.add_child(tyre)

	var rim_cyl := CylinderMesh.new()
	rim_cyl.top_radius = radius * 0.56
	rim_cyl.bottom_radius = radius * 0.56
	rim_cyl.height = width + 0.02
	rim_cyl.radial_segments = 12
	var rim := MeshInstance3D.new()
	rim.mesh = rim_cyl
	rim.material_override = rim_mat
	rim.rotation_degrees.z = 90.0
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spin.add_child(rim)

	# Contrasting cross-spokes so tyre spin is clearly legible
	var spoke_a := BoxMesh.new()
	spoke_a.size = Vector3(width + 0.032, radius * 1.05, 0.055)
	var sa := MeshInstance3D.new()
	sa.mesh = spoke_a
	sa.material_override = tyre_mat
	sa.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spin.add_child(sa)

	var spoke_b := BoxMesh.new()
	spoke_b.size = Vector3(width + 0.032, 0.055, radius * 1.05)
	var sb := MeshInstance3D.new()
	sb.mesh = spoke_b
	sb.material_override = tyre_mat
	sb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spin.add_child(sb)

	return spin


static func _build_headlight_cones_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y: float = 0.058
	for sx: float in [-0.27, 0.27]:
		var near_l := Vector3(sx - 0.12, y, -0.90)
		var near_r := Vector3(sx + 0.12, y, -0.90)
		var far_l := Vector3(sx - 0.52, y, -3.35)
		var far_r := Vector3(sx + 0.52, y, -3.35)
		_add_quad_up_uv(st, near_l, near_r, far_r, far_l, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0))
	return st.commit()


static func _make_headlight_cone_texture() -> ImageTexture:
	var w: int = 64
	var h: int = 64
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	for py: int in range(h):
		var v: float = float(py) / float(h - 1)  # 0 at headlamp, 1 at far tip
		var long_fade: float = pow(clampf(1.0 - v, 0.0, 1.0), 1.45)
		for px: int in range(w):
			var u: float = (float(px) / float(w - 1)) * 2.0 - 1.0
			var edge_fade: float = clampf(1.0 - u * u, 0.0, 1.0)
			var a: float = clampf(long_fade * edge_fade * 0.92, 0.0, 1.0)
			img.set_pixel(px, py, Color(1.0, 0.98, 0.86, a))
	return ImageTexture.create_from_image(img)


## Build crisp curved car-attached turn arrow mesh.
## side = -1.0 (car-left / Blue), side = +1.0 (car-right / Orange).
## inflate > 0 produces the slightly wider crisp white outline layer underneath.
static func _build_turn_arc_mesh(side: float, y: float, inflate: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs: int = 14
	var center_x: float = side * 1.96
	var center_z: float = -0.34
	var r_inner: float = 0.84 - inflate
	var r_outer: float = 1.18 + inflate

	var start_ang: float = PI if side > 0.0 else 0.0
	var sweep: float = -0.96 if side > 0.0 else 0.96

	for i: int in range(segs):
		var t0: float = float(i) / float(segs)
		var t1: float = float(i + 1) / float(segs)
		var a0: float = start_ang + sweep * t0
		var a1: float = start_ang + sweep * t1

		var p_in0 := Vector3(center_x + cos(a0) * r_inner, y, center_z + sin(a0) * r_inner)
		var p_out0 := Vector3(center_x + cos(a0) * r_outer, y, center_z + sin(a0) * r_outer)
		var p_in1 := Vector3(center_x + cos(a1) * r_inner, y, center_z + sin(a1) * r_inner)
		var p_out1 := Vector3(center_x + cos(a1) * r_outer, y, center_z + sin(a1) * r_outer)

		_add_tri_up(st, p_in0, p_out0, p_out1)
		_add_tri_up(st, p_in0, p_out1, p_in1)

	# Bold arrowhead at arc tip
	var a_end: float = start_ang + sweep
	var r_mid: float = (r_inner + r_outer) * 0.5
	var radial := Vector3(cos(a_end), 0.0, sin(a_end))
	var tangent := Vector3(-sin(a_end), 0.0, cos(a_end)) * (-1.0 if side > 0.0 else 1.0)
	var base_mid := Vector3(center_x, y, center_z) + radial * r_mid

	var tip: Vector3 = base_mid + tangent * (0.56 + inflate * 1.4)
	var wing_in: Vector3 = base_mid - radial * (0.37 + inflate * 1.15) - tangent * (0.05 + inflate * 0.5)
	var wing_out: Vector3 = base_mid + radial * (0.37 + inflate * 1.15) - tangent * (0.05 + inflate * 0.5)
	_add_tri_up(st, wing_in, wing_out, tip)

	return st.commit()


static func _build_annulus_mesh(r_inner: float, r_outer: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var in0 := Vector3(cos(a0) * r_inner, 0.0, sin(a0) * r_inner)
		var out0 := Vector3(cos(a0) * r_outer, 0.0, sin(a0) * r_outer)
		var in1 := Vector3(cos(a1) * r_inner, 0.0, sin(a1) * r_inner)
		var out1 := Vector3(cos(a1) * r_outer, 0.0, sin(a1) * r_outer)
		_add_tri_up(st, in0, out0, out1)
		_add_tri_up(st, in0, out1, in1)
	return st.commit()


static func _build_boost_flame_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Tapered double-cone exhaust flame extending backward along +Z
	var tip_back := Vector3(0.0, 0.0, 0.86)
	var base_front := Vector3(0.0, 0.0, 0.0)
	var mid_z: float = 0.24
	var r: float = 0.16
	var sides: int = 8
	for k: int in range(sides):
		var a0: float = (float(k) / float(sides)) * TAU
		var a1: float = (float(k + 1) / float(sides)) * TAU
		var m0 := Vector3(cos(a0) * r, sin(a0) * r, mid_z)
		var m1 := Vector3(cos(a1) * r, sin(a1) * r, mid_z)
		_add_tri_flat(st, base_front, m0, m1)
		_add_tri_flat(st, tip_back, m1, m0)
	return st.commit()


static func _build_small_star_mesh(outer_r: float, inner_r: float, thickness: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector3] = []
	for k: int in range(10):
		var ang: float = PI * 0.5 + (float(k) / 10.0) * TAU
		var r: float = outer_r if (k % 2 == 0) else inner_r
		pts.append(Vector3(cos(ang) * r, sin(ang) * r, 0.0))
	var f_hub := Vector3(0.0, 0.0, thickness)
	var b_hub := Vector3(0.0, 0.0, -thickness)
	for k: int in range(10):
		var p0: Vector3 = pts[k]
		var p1: Vector3 = pts[(k + 1) % 10]
		_add_tri_flat(st, f_hub, p1, p0)
		_add_tri_flat(st, b_hub, p0, p1)
	return st.commit()


## Procedural razor-sharp 128x128 ImageTexture roof number badge ("1"-"4") readable from overhead.
static func _make_kart_number_texture(digit: String, bg_col: Color) -> ImageTexture:
	var sz: int = 128
	var img: Image = Image.create(sz, sz, false, Image.FORMAT_RGB8)
	img.fill(bg_col)

	var white := Color(0.98, 0.99, 1.0)
	var ink := Color(0.08, 0.10, 0.14)
	var c := Vector2(64.0, 64.0)

	# Crisp circular racing roundel with dark outline
	for py: int in range(sz):
		for px: int in range(sz):
			var d: float = Vector2(float(px) + 0.5, float(py) + 0.5).distance_to(c)
			if d <= 50.0:
				img.set_pixel(px, py, white)
			elif d <= 55.5:
				img.set_pixel(px, py, ink)

	# Crisp anti-aliased bold stroke digits (1-4)
	var segs: Array[Array] = []
	match digit:
		"1":
			segs = [
				[Vector2(48.0, 44.0), Vector2(66.0, 32.0)],
				[Vector2(66.0, 32.0), Vector2(66.0, 94.0)],
				[Vector2(46.0, 94.0), Vector2(84.0, 94.0)],
			]
		"2":
			segs = [
				[Vector2(43.0, 45.0), Vector2(54.0, 33.0)],
				[Vector2(54.0, 33.0), Vector2(74.0, 33.0)],
				[Vector2(74.0, 33.0), Vector2(85.0, 45.0)],
				[Vector2(85.0, 45.0), Vector2(84.0, 56.0)],
				[Vector2(84.0, 56.0), Vector2(42.0, 93.0)],
				[Vector2(42.0, 93.0), Vector2(86.0, 93.0)],
			]
		"3":
			segs = [
				[Vector2(44.0, 36.0), Vector2(82.0, 36.0)],
				[Vector2(82.0, 36.0), Vector2(62.0, 60.0)],
				[Vector2(62.0, 60.0), Vector2(78.0, 63.0)],
				[Vector2(78.0, 63.0), Vector2(85.0, 76.0)],
				[Vector2(85.0, 76.0), Vector2(76.0, 92.0)],
				[Vector2(76.0, 92.0), Vector2(52.0, 92.0)],
				[Vector2(52.0, 92.0), Vector2(42.0, 82.0)],
			]
		_:
			segs = [
				[Vector2(73.0, 94.0), Vector2(73.0, 32.0)],
				[Vector2(73.0, 32.0), Vector2(40.0, 72.0)],
				[Vector2(40.0, 72.0), Vector2(88.0, 72.0)],
			]

	var stroke_r: float = 7.6
	for py: int in range(20, 108):
		for px: int in range(20, 108):
			var p := Vector2(float(px) + 0.5, float(py) + 0.5)
			var min_d: float = 999.0
			for seg: Array in segs:
				var d_seg: float = _dist_point_to_segment(p, seg[0] as Vector2, seg[1] as Vector2)
				if d_seg < min_d:
					min_d = d_seg
			if min_d <= stroke_r:
				img.set_pixel(px, py, ink)
			elif min_d < stroke_r + 1.4:
				var t: float = (min_d - stroke_r) / 1.4
				img.set_pixel(px, py, ink.lerp(white, t))

	return ImageTexture.create_from_image(img)


static func _dist_point_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var ab_sq: float = ab.length_squared()
	if ab_sq < 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / ab_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _make_unshaded_alpha_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


static func _add_box(
	parent: Node3D,
	sz: Vector3,
	pos: Vector3,
	mat: Material,
	casts_shadow: bool
) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _cache_base_shadow_modes(node: Node) -> void:
	if node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		if not gi.has_meta("base_cast_shadow"):
			gi.set_meta("base_cast_shadow", int(gi.cast_shadow))
	for child: Node in node.get_children():
		_cache_base_shadow_modes(child)


static func _apply_shadow_mode(node: Node, enabled: bool) -> void:
	if node is GeometryInstance3D:
		var gi: GeometryInstance3D = node as GeometryInstance3D
		if not gi.has_meta("base_cast_shadow"):
			gi.set_meta("base_cast_shadow", int(gi.cast_shadow))
		if enabled:
			gi.cast_shadow = int(gi.get_meta("base_cast_shadow")) as GeometryInstance3D.ShadowCastingSetting
		else:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child: Node in node.get_children():
		_apply_shadow_mode(child, enabled)


static func _add_quad_up_uv(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	uv0: Vector2,
	uv1: Vector2,
	uv2: Vector2,
	uv3: Vector2
) -> void:
	st.set_normal(Vector3.UP)
	st.set_uv(uv0)
	st.add_vertex(p0)
	st.set_normal(Vector3.UP)
	st.set_uv(uv1)
	st.add_vertex(p1)
	st.set_normal(Vector3.UP)
	st.set_uv(uv2)
	st.add_vertex(p2)

	st.set_normal(Vector3.UP)
	st.set_uv(uv0)
	st.add_vertex(p0)
	st.set_normal(Vector3.UP)
	st.set_uv(uv2)
	st.add_vertex(p2)
	st.set_normal(Vector3.UP)
	st.set_uv(uv3)
	st.add_vertex(p3)


static func _add_tri_up(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.set_normal(Vector3.UP)
	st.add_vertex(a)
	st.set_normal(Vector3.UP)
	st.add_vertex(b)
	st.set_normal(Vector3.UP)
	st.add_vertex(c)


static func _add_tri_flat(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n: Vector3 = (c - a).cross(b - a).normalized()
	st.set_normal(n)
	st.add_vertex(a)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_normal(n)
	st.add_vertex(c)
