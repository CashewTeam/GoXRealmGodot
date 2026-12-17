class_name XrControllerVisual3D
extends Node3D

## VR controller 3D visual attached to grip_pose.
## Uses imported scenes and textures on Quest. Desktop also supports raw FBX/PNG.

const MODEL_LEFT_PATH := "res://assets/xr/controllers/MetaQuestTouchPlus_Left.fbx"
const MODEL_RIGHT_PATH := "res://assets/xr/controllers/MetaQuestTouchPlus_Right.fbx"
const ALBEDO_LEFT_PATH := "res://assets/xr/controllers/MetaQuestTouchPlus_Left_BaseColor_AO.png"
const ALBEDO_RIGHT_PATH := "res://assets/xr/controllers/MetaQuestTouchPlus_right_BaseColor_AO.png"
const NORMAL_PATH := "res://assets/xr/controllers/MetaQuestTouchPlus_Normals.png"
const ORM_PATH := "res://assets/xr/controllers/MetaQuestTouchPlus_ORM.png"
const BATTERY_PATH := "res://assets/xr/controllers/batteryIndicatorTexture32.png"

const CONTROLLER_VISUAL_PITCH_OFFSET_DEG: float = -18.0

static var _tex_cache: Dictionary = {}

var is_left: bool = true

var _using_official_model: bool = false
var _model_pivot: Node3D = null
var _skeleton: Skeleton3D = null
var _bone_rest: Dictionary = {}
var _trig_bone_idx: int = -1
var _grip_bone_idx: int = -1
var _stick_bone_idx: int = -1
var _ax_bone_idx: int = -1
var _by_bone_idx: int = -1
var _menu_bone_idx: int = -1

# Procedural fallback nodes/materials
var _accent_color: Color = Color(0.22, 0.74, 0.97, 1.0)
var _body_mat: StandardMaterial3D = null
var _accent_mat: StandardMaterial3D = null
var _trigger_mat: StandardMaterial3D = null
var _grip_mat: StandardMaterial3D = null
var _ax_mat: StandardMaterial3D = null
var _by_mat: StandardMaterial3D = null
var _menu_mat: StandardMaterial3D = null

var _stick_pivot: Node3D = null
var _trigger_pivot: Node3D = null
var _grip_mesh: MeshInstance3D = null
var _ax_btn: MeshInstance3D = null
var _by_btn: MeshInstance3D = null
var _menu_btn: MeshInstance3D = null

var _grip_rest_x: float = 0.0
var _btn_rest_y: float = 0.015


func _init(left: bool = true) -> void:
	is_left = left
	_accent_color = Color(0.22, 0.74, 0.97, 1.0) if is_left else Color(0.20, 0.88, 0.65, 1.0)
	_build_visuals()


func configure(left: bool) -> void:
	if is_left != left:
		is_left = left
		_accent_color = Color(0.22, 0.74, 0.97, 1.0) if is_left else Color(0.20, 0.88, 0.65, 1.0)
		if _using_official_model and _model_pivot != null:
			remove_child(_model_pivot)
			_model_pivot.queue_free()
			_model_pivot = null
			_skeleton = null
			_bone_rest.clear()
			_using_official_model = false
			_build_visuals()
			return
	_accent_color = Color(0.22, 0.74, 0.97, 1.0) if is_left else Color(0.20, 0.88, 0.65, 1.0)
	if _accent_mat != null:
		_accent_mat.albedo_color = _accent_color
	var side_sign := -1.0 if is_left else 1.0
	_grip_rest_x = -0.019 * side_sign
	if _grip_mesh != null:
		_grip_mesh.position.x = _grip_rest_x
	if _menu_btn != null:
		_menu_btn.position.x = -0.014 * side_sign


func is_using_official_model() -> bool:
	return _using_official_model


func get_visual_bounds_size() -> Vector3:
	var combined := AABB()
	var has_aabb := false
	var stack: Array[Dictionary] = [{ "node": self, "xf": Transform3D.IDENTITY }]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"]
		var xf: Transform3D = item["xf"]
		for ch in n.get_children():
			if not (ch is Node3D):
				continue
			var n3 := ch as Node3D
			var ch_xf := xf * n3.transform
			if n3 is MeshInstance3D:
				var mi := n3 as MeshInstance3D
				if mi.visible and mi.mesh != null:
					var mesh_aabb := ch_xf * mi.get_aabb()
					if not has_aabb:
						combined = mesh_aabb
						has_aabb = true
					else:
						combined = combined.merge(mesh_aabb)
			stack.append({ "node": n3, "xf": ch_xf })
	return combined.size if has_aabb else Vector3.ZERO


static func _load_texture(res_path: String) -> Texture2D:
	if _tex_cache.has(res_path):
		return _tex_cache[res_path] as Texture2D
	if OS.has_feature("quest") and ResourceLoader.exists(res_path):
		var imported := ResourceLoader.load(res_path) as Texture2D
		_tex_cache[res_path] = imported
		return imported
	if not FileAccess.file_exists(res_path):
		return null
	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(bytes) != OK:
		return null
	img.generate_mipmaps(res_path == NORMAL_PATH)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[res_path] = tex
	return tex


func _make_mat(col: Color, roughness: float = 0.5, metallic: float = 0.1, unshaded: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mat.roughness = roughness
		mat.metallic = metallic
	return mat


func _build_visuals() -> void:
	if _try_build_official_model():
		_using_official_model = true
		return
	_using_official_model = false
	_build_procedural_fallback()


func _load_controller_scene(model_path: String) -> Node:
	if OS.has_feature("quest") and ResourceLoader.exists(model_path):
		var scene := ResourceLoader.load(model_path) as PackedScene
		return scene.instantiate() if scene != null else null
	if not FileAccess.file_exists(model_path):
		return null
	var raw_txt := FileAccess.get_file_as_string(model_path)
	var bytes := PackedByteArray()
	if not raw_txt.is_empty():
		var rx := RegEx.new()
		rx.compile('(?m)(FileName|RelativeFilename):\\s*"[^"]+"')
		bytes = rx.sub(raw_txt, '$1: ""', true).to_utf8_buffer()
	else:
		bytes = FileAccess.get_file_as_bytes(model_path)
	if bytes.is_empty():
		return null

	var doc := FBXDocument.new()
	var state := FBXState.new()
	var err := doc.append_from_buffer(bytes, "res://assets/xr/controllers/", state)
	if err != OK:
		return null
	return doc.generate_scene(state)


func _try_build_official_model() -> bool:
	var scene_root := _load_controller_scene(MODEL_LEFT_PATH if is_left else MODEL_RIGHT_PATH)
	if scene_root == null:
		return false

	_model_pivot = Node3D.new()
	_model_pivot.name = "OfficialControllerPivot"
	# Meta Touch Plus FBX faces +Z forward, +Y up; flip Y 180 deg to -Z forward then pitch -18 deg.
	_model_pivot.quaternion = (
		Quaternion(Vector3.RIGHT, deg_to_rad(CONTROLLER_VISUAL_PITCH_OFFSET_DEG))
		* Quaternion(Vector3.UP, PI)
	).normalized()
	add_child(_model_pivot)
	_model_pivot.add_child(scene_root)

	var albedo_tex := _load_texture(ALBEDO_LEFT_PATH if is_left else ALBEDO_RIGHT_PATH)
	var normal_tex := _load_texture(NORMAL_PATH)
	var orm_tex := _load_texture(ORM_PATH)
	var battery_tex := _load_texture(BATTERY_PATH)

	var main_mat := StandardMaterial3D.new()
	main_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	main_mat.albedo_color = Color.WHITE
	if albedo_tex != null:
		main_mat.albedo_texture = albedo_tex
	if orm_tex != null:
		main_mat.ao_enabled = true
		main_mat.ao_texture = orm_tex
		main_mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		main_mat.roughness = 1.0
		main_mat.roughness_texture = orm_tex
		main_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		main_mat.metallic = 1.0
		main_mat.metallic_texture = orm_tex
		main_mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	else:
		main_mat.roughness = 0.55
		main_mat.metallic = 0.1
	if normal_tex != null:
		main_mat.normal_enabled = true
		main_mat.normal_texture = normal_tex

	var battery_mat := StandardMaterial3D.new()
	battery_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	battery_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	battery_mat.albedo_color = Color.WHITE
	if battery_tex != null:
		battery_mat.albedo_texture = battery_tex

	var max_axis := 0.0
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		if cur is Skeleton3D and _skeleton == null:
			_skeleton = cur as Skeleton3D
		elif cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if "battery" in mi.name.to_lower():
				mi.material_override = battery_mat
			else:
				mi.material_override = main_mat

	# Only apply cm->m 0.01 scale if FBXDocument did NOT already scale RootNode down.
	var total_sz := get_visual_bounds_size()
	max_axis = maxf(total_sz.x, maxf(total_sz.y, total_sz.z))
	if max_axis > 1.0 and scene_root is Node3D:
		(scene_root as Node3D).scale *= 0.01

	_cache_official_bones()
	return true


func _cache_official_bones() -> void:
	_bone_rest.clear()
	_trig_bone_idx = -1
	_grip_bone_idx = -1
	_stick_bone_idx = -1
	_ax_bone_idx = -1
	_by_bone_idx = -1
	_menu_bone_idx = -1
	if _skeleton == null:
		return

	var prefix := "left_" if is_left else "right_"
	_trig_bone_idx = _skeleton.find_bone(prefix + "b_trigger_front")
	_grip_bone_idx = _skeleton.find_bone(prefix + "b_trigger_grip")
	_stick_bone_idx = _skeleton.find_bone(prefix + "b_thumbstick")
	_menu_bone_idx = _skeleton.find_bone(prefix + "b_button_oculus")
	_ax_bone_idx = _skeleton.find_bone("b_button_x" if is_left else "b_button_a")
	_by_bone_idx = _skeleton.find_bone("b_button_y" if is_left else "b_button_b")

	for idx: int in [_trig_bone_idx, _grip_bone_idx, _stick_bone_idx, _ax_bone_idx, _by_bone_idx, _menu_bone_idx]:
		if idx >= 0:
			_bone_rest[idx] = _skeleton.get_bone_pose(idx)


func _build_procedural_fallback() -> void:
	if _body_mat != null:
		return

	var side_sign := -1.0 if is_left else 1.0
	_body_mat = _make_mat(Color(0.11, 0.13, 0.18, 1.0), 0.55, 0.15)
	var plate_mat := _make_mat(Color(0.17, 0.20, 0.27, 1.0), 0.42, 0.25)
	_accent_mat = _make_mat(_accent_color, 0.3, 0.0, true)
	_trigger_mat = _make_mat(Color(0.24, 0.28, 0.36, 1.0), 0.4, 0.2)
	_grip_mat = _make_mat(Color(0.24, 0.28, 0.36, 1.0), 0.4, 0.2)
	_ax_mat = _make_mat(Color(0.75, 0.82, 0.94, 1.0), 0.35, 0.1)
	_by_mat = _make_mat(Color(0.75, 0.82, 0.94, 1.0), 0.35, 0.1)
	_menu_mat = _make_mat(Color(0.48, 0.55, 0.68, 1.0), 0.4, 0.1)

	var body_root := Node3D.new()
	body_root.name = "ProceduralFallbackPivot"
	body_root.quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(CONTROLLER_VISUAL_PITCH_OFFSET_DEG))
	add_child(body_root)

	var handle := MeshInstance3D.new()
	handle.name = "Handle"
	var handle_mesh := CapsuleMesh.new()
	handle_mesh.radius = 0.017
	handle_mesh.height = 0.115
	handle_mesh.radial_segments = 14
	handle.mesh = handle_mesh
	handle.material_override = _body_mat
	handle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	handle.rotation_degrees = Vector3(-58.0, 0.0, 0.0)
	handle.position = Vector3(0.0, -0.024, 0.032)
	body_root.add_child(handle)

	var plate := MeshInstance3D.new()
	plate.name = "Faceplate"
	var plate_mesh := CylinderMesh.new()
	plate_mesh.top_radius = 0.025
	plate_mesh.bottom_radius = 0.023
	plate_mesh.height = 0.018
	plate_mesh.radial_segments = 18
	plate.mesh = plate_mesh
	plate.material_override = plate_mat
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plate.position = Vector3(0.0, 0.004, 0.002)
	body_root.add_child(plate)

	var accent_ring := MeshInstance3D.new()
	accent_ring.name = "AccentRing"
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.022
	ring_mesh.outer_radius = 0.0245
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 8
	accent_ring.mesh = ring_mesh
	accent_ring.material_override = _accent_mat
	accent_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	accent_ring.position = Vector3(0.0, 0.012, 0.002)
	body_root.add_child(accent_ring)

	_stick_pivot = Node3D.new()
	_stick_pivot.name = "ThumbstickPivot"
	_stick_pivot.position = Vector3(0.006 * side_sign, 0.014, 0.002)
	body_root.add_child(_stick_pivot)

	var stick_stem := MeshInstance3D.new()
	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.003
	stem_mesh.bottom_radius = 0.0035
	stem_mesh.height = 0.010
	stick_stem.mesh = stem_mesh
	stick_stem.material_override = _body_mat
	stick_stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stick_stem.position = Vector3(0.0, 0.004, 0.0)
	_stick_pivot.add_child(stick_stem)

	var stick_cap := MeshInstance3D.new()
	var cap_mesh := CylinderMesh.new()
	cap_mesh.top_radius = 0.008
	cap_mesh.bottom_radius = 0.007
	cap_mesh.height = 0.003
	stick_cap.mesh = cap_mesh
	stick_cap.material_override = _menu_mat
	stick_cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stick_cap.position = Vector3(0.0, 0.009, 0.0)
	_stick_pivot.add_child(stick_cap)

	var btn_mesh := CylinderMesh.new()
	btn_mesh.top_radius = 0.0045
	btn_mesh.bottom_radius = 0.0045
	btn_mesh.height = 0.004
	btn_mesh.radial_segments = 12

	_ax_btn = MeshInstance3D.new()
	_ax_btn.name = "AxButton"
	_ax_btn.mesh = btn_mesh
	_ax_btn.material_override = _ax_mat
	_ax_btn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ax_btn.position = Vector3(-0.008 * side_sign, _btn_rest_y, 0.012)
	body_root.add_child(_ax_btn)

	_by_btn = MeshInstance3D.new()
	_by_btn.name = "ByButton"
	_by_btn.mesh = btn_mesh
	_by_btn.material_override = _by_mat
	_by_btn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_by_btn.position = Vector3(-0.004 * side_sign, _btn_rest_y, -0.008)
	body_root.add_child(_by_btn)

	_menu_btn = MeshInstance3D.new()
	_menu_btn.name = "MenuButton"
	_menu_btn.mesh = btn_mesh
	_menu_btn.material_override = _menu_mat
	_menu_btn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_menu_btn.scale = Vector3(0.8, 1.0, 0.8)
	_menu_btn.position = Vector3(-0.014 * side_sign, _btn_rest_y, 0.002)
	body_root.add_child(_menu_btn)

	_trigger_pivot = Node3D.new()
	_trigger_pivot.name = "TriggerPivot"
	_trigger_pivot.position = Vector3(0.0, -0.012, -0.016)
	body_root.add_child(_trigger_pivot)

	var trig_mesh_inst := MeshInstance3D.new()
	var trig_box := BoxMesh.new()
	trig_box.size = Vector3(0.012, 0.022, 0.009)
	trig_mesh_inst.mesh = trig_box
	trig_mesh_inst.material_override = _trigger_mat
	trig_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trig_mesh_inst.position = Vector3(0.0, -0.010, -0.004)
	_trigger_pivot.add_child(trig_mesh_inst)

	_grip_rest_x = -0.019 * side_sign
	_grip_mesh = MeshInstance3D.new()
	_grip_mesh.name = "GripButton"
	var grip_box := BoxMesh.new()
	grip_box.size = Vector3(0.006, 0.018, 0.032)
	_grip_mesh.mesh = grip_box
	_grip_mesh.material_override = _grip_mat
	_grip_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grip_mesh.rotation_degrees = Vector3(-58.0, 0.0, 0.0)
	_grip_mesh.position = Vector3(_grip_rest_x, -0.024, 0.024)
	body_root.add_child(_grip_mesh)


func sync_state(
	tracked: bool,
	trigger: float = 0.0,
	grip: float = 0.0,
	stick: Vector2 = Vector2.ZERO,
	ax_pressed: bool = false,
	by_pressed: bool = false,
	menu_pressed: bool = false
) -> void:
	visible = tracked
	if not tracked:
		return

	var t_val := clampf(trigger, 0.0, 1.0)
	var g_val := clampf(grip, 0.0, 1.0)
	var side_sign := -1.0 if is_left else 1.0

	if _using_official_model and _skeleton != null:
		if _trig_bone_idx >= 0 and _bone_rest.has(_trig_bone_idx):
			var rest: Transform3D = _bone_rest[_trig_bone_idx]
			_skeleton.set_bone_pose_rotation(_trig_bone_idx, (rest.basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, t_val * 0.38)).normalized())
		if _grip_bone_idx >= 0 and _bone_rest.has(_grip_bone_idx):
			var rest_g: Transform3D = _bone_rest[_grip_bone_idx]
			_skeleton.set_bone_pose_position(_grip_bone_idx, rest_g.origin + rest_g.basis.x * (side_sign * g_val * 0.003))
		if _stick_bone_idx >= 0 and _bone_rest.has(_stick_bone_idx):
			var rest_s: Transform3D = _bone_rest[_stick_bone_idx]
			var tilt := Quaternion(Vector3.RIGHT, clampf(stick.y, -1.0, 1.0) * 0.30) * Quaternion(Vector3.BACK, -clampf(stick.x, -1.0, 1.0) * 0.30)
			_skeleton.set_bone_pose_rotation(_stick_bone_idx, (rest_s.basis.get_rotation_quaternion() * tilt).normalized())
		if _ax_bone_idx >= 0 and _bone_rest.has(_ax_bone_idx):
			var rest_ax: Transform3D = _bone_rest[_ax_bone_idx]
			_skeleton.set_bone_pose_position(_ax_bone_idx, rest_ax.origin - rest_ax.basis.y * (0.002 if ax_pressed else 0.0))
		if _by_bone_idx >= 0 and _bone_rest.has(_by_bone_idx):
			var rest_by: Transform3D = _bone_rest[_by_bone_idx]
			_skeleton.set_bone_pose_position(_by_bone_idx, rest_by.origin - rest_by.basis.y * (0.002 if by_pressed else 0.0))
		if _menu_bone_idx >= 0 and _bone_rest.has(_menu_bone_idx):
			var rest_m: Transform3D = _bone_rest[_menu_bone_idx]
			_skeleton.set_bone_pose_position(_menu_bone_idx, rest_m.origin - rest_m.basis.y * (0.002 if menu_pressed else 0.0))
		return

	if _stick_pivot != null:
		_stick_pivot.rotation = Vector3(-clampf(stick.y, -1.0, 1.0) * 0.35, 0.0, -clampf(stick.x, -1.0, 1.0) * 0.35)

	if _trigger_pivot != null:
		_trigger_pivot.rotation.x = t_val * 0.48
	if _trigger_mat != null:
		var base_t := Color(0.24, 0.28, 0.36, 1.0)
		var active_t := Color(0.20, 0.96, 0.68, 1.0)
		_trigger_mat.albedo_color = base_t.lerp(active_t, 1.0 if t_val >= 0.55 else t_val * 0.6)

	if _grip_mesh != null:
		_grip_mesh.position.x = _grip_rest_x + side_sign * (g_val * 0.004)
	if _grip_mat != null:
		var base_g := Color(0.24, 0.28, 0.36, 1.0)
		var active_g := Color(1.0, 0.78, 0.25, 1.0)
		_grip_mat.albedo_color = base_g.lerp(active_g, 1.0 if g_val >= 0.65 else g_val * 0.5)

	if _ax_btn != null:
		_ax_btn.position.y = _btn_rest_y - (0.002 if ax_pressed else 0.0)
	if _ax_mat != null:
		_ax_mat.albedo_color = Color(0.35, 0.95, 1.0, 1.0) if ax_pressed else Color(0.75, 0.82, 0.94, 1.0)

	if _by_btn != null:
		_by_btn.position.y = _btn_rest_y - (0.002 if by_pressed else 0.0)
	if _by_mat != null:
		_by_mat.albedo_color = Color(0.35, 0.95, 1.0, 1.0) if by_pressed else Color(0.75, 0.82, 0.94, 1.0)

	if _menu_btn != null:
		_menu_btn.position.y = _btn_rest_y - (0.002 if menu_pressed else 0.0)
	if _menu_mat != null:
		_menu_mat.albedo_color = Color(0.35, 0.95, 1.0, 1.0) if menu_pressed else Color(0.48, 0.55, 0.68, 1.0)
