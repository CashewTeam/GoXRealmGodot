extends SceneTree

const VideoSettingsScript = preload("res://src/ui/VideoSettings.gd")
const VideoSettingsPanelScript = preload("res://src/ui/hud/VideoSettingsPanel.gd")
const MainMenuScript = preload("res://src/ui/menu/MainMenu.gd")
const UiTheme = preload("res://src/ui/UiTheme.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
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
	if not _test_normalization_and_scale_math():
		return
	if not _test_config_roundtrip():
		return
	if not _test_viewport_application():
		return
	if not await _test_esc_video_settings_ui():
		return
	print("ALL VideoSettings TESTS PASSED")
	quit(0)


func _test_normalization_and_scale_math() -> bool:
	# The Quest 2 panel and OpenXR recommendation have different aspect ratios.
	var recommended := Vector2(1440, 1584)
	var panel := Vector2i(1832, 1920)
	var native := VideoSettingsScript.quest_native_multiplier(recommended, panel)
	if not _assert_near(native * recommended.y, panel.y, 0.001, "Quest 100% fits the panel height"):
		return false
	if not _assert_true(native * recommended.x <= panel.x, "Quest 100% stays within panel width"):
		return false
	if not _assert_near(VideoSettingsScript.quest_native_multiplier(recommended, Vector2i.ZERO), 1.0, 0.001, "missing panel uses runtime recommendation"):
		return false
	var eye_size := Vector2i(recommended * native)
	for scale: float in VideoSettingsScript.QUEST_SCALES:
		var region := VideoSettingsScript.quest_render_region(eye_size, scale)
		if scale == 1.0:
			if not _assert_true(region == Rect2i(), "100% clears any previous OpenXR region"):
				return false
			continue
		if not _assert_true(region.position + region.end == eye_size, "Quest render region stays centered"):
			return false
		var error := (Vector2(region.size) - Vector2(eye_size) * scale).abs()
		if not _assert_true(error.x <= 1.0 and error.y <= 1.0, "both axes use the same scale within pixel rounding"):
			return false
	var n := VideoSettingsScript.normalize_settings({
		"render_scale": 1.37,
		"aa_mode": "taa",
		"anisotropy": 99,
		"window_mode": "borderless",
		"fullscreen_resolution": "1920x1080",
	})
	if not _assert_near(float(n["render_scale"]), 1.35, 1e-4, "render_scale snap 0.05"):
		return false
	if not _assert_true(str(n["aa_mode"]) == "taa", "aa_mode should normalize to taa"):
		return false
	if not _assert_true(int(n["anisotropy"]) == 4, "anisotropy should clamp to 4"):
		return false
	if not _assert_true(str(n["window_mode"]) == "borderless", "window_mode borderless"):
		return false
	if not _assert_true(str(n["fullscreen_resolution"]) == "1920x1080", "fullscreen_resolution 1920x1080"):
		return false

	var bad := VideoSettingsScript.normalize_settings({
		"render_scale": 0.1,
		"aa_mode": "bogus",
		"anisotropy": -3,
		"window_mode": "unknown",
		"fullscreen_resolution": "not_a_res",
	})
	if not _assert_near(float(bad["render_scale"]), 0.5, 1e-4, "render_scale floor 0.5"):
		return false
	if not _assert_true(str(bad["aa_mode"]) == "msaa_4x", "invalid aa_mode fallback"):
		return false
	if not _assert_true(int(bad["anisotropy"]) == 0, "anisotropy floor 0"):
		return false
	if not _assert_true(str(bad["window_mode"]) == "windowed", "invalid window_mode fallback"):
		return false
	if not _assert_true(str(bad["fullscreen_resolution"]) == "native", "invalid res fallback"):
		return false

	# Presets filtering for 1920x1080 monitor excludes 4K/1440p
	var presets := VideoSettingsScript.build_resolution_presets(Vector2i(1920, 1080))
	var ids: Array[String] = []
	for p in presets:
		ids.append(str(p["id"]))
	if not _assert_true(ids[0] == "native" and ids.has("1920x1080") and ids.has("1280x720"), "missing 1080p/720p presets: %s" % str(ids)):
		return false
	if not _assert_true(not ids.has("3840x2160") and not ids.has("2560x1440"), "4K/1440p should filter out on 1080p screen: %s" % str(ids)):
		return false

	# Effective 3D scale: 720p fullscreen on 1440p monitor at 100% render_scale = 0.5
	var fs_720 := {
		"render_scale": 1.0,
		"window_mode": "exclusive_fullscreen",
		"fullscreen_resolution": "1280x720",
	}
	if not _assert_near(VideoSettingsScript.compute_effective_3d_scale(fs_720, Vector2i(2560, 1440)), 0.5, 1e-4, "720p on 1440p effective scale"):
		return false
	# Windowed mode ignores fullscreen_resolution
	var win_720 := {
		"render_scale": 1.5,
		"window_mode": "windowed",
		"fullscreen_resolution": "1280x720",
	}
	if not _assert_near(VideoSettingsScript.compute_effective_3d_scale(win_720, Vector2i(1280, 800)), 1.5, 1e-4, "windowed ignores fullscreen_resolution"):
		return false
	# Native fullscreen uses base render_scale
	var fs_native := {
		"render_scale": 0.85,
		"window_mode": "exclusive_fullscreen",
		"fullscreen_resolution": "native",
	}
	if not _assert_near(VideoSettingsScript.compute_effective_3d_scale(fs_native, Vector2i(2560, 1440)), 0.85, 1e-4, "native fullscreen uses render_scale"):
		return false

	return true


func _test_config_roundtrip() -> bool:
	var tmp_path := "user://test_video_settings.cfg"
	var sample := {
		"render_scale": 1.25,
		"aa_mode": "msaa_4x_fxaa",
		"anisotropy": 3,
		"window_mode": "exclusive_fullscreen",
		"fullscreen_resolution": "1920x1080",
	}
	var err := VideoSettingsScript.save_settings(sample, tmp_path)
	if not _assert_true(err == OK, "save_settings failed: err=%d" % err):
		return false
	var loaded := VideoSettingsScript.load_settings(tmp_path)
	var abs_path := ProjectSettings.globalize_path(tmp_path)
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)

	for k in sample.keys():
		if loaded[k] != sample[k]:
			_fail("roundtrip mismatch for %s: got=%s expected=%s" % [k, str(loaded[k]), str(sample[k])])
			return false
	return true


func _test_viewport_application() -> bool:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 800)
	root.add_child(vp)

	VideoSettingsScript.apply_rendering_to_viewport(vp, {
		"render_scale": 0.75,
		"aa_mode": "msaa_4x_fxaa",
		"anisotropy": 2,
		"window_mode": "windowed",
		"fullscreen_resolution": "native",
	})
	if not _assert_true(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR, "expected bilinear 3D scaling"):
		vp.queue_free()
		return false
	if not _assert_near(vp.scaling_3d_scale, 0.75, 1e-4, "expected scaling_3d_scale=0.75"):
		vp.queue_free()
		return false
	if not _assert_true(vp.msaa_3d == Viewport.MSAA_4X and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA and not vp.use_taa, "expected MSAA 4x + FXAA"):
		vp.queue_free()
		return false
	if not _assert_true(vp.anisotropic_filtering_level == Viewport.ANISOTROPY_4X, "expected ANISOTROPY_4X"):
		vp.queue_free()
		return false

	VideoSettingsScript.apply_rendering_to_viewport(vp, {
		"render_scale": 1.0,
		"aa_mode": "taa",
		"anisotropy": 0,
		"window_mode": "borderless",
		"fullscreen_resolution": "1280x720",
	})
	if not _assert_true(vp.use_taa and vp.msaa_3d == Viewport.MSAA_DISABLED and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "expected TAA only"):
		vp.queue_free()
		return false
	if not _assert_true(vp.anisotropic_filtering_level == Viewport.ANISOTROPY_DISABLED, "expected ANISOTROPY_DISABLED"):
		vp.queue_free()
		return false

	vp.queue_free()
	return true


func _test_esc_video_settings_ui() -> bool:
	var host := Control.new()
	host.size = Vector2(1280, 800)
	host.theme = UiTheme.build_dark_theme()
	root.add_child(host)

	# 1. Verify MainMenu -> SettingsTab -> 视频设置 integration
	var menu := MainMenuScript.new()
	host.add_child(menu)
	await process_frame

	var menu_emitted: Array[Dictionary] = []
	menu.video_settings_changed.connect(func(s: Dictionary) -> void:
		menu_emitted.append(s)
	)
	menu.select_tab("settings")
	menu._settings_tab.select_section("video")
	await process_frame
	var st_tab: Control = menu._settings_tab
	if not _assert_true(st_tab != null and st_tab._win_mode_btns.has("exclusive_fullscreen"), "SettingsTab video controls missing"):
		host.queue_free()
		return false
	(st_tab._win_mode_btns["exclusive_fullscreen"] as Button).pressed.emit()
	if not _assert_true(not menu_emitted.is_empty() and str(menu_emitted[-1]["window_mode"]) == "exclusive_fullscreen", "SettingsTab should emit video_settings_changed via MainMenu"):
		host.queue_free()
		return false

	# 2. Also verify VideoSettingsPanel standalone controls
	var pnl := VideoSettingsPanelScript.new()
	host.add_child(pnl)
	var emitted: Array[Dictionary] = []
	pnl.settings_changed.connect(func(s: Dictionary) -> void:
		emitted.append(s)
	)
	pnl.open_panel(VideoSettingsScript.default_settings(), Vector2i(1920, 1080), Vector2i(1280, 800))
	await process_frame

	if not _assert_true(pnl.visible, "VideoSettingsPanel should open"):
		host.queue_free()
		return false
	if not _assert_true(pnl._fs_res_opt.disabled, "fullscreen resolution dropdown must be disabled in windowed mode"):
		host.queue_free()
		return false

	(pnl._window_mode_btns["exclusive_fullscreen"] as Button).pressed.emit()
	if not _assert_true(not pnl._fs_res_opt.disabled, "fullscreen resolution dropdown should enable in exclusive_fullscreen"):
		host.queue_free()
		return false
	if not _assert_true(not emitted.is_empty() and str(emitted[-1]["window_mode"]) == "exclusive_fullscreen", "expected exclusive_fullscreen emit"):
		host.queue_free()
		return false

	(pnl._window_mode_btns["borderless"] as Button).pressed.emit()
	if not _assert_true(pnl._fs_res_opt.disabled, "fullscreen resolution dropdown must disable in borderless"):
		host.queue_free()
		return false
	if not _assert_true(str(emitted[-1]["window_mode"]) == "borderless", "expected borderless emit"):
		host.queue_free()
		return false

	(pnl._window_mode_btns["exclusive_fullscreen"] as Button).pressed.emit()
	if pnl._fs_res_opt.item_count > 1:
		pnl._fs_res_opt.item_selected.emit(1)
		if not _assert_true(str(emitted[-1]["fullscreen_resolution"]) != "native", "expected preset fullscreen_resolution emit"):
			host.queue_free()
			return false

	pnl._render_scale_slider.value = 1.5
	if not _assert_near(float(emitted[-1]["render_scale"]), 1.5, 1e-4, "expected render_scale=1.5 emit"):
		host.queue_free()
		return false

	pnl._aa_opt.item_selected.emit(pnl._aa_opt.item_count - 1)
	if not _assert_true(str(emitted[-1]["aa_mode"]) == "msaa_4x_fxaa", "expected msaa_4x_fxaa emit"):
		host.queue_free()
		return false
	pnl._aniso_opt.item_selected.emit(2)
	if not _assert_true(int(emitted[-1]["anisotropy"]) == 2, "expected anisotropy=2 emit"):
		host.queue_free()
		return false

	pnl._reset_btn.pressed.emit()
	var def := VideoSettingsScript.default_settings()
	if not _assert_true(emitted[-1] == def, "reset button should emit default settings"):
		host.queue_free()
		return false

	pnl._close_btn.pressed.emit()
	if not _assert_true(not pnl.visible, "closing video settings should hide panel"):
		host.queue_free()
		return false

	host.queue_free()
	return true
