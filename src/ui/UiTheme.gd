class_name UiTheme
extends RefCounted


static func build_dark_theme() -> Theme:
	var theme := Theme.new()

	var panel_bg := StyleBoxFlat.new()
	panel_bg.bg_color = Color(0.06, 0.09, 0.16, 0.94)
	panel_bg.border_color = Color(0.20, 0.27, 0.39, 0.95)
	panel_bg.set_border_width_all(1)
	panel_bg.set_corner_radius_all(8)
	panel_bg.set_content_margin_all(10)
	theme.set_stylebox("panel", "PanelContainer", panel_bg)

	var popup_bg := StyleBoxFlat.new()
	popup_bg.bg_color = Color(0.08, 0.11, 0.19, 0.98)
	popup_bg.border_color = Color(0.25, 0.35, 0.50, 1.0)
	popup_bg.set_border_width_all(1)
	popup_bg.set_corner_radius_all(8)
	popup_bg.set_content_margin_all(10)
	theme.set_stylebox("panel", "PopupPanel", popup_bg)
	theme.set_stylebox("panel", "AcceptDialog", popup_bg)

	var btn_norm := StyleBoxFlat.new()
	btn_norm.bg_color = Color(0.14, 0.19, 0.29, 1.0)
	btn_norm.border_color = Color(0.26, 0.34, 0.48, 0.9)
	btn_norm.set_border_width_all(1)
	btn_norm.set_corner_radius_all(6)
	btn_norm.set_content_margin_all(6)
	btn_norm.content_margin_left = 10
	btn_norm.content_margin_right = 10

	var btn_hover := btn_norm.duplicate() as StyleBoxFlat
	btn_hover.bg_color = Color(0.19, 0.26, 0.39, 1.0)
	btn_hover.border_color = Color(0.22, 0.74, 0.97, 0.95)

	var btn_pressed := btn_norm.duplicate() as StyleBoxFlat
	btn_pressed.bg_color = Color(0.10, 0.42, 0.62, 1.0)
	btn_pressed.border_color = Color(0.22, 0.74, 0.97, 1.0)

	var btn_disabled := btn_norm.duplicate() as StyleBoxFlat
	btn_disabled.bg_color = Color(0.10, 0.13, 0.20, 0.6)
	btn_disabled.border_color = Color(0.20, 0.24, 0.32, 0.5)

	theme.set_stylebox("normal", "Button", btn_norm)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_color("font_color", "Button", Color(0.93, 0.96, 1.0, 1.0))
	theme.set_color("font_hover_color", "Button", Color(1.0, 1.0, 1.0, 1.0))
	theme.set_color("font_disabled_color", "Button", Color(0.45, 0.52, 0.64, 0.8))

	theme.set_stylebox("normal", "OptionButton", btn_norm)
	theme.set_stylebox("hover", "OptionButton", btn_hover)
	theme.set_stylebox("pressed", "OptionButton", btn_pressed)

	var edit_norm := StyleBoxFlat.new()
	edit_norm.bg_color = Color(0.05, 0.07, 0.13, 0.95)
	edit_norm.border_color = Color(0.24, 0.31, 0.44, 0.9)
	edit_norm.set_border_width_all(1)
	edit_norm.set_corner_radius_all(6)
	edit_norm.set_content_margin_all(6)

	var edit_focus := edit_norm.duplicate() as StyleBoxFlat
	edit_focus.border_color = Color(0.22, 0.74, 0.97, 1.0)

	theme.set_stylebox("normal", "LineEdit", edit_norm)
	theme.set_stylebox("focus", "LineEdit", edit_focus)
	theme.set_color("font_color", "LineEdit", Color(0.95, 0.97, 1.0, 1.0))
	theme.set_color("font_placeholder_color", "LineEdit", Color(0.50, 0.58, 0.70, 0.85))

	var list_bg := StyleBoxFlat.new()
	list_bg.bg_color = Color(0.05, 0.08, 0.14, 0.9)
	list_bg.border_color = Color(0.20, 0.27, 0.39, 0.9)
	list_bg.set_border_width_all(1)
	list_bg.set_corner_radius_all(6)
	list_bg.set_content_margin_all(4)
	theme.set_stylebox("panel", "ItemList", list_bg)
	theme.set_color("font_color", "ItemList", Color(0.90, 0.94, 0.99, 1.0))
	theme.set_color("font_selected_color", "ItemList", Color(0.22, 0.84, 1.0, 1.0))

	var tab_panel := StyleBoxFlat.new()
	tab_panel.bg_color = Color(0.08, 0.12, 0.20, 0.94)
	tab_panel.border_color = Color(0.22, 0.30, 0.43, 0.95)
	tab_panel.set_border_width_all(1)
	tab_panel.set_corner_radius_all(6)
	tab_panel.set_content_margin_all(10)
	theme.set_stylebox("panel", "TabContainer", tab_panel)
	theme.set_color("font_color", "Label", Color(0.92, 0.95, 0.99, 1.0))
	theme.set_color("font_color", "CheckBox", Color(0.92, 0.95, 0.99, 1.0))

	return theme
