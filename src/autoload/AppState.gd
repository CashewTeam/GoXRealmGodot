extends Node

const WORLD_TYPE_DEFAULT: int = 0
const WORLD_TYPE_XR: int = 1
const WORLD_TYPE_USD: int = 2
const BUILT_IN_XR_WORLD_ID: String = "xr_default"
const BUILT_IN_XR_WORLD_NAME: String = "XR 世界"
const BUILT_IN_DEMO_WORLD_ID: String = "demo_spring_classroom"
const BUILT_IN_CINEMA_WORLD_ID: String = "demo_private_cinema"
const ROOM_VISIBILITY_PUBLIC: String = "public"
const ROOM_VISIBILITY_PRIVATE: String = "private"


static func is_builtin_demo_world_id(world_id: String) -> bool:
	return world_id == BUILT_IN_DEMO_WORLD_ID or world_id == BUILT_IN_CINEMA_WORLD_ID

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
signal usd_world_status_changed()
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
signal server_connections_updated(connections: Array)
signal server_rooms_updated(server_id: String, rooms: Array)
signal server_worlds_updated(server_id: String, worlds: Array)
signal world_upload_progress_updated(ev: Dictionary)
signal friends_updated(friends: Array)
signal presence_updated(presence: Dictionary)
signal dm_conversations_updated(conversations: Array, total_unread: int)
signal dm_message_received(payload: Dictionary)
signal dm_ack_received(payload: Dictionary)
signal room_left(reason: String)
signal browser_state_updated(state: Dictionary)

var session_connected: bool = false
var active_server_id: String = ""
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
var room_world_id: String = BUILT_IN_XR_WORLD_ID
var room_world_name: String = BUILT_IN_XR_WORLD_NAME
var room_visibility: String = ROOM_VISIBILITY_PUBLIC
var room_invite_code: String = ""
var room_layout_type: int = 0
var room_round_radius: float = 1.125
var room_world_type: int = WORLD_TYPE_DEFAULT
var room_world_asset_hash: String = ""
var room_world_asset_name: String = ""
var room_world_asset_kind: String = ""
var room_world_glb_hash: String = ""
var room_world_glb_size: int = 0
var room_world_glb_iv: String = ""
var room_world_rotation_deg: Vector3 = Vector3.ZERO
var usd_world_phase: String = ""
var usd_world_progress: float = 0.0
var usd_world_status_text: String = ""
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
var avatar_thumbnail_cache: Dictionary = {} # String norm_plain_hash -> Texture2D
var avatar_thumbnail_missing: Dictionary = {} # String norm_plain_hash -> bool

var server_connections: Array = []
var server_rooms_by_id: Dictionary = {} # String server_id -> Array[Dictionary]
var server_worlds_by_id: Dictionary = {} # String server_id -> Array[Dictionary]
var world_upload_progress: Dictionary = {}
var friends: Array = []
var presence_by_uuid: Dictionary = {} # String norm_uuid -> Dictionary presence
var dm_conversations: Array = []
var dm_messages_by_peer: Dictionary = {} # String norm_uuid -> Array[Dictionary]
var dm_total_unread: int = 0

var bot_status: Dictionary = {}
var bot_edition: String = "sidecar"
var bot_active: bool = false
var bot_manual_takeover: bool = false
var bot_config: Dictionary = {}
var bot_asr_status: Dictionary = {}
var room_browser_state: Dictionary = {}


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


func is_xr_client_mode() -> bool:
	if int(local_client_type) == 1:
		return true
	var xr := XRServer.primary_interface
	return xr != null and xr.is_initialized()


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


func get_embedded_lan_address() -> String:
	# Android can restrict interface enumeration by Go. Ask Godot for the
	# current IPv4 address so a network change is reflected on menu refresh.
	for address in IP.get_local_addresses():
		if address.contains(":") or address.begins_with("127.") or address == "0.0.0.0":
			continue
		return "%s:%d" % [address, int(embedded_status.get("port", 25545))]
	return ""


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


static func parse_world_rotation_deg(val: Variant) -> Vector3:
	if typeof(val) == TYPE_ARRAY:
		var arr := val as Array
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return Vector3.ZERO


func set_usd_world_status(phase: String, progress: float, status_text: String) -> void:
	usd_world_phase = phase
	usd_world_progress = clampf(progress, 0.0, 100.0)
	usd_world_status_text = status_text
	usd_world_status_changed.emit()


static func normalize_invite_code(raw: String) -> String:
	var s := raw.strip_edges().to_upper()
	var out := ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if (c >= 65 and c <= 90) or (c >= 48 and c <= 57):
			out += s.substr(i, 1)
			if out.length() >= 6:
				break
	return out


static func normalize_room_visibility(val: Variant) -> String:
	var s := str(val).strip_edges().to_lower()
	return ROOM_VISIBILITY_PRIVATE if s == ROOM_VISIBILITY_PRIVATE else ROOM_VISIBILITY_PUBLIC


func is_private_room() -> bool:
	return room_visibility == ROOM_VISIBILITY_PRIVATE


func _apply_room_info(room_dict: Dictionary, fallback_src: Dictionary = {}) -> void:
	room_id = int(room_dict.get("roomId", fallback_src.get("roomId", room_id)))
	room_name = str(room_dict.get("name", fallback_src.get("roomName", room_name)))
	room_layout_type = int(room_dict.get("layoutType", fallback_src.get("roomLayoutType", room_layout_type)))
	room_round_radius = float(room_dict.get("roundRadius", fallback_src.get("roomRoundRadius", room_round_radius)))
	if room_round_radius <= 0.0:
		room_round_radius = 1.125
	room_world_type = normalize_world_type(room_dict.get("worldType", fallback_src.get("roomWorldType", WORLD_TYPE_DEFAULT)))
	var wid := str(room_dict.get("worldId", fallback_src.get("worldId", ""))).strip_edges()
	if wid.is_empty():
		wid = ("legacy_room_%d" % room_id) if room_world_type == WORLD_TYPE_USD else BUILT_IN_XR_WORLD_ID
	room_world_id = wid
	var wname := str(room_dict.get("worldName", fallback_src.get("worldName", ""))).strip_edges()
	if wname.is_empty():
		wname = room_name if room_world_type == WORLD_TYPE_USD else BUILT_IN_XR_WORLD_NAME
	room_world_name = wname
	room_visibility = normalize_room_visibility(room_dict.get("visibility", fallback_src.get("visibility", ROOM_VISIBILITY_PUBLIC)))
	room_invite_code = normalize_invite_code(str(room_dict.get("inviteCode", fallback_src.get("inviteCode", ""))))
	room_world_asset_hash = str(room_dict.get("worldAssetHash", fallback_src.get("roomWorldAssetHash", "")))
	room_world_asset_name = str(room_dict.get("worldAssetName", fallback_src.get("roomWorldAssetName", "")))
	room_world_asset_kind = str(room_dict.get("worldAssetKind", fallback_src.get("roomWorldAssetKind", "")))
	room_world_glb_hash = str(room_dict.get("worldGlbHash", fallback_src.get("roomWorldGlbHash", "")))
	room_world_glb_size = int(room_dict.get("worldGlbSize", fallback_src.get("roomWorldGlbSize", 0)))
	room_world_glb_iv = str(room_dict.get("worldGlbIv", fallback_src.get("roomWorldGlbIv", "")))
	room_world_rotation_deg = parse_world_rotation_deg(room_dict.get("worldRotationDeg", fallback_src.get("roomWorldRotationDeg", null)))
	usd_world_phase = ""
	usd_world_progress = 0.0
	usd_world_status_text = ""
	room_world_owner_player_id = int(room_dict.get("worldOwnerPlayerId", fallback_src.get("roomWorldOwnerPlayerId", 0)))
	room_world_owner_name = str(room_dict.get("worldOwnerName", fallback_src.get("roomWorldOwnerName", "")))
	room_world_epoch = int(room_dict.get("worldEpoch", fallback_src.get("worldEpoch", 0)))
	room_max_players = maxi(1, int(room_dict.get("maxPlayers", 7)))


func apply_welcome(welcome: Dictionary, addr: String = "") -> void:
	session_connected = true
	if welcome.has("serverId"):
		active_server_id = str(welcome.get("serverId", active_server_id))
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
	_sync_active_server_admin_flag()
	apply_browser_state(welcome.get("browser", {}))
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


func _reset_room_fields() -> void:
	session_connected = false
	active_server_id = ""
	local_player_id = 0
	local_is_admin = false
	local_seat_index = 0
	local_spawn_transform = {}
	room_id = 0
	room_name = ""
	room_world_id = BUILT_IN_XR_WORLD_ID
	room_world_name = BUILT_IN_XR_WORLD_NAME
	room_visibility = ROOM_VISIBILITY_PUBLIC
	room_invite_code = ""
	room_layout_type = 0
	room_round_radius = 1.125
	room_world_type = WORLD_TYPE_DEFAULT
	room_world_asset_hash = ""
	room_world_asset_name = ""
	room_world_asset_kind = ""
	room_world_glb_hash = ""
	room_world_glb_size = 0
	room_world_glb_iv = ""
	room_world_rotation_deg = Vector3.ZERO
	usd_world_phase = ""
	usd_world_progress = 0.0
	usd_world_status_text = ""
	usd_world_status_changed.emit()
	room_world_owner_player_id = 0
	room_world_owner_name = ""
	room_world_epoch = 0
	xr_mesh_chunk_count = 0
	xr_mesh_expected_count = 0
	room_max_players = 7
	rtt_ms = -1
	players.clear()
	room_browser_state = {}
	players_changed.emit()
	xr_world_stats_updated.emit()
	browser_state_updated.emit(room_browser_state)


func clear_session(reason: String = "disconnected") -> void:
	var was_connected := session_connected
	_reset_room_fields()
	if was_connected or not reason.is_empty():
		disconnected.emit(reason)


func on_ws_room_left(reason: String = "room_left") -> void:
	_reset_room_fields()
	room_left.emit(reason)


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


func get_cached_avatar_thumbnail(plain_hash: String) -> Texture2D:
	var key := plain_hash.strip_edges().to_lower()
	if key.is_empty() or not avatar_thumbnail_cache.has(key):
		return null
	var v: Variant = avatar_thumbnail_cache.get(key, null)
	return (v as Texture2D) if v is Texture2D else null


func is_avatar_thumbnail_known_missing(plain_hash: String) -> bool:
	var key := plain_hash.strip_edges().to_lower()
	return (not key.is_empty()) and bool(avatar_thumbnail_missing.get(key, false))


func store_avatar_thumbnail(plain_hash: String, tex: Texture2D) -> void:
	var key := plain_hash.strip_edges().to_lower()
	if key.is_empty():
		return
	if tex != null:
		avatar_thumbnail_cache[key] = tex
		avatar_thumbnail_missing.erase(key)
	else:
		avatar_thumbnail_cache.erase(key)
		avatar_thumbnail_missing[key] = true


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
	_sync_active_server_admin_flag()
	xr_mesh_chunk_count = 0
	xr_mesh_expected_count = 0
	apply_browser_state(ev.get("browser", {}))
	room_switched.emit(ev)
	players_changed.emit()
	xr_world_stats_updated.emit()


func apply_browser_state(state: Variant) -> void:
	if typeof(state) == TYPE_DICTIONARY:
		room_browser_state = (state as Dictionary).duplicate(true)
	else:
		room_browser_state = {}
	browser_state_updated.emit(room_browser_state)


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
		room_world_asset_name = str(ev.get("worldAssetName", "" if room_world_type != WORLD_TYPE_USD else room_world_asset_name))
		room_world_asset_kind = str(ev.get("worldAssetKind", "" if room_world_type != WORLD_TYPE_USD else room_world_asset_kind))
		room_world_glb_hash = str(ev.get("worldGlbHash", "" if room_world_type != WORLD_TYPE_USD else room_world_glb_hash))
		room_world_glb_size = int(ev.get("worldGlbSize", 0 if room_world_type != WORLD_TYPE_USD else room_world_glb_size))
		room_world_glb_iv = str(ev.get("worldGlbIv", "" if room_world_type != WORLD_TYPE_USD else room_world_glb_iv))
		if ev.has("worldRotationDeg"):
			room_world_rotation_deg = parse_world_rotation_deg(ev.get("worldRotationDeg"))
		elif room_world_type != WORLD_TYPE_USD:
			room_world_rotation_deg = Vector3.ZERO
		if room_world_type != WORLD_TYPE_USD:
			set_usd_world_status("", 0.0, "")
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
	_sync_active_server_admin_flag()
	player_role_updated.emit(ev)
	players_changed.emit()


func set_camera_mode_local(mode: String) -> void:
	var norm := "first" if mode == "first" else "third"
	if camera_mode != norm:
		camera_mode = norm
		camera_mode_changed.emit(camera_mode)


static func normalize_uuid_key(u: String) -> String:
	return u.strip_edges().to_lower()


func is_server_admin(server_id: String) -> bool:
	if server_id == "__embedded__":
		return true
	for c_var in server_connections:
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == server_id:
			var c: Dictionary = c_var
			return bool(c.get("isAdmin", false)) or bool(c.get("isEmbedded", false))
	return session_connected and active_server_id == server_id and local_is_admin


func _sync_active_server_admin_flag() -> void:
	if active_server_id.is_empty():
		return
	var changed := false
	for i in range(server_connections.size()):
		var c_var: Variant = server_connections[i]
		if typeof(c_var) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = c_var
		var sid := str(c.get("id", ""))
		if sid != active_server_id:
			continue
		var want_admin := local_is_admin or bool(c.get("isEmbedded", false)) or sid == "__embedded__"
		if bool(c.get("isAdmin", false)) != want_admin:
			c["isAdmin"] = want_admin
			server_connections[i] = c
			changed = true
	if changed:
		server_connections_updated.emit(server_connections)


func _public_host(address: String) -> String:
	if address.begins_with("["):
		return address.get_slice("]", 0).trim_prefix("[")
	return address.get_slice(":", 0)


# Connection addresses remain available for joins and asset requests.
func display_server_message(message: String) -> String:
	for c in server_connections:
		if not c is Dictionary or not str(c.get("id", "")).begins_with("public-"):
			continue
		var address := str(c.get("addr", ""))
		var host := _public_host(address)
		if not host.is_empty():
			var label := str(c.get("name", "公共服务器"))
			message = message.replace(address, label).replace(host, label)
	return message


func apply_server_connections(payload: Variant) -> void:
	var list_val: Variant = []
	if typeof(payload) == TYPE_DICTIONARY:
		var d: Dictionary = payload
		if d.has("activeRoomServerId"):
			var aid := str(d.get("activeRoomServerId", ""))
			if session_connected or not aid.is_empty():
				active_server_id = aid
		list_val = d.get("connections", [])
	elif typeof(payload) == TYPE_ARRAY:
		list_val = payload
	if typeof(list_val) != TYPE_ARRAY:
		return
	server_connections = (list_val as Array).duplicate(true)
	for i in range(server_connections.size()):
		var c_var: Variant = server_connections[i]
		if typeof(c_var) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = c_var
		var sid := str(c.get("id", ""))
		var is_emb := bool(c.get("isEmbedded", false)) or sid == "__embedded__"
		if sid.begins_with("public-"):
			var server_name := str(c.get("name", "")).strip_edges()
			var address := str(c.get("addr", ""))
			var host := _public_host(address)
			if server_name.is_empty() or (not host.is_empty() and server_name.contains(host)):
				c["name"] = "公共服务器"
			var last_error := str(c.get("lastError", ""))
			if last_error == "昵称不符合社区规范，请修改后重试":
				c["lastError"] = "请修改昵称后重连"
			elif not last_error.is_empty():
				c["lastError"] = "连接失败"
		c["isAdmin"] = bool(c.get("isAdmin", false)) or is_emb
		server_connections[i] = c
		var r_val: Variant = c.get("rooms", null)
		if not sid.is_empty() and typeof(r_val) == TYPE_ARRAY:
			server_rooms_by_id[sid] = (r_val as Array).duplicate(true)
		var w_val: Variant = c.get("worlds", null)
		if not sid.is_empty() and typeof(w_val) == TYPE_ARRAY:
			server_worlds_by_id[sid] = (w_val as Array).duplicate(true)
	server_connections_updated.emit(server_connections)


func apply_server_worlds(server_id: String, raw_worlds: Variant) -> void:
	if server_id.is_empty():
		return
	if typeof(raw_worlds) != TYPE_ARRAY and raw_worlds != null:
		return
	var dup: Array = (raw_worlds as Array).duplicate(true) if typeof(raw_worlds) == TYPE_ARRAY else []
	server_worlds_by_id[server_id] = dup
	for i in range(server_connections.size()):
		var c_var: Variant = server_connections[i]
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == server_id:
			var c: Dictionary = c_var
			c["worlds"] = dup.duplicate(true)
			server_connections[i] = c
	server_worlds_updated.emit(server_id, dup)


func apply_world_upload_progress(ev: Dictionary) -> void:
	world_upload_progress = ev.duplicate(true)
	world_upload_progress_updated.emit(world_upload_progress)


static func resolve_room_world_id(room_dict: Dictionary) -> String:
	var wid := str(room_dict.get("worldId", "")).strip_edges()
	if not wid.is_empty():
		return wid
	var wt := normalize_world_type(room_dict.get("worldType", WORLD_TYPE_DEFAULT))
	if wt == WORLD_TYPE_USD:
		return "legacy_room_%d" % int(room_dict.get("roomId", 0))
	return BUILT_IN_XR_WORLD_ID


func get_effective_worlds_for_conn(conn: Dictionary) -> Array:
	var sid := str(conn.get("id", ""))
	var raw_worlds: Array = []
	if not sid.is_empty() and server_worlds_by_id.has(sid) and typeof(server_worlds_by_id[sid]) == TYPE_ARRAY:
		raw_worlds = server_worlds_by_id[sid]
	elif typeof(conn.get("worlds", null)) == TYPE_ARRAY:
		raw_worlds = conn["worlds"]
	var raw_rooms: Array = []
	if not sid.is_empty() and server_rooms_by_id.has(sid) and typeof(server_rooms_by_id[sid]) == TYPE_ARRAY:
		raw_rooms = server_rooms_by_id[sid]
	elif typeof(conn.get("rooms", null)) == TYPE_ARRAY:
		raw_rooms = conn["rooms"]

	var rooms_by_wid: Dictionary = {}
	for r_var in raw_rooms:
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var rwid := resolve_room_world_id(r)
		if not rooms_by_wid.has(rwid):
			rooms_by_wid[rwid] = []
		(rooms_by_wid[rwid] as Array).append(r)

	var out: Array = []
	if not raw_worlds.is_empty():
		for w_var in raw_worlds:
			if typeof(w_var) != TYPE_DICTIONARY:
				continue
			var w: Dictionary = (w_var as Dictionary).duplicate(true)
			var wid := str(w.get("worldId", "")).strip_edges()
			if wid.is_empty():
				continue
			var matched: Array = rooms_by_wid.get(wid, [])
			if not matched.is_empty():
				var pub_cnt := 0
				var priv_cnt := 0
				var players_cnt := 0
				for mr in matched:
					if normalize_room_visibility((mr as Dictionary).get("visibility", ROOM_VISIBILITY_PUBLIC)) == ROOM_VISIBILITY_PRIVATE:
						priv_cnt += 1
					else:
						pub_cnt += 1
					players_cnt += int((mr as Dictionary).get("playerCount", 0))
				w["visibleRoomCount"] = maxi(int(w.get("visibleRoomCount", 0)), matched.size())
				w["publicRoomCount"] = pub_cnt
				w["friendPrivateRoomCount"] = priv_cnt
				w["onlinePlayerCount"] = players_cnt
			out.append(w)
	elif str(conn.get("state", "")) == "connected":
		var xr_rooms: Array = rooms_by_wid.get(BUILT_IN_XR_WORLD_ID, [])
		var xr_pub := 0
		var xr_priv := 0
		var xr_players := 0
		for xr_r in xr_rooms:
			if normalize_room_visibility((xr_r as Dictionary).get("visibility", ROOM_VISIBILITY_PUBLIC)) == ROOM_VISIBILITY_PRIVATE:
				xr_priv += 1
			else:
				xr_pub += 1
			xr_players += int((xr_r as Dictionary).get("playerCount", 0))
		out.append({
			"worldId": BUILT_IN_XR_WORLD_ID,
			"name": BUILT_IN_XR_WORLD_NAME,
			"description": "默认虚拟大厅与 XR 扫描空间自由切换",
			"worldType": WORLD_TYPE_DEFAULT,
			"builtIn": true,
			"autoCreatePersistentRoom": true,
			"visibleRoomCount": xr_rooms.size(),
			"publicRoomCount": xr_pub,
			"friendPrivateRoomCount": xr_priv,
			"onlinePlayerCount": xr_players,
		})
		for rwid_key in rooms_by_wid.keys():
			var rwid_str := str(rwid_key)
			if rwid_str == BUILT_IN_XR_WORLD_ID:
				continue
			var list: Array = rooms_by_wid[rwid_key]
			if list.is_empty():
				continue
			var sample: Dictionary = list[0]
			var pub_c := 0
			var priv_c := 0
			var pl_c := 0
			for mr in list:
				if normalize_room_visibility((mr as Dictionary).get("visibility", ROOM_VISIBILITY_PUBLIC)) == ROOM_VISIBILITY_PRIVATE:
					priv_c += 1
				else:
					pub_c += 1
				pl_c += int((mr as Dictionary).get("playerCount", 0))
			out.append({
				"worldId": rwid_str,
				"name": str(sample.get("worldName", sample.get("name", rwid_str))),
				"worldType": WORLD_TYPE_USD,
				"builtIn": false,
				"isBuiltInDemo": bool(sample.get("isBuiltInDemo", false)),
				"defaultMaxPlayers": int(sample.get("maxPlayers", 8)),
				"defaultLayoutType": int(sample.get("layoutType", 0)),
				"worldAssetHash": str(sample.get("worldAssetHash", "")),
				"worldAssetName": str(sample.get("worldAssetName", "")),
				"worldAssetKind": str(sample.get("worldAssetKind", "")),
				"worldGlbHash": str(sample.get("worldGlbHash", "")),
				"coverHash": str(sample.get("coverHash", "")),
				"visibleRoomCount": list.size(),
				"publicRoomCount": pub_c,
				"friendPrivateRoomCount": priv_c,
				"onlinePlayerCount": pl_c,
			})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_xr := bool(a.get("builtIn", false)) or str(a.get("worldId", "")) == BUILT_IN_XR_WORLD_ID
		var b_xr := bool(b.get("builtIn", false)) or str(b.get("worldId", "")) == BUILT_IN_XR_WORLD_ID
		if a_xr != b_xr:
			return a_xr
		var a_demo := bool(a.get("isBuiltInDemo", false)) or is_builtin_demo_world_id(str(a.get("worldId", "")))
		var b_demo := bool(b.get("isBuiltInDemo", false)) or is_builtin_demo_world_id(str(b.get("worldId", "")))
		if a_demo != b_demo:
			return a_demo
		return str(a.get("name", "")).to_lower() < str(b.get("name", "")).to_lower()
	)
	return out


func apply_server_rooms(server_id: String, raw_rooms: Variant) -> void:
	if server_id.is_empty():
		return
	if typeof(raw_rooms) != TYPE_ARRAY and raw_rooms != null:
		return
	var dup: Array = (raw_rooms as Array).duplicate(true) if typeof(raw_rooms) == TYPE_ARRAY else []
	server_rooms_by_id[server_id] = dup
	for i in range(server_connections.size()):
		var c_var: Variant = server_connections[i]
		if typeof(c_var) == TYPE_DICTIONARY and str((c_var as Dictionary).get("id", "")) == server_id:
			var c: Dictionary = c_var
			c["rooms"] = dup.duplicate(true)
			server_connections[i] = c
	if server_id == active_server_id:
		rooms = dup.duplicate(true)
		if session_connected:
			for r_var in dup:
				if typeof(r_var) == TYPE_DICTIONARY and int((r_var as Dictionary).get("roomId", -1)) == room_id:
					var rd: Dictionary = r_var
					if rd.has("name"):
						room_name = str(rd.get("name", room_name))
					if rd.has("maxPlayers"):
						room_max_players = maxi(1, int(rd.get("maxPlayers", room_max_players)))
					break
		rooms_updated.emit(rooms)
	server_rooms_updated.emit(server_id, dup)


func remove_server_room_local(server_id: String, removed_room_id: int) -> void:
	if server_id.is_empty():
		return
	var existing: Variant = server_rooms_by_id.get(server_id, [])
	var cur: Array = (existing as Array) if typeof(existing) == TYPE_ARRAY else []
	var filtered: Array = []
	for r_var in cur:
		if typeof(r_var) == TYPE_DICTIONARY and int((r_var as Dictionary).get("roomId", -1)) == removed_room_id:
			continue
		filtered.append(r_var)
	apply_server_rooms(server_id, filtered)


func upsert_server_room_local(server_id: String, room_dict: Dictionary) -> void:
	if server_id.is_empty() or room_dict.is_empty():
		return
	var target_rid := int(room_dict.get("roomId", -1))
	if target_rid < 0:
		return
	var existing: Variant = server_rooms_by_id.get(server_id, [])
	var cur: Array = (existing as Array).duplicate(true) if typeof(existing) == TYPE_ARRAY else []
	var replaced := false
	for i in range(cur.size()):
		if typeof(cur[i]) == TYPE_DICTIONARY and int((cur[i] as Dictionary).get("roomId", -1)) == target_rid:
			cur[i] = room_dict.duplicate(true)
			replaced = true
			break
	if not replaced:
		cur.append(room_dict.duplicate(true))
	apply_server_rooms(server_id, cur)


func apply_friends_payload(payload: Variant) -> void:
	if typeof(payload) != TYPE_DICTIONARY:
		return
	var d: Dictionary = payload
	var flist: Variant = d.get("friends", [])
	if typeof(flist) == TYPE_ARRAY:
		friends = (flist as Array).duplicate(true)
		for fr_var in friends:
			if typeof(fr_var) == TYPE_DICTIONARY:
				var fr: Dictionary = fr_var
				var key := normalize_uuid_key(str(fr.get("uuid", "")))
				if not key.is_empty() and (fr.has("online") or fr.has("inRoom")):
					presence_by_uuid[key] = fr.duplicate(true)
		friends_updated.emit(friends)


func apply_presence_map(raw_map: Variant) -> void:
	if typeof(raw_map) != TYPE_DICTIONARY:
		return
	var d: Dictionary = raw_map
	for k in d.keys():
		var key := normalize_uuid_key(str(k))
		if not key.is_empty() and typeof(d[k]) == TYPE_DICTIONARY:
			presence_by_uuid[key] = (d[k] as Dictionary).duplicate(true)
	presence_updated.emit(presence_by_uuid)


func apply_dm_conversations(payload: Variant) -> void:
	if typeof(payload) != TYPE_DICTIONARY:
		return
	var d: Dictionary = payload
	var clist: Variant = d.get("conversations", [])
	if typeof(clist) == TYPE_ARRAY:
		dm_conversations = (clist as Array).duplicate(true)
	if d.has("totalUnread"):
		dm_total_unread = maxi(0, int(d.get("totalUnread", 0)))
	else:
		var tot := 0
		for c_var in dm_conversations:
			if typeof(c_var) == TYPE_DICTIONARY:
				tot += maxi(0, int((c_var as Dictionary).get("unreadCount", 0)))
		dm_total_unread = tot
	dm_conversations_updated.emit(dm_conversations, dm_total_unread)


func apply_dm_history(peer_uuid: String, raw_msgs: Variant) -> void:
	var key := normalize_uuid_key(peer_uuid)
	if key.is_empty() or typeof(raw_msgs) != TYPE_ARRAY:
		return
	dm_messages_by_peer[key] = (raw_msgs as Array).duplicate(true)


func _upsert_dm_record_local(rec: Dictionary) -> void:
	var peer_key := normalize_uuid_key(str(rec.get("peerUuid", "")))
	if peer_key.is_empty():
		return
	var arr: Array = dm_messages_by_peer[peer_key] if (dm_messages_by_peer.has(peer_key) and typeof(dm_messages_by_peer[peer_key]) == TYPE_ARRAY) else []
	var cmsg_id := str(rec.get("clientMsgId", ""))
	var msg_id := str(rec.get("messageId", ""))
	var replaced := false
	for i in range(arr.size()):
		if typeof(arr[i]) != TYPE_DICTIONARY:
			continue
		var cur: Dictionary = arr[i]
		if (not cmsg_id.is_empty() and str(cur.get("clientMsgId", "")) == cmsg_id) or (not msg_id.is_empty() and str(cur.get("messageId", "")) == msg_id):
			arr[i] = rec.duplicate(true)
			replaced = true
			break
	if not replaced:
		arr.append(rec.duplicate(true))
	if arr.size() > 200:
		arr = arr.slice(arr.size() - 200)
	dm_messages_by_peer[peer_key] = arr


func on_ws_dm_message(payload: Dictionary) -> void:
	var rec_val: Variant = payload.get("record", null)
	if typeof(rec_val) == TYPE_DICTIONARY:
		_upsert_dm_record_local(rec_val as Dictionary)
	dm_message_received.emit(payload)


func on_ws_dm_ack(payload: Dictionary) -> void:
	var rec_val: Variant = payload.get("record", null)
	if typeof(rec_val) == TYPE_DICTIONARY and not str((rec_val as Dictionary).get("peerUuid", "")).is_empty():
		_upsert_dm_record_local(rec_val as Dictionary)
	dm_ack_received.emit(payload)


func on_ws_dm_read(peer_uuid: String) -> void:
	var key := normalize_uuid_key(peer_uuid)
	if key.is_empty():
		return
	var tot := 0
	for i in range(dm_conversations.size()):
		if typeof(dm_conversations[i]) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = (dm_conversations[i] as Dictionary).duplicate(true)
		if normalize_uuid_key(str(c.get("peerUuid", ""))) == key:
			c["unreadCount"] = 0
		dm_conversations[i] = c
		tot += maxi(0, int(c.get("unreadCount", 0)))
	dm_total_unread = tot
	dm_conversations_updated.emit(dm_conversations, dm_total_unread)


func is_friend(uuid: String) -> bool:
	return not get_friend(uuid).is_empty()


func get_friend(uuid: String) -> Dictionary:
	var key := normalize_uuid_key(uuid)
	if key.is_empty():
		return {}
	for f_var in friends:
		if typeof(f_var) == TYPE_DICTIONARY and normalize_uuid_key(str((f_var as Dictionary).get("uuid", ""))) == key:
			return f_var as Dictionary
	return {}


func get_presence(uuid: String) -> Dictionary:
	var key := normalize_uuid_key(uuid)
	if key.is_empty():
		return {}
	var p: Variant = presence_by_uuid.get(key, null)
	if typeof(p) == TYPE_DICTIONARY:
		return p as Dictionary
	return get_friend(key)
