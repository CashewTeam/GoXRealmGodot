extends SceneTree

const VrmLoaderScript = preload("res://src/avatar/VrmLoader.gd")
const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")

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


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _init() -> void:
	for path in SAMPLE_VRMS:
		if not _test_vrm_sample(path):
			return

	for vrma_path in SAMPLE_VRMAS:
		if not _inspect_vrma_sample(vrma_path):
			return

	print("ALL VRM & VRMA SAMPLES VERIFIED")
	quit(0)


func _test_vrm_sample(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_fail("failed to read VRM file: " + path)
		return false

	var res := VrmLoaderScript.load_vrm_from_bytes(bytes, path.get_file(), false)
	if not res.get("ok", false):
		_fail("load_vrm_from_bytes failed for %s: %s" % [path, str(res.get("error", ""))])
		return false

	var av: VrmLoaderScript.LoadedVrmAvatar = res["avatar"]
	for req_bone in REQUIRED_BONES:
		if not av.bone_indices.has(req_bone):
			av.root.free()
			_fail("missing required bone %s in %s" % [req_bone, path])
			return false

	if not av.expressions.has("aa") or not av.expressions.has("blink"):
		av.root.free()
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
		av.root.free()
		_fail("aa expression weight did not apply on %s (got %f)" % [path, aa_val])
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
		av.root.free()
		_fail("VMC bone pose roundtrip error on %s" % path)
		return false

	var l_arm_x := av.skeleton.get_bone_global_rest(av.bone_indices["leftUpperArm"]).origin.x
	var r_arm_x := av.skeleton.get_bone_global_rest(av.bone_indices["rightUpperArm"]).origin.x
	var nose_z := av.skeleton.get_bone_global_rest(av.bone_indices["head"]).origin.z
	var spring_cls := av.secondary_node.get_class() if av.secondary_node != null else "none"
	print(
		"VRM OK: %s | vrm0=%s | faces_plus_z=%s | l_arm_x=%.3f r_arm_x=%.3f head_z=%.3f | bones=%d/%d | eye_h=%.2f head_h=%.2f | exprs=%d | meshes=%d | secondary=%s"
		% [
			path.get_file(),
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
	av.root.free()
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
