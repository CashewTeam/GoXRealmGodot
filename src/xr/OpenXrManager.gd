class_name OpenXrManager
extends Node

signal xr_state_changed(active: bool)
signal passthrough_changed(enabled: bool)

const DEFAULT_REFRESH_RATE := 90.0
const MIN_REFRESH_RATE := 60.0
const MAX_REFRESH_RATE := 144.0
const DESKTOP_PHYSICS_TICKS := 60

const FORWARD_VALUE_FLAGS := [
	"--config", "-config",
	"--bot-config", "-bot-config",
	"--api-addr", "-api-addr",
	"--server", "-server",
	"--password", "-password",
	"--room", "-room",
]
const FORWARD_BOOL_FLAGS := [
	"--bot", "-bot", "--bot=true", "-bot=true",
]

var xr_interface: XRInterface = null
var xr_active: bool = false
var passthrough_enabled: bool = false
var runtime_name: String = ""
var system_name: String = ""
var display_refresh_rate: float = DEFAULT_REFRESH_RATE

var _saved_vsync_mode: DisplayServer.VSyncMode = DisplayServer.VSYNC_ENABLED
var _saved_physics_ticks: int = DESKTOP_PHYSICS_TICKS


static func _combined_cmdline(
	cmdline_args: PackedStringArray = OS.get_cmdline_args(),
	user_args: PackedStringArray = OS.get_cmdline_user_args()
) -> Array[String]:
	var all_args: Array[String] = []
	for a in cmdline_args:
		all_args.append(str(a))
	for a in user_args:
		all_args.append(str(a))
	return all_args


static func is_xr_mode_on_in_cmdline(args: PackedStringArray = OS.get_cmdline_args()) -> bool:
	var mode := ""
	var i := 0
	while i < args.size():
		var tok := str(args[i])
		if tok == "--xr-mode" and i + 1 < args.size():
			mode = str(args[i + 1]).strip_edges().to_lower()
			i += 2
			continue
		elif tok.begins_with("--xr-mode="):
			mode = tok.split("=", true, 1)[1].strip_edges().to_lower()
		i += 1
	return mode == "on"


static func has_cli_xr_flag(
	cmdline_args: PackedStringArray = OS.get_cmdline_args(),
	user_args: PackedStringArray = OS.get_cmdline_user_args()
) -> bool:
	for tok in _combined_cmdline(cmdline_args, user_args):
		var low := tok.strip_edges().to_lower()
		if low == "--xr" or low == "-xr" or low == "--openxr" or low == "-openxr" or low == "--xr=true" or low == "--openxr=true":
			return true
	return false


static func has_relaunched_flag(
	cmdline_args: PackedStringArray = OS.get_cmdline_args(),
	user_args: PackedStringArray = OS.get_cmdline_user_args()
) -> bool:
	for tok in _combined_cmdline(cmdline_args, user_args):
		if tok.strip_edges().to_lower() == "--xr-relaunched":
			return true
	return false


static func build_relaunch_args(
	enable_xr: bool,
	extra_args: Array[String] = [],
	cmdline_args: PackedStringArray = OS.get_cmdline_args(),
	user_args: PackedStringArray = OS.get_cmdline_user_args(),
	is_standalone: bool = OS.has_feature("standalone"),
	project_root: String = ProjectSettings.globalize_path("res://")
) -> PackedStringArray:
	var out: Array[String] = []

	if not is_standalone and not project_root.strip_edges().is_empty():
		out.append("--path")
		out.append(project_root.strip_edges())

	if enable_xr:
		out.append("--xr-mode")
		out.append("on")
		out.append("--xr")
		out.append("--xr-relaunched")
	else:
		out.append("--xr-mode")
		out.append("off")

	var extra_keys: Dictionary = {}
	for ex in extra_args:
		var s := str(ex).strip_edges()
		if s.is_empty():
			continue
		var k := s.split("=", true, 1)[0]
		extra_keys[k] = true

	var combined := _combined_cmdline(cmdline_args, user_args)
	var i := 0
	while i < combined.size():
		var tok := combined[i]
		var next_val := combined[i + 1] if (i + 1 < combined.size()) else ""

		var handled_val := false
		for f in FORWARD_VALUE_FLAGS:
			if tok == f and not next_val.is_empty():
				if not extra_keys.has(f):
					out.append(tok)
					out.append(next_val)
				i += 2
				handled_val = true
				break
			elif tok.begins_with(f + "="):
				if not extra_keys.has(f):
					out.append(tok)
				i += 1
				handled_val = true
				break
		if handled_val:
			continue

		if tok in FORWARD_BOOL_FLAGS:
			if not extra_keys.has(tok):
				out.append(tok)
		i += 1

	for ex in extra_args:
		var s := str(ex).strip_edges()
		if not s.is_empty() and not out.has(s):
			out.append(s)

	return PackedStringArray(out)


func can_start_in_process() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	var iface := xr_interface if xr_interface != null else XRServer.find_interface("OpenXR")
	if iface == null:
		return false
	if iface.is_initialized():
		return true
	if bool(ProjectSettings.get_setting_with_override("xr/openxr/enabled")):
		return true
	return is_xr_mode_on_in_cmdline()


func relaunch_with_xr_mode(enable_xr: bool, extra_args: Array[String] = []) -> int:
	if OS.has_feature("quest"):
		return -1
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.has_method("stop_sidecar"):
		client.stop_sidecar()
	var launch_args := build_relaunch_args(enable_xr, extra_args)
	return OS.create_instance(launch_args)


func start_xr(viewport: Viewport, enable_passthrough: bool = false) -> Dictionary:
	if viewport == null:
		return {"ok": false, "error": "Viewport is null"}

	xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface == null:
		return {"ok": false, "error": "OpenXRInterface not available"}

	if DisplayServer.get_name() != "headless":
		_saved_vsync_mode = DisplayServer.window_get_vsync_mode()
	_saved_physics_ticks = Engine.physics_ticks_per_second

	if not xr_interface.is_initialized():
		if not xr_interface.initialize():
			if OS.has_feature("quest"):
				return {"ok": false, "error": "Quest OpenXR runtime unavailable"}
			return {"ok": false, "error": "OpenXRInterface.initialize() failed (ensure HMD/SteamVR runtime is active and launched with --xr-mode on)"}

	XRServer.primary_interface = xr_interface
	viewport.use_xr = true

	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

	var rate := 72.0 if OS.has_feature("quest") else DEFAULT_REFRESH_RATE
	if xr_interface.has_method("get_display_refresh_rate"):
		var queried := float(xr_interface.call("get_display_refresh_rate"))
		if not is_nan(queried) and queried >= 50.0 and queried <= 240.0:
			rate = queried
	_sync_display_rate(rate)
	if OS.has_feature("quest"):
		var xr := xr_interface as OpenXRInterface
		if not xr.refresh_rate_changed.is_connected(_sync_display_rate):
			xr.refresh_rate_changed.connect(_sync_display_rate)

	var info: Dictionary = xr_interface.get_system_info()
	runtime_name = str(info.get("XRRuntimeName", xr_interface.get_name()))
	system_name = str(info.get("XRSystemName", ""))

	if enable_passthrough:
		set_passthrough(true)
	else:
		set_passthrough(false)

	var state := get_node_or_null("/root/AppState")
	if state != null:
		state.local_client_type = 1

	xr_active = true
	xr_state_changed.emit(true)

	return {
		"ok": true,
		"runtime_name": runtime_name,
		"system_name": system_name,
		"refresh_rate": display_refresh_rate,
		"passthrough": passthrough_enabled,
	}


func _sync_display_rate(rate: float) -> void:
	if not is_finite(rate) or rate <= 0.0:
		return
	display_refresh_rate = clampf(rate, MIN_REFRESH_RATE, MAX_REFRESH_RATE)
	Engine.physics_ticks_per_second = roundi(display_refresh_rate)
	if OS.has_feature("quest"):
		print("[Quest] Display refresh rate ", display_refresh_rate, " Hz")


func set_quest_max_fps(max_fps: int) -> void:
	var xr := xr_interface as OpenXRInterface
	if not xr_active or xr == null:
		return
	# Let OpenXR pace rendering. The runtime confirms a change asynchronously.
	var rates := xr.get_available_display_refresh_rates()
	var target := 0.0
	for rate: float in rates:
		if roundi(rate) <= max_fps:
			target = maxf(target, rate)
	var current := xr.display_refresh_rate
	if not is_equal_approx(current, display_refresh_rate):
		_sync_display_rate(current)
	print("[Quest] Max FPS ", max_fps, ", available Hz ", rates, ", current Hz ", current)
	# At focus the compositor can still report the system's 90 Hz while
	# queuing the app default of 72 Hz. Always submit the user's preference.
	if target > 0.0:
		xr.display_refresh_rate = target


func stop_xr(viewport: Viewport) -> void:
	if passthrough_enabled:
		set_passthrough(false)

	if viewport != null:
		viewport.use_xr = false

	if xr_interface == null:
		xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface != null and xr_interface.is_initialized():
		var xr := xr_interface as OpenXRInterface
		if xr != null and xr.refresh_rate_changed.is_connected(_sync_display_rate):
			xr.refresh_rate_changed.disconnect(_sync_display_rate)
		xr_interface.uninitialize()

	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)

	Engine.physics_ticks_per_second = DESKTOP_PHYSICS_TICKS

	var state := get_node_or_null("/root/AppState")
	if state != null:
		state.local_client_type = 2

	xr_active = false
	xr_state_changed.emit(false)


func is_passthrough_supported() -> bool:
	var iface := xr_interface if xr_interface != null else XRServer.find_interface("OpenXR")
	if iface == null or not iface.is_initialized():
		return false
	var modes: Array = iface.get_supported_environment_blend_modes()
	return (XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in modes) or (not OS.has_feature("quest") and iface.is_passthrough_supported())


func set_passthrough(enabled: bool) -> bool:
	var iface := xr_interface if xr_interface != null else XRServer.find_interface("OpenXR")
	if iface == null or not iface.is_initialized():
		if not enabled and passthrough_enabled:
			passthrough_enabled = false
			passthrough_changed.emit(false)
		return not enabled

	if enabled:
		if not is_passthrough_supported():
			if OS.has_feature("quest"):
				push_warning("Quest passthrough unavailable, keeping the virtual background.")
			return false
		if XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in iface.get_supported_environment_blend_modes():
			iface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
			if iface.environment_blend_mode != XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND:
				return false
		elif not iface.start_passthrough():
			return false
		passthrough_enabled = true
		passthrough_changed.emit(true)
		return true

	if not OS.has_feature("quest") and iface.is_passthrough_enabled():
		iface.stop_passthrough()
	iface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	passthrough_enabled = false
	passthrough_changed.emit(false)
	return true


func get_runtime_status() -> Dictionary:
	var iface := xr_interface if xr_interface != null else XRServer.find_interface("OpenXR")
	var initialized := iface != null and iface.is_initialized()
	if initialized and runtime_name.is_empty():
		var info: Dictionary = iface.get_system_info()
		runtime_name = str(info.get("XRRuntimeName", iface.get_name()))
		system_name = str(info.get("XRSystemName", ""))
	return {
		"xr_active": xr_active,
		"can_start_in_process": can_start_in_process(),
		"initialized": initialized,
		"runtime_name": runtime_name,
		"system_name": system_name,
		"refresh_rate": display_refresh_rate,
		"passthrough_supported": is_passthrough_supported(),
		"passthrough_enabled": passthrough_enabled,
	}
