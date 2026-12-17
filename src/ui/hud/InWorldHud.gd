extends Control

const WorldController = preload("res://src/world/WorldController.gd")
const UiTheme = preload("res://src/ui/UiTheme.gd")
const AppStateScript = preload("res://src/autoload/AppState.gd")
const VideoSettings = preload("res://src/ui/VideoSettings.gd")

signal input_blocking_changed(blocked: bool)
signal toggle_menu_requested()
signal toggle_quick_panel_requested()
signal chat_compose_closed()
signal open_dm_requested(peer_uuid: String, peer_name: String, server_id: String)

const CHAT_HOLD_MS: int = 8000
const CHAT_FADE_MS: int = 2000
const CHAT_MAX_HISTORY: int = 100
const CHAT_COMPOSE_VISIBLE_COUNT: int = 30

var world_ctrl: WorldController = null

# Permanent lightweight HUD
var _tl_box: VBoxContainer = null
var _coords_lbl: Label = null
var _room_lbl: Label = null
var _online_lbl: Label = null
var _rtt_lbl: Label = null
var _crosshair: ColorRect = null
var _chat_box: VBoxContainer = null
var _chat_bubbles_scroll: ScrollContainer = null
var _chat_bubbles_box: VBoxContainer = null
var _chat_input_row: HBoxContainer = null
var _chat_input: LineEdit = null
var _chat_send_btn: Button = null
var _chat_entries: Array[Dictionary] = []
var _chat_compose_open: bool = false

# Tab Quick Player List Overlay
var _tab_panel: PanelContainer = null
var _tab_title_lbl: Label = null
var _tab_sub_lbl: Label = null
var _tab_players_list: ItemList = null

# Top-Right Mic Indicator & Incoming DM Toast
var _tr_box: VBoxContainer = null

# Top-Center USD World Progress Banner (non-blocking)
var _usd_banner: PanelContainer = null
var _usd_banner_lbl: Label = null
var _usd_banner_bar: ProgressBar = null
var _mic_panel: PanelContainer = null
var _mic_dot: PanelContainer = null
var _mic_lbl: Label = null
var _mic_flash_expire_msec: int = 0
var _mic_flash_text: String = ""
var _mic_transmitting: bool = false

var _dm_toast_panel: PanelContainer = null
var _dm_toast_title: Label = null
var _dm_toast_body: Label = null
var _dm_toast_peer_uuid: String = ""
var _dm_toast_peer_name: String = ""
var _dm_toast_server_id: String = ""
var _dm_toast_expire_msec: int = 0

# Bot Top Bar & Streaming ASR Monitor Panel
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

var _local_coords: Vector3 = Vector3.ZERO
var _mouse_captured: bool = false
var _menu_open: bool = false
var _quick_panel_open: bool = false
var _video_settings: Dictionary = VideoSettings.default_settings()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	_bind_signals()
	_refresh_mic_hud()
	resized.connect(_apply_responsive_layout)
	call_deferred("_apply_responsive_layout")


func bind_world(wc: Node) -> void:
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
	if world_ctrl.voice_engine != null:
		var ve: Node = world_ctrl.voice_engine
		if ve.has_signal("mic_state_changed") and not ve.mic_state_changed.is_connected(_on_mic_state_changed):
			ve.mic_state_changed.connect(_on_mic_state_changed)
		if not ve.local_activity.is_connected(_on_local_voice_activity):
			ve.local_activity.connect(_on_local_voice_activity)
	_refresh_mic_hud()


func reset_for_session() -> void:
	_clear_chat_bubbles()
	_close_chat_compose(false)
	_tab_panel.visible = false
	_dm_toast_panel.visible = false
	_menu_open = false
	_quick_panel_open = false
	_mic_flash_expire_msec = 0
	_mic_flash_text = ""
	_mic_transmitting = false
	if _tr_box != null:
		_tr_box.visible = true
	var state := get_node_or_null("/root/AppState")
	if state != null and not state.bot_status.is_empty():
		_on_bot_status_updated(state.bot_status)
	else:
		_sync_asr_panel_visibility()
	append_chat("[系统] 已进入房间。")
	_refresh_all()
	_refresh_mic_hud()
	_emit_blocking()


func _sync_asr_panel_visibility(active_override: Variant = null) -> void:
	if _asr_panel == null:
		return
	var bot_on := false
	if active_override != null:
		bot_on = bool(active_override)
	else:
		var state := get_node_or_null("/root/AppState")
		bot_on = state != null and (bool(state.bot_active) or bool(state.bot_status.get("active", false)))
	_asr_panel.visible = bot_on and not _menu_open and not _quick_panel_open


func set_menu_open(open: bool) -> void:
	_menu_open = open
	if not is_inside_tree():
		return
	if _tr_box != null:
		_tr_box.visible = not (_menu_open or _quick_panel_open)
	if not open and not _quick_panel_open:
		_refresh_mic_hud()
	if open and _tab_panel != null:
		_tab_panel.visible = false
	_sync_asr_panel_visibility()
	if open:
		_close_chat_compose(false)
		if world_ctrl != null and world_ctrl.local_player != null:
			world_ctrl.local_player.release_mouse()
		var vp := get_viewport()
		if vp != null:
			var f := vp.gui_get_focus_owner()
			if f != null:
				f.release_focus()
	_emit_blocking()


func set_quick_panel_open(open: bool) -> void:
	_quick_panel_open = open
	if not is_inside_tree():
		return
	if _tr_box != null:
		_tr_box.visible = not (_menu_open or _quick_panel_open)
	if not open and not _menu_open:
		_refresh_mic_hud()
	if open and _tab_panel != null:
		_tab_panel.visible = false
	_sync_asr_panel_visibility()
	if open:
		_close_chat_compose(false)
		if world_ctrl != null and world_ctrl.local_player != null:
			world_ctrl.local_player.release_mouse()
	_emit_blocking()


func append_chat(line: String) -> void:
	append_chat_message("", line, true, 0)


func append_chat_message(sender_name: String, text: String, is_system: bool = false, timestamp_ms: int = 0) -> void:
	if _chat_bubbles_box == null:
		return
	var bubble := PanelContainer.new()
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiTheme.style_panel(bubble, Color(0.082, 0.098, 0.133, 0.80), Color(1.0, 1.0, 1.0, 0.14), 14, 12, 7)

	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = false
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.selection_enabled = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var plain_text := ""
	if is_system:
		var sys_col := Color("#ff9c96") if text.begins_with("[服务端错误]") else Color("#b8c2cc")
		rtl.push_font_size(12)
		rtl.push_color(sys_col)
		rtl.add_text(text)
		rtl.pop()
		rtl.pop()
		plain_text = text
	else:
		var time_str := _format_chat_time(timestamp_ms)
		var clean_sender := sender_name if not sender_name.is_empty() else "Player"
		rtl.push_font_size(11)
		rtl.push_color(Color("#9aa4b2"))
		rtl.add_text(time_str + "  ")
		rtl.pop()
		rtl.pop()

		rtl.push_font_size(13)
		rtl.push_color(Color("#7cc0ff"))
		rtl.push_bold()
		rtl.add_text(clean_sender + ": ")
		rtl.pop()
		rtl.pop()
		rtl.pop()

		rtl.push_font_size(13)
		rtl.push_color(Color("#ffffff"))
		rtl.add_text(text)
		rtl.pop()
		rtl.pop()
		plain_text = "%s  %s: %s" % [time_str, clean_sender, text]

	rtl.custom_minimum_size = Vector2(_compute_bubble_text_width(rtl, plain_text), 0.0)
	bubble.add_child(rtl)
	_chat_bubbles_box.add_child(bubble)

	var now_ms := Time.get_ticks_msec()
	_chat_entries.append({
		"node": bubble,
		"rtl": rtl,
		"plain_text": plain_text,
		"created_ms": now_ms,
		"is_system": is_system,
	})
	while _chat_entries.size() > CHAT_MAX_HISTORY:
		var oldest: Dictionary = _chat_entries.pop_front()
		var old_node := oldest.get("node", null) as Node
		if old_node != null and is_instance_valid(old_node):
			old_node.queue_free()

	_update_chat_bubbles_fade(now_ms)
	if is_inside_tree():
		call_deferred("_scroll_chat_to_bottom")


func sync_bot_vrma_ui() -> void:
	pass


func set_video_settings(settings: Dictionary) -> void:
	_video_settings = VideoSettings.normalize_settings(settings)


func is_input_blocking() -> bool:
	var chat_focused := _chat_input != null and _chat_input.has_focus()
	return _chat_compose_open or chat_focused or _menu_open or _quick_panel_open


func _is_xr_client_mode() -> bool:
	var state := get_node_or_null("/root/AppState")
	if state != null and state.has_method("is_xr_client_mode"):
		return bool(state.is_xr_client_mode())
	return false


func _clear_chat_bubbles() -> void:
	for entry in _chat_entries:
		var node := entry.get("node", null) as Node
		if node != null and is_instance_valid(node):
			node.queue_free()
	_chat_entries.clear()


func _format_chat_time(timestamp_ms: int) -> String:
	var d: Dictionary
	if timestamp_ms > 0:
		var unix_sec := int(timestamp_ms / 1000) if timestamp_ms >= 100000000000 else timestamp_ms
		var tz: Dictionary = Time.get_time_zone_from_system()
		var bias_sec: int = int(tz.get("bias", 0)) * 60
		d = Time.get_datetime_dict_from_unix_time(unix_sec + bias_sec)
	else:
		d = Time.get_time_dict_from_system()
	return "%02d:%02d:%02d" % [int(d.get("hour", 0)), int(d.get("minute", 0)), int(d.get("second", 0))]


func _compute_bubble_text_width(rtl: RichTextLabel, plain_text: String) -> float:
	var box_w: float = (_chat_box.offset_right - _chat_box.offset_left) if _chat_box != null else 386.0
	var max_w: float = maxf(180.0, box_w - 34.0)
	var f: Font = rtl.get_theme_font("normal_font") if rtl != null else null
	if f == null:
		f = ThemeDB.fallback_font
	var measured: float = 56.0
	if f != null:
		measured = f.get_string_size(plain_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13).x + 22.0
	return clampf(measured, 56.0, max_w)


func _scroll_chat_to_bottom() -> void:
	if _chat_bubbles_scroll == null or not is_inside_tree():
		return
	var sb := _chat_bubbles_scroll.get_v_scroll_bar()
	if sb != null:
		_chat_bubbles_scroll.scroll_vertical = int(sb.max_value)


func _open_chat_compose() -> void:
	if _is_xr_client_mode() or _menu_open or _quick_panel_open or _chat_input_row == null:
		return
	_chat_compose_open = true
	_chat_input_row.visible = true
	if _chat_bubbles_scroll != null:
		_chat_bubbles_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		_chat_bubbles_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	if world_ctrl != null and world_ctrl.local_player != null:
		world_ctrl.local_player.release_mouse()
	if _chat_input != null and is_inside_tree():
		_chat_input.grab_focus()
	_update_chat_bubbles_fade(Time.get_ticks_msec())
	if is_inside_tree():
		call_deferred("_scroll_chat_to_bottom")
	_emit_blocking()


func _interactive_hud_panels() -> Array[Control]:
	return [_chat_input_row, _chat_bubbles_scroll, _bot_bar, _asr_panel, _dm_toast_panel]


func _is_point_in_interactive_hud(pt: Vector2) -> bool:
	for panel in _interactive_hud_panels():
		if panel != null and panel.is_visible_in_tree() and panel.get_global_rect().has_point(pt):
			return true
	return false


func _is_control_in_interactive_hud(ctrl: Control) -> bool:
	if ctrl == null:
		return false
	for panel in _interactive_hud_panels():
		if panel != null and panel.is_visible_in_tree() and (ctrl == panel or panel.is_ancestor_of(ctrl)):
			return true
	return false


func _close_chat_compose(emit_closed: bool = false) -> void:
	var was_open := _chat_compose_open
	_chat_compose_open = false
	if _chat_input != null and _chat_input.has_focus():
		_chat_input.release_focus()
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			var fo := vp.gui_get_focus_owner()
			if _is_control_in_interactive_hud(fo):
				fo.release_focus()
	if _chat_input_row != null:
		_chat_input_row.visible = false
	if _chat_bubbles_scroll != null:
		_chat_bubbles_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		_chat_bubbles_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_chat_bubbles_fade(Time.get_ticks_msec())
	_emit_blocking()
	if emit_closed and was_open:
		chat_compose_closed.emit()


func _on_chat_focus_lost() -> void:
	if not _chat_compose_open or not is_inside_tree():
		return
	if _chat_input != null and _chat_input.has_focus():
		return
	var vp := get_viewport()
	if vp != null and (_is_point_in_interactive_hud(vp.get_mouse_position()) or _is_control_in_interactive_hud(vp.gui_get_focus_owner())):
		return
	_close_chat_compose(not _menu_open and not _quick_panel_open)


func _update_chat_bubbles_fade(now_ms: int) -> void:
	var n := _chat_entries.size()
	if _chat_compose_open:
		var start_idx := maxi(0, n - CHAT_COMPOSE_VISIBLE_COUNT)
		for i in range(n):
			var node := _chat_entries[i].get("node", null) as CanvasItem
			if node == null or not is_instance_valid(node):
				continue
			if i >= start_idx:
				node.visible = true
				node.modulate.a = 1.0
			else:
				node.visible = false
				node.modulate.a = 0.0
		return
	for entry in _chat_entries:
		var node := entry.get("node", null) as CanvasItem
		if node == null or not is_instance_valid(node):
			continue
		var age := now_ms - int(entry.get("created_ms", 0))
		if age < CHAT_HOLD_MS:
			node.visible = true
			node.modulate.a = 1.0
		elif age < CHAT_HOLD_MS + CHAT_FADE_MS:
			node.visible = true
			node.modulate.a = clampf(1.0 - float(age - CHAT_HOLD_MS) / float(CHAT_FADE_MS), 0.0, 1.0)
		else:
			node.visible = false
			node.modulate.a = 0.0


func _emit_blocking() -> void:
	_sync_crosshair()
	input_blocking_changed.emit(is_input_blocking())


func _sync_crosshair() -> void:
	if _crosshair != null:
		_crosshair.visible = _mouse_captured and not is_input_blocking()


func _apply_responsive_layout() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	var compact: bool = w < 1120.0
	if _chat_box != null:
		_chat_box.offset_right = 310.0 if compact else 400.0
		_chat_box.offset_top = -250.0 if h < 700.0 else -300.0
		for entry in _chat_entries:
			var rtl := entry.get("rtl", null) as RichTextLabel
			if rtl != null and is_instance_valid(rtl):
				rtl.custom_minimum_size = Vector2(_compute_bubble_text_width(rtl, str(entry.get("plain_text", ""))), 0.0)


func _build_ui() -> void:
	# 1. Top-Left Minimal Stats
	_tl_box = VBoxContainer.new()
	_tl_box.anchor_left = 0.0
	_tl_box.anchor_top = 0.0
	_tl_box.anchor_right = 0.0
	_tl_box.anchor_bottom = 0.0
	_tl_box.offset_left = 14
	_tl_box.offset_top = 14
	_tl_box.offset_right = 280
	_tl_box.offset_bottom = 110
	_tl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tl_box.add_theme_constant_override("separation", 5)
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
	_room_lbl = Label.new()
	_room_lbl.text = "#0 Lobby"
	_room_lbl.add_theme_font_size_override("font_size", 11)
	c2h.add_child(_room_lbl)
	var s1 := Label.new()
	s1.text = "|"
	s1.add_theme_font_size_override("font_size", 11)
	s1.add_theme_color_override("font_color", UiTheme.COL_TERTIARY)
	c2h.add_child(s1)
	_online_lbl = Label.new()
	_online_lbl.text = "在线 1"
	_online_lbl.add_theme_font_size_override("font_size", 11)
	_online_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	c2h.add_child(_online_lbl)
	var s2 := Label.new()
	s2.text = "|"
	s2.add_theme_font_size_override("font_size", 11)
	s2.add_theme_color_override("font_color", UiTheme.COL_TERTIARY)
	c2h.add_child(s2)
	_rtt_lbl = Label.new()
	_rtt_lbl.text = "-- ms"
	_rtt_lbl.add_theme_font_size_override("font_size", 11)
	_rtt_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	c2h.add_child(_rtt_lbl)

	# 2. Crosshair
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

	# 4. Bottom-Left Floating Fading Chat Bubbles + Auto-Hide Desktop Compose Bar
	_chat_box = VBoxContainer.new()
	_chat_box.anchor_left = 0.0
	_chat_box.anchor_right = 0.0
	_chat_box.anchor_top = 1.0
	_chat_box.anchor_bottom = 1.0
	_chat_box.offset_left = 14
	_chat_box.offset_right = 400
	_chat_box.offset_top = -300
	_chat_box.offset_bottom = -14
	_chat_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_box.add_theme_constant_override("separation", 6)
	add_child(_chat_box)

	_chat_bubbles_scroll = ScrollContainer.new()
	_chat_bubbles_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_bubbles_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_bubbles_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chat_bubbles_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_chat_bubbles_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_box.add_child(_chat_bubbles_scroll)

	_chat_bubbles_box = VBoxContainer.new()
	_chat_bubbles_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_bubbles_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_bubbles_box.alignment = BoxContainer.ALIGNMENT_END
	_chat_bubbles_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_bubbles_box.add_theme_constant_override("separation", 6)
	_chat_bubbles_scroll.add_child(_chat_bubbles_box)

	_chat_input_row = HBoxContainer.new()
	_chat_input_row.add_theme_constant_override("separation", 6)
	_chat_input_row.visible = false
	_chat_box.add_child(_chat_input_row)

	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "输入聊天消息，Enter 发送，ESC 取消..."
	_chat_input.max_length = 500
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.text_submitted.connect(_on_chat_submitted)
	_chat_input.focus_entered.connect(_emit_blocking)
	_chat_input.focus_exited.connect(func() -> void: call_deferred("_on_chat_focus_lost"))
	_chat_input_row.add_child(_chat_input)

	_chat_send_btn = Button.new()
	_chat_send_btn.text = "发送"
	_chat_send_btn.focus_mode = Control.FOCUS_NONE
	UiTheme.style_primary_button(_chat_send_btn)
	_chat_send_btn.pressed.connect(func() -> void: await _on_chat_submitted(_chat_input.text))
	_chat_input_row.add_child(_chat_send_btn)

	# 5. Tab Player List Overlay
	_tab_panel = PanelContainer.new()
	_tab_panel.anchor_left = 0.5
	_tab_panel.anchor_right = 0.5
	_tab_panel.anchor_top = 0.0
	_tab_panel.anchor_bottom = 0.0
	_tab_panel.offset_left = -235
	_tab_panel.offset_right = 235
	_tab_panel.offset_top = 22
	_tab_panel.offset_bottom = 330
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
	_tab_sub_lbl.text = "#0"
	_tab_sub_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	th.add_child(_tab_sub_lbl)
	_tab_players_list = ItemList.new()
	_tab_players_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tv.add_child(_tab_players_list)

	# 5b. Top-Center USD World Progress Banner
	_usd_banner = PanelContainer.new()
	_usd_banner.anchor_left = 0.5
	_usd_banner.anchor_right = 0.5
	_usd_banner.anchor_top = 0.0
	_usd_banner.anchor_bottom = 0.0
	_usd_banner.offset_left = -220
	_usd_banner.offset_right = 220
	_usd_banner.offset_top = 14
	_usd_banner.offset_bottom = 68
	_usd_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_usd_banner.visible = false
	UiTheme.style_panel(_usd_banner, UiTheme.COL_HUD, UiTheme.COL_ACCENT, 10, 12, 8)
	add_child(_usd_banner)
	var uv := VBoxContainer.new()
	uv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uv.add_theme_constant_override("separation", 5)
	_usd_banner.add_child(uv)
	_usd_banner_lbl = Label.new()
	_usd_banner_lbl.text = ""
	_usd_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_usd_banner_lbl.add_theme_font_size_override("font_size", 12)
	_usd_banner_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uv.add_child(_usd_banner_lbl)
	_usd_banner_bar = ProgressBar.new()
	_usd_banner_bar.min_value = 0.0
	_usd_banner_bar.max_value = 100.0
	_usd_banner_bar.value = 0.0
	_usd_banner_bar.show_percentage = false
	_usd_banner_bar.custom_minimum_size = Vector2(0, 6)
	_usd_banner_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uv.add_child(_usd_banner_bar)

	# 6. Top-Right Mic Status & Incoming DM Toast
	_tr_box = VBoxContainer.new()
	_tr_box.anchor_left = 1.0
	_tr_box.anchor_right = 1.0
	_tr_box.anchor_top = 0.0
	_tr_box.anchor_bottom = 0.0
	_tr_box.offset_left = -310
	_tr_box.offset_right = -14
	_tr_box.offset_top = 14
	_tr_box.offset_bottom = 170
	_tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tr_box.add_theme_constant_override("separation", 6)
	add_child(_tr_box)

	_mic_panel = PanelContainer.new()
	_mic_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_mic_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiTheme.style_panel(_mic_panel, UiTheme.COL_HUD, UiTheme.COL_BORDER, 8, 11, 5)
	_tr_box.add_child(_mic_panel)
	var mh := HBoxContainer.new()
	mh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mh.add_theme_constant_override("separation", 7)
	_mic_panel.add_child(mh)
	_mic_dot = UiTheme.make_status_dot(8, UiTheme.COL_STATUS_OFFLINE)
	_mic_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mh.add_child(_mic_dot)
	_mic_lbl = Label.new()
	_mic_lbl.text = "麦克风已关 [V]"
	_mic_lbl.add_theme_font_size_override("font_size", 11)
	_mic_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	mh.add_child(_mic_lbl)

	_dm_toast_panel = PanelContainer.new()
	_dm_toast_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dm_toast_panel.visible = false
	UiTheme.style_panel(_dm_toast_panel, UiTheme.COL_HUD, UiTheme.COL_ACCENT, 10, 12, 8)
	_tr_box.add_child(_dm_toast_panel)
	var dtv := VBoxContainer.new()
	dtv.add_theme_constant_override("separation", 4)
	_dm_toast_panel.add_child(dtv)
	var dth := HBoxContainer.new()
	dtv.add_child(dth)
	_dm_toast_title = Label.new()
	_dm_toast_title.text = "新私信"
	_dm_toast_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dm_toast_title.add_theme_font_size_override("font_size", 12)
	_dm_toast_title.add_theme_color_override("font_color", Color("#7cc0ff"))
	dth.add_child(_dm_toast_title)
	var dm_open_btn := Button.new()
	dm_open_btn.text = "查看"
	dm_open_btn.focus_mode = Control.FOCUS_NONE
	dm_open_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_primary_button(dm_open_btn)
	dm_open_btn.pressed.connect(func() -> void:
		_dm_toast_panel.visible = false
		if not _dm_toast_peer_uuid.is_empty():
			open_dm_requested.emit(_dm_toast_peer_uuid, _dm_toast_peer_name, _dm_toast_server_id)
	)
	dth.add_child(dm_open_btn)
	_dm_toast_body = Label.new()
	_dm_toast_body.text = ""
	_dm_toast_body.add_theme_font_size_override("font_size", 12)
	_dm_toast_body.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	dtv.add_child(_dm_toast_body)

	# 7. Bot Overlays (Top Bar & ASR Panel)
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
	UiTheme.style_panel(_bot_bar, UiTheme.COL_HUD, UiTheme.COL_BORDER_STRONG, 10, 10, 6)
	add_child(_bot_bar)

	var b_hbox := HBoxContainer.new()
	b_hbox.add_theme_constant_override("separation", 8)
	_bot_bar.add_child(b_hbox)

	_bot_bar_dot = UiTheme.make_status_dot(9, UiTheme.COL_GREEN)
	b_hbox.add_child(_bot_bar_dot)

	_bot_bar_lbl = Label.new()
	_bot_bar_lbl.text = "AI 托管中 · 127.0.0.1:25600"
	_bot_bar_lbl.add_theme_font_size_override("font_size", 12)
	b_hbox.add_child(_bot_bar_lbl)

	_bot_takeover_btn = Button.new()
	_bot_takeover_btn.text = "人工接管"
	_bot_takeover_btn.focus_mode = Control.FOCUS_NONE
	_bot_takeover_btn.add_theme_font_size_override("font_size", 11)
	_bot_takeover_btn.pressed.connect(_on_bot_takeover_pressed)
	b_hbox.add_child(_bot_takeover_btn)

	_bot_disconnect_btn = Button.new()
	_bot_disconnect_btn.text = "离开房间"
	_bot_disconnect_btn.focus_mode = Control.FOCUS_NONE
	_bot_disconnect_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_hud_danger_button(_bot_disconnect_btn)
	_bot_disconnect_btn.pressed.connect(_on_leave_room_pressed)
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
	a_clr.focus_mode = Control.FOCUS_NONE
	a_clr.add_theme_font_size_override("font_size", 11)
	a_clr.pressed.connect(_on_asr_clear_pressed)
	a_hdr.add_child(a_clr)
	_asr_collapse_btn = Button.new()
	_asr_collapse_btn.text = "收起"
	_asr_collapse_btn.focus_mode = Control.FOCUS_NONE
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


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	state.players_changed.connect(_refresh_all)
	state.room_switched.connect(func(_e: Dictionary) -> void: _refresh_all())
	state.pong_received.connect(func(_r: int) -> void: _refresh_top_stats())
	state.chat_received.connect(func(msg: Dictionary) -> void:
		var sender_name := str(msg.get("name", msg.get("playerName", "Player")))
		var text := str(msg.get("text", ""))
		var ts := int(msg.get("timestamp", 0))
		append_chat_message(sender_name, text, false, ts)
	)
	state.player_photo_received.connect(func(photo: Dictionary) -> void:
		var who := str(photo.get("name", "Player #%d" % int(photo.get("playerId", 0))))
		append_chat("📷 %s 分享了一张现场照片" % who)
	)
	state.server_error.connect(func(ev: Dictionary) -> void:
		append_chat("[服务端错误] %s" % str(ev.get("message", ev)))
	)
	state.dm_message_received.connect(_on_dm_toast)
	state.bot_status_updated.connect(_on_bot_status_updated)
	state.bot_asr_rms_received.connect(_on_bot_asr_rms)
	state.bot_asr_partial_received.connect(_on_bot_asr_partial)
	state.bot_asr_transcript_received.connect(_on_bot_asr_transcript)
	if state.has_signal("usd_world_status_changed"):
		state.usd_world_status_changed.connect(_refresh_usd_world_banner)
	_refresh_usd_world_banner()
	if not state.bot_status.is_empty():
		_on_bot_status_updated(state.bot_status)


func _refresh_usd_world_banner() -> void:
	if not is_inside_tree() or _usd_banner == null or _usd_banner_lbl == null or _usd_banner_bar == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		_usd_banner.visible = false
		return
	var phase := str(state.usd_world_phase)
	var text := str(state.usd_world_status_text)
	if phase.is_empty() or phase == "ready" or text.is_empty():
		_usd_banner.visible = false
		return
	_usd_banner_lbl.text = text
	var pct := float(state.usd_world_progress)
	_usd_banner_bar.visible = (phase != "error" and phase != "unsupported")
	_usd_banner_bar.value = pct
	_usd_banner_lbl.add_theme_color_override("font_color", Color("#ff9c96") if phase == "error" else (Color("#ffd599") if phase == "unsupported" else UiTheme.COL_TEXT))
	_usd_banner.visible = true


func _process(_delta: float) -> void:
	var now_ms := Time.get_ticks_msec()
	_update_chat_bubbles_fade(now_ms)
	if _dm_toast_panel != null and _dm_toast_panel.visible and _dm_toast_expire_msec > 0:
		if now_ms >= _dm_toast_expire_msec:
			_dm_toast_panel.visible = false
	if _mic_flash_expire_msec > 0 and now_ms >= _mic_flash_expire_msec:
		_mic_flash_expire_msec = 0
		_mic_flash_text = ""
		_refresh_mic_hud()


func _on_mic_state_changed(active: bool, is_muted: bool, vmode: String) -> void:
	if not active or is_muted:
		_mic_transmitting = false
	if visible and not _menu_open:
		_mic_flash_expire_msec = Time.get_ticks_msec() + 2200
		if vmode == "ptt":
			var ptt_on := world_ctrl != null and world_ctrl.voice_engine != null and bool(world_ctrl.voice_engine.ptt_pressed)
			_mic_flash_text = "正在说话 [V]" if (active and not is_muted and ptt_on) else "按键说话 [按住 V]"
		elif active and is_muted:
			_mic_flash_text = "麦克风已静音 [V]"
		elif active:
			_mic_flash_text = "麦克风已开启 [V]"
		else:
			_mic_flash_text = "麦克风已关闭 [V]"
	_refresh_mic_hud()


func _on_local_voice_activity(_rms: float, transmitting: bool) -> void:
	if _mic_transmitting != transmitting:
		_mic_transmitting = transmitting
		_refresh_mic_hud()


func _refresh_mic_hud() -> void:
	if _mic_panel == null or _mic_lbl == null or _mic_dot == null:
		return
	var ve: Node = world_ctrl.voice_engine if (world_ctrl != null and world_ctrl.voice_engine != null) else null
	var active := ve != null and bool(ve.mic_active)
	var is_muted := ve != null and bool(ve.muted)
	var vmode := str(ve.mode) if ve != null else "vad"
	var ptt_on := ve != null and bool(ve.ptt_pressed)
	var flashing := _mic_flash_expire_msec > Time.get_ticks_msec() and not _mic_flash_text.is_empty()

	var dot_col := UiTheme.COL_STATUS_OFFLINE
	var border_col := UiTheme.COL_BORDER
	var lbl_col := UiTheme.COL_MUTED
	var text := "麦克风已关 [V]"

	if active and not is_muted and (_mic_transmitting or (vmode == "ptt" and ptt_on)):
		dot_col = UiTheme.COL_GREEN
		border_col = Color(0.188, 0.820, 0.345, 0.65)
		lbl_col = Color("#b8ffca")
		text = "正在说话 [V]"
	elif active and not is_muted:
		if vmode == "ptt":
			dot_col = UiTheme.COL_ORANGE
			border_col = UiTheme.COL_BORDER_STRONG if flashing else UiTheme.COL_BORDER
			lbl_col = UiTheme.COL_TEXT if flashing else UiTheme.COL_MUTED
			text = _mic_flash_text if flashing else "按住 [V] 说话"
		else:
			dot_col = UiTheme.COL_STATUS_ONLINE
			border_col = Color(0.188, 0.820, 0.345, 0.55) if flashing else UiTheme.COL_BORDER_STRONG
			lbl_col = UiTheme.COL_TEXT
			text = _mic_flash_text if flashing else "麦克风已开 [V]"
	elif active and is_muted:
		dot_col = UiTheme.COL_ORANGE
		border_col = Color(1.0, 0.624, 0.039, 0.55) if flashing else UiTheme.COL_BORDER
		lbl_col = Color("#ffd599") if flashing else UiTheme.COL_MUTED
		text = _mic_flash_text if flashing else "麦克风已静音 [V]"
	else:
		dot_col = UiTheme.COL_STATUS_OFFLINE
		border_col = Color(1.0, 0.271, 0.227, 0.42) if flashing else UiTheme.COL_BORDER
		lbl_col = UiTheme.COL_TEXT if flashing else UiTheme.COL_MUTED
		text = _mic_flash_text if flashing else "麦克风已关 [V]"

	UiTheme.style_panel(_mic_dot, dot_col, Color.TRANSPARENT, 4, 0, 0)
	UiTheme.style_panel(_mic_panel, UiTheme.COL_HUD, border_col, 8, 11, 5)
	_mic_lbl.text = text
	_mic_lbl.add_theme_color_override("font_color", lbl_col)


func _is_text_input_focused() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


func _input(event: InputEvent) -> void:
	if not visible or not is_inside_tree():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and _chat_compose_open and not _menu_open and not _quick_panel_open:
			if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
				if not _is_point_in_interactive_hud(mb.position):
					_close_chat_compose(true)
					get_viewport().set_input_as_handled()
					return
	if event is InputEventKey:
		var k := event as InputEventKey
		var text_focused := _is_text_input_focused()
		if k.keycode == KEY_TAB and not text_focused and not _menu_open and not _quick_panel_open and not _chat_compose_open:
			if k.pressed and not k.echo:
				_tab_panel.visible = true
				_refresh_all()
				get_viewport().set_input_as_handled()
			elif not k.pressed:
				_tab_panel.visible = false
				get_viewport().set_input_as_handled()
			return
		if not k.pressed or k.echo:
			return
		if k.keycode == KEY_ESCAPE:
			if _chat_compose_open or (_chat_input != null and _chat_input.has_focus()):
				_close_chat_compose(true)
				get_viewport().set_input_as_handled()
			elif _quick_panel_open and not text_focused:
				toggle_quick_panel_requested.emit()
				get_viewport().set_input_as_handled()
			elif not text_focused:
				toggle_menu_requested.emit()
				get_viewport().set_input_as_handled()
		elif k.keycode == KEY_E and not text_focused and not _chat_compose_open and not _menu_open:
			toggle_quick_panel_requested.emit()
			get_viewport().set_input_as_handled()
		elif k.keycode == KEY_T and not text_focused and not _menu_open and not _quick_panel_open:
			if not _is_xr_client_mode():
				_open_chat_compose()
				get_viewport().set_input_as_handled()


func _refresh_all() -> void:
	if not is_inside_tree():
		return
	_refresh_top_stats()
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	if _room_lbl != null:
		var rname := str(state.room_name) if not str(state.room_name).is_empty() else "Lobby"
		_room_lbl.text = "#%d %s" % [int(state.room_id), rname]
	if _tab_players_list != null:
		_tab_players_list.clear()
		var cnt := 0
		for pid in state.players.keys():
			cnt += 1
			var p: Dictionary = state.players[pid]
			var tag := "(我)" if int(pid) == int(state.local_player_id) else ""
			var role := "[房主] " if bool(p.get("isAdmin", false)) else ""
			_tab_players_list.add_item("%s%s %s · Seat #%d" % [role, str(p.get("name", "Player")), tag, int(p.get("seatIndex", 0))])
		if _tab_title_lbl != null:
			_tab_title_lbl.text = "房间玩家列表 (%d/%d)" % [cnt, int(state.room_max_players)]
		if _tab_sub_lbl != null:
			_tab_sub_lbl.text = "#%d" % int(state.room_id)


func _refresh_top_stats() -> void:
	if not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	if _coords_lbl != null:
		_coords_lbl.text = "Pos: %.2f, %.2f, %.2f" % [_local_coords.x, _local_coords.y, _local_coords.z]
	if state != null:
		if _online_lbl != null:
			_online_lbl.text = "在线 %d" % maxi(1, state.players.size())
		if _rtt_lbl != null:
			_rtt_lbl.text = ("%d ms" % int(state.rtt_ms)) if int(state.rtt_ms) >= 0 else "-- ms"


func _on_dm_toast(payload: Dictionary) -> void:
	var rec_val: Variant = payload.get("record", null)
	if typeof(rec_val) != TYPE_DICTIONARY:
		return
	var rec: Dictionary = rec_val
	if bool(rec.get("outgoing", false)):
		return
	_dm_toast_peer_uuid = AppStateScript.normalize_uuid_key(str(rec.get("peerUuid", "")))
	_dm_toast_peer_name = str(rec.get("fromName", "Friend"))
	_dm_toast_server_id = str(payload.get("serverId", rec.get("serverId", "")))
	if _dm_toast_title != null:
		_dm_toast_title.text = "来自 %s 的私信" % _dm_toast_peer_name
	if _dm_toast_body != null:
		_dm_toast_body.text = str(rec.get("text", ""))
	if _dm_toast_panel != null and not _menu_open:
		_dm_toast_panel.visible = true
		_dm_toast_expire_msec = Time.get_ticks_msec() + 6500


func _on_chat_submitted(text: String) -> void:
	var trimmed := text.strip_edges()
	if not trimmed.is_empty():
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			var resp: Dictionary = await client.send_chat(trimmed)
			if not is_inside_tree():
				return
			if bool(resp.get("ok", false)) and _chat_input != null:
				_chat_input.text = ""
	_close_chat_compose(true)


func _on_leave_room_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.leave_room()
		await client.get_connections()


func _on_bot_status_updated(st: Dictionary) -> void:
	if not is_inside_tree():
		return
	var active := bool(st.get("active", false))
	var takeover := bool(st.get("manualTakeover", false))
	var eff_addr := str(st.get("effectiveListenAddr", "127.0.0.1:25600"))
	var asr: Dictionary = st.get("asr", {}) if typeof(st.get("asr")) == TYPE_DICTIONARY else {}
	if _bot_bar != null:
		_bot_bar.visible = active
		if _bot_bar_dot != null:
			UiTheme.style_panel(_bot_bar_dot, UiTheme.COL_ORANGE if takeover else UiTheme.COL_GREEN, Color.TRANSPARENT, 5, 0, 0)
		if _bot_bar_lbl != null:
			_bot_bar_lbl.text = ("%s · %s" % ["人工接管中" if takeover else "AI 托管中", eff_addr])
		if _bot_takeover_btn != null:
			_bot_takeover_btn.text = "恢复 AI 托管" if takeover else "人工接管"
	if _asr_panel != null:
		_sync_asr_panel_visibility(active)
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
	await client.set_bot_takeover(not bool(state.bot_manual_takeover))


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


func _on_bot_asr_rms(ev: Dictionary) -> void:
	var rms := float(ev.get("rms", 0.0))
	var thresh := float(ev.get("threshold", 0.02))
	var voiced := bool(ev.get("voiced", false))
	var p_name := str(ev.get("name", ""))
	if _asr_rms_bar != null:
		_asr_rms_bar.value = clampf(rms * 500.0, 0.0, 100.0)
	if _asr_rms_lbl != null:
		_asr_rms_lbl.text = "%s%.4f (阈值 %.3f)" % [("%s: " % p_name) if voiced and not p_name.is_empty() else "", rms, thresh]


func _on_bot_asr_partial(p: Dictionary) -> void:
	if _asr_partial_lbl == null:
		return
	var txt := str(p.get("text", "")).strip_edges()
	_asr_partial_lbl.visible = not txt.is_empty()
	_asr_partial_lbl.text = "%s: %s..." % [str(p.get("playerName", "")), txt]


func _on_bot_asr_transcript(tr: Dictionary) -> void:
	var txt := str(tr.get("text", "")).strip_edges()
	if txt.is_empty():
		return
	if _asr_partial_lbl != null:
		_asr_partial_lbl.visible = false
	var line := "%s: %s" % [str(tr.get("playerName", "Player")), txt]
	_asr_transcript_lines.append(line)
	if _asr_transcript_lines.size() > 80:
		_asr_transcript_lines = _asr_transcript_lines.slice(_asr_transcript_lines.size() - 80)
	if _asr_log != null:
		_asr_log.text = "\n".join(_asr_transcript_lines)
