class_name UiTheme
extends RefCounted

# Classic macOS Dark Mode palette matching desktop frontend/src/style.css
const COL_WINDOW := Color("#1e1e1e")
const COL_TOOLBAR := Color("#2a2a2c")
const COL_SURFACE := Color("#262628")
const COL_SURFACE_ELEVATED := Color("#2f2f32")
const COL_SHEET := Color("#242426")
const COL_HUD := Color(0.118, 0.118, 0.125, 0.94)
const COL_HUD_CHAT := Color(0.094, 0.094, 0.102, 0.92)
const COL_INPUT := Color("#1b1b1d")
const COL_CONTROL := Color("#3a3a3c")
const COL_CONTROL_HOVER := Color("#464649")
const COL_BORDER := Color(1.0, 1.0, 1.0, 0.11)
const COL_BORDER_STRONG := Color(1.0, 1.0, 1.0, 0.18)
const COL_DIVIDER := Color(1.0, 1.0, 1.0, 0.08)
const COL_TEXT := Color("#f5f5f7")
const COL_MUTED := Color("#98989d")
const COL_TERTIARY := Color("#6e6e73")
const COL_ACCENT := Color("#0a84ff")
const COL_ACCENT_HOVER := Color("#218fff")
const COL_GREEN := Color("#30d158")
const COL_ORANGE := Color("#ff9f0a")
const COL_DANGER := Color("#ff453a")

# Unified main menu palette
const COL_MENU_BG := Color(0.086, 0.090, 0.106, 0.96)
const COL_MENU_TOPBAR := Color(0.118, 0.125, 0.145, 0.98)
const COL_MENU_SIDEBAR := Color(0.106, 0.112, 0.129, 0.96)
const COL_MENU_CARD := Color(0.145, 0.153, 0.176, 0.96)
const COL_MENU_CARD_ACTIVE := Color(0.165, 0.215, 0.305, 0.96)
const COL_STATUS_ONLINE := Color("#30d158")
const COL_STATUS_IN_ROOM := Color("#0a84ff")
const COL_STATUS_OFFLINE := Color("#6e6e73")
const COL_STAR_ACTIVE := Color("#ffd60a")

# PICO-wrist-inspired in-world glass quick panel palette
const COL_WATCH_PANEL := Color(0.063, 0.078, 0.110, 0.86)
const COL_WATCH_BAR := Color(0.086, 0.106, 0.149, 0.92)
const COL_WATCH_CARD := Color(1.0, 1.0, 1.0, 0.065)
const COL_WATCH_CYAN := Color("#33e6ff")
const COL_WATCH_GREEN := Color("#34d399")
const COL_WATCH_AMBER := Color("#fbbf24")
const COL_WATCH_RED := Color("#f87171")


static func style_menu_tab_button(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		var act := make_flat_box(COL_ACCENT, Color(1.0, 1.0, 1.0, 0.22), 8, 14, 6, 1)
		_apply_button_boxes(btn, act, act, act)
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	else:
		var norm := make_flat_box(Color(1.0, 1.0, 1.0, 0.05), COL_BORDER, 8, 14, 6, 1)
		var hov := make_flat_box(Color(1.0, 1.0, 1.0, 0.11), COL_BORDER_STRONG, 8, 14, 6, 1)
		_apply_button_boxes(btn, norm, hov, hov)
		btn.add_theme_color_override("font_color", COL_MUTED)
		btn.add_theme_color_override("font_hover_color", COL_TEXT)


static func style_nav_button(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		var act := make_flat_box(Color(0.039, 0.518, 1.0, 0.22), Color(0.039, 0.518, 1.0, 0.55), 7, 10, 6, 1)
		_apply_button_boxes(btn, act, act, act)
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
	else:
		var norm := make_flat_box(Color.TRANSPARENT, Color.TRANSPARENT, 7, 10, 6, 0)
		var hov := make_flat_box(Color(1.0, 1.0, 1.0, 0.06), COL_BORDER, 7, 10, 6, 1)
		_apply_button_boxes(btn, norm, hov, hov)
		btn.add_theme_color_override("font_color", COL_TEXT)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)


static func style_star_button(btn: Button, favorited: bool) -> void:
	if btn == null:
		return
	if favorited:
		var norm := make_flat_box(Color(1.0, 0.839, 0.039, 0.16), Color(1.0, 0.839, 0.039, 0.55), 7, 10, 4, 1)
		var hov := make_flat_box(Color(1.0, 0.839, 0.039, 0.26), Color(1.0, 0.839, 0.039, 0.78), 7, 10, 4, 1)
		_apply_button_boxes(btn, norm, hov, hov)
		btn.add_theme_color_override("font_color", Color("#ffe566"))
		btn.add_theme_color_override("font_hover_color", Color("#fff099"))
	else:
		var norm := make_flat_box(COL_CONTROL, COL_BORDER, 7, 10, 4, 1)
		var hov := make_flat_box(COL_CONTROL_HOVER, COL_BORDER_STRONG, 7, 10, 4, 1)
		_apply_button_boxes(btn, norm, hov, hov)
		btn.add_theme_color_override("font_color", COL_TEXT)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)


static func style_watch_chip(btn: Button, accent: Color, active: bool = false) -> void:
	if btn == null:
		return
	var bg_a := 0.22 if active else 0.10
	var brd_a := 0.62 if active else 0.34
	var hov_a := 0.30 if active else 0.18
	var norm := make_flat_box(Color(accent.r, accent.g, accent.b, bg_a), Color(accent.r, accent.g, accent.b, brd_a), 10, 8, 4, 1)
	var hov := make_flat_box(Color(accent.r, accent.g, accent.b, hov_a), Color(accent.r, accent.g, accent.b, minf(0.85, brd_a + 0.18)), 10, 8, 4, 1)
	_apply_button_boxes(btn, norm, hov, hov)
	var txt_col := Color.WHITE if (active and accent == Color.WHITE) else Color(lerpf(accent.r, 1.0, 0.25), lerpf(accent.g, 1.0, 0.25), lerpf(accent.b, 1.0, 0.25), 1.0)
	btn.add_theme_color_override("font_color", txt_col if active else Color(accent.r, accent.g, accent.b, 0.92))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)


static func style_watch_tab_button(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		var act := make_flat_box(Color(COL_WATCH_CYAN.r, COL_WATCH_CYAN.g, COL_WATCH_CYAN.b, 0.18), Color(COL_WATCH_CYAN.r, COL_WATCH_CYAN.g, COL_WATCH_CYAN.b, 0.62), 14, 12, 6, 1)
		_apply_button_boxes(btn, act, act, act)
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	else:
		var norm := make_flat_box(Color(1.0, 1.0, 1.0, 0.03), Color.TRANSPARENT, 14, 12, 6, 0)
		var hov := make_flat_box(Color(1.0, 1.0, 1.0, 0.08), Color(1.0, 1.0, 1.0, 0.18), 14, 12, 6, 1)
		_apply_button_boxes(btn, norm, hov, hov)
		btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.68))
		btn.add_theme_color_override("font_hover_color", Color.WHITE)


static func style_watch_section(panel: PanelContainer) -> void:
	style_panel(panel, COL_WATCH_CARD, Color(1.0, 1.0, 1.0, 0.13), 12, 11, 9)


static func make_status_dot(dot_size: int = 9, color: Color = COL_STATUS_OFFLINE) -> PanelContainer:
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(dot_size, dot_size)
	dot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	style_panel(dot, color, Color.TRANSPARENT, ceili(float(dot_size) * 0.5), 0, 0)
	return dot


static func _composite_border(bg: Color, border: Color) -> Color:
	if border.a <= 0.001:
		return Color.TRANSPARENT
	if bg.a >= 0.5 and border.a < 0.99:
		return Color(
			lerpf(bg.r, border.r, border.a),
			lerpf(bg.g, border.g, border.a),
			lerpf(bg.b, border.b, border.a),
			maxf(bg.a, border.a)
		)
	return border


static func make_flat_box(bg: Color, border: Color, radius: int = 6, pad_h: int = 10, pad_v: int = 6, border_w: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = _composite_border(bg, border) if border_w > 0 else Color.TRANSPARENT
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 12
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 0.6
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func _apply_button_boxes(btn: Button, norm: StyleBox, hov: StyleBox, prs: StyleBox) -> void:
	var empty_focus := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", prs)
	btn.add_theme_stylebox_override("hover_pressed", prs)
	btn.add_theme_stylebox_override("focus", empty_focus)


static func build_dark_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 16 if OS.has_feature("quest") else 13

	var panel_bg := make_flat_box(COL_HUD, COL_BORDER, 10, 10, 10, 1)
	theme.set_stylebox("panel", "PanelContainer", panel_bg)

	var popup_bg := make_flat_box(COL_SHEET, COL_BORDER_STRONG, 12, 14, 14, 1)
	theme.set_stylebox("panel", "PopupPanel", popup_bg)
	theme.set_stylebox("panel", "AcceptDialog", popup_bg)
	theme.set_stylebox("panel", "ConfirmationDialog", popup_bg)

	var btn_norm := make_flat_box(COL_CONTROL, COL_BORDER, 6, 8, 4, 1)
	var btn_hover := make_flat_box(COL_CONTROL_HOVER, COL_BORDER_STRONG, 6, 8, 4, 1)
	var btn_pressed := make_flat_box(COL_ACCENT, Color(1.0, 1.0, 1.0, 0.22), 6, 8, 4, 1)
	var btn_disabled := make_flat_box(Color(0.227, 0.227, 0.235, 0.48), COL_DIVIDER, 6, 8, 4, 1)

	var empty_focus := StyleBoxEmpty.new()
	theme.set_stylebox("normal", "Button", btn_norm)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("hover_pressed", "Button", btn_pressed)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_stylebox("focus", "Button", empty_focus)
	theme.set_color("font_color", "Button", COL_TEXT)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_disabled_color", "Button", Color(0.596, 0.596, 0.616, 0.55))

	theme.set_stylebox("normal", "OptionButton", btn_norm)
	theme.set_stylebox("hover", "OptionButton", btn_hover)
	theme.set_stylebox("pressed", "OptionButton", btn_pressed)
	theme.set_stylebox("hover_pressed", "OptionButton", btn_pressed)
	theme.set_stylebox("disabled", "OptionButton", btn_disabled)
	theme.set_stylebox("focus", "OptionButton", empty_focus)
	theme.set_color("font_color", "OptionButton", COL_TEXT)

	var edit_norm := make_flat_box(COL_INPUT, COL_BORDER_STRONG, 6, 9, 5, 1)
	var edit_focus := make_flat_box(COL_INPUT, COL_ACCENT, 6, 9, 5, 1)
	theme.set_stylebox("normal", "LineEdit", edit_norm)
	theme.set_stylebox("focus", "LineEdit", edit_focus)
	theme.set_stylebox("read_only", "LineEdit", make_flat_box(Color(0.106, 0.106, 0.114, 0.72), COL_BORDER, 6, 9, 5, 1))
	theme.set_color("font_color", "LineEdit", COL_TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", COL_TERTIARY)

	var list_bg := make_flat_box(COL_INPUT, COL_BORDER, 8, 4, 4, 1)
	theme.set_stylebox("panel", "ItemList", list_bg)
	theme.set_color("font_color", "ItemList", COL_TEXT)
	theme.set_color("font_selected_color", "ItemList", Color("#7cc0ff"))

	var tab_panel := make_flat_box(COL_SURFACE, COL_BORDER, 8, 10, 10, 1)
	theme.set_stylebox("panel", "TabContainer", tab_panel)
	theme.set_color("font_color", "Label", COL_TEXT)
	theme.set_color("font_color", "CheckBox", COL_TEXT)

	var sep := StyleBoxLine.new()
	sep.color = COL_DIVIDER
	sep.thickness = 1
	theme.set_stylebox("separator", "HSeparator", sep)
	theme.set_stylebox("separator", "VSeparator", sep)

	var pb_bg := make_flat_box(Color(1.0, 1.0, 1.0, 0.10), Color.TRANSPARENT, 4, 0, 0, 0)
	var pb_fill := make_flat_box(COL_GREEN, Color.TRANSPARENT, 4, 0, 0, 0)
	theme.set_stylebox("background", "ProgressBar", pb_bg)
	theme.set_stylebox("fill", "ProgressBar", pb_fill)

	return theme


static func style_panel(panel: PanelContainer, bg: Color, border: Color, radius: int = 10, pad_h: int = 10, pad_v: int = 10) -> void:
	if panel == null:
		return
	panel.add_theme_stylebox_override("panel", make_flat_box(bg, border, radius, pad_h, pad_v, 1))


static func style_primary_button(btn: Button) -> void:
	if btn == null:
		return
	var norm := make_flat_box(COL_ACCENT, Color(1.0, 1.0, 1.0, 0.14), 6, 9, 4, 1)
	var hov := make_flat_box(COL_ACCENT_HOVER, Color(1.0, 1.0, 1.0, 0.22), 6, 9, 4, 1)
	var prs := make_flat_box(Color("#0070e0"), Color(1.0, 1.0, 1.0, 0.25), 6, 9, 4, 1)
	_apply_button_boxes(btn, norm, hov, prs)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)


static func style_danger_button(btn: Button) -> void:
	if btn == null:
		return
	var norm := make_flat_box(Color(1.0, 0.271, 0.227, 0.14), Color(1.0, 0.271, 0.227, 0.42), 6, 9, 4, 1)
	var hov := make_flat_box(Color(1.0, 0.271, 0.227, 0.25), Color(1.0, 0.271, 0.227, 0.65), 6, 9, 4, 1)
	_apply_button_boxes(btn, norm, hov, hov)
	btn.add_theme_color_override("font_color", Color("#ff9c96"))
	btn.add_theme_color_override("font_hover_color", Color("#ffb8b3"))
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)


static func style_hud_danger_button(btn: Button) -> void:
	if btn == null:
		return
	var norm := make_flat_box(Color(0.173, 0.094, 0.094, 0.94), Color(1.0, 0.271, 0.227, 0.45), 8, 12, 6, 1)
	var hov := make_flat_box(Color(1.0, 0.271, 0.227, 0.28), Color(1.0, 0.271, 0.227, 0.70), 8, 12, 6, 1)
	_apply_button_boxes(btn, norm, hov, hov)
	btn.add_theme_color_override("font_color", Color("#ff9c96"))
	btn.add_theme_color_override("font_hover_color", Color("#ffb8b3"))
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)


static func style_pill(panel: PanelContainer, online: bool = false) -> void:
	if panel == null:
		return
	var bg := Color(0.188, 0.820, 0.345, 0.11) if online else COL_INPUT
	var brd := Color(0.188, 0.820, 0.345, 0.36) if online else COL_BORDER
	panel.add_theme_stylebox_override("panel", make_flat_box(bg, brd, 6, 10, 4, 1))


static func style_toggle_chip(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		var norm := make_flat_box(Color(0.188, 0.820, 0.345, 0.18), Color(0.188, 0.820, 0.345, 0.50), 6, 8, 4, 1)
		var hov := make_flat_box(Color(0.188, 0.820, 0.345, 0.28), Color(0.188, 0.820, 0.345, 0.72), 6, 8, 4, 1)
		_apply_button_boxes(btn, norm, hov, hov)
		btn.add_theme_color_override("font_color", Color("#9ff7b5"))
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	else:
		var norm := make_flat_box(COL_CONTROL, COL_BORDER, 6, 8, 4, 1)
		var hov := make_flat_box(COL_CONTROL_HOVER, COL_BORDER_STRONG, 6, 8, 4, 1)
		var prs := make_flat_box(COL_ACCENT, Color(1.0, 1.0, 1.0, 0.22), 6, 8, 4, 1)
		_apply_button_boxes(btn, norm, hov, prs)
		btn.add_theme_color_override("font_color", COL_TEXT)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color.WHITE)


static func style_badge(panel: PanelContainer, kind: String) -> void:
	if panel == null:
		return
	var bg := Color(1.0, 1.0, 1.0, 0.07)
	var brd := COL_BORDER
	if kind == "count":
		bg = COL_CONTROL
		brd = COL_BORDER
	elif kind == "online":
		bg = Color(0.188, 0.820, 0.345, 0.14)
		brd = Color(0.188, 0.820, 0.345, 0.36)
	elif kind == "offline":
		bg = Color(1.0, 0.271, 0.227, 0.12)
		brd = Color(1.0, 0.271, 0.227, 0.30)
	elif kind == "lock":
		bg = Color(1.0, 0.624, 0.039, 0.14)
		brd = Color(1.0, 0.624, 0.039, 0.35)
	panel.add_theme_stylebox_override("panel", make_flat_box(bg, brd, 10, 8, 2, 1))


static func style_seg_button(btn: Button, active: bool) -> void:
	if btn == null:
		return
	if active:
		var act := make_flat_box(COL_ACCENT, Color(1.0, 1.0, 1.0, 0.18), 4, 6, 3, 1)
		_apply_button_boxes(btn, act, act, act)
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	else:
		var inact := make_flat_box(Color.TRANSPARENT, Color.TRANSPARENT, 4, 6, 3, 0)
		var hov := make_flat_box(Color(1.0, 1.0, 1.0, 0.06), Color.TRANSPARENT, 4, 6, 3, 0)
		_apply_button_boxes(btn, inact, hov, hov)
		btn.add_theme_color_override("font_color", COL_MUTED)
		btn.add_theme_color_override("font_hover_color", COL_TEXT)


static func style_seat_button(btn: Button, state_kind: String) -> void:
	if btn == null:
		return
	if state_kind == "mine":
		var sb := make_flat_box(COL_ACCENT, Color(1.0, 1.0, 1.0, 0.22), 6, 4, 3, 1)
		_apply_button_boxes(btn, sb, sb, sb)
		btn.add_theme_color_override("font_color", Color.WHITE)
	elif state_kind == "occupied":
		var sb := make_flat_box(Color(0.188, 0.820, 0.345, 0.14), Color(0.188, 0.820, 0.345, 0.35), 6, 4, 3, 1)
		var dis := sb.duplicate() as StyleBoxFlat
		_apply_button_boxes(btn, sb, sb, sb)
		btn.add_theme_stylebox_override("disabled", dis)
		btn.add_theme_color_override("font_color", Color("#9ff7b5"))
		btn.add_theme_color_override("font_disabled_color", Color("#9ff7b5"))
	else:
		var sb := make_flat_box(COL_CONTROL, COL_BORDER, 6, 4, 3, 1)
		var hov := make_flat_box(COL_CONTROL_HOVER, COL_ACCENT, 6, 4, 3, 1)
		_apply_button_boxes(btn, sb, hov, hov)
		btn.add_theme_color_override("font_color", COL_TEXT)


static func compute_hidpi_scale(os_name: String, screen_scale: float, screen_dpi: int) -> float:
	if os_name == "macOS":
		var mac_s: float = screen_scale if screen_scale > 0.5 else 1.0
		return clampf(mac_s, 1.0, 3.0)
	var dpi_scale: float = float(screen_dpi) / 96.0 if screen_dpi >= 96 else 1.0
	var s_scale: float = screen_scale if screen_scale > 0.5 else 1.0
	var raw: float = maxf(s_scale, dpi_scale)
	return clampf(snappedf(raw, 0.05), 1.0, 3.0)


static func compute_initial_window_rect(logical_size: Vector2i, ui_scale: float, usable_rect: Rect2i) -> Rect2i:
	var target := Vector2i(
		roundi(float(logical_size.x) * ui_scale),
		roundi(float(logical_size.y) * ui_scale)
	)
	if usable_rect.size.x > 0 and usable_rect.size.y > 0:
		target.x = mini(target.x, maxi(640, usable_rect.size.x - 32))
		target.y = mini(target.y, maxi(480, usable_rect.size.y - 64))
		var pos := Vector2i(
			usable_rect.position.x + maxi(0, (usable_rect.size.x - target.x) / 2),
			usable_rect.position.y + maxi(0, (usable_rect.size.y - target.y) / 2)
		)
		return Rect2i(pos, target)
	return Rect2i(Vector2i.ZERO, target)


static func compute_min_window_size(logical_min: Vector2i, ui_scale: float, usable_rect: Rect2i) -> Vector2i:
	var target := Vector2i(
		roundi(float(logical_min.x) * ui_scale),
		roundi(float(logical_min.y) * ui_scale)
	)
	if usable_rect.size.x > 0 and usable_rect.size.y > 0:
		target.x = mini(target.x, maxi(480, usable_rect.size.x - 24))
		target.y = mini(target.y, maxi(360, usable_rect.size.y - 48))
	return target
