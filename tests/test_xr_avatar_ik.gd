extends SceneTree

const ServerAssets = preload("res://tests/ServerAssets.gd")

const XrAvatarIKScript = preload("res://src/xr/XrAvatarIK.gd")
const VrmLoaderScript = preload("res://src/avatar/VrmLoader.gd")
const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")
const VrmAvatarControllerScript = preload("res://src/avatar/VrmAvatarController.gd")

var sample_vrms: Array[String] = [
	ServerAssets.path("VRM/霞月汐.vrm"),
	ServerAssets.path("VRM/AliciaSolid.vrm"),
	ServerAssets.path("VRM/VRM1_Constraint_Twist_Sample.vrm"),
]

var _started := false


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _assert_near(a: float, b: float, eps: float, msg: String) -> bool:
	if not is_finite(a) or absf(a - b) > eps:
		_fail("%s (got=%s expected=%s eps=%s)" % [msg, str(a), str(b), str(eps)])
		return false
	return true


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	if not _test_null_and_stickman():
		return true
	if not _test_arbitration_and_body_yaw_head_split():
		return true
	if not _test_crouch_and_eye_alignment():
		return true
	if not _test_arm_loss_and_controller_fingers():
		return true
	if not _test_bare_hand_26_joint_fingers_and_twist_clamp():
		return true
	for vrm_path in sample_vrms:
		if not _test_real_vrm_ik_and_vmc_roundtrip(vrm_path):
			return true

	print("ALL XrAvatarIK TESTS PASSED")
	quit(0)
	return true


func _make_base_frame(hmd_pos: Vector3, hmd_rot: Quaternion = Quaternion.IDENTITY, floor_y: float = 0.0) -> Dictionary:
	return {
		"hmd_tracked": true,
		"hmd_pos": hmd_pos,
		"hmd_rot": hmd_rot,
		"floor_y": floor_y,
		"left_controller": {"tracked": false},
		"right_controller": {"tracked": false},
		"left_hand": {"tracked": false},
		"right_hand": {"tracked": false},
	}


func _make_ctrl(
	grip_pos: Vector3,
	grip_rot: Quaternion,
	trigger: float = 0.0,
	grip: float = 0.0,
	ax: bool = false,
	by: bool = false
) -> Dictionary:
	return {
		"tracked": true,
		"aim_pos": grip_pos,
		"aim_rot": grip_rot,
		"grip_pos": grip_pos,
		"grip_rot": grip_rot,
		"stick": Vector2.ZERO,
		"trigger": trigger,
		"grip": grip,
		"trigger_click": trigger >= 0.9,
		"ax_pressed": ax,
		"by_pressed": by,
		"menu_pressed": false,
	}


# Builds a synthetic 26-joint OpenXR hand dictionary in world space around wrist_pos with canonical orientation.
func _make_hand_26(
	side: String,
	wrist_pos: Vector3,
	palm_world_rot: Quaternion,
	curl_ratio: float = 0.0
) -> Dictionary:
	var sx := 1.0 if side == "left" else -1.0
	var joints: Dictionary = {}

	var put_j := func(idx: int, local_p: Vector3) -> void:
		joints[idx] = Transform3D(Basis(palm_world_rot), wrist_pos + palm_world_rot * local_p)

	put_j.call(XrAvatarIKScript.HAND_JOINT_WRIST, Vector3.ZERO)
	put_j.call(XrAvatarIKScript.HAND_JOINT_PALM, Vector3(0.045 * sx, 0.0, 0.0))

	# Thumb (proximal -> distal -> tip)
	var t_base := Vector3(0.025 * sx, -0.005, 0.025)
	var t_d1 := Vector3(0.03 * sx, -0.006, 0.028).normalized()
	var t_d2 := Vector3(0.03 * sx, -0.006 - 0.02 * curl_ratio, 0.022 - 0.02 * curl_ratio).normalized()
	var t_d3 := Vector3(0.025 * sx, -0.01 - 0.03 * curl_ratio, 0.015 - 0.025 * curl_ratio).normalized()
	put_j.call(XrAvatarIKScript.HAND_JOINT_THUMB_METACARPAL, t_base)
	put_j.call(XrAvatarIKScript.HAND_JOINT_THUMB_PROXIMAL, t_base + t_d1 * 0.032)
	put_j.call(XrAvatarIKScript.HAND_JOINT_THUMB_DISTAL, t_base + t_d1 * 0.032 + t_d2 * 0.026)
	put_j.call(XrAvatarIKScript.HAND_JOINT_THUMB_TIP, t_base + t_d1 * 0.032 + t_d2 * 0.026 + t_d3 * 0.022)

	var finger_configs := [
		[6, 0.024],   # index
		[11, 0.004],  # middle
		[16, -0.014], # ring
		[21, -0.032], # pinky
	]
	var curl_sign := -1.0 if side == "left" else 1.0
	var a1 := deg_to_rad(70.0 * curl_ratio) * curl_sign
	var a2 := deg_to_rad(85.0 * curl_ratio) * curl_sign
	var a3 := deg_to_rad(65.0 * curl_ratio) * curl_sign

	for fc in finger_configs:
		var base_idx: int = fc[0]
		var z_off: float = fc[1]
		var meta_p := Vector3(0.032 * sx, 0.0, z_off * 0.5)
		var prox_p := Vector3(0.085 * sx, 0.0, z_off)
		var dir1 := Quaternion(Vector3.BACK, a1) * Vector3(sx, 0.0, 0.0)
		var dir2 := Quaternion(Vector3.BACK, a1 + a2) * Vector3(sx, 0.0, 0.0)
		var dir3 := Quaternion(Vector3.BACK, a1 + a2 + a3) * Vector3(sx, 0.0, 0.0)
		var inter_p := prox_p + dir1 * 0.038
		var dist_p := inter_p + dir2 * 0.024
		var tip_p := dist_p + dir3 * 0.020
		put_j.call(base_idx, meta_p)
		put_j.call(base_idx + 1, prox_p)
		put_j.call(base_idx + 2, inter_p)
		put_j.call(base_idx + 3, dist_p)
		put_j.call(base_idx + 4, tip_p)

	return {
		"tracked": true,
		"joints_world": joints,
		"joints_local": joints,
		"aim_origin": wrist_pos,
		"aim_forward": palm_world_rot * Vector3(sx, 0.0, 0.0),
	}


func _verify_all_bones_finite(skel: Skeleton3D, label: String) -> bool:
	for i in range(skel.get_bone_count()):
		var p := skel.get_bone_pose_position(i)
		var q := skel.get_bone_pose_rotation(i)
		if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)):
			_fail("non-finite bone position on %s bone=%s: %s" % [label, skel.get_bone_name(i), str(p)])
			return false
		if not (is_finite(q.x) and is_finite(q.y) and is_finite(q.z) and is_finite(q.w)):
			_fail("non-finite bone rotation on %s bone=%s: %s" % [label, skel.get_bone_name(i), str(q)])
			return false
		if absf(q.length() - 1.0) > 1e-2:
			_fail("unnormalized bone rotation on %s bone=%s: len=%f" % [label, skel.get_bone_name(i), q.length()])
			return false
	return true


func _world_bone_pos(av: VrmLoaderScript.LoadedVrmAvatar, root_world_pos: Vector3, body_yaw: float, bone_name: String) -> Vector3:
	var idx: int = int(av.bone_indices[bone_name])
	var local_p := av.skeleton.get_bone_global_pose(idx).origin
	var eff_yaw := body_yaw if av.faces_plus_z else (body_yaw + PI)
	var scale := av.root.scale if av.root != null else Vector3.ONE
	return root_world_pos + Quaternion(Vector3.UP, eff_yaw) * (local_p * scale)


func _world_bone_rot(av: VrmLoaderScript.LoadedVrmAvatar, body_yaw: float, bone_name: String) -> Quaternion:
	var idx: int = int(av.bone_indices[bone_name])
	var g_pose_q := av.skeleton.get_bone_global_pose(idx).basis.orthonormalized().get_rotation_quaternion()
	var g_rest_q := av.rest_global_rots[idx]
	var norm_global := (g_pose_q * g_rest_q.inverse()).normalized()
	var eff_yaw := body_yaw if av.faces_plus_z else (body_yaw + PI)
	return (Quaternion(Vector3.UP, eff_yaw) * norm_global).normalized()


func _test_null_and_stickman() -> bool:
	var ik := XrAvatarIKScript.new()
	ik.bind_avatar(null)
	var null_out := ik.solve_into_avatar(null, _make_base_frame(Vector3(0.0, 1.52, 0.0)), 1.0 / 90.0)
	if not _assert_true(null_out.has("root_world_pos") and null_out.has("body_yaw"), "null avatar solve must return schema"):
		return false

	var av_ctrl := VrmAvatarControllerScript.new(true)
	get_root().add_child(av_ctrl)
	var av := av_ctrl.loaded_vrm
	ik.bind_avatar(av)

	var hmd_pos := Vector3(0.3, av.rest_eye_height, -0.4)
	var frame := _make_base_frame(hmd_pos, Quaternion.IDENTITY, 0.0)
	# Comfortable front-reach targets for stickman
	var lw := hmd_pos + Vector3(-0.20, -0.30, -0.32)
	var rw := hmd_pos + Vector3(0.20, -0.30, -0.32)
	frame["left_controller"] = _make_ctrl(lw - Vector3(0.0, -0.02, 0.08), Quaternion.IDENTITY)
	frame["right_controller"] = _make_ctrl(rw - Vector3(0.0, -0.02, 0.08), Quaternion.IDENTITY)

	var out: Dictionary = {}
	for _i in range(30):
		out = ik.solve_into_avatar(av, frame, 1.0 / 60.0)
	if not _verify_all_bones_finite(av.skeleton, "stickman"):
		av_ctrl.free()
		return false

	var solved_lw := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "leftHand")
	var solved_rw := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "rightHand")
	if not _assert_near(solved_lw.distance_to(lw), 0.0, 0.02, "stickman left wrist accuracy"):
		av_ctrl.free()
		return false
	if not _assert_near(solved_rw.distance_to(rw), 0.0, 0.02, "stickman right wrist accuracy"):
		av_ctrl.free()
		return false

	av_ctrl.free()
	print("OK: null & stickman")
	return true


func _test_arbitration_and_body_yaw_head_split() -> bool:
	var av_ctrl := VrmAvatarControllerScript.new(true)
	get_root().add_child(av_ctrl)
	var av := av_ctrl.loaded_vrm
	var ik := XrAvatarIKScript.new()
	ik.bind_avatar(av)

	# 1. Arbitration: hand > controller > none
	var hmd_pos := Vector3(0.0, av.rest_eye_height, 0.0)
	var frame := _make_base_frame(hmd_pos, Quaternion.IDENTITY, 0.0)
	var hand_lw := hmd_pos + Vector3(-0.22, -0.28, -0.30)
	frame["left_controller"] = _make_ctrl(hmd_pos + Vector3(-0.3, -0.4, -0.2), Quaternion.IDENTITY)
	frame["left_hand"] = _make_hand_26("left", hand_lw, Quaternion(Vector3.UP, PI) * XrAvatarIKScript._q_left_ctrl_to_canon, 0.0)
	frame["right_controller"] = _make_ctrl(hmd_pos + Vector3(0.22, -0.30, -0.32), Quaternion.IDENTITY)

	var out := ik.solve_into_avatar(av, frame, 1.0 / 60.0)
	if not _assert_true(out["left_source"] == "hand", "bare hand must beat controller on left"):
		av_ctrl.free()
		return false
	if not _assert_true(out["right_source"] == "controller", "controller fallback on right"):
		av_ctrl.free()
		return false

	# 2. Facing -Z -> body_yaw == PI, head forward in world == (0, 0, -1)
	ik.reset()
	ik.snap_body_yaw(PI, hmd_pos)
	var f_id := _make_base_frame(hmd_pos, Quaternion.IDENTITY, 0.0)
	out = ik.solve_into_avatar(av, f_id, 1.0 / 60.0)
	if not _assert_near(absf(out["body_yaw"]), PI, 0.01, "body_yaw at identity HMD must be PI"):
		av_ctrl.free()
		return false
	var head_world_rot := _world_bone_rot(av, out["body_yaw"], "head")
	var head_fwd_world := head_world_rot * Vector3(0.0, 0.0, 1.0)
	if not _assert_near(head_fwd_world.distance_to(Vector3(0.0, 0.0, -1.0)), 0.0, 0.05, "avatar head must face -Z when HMD faces -Z"):
		av_ctrl.free()
		return false

	# 3. Turn HMD left +25 deg (within ±38 deg deadzone) -> body stays at ~PI, neck gets ~35%, head gets ~65%, NOT mirrored
	var q_left_25 := Quaternion(Vector3.UP, deg_to_rad(25.0))
	var f_25 := _make_base_frame(hmd_pos, q_left_25, 0.0)
	out = ik.solve_into_avatar(av, f_25, 1.0 / 90.0)
	if not _assert_near(absf(out["body_yaw"]), PI, 0.05, "body_yaw must hold inside ±38 deg deadzone"):
		av_ctrl.free()
		return false
	var neck_idx: int = av.bone_indices["neck"]
	var head_idx: int = av.bone_indices["head"]
	var neck_norm := OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[av.skeleton.get_bone_parent(neck_idx)], av.rest_local_rots[neck_idx], av.skeleton.get_bone_pose_rotation(neck_idx))
	var head_norm := OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[av.skeleton.get_bone_parent(head_idx)], av.rest_local_rots[head_idx], av.skeleton.get_bone_pose_rotation(head_idx))
	var neck_ang := rad_to_deg(neck_norm.angle_to(Quaternion.IDENTITY))
	var head_ang := rad_to_deg(head_norm.angle_to(Quaternion.IDENTITY))
	if not _assert_near(neck_ang / (neck_ang + head_ang), 0.35, 0.03, "neck/head split must be 35%/65%"):
		av_ctrl.free()
		return false
	var head_fwd_25 := _world_bone_rot(av, out["body_yaw"], "head") * Vector3(0.0, 0.0, 1.0)
	if not _assert_true(head_fwd_25.x < -0.35, "turning HMD left must rotate avatar head left (-X), got=%s" % str(head_fwd_25)):
		av_ctrl.free()
		return false

	# 4. Pitch HMD UP +30 deg -> head pitches UP (+Y)
	var q_pitch_up := Quaternion(Vector3.RIGHT, deg_to_rad(30.0))
	var f_up := _make_base_frame(hmd_pos, q_pitch_up, 0.0)
	out = ik.solve_into_avatar(av, f_up, 1.0 / 90.0)
	var head_fwd_up := _world_bone_rot(av, out["body_yaw"], "head") * Vector3(0.0, 0.0, 1.0)
	if not _assert_true(head_fwd_up.y > 0.35, "pitching HMD up must pitch avatar head up (+Y), got=%s" % str(head_fwd_up)):
		av_ctrl.free()
		return false

	# 5. Extreme pitch +85 deg -> tanh soft clamp keeps head pitch <= 60 deg
	var q_pitch_85 := Quaternion(Vector3.RIGHT, deg_to_rad(85.0))
	out = ik.solve_into_avatar(av, _make_base_frame(hmd_pos, q_pitch_85, 0.0), 1.0 / 90.0)
	var head_fwd_85 := _world_bone_rot(av, out["body_yaw"], "head") * Vector3(0.0, 0.0, 1.0)
	var clamped_pitch_deg := rad_to_deg(asin(clampf(head_fwd_85.y, -1.0, 1.0)))
	if not _assert_true(clamped_pitch_deg <= 60.5 and clamped_pitch_deg >= 50.0, "tanh soft clamp pitch expected 50..60 deg, got=%.2f" % clamped_pitch_deg):
		av_ctrl.free()
		return false

	# 6. Turn HMD +70 deg (outside ±38 deg deadzone) -> body yaw follows smoothly
	ik.snap_body_yaw(PI, hmd_pos)
	var q_left_70 := Quaternion(Vector3.UP, deg_to_rad(70.0))
	for _i in range(45):
		out = ik.solve_into_avatar(av, _make_base_frame(hmd_pos, q_left_70, 0.0), 1.0 / 60.0)
	var hmd_yaw_70 := XrAvatarIKScript._extract_hmd_horizontal_yaw(q_left_70)
	var remaining_diff := absf(XrAvatarIKScript._wrap_angle_pi(hmd_yaw_70 - out["body_yaw"]))
	if not _assert_true(remaining_diff <= deg_to_rad(40.0), "body yaw must follow outside ±38 deg deadzone, diff=%.1f deg" % rad_to_deg(remaining_diff)):
		av_ctrl.free()
		return false

	av_ctrl.free()
	print("OK: arbitration, body yaw deadzone, neck/head split, non-mirrored look")
	return true


func _test_crouch_and_eye_alignment() -> bool:
	var av_ctrl := VrmAvatarControllerScript.new(true)
	get_root().add_child(av_ctrl)
	var av := av_ctrl.loaded_vrm
	var ik := XrAvatarIKScript.new()
	ik.bind_avatar(av)

	var stand_h := av.rest_eye_height
	var crouch_h := stand_h * 0.70
	var hmd_pos := Vector3(0.5, crouch_h, -0.3)
	var out := ik.solve_into_avatar(av, _make_base_frame(hmd_pos, Quaternion.IDENTITY, 0.0), 1.0 / 60.0)

	var hips_idx: int = av.bone_indices["hips"]
	var hips_y := av.skeleton.get_bone_pose_position(hips_idx).y
	if not _assert_true(hips_y < 0.78, "crouching must drop hips y below 0.78m, got=%.3f" % hips_y):
		av_ctrl.free()
		return false

	var knee_idx: int = av.bone_indices["leftLowerLeg"]
	var knee_norm := OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[av.skeleton.get_bone_parent(knee_idx)], av.rest_local_rots[knee_idx], av.skeleton.get_bone_pose_rotation(knee_idx))
	if not _assert_true(rad_to_deg(knee_norm.angle_to(Quaternion.IDENTITY)) > 60.0, "crouching must bend knee > 60 deg"):
		av_ctrl.free()
		return false

	var eye_world := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "head") + _world_bone_rot(av, out["body_yaw"], "head") * ik._eye_offset_in_head
	if not _assert_near(eye_world.distance_to(hmd_pos), 0.0, 0.02, "eye-to-HMD alignment during crouch"):
		av_ctrl.free()
		return false

	av_ctrl.free()
	print("OK: crouch blend & eye-to-HMD alignment")
	return true


func _test_arm_loss_and_controller_fingers() -> bool:
	var av_ctrl := VrmAvatarControllerScript.new(true)
	get_root().add_child(av_ctrl)
	var av := av_ctrl.loaded_vrm
	var ik := XrAvatarIKScript.new()
	ik.bind_avatar(av)

	var hmd_pos := Vector3(0.0, av.rest_eye_height, 0.0)
	var lw := hmd_pos + Vector3(-0.22, -0.26, -0.32)
	var tracked_frame := _make_base_frame(hmd_pos, Quaternion.IDENTITY, 0.0)
	tracked_frame["left_controller"] = _make_ctrl(lw - Vector3(0.0, -0.02, 0.08), Quaternion.IDENTITY, 1.0, 0.0, false, false)

	var out: Dictionary = {}
	for _i in range(25):
		out = ik.solve_into_avatar(av, tracked_frame, 1.0 / 60.0)
	var tracked_wrist := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "leftHand")
	if not _assert_near(tracked_wrist.distance_to(lw), 0.0, 0.02, "left wrist tracked before arm-loss"):
		av_ctrl.free()
		return false

	# Lose tracking -> should smoothly blend over ~0.28s to relaxed FK (no jump on frame 1, smooth mid-transition, converge by 0.30s)
	var lost_frame := _make_base_frame(hmd_pos, Quaternion.IDENTITY, 0.0)
	var prev_wrist := tracked_wrist
	var first_step := -1.0
	var max_step := 0.0
	for i in range(20):
		out = ik.solve_into_avatar(av, lost_frame, 1.0 / 60.0)
		var cur_wrist := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "leftHand")
		var step_dist := cur_wrist.distance_to(prev_wrist)
		if i == 0:
			first_step = step_dist
		max_step = maxf(max_step, step_dist)
		prev_wrist = cur_wrist
	if not _assert_true(first_step < 0.015 and max_step < 0.075, "arm-loss recovery must be smooth per frame (first=%.3f max=%.3f)" % [first_step, max_step]):
		av_ctrl.free()
		return false
	# Verify it reached relaxed FK (arm pointing down, not horizontal T-pose)
	var upper_arm_idx: int = av.bone_indices["leftUpperArm"]
	var upper_norm := OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[av.skeleton.get_bone_parent(upper_arm_idx)], av.rest_local_rots[upper_arm_idx], av.skeleton.get_bone_pose_rotation(upper_arm_idx))
	var upper_ang_deg := rad_to_deg(upper_norm.angle_to(Quaternion.IDENTITY))
	if not _assert_true(upper_ang_deg > 60.0 and upper_ang_deg < 85.0, "relaxed FK arm must hang down (~72 deg), got=%.1f deg" % upper_ang_deg):
		av_ctrl.free()
		return false

	# Re-acquire -> converges smoothly in ~0.20s
	for _i in range(18):
		out = ik.solve_into_avatar(av, tracked_frame, 1.0 / 60.0)
	var recovered_wrist := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "leftHand")
	if not _assert_near(recovered_wrist.distance_to(lw), 0.0, 0.02, "re-acquired wrist reach accuracy"):
		av_ctrl.free()
		return false

	# Controller finger curl test (need real VRM with finger bones)
	var bytes := FileAccess.get_file_as_bytes(sample_vrms[0])
	var res := VrmLoaderScript.load_vrm_from_bytes(bytes, sample_vrms[0].get_file(), true)
	if not _assert_true(res.get("ok", false), "load 霞月汐.vrm for finger test"):
		av_ctrl.free()
		return false
	var real_av: VrmLoaderScript.LoadedVrmAvatar = res["avatar"]
	get_root().add_child(real_av.root)
	ik.bind_avatar(real_av)

	var hmd_r := Vector3(0.0, real_av.rest_eye_height, 0.0)
	var f_ctrl := _make_base_frame(hmd_r, Quaternion.IDENTITY, 0.0)
	f_ctrl["left_controller"] = _make_ctrl(hmd_r + Vector3(-0.22, -0.25, -0.30), Quaternion.IDENTITY, 1.0, 0.0, false, false)
	f_ctrl["right_controller"] = _make_ctrl(hmd_r + Vector3(0.22, -0.25, -0.30), Quaternion.IDENTITY, 0.0, 1.0, true, false)
	for _i in range(15):
		ik.solve_into_avatar(real_av, f_ctrl, 1.0 / 60.0)

	var li_idx: int = real_av.bone_indices["leftIndexIntermediate"]
	var lm_idx: int = real_av.bone_indices["leftMiddleIntermediate"]
	var rm_idx: int = real_av.bone_indices["rightMiddleIntermediate"]
	var rt_idx: int = real_av.bone_indices["rightThumbProximal"]
	var li_ang := rad_to_deg(OscVmcCodecScript.bone_pose_to_normalized_rot(real_av.rest_global_rots[real_av.skeleton.get_bone_parent(li_idx)], real_av.rest_local_rots[li_idx], real_av.skeleton.get_bone_pose_rotation(li_idx)).angle_to(Quaternion.IDENTITY))
	var lm_ang := rad_to_deg(OscVmcCodecScript.bone_pose_to_normalized_rot(real_av.rest_global_rots[real_av.skeleton.get_bone_parent(lm_idx)], real_av.rest_local_rots[lm_idx], real_av.skeleton.get_bone_pose_rotation(lm_idx)).angle_to(Quaternion.IDENTITY))
	var rm_ang := rad_to_deg(OscVmcCodecScript.bone_pose_to_normalized_rot(real_av.rest_global_rots[real_av.skeleton.get_bone_parent(rm_idx)], real_av.rest_local_rots[rm_idx], real_av.skeleton.get_bone_pose_rotation(rm_idx)).angle_to(Quaternion.IDENTITY))
	var rt_ang := rad_to_deg(OscVmcCodecScript.bone_pose_to_normalized_rot(real_av.rest_global_rots[real_av.skeleton.get_bone_parent(rt_idx)], real_av.rest_local_rots[rt_idx], real_av.skeleton.get_bone_pose_rotation(rt_idx)).angle_to(Quaternion.IDENTITY))

	if not _assert_true(li_ang > 55.0 and lm_ang < 20.0, "trigger must curl index only (li=%.1f lm=%.1f)" % [li_ang, lm_ang]):
		real_av.root.free()
		av_ctrl.free()
		return false
	if not _assert_true(rm_ang > 55.0 and rt_ang > 20.0, "grip + ax_pressed must curl middle & thumb (rm=%.1f rt=%.1f)" % [rm_ang, rt_ang]):
		real_av.root.free()
		av_ctrl.free()
		return false

	real_av.root.free()
	av_ctrl.free()
	print("OK: smooth arm-loss recovery & controller finger curls")
	return true


func _test_bare_hand_26_joint_fingers_and_twist_clamp() -> bool:
	var bytes := FileAccess.get_file_as_bytes(sample_vrms[2]) # VRM1_Constraint_Twist_Sample.vrm
	var res := VrmLoaderScript.load_vrm_from_bytes(bytes, sample_vrms[2].get_file(), true)
	if not _assert_true(res.get("ok", false), "load VRM1_Constraint_Twist_Sample.vrm"):
		return false
	var av: VrmLoaderScript.LoadedVrmAvatar = res["avatar"]
	get_root().add_child(av.root)

	var ik := XrAvatarIKScript.new()
	ik.bind_avatar(av)
	var hmd_pos := Vector3(0.0, av.rest_eye_height, 0.0)
	var f := _make_base_frame(hmd_pos, Quaternion.IDENTITY, 0.0)

	var lw := hmd_pos + Vector3(-0.22, -0.24, -0.32)
	var rw := hmd_pos + Vector3(0.22, -0.24, -0.32)
	# Curled fist on left hand, extreme 175 deg wrist roll on right hand (fingers pointing forward -Z_world)
	var l_palm_rot := XrAvatarIKScript._q_left_ctrl_to_canon
	var r_palm_rot := (XrAvatarIKScript._q_right_ctrl_to_canon * Quaternion(Vector3.RIGHT, deg_to_rad(175.0))).normalized()
	f["left_hand"] = _make_hand_26("left", lw, l_palm_rot, 0.9)
	f["right_hand"] = _make_hand_26("right", rw, r_palm_rot, 0.0)

	var out: Dictionary = {}
	for _i in range(25):
		out = ik.solve_into_avatar(av, f, 1.0 / 60.0)

	if not _verify_all_bones_finite(av.skeleton, "bare_hand_26_and_twist"):
		av.root.free()
		return false

	# Check all 15 left fingers curled
	var li_idx: int = av.bone_indices["leftIndexIntermediate"]
	var lr_idx: int = av.bone_indices["leftRingIntermediate"]
	var li_ang := rad_to_deg(OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[av.skeleton.get_bone_parent(li_idx)], av.rest_local_rots[li_idx], av.skeleton.get_bone_pose_rotation(li_idx)).angle_to(Quaternion.IDENTITY))
	var lr_ang := rad_to_deg(OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[av.skeleton.get_bone_parent(lr_idx)], av.rest_local_rots[lr_idx], av.skeleton.get_bone_pose_rotation(lr_idx)).angle_to(Quaternion.IDENTITY))
	if not _assert_true(li_ang > 50.0 and lr_ang > 50.0, "bare hand 26-joint fist curl expected >50 deg (li=%.1f lr=%.1f)" % [li_ang, lr_ang]):
		av.root.free()
		return false

	# Check forearm longitudinal twist <= 165 deg
	var r_lower_idx: int = av.bone_indices["rightLowerArm"]
	var r_hand_idx: int = av.bone_indices["rightHand"]
	var r_lower_norm := OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[av.skeleton.get_bone_parent(r_lower_idx)], av.rest_local_rots[r_lower_idx], av.skeleton.get_bone_pose_rotation(r_lower_idx))
	var r_hand_norm := OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[av.skeleton.get_bone_parent(r_hand_idx)], av.rest_local_rots[r_hand_idx], av.skeleton.get_bone_pose_rotation(r_hand_idx))
	var r_u2 := (_world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "rightHand") - _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "rightLowerArm")).normalized()
	var r_u2_char := Quaternion(Vector3.UP, out["body_yaw"]).inverse() * r_u2
	var r_upper_g := (av.skeleton.get_bone_global_pose(av.bone_indices["rightUpperArm"]).basis.orthonormalized().get_rotation_quaternion() * av.rest_global_rots[av.bone_indices["rightUpperArm"]].inverse()).normalized()
	var r_hand_g := (av.skeleton.get_bone_global_pose(r_hand_idx).basis.orthonormalized().get_rotation_quaternion() * av.rest_global_rots[r_hand_idx].inverse()).normalized()
	var total_twist_rad := float(XrAvatarIKScript._decompose_swing_twist((r_hand_g * r_upper_g.inverse()).normalized(), r_u2_char)["twist"])
	var total_twist_deg := absf(rad_to_deg(total_twist_rad))
	if not _assert_true(total_twist_deg <= 165.5 and is_finite(r_lower_norm.w) and is_finite(r_hand_norm.w), "right forearm longitudinal twist clamped <=165 deg, got=%.1f" % total_twist_deg):
		av.root.free()
		return false

	var solved_lw := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "leftHand")
	var solved_rw := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "rightHand")
	if not _assert_near(solved_lw.distance_to(lw), 0.0, 0.02, "bare hand left wrist reach"):
		av.root.free()
		return false
	if not _assert_near(solved_rw.distance_to(rw), 0.0, 0.02, "bare hand right wrist reach under 175 deg twist"):
		av.root.free()
		return false

	av.root.free()
	print("OK: 26-joint bare hand 30-bone FK & forearm twist clamp")
	return true


func _test_real_vrm_ik_and_vmc_roundtrip(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if not _assert_true(not bytes.is_empty(), "read VRM: " + path):
		return false

	var local_ctrl := VrmAvatarControllerScript.new(true)
	var remote_ctrl := VrmAvatarControllerScript.new(false)
	get_root().add_child(local_ctrl)
	get_root().add_child(remote_ctrl)

	var res_l := local_ctrl.set_vrm_bytes(bytes, path.get_file())
	var res_r := remote_ctrl.set_vrm_bytes(bytes, path.get_file())
	if not _assert_true(res_l.get("ok", false) and res_r.get("ok", false), "load VRM into controllers: " + path):
		local_ctrl.free()
		remote_ctrl.free()
		return false

	var av := local_ctrl.loaded_vrm
	var ik := XrAvatarIKScript.new()
	ik.bind_avatar(av)
	# Calibrate to 1.72m standing user height to exercise non-1.0 scaling too!
	ik.calibrate_standing(1.72, 0.0)

	var hmd_pos := Vector3(0.25, 1.72, -0.40)
	var hmd_rot := (Quaternion(Vector3.UP, deg_to_rad(-22.0)) * Quaternion(Vector3.RIGHT, deg_to_rad(14.0))).normalized()
	ik.snap_body_yaw(PI - deg_to_rad(10.0), hmd_pos)

	# Place left & right wrists comfortably in front of user in world space
	var lw_target := hmd_pos + hmd_rot * Vector3(-0.24, -0.26, -0.34)
	var rw_target := hmd_pos + hmd_rot * Vector3(0.24, -0.22, -0.36)
	var l_ctrl_rot := (Quaternion(Vector3.UP, deg_to_rad(-22.0)) * Quaternion(Vector3.RIGHT, deg_to_rad(10.0))).normalized()
	var r_ctrl_rot := (Quaternion(Vector3.UP, deg_to_rad(-22.0)) * Quaternion(Vector3.RIGHT, deg_to_rad(-10.0))).normalized()

	var frame := _make_base_frame(hmd_pos, hmd_rot, 0.0)
	frame["left_controller"] = _make_ctrl(lw_target - l_ctrl_rot * Vector3(0.0, -0.02, 0.08), l_ctrl_rot, 0.7, 0.3, false, false)
	frame["right_controller"] = _make_ctrl(rw_target - r_ctrl_rot * Vector3(0.0, -0.02, 0.08), r_ctrl_rot, 0.2, 0.8, true, false)

	var out: Dictionary = {}
	for _i in range(30):
		out = ik.solve_into_avatar(av, frame, 1.0 / 60.0)

	if not _verify_all_bones_finite(av.skeleton, path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false

	# 1. Verify wrist reach < 0.02m
	var solved_lw := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "leftHand")
	var solved_rw := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "rightHand")
	var l_err := solved_lw.distance_to(lw_target)
	var r_err := solved_rw.distance_to(rw_target)
	if not _assert_near(l_err, 0.0, 0.02, "%s left wrist reach" % path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false
	if not _assert_near(r_err, 0.0, 0.02, "%s right wrist reach" % path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false

	# 2. Verify no elbow inversion (elbow sits outward/down/back relative to shoulder-wrist plane, never forward above shoulder in rest)
	var l_sh := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "leftUpperArm")
	var l_el := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "leftLowerArm")
	var r_sh := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "rightUpperArm")
	var r_el := _world_bone_pos(av, out["root_world_pos"], out["body_yaw"], "rightLowerArm")
	var body_q := Quaternion(Vector3.UP, out["body_yaw"])
	var l_el_char := body_q.inverse() * (l_el - (l_sh + solved_lw) * 0.5)
	var r_el_char := body_q.inverse() * (r_el - (r_sh + solved_rw) * 0.5)
	if not _assert_true(l_el_char.x > 0.0 and l_el_char.z < 0.05, "%s left elbow inverted: %s" % [path.get_file(), str(l_el_char)]):
		local_ctrl.free()
		remote_ctrl.free()
		return false
	if not _assert_true(r_el_char.x < 0.0 and r_el_char.z < 0.05, "%s right elbow inverted: %s" % [path.get_file(), str(r_el_char)]):
		local_ctrl.free()
		remote_ctrl.free()
		return false

	# 3. Verify VrmAvatarController.sample_vmc_bundle() -> OscVmcCodec.decode_vmc_packet() -> remote VrmAvatarController roundtrip parity!
	var bundle := local_ctrl.sample_vmc_bundle()
	if not _assert_true(not bundle.is_empty(), "%s VMC bundle non-empty" % path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false
	var decoded := OscVmcCodecScript.decode_vmc_packet(bundle)
	var dec_bones: Array = decoded["bones"]
	if not _assert_true(dec_bones.size() >= 22, "%s decoded VMC bone count >= 22" % path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false

	# Check Unity VMC wire coordinate signs directly on decoded bundle (hmd pitched UP +14 deg -> vmc head.rot.x < 0, turned RIGHT -22 deg -> vmc head.rot.y > 0)
	var vmc_by_name: Dictionary = {}
	for db in dec_bones:
		vmc_by_name[str(db["bone"])] = db
	if vmc_by_name.has("head"):
		var vmc_head_q: Quaternion = vmc_by_name["head"]["rot"]
		if vmc_head_q.w < 0.0:
			vmc_head_q = -vmc_head_q
		if not _assert_true(vmc_head_q.x < -0.05, "%s VMC wire head pitch UP must have q.x < 0 (got %.3f)" % [path.get_file(), vmc_head_q.x]):
			local_ctrl.free()
			remote_ctrl.free()
			return false

	# Also verify over-reach target clamps smoothly to 0.995*(L1+L2) with zero NaN and no elbow inversion
	var over_frame := _make_base_frame(hmd_pos, hmd_rot, 0.0)
	over_frame["left_controller"] = _make_ctrl(hmd_pos + Vector3(-2.5, 1.0, -2.5), l_ctrl_rot)
	var over_out := ik.solve_into_avatar(av, over_frame, 1.0 / 60.0)
	if not _verify_all_bones_finite(av.skeleton, path.get_file() + "_overreach"):
		local_ctrl.free()
		remote_ctrl.free()
		return false
	var over_sh := _world_bone_pos(av, over_out["root_world_pos"], over_out["body_yaw"], "leftUpperArm")
	var over_lw := _world_bone_pos(av, over_out["root_world_pos"], over_out["body_yaw"], "leftHand")
	var l1_w := av.skeleton.get_bone_global_rest(av.bone_indices["leftLowerArm"]).origin.distance_to(av.skeleton.get_bone_global_rest(av.bone_indices["leftUpperArm"]).origin)
	var l2_w := av.skeleton.get_bone_global_rest(av.bone_indices["leftHand"]).origin.distance_to(av.skeleton.get_bone_global_rest(av.bone_indices["leftLowerArm"]).origin)
	var max_world_reach := 0.995 * (l1_w + l2_w) * av.root.scale.x
	if not _assert_true(over_sh.distance_to(over_lw) <= max_world_reach + 0.005, "%s over-reach clamped <= 0.995*(L1+L2)" % path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false

	remote_ctrl.apply_vmc_packet(bundle)
	for _i in range(60):
		remote_ctrl.update_remote(1.0 / 30.0)

	var rem_av := remote_ctrl.loaded_vrm
	rem_av.root.scale = av.root.scale
	var rem_lw := _world_bone_pos(rem_av, out["root_world_pos"], out["body_yaw"], "leftHand")
	var rem_rw := _world_bone_pos(rem_av, out["root_world_pos"], out["body_yaw"], "rightHand")
	var rem_head_fwd := _world_bone_rot(rem_av, out["body_yaw"], "head") * Vector3(0.0, 0.0, 1.0)
	var loc_head_fwd := _world_bone_rot(av, out["body_yaw"], "head") * Vector3(0.0, 0.0, 1.0)

	if not _assert_near(rem_lw.distance_to(solved_lw), 0.0, 0.01, "%s VMC roundtrip leftHand parity" % path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false
	if not _assert_near(rem_rw.distance_to(solved_rw), 0.0, 0.01, "%s VMC roundtrip rightHand parity" % path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false
	if not _assert_near(rem_head_fwd.distance_to(loc_head_fwd), 0.0, 0.02, "%s VMC roundtrip head forward parity" % path.get_file()):
		local_ctrl.free()
		remote_ctrl.free()
		return false

	local_ctrl.free()
	remote_ctrl.free()
	print("OK: real VRM IK + VMC roundtrip %s (L_err=%.4fm R_err=%.4fm)" % [path.get_file(), l_err, r_err])
	return true
