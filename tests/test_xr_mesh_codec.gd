extends SceneTree

const XrMeshCodecScript = preload("res://src/world/XrMeshCodec.gd")
const XrMeshWorldScript = preload("res://src/world/XrMeshWorld.gd")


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
	if not _test_binary_encode_decode_and_zlib():
		return
	if not _test_malformed_inputs():
		return
	if not _test_semantic_clustering():
		return
	if not _test_xr_mesh_world_jolt_collider():
		return
	if not _test_xr_mesh_world_multibatch_and_epoch_reset():
		return
	if not _test_xr_mesh_world_async_dedupe_lazy_wireframe_and_pool():
		return
	_benchmark_xr_mesh_pipeline()
	print("ALL XrMeshCodec & XrMeshWorld TESTS PASSED")
	quit(0)


func _test_binary_encode_decode_and_zlib() -> bool:
	# Small payload + large compressible payload to test zlib RFC 1950 header (0x78)
	var verts_mm := PackedInt32Array([0, 0, 0, 1000, 0, 0, 0, 1500, 0, -500, 250, -300])
	var indices := PackedInt32Array([0, 1, 2, 0, 2, 3])
	var wall_id := XrMeshCodecScript.xr_semantic_id("WALL")
	var win_id := XrMeshCodecScript.xr_semantic_id("WINDOW")
	var door_id := XrMeshCodecScript.xr_semantic_id("DOOR")
	var semantics := PackedByteArray([wall_id, wall_id, win_id, door_id])

	var b64 := XrMeshCodecScript.encode_payload(verts_mm, indices, semantics, true)
	var dec := XrMeshCodecScript.decode_payload(b64)
	if not _assert_true(bool(dec.get("ok", false)), "decode failed: " + str(dec.get("error", ""))):
		return false
	if not _assert_true(int(dec["vertex_count"]) == 4, "vertex_count mismatch"):
		return false
	if not _assert_true(int(dec["index_count"]) == 6, "index_count mismatch"):
		return false
	var pos: PackedVector3Array = dec["positions"]
	if not _assert_near(pos[1].x, 1.0, 1e-5, "pos[1].x"):
		return false
	if not _assert_near(pos[2].y, 1.5, 1e-5, "pos[2].y"):
		return false
	if not _assert_near(pos[3].z, -0.3, 1e-5, "pos[3].z"):
		return false
	var dec_sem: PackedByteArray = dec["semantics"]
	if not _assert_true(dec_sem.size() == 4 and dec_sem[2] == win_id and dec_sem[3] == door_id, "semantics roundtrip mismatch"):
		return false

	# Compressible 32-vertex mesh to verify ZLIB flag + 0x78 header byte for cross-engine Three.js fflate compat
	var big_verts := PackedInt32Array()
	var big_idx := PackedInt32Array()
	var big_sem := PackedByteArray()
	for i in range(32):
		big_verts.append(i * 100)
		big_verts.append(0)
		big_verts.append(0)
		big_sem.append(wall_id)
	for i in range(30):
		big_idx.append(i)
		big_idx.append(i + 1)
		big_idx.append(i + 2)
	var big_b64 := XrMeshCodecScript.encode_payload(big_verts, big_idx, big_sem, true)
	var big_raw := Marshalls.base64_to_raw(big_b64)
	if not _assert_true((big_raw[6] & XrMeshCodecScript.XR_MESH_FLAG_ZLIB) != 0, "expected ZLIB flag on compressible payload"):
		return false
	if not _assert_true(big_raw[7] == 0x78, "expected RFC 1950 zlib header 0x78, got 0x%02x" % big_raw[7]):
		return false
	var big_dec := XrMeshCodecScript.decode_payload(big_b64)
	if not _assert_true(bool(big_dec.get("ok", false)) and int(big_dec["vertex_count"]) == 32, "zlib roundtrip failed"):
		return false

	# No-semantics + uncompressed test
	var no_sem_b64 := XrMeshCodecScript.encode_payload(verts_mm.slice(0, 9), indices.slice(0, 3), PackedByteArray(), false)
	var no_sem_dec := XrMeshCodecScript.decode_payload(no_sem_b64)
	if not _assert_true(bool(no_sem_dec.get("ok", false)) and not bool(no_sem_dec["has_semantics"]), "no_sem roundtrip failed"):
		return false
	if not _assert_true(XrMeshCodecScript.xr_semantic_code(24) == "STAIRWAY", "STAIRWAY code mismatch"):
		return false
	return true


func _test_malformed_inputs() -> bool:
	if not _assert_true(not bool(XrMeshCodecScript.decode_payload("").get("ok", false)), "empty should fail"):
		return false
	if not _assert_true(not bool(XrMeshCodecScript.decode_payload("not@base64!").get("ok", false)), "invalid b64 should fail"):
		return false
	var raw := PackedByteArray()
	raw.resize(10)
	raw[0] = 3
	raw[1] = 0
	raw[2] = 3
	raw[3] = 0
	raw[4] = 0
	raw[5] = 0
	raw[6] = 0
	var trunc_b64 := Marshalls.raw_to_base64(raw)
	if not _assert_true(not bool(XrMeshCodecScript.decode_payload(trunc_b64).get("ok", false)), "truncated should fail"):
		return false
	return true


func _test_semantic_clustering() -> bool:
	if not _assert_true(XrMeshCodecScript.resolve_triangle_semantic_id(3, 5, 3) == 3, "majority 3"):
		return false
	if not _assert_true(XrMeshCodecScript.resolve_triangle_semantic_id(0, 4, 4) == 4, "majority 4"):
		return false
	if not _assert_true(XrMeshCodecScript.resolve_triangle_semantic_id(0, 5, 3) == 5, "first nonzero 5"):
		return false

	var table_id := XrMeshCodecScript.xr_semantic_id("TABLE")
	var lamp_id := XrMeshCodecScript.xr_semantic_id("LAMP")
	var unknown_id := XrMeshCodecScript.xr_semantic_id("UNKNOWN")

	var p1 := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-500, 0, -400, 500, 0, -400, 500, 0, 400, -500, 0, 400, 0, 200, 0, 200, 200, 0, 0, 400, 0]),
		PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6]),
		PackedByteArray([table_id, table_id, table_id, table_id, lamp_id, lamp_id, lamp_id])
	)
	var p2 := XrMeshCodecScript.encode_payload(
		PackedInt32Array([500, 0, -400, 1100, 0, -400, 1100, 0, 400, 500, 0, 400, -1000, 0, -1000, -500, 0, -1000, -500, 0, -500]),
		PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6]),
		PackedByteArray([table_id, table_id, table_id, table_id, unknown_id, unknown_id, unknown_id])
	)

	var entries := [
		{"raw": {"id": "c1", "transform": {"pos": [0, 0.75, 0], "rot": [0, 0, 0, 1]}}, "decoded": XrMeshCodecScript.decode_payload(p1)},
		{"raw": {"id": "c2", "transform": {"pos": [0, 0.75, 0], "rot": [0, 0, 0, 1]}}, "decoded": XrMeshCodecScript.decode_payload(p2)},
	]
	var clusters := XrMeshCodecScript.cluster_semantic_labels(entries, 0.25)
	if not _assert_true(clusters.size() == 1, "expected 1 merged TABLE cluster, got %d" % clusters.size()):
		return false
	if not _assert_true(str(clusters[0]["semantics"]) == "TABLE", "expected TABLE cluster"):
		return false
	if not _assert_true(float(clusters[0]["area"]) > 1.2, "expected merged area > 1.2m2"):
		return false
	if not _assert_near((clusters[0]["centroid"] as Vector3).y, 0.75, 1e-3, "cluster centroid y"):
		return false
	return true


func _test_xr_mesh_world_jolt_collider() -> bool:
	var floor_id := XrMeshCodecScript.xr_semantic_id("FLOOR")
	var win_id := XrMeshCodecScript.xr_semantic_id("WINDOW")
	var door_id := XrMeshCodecScript.xr_semantic_id("DOOR")

	# 1 floor tri + 1 window tri + 1 door tri (9 verts, 9 indices -> window & door excluded from Jolt collider!)
	var verts_mm := PackedInt32Array([
		-1000, 0, -1000, 1000, 0, -1000, 0, 0, 1000, # FLOOR
		0, 500, 0, 1000, 500, 0, 500, 1500, 0, # WINDOW
		2000, 0, 0, 2800, 0, 0, 2400, 2000, 0, # DOOR
	])
	var indices := PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7, 8])
	var sem := PackedByteArray([floor_id, floor_id, floor_id, win_id, win_id, win_id, door_id, door_id, door_id])
	var payload := XrMeshCodecScript.encode_payload(verts_mm, indices, sem, true)

	var world := XrMeshWorldScript.new()
	root.add_child(world)
	var count := world.apply_sync({
		"revision": 1,
		"reset": true,
		"meshUpserts": [{
			"id": "room_chunk_1",
			"transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]},
			"payloadB64": payload,
		}],
	})
	if not _assert_true(count == 1, "expected 1 chunk"):
		return false

	var chunk_entry: Variant = world.chunks.get("room_chunk_1", null)
	if not _assert_true(chunk_entry != null and chunk_entry.collision_shape != null, "missing Jolt ConcavePolygonShape3D"):
		return false
	var shape := chunk_entry.collision_shape.shape as ConcavePolygonShape3D
	if not _assert_true(shape != null, "collision shape is not ConcavePolygonShape3D"):
		return false
	# 1 collidable triangle (FLOOR only; WINDOW and DOOR excluded) => 3 face vertices
	if not _assert_true(shape.get_faces().size() == 3, "expected 3 collision face verts (window & door excluded), got %d" % shape.get_faces().size()):
		return false
	if not _assert_true(world.get_cluster_label_count() >= 1, "expected >=1 cluster label created"):
		return false

	world.set_wireframe_enabled(true)
	if not _assert_true(chunk_entry.wireframe_inst != null and chunk_entry.wireframe_inst.visible, "wireframe should become visible"):
		return false
	world.set_labels_visible(false)
	world.apply_sync({"revision": 2, "meshRemoved": ["room_chunk_1"]})
	if not _assert_true(world.get_chunk_count() == 0, "expected 0 chunks after meshRemoved"):
		return false

	world.queue_free()
	return true


func _test_xr_mesh_world_multibatch_and_epoch_reset() -> bool:
	var floor_id := XrMeshCodecScript.xr_semantic_id("FLOOR")
	var wall_id := XrMeshCodecScript.xr_semantic_id("WALL")

	var p_floor := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-1500, 0, -1500, 1500, 0, -1500, 1500, 0, 1500, -1500, 0, 1500]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([floor_id, floor_id, floor_id, floor_id]),
		true
	)
	var p_wall := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-1000, 0, -1500, 1000, 0, -1500, 1000, 2000, -1500, -1000, 2000, -1500]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([wall_id, wall_id, wall_id, wall_id]),
		true
	)

	var world := XrMeshWorldScript.new()
	root.add_child(world)

	# Batch 0 of 2 (deferred label rebuild because is_inside_tree() && batch_count > 1)
	var c0 := world.apply_sync({
		"revision": 1,
		"worldEpoch": 1,
		"batchIndex": 0,
		"batchCount": 2,
		"totalChunks": 2,
		"reset": true,
		"meshUpserts": [{
			"id": "anchor-1#0",
			"transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]},
			"payloadB64": p_floor,
		}],
	})
	if not _assert_true(c0 == 1 and world.get_expected_chunk_count() == 2, "expected batch 0 count=1 expected=2"):
		world.queue_free()
		return false

	# Batch 1 of 2 (final batch rebuilds labels immediately)
	var c1 := world.apply_sync({
		"revision": 1,
		"worldEpoch": 1,
		"batchIndex": 1,
		"batchCount": 2,
		"totalChunks": 2,
		"reset": false,
		"meshUpserts": [{
			"id": "anchor-1#1",
			"transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]},
			"payloadB64": p_wall,
		}],
	})
	if not _assert_true(c1 == 2 and world.get_expected_chunk_count() == 2, "expected batch 1 count=2 expected=2"):
		world.queue_free()
		return false
	if not _assert_true(world.get_cluster_label_count() >= 1, "expected semantic labels rebuilt on final batch"):
		world.queue_free()
		return false

	# Epoch bump from 1 -> 2 with same revision=1 and reset=false must still clear epoch 1 chunks
	var c2 := world.apply_sync({
		"revision": 1,
		"worldEpoch": 2,
		"batchIndex": 0,
		"batchCount": 1,
		"totalChunks": 1,
		"reset": false,
		"meshUpserts": [{
			"id": "anchor-2#0",
			"transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]},
			"payloadB64": p_floor,
		}],
	})
	if not _assert_true(c2 == 1 and world.chunks.has("anchor-2#0") and not world.chunks.has("anchor-1#0"), "epoch bump should clear stale chunks"):
		world.queue_free()
		return false
	if not _assert_true(world.last_world_epoch == 2 and world.get_expected_chunk_count() == 1, "expected epoch=2 and expected_total=1"):
		world.queue_free()
		return false

	world.queue_free()
	return true


func _test_xr_mesh_world_async_dedupe_lazy_wireframe_and_pool() -> bool:
	var floor_id := XrMeshCodecScript.xr_semantic_id("FLOOR")
	var wall_id := XrMeshCodecScript.xr_semantic_id("WALL")
	var table_id := XrMeshCodecScript.xr_semantic_id("TABLE")

	var p_floor := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-1500, 0, -1500, 1500, 0, -1500, 1500, 0, 1500, -1500, 0, 1500]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([floor_id, floor_id, floor_id, floor_id]),
		true
	)
	var p_wall := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-1000, 0, -1500, 1000, 0, -1500, 1000, 2000, -1500, -1000, 2000, -1500]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([wall_id, wall_id, wall_id, wall_id]),
		true
	)
	var p_table := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-600, 0, -400, 600, 0, -400, 600, 0, 400, -600, 0, 400]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([table_id, table_id, table_id, table_id]),
		true
	)

	var world := XrMeshWorldScript.new()
	world.async_streaming_enabled = true
	root.add_child(world)

	# 1. Enqueue 2 chunks asynchronously; apply_sync returns immediately without blocking main thread
	var sync_cnt := world.apply_sync({
		"revision": 1,
		"worldEpoch": 1,
		"totalChunks": 2,
		"reset": true,
		"meshUpserts": [
			{"id": "c-floor", "transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_floor},
			{"id": "c-wall", "transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_wall},
		],
	})
	if not _assert_true(sync_cnt == 0 and world.has_pending_work(), "async apply_sync should defer decode/commit"):
		world.queue_free()
		return false

	world.flush_async_work()
	if not _assert_true(world.get_chunk_count() == 2 and not world.has_pending_work(), "flush_async_work should commit 2 chunks"):
		world.queue_free()
		return false

	# Lazy wireframe: disabled by default, so wireframe_inst is not built until toggled on
	var floor_entry: Variant = world.chunks.get("c-floor", null)
	if not _assert_true(floor_entry != null and floor_entry.wireframe_inst == null, "wireframe should not be built when disabled"):
		world.queue_free()
		return false
	world.set_wireframe_enabled(true)
	if not _assert_true(floor_entry.wireframe_inst != null and floor_entry.wireframe_inst.visible, "wireframe should build lazily on toggle"):
		world.queue_free()
		return false
	world.set_wireframe_enabled(false)

	# 2. Identical upsert should be skipped with zero queued work
	world.apply_sync({
		"revision": 2,
		"worldEpoch": 1,
		"meshUpserts": [
			{"id": "c-floor", "transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_floor},
		],
	})
	if not _assert_true(not world.has_pending_work(), "identical chunk upsert should be skipped without queueing worker"):
		world.queue_free()
		return false

	# 3. Transform-only update updates root position & sem_summary in place without decode worker
	var orig_solid_inst: Variant = floor_entry.solid_inst
	world.apply_sync({
		"revision": 3,
		"worldEpoch": 1,
		"meshUpserts": [
			{"id": "c-floor", "transform": {"pos": [0, 0.5, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_floor},
		],
	})
	if not _assert_true(not world.has_pending_work(), "transform-only upsert should not queue decode worker"):
		world.queue_free()
		return false
	if not _assert_near(floor_entry.root.position.y, 0.5, 1e-5, "transform-only position updated") or not _assert_true(floor_entry.solid_inst == orig_solid_inst, "solid_inst reused in place"):
		world.queue_free()
		return false

	# 4. Epoch bump cancels in-flight queued work from previous epoch and pools labels cleanly
	world.apply_sync({
		"revision": 4,
		"worldEpoch": 1,
		"meshUpserts": [
			{"id": "stale-chunk", "transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_table},
		],
	})
	world.apply_sync({
		"revision": 1,
		"worldEpoch": 2,
		"totalChunks": 1,
		"meshUpserts": [
			{"id": "epoch2-table", "transform": {"pos": [0, 0.75, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_table},
		],
	})
	world.flush_async_work()
	if not _assert_true(world.get_chunk_count() == 1 and world.chunks.has("epoch2-table") and not world.chunks.has("stale-chunk"), "epoch bump should discard stale in-flight chunks"):
		world.queue_free()
		return false
	if not _assert_true(world.get_cluster_label_count() == 1, "pooled label count should shrink to 1 after epoch bump"):
		world.queue_free()
		return false

	world.queue_free()
	return true


func _benchmark_xr_mesh_pipeline() -> void:
	var floor_id := XrMeshCodecScript.xr_semantic_id("FLOOR")
	var wall_id := XrMeshCodecScript.xr_semantic_id("WALL")
	var payloads: Array[String] = []
	for k in range(10):
		var verts := PackedInt32Array()
		var idx := PackedInt32Array()
		var sem := PackedByteArray()
		var grid := 12
		for r in range(grid):
			for c in range(grid):
				verts.append((c - grid / 2) * 250 + k * 200)
				verts.append(0)
				verts.append((r - grid / 2) * 250)
				sem.append(floor_id if (r % 2 == 0) else wall_id)
		for r in range(grid - 1):
			for c in range(grid - 1):
				var v0 := r * grid + c
				var v1 := v0 + 1
				var v2 := v0 + grid
				var v3 := v2 + 1
				idx.append(v0); idx.append(v1); idx.append(v2)
				idx.append(v1); idx.append(v3); idx.append(v2)
		payloads.append(XrMeshCodecScript.encode_payload(verts, idx, sem, true))

	var upserts: Array = []
	for k in range(10):
		upserts.append({
			"id": "bench_%d" % k,
			"transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]},
			"payloadB64": payloads[k],
		})

	var world := XrMeshWorldScript.new()
	world.async_streaming_enabled = true
	root.add_child(world)

	var t0 := Time.get_ticks_usec()
	world.apply_sync({"revision": 1, "worldEpoch": 1, "totalChunks": 10, "reset": true, "meshUpserts": upserts})
	var enqueue_usec := Time.get_ticks_usec() - t0
	world.flush_async_work()
	var total_usec := Time.get_ticks_usec() - t0
	print("[XR Benchmark] 10 chunks (2420 tris): main-thread apply_sync=%d us, total flush=%d us" % [enqueue_usec, total_usec])
	world.queue_free()
