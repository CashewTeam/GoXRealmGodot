extends PanelContainer

## A separate XR viewport. Key presses leave focus and selection in the form.
const UiTheme = preload("res://src/ui/UiTheme.gd")
const LOWER := ["1234567890.-", "qwertyuiop@_", "asdfghjkl:/?", "zxcvbnm,;='\""]
const UPPER := ["!@#$%^&*()_+", "QWERTYUIOP[]", "ASDFGHJKL{}|", "ZXCVBNM<>\\~`"]

var target: LineEdit
var _keys: Array[Button] = []
var _shift: Button


func _init() -> void:
	theme = UiTheme.build_dark_theme()
	theme.set_stylebox("panel", "PanelContainer", UiTheme.make_flat_box(UiTheme.COL_MENU_BG, UiTheme.COL_BORDER_STRONG, 28, 18, 18, 2))
	theme.set_stylebox("normal", "Button", UiTheme.make_flat_box(UiTheme.COL_CONTROL, UiTheme.COL_BORDER, 14))
	theme.set_stylebox("hover", "Button", UiTheme.make_flat_box(Color("#526581"), UiTheme.COL_WATCH_CYAN, 14, 10, 6, 2))
	var active := UiTheme.make_flat_box(UiTheme.COL_ACCENT, UiTheme.COL_BORDER_STRONG, 14)
	theme.set_stylebox("pressed", "Button", active)
	theme.set_stylebox("hover_pressed", "Button", active)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	add_child(rows)
	for row_text: String in LOWER:
		var row := _add_row(rows)
		for character in row_text:
			var key := _add_key(row, character)
			key.pressed.connect(_type_key.bind(key))
			_keys.append(key)
	var actions := _add_row(rows)
	_shift = _add_key(actions, "大写 / 符号")
	_shift.toggle_mode = true
	_shift.toggled.connect(_change_layout)
	var space := _add_key(actions, "空格")
	space.size_flags_stretch_ratio = 2.5
	space.pressed.connect(_insert.bind(" "))
	_add_key(actions, "退格").pressed.connect(_backspace)
	_add_key(actions, "清空").pressed.connect(_clear)
	var done := _add_key(actions, "完成")
	done.add_theme_stylebox_override("normal", active)
	done.pressed.connect(_finish)


func _add_row(rows: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	rows.add_child(row)
	return row


func _add_key(row: HBoxContainer, label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 30 if label.length() == 1 else 23)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(button)
	return button


func _finish() -> void:
	if is_instance_valid(target):
		target.release_focus()


func _clear() -> void:
	if is_instance_valid(target) and target.editable:
		target.clear()


func _change_layout(upper: bool) -> void:
	_shift.text = "小写 / 数字" if upper else "大写 / 符号"
	var labels := "".join(UPPER if upper else LOWER)
	for i in _keys.size():
		_keys[i].text = labels[i]


func _type_key(key: Button) -> void:
	_insert(key.text)


func _insert(text: String) -> void:
	if not is_instance_valid(target) or not target.editable:
		return
	if target.has_selection():
		_delete_selection()
	target.insert_text_at_caret(text)


func _backspace() -> void:
	if not is_instance_valid(target) or not target.editable:
		return
	if target.has_selection():
		_delete_selection()
	else:
		target.delete_char_at_caret()


func _delete_selection() -> void:
	var start := target.get_selection_from_column()
	var end := target.get_selection_to_column()
	target.deselect()
	target.delete_text(start, end)
	target.caret_column = start
