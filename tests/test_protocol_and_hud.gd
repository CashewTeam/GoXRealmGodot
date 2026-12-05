extends SceneTree

const AppStateScript = preload("res://src/autoload/AppState.gd")
const OverheadHud3DScript = preload("res://src/world/OverheadHud3D.gd")
const VoiceEngineScript = preload("res://src/audio/VoiceEngine.gd")
const VrmAvatarControllerScript = preload("res://src/avatar/VrmAvatarController.gd")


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
	if not _test_app_state_protocol_schemas():
		return
	if not _test_overhead_hud_bubbles():
		return
	if not _test_voice_and_lip_debug():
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
