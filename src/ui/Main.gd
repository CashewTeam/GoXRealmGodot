extends Node

const WorldController = preload("res://src/world/WorldController.gd")
const UiTheme = preload("res://src/ui/UiTheme.gd")
const LobbyViewScript = preload("res://src/ui/lobby/LobbyView.gd")
const InWorldHudScript = preload("res://src/ui/hud/InWorldHud.gd")
const VideoSettings = preload("res://src/ui/VideoSettings.gd")

@onready var world_ctrl: WorldController = $WorldController

var _ui_root: Control = null
var _lobby_view: Control = null
var _in_world_hud: Control = null
var _last_screen_id: int = -1
var _last_ui_scale: float = 1.0
var _video_settings: Dictionary = VideoSettings.default_settings()
var _saved_windowed_rect: Rect2i = Rect2i()


func _ready() -> void:
	_video_settings = VideoSettings.load_settings()
	_configure_desktop_window(true)
	_apply_video_settings(_video_settings, false)
	if DisplayServer.get_name() != "headless":
		var win := get_window()
		if win != null and not win.size_changed.is_connected(_on_window_changed):
			win.size_changed.connect(_on_window_changed)
	_build_ui()
	_bind_signals()
	call_deferred("_boot_sidecar")


func _configure_desktop_window(is_initial: bool) -> void:
	if DisplayServer.get_name() == "headless":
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
	_video_settings = VideoSettings.normalize_settings(settings)
	if persist:
		VideoSettings.save_settings(_video_settings)
	_saved_windowed_rect = VideoSettings.apply_window_mode(get_window(), _video_settings, _saved_windowed_rect)
	if str(_video_settings["window_mode"]) == "windowed":
		_configure_desktop_window(false)
	VideoSettings.apply_rendering_to_viewport(get_viewport(), _video_settings)
	call_deferred("_reapply_rendering_settings")


func _reapply_rendering_settings() -> void:
	VideoSettings.apply_rendering_to_viewport(get_viewport(), _video_settings)
	if _in_world_hud != null and _in_world_hud.has_method("set_video_settings"):
		_in_world_hud.set_video_settings(_video_settings)


func _exit_tree() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.has_method("stop_sidecar"):
		client.stop_sidecar()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		var client := get_node_or_null("/root/BridgeClient")
		if client != null and client.has_method("stop_sidecar"):
			client.stop_sidecar()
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

	_lobby_view = LobbyViewScript.new()
	_lobby_view.local_vrm_selected.connect(_on_local_vrm_selected)
	_ui_root.add_child(_lobby_view)
	_lobby_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_in_world_hud = InWorldHudScript.new()
	_in_world_hud.visible = false
	_in_world_hud.bind_world(world_ctrl)
	_in_world_hud.set_video_settings(_video_settings)
	_in_world_hud.video_settings_changed.connect(func(s: Dictionary) -> void:
		_apply_video_settings(s, true)
	)
	_in_world_hud.input_blocking_changed.connect(_sync_input_suppression)
	_in_world_hud.open_models_library_requested.connect(func() -> void:
		if _lobby_view != null:
			_lobby_view.open_models_modal()
	)
	_ui_root.add_child(_in_world_hud)
	_in_world_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state != null:
		state.connected.connect(_on_state_connected)
		state.disconnected.connect(_on_state_disconnected)
	if client != null:
		client.transport_error.connect(func(msg: String) -> void:
			if _lobby_view != null:
				_lobby_view.set_sidecar_status("Bridge error: " + msg, false)
		)


func _boot_sidecar() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var start_res: Dictionary = client.start_sidecar()
	if not bool(start_res.get("ok", false)):
		_lobby_view.set_sidecar_status("Failed to start vrm-bridge: " + str(start_res.get("error", "unknown")), false)
		return

	_lobby_view.set_sidecar_status(
		"Sidecar ready (%s, PID %d)" % [str(start_res.get("addr", "")), int(start_res.get("pid", 0))],
		true
	)
	await _lobby_view.refresh_all()

	# Preload saved local VRM if active profile already has one
	var state := get_node_or_null("/root/AppState")
	if state != null:
		var prof: Dictionary = state.get_active_profile()
		var plain_hash := str(prof.get("avatarPlainHash", ""))
		if not plain_hash.is_empty() and world_ctrl != null:
			var fetched: Dictionary = await client.fetch_local_plain_avatar(plain_hash)
			if bool(fetched.get("ok", false)):
				world_ctrl.load_local_vrm_bytes(fetched["body"], str(prof.get("avatarFileName", "avatar.vrm")))


func _on_local_vrm_selected(bytes: PackedByteArray, file_name: String) -> void:
	if world_ctrl == null or bytes.is_empty():
		return
	world_ctrl.load_local_vrm_bytes(bytes, file_name)
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state != null and bool(state.get("session_connected")) and client != null:
		await client.upload_avatar(bytes, file_name)


func _on_state_connected(_welcome: Dictionary) -> void:
	_lobby_view.visible = false
	_in_world_hud.visible = true
	_in_world_hud.reset_for_session()
	_sync_input_suppression()

	# Restore/announce saved avatar to room automatically if profile has one and local controller doesn't yet
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client != null and state != null:
		var prof: Dictionary = state.get_active_profile()
		if not str(prof.get("avatarPlainHash", "")).is_empty() or not str(prof.get("avatarModelId", "")).is_empty():
			await client.restore_saved_avatar()
			if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
				if not world_ctrl.local_player.avatar_ctrl.has_vrm():
					var plain_hash := str(prof.get("avatarPlainHash", ""))
					if not plain_hash.is_empty():
						var fetched: Dictionary = await client.fetch_local_plain_avatar(plain_hash)
						if bool(fetched.get("ok", false)):
							world_ctrl.load_local_vrm_bytes(fetched["body"], str(prof.get("avatarFileName", "avatar.vrm")))


func _on_state_disconnected(reason: String) -> void:
	_in_world_hud.visible = false
	_lobby_view.visible = true
	_lobby_view.set_sidecar_status("Disconnected (%s)" % reason, true)
	_sync_input_suppression()


func _sync_input_suppression(_blocked: bool = false) -> void:
	if world_ctrl == null or world_ctrl.local_player == null:
		return
	var state := get_node_or_null("/root/AppState")
	var connected_now: bool = state != null and bool(state.get("session_connected"))
	var hud_blocks: bool = _in_world_hud != null and bool(_in_world_hud.is_input_blocking())
	var lobby_modal: bool = _lobby_view != null and _lobby_view.has_method("has_open_modal") and bool(_lobby_view.has_open_modal())
	world_ctrl.local_player.user_input_suppressed = (not connected_now) or hud_blocks or lobby_modal
