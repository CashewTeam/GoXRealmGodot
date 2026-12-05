class_name VideoSettingsPanel
extends Control

const UiTheme = preload("res://src/ui/UiTheme.gd")
const VideoSettings = preload("res://src/ui/VideoSettings.gd")

signal settings_changed(settings: Dictionary)
signal closed()

var _settings: Dictionary = VideoSettings.default_settings()
var _screen_size: Vector2i = Vector2i(1920, 1080)
var _viewport_size: Vector2i = Vector2i(1280, 800)
var _suppress_signals: bool = false

var _card: PanelContainer = null
var _window_mode_btns: Dictionary = {} # String mode_id -> Button
var _fs_res_opt: OptionButton = null
var _fs_res_hint: Label = null
var _render_scale_slider: HSlider = null
var _render_scale_val_lbl: Label = null
var _effective_res_lbl: Label = null
var _aa_opt: OptionButton = null
var _aniso_opt: OptionButton = null
var _reset_btn: Button = null
var _close_btn: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.48)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				close_panel()
	)
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(460, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	UiTheme.style_panel(_card, UiTheme.COL_SHEET, UiTheme.COL_BORDER_STRONG, 12, 18, 16)
	center.add_child(_card)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	_card.add_child(root_v)

	# Header
	var hdr := HBoxContainer.new()
	root_v.add_child(hdr)
	var title_lbl := Label.new()
	title_lbl.text = "视频设置"
	title_lbl.add_theme_font_size_override("font_size", 15)
	hdr.add_child(title_lbl)
	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(hdr_sp)
	var x_btn := Button.new()
	x_btn.text = "✕"
	x_btn.custom_minimum_size = Vector2(28, 26)
	x_btn.pressed.connect(close_panel)
	hdr.add_child(x_btn)

	root_v.add_child(HSeparator.new())

	# Section 1: Display & Window
	var disp_hdr := Label.new()
	disp_hdr.text = "显示与窗口"
	disp_hdr.add_theme_font_size_override("font_size", 12)
	disp_hdr.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	root_v.add_child(disp_hdr)

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	root_v.add_child(mode_row)
	var mode_lbl := _make_row_label("窗口模式")
	mode_row.add_child(mode_lbl)

	var seg_panel := PanelContainer.new()
	seg_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(seg_panel, UiTheme.COL_INPUT, UiTheme.COL_BORDER, 7, 3, 3)
	mode_row.add_child(seg_panel)
	var seg_box := HBoxContainer.new()
	seg_box.add_theme_constant_override("separation", 3)
	seg_panel.add_child(seg_box)
	for opt in VideoSettings.WINDOW_MODE_OPTIONS:
		var mode_id := str(opt["id"])
		var btn := Button.new()
		btn.text = str(opt["label"])
		btn.toggle_mode = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_mode: String = mode_id
		btn.pressed.connect(func() -> void: _on_window_mode_selected(cap_mode))
		seg_box.add_child(btn)
		_window_mode_btns[mode_id] = btn

	var fs_row := HBoxContainer.new()
	fs_row.add_theme_constant_override("separation", 10)
	root_v.add_child(fs_row)
	fs_row.add_child(_make_row_label("全屏分辨率"))
	var fs_right := VBoxContainer.new()
	fs_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fs_right.add_theme_constant_override("separation", 3)
	fs_row.add_child(fs_right)
	_fs_res_opt = OptionButton.new()
	_fs_res_opt.fit_to_longest_item = false
	_fs_res_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fs_res_opt.item_selected.connect(_on_fs_res_selected)
	fs_right.add_child(_fs_res_opt)
	_fs_res_hint = Label.new()
	_fs_res_hint.text = "仅全屏模式生效"
	_fs_res_hint.add_theme_font_size_override("font_size", 11)
	_fs_res_hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	fs_right.add_child(_fs_res_hint)

	root_v.add_child(HSeparator.new())

	# Section 2: Rendering Quality
	var rnd_hdr := Label.new()
	rnd_hdr.text = "渲染质量"
	rnd_hdr.add_theme_font_size_override("font_size", 12)
	rnd_hdr.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	root_v.add_child(rnd_hdr)

	var rs_row := HBoxContainer.new()
	rs_row.add_theme_constant_override("separation", 10)
	root_v.add_child(rs_row)
	rs_row.add_child(_make_row_label("渲染分辨率"))
	var rs_right := VBoxContainer.new()
	rs_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs_right.add_theme_constant_override("separation", 3)
	rs_row.add_child(rs_right)
	var rs_ctrl_row := HBoxContainer.new()
	rs_ctrl_row.add_theme_constant_override("separation", 8)
	rs_right.add_child(rs_ctrl_row)
	_render_scale_slider = HSlider.new()
	_render_scale_slider.min_value = 0.5
	_render_scale_slider.max_value = 2.0
	_render_scale_slider.step = 0.05
	_render_scale_slider.value = 1.0
	_render_scale_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_render_scale_slider.value_changed.connect(_on_render_scale_changed)
	rs_ctrl_row.add_child(_render_scale_slider)
	_render_scale_val_lbl = Label.new()
	_render_scale_val_lbl.text = "100%"
	_render_scale_val_lbl.custom_minimum_size = Vector2(48, 0)
	_render_scale_val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rs_ctrl_row.add_child(_render_scale_val_lbl)
	_effective_res_lbl = Label.new()
	_effective_res_lbl.text = "当前有效 3D 分辨率：1280 × 800"
	_effective_res_lbl.add_theme_font_size_override("font_size", 11)
	_effective_res_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	rs_right.add_child(_effective_res_lbl)

	var aa_row := HBoxContainer.new()
	aa_row.add_theme_constant_override("separation", 10)
	root_v.add_child(aa_row)
	aa_row.add_child(_make_row_label("抗锯齿"))
	_aa_opt = OptionButton.new()
	_aa_opt.fit_to_longest_item = false
	_aa_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for opt in VideoSettings.AA_OPTIONS:
		_aa_opt.add_item(str(opt["label"]))
		_aa_opt.set_item_metadata(_aa_opt.item_count - 1, str(opt["id"]))
	_aa_opt.item_selected.connect(_on_aa_selected)
	aa_row.add_child(_aa_opt)

	var aniso_row := HBoxContainer.new()
	aniso_row.add_theme_constant_override("separation", 10)
	root_v.add_child(aniso_row)
	aniso_row.add_child(_make_row_label("各向异性过滤"))
	_aniso_opt = OptionButton.new()
	_aniso_opt.fit_to_longest_item = false
	_aniso_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for opt in VideoSettings.ANISOTROPY_OPTIONS:
		_aniso_opt.add_item(str(opt["label"]), int(opt["id"]))
	_aniso_opt.item_selected.connect(_on_aniso_selected)
	aniso_row.add_child(_aniso_opt)

	root_v.add_child(HSeparator.new())

	# Footer
	var ftr := HBoxContainer.new()
	root_v.add_child(ftr)
	_reset_btn = Button.new()
	_reset_btn.text = "恢复默认"
	_reset_btn.pressed.connect(_on_reset_pressed)
	ftr.add_child(_reset_btn)
	var ftr_sp := Control.new()
	ftr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ftr.add_child(ftr_sp)
	_close_btn = Button.new()
	_close_btn.text = "关闭"
	UiTheme.style_primary_button(_close_btn)
	_close_btn.pressed.connect(close_panel)
	ftr.add_child(_close_btn)


static func _make_row_label(txt: String) -> Label:
	var l := Label.new()
	l.text = txt
	l.custom_minimum_size = Vector2(96, 0)
	return l


func open_panel(current_settings: Dictionary, screen_size: Vector2i, viewport_size: Vector2i) -> void:
	_screen_size = screen_size
	_viewport_size = viewport_size
	_settings = VideoSettings.normalize_settings(current_settings)
	_sync_controls_from_settings()
	visible = true


func close_panel() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func refresh_resolution_readout(viewport_size: Vector2i) -> void:
	_viewport_size = viewport_size
	_update_effective_readout()


func get_settings() -> Dictionary:
	return _settings.duplicate(true)


func _rebuild_fs_res_options() -> void:
	var presets := VideoSettings.build_resolution_presets(_screen_size, str(_settings["fullscreen_resolution"]))
	_fs_res_opt.clear()
	var target_id := str(_settings["fullscreen_resolution"])
	var sel_idx := 0
	for i in range(presets.size()):
		var p: Dictionary = presets[i]
		var pid := str(p["id"])
		_fs_res_opt.add_item(str(p["label"]))
		_fs_res_opt.set_item_metadata(i, pid)
		if pid == target_id:
			sel_idx = i
	if _fs_res_opt.item_count > 0:
		_fs_res_opt.select(sel_idx)


func _sync_controls_from_settings() -> void:
	_suppress_signals = true
	var cur_mode := str(_settings["window_mode"])
	for mode_key in _window_mode_btns.keys():
		var m_id := str(mode_key)
		var btn: Button = _window_mode_btns[mode_key]
		var active := (m_id == cur_mode)
		btn.set_pressed_no_signal(active)
		UiTheme.style_seg_button(btn, active)

	_rebuild_fs_res_options()
	var is_exclusive := (cur_mode == "exclusive_fullscreen")
	_fs_res_opt.disabled = not is_exclusive
	_fs_res_hint.visible = not is_exclusive

	var rs := float(_settings["render_scale"])
	_render_scale_slider.set_value_no_signal(rs)
	_render_scale_val_lbl.text = "%d%%" % roundi(rs * 100.0)
	_update_effective_readout()

	var cur_aa := str(_settings["aa_mode"])
	for i in range(_aa_opt.item_count):
		if str(_aa_opt.get_item_metadata(i)) == cur_aa:
			_aa_opt.select(i)
			break

	var cur_aniso := int(_settings["anisotropy"])
	for i in range(_aniso_opt.item_count):
		if _aniso_opt.get_item_id(i) == cur_aniso:
			_aniso_opt.select(i)
			break

	_suppress_signals = false


func _update_effective_readout() -> void:
	if _effective_res_lbl == null:
		return
	var px := VideoSettings.compute_effective_3d_pixels(_settings, _viewport_size)
	if px.x > 0 and px.y > 0:
		_effective_res_lbl.text = "当前有效 3D 分辨率：%d × %d" % [px.x, px.y]
	else:
		_effective_res_lbl.text = "当前有效 3D 分辨率：--"


func _emit_changed() -> void:
	_update_effective_readout()
	if not _suppress_signals:
		settings_changed.emit(_settings.duplicate(true))


func _on_window_mode_selected(mode_id: String) -> void:
	if _suppress_signals:
		return
	_settings["window_mode"] = mode_id
	_settings = VideoSettings.normalize_settings(_settings)
	_sync_controls_from_settings()
	settings_changed.emit(_settings.duplicate(true))


func _on_fs_res_selected(idx: int) -> void:
	if _suppress_signals or idx < 0:
		return
	_settings["fullscreen_resolution"] = str(_fs_res_opt.get_item_metadata(idx))
	_settings = VideoSettings.normalize_settings(_settings)
	_emit_changed()


func _on_render_scale_changed(val: float) -> void:
	if _suppress_signals:
		return
	_settings["render_scale"] = snappedf(clampf(val, 0.5, 2.0), 0.05)
	_render_scale_val_lbl.text = "%d%%" % roundi(float(_settings["render_scale"]) * 100.0)
	_emit_changed()


func _on_aa_selected(idx: int) -> void:
	if _suppress_signals or idx < 0:
		return
	_settings["aa_mode"] = str(_aa_opt.get_item_metadata(idx))
	_settings = VideoSettings.normalize_settings(_settings)
	_emit_changed()


func _on_aniso_selected(idx: int) -> void:
	if _suppress_signals or idx < 0:
		return
	_settings["anisotropy"] = _aniso_opt.get_item_id(idx)
	_settings = VideoSettings.normalize_settings(_settings)
	_emit_changed()


func _on_reset_pressed() -> void:
	_settings = VideoSettings.default_settings()
	_sync_controls_from_settings()
	settings_changed.emit(_settings.duplicate(true))
