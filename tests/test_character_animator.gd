extends SceneTree

const CharacterAnimatorScript = preload("res://src/avatar/CharacterAnimator.gd")
const VrmLoaderScript = preload("res://src/avatar/VrmLoader.gd")
const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _init() -> void:
	if not _test_states_and_transitions():
		return
	if not _test_seed_san_animation_and_vmc():
		return
	print("ALL CharacterAnimator TESTS PASSED")
	quit(0)


func _test_states_and_transitions() -> bool:
	var anim := CharacterAnimatorScript.new()
	if not _assert_true(not anim.anim_set.is_empty(), "characterAnimations.json failed to load"):
		return false

	var stand_idle := {"move_speed": 0.0, "is_sprinting": false, "is_grounded": true, "vertical_velocity": 0.0, "just_jumped": false, "just_landed": false, "posture": "stand"}
	if not _assert_true(anim.resolve_state(stand_idle, 0.016) == "idle", "expected idle"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 3.6, "is_grounded": true, "posture": "stand"}, 0.016) == "walk", "expected walk"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 6.6, "is_sprinting": true, "is_grounded": true, "posture": "stand"}, 0.016) == "run", "expected run"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 0.0, "is_grounded": false, "vertical_velocity": 5.0, "just_jumped": true, "posture": "stand"}, 0.016) == "jumpStart", "expected jumpStart"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 0.0, "is_grounded": false, "vertical_velocity": -1.0, "just_jumped": false, "posture": "stand"}, 0.016) == "jumpAir", "expected jumpAir"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 0.0, "is_grounded": true, "just_landed": true, "posture": "stand"}, 0.016) == "land", "expected land"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 0.0, "is_grounded": true, "posture": "crouch"}, 0.016) == "crouchIdle", "expected crouchIdle"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 1.9, "is_grounded": true, "posture": "crouch"}, 0.016) == "crouchWalk", "expected crouchWalk"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 0.0, "is_grounded": true, "posture": "prone"}, 0.016) == "proneIdle", "expected proneIdle"):
		return false
	if not _assert_true(anim.resolve_state({"move_speed": 1.0, "is_grounded": true, "posture": "prone"}, 0.016) == "proneCrawl", "expected proneCrawl"):
		return false

	# Hand profiles & XYZ Euler ordering sanity
	var q_out := {}
	var hp := anim.evaluate_pose("idle", 0.0, Vector3(0.0, 0.9, 0.0), 0.2, q_out)
	if not _assert_true(hp.y > 0.8 and hp.y < 1.0, "idle hips y out of range"):
		return false
	if not _assert_true(q_out.has("leftIndexProximal") and q_out.has("rightUpperArm"), "missing hand profile or arm bone"):
		return false
	return true


func _test_seed_san_animation_and_vmc() -> bool:
	var bytes := FileAccess.get_file_as_bytes("E:/github/VRMLanServer/assets/VRM/Seed-san.vrm")
	var res := VrmLoaderScript.load_vrm_from_bytes(bytes, "Seed-san.vrm", true)
	if not _assert_true(bool(res.get("ok", false)), "failed loading Seed-san.vrm"):
		return false

	var av: VrmLoaderScript.LoadedVrmAvatar = res["avatar"]
	var skel := av.skeleton
	var hips_idx: int = int(av.bone_indices["hips"])
	var rest_hips := skel.get_bone_rest(hips_idx).origin

	var anim := CharacterAnimatorScript.new()
	var st := anim.update(av, rest_hips, 0.016, {"move_speed": 0.0, "is_grounded": true, "posture": "stand", "look_pitch": 0.0})
	if not _assert_true(st == "idle", "state mismatch"):
		av.root.free()
		return false

	# Transition idle -> walk should blend smoothly and keep gait phase
	st = anim.update(av, rest_hips, 0.016, {"move_speed": 3.6, "is_grounded": true, "posture": "stand"})
	if not _assert_true(st == "walk", "expected walk transition"):
		av.root.free()
		return false
	st = anim.update(av, rest_hips, 0.016, {"move_speed": 6.6, "is_sprinting": true, "is_grounded": true, "posture": "stand"})
	if not _assert_true(st == "run", "expected run transition"):
		av.root.free()
		return false

	# Verify arms were rotated down from T-pose (normalized pose != identity)
	var l_arm_idx: int = int(av.bone_indices["leftUpperArm"])
	var p_idx := skel.get_bone_parent(l_arm_idx)
	var q_norm := OscVmcCodecScript.bone_pose_to_normalized_rot(av.rest_global_rots[p_idx], av.rest_local_rots[l_arm_idx], skel.get_bone_pose_rotation(l_arm_idx))
	if not _assert_true(q_norm.angle_to(Quaternion.IDENTITY) > 0.3, "expected leftUpperArm relaxed angle > 0.3 rad"):
		av.root.free()
		return false

	av.root.free()
	return true
