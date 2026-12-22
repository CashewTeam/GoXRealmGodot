extends Node

const WorldController = preload("res://src/world/WorldController.gd")
const AppStateScript = preload("res://src/autoload/AppState.gd")
const UiTheme = preload("res://src/ui/UiTheme.gd")
const LoadingBanner = preload("res://src/ui/LoadingBanner.gd")
const SpatialPanel = preload("res://src/xr/XrSpatialUiPanel.gd")
const MainMenuScript = preload("res://src/ui/menu/MainMenu.gd")
const InWorldHudScript = preload("res://src/ui/hud/InWorldHud.gd")
const InWorldQuickPanelScript = preload("res://src/ui/hud/InWorldQuickPanel.gd")
const VideoSettings = preload("res://src/ui/VideoSettings.gd")
const OpenXrManagerScript = preload("res://src/xr/OpenXrManager.gd")
const BuiltInVrmRegistry = preload("res://src/avatar/BuiltInVrmRegistry.gd")
const BuiltInDemoWorldRegistry = preload("res://src/world/BuiltInDemoWorldRegistry.gd")
const CacheManager = preload("res://src/ui/CacheManager.gd")
const SpatialBrowserPanelScript = preload("res://src/browser/SpatialBrowserPanel.gd")

@onready var world_ctrl: WorldController = $WorldController

var _ui_root: Control = null
var _loading_banner := LoadingBanner.new()
var _xr_loading: SpatialPanel
var _load_error := ""
var _restoring_avatar := ""
var _closing := false
var _main_menu: MainMenuScript = null
var _in_world_hud: Control = null
var _quick_panel: InWorldQuickPanelScript = null
var _browser_panel: SpatialBrowserPanelScript = null
var _restore_browser_capture := false
var _last_screen_id: int = -1
var _last_ui_scale: float = 1.0
var _video_settings: Dictionary = VideoSettings.default_settings()
var _taa_progress: RefCounted
var _saved_windowed_rect: Rect2i = Rect2i()
var _launch_args: Dictionary = {}
var _auto_connect_attempted: bool = false
var _bot_low_power_applied: bool = false
var _is_quest := OS.has_feature("quest")
var disable_auto_boot: bool = false
var _suppress_mouse_capture_once: bool = false


func _ready() -> void:
	if not disable_auto_boot:
		get_tree().auto_accept_quit = false
		get_tree().quit_on_go_back = false
	_launch_args = _parse_launch_args()
	if bool(_launch_args.get("bot_mode", false)) and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_title("GoXRealm Bot (AI Agent)")
	_video_settings = VideoSettings.load_settings()
	if not _is_quest:
		_configure_desktop_window(true)
		_apply_video_settings(_video_settings, false)
	if not _is_quest and DisplayServer.get_name() != "headless":
		var win := get_window()
		if win != null and not win.size_changed.is_connected(_on_window_changed):
			win.size_changed.connect(_on_window_changed)
	_build_ui()
	_bind_signals()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.has_method("set_rpc_handler"):
		client.set_rpc_handler(_handle_bridge_rpc)

	if _is_quest:
		enter_xr_mode()
		if not _is_xr_client_active():
			return
	elif bool(_launch_args.get("xr_mode", false)) and DisplayServer.get_name() != "headless":
		if not bool(_launch_args.get("xr_mode_on", false)) and not bool(_launch_args.get("xr_relaunched", false)):
			if world_ctrl != null and world_ctrl.xr_manager != null:
				var pid := world_ctrl.xr_manager.relaunch_with_xr_mode(true)
				if pid >= 0:
					_request_quit()
					return
		else:
			call_deferred("enter_xr_mode")

	if not disable_auto_boot:
		call_deferred("_boot_sidecar")


func _show_taa_progress() -> void:
	if _taa_progress != null or DisplayServer.get_name() == "headless":
		return
	if RenderingServer.get_current_rendering_driver_name() != "metal" \
			or RenderingServer.get_current_rendering_method() != "forward_plus" \
			or not ClassDB.class_exists(&"GoxTaaProgress"):
		return
	# Metal can block Godot's drawing thread. The native indicator animates
	# independently until a frame using the new settings has been rendered.
	_taa_progress = ClassDB.instantiate(&"GoxTaaProgress")
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	_taa_progress = null


func _configure_desktop_window(is_initial: bool) -> void:
	if _is_quest or DisplayServer.get_name() == "headless":
		return
	var win := get_window()
	if win == null:
		return
	var screen_id := DisplayServer.window_get_current_screen()
	var os_name := OS.get_name()
	var s_scale := DisplayServer.screen_get_scale(screen_id)
	var s_dpi := DisplayServer.screen_get_dpi(screen_id)
	var usable := DisplayServer.screen_get_usable_rect(screen_id)
	var ui_scale := UiTheme.compute_hidpi_scale(os_name, s_scale, s_dpi)

	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, false)
	win.content_scale_factor = ui_scale
	DisplayServer.window_set_min_size(UiTheme.compute_min_window_size(Vector2i(960, 640), ui_scale, usable))

	if is_initial and ui_scale > 1.01 and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
		var target_rect := UiTheme.compute_initial_window_rect(Vector2i(1280, 800), ui_scale, usable)
		DisplayServer.window_set_size(target_rect.size)
		DisplayServer.window_set_position(target_rect.position)

	_last_screen_id = screen_id
	_last_ui_scale = ui_scale


func _on_window_changed() -> void:
	if DisplayServer.get_name() != "headless":
		var screen_id := DisplayServer.window_get_current_screen()
		if screen_id != _last_screen_id:
			_configure_desktop_window(false)
	VideoSettings.apply_rendering_to_viewport(get_viewport(), _video_settings)


func _apply_video_settings(settings: Dictionary, persist: bool = true) -> void:
	var previous_max_fps := int(_video_settings.get("max_fps", 0))
	_video_settings = VideoSettings.normalize_settings(settings)
	if OS.has_feature("macos") and _video_settings.aa_mode == "taa" and not get_viewport().use_taa:
		_show_taa_progress()
	if persist:
		VideoSettings.save_settings(_video_settings)
	if _is_quest:
		var xr := world_ctrl.xr_manager.xr_interface
		if previous_max_fps != _video_settings["max_fps"]:
			world_ctrl.xr_manager.set_quest_max_fps(_video_settings["max_fps"])
		var eye_size := Vector2i(xr.get_render_target_size())
		var scale := float(_video_settings["render_scale"])
		var region := VideoSettings.quest_render_region(eye_size, scale)
		# GLES draws into the same sub-rectangle that OpenXR submits for both eyes.
		OpenXRAPIExtension.new().set_render_region(region)
		var vp := get_viewport()
		var previous_msaa := vp.msaa_3d
		_reapply_rendering_settings()
		if vp.use_xr and previous_msaa != Viewport.MSAA_DISABLED and vp.msaa_3d == Viewport.MSAA_DISABLED:
			# Godot 4.7 GLES keeps the previous multisample framebuffer on
			# disable. Drop the scene buffers and restore both views before
			# the next draw without resizing the OpenXR swapchain.
			var rid := vp.get_viewport_rid()
			RenderingServer.viewport_set_size(rid, 0, 0, 0)
			RenderingServer.viewport_set_size(rid, eye_size.x, eye_size.y, xr.get_view_count())
		print("[Quest] Render scale ", roundi(scale * 100), "%, per eye ",
			eye_size if region == Rect2i() else region.size, ", AA ", _video_settings["aa_mode"])
		return
	_saved_windowed_rect = VideoSettings.apply_window_mode(get_window(), _video_settings, _saved_windowed_rect)
	if str(_video_settings["window_mode"]) == "windowed":
		_configure_desktop_window(false)
	VideoSettings.apply_rendering_to_viewport(get_viewport(), _video_settings)
	call_deferred("_reapply_rendering_settings")


func _reapply_rendering_settings() -> void:
	VideoSettings.apply_rendering_to_viewport(get_viewport(), _video_settings)
	if _main_menu != null:
		_main_menu.set_video_settings(_video_settings)
	if _in_world_hud != null and _in_world_hud.has_method("set_video_settings"):
		_in_world_hud.set_video_settings(_video_settings)


func _exit_tree() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.has_method("stop_sidecar"):
		client.stop_sidecar()


func _request_quit() -> void:
	if _closing:
		return
	_closing = true
	await world_ctrl.model_loads.shutdown()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if is_node_ready():
			_request_quit()
	elif what == Window.NOTIFICATION_WM_DPI_CHANGE or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_configure_desktop_window(false)


func _build_ui() -> void:
	var ui_layer := CanvasLayer.new()
	ui_layer.name = "DesktopUILayer"
	add_child(ui_layer)

	_ui_root = Control.new()
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.theme = UiTheme.build_dark_theme()
	ui_layer.add_child(_ui_root)
	_ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_in_world_hud = InWorldHudScript.new()
	_in_world_hud.visible = false
	_in_world_hud.bind_world(world_ctrl)
	_in_world_hud.set_video_settings(_video_settings)
	_in_world_hud.input_blocking_changed.connect(_sync_input_suppression)
	_in_world_hud.toggle_menu_requested.connect(_toggle_in_world_menu)
	_in_world_hud.toggle_quick_panel_requested.connect(_toggle_quick_panel)
	_in_world_hud.chat_compose_closed.connect(func() -> void:
		_sync_input_suppression()
		if (_main_menu == null or not _main_menu.is_menu_open()) and (_quick_panel == null or not _quick_panel.is_panel_open()):
			_capture_world_mouse_if_ready()
			call_deferred("_capture_world_mouse_if_ready")
	)
	_in_world_hud.open_dm_requested.connect(func(peer_uuid: String, peer_name: String, server_id: String) -> void:
		if _main_menu != null:
			_main_menu.open_dm(peer_uuid, peer_name, server_id)
	)
	_ui_root.add_child(_in_world_hud)
	_in_world_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_quick_panel = InWorldQuickPanelScript.new()
	_quick_panel.visible = false
	_quick_panel.visibility_toggled.connect(func(open: bool) -> void:
		if _in_world_hud != null and _in_world_hud.has_method("set_quick_panel_open"):
			_in_world_hud.set_quick_panel_open(open)
		_sync_input_suppression()
		if not open and (_main_menu == null or not _main_menu.is_menu_open()):
			_capture_world_mouse_if_ready()
			call_deferred("_capture_world_mouse_if_ready")
	)
	_quick_panel.open_main_menu_requested.connect(func(tab_id: String) -> void:
		if _main_menu != null:
			_main_menu.open_menu(tab_id)
	)
	_quick_panel.open_dm_requested.connect(func(peer_uuid: String, peer_name: String, server_id: String) -> void:
		if _main_menu != null:
			await _main_menu.open_dm(peer_uuid, peer_name, server_id)
	)
	_quick_panel.toggle_browser_requested.connect(_toggle_browser_panel)
	_ui_root.add_child(_quick_panel)
	_quick_panel.bind_world(world_ctrl)
	_quick_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_browser_panel = SpatialBrowserPanelScript.new()
	_browser_panel.name = "SpatialBrowserPanel"
	add_child(_browser_panel)
	_browser_panel.set_recenter_pose_provider(_get_browser_anchor_pose)
	_browser_panel.open_state_changed.connect(func(is_open: bool) -> void:
		if _quick_panel != null and _quick_panel.has_method("set_browser_open"):
			_quick_panel.set_browser_open(is_open)
		_sync_input_suppression()
		if not is_open and not _is_xr_client_active():
			_capture_world_mouse_if_ready()
			call_deferred("_capture_world_mouse_if_ready")
	)
	_browser_panel.desktop_input_blocking_changed.connect(func(_b: bool) -> void:
		_sync_input_suppression()
	)
	_browser_panel.desktop_fullscreen_changed.connect(func(enabled: bool) -> void:
		if enabled:
			_restore_browser_capture = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			_release_desktop_mouse_for_browser()
		elif _restore_browser_capture:
			_restore_browser_capture = false
			_capture_world_mouse_if_ready()
	)
	_browser_panel.crosshair_hover_changed.connect(func(target: String) -> void:
		if _in_world_hud != null and _in_world_hud.has_method("set_browser_crosshair_target"):
			_in_world_hud.set_browser_crosshair_target(target)
	)

	_main_menu = MainMenuScript.new()
	_main_menu.bind_world(world_ctrl)
	_main_menu.set_video_settings(_video_settings)
	_main_menu.local_vrm_selected.connect(_on_local_vrm_selected)
	_main_menu.video_settings_changed.connect(func(s: Dictionary) -> void:
		_apply_video_settings(s, true)
	)
	_main_menu.xr_toggle_requested.connect(func() -> void:
		if world_ctrl != null and world_ctrl.xr_client_active:
			exit_xr_mode()
		else:
			enter_xr_mode()
	)
	_main_menu.xr_locomotion_mode_selected.connect(func(mode: int) -> void:
		if world_ctrl != null and world_ctrl.local_player != null:
			world_ctrl.local_player.set_xr_locomotion_mode(mode)
	)
	_main_menu.xr_calibrate_height_requested.connect(func() -> void:
		if world_ctrl != null and world_ctrl.local_player != null:
			world_ctrl.local_player.calibrate_xr_height()
	)
	_main_menu.xr_passthrough_toggled.connect(func(enabled: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_manager != null:
			world_ctrl.xr_manager.set_passthrough(enabled)
	)
	_main_menu.menu_visibility_changed.connect(func(open: bool) -> void:
		if open and _quick_panel != null and _quick_panel.is_panel_open() and not _is_xr_client_active():
			_quick_panel.close_panel()
		if _in_world_hud != null and _in_world_hud.has_method("set_menu_open"):
			_in_world_hud.set_menu_open(open)
		if _is_xr_client_active() and world_ctrl != null and world_ctrl.xr_watch_ui != null:
			world_ctrl.xr_watch_ui.set_main_menu_visible(open)
		_sync_input_suppression()
		if not open and not _is_xr_client_active():
			_capture_world_mouse_if_ready()
			call_deferred("_capture_world_mouse_if_ready")
	)
	_ui_root.add_child(_main_menu)
	_main_menu.bind_world(world_ctrl)
	_main_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mount_desktop_banner()


func _mount_desktop_banner() -> void:
	_ui_root.add_child(_loading_banner)
	_loading_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_loading_banner.offset_left = -236
	_loading_banner.offset_right = 236
	_loading_banner.offset_top = 16
	_loading_banner.offset_bottom = 80


func _show_load_error(message: String) -> void:
	_load_error = message
	_refresh_loading()
	await get_tree().create_timer(4.0).timeout
	if _load_error == message:
		_load_error = ""
		_refresh_loading()


func _refresh_loading() -> void:
	if not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	var players := world_ctrl.room_players_progress()
	var text := world_ctrl.model_loads.message
	var value := float(world_ctrl.model_loads.percent)
	var failed := false
	if client != null and client.joining_room:
		text = "进入世界 · 正在连接服务器"
		value = -1.0
	elif state != null and state.session_connected and state.usd_world_phase not in ["", "ready"]:
		text = state.usd_world_status_text
		value = state.usd_world_progress
		failed = state.usd_world_phase in ["error", "unsupported"]
	elif not players.is_empty():
		text = players.text
		value = players.percent
	elif (
		state != null and state.session_connected and state.room_world_type == 1
		and state.world_subscribed and state.xr_mesh_expected_count > state.xr_mesh_chunk_count
	):
		text = "同步空间网格 · %d / %d" % [state.xr_mesh_chunk_count, state.xr_mesh_expected_count]
		value = 100.0 * state.xr_mesh_chunk_count / state.xr_mesh_expected_count
	elif text.is_empty() and client != null and client.avatar_fetches > 0:
		text = "正在读取角色数据"
		value = -1.0
	elif text.is_empty() and not _load_error.is_empty():
		text = _load_error
		failed = true
	_loading_banner.display(text, value, failed)
	if _xr_loading != null:
		_xr_loading.visible = _is_xr_client_active() and _loading_banner.visible


func _input(event: InputEvent) -> void:
	if _is_xr_client_active():
		return
	var state := get_node_or_null("/root/AppState")
	if state == null or not bool(state.session_connected):
		return
	if _browser_panel != null and _browser_panel.is_desktop_input_blocking() and event is InputEventKey:
		var bk := event as InputEventKey
		if bk.pressed and not bk.echo and bk.keycode == KEY_ESCAPE:
			_browser_panel.release_url_focus()
			get_viewport().set_input_as_handled()
			return

	if _quick_panel != null and _quick_panel.is_panel_open() and event is InputEventKey:
		var qk := event as InputEventKey
		if qk.pressed and not qk.echo:
			if qk.keycode == KEY_ESCAPE:
				if _quick_panel.has_open_modal():
					return
				var qf := get_viewport().gui_get_focus_owner()
				if qf is LineEdit or qf is TextEdit:
					qf.release_focus()
					get_viewport().set_input_as_handled()
					return
				_quick_panel.close_panel()
				get_viewport().set_input_as_handled()
				return
			elif qk.keycode == KEY_E:
				if _quick_panel.has_open_modal():
					return
				var qf2 := get_viewport().gui_get_focus_owner()
				if qf2 is LineEdit or qf2 is TextEdit:
					return
				_quick_panel.close_panel()
				get_viewport().set_input_as_handled()
				return

	if _main_menu == null or not _main_menu.is_menu_open():
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			if _main_menu.has_open_modal():
				return
			var f := get_viewport().gui_get_focus_owner()
			if f is LineEdit or f is TextEdit:
				f.release_focus()
				get_viewport().set_input_as_handled()
				return
			_main_menu.close_menu()
			get_viewport().set_input_as_handled()


func _toggle_in_world_menu() -> void:
	if _main_menu == null:
		return
	if _main_menu.is_menu_open():
		_main_menu.close_menu()
	else:
		_main_menu.open_menu("")


func _toggle_quick_panel() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null or not bool(state.session_connected):
		return
	if _quick_panel == null or (_main_menu != null and _main_menu.is_menu_open()):
		return
	_quick_panel.toggle_panel()


func _get_browser_anchor_pose() -> Dictionary:
	if _is_xr_client_active() and world_ctrl != null and world_ctrl.xr_rig != null:
		return {
			"pos": world_ctrl.xr_rig.get_hmd_world_pos(),
			"rot": world_ctrl.xr_rig.get_hmd_world_rot(),
		}
	if world_ctrl != null and world_ctrl.local_player != null:
		var lp := world_ctrl.local_player
		var eye_pos := lp.global_position + Vector3(0.0, lp.get_eye_height(), 0.0)
		var look_rot := Quaternion(Vector3.UP, lp.cam_yaw)
		if lp.camera != null and lp.camera.is_inside_tree():
			look_rot = lp.camera.global_basis.get_rotation_quaternion()
		return {
			"pos": eye_pos,
			"rot": look_rot,
		}
	return {"pos": Vector3(0.0, 1.55, 0.0), "rot": Quaternion.IDENTITY}


func _sync_cinema_browser(_event: Dictionary = {}) -> void:
	if not is_inside_tree() or _browser_panel == null or bool(_launch_args.get("bot_mode", false)):
		return
	var state := get_node_or_null("/root/AppState") as AppStateScript
	if state == null or not state.session_connected or state.room_world_type != AppStateScript.WORLD_TYPE_USD or state.usd_world_phase != "ready":
		_browser_panel.set_cinema_screen(null)
		return
	var scene := world_ctrl.usd_world_scene
	if scene == null or not scene.has_world_geometry() or scene.loaded_hash != state.room_world_glb_hash.strip_edges().to_lower():
		_browser_panel.set_cinema_screen(null)
		return
	var asset_name := state.room_world_asset_name.strip_edges().replace("\\", "/").get_file().get_basename()
	var cinema: bool = (
		state.room_world_id.strip_edges().to_lower() == AppStateScript.BUILT_IN_CINEMA_WORLD_ID
		or asset_name.to_lower() == "privatecinema"
		or BuiltInDemoWorldRegistry.find_spec_by_glb_blob_hash(scene.loaded_hash).get("id") == BuiltInDemoWorldRegistry.PRIVATE_CINEMA_ID
	)
	var screen: MeshInstance3D = null
	if cinema:
		screen = scene.find_child("CinemaScreen_Surface", true, false) as MeshInstance3D
	_browser_panel.set_cinema_screen(screen, state.room_id)


func _toggle_browser_panel() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null or not bool(state.session_connected):
		return
	if _browser_panel == null:
		return
	var pose := _get_browser_anchor_pose()
	var anchor_pos: Vector3 = pose["pos"]
	var anchor_rot: Quaternion = pose["rot"]
	var is_xr := _is_xr_client_active()
	if is_xr:
		if not _browser_panel.is_browser_open() and world_ctrl != null and world_ctrl.xr_watch_ui != null:
			world_ctrl.xr_watch_ui.set_menu_expanded(false)
		_browser_panel.toggle_browser(anchor_pos, anchor_rot)
	else:
		var will_open := not _browser_panel.is_browser_open()
		if will_open:
			_suppress_mouse_capture_once = true
			if _quick_panel != null and _quick_panel.is_panel_open():
				_quick_panel.close_panel()
			_browser_panel.open_browser(anchor_pos, anchor_rot, true)
			# Release mouse capture on open so the user can immediately click/drag the 3D browser.
			if world_ctrl != null and world_ctrl.local_player != null:
				world_ctrl.local_player.release_mouse()
			call_deferred("_release_desktop_mouse_for_browser")
		else:
			_browser_panel.close_browser()


func _release_desktop_mouse_for_browser() -> void:
	_suppress_mouse_capture_once = false
	if _browser_panel != null and _browser_panel.is_desktop_open() and world_ctrl != null and world_ctrl.local_player != null:
		world_ctrl.local_player.release_mouse()


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	world_ctrl.loading_changed.connect(_refresh_loading)
	world_ctrl.loading_failed.connect(_show_load_error)
	if state != null:
		state.usd_world_status_changed.connect(_refresh_loading)
		# Let the world controller finish attaching or rotating the scene first.
		state.usd_world_status_changed.connect(_sync_cinema_browser, CONNECT_DEFERRED)
		state.room_switched.connect(_sync_cinema_browser, CONNECT_DEFERRED)
		state.room_world_updated.connect(_sync_cinema_browser, CONNECT_DEFERRED)
		state.xr_world_stats_updated.connect(_refresh_loading)
		state.connected.connect(_on_state_connected)
		state.room_left.connect(_on_state_room_left)
		state.disconnected.connect(_on_state_disconnected)
		state.bot_status_updated.connect(_on_bot_status_updated)
	if client != null:
		client.joining_changed.connect(_refresh_loading)
		client.avatar_fetch_changed.connect(_refresh_loading)
		client.transport_error.connect(func(msg: String) -> void:
			if _main_menu != null:
				_main_menu.set_sidecar_status("Bridge error: " + msg, false)
		)


static func _parse_launch_args() -> Dictionary:
	var out := {
		"bot_mode": false,
		"xr_mode": false,
		"xr_relaunched": false,
		"xr_mode_on": OpenXrManagerScript.is_xr_mode_on_in_cmdline(),
		"config_path": "",
		"bot_config_path": "",
		"api_addr": "",
		"server_addr": "",
		"password": "",
		"room_id": 0,
	}
	var all_args: Array[String] = []
	for a in OS.get_cmdline_args():
		all_args.append(str(a))
	for a in OS.get_cmdline_user_args():
		all_args.append(str(a))

	var i := 0
	while i < all_args.size():
		var tok := all_args[i]
		var next_val := all_args[i + 1] if (i + 1 < all_args.size()) else ""
		if tok == "--bot" or tok == "-bot" or tok == "--bot=true" or tok == "-bot=true":
			out["bot_mode"] = true
		elif tok == "--xr" or tok == "-xr" or tok == "--openxr" or tok == "-openxr" or tok == "--xr=true" or tok == "--openxr=true":
			out["xr_mode"] = true
		elif tok == "--xr-relaunched":
			out["xr_relaunched"] = true
		elif tok.begins_with("--config=") or tok.begins_with("-config="):
			out["config_path"] = tok.split("=", true, 1)[1]
		elif (tok == "--config" or tok == "-config") and not next_val.is_empty():
			out["config_path"] = next_val
			i += 1
		elif tok.begins_with("--bot-config=") or tok.begins_with("-bot-config="):
			out["bot_config_path"] = tok.split("=", true, 1)[1]
		elif (tok == "--bot-config" or tok == "-bot-config") and not next_val.is_empty():
			out["bot_config_path"] = next_val
			i += 1
		elif tok.begins_with("--api-addr=") or tok.begins_with("-api-addr="):
			out["api_addr"] = tok.split("=", true, 1)[1]
		elif (tok == "--api-addr" or tok == "-api-addr") and not next_val.is_empty():
			out["api_addr"] = next_val
			i += 1
		elif tok.begins_with("--server=") or tok.begins_with("-server="):
			out["server_addr"] = tok.split("=", true, 1)[1]
		elif (tok == "--server" or tok == "-server") and not next_val.is_empty():
			out["server_addr"] = next_val
			i += 1
		elif tok.begins_with("--password=") or tok.begins_with("-password="):
			out["password"] = tok.split("=", true, 1)[1]
		elif (tok == "--password" or tok == "-password") and not next_val.is_empty():
			out["password"] = next_val
			i += 1
		elif tok.begins_with("--room=") or tok.begins_with("-room="):
			out["room_id"] = int(tok.split("=", true, 1)[1])
		elif (tok == "--room" or tok == "-room") and not next_val.is_empty():
			out["room_id"] = int(next_val)
			i += 1
		i += 1
	return out


static func _prepare_builtin_assets(report: Callable) -> Dictionary:
	var paths := {}
	for spec in BuiltInVrmRegistry.BUILTIN_VRMS:
		report.call("准备内置角色", 10 + paths.size() * 15)
		paths[spec.sha256] = BuiltInVrmRegistry.extract_builtin_file(spec)
	report.call("准备内置世界", 45)
	var demos := BuiltInDemoWorldRegistry.ensure_all_prepared_for_server()
	report.call("检查缓存", 95)
	CacheManager.enforce_limit()
	return {"paths": paths, "demos": demos}


func _boot_sidecar() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var opts: Dictionary = {}
	if bool(_launch_args.get("bot_mode", false)):
		opts["edition"] = "bot"
		opts["start_in_bot_mode"] = true
		opts["config_path"] = str(_launch_args.get("config_path", "")) if not str(_launch_args.get("config_path", "")).is_empty() else ProjectSettings.globalize_path("user://bot_client_config.json")
	elif not str(_launch_args.get("config_path", "")).is_empty():
		opts["config_path"] = str(_launch_args.get("config_path", ""))
	if not str(_launch_args.get("bot_config_path", "")).is_empty():
		opts["bot_config_path"] = str(_launch_args.get("bot_config_path", ""))
	if not str(_launch_args.get("api_addr", "")).is_empty():
		opts["api_addr"] = str(_launch_args.get("api_addr", ""))
	if not str(_launch_args.get("server_addr", "")).is_empty():
		opts["auto_server"] = str(_launch_args.get("server_addr", ""))
		opts["auto_password"] = str(_launch_args.get("password", ""))
		opts["auto_room"] = int(_launch_args.get("room_id", 0))

	# Desktop packages carry encrypted defaults in their bridge binary.
	if OS.has_feature("editor") and OS.has_feature("windows") and not opts.get("start_in_bot_mode", false):
		var public_path := ProjectSettings.globalize_path("res://quest/android/public_servers.debug.json")
		if FileAccess.file_exists(public_path):
			opts["public_servers_path"] = public_path

	# Resolve the first identity before the bridge starts background connections.
	if not opts.get("start_in_bot_mode", false) and DisplayServer.get_name() != "headless":
		var config_path := str(opts.get("config_path", "user://client_config.json"))
		if not FileAccess.file_exists(config_path):
			var nickname := await _main_menu.request_initial_name()
			if _closing:
				return
			if not nickname.is_empty():
				opts["initial_name"] = nickname

	var start_res: Dictionary = client.start_sidecar(opts)
	if not bool(start_res.get("ok", false)):
		var error := str(start_res.get("error", "unknown"))
		if _is_quest:
			push_error("Quest bridge startup failed: " + error)
			_main_menu.set_sidecar_status("联机服务启动失败：" + error, false)
		else:
			_main_menu.set_sidecar_status("Failed to start vrm-bridge: " + error, false)
		return

	if _is_quest:
		print("[Quest] In-process bridge ready")
		_main_menu.set_sidecar_status("联机服务已就绪", true)
	else:
		_main_menu.set_sidecar_status(
			"Sidecar ready (%s, PID %d)" % [str(start_res.get("addr", "")), int(start_res.get("pid", 0))],
			true
		)
	await _main_menu.refresh_all()
	# The Go bridge substitutes a safe name before any automatic connection.
	var state := get_node_or_null("/root/AppState")
	if state != null and opts.has("initial_name"):
		var profile: Dictionary = state.get_active_profile()
		if not profile.is_empty() and profile.get("name", "") != opts.initial_name:
			var message := "昵称不符合社区规范，请重新输入或使用默认昵称。"
			while not _closing:
				var replacement := await _main_menu.request_initial_name(message)
				if _closing or replacement.is_empty():
					break
				var result: Dictionary = await client.update_profile(str(profile.uuid), {"name": replacement})
				if bool(result.get("ok", false)):
					break
				message = str(result.get("error", "昵称保存失败，请重试。"))

	# Read all shared manifests once before the worker reconstructs large assets.
	BuiltInDemoWorldRegistry.load_all_manifests()
	var assets := await world_ctrl.model_loads.submit("builtin", "初始化", _prepare_builtin_assets)
	if assets.get("cancelled", false):
		return
	if not assets.has("paths"):
		_show_load_error("内置资源准备失败")
		return
	if state != null:
		await BuiltInVrmRegistry.ensure_registered(client, state, BuiltInVrmRegistry.DEFAULT_EXTRACT_DIR, assets.paths)
	var demo_worlds: Array = assets.get("demos", [])
	for demo_var in demo_worlds:
		if typeof(demo_var) != TYPE_DICTIONARY:
			continue
		var demo_world: Dictionary = demo_var
		if bool(demo_world.get("ok", false)):
			await client.register_embedded_demo_world(
				str(demo_world.get("name", "春季教室 (演示)")),
				str(demo_world.get("usdzPath", "")),
				str(demo_world.get("glbPath", "")),
				str(demo_world.get("coverPath", "")),
				0,
				int(demo_world.get("defaultLayoutType", 0)),
				str(demo_world.get("worldId", "")),
				str(demo_world.get("description", ""))
			)
	# Preload saved local VRM if active profile already has one
	if state != null:
		var prof: Dictionary = state.get_active_profile()
		_restore_local_avatar(prof)

		_apply_bot_runtime_options(state.bot_status)
		if not _auto_connect_attempted and not bool(state.session_connected):
			var ac_var: Variant = state.bot_status.get("autoConnect", null)
			if typeof(ac_var) == TYPE_DICTIONARY:
				var ac: Dictionary = ac_var
				var ac_addr := str(ac.get("serverAddr", "")).strip_edges()
				if not ac_addr.is_empty():
					_auto_connect_attempted = true
					var p_name := str(prof.get("name", "GoXRealm Bot"))
					var uuid := str(prof.get("uuid", ""))
					var ac_pwd := str(ac.get("password", ""))
					var ac_room := int(ac.get("roomId", -1)) if ac.has("roomId") else -1
					var ct := 0 if bool(state.bot_active) else (1 if state.is_xr_client_mode() else 2)
					await client.connect_to_server(ac_addr, p_name, ac_pwd, uuid, ac_room, ct)


func _restore_local_avatar(profile: Dictionary) -> void:
	var plain_hash := str(profile.get("avatarPlainHash", ""))
	if plain_hash.is_empty() or _restoring_avatar == plain_hash or world_ctrl.local_player.avatar_ctrl.has_vrm():
		return
	_restoring_avatar = plain_hash
	var client := get_node("/root/BridgeClient")
	var fetched: Dictionary = await client.fetch_local_plain_avatar(plain_hash)
	if _restoring_avatar != plain_hash:
		return
	if fetched.get("ok", false):
		await world_ctrl.load_local_vrm_bytes(fetched["body"], str(profile.get("avatarFileName", "avatar.vrm")))
	if _restoring_avatar == plain_hash:
		_restoring_avatar = ""


func _on_local_vrm_selected(bytes: PackedByteArray, file_name: String) -> void:
	if world_ctrl == null or bytes.is_empty():
		return
	_restoring_avatar = ""
	var state := get_node_or_null("/root/AppState")
	var player_id := int(state.local_player_id) if state != null and state.session_connected else 0
	var result := await world_ctrl.load_local_vrm_bytes(bytes, file_name)
	if not result.get("ok", false):
		return
	var client := get_node_or_null("/root/BridgeClient")
	if player_id > 0 and state.session_connected and state.local_player_id == player_id and client != null:
		await client.upload_avatar(bytes, file_name)


func _on_state_connected(_welcome: Dictionary) -> void:
	var is_xr := _is_xr_client_active()
	_main_menu.visible = false
	if _in_world_hud != null:
		_in_world_hud.visible = not is_xr
		if not is_xr:
			_in_world_hud.reset_for_session()
	if is_xr and world_ctrl != null and world_ctrl.xr_watch_ui != null:
		world_ctrl.xr_watch_ui.set_in_room(true)
		world_ctrl.xr_watch_ui.set_menu_expanded(false)
		world_ctrl.xr_watch_ui.set_main_menu_visible(false)
	_sync_input_suppression()
	if not is_xr:
		call_deferred("_capture_world_mouse_if_ready")

	# Restore/announce saved avatar to room automatically if profile has one and local controller doesn't yet
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client != null and state != null:
		var prof: Dictionary = state.get_active_profile()
		if not str(prof.get("avatarPlainHash", "")).is_empty() or not str(prof.get("avatarModelId", "")).is_empty():
			await client.restore_saved_avatar()
			if state.session_connected:
				_restore_local_avatar(state.get_active_profile())


func _on_state_room_left(reason: String) -> void:
	if not is_inside_tree():
		return
	var is_xr := _is_xr_client_active()
	if _browser_panel != null:
		_browser_panel.cleanup_on_room_leave()
	if _quick_panel != null and not is_xr:
		_quick_panel.close_panel()
	if _in_world_hud != null:
		_in_world_hud.visible = false
	_main_menu.open_menu("worlds")
	_main_menu.set_sidecar_status("已离开房间 (%s)" % reason, true)
	if is_xr and world_ctrl != null and world_ctrl.xr_watch_ui != null:
		world_ctrl.xr_watch_ui.set_in_room(false)
		world_ctrl.xr_watch_ui.set_menu_expanded(false)
		world_ctrl.xr_watch_ui.set_main_menu_visible(true)
	_sync_input_suppression()


func _on_state_disconnected(reason: String) -> void:
	if not is_inside_tree():
		return
	var is_xr := _is_xr_client_active()
	if _browser_panel != null:
		_browser_panel.cleanup_on_room_leave()
	if _quick_panel != null and not is_xr:
		_quick_panel.close_panel()
	if _in_world_hud != null:
		_in_world_hud.visible = false
	_main_menu.open_menu("worlds")
	_main_menu.set_sidecar_status("Disconnected (%s)" % reason, true)
	if is_xr and world_ctrl != null and world_ctrl.xr_watch_ui != null:
		world_ctrl.xr_watch_ui.set_in_room(false)
		world_ctrl.xr_watch_ui.set_menu_expanded(false)
		world_ctrl.xr_watch_ui.set_main_menu_visible(true)
	_sync_input_suppression()


func _capture_world_mouse_if_ready() -> void:
	if _is_xr_client_active() or _suppress_mouse_capture_once:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null or not bool(state.session_connected):
		return
	if _main_menu != null and _main_menu.is_menu_open():
		return
	if _quick_panel != null and _quick_panel.is_panel_open():
		return
	if _browser_panel != null and _browser_panel.is_desktop_input_blocking():
		return
	if _in_world_hud != null and _in_world_hud.is_input_blocking():
		return
	if world_ctrl == null or world_ctrl.local_player == null:
		return
	if not world_ctrl.local_player.input_enabled or world_ctrl.local_player.user_input_suppressed or world_ctrl.local_player.bot_control_active:
		return
	world_ctrl.local_player.capture_mouse()


func _sync_input_suppression(_blocked: bool = false) -> void:
	if world_ctrl == null or world_ctrl.local_player == null:
		return
	var state := get_node_or_null("/root/AppState")
	var connected_now: bool = state != null and bool(state.get("session_connected"))
	var bot_taking_input: bool = state != null and bool(state.bot_active) and not bool(state.bot_manual_takeover)
	var is_xr := _is_xr_client_active()
	var hud_blocks: bool = (not is_xr) and _in_world_hud != null and bool(_in_world_hud.is_input_blocking())
	var menu_open: bool = (not is_xr) and _main_menu != null and _main_menu.is_menu_open()
	var quick_open: bool = (not is_xr) and _quick_panel != null and _quick_panel.is_panel_open()
	var browser_blocking: bool = (not is_xr) and _browser_panel != null and _browser_panel.is_desktop_input_blocking()
	if _browser_panel != null:
		_browser_panel.desktop_ray_suppressed = (not connected_now) or is_xr or menu_open or quick_open or hud_blocks
	world_ctrl.local_player.user_input_suppressed = (not connected_now) or bot_taking_input or hud_blocks or menu_open or quick_open or browser_blocking


func _on_bot_status_updated(st: Dictionary) -> void:
	_apply_bot_runtime_options(st)


func _apply_bot_runtime_options(st: Dictionary) -> void:
	if _is_quest:
		return
	var active := bool(st.get("active", false))
	var takeover := bool(st.get("manualTakeover", false))
	var cfg: Dictionary = st.get("config", {}) if typeof(st.get("config")) == TYPE_DICTIONARY else {}
	var edition := str(st.get("edition", "sidecar"))

	if DisplayServer.get_name() != "headless":
		if edition == "bot":
			DisplayServer.window_set_title("GoXRealm Bot (AI Agent)")
		elif not bool(_launch_args.get("bot_mode", false)):
			DisplayServer.window_set_title("GoXRealm")

	if world_ctrl != null:
		world_ctrl.set_bot_control_active(active and not takeover)
		world_ctrl.set_bot_vmc_blend_mode(str(cfg.get("vmcBlendMode", "upper_body")))
		if world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_output_muted(active and bool(cfg.get("muteOutputAudio", true)))
			if active and not takeover:
				world_ctrl.voice_engine.stop_mic()

	var low_power := active and bool(cfg.get("lowPowerRender", true))
	if low_power:
		_bot_low_power_applied = true
		Engine.max_fps = 20
		if world_ctrl != null:
			world_ctrl.set_bot_low_power(true)
		var vp := get_viewport()
		if vp != null:
			vp.scaling_3d_scale = minf(float(_video_settings.get("render_scale", 1.0)), 0.75)
	elif _bot_low_power_applied:
		_bot_low_power_applied = false
		Engine.max_fps = 0
		if world_ctrl != null:
			world_ctrl.set_bot_low_power(false)
		VideoSettings.apply_rendering_to_viewport(get_viewport(), _video_settings)

	_sync_input_suppression()


func _handle_bridge_rpc(method: String, params: Dictionary) -> Variant:
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")

	match method:
		"ping":
			return {
				"pong": true,
				"inWorld": state != null and bool(state.session_connected),
				"botActive": state != null and bool(state.bot_active),
			}

		"session.connect":
			if client == null:
				return {"__rpc_error": "bridge client unavailable"}
			var server_addr := str(params.get("serverAddr", "")).strip_edges()
			if server_addr.is_empty():
				return {"__rpc_error": "serverAddr is required"}
			var pwd := str(params.get("password", ""))
			var room_id: int = int(params["roomId"]) if (params.has("roomId") and params["roomId"] != null) else -1
			var prof: Dictionary = state.get_active_profile() if state != null else {}
			var p_name := str(prof.get("name", "GoXRealm Bot"))
			var uuid := str(prof.get("uuid", ""))
			var ct := 0 if (state != null and bool(state.bot_active)) else (1 if (state != null and state.is_xr_client_mode()) else 2)
			var resp: Dictionary = await client.connect_to_server(server_addr, p_name, pwd, uuid, room_id, ct)
			if not bool(resp.get("ok", false)):
				return {"__rpc_error": str(resp.get("error", "connect failed or rejected"))}
			var welcome: Dictionary = resp.get("data", {}) if typeof(resp.get("data")) == TYPE_DICTIONARY else {}
			return {
				"connected": true,
				"playerId": int(welcome.get("playerId", state.local_player_id if state != null else 0)),
				"uuid": str(welcome.get("uuid", uuid)),
				"clientType": ct,
				"room": welcome.get("room", {}),
				"roomId": int(state.room_id if state != null else 0),
				"seatIndex": int(welcome.get("seatIndex", state.local_seat_index if state != null else 0)),
			}

		"session.disconnect":
			if client != null:
				await client.disconnect_from_server()
			return {"disconnected": true}

		"bot.get_state":
			if world_ctrl == null:
				return {"inWorld": false}
			return world_ctrl.get_bot_world_snapshot()

		"bot.seat.reset":
			if state == null or not bool(state.session_connected) or world_ctrl == null:
				return {"__rpc_error": "当前未在房间内，请先连接服务器"}
			var seat_idx := world_ctrl.reset_local_to_assigned_seat()
			if _in_world_hud != null:
				_in_world_hud.append_chat("[系统] Bot 已复位到座位 #%d" % seat_idx)
			return {"seatIndex": seat_idx}

		"bot.avatar.load":
			if client == null or world_ctrl == null:
				return {"__rpc_error": "world controller unavailable"}
			var plain_hash := str(params.get("plainHash", "")).strip_edges()
			var file_name := str(params.get("fileName", "avatar.vrm")).strip_edges()
			if plain_hash.is_empty():
				return {"__rpc_error": "plainHash is required"}
			var fetched: Dictionary = await client.fetch_local_plain_avatar(plain_hash)
			if not bool(fetched.get("ok", false)):
				return {"__rpc_error": "加载本地缓存 VRM 失败 (%d)" % int(fetched.get("status", 0))}
			var body_bytes: PackedByteArray = fetched.get("body", PackedByteArray())
			var load_res := await world_ctrl.load_local_vrm_bytes(body_bytes, file_name if not file_name.is_empty() else "avatar.vrm")
			if not bool(load_res.get("ok", false)):
				return {"__rpc_error": str(load_res.get("error", "load vrm failed"))}
			if _in_world_hud != null and _in_world_hud.has_method("_on_local_avatar_changed"):
				_in_world_hud._on_local_avatar_changed()
			if _quick_panel != null:
				_quick_panel.refresh()
			var exprs: Array[String] = []
			if world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
				exprs = world_ctrl.local_player.avatar_ctrl.get_available_expressions()
			return {
				"loaded": true,
				"plainHash": plain_hash,
				"fileName": file_name,
				"expressions": exprs,
			}

		"bot.motion.move":
			if state != null and bool(state.bot_active) and bool(state.bot_manual_takeover):
				return {"__rpc_error": "当前处于人工接管模式，请先恢复 AI 托管后再执行移动指令"}
			var m_mode := str(params.get("mode", "stop")).strip_edges().to_lower()
			if not (m_mode in ["move_to", "follow", "look_at", "stop"]):
				return {"__rpc_error": "invalid move mode: " + m_mode}
			if world_ctrl == null or world_ctrl.local_player == null:
				return {"__rpc_error": "local player unavailable"}
			return world_ctrl.local_player.set_bot_move_command(params)

		"bot.motion.action":
			if state != null and bool(state.bot_active) and bool(state.bot_manual_takeover):
				return {"__rpc_error": "当前处于人工接管模式，请先恢复 AI 托管后再执行动作指令"}
			var p_str := str(params.get("posture", "")).strip_edges().to_lower()
			if not p_str.is_empty() and not (p_str in ["stand", "crouch", "prone"]):
				return {"__rpc_error": "invalid posture: " + p_str}
			if world_ctrl == null or world_ctrl.local_player == null:
				return {"__rpc_error": "local player unavailable"}
			return world_ctrl.local_player.set_bot_action(p_str, bool(params.get("jump", false)))

		"bot.expression.set":
			if world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null:
				return {"__rpc_error": "avatar controller unavailable"}
			var raw_blends: Variant = params.get("blends", {})
			var blends: Dictionary = raw_blends if typeof(raw_blends) == TYPE_DICTIONARY else {}
			var duration_ms := float(params.get("durationMs", 0.0)) if params.get("durationMs", null) != null else 0.0
			var fade_ms := float(params.get("fadeMs", 250.0)) if params.get("fadeMs", null) != null else 250.0
			var active_map := world_ctrl.local_player.avatar_ctrl.set_bot_expressions(blends, duration_ms, fade_ms)
			return {"active": active_map}

		"bot.vrma":
			if world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null:
				return {"__rpc_error": "avatar controller unavailable"}
			var v_action := str(params.get("action", "play")).strip_edges().to_lower()
			if v_action == "stop":
				world_ctrl.model_loads.cancel("animation")
				world_ctrl.local_player.avatar_ctrl.stop_vrma()
				if _in_world_hud != null and _in_world_hud.has_method("sync_bot_vrma_ui"):
					_in_world_hud.sync_bot_vrma_ui()
				return {"playing": false}
			var token := str(params.get("token", "")).strip_edges()
			var anim_name := str(params.get("name", "bot_anim.vrma")).strip_edges()
			var loop_play := bool(params.get("loop", true)) if params.has("loop") else true
			if token.is_empty():
				return {"__rpc_error": "vrma token is required"}
			if client == null:
				return {"__rpc_error": "bridge client unavailable"}
			var vrma_resp: Dictionary = await client.fetch_bot_vrma(token)
			if not bool(vrma_resp.get("ok", false)):
				return {"__rpc_error": "读取 VRMA 文件失败 (%d)" % int(vrma_resp.get("status", 0))}
			var load_vrma := await world_ctrl.load_vrma(vrma_resp.get("body", PackedByteArray()), anim_name, loop_play)
			if not bool(load_vrma.get("ok", false)):
				return {"__rpc_error": str(load_vrma.get("error", "load vrma failed"))}
			if _in_world_hud != null and _in_world_hud.has_method("sync_bot_vrma_ui"):
				_in_world_hud.sync_bot_vrma_ui()
			if _quick_panel != null:
				_quick_panel.refresh()
			return {"playing": true, "name": anim_name, "loop": loop_play}

		"bot.vision.capture":
			if world_ctrl == null:
				return {"__rpc_error": "world controller unavailable"}
			var cap_res: Dictionary = await world_ctrl.capture_bot_vision(params)
			if not bool(cap_res.get("ok", false)):
				return {"__rpc_error": str(cap_res.get("error", "vision capture failed"))}
			return cap_res.get("result", {})

		_:
			return {"__rpc_error": "unknown RPC method: " + method}


func _is_xr_client_active() -> bool:
	return world_ctrl != null and bool(world_ctrl.xr_client_active)


func enter_xr_mode() -> void:
	if world_ctrl == null or world_ctrl.xr_manager == null:
		return
	if world_ctrl.xr_client_active:
		return
	if not _is_quest and not world_ctrl.xr_manager.can_start_in_process():
		if DisplayServer.get_name() == "headless":
			if _main_menu != null:
				_main_menu.set_sidecar_status("无头模式无法启动 OpenXR", false)
			return
		var pid := world_ctrl.xr_manager.relaunch_with_xr_mode(true)
		if pid >= 0:
			_request_quit()
		elif _main_menu != null:
			_main_menu.set_sidecar_status("重启进入 OpenXR 失败", false)
		return

	var res: Dictionary = world_ctrl.enter_xr_mode(get_viewport())
	if not bool(res.get("ok", false)):
		if _is_quest:
			push_error("Quest OpenXR startup failed: " + str(res.get("error", "")))
		if _main_menu != null:
			_main_menu.set_sidecar_status("OpenXR 启动失败: " + str(res.get("error", "")), false)
		return

	if _is_quest:
		print("[Quest] OpenXR ready: ", res.get("runtime_name"), " / ", RenderingServer.get_current_rendering_method())
		var xr := world_ctrl.xr_manager.xr_interface as OpenXRInterface
		# Keep the eye swapchain fixed. Resizing it live leaks GLES render targets.
		var recommended := xr.get_render_target_size() / xr.render_target_size_multiplier
		var panel := Vector2i.ZERO
		if Engine.has_singleton("QuestBridge"):
			var size: PackedInt32Array = Engine.get_singleton("QuestBridge").getEyePanelSize()
			if size.size() == 2:
				panel = Vector2i(size[0], size[1])
		xr.render_target_size_multiplier = VideoSettings.quest_native_multiplier(recommended, panel)
		print("[Quest] Eye target ", Vector2i(xr.get_render_target_size()), ", panel ", panel, ", recommended ", recommended)
		_apply_video_settings(_video_settings, false)
		xr.session_visible.connect(_on_quest_focus_lost)
		xr.session_stopping.connect(_on_quest_focus_lost)
		xr.session_focussed.connect(_on_quest_focus_gained)

	var watch_ui := world_ctrl.xr_watch_ui
	if watch_ui != null:
		if not watch_ui.open_main_menu_requested.is_connected(_on_xr_open_main_menu_requested):
			watch_ui.open_main_menu_requested.connect(_on_xr_open_main_menu_requested)
		if not watch_ui.close_main_menu_requested.is_connected(_on_xr_close_main_menu_requested):
			watch_ui.close_main_menu_requested.connect(_on_xr_close_main_menu_requested)
		if not watch_ui.exit_xr_requested.is_connected(exit_xr_mode):
			watch_ui.exit_xr_requested.connect(exit_xr_mode)

		var state := get_node_or_null("/root/AppState")
		var connected_now := state != null and bool(state.session_connected)
		if _in_world_hud != null:
			_in_world_hud.visible = false
		if _quick_panel != null:
			watch_ui.mount_quick_panel(_quick_panel)
		if _main_menu != null:
			watch_ui.mount_main_menu(_main_menu)
			_main_menu.visible = not connected_now
		if _browser_panel != null:
			watch_ui.set_browser_panel(_browser_panel)
			_browser_panel.set_xr_mode(true, world_ctrl.xr_rig, -4)

		watch_ui.set_in_room(connected_now)
		watch_ui.set_menu_expanded(false)
		watch_ui.set_main_menu_visible(not connected_now)
		if _xr_loading == null:
			_xr_loading = SpatialPanel.new()
			_xr_loading.name = "LoadingProgress"
			_xr_loading.configure(Vector2i(480, 68), Vector2(0.57, 0.081), 1.5)
			_xr_loading.position = Vector3(0, 0.26, -0.94)
			_xr_loading.rotation_degrees.x = 15
			world_ctrl.xr_rig.camera.add_child(_xr_loading)
		_xr_loading.mount_control(_loading_banner)
		_refresh_loading()

	if _main_menu != null:
		_main_menu.refresh_xr_status()
	_sync_input_suppression()


func _on_quest_focus_lost() -> void:
	world_ctrl.local_player.user_input_suppressed = true
	world_ctrl.voice_engine.set_ptt_pressed(false)
	if world_ctrl.voice_engine.mic_active:
		world_ctrl.voice_engine.stop_mic()


func _on_quest_focus_gained() -> void:
	# The runtime can reset its display mode while the headset is asleep.
	world_ctrl.xr_manager.set_quest_max_fps(_video_settings["max_fps"])
	world_ctrl.sync_quest_passthrough()
	_sync_input_suppression()
	world_ctrl.xr_rig.reset_room_walk_baseline()
	if world_ctrl.xr_watch_ui.is_main_menu_visible():
		world_ctrl.xr_watch_ui.recenter_main_menu(world_ctrl.xr_rig.get_hmd_world_pos(), world_ctrl.xr_rig.get_hmd_world_rot())


func exit_xr_mode() -> void:
	if _is_quest:
		_request_quit()
		return
	if world_ctrl == null:
		return
	var watch_ui := world_ctrl.xr_watch_ui
	if watch_ui != null:
		var qp := watch_ui.unmount_quick_panel()
		if qp != null and _ui_root != null:
			_ui_root.add_child(qp)
			qp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			qp.visible = false
		var mm := watch_ui.unmount_main_menu()
		if mm != null and _ui_root != null:
			_ui_root.add_child(mm)
			mm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	world_ctrl.exit_xr_mode(get_viewport())
	if _xr_loading != null and _xr_loading.get_mounted_control() == _loading_banner:
		_xr_loading.visible = false
		_xr_loading.unmount_control()
		_mount_desktop_banner()
	if _browser_panel != null:
		_browser_panel.set_xr_mode(false)

	var state := get_node_or_null("/root/AppState")
	var connected_now := state != null and bool(state.session_connected)
	if _in_world_hud != null:
		_in_world_hud.visible = connected_now
		if connected_now:
			_in_world_hud.reset_for_session()
	if _main_menu != null:
		_main_menu.visible = not connected_now
		_main_menu.refresh_xr_status()
	_sync_input_suppression()
	if connected_now:
		call_deferred("_capture_world_mouse_if_ready")


func _on_xr_open_main_menu_requested(tab_id: String) -> void:
	if _main_menu != null:
		_main_menu.open_menu(tab_id)
	if world_ctrl != null and world_ctrl.xr_watch_ui != null:
		world_ctrl.xr_watch_ui.set_menu_expanded(false)
		world_ctrl.xr_watch_ui.set_main_menu_visible(true)


func _on_xr_close_main_menu_requested() -> void:
	if _main_menu != null:
		_main_menu.close_menu()
	if world_ctrl != null and world_ctrl.xr_watch_ui != null:
		world_ctrl.xr_watch_ui.set_main_menu_visible(false)
