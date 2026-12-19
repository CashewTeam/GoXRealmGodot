class_name InWorldQuickPanel
extends Control

const UiTheme = preload("res://src/ui/UiTheme.gd")
const AppStateScript = preload("res://src/autoload/AppState.gd")

signal visibility_toggled(is_open: bool)
signal open_main_menu_requested(tab_id: String)
signal open_dm_requested(peer_uuid: String, peer_name: String, server_id: String)
signal toggle_browser_requested()

var world_ctrl: Node = null

var _deck_root: VBoxContainer = null
var _plate: PanelContainer = null
var _tabbar_panel: PanelContainer = null
var _tab_buttons: Dictionary = {}
var _tabs_map: Dictionary = {}
var _current_tab: String = "world"

# Top quick bar & chat bar
var _room_title_lbl: Label = null
var _room_meta_lbl: Label = null
var _private_code_bar: PanelContainer = null
var _private_code_lbl: Label = null
var _copy_code_btn: Button = null
var _quick_mic_btn: Button = null
var _quick_cam_btn: Button = null
var _quick_browser_btn: Button = null
var _browser_open: bool = false
var _chat_bar: PanelContainer = null
var _chat_input: LineEdit = null
var _chat_send_btn: Button = null

# Tab 3: Seating & in-room players
var _seat_hdr_lbl: Label = null
var _seat_grid: GridContainer = null
var _seat_buttons: Array[Button] = []
var _layout_admin_hint: Label = null
var _layout_round_btn: Button = null
var _layout_side_btn: Button = null
var _radius_box: HBoxContainer = null
var _radius_val_lbl: Label = null
var _radius_slider: HSlider = null
var _players_hdr_lbl: Label = null
var _players_box: VBoxContainer = null

# Tab 1: World & XR view
var _world_default_btn: Button = null
var _world_xr_btn: Button = null
var _world_usd_btn: Button = null
var _world_sub_chk: CheckBox = null
var _xr_labels_chk: CheckBox = null
var _xr_wire_chk: CheckBox = null
var _xr_stats_lbl: Label = null

# Tab 4: Animation & expressions
var _posture_stand_btn: Button = null
var _posture_crouch_btn: Button = null
var _posture_prone_btn: Button = null
var _cam_third_btn: Button = null
var _cam_first_btn: Button = null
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
var _vrma_fd: FileDialog = null

# Tab 2: Voice & per-peer mute
var _voice_badge_lbl: Label = null
var _voice_level_lbl: Label = null
var _voice_meter: ProgressBar = null
var _mic_toggle_btn: Button = null
var _mic_mute_btn: Button = null
var _voice_vad_btn: Button = null
var _voice_ptt_btn: Button = null
var _vad_row: HBoxContainer = null
var _vad_val_lbl: Label = null
var _out_mute_chk: CheckBox = null
var _loopback_chk: CheckBox = null
var _voice_peers_hdr_lbl: Label = null
var _voice_peers_box: VBoxContainer = null

var _mic_transmitting: bool = false
var _speaking_peers: Dictionary = {} # int player_id -> bool


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	_build_dialogs()
	_bind_signals()
	select_tab("world")
	resized.connect(_apply_responsive_layout)
	call_deferred("_apply_responsive_layout")
	call_deferred("refresh")


func bind_world(wc: Node) -> void:
	world_ctrl = wc
	if world_ctrl == null:
		return
	if world_ctrl.local_player != null:
		var lp: Node = world_ctrl.local_player
		if lp.has_signal("posture_changed") and not lp.posture_changed.is_connected(_on_posture_changed):
			lp.posture_changed.connect(_on_posture_changed)
		if not lp.camera_mode_toggled.is_connected(_on_camera_mode_toggled):
			lp.camera_mode_toggled.connect(_on_camera_mode_toggled)
		if lp.avatar_ctrl != null and not lp.avatar_ctrl.avatar_changed.is_connected(_on_local_avatar_changed):
			lp.avatar_ctrl.avatar_changed.connect(_on_local_avatar_changed)
	if world_ctrl.voice_engine != null:
		var ve: Node = world_ctrl.voice_engine
		if ve.has_signal("mic_state_changed") and not ve.mic_state_changed.is_connected(_on_voice_state_changed):
			ve.mic_state_changed.connect(_on_voice_state_changed)
		if not ve.local_activity.is_connected(_on_local_voice_activity):
			ve.local_activity.connect(_on_local_voice_activity)
		if not ve.remote_activity.is_connected(_on_remote_voice_activity):
			ve.remote_activity.connect(_on_remote_voice_activity)
		if ve.has_signal("peer_mute_changed") and not ve.peer_mute_changed.is_connected(_on_peer_mute_changed):
			ve.peer_mute_changed.connect(_on_peer_mute_changed)
	refresh()


func is_panel_open() -> bool:
	return visible


func has_open_modal() -> bool:
	return _vrma_fd != null and _vrma_fd.visible


func is_text_input_focused() -> bool:
	return _chat_bar != null and _chat_bar.visible and _chat_input != null and _chat_input.has_focus()


func _sync_chat_bar_visibility() -> void:
	if _chat_bar == null:
		return
	var state := get_node_or_null("/root/AppState")
	var is_xr := state != null and state.has_method("is_xr_client_mode") and bool(state.is_xr_client_mode())
	_chat_bar.visible = is_xr
	if not is_xr and _chat_input != null and _chat_input.has_focus():
		_chat_input.release_focus()


func open_panel(tab_id: String = "") -> void:
	if not is_inside_tree():
		return
	if not tab_id.is_empty() and _tabs_map.has(tab_id):
		select_tab(tab_id)
	visible = true
	_sync_chat_bar_visibility()
	_apply_responsive_layout()
	refresh()
	visibility_toggled.emit(true)


func close_panel() -> void:
	if not visible:
		return
	if _chat_input != null and _chat_input.has_focus():
		_chat_input.release_focus()
	visible = false
	visibility_toggled.emit(false)


func toggle_panel() -> void:
	if visible:
		close_panel()
	else:
		open_panel("")


func select_tab(tab_id: String) -> void:
	if not is_inside_tree() or not _tabs_map.has(tab_id):
		return
	_current_tab = tab_id
	for k in _tab_buttons.keys():
		UiTheme.style_watch_tab_button(_tab_buttons[k], str(k) == tab_id)
	for k in _tabs_map.keys():
		(_tabs_map[k] as Control).visible = (str(k) == tab_id)
	refresh()


func refresh() -> void:
	if not is_inside_tree() or _room_title_lbl == null:
		return
	_sync_chat_bar_visibility()
	_render_topbar()
	_render_world_tab()
	_render_voice_tab()
	_render_animation_tab()


func _process(_delta: float) -> void:
	if not visible or not is_inside_tree():
		return
	if _current_tab == "animation" and world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var vp: Variant = world_ctrl.local_player.avatar_ctrl.get_vrma_player()
		var has_clip: bool = vp != null and vp.has_clip()
		if _vrma_controls_box != null:
			_vrma_controls_box.visible = has_clip
		if has_clip:
			_vrma_play_btn.text = "暂停动画" if vp.is_playing() else "继续动画"
			_vrma_scrub_slider.max_value = maxf(0.01, vp.get_duration())
			if not _scrubbing_vrma:
				_vrma_scrub_slider.set_value_no_signal(vp.get_time())
			_vrma_time_lbl.text = "%.1f/%.1fs" % [vp.get_time(), vp.get_duration()]


func _notification(what: int) -> void:
	if what == NOTIFICATION_PARENTED or what == NOTIFICATION_VISIBILITY_CHANGED:
		call_deferred("_apply_responsive_layout")


func _apply_responsive_layout() -> void:
	if _deck_root == null:
		return
	var in_subviewport := is_inside_tree() and (get_viewport() is SubViewport)
	var w := size.x if size.x > 0.0 else 1280.0
	var h := size.y if size.y > 0.0 else 800.0
	if in_subviewport or w <= 640.0:
		_deck_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		return
	var compact := w < 1120.0
	var panel_w := 420.0 if compact else 468.0
	var right_pad := 12.0 if compact else 18.0
	var max_h := minf(680.0, maxf(440.0, h - 28.0))
	var top_pad := maxf(14.0, (h - max_h) * 0.5)
	_deck_root.anchor_left = 1.0
	_deck_root.anchor_right = 1.0
	_deck_root.anchor_top = 0.0
	_deck_root.anchor_bottom = 0.0
	_deck_root.offset_left = -(panel_w + right_pad)
	_deck_root.offset_right = -right_pad
	_deck_root.offset_top = top_pad
	_deck_root.offset_bottom = top_pad + max_h


func _build_ui() -> void:
	_deck_root = VBoxContainer.new()
	_deck_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_deck_root.add_theme_constant_override("separation", 8)
	add_child(_deck_root)

	# 1. Floating Glass Deck Plate
	_plate = PanelContainer.new()
	_plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plate.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(_plate, UiTheme.COL_WATCH_PANEL, Color(1.0, 1.0, 1.0, 0.18), 20, 12, 10)
	_deck_root.add_child(_plate)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	_plate.add_child(pv)

	# A. Top Quick Status Bar
	var top_bar := PanelContainer.new()
	UiTheme.style_panel(top_bar, Color(0.0, 0.0, 0.0, 0.28), Color(1.0, 1.0, 1.0, 0.14), 12, 10, 7)
	pv.add_child(top_bar)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 6)
	top_bar.add_child(th)

	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.add_theme_constant_override("separation", 1)
	th.add_child(info_col)

	_room_title_lbl = Label.new()
	_room_title_lbl.text = "Public Lobby · 1人"
	_room_title_lbl.add_theme_font_size_override("font_size", 12)
	_room_title_lbl.add_theme_color_override("font_color", Color("#9bf3ff"))
	_room_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_col.add_child(_room_title_lbl)

	_room_meta_lbl = Label.new()
	_room_meta_lbl.text = "房#0 · 座位#0 · --ms"
	_room_meta_lbl.add_theme_font_size_override("font_size", 10)
	_room_meta_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_room_meta_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_col.add_child(_room_meta_lbl)

	_quick_mic_btn = Button.new()
	_quick_mic_btn.text = "已闭麦"
	_quick_mic_btn.add_theme_font_size_override("font_size", 10)
	_quick_mic_btn.pressed.connect(_on_toggle_mic)
	th.add_child(_quick_mic_btn)

	_quick_cam_btn = Button.new()
	_quick_cam_btn.text = "3P"
	_quick_cam_btn.add_theme_font_size_override("font_size", 10)
	_quick_cam_btn.pressed.connect(_on_toggle_camera_perspective)
	th.add_child(_quick_cam_btn)

	_quick_browser_btn = Button.new()
	_quick_browser_btn.text = "浏览器"
	_quick_browser_btn.tooltip_text = "打开/关闭房间共享浏览器"
	_quick_browser_btn.add_theme_font_size_override("font_size", 10)
	UiTheme.style_watch_chip(_quick_browser_btn, Color.WHITE, false)
	_quick_browser_btn.pressed.connect(func() -> void: toggle_browser_requested.emit())
	th.add_child(_quick_browser_btn)

	var menu_btn := Button.new()
	menu_btn.text = "主菜单"
	menu_btn.add_theme_font_size_override("font_size", 10)
	UiTheme.style_watch_chip(menu_btn, UiTheme.COL_WATCH_CYAN, false)
	menu_btn.pressed.connect(func() -> void: open_main_menu_requested.emit(""))
	th.add_child(menu_btn)

	var leave_btn := Button.new()
	leave_btn.text = "离开"
	leave_btn.add_theme_font_size_override("font_size", 10)
	UiTheme.style_watch_chip(leave_btn, UiTheme.COL_WATCH_RED, false)
	leave_btn.pressed.connect(_on_leave_room_pressed)
	th.add_child(leave_btn)

	# A2. Private Room Invite Code Bar (visible only inside private rooms)
	_private_code_bar = PanelContainer.new()
	_private_code_bar.visible = false
	UiTheme.style_panel(_private_code_bar, Color(0.98, 0.75, 0.14, 0.16), Color(0.98, 0.75, 0.14, 0.45), 10, 10, 5)
	pv.add_child(_private_code_bar)
	var pch := HBoxContainer.new()
	pch.add_theme_constant_override("separation", 8)
	_private_code_bar.add_child(pch)
	_private_code_lbl = Label.new()
	_private_code_lbl.text = "🔒 私密联机码：------"
	_private_code_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_private_code_lbl.add_theme_font_size_override("font_size", 11)
	_private_code_lbl.add_theme_color_override("font_color", Color("#fde68a"))
	pch.add_child(_private_code_lbl)
	_copy_code_btn = Button.new()
	_copy_code_btn.text = "复制联机码"
	_copy_code_btn.add_theme_font_size_override("font_size", 10)
	UiTheme.style_watch_chip(_copy_code_btn, UiTheme.COL_WATCH_AMBER, true)
	_copy_code_btn.pressed.connect(_on_copy_private_code_pressed)
	pch.add_child(_copy_code_btn)

	# B. Top Room Chat Input Bar (XR mode only; hidden in Desktop mode)
	_chat_bar = PanelContainer.new()
	UiTheme.style_panel(_chat_bar, Color(0.0, 0.0, 0.0, 0.28), Color(1.0, 1.0, 1.0, 0.14), 12, 10, 5)
	pv.add_child(_chat_bar)
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 6)
	_chat_bar.add_child(ch)

	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "输入房内消息，Enter 发送..."
	_chat_input.max_length = 500
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.text_submitted.connect(func(_t: String) -> void: await _on_send_room_chat())
	ch.add_child(_chat_input)

	_chat_send_btn = Button.new()
	_chat_send_btn.text = "发送"
	_chat_send_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_watch_chip(_chat_send_btn, UiTheme.COL_WATCH_CYAN, true)
	_chat_send_btn.pressed.connect(_on_send_room_chat)
	ch.add_child(_chat_send_btn)
	_sync_chat_bar_visibility()

	# C. Scrollable Tab Content Area
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pv.add_child(scroll)

	var content_root := VBoxContainer.new()
	content_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_root.add_theme_constant_override("separation", 0)
	scroll.add_child(content_root)

	_build_world_tab(content_root)
	_build_voice_tab(content_root)
	_build_animation_tab(content_root)

	# 2. Bottom Floating Capsule TabBar
	_tabbar_panel = PanelContainer.new()
	_tabbar_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiTheme.style_panel(_tabbar_panel, UiTheme.COL_WATCH_BAR, Color(1.0, 1.0, 1.0, 0.22), 18, 8, 6)
	_deck_root.add_child(_tabbar_panel)

	var tb_row := HBoxContainer.new()
	tb_row.add_theme_constant_override("separation", 8)
	_tabbar_panel.add_child(tb_row)

	for tdef in [["world", "世界"], ["voice", "语音"], ["animation", "动画"]]:
		var tid := str(tdef[0])
		var btn := Button.new()
		btn.text = str(tdef[1])
		btn.custom_minimum_size = Vector2(114, 34)
		btn.add_theme_font_size_override("font_size", 12)
		var cap_tid := tid
		btn.pressed.connect(func() -> void: select_tab(cap_tid))
		tb_row.add_child(btn)
		_tab_buttons[tid] = btn


func _new_section_card(parent: VBoxContainer) -> VBoxContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_watch_section(card)
	parent.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	card.add_child(v)
	return v


func _build_world_tab(parent: VBoxContainer) -> void:
	var tab := VBoxContainer.new()
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.add_theme_constant_override("separation", 8)
	parent.add_child(tab)
	_tabs_map["world"] = tab

	# World & XR View Card
	var w_v := _new_section_card(tab)
	var w_hdr := HBoxContainer.new()
	w_v.add_child(w_hdr)
	var wt_lbl := Label.new()
	wt_lbl.text = "房内世界与 XR 视图"
	wt_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wt_lbl.add_theme_font_size_override("font_size", 12)
	w_hdr.add_child(wt_lbl)
	_xr_stats_lbl = Label.new()
	_xr_stats_lbl.text = ""
	_xr_stats_lbl.add_theme_font_size_override("font_size", 10)
	_xr_stats_lbl.add_theme_color_override("font_color", UiTheme.COL_WATCH_CYAN)
	w_hdr.add_child(_xr_stats_lbl)

	var wt_row := HBoxContainer.new()
	wt_row.add_theme_constant_override("separation", 6)
	w_v.add_child(wt_row)
	_world_default_btn = Button.new()
	_world_default_btn.text = "默认世界"
	_world_default_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_default_btn.add_theme_font_size_override("font_size", 11)
	_world_default_btn.pressed.connect(func() -> void: await _apply_world_type(0))
	wt_row.add_child(_world_default_btn)
	_world_xr_btn = Button.new()
	_world_xr_btn.text = "XR 扫描"
	_world_xr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_xr_btn.add_theme_font_size_override("font_size", 11)
	_world_xr_btn.pressed.connect(func() -> void: await _apply_world_type(1))
	wt_row.add_child(_world_xr_btn)
	_world_usd_btn = Button.new()
	_world_usd_btn.text = "USD 世界"
	_world_usd_btn.disabled = true
	_world_usd_btn.tooltip_text = "USD 世界仅可在独立服务端配置，不允许在房内切换"
	_world_usd_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_world_usd_btn.add_theme_font_size_override("font_size", 11)
	wt_row.add_child(_world_usd_btn)

	var xr_toggles := HFlowContainer.new()
	xr_toggles.add_theme_constant_override("h_separation", 12)
	xr_toggles.add_theme_constant_override("v_separation", 4)
	w_v.add_child(xr_toggles)
	_world_sub_chk = CheckBox.new()
	_world_sub_chk.text = "订阅世界更新"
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
	xr_toggles.add_child(_world_sub_chk)

	_xr_labels_chk = CheckBox.new()
	_xr_labels_chk.text = "语义标签"
	_xr_labels_chk.button_pressed = true
	_xr_labels_chk.add_theme_font_size_override("font_size", 11)
	_xr_labels_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.set_labels_visible(on)
	)
	xr_toggles.add_child(_xr_labels_chk)

	_xr_wire_chk = CheckBox.new()
	_xr_wire_chk.text = "网格线框"
	_xr_wire_chk.add_theme_font_size_override("font_size", 11)
	_xr_wire_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.set_wireframe_enabled(on)
	)
	xr_toggles.add_child(_xr_wire_chk)

	# Seating Card
	var seat_v := _new_section_card(tab)
	var seat_h := HBoxContainer.new()
	seat_h.add_theme_constant_override("separation", 6)
	seat_v.add_child(seat_h)
	_seat_hdr_lbl = Label.new()
	_seat_hdr_lbl.text = "座位选择 (当前 #0 / 7)"
	_seat_hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seat_hdr_lbl.add_theme_font_size_override("font_size", 12)
	seat_h.add_child(_seat_hdr_lbl)

	var reset_seat_btn := Button.new()
	reset_seat_btn.text = "复位座位 (R)"
	reset_seat_btn.add_theme_font_size_override("font_size", 10)
	UiTheme.style_watch_chip(reset_seat_btn, UiTheme.COL_WATCH_CYAN, false)
	reset_seat_btn.pressed.connect(func() -> void:
		if world_ctrl != null and world_ctrl.has_method("reset_local_to_assigned_seat"):
			world_ctrl.reset_local_to_assigned_seat()
	)
	seat_h.add_child(reset_seat_btn)

	_seat_grid = GridContainer.new()
	_seat_grid.columns = 4
	_seat_grid.add_theme_constant_override("h_separation", 6)
	_seat_grid.add_theme_constant_override("v_separation", 6)
	seat_v.add_child(_seat_grid)

	# Room Layout Card
	var lay_v := _new_section_card(tab)
	var lay_h := HBoxContainer.new()
	lay_v.add_child(lay_h)
	var lay_title := Label.new()
	lay_title.text = "房间座位布局"
	lay_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lay_title.add_theme_font_size_override("font_size", 12)
	lay_h.add_child(lay_title)
	_layout_admin_hint = Label.new()
	_layout_admin_hint.text = "仅管理员可调整"
	_layout_admin_hint.add_theme_font_size_override("font_size", 10)
	_layout_admin_hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	lay_h.add_child(_layout_admin_hint)

	var lay_btns := HBoxContainer.new()
	lay_btns.add_theme_constant_override("separation", 6)
	lay_v.add_child(lay_btns)
	_layout_round_btn = Button.new()
	_layout_round_btn.text = "环形围坐"
	_layout_round_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout_round_btn.add_theme_font_size_override("font_size", 11)
	_layout_round_btn.pressed.connect(func() -> void: await _apply_room_layout(0))
	lay_btns.add_child(_layout_round_btn)
	_layout_side_btn = Button.new()
	_layout_side_btn.text = "并排同向"
	_layout_side_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout_side_btn.add_theme_font_size_override("font_size", 11)
	_layout_side_btn.pressed.connect(func() -> void: await _apply_room_layout(1))
	lay_btns.add_child(_layout_side_btn)

	_radius_box = HBoxContainer.new()
	_radius_box.add_theme_constant_override("separation", 6)
	lay_v.add_child(_radius_box)
	_radius_val_lbl = Label.new()
	_radius_val_lbl.text = "半径 1.13m"
	_radius_val_lbl.custom_minimum_size = Vector2(76, 0)
	_radius_val_lbl.add_theme_font_size_override("font_size", 11)
	_radius_box.add_child(_radius_val_lbl)

	_radius_slider = HSlider.new()
	_radius_slider.min_value = 0.6
	_radius_slider.max_value = 3.0
	_radius_slider.step = 0.05
	_radius_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_radius_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_radius_slider.value_changed.connect(func(v: float) -> void:
		if _radius_val_lbl != null:
			_radius_val_lbl.text = "半径 %.2fm" % v
	)
	_radius_slider.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			await _apply_room_radius(_radius_slider.value)
	)
	_radius_box.add_child(_radius_slider)

	var rad_minus := Button.new()
	rad_minus.text = "-0.15"
	rad_minus.add_theme_font_size_override("font_size", 10)
	UiTheme.style_watch_chip(rad_minus, Color.WHITE, false)
	rad_minus.pressed.connect(func() -> void:
		await _apply_room_radius(clampf(_radius_slider.value - 0.15, 0.6, 3.0))
	)
	_radius_box.add_child(rad_minus)

	var rad_def := Button.new()
	rad_def.text = "默认"
	rad_def.add_theme_font_size_override("font_size", 10)
	UiTheme.style_watch_chip(rad_def, UiTheme.COL_WATCH_GREEN, false)
	rad_def.pressed.connect(func() -> void:
		await _apply_room_radius(1.125)
	)
	_radius_box.add_child(rad_def)

	var rad_plus := Button.new()
	rad_plus.text = "+0.15"
	rad_plus.add_theme_font_size_override("font_size", 10)
	UiTheme.style_watch_chip(rad_plus, Color.WHITE, false)
	rad_plus.pressed.connect(func() -> void:
		await _apply_room_radius(clampf(_radius_slider.value + 0.15, 0.6, 3.0))
	)
	_radius_box.add_child(rad_plus)

	# In-Room Members, Social & Admin Card
	var pl_v := _new_section_card(tab)
	_players_hdr_lbl = Label.new()
	_players_hdr_lbl.text = "成员权限与列表 (1)"
	_players_hdr_lbl.add_theme_font_size_override("font_size", 12)
	pl_v.add_child(_players_hdr_lbl)

	_players_box = VBoxContainer.new()
	_players_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_players_box.add_theme_constant_override("separation", 6)
	pl_v.add_child(_players_box)


func _build_animation_tab(parent: VBoxContainer) -> void:
	var tab := VBoxContainer.new()
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.add_theme_constant_override("separation", 8)
	tab.visible = false
	parent.add_child(tab)
	_tabs_map["animation"] = tab

	# Posture & Perspective Card
	var pos_v := _new_section_card(tab)
	var pos_lbl := Label.new()
	pos_lbl.text = "角色姿态与视角"
	pos_lbl.add_theme_font_size_override("font_size", 12)
	pos_v.add_child(pos_lbl)

	var pos_row := HBoxContainer.new()
	pos_row.add_theme_constant_override("separation", 6)
	pos_v.add_child(pos_row)
	_posture_stand_btn = Button.new()
	_posture_stand_btn.text = "站立"
	_posture_stand_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_posture_stand_btn.add_theme_font_size_override("font_size", 11)
	_posture_stand_btn.pressed.connect(func() -> void: _set_local_posture("stand"))
	pos_row.add_child(_posture_stand_btn)
	_posture_crouch_btn = Button.new()
	_posture_crouch_btn.text = "蹲下 (C)"
	_posture_crouch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_posture_crouch_btn.add_theme_font_size_override("font_size", 11)
	_posture_crouch_btn.pressed.connect(func() -> void: _set_local_posture("crouch"))
	pos_row.add_child(_posture_crouch_btn)
	_posture_prone_btn = Button.new()
	_posture_prone_btn.text = "趴下 (Z)"
	_posture_prone_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_posture_prone_btn.add_theme_font_size_override("font_size", 11)
	_posture_prone_btn.pressed.connect(func() -> void: _set_local_posture("prone"))
	pos_row.add_child(_posture_prone_btn)

	var cam_row := HBoxContainer.new()
	cam_row.add_theme_constant_override("separation", 6)
	pos_v.add_child(cam_row)
	_cam_third_btn = Button.new()
	_cam_third_btn.text = "第三人称 (3P)"
	_cam_third_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cam_third_btn.add_theme_font_size_override("font_size", 11)
	_cam_third_btn.pressed.connect(func() -> void: await _set_camera_mode("third"))
	cam_row.add_child(_cam_third_btn)
	_cam_first_btn = Button.new()
	_cam_first_btn.text = "第一人称 (F5)"
	_cam_first_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cam_first_btn.add_theme_font_size_override("font_size", 11)
	_cam_first_btn.pressed.connect(func() -> void: await _set_camera_mode("first"))
	cam_row.add_child(_cam_first_btn)

	# VRMA Action Playback Card
	var vrma_v := _new_section_card(tab)
	_avatar_status_lbl = Label.new()
	_avatar_status_lbl.text = "当前模型：默认占位体"
	_avatar_status_lbl.add_theme_font_size_override("font_size", 12)
	_avatar_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	vrma_v.add_child(_avatar_status_lbl)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 6)
	vrma_v.add_child(act_row)
	var imp_btn := Button.new()
	imp_btn.text = "导入并播放 VRMA 动作"
	imp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	imp_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_watch_chip(imp_btn, UiTheme.COL_WATCH_CYAN, true)
	imp_btn.pressed.connect(func() -> void: _vrma_fd.popup_centered_ratio(0.65))
	act_row.add_child(imp_btn)

	var rst_expr := Button.new()
	rst_expr.text = "重置表情"
	rst_expr.add_theme_font_size_override("font_size", 11)
	UiTheme.style_watch_chip(rst_expr, UiTheme.COL_WATCH_AMBER, false)
	rst_expr.pressed.connect(_on_reset_expressions)
	act_row.add_child(rst_expr)

	_vrma_controls_box = VBoxContainer.new()
	_vrma_controls_box.visible = false
	_vrma_controls_box.add_theme_constant_override("separation", 6)
	vrma_v.add_child(_vrma_controls_box)

	var vh := HBoxContainer.new()
	vh.add_theme_constant_override("separation", 6)
	_vrma_controls_box.add_child(vh)
	_vrma_play_btn = Button.new()
	_vrma_play_btn.text = "暂停动画"
	_vrma_play_btn.add_theme_font_size_override("font_size", 11)
	_vrma_play_btn.pressed.connect(_on_vrma_play_pause)
	vh.add_child(_vrma_play_btn)
	var stop_btn := Button.new()
	stop_btn.text = "停止"
	stop_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_watch_chip(stop_btn, UiTheme.COL_WATCH_RED, false)
	stop_btn.pressed.connect(_on_vrma_stop)
	vh.add_child(stop_btn)
	_vrma_loop_chk = CheckBox.new()
	_vrma_loop_chk.text = "循环"
	_vrma_loop_chk.button_pressed = true
	_vrma_loop_chk.add_theme_font_size_override("font_size", 11)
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
	spl.add_theme_font_size_override("font_size", 10)
	vr2.add_child(spl)
	_vrma_speed_slider = HSlider.new()
	_vrma_speed_slider.min_value = 0.25
	_vrma_speed_slider.max_value = 2.0
	_vrma_speed_slider.step = 0.05
	_vrma_speed_slider.value = 1.0
	_vrma_speed_slider.custom_minimum_size = Vector2(68, 0)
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
	_vrma_time_lbl.add_theme_font_size_override("font_size", 10)
	vr2.add_child(_vrma_time_lbl)

	# Expressions Card
	var expr_v := _new_section_card(tab)
	var expr_lbl := Label.new()
	expr_lbl.text = "实时表情权重调节"
	expr_lbl.add_theme_font_size_override("font_size", 12)
	expr_v.add_child(expr_lbl)
	_expr_box = VBoxContainer.new()
	_expr_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_expr_box.add_theme_constant_override("separation", 5)
	expr_v.add_child(_expr_box)


func _build_voice_tab(parent: VBoxContainer) -> void:
	var tab := VBoxContainer.new()
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.add_theme_constant_override("separation", 8)
	tab.visible = false
	parent.add_child(tab)
	_tabs_map["voice"] = tab

	# Voice Card
	var voice_v := _new_section_card(tab)
	var vh := HBoxContainer.new()
	voice_v.add_child(vh)
	var v_title := Label.new()
	v_title.text = "语音采集与状态"
	v_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v_title.add_theme_font_size_override("font_size", 12)
	vh.add_child(v_title)
	_voice_badge_lbl = Label.new()
	_voice_badge_lbl.text = "已闭麦"
	_voice_badge_lbl.add_theme_font_size_override("font_size", 11)
	_voice_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_WATCH_RED)
	vh.add_child(_voice_badge_lbl)

	var lv_row := HBoxContainer.new()
	lv_row.add_theme_constant_override("separation", 6)
	voice_v.add_child(lv_row)
	var lv_t := Label.new()
	lv_t.text = "输入电平"
	lv_t.add_theme_font_size_override("font_size", 10)
	lv_t.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	lv_row.add_child(lv_t)
	_voice_meter = ProgressBar.new()
	_voice_meter.custom_minimum_size = Vector2(0, 8)
	_voice_meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_voice_meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_voice_meter.show_percentage = false
	lv_row.add_child(_voice_meter)
	_voice_level_lbl = Label.new()
	_voice_level_lbl.text = "0%"
	_voice_level_lbl.custom_minimum_size = Vector2(34, 0)
	_voice_level_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_voice_level_lbl.add_theme_font_size_override("font_size", 10)
	_voice_level_lbl.add_theme_color_override("font_color", UiTheme.COL_WATCH_CYAN)
	lv_row.add_child(_voice_level_lbl)

	var mic_row := HBoxContainer.new()
	mic_row.add_theme_constant_override("separation", 6)
	voice_v.add_child(mic_row)
	_mic_toggle_btn = Button.new()
	_mic_toggle_btn.text = "开启麦克风"
	_mic_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mic_toggle_btn.add_theme_font_size_override("font_size", 11)
	_mic_toggle_btn.pressed.connect(_on_toggle_mic)
	mic_row.add_child(_mic_toggle_btn)

	_mic_mute_btn = Button.new()
	_mic_mute_btn.text = "静音"
	_mic_mute_btn.disabled = true
	_mic_mute_btn.add_theme_font_size_override("font_size", 11)
	_mic_mute_btn.pressed.connect(_on_toggle_mic_mute)
	mic_row.add_child(_mic_mute_btn)

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	voice_v.add_child(mode_row)
	_voice_vad_btn = Button.new()
	_voice_vad_btn.text = "自由麦 (VAD)" if OS.has_feature("quest") else "自由麦 (VAD · V开关)"
	_voice_vad_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_voice_vad_btn.add_theme_font_size_override("font_size", 11)
	_voice_vad_btn.pressed.connect(func() -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_mode("vad")
	)
	mode_row.add_child(_voice_vad_btn)
	_voice_ptt_btn = Button.new()
	_voice_ptt_btn.text = "按键说话 (开麦后按住 X)" if OS.has_feature("quest") else "按键说话 (按住 V)"
	_voice_ptt_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_voice_ptt_btn.add_theme_font_size_override("font_size", 11)
	_voice_ptt_btn.pressed.connect(func() -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_mode("ptt")
	)
	mode_row.add_child(_voice_ptt_btn)

	_vad_row = HBoxContainer.new()
	_vad_row.add_theme_constant_override("separation", 6)
	voice_v.add_child(_vad_row)
	_vad_val_lbl = Label.new()
	_vad_val_lbl.text = "VAD 阈值：0.018"
	_vad_val_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vad_val_lbl.add_theme_font_size_override("font_size", 11)
	_vad_row.add_child(_vad_val_lbl)
	var vad_minus := Button.new()
	vad_minus.text = "-"
	vad_minus.custom_minimum_size = Vector2(30, 0)
	UiTheme.style_watch_chip(vad_minus, Color.WHITE, false)
	vad_minus.pressed.connect(func() -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_vad_threshold(float(world_ctrl.voice_engine.vad_threshold) - 0.005)
	)
	_vad_row.add_child(vad_minus)
	var vad_plus := Button.new()
	vad_plus.text = "+"
	vad_plus.custom_minimum_size = Vector2(30, 0)
	UiTheme.style_watch_chip(vad_plus, Color.WHITE, false)
	vad_plus.pressed.connect(func() -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_vad_threshold(float(world_ctrl.voice_engine.vad_threshold) + 0.005)
	)
	_vad_row.add_child(vad_plus)

	var vchk := HFlowContainer.new()
	vchk.add_theme_constant_override("h_separation", 12)
	vchk.add_theme_constant_override("v_separation", 4)
	voice_v.add_child(vchk)
	_out_mute_chk = CheckBox.new()
	_out_mute_chk.text = "拒听房间语音 (Deafen)"
	_out_mute_chk.add_theme_font_size_override("font_size", 11)
	_out_mute_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_output_muted(on)
	)
	vchk.add_child(_out_mute_chk)
	_loopback_chk = CheckBox.new()
	_loopback_chk.text = "耳返自检"
	_loopback_chk.add_theme_font_size_override("font_size", 11)
	_loopback_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_loopback_test(on)
	)
	vchk.add_child(_loopback_chk)

	# Per-Peer Voice Mute Card
	var vp_v := _new_section_card(tab)
	_voice_peers_hdr_lbl = Label.new()
	_voice_peers_hdr_lbl.text = "成员独立静音 (0)"
	_voice_peers_hdr_lbl.add_theme_font_size_override("font_size", 12)
	vp_v.add_child(_voice_peers_hdr_lbl)

	_voice_peers_box = VBoxContainer.new()
	_voice_peers_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_voice_peers_box.add_theme_constant_override("separation", 6)
	vp_v.add_child(_voice_peers_box)


func _build_dialogs() -> void:
	_vrma_fd = FileDialog.new()
	_vrma_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_vrma_fd.access = FileDialog.ACCESS_FILESYSTEM
	_vrma_fd.filters = PackedStringArray(["*.vrma ; VRM Animation Files"])
	_vrma_fd.file_selected.connect(_on_vrma_file_selected)
	add_child(_vrma_fd)


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	state.connected.connect(func(_w: Dictionary) -> void: refresh())
	state.room_switched.connect(func(_e: Dictionary) -> void: refresh())
	state.seat_updated.connect(func(_e: Dictionary) -> void: refresh())
	state.room_layout_updated.connect(func(_e: Dictionary) -> void: refresh())
	state.room_world_updated.connect(func(_e: Dictionary) -> void: refresh())
	state.xr_world_stats_updated.connect(func() -> void: _render_world_tab())
	state.players_changed.connect(func() -> void: refresh())
	state.player_role_updated.connect(func(_e: Dictionary) -> void: refresh())
	state.friends_updated.connect(func(_f: Array) -> void: _render_world_players_list())
	state.pong_received.connect(func(_r: int) -> void: _render_topbar())
	state.camera_mode_changed.connect(func(_m: String) -> void: refresh())
	if state.has_signal("browser_state_updated"):
		state.browser_state_updated.connect(func(_b: Dictionary) -> void: _render_topbar())


func set_browser_open(open: bool) -> void:
	_browser_open = open
	if is_inside_tree():
		_render_topbar()


func _on_copy_private_code_pressed() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var code := str(state.room_invite_code).strip_edges().to_upper()
	if code.is_empty():
		return
	DisplayServer.clipboard_set(code)
	if _copy_code_btn != null:
		_copy_code_btn.text = "已复制!"
	state.status_message.emit("已复制私密房间联机码：%s" % code)


func _render_topbar() -> void:
	if not is_inside_tree() or _room_title_lbl == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var is_priv := state.has_method("is_private_room") and bool(state.is_private_room())
	var rname := str(state.room_name) if not str(state.room_name).is_empty() else "Public Lobby"
	_room_title_lbl.text = "%s%s · %d人" % ["🔒 " if is_priv else "", rname, maxi(1, state.players.size())]
	_room_title_lbl.add_theme_color_override("font_color", Color("#fde68a") if is_priv else Color("#9bf3ff"))
	var rtt_str := ("%dms" % int(state.rtt_ms)) if int(state.rtt_ms) >= 0 else "--ms"
	var wname := str(state.room_world_name).strip_edges()
	var world_prefix := (wname + " · ") if not wname.is_empty() else ""
	_room_meta_lbl.text = "%s房#%d · 座位#%d · %s" % [world_prefix, int(state.room_id), int(state.local_seat_index), rtt_str]
	if _private_code_bar != null:
		var code := str(state.room_invite_code).strip_edges().to_upper()
		var show_code := is_priv and not code.is_empty()
		_private_code_bar.visible = show_code
		if show_code and _private_code_lbl != null:
			_private_code_lbl.text = "🔒 私密联机码：%s" % code
			if _copy_code_btn != null and _copy_code_btn.text != "复制联机码":
				_copy_code_btn.text = "复制联机码"

	var ve: Node = world_ctrl.voice_engine if (world_ctrl != null and world_ctrl.voice_engine != null) else null
	var active := ve != null and bool(ve.mic_active)
	var is_muted := ve != null and bool(ve.muted)
	if not active or is_muted:
		_quick_mic_btn.text = "已静音" if (active and is_muted) else "已闭麦"
		UiTheme.style_watch_chip(_quick_mic_btn, UiTheme.COL_WATCH_RED, false)
	elif _mic_transmitting:
		_quick_mic_btn.text = "说话中"
		UiTheme.style_watch_chip(_quick_mic_btn, UiTheme.COL_WATCH_GREEN, true)
	else:
		_quick_mic_btn.text = "开麦"
		UiTheme.style_watch_chip(_quick_mic_btn, UiTheme.COL_WATCH_GREEN, true)

	var cam_mode := "third"
	if world_ctrl != null and world_ctrl.local_player != null:
		cam_mode = str(world_ctrl.local_player.camera_mode)
	else:
		cam_mode = str(state.camera_mode)
	_quick_cam_btn.text = "1P" if cam_mode == "first" else "3P"
	UiTheme.style_watch_chip(_quick_cam_btn, UiTheme.COL_WATCH_CYAN, cam_mode == "first")

	if _quick_browser_btn != null:
		var browser_st: Variant = state.get("room_browser_state")
		var room_active := typeof(browser_st) == TYPE_DICTIONARY and bool((browser_st as Dictionary).get("active", false)) and not str((browser_st as Dictionary).get("url", "")).strip_edges().is_empty()
		if _browser_open:
			_quick_browser_btn.text = "浏览器·开"
			UiTheme.style_watch_chip(_quick_browser_btn, UiTheme.COL_WATCH_GREEN, true)
		elif room_active:
			_quick_browser_btn.text = "● 一起看"
			UiTheme.style_watch_chip(_quick_browser_btn, UiTheme.COL_WATCH_CYAN, true)
		else:
			_quick_browser_btn.text = "浏览器"
			UiTheme.style_watch_chip(_quick_browser_btn, Color.WHITE, false)


func _render_world_tab() -> void:
	if not is_inside_tree() or _world_default_btn == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var wt := int(state.room_world_type)
	var usd_locked := wt == 2
	_world_default_btn.disabled = usd_locked
	_world_xr_btn.disabled = usd_locked
	_world_usd_btn.disabled = true
	_world_usd_btn.text = "USD 已锁定" if usd_locked else "USD 世界"
	var lock_tip := "USD 世界已锁定，不允许切换世界类型" if usd_locked else ""
	_world_default_btn.tooltip_text = lock_tip
	_world_xr_btn.tooltip_text = lock_tip
	_world_usd_btn.tooltip_text = lock_tip if usd_locked else "USD 世界仅可在独立服务端配置，不允许在房内切换"
	UiTheme.style_watch_chip(_world_default_btn, UiTheme.COL_WATCH_CYAN, wt == 0)
	UiTheme.style_watch_chip(_world_xr_btn, UiTheme.COL_WATCH_CYAN, wt == 1)
	UiTheme.style_watch_chip(_world_usd_btn, UiTheme.COL_WATCH_CYAN, usd_locked)
	_world_sub_chk.set_pressed_no_signal(bool(state.world_subscribed))
	if wt == 1:
		var exp := int(state.xr_mesh_expected_count)
		_xr_stats_lbl.text = "%d/%d 块" % [int(state.xr_mesh_chunk_count), exp] if exp > 0 else "%d 块" % int(state.xr_mesh_chunk_count)
	elif usd_locked:
		_xr_stats_lbl.text = "USD 已锁定"
	else:
		_xr_stats_lbl.text = ""

	if _seat_grid == null:
		return
	var total := maxi(4, int(state.room_max_players))
	_seat_hdr_lbl.text = "座位选择 (当前 #%d / %d)" % [int(state.local_seat_index), total]

	for ch in _seat_grid.get_children():
		ch.queue_free()
	_seat_buttons.clear()
	var occ: Dictionary = {}
	for pid in state.players.keys():
		var p: Dictionary = state.players[pid]
		occ[int(p.get("seatIndex", -1))] = int(pid)
	for i in range(total):
		var sb := Button.new()
		sb.text = "#%d" % i
		sb.custom_minimum_size = Vector2(0, 28)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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

	var is_admin := bool(state.local_is_admin)
	_layout_admin_hint.visible = not is_admin
	var is_round := int(state.room_layout_type) == 0
	UiTheme.style_watch_chip(_layout_round_btn, UiTheme.COL_WATCH_CYAN, is_round)
	UiTheme.style_watch_chip(_layout_side_btn, UiTheme.COL_WATCH_CYAN, not is_round)
	_radius_box.visible = is_round
	_radius_slider.set_value_no_signal(float(state.room_round_radius))
	_radius_val_lbl.text = "半径 %.2fm" % float(state.room_round_radius)
	_render_world_players_list()


func _render_animation_tab() -> void:
	if not is_inside_tree() or _avatar_status_lbl == null:
		return
	var state := get_node_or_null("/root/AppState")
	var cur_posture := "stand"
	var cam_mode := str(state.camera_mode) if state != null else "third"
	if world_ctrl != null and world_ctrl.local_player != null:
		cur_posture = str(world_ctrl.local_player.posture)
		cam_mode = str(world_ctrl.local_player.camera_mode)
	UiTheme.style_watch_chip(_posture_stand_btn, UiTheme.COL_WATCH_CYAN, cur_posture == "stand")
	UiTheme.style_watch_chip(_posture_crouch_btn, UiTheme.COL_WATCH_CYAN, cur_posture == "crouch")
	UiTheme.style_watch_chip(_posture_prone_btn, UiTheme.COL_WATCH_CYAN, cur_posture == "prone")
	UiTheme.style_watch_chip(_cam_third_btn, UiTheme.COL_WATCH_CYAN, cam_mode != "first")
	UiTheme.style_watch_chip(_cam_first_btn, UiTheme.COL_WATCH_CYAN, cam_mode == "first")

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
		hint.text = "请先在主菜单「角色」页穿戴 VRM 模型以解锁表情滑块。"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_expr_box.add_child(hint)
		return

	var exprs: Array[String] = world_ctrl.local_player.avatar_ctrl.get_available_expressions()
	if exprs.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "当前 VRM 模型未包含表情预设。"
		empty_lbl.add_theme_font_size_override("font_size", 11)
		empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_expr_box.add_child(empty_lbl)
		return

	for ename in exprs:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_expr_box.add_child(row)
		var nl := Label.new()
		nl.text = ename
		nl.custom_minimum_size = Vector2(88, 0)
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.add_theme_font_size_override("font_size", 11)
		row.add_child(nl)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.02
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var vl := Label.new()
		vl.text = "0.00"
		vl.custom_minimum_size = Vector2(34, 0)
		vl.add_theme_font_size_override("font_size", 10)
		var cap_name := ename
		sl.value_changed.connect(func(val: float) -> void:
			vl.text = "%.2f" % val
			if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
				world_ctrl.local_player.avatar_ctrl.set_manual_expression(cap_name, val)
		)
		row.add_child(sl)
		row.add_child(vl)
		_expr_sliders[ename] = sl


func _render_voice_tab() -> void:
	if not is_inside_tree() or _voice_badge_lbl == null:
		return
	var ve: Node = world_ctrl.voice_engine if (world_ctrl != null and world_ctrl.voice_engine != null) else null
	if ve != null:
		var active := bool(ve.mic_active)
		var is_muted := bool(ve.muted)
		var vmode := str(ve.mode)
		if not active:
			_voice_badge_lbl.text = "已闭麦"
			_voice_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_WATCH_RED)
		elif is_muted:
			_voice_badge_lbl.text = "已静音"
			_voice_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_WATCH_AMBER)
		elif _mic_transmitting:
			_voice_badge_lbl.text = "发送活跃"
			_voice_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_WATCH_GREEN)
		else:
			_voice_badge_lbl.text = "待机"
			_voice_badge_lbl.add_theme_color_override("font_color", UiTheme.COL_WATCH_CYAN)

		_mic_toggle_btn.text = "关闭麦克风" if active else "开启麦克风"
		UiTheme.style_watch_chip(_mic_toggle_btn, UiTheme.COL_WATCH_RED if active else UiTheme.COL_WATCH_GREEN, active)
		_mic_mute_btn.disabled = not active
		_mic_mute_btn.text = "取消静音" if is_muted else "静音"
		UiTheme.style_watch_chip(_mic_mute_btn, UiTheme.COL_WATCH_AMBER, is_muted)

		UiTheme.style_watch_chip(_voice_vad_btn, UiTheme.COL_WATCH_CYAN, vmode != "ptt")
		UiTheme.style_watch_chip(_voice_ptt_btn, UiTheme.COL_WATCH_CYAN, vmode == "ptt")
		_vad_row.visible = (vmode != "ptt")
		_vad_val_lbl.text = "VAD 阈值：%.3f" % float(ve.vad_threshold)
		_out_mute_chk.set_pressed_no_signal(bool(ve.output_muted))
		_loopback_chk.set_pressed_no_signal(bool(ve.loopback_test))
		if not active or is_muted:
			_voice_meter.value = 0.0
			_voice_level_lbl.text = "0%"
	_render_voice_peers_list()


func _render_voice_peers_list() -> void:
	if not is_inside_tree() or _voice_peers_box == null:
		return
	for ch in _voice_peers_box.get_children():
		ch.queue_free()
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var ve: Node = world_ctrl.voice_engine if (world_ctrl != null and world_ctrl.voice_engine != null) else null
	var local_pid := int(state.local_player_id)
	var pids: Array = state.players.keys()
	pids.sort()
	var remote_count := 0
	for pid_var in pids:
		var pid := int(pid_var)
		if pid == local_pid:
			continue
		remote_count += 1
		var p: Dictionary = state.players[pid_var]
		var pname := str(p.get("name", "Player #%d" % pid))
		var seat := int(p.get("seatIndex", 0))
		var peer_muted := ve != null and bool(ve.is_peer_muted(pid))
		var speaking := bool(_speaking_peers.get(pid, false))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_voice_peers_box.add_child(row)

		var dot_col := UiTheme.COL_WATCH_RED if peer_muted else (UiTheme.COL_WATCH_GREEN if speaking else Color(1.0, 1.0, 1.0, 0.28))
		row.add_child(UiTheme.make_status_dot(8, dot_col))

		var nl := Label.new()
		nl.text = "%s (座位#%d)" % [pname, seat]
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.add_theme_font_size_override("font_size", 11)
		row.add_child(nl)

		if ve != null:
			var mute_btn := Button.new()
			mute_btn.text = "已静音" if peer_muted else "静音"
			mute_btn.add_theme_font_size_override("font_size", 10)
			UiTheme.style_watch_chip(mute_btn, UiTheme.COL_WATCH_RED if peer_muted else Color.WHITE, peer_muted)
			var cap_pid := pid
			mute_btn.pressed.connect(func() -> void:
				ve.toggle_peer_muted(cap_pid)
			)
			row.add_child(mute_btn)

	_voice_peers_hdr_lbl.text = "成员独立静音 (%d)" % remote_count
	if remote_count == 0:
		var empty_lbl := Label.new()
		empty_lbl.text = "房间内暂无其他成员。"
		empty_lbl.add_theme_font_size_override("font_size", 11)
		empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_voice_peers_box.add_child(empty_lbl)


func _render_world_players_list() -> void:
	if not is_inside_tree() or _players_box == null:
		return
	for ch in _players_box.get_children():
		ch.queue_free()
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var total := maxi(1, state.players.size())
	_players_hdr_lbl.text = "成员权限与列表 (%d)" % total

	var ve: Node = world_ctrl.voice_engine if (world_ctrl != null and world_ctrl.voice_engine != null) else null
	var local_pid := int(state.local_player_id)
	var self_admin := bool(state.local_is_admin)
	var active_sid := str(state.active_server_id)

	var pids: Array = state.players.keys()
	pids.sort()
	for pid_var in pids:
		var pid := int(pid_var)
		var p: Dictionary = state.players[pid_var]
		var pname := str(p.get("name", "Player #%d" % pid))
		var puuid := str(p.get("uuid", ""))
		var seat := int(p.get("seatIndex", 0))
		var p_admin := bool(p.get("isAdmin", false))
		var ct := int(p.get("clientType", 2))
		var type_tag := "XR" if ct == 1 else ("Bot" if ct == 0 else "桌面")
		var is_self := (pid == local_pid)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		_players_box.add_child(row)

		var peer_muted := ve != null and not is_self and bool(ve.is_peer_muted(pid))
		var speaking := bool(_speaking_peers.get(pid, false)) if not is_self else _mic_transmitting
		var dot_col := UiTheme.COL_WATCH_RED if peer_muted else (UiTheme.COL_WATCH_GREEN if speaking else Color(1.0, 1.0, 1.0, 0.28))
		row.add_child(UiTheme.make_status_dot(8, dot_col))

		var nl := Label.new()
		var self_tag := " (我)" if is_self else ""
		var admin_tag := "[房主] " if p_admin else ""
		nl.text = "%s%s%s · #%d · %s" % [admin_tag, pname, self_tag, seat, type_tag]
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.add_theme_font_size_override("font_size", 11)
		if is_self:
			nl.add_theme_color_override("font_color", Color("#9bf3ff"))
		row.add_child(nl)

		if is_self:
			continue

		if not puuid.is_empty():
			var is_fr := bool(state.is_friend(puuid))
			var fav_btn := Button.new()
			fav_btn.text = "★" if is_fr else "☆"
			fav_btn.tooltip_text = "取消好友" if is_fr else "收藏好友"
			fav_btn.add_theme_font_size_override("font_size", 11)
			UiTheme.style_star_button(fav_btn, is_fr)
			var cap_u := puuid
			var cap_n := pname
			fav_btn.pressed.connect(func() -> void:
				var client := get_node_or_null("/root/BridgeClient")
				if client == null:
					return
				if bool(state.is_friend(cap_u)):
					await client.remove_friend(cap_u)
				else:
					await client.add_friend(cap_u, cap_n, "", str(state.server_addr))
			)
			row.add_child(fav_btn)

			var dm_btn := Button.new()
			dm_btn.text = "私信"
			dm_btn.add_theme_font_size_override("font_size", 10)
			UiTheme.style_watch_chip(dm_btn, UiTheme.COL_WATCH_CYAN, false)
			dm_btn.pressed.connect(func() -> void:
				open_dm_requested.emit(cap_u, cap_n, active_sid)
			)
			row.add_child(dm_btn)

		if self_admin:
			var role_btn := Button.new()
			role_btn.text = "撤管" if p_admin else "设管"
			role_btn.add_theme_font_size_override("font_size", 10)
			UiTheme.style_watch_chip(role_btn, UiTheme.COL_WATCH_AMBER if p_admin else UiTheme.COL_WATCH_CYAN, p_admin)
			var cap_rpid := pid
			var cap_ruuid := puuid
			var cap_next := not p_admin
			role_btn.pressed.connect(func() -> void:
				var client := get_node_or_null("/root/BridgeClient")
				if client != null:
					await client.update_player_role(cap_rpid, cap_ruuid, cap_next)
			)
			row.add_child(role_btn)


func _on_send_room_chat() -> void:
	var txt := _chat_input.text.strip_edges()
	if txt.is_empty():
		return
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		var resp: Dictionary = await client.send_chat(txt)
		if bool(resp.get("ok", false)):
			_chat_input.text = ""
	if _chat_input != null and _chat_input.has_focus():
		_chat_input.release_focus()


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
	var state := get_node_or_null("/root/AppState")
	if state != null and int(state.room_world_type) == 2:
		return
	if wt == 2:
		return
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.update_room_world("set_type", wt, "")


func _set_local_posture(p: String) -> void:
	if world_ctrl != null and world_ctrl.local_player != null:
		world_ctrl.local_player.set_posture(p)
		_render_animation_tab()


func _set_camera_mode(mode: String) -> void:
	var norm := "first" if mode == "first" else "third"
	if world_ctrl != null and world_ctrl.local_player != null:
		world_ctrl.local_player.set_camera_mode(norm)
	var state := get_node_or_null("/root/AppState")
	if state != null:
		state.set_camera_mode_local(norm)
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.save_camera_mode(norm)
	refresh()


func _on_toggle_camera_perspective() -> void:
	var cur := "third"
	if world_ctrl != null and world_ctrl.local_player != null:
		cur = str(world_ctrl.local_player.camera_mode)
	await _set_camera_mode("first" if cur != "first" else "third")


func _on_posture_changed(_p: String) -> void:
	if is_inside_tree():
		_render_animation_tab()


func _on_camera_mode_toggled(_m: String) -> void:
	if is_inside_tree():
		refresh()


func _on_local_avatar_changed() -> void:
	if is_inside_tree():
		_render_animation_tab()


func _on_vrma_file_selected(file_path: String) -> void:
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var res: Dictionary = await world_ctrl.load_vrma(PackedByteArray(), file_path.get_file(), _vrma_loop_chk.button_pressed, file_path)
		if bool(res.get("ok", false)):
			var vp: Variant = world_ctrl.local_player.avatar_ctrl.get_vrma_player()
			vp.set_loop(_vrma_loop_chk.button_pressed)
			vp.set_speed(float(_vrma_speed_slider.value))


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
		world_ctrl.model_loads.cancel("animation")
		world_ctrl.local_player.avatar_ctrl.stop_vrma()


func _on_reset_expressions() -> void:
	for k in _expr_sliders.keys():
		(_expr_sliders[k] as HSlider).value = 0.0
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		world_ctrl.local_player.avatar_ctrl.clear_manual_expressions()


func _on_toggle_mic() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null:
		return
	var ve: Node = world_ctrl.voice_engine
	if ve.mic_active:
		ve.stop_mic()
	else:
		ve.start_mic()
		ve.set_muted(false)
	_render_topbar()
	_render_voice_tab()


func _on_toggle_mic_mute() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null or not world_ctrl.voice_engine.mic_active:
		return
	world_ctrl.voice_engine.set_muted(not world_ctrl.voice_engine.muted)
	_render_topbar()
	_render_voice_tab()


func _on_voice_state_changed(_active: bool, _is_muted: bool, _vmode: String) -> void:
	if is_inside_tree():
		_render_topbar()
		_render_voice_tab()


func _on_local_voice_activity(rms: float, transmitting: bool) -> void:
	var pct := clampf(rms * 5.0, 0.0, 1.0) * 100.0
	if _voice_meter != null:
		_voice_meter.value = pct
	if _voice_level_lbl != null:
		_voice_level_lbl.text = "%d%%" % roundi(pct)
	var changed := (_mic_transmitting != transmitting)
	_mic_transmitting = transmitting
	if changed and is_inside_tree():
		_render_topbar()
		_render_voice_tab()
		_render_world_players_list()


func _on_remote_voice_activity(player_id: int, _rms: float, speaking: bool) -> void:
	var prev := bool(_speaking_peers.get(player_id, false))
	if prev != speaking:
		_speaking_peers[player_id] = speaking
		if visible:
			if _current_tab == "voice":
				_render_voice_peers_list()
			elif _current_tab == "world":
				_render_world_players_list()


func _on_peer_mute_changed(_player_id: int, _is_muted: bool) -> void:
	if is_inside_tree():
		_render_voice_peers_list()
		_render_world_players_list()
