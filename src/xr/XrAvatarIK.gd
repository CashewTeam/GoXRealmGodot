class_name XrAvatarIK
extends RefCounted

const VrmLoader = preload("res://src/avatar/VrmLoader.gd")
const OscVmcCodec = preload("res://src/avatar/OscVmcCodec.gd")

# XRHandTracker joint indices (Godot 4.7.2 OpenXR)
const HAND_JOINT_PALM := 0
const HAND_JOINT_WRIST := 1
const HAND_JOINT_THUMB_METACARPAL := 2
const HAND_JOINT_THUMB_PROXIMAL := 3
const HAND_JOINT_THUMB_DISTAL := 4
const HAND_JOINT_THUMB_TIP := 5
const HAND_JOINT_INDEX_METACARPAL := 6
const HAND_JOINT_INDEX_PROXIMAL := 7
const HAND_JOINT_INDEX_INTERMEDIATE := 8
const HAND_JOINT_INDEX_DISTAL := 9
const HAND_JOINT_INDEX_TIP := 10
const HAND_JOINT_MIDDLE_METACARPAL := 11
const HAND_JOINT_MIDDLE_PROXIMAL := 12
const HAND_JOINT_MIDDLE_INTERMEDIATE := 13
const HAND_JOINT_MIDDLE_DISTAL := 14
const HAND_JOINT_MIDDLE_TIP := 15
const HAND_JOINT_RING_METACARPAL := 16
const HAND_JOINT_RING_PROXIMAL := 17
const HAND_JOINT_RING_INTERMEDIATE := 18
const HAND_JOINT_RING_DISTAL := 19
const HAND_JOINT_RING_TIP := 20
const HAND_JOINT_PINKY_METACARPAL := 21
const HAND_JOINT_PINKY_PROXIMAL := 22
const HAND_JOINT_PINKY_INTERMEDIATE := 23
const HAND_JOINT_PINKY_DISTAL := 24
const HAND_JOINT_PINKY_TIP := 25

const DEFAULT_REST_HIPS_HEIGHT := 0.92
const DEFAULT_REST_EYE_HEIGHT := 1.52
const DEFAULT_UPPER_ARM_LEN := 0.25
const DEFAULT_LOWER_ARM_LEN := 0.23
const DEFAULT_EYE_OFFSET_IN_HEAD := Vector3(0.0, 0.08, 0.06)

# Body yaw deadzone & smoothing (matches BodyFromHeadSolver with ±38 deg deadzone)
const BODY_YAW_DEADZONE_DEG := 38.0
const BODY_DWELL_THRESHOLD_DEG := 8.0
const BODY_DWELL_SEC := 0.6
const BODY_FAST_FOLLOW_RATE := 8.0
const BODY_DWELL_FOLLOW_RATE := 1.8
const BODY_WALK_FOLLOW_RATE := 5.0
const BODY_HAND_ASSIST_RATE := 1.5

# Neck / Head split & soft clamps
const NECK_SPLIT_RATIO := 0.35
const MAX_HEAD_YAW_DEG := 75.0
const MAX_HEAD_PITCH_DEG := 60.0
const MAX_HEAD_ROLL_DEG := 45.0

# Smooth arm-loss timing
const ARM_LOSS_OUT_SEC := 0.28
const ARM_RECOVER_IN_SEC := 0.20

# Analytical 2-bone arm IK constants
const CLAVICLE_FOLLOW_RATIO := 0.25
const CLAVICLE_MAX_ANGLE_DEG := 22.0
const MAX_ARM_REACH_RATIO := 0.995
const FOREARM_TWIST_LIMIT_DEG := 165.0
const FOREARM_TWIST_LOWER_SHARE := 0.45
const FOREARM_TWIST_HAND_SHARE := 0.55

# Finger limits
const MIN_PROX_CURL_RAD := -0.34906585 # -20 deg
const MAX_PROX_CURL_RAD := 1.7453293   # +100 deg
const MIN_INTER_CURL_RAD := -0.17453292 # -10 deg
const MAX_SPLAY_RAD := 0.43633232      # 25 deg
const MAX_FINGER_BEND_RAD := 1.8325957 # 105 deg
const MAX_THUMB_PROX_RAD := 1.3089969  # 75 deg

const RY_PI := Quaternion(0.0, 1.0, 0.0, 0.0)

# Controller grip -> canonical hand frame (T-pose: Left +X distal, +Y dorsal, +Z thumb; Right -X distal, +Y dorsal, +Z thumb)
static var _q_left_ctrl_to_canon: Quaternion = _basis_quat(
	Vector3(0.0, 0.0, -1.0),
	Vector3(-1.0, 0.0, 0.0),
	Vector3(0.0, 1.0, 0.0)
)
static var _q_right_ctrl_to_canon: Quaternion = _basis_quat(
	Vector3(0.0, 0.0, 1.0),
	Vector3(1.0, 0.0, 0.0),
	Vector3(0.0, 1.0, 0.0)
)
static var _q_left_oxr_to_canon: Quaternion = _basis_quat(
	Vector3(0.0, 0.0, -1.0),
	Vector3(0.0, 1.0, 0.0),
	Vector3(1.0, 0.0, 0.0)
)
static var _q_right_oxr_to_canon: Quaternion = _basis_quat(
	Vector3(0.0, 0.0, 1.0),
	Vector3(0.0, 1.0, 0.0),
	Vector3(-1.0, 0.0, 0.0)
)

# Precomputed posture keyframe bone deltas
static var _rest_arms: Dictionary = _build_rest_arms()
static var _stand_keyframe: Dictionary = _build_stand_keyframe()
static var _crouch_keyframe: Dictionary = _build_crouch_keyframe()
static var _low_keyframe: Dictionary = _build_low_keyframe()
static var _finger_specs: Dictionary = _build_finger_specs()

# Bound avatar cache
var _bound_vrm: VrmLoader.LoadedVrmAvatar = null
var _bound_skeleton: Skeleton3D = null
var _faces_plus_z: bool = true
var _rest_hips_pos: Vector3 = Vector3(0.0, DEFAULT_REST_HIPS_HEIGHT, 0.0)
var _rest_hips_height: float = DEFAULT_REST_HIPS_HEIGHT
var _rest_eye_height: float = DEFAULT_REST_EYE_HEIGHT
var _eye_offset_in_head: Vector3 = DEFAULT_EYE_OFFSET_IN_HEAD
var _hips_parent_global_rest: Transform3D = Transform3D.IDENTITY
var _bone_global_rest_pos: Dictionary = {} # vrm_name -> Vector3
var _arm_cache: Dictionary = {} # "left" | "right" -> Dictionary
var _hand_rest_profiles: Dictionary = {} # "left" | "right" -> Dictionary

# Calibration state
var _is_calibrated: bool = false
var _standing_head_height: float = DEFAULT_REST_EYE_HEIGHT
var _seated_ref_height: float = 1.12
var _character_scale: float = 1.0

# Body yaw solver state
var _body_initialized: bool = false
var _body_yaw: float = PI
var _last_hmd_xz: Vector2 = Vector2.ZERO
var _dwell_timer: float = 0.0

# Per-arm loss & finger state
var _arm_states: Dictionary = {
	"left": {"linear_weight": 0.0, "last_pos": null, "last_rot": null, "thumb_curl": 0.0},
	"right": {"linear_weight": 0.0, "last_pos": null, "last_rot": null, "thumb_curl": 0.0},
}
var _cached_finger_deltas: Dictionary = {
	"left": {},
	"right": {},
}
var _has_seen_bare_hand: Dictionary = {
	"left": false,
	"right": false,
}


func _init() -> void:
	_reset_arm_cache_defaults()


static func _basis_quat(col_x: Vector3, col_y: Vector3, col_z: Vector3) -> Quaternion:
	return Basis(col_x.normalized(), col_y.normalized(), col_z.normalized()).orthonormalized().get_rotation_quaternion().normalized()


static func _deg_x(deg: float) -> Quaternion:
	return Quaternion(Vector3.RIGHT, deg_to_rad(deg)).normalized()


static func _deg_y(deg: float) -> Quaternion:
	return Quaternion(Vector3.UP, deg_to_rad(deg)).normalized()


static func _deg_z(deg: float) -> Quaternion:
	return Quaternion(Vector3.BACK, deg_to_rad(deg)).normalized()


static func _build_rest_arms() -> Dictionary:
	return {
		"leftShoulder": _deg_z(-4.0),
		"leftUpperArm": _deg_z(-72.0),
		"leftLowerArm": _deg_y(-14.0),
		"leftHand": Quaternion.IDENTITY,
		"rightShoulder": _deg_z(4.0),
		"rightUpperArm": _deg_z(72.0),
		"rightLowerArm": _deg_y(14.0),
		"rightHand": Quaternion.IDENTITY,
	}


static func _build_stand_keyframe() -> Dictionary:
	var bones := _rest_arms.duplicate()
	bones["hips"] = Quaternion.IDENTITY
	bones["spine"] = _deg_x(2.0)
	bones["chest"] = _deg_x(1.0)
	bones["upperChest"] = Quaternion.IDENTITY
	bones["leftUpperLeg"] = _deg_x(-4.0)
	bones["leftLowerLeg"] = _deg_x(8.0)
	bones["leftFoot"] = _deg_x(-4.0)
	bones["rightUpperLeg"] = _deg_x(-4.0)
	bones["rightLowerLeg"] = _deg_x(8.0)
	bones["rightFoot"] = _deg_x(-4.0)
	return {"hips_offset": Vector3(0.0, -0.005, 0.0), "bones": bones}


static func _build_crouch_keyframe() -> Dictionary:
	var bones := _rest_arms.duplicate()
	bones["hips"] = _deg_x(4.0)
	bones["spine"] = _deg_x(14.0)
	bones["chest"] = _deg_x(10.0)
	bones["upperChest"] = Quaternion.IDENTITY
	bones["leftUpperLeg"] = _deg_x(-52.0)
	bones["leftLowerLeg"] = _deg_x(96.0)
	bones["leftFoot"] = _deg_x(-44.0)
	bones["rightUpperLeg"] = _deg_x(-52.0)
	bones["rightLowerLeg"] = _deg_x(96.0)
	bones["rightFoot"] = _deg_x(-44.0)
	return {"hips_offset": Vector3(0.0, -0.24, -0.05), "bones": bones}


static func _build_low_keyframe() -> Dictionary:
	var bones := _rest_arms.duplicate()
	bones["hips"] = _deg_x(8.0)
	bones["spine"] = _deg_x(20.0)
	bones["chest"] = _deg_x(12.0)
	bones["upperChest"] = Quaternion.IDENTITY
	bones["leftUpperLeg"] = _deg_x(-94.0)
	bones["leftLowerLeg"] = _deg_x(134.0)
	bones["leftFoot"] = _deg_x(-40.0)
	bones["rightUpperLeg"] = _deg_x(-94.0)
	bones["rightLowerLeg"] = _deg_x(134.0)
	bones["rightFoot"] = _deg_x(-40.0)
	return {"hips_offset": Vector3(0.0, -0.46, -0.09), "bones": bones}


static func _build_finger_specs() -> Dictionary:
	var out: Dictionary = {}
	for side in ["left", "right"]:
		var prefix: String = side
		out[side] = [
			{
				"is_thumb": true,
				"name": "thumb",
				"j": [HAND_JOINT_THUMB_METACARPAL, HAND_JOINT_THUMB_PROXIMAL, HAND_JOINT_THUMB_DISTAL, HAND_JOINT_THUMB_TIP],
				"bones": [prefix + "ThumbMetacarpal", prefix + "ThumbProximal", prefix + "ThumbDistal"],
			},
			{
				"is_thumb": false,
				"name": "index",
				"j": [HAND_JOINT_INDEX_PROXIMAL, HAND_JOINT_INDEX_INTERMEDIATE, HAND_JOINT_INDEX_DISTAL, HAND_JOINT_INDEX_TIP],
				"bones": [prefix + "IndexProximal", prefix + "IndexIntermediate", prefix + "IndexDistal"],
			},
			{
				"is_thumb": false,
				"name": "middle",
				"j": [HAND_JOINT_MIDDLE_PROXIMAL, HAND_JOINT_MIDDLE_INTERMEDIATE, HAND_JOINT_MIDDLE_DISTAL, HAND_JOINT_MIDDLE_TIP],
				"bones": [prefix + "MiddleProximal", prefix + "MiddleIntermediate", prefix + "MiddleDistal"],
			},
			{
				"is_thumb": false,
				"name": "ring",
				"j": [HAND_JOINT_RING_PROXIMAL, HAND_JOINT_RING_INTERMEDIATE, HAND_JOINT_RING_DISTAL, HAND_JOINT_RING_TIP],
				"bones": [prefix + "RingProximal", prefix + "RingIntermediate", prefix + "RingDistal"],
			},
			{
				"is_thumb": false,
				"name": "little",
				"j": [HAND_JOINT_PINKY_PROXIMAL, HAND_JOINT_PINKY_INTERMEDIATE, HAND_JOINT_PINKY_DISTAL, HAND_JOINT_PINKY_TIP],
				"bones": [prefix + "LittleProximal", prefix + "LittleIntermediate", prefix + "LittleDistal"],
			},
		]
	return out


func _reset_arm_cache_defaults() -> void:
	_bone_global_rest_pos = {
		"hips": Vector3(0.0, 0.92, 0.0),
		"spine": Vector3(0.0, 1.03, 0.0),
		"chest": Vector3(0.0, 1.17, 0.0),
		"upperChest": Vector3(0.0, 1.30, 0.0),
		"neck": Vector3(0.0, 1.42, 0.0),
		"head": Vector3(0.0, 1.54, 0.0),
	}
	for side in ["left", "right"]:
		var sx := 1.0 if side == "left" else -1.0
		_arm_cache[side] = {
			"spine_anchor": "upperChest",
			"has_shoulder": true,
			"shoulder_offset_from_anchor": Vector3(0.06 * sx, 0.08, 0.0),
			"upper_arm_offset_from_shoulder": Vector3(0.11 * sx, 0.0, 0.0),
			"l1": DEFAULT_UPPER_ARM_LEN,
			"l2": DEFAULT_LOWER_ARM_LEN,
			"rest_upper_dir": Vector3(sx, 0.0, 0.0),
			"rest_lower_dir": Vector3(sx, 0.0, 0.0),
			"rest_clav_dir": Vector3(sx, 0.0, 0.0),
		}
		_hand_rest_profiles[side] = _default_hand_rest_profile(side)


static func _default_hand_rest_profile(side: String) -> Dictionary:
	var sx := 1.0 if side == "left" else -1.0
	var t_dir := Vector3(0.68 * sx, -0.18, 0.71).normalized()
	return {
		"rest_palm_basis": Quaternion.IDENTITY,
		"index": {"curl1": 0.0, "splay1": 0.0, "bend2": 0.0},
		"middle": {"curl1": 0.0, "splay1": 0.0, "bend2": 0.0},
		"ring": {"curl1": 0.0, "splay1": 0.0, "bend2": 0.0},
		"little": {"curl1": 0.0, "splay1": 0.0, "bend2": 0.0},
		"thumb_dir1": t_dir,
		"thumb_dir2": t_dir,
		"thumb_dir3": t_dir,
	}


func bind_avatar(loaded_vrm: VrmLoader.LoadedVrmAvatar) -> void:
	_bound_vrm = loaded_vrm
	_bound_skeleton = loaded_vrm.skeleton if loaded_vrm != null else null
	_reset_arm_cache_defaults()

	if loaded_vrm == null or loaded_vrm.skeleton == null:
		_faces_plus_z = true
		_rest_hips_pos = Vector3(0.0, DEFAULT_REST_HIPS_HEIGHT, 0.0)
		_rest_hips_height = DEFAULT_REST_HIPS_HEIGHT
		_rest_eye_height = DEFAULT_REST_EYE_HEIGHT
		_eye_offset_in_head = DEFAULT_EYE_OFFSET_IN_HEAD
		_hips_parent_global_rest = Transform3D.IDENTITY
		if _is_calibrated:
			_character_scale = clampf(_standing_head_height / DEFAULT_REST_EYE_HEIGHT, 0.55, 1.80)
		else:
			_standing_head_height = _rest_eye_height
			_character_scale = 1.0
		return

	var skel := loaded_vrm.skeleton
	_faces_plus_z = loaded_vrm.faces_plus_z
	_rest_eye_height = clampf(loaded_vrm.rest_eye_height, 0.50, 2.80)

	_bone_global_rest_pos.clear()
	for vrm_name in OscVmcCodec.VRM_TO_GODOT_BONE.keys():
		if loaded_vrm.bone_indices.has(vrm_name):
			var idx: int = int(loaded_vrm.bone_indices[vrm_name])
			_bone_global_rest_pos[vrm_name] = skel.get_bone_global_rest(idx).origin

	if loaded_vrm.bone_indices.has("hips"):
		var hips_idx: int = int(loaded_vrm.bone_indices["hips"])
		var hips_parent := skel.get_bone_parent(hips_idx)
		_hips_parent_global_rest = skel.get_bone_global_rest(hips_parent) if hips_parent >= 0 else Transform3D.IDENTITY
		_rest_hips_pos = skel.get_bone_global_rest(hips_idx).origin
		_rest_hips_height = maxf(0.25, _rest_hips_pos.y)
	else:
		_hips_parent_global_rest = Transform3D.IDENTITY
		_rest_hips_pos = Vector3(0.0, DEFAULT_REST_HIPS_HEIGHT, 0.0)
		_rest_hips_height = DEFAULT_REST_HIPS_HEIGHT

	if _bone_global_rest_pos.has("head"):
		var head_pos: Vector3 = _bone_global_rest_pos["head"]
		var dy := clampf(_rest_eye_height - head_pos.y, 0.0, 0.14)
		var dz := 0.06 if _faces_plus_z else -0.06
		_eye_offset_in_head = Vector3(0.0, dy, dz)
	else:
		_eye_offset_in_head = DEFAULT_EYE_OFFSET_IN_HEAD

	for side in ["left", "right"]:
		_cache_arm_rest(side, loaded_vrm)
		_hand_rest_profiles[side] = _build_hand_rest_profile(side)

	if _is_calibrated:
		_character_scale = clampf(_standing_head_height / maxf(_rest_eye_height, 0.30), 0.55, 1.80)
	else:
		_standing_head_height = _rest_eye_height
		_character_scale = 1.0


func _cache_arm_rest(side: String, loaded_vrm: VrmLoader.LoadedVrmAvatar) -> void:
	var sx := 1.0 if side == "left" else -1.0
	var shoulder_name := side + "Shoulder"
	var upper_name := side + "UpperArm"
	var lower_name := side + "LowerArm"
	var hand_name := side + "Hand"

	var anchor := "upperChest"
	if not loaded_vrm.bone_indices.has("upperChest"):
		anchor = "chest" if loaded_vrm.bone_indices.has("chest") else ("spine" if loaded_vrm.bone_indices.has("spine") else "hips")

	var anchor_pos: Vector3 = _bone_global_rest_pos.get(anchor, Vector3(0.0, _rest_hips_height + 0.38, 0.0))
	var has_shoulder: bool = loaded_vrm.bone_indices.has(shoulder_name)
	var upper_pos: Vector3 = _bone_global_rest_pos.get(upper_name, anchor_pos + Vector3(0.17 * sx, 0.08, 0.0))
	var lower_pos: Vector3 = _bone_global_rest_pos.get(lower_name, upper_pos + Vector3(DEFAULT_UPPER_ARM_LEN * sx, 0.0, 0.0))
	var hand_pos: Vector3 = _bone_global_rest_pos.get(hand_name, lower_pos + Vector3(DEFAULT_LOWER_ARM_LEN * sx, 0.0, 0.0))

	var shoulder_pos: Vector3 = _bone_global_rest_pos.get(shoulder_name, anchor_pos + Vector3(0.06 * sx, 0.08, 0.0))
	var shoulder_offset_from_anchor: Vector3 = shoulder_pos - anchor_pos if has_shoulder else Vector3.ZERO
	var upper_offset_from_shoulder: Vector3 = (upper_pos - shoulder_pos) if has_shoulder else (upper_pos - anchor_pos)

	var v1 := lower_pos - upper_pos
	var v2 := hand_pos - lower_pos
	var l1 := v1.length() if v1.length() > 0.03 else DEFAULT_UPPER_ARM_LEN
	var l2 := v2.length() if v2.length() > 0.03 else DEFAULT_LOWER_ARM_LEN
	var rest_u1 := v1.normalized() if v1.length() > 1e-4 else Vector3(sx, 0.0, 0.0)
	var rest_u2 := v2.normalized() if v2.length() > 1e-4 else Vector3(sx, 0.0, 0.0)
	var rest_clav := upper_offset_from_shoulder.normalized() if upper_offset_from_shoulder.length() > 1e-4 else Vector3(sx, 0.0, 0.0)

	_arm_cache[side] = {
		"spine_anchor": anchor,
		"has_shoulder": has_shoulder,
		"shoulder_offset_from_anchor": shoulder_offset_from_anchor,
		"upper_arm_offset_from_shoulder": upper_offset_from_shoulder,
		"l1": l1,
		"l2": l2,
		"rest_upper_dir": rest_u1,
		"rest_lower_dir": rest_u2,
		"rest_clav_dir": rest_clav,
	}


func _build_hand_rest_profile(side: String) -> Dictionary:
	var profile := _default_hand_rest_profile(side)
	var hand_pos: Variant = _bone_global_rest_pos.get(side + "Hand", null)
	var idx_pos: Variant = _bone_global_rest_pos.get(side + "IndexProximal", null)
	var mid_pos: Variant = _bone_global_rest_pos.get(side + "MiddleProximal", null)
	var lit_pos: Variant = _bone_global_rest_pos.get(side + "LittleProximal", null)
	if hand_pos == null or idx_pos == null or mid_pos == null or lit_pos == null:
		return profile

	var raw_palm: Variant = _compute_canonical_palm_basis_from_points(side, hand_pos, idx_pos, mid_pos, lit_pos)
	var rest_palm := Quaternion.IDENTITY
	if raw_palm != null:
		var q_palm: Quaternion = raw_palm
		if q_palm.angle_to(Quaternion.IDENTITY) <= deg_to_rad(60.0):
			rest_palm = q_palm
	profile["rest_palm_basis"] = rest_palm
	var inv_rest_palm := rest_palm.inverse()

	for fname in ["index", "middle", "ring", "little"]:
		var cap := (fname as String).capitalize()
		var p1: Variant = _bone_global_rest_pos.get(side + cap + "Proximal", null)
		var p2: Variant = _bone_global_rest_pos.get(side + cap + "Intermediate", null)
		var p3: Variant = _bone_global_rest_pos.get(side + cap + "Distal", null)
		if p1 != null and p2 != null and p3 != null:
			var d1 := (inv_rest_palm * ((p2 as Vector3) - (p1 as Vector3))).normalized()
			var d2 := (inv_rest_palm * ((p3 as Vector3) - (p2 as Vector3))).normalized()
			if d1.length_squared() > 0.5 and d2.length_squared() > 0.5:
				var ang := _extract_four_finger_angles(side, d1, d2, d2)
				profile[fname] = {
					"curl1": clampf(ang["curl1"], deg_to_rad(-35.0), deg_to_rad(45.0)),
					"splay1": clampf(ang["splay1"], deg_to_rad(-25.0), deg_to_rad(25.0)),
					"bend2": clampf(ang["bend2"], deg_to_rad(-15.0), deg_to_rad(45.0)),
				}

	var tp: Variant = _bone_global_rest_pos.get(side + "ThumbMetacarpal", null)
	var ti: Variant = _bone_global_rest_pos.get(side + "ThumbProximal", null)
	var td: Variant = _bone_global_rest_pos.get(side + "ThumbDistal", null)
	if tp != null and ti != null:
		var td1 := (inv_rest_palm * ((ti as Vector3) - (tp as Vector3))).normalized()
		if td1.length_squared() > 0.5:
			profile["thumb_dir1"] = td1
			profile["thumb_dir2"] = td1
			profile["thumb_dir3"] = td1
	if ti != null and td != null:
		var td2 := (inv_rest_palm * ((td as Vector3) - (ti as Vector3))).normalized()
		if td2.length_squared() > 0.5:
			profile["thumb_dir2"] = td2
			profile["thumb_dir3"] = td2

	return profile


func reset() -> void:
	_body_initialized = false
	_body_yaw = PI
	_last_hmd_xz = Vector2.ZERO
	_dwell_timer = 0.0
	for side in ["left", "right"]:
		_arm_states[side] = {"linear_weight": 0.0, "last_pos": null, "last_rot": null, "thumb_curl": 0.0}
		_cached_finger_deltas[side] = {}
		_has_seen_bare_hand[side] = false


func snap_body_yaw(yaw_rad: float, hmd_world_pos: Vector3) -> void:
	_body_initialized = true
	_body_yaw = _wrap_angle_pi(yaw_rad if is_finite(yaw_rad) else PI)
	var safe_pos := hmd_world_pos if _is_vec_finite(hmd_world_pos) else Vector3.ZERO
	_last_hmd_xz = Vector2(safe_pos.x, safe_pos.z)
	_dwell_timer = 0.0


func calibrate_standing(hmd_world_y: float, floor_y: float) -> Dictionary:
	var safe_floor := floor_y if is_finite(floor_y) else 0.0
	var safe_y := hmd_world_y if is_finite(hmd_world_y) else (safe_floor + _rest_eye_height)
	var standing_h := clampf(safe_y - safe_floor, 0.90, 2.20)
	_standing_head_height = standing_h
	_character_scale = clampf(standing_h / maxf(_rest_eye_height, 0.30), 0.55, 1.80)
	_seated_ref_height = clampf(_seated_ref_height, 0.65, maxf(0.70, standing_h - 0.15))
	_is_calibrated = true
	return {
		"standing_head_height": _standing_head_height,
		"character_scale": _character_scale,
		"seated_ref_height": _seated_ref_height,
		"is_calibrated": _is_calibrated,
	}


func solve_into_avatar(loaded_vrm: VrmLoader.LoadedVrmAvatar, frame: Dictionary, dt: float) -> Dictionary:
	if loaded_vrm != _bound_vrm or (loaded_vrm != null and loaded_vrm.skeleton != _bound_skeleton):
		bind_avatar(loaded_vrm)

	var safe_dt := clampf(dt, 0.0001, 0.1) if is_finite(dt) and dt > 0.0 else (1.0 / 90.0)
	var raw_floor_y: float = float(frame.get("floor_y", 0.0))
	var safe_floor_y: float = raw_floor_y if is_finite(raw_floor_y) else 0.0

	var raw_hmd_pos: Variant = frame.get("hmd_pos", Vector3(0.0, safe_floor_y + _standing_head_height, 0.0))
	var raw_hmd_rot: Variant = frame.get("hmd_rot", Quaternion.IDENTITY)
	var hmd_tracked: bool = bool(frame.get("hmd_tracked", false))
	var hmd_pos := Vector3(0.0, safe_floor_y + _standing_head_height, 0.0)
	var hmd_rot := Quaternion.IDENTITY
	if hmd_tracked and raw_hmd_pos is Vector3 and raw_hmd_rot is Quaternion:
		var p_hmd: Vector3 = raw_hmd_pos
		var r_hmd: Quaternion = raw_hmd_rot
		if _is_usable_hmd(p_hmd, r_hmd):
			hmd_pos = p_hmd
			hmd_rot = r_hmd.normalized()

	# 1. Arbitrate left/right hand targets: bare hand > controller grip > none
	var left_target := _arbitrate_side_target("left", frame)
	var right_target := _arbitrate_side_target("right", frame)

	var left_wrist_for_yaw: Variant = left_target["wrist_pos"] if left_target["source"] != "none" else null
	var right_wrist_for_yaw: Variant = right_target["wrist_pos"] if right_target["source"] != "none" else null

	# 2. Body yaw deadzone (±38 deg) + Neck/Head 35%/65% split with tanh soft clamp
	_step_body_yaw(hmd_pos, hmd_rot, safe_dt, left_wrist_for_yaw, right_wrist_for_yaw)

	# 3. Standing / crouching posture blend
	var head_above_floor := clampf(hmd_pos.y - safe_floor_y, 0.35, 2.30)
	var posture := _solve_posture(head_above_floor)
	var bone_deltas: Dictionary = posture["bones"]
	var hips_offset: Vector3 = posture["hips_offset"]
	var hips_pos_char := _rest_hips_pos + hips_offset * (_rest_hips_height / DEFAULT_REST_HIPS_HEIGHT)

	# Compute head residual relative to upperChest/chest accumulated rotation
	var hips_q: Quaternion = bone_deltas.get("hips", Quaternion.IDENTITY)
	var spine_q: Quaternion = bone_deltas.get("spine", Quaternion.IDENTITY)
	var chest_q: Quaternion = bone_deltas.get("chest", Quaternion.IDENTITY)
	var uc_q: Quaternion = bone_deltas.get("upperChest", Quaternion.IDENTITY)
	var chest_accum := _compute_spine_accum(loaded_vrm, hips_q, spine_q, chest_q, uc_q)

	var head_rel_body := _compute_head_rel_body_rotation(_body_yaw, hmd_rot)
	var head_residual := (chest_accum.inverse() * head_rel_body).normalized()
	var split := _split_neck_head(head_residual)
	bone_deltas["neck"] = split["neck"]
	bone_deltas["head"] = split["head"]

	# Forward kinematics of spine + head to compute live eye position in character space
	var fk_spine := _compute_spine_and_head_fk(loaded_vrm, hips_pos_char, bone_deltas)
	var live_eye_char: Vector3 = fk_spine["eye_pos"]

	# Align avatar eyes vertically to HMD (via hips vertical adjustment within safe leg range)
	var target_eye_char_y := clampf(head_above_floor / _character_scale, 0.35, 2.30)
	var eye_y_delta := target_eye_char_y - live_eye_char.y
	var min_hips_y := _rest_hips_height * 0.22
	var max_hips_y := _rest_hips_height + 0.08
	var adjusted_hips_y := clampf(hips_pos_char.y + eye_y_delta, min_hips_y, max_hips_y)
	var actual_hips_shift_y := adjusted_hips_y - hips_pos_char.y
	hips_pos_char.y = adjusted_hips_y
	if absf(actual_hips_shift_y) > 1e-6:
		fk_spine = _compute_spine_and_head_fk(loaded_vrm, hips_pos_char, bone_deltas)
		live_eye_char = fk_spine["eye_pos"]

	# Align avatar eyes horizontally (XZ) to HMD -> root_world_pos
	var body_q := _body_rotation_quat(_body_yaw)
	var world_eye_offset := (body_q * live_eye_char) * _character_scale
	var root_world_pos := Vector3(
		hmd_pos.x - world_eye_offset.x,
		safe_floor_y,
		hmd_pos.z - world_eye_offset.z
	)

	# 4 & 5. Smooth arm-loss state machine + analytical 2-bone arm IK (left & right)
	_solve_arm_side("left", left_target, fk_spine, root_world_pos, body_q, safe_dt, bone_deltas)
	_solve_arm_side("right", right_target, fk_spine, root_world_pos, body_q, safe_dt, bone_deltas)

	# 6. 10-finger FK (bare hand 26-joint or controller analog/button fallback)
	_solve_fingers_side("left", left_target, frame.get("left_controller", {}), safe_dt, bone_deltas)
	_solve_fingers_side("right", right_target, frame.get("right_controller", {}), safe_dt, bone_deltas)

	# Reset toes to neutral if present so prior animations don't linger
	bone_deltas["leftToes"] = Quaternion.IDENTITY
	bone_deltas["rightToes"] = Quaternion.IDENTITY

	# 7. Write directly into loaded_vrm.skeleton (and scale root if calibrated)
	_write_pose_to_avatar(loaded_vrm, hips_pos_char, bone_deltas)

	return {
		"root_world_pos": root_world_pos,
		"body_yaw": _body_yaw,
		"eye_height": live_eye_char.y * _character_scale,
		"left_source": left_target["source"],
		"right_source": right_target["source"],
	}


func _arbitrate_side_target(side: String, frame: Dictionary) -> Dictionary:
	var hand_key := side + "_hand"
	var ctrl_key := side + "_controller"
	var hand_dict_var: Variant = frame.get(hand_key, null)
	if hand_dict_var is Dictionary:
		var hand_dict: Dictionary = hand_dict_var
		if bool(hand_dict.get("tracked", false)):
			var joints_var: Variant = hand_dict.get("joints_world", null)
			if joints_var is Dictionary:
				var joints: Dictionary = joints_var
				var parsed := _parse_bare_hand_joints(side, joints)
				if parsed["ok"]:
					_has_seen_bare_hand[side] = true
					return {
						"source": "hand",
						"wrist_pos": parsed["wrist_pos"],
						"wrist_rot": parsed["wrist_rot"],
						"joints": parsed["positions"],
					}

	var ctrl_dict_var: Variant = frame.get(ctrl_key, null)
	if ctrl_dict_var is Dictionary:
		var ctrl_dict: Dictionary = ctrl_dict_var
		if bool(ctrl_dict.get("tracked", false)):
			var g_pos_var: Variant = ctrl_dict.get("grip_pos", null)
			var g_rot_var: Variant = ctrl_dict.get("grip_rot", null)
			if g_pos_var is Vector3 and g_rot_var is Quaternion:
				var g_pos: Vector3 = g_pos_var
				var g_rot: Quaternion = g_rot_var
				if _is_vec_finite(g_pos) and _is_quat_finite(g_rot):
					_has_seen_bare_hand[side] = false
					_cached_finger_deltas[side] = {}
					var conv := _controller_pose_to_wrist_target(side, g_pos, g_rot)
					return {
						"source": "controller",
						"wrist_pos": conv["pos"],
						"wrist_rot": conv["rot"],
						"joints": {},
					}

	return {
		"source": "none",
		"wrist_pos": null,
		"wrist_rot": null,
		"joints": {},
	}


func _parse_bare_hand_joints(side: String, joints: Dictionary) -> Dictionary:
	var positions: Dictionary = {}
	for j_key in joints.keys():
		var idx := int(j_key)
		var val: Variant = joints[j_key]
		if val is Transform3D:
			var xf: Transform3D = val
			if _is_vec_finite(xf.origin):
				positions[idx] = xf.origin
		elif val is Vector3:
			var pv: Vector3 = val
			if _is_vec_finite(pv):
				positions[idx] = pv

	if not positions.has(HAND_JOINT_WRIST):
		return {"ok": false}
	var wrist_pos: Vector3 = positions[HAND_JOINT_WRIST]
	if wrist_pos.length_squared() < 1e-8 and positions.size() <= 1:
		return {"ok": false}

	var palm_rot: Variant = null
	if positions.has(HAND_JOINT_INDEX_PROXIMAL) and positions.has(HAND_JOINT_MIDDLE_PROXIMAL) and positions.has(HAND_JOINT_PINKY_PROXIMAL):
		palm_rot = _compute_canonical_palm_basis_from_points(
			side,
			wrist_pos,
			positions[HAND_JOINT_INDEX_PROXIMAL],
			positions[HAND_JOINT_MIDDLE_PROXIMAL],
			positions[HAND_JOINT_PINKY_PROXIMAL]
		)

	if palm_rot == null:
		var wrist_raw: Variant = joints.get(HAND_JOINT_WRIST, null)
		if wrist_raw is Transform3D:
			var w_xf: Transform3D = wrist_raw
			var w_basis := w_xf.basis.orthonormalized()
			if w_basis.determinant() > 0.1:
				var w_q := w_basis.get_rotation_quaternion().normalized()
				var q_off := _q_left_oxr_to_canon if side == "left" else _q_right_oxr_to_canon
				palm_rot = (w_q * q_off).normalized()

	if palm_rot == null or not _is_quat_finite(palm_rot):
		return {"ok": false}

	return {
		"ok": true,
		"wrist_pos": wrist_pos,
		"wrist_rot": (palm_rot as Quaternion).normalized(),
		"positions": positions,
	}


static func _controller_pose_to_wrist_target(side: String, ctrl_pos: Vector3, ctrl_rot: Quaternion) -> Dictionary:
	var norm_rot := ctrl_rot.normalized()
	var wrist_pos := ctrl_pos + norm_rot * Vector3(0.0, -0.02, 0.08)
	var q_offset := _q_left_ctrl_to_canon if side == "left" else _q_right_ctrl_to_canon
	var m_canon := (norm_rot * q_offset).normalized()
	return {"pos": wrist_pos, "rot": m_canon}


func _step_body_yaw(
	hmd_pos: Vector3,
	hmd_rot: Quaternion,
	dt: float,
	left_wrist: Variant,
	right_wrist: Variant
) -> void:
	var hmd_yaw := _extract_hmd_horizontal_yaw(hmd_rot)
	var current_xz := Vector2(hmd_pos.x, hmd_pos.z)

	if not _body_initialized:
		_body_initialized = true
		_body_yaw = hmd_yaw
		_last_hmd_xz = current_xz
		_dwell_timer = 0.0
		return

	var deadzone_rad := deg_to_rad(BODY_YAW_DEADZONE_DEG)
	var dwell_thresh_rad := deg_to_rad(BODY_DWELL_THRESHOLD_DEG)
	var yaw_diff := _wrap_angle_pi(hmd_yaw - _body_yaw)

	if absf(yaw_diff) > deadzone_rad:
		var boundary_target := _wrap_angle_pi(hmd_yaw - (deadzone_rad if yaw_diff > 0.0 else -deadzone_rad))
		var alpha_fast := 1.0 - exp(-BODY_FAST_FOLLOW_RATE * dt)
		_body_yaw = _lerp_angle(_body_yaw, boundary_target, alpha_fast)
		_dwell_timer = 0.0
	else:
		if absf(yaw_diff) > dwell_thresh_rad:
			_dwell_timer += dt
			if _dwell_timer >= BODY_DWELL_SEC:
				var alpha_dwell := 1.0 - exp(-BODY_DWELL_FOLLOW_RATE * dt)
				_body_yaw = _lerp_angle(_body_yaw, hmd_yaw, alpha_dwell)
		else:
			_dwell_timer = 0.0

		var xz_move := current_xz - _last_hmd_xz
		var speed := xz_move.length() / dt
		if speed > 0.25:
			var walk_alpha := 1.0 - exp(-BODY_WALK_FOLLOW_RATE * dt)
			_body_yaw = _lerp_angle(_body_yaw, hmd_yaw, walk_alpha)

		if left_wrist is Vector3 and right_wrist is Vector3:
			var lw: Vector3 = left_wrist
			var rw: Vector3 = right_wrist
			if lw.y < hmd_pos.y - 0.15 and rw.y < hmd_pos.y - 0.15:
				var mid := (lw + rw) * 0.5
				var hand_dir_xz := Vector2(mid.x - hmd_pos.x, mid.z - hmd_pos.z)
				if hand_dir_xz.length() > 0.18:
					var hands_yaw := atan2(hand_dir_xz.x, hand_dir_xz.y)
					var hand_diff := _wrap_angle_pi(hands_yaw - _body_yaw)
					yaw_diff = _wrap_angle_pi(hmd_yaw - _body_yaw)
					if hand_diff * yaw_diff > 0.0:
						var alpha_assist := 1.0 - exp(-BODY_HAND_ASSIST_RATE * dt)
						_body_yaw = _lerp_angle(_body_yaw, hands_yaw, alpha_assist * 0.5)

	_last_hmd_xz = current_xz


func _body_rotation_quat(body_yaw: float) -> Quaternion:
	var eff_yaw := body_yaw if _faces_plus_z else _wrap_angle_pi(body_yaw + PI)
	return Quaternion(Vector3.UP, eff_yaw).normalized()


func _compute_head_rel_body_rotation(body_yaw: float, hmd_rot: Quaternion) -> Quaternion:
	var q_body := _body_rotation_quat(body_yaw)
	if _faces_plus_z:
		return (q_body.inverse() * hmd_rot.normalized() * RY_PI).normalized()
	return (q_body.inverse() * hmd_rot.normalized()).normalized()


static func _soft_clamp_angle(angle_rad: float, max_abs_rad: float, soft_ratio: float = 0.72) -> float:
	if not is_finite(angle_rad) or not is_finite(max_abs_rad) or max_abs_rad <= 1e-5:
		return 0.0
	var abs_ang := absf(angle_rad)
	var soft_start := max_abs_rad * clampf(soft_ratio, 0.1, 0.98)
	if abs_ang <= soft_start:
		return angle_rad
	var margin := maxf(max_abs_rad - soft_start, 1e-5)
	var damped := soft_start + margin * tanh((abs_ang - soft_start) / margin)
	return damped if angle_rad >= 0.0 else -damped


static func _split_neck_head(total_head_delta: Quaternion) -> Dictionary:
	var max_yaw := deg_to_rad(MAX_HEAD_YAW_DEG)
	var max_pitch := deg_to_rad(MAX_HEAD_PITCH_DEG)
	var max_roll := deg_to_rad(MAX_HEAD_ROLL_DEG)

	var q := total_head_delta.normalized()
	var fwd := q * Vector3(0.0, 0.0, 1.0)
	var up := q * Vector3(0.0, 1.0, 0.0)

	var raw_yaw := _soft_clamp_angle(atan2(fwd.x, fwd.z), max_yaw, 0.75)
	var horiz := sqrt(fwd.x * fwd.x + fwd.z * fwd.z)
	var raw_pitch := _soft_clamp_angle(atan2(-fwd.y, maxf(horiz, 1e-5)), max_pitch, 0.75)

	var no_roll := (Quaternion(Vector3.UP, raw_yaw) * Quaternion(Vector3.RIGHT, raw_pitch)).normalized()
	var no_roll_up := no_roll * Vector3.UP
	var no_roll_right := no_roll * Vector3.RIGHT
	var roll_fwd := no_roll * Vector3.BACK
	var measured_roll := 0.0
	if roll_fwd.length() > 0.5:
		measured_roll = atan2(no_roll_up.cross(up).dot(roll_fwd), no_roll_up.dot(up))
	else:
		measured_roll = asin(clampf(-up.dot(no_roll_right), -1.0, 1.0))
	var clamped_roll := _soft_clamp_angle(measured_roll, max_roll, 0.67)

	var clamped := (no_roll * Quaternion(Vector3.BACK, clamped_roll)).normalized()
	var neck := Quaternion.IDENTITY.slerp(clamped, NECK_SPLIT_RATIO).normalized()
	var head := (neck.inverse() * clamped).normalized()
	return {"neck": neck, "head": head}


func _solve_posture(head_above_floor: float) -> Dictionary:
	var stand_ref := maxf(_standing_head_height, 0.90)
	var ratio := clampf(head_above_floor / stand_ref, 0.35, 1.10)

	if ratio >= 0.94:
		return {
			"hips_offset": _stand_keyframe["hips_offset"],
			"bones": (_stand_keyframe["bones"] as Dictionary).duplicate(),
		}
	elif ratio >= 0.72:
		var u := _smoothstep((0.94 - ratio) / (0.94 - 0.72))
		return {
			"hips_offset": (_stand_keyframe["hips_offset"] as Vector3).lerp(_crouch_keyframe["hips_offset"], u),
			"bones": _interp_keyframes(_stand_keyframe["bones"], _crouch_keyframe["bones"], u),
		}
	else:
		var u := _smoothstep((0.72 - ratio) / (0.72 - 0.46))
		return {
			"hips_offset": (_crouch_keyframe["hips_offset"] as Vector3).lerp(_low_keyframe["hips_offset"], u),
			"bones": _interp_keyframes(_crouch_keyframe["bones"], _low_keyframe["bones"], u),
		}


static func _interp_keyframes(a: Dictionary, b: Dictionary, u: float) -> Dictionary:
	var out: Dictionary = {}
	for k in a.keys():
		var qa: Quaternion = a.get(k, Quaternion.IDENTITY)
		var qb: Quaternion = b.get(k, Quaternion.IDENTITY)
		out[k] = qa.slerp(qb, u).normalized()
	return out


func _compute_spine_accum(
	loaded_vrm: VrmLoader.LoadedVrmAvatar,
	hips_q: Quaternion,
	spine_q: Quaternion,
	chest_q: Quaternion,
	uc_q: Quaternion
) -> Quaternion:
	var accum := hips_q
	if loaded_vrm == null or loaded_vrm.bone_indices.has("spine"):
		accum = (accum * spine_q).normalized()
	if loaded_vrm == null or loaded_vrm.bone_indices.has("chest"):
		accum = (accum * chest_q).normalized()
	if loaded_vrm == null or loaded_vrm.bone_indices.has("upperChest"):
		accum = (accum * uc_q).normalized()
	return accum


func _compute_spine_and_head_fk(
	loaded_vrm: VrmLoader.LoadedVrmAvatar,
	hips_pos_char: Vector3,
	bone_deltas: Dictionary
) -> Dictionary:
	var positions: Dictionary = {}
	var rotations: Dictionary = {}

	var cur_pos := hips_pos_char
	var cur_rot: Quaternion = (bone_deltas.get("hips", Quaternion.IDENTITY) as Quaternion).normalized()
	positions["hips"] = cur_pos
	rotations["hips"] = cur_rot

	var prev_rest_pos: Vector3 = _bone_global_rest_pos.get("hips", _rest_hips_pos)
	for bname in ["spine", "chest", "upperChest", "neck", "head"]:
		var exists := (loaded_vrm == null) or loaded_vrm.bone_indices.has(bname)
		if not exists:
			positions[bname] = cur_pos
			rotations[bname] = cur_rot
			continue
		var rest_pos: Vector3 = _bone_global_rest_pos.get(bname, prev_rest_pos + Vector3(0.0, 0.12, 0.0))
		var offset := rest_pos - prev_rest_pos
		cur_pos = cur_pos + cur_rot * offset
		var delta_q: Quaternion = bone_deltas.get(bname, Quaternion.IDENTITY)
		cur_rot = (cur_rot * delta_q).normalized()
		positions[bname] = cur_pos
		rotations[bname] = cur_rot
		prev_rest_pos = rest_pos

	var head_pos: Vector3 = positions["head"]
	var head_rot: Quaternion = rotations["head"]
	return {
		"positions": positions,
		"rotations": rotations,
		"eye_pos": head_pos + head_rot * _eye_offset_in_head,
	}


func _solve_arm_side(
	side: String,
	target_info: Dictionary,
	fk_spine: Dictionary,
	root_world_pos: Vector3,
	body_q: Quaternion,
	dt: float,
	bone_deltas: Dictionary
) -> void:
	var arm_state: Dictionary = _arm_states[side]
	var is_tracked: bool = target_info["source"] != "none" and target_info["wrist_pos"] != null and target_info["wrist_rot"] != null

	if is_tracked:
		arm_state["last_pos"] = target_info["wrist_pos"]
		arm_state["last_rot"] = (target_info["wrist_rot"] as Quaternion).normalized()
		arm_state["linear_weight"] = clampf(float(arm_state["linear_weight"]) + dt / ARM_RECOVER_IN_SEC, 0.0, 1.0)
	else:
		arm_state["linear_weight"] = clampf(float(arm_state["linear_weight"]) - dt / ARM_LOSS_OUT_SEC, 0.0, 1.0)

	var last_pos_var: Variant = arm_state["last_pos"]
	var last_rot_var: Variant = arm_state["last_rot"]
	var ik_weight := _smoothstep(float(arm_state["linear_weight"])) if (last_pos_var is Vector3 and last_rot_var is Quaternion) else 0.0

	if ik_weight <= 1e-4:
		return

	var cache: Dictionary = _arm_cache[side]
	var anchor_name: String = cache["spine_anchor"]
	var spine_positions: Dictionary = fk_spine["positions"]
	var spine_rotations: Dictionary = fk_spine["rotations"]
	var anchor_pos: Vector3 = spine_positions.get(anchor_name, Vector3(0.0, _rest_hips_height + 0.38, 0.0))
	var anchor_rot: Quaternion = spine_rotations.get(anchor_name, Quaternion.IDENTITY)

	var inv_body := body_q.inverse()
	var inv_scale := 1.0 / _character_scale
	var w_pos: Vector3 = last_pos_var
	var w_rot: Quaternion = last_rot_var
	var target_wrist_char := (inv_body * (w_pos - root_world_pos)) * inv_scale
	var target_wrist_rot_char := (inv_body * w_rot).normalized()

	var is_left := side == "left"
	var sx := 1.0 if is_left else -1.0
	var has_shoulder: bool = bool(cache["has_shoulder"])
	var shoulder_offset: Vector3 = cache["shoulder_offset_from_anchor"]
	var upper_arm_offset: Vector3 = cache["upper_arm_offset_from_shoulder"]
	var l1: float = float(cache["l1"])
	var l2: float = float(cache["l2"])
	var rest_u1: Vector3 = cache["rest_upper_dir"]
	var rest_u2: Vector3 = cache["rest_lower_dir"]
	var rest_clav: Vector3 = cache["rest_clav_dir"]

	var shoulder_name := side + "Shoulder"
	var upper_name := side + "UpperArm"
	var lower_name := side + "LowerArm"
	var hand_name := side + "Hand"

	# Clavicle 25% elevation/protraction follow
	var shoulder_pos_char := anchor_pos + anchor_rot * shoulder_offset
	var q_shoulder_norm := Quaternion.IDENTITY
	var q_shoulder_accum := anchor_rot
	if has_shoulder:
		var clav_cur_dir := (anchor_rot * rest_clav).normalized()
		var to_wrist_clav := target_wrist_char - shoulder_pos_char
		if to_wrist_clav.length_squared() > 1e-6 and clav_cur_dir.length_squared() > 1e-6:
			var q_clav_full := _quat_from_to(clav_cur_dir, to_wrist_clav.normalized())
			var q_clav_25 := Quaternion.IDENTITY.slerp(q_clav_full, CLAVICLE_FOLLOW_RATIO).normalized()
			var q_clav_clamped := _clamp_quat_angle(q_clav_25, deg_to_rad(CLAVICLE_MAX_ANGLE_DEG))
			q_shoulder_norm = (anchor_rot.inverse() * q_clav_clamped * anchor_rot).normalized()
			q_shoulder_accum = (anchor_rot * q_shoulder_norm).normalized()
	var upper_arm_pos_char := shoulder_pos_char + q_shoulder_accum * upper_arm_offset

	# Soft max-reach clamp 0.995 * (L1 + L2)
	var to_target := target_wrist_char - upper_arm_pos_char
	var dist := to_target.length()
	var max_reach := MAX_ARM_REACH_RATIO * (l1 + l2)
	var min_reach := maxf(0.05, absf(l1 - l2) + 0.02)
	var d := clampf(dist, min_reach, max_reach)
	var target_dir := (to_target / dist) if dist > 1e-5 else rest_u1
	var clamped_wrist := upper_arm_pos_char + target_dir * d

	# Outward / back / down elbow pole vector preventing hyperextension / inversion
	var mid_sw := (upper_arm_pos_char + clamped_wrist) * 0.5
	var pole_pos := Vector3(mid_sw.x + 0.28 * sx, mid_sw.y - 0.16, mid_sw.z - 0.34)
	var pole_vec := pole_pos - upper_arm_pos_char
	var bend_normal := pole_vec - target_dir * pole_vec.dot(target_dir)
	if bend_normal.length_squared() < 1e-6:
		var fb := Vector3(0.5 * sx, -0.4, -0.8).normalized()
		bend_normal = fb - target_dir * fb.dot(target_dir)
		if bend_normal.length_squared() < 1e-6:
			bend_normal = target_dir.cross(Vector3.UP)
			if bend_normal.length_squared() < 1e-6:
				bend_normal = target_dir.cross(Vector3.BACK)
	var bend_dir := bend_normal.normalized()

	# Law of cosines for upper & lower arm unit vectors
	var cos_alpha := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var sin_alpha := sqrt(maxf(0.0, 1.0 - cos_alpha * cos_alpha))
	var u1 := (target_dir * cos_alpha + bend_dir * sin_alpha).normalized()
	var elbow_pos := upper_arm_pos_char + u1 * l1
	var u2 := (clamped_wrist - elbow_pos).normalized()

	# Orthonormal upper-arm frame aligned to the (S, E, W) hinge plane
	var q_upper_frame: Quaternion
	if is_left:
		var col_x := u1
		var col_y := u1.cross(bend_dir)
		if col_y.length_squared() < 1e-6:
			col_y = Vector3.UP
		col_y = col_y.normalized()
		var col_z := col_x.cross(col_y).normalized()
		q_upper_frame = _basis_quat(col_x, col_y, col_z)
	else:
		var col_x := -u1
		var col_y := bend_dir.cross(u1)
		if col_y.length_squared() < 1e-6:
			col_y = Vector3.UP
		col_y = col_y.normalized()
		var col_z := col_x.cross(col_y).normalized()
		q_upper_frame = _basis_quat(col_x, col_y, col_z)

	var rest_axis := Vector3(sx, 0.0, 0.0)
	var q_rest_align := _quat_from_to(rest_u1, rest_axis)
	var q_upper_accum := (q_upper_frame * q_rest_align).normalized()

	# Lower-arm pure hinge swing onto u2
	var cur_lower_dir := (q_upper_accum * rest_u2).normalized()
	var q_lower_swing := _quat_from_to(cur_lower_dir, u2)
	var q_lower_base := (q_lower_swing * q_upper_accum).normalized()

	# Wrist orientation alignment + forearm longitudinal twist clamp (±165 deg)
	var q_wrist_delta := (target_wrist_rot_char * q_lower_base.inverse()).normalized()
	var st := _decompose_swing_twist(q_wrist_delta, u2)
	var q_wrist_swing: Quaternion = st["swing"]
	var raw_twist: float = float(st["twist"])
	var twist_limit := deg_to_rad(FOREARM_TWIST_LIMIT_DEG)
	var clamped_twist := clampf(raw_twist, -twist_limit, twist_limit)
	var lower_twist := clamped_twist * FOREARM_TWIST_LOWER_SHARE
	var hand_twist := clamped_twist * FOREARM_TWIST_HAND_SHARE

	var q_lower_final := (Quaternion(u2, lower_twist) * q_lower_base).normalized()
	var q_hand_final := (q_wrist_swing * Quaternion(u2, lower_twist + hand_twist) * q_lower_base).normalized()

	var ik_shoulder_norm := q_shoulder_norm
	var ik_upper_norm := (q_shoulder_accum.inverse() * q_upper_accum).normalized()
	var ik_lower_norm := (q_upper_accum.inverse() * q_lower_final).normalized()
	var ik_hand_norm := (q_lower_final.inverse() * q_hand_final).normalized()

	var fk_shoulder: Quaternion = bone_deltas.get(shoulder_name, Quaternion.IDENTITY)
	var fk_upper: Quaternion = bone_deltas.get(upper_name, Quaternion.IDENTITY)
	var fk_lower: Quaternion = bone_deltas.get(lower_name, Quaternion.IDENTITY)
	var fk_hand: Quaternion = bone_deltas.get(hand_name, Quaternion.IDENTITY)

	if has_shoulder:
		bone_deltas[shoulder_name] = fk_shoulder.slerp(ik_shoulder_norm, ik_weight).normalized()
	bone_deltas[upper_name] = fk_upper.slerp(ik_upper_norm, ik_weight).normalized()
	bone_deltas[lower_name] = fk_lower.slerp(ik_lower_norm, ik_weight).normalized()
	bone_deltas[hand_name] = fk_hand.slerp(ik_hand_norm, ik_weight).normalized()


func _solve_fingers_side(
	side: String,
	target_info: Dictionary,
	ctrl_raw: Variant,
	dt: float,
	bone_deltas: Dictionary
) -> void:
	var source: String = str(target_info.get("source", "none"))
	var specs: Array = _finger_specs[side]
	var rest_prof: Dictionary = _hand_rest_profiles[side]

	if source == "hand":
		var joints: Dictionary = target_info.get("joints", {})
		var hand_rot_var: Variant = target_info.get("wrist_rot", null)
		if hand_rot_var is Quaternion and not joints.is_empty():
			var palm_basis: Quaternion = hand_rot_var
			var inv_palm := palm_basis.inverse()
			var r_palm: Quaternion = rest_prof["rest_palm_basis"]
			var r_palm_inv := r_palm.inverse()
			var has_palm_tilt := r_palm.angle_to(Quaternion.IDENTITY) > 1e-4

			var deltas: Dictionary = {}
			var curl_sign := -1.0 if side == "left" else 1.0
			var splay_sign := -1.0 if side == "left" else 1.0

			for spec in specs:
				var j_arr: Array = spec["j"]
				var b_arr: Array = spec["bones"]
				if not (joints.has(j_arr[0]) and joints.has(j_arr[1]) and joints.has(j_arr[2]) and joints.has(j_arr[3])):
					continue
				var p0: Vector3 = joints[j_arr[0]]
				var p1: Vector3 = joints[j_arr[1]]
				var p2: Vector3 = joints[j_arr[2]]
				var p3: Vector3 = joints[j_arr[3]]
				var d1 := (inv_palm * (p1 - p0)).normalized()
				var d2 := (inv_palm * (p2 - p1)).normalized()
				var d3 := (inv_palm * (p3 - p2)).normalized()
				if d1.length_squared() < 0.5 or d2.length_squared() < 0.5 or d3.length_squared() < 0.5:
					continue

				if bool(spec["is_thumb"]):
					var t_dir1: Vector3 = rest_prof["thumb_dir1"]
					var t_dir2: Vector3 = rest_prof["thumb_dir2"]
					var t_dir3: Vector3 = rest_prof["thumb_dir3"]
					var c1 := _clamp_quat_angle(_quat_from_to(t_dir1, d1), MAX_THUMB_PROX_RAD)
					var t2_after1 := c1 * t_dir2
					var step2 := _clamp_quat_angle(_quat_from_to(t2_after1, d2), MAX_FINGER_BEND_RAD)
					var c2 := (step2 * c1).normalized()
					var t3_after2 := c2 * t_dir3
					var step3 := _clamp_quat_angle(_quat_from_to(t3_after2, d3), MAX_FINGER_BEND_RAD)
					var c3 := (step3 * c2).normalized()

					var dp1 := c1
					var dp2 := (c1.inverse() * c2).normalized()
					var dp3 := (c2.inverse() * c3).normalized()
					if has_palm_tilt:
						dp1 = (r_palm * dp1 * r_palm_inv).normalized()
						dp2 = (r_palm * dp2 * r_palm_inv).normalized()
						dp3 = (r_palm * dp3 * r_palm_inv).normalized()
					deltas[b_arr[0]] = dp1
					deltas[b_arr[1]] = dp2
					deltas[b_arr[2]] = dp3
				else:
					var ang := _extract_four_finger_angles(side, d1, d2, d3)
					var r_cal: Dictionary = rest_prof[spec["name"]]
					var q_prox_user := (Quaternion(Vector3.UP, ang["splay1"] * splay_sign) * Quaternion(Vector3.BACK, ang["curl1"] * curl_sign)).normalized()
					var q_prox_rest := (Quaternion(Vector3.UP, float(r_cal["splay1"]) * splay_sign) * Quaternion(Vector3.BACK, float(r_cal["curl1"]) * curl_sign)).normalized()
					var q_inter_rest := (q_prox_rest * Quaternion(Vector3.BACK, float(r_cal["bend2"]) * curl_sign)).normalized()

					var dp1 := (q_prox_user * q_prox_rest.inverse()).normalized()
					var dp2 := (q_prox_rest * Quaternion(Vector3.BACK, (ang["bend2"] - float(r_cal["bend2"])) * curl_sign) * q_prox_rest.inverse()).normalized()
					var dp3 := (q_inter_rest * Quaternion(Vector3.BACK, ang["bend3"] * curl_sign) * q_inter_rest.inverse()).normalized()
					if has_palm_tilt:
						dp1 = (r_palm * dp1 * r_palm_inv).normalized()
						dp2 = (r_palm * dp2 * r_palm_inv).normalized()
						dp3 = (r_palm * dp3 * r_palm_inv).normalized()
					deltas[b_arr[0]] = dp1
					deltas[b_arr[1]] = dp2
					deltas[b_arr[2]] = dp3

			if not deltas.is_empty():
				_cached_finger_deltas[side] = deltas
			for k in (_cached_finger_deltas[side] as Dictionary).keys():
				bone_deltas[k] = _cached_finger_deltas[side][k]
			return

	if source == "controller" and ctrl_raw is Dictionary:
		var ctrl: Dictionary = ctrl_raw
		var trig := clampf(float(ctrl.get("trigger", 0.0)), 0.0, 1.0)
		if bool(ctrl.get("trigger_click", false)):
			trig = maxf(trig, 0.90)
		var grip_val := clampf(float(ctrl.get("grip", 0.0)), 0.0, 1.0)
		var thumb_pressed := bool(ctrl.get("ax_pressed", false)) or bool(ctrl.get("by_pressed", false))
		var arm_state: Dictionary = _arm_states[side]
		var target_thumb := 1.0 if thumb_pressed else 0.0
		var alpha_t := 1.0 - exp(-28.0 * dt)
		var thumb_u := lerpf(float(arm_state["thumb_curl"]), target_thumb, alpha_t)
		arm_state["thumb_curl"] = thumb_u

		var curl_sign := -1.0 if side == "left" else 1.0
		var sx := 1.0 if side == "left" else -1.0

		for spec in specs:
			var b_arr: Array = spec["bones"]
			var fname: String = spec["name"]
			if fname == "thumb":
				var u_t := lerpf(0.06, 1.0, thumb_u)
				bone_deltas[b_arr[0]] = (Quaternion(Vector3.UP, deg_to_rad(18.0 * u_t * sx)) * Quaternion(Vector3.RIGHT, deg_to_rad(22.0 * u_t)) * Quaternion(Vector3.BACK, deg_to_rad(16.0 * u_t * curl_sign))).normalized()
				bone_deltas[b_arr[1]] = (Quaternion(Vector3.RIGHT, deg_to_rad(24.0 * u_t)) * Quaternion(Vector3.BACK, deg_to_rad(22.0 * u_t * curl_sign))).normalized()
				bone_deltas[b_arr[2]] = Quaternion(Vector3.BACK, deg_to_rad(32.0 * u_t * curl_sign)).normalized()
			else:
				var raw_u := trig if fname == "index" else grip_val
				var u := lerpf(0.08, 1.0, raw_u)
				bone_deltas[b_arr[0]] = Quaternion(Vector3.BACK, deg_to_rad(62.0 * u * curl_sign)).normalized()
				bone_deltas[b_arr[1]] = Quaternion(Vector3.BACK, deg_to_rad(78.0 * u * curl_sign)).normalized()
				bone_deltas[b_arr[2]] = Quaternion(Vector3.BACK, deg_to_rad(54.0 * u * curl_sign)).normalized()
		return

	# Untracked: keep cached bare-hand pose if previously seen, else slight relaxed curve
	if bool(_has_seen_bare_hand[side]) and not (_cached_finger_deltas[side] as Dictionary).is_empty():
		for k in (_cached_finger_deltas[side] as Dictionary).keys():
			bone_deltas[k] = _cached_finger_deltas[side][k]
	else:
		var curl_sign := -1.0 if side == "left" else 1.0
		for spec in specs:
			var b_arr: Array = spec["bones"]
			if bool(spec["is_thumb"]):
				bone_deltas[b_arr[0]] = Quaternion.IDENTITY
				bone_deltas[b_arr[1]] = Quaternion.IDENTITY
				bone_deltas[b_arr[2]] = Quaternion.IDENTITY
			else:
				bone_deltas[b_arr[0]] = Quaternion(Vector3.BACK, deg_to_rad(6.0 * curl_sign)).normalized()
				bone_deltas[b_arr[1]] = Quaternion(Vector3.BACK, deg_to_rad(8.0 * curl_sign)).normalized()
				bone_deltas[b_arr[2]] = Quaternion(Vector3.BACK, deg_to_rad(5.0 * curl_sign)).normalized()


func _write_pose_to_avatar(
	loaded_vrm: VrmLoader.LoadedVrmAvatar,
	hips_pos_char: Vector3,
	bone_deltas: Dictionary
) -> void:
	if loaded_vrm == null or loaded_vrm.skeleton == null:
		return

	if loaded_vrm.root != null and is_instance_valid(loaded_vrm.root):
		loaded_vrm.root.scale = Vector3.ONE * _character_scale

	var skel := loaded_vrm.skeleton
	if loaded_vrm.bone_indices.has("hips"):
		var hips_idx: int = int(loaded_vrm.bone_indices["hips"])
		var pose_pos := _hips_parent_global_rest.affine_inverse() * hips_pos_char
		skel.set_bone_pose_position(hips_idx, pose_pos)

	for bone_name in bone_deltas.keys():
		if not loaded_vrm.bone_indices.has(bone_name):
			continue
		var idx: int = int(loaded_vrm.bone_indices[bone_name])
		var p_idx := skel.get_bone_parent(idx)
		var g_parent_rest: Quaternion = loaded_vrm.rest_global_rots[p_idx] if p_idx >= 0 else Quaternion.IDENTITY
		var l_rest: Quaternion = loaded_vrm.rest_local_rots[idx]
		var q_norm: Quaternion = (bone_deltas[bone_name] as Quaternion).normalized()
		if not _is_quat_finite(q_norm):
			q_norm = Quaternion.IDENTITY
		skel.set_bone_pose_rotation(idx, OscVmcCodec.normalized_rot_to_bone_pose(g_parent_rest, l_rest, q_norm))


static func _compute_canonical_palm_basis_from_points(
	side: String,
	wrist: Vector3,
	index_prox: Vector3,
	middle_prox: Vector3,
	pinky_prox: Vector3
) -> Variant:
	var wrist_to_mid := (middle_prox - wrist).normalized()
	var across := (index_prox - pinky_prox).normalized()
	if wrist_to_mid.length_squared() < 0.5 or across.length_squared() < 0.5:
		return null
	if side == "left":
		var col_x := wrist_to_mid
		var col_y := across.cross(col_x).normalized()
		if col_y.length_squared() < 0.5:
			return null
		var col_z := col_x.cross(col_y).normalized()
		return _basis_quat(col_x, col_y, col_z)
	else:
		var col_x := -wrist_to_mid
		var col_y := wrist_to_mid.cross(across).normalized()
		if col_y.length_squared() < 0.5:
			return null
		var col_z := col_x.cross(col_y).normalized()
		return _basis_quat(col_x, col_y, col_z)


static func _extract_four_finger_angles(side: String, d1: Vector3, d2: Vector3, d3: Vector3) -> Dictionary:
	var distal_sign := 1.0 if side == "left" else -1.0
	var curl_sign := -1.0 if side == "left" else 1.0
	var splay_sign := -1.0 if side == "left" else 1.0

	var axial_x := d1.x * distal_sign
	var raw_splay := clampf(atan2(d1.z, maxf(axial_x, 1e-4)), -MAX_SPLAY_RAD, MAX_SPLAY_RAD)
	var splay_weight := _smoothstep((axial_x - 0.15) / 0.45)
	var splay1 := raw_splay * splay_weight

	var un_splay := Quaternion(Vector3.UP, -splay1 * splay_sign).normalized()
	var u1 := un_splay * d1
	var u2 := un_splay * d2
	var u3 := un_splay * d3

	var curl1 := clampf(atan2(-u1.y, u1.x * distal_sign), MIN_PROX_CURL_RAD, MAX_PROX_CURL_RAD)
	var bend2 := clampf(_signed_curl_xy(u1, u2, curl_sign), MIN_INTER_CURL_RAD, MAX_FINGER_BEND_RAD)
	var bend3 := clampf(_signed_curl_xy(u2, u3, curl_sign), MIN_INTER_CURL_RAD, MAX_FINGER_BEND_RAD)
	return {"curl1": curl1, "splay1": splay1, "bend2": bend2, "bend3": bend3}


static func _signed_curl_xy(prev_v: Vector3, next_v: Vector3, curl_sign: float) -> float:
	var plen := sqrt(prev_v.x * prev_v.x + prev_v.y * prev_v.y)
	var nlen := sqrt(next_v.x * next_v.x + next_v.y * next_v.y)
	if plen < 1e-4 or nlen < 1e-4:
		return 0.0
	var cross_z := (prev_v.x * next_v.y - prev_v.y * next_v.x) * curl_sign
	var dot_xy := prev_v.x * next_v.x + prev_v.y * next_v.y
	return atan2(cross_z, dot_xy)


static func _decompose_swing_twist(q: Quaternion, axis: Vector3) -> Dictionary:
	var u := axis.normalized()
	if u.length_squared() < 0.5:
		return {"swing": q.normalized(), "twist": 0.0}
	var nq := q.normalized()
	var q_vec := Vector3(nq.x, nq.y, nq.z)
	var proj := u * q_vec.dot(u)
	var twist_len_sq := proj.x * proj.x + proj.y * proj.y + proj.z * proj.z + nq.w * nq.w
	if twist_len_sq < 1e-10:
		return {"swing": nq, "twist": 0.0}
	var inv := 1.0 / sqrt(twist_len_sq)
	var twist := Quaternion(proj.x * inv, proj.y * inv, proj.z * inv, nq.w * inv)
	if twist.w < 0.0:
		twist = -twist
	var swing := (nq * twist.inverse()).normalized()
	var signed_sin := Vector3(twist.x, twist.y, twist.z).dot(u)
	var angle := _wrap_angle_pi(2.0 * atan2(signed_sin, twist.w))
	return {"swing": swing, "twist": angle}


static func _quat_from_to(from_v: Vector3, to_v: Vector3) -> Quaternion:
	var f := from_v.normalized()
	var t := to_v.normalized()
	if f.length_squared() < 0.5 or t.length_squared() < 0.5:
		return Quaternion.IDENTITY
	var d := clampf(f.dot(t), -1.0, 1.0)
	if d > 1.0 - 1e-6:
		return Quaternion.IDENTITY
	if d < -1.0 + 1e-6:
		var ortho := f.cross(Vector3.RIGHT)
		if ortho.length_squared() < 1e-6:
			ortho = f.cross(Vector3.UP)
		return Quaternion(ortho.normalized(), PI).normalized()
	var c := f.cross(t)
	return Quaternion(c.x, c.y, c.z, 1.0 + d).normalized()


static func _clamp_quat_angle(q: Quaternion, max_rad: float) -> Quaternion:
	var nq := q.normalized()
	if nq.w < 0.0:
		nq = -nq
	var ang := nq.angle_to(Quaternion.IDENTITY)
	if ang <= max_rad or ang < 1e-5:
		return nq
	return Quaternion.IDENTITY.slerp(nq, clampf(max_rad / ang, 0.0, 1.0)).normalized()


static func _extract_hmd_horizontal_yaw(hmd_rot: Quaternion) -> float:
	var norm_rot := hmd_rot.normalized()
	var fwd := norm_rot * Vector3(0.0, 0.0, -1.0)
	var horiz_len := sqrt(fwd.x * fwd.x + fwd.z * fwd.z)
	if horiz_len > 0.15:
		return atan2(fwd.x, fwd.z)
	var up := norm_rot * Vector3.UP
	var alt := up if fwd.y < 0.0 else -up
	if alt.x * alt.x + alt.z * alt.z > 1e-4:
		return atan2(alt.x, alt.z)
	return PI


static func _wrap_angle_pi(rad: float) -> float:
	if not is_finite(rad):
		return 0.0
	return atan2(sin(rad), cos(rad))


static func _lerp_angle(a: float, b: float, t: float) -> float:
	var diff := _wrap_angle_pi(b - a)
	return _wrap_angle_pi(a + diff * clampf(t, 0.0, 1.0))


static func _smoothstep(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func _is_vec_finite(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


static func _is_quat_finite(q: Quaternion) -> bool:
	if not (is_finite(q.x) and is_finite(q.y) and is_finite(q.z) and is_finite(q.w)):
		return false
	return q.length_squared() > 1e-8


static func _is_usable_hmd(pos: Vector3, rot: Quaternion) -> bool:
	if not _is_vec_finite(pos) or not _is_quat_finite(rot):
		return false
	var nr := rot.normalized()
	if pos.length() < 0.02 and nr.angle_to(Quaternion.IDENTITY) < 1e-3:
		return false
	return true
