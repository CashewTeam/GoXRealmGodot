class_name XrSpatialUiPanel
extends Node3D

## Spatial UI panel rendering a SubViewport onto a quad (+Z front)
## with a dedicated Area3D collider on collision_layer = 1 << 15.

const UI_COLLISION_LAYER: int = 1 << 15
const DEFAULT_POINTER_RANGE_M := 4.0
const CLICK_DRAG_DEADZONE_PX: float = 14.0
const HAND_SCROLL_DEADZONE_PX: float = 24.0
const HAND_SCROLL_PIXELS_PER_NOTCH: float = 28.0
const MAX_WHEEL_STEPS_PER_FRAME: int = 6
const FLICK_WINDOW_MS := 85
const MIN_FLICK_SPEED := 260.0 # Logical panel pixels per second.

signal hand_scroll_released(velocity_y: float)

var grip_repositionable: bool = false
var pointer_range_m := DEFAULT_POINTER_RANGE_M
var drag_target: XrSpatialUiPanel = null
## A touch surface handles its own pinch drags instead of emulated mouse wheels.
var hand_touch_control: Control = null
var manually_positioned := false
var max_drag_below_head := 0.65

var _pixel_size: Vector2i = Vector2i(512, 512)
var _physical_size: Vector2 = Vector2(0.5, 0.5)

var _viewport: SubViewport = null
var _layer: OpenXRCompositionLayerQuad = null
var _layer_copy_viewport: SubViewport = null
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
var _hand_touch_active := false
var _hand_touch_scrolled := false
var _hand_scroll_samples: Array[Vector2] = [] # (time in ms, panel Y in pixels)
var _scroll_accum: float = 0.0


func _init() -> void:
	_ensure_nodes()


func _ready() -> void:
	_ensure_nodes()
	_sync_active_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_EXIT_TREE:
		_sync_active_state()
	elif what == NOTIFICATION_PREDELETE:
		if RenderingServer.frame_pre_draw.is_connected(_sync_layer_transform):
			RenderingServer.frame_pre_draw.disconnect(_sync_layer_transform)
		if is_instance_valid(_layer):
			_layer.queue_free()
			_layer = null


func _ensure_nodes() -> void:
	if _viewport != null:
		return

	_viewport = SubViewport.new()
	_viewport.name = "UiViewport"
	_viewport.disable_3d = OS.has_feature("quest")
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
	if not active and _is_hovered:
		clear_hover()
	if is_instance_valid(_layer) and is_inside_tree():
		var output := _layer.layer_viewport
		_layer.enable_hole_punch = active
		if active:
			_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			if is_instance_valid(output):
				output.canvas_cull_mask = 0xffffffff
				output.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		elif is_instance_valid(output) and output.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
			if _layer_copy_viewport != null:
				_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			# Submit one transparent frame before pausing. UPDATE_ONCE would
			# replace the dynamic OpenXR swapchain with a static one.
			output.canvas_cull_mask = 0
			await RenderingServer.frame_post_draw
			if (not is_inside_tree() or not is_visible_in_tree()) and is_instance_valid(output):
				output.render_target_update_mode = SubViewport.UPDATE_DISABLED
				if is_instance_valid(_viewport) and _viewport == output:
					_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		else:
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	else:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED


func configure(pixel_size: Vector2i, physical_size: Vector2, texture_scale: float = 1.0) -> void:
	_ensure_nodes()
	_pixel_size = Vector2i(maxi(1, pixel_size.x), maxi(1, pixel_size.y))
	_physical_size = Vector2(maxf(0.001, physical_size.x), maxf(0.001, physical_size.y))
	# Controls and ray hits use logical pixels. Only the texture and font
	# rasterization scale up, so a higher resolution doesn't shrink the UI.
	_viewport.size = Vector2i((Vector2(_pixel_size) * texture_scale).round())
	_viewport.size_2d_override = _pixel_size if texture_scale > 1.0 else Vector2i.ZERO
	_viewport.size_2d_override_stretch = texture_scale > 1.0
	if texture_scale > 1.0:
		_viewport.oversampling = true
	_quad_mesh.size = _physical_size
	if _layer != null:
		_layer.quad_size = _physical_size
		if is_instance_valid(_layer_copy_viewport):
			_layer_copy_viewport.size = _viewport.size
	_box_shape.size = Vector3(_physical_size.x, _physical_size.y, 0.01)
	if _layer == null:
		_material.albedo_texture = _viewport.get_texture()
	if _mounted_control != null and is_instance_valid(_mounted_control):
		_mounted_control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func enable_openxr_layer(origin: XROrigin3D, order: int) -> bool:
	_ensure_nodes()
	if is_instance_valid(_layer):
		_layer.sort_order = order
		return true
	if origin == null:
		return false
	var layer := OpenXRCompositionLayerQuad.new()
	if not layer.is_natively_supported():
		layer.free()
		return false

	# Only GLES (gl_compatibility) flips the XR swapchain vertically without
	# flipping scissor rectangles. Forward+ Vulkan/D3D12 binds _viewport directly.
	var needs_gles_copy := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var layer_vp: SubViewport = _viewport
	if needs_gles_copy:
		var output := SubViewport.new()
		output.name = "LayerViewport"
		output.disable_3d = true
		output.size = _viewport.size
		output.transparent_bg = true
		output.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(output)
		_viewport.reparent(output)
		var surface := TextureRect.new()
		surface.texture = _viewport.get_texture()
		surface.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var copy_material := CanvasItemMaterial.new()
		copy_material.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		surface.material = copy_material
		output.add_child(surface)
		surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_layer_copy_viewport = output
		layer_vp = output

	# Keep the laser, hands and closer objects in front of the menu.
	# The Meta passthrough layer is behind the panels at order -100.
	layer.name = str(name) + "Layer"
	layer.sort_order = order
	layer.alpha_blend = true
	layer.quad_size = _physical_size
	layer.layer_viewport = layer_vp
	_mesh_instance.visible = false
	_material.albedo_texture = null
	# Parent to the XR origin so hiding a panel doesn't destroy the layer's
	# swapchain and leave stale textures on Quest / OpenXR runtimes.
	origin.add_child(layer)
	_layer = layer
	if not RenderingServer.frame_pre_draw.is_connected(_sync_layer_transform):
		RenderingServer.frame_pre_draw.connect(_sync_layer_transform)
	_sync_active_state()
	return true


func enable_quest_layer(origin: XROrigin3D, order: int) -> void:
	enable_openxr_layer(origin, order)


func get_openxr_layer() -> OpenXRCompositionLayerQuad:
	return _layer if is_instance_valid(_layer) else null


func is_openxr_layer_active() -> bool:
	return is_instance_valid(_layer)


func _sync_layer_transform() -> void:
	# Either the panel or the player origin can move independently.
	if is_inside_tree() and is_visible_in_tree() and is_instance_valid(_layer):
		_layer.global_transform = global_transform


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
	max_distance: float = DEFAULT_POINTER_RANGE_M,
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


func _push_left_button(pos: Vector2, pressed: bool, canceled: bool = false) -> void:
	var btn_ev := InputEventMouseButton.new()
	btn_ev.button_index = MOUSE_BUTTON_LEFT
	btn_ev.pressed = pressed
	btn_ev.canceled = canceled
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
		var hovered := _viewport.gui_get_hovered_control()
		_hand_touch_active = is_hand_input and hand_touch_control != null and hovered == hand_touch_control
		_hand_touch_scrolled = false
		_hand_scroll_samples.clear()
		_press_control_is_draggable = _hand_touch_active or _is_control_native_draggable(hovered)

	if _hand_touch_active:
		if not pressed or just_released:
			# Finger separation can deflect the ray. End at the last held position.
			_push_left_button(_last_pointer_pos, false, _hand_touch_scrolled)
			if _hand_touch_scrolled and just_released and is_hand_input:
				var speed := _hand_scroll_velocity(Time.get_ticks_msec())
				if absf(speed) >= MIN_FLICK_SPEED:
					hand_scroll_released.emit(speed)
			_was_pressed = false
			_hand_touch_active = false
			return
		var now := Time.get_ticks_msec()
		while not _hand_scroll_samples.is_empty() and now - _hand_scroll_samples[0].x > FLICK_WINDOW_MS:
			_hand_scroll_samples.pop_front()
		_hand_scroll_samples.append(Vector2(now, vp_pos.y))
		var travel := (vp_pos - _press_origin_vp).abs()
		if travel.y > CLICK_DRAG_DEADZONE_PX and travel.y > travel.x:
			_hand_touch_scrolled = true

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


func _hand_scroll_velocity(now: int) -> float:
	# Require sustained motion. A single tracking jump must never launch a fling.
	if _hand_scroll_samples.size() < 4:
		return 0.0
	var first := _hand_scroll_samples[0]
	var pivot := _hand_scroll_samples[-3]
	var last := _hand_scroll_samples[-1]
	if now - last.x > 50 or last.x - first.x < 30:
		return 0.0
	# Reject a direction change or a stationary hand in the last two frames.
	var previous := first.y - pivot.y
	var recent := pivot.y - last.y
	if previous * recent <= 0.0 or absf(recent) < 2.0:
		return 0.0
	return (first.y - last.y) * 1000.0 / (now - first.x)


func clear_hover() -> void:
	_drag_unlocked = false
	_hand_drag_scrolling = false
	_press_control_is_draggable = false
	_scroll_accum = 0.0
	if not _is_hovered or _viewport == null:
		return
	if _was_pressed:
		_push_left_button(_last_pointer_pos, false, _hand_touch_active)
		_was_pressed = false
	_hand_touch_active = false
	_push_mouse_motion(Vector2(-10.0, -10.0), Vector2.ZERO, 0)
	_is_hovered = false
