extends Control

const UiTheme = preload("res://src/ui/UiTheme.gd")

signal local_vrm_selected(bytes: PackedByteArray, file_name: String)

# Top toolbar
var _profile_opt: OptionButton = null
var _emb_pill: PanelContainer = null
var _emb_pill_lbl: Label = null
var _emb_toggle_btn: Button = null
var _emb_join_btn: Button = null

# Banner & main lists
var _banner_panel: PanelContainer = null
var _banner_lbl: Label = null
var _saved_count_lbl: Label = null
var _saved_list: ItemList = null
var _lan_port_spin: SpinBox = null
var _lan_scan_lbl: Label = null
var _lan_list: ItemList = null

# Bottom status bar
var _statusbar_profile_lbl: Label = null
var _statusbar_emb_copy_btn: Button = null

# Profile Modal
var _profile_dlg: AcceptDialog = null
var _modal_profile_opt: OptionButton = null
var _prof_name_edit: LineEdit = null
var _prof_uuid_edit: LineEdit = null
var _prof_avatar_lbl: Label = null
var _prof_vrm_clear_btn: Button = null
var _prof_vrm_fd: FileDialog = null

# Model Library Modal
var _models_dlg: AcceptDialog = null
var _models_list: ItemList = null
var _models_feedback_lbl: Label = null
var _models_add_fd: FileDialog = null
var _models_reloc_fd: FileDialog = null
var _models_reloc_id: String = ""
var _model_rename_dlg: AcceptDialog = null
var _model_rename_edit: LineEdit = null
var _model_rename_id: String = ""

# Server Add/Edit, Direct Connect, Password, Confirm
var _server_dlg: AcceptDialog = null
var _srv_name_edit: LineEdit = null
var _srv_host_edit: LineEdit = null
var _srv_port_spin: SpinBox = null
var _server_edit_id: String = ""

var _direct_dlg: AcceptDialog = null
var _direct_host_edit: LineEdit = null
var _direct_port_spin: SpinBox = null
var _direct_pwd_edit: LineEdit = null

var _pwd_dlg: AcceptDialog = null
var _pwd_target_lbl: Label = null
var _pwd_input: LineEdit = null
var _pwd_target_addr: String = ""

var _confirm_dlg: ConfirmationDialog = null
var _confirm_action: Callable = Callable()

# Embedded Server Modal
var _emb_dlg: AcceptDialog = null
var _emb_modal_status_lbl: Label = null
var _emb_modal_cache_lbl: Label = null
var _emb_modal_join_btn: Button = null
var _emb_name_edit: LineEdit = null
var _emb_port_spin: SpinBox = null
var _emb_pwd_edit: LineEdit = null
var _emb_max_players_spin: SpinBox = null
var _emb_voice_dist_spin: SpinBox = null
var _emb_layout_opt: OptionButton = null
var _emb_lan_chk: CheckBox = null
var _emb_lan_chips_box: HBoxContainer = null
var _emb_modal_toggle_btn: Button = null

var _profiles_cache: Array = []
var _saved_servers_cache: Array = []
var _ping_results: Dictionary = {}
var _lan_servers_cache: Array = []
var _models_cache: Array = []
var _sidecar_ready: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_bind_state()


func set_sidecar_status(msg: String, ready: bool = true) -> void:
	_sidecar_ready = ready
	if not msg.is_empty():
		_show_banner(msg)


func refresh_all() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or not client.is_sidecar_running():
		return
	await client.get_profiles()
	await client.get_embedded_server_status()
	await _on_ping_all_pressed()
	await _on_scan_lan_pressed()


func open_models_modal() -> void:
	if _models_dlg != null:
		_models_dlg.popup_centered(Vector2i(660, 460))


func _show_banner(msg: String) -> void:
	if _banner_lbl == null or _banner_panel == null:
		return
	_banner_lbl.text = msg
	_banner_panel.visible = not msg.is_empty()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.06, 0.11, 0.56)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 10)
	margin.add_child(root_vbox)

	# --- 1. Top Unified Toolbar ---
	var top_panel := PanelContainer.new()
	root_vbox.add_child(top_panel)
	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 8)
	top_panel.add_child(top_hbox)

	var brand := Label.new()
	brand.text = "VRMLanGodot"
	brand.add_theme_font_size_override("font_size", 18)
	top_hbox.add_child(brand)
	top_hbox.add_child(VSeparator.new())

	_profile_opt = OptionButton.new()
	_profile_opt.custom_minimum_size = Vector2(150, 0)
	_profile_opt.item_selected.connect(_on_profile_selected)
	top_hbox.add_child(_profile_opt)

	var prof_btn := Button.new()
	prof_btn.text = "角色配置"
	prof_btn.pressed.connect(func() -> void: _profile_dlg.popup_centered(Vector2i(540, 390)))
	top_hbox.add_child(prof_btn)

	var models_btn := Button.new()
	models_btn.text = "模型库"
	models_btn.pressed.connect(open_models_modal)
	top_hbox.add_child(models_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(spacer)

	_emb_pill = PanelContainer.new()
	UiTheme.style_pill(_emb_pill, false)
	top_hbox.add_child(_emb_pill)
	_emb_pill_lbl = Label.new()
	_emb_pill_lbl.text = "内置服未运行"
	_emb_pill.add_child(_emb_pill_lbl)

	_emb_toggle_btn = Button.new()
	_emb_toggle_btn.text = "启动内置服"
	_emb_toggle_btn.pressed.connect(_on_toggle_embedded_server)
	top_hbox.add_child(_emb_toggle_btn)

	_emb_join_btn = Button.new()
	_emb_join_btn.text = "加入本机"
	_emb_join_btn.visible = false
	UiTheme.style_primary_button(_emb_join_btn)
	_emb_join_btn.pressed.connect(_on_join_localhost_pressed)
	top_hbox.add_child(_emb_join_btn)

	var emb_set_btn := Button.new()
	emb_set_btn.text = "服务端设置"
	emb_set_btn.pressed.connect(func() -> void: _emb_dlg.popup_centered(Vector2i(560, 480)))
	top_hbox.add_child(emb_set_btn)

	# --- 2. Dismissible Banner ---
	_banner_panel = PanelContainer.new()
	_banner_panel.visible = false
	root_vbox.add_child(_banner_panel)
	var b_row := HBoxContainer.new()
	_banner_panel.add_child(b_row)
	_banner_lbl = Label.new()
	_banner_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b_row.add_child(_banner_lbl)
	var b_close := Button.new()
	b_close.text = "×"
	b_close.pressed.connect(func() -> void: _banner_panel.visible = false)
	b_row.add_child(b_close)

	# --- 3. Split Workspace: Saved Servers | LAN Worlds ---
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 600
	root_vbox.add_child(split)

	# Left: 收藏服务器
	var left_panel := PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left_panel)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	left_panel.add_child(lv)

	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 6)
	lv.add_child(sh)
	var st := Label.new()
	st.text = "收藏服务器"
	st.add_theme_font_size_override("font_size", 16)
	sh.add_child(st)
	_saved_count_lbl = Label.new()
	_saved_count_lbl.text = "(0)"
	_saved_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(_saved_count_lbl)

	var add_srv := Button.new()
	add_srv.text = "+ 添加服务器"
	UiTheme.style_primary_button(add_srv)
	add_srv.pressed.connect(func() -> void: _open_server_dialog(""))
	sh.add_child(add_srv)

	var dir_btn := Button.new()
	dir_btn.text = "直接连接"
	dir_btn.pressed.connect(func() -> void: _direct_dlg.popup_centered(Vector2i(430, 260)))
	sh.add_child(dir_btn)

	var ref_srv := Button.new()
	ref_srv.text = "刷新状态"
	ref_srv.pressed.connect(_on_ping_all_pressed)
	sh.add_child(ref_srv)

	_saved_list = ItemList.new()
	_saved_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_saved_list.item_activated.connect(_join_saved_idx)
	lv.add_child(_saved_list)

	var s_foot := HBoxContainer.new()
	s_foot.add_theme_constant_override("separation", 8)
	lv.add_child(s_foot)
	var join_srv_btn := Button.new()
	join_srv_btn.text = "立即加入选中"
	join_srv_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_primary_button(join_srv_btn)
	join_srv_btn.pressed.connect(func() -> void:
		var sel := _saved_list.get_selected_items()
		if not sel.is_empty():
			await _join_saved_idx(sel[0])
	)
	s_foot.add_child(join_srv_btn)

	var edit_srv_btn := Button.new()
	edit_srv_btn.text = "编辑"
	edit_srv_btn.pressed.connect(_on_edit_selected_server)
	s_foot.add_child(edit_srv_btn)

	var del_srv_btn := Button.new()
	del_srv_btn.text = "删除"
	UiTheme.style_danger_button(del_srv_btn)
	del_srv_btn.pressed.connect(_on_delete_selected_server)
	s_foot.add_child(del_srv_btn)

	# Right: 局域网世界
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right_panel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right_panel.add_child(rv)

	var lh := HBoxContainer.new()
	lh.add_theme_constant_override("separation", 6)
	rv.add_child(lh)
	var lt := Label.new()
	lt.text = "局域网世界"
	lt.add_theme_font_size_override("font_size", 16)
	lh.add_child(lt)
	_lan_scan_lbl = Label.new()
	_lan_scan_lbl.text = "准备就绪"
	_lan_scan_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lh.add_child(_lan_scan_lbl)

	lh.add_child(_mk_lbl("扫描端口"))
	_lan_port_spin = SpinBox.new()
	_lan_port_spin.min_value = 1
	_lan_port_spin.max_value = 65535
	_lan_port_spin.value = 25545
	lh.add_child(_lan_port_spin)

	var scan_btn := Button.new()
	scan_btn.text = "扫描局域网"
	scan_btn.pressed.connect(_on_scan_lan_pressed)
	lh.add_child(scan_btn)

	_lan_list = ItemList.new()
	_lan_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lan_list.item_activated.connect(_join_lan_idx)
	rv.add_child(_lan_list)

	var join_lan_btn := Button.new()
	join_lan_btn.text = "加入选中的局域网世界"
	UiTheme.style_primary_button(join_lan_btn)
	join_lan_btn.pressed.connect(func() -> void:
		var sel := _lan_list.get_selected_items()
		if not sel.is_empty():
			await _join_lan_idx(sel[0])
	)
	rv.add_child(join_lan_btn)

	# --- 4. Bottom Status Bar ---
	var foot := PanelContainer.new()
	root_vbox.add_child(foot)
	var fh := HBoxContainer.new()
	foot.add_child(fh)
	_statusbar_profile_lbl = Label.new()
	_statusbar_profile_lbl.text = "正在加载玩家角色..."
	_statusbar_profile_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fh.add_child(_statusbar_profile_lbl)
	_statusbar_emb_copy_btn = Button.new()
	_statusbar_emb_copy_btn.visible = false
	_statusbar_emb_copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(_statusbar_emb_copy_btn.text.replace("复制本机地址: ", ""))
		_show_banner("已复制局域网联机地址: " + _statusbar_emb_copy_btn.text.replace("复制本机地址: ", ""))
	)
	fh.add_child(_statusbar_emb_copy_btn)

	_build_dialogs()


func _build_dialogs() -> void:
	# Modal 1: 角色配置管理
	_profile_dlg = AcceptDialog.new()
	_profile_dlg.title = "角色配置管理"
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 10)
	pv.custom_minimum_size = Vector2(500, 310)
	_profile_dlg.add_child(pv)

	pv.add_child(_mk_lbl("已保存的角色档案:"))
	var pr1 := HBoxContainer.new()
	pr1.add_theme_constant_override("separation", 6)
	pv.add_child(pr1)
	_modal_profile_opt = OptionButton.new()
	_modal_profile_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_profile_opt.item_selected.connect(_on_profile_selected)
	pr1.add_child(_modal_profile_opt)

	var new_p := Button.new()
	new_p.text = "+ 新建"
	new_p.pressed.connect(_on_create_profile_pressed)
	pr1.add_child(new_p)

	var del_p := Button.new()
	del_p.text = "删除"
	UiTheme.style_danger_button(del_p)
	del_p.pressed.connect(_on_delete_profile_requested)
	pr1.add_child(del_p)

	pv.add_child(_mk_lbl("玩家昵称:"))
	var pr2 := HBoxContainer.new()
	pr2.add_theme_constant_override("separation", 6)
	pv.add_child(pr2)
	_prof_name_edit = LineEdit.new()
	_prof_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prof_name_edit.max_length = 24
	_prof_name_edit.text_submitted.connect(func(_t: String) -> void: await _on_save_profile_name())
	pr2.add_child(_prof_name_edit)
	var save_n := Button.new()
	save_n.text = "保存昵称"
	save_n.pressed.connect(_on_save_profile_name)
	pr2.add_child(save_n)

	pv.add_child(_mk_lbl("玩家 UUID（服务端唯一身份标识）:"))
	var pr3 := HBoxContainer.new()
	pr3.add_theme_constant_override("separation", 6)
	pv.add_child(pr3)
	_prof_uuid_edit = LineEdit.new()
	_prof_uuid_edit.editable = false
	_prof_uuid_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pr3.add_child(_prof_uuid_edit)
	var copy_u := Button.new()
	copy_u.text = "复制 UUID"
	copy_u.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(_prof_uuid_edit.text)
		_show_banner("已复制 UUID: " + _prof_uuid_edit.text)
	)
	pr3.add_child(copy_u)

	pv.add_child(_mk_lbl("默认绑定 VRM 模型（进房自动恢复）:"))
	var pr4 := HBoxContainer.new()
	pr4.add_theme_constant_override("separation", 6)
	pv.add_child(pr4)
	_prof_avatar_lbl = Label.new()
	_prof_avatar_lbl.text = "默认占位体（未绑定 VRM）"
	_prof_avatar_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pr4.add_child(_prof_avatar_lbl)

	var from_lib := Button.new()
	from_lib.text = "从模型库选择"
	UiTheme.style_primary_button(from_lib)
	from_lib.pressed.connect(func() -> void:
		_profile_dlg.hide()
		open_models_modal()
	)
	pr4.add_child(from_lib)

	var imp_p_vrm := Button.new()
	imp_p_vrm.text = "直接导入"
	imp_p_vrm.pressed.connect(func() -> void: _prof_vrm_fd.popup_centered_ratio(0.65))
	pr4.add_child(imp_p_vrm)

	_prof_vrm_clear_btn = Button.new()
	_prof_vrm_clear_btn.text = "解绑"
	_prof_vrm_clear_btn.visible = false
	_prof_vrm_clear_btn.pressed.connect(_on_clear_profile_avatar)
	pr4.add_child(_prof_vrm_clear_btn)
	add_child(_profile_dlg)

	_prof_vrm_fd = FileDialog.new()
	_prof_vrm_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_prof_vrm_fd.access = FileDialog.ACCESS_FILESYSTEM
	_prof_vrm_fd.filters = PackedStringArray(["*.vrm ; VRM Avatar Files"])
	_prof_vrm_fd.file_selected.connect(_on_profile_vrm_imported)
	add_child(_prof_vrm_fd)

	# Modal 2: VRM 模型库管理
	_models_dlg = AcceptDialog.new()
	_models_dlg.title = "VRM 模型库管理"
	var mv := VBoxContainer.new()
	mv.custom_minimum_size = Vector2(620, 380)
	mv.add_theme_constant_override("separation", 8)
	_models_dlg.add_child(mv)

	_models_feedback_lbl = Label.new()
	_models_feedback_lbl.text = "通过原路径索引模型；从列表移除仅删除记录，绝不删除磁盘原文件"
	mv.add_child(_models_feedback_lbl)

	var mb := HBoxContainer.new()
	mb.add_theme_constant_override("separation", 6)
	mv.add_child(mb)
	var add_m := Button.new()
	add_m.text = "+ 添加模型..."
	UiTheme.style_primary_button(add_m)
	add_m.pressed.connect(func() -> void: _models_add_fd.popup_centered_ratio(0.65))
	mb.add_child(add_m)
	var sel_m := Button.new()
	sel_m.text = "绑定到当前角色"
	sel_m.pressed.connect(_on_use_selected_model)
	mb.add_child(sel_m)
	var ren_m := Button.new()
	ren_m.text = "重命名"
	ren_m.pressed.connect(_on_rename_selected_model)
	mb.add_child(ren_m)
	var rel_m := Button.new()
	rel_m.text = "重定位..."
	rel_m.pressed.connect(_on_relocate_selected_model)
	mb.add_child(rel_m)
	var del_m := Button.new()
	del_m.text = "移除"
	UiTheme.style_danger_button(del_m)
	del_m.pressed.connect(_on_remove_selected_model)
	mb.add_child(del_m)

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
	_model_rename_dlg.title = "修改模型别名"
	_model_rename_edit = LineEdit.new()
	_model_rename_dlg.add_child(_model_rename_edit)
	_model_rename_dlg.confirmed.connect(_on_model_rename_confirmed)
	add_child(_model_rename_dlg)

	# Modal 3: 添加 / 编辑服务器
	_server_dlg = AcceptDialog.new()
	_server_dlg.title = "添加服务器"
	var sv := VBoxContainer.new()
	sv.custom_minimum_size = Vector2(360, 170)
	_server_dlg.add_child(sv)
	_srv_name_edit = LineEdit.new()
	_srv_name_edit.placeholder_text = "服务器名称（如：宿舍联机服）"
	sv.add_child(_srv_name_edit)
	_srv_host_edit = LineEdit.new()
	_srv_host_edit.placeholder_text = "IP 或域名（如 127.0.0.1）"
	sv.add_child(_srv_host_edit)
	_srv_port_spin = SpinBox.new()
	_srv_port_spin.min_value = 1
	_srv_port_spin.max_value = 65535
	_srv_port_spin.value = 25545
	sv.add_child(_srv_port_spin)
	_server_dlg.confirmed.connect(_on_server_dlg_confirmed)
	add_child(_server_dlg)

	# Modal 4: 直接连接
	_direct_dlg = AcceptDialog.new()
	_direct_dlg.title = "直接连接服务器"
	_direct_dlg.ok_button_text = "立即加入"
	var dv := VBoxContainer.new()
	dv.custom_minimum_size = Vector2(390, 180)
	_direct_dlg.add_child(dv)
	dv.add_child(_mk_lbl("服务器地址（支持粘贴 host:port）:"))
	_direct_host_edit = LineEdit.new()
	_direct_host_edit.text = "127.0.0.1"
	dv.add_child(_direct_host_edit)
	dv.add_child(_mk_lbl("端口:"))
	_direct_port_spin = SpinBox.new()
	_direct_port_spin.min_value = 1
	_direct_port_spin.max_value = 65535
	_direct_port_spin.value = 25545
	dv.add_child(_direct_port_spin)
	dv.add_child(_mk_lbl("房间密码（可选）:"))
	_direct_pwd_edit = LineEdit.new()
	_direct_pwd_edit.secret = true
	_direct_pwd_edit.placeholder_text = "无密码留空"
	dv.add_child(_direct_pwd_edit)
	_direct_dlg.confirmed.connect(_on_direct_confirmed)
	add_child(_direct_dlg)

	# Modal 5: 密码验证
	_pwd_dlg = AcceptDialog.new()
	_pwd_dlg.title = "需要房间密码"
	_pwd_dlg.ok_button_text = "验证并加入"
	var pwv := VBoxContainer.new()
	pwv.custom_minimum_size = Vector2(340, 95)
	_pwd_dlg.add_child(pwv)
	_pwd_target_lbl = Label.new()
	_pwd_target_lbl.text = "请输入密码以加入服务器"
	pwv.add_child(_pwd_target_lbl)
	_pwd_input = LineEdit.new()
	_pwd_input.secret = true
	_pwd_input.placeholder_text = "输入房间密码"
	pwv.add_child(_pwd_input)
	_pwd_dlg.confirmed.connect(func() -> void: await _connect_to(_pwd_target_addr, _pwd_input.text))
	add_child(_pwd_dlg)

	# Modal 6: 二次确认弹窗
	_confirm_dlg = ConfirmationDialog.new()
	_confirm_dlg.title = "确认操作"
	_confirm_dlg.ok_button_text = "确认删除"
	_confirm_dlg.cancel_button_text = "取消"
	_confirm_dlg.confirmed.connect(func() -> void:
		if _confirm_action.is_valid():
			_confirm_action.call()
	)
	add_child(_confirm_dlg)

	# Modal 7: 内置服务端设置
	_emb_dlg = AcceptDialog.new()
	_emb_dlg.title = "内置服务端设置"
	var ev := VBoxContainer.new()
	ev.custom_minimum_size = Vector2(520, 400)
	ev.add_theme_constant_override("separation", 8)
	_emb_dlg.add_child(ev)

	var sb_row := HBoxContainer.new()
	ev.add_child(sb_row)
	var status_col := VBoxContainer.new()
	status_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb_row.add_child(status_col)
	_emb_modal_status_lbl = Label.new()
	_emb_modal_status_lbl.text = "未运行"
	status_col.add_child(_emb_modal_status_lbl)
	_emb_modal_cache_lbl = Label.new()
	_emb_modal_cache_lbl.text = "共享明文 0 个 · 磁盘临时密文 0 个"
	status_col.add_child(_emb_modal_cache_lbl)
	_emb_modal_join_btn = Button.new()
	_emb_modal_join_btn.text = "快速加入本机"
	_emb_modal_join_btn.visible = false
	UiTheme.style_primary_button(_emb_modal_join_btn)
	_emb_modal_join_btn.pressed.connect(func() -> void:
		_emb_dlg.hide()
		await _on_join_localhost_pressed()
	)
	sb_row.add_child(_emb_modal_join_btn)

	var eg := GridContainer.new()
	eg.columns = 2
	ev.add_child(eg)
	eg.add_child(_mk_lbl("服务器显示名称:"))
	_emb_name_edit = LineEdit.new()
	_emb_name_edit.text = "VRMLan Embedded"
	eg.add_child(_emb_name_edit)

	eg.add_child(_mk_lbl("监听端口:"))
	_emb_port_spin = SpinBox.new()
	_emb_port_spin.min_value = 1024
	_emb_port_spin.max_value = 65535
	_emb_port_spin.value = 25545
	eg.add_child(_emb_port_spin)

	eg.add_child(_mk_lbl("房间密码（留空无密码）:"))
	_emb_pwd_edit = LineEdit.new()
	_emb_pwd_edit.secret = true
	eg.add_child(_emb_pwd_edit)

	eg.add_child(_mk_lbl("默认最大人数:"))
	_emb_max_players_spin = SpinBox.new()
	_emb_max_players_spin.min_value = 2
	_emb_max_players_spin.max_value = 128
	_emb_max_players_spin.value = 7
	eg.add_child(_emb_max_players_spin)

	eg.add_child(_mk_lbl("3D 语音范围 (m, 0=无限):"))
	_emb_voice_dist_spin = SpinBox.new()
	_emb_voice_dist_spin.min_value = 0
	_emb_voice_dist_spin.max_value = 500
	_emb_voice_dist_spin.value = 0
	eg.add_child(_emb_voice_dist_spin)

	eg.add_child(_mk_lbl("默认房间座位布局:"))
	_emb_layout_opt = OptionButton.new()
	_emb_layout_opt.add_item("0 · Round（圆环围坐）", 0)
	_emb_layout_opt.add_item("1 · Side by side（平行并排）", 1)
	eg.add_child(_emb_layout_opt)

	_emb_lan_chk = CheckBox.new()
	_emb_lan_chk.text = "启用 UDP 局域网广播发现"
	_emb_lan_chk.button_pressed = true
	ev.add_child(_emb_lan_chk)

	ev.add_child(_mk_lbl("局域网联机地址（点击复制分享）:"))
	_emb_lan_chips_box = HBoxContainer.new()
	ev.add_child(_emb_lan_chips_box)

	var emb_actions := HBoxContainer.new()
	ev.add_child(emb_actions)
	var save_emb_btn := Button.new()
	save_emb_btn.text = "保存设置"
	save_emb_btn.pressed.connect(_on_save_embedded_cfg)
	emb_actions.add_child(save_emb_btn)

	_emb_modal_toggle_btn = Button.new()
	_emb_modal_toggle_btn.text = "启动内置服务端"
	UiTheme.style_primary_button(_emb_modal_toggle_btn)
	_emb_modal_toggle_btn.pressed.connect(_on_toggle_embedded_server)
	emb_actions.add_child(_emb_modal_toggle_btn)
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
	_modal_profile_opt.clear()
	var sel_idx := 0
	var active_prof: Dictionary = {}
	for i in range(_profiles_cache.size()):
		var p: Dictionary = _profiles_cache[i]
		var pname := str(p.get("name", "Player"))
		var uid := str(p.get("uuid", ""))
		_profile_opt.add_item(pname, i)
		_profile_opt.set_item_metadata(i, uid)
		_modal_profile_opt.add_item(pname, i)
		_modal_profile_opt.set_item_metadata(i, uid)
		if uid == active_uuid:
			sel_idx = i
			active_prof = p
	if _profile_opt.item_count > 0:
		_profile_opt.select(sel_idx)
		_modal_profile_opt.select(sel_idx)

	var cur_name := str(active_prof.get("name", "GodotUser"))
	var cur_uuid := str(active_prof.get("uuid", ""))
	var last_srv := str(active_prof.get("lastServerAddr", ""))
	if not last_srv.is_empty():
		var parts := last_srv.rsplit(":", true, 1)
		if parts.size() == 2 and parts[1].is_valid_int():
			_direct_host_edit.text = parts[0]
			_direct_port_spin.value = int(parts[1])

	_prof_name_edit.text = cur_name
	_prof_uuid_edit.text = cur_uuid

	var av_name := str(active_prof.get("avatarAlias", active_prof.get("avatarFileName", "")))
	var has_av := not str(active_prof.get("avatarPlainHash", "")).is_empty() or bool(active_prof.get("hasCachedAvatar", false))
	_prof_avatar_lbl.text = av_name if (has_av and not av_name.is_empty()) else "默认占位体（未绑定 VRM）"
	_prof_vrm_clear_btn.visible = has_av

	_statusbar_profile_lbl.text = "玩家: %s  |  UUID: %s  |  模型: %s" % [
		cur_name,
		cur_uuid.substr(0, 8) if cur_uuid.length() >= 8 else cur_uuid,
		av_name if (has_av and not av_name.is_empty()) else "默认占位体"
	]

	var state := get_node_or_null("/root/AppState")
	var sel_model_id: String = state.get_selected_model_id() if state != null else ""
	_models_list.clear()
	for m_var in _models_cache:
		var m: Dictionary = m_var
		var mid := str(m.get("id", ""))
		var alias := str(m.get("alias", m.get("fileName", "model.vrm")))
		var mb := float(m.get("fileSize", 0)) / (1024.0 * 1024.0)
		var mark := "★ " if mid == sel_model_id else ""
		var miss := " [磁盘文件缺失]" if not bool(m.get("available", true)) else ""
		_models_list.add_item("%s%s (%s, %.1f MB)%s" % [mark, alias, str(m.get("fileName", "")), mb, miss])

	_render_saved_servers()


func _render_saved_servers() -> void:
	_saved_list.clear()
	_saved_count_lbl.text = "(%d)" % _saved_servers_cache.size()
	for s_var in _saved_servers_cache:
		var s: Dictionary = s_var
		var sid := str(s.get("id", ""))
		var addr := "%s:%d" % [str(s.get("host", "")), int(s.get("port", 25545))]
		var suffix := ""
		if _ping_results.has(sid):
			var pr: Dictionary = _ping_results[sid]
			if bool(pr.get("online", false)):
				var lock_s := " [需密码]" if bool(pr.get("passwordEnabled", false)) else ""
				suffix = " — 在线 %d 人 | %dms%s" % [int(pr.get("onlinePlayers", 0)), int(pr.get("rttMs", 0)), lock_s]
			else:
				suffix = " — 离线"
		_saved_list.add_item("%s (%s)%s" % [str(s.get("name", addr)), addr, suffix])


func _on_embedded_updated(st: Dictionary) -> void:
	var running := bool(st.get("running", false))
	var port := int(st.get("port", 25545))
	var cfg: Variant = st.get("config", {})
	if typeof(cfg) == TYPE_DICTIONARY:
		var c: Dictionary = cfg
		_emb_name_edit.text = str(c.get("serverName", "VRMLan Embedded"))
		_emb_port_spin.value = int(c.get("port", port))
		_emb_pwd_edit.text = str(c.get("roomPassword", ""))
		_emb_max_players_spin.value = int(c.get("maxPlayers", 7))
		_emb_voice_dist_spin.value = float(c.get("voiceMaxDistance", 0.0))
		_emb_layout_opt.select(1 if int(c.get("defaultRoomLayout", 0)) == 1 else 0)
		_emb_lan_chk.button_pressed = bool(c.get("enableLanDiscovery", true))

	UiTheme.style_pill(_emb_pill, running)
	_emb_join_btn.visible = running
	_emb_modal_join_btn.visible = running

	for ch in _emb_lan_chips_box.get_children():
		ch.queue_free()
	var ips: Variant = st.get("lanAddresses", [])
	var first_addr := ""
	if typeof(ips) == TYPE_ARRAY:
		for ip_var in (ips as Array):
			var addr := "%s:%d" % [str(ip_var), port]
			if first_addr.is_empty():
				first_addr = addr
			var chip := Button.new()
			chip.text = addr
			chip.pressed.connect(func() -> void:
				DisplayServer.clipboard_set(addr)
				_show_banner("已复制局域网地址: " + addr)
			)
			_emb_lan_chips_box.add_child(chip)

	_statusbar_emb_copy_btn.visible = running and not first_addr.is_empty()
	if _statusbar_emb_copy_btn.visible:
		_statusbar_emb_copy_btn.text = "复制本机地址: " + first_addr

	_emb_modal_cache_lbl.text = "共享明文 %d 个 · 磁盘临时密文 %d 个" % [
		int(st.get("sharedPlainCount", 0)),
		int(st.get("diskCacheCount", 0))
	]
	if running:
		_emb_pill_lbl.text = "内置服运行中 :%d" % port
		_emb_toggle_btn.text = "停止内置服"
		_emb_modal_toggle_btn.text = "停止内置服务端"
		_emb_modal_status_lbl.text = "运行中（端口 %d · 在线 %d 人 · 房间 %d 个）" % [
			port, int(st.get("onlinePlayers", 0)), int(st.get("roomCount", 1))
		]
	else:
		_emb_pill_lbl.text = "内置服未运行"
		_emb_toggle_btn.text = "启动内置服"
		_emb_modal_toggle_btn.text = "启动内置服务端"
		_emb_modal_status_lbl.text = "未运行"


# --- Profile Actions ---

func _on_profile_selected(idx: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var uuid := str(_profile_opt.get_item_metadata(idx))
	if not uuid.is_empty():
		await client.select_profile(uuid)


func _on_create_profile_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.create_profile("")


func _on_save_profile_name() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or state == null:
		return
	var uuid := str(state.get_active_profile().get("uuid", ""))
	var new_name := _prof_name_edit.text.strip_edges()
	if not uuid.is_empty() and not new_name.is_empty():
		await client.update_profile(uuid, {"name": new_name})
		_show_banner("已保存角色昵称: " + new_name)


func _on_delete_profile_requested() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null or _profiles_cache.size() <= 1:
		_show_banner("至少保留一个角色档案")
		return
	var active: Dictionary = state.get_active_profile()
	var uuid := str(active.get("uuid", ""))
	_confirm_dlg.dialog_text = "确定删除角色档案「%s」吗？" % str(active.get("name", ""))
	_confirm_action = func() -> void:
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			await client.delete_profile(uuid)
	_confirm_dlg.popup_centered()


func _on_profile_vrm_imported(file_path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(file_path)
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if bytes.is_empty() or client == null or state == null:
		return
	var uuid := str(state.get_active_profile().get("uuid", ""))
	var fname := file_path.get_file()
	await client.save_profile_avatar(uuid, bytes, fname)
	local_vrm_selected.emit(bytes, fname)


func _on_clear_profile_avatar() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or state == null:
		return
	var uuid := str(state.get_active_profile().get("uuid", ""))
	if not uuid.is_empty():
		await client.clear_profile_avatar(uuid)


# --- Server List & Direct Actions ---

func _open_server_dialog(edit_id: String) -> void:
	_server_edit_id = edit_id
	if edit_id.is_empty():
		_server_dlg.title = "添加服务器"
		_srv_name_edit.text = ""
		_srv_host_edit.text = "127.0.0.1"
		_srv_port_spin.value = 25545
	else:
		_server_dlg.title = "编辑服务器"
		for s_var in _saved_servers_cache:
			var s: Dictionary = s_var
			if str(s.get("id", "")) == edit_id:
				_srv_name_edit.text = str(s.get("name", ""))
				_srv_host_edit.text = str(s.get("host", ""))
				_srv_port_spin.value = int(s.get("port", 25545))
				break
	_server_dlg.popup_centered(Vector2i(400, 210))


func _on_server_dlg_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var host := _srv_host_edit.text.strip_edges()
	var port := int(_srv_port_spin.value)
	var sname := _srv_name_edit.text.strip_edges()
	if sname.is_empty():
		sname = "%s:%d" % [host, port]
	var payload := {"name": sname, "host": host, "port": port}
	if _server_edit_id.is_empty():
		await client.add_server(payload)
	else:
		await client.update_server(_server_edit_id, payload)
	await _on_ping_all_pressed()


func _on_edit_selected_server() -> void:
	var sel := _saved_list.get_selected_items()
	if not sel.is_empty() and sel[0] < _saved_servers_cache.size():
		_open_server_dialog(str(_saved_servers_cache[sel[0]].get("id", "")))


func _on_delete_selected_server() -> void:
	var sel := _saved_list.get_selected_items()
	if sel.is_empty() or sel[0] >= _saved_servers_cache.size():
		return
	var s: Dictionary = _saved_servers_cache[sel[0]]
	var sid := str(s.get("id", ""))
	_confirm_dlg.dialog_text = "确定删除收藏服务器「%s」吗？" % str(s.get("name", sid))
	_confirm_action = func() -> void:
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			await client.delete_server(sid)
	_confirm_dlg.popup_centered()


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


func _join_saved_idx(idx: int) -> void:
	if idx < 0 or idx >= _saved_servers_cache.size():
		return
	var s: Dictionary = _saved_servers_cache[idx]
	var sid := str(s.get("id", ""))
	var addr := "%s:%d" % [str(s.get("host", "")), int(s.get("port", 25545))]
	var pr: Dictionary = _ping_results.get(sid, {})
	if bool(pr.get("passwordEnabled", false)):
		_open_password_dialog(addr)
		return
	await _connect_to(addr, "")


func _on_direct_confirmed() -> void:
	var raw_host := _direct_host_edit.text.strip_edges()
	var port := int(_direct_port_spin.value)
	var addr := raw_host if ":" in raw_host else "%s:%d" % [raw_host, port]
	await _connect_to(addr, _direct_pwd_edit.text)


# --- LAN Discovery ---

func _on_scan_lan_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	_lan_scan_lbl.text = "正在扫描..."
	var resp: Dictionary = await client.discover_lan_servers(int(_lan_port_spin.value))
	_lan_list.clear()
	_lan_servers_cache.clear()
	if bool(resp.get("ok", false)) and typeof(resp.get("data")) == TYPE_DICTIONARY:
		var list_val: Variant = (resp["data"] as Dictionary).get("servers", [])
		if typeof(list_val) == TYPE_ARRAY:
			_lan_servers_cache = list_val
	for s_var in _lan_servers_cache:
		var s: Dictionary = s_var
		var addr := "%s:%d" % [str(s.get("host", "")), int(s.get("port", 25545))]
		var sname := str(s.get("name", addr))
		var lock_s := " [需密码]" if bool(s.get("passwordEnabled", false)) else ""
		_lan_list.add_item("%s (%s) — %d/%d 人%s" % [
			sname, addr, int(s.get("players", 0)), int(s.get("maxPlayers", 7)), lock_s
		])
	_lan_scan_lbl.text = "发现 %d 个世界" % _lan_servers_cache.size()


func _join_lan_idx(idx: int) -> void:
	if idx < 0 or idx >= _lan_servers_cache.size():
		return
	var s: Dictionary = _lan_servers_cache[idx]
	var addr := "%s:%d" % [str(s.get("host", "")), int(s.get("port", 25545))]
	if bool(s.get("passwordEnabled", false)):
		_open_password_dialog(addr)
		return
	await _connect_to(addr, "")


func _open_password_dialog(addr: String) -> void:
	_pwd_target_addr = addr
	_pwd_target_lbl.text = "目标服务器: " + addr
	_pwd_input.text = ""
	_pwd_dlg.popup_centered(Vector2i(360, 140))


# --- Model Library Actions ---

func _on_models_files_selected(paths: PackedStringArray) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or paths.is_empty():
		return
	var arr := []
	for p in paths:
		arr.append(p)
	var resp: Dictionary = await client.add_models(arr)
	if bool(resp.get("ok", false)):
		_models_feedback_lbl.text = "已添加 %d 个 VRM 模型" % arr.size()


func _on_use_selected_model() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var sel := _models_list.get_selected_items()
	if client == null or sel.is_empty():
		return
	var m: Dictionary = _models_cache[sel[0]]
	var res: Dictionary = await client.select_model(str(m.get("id", "")), false)
	if bool(res.get("ok", false)):
		_models_feedback_lbl.text = "已绑定至当前角色: " + str(m.get("alias", m.get("fileName", "")))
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
	_model_rename_dlg.popup_centered(Vector2i(360, 115))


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
	var sel := _models_list.get_selected_items()
	if sel.is_empty():
		return
	var m: Dictionary = _models_cache[sel[0]]
	var mid := str(m.get("id", ""))
	_confirm_dlg.dialog_text = "从模型库列表移除「%s」？（仅删索引，不删原文件）" % str(m.get("alias", mid))
	_confirm_action = func() -> void:
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			await client.remove_model(mid)
	_confirm_dlg.popup_centered()


# --- Embedded Server ---

func _collect_emb_cfg() -> Dictionary:
	return {
		"serverName": _emb_name_edit.text.strip_edges(),
		"port": int(_emb_port_spin.value),
		"roomPassword": _emb_pwd_edit.text,
		"maxPlayers": int(_emb_max_players_spin.value),
		"defaultRoomLayout": _emb_layout_opt.get_selected_id(),
		"enableLanDiscovery": _emb_lan_chk.button_pressed,
		"voiceMaxDistance": float(_emb_voice_dist_spin.value),
	}


func _on_save_embedded_cfg() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.save_embedded_server_config(_collect_emb_cfg())
		_show_banner("已保存内置服务端配置")


func _on_toggle_embedded_server() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null:
		return
	var running := state != null and bool(state.embedded_status.get("running", false))
	_emb_toggle_btn.disabled = true
	_emb_modal_toggle_btn.disabled = true
	if running:
		await client.stop_embedded_server()
	else:
		var resp: Dictionary = await client.start_embedded_server(_collect_emb_cfg())
		if not bool(resp.get("ok", false)):
			_show_banner("启动内置服失败: " + str(resp.get("error", "")))
	_emb_toggle_btn.disabled = false
	_emb_modal_toggle_btn.disabled = false


func _on_join_localhost_pressed() -> void:
	var state := get_node_or_null("/root/AppState")
	var port := int(state.embedded_status.get("port", 25545)) if state != null else 25545
	var cfg: Variant = state.embedded_status.get("config", {}) if state != null else {}
	var pwd := str((cfg as Dictionary).get("roomPassword", "")) if typeof(cfg) == TYPE_DICTIONARY else ""
	await _connect_to("127.0.0.1:%d" % port, pwd)


# --- Connect ---

func _connect_to(addr: String, password: String) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or addr.is_empty() or not _sidecar_ready:
		return

	var active: Dictionary = state.get_active_profile() if state != null else {}
	var p_name := str(active.get("name", "GodotUser"))
	var uuid := str(active.get("uuid", ""))
	if not uuid.is_empty():
		await client.update_profile(uuid, {"lastServerAddr": addr})

	_show_banner("正在连接 %s ..." % addr)
	var resp: Dictionary = await client.connect_to_server(addr, p_name, password, uuid, -1, 2)
	if not bool(resp.get("ok", false)):
		var err_str := str(resp.get("error", "连接失败"))
		_show_banner("连接失败: " + err_str)
		if "password" in err_str.to_lower() or "密码" in err_str:
			_open_password_dialog(addr)
		return
	_banner_panel.visible = false
