class_name AvatarsTab
extends MarginContainer

const UiTheme = preload("res://src/ui/UiTheme.gd")
const BuiltInVrmRegistry = preload("res://src/avatar/BuiltInVrmRegistry.gd")

signal local_vrm_selected(bytes: PackedByteArray, file_name: String)
signal status_feedback(msg: String, is_err: bool)

var world_ctrl: Node = null

var _models_list: ItemList = null
var _models_cache: Array = []
var _feedback_lbl: Label = null
var _avatar_status_lbl: Label = null

var _vrm_add_fd: FileDialog = null
var _vrm_reloc_fd: FileDialog = null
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
		or (_rename_dlg != null and _rename_dlg.visible)


func _build_ui() -> void:
	var lib_panel := PanelContainer.new()
	lib_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lib_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(lib_panel, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 14, 12)
	add_child(lib_panel)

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

	_avatar_status_lbl = Label.new()
	_avatar_status_lbl.text = "当前模型：默认占位体 · 进入房间后按 E 打开快捷面板调节动作与表情"
	_avatar_status_lbl.add_theme_font_size_override("font_size", 11)
	_avatar_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_avatar_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lv.add_child(_avatar_status_lbl)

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
		var is_builtin := BuiltInVrmRegistry.is_builtin_model(m)
		var builtin_tag := "[内置自带] " if is_builtin else ""
		var prefix := "★ [当前穿戴] " if mid == selected_id else ("   " if avail else "   [文件缺失] ")
		var sz_mb := float(m.get("fileSize", 0)) / (1024.0 * 1024.0)
		var txt := "%s%s%s (%s · %.1f MB)" % [prefix, builtin_tag, alias, str(m.get("fileName", "")), sz_mb]
		var idx := _models_list.add_item(txt)
		if mid == selected_id:
			_models_list.select(idx)


func _on_local_avatar_changed() -> void:
	if _avatar_status_lbl == null:
		return
	var model_lbl := "默认占位体"
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		model_lbl = str(world_ctrl.local_player.avatar_ctrl.avatar_label)
	_avatar_status_lbl.text = "当前模型：%s · 进入房间后按 E 打开快捷面板调节动作与表情" % model_lbl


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
	if BuiltInVrmRegistry.is_builtin_model(m):
		_feedback_lbl.text = "内置自带模型不可重命名"
		status_feedback.emit(_feedback_lbl.text, false)
		return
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
	var m: Dictionary = _models_cache[sel[0]]
	if BuiltInVrmRegistry.is_builtin_model(m):
		_feedback_lbl.text = "内置自带模型无需定位路径"
		status_feedback.emit(_feedback_lbl.text, false)
		return
	_reloc_model_id = str(m.get("id", ""))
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
	if BuiltInVrmRegistry.is_builtin_model(m):
		_feedback_lbl.text = "内置自带模型不可移除"
		status_feedback.emit(_feedback_lbl.text, false)
		return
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
