extends Node

signal connected(welcome: Dictionary)
signal disconnected(reason: String)
signal profiles_updated(store: Dictionary)
signal embedded_status_updated(status: Dictionary)
signal rooms_updated(rooms: Array)
signal players_changed()
signal player_joined(player: Dictionary)
signal player_left(player_id: int, reason: String)
signal avatar_updated(ev: Dictionary)
signal room_switched(ev: Dictionary)
signal seat_updated(ev: Dictionary)
signal room_layout_updated(ev: Dictionary)
signal room_world_updated(ev: Dictionary)
signal xr_world_sync_received(ev: Dictionary)
signal player_role_updated(ev: Dictionary)
signal chat_received(msg: Dictionary)
signal server_error(ev: Dictionary)
signal pong_received(rtt_ms: int)
signal status_message(text: String)
signal local_avatar_changed(plain_hash: String)
signal camera_mode_changed(mode: String)

var session_connected: bool = false
var server_addr: String = ""
var local_player_id: int = 0
var local_uuid: String = ""
var local_name: String = "DesktopUser"
var local_is_admin: bool = false
var local_seat_index: int = 0

var room_id: int = 0
var room_name: String = ""
var room_layout_type: int = 0
var room_round_radius: float = 1.125
var room_world_type: String = "default"
var room_world_asset_hash: String = ""
var room_world_owner_player_id: int = 0

var players: Dictionary = {} # int player_id -> Dictionary PlayerState
var rooms: Array = []
var profile_store: Dictionary = {}
var embedded_status: Dictionary = {}
var rtt_ms: int = -1
var camera_mode: String = "third"
var avatar_bytes_cache: Dictionary = {} # String cache_key -> PackedByteArray


func apply_profile_store(store: Variant) -> void:
	if typeof(store) != TYPE_DICTIONARY:
		return
	profile_store = store
	var prefs: Variant = profile_store.get("preferences", {})
	if typeof(prefs) == TYPE_DICTIONARY:
		var mode := str(prefs.get("cameraMode", "third"))
		if mode == "first" or mode == "third":
			if camera_mode != mode:
				camera_mode = mode
				camera_mode_changed.emit(camera_mode)
	profiles_updated.emit(profile_store)


func apply_embedded_status(status: Variant) -> void:
	if typeof(status) != TYPE_DICTIONARY:
		return
	embedded_status = status
	embedded_status_updated.emit(embedded_status)


func apply_welcome(welcome: Dictionary, addr: String = "") -> void:
	session_connected = true
	if not addr.is_empty():
		server_addr = addr
	local_player_id = int(welcome.get("playerId", 0))
	room_id = int(welcome.get("roomId", 0))
	room_name = str(welcome.get("roomName", ""))
	room_layout_type = int(welcome.get("roomLayoutType", 0))
	room_round_radius = float(welcome.get("roomRoundRadius", 1.125))
	room_world_type = str(welcome.get("roomWorldType", "default"))
	room_world_asset_hash = str(welcome.get("roomWorldAssetHash", ""))
	room_world_owner_player_id = int(welcome.get("roomWorldOwnerPlayerId", 0))
	local_is_admin = bool(welcome.get("isAdmin", false))
	local_seat_index = int(welcome.get("seatIndex", 0))

	players.clear()
	var plist: Variant = welcome.get("players", [])
	if typeof(plist) == TYPE_ARRAY:
		for p in plist:
			if typeof(p) == TYPE_DICTIONARY:
				var pid := int(p.get("playerId", 0))
				if pid > 0:
					players[pid] = p.duplicate(true)
					if pid == local_player_id:
						local_name = str(p.get("name", local_name))
						local_uuid = str(p.get("uuid", local_uuid))
						local_is_admin = bool(p.get("isAdmin", local_is_admin))
						local_seat_index = int(p.get("seatIndex", local_seat_index))

	var rlist: Variant = welcome.get("rooms", null)
	if typeof(rlist) == TYPE_ARRAY:
		rooms = rlist.duplicate(true)
		rooms_updated.emit(rooms)

	connected.emit(welcome)
	players_changed.emit()


func clear_session(reason: String = "disconnected") -> void:
	var was_connected := session_connected
	session_connected = false
	local_player_id = 0
	local_is_admin = false
	local_seat_index = 0
	room_id = 0
	room_name = ""
	room_layout_type = 0
	room_round_radius = 1.125
	room_world_type = "default"
	room_world_asset_hash = ""
	room_world_owner_player_id = 0
	rtt_ms = -1
	players.clear()
	players_changed.emit()
	if was_connected or not reason.is_empty():
		disconnected.emit(reason)


func get_active_profile() -> Dictionary:
	var active_uuid := str(profile_store.get("activeUuid", ""))
	var plist: Variant = profile_store.get("profiles", [])
	if typeof(plist) == TYPE_ARRAY:
		for p in plist:
			if typeof(p) == TYPE_DICTIONARY and str(p.get("uuid", "")) == active_uuid:
				return p
		if plist.size() > 0 and typeof(plist[0]) == TYPE_DICTIONARY:
			return plist[0]
	return {}


func get_selected_model() -> Dictionary:
	var selected_id := str(profile_store.get("selectedModelId", ""))
	var mlist: Variant = profile_store.get("models", [])
	if typeof(mlist) == TYPE_ARRAY:
		for m in mlist:
			if typeof(m) == TYPE_DICTIONARY and str(m.get("id", "")) == selected_id:
				return m
	return {}


func on_ws_player_join(player: Dictionary) -> void:
	var pid := int(player.get("playerId", 0))
	if pid <= 0:
		return
	players[pid] = player.duplicate(true)
	if pid == local_player_id:
		local_seat_index = int(player.get("seatIndex", local_seat_index))
		local_is_admin = bool(player.get("isAdmin", local_is_admin))
	player_joined.emit(player)
	players_changed.emit()


func on_ws_player_leave(pid: int, reason: String) -> void:
	players.erase(pid)
	player_left.emit(pid, reason)
	players_changed.emit()


func on_ws_avatar_updated(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	if pid > 0 and players.has(pid):
		var p: Dictionary = players[pid]
		p["avatarHash"] = str(ev.get("avatarHash", ""))
		p["avatarEncrypted"] = bool(ev.get("encrypted", ev.get("avatarEncrypted", false)))
		p["avatarKeyId"] = str(ev.get("avatarKeyId", ""))
		p["avatarIv"] = str(ev.get("iv", ev.get("avatarIv", "")))
		p["avatarFileName"] = str(ev.get("fileName", ""))
		p["avatarSize"] = int(ev.get("fileSize", 0))
		players[pid] = p
	avatar_updated.emit(ev)
	players_changed.emit()


func on_ws_room_switched(ev: Dictionary) -> void:
	room_id = int(ev.get("roomId", room_id))
	room_name = str(ev.get("roomName", room_name))
	room_layout_type = int(ev.get("roomLayoutType", room_layout_type))
	room_round_radius = float(ev.get("roomRoundRadius", room_round_radius))
	room_world_type = str(ev.get("roomWorldType", "default"))
	room_world_asset_hash = str(ev.get("roomWorldAssetHash", ""))
	room_world_owner_player_id = int(ev.get("roomWorldOwnerPlayerId", 0))
	players.clear()
	var plist: Variant = ev.get("players", [])
	if typeof(plist) == TYPE_ARRAY:
		for p in plist:
			if typeof(p) == TYPE_DICTIONARY:
				var pid := int(p.get("playerId", 0))
				if pid > 0:
					players[pid] = p.duplicate(true)
					if pid == local_player_id:
						local_seat_index = int(p.get("seatIndex", 0))
						local_is_admin = bool(p.get("isAdmin", local_is_admin))
	room_switched.emit(ev)
	players_changed.emit()


func on_ws_seat_updated(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	var seat_idx := int(ev.get("seatIndex", 0))
	if pid > 0 and players.has(pid):
		var p: Dictionary = players[pid]
		p["seatIndex"] = seat_idx
		players[pid] = p
	if pid == local_player_id:
		local_seat_index = seat_idx
	seat_updated.emit(ev)
	players_changed.emit()


func on_ws_room_layout_updated(ev: Dictionary) -> void:
	var rid := int(ev.get("roomId", -1))
	if rid == -1 or rid == room_id:
		room_layout_type = int(ev.get("layoutType", ev.get("roomLayoutType", room_layout_type)))
		if ev.has("roundRadius") or ev.has("roomRoundRadius"):
			room_round_radius = float(ev.get("roundRadius", ev.get("roomRoundRadius", room_round_radius)))
	room_layout_updated.emit(ev)


func on_ws_room_world_updated(ev: Dictionary) -> void:
	var rid := int(ev.get("roomId", -1))
	if rid == -1 or rid == room_id:
		room_world_type = str(ev.get("worldType", room_world_type))
		room_world_asset_hash = str(ev.get("worldAssetHash", room_world_asset_hash))
		room_world_owner_player_id = int(ev.get("ownerPlayerId", 0))
	room_world_updated.emit(ev)


func on_ws_player_role_updated(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	var admin := bool(ev.get("isAdmin", false))
	if pid > 0 and players.has(pid):
		var p: Dictionary = players[pid]
		p["isAdmin"] = admin
		players[pid] = p
	if pid == local_player_id:
		local_is_admin = admin
	player_role_updated.emit(ev)
	players_changed.emit()


func set_camera_mode_local(mode: String) -> void:
	var norm := "first" if mode == "first" else "third"
	if camera_mode != norm:
		camera_mode = norm
		camera_mode_changed.emit(camera_mode)
