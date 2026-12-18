extends SceneTree

const VrmLoaderScript = preload("res://src/avatar/VrmLoader.gd")
const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")
const CharacterAnimatorScript = preload("res://src/avatar/CharacterAnimator.gd")

const SAMPLE_VRMS: Array[String] = [
	"E:/github/VRMLanServer/assets/VRM/霞月汐.vrm",
	"E:/github/VRMLanServer/assets/VRM/AliciaSolid.vrm",
	"E:/github/VRMLanServer/assets/VRM/Seed-san.vrm",
	"E:/github/VRMLanServer/assets/VRM/VRM1_Constraint_Twist_Sample.vrm",
]

const SAMPLE_VRMAS: Array[String] = [
	"E:/github/VRMLanServer/assets/VRMA/篮球-1174帧.vrma",
	"E:/github/VRMLanServer/assets/VRMA/舞蹈-478帧.vrma",
	"E:/github/VRMLanServer/assets/VRMA/なぜ謎ANSWER.vrma",
]

const REQUIRED_BONES: Array[String] = [
	"hips",
	"spine",
	"head",
	"leftUpperArm",
	"rightUpperArm",
	"leftUpperLeg",
	"rightUpperLeg",
]


var _started := false


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true
	for path in SAMPLE_VRMS:
		if not _test_vrm_sample(path, false):
			return true
		if not _test_vrm_sample(path, true):
			return true

	for vrma_path in SAMPLE_VRMAS:
		if not _inspect_vrma_sample(vrma_path):
			return true

	print("ALL VRM & VRMA SAMPLES VERIFIED")
	quit(0)
	return true


func _transform_in_root(root_node: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root_node:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _quat_angle_diff(a: Quaternion, b: Quaternion) -> float:
	var qb := -b if a.dot(b) < 0.0 else b
	return a.normalized().angle_to(qb.normalized())


func _verify_skin_binds(av: VrmLoaderScript.LoadedVrmAvatar, path: String) -> bool:
	var skel_in_root := _transform_in_root(av.root, av.skeleton)
	for mi in av.mesh_instances:
		if mi.skin == null or mi.skin.get_bind_count() == 0:
			continue
		var mesh_in_root := _transform_in_root(av.root, mi)
		var expected_mesh_to_skel := skel_in_root.affine_inverse() * mesh_in_root
		var expected_q := expected_mesh_to_skel.basis.orthonormalized().get_rotation_quaternion()
		var prod_by_bone: Dictionary = {}
		for i in range(mi.skin.get_bind_count()):
			var bn: StringName = mi.skin.get_bind_name(i)
			var bone_idx: int = av.skeleton.find_bone(bn) if bn != &"" else mi.skin.get_bind_bone(i)
			if bn != &"" and bone_idx < 0:
				_fail("unresolved skin bind name '%s' on %s in %s" % [str(bn), mi.name, path])
				return false
			if bone_idx < 0:
				continue
			var prod := av.skeleton.get_bone_global_rest(bone_idx) * mi.skin.get_bind_pose(i)
			prod_by_bone[str(av.skeleton.get_bone_name(bone_idx))] = prod
			var prod_q := prod.basis.orthonormalized().get_rotation_quaternion()
			if bn == &"Hips" or bn == &"Spine" or bn == &"Head":
				var ang_err := _quat_angle_diff(prod_q, expected_q)
				var pos_err := prod.origin.distance_to(expected_mesh_to_skel.origin)
				if ang_err > 0.05 or pos_err > 0.05:
					_fail("skin bind pose mismatch on %s (%s bone=%s): ang=%.3f rad pos=%.3f m" % [path.get_file(), mi.name, str(bn), ang_err, pos_err])
					return false
		# Limb segments modeled rigidly in T/A-pose must keep consistent g_rest * bind_pose along the chain.
		for pair in [
			["LeftUpperArm", "LeftLowerArm"],
			["LeftLowerArm", "LeftHand"],
			["RightUpperArm", "RightLowerArm"],
			["RightLowerArm", "RightHand"],
			["LeftUpperLeg", "LeftLowerLeg"],
			["RightUpperLeg", "RightLowerLeg"],
		]:
			var a_name: String = pair[0]
			var b_name: String = pair[1]
			if prod_by_bone.has(a_name) and prod_by_bone.has(b_name):
				var pa: Transform3D = prod_by_bone[a_name]
				var pb: Transform3D = prod_by_bone[b_name]
				var qa := pa.basis.orthonormalized().get_rotation_quaternion()
				var qb := pb.basis.orthonormalized().get_rotation_quaternion()
				var d_ang := _quat_angle_diff(qa, qb)
				var d_pos := pa.origin.distance_to(pb.origin)
				if d_ang > 0.05 or d_pos > 0.05:
					_fail("limb chain bind pose break on %s (%s %s vs %s): d_ang=%.3f d_pos=%.3f" % [path.get_file(), mi.name, a_name, b_name, d_ang, d_pos])
					return false
	return true


func _verify_vrm1_extras(av: VrmLoaderScript.LoadedVrmAvatar, path: String) -> bool:
	var shader_mat_count := 0
	for mi in av.mesh_instances:
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(s)
			if mat is ShaderMaterial:
				shader_mat_count += 1
	if shader_mat_count == 0:
		_fail("expected MToon ShaderMaterial on VRM 1.0 %s" % path.get_file())
		return false

	if path.get_file() == "VRM1_Constraint_Twist_Sample.vrm":
		var checked_skin_shade := false
		for mi in av.mesh_instances:
			if mi.mesh == null:
				continue
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.mesh.surface_get_material(s)
				if mat is ShaderMaterial and mat.resource_name == "Body_00_SKIN":
					var shade_col: Color = (mat as ShaderMaterial).get_shader_parameter("_ShadeColor")
					if shade_col.g <= 0.78 or shade_col.g >= 0.85:
						_fail("expected VRM 1.0 Body_00_SKIN _ShadeColor linear->sRGB g in (0.78, 0.85), got %.4f" % shade_col.g)
						return false
					checked_skin_shade = true
					break
			if checked_skin_shade:
				break
		if not checked_skin_shade:
			_fail("missing Body_00_SKIN ShaderMaterial on VRM1_Constraint_Twist_Sample.vrm")
			return false

	var applier := av.root.get_node_or_null("BoneNodeConstraintApplier")
	if applier != null:
		applier.call("_ready")
		var skel := av.skeleton
		skel.reset_bone_poses()
		var constraints: Array = applier.get("constraints")
		var rest_rots: Dictionary = {}
		for c in constraints:
			var t_bone: int = c.get("target_bone")
			if t_bone >= 0:
				rest_rots[t_bone] = skel.get_bone_rest(t_bone).basis.get_rotation_quaternion().normalized()
		applier.call("do_process")
		for c in constraints:
			var t_bone: int = c.get("target_bone")
			if t_bone < 0:
				continue
			var pose_q := skel.get_bone_pose_rotation(t_bone)
			var err := _quat_angle_diff(pose_q, rest_rots[t_bone])
			if err > 0.05:
				_fail("constraint shifted rest pose on %s bone %s by %.3f rad" % [path.get_file(), skel.get_bone_name(t_bone), err])
				return false

		# Apply walk pose and verify constraints remain finite & valid (plus robo/twist motion)
		var animator := CharacterAnimatorScript.new()
		var hips_idx: int = av.bone_indices["hips"]
		animator.update(av, skel.get_bone_rest(hips_idx).origin, 0.016, {"move_speed": 3.6, "is_grounded": true, "posture": "stand"})
		applier.call("do_process")
		for c in constraints:
			var t_bone: int = c.get("target_bone")
			if t_bone < 0:
				continue
			var q := skel.get_bone_pose_rotation(t_bone)
			if not q.is_finite() or absf(q.length() - 1.0) > 1e-3:
				_fail("invalid constrained quaternion on %s bone %s: %s" % [path.get_file(), skel.get_bone_name(t_bone), str(q)])
				return false

		if path.get_file() == "Seed-san.vrm":
			var robo_idx := skel.find_bone("robo_upper_arm.L")
			if robo_idx >= 0 and _quat_angle_diff(skel.get_bone_pose_rotation(robo_idx), rest_rots[robo_idx]) < 0.1:
				_fail("expected Seed-san robo_upper_arm.L to follow upper_arm.L")
				return false
		elif path.get_file() == "VRM1_Constraint_Twist_Sample.vrm":
			for check_name in ["J_Aim_L_UpperLeg", "J_Aim_L_Shoulder", "J_Roll_L_UpperArm"]:
				var b_idx := skel.find_bone(check_name)
				if b_idx < 0:
					_fail("missing constraint bone %s on %s" % [check_name, path.get_file()])
					return false
				var q_check := skel.get_bone_pose_rotation(b_idx)
				if not q_check.is_finite() or absf(q_check.length() - 1.0) > 1e-3:
					_fail("invalid twist/aim pose on %s" % check_name)
					return false
	return true


func _test_vrm_sample(path: String, is_local_player: bool) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_fail("failed to read VRM file: " + path)
		return false

	var res := VrmLoaderScript.load_vrm_from_bytes(bytes, path.get_file(), is_local_player)
	if not res.get("ok", false):
		_fail("load_vrm_from_bytes failed for %s: %s" % [path, str(res.get("error", ""))])
		return false

	var av: VrmLoaderScript.LoadedVrmAvatar = res["avatar"]
	get_root().add_child(av.root)
	av.skeleton.reset_bone_poses()
	var cleanup := func() -> void:
		if av.root.get_parent() != null:
			av.root.get_parent().remove_child(av.root)
		av.root.free()
	for req_bone in REQUIRED_BONES:
		if not av.bone_indices.has(req_bone):
			cleanup.call()
			_fail("missing required bone %s in %s" % [req_bone, path])
			return false

	if not av.expressions.has("aa") or not av.expressions.has("blink"):
		cleanup.call()
		_fail("missing aa or blink expression binds in %s (found=%s)" % [path, str(av.expressions.keys())])
		return false

	# Drive aa and blink and confirm blend shape property responds
	av.set_expression("aa", 0.8)
	av.set_expression("blink", 0.6)
	var aa_binds: Array = av.expressions["aa"]
	var aa_mesh: MeshInstance3D = aa_binds[0]["mesh"]
	var aa_prop: String = aa_binds[0]["prop_path"]
	var aa_val := float(aa_mesh.get(aa_prop))
	if absf(aa_val) < 0.1:
		cleanup.call()
		_fail("aa expression weight did not apply on %s (got %f)" % [path, aa_val])
		return false
	var blink_bind: Dictionary = av.expressions["blink"][0]
	if float(blink_bind["mesh"].get(blink_bind["prop_path"])) < 0.1:
		cleanup.call()
		_fail("blink expression weight did not apply on %s" % path)
		return false

	# A weight can change even if the importer discarded the other material surfaces.
	if path.get_file() == "AliciaSolid.vrm":
		var surfaces := {}
		for instance in av.mesh_instances:
			surfaces[str(instance.name)] = instance.mesh.get_surface_count()
		if surfaces.get("face") != 3 or surfaces.get("other") != 5:
			cleanup.call()
			_fail("missing shared morph surfaces in AliciaSolid: %s" % str(surfaces))
			return false

	# Verify Skeleton3D global pose matches global rest on load and updates live (no stale cache).
	var hips_idx: int = av.bone_indices["hips"]
	var hips_g_rest_q := av.skeleton.get_bone_global_rest(hips_idx).basis.orthonormalized().get_rotation_quaternion()
	var hips_g_pose_q := av.skeleton.get_bone_global_pose(hips_idx).basis.orthonormalized().get_rotation_quaternion()
	if _quat_angle_diff(hips_g_pose_q, hips_g_rest_q) > 0.02:
		cleanup.call()
		_fail("stale global_pose on Hips after load for %s (diff=%.3f rad)" % [path.get_file(), _quat_angle_diff(hips_g_pose_q, hips_g_rest_q)])
		return false
	var hips_rest_q := av.skeleton.get_bone_rest(hips_idx).basis.get_rotation_quaternion()
	av.skeleton.set_bone_pose_rotation(hips_idx, (hips_rest_q * Quaternion(Vector3.UP, 0.5)).normalized())
	var hips_rotated_q := av.skeleton.get_bone_global_pose(hips_idx).basis.orthonormalized().get_rotation_quaternion()
	var delta_ang := _quat_angle_diff(hips_rotated_q, hips_g_rest_q)
	av.skeleton.set_bone_pose_rotation(hips_idx, hips_rest_q)
	if absf(delta_ang - 0.5) > 0.05:
		cleanup.call()
		_fail("Skeleton3D global_pose did not update live on %s (got %.3f rad, expected 0.5)" % [path.get_file(), delta_ang])
		return false

	# Test normalized VMC pose write & readback on LeftUpperArm
	var arm_idx: int = av.bone_indices["leftUpperArm"]
	var arm_parent: int = av.skeleton.get_bone_parent(arm_idx)
	var g_parent := av.rest_global_rots[arm_parent] if arm_parent >= 0 else Quaternion.IDENTITY
	var l_rest := av.rest_local_rots[arm_idx]
	var vmc_arm_down := Quaternion(0.0, 0.0, 0.574, 0.819).normalized()
	var q_norm := OscVmcCodecScript.vmc_to_vrm1_rotation(vmc_arm_down)
	var q_pose := OscVmcCodecScript.normalized_rot_to_bone_pose(g_parent, l_rest, q_norm)
	av.skeleton.set_bone_pose_rotation(arm_idx, q_pose)
	var q_readback := OscVmcCodecScript.bone_pose_to_normalized_rot(
		g_parent,
		l_rest,
		av.skeleton.get_bone_pose_rotation(arm_idx)
	)
	if q_readback.dot(q_norm) < 0.0:
		q_readback = -q_readback
	if q_readback.angle_to(q_norm) > 1e-4:
		cleanup.call()
		_fail("VMC bone pose roundtrip error on %s" % path)
		return false

	if not _verify_skin_binds(av, path):
		cleanup.call()
		return false

	if not av.is_vrm0 and not is_local_player:
		if not _verify_vrm1_extras(av, path):
			cleanup.call()
			return false

	var l_arm_x := av.skeleton.get_bone_global_rest(av.bone_indices["leftUpperArm"]).origin.x
	var r_arm_x := av.skeleton.get_bone_global_rest(av.bone_indices["rightUpperArm"]).origin.x
	var nose_z := av.skeleton.get_bone_global_rest(av.bone_indices["head"]).origin.z
	var spring_cls := av.secondary_node.get_class() if av.secondary_node != null else "none"
	print(
		"VRM OK: %s (local=%s) | vrm0=%s | faces_plus_z=%s | l_arm_x=%.3f r_arm_x=%.3f head_z=%.3f | bones=%d/%d | eye_h=%.2f head_h=%.2f | exprs=%d | meshes=%d | secondary=%s"
		% [
			path.get_file(),
			str(is_local_player),
			str(av.is_vrm0),
			str(av.faces_plus_z),
			l_arm_x,
			r_arm_x,
			nose_z,
			av.bone_indices.size(),
			OscVmcCodecScript.VRM_TO_GODOT_BONE.size(),
			av.rest_eye_height,
			av.head_height,
			av.expressions.size(),
			av.mesh_instances.size(),
			spring_cls,
		]
	)
	cleanup.call()
	return true


func _inspect_vrma_sample(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_fail("failed to read VRMA file: " + path)
		return false
	var info := VrmLoaderScript.inspect_vrma_from_bytes(bytes)
	if not info.get("ok", false):
		_fail("inspect_vrma_from_bytes failed for %s: %s" % [path, str(info.get("error", ""))])
		return false
	print(
		"VRMA OK: %s | spec=%s | human_bones=%d | expr_presets=%d | anims=%s | dur=%.2fs | tracks=%d"
		% [
			path.get_file(),
			str(info["spec_version"]),
			int(info["human_bone_count"]),
			int(info["expression_preset_count"]),
			str(info["animation_names"]),
			float(info["max_duration"]),
			int(info["max_tracks"]),
		]
	)
	return true
