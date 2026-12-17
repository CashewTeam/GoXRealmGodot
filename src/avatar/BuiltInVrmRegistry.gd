class_name BuiltInVrmRegistry
extends RefCounted

const DEFAULT_EXTRACT_DIR := "user://builtin_vrm"

const BUILTIN_VRMS: Array[Dictionary] = [
	{
		"res_path": "res://assets/vrm/AvatarSample_A.vrm",
		"file_name": "AvatarSample_A.vrm",
		"alias": "AvatarSample_A",
		"sha256": "b86b0b8a66d48911431d6f920a5211a974226f83aa672eca3f3dfade58ac346e",
		"file_size": 15096320,
	},
	{
		"res_path": "res://assets/vrm/AvatarSample_C.vrm",
		"file_name": "AvatarSample_C.vrm",
		"alias": "AvatarSample_C",
		"sha256": "395d5b04696e888f07bc856ae01bf72a974b7e773132c7443dc59d1688045b8a",
		"file_size": 13132268,
	},
]


static func get_spec_by_hash(plain_hash: String) -> Dictionary:
	var norm := plain_hash.strip_edges().to_lower()
	if norm.is_empty():
		return {}
	for spec in BUILTIN_VRMS:
		if str(spec.get("sha256", "")).to_lower() == norm:
			return spec
	return {}


static func is_builtin_hash(plain_hash: String) -> bool:
	return not get_spec_by_hash(plain_hash).is_empty()


static func is_builtin_model(model: Dictionary) -> bool:
	if model.is_empty():
		return false
	return is_builtin_hash(str(model.get("plainHash", "")))


static func read_builtin_bytes(plain_hash: String) -> PackedByteArray:
	var spec := get_spec_by_hash(plain_hash)
	if spec.is_empty():
		return PackedByteArray()
	var res_path := str(spec.get("res_path", ""))
	if res_path.is_empty() or not FileAccess.file_exists(res_path):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(res_path)


static func extract_builtin_file(spec: Dictionary, target_dir_uri: String = DEFAULT_EXTRACT_DIR) -> String:
	var res_path := str(spec.get("res_path", ""))
	var file_name := str(spec.get("file_name", ""))
	var expected_size := int(spec.get("file_size", 0))
	if res_path.is_empty() or file_name.is_empty():
		return ""
	if not FileAccess.file_exists(res_path):
		return ""

	var dir_abs := ProjectSettings.globalize_path(target_dir_uri)
	var mk_err := DirAccess.make_dir_recursive_absolute(dir_abs)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		return ""

	var dst_abs := dir_abs.path_join(file_name)
	if FileAccess.file_exists(dst_abs):
		var existing := FileAccess.open(dst_abs, FileAccess.READ)
		if existing != null:
			var cur_len := existing.get_length()
			existing.close()
			if expected_size <= 0 or cur_len == expected_size:
				return dst_abs

	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return ""

	var tmp_abs := dst_abs + ".tmp"
	var out := FileAccess.open(tmp_abs, FileAccess.WRITE)
	if out == null:
		return ""
	out.store_buffer(bytes)
	out.flush()
	out.close()

	if FileAccess.file_exists(dst_abs):
		DirAccess.remove_absolute(dst_abs)
	var ren_err := DirAccess.rename_absolute(tmp_abs, dst_abs)
	if ren_err != OK:
		var direct := FileAccess.open(dst_abs, FileAccess.WRITE)
		if direct == null:
			DirAccess.remove_absolute(tmp_abs)
			return ""
		direct.store_buffer(bytes)
		direct.flush()
		direct.close()
		DirAccess.remove_absolute(tmp_abs)

	return dst_abs


static func ensure_registered(
	client: Node,
	state: Node,
	target_dir_uri: String = DEFAULT_EXTRACT_DIR,
	extracted_paths: Dictionary = {}
) -> Dictionary:
	if client == null or state == null:
		return {"ok": false, "added": 0, "relocated": 0}

	var existing_by_hash: Dictionary = {}
	var raw_models: Variant = state.profile_store.get("models", [])
	if typeof(raw_models) == TYPE_ARRAY:
		for m_var in raw_models:
			if typeof(m_var) != TYPE_DICTIONARY:
				continue
			var m: Dictionary = m_var
			var ph := str(m.get("plainHash", "")).strip_edges().to_lower()
			if not ph.is_empty():
				existing_by_hash[ph] = m

	var paths_to_add: Array = []
	var reloc_targets: Array[Dictionary] = []

	for spec in BUILTIN_VRMS:
		var sha := str(spec.get("sha256", "")).to_lower()
		var abs_path := str(extracted_paths[sha]) if extracted_paths.has(sha) else extract_builtin_file(spec, target_dir_uri)
		if abs_path.is_empty():
			continue
		if not existing_by_hash.has(sha):
			paths_to_add.append(abs_path)
		else:
			var existing: Dictionary = existing_by_hash[sha]
			if not bool(existing.get("available", true)):
				var mid := str(existing.get("id", ""))
				if not mid.is_empty():
					reloc_targets.append({"id": mid, "path": abs_path})

	var added := 0
	if not paths_to_add.is_empty() and client.has_method("add_models"):
		var resp: Dictionary = await client.add_models(paths_to_add)
		if bool(resp.get("ok", false)):
			added = paths_to_add.size()

	var relocated := 0
	if client.has_method("relocate_model"):
		for item in reloc_targets:
			var r: Dictionary = await client.relocate_model(str(item["id"]), str(item["path"]))
			if bool(r.get("ok", false)):
				relocated += 1

	return {"ok": true, "added": added, "relocated": relocated}
