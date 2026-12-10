class_name XrSpatialUiPanel
extends Node3D

## Spatial 3D UI panel rendering a SubViewport Control onto a QuadMesh (+Z front)
## with a dedicated Area3D collider on collision_layer = 1 << 15.

const UI_COLLISION_LAYER: int = 1 << 15
const CLICK_DRAG_DEADZONE_PX: float = 14.0
const HAND_SCROLL_DEADZONE_PX: float = 24.0
const HAND_SCROLL_PIXELS_PER_NOTCH: float = 28.0
const MAX_WHEEL_STEPS_PER_FRAME: int = 6

var grip_repositionable: bool = false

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
var _press_origin_vp: Vector2 = Vector2.ZERO
var _drag_unlocked: bool = false
var _hand_drag_scrolling: bool = false
var _hand_scroll_last_y: float = 0.0
var _press_control_is_draggable: bool = false
var _scroll_accum: float = 0.0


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
	_viewport.handle_input_locally = true
	_viewport.gui_disable_input = false
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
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
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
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


func _local_point_to_viewport(local_pt: Vector3) -> Vector2:
	var u := (local_pt.x / _physical_size.x) + 0.5
	var v := 0.5 - (local_pt.y / _physical_size.y)
	var px := clampf(u, 0.0, 1.0) * float(_pixel_size.x)
	var py := clampf(v, 0.0, 1.0) * float(_pixel_size.y)
	return Vector2(px, py)


func world_point_to_viewport(world_pt: Vector3) -> Vector2:
	var local_pt := to_local(world_pt) if is_inside_tree() else (transform.affine_inverse() * world_pt)
	return _local_point_to_viewport(local_pt)


func intersect_ray(
	ray_origin: Vector3,
	ray_dir: Vector3,
	max_distance: float = 4.0,
	allow_backface: bool = false
) -> Dictionary:
	_ensure_nodes()
	if not visible or (is_inside_tree() and not is_visible_in_tree()):
		return {}
	if ray_dir.length_squared() < 1e-8:
		return {}

	var dir := ray_dir.normalized()
	var inv_xf := global_transform.affine_inverse() if is_inside_tree() else transform.affine_inverse()
	var local_origin := inv_xf * ray_origin
	# Keep local_dir unnormalized so `t` remains world-space distance even when parents are scaled.
	var local_dir := inv_xf.basis * dir
	if absf(local_dir.z) < 1e-6:
		return {}
	if not allow_backface and local_dir.z >= 0.0:
		return {}

	var t := -local_origin.z / local_dir.z
	if t < 0.0 or t > max_distance:
		return {}

	var local_hit := local_origin + local_dir * t
	var half_w := _physical_size.x * 0.5 + 1e-5
	var half_h := _physical_size.y * 0.5 + 1e-5
	if absf(local_hit.x) > half_w or absf(local_hit.y) > half_h:
		return {}

	var world_hit := ray_origin + dir * t
	return {
		"hit": true,
		"position": world_hit,
		"distance": t,
		"local_point": local_hit,
		"viewport_pos": _local_point_to_viewport(local_hit),
		"front_facing": local_dir.z < 0.0,
	}


func _is_control_native_draggable(ctrl: Variant) -> bool:
	var cur: Node = ctrl as Node
	while cur != null and cur is Control:
		if cur is Slider or cur is ScrollBar or cur is LineEdit or cur is TextEdit:
			return true
		cur = cur.get_parent()
	return false


func _push_mouse_motion(pos: Vector2, rel: Vector2, mask: int) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	motion.relative = rel
	motion.button_mask = mask
	_viewport.push_input(motion, true)


func _push_left_button(pos: Vector2, pressed: bool) -> void:
	var btn_ev := InputEventMouseButton.new()
	btn_ev.button_index = MOUSE_BUTTON_LEFT
	btn_ev.pressed = pressed
	btn_ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	btn_ev.position = pos
	btn_ev.global_position = pos
	_viewport.push_input(btn_ev, true)


func dispatch_pointer(
	world_pt: Vector3,
	pressed: bool,
	just_pressed: bool,
	just_released: bool,
	scroll_delta: float = 0.0,
	is_hand_input: bool = false
) -> void:
	_ensure_nodes()
	var vp_pos := world_point_to_viewport(world_pt)

	if just_pressed:
		var hover_rel := (vp_pos - _last_pointer_pos) if _is_hovered else Vector2.ZERO
		_push_mouse_motion(vp_pos, hover_rel, 0)
		_last_pointer_pos = vp_pos
		_is_hovered = true
		_press_origin_vp = vp_pos
		_drag_unlocked = false
		_hand_drag_scrolling = false
		_hand_scroll_last_y = vp_pos.y
		_press_control_is_draggable = _is_control_native_draggable(_viewport.gui_get_hovered_control())

	var effective_vp := vp_pos
	if _was_pressed and (pressed or just_released) and not _drag_unlocked:
		if vp_pos.distance_to(_press_origin_vp) <= CLICK_DRAG_DEADZONE_PX:
			effective_vp = _press_origin_vp
		else:
			_drag_unlocked = true

	if is_hand_input and _was_pressed and pressed and not just_pressed and not _press_control_is_draggable:
		if not _hand_drag_scrolling:
			var dx := absf(vp_pos.x - _press_origin_vp.x)
			var dy := absf(vp_pos.y - _press_origin_vp.y)
			if dy >= HAND_SCROLL_DEADZONE_PX and dy > dx * 1.35:
				_hand_drag_scrolling = true
				_hand_scroll_last_y = vp_pos.y
				# Cancel pending left click off-panel so buttons inside ScrollContainer do not click on swipe.
				_push_mouse_motion(Vector2(-10.0, -10.0), Vector2.ZERO, MOUSE_BUTTON_MASK_LEFT)
				_push_left_button(Vector2(-10.0, -10.0), false)
				_was_pressed = false

	var scroll_pos := effective_vp
	if _hand_drag_scrolling:
		if pressed and not just_released:
			var step_dy := vp_pos.y - _hand_scroll_last_y
			_hand_scroll_last_y = vp_pos.y
			scroll_delta += step_dy / HAND_SCROLL_PIXELS_PER_NOTCH
			scroll_pos = _press_origin_vp
		else:
			_hand_drag_scrolling = false
			scroll_pos = _press_origin_vp

	if _hand_drag_scrolling:
		_last_pointer_pos = vp_pos
		_is_hovered = true
	else:
		if not just_pressed:
			var rel := (effective_vp - _last_pointer_pos) if _is_hovered else Vector2.ZERO
			_push_mouse_motion(effective_vp, rel, MOUSE_BUTTON_MASK_LEFT if pressed else 0)
			_last_pointer_pos = effective_vp
			_is_hovered = true

		if just_pressed:
			_push_left_button(effective_vp, true)
			_was_pressed = true

		if just_released:
			if _was_pressed:
				_push_left_button(effective_vp, false)
				_was_pressed = false
		elif not pressed and _was_pressed:
			_push_left_button(effective_vp, false)
			_was_pressed = false

	if absf(scroll_delta) > 0.0001:
		if not is_zero_approx(_scroll_accum) and signf(scroll_delta) != signf(_scroll_accum):
			_scroll_accum = 0.0
		_scroll_accum += scroll_delta
		var steps := mini(int(absf(_scroll_accum)), MAX_WHEEL_STEPS_PER_FRAME)
		if steps > 0:
			var wheel_btn := MOUSE_BUTTON_WHEEL_UP if _scroll_accum > 0.0 else MOUSE_BUTTON_WHEEL_DOWN
			_scroll_accum -= signf(_scroll_accum) * float(steps)
			for _i in range(steps):
				var scroll_press := InputEventMouseButton.new()
				scroll_press.button_index = wheel_btn
				scroll_press.pressed = true
				scroll_press.factor = 1.0
				scroll_press.position = scroll_pos
				scroll_press.global_position = scroll_pos
				_viewport.push_input(scroll_press, true)

				var scroll_rel := InputEventMouseButton.new()
				scroll_rel.button_index = wheel_btn
				scroll_rel.pressed = false
				scroll_rel.factor = 1.0
				scroll_rel.position = scroll_pos
				scroll_rel.global_position = scroll_pos
				_viewport.push_input(scroll_rel, true)


func clear_hover() -> void:
	_drag_unlocked = false
	_hand_drag_scrolling = false
	_press_control_is_draggable = false
	_scroll_accum = 0.0
	if not _is_hovered or _viewport == null:
		return
	if _was_pressed:
		_push_left_button(_last_pointer_pos, false)
		_was_pressed = false
	_push_mouse_motion(Vector2(-10.0, -10.0), Vector2.ZERO, 0)
	_is_hovered = false
