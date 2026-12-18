extends SceneTree

const ServerAssets = preload("res://tests/ServerAssets.gd")

const AppStateScript = preload("res://src/autoload/AppState.gd")
const UsdWorldSceneScript = preload("res://src/world/UsdWorldScene.gd")
const LocalPlayerControllerScript = preload("res://src/avatar/LocalPlayerController.gd")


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
	call_deferred("_run_all")


func _run_all() -> void:
	if not _test_usd_world_scene_loaders():
		return
	if not _test_app_state_usd_glb_fields():
		return
	if not _test_local_player_usd_floor_clamp():
		return
	print("ALL USD WORLD TESTS PASSED")
	quit(0)


func _test_usd_world_scene_loaders() -> bool:
	var scene_node := UsdWorldSceneScript.new()
	root.add_child(scene_node)

	var cls_path := ServerAssets.path("USD/Classroom.glb")
	if FileAccess.file_exists(cls_path):
		var err := scene_node.load_glb(cls_path, Vector3(10.0, 90.0, -5.0), "hash-cls")
		if not _assert_true(err == OK, "load_glb Classroom failed: %d" % err):
			scene_node.queue_free()
			return false
		if not _assert_true(scene_node.mesh_count == 9, "Classroom mesh_count=%d expected 9" % scene_node.mesh_count):
			scene_node.queue_free()
			return false
		if not _assert_true(scene_node.collider_count >= 7 and scene_node.collider_count < scene_node.mesh_count, "Classroom should skip Sky_Dome collider, colliders=%d meshes=%d" % [scene_node.collider_count, scene_node.mesh_count]):
			scene_node.queue_free()
			return false
		if not _assert_true(scene_node.has_scene_lights, "Classroom should report has_scene_lights=true"):
			scene_node.queue_free()
			return false
		if not _assert_true(scene_node._pivot.rotation_order == EULER_ORDER_YXZ, "Pivot must use EULER_ORDER_YXZ"):
			scene_node.queue_free()
			return false
		if not _assert_true(scene_node._pivot.rotation_degrees.is_equal_approx(Vector3(10.0, 90.0, -5.0)), "Pivot rotation mismatch: %s" % str(scene_node._pivot.rotation_degrees)):
			scene_node.queue_free()
			return false

	var off_path := ServerAssets.path("USD/Office.glb")
	if FileAccess.file_exists(off_path):
		var err2 := scene_node.load_glb(off_path, Vector3(0.0, -45.0, 0.0), "hash-off")
		if not _assert_true(err2 == OK, "load_glb Office failed: %d" % err2):
			scene_node.queue_free()
			return false
		if not _assert_true(scene_node.mesh_count == 275, "Office mesh_count=%d expected 275" % scene_node.mesh_count):
			scene_node.queue_free()
			return false
		if not _assert_true(scene_node.collider_count > 200 and scene_node.has_world_geometry(), "Office should generate colliders, got %d" % scene_node.collider_count):
			scene_node.queue_free()
			return false

	scene_node.clear()
	if not _assert_true(not scene_node.has_world_geometry() and scene_node.collider_count == 0, "clear() must reset UsdWorldScene"):
		scene_node.queue_free()
		return false
	scene_node.queue_free()
	return true


func _test_app_state_usd_glb_fields() -> bool:
	var st := get_root().get_node_or_null("AppState")
	var created := false
	if st == null:
		st = AppStateScript.new()
		created = true

	st.apply_welcome({
		"playerId": 1,
		"name": "Tester",
		"seatIndex": 1,
		"roomId": 3,
		"room": {
			"roomId": 3,
			"name": "USD Classroom",
			"layoutType": 0,
			"roundRadius": 1.125,
			"worldType": 2,
			"worldAssetHash": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
			"worldAssetName": "Classroom.bundle",
			"worldAssetKind": "bundle",
			"worldGlbHash": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
			"worldGlbSize": 123456,
			"worldGlbIv": "v2c:testbox",
			"worldRotationDeg": [5.0, 90.0, -2.5],
			"maxPlayers": 7,
		},
		"players": [],
	}, "127.0.0.1:25545")

	if not _assert_true(int(st.room_world_type) == 2, "room_world_type should be 2"):
		if created: st.free()
		return false
	if not _assert_true(st.room_world_glb_hash == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "worldGlbHash mismatch"):
		if created: st.free()
		return false
	if not _assert_true(st.room_world_glb_size == 123456 and st.room_world_glb_iv == "v2c:testbox", "worldGlbSize/Iv mismatch"):
		if created: st.free()
		return false
	if not _assert_true(st.room_world_rotation_deg.is_equal_approx(Vector3(5.0, 90.0, -2.5)), "room_world_rotation_deg mismatch: %s" % str(st.room_world_rotation_deg)):
		if created: st.free()
		return false

	# Live switch to default world should clear USD fields
	st.on_ws_room_world_updated({"roomId": 3, "worldType": 0})
	if not _assert_true(int(st.room_world_type) == 0 and st.room_world_glb_hash == "" and st.room_world_rotation_deg == Vector3.ZERO, "switching away from USD must clear GLB fields"):
		if created: st.free()
		return false

	if created:
		st.free()
	else:
		st._reset_room_fields()
	return true


func _test_local_player_usd_floor_clamp() -> bool:
	var lp := LocalPlayerControllerScript.new()
	root.add_child(lp)

	# Unready USD world clamps at y=0
	lp.set_usd_world_mode(true, false, -3.0)
	lp.global_position = Vector3(1.0, -0.4, 2.0)
	lp.velocity.y = -2.0
	lp._apply_floor_safety_clamp(0.0)
	if not _assert_near(lp.global_position.y, 0.0, 0.001, "Unready USD world must clamp at y=0"):
		lp.queue_free()
		return false

	# Ready USD world allows standing on -1.2m sunken floor while clamping falls below min_y-1
	lp.set_usd_world_mode(true, true, -2.0)
	lp.global_position = Vector3(1.0, -1.2, 2.0)
	lp.velocity.y = 0.0
	lp._apply_floor_safety_clamp(-1.1)
	if not _assert_near(lp.global_position.y, -1.2, 0.001, "Ready USD world must allow standing below y=0 down to min_y"):
		lp.queue_free()
		return false

	lp.global_position = Vector3(1.0, -5.0, 2.0)
	lp.velocity.y = -4.0
	lp._apply_floor_safety_clamp(-2.5)
	if not _assert_near(lp.global_position.y, -3.0, 0.001, "Ready USD world must clamp void fall at minf(-0.5, min_y-1.0)"):
		lp.queue_free()
		return false

	lp.queue_free()
	return true
