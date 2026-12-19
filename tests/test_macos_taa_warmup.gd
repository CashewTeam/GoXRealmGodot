extends SceneTree

# Run without --headless. Use a fresh process so earlier draws cannot prime TAA.
const Demo = preload("res://src/world/BuiltInDemoWorldRegistry.gd")
const Avatars = preload("res://src/avatar/BuiltInVrmRegistry.gd")


func _initialize() -> void:
	_run.call_deferred()


func _pipeline_counts() -> Vector2i:
	return Vector2i(
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW)
	)


func _run() -> void:
	if not OS.has_feature("macos") or DisplayServer.get_name() == "headless" \
			or RenderingServer.get_current_rendering_driver_name() != "metal" \
			or RenderingServer.get_current_rendering_method() != "forward_plus":
		print("SKIP: TAA warmup requires macOS Metal Forward+")
		quit()
		return

	var main = preload("res://src/ui/Main.tscn").instantiate()
	main.disable_auto_boot = true
	root.add_child(main)
	# Exercise startup from MSAA even if the user normally starts with TAA.
	var started_with_taa := root.use_taa
	main._apply_video_settings({"aa_mode": "msaa_4x"}, false)
	if started_with_taa:
		main._prewarm_macos_taa()
	await RenderingServer.frame_post_draw
	await process_frame
	if root.use_taa or root.msaa_3d != Viewport.MSAA_4X \
			or not main.find_children("*", "SubViewport", false, false).is_empty():
		printerr("FAIL: warmup changed the main viewport or left a SubViewport behind")
		quit(1)
		return

	var state = root.get_node("AppState")
	state.apply_welcome({
		"playerId": 1, "seatIndex": 1,
		"room": {"worldType": 2, "worldGlbHash": Demo.load_manifest().glbBlobSha256},
		"players": [{"playerId": 2, "seatIndex": 2, "avatarHash": Avatars.BUILTIN_VRMS[0].sha256}]
	})
	var world = main.world_ctrl
	var deadline := Time.get_ticks_msec() + 120000
	while state.usd_world_phase != "ready" or not world._remotes.has(2) or not world._remotes[2].avatar_ctrl.has_vrm():
		if Time.get_ticks_msec() >= deadline:
			printerr("FAIL: classroom and VRM did not load")
			await world.model_loads.shutdown()
			quit(1)
			return
		await process_frame
	# Let newly loaded surfaces draw before taking the baseline.
	for frame in 2:
		await RenderingServer.frame_post_draw
	var before := _pipeline_counts()
	var start := Time.get_ticks_msec()
	main._apply_video_settings({"aa_mode": "taa"}, false)
	await RenderingServer.frame_post_draw
	var elapsed := Time.get_ticks_msec() - start
	await RenderingServer.frame_post_draw
	var after := _pipeline_counts()
	print("TAA first frame: ", elapsed, " ms, (surface, draw): ", before, " -> ", after)
	await world.model_loads.shutdown()
	if not root.use_taa or before.x == 0 or after != before:
		printerr("FAIL: TAA did not activate with precompiled pipelines")
		quit(1)
		return
	print("ALL macOS TAA warmup TESTS PASSED")
	quit()
