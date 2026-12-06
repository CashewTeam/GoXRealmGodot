extends SceneTree

const AppStateScript = preload("res://src/autoload/AppState.gd")
const OverheadHud3DScript = preload("res://src/world/OverheadHud3D.gd")
const VoiceEngineScript = preload("res://src/audio/VoiceEngine.gd")
const VrmAvatarControllerScript = preload("res://src/avatar/VrmAvatarController.gd")
const MainMenuScript = preload("res://src/ui/menu/MainMenu.gd")
const InWorldHudScript = preload("res://src/ui/hud/InWorldHud.gd")
const InWorldQuickPanelScript = preload("res://src/ui/hud/InWorldQuickPanel.gd")
const UiTheme = preload("res://src/ui/UiTheme.gd")
const VrmLoaderScript = preload("res://src/avatar/VrmLoader.gd")
const WorldControllerScript = preload("res://src/world/WorldController.gd")
const SeatingMathScript = preload("res://src/world/SeatingMath.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _assert_near(a: float, b: float, eps: float, msg: String) -> bool:
	if absf(a - b) > eps:
		_fail("%s (got=%f expected=%f)" % [msg, a, b])
		return false
	return true


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	if not _test_app_state_protocol_schemas():
		return
	if not _test_overhead_hud_bubbles():
		return
	if not _test_voice_and_lip_debug():
		return
	if not _test_stickman_vmc_parity():
		return
	if not _test_floor_seat_pad_orientation():
		return
	if not _test_hidpi_scaling():
		return
	if not await _test_ui_layout_1280x800():
		return
	print("ALL Protocol & HUD Parity TESTS PASSED")
	quit(0)


func _test_app_state_protocol_schemas() -> bool:
	var st := AppStateScript.new()
	root.add_child(st)

	# 1. ClientProfileStore top-level cameraMode & profile.avatarModelId
	st.apply_profile_store({
		"activeUuid": "u1",
		"cameraMode": "first",
		"profiles": [
			{"uuid": "u1", "name": "Alice", "avatarModelId": "m2"},
		],
		"models": [
			{"id": "m1", "alias": "M1"},
			{"id": "m2", "alias": "M2", "plainHash": "abc"},
		],
	})
	if not _assert_true(st.camera_mode == "first", "top-level cameraMode mismatch"):
		st.free()
		return false
	if not _assert_true(st.get_selected_model_id() == "m2", "active profile avatarModelId mismatch"):
		st.free()
		return false
	if not _assert_true(str(st.get_selected_model().get("alias", "")) == "M2", "get_selected_model mismatch"):
		st.free()
		return false

	# 2. Nested WelcomeData.room + spawnTransform
	st.apply_welcome({
		"playerId": 5,
		"uuid": "u1",
		"isAdmin": true,
		"seatIndex": 3,
		"spawnTransform": {"pos": [1.0, 0.0, 2.0], "rot": [0.0, 0.0, 0.0, 1.0]},
		"room": {
			"roomId": 2,
			"name": "XR Lab",
			"layoutType": 1,
			"roundRadius": 2.25,
			"worldType": 1,
			"maxPlayers": 16,
			"worldOwnerPlayerId": 5,
			"worldOwnerName": "Alice",
		},
		"players": [
			{"playerId": 5, "name": "Alice", "isAdmin": true, "seatIndex": 3, "clientType": 2},
		],
	}, "127.0.0.1:25545")
	if not _assert_true(st.room_id == 2 and st.room_name == "XR Lab", "nested room id/name mismatch"):
		st.free()
		return false
	if not _assert_true(st.room_world_type == AppStateScript.WORLD_TYPE_XR, "worldType int mismatch"):
		st.free()
		return false
	if not _assert_true(st.room_max_players == 16 and st.room_layout_type == 1, "maxPlayers/layoutType mismatch"):
		st.free()
		return false
	if not _assert_near(st.room_round_radius, 2.25, 1e-4, "roundRadius"):
		st.free()
		return false
	if not _assert_true(not st.local_spawn_transform.is_empty(), "spawnTransform should parse"):
		st.free()
		return false

	# 3. RoomLayoutUpdatedData with seats[]
	st.on_ws_room_layout_updated({
		"roomId": 2,
		"layoutType": 0,
		"roundRadius": 1.8,
		"seats": [
			{"playerId": 5, "seatIndex": 2, "transform": {"pos": [1.8, 0.0, 0.0], "rot": [0.0, -0.7071, 0.0, 0.7071]}},
		],
	})
	if not _assert_true(st.room_layout_type == 0 and st.local_seat_index == 2, "layout update seat sync mismatch"):
		st.free()
		return false

	# 4. RoomWorldUpdatedData integer worldType
	st.on_ws_room_world_updated({
		"roomId": 2,
		"worldType": 0,
		"worldOwnerPlayerId": 0,
		"worldOwnerName": "",
	})
	if not _assert_true(st.room_world_type == AppStateScript.WORLD_TYPE_DEFAULT, "world update reset mismatch"):
		st.free()
		return false

	# 5. Solo WelcomeData where players[] is empty (real Go server omits self)
	st.local_name = "SoloHost"
	st.local_client_type = 2
	st.apply_welcome({
		"playerId": 1,
		"uuid": "u-solo",
		"isAdmin": true,
		"seatIndex": 1,
		"room": {"roomId": 0, "name": "Public Lobby", "layoutType": 0, "roundRadius": 1.125, "worldType": 0, "maxPlayers": 7},
		"players": [],
	}, "127.0.0.1:25545")
	if not _assert_true(st.players.size() == 1 and st.players.has(1), "solo welcome must keep local player in AppState.players"):
		st.free()
		return false

	st.free()
	return true


func _test_overhead_hud_bubbles() -> bool:
	var hud := OverheadHud3DScript.new("Alice", 1.8)
	root.add_child(hud)
	hud.show_chat_bubble("你好 World!")
	hud.set_thinking(true, "思考中", 5000)

	# Generate tiny valid 4x4 RGBA PNG in memory -> base64 -> photo bubble
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.6, 0.9, 1.0))
	var png_b64 := Marshalls.raw_to_base64(img.save_png_to_buffer())
	var ok := hud.show_photo_bubble(png_b64, "image/png", "Alice", 5000)
	if not _assert_true(ok, "show_photo_bubble failed on PNG buffer"):
		hud.free()
		return false

	hud.set_thinking(false)
	hud.set_nametag_visible(false)
	hud.free()
	return true


func _test_voice_and_lip_debug() -> bool:
	var ve := VoiceEngineScript.new()
	root.add_child(ve)
	var devs := ve.get_input_devices()
	if not _assert_true(devs.size() >= 1, "get_input_devices should return at least Default"):
		ve.free()
		return false
	ve.set_input_device("Default")

	var ctrl := VrmAvatarControllerScript.new(true)
	root.add_child(ctrl)
	ctrl.lip_gain = 10.0
	ctrl.lip_sync_enabled = true
	ctrl.set_voice_rms(0.05)
	var dbg := ctrl.get_lip_debug_state()
	if not _assert_near(float(dbg["raw_rms"]), 0.05, 1e-4, "lip raw_rms"):
		ctrl.free()
		ve.free()
		return false
	if not _assert_true(float(dbg["target_lip"]) > 0.3, "expected target_lip > 0.3 with gain 10"):
		ctrl.free()
		ve.free()
		return false

	ctrl.free()
	ve.free()
	return true


func _assert_no_overlap(rects: Array, names: Array) -> bool:
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			var ra: Rect2 = rects[i]
			var rb: Rect2 = rects[j]
			if ra.intersects(rb):
				_fail("UI panels overlap: %s (%s) vs %s (%s)" % [names[i], str(ra), names[j], str(rb)])
				return false
	return true


func _assert_inside_viewport(r: Rect2, vp: Rect2, label: String) -> bool:
	if not vp.encloses(r):
		_fail("Panel %s out of 1280x800 bounds: %s" % [label, str(r)])
		return false
	return true


func _test_ui_layout_1280x800() -> bool:
	var vp_rect := Rect2(Vector2.ZERO, Vector2(1280, 800))
	var host := Control.new()
	host.position = Vector2.ZERO
	host.size = Vector2(1280, 800)
	host.theme = UiTheme.build_dark_theme()
	root.add_child(host)

	var menu := MainMenuScript.new()
	host.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var hud := InWorldHudScript.new()
	host.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var quick := InWorldQuickPanelScript.new()
	quick.visible = false
	host.add_child(quick)
	quick.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	await process_frame
	await process_frame

	if not _assert_true(menu.size == Vector2(1280, 800), "MainMenu size=%s expected (1280, 800)" % str(menu.size)):
		host.queue_free()
		return false
	if not _assert_true(hud.size == Vector2(1280, 800), "InWorldHud size=%s expected (1280, 800)" % str(hud.size)):
		host.queue_free()
		return false

	# Check lightweight HUD layout (top-left stats, top-right mic pill, bottom-left chat; bottom hint removed)
	if not _assert_true(hud.get("_hint_panel") == null, "InWorldHud bottom _hint_panel should be removed"):
		host.queue_free()
		return false
	var r_tl: Rect2 = hud._tl_box.get_rect()
	var r_tr: Rect2 = hud._tr_box.get_rect()
	var r_mic: Rect2 = hud._mic_panel.get_global_rect()
	var r_chat: Rect2 = hud._chat_box.get_rect()
	for pair in [[r_tl, "tl_box"], [r_mic, "mic_panel"], [r_chat, "chat_box"]]:
		if not _assert_inside_viewport(pair[0], vp_rect, pair[1]):
			host.queue_free()
			return false
	if not _assert_true(r_mic.position.x > 800.0 and r_mic.position.y < 60.0, "mic pill should be top-right, got %s" % str(r_mic)):
		host.queue_free()
		return false
	if not _assert_no_overlap([r_tl, r_tr, r_chat], ["tl_box", "tr_box", "chat_box"]):
		host.queue_free()
		return false

	# Check solo welcome populates Tab player list and menu WorldTab seats
	var st: Node = root.get_node_or_null("AppState")
	var created_st := false
	if st == null:
		st = AppStateScript.new()
		st.name = "AppState"
		root.add_child(st)
		created_st = true
	st.local_name = "SoloUser"
	st.apply_welcome({
		"playerId": 1,
		"uuid": "u-solo",
		"isAdmin": true,
		"seatIndex": 1,
		"room": {
			"roomId": 0,
			"name": "Public Lobby",
			"layoutType": 0,
			"roundRadius": 1.125,
			"worldType": 0,
			"maxPlayers": 7,
		},
		"players": [],
	}, "127.0.0.1:25545")
	hud._refresh_all()
	menu._worlds_tab._render_all()
	quick.open_panel("room")
	await process_frame
	if not _assert_true(menu._worlds_tab.get("_active_room_card") == null, "WorldsTab should no longer own _active_room_card"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	if not _assert_true(menu._avatars_tab.get("_expr_box") == null, "AvatarsTab should no longer own _expr_box"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	if not _assert_true(hud._tab_players_list.item_count == 1, "solo tab list should show 1 player (local)"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	if not _assert_true(quick._seat_buttons.size() == 7, "seat grid count=%d expected 7" % quick._seat_buttons.size()):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	for b in quick._seat_buttons:
		if not _assert_true("自由" not in b.text, "seat button should not contain '自由', got: " + b.text):
			if created_st: st.queue_free()
			host.queue_free()
			return false
	if not _assert_true(quick._radius_box.visible, "radius box should be visible for layoutType=0"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	st.on_ws_room_layout_updated({"roomId": 0, "layoutType": 1, "roundRadius": 1.125})
	quick.refresh()
	if not _assert_true(not quick._radius_box.visible, "radius box should be hidden for layoutType=1"):
		if created_st: st.queue_free()
		host.queue_free()
		return false

	# Verify Desktop vs XR chat bar visibility + fading chat bubbles
	st.local_client_type = 2
	quick.refresh()
	if not _assert_true(quick._chat_bar != null and not quick._chat_bar.visible, "QuickPanel _chat_bar should be hidden in Desktop mode"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	if not _assert_true(hud._chat_input_row != null and not hud._chat_input_row.visible, "HUD _chat_input_row should be hidden by default in Desktop mode"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	hud.append_chat_message("Alice", "Hello bubble", false, 0)
	if not _assert_true(hud._chat_entries.size() >= 1, "append_chat_message should add a bubble entry"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	var last_entry: Dictionary = hud._chat_entries[hud._chat_entries.size() - 1]
	var last_bubble: Control = last_entry["node"]
	if not _assert_true(last_bubble.visible and is_equal_approx(last_bubble.modulate.a, 1.0), "Fresh chat bubble should be visible at alpha 1.0"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	var base_ms := int(last_entry["created_ms"])
	hud._update_chat_bubbles_fade(base_ms + hud.CHAT_HOLD_MS + int(hud.CHAT_FADE_MS / 2))
	if not _assert_true(last_bubble.visible and last_bubble.modulate.a > 0.1 and last_bubble.modulate.a < 0.9, "Mid-fade bubble should have partial alpha, got %s" % str(last_bubble.modulate.a)):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	hud._update_chat_bubbles_fade(base_ms + hud.CHAT_HOLD_MS + hud.CHAT_FADE_MS + 10)
	if not _assert_true(not last_bubble.visible, "Expired bubble should hide automatically"):
		if created_st: st.queue_free()
		host.queue_free()
		return false

	# Composing on HUD in Desktop mode reveals _chat_input_row and history bubbles
	quick.close_panel()
	hud.set_quick_panel_open(false)
	hud.set_menu_open(false)
	hud._open_chat_compose()
	if not _assert_true(hud._chat_input_row.visible and hud.is_input_blocking() and last_bubble.visible and is_equal_approx(last_bubble.modulate.a, 1.0), "Opening HUD chat compose should show input row, block input, and reveal history bubbles"):
		if created_st: st.queue_free()
		host.queue_free()
		return false
	hud._close_chat_compose(true)
	if not _assert_true((not hud._chat_input_row.visible) and (not hud.is_input_blocking()), "Closing HUD chat compose should hide input row and release blocking"):
		if created_st: st.queue_free()
		host.queue_free()
		return false

	# XR client mode shows QuickPanel _chat_bar and keeps HUD compose bar closed
	st.local_client_type = 1
	quick.refresh()
	hud._open_chat_compose()
	if not _assert_true(quick._chat_bar.visible and (not hud._chat_input_row.visible), "XR client mode should show QuickPanel _chat_bar and never open HUD _chat_input_row"):
		st.local_client_type = 2
		if created_st: st.queue_free()
		host.queue_free()
		return false
	st.local_client_type = 2
	quick.refresh()

	# Also verify dynamic window resizing across minimum (960x640) and large (1920x1080) viewports
	for target_sz in [Vector2(960, 640), Vector2(1920, 1080)]:
		var tvp := Rect2(Vector2.ZERO, target_sz)
		host.size = target_sz
		await process_frame
		await process_frame

		if not _assert_true(menu.size == target_sz and hud.size == target_sz, "UI failed to resize to %s (menu=%s hud=%s)" % [str(target_sz), str(menu.size), str(hud.size)]):
			if created_st: st.queue_free()
			host.queue_free()
			return false

		for tid in ["world", "voice", "animation"]:
			quick.open_panel(tid)
			await process_frame
			var dr: Rect2 = quick._deck_root.get_global_rect()
			if not _assert_inside_viewport(dr, tvp, "quick_panel_%s@%s" % [tid, str(target_sz)]):
				if created_st: st.queue_free()
				host.queue_free()
				return false
			if not _assert_true(dr.position.x > target_sz.x * 0.45, "InWorldQuickPanel should dock right leaving center clear at %s, got %s" % [str(target_sz), str(dr)]):
				if created_st: st.queue_free()
				host.queue_free()
				return false
		quick.close_panel()

		hud.set_menu_open(false)
		hud.set_quick_panel_open(false)
		await process_frame
		await process_frame
		var c_tl: Rect2 = hud._tl_box.get_rect()
		var c_mic: Rect2 = hud._mic_panel.get_global_rect()
		var c_chat: Rect2 = hud._chat_box.get_rect()
		for pair in [[c_tl, "tl_box@%s" % str(target_sz)], [c_mic, "mic@%s" % str(target_sz)], [c_chat, "chat@%s" % str(target_sz)]]:
			if not _assert_inside_viewport(pair[0], tvp, pair[1]):
				if created_st: st.queue_free()
				host.queue_free()
				return false
		if not _assert_no_overlap([c_tl, c_mic, c_chat], ["tl_box", "mic_panel", "chat_box"]):
			if created_st: st.queue_free()
			host.queue_free()
			return false

		hud.set_menu_open(true)
		if not _assert_true(hud.is_input_blocking(), "HUD should block input while menu is open"):
			if created_st: st.queue_free()
			host.queue_free()
			return false

	if created_st:
		st.queue_free()
	else:
		st.clear_session("")
	host.queue_free()
	return true


func _test_stickman_vmc_parity() -> bool:
	var local_ctrl := VrmAvatarControllerScript.new(true)
	root.add_child(local_ctrl)
	if not _assert_true(not local_ctrl.has_vrm(), "default stickman has_vrm() should be false"):
		local_ctrl.queue_free()
		return false
	if not _assert_true(local_ctrl.loaded_vrm != null and local_ctrl.loaded_vrm.skeleton != null, "stickman loaded_vrm skeleton missing"):
		local_ctrl.queue_free()
		return false
	if not _assert_true(local_ctrl.loaded_vrm.bone_indices.size() == 22, "stickman bone count=%d expected 22" % local_ctrl.loaded_vrm.bone_indices.size()):
		local_ctrl.queue_free()
		return false

	local_ctrl.update_local(0.12, {"move_speed": 4.0, "is_grounded": true, "posture": "stand"})
	var osc := local_ctrl.sample_vmc_bundle()
	if not _assert_true(osc.size() > 64, "default stickman must emit non-empty VMC bundle, got %d" % osc.size()):
		local_ctrl.queue_free()
		return false

	# First-person keeps head third-person-only while body stays visible unless crouching/hidden
	local_ctrl.set_camera_visibility(true, false)
	var found_head_3p := false
	var found_body_world := false
	for m in local_ctrl.loaded_vrm.mesh_instances:
		if not is_instance_valid(m):
			continue
		if bool(m.get_meta("third_person_only", false)):
			if m.layers == VrmLoaderScript.LAYER_THIRD_PERSON:
				found_head_3p = true
		elif m.layers == VrmLoaderScript.LAYER_WORLD:
			found_body_world = true
	if not _assert_true(found_head_3p and found_body_world, "stickman 1P visibility layers mismatch"):
		local_ctrl.queue_free()
		return false

	# Remote stickman driven by VMC packet
	var remote_ctrl := VrmAvatarControllerScript.new(false)
	root.add_child(remote_ctrl)
	remote_ctrl.apply_vmc_packet(osc)
	remote_ctrl.update_remote(0.15)
	var leg_idx := int(remote_ctrl.loaded_vrm.bone_indices["leftUpperLeg"])
	var leg_rot := remote_ctrl.loaded_vrm.skeleton.get_bone_pose_rotation(leg_idx)
	if not _assert_true(leg_rot.angle_to(Quaternion.IDENTITY) > 0.01, "remote stickman leftUpperLeg did not articulate from VMC"):
		local_ctrl.queue_free()
		remote_ctrl.queue_free()
		return false

	local_ctrl.queue_free()
	remote_ctrl.queue_free()
	return true


func _test_floor_seat_pad_orientation() -> bool:
	var wc := WorldControllerScript.new()
	root.add_child(wc)
	wc._build_seating_guides(0, 1.125, 7, 1, {2: "Bob"})

	var grp: Node3D = wc.seating_guides_group
	if not _assert_true(grp != null, "seating_guides_group should exist"):
		wc.queue_free()
		return false
	if not _assert_true(grp.get_node_or_null("ScreenLabel") != null, "ScreenLabel missing"):
		wc.queue_free()
		return false

	for seat_idx in [1, 2, 3]:
		var pad: Node3D = grp.get_node_or_null("SeatPad_%d" % seat_idx) as Node3D
		if not _assert_true(pad != null, "SeatPad_%d missing" % seat_idx):
			wc.queue_free()
			return false
		var expected_rot: Quaternion = SeatingMathScript.compute_seat_transform(0, seat_idx, 1.125)["rot"]
		if not _assert_true(absf(pad.quaternion.dot(expected_rot)) > 0.9999, "SeatPad_%d rotation mismatch" % seat_idx):
			wc.queue_free()
			return false
		var lbl: Label3D = pad.get_node_or_null("SeatLabel") as Label3D
		if not _assert_true(lbl != null and lbl.text == "#%d" % seat_idx, "SeatLabel #%d text mismatch" % seat_idx):
			wc.queue_free()
			return false
		if not _assert_near(lbl.rotation.x, -PI * 0.5, 1e-4, "SeatLabel flat rotation.x"):
			wc.queue_free()
			return false

	if not _assert_true(wc.sun_light != null and wc.sun_light.light_energy <= 1.0, "sun_light energy should be <= 1.0"):
		wc.queue_free()
		return false
	var world_env := wc.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if not _assert_true(world_env != null and world_env.environment != null, "WorldEnvironment missing"):
		wc.queue_free()
		return false
	var env := world_env.environment
	if not _assert_true(env.tonemap_mode == Environment.TONE_MAPPER_FILMIC, "expected TONE_MAPPER_FILMIC"):
		wc.queue_free()
		return false
	if not _assert_true(env.tonemap_white > 1.0 and env.ambient_light_energy <= 0.4, "expected balanced FILMIC tonemap_white and ambient_light_energy"):
		wc.queue_free()
		return false

	wc.queue_free()
	return true


func _test_hidpi_scaling() -> bool:
	# Windows DPI scaling (96 base DPI, screen_scale often 1.0 on Win)
	if not _assert_near(UiTheme.compute_hidpi_scale("Windows", 1.0, 96), 1.0, 1e-4, "Win 96dpi"):
		return false
	if not _assert_near(UiTheme.compute_hidpi_scale("Windows", 1.0, 120), 1.25, 1e-4, "Win 120dpi"):
		return false
	if not _assert_near(UiTheme.compute_hidpi_scale("Windows", 1.0, 144), 1.5, 1e-4, "Win 144dpi"):
		return false
	if not _assert_near(UiTheme.compute_hidpi_scale("Windows", 1.0, 192), 2.0, 1e-4, "Win 192dpi"):
		return false

	# macOS Retina backing scale (baseline 72 DPI)
	if not _assert_near(UiTheme.compute_hidpi_scale("macOS", 2.0, 144), 2.0, 1e-4, "macOS Retina 2x"):
		return false
	if not _assert_near(UiTheme.compute_hidpi_scale("macOS", 1.0, 72), 1.0, 1e-4, "macOS 1x"):
		return false

	# Initial window rect on Retina 2880x1800 -> 2560x1600 centered
	var mac_rect := UiTheme.compute_initial_window_rect(Vector2i(1280, 800), 2.0, Rect2i(0, 0, 2880, 1800))
	if not _assert_true(mac_rect.size == Vector2i(2560, 1600), "macOS Retina initial window size=%s" % str(mac_rect.size)):
		return false
	if not _assert_true(mac_rect.position == Vector2i(160, 100), "macOS Retina centered pos=%s" % str(mac_rect.position)):
		return false

	# Initial window rect at 1.5x Windows on 1920x1040 usable area clamps within screen edges
	var win_usable := Rect2i(0, 0, 1920, 1040)
	var win_rect := UiTheme.compute_initial_window_rect(Vector2i(1280, 800), 1.5, win_usable)
	if not _assert_true(win_usable.encloses(win_rect), "Win 1.5x initial rect must stay inside usable_rect: %s" % str(win_rect)):
		return false

	# Min window size scales and clamps safely on small laptops (1366x728)
	var min_scaled := UiTheme.compute_min_window_size(Vector2i(960, 640), 1.5, Rect2i(0, 0, 2560, 1400))
	if not _assert_true(min_scaled == Vector2i(1440, 960), "scaled min size mismatch: %s" % str(min_scaled)):
		return false
	var min_clamped := UiTheme.compute_min_window_size(Vector2i(960, 640), 1.5, Rect2i(0, 0, 1366, 728))
	if not _assert_true(min_clamped.x <= 1366 - 24 and min_clamped.y <= 728 - 48, "small laptop min clamp failed: %s" % str(min_clamped)):
		return false

	# StyleBoxFlat border compositing & focus override check
	var primary_sb := UiTheme.make_flat_box(UiTheme.COL_ACCENT, Color(1.0, 1.0, 1.0, 0.14), 6, 9, 4, 1)
	if not _assert_true(primary_sb.border_color.a >= 0.99 and primary_sb.corner_detail == 12, "primary StyleBoxFlat border/corner mismatch"):
		return false
	var t := UiTheme.build_dark_theme()
	if not _assert_true(t.get_stylebox("focus", "Button") is StyleBoxEmpty, "Button focus stylebox should be StyleBoxEmpty"):
		return false

	return true
