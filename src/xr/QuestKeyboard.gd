extends VBoxContainer

## Render keys in the form's SubViewport so the XR pointer can operate them.
const LOWER := ["1234567890.-", "qwertyuiop@_", "asdfghjkl:/?", "zxcvbnm,;='\""]
const UPPER := ["!@#$%^&*()_+", "QWERTYUIOP[]", "ASDFGHJKL{}|", "ZXCVBNM<>\\~`"]

var _target: LineEdit
var _keys: Array[Button] = []
var _shift: Button


func _init(fields: Array[LineEdit]) -> void:
	_target = fields[0]
	for field in fields:
		field.virtual_keyboard_enabled = false
		field.focus_entered.connect(_select_field.bind(field))
	for row_text: String in LOWER:
		var row := HBoxContainer.new()
		add_child(row)
		for character in row_text:
			var key := _add_key(row, character)
			key.pressed.connect(_type_key.bind(key))
			_keys.append(key)
	var actions := HBoxContainer.new()
	add_child(actions)
	_shift = _add_key(actions, "大写 / 符号")
	_shift.toggle_mode = true
	_shift.toggled.connect(_change_layout)
	_add_key(actions, "空格").pressed.connect(_insert.bind(" "))
	_add_key(actions, "退格").pressed.connect(_backspace)
	_add_key(actions, "清空").pressed.connect(func() -> void: _target.clear())


func _add_key(row: HBoxContainer, label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(44, 40)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(button)
	return button


func _select_field(field: LineEdit) -> void:
	_target = field


func _change_layout(upper: bool) -> void:
	_shift.text = "小写 / 数字" if upper else "大写 / 符号"
	var labels := "".join(UPPER if upper else LOWER)
	for i in _keys.size():
		_keys[i].text = labels[i]


func _type_key(key: Button) -> void:
	_insert(key.text)


func _insert(text: String) -> void:
	_target.grab_focus()
	if _target.has_selection():
		_delete_selection()
	_target.insert_text_at_caret(text)


func _backspace() -> void:
	_target.grab_focus()
	if _target.has_selection():
		_delete_selection()
	else:
		_target.delete_char_at_caret()


func _delete_selection() -> void:
	var start := _target.get_selection_from_column()
	var end := _target.get_selection_to_column()
	_target.deselect()
	_target.delete_text(start, end)
	_target.caret_column = start
