class_name TrackBuilder
extends RefCounted

## Procedural 3D Backyard Driveway Oval builder using SurfaceTool / MeshInstance3D.
## Keeps draw calls minimal by batching mowed grass, asphalt, kerbs, dashed lines,
## and 100 alternating red/white foam bumper blocks into clean ArrayMeshes.

var checkpoint_pylon_mats: Array[StandardMaterial3D] = []


func build_world(parent: Node3D) -> void:
	_build_environment_and_sun(parent)
	_build_mowed_lawn(parent)
	_build_asphalt_oval(parent)
	_build_road_markings(parent)
	_build_start_finish_line(parent)
	_build_foam_bumper_rails(parent)
	_build_checkpoint_gates(parent)
	_build_drivers_stand(parent)
	_build_garage_bay(parent)
	_build_backyard_props(parent)


func update_checkpoint_lights(checkpoints_cleared: int) -> void:
	# Index 0=CP1(East), 1=CP2(North), 2=CP3(West), 3=Start/Finish(South)
	for i: int in range(checkpoint_pylon_mats.size()):
		var mat: StandardMaterial3D = checkpoint_pylon_mats[i]
		if i < checkpoints_cleared:
			# Cleared: bright emerald green
			mat.albedo_color = Color(0.15, 0.92, 0.38)
			mat.emission = Color(0.15, 0.95, 0.40)
			mat.emission_energy_multiplier = 2.4
		elif i == checkpoints_cleared:
			# Next target gate: bright warm gold
			mat.albedo_color = Color(1.0, 0.80, 0.14)
			mat.emission = Color(1.0, 0.78, 0.12)
			mat.emission_energy_multiplier = 2.0
		else:
			# Upcoming gate: calm sky cyan
			mat.albedo_color = Color(0.32, 0.68, 0.94)
			mat.emission = Color(0.25, 0.58, 0.88)
			mat.emission_energy_multiplier = 0.8


func _build_environment_and_sun(parent: Node3D) -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.22, 0.56, 0.92)
	sky_mat.sky_horizon_color = Color(0.74, 0.88, 0.98)
	sky_mat.ground_bottom_color = Color(0.28, 0.48, 0.22)
	sky_mat.ground_horizon_color = Color(0.48, 0.72, 0.42)
	sky_mat.sun_angle_max = 22.0

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.92

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	parent.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.rotation_degrees = Vector3(-56.0, 32.0, 0.0)
	sun.light_color = Color(1.0, 0.97, 0.91)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.directional_shadow_max_distance = 95.0
	parent.add_child(sun)


func _build_mowed_lawn(parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var half_w: float = 44.0
	var half_d: float = 32.0
	var stripe_w: float = 3.5
	var col_a := Color(0.20, 0.49, 0.17)
	var col_b := Color(0.24, 0.56, 0.20)

	var x: float = -half_w
	var idx: int = 0
	while x < half_w:
		var x_next: float = minf(x + stripe_w, half_w)
		var c: Color = col_a if (idx % 2 == 0) else col_b
		_add_quad_up(st, Vector3(x, 0.0, -half_d), Vector3(x_next, 0.0, -half_d), Vector3(x_next, 0.0, half_d), Vector3(x, 0.0, half_d), c)
		x = x_next
		idx += 1

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.92

	var mi := MeshInstance3D.new()
	mi.name = "BackyardLawn"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_asphalt_oval(parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs: int = 128
	var straight_len: float = KartSim.STRAIGHT_HALF_LEN * 2.0
	var perim: float = 2.0 * straight_len + TAU * KartSim.TURN_RADIUS
	var r_in: float = KartSim.INNER_BORDER_R
	var r_out: float = KartSim.OUTER_BORDER_R
	var y: float = 0.025

	var col_edge := Color(0.17, 0.19, 0.23)
	var col_mid := Color(0.22, 0.24, 0.29)

	for i: int in range(segs):
		var s0: float = (float(i) / float(segs)) * perim
		var s1: float = (float(i + 1) / float(segs)) * perim
		var in0: Vector3 = KartSim.sim_to_world(_oval_offset_point(s0, r_in), y)
		var mid0: Vector3 = KartSim.sim_to_world(_oval_offset_point(s0, KartSim.TURN_RADIUS), y)
		var out0: Vector3 = KartSim.sim_to_world(_oval_offset_point(s0, r_out), y)

		var in1: Vector3 = KartSim.sim_to_world(_oval_offset_point(s1, r_in), y)
		var mid1: Vector3 = KartSim.sim_to_world(_oval_offset_point(s1, KartSim.TURN_RADIUS), y)
		var out1: Vector3 = KartSim.sim_to_world(_oval_offset_point(s1, r_out), y)

		# Clockwise winding viewed from +Y (in0 -> in1 -> mid1 -> mid0)
		_add_quad_up_vc(st, in0, in1, mid1, mid0, col_edge, col_edge, col_mid, col_mid)
		_add_quad_up_vc(st, mid0, mid1, out1, out0, col_mid, col_mid, col_edge, col_edge)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.86
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "AsphaltOval"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_road_markings(parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs: int = 128
	var straight_len: float = KartSim.STRAIGHT_HALF_LEN * 2.0
	var perim: float = 2.0 * straight_len + TAU * KartSim.TURN_RADIUS
	var y: float = 0.032
	var chalk_edge := Color(0.92, 0.93, 0.95)
	var chalk_dash := Color(0.84, 0.87, 0.90)

	# White shoulder stripes along inner and outer edges (CW winding viewed from +Y)
	for i: int in range(segs):
		var s0: float = (float(i) / float(segs)) * perim
		var s1: float = (float(i + 1) / float(segs)) * perim
		# Inner line
		_add_quad_up(
			st,
			KartSim.sim_to_world(_oval_offset_point(s0, KartSim.INNER_BORDER_R + 0.05), y),
			KartSim.sim_to_world(_oval_offset_point(s1, KartSim.INNER_BORDER_R + 0.05), y),
			KartSim.sim_to_world(_oval_offset_point(s1, KartSim.INNER_BORDER_R + 0.24), y),
			KartSim.sim_to_world(_oval_offset_point(s0, KartSim.INNER_BORDER_R + 0.24), y),
			chalk_edge
		)
		# Outer line
		_add_quad_up(
			st,
			KartSim.sim_to_world(_oval_offset_point(s0, KartSim.OUTER_BORDER_R - 0.24), y),
			KartSim.sim_to_world(_oval_offset_point(s1, KartSim.OUTER_BORDER_R - 0.24), y),
			KartSim.sim_to_world(_oval_offset_point(s1, KartSim.OUTER_BORDER_R - 0.05), y),
			KartSim.sim_to_world(_oval_offset_point(s0, KartSim.OUTER_BORDER_R - 0.05), y),
			chalk_edge
		)
		# Dashed centreline (every other segment)
		if i % 2 == 0:
			_add_quad_up(
				st,
				KartSim.sim_to_world(_oval_offset_point(s0, KartSim.TURN_RADIUS - 0.10), y + 0.002),
				KartSim.sim_to_world(_oval_offset_point(s1, KartSim.TURN_RADIUS - 0.10), y + 0.002),
				KartSim.sim_to_world(_oval_offset_point(s1, KartSim.TURN_RADIUS + 0.10), y + 0.002),
				KartSim.sim_to_world(_oval_offset_point(s0, KartSim.TURN_RADIUS + 0.10), y + 0.002),
				chalk_dash
			)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.80
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "RoadMarkings"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_start_finish_line(parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Checkered stripe across south straight at sim x = 0, y in [-12.25, -5.75]
	var rows: int = 2
	var cols: int = 10
	var strip_w: float = 0.90
	var sq_x: float = strip_w / float(rows)
	var sq_y: float = KartSim.ROAD_WIDTH / float(cols)
	var y_elev: float = 0.038

	for r: int in range(rows):
		for c_idx: int in range(cols):
			var sx0: float = -strip_w * 0.5 + float(r) * sq_x
			var sx1: float = sx0 + sq_x
			var sy0: float = -KartSim.OUTER_BORDER_R + float(c_idx) * sq_y
			var sy1: float = sy0 + sq_y
			var col: Color = Color(0.97, 0.97, 0.98) if ((r + c_idx) % 2 == 0) else Color(0.09, 0.10, 0.12)
			_add_quad_up(
				st,
				KartSim.sim_to_world(Vector2(sx0, sy1), y_elev),
				KartSim.sim_to_world(Vector2(sx1, sy1), y_elev),
				KartSim.sim_to_world(Vector2(sx1, sy0), y_elev),
				KartSim.sim_to_world(Vector2(sx0, sy0), y_elev),
				col
			)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.72

	var mi := MeshInstance3D.new()
	mi.name = "StartFinishLine"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_foam_bumper_rails(parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Alternating bright red/white bevelled foam bumper blocks along outer & inner edges
	_append_bumper_ring(st, KartSim.OUTER_BORDER_R + 0.24, 68, 0.46, 0.50)
	_append_bumper_ring(st, KartSim.INNER_BORDER_R - 0.24, 38, 0.44, 0.46)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.55

	var mi := MeshInstance3D.new()
	mi.name = "FoamBumperRails"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)


func _append_bumper_ring(st: SurfaceTool, rail_r: float, segs: int, width: float, height: float) -> void:
	var straight_len: float = KartSim.STRAIGHT_HALF_LEN * 2.0
	var perim: float = 2.0 * straight_len + TAU * KartSim.TURN_RADIUS
	var col_red := Color(0.90, 0.19, 0.17)
	var col_white := Color(0.96, 0.96, 0.98)

	for i: int in range(segs):
		var s0: float = (float(i) / float(segs)) * perim
		var s1: float = (float(i + 1) / float(segs)) * perim
		var p0_2d: Vector2 = _oval_offset_point(s0, rail_r)
		var p1_2d: Vector2 = _oval_offset_point(s1, rail_r)

		# Inset each block slightly along tangent so individual soft foam cushions are crisp
		var dir2: Vector2 = (p1_2d - p0_2d).normalized()
		var n2: Vector2 = Vector2(-dir2.y, dir2.x)
		var a2: Vector2 = p0_2d + dir2 * 0.04
		var b2: Vector2 = p1_2d - dir2 * 0.04

		var hw: float = width * 0.5
		var top_hw: float = width * 0.36
		var col: Color = col_red if (i % 2 == 0) else col_white

		var a_in_bot: Vector3 = KartSim.sim_to_world(a2 - n2 * hw, 0.0)
		var a_out_bot: Vector3 = KartSim.sim_to_world(a2 + n2 * hw, 0.0)
		var b_in_bot: Vector3 = KartSim.sim_to_world(b2 - n2 * hw, 0.0)
		var b_out_bot: Vector3 = KartSim.sim_to_world(b2 + n2 * hw, 0.0)

		var a_in_top: Vector3 = KartSim.sim_to_world(a2 - n2 * top_hw, height)
		var a_out_top: Vector3 = KartSim.sim_to_world(a2 + n2 * top_hw, height)
		var b_in_top: Vector3 = KartSim.sim_to_world(b2 - n2 * top_hw, height)
		var b_out_top: Vector3 = KartSim.sim_to_world(b2 + n2 * top_hw, height)

		# Top face
		_add_quad_flat(st, a_in_top, a_out_top, b_out_top, b_in_top, col)
		# Outer sloped face
		_add_quad_flat(st, a_out_top, a_out_bot, b_out_bot, b_out_top, col * 0.92)
		# Inner sloped face
		_add_quad_flat(st, b_in_top, b_in_bot, a_in_bot, a_in_top, col * 0.92)
		# End caps
		_add_quad_flat(st, a_in_top, a_in_bot, a_out_bot, a_out_top, col * 0.85)
		_add_quad_flat(st, b_out_top, b_out_bot, b_in_bot, b_in_top, col * 0.85)


func _build_checkpoint_gates(parent: Node3D) -> void:
	# 4 ordered checkpoint gates:
	#   0 = East  (sim +18, 0)
	#   1 = North (sim 0, +9)
	#   2 = West  (sim -18, 0)
	#   3 = South Start/Finish (sim 0, -9)
	var gate_defs: Array[Dictionary] = [
		{"name": "CP1_East", "p_in": Vector2(14.75, 0.0), "p_out": Vector2(21.25, 0.0), "pylon_in": Vector2(14.1, 0.0), "pylon_out": Vector2(21.9, 0.0), "label": "CP 1", "stripe": true},
		{"name": "CP2_North", "p_in": Vector2(0.0, 5.75), "p_out": Vector2(0.0, 12.25), "pylon_in": Vector2(0.0, 5.1), "pylon_out": Vector2(0.0, 12.9), "label": "CP 2", "stripe": true},
		{"name": "CP3_West", "p_in": Vector2(-14.75, 0.0), "p_out": Vector2(-21.25, 0.0), "pylon_in": Vector2(-14.1, 0.0), "pylon_out": Vector2(-21.9, 0.0), "label": "CP 3", "stripe": true},
		{"name": "CP4_Start", "p_in": Vector2(0.0, -5.75), "p_out": Vector2(0.0, -12.25), "pylon_in": Vector2(0.0, -5.1), "pylon_out": Vector2(0.0, -12.9), "label": "START", "stripe": false},
	]

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.92, 0.94, 0.96)
	post_mat.roughness = 0.45

	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.95, 0.84, 0.25, 0.78)
	stripe_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	stripe_mat.roughness = 0.7

	checkpoint_pylon_mats.clear()

	for g: Dictionary in gate_defs:
		var beacon_mat := StandardMaterial3D.new()
		beacon_mat.emission_enabled = true
		beacon_mat.roughness = 0.25
		checkpoint_pylon_mats.append(beacon_mat)

		# Painted road checkpoint stripe for CP1-CP3 (CP4 has the checkered Start/Finish line)
		if g["stripe"]:
			var p_in: Vector2 = g["p_in"]
			var p_out: Vector2 = g["p_out"]
			var mid: Vector2 = (p_in + p_out) * 0.5
			var span: float = p_in.distance_to(p_out)
			var dir: Vector2 = (p_out - p_in).normalized()
			var box := BoxMesh.new()
			box.size = Vector3(span, 0.014, 0.34)
			var stripe_mi := MeshInstance3D.new()
			stripe_mi.name = g["name"] + "_Stripe"
			stripe_mi.mesh = box
			stripe_mi.material_override = stripe_mat
			stripe_mi.position = KartSim.sim_to_world(mid, 0.036)
			stripe_mi.rotation.y = atan2(-(-dir.y), dir.x)
			stripe_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(stripe_mi)

		# Two flanking checkpoint beacon pylons (keeps overhead sightline 100% clear)
		for side_key: String in ["pylon_in", "pylon_out"]:
			var p2: Vector2 = g[side_key]
			var root := Node3D.new()
			root.name = g["name"] + "_" + side_key
			root.position = KartSim.sim_to_world(p2, 0.0)
			parent.add_child(root)

			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.14
			cyl.bottom_radius = 0.18
			cyl.height = 1.15
			var post := MeshInstance3D.new()
			post.mesh = cyl
			post.material_override = post_mat
			post.position.y = 0.575
			root.add_child(post)

			var orb_mesh := SphereMesh.new()
			orb_mesh.radius = 0.24
			orb_mesh.height = 0.48
			var orb := MeshInstance3D.new()
			orb.mesh = orb_mesh
			orb.material_override = beacon_mat
			orb.position.y = 1.32
			root.add_child(orb)

		# Ground-painted checkpoint tag right next to inner/outer pylon
		var tag := Label3D.new()
		tag.text = g["label"]
		tag.font_size = 56
		tag.pixel_size = 0.012
		tag.modulate = Color(1.0, 0.98, 0.92)
		tag.outline_modulate = Color(0.10, 0.12, 0.16)
		tag.outline_size = 10
		var label_anchor: Vector2 = g["pylon_in"] if (g["name"] == "CP2_North" or g["name"] == "CP4_Start") else g["pylon_out"]
		tag.position = KartSim.sim_to_world(label_anchor, 1.85)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		parent.add_child(tag)

	update_checkpoint_lights(0)


func _build_drivers_stand(parent: Node3D) -> void:
	# Raised timber RC club driver's stand along the south edge (sim y = -15.0 -> world z = +15.0)
	var stand := Node3D.new()
	stand.name = "DriversStand"
	stand.position = Vector3(0.0, 0.0, 15.0)
	parent.add_child(stand)

	var wood_deck_mat := StandardMaterial3D.new()
	wood_deck_mat.albedo_color = Color(0.68, 0.46, 0.25)
	wood_deck_mat.roughness = 0.78

	var wood_post_mat := StandardMaterial3D.new()
	wood_post_mat.albedo_color = Color(0.46, 0.30, 0.16)
	wood_post_mat.roughness = 0.85

	var deck_w: float = 10.4
	var deck_d: float = 2.6
	var deck_h: float = 1.55

	# Timber deck platform (built from 6 visual planks)
	for i: int in range(6):
		var plank_mesh := BoxMesh.new()
		plank_mesh.size = Vector3(deck_w, 0.16, (deck_d / 6.0) - 0.04)
		var plank := MeshInstance3D.new()
		plank.mesh = plank_mesh
		plank.material_override = wood_deck_mat
		var z_off: float = -deck_d * 0.5 + (float(i) + 0.5) * (deck_d / 6.0)
		plank.position = Vector3(0.0, deck_h, z_off)
		stand.add_child(plank)

	# 8 support posts extending up to form the safety railing
	var post_xs: Array[float] = [-5.0, -1.7, 1.7, 5.0]
	var post_zs: Array[float] = [-1.18, 1.18]
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.20, deck_h + 1.05, 0.20)
	for px: float in post_xs:
		for pz: float in post_zs:
			var post := MeshInstance3D.new()
			post.mesh = post_mesh
			post.material_override = wood_post_mat
			post.position = Vector3(px, (deck_h + 1.05) * 0.5, pz)
			stand.add_child(post)

	# Front, back, and side timber safety rails
	var long_rail := BoxMesh.new()
	long_rail.size = Vector3(deck_w, 0.12, 0.14)
	for rail_y: float in [deck_h + 0.52, deck_h + 0.98]:
		for rz: float in [-1.18, 1.18]:
			var r := MeshInstance3D.new()
			r.mesh = long_rail
			r.material_override = wood_deck_mat
			r.position = Vector3(0.0, rail_y, rz)
			stand.add_child(r)

	var side_rail := BoxMesh.new()
	side_rail.size = Vector3(0.14, 0.12, deck_d)
	for rail_y: float in [deck_h + 0.52, deck_h + 0.98]:
		var left_r := MeshInstance3D.new()
		left_r.mesh = side_rail
		left_r.material_override = wood_deck_mat
		left_r.position = Vector3(-5.0, rail_y, 0.0)
		stand.add_child(left_r)

	# Entry wooden steps on the east end
	var step_mesh := BoxMesh.new()
	step_mesh.size = Vector3(0.55, 0.14, 1.5)
	for s: int in range(4):
		var step := MeshInstance3D.new()
		step.mesh = step_mesh
		step.material_override = wood_deck_mat
		step.position = Vector3(5.45 + float(s) * 0.45, deck_h - 0.36 * float(s + 1), 0.0)
		stand.add_child(step)

	# Subtle timber sign facing the track
	var sign_lbl := Label3D.new()
	sign_lbl.text = "RC DRIVER'S STAND"
	sign_lbl.font_size = 44
	sign_lbl.pixel_size = 0.012
	sign_lbl.modulate = Color(1.0, 0.96, 0.85)
	sign_lbl.outline_modulate = Color(0.24, 0.15, 0.08)
	sign_lbl.outline_size = 10
	sign_lbl.position = Vector3(0.0, deck_h + 1.38, -1.2)
	sign_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	stand.add_child(sign_lbl)


func _build_garage_bay(parent: Node3D) -> void:
	# Painted driveway parking bay off the south-west apron (Lesson 5 Backyard nod)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var cx: float = -13.5
	var cz: float = 15.0
	var bw: float = 3.8
	var bd: float = 2.6
	var y_pad: float = 0.02
	var y_line: float = 0.03

	_add_quad_up(st, Vector3(cx - bw * 0.5, y_pad, cz - bd * 0.5), Vector3(cx + bw * 0.5, y_pad, cz - bd * 0.5), Vector3(cx + bw * 0.5, y_pad, cz + bd * 0.5), Vector3(cx - bw * 0.5, y_pad, cz + bd * 0.5), Color(0.30, 0.33, 0.38))

	var line_col := Color(0.22, 0.64, 0.98)
	var t: float = 0.16
	# Left, right, and south chalk borders
	_add_quad_up(st, Vector3(cx - bw * 0.5, y_line, cz - bd * 0.5), Vector3(cx - bw * 0.5 + t, y_line, cz - bd * 0.5), Vector3(cx - bw * 0.5 + t, y_line, cz + bd * 0.5), Vector3(cx - bw * 0.5, y_line, cz + bd * 0.5), line_col)
	_add_quad_up(st, Vector3(cx + bw * 0.5 - t, y_line, cz - bd * 0.5), Vector3(cx + bw * 0.5, y_line, cz - bd * 0.5), Vector3(cx + bw * 0.5, y_line, cz + bd * 0.5), Vector3(cx + bw * 0.5 - t, y_line, cz + bd * 0.5), line_col)
	_add_quad_up(st, Vector3(cx - bw * 0.5, y_line, cz + bd * 0.5 - t), Vector3(cx + bw * 0.5, y_line, cz + bd * 0.5 - t), Vector3(cx + bw * 0.5, y_line, cz + bd * 0.5), Vector3(cx - bw * 0.5, y_line, cz + bd * 0.5), line_col)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85

	var mi := MeshInstance3D.new()
	mi.name = "DrivewayGarageBay"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_backyard_props(parent: Node3D) -> void:
	# Bright orange & white RC training cones around outer corners and infield centre
	var cone_positions: Array[Vector3] = [
		Vector3(-16.2, 0.0, 14.0),
		Vector3(-10.8, 0.0, 14.0),
		Vector3(10.8, 0.0, 14.2),
		Vector3(15.2, 0.0, 13.6),
		Vector3(-23.2, 0.0, -7.5),
		Vector3(23.2, 0.0, -7.5),
		Vector3(-6.0, 0.0, 0.0),
		Vector3(6.0, 0.0, 0.0),
	]

	var orange_mat := StandardMaterial3D.new()
	orange_mat.albedo_color = Color(1.0, 0.42, 0.06)
	orange_mat.roughness = 0.45

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.97, 0.97, 0.98)
	white_mat.roughness = 0.45

	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(0.54, 0.08, 0.54)

	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = 0.05
	body_mesh.bottom_radius = 0.22
	body_mesh.height = 0.62

	var band_mesh := CylinderMesh.new()
	band_mesh.top_radius = 0.115
	band_mesh.bottom_radius = 0.155
	band_mesh.height = 0.14

	for idx: int in range(cone_positions.size()):
		var croot := Node3D.new()
		croot.name = "Cone_%d" % idx
		croot.position = cone_positions[idx]
		parent.add_child(croot)

		var base := MeshInstance3D.new()
		base.mesh = base_mesh
		base.material_override = orange_mat
		base.position.y = 0.04
		croot.add_child(base)

		var body := MeshInstance3D.new()
		body.mesh = body_mesh
		body.material_override = orange_mat
		body.position.y = 0.35
		croot.add_child(body)

		var band := MeshInstance3D.new()
		band.mesh = band_mesh
		band.material_override = white_mat
		band.position.y = 0.40
		croot.add_child(band)

	# Perimeter sunny garden bushes strictly outside camera sightlines
	var bush_mat := StandardMaterial3D.new()
	bush_mat.albedo_color = Color(0.20, 0.52, 0.19)
	bush_mat.roughness = 0.92
	var bush_positions: Array[Vector3] = [
		Vector3(-25.5, 0.85, -13.5),
		Vector3(-23.0, 0.70, -15.0),
		Vector3(25.5, 0.85, -13.5),
		Vector3(23.0, 0.70, -15.0),
		Vector3(-12.0, 0.75, -15.8),
		Vector3(12.0, 0.75, -15.8),
		Vector3(0.0, 0.80, -16.2),
	]
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 1.25
	bush_mesh.height = 2.0
	for bpos: Vector3 in bush_positions:
		var bush := MeshInstance3D.new()
		bush.mesh = bush_mesh
		bush.material_override = bush_mat
		bush.position = bpos
		bush.scale = Vector3(1.2, 0.85, 1.0)
		parent.add_child(bush)


static func _oval_offset_point(s_centreline: float, radius: float) -> Vector2:
	# Maps uniform centreline progress s to the radially offset stadium point at given radius
	var straight_len: float = KartSim.STRAIGHT_HALF_LEN * 2.0
	var arc_len: float = PI * KartSim.TURN_RADIUS
	var perim: float = 2.0 * straight_len + 2.0 * arc_len
	var d: float = fposmod(s_centreline, perim)

	if d < straight_len:
		return Vector2(-KartSim.STRAIGHT_HALF_LEN + d, -radius)
	d -= straight_len

	if d < arc_len:
		var ang: float = -PI * 0.5 + (d / arc_len) * PI
		return Vector2(KartSim.STRAIGHT_HALF_LEN + cos(ang) * radius, sin(ang) * radius)
	d -= arc_len

	if d < straight_len:
		return Vector2(KartSim.STRAIGHT_HALF_LEN - d, radius)
	d -= straight_len

	var ang_w: float = PI * 0.5 + (d / arc_len) * PI
	return Vector2(-KartSim.STRAIGHT_HALF_LEN + cos(ang_w) * radius, sin(ang_w) * radius)


static func _add_quad_up(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color) -> void:
	_add_quad_up_vc(st, p0, p1, p2, p3, col, col, col, col)


static func _add_quad_up_vc(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	c0: Color,
	c1: Color,
	c2: Color,
	c3: Color
) -> void:
	var n := Vector3.UP
	st.set_normal(n)
	st.set_color(c0)
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_color(c1)
	st.add_vertex(p1)
	st.set_normal(n)
	st.set_color(c2)
	st.add_vertex(p2)

	st.set_normal(n)
	st.set_color(c0)
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_color(c2)
	st.add_vertex(p2)
	st.set_normal(n)
	st.set_color(c3)
	st.add_vertex(p3)


static func _add_quad_flat(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color) -> void:
	var n: Vector3 = (p2 - p0).cross(p1 - p0).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(p1)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(p2)

	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(p0)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(p2)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(p3)
