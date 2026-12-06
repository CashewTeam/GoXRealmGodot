class_name AvatarsTab
extends MarginContainer

const UiTheme = preload("res://src/ui/UiTheme.gd")

signal local_vrm_selected(bytes: PackedByteArray, file_name: String)
signal status_feedback(msg: String, is_err: bool)

var world_ctrl: Node = null

var _models_list: ItemList = null
var _models_cache: Array = []
var _feedback_lbl: Label = null

var _avatar_status_lbl: Label = null
var _vrma_controls_box: VBoxContainer = null
var _vrma_play_btn: Button = null
var _vrma_loop_chk: CheckBox = null
var _vrma_speed_slider: HSlider = null
var _vrma_scrub_slider: HSlider = null
var _vrma_time_lbl: Label = null
var _scrubbing_vrma: bool = false

var _expr_box: VBoxContainer = null
var _expr_sliders: Dictionary = {}

var _vrm_add_fd: FileDialog = null
var _vrm_reloc_fd: FileDialog = null
var _vrma_fd: FileDialog = null
var _rename_dlg: AcceptDialog = null
var _rename_edit: LineEdit = null
var _rename_model_id: String = ""
var _reloc_model_id: String = ""


func _ready() -> void:
	add_theme_constant_override("margin_left", 14)
	add_theme_constant_override("margin_right", 14)
	add_theme_constant_override("margin_top", 12)
	add_theme_constant_override("margin_bottom", 12)
	_build_ui()
	_build_dialogs()
	_bind_signals()
	call_deferred("refresh")


func bind_world(wc: Node) -> void:
	world_ctrl = wc
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var actrl: Node = world_ctrl.local_player.avatar_ctrl
		if not actrl.avatar_changed.is_connected(_on_local_avatar_changed):
			actrl.avatar_changed.connect(_on_local_avatar_changed)
	_on_local_avatar_changed()


func has_open_modal() -> bool:
	return (_vrm_add_fd != null and _vrm_add_fd.visible) \
		or (_vrm_reloc_fd != null and _vrm_reloc_fd.visible) \
		or (_vrma_fd != null and _vrma_fd.visible) \
		or (_rename_dlg != null and _rename_dlg.visible)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var vp: Variant = world_ctrl.local_player.avatar_ctrl.get_vrma_player()
		var has_clip: bool = vp.has_clip()
		if _vrma_controls_box != null:
			_vrma_controls_box.visible = has_clip
		if has_clip:
			_vrma_play_btn.text = "暂停动画" if vp.is_playing() else "继续动画"
			_vrma_scrub_slider.max_value = maxf(0.01, vp.get_duration())
			if not _scrubbing_vrma:
				_vrma_scrub_slider.set_value_no_signal(vp.get_time())
			_vrma_time_lbl.text = "%.1f/%.1fs" % [vp.get_time(), vp.get_duration()]


func _build_ui() -> void:
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 12)
	add_child(split)

	# --- Left Column: VRM Model Library ---
	var lib_panel := PanelContainer.new()
	lib_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lib_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lib_panel.size_flags_stretch_ratio = 1.15
	UiTheme.style_panel(lib_panel, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 12, 10)
	split.add_child(lib_panel)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	lib_panel.add_child(lv)

	var lhdr := HBoxContainer.new()
	lhdr.add_theme_constant_override("separation", 6)
	lv.add_child(lhdr)
	var ltitle := Label.new()
	ltitle.text = "VRM 角色模型库"
	ltitle.add_theme_font_size_override("font_size", 15)
	ltitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lhdr.add_child(ltitle)

	var add_btn := Button.new()
	add_btn.text = "+ 添加本地 VRM"
	UiTheme.style_primary_button(add_btn)
	add_btn.pressed.connect(func() -> void: _vrm_add_fd.popup_centered_ratio(0.65))
	lhdr.add_child(add_btn)

	var clr_btn := Button.new()
	clr_btn.text = "清除绑定"
	clr_btn.pressed.connect(_on_clear_profile_avatar)
	lhdr.add_child(clr_btn)

	_models_list = ItemList.new()
	_models_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_models_list.item_activated.connect(func(_idx: int) -> void: await _on_wear_selected_model())
	lv.add_child(_models_list)

	var act_row := HFlowContainer.new()
	act_row.add_theme_constant_override("h_separation", 6)
	act_row.add_theme_constant_override("v_separation", 6)
	lv.add_child(act_row)

	var wear_btn := Button.new()
	wear_btn.text = "穿戴选中模型"
	UiTheme.style_primary_button(wear_btn)
	wear_btn.pressed.connect(_on_wear_selected_model)
	act_row.add_child(wear_btn)

	var ren_btn := Button.new()
	ren_btn.text = "重命名"
	ren_btn.pressed.connect(_on_rename_selected_model)
	act_row.add_child(ren_btn)

	var rel_btn := Button.new()
	rel_btn.text = "重新定位路径"
	rel_btn.pressed.connect(_on_relocate_selected_model)
	act_row.add_child(rel_btn)

	var del_btn := Button.new()
	del_btn.text = "从列表移除"
	UiTheme.style_danger_button(del_btn)
	del_btn.pressed.connect(_on_remove_selected_model)
	act_row.add_child(del_btn)

	_feedback_lbl = Label.new()
	_feedback_lbl.text = ""
	_feedback_lbl.add_theme_font_size_override("font_size", 11)
	_feedback_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	lv.add_child(_feedback_lbl)

	# --- Right Column: Current Avatar, VRMA Playback & Expressions ---
	var rig_panel := PanelContainer.new()
	rig_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rig_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(rig_panel, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 12, 10)
	split.add_child(rig_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rig_panel.add_child(rv)

	var rt := Label.new()
	rt.text = "动作与表情调试"
	rt.add_theme_font_size_override("font_size", 15)
	rv.add_child(rt)

	_avatar_status_lbl = Label.new()
	_avatar_status_lbl.text = "当前模型：默认占位体"
	_avatar_status_lbl.add_theme_font_size_override("font_size", 12)
	_avatar_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_avatar_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	rv.add_child(_avatar_status_lbl)

	var vrma_row := HBoxContainer.new()
	vrma_row.add_theme_constant_override("separation", 6)
	rv.add_child(vrma_row)
	var imp_vrma := Button.new()
	imp_vrma.text = "导入并播放 VRMA 动作"
	UiTheme.style_primary_button(imp_vrma)
	imp_vrma.pressed.connect(func() -> void: _vrma_fd.popup_centered_ratio(0.65))
	vrma_row.add_child(imp_vrma)

	var rst_expr := Button.new()
	rst_expr.text = "重置表情"
	rst_expr.pressed.connect(_on_reset_expressions)
	vrma_row.add_child(rst_expr)

	_vrma_controls_box = VBoxContainer.new()
	_vrma_controls_box.visible = false
	_vrma_controls_box.add_theme_constant_override("separation", 6)
	rv.add_child(_vrma_controls_box)

	var vh := HBoxContainer.new()
	vh.add_theme_constant_override("separation", 6)
	_vrma_controls_box.add_child(vh)
	_vrma_play_btn = Button.new()
	_vrma_play_btn.text = "暂停动画"
	_vrma_play_btn.pressed.connect(_on_vrma_play_pause)
	vh.add_child(_vrma_play_btn)
	var stop_btn := Button.new()
	stop_btn.text = "停止"
	stop_btn.pressed.connect(_on_vrma_stop)
	vh.add_child(stop_btn)
	_vrma_loop_chk = CheckBox.new()
	_vrma_loop_chk.text = "循环"
	_vrma_loop_chk.button_pressed = true
	_vrma_loop_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.get_vrma_player().set_loop(on)
	)
	vh.add_child(_vrma_loop_chk)

	var vr2 := HBoxContainer.new()
	vr2.add_theme_constant_override("separation", 6)
	_vrma_controls_box.add_child(vr2)
	var spl := Label.new()
	spl.text = "倍速"
	spl.add_theme_font_size_override("font_size", 11)
	vr2.add_child(spl)
	_vrma_speed_slider = HSlider.new()
	_vrma_speed_slider.min_value = 0.25
	_vrma_speed_slider.max_value = 2.0
	_vrma_speed_slider.step = 0.05
	_vrma_speed_slider.value = 1.0
	_vrma_speed_slider.custom_minimum_size = Vector2(75, 0)
	_vrma_speed_slider.value_changed.connect(func(val: float) -> void:
		if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.get_vrma_player().set_speed(val)
	)
	vr2.add_child(_vrma_speed_slider)
	_vrma_scrub_slider = HSlider.new()
	_vrma_scrub_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vrma_scrub_slider.step = 0.01
	_vrma_scrub_slider.drag_started.connect(func() -> void: _scrubbing_vrma = true)
	_vrma_scrub_slider.drag_ended.connect(func(_c: bool) -> void: _scrubbing_vrma = false)
	_vrma_scrub_slider.value_changed.connect(func(val: float) -> void:
		if _scrubbing_vrma and world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.get_vrma_player().seek(val)
	)
	vr2.add_child(_vrma_scrub_slider)
	_vrma_time_lbl = Label.new()
	_vrma_time_lbl.text = "0.0/0.0s"
	_vrma_time_lbl.add_theme_font_size_override("font_size", 11)
	vr2.add_child(_vrma_time_lbl)

	rv.add_child(HSeparator.new())
	var expr_scroll := ScrollContainer.new()
	expr_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	expr_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(expr_scroll)

	_expr_box = VBoxContainer.new()
	_expr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_expr_box.add_theme_constant_override("separation", 6)
	expr_scroll.add_child(_expr_box)


func _build_dialogs() -> void:
	_vrm_add_fd = FileDialog.new()
	_vrm_add_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	_vrm_add_fd.access = FileDialog.ACCESS_FILESYSTEM
	_vrm_add_fd.filters = PackedStringArray(["*.vrm ; VRM Avatar Files"])
	_vrm_add_fd.files_selected.connect(_on_vrm_files_selected)
	add_child(_vrm_add_fd)

	_vrm_reloc_fd = FileDialog.new()
	_vrm_reloc_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_vrm_reloc_fd.access = FileDialog.ACCESS_FILESYSTEM
	_vrm_reloc_fd.filters = PackedStringArray(["*.vrm ; VRM Avatar Files"])
	_vrm_reloc_fd.file_selected.connect(_on_model_reloc_selected)
	add_child(_vrm_reloc_fd)

	_vrma_fd = FileDialog.new()
	_vrma_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_vrma_fd.access = FileDialog.ACCESS_FILESYSTEM
	_vrma_fd.filters = PackedStringArray(["*.vrma ; VRM Animation Files"])
	_vrma_fd.file_selected.connect(_on_vrma_file_selected)
	add_child(_vrma_fd)

	_rename_dlg = AcceptDialog.new()
	_rename_dlg.title = "重命名模型"
	_rename_dlg.ok_button_text = "保存"
	_rename_dlg.confirmed.connect(_on_rename_confirmed)
	add_child(_rename_dlg)
	_rename_edit = LineEdit.new()
	_rename_edit.custom_minimum_size = Vector2(300, 0)
	_rename_dlg.add_child(_rename_edit)


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	state.profiles_updated.connect(func(_s: Dictionary) -> void: _render_models())


func refresh() -> void:
	if not is_inside_tree():
		return
	_render_models()
	_on_local_avatar_changed()


func _render_models() -> void:
	if not is_inside_tree() or _models_list == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	_models_list.clear()
	var selected_id := str(state.get_selected_model_id())
	var raw_models: Variant = state.profile_store.get("models", [])
	_models_cache = raw_models if typeof(raw_models) == TYPE_ARRAY else []
	for m_var in _models_cache:
		if typeof(m_var) != TYPE_DICTIONARY:
			continue
		var m: Dictionary = m_var
		var mid := str(m.get("id", ""))
		var alias := str(m.get("alias", m.get("fileName", "avatar.vrm")))
		var avail := bool(m.get("available", true))
		var prefix := "★ [当前穿戴] " if mid == selected_id else ("   " if avail else "   [文件缺失] ")
		var sz_mb := float(m.get("fileSize", 0)) / (1024.0 * 1024.0)
		var txt := "%s%s (%s · %.1f MB)" % [prefix, alias, str(m.get("fileName", "")), sz_mb]
		var idx := _models_list.add_item(txt)
		if mid == selected_id:
			_models_list.select(idx)


func _on_local_avatar_changed() -> void:
	if _avatar_status_lbl == null:
		return
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		_avatar_status_lbl.text = "当前模型：" + str(world_ctrl.local_player.avatar_ctrl.avatar_label)
	else:
		_avatar_status_lbl.text = "当前模型：默认占位体"
	_rebuild_expression_sliders()


func _rebuild_expression_sliders() -> void:
	if _expr_box == null:
		return
	for ch in _expr_box.get_children():
		ch.queue_free()
	_expr_sliders.clear()

	if world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null or not world_ctrl.local_player.avatar_ctrl.has_vrm():
		var hint := Label.new()
		hint.text = "请先在左侧穿戴 VRM 模型以显示可用表情组。"
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_expr_box.add_child(hint)
		return

	var exprs: Array[String] = world_ctrl.local_player.avatar_ctrl.get_available_expressions()
	if exprs.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "当前 VRM 模型未包含表情预设。"
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_expr_box.add_child(empty_lbl)
		return

	for ename in exprs:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_expr_box.add_child(row)
		var nl := Label.new()
		nl.text = ename
		nl.custom_minimum_size = Vector2(96, 0)
		nl.add_theme_font_size_override("font_size", 12)
		row.add_child(nl)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.02
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var vl := Label.new()
		vl.text = "0.00"
		vl.custom_minimum_size = Vector2(36, 0)
		vl.add_theme_font_size_override("font_size", 11)
		var cap_name := ename
		sl.value_changed.connect(func(val: float) -> void:
			vl.text = "%.2f" % val
			if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
				world_ctrl.local_player.avatar_ctrl.set_manual_expression(cap_name, val)
		)
		row.add_child(sl)
		row.add_child(vl)
		_expr_sliders[ename] = sl


func _on_vrm_files_selected(paths: PackedStringArray) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or paths.is_empty():
		return
	var arr := []
	for p in paths:
		arr.append(p)
	var resp: Dictionary = await client.add_models(arr)
	if bool(resp.get("ok", false)):
		_feedback_lbl.text = "已导入 %d 个 VRM 模型" % arr.size()
		status_feedback.emit(_feedback_lbl.text, false)
	else:
		status_feedback.emit("导入模型失败: " + str(resp.get("error", "")), true)


func _on_wear_selected_model() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var sel := _models_list.get_selected_items()
	if client == null or sel.is_empty():
		return
	var m: Dictionary = _models_cache[sel[0]]
	var mid := str(m.get("id", ""))
	var state := get_node_or_null("/root/AppState")
	var in_room := state != null and bool(state.session_connected)
	var res: Dictionary = await client.select_model(mid, in_room)
	if bool(res.get("ok", false)):
		_feedback_lbl.text = "已绑定并穿戴: " + str(m.get("alias", m.get("fileName", "")))
		var plain_hash := str(m.get("plainHash", ""))
		if not plain_hash.is_empty():
			var fetched: Dictionary = await client.fetch_local_plain_avatar(plain_hash)
			if bool(fetched.get("ok", false)):
				local_vrm_selected.emit(fetched["body"], str(m.get("fileName", "avatar.vrm")))
				call_deferred("_on_local_avatar_changed")
		status_feedback.emit(_feedback_lbl.text, false)
	else:
		status_feedback.emit("穿戴模型失败: " + str(res.get("error", "")), true)


func _on_rename_selected_model() -> void:
	var sel := _models_list.get_selected_items()
	if sel.is_empty():
		return
	var m: Dictionary = _models_cache[sel[0]]
	_rename_model_id = str(m.get("id", ""))
	_rename_edit.text = str(m.get("alias", ""))
	_rename_dlg.popup_centered(Vector2i(360, 120))


func _on_rename_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and not _rename_model_id.is_empty():
		await client.rename_model(_rename_model_id, _rename_edit.text.strip_edges())


func _on_relocate_selected_model() -> void:
	var sel := _models_list.get_selected_items()
	if sel.is_empty():
		return
	_reloc_model_id = str(_models_cache[sel[0]].get("id", ""))
	_vrm_reloc_fd.popup_centered_ratio(0.65)


func _on_model_reloc_selected(file_path: String) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and not _reloc_model_id.is_empty():
		await client.relocate_model(_reloc_model_id, file_path)


func _on_remove_selected_model() -> void:
	var sel := _models_list.get_selected_items()
	var client := get_node_or_null("/root/BridgeClient")
	if sel.is_empty() or client == null:
		return
	var m: Dictionary = _models_cache[sel[0]]
	await client.remove_model(str(m.get("id", "")))
	_feedback_lbl.text = "已从列表移除索引"


func _on_clear_profile_avatar() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or state == null:
		return
	var prof: Dictionary = state.get_active_profile()
	var uuid := str(prof.get("uuid", ""))
	if not uuid.is_empty():
		await client.clear_profile_avatar(uuid)
		_feedback_lbl.text = "已清除当前角色绑定的模型"


func _on_vrma_file_selected(file_path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(file_path)
	if not bytes.is_empty() and world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var res: Dictionary = world_ctrl.local_player.avatar_ctrl.load_vrma_bytes(bytes, file_path.get_file())
		if bool(res.get("ok", false)):
			var vp: Variant = world_ctrl.local_player.avatar_ctrl.get_vrma_player()
			vp.set_loop(_vrma_loop_chk.button_pressed)
			vp.set_speed(float(_vrma_speed_slider.value))
			status_feedback.emit("正在播放动作: " + file_path.get_file(), false)


func _on_vrma_play_pause() -> void:
	if world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null:
		return
	var vp: Variant = world_ctrl.local_player.avatar_ctrl.get_vrma_player()
	if not vp.has_clip():
		return
	if vp.is_playing():
		vp.pause()
	else:
		vp.play()


func _on_vrma_stop() -> void:
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		world_ctrl.local_player.avatar_ctrl.stop_vrma()


func _on_reset_expressions() -> void:
	for k in _expr_sliders.keys():
		(_expr_sliders[k] as HSlider).value = 0.0
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		world_ctrl.local_player.avatar_ctrl.clear_manual_expressions()
