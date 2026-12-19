class_name BotSettingsModal
extends AcceptDialog

const UiTheme = preload("res://src/ui/UiTheme.gd")
const AsrAssetDownloaderScript = preload("res://src/bot/AsrAssetDownloader.gd")

signal banner_message(msg: String, is_err: bool)

var _status_banner: PanelContainer = null
var _status_title_lbl: Label = null
var _status_sub_lbl: Label = null
var _copy_mcp_btn: Button = null

var _listen_addr_edit: LineEdit = null
var _vmc_mode_opt: OptionButton = null
var _token_edit: LineEdit = null
var _copy_token_btn: Button = null
var _regen_token_btn: Button = null

var _vmc_udp_chk: CheckBox = null
var _vmc_addr_edit: LineEdit = null
var _mute_output_chk: CheckBox = null
var _low_power_chk: CheckBox = null

var _asr_enabled_chk: CheckBox = null
var _asr_status_lbl: Label = null
var _asr_bin_edit: LineEdit = null
var _asr_model_dir_edit: LineEdit = null
var _asr_threshold_spin: SpinBox = null
var _asr_min_speech_spin: SpinBox = null
var _asr_silence_spin: SpinBox = null
var _asr_threads_spin: SpinBox = null
var _asr_ws_url_edit: LineEdit = null

var _err_lbl: Label = null
var _save_btn: Button = null
var _toggle_btn: Button = null

var _latest_status: Dictionary = {}


func _init() -> void:
	title = "AI Bot 自动化与 MCP 配置"
	ok_button_text = "关闭"
	_build_ui()


func _build_ui() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(580, 520)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	scroll.add_child(vbox)

	# Status banner
	_status_banner = PanelContainer.new()
	UiTheme.style_panel(_status_banner, UiTheme.COL_SURFACE, UiTheme.COL_BORDER, 8, 12, 10)
	vbox.add_child(_status_banner)

	var banner_row := HBoxContainer.new()
	banner_row.add_theme_constant_override("separation", 10)
	_status_banner.add_child(banner_row)

	var banner_text := VBoxContainer.new()
	banner_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner_text.add_theme_constant_override("separation", 2)
	banner_row.add_child(banner_text)

	_status_title_lbl = Label.new()
	_status_title_lbl.text = "当前窗口：普通玩家模式"
	_status_title_lbl.add_theme_font_size_override("font_size", 13)
	banner_text.add_child(_status_title_lbl)

	_status_sub_lbl = Label.new()
	_status_sub_lbl.text = "网关待机 · 开启后将以 Headless (0) 类型进房"
	_status_sub_lbl.add_theme_font_size_override("font_size", 11)
	_status_sub_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_status_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_text.add_child(_status_sub_lbl)

	_copy_mcp_btn = Button.new()
	_copy_mcp_btn.text = "复制 MCP 配置"
	_copy_mcp_btn.pressed.connect(_on_copy_mcp_pressed)
	banner_row.add_child(_copy_mcp_btn)

	# Gateway listen address + VMC blend mode
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 10)
	vbox.add_child(row1)

	var addr_col := VBoxContainer.new()
	addr_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(addr_col)
	addr_col.add_child(_mk_lbl("Bot API / MCP 监听地址 (仅回环):"))
	_listen_addr_edit = LineEdit.new()
	_listen_addr_edit.placeholder_text = "127.0.0.1:25600"
	addr_col.add_child(_listen_addr_edit)

	var blend_col := VBoxContainer.new()
	blend_col.custom_minimum_size = Vector2(210, 0)
	row1.add_child(blend_col)
	blend_col.add_child(_mk_lbl("外部 VMC 骨骼混合模式:"))
	_vmc_mode_opt = OptionButton.new()
	_vmc_mode_opt.add_item("upper_body（上半身覆盖，保留脚步移动）", 0)
	_vmc_mode_opt.set_item_metadata(0, "upper_body")
	_vmc_mode_opt.add_item("full（全身 VMC 接管，含 Hips 位移）", 1)
	_vmc_mode_opt.set_item_metadata(1, "full")
	blend_col.add_child(_vmc_mode_opt)

	# Bearer Token
	vbox.add_child(_mk_lbl("Bearer Token 鉴权凭据:"))
	var tok_row := HBoxContainer.new()
	tok_row.add_theme_constant_override("separation", 6)
	vbox.add_child(tok_row)
	_token_edit = LineEdit.new()
	_token_edit.editable = false
	_token_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tok_row.add_child(_token_edit)

	_copy_token_btn = Button.new()
	_copy_token_btn.text = "复制"
	_copy_token_btn.pressed.connect(_on_copy_token_pressed)
	tok_row.add_child(_copy_token_btn)

	_regen_token_btn = Button.new()
	_regen_token_btn.text = "重置"
	_regen_token_btn.pressed.connect(_on_regen_token_pressed)
	tok_row.add_child(_regen_token_btn)

	# External VMC UDP
	var vmc_row := HBoxContainer.new()
	vmc_row.add_theme_constant_override("separation", 10)
	vbox.add_child(vmc_row)
	_vmc_udp_chk = CheckBox.new()
	_vmc_udp_chk.text = "启用外部 VMC UDP 接收"
	vmc_row.add_child(_vmc_udp_chk)
	_vmc_addr_edit = LineEdit.new()
	_vmc_addr_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vmc_addr_edit.placeholder_text = "127.0.0.1:39539"
	vmc_row.add_child(_vmc_addr_edit)

	# Mute output + low power
	var opt_row := HBoxContainer.new()
	opt_row.add_theme_constant_override("separation", 18)
	vbox.add_child(opt_row)
	_mute_output_chk = CheckBox.new()
	_mute_output_chk.text = "静音房内音频输出 (muteOutputAudio)"
	_mute_output_chk.button_pressed = true
	opt_row.add_child(_mute_output_chk)

	_low_power_chk = CheckBox.new()
	_low_power_chk.text = "低功耗挂机渲染 (20FPS / 关阴影)"
	_low_power_chk.button_pressed = true
	opt_row.add_child(_low_power_chk)

	vbox.add_child(HSeparator.new())

	# Streaming ASR Section
	var asr_head := HBoxContainer.new()
	asr_head.add_theme_constant_override("separation", 10)
	vbox.add_child(asr_head)
	_asr_enabled_chk = CheckBox.new()
	_asr_enabled_chk.text = "启用流式 ASR 语音识别 (Sherpa-ONNX / 外部 WS)"
	asr_head.add_child(_asr_enabled_chk)

	_asr_status_lbl = Label.new()
	_asr_status_lbl.text = "未启用"
	_asr_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_asr_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_asr_status_lbl.add_theme_font_size_override("font_size", 11)
	_asr_status_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	asr_head.add_child(_asr_status_lbl)

	var asr_grid := GridContainer.new()
	asr_grid.columns = 2
	asr_grid.add_theme_constant_override("h_separation", 10)
	asr_grid.add_theme_constant_override("v_separation", 6)
	vbox.add_child(asr_grid)

	var bin_box := VBoxContainer.new()
	bin_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	asr_grid.add_child(bin_box)
	bin_box.add_child(_mk_lbl("Sherpa-ONNX 可执行路径:"))
	_asr_bin_edit = LineEdit.new()
	_asr_bin_edit.placeholder_text = AsrAssetDownloaderScript.default_bin_asset_path()
	bin_box.add_child(_asr_bin_edit)

	var mod_box := VBoxContainer.new()
	mod_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	asr_grid.add_child(mod_box)
	mod_box.add_child(_mk_lbl("流式 Zipformer 模型目录:"))
	_asr_model_dir_edit = LineEdit.new()
	_asr_model_dir_edit.placeholder_text = "assets/asr/streaming-zipformer-zh-en"
	mod_box.add_child(_asr_model_dir_edit)

	var vad_grid := GridContainer.new()
	vad_grid.columns = 4
	vad_grid.add_theme_constant_override("h_separation", 8)
	vbox.add_child(vad_grid)

	_asr_threshold_spin = _add_spin_col(vad_grid, "VAD 阈值:", 0.005, 0.5, 0.005, 0.020)
	_asr_min_speech_spin = _add_spin_col(vad_grid, "最短语音 (ms):", 100.0, 2000.0, 50.0, 200.0)
	_asr_silence_spin = _add_spin_col(vad_grid, "静音切分 (ms):", 250.0, 3000.0, 50.0, 1000.0)
	_asr_threads_spin = _add_spin_col(vad_grid, "工作线程数:", 1.0, 16.0, 1.0, 2.0)

	vbox.add_child(_mk_lbl("外部流式 ASR WebSocket 地址 (留空自动托管):"))
	_asr_ws_url_edit = LineEdit.new()
	_asr_ws_url_edit.placeholder_text = "ws://127.0.0.1:6006"
	vbox.add_child(_asr_ws_url_edit)

	_err_lbl = Label.new()
	_err_lbl.visible = false
	_err_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_err_lbl.add_theme_color_override("font_color", Color("#ffb3ae"))
	vbox.add_child(_err_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	_save_btn = Button.new()
	_save_btn.text = "保存 bot_config.json"
	_save_btn.pressed.connect(_on_save_pressed)
	btn_row.add_child(_save_btn)

	_toggle_btn = Button.new()
	_toggle_btn.text = "开启当前窗口 Bot 模式"
	UiTheme.style_primary_button(_toggle_btn)
	_toggle_btn.pressed.connect(_on_toggle_pressed)
	btn_row.add_child(_toggle_btn)


func _mk_lbl(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	return l


func _add_spin_col(parent: GridContainer, label_text: String, min_v: float, max_v: float, step_v: float, def_v: float) -> SpinBox:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(col)
	col.add_child(_mk_lbl(label_text))
	var sp := SpinBox.new()
	sp.min_value = min_v
	sp.max_value = max_v
	sp.step = step_v
	sp.value = def_v
	col.add_child(sp)
	return sp


func open_modal(st: Dictionary) -> void:
	_set_error("")
	apply_bot_status(st, true)
	popup_centered(Vector2i(620, 580))


func apply_bot_status(st: Dictionary, sync_inputs: bool = false) -> void:
	if st.is_empty():
		return
	_latest_status = st.duplicate(true)
	var edition := str(st.get("edition", "sidecar"))
	var active := bool(st.get("active", false))
	var eff_addr := str(st.get("effectiveListenAddr", "127.0.0.1:25600"))
	var mcp_url := str(st.get("mcpUrl", "http://%s/mcp" % eff_addr))
	var cfg: Dictionary = st.get("config", {}) if typeof(st.get("config")) == TYPE_DICTIONARY else {}
	var asr: Dictionary = st.get("asr", {}) if typeof(st.get("asr")) == TYPE_DICTIONARY else {}

	if active:
		UiTheme.style_panel(_status_banner, Color(0.188, 0.820, 0.345, 0.14), Color(0.188, 0.820, 0.345, 0.45), 8, 12, 10)
		_status_title_lbl.text = "当前端：AI Bot 自动化托管 (%s)" % eff_addr
		_status_sub_lbl.text = "握手类型 Headless (0) · MCP 端点 %s" % mcp_url
		_toggle_btn.text = "关闭当前窗口 Bot 模式"
	else:
		UiTheme.style_panel(_status_banner, UiTheme.COL_SURFACE, UiTheme.COL_BORDER, 8, 12, 10)
		_status_title_lbl.text = "当前窗口：普通玩家模式 (Desktop)"
		_status_sub_lbl.text = "开启后独立读取 bot_config.json 并以 Headless (0) 类型进房"
		_toggle_btn.text = "开启当前窗口 Bot 模式"

	_toggle_btn.visible = (edition != "bot" and edition != "desktop")

	if sync_inputs:
		_listen_addr_edit.text = str(cfg.get("listenAddr", "127.0.0.1:25600"))
		_token_edit.text = str(cfg.get("authToken", ""))
		_vmc_udp_chk.button_pressed = bool(cfg.get("vmcUdpEnabled", false))
		_vmc_addr_edit.text = str(cfg.get("vmcUdpAddr", "127.0.0.1:39539"))
		var bmode := str(cfg.get("vmcBlendMode", "upper_body"))
		_vmc_mode_opt.select(1 if bmode == "full" else 0)
		_mute_output_chk.button_pressed = bool(cfg.get("muteOutputAudio", true))
		_low_power_chk.button_pressed = bool(cfg.get("lowPowerRender", true))
		_asr_enabled_chk.button_pressed = bool(cfg.get("asrEnabled", false))
		_asr_bin_edit.text = str(cfg.get("asrBinPath", AsrAssetDownloaderScript.default_bin_asset_path()))
		_asr_model_dir_edit.text = str(cfg.get("asrModelDir", "assets/asr/streaming-zipformer-zh-en"))
		_asr_threshold_spin.value = float(cfg.get("asrVadThreshold", 0.020))
		_asr_min_speech_spin.value = float(cfg.get("asrMinSpeechMs", 200))
		_asr_silence_spin.value = float(cfg.get("asrVadSilenceMs", 1000))
		_asr_threads_spin.value = float(cfg.get("asrNumThreads", 2))
		_asr_ws_url_edit.text = str(cfg.get("asrWsUrl", ""))

	if not bool(asr.get("enabled", false)):
		_asr_status_lbl.text = "未启用"
	elif not str(asr.get("lastError", "")).is_empty():
		_asr_status_lbl.text = "异常: " + str(asr.get("lastError", ""))
	elif bool(asr.get("running", false)):
		_asr_status_lbl.text = "运行中 [流式] (%s · 已转写 %d 条)" % [
			str(asr.get("modelFile", "Zipformer")),
			int(asr.get("totalCount", 0)),
		]
	else:
		_asr_status_lbl.text = "待机中（开启 Bot 后自动拉起）"


func _collect_patch() -> Dictionary:
	var bmode := "full" if _vmc_mode_opt.selected == 1 else "upper_body"
	return {
		"listenAddr": _listen_addr_edit.text.strip_edges() if not _listen_addr_edit.text.strip_edges().is_empty() else "127.0.0.1:25600",
		"vmcUdpEnabled": _vmc_udp_chk.button_pressed,
		"vmcUdpAddr": _vmc_addr_edit.text.strip_edges() if not _vmc_addr_edit.text.strip_edges().is_empty() else "127.0.0.1:39539",
		"vmcBlendMode": bmode,
		"muteOutputAudio": _mute_output_chk.button_pressed,
		"lowPowerRender": _low_power_chk.button_pressed,
		"asrEnabled": _asr_enabled_chk.button_pressed,
		"asrBinPath": _asr_bin_edit.text.strip_edges() if not _asr_bin_edit.text.strip_edges().is_empty() else AsrAssetDownloaderScript.default_bin_asset_path(),
		"asrModelDir": _asr_model_dir_edit.text.strip_edges() if not _asr_model_dir_edit.text.strip_edges().is_empty() else "assets/asr/streaming-zipformer-zh-en",
		"asrVadThreshold": float(_asr_threshold_spin.value),
		"asrMinSpeechMs": int(_asr_min_speech_spin.value),
		"asrVadSilenceMs": int(_asr_silence_spin.value),
		"asrNumThreads": int(_asr_threads_spin.value),
		"asrWsUrl": _asr_ws_url_edit.text.strip_edges(),
	}


func _set_error(msg: String) -> void:
	_err_lbl.text = msg
	_err_lbl.visible = not msg.is_empty()


func _on_save_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	_set_error("")
	var resp: Dictionary = await client.save_bot_config(_collect_patch())
	if not bool(resp.get("ok", false)):
		_set_error("保存失败: " + str(resp.get("error", "")))
		return
	apply_bot_status(resp.get("data", {}), true)
	banner_message.emit("已保存 bot_config.json 配置", false)


func _on_toggle_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	_set_error("")
	var cur_active := bool(_latest_status.get("active", false))
	if not cur_active:
		var save_resp: Dictionary = await client.save_bot_config(_collect_patch())
		if not bool(save_resp.get("ok", false)):
			_set_error("保存配置失败: " + str(save_resp.get("error", "")))
			return
	var tog_resp: Dictionary = await client.toggle_bot_mode(not cur_active)
	if not bool(tog_resp.get("ok", false)):
		_set_error("切换失败: " + str(tog_resp.get("error", "")))
		return
	apply_bot_status(tog_resp.get("data", {}), true)


func _on_regen_token_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	_set_error("")
	var resp: Dictionary = await client.save_bot_config({"regenerateToken": true})
	if not bool(resp.get("ok", false)):
		_set_error("重置 Token 失败: " + str(resp.get("error", "")))
		return
	apply_bot_status(resp.get("data", {}), true)
	banner_message.emit("已重置 Bot Bearer Token", false)


func _on_copy_token_pressed() -> void:
	DisplayServer.clipboard_set(_token_edit.text)
	banner_message.emit("已复制 Bot Token", false)


func _on_copy_mcp_pressed() -> void:
	var eff_addr := str(_latest_status.get("effectiveListenAddr", _listen_addr_edit.text.strip_edges()))
	if eff_addr.is_empty():
		eff_addr = "127.0.0.1:25600"
	var mcp_url := str(_latest_status.get("mcpUrl", "http://%s/mcp" % eff_addr))
	var token := _token_edit.text.strip_edges()
	var snippet := {
		"mcpServers": {
			"vrm-bot": {
				"type": "streamable-http",
				"url": mcp_url,
				"headers": {
					"Authorization": "Bearer " + token,
				},
			},
		},
	}
	DisplayServer.clipboard_set(JSON.stringify(snippet, "  "))
	banner_message.emit("已复制 MCP 配置 JSON 到剪贴板", false)
