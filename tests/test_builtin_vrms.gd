extends SceneTree

const BuiltInVrmRegistry = preload("res://src/avatar/BuiltInVrmRegistry.gd")
const VrmLoaderScript = preload("res://src/avatar/VrmLoader.gd")

var _started := false


class FakeBridgeClient:
	extends Node
	var added_paths: Array = []
	var relocated_calls: Array = []

	func add_models(paths: Array) -> Dictionary:
		added_paths.append_array(paths)
		return {"ok": true}

	func relocate_model(model_id: String, path: String) -> Dictionary:
		relocated_calls.append({"id": model_id, "path": path})
		return {"ok": true}


class FakeAppState:
	extends Node
	var profile_store: Dictionary = {"models": []}


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true
	_run_async()
	return false


func _run_async() -> void:
	if BuiltInVrmRegistry.BUILTIN_VRMS.size() != 2:
		_fail("expected 2 built-in VRMs")
		return

	var tmp_dir_uri := "user://test_builtin_vrm_%d" % Time.get_ticks_msec()

	for spec in BuiltInVrmRegistry.BUILTIN_VRMS:
		var sha := str(spec["sha256"])
		var expected_size := int(spec["file_size"])
		var bytes := BuiltInVrmRegistry.read_builtin_bytes(sha)
		if bytes.size() != expected_size:
			_fail("byte size mismatch for %s: got %d expected %d" % [spec["file_name"], bytes.size(), expected_size])
			return
		var h := HashingContext.new()
		h.start(HashingContext.HASH_SHA256)
		h.update(bytes)
		var actual_sha := h.finish().hex_encode()
		if actual_sha != sha:
			_fail("sha256 mismatch for %s: got %s expected %s" % [spec["file_name"], actual_sha, sha])
			return

		var parsed := VrmLoaderScript.load_vrm_from_bytes(bytes, str(spec["file_name"]), false)
		if not bool(parsed.get("ok", false)):
			_fail("VrmLoader failed on %s: %s" % [spec["file_name"], str(parsed.get("error", ""))])
			return
		var av = parsed["avatar"]
		if av.skeleton == null or av.bone_indices.size() < 20:
			_fail("unexpected bone count on %s: %d" % [spec["file_name"], av.bone_indices.size()])
			return
		av.root.free()

		var extracted := BuiltInVrmRegistry.extract_builtin_file(spec, tmp_dir_uri)
		if extracted.is_empty() or not FileAccess.file_exists(extracted):
			_fail("failed to extract %s" % spec["file_name"])
			return

	# Verify ensure_registered registers both when missing
	var fake_client := FakeBridgeClient.new()
	var fake_state := FakeAppState.new()
	var res1 := await BuiltInVrmRegistry.ensure_registered(fake_client, fake_state, tmp_dir_uri)
	if not bool(res1.get("ok", false)) or int(res1.get("added", 0)) != 2 or fake_client.added_paths.size() != 2:
		_fail("expected 2 models added on fresh state, got %s" % str(res1))
		return

	# Verify idempotency when already present & relocate when unavailable
	fake_client.added_paths.clear()
	fake_state.profile_store = {
		"models": [
			{"id": "m1", "plainHash": BuiltInVrmRegistry.BUILTIN_VRMS[0]["sha256"], "available": true},
			{"id": "m2", "plainHash": BuiltInVrmRegistry.BUILTIN_VRMS[1]["sha256"], "available": false},
		]
	}
	var res2 := await BuiltInVrmRegistry.ensure_registered(fake_client, fake_state, tmp_dir_uri)
	if int(res2.get("added", -1)) != 0 or int(res2.get("relocated", -1)) != 1:
		_fail("expected 0 added and 1 relocated, got %s" % str(res2))
		return

	# Cleanup temp dir
	var tmp_abs := ProjectSettings.globalize_path(tmp_dir_uri)
	for spec in BuiltInVrmRegistry.BUILTIN_VRMS:
		DirAccess.remove_absolute(tmp_abs.path_join(str(spec["file_name"])))
	DirAccess.remove_absolute(tmp_abs)

	fake_client.free()
	fake_state.free()

	print("ALL BUILT-IN VRM CHECKS PASSED")
	quit(0)
