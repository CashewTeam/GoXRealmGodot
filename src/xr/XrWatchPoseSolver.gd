class_name XrWatchPoseSolver
extends RefCounted

## Exact GDScript port of Miraru / VRMLanPICO WatchPoseSolver.kt.
## Computes wrist-raise visibility, deadzone-filtered smooth anchor pose,
## controller-grip-to-wrist conversion, and head-fallback placement.

const VISIBILITY_HIDDEN: int = 0
const VISIBILITY_VISIBLE: int = 1

const DEFAULT_REFERENCE_ORIENTATION := Quaternion(0.28731534, -0.7305775, 0.032827493, 0.61857)
const DEFAULT_MAX_ANGLE_RAD: float = deg_to_rad(55.0)
const DEFAULT_MAX_DISTANCE_METERS: float = 0.01
const DEFAULT_HIDE_PULL_DISTANCE_METERS: float = 0.09
const DEFAULT_SMOOTHING_BASE: float = 0.001
const DEFAULT_CONTAINER_OFFSET := Vector3(0.01, 0.08, 0.03)
const DEFAULT_CONTAINER_TILT_X_DEG: float = -31.0
const DEFAULT_CONTAINER_YAW_Y_DEG: float = 180.0
const DEFAULT_CONTAINER_SCALE: float = 0.5
const DEFAULT_HEAD_FALLBACK_OFFSET := Vector3(-0.25, -0.10, -0.50)
const DEFAULT_LEFT_CTRL_WRIST_OFFSET := Vector3(0.0, -0.025, 0.075)
const DEFAULT_LEFT_CTRL_PITCH_OFFSET_DEG: float = -12.0

var reference_orientation: Quaternion = DEFAULT_REFERENCE_ORIENTATION
var max_angle_rad: float = DEFAULT_MAX_ANGLE_RAD
var max_distance_meters: float = DEFAULT_MAX_DISTANCE_METERS
var hide_pull_distance_meters: float = DEFAULT_HIDE_PULL_DISTANCE_METERS
var smoothing_base: float = DEFAULT_SMOOTHING_BASE
var container_offset: Vector3 = DEFAULT_CONTAINER_OFFSET
var container_tilt_x_deg: float = DEFAULT_CONTAINER_TILT_X_DEG
var container_yaw_y_deg: float = DEFAULT_CONTAINER_YAW_Y_DEG
var container_scale: float = DEFAULT_CONTAINER_SCALE
var head_fallback_offset: Vector3 = DEFAULT_HEAD_FALLBACK_OFFSET


static func quat_angle_rad(q: Quaternion) -> float:
	var n := q.normalized()
	var nw := clampf(absf(n.w), 0.0, 1.0)
	return 2.0 * acos(nw)


static func look_at_neg_z(from_pos: Vector3, target_pos: Vector3, up: Vector3 = Vector3.UP) -> Quaternion:
	var forward := target_pos - from_pos
	if forward.length() < 1e-6:
		return Quaternion.IDENTITY
	var z_axis := (-forward).normalized()
	var up_norm := up.normalized() if up.length_squared() > 1e-12 else Vector3.UP
	var ref_up := up_norm
	if absf(z_axis.dot(up_norm)) > 0.999:
		ref_up = Vector3(0.0, 0.0, -1.0) if absf(z_axis.dot(Vector3.BACK)) < 0.999 else Vector3.RIGHT
	var x_axis := ref_up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	return Basis(x_axis, y_axis, z_axis).orthonormalized().get_rotation_quaternion().normalized()


static func look_at_pos_z(from_pos: Vector3, target_pos: Vector3, up: Vector3 = Vector3.UP) -> Quaternion:
	return (look_at_neg_z(from_pos, target_pos, up) * Quaternion(Vector3.UP, PI)).normalized()


static func step(
	current_root_pos: Vector3,
	wrist_world_pos: Vector3,
	wrist_world_rot: Quaternion,
	hmd_world_pos: Vector3,
	hmd_world_rot: Quaternion,
	delta_time_sec: float,
	is_hide_disabled: bool,
	config: Variant = null
) -> Dictionary:
	var cfg_ref: Quaternion = _cfg_get(config, "reference_orientation", DEFAULT_REFERENCE_ORIENTATION)
	var cfg_max_angle: float = _cfg_get(config, "max_angle_rad", DEFAULT_MAX_ANGLE_RAD)
	var cfg_max_dist: float = _cfg_get(config, "max_distance_meters", DEFAULT_MAX_DISTANCE_METERS)
	var cfg_hide_pull: float = _cfg_get(config, "hide_pull_distance_meters", DEFAULT_HIDE_PULL_DISTANCE_METERS)
	var cfg_smooth_base: float = _cfg_get(config, "smoothing_base", DEFAULT_SMOOTHING_BASE)

	var hmd_norm := hmd_world_rot.normalized()
	var wrist_norm := wrist_world_rot.normalized()
	var wrist_rel := (hmd_norm.inverse() * wrist_norm).normalized()
	var delta_quat := (wrist_rel.inverse() * cfg_ref.normalized()).normalized()
	var angle_diff_rad := quat_angle_rad(delta_quat)

	var is_visible := is_hide_disabled or (angle_diff_rad <= cfg_max_angle)

	var offset := wrist_world_pos - current_root_pos
	var distance := offset.length()
	var next_pos := current_root_pos

	if distance > cfg_max_dist:
		var direction := offset / distance
		var edge_position := wrist_world_pos - direction * cfg_max_dist
		var safe_dt := maxf(delta_time_sec, 0.0)
		var smoothing_factor := 1.0 - pow(cfg_smooth_base, safe_dt)
		next_pos = current_root_pos + (edge_position - current_root_pos) * smoothing_factor

		if not is_hide_disabled and is_visible and distance > cfg_hide_pull:
			is_visible = false

	var next_rot := look_at_neg_z(next_pos, hmd_world_pos)
	return {
		"root_position": next_pos,
		"root_rotation": next_rot,
		"visible": is_visible,
		"visibility": VISIBILITY_VISIBLE if is_visible else VISIBILITY_HIDDEN,
		"wrist_relative_to_hmd": wrist_rel,
		"angle_difference_rad": angle_diff_rad,
		"pull_distance_meters": distance,
	}


static func compute_container_local_rotation(
	tilt_x_deg: float = DEFAULT_CONTAINER_TILT_X_DEG,
	yaw_y_deg: float = DEFAULT_CONTAINER_YAW_Y_DEG
) -> Quaternion:
	var rx := Quaternion(Vector3.RIGHT, deg_to_rad(tilt_x_deg))
	var ry := Quaternion(Vector3.UP, deg_to_rad(yaw_y_deg))
	return (rx * ry).normalized()


static func compute_head_fallback_transform(
	hmd_pos: Vector3,
	hmd_rot: Quaternion,
	offset: Vector3 = DEFAULT_HEAD_FALLBACK_OFFSET
) -> Dictionary:
	var world_pos := hmd_pos + hmd_rot.normalized() * offset
	var world_rot := look_at_neg_z(world_pos, hmd_pos)
	return {
		"position": world_pos,
		"rotation": world_rot,
	}


static func left_controller_grip_to_wrist_pose(
	grip_pos: Vector3,
	grip_rot: Quaternion,
	local_wrist_offset: Vector3 = DEFAULT_LEFT_CTRL_WRIST_OFFSET,
	grip_pitch_offset_deg: float = DEFAULT_LEFT_CTRL_PITCH_OFFSET_DEG
) -> Dictionary:
	var base_rot := grip_rot.normalized()
	var wrist_pos := grip_pos + base_rot * local_wrist_offset
	var pitch_q := Quaternion(Vector3.RIGHT, deg_to_rad(grip_pitch_offset_deg))
	var grip_to_openxr_left_wrist := Quaternion(Vector3.BACK, PI * 0.5)
	var wrist_rot := (base_rot * pitch_q * grip_to_openxr_left_wrist).normalized()
	return {
		"position": wrist_pos,
		"rotation": wrist_rot,
	}


static func _cfg_get(config: Variant, key: String, fallback: Variant) -> Variant:
	if config == null:
		return fallback
	if config is Dictionary:
		return (config as Dictionary).get(key, fallback)
	if config is Object:
		var val: Variant = (config as Object).get(key)
		if val != null:
			return val
	return fallback
