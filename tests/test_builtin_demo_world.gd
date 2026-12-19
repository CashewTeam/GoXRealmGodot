extends SceneTree

const BuiltInDemoWorldRegistry = preload("res://src/world/BuiltInDemoWorldRegistry.gd")
const UsdWorldSceneScript = preload("res://src/world/UsdWorldScene.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _rm_dir_recursive(dir_abs: String) -> void:
	if dir_abs.is_empty() or not DirAccess.dir_exists_absolute(dir_abs):
		return
	var da := DirAccess.open(dir_abs)
	if da == null:
		return
	da.list_dir_begin()
	while true:
		var n := da.get_next()
		if n.is_empty():
			break
		if n == "." or n == "..":
			continue
		var full := dir_abs.path_join(n)
		if da.current_is_dir():
			_rm_dir_recursive(full)
		else:
			DirAccess.remove_absolute(full)
	da.list_dir_end()
	DirAccess.remove_absolute(dir_abs)


func _init() -> void:
	call_deferred("_run_all")


func _test_world_textures(scene: Node3D, label: String) -> bool:
	var textures := {}
	for mesh: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as BaseMaterial3D
			if not _assert_true(material != null, "Missing material on " + label):
				return false
			var filter := BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if not _assert_true(material.texture_filter == filter, "Missing anisotropic filtering on %s:%s" % [label, material.resource_name]):
				return false
			for slot in BaseMaterial3D.TEXTURE_MAX:
				var texture := material.get_texture(slot)
				if texture != null:
					textures[texture] = true
	if not _assert_true(not textures.is_empty(), "%s must contain textures" % label):
		return false
	for texture in textures:
		if not _assert_true(texture.get_image().has_mipmaps(), "Missing mipmaps on %s:%s" % [label, texture.resource_name]):
			return false
	print("%s mipmaps OK: %d textures" % [label, textures.size()])
	return true


func _verify_single_world(world_id: String, expected_meshes: int, expected_layout: int, base_uri: String) -> bool:
	var world_uri := base_uri.path_join(world_id)
	var manifest := BuiltInDemoWorldRegistry.load_manifest(world_id)
	if not _assert_true(not manifest.is_empty(), "manifest must load for " + world_id):
		return false

	var prep := BuiltInDemoWorldRegistry.ensure_prepared_for_server(world_uri, world_id)
	if not _assert_true(bool(prep.get("ok", false)), "ensure_prepared_for_server must succeed for " + world_id):
		return false
	if not _assert_true(int(prep.get("defaultLayoutType", -1)) == expected_layout, "%s defaultLayoutType=%d expected %d" % [world_id, int(prep.get("defaultLayoutType", -1)), expected_layout]):
		return false

	var usdz_path := str(prep.get("usdzPath", ""))
	var glb_path := str(prep.get("glbPath", ""))
	var cover_path := str(prep.get("coverPath", ""))
	var glb_blob_hash := str(prep.get("glbBlobSha256", ""))

	if not _assert_true(FileAccess.file_exists(usdz_path), "usdz must exist: " + usdz_path):
		return false
	if not _assert_true(FileAccess.file_exists(glb_path), "glb must exist: " + glb_path):
		return false
	if not _assert_true(FileAccess.file_exists(cover_path), "cover must exist: " + cover_path):
		return false

	var actual_glb_sha := FileAccess.get_sha256(glb_path).strip_edges().to_lower()
	var want_glb_sha := str(manifest.get("glbPlainSha256", "")).strip_edges().to_lower()
	if not _assert_true(actual_glb_sha == want_glb_sha, "%s GLB SHA mismatch: got=%s want=%s" % [world_id, actual_glb_sha, want_glb_sha]):
		return false

	if not _assert_true(BuiltInDemoWorldRegistry.is_builtin_glb_blob_hash(glb_blob_hash), "is_builtin_glb_blob_hash must match for " + world_id):
		return false

	# Second call via hash lookup must hit the .ok marker fast-path and return the exact same file
	var glb_path2 := BuiltInDemoWorldRegistry.ensure_glb_file_for_hash(glb_blob_hash, base_uri)
	if not _assert_true(glb_path2 == glb_path, "%s ensure_glb_file_for_hash mismatch: got=%s want=%s" % [world_id, glb_path2, glb_path]):
		return false

	# Load reassembled GLB in UsdWorldScene
	var scene_node := UsdWorldSceneScript.new()
	root.add_child(scene_node)
	var err := scene_node.load_glb(glb_path, Vector3.ZERO, glb_blob_hash)
	if not _assert_true(err == OK, "%s UsdWorldScene.load_glb failed: %d" % [world_id, err]):
		scene_node.queue_free()
		return false
	if not _assert_true(scene_node.mesh_count == expected_meshes, "%s mesh_count=%d expected %d" % [world_id, scene_node.mesh_count, expected_meshes]):
		scene_node.queue_free()
		return false
	if not _assert_true(scene_node.collider_count > 0, "%s collider_count=%d expected > 0" % [world_id, scene_node.collider_count]):
		scene_node.queue_free()
		return false
	if not _assert_true(scene_node.has_world_geometry(), "%s has_world_geometry must be true" % world_id):
		scene_node.queue_free()
		return false
	if not _test_world_textures(scene_node, world_id):
		scene_node.queue_free()
		return false

	print("Builtin %s GLB loaded OK: meshes=%d colliders=%d floor_min_y=%.3f" % [
		world_id,
		scene_node.mesh_count,
		scene_node.collider_count,
		scene_node.floor_min_y,
	])
	scene_node.queue_free()
	return true


func _run_all() -> void:
	var test_uri := "user://test_builtin_demo_world"
	var test_abs := ProjectSettings.globalize_path(test_uri)
	_rm_dir_recursive(test_abs)

	var all_manifests := BuiltInDemoWorldRegistry.load_all_manifests()
	if not _assert_true(all_manifests.size() == 2, "expected 2 built-in world manifests, got %d" % all_manifests.size()):
		_rm_dir_recursive(test_abs)
		return
	if not _assert_true(not BuiltInDemoWorldRegistry.is_builtin_glb_blob_hash("0".repeat(64)), "zero hash must not match"):
		_rm_dir_recursive(test_abs)
		return

	if not _verify_single_world(BuiltInDemoWorldRegistry.SPRING_CLASSROOM_ID, 14, 0, test_uri):
		_rm_dir_recursive(test_abs)
		return
	if not _verify_single_world(BuiltInDemoWorldRegistry.PRIVATE_CINEMA_ID, 10, 1, test_uri):
		_rm_dir_recursive(test_abs)
		return

	var all_prepped := BuiltInDemoWorldRegistry.ensure_all_prepared_for_server(test_uri)
	if not _assert_true(all_prepped.size() == 2, "ensure_all_prepared_for_server expected 2 worlds, got %d" % all_prepped.size()):
		_rm_dir_recursive(test_abs)
		return

	_rm_dir_recursive(test_abs)
	print("BUILTIN DEMO WORLD TESTS PASSED (SpringClassroom + PrivateCinema)")
	quit(0)
