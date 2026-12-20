class_name BrowserChromeUi
extends Control

## Single-tab shared browser UI chrome reused across Desktop 3D world panel,
## Windows OpenXR overlay, and Android/Quest OpenXR overlay.
## - Clean PICO-inspired monochrome translucent glass styling (no loud colored pills)
## - Top address bar: Back, Forward, Reload, URL LineEdit (Enter to go),
##   Controller badge / Take Control, Bring-to-Front ("放到面前"), Close
## - Full-size WebView with overlay controls that never displace the page
## - Bottom video control bar (shown when has_video == true): Play/Pause, synced seek slider
##   or LIVE badge, and smoothly draggable 10%-stepped local volume popup.

const UiTheme = preload("res://src/ui/UiTheme.gd")
const BrowserSyncControllerScript = preload("res://src/browser/BrowserSyncController.gd")
const NativeWebViewAdapterScript = preload("res://src/browser/NativeWebViewAdapter.gd")

const TOP_BAR_HEIGHT: float = 56.0
const BOTTOM_BAR_HEIGHT: float = 52.0
const CONTROLS_IDLE_SEC := 3.0
const CONTROLS_FADE_SEC := 0.14
const TOP_ENTER_PX := 16.0
const TOP_LEAVE_PX := 40.0

const DESKTOP_DRAG_THRESHOLD_PX := 12.0

enum WebDrag { IDLE, PENDING, SCROLL, NATIVE }

const COL_GLASS_BAR := Color(0.075, 0.082, 0.098, 0.90)
const COL_GLASS_POPUP := Color(0.085, 0.092, 0.110, 0.94)
const COL_GLASS_BORDER := Color(1.0, 1.0, 1.0, 0.14)
const COL_GLASS_BTN := Color(1.0, 1.0, 1.0, 0.07)
const COL_GLASS_BTN_HOVER := Color(1.0, 1.0, 1.0, 0.16)
const COL_GLASS_BTN_ACTIVE := Color(1.0, 1.0, 1.0, 0.22)
const COL_GLASS_BTN_BORDER := Color(1.0, 1.0, 1.0, 0.16)
const COL_GLASS_BTN_BORDER_ACTIVE := Color(1.0, 1.0, 1.0, 0.38)
const COL_TEXT_PRIMARY := Color(0.96, 0.97, 0.99, 1.0)
const COL_TEXT_SECONDARY := Color(0.76, 0.79, 0.84, 1.0)
const COL_TEXT_MUTED := Color(0.56, 0.59, 0.65, 1.0)

signal back_pressed()
signal forward_pressed()
signal reload_pressed()
signal url_submitted(raw_url: String)
signal take_control_pressed()
signal recenter_pressed()
signal cinema_dock_pressed()
signal fullscreen_pressed()
signal close_pressed()
signal play_pause_pressed(want_playing: bool)
signal seek_requested(position_sec: float)
signal local_volume_changed(percent: int)
signal web_pointer_event(kind: int, x_px: float, y_px: float, button: int, wheel_y: float)
signal web_scroll_requested(pixel: Vector2, delta: Vector2)
signal web_key_event(keycode: int, unicode: int, pressed: bool)
signal focus_state_changed(has_text_or_web_focus: bool)
signal title_bar_dragged(delta: Vector2)
signal layout_changed()

var xr_transparent_content: bool = true
var web_pixel_size: Vector2i = Vector2i(1920, 1080)

var _bars: VBoxContainer
var _idle_timer: Timer
var _fade: Tween
var _controls_shown := true
var _at_top := false
var _pointer_down := false
var _wake_click := false
var _desktop_mode := false
var _web_drag := WebDrag.IDLE
var _web_press_pixel := Vector2.ZERO
var _web_last_pixel := Vector2.ZERO
var _desktop_fullscreen := false
var _fullscreen_btn: Button
var _top_bar: PanelContainer = null
var _back_btn: Button = null
var _fwd_btn: Button = null
var _reload_btn: Button = null
var _url_edit: LineEdit = null
var _controller_btn: Button = null
var _recenter_btn: Button = null
var _cinema_btn: Button
var _cinema_available := false
var _cinema_docked := false
var _close_btn: Button = null

var _web_slot: Control = null
var _web_bg: ColorRect = null
var _web_tex_rect: TextureRect = null
var _web_placeholder: CenterContainer = null
var _web_placeholder_lbl: Label = null

var _bottom_bar: PanelContainer = null
var _play_pause_btn: Button = null
var _live_badge: PanelContainer = null
var _live_spacer: Control = null
var _time_lbl: Label = null
var _seek_slider: HSlider = null
var _volume_btn: Button = null

var _volume_popup: PanelContainer = null
var _volume_mute_btn: Button = null
var _volume_slider: HSlider = null
var _volume_pct_lbl: Label = null

var _has_video: bool = false
var _is_live: bool = false
var _is_playing: bool = false
var _duration_sec: float = 0.0
var _current_sec: float = 0.0
var _scrubbing_seek: bool = false
var _local_volume_percent: int = BrowserSyncControllerScript.DEFAULT_VOLUME_PERCENT
var _pre_mute_volume_percent: int = BrowserSyncControllerScript.DEFAULT_VOLUME_PERCENT
var _current_url: String = ""
var _is_loading: bool = false
var _has_web_surface: bool = false
var _dragging_title: bool = false
var _drag_last_global: Vector2 = Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.build_dark_theme()
	mouse_filter = Control.MOUSE_FILTER_PASS
	_build_ui()
	set_xr_transparent_content(xr_transparent_content)
	resized.connect(_on_layout_changed)
	_idle_timer = Timer.new()
	_idle_timer.one_shot = true
	_idle_timer.wait_time = CONTROLS_IDLE_SEC
	_idle_timer.timeout.connect(_hide_controls)
	add_child(_idle_timer)


func set_display_mode(desktop: bool, fullscreen: bool) -> void:
	_desktop_mode = desktop
	_desktop_fullscreen = fullscreen
	_fullscreen_btn.visible = desktop
	_fullscreen_btn.text = "退出全屏" if fullscreen else "全屏"
	_fullscreen_btn.tooltip_text = "返回 3D 浏览器（Esc）" if fullscreen else "在游戏窗口内全屏播放"
	set_cinema_mode(_cinema_available, _cinema_docked)
	reset_controls()


func set_cinema_mode(available: bool, docked: bool) -> void:
	_cinema_available = available
	_cinema_docked = docked
	_cinema_btn.visible = available and not _desktop_fullscreen
	_cinema_btn.text = "弹出浮窗" if docked else "贴合银幕"
	_recenter_btn.visible = not docked and not _desktop_fullscreen


func reset_controls() -> void:
	cancel_web_drag()
	_pointer_down = false
	_at_top = false
	_wake_click = false
	_scrubbing_seek = false
	hide_volume_popup()
	_show_controls()


func pointer_exited() -> void:
	_at_top = false
	cancel_web_drag()


func cancel_web_drag() -> void:
	if _web_drag == WebDrag.IDLE:
		return
	_end_web_press(true)
	_pointer_down = false
	_wake_click = false
	_show_controls()


func _begin_web_press(pixel: Vector2) -> void:
	# Delay mouse-down until the axis is known. Chromium starts selecting on the first held move.
	_web_press_pixel = pixel
	_web_last_pixel = pixel
	_web_drag = WebDrag.PENDING


func _move_web_press(pixel: Vector2) -> void:
	if _web_drag == WebDrag.PENDING:
		var travel := (pixel - _web_press_pixel).abs()
		if maxf(travel.x, travel.y) < DESKTOP_DRAG_THRESHOLD_PX:
			return
		if travel.y >= travel.x:
			_web_drag = WebDrag.SCROLL
		elif _wake_click:
			return
		else:
			_web_drag = WebDrag.NATIVE
			_emit_web_left(NativeWebViewAdapterScript.POINTER_DOWN, _web_press_pixel)

	if _web_drag == WebDrag.SCROLL:
		# Anchor the wheel over the original scroll container, even if the cursor crosses another one.
		var delta := _web_last_pixel.y - pixel.y
		if not is_zero_approx(delta):
			web_scroll_requested.emit(_web_press_pixel, Vector2(0.0, delta))
	elif _web_drag == WebDrag.NATIVE:
		_emit_web_left(NativeWebViewAdapterScript.POINTER_MOVE, pixel)
	_web_last_pixel = pixel


func _end_web_press(canceled: bool) -> void:
	if _web_drag == WebDrag.PENDING and not canceled:
		_emit_web_left(NativeWebViewAdapterScript.POINTER_DOWN, _web_press_pixel)
		_emit_web_left(NativeWebViewAdapterScript.POINTER_UP, _web_press_pixel)
	elif _web_drag == WebDrag.NATIVE:
		_emit_web_left(NativeWebViewAdapterScript.POINTER_UP, _web_last_pixel)
	_web_drag = WebDrag.IDLE


func _emit_web_left(kind: int, pixel: Vector2) -> void:
	web_pointer_event.emit(kind, pixel.x, pixel.y, NativeWebViewAdapterScript.BUTTON_LEFT, 0.0)


func _show_controls() -> void:
	if not _controls_shown:
		_controls_shown = true
		_fade_bars(1.0)
	if _pointer_down or is_url_focused():
		_idle_timer.stop()
	else:
		_idle_timer.start()


func _hide_controls() -> void:
	if _pointer_down or is_url_focused():
		return
	_controls_shown = false
	_scrubbing_seek = false
	hide_volume_popup()
	_fade_bars(0.0)


func _fade_bars(alpha: float) -> void:
	if _fade != null:
		_fade.kill()
	_fade = create_tween()
	if alpha > 0.0:
		# Let the original press reach the page before placing controls over it.
		_fade.tween_callback(_bars.show)
	_fade.tween_property(_bars, "modulate:a", alpha, CONTROLS_FADE_SEC).set_trans(Tween.TRANS_SINE)
	if alpha == 0.0:
		_fade.tween_callback(_bars.hide)


func _input(event: InputEvent) -> void:
	# Observe input in the shared SubViewport before buttons and sliders consume it.
	if event is InputEventMouseMotion:
		var threshold := TOP_LEAVE_PX if _at_top else TOP_ENTER_PX
		var at_top: bool = event.position.y <= threshold and Rect2(Vector2.ZERO, size).has_point(event.position)
		if at_top and not _at_top:
			_show_controls()
		_at_top = at_top
		if _wake_click:
			_move_web_press(_slot_pos_to_web_pixel(event.position, _web_slot.size))
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_pointer_down = event.pressed
			if event.pressed:
				_wake_click = _desktop_fullscreen and not _controls_shown
				if is_url_focused() and event.position.y >= _top_bar.size.y:
					_url_edit.release_focus()
			if _wake_click:
				# A tap only reveals the bars, but a vertical drag can still scroll.
				if event.pressed:
					_begin_web_press(_slot_pos_to_web_pixel(event.position, _web_slot.size))
				else:
					_end_web_press(true)
					_wake_click = false
				get_viewport().set_input_as_handled()
		_show_controls()
	elif event is InputEventPanGesture:
		_show_controls()


static func _style_mono_btn(btn: Button, active: bool = false) -> void:
	if btn == null:
		return
	var norm := UiTheme.make_flat_box(
		COL_GLASS_BTN_ACTIVE if active else COL_GLASS_BTN,
		COL_GLASS_BTN_BORDER_ACTIVE if active else COL_GLASS_BTN_BORDER,
		10, 10, 5, 1
	)
	var hov := UiTheme.make_flat_box(
		Color(1.0, 1.0, 1.0, 0.26) if active else COL_GLASS_BTN_HOVER,
		Color(1.0, 1.0, 1.0, 0.45),
		10, 10, 5, 1
	)
	var dis := UiTheme.make_flat_box(
		Color(1.0, 1.0, 1.0, 0.03),
		Color(1.0, 1.0, 1.0, 0.07),
		10, 10, 5, 1
	)
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", hov)
	btn.add_theme_stylebox_override("hover_pressed", hov)
	btn.add_theme_stylebox_override("disabled", dis)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", COL_TEXT_PRIMARY if active else COL_TEXT_SECONDARY)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	btn.add_theme_color_override("font_disabled_color", COL_TEXT_MUTED)


static func _style_mono_slider(sl: HSlider) -> void:
	if sl == null:
		return
	var rail := UiTheme.make_flat_box(Color(1.0, 1.0, 1.0, 0.16), Color.TRANSPARENT, 4, 0, 3, 0)
	var fill := UiTheme.make_flat_box(Color(1.0, 1.0, 1.0, 0.82), Color.TRANSPARENT, 4, 0, 3, 0)
	var fill_hov := UiTheme.make_flat_box(Color.WHITE, Color.TRANSPARENT, 4, 0, 3, 0)
	sl.add_theme_stylebox_override("slider", rail)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill_hov)


func _build_ui() -> void:
	_bars = VBoxContainer.new()
	_bars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bars.add_theme_constant_override("separation", 0)
	_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# --- Top Address Bar (clean PICO monochrome glass) ---
	_top_bar = PanelContainer.new()
	_top_bar.custom_minimum_size = Vector2(0, TOP_BAR_HEIGHT)
	_top_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	UiTheme.style_panel(_top_bar, COL_GLASS_BAR, COL_GLASS_BORDER, 14, 12, 8)
	_top_bar.gui_input.connect(_on_top_bar_gui_input)
	_bars.add_child(_top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 6)
	_top_bar.add_child(top_h)

	_back_btn = _make_nav_btn("◀", "后退")
	_back_btn.disabled = true
	_back_btn.pressed.connect(func() -> void: back_pressed.emit())
	top_h.add_child(_back_btn)

	_fwd_btn = _make_nav_btn("▶", "前进")
	_fwd_btn.disabled = true
	_fwd_btn.pressed.connect(func() -> void: forward_pressed.emit())
	top_h.add_child(_fwd_btn)

	_reload_btn = _make_nav_btn("↻", "刷新")
	_reload_btn.pressed.connect(func() -> void: reload_pressed.emit())
	top_h.add_child(_reload_btn)

	_url_edit = LineEdit.new()
	_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_edit.custom_minimum_size = Vector2(240, 36)
	_url_edit.placeholder_text = "输入网址（如 bilibili.com），回车访问..."
	_url_edit.select_all_on_focus = true
	_url_edit.add_theme_font_size_override("font_size", 14)
	_url_edit.add_theme_stylebox_override("normal", UiTheme.make_flat_box(Color(1.0, 1.0, 1.0, 0.06), COL_GLASS_BORDER, 10, 12, 6, 1))
	_url_edit.add_theme_stylebox_override("focus", UiTheme.make_flat_box(Color(1.0, 1.0, 1.0, 0.11), Color(1.0, 1.0, 1.0, 0.36), 10, 12, 6, 1))
	_url_edit.add_theme_color_override("font_color", COL_TEXT_PRIMARY)
	_url_edit.add_theme_color_override("font_placeholder_color", COL_TEXT_MUTED)
	_url_edit.text_submitted.connect(_on_url_text_submitted)
	_url_edit.focus_entered.connect(func() -> void:
		_show_controls()
		focus_state_changed.emit(true)
	)
	_url_edit.focus_exited.connect(_on_url_focus_exited)
	top_h.add_child(_url_edit)

	_controller_btn = Button.new()
	_controller_btn.text = "接管控制"
	_controller_btn.custom_minimum_size = Vector2(118, 36)
	_controller_btn.add_theme_font_size_override("font_size", 12)
	_style_mono_btn(_controller_btn, false)
	_controller_btn.pressed.connect(func() -> void: take_control_pressed.emit())
	top_h.add_child(_controller_btn)

	_recenter_btn = Button.new()
	_recenter_btn.text = "放到面前"
	_recenter_btn.tooltip_text = "将 3D 浏览器移动到当前视野正前方"
	_recenter_btn.custom_minimum_size = Vector2(82, 36)
	_recenter_btn.add_theme_font_size_override("font_size", 12)
	_style_mono_btn(_recenter_btn, false)
	_recenter_btn.pressed.connect(func() -> void: recenter_pressed.emit())
	top_h.add_child(_recenter_btn)

	_cinema_btn = Button.new()
	_cinema_btn.custom_minimum_size = Vector2(82, 36)
	_cinema_btn.add_theme_font_size_override("font_size", 12)
	_style_mono_btn(_cinema_btn)
	_cinema_btn.visible = false
	_cinema_btn.pressed.connect(func() -> void: cinema_dock_pressed.emit())
	top_h.add_child(_cinema_btn)

	_fullscreen_btn = Button.new()
	_fullscreen_btn.custom_minimum_size = Vector2(82, 36)
	_fullscreen_btn.add_theme_font_size_override("font_size", 12)
	_style_mono_btn(_fullscreen_btn)
	_fullscreen_btn.pressed.connect(func() -> void: fullscreen_pressed.emit())
	top_h.add_child(_fullscreen_btn)

	_close_btn = Button.new()
	_close_btn.text = "✕"
	_close_btn.tooltip_text = "关闭浏览器"
	_close_btn.custom_minimum_size = Vector2(38, 36)
	_close_btn.add_theme_font_size_override("font_size", 14)
	_style_mono_btn(_close_btn, false)
	_close_btn.pressed.connect(func() -> void: close_pressed.emit())
	top_h.add_child(_close_btn)

	# --- Middle Web Content Slot ---
	_web_slot = Control.new()
	_web_slot.name = "WebContentSlot"
	_web_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_web_slot.clip_contents = true
	_web_slot.mouse_filter = Control.MOUSE_FILTER_STOP
	_web_slot.focus_mode = Control.FOCUS_CLICK
	_web_slot.gui_input.connect(_on_web_slot_gui_input)
	_web_slot.focus_entered.connect(func() -> void: focus_state_changed.emit(true))
	_web_slot.focus_exited.connect(func() -> void: focus_state_changed.emit(has_any_input_focus()))
	_web_slot.resized.connect(_on_layout_changed)
	add_child(_web_slot)
	add_child(_bars)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bars.add_child(spacer)

	_web_bg = ColorRect.new()
	_web_bg.color = Color(0.05, 0.06, 0.08, 1.0)
	_web_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_web_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_web_slot.add_child(_web_bg)

	_web_tex_rect = TextureRect.new()
	_web_tex_rect.name = "WebTextureRect"
	_web_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_web_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_web_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_web_tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_web_slot.add_child(_web_tex_rect)

	_web_placeholder = CenterContainer.new()
	_web_placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_web_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_web_slot.add_child(_web_placeholder)

	_web_placeholder_lbl = Label.new()
	_web_placeholder_lbl.text = "正在初始化房间共享浏览器..."
	_web_placeholder_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_web_placeholder_lbl.add_theme_font_size_override("font_size", 16)
	_web_placeholder_lbl.add_theme_color_override("font_color", COL_TEXT_SECONDARY)
	_web_placeholder.add_child(_web_placeholder_lbl)

	# --- Bottom Video Control Bar (shown only when has_video == true) ---
	_bottom_bar = PanelContainer.new()
	_bottom_bar.custom_minimum_size = Vector2(0, BOTTOM_BAR_HEIGHT)
	_bottom_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_bottom_bar.visible = false
	UiTheme.style_panel(_bottom_bar, COL_GLASS_BAR, COL_GLASS_BORDER, 14, 12, 8)
	_bars.add_child(_bottom_bar)

	var bot_h := HBoxContainer.new()
	bot_h.add_theme_constant_override("separation", 10)
	_bottom_bar.add_child(bot_h)

	_play_pause_btn = Button.new()
	_play_pause_btn.text = "▶ 播放"
	_play_pause_btn.custom_minimum_size = Vector2(88, 34)
	_play_pause_btn.add_theme_font_size_override("font_size", 13)
	_style_mono_btn(_play_pause_btn, true)
	_play_pause_btn.pressed.connect(_on_play_pause_pressed)
	bot_h.add_child(_play_pause_btn)

	_live_badge = PanelContainer.new()
	_live_badge.visible = false
	UiTheme.style_panel(_live_badge, Color(1.0, 1.0, 1.0, 0.12), Color(1.0, 1.0, 1.0, 0.28), 10, 10, 4)
	var live_lbl := Label.new()
	live_lbl.text = "● LIVE 直播中 · 免进度同步"
	live_lbl.add_theme_font_size_override("font_size", 12)
	live_lbl.add_theme_color_override("font_color", COL_TEXT_PRIMARY)
	_live_badge.add_child(live_lbl)
	bot_h.add_child(_live_badge)

	_live_spacer = Control.new()
	_live_spacer.visible = false
	_live_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot_h.add_child(_live_spacer)

	_time_lbl = Label.new()
	_time_lbl.text = "00:00 / 00:00"
	_time_lbl.custom_minimum_size = Vector2(104, 0)
	_time_lbl.add_theme_font_size_override("font_size", 12)
	_time_lbl.add_theme_color_override("font_color", COL_TEXT_PRIMARY)
	bot_h.add_child(_time_lbl)

	_seek_slider = HSlider.new()
	_seek_slider.min_value = 0.0
	_seek_slider.max_value = 100.0
	_seek_slider.step = 0.5
	_seek_slider.scrollable = false
	_seek_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seek_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_mono_slider(_seek_slider)
	_seek_slider.drag_started.connect(func() -> void: _scrubbing_seek = true)
	_seek_slider.drag_ended.connect(_on_seek_drag_ended)
	_seek_slider.value_changed.connect(_on_seek_value_changed)
	bot_h.add_child(_seek_slider)

	_volume_btn = Button.new()
	_volume_btn.text = "🔊 70%"
	_volume_btn.tooltip_text = "本地网页音量（10% 步进，不同步给他人）"
	_volume_btn.custom_minimum_size = Vector2(88, 34)
	_volume_btn.add_theme_font_size_override("font_size", 12)
	_style_mono_btn(_volume_btn, false)
	_volume_btn.pressed.connect(_toggle_volume_popup)
	bot_h.add_child(_volume_btn)

	# --- Floating Local Volume Popup (smoothly draggable 10%-stepped slider) ---
	_volume_popup = PanelContainer.new()
	_volume_popup.name = "LocalVolumePopup"
	_volume_popup.visible = false
	_volume_popup.z_index = 20
	_volume_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	UiTheme.style_panel(_volume_popup, COL_GLASS_POPUP, Color(1.0, 1.0, 1.0, 0.22), 14, 14, 10)
	_volume_popup.anchor_left = 1.0
	_volume_popup.anchor_right = 1.0
	_volume_popup.anchor_top = 1.0
	_volume_popup.anchor_bottom = 1.0
	_volume_popup.offset_left = -300
	_volume_popup.offset_right = -12
	_volume_popup.offset_top = -(BOTTOM_BAR_HEIGHT + 84)
	_volume_popup.offset_bottom = -(BOTTOM_BAR_HEIGHT + 8)
	add_child(_volume_popup)

	var vp_v := VBoxContainer.new()
	vp_v.add_theme_constant_override("separation", 8)
	_volume_popup.add_child(vp_v)

	var vp_hdr := HBoxContainer.new()
	vp_v.add_child(vp_hdr)
	var vp_title := Label.new()
	vp_title.text = "本地网页音量 (仅自己生效)"
	vp_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_title.add_theme_font_size_override("font_size", 11)
	vp_title.add_theme_color_override("font_color", COL_TEXT_SECONDARY)
	vp_hdr.add_child(vp_title)

	_volume_pct_lbl = Label.new()
	_volume_pct_lbl.text = "70%"
	_volume_pct_lbl.add_theme_font_size_override("font_size", 12)
	_volume_pct_lbl.add_theme_color_override("font_color", COL_TEXT_PRIMARY)
	vp_hdr.add_child(_volume_pct_lbl)

	var vp_row := HBoxContainer.new()
	vp_row.add_theme_constant_override("separation", 8)
	vp_v.add_child(vp_row)

	_volume_mute_btn = Button.new()
	_volume_mute_btn.text = "静音"
	_volume_mute_btn.custom_minimum_size = Vector2(54, 30)
	_volume_mute_btn.add_theme_font_size_override("font_size", 11)
	_style_mono_btn(_volume_mute_btn, false)
	_volume_mute_btn.pressed.connect(_on_mute_shortcut_pressed)
	vp_row.add_child(_volume_mute_btn)

	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = float(BrowserSyncControllerScript.VOLUME_STEP_PERCENT)
	_volume_slider.value = float(_local_volume_percent)
	_volume_slider.tick_count = 11
	_volume_slider.ticks_on_borders = true
	_volume_slider.scrollable = true
	_volume_slider.custom_minimum_size = Vector2(180, 26)
	_volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_mono_slider(_volume_slider)
	_volume_slider.value_changed.connect(_on_volume_slider_changed)
	vp_row.add_child(_volume_slider)


func _make_nav_btn(lbl: String, tip: String) -> Button:
	var btn := Button.new()
	btn.text = lbl
	btn.tooltip_text = tip
	btn.custom_minimum_size = Vector2(36, 36)
	btn.add_theme_font_size_override("font_size", 14)
	_style_mono_btn(btn, false)
	return btn


func set_xr_transparent_content(transparent_mode: bool) -> void:
	xr_transparent_content = transparent_mode
	if _web_bg != null:
		_web_bg.visible = not transparent_mode
	if _web_tex_rect != null:
		_web_tex_rect.visible = not transparent_mode
	_update_placeholder_visibility()


func set_web_surface_ready(ready_flag: bool) -> void:
	_has_web_surface = ready_flag
	_update_placeholder_visibility()


func set_web_texture(tex: Texture2D) -> void:
	_has_web_surface = (tex != null)
	if _web_tex_rect != null:
		_web_tex_rect.texture = tex
	_update_placeholder_visibility()


func _update_placeholder_visibility() -> void:
	if _web_placeholder == null:
		return
	_web_placeholder.visible = not _has_web_surface


func set_placeholder_text(msg: String) -> void:
	if _web_placeholder_lbl != null:
		_web_placeholder_lbl.text = msg


func get_url_line_edit() -> LineEdit:
	return _url_edit


func get_volume_slider() -> HSlider:
	return _volume_slider


func get_web_slot() -> Control:
	return _web_slot


func get_content_rect_px() -> Rect2:
	if _web_slot != null and _web_slot.size.x > 0.0 and _web_slot.size.y > 0.0:
		return Rect2(_web_slot.position, _web_slot.size)
	var total_w := size.x if size.x > 0.0 else 1280.0
	var total_h := size.y if size.y > 0.0 else 720.0
	return Rect2(0.0, 0.0, total_w, total_h)


func is_url_focused() -> bool:
	return _url_edit != null and _url_edit.has_focus()


func is_web_focused() -> bool:
	return _web_slot != null and _web_slot.has_focus()


func has_any_input_focus() -> bool:
	return is_url_focused() or is_web_focused()


func clear_all_focus() -> void:
	var had := has_any_input_focus()
	if _url_edit != null and _url_edit.has_focus():
		_url_edit.release_focus()
	if _web_slot != null and _web_slot.has_focus():
		_web_slot.release_focus()
	if had:
		focus_state_changed.emit(false)


func set_url_display(url: String) -> void:
	_current_url = url
	if _url_edit != null and not _url_edit.has_focus():
		_url_edit.text = url


func set_nav_state(can_back: bool, can_fwd: bool, loading: bool) -> void:
	_is_loading = loading
	if _back_btn != null:
		_back_btn.disabled = not can_back
	if _fwd_btn != null:
		_fwd_btn.disabled = not can_fwd
	if _reload_btn != null:
		_reload_btn.text = "…" if loading else "↻"


func set_controller_status(label_text: String, is_self_controller: bool) -> void:
	if _controller_btn == null:
		return
	if is_self_controller:
		_controller_btn.text = "我为主控"
		_style_mono_btn(_controller_btn, true)
	else:
		_controller_btn.text = "%s · 接管" % label_text if not label_text.is_empty() else "接管控制"
		_style_mono_btn(_controller_btn, false)


func set_media_state(media: Dictionary) -> void:
	var next_has_video := bool(media.get("hasVideo", false))
	var next_is_live := bool(media.get("isLive", false))
	var next_playing := bool(media.get("playing", false))
	var next_cur := maxf(0.0, float(media.get("currentTime", 0.0)))
	var next_dur := maxf(0.0, float(media.get("duration", 0.0)))

	_has_video = next_has_video
	_is_live = next_is_live
	_is_playing = next_playing
	_current_sec = next_cur
	_duration_sec = next_dur

	if _bottom_bar != null:
		_bottom_bar.visible = _has_video
		if not _has_video and _volume_popup != null:
			_volume_popup.visible = false
	if _play_pause_btn != null:
		_play_pause_btn.visible = not _is_live
		_play_pause_btn.text = "⏸ 暂停" if _is_playing else "▶ 播放"
	if _live_badge != null:
		_live_badge.visible = _is_live
	if _live_spacer != null:
		_live_spacer.visible = _is_live
	if _time_lbl != null:
		_time_lbl.visible = not _is_live
		_time_lbl.text = "%s / %s" % [
			BrowserSyncControllerScript.format_time_sec(_current_sec),
			BrowserSyncControllerScript.format_time_sec(_duration_sec),
		]
	if _seek_slider != null:
		_seek_slider.visible = not _is_live
		if not _is_live:
			_seek_slider.max_value = maxf(1.0, _duration_sec)
			if not _scrubbing_seek:
				_seek_slider.set_value_no_signal(clampf(_current_sec, 0.0, _seek_slider.max_value))


func set_local_volume_percent(percent: int) -> void:
	var stepped := BrowserSyncControllerScript.step_volume_percent(percent)
	_local_volume_percent = stepped
	if stepped > 0:
		_pre_mute_volume_percent = stepped
	if _volume_btn != null:
		_volume_btn.text = ("🔇 0%" if stepped == 0 else "🔊 %d%%" % stepped)
		_style_mono_btn(_volume_btn, stepped > 0)
	if _volume_pct_lbl != null:
		_volume_pct_lbl.text = "%d%%" % stepped
	if _volume_slider != null:
		_volume_slider.set_value_no_signal(float(stepped))
	if _volume_mute_btn != null:
		_volume_mute_btn.text = "恢复" if stepped == 0 else "静音"


func hide_volume_popup() -> void:
	if _volume_popup != null:
		_volume_popup.visible = false


func _toggle_volume_popup() -> void:
	if _volume_popup != null:
		_volume_popup.visible = not _volume_popup.visible


func _on_mute_shortcut_pressed() -> void:
	var next := 0 if _local_volume_percent > 0 else (_pre_mute_volume_percent if _pre_mute_volume_percent > 0 else BrowserSyncControllerScript.DEFAULT_VOLUME_PERCENT)
	set_local_volume_percent(next)
	local_volume_changed.emit(next)


func _on_volume_slider_changed(val: float) -> void:
	var stepped := BrowserSyncControllerScript.step_volume_percent(int(round(val)))
	if stepped == _local_volume_percent:
		return
	set_local_volume_percent(stepped)
	local_volume_changed.emit(stepped)


func _on_url_text_submitted(raw_text: String) -> void:
	if _url_edit != null and _url_edit.has_focus():
		_url_edit.release_focus()
	url_submitted.emit(raw_text)


func _on_url_focus_exited() -> void:
	_show_controls()
	if _url_edit != null and not _current_url.is_empty():
		_url_edit.text = _current_url
	focus_state_changed.emit(has_any_input_focus())


func _on_play_pause_pressed() -> void:
	if _is_live:
		return
	play_pause_pressed.emit(not _is_playing)


func _on_seek_value_changed(val: float) -> void:
	if _scrubbing_seek and _time_lbl != null:
		_time_lbl.text = "%s / %s" % [
			BrowserSyncControllerScript.format_time_sec(val),
			BrowserSyncControllerScript.format_time_sec(_duration_sec),
		]


func _on_seek_drag_ended(value_changed: bool) -> void:
	_scrubbing_seek = false
	if _is_live:
		return
	if value_changed and _seek_slider != null:
		seek_requested.emit(float(_seek_slider.value))


func _on_top_bar_gui_input(event: InputEvent) -> void:
	if xr_transparent_content:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging_title = true
				_drag_last_global = mb.global_position
			else:
				_dragging_title = false
	elif event is InputEventMouseMotion and _dragging_title:
		var mm := event as InputEventMouseMotion
		var delta := mm.global_position - _drag_last_global
		_drag_last_global = mm.global_position
		if delta.length_squared() > 0.0:
			title_bar_dragged.emit(delta)


func _on_web_slot_gui_input(event: InputEvent) -> void:
	if _web_slot == null:
		return
	var slot_size := _web_slot.size
	if slot_size.x <= 1.0 or slot_size.y <= 1.0:
		return

	if event is InputEventPanGesture:
		web_scroll_requested.emit(_slot_pos_to_web_pixel(event.position, slot_size), event.delta)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var px := _slot_pos_to_web_pixel(mm.position, slot_size)
		if _web_drag != WebDrag.IDLE:
			_move_web_press(px)
			return
		var btn := NativeWebViewAdapterScript.BUTTON_LEFT if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 else NativeWebViewAdapterScript.BUTTON_NONE
		web_pointer_event.emit(NativeWebViewAdapterScript.POINTER_MOVE, px.x, px.y, btn, 0.0)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var is_wheel := mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN
		if mb.pressed and not is_wheel:
			hide_volume_popup()
			if _url_edit != null and _url_edit.has_focus():
				_url_edit.release_focus()
			_web_slot.grab_focus()
		var px := _slot_pos_to_web_pixel(mb.position, slot_size)
		if _desktop_mode and mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_web_press(px)
			else:
				if not mb.canceled and _web_drag != WebDrag.IDLE and px != _web_last_pixel:
					_move_web_press(px)
				_end_web_press(mb.canceled)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				web_pointer_event.emit(NativeWebViewAdapterScript.POINTER_WHEEL, px.x, px.y, NativeWebViewAdapterScript.BUTTON_NONE, maxf(1.0, mb.factor))
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				web_pointer_event.emit(NativeWebViewAdapterScript.POINTER_WHEEL, px.x, px.y, NativeWebViewAdapterScript.BUTTON_NONE, -maxf(1.0, mb.factor))
		else:
			var btn := NativeWebViewAdapterScript.BUTTON_NONE
			match mb.button_index:
				MOUSE_BUTTON_LEFT:
					btn = NativeWebViewAdapterScript.BUTTON_LEFT
				MOUSE_BUTTON_RIGHT:
					btn = NativeWebViewAdapterScript.BUTTON_RIGHT
				MOUSE_BUTTON_MIDDLE:
					btn = NativeWebViewAdapterScript.BUTTON_MIDDLE
			if btn != NativeWebViewAdapterScript.BUTTON_NONE:
				var kind := NativeWebViewAdapterScript.POINTER_DOWN if mb.pressed else NativeWebViewAdapterScript.POINTER_UP
				if mb.canceled:
					kind = NativeWebViewAdapterScript.POINTER_CANCEL
				web_pointer_event.emit(kind, px.x, px.y, btn, 0.0)
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if _url_edit == null or not _url_edit.has_focus():
			web_key_event.emit(int(ke.keycode), int(ke.unicode), ke.pressed)


func _slot_pos_to_web_pixel(slot_pos: Vector2, slot_size: Vector2) -> Vector2:
	var u := clampf(slot_pos.x / maxf(1.0, slot_size.x), 0.0, 1.0)
	var v := clampf(slot_pos.y / maxf(1.0, slot_size.y), 0.0, 1.0)
	return Vector2(u * float(web_pixel_size.x), v * float(web_pixel_size.y))


func _on_layout_changed() -> void:
	layout_changed.emit()
