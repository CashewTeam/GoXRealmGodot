class_name XrSpatialUiPanel
extends Node3D

## Spatial 3D UI panel rendering a SubViewport Control onto a QuadMesh (+Z front)
## with a dedicated Area3D collider on collision_layer = 1 << 15.

const UI_COLLISION_LAYER: int = 1 << 15

var _pixel_size: Vector2i = Vector2i(512, 512)
var _physical_size: Vector2 = Vector2(0.5, 0.5)

var _viewport: SubViewport = null
var _mesh_instance: MeshInstance3D = null
var _quad_mesh: QuadMesh = null
var _material: StandardMaterial3D = null
var _area: Area3D = null
var _collision_shape: CollisionShape3D = null
var _box_shape: BoxShape3D = null

var _mounted_control: Control = null
var _is_hovered: bool = false
var _was_pressed: bool = false
var _last_pointer_pos: Vector2 = Vector2.ZERO


func _init() -> void:
	_ensure_nodes()


func _ready() -> void:
	_ensure_nodes()
	_sync_active_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_EXIT_TREE:
		_sync_active_state()


func _ensure_nodes() -> void:
	if _viewport != null:
		return

	_viewport = SubViewport.new()
	_viewport.name = "UiViewport"
	_viewport.size = _pixel_size
	_viewport.transparent_bg = true
	_viewport.gui_disable_input = false
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_viewport)

	_quad_mesh = QuadMesh.new()
	_quad_mesh.size = _physical_size

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_material.albedo_texture = _viewport.get_texture()

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "QuadMesh"
	_mesh_instance.mesh = _quad_mesh
	_mesh_instance.material_override = _material
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)

	_area = Area3D.new()
	_area.name = "UiHitArea"
	_area.collision_layer = UI_COLLISION_LAYER
	_area.collision_mask = 0
	_area.monitoring = false
	_area.monitorable = false
	_area.input_ray_pickable = false
	add_child(_area)

	_box_shape = BoxShape3D.new()
	_box_shape.size = Vector3(_physical_size.x, _physical_size.y, 0.01)

	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "UiBoxShape"
	_collision_shape.shape = _box_shape
	_area.add_child(_collision_shape)


func _sync_active_state() -> void:
	if _viewport == null or _collision_shape == null:
		return
	var active := visible and (not is_inside_tree() or is_visible_in_tree())
	_collision_shape.disabled = not active
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if active else SubViewport.UPDATE_DISABLED
	if not active and _is_hovered:
		clear_hover()


func configure(pixel_size: Vector2i, physical_size: Vector2) -> void:
	_ensure_nodes()
	_pixel_size = Vector2i(maxi(1, pixel_size.x), maxi(1, pixel_size.y))
	_physical_size = Vector2(maxf(0.001, physical_size.x), maxf(0.001, physical_size.y))
	_viewport.size = _pixel_size
	_quad_mesh.size = _physical_size
	_box_shape.size = Vector3(_physical_size.x, _physical_size.y, 0.01)
	_material.albedo_texture = _viewport.get_texture()
	if _mounted_control != null and is_instance_valid(_mounted_control):
		_mounted_control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func mount_control(ctrl: Control) -> void:
	_ensure_nodes()
	if ctrl == null:
		return
	if _mounted_control != null and _mounted_control != ctrl:
		unmount_control()
	var old_parent := ctrl.get_parent()
	if old_parent != null and old_parent != _viewport:
		old_parent.remove_child(ctrl)
	if ctrl.get_parent() != _viewport:
		_viewport.add_child(ctrl)
	_mounted_control = ctrl
	ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func unmount_control() -> Control:
	var prev := _mounted_control
	_mounted_control = null
	if prev != null and is_instance_valid(prev) and prev.get_parent() == _viewport:
		_viewport.remove_child(prev)
	return prev


func get_mounted_control() -> Control:
	if _mounted_control != null and not is_instance_valid(_mounted_control):
		_mounted_control = null
	return _mounted_control


func get_sub_viewport() -> SubViewport:
	_ensure_nodes()
	return _viewport


func get_area() -> Area3D:
	_ensure_nodes()
	return _area


func get_pixel_size() -> Vector2i:
	return _pixel_size


func get_physical_size() -> Vector2:
	return _physical_size


func world_point_to_viewport(world_pt: Vector3) -> Vector2:
	var local_pt := to_local(world_pt) if is_inside_tree() else (transform.affine_inverse() * world_pt)
	var u := (local_pt.x / _physical_size.x) + 0.5
	var v := 0.5 - (local_pt.y / _physical_size.y)
	var px := clampf(u, 0.0, 1.0) * float(_pixel_size.x)
	var py := clampf(v, 0.0, 1.0) * float(_pixel_size.y)
	return Vector2(px, py)


func dispatch_pointer(
	world_pt: Vector3,
	pressed: bool,
	just_pressed: bool,
	just_released: bool,
	scroll_delta: float = 0.0
) -> void:
	_ensure_nodes()
	var vp_pos := world_point_to_viewport(world_pt)
	var rel := (vp_pos - _last_pointer_pos) if _is_hovered else Vector2.ZERO

	var motion := InputEventMouseMotion.new()
	motion.position = vp_pos
	motion.global_position = vp_pos
	motion.relative = rel
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	_viewport.push_input(motion, true)

	_last_pointer_pos = vp_pos
	_is_hovered = true

	if just_pressed:
		var press_ev := InputEventMouseButton.new()
		press_ev.button_index = MOUSE_BUTTON_LEFT
		press_ev.pressed = true
		press_ev.button_mask = MOUSE_BUTTON_MASK_LEFT
		press_ev.position = vp_pos
		press_ev.global_position = vp_pos
		_viewport.push_input(press_ev, true)
		_was_pressed = true

	if just_released:
		var rel_ev := InputEventMouseButton.new()
		rel_ev.button_index = MOUSE_BUTTON_LEFT
		rel_ev.pressed = false
		rel_ev.button_mask = 0
		rel_ev.position = vp_pos
		rel_ev.global_position = vp_pos
		_viewport.push_input(rel_ev, true)
		_was_pressed = false
	elif not pressed and _was_pressed:
		var fallback_rel := InputEventMouseButton.new()
		fallback_rel.button_index = MOUSE_BUTTON_LEFT
		fallback_rel.pressed = false
		fallback_rel.button_mask = 0
		fallback_rel.position = vp_pos
		fallback_rel.global_position = vp_pos
		_viewport.push_input(fallback_rel, true)
		_was_pressed = false

	if absf(scroll_delta) > 0.001:
		var wheel_btn := MOUSE_BUTTON_WHEEL_UP if scroll_delta > 0.0 else MOUSE_BUTTON_WHEEL_DOWN
		var scroll_press := InputEventMouseButton.new()
		scroll_press.button_index = wheel_btn
		scroll_press.pressed = true
		scroll_press.factor = absf(scroll_delta)
		scroll_press.position = vp_pos
		scroll_press.global_position = vp_pos
		_viewport.push_input(scroll_press, true)

		var scroll_rel := InputEventMouseButton.new()
		scroll_rel.button_index = wheel_btn
		scroll_rel.pressed = false
		scroll_rel.factor = absf(scroll_delta)
		scroll_rel.position = vp_pos
		scroll_rel.global_position = vp_pos
		_viewport.push_input(scroll_rel, true)


func clear_hover() -> void:
	if not _is_hovered or _viewport == null:
		return
	if _was_pressed:
		var rel_ev := InputEventMouseButton.new()
		rel_ev.button_index = MOUSE_BUTTON_LEFT
		rel_ev.pressed = false
		rel_ev.button_mask = 0
		rel_ev.position = _last_pointer_pos
		rel_ev.global_position = _last_pointer_pos
		_viewport.push_input(rel_ev, true)
		_was_pressed = false
	var exit_motion := InputEventMouseMotion.new()
	exit_motion.position = Vector2(-10.0, -10.0)
	exit_motion.global_position = Vector2(-10.0, -10.0)
	exit_motion.relative = Vector2.ZERO
	_viewport.push_input(exit_motion, true)
	_is_hovered = false
