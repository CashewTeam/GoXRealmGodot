extends PanelContainer

const UiTheme = preload("res://src/ui/UiTheme.gd")
const Cache = preload("res://src/ui/CacheManager.gd")
const STAGES := {
	"avatar": "上传 VRM",
	"asset": "上传主模型",
	"glb": "上传配套 GLB",
	"cover": "上传封面图",
}

var _title := Label.new()
var _summary := Label.new()
var _bar := ProgressBar.new()
var _cancel := Button.new()
var _server_id := ""
var _stage := ""


func _init() -> void:
	hide()
	UiTheme.style_panel(self, Color(0.10, 0.24, 0.32, 0.85), UiTheme.COL_ACCENT, 8, 10, 7)
	var row := HBoxContainer.new()
	add_child(row)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(details)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.add_theme_color_override("font_color", Color("#9bf3ff"))
	_title.add_theme_font_size_override("font_size", 13)
	details.add_child(_title)
	_summary.add_theme_font_size_override("font_size", 13)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(_summary)
	_bar.show_percentage = false
	_bar.custom_minimum_size.y = 8
	details.add_child(_bar)
	_cancel.text = "取消上传"
	_cancel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiTheme.style_danger_button(_cancel)
	_cancel.pressed.connect(_cancel_upload)
	row.add_child(_cancel)


func render(ev: Dictionary) -> void:
	if ev.is_empty():
		hide()
		_cancel.disabled = false
		return
	_stage = str(ev.get("stage", ""))
	_server_id = str(ev.get("serverId", ""))
	var sent := int(ev.get("sentBytes", 0))
	var total := int(ev.get("totalBytes", 0))
	var speed := int(ev.get("bytesPerSecond", 0))
	_title.text = "%s · %s" % [STAGES.get(_stage, "准备上传"), ev.get("fileName", "")]
	_bar.value = 100.0 * sent / maxf(total, 1)
	var rate := "等待确认" if sent >= total else Cache.format_bytes(speed) + "/s"
	_summary.text = "%d%% · %s / %s · %s" % [
		int(_bar.value), Cache.format_bytes(sent), Cache.format_bytes(total), rate
	]
	show()


func _cancel_upload() -> void:
	_cancel.disabled = true
	var client := get_node("/root/BridgeClient")
	var result: Dictionary = await client.cancel_upload(_server_id, _stage)
	if is_inside_tree() and not result.get("ok", false):
		_cancel.disabled = false
		_summary.text = "取消失败 · " + str(result.get("error", ""))
