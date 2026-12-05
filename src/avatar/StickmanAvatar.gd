class_name StickmanAvatar
extends RefCounted

const VrmLoader = preload("res://src/avatar/VrmLoader.gd")

# Exact 22-bone right-handed VRM 1.0 humanoid hierarchy and rest offsets matching
# desktop frontend/src/vrm/StickmanAvatar.ts (+Y up, +Z forward, +X character left).
const STICKMAN_BONE_DEFS: Array[Dictionary] = [
	{"name": "hips", "parent": "", "offset": Vector3(0.0, 0.92, 0.0)},
	{"name": "spine", "parent": "hips", "offset": Vector3(0.0, 0.11, 0.0)},
	{"name": "chest", "parent": "spine", "offset": Vector3(0.0, 0.14, 0.0)},
	{"name": "upperChest", "parent": "chest", "offset": Vector3(0.0, 0.13, 0.0)},
	{"name": "neck", "parent": "upperChest", "offset": Vector3(0.0, 0.12, 0.0)},
	{"name": "head", "parent": "neck", "offset": Vector3(0.0, 0.12, 0.0)},
	# Left arm (+X)
	{"name": "leftShoulder", "parent": "upperChest", "offset": Vector3(0.06, 0.08, 0.0)},
	{"name": "leftUpperArm", "parent": "leftShoulder", "offset": Vector3(0.11, 0.0, 0.0)},
	{"name": "leftLowerArm", "parent": "leftUpperArm", "offset": Vector3(0.25, 0.0, 0.0)},
	{"name": "leftHand", "parent": "leftLowerArm", "offset": Vector3(0.23, 0.0, 0.0)},
	# Right arm (-X)
	{"name": "rightShoulder", "parent": "upperChest", "offset": Vector3(-0.06, 0.08, 0.0)},
	{"name": "rightUpperArm", "parent": "rightShoulder", "offset": Vector3(-0.11, 0.0, 0.0)},
	{"name": "rightLowerArm", "parent": "rightUpperArm", "offset": Vector3(-0.25, 0.0, 0.0)},
	{"name": "rightHand", "parent": "rightLowerArm", "offset": Vector3(-0.23, 0.0, 0.0)},
	# Left leg (+X, -Y)
	{"name": "leftUpperLeg", "parent": "hips", "offset": Vector3(0.10, -0.04, 0.0)},
	{"name": "leftLowerLeg", "parent": "leftUpperLeg", "offset": Vector3(0.0, -0.43, 0.0)},
	{"name": "leftFoot", "parent": "leftLowerLeg", "offset": Vector3(0.0, -0.42, 0.0)},
	{"name": "leftToes", "parent": "leftFoot", "offset": Vector3(0.0, -0.03, 0.12)},
	# Right leg (-X, -Y)
	{"name": "rightUpperLeg", "parent": "hips", "offset": Vector3(-0.10, -0.04, 0.0)},
	{"name": "rightLowerLeg", "parent": "rightUpperLeg", "offset": Vector3(0.0, -0.43, 0.0)},
	{"name": "rightFoot", "parent": "rightLowerLeg", "offset": Vector3(0.0, -0.42, 0.0)},
	{"name": "rightToes", "parent": "rightFoot", "offset": Vector3(0.0, -0.03, 0.12)},
]


static func _make_stickman_material(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 0.25
	mat.roughness = 0.4
	mat.metallic = 0.05
	return mat


static func _quat_from_up_to(dir: Vector3) -> Quaternion:
	var n := dir.normalized()
	var dot := Vector3.UP.dot(n)
	if dot > 0.9999:
		return Quaternion.IDENTITY
	if dot < -0.9999:
		return Quaternion(Vector3.RIGHT, PI)
	return Quaternion(Vector3.UP, n).normalized()


static func build_stickman_avatar(is_local_player: bool = false) -> VrmLoader.LoadedVrmAvatar:
	var avatar := VrmLoader.LoadedVrmAvatar.new()
	avatar.spec_version = "1.0"
	avatar.is_vrm0 = false
	avatar.faces_plus_z = true
	avatar.rest_eye_height = 1.54
	avatar.head_height = 1.80

	var root := Node3D.new()
	root.name = "StickmanVrmRoot"
	avatar.root = root

	var joint_mat := _make_stickman_material(Color("#38c7f5"))
	var bone_mat := _make_stickman_material(Color("#f2f5fa"))
	var base_mat := _make_stickman_material(Color("#2ed985"))
	var arrow_mat := _make_stickman_material(Color("#ff9429"))

	# Ground base capsule + forward (+Z) orientation indicator matching StickmanAvatar.ts
	var base_marker := MeshInstance3D.new()
	base_marker.name = "StickmanBase"
	var base_cap := CapsuleMesh.new()
	base_cap.radius = 0.055
	base_cap.height = 0.14
	base_marker.mesh = base_cap
	base_marker.material_override = base_mat
	base_marker.position = Vector3(0.0, 0.07, 0.0)
	base_marker.layers = VrmLoader.LAYER_WORLD
	root.add_child(base_marker)
	avatar.mesh_instances.append(base_marker)

	var fwd_arrow := MeshInstance3D.new()
	fwd_arrow.name = "StickmanForward"
	var arrow_box := BoxMesh.new()
	arrow_box.size = Vector3(0.024, 0.024, 0.16)
	fwd_arrow.mesh = arrow_box
	fwd_arrow.material_override = arrow_mat
	fwd_arrow.position = Vector3(0.0, 0.08, 0.11)
	fwd_arrow.layers = VrmLoader.LAYER_WORLD
	root.add_child(fwd_arrow)
	avatar.mesh_instances.append(fwd_arrow)

	var skel := Skeleton3D.new()
	skel.name = "StickmanSkeleton"
	root.add_child(skel)
	avatar.skeleton = skel

	var joint_sphere := SphereMesh.new()
	joint_sphere.radius = 0.026
	joint_sphere.height = 0.052
	joint_sphere.radial_segments = 14
	joint_sphere.rings = 10

	var attachments: Dictionary = {} # bone_name -> BoneAttachment3D

	for i in range(STICKMAN_BONE_DEFS.size()):
		var def: Dictionary = STICKMAN_BONE_DEFS[i]
		var bname: String = str(def["name"])
		var pname: String = str(def["parent"])
		var offset: Vector3 = def["offset"]

		skel.add_bone(bname)
		if not pname.is_empty() and avatar.bone_indices.has(pname):
			skel.set_bone_parent(i, int(avatar.bone_indices[pname]))
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, offset))
		skel.set_bone_pose_position(i, offset)
		skel.set_bone_pose_rotation(i, Quaternion.IDENTITY)

		avatar.bone_indices[bname] = i
		avatar.rest_local_rots.append(Quaternion.IDENTITY)
		avatar.rest_global_rots.append(Quaternion.IDENTITY)

		var ba := BoneAttachment3D.new()
		ba.name = "Attach_" + bname
		ba.bone_name = bname
		ba.bone_idx = i
		skel.add_child(ba)
		attachments[bname] = ba

		var is_head := (bname == "head")
		var joint_mesh := MeshInstance3D.new()
		joint_mesh.name = "StickmanJoint_" + bname
		joint_mesh.mesh = joint_sphere
		joint_mesh.material_override = joint_mat
		if is_head:
			joint_mesh.set_meta("third_person_only", true)
			joint_mesh.layers = VrmLoader.LAYER_THIRD_PERSON if is_local_player else VrmLoader.LAYER_WORLD
		else:
			joint_mesh.layers = VrmLoader.LAYER_WORLD
		ba.add_child(joint_mesh)
		avatar.mesh_instances.append(joint_mesh)

		if not pname.is_empty() and attachments.has(pname):
			var seg_len := offset.length()
			if seg_len > 1e-4:
				var seg_mesh := MeshInstance3D.new()
				seg_mesh.name = "StickmanSeg_%s_%s" % [pname, bname]
				var seg_box := BoxMesh.new()
				seg_box.size = Vector3(0.018, seg_len, 0.018)
				seg_mesh.mesh = seg_box
				seg_mesh.material_override = bone_mat
				seg_mesh.position = offset * 0.5
				seg_mesh.quaternion = _quat_from_up_to(offset)
				if is_head:
					seg_mesh.set_meta("third_person_only", true)
					seg_mesh.layers = VrmLoader.LAYER_THIRD_PERSON if is_local_player else VrmLoader.LAYER_WORLD
				else:
					seg_mesh.layers = VrmLoader.LAYER_WORLD
				(attachments[pname] as BoneAttachment3D).add_child(seg_mesh)
				avatar.mesh_instances.append(seg_mesh)

	return avatar
