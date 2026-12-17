extends Node3D
class_name UsdWorldScene

## Loads a companion .glb scene (converted from USD/USDZ), applies the room's
## YXZ world rotation around origin, and generates Jolt static colliders.

const SKY_NODE_KEYWORDS := ["sky", "skydome", "sky_dome", "halo", "cumuluscloud"]
const SKY_IBL_EXCLUDE_KEYWORDS := ["glass", "window", "cloud", "halo", "normal", "rough", "metal", "mask", "alpha", "backgroundgradient"]

var _pivot: Node3D = null
var _scene_root: Node3D = null

var loaded_path: String = ""
var loaded_hash: String = ""
var loaded_rotation_deg: Vector3 = Vector3.ZERO
var mesh_count: int = 0
var collider_count: int = 0
var has_scene_lights: bool = false
var floor_min_y: float = 0.0
var sky_panorama_texture: Texture2D = null
var sky_panorama_source_name: String = ""
var _sky_panorama_score: int = 0


# Godot's uncompressed runtime GLB loader uploads only the base level.
# Build the mip chain while decoding, before the texture reaches the GPU.
class QuestWorldTextures extends GLTFDocumentExtension:
	func append_file(doc: GLTFDocument, path: String, state: GLTFState) -> Error:
		# Registration is global, and Godot duplicates the extension per import.
		# Mark the world state so concurrent avatar imports keep their own loader.
		state.set_additional_data(&"quest/world_mipmaps", true)
		GLTFDocument.register_gltf_document_extension(self, true)
		var err := doc.append_from_file(path, state)
		GLTFDocument.unregister_gltf_document_extension(self)
		if err != OK:
			return err

		for material in state.get_materials():
			if not material is BaseMaterial3D:
				continue
			if material.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS:
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		return OK

	func _import_preflight(state: GLTFState, _extensions: PackedStringArray) -> Error:
		return OK if state.get_additional_data(&"quest/world_mipmaps") else ERR_SKIP

	func _parse_image_data(_state: GLTFState, data: PackedByteArray, mime_type: String, image: Image) -> Error:
		match mime_type:
			"image/jpeg":
				image.load_jpg_from_buffer(data)
			"image/png":
				image.load_png_from_buffer(data)
			_:
				return OK
		# An empty image lets Godot try its standard format detection.
		if not image.is_empty():
			return image.generate_mipmaps()
		return OK


func _init() -> void:
	name = "UsdWorldScene"
	_ensure_pivot()


func _ensure_pivot() -> void:
	if _pivot != null and is_instance_valid(_pivot):
		return
	_pivot = Node3D.new()
	_pivot.name = "UsdRotationPivot"
	_pivot.rotation_order = EULER_ORDER_YXZ
	add_child(_pivot)


func has_world_geometry() -> bool:
	return _scene_root != null and is_instance_valid(_scene_root) and collider_count > 0


func set_world_rotation_deg(rot_deg: Vector3) -> void:
	_ensure_pivot()
	loaded_rotation_deg = rot_deg
	# Matches PICO EulerAngles(pitch=x, yaw=y, roll=z) around world origin.
	_pivot.rotation_order = EULER_ORDER_YXZ
	_pivot.rotation_degrees = rot_deg
	if _scene_root != null and is_instance_valid(_scene_root):
		_recompute_world_floor_min_y()


func clear() -> void:
	if _scene_root != null and is_instance_valid(_scene_root):
		if _scene_root.get_parent() != null:
			_scene_root.get_parent().remove_child(_scene_root)
		_scene_root.queue_free()
	_scene_root = null
	loaded_path = ""
	loaded_hash = ""
	mesh_count = 0
	collider_count = 0
	has_scene_lights = false
	floor_min_y = 0.0
	sky_panorama_texture = null
	sky_panorama_source_name = ""
	_sky_panorama_score = 0


func load_glb(glb_path: String, rotation_deg: Vector3 = Vector3.ZERO, asset_hash: String = "") -> int:
	clear()
	_ensure_pivot()
	set_world_rotation_deg(rotation_deg)

	if glb_path.strip_edges().is_empty() or not FileAccess.file_exists(glb_path):
		return ERR_FILE_NOT_FOUND
	var f := FileAccess.open(glb_path, FileAccess.READ)
	if f == null or f.get_length() < 12:
		if f != null:
			f.close()
		return ERR_FILE_CORRUPT
	var magic := f.get_buffer(4)
	f.close()
	if magic.size() != 4 or magic[0] != 0x67 or magic[1] != 0x6C or magic[2] != 0x54 or magic[3] != 0x46:
		return ERR_FILE_CORRUPT

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	state.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
	var err: Error
	if OS.has_feature("quest"):
		err = QuestWorldTextures.new().append_file(doc, glb_path, state)
	else:
		err = doc.append_from_file(glb_path, state)
	if err != OK:
		return err

	var generated := doc.generate_scene(state)
	if generated == null or not (generated is Node3D):
		if generated != null:
			generated.queue_free()
		return ERR_CANT_CREATE

	_scene_root = generated as Node3D
	_pivot.add_child(_scene_root)
	loaded_path = glb_path
	loaded_hash = asset_hash

	_attach_colliders_and_inspect(_scene_root)
	_recompute_world_floor_min_y()
	return OK


static func _is_non_colliding_sky_name(node_name: String) -> bool:
	var low := node_name.to_lower()
	for kw in SKY_NODE_KEYWORDS:
		if low.contains(kw):
			return true
	return false


func _attach_colliders_and_inspect(root: Node) -> void:
	mesh_count = 0
	collider_count = 0
	has_scene_lights = false
	sky_panorama_texture = null
	sky_panorama_source_name = ""
	_sky_panorama_score = 0

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for child in cur.get_children():
			stack.append(child)

		if cur is Light3D:
			has_scene_lights = true
			continue

		if not (cur is MeshInstance3D):
			continue

		var mi := cur as MeshInstance3D
		if mi.mesh == null:
			continue
		mesh_count += 1

		# Check ancestor names too so Sky_Dome sub-meshes don't create huge sky sphere colliders.
		var is_sky := false
		var check_node: Node = mi
		while check_node != null and check_node != _pivot:
			if _is_non_colliding_sky_name(check_node.name):
				is_sky = true
				break
			check_node = check_node.get_parent()
		if is_sky:
			_try_extract_sky_texture(mi, true)
			continue
		_try_extract_sky_texture(mi, false)

		var shape := mi.mesh.create_trimesh_shape()
		if shape == null:
			continue
		var faces := shape.get_faces()
		if not _has_valid_collision_triangle(faces):
			continue
		var body := StaticBody3D.new()
		body.name = mi.name + "_Col"
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)
		collider_count += 1


static func _score_sky_ibl_name(raw_name: String, is_sky_node: bool) -> int:
	var low := raw_name.strip_edges().to_lower()
	for ex in SKY_IBL_EXCLUDE_KEYWORDS:
		if low.contains(ex):
			return 0
	if low.contains("env_ibl") or low.contains("sky_ibl") or low.contains("world_env"):
		return 1000
	if low == "sky" or low == "m_sky" or low.contains("sky_hdri") or low.contains("skybox") or low.contains("skydome") or low.contains("sky_dome") or low.contains("sky_"):
		return 300
	if is_sky_node and not low.is_empty():
		return 150
	return 0


func _try_extract_sky_texture(mi: MeshInstance3D, is_sky_node: bool) -> void:
	var mesh := mi.mesh
	if mesh == null:
		return
	var surf_count := mesh.get_surface_count()
	for s in range(surf_count):
		var mat: Material = mi.get_active_material(s)
		if mat == null:
			mat = mesh.surface_get_material(s)
		if not (mat is StandardMaterial3D):
			continue
		var sm := mat as StandardMaterial3D
		var tex: Texture2D = sm.emission_texture if sm.emission_texture != null else sm.albedo_texture
		if tex == null:
			continue
		var mat_name := str(sm.resource_name)
		var score := maxi(_score_sky_ibl_name(mat_name, is_sky_node), _score_sky_ibl_name(mi.name, is_sky_node))
		if sm.emission_texture != null and score > 0:
			score += 20
		if score > _sky_panorama_score:
			_sky_panorama_score = score
			sky_panorama_texture = tex
			sky_panorama_source_name = mat_name if not mat_name.is_empty() else mi.name


static func _has_valid_collision_triangle(faces: PackedVector3Array) -> bool:
	var n := faces.size()
	if n < 3:
		return false
	var i := 0
	while i + 2 < n:
		var v0 := faces[i]
		var v1 := faces[i + 1]
		var v2 := faces[i + 2]
		if (v1 - v0).cross(v2 - v0).length_squared() > 1e-10:
			return true
		i += 3
	return false


func _recompute_world_floor_min_y() -> void:
	if _scene_root == null or not is_instance_valid(_scene_root):
		floor_min_y = 0.0
		return
	var found := false
	var min_y := 0.0
	var stack: Array[Node] = [_scene_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for child in cur.get_children():
			stack.append(child)
		if not (cur is MeshInstance3D):
			continue
		var mi := cur as MeshInstance3D
		if mi.mesh == null or _is_non_colliding_sky_name(mi.name):
			continue
		var aabb: AABB = mi.mesh.get_aabb()
		if aabb.size.length_squared() <= 0.0:
			continue
		var xf := Transform3D(_pivot.transform.basis, _pivot.transform.origin) * _relative_xform_to_pivot(mi)
		for corner_idx in range(8):
			var c := Vector3(
				aabb.position.x + (aabb.size.x if (corner_idx & 1) != 0 else 0.0),
				aabb.position.y + (aabb.size.y if (corner_idx & 2) != 0 else 0.0),
				aabb.position.z + (aabb.size.z if (corner_idx & 4) != 0 else 0.0)
			)
			var wy := (xf * c).y
			if not found or wy < min_y:
				min_y = wy
				found = true
	floor_min_y = min_y if found else 0.0


func _relative_xform_to_pivot(node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != _pivot:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf
