class_name VideoSettings
extends RefCounted

const CONFIG_PATH := "user://video_settings.cfg"
const QUEST_SCALES := [0.7, 0.8, 0.9, 1.0]
const QUEST_AA := {"off": "关闭", "msaa_2x": "MSAA 2×", "msaa_4x": "MSAA 4×"}
const QUEST_FPS := {72: "72 FPS", 90: "90 FPS", 120: "120 FPS"}

const DEFAULT_SETTINGS := {
	"render_scale": 1.0,
	"aa_mode": "msaa_4x",
	"anisotropy": 4,
	"window_mode": "windowed",
	"fullscreen_resolution": "native",
}

const AA_OPTIONS := [
	{"id": "off", "label": "关闭"},
	{"id": "fxaa", "label": "FXAA"},
	{"id": "taa", "label": "TAA"},
	{"id": "msaa_2x", "label": "MSAA 2x"},
	{"id": "msaa_4x", "label": "MSAA 4x"},
	{"id": "msaa_8x", "label": "MSAA 8x"},
	{"id": "msaa_4x_fxaa", "label": "MSAA 4x + FXAA"},
]

const ANISOTROPY_OPTIONS := [
	{"id": 0, "label": "关闭 (1x)"},
	{"id": 1, "label": "2x"},
	{"id": 2, "label": "4x"},
	{"id": 3, "label": "8x"},
	{"id": 4, "label": "16x"},
]

const WINDOW_MODE_OPTIONS := [
	{"id": "exclusive_fullscreen", "label": "全屏"},
	{"id": "borderless", "label": "无边窗口化"},
	{"id": "windowed", "label": "自由窗口化"},
]

const STANDARD_RESOLUTIONS := [
	Vector2i(3840, 2160),
	Vector2i(2560, 1440),
	Vector2i(1920, 1080),
	Vector2i(1600, 900),
	Vector2i(1280, 720),
]


static func default_settings() -> Dictionary:
	var settings := DEFAULT_SETTINGS.duplicate(true)
	if OS.has_feature("quest"):
		settings["max_fps"] = 72
	return settings


static func quest_native_multiplier(recommended: Vector2, panel: Vector2i) -> float:
	# OpenXR uses one multiplier for both axes. Fit the recommended aspect
	# ratio inside one eye's panel without stretching or supersampling.
	if recommended.x <= 0 or recommended.y <= 0 or panel.x <= 0 or panel.y <= 0:
		return 1.0
	return minf(panel.x / recommended.x, panel.y / recommended.y)


static func quest_render_region(eye_size: Vector2i, scale: float) -> Rect2i:
	# An empty region restores the full swapchain. Equal margins keep the
	# projection centered even when the native eye width is odd.
	if scale >= 1.0 or eye_size.x <= 0 or eye_size.y <= 0:
		return Rect2i()
	var margin := Vector2i((Vector2(eye_size) * ((1.0 - scale) * 0.5)).round())
	return Rect2i(margin, eye_size - margin * 2)


static func _is_valid_aa_mode(mode_id: String) -> bool:
	for opt in AA_OPTIONS:
		if str(opt["id"]) == mode_id:
			return true
	return false


static func _is_valid_window_mode(mode_id: String) -> bool:
	for opt in WINDOW_MODE_OPTIONS:
		if str(opt["id"]) == mode_id:
			return true
	return false


static func parse_resolution_key(key: String) -> Vector2i:
	var cleaned := key.strip_edges().to_lower()
	if cleaned.is_empty() or cleaned == "native":
		return Vector2i.ZERO
	var parts := cleaned.split("x")
	if parts.size() != 2:
		return Vector2i.ZERO
	if not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return Vector2i.ZERO
	var w := int(parts[0])
	var h := int(parts[1])
	if w < 320 or h < 200:
		return Vector2i.ZERO
	return Vector2i(w, h)


static func normalize_settings(raw: Dictionary) -> Dictionary:
	var out := default_settings()
	if raw.has("render_scale"):
		var scale := float(raw["render_scale"])
		if OS.has_feature("quest"):
			scale = clampf(scale, QUEST_SCALES.front(), QUEST_SCALES.back())
			out["render_scale"] = roundf(scale * 10.0) / 10.0
		else:
			out["render_scale"] = snappedf(clampf(scale, 0.5, 2.0), 0.05)

	var aa := str(raw.get("aa_mode", out["aa_mode"])).strip_edges().to_lower()
	if _is_valid_aa_mode(aa):
		out["aa_mode"] = aa

	if raw.has("anisotropy"):
		out["anisotropy"] = clampi(int(raw["anisotropy"]), 0, 4)

	if OS.has_feature("quest"):
		if not QUEST_AA.has(aa):
			out["aa_mode"] = DEFAULT_SETTINGS["aa_mode"]
		var fps := int(raw.get("max_fps", out["max_fps"]))
		if QUEST_FPS.has(fps):
			out["max_fps"] = fps
		return out

	var wmode := str(raw.get("window_mode", out["window_mode"])).strip_edges().to_lower()
	if _is_valid_window_mode(wmode):
		out["window_mode"] = wmode

	var fs_raw := str(raw.get("fullscreen_resolution", out["fullscreen_resolution"])).strip_edges().to_lower()
	var parsed := parse_resolution_key(fs_raw)
	if parsed != Vector2i.ZERO:
		out["fullscreen_resolution"] = "%dx%d" % [parsed.x, parsed.y]
	else:
		out["fullscreen_resolution"] = "native"

	return out


static func build_resolution_presets(screen_size: Vector2i, current_key: String = "native") -> Array[Dictionary]:
	var presets: Array[Dictionary] = []
	var native_label := "原生 (%d × %d)" % [screen_size.x, screen_size.y] if (screen_size.x > 0 and screen_size.y > 0) else "原生"
	presets.append({"id": "native", "label": native_label})

	var seen: Dictionary = {"native": true}
	var has_screen := screen_size.x > 0 and screen_size.y > 0
	for res in STANDARD_RESOLUTIONS:
		if has_screen and (res.x > screen_size.x or res.y > screen_size.y):
			continue
		var res_id := "%dx%d" % [res.x, res.y]
		if not seen.has(res_id):
			seen[res_id] = true
			presets.append({"id": res_id, "label": "%d × %d" % [res.x, res.y]})

	var parsed_cur := parse_resolution_key(current_key)
	if parsed_cur != Vector2i.ZERO:
		var cur_id := "%dx%d" % [parsed_cur.x, parsed_cur.y]
		if not seen.has(cur_id):
			presets.append({"id": cur_id, "label": "%d × %d" % [parsed_cur.x, parsed_cur.y]})

	return presets


static func compute_effective_3d_scale(settings: Dictionary, viewport_size: Vector2i) -> float:
	var base_scale := clampf(float(settings.get("render_scale", 1.0)), 0.5, 2.0)
	if str(settings.get("window_mode", "windowed")) == "exclusive_fullscreen":
		var target := parse_resolution_key(str(settings.get("fullscreen_resolution", "native")))
		if target.x > 0 and target.y > 0 and viewport_size.x > 0 and viewport_size.y > 0:
			var fs_ratio := minf(float(target.x) / float(viewport_size.x), float(target.y) / float(viewport_size.y))
			return clampf(fs_ratio * base_scale, 0.25, 2.0)
	return clampf(base_scale, 0.25, 2.0)


static func compute_effective_3d_pixels(settings: Dictionary, viewport_size: Vector2i) -> Vector2i:
	if viewport_size.x <= 0 or viewport_size.y <= 0:
		return Vector2i.ZERO
	var eff := compute_effective_3d_scale(settings, viewport_size)
	return Vector2i(
		maxi(1, roundi(float(viewport_size.x) * eff)),
		maxi(1, roundi(float(viewport_size.y) * eff))
	)


static func anisotropy_index_to_viewport_enum(idx: int) -> Viewport.AnisotropicFiltering:
	match clampi(idx, 0, 4):
		0:
			return Viewport.ANISOTROPY_DISABLED
		1:
			return Viewport.ANISOTROPY_2X
		2:
			return Viewport.ANISOTROPY_4X
		3:
			return Viewport.ANISOTROPY_8X
		_:
			return Viewport.ANISOTROPY_16X


static func apply_rendering_to_viewport(vp: Viewport, settings: Dictionary) -> void:
	if vp == null:
		return
	var norm := normalize_settings(settings)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	# Quest uses the OpenXR render region, bypassing the GLES stereo upscale pass.
	vp.scaling_3d_scale = 1.0 if OS.has_feature("quest") else compute_effective_3d_scale(norm, vp.size)

	var aa := str(norm["aa_mode"])
	match aa:
		"off":
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.use_taa = false
		"fxaa":
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.use_taa = false
		"taa":
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.use_taa = true
		"msaa_2x":
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.use_taa = false
		"msaa_8x":
			vp.msaa_3d = Viewport.MSAA_8X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.use_taa = false
		"msaa_4x_fxaa":
			vp.msaa_3d = Viewport.MSAA_4X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.use_taa = false
		_:
			vp.msaa_3d = Viewport.MSAA_4X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.use_taa = false

	vp.anisotropic_filtering_level = anisotropy_index_to_viewport_enum(int(norm["anisotropy"]))


static func apply_window_mode(win: Window, settings: Dictionary, saved_windowed_rect: Rect2i) -> Rect2i:
	if DisplayServer.get_name() == "headless" or win == null:
		return saved_windowed_rect
	var norm := normalize_settings(settings)
	var target_mode := str(norm["window_mode"])
	var current_ds_mode := DisplayServer.window_get_mode()
	var out_rect := saved_windowed_rect

	if current_ds_mode == DisplayServer.WINDOW_MODE_WINDOWED and target_mode != "windowed":
		var cur_pos := DisplayServer.window_get_position()
		var cur_size := DisplayServer.window_get_size()
		if cur_size.x > 0 and cur_size.y > 0:
			out_rect = Rect2i(cur_pos, cur_size)

	match target_mode:
		"exclusive_fullscreen":
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			var fs_mode := DisplayServer.WINDOW_MODE_FULLSCREEN if OS.get_name() == "macOS" else DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
			if DisplayServer.window_get_mode() != fs_mode:
				DisplayServer.window_set_mode(fs_mode)
		"borderless":
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_:
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, false)
			if out_rect.size.x > 0 and out_rect.size.y > 0 and current_ds_mode != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_size(out_rect.size)
				DisplayServer.window_set_position(out_rect.position)

	return out_rect


static func load_settings(path: String = CONFIG_PATH) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return default_settings()
	var raw := default_settings()
	for key in raw:
		raw[key] = cfg.get_value("video", key, raw[key])
	return normalize_settings(raw)


static func save_settings(settings: Dictionary, path: String = CONFIG_PATH) -> Error:
	var norm := normalize_settings(settings)
	var cfg := ConfigFile.new()
	cfg.set_value("video", "render_scale", float(norm["render_scale"]))
	cfg.set_value("video", "aa_mode", str(norm["aa_mode"]))
	if OS.has_feature("quest"):
		cfg.set_value("video", "max_fps", int(norm["max_fps"]))
	cfg.set_value("video", "anisotropy", int(norm["anisotropy"]))
	cfg.set_value("video", "window_mode", str(norm["window_mode"]))
	cfg.set_value("video", "fullscreen_resolution", str(norm["fullscreen_resolution"]))
	return cfg.save(path)
