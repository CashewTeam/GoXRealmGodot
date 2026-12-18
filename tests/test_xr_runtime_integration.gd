extends SceneTree

const OpenXrManagerScript = preload("res://src/xr/OpenXrManager.gd")
const OpenXrRigScript = preload("res://src/xr/OpenXrRig.gd")
const WorldControllerScript = preload("res://src/world/WorldController.gd")
const MainMenuScript = preload("res://src/ui/menu/MainMenu.gd")
const InWorldQuickPanelScript = preload("res://src/ui/hud/InWorldQuickPanel.gd")

var _failed: bool = false
var _ran: bool = false


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERT FAILED: " + msg)


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_test_action_map()
	_test_relaunch_args()
	_test_rig_math()
	_test_scene_integration()
	_test_xr_input_suppression_regression()
	if _failed:
		quit(1)
	else:
		print("ALL XrRuntimeIntegration TESTS PASSED (5/5 suites)")
		quit(0)
	return true


func _test_action_map() -> void:
	var am := load("res://openxr_action_map.tres") as OpenXRActionMap
	_assert(am != null, "openxr_action_map.tres should load as OpenXRActionMap")
	_assert(am.get_action_set_count() >= 1, "action_set count >= 1")
	var aset := am.find_action_set("default")
	_assert(aset != null, "default action set present")
	_assert(aset.get_action_count() == 10, "default action set has 10 actions")
	var haptic_act: OpenXRAction = null
	for act_var: Variant in aset.get_actions():
		if act_var is OpenXRAction and (act_var as OpenXRAction).resource_name == "haptic":
			haptic_act = act_var as OpenXRAction
			break
	_assert(haptic_act != null, "default action set has haptic action")
	_assert(haptic_act != null and int(haptic_act.action_type) == 4, "haptic action type == 4 (haptic output)")

	var physical_profiles := [
		"/interaction_profiles/valve/index_controller",
		"/interaction_profiles/htc/vive_controller",
		"/interaction_profiles/oculus/touch_controller",
		"/interaction_profiles/bytedance/pico4_controller",
		"/interaction_profiles/khr/simple_controller",
	]
	for p in physical_profiles:
		var ip := am.find_interaction_profile(p)
		_assert(ip != null, "missing profile: " + p)
		_assert(ip.get_binding_count() >= 12, "profile has bindings: " + p)
		var has_l_haptic := false
		var has_r_haptic := false
		for bi in range(ip.get_binding_count()):
			var bp := ip.get_binding(bi)
			if bp != null and bp.action != null and bp.action.resource_name == "haptic":
				if bp.binding_path == "/user/hand/left/output/haptic":
					has_l_haptic = true
				elif bp.binding_path == "/user/hand/right/output/haptic":
					has_r_haptic = true
		_assert(has_l_haptic and has_r_haptic, "profile missing left/right haptic output bindings: " + p)

	var hand_ip := am.find_interaction_profile("/interaction_profiles/ext/hand_interaction_ext")
	_assert(hand_ip != null, "missing profile: /interaction_profiles/ext/hand_interaction_ext")
	_assert(hand_ip.get_binding_count() >= 10, "hand_interaction_ext has bindings")
	var hand_has_haptic := false
	for bi in range(hand_ip.get_binding_count()):
		var bp := hand_ip.get_binding(bi)
		if bp != null and bp.action != null and bp.action.resource_name == "haptic":
			hand_has_haptic = true
	_assert(not hand_has_haptic, "hand_interaction_ext must NOT bind haptic output")

	for pi in range(am.get_interaction_profile_count()):
		var ip_all := am.get_interaction_profile(pi)
		if ip_all == null:
			continue
		for bi in range(ip_all.get_binding_count()):
			var b_all := ip_all.get_binding(bi)
			if b_all != null:
				_assert(not b_all.binding_path.ends_with("/input/system/click"), "reserved /input/system/click must not be bound: " + ip_all.interaction_profile_path)


func _test_relaunch_args() -> void:
	var dev_args := OpenXrManagerScript.build_relaunch_args(
		true,
		[],
		PackedStringArray(["--config", "cfg.json", "--server=127.0.0.1:25545"]),
		PackedStringArray(["--password", "secret", "--room", "3", "--bot"]),
		false,
		"E:/github/VRMLanGodot"
	)
	_assert("--path" in dev_args, "non-standalone includes --path")
	_assert("E:/github/VRMLanGodot" in dev_args, "non-standalone includes project root")
	_assert("--xr-mode" in dev_args and "on" in dev_args, "enable_xr=true includes --xr-mode on")
	_assert("--xr" in dev_args and "--xr-relaunched" in dev_args, "includes --xr and --xr-relaunched")
	_assert("--config" in dev_args and "cfg.json" in dev_args, "forwards --config")
	_assert("--server=127.0.0.1:25545" in dev_args, "forwards --server=")
	_assert("--password" in dev_args and "secret" in dev_args, "forwards --password")
	_assert("--room" in dev_args and "3" in dev_args, "forwards --room")
	_assert("--bot" in dev_args, "forwards --bot")

	var prod_args := OpenXrManagerScript.build_relaunch_args(
		false,
		[],
		PackedStringArray(["--xr", "--xr-mode", "on", "--server", "10.0.0.2"]),
		PackedStringArray([]),
		true,
		"E:/github/VRMLanGodot"
	)
	_assert(not ("--path" in prod_args), "standalone omits --path")
	_assert("--xr-mode" in prod_args and "off" in prod_args, "enable_xr=false includes --xr-mode off")
	_assert(not ("--xr" in prod_args), "enable_xr=false omits --xr")
	_assert("--server" in prod_args and "10.0.0.2" in prod_args, "standalone forwards --server")

	_assert(OpenXrManagerScript.is_xr_mode_on_in_cmdline(PackedStringArray(["--xr-mode", "on"])), "detects --xr-mode on")
	_assert(OpenXrManagerScript.is_xr_mode_on_in_cmdline(PackedStringArray(["--xr-mode=on"])), "detects --xr-mode=on")
	_assert(not OpenXrManagerScript.is_xr_mode_on_in_cmdline(PackedStringArray(["--xr-mode", "off"])), "rejects --xr-mode off")
	_assert(OpenXrManagerScript.has_cli_xr_flag(PackedStringArray(["--openxr"])), "detects --openxr")


func _test_rig_math() -> void:
	var rig := OpenXrRigScript.new()
	rig.ensure_setup()
	_assert(rig.camera != null and rig.camera.cull_mask == 3, "XRCamera3D cull_mask=3")
	_assert(is_equal_approx(rig.camera.near, 0.03), "XRCamera3D near=0.03")
	_assert(rig.left_controller != null and rig.left_controller.pose == &"aim_pose", "left aim_pose")
	_assert(rig.left_grip_controller != null and rig.left_grip_controller.pose == &"grip_pose", "left grip_pose")
	_assert(rig.right_controller != null and rig.right_controller.pose == &"aim_pose", "right aim_pose")
	_assert(rig.right_grip_controller != null and rig.right_grip_controller.pose == &"grip_pose", "right grip_pose")

	rig.camera.position = Vector3(0.4, 1.6, -0.2)
	rig.sync_to_seat(Vector3(1.0, 0.0, 2.0), PI)
	var hmd_world := rig.get_hmd_world_pos()
	_assert(absf(hmd_world.x - 1.0) < 1e-4 and absf(hmd_world.z - 2.0) < 1e-4, "sync_to_seat centers HMD XZ on seat pos")

	rig.apply_snap_turn(PI / 4.0, Vector3(1.0, 0.0, 2.0))
	var hmd_after_turn := rig.get_hmd_world_pos()
	_assert(absf(hmd_after_turn.x - 1.0) < 1e-4 and absf(hmd_after_turn.z - 2.0) < 1e-4, "snap turn pivots around player XZ")

	var frame := rig.sample_tracking_frame()
	for k in ["hmd_tracked", "hmd_pos", "hmd_rot", "hmd_local_pos", "hmd_local_rot", "floor_y", "left_controller", "right_controller", "left_hand", "right_hand"]:
		_assert(frame.has(k), "frame missing key: " + k)

	_assert(rig.left_controller_visual != null and rig.right_controller_visual != null, "OpenXrRig attaches Quest 3 controller visuals")
	_assert(rig.left_controller_visual.is_using_official_model() and rig.right_controller_visual.is_using_official_model(), "controller visuals load official Meta Quest Touch Plus GLB models")
	for hand in [rig.left_controller_visual, rig.right_controller_visual]:
		_assert(hand._bone_rest.size() == 6, "controller GLB retains all six animated control bones")
	var l_sz := rig.left_controller_visual.get_visual_bounds_size()
	var r_sz := rig.right_controller_visual.get_visual_bounds_size()
	var l_max := maxf(l_sz.x, maxf(l_sz.y, l_sz.z))
	var r_max := maxf(r_sz.x, maxf(r_sz.y, r_sz.z))
	_assert(l_max >= 0.08 and l_max <= 0.20, "left Quest 3 model scaled to real meters (got=%.4f)" % l_max)
	_assert(r_max >= 0.08 and r_max <= 0.20, "right Quest 3 model scaled to real meters (got=%.4f)" % r_max)
	_assert(not rig.show_controller_visuals, "show_controller_visuals defaults to false (Main UI gated)")
	_assert(not rig.left_controller_visual.visible and not rig.right_controller_visual.visible, "controller visuals stay hidden while XR inactive")

	var pitched_dir := (OpenXrRigScript.apply_controller_aim_pitch_offset(Quaternion.IDENTITY) * Vector3(0.0, 0.0, -1.0)).normalized()
	_assert(pitched_dir.y < -0.25 and pitched_dir.z < -0.85, "apply_controller_aim_pitch_offset pitches -Z ray downward (y=%.3f)" % pitched_dir.y)

	rig.set_xr_active(true)
	rig.sync_controller_visuals(
		{ "tracked": true, "trigger": 0.9, "grip": 0.8, "stick": Vector2(0.5, -0.5), "ax_pressed": true, "by_pressed": false, "menu_pressed": false },
		{ "tracked": true, "trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO, "ax_pressed": false, "by_pressed": true, "menu_pressed": false }
	)
	_assert(not rig.left_controller_visual.visible and not rig.right_controller_visual.visible, "controller visuals stay hidden when Main UI is closed")

	rig.set_controller_visuals_visible(true)
	rig.sync_controller_visuals(
		{ "tracked": true, "trigger": 0.9, "grip": 0.8, "stick": Vector2(0.5, -0.5), "ax_pressed": true, "by_pressed": false, "menu_pressed": false },
		{ "tracked": true, "trigger": 0.0, "grip": 0.0, "stick": Vector2.ZERO, "ax_pressed": false, "by_pressed": true, "menu_pressed": false }
	)
	_assert(rig.left_controller_visual.visible and rig.right_controller_visual.visible, "sync_controller_visuals shows visuals when Main UI open and tracked")

	rig.set_controller_visuals_visible(false)
	_assert(not rig.left_controller_visual.visible and not rig.right_controller_visual.visible, "set_controller_visuals_visible(false) hides controller visuals immediately")

	rig.set_xr_active(false)
	_assert(not rig.left_controller_visual.visible and not rig.right_controller_visual.visible, "set_xr_active(false) hides controller visuals")

	rig.free()


func _test_scene_integration() -> void:
	var wc := WorldControllerScript.new()
	root.add_child(wc)
	_assert(wc.xr_manager != null, "WorldController mounts OpenXrManager")
	_assert(wc.xr_rig != null, "WorldController mounts OpenXrRig")
	_assert(wc.xr_locomotion_feedback != null, "WorldController mounts XrLocomotionFeedback3D")
	_assert(wc.xr_watch_ui != null, "WorldController mounts XrWatchUiRig")
	_assert(wc.xr_ui_pointer != null, "WorldController mounts XrUiPointer")
	_assert(not wc.xr_client_active, "default desktop boot keeps xr_client_active=false")
	_assert(wc.idle_camera != null and wc.idle_camera.current, "default desktop boot keeps idle_camera.current=true")
	_assert(wc.local_player != null and wc.local_player.avatar_root != null, "WorldController initializes local_player.avatar_root")
	_assert(not wc.local_player.avatar_root.visible, "lobby idle keeps local avatar_root hidden")
	wc._on_xr_passthrough_changed(true)
	_assert(root.transparent_bg and not wc.default_world_group.visible, "passthrough hides the virtual floor")
	wc.set_world_type(0)
	_assert(not wc.default_world_group.visible and not wc._default_colliders[0].disabled, "default world keeps physics in passthrough")
	for world_type in [1, 2]:
		wc.set_world_type(world_type)
		wc._on_xr_passthrough_changed(false)
		_assert(not root.transparent_bg and not wc.default_world_group.visible, "XR and USD never reveal the default floor")
	wc.set_world_type(0)
	_assert(wc.default_world_group.visible, "opaque default world restores the floor")

	# XR lobby mode (not in room) must still keep local avatar_root hidden
	wc.local_player.set_xr_active(true)
	wc.local_player.set_active(false)
	_assert(not wc.local_player.avatar_root.visible, "XR lobby (not in room) hides local avatar_root")

	# Entering room activates & reveals local avatar_root; room_left hides it again
	wc._on_session_connected({"playerId": 1, "seatIndex": 1, "players": []})
	_assert(wc.session_active and wc.local_player.avatar_root.visible, "joining room reveals local avatar_root")
	var app_state := root.get_node_or_null("AppState")
	if app_state != null:
		app_state.on_ws_room_left("test_leave")
	else:
		wc._on_session_disconnected("test_leave")
	_assert(not wc.session_active and not wc.local_player.avatar_root.visible, "leaving room resets session_active and hides local avatar_root")

	var qp := InWorldQuickPanelScript.new()
	wc.xr_watch_ui.mount_quick_panel(qp)
	qp._apply_responsive_layout()
	_assert(qp._deck_root.anchor_left == 0.0 and qp._deck_root.anchor_right == 1.0, "InWorldQuickPanel expands full-rect inside SubViewport")
	wc.xr_watch_ui.unmount_quick_panel()
	qp.free()

	var mm := MainMenuScript.new()
	mm.bind_world(wc)
	root.add_child(mm)
	var st := mm.get_settings_tab()
	_assert(st != null, "MainMenu exposes SettingsTab")
	st.select_section("openxr")
	st.refresh_xr_status()
	_assert(st._xr_toggle_btn != null and st._xr_locomotion_opt != null and st._xr_calibrate_btn != null, "SettingsTab has OpenXR UI controls")

	root.remove_child(mm)
	mm.free()
	root.remove_child(wc)
	wc.free()


func _test_xr_input_suppression_regression() -> void:
	var main_scene := load("res://src/ui/Main.tscn") as PackedScene
	_assert(main_scene != null, "Main.tscn loads")
	var main_node := main_scene.instantiate()
	main_node.disable_auto_boot = true
	root.add_child(main_node)

	var state := root.get_node_or_null("AppState")
	_assert(state != null, "AppState autoload present")
	var prev_connected: bool = bool(state.session_connected)
	state.session_connected = true

	var wc: Node = main_node.world_ctrl
	wc.xr_client_active = true
	wc.xr_watch_ui.mount_quick_panel(main_node._quick_panel)
	wc.xr_watch_ui.mount_main_menu(main_node._main_menu)
	main_node._main_menu.visible = false
	wc.xr_watch_ui.set_in_room(true)
	wc.xr_watch_ui.set_menu_expanded(false)
	wc.xr_watch_ui.set_main_menu_visible(false)

	_assert(main_node._quick_panel.visible, "_quick_panel stays visible inside WatchDeck SubViewport")
	_assert(not wc.xr_watch_ui.is_ui_blocking_locomotion(), "collapsed Watch Deck does not block locomotion")

	main_node._sync_input_suppression()
	_assert(not wc.local_player.user_input_suppressed, "XR in-room with collapsed Watch Deck must NOT suppress local_player input")

	var ev_e := InputEventKey.new()
	ev_e.keycode = KEY_E
	ev_e.pressed = true
	main_node._input(ev_e)
	_assert(main_node._quick_panel.visible, "KEY_E in XR must not hide _quick_panel inside SubViewport")

	var ev_esc := InputEventKey.new()
	ev_esc.keycode = KEY_ESCAPE
	ev_esc.pressed = true
	main_node._input(ev_esc)
	_assert(main_node._quick_panel.visible, "KEY_ESCAPE in XR must not hide _quick_panel inside SubViewport")

	var unmounted_qp: Variant = wc.xr_watch_ui.unmount_quick_panel()
	var unmounted_mm: Variant = wc.xr_watch_ui.unmount_main_menu()
	state.session_connected = prev_connected
	root.remove_child(main_node)
	main_node.free()
	if unmounted_qp != null and is_instance_valid(unmounted_qp):
		unmounted_qp.free()
	if unmounted_mm != null and is_instance_valid(unmounted_mm):
		unmounted_mm.free()
