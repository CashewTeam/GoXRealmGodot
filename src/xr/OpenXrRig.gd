class_name OpenXrRig
extends XROrigin3D

const XrControllerVisual3DScript = preload("res://src/xr/XrControllerVisual3D.gd")

const HAND_TRACKER_LEFT := &"/user/hand_tracker/left"
const HAND_TRACKER_RIGHT := &"/user/hand_tracker/right"
const CTRL_TRACKER_LEFT := &"left_hand"
const CTRL_TRACKER_RIGHT := &"right_hand"
const POSE_AIM := &"aim_pose"
const POSE_GRIP := &"grip_pose"
const HAND_INTERACTION_PROFILE := "/interaction_profiles/ext/hand_interaction_ext"
const CONTROLLER_AIM_PITCH_OFFSET_DEG: float = -18.0

var camera: XRCamera3D = null
var left_controller: XRController3D = null
var right_controller: XRController3D = null
var left_grip_controller: XRController3D = null
var right_grip_controller: XRController3D = null
var left_controller_visual: XrControllerVisual3DScript = null
var right_controller_visual: XrControllerVisual3DScript = null
var show_controller_visuals: bool = false

var _left_aim_tip: MeshInstance3D = null
var _right_aim_tip: MeshInstance3D = null
var _logged_tracker_sigs: Dictionary = {}
var _has_prev_stage_xz: bool = false
var _prev_stage_xz: Vector3 = Vector3.ZERO
var _setup_done: bool = false


func _ready() -> void:
	ensure_setup()


func ensure_setup() -> void:
	if _setup_done:
		return
	_setup_done = true

	if camera == null:
		camera = XRCamera3D.new()
		camera.name = "XRCamera3D"
		camera.cull_mask = 3
		camera.near = 0.03
		camera.far = 4000.0
		camera.current = false
		add_child(camera)

	if left_controller == null:
		left_controller = XRController3D.new()
		left_controller.name = "LeftController"
		left_controller.tracker = CTRL_TRACKER_LEFT
		left_controller.pose = POSE_AIM
		left_controller.show_when_tracked = false
		add_child(left_controller)

	if right_controller == null:
		right_controller = XRController3D.new()
		right_controller.name = "RightController"
		right_controller.tracker = CTRL_TRACKER_RIGHT
		right_controller.pose = POSE_AIM
		right_controller.show_when_tracked = false
		add_child(right_controller)

	if left_grip_controller == null:
		left_grip_controller = XRController3D.new()
		left_grip_controller.name = "LeftGripController"
		left_grip_controller.tracker = CTRL_TRACKER_LEFT
		left_grip_controller.pose = POSE_GRIP
		left_grip_controller.show_when_tracked = false
		add_child(left_grip_controller)

	if right_grip_controller == null:
		right_grip_controller = XRController3D.new()
		right_grip_controller.name = "RightGripController"
		right_grip_controller.tracker = CTRL_TRACKER_RIGHT
		right_grip_controller.pose = POSE_GRIP
		right_grip_controller.show_when_tracked = false
		add_child(right_grip_controller)

	if left_controller_visual == null:
		left_controller_visual = XrControllerVisual3DScript.new(true)
		left_controller_visual.name = "LeftControllerVisual"
		left_controller_visual.visible = false
		left_grip_controller.add_child(left_controller_visual)

	if right_controller_visual == null:
		right_controller_visual = XrControllerVisual3DScript.new(false)
		right_controller_visual.name = "RightControllerVisual"
		right_controller_visual.visible = false
		right_grip_controller.add_child(right_controller_visual)

	if _left_aim_tip == null:
		_left_aim_tip = _make_aim_tip(Color(0.22, 0.86, 1.0, 1.0))
		_left_aim_tip.name = "LeftAimTip"
		left_controller.add_child(_left_aim_tip)

	if _right_aim_tip == null:
		_right_aim_tip = _make_aim_tip(Color(0.22, 0.94, 0.72, 1.0))
		_right_aim_tip.name = "RightAimTip"
		right_controller.add_child(_right_aim_tip)


static func _make_aim_tip(col: Color) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.0055
	sph.height = 0.011
	sph.radial_segments = 10
	sph.rings = 6
	inst.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	inst.material_override = mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.visible = false
	return inst


func set_xr_active(active: bool) -> void:
	ensure_setup()
	visible = active
	current = active
	if camera != null:
		camera.current = active
	if not active:
		show_controller_visuals = false
		_logged_tracker_sigs.clear()
		if left_controller_visual != null:
			left_controller_visual.sync_state(false)
		if right_controller_visual != null:
			right_controller_visual.sync_state(false)
		if _left_aim_tip != null:
			_left_aim_tip.visible = false
		if _right_aim_tip != null:
			_right_aim_tip.visible = false
	reset_room_walk_baseline()


static func apply_controller_aim_pitch_offset(
	raw_rot: Quaternion,
	pitch_deg: float = CONTROLLER_AIM_PITCH_OFFSET_DEG
) -> Quaternion:
	return (raw_rot.normalized() * Quaternion(Vector3.RIGHT, deg_to_rad(pitch_deg))).normalized()


func set_controller_visuals_visible(enabled: bool) -> void:
	show_controller_visuals = enabled
	if not enabled:
		if left_controller_visual != null:
			left_controller_visual.sync_state(false)
		if right_controller_visual != null:
			right_controller_visual.sync_state(false)
		if _left_aim_tip != null:
			_left_aim_tip.visible = false
		if _right_aim_tip != null:
			_right_aim_tip.visible = false


func reset_room_walk_baseline() -> void:
	_has_prev_stage_xz = false
	_prev_stage_xz = Vector3.ZERO


func get_hmd_world_pos() -> Vector3:
	ensure_setup()
	if camera != null and camera.is_inside_tree():
		return camera.global_position
	var origin_xf := global_transform if is_inside_tree() else transform
	return origin_xf * _get_hmd_local_pos()


func get_hmd_world_rot() -> Quaternion:
	ensure_setup()
	if camera != null and camera.is_inside_tree():
		return camera.global_basis.orthonormalized().get_rotation_quaternion().normalized()
	var origin_basis := (global_basis if is_inside_tree() else transform.basis).orthonormalized()
	var hmd_local_rot := camera.quaternion.normalized() if camera != null else Quaternion.IDENTITY
	return (origin_basis.get_rotation_quaternion() * hmd_local_rot).normalized()


func _get_hmd_local_pos() -> Vector3:
	if camera == null:
		return Vector3(0.0, 1.55, 0.0)
	return camera.position * world_scale


func _get_rig_to_hmd_world_xz() -> Vector3:
	var hmd_local := _get_hmd_local_pos()
	var origin_basis := global_basis if is_inside_tree() else transform.basis
	var world_offset := origin_basis * Vector3(hmd_local.x, 0.0, hmd_local.z)
	return Vector3(world_offset.x, 0.0, world_offset.z)


func consume_room_walk_delta_xz() -> Vector3:
	ensure_setup()
	var hmd_local := _get_hmd_local_pos()
	var cur_stage_xz := Vector3(hmd_local.x, 0.0, hmd_local.z)
	if not _has_prev_stage_xz:
		_prev_stage_xz = cur_stage_xz
		_has_prev_stage_xz = true
		return Vector3.ZERO
	var local_delta := cur_stage_xz - _prev_stage_xz
	_prev_stage_xz = cur_stage_xz
	if local_delta.length_squared() < 1e-10:
		return Vector3.ZERO
	var origin_basis := global_basis if is_inside_tree() else transform.basis
	var world_delta := origin_basis * local_delta
	return Vector3(world_delta.x, 0.0, world_delta.z)


func sync_origin_to_player(player_world_pos: Vector3) -> void:
	ensure_setup()
	var rig_to_hmd_xz := _get_rig_to_hmd_world_xz()
	var target_pos := Vector3(
		player_world_pos.x - rig_to_hmd_xz.x,
		player_world_pos.y,
		player_world_pos.z - rig_to_hmd_xz.z
	)
	if is_inside_tree():
		global_position = target_pos
	else:
		position = target_pos


func apply_snap_turn(turn_rad: float, player_world_pos: Vector3 = Vector3.INF) -> void:
	ensure_setup()
	if absf(turn_rad) <= 1e-6:
		return
	var anchor_pos := player_world_pos
	if not anchor_pos.is_finite():
		var hmd_w := get_hmd_world_pos()
		var cur_y := global_position.y if is_inside_tree() else position.y
		anchor_pos = Vector3(hmd_w.x, cur_y, hmd_w.z)
	quaternion = (Quaternion(Vector3.UP, turn_rad) * quaternion).normalized()
	sync_origin_to_player(anchor_pos)


func sync_to_seat(pos: Vector3, body_yaw: float) -> void:
	ensure_setup()
	var hmd_local_rot := camera.quaternion.normalized() if camera != null else Quaternion.IDENTITY
	var hmd_local_fwd := hmd_local_rot * Vector3(0.0, 0.0, -1.0)
	var hmd_local_yaw := atan2(-hmd_local_fwd.x, -hmd_local_fwd.z)
	# VRM local +Z faces world direction body_yaw; camera -Z aligns with that at body_yaw + PI.
	var target_cam_yaw := body_yaw + PI
	var origin_yaw := wrapf(target_cam_yaw - hmd_local_yaw, -PI, PI)
	quaternion = Quaternion(Vector3.UP, origin_yaw)
	sync_origin_to_player(pos)
	reset_room_walk_baseline()


func sample_tracking_frame() -> Dictionary:
	ensure_setup()
	var origin_xf := global_transform if is_inside_tree() else transform
	var origin_basis := origin_xf.basis.orthonormalized()
	var origin_rot := origin_basis.get_rotation_quaternion().normalized()

	var hmd_local_pos := camera.position if camera != null else Vector3(0.0, 1.55, 0.0)
	var hmd_local_rot := camera.quaternion.normalized() if camera != null else Quaternion.IDENTITY
	var hmd_world_pos := camera.global_position if (camera != null and camera.is_inside_tree()) else (origin_xf * (hmd_local_pos * world_scale))
	var hmd_world_rot := (origin_rot * hmd_local_rot).normalized()

	var hmd_tracked := false
	var iface := XRServer.primary_interface
	if iface != null and iface.is_initialized():
		var ts := iface.get_tracking_status()
		hmd_tracked = (ts != XRInterface.XR_NOT_TRACKING)

	var left_hand := _sample_hand_side(HAND_TRACKER_LEFT, origin_xf, origin_rot, hmd_local_pos, hmd_local_rot, true)
	var right_hand := _sample_hand_side(HAND_TRACKER_RIGHT, origin_xf, origin_rot, hmd_local_pos, hmd_local_rot, false)

	_apply_hand_interaction_ext_overlay(left_controller, CTRL_TRACKER_LEFT, left_hand, origin_xf, origin_rot)
	_apply_hand_interaction_ext_overlay(right_controller, CTRL_TRACKER_RIGHT, right_hand, origin_xf, origin_rot)

	var left_ctrl := _sample_controller_side(left_controller, left_grip_controller, CTRL_TRACKER_LEFT, left_hand, origin_xf, origin_rot)
	var right_ctrl := _sample_controller_side(right_controller, right_grip_controller, CTRL_TRACKER_RIGHT, right_hand, origin_xf, origin_rot)
	sync_controller_visuals(left_ctrl, right_ctrl)

	return {
		"hmd_tracked": hmd_tracked,
		"hmd_pos": hmd_world_pos,
		"hmd_rot": hmd_world_rot,
		"hmd_local_pos": hmd_local_pos,
		"hmd_local_rot": hmd_local_rot,
		"floor_y": origin_xf.origin.y,
		"left_controller": left_ctrl,
		"right_controller": right_ctrl,
		"left_hand": left_hand,
		"right_hand": right_hand,
	}


func trigger_haptic(side: String, frequency: float = 0.0, amplitude: float = 0.25, duration_sec: float = 0.025) -> void:
	ensure_setup()
	var is_left := (side == "left")
	var ctrl: XRController3D = left_controller if is_left else right_controller
	var tracker_name: StringName = CTRL_TRACKER_LEFT if is_left else CTRL_TRACKER_RIGHT
	if ctrl == null or not ctrl.get_is_active() or not ctrl.get_has_tracking_data():
		return
	var tracker_obj := XRServer.get_tracker(tracker_name)
	if tracker_obj != null and tracker_obj.profile == HAND_INTERACTION_PROFILE:
		return
	ctrl.trigger_haptic_pulse(&"haptic", frequency, clampf(amplitude, 0.0, 1.0), maxf(duration_sec, 0.005), 0.0)


static func _joint_origin(joint_val: Variant) -> Vector3:
	if joint_val is Transform3D:
		return (joint_val as Transform3D).origin
	if joint_val is Vector3:
		return joint_val as Vector3
	return Vector3.ZERO


static func compute_ergonomic_hand_aim_local(
	joints_local: Dictionary,
	hmd_local_pos: Vector3,
	hmd_local_rot: Quaternion,
	is_left: bool,
	for_ui: bool = false
) -> Dictionary:
	var aim_local_origin := Vector3.ZERO
	# The index knuckle stays on the palm as the fingertips close. Moving the
	# origin also rotates the shoulder ray, amplifying tip motion at a distance.
	if for_ui and joints_local.has(XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL):
		aim_local_origin = _joint_origin(joints_local[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL])
	elif for_ui and joints_local.has(XRHandTracker.HAND_JOINT_PALM):
		aim_local_origin = _joint_origin(joints_local[XRHandTracker.HAND_JOINT_PALM])
	elif joints_local.has(XRHandTracker.HAND_JOINT_THUMB_TIP) and joints_local.has(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP):
		var thumb_pos := _joint_origin(joints_local[XRHandTracker.HAND_JOINT_THUMB_TIP])
		var index_pos := _joint_origin(joints_local[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP])
		aim_local_origin = (thumb_pos + index_pos) * 0.5
	elif joints_local.has(XRHandTracker.HAND_JOINT_PALM):
		aim_local_origin = _joint_origin(joints_local[XRHandTracker.HAND_JOINT_PALM])
	elif joints_local.has(XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL):
		aim_local_origin = _joint_origin(joints_local[XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL])
	elif joints_local.has(XRHandTracker.HAND_JOINT_WRIST):
		aim_local_origin = _joint_origin(joints_local[XRHandTracker.HAND_JOINT_WRIST])

	var palm_dir := Vector3(0.0, 0.0, -1.0)
	if joints_local.has(XRHandTracker.HAND_JOINT_WRIST) and joints_local.has(XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL):
		var dir := _joint_origin(joints_local[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL]) - _joint_origin(joints_local[XRHandTracker.HAND_JOINT_WRIST])
		if dir.length_squared() > 1e-6:
			palm_dir = dir.normalized()

	var shoulder_offset := Vector3(-0.18 if is_left else 0.18, -0.22, 0.05)
	var shoulder_local := hmd_local_pos + hmd_local_rot.normalized() * shoulder_offset
	var shoulder_vec := aim_local_origin - shoulder_local
	var aim_local_forward := palm_dir
	var aim_source := "wrist_metacarpal"
	if shoulder_vec.length() > 0.12:
		var blended := shoulder_vec.normalized() * 0.65 + palm_dir * 0.35
		if blended.length_squared() > 1e-6:
			aim_local_forward = blended.normalized()
			aim_source = "shoulder_palm_blend"

	return {
		"origin": aim_local_origin,
		"forward": aim_local_forward,
		"aim_source": aim_source,
	}


func _apply_hand_interaction_ext_overlay(
	aim_node: XRController3D,
	tracker_name: StringName,
	hand_data: Dictionary,
	origin_xf: Transform3D,
	origin_rot: Quaternion
) -> void:
	var tracker_obj := XRServer.get_tracker(tracker_name)
	if tracker_obj == null or tracker_obj.profile != HAND_INTERACTION_PROFILE:
		return
	if aim_node == null or not aim_node.get_is_active() or not aim_node.get_has_tracking_data():
		return

	hand_data["tracked"] = true
	var aim_local_pos := aim_node.position * world_scale
	var aim_local_rot := aim_node.quaternion.normalized()
	var aim_local_fwd := (aim_local_rot * Vector3(0.0, 0.0, -1.0)).normalized()
	hand_data["aim_local_origin"] = aim_local_pos
	hand_data["aim_local_forward"] = aim_local_fwd
	hand_data["aim_origin"] = origin_xf * aim_local_pos
	hand_data["aim_forward"] = (origin_rot * aim_local_fwd).normalized()
	hand_data["ext_aim_valid"] = true
	hand_data["aim_source"] = "hand_interaction_ext"
	var pinch_val := clampf(aim_node.get_float(&"trigger"), 0.0, 1.0)
	hand_data["ext_pinch_value"] = pinch_val
	hand_data["ext_pinch_pressed"] = aim_node.is_button_pressed(&"trigger_click") or pinch_val > 0.75


func _sample_hand_side(
	tracker_name: StringName,
	origin_xf: Transform3D,
	origin_rot: Quaternion,
	hmd_local_pos: Vector3,
	hmd_local_rot: Quaternion,
	is_left: bool
) -> Dictionary:
	var joints_world: Dictionary = {}
	var joints_local: Dictionary = {}
	var empty := {
		"tracked": false,
		"joints_world": joints_world,
		"joints_local": joints_local,
		"aim_origin": Vector3.ZERO,
		"aim_forward": Vector3(0.0, 0.0, -1.0),
		"aim_local_origin": Vector3.ZERO,
		"aim_local_forward": Vector3(0.0, 0.0, -1.0),
		"ext_aim_valid": false,
		"ext_pinch_value": 0.0,
		"ext_pinch_pressed": false,
		"aim_source": "none",
	}

	var tracker := XRServer.get_tracker(tracker_name)
	if tracker == null or not (tracker is XRHandTracker):
		return empty
	var ht := tracker as XRHandTracker
	if not ht.has_tracking_data:
		return empty
	# Ignore controller-emulated hand skeleton so real controllers are never shadowed or hijacked.
	if ht.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER:
		return empty

	var wrist_flags := ht.get_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST)
	if (wrist_flags & XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID) == 0:
		return empty

	for j in range(XRHandTracker.HAND_JOINT_MAX):
		var flags := ht.get_hand_joint_flags(j)
		if (flags & XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID) == 0:
			continue
		var j_local := ht.get_hand_joint_transform(j)
		j_local.origin *= world_scale
		j_local.basis = j_local.basis.orthonormalized()
		if not j_local.origin.is_finite():
			continue
		var j_world := Transform3D(Basis((origin_rot * j_local.basis.get_rotation_quaternion()).normalized()), origin_xf * j_local.origin)
		joints_local[j] = j_local
		joints_world[j] = j_world

	if not joints_world.has(XRHandTracker.HAND_JOINT_WRIST):
		return empty

	var aim_res := compute_ergonomic_hand_aim_local(joints_local, hmd_local_pos, hmd_local_rot, is_left)
	var ui_aim := compute_ergonomic_hand_aim_local(joints_local, hmd_local_pos, hmd_local_rot, is_left, true)
	var aim_local_origin: Vector3 = aim_res["origin"]
	var aim_local_forward: Vector3 = aim_res["forward"]

	var aim_origin := origin_xf * aim_local_origin
	var aim_forward := (origin_rot * aim_local_forward).normalized()

	return {
		"tracked": true,
		"joints_world": joints_world,
		"joints_local": joints_local,
		"aim_origin": aim_origin,
		"aim_forward": aim_forward,
		"ui_aim_origin": origin_xf * (ui_aim["origin"] as Vector3),
		"ui_aim_forward": origin_rot * (ui_aim["forward"] as Vector3),
		"aim_local_origin": aim_local_origin,
		"aim_local_forward": aim_local_forward,
		"ext_aim_valid": false,
		"ext_pinch_value": 0.0,
		"ext_pinch_pressed": false,
		"aim_source": str(aim_res.get("aim_source", "wrist_metacarpal")),
	}


func sync_controller_visuals(left_ctrl: Dictionary, right_ctrl: Dictionary) -> void:
	var allow := visible and show_controller_visuals
	var l_tracked := allow and bool(left_ctrl.get("tracked", false))
	var r_tracked := allow and bool(right_ctrl.get("tracked", false))
	if left_controller_visual != null:
		left_controller_visual.sync_state(
			l_tracked,
			float(left_ctrl.get("trigger", 0.0)),
			float(left_ctrl.get("grip", 0.0)),
			left_ctrl.get("stick", Vector2.ZERO) as Vector2,
			bool(left_ctrl.get("ax_pressed", false)),
			bool(left_ctrl.get("by_pressed", false)),
			bool(left_ctrl.get("menu_pressed", false))
		)
	if right_controller_visual != null:
		right_controller_visual.sync_state(
			r_tracked,
			float(right_ctrl.get("trigger", 0.0)),
			float(right_ctrl.get("grip", 0.0)),
			right_ctrl.get("stick", Vector2.ZERO) as Vector2,
			bool(right_ctrl.get("ax_pressed", false)),
			bool(right_ctrl.get("by_pressed", false)),
			bool(right_ctrl.get("menu_pressed", false))
		)
	if _left_aim_tip != null:
		_left_aim_tip.visible = l_tracked
	if _right_aim_tip != null:
		_right_aim_tip.visible = r_tracked


func _find_fallback_tracker_pose(tracker_obj: Variant) -> XRPose:
	if tracker_obj == null or not (tracker_obj is XRPositionalTracker):
		return null
	var pt := tracker_obj as XRPositionalTracker
	for pose_name: StringName in [POSE_AIM, POSE_GRIP, &"aim", &"grip", &"default"]:
		var pose := pt.get_pose(pose_name)
		if pose != null and pose.has_tracking_data:
			return pose
	return null


func _sample_controller_side(
	aim_node: XRController3D,
	grip_node: XRController3D,
	tracker_name: StringName,
	hand_data: Dictionary,
	origin_xf: Transform3D,
	origin_rot: Quaternion
) -> Dictionary:
	var tracked := false
	var aim_local_pos := Vector3.ZERO
	var aim_local_rot := Quaternion.IDENTITY
	var grip_local_pos := Vector3.ZERO
	var grip_local_rot := Quaternion.IDENTITY
	var stick := Vector2.ZERO
	var trigger := 0.0
	var grip := 0.0
	var trigger_click := false
	var ax_pressed := false
	var by_pressed := false
	var menu_pressed := false

	var tracker_obj := XRServer.get_tracker(tracker_name)
	var is_hand_interaction_only := false
	if tracker_obj != null and bool(hand_data.get("tracked", false)):
		if tracker_obj.profile == HAND_INTERACTION_PROFILE:
			is_hand_interaction_only = true

	var aim_has_pose := aim_node != null and aim_node.get_is_active() and aim_node.get_has_tracking_data()
	var grip_has_pose := grip_node != null and grip_node.get_is_active() and grip_node.get_has_tracking_data()
	var fallback_pose: XRPose = null
	if not is_hand_interaction_only and not aim_has_pose and not grip_has_pose:
		fallback_pose = _find_fallback_tracker_pose(tracker_obj)

	if not is_hand_interaction_only and (aim_has_pose or grip_has_pose or fallback_pose != null):
		tracked = true
		if aim_has_pose:
			aim_local_pos = aim_node.position * world_scale
			aim_local_rot = aim_node.quaternion.normalized()
		elif grip_has_pose:
			aim_local_pos = grip_node.position * world_scale
			aim_local_rot = grip_node.quaternion.normalized()
		else:
			aim_local_pos = fallback_pose.transform.origin * world_scale
			aim_local_rot = fallback_pose.transform.basis.orthonormalized().get_rotation_quaternion().normalized()
		aim_local_rot = apply_controller_aim_pitch_offset(aim_local_rot)

		if grip_has_pose:
			grip_local_pos = grip_node.position * world_scale
			grip_local_rot = grip_node.quaternion.normalized()
		elif tracker_obj != null and tracker_obj is XRPositionalTracker:
			var g_pose := (tracker_obj as XRPositionalTracker).get_pose(POSE_GRIP)
			if g_pose != null and g_pose.has_tracking_data:
				grip_local_pos = g_pose.transform.origin * world_scale
				grip_local_rot = g_pose.transform.basis.orthonormalized().get_rotation_quaternion().normalized()
			else:
				grip_local_pos = aim_local_pos
				grip_local_rot = aim_local_rot
		else:
			grip_local_pos = aim_local_pos
			grip_local_rot = aim_local_rot

		if not grip_has_pose and grip_node != null:
			var inv_scale := 1.0 / maxf(world_scale, 1e-4)
			grip_node.position = grip_local_pos * inv_scale
			grip_node.quaternion = grip_local_rot
		if not aim_has_pose and aim_node != null:
			var inv_scale_aim := 1.0 / maxf(world_scale, 1e-4)
			aim_node.position = aim_local_pos * inv_scale_aim
			aim_node.quaternion = aim_local_rot

		if aim_node != null:
			stick = aim_node.get_vector2(&"primary")
			trigger = clampf(aim_node.get_float(&"trigger"), 0.0, 1.0)
			grip = clampf(aim_node.get_float(&"grip"), 0.0, 1.0)
			trigger_click = aim_node.is_button_pressed(&"trigger_click") or aim_node.is_button_pressed(&"trigger") or trigger >= 0.55
			ax_pressed = aim_node.is_button_pressed(&"ax_button")
			by_pressed = aim_node.is_button_pressed(&"by_button")
			menu_pressed = aim_node.is_button_pressed(&"menu_button")

	if visible:
		var sig := "%s|%s|aim=%s|grip=%s|fb=%s|tracked=%s" % [
			str(tracker_name),
			str(tracker_obj.profile if tracker_obj != null else "null"),
			str(aim_has_pose),
			str(grip_has_pose),
			str(fallback_pose != null),
			str(tracked),
		]
		var key := str(tracker_name)
		if str(_logged_tracker_sigs.get(key, "")) != sig:
			_logged_tracker_sigs[key] = sig
			print("[OpenXrRig] ", sig)

	var aim_pos := origin_xf * aim_local_pos
	var aim_rot := (origin_rot * aim_local_rot).normalized()
	var grip_pos := origin_xf * grip_local_pos
	var grip_rot := (origin_rot * grip_local_rot).normalized()

	return {
		"tracked": tracked,
		"hand_interaction": tracker_obj != null and tracker_obj.profile == HAND_INTERACTION_PROFILE,
		"aim_pos": aim_pos,
		"aim_rot": aim_rot,
		"grip_pos": grip_pos,
		"grip_rot": grip_rot,
		"aim_local_pos": aim_local_pos,
		"aim_local_rot": aim_local_rot,
		"grip_local_pos": grip_local_pos,
		"grip_local_rot": grip_local_rot,
		"stick": stick,
		"trigger": trigger,
		"grip": grip,
		"trigger_click": trigger_click,
		"ax_pressed": ax_pressed,
		"by_pressed": by_pressed,
		"menu_pressed": menu_pressed,
	}
