extends SceneTree

const OpenXrRigScript = preload("res://src/xr/OpenXrRig.gd")
const PoseSolverScript = preload("res://src/xr/XrWatchPoseSolver.gd")
const MainMenuScript = preload("res://src/ui/menu/MainMenu.gd")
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
	if not await _test_quest_in_room_wrist_raise():
		return
	if not await _test_spatial_panel_mapping_and_mount():
		return
	if not await _test_analytic_ray_intersection():
		return
	if not await _test_click_deadzone_and_slider_drag():
		return
	for step_m: float in [0.006, 0.0005]:
		if not await _test_hand_sweep(step_m):
			return
	if not await _test_hand_pinch_target():
		return
	if not await _test_controller_and_hand_scrolling():
		return
	if not await _test_dual_hand_hover_switch_and_haptics():
		return
	if not await _test_main_menu_grip_drag_and_right_button():
		return
	if not await _test_window_handle():
		return
	if not _test_ergonomic_hand_aim_helper():
		return
	if not await _test_y_button_and_real_main_menu_trigger_click():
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


func _test_quest_in_room_wrist_raise() -> bool:
	var rig := WatchRigScript.new()
	root.add_child(rig)
	rig.quest_hand_raise = true
	rig.set_in_room(true)
	var hmd := Vector3(2.0, 1.6, -3.0)
	var facing := Quaternion(Vector3.UP, PI * 0.5)
	var raised := hmd + facing * Vector3(-0.19, -0.25, -0.39)
	var wrist := Transform3D(Basis(facing), raised)
	var joints := {XRHandTracker.HAND_JOINT_WRIST: wrist}
	var hand := {"tracked": true, "joints_world": joints}
	var frame := {"hmd_tracked": true, "hmd_pos": hmd, "hmd_rot": facing, "left_hand": hand}
	var dt := 1.0 / 72.0
	var pill := rig.get_pill_panel()
	var middle := XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL
	var straight := Transform3D(Basis(facing), raised + facing * Vector3.FORWARD * 0.08)
	var across := Transform3D(Basis(facing), raised + facing * Vector3.RIGHT * 0.08)
	joints[middle] = straight
	for i in range(36):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(not pill.visible, "holding the hand straight out must not summon the watch"):
		return false
	joints[middle] = across
	for i in range(18):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(pill.is_visible_in_tree(), "Quest: a raised left wrist need not match the preset rotation"):
		return false
	if not _assert_true(pill.global_position.distance_to(raised) < 0.13, "watch button anchored near raised wrist"):
		return false
	joints[middle] = straight
	for i in range(36):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(not pill.visible, "turning the hand away hides the button without dropping the arm"):
		return false
	var resting := hmd + facing * Vector3(-0.12, -0.36, -0.34)
	joints[XRHandTracker.HAND_JOINT_WRIST] = Transform3D(Basis(facing), resting)
	joints[middle] = Transform3D(Basis(facing), resting + facing * Vector3.RIGHT * 0.08)
	for i in range(36):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(not pill.visible, "resting across the chest must not summon the watch"):
		return false
	joints[XRHandTracker.HAND_JOINT_WRIST] = wrist
	joints[middle] = across
	for i in range(18):
		rig.update_from_tracking(frame, dt)
	hand["tracked"] = false
	rig.update_from_tracking(frame, dt)
	if not _assert_true(pill.visible, "one missing hand sample must not hide the watch"):
		return false
	for i in range(20):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(not pill.visible, "watch hides after tracking loss"):
		return false

	# Quest may expose just the EXT hand interaction pose through the controller tracker.
	var pose := {"tracked": true, "hand_interaction": true, "grip_pos": hmd + facing * Vector3(-0.12, -0.15, -0.57), "grip_rot": facing}
	frame["left_controller"] = pose
	for i in range(36):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(not pill.visible, "extended EXT hand alone must not summon the watch"):
		return false
	pose["grip_pos"] = hmd + facing * Vector3(-0.12, -0.15, -0.38)
	for i in range(18):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(pill.visible, "Quest: EXT hand pose alone can raise the watch"):
		return false
	var pointer := UiPointerScript.new()
	root.add_child(pointer)
	var ray_origin := hmd + facing * Vector3(0.12, -0.18, -0.10)
	var right_hand := {
		"tracked": true,
		"aim_origin": ray_origin,
		"aim_forward": ray_origin.direction_to(pill.global_position),
		"ext_pinch_value": 0.0,
	}
	frame["right_hand"] = right_hand
	await process_frame
	for pinch in [0.0, 0.95, 0.0]:
		right_hand["ext_pinch_value"] = pinch
		rig.update_from_tracking(frame, dt)
		pointer.update_from_tracking(frame, rig.get_interactive_panels(), dt)
		await process_frame
	if not _assert_true(rig.get_deck_panel().is_visible_in_tree(), "right-hand pinch expands the Quest room menu"):
		return false
	pointer.queue_free()
	rig.set_menu_expanded(false)
	if not _assert_true(not pill.visible, "closing the deck must not flash the button before checking the wrist"):
		return false
	pose["grip_pos"] = hmd + facing * Vector3(-0.22, -0.66, -0.15)
	for i in range(20):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(not pill.visible, "watch hides with hand at side"):
		return false
	pose["hand_interaction"] = false
	pose["grip_pos"] = raised
	for i in range(35):
		rig.update_from_tracking(frame, dt)
	if not _assert_true(not pill.visible, "physical controller keeps its own wrist gesture"):
		return false
	rig.queue_free()
	await process_frame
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


func _test_analytic_ray_intersection() -> bool:
	var scene_root := Node3D.new()
	root.add_child(scene_root)
	await process_frame

	# Scaled parent (0.5 like WristContainer) + rotated panel
	var parent_holder := Node3D.new()
	parent_holder.scale = Vector3(0.5, 0.5, 0.5)
	scene_root.add_child(parent_holder)

	var p_near := SpatialPanelScript.new()
	p_near.configure(Vector2i(400, 200), Vector2(2.0, 1.0)) # world size 1.0m x 0.5m
	parent_holder.add_child(p_near)
	p_near.global_position = Vector3(0.0, 1.5, -1.0)
	p_near.global_basis = Basis(Quaternion(Vector3.UP, deg_to_rad(30.0))).scaled(Vector3(0.5, 0.5, 0.5))

	var p_far := SpatialPanelScript.new()
	p_far.configure(Vector2i(400, 200), Vector2(2.0, 1.0))
	scene_root.add_child(p_far)
	p_far.global_position = Vector3(0.0, 1.5, -2.0)

	await process_frame

	var origin := Vector3(0.0, 1.5, 0.0)
	var front_hit := p_near.intersect_ray(origin, Vector3(0.0, 0.0, -1.0), 4.0, false)
	if not _assert_true(not front_hit.is_empty(), "analytic front hit succeeds on scaled+rotated panel"):
		return false
	if not _assert_near(float(front_hit["distance"]), 1.0, 0.002, "analytic world distance ignores parent 0.5 scale"):
		return false
	if not _assert_near((front_hit["viewport_pos"] as Vector2).x, 200.0, 0.5, "center hit maps to viewport center x"):
		return false

	# Backface rejection from behind panel
	var back_hit := p_near.intersect_ray(Vector3(0.0, 1.5, -3.0), Vector3(0.0, 0.0, 1.0), 4.0, false)
	if not _assert_true(back_hit.is_empty(), "analytic ray rejects back-facing panel hit"):
		return false

	# Miss outside bounds
	var miss_hit := p_near.intersect_ray(Vector3(0.8, 1.5, 0.0), Vector3(0.0, 0.0, -1.0), 4.0, false)
	if not _assert_true(miss_hit.is_empty(), "analytic ray outside scaled bounds misses"):
		return false

	# Pointer picks closest of two overlapping panels immediately without physics ticks
	var ptr := UiPointerScript.new()
	scene_root.add_child(ptr)
	var frame := {
		"hmd_tracked": true,
		"hmd_pos": origin,
		"hmd_rot": Quaternion.IDENTITY,
		"left_controller": { "tracked": false },
		"right_controller": {
			"tracked": true,
			"aim_pos": origin,
			"aim_rot": Quaternion.IDENTITY,
			"grip_pos": origin,
			"grip_rot": Quaternion.IDENTITY,
			"trigger": 0.0,
			"grip": 0.0,
			"trigger_click": false,
			"stick": Vector2.ZERO,
		},
		"left_hand": { "tracked": false },
		"right_hand": { "tracked": false },
	}
	var ptr_res := ptr.update_from_tracking(frame, [p_far, p_near], 0.0)
	if not _assert_true(bool(ptr_res["pointing"]) and ptr_res["hit_panel"] == p_near, "pointer picks closest panel analytically on first frame"):
		return false

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true


func _test_click_deadzone_and_slider_drag() -> bool:
	var scene_root := Node3D.new()
	root.add_child(scene_root)
	await process_frame

	var panel := SpatialPanelScript.new()
	panel.configure(Vector2i(400, 200), Vector2(2.0, 1.0)) # 200 px per meter
	scene_root.add_child(panel)
	panel.global_position = Vector3(0.0, 0.0, -1.0)

	var ui := Control.new()
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(vbox)

	var btn := Button.new()
	btn.text = "JitterTest"
	btn.custom_minimum_size = Vector2(360, 80)
	vbox.add_child(btn)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = 50.0
	slider.custom_minimum_size = Vector2(360, 60)
	vbox.add_child(slider)

	panel.mount_control(ui)
	var clicks := [0]
	btn.pressed.connect(func() -> void: clicks[0] += 1)
	await process_frame
	await process_frame

	# 1. Button press with ~10px jitter (< 14px deadzone) must still click
	var btn_world := Vector3(0.0, 0.25, -1.0) # ~y=50px
	var jitter_world := Vector3(0.05, 0.25, -1.0) # +10px x jitter
	panel.dispatch_pointer(btn_world, true, true, false, 0.0, false)
	await process_frame
	panel.dispatch_pointer(jitter_world, true, false, false, 0.0, false)
	await process_frame
	panel.dispatch_pointer(jitter_world, false, false, true, 0.0, false)
	await process_frame
	if not _assert_true(clicks[0] == 1, "button press + 10px jitter still clicks button"):
		return false

	# 2. HSlider drag past 14px deadzone updates slider value
	var slider_mid := Vector3(0.0, -0.05, -1.0)
	var slider_right := Vector3(0.50, -0.05, -1.0) # +100px
	panel.dispatch_pointer(slider_mid, false, false, false, 0.0, false)
	await process_frame
	panel.dispatch_pointer(slider_mid, true, true, false, 0.0, false)
	await process_frame
	panel.dispatch_pointer(slider_right, true, false, false, 0.0, false)
	await process_frame
	panel.dispatch_pointer(slider_right, false, false, true, 0.0, false)
	await process_frame
	if not _assert_true(slider.value > 65.0, "HSlider drag past deadzone increases value (got=%f)" % slider.value):
		return false

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true


func _test_hand_sweep(step_m: float) -> bool:
	var pointer := UiPointerScript.new()
	var panel := SpatialPanelScript.new()
	root.add_child(pointer)
	root.add_child(panel)
	panel.configure(Vector2i(1000, 600), Vector2(1.0, 0.6))
	panel.position = Vector3.FORWARD
	var joints := {XRHandTracker.HAND_JOINT_THUMB_TIP: Vector3.ZERO}
	var hand := {"tracked": true, "aim_origin": Vector3.ZERO, "joints_world": joints}
	var frame := {"right_hand": hand}
	var previous_x := 0.0
	var min_step := INF
	var max_step := 0.0
	# Sweep at 1 m. A relaxed hand can change finger spacing
	# by several millimetres without intending to click.
	for i in range(90):
		var spacing := 0.0515 + 0.004 * sin(i * 0.5)
		joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = Vector3.UP * spacing
		hand["aim_forward"] = Vector3((i - 45) * step_m, 0.0, -1.0).normalized()
		pointer.update_from_tracking(frame, [panel], 1.0 / 72.0)
		var x := pointer._reticle_inst.position.x
		if i >= 16:
			min_step = minf(min_step, x - previous_x)
			max_step = maxf(max_step, x - previous_x)
		previous_x = x
	pointer.queue_free()
	panel.queue_free()
	await process_frame
	if not _assert_true(min_step > step_m * 0.5, "finger spacing noise must not freeze a moving ray"):
		return false
	return _assert_true(max_step < step_m * 1.5, "hand ray must not jump to catch up after a freeze")


func _test_hand_pinch_target() -> bool:
	var pointer := UiPointerScript.new()
	var panel := SpatialPanelScript.new()
	root.add_child(pointer)
	root.add_child(panel)
	panel.configure(Vector2i(1000, 600), Vector2(1.0, 0.6))
	panel.position = Vector3.FORWARD
	var ui := Control.new()
	var button := Button.new()
	button.position = Vector2(440, 282)
	button.size = Vector2(120, 36)
	ui.add_child(button)
	var clicks := [0]
	button.pressed.connect(func() -> void: clicks[0] += 1)
	panel.mount_control(ui)
	await process_frame
	await process_frame

	# At 1 m even a small downward rotation during closure misses a 36 px button.
	var hand := {"tracked": true, "aim_origin": Vector3.ZERO, "aim_forward": Vector3.FORWARD}
	var frame := {"right_hand": hand}
	var dt := 1.0 / 90.0
	var max_drift := 0.0
	for i in range(10):
		hand["ext_pinch_value"] = minf(1.0, i * 0.14)
		hand["aim_forward"] = Vector3(0.0, -0.012 * i, -1.0).normalized()
		pointer.update_from_tracking(frame, [panel], dt)
		max_drift = maxf(max_drift, absf(pointer._reticle_inst.position.y))
	await process_frame
	hand["ext_pinch_value"] = 0.0
	pointer.update_from_tracking(frame, [panel], dt)
	await process_frame
	print("Pinch test: drift=%.2f mm, clicks=%d" % [max_drift * 1000.0, clicks[0]])
	if not _assert_near(max_drift, 0.0, 0.004, "closing the pinch keeps the visible target"):
		return false
	if not _assert_true(clicks[0] == 1, "pinch releases on the button aimed at before closure"):
		return false

	# A quick drag starting within the first few frames must still work.
	hand["aim_forward"] = Vector3.FORWARD
	for i in range(30):
		pointer.update_from_tracking(frame, [panel], dt)
	hand["ext_pinch_value"] = 1.0
	pointer.update_from_tracking(frame, [panel], dt)
	hand["aim_origin"] = Vector3(0.12, 0.0, 0.0)
	for i in range(15):
		pointer.update_from_tracking(frame, [panel], dt)
	if not _assert_true(pointer._reticle_inst.position.x > 0.08, "intentional hand drag escapes pinch lock"):
		return false
	hand["ext_pinch_value"] = 0.0
	pointer.update_from_tracking(frame, [panel], dt)
	await process_frame
	if not _assert_true(clicks[0] == 1, "dragging off the button cancels the click"):
		return false

	# Switch hands. A slower pinch on a moving wrist panel must stay on the
	# same UI pixel even when the live ray would miss the panel on release.
	frame = {"left_hand": hand}
	hand["aim_origin"] = Vector3.ZERO
	hand["ext_aim_valid"] = true
	hand["ui_aim_forward"] = Vector3.RIGHT
	var joints := {
		XRHandTracker.HAND_JOINT_PALM: Vector3.BACK * 0.05,
		XRHandTracker.HAND_JOINT_THUMB_TIP: Vector3.ZERO,
		XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP: Vector3.UP * 0.065,
	}
	hand["joints_world"] = joints
	for i in range(36):
		var progress := float(i) / 35.0
		joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = Vector3.UP * lerpf(0.065, 0.012, progress)
		panel.position.x = 0.05 * progress
		hand["aim_forward"] = Vector3(0.0, -0.08 * progress, -1.0).normalized()
		pointer.update_from_tracking(frame, [panel], 1.0 / 72.0)
	await process_frame
	hand["aim_origin"] = Vector3.DOWN * 0.025
	for i in range(12):
		pointer.update_from_tracking(frame, [panel], 1.0 / 72.0)
	joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = Vector3.UP * 0.028
	hand["aim_forward"] = Vector3.DOWN
	pointer.update_from_tracking(frame, [panel], 1.0 / 72.0)
	joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = Vector3.UP * 0.055
	pointer.update_from_tracking(frame, [panel], 1.0 / 72.0)
	await process_frame
	if not _assert_true(clicks[0] == 2, "slow left-hand pinch follows the moving panel through release"):
		return false

	joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = Vector3.UP * 0.04
	hand["aim_forward"] = Vector3.FORWARD
	pointer.update_from_tracking(frame, [panel], dt)
	pointer.update_from_tracking({}, [panel], dt)
	hand["aim_origin"] = Vector3.RIGHT * 0.2
	joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = Vector3.UP * 0.01
	pointer.update_from_tracking(frame, [panel], dt)
	if not _assert_near(pointer._reticle_inst.position.x, 0.2, 0.001, "tracking loss discards the old pinch target"):
		return false
	pointer.queue_free()
	panel.queue_free()
	await process_frame
	return true


func _test_controller_and_hand_scrolling() -> bool:
	var scene_root := Node3D.new()
	root.add_child(scene_root)
	await process_frame

	var panel := SpatialPanelScript.new()
	panel.configure(Vector2i(400, 300), Vector2(1.0, 0.75)) # 400 px per meter
	scene_root.add_child(panel)
	panel.global_position = Vector3(0.0, 0.0, -1.0)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var btn_clicks := [0]
	for i in range(18):
		var b := Button.new()
		b.text = "Row %d" % i
		b.custom_minimum_size = Vector2(340, 48)
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		b.pressed.connect(func() -> void: btn_clicks[0] += 1)
		list.add_child(b)

	panel.mount_control(scroll)
	await process_frame
	await process_frame

	# 1. Controller stick scroll down (negative scroll_delta -> WHEEL_DOWN)
	var center_pt := Vector3(0.0, 0.0, -1.0)
	for _i in range(4):
		panel.dispatch_pointer(center_pt, false, false, false, -1.2, false)
		await process_frame
	var stick_scroll := scroll.scroll_vertical
	if not _assert_true(stick_scroll > 0, "controller stick scroll_delta scrolls ScrollContainer (got=%d)" % stick_scroll):
		return false

	# Reset scroll to 0
	scroll.scroll_vertical = 0
	await process_frame

	# 2. Bare-hand pinch-drag upward swipe -> scrolls ScrollContainer DOWN without clicking row button
	panel.dispatch_pointer(Vector3(0.0, -0.05, -1.0), true, true, false, 0.0, true)
	await process_frame
	panel.dispatch_pointer(Vector3(0.0, 0.08, -1.0), true, false, false, 0.0, true) # +52px upward swipe
	await process_frame
	panel.dispatch_pointer(Vector3(0.0, 0.16, -1.0), true, false, false, 0.0, true) # +32px more
	await process_frame
	panel.dispatch_pointer(Vector3(0.0, 0.16, -1.0), false, false, true, 0.0, true)
	await process_frame
	if not _assert_true(scroll.scroll_vertical > 0, "bare-hand vertical pinch-drag scrolls ScrollContainer (got=%d)" % scroll.scroll_vertical):
		return false
	if not _assert_true(btn_clicks[0] == 0, "bare-hand pinch-drag scroll cancels button click (clicks=%d)" % btn_clicks[0]):
		return false

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true


func _test_dual_hand_hover_switch_and_haptics() -> bool:
	var scene_root := Node3D.new()
	root.add_child(scene_root)
	await process_frame

	var panel := SpatialPanelScript.new()
	panel.configure(Vector2i(400, 200), Vector2(1.0, 0.5))
	scene_root.add_child(panel)
	panel.global_position = Vector3(0.0, 1.5, -1.2)

	var ptr := UiPointerScript.new()
	scene_root.add_child(ptr)

	var haptics: Array = []
	ptr.haptic_callback = func(side: String, amp: float, dur: float) -> void:
		haptics.append({ "side": side, "amp": amp, "dur": dur })

	# Both controllers tracked; pointer starts on right (aiming away), left aims directly at panel -> auto-switch to left!
	var away_rot := PoseSolverScript.look_at_neg_z(Vector3(0.2, 1.5, 0.0), Vector3(3.0, 1.5, 0.0))
	var panel_rot := PoseSolverScript.look_at_neg_z(Vector3(-0.2, 1.5, 0.0), panel.global_position)
	var frame := {
		"hmd_tracked": true,
		"hmd_pos": Vector3(0.0, 1.6, 0.0),
		"hmd_rot": Quaternion.IDENTITY,
		"left_controller": {
			"tracked": true,
			"aim_pos": Vector3(-0.2, 1.5, 0.0),
			"aim_rot": panel_rot,
			"grip_pos": Vector3(-0.2, 1.5, 0.0),
			"grip_rot": Quaternion.IDENTITY,
			"trigger": 0.0,
			"grip": 0.0,
			"trigger_click": false,
			"stick": Vector2.ZERO,
		},
		"right_controller": {
			"tracked": true,
			"aim_pos": Vector3(0.2, 1.5, 0.0),
			"aim_rot": away_rot,
			"grip_pos": Vector3(0.2, 1.5, 0.0),
			"grip_rot": Quaternion.IDENTITY,
			"trigger": 0.0,
			"grip": 0.0,
			"trigger_click": false,
			"stick": Vector2.ZERO,
		},
		"left_hand": { "tracked": false },
		"right_hand": { "tracked": false },
	}
	var hover_res := ptr.update_from_tracking(frame, [panel], 0.0)
	if not _assert_true(bool(hover_res["pointing"]) and hover_res["active_side"] == "left", "inactive left hand aiming at panel auto-switches active_side"):
		return false
	if not _assert_true(haptics.size() == 1 and haptics[0]["side"] == "left", "hover-enter fires controller haptic"):
		return false

	# Left presses trigger -> locked to left even if right now aims at panel
	frame["left_controller"]["trigger"] = 0.9
	frame["right_controller"]["aim_rot"] = PoseSolverScript.look_at_neg_z(Vector3(0.2, 1.5, 0.0), panel.global_position)
	var press_res := ptr.update_from_tracking(frame, [panel], 0.0)
	if not _assert_true(press_res["active_side"] == "left" and bool(press_res["pressed"]), "pressed left hand stays active"):
		return false
	if not _assert_true(haptics.size() == 2 and float(haptics[1]["amp"]) >= 0.25, "trigger press fires click haptic"):
		return false

	# Bare hand with hand_interaction_ext pinch (no skeleton tips) clicks cleanly WITHOUT controller haptics
	haptics.clear()
	var ext_btn := Button.new()
	ext_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mount_control(ext_btn)
	var ext_clicked := [false]
	ext_btn.pressed.connect(func() -> void: ext_clicked[0] = true)
	await process_frame

	var hand_dir := (panel.global_position - Vector3(0.15, 1.5, -0.1)).normalized()
	var ext_frame := {
		"hmd_tracked": true,
		"hmd_pos": Vector3(0.0, 1.6, 0.0),
		"hmd_rot": Quaternion.IDENTITY,
		"left_controller": { "tracked": false },
		"right_controller": { "tracked": false },
		"left_hand": { "tracked": false },
		"right_hand": {
			"tracked": true,
			"joints_world": {},
			"aim_origin": Vector3(0.15, 1.5, -0.1),
			"aim_forward": hand_dir,
			"ext_pinch_value": 0.9,
			"ext_pinch_pressed": true,
		},
	}
	var ext_press := ptr.update_from_tracking(ext_frame, [panel], 0.0)
	if not _assert_true(bool(ext_press["pointing"]) and bool(ext_press["pressed"]) and ext_press["input_mode"] == "hand", "hand_interaction_ext pinch engages hand press"):
		return false
	await process_frame
	ext_frame["right_hand"]["ext_pinch_value"] = 0.0
	ext_frame["right_hand"]["ext_pinch_pressed"] = false
	ptr.update_from_tracking(ext_frame, [panel], 0.0)
	await process_frame
	if not _assert_true(ext_clicked[0], "hand_interaction_ext pinch press+release clicks button"):
		return false
	if not _assert_true(haptics.is_empty(), "bare-hand input must not trigger controller haptics"):
		return false

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true


func _test_main_menu_grip_drag_and_right_button() -> bool:
	var scene_root := Node3D.new()
	root.add_child(scene_root)

	var rig := WatchRigScript.new()
	scene_root.add_child(rig)
	var ptr := UiPointerScript.new()
	scene_root.add_child(ptr)
	await process_frame

	var hmd_pos := Vector3(0.0, 1.6, 0.0)
	rig.set_in_room(false)
	rig.set_main_menu_visible(true)
	var frame := {
		"hmd_tracked": true,
		"hmd_pos": hmd_pos,
		"hmd_rot": Quaternion.IDENTITY,
		"floor_y": 0.0,
		"left_controller": { "tracked": false },
		"right_controller": {
			"tracked": true,
			"aim_pos": Vector3(0.2, 1.5, 0.0),
			"aim_rot": PoseSolverScript.look_at_neg_z(Vector3(0.2, 1.5, 0.0), Vector3(0.0, 1.55, -1.35)),
			"grip_pos": Vector3(0.2, 1.5, 0.0),
			"grip_rot": Quaternion.IDENTITY,
			"trigger": 0.0,
			"grip": 0.0,
			"trigger_click": false,
			"by_pressed": false,
			"menu_pressed": false,
			"stick": Vector2.ZERO,
		},
		"left_hand": { "tracked": false },
		"right_hand": { "tracked": false },
	}
	rig.update_from_tracking(frame, 1.0 / 90.0)
	var mm := rig.get_main_menu_panel()
	var initial_x := mm.global_position.x

	# Hold right grip > 0.75 while rotating right controller rightward -> MainMenuFloatingPanel follows!
	frame["right_controller"]["grip"] = 0.9
	frame["right_controller"]["aim_rot"] = PoseSolverScript.look_at_neg_z(Vector3(0.2, 1.5, 0.0), Vector3(0.0, 1.55, -1.35))
	ptr.update_from_tracking(frame, rig.get_interactive_panels(), 0.0) # snap ray & start grip drag
	frame["right_controller"]["aim_rot"] = PoseSolverScript.look_at_neg_z(Vector3(0.2, 1.5, 0.0), Vector3(0.9, 1.55, -1.10))
	var drag_res := ptr.update_from_tracking(frame, rig.get_interactive_panels(), 0.0) # dt=0 snaps smoothed ray immediately
	if not _assert_true(bool(drag_res.get("grip_dragging", false)), "grip > 0.75 starts grip_dragging on MainMenuFloatingPanel"):
		return false
	if not _assert_true(mm.global_position.x > initial_x + 0.1, "grip drag moves MainMenuFloatingPanel toward right ray"):
		return false
	var mm_front := (mm.global_basis.get_rotation_quaternion() * Vector3(0.0, 0.0, 1.0)).normalized()
	if not _assert_true(mm_front.dot((hmd_pos - mm.global_position).normalized()) > 0.95, "grip-dragged MainMenu still faces HMD"):
		return false

	# Right controller by_pressed in Lobby recenters MainMenu back in front of HMD
	frame["right_controller"]["grip"] = 0.0
	ptr.update_from_tracking(frame, rig.get_interactive_panels(), 0.016)
	frame["right_controller"]["by_pressed"] = true
	rig.update_from_tracking(frame, 1.0 / 90.0)
	if not _assert_near(mm.global_position.x, 0.0, 0.02, "right by_pressed in lobby recenters MainMenu"):
		return false

	# In room: right B (by_pressed) is reserved for Jump (must NOT close MainMenu), while right menu_pressed & left Y toggle MainMenu
	var close_events := [0]
	var open_events := [0]
	rig.close_main_menu_requested.connect(func() -> void: close_events[0] += 1)
	rig.open_main_menu_requested.connect(func(_tab: String) -> void: open_events[0] += 1)

	rig.set_in_room(true)
	frame["right_controller"]["by_pressed"] = false
	rig.update_from_tracking(frame, 1.0 / 90.0)
	frame["right_controller"]["by_pressed"] = true
	rig.update_from_tracking(frame, 1.0 / 90.0)
	if not _assert_true(mm.visible and close_events[0] == 0, "right by_pressed (B) in room does not close MainMenu (reserved for Jump)"):
		return false

	frame["right_controller"]["menu_pressed"] = true
	rig.update_from_tracking(frame, 1.0 / 90.0)
	if not _assert_true(not mm.visible and close_events[0] == 1, "right menu_pressed in room closes MainMenu"):
		return false

	frame["right_controller"]["menu_pressed"] = false
	rig.update_from_tracking(frame, 1.0 / 90.0)
	frame["right_controller"]["menu_pressed"] = true
	rig.update_from_tracking(frame, 1.0 / 90.0)
	if not _assert_true(mm.visible and open_events[0] == 1, "right menu_pressed in room reopens MainMenu"):
		return false

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true


func _test_window_handle() -> bool:
	var rig := WatchRigScript.new()
	root.add_child(rig)
	var pointer := UiPointerScript.new()
	rig.add_child(pointer)
	rig.set_main_menu_visible(true)
	var head := Vector3(0, 1.6, 0)
	rig.recenter_main_menu(head, Quaternion.IDENTITY)
	var menu := rig.get_main_menu_panel()
	var handle := menu.get_node("MainMenuHandle") as SpatialPanelScript
	var start := menu.global_position
	var origin := Vector3(0.2, 1.3, -0.2)
	var aim := origin.direction_to(handle.to_global(Vector3(0.12, 0, 0)))
	var hand := {"tracked": true, "aim_origin": origin, "aim_forward": aim, "ext_pinch_pressed": false}
	var frame := {"hmd_pos": head, "right_hand": hand}
	var dt := 1.0 / 90.0
	pointer.update_from_tracking(frame, rig.get_interactive_panels(), dt)
	hand.ext_pinch_pressed = true
	hand.aim_forward = (aim + Vector3.DOWN * 0.15).normalized()
	for i in 10:
		pointer.update_from_tracking(frame, rig.get_interactive_panels(), dt)
	if not _assert_vec3_near(menu.global_position, start, 0.001, "pinch deflection does not pull handle down or snap to center"):
		return false
	hand.aim_origin = origin + Vector3.RIGHT * 0.3
	for i in 10:
		pointer.update_from_tracking(frame, rig.get_interactive_panels(), dt)
	var dropped := menu.global_position
	if not _assert_true(dropped.x > 0.2, "pinch moves window even after aiming outside handle"):
		return false
	hand.ext_pinch_pressed = false
	hand.aim_forward = aim
	pointer.update_from_tracking(frame, rig.get_interactive_panels(), dt)
	if not _assert_vec3_near(menu.global_position, dropped, 0.001, "release leaves the window in place"):
		return false

	hand.tracked = false
	var controller := {"tracked": true, "aim_pos": origin, "trigger": 1.0}
	frame.right_controller = controller
	controller.aim_rot = PoseSolverScript.look_at_neg_z(origin, handle.global_position)
	var result := pointer.update_from_tracking(frame, rig.get_interactive_panels(), 0.0)
	if not _assert_true(result.grip_dragging and result.hit_panel == menu, "trigger grabs the handle without a grip press"):
		return false
	rig.set_main_menu_visible(false)
	result = pointer.update_from_tracking(frame, rig.get_interactive_panels(), dt)
	if not _assert_true(not result.grip_dragging and not result.pointing, "hidden window cancels drag and handle hits"):
		return false
	rig.queue_free()
	await process_frame
	return true


func _test_ergonomic_hand_aim_helper() -> bool:
	var joints := {
		XRHandTracker.HAND_JOINT_WRIST: Transform3D(Basis.IDENTITY, Vector3(0.15, 1.32, -0.32)),
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL: Transform3D(Basis.IDENTITY, Vector3(0.15, 1.34, -0.39)),
		XRHandTracker.HAND_JOINT_THUMB_TIP: Transform3D(Basis.IDENTITY, Vector3(0.14, 1.38, -0.44)),
		XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP: Transform3D(Basis.IDENTITY, Vector3(0.16, 1.38, -0.44)),
	}
	var aim := OpenXrRigScript.compute_ergonomic_hand_aim_local(
		joints,
		Vector3(0.0, 1.6, 0.0),
		Quaternion.IDENTITY,
		false
	)
	if not _assert_vec3_near(aim["origin"], Vector3(0.15, 1.38, -0.44), 1e-4, "ergonomic aim origin uses thumb-index midpoint"):
		return false
	if not _assert_true(str(aim["aim_source"]) == "shoulder_palm_blend", "ergonomic aim blends shoulder and palm"):
		return false
	if not _assert_true((aim["forward"] as Vector3).z < -0.5 and is_equal_approx((aim["forward"] as Vector3).length(), 1.0), "ergonomic forward points forward & normalized"):
		return false
	var knuckle := Vector3(0.16, 1.35, -0.41)
	joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL] = knuckle
	var hmd := Vector3(0.0, 1.6, 0.0)
	var open := OpenXrRigScript.compute_ergonomic_hand_aim_local(joints, hmd, Quaternion.IDENTITY, false, true)
	joints[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = Vector3(0.15, 1.32, -0.44)
	var closed := OpenXrRigScript.compute_ergonomic_hand_aim_local(joints, hmd, Quaternion.IDENTITY, false, true)
	if not _assert_vec3_near(closed["origin"], knuckle, 1e-5, "UI ray starts at the knuckle"):
		return false
	if not _assert_vec3_near(closed["forward"], open["forward"], 1e-5, "index flexion cannot tilt the UI ray"):
		return false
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

	# 3. Left controller menu_pressed edge toggles expansion off
	var ctrl_frame := {
		"hmd_tracked": true,
		"hmd_pos": hmd_pos,
		"hmd_rot": Quaternion.IDENTITY,
		"floor_y": 0.0,
		"left_controller": { "tracked": true, "grip_pos": Vector3(-0.2, 1.25, -0.35), "grip_rot": Quaternion.IDENTITY, "by_pressed": false, "menu_pressed": true },
		"right_controller": { "tracked": false },
		"left_hand": { "tracked": false },
		"right_hand": { "tracked": false },
	}
	rig.update_from_tracking(ctrl_frame, 1.0 / 90.0)
	if not _assert_true(not rig.is_menu_expanded(), "left controller menu_pressed edge toggles deck closed"):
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

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true


func _test_y_button_and_real_main_menu_trigger_click() -> bool:
	var scene_root := Node3D.new()
	root.add_child(scene_root)

	var rig := WatchRigScript.new()
	scene_root.add_child(rig)
	var ptr := UiPointerScript.new()
	scene_root.add_child(ptr)

	var real_menu := MainMenuScript.new()
	rig.mount_main_menu(real_menu)
	await process_frame
	await process_frame

	if not _assert_true(real_menu.theme != null, "mounted MainMenu preserves/receives theme in SubViewport"):
		return false

	var mm_panel := rig.get_main_menu_panel()
	if not _assert_true(mm_panel.get_sub_viewport().render_target_update_mode == SubViewport.UPDATE_DISABLED, "hidden panel SubViewport uses UPDATE_DISABLED"):
		return false
	# Exercise the high-density texture with the real grip, ray and click path below.
	mm_panel.configure(mm_panel.get_pixel_size(), mm_panel.get_physical_size(), 1.5)
	var vp := mm_panel.get_sub_viewport()
	if not _assert_true(vp.size == Vector2i(1920, 1200) and vp.size_2d_override == Vector2i(1280, 800), "XR menu keeps logical layout at higher texture resolution"):
		return false
	if not _assert_near(vp.get_oversampling(), 1.5, 0.001, "XR fonts rasterize at the texture resolution"):
		return false

	var opened_tabs: Array[String] = []
	var closed_cnt := [0]
	rig.open_main_menu_requested.connect(func(tab: String) -> void: opened_tabs.append(tab))
	rig.close_main_menu_requested.connect(func() -> void: closed_cnt[0] += 1)

	# 1. In-room left controller Y button (by_pressed) opens Lobby MainMenu ("worlds") and collapses deck
	var hmd_pos := Vector3(0.0, 1.6, 0.0)
	rig.set_in_room(true)
	rig.set_menu_expanded(true)
	rig.set_main_menu_visible(false)
	var frame := {
		"hmd_tracked": true,
		"hmd_pos": hmd_pos,
		"hmd_rot": Quaternion.IDENTITY,
		"floor_y": 0.0,
		"left_controller": {
			"tracked": true,
			"aim_pos": Vector3(-0.2, 1.4, -0.2),
			"aim_rot": Quaternion.IDENTITY,
			"grip_pos": Vector3(-0.2, 1.35, -0.2),
			"grip_rot": Quaternion.IDENTITY,
			"trigger": 0.0,
			"grip": 0.0,
			"trigger_click": false,
			"by_pressed": true,
			"menu_pressed": false,
			"stick": Vector2.ZERO,
		},
		"right_controller": { "tracked": false },
		"left_hand": { "tracked": false },
		"right_hand": { "tracked": false },
	}
	rig.update_from_tracking(frame, 1.0 / 90.0)
	if not _assert_true(rig.is_main_menu_visible() and mm_panel.visible, "in-room left Y button opens Lobby MainMenu"):
		return false
	if not _assert_true(not rig.is_menu_expanded(), "opening Lobby MainMenu collapses Watch Deck"):
		return false
	if not _assert_true(opened_tabs.size() == 1 and opened_tabs[0] == "worlds", "Y button requests worlds tab"):
		return false
	if not _assert_true(mm_panel.get_sub_viewport().render_target_update_mode == SubViewport.UPDATE_ALWAYS, "visible panel SubViewport uses UPDATE_ALWAYS"):
		return false

	# Press Y again -> closes MainMenu
	frame["left_controller"]["by_pressed"] = false
	rig.update_from_tracking(frame, 1.0 / 90.0)
	frame["left_controller"]["by_pressed"] = true
	rig.update_from_tracking(frame, 1.0 / 90.0)
	if not _assert_true(not rig.is_main_menu_visible() and closed_cnt[0] == 1, "second Y button closes MainMenu in-room"):
		return false

	# Open again and test trigger confirm click on real MainMenu "设置" tab with hysteresis (0.60 engage, 0.40 hold, 0.30 release)
	frame["left_controller"]["by_pressed"] = false
	rig.update_from_tracking(frame, 1.0 / 90.0)
	frame["left_controller"]["by_pressed"] = true
	rig.update_from_tracking(frame, 1.0 / 90.0)
	await process_frame
	await process_frame

	var settings_btn: Button = real_menu._tab_buttons["settings"]
	var btn_vp := settings_btn.get_global_rect().get_center()
	var vp_sz := Vector2(mm_panel.get_pixel_size())
	var ph_sz := mm_panel.get_physical_size()
	var target_world := mm_panel.global_transform * Vector3(((btn_vp.x / vp_sz.x) - 0.5) * ph_sz.x, (0.5 - (btn_vp.y / vp_sz.y)) * ph_sz.y, 0.0)

	var aim_origin := Vector3(0.2, 1.45, -0.1)
	var click_frame := {
		"hmd_tracked": true,
		"hmd_pos": hmd_pos,
		"hmd_rot": Quaternion.IDENTITY,
		"floor_y": 0.0,
		"left_controller": { "tracked": false },
		"right_controller": {
			"tracked": true,
			"aim_pos": aim_origin,
			"aim_rot": PoseSolverScript.look_at_neg_z(aim_origin, target_world),
			"grip_pos": aim_origin,
			"grip_rot": Quaternion.IDENTITY,
			"trigger": 0.0,
			"grip": 0.0,
			"trigger_click": false,
			"by_pressed": false,
			"menu_pressed": false,
			"stick": Vector2.ZERO,
		},
		"left_hand": { "tracked": false },
		"right_hand": { "tracked": false },
	}
	var res_hover := ptr.update_from_tracking(click_frame, rig.get_interactive_panels(), 0.0)
	if not _assert_true(bool(res_hover["pointing"]) and not bool(res_hover["pressed"]), "right controller hovers real MainMenu button"):
		return false
	await process_frame

	# Engage at 0.60 analog trigger
	click_frame["right_controller"]["trigger"] = 0.60
	var res_press := ptr.update_from_tracking(click_frame, rig.get_interactive_panels(), 0.0)
	if not _assert_true(bool(res_press["pressed"]), "trigger 0.60 engages controller click"):
		return false
	await process_frame

	# Hold at 0.40 (> 0.35 release threshold)
	click_frame["right_controller"]["trigger"] = 0.40
	var res_hold := ptr.update_from_tracking(click_frame, rig.get_interactive_panels(), 0.0)
	if not _assert_true(bool(res_hold["pressed"]), "trigger 0.40 maintains click via hysteresis"):
		return false
	await process_frame

	# Release at 0.30 (< 0.35) -> clicks settings tab!
	click_frame["right_controller"]["trigger"] = 0.30
	var res_rel := ptr.update_from_tracking(click_frame, rig.get_interactive_panels(), 0.0)
	if not _assert_true(not bool(res_rel["pressed"]), "trigger 0.30 releases controller click"):
		return false
	await process_frame
	if not _assert_true(real_menu._current_tab == "settings", "controller trigger confirm switches real MainMenu tab to settings (got=%s)" % real_menu._current_tab):
		return false

	# In Lobby, Y button recenters MainMenu
	rig.set_in_room(false)
	rig.set_main_menu_visible(true)
	mm_panel.global_position = Vector3(2.0, 1.5, -1.35)
	frame["left_controller"]["by_pressed"] = false
	rig.update_from_tracking(frame, 1.0 / 90.0)
	frame["left_controller"]["by_pressed"] = true
	rig.update_from_tracking(frame, 1.0 / 90.0)
	if not _assert_near(mm_panel.global_position.x, 0.0, 0.02, "left Y button recenters MainMenu in lobby"):
		return false

	# Modal fields live in another Window. Clicking the separate keyboard
	# viewport must preserve the field selection and never edit a stale field.
	real_menu.select_tab("worlds")
	var worlds := real_menu._worlds_tab
	worlds._open_server_dialog({"host": "old"})
	await process_frame
	worlds._srv_host_edit.grab_focus()
	worlds._srv_host_edit.select_all()
	rig.update_from_tracking(frame, 0.016)
	var keyboard := rig.get_keyboard_panel()
	if not _assert_true(keyboard in rig.get_interactive_panels(), "dialog focus opens spatial keyboard"):
		return false
	await process_frame
	var handle := keyboard.get_node("KeyboardHandle") as SpatialPanelScript
	var initial_keyboard := keyboard.global_position
	var initial_menu := mm_panel.global_transform
	var palm := Vector3(0.2, 1.3, -0.2)
	var hand := {"tracked": true, "aim_origin": palm, "aim_forward": palm.direction_to(handle.global_position), "ext_pinch_pressed": true}
	var drag_frame := {"hmd_pos": hmd_pos, "right_hand": hand}
	var grab := ptr.update_from_tracking(drag_frame, rig.get_interactive_panels(), 0.016)
	if not _assert_true(grab.grip_dragging and grab.hit_panel == keyboard, "pinching the lower bar captures only the keyboard"):
		return false
	if not _assert_vec3_near(keyboard.global_position, initial_keyboard, 0.01, "keyboard does not jump up to the window height limit"):
		return false
	hand.aim_origin = palm + Vector3.RIGHT * 0.35
	for i in 12:
		rig.update_from_tracking(frame, 0.016)
		ptr.update_from_tracking(drag_frame, rig.get_interactive_panels(), 0.016)
	hand.ext_pinch_pressed = false
	ptr.update_from_tracking(drag_frame, rig.get_interactive_panels(), 0.016)
	var dropped := keyboard.global_position
	if not _assert_true(dropped.x > initial_keyboard.x + 0.3 and mm_panel.global_transform.is_equal_approx(initial_menu), "keyboard moves independently"):
		return false
	mm_panel.global_position.x -= 0.2
	rig.update_from_tracking(frame, 0.016)
	if not _assert_vec3_near(keyboard.global_position, dropped, 0.001, "moved keyboard stays put when window moves"):
		return false
	var key: Button = keyboard.get_mounted_control()._keys[0]
	var uv := key.get_global_rect().get_center() / Vector2(keyboard.get_pixel_size())
	var size := keyboard.get_physical_size()
	var point := keyboard.to_global(Vector3((uv.x - 0.5) * size.x, (0.5 - uv.y) * size.y, 0))
	keyboard.dispatch_pointer(point, true, true, false)
	keyboard.dispatch_pointer(point, false, false, true)
	if not _assert_true(worlds._srv_host_edit.text == "1", "space keyboard replaces selected dialog text"):
		return false
	worlds._srv_pwd_edit.grab_focus()
	rig.update_from_tracking(frame, 0.016)
	if not _assert_vec3_near(keyboard.global_position, dropped, 0.001, "switching fields preserves keyboard placement"):
		return false
	rig.recenter_main_menu(hmd_pos, Quaternion.IDENTITY)
	rig.update_from_tracking(frame, 0.016)
	if not _assert_vec3_near(keyboard.global_position, initial_keyboard, 0.001, "recentering restores keyboard below menu"):
		return false
	worlds._srv_dlg.hide()
	await process_frame
	rig.update_from_tracking(frame, 0.016)
	if not _assert_true(keyboard not in rig.get_interactive_panels() and handle not in rig.get_interactive_panels(), "closing dialog dismisses keyboard and handle"):
		return false

	var unmounted := rig.unmount_main_menu()
	if unmounted != null:
		unmounted.queue_free()

	scene_root.queue_free()
	await process_frame
	await process_frame
	return true
