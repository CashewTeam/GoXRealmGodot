class_name MainMenu
extends Control

const UiTheme = preload("res://src/ui/UiTheme.gd")
const WorldsTabScript = preload("res://src/ui/menu/WorldsTab.gd")
const AvatarsTabScript = preload("res://src/ui/menu/AvatarsTab.gd")
const SocialTabScript = preload("res://src/ui/menu/SocialTab.gd")
const SettingsTabScript = preload("res://src/ui/menu/SettingsTab.gd")

signal initial_name_chosen(nickname: String)

signal local_vrm_selected(bytes: PackedByteArray, file_name: String)
signal video_settings_changed(settings: Dictionary)
signal menu_visibility_changed(is_open: bool)
signal xr_toggle_requested()
signal xr_locomotion_mode_selected(mode: int)
signal xr_calibrate_height_requested()
signal xr_passthrough_toggled(enabled: bool)

var _worlds_tab: WorldsTabScript = null
var _avatars_tab: AvatarsTabScript = null
var _social_tab: SocialTabScript = null
var _settings_tab: SettingsTabScript = null

var _tab_buttons: Dictionary = {}
var _tabs_map: Dictionary = {}
var _current_tab: String = "worlds"

var _announcements := preload("res://src/ui/menu/AnnouncementBar.gd").new()
var _nickname_dialog: ConfirmationDialog
var _profile_summary_lbl: Label = null
var _conn_summary_lbl: Label = null
var _back_world_btn: Button = null
var _leave_room_btn: Button = null
var _status_lbl: Label = null
var _sidecar_status_lbl: Label = null
var _world_ctrl: Node = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_bind_signals()
	if _world_ctrl != null:
		bind_world(_world_ctrl)
	select_tab("worlds")
	_refresh_topbar_summary()


func bind_world(wc: Node) -> void:
	_world_ctrl = wc
	if _worlds_tab != null:
		_worlds_tab.bind_world(wc)
	if _avatars_tab != null:
		_avatars_tab.bind_world(wc)
	if _settings_tab != null:
		_settings_tab.bind_world(wc)


func is_menu_open() -> bool:
	return visible


func has_open_modal() -> bool:
	var w_open := _worlds_tab != null and _worlds_tab.has_open_modal()
	var a_open := _avatars_tab != null and _avatars_tab.has_open_modal()
	var s_open := _settings_tab != null and _settings_tab.has_open_modal()
	return w_open or a_open or s_open or _announcements.has_open_modal() or is_instance_valid(_nickname_dialog)


func request_initial_name(error_message: String = "") -> String:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.54)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_profile_summary_lbl.hide()
	_nickname_dialog = ConfirmationDialog.new()
	_nickname_dialog.borderless = true
	_nickname_dialog.theme = UiTheme.build_dark_theme()
	_nickname_dialog.theme.set_constant("buttons_min_width", "AcceptDialog", 180)
	_nickname_dialog.theme.set_constant("buttons_min_height", "AcceptDialog", 44)
	_nickname_dialog.title = "设置昵称"
	_nickname_dialog.ok_button_text = "确认"
	_nickname_dialog.cancel_button_text = "使用默认昵称"
	_nickname_dialog.exclusive = true
	add_child(_nickname_dialog)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	_nickname_dialog.add_child(content)
	var title := Label.new()
	title.text = _nickname_dialog.title
	title.add_theme_font_size_override("font_size", 22)
	content.add_child(title)
	var hint := Label.new()
	hint.text = error_message if not error_message.is_empty() else "其他玩家会看到这个昵称。稍后可在「设置 → 角色配置」中修改。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 360
	hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	content.add_child(hint)
	var field := LineEdit.new()
	field.placeholder_text = "输入昵称"
	field.custom_minimum_size.y = 44
	content.add_child(field)
	var confirm := _nickname_dialog.get_ok_button()
	confirm.disabled = true
	UiTheme.style_primary_button(confirm)
	field.text_changed.connect(func(value: String) -> void:
		confirm.disabled = value.strip_edges().is_empty()
	)
	field.text_submitted.connect(func(value: String) -> void:
		if not value.strip_edges().is_empty():
			initial_name_chosen.emit(value.strip_edges())
	)
	_nickname_dialog.confirmed.connect(func() -> void: initial_name_chosen.emit(field.text.strip_edges()))
	_nickname_dialog.canceled.connect(func() -> void: initial_name_chosen.emit(""))
	_nickname_dialog.popup_centered(Vector2i(470, 200))
	field.grab_focus()
	var nickname: String = await initial_name_chosen
	_nickname_dialog.hide()
	_nickname_dialog.queue_free()
	_nickname_dialog = null
	shade.queue_free()
	_profile_summary_lbl.show()
	return nickname


func open_menu(tab_id: String = "") -> void:
	if not is_inside_tree():
		return
	if not tab_id.is_empty() and _tabs_map.has(tab_id):
		select_tab(tab_id)
	visible = true
	_refresh_topbar_summary()
	menu_visibility_changed.emit(true)


func close_menu() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null or not bool(state.session_connected):
		# Outside a room, main menu stays visible
		return
	if not visible:
		return
	visible = false
	menu_visibility_changed.emit(false)


func select_tab(tab_id: String) -> void:
	if not is_inside_tree() or not _tabs_map.has(tab_id):
		return
	_current_tab = tab_id
	for k in _tab_buttons.keys():
		UiTheme.style_menu_tab_button(_tab_buttons[k], str(k) == tab_id)
	for k in _tabs_map.keys():
		(_tabs_map[k] as Control).visible = (str(k) == tab_id)
	if tab_id == "worlds" and _worlds_tab != null:
		_worlds_tab.refresh()
	elif tab_id == "avatars" and _avatars_tab != null:
		_avatars_tab.refresh()
	elif tab_id == "social" and _social_tab != null:
		_social_tab.refresh()
	elif tab_id == "settings" and _settings_tab != null:
		_settings_tab.refresh()


func open_dm(peer_uuid: String, peer_name: String = "", server_id: String = "") -> void:
	open_menu("social")
	if _social_tab != null:
		await _social_tab.open_dm(peer_uuid, peer_name, server_id)


func refresh_all() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.transport != null:
		await client.get_profiles()
		await client.get_embedded_server_status()
		await client.get_bot_status()
		await client.get_connections()
		await client.get_friends()
		await client.get_dm_conversations()
	if _worlds_tab != null:
		_worlds_tab.refresh()
	if _avatars_tab != null:
		_avatars_tab.refresh()
	if _social_tab != null:
		_social_tab.refresh()
	if _settings_tab != null:
		_settings_tab.refresh()
	_refresh_topbar_summary()


func set_sidecar_status(msg: String, ready: bool = true) -> void:
	if _sidecar_status_lbl == null:
		return
	_sidecar_status_lbl.text = _display_message(msg)
	_sidecar_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED if ready else UiTheme.COL_DANGER)


func set_video_settings(settings: Dictionary) -> void:
	if _settings_tab != null:
		_settings_tab.set_video_settings(settings)


func refresh_xr_status() -> void:
	if _settings_tab != null:
		_settings_tab.refresh_xr_status()


func get_settings_tab() -> SettingsTabScript:
	return _settings_tab


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.COL_MENU_BG
	add_child(bg)

	var root_v := VBoxContainer.new()
	root_v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_v.add_theme_constant_override("separation", 0)
	add_child(root_v)

	# --- Top Bar ---
	var topbar := PanelContainer.new()
	topbar.custom_minimum_size = Vector2(0, 56)
	UiTheme.style_panel(topbar, UiTheme.COL_MENU_TOPBAR, UiTheme.COL_BORDER, 0, 14, 8)
	root_v.add_child(topbar)

	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 10)
	topbar.add_child(th)

	var brand_ic := TextureRect.new()
	brand_ic.custom_minimum_size = Vector2(28, 28)
	brand_ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	brand_ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var brand_tex: Texture2D = load("res://icon.svg")
	if brand_tex != null:
		brand_ic.texture = brand_tex
	th.add_child(brand_ic)

	var brand := Label.new()
	brand.text = "GoXRealm"
	brand.add_theme_font_size_override("font_size", 17)
	th.add_child(brand)

	var tab_defs := [
		["worlds", "世界"],
		["avatars", "角色"],
		["social", "社交"],
		["settings", "设置"],
	]
	for tdef in tab_defs:
		var tid := str(tdef[0])
		var btn := Button.new()
		btn.text = str(tdef[1])
		btn.custom_minimum_size = Vector2(78, 34)
		btn.add_theme_font_size_override("font_size", 17 if OS.has_feature("quest") else 13)
		var cap_t := tid
		btn.pressed.connect(func() -> void: select_tab(cap_t))
		th.add_child(btn)
		_tab_buttons[tid] = btn

	_announcements.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(_announcements)

	var summary_col := VBoxContainer.new()
	summary_col.add_theme_constant_override("separation", 1)
	summary_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	th.add_child(summary_col)

	_profile_summary_lbl = Label.new()
	_profile_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_profile_summary_lbl.clip_text = true
	summary_col.custom_minimum_size.x = 165 if OS.has_feature("quest") else 145
	_profile_summary_lbl.text = "玩家: --"
	_profile_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_profile_summary_lbl.add_theme_font_size_override("font_size", 15 if OS.has_feature("quest") else 12)
	summary_col.add_child(_profile_summary_lbl)

	_conn_summary_lbl = Label.new()
	_conn_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_conn_summary_lbl.clip_text = true
	_conn_summary_lbl.text = "已连接 0 台服务端"
	_conn_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_conn_summary_lbl.add_theme_font_size_override("font_size", 14 if OS.has_feature("quest") else 10)
	_conn_summary_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	summary_col.add_child(_conn_summary_lbl)

	_back_world_btn = Button.new()
	_back_world_btn.text = "返回世界 (ESC)"
	_back_world_btn.visible = false
	_back_world_btn.add_theme_font_size_override("font_size", 12)
	UiTheme.style_primary_button(_back_world_btn)
	_back_world_btn.pressed.connect(func() -> void: close_menu())
	th.add_child(_back_world_btn)

	_leave_room_btn = Button.new()
	_leave_room_btn.text = "离开房间"
	_leave_room_btn.visible = false
	_leave_room_btn.add_theme_font_size_override("font_size", 12)
	UiTheme.style_danger_button(_leave_room_btn)
	_leave_room_btn.pressed.connect(func() -> void:
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			await client.leave_room()
			await client.get_connections()
	)
	th.add_child(_leave_room_btn)

	# --- Body Tabs Container ---
	var body_stack := Control.new()
	body_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_v.add_child(body_stack)

	_worlds_tab = WorldsTabScript.new()
	_worlds_tab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_worlds_tab.status_feedback.connect(_set_feedback)
	_worlds_tab.open_embedded_settings_requested.connect(func() -> void:
		select_tab("settings")
		if _settings_tab != null:
			_settings_tab.select_section("embedded")
	)
	body_stack.add_child(_worlds_tab)
	_tabs_map["worlds"] = _worlds_tab

	_avatars_tab = AvatarsTabScript.new()
	_avatars_tab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_avatars_tab.visible = false
	_avatars_tab.local_vrm_selected.connect(func(b: PackedByteArray, fn: String) -> void:
		local_vrm_selected.emit(b, fn)
	)
	_avatars_tab.status_feedback.connect(_set_feedback)
	body_stack.add_child(_avatars_tab)
	_tabs_map["avatars"] = _avatars_tab

	_social_tab = SocialTabScript.new()
	_social_tab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_social_tab.visible = false
	_social_tab.status_feedback.connect(_set_feedback)
	body_stack.add_child(_social_tab)
	_tabs_map["social"] = _social_tab

	_settings_tab = SettingsTabScript.new()
	_settings_tab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_tab.visible = false
	_settings_tab.video_settings_changed.connect(func(s: Dictionary) -> void:
		video_settings_changed.emit(s)
	)
	_settings_tab.xr_toggle_requested.connect(func() -> void:
		xr_toggle_requested.emit()
	)
	_settings_tab.xr_locomotion_mode_selected.connect(func(mode: int) -> void:
		xr_locomotion_mode_selected.emit(mode)
	)
	_settings_tab.xr_calibrate_height_requested.connect(func() -> void:
		xr_calibrate_height_requested.emit()
	)
	_settings_tab.xr_passthrough_toggled.connect(func(enabled: bool) -> void:
		xr_passthrough_toggled.emit(enabled)
	)
	_settings_tab.announcement_requested.connect(_announcements.open_for_server)
	_settings_tab.status_feedback.connect(_set_feedback)
	body_stack.add_child(_settings_tab)
	_tabs_map["settings"] = _settings_tab

	# --- Footer Status Bar ---
	var footer := PanelContainer.new()
	footer.custom_minimum_size = Vector2(0, 30)
	UiTheme.style_panel(footer, UiTheme.COL_MENU_TOPBAR, UiTheme.COL_BORDER, 0, 14, 4)
	root_v.add_child(footer)

	var fh := HBoxContainer.new()
	fh.add_theme_constant_override("separation", 10)
	footer.add_child(fh)

	_status_lbl = Label.new()
	_status_lbl.text = "就绪"
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	fh.add_child(_status_lbl)

	_sidecar_status_lbl = Label.new()
	_sidecar_status_lbl.text = ""
	_sidecar_status_lbl.add_theme_font_size_override("font_size", 11)
	_sidecar_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	fh.add_child(_sidecar_status_lbl)


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	state.profiles_updated.connect(func(_s: Dictionary) -> void: _refresh_topbar_summary())
	_announcements.update_connections(state.server_connections)
	state.server_connections_updated.connect(_announcements.update_connections)
	state.server_connections_updated.connect(func(_c: Array) -> void: _refresh_topbar_summary())
	state.dm_conversations_updated.connect(func(_c: Array, _u: int) -> void: _refresh_topbar_summary())
	state.connected.connect(func(_w: Dictionary) -> void: _refresh_topbar_summary())
	state.room_left.connect(func(_r: String) -> void:
		_refresh_topbar_summary()
		open_menu("worlds")
	)
	state.disconnected.connect(func(_r: String) -> void:
		_refresh_topbar_summary()
		open_menu("worlds")
	)


func _display_message(msg: String) -> String:
	if not is_inside_tree():
		return msg
	var state := get_node_or_null("/root/AppState")
	return state.display_server_message(msg) if state != null else msg


func _set_feedback(msg: String, is_err: bool = false) -> void:
	if _status_lbl == null:
		return
	_status_lbl.text = _display_message(msg)
	_status_lbl.add_theme_color_override("font_color", UiTheme.COL_DANGER if is_err else UiTheme.COL_STATUS_ONLINE)


func _refresh_topbar_summary() -> void:
	if not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var prof: Dictionary = state.get_active_profile()
	var pname := str(prof.get("name", state.local_name))
	if _profile_summary_lbl != null:
		_profile_summary_lbl.text = "玩家: " + pname
	var conn_count := 0
	for c_var in state.server_connections:
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("state", "")) == "connected":
			conn_count += 1
	if _conn_summary_lbl != null:
		if bool(state.session_connected):
			var rname := str(state.room_name) if not str(state.room_name).is_empty() else "Public Lobby"
			_conn_summary_lbl.text = "已连接 %d 台服务端 · 在线房间: #%d %s" % [conn_count, int(state.room_id), rname]
		else:
			_conn_summary_lbl.text = "已连接 %d 台服务端 (后台保活)" % conn_count
	var in_room := bool(state.session_connected)
	if _back_world_btn != null:
		_back_world_btn.visible = in_room
	if _leave_room_btn != null:
		_leave_room_btn.visible = in_room
	var social_btn: Button = _tab_buttons.get("social", null)
	if social_btn != null:
		var unread := int(state.dm_total_unread)
		social_btn.text = "社交 (%d)" % unread if unread > 0 else "社交"
