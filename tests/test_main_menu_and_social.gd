extends SceneTree

const AppStateScript = preload("res://src/autoload/AppState.gd")
const BridgeClientScript = preload("res://src/autoload/BridgeClient.gd")
const UiTheme = preload("res://src/ui/UiTheme.gd")
const MainScript = preload("res://src/ui/Main.gd")
const MainMenuScript = preload("res://src/ui/menu/MainMenu.gd")
const WorldControllerScript = preload("res://src/world/WorldController.gd")

var _failed: int = 0
var _bridge_client: Node = null


func _init() -> void:
	call_deferred("_run")


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		printerr("FAIL: " + msg)
		_failed += 1
		return false
	return true


func _cleanup_sidecar() -> void:
	if _bridge_client != null and is_instance_valid(_bridge_client) and _bridge_client.has_method("stop_sidecar"):
		_bridge_client.stop_sidecar()


func _run() -> void:
	print("Running test_main_menu_and_social.gd ...")
	var ok1 := await _test_menu_layout_and_social_ui()
	var ok2 := await _test_sidecar_multi_server_rooms_friends_dm()
	_cleanup_sidecar()
	if not ok1 or not ok2 or _failed > 0:
		printerr("test_main_menu_and_social FAILED (%d)" % _failed)
		quit(1)
		return
	print("ALL MainMenu & Social tests PASSED!")
	quit(0)


func _test_menu_layout_and_social_ui() -> bool:
	var st: Node = root.get_node_or_null("AppState")
	var created_st := false
	if st == null:
		st = AppStateScript.new()
		st.name = "AppState"
		root.add_child(st)
		created_st = true

	st.apply_profile_store({
		"activeUuid": "u-me",
		"profiles": [{"uuid": "u-me", "name": "TesterMe"}],
		"servers": [
			{"id": "srv-1", "name": "Alpha", "host": "127.0.0.1", "port": 25545, "autoConnect": true},
			{"id": "srv-2", "name": "Beta", "host": "127.0.0.1", "port": 25546, "autoConnect": true},
		],
	})
	st.apply_server_connections({
		"activeRoomServerId": "",
		"connections": [
			{"id": "srv-1", "name": "Alpha", "addr": "127.0.0.1:25545", "state": "connected", "inRoom": false, "rttMs": 2, "rooms": [{"roomId": 0, "name": "Lobby", "playerCount": 1, "maxPlayers": 7}]},
			{"id": "srv-2", "name": "Beta", "addr": "127.0.0.1:25546", "state": "connected", "inRoom": false, "rttMs": 4, "rooms": [{"roomId": 1, "name": "Lounge", "playerCount": 3, "maxPlayers": 8}]},
		],
	})
	st.apply_friends_payload({
		"friends": [
			{
				"uuid": "f-alice",
				"nickname": "Alice",
				"online": true,
				"inRoom": true,
				"serverId": "srv-2",
				"serverName": "Beta",
				"serverAddr": "127.0.0.1:25546",
				"roomId": 1,
				"roomName": "Lounge",
			},
			{
				"uuid": "f-bob",
				"nickname": "Bob",
				"online": false,
				"inRoom": false,
			},
		],
	})
	st.apply_dm_conversations({
		"totalUnread": 1,
		"conversations": [
			{"peerUuid": "f-alice", "peerName": "Alice", "lastText": "See you in Lounge!", "unreadCount": 1},
		],
	})
	st.apply_dm_history("f-alice", [
		{"peerUuid": "f-alice", "fromName": "Alice", "text": "See you in Lounge!", "outgoing": false, "delivered": true},
	])

	var host := Control.new()
	host.size = Vector2(1280, 800)
	host.theme = UiTheme.build_dark_theme()
	root.add_child(host)

	var menu := MainMenuScript.new()
	host.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	for sz in [Vector2(1280, 800), Vector2(960, 640), Vector2(1920, 1080)]:
		host.size = sz
		var vp_rect := Rect2(Vector2.ZERO, sz)
		for tid in ["worlds", "avatars", "social", "settings"]:
			menu.select_tab(tid)
			await process_frame
			await process_frame
			if not _assert_true(menu.size == sz, "MainMenu size=%s expected %s on tab %s" % [str(menu.size), str(sz), tid]):
				host.queue_free()
				if created_st: st.queue_free()
				return false
			var tab_ctrl: Control = menu._tabs_map[tid]
			var tr: Rect2 = tab_ctrl.get_global_rect()
			if not _assert_true(tr.position.x >= -1.0 and tr.end.x <= vp_rect.end.x + 1.0 and tr.end.y <= vp_rect.end.y + 1.0, "Tab %s overflowed viewport %s: %s" % [tid, str(sz), str(tr)]):
				host.queue_free()
				if created_st: st.queue_free()
				return false

		# Verify Social dual-column & DM header favorite button placement above messages
		menu.select_tab("social")
		await menu._social_tab.open_dm("f-alice", "Alice", "srv-2")
		await process_frame
		await process_frame
		var left_r: Rect2 = menu._social_tab._left_col.get_global_rect()
		var fav_r: Rect2 = menu._social_tab._fav_btn.get_global_rect()
		var msg_r: Rect2 = menu._social_tab._msg_scroll.get_global_rect()
		if not _assert_true(menu._social_tab._fav_btn.visible and menu._social_tab._fav_btn.text.contains("已收藏"), "DM header favorite button should show 已收藏 for Alice"):
			host.queue_free()
			if created_st: st.queue_free()
			return false
		if not _assert_true(left_r.end.x <= msg_r.position.x + 1.0, "SocialTab dual columns overlap at %s" % str(sz)):
			host.queue_free()
			if created_st: st.queue_free()
			return false
		if not _assert_true(fav_r.end.y <= msg_r.position.y + 4.0, "Favorite button should sit above message list (fav=%s msg=%s)" % [str(fav_r), str(msg_r)]):
			host.queue_free()
			if created_st: st.queue_free()
			return false

		# Verify Friends sub-page displays nickname, online status, and room name
		menu._social_tab.show_friends_page()
		await process_frame
		var friends_txt := _collect_label_text(menu._social_tab._friends_box)
		if not _assert_true(("Alice" in friends_txt) and ("在线" in friends_txt) and ("Lounge" in friends_txt), "Friends sub-page missing nickname/status/room: " + friends_txt):
			host.queue_free()
			if created_st: st.queue_free()
			return false

	host.queue_free()
	if created_st:
		st.queue_free()
	return true


func _collect_label_text(node: Node) -> String:
	var acc := ""
	if node is Label:
		acc += (node as Label).text + "\n"
	for ch in node.get_children():
		acc += _collect_label_text(ch)
	return acc


func _test_sidecar_multi_server_rooms_friends_dm() -> bool:
	var st := root.get_node_or_null("AppState")
	if st == null:
		st = AppStateScript.new()
		st.name = "AppState"
		root.add_child(st)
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

	var tmp_dir := OS.get_temp_dir()
	var pid := OS.get_process_id()
	var cfg_path := tmp_dir.path_join("vrm_godot_menu_cfg_%d.json" % pid)
	var bot_cfg_path := tmp_dir.path_join("vrm_godot_menu_bot_%d.json" % pid)
	var dm_path := tmp_dir.path_join("dm_history.json")
	for p in [cfg_path, bot_cfg_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

	var start_res: Dictionary = _bridge_client.start_sidecar({
		"config_path": cfg_path,
		"bot_config_path": bot_cfg_path,
		"edition": "desktop",
	})
	if not _assert_true(bool(start_res.get("ok", false)), "sidecar start failed: " + str(start_res)):
		main_node.queue_free()
		return false

	var ws_deadline := Time.get_ticks_msec() + 5000
	while not _bridge_client.is_ws_connected() and Time.get_ticks_msec() < ws_deadline:
		await process_frame
	if not _assert_true(_bridge_client.is_ws_connected(), "Bridge WS failed to connect"):
		main_node.queue_free()
		return false

	# Start embedded server on isolated port 26588
	var emb_resp: Dictionary = await _bridge_client.start_embedded_server({
		"serverName": "GodotMenuTestSrv",
		"port": 26588,
		"enableLanDiscovery": false,
		"avatarCacheTtlDays": 1,
	})
	if not _assert_true(bool(emb_resp.get("ok", false)), "start embedded server failed: " + str(emb_resp)):
		main_node.queue_free()
		return false

	# Wait for __embedded__ auto-connect in social mode
	var conn_deadline := Time.get_ticks_msec() + 5000
	var emb_connected := false
	while Time.get_ticks_msec() < conn_deadline:
		await _bridge_client.get_connections()
		for c_var in st.server_connections:
			if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == "__embedded__":
				if str((c_var as Dictionary).get("state", "")) == "connected" and not bool((c_var as Dictionary).get("inRoom", true)):
					emb_connected = true
					break
		if emb_connected:
			break
		await process_frame
	if not _assert_true(emb_connected, "Embedded server did not auto-connect in social mode"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Create room CozyCafe on __embedded__ and browse it
	var cr_resp: Dictionary = await _bridge_client.create_server_room("__embedded__", {
		"name": "CozyCafe",
		"maxPlayers": 6,
	})
	if not _assert_true(bool(cr_resp.get("ok", false)), "create_server_room CozyCafe failed: " + str(cr_resp)):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	var created_room: Dictionary = (cr_resp["data"] as Dictionary).get("room", {})
	var cafe_rid := int(created_room.get("roomId", 1))

	# Join CozyCafe -> MainMenu hides, InWorldHud shows
	var join_resp: Dictionary = await _bridge_client.join_server_room("__embedded__", cafe_rid)
	if not _assert_true(bool(join_resp.get("ok", false)) and bool(st.session_connected) and int(st.room_id) == cafe_rid, "join CozyCafe failed"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	await process_frame
	if not _assert_true((not main_node._main_menu.visible) and main_node._in_world_hud.visible, "MainMenu should hide and InWorldHud should show upon entering room"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Toggle MainMenu in-world (ESC behavior)
	main_node._toggle_in_world_menu()
	await process_frame
	if not _assert_true(main_node._main_menu.is_menu_open() and main_node._in_world_hud.is_input_blocking(), "ESC toggle should open MainMenu and block movement"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	main_node._toggle_in_world_menu()
	await process_frame
	if not _assert_true(not main_node._main_menu.is_menu_open(), "Second toggle should close MainMenu"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Leave room -> returns to MainMenu while __embedded__ stays connected in social mode
	var lv_resp: Dictionary = await _bridge_client.leave_room()
	if not _assert_true(bool(lv_resp.get("ok", false)) and not bool(st.session_connected) and main_node._main_menu.visible, "leave_room failed"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	await _bridge_client.get_connections()
	var still_social := false
	for c_var in st.server_connections:
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == "__embedded__":
			still_social = str((c_var as Dictionary).get("state", "")) == "connected" and not bool((c_var as Dictionary).get("inRoom", true))
	if not _assert_true(still_social, "Server should stay connected in social mode after leaving room"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Favorite button toggle + DM history verification
	var peer_u := "88888888-8888-4888-8888-888888888888"
	await main_node._main_menu.open_dm(peer_u, "PeerTest", "__embedded__")
	await process_frame
	main_node._main_menu._social_tab._fav_btn.pressed.emit()
	for _i in range(8):
		await process_frame
	if not _assert_true(st.is_friend(peer_u), "Clicking header favorite button should save peer UUID to friends"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	var dm_send: Dictionary = await _bridge_client.send_dm(peer_u, "Hello offline peer", "__embedded__", "PeerTest")
	if not _assert_true(bool(dm_send.get("ok", false)), "send_dm failed: " + str(dm_send)):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	var dm_hist: Dictionary = await _bridge_client.get_dm_history(peer_u)
	var msgs: Array = (dm_hist["data"] as Dictionary).get("messages", []) if bool(dm_hist.get("ok", false)) else []
	if not _assert_true(msgs.size() >= 1 and str((msgs[0] as Dictionary).get("text", "")) == "Hello offline peer", "DM history not persisted on sidecar"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	await _bridge_client.stop_embedded_server()
	main_node.queue_free()
	return true
