extends Control

signal local_vrm_selected(bytes: PackedByteArray, file_name: String)

var _status_label: Label = null
var _profile_opt: OptionButton = null
var _models_btn: Button = null
var _embedded_btn: Button = null

var _saved_list: ItemList = null
var _lan_port_spin: SpinBox = null
var _lan_list: ItemList = null
var _direct_addr_edit: LineEdit = null
var _direct_pwd_edit: LineEdit = null
var _connect_btn: Button = null

var _profile_dlg: AcceptDialog = null
var _profile_dlg_edit: LineEdit = null
var _profile_dlg_mode: String = "create"

var _server_dlg: AcceptDialog = null
var _srv_name_edit: LineEdit = null
var _srv_host_edit: LineEdit = null
var _srv_port_spin: SpinBox = null
var _server_dlg_edit_id: String = ""

var _pwd_dlg: AcceptDialog = null
var _pwd_dlg_edit: LineEdit = null
var _pwd_target_addr: String = ""

var _models_dlg: AcceptDialog = null
var _models_list: ItemList = null
var _models_add_fd: FileDialog = null
var _models_reloc_fd: FileDialog = null
var _models_reloc_id: String = ""
var _model_rename_dlg: AcceptDialog = null
var _model_rename_edit: LineEdit = null
var _model_rename_id: String = ""

var _emb_dlg: AcceptDialog = null
var _emb_port_spin: SpinBox = null
var _emb_pwd_edit: LineEdit = null
var _emb_layout_opt: OptionButton = null
var _emb_lan_chk: CheckBox = null
var _emb_dist_spin: SpinBox = null
var _emb_ttl_spin: SpinBox = null
var _emb_toggle_btn: Button = null
var _emb_ips_label: Label = null
var _emb_stats_label: Label = null

var _saved_servers_cache: Array = []
var _ping_results: Dictionary = {} # server_id -> Dictionary
var _lan_servers_cache: Array = []
var _models_cache: Array = []
var _profiles_cache: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_bind_state()


func set_sidecar_status(msg: String, ready: bool = true) -> void:
	if _status_label != null:
		_status_label.text = msg
	if _connect_btn != null:
		_connect_btn.disabled = not ready


func refresh_all() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or not client.is_sidecar_running():
		return
	await client.get_profiles()
	await client.get_embedded_server_status()
	await _on_ping_all_pressed()
	await _on_scan_lan_pressed()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.06, 0.11, 0.62)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(root_vbox)

	# --- Top Toolbar ---
	var top_panel := PanelContainer.new()
	root_vbox.add_child(top_panel)
	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 8)
	top_panel.add_child(top_hbox)

	var title := Label.new()
	title.text = "VRMLanGodot"
	title.add_theme_font_size_override("font_size", 18)
	top_hbox.add_child(title)

	var sep1 := VSeparator.new()
	top_hbox.add_child(sep1)

	var prof_lbl := Label.new()
	prof_lbl.text = "Profile:"
	top_hbox.add_child(prof_lbl)

	_profile_opt = OptionButton.new()
	_profile_opt.custom_minimum_size = Vector2(160, 0)
	_profile_opt.item_selected.connect(_on_profile_selected)
	top_hbox.add_child(_profile_opt)

	var new_prof_btn := Button.new()
	new_prof_btn.text = "+ New"
	new_prof_btn.pressed.connect(func() -> void: _open_profile_dialog("create"))
	top_hbox.add_child(new_prof_btn)

	var ren_prof_btn := Button.new()
	ren_prof_btn.text = "Rename"
	ren_prof_btn.pressed.connect(func() -> void: _open_profile_dialog("rename"))
	top_hbox.add_child(ren_prof_btn)

	var uuid_btn := Button.new()
	uuid_btn.text = "Copy UUID"
	uuid_btn.pressed.connect(_on_copy_uuid_pressed)
	top_hbox.add_child(uuid_btn)

	var del_prof_btn := Button.new()
	del_prof_btn.text = "Del"
	del_prof_btn.pressed.connect(_on_delete_profile_pressed)
	top_hbox.add_child(del_prof_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(spacer)

	_models_btn = Button.new()
	_models_btn.text = "Models (0)"
	_models_btn.pressed.connect(func() -> void: _models_dlg.popup_centered(Vector2i(620, 440)))
	top_hbox.add_child(_models_btn)

	_embedded_btn = Button.new()
	_embedded_btn.text = "Local Server: Stopped"
	_embedded_btn.pressed.connect(func() -> void: _emb_dlg.popup_centered(Vector2i(500, 420)))
	top_hbox.add_child(_embedded_btn)

	# --- Split Body: Saved Servers | LAN & Direct Connect ---
	var body_split := HSplitContainer.new()
	body_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_split.split_offset = 540
	root_vbox.add_child(body_split)

	# Left: Saved Servers
	var left_panel := PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_split.add_child(left_panel)

	var left_vbox := VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 8)
	left_panel.add_child(left_vbox)

	var srv_header := HBoxContainer.new()
	left_vbox.add_child(srv_header)
	var srv_title := Label.new()
	srv_title.text = "Saved Worlds"
	srv_title.add_theme_font_size_override("font_size", 16)
	srv_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srv_header.add_child(srv_title)

	var ping_btn := Button.new()
	ping_btn.text = "Ping All"
	ping_btn.pressed.connect(_on_ping_all_pressed)
	srv_header.add_child(ping_btn)

	var add_srv_btn := Button.new()
	add_srv_btn.text = "Add"
	add_srv_btn.pressed.connect(func() -> void: _open_server_dialog(""))
	srv_header.add_child(add_srv_btn)

	var edit_srv_btn := Button.new()
	edit_srv_btn.text = "Edit"
	edit_srv_btn.pressed.connect(_on_edit_selected_server)
	srv_header.add_child(edit_srv_btn)

	var del_srv_btn := Button.new()
	del_srv_btn.text = "Delete"
	del_srv_btn.pressed.connect(_on_delete_selected_server)
	srv_header.add_child(del_srv_btn)

	_saved_list = ItemList.new()
	_saved_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_saved_list.item_activated.connect(_on_saved_item_activated)
	left_vbox.add_child(_saved_list)

	var join_saved_btn := Button.new()
	join_saved_btn.text = "Join Selected Server"
	join_saved_btn.pressed.connect(_on_join_selected_saved)
	left_vbox.add_child(join_saved_btn)

	# Right: LAN Discovery & Direct Connect
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_split.add_child(right_panel)

	var right_vbox := VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 8)
	right_panel.add_child(right_vbox)

	var lan_header := HBoxContainer.new()
	lan_header.add_theme_constant_override("separation", 6)
	right_vbox.add_child(lan_header)

	var lan_title := Label.new()
	lan_title.text = "LAN Discovery"
	lan_title.add_theme_font_size_override("font_size", 16)
	lan_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_header.add_child(lan_title)

	var port_lbl := Label.new()
	port_lbl.text = "Port:"
	lan_header.add_child(port_lbl)

	_lan_port_spin = SpinBox.new()
	_lan_port_spin.min_value = 1
	_lan_port_spin.max_value = 65535
	_lan_port_spin.value = 25545
	lan_header.add_child(_lan_port_spin)

	var scan_btn := Button.new()
	scan_btn.text = "Scan LAN"
	scan_btn.pressed.connect(_on_scan_lan_pressed)
	lan_header.add_child(scan_btn)

	_lan_list = ItemList.new()
	_lan_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lan_list.item_selected.connect(_on_lan_item_selected)
	_lan_list.item_activated.connect(_on_lan_item_activated)
	right_vbox.add_child(_lan_list)

	right_vbox.add_child(HSeparator.new())

	var dir_title := Label.new()
	dir_title.text = "Direct Connect"
	dir_title.add_theme_font_size_override("font_size", 15)
	right_vbox.add_child(dir_title)

	_direct_addr_edit = LineEdit.new()
	_direct_addr_edit.placeholder_text = "Server Address (e.g. 127.0.0.1:25545)"
	_direct_addr_edit.text = "127.0.0.1:25545"
	right_vbox.add_child(_direct_addr_edit)

	var dir_row := HBoxContainer.new()
	dir_row.add_theme_constant_override("separation", 8)
	right_vbox.add_child(dir_row)

	_direct_pwd_edit = LineEdit.new()
	_direct_pwd_edit.placeholder_text = "Password (optional)"
	_direct_pwd_edit.secret = true
	_direct_pwd_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dir_row.add_child(_direct_pwd_edit)

	_connect_btn = Button.new()
	_connect_btn.text = "Connect World"
	_connect_btn.disabled = true
	_connect_btn.pressed.connect(func() -> void: _connect_to(_direct_addr_edit.text.strip_edges(), _direct_pwd_edit.text))
	dir_row.add_child(_connect_btn)

	# --- Footer Status ---
	var foot_panel := PanelContainer.new()
	root_vbox.add_child(foot_panel)
	_status_label = Label.new()
	_status_label.text = "Starting Go Sidecar..."
	foot_panel.add_child(_status_label)

	_build_dialogs()


func _build_dialogs() -> void:
	# Profile Dialog
	_profile_dlg = AcceptDialog.new()
	_profile_dlg.title = "Player Profile"
	_profile_dlg_edit = LineEdit.new()
	_profile_dlg_edit.placeholder_text = "Player display name"
	_profile_dlg.add_child(_profile_dlg_edit)
	_profile_dlg.confirmed.connect(_on_profile_dlg_confirmed)
	add_child(_profile_dlg)

	# Server Add/Edit Dialog
	_server_dlg = AcceptDialog.new()
	_server_dlg.title = "Saved Server"
	var sv := VBoxContainer.new()
	_server_dlg.add_child(sv)
	_srv_name_edit = LineEdit.new()
	_srv_name_edit.placeholder_text = "Server Name"
	sv.add_child(_srv_name_edit)
	_srv_host_edit = LineEdit.new()
	_srv_host_edit.placeholder_text = "Host / IP (e.g. 127.0.0.1)"
	sv.add_child(_srv_host_edit)
	_srv_port_spin = SpinBox.new()
	_srv_port_spin.min_value = 1
	_srv_port_spin.max_value = 65535
	_srv_port_spin.value = 25545
	sv.add_child(_srv_port_spin)
	_server_dlg.confirmed.connect(_on_server_dlg_confirmed)
	add_child(_server_dlg)

	# Password Dialog
	_pwd_dlg = AcceptDialog.new()
	_pwd_dlg.title = "Server Requires Password"
	_pwd_dlg_edit = LineEdit.new()
	_pwd_dlg_edit.placeholder_text = "Enter room password"
	_pwd_dlg_edit.secret = true
	_pwd_dlg.add_child(_pwd_dlg_edit)
	_pwd_dlg.confirmed.connect(func() -> void: _connect_to(_pwd_target_addr, _pwd_dlg_edit.text))
	add_child(_pwd_dlg)

	# Model Library Dialog
	_models_dlg = AcceptDialog.new()
	_models_dlg.title = "VRM Model Library"
	var mv := VBoxContainer.new()
	mv.custom_minimum_size = Vector2(580, 360)
	_models_dlg.add_child(mv)

	var m_btns := HBoxContainer.new()
	mv.add_child(m_btns)
	var add_m := Button.new()
	add_m.text = "+ Add .vrm Files..."
	add_m.pressed.connect(func() -> void: _models_add_fd.popup_centered_ratio(0.65))
	m_btns.add_child(add_m)
	var sel_m := Button.new()
	sel_m.text = "Use Selected"
	sel_m.pressed.connect(_on_use_selected_model)
	m_btns.add_child(sel_m)
	var ren_m := Button.new()
	ren_m.text = "Rename"
	ren_m.pressed.connect(_on_rename_selected_model)
	m_btns.add_child(ren_m)
	var rel_m := Button.new()
	rel_m.text = "Relocate..."
	rel_m.pressed.connect(_on_relocate_selected_model)
	m_btns.add_child(rel_m)
	var del_m := Button.new()
	del_m.text = "Remove"
	del_m.pressed.connect(_on_remove_selected_model)
	m_btns.add_child(del_m)

	_models_list = ItemList.new()
	_models_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_models_list.item_activated.connect(func(_idx: int) -> void: _on_use_selected_model())
	mv.add_child(_models_list)
	add_child(_models_dlg)

	_models_add_fd = FileDialog.new()
	_models_add_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	_models_add_fd.access = FileDialog.ACCESS_FILESYSTEM
	_models_add_fd.filters = PackedStringArray(["*.vrm ; VRM Avatar Files"])
	_models_add_fd.files_selected.connect(_on_models_files_selected)
	add_child(_models_add_fd)

	_models_reloc_fd = FileDialog.new()
	_models_reloc_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_models_reloc_fd.access = FileDialog.ACCESS_FILESYSTEM
	_models_reloc_fd.filters = PackedStringArray(["*.vrm ; VRM Avatar Files"])
	_models_reloc_fd.file_selected.connect(_on_model_relocate_selected)
	add_child(_models_reloc_fd)

	_model_rename_dlg = AcceptDialog.new()
	_model_rename_dlg.title = "Rename Model Alias"
	_model_rename_edit = LineEdit.new()
	_model_rename_dlg.add_child(_model_rename_edit)
	_model_rename_dlg.confirmed.connect(_on_model_rename_confirmed)
	add_child(_model_rename_dlg)

	# Embedded Server Dialog
	_emb_dlg = AcceptDialog.new()
	_emb_dlg.title = "Embedded LAN Server"
	var ev := VBoxContainer.new()
	ev.custom_minimum_size = Vector2(460, 340)
	_emb_dlg.add_child(ev)

	_emb_stats_label = Label.new()
	_emb_stats_label.text = "Status: Stopped"
	ev.add_child(_emb_stats_label)

	var grid := GridContainer.new()
	grid.columns = 2
	ev.add_child(grid)

	grid.add_child(_mk_lbl("Port:"))
	_emb_port_spin = SpinBox.new()
	_emb_port_spin.min_value = 1024
	_emb_port_spin.max_value = 65535
	_emb_port_spin.value = 25545
	grid.add_child(_emb_port_spin)

	grid.add_child(_mk_lbl("Password:"))
	_emb_pwd_edit = LineEdit.new()
	_emb_pwd_edit.placeholder_text = "Leave blank for open room"
	grid.add_child(_emb_pwd_edit)

	grid.add_child(_mk_lbl("Default Layout:"))
	_emb_layout_opt = OptionButton.new()
	_emb_layout_opt.add_item("Round (Circle)", 0)
	_emb_layout_opt.add_item("Side by side", 1)
	grid.add_child(_emb_layout_opt)

	grid.add_child(_mk_lbl("Voice Range (m):"))
	_emb_dist_spin = SpinBox.new()
	_emb_dist_spin.min_value = 5
	_emb_dist_spin.max_value = 100
	_emb_dist_spin.value = 35
	grid.add_child(_emb_dist_spin)

	grid.add_child(_mk_lbl("Avatar Cache TTL (days):"))
	_emb_ttl_spin = SpinBox.new()
	_emb_ttl_spin.min_value = 0
	_emb_ttl_spin.max_value = 365
	_emb_ttl_spin.value = 7
	grid.add_child(_emb_ttl_spin)

	_emb_lan_chk = CheckBox.new()
	_emb_lan_chk.text = "Enable LAN UDP Broadcast Discovery"
	_emb_lan_chk.button_pressed = true
	ev.add_child(_emb_lan_chk)

	_emb_ips_label = Label.new()
	_emb_ips_label.text = "LAN IPs: --"
	_emb_ips_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ev.add_child(_emb_ips_label)

	var e_btns := HBoxContainer.new()
	ev.add_child(e_btns)
	var save_emb := Button.new()
	save_emb.text = "Save Config"
	save_emb.pressed.connect(_on_save_embedded_cfg)
	e_btns.add_child(save_emb)

	_emb_toggle_btn = Button.new()
	_emb_toggle_btn.text = "Start Server"
	_emb_toggle_btn.pressed.connect(_on_toggle_embedded_server)
	e_btns.add_child(_emb_toggle_btn)

	var join_local_btn := Button.new()
	join_local_btn.text = "Join Localhost"
	join_local_btn.pressed.connect(func() -> void:
		_emb_dlg.hide()
		var p := int(_emb_port_spin.value)
		_connect_to("127.0.0.1:%d" % p, _emb_pwd_edit.text)
	)
	e_btns.add_child(join_local_btn)
	add_child(_emb_dlg)


static func _mk_lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


func _bind_state() -> void:
	var state := get_node_or_null("/root/AppState")
	if state != null:
		state.profiles_updated.connect(_on_profiles_updated)
		state.embedded_status_updated.connect(_on_embedded_updated)


func _on_profiles_updated(store: Dictionary) -> void:
	_profiles_cache = store.get("profiles", []) if typeof(store.get("profiles")) == TYPE_ARRAY else []
	_saved_servers_cache = store.get("servers", []) if typeof(store.get("servers")) == TYPE_ARRAY else []
	_models_cache = store.get("models", []) if typeof(store.get("models")) == TYPE_ARRAY else []

	var active_uuid := str(store.get("activeUuid", ""))
	_profile_opt.clear()
	var sel_idx := 0
	for i in range(_profiles_cache.size()):
		var p: Dictionary = _profiles_cache[i]
		var pname := str(p.get("name", "Player"))
		_profile_opt.add_item(pname, i)
		_profile_opt.set_item_metadata(i, str(p.get("uuid", "")))
		if str(p.get("uuid", "")) == active_uuid:
			sel_idx = i
			var last_srv := str(p.get("lastServerAddr", ""))
			if not last_srv.is_empty():
				_direct_addr_edit.text = last_srv
	if _profile_opt.item_count > 0:
		_profile_opt.select(sel_idx)

	var sel_model_id := str(store.get("selectedModelId", ""))
	_models_list.clear()
	var sel_m_label := ""
	for i in range(_models_cache.size()):
		var m: Dictionary = _models_cache[i]
		var mid := str(m.get("id", ""))
		var alias := str(m.get("alias", m.get("fileName", "model.vrm")))
		var mb := float(m.get("fileSize", 0)) / (1024.0 * 1024.0)
		var mark := "★ " if mid == sel_model_id else ""
		_models_list.add_item("%s%s (%s, %.1f MB)" % [mark, alias, str(m.get("fileName", "")), mb])
		if mid == sel_model_id:
			sel_m_label = alias
	_models_btn.text = "Models (%d)%s" % [_models_cache.size(), (" [" + sel_m_label + "]" if not sel_m_label.is_empty() else "")]

	_render_saved_servers()


func _render_saved_servers() -> void:
	_saved_list.clear()
	for s_var in _saved_servers_cache:
		var s: Dictionary = s_var
		var sid := str(s.get("id", ""))
		var addr := "%s:%d" % [str(s.get("host", "")), int(s.get("port", 25545))]
		var suffix := ""
		if _ping_results.has(sid):
			var pr: Dictionary = _ping_results[sid]
			if bool(pr.get("online", false)):
				var lock_s := " [Lock]" if bool(pr.get("passwordRequired", false)) else ""
				suffix = " — %dms | %d online%s" % [int(pr.get("rttMs", 0)), int(pr.get("players", 0)), lock_s]
			else:
				suffix = " — Offline"
		_saved_list.add_item("%s (%s)%s" % [str(s.get("name", addr)), addr, suffix])


func _on_embedded_updated(st: Dictionary) -> void:
	var running := bool(st.get("running", false))
	var port := int(st.get("port", 25545))
	var cfg: Variant = st.get("config", {})
	if typeof(cfg) == TYPE_DICTIONARY:
		var c: Dictionary = cfg
		_emb_port_spin.value = int(c.get("port", port))
		_emb_pwd_edit.text = str(c.get("roomPassword", ""))
		_emb_layout_opt.select(1 if int(c.get("defaultRoomLayout", 0)) == 1 else 0)
		_emb_lan_chk.button_pressed = bool(c.get("enableLanDiscovery", true))
		_emb_dist_spin.value = float(c.get("voiceMaxDistance", 35.0))
		_emb_ttl_spin.value = int(c.get("avatarCacheTtlDays", 7))

	var ips: Variant = st.get("lanAddresses", [])
	_emb_ips_label.text = "LAN IPs: " + (", ".join(ips) if typeof(ips) == TYPE_ARRAY and not (ips as Array).is_empty() else "--")

	if running:
		_embedded_btn.text = "Local Server: Running :%d" % port
		_emb_toggle_btn.text = "Stop Server"
		_emb_stats_label.text = "Running on port %d | Players: %d | Rooms: %d" % [port, int(st.get("onlinePlayers", 0)), int(st.get("roomCount", 1))]
	else:
		_embedded_btn.text = "Local Server: Stopped"
		_emb_toggle_btn.text = "Start Server"
		_emb_stats_label.text = "Status: Stopped"


# --- Profile Actions ---

func _on_profile_selected(idx: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var uuid := str(_profile_opt.get_item_metadata(idx))
	if not uuid.is_empty():
		await client.select_profile(uuid)


func _open_profile_dialog(mode: String) -> void:
	_profile_dlg_mode = mode
	if mode == "rename":
		var state := get_node_or_null("/root/AppState")
		var active: Dictionary = state.get_active_profile() if state != null else {}
		_profile_dlg.title = "Rename Profile"
		_profile_dlg_edit.text = str(active.get("name", ""))
	else:
		_profile_dlg.title = "Create Profile"
		_profile_dlg_edit.text = ""
	_profile_dlg.popup_centered(Vector2i(360, 120))


func _on_profile_dlg_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null:
		return
	var p_name := _profile_dlg_edit.text.strip_edges()
	if _profile_dlg_mode == "create":
		await client.create_profile(p_name)
	elif state != null:
		var active: Dictionary = state.get_active_profile()
		var uuid := str(active.get("uuid", ""))
		if not uuid.is_empty() and not p_name.is_empty():
			await client.update_profile(uuid, {"name": p_name})


func _on_copy_uuid_pressed() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var uuid := str(state.get_active_profile().get("uuid", ""))
	if not uuid.is_empty():
		DisplayServer.clipboard_set(uuid)
		set_sidecar_status("Copied UUID: " + uuid)


func _on_delete_profile_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or state == null:
		return
	var uuid := str(state.get_active_profile().get("uuid", ""))
	if not uuid.is_empty():
		await client.delete_profile(uuid)


# --- Server List Actions ---

func _open_server_dialog(edit_id: String) -> void:
	_server_dlg_edit_id = edit_id
	if edit_id.is_empty():
		_server_dlg.title = "Add Saved Server"
		_srv_name_edit.text = ""
		_srv_host_edit.text = "127.0.0.1"
		_srv_port_spin.value = 25545
	else:
		_server_dlg.title = "Edit Saved Server"
		for s_var in _saved_servers_cache:
			var s: Dictionary = s_var
			if str(s.get("id", "")) == edit_id:
				_srv_name_edit.text = str(s.get("name", ""))
				_srv_host_edit.text = str(s.get("host", ""))
				_srv_port_spin.value = int(s.get("port", 25545))
				break
	_server_dlg.popup_centered(Vector2i(380, 200))


func _on_server_dlg_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var payload := {
		"name": _srv_name_edit.text.strip_edges(),
		"host": _srv_host_edit.text.strip_edges(),
		"port": int(_srv_port_spin.value),
	}
	if _server_dlg_edit_id.is_empty():
		await client.add_server(payload)
	else:
		await client.update_server(_server_dlg_edit_id, payload)
	await _on_ping_all_pressed()


func _on_edit_selected_server() -> void:
	var sel := _saved_list.get_selected_items()
	if sel.is_empty():
		return
	var idx := sel[0]
	if idx >= 0 and idx < _saved_servers_cache.size():
		_open_server_dialog(str(_saved_servers_cache[idx].get("id", "")))


func _on_delete_selected_server() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var sel := _saved_list.get_selected_items()
	if client == null or sel.is_empty():
		return
	var idx := sel[0]
	if idx >= 0 and idx < _saved_servers_cache.size():
		await client.delete_server(str(_saved_servers_cache[idx].get("id", "")))


func _on_ping_all_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or _saved_servers_cache.is_empty():
		return
	var targets := []
	for s_var in _saved_servers_cache:
		var s: Dictionary = s_var
		targets.append({"id": str(s.get("id", "")), "host": str(s.get("host", "")), "port": int(s.get("port", 25545))})
	var resp: Dictionary = await client.ping_servers(targets)
	if bool(resp.get("ok", false)) and typeof(resp.get("data")) == TYPE_DICTIONARY:
		var results: Variant = (resp["data"] as Dictionary).get("results", [])
		if typeof(results) == TYPE_ARRAY:
			for r_var in results:
				if typeof(r_var) == TYPE_DICTIONARY:
					var r: Dictionary = r_var
					_ping_results[str(r.get("id", ""))] = r
		_render_saved_servers()


func _on_saved_item_activated(idx: int) -> void:
	_join_saved_idx(idx)


func _on_join_selected_saved() -> void:
	var sel := _saved_list.get_selected_items()
	if not sel.is_empty():
		_join_saved_idx(sel[0])


func _join_saved_idx(idx: int) -> void:
	if idx < 0 or idx >= _saved_servers_cache.size():
		return
	var s: Dictionary = _saved_servers_cache[idx]
	var sid := str(s.get("id", ""))
	var addr := "%s:%d" % [str(s.get("host", "")), int(s.get("port", 25545))]
	var pr: Dictionary = _ping_results.get(sid, {})
	if bool(pr.get("passwordRequired", false)):
		_pwd_target_addr = addr
		_pwd_dlg_edit.text = ""
		_pwd_dlg.popup_centered(Vector2i(340, 120))
		return
	await _connect_to(addr, "")


# --- LAN Discovery ---

func _on_scan_lan_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var port := int(_lan_port_spin.value)
	var resp: Dictionary = await client.discover_lan_servers(port)
	_lan_list.clear()
	_lan_servers_cache.clear()
	if bool(resp.get("ok", false)) and typeof(resp.get("data")) == TYPE_DICTIONARY:
		var list_val: Variant = (resp["data"] as Dictionary).get("servers", [])
		if typeof(list_val) == TYPE_ARRAY:
			_lan_servers_cache = list_val
	for s_var in _lan_servers_cache:
		var s: Dictionary = s_var
		var addr := str(s.get("addr", ""))
		var sname := str(s.get("serverName", addr))
		var lock_s := " [Lock]" if bool(s.get("passwordRequired", false)) else ""
		_lan_list.add_item("%s (%s) — %d online%s" % [sname, addr, int(s.get("onlineCount", 0)), lock_s])


func _on_lan_item_selected(idx: int) -> void:
	if idx >= 0 and idx < _lan_servers_cache.size():
		_direct_addr_edit.text = str(_lan_servers_cache[idx].get("addr", ""))


func _on_lan_item_activated(idx: int) -> void:
	if idx < 0 or idx >= _lan_servers_cache.size():
		return
	var s: Dictionary = _lan_servers_cache[idx]
	var addr := str(s.get("addr", ""))
	if bool(s.get("passwordRequired", false)):
		_pwd_target_addr = addr
		_pwd_dlg_edit.text = ""
		_pwd_dlg.popup_centered(Vector2i(340, 120))
		return
	await _connect_to(addr, "")


# --- Model Library ---

func _on_models_files_selected(paths: PackedStringArray) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or paths.is_empty():
		return
	var arr := []
	for p in paths:
		arr.append(p)
	var resp: Dictionary = await client.add_models(arr)
	if bool(resp.get("ok", false)):
		set_sidecar_status("Added %d model(s) to library." % arr.size())


func _on_use_selected_model() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var sel := _models_list.get_selected_items()
	if client == null or sel.is_empty():
		return
	var m: Dictionary = _models_cache[sel[0]]
	var mid := str(m.get("id", ""))
	var res: Dictionary = await client.select_model(mid, false)
	if bool(res.get("ok", false)):
		var plain_hash := str(m.get("plainHash", ""))
		if not plain_hash.is_empty():
			var fetched: Dictionary = await client.fetch_local_plain_avatar(plain_hash)
			if bool(fetched.get("ok", false)):
				local_vrm_selected.emit(fetched["body"], str(m.get("fileName", "avatar.vrm")))


func _on_rename_selected_model() -> void:
	var sel := _models_list.get_selected_items()
	if sel.is_empty():
		return
	var m: Dictionary = _models_cache[sel[0]]
	_model_rename_id = str(m.get("id", ""))
	_model_rename_edit.text = str(m.get("alias", ""))
	_model_rename_dlg.popup_centered(Vector2i(340, 120))


func _on_model_rename_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and not _model_rename_id.is_empty():
		await client.rename_model(_model_rename_id, _model_rename_edit.text.strip_edges())


func _on_relocate_selected_model() -> void:
	var sel := _models_list.get_selected_items()
	if sel.is_empty():
		return
	_models_reloc_id = str(_models_cache[sel[0]].get("id", ""))
	_models_reloc_fd.popup_centered_ratio(0.65)


func _on_model_relocate_selected(file_path: String) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and not _models_reloc_id.is_empty():
		await client.relocate_model(_models_reloc_id, file_path)


func _on_remove_selected_model() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var sel := _models_list.get_selected_items()
	if client == null or sel.is_empty():
		return
	await client.remove_model(str(_models_cache[sel[0]].get("id", "")))


# --- Embedded Server ---

func _collect_emb_cfg() -> Dictionary:
	return {
		"port": int(_emb_port_spin.value),
		"roomPassword": _emb_pwd_edit.text,
		"defaultRoomLayout": _emb_layout_opt.get_selected_id(),
		"enableLanDiscovery": _emb_lan_chk.button_pressed,
		"voiceMaxDistance": float(_emb_dist_spin.value),
		"avatarCacheTtlDays": int(_emb_ttl_spin.value),
	}


func _on_save_embedded_cfg() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.save_embedded_server_config(_collect_emb_cfg())


func _on_toggle_embedded_server() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null:
		return
	var running := state != null and bool(state.embedded_status.get("running", false))
	_emb_toggle_btn.disabled = true
	if running:
		await client.stop_embedded_server()
	else:
		var resp: Dictionary = await client.start_embedded_server(_collect_emb_cfg())
		if not bool(resp.get("ok", false)):
			_emb_stats_label.text = "Error: " + str(resp.get("error", ""))
	_emb_toggle_btn.disabled = false


# --- Connect ---

func _connect_to(addr: String, password: String) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or addr.is_empty():
		return

	var active: Dictionary = state.get_active_profile() if state != null else {}
	var p_name := str(active.get("name", "GodotUser"))
	var uuid := str(active.get("uuid", ""))
	if not uuid.is_empty():
		await client.update_profile(uuid, {"lastServerAddr": addr})

	set_sidecar_status("Connecting to %s..." % addr, false)
	var resp: Dictionary = await client.connect_to_server(addr, p_name, password, uuid, -1, 2)
	if not bool(resp.get("ok", false)):
		var err_str := str(resp.get("error", "connect failed"))
		set_sidecar_status("Connect failed: " + err_str, true)
		if "password" in err_str.to_lower() or "密码" in err_str:
			_pwd_target_addr = addr
			_pwd_dlg_edit.text = ""
			_pwd_dlg.popup_centered(Vector2i(340, 120))
		return
	set_sidecar_status("Connected!", true)
