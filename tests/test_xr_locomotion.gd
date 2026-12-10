extends SceneTree

const XrLocomotionSolverScript = preload("res://src/xr/XrLocomotionSolver.gd")
const XrLocomotionFeedback3DScript = preload("res://src/xr/XrLocomotionFeedback3D.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _assert_eq(a: Variant, b: Variant, msg: String) -> bool:
	if a != b:
		_fail("%s (got=%s expected=%s)" % [msg, str(a), str(b)])
		return false
	return true


func _assert_near(a: float, b: float, eps: float, msg: String) -> bool:
	if absf(a - b) > eps:
		_fail("%s (got=%f expected=%f)" % [msg, a, b])
		return false
	return true


func _assert_vec_near(a: Vector3, b: Vector3, eps: float, msg: String) -> bool:
	if a.distance_to(b) > eps:
		_fail("%s (got=%s expected=%s)" % [msg, str(a), str(b)])
		return false
	return true


func _make_hand(
	thumb: Vector3,
	middle: Vector3,
	index: Variant = null,
	wrist: Variant = null,
	middle_meta: Variant = null,
	aim_origin: Variant = null,
	aim_forward: Variant = null,
	tracked: bool = true
) -> Dictionary:
	var joints := {}
	joints[XRHandTracker.HAND_JOINT_THUMB_TIP] = Transform3D(Basis.IDENTITY, thumb)
	joints[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP] = Transform3D(Basis.IDENTITY, middle)
	if index is Vector3:
		joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = Transform3D(Basis.IDENTITY, index)
	if wrist is Vector3:
		joints[XRHandTracker.HAND_JOINT_WRIST] = Transform3D(Basis.IDENTITY, wrist)
	if middle_meta is Vector3:
		joints[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL] = Transform3D(Basis.IDENTITY, middle_meta)
	var d := {
		"tracked": tracked,
		"joints_world": joints,
		"joints_local": {},
	}
	if aim_origin is Vector3:
		d["aim_origin"] = aim_origin
	if aim_forward is Vector3:
		d["aim_forward"] = aim_forward
	return d


func _make_ctrl(
	stick: Vector2 = Vector2.ZERO,
	aim_pos: Vector3 = Vector3(0.0, 1.1, 0.0),
	aim_rot: Quaternion = Quaternion.IDENTITY,
	ax: bool = false,
	by: bool = false,
	tracked: bool = true
) -> Dictionary:
	return {
		"tracked": tracked,
		"aim_pos": aim_pos,
		"aim_rot": aim_rot,
		"grip_pos": aim_pos,
		"grip_rot": aim_rot,
		"stick": stick,
		"trigger": 0.0,
		"grip": 0.0,
		"trigger_click": false,
		"ax_pressed": ax,
		"by_pressed": by,
		"menu_pressed": false,
	}


func _make_input(
	mode: int = XrLocomotionSolverScript.Mode.CONTINUOUS,
	dt: float = 0.02,
	hmd_pos: Vector3 = Vector3(0.0, 1.65, 0.0),
	hmd_rot: Quaternion = Quaternion.IDENTITY,
	floor_y: float = 0.0,
	left_ctrl: Dictionary = {},
	right_ctrl: Dictionary = {},
	left_hand: Dictionary = {},
	right_hand: Dictionary = {},
	enabled: bool = true
) -> Dictionary:
	return {
		"enabled": enabled,
		"dt": dt,
		"mode": mode,
		"hmd_pos": hmd_pos,
		"hmd_rot": hmd_rot,
		"floor_y": floor_y,
		"left_controller": left_ctrl if not left_ctrl.is_empty() else _make_ctrl(),
		"right_controller": right_ctrl if not right_ctrl.is_empty() else _make_ctrl(),
		"left_hand": left_hand if not left_hand.is_empty() else {"tracked": false, "joints_world": {}},
		"right_hand": right_hand if not right_hand.is_empty() else {"tracked": false, "joints_world": {}},
	}


func _init() -> void:
	if not _test_continuous_controller_stick():
		return
	if not _test_continuous_left_hand_pinch():
		return
	if not _test_right_stick_snap_turn_and_sign_convention():
		return
	if not _test_right_hand_pinch_tiered_turn_and_grace():
		return
	if not _test_teleport_controller_and_hand_and_raycast():
		return
	if not _test_disabled_and_reset():
		return
	if not _test_right_controller_jump_and_crouch():
		return
	if not _test_feedback_3d():
		return
	print("ALL XrLocomotion TESTS PASSED (8/8 suites)")
	quit(0)


func _test_continuous_controller_stick() -> bool:
	var solver := XrLocomotionSolverScript.new()
	# Deadzone
	var res := solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.05,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.10, 0.12))
	))
	if not _assert_vec_near(res["move_delta_xz"], Vector3.ZERO, 1e-6, "stick deadzone"):
		return false

	# Full forward (-Z when HMD identity)
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.05,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 1.0))
	))
	if not _assert_vec_near(res["move_delta_xz"], Vector3(0.0, 0.0, -2.2 * 0.05), 1e-5, "stick full forward"):
		return false

	# HMD rotated 90 deg left (+PI/2 around Y): forward is -X, right is -Z
	var hmd_left := Quaternion(Vector3.UP, PI * 0.5)
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.05,
		Vector3(0, 1.65, 0),
		hmd_left,
		0.0,
		_make_ctrl(Vector2(0.0, 1.0))
	))
	if not _assert_vec_near(res["move_delta_xz"], Vector3(-2.2 * 0.05, 0.0, 0.0), 1e-5, "stick forward rotated left"):
		return false

	# Stick priority over left hand pinch
	var pinch := _make_hand(Vector3(-0.2, 1.1, -0.3), Vector3(-0.2, 1.11, -0.3), Vector3(-0.2, 1.16, -0.3))
	for _i in range(4):
		res = solver.step(_make_input(
			XrLocomotionSolverScript.Mode.CONTINUOUS,
			0.02,
			Vector3(0, 1.65, 0),
			Quaternion.IDENTITY,
			0.0,
			_make_ctrl(Vector2(1.0, 0.0)),
			_make_ctrl(),
			pinch
		))
	if not _assert_vec_near(res["move_delta_xz"], Vector3(2.2 * 0.02, 0.0, 0.0), 1e-5, "stick overrides hand"):
		return false
	if not _assert_eq(res["left_hand_feedback"]["active"], false, "hand feedback suppressed when stick active"):
		return false
	return true


func _test_continuous_left_hand_pinch() -> bool:
	var solver := XrLocomotionSolverScript.new()
	# Index interference: thumb-index < 0.026 should NOT confirm
	var blocked_hand := _make_hand(
		Vector3(-0.2, 1.1, -0.3),
		Vector3(-0.2, 1.112, -0.3),
		Vector3(-0.2, 1.120, -0.3) # index dist = 0.020 < 0.026
	)
	var res := {}
	for _i in range(5):
		res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), blocked_hand))
	if not _assert_eq(res["left_hand_feedback"]["active"], false, "index clearance blocks pinch"):
		return false

	# Index strict margin: index_dist=0.0265 >= 0.026, middle_dist=0.023 -> wait middle > 0.018 anyway;
	# Test middle_dist=0.017, index_dist=0.020 -> blocked; test middle_dist=0.022? >0.018.
	# Test middle_dist=0.018, index_dist=0.022 -> blocked by strict margin (0.018+0.005=0.023 > 0.022).
	# Actually 0.022 < 0.026 too; test valid clearance: middle_dist=0.012, index_dist=0.050
	var anchor_hand := _make_hand(
		Vector3(-0.2, 1.1, -0.3),
		Vector3(-0.2, 1.112, -0.3),
		Vector3(-0.2, 1.16, -0.3)
	)
	# Needs 0.060s confirm: 2 frames * 0.02 = 0.04s -> not yet active
	for _i in range(2):
		res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), anchor_hand))
	if not _assert_eq(res["left_hand_feedback"]["active"], false, "left pinch not active before 0.060s"):
		return false

	# 3rd frame reaches 0.060s -> active, anchor set, not engaged
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), anchor_hand))
	if not _assert_eq(res["left_hand_feedback"]["active"], true, "left pinch confirmed at 0.060s"):
		return false
	if not _assert_eq(res["left_hand_feedback"]["engaged"], false, "left pinch anchor frame not engaged"):
		return false

	# Within deadzone (< 0.03m), and test hysteresis (middle_dist = 0.025 < 0.030 stays pinched!)
	var small_drag := _make_hand(
		Vector3(-0.2, 1.1, -0.32),
		Vector3(-0.2, 1.125, -0.32),
		Vector3(-0.2, 1.18, -0.32)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), small_drag))
	if not _assert_eq(res["left_hand_feedback"]["active"], true, "left pinch hysteresis keeps active"):
		return false
	if not _assert_eq(res["left_hand_feedback"]["engaged"], false, "left drag within 0.03m deadzone"):
		return false
	if not _assert_vec_near(res["move_delta_xz"], Vector3.ZERO, 1e-6, "left deadzone zero move"):
		return false

	# Drag 0.20m forward (-Z) -> >= 0.16m -> full 1.8 m/s
	var full_drag := _make_hand(
		Vector3(-0.2, 1.1, -0.50),
		Vector3(-0.2, 1.112, -0.50),
		Vector3(-0.2, 1.16, -0.50)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.05, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), full_drag))
	if not _assert_eq(res["left_hand_feedback"]["engaged"], true, "left drag engaged"):
		return false
	if not _assert_vec_near(res["move_delta_xz"], Vector3(0.0, 0.0, -1.8 * 0.05), 1e-5, "left drag full speed 1.8 m/s"):
		return false

	# Release when middle_dist >= 0.030
	var released := _make_hand(
		Vector3(-0.2, 1.1, -0.50),
		Vector3(-0.2, 1.132, -0.50),
		Vector3(-0.2, 1.18, -0.50)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), released))
	if not _assert_eq(res["left_hand_feedback"]["active"], false, "left pinch releases >= 0.030m"):
		return false
	return true


func _test_right_stick_snap_turn_and_sign_convention() -> bool:
	var solver := XrLocomotionSolverScript.new()
	# Turn right (+stick.x >= 0.65): snapped_turn_deg = +45, snap_turn_rad = -PI/4
	var res := solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2(0.8, 0.0))
	))
	if not _assert_eq(res["snapped_turn_deg"], 45, "right stick right -> +45 deg"):
		return false
	if not _assert_near(res["snap_turn_rad"], -PI * 0.25, 1e-5, "right stick right -> -PI/4 rad"):
		return false

	# Held above release (0.40 >= 0.25) -> does not re-trigger
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2(0.40, 0.0))
	))
	if not _assert_eq(res["snapped_turn_deg"], 0, "right stick schmitt hold"):
		return false

	# Re-arm below 0.25
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2(0.10, 0.0))
	))
	if not _assert_eq(res["snapped_turn_deg"], 0, "right stick rearm"):
		return false

	# Turn left (-stick.x <= -0.65): snapped_turn_deg = -45, snap_turn_rad = +PI/4
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2(-0.75, 0.0))
	))
	if not _assert_eq(res["snapped_turn_deg"], -45, "right stick left -> -45 deg"):
		return false
	if not _assert_near(res["snap_turn_rad"], PI * 0.25, 1e-5, "right stick left -> +PI/4 rad"):
		return false
	return true


func _test_right_hand_pinch_tiered_turn_and_grace() -> bool:
	var solver := XrLocomotionSolverScript.new()
	var start_hand := _make_hand(
		Vector3(0.2, 1.1, -0.3),
		Vector3(0.2, 1.115, -0.3),
		Vector3(0.2, 1.155, -0.3)
	)
	# Frame 1 (0.02s < 0.035s): confirming, anchor pending
	var res := solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, start_hand))
	if not _assert_eq(res["right_hand_feedback"]["active"], false, "right pinch confirming"):
		return false
	# Frame 2 (0.04s >= 0.035s): pinched, feedback active, preview_turn_deg=0
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, start_hand))
	if not _assert_eq(res["right_hand_feedback"]["active"], true, "right pinch confirmed"):
		return false
	if not _assert_eq(res["right_hand_feedback"]["preview_turn_deg"], 0, "right preview 0 deg"):
		return false

	# Drag +0.08m right (+X): preview +45
	var drag_r45 := _make_hand(
		Vector3(0.28, 1.1, -0.3),
		Vector3(0.28, 1.115, -0.3),
		Vector3(0.28, 1.155, -0.3)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, drag_r45))
	if not _assert_eq(res["right_hand_feedback"]["preview_turn_deg"], 45, "right drag +0.08m -> preview +45"):
		return false
	if not _assert_eq(res["right_hand_feedback"]["engaged"], true, "right drag +45 engaged"):
		return false

	# Brief tracking loss (0.04s < 0.08s grace) keeps gesture alive
	var lost_hand := {"tracked": false, "joints_world": {}}
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.04, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, lost_hand))
	if not _assert_eq(res["right_hand_feedback"]["active"], true, "tracking loss grace keeps active"):
		return false

	# Tracking returns & pinch released at +0.08m -> executes +45 turn (-PI/4 rad)
	var release_r45 := _make_hand(
		Vector3(0.28, 1.1, -0.3),
		Vector3(0.28, 1.145, -0.3), # 0.045m > 0.036m release
		Vector3(0.28, 1.18, -0.3)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, release_r45))
	if not _assert_eq(res["snapped_turn_deg"], 45, "right pinch release +45"):
		return false
	if not _assert_near(res["snap_turn_rad"], -PI * 0.25, 1e-5, "right pinch release -PI/4 rad"):
		return false

	# Test -90 deg turn (drag left -0.18m)
	for _i in range(2):
		res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, start_hand))
	var drag_l90 := _make_hand(
		Vector3(0.02, 1.1, -0.3), # delta.x = -0.18m
		Vector3(0.02, 1.115, -0.3),
		Vector3(0.02, 1.155, -0.3)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, drag_l90))
	if not _assert_eq(res["right_hand_feedback"]["preview_turn_deg"], -90, "left drag -0.18m -> preview -90"):
		return false
	var release_l90 := _make_hand(
		Vector3(0.02, 1.1, -0.3),
		Vector3(0.02, 1.145, -0.3),
		Vector3(0.02, 1.18, -0.3)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, release_l90))
	if not _assert_eq(res["snapped_turn_deg"], -90, "left pinch release -90"):
		return false
	if not _assert_near(res["snap_turn_rad"], PI * 0.5, 1e-5, "left pinch release +PI/2 rad"):
		return false

	# Test forward-dominant drag rejection (|lateral| < |forward| * 0.6)
	for _i in range(2):
		res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, start_hand))
	var forward_drag := _make_hand(
		Vector3(0.26, 1.1, -0.50), # lateral=0.06, forward=0.20 -> 0.06 < 0.20*0.6=0.12
		Vector3(0.26, 1.115, -0.50),
		Vector3(0.26, 1.155, -0.50)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, forward_drag))
	if not _assert_eq(res["right_hand_feedback"]["preview_turn_deg"], 0, "forward-heavy drag rejected"):
		return false

	# Test tracking loss exceeding 0.080s grace cancels without snapping
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.09, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), {}, lost_hand))
	if not _assert_eq(res["right_hand_feedback"]["active"], false, "long tracking loss clears right feedback"):
		return false
	if not _assert_eq(res["snapped_turn_deg"], 0, "long tracking loss does not snap turn"):
		return false
	return true


func _test_teleport_controller_and_hand_and_raycast() -> bool:
	var solver := XrLocomotionSolverScript.new()
	var aim_pos := Vector3(0.0, 1.2, 0.0)
	var aim_rot := Quaternion(Vector3.RIGHT, deg_to_rad(-10.0)) # slight downward/forward aim

	# Aim with stick >= 0.55
	var res := solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.8), aim_pos, aim_rot)
	))
	var preview: Dictionary = res["teleport_preview"]
	if not _assert_eq(preview["active"], true, "teleport preview active"):
		return false
	if not _assert_eq(preview["valid"], true, "teleport preview valid on floor_y=0"):
		return false
	if not _assert_true((preview["points"] as Array).size() >= 2, "teleport arc has points"):
		return false
	if not _assert_near((preview["target_pos"] as Vector3).y, 0.0, 1e-4, "teleport hits floor_y=0"):
		return false
	if not _assert_eq(res["teleport_executed"], false, "teleport not executed while aiming"):
		return false

	# Release stick (< 0.25) -> executes teleport
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.1), aim_pos, aim_rot)
	))
	if not _assert_eq(res["teleport_executed"], true, "teleport executed on stick release"):
		return false
	if not _assert_true(res["teleport_target"] is Vector3, "teleport_target is Vector3"):
		return false

	# Cancel with ax_pressed
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.8), aim_pos, aim_rot)
	))
	if not _assert_eq(res["teleport_preview"]["active"], true, "re-aim active"):
		return false
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.0), aim_pos, aim_rot, true, false)
	))
	if not _assert_eq(res["teleport_executed"], false, "cancel suppresses teleport execution"):
		return false

	# Custom raycast_surface_cb hitting elevated platform at y=0.8
	var cb := func(origin: Vector3, dir: Vector3, max_dist: float) -> Variant:
		var end := origin + dir * max_dist
		if origin.y >= 0.8 and end.y <= 0.8 and origin.y - end.y > 1e-5:
			var t := (origin.y - 0.8) / (origin.y - end.y)
			return origin.lerp(end, t)
		return null
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.8), aim_pos, aim_rot)
	), cb)
	if not _assert_near((res["teleport_preview"]["target_pos"] as Vector3).y, 0.8, 1e-4, "raycast_surface_cb overrides floor_y"):
		return false

	# Switching to CONTINUOUS cancels teleport aim cleanly
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.CONTINUOUS, 0.02))
	if not _assert_eq(res["teleport_executed"], false, "mode switch clears teleport aim"):
		return false

	# Left hand pinch teleport
	var tp_hand := _make_hand(
		Vector3(-0.2, 1.2, -0.3),
		Vector3(-0.2, 1.21, -0.3),
		Vector3(-0.2, 1.26, -0.3),
		Vector3(-0.2, 1.15, -0.18),
		Vector3(-0.2, 1.15, -0.25),
		Vector3(-0.2, 1.2, -0.3),
		Vector3(0.0, -0.15, -1.0).normalized()
	)
	for _i in range(3):
		res = solver.step(_make_input(XrLocomotionSolverScript.Mode.TELEPORT, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), tp_hand))
	if not _assert_eq(res["teleport_preview"]["active"], true, "hand teleport preview active"):
		return false
	if not _assert_eq(res["teleport_preview"]["valid"], true, "hand teleport preview valid"):
		return false
	var tp_hand_release := _make_hand(
		Vector3(-0.2, 1.2, -0.3),
		Vector3(-0.2, 1.24, -0.3),
		Vector3(-0.2, 1.28, -0.3)
	)
	res = solver.step(_make_input(XrLocomotionSolverScript.Mode.TELEPORT, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), tp_hand_release))
	if not _assert_eq(res["teleport_executed"], true, "hand teleport executes on release"):
		return false

	# Left hand teleport using wrist -> middle_metacarpal fallback (no aim_forward), and raycast_cb returning null -> floor_y fallback
	var null_cb := func(_o: Vector3, _d: Vector3, _m: float) -> Variant:
		return null
	var tp_hand_meta := _make_hand(
		Vector3(-0.2, 1.2, -0.3),
		Vector3(-0.2, 1.21, -0.3),
		Vector3(-0.2, 1.26, -0.3),
		Vector3(-0.2, 1.20, -0.20),
		Vector3(-0.2, 1.18, -0.30) # downward/forward -Z
	)
	for _i in range(3):
		res = solver.step(_make_input(XrLocomotionSolverScript.Mode.TELEPORT, 0.02, Vector3(0, 1.65, 0), Quaternion.IDENTITY, 0.0, _make_ctrl(), _make_ctrl(), tp_hand_meta), null_cb)
	if not _assert_eq(res["teleport_preview"]["valid"], true, "wrist->metacarpal + null cb falls back to floor_y"):
		return false
	if not _assert_near((res["teleport_preview"]["target_pos"] as Vector3).y, 0.0, 1e-4, "null cb floor_y hit"):
		return false

	# Exceeding max_horiz_dist (8.0m) marks arc invalid and does not teleport on release
	var far_arc := XrLocomotionSolverScript.solve_teleport_arc(
		Vector3(0.0, 10.0, 0.0),
		Vector3(0.0, 0.1, -1.0).normalized(),
		0.0
	)
	if not _assert_eq(far_arc["valid"], false, "arc beyond 8.0m is invalid"):
		return false
	return true


func _test_disabled_and_reset() -> bool:
	var solver := XrLocomotionSolverScript.new()
	var res := solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.9))
	))
	if not _assert_eq(res["teleport_preview"]["active"], true, "active before disable"):
		return false

	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.0)),
		_make_ctrl(),
		{},
		{},
		false
	))
	if not _assert_eq(res["teleport_executed"], false, "disabled resets without teleporting"):
		return false
	return true


func _test_feedback_3d() -> bool:
	var fb := XrLocomotionFeedback3DScript.new()
	if not _assert_eq(fb._beads.size(), 28, "28 pooled teleport beads"):
		fb.free()
		return false

	# Verify unshaded + no_depth_test=true + alpha transparency + cull_disabled on materials
	for mat in [fb._valid_arc_mat, fb._invalid_arc_mat, fb._valid_ring_mat, fb._invalid_ring_mat, fb._left_indicator._indicator_mat, fb._right_indicator._indicator_mat, fb._right_indicator._boost_halo_mat]:
		if not _assert_eq(mat.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED, "unshaded"):
			fb.free()
			return false
		if not _assert_eq(mat.no_depth_test, true, "no_depth_test=true"):
			fb.free()
			return false
		if not _assert_eq(mat.transparency, BaseMaterial3D.TRANSPARENCY_ALPHA, "alpha transparency"):
			fb.free()
			return false
		if not _assert_eq(mat.cull_mode, BaseMaterial3D.CULL_DISABLED, "cull_disabled"):
			fb.free()
			return false

	var pts: Array[Vector3] = []
	for i in range(10):
		pts.append(Vector3(0.0, 1.2 - float(i) * 0.12, -float(i) * 0.35))
	var valid_preview := {
		"active": true,
		"valid": true,
		"points": pts,
		"target_pos": pts[9],
	}
	var left_fb := {
		"active": true,
		"start_pos": Vector3(-0.2, 1.1, -0.3),
		"current_pos": Vector3(-0.2, 1.1, -0.45),
		"engaged": true,
		"preview_turn_deg": 0,
	}

	# Check all 5 turn badge tiers and boost halo
	var expected_badges := {
		0: "0°",
		-45: "← 45°",
		45: "45° →",
		-90: "←← 90°",
		90: "90° →→",
	}
	for deg in expected_badges.keys():
		var right_fb := {
			"active": true,
			"start_pos": Vector3(0.2, 1.1, -0.3),
			"current_pos": Vector3(0.38, 1.1, -0.3),
			"engaged": deg != 0,
			"preview_turn_deg": deg,
		}
		fb.sync(valid_preview, left_fb, right_fb, Vector3(0.0, 1.65, 0.0))
		if not _assert_eq(fb._right_indicator.get_active_badge_text(), expected_badges[deg], "badge text for %d" % deg):
			fb.free()
			return false
		if not _assert_eq(fb._right_indicator.is_boost_halo_visible(), absi(deg) >= 90, "boost halo for %d" % deg):
			fb.free()
			return false

	# Check arc beads visibility & material switching on invalid preview
	if not _assert_eq(fb._arc_root.visible, true, "arc root visible"):
		fb.free()
		return false
	if not _assert_eq(fb._beads[9].visible, true, "bead 9 visible"):
		fb.free()
		return false
	if not _assert_eq(fb._beads[10].visible, false, "bead 10 hidden"):
		fb.free()
		return false

	var invalid_preview := {
		"active": true,
		"valid": false,
		"points": pts,
		"target_pos": pts[9],
	}
	fb.sync(invalid_preview, left_fb, {"active": false}, Vector3(0.0, 1.65, 0.0))
	if not _assert_eq(fb._beads[0].material_override, fb._invalid_arc_mat, "invalid arc mat applied"):
		fb.free()
		return false
	if not _assert_eq(fb._inner_disc.material_override, fb._invalid_ring_mat, "invalid ring mat applied"):
		fb.free()
		return false
	if not _assert_eq(fb._right_indicator.get_active_badge_text(), "", "right badge cleared when inactive"):
		fb.free()
		return false

	# Hide all
	var empty_pts: Array[Vector3] = []
	fb.sync({"active": false, "valid": false, "points": empty_pts, "target_pos": Vector3.ZERO}, {"active": false}, {"active": false}, Vector3.ZERO)
	if not _assert_eq(fb._arc_root.visible, false, "arc root hidden"):
		fb.free()
		return false

	fb.free()
	return true


func _test_right_controller_jump_and_crouch() -> bool:
	var solver := XrLocomotionSolverScript.new()

	# 1. Right B rising edge -> jump_requested=true for one frame, no repeat while held
	var res := solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2.ZERO, Vector3.ZERO, Quaternion.IDENTITY, false, true)
	))
	if not _assert_eq(res["jump_requested"], true, "right B press emits jump_requested"):
		return false
	if not _assert_eq(res["crouch_toggle_requested"], false, "right B does not trigger crouch"):
		return false

	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2.ZERO, Vector3.ZERO, Quaternion.IDENTITY, false, true)
	))
	if not _assert_eq(res["jump_requested"], false, "holding right B does not repeat jump_requested"):
		return false

	# Release B, press A -> crouch_toggle_requested=true once
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2.ZERO, Vector3.ZERO, Quaternion.IDENTITY, true, false)
	))
	if not _assert_eq(res["crouch_toggle_requested"], true, "right A press emits crouch_toggle_requested"):
		return false

	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2.ZERO, Vector3.ZERO, Quaternion.IDENTITY, true, false)
	))
	if not _assert_eq(res["crouch_toggle_requested"], false, "holding right A does not repeat crouch_toggle_requested"):
		return false

	# Release both and check suppression when disabled (UI blocking) and while aiming teleport
	solver.step(_make_input())
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.CONTINUOUS,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(),
		_make_ctrl(Vector2.ZERO, Vector3.ZERO, Quaternion.IDENTITY, true, true),
		{},
		{},
		false
	))
	if not _assert_eq(res["jump_requested"], false, "disabled suppresses jump_requested") or not _assert_eq(res["crouch_toggle_requested"], false, "disabled suppresses crouch_toggle_requested"):
		return false

	# Teleport aiming suppression: aim teleport with left stick >= 0.55, then press B/A -> suppressed
	solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.8))
	))
	res = solver.step(_make_input(
		XrLocomotionSolverScript.Mode.TELEPORT,
		0.02,
		Vector3(0, 1.65, 0),
		Quaternion.IDENTITY,
		0.0,
		_make_ctrl(Vector2(0.0, 0.8)),
		_make_ctrl(Vector2.ZERO, Vector3.ZERO, Quaternion.IDENTITY, true, true)
	))
	if not _assert_eq(res["jump_requested"], false, "teleport aiming suppresses jump_requested") or not _assert_eq(res["crouch_toggle_requested"], false, "teleport aiming suppresses crouch_toggle_requested"):
		return false

	return true
