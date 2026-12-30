class_name CameraRig
extends Node3D

## Multi-mode RC camera rig for SuperKidsKarts.
## Implements all 4 camera modes with smooth transitions:
##   - FIXED_OVERHEAD (0, default): stationary high-angle overhead framing 100% of track
##   - DRIVER_STAND   (1): stationary world-anchored elevated rostrum on the south edge
##     that gently pans look-at and adapts FOV to frame all active human karts (1-4P),
##     NEVER orbiting behind a kart
##   - CHASE_CAM      (2): behind-the-primary-kart camera (distance 4.5, height 2.2,
##     smooth yaw damping) for compare-and-verify RC orientation learning
##   - FIRST_PERSON   (3): cockpit/bonnet FPV camera mounted cleanly on the primary kart
##     showing the front nose, racing stripe, turning front wheels, headlights, and road ahead

const MODE_FIXED_OVERHEAD: int = SimConstants.CameraMode.FIXED_OVERHEAD
const MODE_DRIVER_STAND: int = SimConstants.CameraMode.DRIVERS_STAND
const MODE_DRIVERS_STAND: int = SimConstants.CameraMode.DRIVERS_STAND
const MODE_CHASE_CAM: int = SimConstants.CameraMode.CHASE_CAM
const MODE_FIRST_PERSON: int = SimConstants.CameraMode.FIRST_PERSON

const DEFAULT_NEAR: float = 0.2
const FPV_NEAR: float = 0.12

const CHASE_DISTANCE: float = 4.5
const CHASE_HEIGHT: float = 2.2
const CHASE_LOOK_AHEAD: float = 2.2
const CHASE_LOOK_HEIGHT: float = 0.55
const CHASE_YAW_DAMPING: float = 7.5
const CHASE_POS_DAMPING: float = 10.0

const FPV_HEIGHT: float = 1.08
const FPV_LOCAL_BACK: float = 0.24
const FPV_LOOK_AHEAD: float = 12.0
const FPV_LOOK_HEIGHT: float = 0.16
const FPV_FOV: float = 70.0
const FPV_ROLL_SCALE: float = 0.45
const FPV_PITCH_SCALE: float = 0.45
const FPV_TILT_DAMPING: float = 10.0
const FPV_BLEND_SPEED: float = 5.0

const STAND_LOOK_DAMPING: float = 4.5
const STAND_FOV_DAMPING: float = 3.5
const STAND_MIN_FOV: float = 38.0
const STAND_MAX_FOV: float = 62.0

const TRANSITION_SPEED: float = 6.5

var camera: Camera3D = null
var current_mode: int = MODE_FIXED_OVERHEAD
var current_track: TrackData = null

# Active track camera presets (updated on set_track)
var _overhead_pos: Vector3 = Vector3(0.0, 45.5, 20.5)
var _overhead_target: Vector3 = Vector3(0.0, 0.0, 2.0)
var _overhead_fov: float = 38.0

var _stand_pos: Vector3 = Vector3(0.0, 10.6, 18.2)
var _stand_default_target: Vector3 = Vector3(0.0, 0.2, 0.0)
var _stand_base_fov: float = 46.0
var _stand_pan_bounds: Vector2 = Vector2(7.5, 4.5)

var _chase_fov: float = 56.0
var _preset_cam_forward_2d: Vector2 = Vector2(0.0, 1.0)

# Smoothed live camera pose state
var _cur_pos: Vector3 = Vector3(0.0, 45.5, 20.5)
var _cur_target: Vector3 = Vector3(0.0, 0.0, 2.0)
var _cur_fov: float = 38.0
var _stand_look_target: Vector3 = Vector3(0.0, 0.2, 0.0)
var _stand_fov: float = 46.0
var _chase_yaw: float = 0.0
var _chase_pos: Vector3 = Vector3(-4.5, 2.2, 9.0)
var _chase_target: Vector3 = Vector3(2.2, 0.55, 9.0)
var _fpv_yaw: float = 0.0
var _fpv_initialized: bool = false
var _fpv_blend: float = 1.0
var _trans_start_pos: Vector3 = Vector3(0.0, 45.5, 20.5)
var _trans_start_target: Vector3 = Vector3(0.0, 0.0, 2.0)
var _trans_start_fov: float = 38.0
var _cur_roll: float = 0.0
var _cur_pitch_offset: float = 0.0
var _cam_forward_2d: Vector2 = Vector2(0.0, 1.0)
var _pose_initialized: bool = false
var _chase_initialized: bool = false


func _init() -> void:
	name = "CameraRig"
	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.near = DEFAULT_NEAR
	camera.far = 220.0
	camera.fov = _overhead_fov
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	add_child(camera)


func _ready() -> void:
	if camera != null:
		camera.current = true
	if not _pose_initialized:
		_snap_overhead_pose()


## Return the owned Camera3D instance.
func get_camera() -> Camera3D:
	return camera


## Configure presets for the active track and snap cleanly if still uninitialized.
func set_track(track: TrackData) -> void:
	current_track = track
	if track != null:
		var presets: Dictionary = track.get_camera_presets()
		var ov: Dictionary = presets.get("overhead", {}) as Dictionary
		_overhead_pos = ov.get("pos", Vector3(0.0, 45.5, 20.5)) as Vector3
		_overhead_target = ov.get("target", Vector3(0.0, 0.0, 2.0)) as Vector3
		_overhead_fov = float(ov.get("fov", 38.0))
		# Ensure Backyard Oval's overhead view leaves generous top/bottom margin for the
		# top-centre RC School banner, south Driveway Garage Bay, and Timber Driver's Stand.
		if track.track_id == "backyard_oval":
			_overhead_pos = Vector3(0.0, 48.0, 22.4)
			_overhead_target = Vector3(0.0, 0.0, 1.4)
			_overhead_fov = 40.2

		var st: Dictionary = presets.get("drivers_stand", {}) as Dictionary
		_stand_pos = st.get("pos", Vector3(0.0, 10.6, 18.2)) as Vector3
		_stand_default_target = st.get("target", Vector3(0.0, 0.2, 0.0)) as Vector3
		_stand_base_fov = float(st.get("fov", 46.0))
		_stand_pan_bounds = st.get("pan_bounds", Vector2(7.5, 4.5)) as Vector2

		var ch: Dictionary = presets.get("chase", {}) as Dictionary
		_chase_fov = float(ch.get("fov", 56.0))

		var fwd_v: Variant = presets.get("cam_forward_2d", Vector2(0.0, 1.0))
		if fwd_v is Vector2 and (fwd_v as Vector2).length_squared() > 0.0001:
			_preset_cam_forward_2d = (fwd_v as Vector2).normalized()
		else:
			_preset_cam_forward_2d = Vector2(0.0, 1.0)
	else:
		_overhead_pos = Vector3(0.0, 45.5, 20.5)
		_overhead_target = Vector3(0.0, 0.0, 2.0)
		_overhead_fov = 38.0
		_stand_pos = Vector3(0.0, 10.6, 18.2)
		_stand_default_target = Vector3(0.0, 0.2, 0.0)
		_stand_base_fov = 46.0
		_stand_pan_bounds = Vector2(7.5, 4.5)
		_chase_fov = 56.0
		_preset_cam_forward_2d = Vector2(0.0, 1.0)

	_stand_look_target = _stand_default_target
	_stand_fov = _stand_base_fov
	_chase_initialized = false
	_fpv_initialized = false
	_fpv_blend = 1.0
	_cur_roll = 0.0
	_cur_pitch_offset = 0.0

	if current_mode == MODE_FIXED_OVERHEAD:
		_snap_overhead_pose()
	elif current_mode == MODE_DRIVER_STAND:
		_cur_pos = _stand_pos
		_cur_target = _stand_look_target
		_cur_fov = _stand_fov
		_apply_camera_transform()
		_pose_initialized = true


## Cycle camera modes cleanly. Skips CHASE_CAM and FIRST_PERSON when chase_allowed is false.
func cycle_mode(chase_allowed: bool = true) -> int:
	var mode_count: int = 4 if chase_allowed else 2
	var next_mode: int = (current_mode + 1) % mode_count
	set_mode(next_mode)
	return current_mode


## Switch active camera mode (0=FIXED_OVERHEAD, 1=DRIVER_STAND, 2=CHASE_CAM, 3=FIRST_PERSON).
func set_mode(mode: int, immediate: bool = false) -> void:
	var clamped: int = clampi(mode, MODE_FIXED_OVERHEAD, MODE_FIRST_PERSON)
	if clamped != current_mode:
		current_mode = clamped
		if current_mode == MODE_CHASE_CAM:
			_chase_initialized = false
		elif current_mode == MODE_FIRST_PERSON:
			_fpv_initialized = false
			_trans_start_pos = _cur_pos
			_trans_start_target = _cur_target
			_trans_start_fov = _cur_fov
			_fpv_blend = 1.0 if (immediate or not _pose_initialized) else 0.0
		if current_mode != MODE_FIRST_PERSON:
			_fpv_blend = 1.0
	if immediate:
		if current_mode == MODE_FIXED_OVERHEAD:
			_snap_overhead_pose()
		elif current_mode == MODE_DRIVER_STAND:
			_cur_pos = _stand_pos
			_cur_target = _stand_look_target
			_cur_fov = _stand_fov
			_cur_roll = 0.0
			_cur_pitch_offset = 0.0
			_apply_camera_transform()
			_pose_initialized = true
		elif current_mode == MODE_CHASE_CAM:
			_chase_initialized = false
			_pose_initialized = false
			_cur_roll = 0.0
			_cur_pitch_offset = 0.0
		elif current_mode == MODE_FIRST_PERSON:
			_fpv_initialized = false
			_fpv_blend = 1.0
			_pose_initialized = false
	if camera != null:
		camera.near = FPV_NEAR if current_mode == MODE_FIRST_PERSON else DEFAULT_NEAR


## Synchronize cached 2D forward vector immediately after mode switch without skipping blend.
func sync_mode_forward(karts: Array, primary_idx: int = 0) -> void:
	if current_mode == MODE_FIRST_PERSON:
		var pk: KartPhysics.KartState = _pick_primary_kart(karts, primary_idx)
		if pk != null:
			_fpv_yaw = pk.yaw
			_fpv_initialized = true
	elif current_mode == MODE_CHASE_CAM and not _chase_initialized:
		var pk_c: KartPhysics.KartState = _pick_primary_kart(karts, primary_idx)
		if pk_c != null:
			_chase_yaw = pk_c.yaw
	_update_camera_forward_2d()


## Snap immediately to the target pose for the active mode (e.g. after race reset).
func snap_to_target(karts: Array = [], primary_idx: int = 0) -> void:
	_pose_initialized = false
	_chase_initialized = false
	_fpv_initialized = false
	_fpv_blend = 1.0
	_cur_roll = 0.0
	_cur_pitch_offset = 0.0
	update_camera(0.0, karts, primary_idx)


## Return the active camera mode integer (matches SimConstants.CameraMode).
func get_mode() -> int:
	return current_mode


## Return human-readable display label for the active camera mode.
func get_mode_name() -> String:
	var idx: int = clampi(current_mode, 0, SimConstants.CAMERA_MODE_NAMES.size() - 1)
	return SimConstants.CAMERA_MODE_NAMES[idx]


## Return normalized 2D simulation-plane forward vector used for AWAY/SIDEWAYS/TOWARD math.
func get_camera_forward_2d() -> Vector2:
	return _cam_forward_2d


## Update camera position, orientation, and FOV smoothly every visual frame.
## karts: Array of KartPhysics.KartState (typed or untyped Array accepted).
func update_camera(dt: float, karts: Array, primary_idx: int = 0) -> void:
	var safe_dt: float = clampf(dt, 0.0, 0.1)
	var snap: bool = (not _pose_initialized) or safe_dt <= 0.00001
	var trans_alpha: float = 1.0 if snap else (1.0 - exp(-TRANSITION_SPEED * safe_dt))

	var desired_pos: Vector3 = _overhead_pos
	var desired_target: Vector3 = _overhead_target
	var desired_fov: float = _compute_aspect_adjusted_fov(_overhead_fov)
	var desired_roll: float = 0.0
	var desired_pitch_offset: float = 0.0
	var use_fpv_lock: bool = false

	match current_mode:
		MODE_FIXED_OVERHEAD:
			# Stationary high-angle overhead framing 100% of track with zero pan or yaw.
			desired_pos = _overhead_pos
			desired_target = _overhead_target
			desired_fov = _compute_aspect_adjusted_fov(_overhead_fov)

		MODE_DRIVER_STAND:
			# Stationary world-anchored elevated rostrum on south edge; gentle bounded pan & FOV.
			var stand_goal: Dictionary = _compute_driver_stand_goal(karts, primary_idx)
			var goal_target: Vector3 = stand_goal["target"] as Vector3
			var goal_fov: float = float(stand_goal["fov"])

			if snap:
				_stand_look_target = goal_target
				_stand_fov = goal_fov
			else:
				var look_alpha: float = 1.0 - exp(-STAND_LOOK_DAMPING * safe_dt)
				var fov_alpha: float = 1.0 - exp(-STAND_FOV_DAMPING * safe_dt)
				_stand_look_target = _stand_look_target.lerp(goal_target, look_alpha)
				_stand_fov = lerpf(_stand_fov, goal_fov, fov_alpha)

			desired_pos = _stand_pos
			desired_target = _stand_look_target
			desired_fov = _compute_aspect_adjusted_fov(_stand_fov)

		MODE_CHASE_CAM:
			# Classic behind-the-primary-kart chase view (distance 4.5, height 2.2, smooth yaw damping).
			var primary: KartPhysics.KartState = _pick_primary_kart(karts, primary_idx)
			if primary != null:
				var kart_world: Vector3 = SimConstants.sim_to_world(primary.pos, 0.0)
				if snap or not _chase_initialized:
					_chase_yaw = primary.yaw
					var fwd_init: Vector3 = Vector3(cos(_chase_yaw), 0.0, -sin(_chase_yaw))
					_chase_pos = kart_world - fwd_init * CHASE_DISTANCE + Vector3(0.0, CHASE_HEIGHT, 0.0)
					_chase_target = kart_world + fwd_init * CHASE_LOOK_AHEAD + Vector3(0.0, CHASE_LOOK_HEIGHT, 0.0)
					_chase_initialized = true
				else:
					var yaw_diff: float = wrapf(primary.yaw - _chase_yaw, -PI, PI)
					var yaw_alpha: float = 1.0 - exp(-CHASE_YAW_DAMPING * safe_dt)
					_chase_yaw = wrapf(_chase_yaw + yaw_diff * yaw_alpha, -PI, PI)
					var fwd_chase: Vector3 = Vector3(cos(_chase_yaw), 0.0, -sin(_chase_yaw))
					var want_p: Vector3 = kart_world - fwd_chase * CHASE_DISTANCE + Vector3(0.0, CHASE_HEIGHT, 0.0)
					var want_t: Vector3 = kart_world + fwd_chase * CHASE_LOOK_AHEAD + Vector3(0.0, CHASE_LOOK_HEIGHT, 0.0)
					var pos_alpha: float = 1.0 - exp(-CHASE_POS_DAMPING * safe_dt)
					_chase_pos = _chase_pos.lerp(want_p, pos_alpha)
					_chase_target = _chase_target.lerp(want_t, clampf(pos_alpha * 1.25, 0.0, 1.0))

				desired_pos = _chase_pos
				desired_target = _chase_target
				desired_fov = _chase_fov
			else:
				desired_pos = _overhead_pos
				desired_target = _overhead_target
				desired_fov = _overhead_fov

		MODE_FIRST_PERSON:
			# Cockpit / bonnet FPV mounted cleanly on the primary kart with zero steady-state lag.
			var fpv_primary: KartPhysics.KartState = _pick_primary_kart(karts, primary_idx)
			if fpv_primary != null:
				var fpv_world: Vector3 = SimConstants.sim_to_world(fpv_primary.pos, 0.0)
				_fpv_yaw = fpv_primary.yaw
				_fpv_initialized = true
				var fwd_fpv: Vector3 = Vector3(cos(_fpv_yaw), 0.0, -sin(_fpv_yaw))
				desired_pos = fpv_world - fwd_fpv * FPV_LOCAL_BACK + Vector3(0.0, FPV_HEIGHT, 0.0)
				desired_target = fpv_world + fwd_fpv * FPV_LOOK_AHEAD + Vector3(0.0, FPV_LOOK_HEIGHT, 0.0)
				desired_fov = FPV_FOV
				desired_roll = clampf(fpv_primary.roll_rad * FPV_ROLL_SCALE, -0.07, 0.07)
				desired_pitch_offset = clampf(fpv_primary.pitch_rad * FPV_PITCH_SCALE, -0.05, 0.05)
				use_fpv_lock = true
			else:
				_fpv_initialized = false
				desired_pos = _overhead_pos
				desired_target = _overhead_target
				desired_fov = _overhead_fov

	if snap:
		_cur_pos = desired_pos
		_cur_target = desired_target
		_cur_fov = desired_fov
		_cur_roll = desired_roll
		_cur_pitch_offset = desired_pitch_offset
		_fpv_blend = 1.0
		_pose_initialized = true
	elif use_fpv_lock:
		_fpv_blend = minf(1.0, _fpv_blend + safe_dt * FPV_BLEND_SPEED)
		var inv_b: float = 1.0 - _fpv_blend
		var ease_t: float = 1.0 - inv_b * inv_b * inv_b
		_cur_pos = _trans_start_pos.lerp(desired_pos, ease_t)
		_cur_target = _trans_start_target.lerp(desired_target, ease_t)
		_cur_fov = lerpf(_trans_start_fov, desired_fov, ease_t)
		var tilt_alpha: float = 1.0 - exp(-FPV_TILT_DAMPING * safe_dt)
		_cur_roll = lerpf(_cur_roll, desired_roll * ease_t, tilt_alpha)
		_cur_pitch_offset = lerpf(_cur_pitch_offset, desired_pitch_offset * ease_t, tilt_alpha)
	else:
		_cur_pos = _cur_pos.lerp(desired_pos, trans_alpha)
		_cur_target = _cur_target.lerp(desired_target, trans_alpha)
		_cur_fov = lerpf(_cur_fov, desired_fov, trans_alpha)
		var decay_alpha: float = 1.0 - exp(-FPV_TILT_DAMPING * safe_dt)
		_cur_roll = lerpf(_cur_roll, 0.0, decay_alpha)
		_cur_pitch_offset = lerpf(_cur_pitch_offset, 0.0, decay_alpha)

	_apply_camera_transform()
	_update_camera_forward_2d()


func _snap_overhead_pose() -> void:
	_cur_pos = _overhead_pos
	_cur_target = _overhead_target
	_cur_fov = _compute_aspect_adjusted_fov(_overhead_fov)
	_cur_roll = 0.0
	_cur_pitch_offset = 0.0
	_pose_initialized = true
	_apply_camera_transform()
	_cam_forward_2d = _preset_cam_forward_2d


func _apply_camera_transform() -> void:
	if camera == null:
		return
	camera.near = FPV_NEAR if current_mode == MODE_FIRST_PERSON else DEFAULT_NEAR
	camera.fov = clampf(_cur_fov, 25.0, 76.0)
	var look_vec: Vector3 = _cur_target - _cur_pos
	if look_vec.length_squared() > 0.0001:
		var dir: Vector3 = look_vec.normalized()
		var up_vec: Vector3 = Vector3.UP
		if absf(dir.dot(Vector3.UP)) > 0.995:
			up_vec = Vector3(0.0, 0.0, -1.0)
		var basis: Basis = Basis.looking_at(dir, up_vec)
		if absf(_cur_pitch_offset) > 0.0001:
			basis = basis * Basis(Vector3.RIGHT, _cur_pitch_offset)
		if absf(_cur_roll) > 0.0001:
			basis = basis * Basis(Vector3.BACK, _cur_roll)
		camera.transform = Transform3D(basis, _cur_pos)
	else:
		camera.position = _cur_pos


func _update_camera_forward_2d() -> void:
	if current_mode == MODE_FIXED_OVERHEAD:
		_cam_forward_2d = _preset_cam_forward_2d
		return
	if current_mode == MODE_CHASE_CAM:
		_cam_forward_2d = Vector2(cos(_chase_yaw), sin(_chase_yaw)).normalized()
		return
	if current_mode == MODE_FIRST_PERSON:
		if _fpv_initialized:
			_cam_forward_2d = Vector2(cos(_fpv_yaw), sin(_fpv_yaw)).normalized()
		else:
			_cam_forward_2d = _preset_cam_forward_2d
		return
	# DRIVER_STAND: stationary south rostrum looking predominantly +Y (North)
	var look_delta: Vector3 = _cur_target - _cur_pos
	var horiz := Vector2(look_delta.x, -look_delta.z)
	if horiz.length_squared() > 0.0001:
		_cam_forward_2d = horiz.normalized()
	else:
		_cam_forward_2d = _preset_cam_forward_2d


func _compute_driver_stand_goal(karts: Array, primary_idx: int) -> Dictionary:
	var focus_karts: Array[KartPhysics.KartState] = []
	for item: Variant in karts:
		if item is KartPhysics.KartState:
			var ks: KartPhysics.KartState = item as KartPhysics.KartState
			if ks.control_type == SimConstants.ControlType.HUMAN:
				focus_karts.append(ks)

	# Fallback when running an AI-only showcase
	if focus_karts.is_empty():
		var fallback: KartPhysics.KartState = _pick_primary_kart(karts, primary_idx)
		if fallback != null:
			focus_karts.append(fallback)

	if focus_karts.is_empty():
		return {"target": _stand_default_target, "fov": _stand_base_fov}

	var min_x: float = INF
	var max_x: float = -INF
	var min_z: float = INF
	var max_z: float = -INF

	for ks: KartPhysics.KartState in focus_karts:
		var wp: Vector3 = SimConstants.sim_to_world(ks.pos, 0.0)
		min_x = minf(min_x, wp.x)
		max_x = maxf(max_x, wp.x)
		min_z = minf(min_z, wp.z)
		max_z = maxf(max_z, wp.z)

	var mid_x: float = (min_x + max_x) * 0.5
	var mid_z: float = (min_z + max_z) * 0.5

	# Gentle pan anchored to the driver's stand — never whips or orbits behind a kart
	var pan_weight: float = 0.52 if focus_karts.size() == 1 else 0.72
	var clamped_x: float = clampf(mid_x * pan_weight, -_stand_pan_bounds.x, _stand_pan_bounds.x)
	var clamped_z: float = clampf(mid_z * pan_weight, -_stand_pan_bounds.y, _stand_pan_bounds.y)
	var target := Vector3(clamped_x, _stand_default_target.y, clamped_z)

	# Adapt FOV tightly to frame all active human karts comfortably
	var aspect: float = _get_viewport_aspect()
	var look_dir: Vector3 = (target - _stand_pos).normalized()
	var right_axis: Vector3 = look_dir.cross(Vector3.UP).normalized()
	var up_axis: Vector3 = right_axis.cross(look_dir).normalized()

	var required_half_v_tan: float = tan(deg_to_rad(_stand_base_fov * 0.5))
	if focus_karts.size() == 1:
		# Subtle comfort zoom when solo kart drives down the far straight
		var solo_world: Vector3 = SimConstants.sim_to_world(focus_karts[0].pos, 0.0)
		var solo_dist: float = _stand_pos.distance_to(solo_world)
		var solo_fov: float = clampf(_stand_base_fov + 3.0 - (solo_dist - 15.0) * 0.25, 40.0, 50.0)
		required_half_v_tan = tan(deg_to_rad(solo_fov * 0.5))

	for ks: KartPhysics.KartState in focus_karts:
		var wp: Vector3 = SimConstants.sim_to_world(ks.pos, 0.4)
		var rel: Vector3 = wp - _stand_pos
		var forward_d: float = maxf(rel.dot(look_dir), 3.0)
		var horiz_span: float = absf(rel.dot(right_axis)) + 3.6
		var vert_span: float = absf(rel.dot(up_axis)) + 2.4
		var need_v_from_h: float = (horiz_span / forward_d) / maxf(aspect, 0.8)
		var need_v_from_v: float = vert_span / forward_d
		required_half_v_tan = maxf(required_half_v_tan, maxf(need_v_from_h, need_v_from_v) * 1.12)

	var needed_fov: float = rad_to_deg(2.0 * atan(required_half_v_tan))
	var clamped_fov: float = clampf(needed_fov, STAND_MIN_FOV, STAND_MAX_FOV)

	return {"target": target, "fov": clamped_fov}


func _pick_primary_kart(karts: Array, primary_idx: int) -> KartPhysics.KartState:
	if karts.is_empty():
		return null
	var idx: int = clampi(primary_idx, 0, karts.size() - 1)
	if karts[idx] is KartPhysics.KartState:
		var direct: KartPhysics.KartState = karts[idx] as KartPhysics.KartState
		if direct.kart_id == primary_idx:
			return direct
	for item: Variant in karts:
		if item is KartPhysics.KartState:
			var candidate: KartPhysics.KartState = item as KartPhysics.KartState
			if candidate.kart_id == primary_idx:
				return candidate
	if karts[idx] is KartPhysics.KartState:
		return karts[idx] as KartPhysics.KartState
	for item: Variant in karts:
		if item is KartPhysics.KartState:
			return item as KartPhysics.KartState
	return null


func _get_viewport_aspect() -> float:
	if is_inside_tree():
		var vp: Viewport = get_viewport()
		if vp != null:
			var sz: Vector2 = vp.get_visible_rect().size
			if sz.y > 1.0:
				return sz.x / sz.y
	return 16.0 / 9.0


## Slightly widen vertical FOV on narrower-than-16:9 tablets so horizontal track edges never clip.
func _compute_aspect_adjusted_fov(base_fov: float) -> float:
	var aspect: float = _get_viewport_aspect()
	if aspect >= 1.65:
		return base_fov
	var scale_factor: float = clampf((16.0 / 9.0) / maxf(aspect, 1.0), 1.0, 1.35)
	var half_rad: float = atan(tan(deg_to_rad(base_fov * 0.5)) * scale_factor)
	return clampf(rad_to_deg(2.0 * half_rad), base_fov, 64.0)
