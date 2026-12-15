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
	if not _test_gait_hysteresis_and_slow_walk():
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


func _test_gait_hysteresis_and_slow_walk() -> bool:
	var anim := CharacterAnimatorScript.new()

	# 1. Hysteresis prevents idle <-> walk chatter around 0.20 m/s
	var s0 := anim.update(null, Vector3(0.0, 0.9, 0.0), 0.016, {"move_speed": 0.0, "is_grounded": true, "posture": "stand"})
	if not _assert_true(s0 == "idle", "expected initial idle"):
		return false
	var s1 := anim.update(null, Vector3(0.0, 0.9, 0.0), 0.016, {"move_speed": 0.20, "is_grounded": true, "posture": "stand"})
	if not _assert_true(s1 == "idle", "0.20 m/s from idle must stay idle due to start threshold 0.28"):
		return false
	var s2 := anim.update(null, Vector3(0.0, 0.9, 0.0), 0.016, {"move_speed": 1.2, "is_grounded": true, "posture": "stand"})
	if not _assert_true(s2 == "walk", "1.2 m/s must enter walk"):
		return false
	var s3 := anim.update(null, Vector3(0.0, 0.9, 0.0), 0.016, {"move_speed": 0.20, "is_grounded": true, "posture": "stand"})
	if not _assert_true(s3 == "walk", "0.20 m/s while already walking must stay walk due to stop threshold 0.14"):
		return false

	# Advance walk phase, briefly pause (< 0.45s), then resume -> gait phase continues instead of resetting to 0
	for _i in range(15):
		anim.update(null, Vector3(0.0, 0.9, 0.0), 0.02, {"move_speed": 2.4, "is_grounded": true, "posture": "stand"})
	var phase_before_pause := anim.state_phase
	if not _assert_true(phase_before_pause > 1.0, "walk phase should advance"):
		return false
	for _i in range(5):
		anim.update(null, Vector3(0.0, 0.9, 0.0), 0.02, {"move_speed": 0.0, "is_grounded": true, "posture": "stand"})
	var s_resume := anim.update(null, Vector3(0.0, 0.9, 0.0), 0.02, {"move_speed": 2.4, "is_grounded": true, "posture": "stand"})
	if not _assert_true(s_resume == "walk", "should resume walk after brief pause"):
		return false
	if not _assert_true(anim.state_phase >= phase_before_pause, "brief pause (<0.45s) should preserve walk gait phase instead of snapping to 0"):
		return false

	# 2. Slow walk cadence and amplitude are gentler than full 3.6 m/s walk
	var anim_slow := CharacterAnimatorScript.new()
	var anim_full := CharacterAnimatorScript.new()
	anim_slow.update(null, Vector3(0.0, 0.9, 0.0), 0.05, {"move_speed": 0.9, "is_grounded": true, "posture": "stand"})
	anim_full.update(null, Vector3(0.0, 0.9, 0.0), 0.05, {"move_speed": 3.6, "is_grounded": true, "posture": "stand"})
	if not _assert_true(anim_slow.state_phase < anim_full.state_phase * 0.8, "slow walk cadence should be slower than full walk"):
		return false

	var q_slow := {}
	var q_full := {}
	anim.evaluate_pose("walk", PI * 0.5, Vector3(0.0, 0.9, 0.0), 0.0, q_slow, 0.55)
	anim.evaluate_pose("walk", PI * 0.5, Vector3(0.0, 0.9, 0.0), 0.0, q_full, 1.0)
	var leg_slow: Quaternion = q_slow["leftUpperLeg"]
	var leg_full: Quaternion = q_full["leftUpperLeg"]
	if not _assert_true(leg_slow.angle_to(Quaternion.IDENTITY) < leg_full.angle_to(Quaternion.IDENTITY), "scaled walk wave amplitude should produce smaller stride angle"):
		return false

	return true
