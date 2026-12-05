## Constrains a target bone or node, by reading a source a bone or node.
@tool
@icon("icons/bone_node_constraint.svg")
class_name BoneNodeConstraint
extends Resource

enum ConstraintType {
	NONE = 0,
	AIM = 1,
	ROLL = 2,
	ROTATION = 3,
}

enum AimRollAxis {
	NONE = 0,
	POSITIVE_X = 1,
	POSITIVE_Y = 2,
	POSITIVE_Z = 3,
	NEGATIVE_X = 4,
	NEGATIVE_Y = 5,
	NEGATIVE_Z = 6,
}

@export_group("Parameters")
@export var constraint_type: ConstraintType
@export var aim_or_roll_axis: AimRollAxis
@export var weight: float = 1.0

@export_group("Source")
@export var source_node_path: NodePath
@export var source_bone_name: StringName = &"":
	set(value):
		source_bone_name = value
		var source_skel := source_node as Skeleton3D
		if source_skel != null:
			source_bone = source_skel.find_bone(source_bone_name)

@export var source_rest_transform: Transform3D
@export var source_pose_diff: Basis = Basis.IDENTITY

@export_group("Target")
@export var target_node_path: NodePath
@export var target_bone_name: StringName = &"":
	set(value):
		target_bone_name = value
		var target_skel := target_node as Skeleton3D
		if target_skel != null:
			target_bone = target_skel.find_bone(target_bone_name)

@export var target_rest_rotation: Quaternion
@export var target_rest_origin: Vector3
@export var target_pose_diff: Basis = Basis.IDENTITY

# Compatibility options (for loading old scenes)
var source_bone_index: int = -1
var target_bone_index: int = -1

var target_rest_transform: Transform3D:
	set(value):
		target_rest_rotation = value.basis.get_rotation_quaternion()
		target_rest_origin = value.origin

# Used during import/export and runtime, but can't be saved, instead a NodePath is saved.
var source_node: Node3D
var target_node: Node3D
# Used during the import/export process, but not exposed or saved.
var source_node_index: int = -1
var source_bone: int = -1
var target_bone: int = -1

var same_skeleton: bool


func set_node_references_from_paths(applier: Node) -> void:
	source_node = applier.get_node(source_node_path) as Node3D
	target_node = applier.get_node(target_node_path) as Node3D
	var source_skel := source_node as Skeleton3D
	source_bone = -1
	if source_skel != null:
		if source_bone_index != -1 and source_bone_name == &"":
			source_bone_name = source_skel.get_bone_name(source_bone_index)
		if source_bone_name != &"":
			source_bone = source_skel.find_bone(source_bone_name)
		if source_bone != -1 and source_pose_diff.is_equal_approx(Basis.IDENTITY) and source_skel.has_meta("vrm_pose_diffs"):
			var pose_diffs: Array = source_skel.get_meta("vrm_pose_diffs")
			if source_bone < pose_diffs.size():
				source_pose_diff = pose_diffs[source_bone]
	var target_skel := target_node as Skeleton3D
	target_bone = -1
	if target_skel != null:
		if target_bone_index != -1 and target_bone_name == &"":
			target_bone_name = target_skel.get_bone_name(target_bone_index)
		if target_bone_name != &"":
			target_bone = target_skel.find_bone(target_bone_name)
		if target_bone != -1 and target_pose_diff.is_equal_approx(Basis.IDENTITY) and target_skel.has_meta("vrm_pose_diffs"):
			var pose_diffs: Array = target_skel.get_meta("vrm_pose_diffs")
			if target_bone < pose_diffs.size():
				target_pose_diff = pose_diffs[target_bone]

	same_skeleton = target_bone != -1 and source_bone != -1 and target_node == source_node


func set_node_paths_from_references(applier: Node) -> void:
	source_node_path = applier.get_path_to(source_node)
	target_node_path = applier.get_path_to(target_node)


func evaluate() -> void:
	if constraint_type == ConstraintType.AIM:
		evaluate_aim()
	elif constraint_type == ConstraintType.ROLL:
		evaluate_roll()
	elif constraint_type == ConstraintType.ROTATION:
		evaluate_rotation()


func _get_aim_roll_axis_vector() -> Vector3:
	match aim_or_roll_axis:
		AimRollAxis.POSITIVE_X:
			return Vector3.RIGHT
		AimRollAxis.POSITIVE_Y:
			return Vector3.UP
		AimRollAxis.POSITIVE_Z:
			return Vector3.BACK
		AimRollAxis.NEGATIVE_X:
			return Vector3.LEFT
		AimRollAxis.NEGATIVE_Y:
			return Vector3.DOWN
		AimRollAxis.NEGATIVE_Z:
			return Vector3.FORWARD
	return Vector3.ZERO


static func _shortest_arc(from_dir: Vector3, to_dir: Vector3) -> Quaternion:
	var f := from_dir.normalized()
	var t := to_dir.normalized()
	var dot := clampf(f.dot(t), -1.0, 1.0)
	if dot < -0.9999:
		var ortho := Vector3.RIGHT if absf(f.x) < 0.9 else Vector3.UP
		var perp := f.cross(ortho).normalized()
		return Quaternion(perp, PI)
	if dot > 0.999999:
		return Quaternion.IDENTITY
	return Quaternion(f, t).normalized()


func evaluate_aim() -> void:
	if source_node == null or target_node == null:
		return
	var axis_orig := _get_aim_roll_axis_vector()
	if axis_orig.is_zero_approx():
		push_error("BoneNodeConstraint: Aim axis not set! Must be a valid value.")
		return
	var aim_axis_local := (target_pose_diff * axis_orig).normalized()
	if aim_axis_local.length_squared() < 1e-8:
		return

	var w := clampf(weight, 0.0, 1.0)
	if target_bone != -1:
		var skel := target_node as Skeleton3D
		if skel == null or target_bone < 0 or target_bone >= skel.get_bone_count():
			return
		var target_rest := skel.get_bone_rest(target_bone)
		var parent_idx := skel.get_bone_parent(target_bone)
		var parent_global := skel.get_bone_global_pose(parent_idx) if parent_idx >= 0 else Transform3D.IDENTITY
		if not same_skeleton and skel.is_inside_tree():
			parent_global = skel.global_transform * parent_global
		var src_in_parent := (parent_global.affine_inverse() * _get_source_global_transform()).origin
		var dst_in_parent := skel.get_bone_pose_position(target_bone)
		var rest_dir := target_rest.basis.orthonormalized() * aim_axis_local
		var aim_vec := src_in_parent - dst_in_parent
		if aim_vec.length_squared() < 1e-10 or rest_dir.length_squared() < 1e-10:
			return
		var arc := _shortest_arc(rest_dir, aim_vec)
		var weighted_arc := Quaternion.IDENTITY.slerp(arc, w).normalized()
		skel.set_bone_pose_rotation(target_bone, (weighted_arc * target_rest.basis.get_rotation_quaternion()).normalized())
		return

	var parent_node := target_node.get_parent() as Node3D
	var parent_global := parent_node.global_transform if parent_node != null else Transform3D.IDENTITY
	var src_in_parent := (parent_global.affine_inverse() * _get_source_global_transform()).origin
	var dst_in_parent := target_node.position
	var rest_rot := target_rest_rotation.normalized()
	var rest_dir := Basis(rest_rot) * aim_axis_local
	var aim_vec := src_in_parent - dst_in_parent
	if aim_vec.length_squared() < 1e-10 or rest_dir.length_squared() < 1e-10:
		return
	var arc := _shortest_arc(rest_dir, aim_vec)
	var weighted_arc := Quaternion.IDENTITY.slerp(arc, w).normalized()
	target_node.quaternion = (weighted_arc * rest_rot).normalized()


func evaluate_roll() -> void:
	if source_node == null or target_node == null:
		return
	if aim_or_roll_axis < AimRollAxis.POSITIVE_X or aim_or_roll_axis > AimRollAxis.POSITIVE_Z:
		push_error("BoneNodeConstraint: Roll axis not set! Must be positive X, Y, or Z.")
		return
	var axis_orig := _get_aim_roll_axis_vector()
	var q_src_godot := _get_posed_source_transform().basis.get_rotation_quaternion().normalized()
	var src_diff_q := source_pose_diff.orthonormalized().get_rotation_quaternion().normalized()
	var q_src_orig := (src_diff_q.inverse() * q_src_godot * src_diff_q).normalized()
	var proj := Vector3(q_src_orig.x, q_src_orig.y, q_src_orig.z).project(axis_orig)
	var twist := Quaternion(proj.x, proj.y, proj.z, q_src_orig.w)
	twist = twist.normalized() if twist.length_squared() > 1e-10 else Quaternion.IDENTITY
	if twist.w < 0.0:
		twist = -twist
	var q_w := Quaternion.IDENTITY.slerp(twist, clampf(weight, 0.0, 1.0)).normalized()
	var dst_diff_q := target_pose_diff.orthonormalized().get_rotation_quaternion().normalized()
	var q_dst_godot := (dst_diff_q * q_w * dst_diff_q.inverse()).normalized()
	if target_bone == -1:
		target_node.quaternion = (target_rest_rotation * q_dst_godot).normalized()
		return
	var skel := target_node as Skeleton3D
	if skel != null and target_bone >= 0 and target_bone < skel.get_bone_count():
		skel.set_bone_pose_rotation(target_bone, (target_rest_rotation * q_dst_godot).normalized())


func evaluate_rotation() -> void:
	if source_node == null or target_node == null:
		return
	var q_src_godot := _get_posed_source_transform().basis.get_rotation_quaternion().normalized()
	var src_diff_q := source_pose_diff.orthonormalized().get_rotation_quaternion().normalized()
	var q_src_orig := (src_diff_q.inverse() * q_src_godot * src_diff_q).normalized()
	if q_src_orig.w < 0.0:
		q_src_orig = -q_src_orig
	var q_w := Quaternion.IDENTITY.slerp(q_src_orig, clampf(weight, 0.0, 1.0)).normalized()
	var dst_diff_q := target_pose_diff.orthonormalized().get_rotation_quaternion().normalized()
	var q_dst_godot := (dst_diff_q * q_w * dst_diff_q.inverse()).normalized()
	if target_bone == -1:
		target_node.quaternion = (target_rest_rotation * q_dst_godot).normalized()
		return
	var skel := target_node as Skeleton3D
	if skel != null and target_bone >= 0 and target_bone < skel.get_bone_count():
		skel.set_bone_pose_rotation(target_bone, (target_rest_rotation * q_dst_godot).normalized())


static func from_dictionary(dict: Dictionary):  # -> BoneNodeConstraint:
	var ret := new()
	if not dict.has("constraint"):
		return ret
	var constraint_dict: Dictionary = dict["constraint"]
	if constraint_dict.is_empty():
		return ret
	# Set up the constraint type.
	var constraint_type_string: String = constraint_dict.keys()[0]
	if constraint_type_string == "aim":
		ret.constraint_type = ConstraintType.AIM
	elif constraint_type_string == "roll":
		ret.constraint_type = ConstraintType.ROLL
	elif constraint_type_string == "rotation":
		ret.constraint_type = ConstraintType.ROTATION
	else:
		push_error("BoneNodeConstraint: Unknown constraint type: " + constraint_type_string)
	# Set up weight and source node index.
	var constraint_parameters: Dictionary = constraint_dict[constraint_type_string]
	ret.weight = float(constraint_parameters.get("weight", constraint_dict.get("weight", 1.0)))
	ret.source_node_index = constraint_parameters["source"]
	assert(ret.source_node_index >= 0)
	# Set up the aim or roll axis.
	if ret.constraint_type == ConstraintType.AIM:
		var aim_axis: String = constraint_parameters.get("aimAxis", "")
		ret.aim_or_roll_axis = _from_dictionary_get_aim_axis_from_string(aim_axis)
	elif ret.constraint_type == ConstraintType.ROLL:
		var roll_axis: String = constraint_parameters.get("rollAxis", "")
		ret.aim_or_roll_axis = _from_dictionary_get_roll_axis_from_string(roll_axis)
	return ret


func to_dictionary() -> Dictionary:
	var type_key: String = ""
	if constraint_type == ConstraintType.AIM:
		type_key = "aim"
	elif constraint_type == ConstraintType.ROLL:
		type_key = "roll"
	elif constraint_type == ConstraintType.ROTATION:
		type_key = "rotation"
	var parameters: Dictionary = {"source": source_node_index}
	if constraint_type == ConstraintType.AIM:
		parameters["aimAxis"] = _to_dictionary_get_string_from_aim_axis()
	elif constraint_type == ConstraintType.ROLL:
		parameters["rollAxis"] = _to_dictionary_get_string_from_roll_axis()
	if weight != 1.0:
		parameters["weight"] = weight
	var constraint: Dictionary = {}
	constraint[type_key] = parameters
	return {"specVersion": "1.0", "constraint": constraint}


func _get_posed_source_transform() -> Transform3D:
	if source_bone == -1:
		return source_rest_transform.affine_inverse() * source_node.transform
	var skeleton: Skeleton3D = source_node as Skeleton3D
	var rest_inverse: Transform3D = skeleton.get_bone_rest(source_bone).affine_inverse()
	return rest_inverse * skeleton.get_bone_pose(source_bone)


func _get_source_global_transform() -> Transform3D:
	if source_bone == -1:
		return source_node.global_transform
	var skeleton: Skeleton3D = source_node as Skeleton3D
	var ret := skeleton.get_bone_global_pose(source_bone)
	if not same_skeleton and skeleton.is_inside_tree():
		return skeleton.global_transform * ret
	return ret


func _get_target_global_transform() -> Transform3D:
	if target_bone == -1:
		return target_node.global_transform
	var skeleton: Skeleton3D = target_node as Skeleton3D
	var ret := skeleton.get_bone_global_pose(target_bone)
	if not same_skeleton and skeleton.is_inside_tree():
		return skeleton.global_transform * ret
	return ret


func _get_target_global_rest() -> Transform3D:
	if target_bone == -1:
		var parent_global: Transform3D = target_node.get_parent().global_transform
		return parent_global * Transform3D(Basis(target_rest_rotation), target_rest_origin)
	var skeleton: Skeleton3D = target_node as Skeleton3D
	var ret := skeleton.get_bone_global_rest(target_bone)
	if not same_skeleton:
		return skeleton.global_transform * ret
	return ret


func _set_weighted_posed_target_rotation(rotation_quat: Quaternion) -> void:
	#print("A!")
	if weight != 1.0:
		rotation_quat = Quaternion.IDENTITY.slerp(rotation_quat, weight)
	if target_bone == -1:
		var rest_quat: Quaternion = target_rest_rotation
		target_node.quaternion = rest_quat * rotation_quat
		return
	var skeleton: Skeleton3D = target_node as Skeleton3D
	var rest_quat: Quaternion = target_rest_rotation
	#if source_bone_name == &"LeftArm":
	#	print(rest_quat * rotation_quat)
	skeleton.set_bone_pose_rotation(target_bone, rest_quat * rotation_quat)


func _set_weighted_global_target_rotation(rotation_quat: Quaternion) -> void:
	if weight != 1.0:
		rotation_quat = Quaternion.IDENTITY.slerp(rotation_quat, weight)
	if target_bone == -1:
		var target_global_transform: Transform3D = target_node.global_transform
		var scale_basis: Basis = Basis.from_scale(target_global_transform.basis.get_scale())
		target_global_transform.basis = Basis(rotation_quat) * scale_basis
		target_node.global_transform = target_global_transform
		return
	var skeleton: Skeleton3D = target_node as Skeleton3D
	#rotation_quat = Quaternion(_get_target_global_rest().basis).inverse() * rotation_quat
	var parent_global_quat = skeleton.get_bone_global_pose(skeleton.get_bone_parent(target_bone)).basis.get_rotation_quaternion()
	rotation_quat = target_rest_rotation * parent_global_quat.inverse() * rotation_quat
	skeleton.set_bone_pose_rotation(target_bone, rotation_quat)


func _aim_get_rest_direction(rest_basis: Basis) -> Vector3:
	match aim_or_roll_axis:
		AimRollAxis.POSITIVE_X:
			return rest_basis.x
		AimRollAxis.POSITIVE_Y:
			return rest_basis.y
		AimRollAxis.POSITIVE_Z:
			return rest_basis.z
		AimRollAxis.NEGATIVE_X:
			return -rest_basis.x
		AimRollAxis.NEGATIVE_Y:
			return -rest_basis.y
		AimRollAxis.NEGATIVE_Z:
			return -rest_basis.z
	push_error("BoneNodeConstraint: Aim axis not set! Must be a valid value.")
	return Vector3.ZERO


static func _from_dictionary_get_aim_axis_from_string(aim_axis: String) -> AimRollAxis:
	match aim_axis:
		"PositiveX":
			return AimRollAxis.POSITIVE_X
		"PositiveY":
			return AimRollAxis.POSITIVE_Y
		"PositiveZ":
			return AimRollAxis.POSITIVE_Z
		"NegativeX":
			return AimRollAxis.NEGATIVE_X
		"NegativeY":
			return AimRollAxis.NEGATIVE_Y
		"NegativeZ":
			return AimRollAxis.NEGATIVE_Z
	push_error("BoneNodeConstraint: Unknown aim axis: " + aim_axis)
	return AimRollAxis.NONE


static func _from_dictionary_get_roll_axis_from_string(roll_axis: String) -> AimRollAxis:
	match roll_axis:
		"X":
			return AimRollAxis.POSITIVE_X
		"Y":
			return AimRollAxis.POSITIVE_Y
		"Z":
			return AimRollAxis.POSITIVE_Z
	push_error("BoneNodeConstraint: Unknown roll axis: " + roll_axis)
	return AimRollAxis.NONE


func _to_dictionary_get_string_from_aim_axis() -> String:
	match aim_or_roll_axis:
		AimRollAxis.POSITIVE_X:
			return "PositiveX"
		AimRollAxis.POSITIVE_Y:
			return "PositiveY"
		AimRollAxis.POSITIVE_Z:
			return "PositiveZ"
		AimRollAxis.NEGATIVE_X:
			return "NegativeX"
		AimRollAxis.NEGATIVE_Y:
			return "NegativeY"
		AimRollAxis.NEGATIVE_Z:
			return "NegativeZ"
	push_error("BoneNodeConstraint: Invalid aim axis: " + str(aim_or_roll_axis))
	return ""


func _to_dictionary_get_string_from_roll_axis() -> String:
	match aim_or_roll_axis:
		AimRollAxis.POSITIVE_X:
			return "X"
		AimRollAxis.POSITIVE_Y:
			return "Y"
		AimRollAxis.POSITIVE_Z:
			return "Z"
	push_error("BoneNodeConstraint: Invalid roll axis: " + str(aim_or_roll_axis))
	return ""
