class_name GoSidecarTransport
extends "res://src/net/BridgeTransport.gd"

const HANDSHAKE_TIMEOUT_MS := 6000
const STOP_WAIT_MS := 900
const WS_BUFFER_BYTES := 4 * 1024 * 1024
const WS_RECONNECT_DELAY_SEC := 1.0

var _pid: int = -1
var _stdio: FileAccess = null
var _stderr: FileAccess = null
var _addr: String = ""
var _base_url: String = ""
var _token: String = ""
var _running: bool = false

var _ws: WebSocketPeer = null
var _ws_was_open: bool = false
var _ws_reconnect_timer: float = 0.0
var _stdout_buf: String = ""


func _exit_tree() -> void:
	stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		stop()


static func resolve_bridge_binary_path() -> String:
	if OS.has_feature("macos") and not OS.has_feature("editor"):
		return OS.get_executable_path().get_base_dir().path_join("vrm-bridge")
	var ext: String = ".exe" if OS.get_name() == "Windows" else ""
	var binary_name: String = "vrm-bridge" + ext
	var candidates: Array[String] = [
		ProjectSettings.globalize_path("res://bin").path_join(binary_name),
		OS.get_executable_path().get_base_dir().path_join(binary_name),
		OS.get_executable_path().get_base_dir().path_join("bin").path_join(binary_name),
	]
	for p in candidates:
		if FileAccess.file_exists(p):
			return p
	return candidates[0]


func start(options: Dictionary = {}) -> Dictionary:
	if _running:
		return {
			"ok": true,
			"addr": _addr,
			"base_url": _base_url,
			"token": _token,
			"pid": _pid,
		}

	var bin_path: String = str(options.get("binary_path", ""))
	if bin_path.is_empty():
		bin_path = resolve_bridge_binary_path()
	if not FileAccess.file_exists(bin_path):
		var err_msg := "vrm-bridge binary not found: " + bin_path
		transport_error.emit(err_msg)
		return {"ok": false, "error": err_msg}

	var cfg_path: String = str(options.get("config_path", ""))
	if cfg_path.is_empty():
		cfg_path = ProjectSettings.globalize_path("user://client_config.json")
	var bot_cfg_path: String = str(options.get("bot_config_path", ""))
	if bot_cfg_path.is_empty():
		bot_cfg_path = ProjectSettings.globalize_path("user://bot_config.json")

	var listen_addr: String = str(options.get("listen_addr", "127.0.0.1:0"))
	var args := PackedStringArray([
		"-listen", listen_addr,
		"-config", cfg_path,
		"-bot-config", bot_cfg_path,
		"-exit-on-stdin-eof=true",
	])
	if options.has("initial_name"):
		args.append("-initial-name")
		args.append(str(options.initial_name))
	if options.has("public_servers_path"):
		args.append("-public-servers")
		args.append(str(options["public_servers_path"]))
	var edition: String = str(options.get("edition", "")).strip_edges()
	if not edition.is_empty():
		args.append("-edition")
		args.append(edition)
	if bool(options.get("start_in_bot_mode", false)):
		args.append("-bot=true")
	var api_addr: String = str(options.get("api_addr", "")).strip_edges()
	if not api_addr.is_empty():
		args.append("-api-addr")
		args.append(api_addr)
	var auto_server: String = str(options.get("auto_server", "")).strip_edges()
	if not auto_server.is_empty():
		args.append("-server")
		args.append(auto_server)
		var auto_pwd: String = str(options.get("auto_password", ""))
		if not auto_pwd.is_empty():
			args.append("-password")
			args.append(auto_pwd)
		var auto_room: int = int(options.get("auto_room", 0))
		if auto_room > 0:
			args.append("-room")
			args.append(str(auto_room))
	var custom_token: String = str(options.get("token", ""))
	if not custom_token.is_empty():
		args.append("-token")
		args.append(custom_token)

	if OS.has_feature("editor"):
		_ensure_cache_gdignore()

	var proc: Dictionary = OS.execute_with_pipe(bin_path, args, false)
	if proc.is_empty() or not proc.has("stdio"):
		var err_msg := "OS.execute_with_pipe failed for " + bin_path
		transport_error.emit(err_msg)
		return {"ok": false, "error": err_msg}

	_stdio = proc["stdio"]
	_stderr = proc.get("stderr", null)
	_pid = int(proc.get("pid", -1))
	_stdout_buf = ""

	var handshake := _read_handshake_sync()
	if not bool(handshake.get("ok", false)):
		var err_msg := str(handshake.get("error", "sidecar handshake failed"))
		stop()
		transport_error.emit(err_msg)
		return {"ok": false, "error": err_msg}

	if int(handshake["pid"]) > 0:
		_pid = int(handshake["pid"])
	return _connect_loopback(str(handshake["addr"]), str(handshake["token"]))


func _connect_loopback(addr: String, token: String) -> Dictionary:
	_addr = addr
	_token = token
	_base_url = "http://" + _addr
	_running = true

	_connect_ws()
	transport_ready.emit(_base_url, _token, _pid)
	return {
		"ok": true,
		"addr": _addr,
		"base_url": _base_url,
		"token": _token,
		"pid": _pid,
	}


func _read_handshake_sync() -> Dictionary:
	var deadline: int = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
	var stderr_notes := ""
	while Time.get_ticks_msec() < deadline:
		if _stdio != null:
			var chunk := _stdio.get_as_text()
			if not chunk.is_empty():
				_stdout_buf += chunk
				var nl_idx := _stdout_buf.find("\n")
				if nl_idx >= 0:
					var line := _stdout_buf.substr(0, nl_idx).strip_edges()
					if not line.is_empty():
						var parsed: Variant = JSON.parse_string(line)
						if typeof(parsed) == TYPE_DICTIONARY:
							var d: Dictionary = parsed
							var addr := str(d.get("addr", ""))
							if not addr.is_empty():
								return {
									"ok": true,
									"addr": addr,
									"token": str(d.get("token", "")),
									"pid": int(d.get("pid", _pid)),
								}
						return {"ok": false, "error": "invalid sidecar handshake line: " + line}
		if _stderr != null:
			var err_chunk := _stderr.get_as_text()
			if not err_chunk.is_empty():
				stderr_notes += err_chunk
		if _pid > 0 and not OS.is_process_running(_pid):
			# Drain once more in case output arrived just before exit
			if _stdio != null:
				var last_line := (_stdout_buf + _stdio.get_as_text()).strip_edges()
				if not last_line.is_empty():
					var parsed_last: Variant = JSON.parse_string(last_line.split("\n")[0])
					if typeof(parsed_last) == TYPE_DICTIONARY and not str(parsed_last.get("addr", "")).is_empty():
						return {
							"ok": true,
							"addr": str(parsed_last.get("addr", "")),
							"token": str(parsed_last.get("token", "")),
							"pid": int(parsed_last.get("pid", _pid)),
						}
			return {"ok": false, "error": "sidecar exited prematurely: " + stderr_notes.strip_edges()}
		OS.delay_msec(10)
	return {"ok": false, "error": "sidecar handshake timeout. stderr=" + stderr_notes.strip_edges()}


func _connect_ws() -> void:
	if not _running or _addr.is_empty():
		return
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = WS_BUFFER_BYTES
	_ws.outbound_buffer_size = WS_BUFFER_BYTES
	_ws.max_queued_packets = 2048
	var ws_url := "ws://" + _addr + "/bridge/ws"
	if not _token.is_empty():
		ws_url += "?token=" + _token.uri_encode()
	var err := _ws.connect_to_url(ws_url)
	if err != OK:
		transport_error.emit("WebSocket connect_to_url failed: " + error_string(err))
		_ws_reconnect_timer = WS_RECONNECT_DELAY_SEC


func _process(delta: float) -> void:
	if _stderr != null:
		var err_chunk := _stderr.get_as_text()
		if not err_chunk.is_empty():
			for line in err_chunk.split("\n", false):
				var clean := line.strip_edges()
				if not clean.is_empty():
					print("[vrm-bridge] " + clean)

	if not _running:
		return

	if _ws == null:
		_ws_reconnect_timer -= delta
		if _ws_reconnect_timer <= 0.0:
			_connect_ws()
		return

	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if not _ws_was_open:
			_ws_was_open = true
			ws_connected.emit()
		while _ws.get_available_packet_count() > 0:
			var pkt := _ws.get_packet()
			if _ws.was_string_packet():
				ws_text_received.emit(pkt.get_string_from_utf8())
			else:
				ws_binary_received.emit(pkt)
	elif st == WebSocketPeer.STATE_CLOSING:
		pass
	elif st == WebSocketPeer.STATE_CLOSED:
		var code := _ws.get_close_code()
		var reason := _ws.get_close_reason()
		var was_open := _ws_was_open
		_ws_was_open = false
		_ws = null
		if was_open:
			ws_disconnected.emit(code, reason)
		_ws_reconnect_timer = WS_RECONNECT_DELAY_SEC


func stop() -> void:
	var pid_to_stop := _pid
	_running = false
	_ws_was_open = false
	if _ws != null:
		_ws.close(1000, "client shutdown")
		_ws = null
	if _stdio != null:
		_stdio.close()
		_stdio = null
	if _stderr != null:
		_stderr.close()
		_stderr = null

	if pid_to_stop > 0:
		var deadline := Time.get_ticks_msec() + STOP_WAIT_MS
		while OS.is_process_running(pid_to_stop) and Time.get_ticks_msec() < deadline:
			OS.delay_msec(20)
		if OS.is_process_running(pid_to_stop):
			OS.kill(pid_to_stop)
	_pid = -1
	_addr = ""
	_base_url = ""
	_token = ""


func is_running() -> bool:
	return _running and _pid > 0 and OS.is_process_running(_pid)


func is_ws_connected() -> bool:
	return _running and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func get_pid() -> int:
	return _pid


func get_base_url() -> String:
	return _base_url


func get_token() -> String:
	return _token


func send_ws_text(text: String) -> Error:
	if not is_ws_connected():
		return ERR_CONNECTION_ERROR
	return _ws.send_text(text)


func send_ws_binary(data: PackedByteArray) -> Error:
	if not is_ws_connected():
		return ERR_CONNECTION_ERROR
	return _ws.send(data, WebSocketPeer.WRITE_MODE_BINARY)


func request_json(
	method: HTTPClient.Method,
	path: String,
	body_data: Variant = null,
	extra_headers: PackedStringArray = PackedStringArray(),
	timeout_sec: float = DEFAULT_HTTP_TIMEOUT_SEC
) -> Dictionary:
	var raw := PackedByteArray()
	var content_type := ""
	if body_data != null:
		raw = JSON.stringify(body_data).to_utf8_buffer()
		content_type = "application/json"

	var resp := await request_raw(method, path, raw, content_type, extra_headers, timeout_sec)
	var raw_body: PackedByteArray = resp.get("body", PackedByteArray())
	var text_body := raw_body.get_string_from_utf8()
	var parsed: Variant = null
	if not text_body.is_empty():
		parsed = JSON.parse_string(text_body)

	var ok: bool = bool(resp.get("ok", false))
	var err_msg: String = str(resp.get("error", ""))
	if not ok and typeof(parsed) == TYPE_DICTIONARY and parsed.has("error"):
		err_msg = str(parsed["error"])

	return {
		"ok": ok,
		"status": int(resp.get("status", 0)),
		"data": parsed,
		"raw_body": raw_body,
		"error": err_msg,
	}


func request_raw(
	method: HTTPClient.Method,
	path: String,
	raw_body: PackedByteArray = PackedByteArray(),
	content_type: String = "application/octet-stream",
	extra_headers: PackedStringArray = PackedStringArray(),
	timeout_sec: float = DEFAULT_HTTP_TIMEOUT_SEC
) -> Dictionary:
	if not _running or _base_url.is_empty():
		return {"ok": false, "status": 0, "body": PackedByteArray(), "error": "sidecar transport not running"}
	if not is_inside_tree():
		return {"ok": false, "status": 0, "body": PackedByteArray(), "error": "GoSidecarTransport is not in SceneTree"}

	var url := _base_url + (path if path.begins_with("/") else "/" + path)
	var headers := PackedStringArray()
	if not _token.is_empty():
		headers.append("X-Bridge-Token: " + _token)
	if not content_type.is_empty():
		headers.append("Content-Type: " + content_type)
	for h in extra_headers:
		headers.append(h)

	var req := HTTPRequest.new()
	# Keep loopback HTTP non-blocking (use_threads = false): in Godot 4, threaded
	# HTTPRequest switches TCP sockets to OS blocking recv() and calls
	# Thread::wait_to_finish() on the main thread when timeout fires, freezing UI.
	req.use_threads = false
	req.download_chunk_size = WS_BUFFER_BYTES
	req.timeout = timeout_sec
	add_child(req)
	var start_err := req.request_raw(url, headers, method, raw_body)
	if start_err != OK:
		req.queue_free()
		return {"ok": false, "status": 0, "body": PackedByteArray(), "error": "HTTPRequest start failed: " + error_string(start_err)}

	var result_arr: Array = await req.request_completed
	if is_instance_valid(req):
		req.queue_free()

	var result_code: int = int(result_arr[0])
	var http_status: int = int(result_arr[1])
	var body_bytes: PackedByteArray = result_arr[3]
	if result_code != HTTPRequest.RESULT_SUCCESS:
		return {
			"ok": false,
			"status": http_status,
			"body": body_bytes,
			"error": "HTTPRequest failed (result=%d)" % result_code,
		}
	var is_2xx := http_status >= 200 and http_status < 300
	var err_msg := ""
	if not is_2xx:
		err_msg = body_bytes.get_string_from_utf8()
		if err_msg.is_empty():
			err_msg = "HTTP %d" % http_status
	return {
		"ok": is_2xx,
		"status": http_status,
		"body": body_bytes,
		"error": err_msg,
	}


static func _ensure_cache_gdignore() -> void:
	var cache_dir := ProjectSettings.globalize_path("res://cache")
	if not DirAccess.dir_exists_absolute(cache_dir):
		DirAccess.make_dir_recursive_absolute(cache_dir)
	var gdignore_path := cache_dir.path_join(".gdignore")
	if not FileAccess.file_exists(gdignore_path):
		var f := FileAccess.open(gdignore_path, FileAccess.WRITE)
		if f != null:
			f.close()
