extends SceneTree

const Demo = preload("res://src/world/BuiltInDemoWorldRegistry.gd")
const Avatars = preload("res://src/avatar/BuiltInVrmRegistry.gd")

var _stages: Array[String] = []
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		printerr("FAIL: ", message)
		_failed = true


func _run() -> void:
	var main = preload("res://src/ui/Main.tscn").instantiate()
	main.disable_auto_boot = true
	root.add_child(main)
	var world = main.world_ctrl
	var state = root.get_node("AppState")
	var hash_id = Demo.load_manifest().glbBlobSha256
	var welcome := {
		"playerId": 1, "seatIndex": 1,
		"room": {"worldType": 2, "worldGlbHash": hash_id},
		"players": [{"playerId": 2, "seatIndex": 2, "avatarHash": Avatars.BUILTIN_VRMS[0].sha256}]
	}
	world.model_loads.progress.connect(func(key: String, stage: String, value: int) -> void:
		_stages.append(key)
		print(key, " ", stage, " ", value)
	)
	state.apply_welcome(welcome)
	_check(main._loading_banner.visible, "joining a model world shows progress")
	_check(not world.usd_world_scene.has_world_geometry(), "welcome does not import synchronously")
	var frames := 0
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		frames += 1
		if world._remotes.has(2) and world._remotes[2].avatar_ctrl.has_vrm() and state.usd_world_phase == "ready":
			break
	_check(world.usd_world_scene.has_world_geometry(), "background import includes world colliders")
	_check(world._remotes.has(2) and world._remotes[2].avatar_ctrl.has_vrm(), "remote character replaces placeholder")
	_check(frames > 2 and _stages.has("world") and _stages.has("remote:2"), "world and remote imports yield and report progress")
	_check(not main._loading_banner.visible, "banner closes after room loading")
	print("Room loading frames: ", frames)
	state.on_ws_room_left()
	var bytes := Avatars.read_builtin_bytes(Avatars.BUILTIN_VRMS[1].sha256)
	world.load_local_vrm_bytes(bytes, "old.vrm")
	await process_frame
	await process_frame
	var result: Dictionary = await world.load_local_vrm_bytes(bytes, "new.vrm")
	_check(result.get("ok", false) and world.local_player.avatar_ctrl.avatar_label == "new.vrm", "latest local selection wins")
	state.apply_welcome(welcome)
	await process_frame
	await process_frame
	state.on_ws_room_left()
	_check(not main._loading_banner.visible, "leaving clears progress immediately")
	# Wait behind the cancelled task so any stale completion has been handled.
	await world.model_loads.submit("barrier", "test", func(_report: Callable) -> Dictionary: return {"ok": true})
	await process_frame
	_check(not world.usd_world_scene.has_world_geometry() and world._remotes.is_empty(), "leaving cancels pending world and avatar imports")
	_check(not main._loading_banner.visible, "leaving clears progress")
	main.queue_free()
	await process_frame
	await process_frame
	if not _failed:
		print("ALL AsyncModelLoading TESTS PASSED")
	quit(1 if _failed else 0)
