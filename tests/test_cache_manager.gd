extends SceneTree

const CacheManager = preload("res://src/ui/CacheManager.gd")

var _started := false


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _write_bytes(path: String, size: int) -> void:
	var dir := path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	var buf := PackedByteArray()
	buf.resize(size)
	f.store_buffer(buf)
	f.close()


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	var ts := Time.get_ticks_msec()
	var cfg_path := "user://test_cache_cfg_%d.cfg" % ts
	var root_abs := ProjectSettings.globalize_path("user://test_cache_root_%d" % ts)
	var worlds_dir := root_abs.path_join("worlds/plain")
	var avatars_dir := root_abs.path_join("client_avatars")
	var other_dir := root_abs.path_join("user_cache/bot_photos")
	var roots := {
		"base": root_abs,
		"worlds": [root_abs.path_join("worlds")],
		"avatars": [avatars_dir],
		"other": [root_abs.path_join("user_cache")],
	}

	# 1. Default limit is 1 GB (1024 MB)
	if CacheManager.load_limit_mb(cfg_path) != 1024:
		_fail("expected default limit 1024 MB")
		return true
	if CacheManager.save_limit_mb(2048, cfg_path) != 2048 or CacheManager.load_limit_mb(cfg_path) != 2048:
		_fail("failed saving/loading limit 2048 MB")
		return true

	# 2. Populate test cache files + protected .gdignore and .tmp
	_write_bytes(worlds_dir.path_join("w1.glb"), 1000)
	_write_bytes(worlds_dir.path_join("w2.glb"), 1200)
	_write_bytes(avatars_dir.path_join("a1.vrm"), 800)
	_write_bytes(other_dir.path_join("p1.jpg"), 400)
	_write_bytes(root_abs.path_join("worlds/.gdignore"), 10)
	_write_bytes(avatars_dir.path_join("active.vrm.tmp"), 500)

	var st := CacheManager.inspect(roots, 1024, cfg_path)
	if int(st["world_bytes"]) != 2200 or int(st["world_count"]) != 2:
		_fail("world stats mismatch: %s" % str(st))
		return true
	if int(st["avatar_bytes"]) != 800 or int(st["avatar_count"]) != 1:
		_fail("avatar stats mismatch: %s" % str(st))
		return true
	if int(st["other_bytes"]) != 400 or int(st["other_count"]) != 1:
		_fail("other stats mismatch: %s" % str(st))
		return true
	if int(st["total_bytes"]) != 3400:
		_fail("total bytes mismatch: %s" % str(st))
		return true

	# 3. Enforce limit (keep w2 protected, limit 1500B -> evicts at least 1900B while keeping w2)
	var evict := CacheManager.enforce_limit(1500, ["w2"], roots, cfg_path)
	if int(evict["freed_bytes"]) < 1900:
		_fail("expected >= 1900 bytes evicted, got %s" % str(evict))
		return true
	if not FileAccess.file_exists(worlds_dir.path_join("w2.glb")):
		_fail("protected w2.glb was evicted!")
		return true
	if not FileAccess.file_exists(root_abs.path_join("worlds/.gdignore")):
		_fail(".gdignore was deleted!")
		return true
	if not FileAccess.file_exists(avatars_dir.path_join("active.vrm.tmp")):
		_fail("active .tmp file was deleted!")
		return true

	# 4. Clear all leaves .gdignore and .tmp intact
	CacheManager.clear_category("all", roots)
	var after := CacheManager.inspect(roots, 1024, cfg_path)
	if int(after["total_bytes"]) != 0:
		_fail("expected 0 bytes after clear all, got %s" % str(after))
		return true
	if not FileAccess.file_exists(root_abs.path_join("worlds/.gdignore")):
		_fail(".gdignore missing after clear all")
		return true

	# Cleanup
	DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))
	DirAccess.remove_absolute(root_abs.path_join("worlds/.gdignore"))
	DirAccess.remove_absolute(avatars_dir.path_join("active.vrm.tmp"))
	DirAccess.remove_absolute(worlds_dir)
	DirAccess.remove_absolute(root_abs.path_join("worlds"))
	DirAccess.remove_absolute(avatars_dir)
	DirAccess.remove_absolute(other_dir)
	DirAccess.remove_absolute(root_abs.path_join("user_cache"))
	DirAccess.remove_absolute(root_abs)

	print("ALL CACHE MANAGER CHECKS PASSED")
	quit(0)
	return true
