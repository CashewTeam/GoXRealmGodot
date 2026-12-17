extends PanelContainer

const UiTheme = preload("res://src/ui/UiTheme.gd")

var _label := Label.new()
var _percent := Label.new()
var _bar := ProgressBar.new()


func _init() -> void:
	name = "LoadingBanner"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	UiTheme.style_panel(self, UiTheme.COL_HUD, UiTheme.COL_BORDER_STRONG, 14, 18, 10)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	column.add_child(row)
	for label in [_label, _percent]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 18)
		row.add_child(label)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_percent.add_theme_color_override("font_color", UiTheme.COL_WATCH_CYAN)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.show_percentage = false
	_bar.custom_minimum_size.y = 7
	_bar.add_theme_stylebox_override("background", UiTheme.make_flat_box(UiTheme.COL_CONTROL, Color.TRANSPARENT, 4, 0, 0, 0))
	_bar.add_theme_stylebox_override("fill", UiTheme.make_flat_box(UiTheme.COL_ACCENT, Color.TRANSPARENT, 4, 0, 0, 0))
	column.add_child(_bar)


func display(message: String, value: float, failed: bool) -> void:
	visible = not message.is_empty()
	_label.text = message
	_label.add_theme_color_override("font_color", Color("#ff9c96") if failed else UiTheme.COL_TEXT)
	_percent.text = "%d%%" % int(value) if value >= 0 and not failed else ""
	_bar.visible = not failed
	_bar.indeterminate = value < 0
	_bar.value = maxf(0, value)
