extends SceneTree

# Run with the macOS window server and a real renderer, without external sites.
const Adapter = preload("res://src/browser/NativeWebViewAdapter.gd")
const BrowserPanel = preload("res://src/browser/SpatialBrowserPanel.gd")
const PAGE := """
document.body.style.cssText = 'margin:0;height:1500px;background:#00ff00';
document.body.innerHTML = `
<input style="position:absolute;top:10px;left:10px;width:150px;height:60px"
       oninput="document.title=this.value">
<div style="position:absolute;top:20px;left:320px;width:250px;height:200px;overflow:auto"
     onscroll="document.title='inner'"><div style="height:1200px"></div></div>`;
window.onscroll = () => document.title = 'outer';
requestAnimationFrame(() => requestAnimationFrame(() => document.title = 'ready'));
"""

var browser: Adapter


func _initialize() -> void:
	_run.call_deferred()


func _wait_for(check: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		browser.poll_frame()
		if check.call():
			return true
	return false


func _run() -> void:
	if not OS.has_feature("macos") or DisplayServer.get_name() == "headless":
		print("SKIP: macOS WebView requires a graphical session")
		quit()
		return
	browser = Adapter.create_for_platform()
	var error := await _exercise_browser()
	browser.dispose()
	if error.is_empty():
		var camera := Camera3D.new()
		camera.position.y = 1.6
		root.add_child(camera)
		var panel := BrowserPanel.new()
		root.add_child(panel)
		# Keep the panel on a local document instead of navigating to the default site.
		panel.sync_ctrl.room_state = {"active": true, "url": "about:blank"}
		panel.open_browser(camera.position, Quaternion.IDENTITY)
		browser = panel.adapter
		error = await _exercise_trackpad(panel, camera)
		panel.close_browser()
		panel.queue_free()
		camera.queue_free()
	if not error.is_empty():
		printerr("FAIL: ", error)
		quit(1)
		return
	# Closing with a snapshot in flight must not call into a deleted backend.
	for i in 5:
		browser = Adapter.create_for_platform()
		if not browser.initialize(640, 360):
			printerr("FAIL: cannot reopen WKWebView")
			quit(1)
			return
		browser.poll_frame()
		browser.dispose()
		await process_frame
	await create_timer(0.2).timeout
	print("ALL macOS WebView TESTS PASSED")
	quit()


func _exercise_browser() -> String:
	if browser.get_backend_name() != "gdext_webview" or not browser.initialize(640, 360):
		return "native GoxWebView failed to load"
	browser.eval_js(PAGE)
	if not await _wait_for(func(): return browser.get_current_title() == "ready"):
		return "WKWebView did not render the test document"
	if not await _wait_for(func():
		var texture := browser.get_texture()
		if texture == null or texture.get_size() != Vector2(640, 360):
			return false
		var pixel := texture.get_image().get_pixel(240, 80)
		return pixel.g > 0.95 and pixel.r < 0.05 and pixel.b < 0.05):
		return "missing webpage texture"
	browser.inject_media_bridge()
	browser.inject_pointer(Adapter.POINTER_DOWN, 60, 40, Adapter.BUTTON_LEFT)
	browser.inject_pointer(Adapter.POINTER_UP, 60, 40, Adapter.BUTTON_LEFT)
	if not await _wait_for(func(): return browser._web_text_input_focused):
		return "click or text focus bridge failed"
	browser.inject_key(KEY_A, 97, true)
	browser.inject_key(KEY_A, 97, false)
	if not await _wait_for(func(): return browser.get_current_title() == "a"):
		return "text input failed"
	browser.inject_pointer(Adapter.POINTER_WHEEL, 410, 95, Adapter.BUTTON_NONE, -1)
	if not await _wait_for(func(): return browser.get_current_title() == "inner"):
		return "wheel did not scroll the targeted inner element"
	var game_size := root.size
	browser.resize(720, 460)
	if not await _wait_for(func(): return browser.get_texture().get_size() == Vector2(720, 460)):
		return "web texture did not resize"
	if root.size != game_size:
		return "resizing the web texture resized the game window"
	return ""


func _pan(at: Vector2, delta: Vector2) -> void:
	var event := InputEventPanGesture.new()
	event.position = at
	event.delta = delta
	root.push_input(event, true)


func _pinch(at: Vector2, factor: float) -> void:
	var event := InputEventMagnifyGesture.new()
	event.position = at
	event.factor = factor
	root.push_input(event, true)


func _exercise_trackpad(panel: BrowserPanel, camera: Camera3D) -> String:
	browser.eval_js("""
		document.body.style.cssText = 'margin:0;height:3000px';
		document.body.innerHTML = `<div style="position:absolute;top:200px;left:500px;width:600px;height:550px;overflow:auto"
			onscroll="document.title=this.scrollLeft+','+this.scrollTop">
			<div style="width:2000px;height:8000px;background:repeating-linear-gradient(#fff,#246 97px)"></div></div>`;
		window.onscroll = () => document.title = 'outer';
		requestAnimationFrame(() => requestAnimationFrame(() => document.title = 'ready'));
	""")
	if not await _wait_for(func(): return browser.get_current_title() == "ready"):
		return "trackpad document failed to load"
	var chrome := panel.get_chrome_panel()
	var handle := panel.get_drag_handle()
	var size := chrome.get_physical_size()
	var cursor := camera.unproject_position(chrome.to_global(Vector3(-0.2, 0.1, 0)))
	var original := chrome.global_transform
	_pan(cursor, Vector2(17, 12))
	if not await _wait_for(func(): return browser.get_current_title() == "17,12"):
		return "two-axis pan missed the nested area, got " + browser.get_current_title()
	if not chrome.global_transform.is_equal_approx(original):
		return "page scrolling moved the panel"

	_pinch(cursor, 1.25)
	if not chrome.get_physical_size().is_equal_approx(size * 1.25):
		return "pinch did not scale both panel dimensions"
	var anchor := camera.unproject_position(chrome.to_global(Vector3(-0.2, 0.1, 0) * 1.25))
	if anchor.distance_to(cursor) > 0.1:
		return "pinch lost the point under the cursor"
	_pan(cursor, Vector2(-2, -4))
	if not await _wait_for(func(): return browser.get_current_title() == "15,8"):
		return "scrolling after pinch missed the original target"
	_pinch(cursor, 0.8)
	if not chrome.get_physical_size().is_equal_approx(size):
		return "pinch did not restore panel size"

	# Measure changing website textures, not just the game's frame rate.
	var updates: Array[int] = []
	var record := func(_tex: Texture2D): updates.append(Time.get_ticks_msec())
	browser.texture_updated.connect(record)
	var start := Time.get_ticks_msec()
	var ticks := 0
	while Time.get_ticks_msec() - start < 1000:
		_pan(cursor, Vector2(0, 8))
		await process_frame
		ticks += 1
	browser.texture_updated.disconnect(record)
	var longest_gap := 0
	for i in range(1, updates.size()):
		longest_gap = maxi(longest_gap, updates[i] - updates[i - 1])
	print("Scrolling: %d web frames in %d game frames, longest gap %d ms" % [updates.size(), ticks, longest_gap])
	if updates.size() < 3:
		return "web texture stalled during sustained scrolling"

	var bar := camera.unproject_position(handle.global_position)
	_pan(bar, Vector2(0, 100))
	if chrome.global_position.z <= original.origin.z or camera.unproject_position(handle.global_position).distance_to(bar) > 0.1:
		return "hover scrolling did not pull the handle along the cursor ray"
	_pan(bar, Vector2(0, -100))
	if not chrome.global_transform.is_equal_approx(original):
		return "reversing the gesture did not restore the original pose"
	_pinch(Vector2.ZERO, 1.5)
	if not chrome.get_physical_size().is_equal_approx(size):
		return "pinching outside the browser resized the panel"
	return ""
