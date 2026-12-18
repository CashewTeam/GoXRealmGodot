class_name AsrAssetDownloader
extends Node

## Manages downloading, extracting, and verifying sherpa-onnx ASR binaries
## and streaming Zipformer bilingual (zh-en) models for Bot mode.

signal state_changed(state: Dictionary)
signal task_finished(ok: bool, kind: String, message: String, result: Dictionary)

const SHERPA_VERSION := "v1.13.8"

const BIN_URL_WIN := "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.13.8/sherpa-onnx-v1.13.8-win-x64-shared-MT-Release-no-tts.tar.bz2"
const BIN_URL_MACOS := "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.13.8/sherpa-onnx-v1.13.8-osx-universal2-shared-no-tts.tar.bz2"
const BIN_URL_LINUX := "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.13.8/sherpa-onnx-v1.13.8-linux-x64-shared-no-tts.tar.bz2"

const MODEL_ARCHIVE_URL := "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20.tar.bz2"
const MODEL_HF_BASE := "https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20/resolve/main"
const MODEL_HF_MIRROR_BASE := "https://hf-mirror.com/csukuangfj/sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20/resolve/main"

const MODEL_SOURCE_HF := "hf"
const MODEL_SOURCE_HF_MIRROR := "hf_mirror"
const MODEL_SOURCE_GITHUB_ARCHIVE := "github_archive"

const WIN_REQUIRED_DLLS: Array[String] = [
	"onnxruntime.dll",
	"onnxruntime_providers_shared.dll",
	"sherpa-onnx-c-api.dll",
	"sherpa-onnx-cxx-api.dll",
]

const MODEL_INT8_FILES: Array[String] = [
	"tokens.txt",
	"encoder-epoch-99-avg-1.int8.onnx",
	"decoder-epoch-99-avg-1.onnx",
	"joiner-epoch-99-avg-1.int8.onnx",
]

const DEFAULT_MODEL_SUBDIR := "streaming-zipformer-zh-en"
const TEMP_SUBDIR := "_tmp"

## Optional overrides for offline testing or custom mirrors.
var custom_install_root_override: String = ""
var custom_binary_url_override: String = ""
var custom_model_plan_override: Dictionary = {}

var _http: HTTPRequest = null
var _busy: bool = false
var _cancelled: bool = false
var _task_kind: String = ""
var _phase: String = "idle"
var _message: String = ""
var _github_mirror: String = ""
var _model_source: String = MODEL_SOURCE_HF

var _steps: Array[Dictionary] = []
var _step_idx: int = -1
var _active_download_tmp: String = ""
var _active_extract_dir: String = ""
var _current_downloaded_bytes: int = 0
var _current_total_bytes: int = 0
var _progress_emit_accum: float = 0.0

var _extract_thread: Thread = null
var _extract_pending: bool = false
var _extract_result: Dictionary = {}
var _extract_mutex := Mutex.new()
var _last_summary: Dictionary = {}


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.name = "AsrHttpRequest"
	_http.use_threads = false
	_http.download_chunk_size = 1048576
	_http.timeout = 0.0
	_http.max_redirects = 12
	_http.request_completed.connect(_on_http_request_completed)
	add_child(_http)


func _exit_tree() -> void:
	_cancelled = true
	if _http != null and is_instance_valid(_http):
		_http.cancel_request()
	if _extract_thread != null and _extract_thread.is_started():
		_extract_thread.wait_to_finish()
	_cleanup_active_temps()


func _process(delta: float) -> void:
	if not _busy:
		return
	if _extract_pending:
		var done := false
		_extract_mutex.lock()
		done = not _extract_result.is_empty()
		var res := _extract_result.duplicate(true)
		_extract_mutex.unlock()
		if done:
			if _extract_thread != null and _extract_thread.is_started():
				_extract_thread.wait_to_finish()
			_extract_pending = false
			_extract_result = {}
			_on_extract_completed(res)
		return

	if _http != null and _phase == "downloading":
		var dl := _http.get_downloaded_bytes()
		var total := _http.get_body_size()
		_progress_emit_accum += delta
		if dl != _current_downloaded_bytes or total != _current_total_bytes or _progress_emit_accum >= 0.25:
			_current_downloaded_bytes = dl
			_current_total_bytes = total
			_progress_emit_accum = 0.0
			_emit_state()


func is_busy() -> bool:
	return _busy


func get_state() -> Dictionary:
	var step_count := maxi(_steps.size(), 1)
	var step_progress := 0.0
	if _phase == "extracting":
		step_progress = 0.92
	elif _phase == "downloading":
		if _current_total_bytes > 0:
			step_progress = clampf(float(_current_downloaded_bytes) / float(_current_total_bytes), 0.0, 1.0) * 0.85
		elif _current_downloaded_bytes > 0:
			step_progress = 0.25
	var overall := 0.0
	if _busy and _step_idx >= 0:
		overall = clampf((float(_step_idx) + step_progress) / float(step_count), 0.0, 1.0)
	return {
		"busy": _busy,
		"kind": _task_kind,
		"phase": _phase,
		"message": _message,
		"step_index": _step_idx,
		"step_count": _steps.size(),
		"downloaded_bytes": _current_downloaded_bytes,
		"total_bytes": _current_total_bytes,
		"overall_progress": overall,
	}


func start_download_binary(github_mirror: String = "") -> bool:
	if _busy:
		return false
	_github_mirror = github_mirror.strip_edges()
	var url := custom_binary_url_override if not custom_binary_url_override.is_empty() else get_binary_archive_url("", _github_mirror)
	if url.is_empty():
		_fail_immediately("binary", "当前平台不支持自动下载 ASR 可执行文件")
		return false
	var step := {
		"type": "binary_archive",
		"label": "ASR 可执行文件与运行时",
		"url": url,
		"archive_name": "sherpa-onnx-bin.tar.bz2",
	}
	return _start_steps("binary", [step])


func start_download_model(source: String = MODEL_SOURCE_HF, github_mirror: String = "") -> bool:
	if _busy:
		return false
	_model_source = source.strip_edges()
	if _model_source.is_empty():
		_model_source = MODEL_SOURCE_HF
	_github_mirror = github_mirror.strip_edges()
	var plan: Dictionary = custom_model_plan_override if not custom_model_plan_override.is_empty() else get_model_download_plan(_model_source, _github_mirror)
	var steps := _steps_from_model_plan(plan)
	if steps.is_empty():
		_fail_immediately("model", "未能生成语音模型下载计划")
		return false
	return _start_steps("model", steps)


func start_download_all(source: String = MODEL_SOURCE_HF, github_mirror: String = "") -> bool:
	if _busy:
		return false
	_model_source = source.strip_edges()
	if _model_source.is_empty():
		_model_source = MODEL_SOURCE_HF
	_github_mirror = github_mirror.strip_edges()

	var bin_url := custom_binary_url_override if not custom_binary_url_override.is_empty() else get_binary_archive_url("", _github_mirror)
	if bin_url.is_empty():
		_fail_immediately("all", "当前平台不支持自动下载 ASR 可执行文件")
		return false
	var plan: Dictionary = custom_model_plan_override if not custom_model_plan_override.is_empty() else get_model_download_plan(_model_source, _github_mirror)
	var model_steps := _steps_from_model_plan(plan)
	if model_steps.is_empty():
		_fail_immediately("all", "未能生成语音模型下载计划")
		return false

	var steps: Array[Dictionary] = [
		{
			"type": "binary_archive",
			"label": "ASR 可执行文件与运行时",
			"url": bin_url,
			"archive_name": "sherpa-onnx-bin.tar.bz2",
		}
	]
	for ms in model_steps:
		steps.append(ms)
	return _start_steps("all", steps)


func cancel() -> void:
	if not _busy:
		return
	_cancelled = true
	if _http != null and is_instance_valid(_http):
		_http.cancel_request()
	if _extract_thread != null and _extract_thread.is_started():
		_extract_thread.wait_to_finish()
	_extract_pending = false
	_extract_result = {}
	_cleanup_active_temps()
	_busy = false
	_phase = "cancelled"
	_message = "已取消下载"
	var kind := _task_kind
	_steps.clear()
	_step_idx = -1
	_emit_state()
	task_finished.emit(false, kind, _message, {"cancelled": true})


func inspect_local(configured_bin: String = "", configured_model_dir: String = "") -> Dictionary:
	return inspect_all(configured_bin, configured_model_dir, _install_root())


# ---- Static Helpers ----

static func default_install_root() -> String:
	return ProjectSettings.globalize_path("user://asr").replace("\\", "/")


static func default_bin_filename(os_name: String = "") -> String:
	var name := os_name if not os_name.is_empty() else OS.get_name()
	if name == "Windows":
		return "sherpa-onnx-online-websocket-server.exe"
	return "sherpa-onnx-online-websocket-server"


static func default_bin_asset_path(os_name: String = "") -> String:
	return "assets/asr/" + default_bin_filename(os_name)


static func default_bin_install_path(install_root: String = "", os_name: String = "") -> String:
	var root := install_root if not install_root.is_empty() else default_install_root()
	return root.rstrip("/\\").path_join(default_bin_filename(os_name)).replace("\\", "/")


static func default_model_install_dir(install_root: String = "") -> String:
	var root := install_root if not install_root.is_empty() else default_install_root()
	return root.rstrip("/\\").path_join(DEFAULT_MODEL_SUBDIR).replace("\\", "/")


static func apply_github_mirror(url: String, mirror_prefix: String) -> String:
	var clean_url := url.strip_edges()
	var prefix := mirror_prefix.strip_edges()
	if prefix.is_empty():
		return clean_url
	if not (clean_url.begins_with("https://github.com/") or clean_url.begins_with("http://github.com/")):
		return clean_url
	if prefix.ends_with("/"):
		return prefix + clean_url
	return prefix + "/" + clean_url


static func get_binary_archive_url(os_name: String = "", github_mirror: String = "") -> String:
	var name := os_name if not os_name.is_empty() else OS.get_name()
	var base := ""
	match name:
		"Windows":
			base = BIN_URL_WIN
		"macOS":
			base = BIN_URL_MACOS
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			base = BIN_URL_LINUX
		_:
			return ""
	return apply_github_mirror(base, github_mirror)


static func get_model_download_plan(source: String = MODEL_SOURCE_HF, github_mirror: String = "") -> Dictionary:
	var src := source.strip_edges()
	if src == MODEL_SOURCE_GITHUB_ARCHIVE:
		return {
			"mode": "archive",
			"archive_url": apply_github_mirror(MODEL_ARCHIVE_URL, github_mirror),
		}
	var base := MODEL_HF_MIRROR_BASE if src == MODEL_SOURCE_HF_MIRROR else MODEL_HF_BASE
	var files: Array[Dictionary] = []
	for fname in MODEL_INT8_FILES:
		files.append({
			"name": fname,
			"url": "%s/%s" % [base, fname],
		})
	return {
		"mode": "files",
		"files": files,
	}


static func resolve_existing_path(raw_path: String, extra_roots: Array[String] = []) -> String:
	var p := raw_path.strip_edges()
	if p.is_empty():
		return ""
	if p.begins_with("user://") or p.begins_with("res://"):
		var globalized := ProjectSettings.globalize_path(p).replace("\\", "/")
		if FileAccess.file_exists(globalized) or DirAccess.dir_exists_absolute(globalized):
			return globalized
		return globalized
	if p.is_absolute_path() or (p.length() >= 2 and p[1] == ":"):
		return p.replace("\\", "/")

	var roots: Array[String] = []
	for r in extra_roots:
		var clean_r := r.strip_edges().replace("\\", "/")
		if not clean_r.is_empty() and not roots.has(clean_r):
			roots.append(clean_r)
	var exe_dir := OS.get_executable_path().get_base_dir().replace("\\", "/")
	var proj_dir := ProjectSettings.globalize_path("res://").replace("\\", "/").rstrip("/")
	var user_dir := ProjectSettings.globalize_path("user://").replace("\\", "/").rstrip("/")
	for candidate_root in [proj_dir, exe_dir, user_dir, OS.get_environment("PWD")]:
		if not candidate_root.is_empty() and not roots.has(candidate_root):
			roots.append(candidate_root)

	for root in roots:
		var joined := root.rstrip("/").path_join(p).replace("\\", "/")
		if FileAccess.file_exists(joined) or DirAccess.dir_exists_absolute(joined):
			return joined
	return p.replace("\\", "/")


static func inspect_binary(bin_path: String, os_name: String = "") -> Dictionary:
	var target_os := os_name if not os_name.is_empty() else OS.get_name()
	var resolved := resolve_existing_path(bin_path)
	var exists := (not resolved.is_empty()) and FileAccess.file_exists(resolved)
	var missing_libs: Array[String] = []
	if target_os == "Windows":
		var base_dir := resolved.get_base_dir() if not resolved.is_empty() else ""
		for dll in WIN_REQUIRED_DLLS:
			if base_dir.is_empty() or not FileAccess.file_exists(base_dir.path_join(dll)):
				missing_libs.append(dll)
	return {
		"ok": exists and missing_libs.is_empty(),
		"exists": exists,
		"path": resolved,
		"missing_libs": missing_libs,
	}


static func inspect_model_dir(model_dir: String) -> Dictionary:
	var resolved := resolve_existing_path(model_dir)
	var exists := (not resolved.is_empty()) and DirAccess.dir_exists_absolute(resolved)
	var missing: Array[String] = []
	var resolved_files: Dictionary = {}
	var variant := ""
	if not exists:
		missing.append("tokens.txt")
		missing.append("encoder*.onnx")
		missing.append("decoder*.onnx")
		missing.append("joiner*.onnx")
		return {
			"ok": false,
			"exists": false,
			"path": resolved,
			"variant": "",
			"files": resolved_files,
			"missing": missing,
		}

	var dir := DirAccess.open(resolved)
	var entries: Array[String] = []
	if dir != null:
		dir.list_dir_begin()
		var item := dir.get_next()
		while not item.is_empty():
			if not dir.current_is_dir():
				entries.append(item)
			item = dir.get_next()
		dir.list_dir_end()

	if entries.has("tokens.txt"):
		resolved_files["tokens"] = resolved.path_join("tokens.txt")
	else:
		missing.append("tokens.txt")

	var int8_enc := _pick_onnx(entries, "encoder", true)
	var int8_dec := _pick_onnx(entries, "decoder", true)
	var int8_joi := _pick_onnx(entries, "joiner", true)
	var fp_enc := _pick_onnx(entries, "encoder", false)
	var fp_dec := _pick_onnx(entries, "decoder", false)
	var fp_joi := _pick_onnx(entries, "joiner", false)

	var enc := int8_enc if not int8_enc.is_empty() else fp_enc
	var dec := int8_dec if not int8_dec.is_empty() else fp_dec
	var joi := int8_joi if not int8_joi.is_empty() else fp_joi

	if not enc.is_empty():
		resolved_files["encoder"] = resolved.path_join(enc)
	else:
		missing.append("encoder*.onnx")
	if not dec.is_empty():
		resolved_files["decoder"] = resolved.path_join(dec)
	else:
		missing.append("decoder*.onnx")
	if not joi.is_empty():
		resolved_files["joiner"] = resolved.path_join(joi)
	else:
		missing.append("joiner*.onnx")

	if missing.is_empty():
		if enc.contains(".int8.") or joi.contains(".int8."):
			variant = "int8"
		else:
			variant = "fp32"

	return {
		"ok": missing.is_empty(),
		"exists": true,
		"path": resolved,
		"variant": variant,
		"files": resolved_files,
		"missing": missing,
	}


static func inspect_all(configured_bin: String = "", configured_model_dir: String = "", install_root: String = "") -> Dictionary:
	var root := install_root if not install_root.is_empty() else default_install_root()
	var user_bin := default_bin_install_path(root)
	var user_model := default_model_install_dir(root)

	var bin_candidates: Array[String] = []
	if not configured_bin.strip_edges().is_empty():
		bin_candidates.append(configured_bin.strip_edges())
	if not bin_candidates.has(user_bin):
		bin_candidates.append(user_bin)
	var rel_bin := default_bin_asset_path()
	if not bin_candidates.has(rel_bin):
		bin_candidates.append(rel_bin)

	var chosen_bin := inspect_binary(user_bin)
	var any_bin_ok := false
	for cand in bin_candidates:
		var st := inspect_binary(cand)
		if bool(st.get("ok", false)):
			chosen_bin = st
			any_bin_ok = true
			break
	if not any_bin_ok and not bin_candidates.is_empty():
		var first_st := inspect_binary(bin_candidates[0])
		if bool(first_st.get("exists", false)):
			chosen_bin = first_st

	var model_candidates: Array[String] = []
	if not configured_model_dir.strip_edges().is_empty():
		model_candidates.append(configured_model_dir.strip_edges())
	if not model_candidates.has(user_model):
		model_candidates.append(user_model)
	var rel_model := "assets/asr/%s" % DEFAULT_MODEL_SUBDIR
	if not model_candidates.has(rel_model):
		model_candidates.append(rel_model)

	var chosen_model := inspect_model_dir(user_model)
	var any_model_ok := false
	for cand in model_candidates:
		var st := inspect_model_dir(cand)
		if bool(st.get("ok", false)):
			chosen_model = st
			any_model_ok = true
			break
	if not any_model_ok and not model_candidates.is_empty():
		var first_mst := inspect_model_dir(model_candidates[0])
		if bool(first_mst.get("exists", false)):
			chosen_model = first_mst

	return {
		"install_root": root,
		"user_bin_path": user_bin,
		"user_model_dir": user_model,
		"binary": chosen_bin,
		"model": chosen_model,
		"ready": bool(chosen_bin.get("ok", false)) and bool(chosen_model.get("ok", false)),
	}


static func extract_tar_bz2_sync(archive_path: String, dest_dir: String) -> Dictionary:
	if not FileAccess.file_exists(archive_path):
		return {"ok": false, "error": "压缩包不存在: %s" % archive_path}
	var err := DirAccess.make_dir_recursive_absolute(dest_dir)
	if err != OK:
		return {"ok": false, "error": "创建解压目录失败 (%s)" % error_string(err)}

	var output: Array = []
	var args: PackedStringArray = PackedStringArray(["-xjf", archive_path, "-C", dest_dir])
	var exit_code := OS.execute("tar", args, output, true)
	if exit_code != 0:
		# Fallback: invoke tar without forcing -j in case the archive was gzip/auto-detected or bsdtar needs auto.
		var output2: Array = []
		var exit2 := OS.execute("tar", PackedStringArray(["-xf", archive_path, "-C", dest_dir]), output2, true)
		if exit2 != 0:
			var detail := "\n".join(output)
			if detail.is_empty():
				detail = "\n".join(output2)
			return {"ok": false, "error": "tar 解压失败 (exit=%d): %s" % [exit_code, detail.strip_edges()]}
	return {"ok": true}


static func install_extracted_binary(extracted_dir: String, install_root: String = "", os_name: String = "") -> Dictionary:
	var target_root := (install_root if not install_root.is_empty() else default_install_root()).rstrip("/\\")
	var target_os := os_name if not os_name.is_empty() else OS.get_name()
	var bin_name := default_bin_filename(target_os)

	var found_bin := _find_file_recursive(extracted_dir, bin_name)
	if found_bin.is_empty():
		return {"ok": false, "error": "解压结果中未找到 %s" % bin_name}

	var mk_err := DirAccess.make_dir_recursive_absolute(target_root)
	if mk_err != OK:
		return {"ok": false, "error": "无法创建安装目录 %s (%s)" % [target_root, error_string(mk_err)]}

	var src_bin_dir := found_bin.get_base_dir()
	var dst_bin := target_root.path_join(bin_name).replace("\\", "/")
	var cp_err := _copy_file_overwrite(found_bin, dst_bin)
	if cp_err != OK:
		return {"ok": false, "error": "复制可执行文件失败 (%s)" % error_string(cp_err)}
	_ensure_executable_bit(dst_bin, target_os)

	# Copy runtime shared libraries from the same bin directory (or sibling lib directory on Unix).
	var copied_libs: Array[String] = []
	for search_dir in _candidate_lib_dirs(src_bin_dir):
		var d := DirAccess.open(search_dir)
		if d == null:
			continue
		d.list_dir_begin()
		var entry := d.get_next()
		while not entry.is_empty():
			if not d.current_is_dir() and _is_runtime_lib_file(entry, target_os):
				var src_lib := search_dir.path_join(entry)
				var dst_lib := target_root.path_join(entry).replace("\\", "/")
				if _copy_file_overwrite(src_lib, dst_lib) == OK:
					copied_libs.append(entry)
			entry = d.get_next()
		d.list_dir_end()

	var verified := inspect_binary(dst_bin, target_os)
	if not bool(verified.get("ok", false)):
		var missing: Array = verified.get("missing_libs", [])
		return {
			"ok": false,
			"error": "运行时依赖库不完整，缺少: %s" % ", ".join(missing),
			"binary": verified,
		}
	return {
		"ok": true,
		"bin_path": dst_bin,
		"copied_libs": copied_libs,
		"binary": verified,
	}


static func install_extracted_model(extracted_dir: String, install_root: String = "") -> Dictionary:
	var model_root := find_extracted_model_dir(extracted_dir)
	if model_root.is_empty():
		return {"ok": false, "error": "解压结果中未找到有效的 streaming zipformer 模型文件 (tokens.txt + encoder/decoder/joiner .onnx)"}

	var dst_dir := default_model_install_dir(install_root)
	remove_dir_recursive(dst_dir)
	var mk_err := DirAccess.make_dir_recursive_absolute(dst_dir)
	if mk_err != OK:
		return {"ok": false, "error": "无法创建模型目录 %s (%s)" % [dst_dir, error_string(mk_err)]}

	var src_info := inspect_model_dir(model_root)
	var files_dict: Dictionary = src_info.get("files", {})
	var wanted_names: Array[String] = []
	for key in ["tokens", "encoder", "decoder", "joiner"]:
		var p := str(files_dict.get(key, ""))
		if not p.is_empty():
			wanted_names.append(p.get_file())

	# Copy selected model files (plus README/bpe if present, skipping unused fp32 duplicates when int8 exists).
	var d := DirAccess.open(model_root)
	if d != null:
		d.list_dir_begin()
		var item := d.get_next()
		while not item.is_empty():
			if not d.current_is_dir():
				var is_selected := wanted_names.has(item)
				var is_extra_small := item.to_lower() == "bpe.model" or item.to_lower().ends_with(".md")
				if is_selected or is_extra_small:
					var cp_err := _copy_file_overwrite(model_root.path_join(item), dst_dir.path_join(item))
					if cp_err != OK:
						d.list_dir_end()
						return {"ok": false, "error": "复制模型文件失败 %s (%s)" % [item, error_string(cp_err)]}
			item = d.get_next()
		d.list_dir_end()

	var verified := inspect_model_dir(dst_dir)
	if not bool(verified.get("ok", false)):
		return {
			"ok": false,
			"error": "安装后的模型校验失败，缺少: %s" % ", ".join(verified.get("missing", [])),
			"model": verified,
		}
	return {
		"ok": true,
		"model_dir": dst_dir,
		"model": verified,
	}


static func find_extracted_model_dir(root_dir: String) -> String:
	var root_check := inspect_model_dir(root_dir)
	if bool(root_check.get("ok", false)):
		return root_dir
	var queue: Array[String] = [root_dir]
	var depth := 0
	while not queue.is_empty() and depth < 5:
		var next_queue: Array[String] = []
		for dir_path in queue:
			var d := DirAccess.open(dir_path)
			if d == null:
				continue
			d.list_dir_begin()
			var item := d.get_next()
			while not item.is_empty():
				if d.current_is_dir() and not item.begins_with("."):
					var sub := dir_path.path_join(item)
					if bool(inspect_model_dir(sub).get("ok", false)):
						d.list_dir_end()
						return sub
					next_queue.append(sub)
				item = d.get_next()
			d.list_dir_end()
		queue = next_queue
		depth += 1
	return ""


static func remove_dir_recursive(dir_path: String) -> void:
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var item := d.get_next()
	while not item.is_empty():
		if item != "." and item != "..":
			var full := dir_path.path_join(item)
			if d.current_is_dir():
				remove_dir_recursive(full)
			else:
				DirAccess.remove_absolute(full)
		item = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(dir_path)


static func _pick_onnx(entries: Array[String], prefix: String, want_int8: bool) -> String:
	var fallback := ""
	for item in entries:
		var lower := item.to_lower()
		if not lower.begins_with(prefix) or not lower.ends_with(".onnx"):
			continue
		var has_int8 := lower.contains(".int8.")
		if want_int8 and has_int8:
			return item
		if not want_int8 and not has_int8:
			return item
		if prefix == "decoder" and want_int8 and fallback.is_empty():
			# Note: official sherpa-onnx bilingual zh-en release ships int8 encoder/joiner and non-int8 decoder.
			fallback = item
	return fallback


static func _find_file_recursive(root_dir: String, target_filename: String) -> String:
	var direct := root_dir.path_join(target_filename)
	if FileAccess.file_exists(direct):
		return direct
	var queue: Array[String] = [root_dir]
	var depth := 0
	while not queue.is_empty() and depth < 6:
		var next_queue: Array[String] = []
		for dir_path in queue:
			var d := DirAccess.open(dir_path)
			if d == null:
				continue
			d.list_dir_begin()
			var item := d.get_next()
			while not item.is_empty():
				if item == "." or item == "..":
					item = d.get_next()
					continue
				var sub := dir_path.path_join(item)
				if d.current_is_dir():
					next_queue.append(sub)
				elif item == target_filename:
					d.list_dir_end()
					return sub
				item = d.get_next()
			d.list_dir_end()
		queue = next_queue
		depth += 1
	return ""


static func _candidate_lib_dirs(bin_dir: String) -> Array[String]:
	var out: Array[String] = [bin_dir]
	var parent := bin_dir.get_base_dir()
	var sibling_lib := parent.path_join("lib")
	if sibling_lib != bin_dir and DirAccess.dir_exists_absolute(sibling_lib):
		out.append(sibling_lib)
	return out


static func _is_runtime_lib_file(filename: String, target_os: String) -> bool:
	var lower := filename.to_lower()
	if target_os == "Windows":
		return lower.ends_with(".dll")
	if target_os == "macOS":
		return lower.ends_with(".dylib") or lower.contains(".dylib.")
	return lower.ends_with(".so") or lower.contains(".so.")


static func _copy_file_overwrite(src: String, dst: String) -> Error:
	if FileAccess.file_exists(dst):
		DirAccess.remove_absolute(dst)
	return DirAccess.copy_absolute(src, dst)


static func _ensure_executable_bit(bin_path: String, target_os: String) -> void:
	if target_os == "Windows":
		return
	var out: Array = []
	OS.execute("chmod", PackedStringArray(["+x", bin_path]), out, true)


# ---- Instance Download Orchestration ----

func _install_root() -> String:
	if not custom_install_root_override.is_empty():
		return custom_install_root_override.rstrip("/\\").replace("\\", "/")
	return default_install_root()


func _temp_root() -> String:
	return _install_root().path_join(TEMP_SUBDIR)


func _steps_from_model_plan(plan: Dictionary) -> Array[Dictionary]:
	var steps: Array[Dictionary] = []
	var mode := str(plan.get("mode", ""))
	if mode == "archive":
		var url := str(plan.get("archive_url", "")).strip_edges()
		if not url.is_empty():
			steps.append({
				"type": "model_archive",
				"label": "流式 Zipformer 双语模型压缩包",
				"url": url,
				"archive_name": "streaming-zipformer-zh-en.tar.bz2",
			})
	elif mode == "files":
		var raw_files: Array = plan.get("files", [])
		for entry in raw_files:
			if not (entry is Dictionary):
				continue
			var d := entry as Dictionary
			var fname := str(d.get("name", "")).strip_edges()
			var furl := str(d.get("url", "")).strip_edges()
			if fname.is_empty() or furl.is_empty():
				continue
			steps.append({
				"type": "model_file",
				"label": fname,
				"file_name": fname,
				"url": furl,
				"total_files": raw_files.size(),
			})
	return steps


func _fail_immediately(kind: String, reason: String) -> void:
	_busy = false
	_phase = "error"
	_message = reason
	_emit_state()
	task_finished.emit(false, kind, reason, {})


func _start_steps(kind: String, steps: Array[Dictionary]) -> bool:
	var root := _install_root()
	var mk_err := DirAccess.make_dir_recursive_absolute(_temp_root())
	if mk_err != OK:
		_fail_immediately(kind, "无法创建临时下载目录 (%s)" % error_string(mk_err))
		return false
	DirAccess.make_dir_recursive_absolute(root)

	_busy = true
	_cancelled = false
	_task_kind = kind
	_steps = steps
	_step_idx = -1
	_last_summary = {}
	_current_downloaded_bytes = 0
	_current_total_bytes = 0
	_begin_next_step()
	return true


func _begin_next_step() -> void:
	_cleanup_active_temps()
	if _cancelled:
		return
	_step_idx += 1
	if _step_idx >= _steps.size():
		_finish_all_steps_ok()
		return

	var step: Dictionary = _steps[_step_idx]
	var step_type := str(step.get("type", ""))
	var label := str(step.get("label", ""))
	var url := str(step.get("url", ""))

	var tmp_name := ""
	if step_type == "model_file":
		var model_tmp_dir := _temp_root().path_join("model_files")
		DirAccess.make_dir_recursive_absolute(model_tmp_dir)
		tmp_name = model_tmp_dir.path_join(str(step.get("file_name", "part")) + ".tmp")
	else:
		tmp_name = _temp_root().path_join(str(step.get("archive_name", "download.tar.bz2")) + ".tmp")

	if FileAccess.file_exists(tmp_name):
		DirAccess.remove_absolute(tmp_name)

	_active_download_tmp = tmp_name
	_current_downloaded_bytes = 0
	_current_total_bytes = 0
	_phase = "downloading"
	_message = "正在下载 (%d/%d): %s" % [_step_idx + 1, _steps.size(), label]
	_emit_state()

	_http.download_file = tmp_name
	var req_err := _http.request(url)
	if req_err != OK:
		_abort_with_error("发起下载请求失败 (%s): %s" % [error_string(req_err), url])


func _on_http_request_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if _cancelled or not _busy:
		_cleanup_active_temps()
		return

	if result != HTTPRequest.RESULT_SUCCESS:
		_abort_with_error("网络下载失败 (%s)" % _http_result_label(result))
		return
	if response_code < 200 or response_code >= 300:
		_abort_with_error("下载服务器返回错误状态码 HTTP %d" % response_code)
		return
	if not FileAccess.file_exists(_active_download_tmp):
		_abort_with_error("下载文件未写入磁盘")
		return

	var step: Dictionary = _steps[_step_idx]
	var step_type := str(step.get("type", ""))

	if step_type == "model_file":
		var tmp_dir := _active_download_tmp.get_base_dir()
		var final_tmp_file := tmp_dir.path_join(str(step.get("file_name", "")))
		if FileAccess.file_exists(final_tmp_file):
			DirAccess.remove_absolute(final_tmp_file)
		var rn_err := DirAccess.rename_absolute(_active_download_tmp, final_tmp_file)
		if rn_err != OK:
			_abort_with_error("重命名模型临时文件失败 (%s)" % error_string(rn_err))
			return
		_active_download_tmp = ""
		if _is_last_model_file_step(_step_idx):
			var installed := install_extracted_model(tmp_dir, _install_root())
			remove_dir_recursive(tmp_dir)
			if not bool(installed.get("ok", false)):
				_abort_with_error(str(installed.get("error", "安装模型文件失败")))
				return
			_last_summary["model_dir"] = installed.get("model_dir", "")
		_begin_next_step()
		return

	# Archive step: extract in background thread so UI stays responsive.
	var extract_dir := _temp_root().path_join("extract_%s_%d" % [step_type, Time.get_ticks_msec()])
	remove_dir_recursive(extract_dir)
	_active_extract_dir = extract_dir
	_phase = "extracting"
	_message = "正在解压并安装: %s..." % str(step.get("label", ""))
	_emit_state()

	_start_extract_thread(_active_download_tmp, extract_dir, step_type)


func _start_extract_thread(archive_path: String, extract_dir: String, step_type: String) -> void:
	if _extract_thread != null and _extract_thread.is_started():
		_extract_thread.wait_to_finish()
	_extract_thread = Thread.new()
	_extract_pending = true
	_extract_mutex.lock()
	_extract_result = {}
	_extract_mutex.unlock()
	var err := _extract_thread.start(_thread_extract_worker.bind(archive_path, extract_dir, step_type, _install_root()))
	if err != OK:
		_extract_pending = false
		_abort_with_error("无法启动解压线程 (%s)" % error_string(err))


func _thread_extract_worker(archive_path: String, extract_dir: String, step_type: String, install_root: String) -> void:
	var ext := extract_tar_bz2_sync(archive_path, extract_dir)
	var out: Dictionary = ext
	if bool(ext.get("ok", false)):
		if step_type == "binary_archive":
			out = install_extracted_binary(extract_dir, install_root)
		elif step_type == "model_archive":
			out = install_extracted_model(extract_dir, install_root)
	_extract_mutex.lock()
	_extract_result = out
	_extract_mutex.unlock()


func _on_extract_completed(res: Dictionary) -> void:
	var step: Dictionary = _steps[_step_idx] if _step_idx >= 0 and _step_idx < _steps.size() else {}
	var step_type := str(step.get("type", ""))
	_cleanup_active_temps()
	if _cancelled:
		return
	if not bool(res.get("ok", false)):
		_abort_with_error(str(res.get("error", "解压安装失败")))
		return
	if step_type == "binary_archive":
		_last_summary["bin_path"] = res.get("bin_path", "")
	elif step_type == "model_archive":
		_last_summary["model_dir"] = res.get("model_dir", "")
	_begin_next_step()


func _finish_all_steps_ok() -> void:
	remove_dir_recursive(_temp_root())
	_busy = false
	_phase = "done"
	var kind := _task_kind
	_steps.clear()
	_step_idx = -1
	var msg := "ASR 资源安装完成"
	if kind == "binary":
		msg = "ASR 可执行文件与运行时安装完成"
	elif kind == "model":
		msg = "ASR 语音模型安装完成"
	elif kind == "all":
		msg = "ASR 可执行文件与语音模型全部安装完成"
	_message = msg
	_emit_state()
	task_finished.emit(true, kind, msg, _last_summary.duplicate(true))


func _abort_with_error(reason: String) -> void:
	_cleanup_active_temps()
	remove_dir_recursive(_temp_root())
	_busy = false
	_phase = "error"
	_message = reason
	var kind := _task_kind
	_steps.clear()
	_step_idx = -1
	_emit_state()
	task_finished.emit(false, kind, reason, {})


func _cleanup_active_temps() -> void:
	if not _active_download_tmp.is_empty() and FileAccess.file_exists(_active_download_tmp):
		DirAccess.remove_absolute(_active_download_tmp)
	_active_download_tmp = ""
	if not _active_extract_dir.is_empty():
		remove_dir_recursive(_active_extract_dir)
	_active_extract_dir = ""


func _is_last_model_file_step(idx: int) -> bool:
	if idx + 1 >= _steps.size():
		return true
	return str(_steps[idx + 1].get("type", "")) != "model_file"


func _emit_state() -> void:
	state_changed.emit(get_state())


static func _http_result_label(res: int) -> String:
	match res:
		HTTPRequest.RESULT_CANT_CONNECT:
			return "无法连接到服务器"
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "域名解析失败"
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "网络连接中断"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS 握手失败"
		HTTPRequest.RESULT_NO_RESPONSE:
			return "服务器无响应"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "响应体超出大小限制"
		HTTPRequest.RESULT_TIMEOUT:
			return "下载超时"
		HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "写入本地文件失败"
		_:
			return "HTTP 错误 #%d" % res
