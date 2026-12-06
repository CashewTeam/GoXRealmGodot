class_name XrMeshWorld
extends Node3D

const XrMeshCodec = preload("res://src/world/XrMeshCodec.gd")

signal chunks_changed(chunk_count: int, expected_count: int)

class ChunkEntry:
	extends RefCounted
	var id: String = ""
	var raw: Dictionary = {}
	var decoded: Dictionary = {}
	var root: Node3D = null
	var wireframe_inst: MeshInstance3D = null
	var collision_body: StaticBody3D = null
	var collision_shape: CollisionShape3D = null

var chunks: Dictionary = {} # String id -> ChunkEntry
var last_revision: int = 0
var last_world_epoch: int = 0
var expected_total_chunks: int = 0
var wireframe_enabled: bool = false
var labels_visible: bool = true
var collision_enabled: bool = true

var _labels_dirty: bool = false
var _labels_rebuild_delay: float = 0.0
var _labels_root: Node3D = null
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
	return _labels_root.get_child_count() if _labels_root != null else 0


func flush_pending_labels() -> void:
	if _labels_dirty:
		_labels_dirty = false
		_labels_rebuild_delay = 0.0
		_rebuild_cluster_labels()


func _process(delta: float) -> void:
	if not _labels_dirty:
		return
	_labels_rebuild_delay -= delta
	if _labels_rebuild_delay <= 0.0:
		flush_pending_labels()


func set_wireframe_enabled(enabled: bool) -> void:
	wireframe_enabled = enabled
	for c_var in chunks.values():
		var c: ChunkEntry = c_var
		if c.wireframe_inst != null and is_instance_valid(c.wireframe_inst):
			c.wireframe_inst.visible = enabled


func set_labels_visible(vis: bool) -> void:
	labels_visible = vis
	if _labels_root != null:
		_labels_root.visible = vis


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
	if total_chunks > 0:
		expected_total_chunks = total_chunks

	var changed := false
	var removed_val: Variant = sync.get("meshRemoved", null)
	if typeof(removed_val) == TYPE_ARRAY:
		for id_var in removed_val:
			if _remove_chunk(str(id_var)):
				changed = true

	var upserts_val: Variant = sync.get("meshUpserts", null)
	if typeof(upserts_val) == TYPE_ARRAY:
		for ch_var in upserts_val:
			if typeof(ch_var) != TYPE_DICTIONARY:
				continue
			var ch: Dictionary = ch_var
			if str(ch.get("id", "")).is_empty():
				continue
			if _upsert_chunk(ch):
				changed = true

	if changed or do_reset:
		if batch_count > 1 and batch_index < batch_count - 1 and is_inside_tree():
			_labels_dirty = true
			_labels_rebuild_delay = 0.25
		else:
			_labels_dirty = false
			_labels_rebuild_delay = 0.0
			_rebuild_cluster_labels()

	chunks_changed.emit(chunks.size(), expected_total_chunks)
	return chunks.size()


func clear() -> void:
	for c_var in chunks.values():
		var c: ChunkEntry = c_var
		if c.root != null and is_instance_valid(c.root):
			c.root.queue_free()
	chunks.clear()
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
	chunks.erase(id)
	if c.root != null and is_instance_valid(c.root):
		c.root.queue_free()
	return true


func _upsert_chunk(chunk: Dictionary) -> bool:
	var id := str(chunk.get("id", ""))
	var decoded := XrMeshCodec.decode_payload(str(chunk.get("payloadB64", "")))
	if not bool(decoded.get("ok", false)):
		push_warning("[XrMeshWorld] failed to decode mesh chunk %s: %s" % [id, str(decoded.get("error", ""))])
		return false

	_remove_chunk(id)

	var positions: PackedVector3Array = decoded["positions"]
	var indices: PackedInt32Array = decoded["indices"]
	var has_sem: bool = bool(decoded.get("has_semantics", false))
	var semantics: PackedByteArray = decoded["semantics"]

	var solid_verts := PackedVector3Array()
	var solid_normals := PackedVector3Array()
	var solid_colors := PackedColorArray()
	var wire_verts := PackedVector3Array()
	var win_verts := PackedVector3Array()
	var win_normals := PackedVector3Array()
	var door_verts := PackedVector3Array()
	var door_normals := PackedVector3Array()
	var collision_faces := PackedVector3Array()

	var i := 0
	while i + 2 < indices.size():
		var ia := indices[i]
		var ib := indices[i + 1]
		var ic := indices[i + 2]
		i += 3

		var va := positions[ia]
		var vb := positions[ib]
		var vc := positions[ic]
		var n := (vb - va).cross(vc - va)
		if n.length_squared() > 1e-10:
			n = n.normalized()
		else:
			n = Vector3.UP

		var sem_id := 0
		if has_sem:
			sem_id = XrMeshCodec.resolve_triangle_semantic_id(semantics[ia], semantics[ib], semantics[ic])

		# Doors and openings remain walkable (excluded from static collider)
		if sem_id != XrMeshCodec.SEMANTIC_ID_DOOR and sem_id != XrMeshCodec.SEMANTIC_ID_OPENING:
			collision_faces.append(va)
			collision_faces.append(vc)
			collision_faces.append(vb)

		if sem_id == XrMeshCodec.SEMANTIC_ID_WINDOW:
			win_verts.append(va)
			win_verts.append(vc)
			win_verts.append(vb)
			win_normals.append(n)
			win_normals.append(n)
			win_normals.append(n)
		elif sem_id == XrMeshCodec.SEMANTIC_ID_DOOR:
			door_verts.append(va)
			door_verts.append(vc)
			door_verts.append(vb)
			door_normals.append(n)
			door_normals.append(n)
			door_normals.append(n)
		else:
			var col := XrMeshCodec.get_semantic_color(sem_id)
			# Note: flip winding (va, vc, vb) so front faces follow Godot counter-clockwise convention matching glTF/Three.js
			solid_verts.append(va)
			solid_verts.append(vc)
			solid_verts.append(vb)
			solid_normals.append(n)
			solid_normals.append(n)
			solid_normals.append(n)
			solid_colors.append(col)
			solid_colors.append(col)
			solid_colors.append(col)

			wire_verts.append(va)
			wire_verts.append(vb)
			wire_verts.append(vb)
			wire_verts.append(vc)
			wire_verts.append(vc)
			wire_verts.append(va)

	var chunk_node := Node3D.new()
	chunk_node.name = "XRMesh_" + id.replace("#", "_").replace("/", "_").replace(":", "_")
	var tf_val: Variant = chunk.get("transform", {})
	if typeof(tf_val) == TYPE_DICTIONARY:
		var p_arr: Variant = tf_val.get("pos", null)
		var r_arr: Variant = tf_val.get("rot", null)
		if typeof(p_arr) == TYPE_ARRAY and p_arr.size() >= 3:
			chunk_node.position = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		if typeof(r_arr) == TYPE_ARRAY and r_arr.size() >= 4:
			chunk_node.quaternion = Quaternion(float(r_arr[0]), float(r_arr[1]), float(r_arr[2]), float(r_arr[3])).normalized()

	var entry := ChunkEntry.new()
	entry.id = id
	entry.raw = chunk.duplicate(true)
	entry.decoded = decoded
	entry.root = chunk_node

	if not solid_verts.is_empty():
		var solid_mesh := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = solid_verts
		arrays[Mesh.ARRAY_NORMAL] = solid_normals
		arrays[Mesh.ARRAY_COLOR] = solid_colors
		solid_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var solid_inst := MeshInstance3D.new()
		solid_inst.mesh = solid_mesh
		solid_inst.material_override = _solid_mat
		solid_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk_node.add_child(solid_inst)

		if not wire_verts.is_empty():
			var wire_mesh := ArrayMesh.new()
			var w_arrays := []
			w_arrays.resize(Mesh.ARRAY_MAX)
			w_arrays[Mesh.ARRAY_VERTEX] = wire_verts
			wire_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, w_arrays)
			var wire_inst := MeshInstance3D.new()
			wire_inst.mesh = wire_mesh
			wire_inst.material_override = _wireframe_mat
			wire_inst.visible = wireframe_enabled
			wire_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunk_node.add_child(wire_inst)
			entry.wireframe_inst = wire_inst

	if not win_verts.is_empty():
		var win_mesh := ArrayMesh.new()
		var win_arrays := []
		win_arrays.resize(Mesh.ARRAY_MAX)
		win_arrays[Mesh.ARRAY_VERTEX] = win_verts
		win_arrays[Mesh.ARRAY_NORMAL] = win_normals
		win_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, win_arrays)
		var win_inst := MeshInstance3D.new()
		win_inst.mesh = win_mesh
		win_inst.material_override = _window_mat
		chunk_node.add_child(win_inst)

	if not door_verts.is_empty():
		var door_mesh := ArrayMesh.new()
		var door_arrays := []
		door_arrays.resize(Mesh.ARRAY_MAX)
		door_arrays[Mesh.ARRAY_VERTEX] = door_verts
		door_arrays[Mesh.ARRAY_NORMAL] = door_normals
		door_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, door_arrays)
		var door_inst := MeshInstance3D.new()
		door_inst.mesh = door_mesh
		door_inst.material_override = _door_mat
		chunk_node.add_child(door_inst)

	if not collision_faces.is_empty():
		var body := StaticBody3D.new()
		body.name = "XRCollider"
		var col := CollisionShape3D.new()
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(collision_faces)
		col.shape = shape
		col.disabled = not collision_enabled
		body.add_child(col)
		chunk_node.add_child(body)
		entry.collision_body = body
		entry.collision_shape = col

	add_child(chunk_node)
	chunks[id] = entry
	return true


func _clear_cluster_labels() -> void:
	if _labels_root == null:
		return
	for ch in _labels_root.get_children():
		_labels_root.remove_child(ch)
		ch.queue_free()


func _rebuild_cluster_labels() -> void:
	_clear_cluster_labels()
	if _labels_root == null or chunks.is_empty():
		return
	_labels_root.visible = labels_visible

	var entries: Array = []
	for c_var in chunks.values():
		var c: ChunkEntry = c_var
		entries.append({"raw": c.raw, "decoded": c.decoded})

	var clusters := XrMeshCodec.cluster_semantic_labels(entries, 0.25)
	for cl_var in clusters:
		var cl: Dictionary = cl_var
		var lbl := Label3D.new()
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 28
		lbl.pixel_size = 0.0038
		lbl.outline_size = 6
		lbl.outline_modulate = Color(0.06, 0.09, 0.16, 0.92)
		lbl.modulate = Color(0.97, 0.98, 1.0, 0.96)
		lbl.position = (cl["centroid"] as Vector3) + (cl["normal"] as Vector3) * 0.02
		lbl.text = XrMeshCodec.format_semantic_label(str(cl["semantics"]), float(cl["size_w"]), float(cl["size_h"]))
		_labels_root.add_child(lbl)
