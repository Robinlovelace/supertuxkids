class_name TrackData
extends RefCounted

## Declarative track definitions, smooth closed-loop spline sampling,
## signed-distance corridor collision queries (including Figure-8 crossover union
## and optional Lesson 5 driveway garage bay pocket), ordered checkpoints,
## start grids, item/boost pads, cones, and camera presets for all 4 layouts.
##
## 100% pure RefCounted GDScript with zero SceneTree / Node dependencies.

const TRACK_IDS: Array[String] = [
	"backyard_oval",
	"backyard_figure8",
	"sunny_park",
	"toyroom_circuit",
]

const SPLINE_SAMPLES: int = 256


class SplineSample:
	extends RefCounted
	var s: float = 0.0
	var progress: float = 0.0
	var pos: Vector2 = Vector2.ZERO
	var tangent: Vector2 = Vector2(1.0, 0.0)
	var normal_left: Vector2 = Vector2(0.0, 1.0)
	var road_half_width: float = 3.0


class ProjectionResult:
	extends RefCounted
	var s: float = 0.0
	var progress: float = 0.0
	var closest_point: Vector2 = Vector2.ZERO
	var tangent: Vector2 = Vector2(1.0, 0.0)
	var distance: float = 0.0
	var signed_lateral: float = 0.0
	var inward_normal: Vector2 = Vector2(0.0, 1.0)
	var road_half_width: float = 3.0
	## Signed distance to playable corridor wall (< 0 inside road/garage, 0 on wall, > 0 outside)
	var corridor_sdf: float = 0.0
	var wall_tangent: Vector2 = Vector2(1.0, 0.0)
	var in_garage_bay: bool = false


class CheckpointDef:
	extends RefCounted
	var id: int = 0
	var s: float = 0.0
	var progress: float = 0.0
	var center: Vector2 = Vector2.ZERO
	var forward: Vector2 = Vector2(1.0, 0.0)
	var p_left: Vector2 = Vector2.ZERO
	var p_right: Vector2 = Vector2.ZERO
	var half_width: float = 3.25
	var is_lap_line: bool = false


class SpawnTransform:
	extends RefCounted
	var pos: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var grid_slot: int = 0


class PadDef:
	extends RefCounted
	var id: int = 0
	var pos: Vector2 = Vector2.ZERO
	var yaw: float = 0.0
	var radius: float = 1.5
	var s: float = 0.0


var track_id: String = "backyard_oval"
var display_name: String = "Backyard Driveway Oval"
var theme: String = "backyard"
var description: String = ""
var arena_size: Vector2 = Vector2(40.0, 26.0)
var road_width: float = 6.5
var road_half_width: float = 3.25
var total_length: float = 0.0

var has_crossover: bool = false
var crossover_center: Vector2 = Vector2.ZERO
var crossover_radius: float = 0.0

var fountain_center: Vector2 = Vector2.ZERO
var fountain_radius: float = 0.0

var driver_stand_pos: Vector2 = Vector2(0.0, -16.8)

# Uniform arc-length closed spline arrays (SPLINE_SAMPLES points)
var spline_points: PackedVector2Array = PackedVector2Array()
var spline_tangents: PackedVector2Array = PackedVector2Array()
var spline_s: PackedFloat32Array = PackedFloat32Array()

var _checkpoints: Array[CheckpointDef] = []
var _start_grid: Array[SpawnTransform] = []
var _item_pads: Array[PadDef] = []
var _boost_pads: Array[PadDef] = []
var _cones: Array[Vector2] = []
var _garage_bay: Dictionary = {"enabled": false}
var _garage_bay_open: bool = false
var _camera_presets: Dictionary = {}
var _theme_metadata: Dictionary = {}


static func get_track_ids() -> Array[String]:
	return TRACK_IDS.duplicate()


static func create(id: String) -> TrackData:
	var td := TrackData.new()
	match id:
		"backyard_oval":
			td._build_backyard_oval()
		"backyard_figure8":
			td._build_backyard_figure8()
		"sunny_park":
			td._build_sunny_park()
		"toyroom_circuit":
			td._build_toyroom_circuit()
		_:
			td._build_backyard_oval()
	return td


func set_garage_bay_open(is_open: bool) -> void:
	_garage_bay_open = is_open and bool(_garage_bay.get("enabled", false))
	_garage_bay["is_open"] = _garage_bay_open


func is_garage_bay_open() -> bool:
	return _garage_bay_open


func get_checkpoints() -> Array[CheckpointDef]:
	return _checkpoints


func get_start_grid() -> Array[SpawnTransform]:
	return _start_grid


func get_item_pads() -> Array[PadDef]:
	return _item_pads


func get_boost_pads() -> Array[PadDef]:
	return _boost_pads


func get_cones() -> Array[Vector2]:
	return _cones


func get_garage_bay() -> Dictionary:
	return _garage_bay.duplicate(true)


func get_camera_presets() -> Dictionary:
	return _camera_presets.duplicate(true)


func get_theme_metadata() -> Dictionary:
	return _theme_metadata.duplicate(true)


## Returns true if pos lies inside the visual painted garage bay rectangle (for Lesson 5 parking).
func is_point_in_garage_bay(pos: Vector2, margin: float = 0.0) -> bool:
	if not bool(_garage_bay.get("enabled", false)):
		return false
	var center: Vector2 = _garage_bay["center"]
	var size: Vector2 = _garage_bay["size"]
	var hx: float = maxf(size.x * 0.5 - margin, 0.1)
	var hy: float = maxf(size.y * 0.5 - margin, 0.1)
	return absf(pos.x - center.x) <= hx and absf(pos.y - center.y) <= hy


## Sample smooth closed-loop centreline at arc-length s (wraps modulo total_length).
func sample_point(s: float) -> SplineSample:
	var res := SplineSample.new()
	var n: int = spline_points.size()
	if n == 0 or total_length <= 0.0001:
		return res

	var wrapped_s: float = fposmod(s, total_length)
	var prog: float = wrapped_s / total_length
	var f_idx: float = prog * float(n)
	var i0: int = int(floor(f_idx)) % n
	var i1: int = (i0 + 1) % n
	var frac: float = f_idx - floor(f_idx)

	var p0: Vector2 = spline_points[i0]
	var p1: Vector2 = spline_points[i1]
	var t0: Vector2 = spline_tangents[i0]
	var t1: Vector2 = spline_tangents[i1]

	var tang: Vector2 = t0.lerp(t1, frac)
	if tang.length_squared() < 0.00001:
		tang = t0
	else:
		tang = tang.normalized()

	res.s = wrapped_s
	res.progress = prog
	res.pos = p0.lerp(p1, frac)
	res.tangent = tang
	res.normal_left = Vector2(-tang.y, tang.x)
	res.road_half_width = road_half_width
	return res


func sample_at_progress(progress: float) -> SplineSample:
	return sample_point(fposmod(progress, 1.0) * total_length)


## Global projection onto the full track corridor (and open garage bay union if enabled).
## Ideal for exact soft-wall SDF collision, including seamless Figure-8 crossover union!
func project_point(pos: Vector2) -> ProjectionResult:
	var best: ProjectionResult = _project_global_fast(pos)
	if _garage_bay_open and bool(_garage_bay.get("enabled", false)):
		_apply_garage_bay_union(pos, best)
	return best


## Branch-aware projection centred near hint_s (for Figure-8 progress, standings, AI, and wrong-way).
## Falls back to global projection if the kart is far away from the local window.
func project_point_with_hint(pos: Vector2, hint_s: float, window_fraction: float = 0.16) -> ProjectionResult:
	var n: int = spline_points.size()
	if n == 0 or total_length <= 0.0001:
		return ProjectionResult.new()

	var wrapped_hint: float = fposmod(hint_s, total_length)
	var center_idx: int = int(round((wrapped_hint / total_length) * float(n))) % n
	var frac: float = clampf(window_fraction, 0.06, 0.45) if has_crossover else 0.10
	var half_span: int = maxi(int(round(float(n) * frac)), 8)
	var start_idx: int = posmod(center_idx - half_span, n)
	var count: int = mini(half_span * 2 + 1, n)

	var local_proj: ProjectionResult = _project_segment_range(pos, start_idx, count)
	if local_proj.distance <= road_half_width * 2.2:
		if _garage_bay_open and bool(_garage_bay.get("enabled", false)):
			_apply_garage_bay_union(pos, local_proj)
		return local_proj
	var global_proj: ProjectionResult = _project_global_fast(pos)
	if _garage_bay_open and bool(_garage_bay.get("enabled", false)):
		_apply_garage_bay_union(pos, global_proj)
	return global_proj


## Coarse-to-fine exact global projection: scans every 8th sample (32 checks),
## keeps up to 2 separated coarse minima (handles Figure-8 crossing branches!),
## then refines exact segment distances only inside those local windows.
func _project_global_fast(pos: Vector2) -> ProjectionResult:
	var n: int = spline_points.size()
	if n <= 48:
		return _project_segment_range(pos, 0, n)

	const STRIDE: int = 8
	var best_idx: int = 0
	var best_d2: float = INF
	var i: int = 0
	while i < n:
		var d2: float = pos.distance_squared_to(spline_points[i])
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
		i += STRIDE

	var res: ProjectionResult = _project_segment_range(pos, posmod(best_idx - STRIDE, n), STRIDE * 2 + 1)

	# On crossover tracks (Figure-8), also check the best coarse point from the opposite branch
	if has_crossover:
		var second_idx: int = -1
		var second_d2: float = INF
		var j: int = 0
		while j < n:
			var cyclic_gap: int = mini(absi(j - best_idx), n - absi(j - best_idx))
			if cyclic_gap >= STRIDE * 3:
				var d2_b: float = pos.distance_squared_to(spline_points[j])
				if d2_b < second_d2:
					second_d2 = d2_b
					second_idx = j
			j += STRIDE
		if second_idx >= 0 and second_d2 < (res.distance + 4.5) * (res.distance + 4.5):
			var alt: ProjectionResult = _project_segment_range(pos, posmod(second_idx - STRIDE, n), STRIDE * 2 + 1)
			if alt.distance < res.distance:
				res = alt
	return res


func _project_segment_range(pos: Vector2, start_idx: int, count: int) -> ProjectionResult:
	var n: int = spline_points.size()
	var res := ProjectionResult.new()
	res.road_half_width = road_half_width
	if n == 0 or total_length <= 0.0001:
		return res

	var best_dist_sq: float = INF
	var best_i: int = 0
	var best_u: float = 0.0
	var best_pt: Vector2 = spline_points[0]

	for step_k: int in range(count):
		var i: int = (start_idx + step_k) % n
		var j: int = (i + 1) % n
		var a: Vector2 = spline_points[i]
		var b: Vector2 = spline_points[j]
		var ab: Vector2 = b - a
		var ab_len_sq: float = ab.length_squared()
		var u: float = 0.0
		if ab_len_sq > 0.0000001:
			u = clampf((pos - a).dot(ab) / ab_len_sq, 0.0, 1.0)
		var pt: Vector2 = a + ab * u
		var d_sq: float = pos.distance_squared_to(pt)
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best_i = i
			best_u = u
			best_pt = pt

	var seg_len: float = total_length / float(n)
	var s_val: float = fposmod(spline_s[best_i] + best_u * seg_len, total_length)
	var i_next: int = (best_i + 1) % n
	var tang: Vector2 = spline_tangents[best_i].lerp(spline_tangents[i_next], best_u)
	if tang.length_squared() < 0.00001:
		tang = spline_tangents[best_i]
	else:
		tang = tang.normalized()

	var left_n: Vector2 = Vector2(-tang.y, tang.x)
	var diff: Vector2 = pos - best_pt
	var dist: float = sqrt(best_dist_sq)
	var signed_lat: float = diff.dot(left_n)

	var inward_n: Vector2
	if dist > 0.0001:
		inward_n = -diff / dist
	else:
		inward_n = left_n

	# Wall tangent oriented with forward spline direction
	var wall_t: Vector2 = Vector2(inward_n.y, -inward_n.x)
	if wall_t.dot(tang) < 0.0:
		wall_t = -wall_t

	res.s = s_val
	res.progress = s_val / total_length
	res.closest_point = best_pt
	res.tangent = tang
	res.distance = dist
	res.signed_lateral = signed_lat
	res.inward_normal = inward_n
	res.corridor_sdf = dist - road_half_width
	res.wall_tangent = wall_t
	res.in_garage_bay = false
	return res


func _apply_garage_bay_union(pos: Vector2, proj: ProjectionResult) -> void:
	# Walkable pocket overlaps inside the road boundary so driving/reversing across
	# the driveway doorway has zero threshold lip while walls remain solid and bouncy.
	var walk_center: Vector2 = _garage_bay["walkable_center"]
	var walk_half: Vector2 = _garage_bay["walkable_half"]
	var rel: Vector2 = pos - walk_center
	var q: Vector2 = Vector2(absf(rel.x), absf(rel.y)) - walk_half

	var box_sdf: float
	var box_inward_n: Vector2
	if q.x > 0.0 or q.y > 0.0:
		var outside := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0))
		box_sdf = outside.length()
		var out_dir: Vector2 = outside / maxf(box_sdf, 0.0001)
		box_inward_n = Vector2(
			-out_dir.x * (1.0 if rel.x >= 0.0 else -1.0),
			-out_dir.y * (1.0 if rel.y >= 0.0 else -1.0)
		).normalized()
	else:
		# Inside box: negative distance to nearest wall
		if q.x > q.y:
			box_sdf = q.x
			box_inward_n = Vector2(-1.0 if rel.x >= 0.0 else 1.0, 0.0)
		else:
			box_sdf = q.y
			box_inward_n = Vector2(0.0, -1.0 if rel.y >= 0.0 else 1.0)

	if box_sdf < proj.corridor_sdf:
		proj.corridor_sdf = box_sdf
		proj.inward_normal = box_inward_n
		proj.wall_tangent = Vector2(-box_inward_n.y, box_inward_n.x)
		proj.in_garage_bay = true


# ==============================================================================
# Track 1: Backyard Driveway Oval (40x26, road width 6.5, garage bay, cones)
# ==============================================================================

func _build_backyard_oval() -> void:
	track_id = "backyard_oval"
	display_name = "Backyard Driveway Oval"
	theme = "backyard"
	description = "Wide sunlit driveway oval with foam bumper rails, training cones, and a painted garage bay."
	arena_size = Vector2(40.0, 26.0)
	road_width = 6.5
	road_half_width = 3.25
	has_crossover = false
	fountain_radius = 0.0
	driver_stand_pos = Vector2(0.0, -16.8)

	# Exact stadium geometry matching docs/GAME_DESIGN.md:
	# South straight y = -9.0 (x in [-9, +9]), North straight y = +9.0, radius = 9.0
	# Start at s = 0 -> (0.0, -9.0) heading +X East (CCW loop)
	var half_str: float = 9.0
	var rad: float = 9.0
	var str_len: float = half_str * 2.0
	var arc_len: float = PI * rad
	var perim: float = 2.0 * str_len + 2.0 * arc_len

	var raw_pts: PackedVector2Array = PackedVector2Array()
	raw_pts.resize(SPLINE_SAMPLES)
	for k: int in range(SPLINE_SAMPLES):
		# Offset by +half_str so k=0 sits at (0.0, -9.0)
		var d: float = fposmod((float(k) / float(SPLINE_SAMPLES)) * perim + half_str, perim)
		var p: Vector2
		if d < str_len:
			p = Vector2(-half_str + d, -rad)
		elif d < str_len + arc_len:
			var ang_e: float = -PI * 0.5 + ((d - str_len) / arc_len) * PI
			p = Vector2(half_str + cos(ang_e) * rad, sin(ang_e) * rad)
		elif d < 2.0 * str_len + arc_len:
			p = Vector2(half_str - (d - str_len - arc_len), rad)
		else:
			var ang_w: float = PI * 0.5 + ((d - 2.0 * str_len - arc_len) / arc_len) * PI
			p = Vector2(-half_str + cos(ang_w) * rad, sin(ang_w) * rad)
		raw_pts[k] = p

	_finalize_spline(raw_pts)

	# 4 ordered checkpoints: East, North, West, South Start/Finish
	_build_checkpoints_at_progress([0.25, 0.50, 0.75, 0.0], 3)

	# 4 staggered start grid slots just behind Start/Finish (0, -9)
	_build_start_grid(2.0, 2.5, 0.95)

	# 4 gift-star item pads & 2 boost chevron pads
	_build_item_pads_at([
		{"p": 0.14, "lat": -0.9},
		{"p": 0.38, "lat": 0.9},
		{"p": 0.64, "lat": -0.9},
		{"p": 0.88, "lat": 0.9},
	])
	_build_boost_pads_at([
		{"p": 0.48, "lat": 0.0},
		{"p": 0.94, "lat": 0.0},
	])

	# Knockable foam cones placed on wide road edges (Lesson 5 overrides with 5-cone slalom)
	_cones = [
		Vector2(6.5, -11.3),
		Vector2(-10.5, 11.3),
		Vector2(10.5, 11.3),
		Vector2(19.6, 3.0),
		Vector2(-19.6, -3.0),
		Vector2(-10.0, -11.3),
	]

	# Painted driveway garage bay off south-west edge (connects cleanly to south road y = -12.25)
	_garage_bay = {
		"enabled": true,
		"is_open": false,
		"center": Vector2(-5.5, -13.8),
		"size": Vector2(4.4, 2.8),
		"entry_yaw": -PI * 0.5,
		"open_side": "north",
		# Walkable pocket overlaps inside south straight up to y = -11.0 for zero doorway lip
		"walkable_center": Vector2(-5.5, -13.1),
		"walkable_half": Vector2(2.2, 2.1),
	}
	_garage_bay_open = false

	_camera_presets = {
		"overhead": {
			"pos": Vector3(0.0, 45.5, 20.5),
			"target": Vector3(0.0, 0.0, 2.0),
			"fov": 38.0,
		},
		"drivers_stand": {
			"pos": Vector3(0.0, 10.6, 18.2),
			"target": Vector3(0.0, 0.2, 0.0),
			"fov": 46.0,
			"pan_bounds": Vector2(7.5, 4.5),
		},
		"chase": {
			"distance": 4.8,
			"height": 2.4,
			"fov": 58.0,
		},
		"cam_forward_2d": Vector2(0.0, 1.0),
	}

	_theme_metadata = {
		"theme": "backyard",
		"border_style": "foam_rails",
		"surface_color": Color(0.20, 0.22, 0.26),
		"ground_color_a": Color(0.24, 0.49, 0.20),
		"ground_color_b": Color(0.28, 0.55, 0.23),
		"border_color_a": Color(0.92, 0.20, 0.18),
		"border_color_b": Color(0.96, 0.96, 0.97),
		"has_infield_mat": true,
		"infield_mat_label": "RC SCHOOL",
	}


# ==============================================================================
# Track 2: Backyard Figure-8 (44x28, road width 5.5, 90-deg striped crossover)
# ==============================================================================

func _build_backyard_figure8() -> void:
	track_id = "backyard_figure8"
	display_name = "Backyard Figure-8"
	theme = "backyard"
	description = "Smooth circle-tangent Figure-8 with a striped 90-degree crossover for fluid away/toward switching."
	arena_size = Vector2(44.0, 28.0)
	road_width = 5.5
	road_half_width = 2.75
	has_crossover = true
	crossover_center = Vector2.ZERO
	crossover_radius = 4.2
	fountain_radius = 0.0
	driver_stand_pos = Vector2(0.0, -15.8)

	# Analytical circle-tangent Figure-8:
	#   Circle radius R = 8.0, centres at (+C, 0) and (-C, 0) with C = R * sqrt(2) = 11.3137
	#   Exact 90-deg right-angle crossing at (0, 0); minimum turning radius = 8.0 everywhere!
	#   s = 0 starts at West loop bottom (-C, -R) heading +X East right in front of the driver's stand.
	var r: float = 8.0
	var c_x: float = r * sqrt(2.0)
	var s2: float = r / sqrt(2.0)

	var raw_pts: PackedVector2Array = PackedVector2Array()
	# Seg A: West circle CCW from -PI/2 to -PI/4 (45 deg)
	for k: int in range(20):
		var ang: float = -PI * 0.5 + (PI * 0.25) * (float(k) / 20.0)
		raw_pts.append(Vector2(-c_x + r * cos(ang), r * sin(ang)))
	# Seg B: SW -> NE straight crossing (0, 0) heading +45 deg AWAY
	for k: int in range(48):
		var u: float = float(k) / 48.0
		raw_pts.append(Vector2(lerpf(-s2, s2, u), lerpf(-s2, s2, u)))
	# Seg C: East circle CW from +3*PI/4 down to -3*PI/4 (270 deg)
	for k: int in range(112):
		var ang: float = 0.75 * PI - (1.5 * PI) * (float(k) / 112.0)
		raw_pts.append(Vector2(c_x + r * cos(ang), r * sin(ang)))
	# Seg D: SE -> NW straight crossing (0, 0) heading +135 deg AWAY
	for k: int in range(48):
		var u: float = float(k) / 48.0
		raw_pts.append(Vector2(lerpf(s2, -s2, u), lerpf(-s2, s2, u)))
	# Seg E: West circle CCW from +PI/4 to +3*PI/2 (225 deg back to -PI/2)
	for k: int in range(96):
		var ang: float = 0.25 * PI + (1.25 * PI) * (float(k) / 96.0)
		raw_pts.append(Vector2(-c_x + r * cos(ang), r * sin(ang)))

	_finalize_spline(raw_pts)

	# 6 ordered anti-cheat checkpoints well clear of the (0, 0) crossover (which lies at p~0.13 & p~0.59):
	# East North -> East Apex (TOWARD) -> East South -> West North -> West Apex (TOWARD) -> SW Start/Finish
	_build_checkpoints_at_progress([0.24, 0.36, 0.48, 0.72, 0.84, 0.0], 5)

	# 4 staggered start grid slots along West bottom curve behind Start/Finish
	_build_start_grid(2.0, 2.4, 0.85)

	# 4 gift-star item pads & 2 boost chevron pads (all clear of the crossover)
	_build_item_pads_at([
		{"p": 0.28, "lat": 0.6},
		{"p": 0.44, "lat": -0.6},
		{"p": 0.76, "lat": 0.6},
		{"p": 0.90, "lat": -0.6},
	])
	_build_boost_pads_at([
		{"p": 0.19, "lat": 0.0},
		{"p": 0.66, "lat": 0.0},
	])

	# Cones framing the outer shoulders and crossover apron corners
	_cones = [
		Vector2(0.0, 5.2),
		Vector2(0.0, -5.2),
		Vector2(5.2, 0.0),
		Vector2(-5.2, 0.0),
		Vector2(11.3, 10.2),
		Vector2(-11.3, 10.2),
	]

	_garage_bay = {"enabled": false, "is_open": false}
	_garage_bay_open = false

	_camera_presets = {
		"overhead": {
			"pos": Vector3(0.0, 47.0, 21.0),
			"target": Vector3(0.0, 0.0, 1.5),
			"fov": 38.0,
		},
		"drivers_stand": {
			"pos": Vector3(0.0, 11.2, 19.0),
			"target": Vector3(0.0, 0.2, 0.0),
			"fov": 47.0,
			"pan_bounds": Vector2(8.5, 4.5),
		},
		"chase": {
			"distance": 4.8,
			"height": 2.4,
			"fov": 58.0,
		},
		"cam_forward_2d": Vector2(0.0, 1.0),
	}

	_theme_metadata = {
		"theme": "backyard",
		"border_style": "foam_rails",
		"surface_color": Color(0.20, 0.22, 0.26),
		"ground_color_a": Color(0.24, 0.49, 0.20),
		"ground_color_b": Color(0.28, 0.55, 0.23),
		"border_color_a": Color(0.92, 0.20, 0.18),
		"border_color_b": Color(0.96, 0.96, 0.97),
		"has_crossover_stripes": true,
		"crossover_center": Vector2.ZERO,
		"crossover_radius": 4.2,
	}


# ==============================================================================
# Track 3: Sunny Park Courtyard (46x30, road width 5.5, central fountain, S-bends)
# ==============================================================================

func _build_sunny_park() -> void:
	track_id = "sunny_park"
	display_name = "Sunny Park Courtyard"
	theme = "sunny_park"
	description = "Warm stone park courtyard with a central fountain island, sweeping north S-bends, and wide East hairpin."
	arena_size = Vector2(46.0, 30.0)
	road_width = 5.5
	road_half_width = 2.75
	has_crossover = false
	fountain_center = Vector2(0.0, 0.0)
	fountain_radius = 3.8
	driver_stand_pos = Vector2(0.0, -18.2)

	var ctrl: Array[Vector2] = [
		Vector2(-2.0, -11.4),   # South straight Start/Finish (heading +X)
		Vector2(9.5, -11.4),    # South-East straight
		Vector2(18.2, -7.4),    # Wide East hairpin entry
		Vector2(20.0, 0.8),     # East hairpin apex
		Vector2(16.4, 9.4),     # NE sweeper
		Vector2(8.6, 11.6),     # North S-bend east crest
		Vector2(0.0, 8.8),      # Gentle sweeping dip past central fountain
		Vector2(-8.8, 11.6),    # North S-bend west crest
		Vector2(-17.8, 8.6),    # NW sweeper
		Vector2(-20.0, -0.5),   # West straight (TOWARD)
		Vector2(-16.0, -9.4),   # SW sweeper back to south straight
	]
	var raw_pts: PackedVector2Array = _sample_centripetal_catmull_rom(ctrl, 24)
	_finalize_spline(raw_pts)

	# 5 ordered checkpoints around the courtyard loop
	_build_checkpoints_at_progress([0.20, 0.40, 0.60, 0.80, 0.0], 4)
	_build_start_grid(2.0, 2.5, 0.85)

	# 6 gift-star item pads & 3 boost chevron pads
	_build_item_pads_at([
		{"p": 0.12, "lat": -0.8},
		{"p": 0.28, "lat": 0.8},
		{"p": 0.46, "lat": -0.7},
		{"p": 0.54, "lat": 0.7},
		{"p": 0.72, "lat": -0.8},
		{"p": 0.88, "lat": 0.8},
	])
	_build_boost_pads_at([
		{"p": 0.07, "lat": 0.0},
		{"p": 0.50, "lat": 0.0},
		{"p": 0.79, "lat": 0.0},
	])

	_cones = [
		Vector2(6.0, -13.3),
		Vector2(-10.0, -13.3),
		Vector2(17.5, -10.0),
		Vector2(0.0, 6.6),
		Vector2(-17.5, 10.6),
		Vector2(-18.2, -10.6),
	]

	_garage_bay = {"enabled": false, "is_open": false}
	_garage_bay_open = false

	_camera_presets = {
		"overhead": {
			"pos": Vector3(0.0, 50.0, 22.5),
			"target": Vector3(0.0, 0.0, 1.5),
			"fov": 38.0,
		},
		"drivers_stand": {
			"pos": Vector3(0.0, 11.8, 20.5),
			"target": Vector3(0.0, 0.2, 0.0),
			"fov": 47.0,
			"pan_bounds": Vector2(9.0, 5.5),
		},
		"chase": {
			"distance": 4.8,
			"height": 2.4,
			"fov": 58.0,
		},
		"cam_forward_2d": Vector2(0.0, 1.0),
	}

	_theme_metadata = {
		"theme": "sunny_park",
		"border_style": "teal_yellow_kerbs",
		"surface_color": Color(0.56, 0.45, 0.37),
		"ground_color_a": Color(0.28, 0.56, 0.24),
		"ground_color_b": Color(0.32, 0.62, 0.27),
		"border_color_a": Color(0.10, 0.66, 0.68),
		"border_color_b": Color(0.98, 0.80, 0.16),
		"fountain_center": Vector2.ZERO,
		"fountain_radius": 3.8,
	}


# ==============================================================================
# Track 4: Toyroom Circuit (44x28, road width 5.0, block borders, chicane)
# ==============================================================================

func _build_toyroom_circuit() -> void:
	track_id = "toyroom_circuit"
	display_name = "Toyroom Circuit"
	theme = "toyroom"
	description = "Honey-oak playroom circuit with giant interlocking building blocks, checkered back straight, and East chicane."
	arena_size = Vector2(44.0, 28.0)
	road_width = 5.0
	road_half_width = 2.5
	has_crossover = false
	fountain_radius = 0.0
	driver_stand_pos = Vector2(0.0, -17.0)

	var ctrl: Array[Vector2] = [
		Vector2(-3.0, -10.5),   # South Start/Finish straight (heading +X)
		Vector2(7.5, -10.5),    # South straight
		Vector2(16.2, -8.2),    # SE wide corner
		Vector2(19.2, -1.0),    # East sweeping chicane entry
		Vector2(16.2, 4.8),     # East chicane inner sweep
		Vector2(10.5, 10.6),    # NE onto fast checkered back straight
		Vector2(2.0, 11.2),     # North checkered back straight
		Vector2(-8.5, 11.2),    # North checkered back straight
		Vector2(-16.8, 8.2),    # NW fast sweeper
		Vector2(-19.2, 0.2),    # West straight (TOWARD)
		Vector2(-16.2, -7.8),   # Tight South-West turnaround in front of stand
		Vector2(-10.2, -10.5),  # Exit back onto Start/Finish
	]
	var raw_pts: PackedVector2Array = _sample_centripetal_catmull_rom(ctrl, 24)
	_finalize_spline(raw_pts)

	# 5 ordered checkpoints
	_build_checkpoints_at_progress([0.20, 0.40, 0.60, 0.80, 0.0], 4)
	_build_start_grid(2.0, 2.4, 0.8)

	# 6 gift-star item pads & 3 boost chevron pads
	_build_item_pads_at([
		{"p": 0.11, "lat": -0.7},
		{"p": 0.29, "lat": 0.7},
		{"p": 0.48, "lat": -0.7},
		{"p": 0.56, "lat": 0.7},
		{"p": 0.74, "lat": -0.7},
		{"p": 0.89, "lat": 0.7},
	])
	_build_boost_pads_at([
		{"p": 0.44, "lat": 0.0},
		{"p": 0.58, "lat": 0.0},
		{"p": 0.94, "lat": 0.0},
	])

	_cones = [
		Vector2(4.0, -12.3),
		Vector2(-8.0, -12.3),
		Vector2(14.0, 5.2),
		Vector2(0.0, 13.0),
		Vector2(-17.4, -9.2),
		Vector2(17.5, -9.6),
	]

	_garage_bay = {"enabled": false, "is_open": false}
	_garage_bay_open = false

	_camera_presets = {
		"overhead": {
			"pos": Vector3(0.0, 48.0, 21.5),
			"target": Vector3(0.0, 0.0, 1.5),
			"fov": 38.0,
		},
		"drivers_stand": {
			"pos": Vector3(0.0, 11.2, 19.2),
			"target": Vector3(0.0, 0.2, 0.0),
			"fov": 47.0,
			"pan_bounds": Vector2(8.5, 5.0),
		},
		"chase": {
			"distance": 4.8,
			"height": 2.4,
			"fov": 58.0,
		},
		"cam_forward_2d": Vector2(0.0, 1.0),
	}

	_theme_metadata = {
		"theme": "toyroom",
		"border_style": "blocks",
		"surface_color": Color(0.24, 0.26, 0.30),
		"ground_color_a": Color(0.76, 0.58, 0.34),
		"ground_color_b": Color(0.71, 0.53, 0.30),
		"border_color_a": Color(0.95, 0.26, 0.22),
		"border_color_b": Color(0.18, 0.54, 0.95),
		"border_color_c": Color(0.99, 0.80, 0.14),
		"checkered_back_straight": true,
	}


# ==============================================================================
# Spline Construction Helpers
# ==============================================================================

static func _sample_centripetal_catmull_rom(ctrl: Array[Vector2], samples_per_seg: int) -> PackedVector2Array:
	var n: int = ctrl.size()
	var out: PackedVector2Array = PackedVector2Array()
	if n < 3:
		return out

	for i: int in range(n):
		var p0: Vector2 = ctrl[posmod(i - 1, n)]
		var p1: Vector2 = ctrl[i]
		var p2: Vector2 = ctrl[(i + 1) % n]
		var p3: Vector2 = ctrl[(i + 2) % n]

		var t0: float = 0.0
		var t1: float = t0 + sqrt(maxf(p0.distance_to(p1), 0.0001))
		var t2: float = t1 + sqrt(maxf(p1.distance_to(p2), 0.0001))
		var t3: float = t2 + sqrt(maxf(p2.distance_to(p3), 0.0001))

		for j: int in range(samples_per_seg):
			var t: float = lerpf(t1, t2, float(j) / float(samples_per_seg))
			var a1: Vector2 = p0.lerp(p1, (t - t0) / maxf(t1 - t0, 0.00001))
			var a2: Vector2 = p1.lerp(p2, (t - t1) / maxf(t2 - t1, 0.00001))
			var a3: Vector2 = p2.lerp(p3, (t - t2) / maxf(t3 - t2, 0.00001))
			var b1: Vector2 = a1.lerp(a2, (t - t0) / maxf(t2 - t0, 0.00001))
			var b2: Vector2 = a2.lerp(a3, (t - t1) / maxf(t3 - t1, 0.00001))
			var c_pt: Vector2 = b1.lerp(b2, (t - t1) / maxf(t2 - t1, 0.00001))
			out.append(c_pt)
	return out


func _finalize_spline(raw_pts: PackedVector2Array) -> void:
	var m: int = raw_pts.size()
	var cum: PackedFloat32Array = PackedFloat32Array()
	cum.resize(m + 1)
	cum[0] = 0.0
	for i: int in range(m):
		var a: Vector2 = raw_pts[i]
		var b: Vector2 = raw_pts[(i + 1) % m]
		cum[i + 1] = cum[i] + a.distance_to(b)

	total_length = cum[m]
	spline_points.resize(SPLINE_SAMPLES)
	spline_tangents.resize(SPLINE_SAMPLES)
	spline_s.resize(SPLINE_SAMPLES)

	var idx: int = 0
	for k: int in range(SPLINE_SAMPLES):
		var target_s: float = (float(k) / float(SPLINE_SAMPLES)) * total_length
		while idx + 1 < m and cum[idx + 1] < target_s:
			idx += 1
		var seg_l: float = maxf(cum[idx + 1] - cum[idx], 0.00001)
		var u: float = clampf((target_s - cum[idx]) / seg_l, 0.0, 1.0)
		var a: Vector2 = raw_pts[idx]
		var b: Vector2 = raw_pts[(idx + 1) % m]
		spline_points[k] = a.lerp(b, u)
		spline_s[k] = target_s

	for k: int in range(SPLINE_SAMPLES):
		var prev_p: Vector2 = spline_points[posmod(k - 1, SPLINE_SAMPLES)]
		var next_p: Vector2 = spline_points[(k + 1) % SPLINE_SAMPLES]
		var t_vec: Vector2 = next_p - prev_p
		spline_tangents[k] = t_vec.normalized() if t_vec.length_squared() > 0.000001 else Vector2(1.0, 0.0)


func _build_checkpoints_at_progress(progress_list: Array[float], lap_line_idx: int) -> void:
	_checkpoints.clear()
	var gate_half_w: float = road_half_width + 0.85
	for i: int in range(progress_list.size()):
		var p: float = progress_list[i]
		var samp: SplineSample = sample_at_progress(p)
		var cp := CheckpointDef.new()
		cp.id = i
		cp.s = samp.s
		cp.progress = samp.progress
		cp.center = samp.pos
		cp.forward = samp.tangent
		cp.half_width = gate_half_w
		cp.p_left = samp.pos + samp.normal_left * gate_half_w
		cp.p_right = samp.pos - samp.normal_left * gate_half_w
		cp.is_lap_line = (i == lap_line_idx)
		_checkpoints.append(cp)


func _build_start_grid(back_offset_row0: float, row_spacing: float, lateral_offset: float) -> void:
	_start_grid.clear()
	# 4 slots in 2 staggered rows behind Start/Finish (s = 0).
	# Small longitudinal pole stagger keeps Slot 0 cleanly in 1st even on curved grids (Figure-8).
	var pole_stagger: float = 0.40
	var rows: Array[float] = [
		back_offset_row0,
		back_offset_row0 + pole_stagger,
		back_offset_row0 + row_spacing,
		back_offset_row0 + row_spacing + pole_stagger,
	]
	var lats: Array[float] = [-lateral_offset, lateral_offset, -lateral_offset, lateral_offset]
	for slot: int in range(4):
		var s_pos: float = fposmod(total_length - rows[slot], total_length)
		var samp: SplineSample = sample_point(s_pos)
		var st := SpawnTransform.new()
		st.grid_slot = slot
		st.pos = samp.pos + samp.normal_left * lats[slot]
		st.yaw = atan2(samp.tangent.y, samp.tangent.x)
		_start_grid.append(st)


func _build_item_pads_at(specs: Array[Dictionary]) -> void:
	_item_pads.clear()
	for i: int in range(specs.size()):
		var spec: Dictionary = specs[i]
		var samp: SplineSample = sample_at_progress(float(spec["p"]))
		var lat: float = float(spec.get("lat", 0.0))
		var pad := PadDef.new()
		pad.id = i
		pad.s = samp.s
		pad.pos = samp.pos + samp.normal_left * lat
		pad.yaw = atan2(samp.tangent.y, samp.tangent.x)
		pad.radius = SimConstants.ITEM_PICKUP_RADIUS
		_item_pads.append(pad)


func _build_boost_pads_at(specs: Array[Dictionary]) -> void:
	_boost_pads.clear()
	for i: int in range(specs.size()):
		var spec: Dictionary = specs[i]
		var samp: SplineSample = sample_at_progress(float(spec["p"]))
		var lat: float = float(spec.get("lat", 0.0))
		var pad := PadDef.new()
		pad.id = i
		pad.s = samp.s
		pad.pos = samp.pos + samp.normal_left * lat
		pad.yaw = atan2(samp.tangent.y, samp.tangent.x)
		pad.radius = SimConstants.BOOST_PAD_RADIUS
		_boost_pads.append(pad)
