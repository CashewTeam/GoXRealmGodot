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
			{
				"id": "srv-1",
				"name": "Alpha",
				"addr": "127.0.0.1:25545",
				"state": "connected",
				"isAdmin": true,
				"inRoom": false,
				"rttMs": 2,
				"rooms": [
					{"roomId": 0, "name": "Lobby", "playerCount": 1, "maxPlayers": 7, "worldType": 0},
					{"roomId": 3, "name": "UsdGallery", "playerCount": 0, "maxPlayers": 8, "worldType": 2, "worldAssetName": "Classroom.usdz"},
				],
			},
			{"id": "srv-2", "name": "Beta", "addr": "127.0.0.1:25546", "state": "connected", "isAdmin": false, "inRoom": false, "rttMs": 4, "rooms": [{"roomId": 1, "name": "Lounge", "playerCount": 3, "maxPlayers": 8, "worldType": 0}]},
			{"id": "srv-3", "name": "Gamma", "addr": "127.0.0.1:25547", "state": "disconnected", "isAdmin": false, "inRoom": false, "rooms": [{"roomId": 2, "name": "OfflineHidden", "playerCount": 0, "maxPlayers": 4}]},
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

	st.apply_embedded_status({
		"running": false,
		"port": 25545,
		"config": {
			"serverName": "LocalTest",
			"port": 25545.0,
			"maxPlayers": 7.0,
			"defaultRoomLayout": 0.0,
			"enableLanDiscovery": true,
			"autoStart": false,
		},
	})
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

	# Verify WorldsTab unified "所有" list aggregates connected servers & filters by server
	if not _assert_true(menu._worlds_tab._selected_server_id == "__all__", "WorldsTab should default to __all__ filter, got: " + menu._worlds_tab._selected_server_id):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	var all_rooms_txt := _collect_label_text(menu._worlds_tab._rooms_box)
	if not _assert_true(("Lobby" in all_rooms_txt) and ("Lounge" in all_rooms_txt) and ("Alpha" in all_rooms_txt) and ("Beta" in all_rooms_txt) and (not ("OfflineHidden" in all_rooms_txt)), "WorldsTab '所有' list should include all connected server rooms and exclude disconnected ones: " + all_rooms_txt):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	await menu._worlds_tab._select_server("srv-1")
	await process_frame
	var srv1_txt := _collect_label_text(menu._worlds_tab._rooms_box)
	if not _assert_true(("Lobby" in srv1_txt) and (not ("Lounge" in srv1_txt)), "Filtering by srv-1 should only show Alpha rooms: " + srv1_txt):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	await menu._worlds_tab._select_server("srv-2")
	await process_frame
	var srv2_txt := _collect_label_text(menu._worlds_tab._rooms_box)
	if not _assert_true(("Lounge" in srv2_txt) and (not ("Lobby" in srv2_txt)), "Filtering by srv-2 should only show Beta rooms: " + srv2_txt):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	menu._worlds_tab._all_filter_btn.pressed.emit()
	await process_frame
	var restored_all_txt := _collect_label_text(menu._worlds_tab._rooms_box)
	if not _assert_true(menu._worlds_tab._selected_server_id == "__all__" and ("Lobby" in restored_all_txt) and ("Lounge" in restored_all_txt), "Clicking '所有' filter button should restore unified connected room list: " + restored_all_txt):
		host.queue_free()
		if created_st: st.queue_free()
		return false

	# Verify WorldsTab & SettingsTab embedded server toggle symmetry + no "快速创建" + autoStart checkbox
	var worlds_btns := _collect_button_text(menu._worlds_tab)
	if not _assert_true(not ("快速创建" in worlds_btns), "WorldsTab should not contain 快速创建 button"):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	if not _assert_true(menu._worlds_tab._emb_toggle_btn.text == "启动本地服务器" and menu._settings_tab._emb_toggle_btn.text == "启动本地服务器", "WorldsTab and SettingsTab toggle buttons must match when stopped"):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	if not _assert_true(menu._settings_tab._emb_autostart_chk != null and not menu._settings_tab._emb_autostart_chk.button_pressed, "SettingsTab should expose autoStart checkbox"):
		host.queue_free()
		if created_st: st.queue_free()
		return false

	# Verify SettingsTab About section renders both Bilibili creators with loaded circular avatar textures & clickable avatar buttons
	menu.select_tab("settings")
	menu._settings_tab.select_section("about")
	await process_frame
	var about_sec: Control = menu._settings_tab._sections.get("about", null)
	var about_txt := _collect_label_text(about_sec) if about_sec != null else ""
	var about_avatar_btns := _count_named_buttons_with_cursor(about_sec, "BilibiliAvatarBtn", Control.CURSOR_POINTING_HAND)
	var about_loaded_tex := _count_loaded_textures(about_sec)
	if not _assert_true(
		("映像同好会" in about_txt)
		and ("https://space.bilibili.com/9565289" in about_txt)
		and ("青坂雪" in about_txt)
		and ("https://space.bilibili.com/443962" in about_txt)
		and about_txt.count("点击头像") == 1
		and about_avatar_btns == 2
		and about_loaded_tex >= 3,
		"SettingsTab About section missing Bilibili creators, repeated hint, or missing circular avatar textures/buttons: txt=%s btns=%d tex=%d" % [about_txt, about_avatar_btns, about_loaded_tex]
	):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	st.apply_embedded_status({
		"running": true,
		"port": 25545,
		"config": {
			"serverName": "LocalTest",
			"port": 25545.0,
			"autoStart": true,
		},
	})
	await process_frame
	if not _assert_true(menu._worlds_tab._emb_toggle_btn.text == "停止本地服务器" and menu._settings_tab._emb_toggle_btn.text == "停止本地服务器" and menu._settings_tab._emb_autostart_chk.button_pressed, "WorldsTab and SettingsTab should sync toggle text and autoStart"):
		host.queue_free()
		if created_st: st.queue_free()
		return false

	# Verify room card "编辑" visibility: shown iff (isAdmin or isEmbedded) and worldType != 2
	if not _assert_true(_room_card_has_edit_button(menu._worlds_tab._rooms_box, "#0 · Lobby") == 1, "Admin non-USD Lobby should render 编辑 button"):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	if not _assert_true(_room_card_has_edit_button(menu._worlds_tab._rooms_box, "UsdGallery") == 0, "USD room UsdGallery MUST NOT render 编辑 button even when admin"):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	if not _assert_true(_room_card_has_edit_button(menu._worlds_tab._rooms_box, "Lounge") == 0, "Non-admin remote server room Lounge MUST NOT render 编辑 button"):
		host.queue_free()
		if created_st: st.queue_free()
		return false

	# Verify remote admin edit dialog locks server, disables USD worldType, hides USD card & persistent checkbox, and hides delete on Lobby #0
	await menu._worlds_tab._open_edit_room_dialog("srv-1", 0)
	var edit_usd_idx: int = menu._worlds_tab._room_world_opt.get_item_index(2)
	if not _assert_true(
		menu._worlds_tab._editing_server_id == "srv-1"
		and menu._worlds_tab._editing_room_id == 0
		and menu._worlds_tab._room_server_opt.disabled
		and edit_usd_idx >= 0 and menu._worlds_tab._room_world_opt.is_item_disabled(edit_usd_idx)
		and (not menu._worlds_tab._room_usd_card.visible)
		and (not menu._worlds_tab._room_persistent_chk.visible)
		and (not menu._worlds_tab._room_delete_btn.visible),
		"Remote admin edit dialog state invalid for srv-1 Lobby #0"
	):
		menu._worlds_tab._room_dlg.hide()
		host.queue_free()
		if created_st: st.queue_free()
		return false
	menu._worlds_tab._room_dlg.hide()
	menu._worlds_tab._reset_room_edit_state()

	# Verify USD room cannot open edit dialog
	await menu._worlds_tab._open_edit_room_dialog("srv-1", 3)
	if not _assert_true(menu._worlds_tab._editing_room_id == -1, "USD room #3 must refuse entering edit mode"):
		host.queue_free()
		if created_st: st.queue_free()
		return false

	# Verify Create Room dialog locks USD world option on remote servers
	menu._worlds_tab._open_create_room_dialog()
	menu._worlds_tab._room_dlg.hide()
	for i in range(menu._worlds_tab._room_server_opt.item_count):
		if str(menu._worlds_tab._room_server_opt.get_item_metadata(i)) == "srv-1":
			menu._worlds_tab._room_server_opt.select(i)
			break
	menu._worlds_tab._sync_create_room_form_state()
	var usd_opt_idx: int = menu._worlds_tab._room_world_opt.get_item_index(2)
	if not _assert_true(usd_opt_idx >= 0 and menu._worlds_tab._room_world_opt.is_item_disabled(usd_opt_idx), "USD world option must be disabled when remote server is selected"):
		host.queue_free()
		if created_st: st.queue_free()
		return false

	# Verify live server_rooms_updated removes deleted / 60s-reaped rooms immediately (no ghost rooms)
	st.apply_server_rooms("srv-2", [])
	await process_frame
	var after_reap_txt := _collect_label_text(menu._worlds_tab._rooms_box)
	if not _assert_true((st.server_rooms_by_id.get("srv-2", []) as Array).is_empty() and not ("Lounge" in after_reap_txt), "Deleted/reaped room Lounge should disappear immediately without manual refresh: " + after_reap_txt):
		host.queue_free()
		if created_st: st.queue_free()
		return false

	# Verify isBuiltInDemo rooms never expose delete in WorldsTab (neither on room card nor inside edit dialog)
	st.apply_server_connections({
		"activeRoomServerId": "",
		"connections": [
			{
				"id": "__embedded__",
				"name": "本地服务器",
				"addr": "127.0.0.1:25545",
				"state": "connected",
				"isEmbedded": true,
				"isAdmin": true,
				"inRoom": false,
				"rooms": [
					{"roomId": 0, "name": "Lobby", "worldType": 0},
					{"roomId": 1, "name": "春季教室 (演示)", "worldType": 2, "isBuiltInDemo": true},
					{"roomId": 2, "name": "UserCustomUsd", "worldType": 2, "isBuiltInDemo": false},
					{"roomId": 3, "name": "ProtectedDemoScene", "worldType": 0, "isBuiltInDemo": true},
				],
			},
		],
	})
	await process_frame
	if not _assert_true(
		_room_card_has_button(menu._worlds_tab._rooms_box, "春季教室 (演示)", "编辑") == 0
		and _room_card_has_button(menu._worlds_tab._rooms_box, "春季教室 (演示)", "删除") == 0
		and _room_card_has_button(menu._worlds_tab._rooms_box, "UserCustomUsd", "编辑") == 0
		and _room_card_has_button(menu._worlds_tab._rooms_box, "UserCustomUsd", "删除") == 1,
		"Built-in demo world card must never expose 编辑 or 删除, while user custom local USD card exposes 删除"
	):
		host.queue_free()
		if created_st: st.queue_free()
		return false
	await menu._worlds_tab._open_edit_room_dialog("__embedded__", 3)
	if not _assert_true(menu._worlds_tab._editing_room_id == 3 and (not menu._worlds_tab._room_delete_btn.visible), "isBuiltInDemo room must hide _room_delete_btn in edit dialog"):
		menu._worlds_tab._room_dlg.hide()
		host.queue_free()
		if created_st: st.queue_free()
		return false
	menu._worlds_tab._room_dlg.hide()
	menu._worlds_tab._reset_room_edit_state()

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


func _collect_button_text(node: Node) -> Array[String]:
	var acc: Array[String] = []
	if node is Button:
		acc.append((node as Button).text)
	for ch in node.get_children():
		acc.append_array(_collect_button_text(ch))
	return acc


func _count_named_buttons_with_cursor(node: Node, target_name: String, cursor: Control.CursorShape) -> int:
	if node == null:
		return 0
	var cnt := 0
	if node is Button and str(node.name).begins_with(target_name) and (node as Control).mouse_default_cursor_shape == cursor:
		cnt += 1
	for ch in node.get_children():
		cnt += _count_named_buttons_with_cursor(ch, target_name, cursor)
	return cnt


func _count_loaded_textures(node: Node) -> int:
	if node == null:
		return 0
	var cnt := 0
	if node is TextureRect and (node as TextureRect).texture != null:
		cnt += 1
	for ch in node.get_children():
		cnt += _count_loaded_textures(ch)
	return cnt


func _room_card_has_button(rooms_box: Node, title_substr: String, btn_text: String) -> int:
	if rooms_box == null:
		return -1
	for card in rooms_box.get_children():
		var txt := _collect_label_text(card)
		if title_substr in txt:
			var btns := _collect_button_text(card)
			return 1 if (btn_text in btns) else 0
	return -1


func _room_card_has_edit_button(rooms_box: Node, title_substr: String) -> int:
	return _room_card_has_button(rooms_box, title_substr, "编辑")


func _has_room_id_in_state(st: Node, sid: String, rid: int) -> bool:
	var arr: Variant = st.server_rooms_by_id.get(sid, [])
	if typeof(arr) != TYPE_ARRAY:
		return false
	for r_var in (arr as Array):
		if typeof(r_var) == TYPE_DICTIONARY and int((r_var as Dictionary).get("roomId", -1)) == rid:
			return true
	return false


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

	# Save embedded config with autoStart=true on isolated port 26588, then start using float-valued config dict + WorldsTab toggle
	var cfg_resp: Dictionary = await _bridge_client.save_embedded_server_config({
		"serverName": "GodotMenuTestSrv",
		"port": 26588,
		"enableLanDiscovery": false,
		"autoStart": true,
		"avatarCacheTtlDays": 1,
	})
	if not _assert_true(bool(cfg_resp.get("ok", false)) and bool((st.embedded_status.get("config", {}) as Dictionary).get("autoStart", false)), "save_embedded_server_config autoStart failed: " + str(cfg_resp)):
		main_node.queue_free()
		return false

	# Start embedded server via WorldsTab toggle (uses empty body -> saved config)
	await main_node._main_menu._worlds_tab._on_toggle_embedded_pressed()
	await process_frame
	if not _assert_true(bool(st.embedded_status.get("running", false)) and main_node._main_menu._worlds_tab._emb_toggle_btn.text == "停止本地服务器" and main_node._main_menu._settings_tab._emb_toggle_btn.text == "停止本地服务器", "WorldsTab toggle failed to start embedded server"):
		main_node.queue_free()
		return false

	# Stop and test start_embedded_server with raw float-valued Dictionary from embedded_status.config (invalid body regression guard)
	await _bridge_client.stop_embedded_server()
	var float_cfg: Dictionary = (st.embedded_status.get("config", {}) as Dictionary).duplicate(true)
	var emb_resp: Dictionary = await _bridge_client.start_embedded_server(float_cfg)
	if not _assert_true(bool(emb_resp.get("ok", false)), "start embedded server with float config dict failed: " + str(emb_resp)):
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

	# Verify USD room creation succeeds on __embedded__ and is rejected on non-embedded server ID
	var tmp_glb_abs := ProjectSettings.globalize_path("user://test_create_local_usd.glb")
	var tmp_usdz_abs := ProjectSettings.globalize_path("user://test_create_demo_usd.usdz")
	var gf := FileAccess.open(tmp_glb_abs, FileAccess.WRITE)
	if gf != null:
		gf.store_string("glTF-dummy-local-world")
		gf.close()
	var uf := FileAccess.open(tmp_usdz_abs, FileAccess.WRITE)
	if uf != null:
		uf.store_string("PK-dummy-demo-usdz")
		uf.close()
	var usd_local_resp: Dictionary = await _bridge_client.create_server_room("__embedded__", {
		"name": "LocalUsdShowcase",
		"maxPlayers": 8,
		"worldType": 2,
		"glbPath": tmp_glb_abs,
		"worldRotationDeg": [-90.0, 180.0, 0.0],
	})
	var usd_remote_resp: Dictionary = await _bridge_client.create_server_room("remote-nonexistent", {
		"name": "BlockedRemoteUsd",
		"worldType": 2,
		"glbPath": tmp_glb_abs,
	})
	# Also register built-in demo world ("春季教室 (演示)") on __embedded__ to verify isBuiltInDemo delete protection E2E
	var demo_reg_resp: Dictionary = await _bridge_client.register_embedded_demo_world(
		"春季教室 (演示)",
		tmp_usdz_abs,
		tmp_glb_abs,
		""
	)
	DirAccess.remove_absolute(tmp_glb_abs)
	DirAccess.remove_absolute(tmp_usdz_abs)
	if not _assert_true(bool(usd_local_resp.get("ok", false)), "Local __embedded__ USD room creation failed: " + str(usd_local_resp)):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	if not _assert_true(bool(demo_reg_resp.get("ok", false)), "register_embedded_demo_world failed: " + str(demo_reg_resp)):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	if not _assert_true(not bool(usd_remote_resp.get("ok", false)), "Remote server USD room creation must be rejected"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Verify USD rooms do NOT render "编辑" and PUT /bridge/servers/__embedded__/rooms/{usd_rid} is rejected (!ok),
	# while non-USD rooms (Lobby #0 & CozyCafe) render "编辑", can be edited via WorldsTab, Lobby #0 cannot be deleted,
	# and custom non-USD room deletion immediately removes the room from AppState.server_rooms_by_id!
	var created_usd_room: Dictionary = ((usd_local_resp.get("data", {}) as Dictionary).get("room", {}))
	var usd_rid := int(created_usd_room.get("roomId", -1))
	var orig_glb_hash := str(created_usd_room.get("worldGlbHash", ""))
	if not _assert_true(usd_rid > 0 and not orig_glb_hash.is_empty(), "Expected valid usd_rid and worldGlbHash: " + str(created_usd_room)):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	var remote_detail_resp: Dictionary = await _bridge_client.get_server_room("remote-nonexistent", 0)
	if not _assert_true(not bool(remote_detail_resp.get("ok", false)), "Nonexistent remote room detail read must be rejected"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	await _bridge_client.get_connections()
	await _bridge_client.get_server_rooms("__embedded__")
	await process_frame
	var wtab := main_node._main_menu._worlds_tab
	wtab._render_all()
	await process_frame

	var emb_is_admin := false
	for c_var in st.server_connections:
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == "__embedded__":
			emb_is_admin = bool((c_var as Dictionary).get("isAdmin", false))
	if not _assert_true(emb_is_admin, "__embedded__ connection should expose isAdmin=true"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	if not _assert_true(
		_room_card_has_edit_button(wtab._rooms_box, "#0 ·") == 1
		and _room_card_has_edit_button(wtab._rooms_box, "CozyCafe") == 1
		and _room_card_has_edit_button(wtab._rooms_box, "LocalUsdShowcase") == 0
		and _room_card_has_button(wtab._rooms_box, "LocalUsdShowcase", "删除") == 1
		and _room_card_has_button(wtab._rooms_box, "春季教室 (演示)", "编辑") == 0
		and _room_card_has_button(wtab._rooms_box, "春季教室 (演示)", "删除") == 0,
		"WorldsTab must show 编辑 on Lobby #0 & CozyCafe, show 删除 only on user custom local USD, and show neither 编辑 nor 删除 on built-in demo world 春季教室 (演示)"
	):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Built-in demo world must expose isBuiltInDemo=true and reject DELETE /bridge/servers/__embedded__/rooms/{demo_rid}
	var demo_rid := -1
	var demo_flag := false
	for rm_var in (st.server_rooms_by_id.get("__embedded__", []) as Array):
		if typeof(rm_var) == TYPE_DICTIONARY and str((rm_var as Dictionary).get("name", "")) == "春季教室 (演示)":
			demo_rid = int((rm_var as Dictionary).get("roomId", -1))
			demo_flag = bool((rm_var as Dictionary).get("isBuiltInDemo", false))
			break
	if not _assert_true(demo_rid > 0 and demo_flag, "Expected registered demo room 春季教室 (演示) with isBuiltInDemo=true, got rid=%d flag=%s" % [demo_rid, str(demo_flag)]):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	var demo_del_resp: Dictionary = await _bridge_client.delete_server_room("__embedded__", demo_rid)
	if not _assert_true((not bool(demo_del_resp.get("ok", false))) and _has_room_id_in_state(st, "__embedded__", demo_rid), "Deleting built-in demo world must be rejected (!ok): " + str(demo_del_resp)):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# USD room edit must be rejected by both UI and PUT /bridge/servers/__embedded__/rooms/{usd_rid}
	await wtab._open_edit_room_dialog("__embedded__", usd_rid)
	if not _assert_true(wtab._editing_room_id == -1, "WorldsTab must refuse opening edit dialog for USD room"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	var usd_edit_put1: Dictionary = await _bridge_client.update_server_room("__embedded__", usd_rid, {
		"name": "RejectedUsdEdit",
		"maxPlayers": 5,
		"layoutType": 0,
		"roundRadius": 1.125,
		"worldType": 2,
	})
	var usd_edit_put2: Dictionary = await _bridge_client.update_server_room("__embedded__", usd_rid, {
		"name": "RejectedUsdSwitch",
		"maxPlayers": 5,
		"layoutType": 0,
		"roundRadius": 1.125,
		"worldType": 0,
	})
	if not _assert_true((not bool(usd_edit_put1.get("ok", false))) and (not bool(usd_edit_put2.get("ok", false))), "PUT on USD room must be rejected (!ok): " + str(usd_edit_put1) + " / " + str(usd_edit_put2)):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Non-USD CozyCafe live edit via WorldsTab edit dialog
	await wtab._open_edit_room_dialog("__embedded__", cafe_rid)
	var cafe_usd_idx: int = wtab._room_world_opt.get_item_index(2)
	if not _assert_true(
		wtab._editing_server_id == "__embedded__"
		and wtab._editing_room_id == cafe_rid
		and wtab._room_name_edit.text == "CozyCafe"
		and wtab._room_delete_btn.visible
		and cafe_usd_idx >= 0 and wtab._room_world_opt.is_item_disabled(cafe_usd_idx)
		and (not wtab._room_usd_card.visible)
		and (not wtab._room_persistent_chk.visible),
		"Edit dialog failed to populate CozyCafe non-USD edit state"
	):
		wtab._room_dlg.hide()
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	wtab._room_name_edit.text = "CozyCafeEdited"
	wtab._room_max_spin.value = 5
	wtab._room_layout_opt.select(wtab._room_layout_opt.get_item_index(1))
	wtab._room_auto_join_chk.button_pressed = false
	wtab._room_dlg.hide()
	await wtab._on_create_room_confirmed()

	var after_edit_resp: Dictionary = await _bridge_client.get_server_room("__embedded__", cafe_rid)
	var after_data: Variant = after_edit_resp.get("data", {})
	var after_snap: Dictionary = {}
	if bool(after_edit_resp.get("ok", false)) and typeof(after_data) == TYPE_DICTIONARY:
		var ad: Dictionary = after_data
		after_snap = ad.get("room", ad) if typeof(ad.get("room", ad)) == TYPE_DICTIONARY else {}
	if not _assert_true(
		str(after_snap.get("name", "")) == "CozyCafeEdited"
		and int(after_snap.get("maxPlayers", 0)) == 5
		and int(after_snap.get("layoutType", -1)) == 1,
		"CozyCafe edit failed to update name/maxPlayers/layoutType: " + str(after_snap)
	):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Switching existing non-USD room to USD worldType=2 via PUT must also be rejected
	var switch_to_usd_resp: Dictionary = await _bridge_client.update_server_room("__embedded__", cafe_rid, {
		"name": "CozyCafeEdited",
		"maxPlayers": 5,
		"layoutType": 1,
		"roundRadius": 1.125,
		"worldType": 2,
	})
	if not _assert_true(not bool(switch_to_usd_resp.get("ok", false)), "Switching non-USD room to USD worldType=2 must be rejected"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Deleting Lobby #0 must be rejected
	var lobby_del_resp: Dictionary = await _bridge_client.delete_server_room("__embedded__", 0)
	if not _assert_true(not bool(lobby_del_resp.get("ok", false)), "Deleting Lobby #0 must be rejected"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Create and delete a custom non-USD room -> must immediately disappear from AppState.server_rooms_by_id & WorldsTab
	var temp_cr_resp: Dictionary = await _bridge_client.create_server_room("__embedded__", {
		"name": "TempDeleteRoom",
		"maxPlayers": 4,
		"layoutType": 0,
		"worldType": 0,
	})
	var temp_rid := int((((temp_cr_resp.get("data", {}) as Dictionary).get("room", {})) as Dictionary).get("roomId", -1))
	if not _assert_true(bool(temp_cr_resp.get("ok", false)) and temp_rid > 0 and _has_room_id_in_state(st, "__embedded__", temp_rid), "Failed to create TempDeleteRoom: " + str(temp_cr_resp)):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	await wtab._open_edit_room_dialog("__embedded__", temp_rid)
	await wtab._on_delete_room_confirmed()
	await process_frame
	if not _assert_true(
		(not _has_room_id_in_state(st, "__embedded__", temp_rid))
		and (not ("TempDeleteRoom" in _collect_label_text(wtab._rooms_box))),
		"Custom non-USD room deletion must immediately remove room from AppState.server_rooms_by_id and WorldsTab"
	):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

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
	if not _assert_true(main_node._in_world_hud.get("_hint_panel") == null, "InWorldHud bottom _hint_panel should be removed"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	if not _assert_true(wc.local_player._mouse_captured, "Entering room should auto-capture camera look mouse"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Verify SettingsTab mic device list populated (MainMenu.bind_world fix)
	var mic_opt: OptionButton = main_node._main_menu._settings_tab._mic_device_opt
	if not _assert_true(mic_opt != null and mic_opt.item_count >= 1 and mic_opt.selected >= 0, "SettingsTab mic device OptionButton should not be empty"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Verify pressing V toggles mic in-world & updates top-right HUD reminder + SettingsTab sync
	wc.local_player.ptt_changed.emit(true)
	await process_frame
	if not _assert_true(wc.voice_engine.mic_active and main_node._in_world_hud._mic_lbl.text.contains("已开启") and main_node._main_menu._settings_tab._mic_toggle_btn.text == "关闭麦克风", "Pressing V should turn mic ON and show top-right reminder, got: " + main_node._in_world_hud._mic_lbl.text):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	wc.local_player.ptt_changed.emit(true)
	await process_frame
	if not _assert_true((not wc.voice_engine.mic_active) and main_node._in_world_hud._mic_lbl.text.contains("已关闭") and main_node._main_menu._settings_tab._mic_toggle_btn.text == "开启麦克风", "Second V press should turn mic OFF and show top-right reminder, got: " + main_node._in_world_hud._mic_lbl.text):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# Toggle MainMenu in-world (ESC behavior) -> release mouse on open, auto-recapture on close
	main_node._toggle_in_world_menu()
	await process_frame
	if not _assert_true(main_node._main_menu.is_menu_open() and main_node._in_world_hud.is_input_blocking() and (not wc.local_player._mouse_captured), "ESC toggle should open MainMenu, block movement, and release mouse"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	main_node._toggle_in_world_menu()
	await process_frame
	if not _assert_true((not main_node._main_menu.is_menu_open()) and wc.local_player._mouse_captured, "Closing MainMenu via ESC should auto-restore camera look capture"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# E-key InWorldQuickPanel: open on right, tabs switch, per-peer mute, close restores mouse, MainMenu mutex
	main_node._toggle_quick_panel()
	await process_frame
	if not _assert_true(main_node._quick_panel.is_panel_open() and (not main_node._quick_panel._chat_bar.visible) and (not wc.local_player._mouse_captured) and main_node._in_world_hud.is_input_blocking() and (not main_node._in_world_hud._tr_box.visible), "E toggle should open QuickPanel (desktop _chat_bar hidden), release mouse, block input, and hide top-right bar"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	for pair in [["world", "世界"], ["voice", "语音"], ["animation", "动画"]]:
		var tid := str(pair[0])
		main_node._quick_panel.select_tab(tid)
		await process_frame
		if not _assert_true(main_node._quick_panel._tabs_map[tid].visible and main_node._quick_panel._tab_buttons[tid].text == str(pair[1]), "QuickPanel tab %s (%s) should be visible" % [tid, str(pair[1])]):
			await _bridge_client.stop_embedded_server()
			main_node.queue_free()
			return false
	if not _assert_true(wc.voice_engine.toggle_peer_muted(99) and wc.voice_engine.is_peer_muted(99), "VoiceEngine per-peer mute toggle ON failed"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	if not _assert_true((not wc.voice_engine.toggle_peer_muted(99)) and (not wc.voice_engine.is_peer_muted(99)), "VoiceEngine per-peer mute toggle OFF failed"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	main_node._toggle_quick_panel()
	await process_frame
	if not _assert_true((not main_node._quick_panel.is_panel_open()) and wc.local_player._mouse_captured and main_node._in_world_hud._tr_box.visible, "Closing QuickPanel should auto-restore camera look capture and show top-right HUD"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false

	# T-key HUD compose bar: auto-hidden by default, opens on compose, closes & restores mouse capture
	if not _assert_true(not main_node._in_world_hud._chat_input_row.visible, "HUD _chat_input_row should be hidden by default in-world"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	main_node._in_world_hud._open_chat_compose()
	await process_frame
	if not _assert_true(main_node._in_world_hud._chat_input_row.visible and main_node._in_world_hud.is_input_blocking() and (not wc.local_player._mouse_captured), "Opening HUD chat compose should show input row and release mouse"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	main_node._in_world_hud._close_chat_compose(true)
	await process_frame
	if not _assert_true((not main_node._in_world_hud._chat_input_row.visible) and (not main_node._in_world_hud.is_input_blocking()) and wc.local_player._mouse_captured, "Closing HUD chat compose should hide input row and restore mouse capture"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	# Mutual exclusion with MainMenu
	main_node._toggle_quick_panel()
	await process_frame
	main_node._quick_panel.open_main_menu_requested.emit("")
	await process_frame
	if not _assert_true(main_node._main_menu.is_menu_open() and (not main_node._quick_panel.is_panel_open()) and (not wc.local_player._mouse_captured), "Opening MainMenu from QuickPanel should close QuickPanel and keep mouse released"):
		await _bridge_client.stop_embedded_server()
		main_node.queue_free()
		return false
	main_node._toggle_in_world_menu()
	await process_frame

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
	await process_frame

	# Restart sidecar with the same cfg_path (autoStart=true, port 26588) and verify auto-start works
	_bridge_client.stop_sidecar()
	var restart_res: Dictionary = _bridge_client.start_sidecar({
		"config_path": cfg_path,
		"bot_config_path": bot_cfg_path,
		"edition": "desktop",
	})
	if not _assert_true(bool(restart_res.get("ok", false)), "sidecar restart failed: " + str(restart_res)):
		return false
	var status_after_boot: Dictionary = await _bridge_client.get_embedded_server_status()
	if not _assert_true(bool(status_after_boot.get("ok", false)) and bool((status_after_boot.get("data", {}) as Dictionary).get("running", false)) and int((status_after_boot.get("data", {}) as Dictionary).get("port", 0)) == 26588, "Embedded server should auto-start on sidecar boot when autoStart=true: " + str(status_after_boot)):
		await _bridge_client.stop_embedded_server()
		return false
	await _bridge_client.stop_embedded_server()
	return true
