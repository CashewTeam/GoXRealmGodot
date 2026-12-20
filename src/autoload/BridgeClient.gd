extends Node

const BridgeTransport = preload("res://src/net/BridgeTransport.gd")
const GoSidecarTransport = preload("res://src/net/GoSidecarTransport.gd")
const AndroidAarTransport = preload("res://src/net/AndroidAarTransport.gd")
const OscVmcCodec = preload("res://src/avatar/OscVmcCodec.gd")
const BuiltInVrmRegistry = preload("res://src/avatar/BuiltInVrmRegistry.gd")
const VrmThumbnailExtractor = preload("res://src/avatar/VrmThumbnailExtractor.gd")

signal transport_ready(base_url: String, token: String, pid: int)
signal transport_error(message: String)
signal ws_connected()
signal ws_disconnected(code: int, reason: String)

signal transform_received(player_id: int, pos: Vector3, rot: Quaternion)
signal vmc_received(player_id: int, osc_bytes: PackedByteArray, is_external_local: bool)
signal voice_received(player_id: int, flags: int, audio_bytes: PackedByteArray)

signal player_join(player: Dictionary)
signal player_leave(player_id: int, reason: String)
signal avatar_updated(ev: Dictionary)
signal room_switched(ev: Dictionary)
signal seat_updated(ev: Dictionary)
signal room_layout_updated(ev: Dictionary)
signal room_world_updated(ev: Dictionary)
signal xr_world_sync(ev: Dictionary)
signal world_asset_progress(ev: Dictionary)
signal joining_changed
signal avatar_fetch_changed
signal player_role_updated(ev: Dictionary)
signal server_error(ev: Dictionary)
signal chat_received(msg: Dictionary)
signal player_photo(ev: Dictionary)
signal player_status(ev: Dictionary)
signal pong_received(rtt_ms: int)
signal session_disconnected(reason: String)
signal bot_state_changed(status: Dictionary)
signal bot_move_input(input: Dictionary)
signal bot_voice_rms(rms: float, speaking: bool)
signal bot_asr_transcript(tr: Dictionary)
signal bot_asr_partial(p: Dictionary)
signal bot_asr_rms(ev: Dictionary)
signal server_connections_updated(connections: Array)
signal server_rooms_updated(server_id: String, rooms: Array)
signal server_worlds_updated(server_id: String, worlds: Array)
signal avatar_upload_progress(ev: Dictionary)
signal world_upload_progress(ev: Dictionary)
signal friends_updated(friends: Array)
signal presence_updated(presence: Dictionary)
signal dm_message(payload: Dictionary)
signal dm_ack(payload: Dictionary)
signal dm_read(peer_uuid: String)
signal room_left(reason: String)
signal browser_state_received(state: Dictionary)

var transport: BridgeTransport = null
var joining_room := false
var avatar_upload_active := false
var avatar_upload_status: Dictionary = {}
var _world_upload_active := false
var avatar_fetches := 0
var player_id: int = 0

var _seq_transform: int = 0
var _seq_vmc: int = 0
var _seq_voice: int = 0
var _rpc_handler: Callable = Callable()


func _ready() -> void:
	ensure_transport()


func ensure_transport() -> BridgeTransport:
	if transport == null:
		if OS.has_feature("quest"):
			set_transport(AndroidAarTransport.new())
		else:
			set_transport(GoSidecarTransport.new())
	return transport


func set_transport(custom_transport: BridgeTransport) -> void:
	if transport != null and is_instance_valid(transport):
		transport.stop()
		transport.queue_free()
	transport = custom_transport
	add_child(transport)
	transport.transport_ready.connect(_on_transport_ready)
	transport.transport_error.connect(_on_transport_error)
	transport.ws_connected.connect(_on_ws_connected)
	transport.ws_disconnected.connect(_on_ws_disconnected)
	transport.ws_text_received.connect(_on_ws_text_received)
	transport.ws_binary_received.connect(_on_ws_binary_received)


func start_sidecar(options: Dictionary = {}) -> Dictionary:
	var tr := ensure_transport()
	return tr.start(options)


func stop_sidecar() -> void:
	if transport != null:
		transport.stop()
	player_id = 0
	var state := _app_state()
	if state != null:
		state.clear_session("sidecar_stopped")


func is_sidecar_running() -> bool:
	return transport != null and transport.is_running()


func is_ws_connected() -> bool:
	return transport != null and transport.is_ws_connected()


func set_rpc_handler(handler: Callable) -> void:
	_rpc_handler = handler


func _dispatch_rpc_req(req_id: String, method: String, params: Dictionary) -> void:
	var resp: Dictionary = {
		"type": "rpc_resp",
		"requestId": req_id,
		"ok": false,
		"error": "",
	}
	if not _rpc_handler.is_valid():
		resp["error"] = "frontend rpc handler not configured"
	else:
		var out: Variant = await _rpc_handler.call(method, params)
		if typeof(out) == TYPE_DICTIONARY and (out as Dictionary).has("__rpc_error"):
			resp["ok"] = false
			resp["error"] = str((out as Dictionary).get("__rpc_error", "rpc failed"))
		else:
			resp["ok"] = true
			resp["data"] = out
			resp.erase("error")
	if transport != null and transport.is_ws_connected():
		transport.send_ws_text(JSON.stringify(resp))


func _app_state() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AppState")


func _on_transport_ready(base_url: String, token: String, pid: int) -> void:
	transport_ready.emit(base_url, token, pid)


func _on_transport_error(message: String) -> void:
	transport_error.emit(message)


func _on_ws_connected() -> void:
	ws_connected.emit()


func _on_ws_disconnected(code: int, reason: String) -> void:
	ws_disconnected.emit(code, reason)


func _on_ws_text_received(text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var env: Dictionary = parsed
	var msg_type := str(env.get("type", ""))
	if msg_type == "rpc_req":
		var req_id := str(env.get("requestId", ""))
		var method := str(env.get("method", ""))
		var raw_params: Variant = env.get("params", {})
		var rpc_params: Dictionary = raw_params if typeof(raw_params) == TYPE_DICTIONARY else {}
		if not req_id.is_empty():
			_dispatch_rpc_req(req_id, method, rpc_params)
		return
	var data_val: Variant = env.get("data", {})
	var data: Dictionary = data_val if typeof(data_val) == TYPE_DICTIONARY else {}
	var state := _app_state()

	match msg_type:
		"player_join":
			if state != null:
				state.on_ws_player_join(data)
			player_join.emit(data)
		"player_leave":
			var pid := int(data.get("playerId", 0))
			var reason := str(data.get("reason", "disconnect"))
			if state != null:
				state.on_ws_player_leave(pid, reason)
			player_leave.emit(pid, reason)
		"avatar_updated":
			if state != null:
				state.on_ws_avatar_updated(data)
			avatar_updated.emit(data)
		"room_switched":
			if state != null:
				state.on_ws_room_switched(data)
			room_switched.emit(data)
			var sw_browser: Variant = data.get("browser", null)
			if typeof(sw_browser) == TYPE_DICTIONARY and not (sw_browser as Dictionary).is_empty():
				browser_state_received.emit(sw_browser as Dictionary)
		"browser_state":
			if state != null:
				if not state.session_connected or int(data.get("roomId", -1)) != state.room_id:
					return
				if str(data.get("serverId", state.active_server_id)) != state.active_server_id:
					return
				state.apply_browser_state(data)
			browser_state_received.emit(data)
		"seat_updated":
			if state != null:
				state.on_ws_seat_updated(data)
			seat_updated.emit(data)
		"room_layout_updated":
			if state != null:
				state.on_ws_room_layout_updated(data)
			room_layout_updated.emit(data)
		"room_world_updated":
			if state != null:
				state.on_ws_room_world_updated(data)
			room_world_updated.emit(data)
		"xr_world_sync":
			if state != null:
				state.xr_world_sync_received.emit(data)
			xr_world_sync.emit(data)
		"world_asset_progress":
			world_asset_progress.emit(data)
		"player_role_updated":
			if state != null:
				state.on_ws_player_role_updated(data)
			player_role_updated.emit(data)
		"server_error":
			if state != null:
				state.server_error.emit(data)
			server_error.emit(data)
		"chat":
			if state != null:
				state.chat_received.emit(data)
			chat_received.emit(data)
		"player_photo":
			if state != null:
				state.player_photo_received.emit(data)
			player_photo.emit(data)
		"player_status":
			if state != null:
				state.player_status_received.emit(data)
			player_status.emit(data)
		"pong":
			var rtt := -1
			if data.has("rttMs"):
				rtt = int(data["rttMs"])
			elif data.has("t"):
				rtt = maxi(0, Time.get_ticks_msec() - int(data["t"]))
			if rtt >= 0:
				if state != null:
					state.rtt_ms = rtt
					state.pong_received.emit(rtt)
				pong_received.emit(rtt)
		"disconnected":
			var disc_reason := str(data.get("reason", "disconnected"))
			player_id = 0
			if state != null:
				state.clear_session(disc_reason)
			session_disconnected.emit(disc_reason)
		"bot_state_changed":
			if state != null and state.has_method("apply_bot_status"):
				state.apply_bot_status(data)
			bot_state_changed.emit(data)
		"bot_move_input":
			if state != null:
				state.bot_move_input_received.emit(data)
			bot_move_input.emit(data)
		"bot_voice_rms":
			var rms := float(data.get("rms", 0.0))
			var speaking := bool(data.get("speaking", false))
			if state != null:
				state.bot_voice_rms_received.emit(rms, speaking)
			bot_voice_rms.emit(rms, speaking)
		"bot_asr_transcript":
			if state != null:
				state.bot_asr_transcript_received.emit(data)
			bot_asr_transcript.emit(data)
		"bot_asr_partial":
			if state != null:
				state.bot_asr_partial_received.emit(data)
			bot_asr_partial.emit(data)
		"bot_asr_rms":
			if state != null:
				state.bot_asr_rms_received.emit(data)
			bot_asr_rms.emit(data)
		"server_connections_updated":
			if state != null:
				state.apply_server_connections(data)
			server_connections_updated.emit(data.get("connections", []))
		"embedded_status_updated":
			if state != null:
				state.apply_embedded_status(data)
		"server_rooms_updated":
			var sid := str(data.get("serverId", ""))
			var rlist: Variant = data.get("rooms", [])
			var arr: Array = (rlist as Array) if typeof(rlist) == TYPE_ARRAY else []
			if state != null:
				state.apply_server_rooms(sid, arr)
			server_rooms_updated.emit(sid, arr)
		"server_worlds_updated":
			var wsid := str(data.get("serverId", ""))
			var wlist: Variant = data.get("worlds", [])
			var warr: Array = (wlist as Array) if typeof(wlist) == TYPE_ARRAY else []
			if state != null:
				state.apply_server_worlds(wsid, warr)
			server_worlds_updated.emit(wsid, warr)
		"avatar_upload_progress":
			if avatar_upload_active:
				avatar_upload_status = data
				avatar_upload_progress.emit(data)
		"world_upload_progress":
			if not _world_upload_active:
				return
			if state != null:
				state.apply_world_upload_progress(data)
			world_upload_progress.emit(data)
		"friends_updated":
			if state != null:
				state.apply_friends_payload(data)
			var fl: Variant = data.get("friends", [])
			friends_updated.emit(fl if typeof(fl) == TYPE_ARRAY else [])
		"presence_updated":
			var pmap: Variant = data.get("presence", {})
			if state != null:
				state.apply_presence_map(pmap)
			presence_updated.emit(pmap if typeof(pmap) == TYPE_DICTIONARY else {})
		"dm_message":
			if state != null:
				state.on_ws_dm_message(data)
			dm_message.emit(data)
			call_deferred("get_dm_conversations")
		"dm_ack":
			if state != null:
				state.on_ws_dm_ack(data)
			dm_ack.emit(data)
		"dm_read":
			var peer_u := str(data.get("peerUuid", ""))
			if state != null:
				state.on_ws_dm_read(peer_u)
			dm_read.emit(peer_u)
		"room_left":
			var leave_reason := str(data.get("reason", "room_left"))
			player_id = 0
			if state != null:
				state.on_ws_room_left(leave_reason)
			room_left.emit(leave_reason)


func _on_ws_binary_received(packet: PackedByteArray) -> void:
	var decoded := OscVmcCodec.decode_binary_frame(packet)
	if not bool(decoded.get("ok", false)):
		return
	var msg_type := int(decoded["msg_type"])
	var pid := int(decoded["player_id"])
	var flags := int(decoded["flags"])
	var payload: PackedByteArray = decoded["payload"]

	match msg_type:
		OscVmcCodec.MSG_TRANSFORM:
			var tf := OscVmcCodec.decode_transform_payload(payload)
			if bool(tf.get("ok", false)):
				transform_received.emit(pid, tf["pos"], tf["rot"])
		OscVmcCodec.MSG_VMC_OSC:
			var is_ext := ((flags & OscVmcCodec.FLAG_VMC_EXTERNAL_LOCAL) != 0) or (pid == 0)
			vmc_received.emit(pid, payload, is_ext)
		OscVmcCodec.MSG_VOICE:
			voice_received.emit(pid, flags, payload)


# --- Profiles & Preferences ---

func get_profiles() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/profiles")
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func select_profile(uuid: String) -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/profiles/select", {"uuid": uuid})
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func create_profile(p_name: String = "") -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/profiles/create", {"name": p_name})
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func update_profile(uuid: String, patch: Dictionary) -> Dictionary:
	var path := "/bridge/profiles/" + uuid.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_PUT, path, patch)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func delete_profile(uuid: String) -> Dictionary:
	var path := "/bridge/profiles/" + uuid.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_DELETE, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func save_camera_mode(camera_mode: String) -> Dictionary:
	var mode := "first" if camera_mode == "first" else "third"
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_PUT, "/bridge/preferences", {"cameraMode": mode})
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func save_profile_avatar(uuid: String, data: PackedByteArray, file_name: String) -> Dictionary:
	var path := "/bridge/profiles/%s/avatar?name=%s" % [uuid.uri_encode(), file_name.uri_encode()]
	var raw_resp := await ensure_transport().request_raw(HTTPClient.METHOD_POST, path, data, "application/octet-stream")
	var parsed: Variant = JSON.parse_string(raw_resp.get("body", PackedByteArray()).get_string_from_utf8())
	var out := {"ok": bool(raw_resp.get("ok", false)), "status": int(raw_resp.get("status", 0)), "data": parsed, "error": str(raw_resp.get("error", ""))}
	if bool(out["ok"]) and _app_state() != null:
		_app_state().apply_profile_store(parsed)
	return out


func clear_profile_avatar(uuid: String) -> Dictionary:
	var path := "/bridge/profiles/" + uuid.uri_encode() + "/avatar"
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_DELETE, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


# --- Model Library ---

func add_models(paths: Array) -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/models/add", {"paths": paths})
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func import_model_bytes(data: PackedByteArray, file_name: String) -> Dictionary:
	var path := "/bridge/models/import?name=" + file_name.uri_encode()
	var raw_resp := await ensure_transport().request_raw(HTTPClient.METHOD_POST, path, data, "application/octet-stream")
	var parsed: Variant = JSON.parse_string(raw_resp.get("body", PackedByteArray()).get_string_from_utf8())
	var out := {"ok": bool(raw_resp.get("ok", false)), "status": int(raw_resp.get("status", 0)), "data": parsed, "error": str(raw_resp.get("error", ""))}
	if bool(out["ok"]) and _app_state() != null:
		_app_state().apply_profile_store(parsed)
	return out


func rename_model(model_id: String, alias: String) -> Dictionary:
	var path := "/bridge/models/" + model_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_PUT, path, {"alias": alias})
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func relocate_model(model_id: String, file_path: String) -> Dictionary:
	var path := "/bridge/models/" + model_id.uri_encode() + "/relocate"
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, path, {"path": file_path})
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func remove_model(model_id: String) -> Dictionary:
	var path := "/bridge/models/" + model_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_DELETE, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func select_model(model_id: String, wear_now: bool = false) -> Dictionary:
	var path := "/bridge/models/" + model_id.uri_encode() + "/select"
	if wear_now:
		path += "?wear=1"
	var resp: Dictionary
	if wear_now:
		resp = await _request_avatar_upload(path)
	else:
		resp = await ensure_transport().request_json(HTTPClient.METHOD_POST, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var data: Variant = resp.get("data")
		_app_state().apply_profile_store(data)
		if typeof(data) == TYPE_DICTIONARY and not str(data.get("plainHash", "")).is_empty():
			_app_state().local_avatar_changed.emit(str(data["plainHash"]))
	return resp


# --- Servers & Discovery & Embedded Server ---

func add_server(srv: Dictionary) -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/servers", srv)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func update_server(server_id: String, srv: Dictionary) -> Dictionary:
	var path := "/bridge/servers/" + server_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_PUT, path, srv)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func delete_server(server_id: String) -> Dictionary:
	var path := "/bridge/servers/" + server_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_DELETE, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_profile_store(resp.get("data"))
	return resp


func ping_servers(targets: Array) -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/servers/ping", {"targets": targets})


func discover_lan_servers(port: int = 25545) -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/discover?port=%d" % port)


# --- Multi-Server Connections, Friends & Direct Messages ---

func get_connections() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/connections")
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_server_connections(resp.get("data"))
	return resp


func connect_server_conn(server_id: String, password: String = "") -> Dictionary:
	var path := "/bridge/connections/%s/connect" % server_id.uri_encode()
	var body: Dictionary = {}
	if not password.is_empty():
		body["password"] = password
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, path, body)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_server_connections(resp.get("data"))
	return resp


func disconnect_server_conn(server_id: String) -> Dictionary:
	var path := "/bridge/connections/%s/disconnect" % server_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_server_connections(resp.get("data"))
	return resp


func get_server_worlds(server_id: String) -> Dictionary:
	var path := "/bridge/servers/%s/worlds" % server_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var d: Variant = resp.get("data")
		if typeof(d) == TYPE_DICTIONARY:
			_app_state().apply_server_worlds(str((d as Dictionary).get("serverId", server_id)), (d as Dictionary).get("worlds", []))
	return resp


func create_server_world(server_id: String, payload: Dictionary) -> Dictionary:
	var path := "/bridge/servers/%s/worlds" % server_id.uri_encode()
	return await _save_server_world(server_id, HTTPClient.METHOD_POST, path, payload)


func update_server_world(server_id: String, world_id: String, payload: Dictionary) -> Dictionary:
	var path := "/bridge/servers/%s/worlds/%s" % [server_id.uri_encode(), world_id.uri_encode()]
	return await _save_server_world(server_id, HTTPClient.METHOD_PUT, path, payload)


func _save_server_world(server_id: String, method: HTTPClient.Method, path: String, payload: Dictionary) -> Dictionary:
	if _world_upload_active:
		return {"ok": false, "error": "已有世界正在上传"}
	_world_upload_active = true
	var resp := await ensure_transport().request_json(
		method, path, payload, PackedStringArray(), BridgeTransport.ASSET_UPLOAD_TIMEOUT_SEC
	)
	_world_upload_active = false
	var state := _app_state()
	if state != null:
		state.apply_world_upload_progress({})
		var data: Variant = resp.get("data")
		if resp.get("ok", false) and data is Dictionary and data.has("worlds"):
			state.apply_server_worlds(str(data.get("serverId", server_id)), data.get("worlds", []))
	return resp


func cancel_upload(server_id: String, stage: String) -> Dictionary:
	var path := "/bridge/uploads/cancel?serverId=%s&stage=%s" % [server_id.uri_encode(), stage.uri_encode()]
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, path)


func delete_server_world(server_id: String, world_id: String) -> Dictionary:
	var path := "/bridge/servers/%s/worlds/%s" % [server_id.uri_encode(), world_id.uri_encode()]
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_DELETE, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var d: Variant = resp.get("data")
		if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).has("worlds"):
			_app_state().apply_server_worlds(str((d as Dictionary).get("serverId", server_id)), (d as Dictionary).get("worlds", []))
	return resp


func verify_server_world_admin(server_id: String, password: String) -> Dictionary:
	var path := "/bridge/servers/%s/world-admin-auth" % server_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, path, {"password": password})
	if bool(resp.get("ok", false)):
		await get_connections()
	return resp


func join_room_by_invite_code(invite_code: String, server_id: String = "") -> Dictionary:
	var payload: Dictionary = {"inviteCode": invite_code.strip_edges().to_upper()}
	if not server_id.is_empty():
		payload["serverId"] = server_id
	var resp := await _request_room_entry("/bridge/rooms/join-by-code", payload)
	if bool(resp.get("ok", false)):
		var welcome: Variant = resp.get("data")
		if typeof(welcome) == TYPE_DICTIONARY:
			var w: Dictionary = welcome
			player_id = int(w.get("playerId", 0))
			if _app_state() != null:
				var prof: Dictionary = _app_state().get_active_profile()
				_app_state().local_name = str(prof.get("name", _app_state().local_name))
				_app_state().local_uuid = str(w.get("uuid", prof.get("uuid", _app_state().local_uuid)))
				_app_state().local_client_type = int(w.get("clientType", 2))
				_app_state().active_server_id = str(w.get("serverId", server_id))
				_app_state().apply_welcome(w, str(w.get("serverAddr", "")))
			var wb_code: Variant = w.get("browser", null)
			if typeof(wb_code) == TYPE_DICTIONARY and not (wb_code as Dictionary).is_empty():
				browser_state_received.emit(wb_code as Dictionary)
	return resp


func get_server_rooms(server_id: String) -> Dictionary:
	var path := "/bridge/servers/%s/rooms" % server_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var d: Variant = resp.get("data")
		if typeof(d) == TYPE_DICTIONARY:
			_app_state().apply_server_rooms(str((d as Dictionary).get("serverId", server_id)), (d as Dictionary).get("rooms", []))
	return resp


func create_server_room(server_id: String, payload: Dictionary) -> Dictionary:
	var path := "/bridge/servers/%s/rooms" % server_id.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, path, payload)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var d: Variant = resp.get("data")
		if typeof(d) == TYPE_DICTIONARY:
			var dd: Dictionary = d
			var eff_sid := str(dd.get("serverId", server_id))
			if dd.has("rooms") and typeof(dd.get("rooms")) == TYPE_ARRAY:
				_app_state().apply_server_rooms(eff_sid, dd.get("rooms", []))
			elif typeof(dd.get("room")) == TYPE_DICTIONARY:
				_app_state().upsert_server_room_local(eff_sid, dd.get("room"))
	return resp


func get_server_room(server_id: String, room_id: int) -> Dictionary:
	var path := "/bridge/servers/%s/rooms/%d" % [server_id.uri_encode(), room_id]
	return await ensure_transport().request_json(HTTPClient.METHOD_GET, path)


func get_local_server_room(server_id: String, room_id: int) -> Dictionary:
	return await get_server_room(server_id, room_id)


func update_server_room(server_id: String, room_id: int, payload: Dictionary) -> Dictionary:
	var path := "/bridge/servers/%s/rooms/%d" % [server_id.uri_encode(), room_id]
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_PUT, path, payload)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var d: Variant = resp.get("data")
		if typeof(d) == TYPE_DICTIONARY:
			var dd: Dictionary = d
			var eff_sid := str(dd.get("serverId", server_id))
			if dd.has("rooms") and typeof(dd.get("rooms")) == TYPE_ARRAY:
				_app_state().apply_server_rooms(eff_sid, dd.get("rooms", []))
			elif typeof(dd.get("room")) == TYPE_DICTIONARY:
				_app_state().upsert_server_room_local(eff_sid, dd.get("room"))
			elif dd.has("roomId"):
				_app_state().upsert_server_room_local(eff_sid, dd)
	return resp


func update_local_server_room(server_id: String, room_id: int, payload: Dictionary) -> Dictionary:
	return await update_server_room(server_id, room_id, payload)


func delete_server_room(server_id: String, room_id: int) -> Dictionary:
	var path := "/bridge/servers/%s/rooms/%d" % [server_id.uri_encode(), room_id]
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_DELETE, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var d: Variant = resp.get("data")
		if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).has("rooms") and typeof((d as Dictionary).get("rooms")) == TYPE_ARRAY:
			var dd: Dictionary = d
			_app_state().apply_server_rooms(str(dd.get("serverId", server_id)), dd.get("rooms", []))
		else:
			var eff_sid := str((d as Dictionary).get("serverId", server_id)) if typeof(d) == TYPE_DICTIONARY else server_id
			_app_state().remove_server_room_local(eff_sid, room_id)
	return resp


func delete_local_server_room(server_id: String, room_id: int) -> Dictionary:
	return await delete_server_room(server_id, room_id)


func join_server_room(server_id: String, room_id: int, server_addr: String = "", password: String = "", client_type: int = -1) -> Dictionary:
	var state := _app_state()
	var effective_ct := client_type
	if effective_ct < 0:
		if state != null and bool(state.bot_active):
			effective_ct = 0
		elif state != null and state.has_method("is_xr_client_mode") and bool(state.is_xr_client_mode()):
			effective_ct = 1
		else:
			effective_ct = 2
	var payload: Dictionary = {"roomId": room_id, "clientType": effective_ct}
	if not server_id.is_empty():
		payload["serverId"] = server_id
	if not server_addr.is_empty():
		payload["serverAddr"] = server_addr
	if not password.is_empty():
		payload["password"] = password
	var resp := await _request_room_entry("/bridge/rooms/join", payload)
	if bool(resp.get("ok", false)):
		var welcome: Variant = resp.get("data")
		if typeof(welcome) == TYPE_DICTIONARY:
			var w: Dictionary = welcome
			player_id = int(w.get("playerId", 0))
			if _app_state() != null:
				var prof: Dictionary = _app_state().get_active_profile()
				_app_state().local_name = str(prof.get("name", _app_state().local_name))
				_app_state().local_uuid = str(w.get("uuid", prof.get("uuid", _app_state().local_uuid)))
				_app_state().local_client_type = int(w.get("clientType", effective_ct))
				_app_state().active_server_id = str(w.get("serverId", server_id))
				_app_state().apply_welcome(w, str(w.get("serverAddr", server_addr)))
			var wb_join: Variant = w.get("browser", null)
			if typeof(wb_join) == TYPE_DICTIONARY and not (wb_join as Dictionary).is_empty():
				browser_state_received.emit(wb_join as Dictionary)
	return resp


func _request_room_entry(path: String, payload: Dictionary) -> Dictionary:
	if joining_room:
		return {"ok": false, "error": "正在进入世界，请稍候"}
	joining_room = true
	joining_changed.emit()
	# Give the UI a frame even on a local server with an immediate response.
	if is_inside_tree():
		await get_tree().process_frame
	var response := await ensure_transport().request_json(HTTPClient.METHOD_POST, path, payload)
	joining_room = false
	joining_changed.emit()
	return response


func leave_room() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/rooms/leave")
	if bool(resp.get("ok", false)):
		player_id = 0
		if _app_state() != null:
			_app_state().on_ws_room_left("client_leave")
	return resp


func get_friends() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/friends")
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_friends_payload(resp.get("data"))
	return resp


func add_friend(uuid: String, nickname: String, note: String = "", last_server_addr: String = "") -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/friends", {
		"uuid": uuid,
		"nickname": nickname,
		"note": note,
		"lastServerAddr": last_server_addr,
	})
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_friends_payload(resp.get("data"))
	return resp


func remove_friend(uuid: String) -> Dictionary:
	var path := "/bridge/friends/" + uuid.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_DELETE, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_friends_payload(resp.get("data"))
	return resp


func refresh_friends_presence() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/friends/refresh")
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_friends_payload(resp.get("data"))
	return resp


func get_dm_conversations() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/dm/conversations")
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_dm_conversations(resp.get("data"))
	return resp


func get_dm_history(peer_uuid: String) -> Dictionary:
	var path := "/bridge/dm/" + peer_uuid.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var d: Variant = resp.get("data")
		if typeof(d) == TYPE_DICTIONARY:
			_app_state().apply_dm_history(str((d as Dictionary).get("peerUuid", peer_uuid)), (d as Dictionary).get("messages", []))
	return resp


func send_dm(peer_uuid: String, text: String, server_id: String = "", peer_name: String = "") -> Dictionary:
	var path := "/bridge/dm/" + peer_uuid.uri_encode()
	var body: Dictionary = {"text": text}
	if not server_id.is_empty():
		body["serverId"] = server_id
	if not peer_name.is_empty():
		body["peerName"] = peer_name
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, path, body)
	if bool(resp.get("ok", false)) and _app_state() != null:
		var d: Variant = resp.get("data")
		if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).has("record"):
			_app_state().on_ws_dm_message({"record": (d as Dictionary)["record"], "serverId": server_id})
			call_deferred("get_dm_conversations")
	return resp


func mark_dm_read(peer_uuid: String) -> Dictionary:
	var path := "/bridge/dm/%s/read" % peer_uuid.uri_encode()
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, path)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().on_ws_dm_read(peer_uuid)
	return resp


static func _sanitize_embedded_cfg(cfg: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if cfg.has("serverName"):
		out["serverName"] = str(cfg["serverName"])
	if cfg.has("port"):
		out["port"] = int(cfg["port"])
	if cfg.has("maxPlayers"):
		out["maxPlayers"] = int(cfg["maxPlayers"])
	if cfg.has("defaultRoomLayout"):
		out["defaultRoomLayout"] = int(cfg["defaultRoomLayout"])
	if cfg.has("roomPassword"):
		out["roomPassword"] = str(cfg["roomPassword"])
	if cfg.has("voiceMaxDistance"):
		out["voiceMaxDistance"] = float(cfg["voiceMaxDistance"])
	if cfg.has("enableLanDiscovery"):
		out["enableLanDiscovery"] = bool(cfg["enableLanDiscovery"])
	if cfg.has("autoStart"):
		out["autoStart"] = bool(cfg["autoStart"])
	if cfg.has("avatarCacheTtlDays"):
		out["avatarCacheTtlDays"] = int(cfg["avatarCacheTtlDays"])
	return out


func get_embedded_server_status() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/embedded-server/status")
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_embedded_status(resp.get("data"))
	return resp


func save_embedded_server_config(cfg: Dictionary) -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_PUT, "/bridge/embedded-server/config", _sanitize_embedded_cfg(cfg))
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_embedded_status(resp.get("data"))
	return resp


func start_embedded_server(cfg: Variant = null) -> Dictionary:
	var body: Variant = null
	if typeof(cfg) == TYPE_DICTIONARY and not (cfg as Dictionary).is_empty():
		body = _sanitize_embedded_cfg(cfg as Dictionary)
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/embedded-server/start", body)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_embedded_status(resp.get("data"))
	return resp


func stop_embedded_server() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/embedded-server/stop")
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_embedded_status(resp.get("data"))
	return resp


func register_embedded_demo_world(
	world_name: String,
	usdz_path: String,
	glb_path: String,
	cover_path: String,
	max_players: int = 0,
	layout_type: int = 0,
	world_id: String = "",
	description: String = ""
) -> Dictionary:
	var payload := {
		"worldId": world_id,
		"name": world_name,
		"description": description,
		"usdzPath": usdz_path,
		"glbPath": glb_path,
		"coverPath": cover_path,
		"maxPlayers": max_players,
		"layoutType": layout_type,
	}
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/embedded-server/demo-world", payload)
	if bool(resp.get("ok", false)) and _app_state() != null:
		_app_state().apply_embedded_status(resp.get("data"))
	return resp


# --- Bot Automation API ---

func get_bot_status() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/bot/status")
	if bool(resp.get("ok", false)) and _app_state() != null and _app_state().has_method("apply_bot_status"):
		_app_state().apply_bot_status(resp.get("data"))
	return resp


func save_bot_config(patch: Dictionary) -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_PUT, "/bridge/bot/config", patch)
	if bool(resp.get("ok", false)) and _app_state() != null and _app_state().has_method("apply_bot_status"):
		_app_state().apply_bot_status(resp.get("data"))
	return resp


func toggle_bot_mode(active: bool) -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/bot/toggle", {"active": active})
	if bool(resp.get("ok", false)) and _app_state() != null and _app_state().has_method("apply_bot_status"):
		_app_state().apply_bot_status(resp.get("data"))
	return resp


func set_bot_takeover(manual_takeover: bool) -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/bot/takeover", {"manualTakeover": manual_takeover})
	if bool(resp.get("ok", false)) and _app_state() != null and _app_state().has_method("apply_bot_status"):
		_app_state().apply_bot_status(resp.get("data"))
	return resp


func fetch_bot_vrma(token: String) -> Dictionary:
	var path := "/bridge/bot/vrma/" + token.uri_encode()
	return await ensure_transport().request_raw(HTTPClient.METHOD_GET, path, PackedByteArray(), "")


# --- World Session ---

func connect_to_server(
	server_addr: String,
	player_name: String,
	password: String = "",
	uuid: String = "",
	room_id: int = -1,
	client_type: int = 2
) -> Dictionary:
	var state := _app_state()
	var effective_ct := client_type
	if effective_ct != 0 and state != null and state.has_method("is_xr_client_mode") and bool(state.is_xr_client_mode()):
		effective_ct = 1
	var payload: Dictionary = {
		"serverAddr": server_addr,
		"name": player_name,
		"password": password,
		"uuid": uuid,
		"clientType": effective_ct,
	}
	if room_id >= 0:
		payload["roomId"] = room_id
	var resp := await _request_room_entry("/bridge/connect", payload)
	if bool(resp.get("ok", false)):
		var welcome: Variant = resp.get("data")
		if typeof(welcome) == TYPE_DICTIONARY:
			player_id = int(welcome.get("playerId", 0))
			if _app_state() != null:
				_app_state().local_name = player_name
				_app_state().local_uuid = uuid
				_app_state().local_client_type = int((welcome as Dictionary).get("clientType", effective_ct))
				_app_state().apply_welcome(welcome, server_addr)
			var wb_conn: Variant = (welcome as Dictionary).get("browser", null)
			if typeof(wb_conn) == TYPE_DICTIONARY and not (wb_conn as Dictionary).is_empty():
				browser_state_received.emit(wb_conn as Dictionary)
	return resp


func disconnect_from_server() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/disconnect")
	player_id = 0
	if _app_state() != null:
		_app_state().clear_session("client_disconnect")
	return resp


func get_status() -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/status")


func send_chat(text: String) -> Dictionary:
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		return {"ok": false, "status": 0, "error": "empty chat"}
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/chat", {"text": trimmed})


func fetch_rooms() -> Dictionary:
	var resp := await ensure_transport().request_json(HTTPClient.METHOD_GET, "/bridge/rooms")
	if bool(resp.get("ok", false)) and _app_state() != null:
		var data: Variant = resp.get("data")
		if typeof(data) == TYPE_DICTIONARY and data.has("rooms") and typeof(data["rooms"]) == TYPE_ARRAY:
			_app_state().rooms = data["rooms"].duplicate(true)
			_app_state().rooms_updated.emit(_app_state().rooms)
	return resp


func create_room(room_name: String, layout_type: int = -1, round_radius: float = 0.0) -> Dictionary:
	var payload: Dictionary = {"name": room_name}
	if layout_type >= 0:
		payload["layoutType"] = layout_type
	if round_radius > 0.0:
		payload["roundRadius"] = round_radius
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/rooms/create", payload)


func switch_room(room_id: int) -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/rooms/switch", {"roomId": room_id})


func select_seat(seat_index: int) -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/seat/select", {"seatIndex": seat_index})


func update_room_layout(layout_type: int, round_radius: float = 0.0) -> Dictionary:
	var payload: Dictionary = {"layoutType": layout_type}
	if round_radius > 0.0:
		payload["roundRadius"] = round_radius
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/rooms/layout", payload)


func update_room_world(action: String, world_type: Variant, world_asset_hash: String = "") -> Dictionary:
	var wt: int = world_type if typeof(world_type) == TYPE_INT else 0
	if typeof(world_type) == TYPE_STRING:
		var s := str(world_type).strip_edges().to_lower()
		wt = 1 if (s == "xr" or s == "1") else (2 if (s == "usd" or s == "2") else 0)
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/rooms/world", {
		"action": action,
		"worldType": wt,
		"worldAssetHash": world_asset_hash,
	})


func set_world_subscribed(subscribed: bool) -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/world/subscribe", {"subscribed": subscribed})


func ensure_world_asset(asset_hash: String, iv: String, size: int = 0, asset_name: String = "") -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/world/ensure", {
		"hash": asset_hash,
		"iv": iv,
		"size": size,
		"name": asset_name,
	})


func send_xr_world_sync(payload: Dictionary) -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/xr/world-sync", payload)


func send_browser_control(payload: Dictionary) -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/browser/control", payload)


func update_player_role(target_player_id: int, uuid: String, is_admin: bool) -> Dictionary:
	return await ensure_transport().request_json(HTTPClient.METHOD_POST, "/bridge/players/role", {
		"playerId": target_player_id,
		"uuid": uuid,
		"isAdmin": is_admin,
	})


# --- Avatars ---

func _request_avatar_upload(path: String, data: PackedByteArray = PackedByteArray()) -> Dictionary:
	if avatar_upload_active:
		return {"ok": false, "error": "已有角色正在上传"}
	avatar_upload_active = true
	var resp: Dictionary
	if data.is_empty():
		resp = await ensure_transport().request_json(
			HTTPClient.METHOD_POST, path, null, PackedStringArray(), BridgeTransport.ASSET_UPLOAD_TIMEOUT_SEC
		)
	else:
		var raw := await ensure_transport().request_raw(
			HTTPClient.METHOD_POST, path, data, "application/octet-stream",
			PackedStringArray(), BridgeTransport.ASSET_UPLOAD_TIMEOUT_SEC
		)
		var body: PackedByteArray = raw.get("body", PackedByteArray())
		var parsed: Variant = null if body.is_empty() else JSON.parse_string(body.get_string_from_utf8())
		resp = {"ok": raw.get("ok", false), "status": raw.get("status", 0), "data": parsed, "error": raw.get("error", "")}
		if parsed is Dictionary and parsed.has("error"):
			resp["error"] = parsed["error"]
	avatar_upload_active = false
	avatar_upload_status = {}
	avatar_upload_progress.emit({})
	return resp


func upload_avatar(data: PackedByteArray, file_name: String) -> Dictionary:
	var path := "/bridge/avatar/upload?name=" + file_name.uri_encode()
	var resp := await _request_avatar_upload(path, data)
	if resp.get("ok", false) and _app_state() != null and resp.get("data") is Dictionary:
		var hash_value := str(resp["data"].get("hash", ""))
		if not hash_value.is_empty():
			_app_state().avatar_bytes_cache[hash_value] = data
	return resp


func restore_saved_avatar() -> Dictionary:
	return await _request_avatar_upload("/bridge/avatar/restore")


func _request_avatar_data(path: String, timeout_sec: float) -> Dictionary:
	avatar_fetches += 1
	avatar_fetch_changed.emit()
	var response := await ensure_transport().request_raw(
		HTTPClient.METHOD_GET, path, PackedByteArray(), "", PackedStringArray(), timeout_sec
	)
	avatar_fetches -= 1
	avatar_fetch_changed.emit()
	return response


func fetch_local_plain_avatar(plain_hash: String) -> Dictionary:
	var cache_key := "local:" + plain_hash
	var state := _app_state()
	if state != null and state.avatar_bytes_cache.has(cache_key):
		return {"ok": true, "status": 200, "body": state.avatar_bytes_cache[cache_key], "error": ""}
	var path := "/bridge/avatar/local/" + plain_hash.uri_encode()
	var resp := await _request_avatar_data(path, BridgeTransport.DEFAULT_HTTP_TIMEOUT_SEC)
	if bool(resp.get("ok", false)) and state != null:
		state.avatar_bytes_cache[cache_key] = resp["body"]
	return resp


func fetch_local_avatar_thumbnail(plain_hash: String, local_file_path: String = "") -> Dictionary:
	var norm_hash := plain_hash.strip_edges().to_lower()
	var cache_key := norm_hash if not norm_hash.is_empty() else (("path:" + local_file_path.strip_edges().to_lower()) if not local_file_path.strip_edges().is_empty() else "")
	if cache_key.is_empty():
		return {"ok": false, "status": 400, "texture": null, "error": "empty avatar hash"}

	var state := _app_state()
	if state != null:
		var cached_tex: Texture2D = state.get_cached_avatar_thumbnail(cache_key)
		if cached_tex != null:
			return {"ok": true, "status": 200, "texture": cached_tex, "cached": true, "error": ""}
		if state.is_avatar_thumbnail_known_missing(cache_key):
			return {"ok": false, "status": 404, "texture": null, "cached": true, "error": "thumbnail not found"}

	# 1. Query Go sidecar /bridge/avatar/local/{hash}/thumbnail when sidecar is running
	var sidecar_checked := false
	var sidecar_status := 0
	if not norm_hash.is_empty() and is_sidecar_running():
		var path := "/bridge/avatar/local/%s/thumbnail" % norm_hash.uri_encode()
		var resp := await ensure_transport().request_raw(HTTPClient.METHOD_GET, path, PackedByteArray(), "")
		sidecar_checked = true
		sidecar_status = int(resp.get("status", 0))
		if bool(resp.get("ok", false)):
			var body: PackedByteArray = resp.get("body", PackedByteArray())
			var tex := VrmThumbnailExtractor.bytes_to_rounded_cover_texture(body)
			if tex != null:
				if state != null:
					state.store_avatar_thumbnail(cache_key, tex)
				return {"ok": true, "status": 200, "texture": tex, "body": body, "cached": false, "error": ""}

	# 2. Local GLB header+bufferView fallback for built-in res:// VRMs or unindexed local files
	var fallback_path := ""
	if not norm_hash.is_empty() and BuiltInVrmRegistry.is_builtin_hash(norm_hash):
		var spec := BuiltInVrmRegistry.get_spec_by_hash(norm_hash)
		var res_p := str(spec.get("res_path", ""))
		if not res_p.is_empty() and FileAccess.file_exists(res_p):
			fallback_path = res_p
	if fallback_path.is_empty() and not local_file_path.strip_edges().is_empty() and FileAccess.file_exists(local_file_path.strip_edges()):
		fallback_path = local_file_path.strip_edges()

	if not fallback_path.is_empty():
		var local_bytes := VrmThumbnailExtractor.extract_thumbnail_bytes_from_file(fallback_path)
		if not local_bytes.is_empty():
			var local_tex := VrmThumbnailExtractor.bytes_to_rounded_cover_texture(local_bytes)
			if local_tex != null:
				if state != null:
					state.store_avatar_thumbnail(cache_key, local_tex)
				return {"ok": true, "status": 200, "texture": local_tex, "body": local_bytes, "cached": false, "error": ""}
		if state != null:
			state.store_avatar_thumbnail(cache_key, null)
		return {"ok": false, "status": 404, "texture": null, "cached": false, "error": "thumbnail not found"}

	if sidecar_checked and sidecar_status == 404:
		if state != null:
			state.store_avatar_thumbnail(cache_key, null)
		return {"ok": false, "status": 404, "texture": null, "cached": false, "error": "thumbnail not found"}

	return {"ok": false, "status": sidecar_status, "texture": null, "cached": false, "error": "thumbnail unavailable"}


func fetch_avatar(avatar_hash: String, encrypted: bool = false, iv: String = "") -> Dictionary:
	var cache_key := "%s|%s|%s" % [avatar_hash, "1" if encrypted else "0", iv]
	var state := _app_state()
	if state != null and state.avatar_bytes_cache.has(cache_key):
		return {"ok": true, "status": 200, "body": state.avatar_bytes_cache[cache_key], "error": ""}
	var path := "/bridge/avatar/" + avatar_hash.uri_encode()
	var query_parts: Array[String] = []
	if encrypted:
		query_parts.append("encrypted=1")
	if not iv.is_empty():
		query_parts.append("iv=" + iv.uri_encode())
	if not query_parts.is_empty():
		path += "?" + "&".join(query_parts)
	var resp := await _request_avatar_data(path, BridgeTransport.ASSET_DOWNLOAD_TIMEOUT_SEC)
	if bool(resp.get("ok", false)) and state != null:
		state.avatar_bytes_cache[cache_key] = resp["body"]
	return resp


# --- High-frequency Binary Upstreams ---

func send_transform(pos: Vector3, rot: Quaternion) -> Error:
	if player_id <= 0 or transport == null or not transport.is_ws_connected():
		return ERR_UNAVAILABLE
	_seq_transform += 1
	var frame := OscVmcCodec.encode_transform_frame(player_id, _seq_transform, pos, rot)
	return transport.send_ws_binary(frame)


func send_vmc(osc_payload: PackedByteArray, flags: int = 0) -> Error:
	if player_id <= 0 or transport == null or not transport.is_ws_connected():
		return ERR_UNAVAILABLE
	_seq_vmc += 1
	var frame := OscVmcCodec.encode_vmc_frame(player_id, _seq_vmc, osc_payload, flags)
	return transport.send_ws_binary(frame)


func send_voice(codec_flag: int, audio_payload: PackedByteArray) -> Error:
	if player_id <= 0 or transport == null or not transport.is_ws_connected():
		return ERR_UNAVAILABLE
	_seq_voice += 1
	var frame := OscVmcCodec.encode_voice_frame(player_id, _seq_voice, codec_flag, audio_payload)
	return transport.send_ws_binary(frame)
