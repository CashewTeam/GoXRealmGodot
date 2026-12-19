class_name BuiltInDemoWorldRegistry
extends RefCounted

const SPRING_CLASSROOM_ID := "spring_classroom"
const PRIVATE_CINEMA_ID := "private_cinema"

const ASSET_DIR := "res://assets/worlds/spring_classroom"
const MANIFEST_RES_PATH := "res://assets/worlds/spring_classroom/SpringClassroom.glb.manifest.json"
const DEFAULT_EXTRACT_DIR := "user://builtin_worlds/spring_classroom"
const DEFAULT_EXTRACT_ROOT := "user://builtin_worlds"

const BUILTIN_WORLD_SPECS := [
	{
		"id": SPRING_CLASSROOM_ID,
		"worldId": "demo_spring_classroom",
		"assetDir": "res://assets/worlds/spring_classroom",
		"manifestFile": "SpringClassroom.glb.manifest.json",
		"defaultDisplayName": "春季教室 (演示)",
		"defaultDescription": "内置演示世界（支持 PICO 与 Godot 端体验）",
		"defaultLayoutType": 0,
	},
	{
		"id": PRIVATE_CINEMA_ID,
		"worldId": "demo_private_cinema",
		"assetDir": "res://assets/worlds/private_cinema",
		"manifestFile": "PrivateCinema.glb.manifest.json",
		"defaultDisplayName": "私人影院",
		"defaultDescription": "内置私人观影影院世界（支持 7 人并排巨幕观影，兼容 PICO 与 Godot 端）",
		"defaultLayoutType": 1,
	},
]

static var _cached_manifests: Dictionary = {}


static func get_specs() -> Array:
	return BUILTIN_WORLD_SPECS


static func find_spec(id_or_world_id: String = SPRING_CLASSROOM_ID) -> Dictionary:
	var key := id_or_world_id.strip_edges().to_lower()
	if key.is_empty():
		key = SPRING_CLASSROOM_ID
	for spec_var in BUILTIN_WORLD_SPECS:
		var spec: Dictionary = spec_var
		if str(spec.get("id", "")).to_lower() == key or str(spec.get("worldId", "")).to_lower() == key:
			return spec
	return {}


static func load_manifest(id_or_world_id: String = SPRING_CLASSROOM_ID) -> Dictionary:
	var spec := find_spec(id_or_world_id)
	if spec.is_empty():
		return {}
	var sid := str(spec.get("id", ""))
	if _cached_manifests.has(sid):
		return _cached_manifests[sid] as Dictionary
	var manifest_path := str(spec.get("assetDir", "")).path_join(str(spec.get("manifestFile", "")))
	if not FileAccess.file_exists(manifest_path):
		return {}
	var raw := FileAccess.get_file_as_string(manifest_path)
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed as Dictionary
	if not d.has("id") or str(d.get("id", "")).strip_edges().is_empty():
		d["id"] = sid
	if not d.has("worldId") or str(d.get("worldId", "")).strip_edges().is_empty():
		d["worldId"] = str(spec.get("worldId", ""))
	if not d.has("displayName") or str(d.get("displayName", "")).strip_edges().is_empty():
		d["displayName"] = str(spec.get("defaultDisplayName", sid))
	if not d.has("description") or str(d.get("description", "")).strip_edges().is_empty():
		d["description"] = str(spec.get("defaultDescription", ""))
	if not d.has("defaultLayoutType"):
		d["defaultLayoutType"] = int(spec.get("defaultLayoutType", 0))
	_cached_manifests[sid] = d
	return d


static func load_all_manifests() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec_var in BUILTIN_WORLD_SPECS:
		var spec: Dictionary = spec_var
		var m := load_manifest(str(spec.get("id", "")))
		if not m.is_empty():
			out.append(m)
	return out


static func find_spec_by_glb_blob_hash(blob_hash: String) -> Dictionary:
	var norm := blob_hash.strip_edges().to_lower()
	if norm.length() != 64:
		return {}
	for spec_var in BUILTIN_WORLD_SPECS:
		var spec: Dictionary = spec_var
		var manifest := load_manifest(str(spec.get("id", "")))
		if manifest.is_empty():
			continue
		if norm == str(manifest.get("glbBlobSha256", "")).strip_edges().to_lower():
			return spec
	return {}


static func is_builtin_glb_blob_hash(blob_hash: String) -> bool:
	return not find_spec_by_glb_blob_hash(blob_hash).is_empty()


static func _default_extract_dir_for_spec(spec: Dictionary, target_dir_uri: String = "") -> String:
	if not target_dir_uri.is_empty():
		return target_dir_uri
	return DEFAULT_EXTRACT_ROOT.path_join(str(spec.get("id", SPRING_CLASSROOM_ID)))


static func _read_marker(marker_abs: String) -> String:
	if not FileAccess.file_exists(marker_abs):
		return ""
	return FileAccess.get_file_as_string(marker_abs).strip_edges()


static func _write_marker_atomic(marker_abs: String, text: String) -> void:
	var tmp_abs := marker_abs + ".tmp"
	var f := FileAccess.open(tmp_abs, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	f.flush()
	f.close()
	if FileAccess.file_exists(marker_abs):
		DirAccess.remove_absolute(marker_abs)
	if DirAccess.rename_absolute(tmp_abs, marker_abs) != OK:
		var direct := FileAccess.open(marker_abs, FileAccess.WRITE)
		if direct != null:
			direct.store_string(text)
			direct.flush()
			direct.close()
		DirAccess.remove_absolute(tmp_abs)


static func _file_length(path_abs: String) -> int:
	if not FileAccess.file_exists(path_abs):
		return -1
	var f := FileAccess.open(path_abs, FileAccess.READ)
	if f == null:
		return -1
	var sz := int(f.get_length())
	f.close()
	return sz


static func _atomic_extract_res_file(
	res_path: String,
	dst_abs: String,
	expected_size: int,
	expected_sha256: String,
	marker_key: String
) -> String:
	if not FileAccess.file_exists(res_path):
		return ""
	var marker_abs := dst_abs + ".ok"
	var cur_len := _file_length(dst_abs)
	if cur_len > 0 and (expected_size <= 0 or cur_len == expected_size) and _read_marker(marker_abs) == marker_key:
		return dst_abs

	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return ""
	if expected_size > 0 and bytes.size() != expected_size:
		return ""

	var dir_abs := dst_abs.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(dir_abs)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		return ""

	var tmp_abs := dst_abs + ".tmp"
	var out := FileAccess.open(tmp_abs, FileAccess.WRITE)
	if out == null:
		return ""
	out.store_buffer(bytes)
	out.flush()
	out.close()

	if not expected_sha256.is_empty():
		var actual_sha := FileAccess.get_sha256(tmp_abs).strip_edges().to_lower()
		if actual_sha != expected_sha256.to_lower():
			DirAccess.remove_absolute(tmp_abs)
			return ""

	if FileAccess.file_exists(dst_abs):
		DirAccess.remove_absolute(dst_abs)
	if DirAccess.rename_absolute(tmp_abs, dst_abs) != OK:
		DirAccess.remove_absolute(tmp_abs)
		return ""

	_write_marker_atomic(marker_abs, marker_key)
	return dst_abs


static func ensure_usdz_file(target_dir_uri: String = "", id_or_world_id: String = SPRING_CLASSROOM_ID) -> String:
	var spec := find_spec(id_or_world_id)
	if spec.is_empty():
		return ""
	var manifest := load_manifest(str(spec.get("id", "")))
	if manifest.is_empty():
		return ""
	var fname := str(manifest.get("usdzFileName", ""))
	if fname.is_empty():
		return ""
	var expected_size := int(manifest.get("usdzSize", 0))
	var expected_sha := str(manifest.get("usdzPlainSha256", "")).strip_edges().to_lower()
	var dir_abs := ProjectSettings.globalize_path(_default_extract_dir_for_spec(spec, target_dir_uri))
	var marker_key := "%s:%d" % [expected_sha, expected_size]
	return _atomic_extract_res_file(
		str(spec.get("assetDir", "")).path_join(fname),
		dir_abs.path_join(fname),
		expected_size,
		expected_sha,
		marker_key
	)


static func ensure_cover_file(target_dir_uri: String = "", id_or_world_id: String = SPRING_CLASSROOM_ID) -> String:
	var spec := find_spec(id_or_world_id)
	if spec.is_empty():
		return ""
	var manifest := load_manifest(str(spec.get("id", "")))
	if manifest.is_empty():
		return ""
	var fname := str(manifest.get("coverFileName", ""))
	if fname.is_empty():
		return ""
	var res_path := str(spec.get("assetDir", "")).path_join(fname)
	var dir_abs := ProjectSettings.globalize_path(_default_extract_dir_for_spec(spec, target_dir_uri))
	var usdz_sha := str(manifest.get("usdzPlainSha256", "")).strip_edges().to_lower()
	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return ""
	var marker_key := "%s:%d" % [usdz_sha, bytes.size()]
	return _atomic_extract_res_file(
		res_path,
		dir_abs.path_join(fname),
		bytes.size(),
		"",
		marker_key
	)


static func ensure_glb_file(target_dir_uri: String = "", id_or_world_id: String = SPRING_CLASSROOM_ID) -> String:
	var spec := find_spec(id_or_world_id)
	if spec.is_empty():
		return ""
	var manifest := load_manifest(str(spec.get("id", "")))
	if manifest.is_empty():
		return ""

	var glb_name := str(manifest.get("glbFileName", ""))
	if glb_name.is_empty():
		return ""
	var expected_size := int(manifest.get("glbSize", 0))
	var expected_sha := str(manifest.get("glbPlainSha256", "")).strip_edges().to_lower()
	var resolved_dir_uri := _default_extract_dir_for_spec(spec, target_dir_uri)
	var dir_abs := ProjectSettings.globalize_path(resolved_dir_uri)
	var dst_abs := dir_abs.path_join(glb_name)
	var marker_abs := dst_abs + ".ok"
	var marker_key := "%s:%d" % [expected_sha, expected_size]

	var cur_len := _file_length(dst_abs)
	if cur_len > 0 and (expected_size <= 0 or cur_len == expected_size) and _read_marker(marker_abs) == marker_key:
		return dst_abs

	var usdz_abs := ensure_usdz_file(resolved_dir_uri, str(spec.get("id", "")))
	if usdz_abs.is_empty():
		return ""

	var shell_name := str(manifest.get("shellFileName", ""))
	var shell_res := str(spec.get("assetDir", "")).path_join(shell_name)
	if not FileAccess.file_exists(shell_res):
		return ""
	var shell_bytes := FileAccess.get_file_as_bytes(shell_res)
	if shell_bytes.is_empty():
		return ""

	var mk_err := DirAccess.make_dir_recursive_absolute(dir_abs)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		return ""

	var zr := ZIPReader.new()
	if zr.open(usdz_abs) != OK:
		return ""

	var tmp_abs := dst_abs + ".tmp"
	var out := FileAccess.open(tmp_abs, FileAccess.WRITE)
	if out == null:
		zr.close()
		return ""

	out.store_buffer(shell_bytes)
	var images_var: Variant = manifest.get("images", [])
	if typeof(images_var) != TYPE_ARRAY:
		out.close()
		zr.close()
		DirAccess.remove_absolute(tmp_abs)
		return ""

	var ok_all := true
	for item_var in (images_var as Array):
		if typeof(item_var) != TYPE_DICTIONARY:
			ok_all = false
			break
		var item: Dictionary = item_var
		var entry := str(item.get("usdzEntry", ""))
		var want_len := int(item.get("byteLength", 0))
		var pad_bytes := int(item.get("padBytes", 0))
		if entry.is_empty() or want_len <= 0 or not zr.file_exists(entry):
			ok_all = false
			break
		var tex_bytes := zr.read_file(entry)
		if tex_bytes.size() != want_len:
			ok_all = false
			break
		out.store_buffer(tex_bytes)
		if pad_bytes > 0:
			var zeros := PackedByteArray()
			zeros.resize(pad_bytes)
			zeros.fill(0)
			out.store_buffer(zeros)

	out.flush()
	out.close()
	zr.close()

	if not ok_all:
		DirAccess.remove_absolute(tmp_abs)
		return ""

	if expected_size > 0 and _file_length(tmp_abs) != expected_size:
		DirAccess.remove_absolute(tmp_abs)
		return ""

	if not expected_sha.is_empty():
		var actual_sha := FileAccess.get_sha256(tmp_abs).strip_edges().to_lower()
		if actual_sha != expected_sha:
			DirAccess.remove_absolute(tmp_abs)
			return ""

	if FileAccess.file_exists(dst_abs):
		DirAccess.remove_absolute(dst_abs)
	if DirAccess.rename_absolute(tmp_abs, dst_abs) != OK:
		DirAccess.remove_absolute(tmp_abs)
		return ""

	_write_marker_atomic(marker_abs, marker_key)
	return dst_abs


static func ensure_glb_file_for_hash(blob_hash: String, base_dir_uri: String = "") -> String:
	var spec := find_spec_by_glb_blob_hash(blob_hash)
	if spec.is_empty():
		return ""
	var sid := str(spec.get("id", ""))
	var target_dir := "" if base_dir_uri.is_empty() else base_dir_uri.path_join(sid)
	return ensure_glb_file(target_dir, sid)


static func ensure_prepared_for_server(target_dir_uri: String = "", id_or_world_id: String = SPRING_CLASSROOM_ID) -> Dictionary:
	var spec := find_spec(id_or_world_id)
	if spec.is_empty():
		return {"ok": false}
	var sid := str(spec.get("id", ""))
	var manifest := load_manifest(sid)
	if manifest.is_empty():
		return {"ok": false}
	var resolved_dir_uri := _default_extract_dir_for_spec(spec, target_dir_uri)
	var usdz_path := ensure_usdz_file(resolved_dir_uri, sid)
	var cover_path := ensure_cover_file(resolved_dir_uri, sid)
	var glb_path := ensure_glb_file(resolved_dir_uri, sid)
	if usdz_path.is_empty() or glb_path.is_empty():
		return {"ok": false}
	return {
		"ok": true,
		"id": str(manifest.get("id", sid)),
		"worldId": str(manifest.get("worldId", str(spec.get("worldId", "")))),
		"name": str(manifest.get("displayName", str(spec.get("defaultDisplayName", sid)))),
		"description": str(manifest.get("description", str(spec.get("defaultDescription", "")))),
		"defaultLayoutType": int(manifest.get("defaultLayoutType", int(spec.get("defaultLayoutType", 0)))),
		"usdzPath": usdz_path,
		"glbPath": glb_path,
		"coverPath": cover_path,
		"glbBlobSha256": str(manifest.get("glbBlobSha256", "")),
		"usdzBlobSha256": str(manifest.get("usdzBlobSha256", "")),
	}


static func ensure_all_prepared_for_server(base_dir_uri: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec_var in BUILTIN_WORLD_SPECS:
		var spec: Dictionary = spec_var
		var sid := str(spec.get("id", ""))
		var target_dir := "" if base_dir_uri.is_empty() else base_dir_uri.path_join(sid)
		var prep := ensure_prepared_for_server(target_dir, sid)
		if bool(prep.get("ok", false)):
			out.append(prep)
	return out
