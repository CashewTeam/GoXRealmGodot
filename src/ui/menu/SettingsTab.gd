class_name SettingsTab
extends MarginContainer

const UiTheme = preload("res://src/ui/UiTheme.gd")
const VideoSettings = preload("res://src/ui/VideoSettings.gd")
const CacheManager = preload("res://src/ui/CacheManager.gd")
const AsrAssetDownloaderScript = preload("res://src/bot/AsrAssetDownloader.gd")

const ABOUT_GITHUB_DISPLAY := "CashewTeam/GoXRealm"
const ABOUT_GITHUB_URL := "https://github.com/CashewTeam/GoXRealm"
const ABOUT_QQ_GROUP := "416141651"
const ABOUT_BILIBILI_DISPLAY := "映像同好会"
const ABOUT_BILIBILI_URL := "https://space.bilibili.com/9565289"
const ABOUT_BILIBILI_YINGXIANG_AVATAR := "res://assets/ui/avatar_yingxiang.png"
const ABOUT_BILIBILI_AOSAKAYUKI_DISPLAY := "青坂雪"
const ABOUT_BILIBILI_AOSAKAYUKI_URL := "https://space.bilibili.com/443962"
const ABOUT_BILIBILI_AOSAKAYUKI_AVATAR := "res://assets/ui/avatar_aosakayuki.png"

signal announcement_requested(server_id: String)
signal video_settings_changed(settings: Dictionary)
signal status_feedback(msg: String, is_err: bool)
signal xr_toggle_requested()
signal xr_locomotion_mode_selected(mode: int)
signal xr_calibrate_height_requested()
signal xr_passthrough_toggled(enabled: bool)

var world_ctrl: Node = null

var _nav_col: PanelContainer = null
var _nav_btns: Dictionary = {} # section_id -> Button
var _sections: Dictionary = {} # section_id -> VBoxContainer
var _current_section: String = "profile"

# 1. Profile & Camera
var _profile_opt: OptionButton = null
var _profile_name_edit: LineEdit = null
var _profile_uuid_lbl: Label = null
var _camera_opt: OptionButton = null

# 2. Video Settings
var _video_settings: Dictionary = VideoSettings.default_settings()
var _suppress_video: bool = false
var _win_mode_btns: Dictionary = {}
var _quest_video_buttons: Dictionary = {}
var _fs_res_opt: OptionButton = null
var _render_scale_slider: HSlider = null
var _render_scale_lbl: Label = null
var _aa_opt: OptionButton = null
var _aniso_opt: OptionButton = null

# 3. Audio & Voice
var _mic_toggle_btn: Button = null
var _mic_mute_btn: Button = null
var _mic_device_opt: OptionButton = null
var _voice_mode_opt: OptionButton = null
var _loopback_chk: CheckBox = null
var _out_mute_chk: CheckBox = null
var _voice_status_lbl: Label = null
var _voice_meter: ProgressBar = null

# 4. Embedded Server
var _emb_name_edit: LineEdit = null
var _emb_port_spin: SpinBox = null
var _emb_pwd_edit: LineEdit = null
var _emb_admin_pwd_edit: LineEdit = null
var _emb_max_spin: SpinBox = null
var _emb_layout_opt: OptionButton = null
var _emb_voice_dist_spin: SpinBox = null
var _emb_lan_chk: CheckBox = null
var _emb_autostart_chk: CheckBox = null
var _emb_status_lbl: Label = null
var _emb_toggle_btn: Button = null
var _suppress_emb_sync: bool = false

# 5. Bot Mode
var _bot_banner_lbl: Label = null
var _bot_toggle_btn: Button = null
var _bot_listen_edit: LineEdit = null
var _bot_token_edit: LineEdit = null
var _bot_vmc_mode_opt: OptionButton = null
var _bot_vmc_udp_chk: CheckBox = null
var _bot_vmc_addr_edit: LineEdit = null
var _bot_mute_out_chk: CheckBox = null
var _bot_low_power_chk: CheckBox = null
var _bot_asr_chk: CheckBox = null
var _bot_asr_bin_edit: LineEdit = null
var _bot_asr_model_edit: LineEdit = null
var _bot_asr_thresh_spin: SpinBox = null
var _bot_asr_min_spin: SpinBox = null
var _bot_asr_silence_spin: SpinBox = null
var _bot_asr_threads_spin: SpinBox = null
var _bot_asr_ws_edit: LineEdit = null
var _bot_latest_status: Dictionary = {}

# 5b. Bot ASR Asset Downloader
var _asr_downloader: AsrAssetDownloaderScript = null
var _asr_bin_status_lbl: Label = null
var _asr_model_status_lbl: Label = null
var _asr_source_opt: OptionButton = null
var _asr_mirror_edit: LineEdit = null
var _asr_dl_all_btn: Button = null
var _asr_dl_bin_btn: Button = null
var _asr_dl_model_btn: Button = null
var _asr_cancel_btn: Button = null
var _asr_inspect_btn: Button = null
var _asr_open_dir_btn: Button = null
var _asr_progress_bar: ProgressBar = null
var _asr_progress_lbl: Label = null

# 6. Server Manager
var _srv_box: VBoxContainer = null
var _srv_add_dlg: AcceptDialog = null
var _srv_edit_id: String = ""
var _srv_name_edit: LineEdit = null
var _srv_host_edit: LineEdit = null
var _srv_port_spin: SpinBox = null
var _srv_pwd_edit: LineEdit = null
var _srv_auto_chk: CheckBox = null

# 7. OpenXR (PCVR)
var _xr_status_lbl: Label = null
var _xr_runtime_lbl: Label = null
var _xr_toggle_btn: Button = null
var _xr_locomotion_opt: OptionButton = null
var _xr_calibrate_btn: Button = null
var _xr_passthrough_chk: CheckBox = null
var _suppress_xr_sync: bool = false

# 7b. Cache Management
var _cache_total_lbl: Label = null
var _cache_bar: ProgressBar = null
var _cache_world_lbl: Label = null
var _cache_avatar_lbl: Label = null
var _cache_other_lbl: Label = null
var _cache_feedback_lbl: Label = null
var _cache_limit_spin: SpinBox = null
var _cache_preset_btns: Dictionary = {} # int mb -> Button
var _cache_clear_all_btn: Button = null
var _cache_clear_world_btn: Button = null
var _cache_clear_avatar_btn: Button = null
var _cache_clear_other_btn: Button = null

# 8. About
var _about_version_lbl: Label = null


func _ready() -> void:
	add_theme_constant_override("margin_left", 14)
	add_theme_constant_override("margin_right", 14)
	add_theme_constant_override("margin_top", 12)
	add_theme_constant_override("margin_bottom", 12)
	_build_ui()
	_build_dialogs()
	if not OS.has_feature("quest"):
		_init_asr_downloader()
	_bind_signals()
	_refresh_mic_devices()
	select_section("profile")
	refresh_asr_asset_status()
	call_deferred("refresh")


func bind_world(wc: Node) -> void:
	world_ctrl = wc
	if world_ctrl != null and world_ctrl.voice_engine != null:
		var ve: Node = world_ctrl.voice_engine
		if not ve.local_activity.is_connected(_on_voice_activity):
			ve.local_activity.connect(_on_voice_activity)
		if ve.has_signal("mic_state_changed") and not ve.mic_state_changed.is_connected(_on_voice_state_changed):
			ve.mic_state_changed.connect(_on_voice_state_changed)
	_refresh_mic_devices()
	_sync_audio_controls()
	if world_ctrl != null and world_ctrl.get("xr_manager") != null:
		var xm: Node = world_ctrl.get("xr_manager")
		if xm.has_signal("xr_state_changed") and not xm.xr_state_changed.is_connected(_on_xr_state_changed):
			xm.xr_state_changed.connect(_on_xr_state_changed)
		if xm.has_signal("passthrough_changed") and not xm.passthrough_changed.is_connected(_on_xr_passthrough_changed):
			xm.passthrough_changed.connect(_on_xr_passthrough_changed)
	refresh_xr_status()


func has_open_modal() -> bool:
	return _srv_add_dlg != null and _srv_add_dlg.visible


func select_section(section_id: String) -> void:
	_current_section = section_id
	for k in _nav_btns.keys():
		UiTheme.style_nav_button(_nav_btns[k], str(k) == section_id)
	for k in _sections.keys():
		(_sections[k] as Control).visible = (str(k) == section_id)
	if section_id == "audio":
		_refresh_mic_devices()
		_sync_audio_controls()
	elif section_id == "openxr":
		refresh_xr_status()
	elif section_id == "bot":
		refresh_asr_asset_status()
	elif section_id == "cache":
		refresh_cache_stats()


func set_video_settings(settings: Dictionary) -> void:
	_video_settings = VideoSettings.normalize_settings(settings)
	_sync_video_controls()


func apply_bot_status(st: Dictionary, sync_inputs: bool = true) -> void:
	if OS.has_feature("quest") or st.is_empty():
		return
	_bot_latest_status = st.duplicate(true)
	var edition := str(st.get("edition", "sidecar"))
	var active := bool(st.get("active", false))
	var eff_addr := str(st.get("effectiveListenAddr", "127.0.0.1:25600"))
	var cfg: Dictionary = st.get("config", {}) if typeof(st.get("config")) == TYPE_DICTIONARY else {}
	if _bot_banner_lbl != null:
		_bot_banner_lbl.text = ("● 当前为 AI Bot 托管模式 (%s)" % eff_addr) if active else "○ 当前为普通玩家模式 (关闭 Bot)"
		_bot_banner_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE if active else UiTheme.COL_MUTED)
	if _bot_toggle_btn != null:
		_bot_toggle_btn.visible = (edition != "bot" and edition != "desktop")
		_bot_toggle_btn.text = "关闭 Bot 模式" if active else "开启 Bot 模式"
	if sync_inputs and _bot_listen_edit != null:
		_bot_listen_edit.text = str(cfg.get("listenAddr", "127.0.0.1:25600"))
		_bot_token_edit.text = str(cfg.get("authToken", ""))
		var bmode := str(cfg.get("vmcBlendMode", "upper_body"))
		_bot_vmc_mode_opt.select(1 if bmode == "full" else 0)
		_bot_vmc_udp_chk.button_pressed = bool(cfg.get("vmcUdpEnabled", false))
		_bot_vmc_addr_edit.text = str(cfg.get("vmcUdpAddr", "127.0.0.1:39539"))
		_bot_mute_out_chk.button_pressed = bool(cfg.get("muteOutputAudio", true))
		_bot_low_power_chk.button_pressed = bool(cfg.get("lowPowerRender", true))
		_bot_asr_chk.button_pressed = bool(cfg.get("asrEnabled", false))
		_bot_asr_bin_edit.text = str(cfg.get("asrBinPath", AsrAssetDownloaderScript.default_bin_asset_path()))
		_bot_asr_model_edit.text = str(cfg.get("asrModelDir", "assets/asr/streaming-zipformer-zh-en"))
		_bot_asr_thresh_spin.value = float(cfg.get("asrVadThreshold", 0.020))
		_bot_asr_min_spin.value = float(cfg.get("asrMinSpeechMs", 200))
		_bot_asr_silence_spin.value = float(cfg.get("asrVadSilenceMs", 1000))
		_bot_asr_threads_spin.value = float(cfg.get("asrNumThreads", 2))
		_bot_asr_ws_edit.text = str(cfg.get("asrWsUrl", ""))
	refresh_asr_asset_status()


func _build_ui() -> void:
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 12)
	add_child(split)

	_nav_col = PanelContainer.new()
	_nav_col.custom_minimum_size = Vector2(180, 0)
	_nav_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(_nav_col, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 8, 10)
	split.add_child(_nav_col)

	var nv := VBoxContainer.new()
	nv.add_theme_constant_override("separation", 6)
	_nav_col.add_child(nv)

	var nav_defs := [
		["profile", "角色配置"],
		["video", "视频设置"],
		["audio", "语音与音频"],
		["openxr", "OpenXR (PCVR)"],
		["embedded", "内置服务端"],
		["bot", "Bot 模式"],
		["servers", "服务器连接管理"],
		["cache", "缓存管理"],
		["about", "关于"],
	]
	for item in nav_defs:
		var sid := str(item[0])
		if OS.has_feature("quest") and sid == "bot":
			continue
		var btn := Button.new()
		btn.text = str(item[1])
		if OS.has_feature("quest") and sid == "openxr":
			btn.text = "Quest 设置"
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 34)
		btn.pressed.connect(func() -> void: select_section(sid))
		nv.add_child(btn)
		_nav_btns[sid] = btn

	var detail_panel := PanelContainer.new()
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(detail_panel, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 14, 12)
	split.add_child(detail_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_panel.add_child(scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	_build_profile_section(content)
	_build_video_section(content)
	_build_audio_section(content)
	_build_openxr_section(content)
	_build_embedded_section(content)
	if not OS.has_feature("quest"):
		_build_bot_section(content)
	_build_servers_section(content)
	_build_cache_section(content)
	_build_about_section(content)


func _new_section(parent: VBoxContainer, sec_id: String, title_txt: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	v.visible = false
	parent.add_child(v)
	var lbl := Label.new()
	lbl.text = title_txt
	lbl.add_theme_font_size_override("font_size", 16)
	v.add_child(lbl)
	v.add_child(HSeparator.new())
	_sections[sec_id] = v
	return v


func _build_profile_section(parent: VBoxContainer) -> void:
	var v := _new_section(parent, "profile", "角色档案与视角配置")
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	v.add_child(row1)
	_profile_opt = OptionButton.new()
	_profile_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_opt.item_selected.connect(_on_profile_selected)
	row1.add_child(_profile_opt)
	var new_btn := Button.new()
	new_btn.text = "+ 新建角色"
	new_btn.pressed.connect(_on_create_profile)
	row1.add_child(new_btn)
	var del_btn := Button.new()
	del_btn.text = "删除"
	UiTheme.style_danger_button(del_btn)
	del_btn.pressed.connect(_on_delete_profile)
	row1.add_child(del_btn)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	v.add_child(row2)
	row2.add_child(_mk_lbl("玩家昵称:"))
	_profile_name_edit = LineEdit.new()
	_profile_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(_profile_name_edit)
	var save_btn := Button.new()
	save_btn.text = "保存昵称"
	UiTheme.style_primary_button(save_btn)
	save_btn.pressed.connect(_on_save_profile_name)
	row2.add_child(save_btn)

	_profile_uuid_lbl = Label.new()
	_profile_uuid_lbl.text = "UUID: --"
	_profile_uuid_lbl.add_theme_font_size_override("font_size", 11)
	_profile_uuid_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	v.add_child(_profile_uuid_lbl)

	var row3 := HBoxContainer.new()
	row3.add_theme_constant_override("separation", 8)
	v.add_child(row3)
	row3.add_child(_mk_lbl("默认相机视角:"))
	_camera_opt = OptionButton.new()
	_camera_opt.add_item("第三人称 (Third-Person)", 0)
	_camera_opt.set_item_metadata(0, "third")
	_camera_opt.add_item("第一人称 (First-Person)", 1)
	_camera_opt.set_item_metadata(1, "first")
	_camera_opt.item_selected.connect(func(idx: int) -> void:
		var m := str(_camera_opt.get_item_metadata(idx))
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			await client.save_camera_mode(m)
	)
	row3.add_child(_camera_opt)


func _build_video_section(parent: VBoxContainer) -> void:
	var v := _new_section(parent, "video", "视频与渲染设置")
	if OS.has_feature("quest"):
		var scales := {}
		for scale: float in VideoSettings.QUEST_SCALES:
			scales[scale] = "原生 100%" if scale == 1.0 else "%d%%" % roundi(scale * 100)
		_add_quest_video_options(v, "渲染分辨率", "render_scale", scales)
		_add_quest_video_options(v, "抗锯齿", "aa_mode", VideoSettings.QUEST_AA)
		_add_quest_video_options(v, "最高帧率", "max_fps", VideoSettings.QUEST_FPS)
	else:
		_build_desktop_video_controls(v)

	var rst_btn := Button.new()
	rst_btn.text = "恢复默认视频设置"
	rst_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	rst_btn.pressed.connect(func() -> void:
		_video_settings = VideoSettings.default_settings()
		_sync_video_controls()
		video_settings_changed.emit(_video_settings.duplicate(true))
	)
	v.add_child(rst_btn)
	_sync_video_controls()


func _add_quest_video_options(parent: VBoxContainer, title: String, key: String, options: Dictionary) -> void:
	parent.add_child(_mk_lbl(title))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	_quest_video_buttons[key] = {}
	for value in options:
		var btn := Button.new()
		btn.text = options[value]
		btn.toggle_mode = true
		btn.custom_minimum_size.y = 48
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			_video_settings[key] = value
			_sync_video_controls()
			video_settings_changed.emit(_video_settings.duplicate(true))
		)
		row.add_child(btn)
		_quest_video_buttons[key][value] = btn


func _build_desktop_video_controls(v: VBoxContainer) -> void:
	v.add_child(_mk_lbl("窗口模式:"))
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 6)
	v.add_child(seg)
	for opt in VideoSettings.WINDOW_MODE_OPTIONS:
		var mid := str(opt["id"])
		var btn := Button.new()
		btn.text = str(opt["label"])
		btn.toggle_mode = true
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_m := mid
		btn.pressed.connect(func() -> void:
			if _suppress_video:
				return
			_video_settings["window_mode"] = cap_m
			_video_settings = VideoSettings.normalize_settings(_video_settings)
			_sync_video_controls()
			video_settings_changed.emit(_video_settings.duplicate(true))
		)
		seg.add_child(btn)
		_win_mode_btns[mid] = btn

	var fs_row := HBoxContainer.new()
	fs_row.add_theme_constant_override("separation", 8)
	v.add_child(fs_row)
	fs_row.add_child(_mk_lbl("全屏分辨率:"))
	_fs_res_opt = OptionButton.new()
	_fs_res_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fs_res_opt.item_selected.connect(func(idx: int) -> void:
		if _suppress_video or idx < 0:
			return
		_video_settings["fullscreen_resolution"] = str(_fs_res_opt.get_item_metadata(idx))
		_video_settings = VideoSettings.normalize_settings(_video_settings)
		video_settings_changed.emit(_video_settings.duplicate(true))
	)
	fs_row.add_child(_fs_res_opt)

	var rs_row := HBoxContainer.new()
	rs_row.add_theme_constant_override("separation", 8)
	v.add_child(rs_row)
	rs_row.add_child(_mk_lbl("3D 渲染缩放:"))
	_render_scale_slider = HSlider.new()
	_render_scale_slider.min_value = 0.5
	_render_scale_slider.max_value = 2.0
	_render_scale_slider.step = 0.05
	_render_scale_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_render_scale_slider.value_changed.connect(func(val: float) -> void:
		if _suppress_video:
			return
		_video_settings["render_scale"] = snappedf(clampf(val, 0.5, 2.0), 0.05)
		_render_scale_lbl.text = "%d%%" % roundi(float(_video_settings["render_scale"]) * 100.0)
		video_settings_changed.emit(_video_settings.duplicate(true))
	)
	rs_row.add_child(_render_scale_slider)
	_render_scale_lbl = Label.new()
	_render_scale_lbl.text = "100%"
	_render_scale_lbl.custom_minimum_size = Vector2(46, 0)
	rs_row.add_child(_render_scale_lbl)

	var aa_row := HBoxContainer.new()
	aa_row.add_theme_constant_override("separation", 8)
	v.add_child(aa_row)
	aa_row.add_child(_mk_lbl("抗锯齿模式:"))
	_aa_opt = OptionButton.new()
	_aa_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for opt in VideoSettings.AA_OPTIONS:
		_aa_opt.add_item(str(opt["label"]))
		_aa_opt.set_item_metadata(_aa_opt.item_count - 1, str(opt["id"]))
	_aa_opt.item_selected.connect(func(idx: int) -> void:
		if _suppress_video or idx < 0:
			return
		_video_settings["aa_mode"] = str(_aa_opt.get_item_metadata(idx))
		_video_settings = VideoSettings.normalize_settings(_video_settings)
		video_settings_changed.emit(_video_settings.duplicate(true))
	)
	aa_row.add_child(_aa_opt)

	var an_row := HBoxContainer.new()
	an_row.add_theme_constant_override("separation", 8)
	v.add_child(an_row)
	an_row.add_child(_mk_lbl("各向异性过滤:"))
	_aniso_opt = OptionButton.new()
	_aniso_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for opt in VideoSettings.ANISOTROPY_OPTIONS:
		_aniso_opt.add_item(str(opt["label"]), int(opt["id"]))
	_aniso_opt.item_selected.connect(func(idx: int) -> void:
		if _suppress_video or idx < 0:
			return
		_video_settings["anisotropy"] = _aniso_opt.get_item_id(idx)
		_video_settings = VideoSettings.normalize_settings(_video_settings)
		video_settings_changed.emit(_video_settings.duplicate(true))
	)
	an_row.add_child(_aniso_opt)


func _build_audio_section(parent: VBoxContainer) -> void:
	var v := _new_section(parent, "audio", "语音与音频设置")
	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 8)
	v.add_child(r1)
	_mic_toggle_btn = Button.new()
	_mic_toggle_btn.text = "开启麦克风"
	UiTheme.style_primary_button(_mic_toggle_btn)
	_mic_toggle_btn.pressed.connect(_on_toggle_mic)
	r1.add_child(_mic_toggle_btn)

	_mic_mute_btn = Button.new()
	_mic_mute_btn.text = "静音"
	_mic_mute_btn.disabled = true
	_mic_mute_btn.pressed.connect(_on_toggle_mic_mute)
	r1.add_child(_mic_mute_btn)

	var r_dev := HBoxContainer.new()
	r_dev.add_theme_constant_override("separation", 8)
	v.add_child(r_dev)
	r_dev.add_child(_mk_lbl("输入设备:"))
	_mic_device_opt = OptionButton.new()
	_mic_device_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mic_device_opt.item_selected.connect(func(idx: int) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_input_device(_mic_device_opt.get_item_text(idx))
	)
	r_dev.add_child(_mic_device_opt)
	var ref_btn := Button.new()
	ref_btn.text = "刷新设备"
	ref_btn.pressed.connect(_refresh_mic_devices)
	r_dev.add_child(ref_btn)

	var r_mode := HBoxContainer.new()
	r_mode.add_theme_constant_override("separation", 8)
	v.add_child(r_mode)
	r_mode.add_child(_mk_lbl("收音模式:"))
	_voice_mode_opt = OptionButton.new()
	_voice_mode_opt.add_item("自由麦 (VAD)" if OS.has_feature("quest") else "自由麦 (VAD · 按 V 开关)", 0)
	_voice_mode_opt.add_item("按键说话 (开麦后按住 X)" if OS.has_feature("quest") else "按键说话 (按住 V)", 1)
	_voice_mode_opt.item_selected.connect(func(idx: int) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_mode("ptt" if idx == 1 else "vad")
	)
	r_mode.add_child(_voice_mode_opt)

	var chk_row := HBoxContainer.new()
	chk_row.add_theme_constant_override("separation", 16)
	v.add_child(chk_row)
	_loopback_chk = CheckBox.new()
	_loopback_chk.text = "开启耳返自检"
	_loopback_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_loopback_test(on)
	)
	chk_row.add_child(_loopback_chk)
	_out_mute_chk = CheckBox.new()
	_out_mute_chk.text = "全局静音所有玩家输出"
	_out_mute_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_output_muted(on)
	)
	chk_row.add_child(_out_mute_chk)

	_voice_status_lbl = Label.new()
	_voice_status_lbl.text = "语音状态：未开启"
	_voice_status_lbl.add_theme_font_size_override("font_size", 12)
	v.add_child(_voice_status_lbl)

	_voice_meter = ProgressBar.new()
	_voice_meter.custom_minimum_size = Vector2(0, 10)
	_voice_meter.show_percentage = false
	v.add_child(_voice_meter)


func _build_embedded_section(parent: VBoxContainer) -> void:
	var v := _new_section(parent, "embedded", "本地内置服务端配置")
	_emb_name_edit = _mk_edit_row(v, "服务器名称:", "GoXRealm Embedded")
	var pr := HBoxContainer.new()
	pr.add_theme_constant_override("separation", 8)
	v.add_child(pr)
	pr.add_child(_mk_lbl("监听端口:"))
	_emb_port_spin = SpinBox.new()
	_emb_port_spin.min_value = 1024
	_emb_port_spin.max_value = 65535
	_emb_port_spin.value = 25545
	pr.add_child(_emb_port_spin)
	pr.add_child(_mk_lbl("大厅人数上限:"))
	_emb_max_spin = SpinBox.new()
	_emb_max_spin.min_value = 2
	_emb_max_spin.max_value = 64
	_emb_max_spin.value = 8
	pr.add_child(_emb_max_spin)

	_emb_pwd_edit = _mk_edit_row(v, "连接密码 (留空无密码):", "")
	_emb_pwd_edit.secret = true

	_emb_admin_pwd_edit = _mk_edit_row(v, "管理密码 (远端管理世界用，留空不启用):", "")
	_emb_admin_pwd_edit.secret = true

	var lr := HBoxContainer.new()
	lr.add_theme_constant_override("separation", 8)
	v.add_child(lr)
	lr.add_child(_mk_lbl("默认座位布局:"))
	_emb_layout_opt = OptionButton.new()
	_emb_layout_opt.add_item("Round (圆桌)", 0)
	_emb_layout_opt.add_item("Side-by-Side (并排)", 1)
	lr.add_child(_emb_layout_opt)
	lr.add_child(_mk_lbl("语音衰减距离 (0=不限):"))
	_emb_voice_dist_spin = SpinBox.new()
	_emb_voice_dist_spin.min_value = 0
	_emb_voice_dist_spin.max_value = 100
	_emb_voice_dist_spin.step = 0.5
	lr.add_child(_emb_voice_dist_spin)

	_emb_lan_chk = CheckBox.new()
	_emb_lan_chk.text = "启用 UDP 局域网广播发现"
	_emb_lan_chk.button_pressed = true
	v.add_child(_emb_lan_chk)

	_emb_autostart_chk = CheckBox.new()
	_emb_autostart_chk.text = "启动客户端时自动开启本地服务器"
	_emb_autostart_chk.button_pressed = false
	_emb_autostart_chk.toggled.connect(_on_emb_autostart_toggled)
	v.add_child(_emb_autostart_chk)

	_emb_status_lbl = Label.new()
	_emb_status_lbl.text = "○ 未启动"
	_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	v.add_child(_emb_status_lbl)

	var br := HBoxContainer.new()
	br.add_theme_constant_override("separation", 8)
	v.add_child(br)
	var save_btn := Button.new()
	save_btn.text = "保存配置"
	save_btn.pressed.connect(_on_save_embedded_cfg)
	br.add_child(save_btn)
	_emb_toggle_btn = Button.new()
	_emb_toggle_btn.text = "启动本地服务器"
	UiTheme.style_primary_button(_emb_toggle_btn)
	_emb_toggle_btn.pressed.connect(_on_toggle_embedded_server)
	br.add_child(_emb_toggle_btn)


func _build_bot_section(parent: VBoxContainer) -> void:
	var v := _new_section(parent, "bot", "AI Bot 自动化与 MCP / VMC / ASR 配置")
	var banner := HBoxContainer.new()
	banner.add_theme_constant_override("separation", 8)
	v.add_child(banner)
	_bot_banner_lbl = Label.new()
	_bot_banner_lbl.text = "○ 当前为普通玩家模式"
	_bot_banner_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner.add_child(_bot_banner_lbl)
	_bot_toggle_btn = Button.new()
	_bot_toggle_btn.text = "开启 Bot 模式"
	UiTheme.style_primary_button(_bot_toggle_btn)
	_bot_toggle_btn.pressed.connect(_on_toggle_bot)
	banner.add_child(_bot_toggle_btn)
	var mcp_btn := Button.new()
	mcp_btn.text = "复制 MCP JSON"
	mcp_btn.pressed.connect(_on_copy_mcp)
	banner.add_child(mcp_btn)

	_bot_listen_edit = _mk_edit_row(v, "Bot API / MCP 监听地址 (仅回环):", "127.0.0.1:25600")
	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 6)
	v.add_child(tr)
	tr.add_child(_mk_lbl("Bearer Token:"))
	_bot_token_edit = LineEdit.new()
	_bot_token_edit.editable = false
	_bot_token_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tr.add_child(_bot_token_edit)
	var cpy := Button.new()
	cpy.text = "复制"
	cpy.pressed.connect(func() -> void: DisplayServer.clipboard_set(_bot_token_edit.text); status_feedback.emit("已复制 Token", false))
	tr.add_child(cpy)
	var reg := Button.new()
	reg.text = "重置"
	reg.pressed.connect(func() -> void:
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			var r: Dictionary = await client.save_bot_config({"regenerateToken": true})
			if bool(r.get("ok", false)):
				apply_bot_status(r.get("data", {}), true)
	)
	tr.add_child(reg)

	var vmcr := HBoxContainer.new()
	vmcr.add_theme_constant_override("separation", 8)
	v.add_child(vmcr)
	vmcr.add_child(_mk_lbl("外部 VMC 混合模式:"))
	_bot_vmc_mode_opt = OptionButton.new()
	_bot_vmc_mode_opt.add_item("upper_body (上半身)", 0)
	_bot_vmc_mode_opt.add_item("full (全身)", 1)
	vmcr.add_child(_bot_vmc_mode_opt)
	_bot_vmc_udp_chk = CheckBox.new()
	_bot_vmc_udp_chk.text = "接收外部 VMC UDP"
	vmcr.add_child(_bot_vmc_udp_chk)
	_bot_vmc_addr_edit = LineEdit.new()
	_bot_vmc_addr_edit.placeholder_text = "127.0.0.1:39539"
	_bot_vmc_addr_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vmcr.add_child(_bot_vmc_addr_edit)

	var optr := HBoxContainer.new()
	optr.add_theme_constant_override("separation", 16)
	v.add_child(optr)
	_bot_mute_out_chk = CheckBox.new()
	_bot_mute_out_chk.text = "Bot 模式静音扬声器输出"
	optr.add_child(_bot_mute_out_chk)
	_bot_low_power_chk = CheckBox.new()
	_bot_low_power_chk.text = "启用低功耗降帧渲染"
	optr.add_child(_bot_low_power_chk)

	_bot_asr_chk = CheckBox.new()
	_bot_asr_chk.text = "启用流式语音识别 (ASR)"
	v.add_child(_bot_asr_chk)
	_bot_asr_bin_edit = _mk_edit_row(v, "ASR 可执行文件:", AsrAssetDownloaderScript.default_bin_asset_path())
	_bot_asr_model_edit = _mk_edit_row(v, "ASR 模型目录:", "assets/asr/streaming-zipformer-zh-en")
	_bot_asr_ws_edit = _mk_edit_row(v, "外部 ASR WebSocket 地址 (可选):", "")
	_build_asr_asset_card(v)

	var asr_grid := HFlowContainer.new()
	asr_grid.add_theme_constant_override("h_separation", 10)
	asr_grid.add_theme_constant_override("v_separation", 6)
	v.add_child(asr_grid)
	_bot_asr_thresh_spin = _mk_spin(asr_grid, "VAD 阈值", 0.001, 0.5, 0.002, 0.020)
	_bot_asr_min_spin = _mk_spin(asr_grid, "最小语音(ms)", 50, 2000, 50, 200)
	_bot_asr_silence_spin = _mk_spin(asr_grid, "静音断句(ms)", 200, 5000, 50, 1000)
	_bot_asr_threads_spin = _mk_spin(asr_grid, "ASR 线程数", 1, 16, 1, 2)

	var save_bot := Button.new()
	save_bot.text = "保存 Bot 配置"
	save_bot.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	UiTheme.style_primary_button(save_bot)
	save_bot.pressed.connect(_on_save_bot_cfg)
	v.add_child(save_bot)


func _build_servers_section(parent: VBoxContainer) -> void:
	var v := _new_section(parent, "servers", "多服务端保存与自动连接设置")
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	var desc := Label.new()
	desc.text = "启用「自动连接」后，客户端打开即在后台保持与服务端通信，随时接收私信与查询世界。"
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	top.add_child(desc)
	var add_btn := Button.new()
	add_btn.text = "+ 新增服务器"
	UiTheme.style_primary_button(add_btn)
	add_btn.pressed.connect(func() -> void: _open_srv_dlg({}))
	top.add_child(add_btn)

	_srv_box = VBoxContainer.new()
	_srv_box.add_theme_constant_override("separation", 8)
	v.add_child(_srv_box)


func _build_about_section(parent: VBoxContainer) -> void:
	var v := _new_section(parent, "about", "关于 GoXRealm")

	var app_ver := str(ProjectSettings.get_setting("application/config/version", "1.1.1"))
	if app_ver.is_empty():
		app_ver = "1.1.1"

	# Hero card: App icon + Name + Version
	var hero := PanelContainer.new()
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(hero, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 10, 14, 14)
	v.add_child(hero)

	var hero_h := HBoxContainer.new()
	hero_h.add_theme_constant_override("separation", 14)
	hero_h.alignment = BoxContainer.ALIGNMENT_BEGIN
	hero.add_child(hero_h)

	var icon_rect := TextureRect.new()
	icon_rect.custom_minimum_size = Vector2(72, 72)
	icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_tex: Texture2D = load("res://icon.svg")
	if icon_tex != null:
		icon_rect.texture = icon_tex
	hero_h.add_child(icon_rect)

	var hero_v := VBoxContainer.new()
	hero_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hero_v.add_theme_constant_override("separation", 4)
	hero_h.add_child(hero_v)

	var name_lbl := Label.new()
	name_lbl.text = "GoXRealm"
	name_lbl.add_theme_font_size_override("font_size", 20)
	name_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT)
	hero_v.add_child(name_lbl)

	_about_version_lbl = Label.new()
	_about_version_lbl.text = "版本号：v%s" % app_ver
	_about_version_lbl.add_theme_font_size_override("font_size", 13)
	_about_version_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	hero_v.add_child(_about_version_lbl)

	_add_about_info_row(
		v,
		"GitHub",
		ABOUT_GITHUB_DISPLAY,
		ABOUT_GITHUB_URL,
		"打开链接",
		func() -> void: OS.shell_open(ABOUT_GITHUB_URL),
		"复制",
		func() -> void:
			DisplayServer.clipboard_set(ABOUT_GITHUB_URL)
			status_feedback.emit("已复制 GitHub 地址", false)
	)

	_add_about_info_row(
		v,
		"交流群",
		ABOUT_QQ_GROUP,
		"QQ 交流群",
		"复制群号",
		func() -> void:
			DisplayServer.clipboard_set(ABOUT_QQ_GROUP)
			status_feedback.emit("已复制交流群号：" + ABOUT_QQ_GROUP, false)
	)

	_add_about_bilibili_card(v)


func _load_about_avatar_texture(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var loaded := load(res_path)
		if loaded is Texture2D:
			return loaded as Texture2D
	if FileAccess.file_exists(res_path):
		var bytes := FileAccess.get_file_as_bytes(res_path)
		if not bytes.is_empty():
			var img := Image.new()
			if img.load_png_from_buffer(bytes) == OK:
				img.generate_mipmaps()
				return ImageTexture.create_from_image(img)
	return null


func _make_circular_avatar_ring_box(bg_col: Color, border_col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(999)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.25
	sb.content_margin_left = 2
	sb.content_margin_right = 2
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	return sb


func _add_about_bilibili_card(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 10, 14, 12)
	parent.add_child(card)

	var outer_v := VBoxContainer.new()
	outer_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer_v.add_theme_constant_override("separation", 10)
	card.add_child(outer_v)

	var hdr_h := HBoxContainer.new()
	hdr_h.add_theme_constant_override("separation", 8)
	outer_v.add_child(hdr_h)

	var title_lbl := Label.new()
	title_lbl.text = "哔哩哔哩"
	title_lbl.add_theme_font_size_override("font_size", 13)
	title_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_h.add_child(title_lbl)

	var hint_lbl := Label.new()
	hint_lbl.text = "点击头像打开主页"
	hint_lbl.add_theme_font_size_override("font_size", 11)
	hint_lbl.add_theme_color_override("font_color", UiTheme.COL_TERTIARY)
	hdr_h.add_child(hint_lbl)

	var creators_row := HBoxContainer.new()
	creators_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	creators_row.add_theme_constant_override("separation", 12)
	outer_v.add_child(creators_row)

	_add_bilibili_creator_item(
		creators_row,
		ABOUT_BILIBILI_DISPLAY,
		ABOUT_BILIBILI_URL,
		ABOUT_BILIBILI_YINGXIANG_AVATAR
	)
	_add_bilibili_creator_item(
		creators_row,
		ABOUT_BILIBILI_AOSAKAYUKI_DISPLAY,
		ABOUT_BILIBILI_AOSAKAYUKI_URL,
		ABOUT_BILIBILI_AOSAKAYUKI_AVATAR
	)


func _add_bilibili_creator_item(
	parent: HBoxContainer,
	creator_name: String,
	space_url: String,
	avatar_res_path: String
) -> void:
	var item_card := PanelContainer.new()
	item_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(item_card, Color(1.0, 1.0, 1.0, 0.035), UiTheme.COL_BORDER, 10, 12, 10)
	parent.add_child(item_card)

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	item_card.add_child(row)

	var norm_ring := _make_circular_avatar_ring_box(Color(1.0, 1.0, 1.0, 0.04), UiTheme.COL_BORDER_STRONG)
	var hover_ring := _make_circular_avatar_ring_box(
		Color(UiTheme.COL_ACCENT.r, UiTheme.COL_ACCENT.g, UiTheme.COL_ACCENT.b, 0.16),
		UiTheme.COL_ACCENT_HOVER
	)

	var avatar_frame := PanelContainer.new()
	avatar_frame.custom_minimum_size = Vector2(60, 60)
	avatar_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	avatar_frame.add_theme_stylebox_override("panel", norm_ring)
	row.add_child(avatar_frame)

	var avatar_tex := TextureRect.new()
	avatar_tex.custom_minimum_size = Vector2(56, 56)
	avatar_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	avatar_tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	avatar_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := _load_about_avatar_texture(avatar_res_path)
	if tex != null:
		avatar_tex.texture = tex
	avatar_frame.add_child(avatar_tex)

	var avatar_btn := Button.new()
	avatar_btn.name = "BilibiliAvatarBtn"
	avatar_btn.focus_mode = Control.FOCUS_NONE
	avatar_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	avatar_btn.tooltip_text = "打开 %s 的哔哩哔哩主页 (%s)" % [creator_name, space_url]
	var empty_box := StyleBoxEmpty.new()
	for sb_key in ["normal", "hover", "pressed", "disabled", "focus"]:
		avatar_btn.add_theme_stylebox_override(sb_key, empty_box)
	avatar_btn.mouse_entered.connect(func() -> void:
		avatar_frame.add_theme_stylebox_override("panel", hover_ring)
	)
	avatar_btn.mouse_exited.connect(func() -> void:
		avatar_frame.add_theme_stylebox_override("panel", norm_ring)
	)
	avatar_btn.pressed.connect(func() -> void:
		OS.shell_open(space_url)
	)
	avatar_frame.add_child(avatar_btn)

	var info_v := VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_v.add_theme_constant_override("separation", 2)
	row.add_child(info_v)

	var name_lbl := Label.new()
	name_lbl.text = creator_name
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT)
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(name_lbl)

	var url_lbl := Label.new()
	url_lbl.text = space_url
	url_lbl.add_theme_font_size_override("font_size", 11)
	url_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	url_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(url_lbl)

	var copy_btn := Button.new()
	copy_btn.text = "复制"
	copy_btn.add_theme_font_size_override("font_size", 11)
	copy_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(space_url)
		status_feedback.emit("已复制 %s 主页地址" % creator_name, false)
	)
	row.add_child(copy_btn)


func _add_about_info_row(
	parent: VBoxContainer,
	title_txt: String,
	value_txt: String,
	sub_txt: String,
	primary_txt: String,
	on_primary: Callable,
	secondary_txt: String = "",
	on_secondary: Callable = Callable()
) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 10, 14, 10)
	parent.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var info_v := VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.add_theme_constant_override("separation", 2)
	row.add_child(info_v)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 8)
	info_v.add_child(top_h)

	var title_lbl := Label.new()
	title_lbl.text = title_txt
	title_lbl.add_theme_font_size_override("font_size", 13)
	title_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	top_h.add_child(title_lbl)

	var val_lbl := Label.new()
	val_lbl.text = value_txt
	val_lbl.add_theme_font_size_override("font_size", 14)
	val_lbl.add_theme_color_override("font_color", UiTheme.COL_TEXT)
	top_h.add_child(val_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = sub_txt
	sub_lbl.add_theme_font_size_override("font_size", 11)
	sub_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	sub_lbl.clip_text = true
	info_v.add_child(sub_lbl)

	if not secondary_txt.is_empty() and on_secondary.is_valid():
		var sec_btn := Button.new()
		sec_btn.text = secondary_txt
		sec_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sec_btn.pressed.connect(on_secondary)
		row.add_child(sec_btn)

	var pri_btn := Button.new()
	pri_btn.text = primary_txt
	pri_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiTheme.style_primary_button(pri_btn)
	pri_btn.pressed.connect(on_primary)
	row.add_child(pri_btn)


func _build_dialogs() -> void:
	_srv_add_dlg = AcceptDialog.new()
	_srv_add_dlg.title = "编辑服务器配置"
	_srv_add_dlg.ok_button_text = "保存"
	_srv_add_dlg.confirmed.connect(_on_srv_dlg_confirmed)
	add_child(_srv_add_dlg)
	var dv := VBoxContainer.new()
	dv.custom_minimum_size = Vector2(360, 0)
	dv.add_theme_constant_override("separation", 8)
	_srv_add_dlg.add_child(dv)
	_srv_name_edit = _mk_edit_row(dv, "名称:", "本地服务器")
	_srv_host_edit = _mk_edit_row(dv, "地址:", "127.0.0.1")
	var pr := HBoxContainer.new()
	dv.add_child(pr)
	pr.add_child(_mk_lbl("端口:"))
	_srv_port_spin = SpinBox.new()
	_srv_port_spin.min_value = 1
	_srv_port_spin.max_value = 65535
	_srv_port_spin.value = 25545
	pr.add_child(_srv_port_spin)
	_srv_pwd_edit = _mk_edit_row(dv, "密码 (可选):", "")
	_srv_pwd_edit.secret = true
	_srv_auto_chk = CheckBox.new()
	_srv_auto_chk.text = "打开客户端后自动连接"
	_srv_auto_chk.button_pressed = true
	dv.add_child(_srv_auto_chk)
	if OS.has_feature("quest"):
		_srv_host_edit.placeholder_text = "例如 192.168.1.100"


func _mk_lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 16 if OS.has_feature("quest") else 12)
	return l


func _mk_edit_row(parent: VBoxContainer, lbl_t: String, ph: String) -> LineEdit:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	parent.add_child(r)
	var l := _mk_lbl(lbl_t)
	l.custom_minimum_size = Vector2(140, 0)
	r.add_child(l)
	var le := LineEdit.new()
	le.placeholder_text = ph
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(le)
	return le


func _mk_spin(parent: Control, lbl_t: String, mn: float, mx: float, st: float, dv: float) -> SpinBox:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)
	box.add_child(_mk_lbl(lbl_t))
	var sp := SpinBox.new()
	sp.min_value = mn
	sp.max_value = mx
	sp.step = st
	sp.value = dv
	box.add_child(sp)
	return sp


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	state.profiles_updated.connect(func(_s: Dictionary) -> void: _sync_profile_and_servers())
	state.embedded_status_updated.connect(func(_st: Dictionary) -> void: _sync_embedded())
	state.bot_status_updated.connect(func(st: Dictionary) -> void: apply_bot_status(st, false))
	state.server_connections_updated.connect(func(_c: Array) -> void: _render_servers_list())


func refresh() -> void:
	if not is_inside_tree():
		return
	_sync_profile_and_servers()
	_sync_embedded()
	_refresh_mic_devices()
	_sync_audio_controls()
	refresh_xr_status()
	refresh_asr_asset_status()
	var state := get_node_or_null("/root/AppState")
	if state != null and not state.bot_status.is_empty():
		apply_bot_status(state.bot_status, true)


func _sync_profile_and_servers() -> void:
	if not is_inside_tree() or _profile_opt == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	_profile_opt.clear()
	var plist: Variant = state.profile_store.get("profiles", [])
	var active_uuid := str(state.profile_store.get("activeUuid", ""))
	var sel_idx := 0
	if typeof(plist) == TYPE_ARRAY:
		for i in range((plist as Array).size()):
			var p: Dictionary = (plist as Array)[i]
			var u := str(p.get("uuid", ""))
			_profile_opt.add_item(str(p.get("name", "Player")))
			_profile_opt.set_item_metadata(i, u)
			if u == active_uuid:
				sel_idx = i
	if _profile_opt.item_count > 0:
		_profile_opt.select(sel_idx)
	var active: Dictionary = state.get_active_profile()
	_profile_name_edit.text = str(active.get("name", ""))
	_profile_uuid_lbl.text = "当前玩家 UUID: " + str(active.get("uuid", ""))
	_camera_opt.select(1 if str(state.camera_mode) == "first" else 0)
	_render_servers_list()


func _add_public_server(conn: Dictionary) -> void:
	var sid := str(conn.id)
	var status := str(conn.get("state", "disconnected"))
	var online := status == "connected"
	var active := status in ["connected", "connecting", "reconnecting"]
	var states := {"connected": "在线", "connecting": "连接中", "reconnecting": "正在重连", "error": "连接失败"}
	var card := PanelContainer.new()
	UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 10, 8)
	_srv_box.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var title := _mk_lbl("[公共] %s  ·  %s" % [conn.get("name", ""), states.get(status, "离线")])
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(title)
	var notice: Variant = conn.get("announcement")
	if online and notice is Dictionary and notice.get("enabled", false) and not str(notice.get("title", "")).strip_edges().is_empty():
		var read := Button.new()
		read.text = "公告 · " + str(notice.title)
		read.clip_text = true
		read.custom_minimum_size.x = 180
		read.pressed.connect(func() -> void: announcement_requested.emit(sid))
		row.add_child(read)
	var auto_connect := CheckBox.new()
	auto_connect.text = "自动连接"
	auto_connect.button_pressed = bool(conn.get("autoConnect", true))
	auto_connect.toggled.connect(func(enabled: bool) -> void:
		var client := get_node_or_null("/root/BridgeClient")
		if client == null:
			return
		var result: Dictionary = await client.update_server(sid, {"autoConnect": enabled})
		if not result.get("ok", false):
			status_feedback.emit(str(result.get("error", "无法保存自动连接设置")), true)
		await client.get_connections()
	)
	row.add_child(auto_connect)
	var toggle := Button.new()
	toggle.text = "断开" if active else "连接"
	toggle.pressed.connect(func() -> void:
		var client := get_node_or_null("/root/BridgeClient")
		if client == null:
			return
		var result: Dictionary
		if active:
			result = await client.disconnect_server_conn(sid)
		else:
			result = await client.connect_server_conn(sid)
		if not bool(result.get("ok", false)):
			status_feedback.emit(str(result.get("error", "连接操作失败")), true)
	)
	row.add_child(toggle)


func _render_servers_list() -> void:
	if not is_inside_tree() or _srv_box == null:
		return
	for ch in _srv_box.get_children():
		ch.queue_free()
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var has_public := false
	for conn in state.server_connections:
		if conn is Dictionary and str(conn.get("id", "")).begins_with("public-"):
			_add_public_server(conn)
			has_public = true
	var saved: Variant = state.profile_store.get("servers", [])
	if typeof(saved) != TYPE_ARRAY or (saved as Array).is_empty():
		if not has_public:
			_srv_box.add_child(_mk_lbl("暂无保存的服务端。"))
		return
	for s_var in saved:
		if typeof(s_var) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = s_var
		var sid := str(s.get("id", ""))
		var card := PanelContainer.new()
		UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 10, 8)
		_srv_box.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ac_txt := "自动连接: 开" if bool(s.get("autoConnect", true)) else "自动连接: 关"
		var pw_txt := " · 已存密码" if not str(s.get("password", "")).is_empty() else ""
		lbl.text = "%s (%s:%d)  ·  %s%s" % [str(s.get("name", "")), str(s.get("host", "")), int(s.get("port", 25545)), ac_txt, pw_txt]
		row.add_child(lbl)

		var ac_chk := CheckBox.new()
		ac_chk.text = "自动连接"
		ac_chk.button_pressed = bool(s.get("autoConnect", true))
		var cap_s := s
		ac_chk.toggled.connect(func(on: bool) -> void:
			var client := get_node_or_null("/root/BridgeClient")
			if client != null:
				await client.update_server(sid, {
					"name": str(cap_s.get("name", "")),
					"host": str(cap_s.get("host", "127.0.0.1")),
					"port": int(cap_s.get("port", 25545)),
					"autoConnect": on,
				})
				await client.get_connections()
		)
		row.add_child(ac_chk)

		var edit_btn := Button.new()
		edit_btn.text = "编辑"
		edit_btn.pressed.connect(func() -> void: _open_srv_dlg(cap_s))
		row.add_child(edit_btn)

		var del_btn := Button.new()
		del_btn.text = "删除"
		UiTheme.style_danger_button(del_btn)
		del_btn.pressed.connect(func() -> void:
			var client := get_node_or_null("/root/BridgeClient")
			if client != null:
				await client.delete_server(sid)
				await client.get_connections()
		)
		row.add_child(del_btn)


func _open_srv_dlg(s: Dictionary) -> void:
	_srv_edit_id = str(s.get("id", ""))
	_srv_name_edit.text = str(s.get("name", ""))
	_srv_host_edit.text = str(s.get("host", "" if OS.has_feature("quest") else "127.0.0.1"))
	_srv_port_spin.value = float(s.get("port", 25545))
	_srv_pwd_edit.text = ""
	_srv_auto_chk.button_pressed = bool(s.get("autoConnect", true))
	_srv_add_dlg.popup_centered(Vector2i(400, 310))
	if OS.has_feature("quest"):
		_srv_host_edit.grab_focus.call_deferred()


func _on_srv_dlg_confirmed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var host := _srv_host_edit.text.strip_edges()
	if host.is_empty():
		return
	if OS.has_feature("quest"):
		_srv_port_spin.apply()
	var payload := {
		"name": _srv_name_edit.text.strip_edges() if not _srv_name_edit.text.strip_edges().is_empty() else host,
		"host": host,
		"port": int(_srv_port_spin.value),
		"autoConnect": _srv_auto_chk.button_pressed,
	}
	if not _srv_pwd_edit.text.is_empty() or _srv_edit_id.is_empty():
		payload["password"] = _srv_pwd_edit.text
	if _srv_edit_id.is_empty():
		await client.add_server(payload)
	else:
		await client.update_server(_srv_edit_id, payload)
	await client.get_connections()


func _sync_video_controls() -> void:
	for key in _quest_video_buttons:
		for value in _quest_video_buttons[key]:
			var button: Button = _quest_video_buttons[key][value]
			var selected: bool = _video_settings[key] == value
			button.set_pressed_no_signal(selected)
			UiTheme.style_seg_button(button, selected)
	if _fs_res_opt == null:
		return
	_suppress_video = true
	var cur_mode := str(_video_settings["window_mode"])
	for k in _win_mode_btns.keys():
		var btn: Button = _win_mode_btns[k]
		var active := str(k) == cur_mode
		btn.set_pressed_no_signal(active)
		UiTheme.style_seg_button(btn, active)
	var presets := VideoSettings.build_resolution_presets(DisplayServer.screen_get_size(), str(_video_settings["fullscreen_resolution"]))
	_fs_res_opt.clear()
	var sel := 0
	for i in range(presets.size()):
		var p: Dictionary = presets[i]
		_fs_res_opt.add_item(str(p["label"]))
		_fs_res_opt.set_item_metadata(i, str(p["id"]))
		if str(p["id"]) == str(_video_settings["fullscreen_resolution"]):
			sel = i
	if _fs_res_opt.item_count > 0:
		_fs_res_opt.select(sel)
	_fs_res_opt.disabled = (cur_mode != "exclusive_fullscreen")
	var rs := float(_video_settings["render_scale"])
	_render_scale_slider.set_value_no_signal(rs)
	_render_scale_lbl.text = "%d%%" % roundi(rs * 100.0)
	for i in range(_aa_opt.item_count):
		if str(_aa_opt.get_item_metadata(i)) == str(_video_settings["aa_mode"]):
			_aa_opt.select(i)
			break
	for i in range(_aniso_opt.item_count):
		if _aniso_opt.get_item_id(i) == int(_video_settings["anisotropy"]):
			_aniso_opt.select(i)
			break
	_suppress_video = false


func _sync_embedded() -> void:
	if not is_inside_tree() or _emb_name_edit == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	_suppress_emb_sync = true
	var st: Dictionary = state.embedded_status
	var running := bool(st.get("running", false))
	var cfg: Dictionary = st.get("config", {}) if typeof(st.get("config")) == TYPE_DICTIONARY else {}
	if not cfg.is_empty():
		_emb_name_edit.text = str(cfg.get("serverName", "GoXRealm Embedded"))
		_emb_port_spin.value = float(cfg.get("port", 25545))
		_emb_pwd_edit.text = str(cfg.get("roomPassword", ""))
		if _emb_admin_pwd_edit != null:
			_emb_admin_pwd_edit.text = str(cfg.get("adminPassword", ""))
		_emb_max_spin.value = float(cfg.get("maxPlayers", 7))
		_emb_layout_opt.select(1 if int(cfg.get("defaultRoomLayout", 0)) == 1 else 0)
		_emb_voice_dist_spin.value = float(cfg.get("voiceMaxDistance", 0.0))
		_emb_lan_chk.set_pressed_no_signal(bool(cfg.get("enableLanDiscovery", true)))
		if _emb_autostart_chk != null:
			_emb_autostart_chk.set_pressed_no_signal(bool(cfg.get("autoStart", false)))
	var last_err := str(st.get("lastError", ""))
	if running:
		var address := "127.0.0.1:%d" % int(st.get("port", 25545))
		if OS.has_feature("quest"):
			address = state.get_embedded_lan_address()
		_emb_status_lbl.text = "● 运行中 (%s)" % address if not address.is_empty() else "● 运行中"
		_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
	elif not last_err.is_empty():
		_emb_status_lbl.text = "○ 未启动 (%s)" % last_err
		_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_DANGER)
	else:
		_emb_status_lbl.text = "○ 未启动"
		_emb_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_emb_toggle_btn.text = "停止本地服务器" if running else "启动本地服务器"
	if running:
		UiTheme.style_danger_button(_emb_toggle_btn)
	else:
		UiTheme.style_primary_button(_emb_toggle_btn)
	_suppress_emb_sync = false


func _on_profile_selected(idx: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and idx >= 0:
		await client.select_profile(str(_profile_opt.get_item_metadata(idx)))


func _on_create_profile() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.create_profile("")


func _on_save_profile_name() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or state == null:
		return
	var active: Dictionary = state.get_active_profile()
	var n := _profile_name_edit.text.strip_edges()
	if not n.is_empty():
		var result: Dictionary = await client.update_profile(str(active.get("uuid", "")), {"name": n})
		if not bool(result.get("ok", false)):
			status_feedback.emit(str(result.get("error", "昵称保存失败")), true)
			return
		status_feedback.emit("已更新角色昵称", false)


func _on_delete_profile() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null or state == null:
		return
	await client.delete_profile(str(state.get_active_profile().get("uuid", "")))


func _collect_emb_cfg() -> Dictionary:
	if OS.has_feature("quest"):
		_emb_port_spin.apply()
		_emb_max_spin.apply()
	return {
		"serverName": _emb_name_edit.text.strip_edges(),
		"port": int(_emb_port_spin.value),
		"roomPassword": _emb_pwd_edit.text,
		"adminPassword": _emb_admin_pwd_edit.text if _emb_admin_pwd_edit != null else "",
		"maxPlayers": int(_emb_max_spin.value),
		"defaultRoomLayout": _emb_layout_opt.get_selected_id(),
		"enableLanDiscovery": _emb_lan_chk.button_pressed,
		"autoStart": _emb_autostart_chk.button_pressed if _emb_autostart_chk != null else false,
		"voiceMaxDistance": float(_emb_voice_dist_spin.value),
	}


func _on_emb_autostart_toggled(on: bool) -> void:
	if _suppress_emb_sync:
		return
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var r: Dictionary = await client.save_embedded_server_config(_collect_emb_cfg())
	if bool(r.get("ok", false)):
		status_feedback.emit("已开启自动启动本地服务器" if on else "已关闭自动启动本地服务器", false)
	else:
		status_feedback.emit("保存本地服务器配置失败: " + str(r.get("error", "")), true)


func _on_save_embedded_cfg() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var r: Dictionary = await client.save_embedded_server_config(_collect_emb_cfg())
	if bool(r.get("ok", false)):
		status_feedback.emit("已保存内置服务器配置", false)
	else:
		status_feedback.emit("保存内置服务器配置失败: " + str(r.get("error", "")), true)


func _on_toggle_embedded_server() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var state := get_node_or_null("/root/AppState")
	if client == null:
		return
	var running := state != null and bool(state.embedded_status.get("running", false))
	_emb_toggle_btn.disabled = true
	if running:
		var r: Dictionary = await client.stop_embedded_server()
		await client.get_connections()
		if bool(r.get("ok", false)):
			status_feedback.emit("已停止本地服务器", false)
		else:
			status_feedback.emit("停止本地服务器失败: " + str(r.get("error", "")), true)
	else:
		var r: Dictionary = await client.start_embedded_server(_collect_emb_cfg())
		if bool(r.get("ok", false)):
			await client.get_connections()
			status_feedback.emit("本地服务器已启动", false)
		else:
			status_feedback.emit("启动本地服务器失败: " + str(r.get("error", "")), true)
	_emb_toggle_btn.disabled = false


func _collect_bot_patch() -> Dictionary:
	return {
		"listenAddr": _bot_listen_edit.text.strip_edges() if not _bot_listen_edit.text.strip_edges().is_empty() else "127.0.0.1:25600",
		"vmcUdpEnabled": _bot_vmc_udp_chk.button_pressed,
		"vmcUdpAddr": _bot_vmc_addr_edit.text.strip_edges() if not _bot_vmc_addr_edit.text.strip_edges().is_empty() else "127.0.0.1:39539",
		"vmcBlendMode": "full" if _bot_vmc_mode_opt.selected == 1 else "upper_body",
		"muteOutputAudio": _bot_mute_out_chk.button_pressed,
		"lowPowerRender": _bot_low_power_chk.button_pressed,
		"asrEnabled": _bot_asr_chk.button_pressed,
		"asrBinPath": _bot_asr_bin_edit.text.strip_edges(),
		"asrModelDir": _bot_asr_model_edit.text.strip_edges(),
		"asrVadThreshold": float(_bot_asr_thresh_spin.value),
		"asrMinSpeechMs": int(_bot_asr_min_spin.value),
		"asrVadSilenceMs": int(_bot_asr_silence_spin.value),
		"asrNumThreads": int(_bot_asr_threads_spin.value),
		"asrWsUrl": _bot_asr_ws_edit.text.strip_edges(),
	}


func _on_save_bot_cfg() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		var r: Dictionary = await client.save_bot_config(_collect_bot_patch())
		if bool(r.get("ok", false)):
			apply_bot_status(r.get("data", {}), true)
			status_feedback.emit("已保存 Bot 配置", false)


func _on_toggle_bot() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var cur := bool(_bot_latest_status.get("active", false))
	if not cur:
		await client.save_bot_config(_collect_bot_patch())
	var r: Dictionary = await client.toggle_bot_mode(not cur)
	if bool(r.get("ok", false)):
		apply_bot_status(r.get("data", {}), true)


func _on_copy_mcp() -> void:
	var eff := str(_bot_latest_status.get("effectiveListenAddr", _bot_listen_edit.text.strip_edges()))
	if eff.is_empty():
		eff = "127.0.0.1:25600"
	var snippet := {
		"mcpServers": {
			"vrm-bot": {
				"type": "streamable-http",
				"url": str(_bot_latest_status.get("mcpUrl", "http://%s/mcp" % eff)),
				"headers": {"Authorization": "Bearer " + _bot_token_edit.text.strip_edges()},
			}
		}
	}
	DisplayServer.clipboard_set(JSON.stringify(snippet, "  "))
	status_feedback.emit("已复制 MCP 配置 JSON", false)


func _refresh_mic_devices() -> void:
	if _mic_device_opt == null:
		return
	_mic_device_opt.clear()
	var devs: PackedStringArray
	if world_ctrl != null and world_ctrl.voice_engine != null:
		devs = world_ctrl.voice_engine.get_input_devices()
	else:
		devs = AudioServer.get_input_device_list()
	if devs.is_empty():
		devs = PackedStringArray(["Default"])
	var cur := ""
	if not OS.has_feature("headless") and AudioServer.get_driver_name() != "Dummy":
		cur = str(AudioServer.input_device)
	if cur.is_empty() and world_ctrl != null and world_ctrl.voice_engine != null:
		cur = str(world_ctrl.voice_engine.selected_input_device)
	var sel_idx := 0
	for i in range(devs.size()):
		_mic_device_opt.add_item(devs[i], i)
		if devs[i] == cur:
			sel_idx = i
	if _mic_device_opt.item_count > 0:
		_mic_device_opt.select(sel_idx)


func _on_voice_state_changed(_active: bool, _is_muted: bool, _vmode: String) -> void:
	_sync_audio_controls()


func _sync_audio_controls() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null or _mic_toggle_btn == null:
		return
	var ve: Node = world_ctrl.voice_engine
	_mic_toggle_btn.text = "关闭麦克风" if ve.mic_active else "开启麦克风"
	_mic_mute_btn.disabled = not ve.mic_active
	_mic_mute_btn.text = "取消静音" if ve.muted else "静音"
	_voice_status_lbl.text = "语音状态：%s" % ("已静音" if ve.muted else ("已开启" if ve.mic_active else "未开启"))
	if _voice_mode_opt != null:
		_voice_mode_opt.select(1 if str(ve.mode) == "ptt" else 0)
	if _loopback_chk != null:
		_loopback_chk.set_pressed_no_signal(bool(ve.loopback_test))
	if _out_mute_chk != null:
		_out_mute_chk.set_pressed_no_signal(bool(ve.output_muted))
	if _voice_meter != null and (not ve.mic_active or ve.muted):
		_voice_meter.value = 0.0


func _on_toggle_mic() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null:
		return
	var ve: Node = world_ctrl.voice_engine
	if ve.mic_active:
		ve.stop_mic()
	else:
		ve.start_mic()
		ve.set_muted(false)
	_sync_audio_controls()


func _on_toggle_mic_mute() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null or not world_ctrl.voice_engine.mic_active:
		return
	var ve: Node = world_ctrl.voice_engine
	ve.set_muted(not ve.muted)
	_sync_audio_controls()


func _on_voice_activity(rms: float, transmitting: bool) -> void:
	if _voice_meter != null:
		_voice_meter.value = clampf(rms * 5.0, 0.0, 1.0) * 100.0
	if _voice_status_lbl != null and world_ctrl != null and world_ctrl.voice_engine != null and world_ctrl.voice_engine.mic_active and not world_ctrl.voice_engine.muted:
		_voice_status_lbl.text = "语音状态：正在发送音频..." if transmitting else "语音状态：已开启待机"


func _build_openxr_section(parent: VBoxContainer) -> void:
	var quest := OS.has_feature("quest")
	var v := _new_section(parent, "openxr", "Quest 设置" if quest else "OpenXR (PCVR / SteamVR) 设置")
	var card := PanelContainer.new()
	UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 12, 10)
	v.add_child(card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	card.add_child(cv)

	_xr_status_lbl = Label.new()
	_xr_status_lbl.text = "状态：桌面模式 (OpenXR 未激活)"
	_xr_status_lbl.add_theme_font_size_override("font_size", 13)
	cv.add_child(_xr_status_lbl)

	_xr_runtime_lbl = Label.new()
	_xr_runtime_lbl.text = "支持 SteamVR (Valve Index / HTC Vive)、Oculus Touch、PICO 4、手势追踪 (hand_interaction_ext)"
	if quest:
		_xr_runtime_lbl.text = "按左手菜单键展开腕表，按 Y 键打开主菜单或在大厅重新定位。"
	_xr_runtime_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_xr_runtime_lbl.add_theme_font_size_override("font_size", 11)
	_xr_runtime_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	cv.add_child(_xr_runtime_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	v.add_child(btn_row)

	_xr_toggle_btn = Button.new()
	_xr_toggle_btn.text = "启动 OpenXR (重启进入 PCVR)"
	_xr_toggle_btn.custom_minimum_size = Vector2(220, 36)
	UiTheme.style_primary_button(_xr_toggle_btn)
	_xr_toggle_btn.pressed.connect(func() -> void: xr_toggle_requested.emit())
	btn_row.add_child(_xr_toggle_btn)

	_xr_calibrate_btn = Button.new()
	_xr_calibrate_btn.text = "身高校准"
	_xr_calibrate_btn.custom_minimum_size = Vector2(120, 36)
	_xr_calibrate_btn.pressed.connect(func() -> void:
		xr_calibrate_height_requested.emit()
		status_feedback.emit("已触发 XR 站姿身高校准", false)
	)
	btn_row.add_child(_xr_calibrate_btn)

	var loco_row := HBoxContainer.new()
	loco_row.add_theme_constant_override("separation", 8)
	v.add_child(loco_row)
	loco_row.add_child(_mk_lbl("XR 移动方式:"))
	_xr_locomotion_opt = OptionButton.new()
	_xr_locomotion_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xr_locomotion_opt.add_item("连续平滑移动 (Continuous)", 0)
	_xr_locomotion_opt.add_item("抛物线瞬移 (Teleport)", 1)
	_xr_locomotion_opt.item_selected.connect(func(idx: int) -> void:
		if _suppress_xr_sync:
			return
		var mode := _xr_locomotion_opt.get_item_id(idx)
		xr_locomotion_mode_selected.emit(mode)
	)
	loco_row.add_child(_xr_locomotion_opt)

	_xr_passthrough_chk = CheckBox.new()
	_xr_passthrough_chk.visible = not quest
	_xr_passthrough_chk.text = "启用 MR 透视背景 (需运行时支持 Alpha Blend)"
	_xr_passthrough_chk.toggled.connect(func(on: bool) -> void:
		if _suppress_xr_sync:
			return
		xr_passthrough_toggled.emit(on)
	)
	v.add_child(_xr_passthrough_chk)

	var hint := Label.new()
	hint.visible = not quest
	hint.text = "提示：默认以纯桌面模式启动且不会唤醒 SteamVR；点击按钮或使用 --xr / --openxr 参数进入 PCVR，左手菜单键/手腕胶囊可随时展开空间面板。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	v.add_child(hint)


func _on_xr_state_changed(_active: bool) -> void:
	refresh_xr_status()


func _on_xr_passthrough_changed(_enabled: bool) -> void:
	refresh_xr_status()


func refresh_xr_status() -> void:
	if not is_inside_tree() or _xr_status_lbl == null:
		return
	var xm: Variant = world_ctrl.get("xr_manager") if world_ctrl != null else null
	var st: Dictionary = xm.get_runtime_status() if (xm != null and xm.has_method("get_runtime_status")) else {}
	var active := bool(st.get("xr_active", false))
	var can_in_proc := bool(st.get("can_start_in_process", false))
	var rt_name := str(st.get("runtime_name", ""))
	var sys_name := str(st.get("system_name", ""))
	var hz := float(st.get("refresh_rate", 90.0))
	var pt_sup := bool(st.get("passthrough_supported", false))
	var pt_on := bool(st.get("passthrough_enabled", false))

	if active:
		var detail := rt_name if not rt_name.is_empty() else "OpenXR"
		if not sys_name.is_empty():
			detail += " · " + sys_name
		_xr_status_lbl.text = "● OpenXR 已激活 (%s @ %.0fHz)" % [detail, hz]
		_xr_status_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
		_xr_toggle_btn.text = "退出应用" if OS.has_feature("quest") else "退出 OpenXR (返回桌面)"
		UiTheme.style_danger_button(_xr_toggle_btn)
	else:
		_xr_status_lbl.text = "○ 当前为桌面模式 (OpenXR 未激活)"
		_xr_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		if can_in_proc:
			_xr_toggle_btn.text = "进入 OpenXR (PCVR)"
		else:
			_xr_toggle_btn.text = "启动 OpenXR (重启进入 PCVR)"
		UiTheme.style_primary_button(_xr_toggle_btn)

	_xr_calibrate_btn.disabled = not active
	_suppress_xr_sync = true
	if world_ctrl != null and world_ctrl.get("local_player") != null:
		var lp: Node = world_ctrl.get("local_player")
		var mode := int(lp.get("xr_locomotion_mode"))
		_xr_locomotion_opt.select(1 if mode == 1 else 0)
	_xr_passthrough_chk.disabled = (not active) or (not pt_sup)
	_xr_passthrough_chk.set_pressed_no_signal(pt_on)
	_suppress_xr_sync = false


# ---- Bot ASR Asset Downloader UI & Actions ----

func get_asr_downloader() -> AsrAssetDownloaderScript:
	return _asr_downloader


func _init_asr_downloader() -> void:
	if _asr_downloader != null:
		return
	_asr_downloader = AsrAssetDownloaderScript.new()
	_asr_downloader.name = "AsrAssetDownloader"
	_asr_downloader.state_changed.connect(_on_asr_downloader_state_changed)
	_asr_downloader.task_finished.connect(_on_asr_download_finished)
	add_child(_asr_downloader)


func _build_asr_asset_card(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 12, 10)
	parent.add_child(card)

	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	card.add_child(cv)

	var title_lbl := Label.new()
	title_lbl.text = "ASR 资源下载与本地检测 (sherpa-onnx %s · 流式双语 Zipformer)" % AsrAssetDownloaderScript.SHERPA_VERSION
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_lbl.add_theme_font_size_override("font_size", 12)
	cv.add_child(title_lbl)

	_asr_bin_status_lbl = Label.new()
	_asr_bin_status_lbl.text = "可执行文件: 检测中..."
	_asr_bin_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_asr_bin_status_lbl.add_theme_font_size_override("font_size", 11)
	cv.add_child(_asr_bin_status_lbl)

	_asr_model_status_lbl = Label.new()
	_asr_model_status_lbl.text = "语音模型: 检测中..."
	_asr_model_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_asr_model_status_lbl.add_theme_font_size_override("font_size", 11)
	cv.add_child(_asr_model_status_lbl)

	var src_row := HBoxContainer.new()
	src_row.add_theme_constant_override("separation", 8)
	cv.add_child(src_row)
	var src_lbl := _mk_lbl("模型下载源:")
	src_lbl.custom_minimum_size = Vector2(140, 0)
	src_row.add_child(src_lbl)
	_asr_source_opt = OptionButton.new()
	_asr_source_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_asr_source_opt.clip_text = true
	_asr_source_opt.add_item("HuggingFace 官方直连 (仅 int8 ~180MB)", 0)
	_asr_source_opt.set_item_metadata(0, AsrAssetDownloaderScript.MODEL_SOURCE_HF)
	_asr_source_opt.add_item("HF-Mirror 镜像直连 (仅 int8 ~180MB)", 1)
	_asr_source_opt.set_item_metadata(1, AsrAssetDownloaderScript.MODEL_SOURCE_HF_MIRROR)
	_asr_source_opt.add_item("GitHub Release 完整归档 (~488MB tar.bz2)", 2)
	_asr_source_opt.set_item_metadata(2, AsrAssetDownloaderScript.MODEL_SOURCE_GITHUB_ARCHIVE)
	src_row.add_child(_asr_source_opt)

	_asr_mirror_edit = _mk_edit_row(cv, "GitHub 加速前缀(可选):", "例如 https://ghfast.top/ (留空直连)")

	var btn_flow := HFlowContainer.new()
	btn_flow.add_theme_constant_override("h_separation", 8)
	btn_flow.add_theme_constant_override("v_separation", 6)
	cv.add_child(btn_flow)

	_asr_dl_all_btn = Button.new()
	_asr_dl_all_btn.text = "一键下载全部"
	UiTheme.style_primary_button(_asr_dl_all_btn)
	_asr_dl_all_btn.pressed.connect(_on_asr_download_all_pressed)
	btn_flow.add_child(_asr_dl_all_btn)

	_asr_dl_bin_btn = Button.new()
	_asr_dl_bin_btn.text = "下载可执行文件"
	_asr_dl_bin_btn.pressed.connect(_on_asr_download_bin_pressed)
	btn_flow.add_child(_asr_dl_bin_btn)

	_asr_dl_model_btn = Button.new()
	_asr_dl_model_btn.text = "下载语音模型"
	_asr_dl_model_btn.pressed.connect(_on_asr_download_model_pressed)
	btn_flow.add_child(_asr_dl_model_btn)

	_asr_cancel_btn = Button.new()
	_asr_cancel_btn.text = "取消下载"
	_asr_cancel_btn.disabled = true
	UiTheme.style_danger_button(_asr_cancel_btn)
	_asr_cancel_btn.pressed.connect(_on_asr_cancel_pressed)
	btn_flow.add_child(_asr_cancel_btn)

	_asr_inspect_btn = Button.new()
	_asr_inspect_btn.text = "检测本地"
	_asr_inspect_btn.pressed.connect(_on_asr_inspect_pressed)
	btn_flow.add_child(_asr_inspect_btn)

	_asr_open_dir_btn = Button.new()
	_asr_open_dir_btn.text = "打开目录"
	_asr_open_dir_btn.pressed.connect(_on_asr_open_dir_pressed)
	btn_flow.add_child(_asr_open_dir_btn)

	_asr_progress_bar = ProgressBar.new()
	_asr_progress_bar.min_value = 0.0
	_asr_progress_bar.max_value = 100.0
	_asr_progress_bar.value = 0.0
	_asr_progress_bar.custom_minimum_size = Vector2(0, 14)
	_asr_progress_bar.visible = false
	cv.add_child(_asr_progress_bar)

	_asr_progress_lbl = Label.new()
	_asr_progress_lbl.text = "安装目录: " + AsrAssetDownloaderScript.default_install_root()
	_asr_progress_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_asr_progress_lbl.add_theme_font_size_override("font_size", 11)
	_asr_progress_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	cv.add_child(_asr_progress_lbl)


func refresh_asr_asset_status() -> void:
	if not is_inside_tree() or _asr_bin_status_lbl == null:
		return
	var cfg_bin := _bot_asr_bin_edit.text.strip_edges() if _bot_asr_bin_edit != null else ""
	var cfg_model := _bot_asr_model_edit.text.strip_edges() if _bot_asr_model_edit != null else ""
	var info: Dictionary = _asr_downloader.inspect_local(cfg_bin, cfg_model) if _asr_downloader != null else AsrAssetDownloaderScript.inspect_all(cfg_bin, cfg_model)

	var bin_info: Dictionary = info.get("binary", {})
	if bool(bin_info.get("ok", false)):
		_asr_bin_status_lbl.text = "可执行文件: 就绪 (%s)" % str(bin_info.get("path", ""))
		_asr_bin_status_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
	elif bool(bin_info.get("exists", false)):
		var missing_libs: Array = bin_info.get("missing_libs", [])
		_asr_bin_status_lbl.text = "可执行文件: 缺少运行时依赖 (%s)" % ", ".join(missing_libs)
		_asr_bin_status_lbl.add_theme_color_override("font_color", Color(0.95, 0.72, 0.25))
	else:
		_asr_bin_status_lbl.text = "可执行文件: 未安装 (可点击上方按钮自动下载)"
		_asr_bin_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)

	var model_info: Dictionary = info.get("model", {})
	if bool(model_info.get("ok", false)):
		var variant := str(model_info.get("variant", ""))
		var variant_tag := " [%s]" % variant if not variant.is_empty() else ""
		_asr_model_status_lbl.text = "语音模型: 就绪%s (%s)" % [variant_tag, str(model_info.get("path", ""))]
		_asr_model_status_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
	elif bool(model_info.get("exists", false)):
		var missing_files: Array = model_info.get("missing", [])
		_asr_model_status_lbl.text = "语音模型: 目录不完整，缺少 %s" % ", ".join(missing_files)
		_asr_model_status_lbl.add_theme_color_override("font_color", Color(0.95, 0.72, 0.25))
	else:
		_asr_model_status_lbl.text = "语音模型: 未安装 (streaming-zipformer-zh-en)"
		_asr_model_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)

	_update_asr_buttons_busy_state()


func _selected_asr_model_source() -> String:
	if _asr_source_opt == null or _asr_source_opt.selected < 0:
		return AsrAssetDownloaderScript.MODEL_SOURCE_HF
	var meta: Variant = _asr_source_opt.get_item_metadata(_asr_source_opt.selected)
	return str(meta) if meta != null else AsrAssetDownloaderScript.MODEL_SOURCE_HF


func _entered_github_mirror() -> String:
	return _asr_mirror_edit.text.strip_edges() if _asr_mirror_edit != null else ""


func _update_asr_buttons_busy_state() -> void:
	var busy := _asr_downloader != null and _asr_downloader.is_busy()
	if _asr_dl_all_btn != null:
		_asr_dl_all_btn.disabled = busy
	if _asr_dl_bin_btn != null:
		_asr_dl_bin_btn.disabled = busy
	if _asr_dl_model_btn != null:
		_asr_dl_model_btn.disabled = busy
	if _asr_cancel_btn != null:
		_asr_cancel_btn.disabled = not busy


func _on_asr_download_all_pressed() -> void:
	if _asr_downloader == null:
		return
	if not _asr_downloader.start_download_all(_selected_asr_model_source(), _entered_github_mirror()):
		status_feedback.emit("ASR 下载任务正在进行或当前平台不支持", true)
	_update_asr_buttons_busy_state()


func _on_asr_download_bin_pressed() -> void:
	if _asr_downloader == null:
		return
	if not _asr_downloader.start_download_binary(_entered_github_mirror()):
		status_feedback.emit("ASR 可执行文件下载启动失败或正在下载中", true)
	_update_asr_buttons_busy_state()


func _on_asr_download_model_pressed() -> void:
	if _asr_downloader == null:
		return
	if not _asr_downloader.start_download_model(_selected_asr_model_source(), _entered_github_mirror()):
		status_feedback.emit("ASR 模型下载启动失败或正在下载中", true)
	_update_asr_buttons_busy_state()


func _on_asr_cancel_pressed() -> void:
	if _asr_downloader != null:
		_asr_downloader.cancel()
	_update_asr_buttons_busy_state()


func _on_asr_inspect_pressed() -> void:
	refresh_asr_asset_status()
	var cfg_bin := _bot_asr_bin_edit.text.strip_edges() if _bot_asr_bin_edit != null else ""
	var cfg_model := _bot_asr_model_edit.text.strip_edges() if _bot_asr_model_edit != null else ""
	var info: Dictionary = _asr_downloader.inspect_local(cfg_bin, cfg_model) if _asr_downloader != null else AsrAssetDownloaderScript.inspect_all(cfg_bin, cfg_model)
	var changed := false
	var bin_info: Dictionary = info.get("binary", {})
	if bool(bin_info.get("ok", false)) and _bot_asr_bin_edit != null:
		var found_bin := str(bin_info.get("path", ""))
		if not found_bin.is_empty() and cfg_bin != found_bin and not bool(AsrAssetDownloaderScript.inspect_binary(cfg_bin).get("ok", false)):
			_bot_asr_bin_edit.text = found_bin
			changed = true
	var model_info: Dictionary = info.get("model", {})
	if bool(model_info.get("ok", false)) and _bot_asr_model_edit != null:
		var found_model := str(model_info.get("path", ""))
		if not found_model.is_empty() and cfg_model != found_model and not bool(AsrAssetDownloaderScript.inspect_model_dir(cfg_model).get("ok", false)):
			_bot_asr_model_edit.text = found_model
			changed = true
	if changed:
		refresh_asr_asset_status()
	if bool(info.get("ready", false)):
		status_feedback.emit("ASR 可执行文件与语音模型检测通过", false)
	else:
		status_feedback.emit("本地 ASR 资源尚未就绪，请下载或检查路径", true)


func _on_asr_open_dir_pressed() -> void:
	var install_root := AsrAssetDownloaderScript.default_install_root()
	DirAccess.make_dir_recursive_absolute(install_root)
	OS.shell_open(install_root)


func _on_asr_downloader_state_changed(st: Dictionary) -> void:
	_update_asr_buttons_busy_state()
	var busy := bool(st.get("busy", false))
	var phase := str(st.get("phase", "idle"))
	var msg := str(st.get("message", ""))
	if _asr_progress_bar != null:
		_asr_progress_bar.visible = busy or phase == "done"
		var dl := int(st.get("downloaded_bytes", 0))
		var total := int(st.get("total_bytes", 0))
		if phase == "done":
			_asr_progress_bar.value = 100.0
		else:
			_asr_progress_bar.value = float(st.get("overall_progress", 0.0)) * 100.0
			if total > 0 and phase == "downloading":
				msg += " (%.1f / %.1f MB)" % [float(dl) / 1048576.0, float(total) / 1048576.0]
			elif dl > 0 and phase == "downloading":
				msg += " (已下载 %.1f MB)" % (float(dl) / 1048576.0)
	if _asr_progress_lbl != null and not msg.is_empty():
		_asr_progress_lbl.text = msg
		if phase == "error":
			_asr_progress_lbl.add_theme_color_override("font_color", Color(0.95, 0.35, 0.35))
		elif phase == "done":
			_asr_progress_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
		else:
			_asr_progress_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)


func _on_asr_download_finished(ok: bool, _kind: String, message: String, result: Dictionary) -> void:
	_update_asr_buttons_busy_state()
	if ok:
		if _bot_asr_bin_edit != null and not str(result.get("bin_path", "")).is_empty():
			_bot_asr_bin_edit.text = str(result.get("bin_path", ""))
		if _bot_asr_model_edit != null and not str(result.get("model_dir", "")).is_empty():
			_bot_asr_model_edit.text = str(result.get("model_dir", ""))
		refresh_asr_asset_status()
		var client := get_node_or_null("/root/BridgeClient")
		if client != null and client.has_method("is_sidecar_running") and client.is_sidecar_running():
			var r: Dictionary = await client.save_bot_config(_collect_bot_patch())
			if bool(r.get("ok", false)):
				apply_bot_status(r.get("data", {}), false)
		status_feedback.emit(message, false)
	else:
		refresh_asr_asset_status()
		var is_cancelled := bool(result.get("cancelled", false))
		status_feedback.emit(message, not is_cancelled)


# --- 7b. Cache Management Section ---

func _build_cache_section(parent: VBoxContainer) -> void:
	var sec := _new_section(parent, "cache", "缓存管理")

	var desc := Label.new()
	desc.text = "管理从房间下载的 3D 世界（GLB）、VRM 角色与临时照片缓存。清理缓存不会删除角色配置、内置自带 VRM 模型、ASR 语音资源或你外部导入的 VRM 源文件。"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	sec.add_child(desc)

	# Overview card
	var overview_card := PanelContainer.new()
	UiTheme.style_panel(overview_card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 12, 10)
	sec.add_child(overview_card)
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 8)
	overview_card.add_child(ov)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	ov.add_child(top_row)

	var sum_col := VBoxContainer.new()
	sum_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sum_col.add_theme_constant_override("separation", 2)
	top_row.add_child(sum_col)

	var sum_hint := Label.new()
	sum_hint.text = "当前总缓存占用"
	sum_hint.add_theme_font_size_override("font_size", 11)
	sum_hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	sum_col.add_child(sum_hint)

	_cache_total_lbl = Label.new()
	_cache_total_lbl.text = "统计中..."
	_cache_total_lbl.add_theme_font_size_override("font_size", 16)
	sum_col.add_child(_cache_total_lbl)

	var refresh_btn := Button.new()
	refresh_btn.text = "刷新统计"
	refresh_btn.pressed.connect(refresh_cache_stats)
	top_row.add_child(refresh_btn)

	var open_dir_btn := Button.new()
	open_dir_btn.text = "打开缓存目录"
	open_dir_btn.pressed.connect(_on_open_cache_dir_pressed)
	top_row.add_child(open_dir_btn)

	_cache_clear_all_btn = Button.new()
	_cache_clear_all_btn.text = "清空全部缓存"
	UiTheme.style_danger_button(_cache_clear_all_btn)
	_cache_clear_all_btn.pressed.connect(func() -> void: _on_clear_cache_category("all", "全部缓存"))
	top_row.add_child(_cache_clear_all_btn)

	_cache_bar = ProgressBar.new()
	_cache_bar.min_value = 0.0
	_cache_bar.max_value = 100.0
	_cache_bar.value = 0.0
	_cache_bar.custom_minimum_size = Vector2(0, 12)
	_cache_bar.show_percentage = false
	ov.add_child(_cache_bar)

	_cache_feedback_lbl = Label.new()
	_cache_feedback_lbl.text = ""
	_cache_feedback_lbl.add_theme_font_size_override("font_size", 11)
	_cache_feedback_lbl.add_theme_color_override("font_color", UiTheme.COL_STATUS_ONLINE)
	ov.add_child(_cache_feedback_lbl)

	# Breakdown card
	var detail_card := PanelContainer.new()
	UiTheme.style_panel(detail_card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 12, 10)
	sec.add_child(detail_card)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	detail_card.add_child(dv)

	var dtitle := Label.new()
	dtitle.text = "分类占用明细"
	dtitle.add_theme_font_size_override("font_size", 14)
	dv.add_child(dtitle)

	var w_pair := _add_cache_category_row(dv, "3D 世界缓存（USD / GLB）", func() -> void: _on_clear_cache_category("worlds", "3D 世界缓存"))
	_cache_world_lbl = w_pair["label"]
	_cache_clear_world_btn = w_pair["button"]

	dv.add_child(HSeparator.new())
	var a_pair := _add_cache_category_row(dv, "VRM 角色下载缓存", func() -> void: _on_clear_cache_category("avatars", "VRM 角色缓存"))
	_cache_avatar_lbl = a_pair["label"]
	_cache_clear_avatar_btn = a_pair["button"]

	dv.add_child(HSeparator.new())
	var o_pair := _add_cache_category_row(dv, "照片与临时缓存", func() -> void: _on_clear_cache_category("other", "照片与临时缓存"))
	_cache_other_lbl = o_pair["label"]
	_cache_clear_other_btn = o_pair["button"]

	# Limit card
	var limit_card := PanelContainer.new()
	UiTheme.style_panel(limit_card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 8, 12, 10)
	sec.add_child(limit_card)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	limit_card.add_child(lv)

	var ltitle := Label.new()
	ltitle.text = "缓存上限设置（默认 1 GB）"
	ltitle.add_theme_font_size_override("font_size", 14)
	lv.add_child(ltitle)

	var ldesc := Label.new()
	ldesc.text = "当缓存总大小超出上限时，客户端会按最近修改时间自动淘汰最旧的世界与角色缓存文件。"
	ldesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ldesc.add_theme_font_size_override("font_size", 11)
	ldesc.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	lv.add_child(ldesc)

	var preset_row := HFlowContainer.new()
	preset_row.add_theme_constant_override("h_separation", 8)
	preset_row.add_theme_constant_override("v_separation", 6)
	lv.add_child(preset_row)

	_cache_preset_btns.clear()
	for preset_mb in CacheManager.LIMIT_PRESETS_MB:
		var pbtn := Button.new()
		var lbl := CacheManager.format_limit_label(preset_mb)
		if preset_mb == CacheManager.DEFAULT_LIMIT_MB:
			lbl += " (默认)"
		pbtn.text = lbl
		pbtn.pressed.connect(func() -> void: _on_apply_cache_limit_mb(preset_mb))
		preset_row.add_child(pbtn)
		_cache_preset_btns[preset_mb] = pbtn

	var custom_row := HBoxContainer.new()
	custom_row.add_theme_constant_override("separation", 8)
	lv.add_child(custom_row)

	var custom_lbl := Label.new()
	custom_lbl.text = "自定义上限 (MB):"
	custom_lbl.add_theme_font_size_override("font_size", 12)
	custom_row.add_child(custom_lbl)

	_cache_limit_spin = SpinBox.new()
	_cache_limit_spin.min_value = float(CacheManager.MIN_LIMIT_MB)
	_cache_limit_spin.max_value = float(CacheManager.MAX_LIMIT_MB)
	_cache_limit_spin.step = 128.0
	_cache_limit_spin.value = float(CacheManager.load_limit_mb())
	_cache_limit_spin.custom_minimum_size = Vector2(120, 0)
	custom_row.add_child(_cache_limit_spin)

	var apply_btn := Button.new()
	apply_btn.text = "应用上限"
	UiTheme.style_primary_button(apply_btn)
	apply_btn.pressed.connect(func() -> void:
		if _cache_limit_spin != null:
			_on_apply_cache_limit_mb(int(_cache_limit_spin.value))
	)
	custom_row.add_child(apply_btn)


func _add_cache_category_row(parent: VBoxContainer, title_txt: String, on_clear: Callable) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)

	var tlbl := Label.new()
	tlbl.text = title_txt
	tlbl.add_theme_font_size_override("font_size", 13)
	col.add_child(tlbl)

	var slbl := Label.new()
	slbl.text = "统计中..."
	slbl.add_theme_font_size_override("font_size", 11)
	slbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	col.add_child(slbl)

	var btn := Button.new()
	btn.text = "清理"
	btn.pressed.connect(on_clear)
	row.add_child(btn)

	return {"label": slbl, "button": btn}


func refresh_cache_stats() -> void:
	var stats: Dictionary = CacheManager.inspect()
	var total_bytes := int(stats.get("total_bytes", 0))
	var limit_mb := int(stats.get("limit_mb", CacheManager.DEFAULT_LIMIT_MB))
	var world_bytes := int(stats.get("world_bytes", 0))
	var world_count := int(stats.get("world_count", 0))
	var avatar_bytes := int(stats.get("avatar_bytes", 0))
	var avatar_count := int(stats.get("avatar_count", 0))
	var other_bytes := int(stats.get("other_bytes", 0))
	var other_count := int(stats.get("other_count", 0))
	var ratio := float(stats.get("usage_ratio", 0.0))

	if _cache_total_lbl != null:
		_cache_total_lbl.text = "%s / %s" % [CacheManager.format_bytes(total_bytes), CacheManager.format_limit_label(limit_mb)]
	if _cache_bar != null:
		_cache_bar.value = clampf(ratio * 100.0, 0.0, 100.0)
	if _cache_world_lbl != null:
		_cache_world_lbl.text = "%s · %d 个文件" % [CacheManager.format_bytes(world_bytes), world_count]
	if _cache_avatar_lbl != null:
		_cache_avatar_lbl.text = "%s · %d 个文件（不含自带模型与外部源文件）" % [CacheManager.format_bytes(avatar_bytes), avatar_count]
	if _cache_other_lbl != null:
		_cache_other_lbl.text = "%s · %d 个文件" % [CacheManager.format_bytes(other_bytes), other_count]
	if _cache_limit_spin != null:
		_cache_limit_spin.value = float(limit_mb)
	for preset_mb in _cache_preset_btns.keys():
		UiTheme.style_nav_button(_cache_preset_btns[preset_mb], int(preset_mb) == limit_mb)
	if _cache_clear_all_btn != null:
		_cache_clear_all_btn.disabled = total_bytes <= 0
	if _cache_clear_world_btn != null:
		_cache_clear_world_btn.disabled = world_bytes <= 0
	if _cache_clear_avatar_btn != null:
		_cache_clear_avatar_btn.disabled = avatar_bytes <= 0
	if _cache_clear_other_btn != null:
		_cache_clear_other_btn.disabled = other_bytes <= 0


func _on_clear_cache_category(category: String, label: String) -> void:
	var res: Dictionary = CacheManager.clear_category(category)
	if category == "all" or category == "avatars":
		var state := get_node_or_null("/root/AppState")
		if state != null and typeof(state.get("avatar_bytes_cache")) == TYPE_DICTIONARY:
			(state.get("avatar_bytes_cache") as Dictionary).clear()
	var freed := int(res.get("freed_bytes", 0))
	var msg := "已清理%s，释放 %s" % [label, CacheManager.format_bytes(freed)]
	if _cache_feedback_lbl != null:
		_cache_feedback_lbl.text = msg
	status_feedback.emit(msg, false)
	refresh_cache_stats()


func _on_apply_cache_limit_mb(limit_mb: int) -> void:
	var saved_mb := CacheManager.save_limit_mb(limit_mb)
	var evict: Dictionary = CacheManager.enforce_limit(saved_mb * 1024 * 1024)
	var freed := int(evict.get("freed_bytes", 0))
	var msg := "缓存上限已设为 %s" % CacheManager.format_limit_label(saved_mb)
	if freed > 0:
		msg += "，已自动淘汰并释放 %s" % CacheManager.format_bytes(freed)
	if _cache_feedback_lbl != null:
		_cache_feedback_lbl.text = msg
	status_feedback.emit(msg, false)
	refresh_cache_stats()


func _on_open_cache_dir_pressed() -> void:
	var base := CacheManager.resolve_sidecar_cache_base()
	DirAccess.make_dir_recursive_absolute(base)
	OS.shell_open(base)

