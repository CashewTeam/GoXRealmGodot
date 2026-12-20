class_name BridgeTransport
extends Node

const DEFAULT_HTTP_TIMEOUT_SEC := 15.0
const ASSET_DOWNLOAD_TIMEOUT_SEC := 600.0
const ASSET_UPLOAD_TIMEOUT_SEC := 600.0

signal transport_ready(base_url: String, token: String, pid: int)
signal transport_error(message: String)
signal ws_connected()
signal ws_disconnected(code: int, reason: String)
signal ws_text_received(text: String)
signal ws_binary_received(data: PackedByteArray)


func start(_options: Dictionary = {}) -> Dictionary:
	return {"ok": false, "error": "not implemented"}


func stop() -> void:
	pass


func is_running() -> bool:
	return false


func is_ws_connected() -> bool:
	return false


func get_pid() -> int:
	return -1


func get_base_url() -> String:
	return ""


func get_token() -> String:
	return ""


func request_json(
	_method: HTTPClient.Method,
	_path: String,
	_body_data: Variant = null,
	_extra_headers: PackedStringArray = PackedStringArray(),
	_timeout_sec: float = DEFAULT_HTTP_TIMEOUT_SEC
) -> Dictionary:
	return {"ok": false, "status": 0, "data": null, "raw_body": PackedByteArray(), "error": "not implemented"}


func request_raw(
	_method: HTTPClient.Method,
	_path: String,
	_raw_body: PackedByteArray = PackedByteArray(),
	_content_type: String = "application/octet-stream",
	_extra_headers: PackedStringArray = PackedStringArray(),
	_timeout_sec: float = DEFAULT_HTTP_TIMEOUT_SEC
) -> Dictionary:
	return {"ok": false, "status": 0, "body": PackedByteArray(), "error": "not implemented"}


func send_ws_text(_text: String) -> Error:
	return ERR_UNAVAILABLE


func send_ws_binary(_data: PackedByteArray) -> Error:
	return ERR_UNAVAILABLE
