extends SceneTree

const AsrAssetDownloaderScript = preload("res://src/bot/AsrAssetDownloader.gd")
const SettingsTabScript = preload("res://src/ui/menu/SettingsTab.gd")
const InWorldHudScript = preload("res://src/ui/hud/InWorldHud.gd")
const AppStateScript = preload("res://src/autoload/AppState.gd")


class LoopbackHttpServer:
	var server := TCPServer.new()
	var port: int = 0
	var routes: Dictionary = {} # path -> Dictionary{code, headers, body, hang_after_headers}
	var _clients: Array[Dictionary] = []

	func start() -> bool:
		for p in range(38900, 39100):
			if server.listen(p, "127.0.0.1") == OK:
				port = p
				return true
		return false

	func stop() -> void:
		for c in _clients:
			var peer: StreamPeerTCP = c["peer"]
			if peer != null:
				peer.disconnect_from_host()
		_clients.clear()
		if server.is_listening():
			server.stop()

	func poll() -> void:
		while server.is_connection_available():
			var peer := server.take_connection()
			if peer != null:
				_clients.append({"peer": peer, "buf": ""})

		var keep: Array[Dictionary] = []
		for c in _clients:
			var peer: StreamPeerTCP = c["peer"]
			peer.poll()
			var st := peer.get_status()
			if st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE:
				continue
			var avail := peer.get_available_bytes()
			if avail > 0:
				var chunk := peer.get_utf8_string(avail)
				c["buf"] = str(c["buf"]) + chunk
				var buf_str := str(c["buf"])
				var hdr_end := buf_str.find("\r\n\r\n")
				if hdr_end >= 0:
					_handle_request(peer, buf_str.substr(0, hdr_end))
					c["handled"] = true
			if not bool(c.get("hang", false)) and bool(c.get("handled", false)):
				peer.disconnect_from_host()
			else:
				keep.append(c)
		_clients = keep

	func _handle_request(peer: StreamPeerTCP, raw_req: String) -> void:
		var lines := raw_req.split("\r\n")
		var path := "/"
		if lines.size() > 0:
			var parts := lines[0].split(" ")
			if parts.size() >= 2:
				path = parts[1]
		var route: Dictionary = routes.get(path, {"code": 404, "body": "Not Found".to_utf8_buffer()})
		var code := int(route.get("code", 200))
		var status_text := "OK"
		if code == 302:
			status_text = "Found"
		elif code == 404:
			status_text = "Not Found"

		var body: PackedByteArray = route.get("body", PackedByteArray())
		var hang := bool(route.get("hang", false))
		var total_len := int(route.get("content_length", body.size()))
		var hdr := "HTTP/1.1 %d %s\r\nContent-Length: %d\r\nConnection: close\r\n" % [code, status_text, total_len]
		var extra_hdrs: Dictionary = route.get("headers", {})
		for k in extra_hdrs.keys():
			hdr += "%s: %s\r\n" % [str(k), str(extra_hdrs[k])]
		hdr += "\r\n"
		peer.put_data(hdr.to_utf8_buffer())
		if not body.is_empty():
			peer.put_data(body)
		if hang:
			# Keep connection open cleanly until server stops or client disconnects.
			for c in _clients:
				if c["peer"] == peer:
					c["hang"] = true


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _assert_eq(a: Variant, b: Variant, msg: String) -> void:
	if a != b:
		_fail("%s (got=%s expected=%s)" % [msg, str(a), str(b)])


func _write_bytes(path: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	_assert_true(f != null, "Failed to open file for write: " + path)
	f.store_buffer(data)
	f.close()


func _make_tar_bz2(source_parent_dir: String, entry_name: String, out_archive: String) -> void:
	var out: Array = []
	var code := OS.execute("tar", PackedStringArray(["-cjf", out_archive, "-C", source_parent_dir, entry_name]), out, true)
	_assert_eq(code, 0, "tar -cjf failed for %s: %s" % [entry_name, "\n".join(out)])


func _test_urls_and_mirrors() -> void:
	var win_url := AsrAssetDownloaderScript.get_binary_archive_url("Windows", "")
	_assert_true(win_url.contains("v1.13.8") and win_url.ends_with("win-x64-shared-MT-Release-no-tts.tar.bz2"), "Windows URL mismatch: " + win_url)

	var mac_url := AsrAssetDownloaderScript.get_binary_archive_url("macOS", "")
	_assert_true(mac_url.contains("osx-universal2-shared-no-tts.tar.bz2"), "macOS URL mismatch: " + mac_url)
	_assert_eq(AsrAssetDownloaderScript.default_bin_asset_path("macOS"), "assets/asr/sherpa-onnx-online-websocket-server", "macOS binary path")
	_assert_eq(AsrAssetDownloaderScript.default_bin_asset_path("Windows"), "assets/asr/sherpa-onnx-online-websocket-server.exe", "Windows binary path")

	var lin_url := AsrAssetDownloaderScript.get_binary_archive_url("Linux", "")
	_assert_true(lin_url.contains("linux-x64-shared-no-tts.tar.bz2"), "Linux URL mismatch: " + lin_url)

	_assert_eq(AsrAssetDownloaderScript.get_binary_archive_url("Android", ""), "", "Unsupported OS should return empty URL")

	var mirrored := AsrAssetDownloaderScript.apply_github_mirror(win_url, "https://ghfast.top")
	_assert_eq(mirrored, "https://ghfast.top/" + win_url, "Mirror prefix without slash mismatch")

	var mirrored2 := AsrAssetDownloaderScript.apply_github_mirror(win_url, "https://ghfast.top/")
	_assert_eq(mirrored2, "https://ghfast.top/" + win_url, "Mirror prefix with slash mismatch")

	var untouched := AsrAssetDownloaderScript.apply_github_mirror("https://huggingface.co/test/tokens.txt", "https://ghfast.top/")
	_assert_eq(untouched, "https://huggingface.co/test/tokens.txt", "Non-GitHub URL should not get GitHub mirror prefix")

	var hf_plan := AsrAssetDownloaderScript.get_model_download_plan(AsrAssetDownloaderScript.MODEL_SOURCE_HF, "")
	_assert_eq(hf_plan.get("mode", ""), "files", "HF plan mode mismatch")
	_assert_eq((hf_plan.get("files", []) as Array).size(), 4, "HF plan should list 4 int8 model files")

	var mirror_plan := AsrAssetDownloaderScript.get_model_download_plan(AsrAssetDownloaderScript.MODEL_SOURCE_HF_MIRROR, "")
	var m_files: Array = mirror_plan.get("files", [])
	_assert_true(str(m_files[0].get("url", "")).begins_with("https://hf-mirror.com/"), "HF-Mirror URL mismatch")

	var gh_plan := AsrAssetDownloaderScript.get_model_download_plan(AsrAssetDownloaderScript.MODEL_SOURCE_GITHUB_ARCHIVE, "https://ghfast.top")
	_assert_eq(gh_plan.get("mode", ""), "archive", "GitHub archive plan mode mismatch")
	_assert_true(str(gh_plan.get("archive_url", "")).begins_with("https://ghfast.top/https://github.com/"), "GitHub archive mirror mismatch")


func _build_fixture_archives(tmp_root: String) -> Dictionary:
	var staging := tmp_root.path_join("staging")
	AsrAssetDownloaderScript.remove_dir_recursive(staging)

	# 1. Binary archive fixture
	var bin_pkg_name := "sherpa-onnx-v1.13.8-win-x64-shared-MT-Release-no-tts"
	var bin_dir := staging.path_join(bin_pkg_name).path_join("bin")
	var bin_name := AsrAssetDownloaderScript.default_bin_filename()
	_write_bytes(bin_dir.path_join(bin_name), "FAKE_BIN".to_utf8_buffer())
	_write_bytes(bin_dir.path_join("unrelated-tool.exe"), "SKIP_ME".to_utf8_buffer())
	for dll in AsrAssetDownloaderScript.WIN_REQUIRED_DLLS:
		_write_bytes(bin_dir.path_join(dll), ("FAKE_" + dll).to_utf8_buffer())
	var bin_archive := tmp_root.path_join("fixture_bin.tar.bz2")
	_make_tar_bz2(staging, bin_pkg_name, bin_archive)

	# 2. Model archive fixture (both int8 & fp32 files, plus bpe.model)
	var model_pkg_name := "sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20"
	var model_src := staging.path_join(model_pkg_name)
	_write_bytes(model_src.path_join("tokens.txt"), "a 0\n".to_utf8_buffer())
	_write_bytes(model_src.path_join("encoder-epoch-99-avg-1.int8.onnx"), "ENC_INT8".to_utf8_buffer())
	_write_bytes(model_src.path_join("encoder-epoch-99-avg-1.onnx"), "ENC_FP32".to_utf8_buffer())
	_write_bytes(model_src.path_join("decoder-epoch-99-avg-1.onnx"), "DEC_ONNX".to_utf8_buffer())
	_write_bytes(model_src.path_join("joiner-epoch-99-avg-1.int8.onnx"), "JOI_INT8".to_utf8_buffer())
	_write_bytes(model_src.path_join("joiner-epoch-99-avg-1.onnx"), "JOI_FP32".to_utf8_buffer())
	_write_bytes(model_src.path_join("bpe.model"), "BPE".to_utf8_buffer())
	var model_archive := tmp_root.path_join("fixture_model.tar.bz2")
	_make_tar_bz2(staging, model_pkg_name, model_archive)

	return {
		"bin_archive": bin_archive,
		"model_archive": model_archive,
	}


func _test_extract_and_inspect(tmp_root: String, fixtures: Dictionary) -> void:
	var install_root := tmp_root.path_join("sync_install")
	AsrAssetDownloaderScript.remove_dir_recursive(install_root)

	# Before install -> not ready
	var before_info := AsrAssetDownloaderScript.inspect_all("", "", install_root)
	_assert_true(not bool(before_info.get("ready", false)), "Empty install_root should not be ready")

	# Extract & install binary
	var ext_bin_dir := tmp_root.path_join("ext_bin")
	AsrAssetDownloaderScript.remove_dir_recursive(ext_bin_dir)
	var ext_res := AsrAssetDownloaderScript.extract_tar_bz2_sync(str(fixtures["bin_archive"]), ext_bin_dir)
	_assert_true(bool(ext_res.get("ok", false)), "extract_tar_bz2_sync failed for binary: " + str(ext_res))

	var inst_bin := AsrAssetDownloaderScript.install_extracted_binary(ext_bin_dir, install_root)
	_assert_true(bool(inst_bin.get("ok", false)), "install_extracted_binary failed: " + str(inst_bin))
	_assert_true(not FileAccess.file_exists(install_root.path_join("unrelated-tool.exe")), "Unrelated tool should not be copied")

	# Missing DLL detection on Windows
	var broken_dir := tmp_root.path_join("broken_bin")
	AsrAssetDownloaderScript.remove_dir_recursive(broken_dir)
	var broken_bin := broken_dir.path_join(AsrAssetDownloaderScript.default_bin_filename("Windows"))
	_write_bytes(broken_bin, "ONLY_EXE".to_utf8_buffer())
	var broken_chk := AsrAssetDownloaderScript.inspect_binary(broken_bin, "Windows")
	_assert_true(not bool(broken_chk.get("ok", false)), "Binary without DLLs must fail Windows inspection")
	_assert_eq((broken_chk.get("missing_libs", []) as Array).size(), 4, "All 4 DLLs should be reported missing")

	# Extract & install model (verify int8 preference & fp32 exclusion)
	var ext_mod_dir := tmp_root.path_join("ext_model")
	AsrAssetDownloaderScript.remove_dir_recursive(ext_mod_dir)
	var ext_mres := AsrAssetDownloaderScript.extract_tar_bz2_sync(str(fixtures["model_archive"]), ext_mod_dir)
	_assert_true(bool(ext_mres.get("ok", false)), "extract_tar_bz2_sync failed for model: " + str(ext_mres))

	var inst_mod := AsrAssetDownloaderScript.install_extracted_model(ext_mod_dir, install_root)
	_assert_true(bool(inst_mod.get("ok", false)), "install_extracted_model failed: " + str(inst_mod))
	var model_dir := str(inst_mod.get("model_dir", ""))
	_assert_true(FileAccess.file_exists(model_dir.path_join("encoder-epoch-99-avg-1.int8.onnx")), "int8 encoder should be installed")
	_assert_true(not FileAccess.file_exists(model_dir.path_join("encoder-epoch-99-avg-1.onnx")), "unused fp32 encoder should be skipped when int8 is present")
	_assert_true(FileAccess.file_exists(model_dir.path_join("bpe.model")), "bpe.model should be preserved")

	var mod_chk := AsrAssetDownloaderScript.inspect_model_dir(model_dir)
	_assert_true(bool(mod_chk.get("ok", false)), "inspect_model_dir should pass")
	_assert_eq(mod_chk.get("variant", ""), "int8", "Variant should be int8")

	var all_chk := AsrAssetDownloaderScript.inspect_all("", "", install_root)
	_assert_true(bool(all_chk.get("ready", false)), "inspect_all should report ready after both binary and model install")


func _test_loopback_download_and_cancel(tmp_root: String, fixtures: Dictionary) -> void:
	var srv := LoopbackHttpServer.new()
	_assert_true(srv.start(), "Failed to start local TCPServer")

	var base_url := "http://127.0.0.1:%d" % srv.port
	var bin_bytes := FileAccess.get_file_as_bytes(str(fixtures["bin_archive"]))
	_assert_true(bin_bytes.size() > 0, "Fixture bin archive is empty")

	srv.routes = {
		"/redirect-bin.tar.bz2": {
			"code": 302,
			"headers": {"Location": base_url + "/bin.tar.bz2"},
			"body": PackedByteArray(),
		},
		"/bin.tar.bz2": {
			"code": 200,
			"body": bin_bytes,
		},
		"/model/tokens.txt": {"code": 200, "body": "tok 0\n".to_utf8_buffer()},
		"/model/encoder-epoch-99-avg-1.int8.onnx": {"code": 200, "body": "E8".to_utf8_buffer()},
		"/model/decoder-epoch-99-avg-1.onnx": {"code": 200, "body": "D".to_utf8_buffer()},
		"/model/joiner-epoch-99-avg-1.int8.onnx": {"code": 200, "body": "J8".to_utf8_buffer()},
		"/slow-bin.tar.bz2": {
			"code": 200,
			"content_length": 1048576,
			"body": "PARTIAL".to_utf8_buffer(),
			"hang": true,
		},
	}

	var install_root := tmp_root.path_join("loopback_install")
	AsrAssetDownloaderScript.remove_dir_recursive(install_root)

	var dl := AsrAssetDownloaderScript.new()
	dl.custom_install_root_override = install_root
	dl.custom_binary_url_override = base_url + "/redirect-bin.tar.bz2"
	dl.custom_model_plan_override = {
		"mode": "files",
		"files": [
			{"name": "tokens.txt", "url": base_url + "/model/tokens.txt"},
			{"name": "encoder-epoch-99-avg-1.int8.onnx", "url": base_url + "/model/encoder-epoch-99-avg-1.int8.onnx"},
			{"name": "decoder-epoch-99-avg-1.onnx", "url": base_url + "/model/decoder-epoch-99-avg-1.onnx"},
			{"name": "joiner-epoch-99-avg-1.int8.onnx", "url": base_url + "/model/joiner-epoch-99-avg-1.int8.onnx"},
		],
	}
	root.add_child(dl)
	await process_frame

	var finished := {"done": false, "ok": false, "kind": "", "msg": "", "res": {}}
	dl.task_finished.connect(func(ok: bool, kind: String, msg: String, res: Dictionary) -> void:
		finished["done"] = true
		finished["ok"] = ok
		finished["kind"] = kind
		finished["msg"] = msg
		finished["res"] = res
	)

	var started := dl.start_download_all()
	_assert_true(started, "start_download_all should return true")
	_assert_true(dl.is_busy(), "Downloader should be busy")

	var frames := 0
	while not bool(finished["done"]) and frames < 600:
		srv.poll()
		await process_frame
		frames += 1

	_assert_true(bool(finished["done"]), "Loopback start_download_all timed out")
	_assert_true(bool(finished["ok"]), "Loopback start_download_all failed: " + str(finished["msg"]))
	_assert_eq(finished["kind"], "all", "Finished kind should be all")

	var check := dl.inspect_local()
	_assert_true(bool(check.get("ready", false)), "Loopback installed assets should pass inspect_local()")
	_assert_true(not DirAccess.dir_exists_absolute(install_root.path_join(AsrAssetDownloaderScript.TEMP_SUBDIR)), "_tmp dir should be cleaned up")

	# Test mid-download cancel()
	finished["done"] = false
	dl.custom_binary_url_override = base_url + "/slow-bin.tar.bz2"
	_assert_true(dl.start_download_binary(), "start_download_binary on slow route should start")
	for _i in range(20):
		srv.poll()
		await process_frame
	dl.cancel()
	await process_frame
	_assert_true(not dl.is_busy(), "Downloader should not remain busy after cancel()")
	_assert_true(bool(finished["done"]), "task_finished should fire on cancel()")
	_assert_true(not bool(finished["ok"]), "Cancelled task ok must be false")
	_assert_true(bool((finished["res"] as Dictionary).get("cancelled", false)), "Cancelled result flag must be true")
	_assert_true(not FileAccess.file_exists(install_root.path_join(AsrAssetDownloaderScript.TEMP_SUBDIR).path_join("sherpa-onnx-bin.tar.bz2.tmp")), "Temp archive must be deleted after cancel")

	dl.queue_free()
	await process_frame
	srv.stop()


func _collect_visible_overflow(node: Control, vp: Vector2, path_prefix: String = "") -> Array[String]:
	var bad: Array[String] = []
	if not node.visible:
		return bad
	var r := node.get_global_rect()
	var nm := path_prefix + "/" + node.name
	if r.size.x > 0.0 and r.size.y > 0.0:
		if r.end.x > vp.x + 2.0 or r.position.x < -2.0:
			bad.append("%s rect=%s > vp=%s" % [nm, str(r), str(vp)])
	for ch in node.get_children():
		if ch is Control:
			bad.append_array(_collect_visible_overflow(ch as Control, vp, nm))
	return bad


func _test_settings_tab_ui_and_bounds(tmp_root: String) -> void:
	var tab := SettingsTabScript.new()
	tab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(tab)
	await process_frame
	await process_frame

	var dl := tab.get_asr_downloader()
	_assert_true(dl != null, "SettingsTab must instantiate AsrAssetDownloader")

	var install_root := tmp_root.path_join("loopback_install")
	dl.custom_install_root_override = install_root
	tab.select_section("bot")
	await process_frame

	# Check overflow across 960x640 and 1280x800
	for vp in [Vector2(960, 640), Vector2(1280, 800)]:
		root.size = Vector2i(int(vp.x), int(vp.y))
		tab.size = vp
		await process_frame
		await process_frame
		var overflows := _collect_visible_overflow(tab, vp)
		_assert_eq(overflows.size(), 0, "SettingsTab bot section overflow at %s: %s" % [str(vp), "; ".join(overflows)])

	# Verify inspect button populates edits when current defaults don't exist
	tab._on_asr_inspect_pressed()
	await process_frame
	_assert_eq(tab._bot_asr_bin_edit.text, AsrAssetDownloaderScript.default_bin_install_path(install_root), "Inspect should auto-fill detected binary path")
	_assert_eq(tab._bot_asr_model_edit.text, AsrAssetDownloaderScript.default_model_install_dir(install_root), "Inspect should auto-fill detected model dir")
	_assert_true(tab._asr_bin_status_lbl.text.contains("就绪"), "Binary status label should indicate ready")
	_assert_true(tab._asr_model_status_lbl.text.contains("就绪"), "Model status label should indicate ready")

	tab.queue_free()
	await process_frame


func _test_in_world_hud_asr_panel_reenter_room() -> void:
	var created_state := false
	var app_state := root.get_node_or_null("AppState")
	if app_state == null:
		app_state = AppStateScript.new()
		app_state.name = "AppState"
		root.add_child(app_state)
		created_state = true
		await process_frame
	var prev_bot_status: Dictionary = (app_state.bot_status as Dictionary).duplicate(true)

	var hud := InWorldHudScript.new()
	root.add_child(hud)
	await process_frame

	var active_status := {
		"active": true,
		"effectiveListenAddr": "127.0.0.1:25600",
		"asr": {
			"enabled": true,
			"running": true,
			"totalCount": 3,
		},
	}
	app_state.apply_bot_status(active_status)
	await process_frame
	_assert_true(hud._asr_panel != null, "InWorldHud must create _asr_panel")
	_assert_true(hud._asr_panel.visible, "_asr_panel should be visible when bot is active in world")

	# Simulate leaving room -> Main opens main menu (sets _menu_open = true and hides _asr_panel)
	hud.set_menu_open(true)
	_assert_true(not hud._asr_panel.visible, "_asr_panel should hide while main menu is open")

	# Simulate re-entering room -> Main hides menu directly and calls reset_for_session()
	hud.reset_for_session()
	_assert_true(hud._asr_panel.visible, "_asr_panel must become visible again on reset_for_session() when bot is active")

	# Simulate quick panel toggle and live bot status update while quick panel is open
	hud.set_quick_panel_open(true)
	_assert_true(not hud._asr_panel.visible, "_asr_panel should hide when quick panel is open")
	app_state.apply_bot_status(active_status)
	_assert_true(not hud._asr_panel.visible, "_asr_panel must stay hidden on bot_status update while quick panel is open")
	hud.set_quick_panel_open(false)
	_assert_true(hud._asr_panel.visible, "_asr_panel should restore when quick panel closes")

	if prev_bot_status.is_empty():
		app_state.apply_bot_status({"active": false})
	else:
		app_state.apply_bot_status(prev_bot_status)
	hud.queue_free()
	if created_state:
		app_state.queue_free()
	await process_frame


func _test_in_world_hud_chat_compose_allows_hud_clicks() -> void:
	var created_state := false
	var app_state := root.get_node_or_null("AppState")
	if app_state == null:
		app_state = AppStateScript.new()
		app_state.name = "AppState"
		root.add_child(app_state)
		created_state = true
		await process_frame
	var prev_bot_status: Dictionary = (app_state.bot_status as Dictionary).duplicate(true)

	root.size = Vector2i(1280, 800)
	var hud := InWorldHudScript.new()
	hud.size = Vector2(1280, 800)
	root.add_child(hud)
	await process_frame
	await process_frame

	app_state.apply_bot_status({
		"active": true,
		"manualTakeover": true,
		"effectiveListenAddr": "127.0.0.1:25600",
		"asr": {"enabled": true, "running": true, "totalCount": 1},
	})
	await process_frame

	_assert_eq(hud._bot_takeover_btn.focus_mode, Control.FOCUS_NONE, "_bot_takeover_btn should use FOCUS_NONE")
	_assert_eq(hud._bot_disconnect_btn.focus_mode, Control.FOCUS_NONE, "_bot_disconnect_btn should use FOCUS_NONE")
	_assert_eq(hud._asr_collapse_btn.focus_mode, Control.FOCUS_NONE, "_asr_collapse_btn should use FOCUS_NONE")

	var closed_state := {"count": 0}
	hud.chat_compose_closed.connect(func() -> void:
		closed_state["count"] = int(closed_state["count"]) + 1
	)

	hud._open_chat_compose()
	await process_frame
	_assert_true(hud._chat_compose_open, "Chat compose should be open")

	# 1. Left-click on _bot_takeover_btn inside _bot_bar must NOT close chat compose
	var mb_bar := InputEventMouseButton.new()
	mb_bar.button_index = MOUSE_BUTTON_LEFT
	mb_bar.pressed = true
	mb_bar.position = hud._bot_takeover_btn.get_global_rect().get_center()
	hud._input(mb_bar)
	_assert_true(hud._chat_compose_open, "Click inside _bot_bar must keep chat compose open")
	_assert_eq(closed_state["count"], 0, "chat_compose_closed must not emit when clicking _bot_bar")

	# 2. Left-click on _asr_collapse_btn inside _asr_panel must NOT close chat compose
	var mb_asr := InputEventMouseButton.new()
	mb_asr.button_index = MOUSE_BUTTON_LEFT
	mb_asr.pressed = true
	mb_asr.position = hud._asr_collapse_btn.get_global_rect().get_center()
	hud._input(mb_asr)
	_assert_true(hud._chat_compose_open, "Click inside _asr_panel must keep chat compose open")
	_assert_eq(closed_state["count"], 0, "chat_compose_closed must not emit when clicking _asr_panel")

	# 3. Mouse wheel outside HUD must NOT close chat compose
	var mb_wheel := InputEventMouseButton.new()
	mb_wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	mb_wheel.pressed = true
	mb_wheel.position = Vector2(640, 400)
	hud._input(mb_wheel)
	_assert_true(hud._chat_compose_open, "Mouse wheel outside HUD must keep chat compose open")
	_assert_eq(closed_state["count"], 0, "chat_compose_closed must not emit on wheel")

	# 4. Left-click on empty viewport area outside interactive HUD MUST close chat compose
	var mb_empty := InputEventMouseButton.new()
	mb_empty.button_index = MOUSE_BUTTON_LEFT
	mb_empty.pressed = true
	mb_empty.position = Vector2(640, 400)
	hud._input(mb_empty)
	_assert_true(not hud._chat_compose_open, "Left click outside interactive HUD must close chat compose")
	_assert_eq(closed_state["count"], 1, "chat_compose_closed should emit once when clicking outside interactive HUD")

	if prev_bot_status.is_empty():
		app_state.apply_bot_status({"active": false})
	else:
		app_state.apply_bot_status(prev_bot_status)
	hud.queue_free()
	if created_state:
		app_state.queue_free()
	await process_frame


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var tmp_root := ProjectSettings.globalize_path("user://test_asr_dl_tmp").replace("\\", "/")
	AsrAssetDownloaderScript.remove_dir_recursive(tmp_root)
	DirAccess.make_dir_recursive_absolute(tmp_root)

	_test_urls_and_mirrors()
	var fixtures := _build_fixture_archives(tmp_root)
	_test_extract_and_inspect(tmp_root, fixtures)
	await _test_loopback_download_and_cancel(tmp_root, fixtures)
	await _test_settings_tab_ui_and_bounds(tmp_root)
	await _test_in_world_hud_asr_panel_reenter_room()
	await _test_in_world_hud_chat_compose_allows_hud_clicks()

	AsrAssetDownloaderScript.remove_dir_recursive(tmp_root)
	print("PASS: test_bot_asr_downloader")
	quit(0)
