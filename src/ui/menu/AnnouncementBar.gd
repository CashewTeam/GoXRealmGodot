extends Control

const UiTheme = preload("res://src/ui/UiTheme.gd")
const MAX_WIDTH := 260.0
const PADDING := 16.0

var _items: Array[Dictionary] = []
var _index := 0
var _dragging := false
var _origin := Vector2.ZERO
var _title := Button.new()
var _timer := Timer.new()
var _dialog := AcceptDialog.new()
var _body := RichTextLabel.new()


func _ready() -> void:
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_title.add_theme_font_size_override("font_size", 17 if OS.has_feature("quest") else 15)
	_title.add_theme_stylebox_override("normal", UiTheme.make_flat_box(UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 18, 0, 0, 1))
	_title.add_theme_stylebox_override("hover", UiTheme.make_flat_box(UiTheme.COL_MENU_CARD_ACTIVE, UiTheme.COL_BORDER_STRONG, 18, 0, 0, 1))
	_title.add_theme_stylebox_override("pressed", UiTheme.make_flat_box(UiTheme.COL_ACCENT, UiTheme.COL_BORDER_STRONG, 18, 0, 0, 1))
	_title.gui_input.connect(_on_title_input)
	add_child(_title)
	resized.connect(_layout_title)
	_timer.wait_time = 6.0
	_timer.timeout.connect(_move.bind(1))
	add_child(_timer)
	_dialog.ok_button_text = "关闭"
	_dialog.visibility_changed.connect(_reset_timer)
	add_child(_dialog)
	_body.add_theme_font_size_override("normal_font_size", 18)
	_body.bbcode_enabled = false
	_dialog.add_child(_body)
	visibility_changed.connect(_reset_timer)
	_render()


func has_open_modal() -> bool:
	return _dialog.visible


func update_connections(connections: Array) -> void:
	var items: Array[Dictionary] = []
	for server in connections:
		if server.get("state") != "connected":
			continue
		var notice: Variant = server.get("announcement")
		if not notice is Dictionary or not notice.get("enabled", false):
			continue
		var title := str(notice.get("title", "")).strip_edges()
		if not title.is_empty():
			items.append({"id": server.id, "name": server.get("name", ""), "title": title,
				"content": str(notice.get("content", ""))})
	# RTT and room-list refreshes must not restart the rotation interval.
	if _items == items:
		return
	var previous := str(_items[_index].id) if not _items.is_empty() else ""
	_items = items
	_index = 0
	for i in _items.size():
		if _items[i].id == previous:
			_index = i
			break
	if _items.is_empty() or _items[_index].id != previous:
		_dialog.hide()
		_dragging = false
	_render()


func _reset_timer() -> void:
	if _items.size() > 1 and is_visible_in_tree() and not _dragging and not _dialog.visible:
		_timer.start()
	else:
		_timer.stop()


func _move(step: int) -> void:
	if _items.size() > 1:
		_index = posmod(_index + step, _items.size())
		_render()


func _layout_title() -> void:
	if not _title.visible:
		return
	var font := _title.get_theme_font("font")
	var font_size := _title.get_theme_font_size("font_size")
	var text_width := font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var width := minf(text_width + 2 * PADDING, minf(MAX_WIDTH, size.x))
	_title.size = Vector2(width, minf(36, size.y))
	_title.position = ((size - _title.size) * 0.5).round()


func _render() -> void:
	_title.visible = not _items.is_empty()
	if _title.visible:
		var entry := _items[_index]
		_title.text = str(entry.title).replace("\n", " ")
		_layout_title()
		_dialog.title = "服务器公告  ·  " + str(entry.name)
		_body.text = "%s\n\n%s" % [entry.title, entry.content]
	_reset_timer()


func open_for_server(server_id: String) -> void:
	for i in _items.size():
		if _items[i].id == server_id:
			_index = i
			_render()
			_dialog.popup_centered(Vector2i(580, 350))
			_body.scroll_to_line(0)
			return


func _on_title_input(event: InputEvent) -> void:
	# The XR panel maps hand and controller drags to left mouse events.
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		_dragging = true
		_origin = event.position
		_timer.stop()
	elif _dragging:
		_dragging = false
		var delta: Vector2 = event.position - _origin
		if not event.canceled and event.position.y >= 0:
			if absf(delta.x) >= 32 and absf(delta.x) > absf(delta.y):
				_move(1 if delta.x < 0 else -1)
			elif delta.length() <= 12 and Rect2(Vector2.ZERO, _title.size).has_point(event.position):
				open_for_server(_items[_index].id)
		_reset_timer()
