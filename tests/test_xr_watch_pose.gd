extends SceneTree

const PoseSolverScript = preload("res://src/xr/XrWatchPoseSolver.gd")
const SpatialPanelScript = preload("res://src/xr/XrSpatialUiPanel.gd")
const WatchRigScript = preload("res://src/xr/XrWatchUiRig.gd")
const UiPointerScript = preload("res://src/xr/XrUiPointer.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _assert_near(a: float, b: float, eps: float, msg: String) -> bool:
	if absf(a - b) > eps:
		_fail("%s (got=%f expected=%f)" % [msg, a, b])
		return false
	return true


func _assert_vec3_near(a: Vector3, b: Vector3, eps: float, msg: String) -> bool:
	if a.distance_to(b) > eps:
		_fail("%s (got=%s expected=%s)" % [msg, str(a), str(b)])
		return false
	return true


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	if not _test_solver_angle_thresholds():
		return
	if not _test_solver_deadzone_and_hide_pull():
		return
	if not _test_look_at_and_container_rotation():
		return
	if not _test_head_fallback_transform():
		return
	if not _test_left_controller_grip_to_wrist():
		return
	if not await _test_spatial_panel_mapping_and_mount():
		return
	if not await _test_rig_and_pointer_e2e():
		return
	print("ALL XrWatchPose & WatchUI TESTS PASSED")
	quit(0)


func _test_solver_angle_thresholds() -> bool:
	var hmd_pos := Vector3(0.0, 1.6, 0.0)
	var wrist_pos := Vector3(-0.2, 1.3, -0.35)
	var res := PoseSolverScript.step(
		wrist_pos,
		wrist_pos,
		PoseSolverScript.DEFAULT_REFERENCE_ORIENTATION,
		hmd_pos,
		Quaternion.IDENTITY,
		1.0 / 90.0,
		false
	)
	if not _assert_true(bool(res["visible"]), "reference orientation should be visible"):
		return false
	if not _assert_true(float(res["angle_difference_rad"]) < 0.001, "reference angle diff < 0.001"):
		return false

	# Within 55 deg (e.g. 50 deg) -> visible
	var within_55 := PoseSolverScript.DEFAULT_REFERENCE_ORIENTATION * Quaternion(Vector3.BACK, deg_to_rad(50.0))
	var res_50 := PoseSolverScript.step(
		wrist_pos,
		wrist_pos,
		within_55,
		hmd_pos,
		Quaternion.IDENTITY,
		1.0 / 90.0,
		false
	)
	if not _assert_true(bool(res_50["visible"]), "50 deg within 55 deg threshold should stay visible"):
		return false

	# Beyond 55 deg (e.g. 65 deg) -> hidden unless hide disabled
	var beyond_55 := PoseSolverScript.DEFAULT_REFERENCE_ORIENTATION * Quaternion(Vector3.BACK, deg_to_rad(65.0))
	var auto_hidden := PoseSolverScript.step(
		wrist_pos,
		wrist_pos,
		beyond_55,
		hmd_pos,
		Quaternion.IDENTITY,
		1.0 / 90.0,
		false
	)
	if not _assert_true(not bool(auto_hidden["visible"]), "65 deg beyond 55 deg should hide"):
		return false

	var locked_visible := PoseSolverScript.step(
		wrist_pos,
		wrist_pos,
		beyond_55,
		hmd_pos,
		Quaternion.IDENTITY,
		1.0 / 90.0,
		true
	)
	if not _assert_true(bool(locked_visible["visible"]), "locked expanded state overrides angle hide"):
		return false
	return true


func _test_solver_deadzone_and_hide_pull() -> bool:
	var old_root := Vector3(0.0, 1.2, -0.3)
	var slight_move := Vector3(0.005, 1.204, -0.3) # ~0.64cm < 1cm
	var deadzone_res := PoseSolverScript.step(
		old_root,
		slight_move,
		PoseSolverScript.DEFAULT_REFERENCE_ORIENTATION,
		Vector3(0.0, 1.6, 0.0),
		Quaternion.IDENTITY,
		1.0 / 90.0,
		false
	)
	if not _assert_vec3_near(deadzone_res["root_position"], old_root, 1e-6, "deadzone <1cm keeps position fixed"):
		return false
	if not _assert_true(bool(deadzone_res["visible"]), "deadzone keeps visible"):
		return false

	# Pull 6cm (between 1cm and 9cm) -> smoothly follows, still visible
	var mid_pull := Vector3(0.06, 1.2, -0.3)
	var mid_res := PoseSolverScript.step(
		old_root,
		mid_pull,
		PoseSolverScript.DEFAULT_REFERENCE_ORIENTATION,
		Vector3(0.0, 1.6, 0.0),
		Quaternion.IDENTITY,
		1.0 / 90.0,
		false
	)
	if not _assert_true(bool(mid_res["visible"]), "6cm < 9cm hide pull stays visible"):
		return false
	var mid_pos: Vector3 = mid_res["root_position"]
	if not _assert_true(mid_pos.x > old_root.x and mid_pos.x < mid_pull.x - PoseSolverScript.DEFAULT_MAX_DISTANCE_METERS, "6cm pull smoothly moves toward edge"):
		return false

	# Pull 12cm (> 9cm hide_pull_distance_meters) -> hides when unlocked, stays visible when locked
	var far_pull := Vector3(0.12, 1.2, -0.3)
	var unlocked_far := PoseSolverScript.step(
		old_root,
		far_pull,
		PoseSolverScript.DEFAULT_REFERENCE_ORIENTATION,
		Vector3(0.0, 1.6, 0.0),
		Quaternion.IDENTITY,
		1.0 / 90.0,
		false
	)
	if not _assert_true(not bool(unlocked_far["visible"]), "12cm > 9cm pull hides when unlocked"):
		return false

	var locked_far := PoseSolverScript.step(
		old_root,
		far_pull,
		PoseSolverScript.DEFAULT_REFERENCE_ORIENTATION,
		Vector3(0.0, 1.6, 0.0),
		Quaternion.IDENTITY,
		1.0 / 90.0,
		true
	)
	if not _assert_true(bool(locked_far["visible"]), "12cm > 9cm pull stays visible when locked"):
		return false
	return true


func _test_look_at_and_container_rotation() -> bool:
	var root_pos := Vector3(-0.2, 1.2, -0.4)
	var hmd_pos := Vector3(0.0, 1.6, 0.0)
	var root_rot := PoseSolverScript.look_at_neg_z(root_pos, hmd_pos)
	var to_head := (hmd_pos - root_pos).normalized()

	var root_neg_z := (root_rot * Vector3(0.0, 0.0, -1.0)).normalized()
	if not _assert_vec3_near(root_neg_z, to_head, 1e-4, "root local -Z points toward HMD"):
		return false

	var container_world_rot := root_rot * PoseSolverScript.compute_container_local_rotation(-31.0, 180.0)
	var panel_front := (container_world_rot * Vector3(0.0, 0.0, 1.0)).normalized()
	if not _assert_true(panel_front.dot(to_head) > 0.8, "container +Z front faces HMD (dot > 0.8)"):
		return false

	var pos_z_rot := PoseSolverScript.look_at_pos_z(root_pos, hmd_pos)
	var pos_z_front := (pos_z_rot * Vector3(0.0, 0.0, 1.0)).normalized()
	if not _assert_vec3_near(pos_z_front, to_head, 1e-4, "look_at_pos_z +Z faces HMD"):
		return false
	return true


func _test_head_fallback_transform() -> bool:
	var hmd_pos := Vector3(1.0, 1.7, -0.5)
	var hmd_rot := Quaternion(Vector3.UP, 0.5)
	var fb := PoseSolverScript.compute_head_fallback_transform(
		hmd_pos,
		hmd_rot,
		PoseSolverScript.DEFAULT_HEAD_FALLBACK_OFFSET
	)
	var pos: Vector3 = fb["position"]
	var rot: Quaternion = fb["rotation"]
	if not _assert_true(pos.is_finite() and rot.is_finite(), "head fallback pose is finite"):
		return false
	var dist := pos.distance_to(hmd_pos)
	if not _assert_near(dist, PoseSolverScript.DEFAULT_HEAD_FALLBACK_OFFSET.length(), 1e-4, "head fallback distance"):
		return false
	var neg_z := (rot * Vector3(0.0, 0.0, -1.0)).normalized()
	if not _assert_vec3_near(neg_z, (hmd_pos - pos).normalized(), 1e-4, "head fallback -Z faces HMD"):
		return false
	return true


func _test_left_controller_grip_to_wrist() -> bool:
	var hmd_pos := Vector3(0.0, 1.6, 0.0)
	var grip_pos := Vector3(-0.22, 1.25, -0.35)

	# 1. Straight forward controller -> wrist behind & below grip, watch hidden
	var forward_anchor := PoseSolverScript.left_controller_grip_to_wrist_pose(grip_pos, Quaternion.IDENTITY)
	var f_pos: Vector3 = forward_anchor["position"]
	if not _assert_true(f_pos.z > grip_pos.z and f_pos.y < grip_pos.y, "forward grip places wrist behind & below"):
		return false
	var forward_step := PoseSolverScript.step(
		f_pos,
		f_pos,
		forward_anchor["rotation"],
		hmd_pos,
		Quaternion.IDENTITY,
		1.0 / 90.0,
		false
	)
	if not _assert_true(not bool(forward_step["visible"]), "forward controller hides watch"):
		return false

	# 2. Horizontal across chest tilted 30 deg toward HMD -> watch visible
	var yaw_right := Quaternion(Vector3.UP, -PI * 0.5)
	var roll_tilt := Quaternion(Vector3.RIGHT, deg_to_rad(120.0))
	var watch_ctrl_rot := (roll_tilt * yaw_right).normalized()
	var watch_anchor := PoseSolverScript.left_controller_grip_to_wrist_pose(grip_pos, watch_ctrl_rot)
	var watch_step := PoseSolverScript.step(
		watch_anchor["position"],
		watch_anchor["position"],
		watch_anchor["rotation"],
		hmd_pos,
		Quaternion.IDENTITY,
		1.0 / 90.0,
		false
	)
	if not _assert_true(float(watch_step["angle_difference_rad"]) < PoseSolverScript.DEFAULT_MAX_ANGLE_RAD, "watch-check controller angle within threshold"):
		return false
	if not _assert_true(bool(watch_step["visible"]), "watch-check controller shows watch"):
		return false
	return true


func _test_spatial_panel_mapping_and_mount() -> bool:
	var scene_root := Node3D.new()
	root.add_child(scene_root)
	await process_frame

	var panel := SpatialPanelScript.new()
	panel.configure(Vector2i(1000, 500), Vector2(2.0, 1.0))
	scene_root.add_child(panel)
	panel.global_position = Vector3(1.0, 2.0, -3.0)
	panel.global_basis = Basis(Quaternion(Vector3.UP, deg_to_rad(90.0)))

	# Wait a frame for transforms
	await process_frame

	# Check Area3D layer = 1 << 15, mask = 0
	var area := panel.get_area()
	if not _assert_true(area.collision_layer == (1 << 15), "panel area collision_layer == 1 << 15"):
		return false
	if not _assert_true(area.collision_mask == 0, "panel area collision_mask == 0"):
		return false

	# Local-to-world point mapping under 90 deg Y rotation:
	# local (+X, +Y, 0) -> world (+0, +Y, -X)
	var p_center := panel.global_transform * Vector3(0.0, 0.0, 0.0)
	var p_tl := panel.global_transform * Vector3(-1.0, 0.5, 0.0)
	var p_br := panel.global_transform * Vector3(1.0, -0.5, 0.0)
	var p_clamp := panel.global_transform * Vector3(2.5, -2.0, 0.0)

	var vp_center := panel.world_point_to_viewport(p_center)
	var vp_tl := panel.world_point_to_viewport(p_tl)
	var vp_br := panel.world_point_to_viewport(p_br)
	var vp_clamp := panel.world_point_to_viewport(p_clamp)

	if not _assert_near(vp_center.x, 500.0, 0.1, "center x") or not _assert_near(vp_center.y, 250.0, 0.1, "center y"):
		return false
	if not _assert_near(vp_tl.x, 0.0, 0.1, "top-left x") or not _assert_near(vp_tl.y, 0.0, 0.1, "top-left y"):
		return false
	if not _assert_near(vp_br.x, 1000.0, 0.1, "bottom-right x") or not _assert_near(vp_br.y, 500.0, 0.1, "bottom-right y"):
		return false
	if not _assert_near(vp_clamp.x, 1000.0, 0.1, "clamped x") or not _assert_near(vp_clamp.y, 500.0, 0.1, "clamped y"):
		return false

	# Control reparenting + unmount
	var old_holder := Control.new()
	scene_root.add_child(old_holder)
	var btn := Button.new()
	old_holder.add_child(btn)
	panel.mount_control(btn)
	if not _assert_true(panel.get_mounted_control() == btn, "mounted control matches"):
		return false
	if not _assert_true(btn.get_parent() == panel.get_sub_viewport(), "control reparented to SubViewport"):
		return false
	if not _assert_true(is_equal_approx(btn.anchor_right, 1.0) and is_equal_approx(btn.anchor_bottom, 1.0), "FULL_RECT anchors applied"):
		return false

	var unmounted := panel.unmount_control()
	if not _assert_true(unmounted == btn and panel.get_mounted_control() == null, "unmount returns control"):
		unmounted.queue_free()
		scene_root.queue_free()
		return false
	unmounted.queue_free()

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true


func _test_rig_and_pointer_e2e() -> bool:
	var scene_root := Node3D.new()
	root.add_child(scene_root)

	var rig := WatchRigScript.new()
	scene_root.add_child(rig)
	var pointer := UiPointerScript.new()
	scene_root.add_child(pointer)

	var expanded_events: Array[bool] = []
	rig.watch_expanded_changed.connect(func(exp: bool) -> void: expanded_events.append(exp))

	# Test main menu floating placement ~1.35m in front of HMD facing user
	var hmd_pos := Vector3(0.0, 1.6, 0.0)
	rig.set_main_menu_visible(true)
	var base_frame := {
		"hmd_tracked": true,
		"hmd_pos": hmd_pos,
		"hmd_rot": Quaternion.IDENTITY,
		"floor_y": 0.0,
		"left_controller": { "tracked": false },
		"right_controller": { "tracked": false },
		"left_hand": { "tracked": false },
		"right_hand": { "tracked": false },
	}
	rig.update_from_tracking(base_frame, 1.0 / 90.0)
	if not _assert_true(rig.is_ui_blocking_locomotion(), "main menu open blocks locomotion"):
		return false
	var mm_panel := rig.get_main_menu_panel()
	var horiz_dist := Vector2(mm_panel.global_position.x - hmd_pos.x, mm_panel.global_position.z - hmd_pos.z).length()
	if not _assert_near(horiz_dist, 1.35, 0.02, "main menu placed ~1.35m in front of HMD"):
		return false
	var mm_front := (mm_panel.global_basis.get_rotation_quaternion() * Vector3(0.0, 0.0, 1.0)).normalized()
	if not _assert_true(mm_front.dot((hmd_pos - mm_panel.global_position).normalized()) > 0.95, "main menu +Z faces HMD"):
		return false

	# Close main menu, test wrist pill & pinch/controller interaction
	rig.set_main_menu_visible(false)
	if not _assert_true(not rig.is_ui_blocking_locomotion(), "closed UI does not block locomotion"):
		return false

	var wrist_pos := Vector3(-0.2, 1.3, -0.35)
	var wrist_tf := Transform3D(Basis(PoseSolverScript.DEFAULT_REFERENCE_ORIENTATION), wrist_pos)
	var hand_frame := {
		"hmd_tracked": true,
		"hmd_pos": hmd_pos,
		"hmd_rot": Quaternion.IDENTITY,
		"floor_y": 0.0,
		"left_controller": { "tracked": false },
		"right_controller": { "tracked": false },
		"left_hand": {
			"tracked": true,
			"joints_world": { 1: wrist_tf },
			"joints_local": {},
			"aim_origin": wrist_pos,
			"aim_forward": Vector3(0.0, 0.0, -1.0),
		},
		"right_hand": {
			"tracked": true,
			"joints_world": {},
			"joints_local": {},
			"aim_origin": Vector3.ZERO,
			"aim_forward": Vector3(0.0, 0.0, -1.0),
		},
	}
	rig.update_from_tracking(hand_frame, 1.0 / 90.0)
	var pill := rig.get_pill_panel()
	if not _assert_true(pill.visible and not rig.is_menu_expanded(), "wrist raise shows collapsed pill"):
		return false

	# Aim right hand directly at pill center and ensure thumb+middle pinch does NOT click,
	# while thumb+index pinch (< 0.020m) DOES click and expand the deck!
	await physics_frame
	await physics_frame

	var pill_center := pill.global_position
	var ray_origin := Vector3(0.2, 1.3, -0.1)
	var ray_dir := (pill_center - ray_origin).normalized()

	# 1. Thumb + Middle pinch only (Index far away 0.06m) -> hover only, NO click
	hand_frame["right_hand"]["aim_origin"] = ray_origin
	hand_frame["right_hand"]["aim_forward"] = ray_dir
	hand_frame["right_hand"]["joints_world"] = {
		5: Transform3D(Basis.IDENTITY, Vector3(0.2, 1.3, -0.1)),
		10: Transform3D(Basis.IDENTITY, Vector3(0.2, 1.36, -0.1)), # 6cm away
		15: Transform3D(Basis.IDENTITY, Vector3(0.2, 1.305, -0.1)), # 0.5cm middle pinch
	}
	var res_hover := pointer.update_from_tracking(hand_frame, rig.get_interactive_panels(), 1.0 / 90.0)
	if not _assert_true(bool(res_hover["pointing"]) and res_hover["hit_panel"] == pill, "right hand points at pill"):
		return false
	await process_frame
	if not _assert_true(not rig.is_menu_expanded(), "thumb+middle pinch must not trigger UI click"):
		return false

	# 2. Thumb + Index pinch (< 0.020m) -> press + release clicks pill -> expands deck
	hand_frame["right_hand"]["joints_world"][10] = Transform3D(Basis.IDENTITY, Vector3(0.2, 1.312, -0.1)) # 1.2cm < 2.0cm
	pointer.update_from_tracking(hand_frame, rig.get_interactive_panels(), 1.0 / 90.0)
	await process_frame
	hand_frame["right_hand"]["joints_world"][10] = Transform3D(Basis.IDENTITY, Vector3(0.2, 1.340, -0.1)) # 4.0cm > 3.2cm release
	pointer.update_from_tracking(hand_frame, rig.get_interactive_panels(), 1.0 / 90.0)
	await process_frame
	if not _assert_true(rig.is_menu_expanded(), "thumb+index pinch click expands watch deck"):
		return false
	if not _assert_true(rig.is_ui_blocking_locomotion(), "expanded watch deck blocks locomotion"):
		return false
	if not _assert_true(expanded_events.size() == 1 and expanded_events[0] == true, "watch_expanded_changed(true) emitted"):
		return false

	# 3. Left controller by_pressed edge toggles expansion off
	var ctrl_frame := {
		"hmd_tracked": true,
		"hmd_pos": hmd_pos,
		"hmd_rot": Quaternion.IDENTITY,
		"floor_y": 0.0,
		"left_controller": { "tracked": true, "grip_pos": Vector3(-0.2, 1.25, -0.35), "grip_rot": Quaternion.IDENTITY, "by_pressed": true, "menu_pressed": false },
		"right_controller": { "tracked": false },
		"left_hand": { "tracked": false },
		"right_hand": { "tracked": false },
	}
	rig.update_from_tracking(ctrl_frame, 1.0 / 90.0)
	if not _assert_true(not rig.is_menu_expanded(), "left controller by_pressed edge toggles deck closed"):
		return false

	# 4. Controller aim & click switches active pointer side when left clicks
	rig.set_main_menu_visible(true)
	rig.update_from_tracking(ctrl_frame, 1.0 / 90.0)
	await physics_frame
	await physics_frame

	var mm_ctrl := Control.new()
	var mm_btn := Button.new()
	mm_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mm_ctrl.add_child(mm_btn)
	rig.mount_main_menu(mm_ctrl)
	var mm_clicked := [false]
	mm_btn.pressed.connect(func() -> void: mm_clicked[0] = true)
	await process_frame

	var mm_aim_origin := Vector3(0.0, 1.5, 0.0)
	var mm_dir := (rig.get_main_menu_panel().global_position - mm_aim_origin).normalized()
	var aim_rot := PoseSolverScript.look_at_neg_z(mm_aim_origin, rig.get_main_menu_panel().global_position)
	ctrl_frame["left_controller"] = {
		"tracked": true,
		"aim_pos": mm_aim_origin,
		"aim_rot": aim_rot,
		"grip_pos": Vector3(-0.2, 1.25, -0.35),
		"grip_rot": Quaternion.IDENTITY,
		"stick": Vector2(0.0, 0.8),
		"trigger": 0.9,
		"trigger_click": false,
		"by_pressed": false,
		"menu_pressed": false,
	}
	var ptr_res := pointer.update_from_tracking(ctrl_frame, rig.get_interactive_panels(), 1.0 / 90.0)
	if not _assert_true(bool(ptr_res["pointing"]) and ptr_res["active_side"] == "left", "left controller click switches active_side to left"):
		return false
	await process_frame
	ctrl_frame["left_controller"]["trigger"] = 0.0
	pointer.update_from_tracking(ctrl_frame, rig.get_interactive_panels(), 1.0 / 90.0)
	await process_frame
	if not _assert_true(mm_clicked[0], "controller trigger > 0.7 press+release clicks MainMenu button"):
		return false

	var unmounted_mm := rig.unmount_main_menu()
	if unmounted_mm != null:
		unmounted_mm.queue_free()

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true
