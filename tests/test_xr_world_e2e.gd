extends SceneTree

const BridgeTransportScript = preload("res://src/net/BridgeTransport.gd")
const GoSidecarTransportScript = preload("res://src/net/GoSidecarTransport.gd")
const XrMeshCodecScript = preload("res://src/world/XrMeshCodec.gd")
const XrMeshWorldScript = preload("res://src/world/XrMeshWorld.gd")

var _xr_transport: BridgeTransportScript = null
var _desktop_transport: BridgeTransportScript = null
var _xr_world_ready: bool = false
var _desktop_syncs: Array = []
var _desktop_world_updates: Array = []


func _cleanup() -> void:
	if _desktop_transport != null and is_instance_valid(_desktop_transport):
		_desktop_transport.stop()
	if _xr_transport != null and is_instance_valid(_xr_transport):
		_xr_transport.stop()


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	_cleanup()
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _init() -> void:
	call_deferred("_run_test")


func _run_test() -> void:
	var pid := OS.get_process_id()
	var cfg_xr := OS.get_temp_dir().path_join("vrm_godot_xr_e2e_a_%d.json" % pid)
	var bot_xr := OS.get_temp_dir().path_join("vrm_godot_xr_bot_a_%d.json" % pid)
	var cfg_desk := OS.get_temp_dir().path_join("vrm_godot_xr_e2e_b_%d.json" % pid)
	var bot_desk := OS.get_temp_dir().path_join("vrm_godot_xr_bot_b_%d.json" % pid)
	for p in [cfg_xr, bot_xr, cfg_desk, bot_desk]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

	_xr_transport = GoSidecarTransportScript.new()
	root.add_child(_xr_transport)
	_xr_transport.ws_text_received.connect(func(txt: String) -> void:
		var parsed: Variant = JSON.parse_string(txt)
		if typeof(parsed) != TYPE_DICTIONARY:
			return
		if str(parsed.get("type", "")) == "room_world_updated":
			var d: Dictionary = parsed.get("data", {})
			if int(d.get("worldType", 0)) == 1:
				_xr_world_ready = true
	)
	var start_a := _xr_transport.start({"config_path": cfg_xr, "bot_config_path": bot_xr})
	if not _assert_true(bool(start_a.get("ok", false)), "sidecar A start failed: " + str(start_a)):
		return

	_desktop_transport = GoSidecarTransportScript.new()
	root.add_child(_desktop_transport)
	_desktop_transport.ws_text_received.connect(func(txt: String) -> void:
		var parsed: Variant = JSON.parse_string(txt)
		if typeof(parsed) != TYPE_DICTIONARY:
			return
		var t := str(parsed.get("type", ""))
		if t == "xr_world_sync":
			_desktop_syncs.append(parsed.get("data", {}))
		elif t == "room_world_updated":
			_desktop_world_updates.append(parsed.get("data", {}))
	)
	var start_b := _desktop_transport.start({"config_path": cfg_desk, "bot_config_path": bot_desk})
	if not _assert_true(bool(start_b.get("ok", false)), "sidecar B start failed: " + str(start_b)):
		return

	var ws_deadline := Time.get_ticks_msec() + 5000
	while (not _xr_transport.is_ws_connected() or not _desktop_transport.is_ws_connected()) and Time.get_ticks_msec() < ws_deadline:
		await process_frame
	if not _assert_true(_xr_transport.is_ws_connected() and _desktop_transport.is_ws_connected(), "WS failed to connect"):
		return

	# Start embedded server on ephemeral test port 26546 via sidecar A
	var emb_resp: Dictionary = await _xr_transport.request_json(HTTPClient.METHOD_POST, "/bridge/embedded-server/start", {
		"port": 26546,
		"enableLanDiscovery": false,
		"avatarCacheTtlDays": 1,
	})
	if not _assert_true(bool(emb_resp.get("ok", false)), "embedded server start failed: " + str(emb_resp)):
		return
	var srv_port := int(emb_resp.get("data", {}).get("port", 26546))
	var srv_addr := "127.0.0.1:%d" % srv_port

	# Connect sidecar A as XR admin (clientType=1) and takeover room XR world
	var conn_a: Dictionary = await _xr_transport.request_json(HTTPClient.METHOD_POST, "/bridge/connect", {
		"serverAddr": srv_addr,
		"name": "XRHost",
		"clientType": 1,
	})
	if not _assert_true(bool(conn_a.get("ok", false)), "XR host connect failed: " + str(conn_a)):
		return
	var xr_host_pid := int(conn_a.get("data", {}).get("playerId", 0))
	if not _assert_true(xr_host_pid > 0, "expected valid XRHost playerId, got " + str(conn_a)):
		return

	var wrld_resp: Dictionary = await _xr_transport.request_json(HTTPClient.METHOD_POST, "/bridge/rooms/world", {
		"action": "takeover",
		"worldType": 1,
		"worldAssetHash": "",
	})
	if not _assert_true(bool(wrld_resp.get("ok", false)), "XR takeover failed: " + str(wrld_resp)):
		return
	var takeover_deadline := Time.get_ticks_msec() + 3000
	while not _xr_world_ready and Time.get_ticks_msec() < takeover_deadline:
		await process_frame
	if not _assert_true(_xr_world_ready, "XR host did not receive room_world_updated worldType=1"):
		return

	# Upload 2 XR mesh chunks from XRHost (including floor + table so semantic cluster label generates)
	var floor_id := XrMeshCodecScript.xr_semantic_id("FLOOR")
	var table_id := XrMeshCodecScript.xr_semantic_id("TABLE")
	var p_floor := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-2000, 0, -2000, 2000, 0, -2000, 2000, 0, 2000, -2000, 0, 2000]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([floor_id, floor_id, floor_id, floor_id]),
		true
	)
	var p_table := XrMeshCodecScript.encode_payload(
		PackedInt32Array([-600, 750, -400, 600, 750, -400, 600, 750, 400, -600, 750, 400]),
		PackedInt32Array([0, 1, 2, 0, 2, 3]),
		PackedByteArray([table_id, table_id, table_id, table_id]),
		true
	)
	var sync_resp: Dictionary = await _xr_transport.request_json(HTTPClient.METHOD_POST, "/bridge/xr/world-sync", {
		"roomId": 0,
		"worldEpoch": 1,
		"revision": 1,
		"batchIndex": 0,
		"batchCount": 1,
		"totalChunks": 2,
		"reset": true,
		"meshUpserts": [
			{"id": "anchor-floor#0", "transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_floor},
			{"id": "anchor-table#0", "transform": {"pos": [0, 0, 0], "rot": [0, 0, 0, 1]}, "payloadB64": p_table},
		],
	})
	if not _assert_true(bool(sync_resp.get("ok", false)), "XR world sync upload failed: " + str(sync_resp)):
		return

	# Now connect sidecar B as late-joining Desktop client (clientType=2)
	var conn_b: Dictionary = await _desktop_transport.request_json(HTTPClient.METHOD_POST, "/bridge/connect", {
		"serverAddr": srv_addr,
		"name": "DesktopViewer",
		"clientType": 2,
	})
	if not _assert_true(bool(conn_b.get("ok", false)), "Desktop connect failed: " + str(conn_b)):
		return
	var welcome_b: Dictionary = conn_b.get("data", {})
	var room_b: Dictionary = welcome_b.get("room", {})
	if not _assert_true(int(room_b.get("worldType", 0)) == 1, "expected room.worldType=1 on late join, got " + str(room_b)):
		return
	if not _assert_true(int(room_b.get("worldOwnerPlayerId", 0)) == xr_host_pid, "expected room.worldOwnerPlayerId=%d on late join, got %s" % [xr_host_pid, str(room_b)]):
		return

	# Desktop client sends world_subscribe(true) just like WorldController._on_session_connected
	var sub_resp: Dictionary = await _desktop_transport.request_json(HTTPClient.METHOD_POST, "/bridge/world/subscribe", {"subscribed": true})
	if not _assert_true(bool(sub_resp.get("ok", false)), "world/subscribe failed: " + str(sub_resp)):
		return

	var rx_deadline := Time.get_ticks_msec() + 5000
	while _desktop_syncs.is_empty() and Time.get_ticks_msec() < rx_deadline:
		await process_frame
	if not _assert_true(not _desktop_syncs.is_empty(), "Desktop viewer did not receive xr_world_sync after subscribe"):
		return

	var mesh_world := XrMeshWorldScript.new()
	root.add_child(mesh_world)
	for sync_ev in _desktop_syncs:
		mesh_world.apply_sync(sync_ev)
	mesh_world.flush_pending_labels()

	var first_sync: Dictionary = _desktop_syncs[0]
	if not _assert_true(int(first_sync.get("worldEpoch", 0)) >= 1, "missing worldEpoch in bridged xr_world_sync: " + str(first_sync)):
		mesh_world.queue_free()
		return
	if not _assert_true(int(first_sync.get("totalChunks", 0)) == 2, "expected totalChunks=2 in bridged xr_world_sync: " + str(first_sync)):
		mesh_world.queue_free()
		return
	if not _assert_true(mesh_world.get_chunk_count() == 2 and mesh_world.get_expected_chunk_count() == 2, "expected 2 decoded XR chunks, got %d/%d" % [mesh_world.get_chunk_count(), mesh_world.get_expected_chunk_count()]):
		mesh_world.queue_free()
		return
	if not _assert_true(mesh_world.get_cluster_label_count() >= 1, "expected >=1 semantic label in XrMeshWorld"):
		mesh_world.queue_free()
		return

	print("Desktop late-join XR mesh E2E OK: chunks=%d/%d epoch=%d labels=%d" % [
		mesh_world.get_chunk_count(),
		mesh_world.get_expected_chunk_count(),
		mesh_world.last_world_epoch,
		mesh_world.get_cluster_label_count(),
	])
	mesh_world.queue_free()

	await _desktop_transport.request_json(HTTPClient.METHOD_POST, "/bridge/disconnect")
	await _xr_transport.request_json(HTTPClient.METHOD_POST, "/bridge/disconnect")
	await _xr_transport.request_json(HTTPClient.METHOD_POST, "/bridge/embedded-server/stop")
	_cleanup()

	for p in [cfg_xr, bot_xr, cfg_desk, bot_desk]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

	print("ALL XR World E2E TESTS PASSED")
	quit(0)
