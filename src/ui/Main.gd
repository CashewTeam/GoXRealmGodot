extends Node

const WorldController = preload("res://src/world/WorldController.gd")

@onready var world_ctrl: WorldController = $WorldController

var _connect_panel: PanelContainer = null
var _addr_edit: LineEdit = null
var _name_edit: LineEdit = null
var _pwd_edit: LineEdit = null
var _connect_btn: Button = null
var _embedded_btn: Button = null
var _vrm_btn: Button = null
var _status_label: Label = null
var _embedded_label: Label = null

var _hud_root: Control = null
var _hud_top_label: Label = null
var _hud_cam_btn: Button = null
var _hud_mic_btn: Button = null
var _hud_voice_mode_btn: Button = null
var _hud_wire_btn: Button = null
var _hud_labels_btn: Button = null
var _hud_vrm_btn: Button = null
var _hud_disc_btn: Button = null
var _chat_log: RichTextLabel = null
var _chat_input: LineEdit = null
var _hint_label: Label = null
var _crosshair: ColorRect = null

var _file_dialog: FileDialog = null
var _pending_vrm_bytes: PackedByteArray = PackedByteArray()
var _pending_vrm_name: String = ""
var _local_coords: Vector3 = Vector3.ZERO


func _ready() -> void:
	_build_ui()
	_bind_signals()
	call_deferred("_boot_sidecar")


func _exit_tree() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.has_method("stop_sidecar"):
		client.stop_sidecar()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		var client := get_node_or_null("/root/BridgeClient")
		if client != null and client.has_method("stop_sidecar"):
			client.stop_sidecar()


func _build_ui() -> void:
	var ui_layer := CanvasLayer.new()
	ui_layer.name = "PoCUILayer"
	add_child(ui_layer)

	# --- Disconnected Connect Card ---
	_connect_panel = PanelContainer.new()
	_connect_panel.anchor_left = 0.5
	_connect_panel.anchor_right = 0.5
	_connect_panel.anchor_top = 0.5
	_connect_panel.anchor_bottom = 0.5
	_connect_panel.offset_left = -220
	_connect_panel.offset_right = 220
	_connect_panel.offset_top = -185
	_connect_panel.offset_bottom = 185
	ui_layer.add_child(_connect_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	_connect_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "VRMLanGodot PoC (G2)"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	_status_label = Label.new()
	_status_label.text = "Starting Go Sidecar (vrm-bridge)..."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)

	_addr_edit = LineEdit.new()
	_addr_edit.placeholder_text = "Server address (e.g. 127.0.0.1:25545)"
	_addr_edit.text = "127.0.0.1:25545"
	vbox.add_child(_addr_edit)

	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Nickname"
	_name_edit.text = "GodotUser"
	vbox.add_child(_name_edit)

	_pwd_edit = LineEdit.new()
	_pwd_edit.placeholder_text = "Room password (optional)"
	_pwd_edit.secret = true
	vbox.add_child(_pwd_edit)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	vbox.add_child(row1)

	_vrm_btn = Button.new()
	_vrm_btn.text = "Choose Local VRM..."
	_vrm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vrm_btn.pressed.connect(_open_vrm_picker)
	row1.add_child(_vrm_btn)

	_connect_btn = Button.new()
	_connect_btn.text = "Connect"
	_connect_btn.disabled = true
	_connect_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_connect_btn.pressed.connect(_on_connect_pressed)
	row1.add_child(_connect_btn)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	vbox.add_child(row2)

	_embedded_btn = Button.new()
	_embedded_btn.text = "Start Local Server"
	_embedded_btn.disabled = true
	_embedded_btn.pressed.connect(_on_toggle_embedded_pressed)
	row2.add_child(_embedded_btn)

	_embedded_label = Label.new()
	_embedded_label.text = "Embedded: Stopped"
	_embedded_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(_embedded_label)

	# --- In-World Minimal HUD ---
	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.visible = false
	ui_layer.add_child(_hud_root)

	var top_bar := PanelContainer.new()
	top_bar.anchor_left = 0.0
	top_bar.anchor_top = 0.0
	top_bar.offset_left = 14
	top_bar.offset_top = 14
	_hud_root.add_child(top_bar)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 10)
	top_bar.add_child(top_hbox)

	_hud_top_label = Label.new()
	_hud_top_label.text = "Room | Online: 1 | Pos: 0.0, 0.0, 0.0"
	top_hbox.add_child(_hud_top_label)

	_hud_cam_btn = Button.new()
	_hud_cam_btn.text = "3P [F5]"
	_hud_cam_btn.pressed.connect(_on_toggle_camera_pressed)
	top_hbox.add_child(_hud_cam_btn)

	_hud_mic_btn = Button.new()
	_hud_mic_btn.text = "Mic: Off"
	_hud_mic_btn.pressed.connect(_on_toggle_mic_pressed)
	top_hbox.add_child(_hud_mic_btn)

	_hud_voice_mode_btn = Button.new()
	_hud_voice_mode_btn.text = "Mode: VAD"
	_hud_voice_mode_btn.pressed.connect(_on_toggle_voice_mode_pressed)
	top_hbox.add_child(_hud_voice_mode_btn)

	_hud_wire_btn = Button.new()
	_hud_wire_btn.text = "XR Wire"
	_hud_wire_btn.pressed.connect(_on_toggle_xr_wire_pressed)
	top_hbox.add_child(_hud_wire_btn)

	_hud_labels_btn = Button.new()
	_hud_labels_btn.text = "XR Labels"
	_hud_labels_btn.pressed.connect(_on_toggle_xr_labels_pressed)
	top_hbox.add_child(_hud_labels_btn)

	_hud_vrm_btn = Button.new()
	_hud_vrm_btn.text = "Wear VRM"
	_hud_vrm_btn.pressed.connect(_open_vrm_picker)
	top_hbox.add_child(_hud_vrm_btn)

	_hud_disc_btn = Button.new()
	_hud_disc_btn.text = "Disconnect"
	_hud_disc_btn.pressed.connect(_on_disconnect_pressed)
	top_hbox.add_child(_hud_disc_btn)

	var chat_box := VBoxContainer.new()
	chat_box.anchor_left = 0.0
	chat_box.anchor_top = 1.0
	chat_box.anchor_bottom = 1.0
	chat_box.offset_left = 14
	chat_box.offset_top = -220
	chat_box.offset_bottom = -14
	chat_box.offset_right = 400
	chat_box.add_theme_constant_override("separation", 6)
	_hud_root.add_child(chat_box)

	var chat_panel := PanelContainer.new()
	chat_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_box.add_child(chat_panel)

	_chat_log = RichTextLabel.new()
	_chat_log.scroll_following = true
	_chat_log.bbcode_enabled = false
	_chat_log.fit_content = false
	chat_panel.add_child(_chat_log)

	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "Press [T] to chat, Enter to send..."
	_chat_input.text_submitted.connect(_on_chat_submitted)
	_chat_input.focus_entered.connect(_sync_input_suppression)
	_chat_input.focus_exited.connect(_sync_input_suppression)
	chat_box.add_child(_chat_input)

	_hint_label = Label.new()
	_hint_label.anchor_left = 0.5
	_hint_label.anchor_right = 0.5
	_hint_label.anchor_top = 1.0
	_hint_label.anchor_bottom = 1.0
	_hint_label.offset_left = -260
	_hint_label.offset_right = 260
	_hint_label.offset_top = -34
	_hint_label.offset_bottom = -10
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.text = "Click 3D view: Look | WASD+Shift Move | Space Jump | C/Z Posture | R Reset | F5 1P/3P | T Chat | Esc Unlock"
	_hud_root.add_child(_hint_label)

	_crosshair = ColorRect.new()
	_crosshair.anchor_left = 0.5
	_crosshair.anchor_right = 0.5
	_crosshair.anchor_top = 0.5
	_crosshair.anchor_bottom = 0.5
	_crosshair.offset_left = -2
	_crosshair.offset_top = -2
	_crosshair.offset_right = 2
	_crosshair.offset_bottom = 2
	_crosshair.color = Color(1.0, 1.0, 1.0, 0.7)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.visible = false
	_hud_root.add_child(_crosshair)

	_file_dialog = FileDialog.new()
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.filters = PackedStringArray(["*.vrm ; VRM Avatar Files"])
	_file_dialog.file_selected.connect(_on_vrm_file_selected)
	_file_dialog.canceled.connect(_sync_input_suppression)
	ui_layer.add_child(_file_dialog)


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state != null:
		state.connected.connect(_on_state_connected)
		state.disconnected.connect(_on_state_disconnected)
		state.players_changed.connect(_refresh_hud_label)
		state.pong_received.connect(func(_rtt: int) -> void: _refresh_hud_label())
		state.chat_received.connect(_on_state_chat_received)
		state.camera_mode_changed.connect(_on_camera_mode_changed)
		state.server_error.connect(func(ev: Dictionary) -> void:
			_append_chat("[Server Error] %s" % str(ev.get("message", ev)))
		)
	if client != null:
		client.transport_error.connect(func(msg: String) -> void:
			if _status_label != null:
				_status_label.text = "Bridge error: " + msg
		)
	if world_ctrl != null:
		world_ctrl.local_coords_updated.connect(func(pos: Vector3) -> void:
			_local_coords = pos
			_refresh_hud_label()
		)
		if world_ctrl.local_player != null:
			world_ctrl.local_player.mouse_capture_changed.connect(func(captured: bool) -> void:
				if _crosshair != null:
					_crosshair.visible = captured
			)


func _boot_sidecar() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var start_res: Dictionary = client.start_sidecar()
	if not bool(start_res.get("ok", false)):
		_status_label.text = "Failed to start vrm-bridge: " + str(start_res.get("error", "unknown"))
		return

	_status_label.text = "Sidecar ready (%s, PID %d)" % [str(start_res.get("addr", "")), int(start_res.get("pid", 0))]
	_connect_btn.disabled = false
	_embedded_btn.disabled = false

	var prof_resp: Dictionary = await client.get_profiles()
	if bool(prof_resp.get("ok", false)):
		var state := get_node_or_null("/root/AppState")
		if state != null:
			var active: Dictionary = state.get_active_profile()
			if not active.is_empty():
				var n := str(active.get("name", ""))
				if not n.is_empty():
					_name_edit.text = n
				var last_srv := str(active.get("lastServerAddr", ""))
				if not last_srv.is_empty():
					_addr_edit.text = last_srv

	var emb_resp: Dictionary = await client.get_embedded_server_status()
	if bool(emb_resp.get("ok", false)):
		_update_embedded_ui(emb_resp.get("data"))


func _update_embedded_ui(status: Variant) -> void:
	if typeof(status) != TYPE_DICTIONARY:
		return
	var d: Dictionary = status
	var running := bool(d.get("running", false))
	var addr := str(d.get("boundAddr", ""))
	if addr.is_empty():
		addr = "127.0.0.1:%d" % int(d.get("port", 25545))
	else:
		addr = addr.replace("0.0.0.0:", "127.0.0.1:")
	if running:
		_embedded_btn.text = "Stop Local Server"
		_embedded_label.text = "Running on " + addr
		_addr_edit.text = addr
	else:
		_embedded_btn.text = "Start Local Server"
		_embedded_label.text = "Embedded: Stopped"


func _on_toggle_embedded_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null:
		return
	var running := state != null and bool(state.embedded_status.get("running", false))
	_embedded_btn.disabled = true
	if running:
		var res: Dictionary = await client.stop_embedded_server()
		if bool(res.get("ok", false)):
			_update_embedded_ui(res.get("data"))
	else:
		var res: Dictionary = await client.start_embedded_server({"port": 25545})
		if bool(res.get("ok", false)):
			_update_embedded_ui(res.get("data"))
		else:
			_status_label.text = "Embedded server error: " + str(res.get("error", ""))
	_embedded_btn.disabled = false


func _on_connect_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null:
		return
	var addr := _addr_edit.text.strip_edges()
	var nick := _name_edit.text.strip_edges()
	if nick.is_empty():
		nick = "GodotUser"
	var pwd := _pwd_edit.text
	var uuid := ""
	if state != null:
		var prof: Dictionary = state.get_active_profile()
		uuid = str(prof.get("uuid", ""))
		if not uuid.is_empty():
			await client.update_profile(uuid, {"name": nick, "lastServerAddr": addr})

	_connect_btn.disabled = true
	_status_label.text = "Connecting to %s..." % addr
	var resp: Dictionary = await client.connect_to_server(addr, nick, pwd, uuid, -1, 2)
	_connect_btn.disabled = false
	if not bool(resp.get("ok", false)):
		_status_label.text = "Connect failed: " + str(resp.get("error", "unknown"))
		return

	if not _pending_vrm_bytes.is_empty():
		await client.upload_avatar(_pending_vrm_bytes, _pending_vrm_name)


func _on_disconnect_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.disconnect_from_server()


func _on_toggle_camera_pressed() -> void:
	if world_ctrl == null or world_ctrl.local_player == null:
		return
	var next_mode := "first" if world_ctrl.local_player.camera_mode == "third" else "third"
	world_ctrl.local_player.set_camera_mode(next_mode)
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state != null:
		state.set_camera_mode_local(next_mode)
	if client != null:
		client.save_camera_mode(next_mode)


func _on_toggle_mic_pressed() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null:
		return
	var ve := world_ctrl.voice_engine
	if not ve.mic_active:
		ve.start_mic()
		ve.set_muted(false)
		_hud_mic_btn.text = "Mic: On"
	else:
		ve.set_muted(not ve.muted)
		_hud_mic_btn.text = "Mic: Muted" if ve.muted else "Mic: On"


func _on_toggle_voice_mode_pressed() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null:
		return
	var ve := world_ctrl.voice_engine
	var next := "ptt" if ve.mode == "vad" else "vad"
	ve.set_mode(next)
	_hud_voice_mode_btn.text = "Mode: PTT [V]" if next == "ptt" else "Mode: VAD"


func _on_toggle_xr_wire_pressed() -> void:
	if world_ctrl == null or world_ctrl.xr_mesh_world == null:
		return
	var xm := world_ctrl.xr_mesh_world
	xm.set_wireframe_enabled(not xm.wireframe_enabled)
	_hud_wire_btn.text = "XR Wire: On" if xm.wireframe_enabled else "XR Wire"


func _on_toggle_xr_labels_pressed() -> void:
	if world_ctrl == null or world_ctrl.xr_mesh_world == null:
		return
	var xm := world_ctrl.xr_mesh_world
	xm.set_labels_visible(not xm.labels_visible)
	_hud_labels_btn.text = "XR Labels: On" if xm.labels_visible else "XR Labels: Off"


func _on_camera_mode_changed(mode: String) -> void:
	if _hud_cam_btn != null:
		_hud_cam_btn.text = "1P [F5]" if mode == "first" else "3P [F5]"


func _on_state_connected(_welcome: Dictionary) -> void:
	_connect_panel.visible = false
	_hud_root.visible = true
	_chat_log.clear()
	_append_chat("[System] Connected to room.")
	_refresh_hud_label()
	_sync_input_suppression()


func _on_state_disconnected(reason: String) -> void:
	_hud_root.visible = false
	_connect_panel.visible = true
	_status_label.text = "Disconnected (%s)" % reason
	_sync_input_suppression()


func _on_state_chat_received(msg: Dictionary) -> void:
	var sender := str(msg.get("playerName", msg.get("name", "Player")))
	var text := str(msg.get("text", ""))
	_append_chat("%s: %s" % [sender, text])


func _append_chat(line: String) -> void:
	if _chat_log != null:
		_chat_log.append_text(line + "\n")


func _refresh_hud_label() -> void:
	if _hud_top_label == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var rtt_str: String = "%d ms" % int(state.rtt_ms) if int(state.rtt_ms) >= 0 else "--"
	var rn := str(state.room_name)
	var room_label: String = rn if not rn.is_empty() else "Room #%d" % int(state.room_id)
	_hud_top_label.text = "%s | Online: %d | RTT: %s | Pos: (%.2f, %.2f, %.2f)" % [
		room_label,
		maxi(1, state.players.size()),
		rtt_str,
		_local_coords.x,
		_local_coords.y,
		_local_coords.z,
	]


func _open_vrm_picker() -> void:
	if world_ctrl != null and world_ctrl.local_player != null:
		world_ctrl.local_player.release_mouse()
	_file_dialog.popup_centered_ratio(0.65)
	_sync_input_suppression()


func _on_vrm_file_selected(file_path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(file_path)
	if bytes.is_empty():
		_status_label.text = "Failed to read VRM file: " + file_path
		_sync_input_suppression()
		return
	var fname := file_path.get_file()
	_pending_vrm_bytes = bytes
	_pending_vrm_name = fname
	if world_ctrl != null:
		var load_res := world_ctrl.load_local_vrm_bytes(bytes, fname)
		if bool(load_res.get("ok", false)):
			_vrm_btn.text = "VRM: " + fname
		else:
			_status_label.text = "VRM load error: " + str(load_res.get("error", ""))

	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and state != null and state.is_connected:
		await client.upload_avatar(bytes, fname)
	_sync_input_suppression()


func _on_chat_submitted(text: String) -> void:
	_chat_input.text = ""
	_chat_input.release_focus()
	_sync_input_suppression()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and not text.strip_edges().is_empty():
		await client.send_chat(text)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		var state := get_node_or_null("/root/AppState")
		if state != null and state.is_connected and k.keycode == KEY_T and not _chat_input.has_focus() and not _file_dialog.visible:
			if world_ctrl != null and world_ctrl.local_player != null:
				world_ctrl.local_player.release_mouse()
			_chat_input.grab_focus()
			_sync_input_suppression()
			get_viewport().set_input_as_handled()


func _sync_input_suppression() -> void:
	if world_ctrl == null or world_ctrl.local_player == null:
		return
	var state := get_node_or_null("/root/AppState")
	var connected_now := state != null and state.is_connected
	var typing := _chat_input != null and _chat_input.has_focus()
	var modal := _file_dialog != null and _file_dialog.visible
	world_ctrl.local_player.user_input_suppressed = (not connected_now) or typing or modal
