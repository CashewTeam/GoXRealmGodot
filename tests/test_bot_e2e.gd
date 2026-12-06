extends SceneTree

const AppStateScript = preload("res://src/autoload/AppState.gd")
const BridgeClientScript = preload("res://src/autoload/BridgeClient.gd")
const WorldControllerScript = preload("res://src/world/WorldController.gd")
const MainScript = preload("res://src/ui/Main.gd")

var _failed: bool = false
var _bridge_client: Node = null


func _fail(msg: String) -> void:
	_failed = true
	printerr("FAIL: " + msg)
	if _bridge_client != null and is_instance_valid(_bridge_client) and _bridge_client.has_method("stop_sidecar"):
		_bridge_client.stop_sidecar()
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _init() -> void:
	call_deferred("_run_e2e")


func _http_json(method: HTTPClient.Method, url: String, headers: PackedStringArray, body: Variant = null) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 15.0
	root.add_child(req)
	var raw_body := PackedByteArray()
	var req_headers := headers.duplicate()
	if body != null:
		raw_body = JSON.stringify(body).to_utf8_buffer()
		req_headers.append("Content-Type: application/json")
	var err := req.request_raw(url, req_headers, method, raw_body)
	if err != OK:
		req.queue_free()
		return {"ok": false, "status": 0, "error": error_string(err)}
	var arr: Array = await req.request_completed
	req.queue_free()
	var res_code := int(arr[0])
	var http_status := int(arr[1])
	var bytes: PackedByteArray = arr[3]
	var txt := bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(txt) if not txt.is_empty() else null
	return {
		"ok": res_code == HTTPRequest.RESULT_SUCCESS and http_status >= 200 and http_status < 300,
		"status": http_status,
		"data": parsed,
		"raw": txt,
	}


func _call_mcp_tool(mcp_url: String, headers: PackedStringArray, req_id: int, tool_name: String, args: Dictionary) -> Dictionary:
	var resp := await _http_json(HTTPClient.METHOD_POST, mcp_url, headers, {
		"jsonrpc": "2.0",
		"id": req_id,
		"method": "tools/call",
		"params": {
			"name": tool_name,
			"arguments": args,
		},
	})
	if not bool(resp.get("ok", false)):
		return {"ok": false, "error": "HTTP %d %s" % [int(resp.get("status", 0)), str(resp.get("raw", ""))]}
	var rpc: Variant = resp.get("data", {})
	if typeof(rpc) != TYPE_DICTIONARY or (rpc as Dictionary).has("error"):
		return {"ok": false, "error": "RPC error: " + str(rpc)}
	var result: Variant = (rpc as Dictionary).get("result", {})
	if typeof(result) == TYPE_DICTIONARY and bool((result as Dictionary).get("isError", false)):
		return {"ok": false, "error": "Tool error: " + str(result)}
	var text := ""
	if typeof(result) == TYPE_DICTIONARY:
		var blocks: Variant = (result as Dictionary).get("content", [])
		if typeof(blocks) == TYPE_ARRAY and not (blocks as Array).is_empty():
			text = str(((blocks as Array)[0] as Dictionary).get("text", ""))
	return {
		"ok": true,
		"result": result,
		"parsed": JSON.parse_string(text) if not text.is_empty() else null,
	}


func _run_e2e() -> void:
	var state := root.get_node_or_null("AppState")
	if state == null:
		state = AppStateScript.new()
		state.name = "AppState"
		root.add_child(state)

	_bridge_client = root.get_node_or_null("BridgeClient")
	if _bridge_client == null:
		_bridge_client = BridgeClientScript.new()
		_bridge_client.name = "BridgeClient"
		root.add_child(_bridge_client)

	var main_node := MainScript.new()
	main_node.name = "Main"
	main_node.disable_auto_boot = true
	var wc := WorldControllerScript.new()
	wc.name = "WorldController"
	main_node.add_child(wc)
	root.add_child(main_node)
	await process_frame
	if not _assert_true(main_node._main_menu != null and main_node._main_menu._settings_tab != null, "MainMenu SettingsTab Bot controls must compile and attach"):
		return
	if not _assert_true(main_node._in_world_hud != null and main_node._in_world_hud._bot_bar != null and main_node._in_world_hud._asr_panel != null, "InWorldHud Bot overlays must attach"):
		return

	main_node._apply_bot_runtime_options(state.bot_status)
	_bridge_client.set_rpc_handler(Callable(main_node, "_handle_bridge_rpc"))

	var tmp_dir := OS.get_temp_dir()
	var cfg_path := tmp_dir.path_join("vrm_godot_bot_client_%d.json" % OS.get_process_id())
	var bot_cfg_path := tmp_dir.path_join("vrm_godot_bot_cfg_%d.json" % OS.get_process_id())
	for p in [cfg_path, bot_cfg_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

	var start_res: Dictionary = _bridge_client.start_sidecar({
		"config_path": cfg_path,
		"bot_config_path": bot_cfg_path,
		"edition": "bot",
		"start_in_bot_mode": true,
		"api_addr": "127.0.0.1:0",
	})
	if not _assert_true(bool(start_res.get("ok", false)), "bot sidecar start failed: " + str(start_res)):
		return
	var sidecar_pid := int(start_res.get("pid", 0))
	if not _assert_true(sidecar_pid > 0, "invalid sidecar pid"):
		return

	# Wait for bridge WS open
	var ws_deadline := Time.get_ticks_msec() + 5000
	while not _bridge_client.is_ws_connected() and Time.get_ticks_msec() < ws_deadline:
		await process_frame
	if not _assert_true(_bridge_client.is_ws_connected(), "Bridge WS failed to connect"):
		return

	var bot_st_resp: Dictionary = await _bridge_client.get_bot_status()
	if not _assert_true(bool(bot_st_resp.get("ok", false)), "GET /bridge/bot/status failed"):
		return
	if not _assert_true(bool(state.bot_active) and state.bot_edition == "bot", "Bot mode should be active on launch"):
		return

	var bot_addr := str(state.bot_status.get("effectiveListenAddr", ""))
	var bot_token := str(state.bot_config.get("authToken", ""))
	if not _assert_true(not bot_addr.is_empty() and not bot_token.is_empty(), "Bot gateway addr & token missing"):
		return
	var bot_base := "http://" + bot_addr
	var mcp_url := bot_base + "/mcp"
	var auth_headers := PackedStringArray(["Authorization: Bearer " + bot_token])
	print("Bot Gateway ready at %s" % bot_base)

	# 1. Start embedded server on ephemeral-ish port 26547
	var emb_resp: Dictionary = await _bridge_client.start_embedded_server({
		"port": 26547,
		"enableLanDiscovery": false,
		"avatarCacheTtlDays": 1,
	})
	if not _assert_true(bool(emb_resp.get("ok", false)), "embedded server start failed: " + str(emb_resp)):
		return
	var srv_addr := "127.0.0.1:%d" % int((emb_resp["data"] as Dictionary).get("port", 26547))

	# 2. Verify GET /api/v1/bot/state shows rpcConnected=true
	var st_http := await _http_json(HTTPClient.METHOD_GET, bot_base + "/api/v1/bot/state", auth_headers)
	if not _assert_true(bool(st_http.get("ok", false)), "GET /api/v1/bot/state failed"):
		return
	var bot_meta: Dictionary = (st_http["data"] as Dictionary).get("bot", {})
	if not _assert_true(bool(bot_meta.get("rpcConnected", false)), "expected rpcConnected=true"):
		return

	# 3. Verify MCP initialize + tools/list has all 14 tools
	var init_http := await _http_json(HTTPClient.METHOD_POST, mcp_url, auth_headers, {
		"jsonrpc": "2.0",
		"id": 1,
		"method": "initialize",
		"params": {"protocolVersion": "2025-03-26"},
	})
	if not _assert_true(bool(init_http.get("ok", false)), "MCP initialize failed"):
		return

	var list_http := await _http_json(HTTPClient.METHOD_POST, mcp_url, auth_headers, {
		"jsonrpc": "2.0",
		"id": 2,
		"method": "tools/list",
	})
	if not _assert_true(bool(list_http.get("ok", false)), "MCP tools/list failed"):
		return
	var tools: Array = ((list_http["data"] as Dictionary).get("result", {}) as Dictionary).get("tools", [])
	if not _assert_true(tools.size() == 14, "expected 14 MCP tools, got %d" % tools.size()):
		return

	# 4. Call vrm_bot_session(connect) via MCP
	var conn_call := await _call_mcp_tool(mcp_url, auth_headers, 3, "vrm_bot_session", {
		"action": "connect",
		"serverAddr": srv_addr,
	})
	if not _assert_true(bool(conn_call.get("ok", false)), "vrm_bot_session connect failed: " + str(conn_call)):
		return
	if not _assert_true(bool(state.session_connected) and int(state.local_client_type) == 0, "Bot should connect with clientType=0"):
		return

	# Wait physics frames so LocalPlayerController runs
	for _i in range(4):
		await physics_frame

	# 5. Call vrm_bot_move, vrm_bot_action, vrm_bot_expression, vrm_bot_send_chat, vrm_bot_seat, vrm_bot_get_state
	var move_call := await _call_mcp_tool(mcp_url, auth_headers, 4, "vrm_bot_move", {
		"mode": "move_to",
		"x": 1.2,
		"z": 0.4,
		"sprint": true,
	})
	if not _assert_true(bool(move_call.get("ok", false)), "vrm_bot_move failed: " + str(move_call)):
		return

	var act_call := await _call_mcp_tool(mcp_url, auth_headers, 5, "vrm_bot_action", {
		"posture": "crouch",
		"jump": false,
	})
	if not _assert_true(bool(act_call.get("ok", false)), "vrm_bot_action failed: " + str(act_call)):
		return

	var expr_call := await _call_mcp_tool(mcp_url, auth_headers, 6, "vrm_bot_expression", {
		"blends": {"happy": 0.8},
		"durationMs": 0,
		"fadeMs": 0,
	})
	if not _assert_true(bool(expr_call.get("ok", false)), "vrm_bot_expression failed: " + str(expr_call)):
		return

	var chat_call := await _call_mcp_tool(mcp_url, auth_headers, 7, "vrm_bot_send_chat", {
		"text": "hello from Godot Bot MCP",
	})
	if not _assert_true(bool(chat_call.get("ok", false)), "vrm_bot_send_chat failed: " + str(chat_call)):
		return

	var seat_call := await _call_mcp_tool(mcp_url, auth_headers, 8, "vrm_bot_seat", {"action": "reset"})
	if not _assert_true(bool(seat_call.get("ok", false)), "vrm_bot_seat(reset) failed: " + str(seat_call)):
		return

	var vrm_sample := "E:/github/VRMLanServer/assets/VRM/Seed-san.vrm"
	if FileAccess.file_exists(vrm_sample):
		var av_call := await _call_mcp_tool(mcp_url, auth_headers, 81, "vrm_bot_set_avatar", {"filePath": vrm_sample})
		if not _assert_true(bool(av_call.get("ok", false)), "vrm_bot_set_avatar failed: " + str(av_call)):
			return
		var av_parsed: Dictionary = av_call.get("parsed", {})
		var fe_av: Dictionary = av_parsed.get("frontend", {})
		if not _assert_true(bool(fe_av.get("loaded", false)) and not (fe_av.get("expressions", []) as Array).is_empty(), "bot.avatar.load frontend result mismatch: " + str(av_parsed)):
			return

	var vrma_sample := "E:/github/VRMLanServer/assets/VRMA/舞蹈-478帧.vrma"
	if FileAccess.file_exists(vrma_sample):
		var vrma_play := await _call_mcp_tool(mcp_url, auth_headers, 82, "vrm_bot_vrma", {
			"action": "play",
			"filePath": vrma_sample,
			"loop": true,
		})
		if not _assert_true(bool(vrma_play.get("ok", false)), "vrm_bot_vrma play failed: " + str(vrma_play)):
			return
		var st_vrma := await _call_mcp_tool(mcp_url, auth_headers, 83, "vrm_bot_get_state", {"chatLimit": 0, "includeAssets": true})
		if not _assert_true(bool(st_vrma.get("ok", false)), "vrm_bot_get_state during VRMA failed"):
			return
		var self_vrma: Dictionary = (st_vrma.get("parsed", {}) as Dictionary).get("self", {})
		if not _assert_true(bool(self_vrma.get("vrmaPlaying", false)), "expected vrmaPlaying=true: " + str(self_vrma)):
			return
		var vrma_stop := await _call_mcp_tool(mcp_url, auth_headers, 84, "vrm_bot_vrma", {"action": "stop"})
		if not _assert_true(bool(vrma_stop.get("ok", false)), "vrm_bot_vrma stop failed: " + str(vrma_stop)):
			return

	var state_call := await _call_mcp_tool(mcp_url, auth_headers, 9, "vrm_bot_get_state", {"chatLimit": 5, "includeAssets": true})
	if not _assert_true(bool(state_call.get("ok", false)), "vrm_bot_get_state failed: " + str(state_call)):
		return
	var st_parsed: Dictionary = state_call.get("parsed", {})
	var self_obj: Dictionary = st_parsed.get("self", {})
	if not _assert_true(str(self_obj.get("posture", "")) == "crouch" and int(self_obj.get("clientType", -1)) == 0, "state snapshot posture/clientType mismatch: " + str(self_obj)):
		return
	if FileAccess.file_exists(vrm_sample):
		if not _assert_true(bool(self_obj.get("hasLocalVrm", false)) and not bool(self_obj.get("vrmaPlaying", true)), "expected hasLocalVrm=true and vrmaPlaying=false after stop"):
			return

	# 6. Verify manual takeover blocks motion RPC
	var to_resp: Dictionary = await _bridge_client.set_bot_takeover(true)
	if not _assert_true(bool(to_resp.get("ok", false)) and bool(state.bot_manual_takeover), "set_bot_takeover(true) failed"):
		return
	var blocked_move := await _call_mcp_tool(mcp_url, auth_headers, 10, "vrm_bot_move", {"mode": "stop"})
	if not _assert_true(not bool(blocked_move.get("ok", false)), "manual takeover should reject bot move RPC"):
		return
	await _bridge_client.set_bot_takeover(false)

	# 7. Disconnect via MCP & clean shutdown
	var disc_call := await _call_mcp_tool(mcp_url, auth_headers, 11, "vrm_bot_session", {"action": "disconnect"})
	if not _assert_true(bool(disc_call.get("ok", false)), "vrm_bot_session disconnect failed: " + str(disc_call)):
		return
	if not _assert_true(not bool(state.session_connected), "session should be disconnected"):
		return

	await _bridge_client.stop_embedded_server()
	_bridge_client.stop_sidecar()
	for _k in range(5):
		await process_frame
	if not _assert_true(not OS.is_process_running(sidecar_pid), "sidecar process must exit cleanly (anti-zombie)"):
		return

	for p in [cfg_path, bot_cfg_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

	print("ALL Bot E2E (MCP + RPC + World + Sidecar) TESTS PASSED")
	quit(0)
