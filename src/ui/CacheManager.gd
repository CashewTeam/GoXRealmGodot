class_name CacheManager
extends RefCounted

const CONFIG_PATH := "user://cache_settings.cfg"
const MIN_LIMIT_MB: int = 256
const MAX_LIMIT_MB: int = 32768
const DEFAULT_LIMIT_MB: int = 1024
const LIMIT_PRESETS_MB: Array[int] = [512, 1024, 2048, 4096, 8192]


static func load_limit_mb(config_path: String = CONFIG_PATH) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(config_path) != OK:
		return DEFAULT_LIMIT_MB
	var raw := int(cfg.get_value("cache", "limit_mb", DEFAULT_LIMIT_MB))
	return clampi(raw, MIN_LIMIT_MB, MAX_LIMIT_MB)


static func save_limit_mb(limit_mb: int, config_path: String = CONFIG_PATH) -> int:
	var clamped := clampi(limit_mb, MIN_LIMIT_MB, MAX_LIMIT_MB)
	var cfg := ConfigFile.new()
	cfg.load(config_path)
	cfg.set_value("cache", "limit_mb", clamped)
	cfg.save(config_path)
	return clamped


static func resolve_sidecar_cache_base() -> String:
	if OS.has_feature("quest"):
		return ProjectSettings.globalize_path("user://bridge_cache")
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://cache")
	var exe_dir := OS.get_executable_path().get_base_dir()
	if OS.get_name() == "macOS" and exe_dir.find(".app/Contents/MacOS") >= 0:
		var home := OS.get_environment("HOME")
		if not home.is_empty():
			return home.path_join("Library/Caches/VRMLanServer")
	return exe_dir.path_join("cache")


static func default_roots() -> Dictionary:
	var base := resolve_sidecar_cache_base()
	var user_cache := ProjectSettings.globalize_path("user://cache")
	return {
		"base": base,
		"worlds": [base.path_join("worlds")],
		"avatars": [
			base.path_join("client_avatars"),
			base.path_join("embedded_server_avatars"),
		],
		"other": [user_cache],
	}


static func _is_protected_file_name(file_name: String) -> bool:
	var low := file_name.to_lower()
	return low == ".gdignore" or low.ends_with(".tmp") or low.find(".part.") >= 0


static func _collect_files_in_dir(dir_path: String, category: String, out: Array[Dictionary]) -> void:
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	while true:
		var name := da.get_next()
		if name.is_empty():
			break
		if name == "." or name == "..":
			continue
		var full := dir_path.path_join(name)
		if da.current_is_dir():
			_collect_files_in_dir(full, category, out)
		else:
			if _is_protected_file_name(name):
				continue
			var f := FileAccess.open(full, FileAccess.READ)
			var sz: int = 0
			if f != null:
				sz = int(f.get_length())
				f.close()
			var mtime := int(FileAccess.get_modified_time(full))
			out.append({
				"path": full,
				"name": name,
				"stem": name.get_basename().to_lower(),
				"category": category,
				"size": sz,
				"mtime": mtime,
			})
	da.list_dir_end()


static func _collect_all_files(roots: Dictionary) -> Array[Dictionary]:
	var resolved := default_roots() if roots.is_empty() else roots
	var seen_dirs: Dictionary = {}
	var files: Array[Dictionary] = []
	for cat in ["worlds", "avatars", "other"]:
		var dir_list: Variant = resolved.get(cat, [])
		if typeof(dir_list) != TYPE_ARRAY:
			continue
		for d_var in dir_list:
			var d := str(d_var).simplify_path()
			if d.is_empty() or seen_dirs.has(d):
				continue
			seen_dirs[d] = true
			_collect_files_in_dir(d, cat, files)
	return files


static func inspect(roots: Dictionary = {}, limit_mb_override: int = -1, config_path: String = CONFIG_PATH) -> Dictionary:
	var resolved := default_roots() if roots.is_empty() else roots
	var limit_mb := limit_mb_override if limit_mb_override > 0 else load_limit_mb(config_path)
	var limit_bytes: int = limit_mb * 1024 * 1024
	var files := _collect_all_files(resolved)

	var world_bytes: int = 0
	var world_count: int = 0
	var avatar_bytes: int = 0
	var avatar_count: int = 0
	var other_bytes: int = 0
	var other_count: int = 0

	for item in files:
		var sz := int(item["size"])
		match str(item["category"]):
			"worlds":
				world_bytes += sz
				world_count += 1
			"avatars":
				avatar_bytes += sz
				avatar_count += 1
			_:
				other_bytes += sz
				other_count += 1

	var total_bytes := world_bytes + avatar_bytes + other_bytes
	var total_count := world_count + avatar_count + other_count
	var ratio := 0.0 if limit_bytes <= 0 else clampf(float(total_bytes) / float(limit_bytes), 0.0, 1.0)
	return {
		"world_bytes": world_bytes,
		"world_count": world_count,
		"avatar_bytes": avatar_bytes,
		"avatar_count": avatar_count,
		"other_bytes": other_bytes,
		"other_count": other_count,
		"total_bytes": total_bytes,
		"total_count": total_count,
		"limit_mb": limit_mb,
		"limit_bytes": limit_bytes,
		"usage_ratio": ratio,
		"base_dir": str(resolved.get("base", "")),
	}


static func clear_category(category: String = "all", roots: Dictionary = {}) -> Dictionary:
	var files := _collect_all_files(roots)
	var freed: int = 0
	var deleted: int = 0
	for item in files:
		if category != "all" and str(item["category"]) != category:
			continue
		var path := str(item["path"])
		if DirAccess.remove_absolute(path) == OK:
			freed += int(item["size"])
			deleted += 1
	return {"freed_bytes": freed, "deleted_files": deleted}


static func enforce_limit(
	limit_bytes_override: int = -1,
	protected_keys: Array = [],
	roots: Dictionary = {},
	config_path: String = CONFIG_PATH
) -> Dictionary:
	var limit_bytes := limit_bytes_override if limit_bytes_override > 0 else (load_limit_mb(config_path) * 1024 * 1024)
	if limit_bytes <= 0:
		return {"freed_bytes": 0, "deleted_files": 0}

	var files := _collect_all_files(roots)
	var total: int = 0
	for item in files:
		total += int(item["size"])
	if total <= limit_bytes:
		return {"freed_bytes": 0, "deleted_files": 0}

	var prot_set: Dictionary = {}
	for k in protected_keys:
		var s := str(k).strip_edges().to_lower()
		if not s.is_empty():
			prot_set[s] = true

	var evictable: Array[Dictionary] = []
	for item in files:
		var stem := str(item["stem"])
		var fname := str(item["name"]).to_lower()
		if prot_set.has(stem) or prot_set.has(fname):
			continue
		evictable.append(item)

	evictable.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["mtime"]) < int(b["mtime"])
	)

	var freed: int = 0
	var deleted: int = 0
	for item in evictable:
		if total <= limit_bytes:
			break
		var path := str(item["path"])
		if DirAccess.remove_absolute(path) == OK:
			var sz := int(item["size"])
			total = maxi(0, total - sz)
			freed += sz
			deleted += 1

	return {"freed_bytes": freed, "deleted_files": deleted}


static func format_bytes(bytes: int) -> String:
	var safe := maxi(0, bytes)
	if safe < 1024:
		return "%d B" % safe
	if safe < 1024 * 1024:
		return "%.1f KB" % (float(safe) / 1024.0)
	if safe < 1024 * 1024 * 1024:
		return "%.1f MB" % (float(safe) / (1024.0 * 1024.0))
	return "%.2f GB" % (float(safe) / (1024.0 * 1024.0 * 1024.0))


static func format_limit_label(limit_mb: int) -> String:
	if limit_mb >= 1024 and limit_mb % 1024 == 0:
		return "%d GB" % (limit_mb / 1024)
	return "%d MB" % limit_mb
