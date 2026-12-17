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


func _test_quest_world_textures(glb_path: String) -> bool:
	var state := GLTFState.new()
	state.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
	var loader := UsdWorldSceneScript.QuestWorldTextures.new()
	var err := loader.append_file(GLTFDocument.new(), glb_path, state)
	if not _assert_true(err == OK, "Quest demo texture import failed: %d" % err):
		return false
	var textures := state.get_images()
	if not _assert_true(not textures.is_empty(), "Demo must contain textures"):
		return false
	for texture in textures:
		if not _assert_true(texture != null and texture.get_image().has_mipmaps(), "Missing mipmaps on a Quest classroom texture"):
			return false
	var materials := state.get_materials()
	if not _assert_true(not materials.is_empty(), "Demo must contain materials"):
		return false
	for material in materials:
		var filtered: bool = material is BaseMaterial3D and material.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if not _assert_true(filtered, "Missing anisotropic filtering on a Quest classroom material"):
			return false
	print("Quest classroom mipmaps OK: %d textures" % textures.size())
	return true


func _run_all() -> void:
	var test_uri := "user://test_builtin_demo_world"
	var test_abs := ProjectSettings.globalize_path(test_uri)
	_rm_dir_recursive(test_abs)

	var manifest := BuiltInDemoWorldRegistry.load_manifest()
	if not _assert_true(not manifest.is_empty(), "manifest must load"):
		_rm_dir_recursive(test_abs)
		return

	var prep := BuiltInDemoWorldRegistry.ensure_prepared_for_server(test_uri)
	if not _assert_true(bool(prep.get("ok", false)), "ensure_prepared_for_server must succeed"):
		_rm_dir_recursive(test_abs)
		return

	var usdz_path := str(prep.get("usdzPath", ""))
	var glb_path := str(prep.get("glbPath", ""))
	var cover_path := str(prep.get("coverPath", ""))
	var glb_blob_hash := str(prep.get("glbBlobSha256", ""))

	if not _assert_true(FileAccess.file_exists(usdz_path), "usdz must exist: " + usdz_path):
		_rm_dir_recursive(test_abs)
		return
	if not _assert_true(FileAccess.file_exists(glb_path), "glb must exist: " + glb_path):
		_rm_dir_recursive(test_abs)
		return
	if not _assert_true(FileAccess.file_exists(cover_path), "cover must exist: " + cover_path):
		_rm_dir_recursive(test_abs)
		return

	var actual_glb_sha := FileAccess.get_sha256(glb_path).strip_edges().to_lower()
	var want_glb_sha := str(manifest.get("glbPlainSha256", "")).strip_edges().to_lower()
	if not _assert_true(actual_glb_sha == want_glb_sha, "GLB SHA mismatch: got=%s want=%s" % [actual_glb_sha, want_glb_sha]):
		_rm_dir_recursive(test_abs)
		return

	if not _assert_true(BuiltInDemoWorldRegistry.is_builtin_glb_blob_hash(glb_blob_hash), "is_builtin_glb_blob_hash must match"):
		_rm_dir_recursive(test_abs)
		return
	if not _assert_true(not BuiltInDemoWorldRegistry.is_builtin_glb_blob_hash("0".repeat(64)), "zero hash must not match"):
		_rm_dir_recursive(test_abs)
		return

	# Second call must hit the .ok marker fast-path and return the same path
	var glb_path2 := BuiltInDemoWorldRegistry.ensure_glb_file(test_uri)
	if not _assert_true(glb_path2 == glb_path, "second ensure_glb_file call should hit cache"):
		_rm_dir_recursive(test_abs)
		return

	if not _test_quest_world_textures(glb_path):
		_rm_dir_recursive(test_abs)
		return

	# Load reassembled GLB in UsdWorldScene
	var scene_node := UsdWorldSceneScript.new()
	root.add_child(scene_node)
	var err := scene_node.load_glb(glb_path, Vector3.ZERO, glb_blob_hash)
	if not _assert_true(err == OK, "UsdWorldScene.load_glb failed: %d" % err):
		scene_node.queue_free()
		_rm_dir_recursive(test_abs)
		return
	if not _assert_true(scene_node.mesh_count == 14, "SpringClassroom mesh_count=%d expected 14" % scene_node.mesh_count):
		scene_node.queue_free()
		_rm_dir_recursive(test_abs)
		return
	if not _assert_true(scene_node.collider_count > 0, "SpringClassroom collider_count=%d expected > 0" % scene_node.collider_count):
		scene_node.queue_free()
		_rm_dir_recursive(test_abs)
		return
	if not _assert_true(scene_node.has_world_geometry(), "SpringClassroom has_world_geometry must be true"):
		scene_node.queue_free()
		_rm_dir_recursive(test_abs)
		return

	print("Builtin SpringClassroom GLB loaded OK: meshes=%d colliders=%d floor_min_y=%.3f" % [
		scene_node.mesh_count,
		scene_node.collider_count,
		scene_node.floor_min_y,
	])
	scene_node.queue_free()
	_rm_dir_recursive(test_abs)
	print("BUILTIN DEMO WORLD TESTS PASSED")
	quit(0)
