class_name XrUiPointer
extends Node3D

## Dual-hand analytic laser raycast pointer against XrSpatialUiPanel surfaces.
## Supports controller aim + trigger/stick scroll/grip-drag/haptics and bare-hand aim + thumb-index pinch/drag-scroll.

const XrWatchPoseSolverScript = preload("res://src/xr/XrWatchPoseSolver.gd")
const XrSpatialUiPanelScript = preload("res://src/xr/XrSpatialUiPanel.gd")

const UI_COLLISION_MASK: int = 1 << 15
const HAND_JOINT_WRIST: int = 1
const HAND_JOINT_THUMB_TIP: int = 5
const HAND_JOINT_INDEX_TIP: int = 10
const HAND_JOINT_MIDDLE_METACARPAL: int = 11
const HAND_JOINT_MIDDLE_TIP: int = 15

const HAND_PINCH_ENGAGE_M: float = 0.020
const HAND_PINCH_RELEASE_M: float = 0.032
const HAND_MIDDLE_CONFLICT_M: float = 0.022
const HAND_INDEX_CONFLICT_CLEAR_M: float = 0.026
const HAND_PINCH_PREVIEW_START_M: float = 0.065
const PINCH_PROGRESS_STEP := 0.07
const PINCH_PREVIEW_SEC := 0.085
const PINCH_PREVIEW_MAX_SPEED := 0.022 # metres/second at one metre
const PINCH_PREVIEW_PALM_M := 0.006
const PINCH_PREVIEW_SIDE_RAD := 0.007
const PINCH_SETTLE_SEC := 0.075
const PINCH_DRAG_DISTANCE_M := 0.016
const PINCH_DRAG_ANGLE_RAD := 0.035
const EXT_PINCH_ENGAGE: float = 0.75
const EXT_PINCH_RELEASE: float = 0.45
const CONTROLLER_TRIGGER_ENGAGE: float = 0.55
const CONTROLLER_TRIGGER_RELEASE: float = 0.35
const CONTROLLER_TRIGGER_THRESHOLD: float = CONTROLLER_TRIGGER_ENGAGE
const GRIP_DRAG_ENGAGE: float = 0.75
const GRIP_DRAG_RELEASE: float = 0.55
const GRIP_DRAG_MIN_DIST_M: float = 0.75
const GRIP_DRAG_MAX_DIST_M: float = 2.50
const RETICLE_SURFACE_OFFSET_M: float = 0.003
const IDLE_RAY_LENGTH_M: float = 1.2
const SCROLL_SPEED_MULTIPLIER: float = 18.0

var _active_side: String = "right"
var _hand_pinched: Dictionary = { "left": false, "right": false }
var _ctrl_triggered: Dictionary = { "left": false, "right": false }
var _prev_pressed: Dictionary = { "left": false, "right": false }
var _last_hit_panel: XrSpatialUiPanelScript = null
var _xr_rig: Node = null
var haptic_callback: Callable = Callable()

var _locked_press_side: String = ""
var _hand_hover_side := ""
var _hand_hover_local := Vector3.ZERO
var _pinch_progress := 0.0
var _pinch_preview_left := 0.0
var _pinch_locked := false
var _pinch_settle_left := 0.0
var _pinch_origin := Vector3.ZERO
var _pinch_forward := Vector3.FORWARD
var _grip_drag_panel: XrSpatialUiPanelScript = null
var _grip_drag_side: String = ""
var _grip_drag_distance: float = 1.35
var _drag_input := ""
var _drag_start := Vector3.ZERO
var _drag_local := Vector3.ZERO

var _smooth_state: Dictionary = {
	"left": { "valid": false, "mode": "none", "origin": Vector3.ZERO, "forward": Vector3(0.0, 0.0, -1.0) },
	"right": { "valid": false, "mode": "none", "origin": Vector3.ZERO, "forward": Vector3(0.0, 0.0, -1.0) },
}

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
	_beam_material.render_priority = 8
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
	_reticle_material.render_priority = 10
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


func bind_xr_rig(rig: Node) -> void:
	_xr_rig = rig


func _emit_haptic(side: String, input_mode: String, amplitude: float, duration_sec: float) -> void:
	if input_mode != "controller":
		return
	if haptic_callback.is_valid():
		haptic_callback.call(side, amplitude, duration_sec)
	elif _xr_rig != null and is_instance_valid(_xr_rig) and _xr_rig.has_method("trigger_haptic"):
		_xr_rig.trigger_haptic(side, 0.0, amplitude, duration_sec)


func _smooth_ray(side: String, mode: String, raw_origin: Vector3, raw_forward: Vector3, dt: float) -> Dictionary:
	var norm_fwd := raw_forward.normalized() if raw_forward.length_squared() > 1e-8 else Vector3(0.0, 0.0, -1.0)
	var st: Dictionary = _smooth_state.get(side, {})
	if not bool(st.get("valid", false)) or str(st.get("mode", "none")) != mode or dt <= 0.0:
		_smooth_state[side] = {
			"valid": true,
			"mode": mode,
			"origin": raw_origin,
			"forward": norm_fwd,
		}
		return { "origin": raw_origin, "forward": norm_fwd }

	var prev_origin: Vector3 = st["origin"]
	var prev_fwd: Vector3 = (st["forward"] as Vector3).normalized()
	var hand := mode == "hand"
	var filtered_origin: Vector3 = st.get("filtered_origin", prev_origin)
	var filtered_fwd: Vector3 = st.get("filtered_forward", prev_fwd)
	var ang_rad := filtered_fwd.angle_to(norm_fwd)
	var lin_m := filtered_origin.distance_to(raw_origin)
	var t_fast := clampf(maxf(ang_rad / 0.08, lin_m / 0.03), 0.0, 1.0)
	var rate := lerpf(28.0, 56.0, t_fast) if hand else lerpf(12.0, 38.0, t_fast)
	var alpha := 1.0 - exp(-rate * minf(dt, 0.05))
	filtered_origin = filtered_origin.lerp(raw_origin, alpha)
	if filtered_fwd.dot(norm_fwd) > -0.99:
		filtered_fwd = filtered_fwd.slerp(norm_fwd, alpha).normalized()
	else:
		filtered_fwd = filtered_fwd.lerp(norm_fwd, alpha).normalized()
	var sm_origin := filtered_origin
	var sm_fwd := filtered_fwd
	var previous_speed := float(st.get("speed", 0.0))
	if hand:
		# Hand samples often repeat across display frames. Filter the tracking
		# step and its response separately to smooth the speed as well as pose.
		st["filtered_origin"] = filtered_origin
		st["filtered_forward"] = filtered_fwd
		sm_origin = prev_origin.lerp(filtered_origin, alpha)
		sm_fwd = prev_fwd.lerp(filtered_fwd, alpha).normalized()
		# Require sustained motion, but allow a pinch as soon as the ray stops.
		var speed := maxf(prev_origin.distance_to(sm_origin), prev_fwd.angle_to(sm_fwd)) / dt
		st["speed"] = minf(speed, lerpf(previous_speed, speed, 1.0 - exp(-24.0 * dt)))
	st["origin"] = sm_origin
	st["forward"] = sm_fwd
	return {"origin": sm_origin, "forward": sm_fwd, "previous_speed": previous_speed}


func _raycast_panels(origin: Vector3, forward: Vector3, active_panels: Array) -> Dictionary:
	var best_panel: XrSpatialUiPanelScript = null
	var best_hit: Dictionary = {}
	var best_dist := INF
	for item: Variant in active_panels:
		if item is XrSpatialUiPanelScript:
			var panel := item as XrSpatialUiPanelScript
			var hit := panel.intersect_ray(origin, forward, panel.pointer_range_m, false)
			if not hit.is_empty():
				var d := float(hit.get("distance", INF))
				if d < best_dist:
					best_dist = d
					best_panel = panel
					best_hit = hit
	if best_panel == null:
		return {}
	return { "panel": best_panel, "hit": best_hit }


func _stabilize_hand_hit(state: Dictionary, live_hit: Dictionary, dt: float) -> Dictionary:
	# Capture the last visible point before finger flexion moves the aim pose.
	# Keep it in panel space so a moving wrist menu carries the target with it.
	var strength: float = state["pinch_strength"]
	var origin: Vector3 = state["drag_origin"]
	var forward: Vector3 = state["raw_forward"]
	if state["just_pressed"]:
		_pinch_locked = true
		_pinch_origin = origin
		_pinch_forward = forward
		_pinch_progress = strength
		_pinch_settle_left = PINCH_SETTLE_SEC
		_pinch_preview_left = 0.0
	elif not state["pressed"] and not state["just_released"]:
		# A few millimetres of fingertip noise must not stop a moving ray.
		# Use speed from before the closing motion so pinch deflection itself
		# cannot disqualify a click on a stationary target.
		_pinch_preview_left = maxf(0.0, _pinch_preview_left - dt)
		var sweeping: bool = state["previous_speed"] > PINCH_PREVIEW_MAX_SPEED
		if _pinch_preview_left > 0.0:
			var sideways := absf(forward.cross(_pinch_forward).y)
			sweeping = origin.distance_to(_pinch_origin) > PINCH_PREVIEW_PALM_M or sideways > PINCH_PREVIEW_SIDE_RAD
		if sweeping or strength < _pinch_progress - PINCH_PROGRESS_STEP or strength < 0.04:
			_pinch_progress = 0.0 if strength < 0.04 else strength
			_pinch_preview_left = 0.0
		elif strength >= _pinch_progress + PINCH_PROGRESS_STEP:
			if _pinch_preview_left <= 0.0:
				_pinch_origin = origin
				_pinch_forward = forward
			_pinch_progress = strength
			_pinch_preview_left = PINCH_PREVIEW_SEC

	elif _pinch_locked and state["pressed"]:
		# Measure dragging from the closed pose. Ignore the reverse deflection
		# while the fingers separate but haven't crossed the release threshold.
		_pinch_progress = maxf(_pinch_progress, strength)
		var opening := strength < _pinch_progress - PINCH_PROGRESS_STEP
		if not opening and origin.distance_to(_pinch_origin) > PINCH_DRAG_DISTANCE_M:
			_pinch_locked = false
		elif _pinch_settle_left > 0.0:
			_pinch_forward = forward
			_pinch_settle_left -= dt
		elif not opening and forward.angle_to(_pinch_forward) > PINCH_DRAG_ANGLE_RAD:
			_pinch_locked = false

	if not _pinch_locked and _pinch_preview_left <= 0.0:
		return live_hit
	var panel_xf := _last_hit_panel.global_transform if _last_hit_panel.is_inside_tree() else _last_hit_panel.transform
	var target := panel_xf * _hand_hover_local
	return {"panel": _last_hit_panel, "hit": {"position": target, "local_point": _hand_hover_local}}


func update_from_tracking(frame: Dictionary, panels: Array, dt: float) -> Dictionary:
	_ensure_visuals()

	var left_state := _sample_side(frame, "left", dt)
	var right_state := _sample_side(frame, "right", dt)
	var states := { "left": left_state, "right": right_state }

	var active_panels: Array = []
	for item: Variant in panels:
		if item is XrSpatialUiPanelScript:
			var panel := item as XrSpatialUiPanelScript
			if panel.visible and (not panel.is_inside_tree() or panel.is_visible_in_tree()):
				active_panels.append(panel)

	if active_panels.is_empty():
		_locked_press_side = ""
		_grip_drag_panel = null
		_grip_drag_side = ""
		_clear_last_hover()
		_hide_visuals()
		return {
			"pointing": false,
			"hit_panel": null,
			"active_side": _active_side,
			"input_mode": str((states[_active_side] as Dictionary).get("input_mode", "none")),
			"pressed": false,
			"grip_dragging": false,
		}

	var left_hit: Dictionary = _raycast_panels(left_state["origin"], left_state["forward"], active_panels) if bool(left_state["tracked"]) else {}
	var right_hit: Dictionary = _raycast_panels(right_state["origin"], right_state["forward"], active_panels) if bool(right_state["tracked"]) else {}
	var hits := { "left": left_hit, "right": right_hit }
	var current: Dictionary = states[_active_side]
	if _hand_hover_side == _active_side and current["input_mode"] == "hand" and _last_hit_panel in active_panels:
		hits[_active_side] = _stabilize_hand_hit(current, hits[_active_side], dt)

	var locked: Dictionary = states.get(_locked_press_side, {})
	var releasing_hand: bool = locked.get("input_mode") == "hand" and locked["just_released"]
	if _grip_drag_panel != null:
		_active_side = _grip_drag_side
	elif not locked.is_empty() and locked["tracked"] and (locked["pressed"] or releasing_hand):
		_active_side = _locked_press_side
	else:
		_locked_press_side = ""
		var left_just_pressed := bool(left_state["just_pressed"])
		var right_just_pressed := bool(right_state["just_pressed"])
		if left_just_pressed and not right_just_pressed:
			_active_side = "left"
		elif right_just_pressed and not left_just_pressed:
			_active_side = "right"
		else:
			var cur_tracked := bool((states[_active_side] as Dictionary)["tracked"])
			var other_side := "left" if _active_side == "right" else "right"
			var other_tracked := bool((states[other_side] as Dictionary)["tracked"])
			if not cur_tracked and other_tracked:
				_active_side = other_side
			elif cur_tracked and other_tracked:
				if (hits[_active_side] as Dictionary).is_empty() and not (hits[other_side] as Dictionary).is_empty():
					_active_side = other_side

	var side_state: Dictionary = states[_active_side]
	if not bool(side_state["tracked"]):
		_locked_press_side = ""
		_grip_drag_panel = null
		_grip_drag_side = ""
		_clear_last_hover()
		_hide_visuals()
		return {
			"pointing": false,
			"hit_panel": null,
			"active_side": _active_side,
			"input_mode": "none",
			"pressed": false,
			"grip_dragging": false,
		}

	var origin: Vector3 = side_state["origin"]
	var forward: Vector3 = side_state["forward"]
	var pressed: bool = bool(side_state["pressed"])
	var just_pressed: bool = bool(side_state["just_pressed"])
	var just_released: bool = bool(side_state["just_released"])
	var scroll_delta: float = float(side_state["scroll_delta"])
	var input_mode: String = str(side_state.get("input_mode", "none"))
	var grip_value: float = float(side_state.get("grip_value", 0.0))
	var pinch_strength: float = float(side_state.get("pinch_strength", 0.0))

	var best: Dictionary = hits[_active_side]
	var hit_panel: XrSpatialUiPanelScript = best.get("panel", null) if not best.is_empty() else null
	if input_mode != "hand" or _hand_hover_side != _active_side or hit_panel != _last_hit_panel or just_released:
		if just_released and _pinch_locked and hit_panel != null and input_mode == "hand":
			# Resume smoothing from the visible cursor, not the deflected ray.
			var target: Vector3 = best["hit"]["position"]
			var direction := origin.direction_to(target)
			_smooth_state[_active_side]["forward"] = direction
			_smooth_state[_active_side]["filtered_forward"] = direction
			_smooth_state[_active_side]["speed"] = 0.0
		_pinch_locked = false
		_pinch_preview_left = 0.0
		_pinch_progress = pinch_strength
	_hand_hover_side = _active_side if input_mode == "hand" else ""

	if _grip_drag_panel == null and hit_panel != null:
		_try_begin_drag(hit_panel, best["hit"]["position"], side_state)

	if _grip_drag_panel != null:
		var held := input_mode == _drag_input and pressed
		if _drag_input == "grip":
			held = input_mode == "controller" and grip_value >= GRIP_DRAG_RELEASE
		if not held or _grip_drag_panel not in active_panels or not _grip_drag_panel.manually_positioned:
			_grip_drag_panel = null
			_grip_drag_side = ""
		else:
			var hmd_pos: Vector3 = frame.get("hmd_pos", origin + Vector3(0.0, 0.2, 0.0))
			var end_pos := _move_dragged_panel(side_state, hmd_pos, dt)
			_show_beam(origin, end_pos, false, true, 0.0, true)
			return {
				"pointing": true,
				"hit_panel": _grip_drag_panel,
				"active_side": _active_side,
				"input_mode": input_mode,
				"pressed": false,
				"grip_dragging": true,
			}

	if hit_panel != null:
		var hit_info: Dictionary = best["hit"]
		var hit_pos: Vector3 = hit_info.get("position", origin)
		if input_mode == "hand":
			_hand_hover_local = hit_info["local_point"]
		if _last_hit_panel != hit_panel:
			if _last_hit_panel != null and is_instance_valid(_last_hit_panel):
				_last_hit_panel.clear_hover()
			_emit_haptic(_active_side, input_mode, 0.14, 0.015)
		if just_pressed:
			_locked_press_side = _active_side
			_emit_haptic(_active_side, input_mode, 0.30, 0.025)
		elif just_released:
			_locked_press_side = ""
			_emit_haptic(_active_side, input_mode, 0.10, 0.012)
		hit_panel.dispatch_pointer(hit_pos, pressed, just_pressed, just_released, scroll_delta, input_mode == "hand")
		_last_hit_panel = hit_panel
		_show_beam(origin, hit_pos, pressed, true, pinch_strength, false)
		return {
			"pointing": true,
			"hit_panel": hit_panel,
			"active_side": _active_side,
			"input_mode": input_mode,
			"pressed": pressed,
			"grip_dragging": false,
		}

	if not pressed:
		_locked_press_side = ""
	_clear_last_hover()
	_show_beam(origin, origin + forward * IDLE_RAY_LENGTH_M, pressed, false, pinch_strength, false)
	return {
		"pointing": false,
		"hit_panel": null,
		"active_side": _active_side,
		"input_mode": input_mode,
		"pressed": pressed,
		"grip_dragging": false,
	}


func _try_begin_drag(hit_panel: XrSpatialUiPanelScript, point: Vector3, state: Dictionary) -> void:
	var handle := hit_panel.drag_target != null
	var mode: String = state["input_mode"]
	if handle and state["just_pressed"]:
		_drag_input = mode
	elif mode == "controller" and state["grip_value"] >= GRIP_DRAG_ENGAGE and (handle or hit_panel.grip_repositionable):
		_drag_input = "grip"
	else:
		return

	var panel := hit_panel.drag_target if handle else hit_panel
	panel.manually_positioned = true
	var panel_xf := panel.global_transform if panel.is_inside_tree() else panel.transform
	var origin: Vector3 = state["origin"]
	_grip_drag_panel = panel
	_grip_drag_side = _active_side
	_drag_start = point
	_drag_local = panel_xf.affine_inverse() * point
	_grip_drag_distance = clampf(origin.distance_to(point), GRIP_DRAG_MIN_DIST_M, GRIP_DRAG_MAX_DIST_M)
	if _drag_input == "hand":
		_pinch_origin = state["drag_origin"]
		_pinch_forward = state["raw_forward"]
		_pinch_settle_left = PINCH_SETTLE_SEC
	_clear_last_hover()
	_emit_haptic(_active_side, mode, 0.22, 0.020)


func _move_dragged_panel(state: Dictionary, hmd_pos: Vector3, dt: float) -> Vector3:
	var anchor: Vector3 = state["origin"] + state["forward"] * _grip_drag_distance
	if _drag_input == "hand":
		# Finger flexion deflects the ray. Track palm translation immediately,
		# then add aim changes relative to the settled, closed hand.
		var aim: Vector3 = state["raw_forward"]
		if _pinch_settle_left > 0.0:
			_pinch_forward = aim
			_pinch_settle_left -= dt
		var palm: Vector3 = state["drag_origin"]
		anchor = _drag_start + (palm - _pinch_origin) + (aim - _pinch_forward) * _grip_drag_distance

	var panel := _grip_drag_panel
	var current := panel.global_transform if panel.is_inside_tree() else panel.transform
	# Turn the window toward the user around the grabbed point, not its center.
	var center := anchor - current.basis * _drag_local
	var facing := Basis(XrWatchPoseSolverScript.look_at_pos_z(center, hmd_pos))
	var target := Transform3D(facing, anchor - facing * _drag_local)
	target.origin.y = clampf(target.origin.y, hmd_pos.y - panel.max_drag_below_head, hmd_pos.y + 0.65)
	var alpha := clampf(1.0 - exp(-22.0 * maxf(dt, 0.016)), 0.25, 1.0)
	var moved := current.interpolate_with(target, alpha)
	if panel.is_inside_tree():
		panel.global_transform = moved
	else:
		panel.transform = moved
	return moved * _drag_local


func _sample_side(frame: Dictionary, side: String, dt: float) -> Dictionary:
	var ctrl: Dictionary = frame.get(side + "_controller", {})
	var hand: Dictionary = frame.get(side + "_hand", {})
	var prev_pressed := bool(_prev_pressed.get(side, false))

	if bool(ctrl.get("tracked", false)):
		var raw_origin: Vector3 = ctrl.get("aim_pos", Vector3.ZERO)
		var rot: Quaternion = ctrl.get("aim_rot", Quaternion.IDENTITY)
		var raw_forward := (rot.normalized() * Vector3(0.0, 0.0, -1.0)).normalized()
		var sm := _smooth_ray(side, "controller", raw_origin, raw_forward, dt)
		var trigger_val := clampf(float(ctrl.get("trigger", 0.0)), 0.0, 1.0)
		var grip_val := clampf(float(ctrl.get("grip", 0.0)), 0.0, 1.0)
		var prev_trig := bool(_ctrl_triggered.get(side, false))
		var analog_trig := (trigger_val >= CONTROLLER_TRIGGER_RELEASE) if prev_trig else (trigger_val >= CONTROLLER_TRIGGER_ENGAGE)
		var pressed := bool(ctrl.get("trigger_click", false)) or analog_trig
		var stick: Vector2 = ctrl.get("stick", Vector2.ZERO)
		var scroll_delta := stick.y * clampf(dt, 0.0, 0.05) * SCROLL_SPEED_MULTIPLIER if absf(stick.y) > 0.2 else 0.0
		_ctrl_triggered[side] = pressed
		_hand_pinched[side] = false
		_prev_pressed[side] = pressed
		return {
			"tracked": true,
			"input_mode": "controller",
			"origin": sm["origin"],
			"forward": sm["forward"],
			"pressed": pressed,
			"just_pressed": pressed and not prev_pressed,
			"just_released": not pressed and prev_pressed,
			"scroll_delta": scroll_delta,
			"trigger_value": trigger_val,
			"grip_value": grip_val,
			"pinch_strength": 1.0 if pressed else trigger_val,
		}

	if bool(hand.get("tracked", false)):
		var raw_origin: Vector3 = hand.get("aim_origin", Vector3.ZERO)
		var raw_forward: Vector3 = hand.get("aim_forward", Vector3(0.0, 0.0, -1.0))
		if not hand.get("ext_aim_valid", false):
			raw_origin = hand.get("ui_aim_origin", raw_origin)
			raw_forward = hand.get("ui_aim_forward", raw_forward)
		var joints: Dictionary = hand.get("joints_world", {})
		if raw_forward.length_squared() < 1e-6:
			if joints.has(HAND_JOINT_WRIST) and joints.has(HAND_JOINT_MIDDLE_METACARPAL):
				var w_pos := _joint_pos(joints[HAND_JOINT_WRIST])
				var m_pos := _joint_pos(joints[HAND_JOINT_MIDDLE_METACARPAL])
				var dir := m_pos - w_pos
				raw_forward = dir.normalized() if dir.length_squared() > 1e-6 else Vector3(0.0, 0.0, -1.0)
			else:
				raw_forward = Vector3(0.0, 0.0, -1.0)
		else:
			raw_forward = raw_forward.normalized()

		var sm := _smooth_ray(side, "hand", raw_origin, raw_forward, dt)
		# An OpenXR aim pose can follow the tips even when the palm is still.
		var drag_origin := raw_origin
		if joints.has(XRHandTracker.HAND_JOINT_PALM):
			drag_origin = _joint_pos(joints[XRHandTracker.HAND_JOINT_PALM])
		var pinched := bool(_hand_pinched.get(side, false))
		var pinch_strength := 0.0
		if joints.has(HAND_JOINT_THUMB_TIP) and joints.has(HAND_JOINT_INDEX_TIP):
			var thumb_pos := _joint_pos(joints[HAND_JOINT_THUMB_TIP])
			var index_pos := _joint_pos(joints[HAND_JOINT_INDEX_TIP])
			var index_dist := thumb_pos.distance_to(index_pos)
			pinch_strength = clampf(1.0 - (index_dist - HAND_PINCH_ENGAGE_M) / (HAND_PINCH_PREVIEW_START_M - HAND_PINCH_ENGAGE_M), 0.0, 1.0)
			var middle_conflict := false
			if joints.has(HAND_JOINT_MIDDLE_TIP):
				var middle_pos := _joint_pos(joints[HAND_JOINT_MIDDLE_TIP])
				if thumb_pos.distance_to(middle_pos) < HAND_MIDDLE_CONFLICT_M and index_dist > HAND_INDEX_CONFLICT_CLEAR_M:
					middle_conflict = true
			if middle_conflict:
				pinched = false
				pinch_strength = 0.0
			else:
				pinched = (index_dist < HAND_PINCH_RELEASE_M) if pinched else (index_dist < HAND_PINCH_ENGAGE_M)
		elif hand.has("ext_pinch_pressed") or hand.has("ext_pinch_value"):
			var ext_val := clampf(float(hand.get("ext_pinch_value", 0.0)), 0.0, 1.0)
			var ext_bool := bool(hand.get("ext_pinch_pressed", false))
			pinch_strength = 1.0 if ext_bool else ext_val
			pinched = (ext_bool or ext_val > EXT_PINCH_RELEASE) if pinched else (ext_bool or ext_val > EXT_PINCH_ENGAGE)
		else:
			pinched = false

		_ctrl_triggered[side] = false
		_hand_pinched[side] = pinched
		_prev_pressed[side] = pinched
		return {
			"tracked": true,
			"input_mode": "hand",
			"origin": sm["origin"],
			"forward": sm["forward"],
			"drag_origin": drag_origin,
			"raw_forward": raw_forward,
			"previous_speed": sm.get("previous_speed", 0.0),
			"pressed": pinched,
			"just_pressed": pinched and not prev_pressed,
			"just_released": not pinched and prev_pressed,
			"scroll_delta": 0.0,
			"trigger_value": 0.0,
			"grip_value": 0.0,
			"pinch_strength": pinch_strength,
		}

	_smooth_state[side] = { "valid": false, "mode": "none", "origin": Vector3.ZERO, "forward": Vector3(0.0, 0.0, -1.0) }
	_ctrl_triggered[side] = false
	_hand_pinched[side] = false
	_prev_pressed[side] = false
	return {
		"tracked": false,
		"input_mode": "none",
		"origin": Vector3.ZERO,
		"forward": Vector3(0.0, 0.0, -1.0),
		"pressed": false,
		"just_pressed": false,
		"just_released": false,
		"scroll_delta": 0.0,
		"trigger_value": 0.0,
		"grip_value": 0.0,
		"pinch_strength": 0.0,
	}


func _joint_pos(joint_val: Variant) -> Vector3:
	if joint_val is Transform3D:
		return (joint_val as Transform3D).origin
	if joint_val is Vector3:
		return joint_val as Vector3
	return Vector3.ZERO


func _clear_last_hover() -> void:
	_hand_hover_side = ""
	_pinch_locked = false
	_pinch_preview_left = 0.0
	if _last_hit_panel != null and is_instance_valid(_last_hit_panel):
		_last_hit_panel.clear_hover()
	_last_hit_panel = null


func _show_beam(
	start_pos: Vector3,
	end_pos: Vector3,
	pressed: bool,
	has_hit: bool,
	pinch_strength: float = 0.0,
	grip_dragging: bool = false
) -> void:
	var seg := end_pos - start_pos
	var seg_len := seg.length()
	if seg_len < 1e-4:
		_hide_visuals()
		return

	var dir := seg / seg_len
	var mid := (start_pos + end_pos) * 0.5
	var up := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.99 else Vector3.UP

	var thickness := 1.2 if (has_hit or grip_dragging) else 0.8
	_beam_pivot.visible = true
	if _beam_pivot.is_inside_tree():
		_beam_pivot.global_position = mid
		_beam_pivot.look_at(end_pos, up)
	else:
		_beam_pivot.position = mid
		_beam_pivot.quaternion = XrWatchPoseSolverScript.look_at_neg_z(mid, end_pos, up)
	_beam_pivot.scale = Vector3(thickness, thickness, seg_len)

	if grip_dragging:
		_beam_material.albedo_color = Color(1.0, 0.78, 0.25, 0.92)
		_reticle_inst.visible = true
		var drag_reticle_pos := end_pos - dir * RETICLE_SURFACE_OFFSET_M
		if _reticle_inst.is_inside_tree():
			_reticle_inst.global_position = drag_reticle_pos
		else:
			_reticle_inst.position = drag_reticle_pos
		_reticle_inst.scale = Vector3.ONE * 1.15
		_reticle_material.albedo_color = Color(1.0, 0.86, 0.35, 1.0)
	elif has_hit:
		var cyan := Color(0.20, 0.90, 1.0, 0.80)
		var emerald := Color(0.20, 0.98, 0.68, 0.92)
		_beam_material.albedo_color = emerald if pressed else cyan.lerp(emerald, clampf(pinch_strength, 0.0, 1.0) * 0.65)
		_reticle_inst.visible = true
		var reticle_pos := end_pos - dir * RETICLE_SURFACE_OFFSET_M
		if _reticle_inst.is_inside_tree():
			_reticle_inst.global_position = reticle_pos
		else:
			_reticle_inst.position = reticle_pos
		var r_scale := 0.5 if pressed else lerpf(1.0, 0.55, clampf(pinch_strength, 0.0, 1.0))
		_reticle_inst.scale = Vector3.ONE * r_scale
		var reticle_white := Color(0.95, 0.99, 1.0, 0.95)
		var reticle_green := Color(0.25, 1.0, 0.72, 1.0)
		_reticle_material.albedo_color = reticle_green if pressed else reticle_white.lerp(reticle_green, clampf(pinch_strength, 0.0, 1.0) * 0.7)
	else:
		_beam_material.albedo_color = Color(0.60, 0.82, 1.0, 0.30)
		_reticle_inst.visible = false


func _hide_visuals() -> void:
	if _beam_pivot != null:
		_beam_pivot.visible = false
	if _reticle_inst != null:
		_reticle_inst.visible = false
