class_name XrMeshWorld
extends Node3D

const XrMeshCodec = preload("res://src/world/XrMeshCodec.gd")
const XrWorldCollisionRules = preload("res://src/world/XrWorldCollisionRules.gd")

const DECODE_BATCH_SIZE: int = 4
const COMMIT_BUDGET_USEC: int = 2500
const ASYNC_LABEL_DEBOUNCE_SEC: float = 0.55

signal chunks_changed(chunk_count: int, expected_count: int)

class ChunkEntry:
	extends RefCounted
	var id: String = ""
	var raw: Dictionary = {}
	var decoded: Dictionary = {}
	var sem_summary: Dictionary = {}
	var payload_md5: String = ""
	var pos: Vector3 = Vector3.ZERO
	var rot: Quaternion = Quaternion.IDENTITY
	var root: Node3D = null
	var solid_inst: MeshInstance3D = null
	var wireframe_inst: MeshInstance3D = null
	var win_inst: MeshInstance3D = null
	var door_inst: MeshInstance3D = null
	var collision_body: StaticBody3D = null
	var collision_shape: CollisionShape3D = null
	var raw_collision_faces: PackedVector3Array = PackedVector3Array()
	var collision_face_sem_ids: PackedByteArray = PackedByteArray()
	var world_aabb: AABB = AABB()
	var min_world_y: float = 0.0
	var max_world_y: float = 0.0
	var stairway_world_tris: Array = []
	var had_stairway_filter: bool = false

var chunks: Dictionary = {} # String id -> ChunkEntry
var collision_rules: XrWorldCollisionRules = XrWorldCollisionRules.new()
var last_revision: int = 0
var last_world_epoch: int = 0
var expected_total_chunks: int = 0
var wireframe_enabled: bool = false
var labels_visible: bool = true
var collision_enabled: bool = true
var async_streaming_enabled: bool = false

var _labels_dirty: bool = false
var _labels_rebuild_delay: float = 0.0
var _labels_root: Node3D = null
var _label_pool: Array[Label3D] = []
var _active_label_count: int = 0

var _generation_id: int = 0
var _pending_jobs: Dictionary = {} # String id -> Dictionary job
var _pending_order: Array[String] = []
var _ready_commits: Array = [] # Array[Dictionary]

var _decode_task_id: int = -1
var _decode_task_results: Array = []

var _cluster_task_id: int = -1
var _cluster_task_gen: int = 0
var _cluster_task_results: Array = []

var _solid_mat: StandardMaterial3D = null
var _wireframe_mat: StandardMaterial3D = null
var _window_mat: StandardMaterial3D = null
var _door_mat: StandardMaterial3D = null


func _init() -> void:
	name = "XrMeshWorld"
	_init_materials()
	_labels_root = Node3D.new()
	_labels_root.name = "XrSemanticLabels"
	add_child(_labels_root)


func _exit_tree() -> void:
	_wait_worker_tasks()


func _init_materials() -> void:
	_solid_mat = StandardMaterial3D.new()
	_solid_mat.vertex_color_use_as_albedo = true
	_solid_mat.roughness = 0.85
	_solid_mat.metallic = 0.05
	_solid_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_wireframe_mat = StandardMaterial3D.new()
	_wireframe_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wireframe_mat.albedo_color = Color(0.2, 0.25, 0.33, 0.45)
	_wireframe_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_wireframe_mat.no_depth_test = false

	_window_mat = StandardMaterial3D.new()
	_window_mat.albedo_color = Color(0.576, 0.773, 0.992, 0.32)
	_window_mat.roughness = 0.25
	_window_mat.metallic = 0.1
	_window_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_window_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_window_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	_door_mat = StandardMaterial3D.new()
	_door_mat.albedo_color = Color(0.992, 0.729, 0.455, 0.42)
	_door_mat.roughness = 0.65
	_door_mat.metallic = 0.05
	_door_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_door_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_door_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED


func get_chunk_count() -> int:
	return chunks.size()


func get_expected_chunk_count() -> int:
	return expected_total_chunks


func get_cluster_label_count() -> int:
	return _active_label_count


func get_fallback_floor_y() -> float:
	return collision_rules.get_fallback_floor_y()


func is_cleared_by_stairway(x: float, y: float, z: float, for_global_zero_floor: bool = false) -> bool:
	return collision_rules.is_cleared_by_stairway(x, y, z, for_global_zero_floor)


func has_pending_work() -> bool:
	return (
		_decode_task_id != -1
		or not _pending_order.is_empty()
		or not _ready_commits.is_empty()
	)


func flush_pending_labels() -> void:
	if _cluster_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_cluster_task_id)
		_cluster_task_id = -1
		if _cluster_task_gen == _generation_id:
			_apply_cluster_labels(_cluster_task_results)
		_cluster_task_results = []
	if _labels_dirty:
		_labels_dirty = false
		_labels_rebuild_delay = 0.0
		_rebuild_cluster_labels()


func flush_async_work() -> void:
	if _decode_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_decode_task_id)
		_decode_task_id = -1
		_ingest_decode_results(_decode_task_results)
		_decode_task_results = []

	while not _pending_order.is_empty():
		var batch := _pop_decode_batch(_pending_order.size())
		if batch.is_empty():
			break
		var results := _run_decode_batch(batch, _generation_id, wireframe_enabled)
		_ingest_decode_results(results)

	var committed_any := false
	while not _ready_commits.is_empty():
		var item: Dictionary = _ready_commits.pop_front()
		if int(item.get("gen", -1)) != _generation_id:
			continue
		if _commit_decoded_chunk(item):
			committed_any = true

	if committed_any:
		_labels_dirty = true
		chunks_changed.emit(chunks.size(), expected_total_chunks)

	flush_pending_labels()


func _wait_worker_tasks() -> void:
	if _decode_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_decode_task_id)
		_decode_task_id = -1
		_decode_task_results = []
	if _cluster_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_cluster_task_id)
		_cluster_task_id = -1
		_cluster_task_results = []


func _process(delta: float) -> void:
	_poll_decode_pipeline()
	_poll_label_pipeline(delta)


func _poll_decode_pipeline() -> void:
	if _decode_task_id != -1 and WorkerThreadPool.is_task_completed(_decode_task_id):
		WorkerThreadPool.wait_for_task_completion(_decode_task_id)
		_decode_task_id = -1
		_ingest_decode_results(_decode_task_results)
		_decode_task_results = []

	if async_streaming_enabled and _decode_task_id == -1 and not _pending_order.is_empty():
		_dispatch_next_decode_task()

	if not _ready_commits.is_empty():
		var start_usec := Time.get_ticks_usec()
		var committed_any := false
		var committed_count := 0
		while not _ready_commits.is_empty():
			if committed_count > 0 and (Time.get_ticks_usec() - start_usec) >= COMMIT_BUDGET_USEC:
				break
			var item: Dictionary = _ready_commits.pop_front()
			if int(item.get("gen", -1)) != _generation_id:
				continue
			if _commit_decoded_chunk(item):
				committed_any = true
			committed_count += 1

		if committed_any:
			_labels_dirty = true
			_labels_rebuild_delay = ASYNC_LABEL_DEBOUNCE_SEC
			chunks_changed.emit(chunks.size(), expected_total_chunks)


func _poll_label_pipeline(delta: float) -> void:
	if _cluster_task_id != -1 and WorkerThreadPool.is_task_completed(_cluster_task_id):
		WorkerThreadPool.wait_for_task_completion(_cluster_task_id)
		_cluster_task_id = -1
		if _cluster_task_gen == _generation_id:
			_apply_cluster_labels(_cluster_task_results)
		_cluster_task_results = []

	if not _labels_dirty or not labels_visible:
		return

	_labels_rebuild_delay -= delta
	if _labels_rebuild_delay > 0.0:
		return

	if not async_streaming_enabled:
		flush_pending_labels()
		return

	if _cluster_task_id != -1 or _decode_task_id != -1 or not _pending_order.is_empty() or not _ready_commits.is_empty():
		return

	_labels_dirty = false
	_labels_rebuild_delay = 0.0
	_dispatch_cluster_task()


func set_wireframe_enabled(enabled: bool) -> void:
	wireframe_enabled = enabled
	for c_var in chunks.values():
		var c: ChunkEntry = c_var
		if enabled and (c.wireframe_inst == null or not is_instance_valid(c.wireframe_inst)):
			if c.root != null and is_instance_valid(c.root) and not c.decoded.is_empty():
				var wverts := XrMeshCodec.build_wireframe_verts(c.decoded)
				if not wverts.is_empty():
					_attach_wireframe_instance(c, wverts)
		if c.wireframe_inst != null and is_instance_valid(c.wireframe_inst):
			c.wireframe_inst.visible = enabled


func set_labels_visible(vis: bool) -> void:
	var was_hidden := not labels_visible
	labels_visible = vis
	if _labels_root != null:
		_labels_root.visible = vis
	if vis and was_hidden and _labels_dirty:
		_labels_rebuild_delay = 0.0
		if not async_streaming_enabled:
			flush_pending_labels()


func set_collision_enabled(enabled: bool) -> void:
	collision_enabled = enabled
	for c_var in chunks.values():
		var c: ChunkEntry = c_var
		if c.collision_shape != null and is_instance_valid(c.collision_shape):
			c.collision_shape.disabled = not enabled


func apply_sync(sync: Dictionary) -> int:
	var do_reset := bool(sync.get("reset", false))
	var rev := int(sync.get("revision", 0))
	var epoch := int(sync.get("worldEpoch", 0))
	var total_chunks := int(sync.get("totalChunks", 0))
	var batch_index := int(sync.get("batchIndex", 0))
	var batch_count := int(sync.get("batchCount", 0))
	var epoch_changed := epoch > 0 and last_world_epoch > 0 and epoch != last_world_epoch
	if do_reset or epoch_changed:
		clear()
		last_revision = rev
	elif rev > 0 and last_revision > 0 and rev < last_revision:
		return chunks.size()
	elif rev > 0:
		last_revision = rev
	if epoch > 0:
		last_world_epoch = epoch

	var expected_changed := false
	if total_chunks > 0 and expected_total_chunks != total_chunks:
		expected_total_chunks = total_chunks
		expected_changed = true

	var removed_any := false
	var removed_val: Variant = sync.get("meshRemoved", null)
	if typeof(removed_val) == TYPE_ARRAY:
		for id_var in removed_val:
			var rid := str(id_var)
			_cancel_queued_chunk(rid)
			if _remove_chunk(rid):
				removed_any = true

	var immediate_changed := removed_any
	var queued_any := false
	var upserts_val: Variant = sync.get("meshUpserts", null)
	if typeof(upserts_val) == TYPE_ARRAY:
		for ch_var in upserts_val:
			if typeof(ch_var) != TYPE_DICTIONARY:
				continue
			var ch: Dictionary = ch_var
			var id := str(ch.get("id", ""))
			if id.is_empty():
				continue
			if async_streaming_enabled:
				var st := _enqueue_upsert_async(ch)
				if st == 1:
					immediate_changed = true
				elif st == 2:
					queued_any = true
			else:
				if _upsert_chunk(ch):
					immediate_changed = true

	if async_streaming_enabled:
		if queued_any and _decode_task_id == -1 and not _pending_order.is_empty():
			_dispatch_next_decode_task()
		if immediate_changed:
			_labels_dirty = true
			_labels_rebuild_delay = ASYNC_LABEL_DEBOUNCE_SEC
		if immediate_changed or do_reset or expected_changed:
			chunks_changed.emit(chunks.size(), expected_total_chunks)
		return chunks.size()

	if immediate_changed or do_reset:
		if not labels_visible:
			_labels_dirty = true
			_labels_rebuild_delay = 0.0
		elif batch_count > 1 and batch_index < batch_count - 1 and is_inside_tree():
			_labels_dirty = true
			_labels_rebuild_delay = 0.25
		else:
			_labels_dirty = false
			_labels_rebuild_delay = 0.0
			_rebuild_cluster_labels()

	chunks_changed.emit(chunks.size(), expected_total_chunks)
	return chunks.size()


func clear() -> void:
	_generation_id += 1
	_pending_jobs.clear()
	_pending_order.clear()
	_ready_commits.clear()
	for c_var in chunks.values():
		var c: ChunkEntry = c_var
		if c.root != null and is_instance_valid(c.root):
			c.root.queue_free()
	chunks.clear()
	collision_rules.clear()
	_clear_cluster_labels()
	_labels_dirty = false
	_labels_rebuild_delay = 0.0
	last_revision = 0
	last_world_epoch = 0
	expected_total_chunks = 0
	chunks_changed.emit(0, 0)


func _remove_chunk(id: String) -> bool:
	if not chunks.has(id):
		return false
	var c: ChunkEntry = chunks[id]
	var had_stairs := collision_rules.chunk_has_stairway(id)
	var old_aabbs: Array[AABB] = collision_rules.get_stairway_headroom_aabbs() if had_stairs else ([] as Array[AABB])
	chunks.erase(id)
	collision_rules.remove_chunk(id)
	if c.root != null and is_instance_valid(c.root):
		c.root.queue_free()
	if had_stairs:
		_refresh_colliders_for_stairway_change(id, old_aabbs)
	return true


func _cancel_queued_chunk(id: String) -> void:
	_pending_jobs.erase(id)
	var o_idx := _pending_order.find(id)
	if o_idx >= 0:
		_pending_order.remove_at(o_idx)
	var r_idx := _ready_commits.size() - 1
	while r_idx >= 0:
		var item: Dictionary = _ready_commits[r_idx]
		if str(item.get("id", "")) == id:
			_ready_commits.remove_at(r_idx)
		r_idx -= 1


func _parse_chunk_transform(chunk: Dictionary) -> Dictionary:
	var pos := Vector3.ZERO
	var rot := Quaternion.IDENTITY
	var tf_raw := {}
	var tf_val: Variant = chunk.get("transform", {})
	if typeof(tf_val) == TYPE_DICTIONARY:
		var tf_dict: Dictionary = tf_val
		var p_arr: Variant = tf_dict.get("pos", null)
		var r_arr: Variant = tf_dict.get("rot", null)
		if typeof(p_arr) == TYPE_ARRAY and (p_arr as Array).size() >= 3:
			pos = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
			tf_raw["pos"] = [pos.x, pos.y, pos.z]
		if typeof(r_arr) == TYPE_ARRAY and (r_arr as Array).size() >= 4:
			rot = Quaternion(float(r_arr[0]), float(r_arr[1]), float(r_arr[2]), float(r_arr[3])).normalized()
			tf_raw["rot"] = [rot.x, rot.y, rot.z, rot.w]
	return {
		"pos": pos,
		"rot": rot,
		"xform": Transform3D(Basis(rot), pos),
		"tf_raw": tf_raw,
	}


func _try_fast_update_existing(id: String, md5_hash: String, tf_info: Dictionary) -> int:
	# Returns: 0 = needs decode/rebuild, 1 = identical skipped, 2 = transform-only updated
	if not chunks.has(id):
		return 0
	var c: ChunkEntry = chunks[id]
	if c.payload_md5 != md5_hash:
		return 0
	var pos: Vector3 = tf_info["pos"]
	var rot: Quaternion = tf_info["rot"]
	if c.pos.is_equal_approx(pos) and c.rot.is_equal_approx(rot):
		return 1
	var had_old_stairs := collision_rules.chunk_has_stairway(id)
	var old_aabbs: Array[AABB] = collision_rules.get_stairway_headroom_aabbs() if had_old_stairs else ([] as Array[AABB])
	c.pos = pos
	c.rot = rot
	c.raw = {"id": id, "transform": tf_info["tf_raw"]}
	if c.root != null and is_instance_valid(c.root):
		c.root.position = pos
		c.root.quaternion = rot
	var xform: Transform3D = tf_info["xform"]
	c.sem_summary = XrMeshCodec.build_semantic_summary(c.decoded, xform)
	var bounds := XrMeshCodec.build_world_physics_bounds(c.decoded, xform)
	c.world_aabb = bounds.get("world_aabb", AABB())
	c.min_world_y = float(bounds.get("min_world_y", 0.0))
	c.max_world_y = float(bounds.get("max_world_y", 0.0))
	c.stairway_world_tris = bounds.get("stairway_world_tris", [])
	collision_rules.upsert_chunk(id, c.min_world_y, c.max_world_y, c.stairway_world_tris)
	_rebuild_chunk_collider(c)
	if had_old_stairs or not c.stairway_world_tris.is_empty():
		_refresh_colliders_for_stairway_change(id, old_aabbs)
	return 2


func _enqueue_upsert_async(chunk: Dictionary) -> int:
	# Returns: 0 = skipped identical, 1 = transform-only updated immediately, 2 = queued decode job
	var id := str(chunk.get("id", ""))
	var payload_b64 := str(chunk.get("payloadB64", ""))
	var md5_hash := payload_b64.md5_text()
	var tf_info := _parse_chunk_transform(chunk)

	if not _pending_jobs.has(id) and not _has_ready_commit_for(id):
		var fast := _try_fast_update_existing(id, md5_hash, tf_info)
		if fast == 1:
			return 0
		if fast == 2:
			return 1

	var r_idx := _ready_commits.size() - 1
	while r_idx >= 0:
		var item: Dictionary = _ready_commits[r_idx]
		if str(item.get("id", "")) == id:
			_ready_commits.remove_at(r_idx)
		r_idx -= 1

	var already_pending := _pending_jobs.has(id)
	_pending_jobs[id] = {
		"id": id,
		"payload_b64": payload_b64,
		"md5": md5_hash,
		"pos": tf_info["pos"],
		"rot": tf_info["rot"],
		"xform": tf_info["xform"],
		"tf_raw": tf_info["tf_raw"],
	}
	if not already_pending:
		_pending_order.append(id)
	return 2


func _has_ready_commit_for(id: String) -> bool:
	for item_var in _ready_commits:
		var item: Dictionary = item_var
		if str(item.get("id", "")) == id:
			return true
	return false


func _pop_decode_batch(limit: int) -> Array:
	var batch: Array = []
	while batch.size() < limit and not _pending_order.is_empty():
		var id: String = _pending_order.pop_front()
		if not _pending_jobs.has(id):
			continue
		var job: Dictionary = _pending_jobs[id]
		_pending_jobs.erase(id)
		batch.append(job)
	return batch


static func _run_decode_batch(batch: Array, gen: int, include_wireframe: bool) -> Array:
	var results: Array = []
	results.resize(batch.size())
	for idx in range(batch.size()):
		var job: Dictionary = batch[idx]
		var dec := XrMeshCodec.decode_payload(str(job["payload_b64"]))
		if not bool(dec.get("ok", false)):
			results[idx] = {
				"ok": false,
				"id": str(job["id"]),
				"gen": gen,
				"error": str(dec.get("error", "")),
			}
			continue
		var geom := XrMeshCodec.build_chunk_geometry(dec, job["xform"], include_wireframe)
		results[idx] = {
			"ok": true,
			"id": str(job["id"]),
			"gen": gen,
			"md5": str(job["md5"]),
			"pos": job["pos"],
			"rot": job["rot"],
			"xform": job["xform"],
			"tf_raw": job["tf_raw"],
			"decoded": dec,
			"geom": geom,
		}
	return results


func _dispatch_next_decode_task() -> void:
	if _decode_task_id != -1 or _pending_order.is_empty():
		return
	var batch := _pop_decode_batch(DECODE_BATCH_SIZE)
	if batch.is_empty():
		return
	var gen := _generation_id
	var include_wire := wireframe_enabled
	_decode_task_results = []
	_decode_task_results.resize(batch.size())
	var out_ref := _decode_task_results
	_decode_task_id = WorkerThreadPool.add_task(func() -> void:
		var res := _run_decode_batch(batch, gen, include_wire)
		for i in range(res.size()):
			out_ref[i] = res[i]
	)


func _ingest_decode_results(results: Array) -> void:
	for item_var in results:
		if typeof(item_var) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_var
		if int(item.get("gen", -1)) != _generation_id:
			continue
		if not bool(item.get("ok", false)):
			push_warning("[XrMeshWorld] failed to decode mesh chunk %s: %s" % [str(item.get("id", "")), str(item.get("error", ""))])
			continue
		var cid := str(item.get("id", ""))
		if _pending_jobs.has(cid):
			# A newer upsert for the same chunk arrived while decoding.
			continue
		var r_idx := _ready_commits.size() - 1
		while r_idx >= 0:
			var existing: Dictionary = _ready_commits[r_idx]
			if str(existing.get("id", "")) == cid:
				_ready_commits.remove_at(r_idx)
			r_idx -= 1
		_ready_commits.append(item)


func _upsert_chunk(chunk: Dictionary) -> bool:
	var id := str(chunk.get("id", ""))
	var payload_b64 := str(chunk.get("payloadB64", ""))
	var md5_hash := payload_b64.md5_text()
	var tf_info := _parse_chunk_transform(chunk)

	var fast := _try_fast_update_existing(id, md5_hash, tf_info)
	if fast == 1:
		return false
	if fast == 2:
		return true

	var decoded := XrMeshCodec.decode_payload(payload_b64)
	if not bool(decoded.get("ok", false)):
		push_warning("[XrMeshWorld] failed to decode mesh chunk %s: %s" % [id, str(decoded.get("error", ""))])
		return false

	var geom := XrMeshCodec.build_chunk_geometry(decoded, tf_info["xform"], wireframe_enabled)
	return _commit_decoded_chunk({
		"ok": true,
		"id": id,
		"gen": _generation_id,
		"md5": md5_hash,
		"pos": tf_info["pos"],
		"rot": tf_info["rot"],
		"xform": tf_info["xform"],
		"tf_raw": tf_info["tf_raw"],
		"decoded": decoded,
		"geom": geom,
	})


func _build_triangle_mesh(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray = PackedColorArray()) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _attach_wireframe_instance(entry: ChunkEntry, wire_verts: PackedVector3Array) -> void:
	var wire_mesh := ArrayMesh.new()
	var w_arrays := []
	w_arrays.resize(Mesh.ARRAY_MAX)
	w_arrays[Mesh.ARRAY_VERTEX] = wire_verts
	wire_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, w_arrays)
	if entry.wireframe_inst != null and is_instance_valid(entry.wireframe_inst):
		entry.wireframe_inst.mesh = wire_mesh
		entry.wireframe_inst.visible = wireframe_enabled
	else:
		var wire_inst := MeshInstance3D.new()
		wire_inst.mesh = wire_mesh
		wire_inst.material_override = _wireframe_mat
		wire_inst.visible = wireframe_enabled
		wire_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		entry.root.add_child(wire_inst)
		entry.wireframe_inst = wire_inst


func _commit_decoded_chunk(item: Dictionary) -> bool:
	var id := str(item.get("id", ""))
	if id.is_empty():
		return false
	var decoded: Dictionary = item["decoded"]
	var geom: Dictionary = item["geom"]
	var pos: Vector3 = item["pos"]
	var rot: Quaternion = item["rot"]

	var entry: ChunkEntry
	var is_new := not chunks.has(id)
	if is_new:
		entry = ChunkEntry.new()
		entry.id = id
		var chunk_node := Node3D.new()
		chunk_node.name = "XRMesh_" + id.replace("#", "_").replace("/", "_").replace(":", "_")
		entry.root = chunk_node
		chunks[id] = entry
		add_child(chunk_node)
	else:
		entry = chunks[id]
		if entry.root == null or not is_instance_valid(entry.root):
			var chunk_node := Node3D.new()
			chunk_node.name = "XRMesh_" + id.replace("#", "_").replace("/", "_").replace(":", "_")
			entry.root = chunk_node
			add_child(chunk_node)

	var had_old_stairs := collision_rules.chunk_has_stairway(id)
	var old_aabbs: Array[AABB] = collision_rules.get_stairway_headroom_aabbs() if had_old_stairs else ([] as Array[AABB])

	entry.raw = {"id": id, "transform": item["tf_raw"]}
	entry.decoded = decoded
	entry.sem_summary = geom.get("sem_summary", {})
	entry.payload_md5 = str(item.get("md5", ""))
	entry.pos = pos
	entry.rot = rot
	entry.raw_collision_faces = geom["collision_faces"]
	entry.collision_face_sem_ids = geom.get("collision_face_sem_ids", PackedByteArray())
	entry.world_aabb = geom.get("world_aabb", AABB())
	entry.min_world_y = float(geom.get("min_world_y", 0.0))
	entry.max_world_y = float(geom.get("max_world_y", 0.0))
	entry.stairway_world_tris = geom.get("stairway_world_tris", [])
	entry.root.position = pos
	entry.root.quaternion = rot

	collision_rules.upsert_chunk(id, entry.min_world_y, entry.max_world_y, entry.stairway_world_tris)

	var solid_verts: PackedVector3Array = geom["solid_verts"]
	var solid_normals: PackedVector3Array = geom["solid_normals"]
	var solid_colors: PackedColorArray = geom["solid_colors"]
	if not solid_verts.is_empty():
		var solid_mesh := _build_triangle_mesh(solid_verts, solid_normals, solid_colors)
		if entry.solid_inst != null and is_instance_valid(entry.solid_inst):
			entry.solid_inst.mesh = solid_mesh
			entry.solid_inst.visible = true
		else:
			var solid_inst := MeshInstance3D.new()
			solid_inst.mesh = solid_mesh
			solid_inst.material_override = _solid_mat
			solid_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			entry.root.add_child(solid_inst)
			entry.solid_inst = solid_inst

		var wire_verts: PackedVector3Array = geom["wire_verts"]
		if wireframe_enabled and not wire_verts.is_empty():
			_attach_wireframe_instance(entry, wire_verts)
		elif entry.wireframe_inst != null and is_instance_valid(entry.wireframe_inst):
			entry.wireframe_inst.queue_free()
			entry.wireframe_inst = null
	else:
		if entry.solid_inst != null and is_instance_valid(entry.solid_inst):
			entry.solid_inst.queue_free()
			entry.solid_inst = null
		if entry.wireframe_inst != null and is_instance_valid(entry.wireframe_inst):
			entry.wireframe_inst.queue_free()
			entry.wireframe_inst = null

	var win_verts: PackedVector3Array = geom["win_verts"]
	if not win_verts.is_empty():
		var win_mesh := _build_triangle_mesh(win_verts, geom["win_normals"])
		if entry.win_inst != null and is_instance_valid(entry.win_inst):
			entry.win_inst.mesh = win_mesh
			entry.win_inst.visible = true
		else:
			var win_inst := MeshInstance3D.new()
			win_inst.mesh = win_mesh
			win_inst.material_override = _window_mat
			entry.root.add_child(win_inst)
			entry.win_inst = win_inst
	elif entry.win_inst != null and is_instance_valid(entry.win_inst):
		entry.win_inst.queue_free()
		entry.win_inst = null

	var door_verts: PackedVector3Array = geom["door_verts"]
	if not door_verts.is_empty():
		var door_mesh := _build_triangle_mesh(door_verts, geom["door_normals"])
		if entry.door_inst != null and is_instance_valid(entry.door_inst):
			entry.door_inst.mesh = door_mesh
			entry.door_inst.visible = true
		else:
			var door_inst := MeshInstance3D.new()
			door_inst.mesh = door_mesh
			door_inst.material_override = _door_mat
			entry.root.add_child(door_inst)
			entry.door_inst = door_inst
	elif entry.door_inst != null and is_instance_valid(entry.door_inst):
		entry.door_inst.queue_free()
		entry.door_inst = null

	_rebuild_chunk_collider(entry)
	if had_old_stairs or not entry.stairway_world_tris.is_empty():
		_refresh_colliders_for_stairway_change(id, old_aabbs)

	return true


func _rebuild_chunk_collider(entry: ChunkEntry) -> void:
	if entry.root == null or not is_instance_valid(entry.root):
		return
	var filtered_faces := collision_rules.filter_chunk_collision_faces(
		entry.raw_collision_faces,
		entry.collision_face_sem_ids,
		Transform3D(Basis(entry.rot), entry.pos),
		entry.world_aabb
	)
	entry.had_stairway_filter = (filtered_faces.size() != entry.raw_collision_faces.size())

	if not filtered_faces.is_empty():
		if entry.collision_shape != null and is_instance_valid(entry.collision_shape) and entry.collision_shape.shape is ConcavePolygonShape3D:
			var shape := entry.collision_shape.shape as ConcavePolygonShape3D
			shape.backface_collision = true
			shape.set_faces(filtered_faces)
			entry.collision_shape.disabled = not collision_enabled
		else:
			var body := StaticBody3D.new()
			body.name = "XRCollider"
			var col := CollisionShape3D.new()
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(filtered_faces)
			col.shape = shape
			col.disabled = not collision_enabled
			body.add_child(col)
			entry.root.add_child(body)
			entry.collision_body = body
			entry.collision_shape = col
	elif entry.collision_body != null and is_instance_valid(entry.collision_body):
		entry.collision_body.queue_free()
		entry.collision_body = null
		entry.collision_shape = null


func _refresh_colliders_for_stairway_change(changed_id: String, old_aabbs: Array[AABB]) -> void:
	var dirty_aabbs: Array[AABB] = []
	dirty_aabbs.append_array(old_aabbs)
	dirty_aabbs.append_array(collision_rules.get_stairway_headroom_aabbs())
	for c_var in chunks.values():
		var other: ChunkEntry = c_var
		if other.id == changed_id:
			continue
		if other.raw_collision_faces.is_empty():
			continue
		if other.had_stairway_filter or _aabb_intersects_any(other.world_aabb, dirty_aabbs):
			_rebuild_chunk_collider(other)


static func _aabb_intersects_any(box: AABB, aabbs: Array[AABB]) -> bool:
	for other in aabbs:
		if (
			box.position.x <= other.end.x
			and box.end.x >= other.position.x
			and box.position.y <= other.end.y
			and box.end.y >= other.position.y
			and box.position.z <= other.end.z
			and box.end.z >= other.position.z
		):
			return true
	return false


func _clear_cluster_labels() -> void:
	_active_label_count = 0
	for lbl in _label_pool:
		if is_instance_valid(lbl):
			lbl.visible = false


func _dispatch_cluster_task() -> void:
	if _cluster_task_id != -1:
		return
	if chunks.is_empty():
		_clear_cluster_labels()
		return
	var summaries: Array = []
	for c_var in chunks.values():
		var c: ChunkEntry = c_var
		if not c.sem_summary.is_empty():
			summaries.append(c.sem_summary)
	if summaries.is_empty():
		_clear_cluster_labels()
		return
	_cluster_task_gen = _generation_id
	_cluster_task_results = []
	var out_ref := _cluster_task_results
	_cluster_task_id = WorkerThreadPool.add_task(func() -> void:
		var clusters := XrMeshCodec.cluster_semantic_labels_from_summaries(summaries, 0.25)
		out_ref.append_array(clusters)
	)


func _rebuild_cluster_labels() -> void:
	if _labels_root == null or chunks.is_empty():
		_clear_cluster_labels()
		return
	_labels_root.visible = labels_visible

	var summaries: Array = []
	for c_var in chunks.values():
		var c: ChunkEntry = c_var
		if not c.sem_summary.is_empty():
			summaries.append(c.sem_summary)

	var clusters := XrMeshCodec.cluster_semantic_labels_from_summaries(summaries, 0.25)
	_apply_cluster_labels(clusters)


func _apply_cluster_labels(clusters: Array) -> void:
	if _labels_root == null:
		_active_label_count = 0
		return
	_labels_root.visible = labels_visible

	var needed := clusters.size()
	while _label_pool.size() < needed:
		var lbl := Label3D.new()
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 28
		lbl.pixel_size = 0.0038
		lbl.outline_size = 6
		lbl.outline_modulate = Color(0.06, 0.09, 0.16, 0.92)
		lbl.modulate = Color(0.97, 0.98, 1.0, 0.96)
		_labels_root.add_child(lbl)
		_label_pool.append(lbl)

	for i in range(needed):
		var cl: Dictionary = clusters[i]
		var lbl: Label3D = _label_pool[i]
		lbl.position = (cl["centroid"] as Vector3) + (cl["normal"] as Vector3) * 0.02
		lbl.text = XrMeshCodec.format_semantic_label(str(cl["semantics"]), float(cl["size_w"]), float(cl["size_h"]))
		lbl.visible = true

	for i in range(needed, _label_pool.size()):
		var lbl: Label3D = _label_pool[i]
		if is_instance_valid(lbl):
			lbl.visible = false

	_active_label_count = needed
