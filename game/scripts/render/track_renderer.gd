class_name TrackRenderer
extends Node3D

## Procedural 3D world and dynamic track renderer for Super Tux Kids (STK).
## Supports all 4 layouts across all 3 cheerful toy-box daylight themes:
##   - backyard (backyard_oval, backyard_figure8)
##   - sunny_park (sunny_park)
##   - toyroom (toyroom_circuit)
##
## Features zero overlapping 3D checkpoint text labels (clean ground strips +
## glowing light beacons), warm natural lighting with clean --ci-fast shadow
## toggle, STK / Tux penguin theme landmarks (infield Tux crest mat, animated
## 3D Tux penguins on the RC Driver's Stand, Start/Finish STK gantry banner),
## and per-frame dynamic syncing for checkpoints, spinning gift stars, animated
## boost chevron pads, knockable cones, party confetti patches, and RC Driving
## School lesson markers.

var current_track: TrackData = null
var fast_mode: bool = false

var _world_root: Node3D = null
var _sun_light: DirectionalLight3D = null
var _fill_light: DirectionalLight3D = null
var _world_env: WorldEnvironment = null

# Dynamic track element handles updated every frame in sync_world()
var _garage_door_bumper: MeshInstance3D = null
var _stand_world_pos: Vector3 = Vector3(0.0, 0.0, 16.8)
var _driver_heads: Array[Node3D] = []
var _driver_torsos: Array[Node3D] = []
var _fountain_rings: Array[MeshInstance3D] = []
var _fountain_droplets: Array[MeshInstance3D] = []

var _checkpoint_beacon_mats: Array[StandardMaterial3D] = []
var _checkpoint_strip_mats: Array[StandardMaterial3D] = []

var _boost_chevron_groups: Array[Array] = []  # Array of [mat0, mat1, mat2] per boost pad
var _boost_pad_nodes: Array[Node3D] = []

var _item_pad_root: Node3D = null
var _item_pad_nodes: Array[Dictionary] = []

var _coins_root: Node3D = null
var _coin_nodes: Array[Dictionary] = []

var _cones_root: Node3D = null
var _cone_nodes: Array[Node3D] = []
var _cone_scale: float = 1.0

var _confetti_root: Node3D = null
var _confetti_nodes: Array[Dictionary] = []

var _markers_root: Node3D = null
var _marker_pool: Dictionary = {}  # type_str -> Array[Dictionary]

# Cached procedural meshes and textures shared across dynamic pools / tracks
const _DRIVER_TORSO_BASE_Y: float = 0.44
var _star_mesh: ArrayMesh = null
var _confetti_cluster_mesh: ArrayMesh = null
var _penguin_beak_mesh: ArrayMesh = null
var _pennant_flag_mesh: ArrayMesh = null
var _stk_gantry_banner_tex: ImageTexture = null


func _init() -> void:
	name = "TrackRenderer"


## Return the active directional sunlight node (useful for inspection/testing).
func get_sun_light() -> DirectionalLight3D:
	return _sun_light


## Toggle fast software-CI mode (disables directional shadow rendering without changing layout).
func set_fast_mode(enabled: bool) -> void:
	fast_mode = enabled
	if _sun_light != null:
		_sun_light.shadow_enabled = not fast_mode


## Remove all built track nodes cleanly.
func clear_track() -> void:
	if _world_root != null:
		if _world_root.get_parent() == self:
			remove_child(_world_root)
		_world_root.queue_free()
		_world_root = null

	_sun_light = null
	_fill_light = null
	_world_env = null
	_garage_door_bumper = null
	_driver_heads.clear()
	_driver_torsos.clear()
	_fountain_rings.clear()
	_fountain_droplets.clear()
	_checkpoint_beacon_mats.clear()
	_checkpoint_strip_mats.clear()
	_boost_chevron_groups.clear()
	_boost_pad_nodes.clear()
	_item_pad_root = null
	_item_pad_nodes.clear()
	_coins_root = null
	_coin_nodes.clear()
	_cones_root = null
	_cone_nodes.clear()
	_confetti_root = null
	_confetti_nodes.clear()
	_markers_root = null
	_marker_pool.clear()


## Procedurally build the complete 3D track environment for any TrackData layout.
func build_track(track: TrackData, p_fast_mode: bool = false) -> void:
	clear_track()
	current_track = track
	fast_mode = p_fast_mode
	if current_track == null:
		return

	_ensure_shared_meshes()

	_world_root = Node3D.new()
	_world_root.name = "TrackWorld_%s" % current_track.track_id
	add_child(_world_root)

	_cone_scale = 1.18 if current_track.theme == "toyroom" else 1.0

	_build_environment_and_lighting(_world_root, current_track.theme)
	_build_theme_ground(_world_root, current_track)
	_build_road_ribbon(_world_root, current_track)
	_build_road_markings(_world_root, current_track)
	if current_track.has_crossover:
		_build_crossover_intersection(_world_root, current_track)

	_build_borders(_world_root, current_track)
	_build_checkpoints_and_gantry(_world_root, current_track)
	_build_boost_pads(_world_root, current_track)
	_build_drivers_stand(_world_root, current_track)
	_build_theme_props(_world_root, current_track)

	# Dynamic containers synced every frame
	_item_pad_root = Node3D.new()
	_item_pad_root.name = "ItemPads"
	_world_root.add_child(_item_pad_root)

	_coins_root = Node3D.new()
	_coins_root.name = "GoldCoins"
	_world_root.add_child(_coins_root)

	_cones_root = Node3D.new()
	_cones_root.name = "Cones"
	_world_root.add_child(_cones_root)

	_confetti_root = Node3D.new()
	_confetti_root.name = "ConfettiPatches"
	_world_root.add_child(_confetti_root)

	_markers_root = Node3D.new()
	_markers_root.name = "LessonMarkers"
	_world_root.add_child(_markers_root)

	# Pre-populate cones and item pads so even a freshly built scene looks populated before first sync
	_ensure_cone_pool(current_track.get_cones().size())
	var default_cones: Array[Vector2] = current_track.get_cones()
	for i: int in range(default_cones.size()):
		_cone_nodes[i].position = SimConstants.sim_to_world(default_cones[i], 0.0)


## Sync all dynamic track elements (checkpoints, gift stars, boost chevrons, cones,
## confetti patches, animated drivers/fountain, garage doorway, and tutorial markers).
func sync_world(world: RaceWorld, lesson_markers: Array = [], time_s: float = 0.0) -> void:
	if _world_root == null or world == null:
		return

	# 1. Sync garage bay doorway bumper visibility (opens seamlessly for Lesson 5 / Free Drive)
	if _garage_door_bumper != null and world.track != null:
		_garage_door_bumper.visible = not world.track.is_garage_bay_open()

	# 2. Update glowing checkpoint light beacons (neutral subtle white when disabled in non-lap tutorials;
	# otherwise emerald passed, pulsing gold next, soft white upcoming)
	var lead_human: KartPhysics.KartState = _find_primary_human(world)
	var cleared_count: int = lead_human.checkpoints_cleared if lead_human != null else 0
	var cp_pulse: float = 0.78 + 0.32 * sin(time_s * 6.0)
	for i: int in range(_checkpoint_beacon_mats.size()):
		var bmat: StandardMaterial3D = _checkpoint_beacon_mats[i]
		var smat: StandardMaterial3D = _checkpoint_strip_mats[i]
		if not world.checkpoints_enabled:
			bmat.albedo_color = Color(0.86, 0.89, 0.93)
			bmat.emission = Color(0.66, 0.72, 0.80)
			bmat.emission_energy_multiplier = 0.22
			if smat != null:
				smat.albedo_color = Color(0.84, 0.86, 0.90, 0.34)
		elif i < cleared_count:
			bmat.albedo_color = Color(0.08, 0.86, 0.36)
			bmat.emission = Color(0.08, 0.84, 0.34)
			bmat.emission_energy_multiplier = 1.9
			if smat != null:
				smat.albedo_color = Color(0.12, 0.82, 0.38, 0.78)
		elif i == cleared_count:
			bmat.albedo_color = Color(1.0, 0.82, 0.16)
			bmat.emission = Color(1.0, 0.72, 0.08)
			bmat.emission_energy_multiplier = 1.8 * cp_pulse
			if smat != null:
				smat.albedo_color = Color(1.0, 0.84, 0.22, 0.88)
		else:
			bmat.albedo_color = Color(0.88, 0.91, 0.95)
			bmat.emission = Color(0.70, 0.78, 0.88)
			bmat.emission_energy_multiplier = 0.35
			if smat != null:
				smat.albedo_color = Color(0.92, 0.90, 0.72, 0.56)

	# 3. Sync boost pad visibility from PowerupSystem.boost_pads_enabled and animate chevrons
	var show_boost_pads: bool = true
	if world.powerups != null:
		var bp_val: Variant = world.powerups.get("boost_pads_enabled")
		if bp_val is bool:
			show_boost_pads = bp_val as bool
		else:
			show_boost_pads = world.powerups.enabled
	for bnode: Node3D in _boost_pad_nodes:
		if bnode != null:
			bnode.visible = show_boost_pads

	if show_boost_pads:
		var wave_phase: float = fposmod(time_s * 4.5, 3.0)
		for grp: Array in _boost_chevron_groups:
			for c_idx: int in range(grp.size()):
				var cmat: StandardMaterial3D = grp[c_idx] as StandardMaterial3D
				var dist_wave: float = absf(fposmod(wave_phase - float(c_idx) + 1.5, 3.0) - 1.5)
				var boost_glow: float = clampf(1.0 - dist_wave * 0.85, 0.0, 1.0)
				var col: Color = Color(0.12, 0.84, 0.96).lerp(Color(1.0, 0.88, 0.22), boost_glow)
				cmat.albedo_color = col
				cmat.emission = col
				cmat.emission_energy_multiplier = lerpf(1.1, 2.8, boost_glow)

	# 4. Sync spinning golden gift stars over ItemPadState pads & spinning Gold Coins
	_sync_item_pads(world, time_s)
	_sync_gold_coins(world, time_s)

	# 5. Sync knockable orange-and-white safety cones
	_sync_cones(world.cones, time_s)

	# 6. Sync party ConfettiPatchState patches
	_sync_confetti_patches(world.powerups.confetti_patches, time_s)

	# 7. Sync tutorial lesson_markers (stop pads, gold stars, foam gates, garage pulse)
	_sync_lesson_markers(lesson_markers, time_s)

	# 8. Animate cheerful driver figures on the stand & Sunny Park central fountain
	_animate_stand_drivers(lead_human, time_s)
	_animate_fountain(time_s)


# ==============================================================================
# Environment and Warm Daylight Lighting
# ==============================================================================

func _build_environment_and_lighting(parent: Node3D, theme_name: String) -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	if theme_name == "toyroom":
		sky_mat.sky_top_color = Color(0.95, 0.90, 0.82)
		sky_mat.sky_horizon_color = Color(0.98, 0.94, 0.86)
		sky_mat.ground_bottom_color = Color(0.70, 0.54, 0.34)
		sky_mat.ground_horizon_color = Color(0.84, 0.72, 0.55)
	else:
		sky_mat.sky_top_color = Color(0.28, 0.62, 0.94)
		sky_mat.sky_horizon_color = Color(0.78, 0.91, 0.99)
		sky_mat.ground_bottom_color = Color(0.32, 0.50, 0.25)
		sky_mat.ground_horizon_color = Color(0.56, 0.74, 0.48)
	sky_mat.sun_angle_max = 20.0

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# Neutral-warm balanced ambient avoids both blue asphalt glare and GL Compatibility overexposure
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.94, 0.91, 0.85) if theme_name == "toyroom" else Color(0.90, 0.92, 0.88)
	env.ambient_light_energy = 0.36 if theme_name == "toyroom" else 0.32
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.86

	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	_world_env.environment = env
	parent.add_child(_world_env)

	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "SunLight"
	_sun_light.rotation_degrees = Vector3(-54.0, 32.0, 0.0)
	_sun_light.light_color = Color(1.0, 0.96, 0.89)
	_sun_light.light_energy = 0.92
	_sun_light.shadow_enabled = not fast_mode
	_sun_light.shadow_bias = 0.035
	_sun_light.shadow_normal_bias = 1.0
	_sun_light.shadow_opacity = 0.58
	_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun_light.directional_shadow_max_distance = 86.0
	parent.add_child(_sun_light)

	_fill_light = DirectionalLight3D.new()
	_fill_light.name = "FillLight"
	_fill_light.rotation_degrees = Vector3(-36.0, -142.0, 0.0)
	_fill_light.light_color = Color(0.88, 0.94, 1.0)
	_fill_light.light_energy = 0.14
	_fill_light.shadow_enabled = false
	parent.add_child(_fill_light)


# ==============================================================================
# Theme Ground Surfaces (Natural Lawn / Park Plaza / Honey-Oak Wood Planks)
# ==============================================================================

func _build_theme_ground(parent: Node3D, track: TrackData) -> void:
	match track.theme:
		"sunny_park":
			_build_mowed_lawn_plane(parent, 124.0, 92.0, Color.html("#437c3b"), Color.html("#4e8c44"), 0.0)
			_build_park_plaza_slab(parent, track)
		"toyroom":
			_build_toyroom_floor(parent)
		_:
			_build_mowed_lawn_plane(parent, 116.0, 86.0, Color.html("#427939"), Color.html("#4d8942"), 0.0)


func _build_mowed_lawn_plane(
	parent: Node3D,
	width: float,
	depth: float,
	col_a: Color,
	col_b: Color,
	y_elev: float
) -> void:
	var tex: ImageTexture = _make_mowed_grass_texture(col_a, col_b)
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, depth)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(width / 7.2, depth / 7.2, 1.0)
	mat.roughness = 0.96
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "MowedLawn"
	mi.mesh = pm
	mi.material_override = mat
	mi.position.y = y_elev
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_park_plaza_slab(parent: Node3D, track: TrackData) -> void:
	var plaza_w: float = track.arena_size.x + 6.5
	var plaza_d: float = track.arena_size.y + 6.5
	var tex: ImageTexture = _make_stone_plaza_texture()

	var pm := PlaneMesh.new()
	pm.size = Vector2(plaza_w, plaza_d)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(plaza_w / 3.2, plaza_d / 3.2, 1.0)
	mat.roughness = 0.91
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "ParkCourtyardPlaza"
	mi.mesh = pm
	mi.material_override = mat
	mi.position = Vector3(0.0, 0.012, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

	# Warm stone coping rim framing the courtyard slab
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color.html("#b9a282")
	rim_mat.roughness = 0.88
	var hw: float = plaza_w * 0.5
	var hd: float = plaza_d * 0.5
	_add_box(parent, Vector3(plaza_w + 0.8, 0.14, 0.45), Vector3(0.0, 0.07, -hd), rim_mat, false)
	_add_box(parent, Vector3(plaza_w + 0.8, 0.14, 0.45), Vector3(0.0, 0.07, hd), rim_mat, false)
	_add_box(parent, Vector3(0.45, 0.14, plaza_d + 0.8), Vector3(-hw, 0.07, 0.0), rim_mat, false)
	_add_box(parent, Vector3(0.45, 0.14, plaza_d + 0.8), Vector3(hw, 0.07, 0.0), rim_mat, false)


func _build_toyroom_floor(parent: Node3D) -> void:
	var tex: ImageTexture = _make_oak_planks_texture()
	var pm := PlaneMesh.new()
	pm.size = Vector2(116.0, 86.0)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(16.0, 12.0, 1.0)
	mat.roughness = 0.78
	mat.metallic = 0.0

	var mi := MeshInstance3D.new()
	mi.name = "ToyroomOakFloor"
	mi.mesh = pm
	mi.material_override = mat
	mi.position.y = 0.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


# ==============================================================================
# Road Ribbon, Markings, and Figure-8 Crossover Pad
# ==============================================================================

func _build_road_ribbon(parent: Node3D, track: TrackData) -> void:
	var n: int = track.spline_points.size()
	if n < 3:
		return

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var hw: float = track.road_half_width
	var base_y: float = 0.024
	var v_repeat_per_m: float = 0.22

	for i: int in range(n):
		var i1: int = (i + 1) % n
		var p0: Vector2 = track.spline_points[i]
		var p1: Vector2 = track.spline_points[i1]
		var t0: Vector2 = track.spline_tangents[i]
		var t1: Vector2 = track.spline_tangents[i1]
		var n0: Vector2 = Vector2(-t0.y, t0.x)
		var n1: Vector2 = Vector2(-t1.y, t1.x)

		# Subtle height offset on second half of Figure-8 avoids any Z-fighting before crossover pad
		var y0: float = base_y + (0.002 if (track.has_crossover and i >= n / 2) else 0.0)
		var y1: float = base_y + (0.002 if (track.has_crossover and i1 >= n / 2) else 0.0)

		var l0: Vector3 = SimConstants.sim_to_world(p0 + n0 * hw, y0)
		var r0: Vector3 = SimConstants.sim_to_world(p0 - n0 * hw, y0)
		var l1: Vector3 = SimConstants.sim_to_world(p1 + n1 * hw, y1)
		var r1: Vector3 = SimConstants.sim_to_world(p1 - n1 * hw, y1)

		var v0: float = track.spline_s[i] * v_repeat_per_m
		var v1: float = (track.total_length if i1 == 0 else track.spline_s[i1]) * v_repeat_per_m

		_add_quad_up_uv(st, l0, l1, r1, r0, Vector2(0.0, v0), Vector2(0.0, v1), Vector2(1.0, v1), Vector2(1.0, v0))

	var road_mat := StandardMaterial3D.new()
	if track.theme == "sunny_park":
		road_mat.albedo_texture = _make_park_road_texture()
		road_mat.roughness = 0.90
	elif track.theme == "toyroom":
		road_mat.albedo_texture = _make_asphalt_texture(Color.html("#353a44"), Color.html("#2c3039"))
		road_mat.roughness = 0.88
	else:
		# Rich matte charcoal asphalt with zero blue specular glare
		road_mat.albedo_texture = _make_asphalt_texture(Color.html("#31353c"), Color.html("#282c33"))
		road_mat.roughness = 0.92
	road_mat.metallic = 0.0
	road_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	road_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "RoadSurface"
	mi.mesh = st.commit()
	mi.material_override = road_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

	# Toyroom checkered play-mat north back straightaway
	if track.theme == "toyroom":
		_build_toyroom_checkered_back_straight(parent, track)


func _build_road_markings(parent: Node3D, track: TrackData) -> void:
	var n: int = track.spline_points.size()
	if n < 3:
		return

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var hw: float = track.road_half_width
	var y_edge: float = 0.031
	var y_dash: float = 0.032

	var edge_col: Color = Color(0.95, 0.94, 0.88) if track.theme == "sunny_park" else Color(0.94, 0.95, 0.97)
	var dash_col: Color = Color(0.94, 0.88, 0.68) if track.theme == "sunny_park" else Color(0.86, 0.89, 0.92)
	var edge_w: float = 0.17
	var edge_in: float = 0.09

	for i: int in range(n):
		var i1: int = (i + 1) % n
		var p0: Vector2 = track.spline_points[i]
		var p1: Vector2 = track.spline_points[i1]
		var mid: Vector2 = (p0 + p1) * 0.5

		# Keep Figure-8 crossover intersection free of cross-cutting edge lines
		if track.has_crossover and mid.distance_to(track.crossover_center) < track.crossover_radius * 0.96:
			continue

		var t0: Vector2 = track.spline_tangents[i]
		var t1: Vector2 = track.spline_tangents[i1]
		var n0: Vector2 = Vector2(-t0.y, t0.x)
		var n1: Vector2 = Vector2(-t1.y, t1.x)

		# Left edge stripe
		_add_quad_up_col(
			st,
			SimConstants.sim_to_world(p0 + n0 * (hw - edge_in), y_edge),
			SimConstants.sim_to_world(p1 + n1 * (hw - edge_in), y_edge),
			SimConstants.sim_to_world(p1 + n1 * (hw - edge_in - edge_w), y_edge),
			SimConstants.sim_to_world(p0 + n0 * (hw - edge_in - edge_w), y_edge),
			edge_col
		)
		# Right edge stripe
		_add_quad_up_col(
			st,
			SimConstants.sim_to_world(p0 - n0 * (hw - edge_in - edge_w), y_edge),
			SimConstants.sim_to_world(p1 - n1 * (hw - edge_in - edge_w), y_edge),
			SimConstants.sim_to_world(p1 - n1 * (hw - edge_in), y_edge),
			SimConstants.sim_to_world(p0 - n0 * (hw - edge_in), y_edge),
			edge_col
		)
		# Dashed centreline (2 segments on, 2 off for crisp legible dashes)
		if (i / 2) % 2 == 0:
			_add_quad_up_col(
				st,
				SimConstants.sim_to_world(p0 + n0 * 0.09, y_dash),
				SimConstants.sim_to_world(p1 + n1 * 0.09, y_dash),
				SimConstants.sim_to_world(p1 - n1 * 0.09, y_dash),
				SimConstants.sim_to_world(p0 - n0 * 0.09, y_dash),
				dash_col
			)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "RoadMarkings"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

	# Toyroom chalk directional arrows painted along the track
	if track.theme == "toyroom":
		_build_chalk_arrows(parent, track)


func _build_crossover_intersection(parent: Node3D, track: TrackData) -> void:
	# Clean flat diamond crossover pad covering the 90-degree Figure-8 crossing with zero Z-fighting
	var pad_size: float = track.road_width * 1.06
	var pm := PlaneMesh.new()
	pm.size = Vector2(pad_size, pad_size)

	var tex: ImageTexture = _make_crossover_texture()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.90
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "Figure8CrossoverPad"
	mi.mesh = pm
	mi.material_override = mat
	mi.position = SimConstants.sim_to_world(track.crossover_center, 0.034)
	mi.rotation.y = PI * 0.25
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_toyroom_checkered_back_straight(parent: Node3D, track: TrackData) -> void:
	var n: int = track.spline_points.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var hw: float = track.road_half_width - 0.30
	var y: float = 0.029
	var cols: int = 6
	var col_light := Color(0.88, 0.90, 0.93)
	var col_dark := Color(0.20, 0.23, 0.28)
	var added: bool = false

	for i: int in range(n):
		var p0: Vector2 = track.spline_points[i]
		# North back straight region where sim_y > 9.4
		if p0.y < 9.4:
			continue
		var i1: int = (i + 1) % n
		var p1: Vector2 = track.spline_points[i1]
		var t0: Vector2 = track.spline_tangents[i]
		var t1: Vector2 = track.spline_tangents[i1]
		var n0: Vector2 = Vector2(-t0.y, t0.x)
		var n1: Vector2 = Vector2(-t1.y, t1.x)

		for c: int in range(cols):
			var u0: float = lerpf(-hw, hw, float(c) / float(cols))
			var u1: float = lerpf(-hw, hw, float(c + 1) / float(cols))
			var sq_col: Color = col_light if (((i / 2) + c) % 2 == 0) else col_dark
			_add_quad_up_col(
				st,
				SimConstants.sim_to_world(p0 + n0 * u1, y),
				SimConstants.sim_to_world(p1 + n1 * u1, y),
				SimConstants.sim_to_world(p1 + n1 * u0, y),
				SimConstants.sim_to_world(p0 + n0 * u0, y),
				sq_col
			)
			added = true

	if not added:
		return

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.88
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "CheckeredBackStraight"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _build_chalk_arrows(parent: Node3D, track: TrackData) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var arrow_col := Color(0.98, 0.96, 0.86)
	var y: float = 0.035

	var arrow_progs: Array[float] = [0.08, 0.25, 0.37, 0.67, 0.83, 0.92]
	for prog: float in arrow_progs:
		var samp: TrackData.SplineSample = track.sample_at_progress(prog)
		var f: Vector2 = samp.tangent
		var l: Vector2 = samp.normal_left
		var c: Vector2 = samp.pos

		# Shaft
		_add_quad_up_col(
			st,
			SimConstants.sim_to_world(c - f * 0.9 + l * 0.24, y),
			SimConstants.sim_to_world(c + f * 0.2 + l * 0.24, y),
			SimConstants.sim_to_world(c + f * 0.2 - l * 0.24, y),
			SimConstants.sim_to_world(c - f * 0.9 - l * 0.24, y),
			arrow_col
		)
		# Arrowhead triangle
		_add_tri_up_col(
			st,
			SimConstants.sim_to_world(c + f * 0.15 + l * 0.68, y),
			SimConstants.sim_to_world(c + f * 1.15, y),
			SimConstants.sim_to_world(c + f * 0.15 - l * 0.68, y),
			arrow_col
		)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.86
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "ChalkArrows"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


# ==============================================================================
# Track Borders: Foam Rails / Teal-Yellow Kerbs / Toy Building Blocks with Studs
# ==============================================================================

func _build_borders(parent: Node3D, track: TrackData) -> void:
	var main_st := SurfaceTool.new()
	main_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var door_st := SurfaceTool.new()
	door_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_door_blocks: bool = false

	var garage: Dictionary = track.get_garage_bay()
	var garage_enabled: bool = bool(garage.get("enabled", false))
	var g_center: Vector2 = garage.get("center", Vector2.ZERO) as Vector2
	var g_size: Vector2 = garage.get("size", Vector2.ZERO) as Vector2
	var g_min_x: float = g_center.x - g_size.x * 0.5 - 0.15
	var g_max_x: float = g_center.x + g_size.x * 0.5 + 0.15

	var meta: Dictionary = track.get_theme_metadata()
	var border_style: String = String(meta.get("border_style", "foam_rails"))

	var block_len: float = 1.65 if border_style == "blocks" else 1.50
	var seg_count: int = clampi(int(round(track.total_length / block_len)), 36, 96)
	var rail_offset: float = track.road_half_width + (0.34 if border_style == "blocks" else 0.28)

	var toy_colors: Array[Color] = [
		Color.html("#e93932"),  # Primary Red
		Color.html("#2278e8"),  # Primary Blue
		Color.html("#f8c81e"),  # Primary Yellow
		Color.html("#28b54c"),  # Primary Green
	]

	for side_sign: float in [-1.0, 1.0]:
		for i: int in range(seg_count):
			var s0: float = (float(i) / float(seg_count)) * track.total_length
			var s1: float = (float(i + 1) / float(seg_count)) * track.total_length
			var sm0: TrackData.SplineSample = track.sample_point(s0)
			var sm1: TrackData.SplineSample = track.sample_point(s1)

			var p0: Vector2 = sm0.pos + sm0.normal_left * (side_sign * rail_offset)
			var p1: Vector2 = sm1.pos + sm1.normal_left * (side_sign * rail_offset)
			var mid: Vector2 = (p0 + p1) * 0.5

			# Skip border blocks that intrude into the playable corridor (handles Figure-8 crossover cleanly!)
			if track.has_crossover:
				var proj_m: TrackData.ProjectionResult = track.project_point(mid)
				var proj_0: TrackData.ProjectionResult = track.project_point(p0)
				var proj_1: TrackData.ProjectionResult = track.project_point(p1)
				if proj_m.corridor_sdf < 0.14 or proj_0.corridor_sdf < 0.04 or proj_1.corridor_sdf < 0.04:
					continue

			var is_garage_door: bool = false
			if garage_enabled and side_sign < 0.0 and mid.y < -11.5:
				if mid.x >= g_min_x and mid.x <= g_max_x:
					is_garage_door = true

			var target_st: SurfaceTool = door_st if is_garage_door else main_st
			if is_garage_door:
				has_door_blocks = true

			if border_style == "blocks":
				var bcol: Color = toy_colors[(i + (1 if side_sign > 0.0 else 0)) % toy_colors.size()]
				_append_toy_block_with_studs(target_st, p0, p1, 0.62, 0.64, bcol)
			elif border_style == "teal_yellow_kerbs":
				var kcol: Color = Color.html("#14a4a8") if (i % 2 == 0) else Color.html("#f8ca22")
				_append_bevelled_bumper(target_st, p0, p1, 0.48, 0.44, kcol)
			else:
				var fcol: Color = Color.html("#e4322e") if (i % 2 == 0) else Color.html("#f5f6f8")
				_append_bevelled_bumper(target_st, p0, p1, 0.48, 0.48, fcol)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.42 if border_style == "blocks" else 0.56
	mat.metallic = 0.04

	var main_mi := MeshInstance3D.new()
	main_mi.name = "TrackBorders"
	main_mi.mesh = main_st.commit()
	main_mi.material_override = mat
	main_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(main_mi)

	if has_door_blocks:
		_garage_door_bumper = MeshInstance3D.new()
		_garage_door_bumper.name = "GarageDoorBumper"
		_garage_door_bumper.mesh = door_st.commit()
		_garage_door_bumper.material_override = mat
		_garage_door_bumper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_garage_door_bumper.visible = not track.is_garage_bay_open()
		parent.add_child(_garage_door_bumper)


func _append_bevelled_bumper(
	st: SurfaceTool,
	p0_2d: Vector2,
	p1_2d: Vector2,
	width: float,
	height: float,
	col: Color
) -> void:
	var seg: Vector2 = p1_2d - p0_2d
	var seg_len: float = seg.length()
	if seg_len < 0.12:
		return
	var dir2: Vector2 = seg / seg_len
	var n2: Vector2 = Vector2(-dir2.y, dir2.x)
	var inset: float = minf(0.045, seg_len * 0.12)
	var a2: Vector2 = p0_2d + dir2 * inset
	var b2: Vector2 = p1_2d - dir2 * inset

	var hw: float = width * 0.5
	var top_hw: float = width * 0.34

	var a_in_bot: Vector3 = SimConstants.sim_to_world(a2 - n2 * hw, 0.0)
	var a_out_bot: Vector3 = SimConstants.sim_to_world(a2 + n2 * hw, 0.0)
	var b_in_bot: Vector3 = SimConstants.sim_to_world(b2 - n2 * hw, 0.0)
	var b_out_bot: Vector3 = SimConstants.sim_to_world(b2 + n2 * hw, 0.0)

	var a_in_top: Vector3 = SimConstants.sim_to_world(a2 - n2 * top_hw, height)
	var a_out_top: Vector3 = SimConstants.sim_to_world(a2 + n2 * top_hw, height)
	var b_in_top: Vector3 = SimConstants.sim_to_world(b2 - n2 * top_hw, height)
	var b_out_top: Vector3 = SimConstants.sim_to_world(b2 + n2 * top_hw, height)

	_add_quad_flat(st, a_in_top, a_out_top, b_out_top, b_in_top, col)
	_add_quad_flat(st, a_out_top, a_out_bot, b_out_bot, b_out_top, col * 0.91)
	_add_quad_flat(st, b_in_top, b_in_bot, a_in_bot, a_in_top, col * 0.91)
	_add_quad_flat(st, a_in_top, a_in_bot, a_out_bot, a_out_top, col * 0.84)
	_add_quad_flat(st, b_out_top, b_out_bot, b_in_bot, b_in_top, col * 0.84)


func _append_toy_block_with_studs(
	st: SurfaceTool,
	p0_2d: Vector2,
	p1_2d: Vector2,
	width: float,
	height: float,
	col: Color
) -> void:
	var seg: Vector2 = p1_2d - p0_2d
	var seg_len: float = seg.length()
	if seg_len < 0.16:
		return
	var dir2: Vector2 = seg / seg_len
	var n2: Vector2 = Vector2(-dir2.y, dir2.x)
	var inset: float = minf(0.05, seg_len * 0.10)
	var a2: Vector2 = p0_2d + dir2 * inset
	var b2: Vector2 = p1_2d - dir2 * inset
	var hw: float = width * 0.5

	var a_in_bot: Vector3 = SimConstants.sim_to_world(a2 - n2 * hw, 0.0)
	var a_out_bot: Vector3 = SimConstants.sim_to_world(a2 + n2 * hw, 0.0)
	var b_in_bot: Vector3 = SimConstants.sim_to_world(b2 - n2 * hw, 0.0)
	var b_out_bot: Vector3 = SimConstants.sim_to_world(b2 + n2 * hw, 0.0)

	var a_in_top: Vector3 = SimConstants.sim_to_world(a2 - n2 * hw, height)
	var a_out_top: Vector3 = SimConstants.sim_to_world(a2 + n2 * hw, height)
	var b_in_top: Vector3 = SimConstants.sim_to_world(b2 - n2 * hw, height)
	var b_out_top: Vector3 = SimConstants.sim_to_world(b2 + n2 * hw, height)

	# Block brick body
	_add_quad_flat(st, a_in_top, a_out_top, b_out_top, b_in_top, col)
	_add_quad_flat(st, a_out_top, a_out_bot, b_out_bot, b_out_top, col * 0.90)
	_add_quad_flat(st, b_in_top, b_in_bot, a_in_bot, a_in_top, col * 0.90)
	_add_quad_flat(st, a_in_top, a_in_bot, a_out_bot, a_out_top, col * 0.82)
	_add_quad_flat(st, b_out_top, b_out_bot, b_in_bot, b_in_top, col * 0.82)

	# Circular interlocking studs on top of each building block!
	var stud_r: float = minf(width * 0.28, seg_len * 0.17)
	var stud_h: float = 0.14
	var stud_fracs: Array[float] = [0.28, 0.72]
	if seg_len <= 0.7:
		stud_fracs = [0.5]
	for frac: float in stud_fracs:
		var stud_2d: Vector2 = a2.lerp(b2, frac)
		var stud_base: Vector3 = SimConstants.sim_to_world(stud_2d, height)
		_append_cylinder_stud(st, stud_base, stud_r, stud_h, 8, col * 1.05)


func _append_cylinder_stud(
	st: SurfaceTool,
	base_center: Vector3,
	radius: float,
	height: float,
	sides: int,
	col: Color
) -> void:
	var top_center: Vector3 = base_center + Vector3(0.0, height, 0.0)
	var side_col: Color = col * 0.88
	for k: int in range(sides):
		var a0: float = (float(k) / float(sides)) * TAU
		var a1: float = (float(k + 1) / float(sides)) * TAU
		var o0 := Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var o1 := Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var b0: Vector3 = base_center + o0
		var b1: Vector3 = base_center + o1
		var t0: Vector3 = top_center + o0
		var t1: Vector3 = top_center + o1

		# Top disc triangle (CW from +Y)
		_add_tri_up_col(st, top_center, t0, t1, col)
		# Outer cylinder wall quad
		_add_quad_flat(st, t0, b0, b1, t1, side_col)


# ==============================================================================
# Checkpoints, Start/Finish Line, and Start Gantry (Zero Overlapping 3D Labels!)
# ==============================================================================

func _build_checkpoints_and_gantry(parent: Node3D, track: TrackData) -> void:
	var cps: Array[TrackData.CheckpointDef] = track.get_checkpoints()
	_checkpoint_beacon_mats.clear()
	_checkpoint_strip_mats.clear()

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.16, 0.20, 0.26)
	post_mat.roughness = 0.55

	var collar_mat := StandardMaterial3D.new()
	collar_mat.albedo_color = Color(0.95, 0.96, 0.98)
	collar_mat.roughness = 0.45

	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.14
	post_mesh.bottom_radius = 0.19
	post_mesh.height = 1.15
	post_mesh.radial_segments = 12

	var orb_mesh := SphereMesh.new()
	orb_mesh.radius = 0.26
	orb_mesh.height = 0.52
	orb_mesh.radial_segments = 14
	orb_mesh.rings = 10

	var check_tex: ImageTexture = _make_checkered_texture(4, 14)

	for cp: TrackData.CheckpointDef in cps:
		var beacon_mat := StandardMaterial3D.new()
		beacon_mat.albedo_color = Color(0.90, 0.93, 0.97)
		beacon_mat.emission_enabled = true
		beacon_mat.emission = Color(0.80, 0.86, 0.94)
		beacon_mat.emission_energy_multiplier = 0.6
		beacon_mat.roughness = 0.24
		_checkpoint_beacon_mats.append(beacon_mat)

		var yaw_world: float = SimConstants.sim_yaw_to_world_rot_y(atan2(cp.forward.y, cp.forward.x))
		var left_n: Vector2 = Vector2(-cp.forward.y, cp.forward.x)

		if cp.is_lap_line:
			_checkpoint_strip_mats.append(null)
			# Crisp checkered Start/Finish strip flush across road
			var sf_plane := PlaneMesh.new()
			sf_plane.size = Vector2(track.road_width - 0.14, 1.35)
			var sf_mat := StandardMaterial3D.new()
			sf_mat.albedo_texture = check_tex
			sf_mat.roughness = 0.78
			sf_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			var sf_mi := MeshInstance3D.new()
			sf_mi.name = "StartFinishLine"
			sf_mi.mesh = sf_plane
			sf_mi.material_override = sf_mat
			sf_mi.position = SimConstants.sim_to_world(cp.center, 0.036)
			sf_mi.rotation.y = yaw_world
			sf_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(sf_mi)

			# Cheerful slim start gantry flanking the Start/Finish line
			_build_start_gantry(parent, cp, track.road_half_width, beacon_mat, check_tex)
		else:
			# Crisp coloured ground checkpoint strip (no floating 3D label clutter!)
			var strip_mat := StandardMaterial3D.new()
			strip_mat.albedo_color = Color(0.96, 0.90, 0.56, 0.72)
			strip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			strip_mat.roughness = 0.78
			strip_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			_checkpoint_strip_mats.append(strip_mat)

			var strip_plane := PlaneMesh.new()
			strip_plane.size = Vector2(track.road_width - 0.24, 0.44)
			var strip_mi := MeshInstance3D.new()
			strip_mi.name = "CheckpointStrip_%d" % cp.id
			strip_mi.mesh = strip_plane
			strip_mi.material_override = strip_mat
			strip_mi.position = SimConstants.sim_to_world(cp.center, 0.035)
			strip_mi.rotation.y = yaw_world
			strip_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(strip_mi)

			# Two glowing light beacons on sleek poles outside left & right road edges
			var pylon_offset: float = track.road_half_width + 0.78
			for side_s: float in [-1.0, 1.0]:
				var p_2d: Vector2 = cp.center + left_n * (side_s * pylon_offset)
				var pole_root := Node3D.new()
				pole_root.name = "CP%d_Beacon_%s" % [cp.id, "L" if side_s > 0.0 else "R"]
				pole_root.position = SimConstants.sim_to_world(p_2d, 0.0)
				parent.add_child(pole_root)

				var post := MeshInstance3D.new()
				post.mesh = post_mesh
				post.material_override = post_mat
				post.position.y = 0.575
				pole_root.add_child(post)

				var ring := CylinderMesh.new()
				ring.top_radius = 0.165
				ring.bottom_radius = 0.165
				ring.height = 0.16
				var ring_mi := MeshInstance3D.new()
				ring_mi.mesh = ring
				ring_mi.material_override = collar_mat
				ring_mi.position.y = 0.88
				pole_root.add_child(ring_mi)

				var orb := MeshInstance3D.new()
				orb.mesh = orb_mesh
				orb.material_override = beacon_mat
				orb.position.y = 1.32
				pole_root.add_child(orb)


func _build_start_gantry(
	parent: Node3D,
	cp: TrackData.CheckpointDef,
	road_half_w: float,
	beacon_mat: StandardMaterial3D,
	check_tex: ImageTexture
) -> void:
	var gantry := Node3D.new()
	gantry.name = "StartGantry"
	gantry.position = SimConstants.sim_to_world(cp.center, 0.0)
	gantry.rotation.y = SimConstants.sim_yaw_to_world_rot_y(atan2(cp.forward.y, cp.forward.x))
	parent.add_child(gantry)

	var span_half: float = road_half_w + 0.86
	var pillar_h: float = 2.60

	var red_mat := StandardMaterial3D.new()
	red_mat.albedo_color = Color.html("#e4322e")
	red_mat.roughness = 0.44

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.96, 0.96, 0.98)
	white_mat.roughness = 0.44

	var banner_mat := StandardMaterial3D.new()
	banner_mat.albedo_texture = check_tex
	banner_mat.roughness = 0.55

	# Two flanking striped pillars (placed outside borders along local X)
	for sx: float in [-span_half, span_half]:
		_add_box(gantry, Vector3(0.36, 0.34, 0.36), Vector3(sx, 0.17, 0.0), white_mat, true)
		_add_box(gantry, Vector3(0.26, pillar_h, 0.26), Vector3(sx, pillar_h * 0.5, 0.0), red_mat, true)
		_add_box(gantry, Vector3(0.29, 0.40, 0.29), Vector3(sx, 1.45, 0.0), white_mat, false)

		var orb_m := SphereMesh.new()
		orb_m.radius = 0.26
		orb_m.height = 0.52
		var orb := MeshInstance3D.new()
		orb.mesh = orb_m
		orb.material_override = beacon_mat
		orb.position = Vector3(sx, pillar_h + 0.34, 0.0)
		gantry.add_child(orb)

	# Slim overhead checkered gantry crossbar (keeps karts below 100% readable!)
	_add_box(gantry, Vector3(span_half * 2.0 + 0.4, 0.34, 0.18), Vector3(0.0, pillar_h - 0.12, 0.0), banner_mat, true)
	_add_box(gantry, Vector3(span_half * 2.0 + 0.5, 0.08, 0.24), Vector3(0.0, pillar_h + 0.08, 0.0), red_mat, false)

	# High, ultra-slim STK + Tux emblem crest sign centered above crossbar
	# (Z depth = 0.10 < 0.24 cap width, so zero extra overhead track occlusion!)
	var gold_trim_mat := StandardMaterial3D.new()
	gold_trim_mat.albedo_color = Color.html("#facc15")
	gold_trim_mat.roughness = 0.38

	var stk_blue_mat := StandardMaterial3D.new()
	stk_blue_mat.albedo_color = Color.html("#1d5bd6")
	stk_blue_mat.roughness = 0.42

	var sign_y: float = pillar_h + 0.50
	for strut_x: float in [-0.76, 0.76]:
		_add_box(gantry, Vector3(0.10, 0.16, 0.10), Vector3(strut_x, pillar_h + 0.14, 0.0), red_mat, false)

	_add_box(gantry, Vector3(2.36, 0.74, 0.10), Vector3(0.0, sign_y, 0.0), gold_trim_mat, false)

	if _stk_gantry_banner_tex != null:
		var stk_face_mat := StandardMaterial3D.new()
		stk_face_mat.albedo_texture = _stk_gantry_banner_tex
		stk_face_mat.emission_enabled = true
		stk_face_mat.emission_texture = _stk_gantry_banner_tex
		stk_face_mat.emission_energy_multiplier = 0.16
		stk_face_mat.roughness = 0.52
		stk_face_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

		var banner_quad := QuadMesh.new()
		banner_quad.size = Vector2(2.24, 0.66)

		# Front face (+Z, facing approaching karts driving in local -Z)
		var front_mi := MeshInstance3D.new()
		front_mi.name = "StkGantryBannerFront"
		front_mi.mesh = banner_quad
		front_mi.material_override = stk_face_mat
		front_mi.position = Vector3(0.0, sign_y, 0.056)
		front_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gantry.add_child(front_mi)

		# Back face (-Z, rotated PI so lettering reads cleanly left-to-right from behind too)
		var back_mi := MeshInstance3D.new()
		back_mi.name = "StkGantryBannerBack"
		back_mi.mesh = banner_quad
		back_mi.material_override = stk_face_mat
		back_mi.position = Vector3(0.0, sign_y, -0.056)
		back_mi.rotation.y = PI
		back_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gantry.add_child(back_mi)

	# Festive ultra-thin STK triangular pennants flanking the central crest board
	var pole_m := CylinderMesh.new()
	pole_m.top_radius = 0.022
	pole_m.bottom_radius = 0.026
	pole_m.height = 0.56
	pole_m.radial_segments = 8

	var finial_m := SphereMesh.new()
	finial_m.radius = 0.044
	finial_m.height = 0.088
	finial_m.radial_segments = 8
	finial_m.rings = 6

	var inner_x: float = lerpf(1.36, span_half - 0.42, 0.25)
	var outer_x: float = lerpf(1.36, span_half - 0.42, 0.72)
	var pennant_xs: Array[float] = [inner_x, outer_x]

	for side_s: float in [-1.0, 1.0]:
		for p_idx: int in range(pennant_xs.size()):
			var px: float = side_s * pennant_xs[p_idx]
			var pole_mi := MeshInstance3D.new()
			pole_mi.mesh = pole_m
			pole_mi.material_override = white_mat
			pole_mi.position = Vector3(px, pillar_h + 0.38, 0.0)
			pole_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			gantry.add_child(pole_mi)

			var finial_mi := MeshInstance3D.new()
			finial_mi.mesh = finial_m
			finial_mi.material_override = gold_trim_mat
			finial_mi.position = Vector3(px, pillar_h + 0.67, 0.0)
			finial_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			gantry.add_child(finial_mi)

			if _pennant_flag_mesh != null:
				var flag_mi := MeshInstance3D.new()
				flag_mi.mesh = _pennant_flag_mesh
				flag_mi.material_override = gold_trim_mat if (p_idx == 0) else stk_blue_mat
				flag_mi.position = Vector3(px, pillar_h + 0.49, 0.0)
				flag_mi.rotation.y = 0.0 if (side_s > 0.0) else PI
				flag_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				gantry.add_child(flag_mi)


# ==============================================================================
# Animated Boost Chevron Pads
# ==============================================================================

func _build_boost_pads(parent: Node3D, track: TrackData) -> void:
	_boost_chevron_groups.clear()
	_boost_pad_nodes.clear()
	var boost_pads: Array[TrackData.PadDef] = track.get_boost_pads()
	if boost_pads.is_empty():
		return

	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.10, 0.14, 0.20, 0.85)
	base_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	base_mat.roughness = 0.7

	var chev_mesh: ArrayMesh = _make_chevron_mesh(1.35, 0.52, 0.20)

	for bpad: TrackData.PadDef in boost_pads:
		var root := Node3D.new()
		root.name = "BoostPad_%d" % bpad.id
		root.position = SimConstants.sim_to_world(bpad.pos, 0.036)
		root.rotation.y = SimConstants.sim_yaw_to_world_rot_y(bpad.yaw)
		parent.add_child(root)

		var plate := PlaneMesh.new()
		plate.size = Vector2(1.95, 2.55)
		var plate_mi := MeshInstance3D.new()
		plate_mi.mesh = plate
		plate_mi.material_override = base_mat
		plate_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(plate_mi)

		var mats: Array[StandardMaterial3D] = []
		var z_offsets: Array[float] = [0.68, 0.0, -0.68]
		for z_off: float in z_offsets:
			var cmat := StandardMaterial3D.new()
			cmat.albedo_color = Color(0.15, 0.88, 0.98)
			cmat.emission_enabled = true
			cmat.emission = Color(0.15, 0.88, 0.98)
			cmat.emission_energy_multiplier = 1.8
			cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mats.append(cmat)

			var cmi := MeshInstance3D.new()
			cmi.mesh = chev_mesh
			cmi.material_override = cmat
			cmi.position = Vector3(0.0, 0.008, z_off)
			cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(cmi)

		_boost_pad_nodes.append(root)
		_boost_chevron_groups.append(mats)


# ==============================================================================
# Timber RC Driver's Stand + Two Animated 3D Tux Penguins with RC Transmitters
# ==============================================================================

func _build_drivers_stand(parent: Node3D, track: TrackData) -> void:
	_driver_heads.clear()
	_driver_torsos.clear()

	var stand_sim: Vector2 = track.driver_stand_pos
	# Shift slightly east on Backyard Oval so the south-west Driveway Garage Bay has clean clearance
	var deck_w: float = 9.0
	if track.track_id == "backyard_oval":
		stand_sim = Vector2(2.2, -16.6)
		deck_w = 8.4

	var stand := Node3D.new()
	stand.name = "DriversStand"
	_stand_world_pos = SimConstants.sim_to_world(stand_sim, 0.0)
	stand.position = _stand_world_pos
	parent.add_child(stand)

	var wood_deck_mat := StandardMaterial3D.new()
	wood_deck_mat.albedo_color = Color.html("#9c6638") if track.theme != "toyroom" else Color.html("#2f6fd4")
	wood_deck_mat.roughness = 0.74

	var wood_dark_mat := StandardMaterial3D.new()
	wood_dark_mat.albedo_color = Color.html("#693e1d") if track.theme != "toyroom" else Color.html("#daa918")
	wood_dark_mat.roughness = 0.82

	var deck_d: float = 2.35
	var deck_h: float = 1.40

	# Timber platform planks
	for i: int in range(5):
		var z_off: float = -deck_d * 0.5 + (float(i) + 0.5) * (deck_d / 5.0)
		_add_box(stand, Vector3(deck_w, 0.18, (deck_d / 5.0) - 0.03), Vector3(0.0, deck_h, z_off), wood_deck_mat, true)

	# 8 support posts extending up into the safety railing
	var half_w: float = deck_w * 0.46
	var post_xs: Array[float] = [-half_w, -half_w * 0.34, half_w * 0.34, half_w]
	for px: float in post_xs:
		for pz: float in [-deck_d * 0.45, deck_d * 0.45]:
			_add_box(stand, Vector3(0.20, deck_h + 1.02, 0.20), Vector3(px, (deck_h + 1.02) * 0.5, pz), wood_dark_mat, true)

	# Safety handrails facing track (-Z) and back (+Z)
	for rail_y: float in [deck_h + 0.52, deck_h + 0.96]:
		_add_box(stand, Vector3(deck_w, 0.11, 0.14), Vector3(0.0, rail_y, -deck_d * 0.45), wood_deck_mat, true)
		_add_box(stand, Vector3(deck_w, 0.11, 0.14), Vector3(0.0, rail_y, deck_d * 0.45), wood_deck_mat, false)
		_add_box(stand, Vector3(0.14, 0.11, deck_d * 0.92), Vector3(-half_w, rail_y, 0.0), wood_deck_mat, false)

	# Side wooden entry steps on east end
	for s: int in range(3):
		_add_box(
			stand,
			Vector3(0.65, 0.16, 1.35),
			Vector3(deck_w * 0.5 + 0.34 + float(s) * 0.48, deck_h - 0.38 * float(s + 1), 0.0),
			wood_deck_mat,
			true
		)

	# Two animated 3D Tux penguins standing at the rail holding mini RC transmitters!
	_build_driver_figure(stand, -1.65, deck_h + 0.09, Color.html("#e4322e"), Color.html("#facc15"), Color.html("#ffffff"))
	_build_driver_figure(stand, 1.65, deck_h + 0.09, Color.html("#0ea5e9"), Color.html("#e4322e"), Color.html("#facc15"))


func _build_driver_figure(
	stand: Node3D,
	x_pos: float,
	floor_y: float,
	scarf_col: Color,
	cap_col: Color,
	trim_col: Color
) -> void:
	var fig := Node3D.new()
	fig.name = "TuxStandDriver_%s" % ("L" if x_pos < 0.0 else "R")
	fig.position = Vector3(x_pos, floor_y, -0.44)
	stand.add_child(fig)

	var feather_mat := StandardMaterial3D.new()
	feather_mat.albedo_color = Color(0.08, 0.10, 0.14)
	feather_mat.roughness = 0.24
	feather_mat.metallic = 0.08

	var belly_mat := StandardMaterial3D.new()
	belly_mat.albedo_color = Color(0.97, 0.98, 1.0)
	belly_mat.roughness = 0.44

	var orange_mat := StandardMaterial3D.new()
	orange_mat.albedo_color = Color.html("#ff6d0a")
	orange_mat.roughness = 0.36

	var scarf_mat := StandardMaterial3D.new()
	scarf_mat.albedo_color = scarf_col
	scarf_mat.roughness = 0.56

	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = cap_col
	cap_mat.roughness = 0.40

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = trim_col
	trim_mat.roughness = 0.42

	var pupil_mat := StandardMaterial3D.new()
	pupil_mat.albedo_color = Color(0.05, 0.06, 0.09)
	pupil_mat.roughness = 0.12

	var glint_mat := StandardMaterial3D.new()
	glint_mat.albedo_color = Color(1.0, 1.0, 1.0)
	glint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var radio_mat := StandardMaterial3D.new()
	radio_mat.albedo_color = Color(0.14, 0.17, 0.22)
	radio_mat.roughness = 0.38

	var screen_mat := StandardMaterial3D.new()
	screen_mat.albedo_color = Color(0.22, 0.86, 0.96)
	screen_mat.emission_enabled = true
	screen_mat.emission = Color(0.18, 0.78, 0.92)
	screen_mat.emission_energy_multiplier = 0.75
	screen_mat.roughness = 0.25

	var stick_left_mat := StandardMaterial3D.new()
	stick_left_mat.albedo_color = SimConstants.ARC_LEFT_COLOR
	stick_left_mat.roughness = 0.35

	var stick_right_mat := StandardMaterial3D.new()
	stick_right_mat.albedo_color = SimConstants.ARC_RIGHT_COLOR
	stick_right_mat.roughness = 0.35

	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.84, 0.87, 0.92)
	metal_mat.metallic = 0.6
	metal_mat.roughness = 0.25

	# Little orange webbed penguin feet planted squarely on the timber deck
	for foot_side: float in [-1.0, 1.0]:
		var foot := Node3D.new()
		foot.position = Vector3(foot_side * 0.15, 0.0, -0.06)
		foot.rotation.y = -foot_side * 0.24
		fig.add_child(foot)

		_add_box(foot, Vector3(0.13, 0.055, 0.15), Vector3(0.0, 0.028, 0.02), orange_mat, false)
		_add_box(foot, Vector3(0.20, 0.028, 0.15), Vector3(0.0, 0.016, -0.09), orange_mat, false)
		for toe_i: int in range(-1, 2):
			var toe_mi: MeshInstance3D = _add_box(
				foot,
				Vector3(0.056, 0.044, 0.16),
				Vector3(float(toe_i) * 0.062, 0.024, -0.10),
				orange_mat,
				false
			)
			toe_mi.rotation.y = -float(toe_i) * 0.26

	# Plump penguin torso pivot (gently bobs and sways in _animate_stand_drivers)
	var torso_pivot := Node3D.new()
	torso_pivot.position = Vector3(0.0, _DRIVER_TORSO_BASE_Y, 0.0)
	fig.add_child(torso_pivot)
	_driver_torsos.append(torso_pivot)

	# Glossy black plump penguin body
	var body_sphere := SphereMesh.new()
	body_sphere.radius = 0.34
	body_sphere.height = 0.84
	body_sphere.radial_segments = 16
	body_sphere.rings = 12
	var body_mi := MeshInstance3D.new()
	body_mi.mesh = body_sphere
	body_mi.material_override = feather_mat
	body_mi.position = Vector3(0.0, 0.04, 0.0)
	body_mi.scale = Vector3(1.06, 1.0, 0.96)
	torso_pivot.add_child(body_mi)

	# Cute little black penguin tail feather nub at back (+Z)
	var tail_mi: MeshInstance3D = _add_box(
		torso_pivot,
		Vector3(0.15, 0.075, 0.17),
		Vector3(0.0, -0.21, 0.29),
		feather_mat,
		false
	)
	tail_mi.rotation_degrees.x = 24.0

	# Snowy white penguin belly oval hugging the front (-Z)
	var belly_sphere := SphereMesh.new()
	belly_sphere.radius = 0.28
	belly_sphere.height = 0.66
	belly_sphere.radial_segments = 14
	belly_sphere.rings = 10
	var belly_mi := MeshInstance3D.new()
	belly_mi.mesh = belly_sphere
	belly_mi.material_override = belly_mat
	belly_mi.position = Vector3(0.0, 0.02, -0.175)
	belly_mi.scale = Vector3(1.02, 0.98, 0.65)
	torso_pivot.add_child(belly_mi)

	# Coloured racing scarf around neck with crisp racing stripe + fluttering tails
	var scarf_cyl := CylinderMesh.new()
	scarf_cyl.top_radius = 0.235
	scarf_cyl.bottom_radius = 0.275
	scarf_cyl.height = 0.125
	scarf_cyl.radial_segments = 16
	var scarf_mi := MeshInstance3D.new()
	scarf_mi.mesh = scarf_cyl
	scarf_mi.material_override = scarf_mat
	scarf_mi.position = Vector3(0.0, 0.39, 0.0)
	torso_pivot.add_child(scarf_mi)

	var stripe_cyl := CylinderMesh.new()
	stripe_cyl.top_radius = 0.262
	stripe_cyl.bottom_radius = 0.270
	stripe_cyl.height = 0.032
	stripe_cyl.radial_segments = 16
	var stripe_mi := MeshInstance3D.new()
	stripe_mi.mesh = stripe_cyl
	stripe_mi.material_override = trim_mat
	stripe_mi.position = Vector3(0.0, 0.39, 0.0)
	torso_pivot.add_child(stripe_mi)

	var knot_m := SphereMesh.new()
	knot_m.radius = 0.062
	knot_m.height = 0.12
	knot_m.radial_segments = 10
	knot_m.rings = 6
	var knot_mi := MeshInstance3D.new()
	knot_mi.mesh = knot_m
	knot_mi.material_override = scarf_mat
	knot_mi.position = Vector3(-0.17, 0.38, -0.17)
	torso_pivot.add_child(knot_mi)

	var tail_scarf_a: MeshInstance3D = _add_box(
		torso_pivot,
		Vector3(0.10, 0.038, 0.30),
		Vector3(-0.21, 0.32, 0.15),
		scarf_mat,
		false
	)
	tail_scarf_a.rotation_degrees = Vector3(-24.0, -18.0, 8.0)
	var tail_scarf_b: MeshInstance3D = _add_box(
		torso_pivot,
		Vector3(0.085, 0.034, 0.22),
		Vector3(-0.13, 0.26, 0.21),
		trim_mat,
		false
	)
	tail_scarf_b.rotation_degrees = Vector3(-30.0, -8.0, 4.0)

	# Little glossy black penguin flippers reaching forward and inward to hold the mini RC transmitter
	var flipper_m := SphereMesh.new()
	flipper_m.radius = 0.5
	flipper_m.height = 1.0
	flipper_m.radial_segments = 12
	flipper_m.rings = 8
	for fl_side: float in [-1.0, 1.0]:
		var fl_mi := MeshInstance3D.new()
		fl_mi.mesh = flipper_m
		fl_mi.material_override = feather_mat
		fl_mi.position = Vector3(fl_side * 0.27, 0.15, -0.24)
		fl_mi.scale = Vector3(0.11, 0.16, 0.46)
		fl_mi.rotation_degrees = Vector3(-10.0, fl_side * 18.0, -fl_side * 10.0)
		torso_pivot.add_child(fl_mi)

	# Mini T12 RC transmitter box with cyan screen, blue/orange gimbal sticks, and silver antenna
	_add_box(torso_pivot, Vector3(0.38, 0.19, 0.14), Vector3(0.0, 0.14, -0.45), radio_mat, false)
	_add_box(torso_pivot, Vector3(0.13, 0.065, 0.02), Vector3(0.0, 0.155, -0.52), screen_mat, false)
	_add_box(torso_pivot, Vector3(0.055, 0.055, 0.065), Vector3(-0.105, 0.16, -0.52), stick_left_mat, false)
	_add_box(torso_pivot, Vector3(0.055, 0.055, 0.065), Vector3(0.105, 0.16, -0.52), stick_right_mat, false)
	var ant_m := CylinderMesh.new()
	ant_m.top_radius = 0.012
	ant_m.bottom_radius = 0.016
	ant_m.height = 0.40
	var ant := MeshInstance3D.new()
	ant.mesh = ant_m
	ant.material_override = metal_mat
	ant.position = Vector3(0.0, 0.39, -0.45)
	ant.rotation_degrees.x = -22.0
	torso_pivot.add_child(ant)

	# Adorable 3D Tux head + orange wedge beak + sparkling eyes + coloured racing cap
	var head_pivot := Node3D.new()
	head_pivot.position = Vector3(0.0, 0.62, 0.0)
	torso_pivot.add_child(head_pivot)
	_driver_heads.append(head_pivot)

	var head_m := SphereMesh.new()
	head_m.radius = 0.255
	head_m.height = 0.49
	head_m.radial_segments = 16
	head_m.rings = 12
	var head_mi := MeshInstance3D.new()
	head_mi.mesh = head_m
	head_mi.material_override = feather_mat
	head_pivot.add_child(head_mi)

	# Snowy white penguin cheek & chin ovals framing the orange beak
	var cheek_m := SphereMesh.new()
	cheek_m.radius = 0.135
	cheek_m.height = 0.24
	cheek_m.radial_segments = 12
	cheek_m.rings = 8
	for ch_side: float in [-1.0, 1.0]:
		var cheek_mi := MeshInstance3D.new()
		cheek_mi.mesh = cheek_m
		cheek_mi.material_override = belly_mat
		cheek_mi.position = Vector3(ch_side * 0.098, -0.048, -0.19)
		cheek_mi.scale = Vector3(1.0, 0.88, 0.62)
		head_pivot.add_child(cheek_mi)

	var chin_m := SphereMesh.new()
	chin_m.radius = 0.115
	chin_m.height = 0.18
	chin_m.radial_segments = 10
	chin_m.rings = 6
	var chin_mi := MeshInstance3D.new()
	chin_mi.mesh = chin_m
	chin_mi.material_override = belly_mat
	chin_mi.position = Vector3(0.0, -0.098, -0.18)
	chin_mi.scale = Vector3(1.15, 0.85, 0.64)
	head_pivot.add_child(chin_mi)

	# Bright friendly eyes with glossy pupils and white catchlight sparkles
	var eye_m := SphereMesh.new()
	eye_m.radius = 0.070
	eye_m.height = 0.145
	eye_m.radial_segments = 12
	eye_m.rings = 8

	var pupil_m := SphereMesh.new()
	pupil_m.radius = 0.042
	pupil_m.height = 0.088
	pupil_m.radial_segments = 10
	pupil_m.rings = 6

	var glint_m := SphereMesh.new()
	glint_m.radius = 0.017
	glint_m.height = 0.034
	glint_m.radial_segments = 8
	glint_m.rings = 4

	for e_side: float in [-1.0, 1.0]:
		var eye_mi := MeshInstance3D.new()
		eye_mi.mesh = eye_m
		eye_mi.material_override = belly_mat
		eye_mi.position = Vector3(e_side * 0.102, 0.052, -0.218)
		eye_mi.scale = Vector3(0.86, 1.04, 0.54)
		head_pivot.add_child(eye_mi)

		var p_mi := MeshInstance3D.new()
		p_mi.mesh = pupil_m
		p_mi.material_override = pupil_mat
		p_mi.position = Vector3(e_side * 0.098, 0.052, -0.248)
		p_mi.scale = Vector3(0.88, 1.0, 0.56)
		head_pivot.add_child(p_mi)

		var g_mi := MeshInstance3D.new()
		g_mi.mesh = glint_m
		g_mi.material_override = glint_mat
		g_mi.position = Vector3(e_side * 0.114, 0.074, -0.268)
		g_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head_pivot.add_child(g_mi)

	# Bright orange 3D wedge beak poking cleanly forward (-Z)
	if _penguin_beak_mesh != null:
		var beak_mi := MeshInstance3D.new()
		beak_mi.name = "PenguinBeak"
		beak_mi.mesh = _penguin_beak_mesh
		beak_mi.material_override = orange_mat
		beak_mi.position = Vector3(0.0, -0.036, -0.225)
		head_pivot.add_child(beak_mi)

	# Cheerful coloured racing cap + forward visor brim + top button
	var cap_m := SphereMesh.new()
	cap_m.radius = 0.252
	cap_m.height = 0.21
	cap_m.radial_segments = 14
	cap_m.rings = 8
	var cap_mi := MeshInstance3D.new()
	cap_mi.mesh = cap_m
	cap_mi.material_override = cap_mat
	cap_mi.position = Vector3(0.0, 0.165, 0.01)
	head_pivot.add_child(cap_mi)

	_add_box(head_pivot, Vector3(0.11, 0.055, 0.04), Vector3(0.0, 0.185, -0.22), trim_mat, false)
	var brim_mi: MeshInstance3D = _add_box(
		head_pivot,
		Vector3(0.29, 0.044, 0.18),
		Vector3(0.0, 0.145, -0.225),
		cap_mat,
		false
	)
	brim_mi.rotation_degrees.x = 6.0

	var btn_m := SphereMesh.new()
	btn_m.radius = 0.038
	btn_m.height = 0.055
	btn_m.radial_segments = 8
	btn_m.rings = 6
	var btn_mi := MeshInstance3D.new()
	btn_mi.mesh = btn_m
	btn_mi.material_override = trim_mat
	btn_mi.position = Vector3(0.0, 0.275, 0.01)
	head_pivot.add_child(btn_mi)


# ==============================================================================
# Theme-Specific Landmarks & Perimeter Props (Strictly Outside Sightlines)
# ==============================================================================

func _build_theme_props(parent: Node3D, track: TrackData) -> void:
	match track.theme:
		"sunny_park":
			_build_sunny_park_props(parent, track)
		"toyroom":
			_build_toyroom_props(parent, track)
		_:
			_build_backyard_props(parent, track)


func _build_backyard_props(parent: Node3D, track: TrackData) -> void:
	# 1. Painted blue-and-white "STK * TUX SCHOOL" infield crest mat on Backyard Oval
	var meta: Dictionary = track.get_theme_metadata()
	if bool(meta.get("has_infield_mat", false)):
		var mat_tex: ImageTexture = _make_rc_school_mat_texture()
		var pm := PlaneMesh.new()
		pm.size = Vector2(8.0, 3.6)
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = mat_tex
		mat.roughness = 0.85
		mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		var mi := MeshInstance3D.new()
		mi.name = "RcSchoolInfieldMat"
		mi.mesh = pm
		mi.material_override = mat
		mi.position = Vector3(0.0, 0.025, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)

	# 2. Painted blue Driveway Garage Bay (on Backyard Oval where garage_bay.enabled == true)
	var garage: Dictionary = track.get_garage_bay()
	if bool(garage.get("enabled", false)):
		_build_driveway_garage_bay(parent, garage)

	# 3. Warm cedar wooden perimeter fence (north, east, west — never obscuring south camera)
	var half_x: float = track.arena_size.x * 0.5 + 5.8
	var north_y: float = track.arena_size.y * 0.5 + 3.8
	var south_y: float = -(track.arena_size.y * 0.5 + 3.0)
	_build_wooden_fence(parent, half_x, north_y, south_y)

	# 4. Cheerful stylised trees strictly behind north fence and outside east/west fences
	var tree_spots: Array[Vector3] = [
		Vector3(-half_x + 3.0, 1.15, -(north_y + 3.2)),
		Vector3(-11.0, 1.25, -(north_y + 3.8)),
		Vector3(1.5, 1.10, -(north_y + 3.5)),
		Vector3(13.5, 1.28, -(north_y + 3.8)),
		Vector3(half_x - 2.5, 1.05, -(north_y + 3.0)),
		Vector3(-(half_x + 3.2), 1.15, -6.5),
		Vector3(half_x + 3.2, 1.15, -6.0),
	]
	for spot: Vector3 in tree_spots:
		_build_stylised_tree(parent, Vector3(spot.x, 0.0, spot.z), spot.y, Color.html("#2f9640"))


func _build_driveway_garage_bay(parent: Node3D, garage: Dictionary) -> void:
	var center: Vector2 = garage["center"] as Vector2
	var sz: Vector2 = garage["size"] as Vector2
	var bay_root := Node3D.new()
	bay_root.name = "DrivewayGarageBay"
	bay_root.position = SimConstants.sim_to_world(center, 0.0)
	parent.add_child(bay_root)

	# Apron connecting north side cleanly into south straight asphalt
	var apron_mat := StandardMaterial3D.new()
	apron_mat.albedo_color = Color.html("#31353c")
	apron_mat.roughness = 0.92
	apron_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var apron := PlaneMesh.new()
	apron.size = Vector2(sz.x + 0.5, sz.y + 1.4)
	var apron_mi := MeshInstance3D.new()
	apron_mi.mesh = apron
	apron_mi.material_override = apron_mat
	apron_mi.position = Vector3(0.0, 0.022, -0.55)
	apron_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bay_root.add_child(apron_mi)

	# Painted blue garage parking pad with crisp white/blue bay stripes
	var pad_tex: ImageTexture = _make_garage_bay_texture()
	var pad_plane := PlaneMesh.new()
	pad_plane.size = Vector2(sz.x, sz.y)
	var pad_mat := StandardMaterial3D.new()
	pad_mat.albedo_texture = pad_tex
	pad_mat.roughness = 0.85
	pad_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var pad_mi := MeshInstance3D.new()
	pad_mi.mesh = pad_plane
	pad_mi.material_override = pad_mat
	pad_mi.position = Vector3(0.0, 0.032, 0.0)
	pad_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bay_root.add_child(pad_mi)

	# Three protective blue/white garage foam walls (West, East, South; North stays open to road)
	var wall_blue := StandardMaterial3D.new()
	wall_blue.albedo_color = Color.html("#2563eb")
	wall_blue.roughness = 0.52
	var wall_white := StandardMaterial3D.new()
	wall_white.albedo_color = Color(0.95, 0.96, 0.98)
	wall_white.roughness = 0.52

	var hx: float = sz.x * 0.5 + 0.20
	var hz: float = sz.y * 0.5 + 0.20
	_add_box(bay_root, Vector3(0.38, 0.44, sz.y + 0.4), Vector3(-hx, 0.22, 0.0), wall_blue, true)
	_add_box(bay_root, Vector3(0.38, 0.44, sz.y + 0.4), Vector3(hx, 0.22, 0.0), wall_blue, true)
	_add_box(bay_root, Vector3(sz.x + 0.78, 0.44, 0.38), Vector3(0.0, 0.22, hz), wall_white, true)


func _build_wooden_fence(parent: Node3D, half_x: float, north_y: float, south_y: float) -> void:
	var panel_mat := StandardMaterial3D.new()
	panel_mat.albedo_color = Color.html("#9c693b")
	panel_mat.roughness = 0.86

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color.html("#6e4522")
	post_mat.roughness = 0.88

	var north_z: float = -north_y
	var south_z: float = -south_y
	var side_len: float = absf(south_z - north_z)
	var side_mid_z: float = (north_z + south_z) * 0.5

	# North, West, and East horizontal fence runs
	_add_box(parent, Vector3(half_x * 2.0 + 0.4, 1.85, 0.22), Vector3(0.0, 0.925, north_z), panel_mat, true)
	_add_box(parent, Vector3(0.22, 1.85, side_len), Vector3(-half_x, 0.925, side_mid_z), panel_mat, true)
	_add_box(parent, Vector3(0.22, 1.85, side_len), Vector3(half_x, 0.925, side_mid_z), panel_mat, true)

	# Fence posts along north wall
	var x_post: float = -half_x
	while x_post <= half_x + 0.1:
		_add_box(parent, Vector3(0.32, 2.08, 0.32), Vector3(x_post, 1.04, north_z), post_mat, true)
		x_post += 6.4

	# Fence posts along west & east walls
	var z_post: float = north_z
	while z_post <= south_z + 0.1:
		_add_box(parent, Vector3(0.32, 2.08, 0.32), Vector3(-half_x, 1.04, z_post), post_mat, true)
		_add_box(parent, Vector3(0.32, 2.08, 0.32), Vector3(half_x, 1.04, z_post), post_mat, true)
		z_post += 6.2


func _build_sunny_park_props(parent: Node3D, track: TrackData) -> void:
	# 1. Sparkling blue central fountain island
	_build_central_fountain(parent, track.fountain_center, track.fountain_radius)

	# 2. Lush colourful flowerbeds framing the courtyard corners and north/west/east lawns
	var bed_specs: Array[Dictionary] = [
		{"pos": Vector2(-19.5, 16.5), "size": Vector2(7.5, 2.4)},
		{"pos": Vector2(0.0, 17.0), "size": Vector2(9.0, 2.4)},
		{"pos": Vector2(19.5, 16.5), "size": Vector2(7.5, 2.4)},
		{"pos": Vector2(-26.8, 4.0), "size": Vector2(2.6, 8.5)},
		{"pos": Vector2(26.8, 4.0), "size": Vector2(2.6, 8.5)},
		{"pos": Vector2(-26.8, -7.5), "size": Vector2(2.6, 6.5)},
		{"pos": Vector2(26.8, -7.5), "size": Vector2(2.6, 6.5)},
		{"pos": Vector2(-15.0, -17.4), "size": Vector2(6.5, 2.2)},
		{"pos": Vector2(15.0, -17.4), "size": Vector2(6.5, 2.2)},
	]
	for spec: Dictionary in bed_specs:
		_build_flowerbed(parent, spec["pos"] as Vector2, spec["size"] as Vector2)

	# 3. Park perimeter trees placed strictly outside camera sightlines
	var park_trees: Array[Vector3] = [
		Vector3(-24.0, 1.25, -20.5),
		Vector3(-10.5, 1.35, -21.2),
		Vector3(10.5, 1.30, -21.2),
		Vector3(24.0, 1.20, -20.5),
		Vector3(-30.5, 1.25, -9.0),
		Vector3(30.5, 1.25, -9.0),
		Vector3(-30.5, 1.15, 6.0),
		Vector3(30.5, 1.15, 6.0),
	]
	for pt: Vector3 in park_trees:
		_build_stylised_tree(parent, Vector3(pt.x, 0.0, pt.z), pt.y, Color.html("#37a348"))


func _build_central_fountain(parent: Node3D, center_2d: Vector2, radius: float) -> void:
	_fountain_rings.clear()
	_fountain_droplets.clear()

	var froot := Node3D.new()
	froot.name = "CentralFountain"
	froot.position = SimConstants.sim_to_world(center_2d, 0.0)
	parent.add_child(froot)

	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color.html("#c2b097")
	stone_mat.roughness = 0.80

	var stone_trim := StandardMaterial3D.new()
	stone_trim.albedo_color = Color.html("#a69277")
	stone_trim.roughness = 0.84

	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color.html("#1398cc")
	water_mat.emission_enabled = true
	water_mat.emission = Color.html("#0d6f9e")
	water_mat.emission_energy_multiplier = 0.25
	water_mat.roughness = 0.18

	var pool_r: float = maxf(radius - 0.55, 2.2)

	# Stepped circular stone island rim
	var base_cyl := CylinderMesh.new()
	base_cyl.top_radius = pool_r + 0.42
	base_cyl.bottom_radius = pool_r + 0.52
	base_cyl.height = 0.62
	base_cyl.radial_segments = 24
	var base_mi := MeshInstance3D.new()
	base_mi.mesh = base_cyl
	base_mi.material_override = stone_mat
	base_mi.position.y = 0.31
	froot.add_child(base_mi)

	# Sparkling turquoise water pool disc
	var water_cyl := CylinderMesh.new()
	water_cyl.top_radius = pool_r
	water_cyl.bottom_radius = pool_r
	water_cyl.height = 0.52
	water_cyl.radial_segments = 24
	var water_mi := MeshInstance3D.new()
	water_mi.mesh = water_cyl
	water_mi.material_override = water_mat
	water_mi.position.y = 0.38
	water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	froot.add_child(water_mi)

	# Tiered central stone pedestal & upper basin
	var ped_cyl := CylinderMesh.new()
	ped_cyl.top_radius = 0.48
	ped_cyl.bottom_radius = 0.68
	ped_cyl.height = 1.45
	ped_cyl.radial_segments = 16
	var ped_mi := MeshInstance3D.new()
	ped_mi.mesh = ped_cyl
	ped_mi.material_override = stone_trim
	ped_mi.position.y = 0.725
	froot.add_child(ped_mi)

	var bowl_cyl := CylinderMesh.new()
	bowl_cyl.top_radius = 1.20
	bowl_cyl.bottom_radius = 0.55
	bowl_cyl.height = 0.36
	bowl_cyl.radial_segments = 20
	var bowl_mi := MeshInstance3D.new()
	bowl_mi.mesh = bowl_cyl
	bowl_mi.material_override = stone_mat
	bowl_mi.position.y = 1.48
	froot.add_child(bowl_mi)

	var spire_cyl := CylinderMesh.new()
	spire_cyl.top_radius = 0.14
	spire_cyl.bottom_radius = 0.30
	spire_cyl.height = 0.72
	spire_cyl.radial_segments = 12
	var spire_mi := MeshInstance3D.new()
	spire_mi.mesh = spire_cyl
	spire_mi.material_override = stone_trim
	spire_mi.position.y = 1.92
	froot.add_child(spire_mi)

	# Animated concentric sparkling water ripple rings
	var ring_mesh: ArrayMesh = _make_annulus_mesh(0.86, 1.0, 28)
	for r_idx: int in range(2):
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(0.86, 0.98, 1.0, 0.75)
		rmat.emission_enabled = true
		rmat.emission = Color(0.65, 0.95, 1.0)
		rmat.emission_energy_multiplier = 0.9
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rmat.cull_mode = BaseMaterial3D.CULL_DISABLED

		var rmi := MeshInstance3D.new()
		rmi.mesh = ring_mesh
		rmi.material_override = rmat
		rmi.position.y = 0.655 + float(r_idx) * 0.005
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		froot.add_child(rmi)
		_fountain_rings.append(rmi)

	# Animated sparkling water droplets arcing out of the top nozzle
	var drop_mat := StandardMaterial3D.new()
	drop_mat.albedo_color = Color(0.84, 0.98, 1.0, 0.90)
	drop_mat.emission_enabled = true
	drop_mat.emission = Color(0.55, 0.92, 1.0)
	drop_mat.emission_energy_multiplier = 1.1
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var drop_m := SphereMesh.new()
	drop_m.radius = 0.14
	drop_m.height = 0.28
	for d_idx: int in range(8):
		var dmi := MeshInstance3D.new()
		dmi.mesh = drop_m
		dmi.material_override = drop_mat
		dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		froot.add_child(dmi)
		_fountain_droplets.append(dmi)


func _build_flowerbed(parent: Node3D, pos_2d: Vector2, sz: Vector2) -> void:
	var root := Node3D.new()
	root.position = SimConstants.sim_to_world(pos_2d, 0.0)
	parent.add_child(root)

	var border_mat := StandardMaterial3D.new()
	border_mat.albedo_color = Color.html("#b49b79")
	border_mat.roughness = 0.86

	var hedge_mat := StandardMaterial3D.new()
	hedge_mat.albedo_color = Color.html("#247431")
	hedge_mat.roughness = 0.90

	_add_box(root, Vector3(sz.x, 0.26, sz.y), Vector3(0.0, 0.13, 0.0), border_mat, true)
	_add_box(root, Vector3(sz.x - 0.34, 0.34, sz.y - 0.34), Vector3(0.0, 0.28, 0.0), hedge_mat, false)

	var blossom_cols: Array[Color] = [
		Color.html("#f43f5e"),
		Color.html("#fbbf24"),
		Color.html("#ec4899"),
		Color.html("#a855f7"),
		Color.html("#fb923c"),
		Color.html("#38bdf8"),
	]
	var flower_m := SphereMesh.new()
	flower_m.radius = 0.24
	flower_m.height = 0.42
	flower_m.radial_segments = 8
	flower_m.rings = 6

	var count_x: int = maxi(int(round(sz.x * 0.85)), 2)
	var count_z: int = maxi(int(round(sz.y * 0.85)), 1)
	var color_idx: int = int(absf(pos_2d.x + pos_2d.y))
	for ix: int in range(count_x):
		for iz: int in range(count_z):
			var fx: float = lerpf(-sz.x * 0.36, sz.x * 0.36, (float(ix) + 0.5) / float(count_x))
			var fz: float = lerpf(-sz.y * 0.32, sz.y * 0.32, (float(iz) + 0.5) / float(count_z))
			var fmat := StandardMaterial3D.new()
			fmat.albedo_color = blossom_cols[(color_idx + ix * 3 + iz * 5) % blossom_cols.size()]
			fmat.roughness = 0.52
			var fmi := MeshInstance3D.new()
			fmi.mesh = flower_m
			fmi.material_override = fmat
			fmi.position = Vector3(fx, 0.54 + 0.06 * float((ix + iz) % 2), fz)
			fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(fmi)


func _build_toyroom_props(parent: Node3D, track: TrackData) -> void:
	# Playroom baseboards along far north, east, west walls
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color.html("#d8ccb6")
	wall_mat.roughness = 0.84
	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color.html("#c4b497")
	trim_mat.roughness = 0.80

	var half_x: float = track.arena_size.x * 0.5 + 6.5
	var north_z: float = -(track.arena_size.y * 0.5 + 5.0)
	_add_box(parent, Vector3(half_x * 2.0 + 1.0, 2.8, 0.35), Vector3(0.0, 1.4, north_z), wall_mat, false)
	_add_box(parent, Vector3(half_x * 2.0 + 1.0, 0.45, 0.45), Vector3(0.0, 0.225, north_z + 0.08), trim_mat, false)
	_add_box(parent, Vector3(0.35, 2.8, 36.0), Vector3(-half_x, 1.4, -1.0), wall_mat, false)
	_add_box(parent, Vector3(0.35, 2.8, 36.0), Vector3(half_x, 1.4, -1.0), wall_mat, false)

	# Giant decorative stacked toy-block towers & wooden alphabet cubes strictly outside track bounds
	var tower_specs: Array[Dictionary] = [
		{"pos": Vector2(-23.5, 14.5), "cols": [Color.html("#e93932"), Color.html("#f8c81e"), Color.html("#2278e8")]},
		{"pos": Vector2(23.5, 14.5), "cols": [Color.html("#28b54c"), Color.html("#e93932"), Color.html("#f8c81e")]},
		{"pos": Vector2(-24.8, -12.5), "cols": [Color.html("#2278e8"), Color.html("#28b54c")]},
		{"pos": Vector2(24.8, -12.5), "cols": [Color.html("#f8c81e"), Color.html("#e93932")]},
		{"pos": Vector2(-4.0, 16.5), "cols": [Color.html("#2278e8"), Color.html("#e93932")]},
		{"pos": Vector2(5.5, 16.5), "cols": [Color.html("#28b54c"), Color.html("#f8c81e")]},
	]
	for spec: Dictionary in tower_specs:
		var base_p: Vector2 = spec["pos"] as Vector2
		var cols: Array = spec["cols"] as Array
		var troot := Node3D.new()
		troot.position = SimConstants.sim_to_world(base_p, 0.0)
		parent.add_child(troot)
		for lvl: int in range(cols.size()):
			var bmat := StandardMaterial3D.new()
			bmat.albedo_color = cols[lvl] as Color
			bmat.roughness = 0.40
			var sz_xy: float = 1.65 - float(lvl) * 0.16
			var h: float = 1.05
			var y_c: float = float(lvl) * h + h * 0.5
			var rot_y: float = float(lvl) * 0.28
			var box_mi: MeshInstance3D = _add_box(troot, Vector3(sz_xy, h, sz_xy), Vector3(0.0, y_c, 0.0), bmat, true)
			box_mi.rotation.y = rot_y
			# 4 studs on top of top block
			if lvl == cols.size() - 1:
				var stud_m := CylinderMesh.new()
				stud_m.top_radius = sz_xy * 0.16
				stud_m.bottom_radius = sz_xy * 0.16
				stud_m.height = 0.22
				for sx: float in [-sz_xy * 0.25, sz_xy * 0.25]:
					for sz_s: float in [-sz_xy * 0.25, sz_xy * 0.25]:
						var smi := MeshInstance3D.new()
						smi.mesh = stud_m
						smi.material_override = bmat
						smi.position = Vector3(sx, float(cols.size()) * h + 0.11, sz_s).rotated(Vector3.UP, rot_y)
						troot.add_child(smi)


func _build_stylised_tree(parent: Node3D, world_pos: Vector3, sc: float, foliage_col: Color) -> void:
	var tree := Node3D.new()
	tree.position = world_pos
	parent.add_child(tree)

	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color.html("#7c4e29")
	trunk_mat.roughness = 0.90

	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = foliage_col
	leaf_mat.roughness = 0.80

	var trunk_m := CylinderMesh.new()
	trunk_m.top_radius = 0.30 * sc
	trunk_m.bottom_radius = 0.44 * sc
	trunk_m.height = 2.1 * sc
	trunk_m.radial_segments = 8
	var trunk := MeshInstance3D.new()
	trunk.mesh = trunk_m
	trunk.material_override = trunk_mat
	trunk.position.y = 1.05 * sc
	tree.add_child(trunk)

	var crown_m := SphereMesh.new()
	crown_m.radius = 1.55 * sc
	crown_m.height = 2.8 * sc
	crown_m.radial_segments = 10
	crown_m.rings = 7
	var crown := MeshInstance3D.new()
	crown.mesh = crown_m
	crown.material_override = leaf_mat
	crown.position.y = 2.85 * sc
	tree.add_child(crown)


# ==============================================================================
# Dynamic Sync: Item Stars, Knockable Cones, Confetti Patches, Lesson Markers
# ==============================================================================

func _sync_item_pads(world: RaceWorld, time_s: float) -> void:
	if _item_pad_root == null:
		return
	var pads: Array[PowerupSystem.ItemPadState] = world.powerups.item_pads
	var show_items: bool = world.powerups.enabled

	while _item_pad_nodes.size() < pads.size():
		_item_pad_nodes.append(_create_item_pad_visual(_item_pad_root))

	for i: int in range(_item_pad_nodes.size()):
		var entry: Dictionary = _item_pad_nodes[i]
		var root: Node3D = entry["root"] as Node3D
		if i >= pads.size() or not show_items:
			root.visible = false
			continue

		root.visible = true
		var pad: PowerupSystem.ItemPadState = pads[i]
		var star_node: MeshInstance3D = entry["star"] as MeshInstance3D
		var ring_node: MeshInstance3D = entry["ring"] as MeshInstance3D
		var ring_mat: StandardMaterial3D = entry["ring_mat"] as StandardMaterial3D

		ring_node.position = SimConstants.sim_to_world(pad.home_pos, 0.038)
		if pad.active:
			star_node.visible = true
			var bob_y: float = 0.86 + 0.16 * sin(time_s * 3.8 + float(pad.pad_id) * 1.1)
			star_node.position = SimConstants.sim_to_world(pad.pos, bob_y)
			star_node.rotation = Vector3(0.42, time_s * 2.4 + float(pad.pad_id) * 0.9, 0.0)
			star_node.scale = Vector3.ONE * (0.98 + 0.07 * sin(time_s * 5.0 + float(pad.pad_id)))
			ring_mat.albedo_color = Color(1.0, 0.86, 0.20, 0.72)
		else:
			# Shrink cleanly while respawning; tiny grow-in preview in final 0.55 s
			if pad.respawn_timer < 0.55:
				var grow: float = clampf(1.0 - pad.respawn_timer / 0.55, 0.05, 1.0)
				star_node.visible = true
				star_node.position = SimConstants.sim_to_world(pad.home_pos, 0.45 + 0.40 * grow)
				star_node.rotation.y = time_s * 5.5
				star_node.scale = Vector3.ONE * grow
			else:
				star_node.visible = false
			ring_mat.albedo_color = Color(0.75, 0.78, 0.85, 0.26)


func _create_item_pad_visual(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	parent.add_child(root)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1.0, 0.86, 0.20, 0.72)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var ring := MeshInstance3D.new()
	ring.mesh = _make_annulus_mesh(0.55, 0.80, 20)
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)

	var star_mat := StandardMaterial3D.new()
	star_mat.albedo_color = Color(1.0, 0.84, 0.14)
	star_mat.emission_enabled = true
	star_mat.emission = Color(1.0, 0.76, 0.08)
	star_mat.emission_energy_multiplier = 1.25
	star_mat.roughness = 0.22
	star_mat.metallic = 0.25

	var star := MeshInstance3D.new()
	star.mesh = _star_mesh
	star.material_override = star_mat
	star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(star)

	return {"root": root, "star": star, "ring": ring, "ring_mat": ring_mat}


func _sync_gold_coins(world: RaceWorld, time_s: float) -> void:
	if _coins_root == null or world.powerups == null:
		return
	var coins: Array[PowerupSystem.GoldCoinState] = world.powerups.gold_coins
	var show_coins: bool = world.powerups.coins_enabled

	while _coin_nodes.size() < coins.size():
		_coin_nodes.append(_create_gold_coin_visual(_coins_root))

	for i: int in range(_coin_nodes.size()):
		var entry: Dictionary = _coin_nodes[i]
		var root: Node3D = entry["root"] as Node3D
		if i >= coins.size() or not show_coins:
			root.visible = false
			continue

		var coin: PowerupSystem.GoldCoinState = coins[i]
		var coin_pivot: Node3D = entry["coin_pivot"] as Node3D
		var glow_ring: MeshInstance3D = entry["glow_ring"] as MeshInstance3D

		if coin.active:
			root.visible = true
			var bob_y: float = 0.68 + 0.14 * sin(time_s * 4.4 + float(coin.coin_id) * 0.85)
			coin_pivot.position = SimConstants.sim_to_world(coin.pos, bob_y)
			coin_pivot.rotation = Vector3(0.0, time_s * 3.4 + float(coin.coin_id) * 0.6, 0.0)
			coin_pivot.scale = Vector3.ONE * (1.0 + 0.06 * sin(time_s * 6.0 + float(coin.coin_id)))
			glow_ring.visible = true
			glow_ring.position = SimConstants.sim_to_world(coin.home_pos, 0.036)
		elif coin.respawn_timer < 0.50:
			root.visible = true
			var grow: float = clampf(1.0 - coin.respawn_timer / 0.50, 0.08, 1.0)
			coin_pivot.position = SimConstants.sim_to_world(coin.home_pos, 0.35 + 0.33 * grow)
			coin_pivot.rotation = Vector3(0.0, time_s * 6.0, 0.0)
			coin_pivot.scale = Vector3.ONE * grow
			glow_ring.visible = false
		else:
			root.visible = false


func _create_gold_coin_visual(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	parent.add_child(root)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1.0, 0.88, 0.18, 0.42)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var glow_ring := MeshInstance3D.new()
	glow_ring.mesh = _make_annulus_mesh(0.32, 0.52, 16)
	glow_ring.material_override = ring_mat
	glow_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glow_ring)

	var coin_pivot := Node3D.new()
	root.add_child(coin_pivot)

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(1.0, 0.84, 0.10)
	gold_mat.emission_enabled = true
	gold_mat.emission = Color(1.0, 0.72, 0.04)
	gold_mat.emission_energy_multiplier = 1.15
	gold_mat.metallic = 0.55
	gold_mat.roughness = 0.18

	var inner_mat := StandardMaterial3D.new()
	inner_mat.albedo_color = Color(1.0, 0.94, 0.44)
	inner_mat.emission_enabled = true
	inner_mat.emission = Color(1.0, 0.88, 0.28)
	inner_mat.emission_energy_multiplier = 1.35
	inner_mat.metallic = 0.40
	inner_mat.roughness = 0.20

	# Chunky upright spinning gold coin disc (cylinder rotated onto its edge)
	var disc_m := CylinderMesh.new()
	disc_m.top_radius = 0.44
	disc_m.bottom_radius = 0.44
	disc_m.height = 0.13
	disc_m.radial_segments = 18
	var disc := MeshInstance3D.new()
	disc.mesh = disc_m
	disc.material_override = gold_mat
	disc.rotation_degrees.x = 90.0
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	coin_pivot.add_child(disc)

	# Raised bright inner shine emblem on both faces of the coin
	var emb_m := CylinderMesh.new()
	emb_m.top_radius = 0.26
	emb_m.bottom_radius = 0.26
	emb_m.height = 0.155
	emb_m.radial_segments = 14
	var emb := MeshInstance3D.new()
	emb.mesh = emb_m
	emb.material_override = inner_mat
	emb.rotation_degrees.x = 90.0
	emb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	coin_pivot.add_child(emb)

	return {"root": root, "coin_pivot": coin_pivot, "glow_ring": glow_ring}


func _ensure_cone_pool(needed: int) -> void:
	if _cones_root == null:
		return
	var orange_mat := StandardMaterial3D.new()
	orange_mat.albedo_color = Color.html("#ff640a")
	orange_mat.roughness = 0.45

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.97, 0.97, 0.99)
	white_mat.roughness = 0.42

	var base_m := BoxMesh.new()
	base_m.size = Vector3(0.56, 0.08, 0.56)
	var body_m := CylinderMesh.new()
	body_m.top_radius = 0.055
	body_m.bottom_radius = 0.23
	body_m.height = 0.66
	body_m.radial_segments = 12
	var band_m := CylinderMesh.new()
	band_m.top_radius = 0.12
	band_m.bottom_radius = 0.165
	band_m.height = 0.15
	band_m.radial_segments = 12

	while _cone_nodes.size() < needed:
		var croot := Node3D.new()
		croot.name = "SafetyCone_%d" % _cone_nodes.size()
		_cones_root.add_child(croot)

		var base_mi := MeshInstance3D.new()
		base_mi.mesh = base_m
		base_mi.material_override = orange_mat
		base_mi.position.y = 0.04
		croot.add_child(base_mi)

		var body_mi := MeshInstance3D.new()
		body_mi.mesh = body_m
		body_mi.material_override = orange_mat
		body_mi.position.y = 0.37
		croot.add_child(body_mi)

		var band_mi := MeshInstance3D.new()
		band_mi.mesh = band_m
		band_mi.material_override = white_mat
		band_mi.position.y = 0.42
		croot.add_child(band_mi)

		croot.scale = Vector3.ONE * _cone_scale
		_cone_nodes.append(croot)


func _sync_cones(cones: Array[KartPhysics.ConeState], time_s: float) -> void:
	if _cones_root == null:
		return
	_ensure_cone_pool(cones.size())

	for i: int in range(_cone_nodes.size()):
		var node: Node3D = _cone_nodes[i]
		if i >= cones.size():
			node.visible = false
			continue

		node.visible = true
		var cone: KartPhysics.ConeState = cones[i]
		var tip_ang: float = cone.tip_angle
		if tip_ang > 0.005:
			var tip_dir2: Vector2 = cone.tip_dir.normalized() if cone.tip_dir.length_squared() > 0.0001 else Vector2(1.0, 0.0)
			var tip_dir3 := Vector3(tip_dir2.x, 0.0, -tip_dir2.y).normalized()
			var tilt_axis: Vector3 = Vector3.UP.cross(tip_dir3)
			if tilt_axis.length_squared() < 0.0001:
				tilt_axis = Vector3.RIGHT
			else:
				tilt_axis = tilt_axis.normalized()
			# Playful decaying wobble while sliding/settling
			var wobble: float = clampf(cone.vel.length() * 0.08, 0.0, 0.24) * sin(time_s * 20.0 + float(cone.cone_id) * 1.7)
			var final_ang: float = clampf(tip_ang + wobble, 0.0, PI * 0.56)
			node.basis = Basis(tilt_axis, final_ang).scaled(Vector3.ONE * _cone_scale)
			node.position = SimConstants.sim_to_world(cone.pos, sin(final_ang) * 0.22 * _cone_scale)
		else:
			node.basis = Basis.IDENTITY.scaled(Vector3.ONE * _cone_scale)
			node.position = SimConstants.sim_to_world(cone.pos, 0.0)


func _sync_confetti_patches(patches: Array[PowerupSystem.ConfettiPatchState], time_s: float) -> void:
	if _confetti_root == null:
		return

	while _confetti_nodes.size() < patches.size():
		var root := Node3D.new()
		_confetti_root.add_child(root)

		var cmat := StandardMaterial3D.new()
		cmat.vertex_color_use_as_albedo = true
		cmat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
		cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cmat.cull_mode = BaseMaterial3D.CULL_DISABLED

		var mi := MeshInstance3D.new()
		mi.mesh = _confetti_cluster_mesh
		mi.material_override = cmat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)

		var halo_mat := StandardMaterial3D.new()
		halo_mat.albedo_color = Color(1.0, 0.48, 0.85, 0.28)
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

		var halo := MeshInstance3D.new()
		halo.mesh = _make_annulus_mesh(0.82, 1.0, 24)
		halo.material_override = halo_mat
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(halo)

		_confetti_nodes.append({"root": root, "cmat": cmat, "halo_mat": halo_mat})

	for i: int in range(_confetti_nodes.size()):
		var entry: Dictionary = _confetti_nodes[i]
		var root: Node3D = entry["root"] as Node3D
		if i >= patches.size():
			root.visible = false
			continue

		root.visible = true
		var patch: PowerupSystem.ConfettiPatchState = patches[i]
		var fade: float = clampf(patch.remaining_time / 1.4, 0.0, 1.0)
		root.position = SimConstants.sim_to_world(patch.pos, 0.044)
		root.rotation.y = float(patch.patch_id) * 0.7 + sin(time_s * 2.2 + float(patch.patch_id)) * 0.06
		root.scale = Vector3.ONE * (patch.radius * lerpf(0.65, 1.0, fade))

		var cmat: StandardMaterial3D = entry["cmat"] as StandardMaterial3D
		var halo_mat: StandardMaterial3D = entry["halo_mat"] as StandardMaterial3D
		cmat.albedo_color.a = fade
		halo_mat.albedo_color.a = 0.28 * fade


func _sync_lesson_markers(lesson_markers: Array, time_s: float) -> void:
	if _markers_root == null:
		return

	# Track how many pooled nodes of each type are used this frame
	var used_counts: Dictionary = {
		"stop_pad": 0,
		"star": 0,
		"gate": 0,
		"garage": 0,
	}

	for raw_m: Variant in lesson_markers:
		if not (raw_m is Dictionary):
			continue
		var m: Dictionary = raw_m as Dictionary
		var mtype: String = String(m.get("type", "stop_pad")).to_lower()
		if not used_counts.has(mtype):
			if mtype == "beacon" or mtype == "target":
				mtype = "stop_pad"
			else:
				continue

		var pos_v: Variant = m.get("pos", Vector2.ZERO)
		var pos_2d: Vector2 = pos_v as Vector2 if (pos_v is Vector2) else Vector2.ZERO
		var yaw_val: float = float(m.get("yaw", 0.0))
		var radius_val: float = maxf(float(m.get("radius", 1.5)), 0.4)
		var width_val: float = maxf(float(m.get("width", 4.2)), 1.0)
		var depth_val: float = maxf(float(m.get("depth", 2.8)), 1.0)
		var size_v: Variant = m.get("size", null)
		if size_v is Vector2:
			var sz2: Vector2 = size_v as Vector2
			width_val = maxf(sz2.x, 1.0)
			depth_val = maxf(sz2.y, 1.0)
		var is_active: bool = bool(m.get("active", true))
		var is_done: bool = bool(m.get("done", false))
		var hold_prog: float = clampf(float(m.get("hold_progress", 0.0)), 0.0, 1.0)
		var label_str: String = String(m.get("label", ""))

		var idx: int = int(used_counts[mtype])
		used_counts[mtype] = idx + 1
		var entry: Dictionary = _get_or_create_marker_node(mtype, idx)

		match mtype:
			"stop_pad":
				_update_stop_pad_marker(entry, pos_2d, radius_val, is_active, is_done, hold_prog, label_str, time_s)
			"star":
				_update_star_marker(entry, pos_2d, radius_val, is_active, is_done, time_s, idx)
			"gate":
				_update_gate_marker(entry, pos_2d, yaw_val, width_val, is_active, is_done, time_s)
			"garage":
				_update_garage_marker(entry, pos_2d, yaw_val, width_val, depth_val, is_active, is_done, hold_prog, time_s)

	# Hide all unused pooled markers
	for mtype_key: String in used_counts.keys():
		if not _marker_pool.has(mtype_key):
			continue
		var pool: Array = _marker_pool[mtype_key] as Array
		var used: int = int(used_counts[mtype_key])
		for j: int in range(used, pool.size()):
			var entry: Dictionary = pool[j] as Dictionary
			(entry["root"] as Node3D).visible = false


func _get_or_create_marker_node(mtype: String, idx: int) -> Dictionary:
	if not _marker_pool.has(mtype):
		_marker_pool[mtype] = []
	var pool: Array = _marker_pool[mtype] as Array
	while pool.size() <= idx:
		match mtype:
			"stop_pad":
				pool.append(_create_stop_pad_marker())
			"star":
				pool.append(_create_star_marker())
			"gate":
				pool.append(_create_gate_marker())
			"garage":
				pool.append(_create_garage_marker())
	return pool[idx] as Dictionary


func _create_stop_pad_marker() -> Dictionary:
	var root := Node3D.new()
	_markers_root.add_child(root)

	var ground_holder := Node3D.new()
	root.add_child(ground_holder)

	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = Color(0.16, 0.90, 0.42, 0.36)
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var disc := MeshInstance3D.new()
	disc.mesh = _make_disc_mesh(1.0, 28)
	disc.material_override = disc_mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground_holder.add_child(disc)

	var fill_mat := StandardMaterial3D.new()
	fill_mat.albedo_color = Color(0.42, 1.0, 0.46, 0.65)
	fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var fill_disc := MeshInstance3D.new()
	fill_disc.mesh = _make_disc_mesh(1.0, 28)
	fill_disc.material_override = fill_mat
	fill_disc.position.y = 0.004
	fill_disc.visible = false
	fill_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground_holder.add_child(fill_disc)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.24, 1.0, 0.50, 0.94)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var ring := MeshInstance3D.new()
	ring.mesh = _make_annulus_mesh(0.84, 1.02, 28)
	ring.material_override = ring_mat
	ring.position.y = 0.006
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground_holder.add_child(ring)

	var pulse_ring := MeshInstance3D.new()
	pulse_ring.mesh = _make_annulus_mesh(0.45, 0.58, 24)
	pulse_ring.material_override = ring_mat
	pulse_ring.position.y = 0.010
	pulse_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground_holder.add_child(pulse_ring)

	# Floating bouncing 3D downward arrow beacon above active stop pad
	var beacon := Node3D.new()
	root.add_child(beacon)

	var arrow_mat := StandardMaterial3D.new()
	arrow_mat.albedo_color = Color(1.0, 0.74, 0.14)
	arrow_mat.emission_enabled = true
	arrow_mat.emission = Color(1.0, 0.62, 0.08)
	arrow_mat.emission_energy_multiplier = 1.9
	arrow_mat.roughness = 0.25

	var cone_m := CylinderMesh.new()
	cone_m.top_radius = 0.62
	cone_m.bottom_radius = 0.02
	cone_m.height = 0.95
	cone_m.radial_segments = 16
	var arrow_tip := MeshInstance3D.new()
	arrow_tip.mesh = cone_m
	arrow_tip.material_override = arrow_mat
	arrow_tip.position.y = 0.48
	arrow_tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon.add_child(arrow_tip)

	var shaft_m := CylinderMesh.new()
	shaft_m.top_radius = 0.24
	shaft_m.bottom_radius = 0.24
	shaft_m.height = 0.85
	shaft_m.radial_segments = 12
	var arrow_shaft := MeshInstance3D.new()
	arrow_shaft.mesh = shaft_m
	arrow_shaft.material_override = arrow_mat
	arrow_shaft.position.y = 1.32
	arrow_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon.add_child(arrow_shaft)

	var sign_lbl := Label3D.new()
	sign_lbl.text = "STOP HERE!"
	sign_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign_lbl.no_depth_test = true
	sign_lbl.font_size = 92
	sign_lbl.outline_size = 22
	sign_lbl.pixel_size = 0.0085
	sign_lbl.modulate = Color(1.0, 0.96, 0.35)
	sign_lbl.outline_modulate = Color(0.08, 0.12, 0.18)
	sign_lbl.position = Vector3(0.0, 2.35, 0.0)
	beacon.add_child(sign_lbl)

	var num_lbl := Label3D.new()
	num_lbl.text = ""
	num_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	num_lbl.no_depth_test = true
	num_lbl.font_size = 64
	num_lbl.outline_size = 16
	num_lbl.pixel_size = 0.007
	num_lbl.modulate = Color(0.75, 0.95, 0.88, 0.78)
	num_lbl.outline_modulate = Color(0.06, 0.10, 0.16, 0.75)
	num_lbl.position = Vector3(0.0, 0.85, 0.0)
	root.add_child(num_lbl)

	return {
		"root": root,
		"ground_holder": ground_holder,
		"disc_mat": disc_mat,
		"fill_disc": fill_disc,
		"fill_mat": fill_mat,
		"ring_mat": ring_mat,
		"pulse_ring": pulse_ring,
		"beacon": beacon,
		"arrow_mat": arrow_mat,
		"sign_lbl": sign_lbl,
		"num_lbl": num_lbl,
	}


func _update_stop_pad_marker(
	entry: Dictionary,
	pos_2d: Vector2,
	radius_val: float,
	is_active: bool,
	is_done: bool,
	hold_progress: float,
	label_str: String,
	time_s: float
) -> void:
	var root: Node3D = entry["root"] as Node3D
	var ground_holder: Node3D = entry["ground_holder"] as Node3D
	var disc_mat: StandardMaterial3D = entry["disc_mat"] as StandardMaterial3D
	var fill_disc: MeshInstance3D = entry["fill_disc"] as MeshInstance3D
	var fill_mat: StandardMaterial3D = entry["fill_mat"] as StandardMaterial3D
	var ring_mat: StandardMaterial3D = entry["ring_mat"] as StandardMaterial3D
	var pulse_ring: MeshInstance3D = entry["pulse_ring"] as MeshInstance3D
	var beacon: Node3D = entry["beacon"] as Node3D
	var arrow_mat: StandardMaterial3D = entry["arrow_mat"] as StandardMaterial3D
	var sign_lbl: Label3D = entry["sign_lbl"] as Label3D
	var num_lbl: Label3D = entry["num_lbl"] as Label3D

	root.visible = true
	root.position = SimConstants.sim_to_world(pos_2d, 0.046)
	ground_holder.scale = Vector3(radius_val, 1.0, radius_val)

	if is_done:
		disc_mat.albedo_color = Color(0.16, 0.85, 0.45, 0.16)
		ring_mat.albedo_color = Color(0.24, 0.92, 0.52, 0.40)
		pulse_ring.visible = false
		fill_disc.visible = false
		beacon.visible = false
		num_lbl.visible = true
		num_lbl.text = "OK!"
		num_lbl.modulate = Color(0.42, 1.0, 0.62, 0.85)
	elif is_active:
		var pulse: float = 0.5 + 0.5 * sin(time_s * 5.8)
		var fill_boost: float = hold_progress * 0.36
		disc_mat.albedo_color = Color(0.16, 0.96, 0.44, lerpf(0.30, 0.52, pulse) + fill_boost)
		ring_mat.albedo_color = Color(0.35, 1.0, 0.56, 0.98)
		pulse_ring.visible = true
		var p_sc: float = lerpf(0.58, 1.14, hold_progress if hold_progress > 0.01 else fposmod(time_s * 1.15, 1.0))
		pulse_ring.scale = Vector3(p_sc, 1.0, p_sc)

		fill_disc.visible = hold_progress > 0.01
		if fill_disc.visible:
			var f_sc: float = clampf(hold_progress, 0.05, 1.0)
			fill_disc.scale = Vector3(f_sc, 1.0, f_sc)
			fill_mat.albedo_color = Color(0.35, 1.0, 0.52, 0.55 + 0.30 * hold_progress)

		beacon.visible = true
		var bob: float = 0.35 * sin(time_s * 5.5)
		beacon.position = Vector3(0.0, 1.15 + bob, 0.0)
		if hold_progress > 0.02:
			arrow_mat.albedo_color = Color(0.24, 1.0, 0.48)
			arrow_mat.emission = Color(0.18, 0.95, 0.42)
			sign_lbl.text = "HOLD! %d%%" % int(round(hold_progress * 100.0))
			sign_lbl.modulate = Color(0.45, 1.0, 0.58)
		else:
			arrow_mat.albedo_color = Color(1.0, 0.72, 0.14)
			arrow_mat.emission = Color(1.0, 0.56, 0.08)
			sign_lbl.text = "%s!" % (label_str if not label_str.is_empty() else "STOP")
			sign_lbl.modulate = Color(1.0, 0.92, 0.28)
		num_lbl.visible = false
	else:
		disc_mat.albedo_color = Color(0.24, 0.78, 0.66, 0.12)
		ring_mat.albedo_color = Color(0.45, 0.88, 0.76, 0.34)
		pulse_ring.visible = false
		fill_disc.visible = false
		beacon.visible = false
		num_lbl.visible = not label_str.is_empty()
		num_lbl.text = label_str
		num_lbl.modulate = Color(0.75, 0.95, 0.88, 0.62)


func _create_star_marker() -> Dictionary:
	var root := Node3D.new()
	_markers_root.add_child(root)

	var star_mat := StandardMaterial3D.new()
	star_mat.albedo_color = Color(1.0, 0.84, 0.12)
	star_mat.emission_enabled = true
	star_mat.emission = Color(1.0, 0.76, 0.06)
	star_mat.emission_energy_multiplier = 1.45
	star_mat.roughness = 0.22
	star_mat.metallic = 0.22

	var star := MeshInstance3D.new()
	star.mesh = _star_mesh
	star.material_override = star_mat
	root.add_child(star)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1.0, 0.86, 0.20, 0.68)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var ring := MeshInstance3D.new()
	ring.mesh = _make_annulus_mesh(0.50, 0.76, 20)
	ring.material_override = ring_mat
	ring.position.y = 0.044
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)

	return {"root": root, "star": star, "star_mat": star_mat, "ring": ring, "ring_mat": ring_mat}


func _update_star_marker(
	entry: Dictionary,
	pos_2d: Vector2,
	radius_val: float,
	is_active: bool,
	is_done: bool,
	time_s: float,
	idx: int
) -> void:
	var root: Node3D = entry["root"] as Node3D
	if is_done:
		root.visible = false
		return

	root.visible = true
	root.position = SimConstants.sim_to_world(pos_2d, 0.0)

	var star: MeshInstance3D = entry["star"] as MeshInstance3D
	var star_mat: StandardMaterial3D = entry["star_mat"] as StandardMaterial3D
	var ring: MeshInstance3D = entry["ring"] as MeshInstance3D
	var ring_mat: StandardMaterial3D = entry["ring_mat"] as StandardMaterial3D

	var sc: float = (1.18 if is_active else 0.86) * clampf(radius_val / 1.4, 0.75, 1.35)
	star.position.y = 0.92 + 0.18 * sin(time_s * 4.2 + float(idx) * 0.8)
	star.rotation = Vector3(0.42, time_s * (3.0 if is_active else 1.8) + float(idx) * 0.7, 0.0)
	star.scale = Vector3.ONE * sc
	star_mat.emission_energy_multiplier = 1.85 if is_active else 0.95
	ring.scale = Vector3.ONE * (0.95 if is_active else 0.72)
	ring_mat.albedo_color = Color(1.0, 0.86, 0.20, 0.78 if is_active else 0.36)


func _create_gate_marker() -> Dictionary:
	var root := Node3D.new()
	_markers_root.add_child(root)

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(1.0, 0.80, 0.16)
	post_mat.emission_enabled = true
	post_mat.emission = Color(1.0, 0.76, 0.10)
	post_mat.emission_energy_multiplier = 1.2
	post_mat.roughness = 0.35

	var orb_mat := StandardMaterial3D.new()
	orb_mat.albedo_color = Color(0.24, 1.0, 0.50)
	orb_mat.emission_enabled = true
	orb_mat.emission = Color(0.20, 0.96, 0.46)
	orb_mat.emission_energy_multiplier = 2.0
	orb_mat.roughness = 0.22

	var strip_mat := StandardMaterial3D.new()
	strip_mat.albedo_color = Color(0.24, 0.98, 0.50, 0.72)
	strip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	strip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	strip_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var post_m := CylinderMesh.new()
	post_m.top_radius = 0.20
	post_m.bottom_radius = 0.25
	post_m.height = 1.35
	post_m.radial_segments = 12

	var orb_m := SphereMesh.new()
	orb_m.radius = 0.28
	orb_m.height = 0.56

	var left_post := Node3D.new()
	var lp_body := MeshInstance3D.new()
	lp_body.mesh = post_m
	lp_body.material_override = post_mat
	lp_body.position.y = 0.675
	left_post.add_child(lp_body)
	var lp_orb := MeshInstance3D.new()
	lp_orb.mesh = orb_m
	lp_orb.material_override = orb_mat
	lp_orb.position.y = 1.52
	left_post.add_child(lp_orb)
	root.add_child(left_post)

	var right_post := Node3D.new()
	var rp_body := MeshInstance3D.new()
	rp_body.mesh = post_m
	rp_body.material_override = post_mat
	rp_body.position.y = 0.675
	right_post.add_child(rp_body)
	var rp_orb := MeshInstance3D.new()
	rp_orb.mesh = orb_m
	rp_orb.material_override = orb_mat
	rp_orb.position.y = 1.52
	right_post.add_child(rp_orb)
	root.add_child(right_post)

	var strip_m := PlaneMesh.new()
	strip_m.size = Vector2(1.0, 0.42)
	var strip := MeshInstance3D.new()
	strip.mesh = strip_m
	strip.material_override = strip_mat
	strip.position.y = 0.048
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(strip)

	return {
		"root": root,
		"left_post": left_post,
		"right_post": right_post,
		"strip": strip,
		"post_mat": post_mat,
		"orb_mat": orb_mat,
		"strip_mat": strip_mat,
	}


func _update_gate_marker(
	entry: Dictionary,
	pos_2d: Vector2,
	yaw_val: float,
	width_val: float,
	is_active: bool,
	is_done: bool,
	time_s: float
) -> void:
	var root: Node3D = entry["root"] as Node3D
	var left_post: Node3D = entry["left_post"] as Node3D
	var right_post: Node3D = entry["right_post"] as Node3D
	var strip: MeshInstance3D = entry["strip"] as MeshInstance3D
	var post_mat: StandardMaterial3D = entry["post_mat"] as StandardMaterial3D
	var orb_mat: StandardMaterial3D = entry["orb_mat"] as StandardMaterial3D
	var strip_mat: StandardMaterial3D = entry["strip_mat"] as StandardMaterial3D

	root.visible = true
	root.position = SimConstants.sim_to_world(pos_2d, 0.0)
	root.rotation.y = SimConstants.sim_yaw_to_world_rot_y(yaw_val)

	var half_w: float = width_val * 0.5
	left_post.position = Vector3(-half_w, 0.0, 0.0)
	right_post.position = Vector3(half_w, 0.0, 0.0)
	strip.scale = Vector3(width_val, 1.0, 1.0)

	if is_done:
		post_mat.albedo_color = Color(0.18, 0.88, 0.44)
		post_mat.emission = Color(0.14, 0.84, 0.38)
		post_mat.emission_energy_multiplier = 0.8
		orb_mat.albedo_color = Color(0.24, 0.96, 0.52)
		orb_mat.emission = Color(0.18, 0.94, 0.46)
		orb_mat.emission_energy_multiplier = 1.6
		strip_mat.albedo_color = Color(0.20, 0.92, 0.46, 0.34)
	elif is_active:
		var pulse: float = 0.78 + 0.35 * sin(time_s * 6.0)
		post_mat.albedo_color = Color(1.0, 0.82, 0.14)
		post_mat.emission = Color(1.0, 0.74, 0.08)
		post_mat.emission_energy_multiplier = 1.4 * pulse
		orb_mat.albedo_color = Color(0.26, 1.0, 0.52)
		orb_mat.emission = Color(0.22, 1.0, 0.48)
		orb_mat.emission_energy_multiplier = 2.6 * pulse
		strip_mat.albedo_color = Color(0.32, 1.0, 0.54, 0.78)
	else:
		post_mat.albedo_color = Color(0.86, 0.88, 0.92)
		post_mat.emission = Color(0.70, 0.76, 0.84)
		post_mat.emission_energy_multiplier = 0.3
		orb_mat.albedo_color = Color(0.92, 0.94, 0.98)
		orb_mat.emission = Color(0.72, 0.82, 0.94)
		orb_mat.emission_energy_multiplier = 0.55
		strip_mat.albedo_color = Color(0.86, 0.90, 0.95, 0.28)


func _create_garage_marker() -> Dictionary:
	var root := Node3D.new()
	_markers_root.add_child(root)

	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(0.24, 0.92, 1.0, 0.92)
	line_mat.emission_enabled = true
	line_mat.emission = Color(0.18, 0.86, 1.0)
	line_mat.emission_energy_multiplier = 2.0
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var fill_mat := StandardMaterial3D.new()
	fill_mat.albedo_color = Color(0.18, 0.78, 1.0, 0.22)
	fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var fill_m := PlaneMesh.new()
	fill_m.size = Vector2(1.0, 1.0)
	var fill := MeshInstance3D.new()
	fill.mesh = fill_m
	fill.material_override = fill_mat
	fill.position.y = 0.044
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)

	# 4 border bars (North, South, West, East)
	var bar_m := PlaneMesh.new()
	bar_m.size = Vector2(1.0, 1.0)
	var bars: Array[MeshInstance3D] = []
	for _k: int in range(4):
		var bmi := MeshInstance3D.new()
		bmi.mesh = bar_m
		bmi.material_override = line_mat
		bmi.position.y = 0.052
		bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(bmi)
		bars.append(bmi)

	# 4 glowing corner beacon orbs
	var orb_m := SphereMesh.new()
	orb_m.radius = 0.20
	orb_m.height = 0.40
	var orbs: Array[MeshInstance3D] = []
	for _k: int in range(4):
		var omi := MeshInstance3D.new()
		omi.mesh = orb_m
		omi.material_override = line_mat
		omi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(omi)
		orbs.append(omi)

	var park_lbl := Label3D.new()
	park_lbl.text = "PARK HERE!"
	park_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	park_lbl.no_depth_test = true
	park_lbl.font_size = 86
	park_lbl.outline_size = 20
	park_lbl.pixel_size = 0.0082
	park_lbl.modulate = Color(0.42, 0.94, 1.0)
	park_lbl.outline_modulate = Color(0.06, 0.10, 0.18)
	park_lbl.position = Vector3(0.0, 2.25, 0.0)
	park_lbl.visible = false
	root.add_child(park_lbl)

	return {
		"root": root,
		"fill": fill,
		"bars": bars,
		"orbs": orbs,
		"line_mat": line_mat,
		"fill_mat": fill_mat,
		"park_lbl": park_lbl,
	}


func _update_garage_marker(
	entry: Dictionary,
	pos_2d: Vector2,
	yaw_val: float,
	width_val: float,
	depth_val: float,
	is_active: bool,
	is_done: bool,
	hold_progress: float,
	time_s: float
) -> void:
	var root: Node3D = entry["root"] as Node3D
	var fill: MeshInstance3D = entry["fill"] as MeshInstance3D
	var bars: Array = entry["bars"] as Array
	var orbs: Array = entry["orbs"] as Array
	var line_mat: StandardMaterial3D = entry["line_mat"] as StandardMaterial3D
	var fill_mat: StandardMaterial3D = entry["fill_mat"] as StandardMaterial3D

	root.visible = true
	root.position = SimConstants.sim_to_world(pos_2d, 0.0)
	root.rotation.y = SimConstants.sim_yaw_to_world_rot_y(yaw_val)

	var pulse: float = 0.5 + 0.5 * sin(time_s * 5.4)
	var border_t: float = 0.22
	var hw: float = width_val * 0.5
	var hd: float = depth_val * 0.5

	fill.scale = Vector3(width_val, 1.0, depth_val)
	# North, South, West, East glowing outline bars
	(bars[0] as MeshInstance3D).position = Vector3(0.0, 0.052, -hd)
	(bars[0] as MeshInstance3D).scale = Vector3(width_val + border_t, 1.0, border_t)
	(bars[1] as MeshInstance3D).position = Vector3(0.0, 0.052, hd)
	(bars[1] as MeshInstance3D).scale = Vector3(width_val + border_t, 1.0, border_t)
	(bars[2] as MeshInstance3D).position = Vector3(-hw, 0.052, 0.0)
	(bars[2] as MeshInstance3D).scale = Vector3(border_t, 1.0, depth_val + border_t)
	(bars[3] as MeshInstance3D).position = Vector3(hw, 0.052, 0.0)
	(bars[3] as MeshInstance3D).scale = Vector3(border_t, 1.0, depth_val + border_t)

	var park_lbl: Label3D = entry.get("park_lbl", null) as Label3D
	if park_lbl != null:
		park_lbl.visible = is_active and not is_done
		if park_lbl.visible:
			park_lbl.position.y = 2.15 + 0.30 * sin(time_s * 5.2)
			if hold_progress > 0.02:
				park_lbl.text = "HOLD! %d%%" % int(round(hold_progress * 100.0))
				park_lbl.modulate = Color(0.45, 1.0, 0.58)
			else:
				park_lbl.text = "PARK HERE!"
				park_lbl.modulate = Color(0.42, 0.94, 1.0)

	var corners: Array[Vector3] = [
		Vector3(-hw, 0.52, -hd),
		Vector3(hw, 0.52, -hd),
		Vector3(-hw, 0.52, hd),
		Vector3(hw, 0.52, hd),
	]
	for k: int in range(4):
		var omi: MeshInstance3D = orbs[k] as MeshInstance3D
		omi.position = corners[k] + Vector3(0.0, 0.08 * pulse if is_active else 0.0, 0.0)

	if is_done:
		line_mat.albedo_color = Color(0.20, 0.96, 0.48, 0.90)
		fill_mat.albedo_color = Color(0.20, 0.92, 0.46, 0.36)
	elif is_active:
		var mix_t: float = maxf(pulse, hold_progress)
		var col: Color = Color(0.20, 0.88, 1.0).lerp(Color(0.26, 1.0, 0.56), mix_t)
		line_mat.albedo_color = Color(col.r, col.g, col.b, 0.96)
		fill_mat.albedo_color = Color(col.r, col.g, col.b, lerpf(0.18, 0.42, pulse) + hold_progress * 0.25)
	else:
		line_mat.albedo_color = Color(0.28, 0.72, 1.0, 0.45)
		fill_mat.albedo_color = Color(0.20, 0.62, 0.96, 0.12)


# ==============================================================================
# Subtle Ambient Animations (Stand Drivers & Sunny Park Fountain)
# ==============================================================================

func _animate_stand_drivers(lead_kart: KartPhysics.KartState, time_s: float) -> void:
	for i: int in range(_driver_torsos.size()):
		var torso: Node3D = _driver_torsos[i]
		var bob: float = 0.028 * sin(time_s * 3.4 + float(i) * 1.6)
		torso.position.y = _DRIVER_TORSO_BASE_Y + bob
		torso.rotation.z = 0.065 * sin(time_s * 2.2 + float(i) * 2.1)

	for i: int in range(_driver_heads.size()):
		var head: Node3D = _driver_heads[i]
		head.rotation.x = 0.04 * sin(time_s * 3.4 + float(i) * 1.6)
		if lead_kart != null:
			var kart_world: Vector3 = SimConstants.sim_to_world(lead_kart.pos, 0.0)
			var origin_pos: Vector3 = head.global_position if head.is_inside_tree() else _stand_world_pos
			var to_kart: Vector3 = kart_world - origin_pos
			var yaw_track: float = atan2(-to_kart.x, -to_kart.z)
			head.rotation.y = clampf(yaw_track, -0.75, 0.75)


func _animate_fountain(time_s: float) -> void:
	if _fountain_rings.is_empty():
		return
	var max_r: float = maxf(current_track.fountain_radius - 0.8, 1.8) if current_track != null else 2.8
	for i: int in range(_fountain_rings.size()):
		var phase: float = fposmod(time_s * 0.55 + float(i) * 0.5, 1.0)
		var sc: float = lerpf(0.65, max_r, phase)
		var rmi: MeshInstance3D = _fountain_rings[i]
		rmi.scale = Vector3(sc, 1.0, sc)
		var rmat: StandardMaterial3D = rmi.material_override as StandardMaterial3D
		if rmat != null:
			rmat.albedo_color.a = (1.0 - phase) * 0.75

	for d_idx: int in range(_fountain_droplets.size()):
		var ang: float = (float(d_idx) / float(_fountain_droplets.size())) * TAU + time_s * 0.35
		var t: float = fposmod(time_s * 1.25 + float(d_idx) * 0.125, 1.0)
		var rad_d: float = lerpf(0.18, 1.65, t)
		var y_d: float = 2.25 + 1.15 * t - 2.65 * t * t
		var dmi: MeshInstance3D = _fountain_droplets[d_idx]
		dmi.position = Vector3(cos(ang) * rad_d, maxf(y_d, 0.65), sin(ang) * rad_d)
		dmi.scale = Vector3.ONE * lerpf(0.7, 1.15, sin(t * PI))


func _find_primary_human(world: RaceWorld) -> KartPhysics.KartState:
	for k: KartPhysics.KartState in world.karts:
		if k.control_type == SimConstants.ControlType.HUMAN:
			return k
	return world.karts[0] if not world.karts.is_empty() else null


# ==============================================================================
# Shared Procedural Geometry Builders
# ==============================================================================

func _ensure_shared_meshes() -> void:
	if _star_mesh == null:
		_star_mesh = _make_3d_star_mesh(0.64, 0.30, 0.34)
	if _confetti_cluster_mesh == null:
		_confetti_cluster_mesh = _make_confetti_cluster_mesh()
	if _penguin_beak_mesh == null:
		_penguin_beak_mesh = _make_penguin_beak_mesh()
	if _pennant_flag_mesh == null:
		_pennant_flag_mesh = _make_pennant_flag_mesh(0.42, 0.26)
	if _stk_gantry_banner_tex == null:
		_stk_gantry_banner_tex = _make_stk_gantry_banner_texture()


static func _make_penguin_beak_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Plump friendly wedge beak pointing forward along -Z
	var base_ring: Array[Vector3] = [
		Vector3(0.0, 0.058, 0.02),
		Vector3(0.105, 0.0, 0.02),
		Vector3(0.0, -0.044, 0.02),
		Vector3(-0.105, 0.0, 0.02),
	]
	var mid_ring: Array[Vector3] = [
		Vector3(0.0, 0.032, -0.11),
		Vector3(0.068, -0.005, -0.11),
		Vector3(0.0, -0.032, -0.11),
		Vector3(-0.068, -0.005, -0.11),
	]
	var tip := Vector3(0.0, -0.015, -0.22)

	for i: int in range(4):
		var j: int = (i + 1) % 4
		_add_tri_flat_no_col(st, base_ring[i], mid_ring[i], mid_ring[j])
		_add_tri_flat_no_col(st, base_ring[i], mid_ring[j], base_ring[j])
		_add_tri_flat_no_col(st, mid_ring[i], tip, mid_ring[j])

	return st.commit()


static func _make_pennant_flag_mesh(length: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_h: float = height * 0.5
	# Double-sided thin triangular racing pennant pointing along +X
	_add_tri_flat_no_col(st, Vector3(0.0, half_h, 0.006), Vector3(length, 0.0, 0.0), Vector3(0.0, -half_h, 0.006))
	_add_tri_flat_no_col(st, Vector3(0.0, half_h, -0.006), Vector3(0.0, -half_h, -0.006), Vector3(length, 0.0, 0.0))
	return st.commit()


static func _make_3d_star_mesh(outer_r: float, inner_r: float, thickness: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var pts: Array[Vector3] = []
	for k: int in range(10):
		var ang: float = PI * 0.5 + (float(k) / 10.0) * TAU
		var r: float = outer_r if (k % 2 == 0) else inner_r
		pts.append(Vector3(cos(ang) * r, sin(ang) * r, 0.0))

	var front_hub := Vector3(0.0, 0.0, thickness)
	var back_hub := Vector3(0.0, 0.0, -thickness)

	for k: int in range(10):
		var p0: Vector3 = pts[k]
		var p1: Vector3 = pts[(k + 1) % 10]
		# Front pyramid face (+Z normal)
		_add_tri_flat_no_col(st, front_hub, p1, p0)
		# Back pyramid face (-Z normal)
		_add_tri_flat_no_col(st, back_hub, p0, p1)

	return st.commit()


static func _make_confetti_cluster_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var palette: Array[Color] = [
		Color.html("#ff3b8d"),
		Color.html("#ffe028"),
		Color.html("#22d3ee"),
		Color.html("#4ade80"),
		Color.html("#fb923c"),
		Color.html("#a855f7"),
	]
	var count: int = 28
	for i: int in range(count):
		var frac: float = float(i) / float(count)
		var ang: float = float(i) * 2.39996  # Golden angle spiral
		var dist: float = sqrt(frac) * 0.94
		var cx: float = cos(ang) * dist
		var cz: float = sin(ang) * dist
		var cy: float = 0.004 + float(i % 5) * 0.005
		var w: float = 0.14 if (i % 2 == 0) else 0.11
		var h: float = 0.09 if (i % 3 == 0) else 0.13
		var rot: float = float(i) * 1.15
		var dx := Vector3(cos(rot) * w, 0.0, sin(rot) * w)
		var dz := Vector3(-sin(rot) * h, 0.0, cos(rot) * h)
		var center := Vector3(cx, cy, cz)
		var col: Color = palette[i % palette.size()]
		_add_quad_up_col(st, center - dx - dz, center + dx - dz, center + dx + dz, center - dx + dz, col)
	return st.commit()


static func _make_chevron_mesh(width: float, depth: float, stroke: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = width * 0.5
	var tip_f := Vector3(0.0, 0.0, -depth * 0.5)
	var tip_b := Vector3(0.0, 0.0, -depth * 0.5 + stroke)
	var l_f := Vector3(-hw, 0.0, depth * 0.5 - stroke)
	var l_b := Vector3(-hw, 0.0, depth * 0.5)
	var r_f := Vector3(hw, 0.0, depth * 0.5 - stroke)
	var r_b := Vector3(hw, 0.0, depth * 0.5)

	_add_quad_up_plain(st, l_f, tip_f, tip_b, l_b)
	_add_quad_up_plain(st, tip_f, r_f, r_b, tip_b)
	return st.commit()


static func _make_annulus_mesh(r_inner: float, r_outer: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var in0 := Vector3(cos(a0) * r_inner, 0.0, sin(a0) * r_inner)
		var out0 := Vector3(cos(a0) * r_outer, 0.0, sin(a0) * r_outer)
		var in1 := Vector3(cos(a1) * r_inner, 0.0, sin(a1) * r_inner)
		var out1 := Vector3(cos(a1) * r_outer, 0.0, sin(a1) * r_outer)
		_add_quad_up_plain(st, in0, out0, out1, in1)
	return st.commit()


static func _make_disc_mesh(radius: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p0 := Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3.ZERO)
		st.set_normal(Vector3.UP)
		st.add_vertex(p0)
		st.set_normal(Vector3.UP)
		st.add_vertex(p1)
	return st.commit()


# ==============================================================================
# Procedural ImageTexture Generators (Fast, Zero External Assets!)
# ==============================================================================

static func _make_mowed_grass_texture(col_a: Color, col_b: Color) -> ImageTexture:
	var w: int = 128
	var h: int = 128
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(col_a)
	img.fill_rect(Rect2i(0, 0, w / 2, h), col_b)
	# Subtle natural lawn blades/speckles
	for i: int in range(420):
		var x: int = (i * 53 + 7) % w
		var y: int = (i * 97 + 19) % h
		var base_c: Color = col_b if x < w / 2 else col_a
		var c: Color = base_c.lightened(0.06) if (i % 2 == 0) else base_c.darkened(0.08)
		img.set_pixel(x, y, c)
		if x + 1 < w:
			img.set_pixel(x + 1, y, c)
	return ImageTexture.create_from_image(img)


static func _make_asphalt_texture(col_main: Color, col_grain: Color) -> ImageTexture:
	var w: int = 128
	var h: int = 128
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(col_main)
	for i: int in range(900):
		var x: int = (i * 73 + 11) % w
		var y: int = (i * 113 + 29) % h
		var c: Color = col_main.lightened(0.05) if (i % 3 == 0) else col_grain
		img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _make_park_road_texture() -> ImageTexture:
	var w: int = 128
	var h: int = 128
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	var base := Color.html("#5e4f47")
	var grout := Color.html("#4a3e37")
	var tile_alt := Color.html("#69584f")
	img.fill(base)
	for row: int in range(4):
		var y0: int = row * 32
		var x_shift: int = 16 if (row % 2 == 1) else 0
		for col_i: int in range(4):
			var x0: int = (col_i * 32 + x_shift) % w
			if (row + col_i) % 2 == 0:
				var rw: int = mini(30, w - x0)
				img.fill_rect(Rect2i(x0, y0 + 1, rw, 30), tile_alt)
		img.fill_rect(Rect2i(0, y0, w, 2), grout)
	for i: int in range(400):
		var x: int = (i * 67 + 5) % w
		var y: int = (i * 101 + 17) % h
		img.set_pixel(x, y, base.lightened(0.06) if (i % 2 == 0) else grout)
	return ImageTexture.create_from_image(img)


static func _make_stone_plaza_texture() -> ImageTexture:
	var w: int = 128
	var h: int = 128
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	var tile_a := Color.html("#bda17e")
	var tile_b := Color.html("#b0936f")
	var grout := Color.html("#8e7454")
	img.fill(tile_a)
	img.fill_rect(Rect2i(0, 0, 64, 64), tile_b)
	img.fill_rect(Rect2i(64, 64, 64, 64), tile_b)
	img.fill_rect(Rect2i(0, 0, w, 3), grout)
	img.fill_rect(Rect2i(0, 63, w, 3), grout)
	img.fill_rect(Rect2i(0, 0, 3, h), grout)
	img.fill_rect(Rect2i(63, 0, 3, h), grout)
	return ImageTexture.create_from_image(img)


static func _make_oak_planks_texture() -> ImageTexture:
	var w: int = 128
	var h: int = 128
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	var shades: Array[Color] = [
		Color.html("#a6743f"),
		Color.html("#9a6835"),
		Color.html("#b07e47"),
		Color.html("#9f6d39"),
	]
	var seam := Color.html("#6e461f")
	for row: int in range(8):
		var y0: int = row * 16
		var c: Color = shades[row % shades.size()]
		img.fill_rect(Rect2i(0, y0, w, 15), c)
		img.fill_rect(Rect2i(0, y0 + 15, w, 1), seam)
		# Staggered vertical plank joint
		var jx: int = ((row * 43 + 19) % 112) + 8
		img.fill_rect(Rect2i(jx, y0, 2, 16), seam)
		# Subtle wood grain streaks
		img.fill_rect(Rect2i(0, y0 + 5, w, 1), c.darkened(0.05))
		img.fill_rect(Rect2i(0, y0 + 10, w, 1), c.lightened(0.04))
	return ImageTexture.create_from_image(img)


static func _make_checkered_texture(rows: int, cols: int) -> ImageTexture:
	var sq: int = 16
	var w: int = cols * sq
	var h: int = rows * sq
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	var white := Color(0.96, 0.97, 0.98)
	var black := Color(0.09, 0.11, 0.14)
	for r: int in range(rows):
		for c: int in range(cols):
			img.fill_rect(Rect2i(c * sq, r * sq, sq, sq), white if ((r + c) % 2 == 0) else black)
	return ImageTexture.create_from_image(img)


static func _make_crossover_texture() -> ImageTexture:
	var sz: int = 128
	var img: Image = Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var asphalt := Color.html("#2f333a")
	var yellow := Color.html("#f8ca22")
	var white := Color(0.95, 0.96, 0.98)
	img.fill(asphalt)

	# Alternating yellow/white zebra warning bars on all 4 entry edges
	var stripes: int = 8
	var step: int = sz / stripes
	for i: int in range(stripes):
		var sc: Color = yellow if (i % 2 == 0) else white
		img.fill_rect(Rect2i(i * step, 2, step - 2, 8), sc)
		img.fill_rect(Rect2i(i * step, sz - 10, step - 2, 8), sc)
		img.fill_rect(Rect2i(2, i * step, 8, step - 2), sc)
		img.fill_rect(Rect2i(sz - 10, i * step, 8, step - 2), sc)

	# Subtle crisp white centre diamond marking the intersection focus
	for y: int in range(28, 100):
		for x: int in range(28, 100):
			var manhattan: int = absi(x - 64) + absi(y - 64)
			if manhattan >= 30 and manhattan <= 34:
				img.set_pixel(x, y, Color(0.88, 0.91, 0.95))
	return ImageTexture.create_from_image(img)


static func _make_garage_bay_texture() -> ImageTexture:
	var w: int = 128
	var h: int = 96
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	var tarmac := Color.html("#2d3646")
	var blue := Color.html("#2580f0")
	var white := Color(0.94, 0.96, 0.99)
	img.fill(tarmac)
	# Crisp painted blue U-border (West, East, South; North stays open toward road)
	img.fill_rect(Rect2i(0, 0, 8, h), blue)
	img.fill_rect(Rect2i(w - 8, 0, 8, h), blue)
	img.fill_rect(Rect2i(0, h - 8, w, 8), blue)
	# Crisp white inner parking outline + bold "P" badge in centre
	img.fill_rect(Rect2i(12, 4, 3, h - 16), white)
	img.fill_rect(Rect2i(w - 15, 4, 3, h - 16), white)
	img.fill_rect(Rect2i(12, h - 15, w - 24, 3), white)
	_draw_block_text(img, "P", 52, 26, 5, white)
	return ImageTexture.create_from_image(img)


static func _make_rc_school_mat_texture() -> ImageTexture:
	var w: int = 512
	var h: int = 224
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	var blue_outer := Color.html("#174ec2")
	var blue_inner := Color.html("#1f60e0")
	var navy_shadow := Color.html("#0e327f")
	var border_w := Color(0.97, 0.98, 1.0)
	var gold := Color.html("#facc15")
	var red_pill := Color.html("#e4322e")
	var rule_sky := Color.html("#93c5fd")

	img.fill(blue_outer)
	img.fill_rect(Rect2i(18, 18, w - 36, h - 36), blue_inner)

	# Crisp outer white border
	img.fill_rect(Rect2i(10, 10, w - 20, 8), border_w)
	img.fill_rect(Rect2i(10, h - 18, w - 20, 8), border_w)
	img.fill_rect(Rect2i(10, 10, 8, h - 20), border_w)
	img.fill_rect(Rect2i(w - 18, 10, 8, h - 20), border_w)

	# Crisp golden inner motorsport pinstripe
	img.fill_rect(Rect2i(22, 22, w - 44, 3), gold)
	img.fill_rect(Rect2i(22, h - 25, w - 44, 3), gold)
	img.fill_rect(Rect2i(22, 22, 3, h - 44), gold)
	img.fill_rect(Rect2i(w - 25, 22, 3, h - 44), gold)

	# Left circular Tux penguin crest medallion
	var tux_cx: float = 106.0
	var tux_cy: float = 112.0
	_img_fill_ellipse(img, tux_cx, tux_cy, 74.0, 74.0, gold)
	_img_fill_ellipse(img, tux_cx, tux_cy, 67.0, 67.0, border_w)
	_img_fill_ellipse(img, tux_cx, tux_cy, 60.0, 60.0, Color.html("#dbeafe"))
	_draw_tux_face_emblem(img, tux_cx, tux_cy - 2.0, 52.0, red_pill)

	# Right lettering: "[STK] * TUX" over "SCHOOL" (bold & razor-sharp from overhead)
	# Red rounded badge pill containing bold white "STK"
	_img_fill_rounded_rect(img, 219, 49, 106, 50, 12, border_w)
	_img_fill_rounded_rect(img, 222, 52, 100, 44, 10, red_pill)
	_draw_block_text(img, "STK", 231, 59, 5, navy_shadow)
	_draw_block_text(img, "STK", 229, 57, 5, border_w)

	# Bright golden separator dot
	_img_fill_ellipse(img, 347.0, 74.0, 7.5, 7.5, gold)

	# Bold golden "TUX"
	_draw_block_text(img, "TUX", 372, 60, 5, navy_shadow)
	_draw_block_text(img, "TUX", 369, 57, 5, gold)

	# Crisp divider rule with golden centre accent
	img.fill_rect(Rect2i(212, 111, 250, 4), rule_sky)
	img.fill_rect(Rect2i(310, 111, 54, 4), gold)

	# Bold crisp white "SCHOOL"
	_draw_block_text(img, "SCHOOL", 235, 131, 6, navy_shadow)
	_draw_block_text(img, "SCHOOL", 232, 128, 6, border_w)

	return ImageTexture.create_from_image(img)


static func _make_stk_gantry_banner_texture() -> ImageTexture:
	var w: int = 280
	var h: int = 88
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGB8)
	var blue := Color.html("#1a56cf")
	var blue_hi := Color.html("#2264e3")
	var navy_shadow := Color.html("#0d2c72")
	var white := Color(0.97, 0.98, 1.0)
	var gold := Color.html("#facc15")
	var red := Color.html("#e4322e")

	img.fill(gold)
	img.fill_rect(Rect2i(4, 4, w - 8, h - 8), white)
	img.fill_rect(Rect2i(7, 7, w - 14, h - 14), blue)
	img.fill_rect(Rect2i(7, 7, w - 14, (h - 14) / 2), blue_hi)

	# Tiny crisp red/white racing corner accents
	img.fill_rect(Rect2i(7, 7, 14, 14), red)
	img.fill_rect(Rect2i(w - 21, 7, 14, 14), red)
	img.fill_rect(Rect2i(7, h - 21, 14, 14), red)
	img.fill_rect(Rect2i(w - 21, h - 21, 14, 14), red)

	# Cute Tux penguin crest medallion on the left
	var tux_cx: float = 68.0
	var tux_cy: float = 44.0
	_img_fill_ellipse(img, tux_cx, tux_cy, 31.0, 31.0, gold)
	_img_fill_ellipse(img, tux_cx, tux_cy, 27.5, 27.5, white)
	_img_fill_ellipse(img, tux_cx, tux_cy, 24.5, 24.5, Color.html("#dbeafe"))
	_draw_tux_face_emblem(img, tux_cx, tux_cy - 1.0, 21.5, red)

	# Bold crisp "STK" lettering right beside Tux
	_draw_block_text(img, "STK", 123, 23, 7, navy_shadow)
	_draw_block_text(img, "STK", 120, 20, 7, white)

	return ImageTexture.create_from_image(img)


## Draw a crisp, high-contrast vector Tux the Penguin face into an Image.
static func _draw_tux_face_emblem(
	img: Image,
	cx: float,
	cy: float,
	r: float,
	scarf_col: Color
) -> void:
	var feather := Color(0.08, 0.11, 0.16)
	var sheen := Color(0.16, 0.21, 0.30)
	var white := Color(1.0, 1.0, 1.0)
	var blush := Color.html("#fda4af")
	var pupil := Color(0.05, 0.07, 0.11)
	var beak_dark := Color.html("#d45804")
	var beak_main := Color.html("#ff7e0e")
	var beak_hi := Color.html("#ffbb33")
	var gold := Color.html("#facc15")

	# Racing scarf collar curve at bottom edge of neck
	_img_fill_ellipse(img, cx, cy + r * 0.72, r * 0.56, r * 0.22, scarf_col)
	_img_fill_ellipse(img, cx, cy + r * 0.72, r * 0.18, r * 0.14, gold)

	# Plump glossy black penguin head
	_img_fill_ellipse(img, cx, cy - r * 0.02, r * 0.90, r * 0.84, feather)
	_img_fill_ellipse(img, cx - r * 0.28, cy - r * 0.46, r * 0.22, r * 0.09, sheen)

	# Snowy white lower-face cheek mask
	_img_fill_ellipse(img, cx - r * 0.28, cy + r * 0.20, r * 0.42, r * 0.36, white)
	_img_fill_ellipse(img, cx + r * 0.28, cy + r * 0.20, r * 0.42, r * 0.36, white)
	_img_fill_ellipse(img, cx, cy + r * 0.34, r * 0.56, r * 0.32, white)

	# Iconic black penguin forehead V-dip between the eyes
	_img_fill_triangle(
		img,
		Vector2(cx - r * 0.22, cy - r * 0.24),
		Vector2(cx + r * 0.22, cy - r * 0.24),
		Vector2(cx, cy + r * 0.02),
		feather
	)

	# Subtle cheerful cheek blush dots
	_img_fill_ellipse(img, cx - r * 0.44, cy + r * 0.28, r * 0.12, r * 0.08, blush)
	_img_fill_ellipse(img, cx + r * 0.44, cy + r * 0.28, r * 0.12, r * 0.08, blush)

	# Bright expressive eyes with glossy dark pupils and white sparkle catchlights
	for side_s: float in [-1.0, 1.0]:
		var ex: float = cx + side_s * r * 0.28
		var ey: float = cy - r * 0.11
		_img_fill_ellipse(img, ex, ey, r * 0.19, r * 0.23, white)
		_img_fill_ellipse(img, cx + side_s * r * 0.24, ey + r * 0.02, r * 0.11, r * 0.14, pupil)
		_img_fill_ellipse(img, cx + side_s * r * 0.20 - r * 0.02, ey - r * 0.05, r * 0.055, r * 0.055, white)

	# Bright orange penguin diamond/wedge beak
	_img_fill_triangle(
		img,
		Vector2(cx - r * 0.35, cy + r * 0.14),
		Vector2(cx + r * 0.35, cy + r * 0.14),
		Vector2(cx, cy + r * 0.47),
		beak_dark
	)
	_img_fill_triangle(
		img,
		Vector2(cx - r * 0.34, cy + r * 0.14),
		Vector2(cx + r * 0.34, cy + r * 0.14),
		Vector2(cx, cy - r * 0.04),
		beak_main
	)
	_img_fill_triangle(
		img,
		Vector2(cx - r * 0.30, cy + r * 0.14),
		Vector2(cx + r * 0.30, cy + r * 0.14),
		Vector2(cx, cy + r * 0.38),
		beak_main
	)
	_img_fill_ellipse(img, cx, cy + r * 0.09, r * 0.16, r * 0.06, beak_hi)


static func _img_fill_ellipse(
	img: Image,
	cx: float,
	cy: float,
	rx: float,
	ry: float,
	col: Color
) -> void:
	if rx <= 0.0 or ry <= 0.0:
		return
	var w: int = img.get_width()
	var h: int = img.get_height()
	var y_min: int = maxi(0, int(floor(cy - ry)))
	var y_max: int = mini(h - 1, int(ceil(cy + ry)))
	for y: int in range(y_min, y_max + 1):
		var dy: float = (float(y) + 0.5 - cy) / ry
		var t: float = 1.0 - dy * dy
		if t <= 0.0:
			continue
		var dx: float = rx * sqrt(t)
		var x0: int = maxi(0, int(round(cx - dx)))
		var x1: int = mini(w, int(round(cx + dx)))
		if x1 > x0:
			img.fill_rect(Rect2i(x0, y, x1 - x0, 1), col)


static func _img_fill_triangle(
	img: Image,
	p0: Vector2,
	p1: Vector2,
	p2: Vector2,
	col: Color
) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var y_min: int = maxi(0, int(floor(minf(p0.y, minf(p1.y, p2.y)))))
	var y_max: int = mini(h - 1, int(ceil(maxf(p0.y, maxf(p1.y, p2.y)))))
	var edges: Array[Array] = [[p0, p1], [p1, p2], [p2, p0]]
	for y: int in range(y_min, y_max + 1):
		var fy: float = float(y) + 0.5
		var xs: Array[float] = []
		for e: Array in edges:
			var a: Vector2 = e[0] as Vector2
			var b: Vector2 = e[1] as Vector2
			if (a.y <= fy and b.y > fy) or (b.y <= fy and a.y > fy):
				var frac: float = (fy - a.y) / (b.y - a.y)
				xs.append(lerpf(a.x, b.x, frac))
		if xs.size() >= 2:
			xs.sort()
			var x0: int = maxi(0, int(round(xs[0])))
			var x1: int = mini(w, int(round(xs[xs.size() - 1])))
			if x1 > x0:
				img.fill_rect(Rect2i(x0, y, x1 - x0, 1), col)


static func _img_fill_rounded_rect(
	img: Image,
	x: int,
	y: int,
	rw: int,
	rh: int,
	radius: int,
	col: Color
) -> void:
	var r: int = clampi(radius, 0, mini(rw / 2, rh / 2))
	if r <= 0:
		img.fill_rect(Rect2i(x, y, rw, rh), col)
		return
	img.fill_rect(Rect2i(x + r, y, rw - 2 * r, rh), col)
	img.fill_rect(Rect2i(x, y + r, rw, rh - 2 * r), col)
	var fr: float = float(r)
	_img_fill_ellipse(img, float(x + r), float(y + r), fr, fr, col)
	_img_fill_ellipse(img, float(x + rw - r), float(y + r), fr, fr, col)
	_img_fill_ellipse(img, float(x + r), float(y + rh - r), fr, fr, col)
	_img_fill_ellipse(img, float(x + rw - r), float(y + rh - r), fr, fr, col)


## Crisp built-in 5x7 pixel-block uppercase font rasterizer for zero-dependency ImageTextures.
static func _draw_block_text(img: Image, text: String, x0: int, y0: int, scale_px: int, col: Color) -> void:
	const GLYPHS: Dictionary = {
		"A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
		"C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
		"D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
		"E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
		"H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
		"I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
		"K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
		"L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
		"O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
		"P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
		"R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
		"S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
		"T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
		"U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
		"X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
		" ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"],
	}
	var cx: int = x0
	for i: int in range(text.length()):
		var ch: String = text.substr(i, 1)
		if GLYPHS.has(ch):
			var rows: Array = GLYPHS[ch] as Array
			for r: int in range(rows.size()):
				var row_str: String = String(rows[r])
				for c: int in range(row_str.length()):
					if row_str.substr(c, 1) == "1":
						img.fill_rect(Rect2i(cx + c * scale_px, y0 + r * scale_px, scale_px, scale_px), col)
		cx += 6 * scale_px


# ==============================================================================
# Low-Level Mesh & Box Helpers
# ==============================================================================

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


static func _add_quad_up_plain(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> void:
	st.set_normal(Vector3.UP)
	st.add_vertex(p0)
	st.set_normal(Vector3.UP)
	st.add_vertex(p1)
	st.set_normal(Vector3.UP)
	st.add_vertex(p2)

	st.set_normal(Vector3.UP)
	st.add_vertex(p0)
	st.set_normal(Vector3.UP)
	st.add_vertex(p2)
	st.set_normal(Vector3.UP)
	st.add_vertex(p3)


static func _add_quad_up_col(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color) -> void:
	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(p0)
	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(p1)
	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(p2)

	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(p0)
	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(p2)
	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(p3)


static func _add_tri_up_col(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(a)
	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(b)
	st.set_normal(Vector3.UP)
	st.set_color(col)
	st.add_vertex(c)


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


static func _add_tri_flat_no_col(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n: Vector3 = (c - a).cross(b - a).normalized()
	st.set_normal(n)
	st.add_vertex(a)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_normal(n)
	st.add_vertex(c)
