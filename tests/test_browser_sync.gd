extends SceneTree

const BrowserSyncControllerScript = preload("res://src/browser/BrowserSyncController.gd")
const NativeWebViewAdapterScript = preload("res://src/browser/NativeWebViewAdapter.gd")
const BrowserChromeUiScript = preload("res://src/browser/BrowserChromeUi.gd")
const SpatialBrowserPanelScript = preload("res://src/browser/SpatialBrowserPanel.gd")
const XrSpatialUiPanelScript = preload("res://src/xr/XrSpatialUiPanel.gd")
const XrWatchUiRigScript = preload("res://src/xr/XrWatchUiRig.gd")
const XrUiPointerScript = preload("res://src/xr/XrUiPointer.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _assert_eq(got: Variant, expected: Variant, msg: String) -> bool:
	if got != expected:
		_fail("%s (got=%s expected=%s)" % [msg, str(got), str(expected)])
		return false
	return true


func _assert_near(a: float, b: float, eps: float, msg: String) -> bool:
	if absf(a - b) > eps:
		_fail("%s (got=%f expected=%f)" % [msg, a, b])
		return false
	return true


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	if not _test_url_normalization_and_scheme_security():
		return
	if not _test_drift_seek_and_time_extrapolation():
		return
	if not _test_clock_skew_and_trailing_slash_and_follower_post_load_sync():
		return
	if not _test_live_stream_suppression():
		return
	if not _test_volume_10_percent_steps_local_only():
		return
	if not _test_first_open_and_follower_sync_flow():
		return
	if not _test_uv_to_pixel_and_subquad_mapping():
		return
	if not _test_media_bridge_js_and_adapter_stub():
		return
	if not _test_desktop_crosshair_ray_and_focus_bridge():
		return
	if not await _test_web_hand_scroll():
		return
	if not await _test_desktop_web_drag():
		return
	if not await _test_browser_overlays():
		return
	if not await _test_cinema_docking():
		return
	if not await _test_chrome_ui_and_spatial_panel_smoke():
		return
	if not _test_browser_room_transition():
		return
	print("ALL BrowserSync & SpatialBrowserPanel TESTS PASSED")
	quit(0)


func _test_url_normalization_and_scheme_security() -> bool:
	if not _assert_eq(
		BrowserSyncControllerScript.normalize_input_url("bilibili.com/video/BV1xx"),
		"https://bilibili.com/video/BV1xx",
		"bare domain should prepend https://"
	):
		return false
	if not _assert_eq(
		BrowserSyncControllerScript.normalize_input_url("  https://www.bilibili.com/video/BV123?p=2  "),
		"https://www.bilibili.com/video/BV123?p=2",
		"https URL should be trimmed and preserved"
	):
		return false
	if not _assert_eq(
		BrowserSyncControllerScript.normalize_input_url("http://192.168.1.10:8080/watch"),
		"http://192.168.1.10:8080/watch",
		"http LAN URL with port should be allowed"
	):
		return false
	for bad_url in [
		"",
		"   ",
		"javascript:alert(1)",
		"JAVASCRIPT:void(0)",
		"file:///C:/Windows/System32",
		"about:blank",
		"data:text/html,<h1>x</h1>",
		"blob:https://example.com/123",
		"bilibili://video/12345",
		"intent://scan/#Intent;end",
		"snssdk://aweme/detail/1",
		"not a url with spaces",
		"https://example.com/\nnewline",
	]:
		if not _assert_eq(
			BrowserSyncControllerScript.normalize_input_url(bad_url),
			"",
			"unsafe or invalid URL must be rejected: " + bad_url
		):
			return false
	var too_long := "https://example.com/" + "a".repeat(2100)
	if not _assert_eq(
		BrowserSyncControllerScript.normalize_input_url(too_long),
		"",
		"URL exceeding MaxBrowserURLLen (2048) must be rejected"
	):
		return false
	return true


func _test_drift_seek_and_time_extrapolation() -> bool:
	var playing_state := {
		"isLive": false,
		"playing": true,
		"positionSec": 30.0,
		"durationSec": 120.0,
		"playbackRate": 1.0,
		"serverTimeMs": 100000,
	}
	var target_after_2s := BrowserSyncControllerScript.compute_target_playback_position(playing_state, 102000)
	if not _assert_near(target_after_2s, 32.0, 0.001, "playing state should extrapolate elapsed time"):
		return false

	# Clamped to duration
	var target_clamped := BrowserSyncControllerScript.compute_target_playback_position(playing_state, 500000)
	if not _assert_near(target_clamped, 120.0, 0.001, "extrapolated position should clamp to durationSec"):
		return false

	# Paused state should not extrapolate
	var paused_state := playing_state.duplicate()
	paused_state["playing"] = false
	var target_paused := BrowserSyncControllerScript.compute_target_playback_position(paused_state, 110000)
	if not _assert_near(target_paused, 30.0, 0.001, "paused state should not extrapolate"):
		return false

	# 1.5s drift threshold
	if not _assert_true(
		not BrowserSyncControllerScript.should_apply_drift_seek(30.0, 31.49, false),
		"drift < 1.5s should not seek"
	):
		return false
	if not _assert_true(
		BrowserSyncControllerScript.should_apply_drift_seek(30.0, 31.50, false),
		"drift == 1.5s should trigger seek"
	):
		return false
	if not _assert_true(
		BrowserSyncControllerScript.should_apply_drift_seek(35.0, 32.0, false),
		"negative drift >= 1.5s should trigger seek"
	):
		return false

	# End-to-end apply_remote_state drift + echo suppression
	var ctrl := BrowserSyncControllerScript.new()
	ctrl.local_player_id = 2
	ctrl.is_panel_open = true
	ctrl.local_media = {
		"url": "https://www.bilibili.com/video/BV1test",
		"title": "Test Video",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"currentTime": 40.0,
		"duration": 300.0,
		"playbackRate": 1.0,
	}
	var small_drift_dir := ctrl.apply_remote_state({
		"active": true,
		"revision": 2,
		"controllerPlayerId": 1,
		"controllerName": "Host",
		"url": "https://www.bilibili.com/video/BV1test",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"positionSec": 40.8,
		"durationSec": 300.0,
		"playbackRate": 1.0,
		"serverTimeMs": 200000,
	}, 200200)
	if not _assert_eq(small_drift_dir["seek_to"], null, "1.0s drift should not produce seek directive"):
		return false

	var big_drift_dir := ctrl.apply_remote_state({
		"active": true,
		"revision": 3,
		"controllerPlayerId": 1,
		"controllerName": "Host",
		"url": "https://www.bilibili.com/video/BV1test",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"positionSec": 45.0,
		"durationSec": 300.0,
		"playbackRate": 1.0,
		"serverTimeMs": 200000,
	}, 201000)
	if not _assert_near(float(big_drift_dir["seek_to"]), 45.0, 0.01, "5.0s drift anchored at receivedAtMs should emit seek_to=45.0"):
		return false
	if not _assert_true(ctrl.is_outbound_suppressed(201400), "outbound should be suppressed within 800ms echo window"):
		return false
	if not _assert_true(not ctrl.is_outbound_suppressed(201900), "outbound suppression should expire after 800ms"):
		return false
	return true


func _test_clock_skew_and_trailing_slash_and_follower_post_load_sync() -> bool:
	# 1. Trailing-slash URL equivalence (no reload loop between https://www.bilibili.com and https://www.bilibili.com/)
	if not _assert_true(
		BrowserSyncControllerScript.urls_equivalent("https://www.bilibili.com", "https://www.bilibili.com/"),
		"trailing slash on root URL must be treated as equivalent"
	):
		return false
	if not _assert_true(
		BrowserSyncControllerScript.urls_equivalent("HTTPS://WWW.BILIBILI.COM/video/BV1xx/", "https://www.bilibili.com/video/BV1xx"),
		"case-insensitive host and trailing path slash must be equivalent"
	):
		return false
	if not _assert_true(
		not BrowserSyncControllerScript.urls_equivalent("https://www.bilibili.com/video/BV1a", "https://www.bilibili.com/video/BV1b"),
		"distinct video URLs must not be equivalent"
	):
		return false

	var slash_ctrl := BrowserSyncControllerScript.new()
	slash_ctrl.local_player_id = 2
	slash_ctrl.is_panel_open = true
	slash_ctrl.local_media = {
		"url": "https://www.bilibili.com/",
		"title": "Bilibili",
		"hasVideo": false,
		"isLive": false,
		"playing": false,
		"currentTime": 0.0,
		"duration": 0.0,
		"playbackRate": 1.0,
	}
	var hb_dir := slash_ctrl.apply_remote_state({
		"active": true,
		"revision": 10,
		"controllerPlayerId": 1,
		"url": "https://www.bilibili.com",
		"hasVideo": false,
	}, 300000)
	if not _assert_eq(hb_dir["load_url"], "", "heartbeat with missing trailing slash must NOT trigger reload loop"):
		return false

	# 2. Client/server clock skew anchored on local receivedAtMs
	var skew_ctrl := BrowserSyncControllerScript.new()
	skew_ctrl.local_player_id = 2
	skew_ctrl.is_panel_open = true
	skew_ctrl.local_media = {
		"url": "https://www.bilibili.com/video/BV1skew",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"currentTime": 50.0,
		"duration": 300.0,
		"playbackRate": 1.0,
	}
	# Server clock is 10 seconds behind local clock; local position matches remote position (50.0s)
	var skew_dir := skew_ctrl.apply_remote_state({
		"active": true,
		"revision": 11,
		"controllerPlayerId": 1,
		"url": "https://www.bilibili.com/video/BV1skew",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"positionSec": 50.0,
		"durationSec": 300.0,
		"playbackRate": 1.0,
		"serverTimeMs": 500000,
	}, 510000)
	if not _assert_eq(skew_dir["seek_to"], null, "10s server/client clock skew must NOT cause false seek on receipt"):
		return false
	# 2.5 seconds later on local clock, target should project to 52.5s
	var projected := BrowserSyncControllerScript.compute_target_playback_position(skew_ctrl.room_state, 512500)
	if not _assert_near(projected, 52.5, 0.01, "target should project elapsed time from local receivedAtMs"):
		return false

	# 3. Follower post-load video sync (controller paused at 45.0s; follower loads page, then video reports at 0.0s playing)
	var fol := BrowserSyncControllerScript.new()
	fol.local_player_id = 20
	fol.apply_remote_state({
		"active": true,
		"revision": 12,
		"controllerPlayerId": 10,
		"url": "https://www.bilibili.com/video/BV1paused",
		"hasVideo": true,
		"isLive": false,
		"playing": false,
		"positionSec": 45.0,
		"durationSec": 240.0,
		"playbackRate": 1.0,
		"serverTimeMs": 600000,
	}, 600000)
	var open_dir := fol.on_panel_opened()
	if not _assert_eq(open_dir["load_url"], "https://www.bilibili.com/video/BV1paused", "follower open loads paused video URL"):
		return false
	# 300ms later, WebView finishes loading and reports <video> auto-playing at 0.0s (even inside echo window)
	fol.handle_local_media_report({
		"url": "https://www.bilibili.com/video/BV1paused/",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"currentTime": 0.0,
		"duration": 240.0,
		"playbackRate": 1.0,
	}, 600300)
	var post_load_dir := fol.compute_follower_sync_directive(600300)
	if not _assert_eq(post_load_dir["set_playing"], false, "follower post-load must pause to match paused controller"):
		return false
	if not _assert_near(float(post_load_dir["seek_to"]), 45.0, 0.01, "follower post-load must seek to controller position 45.0s"):
		return false

	# Live stream follower post-load must still skip play/pause and seek
	var live_fol := BrowserSyncControllerScript.new()
	live_fol.local_player_id = 20
	live_fol.apply_remote_state({
		"active": true,
		"revision": 13,
		"controllerPlayerId": 10,
		"url": "https://live.bilibili.com/22637261",
		"hasVideo": true,
		"isLive": true,
		"playing": true,
		"positionSec": 90.0,
		"serverTimeMs": 700000,
	}, 700000)
	live_fol.on_panel_opened()
	live_fol.handle_local_media_report({
		"url": "https://live.bilibili.com/22637261/",
		"hasVideo": true,
		"isLive": true,
		"playing": false,
		"currentTime": 0.0,
		"duration": 0.0,
	}, 700300)
	var live_post := live_fol.compute_follower_sync_directive(700300)
	if not _assert_eq(live_post["set_playing"], null, "live follower post-load must skip play/pause sync"):
		return false
	if not _assert_eq(live_post["seek_to"], null, "live follower post-load must skip seek sync"):
		return false

	# 4. Heartbeat must NOT reload follower after page appends tracking query params (?vd_source=...)
	var qp_fol := BrowserSyncControllerScript.new()
	qp_fol.local_player_id = 20
	qp_fol.is_panel_open = true
	var d_init := qp_fol.apply_remote_state({
		"active": true,
		"revision": 20,
		"controllerPlayerId": 10,
		"url": "https://www.bilibili.com/video/BV1track",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"positionSec": 10.0,
		"durationSec": 200.0,
		"serverTimeMs": 800000,
	}, 800000)
	if not _assert_eq(d_init["load_url"], "https://www.bilibili.com/video/BV1track", "initial follower load should load BV1track"):
		return false
	qp_fol.handle_local_media_report({
		"url": "https://www.bilibili.com/video/BV1track/?vd_source=abc&spm_id_from=333",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"currentTime": 10.2,
		"duration": 200.0,
	}, 801000)
	var d_hb_same := qp_fol.apply_remote_state({
		"active": true,
		"revision": 21,
		"controllerPlayerId": 10,
		"url": "https://www.bilibili.com/video/BV1track",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"positionSec": 13.0,
		"durationSec": 200.0,
		"serverTimeMs": 803000,
	}, 803000)
	if not _assert_eq(d_hb_same["load_url"], "", "heartbeat for same remote URL must NOT reload when page appended tracking query params"):
		return false
	if not _assert_near(float(d_hb_same["seek_to"]), 13.0, 0.01, "drift seek should still apply when page appended query params"):
		return false
	var d_new_vid := qp_fol.apply_remote_state({
		"active": true,
		"revision": 22,
		"controllerPlayerId": 10,
		"url": "https://www.bilibili.com/video/BV1next",
		"hasVideo": false,
		"isLive": false,
		"serverTimeMs": 805000,
	}, 805000)
	if not _assert_eq(d_new_vid["load_url"], "https://www.bilibili.com/video/BV1next", "navigating to a genuinely new URL must still load"):
		return false
	return true


func _test_live_stream_suppression() -> bool:
	if not _assert_true(
		not BrowserSyncControllerScript.should_apply_drift_seek(0.0, 99.0, true),
		"live stream must never trigger drift seek"
	):
		return false
	var live_pos := BrowserSyncControllerScript.compute_target_playback_position({
		"isLive": true,
		"playing": true,
		"positionSec": 50.0,
		"serverTimeMs": 1000,
	}, 9000)
	if not _assert_near(live_pos, 0.0, 0.001, "live stream target playback position should be 0"):
		return false

	var ctrl := BrowserSyncControllerScript.new()
	ctrl.local_player_id = 2
	ctrl.is_panel_open = true
	ctrl.local_media = {
		"url": "https://live.bilibili.com/22637261",
		"title": "B站直播间",
		"hasVideo": true,
		"isLive": true,
		"playing": false,
		"currentTime": 0.0,
		"duration": 0.0,
		"playbackRate": 1.0,
	}
	var live_dir := ctrl.apply_remote_state({
		"active": true,
		"revision": 5,
		"controllerPlayerId": 1,
		"url": "https://live.bilibili.com/22637261",
		"hasVideo": true,
		"isLive": true,
		"playing": true,
		"positionSec": 120.0,
		"durationSec": 0.0,
		"serverTimeMs": 100000,
	}, 105000)
	if not _assert_eq(live_dir["set_playing"], null, "live stream must skip play/pause sync"):
		return false
	if not _assert_eq(live_dir["seek_to"], null, "live stream must skip seek sync"):
		return false
	if not _assert_true(ctrl.build_seek_payload(50.0).is_empty(), "live stream must not build seek payload"):
		return false
	if not _assert_true(ctrl.build_pause_payload().is_empty(), "live stream must not build pause payload"):
		return false
	return true


func _test_volume_10_percent_steps_local_only() -> bool:
	if not _assert_eq(BrowserSyncControllerScript.step_volume_percent(-20), 0, "negative volume clamps to 0"):
		return false
	if not _assert_eq(BrowserSyncControllerScript.step_volume_percent(135), 100, "volume > 100 clamps to 100"):
		return false
	if not _assert_eq(BrowserSyncControllerScript.step_volume_percent(73), 70, "73% snaps to 70%"):
		return false
	if not _assert_eq(BrowserSyncControllerScript.step_volume_percent(76), 80, "76% snaps to 80%"):
		return false
	if not _assert_near(BrowserSyncControllerScript.volume_percent_to_float(70), 0.7, 0.001, "70% -> 0.7"):
		return false

	var sent_payloads: Array = []
	var ctrl := BrowserSyncControllerScript.new()
	ctrl.set_send_callback(func(p: Dictionary) -> void: sent_payloads.append(p))
	var emitted: Array = []
	ctrl.local_volume_changed.connect(func(pct: int, f: float) -> void: emitted.append([pct, f]))

	var v1 := ctrl.set_local_volume_percent(44)
	if not _assert_eq(v1, 40, "44% steps to 40%"):
		return false
	var v2 := ctrl.toggle_local_mute()
	if not _assert_eq(v2, 0, "mute toggles to 0%"):
		return false
	var v3 := ctrl.toggle_local_mute()
	if not _assert_eq(v3, 40, "unmute restores previous 40%"):
		return false
	if not _assert_eq(emitted.size(), 3, "local_volume_changed should emit 3 times"):
		return false
	if not _assert_eq(sent_payloads.size(), 0, "local volume adjustments must NEVER send network control payloads"):
		return false
	return true


func _test_first_open_and_follower_sync_flow() -> bool:
	var sent: Array = []
	var ctrl := BrowserSyncControllerScript.new()
	ctrl.local_player_id = 10
	ctrl.set_send_callback(func(p: Dictionary) -> void: sent.append(p))

	# First player opens when room has no active browser -> claims control via navigate
	var d_first := ctrl.on_panel_opened()
	if not _assert_eq(d_first["load_url"], BrowserSyncControllerScript.DEFAULT_URL, "first open loads default URL"):
		return false
	if not _assert_eq(sent.size(), 1, "first open should send navigate command"):
		return false
	if not _assert_eq(sent[0].get("action", ""), "navigate", "first open action should be navigate"):
		return false

	# Second player receives room browser state while closed -> badge active, no auto load
	var follower := BrowserSyncControllerScript.new()
	var follower_sent: Array = []
	follower.local_player_id = 20
	follower.set_send_callback(func(p: Dictionary) -> void: follower_sent.append(p))
	var d_closed := follower.apply_remote_state({
		"active": true,
		"revision": 1,
		"controllerPlayerId": 10,
		"controllerName": "Alice",
		"url": "https://www.bilibili.com/video/BV1abc",
		"hasVideo": true,
		"isLive": false,
		"playing": true,
		"positionSec": 12.0,
		"durationSec": 200.0,
		"serverTimeMs": BrowserSyncControllerScript.now_unix_msec(),
	})
	if not _assert_true(follower.has_active_room_session(), "follower should detect active room browser for badge"):
		return false
	if not _assert_eq(d_closed["load_url"], "", "closed follower must not auto-load until user clicks open"):
		return false

	# Follower clicks open -> loads current room URL without stealing control
	var d_open := follower.on_panel_opened()
	if not _assert_eq(d_open["load_url"], "https://www.bilibili.com/video/BV1abc", "opening follower syncs to room URL"):
		return false
	if not _assert_eq(follower_sent.size(), 0, "follower opening existing session should not steal control"):
		return false

	# Closing disposes the WebView even if the room stays on the same page.
	follower.handle_local_media_report({"url": d_open["load_url"]})
	follower.on_panel_closed()
	var reopened := follower.on_panel_opened()
	if not _assert_eq(reopened["load_url"], d_open["load_url"], "a new WebView must load the previous room URL"):
		return false
	if not _assert_eq(follower_sent.size(), 0, "reopening as a follower must not take control"):
		return false
	return true


func _test_uv_to_pixel_and_subquad_mapping() -> bool:
	# 1280x820 panel with 56px top bar and 52px bottom bar -> web cutout y=[56..768], h=712
	var content_rect := Rect2(0.0, 56.0, 1280.0, 712.0)
	var content_uv := Rect2(0.0, 56.0 / 820.0, 1.0, 712.0 / 820.0)

	# Hit on top address bar
	var top_hit := SpatialBrowserPanelScript.map_panel_uv_to_web_pixel(Vector2(0.5, 0.02), content_uv, Vector2i(1280, 720))
	if not _assert_true(not bool(top_hit["in_web"]), "top bar UV must not map inside web area"):
		return false

	# Hit on bottom video bar
	var bot_hit := SpatialBrowserPanelScript.map_panel_uv_to_web_pixel(Vector2(0.5, 0.98), content_uv, Vector2i(1280, 720))
	if not _assert_true(not bool(bot_hit["in_web"]), "bottom bar UV must not map inside web area"):
		return false

	# Center of web area
	var center_uv := Vector2(0.5, (56.0 + 712.0 * 0.5) / 820.0)
	var center_hit := SpatialBrowserPanelScript.map_panel_uv_to_web_pixel(center_uv, content_uv, Vector2i(1280, 720))
	if not _assert_true(bool(center_hit["in_web"]), "center UV must map inside web area"):
		return false
	if not _assert_near((center_hit["pixel"] as Vector2).x, 640.0, 0.5, "center X maps to 640px"):
		return false
	if not _assert_near((center_hit["pixel"] as Vector2).y, 360.0, 0.5, "center Y maps to 360px"):
		return false

	# Viewport pixel mapping
	var vp_corner := SpatialBrowserPanelScript.map_viewport_pos_to_web_pixel(Vector2(1280.0, 768.0), content_rect, Vector2i(1280, 720))
	if not _assert_true(bool(vp_corner["in_web"]), "bottom-right corner of web slot should be inside web"):
		return false
	if not _assert_near((vp_corner["pixel"] as Vector2).x, 1280.0, 0.5, "bottom-right X = 1280"):
		return false
	if not _assert_near((vp_corner["pixel"] as Vector2).y, 720.0, 0.5, "bottom-right Y = 720"):
		return false

	# Verify 1920x1080 Desktop 1080p web pixel mapping
	var d_content_rect := Rect2(0.0, 56.0, 1280.0, 692.0)
	var d_center := SpatialBrowserPanelScript.map_viewport_pos_to_web_pixel(
		Vector2(640.0, 56.0 + 346.0),
		d_content_rect,
		SpatialBrowserPanelScript.WEB_PIXEL_SIZE_DESKTOP
	)
	if not _assert_true(bool(d_center["in_web"]), "desktop 1080p center must be inside web area"):
		return false
	if not _assert_near((d_center["pixel"] as Vector2).x, 960.0, 0.5, "1080p center X = 960"):
		return false
	if not _assert_near((d_center["pixel"] as Vector2).y, 540.0, 0.5, "1080p center Y = 540"):
		return false
	if not _assert_eq(SpatialBrowserPanelScript.get_target_web_pixel_size(false), Vector2i(1920, 1080), "desktop target web size must be 1920x1080"):
		return false
	if not _assert_eq(SpatialBrowserPanelScript.get_target_web_pixel_size(true), Vector2i(1280, 720), "quest target web size must be 1280x720"):
		return false

	# Subquad local layout alignment
	var sub := SpatialBrowserPanelScript.compute_web_subquad_local_layout(Vector2(1.44, 0.92), Vector2i(1280, 820), content_rect)
	var offset: Vector3 = sub["local_offset"]
	var qsize: Vector2 = sub["quad_size"]
	if not _assert_near(offset.x, 0.0, 0.001, "full-width cutout should be centered on X"):
		return false
	if not _assert_near(qsize.x, 1.44, 0.001, "subquad width should match panel width"):
		return false
	if not _assert_near(qsize.y, 0.92 * (712.0 / 820.0), 0.001, "subquad height should match cutout ratio"):
		return false
	return true


func _test_media_bridge_js_and_adapter_stub() -> bool:
	var js := NativeWebViewAdapterScript.load_media_bridge_js()
	if not _assert_true(js.length() > 500, "browser_media_bridge.js should load non-empty script"):
		return false
	if not _assert_true(js.contains("window.__goxBrowser"), "JS bridge must expose window.__goxBrowser"):
		return false
	if not _assert_true(js.contains("live.bilibili.com"), "JS bridge must include Bilibili live detection"):
		return false
	if not _assert_true(js.contains("shadowRoot"), "JS bridge must scan Shadow DOM for Bilibili player"):
		return false
	if not _assert_true(js.contains("GoXBrowserBridge") and js.contains("chrome.webview") and js.contains("messageHandlers.goxrealm"),
		"JS bridge must support Android, Windows WebView2, and macOS WKWebView message channels"):
		return false

	var stub := NativeWebViewAdapterScript.StubWebViewAdapter.new()
	if not _assert_true(stub.initialize(1280, 720), "stub adapter should initialize"):
		return false
	var got_media: Array = []
	stub.media_state_changed.connect(func(d: Dictionary) -> void: got_media.append(d))
	stub.load_url("https://www.bilibili.com/video/BV1test")
	stub.set_local_volume(0.6)
	stub.simulate_web_message('{"type":"media_state","url":"https://www.bilibili.com/video/BV1test","hasVideo":true,"isLive":false,"playing":true,"currentTime":15.5,"duration":120.0}')
	if not _assert_eq(got_media.size(), 1, "stub web message should emit media_state_changed"):
		return false
	if not _assert_true(stub.get_eval_log().size() >= 1, "set_local_volume should invoke eval_js"):
		return false
	stub.dispose()
	return true


func _test_desktop_crosshair_ray_and_focus_bridge() -> bool:
	# 1. Captured-mouse mode always resolves ray point to exact viewport center
	var vp_1280 := Vector2(1280.0, 800.0)
	var raw_cursor := Vector2(142.0, 688.0)
	var captured_pt := SpatialBrowserPanelScript.resolve_desktop_ray_screen_pos(true, vp_1280, raw_cursor)
	if not _assert_eq(captured_pt, Vector2(640.0, 400.0), "captured mode must cast ray from exact viewport center (1280x800)"):
		return false

	var vp_1080 := Vector2(1920.0, 1080.0)
	var captured_1080 := SpatialBrowserPanelScript.resolve_desktop_ray_screen_pos(true, vp_1080, Vector2(10.0, 10.0))
	if not _assert_eq(captured_1080, Vector2(960.0, 540.0), "captured mode must cast ray from exact viewport center (1920x1080)"):
		return false

	# 2. Free-cursor mode preserves exact raw mouse cursor coordinates
	var free_pt := SpatialBrowserPanelScript.resolve_desktop_ray_screen_pos(false, vp_1280, raw_cursor)
	if not _assert_eq(free_pt, raw_cursor, "free-cursor mode must cast ray from actual mouse cursor position"):
		return false

	# 3. Media bridge JS & adapter text_focus signal for web <input> detection in crosshair mode
	var js := NativeWebViewAdapterScript.load_media_bridge_js()
	if not _assert_true(js.contains("blurActiveInput") and js.contains("textInputFocused"),
		"browser_media_bridge.js must expose textInputFocused and blurActiveInput"):
		return false

	var stub := NativeWebViewAdapterScript.StubWebViewAdapter.new()
	stub.initialize(1920, 1080)
	var focus_events: Array = []
	stub.text_input_focus_changed.connect(func(f: bool) -> void: focus_events.append(f))
	stub.simulate_web_message('{"type":"text_focus","focused":true}')
	stub.simulate_web_message('{"type":"text_focus","focused":true}') # duplicate must not re-emit
	stub.blur_active_input()
	if not _assert_eq(focus_events, [true, false], "text_focus and blur_active_input must emit deduplicated focus transitions"):
		return false
	stub.simulate_web_message('{"type":"media_state","url":"https://www.bilibili.com","hasVideo":false,"textInputFocused":true}')
	stub.load_url("https://www.bilibili.com/video/BV1next") # navigation resets text focus
	if not _assert_eq(focus_events, [true, false, true, false], "load_url must reset web text input focus"):
		return false
	stub.dispose()
	return true


func _test_web_hand_scroll() -> bool:
	var panel := XrSpatialUiPanelScript.new()
	panel.configure(Vector2i(1280, 800), Vector2(1.44, 0.9), 1.5)
	root.add_child(panel)
	var chrome := BrowserChromeUiScript.new()
	chrome.web_pixel_size = Vector2i(1280, 720)
	panel.mount_control(chrome)
	panel.hand_touch_control = chrome.get_web_slot()
	await process_frame
	await process_frame

	var kinds: Array = []
	var positions: Array[Vector2] = []
	var flings: Array[float] = []
	panel.hand_scroll_released.connect(func(speed: float) -> void: flings.append(speed))
	chrome.web_pointer_event.connect(func(kind: int, x: float, y: float, _button: int, _wheel: float) -> void:
		kinds.append(kind)
		positions.append(Vector2(x, y))
	)
	panel.dispatch_pointer(Vector3.ZERO, true, true, false, 0.0, true)
	kinds.clear()
	positions.clear()
	panel.dispatch_pointer(Vector3.UP * 0.06, true, false, false, 0.0, true)
	panel.dispatch_pointer(Vector3.UP * 0.12, true, false, false, 0.0, true)
	panel.dispatch_pointer(Vector3.ZERO, false, false, true, 0.0, true)
	var expected := [
		NativeWebViewAdapterScript.POINTER_MOVE,
		NativeWebViewAdapterScript.POINTER_MOVE,
		NativeWebViewAdapterScript.POINTER_CANCEL,
	]
	if not _assert_eq(kinds, expected, "pinch scroll must not inject a wheel or unfiltered touch release"):
		return false
	if not _assert_true(positions[0].y > positions[1].y and positions[1].y > 0.0 and positions[1] == positions[2],
			"scroll stays under the hand and ends at the last held point"):
		return false

	panel.dispatch_pointer(Vector3.ZERO, true, true, false, 0.0, true)
	panel.dispatch_pointer(Vector3.DOWN * 0.08, true, false, false, 0.0, true)
	panel.clear_hover()
	if not _assert_eq(kinds.back(), NativeWebViewAdapterScript.POINTER_CANCEL, "tracking loss cancels the touch"):
		return false
	panel.dispatch_pointer(Vector3.ZERO, true, true, false, 0.0, true)
	panel.dispatch_pointer(Vector3.ZERO, false, false, true, 0.0, true)
	if not _assert_eq(kinds.back(), NativeWebViewAdapterScript.POINTER_UP, "a tap after scrolling still clicks"):
		return false
	if not _assert_true(flings.is_empty(), "short samples, lost tracking and taps must not start inertia"):
		return false

	# Replay a timed flick without depending on the test runner's frame rate.
	panel._hand_scroll_samples = [Vector2(0, 200), Vector2(20, 180), Vector2(40, 160), Vector2(60, 140)]
	if not _assert_near(panel._hand_scroll_velocity(80), 750.0, 0.1, "upward flick carries the page down"):
		return false
	if not _assert_eq(panel._hand_scroll_velocity(160), 0.0, "a pause before release suppresses inertia"):
		return false
	panel._hand_scroll_samples[-1].y = 210
	if not _assert_eq(panel._hand_scroll_velocity(80), 0.0, "a reversal must not fling in the old direction"):
		return false
	panel.queue_free()
	await process_frame
	return true


func _test_browser_room_transition() -> bool:
	var app := root.get_node("AppState")
	var bridge := root.get_node("BridgeClient")
	var panel := SpatialBrowserPanelScript.new()
	root.add_child(panel)
	var original := {"roomId": 0, "revision": 20, "active": true, "url": "https://example.org/old"}
	app.apply_welcome({"serverId": "a", "playerId": 1, "room": {"roomId": 0}, "browser": original})
	panel.open_browser()
	var previous := panel.adapter
	panel.sync_ctrl.set_local_volume_percent(30)
	panel._queued_control_payload = {"action": "play", "url": original.url}
	app.on_ws_room_switched({"room": {"roomId": 4}})
	if not _assert_true(previous != panel.adapter and panel._queued_control_payload.is_empty(), "discard old view and pending controls"):
		return false
	if not _assert_eq(panel.adapter.get_current_url(), BrowserSyncControllerScript.DEFAULT_URL, "empty room starts on local homepage"):
		return false
	bridge._on_ws_text_received(JSON.stringify({"type": "browser_state", "data": original}))
	if not _assert_true(app.room_browser_state.is_empty() and panel.sync_ctrl.room_state.is_empty(), "late room state ignored"):
		return false
	var target := {"roomId": 4, "revision": 1, "active": true, "url": "https://example.org/new"}
	app.apply_welcome({"serverId": "b", "playerId": 2, "room": {"roomId": 4}, "browser": target})
	bridge._on_ws_text_received(JSON.stringify({"type": "browser_state", "data": {"serverId": "a", "roomId": 4, "revision": 22, "active": true, "url": original.url}}))
	if not _assert_eq(panel.adapter.get_current_url(), target.url, "same room number on a different server uses its own snapshot"):
		return false
	if not _assert_eq(panel.sync_ctrl.local_volume_percent, 30, "local volume survives room switch"):
		return false
	app.on_ws_room_left()
	panel.queue_free()
	return true


func _test_desktop_web_drag() -> bool:
	var panel := SpatialBrowserPanelScript.new()
	root.add_child(panel)
	var adapter := NativeWebViewAdapterScript.StubWebViewAdapter.new()
	adapter.initialize(1920, 1080)
	panel.adapter = adapter
	panel.open_browser()
	await process_frame
	var viewport := panel.get_chrome_panel().get_sub_viewport()
	var events := adapter.get_pointer_log()
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	button.position = Vector2(560, 400)
	viewport.push_input(button, true)
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = Vector2(562, 396)
	viewport.push_input(motion, true)
	if not _assert_true(events.is_empty(), "hold small movements until the drag direction is clear"):
		return false
	motion.position = Vector2(570, 300)
	viewport.push_input(motion, true)
	motion.position = Vector2(620, 330)
	viewport.push_input(motion, true)
	button.pressed = false
	button.position = motion.position
	viewport.push_input(button, true)
	if not _assert_eq(events.size(), 2, "scrolling must not send clicks or held mouse moves"):
		return false
	for event in events:
		if not _assert_eq(event.kind, NativeWebViewAdapterScript.POINTER_WHEEL, "vertical drag sends only wheel events"):
			return false
	if not _assert_true(events[0].wheel_y < 0 and events[1].wheel_y > 0, "vertical drag follows the cursor in both directions"):
		return false
	if not _assert_eq(events[0].x, events[1].x, "keep the same scroll target"):
		return false

	events.clear()
	button.pressed = true
	viewport.push_input(button, true)
	button.pressed = false
	button.position += Vector2(2, 1)
	viewport.push_input(button, true)
	var kinds := func(event: Dictionary) -> int: return event.kind
	var click := [NativeWebViewAdapterScript.POINTER_DOWN, NativeWebViewAdapterScript.POINTER_UP]
	if not _assert_eq(events.map(kinds), click, "a tap still clicks once"):
		return false
	events.clear()
	button.pressed = true
	viewport.push_input(button, true)
	motion.position = button.position + Vector2(90, 3)
	viewport.push_input(motion, true)
	panel.chrome_ui.pointer_exited()
	var drag := [NativeWebViewAdapterScript.POINTER_DOWN, NativeWebViewAdapterScript.POINTER_MOVE, NativeWebViewAdapterScript.POINTER_UP]
	if not _assert_eq(events.map(kinds), drag, "horizontal selection releases when the pointer leaves"):
		return false
	panel.close_browser()
	panel.queue_free()
	return true


func _test_browser_overlays() -> bool:
	var panel := SpatialBrowserPanelScript.new()
	root.add_child(panel)
	panel.open_browser()
	var ui := panel.chrome_ui
	var viewport := panel.get_chrome_panel().get_sub_viewport()
	var original_pose := panel.get_chrome_panel().global_transform
	var original_adapter := panel.adapter
	await process_frame
	var content := ui.get_content_rect_px()
	ui.set_media_state({"hasVideo": true, "duration": 120.0})
	await process_frame
	if not _assert_eq(ui.get_content_rect_px(), content, "playback controls must not resize the page"):
		return false
	ui.get_url_line_edit().grab_focus()
	if not _assert_true(ui._idle_timer.is_stopped(), "editing the address keeps the bars visible"):
		return false
	ui.clear_all_focus()
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.position = ui._seek_slider.get_global_rect().get_center()
	button.pressed = true
	viewport.push_input(button, true)
	if not _assert_true(ui._idle_timer.is_stopped(), "dragging the seek slider suspends the timer"):
		return false
	button.pressed = false
	viewport.push_input(button, true)
	if not _assert_true(ui._idle_timer.time_left > 2.9, "release restarts the idle period"):
		return false

	ui._idle_timer.start(0.02)
	await create_timer(0.25).timeout
	ui.set_media_state({"hasVideo": true, "playing": true})
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(500, 300)
	viewport.push_input(motion, true)
	if not _assert_true(not ui._bars.visible and not ui._controls_shown, "polls and ray drift must not wake controls"):
		return false
	motion.position.y = 12
	viewport.push_input(motion, true)
	if not _assert_true(ui._controls_shown, "entering the top edge wakes controls"):
		return false

	ui._idle_timer.wait_time = BrowserChromeUiScript.CONTROLS_IDLE_SEC
	panel.set_desktop_fullscreen(true)
	await process_frame
	await process_frame
	if not _assert_true(panel.is_desktop_input_blocking() and not panel.get_chrome_panel().visible, "fullscreen owns desktop input and hides the 3D panel"):
		return false
	ui._idle_timer.start(0.02)
	await create_timer(0.25).timeout
	var clicks: Array[int] = []
	ui.web_pointer_event.connect(func(kind: int, _x: float, _y: float, _btn: int, _wheel: float) -> void:
		clicks.append(kind)
	)
	button.position = root.get_visible_rect().get_center()
	for pressed in [true, false]:
		button.pressed = pressed
		root.push_input(button, true)
	if not _assert_true(ui._controls_shown and clicks.is_empty(), "first fullscreen click only wakes controls"):
		return false
	var scrolls: Array[Vector2] = []
	ui.web_scroll_requested.connect(func(_pixel: Vector2, delta: Vector2) -> void:
		scrolls.append(delta)
	)
	ui._hide_controls()
	button.pressed = true
	root.push_input(button, true)
	motion.position = button.position + Vector2(0, -60)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	button.pressed = false
	button.position = motion.position
	root.push_input(button, true)
	if not _assert_true(ui._controls_shown and clicks.is_empty() and not scrolls.is_empty(), "dragging with hidden controls scrolls without clicking"):
		return false
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape, true)
	if not _assert_true(not panel.is_desktop_fullscreen() and panel.get_chrome_panel().visible, "Esc returns to 3D"):
		return false
	if not _assert_true(panel.adapter == original_adapter and panel.get_chrome_panel().global_transform == original_pose, "switching modes preserves the browser and pose"):
		return false
	panel.set_desktop_fullscreen(true)
	panel.set_xr_mode(true)
	if not _assert_true(not panel.is_desktop_fullscreen() and not ui._fullscreen_btn.visible, "XR removes the desktop overlay and button"):
		return false
	panel.close_browser()
	panel.queue_free()
	await process_frame
	return true


func _test_cinema_docking() -> bool:
	var panel := SpatialBrowserPanelScript.new()
	root.add_child(panel)
	var surface := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(5.6, 3.15)
	surface.mesh = quad
	surface.position = Vector3(0, 2.075, -4.35)
	root.add_child(surface)
	panel.sync_ctrl.room_state = {"active": true, "url": "https://example.org/cinema"}
	panel.set_cinema_screen(surface, 7)
	await create_timer(0.45).timeout
	var chrome := panel.get_chrome_panel()
	var adapter := panel.adapter
	if not _assert_true(panel.is_browser_open() and panel.is_cinema_docked(), "cinema entry opens the browser on the screen"):
		return false
	if not _assert_true(chrome.global_position.is_equal_approx(Vector3(0, 2.075, -4.335)) and chrome.get_physical_size() == quad.size, "browser fits the cinema surface"):
		return false
	panel.set_xr_mode(true)
	var ray := XrUiPointerScript.new()
	var seat := Vector3(-2.8, 1.3, 4.0)
	var hit := ray._raycast_panels(seat, seat.direction_to(chrome.global_position), panel.get_interactive_panels())
	ray.free()
	if not _assert_true(hit.get("panel") == chrome and not chrome.grip_repositionable and not panel.get_drag_handle().visible, "back seats can point at the fixed screen without dragging it"):
		return false
	panel.chrome_ui._cinema_btn.pressed.emit()
	surface.rotate_y(0.5)
	panel.set_cinema_screen(surface, 7)
	if not _assert_true(not panel.is_cinema_docked() and panel.get_drag_handle().visible, "world refresh preserves the floating override"):
		return false
	panel.chrome_ui._cinema_btn.pressed.emit()
	var expected := surface.global_transform.translated_local(Vector3.BACK * 0.015)
	if not _assert_true(chrome.global_transform.is_equal_approx(expected) and panel.adapter == adapter, "redocking follows rotation without recreating the WebView"):
		return false
	panel.close_browser()
	panel.set_cinema_screen(surface, 7)
	if not _assert_true(panel._cinema_open_timer.is_stopped(), "manual close prevents auto-reopen"):
		return false
	panel.open_browser()
	panel.set_cinema_screen(null)
	if not _assert_true(panel.is_browser_open() and not panel.chrome_ui._cinema_btn.visible and panel.get_drag_handle().visible, "leaving the cinema restores a normal browser"):
		return false
	panel.cleanup_on_room_leave()
	panel.queue_free()
	surface.queue_free()
	await process_frame
	return true


func _test_chrome_ui_and_spatial_panel_smoke() -> bool:
	var panel := SpatialBrowserPanelScript.new()
	root.add_child(panel)
	var desktop_root := Control.new()
	desktop_root.size = Vector2(1280, 800)
	root.add_child(desktop_root)
	panel.attach_desktop_ui_root(desktop_root)
	await process_frame

	# Verify generalized OpenXR layer API returns false gracefully in headless mode (QuadMesh fallback)
	var xr_origin := XROrigin3D.new()
	root.add_child(xr_origin)
	var chrome_panel := panel.get_chrome_panel()
	var layer_ok := chrome_panel.enable_openxr_layer(xr_origin, -4)
	if not _assert_true(not layer_ok, "headless OpenXRCompositionLayerQuad should gracefully fall back to QuadMesh"):
		return false

	# Verify XrWatchUiRig registers browser interactive panels when open in XR mode
	var rig := XrWatchUiRigScript.new()
	root.add_child(rig)
	rig.set_browser_panel(panel)
	panel.set_xr_mode(true, xr_origin, -4)
	panel.open_browser(Vector3(0.0, 1.6, 0.0), Quaternion.IDENTITY, true)
	await process_frame
	var interactive := rig.get_interactive_panels()
	if not _assert_true(interactive.has(panel.get_chrome_panel()), "XrWatchUiRig must include open browser chrome panel"):
		return false
	if not _assert_true(interactive.has(panel.get_drag_handle()), "XrWatchUiRig must include open browser drag handle"):
		return false

	# Switch back to desktop mode: stays 3D world-fixed & repositionable in world space
	panel.set_xr_mode(false)
	if not _assert_true(panel.is_desktop_open(), "panel should be open in desktop 3D mode after exiting XR"):
		return false
	if not _assert_true(panel.get_chrome_panel().visible and panel.get_drag_handle().visible, "desktop 3D browser must show 3D chrome panel and bottom drag handle"):
		return false
	panel.recenter_in_world(Vector3(1.0, 1.6, 2.0), Quaternion.IDENTITY, 2.35)
	var placed := panel.get_chrome_panel().global_position
	if not _assert_near(placed.x, 1.0, 0.05, "recenter_in_world places browser in front of player X"):
		return false
	if not _assert_near(placed.z, 2.0 - 2.35, 0.05, "recenter_in_world places browser 2.35m in front of player Z"):
		return false
	var dragged_xf := SpatialBrowserPanelScript.compute_world_drag_transform(
		panel.get_chrome_panel().global_transform,
		Vector3(1.0, 1.6, 2.0),
		Vector3(0.4, 0.0, -1.0).normalized(),
		3.0,
		Vector3(0.0, -0.65, 0.0)
	)
	if not _assert_true(dragged_xf.origin.x > placed.x + 0.5, "desktop 3D drag should reposition browser along ray"):
		return false
	var vol_slider := panel.chrome_ui.get_volume_slider()
	if not _assert_true(vol_slider != null and is_equal_approx(vol_slider.step, 10.0) and vol_slider.max_value == 100.0, "chrome UI must have 10%-stepped draggable volume slider"):
		return false
	panel.cleanup_on_room_leave()
	if not _assert_true(not panel.is_browser_open(), "cleanup_on_room_leave must close browser"):
		return false

	rig.queue_free()
	xr_origin.queue_free()
	panel.queue_free()
	desktop_root.queue_free()
	await process_frame
	return true
