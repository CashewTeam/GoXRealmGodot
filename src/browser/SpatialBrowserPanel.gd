class_name SpatialBrowserPanel
extends Node3D

## Unified 3D spatial browser host reused across Desktop, Windows OpenXR, and Android/Quest OpenXR.
## - Desktop (non-XR):
##   * Real 3D world-fixed panel placed at eye level facing the player, staying fixed in world space
##     as the player walks/looks around.
##   * True 1920x1080 (1080p) WebView rendering directly on an opaque anisotropic 3D quad right
##     behind the HiDPI (1920x1080) transparent Chrome panel.
##   * Windowed fullscreen reuses the same WebView and control viewport on a 2D canvas.
##   * Desktop mouse 3D raycast interaction (hover, click, wheel, keyboard forwarding) +
##     draggable bottom 3D handle (mouse move repositions & faces camera; scroll wheel adjusts distance)
##     + "放到面前" recenter button.
## - OpenXR (Windows OpenXR & Android/Quest OpenXR):
##   * ChromeLayer (XrSpatialUiPanel -> OpenXRCompositionLayerQuad at order N)
##   * WebContentLayer (OpenXRCompositionLayerQuad at order N - 1 sharing exact transform & cutout):
##     - Android/Quest OpenXR: use_android_surface = true (1280x720 hardware video decode)
##     - Windows OpenXR: layer_viewport displaying 1920x1080 TextureRect(adapter.get_texture())
##     - Fallback: 3D QuadMesh when runtime lacks native composition quad layers.

const UiTheme = preload("res://src/ui/UiTheme.gd")
const XrSpatialUiPanelScript = preload("res://src/xr/XrSpatialUiPanel.gd")
const XrWatchPoseSolverScript = preload("res://src/xr/XrWatchPoseSolver.gd")
const NativeWebViewAdapterScript = preload("res://src/browser/NativeWebViewAdapter.gd")
const BrowserSyncControllerScript = preload("res://src/browser/BrowserSyncController.gd")
const BrowserChromeUiScript = preload("res://src/browser/BrowserChromeUi.gd")

const PANEL_PIXEL_SIZE: Vector2i = Vector2i(1280, 720)
const PANEL_TEXTURE_SCALE: float = 1.5
const PANEL_PHYSICAL_SIZE_XR: Vector2 = Vector2(1.44, 0.81)
const PANEL_PHYSICAL_SIZE_DESKTOP: Vector2 = Vector2(1.92, 1.08)
const WEB_PIXEL_SIZE_DESKTOP: Vector2i = Vector2i(1920, 1080)
const WEB_PIXEL_SIZE_QUEST: Vector2i = Vector2i(1280, 720)
const WEB_PIXEL_SIZE: Vector2i = WEB_PIXEL_SIZE_DESKTOP

const DEFAULT_OPEN_DISTANCE_XR_M: float = 1.55
const DEFAULT_OPEN_DISTANCE_DESKTOP_M: float = 2.35
const DEFAULT_OPEN_HEIGHT_OFFSET_M: float = -0.02
const DESKTOP_RAY_MAX_DIST_M: float = 24.0
const DESKTOP_DRAG_MIN_DIST_M: float = 0.95
const DESKTOP_DRAG_MAX_DIST_M: float = 6.50
const DESKTOP_DRAG_WHEEL_STEP_M: float = 0.25
const DESKTOP_PAN_METERS_PER_PIXEL := 0.003
const DESKTOP_MIN_SCALE := 0.5
const DESKTOP_MAX_SCALE := 2.5
const CINEMA_SCREEN_OFFSET_M := 0.015
const CINEMA_POINTER_RANGE_M := 14.0
# WKWebView schedules snapshots itself, so collect finished frames on every tick.
static var _poll_frame_interval_sec := 0.0 if OS.has_feature("macos") else 1.0 / 33.0
const MAX_ANDROID_SURFACE_ATTEMPTS: int = 12

signal open_state_changed(is_open: bool)
signal desktop_input_blocking_changed(blocking: bool)
signal desktop_fullscreen_changed(enabled: bool)
signal crosshair_hover_changed(target: String) # "" | "browser" | "handle"

var sync_ctrl: BrowserSyncControllerScript = BrowserSyncControllerScript.new()
var adapter: NativeWebViewAdapterScript = null
var chrome_ui: BrowserChromeUiScript = null

var _chrome_panel: XrSpatialUiPanelScript = null
var _drag_handle: XrSpatialUiPanelScript = null
var _fullscreen_layer: CanvasLayer
var _fullscreen_surface: TextureRect
var _browser_server_id := ""
var _browser_room_id := -1
var _cinema_room_id := -1
var _cinema_docked := false
var _cinema_auto_open_suppressed := false
var _cinema_pose := Transform3D.IDENTITY
var _cinema_size := Vector2.ZERO
var _cinema_open_timer: Timer

var _web_layer: OpenXRCompositionLayerQuad = null
var _web_layer_viewport: SubViewport = null
var _web_layer_tex_rect: TextureRect = null
var _web_fallback_mesh: MeshInstance3D = null
var _web_fallback_quad: QuadMesh = null
var _web_fallback_mat: StandardMaterial3D = null

var _is_open: bool = false
var _xr_mode: bool = false
var _android_surface_mode: bool = false
var _android_surface_attached: bool = false
var _android_surface_retry_cooldown: float = 0.0
var _android_surface_attempts: int = 0
var _openxr_origin: XROrigin3D = null
var _openxr_chrome_order: int = -4
var _bridge_bound: bool = false
var _recenter_pose_provider: Callable = Callable()
var desktop_ray_suppressed: bool = false

# Desktop 3D mouse raycast & 3D handle drag state
var _desktop_dragging: bool = false
var _desktop_scale := 1.0
var _desktop_drag_distance: float = DEFAULT_OPEN_DISTANCE_DESKTOP_M
var _desktop_drag_local: Vector3 = Vector3.ZERO
var _desktop_hovered_chrome: bool = false
var _desktop_hovered_handle: bool = false
var _desktop_left_pressed_on_chrome: bool = false
var _desktop_last_blocking: bool = false
var _dispatching_subviewport_input: bool = false
var _has_pending_mouse_move: bool = false
var _pending_mouse_pos: Vector2 = Vector2.ZERO
var _pending_mouse_rel: Vector2 = Vector2.ZERO
var _pending_mouse_mask: int = 0
var _last_chrome_vp_pos: Vector2 = Vector2(-999.0, -999.0)
var _last_chrome_mask: int = -1
var _last_web_move_px: Vector2 = Vector2(-999.0, -999.0)
var _last_web_move_btn: int = -1
var _last_mouse_captured: bool = false
var _crosshair_hover_target: String = ""
var _web_text_input_focused: bool = false
var _poll_frame_accum: float = 0.0
var _control_req_in_flight: bool = false
var _queued_control_payload: Dictionary = {}


static func get_target_web_pixel_size(is_android_or_quest: bool = OS.get_name() == "Android" or OS.has_feature("quest")) -> Vector2i:
	return WEB_PIXEL_SIZE_QUEST if is_android_or_quest else WEB_PIXEL_SIZE_DESKTOP


static func resolve_desktop_ray_screen_pos(
	is_mouse_captured: bool,
	viewport_size: Vector2,
	cursor_pos: Vector2
) -> Vector2:
	if is_mouse_captured:
		return viewport_size * 0.5
	return cursor_pos


static func map_panel_uv_to_web_pixel(
	uv: Vector2,
	content_uv_rect: Rect2,
	web_pixel_size: Vector2i = WEB_PIXEL_SIZE_DESKTOP
) -> Dictionary:
	var eps := 1e-5
	var min_x := content_uv_rect.position.x
	var min_y := content_uv_rect.position.y
	var max_x := min_x + content_uv_rect.size.x
	var max_y := min_y + content_uv_rect.size.y
	var in_web := (
		content_uv_rect.size.x > 0.0
		and content_uv_rect.size.y > 0.0
		and uv.x >= min_x - eps
		and uv.x <= max_x + eps
		and uv.y >= min_y - eps
		and uv.y <= max_y + eps
	)
	var web_u := clampf((uv.x - min_x) / maxf(1e-6, content_uv_rect.size.x), 0.0, 1.0)
	var web_v := clampf((uv.y - min_y) / maxf(1e-6, content_uv_rect.size.y), 0.0, 1.0)
	return {
		"in_web": in_web,
		"web_uv": Vector2(web_u, web_v),
		"pixel": Vector2(web_u * float(web_pixel_size.x), web_v * float(web_pixel_size.y)),
	}


static func map_viewport_pos_to_web_pixel(
	vp_pos: Vector2,
	content_rect_px: Rect2,
	web_pixel_size: Vector2i = WEB_PIXEL_SIZE_DESKTOP
) -> Dictionary:
	var in_web := (
		content_rect_px.size.x > 0.0
		and content_rect_px.size.y > 0.0
		and vp_pos.x >= content_rect_px.position.x
		and vp_pos.x <= content_rect_px.position.x + content_rect_px.size.x
		and vp_pos.y >= content_rect_px.position.y
		and vp_pos.y <= content_rect_px.position.y + content_rect_px.size.y
	)
	var web_u := clampf((vp_pos.x - content_rect_px.position.x) / maxf(1.0, content_rect_px.size.x), 0.0, 1.0)
	var web_v := clampf((vp_pos.y - content_rect_px.position.y) / maxf(1.0, content_rect_px.size.y), 0.0, 1.0)
	return {
		"in_web": in_web,
		"web_uv": Vector2(web_u, web_v),
		"pixel": Vector2(web_u * float(web_pixel_size.x), web_v * float(web_pixel_size.y)),
	}


static func compute_web_subquad_local_layout(
	panel_physical_size: Vector2,
	panel_pixel_size: Vector2i,
	content_rect_px: Rect2
) -> Dictionary:
	var pw := maxf(1.0, float(panel_pixel_size.x))
	var ph := maxf(1.0, float(panel_pixel_size.y))
	var u_min := clampf(content_rect_px.position.x / pw, 0.0, 1.0)
	var v_min := clampf(content_rect_px.position.y / ph, 0.0, 1.0)
	var u_w := clampf(content_rect_px.size.x / pw, 0.001, 1.0)
	var v_h := clampf(content_rect_px.size.y / ph, 0.001, 1.0)
	var center_u := u_min + u_w * 0.5
	var center_v := v_min + v_h * 0.5
	var local_x := (center_u - 0.5) * panel_physical_size.x
	var local_y := (0.5 - center_v) * panel_physical_size.y
	return {
		"local_offset": Vector3(local_x, local_y, -0.002),
		"quad_size": Vector2(u_w * panel_physical_size.x, v_h * panel_physical_size.y),
	}


static func compute_world_drag_transform(
	current_xf: Transform3D,
	cam_origin: Vector3,
	ray_dir: Vector3,
	drag_distance: float,
	drag_local: Vector3
) -> Transform3D:
	var dir := ray_dir.normalized() if ray_dir.length_squared() > 1e-8 else Vector3(0.0, 0.0, -1.0)
	var anchor := cam_origin + dir * clampf(drag_distance, DESKTOP_DRAG_MIN_DIST_M, DESKTOP_DRAG_MAX_DIST_M)
	var center := anchor - current_xf.basis * drag_local
	var facing := Basis(XrWatchPoseSolverScript.look_at_pos_z(center, cam_origin))
	var target := Transform3D(facing, anchor - facing * drag_local)
	target.origin.y = clampf(target.origin.y, cam_origin.y - 0.85, cam_origin.y + 1.15)
	return target


func _init() -> void:
	_ensure_nodes()


func _ready() -> void:
	_ensure_nodes()
	chrome_ui.set_display_mode(not _xr_mode, false)
	_cinema_open_timer = Timer.new()
	_cinema_open_timer.one_shot = true
	_cinema_open_timer.wait_time = 0.35
	_cinema_open_timer.timeout.connect(func() -> void:
		if _cinema_docked and not _is_open:
			open_browser(Vector3.ZERO, Quaternion.IDENTITY, true, false)
	)
	add_child(_cinema_open_timer)
	_bind_bridge_and_state()
	set_process(true)
	set_process_input(true)


func _exit_tree() -> void:
	if _is_open:
		_is_open = false
		_dispose_adapter()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_desktop_open():
		_clear_desktop_hover()
	if what == NOTIFICATION_PREDELETE:
		if RenderingServer.frame_pre_draw.is_connected(_sync_web_layer_transform):
			RenderingServer.frame_pre_draw.disconnect(_sync_web_layer_transform)
		if is_instance_valid(_web_layer):
			_web_layer.queue_free()
			_web_layer = null
		if adapter != null:
			adapter.dispose()
			adapter = null


func _active_physical_size() -> Vector2:
	if _cinema_docked:
		return _cinema_size
	return PANEL_PHYSICAL_SIZE_XR if _xr_mode else PANEL_PHYSICAL_SIZE_DESKTOP * _desktop_scale


func _active_web_pixel_size() -> Vector2i:
	return get_target_web_pixel_size(OS.get_name() == "Android" or OS.has_feature("quest"))


func _ensure_nodes() -> void:
	if _chrome_panel != null:
		return

	var phys_size := _active_physical_size()
	_chrome_panel = XrSpatialUiPanelScript.new()
	_chrome_panel.name = "BrowserChromePanel"
	_chrome_panel.grip_repositionable = true
	_chrome_panel.hand_scroll_released.connect(_on_hand_scroll_released)
	_chrome_panel.configure(PANEL_PIXEL_SIZE, phys_size, PANEL_TEXTURE_SCALE)
	_chrome_panel.position = Vector3(0.0, 1.52, -DEFAULT_OPEN_DISTANCE_DESKTOP_M)
	_chrome_panel.visible = false
	add_child(_chrome_panel)

	_drag_handle = _build_drag_handle(_chrome_panel, "BrowserDragHandle")

	_web_fallback_quad = QuadMesh.new()
	_web_fallback_quad.size = phys_size
	_web_fallback_mat = StandardMaterial3D.new()
	_web_fallback_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_web_fallback_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_web_fallback_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	_web_fallback_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_web_fallback_mat.albedo_color = Color(0.06, 0.07, 0.09, 1.0)
	_web_fallback_mesh = MeshInstance3D.new()
	_web_fallback_mesh.name = "WebFallbackQuad"
	_web_fallback_mesh.mesh = _web_fallback_quad
	_web_fallback_mesh.material_override = _web_fallback_mat
	_web_fallback_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_web_fallback_mesh.visible = false
	_chrome_panel.add_child(_web_fallback_mesh)

	chrome_ui = BrowserChromeUiScript.new()
	chrome_ui.name = "BrowserChromeUi"
	chrome_ui.web_pixel_size = _active_web_pixel_size()
	chrome_ui.set_xr_transparent_content(true)
	chrome_ui.back_pressed.connect(_on_back_pressed)
	chrome_ui.forward_pressed.connect(_on_forward_pressed)
	chrome_ui.reload_pressed.connect(_on_reload_pressed)
	chrome_ui.url_submitted.connect(_on_url_submitted)
	chrome_ui.take_control_pressed.connect(_on_take_control_pressed)
	chrome_ui.recenter_pressed.connect(_on_recenter_pressed)
	chrome_ui.cinema_dock_pressed.connect(_toggle_cinema_dock)
	chrome_ui.fullscreen_pressed.connect(func() -> void: set_desktop_fullscreen(not is_desktop_fullscreen()))
	chrome_ui.close_pressed.connect(close_browser)
	chrome_ui.play_pause_pressed.connect(_on_play_pause_pressed)
	chrome_ui.seek_requested.connect(_on_seek_requested)
	chrome_ui.local_volume_changed.connect(_on_local_volume_changed)
	chrome_ui.web_pointer_event.connect(_on_web_pointer_event)
	chrome_ui.web_scroll_requested.connect(_on_web_scroll_requested)
	chrome_ui.web_key_event.connect(_on_web_key_event)
	chrome_ui.focus_state_changed.connect(func(_f: bool) -> void: _emit_desktop_blocking_if_changed())
	chrome_ui.layout_changed.connect(_update_web_subquad_layout)
	_chrome_panel.mount_control(chrome_ui)

	sync_ctrl.room_state_changed.connect(_on_sync_room_state_changed)
	sync_ctrl.local_media_changed.connect(_on_sync_local_media_changed)
	sync_ctrl.local_volume_changed.connect(_on_sync_local_volume_changed)
	_update_handle_position()
	_update_web_subquad_layout()


func _build_drag_handle(panel: XrSpatialUiPanelScript, handle_name: String) -> XrSpatialUiPanelScript:
	var handle := XrSpatialUiPanelScript.new()
	handle.name = handle_name
	handle.configure(Vector2i(420, 84), Vector2(0.46, 0.088))
	handle.position = Vector3(0.0, -panel.get_physical_size().y * 0.5 - 0.058, 0.006)
	handle.drag_target = panel
	panel.add_child(handle)
	var area := CenterContainer.new()
	var bar := Panel.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size = Vector2(344, 16)
	var style := UiTheme.make_flat_box(Color(1.0, 1.0, 1.0, 0.88), Color(0, 0, 0, 0.32), 12, 0, 0, 2)
	style.shadow_color = Color(0, 0, 0, 0.5)
	style.shadow_size = 6
	bar.add_theme_stylebox_override("panel", style)
	area.add_child(bar)
	area.mouse_entered.connect(func() -> void: bar.custom_minimum_size = Vector2(388, 22))
	area.mouse_exited.connect(func() -> void: bar.custom_minimum_size = Vector2(344, 16))
	handle.mount_control(area)
	return handle


func _update_handle_position() -> void:
	if _drag_handle != null and _chrome_panel != null:
		_drag_handle.position = Vector3(0.0, -_chrome_panel.get_physical_size().y * 0.5 - 0.058, 0.006)


func _bind_bridge_and_state() -> void:
	if _bridge_bound or not is_inside_tree():
		return
	_bridge_bound = true
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	sync_ctrl.set_send_callback(_dispatch_browser_control)
	if client != null and client.has_signal("browser_state_received"):
		if not client.browser_state_received.is_connected(_on_remote_browser_state):
			client.browser_state_received.connect(_on_remote_browser_state)
	if state != null:
		sync_ctrl.local_player_id = int(state.local_player_id)
		if state.has_signal("connected") and not state.connected.is_connected(_on_room_entered):
			state.connected.connect(_on_room_entered)
		if state.has_signal("room_switched") and not state.room_switched.is_connected(_on_room_entered):
			state.room_switched.connect(_on_room_entered)
		if state.has_signal("room_left") and not state.room_left.is_connected(_on_session_left):
			state.room_left.connect(_on_session_left)
		if state.has_signal("disconnected") and not state.disconnected.is_connected(_on_session_left):
			state.disconnected.connect(_on_session_left)
		if state.session_connected:
			_on_room_entered()


func attach_desktop_ui_root(_ui_root: Control) -> void:
	# Desktop browser now lives in 3D world space rather than a 2D HUD overlay;
	# kept as a no-op API for backward compatibility with callers & tests.
	_ensure_nodes()


func set_recenter_pose_provider(provider: Callable) -> void:
	_recenter_pose_provider = provider


func is_cinema_docked() -> bool:
	return _cinema_docked


func set_cinema_screen(screen: MeshInstance3D, room_id: int = -1) -> void:
	if screen == null:
		if _cinema_room_id == -1:
			return
		_cinema_open_timer.stop()
		_cinema_room_id = -1
		_apply_cinema_dock(false)
		return

	# Follow the actual GLB surface, including the room's YXZ rotation.
	var bounds := screen.get_aabb()
	var scale_m := screen.global_basis.get_scale().abs()
	_cinema_size = Vector2(bounds.size.x * scale_m.x, bounds.size.y * scale_m.y)
	var facing := screen.global_basis.orthonormalized()
	_cinema_pose = Transform3D(facing, screen.to_global(bounds.get_center()) + facing.z * CINEMA_SCREEN_OFFSET_M)
	var entering := room_id != _cinema_room_id
	_cinema_room_id = room_id
	if entering or _cinema_docked:
		_apply_cinema_dock(true)
	# Only schedule on entry. World refreshes must respect a manual close or pop-out.
	if entering and not _is_open and not _cinema_auto_open_suppressed:
		_cinema_open_timer.start()


func _toggle_cinema_dock() -> void:
	if _cinema_room_id != -1 and not is_desktop_fullscreen():
		_apply_cinema_dock(not _cinema_docked)


func _apply_cinema_dock(docked: bool) -> void:
	var was_docked := _cinema_docked
	_cinema_docked = docked
	chrome_ui.set_cinema_mode(_cinema_room_id != -1, docked)
	if not docked and not was_docked:
		return
	_end_desktop_drag()
	_clear_desktop_hover()
	_chrome_panel.grip_repositionable = not docked
	_chrome_panel.manually_positioned = false
	_chrome_panel.pointer_range_m = CINEMA_POINTER_RANGE_M if docked else XrSpatialUiPanelScript.DEFAULT_POINTER_RANGE_M
	_chrome_panel.configure(PANEL_PIXEL_SIZE, _active_physical_size(), PANEL_TEXTURE_SCALE)
	_update_handle_position()
	if docked:
		_chrome_panel.global_transform = _cinema_pose
	elif _is_open:
		_recenter_from_current_view()
	_sync_panel_visibility()


func get_web_pixel_size() -> Vector2i:
	return _active_web_pixel_size()


func set_xr_mode(enabled: bool, origin: XROrigin3D = null, chrome_order: int = -4) -> void:
	_ensure_nodes()
	if enabled:
		set_desktop_fullscreen(false)
	_xr_mode = enabled
	if origin != null:
		_openxr_origin = origin
	_openxr_chrome_order = chrome_order
	_end_desktop_drag()
	if _xr_mode:
		_clear_desktop_hover()

	_chrome_panel.configure(PANEL_PIXEL_SIZE, _active_physical_size(), PANEL_TEXTURE_SCALE)
	_update_handle_position()
	chrome_ui.set_xr_transparent_content(not is_desktop_fullscreen())
	if chrome_ui.is_node_ready():
		chrome_ui.set_display_mode(not enabled, is_desktop_fullscreen())
	if _chrome_panel.get_mounted_control() != chrome_ui:
		_chrome_panel.mount_control(chrome_ui)
	if OS.has_feature("quest") and chrome_ui.get_url_line_edit() != null:
		chrome_ui.get_url_line_edit().virtual_keyboard_enabled = false

	if _xr_mode and _openxr_origin != null:
		enable_openxr_layers(_openxr_origin, _openxr_chrome_order)
	_update_web_subquad_layout()
	_sync_panel_visibility()
	_emit_desktop_blocking_if_changed()


func enable_openxr_layers(origin: XROrigin3D, chrome_order: int = -4) -> Dictionary:
	_ensure_nodes()
	_openxr_origin = origin
	_openxr_chrome_order = chrome_order
	if origin == null:
		return {"chrome_layer": false, "web_layer": false, "android_surface": false}

	var web_px := _active_web_pixel_size()
	var chrome_ok := _chrome_panel.enable_openxr_layer(origin, chrome_order)
	var web_ok := false
	if is_instance_valid(_web_layer):
		_web_layer.sort_order = chrome_order - 1
		web_ok = true
	else:
		var layer := OpenXRCompositionLayerQuad.new()
		if layer.is_natively_supported():
			layer.name = "BrowserWebContentLayer"
			layer.sort_order = chrome_order - 1
			layer.alpha_blend = false
			var sub_layout := compute_web_subquad_local_layout(
				_active_physical_size(),
				PANEL_PIXEL_SIZE,
				chrome_ui.get_content_rect_px()
			)
			layer.quad_size = sub_layout["quad_size"]

			if OS.get_name() == "Android" or OS.has_feature("quest"):
				layer.use_android_surface = true
				layer.android_surface_size = web_px
				_android_surface_mode = true
				var xr_iface := XRServer.find_interface("OpenXR")
				var runtime_name := ""
				if xr_iface != null and xr_iface.has_method("get_system_info"):
					var sys_info: Variant = xr_iface.call("get_system_info")
					if typeof(sys_info) == TYPE_DICTIONARY:
						runtime_name = str((sys_info as Dictionary).get("XRRuntimeName", ""))
				var drv := RenderingServer.get_current_rendering_driver_name()
				var needs_flip := (drv == "opengl3" or drv == "opengl3_es") and (
					runtime_name.is_empty() or runtime_name.begins_with("Oculus") or runtime_name.begins_with("Meta")
				)
				if needs_flip:
					layer.set("XR_FB_composition_layer_image_layout/vertical_flip", true)
				print("[QuestBrowser] OpenXR AndroidSurface quad ready (%dx%d, drv=%s, runtime=%s, flip=%s)" % [
					web_px.x, web_px.y, drv, runtime_name, str(needs_flip)
				])
			else:
				_android_surface_mode = false
				_ensure_web_layer_viewport(web_px)
				layer.use_android_surface = false
				layer.layer_viewport = _web_layer_viewport

			origin.add_child(layer)
			_web_layer = layer
			web_ok = true
			if not RenderingServer.frame_pre_draw.is_connected(_sync_web_layer_transform):
				RenderingServer.frame_pre_draw.connect(_sync_web_layer_transform)
		else:
			layer.free()

	_update_web_subquad_layout()
	_sync_panel_visibility()
	return {
		"chrome_layer": chrome_ok,
		"web_layer": web_ok,
		"android_surface": _android_surface_mode and web_ok,
	}


func _ensure_web_layer_viewport(web_px: Vector2i) -> void:
	if _web_layer_viewport != null:
		_web_layer_viewport.size = web_px
		return
	_web_layer_viewport = SubViewport.new()
	_web_layer_viewport.name = "BrowserWebLayerViewport"
	_web_layer_viewport.disable_3d = true
	_web_layer_viewport.size = web_px
	_web_layer_viewport.transparent_bg = false
	_web_layer_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_web_layer_viewport)

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.08, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_web_layer_viewport.add_child(bg)

	_web_layer_tex_rect = TextureRect.new()
	_web_layer_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_web_layer_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_web_layer_tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_web_layer_viewport.add_child(_web_layer_tex_rect)


func open_browser(
	eye_pos: Vector3 = Vector3.ZERO,
	eye_rot: Quaternion = Quaternion.IDENTITY,
	place_in_front: bool = true,
	claim_empty_room: bool = true,
) -> void:
	_ensure_nodes()
	_cinema_open_timer.stop()
	_cinema_auto_open_suppressed = false
	_bind_bridge_and_state()
	var state := get_node_or_null("/root/AppState")
	if state != null:
		sync_ctrl.local_player_id = int(state.local_player_id)

	var was_open := _is_open
	_is_open = true
	_ensure_adapter()

	if place_in_front and not _cinema_docked:
		if eye_pos != Vector3.ZERO:
			recenter_in_world(eye_pos, eye_rot)
		else:
			_recenter_from_current_view()

	_sync_panel_visibility()
	var directive := sync_ctrl.on_panel_opened(claim_empty_room)
	_refresh_chrome_controller_label()
	chrome_ui.set_local_volume_percent(sync_ctrl.local_volume_percent)
	_apply_sync_directive(directive)
	if not was_open:
		chrome_ui.reset_controls()
		open_state_changed.emit(true)
	_emit_desktop_blocking_if_changed()


func close_browser() -> void:
	if not _is_open:
		return
	_cinema_auto_open_suppressed = true
	_is_open = false
	set_desktop_fullscreen(false)
	_end_desktop_drag()
	_clear_desktop_hover()
	chrome_ui.hide_volume_popup()
	chrome_ui.clear_all_focus()
	sync_ctrl.on_panel_closed()
	_dispose_adapter()
	_sync_panel_visibility()
	open_state_changed.emit(false)
	_emit_desktop_blocking_if_changed()


func toggle_browser(eye_pos: Vector3 = Vector3.ZERO, eye_rot: Quaternion = Quaternion.IDENTITY) -> void:
	if _is_open:
		close_browser()
	else:
		open_browser(eye_pos, eye_rot, true)


func cleanup_on_room_leave() -> void:
	if _is_open:
		_is_open = false
		set_desktop_fullscreen(false)
		_end_desktop_drag()
		_clear_desktop_hover()
		chrome_ui.hide_volume_popup()
		chrome_ui.clear_all_focus()
		_sync_panel_visibility()
		open_state_changed.emit(false)
		_emit_desktop_blocking_if_changed()
	set_cinema_screen(null)
	_cinema_auto_open_suppressed = false
	_browser_room_id = -1
	_browser_server_id = ""
	_reset_browser_session()


func is_browser_open() -> bool:
	return _is_open


func is_desktop_open() -> bool:
	return _is_open and not _xr_mode


func is_desktop_fullscreen() -> bool:
	return _fullscreen_layer != null and _fullscreen_layer.visible


func _build_fullscreen_layer() -> void:
	_fullscreen_layer = CanvasLayer.new()
	_fullscreen_layer.name = "BrowserFullscreen"
	_fullscreen_layer.layer = 100
	add_child(_fullscreen_layer)
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fullscreen_layer.add_child(background)
	var fit := AspectRatioContainer.new()
	fit.ratio = float(PANEL_PIXEL_SIZE.x) / PANEL_PIXEL_SIZE.y
	fit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.add_child(fit)
	_fullscreen_surface = TextureRect.new()
	_fullscreen_surface.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fullscreen_surface.texture = _chrome_panel.get_sub_viewport().get_texture()
	fit.add_child(_fullscreen_surface)


func set_desktop_fullscreen(enabled: bool) -> void:
	if enabled == is_desktop_fullscreen() or (enabled and not is_desktop_open()):
		return
	_end_desktop_drag()
	_clear_desktop_hover()
	chrome_ui.clear_all_focus()
	_clear_web_text_input_focus()
	if _fullscreen_layer == null:
		_build_fullscreen_layer()
	_fullscreen_layer.visible = enabled
	chrome_ui.set_display_mode(true, enabled)
	chrome_ui.set_xr_transparent_content(not enabled)
	if adapter != null:
		adapter.set_windowed_playback(enabled)
	_sync_panel_visibility()
	_emit_desktop_blocking_if_changed()
	desktop_fullscreen_changed.emit(enabled)


func is_desktop_dragging() -> bool:
	return _is_open and not _xr_mode and _desktop_dragging


func is_desktop_input_blocking() -> bool:
	if not _is_open or _xr_mode:
		return false
	if is_desktop_fullscreen():
		return true
	if _is_mouse_captured():
		return (chrome_ui != null and chrome_ui.is_url_focused()) or _web_text_input_focused
	return _desktop_dragging or (chrome_ui != null and chrome_ui.has_any_input_focus()) or _web_text_input_focused


func has_url_focus() -> bool:
	return _is_open and chrome_ui != null and chrome_ui.is_url_focused()


func release_url_focus() -> void:
	if chrome_ui != null:
		chrome_ui.clear_all_focus()
	_clear_web_text_input_focus()
	_emit_desktop_blocking_if_changed()


func get_crosshair_hover_target() -> String:
	return _crosshair_hover_target


func get_chrome_panel() -> XrSpatialUiPanelScript:
	_ensure_nodes()
	return _chrome_panel


func get_drag_handle() -> XrSpatialUiPanelScript:
	_ensure_nodes()
	return _drag_handle


func get_interactive_panels() -> Array[XrSpatialUiPanelScript]:
	_ensure_nodes()
	var out: Array[XrSpatialUiPanelScript] = []
	if _is_open:
		if _chrome_panel.visible:
			out.append(_chrome_panel)
		if _drag_handle.visible:
			out.append(_drag_handle)
	return out


func recenter_in_xr(hmd_pos: Vector3, hmd_rot: Quaternion) -> void:
	recenter_in_world(hmd_pos, hmd_rot, DEFAULT_OPEN_DISTANCE_XR_M)


func recenter_in_world(eye_pos: Vector3, eye_rot: Quaternion, distance_m: float = -1.0) -> void:
	if _cinema_docked:
		return
	_ensure_nodes()
	var dist := distance_m if distance_m > 0.0 else (DEFAULT_OPEN_DISTANCE_XR_M if _xr_mode else DEFAULT_OPEN_DISTANCE_DESKTOP_M)
	var fwd := eye_rot.normalized() * Vector3(0.0, 0.0, -1.0)
	var flat_fwd := Vector3(fwd.x, 0.0, fwd.z)
	if flat_fwd.length_squared() < 1e-6:
		flat_fwd = Vector3(0.0, 0.0, -1.0)
	else:
		flat_fwd = flat_fwd.normalized()
	var pos := Vector3(eye_pos.x, eye_pos.y + DEFAULT_OPEN_HEIGHT_OFFSET_M, eye_pos.z) + flat_fwd * dist
	var rot := XrWatchPoseSolverScript.look_at_pos_z(pos, eye_pos)
	if _chrome_panel.is_inside_tree():
		_chrome_panel.global_position = pos
		_chrome_panel.global_basis = Basis(rot)
	else:
		_chrome_panel.position = pos
		_chrome_panel.quaternion = rot
	_sync_web_layer_transform()


func _recenter_from_current_view() -> void:
	if _recenter_pose_provider.is_valid():
		var pose: Variant = _recenter_pose_provider.call()
		if typeof(pose) == TYPE_DICTIONARY:
			var p: Vector3 = (pose as Dictionary).get("pos", Vector3.ZERO)
			var r: Quaternion = (pose as Dictionary).get("rot", Quaternion.IDENTITY)
			if p != Vector3.ZERO:
				recenter_in_world(p, r)
				return
	var cam := _get_desktop_camera()
	if cam != null:
		recenter_in_world(cam.global_position, cam.global_basis.get_rotation_quaternion())


func _get_desktop_camera() -> Camera3D:
	if not is_inside_tree():
		return null
	var vp := get_viewport()
	if vp == null:
		return null
	return vp.get_camera_3d()


func _ensure_adapter() -> void:
	if adapter != null and adapter.is_ready():
		return
	_dispose_adapter()
	var web_px := _active_web_pixel_size()
	chrome_ui.web_pixel_size = web_px
	adapter = NativeWebViewAdapterScript.create_for_platform()
	if not adapter.initialize(web_px.x, web_px.y):
		adapter.dispose()
		adapter = NativeWebViewAdapterScript.StubWebViewAdapter.new()
		adapter.initialize(web_px.x, web_px.y)
	adapter.url_changed.connect(_on_adapter_url_changed)
	adapter.title_changed.connect(_on_adapter_title_changed)
	adapter.nav_state_changed.connect(_on_adapter_nav_state_changed)
	adapter.media_state_changed.connect(_on_adapter_media_state_changed)
	adapter.texture_updated.connect(_on_adapter_texture_updated)
	if adapter.has_signal("text_input_focus_changed"):
		adapter.text_input_focus_changed.connect(_on_adapter_text_input_focus_changed)
	if adapter.has_signal("surface_ready"):
		adapter.surface_ready.connect(_on_adapter_surface_ready)
	if adapter.has_signal("surface_error"):
		adapter.surface_error.connect(_on_adapter_surface_error)
	adapter.set_local_volume(sync_ctrl.get_local_volume_float())
	if adapter is NativeWebViewAdapterScript.AndroidWebViewAdapter:
		_chrome_panel.hand_touch_control = chrome_ui.get_web_slot()
	_android_surface_attached = false
	_android_surface_retry_cooldown = 0.0
	_android_surface_attempts = 0

	if adapter.get_backend_name() == "stub":
		chrome_ui.set_web_surface_ready(false)
		chrome_ui.set_placeholder_text("原生 WebView 插件未加载（当前为兼容预览模式）\n地址栏与房间同步协议正常运行中")
	else:
		chrome_ui.set_web_surface_ready(false)
		chrome_ui.set_placeholder_text("正在加载网页...")


func _dispose_adapter() -> void:
	_chrome_panel.hand_touch_control = null
	_android_surface_attached = false
	_web_text_input_focused = false
	if adapter != null:
		adapter.dispose()
		adapter = null
	if chrome_ui != null:
		chrome_ui.set_web_texture(null)
	if _web_layer_tex_rect != null:
		_web_layer_tex_rect.texture = null
	if _web_fallback_mat != null:
		_web_fallback_mat.albedo_texture = null
		_web_fallback_mat.albedo_color = Color(0.06, 0.07, 0.09, 1.0)


func _sync_panel_visibility() -> void:
	var active := _is_open and not is_desktop_fullscreen()
	if _chrome_panel != null:
		_chrome_panel.visible = active
		if is_desktop_fullscreen():
			# Keep drawing the shared controls even though the spatial mesh is hidden.
			_chrome_panel.get_sub_viewport().render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if _drag_handle != null:
		_drag_handle.visible = active and not _cinema_docked
	var use_openxr_web := _xr_mode and is_instance_valid(_web_layer)
	var chrome_has_xr_layer := _chrome_panel != null and _chrome_panel.is_openxr_layer_active()
	if is_instance_valid(_web_layer):
		_web_layer.visible = active and _xr_mode
		_web_layer.enable_hole_punch = active and _xr_mode and (not chrome_has_xr_layer)
		if _web_layer_viewport != null:
			_web_layer_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if (active and _xr_mode) else SubViewport.UPDATE_DISABLED
	if _web_fallback_mesh != null:
		_web_fallback_mesh.visible = active and (not use_openxr_web)
	_update_web_subquad_layout()


func _update_web_subquad_layout() -> void:
	if chrome_ui == null:
		return
	var phys_size := _active_physical_size()
	var rect := chrome_ui.get_content_rect_px()
	var sub := compute_web_subquad_local_layout(phys_size, PANEL_PIXEL_SIZE, rect)
	var offset: Vector3 = sub["local_offset"]
	var qsize: Vector2 = sub["quad_size"]
	if _web_fallback_quad != null:
		_web_fallback_quad.size = qsize
	if _web_fallback_mesh != null:
		_web_fallback_mesh.position = offset
	if is_instance_valid(_web_layer):
		_web_layer.quad_size = qsize
	_sync_web_layer_transform()


func _sync_web_layer_transform() -> void:
	if not is_instance_valid(_web_layer) or _chrome_panel == null or not _chrome_panel.is_inside_tree():
		return
	if not _chrome_panel.is_visible_in_tree():
		return
	var rect := chrome_ui.get_content_rect_px() if chrome_ui != null else Rect2(Vector2.ZERO, PANEL_PIXEL_SIZE)
	var sub := compute_web_subquad_local_layout(_active_physical_size(), PANEL_PIXEL_SIZE, rect)
	var offset: Vector3 = sub["local_offset"]
	_web_layer.global_transform = _chrome_panel.global_transform.translated_local(offset)


func _dispatch_browser_control(payload: Dictionary) -> void:
	if payload.is_empty() or not is_inside_tree():
		return
	if _browser_room_id < 0:
		return
	payload["roomId"] = _browser_room_id
	payload["serverId"] = _browser_server_id
	if _control_req_in_flight:
		var act := str(payload.get("action", ""))
		var queued_act := str(_queued_control_payload.get("action", ""))
		# Never let a background heartbeat overwrite a pending explicit user action.
		if act != "heartbeat" or _queued_control_payload.is_empty() or queued_act == "heartbeat":
			_queued_control_payload = payload.duplicate(true)
		return
	_run_browser_control_loop(payload.duplicate(true))


func _run_browser_control_loop(initial_payload: Dictionary) -> void:
	_control_req_in_flight = true
	var next_payload := initial_payload
	while not next_payload.is_empty() and is_inside_tree():
		var client := get_node_or_null("/root/BridgeClient")
		if client == null or not client.has_method("send_browser_control"):
			break
		await client.send_browser_control(next_payload)
		next_payload = _queued_control_payload
		_queued_control_payload = {}
	_control_req_in_flight = false


func _process(delta: float) -> void:
	if not _is_open:
		return
	if not _xr_mode and not is_desktop_fullscreen():
		var mouse_captured := _is_mouse_captured()
		if mouse_captured != _last_mouse_captured:
			_last_mouse_captured = mouse_captured
			_has_pending_mouse_move = false
			_last_chrome_vp_pos = Vector2(-999.0, -999.0)
			_last_chrome_mask = -1
			if not mouse_captured:
				_set_crosshair_hover_target("")
			_emit_desktop_blocking_if_changed()
		if desktop_ray_suppressed:
			if _desktop_dragging:
				_end_desktop_drag()
			_clear_desktop_hover()
		elif mouse_captured:
			_update_desktop_pointer_at_screen_pos(_get_crosshair_screen_pos(), _get_captured_mouse_mask(), true)
		elif _has_pending_mouse_move:
			_flush_pending_desktop_mouse_move()
	if adapter != null:
		if _android_surface_mode and not _android_surface_attached:
			_try_attach_android_surface(delta)
		_poll_frame_accum += maxf(0.0, delta)
		if _poll_frame_accum >= _poll_frame_interval_sec:
			_poll_frame_accum = 0.0
			adapter.poll_frame()
	sync_ctrl.tick_heartbeat(delta)


func _try_attach_android_surface(delta: float) -> void:
	if not is_instance_valid(_web_layer) or not adapter is NativeWebViewAdapterScript.AndroidWebViewAdapter:
		return
	if _android_surface_attempts >= MAX_ANDROID_SURFACE_ATTEMPTS:
		return
	_android_surface_retry_cooldown -= delta
	if _android_surface_retry_cooldown > 0.0:
		return

	_android_surface_attempts += 1
	var surface: Variant = _web_layer.get_android_surface()
	if surface != null and adapter.attach_android_surface(surface):
		# Keep the placeholder until the Android UI thread commits the page.
		_android_surface_attached = true
		return
	_android_surface_retry_cooldown = 0.5
	if _android_surface_attempts >= MAX_ANDROID_SURFACE_ATTEMPTS:
		_on_adapter_surface_error("Quest 浏览器表面绑定失败，请重新打开浏览器")


# --- Desktop 3D Mouse / Center-Crosshair Raycast, Keyboard Forwarding & 3D Handle Drag ---

func _is_mouse_captured() -> bool:
	return DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _get_crosshair_screen_pos() -> Vector2:
	var vp := get_viewport() if is_inside_tree() else null
	var vp_size := vp.get_visible_rect().size if vp != null else Vector2(1280.0, 800.0)
	return resolve_desktop_ray_screen_pos(true, vp_size, Vector2.ZERO)


func _get_captured_mouse_mask() -> int:
	if _desktop_left_pressed_on_chrome or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return MOUSE_BUTTON_MASK_LEFT
	return 0


func _input(event: InputEvent) -> void:
	if _dispatching_subviewport_input:
		return
	if not _is_open or _xr_mode or not is_inside_tree():
		return
	if is_desktop_fullscreen():
		_handle_fullscreen_input(event)
		return
	if DisplayServer.get_name() == "headless":
		return
	if desktop_ray_suppressed:
		return

	var mouse_captured := _is_mouse_captured()

	if event is InputEventGesture and OS.has_feature("macos"):
		var screen_pos: Vector2 = _get_crosshair_screen_pos() if mouse_captured else event.position
		_handle_desktop_gesture(event, screen_pos)
		return

	if event is InputEventKey:
		_handle_desktop_key_event(event as InputEventKey)
		return

	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mouse_captured:
			# Let LocalPlayerController rotate the camera normally; crosshair hover/drag
			# is updated once per frame in _process() from viewport center.
			return
		if (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0 and not _desktop_dragging:
			return
		# Coalesce 1000Hz OS mouse-move packets in O(1); raycast & push once per rendered frame!
		_pending_mouse_pos = mm.position
		_pending_mouse_rel += mm.relative
		_pending_mouse_mask = mm.button_mask
		_has_pending_mouse_move = true
		if _desktop_dragging:
			get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var vp := get_viewport()
		var vp_size := vp.get_visible_rect().size if vp != null else Vector2(1280.0, 800.0)
		var ray_screen_pos := resolve_desktop_ray_screen_pos(mouse_captured, vp_size, mb.position)
		if mouse_captured:
			_update_desktop_pointer_at_screen_pos(ray_screen_pos, _get_captured_mouse_mask(), true)
		elif _has_pending_mouse_move:
			_flush_pending_desktop_mouse_move()
		_handle_desktop_mouse_button(mb, ray_screen_pos, mouse_captured)


func _handle_fullscreen_input(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.keycode == KEY_ESCAPE:
			if event.pressed and not event.echo:
				set_desktop_fullscreen(false)
		else:
			_handle_desktop_key_event(event)
	elif event is InputEventMouse or event is InputEventGesture:
		var rect := _fullscreen_surface.get_global_rect()
		if rect.has_area():
			# Match the letterboxed canvas, including after a game window resize.
			var local := event.duplicate()
			local.position = (event.position - rect.position) * Vector2(PANEL_PIXEL_SIZE) / rect.size
			if local is InputEventMouse:
				local.global_position = local.position
			_push_to_chrome_viewport(local)
	else:
		return
	get_viewport().set_input_as_handled()


func _handle_desktop_gesture(gesture: InputEventGesture, screen_pos: Vector2) -> void:
	var cam := _get_desktop_camera()
	if cam == null:
		return
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var handle := _drag_handle.intersect_ray(origin, dir, DESKTOP_RAY_MAX_DIST_M)
	var on_handle := not handle.is_empty()
	var hit := handle if on_handle else _chrome_panel.intersect_ray(origin, dir, DESKTOP_RAY_MAX_DIST_M)
	if hit.is_empty() and not _desktop_dragging:
		return

	if gesture is InputEventPanGesture:
		var step: float = -gesture.delta.y * DESKTOP_PAN_METERS_PER_PIXEL
		if _desktop_dragging:
			_desktop_drag_distance = clampf(_desktop_drag_distance + step, DESKTOP_DRAG_MIN_DIST_M, DESKTOP_DRAG_MAX_DIST_M)
			_apply_desktop_drag_pose(cam.global_position, dir)
		elif on_handle:
			_move_handle_along_ray(dir, hit.distance, step)
		else:
			var pan := InputEventPanGesture.new()
			pan.position = hit.viewport_pos
			pan.delta = gesture.delta
			_push_to_chrome_viewport(pan)
	elif gesture is InputEventMagnifyGesture and not _desktop_dragging:
		_resize_desktop_panel(gesture.factor, hit.local_point, on_handle)
	else:
		return
	get_viewport().set_input_as_handled()


func _move_handle_along_ray(dir: Vector3, distance: float, step: float) -> void:
	# Keep the same point on the handle under the cursor throughout the gesture.
	var target := clampf(distance + step, DESKTOP_DRAG_MIN_DIST_M, DESKTOP_DRAG_MAX_DIST_M)
	_chrome_panel.global_position += dir * (target - distance)
	_chrome_panel.manually_positioned = true


func _resize_desktop_panel(factor: float, local_hit: Vector3, on_handle: bool) -> void:
	if _cinema_docked:
		return
	var previous := _desktop_scale
	_desktop_scale = clampf(previous * factor, DESKTOP_MIN_SCALE, DESKTOP_MAX_SCALE)
	if _desktop_scale == previous:
		return
	# Resize only the physical quads. Keep the page resolution and pointer mapping intact.
	var old_handle := _drag_handle.position
	_chrome_panel.configure(PANEL_PIXEL_SIZE, _active_physical_size(), PANEL_TEXTURE_SCALE)
	_update_handle_position()
	var offset := old_handle - _drag_handle.position if on_handle else local_hit * (1.0 - _desktop_scale / previous)
	_chrome_panel.global_position += _chrome_panel.global_basis * offset
	_chrome_panel.manually_positioned = true
	_update_web_subquad_layout()


func _push_to_chrome_viewport(ev: InputEvent) -> void:
	var vp := _chrome_panel.get_sub_viewport()
	if vp == null or _dispatching_subviewport_input:
		return
	_dispatching_subviewport_input = true
	vp.push_input(ev, true)
	_dispatching_subviewport_input = false


func _handle_desktop_key_event(ke: InputEventKey) -> void:
	if chrome_ui == null:
		return
	var url_focused := chrome_ui.is_url_focused()
	var web_typing := _web_text_input_focused or (not _is_mouse_captured() and chrome_ui.is_web_focused())
	if not (url_focused or web_typing):
		return
	if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
		chrome_ui.clear_all_focus()
		_clear_web_text_input_focus()
		_emit_desktop_blocking_if_changed()
		get_viewport().set_input_as_handled()
		return
	if url_focused:
		_push_to_chrome_viewport(ke)
	elif adapter != null:
		adapter.inject_key(int(ke.keycode), int(ke.unicode), ke.pressed)
	get_viewport().set_input_as_handled()


func _flush_pending_desktop_mouse_move() -> void:
	_has_pending_mouse_move = false
	var screen_pos := _pending_mouse_pos
	var mask := _pending_mouse_mask
	_pending_mouse_rel = Vector2.ZERO
	_update_desktop_pointer_at_screen_pos(screen_pos, mask, false)


func _update_desktop_pointer_at_screen_pos(screen_pos: Vector2, mask: int, is_crosshair: bool) -> void:
	var cam := _get_desktop_camera()
	if cam == null:
		_set_crosshair_hover_target("")
		return
	var ray_origin := cam.project_ray_origin(screen_pos)
	var ray_dir := cam.project_ray_normal(screen_pos)

	if _desktop_dragging:
		_apply_desktop_drag_pose(cam.global_position, ray_dir)
		_set_crosshair_hover_target("handle" if is_crosshair else "")
		return

	var handle_hit := _drag_handle.intersect_ray(ray_origin, ray_dir, DESKTOP_RAY_MAX_DIST_M, false)
	if not handle_hit.is_empty():
		_desktop_hovered_handle = true
		if _desktop_hovered_chrome:
			_leave_desktop_chrome()
		_drag_handle.dispatch_pointer(handle_hit["position"], false, false, false, 0.0, false)
		_set_crosshair_hover_target("handle" if is_crosshair else "")
		return
	elif _desktop_hovered_handle:
		_drag_handle.clear_hover()
		_desktop_hovered_handle = false

	var chrome_hit := _chrome_panel.intersect_ray(ray_origin, ray_dir, DESKTOP_RAY_MAX_DIST_M, false)
	if not chrome_hit.is_empty():
		var vp_pos: Vector2 = chrome_hit["viewport_pos"]
		var was_hovered := _desktop_hovered_chrome
		_desktop_hovered_chrome = true
		_set_crosshair_hover_target("browser" if is_crosshair else "")
		if was_hovered and mask == _last_chrome_mask and vp_pos.distance_squared_to(_last_chrome_vp_pos) < 0.04:
			return
		var vp_rel := (vp_pos - _last_chrome_vp_pos) if was_hovered else Vector2.ZERO
		_last_chrome_vp_pos = vp_pos
		_last_chrome_mask = mask
		var mm := InputEventMouseMotion.new()
		mm.position = vp_pos
		mm.global_position = vp_pos
		mm.relative = vp_rel
		mm.button_mask = mask
		_push_to_chrome_viewport(mm)
		return

	if _desktop_hovered_chrome:
		_leave_desktop_chrome()
	_set_crosshair_hover_target("")


func _leave_desktop_chrome() -> void:
	_chrome_panel.clear_hover()
	chrome_ui.pointer_exited()
	_desktop_hovered_chrome = false
	_last_chrome_vp_pos = Vector2(-999.0, -999.0)
	_last_chrome_mask = -1


func _handle_desktop_mouse_button(src_mb: InputEventMouseButton, ray_screen_pos: Vector2, is_crosshair: bool) -> void:
	var cam := _get_desktop_camera()
	if cam == null:
		return
	var ray_origin := cam.project_ray_origin(ray_screen_pos)
	var ray_dir := cam.project_ray_normal(ray_screen_pos)

	# 1. Active 3D handle drag
	if _desktop_dragging:
		if src_mb.button_index == MOUSE_BUTTON_LEFT and not src_mb.pressed:
			_end_desktop_drag()
			get_viewport().set_input_as_handled()
		elif src_mb.button_index == MOUSE_BUTTON_WHEEL_UP and src_mb.pressed:
			_desktop_drag_distance = clampf(_desktop_drag_distance + DESKTOP_DRAG_WHEEL_STEP_M, DESKTOP_DRAG_MIN_DIST_M, DESKTOP_DRAG_MAX_DIST_M)
			_apply_desktop_drag_pose(cam.global_position, ray_dir)
			get_viewport().set_input_as_handled()
		elif src_mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and src_mb.pressed:
			_desktop_drag_distance = clampf(_desktop_drag_distance - DESKTOP_DRAG_WHEEL_STEP_M, DESKTOP_DRAG_MIN_DIST_M, DESKTOP_DRAG_MAX_DIST_M)
			_apply_desktop_drag_pose(cam.global_position, ray_dir)
			get_viewport().set_input_as_handled()
		return

	# Let right-mouse-drag pass through to LocalPlayerController so user can orbit camera anytime.
	if src_mb.button_index == MOUSE_BUTTON_RIGHT:
		return

	# 2. Check ray intersection with drag handle first, then chrome panel
	var handle_hit := _drag_handle.intersect_ray(ray_origin, ray_dir, DESKTOP_RAY_MAX_DIST_M, false)
	if not handle_hit.is_empty():
		_desktop_hovered_handle = true
		_set_crosshair_hover_target("handle" if is_crosshair else "")
		if src_mb.button_index == MOUSE_BUTTON_LEFT and src_mb.pressed:
			_begin_desktop_drag(cam.global_position, handle_hit["position"])
			get_viewport().set_input_as_handled()
		elif OS.has_feature("macos") and src_mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if src_mb.pressed:
				var direction := 1.0 if src_mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				_move_handle_along_ray(ray_dir, handle_hit.distance, direction * src_mb.factor * DESKTOP_DRAG_WHEEL_STEP_M)
			get_viewport().set_input_as_handled()
		return

	var chrome_hit := _chrome_panel.intersect_ray(ray_origin, ray_dir, DESKTOP_RAY_MAX_DIST_M, false)
	if not chrome_hit.is_empty():
		var vp_pos: Vector2 = chrome_hit["viewport_pos"]
		_desktop_hovered_chrome = true
		_last_chrome_vp_pos = vp_pos
		_set_crosshair_hover_target("browser" if is_crosshair else "")
		if src_mb.button_index == MOUSE_BUTTON_LEFT:
			_desktop_left_pressed_on_chrome = src_mb.pressed
		var mb := InputEventMouseButton.new()
		mb.button_index = src_mb.button_index
		mb.pressed = src_mb.pressed
		mb.canceled = src_mb.canceled
		mb.double_click = src_mb.double_click
		mb.factor = src_mb.factor if src_mb.factor > 0.0 else 1.0
		mb.button_mask = src_mb.button_mask
		mb.position = vp_pos
		mb.global_position = vp_pos
		_push_to_chrome_viewport(mb)
		get_viewport().set_input_as_handled()
		_emit_desktop_blocking_if_changed()
		return

	# Pointer button outside both panel and drag handle
	if _desktop_left_pressed_on_chrome and src_mb.button_index == MOUSE_BUTTON_LEFT and not src_mb.pressed:
		_desktop_left_pressed_on_chrome = false
		var up_ev := InputEventMouseButton.new()
		up_ev.button_index = MOUSE_BUTTON_LEFT
		up_ev.pressed = false
		up_ev.canceled = true
		up_ev.position = Vector2(-10.0, -10.0)
		up_ev.global_position = Vector2(-10.0, -10.0)
		_push_to_chrome_viewport(up_ev)
		if is_crosshair:
			get_viewport().set_input_as_handled()
	elif src_mb.button_index == MOUSE_BUTTON_LEFT and src_mb.pressed:
		if chrome_ui != null:
			chrome_ui.hide_volume_popup()
			chrome_ui.clear_all_focus()
		_clear_web_text_input_focus()
		_emit_desktop_blocking_if_changed()


func _begin_desktop_drag(cam_pos: Vector3, hit_world_pos: Vector3) -> void:
	_desktop_dragging = true
	_chrome_panel.manually_positioned = true
	var panel_xf := _chrome_panel.global_transform if _chrome_panel.is_inside_tree() else _chrome_panel.transform
	_desktop_drag_local = panel_xf.affine_inverse() * hit_world_pos
	_desktop_drag_distance = clampf(cam_pos.distance_to(hit_world_pos), DESKTOP_DRAG_MIN_DIST_M, DESKTOP_DRAG_MAX_DIST_M)
	if chrome_ui != null:
		chrome_ui.hide_volume_popup()
	_emit_desktop_blocking_if_changed()


func _apply_desktop_drag_pose(cam_pos: Vector3, ray_dir: Vector3) -> void:
	var cur := _chrome_panel.global_transform if _chrome_panel.is_inside_tree() else _chrome_panel.transform
	var target := compute_world_drag_transform(cur, cam_pos, ray_dir, _desktop_drag_distance, _desktop_drag_local)
	if _chrome_panel.is_inside_tree():
		_chrome_panel.global_transform = cur.interpolate_with(target, 0.45)
	else:
		_chrome_panel.transform = target
	_sync_web_layer_transform()


func _end_desktop_drag() -> void:
	if not _desktop_dragging:
		return
	_desktop_dragging = false
	_emit_desktop_blocking_if_changed()


func _clear_desktop_hover() -> void:
	chrome_ui.cancel_web_drag()
	_has_pending_mouse_move = false
	_pending_mouse_rel = Vector2.ZERO
	_last_web_move_px = Vector2(-999.0, -999.0)
	_last_web_move_btn = -1
	if _desktop_hovered_chrome:
		_leave_desktop_chrome()
	if _desktop_hovered_handle and _drag_handle != null:
		_drag_handle.clear_hover()
	_desktop_hovered_handle = false
	_desktop_left_pressed_on_chrome = false
	_set_crosshair_hover_target("")


func _set_crosshair_hover_target(target: String) -> void:
	if _crosshair_hover_target != target:
		_crosshair_hover_target = target
		crosshair_hover_changed.emit(target)


func _clear_web_text_input_focus() -> void:
	if _web_text_input_focused:
		_web_text_input_focused = false
	if adapter != null and adapter.has_method("blur_active_input"):
		adapter.blur_active_input()


func _on_adapter_text_input_focus_changed(focused: bool) -> void:
	if _web_text_input_focused != focused:
		_web_text_input_focused = focused
		_emit_desktop_blocking_if_changed()


func _on_adapter_surface_ready() -> void:
	if chrome_ui != null:
		chrome_ui.set_web_surface_ready(true)


func _on_adapter_surface_error(message: String) -> void:
	push_error("[QuestBrowser] surface_error: %s" % message)
	if chrome_ui != null:
		chrome_ui.set_web_surface_ready(false)
		chrome_ui.set_placeholder_text("浏览器无法显示网页\n%s" % message)


func _emit_desktop_blocking_if_changed() -> void:
	var now_blocking := is_desktop_input_blocking()
	if now_blocking != _desktop_last_blocking:
		_desktop_last_blocking = now_blocking
		desktop_input_blocking_changed.emit(now_blocking)


func _apply_sync_directive(directive: Dictionary) -> void:
	if directive.is_empty() or adapter == null:
		return
	var target_url := str(directive.get("load_url", ""))
	if not target_url.is_empty():
		chrome_ui.set_url_display(target_url)
		adapter.load_url(target_url)
		return
	var want_play: Variant = directive.get("set_playing", null)
	if typeof(want_play) == TYPE_BOOL:
		adapter.apply_media_play_state(bool(want_play))
	var want_seek: Variant = directive.get("seek_to", null)
	if typeof(want_seek) == TYPE_FLOAT or typeof(want_seek) == TYPE_INT:
		adapter.apply_media_seek(float(want_seek))


func _refresh_chrome_controller_label() -> void:
	if chrome_ui != null:
		chrome_ui.set_controller_status(sync_ctrl.get_controller_label(), sync_ctrl.is_local_controller())


# --- Network / Session Callbacks ---

func _reset_browser_session() -> void:
	_queued_control_payload = {}
	_clear_desktop_hover()
	sync_ctrl.on_panel_closed()
	_dispose_adapter()
	chrome_ui.clear_all_focus()
	chrome_ui.set_url_display("")
	chrome_ui.set_nav_state(false, false, false)
	sync_ctrl.reset_room_state()


func _on_room_entered(_event: Dictionary = {}) -> void:
	var app := get_node_or_null("/root/AppState")
	if app == null:
		return
	sync_ctrl.local_player_id = int(app.local_player_id)
	# A join may arrive via both room_switched and the HTTP response.
	if _browser_room_id == app.room_id and _browser_server_id == app.active_server_id:
		if not app.room_browser_state.is_empty():
			_on_remote_browser_state(app.room_browser_state)
		return
	_browser_room_id = app.room_id
	_browser_server_id = app.active_server_id
	_cinema_auto_open_suppressed = false
	_reset_browser_session()
	if not app.room_browser_state.is_empty():
		_on_remote_browser_state(app.room_browser_state)
	if _is_open:
		_ensure_adapter()
		_apply_sync_directive(sync_ctrl.on_panel_opened(false))
		_sync_panel_visibility()


func _on_session_left(_reason: String) -> void:
	cleanup_on_room_leave()


func _on_remote_browser_state(state: Dictionary) -> void:
	var app := get_node_or_null("/root/AppState")
	if app != null:
		sync_ctrl.local_player_id = int(app.local_player_id)
	var directive := sync_ctrl.apply_remote_state(state)
	_refresh_chrome_controller_label()
	if _is_open:
		_apply_sync_directive(directive)


func _on_sync_room_state_changed(_state: Dictionary) -> void:
	_refresh_chrome_controller_label()


func _on_sync_local_media_changed(media: Dictionary) -> void:
	if chrome_ui != null:
		chrome_ui.set_media_state(media)


func _on_sync_local_volume_changed(percent: int, volume01: float) -> void:
	if chrome_ui != null:
		chrome_ui.set_local_volume_percent(percent)
	if adapter != null:
		adapter.set_local_volume(volume01)


# --- Adapter Callbacks ---

func _on_adapter_url_changed(url: String) -> void:
	if chrome_ui != null:
		chrome_ui.set_url_display(url)
		if adapter != null and adapter.get_backend_name() == "stub":
			chrome_ui.set_placeholder_text("共享浏览器预览模式\n当前网址：%s" % url)


func _on_adapter_title_changed(_title: String) -> void:
	pass


func _on_adapter_nav_state_changed(can_back: bool, can_fwd: bool, loading: bool) -> void:
	if chrome_ui != null:
		chrome_ui.set_nav_state(can_back, can_fwd, loading)


func _on_adapter_media_state_changed(report: Dictionary) -> void:
	var outbound := sync_ctrl.handle_local_media_report(report)
	if not outbound.is_empty():
		sync_ctrl.send_control(outbound)
	elif _is_open and not sync_ctrl.is_local_controller():
		var follow_dir := sync_ctrl.compute_follower_sync_directive()
		if follow_dir.get("set_playing", null) != null or follow_dir.get("seek_to", null) != null:
			_apply_sync_directive(follow_dir)


func _on_adapter_texture_updated(tex: Texture2D) -> void:
	if chrome_ui != null:
		chrome_ui.set_web_texture(tex)
	if _web_layer_tex_rect != null:
		_web_layer_tex_rect.texture = tex
	if _web_fallback_mat != null:
		_web_fallback_mat.albedo_texture = tex
		_web_fallback_mat.albedo_color = Color.WHITE if tex != null else Color(0.06, 0.07, 0.09, 1.0)


# --- Chrome UI Action Handlers ---

func _on_back_pressed() -> void:
	if adapter != null:
		adapter.go_back()


func _on_forward_pressed() -> void:
	if adapter != null:
		adapter.go_forward()


func _on_reload_pressed() -> void:
	if adapter != null:
		adapter.reload()


func _on_url_submitted(raw_url: String) -> void:
	var norm := BrowserSyncControllerScript.normalize_input_url(raw_url)
	if norm.is_empty():
		return
	chrome_ui.set_url_display(norm)
	if adapter != null:
		adapter.load_url(norm)
	# Any member navigating immediately takes control and broadcasts navigate.
	var payload := sync_ctrl.build_navigate_payload(norm)
	sync_ctrl.send_control(payload)


func _on_take_control_pressed() -> void:
	if sync_ctrl.is_local_controller():
		return
	sync_ctrl.send_control(sync_ctrl.build_take_control_payload())


func _on_recenter_pressed() -> void:
	_recenter_from_current_view()


func _on_play_pause_pressed(want_playing: bool) -> void:
	if bool(sync_ctrl.local_media.get("isLive", false)):
		return
	if adapter != null:
		adapter.apply_media_play_state(want_playing)
	var payload := sync_ctrl.build_play_payload() if want_playing else sync_ctrl.build_pause_payload()
	sync_ctrl.send_control(payload)


func _on_seek_requested(position_sec: float) -> void:
	if bool(sync_ctrl.local_media.get("isLive", false)):
		return
	if adapter != null:
		adapter.apply_media_seek(position_sec)
	var payload := sync_ctrl.build_seek_payload(position_sec)
	sync_ctrl.send_control(payload)


func _on_local_volume_changed(percent: int) -> void:
	# Strictly local: NEVER broadcast to room.
	sync_ctrl.set_local_volume_percent(percent)


func _on_web_scroll_requested(pixel: Vector2, delta: Vector2) -> void:
	if adapter != null and not _xr_mode:
		adapter.inject_scroll(pixel, delta)


func _on_web_pointer_event(kind: int, x_px: float, y_px: float, button: int, wheel_y: float) -> void:
	if adapter == null:
		return
	# Automatic cinema entry loads the homepage locally. Share it on the first user interaction.
	if kind == NativeWebViewAdapterScript.POINTER_DOWN and not sync_ctrl.has_active_room_session():
		_on_take_control_pressed()
	if kind == NativeWebViewAdapterScript.POINTER_MOVE:
		if button == _last_web_move_btn and absf(x_px - _last_web_move_px.x) < 0.5 and absf(y_px - _last_web_move_px.y) < 0.5:
			return
		_last_web_move_px = Vector2(x_px, y_px)
		_last_web_move_btn = button
	adapter.inject_pointer(kind, x_px, y_px, button, wheel_y)


func _on_hand_scroll_released(velocity_y: float) -> void:
	var android := adapter as NativeWebViewAdapterScript.AndroidWebViewAdapter
	if android != null:
		var slot_height := maxf(chrome_ui.get_content_rect_px().size.y, 1.0)
		android.fling_scroll(velocity_y * chrome_ui.web_pixel_size.y / slot_height)


func _on_web_key_event(keycode: int, unicode: int, pressed: bool) -> void:
	if adapter != null:
		adapter.inject_key(keycode, unicode, pressed)
