extends SceneTree

const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _assert_near(a: float, b: float, eps: float, msg: String) -> bool:
	if absf(a - b) > eps:
		_fail("%s (got=%f expected=%f)" % [msg, a, b])
		return false
	return true


func _assert_quat_near(a: Quaternion, b: Quaternion, eps: float, msg: String) -> bool:
	return (
		_assert_near(a.x, b.x, eps, msg + ".x")
		and _assert_near(a.y, b.y, eps, msg + ".y")
		and _assert_near(a.z, b.z, eps, msg + ".z")
		and _assert_near(a.w, b.w, eps, msg + ".w")
	)


func _init() -> void:
	if not _test_binary_frames():
		return
	if not _test_osc_bundle_roundtrip():
		return
	if not _test_case_insensitive_blends():
		return
	if not _test_coordinate_conversions():
		return
	if not _test_skeleton_rest_roundtrip():
		return
	print("ALL OscVmcCodec TESTS PASSED")
	quit(0)


func _test_binary_frames() -> bool:
	var pos := Vector3(1.25, 0.5, -3.75)
	var rot := Quaternion(0.0, 0.70710677, 0.0, 0.70710677)
	var frame := OscVmcCodecScript.encode_transform_frame(42, 108, pos, rot)
	if not _assert_true(frame.size() == 40, "transform frame size must be 40 bytes"):
		return false
	var dec := OscVmcCodecScript.decode_binary_frame(frame)
	if not _assert_true(dec.get("ok", false), "decode_binary_frame failed"):
		return false
	if not _assert_true(int(dec["msg_type"]) == OscVmcCodecScript.MSG_TRANSFORM, "msg_type mismatch"):
		return false
	if not _assert_true(int(dec["player_id"]) == 42, "player_id mismatch"):
		return false
	if not _assert_true(int(dec["seq_num"]) == 108, "seq_num mismatch"):
		return false
	var tf := OscVmcCodecScript.decode_transform_payload(dec["payload"])
	if not _assert_true(tf.get("ok", false), "decode_transform_payload failed"):
		return false
	if not _assert_near((tf["pos"] as Vector3).distance_to(pos), 0.0, 1e-5, "pos mismatch"):
		return false
	if not _assert_quat_near(tf["rot"] as Quaternion, rot, 1e-5, "rot mismatch"):
		return false

	var voice := OscVmcCodecScript.encode_voice_frame(7, 9, OscVmcCodecScript.FLAG_VOICE_PCM16, PackedByteArray([1, 2, 3, 4]))
	var dec_v := OscVmcCodecScript.decode_binary_frame(voice)
	if not _assert_true(dec_v.get("ok", false) and int(dec_v["flags"]) == 2 and (dec_v["payload"] as PackedByteArray).size() == 4, "voice frame decode failed"):
		return false
	return true


func _bytes_contain_ascii(haystack: PackedByteArray, needle: String) -> bool:
	var nbytes := needle.to_ascii_buffer()
	if nbytes.is_empty():
		return true
	var limit := haystack.size() - nbytes.size()
	for i in range(limit + 1):
		var matched := true
		for j in range(nbytes.size()):
			if haystack[i + j] != nbytes[j]:
				matched = false
				break
		if matched:
			return true
	return false


func _test_osc_bundle_roundtrip() -> bool:
	var bundle := OscVmcCodecScript.pack_vmc_bundle(
		[
			{"bone": "hips", "pos": Vector3(0.125, 0.95, -0.25), "rot": Quaternion(0.0, 0.5, 0.0, 0.8660254)},
			{"bone": "leftUpperArm", "pos": Vector3.ZERO, "rot": Quaternion(0.1, 0.2, 0.3, 0.92736185)},
			{"bone": "leftThumbMetacarpal", "pos": Vector3.ZERO, "rot": Quaternion(0.0, 0.1, 0.0, 0.9949874)},
			{"bone": "leftThumbProximal", "pos": Vector3.ZERO, "rot": Quaternion(0.0, 0.2, 0.0, 0.9797959)},
		],
		{"blink": 0.75, "happy": 0.5}
	)
	if not _assert_true(bundle.slice(0, 7).get_string_from_ascii() == "#bundle" and bundle[7] == 0, "must start with #bundle\\0"):
		return false
	if not _assert_true(_bytes_contain_ascii(bundle, "LeftThumbProximal") and _bytes_contain_ascii(bundle, "LeftThumbIntermediate"), "thumb Unity aliases missing"):
		return false

	var decoded := OscVmcCodecScript.decode_vmc_packet(bundle)
	var bones: Array = decoded["bones"]
	if not _assert_true(bones.size() == 4, "expected 4 decoded bones"):
		return false
	if not _assert_true(bones[0]["bone"] == "hips", "bone 0 must be hips"):
		return false
	if not _assert_near((bones[0]["pos"] as Vector3).y, 0.95, 1e-5, "hips.pos.y"):
		return false
	if not _assert_quat_near(bones[0]["rot"] as Quaternion, Quaternion(0.0, 0.5, 0.0, 0.8660254), 1e-5, "hips.rot"):
		return false
	if not _assert_true(bones[2]["bone"] == "leftThumbMetacarpal" and bones[3]["bone"] == "leftThumbProximal", "thumb decode mapping"):
		return false
	var blends: Dictionary = decoded["blends"]
	if not _assert_near(float(blends.get("blink", -1.0)), 0.75, 1e-5, "blink weight"):
		return false
	if not _assert_near(float(blends.get("happy", -1.0)), 0.5, 1e-5, "happy weight"):
		return false
	if not _assert_true(bool(decoded["apply_blend"]), "apply_blend must be true"):
		return false
	return true


func _test_case_insensitive_blends() -> bool:
	var bundle := OscVmcCodecScript.pack_vmc_bundle([], {"JOY": 0.8, "BLINK_L": 0.4, "CustomSmile": 0.65})
	var decoded := OscVmcCodecScript.decode_vmc_packet(bundle)
	var blends: Dictionary = decoded["blends"]
	if not _assert_near(float(blends.get("happy", -1.0)), 0.8, 1e-5, "JOY -> happy"):
		return false
	if not _assert_near(float(blends.get("blinkLeft", -1.0)), 0.4, 1e-5, "BLINK_L -> blinkLeft"):
		return false
	if not _assert_near(float(blends.get("CustomSmile", -1.0)), 0.65, 1e-5, "CustomSmile preserved"):
		return false
	return true


func _test_coordinate_conversions() -> bool:
	var vmc_left_arm_down := Quaternion(0.0, 0.0, 0.574, 0.819)
	if not _assert_quat_near(OscVmcCodecScript.vmc_to_vrm1_rotation(vmc_left_arm_down), Quaternion(0.0, 0.0, -0.574, 0.819), 1e-5, "left arm down"):
		return false
	var vmc_elbow_bend := Quaternion(0.0, 0.3, 0.0, 0.954)
	if not _assert_quat_near(OscVmcCodecScript.vmc_to_vrm1_rotation(vmc_elbow_bend), Quaternion(0.0, -0.3, 0.0, 0.954), 1e-5, "elbow bend"):
		return false
	var vmc_leg_forward := Quaternion(-0.25, 0.0, 0.0, 0.968)
	if not _assert_quat_near(OscVmcCodecScript.vmc_to_vrm1_rotation(vmc_leg_forward), Quaternion(-0.25, 0.0, 0.0, 0.968), 1e-5, "leg forward"):
		return false
	var p := Vector3(0.2, 0.95, 0.3)
	var wire := OscVmcCodecScript.vrm1_to_vmc_position(p)
	if not _assert_near(wire.distance_to(Vector3(-0.2, 0.95, 0.3)), 0.0, 1e-5, "vrm1_to_vmc_position"):
		return false
	if not _assert_near(OscVmcCodecScript.vmc_to_vrm1_position(wire).distance_to(p), 0.0, 1e-5, "position roundtrip"):
		return false
	return true


func _test_skeleton_rest_roundtrip() -> bool:
	var skel := Skeleton3D.new()
	skel.add_bone("Hips")
	skel.set_bone_rest(0, Transform3D(Basis.from_euler(Vector3(0.05, 0.1, -0.02)), Vector3(0, 0.9, 0)))
	skel.add_bone("LeftShoulder")
	skel.set_bone_parent(1, 0)
	skel.set_bone_rest(1, Transform3D(Basis.from_euler(Vector3(0.1, 0.2, -1.570796)), Vector3(0.05, 0.4, 0)))
	skel.add_bone("LeftUpperArm")
	skel.set_bone_parent(2, 1)
	skel.set_bone_rest(2, Transform3D(Basis.from_euler(Vector3(-0.3, 0.4, 0.2)), Vector3(0, 0.12, 0)))

	var globals := OscVmcCodecScript.compute_rest_global_rotations(skel)
	var g_parent := globals[1]
	var l_rest := skel.get_bone_rest(2).basis.get_rotation_quaternion().normalized()
	var q_norm := Quaternion.from_euler(Vector3(0.25, -0.6, -1.1)).normalized()

	var q_pose := OscVmcCodecScript.normalized_rot_to_bone_pose(g_parent, l_rest, q_norm)
	var q_back := OscVmcCodecScript.bone_pose_to_normalized_rot(g_parent, l_rest, q_pose)
	if q_back.dot(q_norm) < 0.0:
		q_back = -q_back
	var ok := _assert_quat_near(q_back, q_norm, 1e-5, "non-identity skeleton rest roundtrip")
	skel.free()
	return ok
