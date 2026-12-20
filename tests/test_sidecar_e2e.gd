extends SceneTree

const BridgeTransportScript = preload("res://src/net/BridgeTransport.gd")
const GoSidecarTransportScript = preload("res://src/net/GoSidecarTransport.gd")
const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")
const VrmLoaderScript = preload("res://src/avatar/VrmLoader.gd")

var _failed: bool = false
var _transport: BridgeTransportScript = null
var _received_chats: Array = []
var _received_avatars: Array = []


func _fail(msg: String) -> void:
	_failed = true
	printerr("FAIL: " + msg)
	if _transport != null and is_instance_valid(_transport):
		_transport.stop()
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _init() -> void:
	call_deferred("_run_test")


func _run_test() -> void:
	var cfg_path := OS.get_temp_dir().path_join("vrm_godot_sidecar_test_%d.json" % OS.get_process_id())
	var bot_cfg_path := OS.get_temp_dir().path_join("vrm_godot_bot_test_%d.json" % OS.get_process_id())
	if FileAccess.file_exists(cfg_path):
		DirAccess.remove_absolute(cfg_path)
	if FileAccess.file_exists(bot_cfg_path):
		DirAccess.remove_absolute(bot_cfg_path)

	_transport = GoSidecarTransportScript.new()
	root.add_child(_transport)

	var ws_texts: Array[String] = []
	_transport.ws_text_received.connect(func(txt: String) -> void:
		ws_texts.append(txt)
		var parsed: Variant = JSON.parse_string(txt)
		if typeof(parsed) == TYPE_DICTIONARY:
			var t := str(parsed.get("type", ""))
			if t == "chat":
				_received_chats.append(parsed.get("data", {}))
			elif t == "avatar_updated":
				_received_avatars.append(parsed.get("data", {}))
	)

	var start_res := _transport.start({
		"config_path": cfg_path,
		"initial_name": "初次见面 Desktop",
		"bot_config_path": bot_cfg_path,
	})
	if not _assert_true(bool(start_res.get("ok", false)), "sidecar start failed: " + str(start_res)):
		return
	var sidecar_pid := int(start_res.get("pid", 0))
	if not _assert_true(sidecar_pid > 0, "invalid sidecar pid"):
		return
	if not _assert_true(not str(start_res.get("token", "")).is_empty(), "empty auth token"):
		return
	print("Handshake OK: addr=%s pid=%d" % [str(start_res["addr"]), sidecar_pid])

	# Wait for WS open
	var ws_deadline := Time.get_ticks_msec() + 5000
	while not _transport.is_ws_connected() and Time.get_ticks_msec() < ws_deadline:
		await process_frame
	if not _assert_true(_transport.is_ws_connected(), "WS failed to connect within 5s"):
		return
	print("WS connected OK")

	# Verify GET /bridge/profiles works with X-Bridge-Token
	var prof_resp: Dictionary = await _transport.request_json(HTTPClient.METHOD_GET, "/bridge/profiles")
	if not _assert_true(bool(prof_resp.get("ok", false)), "GET /bridge/profiles failed: " + str(prof_resp)):
		return

	var profiles: Array = prof_resp.data.profiles
	if not _assert_true(profiles.size() == 1 and profiles[0].name == "初次见面 Desktop", "first profile name lost"):
		return

	# Start embedded server on ephemeral-ish test port 26545
	var emb_resp: Dictionary = await _transport.request_json(HTTPClient.METHOD_POST, "/bridge/embedded-server/start", {
		"port": 26545,
		"enableLanDiscovery": false,
		"avatarCacheTtlDays": 1,
	})
	if not _assert_true(bool(emb_resp.get("ok", false)), "embedded server start failed: " + str(emb_resp)):
		return
	var emb_data: Dictionary = emb_resp.get("data", {})
	if not _assert_true(bool(emb_data.get("running", false)), "embedded server not running"):
		return
	var srv_port := int(emb_data.get("port", 26545))
	var srv_addr := "127.0.0.1:%d" % srv_port
	print("Embedded server started OK on " + srv_addr)

	# Connect as desktop client (clientType=2)
	var conn_resp: Dictionary = await _transport.request_json(HTTPClient.METHOD_POST, "/bridge/connect", {
		"serverAddr": srv_addr,
		"name": "E2ETester",
		"clientType": 2,
	})
	if not _assert_true(bool(conn_resp.get("ok", false)), "connect failed: " + str(conn_resp)):
		return
	var welcome: Dictionary = conn_resp.get("data", {})
	var player_id := int(welcome.get("playerId", 0))
	if not _assert_true(player_id > 0, "invalid playerId in welcome"):
		return
	var room_dict: Variant = welcome.get("room", {})
	if not _assert_true(typeof(room_dict) == TYPE_DICTIONARY and not str((room_dict as Dictionary).get("name", "")).is_empty(), "missing nested welcome.room.name"):
		return
	print("Connected OK: playerId=%d room=%s layout=%d worldType=%d" % [
		player_id, str(room_dict.get("name", "")), int(room_dict.get("layoutType", 0)), int(room_dict.get("worldType", 0))
	])

	# Verify rooms/layout and rooms/world (integer worldType) endpoints
	var lay_resp: Dictionary = await _transport.request_json(HTTPClient.METHOD_POST, "/bridge/rooms/layout", {"layoutType": 0, "roundRadius": 1.6})
	if not _assert_true(bool(lay_resp.get("ok", false)), "rooms/layout failed: " + str(lay_resp)):
		return
	var wrld_resp: Dictionary = await _transport.request_json(HTTPClient.METHOD_POST, "/bridge/rooms/world", {"action": "set_type", "worldType": 1, "worldAssetHash": ""})
	if not _assert_true(bool(wrld_resp.get("ok", false)), "rooms/world int worldType=1 failed: " + str(wrld_resp)):
		return
	await _transport.request_json(HTTPClient.METHOD_POST, "/bridge/rooms/world", {"action": "set_type", "worldType": 0, "worldAssetHash": ""})

	# Send chat and wait for broadcast back over WS
	var chat_resp: Dictionary = await _transport.request_json(HTTPClient.METHOD_POST, "/bridge/chat", {"text": "hello godot sidecar"})
	if not _assert_true(bool(chat_resp.get("ok", false)), "chat failed: " + str(chat_resp)):
		return
	var chat_deadline := Time.get_ticks_msec() + 3000
	while _received_chats.is_empty() and Time.get_ticks_msec() < chat_deadline:
		await process_frame
	if not _assert_true(not _received_chats.is_empty(), "did not receive chat broadcast over WS"):
		return
	print("Chat roundtrip OK: " + str(_received_chats[0].get("text", "")))

	# Send binary Transform & VMC frames over WS
	var tf_frame := OscVmcCodecScript.encode_transform_frame(player_id, 1, Vector3(1.0, 0.0, -2.0), Quaternion.IDENTITY)
	if not _assert_true(_transport.send_ws_binary(tf_frame) == OK, "send_ws_binary transform failed"):
		return
	var osc := OscVmcCodecScript.pack_vmc_bundle([{"bone": "hips", "pos": Vector3.ZERO, "rot": Quaternion.IDENTITY}], {"aa": 0.4})
	var vmc_frame := OscVmcCodecScript.encode_vmc_frame(player_id, 1, osc)
	if not _assert_true(_transport.send_ws_binary(vmc_frame) == OK, "send_ws_binary vmc failed"):
		return

	# Upload AvatarSample_A.vrm via /bridge/avatar/upload and fetch back via /bridge/avatar/{hash} -> load with VrmLoader
	var vrm_path := "res://assets/vrm/AvatarSample_A.vrm"
	var vrm_bytes := FileAccess.get_file_as_bytes(vrm_path)
	if not _assert_true(not vrm_bytes.is_empty(), "failed to read AvatarSample_A.vrm"):
		return
	var up_resp: Dictionary = await _transport.request_raw(HTTPClient.METHOD_POST, "/bridge/avatar/upload?name=AvatarSample_A.vrm", vrm_bytes, "application/octet-stream")
	if not _assert_true(bool(up_resp.get("ok", false)), "avatar upload failed: " + str(up_resp)):
		return
	var up_json: Variant = JSON.parse_string(up_resp.get("body", PackedByteArray()).get_string_from_utf8())
	if not _assert_true(typeof(up_json) == TYPE_DICTIONARY and not str(up_json.get("hash", "")).is_empty(), "missing hash in upload response"):
		return
	var avatar_hash := str(up_json["hash"])
	var av_deadline := Time.get_ticks_msec() + 3000
	while _received_avatars.is_empty() and Time.get_ticks_msec() < av_deadline:
		await process_frame
	if not _assert_true(not _received_avatars.is_empty(), "did not receive avatar_updated broadcast over WS"):
		return
	var av_ev: Dictionary = _received_avatars[0]
	var is_encrypted := bool(av_ev.get("encrypted", av_ev.get("avatarEncrypted", false)))
	var iv := str(av_ev.get("iv", av_ev.get("avatarIv", "")))
	var fetch_path := "/bridge/avatar/" + str(av_ev.get("avatarHash", avatar_hash))
	if is_encrypted:
		fetch_path += "?encrypted=1&iv=" + iv.uri_encode()
	var fetch_resp: Dictionary = await _transport.request_raw(HTTPClient.METHOD_GET, fetch_path, PackedByteArray(), "")
	if not _assert_true(bool(fetch_resp.get("ok", false)), "avatar fetch failed"):
		return
	var fetched_bytes: PackedByteArray = fetch_resp.get("body", PackedByteArray())
	var load_res := VrmLoaderScript.load_vrm_from_bytes(fetched_bytes, "AvatarSample_A.vrm", false)
	if not _assert_true(bool(load_res.get("ok", false)), "VrmLoader failed on fetched bytes: " + str(load_res.get("error", ""))):
		return
	var loaded_avatar: VrmLoaderScript.LoadedVrmAvatar = load_res["avatar"]
	loaded_avatar.root.free()
	print("Avatar upload -> fetch -> VrmLoader OK (hash=%s, bytes=%d)" % [avatar_hash.substr(0, 12), fetched_bytes.size()])

	# Verify clean stop & process exit within 2s
	await _transport.request_json(HTTPClient.METHOD_POST, "/bridge/disconnect")
	await _transport.request_json(HTTPClient.METHOD_POST, "/bridge/embedded-server/stop")
	_transport.stop()

	var exit_deadline := Time.get_ticks_msec() + 2000
	while OS.is_process_running(sidecar_pid) and Time.get_ticks_msec() < exit_deadline:
		OS.delay_msec(20)
	if not _assert_true(not OS.is_process_running(sidecar_pid), "vrm-bridge zombie process still running after stop()"):
		return

	if FileAccess.file_exists(cfg_path):
		DirAccess.remove_absolute(cfg_path)
	if FileAccess.file_exists(bot_cfg_path):
		DirAccess.remove_absolute(bot_cfg_path)

	print("ALL Sidecar E2E TESTS PASSED")
	quit(0)
