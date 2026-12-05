class_name OverheadHud3D
extends Node3D

const BASE_NAMETAG_COLOR := Color(0.95, 0.97, 1.0, 1.0)
const SPEAKING_NAMETAG_COLOR := Color(0.29, 0.87, 0.50, 1.0)
const MAX_BUBBLE_LINES := 6
const MAX_CHARS_PER_LINE := 24

var _name_label: Label3D = null
var _bubble_container: Node3D = null
var _bubble_label: Label3D = null
var _bubble_bg: MeshInstance3D = null
var _bubble_expires_at_ms: int = 0
var _speaking_until_ms: int = 0
var _base_height: float = 2.05


func _init(player_name: String = "", base_height: float = 2.05) -> void:
	_base_height = base_height
	_build_nodes(player_name)


func _build_nodes(player_name: String) -> void:
	_name_label = Label3D.new()
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = false
	_name_label.font_size = 36
	_name_label.pixel_size = 0.0045
	_name_label.outline_size = 8
	_name_label.outline_modulate = Color(0.05, 0.07, 0.12, 0.9)
	_name_label.modulate = BASE_NAMETAG_COLOR
	_name_label.text = player_name
	_name_label.position = Vector3(0.0, _base_height, 0.0)
	add_child(_name_label)

	_bubble_container = Node3D.new()
	_bubble_container.position = Vector3(0.0, _base_height + 0.24, 0.0)
	_bubble_container.visible = false
	add_child(_bubble_container)

	_bubble_bg = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.28)
	_bubble_bg.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.98, 0.99, 1.0, 0.94)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble_bg.material_override = mat
	_bubble_container.add_child(_bubble_bg)

	_bubble_label = Label3D.new()
	_bubble_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble_label.font_size = 32
	_bubble_label.pixel_size = 0.0042
	_bubble_label.outline_size = 0
	_bubble_label.modulate = Color(0.08, 0.10, 0.16, 1.0)
	_bubble_label.render_priority = 2
	_bubble_label.position = Vector3(0.0, 0.0, 0.005)
	_bubble_container.add_child(_bubble_label)


func set_player_name(player_name: String) -> void:
	if _name_label != null:
		_name_label.text = player_name


func set_base_height(head_height: float) -> void:
	_base_height = maxf(1.2, head_height + 0.16)
	if _name_label != null:
		_name_label.position.y = _base_height
	_update_bubble_position()


func set_speaking(speaking: bool, hold_ms: int = 380) -> void:
	if speaking:
		_speaking_until_ms = Time.get_ticks_msec() + hold_ms
		if _name_label != null:
			_name_label.modulate = SPEAKING_NAMETAG_COLOR
	else:
		_speaking_until_ms = 0
		if _name_label != null:
			_name_label.modulate = BASE_NAMETAG_COLOR


func show_chat_bubble(text: String) -> void:
	var cleaned := text.replace("\r\n", "\n").replace("\r", "\n").strip_edges()
	if cleaned.is_empty():
		return
	var wrapped := _wrap_lines(cleaned)
	var line_count := wrapped.size()
	var max_cols := 4
	for line in wrapped:
		max_cols = maxi(max_cols, _display_cols(line))

	var width := clampf(float(max_cols) * 0.055 + 0.24, 0.48, 1.75)
	var height := float(line_count) * 0.165 + 0.14

	_bubble_label.text = "\n".join(wrapped)
	if _bubble_bg != null and _bubble_bg.mesh is QuadMesh:
		(_bubble_bg.mesh as QuadMesh).size = Vector2(width, height)

	var duration_ms := mini(12000, maxi(5200, 5200 + maxi(0, cleaned.length() - 20) * 65))
	_bubble_expires_at_ms = Time.get_ticks_msec() + duration_ms
	_bubble_container.visible = true
	_update_bubble_position(height)


func _update_bubble_position(bubble_height: float = 0.28) -> void:
	if _bubble_container == null:
		return
	_bubble_container.position.y = _base_height + 0.18 + bubble_height * 0.5


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _speaking_until_ms > 0 and now > _speaking_until_ms:
		_speaking_until_ms = 0
		if _name_label != null:
			_name_label.modulate = BASE_NAMETAG_COLOR
	if _bubble_container != null and _bubble_container.visible and now > _bubble_expires_at_ms:
		_bubble_container.visible = false


static func _display_cols(s: String) -> int:
	var cols := 0
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		cols += 2 if cp > 0x2FF else 1
	return cols


static func _wrap_lines(text: String) -> Array[String]:
	var lines: Array[String] = []
	var overflowed := false
	for para in text.split("\n"):
		if para.is_empty():
			if lines.size() < MAX_BUBBLE_LINES:
				lines.append("")
			else:
				overflowed = true
			continue
		var cur := ""
		var cur_cols := 0
		for i in range(para.length()):
			var ch := para.substr(i, 1)
			var w := 2 if para.unicode_at(i) > 0x2FF else 1
			if cur_cols + w > MAX_CHARS_PER_LINE and not cur.is_empty():
				if lines.size() < MAX_BUBBLE_LINES:
					lines.append(cur.strip_edges(false, true))
					cur = ""
					cur_cols = 0
				else:
					overflowed = true
					break
			cur += ch
			cur_cols += w
		if overflowed:
			break
		if not cur.is_empty():
			if lines.size() < MAX_BUBBLE_LINES:
				lines.append(cur.strip_edges(false, true))
			else:
				overflowed = true
				break
	if lines.is_empty():
		lines.append("")
	if overflowed and lines.size() > 0:
		var last := lines[lines.size() - 1]
		if last.length() > 1:
			last = last.substr(0, last.length() - 1) + "…"
		else:
			last = "…"
		lines[lines.size() - 1] = last
	return lines
