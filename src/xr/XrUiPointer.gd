class_name XrUiPointer
extends Node3D

## Dual-hand laser raycast pointer against XrSpatialUiPanel Area3D colliders
## on collision_mask = 1 << 15.
## Supports controller aim + trigger/stick scroll and bare-hand aim + thumb-index pinch.

const XrWatchPoseSolverScript = preload("res://src/xr/XrWatchPoseSolver.gd")
const XrSpatialUiPanelScript = preload("res://src/xr/XrSpatialUiPanel.gd")

const UI_COLLISION_MASK: int = 1 << 15
const HAND_JOINT_WRIST: int = 1
const HAND_JOINT_THUMB_TIP: int = 5
const HAND_JOINT_INDEX_TIP: int = 10
const HAND_JOINT_MIDDLE_METACARPAL: int = 11

const HAND_PINCH_ENGAGE_M: float = 0.020
const HAND_PINCH_RELEASE_M: float = 0.032
const CONTROLLER_TRIGGER_THRESHOLD: float = 0.7
const MAX_RAY_LENGTH_M: float = 4.0
const IDLE_RAY_LENGTH_M: float = 1.2
const SCROLL_SPEED_MULTIPLIER: float = 18.0

var _active_side: String = "right"
var _hand_pinched: Dictionary = { "left": false, "right": false }
var _prev_pressed: Dictionary = { "left": false, "right": false }
var _last_hit_panel: XrSpatialUiPanelScript = null

var _beam_pivot: Node3D = null
var _beam_mesh_inst: MeshInstance3D = null
var _beam_material: StandardMaterial3D = null
var _reticle_inst: MeshInstance3D = null
var _reticle_material: StandardMaterial3D = null


func _init() -> void:
	_ensure_visuals()


func _ready() -> void:
	_ensure_visuals()
	_hide_visuals()


func _ensure_visuals() -> void:
	if _beam_pivot != null:
		return

	_beam_pivot = Node3D.new()
	_beam_pivot.name = "PointerBeamPivot"
	_beam_pivot.visible = false
	add_child(_beam_pivot)

	var beam_box := BoxMesh.new()
	beam_box.size = Vector3(0.0025, 0.0025, 1.0)

	_beam_material = StandardMaterial3D.new()
	_beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_material.albedo_color = Color(0.20, 0.90, 1.0, 0.72)

	_beam_mesh_inst = MeshInstance3D.new()
	_beam_mesh_inst.name = "PointerBeamMesh"
	_beam_mesh_inst.mesh = beam_box
	_beam_mesh_inst.material_override = _beam_material
	_beam_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_pivot.add_child(_beam_mesh_inst)

	var sphere := SphereMesh.new()
	sphere.radius = 0.0065
	sphere.height = 0.013
	sphere.radial_segments = 12
	sphere.rings = 6

	_reticle_material = StandardMaterial3D.new()
	_reticle_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_reticle_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_reticle_material.albedo_color = Color(0.95, 0.99, 1.0, 0.95)

	_reticle_inst = MeshInstance3D.new()
	_reticle_inst.name = "PointerReticle"
	_reticle_inst.mesh = sphere
	_reticle_inst.material_override = _reticle_material
	_reticle_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reticle_inst.visible = false
	add_child(_reticle_inst)


func get_active_side() -> String:
	return _active_side


func set_active_side(side: String) -> void:
	if side == "left" or side == "right":
		_active_side = side


func update_from_tracking(frame: Dictionary, panels: Array, dt: float) -> Dictionary:
	_ensure_visuals()

	var left_state := _sample_side(frame, "left", dt)
	var right_state := _sample_side(frame, "right", dt)

	var left_just_pressed := bool(left_state["just_pressed"])
	var right_just_pressed := bool(right_state["just_pressed"])
	if left_just_pressed and not right_just_pressed:
		_active_side = "left"
	elif right_just_pressed and not left_just_pressed:
		_active_side = "right"

	var side_state: Dictionary = right_state if _active_side == "right" else left_state
	if not bool(side_state["tracked"]):
		var other_side := "left" if _active_side == "right" else "right"
		var other_state: Dictionary = left_state if other_side == "left" else right_state
		if bool(other_state["tracked"]):
			_active_side = other_side
			side_state = other_state

	var area_to_panel: Dictionary = {}
	for item: Variant in panels:
		if item is XrSpatialUiPanelScript:
			var panel := item as XrSpatialUiPanelScript
			if panel.visible and (not panel.is_inside_tree() or panel.is_visible_in_tree()):
				var area := panel.get_area()
				if area != null:
					area_to_panel[area] = panel

	if area_to_panel.is_empty() or not bool(side_state["tracked"]):
		_clear_last_hover()
		_hide_visuals()
		return {
			"pointing": false,
			"hit_panel": null,
			"active_side": _active_side,
		}

	var origin: Vector3 = side_state["origin"]
	var forward: Vector3 = side_state["forward"]
	var pressed: bool = side_state["pressed"]
	var just_pressed: bool = side_state["just_pressed"]
	var just_released: bool = side_state["just_released"]
	var scroll_delta: float = side_state["scroll_delta"]

	var hit_panel: XrSpatialUiPanelScript = null
	var hit_pos := Vector3.ZERO
	var world_3d := get_world_3d() if is_inside_tree() else null
	if world_3d != null:
		var space_state := world_3d.direct_space_state
		if space_state != null:
			var query := PhysicsRayQueryParameters3D.create(
				origin,
				origin + forward * MAX_RAY_LENGTH_M,
				UI_COLLISION_MASK
			)
			query.collide_with_areas = true
			query.collide_with_bodies = false
			var hit := space_state.intersect_ray(query)
			if not hit.is_empty():
				var collider: Variant = hit.get("collider", null)
				if collider != null and area_to_panel.has(collider):
					hit_panel = area_to_panel[collider]
					hit_pos = hit.get("position", origin)

	if hit_panel != null:
		if _last_hit_panel != null and _last_hit_panel != hit_panel:
			_last_hit_panel.clear_hover()
		hit_panel.dispatch_pointer(hit_pos, pressed, just_pressed, just_released, scroll_delta)
		_last_hit_panel = hit_panel
		_show_beam(origin, hit_pos, pressed, true)
		return {
			"pointing": true,
			"hit_panel": hit_panel,
			"active_side": _active_side,
		}

	_clear_last_hover()
	_show_beam(origin, origin + forward * IDLE_RAY_LENGTH_M, pressed, false)
	return {
		"pointing": false,
		"hit_panel": null,
		"active_side": _active_side,
	}


func _sample_side(frame: Dictionary, side: String, dt: float) -> Dictionary:
	var ctrl: Dictionary = frame.get(side + "_controller", {})
	var hand: Dictionary = frame.get(side + "_hand", {})
	var prev_pressed := bool(_prev_pressed.get(side, false))

	if bool(ctrl.get("tracked", false)):
		var origin: Vector3 = ctrl.get("aim_pos", Vector3.ZERO)
		var rot: Quaternion = ctrl.get("aim_rot", Quaternion.IDENTITY)
		var forward := (rot.normalized() * Vector3(0.0, 0.0, -1.0)).normalized()
		var pressed := bool(ctrl.get("trigger_click", false)) or float(ctrl.get("trigger", 0.0)) > CONTROLLER_TRIGGER_THRESHOLD
		var stick: Vector2 = ctrl.get("stick", Vector2.ZERO)
		var scroll_delta := stick.y * clampf(dt, 0.0, 0.05) * SCROLL_SPEED_MULTIPLIER if absf(stick.y) > 0.2 else 0.0
		_hand_pinched[side] = false
		_prev_pressed[side] = pressed
		return {
			"tracked": true,
			"origin": origin,
			"forward": forward,
			"pressed": pressed,
			"just_pressed": pressed and not prev_pressed,
			"just_released": not pressed and prev_pressed,
			"scroll_delta": scroll_delta,
		}

	if bool(hand.get("tracked", false)):
		var origin: Vector3 = hand.get("aim_origin", Vector3.ZERO)
		var forward: Vector3 = hand.get("aim_forward", Vector3(0.0, 0.0, -1.0))
		var joints: Dictionary = hand.get("joints_world", {})
		if forward.length_squared() < 1e-6:
			if joints.has(HAND_JOINT_WRIST) and joints.has(HAND_JOINT_MIDDLE_METACARPAL):
				var w_pos := _joint_pos(joints[HAND_JOINT_WRIST])
				var m_pos := _joint_pos(joints[HAND_JOINT_MIDDLE_METACARPAL])
				var dir := m_pos - w_pos
				forward = dir.normalized() if dir.length_squared() > 1e-6 else Vector3(0.0, 0.0, -1.0)
			else:
				forward = Vector3(0.0, 0.0, -1.0)
		else:
			forward = forward.normalized()

		var pinched := bool(_hand_pinched.get(side, false))
		if joints.has(HAND_JOINT_THUMB_TIP) and joints.has(HAND_JOINT_INDEX_TIP):
			var thumb_pos := _joint_pos(joints[HAND_JOINT_THUMB_TIP])
			var index_pos := _joint_pos(joints[HAND_JOINT_INDEX_TIP])
			var dist := thumb_pos.distance_to(index_pos)
			pinched = (dist < HAND_PINCH_RELEASE_M) if pinched else (dist < HAND_PINCH_ENGAGE_M)
		else:
			pinched = false

		_hand_pinched[side] = pinched
		_prev_pressed[side] = pinched
		return {
			"tracked": true,
			"origin": origin,
			"forward": forward,
			"pressed": pinched,
			"just_pressed": pinched and not prev_pressed,
			"just_released": not pinched and prev_pressed,
			"scroll_delta": 0.0,
		}

	_hand_pinched[side] = false
	_prev_pressed[side] = false
	return {
		"tracked": false,
		"origin": Vector3.ZERO,
		"forward": Vector3(0.0, 0.0, -1.0),
		"pressed": false,
		"just_pressed": false,
		"just_released": false,
		"scroll_delta": 0.0,
	}


func _joint_pos(joint_val: Variant) -> Vector3:
	if joint_val is Transform3D:
		return (joint_val as Transform3D).origin
	if joint_val is Vector3:
		return joint_val as Vector3
	return Vector3.ZERO


func _clear_last_hover() -> void:
	if _last_hit_panel != null and is_instance_valid(_last_hit_panel):
		_last_hit_panel.clear_hover()
	_last_hit_panel = null


func _show_beam(start_pos: Vector3, end_pos: Vector3, pressed: bool, has_hit: bool) -> void:
	var seg := end_pos - start_pos
	var seg_len := seg.length()
	if seg_len < 1e-4:
		_hide_visuals()
		return

	var dir := seg / seg_len
	var mid := (start_pos + end_pos) * 0.5
	var up := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.99 else Vector3.UP

	_beam_pivot.visible = true
	if _beam_pivot.is_inside_tree():
		_beam_pivot.global_position = mid
		_beam_pivot.look_at(end_pos, up)
	else:
		_beam_pivot.position = mid
		_beam_pivot.quaternion = XrWatchPoseSolverScript.look_at_neg_z(mid, end_pos, up)
	_beam_pivot.scale = Vector3(1.0, 1.0, seg_len)

	if has_hit:
		_beam_material.albedo_color = Color(0.20, 0.98, 0.68, 0.90) if pressed else Color(0.20, 0.90, 1.0, 0.80)
		_reticle_inst.visible = true
		if _reticle_inst.is_inside_tree():
			_reticle_inst.global_position = end_pos
		else:
			_reticle_inst.position = end_pos
		_reticle_material.albedo_color = Color(0.25, 1.0, 0.72, 1.0) if pressed else Color(0.95, 0.99, 1.0, 0.95)
	else:
		_beam_material.albedo_color = Color(0.60, 0.82, 1.0, 0.30)
		_reticle_inst.visible = false


func _hide_visuals() -> void:
	if _beam_pivot != null:
		_beam_pivot.visible = false
	if _reticle_inst != null:
		_reticle_inst.visible = false
