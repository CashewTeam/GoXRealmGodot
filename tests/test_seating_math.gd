extends SceneTree

const SeatingMathScript = preload("res://src/world/SeatingMath.gd")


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


func _init() -> void:
	if not _test_normalization():
		return
	if not _test_round_seats():
		return
	if not _test_side_by_side_seats():
		return
	print("ALL SeatingMath TESTS PASSED")
	quit(0)


func _test_normalization() -> bool:
	if not _assert_near(SeatingMathScript.normalize_round_radius(null), 1.125, 1e-6, "null radius"):
		return false
	if not _assert_near(SeatingMathScript.normalize_round_radius(0.0), 1.125, 1e-6, "zero radius"):
		return false
	if not _assert_near(SeatingMathScript.normalize_round_radius(0.2), 0.6, 1e-6, "min clamp"):
		return false
	if not _assert_near(SeatingMathScript.normalize_round_radius(10.0), 5.0, 1e-6, "max clamp"):
		return false
	if not _assert_near(SeatingMathScript.normalize_round_radius(2.5), 2.5, 1e-6, "valid radius"):
		return false
	if not _assert_true(SeatingMathScript.normalize_room_layout(1) == SeatingMathScript.ROOM_LAYOUT_SIDE_BY_SIDE, "layout 1"):
		return false
	if not _assert_true(SeatingMathScript.normalize_room_layout(99) == SeatingMathScript.ROOM_LAYOUT_ROUND, "layout default"):
		return false
	return true


func _test_round_seats() -> bool:
	# Seat #1: (-r, 0), faces +X (atan2(r, 0) = PI/2)
	var s1 := SeatingMathScript.compute_seat_transform(0, 1, 1.125)
	var p1: Vector3 = s1["pos"]
	var r1: Quaternion = s1["rot"]
	if not _assert_near(p1.x, -1.125, 1e-5, "round s1 x"):
		return false
	if not _assert_near(p1.z, 0.0, 1e-5, "round s1 z"):
		return false
	if not _assert_near(SeatingMathScript.extract_yaw_from_quat(r1), PI * 0.5, 1e-5, "round s1 yaw"):
		return false
	# Camera looks along -Z locally; compute_camera_yaw adds PI so camera yaw faces +X too when looking from behind,
	# wait: facing +X in player local (+Z forward) means R(yaw=+PI/2)*(0,0,1)=(1,0,0).
	# Camera looks along -Z, so R(cam_yaw)*(0,0,-1)=(1,0,0) => cam_yaw = +3*PI/2 = PI/2 + PI.
	if not _assert_near(SeatingMathScript.compute_camera_yaw_for_seat(s1), PI * 1.5, 1e-5, "round s1 cam yaw"):
		return false

	# Seat #3: (0, +r), faces -Z (atan2(0, -r) = PI)
	var s3 := SeatingMathScript.compute_seat_transform(0, 3, 2.0)
	var p3: Vector3 = s3["pos"]
	if not _assert_near(p3.x, 0.0, 1e-5, "round s3 x"):
		return false
	if not _assert_near(p3.z, 2.0, 1e-5, "round s3 z"):
		return false
	var yaw3 := SeatingMathScript.extract_yaw_from_quat(s3["rot"])
	if not _assert_near(absf(yaw3), PI, 1e-4, "round s3 yaw"):
		return false

	# Seat #8 (ring 1, slot 0): radius = 1.125 + 1.5 = 2.625
	var s8 := SeatingMathScript.compute_seat_transform(0, 8, 1.125)
	var p8: Vector3 = s8["pos"]
	if not _assert_near(p8.x, -2.625, 1e-5, "round s8 x"):
		return false
	return true


func _test_side_by_side_seats() -> bool:
	# Seat #1: row 0, slot 0 -> x=0, z=1.25, yaw=PI
	var s1 := SeatingMathScript.compute_seat_transform(1, 1)
	var p1: Vector3 = s1["pos"]
	if not _assert_near(p1.x, 0.0, 1e-5, "sbs s1 x"):
		return false
	if not _assert_near(p1.z, 1.25, 1e-5, "sbs s1 z"):
		return false
	# Seat #2: row 0, slot 1 -> x=-0.96, z=1.25
	var s2 := SeatingMathScript.compute_seat_transform(1, 2)
	var p2: Vector3 = s2["pos"]
	if not _assert_near(p2.x, -0.96, 1e-5, "sbs s2 x"):
		return false
	# Seat #9: row 1, slot 1 -> x=-0.96, z=2.45
	var s9 := SeatingMathScript.compute_seat_transform(1, 9)
	var p9: Vector3 = s9["pos"]
	if not _assert_near(p9.x, -0.96, 1e-5, "sbs s9 x"):
		return false
	if not _assert_near(p9.z, 2.45, 1e-5, "sbs s9 z"):
		return false
	return true
