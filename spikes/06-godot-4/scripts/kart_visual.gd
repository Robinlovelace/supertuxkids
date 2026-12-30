class_name KartVisual
extends Node3D

## Procedural 3D toy-box RC kart with turning front wheels, spinning tyres,
## gentle chassis roll/pitch, emissive white headlights + ground beam cones,
## emissive red brake/tail lights, and Blue (car-left) / Orange (car-right)
## car-attached ground turn arcs.
##
## Local coordinates: -Z forward (nose), +Z rear (tail), -X car-left, +X car-right.

var chassis_pivot: Node3D
var fl_steer_pivot: Node3D
var fr_steer_pivot: Node3D
var wheel_spin_nodes: Array[Node3D] = []

var headlight_mat: StandardMaterial3D
var beam_mat: StandardMaterial3D
var taillight_mat: StandardMaterial3D

var left_arc_node: MeshInstance3D
var right_arc_node: MeshInstance3D
var left_arc_mat: StandardMaterial3D
var right_arc_mat: StandardMaterial3D


func build(
	body_color: Color,
	accent_color: Color,
	helmet_color: Color,
	car_number: String,
	show_turn_arcs: bool = true
) -> void:
	chassis_pivot = Node3D.new()
	chassis_pivot.name = "ChassisPivot"
	add_child(chassis_pivot)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = body_color
	body_mat.roughness = 0.34
	body_mat.metallic = 0.10

	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = accent_color
	accent_mat.roughness = 0.38

	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.14, 0.15, 0.18)
	dark_mat.roughness = 0.72

	var helmet_mat := StandardMaterial3D.new()
	helmet_mat.albedo_color = helmet_color
	helmet_mat.roughness = 0.22

	# Lower floor tray (1.8 long x 1.15 wide footprint)
	_add_box(chassis_pivot, Vector3(0.92, 0.14, 1.66), Vector3(0.0, 0.20, 0.02), dark_mat)
	# Main sculptural body tub
	_add_box(chassis_pivot, Vector3(0.84, 0.24, 1.24), Vector3(0.0, 0.34, 0.06), body_mat)
	# Tapered front nose cone
	_add_box(chassis_pivot, Vector3(0.60, 0.20, 0.56), Vector3(0.0, 0.31, -0.62), body_mat)
	# Front foam bumper bar
	_add_box(chassis_pivot, Vector3(0.96, 0.12, 0.14), Vector3(0.0, 0.22, -0.89), accent_mat)
	# White centre racing stripe
	_add_box(chassis_pivot, Vector3(0.18, 0.02, 1.38), Vector3(0.0, 0.465, -0.14), accent_mat)
	# Sidepods
	_add_box(chassis_pivot, Vector3(0.16, 0.18, 0.86), Vector3(-0.48, 0.29, 0.04), accent_mat)
	_add_box(chassis_pivot, Vector3(0.16, 0.18, 0.86), Vector3(0.48, 0.29, 0.04), accent_mat)
	# Rear spoiler struts + wing
	_add_box(chassis_pivot, Vector3(0.07, 0.28, 0.12), Vector3(-0.34, 0.56, 0.72), dark_mat)
	_add_box(chassis_pivot, Vector3(0.07, 0.28, 0.12), Vector3(0.34, 0.56, 0.72), dark_mat)
	_add_box(chassis_pivot, Vector3(0.98, 0.07, 0.26), Vector3(0.0, 0.70, 0.76), body_mat)

	# Driver seat, torso, and colourful helmet
	_add_box(chassis_pivot, Vector3(0.46, 0.32, 0.40), Vector3(0.0, 0.54, 0.22), dark_mat)
	var helmet_mesh := SphereMesh.new()
	helmet_mesh.radius = 0.24
	helmet_mesh.height = 0.46
	var helmet := MeshInstance3D.new()
	helmet.mesh = helmet_mesh
	helmet.material_override = helmet_mat
	helmet.position = Vector3(0.0, 0.84, 0.16)
	chassis_pivot.add_child(helmet)

	# Dark helmet visor facing forward (-Z)
	_add_box(chassis_pivot, Vector3(0.32, 0.11, 0.10), Vector3(0.0, 0.85, -0.04), dark_mat)

	# Bold roof/hood number badge readable from overhead
	var num_lbl := Label3D.new()
	num_lbl.text = car_number
	num_lbl.font_size = 72
	num_lbl.pixel_size = 0.008
	num_lbl.modulate = Color(1.0, 1.0, 1.0)
	num_lbl.outline_modulate = Color(0.08, 0.09, 0.12)
	num_lbl.outline_size = 14
	num_lbl.position = Vector3(0.0, 0.50, -0.44)
	num_lbl.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	chassis_pivot.add_child(num_lbl)

	# Emissive white LED headlights + subtle ground headlight cones
	headlight_mat = StandardMaterial3D.new()
	headlight_mat.albedo_color = Color(1.0, 1.0, 0.96)
	headlight_mat.emission_enabled = true
	headlight_mat.emission = Color(1.0, 0.98, 0.88)
	headlight_mat.emission_energy_multiplier = 2.6

	var lamp_mesh := SphereMesh.new()
	lamp_mesh.radius = 0.095
	lamp_mesh.height = 0.19
	for sx: float in [-0.26, 0.26]:
		var lamp := MeshInstance3D.new()
		lamp.mesh = lamp_mesh
		lamp.material_override = headlight_mat
		lamp.position = Vector3(sx, 0.34, -0.88)
		chassis_pivot.add_child(lamp)

	beam_mat = StandardMaterial3D.new()
	beam_mat.albedo_color = Color(1.0, 0.98, 0.80, 0.44)
	beam_mat.emission_enabled = true
	beam_mat.emission = Color(1.0, 0.98, 0.85)
	beam_mat.emission_energy_multiplier = 1.0
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam_mesh := _build_headlight_beams_mesh()
	var beams := MeshInstance3D.new()
	beams.name = "HeadlightBeams"
	beams.mesh = beam_mesh
	beams.material_override = beam_mat
	beams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beams)

	# Emissive red tail / brake lights
	taillight_mat = StandardMaterial3D.new()
	taillight_mat.albedo_color = Color(1.0, 0.14, 0.12)
	taillight_mat.emission_enabled = true
	taillight_mat.emission = Color(1.0, 0.12, 0.08)
	taillight_mat.emission_energy_multiplier = 1.8

	for sx: float in [-0.30, 0.30]:
		_add_box(chassis_pivot, Vector3(0.18, 0.11, 0.08), Vector3(sx, 0.38, 0.86), taillight_mat)

	# 4 wheels (front two mounted inside turning steering pivots!)
	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_color = Color(0.11, 0.12, 0.14)
	tyre_mat.roughness = 0.88

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.92, 0.94, 0.96)
	rim_mat.roughness = 0.30

	fl_steer_pivot = Node3D.new()
	fl_steer_pivot.name = "FrontLeftPivot"
	fl_steer_pivot.position = Vector3(-0.56, 0.24, -0.68)
	add_child(fl_steer_pivot)
	wheel_spin_nodes.append(_build_wheel_mesh(fl_steer_pivot, 0.23, 0.22, tyre_mat, rim_mat))

	fr_steer_pivot = Node3D.new()
	fr_steer_pivot.name = "FrontRightPivot"
	fr_steer_pivot.position = Vector3(0.56, 0.24, -0.68)
	add_child(fr_steer_pivot)
	wheel_spin_nodes.append(_build_wheel_mesh(fr_steer_pivot, 0.23, 0.22, tyre_mat, rim_mat))

	var rl_holder := Node3D.new()
	rl_holder.position = Vector3(-0.58, 0.25, 0.68)
	add_child(rl_holder)
	wheel_spin_nodes.append(_build_wheel_mesh(rl_holder, 0.25, 0.26, tyre_mat, rim_mat))

	var rr_holder := Node3D.new()
	rr_holder.position = Vector3(0.58, 0.25, 0.68)
	add_child(rr_holder)
	wheel_spin_nodes.append(_build_wheel_mesh(rr_holder, 0.25, 0.26, tyre_mat, rim_mat))

	# Blue (car-left) and Orange (car-right) ground turn arcs / arrows
	if show_turn_arcs:
		left_arc_mat = _make_arc_material(Color(0.14, 0.60, 1.0, 0.92))
		left_arc_node = MeshInstance3D.new()
		left_arc_node.name = "BlueLeftTurnArc"
		left_arc_node.mesh = _build_turn_arc_mesh(-1.0)
		left_arc_node.material_override = left_arc_mat
		left_arc_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(left_arc_node)

		right_arc_mat = _make_arc_material(Color(1.0, 0.54, 0.08, 0.92))
		right_arc_node = MeshInstance3D.new()
		right_arc_node.name = "OrangeRightTurnArc"
		right_arc_node.mesh = _build_turn_arc_mesh(1.0)
		right_arc_node.material_override = right_arc_mat
		right_arc_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(right_arc_node)


func sync_from_state(state: KartSim.KartState, is_toward_flip: bool, steer_input: float) -> void:
	position = KartSim.sim_to_world(state.pos, 0.0)
	rotation.y = KartSim.sim_yaw_to_world_rot_y(state.yaw)

	# Gentle arcade chassis roll & pitch without disturbing 2D physics
	chassis_pivot.rotation.z = state.roll_rad
	chassis_pivot.rotation.x = state.pitch_rad

	# Front wheel steering angle: positive steer_angle = car-RIGHT (+X) => negative Y rot
	fl_steer_pivot.rotation.y = -state.steer_angle
	fr_steer_pivot.rotation.y = -state.steer_angle

	# Spin all 4 tyres forward around local X axis
	for spin_node: Node3D in wheel_spin_nodes:
		spin_node.rotation.x = -state.wheel_spin

	# Brighten headlights when heading toward the driver's stand (TOWARD - FLIP!)
	headlight_mat.emission_energy_multiplier = 4.2 if is_toward_flip else 2.6
	beam_mat.albedo_color.a = 0.52 if is_toward_flip else 0.34

	# Flare brake / tail lights under braking or reverse
	taillight_mat.emission_energy_multiplier = 4.4 if (state.braking or state.speed < -0.1) else 1.8

	# Highlight active Blue (car-left) or Orange (car-right) ground turn arrow
	if left_arc_node != null and right_arc_node != null:
		var left_active: float = clampf(-steer_input, 0.0, 1.0)
		var right_active: float = clampf(steer_input, 0.0, 1.0)
		left_arc_node.scale = Vector3.ONE * lerpf(1.0, 1.18, left_active)
		right_arc_node.scale = Vector3.ONE * lerpf(1.0, 1.18, right_active)
		left_arc_mat.albedo_color = Color(0.14, 0.62, 1.0, lerpf(0.82, 1.0, left_active))
		right_arc_mat.albedo_color = Color(1.0, 0.54, 0.08, lerpf(0.82, 1.0, right_active))


func _build_wheel_mesh(
	parent_pivot: Node3D,
	radius: float,
	width: float,
	tyre_mat: Material,
	rim_mat: Material
) -> Node3D:
	var spin := Node3D.new()
	parent_pivot.add_child(spin)

	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = width
	cyl.radial_segments = 16
	var tyre := MeshInstance3D.new()
	tyre.mesh = cyl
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
	spin.add_child(rim)

	# Contrasting spoke bar so tyre rotation is clearly visible
	var spoke := MeshInstance3D.new()
	var spoke_box := BoxMesh.new()
	spoke_box.size = Vector3(width + 0.03, radius * 1.1, 0.05)
	spoke.mesh = spoke_box
	spoke.material_override = tyre_mat
	spin.add_child(spoke)

	return spin


func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _make_arc_material(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


## Build a crisp curved ground arrow on car-left (side = -1.0) or car-right (side = +1.0).
func _build_turn_arc_mesh(side: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var y: float = 0.08
	var segs: int = 12
	var center_x: float = side * 1.95
	var center_z: float = -0.35
	var r_inner: float = 0.86
	var r_outer: float = 1.18

	# Arc sweeps from beside the front wheel forward and outward toward car-left/right
	var start_ang: float = PI if side > 0.0 else 0.0
	var sweep: float = -0.95 if side > 0.0 else 0.95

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

	# Bold arrowhead at the end of the curved arc
	var a_end: float = start_ang + sweep
	var r_mid: float = (r_inner + r_outer) * 0.5
	var radial := Vector3(cos(a_end), 0.0, sin(a_end))
	var tangent := Vector3(-sin(a_end), 0.0, cos(a_end)) * (-1.0 if side > 0.0 else 1.0)
	var base_mid := Vector3(center_x, y, center_z) + radial * r_mid

	var tip: Vector3 = base_mid + tangent * 0.52
	var wing_in: Vector3 = base_mid - radial * 0.34 - tangent * 0.05
	var wing_out: Vector3 = base_mid + radial * 0.34 - tangent * 0.05
	_add_tri_up(st, wing_in, wing_out, tip)

	return st.commit()


func _build_headlight_beams_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y: float = 0.06
	for sx: float in [-0.26, 0.26]:
		var near_l := Vector3(sx - 0.09, y, -0.92)
		var near_r := Vector3(sx + 0.09, y, -0.92)
		var far_l := Vector3(sx - 0.38, y, -2.55)
		var far_r := Vector3(sx + 0.38, y, -2.55)
		_add_tri_up(st, near_l, near_r, far_r)
		_add_tri_up(st, near_l, far_r, far_l)
	return st.commit()


static func _add_tri_up(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.set_normal(Vector3.UP)
	st.add_vertex(a)
	st.set_normal(Vector3.UP)
	st.add_vertex(b)
	st.set_normal(Vector3.UP)
	st.add_vertex(c)
