extends Node

const WORLD_TYPE_DEFAULT: int = 0
const WORLD_TYPE_XR: int = 1
const WORLD_TYPE_USD: int = 2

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
signal xr_world_stats_updated()
signal player_role_updated(ev: Dictionary)
signal chat_received(msg: Dictionary)
signal player_photo_received(photo: Dictionary)
signal player_status_received(ev: Dictionary)
signal server_error(ev: Dictionary)
signal pong_received(rtt_ms: int)
signal status_message(text: String)
signal local_avatar_changed(plain_hash: String)
signal camera_mode_changed(mode: String)
signal bot_status_updated(status: Dictionary)
signal bot_move_input_received(input: Dictionary)
signal bot_voice_rms_received(rms: float, speaking: bool)
signal bot_asr_transcript_received(tr: Dictionary)
signal bot_asr_partial_received(p: Dictionary)
signal bot_asr_rms_received(ev: Dictionary)

var session_connected: bool = false
var server_addr: String = ""
var local_player_id: int = 0
var local_uuid: String = ""
var local_name: String = "DesktopUser"
var local_client_type: int = 2
var local_is_admin: bool = false
var local_seat_index: int = 0
var local_spawn_transform: Dictionary = {}

var room_id: int = 0
var room_name: String = ""
var room_layout_type: int = 0
var room_round_radius: float = 1.125
var room_world_type: int = WORLD_TYPE_DEFAULT
var room_world_asset_hash: String = ""
var room_world_owner_player_id: int = 0
var room_world_owner_name: String = ""
var room_world_epoch: int = 0
var world_subscribed: bool = true
var xr_mesh_chunk_count: int = 0
var xr_mesh_expected_count: int = 0
var room_max_players: int = 7

var players: Dictionary = {} # int player_id -> Dictionary PlayerState
var rooms: Array = []
var profile_store: Dictionary = {}
var embedded_status: Dictionary = {}
var rtt_ms: int = -1
var camera_mode: String = "third"
var avatar_bytes_cache: Dictionary = {} # String cache_key -> PackedByteArray

var bot_status: Dictionary = {}
var bot_edition: String = "sidecar"
var bot_active: bool = false
var bot_manual_takeover: bool = false
var bot_config: Dictionary = {}
var bot_asr_status: Dictionary = {}


static func normalize_world_type(val: Variant) -> int:
	if typeof(val) == TYPE_STRING:
		var s := str(val).strip_edges().to_lower()
		if s == "xr" or s == "1":
			return WORLD_TYPE_XR
		if s == "usd" or s == "2":
			return WORLD_TYPE_USD
		return WORLD_TYPE_DEFAULT
	var iv := int(val)
	if iv == WORLD_TYPE_XR:
		return WORLD_TYPE_XR
	if iv == WORLD_TYPE_USD:
		return WORLD_TYPE_USD
	return WORLD_TYPE_DEFAULT


static func parse_protocol_transform(tf_val: Variant) -> Dictionary:
	if typeof(tf_val) != TYPE_DICTIONARY:
		return {}
	var tf: Dictionary = tf_val
	var pos_arr: Variant = tf.get("pos", null)
	var rot_arr: Variant = tf.get("rot", null)
	if typeof(pos_arr) != TYPE_ARRAY or (pos_arr as Array).size() < 3:
		return {}
	var rot := Quaternion.IDENTITY
	if typeof(rot_arr) == TYPE_ARRAY and (rot_arr as Array).size() >= 4:
		rot = Quaternion(float(rot_arr[0]), float(rot_arr[1]), float(rot_arr[2]), float(rot_arr[3])).normalized()
	return {
		"pos": Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2])),
		"rot": rot,
	}


func apply_profile_store(store: Variant) -> void:
	if typeof(store) != TYPE_DICTIONARY:
		return
	profile_store = store
	var mode := ""
	if profile_store.has("cameraMode"):
		mode = str(profile_store.get("cameraMode", ""))
	else:
		var prefs: Variant = profile_store.get("preferences", {})
		if typeof(prefs) == TYPE_DICTIONARY:
			mode = str((prefs as Dictionary).get("cameraMode", ""))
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


func apply_bot_status(status: Variant) -> void:
	if typeof(status) != TYPE_DICTIONARY:
		return
	var st: Dictionary = (status as Dictionary).duplicate(true)
	bot_status = st
	bot_edition = str(st.get("edition", "sidecar"))
	if bot_edition.is_empty():
		bot_edition = "sidecar"
	bot_active = bool(st.get("active", false))
	bot_manual_takeover = bool(st.get("manualTakeover", false))
	var cfg_val: Variant = st.get("config", {})
	bot_config = (cfg_val as Dictionary).duplicate(true) if typeof(cfg_val) == TYPE_DICTIONARY else {}
	var asr_val: Variant = st.get("asr", {})
	bot_asr_status = (asr_val as Dictionary).duplicate(true) if typeof(asr_val) == TYPE_DICTIONARY else {}
	bot_status_updated.emit(bot_status)


func _apply_room_info(room_dict: Dictionary, fallback_src: Dictionary = {}) -> void:
	room_id = int(room_dict.get("roomId", fallback_src.get("roomId", room_id)))
	room_name = str(room_dict.get("name", fallback_src.get("roomName", room_name)))
	room_layout_type = int(room_dict.get("layoutType", fallback_src.get("roomLayoutType", room_layout_type)))
	room_round_radius = float(room_dict.get("roundRadius", fallback_src.get("roomRoundRadius", room_round_radius)))
	if room_round_radius <= 0.0:
		room_round_radius = 1.125
	room_world_type = normalize_world_type(room_dict.get("worldType", fallback_src.get("roomWorldType", WORLD_TYPE_DEFAULT)))
	room_world_asset_hash = str(room_dict.get("worldAssetHash", fallback_src.get("roomWorldAssetHash", "")))
	room_world_owner_player_id = int(room_dict.get("worldOwnerPlayerId", fallback_src.get("roomWorldOwnerPlayerId", 0)))
	room_world_owner_name = str(room_dict.get("worldOwnerName", fallback_src.get("roomWorldOwnerName", "")))
	room_world_epoch = int(room_dict.get("worldEpoch", fallback_src.get("worldEpoch", 0)))
	room_max_players = maxi(1, int(room_dict.get("maxPlayers", 7)))


func apply_welcome(welcome: Dictionary, addr: String = "") -> void:
	session_connected = true
	if not addr.is_empty():
		server_addr = addr
	local_player_id = int(welcome.get("playerId", 0))
	local_uuid = str(welcome.get("uuid", local_uuid))
	local_is_admin = bool(welcome.get("isAdmin", false))
	local_seat_index = int(welcome.get("seatIndex", 0))
	local_spawn_transform = parse_protocol_transform(welcome.get("spawnTransform", null))

	var room_val: Variant = welcome.get("room", null)
	var room_dict: Dictionary = room_val if typeof(room_val) == TYPE_DICTIONARY else {}
	_apply_room_info(room_dict, welcome)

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

	_ensure_local_player_in_map()
	connected.emit(welcome)
	players_changed.emit()


func _ensure_local_player_in_map() -> void:
	if local_player_id <= 0:
		return
	var entry: Dictionary = players[local_player_id].duplicate(true) if players.has(local_player_id) and typeof(players[local_player_id]) == TYPE_DICTIONARY else {}
	entry["playerId"] = local_player_id
	var cur_name := str(entry.get("name", ""))
	if not local_name.is_empty():
		entry["name"] = local_name
	elif cur_name.is_empty():
		entry["name"] = "Player #%d" % local_player_id
	if not local_uuid.is_empty() or not entry.has("uuid"):
		entry["uuid"] = local_uuid
	entry["isAdmin"] = local_is_admin
	entry["seatIndex"] = local_seat_index
	if not entry.has("clientType"):
		entry["clientType"] = local_client_type
	players[local_player_id] = entry


func clear_session(reason: String = "disconnected") -> void:
	var was_connected := session_connected
	session_connected = false
	local_player_id = 0
	local_is_admin = false
	local_seat_index = 0
	local_spawn_transform = {}
	room_id = 0
	room_name = ""
	room_layout_type = 0
	room_round_radius = 1.125
	room_world_type = WORLD_TYPE_DEFAULT
	room_world_asset_hash = ""
	room_world_owner_player_id = 0
	room_world_owner_name = ""
	room_world_epoch = 0
	xr_mesh_chunk_count = 0
	xr_mesh_expected_count = 0
	room_max_players = 7
	rtt_ms = -1
	players.clear()
	players_changed.emit()
	xr_world_stats_updated.emit()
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


func get_selected_model_id() -> String:
	var active := get_active_profile()
	var mid := str(active.get("avatarModelId", ""))
	if not mid.is_empty():
		return mid
	return str(profile_store.get("selectedModelId", ""))


func get_selected_model() -> Dictionary:
	var selected_id := get_selected_model_id()
	if selected_id.is_empty():
		return {}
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
	var room_val: Variant = ev.get("room", null)
	var room_dict: Dictionary = room_val if typeof(room_val) == TYPE_DICTIONARY else {}
	_apply_room_info(room_dict, ev)
	if ev.has("seatIndex"):
		local_seat_index = int(ev.get("seatIndex", local_seat_index))
	local_spawn_transform = parse_protocol_transform(ev.get("spawnTransform", null))

	players.clear()
	var plist: Variant = ev.get("players", [])
	if typeof(plist) == TYPE_ARRAY:
		for p in plist:
			if typeof(p) == TYPE_DICTIONARY:
				var pid := int(p.get("playerId", 0))
				if pid > 0:
					players[pid] = p.duplicate(true)
					if pid == local_player_id:
						local_seat_index = int(p.get("seatIndex", local_seat_index))
						local_is_admin = bool(p.get("isAdmin", local_is_admin))
	_ensure_local_player_in_map()
	xr_mesh_chunk_count = 0
	xr_mesh_expected_count = 0
	room_switched.emit(ev)
	players_changed.emit()
	xr_world_stats_updated.emit()


func _apply_seat_assignments(seats_val: Variant) -> void:
	if typeof(seats_val) != TYPE_ARRAY:
		return
	for s_var in (seats_val as Array):
		if typeof(s_var) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = s_var
		var pid := int(s.get("playerId", 0))
		var seat_idx := int(s.get("seatIndex", 0))
		if pid <= 0:
			continue
		if players.has(pid):
			var p: Dictionary = players[pid]
			p["seatIndex"] = seat_idx
			if s.has("transform"):
				p["transform"] = s["transform"]
			players[pid] = p
		if pid == local_player_id:
			local_seat_index = seat_idx
			var parsed_tf := parse_protocol_transform(s.get("transform", null))
			if not parsed_tf.is_empty():
				local_spawn_transform = parsed_tf
	_ensure_local_player_in_map()


func on_ws_seat_updated(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	var seat_idx := int(ev.get("seatIndex", 0))
	if pid > 0 and players.has(pid):
		var p: Dictionary = players[pid]
		p["seatIndex"] = seat_idx
		if ev.has("transform"):
			p["transform"] = ev["transform"]
		players[pid] = p
	if pid == local_player_id:
		local_seat_index = seat_idx
		var parsed_tf := parse_protocol_transform(ev.get("transform", null))
		if not parsed_tf.is_empty():
			local_spawn_transform = parsed_tf
	_ensure_local_player_in_map()
	seat_updated.emit(ev)
	players_changed.emit()


func on_ws_room_layout_updated(ev: Dictionary) -> void:
	var rid := int(ev.get("roomId", -1))
	if rid == -1 or rid == room_id:
		room_layout_type = int(ev.get("layoutType", ev.get("roomLayoutType", room_layout_type)))
		if ev.has("roundRadius") or ev.has("roomRoundRadius"):
			room_round_radius = float(ev.get("roundRadius", ev.get("roomRoundRadius", room_round_radius)))
		_apply_seat_assignments(ev.get("seats", null))
	room_layout_updated.emit(ev)
	players_changed.emit()


func on_ws_room_world_updated(ev: Dictionary) -> void:
	var rid := int(ev.get("roomId", -1))
	if rid == -1 or rid == room_id:
		room_world_type = normalize_world_type(ev.get("worldType", room_world_type))
		room_world_asset_hash = str(ev.get("worldAssetHash", room_world_asset_hash))
		room_world_owner_player_id = int(ev.get("worldOwnerPlayerId", ev.get("ownerPlayerId", 0)))
		room_world_owner_name = str(ev.get("worldOwnerName", ev.get("ownerName", "")))
		room_world_epoch = int(ev.get("worldEpoch", room_world_epoch))
		if room_world_type != WORLD_TYPE_XR:
			xr_mesh_chunk_count = 0
			xr_mesh_expected_count = 0
		_apply_seat_assignments(ev.get("seats", null))
	room_world_updated.emit(ev)
	players_changed.emit()
	xr_world_stats_updated.emit()


func set_xr_world_stats(chunk_count: int, expected_count: int) -> void:
	var c := maxi(0, chunk_count)
	var e := maxi(0, expected_count)
	if xr_mesh_chunk_count != c or xr_mesh_expected_count != e:
		xr_mesh_chunk_count = c
		xr_mesh_expected_count = e
		xr_world_stats_updated.emit()


func set_world_subscribed_state(subscribed: bool) -> void:
	if world_subscribed != subscribed:
		world_subscribed = subscribed
		xr_world_stats_updated.emit()


func on_ws_player_role_updated(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	var admin := bool(ev.get("isAdmin", false))
	if pid > 0 and players.has(pid):
		var p: Dictionary = players[pid]
		p["isAdmin"] = admin
		players[pid] = p
	if pid == local_player_id:
		local_is_admin = admin
	_ensure_local_player_in_map()
	player_role_updated.emit(ev)
	players_changed.emit()


func set_camera_mode_local(mode: String) -> void:
	var norm := "first" if mode == "first" else "third"
	if camera_mode != norm:
		camera_mode = norm
		camera_mode_changed.emit(camera_mode)
