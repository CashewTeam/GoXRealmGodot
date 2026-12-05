class_name UiTheme
extends RefCounted


static func build_dark_theme() -> Theme:
	var theme := Theme.new()

	var panel_bg := StyleBoxFlat.new()
	panel_bg.bg_color = Color(0.06, 0.09, 0.16, 0.90)
	panel_bg.border_color = Color(0.22, 0.30, 0.44, 0.85)
	panel_bg.set_border_width_all(1)
	panel_bg.set_corner_radius_all(10)
	panel_bg.set_content_margin_all(10)
	theme.set_stylebox("panel", "PanelContainer", panel_bg)

	var popup_bg := StyleBoxFlat.new()
	popup_bg.bg_color = Color(0.07, 0.10, 0.18, 0.98)
	popup_bg.border_color = Color(0.27, 0.37, 0.54, 1.0)
	popup_bg.set_border_width_all(1)
	popup_bg.set_corner_radius_all(10)
	popup_bg.set_content_margin_all(12)
	theme.set_stylebox("panel", "PopupPanel", popup_bg)
	theme.set_stylebox("panel", "AcceptDialog", popup_bg)

	var btn_norm := StyleBoxFlat.new()
	btn_norm.bg_color = Color(0.14, 0.19, 0.30, 0.96)
	btn_norm.border_color = Color(0.27, 0.36, 0.50, 0.90)
	btn_norm.set_border_width_all(1)
	btn_norm.set_corner_radius_all(6)
	btn_norm.set_content_margin_all(6)
	btn_norm.content_margin_left = 10
	btn_norm.content_margin_right = 10

	var btn_hover := btn_norm.duplicate() as StyleBoxFlat
	btn_hover.bg_color = Color(0.20, 0.27, 0.41, 1.0)
	btn_hover.border_color = Color(0.22, 0.74, 0.97, 0.95)

	var btn_pressed := btn_norm.duplicate() as StyleBoxFlat
	btn_pressed.bg_color = Color(0.10, 0.42, 0.64, 1.0)
	btn_pressed.border_color = Color(0.38, 0.82, 1.0, 1.0)

	var btn_disabled := btn_norm.duplicate() as StyleBoxFlat
	btn_disabled.bg_color = Color(0.09, 0.12, 0.19, 0.55)
	btn_disabled.border_color = Color(0.20, 0.24, 0.32, 0.45)

	theme.set_stylebox("normal", "Button", btn_norm)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_color("font_color", "Button", Color(0.93, 0.96, 1.0, 1.0))
	theme.set_color("font_hover_color", "Button", Color(1.0, 1.0, 1.0, 1.0))
	theme.set_color("font_pressed_color", "Button", Color(1.0, 1.0, 1.0, 1.0))
	theme.set_color("font_disabled_color", "Button", Color(0.45, 0.52, 0.64, 0.8))

	theme.set_stylebox("normal", "OptionButton", btn_norm)
	theme.set_stylebox("hover", "OptionButton", btn_hover)
	theme.set_stylebox("pressed", "OptionButton", btn_pressed)
	theme.set_stylebox("disabled", "OptionButton", btn_disabled)

	var edit_norm := StyleBoxFlat.new()
	edit_norm.bg_color = Color(0.05, 0.07, 0.13, 0.95)
	edit_norm.border_color = Color(0.24, 0.31, 0.44, 0.90)
	edit_norm.set_border_width_all(1)
	edit_norm.set_corner_radius_all(6)
	edit_norm.set_content_margin_all(6)

	var edit_focus := edit_norm.duplicate() as StyleBoxFlat
	edit_focus.border_color = Color(0.22, 0.74, 0.97, 1.0)

	theme.set_stylebox("normal", "LineEdit", edit_norm)
	theme.set_stylebox("focus", "LineEdit", edit_focus)
	theme.set_color("font_color", "LineEdit", Color(0.95, 0.97, 1.0, 1.0))
	theme.set_color("font_placeholder_color", "LineEdit", Color(0.52, 0.60, 0.72, 0.85))

	var list_bg := StyleBoxFlat.new()
	list_bg.bg_color = Color(0.05, 0.08, 0.14, 0.88)
	list_bg.border_color = Color(0.20, 0.27, 0.39, 0.88)
	list_bg.set_border_width_all(1)
	list_bg.set_corner_radius_all(8)
	list_bg.set_content_margin_all(4)
	theme.set_stylebox("panel", "ItemList", list_bg)
	theme.set_color("font_color", "ItemList", Color(0.90, 0.94, 0.99, 1.0))
	theme.set_color("font_selected_color", "ItemList", Color(0.22, 0.84, 1.0, 1.0))

	var tab_panel := StyleBoxFlat.new()
	tab_panel.bg_color = Color(0.08, 0.12, 0.20, 0.94)
	tab_panel.border_color = Color(0.22, 0.30, 0.43, 0.95)
	tab_panel.set_border_width_all(1)
	tab_panel.set_corner_radius_all(8)
	tab_panel.set_content_margin_all(10)
	theme.set_stylebox("panel", "TabContainer", tab_panel)
	theme.set_color("font_color", "Label", Color(0.92, 0.95, 0.99, 1.0))
	theme.set_color("font_color", "CheckBox", Color(0.92, 0.95, 0.99, 1.0))

	return theme


static func style_primary_button(btn: Button) -> void:
	if btn == null:
		return
	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.07, 0.46, 0.72, 1.0)
	norm.border_color = Color(0.22, 0.74, 0.97, 0.95)
	norm.set_border_width_all(1)
	norm.set_corner_radius_all(6)
	norm.set_content_margin_all(6)
	norm.content_margin_left = 12
	norm.content_margin_right = 12
	var hov := norm.duplicate() as StyleBoxFlat
	hov.bg_color = Color(0.11, 0.56, 0.85, 1.0)
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", norm)


static func style_danger_button(btn: Button) -> void:
	if btn == null:
		return
	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.65, 0.15, 0.18, 0.95)
	norm.border_color = Color(0.92, 0.35, 0.38, 0.95)
	norm.set_border_width_all(1)
	norm.set_corner_radius_all(6)
	norm.set_content_margin_all(6)
	norm.content_margin_left = 12
	norm.content_margin_right = 12
	var hov := norm.duplicate() as StyleBoxFlat
	hov.bg_color = Color(0.78, 0.20, 0.24, 1.0)
	btn.add_theme_stylebox_override("normal", norm)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", norm)


static func style_pill(panel: PanelContainer, online: bool = false) -> void:
	if panel == null:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.30, 0.21, 0.85) if online else Color(0.11, 0.15, 0.24, 0.88)
	sb.border_color = Color(0.20, 0.78, 0.48, 0.85) if online else Color(0.24, 0.31, 0.44, 0.8)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	panel.add_theme_stylebox_override("panel", sb)
