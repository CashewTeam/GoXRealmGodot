class_name OverheadHud3D
extends Node3D

const BASE_NAMETAG_COLOR := Color(0.95, 0.97, 1.0, 1.0)
const SPEAKING_NAMETAG_COLOR := Color(0.29, 0.87, 0.50, 1.0)
const MAX_BUBBLE_LINES := 6
const MAX_CHARS_PER_LINE := 24
const PHOTO_DEFAULT_DURATION_MS := 20000
const THINKING_STEP_MS := 450

var _name_label: Label3D = null
var _bubble_container: Node3D = null
var _bubble_label: Label3D = null
var _bubble_bg: MeshInstance3D = null
var _bubble_expires_at_ms: int = 0
var _bubble_height: float = 0.28

var _is_thinking: bool = false
var _thinking_base_text: String = "思考中"
var _thinking_dot_phase: int = 1
var _thinking_next_dot_ms: int = 0

var _photo_container: Node3D = null
var _photo_bg: MeshInstance3D = null
var _photo_mesh: MeshInstance3D = null
var _photo_title: Label3D = null
var _photo_mat: StandardMaterial3D = null
var _photo_expires_at_ms: int = 0
var _photo_height: float = 0.0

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
	mat.albedo_color = Color(0.98, 0.99, 1.0, 0.95)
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

	# Photo card container
	_photo_container = Node3D.new()
	_photo_container.visible = false
	add_child(_photo_container)

	_photo_bg = MeshInstance3D.new()
	_photo_bg.mesh = QuadMesh.new()
	var pbg_mat := StandardMaterial3D.new()
	pbg_mat.albedo_color = Color(0.98, 0.99, 1.0, 0.96)
	pbg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pbg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pbg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_photo_bg.material_override = pbg_mat
	_photo_container.add_child(_photo_bg)

	_photo_mesh = MeshInstance3D.new()
	_photo_mesh.mesh = QuadMesh.new()
	_photo_mesh.position = Vector3(0.0, -0.04, 0.004)
	_photo_mat = StandardMaterial3D.new()
	_photo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_photo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_photo_mesh.material_override = _photo_mat
	_photo_container.add_child(_photo_mesh)

	_photo_title = Label3D.new()
	_photo_title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_photo_title.font_size = 24
	_photo_title.pixel_size = 0.0036
	_photo_title.outline_size = 0
	_photo_title.modulate = Color(0.10, 0.14, 0.22, 1.0)
	_photo_title.render_priority = 3
	_photo_container.add_child(_photo_title)


func set_nametag_visible(vis: bool) -> void:
	if _name_label != null:
		_name_label.visible = vis


func set_player_name(player_name: String) -> void:
	if _name_label != null:
		_name_label.text = player_name


func set_base_height(head_height: float) -> void:
	_base_height = maxf(1.2, head_height + 0.16)
	if _name_label != null:
		_name_label.position.y = _base_height
	_update_stack_positions()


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
	_is_thinking = false
	_apply_text_bubble(cleaned)
	var duration_ms := mini(12000, maxi(5200, 5200 + maxi(0, cleaned.length() - 20) * 65))
	_bubble_expires_at_ms = Time.get_ticks_msec() + duration_ms


func set_thinking(active: bool, base_text: String = "思考中", ttl_ms: int = 30000) -> void:
	if not active:
		if _is_thinking:
			_is_thinking = false
			_bubble_container.visible = false
			_update_stack_positions()
		return

	_is_thinking = true
	_thinking_base_text = base_text.strip_edges()
	if _thinking_base_text.is_empty():
		_thinking_base_text = "思考中"
	_thinking_dot_phase = 1
	var now := Time.get_ticks_msec()
	_thinking_next_dot_ms = now + THINKING_STEP_MS
	_bubble_expires_at_ms = now + clampi(ttl_ms, 1000, 120000)
	_apply_text_bubble(_thinking_base_text + ".")


func show_photo_bubble(image_b64: String, mime_type: String = "image/jpeg", sender_name: String = "", duration_ms: int = PHOTO_DEFAULT_DURATION_MS) -> bool:
	var raw := Marshalls.base64_to_raw(image_b64.strip_edges())
	if raw.is_empty():
		return false

	var img := Image.new()
	var err := ERR_INVALID_DATA
	var ml := mime_type.to_lower()
	if "png" in ml:
		err = img.load_png_from_buffer(raw)
	elif "webp" in ml:
		err = img.load_webp_from_buffer(raw)
	else:
		err = img.load_jpg_from_buffer(raw)
	if err != OK:
		err = img.load_png_from_buffer(raw)
	if err != OK:
		err = img.load_jpg_from_buffer(raw)
	if err != OK or img.is_empty():
		return false

	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_photo_mat.albedo_texture = tex

	var img_w := maxi(1, img.get_width())
	var img_h := maxi(1, img.get_height())
	var aspect := float(img_w) / float(img_h)
	var photo_w := 1.15
	var photo_h := photo_w / aspect
	if photo_h > 0.90:
		photo_h = 0.90
		photo_w = photo_h * aspect

	var pad_x := 0.08
	var header_h := 0.11
	var pad_bottom := 0.06
	var box_w := photo_w + pad_x * 2.0
	var box_h := header_h + photo_h + pad_bottom

	(_photo_bg.mesh as QuadMesh).size = Vector2(box_w, box_h)
	(_photo_mesh.mesh as QuadMesh).size = Vector2(photo_w, photo_h)
	_photo_mesh.position = Vector3(0.0, -(header_h - pad_bottom) * 0.5, 0.004)
	_photo_title.position = Vector3(0.0, box_h * 0.5 - header_h * 0.55, 0.005)
	_photo_title.text = "📷 " + (sender_name if not sender_name.is_empty() else "Photo")

	_photo_height = box_h
	_photo_expires_at_ms = Time.get_ticks_msec() + maxi(2000, duration_ms)
	_photo_container.visible = true
	_update_stack_positions()
	return true


func _apply_text_bubble(text: String) -> void:
	var wrapped := _wrap_lines(text)
	var line_count := wrapped.size()
	var max_cols := 4
	for line in wrapped:
		max_cols = maxi(max_cols, _display_cols(line))

	var width := clampf(float(max_cols) * 0.055 + 0.24, 0.48, 1.75)
	var height := float(line_count) * 0.165 + 0.14

	_bubble_label.text = "\n".join(wrapped)
	if _bubble_bg != null and _bubble_bg.mesh is QuadMesh:
		(_bubble_bg.mesh as QuadMesh).size = Vector2(width, height)

	_bubble_height = height
	_bubble_container.visible = true
	_update_stack_positions()


func _update_stack_positions() -> void:
	var cursor_y := _base_height + 0.18
	if _photo_container != null and _photo_container.visible:
		_photo_container.position.y = cursor_y + _photo_height * 0.5
		cursor_y += _photo_height + 0.12
	if _bubble_container != null:
		_bubble_container.position.y = cursor_y + _bubble_height * 0.5


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _speaking_until_ms > 0 and now > _speaking_until_ms:
		_speaking_until_ms = 0
		if _name_label != null:
			_name_label.modulate = BASE_NAMETAG_COLOR

	var layout_dirty := false
	if _bubble_container != null and _bubble_container.visible:
		if now > _bubble_expires_at_ms:
			_bubble_container.visible = false
			_is_thinking = false
			layout_dirty = true
		elif _is_thinking and now >= _thinking_next_dot_ms:
			_thinking_dot_phase = (_thinking_dot_phase % 3) + 1
			_thinking_next_dot_ms = now + THINKING_STEP_MS
			var dots := ".".repeat(_thinking_dot_phase)
			_apply_text_bubble(_thinking_base_text + dots)

	if _photo_container != null and _photo_container.visible and now > _photo_expires_at_ms:
		_photo_container.visible = false
		layout_dirty = true

	if layout_dirty:
		_update_stack_positions()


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
