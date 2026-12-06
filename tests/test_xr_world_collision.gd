extends SceneTree

const XrMeshCodecScript = preload("res://src/world/XrMeshCodec.gd")
const XrMeshWorldScript = preload("res://src/world/XrMeshWorld.gd")
const XrWorldCollisionRulesScript = preload("res://src/world/XrWorldCollisionRules.gd")
const LocalPlayerControllerScript = preload("res://src/avatar/LocalPlayerController.gd")
const BotPathfinderScript = preload("res://src/bot/BotPathfinder.gd")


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
	if not _test_collision_rules_pure_math():
		return
	if not _test_collision_rules_large_slab_subdivision_and_top_landing():
		return
	if not await _test_jolt_door_window_passthrough_and_y0_fallback():
		return
	if not await _test_jolt_descending_stairway_headroom_same_and_cross_chunk():
		return
	print("ALL XrWorldCollision TESTS PASSED")
	quit(0)


func _test_collision_rules_pure_math() -> bool:
	var rules := XrWorldCollisionRulesScript.new()
	if not _assert_near(rules.get_fallback_floor_y(), 0.0, 1e-5, "empty world fallback_floor_y"):
		return false

	# Positive-only chunk keeps fallback_floor_y at 0.0
	rules.upsert_chunk("upper", 1.2, 2.5, [])
	if not _assert_near(rules.get_fallback_floor_y(), 0.0, 1e-5, "positive chunk fallback_floor_y"):
		return false

	# Descending stairway chunk from y=0 to y=-2.4 with lowest lip at -2.8
	var stair_tris := [
		{
			"a": Vector3(3.2, 0.0, 0.0),
			"b": Vector3(4.8, 0.0, 0.0),
			"c": Vector3(4.8, -2.4, -4.0),
			"ny_abs": 0.85,
			"min_x": 3.2,
			"max_x": 4.8,
			"min_y": -2.4,
			"max_y": 0.0,
			"min_z": -4.0,
			"max_z": 0.0,
		},
		{
			"a": Vector3(3.2, 0.0, 0.0),
			"b": Vector3(4.8, -2.4, -4.0),
			"c": Vector3(3.2, -2.4, -4.0),
			"ny_abs": 0.85,
			"min_x": 3.2,
			"max_x": 4.8,
			"min_y": -2.4,
			"max_y": 0.0,
			"min_z": -4.0,
			"max_z": 0.0,
		},
	]
	rules.upsert_chunk("stair", -2.8, 2.0, stair_tris)
	if not _assert_near(rules.get_fallback_floor_y(), -2.8, 1e-5, "negative chunk fallback_floor_y"):
		return false

	# Global Y=0 cleared above descending stairway (stairY = -1.2 at z = -2.0)
	if not _assert_true(rules.is_cleared_by_stairway(4.0, 0.0, -2.0, true), "Y=0 should be cleared at descending stair"):
		return false
	# Global Y=0 cleared within 0.14m edge margin outside X edge
	if not _assert_true(rules.is_cleared_by_stairway(4.90, 0.0, -2.0, true), "Y=0 should be cleared within 0.14m margin"):
		return false
	# Global Y=0 NOT cleared far outside X edge
	if not _assert_true(not rules.is_cleared_by_stairway(5.2, 0.0, -2.0, true), "Y=0 should stay solid outside stair"):
		return false
	# Global Y=0 NOT cleared once stair descends past headroom (at z = -3.8 -> stairY = -2.28 -> stairY + 2.2 = -0.08 < 0)
	if not _assert_true(not rules.is_cleared_by_stairway(4.0, 0.0, -3.8, true), "Y=0 should not be cleared once 2.2m below y=0"):
		return false

	# Headroom clearance (for_global_zero_floor = false): at z=-2.0 (stairY=-1.2), [ -1.15, +1.0 ) is cleared; >= +1.0 is NOT cleared
	if not _assert_true(rules.is_cleared_by_stairway(4.0, 0.5, -2.0, false), "overhead obstacle inside 2.2m headroom cleared"):
		return false
	if not _assert_true(not rules.is_cleared_by_stairway(4.0, 1.05, -2.0, false), "obstacle >= 2.2m above stair NOT cleared"):
		return false
	if not _assert_true(not rules.is_cleared_by_stairway(4.0, -1.22, -2.0, false), "stair surface itself NOT cleared"):
		return false

	# Removing stairway restores fallback_floor_y = 0.0
	rules.remove_chunk("stair")
	if not _assert_near(rules.get_fallback_floor_y(), 0.0, 1e-5, "after remove stair fallback_floor_y"):
		return false
	return true


func _test_collision_rules_large_slab_subdivision_and_top_landing() -> bool:
	var rules := XrWorldCollisionRulesScript.new()
	# Ascending stairway from (0, 0, 0) up to (0, 2.0, -3.0), width x=[-0.8, 0.8]
	var stair_tris := [
		{
			"a": Vector3(-0.8, 0.0, 0.0),
			"b": Vector3(0.8, 0.0, 0.0),
			"c": Vector3(0.8, 2.0, -3.0),
			"ny_abs": 0.83,
			"min_x": -0.8,
			"max_x": 0.8,
			"min_y": 0.0,
			"max_y": 2.0,
			"min_z": -3.0,
			"max_z": 0.0,
		},
		{
			"a": Vector3(-0.8, 0.0, 0.0),
			"b": Vector3(0.8, 2.0, -3.0),
			"c": Vector3(-0.8, 2.0, -3.0),
			"ny_abs": 0.83,
			"min_x": -0.8,
			"max_x": 0.8,
			"min_y": 0.0,
			"max_y": 2.0,
			"min_z": -3.0,
			"max_z": 0.0,
		},
	]
	rules.upsert_chunk("stair_up", 0.0, 2.0, stair_tris)

	# Huge single-quad (3m x 3m) 2nd floor slab at y = 2.0 spanning x=[-2, 2], z=[-3.5, -0.5]
	# Over z=[-2.4, -0.5] the slab is > 0.38m above the stairs -> should be carved out!
	# At z=[-3.5, -2.9] the slab meets the top of the stairs (within 0.38m) -> must stay walkable!
	var faces := PackedVector3Array([
		Vector3(-2.0, 2.0, -3.5), Vector3(2.0, 2.0, -0.5), Vector3(2.0, 2.0, -3.5),
		Vector3(-2.0, 2.0, -3.5), Vector3(-2.0, 2.0, -0.5), Vector3(2.0, 2.0, -0.5),
	])
	var sem_ids := PackedByteArray([XrMeshCodecScript.SEMANTIC_ID_FLOOR, XrMeshCodecScript.SEMANTIC_ID_FLOOR])
	var filtered := rules.filter_chunk_collision_faces(
		faces,
		sem_ids,
		Transform3D.IDENTITY,
		AABB(Vector3(-2.0, 1.99, -3.5), Vector3(4.0, 0.02, 3.0))
	)
	if not _assert_true(filtered.size() > 6, "expected recursive subdivision on large floor slab crossing stairwell, got %d verts" % filtered.size()):
		return false

	# Verify exterior slab triangle centroids still exist (e.g. x around -1.6) AND stairwell mid-span triangles at x=0,z=-1 were removed
	var found_exterior := false
	var found_blocked_mid_stair := false
	var found_top_landing := false
	var i := 0
	while i + 2 < filtered.size():
		var c := (filtered[i] + filtered[i + 1] + filtered[i + 2]) / 3.0
		if c.x < -1.1:
			found_exterior = true
		if absf(c.x) < 0.6 and c.z > -1.8 and c.z < -0.7:
			found_blocked_mid_stair = true
		if absf(c.x) < 0.6 and c.z < -2.85:
			found_top_landing = true
		i += 3

	if not _assert_true(found_exterior, "exterior FLOOR triangles outside stairwell must remain intact"):
		return false
	if not _assert_true(not found_blocked_mid_stair, "mid-stairwell FLOOR slab overhang (>0.38m above stair) must be cleared"):
		return false
	if not _assert_true(found_top_landing, "2nd floor top landing adjoining stair top (within 0.38m) must remain intact"):
		return false
	return true


func _test_jolt_door_window_passthrough_and_y0_fallback() -> bool:
	var table_id := XrMeshCodecScript.xr_semantic_id("TABLE")
	var door_id := XrMeshCodecScript.xr_semantic_id("DOOR")
	var win_id := XrMeshCodecScript.xr_semantic_id("WINDOW")

	var p_table := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-500, 0, -500, 500, 0, -500, 500, 0, 500, -500, 0, 500]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([table_id, table_id, table_id, table_id]),
		true
	)
	var p_door_win := XrMeshCodecScript.encode_payload(
		PackedInt32Array([
			-600, 0, 0, 600, 0, 0, 600, 2100, 0, -600, 2100, 0,
			1000, 500, 0, 2000, 500, 0, 2000, 1800, 0, 1000, 1800, 0,
		]),
		PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7]),
		PackedByteArray([door_id, door_id, door_id, door_id, win_id, win_id, win_id, win_id]),
		true
	)

	var container := Node3D.new()
	root.add_child(container)

	var world := XrMeshWorldScript.new()
	container.add_child(world)
	world.apply_sync({
		"revision": 1,
		"reset": true,
		"meshUpserts": [
			{"id": "table-only", "transform": {"pos": [3, 0.75, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_table},
			{"id": "door-win", "transform": {"pos": [0, 0, -2], "rot": [0, 0, 0, 1]}, "payloadB64": p_door_win},
		],
	})

	var dw_entry: Variant = world.chunks.get("door-win", null)
	if not _assert_true(dw_entry != null and dw_entry.collision_body == null, "DOOR + WINDOW chunk must have no static collider"):
		container.queue_free()
		return false

	var player := LocalPlayerControllerScript.new()
	player.xr_mode = true
	player.xr_has_mesh = true
	player.xr_mesh_world = world
	player.bot_control_active = true
	container.add_child(player)
	player.set_active(false)
	player.global_position = Vector3(-4.0, 1.2, 0.0)

	var nav := BotPathfinderScript.JoltBotNavWorld.new(container, [player.get_rid()])
	nav.set_xr_mode(true)
	nav.set_xr_mesh_world(world)

	await physics_frame

	# Fall over XR mesh gap: must land cleanly on global Y=0 virtual floor
	for _i in range(60):
		player._step_movement(1.0 / 60.0)
	if not _assert_near(player.global_position.y, 0.0, 0.02, "player falling in XR gap should land on global Y=0"):
		container.queue_free()
		return false
	if not _assert_true(player._virtual_grounded, "player should be virtual-grounded on global Y=0"):
		container.queue_free()
		return false

	# Bot nav ground probe at XR mesh gap should also return 0.0
	var probed := nav.probe_ground_y(-4.0, 0.5, 0.0)
	if not _assert_near(probed, 0.0, 1e-4, "BotPathfinder probe_ground_y in XR gap should return 0.0"):
		container.queue_free()
		return false

	container.queue_free()
	await process_frame
	return true


func _test_jolt_descending_stairway_headroom_same_and_cross_chunk() -> bool:
	var stair_id := XrMeshCodecScript.xr_semantic_id("STAIRWAY")
	var ceil_id := XrMeshCodecScript.xr_semantic_id("CEILING")
	var wall_id := XrMeshCodecScript.xr_semantic_id("WALL")

	var p_stair := XrMeshCodecScript.encode_payload(
		PackedInt32Array([
			-800, 0, 0, 800, 0, 0, 800, -2400, -4000, -800, -2400, -4000,
			-500, -2800, -4500, 500, -2800, -4500, 0, -2800, -5000,
		]),
		PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6]),
		PackedByteArray([stair_id, stair_id, stair_id, stair_id, wall_id, wall_id, wall_id]),
		true
	)
	# Separate overhanging ceiling chunk covering x=[2.5, 5.5], y=1.4, z=[-3.0, 0.0] (1.4m is within 2.2m above stair z=-0.5..z=-1.0)
	var p_ceil := XrMeshCodecScript.encode_payload(
		PackedInt32Array([
			-1500, 0, 0, 1500, 0, 0, 1500, 0, -3000, -1500, 0, -3000,
		]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([ceil_id, ceil_id, ceil_id, ceil_id]),
		true
	)

	var container := Node3D.new()
	root.add_child(container)
	var world := XrMeshWorldScript.new()
	container.add_child(world)

	# Out-of-order test: ceiling chunk arrives BEFORE stairway chunk!
	world.apply_sync({
		"revision": 1,
		"reset": true,
		"meshUpserts": [
			{"id": "ceil-chunk", "transform": {"pos": [4, 1.0, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_ceil},
		],
	})
	await physics_frame

	# Before stair arrives, ceiling at (4, 1.0, -0.5) blocks vertical ray
	var space := container.get_world_3d().direct_space_state
	var hit_before := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(4.0, 2.0, -0.5), Vector3(4.0, 0.2, -0.5)))
	if not _assert_true(not hit_before.is_empty(), "ceiling should block ray before stair arrives"):
		container.queue_free()
		return false

	# Now stairway chunk arrives afterwards!
	world.apply_sync({
		"revision": 2,
		"reset": false,
		"meshUpserts": [
			{"id": "stair-chunk", "transform": {"pos": [4, 0, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_stair},
		],
	})
	await physics_frame

	if not _assert_near(world.get_fallback_floor_y(), -2.8, 1e-4, "world fallbackFloorY should be -2.8"):
		container.queue_free()
		return false

	# Inside stairwell (x=4.0, z=-0.5 -> stairY=-0.3 -> stairY+2.2=1.9 > ceil y=1.0): ceiling chunk MUST be rebuilt & carved out!
	var hit_stairwell := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(4.0, 2.0, -0.5), Vector3(4.0, -1.0, -0.5)))
	if not _assert_true(not hit_stairwell.is_empty() and absf(float((hit_stairwell["position"] as Vector3).y) - (-0.3)) < 0.05, "overhanging ceiling in stairwell should be cleared so ray hits stair surface at y=-0.3, got %s" % str(hit_stairwell)):
		container.queue_free()
		return false

	# Outside stairwell (x=5.3, z=-0.5): exterior ceiling at y=1.0 MUST still collide!
	var hit_exterior := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(5.3, 2.0, -0.5), Vector3(5.3, 0.2, -0.5)))
	if not _assert_true(not hit_exterior.is_empty() and absf(float((hit_exterior["position"] as Vector3).y) - 1.0) < 0.05, "ceiling outside stairwell must remain solid at y=1.0, got %s" % str(hit_exterior)):
		container.queue_free()
		return false

	# Player walks down descending stairway past Y=0 into -Y!
	var player := LocalPlayerControllerScript.new()
	player.xr_mode = true
	player.xr_has_mesh = true
	player.xr_mesh_world = world
	player.bot_control_active = true
	container.add_child(player)
	player.set_active(false)
	player.global_position = Vector3(4.0, 0.0, 0.2)

	var nav := BotPathfinderScript.JoltBotNavWorld.new(container, [player.get_rid()])
	nav.set_xr_mode(true)
	nav.set_xr_mesh_world(world)

	await physics_frame

	for _i in range(90):
		player.push_bot_joystick_input({"moveX": 0.0, "moveZ": -1.0, "ttlMs": 500})
		player._step_movement(1.0 / 60.0)
		await physics_frame
	if not _assert_true(player.global_position.y < -1.5, "player walking down descending stairs must pass below Y=0, got y=%f" % player.global_position.y):
		container.queue_free()
		return false

	# Drop player over open negative gap (no mesh at x=-10): must stop at fallback_floor_y = -2.8
	player.teleport_to(Vector3(-10.0, -0.5, 0.0), 0.0)
	player.push_bot_joystick_input({"moveX": 0.0, "moveZ": 0.0, "ttlMs": 50})
	for _i in range(90):
		player._step_movement(1.0 / 60.0)
	if not _assert_near(player.global_position.y, -2.8, 0.03, "falling below Y=0 in gap should clamp at fallback_floor_y = -2.8"):
		container.queue_free()
		return false

	# Bot nav ground probe at mid-stairway returns negative stair height (< 0)
	var stair_probe := nav.probe_ground_y(4.0, -0.5, -1.0)
	if not _assert_near(stair_probe, -0.6, 0.05, "BotPathfinder probe_ground_y on descending stair should track -0.6"):
		container.queue_free()
		return false

	container.queue_free()
	await process_frame
	return true
