extends Control

const WorldController = preload("res://src/world/WorldController.gd")
const SeatingMath = preload("res://src/world/SeatingMath.gd")
const UiTheme = preload("res://src/ui/UiTheme.gd")
const VideoSettings = preload("res://src/ui/VideoSettings.gd")
const VideoSettingsPanelScript = preload("res://src/ui/hud/VideoSettingsPanel.gd")

signal input_blocking_changed(blocked: bool)
signal open_models_library_requested()
signal video_settings_changed(settings: Dictionary)

var world_ctrl: WorldController = null

# Permanent HUD
var _tl_box: VBoxContainer = null
var _coords_lbl: Label = null
var _online_lbl: Label = null
var _rtt_lbl: Label = null
var _hint_panel: PanelContainer = null
var _crosshair: ColorRect = null
var _chat_box: VBoxContainer = null
var _chat_log: RichTextLabel = null
var _chat_input: LineEdit = null
var _chat_send_btn: Button = null

# Tab Overlay
var _tab_panel: PanelContainer = null
var _tab_title_lbl: Label = null
var _tab_sub_lbl: Label = null
var _tab_players_list: ItemList = null

# ESC Overlay Groups (non-occluding peripheral panels)
var _esc_active: bool = false
var _esc_top_center: VBoxContainer = null
var _esc_room_lbl: Label = null
var _esc_right_scroll: ScrollContainer = null
var _esc_bottom_right: PanelContainer = null
var _cam_mode_lbl: Label = null
var _video_settings_btn: Button = null
var _video_settings_panel: VideoSettingsPanelScript = null
var _video_settings: Dictionary = VideoSettings.default_settings()

# Bot Top Bar & ASR Monitor Panel
var _bot_bar: PanelContainer = null
var _bot_bar_dot: PanelContainer = null
var _bot_bar_lbl: Label = null
var _bot_takeover_btn: Button = null
var _bot_disconnect_btn: Button = null

var _asr_panel: PanelContainer = null
var _asr_badge_lbl: Label = null
var _asr_collapse_btn: Button = null
var _asr_body: VBoxContainer = null
var _asr_rms_lbl: Label = null
var _asr_rms_bar: ProgressBar = null
var _asr_partial_lbl: Label = null
var _asr_log: RichTextLabel = null
var _asr_collapsed: bool = false
var _asr_transcript_lines: Array[String] = []

# Room Create Modal
var _room_create_dlg: AcceptDialog = null
var _room_create_name: LineEdit = null
var _room_create_layout: OptionButton = null
var _room_create_radius: SpinBox = null

# Rooms & Seating Controls
var _room_select: OptionButton = null
var _rooms_cache: Array = []
var _layout_round_btn: Button = null
var _layout_side_btn: Button = null
var _seat_radius_row: HBoxContainer = null
var _radius_slider: HSlider = null
var _radius_val_lbl: Label = null
var _radius_reset_btn: Button = null
var _seat_grid: GridContainer = null
var _seat_buttons: Array[Button] = []

# World Controls
var _world_default_btn: Button = null
var _world_xr_btn: Button = null
var _world_usd_btn: Button = null
var _world_status_lbl: Label = null
var _sub_world_chk: CheckBox = null
var _xr_labels_chk: CheckBox = null
var _xr_wire_chk: CheckBox = null
var _xr_refresh_btn: Button = null

# Members Controls
var _members_count_lbl: Label = null
var _members_list: ItemList = null
var _members_pids: Array[int] = []
var _toggle_admin_btn: Button = null

# Avatar & VRMA Controls
var _vrm_fd: FileDialog = null
var _vrma_fd: FileDialog = null
var _avatar_status_lbl: Label = null
var _vmc_status_lbl: Label = null
var _vrma_controls_box: VBoxContainer = null
var _vrma_play_btn: Button = null
var _vrma_loop_chk: CheckBox = null
var _vrma_speed_slider: HSlider = null
var _vrma_scrub_slider: HSlider = null
var _vrma_time_lbl: Label = null
var _scrubbing_vrma: bool = false

# Voice Controls
var _mic_toggle_btn: Button = null
var _mic_mute_btn: Button = null
var _mic_device_opt: OptionButton = null
var _voice_mode_opt: OptionButton = null
var _loopback_chk: CheckBox = null
var _out_mute_chk: CheckBox = null
var _mic_meter_bar: ProgressBar = null
var _voice_status_lbl: Label = null

# Expression & Lip-Sync Left Drawer
var _expr_panel: PanelContainer = null
var _dbg_mic_state_lbl: Label = null
var _dbg_rms_lbl: Label = null
var _dbg_hangover_lbl: Label = null
var _dbg_lip_target_lbl: Label = null
var _dbg_lip_curr_lbl: Label = null
var _dbg_lip_bar: ProgressBar = null
var _chk_lipsync: CheckBox = null
var _chk_autoblink: CheckBox = null
var _vad_slider: HSlider = null
var _vad_val_lbl: Label = null
var _lip_gain_slider: HSlider = null
var _lip_gain_val_lbl: Label = null
var _expr_sliders_box: VBoxContainer = null
var _expr_sliders: Dictionary = {}

var _local_coords: Vector3 = Vector3.ZERO
var _mouse_captured: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	_bind_signals()
	resized.connect(_apply_responsive_layout)
	call_deferred("_apply_responsive_layout")


func _apply_responsive_layout() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return

	var compact: bool = w < 1120.0
	if _esc_right_scroll != null:
		_esc_right_scroll.offset_left = -300.0 if compact else -314.0
		_esc_right_scroll.offset_right = -14.0

	if _chat_box != null:
		_chat_box.offset_right = 254.0 if compact else 354.0
		_chat_box.offset_top = -204.0 if h < 700.0 else -224.0

	if _expr_panel != null:
		_expr_panel.offset_right = 290.0 if compact else 346.0
		var chat_top: float = _chat_box.offset_top if _chat_box != null else -224.0
		_expr_panel.offset_bottom = chat_top - 12.0

	if _esc_bottom_right != null:
		if not compact:
			_esc_bottom_right.anchor_left = 0.5
			_esc_bottom_right.anchor_right = 0.5
			_esc_bottom_right.grow_horizontal = Control.GROW_DIRECTION_BOTH
			_esc_bottom_right.offset_left = -205.0
			_esc_bottom_right.offset_right = 205.0
			_esc_bottom_right.offset_top = -82.0
			_esc_bottom_right.offset_bottom = -14.0
		else:
			var left_edge: float = (_chat_box.offset_right if _chat_box != null else 254.0) + 12.0
			var right_edge: float = w + (_esc_right_scroll.offset_left if _esc_right_scroll != null else -300.0) - 12.0
			_esc_bottom_right.anchor_left = 0.0
			_esc_bottom_right.anchor_right = 0.0
			_esc_bottom_right.grow_horizontal = Control.GROW_DIRECTION_END
			_esc_bottom_right.offset_left = left_edge
			_esc_bottom_right.offset_right = right_edge
			_esc_bottom_right.offset_top = -86.0
			_esc_bottom_right.offset_bottom = -14.0

	if _hint_panel != null:
		if not compact:
			_hint_panel.anchor_left = 0.5
			_hint_panel.anchor_right = 0.5
			_hint_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
			_hint_panel.offset_left = -245.0
			_hint_panel.offset_right = 245.0
		else:
			var left_edge: float = (_chat_box.offset_right if _chat_box != null else 254.0) + 12.0
			var right_bound: float = w - 14.0
			var avail: float = maxf(240.0, right_bound - left_edge)
			var hint_w: float = minf(490.0, avail)
			var x0: float = left_edge + (avail - hint_w) * 0.5
			_hint_panel.anchor_left = 0.0
			_hint_panel.anchor_right = 0.0
			_hint_panel.grow_horizontal = Control.GROW_DIRECTION_END
			_hint_panel.offset_left = x0
			_hint_panel.offset_right = x0 + hint_w

	if _video_settings_panel != null and _video_settings_panel.visible:
		_video_settings_panel.refresh_resolution_readout(_get_viewport_pixel_size())


func bind_world(wc: WorldController) -> void:
	world_ctrl = wc
	if world_ctrl == null:
		return
	world_ctrl.local_coords_updated.connect(func(pos: Vector3) -> void:
		_local_coords = pos
		_refresh_top_stats()
	)
	if world_ctrl.local_player != null:
		world_ctrl.local_player.mouse_capture_changed.connect(func(captured: bool) -> void:
			_mouse_captured = captured
			_sync_crosshair()
		)
		if world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.avatar_changed.connect(_on_local_avatar_changed)
	if world_ctrl.voice_engine != null:
		world_ctrl.voice_engine.local_activity.connect(_on_local_voice_activity)


func reset_for_session() -> void:
	if _chat_log != null:
		_chat_log.clear()
	if _video_settings_panel != null and _video_settings_panel.visible:
		_video_settings_panel.close_panel()
	_set_esc_menu(false)
	_expr_panel.visible = false
	_tab_panel.visible = false
	append_chat("[系统] 已连接到房间。")
	_refresh_mic_devices()
	_rebuild_expression_sliders()
	_refresh_all()
	_emit_blocking()


func append_chat(line: String) -> void:
	if _chat_log != null:
		_chat_log.append_text(line + "\n")


func _has_modal_open() -> bool:
	var room_dlg_open := _room_create_dlg != null and _room_create_dlg.visible
	var vrm_open := _vrm_fd != null and _vrm_fd.visible
	var vrma_open := _vrma_fd != null and _vrma_fd.visible
	var video_open := _video_settings_panel != null and _video_settings_panel.visible
	return room_dlg_open or vrm_open or vrma_open or video_open


func is_input_blocking() -> bool:
	var chat_focused := _chat_input != null and _chat_input.has_focus()
	return chat_focused or _esc_active or _has_modal_open()


func _emit_blocking() -> void:
	_sync_crosshair()
	input_blocking_changed.emit(is_input_blocking())


func _sync_crosshair() -> void:
	if _crosshair != null:
		_crosshair.visible = _mouse_captured and not is_input_blocking()


func _build_ui() -> void:
	# 1. Top-Left Minimal Stats (stacked compact cards matching desktop .hud-top-left)
	_tl_box = VBoxContainer.new()
	_tl_box.anchor_left = 0.0
	_tl_box.anchor_top = 0.0
	_tl_box.anchor_right = 0.0
	_tl_box.anchor_bottom = 0.0
	_tl_box.offset_left = 14
	_tl_box.offset_top = 14
	_tl_box.offset_right = 240
	_tl_box.offset_bottom = 78
	_tl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tl_box.add_theme_constant_override("separation", 6)
	add_child(_tl_box)

	var c1 := PanelContainer.new()
	c1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c1.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	UiTheme.style_panel(c1, UiTheme.COL_HUD, UiTheme.COL_BORDER, 8, 11, 4)
	_tl_box.add_child(c1)
	_coords_lbl = Label.new()
	_coords_lbl.text = "Pos: 0.00, 0.00, 0.00"
	_coords_lbl.add_theme_font_size_override("font_size", 11)
	_coords_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	c1.add_child(_coords_lbl)

	var c2 := PanelContainer.new()
	c2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c2.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	UiTheme.style_panel(c2, UiTheme.COL_HUD, UiTheme.COL_BORDER, 8, 11, 4)
	_tl_box.add_child(c2)
	var c2h := HBoxContainer.new()
	c2h.add_theme_constant_override("separation", 7)
	c2.add_child(c2h)
	_online_lbl = Label.new()
	_online_lbl.text = "在线 1"
	_online_lbl.add_theme_font_size_override("font_size", 11)
	_online_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	c2h.add_child(_online_lbl)
	var sep_lbl := Label.new()
	sep_lbl.text = "|"
	sep_lbl.add_theme_font_size_override("font_size", 11)
	sep_lbl.add_theme_color_override("font_color", UiTheme.COL_TERTIARY)
	c2h.add_child(sep_lbl)
	_rtt_lbl = Label.new()
	_rtt_lbl.text = "-- ms"
	_rtt_lbl.add_theme_font_size_override("font_size", 11)
	_rtt_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	c2h.add_child(_rtt_lbl)

	# 2. Bottom-Center Subtle Pointer Hint (matching desktop .pointer-hint)
	_hint_panel = PanelContainer.new()
	_hint_panel.anchor_left = 0.5
	_hint_panel.anchor_right = 0.5
	_hint_panel.anchor_top = 1.0
	_hint_panel.anchor_bottom = 1.0
	_hint_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_panel.offset_left = -245
	_hint_panel.offset_right = 245
	_hint_panel.offset_top = -42
	_hint_panel.offset_bottom = -14
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiTheme.style_panel(_hint_panel, UiTheme.COL_HUD, UiTheme.COL_BORDER, 14, 12, 4)
	add_child(_hint_panel)
	var h_lbl := Label.new()
	h_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h_lbl.add_theme_font_size_override("font_size", 11)
	h_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	h_lbl.text = "按 ESC 打开菜单 · 按 Tab 查看玩家列表 · 点击画面锁定视角 · 按 F5 切换视角"
	_hint_panel.add_child(h_lbl)

	# 3. ESC Top-Center Room Card + Return Home + Video Settings
	_esc_top_center = VBoxContainer.new()
	_esc_top_center.anchor_left = 0.5
	_esc_top_center.anchor_right = 0.5
	_esc_top_center.anchor_top = 0.0
	_esc_top_center.anchor_bottom = 0.0
	_esc_top_center.offset_left = -140
	_esc_top_center.offset_right = 140
	_esc_top_center.offset_top = 14
	_esc_top_center.offset_bottom = 130
	_esc_top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_esc_top_center.add_theme_constant_override("separation", 6)
	_esc_top_center.visible = false
	add_child(_esc_top_center)

	var room_card := PanelContainer.new()
	room_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiTheme.style_panel(room_card, UiTheme.COL_HUD, UiTheme.COL_BORDER_STRONG, 9, 16, 6)
	_esc_top_center.add_child(room_card)
	_esc_room_lbl = Label.new()
	_esc_room_lbl.text = "#0 Public Lobby"
	_esc_room_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_esc_room_lbl.add_theme_font_size_override("font_size", 13)
	room_card.add_child(_esc_room_lbl)

	var disc_btn := Button.new()
	disc_btn.text = "返回主页"
	disc_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiTheme.style_hud_danger_button(disc_btn)
	disc_btn.pressed.connect(_on_disconnect_pressed)
	_esc_top_center.add_child(disc_btn)

	_video_settings_btn = Button.new()
	_video_settings_btn.text = "视频设置"
	_video_settings_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var vs_norm := UiTheme.make_flat_box(UiTheme.COL_HUD, UiTheme.COL_BORDER_STRONG, 8, 12, 6, 1)
	var vs_hov := UiTheme.make_flat_box(UiTheme.COL_CONTROL_HOVER, UiTheme.COL_ACCENT, 8, 12, 6, 1)
	var empty_focus := StyleBoxEmpty.new()
	_video_settings_btn.add_theme_stylebox_override("normal", vs_norm)
	_video_settings_btn.add_theme_stylebox_override("hover", vs_hov)
	_video_settings_btn.add_theme_stylebox_override("pressed", vs_hov)
	_video_settings_btn.add_theme_stylebox_override("hover_pressed", vs_hov)
	_video_settings_btn.add_theme_stylebox_override("focus", empty_focus)
	_video_settings_btn.add_theme_color_override("font_color", UiTheme.COL_TEXT)
	_video_settings_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_video_settings_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	_video_settings_btn.pressed.connect(_on_video_settings_pressed)
	_esc_top_center.add_child(_video_settings_btn)

	# 4. Crosshair
	_crosshair = ColorRect.new()
	_crosshair.anchor_left = 0.5
	_crosshair.anchor_right = 0.5
	_crosshair.anchor_top = 0.5
	_crosshair.anchor_bottom = 0.5
	_crosshair.offset_left = -3
	_crosshair.offset_top = -3
	_crosshair.offset_right = 3
	_crosshair.offset_bottom = 3
	_crosshair.color = Color(1.0, 1.0, 1.0, 0.80)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.visible = false
	add_child(_crosshair)

	# 5. Bottom-Left Chat Stream
	_chat_box = VBoxContainer.new()
	_chat_box.anchor_left = 0.0
	_chat_box.anchor_right = 0.0
	_chat_box.anchor_top = 1.0
	_chat_box.anchor_bottom = 1.0
	_chat_box.offset_left = 14
	_chat_box.offset_right = 354
	_chat_box.offset_top = -224
	_chat_box.offset_bottom = -14
	_chat_box.add_theme_constant_override("separation", 6)
	add_child(_chat_box)

	var chat_panel := PanelContainer.new()
	chat_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(chat_panel, UiTheme.COL_HUD_CHAT, UiTheme.COL_BORDER, 10, 10, 8)
	_chat_box.add_child(chat_panel)
	_chat_log = RichTextLabel.new()
	_chat_log.scroll_following = true
	_chat_log.bbcode_enabled = false
	_chat_log.add_theme_font_size_override("normal_font_size", 12)
	chat_panel.add_child(_chat_log)

	var chat_row := HBoxContainer.new()
	chat_row.add_theme_constant_override("separation", 6)
	_chat_box.add_child(chat_row)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "按 [T] 输入聊天消息，Enter 发送，ESC 取消..."
	_chat_input.max_length = 500
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.text_submitted.connect(_on_chat_submitted)
	_chat_input.focus_entered.connect(_emit_blocking)
	_chat_input.focus_exited.connect(_emit_blocking)
	chat_row.add_child(_chat_input)
	_chat_send_btn = Button.new()
	_chat_send_btn.text = "发送"
	UiTheme.style_primary_button(_chat_send_btn)
	_chat_send_btn.pressed.connect(func() -> void: await _on_chat_submitted(_chat_input.text))
	chat_row.add_child(_chat_send_btn)

	# 6. Tab Player List Overlay
	_tab_panel = PanelContainer.new()
	_tab_panel.anchor_left = 0.5
	_tab_panel.anchor_right = 0.5
	_tab_panel.anchor_top = 0.0
	_tab_panel.anchor_bottom = 0.0
	_tab_panel.offset_left = -235
	_tab_panel.offset_right = 235
	_tab_panel.offset_top = 22
	_tab_panel.offset_bottom = 350
	_tab_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tab_panel.visible = false
	UiTheme.style_panel(_tab_panel, UiTheme.COL_HUD, UiTheme.COL_BORDER_STRONG, 12, 14, 12)
	add_child(_tab_panel)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 8)
	_tab_panel.add_child(tv)
	var th := HBoxContainer.new()
	tv.add_child(th)
	_tab_title_lbl = Label.new()
	_tab_title_lbl.text = "房间玩家列表"
	_tab_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(_tab_title_lbl)
	_tab_sub_lbl = Label.new()
	_tab_sub_lbl.text = "1 / 7 人"
	_tab_sub_lbl.add_theme_font_size_override("font_size", 11)
	_tab_sub_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	th.add_child(_tab_sub_lbl)
	_tab_players_list = ItemList.new()
	_tab_players_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tab_players_list.custom_minimum_size = Vector2(440, 230)
	_tab_players_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(_tab_players_list)

	# 7. ESC Right Scrollable Sidebar (300px right column, keeps center 3D view clear!)
	_esc_right_scroll = ScrollContainer.new()
	_esc_right_scroll.anchor_left = 1.0
	_esc_right_scroll.anchor_right = 1.0
	_esc_right_scroll.anchor_top = 0.0
	_esc_right_scroll.anchor_bottom = 1.0
	_esc_right_scroll.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_esc_right_scroll.offset_left = -314
	_esc_right_scroll.offset_right = -14
	_esc_right_scroll.offset_top = 14
	_esc_right_scroll.offset_bottom = -14
	_esc_right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_esc_right_scroll.visible = false
	add_child(_esc_right_scroll)

	var r_vbox := VBoxContainer.new()
	r_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_vbox.add_theme_constant_override("separation", 8)
	_esc_right_scroll.add_child(r_vbox)

	_build_sidebar_rooms(r_vbox)
	_build_sidebar_seating(r_vbox)
	_build_sidebar_world(r_vbox)
	_build_sidebar_members(r_vbox)
	_build_sidebar_avatar_vrma(r_vbox)
	_build_sidebar_voice(r_vbox)

	# 8. ESC Bottom-Center Operation Hint / Controls Card
	_esc_bottom_right = PanelContainer.new()
	_esc_bottom_right.anchor_left = 0.5
	_esc_bottom_right.anchor_right = 0.5
	_esc_bottom_right.anchor_top = 1.0
	_esc_bottom_right.anchor_bottom = 1.0
	_esc_bottom_right.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_esc_bottom_right.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_esc_bottom_right.offset_left = -205
	_esc_bottom_right.offset_right = 205
	_esc_bottom_right.offset_top = -82
	_esc_bottom_right.offset_bottom = -14
	_esc_bottom_right.visible = false
	UiTheme.style_panel(_esc_bottom_right, UiTheme.COL_HUD, UiTheme.COL_BORDER, 10, 14, 9)
	add_child(_esc_bottom_right)
	var brv := VBoxContainer.new()
	brv.add_theme_constant_override("separation", 2)
	_esc_bottom_right.add_child(brv)
	var k1 := Label.new()
	k1.text = "WASD 移动 · Shift 疾跑 · Space 跳 · C 蹲 · Z 趴 · V 说话"
	k1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	k1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	k1.add_theme_font_size_override("font_size", 11)
	k1.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	brv.add_child(k1)
	var k2 := Label.new()
	k2.text = "T 聊天 · ESC 开关菜单 · Tab 玩家表 · F5 视角 · R 回座"
	k2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	k2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	k2.add_theme_font_size_override("font_size", 11)
	k2.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	brv.add_child(k2)
	_cam_mode_lbl = Label.new()
	_cam_mode_lbl.text = "视角：第三人称 (按 F5 切换)"
	_cam_mode_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cam_mode_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_cam_mode_lbl.add_theme_font_size_override("font_size", 11)
	_cam_mode_lbl.add_theme_color_override("font_color", Color("#7cc0ff"))
	brv.add_child(_cam_mode_lbl)

	# 9. Left Floating Expression & Lip-Sync Debug Drawer
	_build_expr_debug_panel()

	# 10. Dialogs (Room Create, VRM Pick, VRMA Pick)
	_room_create_dlg = AcceptDialog.new()
	_room_create_dlg.title = "创建新房间"
	_room_create_dlg.ok_button_text = "创建并进入"
	var rcv := VBoxContainer.new()
	rcv.custom_minimum_size = Vector2(340, 160)
	_room_create_dlg.add_child(rcv)
	rcv.add_child(_mk_lbl("房间名称:"))
	_room_create_name = LineEdit.new()
	_room_create_name.placeholder_text = "例如：圆桌聊天室"
	rcv.add_child(_room_create_name)
	rcv.add_child(_mk_lbl("初始座位布局:"))
	_room_create_layout = OptionButton.new()
	_room_create_layout.add_item("0 · Round（圆环围坐）", 0)
	_room_create_layout.add_item("1 · Side by side（平行并排）", 1)
	rcv.add_child(_room_create_layout)
	rcv.add_child(_mk_lbl("环形半径 (m, 0.6~5.0):"))
	_room_create_radius = SpinBox.new()
	_room_create_radius.min_value = 0.6
	_room_create_radius.max_value = 5.0
	_room_create_radius.step = 0.05
	_room_create_radius.value = 1.125
	rcv.add_child(_room_create_radius)
	_room_create_dlg.confirmed.connect(_on_create_room_confirmed)
	add_child(_room_create_dlg)

	_vrm_fd = FileDialog.new()
	_vrm_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_vrm_fd.access = FileDialog.ACCESS_FILESYSTEM
	_vrm_fd.filters = PackedStringArray(["*.vrm ; VRM Avatar Files"])
	_vrm_fd.file_selected.connect(_on_local_vrm_file_selected)
	_vrm_fd.canceled.connect(_emit_blocking)
	add_child(_vrm_fd)

	_vrma_fd = FileDialog.new()
	_vrma_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_vrma_fd.access = FileDialog.ACCESS_FILESYSTEM
	_vrma_fd.filters = PackedStringArray(["*.vrma ; VRM Animation Files"])
	_vrma_fd.file_selected.connect(_on_vrma_file_selected)
	_vrma_fd.canceled.connect(_emit_blocking)
	add_child(_vrma_fd)

	_video_settings_panel = VideoSettingsPanelScript.new()
	_video_settings_panel.settings_changed.connect(_on_video_settings_changed)
	_video_settings_panel.closed.connect(_emit_blocking)
	add_child(_video_settings_panel)

	# 11. Bot Top Status Bar & Bottom-Right Streaming ASR Panel
	_build_bot_overlays()


func _build_bot_overlays() -> void:
	_bot_bar = PanelContainer.new()
	_bot_bar.anchor_left = 0.5
	_bot_bar.anchor_right = 0.5
	_bot_bar.anchor_top = 0.0
	_bot_bar.anchor_bottom = 0.0
	_bot_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_bot_bar.offset_left = -220
	_bot_bar.offset_right = 220
	_bot_bar.offset_top = 12
	_bot_bar.offset_bottom = 52
	_bot_bar.visible = false
	_bot_bar.tooltip_text = "挂机建议保持窗口置于后台或缩窗，避免最小化导致截图超时"
	UiTheme.style_panel(_bot_bar, UiTheme.COL_HUD, UiTheme.COL_BORDER_STRONG, 10, 10, 6)
	add_child(_bot_bar)

	var b_hbox := HBoxContainer.new()
	b_hbox.add_theme_constant_override("separation", 8)
	_bot_bar.add_child(b_hbox)

	_bot_bar_dot = PanelContainer.new()
	_bot_bar_dot.custom_minimum_size = Vector2(9, 9)
	_bot_bar_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiTheme.style_panel(_bot_bar_dot, UiTheme.COL_GREEN, Color.TRANSPARENT, 5, 0, 0)
	b_hbox.add_child(_bot_bar_dot)

	_bot_bar_lbl = Label.new()
	_bot_bar_lbl.text = "AI 托管中 · 127.0.0.1:25600"
	_bot_bar_lbl.add_theme_font_size_override("font_size", 12)
	b_hbox.add_child(_bot_bar_lbl)

	_bot_takeover_btn = Button.new()
	_bot_takeover_btn.text = "人工接管"
	_bot_takeover_btn.add_theme_font_size_override("font_size", 11)
	_bot_takeover_btn.pressed.connect(_on_bot_takeover_pressed)
	b_hbox.add_child(_bot_takeover_btn)

	_bot_disconnect_btn = Button.new()
	_bot_disconnect_btn.text = "返回主页"
	_bot_disconnect_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_hud_danger_button(_bot_disconnect_btn)
	_bot_disconnect_btn.pressed.connect(_on_disconnect_pressed)
	b_hbox.add_child(_bot_disconnect_btn)

	_asr_panel = PanelContainer.new()
	_asr_panel.anchor_left = 1.0
	_asr_panel.anchor_right = 1.0
	_asr_panel.anchor_top = 1.0
	_asr_panel.anchor_bottom = 1.0
	_asr_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_asr_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_asr_panel.offset_left = -360
	_asr_panel.offset_right = -14
	_asr_panel.offset_top = -244
	_asr_panel.offset_bottom = -14
	_asr_panel.visible = false
	UiTheme.style_panel(_asr_panel, UiTheme.COL_HUD, UiTheme.COL_BORDER, 10, 10, 8)
	add_child(_asr_panel)

	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 6)
	_asr_panel.add_child(av)

	var a_hdr := HBoxContainer.new()
	a_hdr.add_theme_constant_override("separation", 6)
	av.add_child(a_hdr)
	var a_title := Label.new()
	a_title.text = "流式 ASR"
	a_title.add_theme_font_size_override("font_size", 12)
	a_hdr.add_child(a_title)

	_asr_badge_lbl = Label.new()
	_asr_badge_lbl.text = "未启用"
	_asr_badge_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_asr_badge_lbl.add_theme_font_size_override("font_size", 11)
	_asr_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	a_hdr.add_child(_asr_badge_lbl)

	var a_clr := Button.new()
	a_clr.text = "清空"
	a_clr.add_theme_font_size_override("font_size", 11)
	a_clr.pressed.connect(_on_asr_clear_pressed)
	a_hdr.add_child(a_clr)

	_asr_collapse_btn = Button.new()
	_asr_collapse_btn.text = "收起"
	_asr_collapse_btn.add_theme_font_size_override("font_size", 11)
	_asr_collapse_btn.pressed.connect(_on_asr_collapse_pressed)
	a_hdr.add_child(_asr_collapse_btn)

	_asr_body = VBoxContainer.new()
	_asr_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_asr_body.add_theme_constant_override("separation", 5)
	av.add_child(_asr_body)

	var rms_row := HBoxContainer.new()
	rms_row.add_theme_constant_override("separation", 8)
	_asr_body.add_child(rms_row)
	_asr_rms_lbl = Label.new()
	_asr_rms_lbl.text = "待机 · 阈值 0.020"
	_asr_rms_lbl.add_theme_font_size_override("font_size", 11)
	_asr_rms_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	rms_row.add_child(_asr_rms_lbl)

	_asr_rms_bar = ProgressBar.new()
	_asr_rms_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_asr_rms_bar.custom_minimum_size = Vector2(80, 8)
	_asr_rms_bar.show_percentage = false
	_asr_rms_bar.max_value = 100.0
	rms_row.add_child(_asr_rms_bar)

	_asr_partial_lbl = Label.new()
	_asr_partial_lbl.visible = false
	_asr_partial_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_asr_partial_lbl.add_theme_font_size_override("font_size", 11)
	_asr_partial_lbl.add_theme_color_override("font_color", Color("#7cc0ff"))
	_asr_body.add_child(_asr_partial_lbl)

	_asr_log = RichTextLabel.new()
	_asr_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_asr_log.scroll_following = true
	_asr_log.bbcode_enabled = false
	_asr_log.add_theme_font_size_override("normal_font_size", 11)
	_asr_body.add_child(_asr_log)


func _build_sidebar_rooms(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var r_title := _mk_lbl("房间管理")
	r_title.add_theme_font_size_override("font_size", 12)
	v.add_child(r_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	v.add_child(row)
	_room_select = OptionButton.new()
	_room_select.clip_text = true
	_room_select.fit_to_longest_item = false
	_room_select.add_theme_font_size_override("font_size", 12)
	_room_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_select.item_selected.connect(_on_room_selected)
	row.add_child(_room_select)
	var ref_btn := Button.new()
	ref_btn.text = "↻"
	ref_btn.pressed.connect(_refresh_rooms)
	row.add_child(ref_btn)
	var add_btn := Button.new()
	add_btn.text = "+"
	add_btn.pressed.connect(func() -> void:
		_room_create_name.text = ""
		_room_create_dlg.popup_centered(Vector2i(360, 210))
		_emit_blocking()
	)
	row.add_child(add_btn)


func _build_sidebar_seating(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var h := HBoxContainer.new()
	v.add_child(h)
	var lbl := _mk_lbl("座位与布局")
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(lbl)
	_layout_round_btn = Button.new()
	_layout_round_btn.text = "Round"
	_layout_round_btn.clip_text = true
	_layout_round_btn.toggle_mode = true
	_layout_round_btn.add_theme_font_size_override("font_size", 11)
	_layout_round_btn.pressed.connect(func() -> void: await _apply_layout(0))
	h.add_child(_layout_round_btn)
	_layout_side_btn = Button.new()
	_layout_side_btn.text = "Side"
	_layout_side_btn.clip_text = true
	_layout_side_btn.toggle_mode = true
	_layout_side_btn.add_theme_font_size_override("font_size", 11)
	_layout_side_btn.pressed.connect(func() -> void: await _apply_layout(1))
	h.add_child(_layout_side_btn)

	_seat_radius_row = HBoxContainer.new()
	_seat_radius_row.add_theme_constant_override("separation", 4)
	v.add_child(_seat_radius_row)
	var r_lbl := _mk_lbl("环形半径")
	r_lbl.add_theme_font_size_override("font_size", 11)
	_seat_radius_row.add_child(r_lbl)
	_radius_slider = HSlider.new()
	_radius_slider.min_value = 0.6
	_radius_slider.max_value = 5.0
	_radius_slider.step = 0.05
	_radius_slider.value = 1.125
	_radius_slider.custom_minimum_size = Vector2(56, 0)
	_radius_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_radius_slider.value_changed.connect(func(val: float) -> void: _radius_val_lbl.text = "%.2fm" % val)
	_radius_slider.drag_ended.connect(func(ch: bool) -> void:
		if ch:
			await _apply_radius(_radius_slider.value)
	)
	_seat_radius_row.add_child(_radius_slider)
	_radius_val_lbl = Label.new()
	_radius_val_lbl.text = "1.13m"
	_radius_val_lbl.add_theme_font_size_override("font_size", 11)
	_seat_radius_row.add_child(_radius_val_lbl)
	_radius_reset_btn = Button.new()
	_radius_reset_btn.text = "默认"
	_radius_reset_btn.add_theme_font_size_override("font_size", 11)
	_radius_reset_btn.pressed.connect(func() -> void:
		_radius_slider.value = 1.125
		await _apply_radius(1.125)
	)
	_seat_radius_row.add_child(_radius_reset_btn)

	_seat_grid = GridContainer.new()
	_seat_grid.columns = 4
	v.add_child(_seat_grid)
	_rebuild_seat_buttons(7)

	var rst := Button.new()
	rst.text = "重置位置与视角 (R)"
	rst.clip_text = true
	rst.add_theme_font_size_override("font_size", 11)
	rst.pressed.connect(func() -> void:
		if world_ctrl != null:
			world_ctrl.reset_local_to_assigned_seat()
	)
	v.add_child(rst)


func _build_sidebar_world(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var lbl := _mk_lbl("世界与场景")
	lbl.add_theme_font_size_override("font_size", 12)
	v.add_child(lbl)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	v.add_child(h)

	_world_default_btn = Button.new()
	_world_default_btn.text = "默认"
	_world_default_btn.clip_text = true
	_world_default_btn.toggle_mode = true
	_world_default_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_default_btn.add_theme_font_size_override("font_size", 11)
	_world_default_btn.pressed.connect(func() -> void: await _send_world("set_type", 0))
	h.add_child(_world_default_btn)
	_world_xr_btn = Button.new()
	_world_xr_btn.text = "XR 扫描"
	_world_xr_btn.clip_text = true
	_world_xr_btn.toggle_mode = true
	_world_xr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_xr_btn.add_theme_font_size_override("font_size", 11)
	_world_xr_btn.pressed.connect(func() -> void: await _send_world("set_type", 1))
	h.add_child(_world_xr_btn)
	_world_usd_btn = Button.new()
	_world_usd_btn.text = "USD 预留"
	_world_usd_btn.clip_text = true
	_world_usd_btn.toggle_mode = true
	_world_usd_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_usd_btn.add_theme_font_size_override("font_size", 11)
	_world_usd_btn.pressed.connect(func() -> void: await _send_world("set_type", 2))
	h.add_child(_world_usd_btn)

	_world_status_lbl = Label.new()
	_world_status_lbl.text = "默认虚拟场景"
	_world_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_world_status_lbl.add_theme_font_size_override("font_size", 11)
	v.add_child(_world_status_lbl)

	var tr := HFlowContainer.new()
	v.add_child(tr)
	_sub_world_chk = CheckBox.new()
	_sub_world_chk.text = "订阅更新"
	_sub_world_chk.add_theme_font_size_override("font_size", 11)
	_sub_world_chk.button_pressed = true
	_sub_world_chk.toggled.connect(func(on: bool) -> void:
		var s := get_node_or_null("/root/AppState")
		if s != null and s.has_method("set_world_subscribed_state"):
			s.set_world_subscribed_state(on)
		if not on and world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.clear()
			if world_ctrl.has_method("_sync_xr_stats_to_state"):
				world_ctrl._sync_xr_stats_to_state()
		var c := get_node_or_null("/root/BridgeClient")
		if c != null:
			await c.set_world_subscribed(on)
	)
	tr.add_child(_sub_world_chk)

	_xr_labels_chk = CheckBox.new()
	_xr_labels_chk.text = "语义标签"
	_xr_labels_chk.add_theme_font_size_override("font_size", 11)
	_xr_labels_chk.button_pressed = true
	_xr_labels_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.set_labels_visible(on)
	)
	tr.add_child(_xr_labels_chk)

	_xr_wire_chk = CheckBox.new()
	_xr_wire_chk.text = "网格线框"
	_xr_wire_chk.add_theme_font_size_override("font_size", 11)
	_xr_wire_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.set_wireframe_enabled(on)
	)
	tr.add_child(_xr_wire_chk)

	_xr_refresh_btn = Button.new()
	_xr_refresh_btn.text = "刷新网格"
	_xr_refresh_btn.add_theme_font_size_override("font_size", 11)
	_xr_refresh_btn.pressed.connect(func() -> void:
		if world_ctrl != null and world_ctrl.has_method("refresh_xr_world_snapshot"):
			world_ctrl.refresh_xr_world_snapshot()
	)
	tr.add_child(_xr_refresh_btn)


func _build_sidebar_members(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var h := HBoxContainer.new()
	v.add_child(h)
	var lbl := _mk_lbl("房间成员与管理员")
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(lbl)
	_members_count_lbl = Label.new()
	_members_count_lbl.text = "1 人"
	_members_count_lbl.add_theme_font_size_override("font_size", 11)
	h.add_child(_members_count_lbl)

	_members_list = ItemList.new()
	_members_list.custom_minimum_size = Vector2(0, 84)
	_members_list.add_theme_font_size_override("font_size", 11)
	v.add_child(_members_list)

	_toggle_admin_btn = Button.new()
	_toggle_admin_btn.text = "授予 / 撤销选中管理员"
	_toggle_admin_btn.clip_text = true
	_toggle_admin_btn.add_theme_font_size_override("font_size", 11)
	_toggle_admin_btn.pressed.connect(_on_toggle_selected_member_admin)
	v.add_child(_toggle_admin_btn)


func _build_sidebar_avatar_vrma(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 4)
	v.add_child(r1)
	var imp_vrm := Button.new()
	imp_vrm.text = "导入 VRM"
	imp_vrm.clip_text = true
	imp_vrm.add_theme_font_size_override("font_size", 11)
	imp_vrm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_primary_button(imp_vrm)
	imp_vrm.pressed.connect(func() -> void:
		_vrm_fd.popup_centered_ratio(0.65)
		_emit_blocking()
	)
	r1.add_child(imp_vrm)

	var lib_btn := Button.new()
	lib_btn.text = "模型库"
	lib_btn.clip_text = true
	lib_btn.add_theme_font_size_override("font_size", 11)
	lib_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lib_btn.pressed.connect(func() -> void: open_models_library_requested.emit())
	r1.add_child(lib_btn)

	var imp_vrma := Button.new()
	imp_vrma.text = "导入 VRMA"
	imp_vrma.clip_text = true
	imp_vrma.add_theme_font_size_override("font_size", 11)
	imp_vrma.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_primary_button(imp_vrma)
	imp_vrma.pressed.connect(func() -> void:
		_vrma_fd.popup_centered_ratio(0.65)
		_emit_blocking()
	)
	r1.add_child(imp_vrma)

	_vrma_controls_box = VBoxContainer.new()
	_vrma_controls_box.visible = false
	v.add_child(_vrma_controls_box)

	var vh := HBoxContainer.new()
	_vrma_controls_box.add_child(vh)
	_vrma_play_btn = Button.new()
	_vrma_play_btn.text = "暂停动画"
	_vrma_play_btn.pressed.connect(_on_vrma_play_pause)
	vh.add_child(_vrma_play_btn)
	var stop_btn := Button.new()
	stop_btn.text = "停止动画"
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
	_vrma_controls_box.add_child(vr2)
	vr2.add_child(_mk_lbl("倍速"))
	_vrma_speed_slider = HSlider.new()
	_vrma_speed_slider.min_value = 0.25
	_vrma_speed_slider.max_value = 2.0
	_vrma_speed_slider.step = 0.05
	_vrma_speed_slider.value = 1.0
	_vrma_speed_slider.custom_minimum_size = Vector2(80, 0)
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
	vr2.add_child(_vrma_time_lbl)

	var dbg_btn := Button.new()
	dbg_btn.text = "表情组 / 口型调试"
	dbg_btn.clip_text = true
	dbg_btn.add_theme_font_size_override("font_size", 11)
	dbg_btn.pressed.connect(func() -> void: _expr_panel.visible = not _expr_panel.visible)
	v.add_child(dbg_btn)

	_avatar_status_lbl = Label.new()
	_avatar_status_lbl.text = "当前模型：默认占位体"
	_avatar_status_lbl.add_theme_font_size_override("font_size", 11)
	_avatar_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(_avatar_status_lbl)
	_vmc_status_lbl = Label.new()
	_vmc_status_lbl.text = "VMC：25Hz 实时推送中（默认火柴人）"
	_vmc_status_lbl.add_theme_font_size_override("font_size", 11)
	_vmc_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(_vmc_status_lbl)


func _build_sidebar_voice(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 4)
	v.add_child(r1)
	_mic_toggle_btn = Button.new()
	_mic_toggle_btn.text = "开启麦克风"
	_mic_toggle_btn.clip_text = true
	_mic_toggle_btn.add_theme_font_size_override("font_size", 11)
	_mic_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_primary_button(_mic_toggle_btn)
	_mic_toggle_btn.pressed.connect(_on_toggle_mic_active)
	r1.add_child(_mic_toggle_btn)

	_mic_mute_btn = Button.new()
	_mic_mute_btn.text = "静音"
	_mic_mute_btn.clip_text = true
	_mic_mute_btn.add_theme_font_size_override("font_size", 11)
	_mic_mute_btn.disabled = true
	_mic_mute_btn.pressed.connect(_on_toggle_mic_mute)
	r1.add_child(_mic_mute_btn)

	var r_dev := HBoxContainer.new()
	r_dev.add_theme_constant_override("separation", 4)
	v.add_child(r_dev)
	_mic_device_opt = OptionButton.new()
	_mic_device_opt.clip_text = true
	_mic_device_opt.fit_to_longest_item = false
	_mic_device_opt.add_theme_font_size_override("font_size", 11)
	_mic_device_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mic_device_opt.item_selected.connect(func(idx: int) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_input_device(_mic_device_opt.get_item_text(idx))
	)
	r_dev.add_child(_mic_device_opt)
	var dev_ref := Button.new()
	dev_ref.text = "↻"
	dev_ref.pressed.connect(_refresh_mic_devices)
	r_dev.add_child(dev_ref)

	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 6)
	v.add_child(r2)
	var mode_lbl := _mk_lbl("模式")
	mode_lbl.add_theme_font_size_override("font_size", 11)
	r2.add_child(mode_lbl)
	_voice_mode_opt = OptionButton.new()
	_voice_mode_opt.clip_text = true
	_voice_mode_opt.fit_to_longest_item = false
	_voice_mode_opt.add_theme_font_size_override("font_size", 11)
	_voice_mode_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_voice_mode_opt.add_item("自由麦 (VAD)", 0)
	_voice_mode_opt.add_item("按键说话 (按住 V)", 1)
	_voice_mode_opt.item_selected.connect(func(idx: int) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_mode("ptt" if idx == 1 else "vad")
	)
	r2.add_child(_voice_mode_opt)

	var r3 := HBoxContainer.new()
	r3.add_theme_constant_override("separation", 10)
	v.add_child(r3)
	_loopback_chk = CheckBox.new()
	_loopback_chk.text = "耳返"
	_loopback_chk.add_theme_font_size_override("font_size", 11)
	_loopback_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_loopback_test(on)
	)
	r3.add_child(_loopback_chk)

	_out_mute_chk = CheckBox.new()
	_out_mute_chk.text = "静音输出"
	_out_mute_chk.add_theme_font_size_override("font_size", 11)
	_out_mute_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_output_muted(on)
	)
	r3.add_child(_out_mute_chk)

	_mic_meter_bar = ProgressBar.new()
	_mic_meter_bar.min_value = 0.0
	_mic_meter_bar.max_value = 100.0
	_mic_meter_bar.show_percentage = false
	_mic_meter_bar.custom_minimum_size = Vector2(0, 8)
	v.add_child(_mic_meter_bar)

	_voice_status_lbl = Label.new()
	_voice_status_lbl.text = "语音：未开启（3D 空间接收已就绪）"
	_voice_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_voice_status_lbl.add_theme_font_size_override("font_size", 11)
	v.add_child(_voice_status_lbl)


func _build_expr_debug_panel() -> void:
	_expr_panel = PanelContainer.new()
	_expr_panel.anchor_left = 0.0
	_expr_panel.anchor_right = 0.0
	_expr_panel.anchor_top = 0.0
	_expr_panel.anchor_bottom = 1.0
	_expr_panel.offset_left = 14
	_expr_panel.offset_right = 346
	_expr_panel.offset_top = 86
	_expr_panel.offset_bottom = -236
	_expr_panel.visible = false
	UiTheme.style_panel(_expr_panel, UiTheme.COL_HUD, UiTheme.COL_BORDER_STRONG, 10, 12, 10)
	add_child(_expr_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_expr_panel.add_child(v)

	var h := HBoxContainer.new()
	v.add_child(h)
	var title := _mk_lbl("表情组 & 口型调试")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(title)
	var rst_btn := Button.new()
	rst_btn.text = "全部重置"
	rst_btn.pressed.connect(_on_reset_expressions)
	h.add_child(rst_btn)
	var cls_btn := Button.new()
	cls_btn.text = "×"
	cls_btn.pressed.connect(func() -> void: _expr_panel.visible = false)
	h.add_child(cls_btn)

	var stat_grid := GridContainer.new()
	stat_grid.columns = 2
	v.add_child(stat_grid)
	stat_grid.add_child(_mk_lbl("采集状态:"))
	_dbg_mic_state_lbl = Label.new()
	_dbg_mic_state_lbl.text = "未开麦"
	stat_grid.add_child(_dbg_mic_state_lbl)

	stat_grid.add_child(_mk_lbl("原始 RMS:"))
	_dbg_rms_lbl = Label.new()
	_dbg_rms_lbl.text = "0.0000"
	stat_grid.add_child(_dbg_rms_lbl)

	stat_grid.add_child(_mk_lbl("VAD 尾音帧:"))
	_dbg_hangover_lbl = Label.new()
	_dbg_hangover_lbl.text = "0"
	stat_grid.add_child(_dbg_hangover_lbl)

	stat_grid.add_child(_mk_lbl("目标 / 当前 aa:"))
	var aa_row := HBoxContainer.new()
	stat_grid.add_child(aa_row)
	_dbg_lip_target_lbl = Label.new()
	_dbg_lip_target_lbl.text = "0.00 / "
	aa_row.add_child(_dbg_lip_target_lbl)
	_dbg_lip_curr_lbl = Label.new()
	_dbg_lip_curr_lbl.text = "0.00"
	aa_row.add_child(_dbg_lip_curr_lbl)

	_dbg_lip_bar = ProgressBar.new()
	_dbg_lip_bar.min_value = 0.0
	_dbg_lip_bar.max_value = 100.0
	_dbg_lip_bar.show_percentage = false
	_dbg_lip_bar.custom_minimum_size = Vector2(0, 8)
	v.add_child(_dbg_lip_bar)

	var t_row := HBoxContainer.new()
	v.add_child(t_row)
	_chk_lipsync = CheckBox.new()
	_chk_lipsync.text = "音频驱动口型"
	_chk_lipsync.button_pressed = true
	_chk_lipsync.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.lip_sync_enabled = on
	)
	t_row.add_child(_chk_lipsync)

	_chk_autoblink = CheckBox.new()
	_chk_autoblink.text = "自动眨眼"
	_chk_autoblink.button_pressed = true
	_chk_autoblink.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.auto_blink_enabled = on
	)
	t_row.add_child(_chk_autoblink)

	var vad_r := HBoxContainer.new()
	v.add_child(vad_r)
	vad_r.add_child(_mk_lbl("VAD 阈值"))
	_vad_slider = HSlider.new()
	_vad_slider.min_value = 0.002
	_vad_slider.max_value = 0.100
	_vad_slider.step = 0.002
	_vad_slider.value = 0.018
	_vad_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vad_slider.value_changed.connect(func(val: float) -> void:
		_vad_val_lbl.text = "%.3f" % val
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_vad_threshold(val)
	)
	vad_r.add_child(_vad_slider)
	_vad_val_lbl = Label.new()
	_vad_val_lbl.text = "0.018"
	vad_r.add_child(_vad_val_lbl)

	var gain_r := HBoxContainer.new()
	v.add_child(gain_r)
	gain_r.add_child(_mk_lbl("口型增益"))
	_lip_gain_slider = HSlider.new()
	_lip_gain_slider.min_value = 1.0
	_lip_gain_slider.max_value = 15.0
	_lip_gain_slider.step = 0.5
	_lip_gain_slider.value = 5.5
	_lip_gain_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lip_gain_slider.value_changed.connect(func(val: float) -> void:
		_lip_gain_val_lbl.text = "%.1fx" % val
		if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.lip_gain = val
	)
	gain_r.add_child(_lip_gain_slider)
	_lip_gain_val_lbl = Label.new()
	_lip_gain_val_lbl.text = "5.5x"
	gain_r.add_child(_lip_gain_val_lbl)

	v.add_child(HSeparator.new())
	v.add_child(_mk_lbl("当前角色表情组（拖动实时同步 VMC）:"))
	var expr_scroll := ScrollContainer.new()
	expr_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(expr_scroll)
	_expr_sliders_box = VBoxContainer.new()
	_expr_sliders_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	expr_scroll.add_child(_expr_sliders_box)


static func _mk_lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	state.players_changed.connect(_refresh_players_and_seats)
	state.rooms_updated.connect(_on_rooms_updated)
	state.room_switched.connect(func(_e: Dictionary) -> void: _refresh_all())
	state.room_layout_updated.connect(func(_e: Dictionary) -> void: _refresh_seating_ui())
	state.room_world_updated.connect(func(_e: Dictionary) -> void: _refresh_world_ui())
	state.xr_world_stats_updated.connect(_refresh_world_ui)
	state.pong_received.connect(func(_r: int) -> void: _refresh_top_stats())
	state.chat_received.connect(func(msg: Dictionary) -> void:
		append_chat("%s: %s" % [str(msg.get("name", msg.get("playerName", "Player"))), str(msg.get("text", ""))])
	)
	state.player_photo_received.connect(func(photo: Dictionary) -> void:
		var who := str(photo.get("name", "Player #%d" % int(photo.get("playerId", 0))))
		append_chat("📷 %s 分享了一张现场照片" % who)
	)
	state.server_error.connect(func(ev: Dictionary) -> void:
		append_chat("[服务端错误] %s" % str(ev.get("message", ev)))
	)
	state.camera_mode_changed.connect(func(mode: String) -> void:
		if _cam_mode_lbl != null:
			_cam_mode_lbl.text = "视角：%s (按 F5 切换)" % ("第一人称" if mode == "first" else "第三人称")
	)
	state.bot_status_updated.connect(_on_bot_status_updated)
	state.bot_asr_rms_received.connect(_on_bot_asr_rms)
	state.bot_asr_partial_received.connect(_on_bot_asr_partial)
	state.bot_asr_transcript_received.connect(_on_bot_asr_transcript)
	if not state.bot_status.is_empty():
		_on_bot_status_updated(state.bot_status)


func _on_local_avatar_changed() -> void:
	if not is_inside_tree() or world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null:
		return
	var ctrl := world_ctrl.local_player.avatar_ctrl
	_avatar_status_lbl.text = "当前模型：" + ctrl.avatar_label
	_vmc_status_lbl.text = "VMC：25Hz 实时推送中" if ctrl.has_vrm() else "VMC：25Hz 实时推送中（默认火柴人）"
	_rebuild_expression_sliders()


func _rebuild_expression_sliders() -> void:
	if _expr_sliders_box == null:
		return
	for ch in _expr_sliders_box.get_children():
		ch.queue_free()
	_expr_sliders.clear()

	if world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null or not world_ctrl.local_player.avatar_ctrl.has_vrm():
		_expr_sliders_box.add_child(_mk_lbl("请先导入 VRM 模型以显示表情组"))
		return

	var ctrl := world_ctrl.local_player.avatar_ctrl
	var exprs := ctrl.get_available_expressions()
	if exprs.is_empty():
		_expr_sliders_box.add_child(_mk_lbl("该 VRM 模型未定义可用表情组"))
		return
	for ename in exprs:
		var row := HBoxContainer.new()
		_expr_sliders_box.add_child(row)
		var nl := Label.new()
		nl.text = ename
		nl.custom_minimum_size = Vector2(90, 0)
		row.add_child(nl)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.02
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var vl := Label.new()
		vl.text = "0.00"
		vl.custom_minimum_size = Vector2(36, 0)
		var cap_name: String = ename
		sl.value_changed.connect(func(val: float) -> void:
			vl.text = "%.2f" % val
			if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
				world_ctrl.local_player.avatar_ctrl.set_manual_expression(cap_name, val)
		)
		row.add_child(sl)
		row.add_child(vl)
		_expr_sliders[ename] = sl


func _on_local_voice_activity(rms: float, transmitting: bool) -> void:
	if not is_inside_tree():
		return
	var pct := clampf(rms * 5.0, 0.0, 1.0) * 100.0
	if _mic_meter_bar != null:
		_mic_meter_bar.value = pct
	if _expr_panel != null and _expr_panel.visible and world_ctrl != null and world_ctrl.voice_engine != null:
		var ve := world_ctrl.voice_engine
		_dbg_mic_state_lbl.text = "推送中" if transmitting else ("静音" if ve.muted else ("监听中" if ve.mic_active else "未开麦"))
		_dbg_rms_lbl.text = "%.4f" % ve.last_raw_rms
		_dbg_hangover_lbl.text = str(ve.get_vad_hangover_remaining())


func _process(_delta: float) -> void:
	if not visible or not is_inside_tree() or world_ctrl == null or world_ctrl.local_player == null:
		return
	var ctrl := world_ctrl.local_player.avatar_ctrl
	if ctrl == null:
		return

	if _esc_active:
		var vp := ctrl.get_vrma_player()
		_vrma_controls_box.visible = vp.has_clip()
		if vp.has_clip():
			_vrma_play_btn.text = "暂停动画" if vp.is_playing() else "继续动画"
			if not _scrubbing_vrma:
				_vrma_scrub_slider.max_value = vp.get_duration()
				_vrma_scrub_slider.value = vp.get_time()
			_vrma_time_lbl.text = "%.1f/%.1fs" % [vp.get_time(), vp.get_duration()]

	if _expr_panel.visible:
		var lip := ctrl.get_lip_debug_state()
		_dbg_lip_target_lbl.text = "%.2f / " % float(lip["target_lip"])
		_dbg_lip_curr_lbl.text = "%.2f" % float(lip["current_lip"])
		_dbg_lip_bar.value = clampf(float(lip["current_lip"]), 0.0, 1.0) * 100.0


func _is_text_input_focused() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


func _input(event: InputEvent) -> void:
	if not visible or not is_inside_tree():
		return
	if event is InputEventKey:
		var k_esc := event as InputEventKey
		if k_esc.pressed and not k_esc.echo and k_esc.keycode == KEY_ESCAPE:
			if _video_settings_panel != null and _video_settings_panel.visible:
				_video_settings_panel.close_panel()
				get_viewport().set_input_as_handled()
				return
	if _has_modal_open():
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		var text_focused := _is_text_input_focused()
		if k.keycode == KEY_TAB and not text_focused:
			if k.pressed and not k.echo:
				_tab_panel.visible = true
				_refresh_players_and_seats()
				get_viewport().set_input_as_handled()
			elif not k.pressed:
				_tab_panel.visible = false
				get_viewport().set_input_as_handled()
			return

		if not k.pressed or k.echo:
			return
		if k.keycode == KEY_ESCAPE:
			if _chat_input != null and _chat_input.has_focus():
				_chat_input.release_focus()
				_emit_blocking()
				get_viewport().set_input_as_handled()
			elif not text_focused:
				_set_esc_menu(not _esc_active)
				get_viewport().set_input_as_handled()
		elif k.keycode == KEY_T and not text_focused and not _esc_active:
			if world_ctrl != null and world_ctrl.local_player != null:
				world_ctrl.local_player.release_mouse()
			_chat_input.grab_focus()
			_emit_blocking()
			get_viewport().set_input_as_handled()


func _set_esc_menu(open_menu: bool) -> void:
	_esc_active = open_menu
	_esc_top_center.visible = open_menu
	_esc_right_scroll.visible = open_menu
	_esc_bottom_right.visible = open_menu
	_hint_panel.visible = not open_menu
	var state := get_node_or_null("/root/AppState")
	var bot_on := state != null and bool(state.bot_active)
	if _esc_top_center != null:
		_esc_top_center.offset_top = 60 if bot_on else 14
	if _asr_panel != null:
		_asr_panel.visible = bot_on and not open_menu
	if open_menu:
		if world_ctrl != null and world_ctrl.local_player != null:
			world_ctrl.local_player.release_mouse()
		_refresh_all()
	else:
		if _video_settings_panel != null and _video_settings_panel.visible:
			_video_settings_panel.close_panel()
		var vp := get_viewport()
		if vp != null:
			var f := vp.gui_get_focus_owner()
			if f != null:
				f.release_focus()
	_emit_blocking()


func sync_bot_vrma_ui() -> void:
	if world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null:
		return
	var vp := world_ctrl.local_player.avatar_ctrl.get_vrma_player()
	if _vrma_controls_box != null:
		_vrma_controls_box.visible = vp.has_clip()
	if vp.has_clip() and _vrma_play_btn != null:
		_vrma_play_btn.text = "暂停动画" if vp.is_playing() else "继续动画"


func _on_bot_status_updated(st: Dictionary) -> void:
	if not is_inside_tree():
		return
	var active := bool(st.get("active", false))
	var takeover := bool(st.get("manualTakeover", false))
	var eff_addr := str(st.get("effectiveListenAddr", "127.0.0.1:25600"))
	var asr: Dictionary = st.get("asr", {}) if typeof(st.get("asr")) == TYPE_DICTIONARY else {}

	if _esc_top_center != null:
		_esc_top_center.offset_top = 60 if active else 14
	if _bot_bar != null:
		_bot_bar.visible = active
		if _bot_bar_dot != null:
			UiTheme.style_panel(_bot_bar_dot, UiTheme.COL_ORANGE if takeover else UiTheme.COL_GREEN, Color.TRANSPARENT, 5, 0, 0)
		if _bot_bar_lbl != null:
			_bot_bar_lbl.text = ("%s · %s" % ["人工接管中" if takeover else "AI 托管中", eff_addr])
		if _bot_takeover_btn != null:
			_bot_takeover_btn.text = "恢复 AI 托管" if takeover else "人工接管"

	if _asr_panel != null:
		_asr_panel.visible = active and not _esc_active
		if _asr_badge_lbl != null:
			if not bool(asr.get("enabled", false)):
				_asr_badge_lbl.text = "未启用"
			elif not str(asr.get("lastError", "")).is_empty():
				_asr_badge_lbl.text = "异常: " + str(asr.get("lastError", ""))
			elif bool(asr.get("running", false)):
				_asr_badge_lbl.text = "运行中 [流式] · %d 条" % int(asr.get("totalCount", 0))
			else:
				_asr_badge_lbl.text = "待机中"


func _on_bot_takeover_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or state == null:
		return
	if _bot_takeover_btn != null:
		_bot_takeover_btn.disabled = true
	await client.set_bot_takeover(not bool(state.bot_manual_takeover))
	if _bot_takeover_btn != null:
		_bot_takeover_btn.disabled = false


func _on_asr_clear_pressed() -> void:
	_asr_transcript_lines.clear()
	if _asr_log != null:
		_asr_log.clear()
	if _asr_partial_lbl != null:
		_asr_partial_lbl.text = ""
		_asr_partial_lbl.visible = false


func _on_asr_collapse_pressed() -> void:
	_asr_collapsed = not _asr_collapsed
	if _asr_body != null:
		_asr_body.visible = not _asr_collapsed
	if _asr_collapse_btn != null:
		_asr_collapse_btn.text = "展开" if _asr_collapsed else "收起"
	if _asr_panel != null:
		_asr_panel.offset_top = -54 if _asr_collapsed else -244


func _on_bot_asr_rms(ev: Dictionary) -> void:
	if not is_inside_tree() or _asr_rms_bar == null or _asr_rms_lbl == null:
		return
	var rms := float(ev.get("rms", 0.0))
	var thresh := float(ev.get("threshold", 0.020))
	var voiced := bool(ev.get("voiced", false))
	var who := str(ev.get("name", ""))
	_asr_rms_bar.value = clampf(rms * 650.0, 0.0, 100.0)
	_asr_rms_lbl.text = "%s%.3f / 阈值 %.3f" % [who + ": " if voiced and not who.is_empty() else "", rms, thresh]


func _on_bot_asr_partial(p: Dictionary) -> void:
	if not is_inside_tree() or _asr_partial_lbl == null:
		return
	var txt := str(p.get("text", "")).strip_edges()
	var who := str(p.get("name", "Player"))
	if txt.is_empty():
		_asr_partial_lbl.visible = false
	else:
		_asr_partial_lbl.text = "[识别中] %s: %s" % [who, txt]
		_asr_partial_lbl.visible = true


func _on_bot_asr_transcript(tr: Dictionary) -> void:
	if not is_inside_tree() or _asr_log == null:
		return
	if _asr_partial_lbl != null:
		_asr_partial_lbl.visible = false
	var who := str(tr.get("name", "Player"))
	var txt := str(tr.get("text", "")).strip_edges()
	if txt.is_empty():
		return
	_asr_transcript_lines.append("%s: %s" % [who, txt])
	if _asr_transcript_lines.size() > 50:
		_asr_transcript_lines.remove_at(0)
	_asr_log.text = "\n".join(_asr_transcript_lines)


func _refresh_all() -> void:
	if not is_inside_tree():
		return
	_refresh_top_stats()
	_refresh_players_and_seats()
	_refresh_seating_ui()
	_refresh_world_ui()
	var state := get_node_or_null("/root/AppState")
	if state != null:
		_on_rooms_updated(state.rooms)
		_esc_room_lbl.text = "#%d %s" % [int(state.room_id), str(state.room_name)]
	await _refresh_rooms()


func _refresh_top_stats() -> void:
	if not is_inside_tree() or _coords_lbl == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	_coords_lbl.text = "Pos: %.2f, %.2f, %.2f" % [_local_coords.x, _local_coords.y, _local_coords.z]
	_online_lbl.text = "在线 %d" % maxi(1, state.players.size())
	_rtt_lbl.text = "%d ms" % int(state.rtt_ms) if int(state.rtt_ms) >= 0 else "-- ms"


func _rebuild_seat_buttons(total_seats: int) -> void:
	if _seat_grid == null:
		return
	for ch in _seat_grid.get_children():
		_seat_grid.remove_child(ch)
		ch.queue_free()
	_seat_buttons.clear()
	for seat in range(1, total_seats + 1):
		var b := Button.new()
		b.text = "#%d" % seat
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 11)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var captured := seat
		b.pressed.connect(func() -> void: await _on_select_seat(captured))
		_seat_grid.add_child(b)
		_seat_buttons.append(b)


func _refresh_players_and_seats() -> void:
	if not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	_tab_players_list.clear()
	_members_list.clear()
	_members_pids.clear()

	var local_pid := int(state.local_player_id)
	var list: Array[Dictionary] = []
	var has_local := false
	for pid_var in state.players.keys():
		var pid := int(pid_var)
		var p: Dictionary = (state.players[pid_var] as Dictionary).duplicate(true)
		p["playerId"] = pid
		if pid == local_pid:
			has_local = true
		list.append(p)
	if local_pid > 0 and not has_local:
		list.append({
			"playerId": local_pid,
			"name": str(state.local_name),
			"seatIndex": int(state.local_seat_index),
			"isAdmin": bool(state.local_is_admin),
			"clientType": int(state.local_client_type),
		})

	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := int(a.get("seatIndex", 0))
		var sb := int(b.get("seatIndex", 0))
		if sa != sb:
			return sa < sb
		return int(a.get("playerId", 0)) < int(b.get("playerId", 0))
	)

	var p_count: int = list.size()
	_tab_sub_lbl.text = "%d / %d 人" % [p_count, int(state.room_max_players)]
	_members_count_lbl.text = "%d 人" % p_count

	for p in list:
		var pid := int(p.get("playerId", 0))
		var is_adm := bool(p.get("isAdmin", false))
		var role := "管理员" if is_adm else "成员"
		var ctype := int(p.get("clientType", 2))
		var t_lbl := "XR" if ctype == 1 else ("Bot" if ctype == 3 else ("AI" if ctype == 0 else "Desktop"))
		var seat := int(p.get("seatIndex", 0))
		var pname := str(p.get("name", "Player"))
		var me := " (我)" if pid == local_pid else ""
		var seat_txt := "#%d" % seat if seat > 0 else "-"
		_tab_players_list.add_item("%s  %s%s  |  ID:%d  |  %s  |  %s" % [seat_txt, pname, me, pid, t_lbl, role])
		_members_list.add_item("%s%s · %s · %s · %s" % [pname, me, seat_txt, t_lbl, "管理" if is_adm else "成员"])
		_members_pids.append(pid)

	_toggle_admin_btn.disabled = not bool(state.local_is_admin)
	_refresh_top_stats()
	_refresh_seating_ui()


func _refresh_seating_ui() -> void:
	if not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var layout_t := int(state.room_layout_type)
	var is_admin := bool(state.local_is_admin)
	_layout_round_btn.button_pressed = (layout_t == 0)
	_layout_side_btn.button_pressed = (layout_t == 1)
	UiTheme.style_seg_button(_layout_round_btn, layout_t == 0)
	UiTheme.style_seg_button(_layout_side_btn, layout_t == 1)
	_layout_round_btn.disabled = not is_admin
	_layout_side_btn.disabled = not is_admin
	if _seat_radius_row != null:
		_seat_radius_row.visible = (layout_t == 0)
	_radius_slider.editable = is_admin
	_radius_reset_btn.disabled = not is_admin
	_radius_slider.set_value_no_signal(float(state.room_round_radius))
	_radius_val_lbl.text = "%.2fm" % float(state.room_round_radius)

	var occ: Dictionary = {}
	var local_seat := int(state.local_seat_index)
	for pid_var in state.players.keys():
		var pid := int(pid_var)
		if pid == int(state.local_player_id):
			continue
		var s := int((state.players[pid_var] as Dictionary).get("seatIndex", 0))
		if s > 0:
			occ[s] = str((state.players[pid_var] as Dictionary).get("name", "#%d" % pid))

	var total_shown := clampi(maxi(int(state.room_max_players), local_seat), 1, 28)
	if _seat_buttons.size() != total_shown:
		_rebuild_seat_buttons(total_shown)

	for i in range(_seat_buttons.size()):
		var seat := i + 1
		var b := _seat_buttons[i]
		if seat == local_seat:
			b.text = "#%d(我)" % seat
			b.disabled = false
			b.tooltip_text = "当前座位 #%d" % seat
			UiTheme.style_seat_button(b, "mine")
		elif occ.has(seat):
			b.text = "#%d占" % seat
			b.disabled = true
			b.tooltip_text = "座位 #%d 已被「%s」占用" % [seat, str(occ[seat])]
			UiTheme.style_seat_button(b, "occupied")
		else:
			b.text = "#%d" % seat
			b.disabled = false
			b.tooltip_text = "点击移动到空座 #%d" % seat
			UiTheme.style_seat_button(b, "empty")


func _refresh_world_ui() -> void:
	if not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var wt := int(state.room_world_type)
	var is_admin := bool(state.local_is_admin)
	_world_default_btn.button_pressed = (wt == 0)
	_world_xr_btn.button_pressed = (wt == 1)
	_world_usd_btn.button_pressed = (wt == 2)
	UiTheme.style_seg_button(_world_default_btn, wt == 0)
	UiTheme.style_seg_button(_world_xr_btn, wt == 1)
	UiTheme.style_seg_button(_world_usd_btn, wt == 2)
	_world_default_btn.disabled = not is_admin
	_world_xr_btn.disabled = not is_admin
	_world_usd_btn.disabled = not is_admin
	if _sub_world_chk != null:
		_sub_world_chk.set_pressed_no_signal(bool(state.world_subscribed))
	if _xr_refresh_btn != null:
		_xr_refresh_btn.visible = (wt == 1)
		_xr_refresh_btn.disabled = not bool(state.session_connected)
	if wt == 1:
		var owner := str(state.room_world_owner_name)
		var have := int(state.xr_mesh_chunk_count)
		var exp := int(state.xr_mesh_expected_count)
		var suffix := ""
		if not bool(state.world_subscribed):
			suffix = " · 已暂停订阅"
		elif exp > 0:
			suffix = " · 网格 %d/%d 块" % [have, exp]
		elif have > 0:
			suffix = " · 网格 %d 块" % have
		else:
			suffix = " · 等待网格同步..."
		_world_status_lbl.text = "XR 实景扫描" + ("（接管者: %s）" % owner if not owner.is_empty() else "") + suffix
	elif wt == 2:
		_world_status_lbl.text = "USD 场景（预留）"
	else:
		_world_status_lbl.text = "默认虚拟场景"


func _on_rooms_updated(rooms_arr: Array) -> void:
	if not is_inside_tree():
		return
	_rooms_cache = rooms_arr.duplicate(true)
	_room_select.clear()
	var state := get_node_or_null("/root/AppState")
	var cur_rid := int(state.room_id) if state != null else 0
	var sel_idx := 0
	for i in range(_rooms_cache.size()):
		if typeof(_rooms_cache[i]) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = _rooms_cache[i]
		var rid := int(r.get("roomId", 0))
		_room_select.add_item("#%d %s (%d人)" % [rid, str(r.get("name", "")), int(r.get("playerCount", 0))], rid)
		if rid == cur_rid:
			sel_idx = _room_select.item_count - 1
	if _room_select.item_count > 0:
		_room_select.select(sel_idx)


func _refresh_mic_devices() -> void:
	if _mic_device_opt == null or world_ctrl == null or world_ctrl.voice_engine == null:
		return
	_mic_device_opt.clear()
	var devs := world_ctrl.voice_engine.get_input_devices()
	if devs.is_empty():
		_mic_device_opt.add_item("系统默认麦克风")
		return
	for d in devs:
		_mic_device_opt.add_item(str(d))


# --- Actions ---

func _on_chat_submitted(text: String) -> void:
	_chat_input.text = ""
	_chat_input.release_focus()
	_emit_blocking()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and not text.strip_edges().is_empty():
		await client.send_chat(text)


func _on_disconnect_pressed() -> void:
	_set_esc_menu(false)
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.disconnect_from_server()


func set_video_settings(settings: Dictionary) -> void:
	var norm := VideoSettings.normalize_settings(settings)
	if norm == _video_settings:
		if _video_settings_panel != null and _video_settings_panel.visible:
			_video_settings_panel.refresh_resolution_readout(_get_viewport_pixel_size())
		return
	_video_settings = norm
	if _video_settings_panel != null and _video_settings_panel.visible:
		_video_settings_panel.open_panel(_video_settings, _get_screen_pixel_size(), _get_viewport_pixel_size())


func _get_screen_pixel_size() -> Vector2i:
	if DisplayServer.get_name() == "headless":
		var vp_s := _get_viewport_pixel_size()
		return vp_s if vp_s.x > 0 and vp_s.y > 0 else Vector2i(1920, 1080)
	var screen_id := DisplayServer.window_get_current_screen()
	var s := DisplayServer.screen_get_size(screen_id)
	return s if s.x > 0 and s.y > 0 else Vector2i(1920, 1080)


func _get_viewport_pixel_size() -> Vector2i:
	var vp := get_viewport()
	if vp != null and vp.size.x > 0 and vp.size.y > 0:
		return vp.size
	return Vector2i(1280, 800)


func _on_video_settings_pressed() -> void:
	if _video_settings_panel == null:
		return
	_video_settings_panel.open_panel(_video_settings, _get_screen_pixel_size(), _get_viewport_pixel_size())
	_emit_blocking()


func _on_video_settings_changed(settings: Dictionary) -> void:
	_video_settings = VideoSettings.normalize_settings(settings)
	video_settings_changed.emit(_video_settings.duplicate(true))
	if _video_settings_panel != null and _video_settings_panel.visible:
		_video_settings_panel.call_deferred("refresh_resolution_readout", _get_viewport_pixel_size())


func _refresh_rooms() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.fetch_rooms()


func _on_room_selected(idx: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or idx < 0:
		return
	var rid := _room_select.get_item_id(idx)
	if state != null and rid != int(state.room_id):
		await client.switch_room(rid)


func _on_create_room_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var rname := _room_create_name.text.strip_edges()
	if client != null and not rname.is_empty():
		await client.create_room(rname, _room_create_layout.get_selected_id(), float(_room_create_radius.value))
		await _refresh_rooms()
	_emit_blocking()


func _on_select_seat(seat_idx: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.select_seat(seat_idx)


func _apply_layout(layout_t: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.update_room_layout(layout_t, _radius_slider.value)


func _apply_radius(rad: float) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client != null and state != null:
		await client.update_room_layout(int(state.room_layout_type), rad)


func _send_world(action: String, wt: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.update_room_world(action, wt, "")


func _on_toggle_selected_member_admin() -> void:
	var sel := _members_list.get_selected_items()
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if sel.is_empty() or state == null or client == null:
		return
	var pid := _members_pids[sel[0]]
	if pid == int(state.local_player_id) or not state.players.has(pid):
		return
	var p: Dictionary = state.players[pid]
	await client.update_player_role(pid, str(p.get("uuid", "")), not bool(p.get("isAdmin", false)))


func _on_local_vrm_file_selected(file_path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(file_path)
	if not bytes.is_empty() and world_ctrl != null:
		var fname := file_path.get_file()
		world_ctrl.load_local_vrm_bytes(bytes, fname)
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			await client.upload_avatar(bytes, fname)
	_emit_blocking()


func _on_vrma_file_selected(file_path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(file_path)
	if not bytes.is_empty() and world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var res := world_ctrl.local_player.avatar_ctrl.load_vrma_bytes(bytes, file_path.get_file())
		if bool(res.get("ok", false)):
			var vp := world_ctrl.local_player.avatar_ctrl.get_vrma_player()
			vp.set_loop(_vrma_loop_chk.button_pressed)
			vp.set_speed(float(_vrma_speed_slider.value))
	_emit_blocking()


func _on_vrma_play_pause() -> void:
	if world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null:
		return
	var vp := world_ctrl.local_player.avatar_ctrl.get_vrma_player()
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


func _on_toggle_mic_active() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null:
		return
	var ve := world_ctrl.voice_engine
	if ve.mic_active:
		ve.stop_mic()
		_mic_toggle_btn.text = "开启麦克风"
		_mic_mute_btn.disabled = true
		_mic_mute_btn.text = "静音"
		_voice_status_lbl.text = "语音：未开启（3D 空间接收已就绪）"
	else:
		ve.start_mic()
		ve.set_muted(false)
		_mic_toggle_btn.text = "关闭麦克风"
		_mic_mute_btn.disabled = false
		_mic_mute_btn.text = "静音"
		_voice_status_lbl.text = "语音：已开启"


func _on_toggle_mic_mute() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null or not world_ctrl.voice_engine.mic_active:
		return
	var ve := world_ctrl.voice_engine
	ve.set_muted(not ve.muted)
	_mic_mute_btn.text = "取消静音" if ve.muted else "静音"
	_voice_status_lbl.text = "语音：已静音" if ve.muted else "语音：已开启"
