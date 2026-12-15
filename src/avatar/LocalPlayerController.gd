class_name LocalPlayerController
extends CharacterBody3D

const VrmAvatarController = preload("res://src/avatar/VrmAvatarController.gd")
const OverheadHud3D = preload("res://src/world/OverheadHud3D.gd")
const BotController = preload("res://src/bot/BotController.gd")
const BotPathfinder = preload("res://src/bot/BotPathfinder.gd")
const SeatingMath = preload("res://src/world/SeatingMath.gd")
const OpenXrRigScript = preload("res://src/xr/OpenXrRig.gd")
const XrLocomotionSolverScript = preload("res://src/xr/XrLocomotionSolver.gd")
const XrLocomotionFeedback3DScript = preload("res://src/xr/XrLocomotionFeedback3D.gd")
const XrWatchUiRigScript = preload("res://src/xr/XrWatchUiRig.gd")
const XrUiPointerScript = preload("res://src/xr/XrUiPointer.gd")

signal transform_sample(pos: Vector3, rot: Quaternion)
signal vmc_sample(osc_bytes: PackedByteArray)
signal coords_updated(pos: Vector3)
signal camera_mode_toggled(mode: String)
signal mouse_capture_changed(captured: bool)
signal posture_changed(new_posture: String)
signal ptt_changed(pressed: bool)
signal reset_seat_requested()

const WALK_SPEED := 3.6
const SPRINT_SPEED := 6.6
const CROUCH_SPEED := 1.9
const PRONE_SPEED := 1.0
const JUMP_VELOCITY := 5.8
const GRAVITY := 18.0
const SYNC_INTERVAL := 0.04 # 25Hz
const CAPSULE_RADIUS := 0.26
const PRONE_CAPSULE_RADIUS := 0.22
const STAND_HEIGHT := 1.65
const CROUCH_HEIGHT := 1.05
const PRONE_HEIGHT := 0.48
const XR_CROUCH_OFFSET_Y := -0.45
const GLOBAL_ZERO_PREV_Y_EPS := -0.05

var input_enabled: bool = false
var user_input_suppressed: bool = false
var xr_active: bool = false
var xr_mode: bool = false
var xr_has_mesh: bool = false
var usd_mode: bool = false
var usd_has_world: bool = false
var usd_fallback_floor_y: float = 0.0
var xr_mesh_world: Node = null
var xr_rig: OpenXrRigScript = null
var xr_locomotion_solver: XrLocomotionSolverScript = XrLocomotionSolverScript.new()
var xr_locomotion_mode: int = XrLocomotionSolverScript.Mode.CONTINUOUS
var xr_locomotion_feedback: XrLocomotionFeedback3DScript = null
var xr_watch_ui: XrWatchUiRigScript = null
var xr_ui_pointer: XrUiPointerScript = null
var _last_xr_frame: Dictionary = {}
var camera_mode: String = "third" # "third" or "first"
var posture: String = "stand" # "stand" | "crouch" | "prone"

var cam_yaw: float = 0.0
var cam_pitch: float = 0.25
var cam_dist: float = 3.6

var _mouse_captured: bool = false
var _right_dragging: bool = false
var _sync_acc: float = 0.0
var _was_grounded: bool = true
var _virtual_grounded: bool = false
var _capsule_posture: String = ""
var _cam_height_factor: float = 1.0
var _third_target_y: float = 1.35
var _first_forward_offset: float = 0.12
var _xr_crouch_offset_y: float = 0.0

var camera: Camera3D = null
var avatar_root: Node3D = null
var avatar_ctrl: VrmAvatarController = null
var hud_3d: OverheadHud3D = null
var _collision_shape: CollisionShape3D = null

var bot_controller: BotController = BotController.new()
var bot_control_active: bool = false
var bot_look_pitch: float = 0.0
var bot_nav_world: BotPathfinder.BotNavWorld = null
var get_remote_player_pos_cb: Callable = Callable()
var _bot_pending_jump: bool = false
var _bot_horiz_vel: Vector2 = Vector2.ZERO


func _ready() -> void:
	_setup_nodes()


func _setup_nodes() -> void:
	floor_max_angle = deg_to_rad(70.0)
	floor_snap_length = 0.38
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = CAPSULE_RADIUS
		cap.height = STAND_HEIGHT
		_collision_shape.shape = cap
		_collision_shape.position = Vector3(0.0, STAND_HEIGHT * 0.5, 0.0)
		add_child(_collision_shape)
		_capsule_posture = posture
		_sync_collision_capsule_to_posture()

	if avatar_root == null:
		avatar_root = Node3D.new()
		avatar_root.name = "AvatarRoot"
		avatar_root.visible = input_enabled
		add_child(avatar_root)

	if avatar_ctrl == null:
		avatar_ctrl = VrmAvatarController.new(true, Color(0.22, 0.74, 0.97, 1.0))
		avatar_root.add_child(avatar_ctrl)
		avatar_ctrl.avatar_changed.connect(_on_avatar_changed)

	if hud_3d == null:
		hud_3d = OverheadHud3D.new("", avatar_ctrl.head_height)
		hud_3d.visible = false # local HUD hidden by default in 1P/3P, shown if chat bubble triggers
		add_child(hud_3d)

	if camera == null:
		camera = Camera3D.new()
		camera.name = "PlayerCamera"
		camera.fov = 60.0
		camera.near = 0.05
		camera.far = 4000.0
		camera.top_level = true
		add_child(camera)
		_apply_camera_layers()


func _on_avatar_changed() -> void:
	if hud_3d != null and avatar_ctrl != null:
		hud_3d.set_base_height(avatar_ctrl.head_height)
	_apply_camera_layers()


func set_active(enabled: bool) -> void:
	input_enabled = enabled
	if avatar_root != null:
		avatar_root.visible = enabled
	if camera != null:
		camera.current = enabled and not xr_active
	if not enabled:
		if hud_3d != null:
			hud_3d.visible = false
		release_mouse()
		bot_controller.stop()
		_bot_pending_jump = false
		_bot_horiz_vel = Vector2.ZERO


func bind_xr_nodes(
	rig: OpenXrRigScript,
	feedback: XrLocomotionFeedback3DScript,
	watch_ui: XrWatchUiRigScript,
	pointer: XrUiPointerScript
) -> void:
	xr_rig = rig
	xr_locomotion_feedback = feedback
	xr_watch_ui = watch_ui
	xr_ui_pointer = pointer


func set_xr_active(active: bool) -> void:
	xr_active = active
	_xr_crouch_offset_y = 0.0
	xr_locomotion_solver.reset()
	_last_xr_frame.clear()
	if active:
		release_mouse()
	if camera != null:
		camera.current = input_enabled and not active
	if xr_rig != null:
		xr_rig.set_xr_active(active)
	if xr_locomotion_feedback != null:
		xr_locomotion_feedback.visible = false
	if avatar_ctrl != null:
		avatar_ctrl.set_xr_ik_active(active)
	if not active and avatar_root != null:
		avatar_root.position = Vector3.ZERO
	_apply_camera_layers()
	if active and xr_rig != null:
		xr_rig.sync_to_seat(global_position, get_body_yaw())
		if avatar_ctrl != null:
			avatar_ctrl.snap_xr_body_yaw(get_body_yaw(), xr_rig.get_hmd_world_pos())


func set_xr_locomotion_mode(mode: int) -> void:
	xr_locomotion_mode = XrLocomotionSolverScript.Mode.TELEPORT if mode == XrLocomotionSolverScript.Mode.TELEPORT else XrLocomotionSolverScript.Mode.CONTINUOUS
	xr_locomotion_solver.reset()
	if xr_watch_ui != null:
		xr_watch_ui.set_locomotion_mode(xr_locomotion_mode)


func calibrate_xr_height() -> Dictionary:
	if xr_rig == null or avatar_ctrl == null:
		return {}
	var frame := _last_xr_frame if not _last_xr_frame.is_empty() else xr_rig.sample_tracking_frame()
	var hmd_p: Vector3 = frame.get("hmd_pos", Vector3(0.0, global_position.y + 1.6, 0.0))
	var fl_y: float = global_position.y
	return avatar_ctrl.calibrate_xr_standing(hmd_p.y, fl_y)


func set_bot_control_active(active: bool) -> void:
	bot_control_active = active
	bot_controller.set_paused(not active)
	if active:
		release_mouse()
	else:
		_bot_pending_jump = false
		_bot_horiz_vel = Vector2.ZERO


func set_bot_move_command(cmd: Dictionary) -> Dictionary:
	return bot_controller.set_command(cmd)


func push_bot_joystick_input(input: Dictionary) -> void:
	bot_controller.push_joystick(input)


func set_posture(new_posture: String) -> void:
	var norm := new_posture.strip_edges().to_lower()
	if not (norm in ["stand", "crouch", "prone"]):
		return
	if posture != norm:
		posture = norm
		_sync_collision_capsule_to_posture()
		_apply_camera_layers()
		posture_changed.emit(posture)


func set_bot_action(p_posture: String, jump: bool) -> Dictionary:
	var norm := p_posture.strip_edges().to_lower()
	if norm == "stand" or norm == "crouch" or norm == "prone":
		set_posture(norm)
	if jump:
		_bot_pending_jump = true
	return {
		"ok": true,
		"posture": posture,
		"jumpQueued": _bot_pending_jump,
	}


func get_body_yaw() -> float:
	if avatar_root == null:
		return 0.0
	return SeatingMath.extract_yaw_from_quat(avatar_root.quaternion)


func get_effective_look_pitch() -> float:
	if bot_control_active:
		return bot_look_pitch
	return cam_pitch if camera_mode == "first" else 0.0


func get_eye_height() -> float:
	var factor := 0.24 if posture == "prone" else (0.64 if posture == "crouch" else 1.0)
	var base := avatar_ctrl.rest_eye_height if avatar_ctrl != null else 1.52
	return base * factor


func get_posture_height() -> float:
	return PRONE_HEIGHT if posture == "prone" else (CROUCH_HEIGHT if posture == "crouch" else STAND_HEIGHT)


func _sync_collision_capsule_to_posture() -> void:
	if _collision_shape == null or not (_collision_shape.shape is CapsuleShape3D):
		return
	var cap := _collision_shape.shape as CapsuleShape3D
	var target_h := get_posture_height()
	var target_r := PRONE_CAPSULE_RADIUS if posture == "prone" else CAPSULE_RADIUS
	if not is_equal_approx(cap.radius, target_r):
		cap.radius = target_r
	if not is_equal_approx(cap.height, target_h):
		cap.height = target_h
	_collision_shape.position = Vector3(0.0, target_h * 0.5, 0.0)
	_capsule_posture = posture


func set_camera_mode(mode: String) -> void:
	camera_mode = "first" if mode == "first" else "third"
	if camera_mode == "first":
		cam_pitch = clampf(cam_pitch, -1.35, 1.35)
	else:
		cam_pitch = clampf(cam_pitch, -0.25, 1.25)
	_apply_camera_layers()


func _apply_camera_layers() -> void:
	if camera == null:
		return
	var effective_1p := xr_active or (camera_mode == "first")
	var hide_body := (not xr_active) and (camera_mode == "first") and (posture != "stand" or _cam_height_factor < 0.96)
	camera.cull_mask = 3 if effective_1p else 5
	if avatar_ctrl != null:
		avatar_ctrl.set_camera_visibility(effective_1p, hide_body)


func capture_mouse() -> void:
	if not input_enabled or user_input_suppressed:
		return
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not _mouse_captured:
		_mouse_captured = true
		mouse_capture_changed.emit(true)


func release_mouse() -> void:
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _mouse_captured:
		_mouse_captured = false
		mouse_capture_changed.emit(false)


func teleport_to(pos: Vector3, body_yaw: float, seat_camera_yaw: Variant = null) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_bot_horiz_vel = Vector2.ZERO
	_was_grounded = true
	_virtual_grounded = false
	if avatar_root != null:
		avatar_root.position = Vector3.ZERO
		avatar_root.quaternion = Quaternion(Vector3.UP, body_yaw)
	if seat_camera_yaw is float or seat_camera_yaw is int:
		cam_yaw = float(seat_camera_yaw)
	if xr_active and xr_rig != null:
		_xr_crouch_offset_y = 0.0
		xr_rig.sync_to_seat(pos, body_yaw)
		if avatar_ctrl != null:
			avatar_ctrl.snap_xr_body_yaw(body_yaw, xr_rig.get_hmd_world_pos())
	if avatar_ctrl != null:
		avatar_ctrl.reset_spring_bones()
	coords_updated.emit(global_position)


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not user_input_suppressed:
			capture_mouse()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_right_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed and camera_mode == "third":
			cam_dist = clampf(cam_dist - 0.35, 1.6, 12.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed and camera_mode == "third":
			cam_dist = clampf(cam_dist + 0.35, 1.6, 12.0)
	elif event is InputEventMouseMotion:
		if _mouse_captured or _right_dragging:
			var mm := event as InputEventMouseMotion
			var sens := 0.0026
			cam_yaw -= mm.relative.x * sens
			var pitch_min := -1.35 if camera_mode == "first" else -0.25
			var pitch_max := 1.35 if camera_mode == "first" else 1.25
			cam_pitch = clampf(cam_pitch + mm.relative.y * sens, pitch_min, pitch_max)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.echo:
			return
		if k.keycode == KEY_V and not user_input_suppressed:
			ptt_changed.emit(k.pressed)
			return
		if not k.pressed:
			return
		if k.keycode == KEY_ESCAPE:
			if _mouse_captured:
				release_mouse()
				get_viewport().set_input_as_handled()
			return
		if user_input_suppressed:
			return
		if k.keycode == KEY_F5:
			var next_mode := "first" if camera_mode == "third" else "third"
			set_camera_mode(next_mode)
			camera_mode_toggled.emit(next_mode)
		elif k.keycode == KEY_C:
			set_posture("stand" if posture == "crouch" else "crouch")
		elif k.keycode == KEY_Z:
			set_posture("stand" if posture == "prone" else "prone")
		elif k.keycode == KEY_R:
			set_posture("stand")
			reset_seat_requested.emit()


func _physics_process(delta: float) -> void:
	if not input_enabled:
		return
	var dt := minf(delta, 0.05)
	if xr_active and xr_rig != null:
		_step_xr_frame(dt)
	else:
		var locomotion := _step_movement(dt)
		if avatar_ctrl != null:
			avatar_ctrl.update_local(dt, locomotion)
		_update_camera(dt)

	_sync_acc += dt
	if _sync_acc >= SYNC_INTERVAL:
		_sync_acc = 0.0
		var tx_pos := avatar_root.global_position if (xr_active and avatar_root != null and avatar_root.is_inside_tree()) else global_position
		var body_rot := avatar_root.quaternion if avatar_root != null else Quaternion.IDENTITY
		transform_sample.emit(tx_pos, body_rot)
		if avatar_ctrl != null:
			var osc := avatar_ctrl.sample_vmc_bundle()
			if not osc.is_empty():
				vmc_sample.emit(osc)


func _raycast_xr_teleport_surface(origin: Vector3, dir: Vector3, max_dist: float) -> Variant:
	if not is_inside_tree():
		return null
	var world_3d := get_world_3d()
	if world_3d == null:
		return null
	var space_state := world_3d.direct_space_state
	if space_state == null:
		return null
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * max_dist, 1, [get_rid()])
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var normal: Vector3 = hit.get("normal", Vector3.UP)
	if normal.y < 0.45:
		return null
	return hit.get("position", null)


func _step_xr_frame(dt: float) -> void:
	if posture != _capsule_posture:
		_sync_collision_capsule_to_posture()

	var frame := xr_rig.sample_tracking_frame()
	var room_walk_xz := xr_rig.consume_room_walk_delta_xz()

	var ui_pointing_panel := false
	if xr_watch_ui != null:
		xr_watch_ui.update_from_tracking(frame, dt)
	xr_rig.set_controller_visuals_visible(xr_watch_ui != null and xr_watch_ui.is_main_menu_visible())
	if xr_ui_pointer != null and xr_watch_ui != null:
		var ptr_res := xr_ui_pointer.update_from_tracking(frame, xr_watch_ui.get_interactive_panels(), dt)
		ui_pointing_panel = bool(ptr_res.get("pointing", false)) and ptr_res.get("hit_panel", null) != null

	var ui_blocking := (xr_watch_ui != null and xr_watch_ui.is_ui_blocking_locomotion()) or user_input_suppressed or ui_pointing_panel
	var loco_res := xr_locomotion_solver.step({
		"enabled": not ui_blocking and not bot_control_active,
		"dt": dt,
		"mode": xr_locomotion_mode,
		"hmd_pos": frame.get("hmd_pos", global_position + Vector3(0.0, 1.55, 0.0)),
		"hmd_rot": frame.get("hmd_rot", Quaternion.IDENTITY),
		"floor_y": global_position.y,
		"left_controller": frame.get("left_controller", {}),
		"right_controller": frame.get("right_controller", {}),
		"left_hand": frame.get("left_hand", {}),
		"right_hand": frame.get("right_hand", {}),
	}, Callable(self, "_raycast_xr_teleport_surface"))

	if bool(loco_res.get("crouch_toggle_requested", false)):
		set_posture("stand" if posture == "crouch" else "crouch")
	_xr_crouch_offset_y = lerpf(
		_xr_crouch_offset_y,
		XR_CROUCH_OFFSET_Y if posture == "crouch" else 0.0,
		1.0 - exp(-12.0 * dt)
	)

	var snap_rad := float(loco_res.get("snap_turn_rad", 0.0))
	if absf(snap_rad) > 1e-6:
		xr_rig.apply_snap_turn(snap_rad, global_position)

	if bool(loco_res.get("teleport_executed", false)) and loco_res.get("teleport_target", null) is Vector3:
		var tp_target: Vector3 = loco_res["teleport_target"]
		global_position = tp_target
		velocity = Vector3.ZERO
		_was_grounded = true
		_virtual_grounded = true
		xr_rig.sync_origin_to_player(Vector3(global_position.x, global_position.y + _xr_crouch_offset_y, global_position.z))
		xr_rig.reset_room_walk_baseline()
	else:
		var move_delta: Vector3 = loco_res.get("move_delta_xz", Vector3.ZERO)
		var total_xz := move_delta + room_walk_xz
		velocity.x = total_xz.x / maxf(dt, 1e-4)
		velocity.z = total_xz.z / maxf(dt, 1e-4)

		var on_ground := is_on_floor() or _virtual_grounded
		if bool(loco_res.get("jump_requested", false)) and on_ground:
			if posture != "stand":
				set_posture("stand")
			velocity.y = JUMP_VELOCITY
			_virtual_grounded = false
			on_ground = false
		if not on_ground:
			velocity.y -= GRAVITY * dt
		elif velocity.y < 0.0:
			velocity.y = 0.0

		var prev_y := global_position.y
		move_and_slide()
		_virtual_grounded = false
		_apply_floor_safety_clamp(prev_y)
		_was_grounded = is_on_floor() or _virtual_grounded
		xr_rig.sync_origin_to_player(Vector3(global_position.x, global_position.y + _xr_crouch_offset_y, global_position.z))

	frame = xr_rig.sample_tracking_frame()
	frame["floor_y"] = global_position.y
	_last_xr_frame = frame

	if xr_locomotion_feedback != null:
		xr_locomotion_feedback.visible = true
		xr_locomotion_feedback.sync(
			loco_res.get("teleport_preview", {}),
			loco_res.get("left_hand_feedback", {}),
			loco_res.get("right_hand_feedback", {}),
			frame.get("hmd_pos", global_position + Vector3(0.0, 1.55, 0.0))
		)

	var ik_res: Dictionary = {}
	if avatar_ctrl != null:
		ik_res = avatar_ctrl.update_local_xr(frame, dt)
	if avatar_root != null:
		var root_pos_var: Variant = ik_res.get("root_world_pos", null)
		if root_pos_var is Vector3 and (root_pos_var as Vector3).is_finite():
			avatar_root.global_position = root_pos_var as Vector3
		var body_yaw := float(ik_res.get("body_yaw", get_body_yaw()))
		avatar_root.quaternion = Quaternion(Vector3.UP, body_yaw)

	coords_updated.emit(global_position)


func _step_movement(dt: float) -> Dictionary:
	if posture != _capsule_posture:
		_sync_collision_capsule_to_posture()
	var is_moving := false
	var is_sprinting := false
	var bot_sprint_cmd := false
	var active_speed := 0.0
	var wants_jump := false

	if bot_control_active:
		var base_walk_speed := PRONE_SPEED if posture == "prone" else (CROUCH_SPEED if posture == "crouch" else WALK_SPEED)
		var bot_out := bot_controller.step(dt, {
			"local_pos": global_position,
			"local_yaw": get_body_yaw(),
			"eye_height": get_eye_height(),
			"posture_height": get_posture_height(),
			"walk_speed": base_walk_speed,
			"nav_world": bot_nav_world,
			"get_player_pos": get_remote_player_pos_cb,
		})
		var tp_var: Variant = bot_out.get("teleport_to", null)
		if typeof(tp_var) == TYPE_DICTIONARY:
			var tp: Dictionary = tp_var
			var tp_yaw := float(tp.get("yaw", 0.0))
			teleport_to(
				Vector3(float(tp.get("x", 0.0)), float(tp.get("y", 0.0)), float(tp.get("z", 0.0))),
				tp_yaw,
				BotController.normalize_angle(tp_yaw + PI)
			)
			if bot_out.get("target_look_pitch", null) != null:
				bot_look_pitch = float(bot_out["target_look_pitch"])
			wants_jump = _bot_pending_jump
			_bot_pending_jump = false
		else:
			bot_sprint_cmd = bool(bot_out.get("sprint", false))
			var base_speed := PRONE_SPEED if posture == "prone" else (CROUCH_SPEED if posture == "crouch" else (SPRINT_SPEED if bot_sprint_cmd else WALK_SPEED))
			var mult := float(bot_out.get("speed_multiplier", 0.0))
			var desired_speed := base_speed * mult
			var desired_vel := Vector2(
				float(bot_out.get("world_move_x", 0.0)) * desired_speed,
				float(bot_out.get("world_move_z", 0.0)) * desired_speed
			)
			var smooth_rate := 11.0 if desired_speed < 0.05 else 9.0
			var v_alpha := 1.0 - exp(-smooth_rate * dt)
			_bot_horiz_vel = _bot_horiz_vel.lerp(desired_vel, v_alpha)
			if desired_speed < 0.05 and _bot_horiz_vel.length() < 0.04:
				_bot_horiz_vel = Vector2.ZERO
			velocity.x = _bot_horiz_vel.x
			velocity.z = _bot_horiz_vel.y
			active_speed = _bot_horiz_vel.length()
			is_moving = active_speed > 0.01
			is_sprinting = bot_sprint_cmd and active_speed > (WALK_SPEED + 0.6) and posture == "stand"

			var target_body_yaw: Variant = bot_out.get("target_body_yaw", null)
			if target_body_yaw != null and avatar_root != null:
				var target_q := Quaternion(Vector3.UP, float(target_body_yaw))
				avatar_root.quaternion = avatar_root.quaternion.slerp(target_q, 1.0 - exp(-10.0 * dt))

			var target_cam_yaw: Variant = bot_out.get("target_cam_yaw", null)
			if target_cam_yaw != null:
				cam_yaw = BotController.lerp_angle_rad(cam_yaw, float(target_cam_yaw), 1.0 - exp(-12.0 * dt))

			var target_pitch: Variant = bot_out.get("target_look_pitch", null)
			if target_pitch != null:
				bot_look_pitch = lerpf(bot_look_pitch, float(target_pitch), 1.0 - exp(-12.0 * dt))

			wants_jump = _bot_pending_jump
			_bot_pending_jump = false
	else:
		var move_x := 0.0
		var move_z := 0.0
		if not user_input_suppressed:
			if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
				move_z += 1.0
			if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
				move_z -= 1.0
			if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
				move_x -= 1.0
			if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
				move_x += 1.0

		is_moving = absf(move_x) > 0.01 or absf(move_z) > 0.01
		var shift_held := not user_input_suppressed and Input.is_key_pressed(KEY_SHIFT)
		var speed := WALK_SPEED
		if posture == "prone":
			speed = PRONE_SPEED
		elif posture == "crouch":
			speed = CROUCH_SPEED
		elif shift_held and is_moving:
			speed = SPRINT_SPEED
			is_sprinting = true

		active_speed = speed if is_moving else 0.0
		if is_moving:
			var forward := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
			var right := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
			var dir := (forward * move_z + right * move_x).normalized()
			velocity.x = dir.x * speed
			velocity.z = dir.z * speed
			if camera_mode == "third" and avatar_root != null:
				var target_yaw := atan2(dir.x, dir.z)
				var target_q := Quaternion(Vector3.UP, target_yaw)
				avatar_root.quaternion = avatar_root.quaternion.slerp(target_q, 1.0 - exp(-14.0 * dt))
		else:
			velocity.x = 0.0
			velocity.z = 0.0

		if camera_mode == "first" and avatar_root != null:
			var face_yaw := cam_yaw + PI
			var target_q := Quaternion(Vector3.UP, face_yaw)
			avatar_root.quaternion = avatar_root.quaternion.slerp(target_q, 1.0 - exp(-20.0 * dt))

		wants_jump = not user_input_suppressed and Input.is_key_pressed(KEY_SPACE)

	var just_jumped := false
	var on_ground := is_on_floor() or _virtual_grounded
	if wants_jump and on_ground:
		if posture == "prone" or posture == "crouch":
			posture = "stand"
			_sync_collision_capsule_to_posture()
			_apply_camera_layers()
		else:
			velocity.y = JUMP_VELOCITY
			just_jumped = true
			_virtual_grounded = false
			on_ground = false

	if not on_ground:
		velocity.y -= GRAVITY * dt
	elif velocity.y < 0.0:
		velocity.y = 0.0

	var prev_y := global_position.y
	move_and_slide()
	if bot_control_active:
		_bot_horiz_vel = Vector2(velocity.x, velocity.z)
		active_speed = _bot_horiz_vel.length()
		is_sprinting = bot_sprint_cmd and active_speed > (WALK_SPEED + 0.6) and posture == "stand"
	_virtual_grounded = false
	_apply_floor_safety_clamp(prev_y)

	var grounded := is_on_floor() or _virtual_grounded
	var just_landed := (not _was_grounded) and grounded
	_was_grounded = grounded
	coords_updated.emit(global_position)

	return {
		"move_speed": active_speed,
		"is_sprinting": is_sprinting,
		"is_grounded": grounded,
		"vertical_velocity": velocity.y,
		"just_jumped": just_jumped,
		"just_landed": just_landed,
		"posture": posture,
		"look_pitch": bot_look_pitch if bot_control_active else (cam_pitch if camera_mode == "first" else 0.0),
	}


func set_usd_world_mode(enabled: bool, ready: bool, min_y: float = 0.0) -> void:
	usd_mode = enabled
	usd_has_world = enabled and ready
	usd_fallback_floor_y = min_y if ready else 0.0


func _apply_floor_safety_clamp(prev_y: float) -> void:
	if usd_mode:
		if not usd_has_world:
			# Before companion GLB finishes loading, hold safely on default y=0 floor.
			if global_position.y < 0.0:
				global_position.y = 0.0
				if velocity.y < 0.0:
					velocity.y = 0.0
				_virtual_grounded = true
			return
		var usd_floor_y := minf(-0.5, usd_fallback_floor_y - 1.0)
		if global_position.y < usd_floor_y - 20.0:
			teleport_to(Vector3(0.0, maxf(0.5, usd_fallback_floor_y + 1.0), 0.0), 0.0)
		elif global_position.y < usd_floor_y:
			global_position.y = usd_floor_y
			if velocity.y < 0.0:
				velocity.y = 0.0
			_virtual_grounded = true
		return

	if (not xr_mode) or (not xr_has_mesh):
		# Safety floor clamp at y=0 in default flat world or before initial XR mesh arrives
		if global_position.y < 0.0:
			global_position.y = 0.0
			if velocity.y < 0.0:
				velocity.y = 0.0
			_virtual_grounded = true
		return

	var fallback_y := 0.0
	var cleared_y0 := false
	if xr_mesh_world != null and is_instance_valid(xr_mesh_world):
		fallback_y = float(xr_mesh_world.get_fallback_floor_y())
		cleared_y0 = bool(xr_mesh_world.is_cleared_by_stairway(global_position.x, 0.0, global_position.z, true))

	# Global one-way y=0 ground layer across XR mesh gaps (cleared only above descending stairways)
	if prev_y >= GLOBAL_ZERO_PREV_Y_EPS and global_position.y < 0.0 and not cleared_y0:
		global_position.y = 0.0
		if velocity.y < 0.0:
			velocity.y = 0.0
		_virtual_grounded = true

	# Dynamic -Y floor fallback (minWorldY < 0 ? minWorldY : 0)
	if global_position.y < fallback_y:
		global_position.y = fallback_y
		if velocity.y < 0.0:
			velocity.y = 0.0
		_virtual_grounded = true
	elif global_position.y < fallback_y - 20.0:
		# Emergency out-of-bounds respawn relative to fallbackFloorY
		teleport_to(Vector3(0.0, maxf(1.0, fallback_y + 1.0), 0.0), 0.0)


func _update_camera(dt: float) -> void:
	if camera == null:
		return
	var target_factor := 0.24 if posture == "prone" else (0.64 if posture == "crouch" else 1.0)
	var target_third_y := 0.42 if posture == "prone" else (0.92 if posture == "crouch" else 1.35)
	var target_fwd := 0.28 if (Input.is_key_pressed(KEY_SHIFT) and posture == "stand") else 0.12
	var cam_blend := 1.0 - exp(-10.0 * clampf(dt, 0.001, 0.1))

	_cam_height_factor += (target_factor - _cam_height_factor) * cam_blend
	_third_target_y += (target_third_y - _third_target_y) * cam_blend
	_first_forward_offset += (target_fwd - _first_forward_offset) * cam_blend

	if camera_mode == "first":
		var eye_h: float = (avatar_ctrl.rest_eye_height if avatar_ctrl != null else 1.52) * _cam_height_factor
		var eye_pos := Vector3(global_position.x, global_position.y + eye_h, global_position.z)
		var cam_pos := Vector3(
			eye_pos.x - sin(cam_yaw) * _first_forward_offset,
			eye_pos.y,
			eye_pos.z - cos(cam_yaw) * _first_forward_offset
		)
		var cos_pitch := cos(cam_pitch)
		var look_dir := Vector3(-sin(cam_yaw) * cos_pitch, -sin(cam_pitch), -cos(cam_yaw) * cos_pitch)
		camera.global_position = cam_pos
		camera.look_at(cam_pos + look_dir, Vector3.UP)
		return

	var target := Vector3(global_position.x, global_position.y + _third_target_y, global_position.z)
	var horiz := cos(cam_pitch) * cam_dist
	var vert := sin(cam_pitch) * cam_dist
	var third_pos := Vector3(
		target.x + sin(cam_yaw) * horiz,
		target.y + vert,
		target.z + cos(cam_yaw) * horiz
	)
	camera.global_position = third_pos
	camera.look_at(target, Vector3.UP)
