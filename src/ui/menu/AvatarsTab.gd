class_name AvatarsTab
extends MarginContainer

const UploadProgressPanel = preload("res://src/ui/menu/UploadProgressPanel.gd")
const UiTheme = preload("res://src/ui/UiTheme.gd")
const BuiltInVrmRegistry = preload("res://src/avatar/BuiltInVrmRegistry.gd")
const VrmThumbnailExtractor = preload("res://src/avatar/VrmThumbnailExtractor.gd")

signal local_vrm_selected(bytes: PackedByteArray, file_name: String)
signal status_feedback(msg: String, is_err: bool)

var world_ctrl: Node = null

var _active_card: PanelContainer = null
var _active_cover_frame: PanelContainer = null
var _active_cover_tex: TextureRect = null
var _active_cover_placeholder: Control = null
var _active_cover_glyph_lbl: Label = null
var _active_cover_tag_lbl: Label = null
var _active_title_lbl: Label = null
var _active_badge_lbl: Label = null
var _avatar_status_lbl: Label = null
var _clear_bind_btn: Button = null

var _models_scroll: ScrollContainer = null
var _models_box: VBoxContainer = null
var _models_cache: Array = []
var _wear_request := 0
var _card_entries: Array[Dictionary] = [] # [{id, card, frame, is_worn}]
var _selected_model_id_ui: String = ""

var _wear_btn: Button = null
var _ren_btn: Button = null
var _rel_btn: Button = null
var _del_btn: Button = null
var _upload_panel := UploadProgressPanel.new()
var _feedback_lbl: Label = null

var _vrm_add_fd: FileDialog = null
var _vrm_reloc_fd: FileDialog = null
var _rename_dlg: AcceptDialog = null
var _rename_edit: LineEdit = null
var _rename_model_id: String = ""
var _reloc_model_id: String = ""

var _render_gen: int = 0
var _inflight_thumb_waiters: Dictionary = {} # String cache_key -> Array[Callable]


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


func _make_cover_frame_box(border_col: Color, corner_rad: int = 10, border_w: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.090, 0.098, 0.118, 0.98)
	sb.border_color = border_col
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(corner_rad)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.15
	sb.content_margin_left = border_w
	sb.content_margin_right = border_w
	sb.content_margin_top = border_w
	sb.content_margin_bottom = border_w
	return sb


static func _make_badge_pill(text_str: String, col: Color) -> PanelContainer:
	var pill := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.r, col.g, col.b, 0.16)
	sb.border_color = Color(col.r, col.g, col.b, 0.45)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pill.add_theme_stylebox_override("panel", sb)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.text = text_str
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(lerpf(col.r, 1.0, 0.25), lerpf(col.g, 1.0, 0.25), lerpf(col.b, 1.0, 0.25), 1.0))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(lbl)
	return pill


static func _extract_monogram(label_str: String) -> String:
	var s := label_str.strip_edges()
	if s.is_empty():
		return "V"
	return s.substr(0, 1).to_upper()


func _build_ui() -> void:
	var lib_panel := PanelContainer.new()
	lib_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lib_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(lib_panel, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 14, 12)
	add_child(lib_panel)

	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_theme_constant_override("separation", 10)
	lib_panel.add_child(lv)

	# --- Active Character & Avatar Header Card (80x80 Cover) ---
	_active_card = PanelContainer.new()
	_active_card.name = "ActiveCharacterCard"
	_active_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(_active_card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER_STRONG, 10, 14, 12)
	lv.add_child(_active_card)

	var ah := HBoxContainer.new()
	ah.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ah.add_theme_constant_override("separation", 14)
	_active_card.add_child(ah)

	_active_cover_frame = PanelContainer.new()
	_active_cover_frame.name = "ActiveVrmCoverFrame"
	_active_cover_frame.custom_minimum_size = Vector2(84, 84)
	_active_cover_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_active_cover_frame.add_theme_stylebox_override("panel", _make_cover_frame_box(UiTheme.COL_BORDER_STRONG, 12, 2))
	ah.add_child(_active_cover_frame)

	var active_placeholder := CenterContainer.new()
	active_placeholder.name = "ActiveVrmCoverPlaceholder"
	active_placeholder.custom_minimum_size = Vector2(80, 80)
	active_placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_cover_frame.add_child(active_placeholder)
	_active_cover_placeholder = active_placeholder

	var ap_v := VBoxContainer.new()
	ap_v.alignment = BoxContainer.ALIGNMENT_CENTER
	ap_v.add_theme_constant_override("separation", 1)
	active_placeholder.add_child(ap_v)

	_active_cover_glyph_lbl = Label.new()
	_active_cover_glyph_lbl.text = "V"
	_active_cover_glyph_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_active_cover_glyph_lbl.add_theme_font_size_override("font_size", 24)
	_active_cover_glyph_lbl.add_theme_color_override("font_color", UiTheme.COL_ACCENT)
	ap_v.add_child(_active_cover_glyph_lbl)

	_active_cover_tag_lbl = Label.new()
	_active_cover_tag_lbl.text = "默认形象"
	_active_cover_tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_active_cover_tag_lbl.add_theme_font_size_override("font_size", 10)
	_active_cover_tag_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	ap_v.add_child(_active_cover_tag_lbl)

	_active_cover_tex = TextureRect.new()
	_active_cover_tex.name = "ActiveVrmCoverThumb"
	_active_cover_tex.custom_minimum_size = Vector2(80, 80)
	_active_cover_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_active_cover_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_active_cover_tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_active_cover_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_cover_tex.visible = false
	_active_cover_frame.add_child(_active_cover_tex)

	var active_info := VBoxContainer.new()
	active_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	active_info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	active_info.add_theme_constant_override("separation", 5)
	ah.add_child(active_info)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	active_info.add_child(title_row)

	_active_title_lbl = Label.new()
	_active_title_lbl.text = "当前角色形象：默认占位体"
	_active_title_lbl.add_theme_font_size_override("font_size", 15)
	_active_title_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT)
	_active_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_active_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(_active_title_lbl)

	_active_badge_lbl = Label.new()
	_active_badge_lbl.text = "未绑定 VRM"
	_active_badge_lbl.add_theme_font_size_override("font_size", 11)
	_active_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	title_row.add_child(_active_badge_lbl)

	_avatar_status_lbl = Label.new()
	_avatar_status_lbl.text = "当前模型：默认占位体 · 进入房间后按 E 打开快捷面板调节动作与表情"
	_avatar_status_lbl.add_theme_font_size_override("font_size", 11)
	_avatar_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_avatar_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	active_info.add_child(_avatar_status_lbl)

	var hdr_actions := HBoxContainer.new()
	hdr_actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr_actions.add_theme_constant_override("separation", 8)
	ah.add_child(hdr_actions)

	var add_btn := Button.new()
	add_btn.text = "+ 添加本地 VRM"
	UiTheme.style_primary_button(add_btn)
	add_btn.pressed.connect(func() -> void: _vrm_add_fd.popup_centered_ratio(0.65))
	hdr_actions.add_child(add_btn)

	_clear_bind_btn = Button.new()
	_clear_bind_btn.text = "清除绑定"
	_clear_bind_btn.pressed.connect(_on_clear_profile_avatar)
	hdr_actions.add_child(_clear_bind_btn)

	# --- Section Subheader ---
	var sub_hdr := HBoxContainer.new()
	sub_hdr.add_theme_constant_override("separation", 8)
	lv.add_child(sub_hdr)

	var ltitle := Label.new()
	ltitle.text = "VRM 角色模型库"
	ltitle.add_theme_font_size_override("font_size", 14)
	ltitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_hdr.add_child(ltitle)

	var lhint := Label.new()
	lhint.text = "单击选中模型 · 双击或点击「穿戴」切换当前角色外观"
	lhint.add_theme_font_size_override("font_size", 11)
	lhint.add_theme_color_override("font_color", UiTheme.COL_TERTIARY)
	sub_hdr.add_child(lhint)

	# --- Scrollable Model Cards (56x56 Rounded VRM Covers) ---
	_models_scroll = ScrollContainer.new()
	_models_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_models_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_models_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(_models_scroll)

	_models_box = VBoxContainer.new()
	_models_box.name = "VrmModelsBox"
	_models_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_models_box.add_theme_constant_override("separation", 8)
	_models_scroll.add_child(_models_box)

	lv.add_child(_upload_panel)

	# --- Bottom Action Row ---
	var act_row := HFlowContainer.new()
	act_row.add_theme_constant_override("h_separation", 6)
	act_row.add_theme_constant_override("v_separation", 6)
	lv.add_child(act_row)

	_wear_btn = Button.new()
	_wear_btn.text = "穿戴选中模型"
	UiTheme.style_primary_button(_wear_btn)
	_wear_btn.pressed.connect(_on_wear_selected_model)
	act_row.add_child(_wear_btn)

	_ren_btn = Button.new()
	_ren_btn.text = "重命名"
	_ren_btn.pressed.connect(_on_rename_selected_model)
	act_row.add_child(_ren_btn)

	_rel_btn = Button.new()
	_rel_btn.text = "重新定位路径"
	_rel_btn.pressed.connect(_on_relocate_selected_model)
	act_row.add_child(_rel_btn)

	_del_btn = Button.new()
	_del_btn.text = "从列表移除"
	UiTheme.style_danger_button(_del_btn)
	_del_btn.pressed.connect(_on_remove_selected_model)
	act_row.add_child(_del_btn)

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
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		client.avatar_upload_progress.connect(_upload_panel.render)
		_upload_panel.render(client.avatar_upload_status)
	state.profiles_updated.connect(func(_s: Dictionary) -> void: _render_models())
	state.local_avatar_changed.connect(func(_h: String) -> void: _render_models())


func refresh() -> void:
	if not is_inside_tree():
		return
	_render_models()
	_on_local_avatar_changed()


func _get_selected_model_dict() -> Dictionary:
	for m_var in _models_cache:
		if typeof(m_var) == TYPE_DICTIONARY and str((m_var as Dictionary).get("id", "")) == _selected_model_id_ui:
			return m_var as Dictionary
	return {}


func _select_model_card_ui(model_id: String) -> void:
	_selected_model_id_ui = model_id
	for entry in _card_entries:
		var cid := str(entry.get("id", ""))
		var card_ctrl: PanelContainer = entry.get("card", null)
		var frame_ctrl: PanelContainer = entry.get("frame", null)
		var is_worn := bool(entry.get("is_worn", false))
		var is_sel := (cid == _selected_model_id_ui)
		if card_ctrl != null and is_instance_valid(card_ctrl):
			var bg := UiTheme.COL_MENU_CARD_ACTIVE if is_sel else UiTheme.COL_MENU_CARD
			var brd := UiTheme.COL_ACCENT if is_sel else (Color(UiTheme.COL_STATUS_ONLINE.r, UiTheme.COL_STATUS_ONLINE.g, UiTheme.COL_STATUS_ONLINE.b, 0.50) if is_worn else UiTheme.COL_BORDER)
			UiTheme.style_panel(card_ctrl, bg, brd, 9, 12, 10)
		if frame_ctrl != null and is_instance_valid(frame_ctrl):
			var f_brd := UiTheme.COL_STATUS_ONLINE if is_worn else (UiTheme.COL_ACCENT if is_sel else UiTheme.COL_BORDER_STRONG)
			frame_ctrl.add_theme_stylebox_override("panel", _make_cover_frame_box(f_brd, 10, 2))
	_sync_action_buttons()


func _sync_action_buttons() -> void:
	var sel := _get_selected_model_dict()
	var has_sel := not sel.is_empty()
	var is_builtin := has_sel and BuiltInVrmRegistry.is_builtin_model(sel)
	if _wear_btn != null:
		_wear_btn.disabled = not has_sel
	if _ren_btn != null:
		_ren_btn.disabled = (not has_sel) or is_builtin
	if _rel_btn != null:
		_rel_btn.disabled = (not has_sel) or is_builtin
	if _del_btn != null:
		_del_btn.disabled = (not has_sel) or is_builtin


func _render_models() -> void:
	if not is_inside_tree() or _models_box == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return

	_render_gen += 1
	var gen := _render_gen

	for ch in _models_box.get_children():
		_models_box.remove_child(ch)
		ch.queue_free()
	_card_entries.clear()

	var worn_id := str(state.get_selected_model_id())
	var raw_models: Variant = state.profile_store.get("models", [])
	_models_cache = raw_models if typeof(raw_models) == TYPE_ARRAY else []

	# Keep UI selection sticky if valid, otherwise default to worn model or first model
	var valid_sel := false
	for m_var in _models_cache:
		if typeof(m_var) == TYPE_DICTIONARY and str((m_var as Dictionary).get("id", "")) == _selected_model_id_ui:
			valid_sel = true
			break
	if not valid_sel:
		if not worn_id.is_empty():
			_selected_model_id_ui = worn_id
		elif not _models_cache.is_empty() and typeof(_models_cache[0]) == TYPE_DICTIONARY:
			_selected_model_id_ui = str((_models_cache[0] as Dictionary).get("id", ""))
		else:
			_selected_model_id_ui = ""

	_render_active_character_header(state, worn_id, gen)

	if _models_cache.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "当前模型库为空。点击右上角「+ 添加本地 VRM」导入角色模型。"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_models_box.add_child(empty_lbl)
		_sync_action_buttons()
		return

	var card_idx := 0
	for m_var in _models_cache:
		if typeof(m_var) != TYPE_DICTIONARY:
			continue
		_add_model_card(m_var as Dictionary, card_idx, worn_id, gen)
		card_idx += 1

	_select_model_card_ui(_selected_model_id_ui)


func _render_active_character_header(state: Node, worn_id: String, gen: int) -> void:
	if _active_title_lbl == null:
		return
	var prof: Dictionary = state.get_active_profile()
	var prof_name := str(prof.get("name", state.local_name)).strip_edges()
	if prof_name.is_empty():
		prof_name = "默认角色"

	var worn_model: Dictionary = state.get_selected_model()
	var plain_hash := str(worn_model.get("plainHash", prof.get("avatarPlainHash", ""))).strip_edges()
	var file_path := str(worn_model.get("path", worn_model.get("filePath", ""))).strip_edges()
	var has_bound_avatar := (not worn_id.is_empty() and not worn_model.is_empty()) or (not plain_hash.is_empty())

	if _clear_bind_btn != null:
		_clear_bind_btn.disabled = not has_bound_avatar

	if has_bound_avatar:
		var alias := str(worn_model.get("alias", worn_model.get("fileName", prof.get("avatarFileName", "VRM 模型")))).strip_edges()
		if alias.is_empty():
			alias = "VRM 模型"
		var is_builtin := BuiltInVrmRegistry.is_builtin_hash(plain_hash)
		_active_title_lbl.text = "%s  ·  %s" % [prof_name, alias]
		_active_badge_lbl.text = "内置自带 · 已穿戴" if is_builtin else "已穿戴 VRM"
		_active_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
		_active_cover_frame.add_theme_stylebox_override("panel", _make_cover_frame_box(UiTheme.COL_ACCENT, 12, 2))
		_active_cover_glyph_lbl.text = _extract_monogram(alias)
		_active_cover_tag_lbl.text = "无封面"
		_active_cover_tex.texture = null
		_active_cover_tex.visible = false
		_active_cover_placeholder.visible = true
		_hydrate_cover_slot(plain_hash, file_path, _active_cover_tex, _active_cover_placeholder, gen)
	else:
		_active_title_lbl.text = "%s  ·  默认占位体" % prof_name
		_active_badge_lbl.text = "未绑定 VRM"
		_active_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_active_cover_frame.add_theme_stylebox_override("panel", _make_cover_frame_box(UiTheme.COL_BORDER_STRONG, 12, 2))
		_active_cover_tex.texture = null
		_active_cover_tex.visible = false
		_active_cover_placeholder.visible = true
		_active_cover_glyph_lbl.text = _extract_monogram(prof_name)
		_active_cover_tag_lbl.text = "默认形象"

	_on_local_avatar_changed()


func _add_model_card(m: Dictionary, idx: int, worn_id: String, gen: int) -> void:
	var mid := str(m.get("id", ""))
	var alias := str(m.get("alias", m.get("fileName", "avatar.vrm"))).strip_edges()
	if alias.is_empty():
		alias = "avatar.vrm"
	var file_name := str(m.get("fileName", alias))
	var plain_hash := str(m.get("plainHash", "")).strip_edges()
	var file_path := str(m.get("path", m.get("filePath", ""))).strip_edges()
	var avail := bool(m.get("available", true))
	var is_builtin := BuiltInVrmRegistry.is_builtin_model(m)
	var is_worn := (not mid.is_empty() and mid == worn_id)
	var sz_mb := float(m.get("fileSize", 0)) / (1024.0 * 1024.0)

	var card := PanelContainer.new()
	card.name = "VrmModelCard_%d" % idx
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 9, 12, 10)
	_models_box.add_child(card)

	var cap_mid := mid
	card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				_select_model_card_ui(cap_mid)
				if mb.double_click:
					await _wear_model_by_id(cap_mid)
	)

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(row)

	# 56x56 Rounded VRM Cover Thumbnail inside 60x60 Border Frame
	var thumb_frame := PanelContainer.new()
	thumb_frame.name = "VrmModelCoverFrame"
	thumb_frame.custom_minimum_size = Vector2(60, 60)
	thumb_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	thumb_frame.mouse_filter = Control.MOUSE_FILTER_PASS
	thumb_frame.add_theme_stylebox_override("panel", _make_cover_frame_box(UiTheme.COL_BORDER_STRONG, 10, 2))
	row.add_child(thumb_frame)

	var placeholder := CenterContainer.new()
	placeholder.name = "VrmModelPlaceholder"
	placeholder.custom_minimum_size = Vector2(56, 56)
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb_frame.add_child(placeholder)

	var ph_v := VBoxContainer.new()
	ph_v.alignment = BoxContainer.ALIGNMENT_CENTER
	ph_v.add_theme_constant_override("separation", 0)
	ph_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	placeholder.add_child(ph_v)

	var ph_glyph := Label.new()
	ph_glyph.text = _extract_monogram(alias)
	ph_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ph_glyph.add_theme_font_size_override("font_size", 18)
	ph_glyph.add_theme_color_override("font_color", UiTheme.COL_ACCENT if avail else UiTheme.COL_DANGER)
	ph_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ph_v.add_child(ph_glyph)

	var ph_sub := Label.new()
	ph_sub.text = "无封面"
	ph_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ph_sub.add_theme_font_size_override("font_size", 9)
	ph_sub.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	ph_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ph_v.add_child(ph_sub)

	var thumb_tex := TextureRect.new()
	thumb_tex.name = "VrmModelThumb"
	thumb_tex.custom_minimum_size = Vector2(56, 56)
	thumb_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb_tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	thumb_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb_tex.visible = false
	thumb_frame.add_child(thumb_tex)

	# Model Info Column
	var info_v := VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_v.add_theme_constant_override("separation", 4)
	info_v.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(info_v)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 6)
	top_h.mouse_filter = Control.MOUSE_FILTER_PASS
	info_v.add_child(top_h)

	var alias_lbl := Label.new()
	alias_lbl.text = alias
	alias_lbl.add_theme_font_size_override("font_size", 14)
	alias_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT if avail else UiTheme.COL_MUTED)
	alias_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	alias_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_h.add_child(alias_lbl)

	if is_worn:
		top_h.add_child(_make_badge_pill("★ 当前穿戴", UiTheme.COL_STATUS_ONLINE))
	if is_builtin:
		top_h.add_child(_make_badge_pill("内置自带", UiTheme.COL_ACCENT))
	if not avail:
		top_h.add_child(_make_badge_pill("文件缺失", UiTheme.COL_DANGER))

	var meta_lbl := Label.new()
	meta_lbl.text = "%s  ·  %.1f MB" % [file_name, sz_mb]
	meta_lbl.add_theme_font_size_override("font_size", 11)
	meta_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	meta_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_v.add_child(meta_lbl)

	# Quick Wear Button on Card
	var card_wear_btn := Button.new()
	card_wear_btn.custom_minimum_size = Vector2(84, 32)
	card_wear_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if is_worn:
		card_wear_btn.text = "当前穿戴"
		card_wear_btn.disabled = true
	else:
		card_wear_btn.text = "穿戴"
		card_wear_btn.disabled = not avail
		if avail:
			UiTheme.style_primary_button(card_wear_btn)
		card_wear_btn.pressed.connect(func() -> void:
			_select_model_card_ui(cap_mid)
			await _wear_model_by_id(cap_mid)
		)
	row.add_child(card_wear_btn)

	_card_entries.append({
		"id": mid,
		"card": card,
		"frame": thumb_frame,
		"is_worn": is_worn,
	})

	_hydrate_cover_slot(plain_hash, file_path, thumb_tex, placeholder, gen)


func _hydrate_cover_slot(
	plain_hash: String,
	file_path: String,
	tex_rect: TextureRect,
	placeholder_ctrl: Control,
	gen: int
) -> void:
	var norm_hash := plain_hash.strip_edges().to_lower()
	var cache_key := norm_hash if not norm_hash.is_empty() else (("path:" + file_path.strip_edges().to_lower()) if not file_path.strip_edges().is_empty() else "")
	if cache_key.is_empty():
		return

	var state := get_node_or_null("/root/AppState")
	if state != null:
		var cached_tex: Texture2D = state.get_cached_avatar_thumbnail(cache_key)
		if cached_tex != null:
			tex_rect.texture = cached_tex
			tex_rect.visible = true
			placeholder_ctrl.visible = false
			return
		if state.is_avatar_thumbnail_known_missing(cache_key):
			return

	var apply_cb := func(resolved_tex: Texture2D) -> void:
		if not is_inside_tree() or _render_gen != gen:
			return
		if resolved_tex != null and is_instance_valid(tex_rect) and is_instance_valid(placeholder_ctrl):
			tex_rect.texture = resolved_tex
			tex_rect.visible = true
			placeholder_ctrl.visible = false

	if _inflight_thumb_waiters.has(cache_key):
		(_inflight_thumb_waiters[cache_key] as Array).append(apply_cb)
		return

	_inflight_thumb_waiters[cache_key] = [apply_cb]
	_fetch_and_distribute_thumbnail(cache_key, norm_hash, file_path)


func _fetch_and_distribute_thumbnail(cache_key: String, norm_hash: String, file_path: String) -> void:
	var resolved_tex: Texture2D = null
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.has_method("fetch_local_avatar_thumbnail"):
		var resp: Dictionary = await client.fetch_local_avatar_thumbnail(norm_hash, file_path)
		if bool(resp.get("ok", false)) and resp.get("texture") is Texture2D:
			resolved_tex = resp.get("texture") as Texture2D
	else:
		# Pure-UI mode (no BridgeClient mounted): extract directly from built-in res:// or local file path
		var src_path := ""
		if not norm_hash.is_empty() and BuiltInVrmRegistry.is_builtin_hash(norm_hash):
			src_path = str(BuiltInVrmRegistry.get_spec_by_hash(norm_hash).get("res_path", ""))
		elif not file_path.is_empty() and FileAccess.file_exists(file_path):
			src_path = file_path
		if not src_path.is_empty() and FileAccess.file_exists(src_path):
			var raw_bytes := VrmThumbnailExtractor.extract_thumbnail_bytes_from_file(src_path)
			resolved_tex = VrmThumbnailExtractor.bytes_to_rounded_cover_texture(raw_bytes) if not raw_bytes.is_empty() else null
			var state := get_node_or_null("/root/AppState")
			if state != null:
				state.store_avatar_thumbnail(cache_key, resolved_tex)

	var waiters: Array = _inflight_thumb_waiters.get(cache_key, [])
	_inflight_thumb_waiters.erase(cache_key)
	for cb_var in waiters:
		if cb_var is Callable and (cb_var as Callable).is_valid():
			(cb_var as Callable).call(resolved_tex)


func _on_local_avatar_changed() -> void:
	if _avatar_status_lbl == null:
		return
	var state := get_node_or_null("/root/AppState")
	var model_lbl := ""
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var runtime_lbl := str(world_ctrl.local_player.avatar_ctrl.avatar_label).strip_edges()
		if not runtime_lbl.is_empty() and runtime_lbl != "默认占位体":
			model_lbl = runtime_lbl
	if model_lbl.is_empty() and state != null:
		var sel_m: Dictionary = state.get_selected_model()
		if not sel_m.is_empty():
			var fn := str(sel_m.get("fileName", ""))
			var sz_mb := float(sel_m.get("fileSize", 0)) / (1024.0 * 1024.0)
			model_lbl = "%s (%.1f MB)" % [fn, sz_mb] if not fn.is_empty() else str(sel_m.get("alias", ""))
	if model_lbl.is_empty():
		model_lbl = "默认占位体"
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
	var sel := _get_selected_model_dict()
	if sel.is_empty():
		return
	await _wear_model_by_id(str(sel.get("id", "")))


func _wear_model_by_id(model_id: String) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or model_id.is_empty():
		return
	var m: Dictionary = {}
	for m_var in _models_cache:
		if typeof(m_var) == TYPE_DICTIONARY and str((m_var as Dictionary).get("id", "")) == model_id:
			m = m_var as Dictionary
			break
	if m.is_empty():
		return
	var state := get_node_or_null("/root/AppState")
	var in_room := state != null and bool(state.session_connected)
	if client.avatar_upload_active:
		status_feedback.emit("角色正在上传，请先取消或等待完成", false)
		return
	_wear_request += 1
	var request := _wear_request
	_feedback_lbl.text = "正在准备角色…"
	var res: Dictionary = await client.select_model(model_id, in_room)
	if request != _wear_request:
		return
	if bool(res.get("ok", false)):
		_feedback_lbl.text = "已选择角色 " + str(m.get("alias", m.get("fileName", "")))
		var plain_hash := str(m.get("plainHash", ""))
		if not plain_hash.is_empty():
			var fetched: Dictionary = await client.fetch_local_plain_avatar(plain_hash)
			if request != _wear_request:
				return
			if bool(fetched.get("ok", false)):
				local_vrm_selected.emit(fetched["body"], str(m.get("fileName", "avatar.vrm")))
			else:
				_feedback_lbl.text = "角色数据读取失败"
				status_feedback.emit(_feedback_lbl.text, true)
				return
		status_feedback.emit(_feedback_lbl.text, false)
	else:
		if "已取消上传" in str(res.get("error", "")):
			_feedback_lbl.text = "已取消上传"
			return
		_feedback_lbl.text = "穿戴模型失败 " + str(res.get("error", ""))
		status_feedback.emit(_feedback_lbl.text, true)


func _on_rename_selected_model() -> void:
	var m := _get_selected_model_dict()
	if m.is_empty():
		return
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
	var m := _get_selected_model_dict()
	if m.is_empty():
		return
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
	var m := _get_selected_model_dict()
	var client := get_node_or_null("/root/BridgeClient")
	if m.is_empty() or client == null:
		return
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
