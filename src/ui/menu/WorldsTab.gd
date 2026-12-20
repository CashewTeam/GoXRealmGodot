class_name WorldsTab
extends MarginContainer

const UiTheme = preload("res://src/ui/UiTheme.gd")
const AppStateScript = preload("res://src/autoload/AppState.gd")
const BuiltInDemoWorldRegistry = preload("res://src/world/BuiltInDemoWorldRegistry.gd")

signal status_feedback(msg: String, is_err: bool)
signal open_embedded_settings_requested()

const FILTER_ALL_SERVERS: String = "__all__"

var world_ctrl: Node = null

var _small_font_size := 14 if OS.has_feature("quest") else 11
var _split_box: HBoxContainer = null
var _left_col: PanelContainer = null
var _servers_scroll: ScrollContainer = null
var _servers_box: VBoxContainer = null
var _all_filter_btn: Button = null
var _emb_status_lbl: Label = null
var _emb_toggle_btn: Button = null

var _view_mode: String = "worlds" # "worlds" | "world_rooms" | "world_manage"
var _selected_world_server_id: String = ""
var _selected_world_id: String = ""
var _manage_server_id: String = ""
var _world_admin_auth_err: String = ""
var _world_admin_auth_busy: bool = false

var _back_btn: Button = null
var _sel_srv_title: Label = null
var _sel_srv_sub: Label = null
var _join_code_btn: Button = null
var _manage_worlds_btn: Button = null
var _add_world_btn: Button = null
var _refresh_rooms_btn: Button = null
var _create_room_btn: Button = null
var _manage_srv_bar: HBoxContainer = null
var _manage_srv_opt: OptionButton = null
var _upload_prog_panel: PanelContainer = null
var _upload_prog_lbl: Label = null
var _upload_prog_bar: ProgressBar = null
var _rooms_box: VBoxContainer = null

var _selected_server_id: String = FILTER_ALL_SERVERS
var _lan_servers: Array = []

# Dialogs
var _srv_dlg: AcceptDialog = null
var _srv_edit_id: String = ""
var _srv_name_edit: LineEdit = null
var _srv_host_edit: LineEdit = null
var _srv_port_spin: SpinBox = null
var _srv_pwd_edit: LineEdit = null
var _srv_auto_chk: CheckBox = null

# Invite Code Dialog
var _code_dlg: AcceptDialog = null
var _code_edit: LineEdit = null
var _code_srv_opt: OptionButton = null

# World Management Add/Edit/Delete Dialogs
var _world_dlg: AcceptDialog = null
var _world_dlg_srv_lbl: Label = null
var _world_name_edit: LineEdit = null
var _world_desc_edit: LineEdit = null
var _world_auto_room_chk: CheckBox = null
var _world_max_spin: SpinBox = null
var _world_layout_opt: OptionButton = null
var _world_radius_spin: SpinBox = null
var _world_usdz_edit: LineEdit = null
var _world_glb_edit: LineEdit = null
var _world_cover_edit: LineEdit = null
var _world_cover_preview: TextureRect = null
var _world_rot_x_spin: SpinBox = null
var _world_rot_y_spin: SpinBox = null
var _world_rot_z_spin: SpinBox = null
var _world_compat_lbl: Label = null
var _world_delete_dlg: ConfirmationDialog = null
var _world_usdz_fd: FileDialog = null
var _world_glb_fd: FileDialog = null
var _world_cover_fd: FileDialog = null
var _world_editing_server_id: String = ""
var _world_editing_id: String = ""
var _world_editing_orig_asset_hash: String = ""
var _world_editing_orig_glb_hash: String = ""
var _world_editing_orig_cover_hash: String = ""
var _world_editing_clear_glb: bool = false
var _world_editing_clear_cover: bool = false
var _world_deleting_server_id: String = ""
var _world_deleting_id: String = ""
var _world_deleting_name: String = ""

var _room_dlg: AcceptDialog = null
var _room_server_opt: OptionButton = null
var _room_world_catalog_box: VBoxContainer = null
var _room_world_catalog_opt: OptionButton = null
var _room_visibility_opt: OptionButton = null
var _room_start_emb_btn: Button = null
var _room_srv_hint_lbl: Label = null
var _room_name_edit: LineEdit = null
var _room_max_spin: SpinBox = null
var _room_layout_opt: OptionButton = null
var _room_radius_box: VBoxContainer = null
var _room_radius_spin: SpinBox = null
var _room_world_opt: OptionButton = null
var _room_world_desc_lbl: Label = null
var _room_usd_card: PanelContainer = null
var _room_usdz_edit: LineEdit = null
var _room_glb_edit: LineEdit = null
var _room_usd_compat_lbl: Label = null
var _room_rot_x_spin: SpinBox = null
var _room_rot_y_spin: SpinBox = null
var _room_rot_z_spin: SpinBox = null
var _room_local_ext_card: PanelContainer = null
var _room_local_ext_title_lbl: Label = null
var _room_cover_edit: LineEdit = null
var _room_cover_preview: TextureRect = null
var _room_persistent_chk: CheckBox = null
var _room_auto_join_chk: CheckBox = null
var _room_delete_btn: Button = null
var _room_delete_dlg: ConfirmationDialog = null
var _room_usdz_fd: FileDialog = null
var _room_glb_fd: FileDialog = null
var _room_cover_fd: FileDialog = null

var _preselected_world_id_for_room: String = ""
var _editing_server_id: String = ""
var _editing_room_id: int = -1
var _editing_is_builtin_demo: bool = false
var _deleting_server_id: String = ""
var _deleting_room_id: int = -1
var _deleting_room_name: String = ""
var _deleting_is_builtin_demo: bool = false
var _editing_orig_usdz_path: String = ""
var _editing_orig_usdz_hash: String = ""
var _editing_orig_glb_path: String = ""
var _editing_orig_glb_hash: String = ""
var _editing_orig_cover_path: String = ""
var _editing_orig_cover_hash: String = ""
var _editing_clear_glb: bool = false

var _lan_dlg: AcceptDialog = null
var _lan_list_box: VBoxContainer = null
var _lan_status_lbl: Label = null

var _pwd_dlg: AcceptDialog = null
var _pwd_prompt_lbl: Label = null
var _pwd_input_edit: LineEdit = null
var _pending_pwd_action: Dictionary = {}


func _ready() -> void:
	add_theme_constant_override("margin_left", 14)
	add_theme_constant_override("margin_right", 14)
	add_theme_constant_override("margin_top", 12)
	add_theme_constant_override("margin_bottom", 12)
	_build_ui()
	_build_dialogs()
	_bind_signals()
	resized.connect(_apply_responsive)
	call_deferred("_apply_responsive")
	call_deferred("refresh")


func bind_world(wc: Node) -> void:
	world_ctrl = wc


func has_open_modal() -> bool:
	return (_srv_dlg != null and _srv_dlg.visible) \
		or (_room_dlg != null and _room_dlg.visible) \
		or (_room_delete_dlg != null and _room_delete_dlg.visible) \
		or (_code_dlg != null and _code_dlg.visible) \
		or (_world_dlg != null and _world_dlg.visible) \
		or (_world_delete_dlg != null and _world_delete_dlg.visible) \
		or (_lan_dlg != null and _lan_dlg.visible) \
		or (_pwd_dlg != null and _pwd_dlg.visible) \
		or (_room_usdz_fd != null and _room_usdz_fd.visible) \
		or (_room_glb_fd != null and _room_glb_fd.visible) \
		or (_room_cover_fd != null and _room_cover_fd.visible) \
		or (_world_usdz_fd != null and _world_usdz_fd.visible) \
		or (_world_glb_fd != null and _world_glb_fd.visible) \
		or (_world_cover_fd != null and _world_cover_fd.visible)


func _apply_responsive() -> void:
	if _left_col != null:
		var compact := size.x > 0.0 and size.x < 1040.0
		_left_col.custom_minimum_size = Vector2(240.0 if compact else 285.0, 0.0)


func _build_ui() -> void:
	_split_box = HBoxContainer.new()
	_split_box.add_theme_constant_override("separation", 12)
	add_child(_split_box)

	# --- Left Column: Server List & Local Embedded Server Launcher ---
	_left_col = PanelContainer.new()
	_left_col.custom_minimum_size = Vector2(285, 0)
	_left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(_left_col, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 10, 10)
	_split_box.add_child(_left_col)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	_left_col.add_child(lv)

	var srv_hdr := HBoxContainer.new()
	srv_hdr.add_theme_constant_override("separation", 6)
	lv.add_child(srv_hdr)
	var srv_lbl := Label.new()
	srv_lbl.text = "已连接服务端"
	srv_lbl.add_theme_font_size_override("font_size", 14)
	srv_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srv_hdr.add_child(srv_lbl)

	var add_srv_btn := Button.new()
	add_srv_btn.text = "+ 添加"
	add_srv_btn.add_theme_font_size_override("font_size", _small_font_size)
	UiTheme.style_primary_button(add_srv_btn)
	add_srv_btn.pressed.connect(func() -> void: _open_server_dialog({}))
	srv_hdr.add_child(add_srv_btn)

	var scan_btn := Button.new()
	scan_btn.text = "LAN 扫描"
	scan_btn.add_theme_font_size_override("font_size", _small_font_size)
	scan_btn.pressed.connect(_on_scan_lan_pressed)
	srv_hdr.add_child(scan_btn)

	_servers_scroll = ScrollContainer.new()
	_servers_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_servers_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(_servers_scroll)

	_servers_box = VBoxContainer.new()
	_servers_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_servers_box.add_theme_constant_override("separation", 6)
	_servers_scroll.add_child(_servers_box)

	# Local Embedded Server Launcher Card
	var emb_card := PanelContainer.new()
	UiTheme.style_panel(emb_card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER_STRONG, 9, 10, 8)
	lv.add_child(emb_card)
	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 6)
	emb_card.add_child(ev)

	var eh := HBoxContainer.new()
	eh.add_theme_constant_override("separation", 6)
	ev.add_child(eh)
	var e_title := Label.new()
	e_title.text = "本地服务器"
	e_title.add_theme_font_size_override("font_size", 13)
	e_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	eh.add_child(e_title)

	var e_cfg_btn := Button.new()
	e_cfg_btn.text = "设置"
	e_cfg_btn.add_theme_font_size_override("font_size", _small_font_size)
	e_cfg_btn.pressed.connect(func() -> void: open_embedded_settings_requested.emit())
	eh.add_child(e_cfg_btn)

	_emb_status_lbl = Label.new()
	_emb_status_lbl.text = "未启动 · 默认端口 25545"
	_emb_status_lbl.add_theme_font_size_override("font_size", _small_font_size)
	_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_emb_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ev.add_child(_emb_status_lbl)

	_emb_toggle_btn = Button.new()
	_emb_toggle_btn.text = "启动本地服务器"
	_emb_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_emb_toggle_btn.add_theme_font_size_override("font_size", 15 if OS.has_feature("quest") else 12)
	UiTheme.style_primary_button(_emb_toggle_btn)
	_emb_toggle_btn.pressed.connect(_on_toggle_embedded_pressed)
	ev.add_child(_emb_toggle_btn)

	# --- Right Column: Active Room Controls + Server Room Browser ---
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(right_panel, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 12, 10)
	_split_box.add_child(right_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	right_panel.add_child(rv)

	# Selected Server / World Header + Actions
	var rh := HBoxContainer.new()
	rh.add_theme_constant_override("separation", 8)
	rv.add_child(rh)

	_back_btn = Button.new()
	_back_btn.text = "← 返回世界"
	_back_btn.visible = false
	_back_btn.pressed.connect(func() -> void: show_worlds_list())
	rh.add_child(_back_btn)

	var rt_col := VBoxContainer.new()
	rt_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt_col.add_theme_constant_override("separation", 2)
	rh.add_child(rt_col)

	_sel_srv_title = Label.new()
	_sel_srv_title.text = "世界列表"
	_sel_srv_title.add_theme_font_size_override("font_size", 15)
	_sel_srv_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	rt_col.add_child(_sel_srv_title)

	_sel_srv_sub = Label.new()
	_sel_srv_sub.text = "点击任意世界查看公开/好友私密房间，或在世界管理中添加 3D 世界"
	_sel_srv_sub.add_theme_font_size_override("font_size", _small_font_size)
	_sel_srv_sub.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_sel_srv_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	rt_col.add_child(_sel_srv_sub)

	_join_code_btn = Button.new()
	_join_code_btn.text = "🔑 联机码"
	_join_code_btn.pressed.connect(func() -> void: open_invite_code_dialog())
	rh.add_child(_join_code_btn)

	_manage_worlds_btn = Button.new()
	_manage_worlds_btn.text = "⚙ 世界管理"
	_manage_worlds_btn.pressed.connect(func() -> void: open_world_management())
	rh.add_child(_manage_worlds_btn)

	_add_world_btn = Button.new()
	_add_world_btn.text = "+ 添加 3D 世界"
	_add_world_btn.visible = false
	UiTheme.style_primary_button(_add_world_btn)
	_add_world_btn.pressed.connect(func() -> void: _open_world_dialog({}))
	rh.add_child(_add_world_btn)

	_refresh_rooms_btn = Button.new()
	_refresh_rooms_btn.text = "刷新"
	_refresh_rooms_btn.pressed.connect(_on_refresh_selected_rooms)
	rh.add_child(_refresh_rooms_btn)

	_create_room_btn = Button.new()
	_create_room_btn.text = "+ 新建房间"
	UiTheme.style_primary_button(_create_room_btn)
	_create_room_btn.pressed.connect(_open_create_room_dialog)
	rh.add_child(_create_room_btn)

	# Manageable Server Picker Bar (visible in world_manage mode)
	_manage_srv_bar = HBoxContainer.new()
	_manage_srv_bar.visible = false
	_manage_srv_bar.add_theme_constant_override("separation", 8)
	rv.add_child(_manage_srv_bar)
	var ms_lbl := Label.new()
	ms_lbl.text = "管理目标服务器:"
	ms_lbl.add_theme_font_size_override("font_size", 12)
	_manage_srv_bar.add_child(ms_lbl)
	_manage_srv_opt = OptionButton.new()
	_manage_srv_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_manage_srv_opt.item_selected.connect(func(idx: int) -> void:
		if idx >= 0 and idx < _manage_srv_opt.item_count:
			_manage_server_id = str(_manage_srv_opt.get_item_metadata(idx))
			_render_rooms()
	)
	_manage_srv_bar.add_child(_manage_srv_opt)

	# Upload progress panel (remote admin world upload)
	_upload_prog_panel = PanelContainer.new()
	_upload_prog_panel.visible = false
	UiTheme.style_panel(_upload_prog_panel, Color(0.10, 0.24, 0.32, 0.85), UiTheme.COL_ACCENT, 8, 10, 7)
	rv.add_child(_upload_prog_panel)
	var upv := VBoxContainer.new()
	upv.add_theme_constant_override("separation", 4)
	_upload_prog_panel.add_child(upv)
	_upload_prog_lbl = Label.new()
	_upload_prog_lbl.text = "正在上传世界资源..."
	_upload_prog_lbl.add_theme_font_size_override("font_size", 11)
	_upload_prog_lbl.add_theme_color_override("font_color", Color("#9bf3ff"))
	upv.add_child(_upload_prog_lbl)
	_upload_prog_bar = ProgressBar.new()
	_upload_prog_bar.min_value = 0.0
	_upload_prog_bar.max_value = 100.0
	_upload_prog_bar.custom_minimum_size = Vector2(0, 10)
	upv.add_child(_upload_prog_bar)

	rv.add_child(HSeparator.new())

	var rooms_scroll := ScrollContainer.new()
	rooms_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rooms_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(rooms_scroll)

	_rooms_box = VBoxContainer.new()
	_rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rooms_box.add_theme_constant_override("separation", 8)
	rooms_scroll.add_child(_rooms_box)


func _build_dialogs() -> void:
	# Add/Edit Server Dialog
	_srv_dlg = AcceptDialog.new()
	_srv_dlg.title = "添加 / 编辑服务器"
	_srv_dlg.ok_button_text = "保存"
	_srv_dlg.confirmed.connect(_on_server_dialog_confirmed)
	add_child(_srv_dlg)
	var sv := VBoxContainer.new()
	sv.custom_minimum_size = Vector2(360, 0)
	sv.add_theme_constant_override("separation", 8)
	_srv_dlg.add_child(sv)
	_srv_name_edit = _add_labeled_edit(sv, "服务器备注名:", "例如: 工作室主机")
	_srv_host_edit = _add_labeled_edit(sv, "主机地址 (Host / IP):", "127.0.0.1")
	var port_lbl := Label.new()
	port_lbl.text = "端口:"
	port_lbl.add_theme_font_size_override("font_size", 12)
	sv.add_child(port_lbl)
	_srv_port_spin = SpinBox.new()
	_srv_port_spin.min_value = 1
	_srv_port_spin.max_value = 65535
	_srv_port_spin.value = 25545
	sv.add_child(_srv_port_spin)
	_srv_pwd_edit = _add_labeled_edit(sv, "房间密码 (可选):", "")
	_srv_pwd_edit.secret = true
	_srv_auto_chk = CheckBox.new()
	_srv_auto_chk.text = "启动客户端后自动保持连接"
	_srv_auto_chk.button_pressed = true
	sv.add_child(_srv_auto_chk)
	if OS.has_feature("quest"):
		_srv_host_edit.placeholder_text = "例如 192.168.1.100"

	# Create Room Dialog (Grouped Card Composer + Local USDZ/GLB/Cover Import)
	_build_create_room_dialog()
	_build_invite_code_dialog()
	_build_world_management_dialogs()

	# LAN Discovery Dialog
	_lan_dlg = AcceptDialog.new()
	_lan_dlg.title = "局域网服务器发现"
	_lan_dlg.ok_button_text = "关闭"
	add_child(_lan_dlg)
	var lv := VBoxContainer.new()
	lv.custom_minimum_size = Vector2(440, 280)
	lv.add_theme_constant_override("separation", 8)
	_lan_dlg.add_child(lv)
	_lan_status_lbl = Label.new()
	_lan_status_lbl.text = "正在扫描局域网..."
	lv.add_child(_lan_status_lbl)
	var lscr := ScrollContainer.new()
	lscr.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(lscr)
	_lan_list_box = VBoxContainer.new()
	_lan_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_list_box.add_theme_constant_override("separation", 6)
	lscr.add_child(_lan_list_box)

	# Password Prompt Dialog
	_pwd_dlg = AcceptDialog.new()
	_pwd_dlg.title = "输入服务器密码"
	_pwd_dlg.ok_button_text = "确定"
	_pwd_dlg.confirmed.connect(_on_password_confirmed)
	add_child(_pwd_dlg)
	var pv := VBoxContainer.new()
	pv.custom_minimum_size = Vector2(320, 0)
	pv.add_theme_constant_override("separation", 8)
	_pwd_dlg.add_child(pv)
	_pwd_prompt_lbl = Label.new()
	_pwd_prompt_lbl.text = "该服务器启用了连接密码："
	_pwd_prompt_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(_pwd_prompt_lbl)
	_pwd_input_edit = LineEdit.new()
	_pwd_input_edit.secret = true
	_pwd_input_edit.placeholder_text = "请输入密码..."
	_pwd_input_edit.text_submitted.connect(func(_t: String) -> void:
		_pwd_dlg.hide()
		_on_password_confirmed()
	)
	pv.add_child(_pwd_input_edit)


func _add_labeled_edit(parent: VBoxContainer, lbl_text: String, placeholder: String) -> LineEdit:
	var l := Label.new()
	l.text = lbl_text
	l.add_theme_font_size_override("font_size", 12)
	parent.add_child(l)
	var le := LineEdit.new()
	le.placeholder_text = placeholder
	parent.add_child(le)
	return le


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	state.server_connections_updated.connect(func(_c: Array) -> void:
		_render_all()
		if _room_dlg != null and _room_dlg.visible:
			_repopulate_create_room_servers(true)
			_sync_create_room_form_state()
	)
	state.server_rooms_updated.connect(func(sid: String, _r: Array) -> void:
		if _room_dlg != null and _room_dlg.visible and _editing_room_id > 0 and _editing_server_id == sid:
			var still_exists := false
			for rm_var in _r:
				if typeof(rm_var) == TYPE_DICTIONARY and int((rm_var as Dictionary).get("roomId", -1)) == _editing_room_id:
					still_exists = true
					break
			if not still_exists:
				_room_dlg.hide()
				_reset_room_edit_state()
				status_feedback.emit("该房间已被删除或已因空闲自动销毁", false)
		_render_servers()
		if _selected_server_id == FILTER_ALL_SERVERS or sid == _selected_server_id or _selected_server_id.is_empty():
			_render_rooms()
	)
	state.server_worlds_updated.connect(func(_sid: String, _w: Array) -> void:
		_render_servers()
		_render_rooms()
	)
	state.world_upload_progress_updated.connect(func(ev: Dictionary) -> void:
		_render_upload_progress(ev)
	)
	state.embedded_status_updated.connect(func(_st: Dictionary) -> void:
		_render_embedded_status()
		if _room_dlg != null and _room_dlg.visible:
			_sync_create_room_form_state()
	)
	state.profiles_updated.connect(func(_s: Dictionary) -> void: _render_all())
	state.connected.connect(func(_w: Dictionary) -> void: _render_all())
	state.room_left.connect(func(_r: String) -> void: _render_all())
	state.disconnected.connect(func(_r: String) -> void: _render_all())
	state.room_switched.connect(func(_e: Dictionary) -> void: _render_rooms())


func refresh() -> void:
	if not is_inside_tree():
		return
	_render_all()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.transport != null:
		await client.get_connections()
		if not is_inside_tree():
			return
		await _refresh_rooms_for_selection(client)


func _refresh_rooms_for_selection(client: Node) -> Dictionary:
	if _selected_server_id == FILTER_ALL_SERVERS or _selected_server_id.is_empty():
		var conns := _get_connected_connections()
		var last_resp: Dictionary = {"ok": true}
		for c_var in conns:
			var c: Dictionary = c_var
			var sid := str(c.get("id", ""))
			if sid.is_empty():
				continue
			await client.get_server_worlds(sid)
			var resp: Dictionary = await client.get_server_rooms(sid)
			if not is_inside_tree():
				return resp
			if not bool(resp.get("ok", false)):
				last_resp = resp
		return last_resp
	await client.get_server_worlds(_selected_server_id)
	return await client.get_server_rooms(_selected_server_id)


func _get_rooms_for_conn(conn: Dictionary, state: Node) -> Array:
	var sid := str(conn.get("id", ""))
	if state != null and not sid.is_empty() and state.server_rooms_by_id.has(sid):
		var cached: Variant = state.server_rooms_by_id[sid]
		if typeof(cached) == TYPE_ARRAY:
			return cached
	if typeof(conn.get("rooms", null)) == TYPE_ARRAY:
		return conn["rooms"]
	return []


func _get_connected_connections() -> Array:
	var out: Array = []
	for c_var in _get_effective_connections():
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("state", "")) == "connected":
			out.append(c_var)
	return out


func _get_effective_connections() -> Array:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return []
	if not state.server_connections.is_empty():
		return state.server_connections
	# Fallback to saved servers from profile store before first connections poll returns
	var saved: Variant = state.profile_store.get("servers", [])
	var out: Array = []
	if typeof(saved) == TYPE_ARRAY:
		for s_var in saved:
			if typeof(s_var) == TYPE_DICTIONARY:
				var s: Dictionary = s_var
				var h := str(s.get("host", "127.0.0.1"))
				var p := int(s.get("port", 25545))
				out.append({
					"id": str(s.get("id", "")),
					"name": str(s.get("name", h)),
					"host": h,
					"port": p,
					"addr": "%s:%d" % [h, p],
					"autoConnect": bool(s.get("autoConnect", true)),
					"hasPassword": not str(s.get("password", "")).is_empty(),
					"isEmbedded": false,
					"isAdmin": false,
					"state": "disconnected",
					"inRoom": false,
					"rooms": state.server_rooms_by_id.get(str(s.get("id", "")), []),
				})
	return out


func _find_conn(sid: String) -> Dictionary:
	for c_var in _get_effective_connections():
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == sid:
			return c_var as Dictionary
	return {}


func _render_all() -> void:
	if not is_inside_tree():
		return
	_ensure_selected_server()
	_render_embedded_status()
	_render_servers()
	_render_rooms()


func _ensure_selected_server() -> void:
	if _selected_server_id.is_empty() or _selected_server_id == FILTER_ALL_SERVERS:
		_selected_server_id = FILTER_ALL_SERVERS
		return
	var conns := _get_effective_connections()
	for c_var in conns:
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == _selected_server_id:
			return
	_selected_server_id = FILTER_ALL_SERVERS


func _render_embedded_status() -> void:
	if not is_inside_tree() or _emb_status_lbl == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var st: Dictionary = state.embedded_status
	var running := bool(st.get("running", false))
	var cfg: Dictionary = st.get("config", {}) if typeof(st.get("config")) == TYPE_DICTIONARY else {}
	if running:
		var port := int(st.get("port", 25545))
		var sname := str(cfg.get("serverName", "本地服务器"))
		_emb_status_lbl.text = "● 运行中: %s (:%d)" % [sname, port]
		if OS.has_feature("quest"):
			var address: String = state.get_embedded_lan_address()
			if not address.is_empty():
				_emb_status_lbl.text = "● 运行中 · " + address
		_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
		_emb_status_lbl.tooltip_text = ""
		_emb_toggle_btn.text = "停止本地服务器"
		UiTheme.style_danger_button(_emb_toggle_btn)
	else:
		var port := int(cfg.get("port", 25545))
		var auto_txt := " · 自动开启" if bool(cfg.get("autoStart", false)) else ""
		_emb_status_lbl.text = "未启动 · 端口 :%d%s" % [port, auto_txt]
		_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_emb_status_lbl.tooltip_text = str(st.get("lastError", ""))
		_emb_toggle_btn.text = "启动本地服务器"
		UiTheme.style_primary_button(_emb_toggle_btn)


func _render_servers() -> void:
	if _servers_box == null:
		return
	for ch in _servers_box.get_children():
		_servers_box.remove_child(ch)
		ch.queue_free()
	_all_filter_btn = null

	var state := get_node_or_null("/root/AppState")
	var conns := _get_effective_connections()
	var connected_conns := _get_connected_connections()
	var total_rooms := 0
	var total_worlds := 0
	for cc_var in connected_conns:
		var cc_d: Dictionary = cc_var
		total_rooms += _get_rooms_for_conn(cc_d, state).size()
		if state != null:
			total_worlds += state.get_effective_worlds_for_conn(cc_d).size()

	# Always render "所有" filter at top of server list
	var is_all_sel := (_selected_server_id == FILTER_ALL_SERVERS)
	var all_card := PanelContainer.new()
	UiTheme.style_panel(all_card, UiTheme.COL_MENU_CARD_ACTIVE if is_all_sel else UiTheme.COL_MENU_CARD, UiTheme.COL_ACCENT if is_all_sel else UiTheme.COL_BORDER, 8, 10, 8)
	_servers_box.add_child(all_card)

	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 4)
	all_card.add_child(av)

	var atop := HBoxContainer.new()
	atop.add_theme_constant_override("separation", 6)
	av.add_child(atop)
	atop.add_child(UiTheme.make_status_dot(9, UiTheme.COL_STATUS_ONLINE if not connected_conns.is_empty() else UiTheme.COL_STATUS_OFFLINE))

	_all_filter_btn = Button.new()
	_all_filter_btn.text = "所有"
	_all_filter_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_all_filter_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_nav_button(_all_filter_btn, is_all_sel)
	_all_filter_btn.pressed.connect(func() -> void: _select_server(FILTER_ALL_SERVERS))
	atop.add_child(_all_filter_btn)

	var asub := Label.new()
	if connected_conns.is_empty():
		asub.text = "暂无已连接服务端"
	else:
		asub.text = "%d 台已连接 · %d 世界 · %d 房" % [connected_conns.size(), total_worlds, total_rooms]
	asub.add_theme_font_size_override("font_size", _small_font_size)
	asub.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	asub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	av.add_child(asub)

	if conns.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "暂无已保存服务器。\n点击「+ 添加」或「启动本地服务器」。"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 15 if OS.has_feature("quest") else 12)
		empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_servers_box.add_child(empty_lbl)
		return

	for c_var in conns:
		if typeof(c_var) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = c_var
		var sid := str(c.get("id", ""))
		var is_sel := (sid == _selected_server_id)
		var st_str := str(c.get("state", "disconnected"))
		var is_emb := bool(c.get("isEmbedded", false))
		var in_room: bool = bool(c.get("inRoom", false)) or (state != null and bool(state.session_connected) and state.active_server_id == sid)

		var card := PanelContainer.new()
		var bg := UiTheme.COL_MENU_CARD_ACTIVE if is_sel else UiTheme.COL_MENU_CARD
		var brd := UiTheme.COL_ACCENT if is_sel else UiTheme.COL_BORDER
		UiTheme.style_panel(card, bg, brd, 8, 10, 8)
		_servers_box.add_child(card)

		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 4)
		card.add_child(cv)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 6)
		cv.add_child(top)

		var dot_col := UiTheme.COL_STATUS_OFFLINE
		if in_room:
			dot_col = UiTheme.COL_STATUS_IN_ROOM
		elif st_str == "connected":
			dot_col = UiTheme.COL_STATUS_ONLINE
		elif st_str == "connecting" or st_str == "reconnecting":
			dot_col = UiTheme.COL_ORANGE
		elif st_str == "error":
			dot_col = UiTheme.COL_DANGER
		top.add_child(UiTheme.make_status_dot(9, dot_col))

		var name_btn := Button.new()
		name_btn.text = ("[公共] " if sid.begins_with("public-") else "") + str(c.get("name", c.get("addr", sid)))
		name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_btn.clip_text = true
		name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiTheme.style_nav_button(name_btn, is_sel)
		var cap_sid := sid
		name_btn.pressed.connect(func() -> void: _select_server(cap_sid))
		top.add_child(name_btn)

		var conn_btn := Button.new()
		conn_btn.add_theme_font_size_override("font_size", _small_font_size)
		if st_str == "connected":
			conn_btn.text = "断开"
			conn_btn.pressed.connect(func() -> void:
				var client := get_node_or_null("/root/BridgeClient")
				if client != null:
					await client.disconnect_server_conn(cap_sid)
			)
		else:
			conn_btn.text = "连接"
			UiTheme.style_primary_button(conn_btn)
			var cap_c := c
			conn_btn.pressed.connect(func() -> void: await _connect_server_item(cap_c))
		top.add_child(conn_btn)

		var sub := Label.new()
		var rooms_arr := _get_rooms_for_conn(c, state)
		var rtt := int(c.get("rttMs", -1))
		var status_txt := "离线"
		if in_room:
			status_txt = "正在房间: " + str(c.get("roomName", "#%d" % int(c.get("roomId", 0))))
		elif st_str == "connected":
			var worlds_cnt: int = state.get_effective_worlds_for_conn(c).size() if state != null else 0
			status_txt = "在线 · %d世界 · %d房%s" % [worlds_cnt, rooms_arr.size(), (" · %dms" % rtt) if rtt >= 0 else ""]
		elif st_str == "connecting":
			status_txt = "正在连接..."
		elif st_str == "reconnecting":
			status_txt = "断线重连中..."
		elif st_str == "error":
			var lerr := str(c.get("lastError", "连接失败"))
			status_txt = "错误: " + lerr
		var prefix := "[本地] " if is_emb else ("[管理员] " if bool(c.get("isAdmin", false)) else "")
		sub.text = "%s%s · %s" % [prefix, str(c.get("addr", "")), status_txt]
		sub.add_theme_font_size_override("font_size", _small_font_size)
		sub.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		cv.add_child(sub)


func show_worlds_list() -> void:
	_view_mode = "worlds"
	_selected_world_server_id = ""
	_selected_world_id = ""
	_render_rooms()


func open_world_rooms(server_id: String, world_id: String) -> void:
	_selected_world_server_id = server_id
	_selected_world_id = world_id if not world_id.is_empty() else AppStateScript.BUILT_IN_XR_WORLD_ID
	_view_mode = "world_rooms"
	_render_rooms()


func open_world_management(server_id: String = "") -> void:
	if not server_id.is_empty():
		_manage_server_id = server_id
	elif _selected_server_id != FILTER_ALL_SERVERS and not _selected_server_id.is_empty():
		_manage_server_id = _selected_server_id
	_view_mode = "world_manage"
	_render_rooms()


func _render_upload_progress(ev: Dictionary) -> void:
	if _upload_prog_panel == null:
		return
	var stage := str(ev.get("stage", "")).strip_edges()
	var fname := str(ev.get("fileName", "")).strip_edges()
	if stage.is_empty() and fname.is_empty():
		_upload_prog_panel.visible = false
		return
	var sent := int(ev.get("sentBytes", 0))
	var total := int(ev.get("totalBytes", 0))
	var pct := float(ev.get("progress", 0.0)) * 100.0
	if total > 0 and pct <= 0.0:
		pct = clampf(float(sent) * 100.0 / float(total), 0.0, 100.0)
	var stage_lbl := "准备上传"
	match stage:
		"asset":
			stage_lbl = "上传主模型"
		"glb":
			stage_lbl = "上传配套 GLB"
		"cover":
			stage_lbl = "上传封面图"
	_upload_prog_lbl.text = "%s · %s (%.0f%%)" % [stage_lbl, fname, pct]
	_upload_prog_bar.value = clampf(pct, 2.0, 100.0)
	_upload_prog_panel.visible = true


func _can_manage_conn(c: Dictionary) -> bool:
	if c.is_empty():
		return false
	if str(c.get("state", "")) != "connected":
		return false
	var sid := str(c.get("id", ""))
	if bool(c.get("isEmbedded", false)) or sid == "__embedded__":
		return true
	if c.has("canManageWorlds"):
		return bool(c.get("canManageWorlds", false))
	if bool(c.get("adminPasswordEnabled", false)):
		return bool(c.get("worldAdminUnlocked", false))
	return bool(c.get("isAdmin", false))


func _needs_world_admin_auth(c: Dictionary) -> bool:
	if c.is_empty() or str(c.get("state", "")) != "connected":
		return false
	var sid := str(c.get("id", ""))
	if bool(c.get("isEmbedded", false)) or sid == "__embedded__":
		return false
	return bool(c.get("adminPasswordEnabled", false)) and not bool(c.get("worldAdminUnlocked", false))


func _get_manageable_connections() -> Array:
	var out: Array = _get_connected_connections()
	out.sort_custom(func(a_var: Variant, b_var: Variant) -> bool:
		var a: Dictionary = a_var as Dictionary
		var b: Dictionary = b_var as Dictionary
		var a_emb := bool(a.get("isEmbedded", false)) or str(a.get("id", "")) == "__embedded__"
		var b_emb := bool(b.get("isEmbedded", false)) or str(b.get("id", "")) == "__embedded__"
		if a_emb != b_emb:
			return a_emb
		var a_can := _can_manage_conn(a)
		var b_can := _can_manage_conn(b)
		if a_can != b_can:
			return a_can
		var a_need := _needs_world_admin_auth(a)
		var b_need := _needs_world_admin_auth(b)
		if a_need != b_need:
			return a_need
		return str(a.get("name", "")) < str(b.get("name", ""))
	)
	return out


func _get_rooms_for_world(conn: Dictionary, world_id: String, state: Node) -> Array:
	var all_rooms := _get_rooms_for_conn(conn, state)
	var norm_wid := world_id.strip_edges()
	if norm_wid.is_empty():
		norm_wid = AppStateScript.BUILT_IN_XR_WORLD_ID
	var out: Array = []
	for r_var in all_rooms:
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var rwid := AppStateScript.resolve_room_world_id(r)
		if rwid == norm_wid:
			out.append(r)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_lob := int(a.get("roomId", 0)) == 0
		var b_lob := int(b.get("roomId", 0)) == 0
		if a_lob != b_lob:
			return a_lob
		var a_priv := AppStateScript.normalize_room_visibility(a.get("visibility", "public")) == AppStateScript.ROOM_VISIBILITY_PRIVATE
		var b_priv := AppStateScript.normalize_room_visibility(b.get("visibility", "public")) == AppStateScript.ROOM_VISIBILITY_PRIVATE
		if a_priv != b_priv:
			return not a_priv
		return int(a.get("roomId", 0)) < int(b.get("roomId", 0))
	)
	return out


func _render_rooms() -> void:
	if not is_inside_tree() or _rooms_box == null:
		return
	for ch in _rooms_box.get_children():
		_rooms_box.remove_child(ch)
		ch.queue_free()

	var state := get_node_or_null("/root/AppState")
	if _back_btn != null:
		_back_btn.visible = (_view_mode != "worlds")
	if _manage_srv_bar != null:
		_manage_srv_bar.visible = (_view_mode == "world_manage")
	if _join_code_btn != null:
		_join_code_btn.visible = (_view_mode != "world_manage")
	if _manage_worlds_btn != null:
		_manage_worlds_btn.visible = (_view_mode == "worlds")
	if _add_world_btn != null:
		_add_world_btn.visible = (_view_mode == "world_manage")
	if _create_room_btn != null:
		_create_room_btn.visible = (_view_mode != "world_manage")
		_create_room_btn.text = "+ 在此开房" if _view_mode == "world_rooms" else "+ 新建房间"

	if _view_mode == "world_manage":
		_render_world_management_view(state)
		return
	if _view_mode == "world_rooms":
		_render_world_detail_rooms_view(state)
		return
	_render_worlds_list_view(state)


func _render_worlds_list_view(state: Node) -> void:
	var target_conns: Array = []
	if _selected_server_id == FILTER_ALL_SERVERS or _selected_server_id.is_empty():
		target_conns = _get_connected_connections()
	else:
		var sel := _find_conn(_selected_server_id)
		if not sel.is_empty() and str(sel.get("state", "")) == "connected":
			target_conns = [sel]

	var items: Array = []
	for c_var in target_conns:
		var cc: Dictionary = c_var
		var worlds: Array = state.get_effective_worlds_for_conn(cc) if state != null else []
		for w_var in worlds:
			if typeof(w_var) == TYPE_DICTIONARY:
				items.append({"conn": cc, "world": w_var})

	var show_srv_tag := (_selected_server_id == FILTER_ALL_SERVERS or _selected_server_id.is_empty())
	if show_srv_tag:
		_sel_srv_title.text = "世界列表 (%d)" % items.size()
	else:
		var sel_c := _find_conn(_selected_server_id)
		var srv_label := str(sel_c.get("name", _selected_server_id)) if not sel_c.is_empty() else _selected_server_id
		_sel_srv_title.text = "%s — 世界列表 (%d)" % [srv_label, items.size()]

	if target_conns.is_empty():
		_sel_srv_sub.text = "当前暂无已连接的服务器"
		_refresh_rooms_btn.disabled = (show_srv_tag)
		_create_room_btn.disabled = false
		var hint := Label.new()
		hint.text = "当前没有已连接的服务器。请在左侧点击「连接」或「启动本地服务器」。"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_rooms_box.add_child(hint)
		return

	_sel_srv_sub.text = "点击任意世界查看公开/好友私密房间，或点击「⚙ 世界管理」上传/编辑 3D 世界"
	_refresh_rooms_btn.disabled = false
	_create_room_btn.disabled = false

	if items.is_empty():
		var hint := Label.new()
		hint.text = "当前服务端暂无可用世界，点击「刷新」或「⚙ 世界管理」添加 3D 世界。"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_rooms_box.add_child(hint)
		return

	for item_var in items:
		var item: Dictionary = item_var
		_add_world_card(item["conn"] as Dictionary, item["world"] as Dictionary, state, show_srv_tag)


func _add_world_card(conn: Dictionary, w: Dictionary, state: Node, show_server_tag: bool) -> void:
	var sid := str(conn.get("id", ""))
	var wid := str(w.get("worldId", AppStateScript.BUILT_IN_XR_WORLD_ID))
	var wname := str(w.get("name", wid))
	var is_xr := bool(w.get("builtIn", false)) or wid == AppStateScript.BUILT_IN_XR_WORLD_ID
	var is_demo := bool(w.get("isBuiltInDemo", false)) or wid == AppStateScript.BUILT_IN_DEMO_WORLD_ID
	var pub_cnt := int(w.get("publicRoomCount", 0))
	var priv_cnt := int(w.get("friendPrivateRoomCount", 0))
	var vis_cnt := int(w.get("visibleRoomCount", pub_cnt + priv_cnt))
	var online_cnt := int(w.get("onlinePlayerCount", 0))
	var is_current: bool = state != null and bool(state.session_connected) and state.active_server_id == sid and str(state.room_world_id) == wid

	var card := PanelContainer.new()
	UiTheme.style_panel(card, UiTheme.COL_MENU_CARD_ACTIVE if is_current else UiTheme.COL_MENU_CARD, UiTheme.COL_ACCENT if is_current else UiTheme.COL_BORDER, 9, 12, 10)
	_rooms_box.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	row.add_child(info)

	var tag_parts: Array[String] = []
	if is_xr:
		tag_parts.append("[XR/默认]")
	elif is_demo:
		tag_parts.append("[内置演示]")
	else:
		tag_parts.append("[3D世界]")
	if priv_cnt > 0:
		tag_parts.append("[🔒 %d好友私密房]" % priv_cnt)
	if is_current:
		tag_parts.append("[当前所在]")
	var title := Label.new()
	title.text = "%s  %s" % [wname, " ".join(tag_parts)]
	title.add_theme_font_size_override("font_size", 14)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(title)

	var meta_parts: Array[String] = []
	if show_server_tag:
		var srv_prefix := "[本地] " if bool(conn.get("isEmbedded", false)) else ""
		meta_parts.append("服务器: %s%s" % [srv_prefix, str(conn.get("name", conn.get("addr", sid)))])
	meta_parts.append("%d 公开房" % pub_cnt)
	if priv_cnt > 0:
		meta_parts.append("%d 可见私密房" % priv_cnt)
	meta_parts.append("%d 人在线" % online_cnt)
	var asset_name := str(w.get("worldAssetName", "")).strip_edges()
	var desc := str(w.get("description", "")).strip_edges()
	if not is_xr and not asset_name.is_empty():
		var has_glb := not str(w.get("worldGlbHash", "")).strip_edges().is_empty()
		var w_kind := str(w.get("worldAssetKind", "")).strip_edges().to_lower()
		var fmt := "仅桌面GLB" if w_kind == "glb" else ("双端" if has_glb else "仅PICO")
		meta_parts.append("%s (%s)" % [asset_name, fmt])
	elif not desc.is_empty():
		meta_parts.append(desc)

	var meta := Label.new()
	meta.text = "  ·  ".join(meta_parts)
	meta.add_theme_font_size_override("font_size", _small_font_size)
	meta.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(meta)

	var quick_open_btn := Button.new()
	quick_open_btn.text = "+ 开房"
	quick_open_btn.custom_minimum_size = Vector2(74, 32)
	var cap_sid := sid
	var cap_wid := wid
	quick_open_btn.pressed.connect(func() -> void: _open_create_room_for_world(cap_sid, cap_wid))
	row.add_child(quick_open_btn)

	var view_btn := Button.new()
	view_btn.text = "查看房间 (%d)" % vis_cnt
	view_btn.custom_minimum_size = Vector2(108, 32)
	UiTheme.style_primary_button(view_btn)
	view_btn.pressed.connect(func() -> void: open_world_rooms(cap_sid, cap_wid))
	row.add_child(view_btn)


func _render_world_detail_rooms_view(state: Node) -> void:
	var conn := _find_conn(_selected_world_server_id)
	if conn.is_empty():
		show_worlds_list()
		return
	var worlds: Array = state.get_effective_worlds_for_conn(conn) if state != null else []
	var world_dict: Dictionary = {}
	for w_var in worlds:
		if typeof(w_var) == TYPE_DICTIONARY and str((w_var as Dictionary).get("worldId", "")) == _selected_world_id:
			world_dict = w_var as Dictionary
			break
	var wname := str(world_dict.get("name", AppStateScript.BUILT_IN_XR_WORLD_NAME if _selected_world_id == AppStateScript.BUILT_IN_XR_WORLD_ID else _selected_world_id))
	var rooms := _get_rooms_for_world(conn, _selected_world_id, state)
	var srv_name := str(conn.get("name", _selected_world_server_id))
	_sel_srv_title.text = "%s — 房间列表 (%d)" % [wname, rooms.size()]
	var desc := str(world_dict.get("description", "")).strip_edges()
	_sel_srv_sub.text = "服务器: %s%s" % [srv_name, ("  ·  " + desc) if not desc.is_empty() else "  ·  点击右侧在此世界新建公开或好友私密房间"]
	_refresh_rooms_btn.disabled = false
	_create_room_btn.disabled = false

	if rooms.is_empty():
		var hint := Label.new()
		hint.text = "该世界当前暂无可见房间，点击右上角「+ 在此开房」创建公开或私密房间。"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_rooms_box.add_child(hint)
		return

	for r_var in rooms:
		if typeof(r_var) == TYPE_DICTIONARY:
			_add_room_card(conn, r_var as Dictionary, state, false)


func _render_world_management_view(state: Node) -> void:
	var manageable := _get_manageable_connections()
	_sel_srv_title.text = "世界管理"
	_refresh_rooms_btn.disabled = manageable.is_empty()
	if _manage_srv_opt != null:
		_manage_srv_opt.clear()
		var sel_idx := 0
		for c_var in manageable:
			var c: Dictionary = c_var
			var sid := str(c.get("id", ""))
			var is_emb := bool(c.get("isEmbedded", false)) or sid == "__embedded__"
			var prefix := "[本地] " if is_emb else ("[已解锁] " if _can_manage_conn(c) else ("[需密码] " if _needs_world_admin_auth(c) else "[无权限] "))
			var idx := _manage_srv_opt.item_count
			_manage_srv_opt.add_item("%s%s (%s)" % [prefix, str(c.get("name", sid)), str(c.get("addr", ""))])
			_manage_srv_opt.set_item_metadata(idx, sid)
			if sid == _manage_server_id:
				sel_idx = idx
			elif _manage_server_id.is_empty() and is_emb:
				sel_idx = idx
		if _manage_srv_opt.item_count > 0:
			_manage_srv_opt.select(sel_idx)
			var next_sid := str(_manage_srv_opt.get_item_metadata(sel_idx))
			if next_sid != _manage_server_id:
				_world_admin_auth_err = ""
			_manage_server_id = next_sid
		else:
			_manage_server_id = ""

	if manageable.is_empty() or _manage_server_id.is_empty():
		if _add_world_btn != null:
			_add_world_btn.disabled = true
		_sel_srv_sub.text = "请先启动本地内置服，或连接一台远端服务器"
		var hint := Label.new()
		hint.text = "暂无已连接的服务器。请在左侧启动本地服务器或连接远端服务器。"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_rooms_box.add_child(hint)
		return

	var conn := _find_conn(_manage_server_id)
	var is_local := bool(conn.get("isEmbedded", false)) or _manage_server_id == "__embedded__"
	var can_manage := _can_manage_conn(conn)
	var needs_auth := _needs_world_admin_auth(conn)
	if _add_world_btn != null:
		_add_world_btn.disabled = not can_manage

	if needs_auth:
		_sel_srv_sub.text = "远端服务器「%s」已开启管理密码，验证后即可管理世界" % str(conn.get("name", _manage_server_id))
		var card := PanelContainer.new()
		UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 9, 16, 14)
		_rooms_box.add_child(card)
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 10)
		card.add_child(vbox)

		var title := Label.new()
		title.text = "需要验证远端管理密码"
		title.add_theme_font_size_override("font_size", 15)
		vbox.add_child(title)

		var desc := Label.new()
		desc.text = "服务器「%s」已设置世界管理密码，输入正确密码后即可解锁远端世界的添加、编辑与删除功能。" % str(conn.get("name", _manage_server_id))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 12)
		desc.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		vbox.add_child(desc)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		vbox.add_child(row)

		var pwd_edit := LineEdit.new()
		pwd_edit.secret = true
		pwd_edit.placeholder_text = "请输入服务端管理密码"
		pwd_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pwd_edit.editable = not _world_admin_auth_busy
		row.add_child(pwd_edit)

		var unlock_btn := Button.new()
		unlock_btn.text = "验证中…" if _world_admin_auth_busy else "验证并解锁"
		unlock_btn.disabled = _world_admin_auth_busy
		UiTheme.style_primary_button(unlock_btn)
		var cap_sid_auth := _manage_server_id
		var do_verify := func(_txt: String = "") -> void:
			var pw := pwd_edit.text
			if pw.is_empty():
				_world_admin_auth_err = "请输入管理密码"
				_render_rooms()
				return
			_verify_remote_world_admin(cap_sid_auth, pw)
		pwd_edit.text_submitted.connect(do_verify)
		unlock_btn.pressed.connect(func() -> void: do_verify.call(""))
		row.add_child(unlock_btn)

		if not _world_admin_auth_err.is_empty():
			var err_lbl := Label.new()
			err_lbl.text = _world_admin_auth_err
			err_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			err_lbl.add_theme_font_size_override("font_size", 12)
			err_lbl.add_theme_color_override("font_color", UiTheme.COL_DANGER)
			vbox.add_child(err_lbl)
		return

	if not can_manage:
		_sel_srv_sub.text = "远端服务器「%s」未设置管理密码，且当前账号无管理员权限" % str(conn.get("name", _manage_server_id))
		var hint2 := Label.new()
		hint2.text = "服务器「%s」未配置管理密码，且当前账号不在管理员列表中。请在服务端设置中配置管理密码后再管理远端世界。" % str(conn.get("name", _manage_server_id))
		hint2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint2.add_theme_font_size_override("font_size", 12)
		hint2.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_rooms_box.add_child(hint2)
		return

	_sel_srv_sub.text = "管理本地内置服世界（持久化保存到 embedded_worlds.json）" if is_local else "管理远端服务器世界（支持流式上传 .usdz/.bundle/.glb 与封面）"

	var worlds: Array = state.get_effective_worlds_for_conn(conn) if state != null else []
	for w_var in worlds:
		if typeof(w_var) != TYPE_DICTIONARY:
			continue
		var w: Dictionary = w_var
		var wid := str(w.get("worldId", ""))
		var wname := str(w.get("name", wid))
		var is_xr := bool(w.get("builtIn", false)) or wid == AppStateScript.BUILT_IN_XR_WORLD_ID
		var is_demo := bool(w.get("isBuiltInDemo", false)) or wid == AppStateScript.BUILT_IN_DEMO_WORLD_ID
		var protected := is_xr or is_demo

		var card := PanelContainer.new()
		UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 9, 12, 10)
		_rooms_box.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 3)
		row.add_child(info)

		var badge := "[内置·XR/默认]" if is_xr else ("[内置演示]" if is_demo else "[3D世界]")
		var auto_tag := " [自建常驻房]" if (not is_xr and bool(w.get("autoCreatePersistentRoom", false))) else ""
		var title := Label.new()
		title.text = "%s  %s%s" % [wname, badge, auto_tag]
		title.add_theme_font_size_override("font_size", 14)
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		info.add_child(title)

		var meta := Label.new()
		var asset_txt := str(w.get("worldAssetName", "")).strip_edges()
		var glb_txt := " · 含配套 GLB" if not str(w.get("worldGlbHash", "")).strip_edges().is_empty() else ""
		if is_xr:
			meta.text = "支持默认虚拟大厅与 XR 扫描网格自由切换  ·  %d 房 / %d 人在线" % [int(w.get("visibleRoomCount", 0)), int(w.get("onlinePlayerCount", 0))]
		else:
			meta.text = "%s%s  ·  %d 房 / %d 人在线" % [asset_txt if not asset_txt.is_empty() else "3D 世界资源", glb_txt, int(w.get("visibleRoomCount", 0)), int(w.get("onlinePlayerCount", 0))]
		meta.add_theme_font_size_override("font_size", _small_font_size)
		meta.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		info.add_child(meta)

		var rooms_btn := Button.new()
		rooms_btn.text = "查看房间"
		var cap_sid := _manage_server_id
		var cap_wid := wid
		rooms_btn.pressed.connect(func() -> void: open_world_rooms(cap_sid, cap_wid))
		row.add_child(rooms_btn)

		if not protected:
			var edit_btn := Button.new()
			edit_btn.text = "编辑"
			var cap_w := w.duplicate(true)
			edit_btn.pressed.connect(func() -> void: _open_world_dialog(cap_w))
			row.add_child(edit_btn)

			var del_btn := Button.new()
			del_btn.text = "删除"
			UiTheme.style_danger_button(del_btn)
			var cap_name := wname
			del_btn.pressed.connect(func() -> void: _prompt_delete_world(cap_sid, cap_wid, cap_name))
			row.add_child(del_btn)
		else:
			var prot_lbl := Label.new()
			prot_lbl.text = "内置保护"
			prot_lbl.add_theme_font_size_override("font_size", 11)
			prot_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
			row.add_child(prot_lbl)


func _verify_remote_world_admin(server_id: String, password: String) -> void:
	if _world_admin_auth_busy:
		return
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		_world_admin_auth_err = "网络模块未就绪"
		_render_rooms()
		return
	_world_admin_auth_busy = true
	_world_admin_auth_err = ""
	_render_rooms()
	var resp: Dictionary = await client.verify_server_world_admin(server_id, password)
	_world_admin_auth_busy = false
	if bool(resp.get("ok", false)):
		_world_admin_auth_err = ""
		status_feedback.emit("远端世界管理权限已解锁", false)
	else:
		_world_admin_auth_err = str(resp.get("error", "管理密码验证失败"))
		status_feedback.emit("管理密码验证失败: " + _world_admin_auth_err, true)
	_render_rooms()


func _is_builtin_demo_room(conn: Dictionary, r: Dictionary) -> bool:
	if bool(r.get("isBuiltInDemo", false)):
		return true
	var wid := str(r.get("worldId", "")).strip_edges()
	if AppStateScript.is_builtin_demo_world_id(wid):
		return true
	var sid := str(conn.get("id", ""))
	var is_emb := bool(conn.get("isEmbedded", false)) or sid == "__embedded__"
	var raw_wt: Variant = r.get("worldType", 0)
	var wt := 2 if (typeof(raw_wt) == TYPE_STRING and str(raw_wt).strip_edges().to_lower() in ["usd", "2"]) else int(raw_wt)
	if is_emb and wt == 2:
		var rname := str(r.get("name", "")).strip_edges()
		for manifest in BuiltInDemoWorldRegistry.load_all_manifests():
			var demo_name := str(manifest.get("displayName", "")).strip_edges()
			if not demo_name.is_empty() and rname.to_lower() == demo_name.to_lower():
				return true
		if rname == "春季教室 (演示)" or rname == "私人影院":
			return true
	return false


func _add_room_card(conn: Dictionary, r: Dictionary, state: Node, show_server_tag: bool) -> void:
	var sid := str(conn.get("id", ""))
	var rid := int(r.get("roomId", 0))
	var rname := str(r.get("name", "Public Lobby" if rid == 0 else "Room #%d" % rid))
	var pcount := int(r.get("playerCount", 0))
	var max_p := int(r.get("maxPlayers", 7))
	var layout_txt := "并排" if int(r.get("layoutType", 0)) == 1 else "圆桌"
	var raw_wt: Variant = r.get("worldType", 0)
	var wt := 2 if (typeof(raw_wt) == TYPE_STRING and str(raw_wt).strip_edges().to_lower() in ["usd", "2"]) else (1 if (typeof(raw_wt) == TYPE_STRING and str(raw_wt).strip_edges().to_lower() in ["xr", "1"]) else int(raw_wt))
	var world_txt := "XR扫描" if wt == 1 else "虚拟场景"
	if wt == 2:
		var has_glb := not str(r.get("worldGlbHash", "")).strip_edges().is_empty()
		var w_kind := str(r.get("worldAssetKind", "")).strip_edges().to_lower()
		var w_name := str(r.get("worldAssetName", "")).strip_edges()
		var tag := "仅桌面GLB" if w_kind == "glb" else ("双端" if has_glb else "仅PICO")
		world_txt = "USD (%s · %s)" % [w_name, tag] if not w_name.is_empty() else "USD (%s)" % tag
	var persist_tag := " [常驻]" if bool(r.get("persistent", false)) and rid != 0 else ""
	var is_priv := AppStateScript.normalize_room_visibility(r.get("visibility", "public")) == AppStateScript.ROOM_VISIBILITY_PRIVATE
	var invite_code := AppStateScript.normalize_invite_code(str(r.get("inviteCode", "")))
	var priv_tag := " [🔒 私密]" if is_priv else ""
	var code_tag := (" [码: %s]" % invite_code) if (is_priv and not invite_code.is_empty()) else ""
	var is_current: bool = state != null and bool(state.session_connected) and state.active_server_id == sid and int(state.room_id) == rid

	var card := PanelContainer.new()
	var brd_col := UiTheme.COL_ACCENT if is_current else (Color("#fbbf24") if is_priv else UiTheme.COL_BORDER)
	UiTheme.style_panel(card, UiTheme.COL_MENU_CARD_ACTIVE if is_current else UiTheme.COL_MENU_CARD, brd_col, 9, 12, 10)
	_rooms_box.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	row.add_child(info)

	var title := Label.new()
	title.text = "#%d · %s%s%s%s" % [rid, rname, priv_tag, code_tag, persist_tag]
	title.add_theme_font_size_override("font_size", 14)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(title)

	var hint_suffix := ""
	var hints_val: Variant = r.get("friendHintNames", [])
	if typeof(hints_val) == TYPE_ARRAY and not (hints_val as Array).is_empty():
		var hnames: Array[String] = []
		for h_var in (hints_val as Array):
			var hs := str(h_var).strip_edges()
			if not hs.is_empty() and hnames.size() < 3:
				hnames.append(hs)
		if not hnames.is_empty():
			hint_suffix = "  ·  好友 %s 在房内" % "、".join(hnames)
	elif is_priv and not str(r.get("creatorName", "")).strip_edges().is_empty():
		hint_suffix = "  ·  房主 %s" % str(r.get("creatorName", "")).strip_edges()

	var meta := Label.new()
	if show_server_tag:
		var srv_prefix := "[本地] " if bool(conn.get("isEmbedded", false)) else ""
		var srv_name := "%s%s" % [srv_prefix, str(conn.get("name", conn.get("addr", sid)))]
		meta.text = "服务器: %s  ·  玩家 %d / %d  ·  布局: %s  ·  世界: %s%s" % [srv_name, pcount, max_p, layout_txt, world_txt, hint_suffix]
	else:
		meta.text = "玩家 %d / %d  ·  布局: %s  ·  世界: %s%s" % [pcount, max_p, layout_txt, world_txt, hint_suffix]
	meta.add_theme_font_size_override("font_size", _small_font_size)
	meta.add_theme_color_override("font_color", Color("#fde68a") if not hint_suffix.is_empty() else UiTheme.COL_MUTED)
	meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(meta)

	var is_emb_conn := bool(conn.get("isEmbedded", false)) or sid == "__embedded__"
	var is_builtin_demo := _is_builtin_demo_room(conn, r)
	var can_edit_room := (bool(conn.get("isAdmin", false)) or is_emb_conn) and int(r.get("worldType", 0)) != 2 and wt != 2
	var can_delete_local_usd := is_emb_conn and rid > 0 and wt == 2 and (not is_builtin_demo)
	if can_edit_room:
		var edit_btn := Button.new()
		edit_btn.text = "编辑"
		edit_btn.custom_minimum_size = Vector2(68, 32)
		var cap_edit_sid := sid
		var cap_edit_rid := rid
		var cap_edit_room := r.duplicate(true)
		edit_btn.pressed.connect(func() -> void: await _open_edit_room_dialog(cap_edit_sid, cap_edit_rid, cap_edit_room))
		row.add_child(edit_btn)
	elif can_delete_local_usd:
		var del_btn := Button.new()
		del_btn.text = "删除"
		del_btn.custom_minimum_size = Vector2(68, 32)
		UiTheme.style_danger_button(del_btn)
		var cap_del_sid := sid
		var cap_del_rid := rid
		var cap_del_name := rname
		del_btn.pressed.connect(func() -> void: _prompt_delete_room(cap_del_sid, cap_del_rid, cap_del_name, false))
		row.add_child(del_btn)

	var join_btn := Button.new()
	join_btn.custom_minimum_size = Vector2(96, 32)
	if is_current:
		join_btn.text = "当前房间"
		join_btn.disabled = true
	else:
		join_btn.text = "进入房间"
		UiTheme.style_primary_button(join_btn)
		var cap_rid := rid
		var cap_conn := conn
		join_btn.pressed.connect(func() -> void: await _join_room(cap_conn, cap_rid))
	row.add_child(join_btn)


func _select_server(sid: String) -> void:
	_selected_server_id = FILTER_ALL_SERVERS if sid.is_empty() else sid
	if _view_mode == "world_rooms" and _selected_server_id != FILTER_ALL_SERVERS and _selected_world_server_id != _selected_server_id:
		_view_mode = "worlds"
		_selected_world_server_id = ""
		_selected_world_id = ""
	_render_servers()
	_render_rooms()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await _refresh_rooms_for_selection(client)


func _connect_server_item(c: Dictionary) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var sid := str(c.get("id", ""))
	var resp: Dictionary = await client.connect_server_conn(sid)
	if not bool(resp.get("ok", false)):
		var err_str := str(resp.get("error", ""))
		if "password" in err_str.to_lower() or "密码" in err_str:
			_pending_pwd_action = {"kind": "connect", "serverId": sid, "name": str(c.get("name", sid))}
			_pwd_prompt_lbl.text = "连接「%s」需要房间密码：" % str(c.get("name", sid))
			_pwd_input_edit.text = ""
			_pwd_dlg.popup_centered(Vector2i(360, 140))
			return
		status_feedback.emit("连接失败: " + err_str, true)
	else:
		status_feedback.emit("已连接服务器 " + str(c.get("name", sid)), false)


func _join_room(conn: Dictionary, rid: int, pwd: String = "") -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var sid := str(conn.get("id", ""))
	var addr := str(conn.get("addr", ""))
	var state := get_node_or_null("/root/AppState")
	var client_type := 0 if (state != null and bool(state.bot_active)) else (1 if (state != null and state.has_method("is_xr_client_mode") and bool(state.is_xr_client_mode())) else 2)
	status_feedback.emit("正在加入房间 #%d..." % rid, false)
	var resp: Dictionary = await client.join_server_room(sid, rid, addr, pwd, client_type)
	if not bool(resp.get("ok", false)):
		var err_str := str(resp.get("error", "join failed"))
		if "password" in err_str.to_lower() or "密码" in err_str:
			_pending_pwd_action = {"kind": "join", "serverId": sid, "roomId": rid, "addr": addr}
			_pwd_prompt_lbl.text = "加入「%s」房间 #%d 需要密码：" % [str(conn.get("name", addr)), rid]
			_pwd_input_edit.text = ""
			_pwd_dlg.popup_centered(Vector2i(360, 140))
			return
		status_feedback.emit("加入房间失败: " + err_str, true)


func _on_password_confirmed() -> void:
	var pwd := _pwd_input_edit.text
	var kind := str(_pending_pwd_action.get("kind", ""))
	var sid := str(_pending_pwd_action.get("serverId", ""))
	if kind == "connect":
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			var resp: Dictionary = await client.connect_server_conn(sid, pwd)
			if not bool(resp.get("ok", false)):
				status_feedback.emit("连接失败: " + str(resp.get("error", "")), true)
	elif kind == "join":
		var conn := _find_conn(sid)
		if conn.is_empty():
			conn = {"id": sid, "addr": str(_pending_pwd_action.get("addr", ""))}
		await _join_room(conn, int(_pending_pwd_action.get("roomId", 0)), pwd)


func _on_refresh_selected_rooms() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var resp: Dictionary = await _refresh_rooms_for_selection(client)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("刷新房间失败: " + str(resp.get("error", "")), true)
	else:
		status_feedback.emit("房间列表已更新", false)


func _build_create_room_dialog() -> void:
	_room_dlg = AcceptDialog.new()
	_room_dlg.title = "新建空间房间"
	_room_dlg.ok_button_text = "创建房间"
	_room_dlg.confirmed.connect(_on_create_room_confirmed)
	add_child(_room_dlg)

	var outer := VBoxContainer.new()
	outer.custom_minimum_size = Vector2(560, 0)
	outer.add_theme_constant_override("separation", 8)
	_room_dlg.add_child(outer)

	var scr := ScrollContainer.new()
	scr.custom_minimum_size = Vector2(560, 440)
	scr.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scr.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scr)

	var rmv := VBoxContainer.new()
	rmv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rmv.add_theme_constant_override("separation", 10)
	scr.add_child(rmv)

	# --- Card 1: Target Server & Basic Info ---
	var card1 := PanelContainer.new()
	UiTheme.style_panel(card1, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 12, 10)
	rmv.add_child(card1)
	var c1 := VBoxContainer.new()
	c1.add_theme_constant_override("separation", 8)
	card1.add_child(c1)

	var c1_hdr := HBoxContainer.new()
	c1_hdr.add_theme_constant_override("separation", 8)
	c1.add_child(c1_hdr)
	var c1_title := Label.new()
	c1_title.text = "1. 目标服务器与基础信息"
	c1_title.add_theme_font_size_override("font_size", 13)
	c1_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c1_hdr.add_child(c1_title)

	_room_start_emb_btn = Button.new()
	_room_start_emb_btn.text = "启动本地服务器"
	_room_start_emb_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_primary_button(_room_start_emb_btn)
	_room_start_emb_btn.pressed.connect(_on_start_embedded_from_room_dialog)
	c1_hdr.add_child(_room_start_emb_btn)

	_room_server_opt = OptionButton.new()
	_room_server_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_server_opt.item_selected.connect(func(_idx: int) -> void:
		_repopulate_room_world_catalog("")
		_sync_create_room_form_state()
	)
	c1.add_child(_room_server_opt)

	_room_srv_hint_lbl = Label.new()
	_room_srv_hint_lbl.add_theme_font_size_override("font_size", 11)
	_room_srv_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c1.add_child(_room_srv_hint_lbl)

	var name_cap := Label.new()
	name_cap.text = "房间名称:"
	name_cap.add_theme_font_size_override("font_size", 12)
	c1.add_child(name_cap)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	c1.add_child(name_row)
	_room_name_edit = LineEdit.new()
	_room_name_edit.placeholder_text = "输入房间名称（如：休闲茶室）"
	_room_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(_room_name_edit)
	for preset_name in ["休闲茶室", "观影厅", "XR 协作室", "3D 展厅"]:
		var pb := Button.new()
		pb.text = preset_name
		pb.add_theme_font_size_override("font_size", 11)
		var cap_name: String = preset_name
		pb.pressed.connect(func() -> void: _room_name_edit.text = cap_name)
		name_row.add_child(pb)

	var mx_row := HBoxContainer.new()
	mx_row.add_theme_constant_override("separation", 8)
	c1.add_child(mx_row)
	var mx_lbl := Label.new()
	mx_lbl.text = "人数上限:"
	mx_lbl.add_theme_font_size_override("font_size", 12)
	mx_row.add_child(mx_lbl)
	_room_max_spin = SpinBox.new()
	_room_max_spin.min_value = 2
	_room_max_spin.max_value = 32
	_room_max_spin.value = 8
	_room_max_spin.custom_minimum_size = Vector2(96, 0)
	mx_row.add_child(_room_max_spin)
	var mx_spacer := Control.new()
	mx_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mx_row.add_child(mx_spacer)
	for p_cnt in [4, 8, 16, 24]:
		var cb := Button.new()
		cb.text = "%d人" % p_cnt
		cb.add_theme_font_size_override("font_size", 11)
		var cap_cnt: int = p_cnt
		cb.pressed.connect(func() -> void: _room_max_spin.value = cap_cnt)
		mx_row.add_child(cb)

	# --- Card 2: World Type & Seating Layout ---
	var card2 := PanelContainer.new()
	UiTheme.style_panel(card2, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 12, 10)
	rmv.add_child(card2)
	var c2 := VBoxContainer.new()
	c2.add_theme_constant_override("separation", 8)
	card2.add_child(c2)

	var c2_title := Label.new()
	c2_title.text = "2. 可见性、所属世界与座位排布"
	c2_title.add_theme_font_size_override("font_size", 13)
	c2.add_child(c2_title)

	var vis_lbl := Label.new()
	vis_lbl.text = "房间可见性:"
	vis_lbl.add_theme_font_size_override("font_size", 12)
	c2.add_child(vis_lbl)
	_room_visibility_opt = OptionButton.new()
	_room_visibility_opt.add_item("公开房间 (Public) — 显示在世界房间列表中，所有人可进", 0)
	_room_visibility_opt.add_item("🔒 私密房间 (Friends+) — 仅双向好友可见，非好友需 6 位联机码", 1)
	c2.add_child(_room_visibility_opt)

	_room_world_catalog_box = VBoxContainer.new()
	_room_world_catalog_box.add_theme_constant_override("separation", 4)
	c2.add_child(_room_world_catalog_box)
	var wc_lbl := Label.new()
	wc_lbl.text = "所属世界:"
	wc_lbl.add_theme_font_size_override("font_size", 12)
	_room_world_catalog_box.add_child(wc_lbl)
	_room_world_catalog_opt = OptionButton.new()
	_room_world_catalog_opt.item_selected.connect(func(_idx: int) -> void: _on_room_world_catalog_selected())
	_room_world_catalog_box.add_child(_room_world_catalog_opt)

	var wt_lbl := Label.new()
	wt_lbl.text = "空间世界类型:"
	wt_lbl.add_theme_font_size_override("font_size", 12)
	c2.add_child(wt_lbl)
	_room_world_opt = OptionButton.new()
	_room_world_opt.add_item("默认虚拟场景 — 轻量网格大厅，即开即进", 0)
	_room_world_opt.add_item("XR 实时网格空间 — 头显管理员扫描真实房间同步全员", 1)
	_room_world_opt.add_item("USD 3D 世界 — 导入本地 USDZ / GLB 模型（本地服务器专属）", 2)
	_room_world_opt.item_selected.connect(func(_idx: int) -> void: _sync_create_room_form_state())
	c2.add_child(_room_world_opt)

	_room_world_desc_lbl = Label.new()
	_room_world_desc_lbl.add_theme_font_size_override("font_size", 11)
	_room_world_desc_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_room_world_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c2.add_child(_room_world_desc_lbl)

	var seat_grid := HBoxContainer.new()
	seat_grid.add_theme_constant_override("separation", 12)
	c2.add_child(seat_grid)

	var lay_box := VBoxContainer.new()
	lay_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lay_box.add_theme_constant_override("separation", 4)
	seat_grid.add_child(lay_box)
	var lay_lbl := Label.new()
	lay_lbl.text = "默认座位排布:"
	lay_lbl.add_theme_font_size_override("font_size", 12)
	lay_box.add_child(lay_lbl)
	_room_layout_opt = OptionButton.new()
	_room_layout_opt.add_item("圆桌围坐 (Round)", 0)
	_room_layout_opt.add_item("一字排开 (Side-by-Side)", 1)
	_room_layout_opt.item_selected.connect(func(_idx: int) -> void: _sync_create_room_form_state())
	lay_box.add_child(_room_layout_opt)

	_room_radius_box = VBoxContainer.new()
	_room_radius_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_radius_box.add_theme_constant_override("separation", 4)
	seat_grid.add_child(_room_radius_box)
	var rad_lbl := Label.new()
	rad_lbl.text = "圆桌间距半径 (m):"
	rad_lbl.add_theme_font_size_override("font_size", 12)
	_room_radius_box.add_child(rad_lbl)
	var rad_row := HBoxContainer.new()
	rad_row.add_theme_constant_override("separation", 4)
	_room_radius_box.add_child(rad_row)
	_room_radius_spin = SpinBox.new()
	_room_radius_spin.min_value = 0.6
	_room_radius_spin.max_value = 4.0
	_room_radius_spin.step = 0.05
	_room_radius_spin.value = 1.125
	_room_radius_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rad_row.add_child(_room_radius_spin)
	for rad_pair in [["紧凑", 0.85], ["标准", 1.125], ["宽敞", 1.60]]:
		var rb := Button.new()
		rb.text = str(rad_pair[0])
		rb.add_theme_font_size_override("font_size", 11)
		var cap_r := float(rad_pair[1])
		rb.pressed.connect(func() -> void: _room_radius_spin.value = cap_r)
		rad_row.add_child(rb)

	# --- Card 3: USD 3D World Asset Import & Orientation (Local Only) ---
	_room_usd_card = PanelContainer.new()
	UiTheme.style_panel(_room_usd_card, UiTheme.COL_MENU_CARD, UiTheme.COL_ACCENT, 8, 12, 10)
	rmv.add_child(_room_usd_card)
	var c3 := VBoxContainer.new()
	c3.add_theme_constant_override("separation", 8)
	_room_usd_card.add_child(c3)

	var c3_hdr := HBoxContainer.new()
	c3_hdr.add_theme_constant_override("separation", 8)
	c3.add_child(c3_hdr)
	var c3_title := Label.new()
	c3_title.text = "3. 导入 USD 3D 世界模型"
	c3_title.add_theme_font_size_override("font_size", 13)
	c3_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c3_hdr.add_child(c3_title)

	var fill_spring_btn := Button.new()
	fill_spring_btn.text = "填入春季教室"
	fill_spring_btn.add_theme_font_size_override("font_size", 11)
	fill_spring_btn.pressed.connect(func() -> void: _on_fill_builtin_demo_world(BuiltInDemoWorldRegistry.SPRING_CLASSROOM_ID, "春季教室"))
	c3_hdr.add_child(fill_spring_btn)

	var fill_cinema_btn := Button.new()
	fill_cinema_btn.text = "填入私人影院"
	fill_cinema_btn.add_theme_font_size_override("font_size", 11)
	fill_cinema_btn.pressed.connect(func() -> void: _on_fill_builtin_demo_world(BuiltInDemoWorldRegistry.PRIVATE_CINEMA_ID, "私人影院"))
	c3_hdr.add_child(fill_cinema_btn)

	var usdz_lbl := Label.new()
	usdz_lbl.text = "PICO 头显端模型 (.usdz / .bundle，供 PICO XR 客户端加载):"
	usdz_lbl.add_theme_font_size_override("font_size", 11)
	c3.add_child(usdz_lbl)
	var usdz_row := HBoxContainer.new()
	usdz_row.add_theme_constant_override("separation", 6)
	c3.add_child(usdz_row)
	_room_usdz_edit = LineEdit.new()
	_room_usdz_edit.placeholder_text = "可选：选择 .usdz 或 .bundle 文件路径..."
	_room_usdz_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_usdz_edit.text_changed.connect(func(_t: String) -> void: _update_usd_compat_banner())
	usdz_row.add_child(_room_usdz_edit)
	var usdz_browse := Button.new()
	usdz_browse.text = "浏览..."
	usdz_browse.pressed.connect(func() -> void: _room_usdz_fd.popup_centered_ratio(0.65))
	usdz_row.add_child(usdz_browse)
	var usdz_clr := Button.new()
	usdz_clr.text = "清除"
	usdz_clr.pressed.connect(func() -> void:
		_room_usdz_edit.text = ""
		_update_usd_compat_banner()
	)
	usdz_row.add_child(usdz_clr)

	var glb_lbl := Label.new()
	glb_lbl.text = "Godot 桌面端模型 (.glb / .gltf，供本机与桌面/PCVR 客户端加载):"
	glb_lbl.add_theme_font_size_override("font_size", 11)
	c3.add_child(glb_lbl)
	var glb_row := HBoxContainer.new()
	glb_row.add_theme_constant_override("separation", 6)
	c3.add_child(glb_row)
	_room_glb_edit = LineEdit.new()
	_room_glb_edit.placeholder_text = "推荐：选择 .glb 文件路径（同目录有同名模型将自动配对）..."
	_room_glb_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_glb_edit.text_changed.connect(func(t: String) -> void:
		if _editing_room_id >= 0:
			_editing_clear_glb = t.strip_edges().is_empty()
		_update_usd_compat_banner()
	)
	glb_row.add_child(_room_glb_edit)
	var glb_browse := Button.new()
	glb_browse.text = "浏览..."
	glb_browse.pressed.connect(func() -> void: _room_glb_fd.popup_centered_ratio(0.65))
	glb_row.add_child(glb_browse)
	var glb_clr := Button.new()
	glb_clr.text = "清除"
	glb_clr.pressed.connect(func() -> void:
		_room_glb_edit.text = ""
		if _editing_room_id >= 0:
			_editing_clear_glb = true
		_update_usd_compat_banner()
	)
	glb_row.add_child(glb_clr)

	_room_usd_compat_lbl = Label.new()
	_room_usd_compat_lbl.add_theme_font_size_override("font_size", 11)
	_room_usd_compat_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c3.add_child(_room_usd_compat_lbl)

	var rot_row := HBoxContainer.new()
	rot_row.add_theme_constant_override("separation", 6)
	c3.add_child(rot_row)
	var rot_lbl := Label.new()
	rot_lbl.text = "初始旋转 (°):"
	rot_lbl.add_theme_font_size_override("font_size", 11)
	rot_row.add_child(rot_lbl)
	_room_rot_x_spin = _make_deg_spin("X")
	_room_rot_y_spin = _make_deg_spin("Y")
	_room_rot_z_spin = _make_deg_spin("Z")
	rot_row.add_child(_room_rot_x_spin)
	rot_row.add_child(_room_rot_y_spin)
	rot_row.add_child(_room_rot_z_spin)
	var rot_zero_btn := Button.new()
	rot_zero_btn.text = "0°"
	rot_zero_btn.add_theme_font_size_override("font_size", 11)
	rot_zero_btn.pressed.connect(func() -> void:
		_room_rot_x_spin.value = 0.0
		_room_rot_y_spin.value = 0.0
		_room_rot_z_spin.value = 0.0
	)
	rot_row.add_child(rot_zero_btn)
	var rot_zup_btn := Button.new()
	rot_zup_btn.text = "X-90°"
	rot_zup_btn.add_theme_font_size_override("font_size", 11)
	rot_zup_btn.pressed.connect(func() -> void:
		_room_rot_x_spin.value = -90.0
		_room_rot_y_spin.value = 0.0
		_room_rot_z_spin.value = 0.0
	)
	rot_row.add_child(rot_zup_btn)

	# --- Card 4: Local Appearance & Persistence (Local Server Only) ---
	_room_local_ext_card = PanelContainer.new()
	UiTheme.style_panel(_room_local_ext_card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 12, 10)
	rmv.add_child(_room_local_ext_card)
	var c4 := VBoxContainer.new()
	c4.add_theme_constant_override("separation", 8)
	_room_local_ext_card.add_child(c4)

	_room_local_ext_title_lbl = Label.new()
	_room_local_ext_title_lbl.text = "房间封面与常驻选项（本地服务器）"
	_room_local_ext_title_lbl.add_theme_font_size_override("font_size", 13)
	c4.add_child(_room_local_ext_title_lbl)

	var cov_row := HBoxContainer.new()
	cov_row.add_theme_constant_override("separation", 8)
	c4.add_child(cov_row)

	var prev_frame := PanelContainer.new()
	prev_frame.custom_minimum_size = Vector2(72, 44)
	UiTheme.style_panel(prev_frame, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 6, 2, 2)
	cov_row.add_child(prev_frame)
	_room_cover_preview = TextureRect.new()
	_room_cover_preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_room_cover_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_room_cover_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_room_cover_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_cover_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	prev_frame.add_child(_room_cover_preview)

	_room_cover_edit = LineEdit.new()
	_room_cover_edit.placeholder_text = "可选：房间封面图片 (.jpg / .png / .webp)..."
	_room_cover_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_cover_edit.text_changed.connect(_refresh_cover_preview)
	cov_row.add_child(_room_cover_edit)

	var cov_browse := Button.new()
	cov_browse.text = "选择封面..."
	cov_browse.pressed.connect(func() -> void: _room_cover_fd.popup_centered_ratio(0.65))
	cov_row.add_child(cov_browse)

	var cov_clr := Button.new()
	cov_clr.text = "清除"
	cov_clr.pressed.connect(func() -> void:
		_room_cover_edit.text = ""
		_refresh_cover_preview("")
	)
	cov_row.add_child(cov_clr)

	_room_persistent_chk = CheckBox.new()
	_room_persistent_chk.text = "设为常驻房间（房间内无人在线时也保留在本地服务器列表中）"
	c4.add_child(_room_persistent_chk)

	# Footer auto-join toggle + custom room delete button
	var footer_row := HBoxContainer.new()
	footer_row.add_theme_constant_override("separation", 8)
	outer.add_child(footer_row)

	_room_auto_join_chk = CheckBox.new()
	_room_auto_join_chk.text = "创建成功后立即进入该房间"
	_room_auto_join_chk.button_pressed = true
	_room_auto_join_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer_row.add_child(_room_auto_join_chk)

	_room_delete_btn = Button.new()
	_room_delete_btn.text = "删除此房间"
	_room_delete_btn.visible = false
	UiTheme.style_danger_button(_room_delete_btn)
	_room_delete_btn.pressed.connect(func() -> void:
		if _editing_room_id > 0 and (not _editing_is_builtin_demo):
			_prompt_delete_room(_editing_server_id, _editing_room_id, _room_name_edit.text, _editing_is_builtin_demo)
	)
	footer_row.add_child(_room_delete_btn)

	_room_delete_dlg = ConfirmationDialog.new()
	_room_delete_dlg.title = "确认删除房间"
	_room_delete_dlg.ok_button_text = "确认删除"
	_room_delete_dlg.cancel_button_text = "取消"
	_room_delete_dlg.confirmed.connect(_on_delete_room_confirmed)
	add_child(_room_delete_dlg)

	# FileDialogs for USDZ / GLB / Cover
	_room_usdz_fd = FileDialog.new()
	_room_usdz_fd.title = "选择 USDZ / Bundle 世界模型"
	_room_usdz_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_room_usdz_fd.access = FileDialog.ACCESS_FILESYSTEM
	_room_usdz_fd.filters = PackedStringArray(["*.usdz, *.bundle, *.usd, *.usdc, *.usda ; USD World Assets"])
	_room_usdz_fd.file_selected.connect(_on_room_usdz_selected)
	add_child(_room_usdz_fd)

	_room_glb_fd = FileDialog.new()
	_room_glb_fd.title = "选择配套 GLB / glTF 世界模型"
	_room_glb_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_room_glb_fd.access = FileDialog.ACCESS_FILESYSTEM
	_room_glb_fd.filters = PackedStringArray(["*.glb, *.gltf ; glTF 3D World Assets"])
	_room_glb_fd.file_selected.connect(_on_room_glb_selected)
	add_child(_room_glb_fd)

	_room_cover_fd = FileDialog.new()
	_room_cover_fd.title = "选择房间封面图片"
	_room_cover_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_room_cover_fd.access = FileDialog.ACCESS_FILESYSTEM
	_room_cover_fd.filters = PackedStringArray(["*.jpg, *.jpeg, *.png, *.webp ; Cover Images"])
	_room_cover_fd.file_selected.connect(func(p: String) -> void:
		_room_cover_edit.text = p
		_refresh_cover_preview(p)
	)
	add_child(_room_cover_fd)


func _make_deg_spin(prefix_txt: String) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = -180.0
	sp.max_value = 180.0
	sp.step = 1.0
	sp.value = 0.0
	sp.prefix = prefix_txt + ":"
	sp.suffix = "°"
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return sp


func _selected_create_room_server_id() -> String:
	if _editing_room_id >= 0 and not _editing_server_id.is_empty():
		return _editing_server_id
	if _room_server_opt != null and _room_server_opt.selected >= 0 and _room_server_opt.selected < _room_server_opt.item_count:
		return str(_room_server_opt.get_item_metadata(_room_server_opt.selected))
	return ""


func _is_create_target_local_embedded() -> bool:
	var sid := _selected_create_room_server_id()
	if sid == "__embedded__":
		return true
	var conn := _find_conn(sid)
	return bool(conn.get("isEmbedded", false))


func _selected_room_catalog_world() -> Dictionary:
	if _room_world_catalog_opt == null or _room_world_catalog_opt.selected < 0 or _room_world_catalog_opt.selected >= _room_world_catalog_opt.item_count:
		return {}
	var meta: Variant = _room_world_catalog_opt.get_item_metadata(_room_world_catalog_opt.selected)
	return (meta as Dictionary) if typeof(meta) == TYPE_DICTIONARY else {}


func _repopulate_room_world_catalog(prefer_world_id: String = "") -> void:
	if _room_world_catalog_opt == null:
		return
	var prev_wid := prefer_world_id
	if prev_wid.is_empty():
		var cur_w := _selected_room_catalog_world()
		prev_wid = str(cur_w.get("worldId", ""))
	_room_world_catalog_opt.clear()
	var sid := _selected_create_room_server_id()
	var conn := _find_conn(sid)
	var state := get_node_or_null("/root/AppState")
	var worlds: Array = state.get_effective_worlds_for_conn(conn) if (state != null and not conn.is_empty()) else []
	if worlds.is_empty():
		worlds = [{
			"worldId": AppStateScript.BUILT_IN_XR_WORLD_ID,
			"name": AppStateScript.BUILT_IN_XR_WORLD_NAME,
			"worldType": 0,
			"builtIn": true,
		}]
	var sel_idx := 0
	for w_var in worlds:
		if typeof(w_var) != TYPE_DICTIONARY:
			continue
		var w: Dictionary = w_var
		var wid := str(w.get("worldId", ""))
		var wname := str(w.get("name", wid))
		var is_xr := bool(w.get("builtIn", false)) or wid == AppStateScript.BUILT_IN_XR_WORLD_ID
		var label := ("✨ %s (默认/XR)" % wname) if is_xr else ("🌐 %s (3D 世界)" % wname)
		var idx := _room_world_catalog_opt.item_count
		_room_world_catalog_opt.add_item(label)
		_room_world_catalog_opt.set_item_metadata(idx, w.duplicate(true))
		if wid == prev_wid:
			sel_idx = idx
	if _room_world_catalog_opt.item_count > 0:
		_room_world_catalog_opt.select(sel_idx)


func _on_room_world_catalog_selected() -> void:
	var w := _selected_room_catalog_world()
	if not w.is_empty() and _editing_room_id < 0:
		var is_usd := int(w.get("worldType", 0)) == 2
		if is_usd:
			if _room_name_edit != null and (_room_name_edit.text.strip_edges().is_empty() or _room_name_edit.text.strip_edges() == "新房间"):
				_room_name_edit.text = str(w.get("name", "新房间"))
			if _room_max_spin != null and int(w.get("defaultMaxPlayers", 0)) >= 2:
				_room_max_spin.value = clampi(int(w.get("defaultMaxPlayers", 8)), 2, 32)
			if _room_layout_opt != null:
				var lay_idx := _room_layout_opt.get_item_index(clampi(int(w.get("defaultLayoutType", 0)), 0, 1))
				if lay_idx >= 0:
					_room_layout_opt.select(lay_idx)
	_sync_create_room_form_state()


func _repopulate_create_room_servers(keep_current: bool = false) -> void:
	if _room_server_opt == null:
		return
	var is_editing := (_editing_room_id >= 0 and not _editing_server_id.is_empty())
	var prev_sid := _editing_server_id if is_editing else (_selected_create_room_server_id() if keep_current else "")
	_room_server_opt.clear()
	var added_sids: Dictionary = {}
	var preselect_idx := 0
	var prefer_sid := prev_sid if not prev_sid.is_empty() else _selected_server_id

	for c_var in _get_connected_connections():
		var c: Dictionary = c_var
		var sid := str(c.get("id", ""))
		if sid.is_empty() or added_sids.has(sid):
			continue
		added_sids[sid] = true
		var is_emb := bool(c.get("isEmbedded", false)) or sid == "__embedded__"
		var prefix := "[本地] " if is_emb else ""
		var idx := _room_server_opt.item_count
		_room_server_opt.add_item("%s%s (%s)" % [prefix, str(c.get("name", sid)), str(c.get("addr", ""))])
		_room_server_opt.set_item_metadata(idx, sid)
		if (prefer_sid == FILTER_ALL_SERVERS or prefer_sid.is_empty()) and is_emb:
			preselect_idx = idx
		elif sid == prefer_sid:
			preselect_idx = idx

	var extra_sid := _editing_server_id if is_editing else _selected_server_id
	if extra_sid != FILTER_ALL_SERVERS and not extra_sid.is_empty() and not added_sids.has(extra_sid):
		var sel_conn := _find_conn(extra_sid)
		var is_emb_extra := bool(sel_conn.get("isEmbedded", false)) or extra_sid == "__embedded__"
		var prefix_extra := "[本地] " if is_emb_extra else ""
		var name_extra := str(sel_conn.get("name", "本地服务器" if is_emb_extra else extra_sid))
		var addr_extra := str(sel_conn.get("addr", ""))
		var idx := _room_server_opt.item_count
		_room_server_opt.add_item(("%s%s (%s)" % [prefix_extra, name_extra, addr_extra]) if not addr_extra.is_empty() else ("%s%s" % [prefix_extra, name_extra]))
		_room_server_opt.set_item_metadata(idx, extra_sid)
		if prefer_sid == extra_sid:
			preselect_idx = idx

	if _room_server_opt.item_count > 0:
		_room_server_opt.select(clampi(preselect_idx, 0, _room_server_opt.item_count - 1))
	if is_editing:
		_room_server_opt.disabled = true
	_repopulate_room_world_catalog(_preselected_world_id_for_room)


func _sync_create_room_form_state() -> void:
	if _room_world_opt == null:
		return
	var state := get_node_or_null("/root/AppState")
	var emb_running := state != null and bool(state.embedded_status.get("running", false))
	var is_editing := (_editing_room_id >= 0)
	if _room_start_emb_btn != null:
		_room_start_emb_btn.visible = (not emb_running) and (not is_editing)
	if _room_delete_btn != null:
		_room_delete_btn.visible = (_editing_room_id > 0) and (not _editing_is_builtin_demo)

	var target_sid := _selected_create_room_server_id()
	var has_target := not target_sid.is_empty()
	var is_local := has_target and _is_create_target_local_embedded()
	var sel_world := _selected_room_catalog_world()
	var sel_world_is_custom_usd := (not is_editing) and (not sel_world.is_empty()) and int(sel_world.get("worldType", 0)) == 2

	if _room_world_catalog_box != null:
		_room_world_catalog_box.visible = (not is_editing)
	if _room_visibility_opt != null:
		var is_lobby_edit := is_editing and _editing_room_id == 0
		_room_visibility_opt.disabled = is_lobby_edit
		if is_lobby_edit:
			_room_visibility_opt.select(0)

	var usd_item_idx := _room_world_opt.get_item_index(2)
	if usd_item_idx >= 0:
		_room_world_opt.set_item_disabled(usd_item_idx, is_editing or (not is_local))
	_room_world_opt.visible = not sel_world_is_custom_usd

	if (is_editing or (not is_local)) and (not sel_world_is_custom_usd) and _room_world_opt.get_selected_id() == 2:
		_room_world_opt.select(_room_world_opt.get_item_index(0))

	if _room_srv_hint_lbl != null:
		if is_editing:
			var lobby_note := "（默认公共大厅不可删除）" if _editing_room_id == 0 else "（自定义房间无人在线 60 秒后自动销毁）"
			var srv_conn := _find_conn(target_sid)
			var srv_name := "本地内置服务器" if is_local else str(srv_conn.get("name", target_sid))
			_room_srv_hint_lbl.text = "✓ 正在编辑「%s」房间 #%d%s：修改保存后立即实时生效。" % [srv_name, _editing_room_id, lobby_note]
			_room_srv_hint_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
		elif not has_target:
			_room_srv_hint_lbl.text = "当前未连接任何服务器；可点击右上角「启动本地服务器」直接在本机开服。"
			_room_srv_hint_lbl.add_theme_color_override("font_color", UiTheme.COL_ORANGE)
		elif sel_world_is_custom_usd:
			_room_srv_hint_lbl.text = "✓ 将基于 3D 世界「%s」创建新房间实例（支持公开/好友私密房；无人 60 秒自动回收）。" % str(sel_world.get("name", ""))
			_room_srv_hint_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
		elif is_local:
			_room_srv_hint_lbl.text = "✓ 已选本地内置服务器：支持公开与好友私密房；新增 3D 世界请前往「⚙ 世界管理」。"
			_room_srv_hint_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
		else:
			_room_srv_hint_lbl.text = "ℹ 已选远端服务器：可在任意已有世界下创建公开或私密联机码房间。"
			_room_srv_hint_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)

	var wt := 2 if sel_world_is_custom_usd else _room_world_opt.get_selected_id()
	if _room_world_desc_lbl != null:
		match wt:
			1:
				_room_world_desc_lbl.text = "进入房间后可由 PICO 头显管理员扫描真实物理空间并实时同步给所有玩家。"
			2:
				_room_world_desc_lbl.text = "使用已导入世界的 3D 模型资产创建房间实例。" if sel_world_is_custom_usd else "导入预烘焙的 3D 场景模型（自动收敛加密分发，支持静态碰撞与自定义天空球环境光）。"
			_:
				_room_world_desc_lbl.text = "内置标准开阔空间与地面座位引导环，适合多人语音与动捕聚会。"

	if _room_radius_box != null:
		var is_round := (_room_layout_opt.get_selected_id() == 0)
		_room_radius_box.modulate.a = 1.0 if is_round else 0.45
		_room_radius_spin.editable = is_round

	var show_usd_card := (not is_editing) and (not sel_world_is_custom_usd) and is_local and wt == 2
	if _room_usd_card != null:
		_room_usd_card.visible = show_usd_card
	if _room_local_ext_card != null:
		_room_local_ext_card.visible = is_local and (not sel_world_is_custom_usd)
	var show_persist := (not is_editing) and (not sel_world_is_custom_usd) and is_local and wt == 2
	if _room_local_ext_title_lbl != null:
		_room_local_ext_title_lbl.text = "房间封面与常驻选项（本地服务器）" if show_persist else "房间封面（本地服务器）"
	if _room_persistent_chk != null:
		_room_persistent_chk.visible = show_persist
		_room_persistent_chk.button_pressed = show_persist
		_room_persistent_chk.disabled = true

	_update_usd_compat_banner()
	if _room_dlg != null and _room_dlg.get_ok_button() != null:
		_room_dlg.get_ok_button().disabled = not has_target


func _update_usd_compat_banner() -> void:
	if _room_usd_compat_lbl == null:
		return
	var u_path := _room_usdz_edit.text.strip_edges() if _room_usdz_edit != null else ""
	var g_path := _room_glb_edit.text.strip_edges() if _room_glb_edit != null else ""
	var kept_u_hash := _editing_room_id >= 0 and u_path == _editing_orig_usdz_path and not _editing_orig_usdz_hash.is_empty()
	var kept_g_hash := _editing_room_id >= 0 and (not _editing_clear_glb) and g_path == _editing_orig_glb_path and not _editing_orig_glb_hash.is_empty()
	var has_u := (not u_path.is_empty() and FileAccess.file_exists(u_path)) or kept_u_hash
	var has_g := (not g_path.is_empty() and FileAccess.file_exists(g_path)) or kept_g_hash
	if not u_path.is_empty() and not has_u:
		_room_usd_compat_lbl.text = "⚠ PICO 模型路径不存在: " + u_path
		_room_usd_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_DANGER)
		return
	if not g_path.is_empty() and not has_g:
		_room_usd_compat_lbl.text = "⚠ GLB 模型路径不存在: " + g_path
		_room_usd_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_DANGER)
		return
	if has_u and has_g:
		_room_usd_compat_lbl.text = "✓ 双端完整配置：Godot 桌面端 (.glb) 与 PICO 头显 (.usdz/.bundle) 均可进入"
		_room_usd_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
	elif has_g:
		_room_usd_compat_lbl.text = "ℹ 仅桌面端 (.glb)：Godot 客户端可正常加载场景，PICO 头显无配套 .usdz"
		_room_usd_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_ACCENT)
	elif has_u:
		_room_usd_compat_lbl.text = "ℹ 仅 PICO 头显 (.usdz/.bundle)：PICO 可加载场景，本机 Godot 无配套 .glb"
		_room_usd_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_ORANGE)
	else:
		_room_usd_compat_lbl.text = "提示：请至少选择一个 .glb 或 .usdz / .bundle 模型文件（或填入内置演示世界）"
		_room_usd_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_ORANGE)


func _on_room_usdz_selected(path: String) -> void:
	_room_usdz_edit.text = path
	var stem := path.get_file().get_basename()
	if _room_glb_edit.text.strip_edges().is_empty():
		var cand_glb := path.get_base_dir().path_join(stem + ".glb")
		if FileAccess.file_exists(cand_glb):
			_room_glb_edit.text = cand_glb
	var cur_name := _room_name_edit.text.strip_edges()
	if cur_name.is_empty() or cur_name == "新房间":
		_room_name_edit.text = stem
	_update_usd_compat_banner()


func _on_room_glb_selected(path: String) -> void:
	_room_glb_edit.text = path
	_editing_clear_glb = false
	var stem := path.get_file().get_basename()
	if _room_usdz_edit.text.strip_edges().is_empty():
		for ext in [".usdz", ".bundle", ".usd"]:
			var cand_u := path.get_base_dir().path_join(stem + ext)
			if FileAccess.file_exists(cand_u):
				_room_usdz_edit.text = cand_u
				break
	var cur_name := _room_name_edit.text.strip_edges()
	if cur_name.is_empty() or cur_name == "新房间":
		_room_name_edit.text = stem
	_update_usd_compat_banner()


func _on_fill_builtin_demo_world(world_key: String = BuiltInDemoWorldRegistry.SPRING_CLASSROOM_ID, fallback_name: String = "春季教室") -> void:
	var prep := BuiltInDemoWorldRegistry.ensure_prepared_for_server("", world_key)
	if not bool(prep.get("ok", false)):
		status_feedback.emit("准备内置世界资源失败", true)
		return
	_room_usdz_edit.text = str(prep.get("usdzPath", ""))
	_room_glb_edit.text = str(prep.get("glbPath", ""))
	_editing_clear_glb = false
	var cov := str(prep.get("coverPath", ""))
	if not cov.is_empty():
		_room_cover_edit.text = cov
		_refresh_cover_preview(cov)
	if int(prep.get("defaultLayoutType", 0)) == 1 and _room_layout_opt != null:
		var lay_idx := _room_layout_opt.get_item_index(1)
		if lay_idx >= 0:
			_room_layout_opt.select(lay_idx)
	var cur_name := _room_name_edit.text.strip_edges()
	if cur_name.is_empty() or cur_name == "新房间":
		_room_name_edit.text = fallback_name
	_update_usd_compat_banner()


func _refresh_cover_preview(path_raw: String) -> void:
	if _room_cover_preview == null:
		return
	var p := path_raw.strip_edges()
	if p.is_empty() or not FileAccess.file_exists(p):
		_room_cover_preview.texture = null
		return
	var img := Image.load_from_file(p)
	if img == null or img.is_empty():
		_room_cover_preview.texture = null
		return
	img.generate_mipmaps()
	_room_cover_preview.texture = ImageTexture.create_from_image(img)


func _on_start_embedded_from_room_dialog() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	if _room_start_emb_btn != null:
		_room_start_emb_btn.disabled = true
	var resp: Dictionary = await client.start_embedded_server()
	if _room_start_emb_btn != null:
		_room_start_emb_btn.disabled = false
	if bool(resp.get("ok", false)):
		await client.get_connections()
		_repopulate_create_room_servers(false)
		for i in range(_room_server_opt.item_count):
			if str(_room_server_opt.get_item_metadata(i)) == "__embedded__":
				_room_server_opt.select(i)
				break
		_sync_create_room_form_state()
		status_feedback.emit("本地服务器已启动并自动选中", false)
	else:
		status_feedback.emit("启动本地服务器失败: " + str(resp.get("error", "")), true)


func _reset_room_edit_state() -> void:
	_editing_server_id = ""
	_editing_room_id = -1
	_editing_is_builtin_demo = false
	_deleting_server_id = ""
	_deleting_room_id = -1
	_deleting_room_name = ""
	_deleting_is_builtin_demo = false
	_editing_orig_usdz_path = ""
	_editing_orig_usdz_hash = ""
	_editing_orig_glb_path = ""
	_editing_orig_glb_hash = ""
	_editing_orig_cover_path = ""
	_editing_orig_cover_hash = ""
	_editing_clear_glb = false


func _open_create_room_for_world(server_id: String, world_id: String) -> void:
	_preselected_world_id_for_room = world_id
	_open_create_room_dialog()
	if not server_id.is_empty() and _room_server_opt != null:
		for i in range(_room_server_opt.item_count):
			if str(_room_server_opt.get_item_metadata(i)) == server_id:
				_room_server_opt.select(i)
				break
	_repopulate_room_world_catalog(world_id)
	_on_room_world_catalog_selected()


func _open_create_room_dialog() -> void:
	if _room_server_opt == null:
		return
	var was_editing := (_editing_room_id >= 0)
	_reset_room_edit_state()
	if _view_mode == "world_rooms" and not _selected_world_id.is_empty() and _preselected_world_id_for_room.is_empty():
		_preselected_world_id_for_room = _selected_world_id
	_room_dlg.title = "新建空间房间"
	_room_dlg.ok_button_text = "创建房间"
	_room_server_opt.disabled = false
	if _room_visibility_opt != null:
		_room_visibility_opt.disabled = false
		_room_visibility_opt.select(0)
	if _room_auto_join_chk != null:
		_room_auto_join_chk.text = "创建成功后立即进入该房间"
		_room_auto_join_chk.button_pressed = true
	if _room_delete_btn != null:
		_room_delete_btn.visible = false
	if was_editing:
		_room_name_edit.text = "新房间"
		_room_usdz_edit.text = ""
		_room_glb_edit.text = ""
		_room_cover_edit.text = ""
		_refresh_cover_preview("")
		_room_rot_x_spin.value = 0.0
		_room_rot_y_spin.value = 0.0
		_room_rot_z_spin.value = 0.0
	_repopulate_create_room_servers(false)
	if _view_mode == "world_rooms" and not _selected_world_server_id.is_empty():
		for i in range(_room_server_opt.item_count):
			if str(_room_server_opt.get_item_metadata(i)) == _selected_world_server_id:
				_room_server_opt.select(i)
				break
		_repopulate_room_world_catalog(_preselected_world_id_for_room)
	if _room_name_edit.text.strip_edges().is_empty():
		_room_name_edit.text = "新房间"
	_sync_create_room_form_state()
	_preselected_world_id_for_room = ""
	_room_dlg.popup_centered(Vector2i(590, 560))


func _open_edit_local_room_dialog(sid: String, rid: int) -> void:
	await _open_edit_room_dialog(sid, rid)


func _open_edit_room_dialog(sid: String, rid: int, fallback_room: Dictionary = {}) -> void:
	if _room_server_opt == null:
		return
	var target_sid := "__embedded__" if sid.is_empty() else sid
	var conn := _find_conn(target_sid)
	var is_admin_or_emb := bool(conn.get("isAdmin", false)) or bool(conn.get("isEmbedded", false)) or target_sid == "__embedded__"
	if not conn.is_empty() and not is_admin_or_emb:
		status_feedback.emit("需要该服务器的管理员权限才能编辑房间", true)
		return

	var snap: Dictionary = {}
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.has_method("is_sidecar_running") and client.is_sidecar_running():
		var resp: Dictionary = await client.get_server_room(target_sid, rid)
		if not bool(resp.get("ok", false)):
			status_feedback.emit("读取房间配置失败: " + str(resp.get("error", "")), true)
			return
		var d: Variant = resp.get("data", {})
		if typeof(d) == TYPE_DICTIONARY:
			var dd: Dictionary = d
			if typeof(dd.get("room")) == TYPE_DICTIONARY:
				snap = (dd.get("room") as Dictionary).duplicate(true)
			elif dd.has("roomId") or dd.has("name"):
				snap = dd.duplicate(true)
		if not fallback_room.is_empty():
			for k in fallback_room.keys():
				if not snap.has(k):
					snap[k] = fallback_room[k]
	else:
		if not fallback_room.is_empty():
			snap = fallback_room.duplicate(true)
		else:
			var state := get_node_or_null("/root/AppState")
			for rm_var in _get_rooms_for_conn(conn, state):
				if typeof(rm_var) == TYPE_DICTIONARY and int((rm_var as Dictionary).get("roomId", -1)) == rid:
					snap = (rm_var as Dictionary).duplicate(true)
					break

	if snap.is_empty():
		status_feedback.emit("未获取到有效的房间配置快照", true)
		return

	var raw_wt: Variant = snap.get("worldType", 0)
	var snap_wt := 2 if (typeof(raw_wt) == TYPE_STRING and str(raw_wt).strip_edges().to_lower() in ["usd", "2"]) else (1 if (typeof(raw_wt) == TYPE_STRING and str(raw_wt).strip_edges().to_lower() in ["xr", "1"]) else int(raw_wt))
	if int(snap.get("worldType", 0)) == 2 or snap_wt == 2:
		_reset_room_edit_state()
		status_feedback.emit("USD 3D 世界房间不支持客户端编辑", true)
		return

	_editing_server_id = target_sid
	_editing_room_id = int(snap.get("roomId", rid))
	_editing_is_builtin_demo = _is_builtin_demo_room(conn, snap)
	_editing_orig_usdz_path = ""
	_editing_orig_usdz_hash = ""
	_editing_orig_glb_path = ""
	_editing_orig_glb_hash = ""
	_editing_orig_cover_path = str(snap.get("coverPath", "")).strip_edges()
	_editing_orig_cover_hash = str(snap.get("coverHash", "")).strip_edges()
	_editing_clear_glb = false

	_repopulate_create_room_servers(false)
	var found_srv := false
	for i in range(_room_server_opt.item_count):
		if str(_room_server_opt.get_item_metadata(i)) == target_sid:
			_room_server_opt.select(i)
			found_srv = true
			break
	if not found_srv:
		var is_emb := bool(conn.get("isEmbedded", false)) or target_sid == "__embedded__"
		var prefix := "[本地] " if is_emb else ""
		var srv_name := str(conn.get("name", "本地服务器" if is_emb else target_sid))
		var idx := _room_server_opt.item_count
		_room_server_opt.add_item("%s%s" % [prefix, srv_name])
		_room_server_opt.set_item_metadata(idx, target_sid)
		_room_server_opt.select(idx)
	_room_server_opt.disabled = true

	_room_dlg.title = "编辑房间 #%d" % _editing_room_id
	_room_dlg.ok_button_text = "保存修改"
	_room_name_edit.text = str(snap.get("name", ""))
	if _room_visibility_opt != null:
		var is_priv_edit := AppStateScript.normalize_room_visibility(snap.get("visibility", "public")) == AppStateScript.ROOM_VISIBILITY_PRIVATE
		_room_visibility_opt.select(1 if (is_priv_edit and _editing_room_id > 0) else 0)
	_room_max_spin.value = clampi(int(snap.get("maxPlayers", 8)), 2, 32)
	var wt_idx := _room_world_opt.get_item_index(clampi(snap_wt, 0, 1))
	if wt_idx >= 0:
		_room_world_opt.select(wt_idx)
	var lay_idx := _room_layout_opt.get_item_index(clampi(int(snap.get("layoutType", 0)), 0, 1))
	if lay_idx >= 0:
		_room_layout_opt.select(lay_idx)
	var raw_rad := float(snap.get("roundRadius", 1.125))
	if raw_rad <= 0.0:
		raw_rad = 1.125
	_room_radius_spin.value = clampf(raw_rad, 0.6, 4.0)

	_room_usdz_edit.text = ""
	_room_glb_edit.text = ""
	_room_cover_edit.text = _editing_orig_cover_path
	_refresh_cover_preview(_editing_orig_cover_path)
	_room_rot_x_spin.value = 0.0
	_room_rot_y_spin.value = 0.0
	_room_rot_z_spin.value = 0.0

	if _room_persistent_chk != null:
		_room_persistent_chk.button_pressed = false
	if _room_auto_join_chk != null:
		_room_auto_join_chk.text = "保存修改后立即进入该房间"
		_room_auto_join_chk.button_pressed = false

	_sync_create_room_form_state()
	_room_dlg.popup_centered(Vector2i(590, 520))


func _prompt_delete_room(sid: String, rid: int, rname: String, is_builtin_demo: bool = false) -> void:
	if rid <= 0:
		status_feedback.emit("默认公共大厅 (#0) 不可删除", true)
		return
	if is_builtin_demo:
		status_feedback.emit("内置演示世界房间不可删除", true)
		return
	_deleting_server_id = "__embedded__" if sid.is_empty() else sid
	_deleting_room_id = rid
	_deleting_room_name = rname.strip_edges()
	_deleting_is_builtin_demo = false
	if _room_delete_dlg != null:
		var disp_name := _deleting_room_name if not _deleting_room_name.is_empty() else ("Room #%d" % rid)
		_room_delete_dlg.dialog_text = "确定要永久删除房间 #%d「%s」吗？\n房间内如有在线玩家将自动退回大厅或列表。" % [rid, disp_name]
		_room_delete_dlg.popup_centered(Vector2i(380, 130))


func _on_delete_local_room_confirmed() -> void:
	await _on_delete_room_confirmed()


func _on_delete_room_confirmed() -> void:
	var use_pending_del := (_deleting_room_id > 0)
	var del_rid := _deleting_room_id if use_pending_del else _editing_room_id
	var is_demo := _deleting_is_builtin_demo if use_pending_del else _editing_is_builtin_demo
	if del_rid <= 0:
		status_feedback.emit("默认公共大厅 (#0) 不可删除", true)
		return
	if is_demo:
		status_feedback.emit("内置演示世界房间不可删除", true)
		return
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var raw_sid := _deleting_server_id if use_pending_del else _editing_server_id
	var target_sid := "__embedded__" if raw_sid.is_empty() else raw_sid
	var del_name := _deleting_room_name if use_pending_del else _room_name_edit.text.strip_edges()
	if _room_dlg != null:
		_room_dlg.hide()
	var resp: Dictionary = await client.delete_server_room(target_sid, del_rid)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("删除房间失败: " + str(resp.get("error", "")), true)
		return
	_reset_room_edit_state()
	status_feedback.emit("已删除房间 #%d %s" % [del_rid, ("「%s」" % del_name) if not del_name.is_empty() else ""], false)
	_render_servers()
	_render_rooms()


func _on_create_room_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var is_editing := (_editing_room_id >= 0)
	var edit_rid := _editing_room_id
	var target_sid := (_editing_server_id if not _editing_server_id.is_empty() else "__embedded__") if is_editing else _selected_create_room_server_id()
	if target_sid.is_empty() and _selected_server_id != FILTER_ALL_SERVERS:
		target_sid = _selected_server_id
	if target_sid.is_empty():
		status_feedback.emit("请先启动本地服务器或选择一台已连接服务器", true)
		return

	var is_local := (target_sid == "__embedded__") or bool(_find_conn(target_sid).get("isEmbedded", false))
	var sel_world := _selected_room_catalog_world()
	var sel_world_id := str(sel_world.get("worldId", AppStateScript.BUILT_IN_XR_WORLD_ID))
	var sel_world_is_custom_usd := (not is_editing) and (not sel_world.is_empty()) and int(sel_world.get("worldType", 0)) == 2
	var wt := 2 if sel_world_is_custom_usd else _room_world_opt.get_selected_id()
	if is_editing and wt == 2:
		status_feedback.emit("USD 3D 世界房间不支持客户端编辑，且不可切换为 USD 世界", true)
		return
	if wt == 2 and (not sel_world_is_custom_usd) and not is_local:
		status_feedback.emit("USD 世界仅支持在本地内置服务器创建", true)
		return

	var u_path := _room_usdz_edit.text.strip_edges() if _room_usdz_edit != null else ""
	var g_path := _room_glb_edit.text.strip_edges() if _room_glb_edit != null else ""
	var cov_path := _room_cover_edit.text.strip_edges() if _room_cover_edit != null else ""

	var kept_u_hash := is_editing and u_path == _editing_orig_usdz_path and not _editing_orig_usdz_hash.is_empty()
	var kept_g_hash := is_editing and (not _editing_clear_glb) and g_path == _editing_orig_glb_path and not _editing_orig_glb_hash.is_empty()

	if wt == 2 and (not sel_world_is_custom_usd):
		if u_path.is_empty() and g_path.is_empty() and not kept_u_hash and not kept_g_hash:
			status_feedback.emit("USD 世界请至少保留或选择一个 .usdz/.bundle 或 .glb 模型文件", true)
			_room_dlg.call_deferred("popup_centered", Vector2i(590, 560))
			return
		if not u_path.is_empty() and not FileAccess.file_exists(u_path) and not kept_u_hash:
			status_feedback.emit("所选 USDZ/Bundle 文件不存在: " + u_path, true)
			_room_dlg.call_deferred("popup_centered", Vector2i(590, 560))
			return
		if not g_path.is_empty() and not FileAccess.file_exists(g_path) and not kept_g_hash:
			status_feedback.emit("所选 GLB 文件不存在: " + g_path, true)
			_room_dlg.call_deferred("popup_centered", Vector2i(590, 560))
			return

	var rname := _room_name_edit.text.strip_edges()
	if rname.is_empty():
		if is_editing and edit_rid == 0:
			rname = "Lobby"
		elif sel_world_is_custom_usd:
			rname = str(sel_world.get("name", "3D 世界"))
		elif wt == 2 and not g_path.is_empty():
			rname = g_path.get_file().get_basename()
		elif wt == 2 and not u_path.is_empty():
			rname = u_path.get_file().get_basename()
		else:
			rname = "新房间"

	var visibility_val := AppStateScript.ROOM_VISIBILITY_PRIVATE if (_room_visibility_opt != null and _room_visibility_opt.get_selected_id() == 1 and not (is_editing and edit_rid == 0)) else AppStateScript.ROOM_VISIBILITY_PUBLIC
	var payload: Dictionary = {
		"name": rname,
		"visibility": visibility_val,
		"maxPlayers": int(_room_max_spin.value),
		"layoutType": _room_layout_opt.get_selected_id(),
		"roundRadius": float(_room_radius_spin.value),
		"worldType": wt,
	}
	if not is_editing and not sel_world_id.is_empty():
		payload["worldId"] = sel_world_id
	if is_local and (not is_editing) and (not sel_world_is_custom_usd):
		if wt == 2:
			payload["persistent"] = true
		if not cov_path.is_empty() and FileAccess.file_exists(cov_path):
			payload["coverPath"] = cov_path
		if wt == 2:
			if not u_path.is_empty():
				payload["usdzPath"] = u_path
			if not g_path.is_empty():
				payload["glbPath"] = g_path
			payload["worldRotationDeg"] = [
				float(_room_rot_x_spin.value),
				float(_room_rot_y_spin.value),
				float(_room_rot_z_spin.value),
			]
	elif is_local and is_editing:
		if cov_path.is_empty():
			if not _editing_orig_cover_path.is_empty() or not _editing_orig_cover_hash.is_empty():
				payload["coverPath"] = ""
				payload["coverHash"] = ""
		elif cov_path == _editing_orig_cover_path and not _editing_orig_cover_hash.is_empty():
			payload["coverPath"] = cov_path
			payload["coverHash"] = _editing_orig_cover_hash
		elif FileAccess.file_exists(cov_path):
			payload["coverPath"] = cov_path

	if is_editing:
		status_feedback.emit("正在保存房间「%s」修改..." % rname, false)
		var resp: Dictionary = await client.update_server_room(target_sid, edit_rid, payload)
		if not bool(resp.get("ok", false)):
			status_feedback.emit("保存房间修改失败: " + str(resp.get("error", "")), true)
		else:
			_reset_room_edit_state()
			status_feedback.emit("已保存房间「%s」配置" % rname, false)
			_render_servers()
			_render_rooms()
			if _room_auto_join_chk != null and _room_auto_join_chk.button_pressed:
				var state := get_node_or_null("/root/AppState")
				var already_inside: bool = state != null and bool(state.session_connected) and str(state.active_server_id) == target_sid and int(state.room_id) == edit_rid
				if not already_inside:
					var conn := _find_conn(target_sid)
					if conn.is_empty():
						conn = {"id": target_sid, "name": "本地服务器" if is_local else target_sid}
					await _join_room(conn, edit_rid)
		return

	if wt == 2 and (not sel_world_is_custom_usd):
		status_feedback.emit("正在加密索引 3D 世界模型并创建房间「%s」..." % rname, false)
	var resp: Dictionary = await client.create_server_room(target_sid, payload)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("创建房间失败: " + str(resp.get("error", "")), true)
	else:
		var d: Variant = resp.get("data", {})
		var rm: Variant = (d as Dictionary).get("room", {}) if typeof(d) == TYPE_DICTIONARY else {}
		var created_code := AppStateScript.normalize_invite_code(str((rm as Dictionary).get("inviteCode", ""))) if typeof(rm) == TYPE_DICTIONARY else ""
		if not created_code.is_empty():
			status_feedback.emit("已创建私密房间「%s」· 联机码：%s" % [rname, created_code], false)
		else:
			status_feedback.emit("已创建房间「%s」" % rname, false)
		await client.get_server_worlds(target_sid)
		_render_servers()
		_render_rooms()
		if _room_auto_join_chk != null and _room_auto_join_chk.button_pressed:
			var created_rid := int((rm as Dictionary).get("roomId", -1)) if typeof(rm) == TYPE_DICTIONARY else -1
			if created_rid >= 0:
				var conn := _find_conn(target_sid)
				if conn.is_empty():
					conn = {"id": target_sid, "name": "本地服务器"}
				await _join_room(conn, created_rid)


# --- Invite Code Join Dialog ---

func _build_invite_code_dialog() -> void:
	_code_dlg = AcceptDialog.new()
	_code_dlg.title = "🔑 联机码加入私密房间"
	_code_dlg.ok_button_text = "加入私密房"
	_code_dlg.confirmed.connect(_on_invite_code_confirmed)
	add_child(_code_dlg)

	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(380, 0)
	v.add_theme_constant_override("separation", 8)
	_code_dlg.add_child(v)

	var hint := Label.new()
	hint.text = "输入私密房间的 6 位联机码（不区分大小写），可在房间内或独立服务端管理台查看。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	v.add_child(hint)

	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "例如: K7M9P2"
	_code_edit.max_length = 8
	_code_edit.text_changed.connect(func(t: String) -> void:
		var norm := AppStateScript.normalize_invite_code(t)
		if norm != t:
			var caret := _code_edit.caret_column
			_code_edit.text = norm
			_code_edit.caret_column = mini(caret, norm.length())
	)
	_code_edit.text_submitted.connect(func(_t: String) -> void:
		_code_dlg.hide()
		await _on_invite_code_confirmed()
	)
	v.add_child(_code_edit)

	var sl := Label.new()
	sl.text = "查找服务器范围:"
	sl.add_theme_font_size_override("font_size", 12)
	v.add_child(sl)
	_code_srv_opt = OptionButton.new()
	v.add_child(_code_srv_opt)


func open_invite_code_dialog(server_id: String = "") -> void:
	if _code_dlg == null:
		return
	_code_edit.text = ""
	_code_srv_opt.clear()
	_code_srv_opt.add_item("自动查找所有已连接服务器")
	_code_srv_opt.set_item_metadata(0, "")
	var sel_idx := 0
	var prefer := server_id if not server_id.is_empty() else ("" if _selected_server_id == FILTER_ALL_SERVERS else _selected_server_id)
	for c_var in _get_connected_connections():
		var c: Dictionary = c_var
		var sid := str(c.get("id", ""))
		var idx := _code_srv_opt.item_count
		_code_srv_opt.add_item("%s (%s)" % [str(c.get("name", sid)), str(c.get("addr", ""))])
		_code_srv_opt.set_item_metadata(idx, sid)
		if sid == prefer:
			sel_idx = idx
	_code_srv_opt.select(sel_idx)
	_code_dlg.popup_centered(Vector2i(420, 210))
	_code_edit.grab_focus.call_deferred()


func _on_invite_code_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var code := AppStateScript.normalize_invite_code(_code_edit.text)
	if code.length() < 6:
		status_feedback.emit("请输入完整的 6 位联机码", true)
		return
	var target_sid := ""
	if _code_srv_opt != null and _code_srv_opt.selected >= 0 and _code_srv_opt.selected < _code_srv_opt.item_count:
		target_sid = str(_code_srv_opt.get_item_metadata(_code_srv_opt.selected))
	status_feedback.emit("正在通过联机码 %s 加入私密房间..." % code, false)
	var resp: Dictionary = await client.join_room_by_invite_code(code, target_sid)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("加入私密房失败: " + str(resp.get("error", "")), true)


# --- World Management Dialogs (Local Embedded & Remote Admin Upload) ---

func _build_world_management_dialogs() -> void:
	_world_dlg = AcceptDialog.new()
	_world_dlg.title = "添加 3D 世界"
	_world_dlg.ok_button_text = "保存世界"
	_world_dlg.confirmed.connect(_on_world_dialog_confirmed)
	add_child(_world_dlg)

	var outer := VBoxContainer.new()
	outer.custom_minimum_size = Vector2(560, 0)
	outer.add_theme_constant_override("separation", 8)
	_world_dlg.add_child(outer)

	var scr := ScrollContainer.new()
	scr.custom_minimum_size = Vector2(560, 460)
	scr.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scr.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scr)

	var wv := VBoxContainer.new()
	wv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wv.add_theme_constant_override("separation", 8)
	scr.add_child(wv)

	_world_dlg_srv_lbl = Label.new()
	_world_dlg_srv_lbl.add_theme_font_size_override("font_size", 11)
	_world_dlg_srv_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
	_world_dlg_srv_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wv.add_child(_world_dlg_srv_lbl)

	_world_name_edit = _add_labeled_edit(wv, "世界名称:", "例如: 春季教室")
	_world_desc_edit = _add_labeled_edit(wv, "世界简介 (可选):", "世界描述信息")

	_world_auto_room_chk = CheckBox.new()
	_world_auto_room_chk.text = "服务器启动时自动创建 1 个常驻公开房"
	_world_auto_room_chk.button_pressed = true
	wv.add_child(_world_auto_room_chk)

	var def_row := HBoxContainer.new()
	def_row.add_theme_constant_override("separation", 8)
	wv.add_child(def_row)
	var mxl := Label.new()
	mxl.text = "默认人数:"
	def_row.add_child(mxl)
	_world_max_spin = SpinBox.new()
	_world_max_spin.min_value = 2
	_world_max_spin.max_value = 32
	_world_max_spin.value = 8
	def_row.add_child(_world_max_spin)
	_world_layout_opt = OptionButton.new()
	_world_layout_opt.add_item("默认圆桌 (Round)", 0)
	_world_layout_opt.add_item("默认并排 (Side-by-Side)", 1)
	_world_layout_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	def_row.add_child(_world_layout_opt)
	_world_radius_spin = SpinBox.new()
	_world_radius_spin.min_value = 0.6
	_world_radius_spin.max_value = 4.0
	_world_radius_spin.step = 0.05
	_world_radius_spin.value = 1.125
	_world_radius_spin.prefix = "R:"
	_world_radius_spin.suffix = "m"
	def_row.add_child(_world_radius_spin)

	var asset_hdr := HBoxContainer.new()
	asset_hdr.add_theme_constant_override("separation", 8)
	wv.add_child(asset_hdr)
	var al := Label.new()
	al.text = "3D 世界模型文件:"
	al.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	asset_hdr.add_child(al)
	var fill_world_asset := func(world_key: String, fallback_name: String) -> void:
		var prep := BuiltInDemoWorldRegistry.ensure_prepared_for_server("", world_key)
		if not bool(prep.get("ok", false)):
			status_feedback.emit("准备内置世界资源失败", true)
			return
		_world_usdz_edit.text = str(prep.get("usdzPath", ""))
		_world_glb_edit.text = str(prep.get("glbPath", ""))
		_world_editing_clear_glb = false
		var cov := str(prep.get("coverPath", ""))
		if not cov.is_empty():
			_world_cover_edit.text = cov
			_world_editing_clear_cover = false
			_refresh_world_cover_preview(cov)
		if int(prep.get("defaultLayoutType", 0)) == 1 and _world_layout_opt != null:
			var lay_idx := _world_layout_opt.get_item_index(1)
			if lay_idx >= 0:
				_world_layout_opt.select(lay_idx)
		if _world_name_edit.text.strip_edges().is_empty():
			_world_name_edit.text = fallback_name
		_update_world_dialog_compat()

	var fill_spring := Button.new()
	fill_spring.text = "填入春季教室"
	fill_spring.add_theme_font_size_override("font_size", 11)
	fill_spring.pressed.connect(func() -> void: fill_world_asset.call(BuiltInDemoWorldRegistry.SPRING_CLASSROOM_ID, "春季教室"))
	asset_hdr.add_child(fill_spring)

	var fill_cinema := Button.new()
	fill_cinema.text = "填入私人影院"
	fill_cinema.add_theme_font_size_override("font_size", 11)
	fill_cinema.pressed.connect(func() -> void: fill_world_asset.call(BuiltInDemoWorldRegistry.PRIVATE_CINEMA_ID, "私人影院"))
	asset_hdr.add_child(fill_cinema)

	var u_row := HBoxContainer.new()
	u_row.add_theme_constant_override("separation", 6)
	wv.add_child(u_row)
	_world_usdz_edit = LineEdit.new()
	_world_usdz_edit.placeholder_text = "PICO 主模型 (.usdz / .bundle)..."
	_world_usdz_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_usdz_edit.text_changed.connect(func(_t: String) -> void: _update_world_dialog_compat())
	u_row.add_child(_world_usdz_edit)
	var ub := Button.new()
	ub.text = "浏览..."
	ub.pressed.connect(func() -> void: _world_usdz_fd.popup_centered_ratio(0.65))
	u_row.add_child(ub)
	var uc := Button.new()
	uc.text = "清除"
	uc.pressed.connect(func() -> void:
		_world_usdz_edit.text = ""
		_update_world_dialog_compat()
	)
	u_row.add_child(uc)

	var g_row := HBoxContainer.new()
	g_row.add_theme_constant_override("separation", 6)
	wv.add_child(g_row)
	_world_glb_edit = LineEdit.new()
	_world_glb_edit.placeholder_text = "桌面配套模型 (.glb / .gltf，可选)..."
	_world_glb_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_glb_edit.text_changed.connect(func(t: String) -> void:
		if not _world_editing_id.is_empty():
			_world_editing_clear_glb = t.strip_edges().is_empty()
		_update_world_dialog_compat()
	)
	g_row.add_child(_world_glb_edit)
	var gb := Button.new()
	gb.text = "浏览..."
	gb.pressed.connect(func() -> void: _world_glb_fd.popup_centered_ratio(0.65))
	g_row.add_child(gb)
	var gc := Button.new()
	gc.text = "清除"
	gc.pressed.connect(func() -> void:
		_world_glb_edit.text = ""
		_world_editing_clear_glb = true
		_update_world_dialog_compat()
	)
	g_row.add_child(gc)

	_world_compat_lbl = Label.new()
	_world_compat_lbl.add_theme_font_size_override("font_size", 11)
	_world_compat_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wv.add_child(_world_compat_lbl)

	var wrot := HBoxContainer.new()
	wrot.add_theme_constant_override("separation", 6)
	wv.add_child(wrot)
	var wrl := Label.new()
	wrl.text = "初始旋转 (°):"
	wrl.add_theme_font_size_override("font_size", 11)
	wrot.add_child(wrl)
	_world_rot_x_spin = _make_deg_spin("X")
	_world_rot_y_spin = _make_deg_spin("Y")
	_world_rot_z_spin = _make_deg_spin("Z")
	wrot.add_child(_world_rot_x_spin)
	wrot.add_child(_world_rot_y_spin)
	wrot.add_child(_world_rot_z_spin)

	var wcov := HBoxContainer.new()
	wcov.add_theme_constant_override("separation", 8)
	wv.add_child(wcov)
	var cpf := PanelContainer.new()
	cpf.custom_minimum_size = Vector2(72, 44)
	UiTheme.style_panel(cpf, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 6, 2, 2)
	wcov.add_child(cpf)
	_world_cover_preview = TextureRect.new()
	_world_cover_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_world_cover_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_world_cover_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_cover_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cpf.add_child(_world_cover_preview)
	_world_cover_edit = LineEdit.new()
	_world_cover_edit.placeholder_text = "封面图片 (.jpg / .png / .webp，可选)..."
	_world_cover_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_cover_edit.text_changed.connect(func(p: String) -> void:
		if not _world_editing_id.is_empty():
			_world_editing_clear_cover = p.strip_edges().is_empty()
		_refresh_world_cover_preview(p)
	)
	wcov.add_child(_world_cover_edit)
	var cb := Button.new()
	cb.text = "选择封面..."
	cb.pressed.connect(func() -> void: _world_cover_fd.popup_centered_ratio(0.65))
	wcov.add_child(cb)
	var cc := Button.new()
	cc.text = "清除"
	cc.pressed.connect(func() -> void:
		_world_cover_edit.text = ""
		_world_editing_clear_cover = true
		_refresh_world_cover_preview("")
	)
	wcov.add_child(cc)

	_world_delete_dlg = ConfirmationDialog.new()
	_world_delete_dlg.title = "确认删除世界"
	_world_delete_dlg.ok_button_text = "确认删除"
	_world_delete_dlg.cancel_button_text = "取消"
	_world_delete_dlg.confirmed.connect(_on_delete_world_confirmed)
	add_child(_world_delete_dlg)

	_world_usdz_fd = FileDialog.new()
	_world_usdz_fd.title = "选择世界 USDZ / Bundle 文件"
	_world_usdz_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_world_usdz_fd.access = FileDialog.ACCESS_FILESYSTEM
	_world_usdz_fd.filters = PackedStringArray(["*.usdz, *.bundle, *.usd, *.usdc, *.usda ; USD World Assets"])
	_world_usdz_fd.file_selected.connect(func(p: String) -> void:
		_world_usdz_edit.text = p
		var stem := p.get_file().get_basename()
		if _world_glb_edit.text.strip_edges().is_empty():
			var cand := p.get_base_dir().path_join(stem + ".glb")
			if FileAccess.file_exists(cand):
				_world_glb_edit.text = cand
				_world_editing_clear_glb = false
		if _world_name_edit.text.strip_edges().is_empty():
			_world_name_edit.text = stem
		_update_world_dialog_compat()
	)
	add_child(_world_usdz_fd)

	_world_glb_fd = FileDialog.new()
	_world_glb_fd.title = "选择世界 GLB / glTF 文件"
	_world_glb_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_world_glb_fd.access = FileDialog.ACCESS_FILESYSTEM
	_world_glb_fd.filters = PackedStringArray(["*.glb, *.gltf ; glTF 3D World Assets"])
	_world_glb_fd.file_selected.connect(func(p: String) -> void:
		_world_glb_edit.text = p
		_world_editing_clear_glb = false
		var stem := p.get_file().get_basename()
		if _world_usdz_edit.text.strip_edges().is_empty():
			for ext in [".usdz", ".bundle", ".usd"]:
				var cand := p.get_base_dir().path_join(stem + ext)
				if FileAccess.file_exists(cand):
					_world_usdz_edit.text = cand
					break
		if _world_name_edit.text.strip_edges().is_empty():
			_world_name_edit.text = stem
		_update_world_dialog_compat()
	)
	add_child(_world_glb_fd)

	_world_cover_fd = FileDialog.new()
	_world_cover_fd.title = "选择世界封面图"
	_world_cover_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_world_cover_fd.access = FileDialog.ACCESS_FILESYSTEM
	_world_cover_fd.filters = PackedStringArray(["*.jpg, *.jpeg, *.png, *.webp ; Cover Images"])
	_world_cover_fd.file_selected.connect(func(p: String) -> void:
		_world_cover_edit.text = p
		_world_editing_clear_cover = false
		_refresh_world_cover_preview(p)
	)
	add_child(_world_cover_fd)


func _refresh_world_cover_preview(path_raw: String) -> void:
	if _world_cover_preview == null:
		return
	var p := path_raw.strip_edges()
	if p.is_empty() or not FileAccess.file_exists(p):
		_world_cover_preview.texture = null
		return
	var img := Image.load_from_file(p)
	if img == null or img.is_empty():
		_world_cover_preview.texture = null
		return
	img.generate_mipmaps()
	_world_cover_preview.texture = ImageTexture.create_from_image(img)


func _update_world_dialog_compat() -> void:
	if _world_compat_lbl == null:
		return
	var u_p := _world_usdz_edit.text.strip_edges()
	var g_p := _world_glb_edit.text.strip_edges()
	var has_u := (not u_p.is_empty() and FileAccess.file_exists(u_p)) or (not _world_editing_id.is_empty() and not _world_editing_orig_asset_hash.is_empty())
	var has_g := (not g_p.is_empty() and FileAccess.file_exists(g_p)) or (not _world_editing_id.is_empty() and not _world_editing_clear_glb and not _world_editing_orig_glb_hash.is_empty())
	if has_u and has_g:
		_world_compat_lbl.text = "✓ 双端完整配置：PICO (.usdz/.bundle) 与 Godot 桌面端 (.glb) 均可进入"
		_world_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
	elif has_g:
		_world_compat_lbl.text = "ℹ 仅桌面端 (.glb)：Godot 端可正常进入"
		_world_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_ACCENT)
	elif has_u:
		_world_compat_lbl.text = "ℹ 仅 PICO 端 (.usdz/.bundle)：PICO 头显可正常进入"
		_world_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_ORANGE)
	else:
		_world_compat_lbl.text = "请至少选择一个 .usdz/.bundle 或 .glb 3D 世界文件"
		_world_compat_lbl.add_theme_color_override("font_color", UiTheme.COL_ORANGE)


func _open_world_dialog(existing: Dictionary) -> void:
	if _world_dlg == null or _manage_server_id.is_empty():
		status_feedback.emit("请先选择一个可管理的服务器", true)
		return
	_world_editing_server_id = _manage_server_id
	_world_editing_id = str(existing.get("worldId", "")).strip_edges()
	_world_editing_orig_asset_hash = str(existing.get("worldAssetHash", "")).strip_edges()
	_world_editing_orig_glb_hash = str(existing.get("worldGlbHash", "")).strip_edges()
	_world_editing_orig_cover_hash = str(existing.get("coverHash", "")).strip_edges()
	_world_editing_clear_glb = false
	_world_editing_clear_cover = false

	var conn := _find_conn(_world_editing_server_id)
	var is_local := bool(conn.get("isEmbedded", false)) or _world_editing_server_id == "__embedded__"
	var srv_name := str(conn.get("name", _world_editing_server_id))
	_world_dlg.title = ("编辑世界 · %s" % str(existing.get("name", ""))) if not _world_editing_id.is_empty() else "添加新 3D 世界"
	_world_dlg.ok_button_text = "保存修改" if not _world_editing_id.is_empty() else ("上传并添加" if not is_local else "添加到本地服")
	_world_dlg_srv_lbl.text = "目标服务器: %s (%s)" % [srv_name, "本地内置持久化" if is_local else "远端管理员流式上传"]

	_world_name_edit.text = str(existing.get("name", ""))
	_world_desc_edit.text = str(existing.get("description", ""))
	_world_auto_room_chk.button_pressed = bool(existing.get("autoCreatePersistentRoom", true))
	_world_max_spin.value = clampi(int(existing.get("defaultMaxPlayers", 8)), 2, 32)
	var lay_idx := _world_layout_opt.get_item_index(clampi(int(existing.get("defaultLayoutType", 0)), 0, 1))
	if lay_idx >= 0:
		_world_layout_opt.select(lay_idx)
	var rad := float(existing.get("defaultRoundRadius", 1.125))
	_world_radius_spin.value = clampf(rad if rad > 0.0 else 1.125, 0.6, 4.0)
	_world_usdz_edit.text = ""
	_world_glb_edit.text = ""
	_world_cover_edit.text = ""
	_refresh_world_cover_preview("")
	var rot_v := AppStateScript.parse_world_rotation_deg(existing.get("worldRotationDeg", null))
	_world_rot_x_spin.value = rot_v.x
	_world_rot_y_spin.value = rot_v.y
	_world_rot_z_spin.value = rot_v.z
	_update_world_dialog_compat()
	_world_dlg.popup_centered(Vector2i(590, 560))


func _on_world_dialog_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or _world_editing_server_id.is_empty():
		return
	var u_p := _world_usdz_edit.text.strip_edges()
	var g_p := _world_glb_edit.text.strip_edges()
	var c_p := _world_cover_edit.text.strip_edges()
	var is_edit := not _world_editing_id.is_empty()
	if (not is_edit) and u_p.is_empty() and g_p.is_empty():
		status_feedback.emit("请至少选择一个 .usdz/.bundle 或 .glb 文件", true)
		return
	var wname := _world_name_edit.text.strip_edges()
	if wname.is_empty():
		wname = (g_p.get_file().get_basename() if not g_p.is_empty() else (u_p.get_file().get_basename() if not u_p.is_empty() else "3D 世界"))
	var payload: Dictionary = {
		"name": wname,
		"description": _world_desc_edit.text.strip_edges(),
		"autoCreatePersistentRoom": _world_auto_room_chk.button_pressed,
		"defaultMaxPlayers": int(_world_max_spin.value),
		"defaultLayoutType": _world_layout_opt.get_selected_id(),
		"defaultRoundRadius": float(_world_radius_spin.value),
		"worldRotationDeg": [
			float(_world_rot_x_spin.value),
			float(_world_rot_y_spin.value),
			float(_world_rot_z_spin.value),
		],
	}
	if not u_p.is_empty():
		payload["usdzPath"] = u_p
	elif is_edit and not _world_editing_orig_asset_hash.is_empty():
		payload["worldAssetHash"] = _world_editing_orig_asset_hash
	if _world_editing_clear_glb and g_p.is_empty():
		payload["clearGlb"] = true
	elif not g_p.is_empty():
		payload["glbPath"] = g_p
	elif is_edit and not _world_editing_orig_glb_hash.is_empty():
		payload["worldGlbHash"] = _world_editing_orig_glb_hash
	if _world_editing_clear_cover and c_p.is_empty():
		payload["clearCover"] = true
	elif not c_p.is_empty():
		payload["coverPath"] = c_p
	elif is_edit and not _world_editing_orig_cover_hash.is_empty():
		payload["coverHash"] = _world_editing_orig_cover_hash

	status_feedback.emit("正在%s世界「%s」..." % ["保存" if is_edit else "添加", wname], false)
	var resp: Dictionary
	if is_edit:
		resp = await client.update_server_world(_world_editing_server_id, _world_editing_id, payload)
	else:
		resp = await client.create_server_world(_world_editing_server_id, payload)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("%s世界失败: %s" % ["保存" if is_edit else "添加", str(resp.get("error", ""))], true)
		return
	await client.get_server_rooms(_world_editing_server_id)
	status_feedback.emit("已%s世界「%s」" % ["保存" if is_edit else "添加", wname], false)
	_render_all()


func _prompt_delete_world(server_id: String, world_id: String, world_name: String) -> void:
	if world_id == AppStateScript.BUILT_IN_XR_WORLD_ID or world_id == AppStateScript.BUILT_IN_DEMO_WORLD_ID:
		status_feedback.emit("内置世界不可删除", true)
		return
	_world_deleting_server_id = server_id
	_world_deleting_id = world_id
	_world_deleting_name = world_name
	if _world_delete_dlg != null:
		_world_delete_dlg.dialog_text = "确定要永久删除世界「%s」吗？\n删除后该世界的常驻房间也会被一并清理。" % world_name
		_world_delete_dlg.popup_centered(Vector2i(400, 130))


func _on_delete_world_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or _world_deleting_server_id.is_empty() or _world_deleting_id.is_empty():
		return
	var resp: Dictionary = await client.delete_server_world(_world_deleting_server_id, _world_deleting_id)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("删除世界失败: " + str(resp.get("error", "")), true)
		return
	await client.get_server_rooms(_world_deleting_server_id)
	status_feedback.emit("已删除世界「%s」" % _world_deleting_name, false)
	_world_deleting_server_id = ""
	_world_deleting_id = ""
	_world_deleting_name = ""
	_render_all()


func _open_server_dialog(existing: Dictionary) -> void:
	_srv_edit_id = str(existing.get("id", ""))
	_srv_name_edit.text = str(existing.get("name", ""))
	_srv_host_edit.text = str(existing.get("host", "" if OS.has_feature("quest") else "127.0.0.1"))
	_srv_port_spin.value = float(existing.get("port", 25545))
	_srv_pwd_edit.text = ""
	_srv_auto_chk.button_pressed = bool(existing.get("autoConnect", true))
	_srv_dlg.popup_centered(Vector2i(400, 330))
	if OS.has_feature("quest"):
		var field := _srv_pwd_edit if bool(existing.get("passwordEnabled", false)) else _srv_host_edit
		field.grab_focus.call_deferred()


func _on_server_dialog_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var host := _srv_host_edit.text.strip_edges()
	if host.is_empty():
		status_feedback.emit("服务器地址不能为空", true)
		return
	if OS.has_feature("quest"):
		_srv_port_spin.apply()
	var payload: Dictionary = {
		"name": _srv_name_edit.text.strip_edges() if not _srv_name_edit.text.strip_edges().is_empty() else host,
		"host": host,
		"port": int(_srv_port_spin.value),
		"autoConnect": _srv_auto_chk.button_pressed,
	}
	if not _srv_pwd_edit.text.is_empty() or _srv_edit_id.is_empty():
		payload["password"] = _srv_pwd_edit.text
	var resp: Dictionary
	if _srv_edit_id.is_empty():
		resp = await client.add_server(payload)
	else:
		resp = await client.update_server(_srv_edit_id, payload)
	if bool(resp.get("ok", false)):
		await client.get_connections()
		status_feedback.emit("已保存服务器配置", false)
	else:
		status_feedback.emit("保存服务器失败: " + str(resp.get("error", "")), true)


func _on_scan_lan_pressed() -> void:
	_lan_status_lbl.text = "正在扫描局域网..."
	for ch in _lan_list_box.get_children():
		ch.queue_free()
	_lan_dlg.popup_centered(Vector2i(480, 340))
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var resp: Dictionary = await client.discover_lan_servers(25545)
	if not bool(resp.get("ok", false)):
		_lan_status_lbl.text = "扫描失败: " + str(resp.get("error", ""))
		return
	var d: Variant = resp.get("data", {})
	_lan_servers = d.get("servers", []) if typeof(d) == TYPE_DICTIONARY and typeof(d.get("servers")) == TYPE_ARRAY else []
	_lan_status_lbl.text = "发现 %d 台局域网服务器" % _lan_servers.size()
	for s_var in _lan_servers:
		if typeof(s_var) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = s_var
		# DiscoveryInfo uses host/name/players. Keep compatibility with older bridges.
		var host := str(s.get("host", s.get("ip", ""))).strip_edges()
		if host.is_empty():
			continue
		var server_name := str(s.get("name", s.get("serverName", host)))
		var port := int(s.get("port", 25545))
		var players := int(s.get("players", s.get("onlinePlayers", 0)))
		var needs_password := bool(s.get("passwordEnabled", false))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_lan_list_box.add_child(row)
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "%s (%s:%d · %d 人)" % [server_name, host, port, players]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(lbl)
		var save_btn := Button.new()
		save_btn.text = "输入密码" if needs_password else "收藏并连接"
		UiTheme.style_primary_button(save_btn)
		var saved_server := {"name": server_name, "host": host, "port": port, "autoConnect": true}
		save_btn.pressed.connect(func() -> void:
			if needs_password:
				_lan_dlg.hide()
				saved_server["passwordEnabled"] = true
				_open_server_dialog(saved_server)
				return
			var added: Dictionary = await client.add_server(saved_server)
			if not bool(added.get("ok", false)):
				_lan_status_lbl.text = "保存服务器失败：" + str(added.get("error", ""))
				return
			await client.get_connections()
			_lan_dlg.hide()
		)
		row.add_child(save_btn)


func _on_toggle_embedded_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null:
		return
	var running := state != null and bool(state.embedded_status.get("running", false))
	_emb_toggle_btn.disabled = true
	if running:
		var stop_resp: Dictionary = await client.stop_embedded_server()
		await client.get_connections()
		if bool(stop_resp.get("ok", false)):
			status_feedback.emit("已停止本地服务器", false)
		else:
			status_feedback.emit("停止本地服务器失败: " + str(stop_resp.get("error", "")), true)
	else:
		var resp: Dictionary = await client.start_embedded_server()
		if bool(resp.get("ok", false)):
			await client.get_connections()
			_render_all()
			status_feedback.emit("本地服务器已启动并自动接入", false)
		else:
			status_feedback.emit("启动本地服务器失败: " + str(resp.get("error", "")), true)
	_emb_toggle_btn.disabled = false
