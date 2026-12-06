class_name WorldsTab
extends MarginContainer

const UiTheme = preload("res://src/ui/UiTheme.gd")
const SeatingMath = preload("res://src/world/SeatingMath.gd")

signal status_feedback(msg: String, is_err: bool)
signal open_embedded_settings_requested()

var world_ctrl: Node = null

var _split_box: HBoxContainer = null
var _left_col: PanelContainer = null
var _servers_scroll: ScrollContainer = null
var _servers_box: VBoxContainer = null
var _emb_status_lbl: Label = null
var _emb_toggle_btn: Button = null

var _active_room_card: PanelContainer = null
var _active_room_title: Label = null
var _layout_round_btn: Button = null
var _layout_side_btn: Button = null
var _radius_slider: HSlider = null
var _radius_val_lbl: Label = null
var _seat_grid: GridContainer = null
var _seat_buttons: Array[Button] = []
var _world_default_btn: Button = null
var _world_xr_btn: Button = null
var _world_usd_btn: Button = null
var _world_sub_chk: CheckBox = null
var _xr_labels_chk: CheckBox = null
var _xr_wire_chk: CheckBox = null

var _sel_srv_title: Label = null
var _sel_srv_sub: Label = null
var _refresh_rooms_btn: Button = null
var _create_room_btn: Button = null
var _rooms_box: VBoxContainer = null

var _selected_server_id: String = ""
var _lan_servers: Array = []

# Dialogs
var _srv_dlg: AcceptDialog = null
var _srv_edit_id: String = ""
var _srv_name_edit: LineEdit = null
var _srv_host_edit: LineEdit = null
var _srv_port_spin: SpinBox = null
var _srv_pwd_edit: LineEdit = null
var _srv_auto_chk: CheckBox = null

var _room_dlg: AcceptDialog = null
var _room_name_edit: LineEdit = null
var _room_max_spin: SpinBox = null
var _room_layout_opt: OptionButton = null
var _room_radius_spin: SpinBox = null
var _room_world_opt: OptionButton = null

var _lan_dlg: AcceptDialog = null
var _lan_list_box: VBoxContainer = null
var _lan_status_lbl: Label = null

var _pwd_dlg: AcceptDialog = null
var _pwd_prompt_lbl: Label = null
var _pwd_input_edit: LineEdit = null
var _pending_pwd_action: Dictionary = {}

var _emb_quick_dlg: AcceptDialog = null
var _emb_q_name: LineEdit = null
var _emb_q_port: SpinBox = null
var _emb_q_pwd: LineEdit = null
var _emb_q_max: SpinBox = null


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
		or (_lan_dlg != null and _lan_dlg.visible) \
		or (_pwd_dlg != null and _pwd_dlg.visible) \
		or (_emb_quick_dlg != null and _emb_quick_dlg.visible)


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
	add_srv_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_primary_button(add_srv_btn)
	add_srv_btn.pressed.connect(func() -> void: _open_server_dialog({}))
	srv_hdr.add_child(add_srv_btn)

	var scan_btn := Button.new()
	scan_btn.text = "LAN 扫描"
	scan_btn.add_theme_font_size_override("font_size", 11)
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
	e_cfg_btn.add_theme_font_size_override("font_size", 11)
	e_cfg_btn.pressed.connect(func() -> void: open_embedded_settings_requested.emit())
	eh.add_child(e_cfg_btn)

	_emb_status_lbl = Label.new()
	_emb_status_lbl.text = "未启动 · 默认端口 25545"
	_emb_status_lbl.add_theme_font_size_override("font_size", 11)
	_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_emb_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ev.add_child(_emb_status_lbl)

	var eb_row := HBoxContainer.new()
	eb_row.add_theme_constant_override("separation", 6)
	ev.add_child(eb_row)
	_emb_toggle_btn = Button.new()
	_emb_toggle_btn.text = "新建本地服务器"
	_emb_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_emb_toggle_btn.add_theme_font_size_override("font_size", 12)
	UiTheme.style_primary_button(_emb_toggle_btn)
	_emb_toggle_btn.pressed.connect(_on_toggle_embedded_pressed)
	eb_row.add_child(_emb_toggle_btn)

	var emb_custom_btn := Button.new()
	emb_custom_btn.text = "快速创建"
	emb_custom_btn.add_theme_font_size_override("font_size", 11)
	emb_custom_btn.pressed.connect(_open_embedded_quick_dialog)
	eb_row.add_child(emb_custom_btn)

	# --- Right Column: Active Room Controls + Server Room Browser ---
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(right_panel, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 12, 10)
	_split_box.add_child(right_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	right_panel.add_child(rv)

	# Active Room Quick Control Card (visible only when in a room)
	_active_room_card = PanelContainer.new()
	_active_room_card.visible = false
	UiTheme.style_panel(_active_room_card, Color(0.039, 0.518, 1.0, 0.10), Color(0.039, 0.518, 1.0, 0.35), 9, 12, 10)
	rv.add_child(_active_room_card)

	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 6)
	_active_room_card.add_child(av)

	var ah := HBoxContainer.new()
	ah.add_theme_constant_override("separation", 8)
	av.add_child(ah)
	_active_room_title = Label.new()
	_active_room_title.text = "当前房间: #0 Public Lobby"
	_active_room_title.add_theme_font_size_override("font_size", 13)
	_active_room_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ah.add_child(_active_room_title)

	var leave_btn := Button.new()
	leave_btn.text = "离开房间"
	leave_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_danger_button(leave_btn)
	leave_btn.pressed.connect(_on_leave_room_pressed)
	ah.add_child(leave_btn)

	var ctrl_row := HFlowContainer.new()
	ctrl_row.add_theme_constant_override("h_separation", 8)
	ctrl_row.add_theme_constant_override("v_separation", 6)
	av.add_child(ctrl_row)

	var lay_box := HBoxContainer.new()
	lay_box.add_theme_constant_override("separation", 4)
	ctrl_row.add_child(lay_box)
	_layout_round_btn = Button.new()
	_layout_round_btn.text = "圆桌"
	_layout_round_btn.toggle_mode = true
	_layout_round_btn.add_theme_font_size_override("font_size", 11)
	_layout_round_btn.pressed.connect(func() -> void: _apply_room_layout(0))
	lay_box.add_child(_layout_round_btn)
	_layout_side_btn = Button.new()
	_layout_side_btn.text = "并排"
	_layout_side_btn.toggle_mode = true
	_layout_side_btn.add_theme_font_size_override("font_size", 11)
	_layout_side_btn.pressed.connect(func() -> void: _apply_room_layout(1))
	lay_box.add_child(_layout_side_btn)

	_radius_slider = HSlider.new()
	_radius_slider.min_value = 0.6
	_radius_slider.max_value = 3.0
	_radius_slider.step = 0.05
	_radius_slider.custom_minimum_size = Vector2(90, 0)
	_radius_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_radius_slider.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			_apply_room_radius(_radius_slider.value)
	)
	_radius_slider.value_changed.connect(func(v: float) -> void:
		if _radius_val_lbl != null:
			_radius_val_lbl.text = "%.2fm" % v
	)
	lay_box.add_child(_radius_slider)
	_radius_val_lbl = Label.new()
	_radius_val_lbl.text = "1.13m"
	_radius_val_lbl.add_theme_font_size_override("font_size", 11)
	_radius_val_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	lay_box.add_child(_radius_val_lbl)

	var w_box := HBoxContainer.new()
	w_box.add_theme_constant_override("separation", 4)
	ctrl_row.add_child(w_box)
	_world_default_btn = Button.new()
	_world_default_btn.text = "默认世界"
	_world_default_btn.toggle_mode = true
	_world_default_btn.add_theme_font_size_override("font_size", 11)
	_world_default_btn.pressed.connect(func() -> void: _apply_world_type(0))
	w_box.add_child(_world_default_btn)
	_world_xr_btn = Button.new()
	_world_xr_btn.text = "XR 扫描"
	_world_xr_btn.toggle_mode = true
	_world_xr_btn.add_theme_font_size_override("font_size", 11)
	_world_xr_btn.pressed.connect(func() -> void: _apply_world_type(1))
	w_box.add_child(_world_xr_btn)
	_world_usd_btn = Button.new()
	_world_usd_btn.text = "USD 预留"
	_world_usd_btn.toggle_mode = true
	_world_usd_btn.add_theme_font_size_override("font_size", 11)
	_world_usd_btn.pressed.connect(func() -> void: _apply_world_type(2))
	w_box.add_child(_world_usd_btn)

	_world_sub_chk = CheckBox.new()
	_world_sub_chk.text = "订阅世界"
	_world_sub_chk.button_pressed = true
	_world_sub_chk.add_theme_font_size_override("font_size", 11)
	_world_sub_chk.toggled.connect(func(on: bool) -> void:
		var s := get_node_or_null("/root/AppState")
		if s != null:
			s.set_world_subscribed_state(on)
		if not on and world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.clear()
		var c := get_node_or_null("/root/BridgeClient")
		if c != null:
			await c.set_world_subscribed(on)
	)
	ctrl_row.add_child(_world_sub_chk)

	_xr_labels_chk = CheckBox.new()
	_xr_labels_chk.text = "语义标签"
	_xr_labels_chk.button_pressed = true
	_xr_labels_chk.add_theme_font_size_override("font_size", 11)
	_xr_labels_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.set_labels_visible(on)
	)
	ctrl_row.add_child(_xr_labels_chk)

	_xr_wire_chk = CheckBox.new()
	_xr_wire_chk.text = "线框"
	_xr_wire_chk.add_theme_font_size_override("font_size", 11)
	_xr_wire_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.set_wireframe_enabled(on)
	)
	ctrl_row.add_child(_xr_wire_chk)

	var seat_row := HBoxContainer.new()
	seat_row.add_theme_constant_override("separation", 6)
	av.add_child(seat_row)
	var sl := Label.new()
	sl.text = "快速选座:"
	sl.add_theme_font_size_override("font_size", 11)
	sl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	seat_row.add_child(sl)
	_seat_grid = GridContainer.new()
	_seat_grid.columns = 8
	_seat_grid.add_theme_constant_override("h_separation", 4)
	_seat_grid.add_theme_constant_override("v_separation", 4)
	seat_row.add_child(_seat_grid)

	# Selected Server Header + Create Room
	var rh := HBoxContainer.new()
	rh.add_theme_constant_override("separation", 8)
	rv.add_child(rh)

	var rt_col := VBoxContainer.new()
	rt_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt_col.add_theme_constant_override("separation", 2)
	rh.add_child(rt_col)

	_sel_srv_title = Label.new()
	_sel_srv_title.text = "请选择左侧服务器查看房间列表"
	_sel_srv_title.add_theme_font_size_override("font_size", 15)
	_sel_srv_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	rt_col.add_child(_sel_srv_title)

	_sel_srv_sub = Label.new()
	_sel_srv_sub.text = "支持同时连接多台服务端并浏览各服务端世界"
	_sel_srv_sub.add_theme_font_size_override("font_size", 11)
	_sel_srv_sub.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_sel_srv_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	rt_col.add_child(_sel_srv_sub)

	_refresh_rooms_btn = Button.new()
	_refresh_rooms_btn.text = "刷新房间"
	_refresh_rooms_btn.pressed.connect(_on_refresh_selected_rooms)
	rh.add_child(_refresh_rooms_btn)

	_create_room_btn = Button.new()
	_create_room_btn.text = "+ 新建房间"
	UiTheme.style_primary_button(_create_room_btn)
	_create_room_btn.pressed.connect(_open_create_room_dialog)
	rh.add_child(_create_room_btn)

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

	# Create Room Dialog
	_room_dlg = AcceptDialog.new()
	_room_dlg.title = "在当前服务器创建新房间"
	_room_dlg.ok_button_text = "创建"
	_room_dlg.confirmed.connect(_on_create_room_confirmed)
	add_child(_room_dlg)
	var rmv := VBoxContainer.new()
	rmv.custom_minimum_size = Vector2(340, 0)
	rmv.add_theme_constant_override("separation", 8)
	_room_dlg.add_child(rmv)
	_room_name_edit = _add_labeled_edit(rmv, "房间名称:", "例如: 休闲茶室")
	var mx_lbl := Label.new()
	mx_lbl.text = "人数上限:"
	rmv.add_child(mx_lbl)
	_room_max_spin = SpinBox.new()
	_room_max_spin.min_value = 2
	_room_max_spin.max_value = 32
	_room_max_spin.value = 8
	rmv.add_child(_room_max_spin)
	var lay_lbl := Label.new()
	lay_lbl.text = "默认座位布局:"
	rmv.add_child(lay_lbl)
	_room_layout_opt = OptionButton.new()
	_room_layout_opt.add_item("Round (圆桌围坐)", 0)
	_room_layout_opt.add_item("Side-by-Side (并排)", 1)
	rmv.add_child(_room_layout_opt)
	var rad_lbl := Label.new()
	rad_lbl.text = "圆桌半径 (m):"
	rmv.add_child(rad_lbl)
	_room_radius_spin = SpinBox.new()
	_room_radius_spin.min_value = 0.6
	_room_radius_spin.max_value = 4.0
	_room_radius_spin.step = 0.05
	_room_radius_spin.value = 1.125
	rmv.add_child(_room_radius_spin)
	var wt_lbl := Label.new()
	wt_lbl.text = "世界类型:"
	rmv.add_child(wt_lbl)
	_room_world_opt = OptionButton.new()
	_room_world_opt.add_item("默认虚拟场景", 0)
	_room_world_opt.add_item("XR 实时网格空间", 1)
	rmv.add_child(_room_world_opt)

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

	# Quick Embedded Server Create Dialog
	_emb_quick_dlg = AcceptDialog.new()
	_emb_quick_dlg.title = "新建本地服务器"
	_emb_quick_dlg.ok_button_text = "保存并启动"
	_emb_quick_dlg.confirmed.connect(_on_embedded_quick_confirmed)
	add_child(_emb_quick_dlg)
	var eqv := VBoxContainer.new()
	eqv.custom_minimum_size = Vector2(350, 0)
	eqv.add_theme_constant_override("separation", 8)
	_emb_quick_dlg.add_child(eqv)
	_emb_q_name = _add_labeled_edit(eqv, "服务器名称:", "VRMLan 本地房间")
	var eql := Label.new()
	eql.text = "监听端口:"
	eqv.add_child(eql)
	_emb_q_port = SpinBox.new()
	_emb_q_port.min_value = 1024
	_emb_q_port.max_value = 65535
	_emb_q_port.value = 25545
	eqv.add_child(_emb_q_port)
	_emb_q_pwd = _add_labeled_edit(eqv, "访问密码 (留空无密码):", "")
	_emb_q_pwd.secret = true
	var eqm := Label.new()
	eqm.text = "大厅人数上限:"
	eqv.add_child(eqm)
	_emb_q_max = SpinBox.new()
	_emb_q_max.min_value = 2
	_emb_q_max.max_value = 32
	_emb_q_max.value = 8
	eqv.add_child(_emb_q_max)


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
	state.server_connections_updated.connect(func(_c: Array) -> void: _render_all())
	state.server_rooms_updated.connect(func(sid: String, _r: Array) -> void:
		if sid == _selected_server_id or _selected_server_id.is_empty():
			_render_rooms()
	)
	state.embedded_status_updated.connect(func(_st: Dictionary) -> void: _render_embedded_status())
	state.profiles_updated.connect(func(_s: Dictionary) -> void: _render_all())
	state.connected.connect(func(_w: Dictionary) -> void: _render_all())
	state.room_left.connect(func(_r: String) -> void: _render_all())
	state.disconnected.connect(func(_r: String) -> void: _render_all())
	state.room_switched.connect(func(_e: Dictionary) -> void: _render_active_room())
	state.room_layout_updated.connect(func(_e: Dictionary) -> void: _render_active_room())
	state.room_world_updated.connect(func(_e: Dictionary) -> void: _render_active_room())
	state.players_changed.connect(func() -> void: _render_active_room())
	state.seat_updated.connect(func(_e: Dictionary) -> void: _render_active_room())


func refresh() -> void:
	if not is_inside_tree():
		return
	_render_all()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.transport != null:
		await client.get_connections()
		if not _selected_server_id.is_empty():
			await client.get_server_rooms(_selected_server_id)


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
	_render_active_room()
	_render_rooms()


func _ensure_selected_server() -> void:
	var conns := _get_effective_connections()
	if conns.is_empty():
		_selected_server_id = ""
		return
	for c_var in conns:
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == _selected_server_id:
			return
	var state := get_node_or_null("/root/AppState")
	if state != null and not str(state.active_server_id).is_empty():
		for c_var in conns:
			if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == state.active_server_id:
				_selected_server_id = state.active_server_id
				return
	for c_var in conns:
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("state", "")) == "connected":
			_selected_server_id = str((c_var as Dictionary).get("id", ""))
			return
	if typeof(conns[0]) == TYPE_DICTIONARY:
		_selected_server_id = str((conns[0] as Dictionary).get("id", ""))


func _render_embedded_status() -> void:
	if not is_inside_tree() or _emb_status_lbl == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var st: Dictionary = state.embedded_status
	var running := bool(st.get("running", false))
	if running:
		var port := int(st.get("port", 25545))
		var cfg: Dictionary = st.get("config", {}) if typeof(st.get("config")) == TYPE_DICTIONARY else {}
		var sname := str(cfg.get("serverName", "本地服务器"))
		_emb_status_lbl.text = "● 运行中: %s (:%d)" % [sname, port]
		_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
		_emb_toggle_btn.text = "停止本地服"
		UiTheme.style_danger_button(_emb_toggle_btn)
	else:
		var cfg: Dictionary = st.get("config", {}) if typeof(st.get("config")) == TYPE_DICTIONARY else {}
		var port := int(cfg.get("port", 25545))
		_emb_status_lbl.text = "未启动 · 默认端口 :%d" % port
		_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_emb_toggle_btn.text = "新建本地服务器"
		UiTheme.style_primary_button(_emb_toggle_btn)


func _render_servers() -> void:
	if _servers_box == null:
		return
	for ch in _servers_box.get_children():
		ch.queue_free()

	var conns := _get_effective_connections()
	if conns.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "暂无已保存服务器。\n点击「+ 添加」或「新建本地服务器」。"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_servers_box.add_child(empty_lbl)
		return

	var state := get_node_or_null("/root/AppState")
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
		name_btn.text = str(c.get("name", c.get("addr", sid)))
		name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_btn.clip_text = true
		name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiTheme.style_nav_button(name_btn, is_sel)
		var cap_sid := sid
		name_btn.pressed.connect(func() -> void: _select_server(cap_sid))
		top.add_child(name_btn)

		var conn_btn := Button.new()
		conn_btn.add_theme_font_size_override("font_size", 11)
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
		var rooms_arr: Array = c.get("rooms", []) if typeof(c.get("rooms")) == TYPE_ARRAY else []
		var rtt := int(c.get("rttMs", -1))
		var status_txt := "离线"
		if in_room:
			status_txt = "正在房间: " + str(c.get("roomName", "#%d" % int(c.get("roomId", 0))))
		elif st_str == "connected":
			status_txt = "在线 · %d个房间%s" % [rooms_arr.size(), (" · %dms" % rtt) if rtt >= 0 else ""]
		elif st_str == "connecting":
			status_txt = "正在连接..."
		elif st_str == "reconnecting":
			status_txt = "断线重连中..."
		elif st_str == "error":
			var lerr := str(c.get("lastError", "连接失败"))
			status_txt = "错误: " + lerr
		var prefix := "[本地] " if is_emb else ""
		sub.text = "%s%s · %s" % [prefix, str(c.get("addr", "")), status_txt]
		sub.add_theme_font_size_override("font_size", 11)
		sub.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		cv.add_child(sub)


func _render_active_room() -> void:
	if not is_inside_tree() or _active_room_card == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null or not bool(state.session_connected):
		_active_room_card.visible = false
		return
	_active_room_card.visible = true
	var rname := str(state.room_name) if not str(state.room_name).is_empty() else "Public Lobby"
	_active_room_title.text = "当前房间: #%d %s (%d/%d 人)" % [int(state.room_id), rname, state.players.size(), int(state.room_max_players)]

	var is_round := int(state.room_layout_type) == 0
	_layout_round_btn.set_pressed_no_signal(is_round)
	_layout_side_btn.set_pressed_no_signal(not is_round)
	UiTheme.style_toggle_chip(_layout_round_btn, is_round)
	UiTheme.style_toggle_chip(_layout_side_btn, not is_round)
	_radius_slider.set_value_no_signal(float(state.room_round_radius))
	_radius_val_lbl.text = "%.2fm" % float(state.room_round_radius)
	_radius_slider.visible = is_round
	_radius_val_lbl.visible = is_round

	var wt := int(state.room_world_type)
	_world_default_btn.set_pressed_no_signal(wt == 0)
	_world_xr_btn.set_pressed_no_signal(wt == 1)
	_world_usd_btn.set_pressed_no_signal(wt == 2)
	UiTheme.style_toggle_chip(_world_default_btn, wt == 0)
	UiTheme.style_toggle_chip(_world_xr_btn, wt == 1)
	UiTheme.style_toggle_chip(_world_usd_btn, wt == 2)
	_world_sub_chk.set_pressed_no_signal(bool(state.world_subscribed))

	for ch in _seat_grid.get_children():
		ch.queue_free()
	_seat_buttons.clear()
	var total := maxi(4, int(state.room_max_players))
	var occ: Dictionary = {}
	for pid in state.players.keys():
		var p: Dictionary = state.players[pid]
		occ[int(p.get("seatIndex", -1))] = int(pid)
	for i in range(total):
		var sb := Button.new()
		sb.text = "#%d" % i
		sb.custom_minimum_size = Vector2(36, 26)
		sb.add_theme_font_size_override("font_size", 11)
		if i == int(state.local_seat_index):
			UiTheme.style_seat_button(sb, "mine")
		elif occ.has(i):
			sb.disabled = true
			UiTheme.style_seat_button(sb, "occupied")
		else:
			UiTheme.style_seat_button(sb, "empty")
		var cap_i := i
		sb.pressed.connect(func() -> void:
			var client := get_node_or_null("/root/BridgeClient")
			if client != null:
				await client.select_seat(cap_i)
		)
		_seat_grid.add_child(sb)
		_seat_buttons.append(sb)


func _render_rooms() -> void:
	if not is_inside_tree() or _rooms_box == null:
		return
	for ch in _rooms_box.get_children():
		ch.queue_free()

	var conn := _find_conn(_selected_server_id)
	if conn.is_empty():
		_sel_srv_title.text = "世界与房间浏览器"
		_sel_srv_sub.text = "请在左侧添加、连接或新建一台服务器"
		_refresh_rooms_btn.disabled = true
		_create_room_btn.disabled = true
		return

	var sid := str(conn.get("id", ""))
	var st_str := str(conn.get("state", "disconnected"))
	_sel_srv_title.text = "%s — 房间列表" % str(conn.get("name", sid))
	_sel_srv_sub.text = "%s · 状态: %s" % [str(conn.get("addr", "")), st_str]
	_refresh_rooms_btn.disabled = false
	_create_room_btn.disabled = false

	var state := get_node_or_null("/root/AppState")
	var rooms: Array = []
	if state != null and state.server_rooms_by_id.has(sid):
		var cached: Variant = state.server_rooms_by_id[sid]
		if typeof(cached) == TYPE_ARRAY:
			rooms = cached
	elif typeof(conn.get("rooms", null)) == TYPE_ARRAY:
		rooms = conn["rooms"]

	if rooms.is_empty():
		var hint := Label.new()
		if st_str != "connected":
			hint.text = "服务器尚未建立长连接。点击左侧「连接」或右上角「刷新房间」获取房间列表。"
		else:
			hint.text = "当前服务端暂无房间列表数据，点击「刷新房间」或「+ 新建房间」。"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_rooms_box.add_child(hint)
		return

	for r_var in rooms:
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var rid := int(r.get("roomId", 0))
		var rname := str(r.get("name", "Public Lobby" if rid == 0 else "Room #%d" % rid))
		var pcount := int(r.get("playerCount", 0))
		var max_p := int(r.get("maxPlayers", 7))
		var layout_txt := "并排" if int(r.get("layoutType", 0)) == 1 else "圆桌"
		var wt := int(r.get("worldType", 0))
		var world_txt := "XR扫描" if wt == 1 else ("USD" if wt == 2 else "虚拟场景")
		var is_current: bool = state != null and bool(state.session_connected) and state.active_server_id == sid and int(state.room_id) == rid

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

		var title := Label.new()
		title.text = "#%d · %s" % [rid, rname]
		title.add_theme_font_size_override("font_size", 14)
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		info.add_child(title)

		var meta := Label.new()
		meta.text = "玩家 %d / %d  ·  布局: %s  ·  世界: %s" % [pcount, max_p, layout_txt, world_txt]
		meta.add_theme_font_size_override("font_size", 11)
		meta.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		info.add_child(meta)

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
	_selected_server_id = sid
	_render_servers()
	_render_rooms()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and not sid.is_empty():
		await client.get_server_rooms(sid)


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
	status_feedback.emit("正在加入房间 #%d..." % rid, false)
	var resp: Dictionary = await client.join_server_room(sid, rid, addr, pwd)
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
	if _selected_server_id.is_empty():
		return
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var resp: Dictionary = await client.get_server_rooms(_selected_server_id)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("刷新房间失败: " + str(resp.get("error", "")), true)
	else:
		status_feedback.emit("房间列表已更新", false)


func _open_create_room_dialog() -> void:
	if _selected_server_id.is_empty():
		return
	_room_name_edit.text = "新房间"
	_room_dlg.popup_centered(Vector2i(380, 310))


func _on_create_room_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or _selected_server_id.is_empty():
		return
	var rname := _room_name_edit.text.strip_edges()
	if rname.is_empty():
		rname = "新房间"
	var payload := {
		"name": rname,
		"maxPlayers": int(_room_max_spin.value),
		"layoutType": _room_layout_opt.get_selected_id(),
		"roundRadius": float(_room_radius_spin.value),
		"worldType": _room_world_opt.get_selected_id(),
	}
	var resp: Dictionary = await client.create_server_room(_selected_server_id, payload)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("创建房间失败: " + str(resp.get("error", "")), true)
	else:
		status_feedback.emit("已创建房间「%s」" % rname, false)
		_render_rooms()


func _open_server_dialog(existing: Dictionary) -> void:
	_srv_edit_id = str(existing.get("id", ""))
	_srv_name_edit.text = str(existing.get("name", ""))
	_srv_host_edit.text = str(existing.get("host", "127.0.0.1"))
	_srv_port_spin.value = float(existing.get("port", 25545))
	_srv_pwd_edit.text = ""
	_srv_auto_chk.button_pressed = bool(existing.get("autoConnect", true))
	_srv_dlg.popup_centered(Vector2i(400, 330))


func _on_server_dialog_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var host := _srv_host_edit.text.strip_edges()
	if host.is_empty():
		status_feedback.emit("服务器地址不能为空", true)
		return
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
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_lan_list_box.add_child(row)
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "%s (%s:%d · %d 人)" % [str(s.get("serverName", "Server")), str(s.get("ip", "")), int(s.get("port", 25545)), int(s.get("onlinePlayers", 0))]
		row.add_child(lbl)
		var save_btn := Button.new()
		save_btn.text = "收藏并连接"
		UiTheme.style_primary_button(save_btn)
		var cap_s := s
		save_btn.pressed.connect(func() -> void:
			await client.add_server({
				"name": str(cap_s.get("serverName", cap_s.get("ip", ""))),
				"host": str(cap_s.get("ip", "127.0.0.1")),
				"port": int(cap_s.get("port", 25545)),
				"autoConnect": true,
			})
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
		await client.stop_embedded_server()
		status_feedback.emit("已停止本地内置服务器", false)
	else:
		var cfg: Dictionary = state.embedded_status.get("config", {}) if (state != null and typeof(state.embedded_status.get("config")) == TYPE_DICTIONARY) else {}
		var resp: Dictionary = await client.start_embedded_server(cfg)
		if bool(resp.get("ok", false)):
			await client.get_connections()
			_selected_server_id = "__embedded__"
			status_feedback.emit("本地服务器已启动并自动接入", false)
		else:
			status_feedback.emit("启动本地服务器失败: " + str(resp.get("error", "")), true)
	_emb_toggle_btn.disabled = false


func _open_embedded_quick_dialog() -> void:
	var state := get_node_or_null("/root/AppState")
	var cfg: Dictionary = {}
	if state != null and typeof(state.embedded_status.get("config")) == TYPE_DICTIONARY:
		cfg = state.embedded_status["config"]
	_emb_q_name.text = str(cfg.get("serverName", "VRMLan 本地房间"))
	_emb_q_port.value = float(cfg.get("port", 25545))
	_emb_q_pwd.text = str(cfg.get("roomPassword", ""))
	_emb_q_max.value = float(cfg.get("maxPlayers", 8))
	_emb_quick_dlg.popup_centered(Vector2i(390, 290))


func _on_embedded_quick_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var cfg := {
		"serverName": _emb_q_name.text.strip_edges() if not _emb_q_name.text.strip_edges().is_empty() else "VRMLan 本地房间",
		"port": int(_emb_q_port.value),
		"roomPassword": _emb_q_pwd.text,
		"maxPlayers": int(_emb_q_max.value),
		"enableLanDiscovery": true,
	}
	var resp: Dictionary = await client.start_embedded_server(cfg)
	if bool(resp.get("ok", false)):
		await client.get_connections()
		_selected_server_id = "__embedded__"
		_render_all()
		status_feedback.emit("已创建并启动本地服务器", false)
	else:
		status_feedback.emit("启动本地服务器失败: " + str(resp.get("error", "")), true)


func _on_leave_room_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.leave_room()
		await client.get_connections()


func _apply_room_layout(lt: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.update_room_layout(lt, float(_radius_slider.value))


func _apply_room_radius(rad: float) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client != null and state != null:
		await client.update_room_layout(int(state.room_layout_type), rad)


func _apply_world_type(wt: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.update_room_world("set_type", wt, "")
