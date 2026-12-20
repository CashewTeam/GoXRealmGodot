class_name NativeWebViewAdapter
extends RefCounted

## Unified cross-platform WebView adapter interface & platform factory.
## - Android/Quest: calls QuestBridge GodotPlugin singleton (Android WebView on OpenXR Surface)
## - Windows/macOS: wraps GoxWebView GDExtension (WebView2 / WKWebView -> ImageTexture)
## - Fallback/Headless: StubWebViewAdapter for tests and environments without native binaries

const MEDIA_BRIDGE_JS_PATH: String = "res://src/browser/browser_media_bridge.js"

# One wheel detent scrolls roughly 100 CSS pixels in WebView2.
const WHEEL_PIXELS_PER_NOTCH := 100.0

const POINTER_MOVE: int = 0
const POINTER_DOWN: int = 1
const POINTER_UP: int = 2
const POINTER_WHEEL: int = 3
const POINTER_CANCEL: int = 4

const BUTTON_NONE: int = 0
const BUTTON_LEFT: int = 1
const BUTTON_RIGHT: int = 2
const BUTTON_MIDDLE: int = 3

signal url_changed(url: String)
signal title_changed(title: String)
signal nav_state_changed(can_back: bool, can_fwd: bool, loading: bool)
signal media_state_changed(state: Dictionary)
signal texture_updated(tex: Texture2D)
signal text_input_focus_changed(focused: bool)
signal surface_ready()
signal surface_error(message: String)

static var _cached_bridge_js: String = ""

var _width: int = 1280
var _height: int = 720
var _local_volume: float = 0.7
var _current_url: String = ""
var _current_title: String = ""
var _can_go_back: bool = false
var _can_go_forward: bool = false
var _loading: bool = false
var _disposed: bool = false
var _web_text_input_focused: bool = false
var _windowed_playback := false


static func create_for_platform() -> NativeWebViewAdapter:
	if (OS.get_name() == "Android" or OS.has_feature("quest")) and Engine.has_singleton("QuestBridge"):
		return AndroidWebViewAdapter.new()
	if DisplayServer.get_name() != "headless" and ClassDB.class_exists(&"GoxWebView"):
		return GdExtWebViewAdapter.new()
	return StubWebViewAdapter.new()


static func load_media_bridge_js() -> String:
	if not _cached_bridge_js.is_empty():
		return _cached_bridge_js
	if FileAccess.file_exists(MEDIA_BRIDGE_JS_PATH):
		var f := FileAccess.open(MEDIA_BRIDGE_JS_PATH, FileAccess.READ)
		if f != null:
			_cached_bridge_js = f.get_as_text()
			f.close()
	return _cached_bridge_js


func initialize(width: int, height: int) -> bool:
	_width = maxi(64, width)
	_height = maxi(64, height)
	_disposed = false
	return false


func resize(width: int, height: int) -> void:
	_width = maxi(64, width)
	_height = maxi(64, height)


func load_url(url: String) -> void:
	_current_url = url
	_set_web_text_input_focused(false)


func go_back() -> void:
	pass


func go_forward() -> void:
	pass


func reload() -> void:
	pass


func eval_js(_script: String) -> void:
	pass


func set_local_volume(vol01: float) -> void:
	_local_volume = clampf(vol01, 0.0, 1.0)
	eval_js("if(window.__goxBrowser){window.__goxBrowser.setLocalVolume(%.4f);}" % _local_volume)


func apply_media_play_state(playing: bool) -> void:
	eval_js("if(window.__goxBrowser){window.__goxBrowser.setPlaying(%s);}" % ("true" if playing else "false"))


func set_windowed_playback(enabled: bool) -> void:
	_windowed_playback = enabled
	eval_js("window.__goxBrowser?.setWindowedPlayback(%s)" % ("true" if enabled else "false"))


func apply_media_seek(position_sec: float) -> void:
	eval_js("if(window.__goxBrowser){window.__goxBrowser.seekTo(%.3f);}" % maxf(0.0, position_sec))


func blur_active_input() -> void:
	_set_web_text_input_focused(false)
	eval_js("if(window.__goxBrowser&&window.__goxBrowser.blurActiveInput){window.__goxBrowser.blurActiveInput();}")


func _set_web_text_input_focused(focused: bool) -> void:
	if _web_text_input_focused != focused:
		_web_text_input_focused = focused
		text_input_focus_changed.emit(focused)


func inject_media_bridge() -> void:
	var js := load_media_bridge_js()
	if not js.is_empty():
		eval_js(js)
	eval_js("if(window.__goxBrowser){window.__goxBrowser.setLocalVolume(%.4f);}" % _local_volume)
	if _windowed_playback:
		set_windowed_playback(true)


func inject_pointer(_kind: int, _x_px: float, _y_px: float, _button: int = BUTTON_NONE, _wheel_y: float = 0.0) -> void:
	pass


func inject_scroll(pixel: Vector2, delta: Vector2) -> void:
	inject_pointer(POINTER_WHEEL, pixel.x, pixel.y, BUTTON_NONE, -delta.y / WHEEL_PIXELS_PER_NOTCH)


func inject_key(_keycode: int, _unicode: int, _pressed: bool) -> void:
	pass


func attach_android_surface(_surface: Variant) -> bool:
	return false


func poll_frame() -> void:
	pass


func get_texture() -> Texture2D:
	return null


func get_backend_name() -> String:
	return "base"


func is_ready() -> bool:
	return false


func get_current_url() -> String:
	return _current_url


func get_current_title() -> String:
	return _current_title


func dispose() -> void:
	_disposed = true
	_set_web_text_input_focused(false)


func _handle_web_message_json(payload: String) -> void:
	if payload.is_empty():
		return
	var parsed: Variant = JSON.parse_string(payload)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var msg: Dictionary = parsed
	var msg_type := str(msg.get("type", "media_state"))
	match msg_type:
		"surface_ready":
			surface_ready.emit()
		"surface_error":
			surface_error.emit(str(msg.get("message", "Android WebView 初始化失败")))
		"text_focus":
			_set_web_text_input_focused(bool(msg.get("focused", false)))
		"media_state":
			if msg.has("textInputFocused"):
				_set_web_text_input_focused(bool(msg.get("textInputFocused", false)))
			var u := str(msg.get("url", ""))
			if not u.is_empty() and u != _current_url:
				_current_url = u
				url_changed.emit(u)
			var t := str(msg.get("title", ""))
			if not t.is_empty() and t != _current_title:
				_current_title = t
				title_changed.emit(t)
			media_state_changed.emit(msg)
		"url_changed":
			var nu := str(msg.get("url", ""))
			if not nu.is_empty():
				_current_url = nu
				url_changed.emit(nu)
		"title_changed":
			var nt := str(msg.get("title", ""))
			_current_title = nt
			title_changed.emit(nt)
		"nav_state":
			_can_go_back = bool(msg.get("canBack", _can_go_back))
			_can_go_forward = bool(msg.get("canForward", _can_go_forward))
			_loading = bool(msg.get("loading", _loading))
			nav_state_changed.emit(_can_go_back, _can_go_forward, _loading)
			if not _loading:
				inject_media_bridge()
		"page_finished":
			var fu := str(msg.get("url", ""))
			if not fu.is_empty() and fu != _current_url:
				_current_url = fu
				url_changed.emit(fu)
			var ft := str(msg.get("title", ""))
			if not ft.is_empty() and ft != _current_title:
				_current_title = ft
				title_changed.emit(ft)
			_can_go_back = bool(msg.get("canBack", _can_go_back))
			_can_go_forward = bool(msg.get("canForward", _can_go_forward))
			_loading = false
			nav_state_changed.emit(_can_go_back, _can_go_forward, false)
			inject_media_bridge()


class AndroidWebViewAdapter extends NativeWebViewAdapter:
	var _bridge: Object = null
	var _surface_attached: bool = false
	var _pending_url: String = ""
	var _initialized: bool = false

	func get_backend_name() -> String:
		return "android_webview"

	func is_ready() -> bool:
		return _initialized and _surface_attached and not _disposed

	func initialize(width: int, height: int) -> bool:
		super.initialize(width, height)
		if not Engine.has_singleton("QuestBridge"):
			return false
		_bridge = Engine.get_singleton("QuestBridge")
		if _bridge == null:
			return false
		if _bridge.has_signal("browser_event") and not _bridge.is_connected("browser_event", _on_browser_event):
			_bridge.connect("browser_event", _on_browser_event)
		_initialized = true
		return true

	func attach_android_surface(surface: Variant) -> bool:
		if _bridge == null or surface == null or _disposed:
			return false
		# GodotPlugin (@UsedByGodot) cannot accept JavaObject/Surface parameters;
		# invoke QuestBridge.attachBrowserSurface(Surface, int, int) via JavaClassWrapper.
		var bridge_cls: Variant = JavaClassWrapper.wrap("com.cashewteam.goxrealm.QuestBridge")
		if bridge_cls == null:
			push_error("[QuestBrowser] JavaClassWrapper.wrap(com.cashewteam.goxrealm.QuestBridge) returned null")
			return false
		var ok := bool(bridge_cls.attachBrowserSurface(surface, _width, _height))
		var exc: Variant = JavaClassWrapper.get_exception()
		if exc != null:
			push_error("[QuestBrowser] attachBrowserSurface Java exception: %s" % str(exc))
			return false
		if not ok:
			push_error("[QuestBrowser] attachBrowserSurface returned false (%dx%d)" % [_width, _height])
			return false
		print("[QuestBrowser] attachBrowserSurface succeeded (%dx%d)" % [_width, _height])
		_surface_attached = true
		if not _pending_url.is_empty():
			var target := _pending_url
			_pending_url = ""
			load_url(target)
		return true

	func load_url(url: String) -> void:
		super.load_url(url)
		if _bridge == null or _disposed:
			return
		if not _surface_attached:
			_pending_url = url
			return
		# QuestBridge dispatches @UsedByGodot calls dynamically. has_method() returns
		# false even for registered methods, including browserLoadUrl.
		_bridge.browserLoadUrl(url)

	func go_back() -> void:
		if is_ready():
			_bridge.browserGoBack()

	func go_forward() -> void:
		if is_ready():
			_bridge.browserGoForward()

	func reload() -> void:
		if is_ready():
			_bridge.browserReload()

	func eval_js(script: String) -> void:
		if is_ready():
			_bridge.browserEvalJs(script)

	func inject_pointer(kind: int, x_px: float, y_px: float, button: int = BUTTON_NONE, wheel_y: float = 0.0) -> void:
		if is_ready():
			_bridge.browserInjectPointer(kind, x_px, y_px, button, wheel_y)

	func inject_key(keycode: int, unicode: int, pressed: bool) -> void:
		if is_ready():
			_bridge.browserInjectKey(keycode, unicode, pressed)

	func fling_scroll(velocity_y: float) -> void:
		if is_ready():
			_bridge.browserFlingScroll(velocity_y)

	func dispose() -> void:
		if _bridge != null:
			if _bridge.has_signal("browser_event") and _bridge.is_connected("browser_event", _on_browser_event):
				_bridge.disconnect("browser_event", _on_browser_event)
			if _surface_attached:
				_bridge.browserDestroy()
		_surface_attached = false
		_initialized = false
		_pending_url = ""
		_bridge = null
		super.dispose()

	func _on_browser_event(json_str: String) -> void:
		if not _disposed:
			_handle_web_message_json(json_str)


class GdExtWebViewAdapter extends NativeWebViewAdapter:
	var _native: Object = null
	var _ready_flag: bool = false
	var _last_texture: Texture2D = null
	var _last_bridge_url: String = ""

	func get_backend_name() -> String:
		return "gdext_webview"

	func is_ready() -> bool:
		return _ready_flag and _native != null and not _disposed

	func initialize(width: int, height: int) -> bool:
		super.initialize(width, height)
		if not ClassDB.class_exists(&"GoxWebView"):
			return false
		_native = ClassDB.instantiate(&"GoxWebView")
		if _native == null:
			return false
		if _native.has_signal("url_changed"):
			_native.connect("url_changed", _on_native_url_changed)
		if _native.has_signal("title_changed"):
			_native.connect("title_changed", _on_native_title_changed)
		if _native.has_signal("nav_state_changed"):
			_native.connect("nav_state_changed", _on_native_nav_state_changed)
		if _native.has_signal("web_message_received"):
			_native.connect("web_message_received", _on_native_web_message)
		_ready_flag = bool(_native.call("initialize", _width, _height))
		return _ready_flag

	func resize(width: int, height: int) -> void:
		super.resize(width, height)
		if is_ready():
			_native.call("resize", _width, _height)

	func load_url(url: String) -> void:
		super.load_url(url)
		if is_ready():
			_native.call("load_url", url)

	func go_back() -> void:
		if is_ready():
			_native.call("go_back")

	func go_forward() -> void:
		if is_ready():
			_native.call("go_forward")

	func reload() -> void:
		if is_ready():
			_native.call("reload")

	func eval_js(script: String) -> void:
		if is_ready():
			_native.call("eval_js", script)

	func inject_pointer(kind: int, x_px: float, y_px: float, button: int = BUTTON_NONE, wheel_y: float = 0.0) -> void:
		if is_ready():
			_native.call("inject_pointer", kind, x_px, y_px, button, wheel_y)

	func inject_scroll(pixel: Vector2, delta: Vector2) -> void:
		if OS.has_feature("macos") and is_ready():
			_native.call("inject_scroll", pixel.x, pixel.y, delta.x, delta.y)
		else:
			super.inject_scroll(pixel, delta)

	func inject_key(keycode: int, unicode: int, pressed: bool) -> void:
		if is_ready():
			_native.call("inject_key", keycode, unicode, pressed)

	func poll_frame() -> void:
		if not is_ready():
			return
		var updated := bool(_native.call("poll_frame"))
		var was_null := (_last_texture == null)
		if updated or was_null:
			var tex: Variant = _native.call("get_texture")
			if tex is Texture2D:
				_last_texture = tex as Texture2D
				if updated or was_null:
					texture_updated.emit(_last_texture)

	func get_texture() -> Texture2D:
		if _last_texture != null:
			return _last_texture
		if is_ready():
			var tex: Variant = _native.call("get_texture")
			if tex is Texture2D:
				_last_texture = tex as Texture2D
		return _last_texture

	func dispose() -> void:
		if _native != null:
			if _native.has_method("dispose"):
				_native.call("dispose")
			_native = null
		_ready_flag = false
		_last_texture = null
		_last_bridge_url = ""
		super.dispose()

	func _on_native_url_changed(url: String) -> void:
		var changed := (_current_url != url)
		_current_url = url
		url_changed.emit(url)
		if changed and (url.begins_with("http://") or url.begins_with("https://")):
			_last_bridge_url = url
			inject_media_bridge()

	func _on_native_title_changed(title: String) -> void:
		_current_title = title
		title_changed.emit(title)

	func _on_native_nav_state_changed(can_back: bool, can_fwd: bool, loading: bool) -> void:
		var finished := _loading and not loading
		_can_go_back = can_back
		_can_go_forward = can_fwd
		_loading = loading
		nav_state_changed.emit(can_back, can_fwd, loading)
		if finished or (not loading and not _current_url.is_empty() and _last_bridge_url != _current_url):
			_last_bridge_url = _current_url
			inject_media_bridge()

	func _on_native_web_message(payload: String) -> void:
		if not _disposed:
			_handle_web_message_json(payload)


class StubWebViewAdapter extends NativeWebViewAdapter:
	var _history: Array[String] = []
	var _history_idx: int = -1
	var _eval_log: Array[String] = []
	var _pointer_log: Array[Dictionary] = []
	var _key_log: Array[Dictionary] = []
	var _ready_flag: bool = false

	func get_backend_name() -> String:
		return "stub"

	func is_ready() -> bool:
		return _ready_flag and not _disposed

	func initialize(width: int, height: int) -> bool:
		super.initialize(width, height)
		_ready_flag = true
		return true

	func load_url(url: String) -> void:
		super.load_url(url)
		if _history_idx < _history.size() - 1:
			_history = _history.slice(0, _history_idx + 1)
		_history.append(url)
		_history_idx = _history.size() - 1
		url_changed.emit(url)
		_emit_nav()

	func go_back() -> void:
		if _history_idx > 0:
			_history_idx -= 1
			_current_url = _history[_history_idx]
			url_changed.emit(_current_url)
			_emit_nav()

	func go_forward() -> void:
		if _history_idx >= 0 and _history_idx < _history.size() - 1:
			_history_idx += 1
			_current_url = _history[_history_idx]
			url_changed.emit(_current_url)
			_emit_nav()

	func reload() -> void:
		if not _current_url.is_empty():
			url_changed.emit(_current_url)
			_emit_nav()

	func eval_js(script: String) -> void:
		_eval_log.append(script)

	func inject_pointer(kind: int, x_px: float, y_px: float, button: int = BUTTON_NONE, wheel_y: float = 0.0) -> void:
		_pointer_log.append({
			"kind": kind,
			"x": x_px,
			"y": y_px,
			"button": button,
			"wheel_y": wheel_y,
		})

	func inject_key(keycode: int, unicode: int, pressed: bool) -> void:
		_key_log.append({
			"keycode": keycode,
			"unicode": unicode,
			"pressed": pressed,
		})

	func simulate_web_message(payload: String) -> void:
		_handle_web_message_json(payload)

	func get_eval_log() -> Array[String]:
		return _eval_log

	func get_pointer_log() -> Array[Dictionary]:
		return _pointer_log

	func get_key_log() -> Array[Dictionary]:
		return _key_log

	func _emit_nav() -> void:
		_can_go_back = _history_idx > 0
		_can_go_forward = _history_idx >= 0 and _history_idx < _history.size() - 1
		_loading = false
		nav_state_changed.emit(_can_go_back, _can_go_forward, false)
