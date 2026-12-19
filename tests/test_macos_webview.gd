extends SceneTree

# Run with the macOS window server and a real renderer, without external sites.
const Adapter = preload("res://src/browser/NativeWebViewAdapter.gd")
const PAGE := """
document.body.style.cssText = 'margin:0;height:1500px;background:#00ff00';
document.body.innerHTML = `
<input style="position:absolute;top:10px;left:10px;width:150px;height:60px"
       oninput="document.title=this.value">
<div style="position:absolute;top:20px;left:320px;width:250px;height:200px;overflow:auto"
     onscroll="document.title='inner'"><div style="height:1200px"></div></div>`;
window.onscroll = () => document.title = 'outer';
document.title = 'ready';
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
	return ""
