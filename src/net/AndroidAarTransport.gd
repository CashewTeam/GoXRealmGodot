extends "res://src/net/GoSidecarTransport.gd"

var _plugin: Object = null


func start(options: Dictionary = {}) -> Dictionary:
	if _running:
		return {"ok": true, "addr": _addr, "base_url": _base_url, "token": _token, "pid": -1}
	if not Engine.has_singleton("QuestBridge"):
		var missing := "APK 缺少 QuestBridge 插件，请使用 build-quest.ps1 构建"
		transport_error.emit(missing)
		return {"ok": false, "error": missing}

	_plugin = Engine.get_singleton("QuestBridge")
	var result: Variant = JSON.parse_string(_plugin.startBridge(OS.get_user_data_dir(), str(options.get("initial_name", ""))))
	var handshake: Dictionary = result if result is Dictionary else {}
	var addr := str(handshake.get("addr", ""))
	var token := str(handshake.get("token", ""))
	if not addr.begins_with("127.0.0.1:") or token.is_empty():
		var message := str(handshake.get("error", "QuestBridge 握手失败"))
		stop()
		transport_error.emit(message)
		return {"ok": false, "error": message}

	# The handshake PID belongs to the app itself. Never register it as a child process.
	return _connect_loopback(addr, token)


func is_running() -> bool:
	return _running


func stop() -> void:
	super.stop()
	if is_instance_valid(_plugin):
		_plugin.stopBridge()
		_plugin = null
