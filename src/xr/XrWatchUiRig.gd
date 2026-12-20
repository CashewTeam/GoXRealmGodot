class_name XrWatchUiRig
extends Node3D

## Manages the spatial UI panels in OpenXR mode:
## 1) Left-wrist collapsed Watch Pill (220x72 px, 0.11m x 0.036m)
## 2) Left-wrist expanded Watch Deck (520x700 px, 0.36m x 0.48m) hosting InWorldQuickPanel + XR footer
## 3) Floating Main Menu Panel (1280x800 px, 1.45m x 0.91m) ~1.35m in front of HMD
## 4) Window drag handle and a shared, tilted keyboard for focused text fields

const UiTheme = preload("res://src/ui/UiTheme.gd")
const XrWatchPoseSolverScript = preload("res://src/xr/XrWatchPoseSolver.gd")
const XrSpatialUiPanelScript = preload("res://src/xr/XrSpatialUiPanel.gd")
const QuestKeyboard = preload("res://src/xr/QuestKeyboard.gd")

signal watch_expanded_changed(expanded: bool)
signal open_main_menu_requested(tab_id: String)
signal close_main_menu_requested()
signal locomotion_mode_changed(mode: int)
signal calibrate_height_requested()
signal exit_xr_requested()

const HAND_JOINT_WRIST: int = 1
const MAIN_MENU_DISTANCE_M: float = 1.35
const MAIN_MENU_HEIGHT_OFFSET_M: float = -0.05
const HAND_RAISE_SEC := 0.16
const HAND_HIDE_GRACE_SEC := 0.14

enum AnchorSource {
	NONE,
	HAND_WRIST,
	LEFT_CONTROLLER,
	HEAD_FALLBACK,
}

var force_head_fallback: bool = false
var auto_head_fallback_when_expanded: bool = true
var quest_hand_raise: bool = OS.has_feature("quest")

var _solver_config := XrWatchPoseSolverScript.new()

var _wrist_anchor: Node3D = null
var _wrist_container: Node3D = null
var _pill_panel: XrSpatialUiPanelScript = null
var _deck_panel: XrSpatialUiPanelScript = null
var _main_menu_panel: XrSpatialUiPanelScript = null
var _menu_handle: XrSpatialUiPanelScript
var _keyboard_panel: XrSpatialUiPanelScript
var _keyboard_handle: XrSpatialUiPanelScript
var _keyboard: QuestKeyboard
var _browser_panel: Node = null

var _pill_btn: Button = null
var _deck_root: Control = null
var _quick_panel_slot: Control = null
var _quick_placeholder: PanelContainer = null
var _mounted_quick_panel: Control = null

var _locomotion_btn: Button = null
var _calibrate_btn: Button = null
var _full_menu_btn: Button = null
var _exit_xr_btn: Button = null
var _close_btn: Button = null

var _in_room: bool = false
var _menu_expanded: bool = false
var _main_menu_visible: bool = false
var _main_menu_needs_placement: bool = false
var _locomotion_mode: int = 0 # 0 = Continuous, 1 = Teleport

var _wrist_visible: bool = false
var _raise_time := 0.0
var _hide_grace := 0.0
var _has_initialized_root: bool = false
var _current_root_pos: Vector3 = Vector3.ZERO
var _last_anchor_source: int = AnchorSource.NONE
var _prev_left_menu_pressed: bool = false
var _prev_left_by_pressed: bool = false
var _prev_right_menu_pressed: bool = false
var _prev_right_by_pressed: bool = false
var _last_hmd_pos: Vector3 = Vector3(0.0, 1.6, 0.0)
var _last_hmd_rot: Quaternion = Quaternion.IDENTITY


func _init() -> void:
	_ensure_rig_nodes()


func _ready() -> void:
	_ensure_rig_nodes()
	_sync_panel_visibility()


func _ensure_rig_nodes() -> void:
	if _wrist_anchor != null:
		return

	_wrist_anchor = Node3D.new()
	_wrist_anchor.name = "WristAnchor"
	add_child(_wrist_anchor)

	_wrist_container = Node3D.new()
	_wrist_container.name = "WristContainer"
	_wrist_container.position = _solver_config.container_offset
	_wrist_container.quaternion = XrWatchPoseSolverScript.compute_container_local_rotation(
		_solver_config.container_tilt_x_deg,
		_solver_config.container_yaw_y_deg
	)
	_wrist_anchor.add_child(_wrist_container)

	var quest := OS.has_feature("quest")
	_pill_panel = XrSpatialUiPanelScript.new()
	_pill_panel.name = "WatchPillPanel"
	_pill_panel.configure(Vector2i(220, 72), Vector2(0.11, 0.036), 2.0 if quest else 1.0)
	_pill_panel.visible = false
	_wrist_container.add_child(_pill_panel)
	_build_pill_ui()

	_deck_panel = XrSpatialUiPanelScript.new()
	_deck_panel.name = "WatchDeckPanel"
	_deck_panel.configure(Vector2i(520, 700), Vector2(0.36, 0.48), 1.5 if quest else 1.0)
	_deck_panel.position = Vector3(0.0, 0.21, 0.01)
	_deck_panel.visible = false
	_wrist_container.add_child(_deck_panel)
	_build_deck_ui()

	_main_menu_panel = XrSpatialUiPanelScript.new()
	_main_menu_panel.name = "MainMenuFloatingPanel"
	_main_menu_panel.grip_repositionable = true
	var menu_size := Vector2(1.60, 1.00) if quest else Vector2(1.45, 0.91)
	_main_menu_panel.configure(Vector2i(1280, 800), menu_size, 1.5 if quest else 1.0)
	_main_menu_panel.position = Vector3(0.0, 1.50, -MAIN_MENU_DISTANCE_M)
	_main_menu_panel.quaternion = XrWatchPoseSolverScript.look_at_pos_z(
		_main_menu_panel.position,
		_last_hmd_pos
	)
	_main_menu_panel.visible = false
	add_child(_main_menu_panel)
	_menu_handle = _build_drag_handle(_main_menu_panel, "MainMenuHandle")

	_keyboard_panel = XrSpatialUiPanelScript.new()
	_keyboard_panel.name = "SpatialKeyboard"
	# The keyboard starts lower than the main window's drag limit.
	_keyboard_panel.max_drag_below_head = 1.4
	_keyboard_panel.configure(Vector2i(1080, 400), Vector2(1.08, 0.40), 1.5 if quest else 1.0)
	_keyboard_panel.visible = false
	add_child(_keyboard_panel)
	_keyboard = QuestKeyboard.new()
	_keyboard_panel.mount_control(_keyboard)
	_keyboard_handle = _build_drag_handle(_keyboard_panel, "KeyboardHandle")


func _build_drag_handle(panel: XrSpatialUiPanelScript, handle_name: String) -> XrSpatialUiPanelScript:
	# Make the ray target taller than the visible bar to tolerate hand jitter.
	var handle := XrSpatialUiPanelScript.new()
	handle.name = handle_name
	handle.configure(Vector2i(420, 84), Vector2(0.42, 0.084))
	handle.position = Vector3(0.0, -panel.get_physical_size().y * 0.5 - 0.056, 0.006)
	handle.drag_target = panel
	panel.add_child(handle)
	var area := CenterContainer.new()
	var bar := Panel.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size = Vector2(344, 16)
	var style := UiTheme.make_flat_box(Color.WHITE, Color(0, 0, 0, 0.32), 12, 0, 0, 2)
	style.shadow_color = Color(0, 0, 0, 0.5)
	style.shadow_size = 6
	bar.add_theme_stylebox_override("panel", style)
	area.add_child(bar)
	area.mouse_entered.connect(func() -> void: bar.custom_minimum_size = Vector2(384, 24))
	area.mouse_exited.connect(func() -> void: bar.custom_minimum_size = Vector2(344, 16))
	handle.mount_control(area)
	return handle


func _build_pill_ui() -> void:
	var root_ctrl := Control.new()
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.theme = UiTheme.build_dark_theme()

	_pill_btn = Button.new()
	_pill_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pill_btn.text = "● 菜单 · Watch"
	_pill_btn.add_theme_font_size_override("font_size", 18)
	var norm := UiTheme.make_flat_box(
		UiTheme.COL_WATCH_PANEL,
		Color(UiTheme.COL_WATCH_CYAN.r, UiTheme.COL_WATCH_CYAN.g, UiTheme.COL_WATCH_CYAN.b, 0.55),
		24, 14, 8, 2
	)
	var hov := UiTheme.make_flat_box(
		UiTheme.COL_WATCH_BAR,
		Color(UiTheme.COL_WATCH_CYAN.r, UiTheme.COL_WATCH_CYAN.g, UiTheme.COL_WATCH_CYAN.b, 0.90),
		24, 14, 8, 2
	)
	_pill_btn.add_theme_stylebox_override("normal", norm)
	_pill_btn.add_theme_stylebox_override("hover", hov)
	_pill_btn.add_theme_stylebox_override("pressed", hov)
	_pill_btn.add_theme_stylebox_override("hover_pressed", hov)
	_pill_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_pill_btn.add_theme_color_override("font_color", UiTheme.COL_TEXT)
	_pill_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_pill_btn.pressed.connect(func() -> void: set_menu_expanded(true))
	root_ctrl.add_child(_pill_btn)

	_pill_panel.mount_control(root_ctrl)
	_update_pill_label()


func _build_deck_ui() -> void:
	_deck_root = Control.new()
	_deck_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_deck_root.theme = UiTheme.build_dark_theme()

	var outer := PanelContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.style_panel(outer, UiTheme.COL_WATCH_PANEL, Color(1.0, 1.0, 1.0, 0.16), 18, 10, 10)
	_deck_root.add_child(outer)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	outer.add_child(vbox)

	_quick_panel_slot = Control.new()
	_quick_panel_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quick_panel_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_quick_panel_slot.clip_contents = true
	vbox.add_child(_quick_panel_slot)

	_quick_placeholder = PanelContainer.new()
	_quick_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.style_watch_section(_quick_placeholder)
	var ph_box := VBoxContainer.new()
	ph_box.alignment = BoxContainer.ALIGNMENT_CENTER
	ph_box.add_theme_constant_override("separation", 8)
	_quick_placeholder.add_child(ph_box)
	var ph_title := Label.new()
	ph_title.text = "XR 腕上控制台"
	ph_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ph_title.add_theme_font_size_override("font_size", 18)
	ph_title.add_theme_color_override("font_color", UiTheme.COL_WATCH_CYAN)
	ph_box.add_child(ph_title)
	var ph_hint := Label.new()
	ph_hint.text = "加入房间后将在此显示快捷面板。\n点击下方「主菜单」浏览世界与设置。"
	ph_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ph_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ph_hint.add_theme_font_size_override("font_size", 13)
	ph_hint.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	ph_box.add_child(ph_hint)
	_quick_panel_slot.add_child(_quick_placeholder)

	# Compact XR Footer Bar
	var footer := PanelContainer.new()
	UiTheme.style_panel(footer, UiTheme.COL_WATCH_BAR, Color(1.0, 1.0, 1.0, 0.14), 12, 8, 8)
	vbox.add_child(footer)

	var fh := HBoxContainer.new()
	fh.add_theme_constant_override("separation", 6)
	footer.add_child(fh)

	_locomotion_btn = Button.new()
	_locomotion_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_locomotion_btn.add_theme_font_size_override("font_size", 12)
	_locomotion_btn.pressed.connect(_on_locomotion_btn_pressed)
	fh.add_child(_locomotion_btn)

	_calibrate_btn = Button.new()
	_calibrate_btn.text = "校准身高"
	_calibrate_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_calibrate_btn.add_theme_font_size_override("font_size", 12)
	UiTheme.style_watch_chip(_calibrate_btn, Color.WHITE, false)
	_calibrate_btn.pressed.connect(func() -> void: calibrate_height_requested.emit())
	fh.add_child(_calibrate_btn)

	_full_menu_btn = Button.new()
	_full_menu_btn.text = "主菜单"
	_full_menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_full_menu_btn.add_theme_font_size_override("font_size", 12)
	UiTheme.style_watch_chip(_full_menu_btn, UiTheme.COL_WATCH_CYAN, false)
	_full_menu_btn.pressed.connect(_on_full_menu_btn_pressed)
	fh.add_child(_full_menu_btn)

	_exit_xr_btn = Button.new()
	_exit_xr_btn.text = "退出应用" if OS.has_feature("quest") else "退出XR"
	_exit_xr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_exit_xr_btn.add_theme_font_size_override("font_size", 12)
	UiTheme.style_watch_chip(_exit_xr_btn, UiTheme.COL_WATCH_RED, false)
	_exit_xr_btn.pressed.connect(func() -> void: exit_xr_requested.emit())
	fh.add_child(_exit_xr_btn)

	_close_btn = Button.new()
	_close_btn.text = "收起"
	_close_btn.add_theme_font_size_override("font_size", 12)
	UiTheme.style_watch_chip(_close_btn, UiTheme.COL_WATCH_AMBER, false)
	_close_btn.pressed.connect(func() -> void: set_menu_expanded(false))
	fh.add_child(_close_btn)

	_update_locomotion_button()
	_deck_panel.mount_control(_deck_root)


func _on_locomotion_btn_pressed() -> void:
	var next_mode := 1 if _locomotion_mode == 0 else 0
	set_locomotion_mode(next_mode)
	locomotion_mode_changed.emit(next_mode)


func _on_full_menu_btn_pressed() -> void:
	set_main_menu_visible(true)
	open_main_menu_requested.emit("worlds")


func _update_pill_label() -> void:
	if _pill_btn == null:
		return
	_pill_btn.text = "● 房内菜单" if _in_room else "● 大厅菜单"


func _update_locomotion_button() -> void:
	if _locomotion_btn == null:
		return
	var is_teleport := (_locomotion_mode == 1)
	_locomotion_btn.text = "瞬移" if is_teleport else "连续"
	UiTheme.style_watch_chip(
		_locomotion_btn,
		UiTheme.COL_WATCH_GREEN if not is_teleport else UiTheme.COL_WATCH_AMBER,
		true
	)


func mount_quick_panel(panel: Control) -> void:
	_ensure_rig_nodes()
	if panel == null:
		return
	if _mounted_quick_panel != null and _mounted_quick_panel != panel:
		unmount_quick_panel()
	var old_parent := panel.get_parent()
	if old_parent != null and old_parent != _quick_panel_slot:
		old_parent.remove_child(panel)
	if panel.get_parent() != _quick_panel_slot:
		_quick_panel_slot.add_child(panel)
	_mounted_quick_panel = panel
	_disable_system_keyboard(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.visible = true
	if _quick_placeholder != null:
		_quick_placeholder.visible = false


func unmount_quick_panel() -> Control:
	var prev := _mounted_quick_panel
	_mounted_quick_panel = null
	if prev != null and is_instance_valid(prev) and prev.get_parent() == _quick_panel_slot:
		_quick_panel_slot.remove_child(prev)
	if _quick_placeholder != null:
		_quick_placeholder.visible = true
	return prev


func mount_main_menu(menu: Control) -> void:
	_ensure_rig_nodes()
	if menu != null and menu.theme == null:
		menu.theme = UiTheme.build_dark_theme()
	_main_menu_panel.mount_control(menu)
	_disable_system_keyboard(menu)


func _disable_system_keyboard(form: Control) -> void:
	if OS.has_feature("quest") and form != null:
		for field: LineEdit in form.find_children("*", "LineEdit", true, false):
			field.virtual_keyboard_enabled = false


func unmount_main_menu() -> Control:
	_ensure_rig_nodes()
	return _main_menu_panel.unmount_control()


func set_in_room(in_room: bool) -> void:
	if _in_room != in_room:
		_raise_time = 0.0
		_hide_grace = 0.0
	_in_room = in_room
	_update_pill_label()


func set_main_menu_visible(vis: bool) -> void:
	_ensure_rig_nodes()
	var changed := (_main_menu_visible != vis)
	_main_menu_visible = vis
	if vis and changed:
		_main_menu_needs_placement = true
		recenter_main_menu(_last_hmd_pos, _last_hmd_rot)
	_sync_panel_visibility()


func is_main_menu_visible() -> bool:
	return _main_menu_visible


func set_menu_expanded(expanded: bool) -> void:
	_ensure_rig_nodes()
	if _menu_expanded == expanded:
		_sync_panel_visibility()
		return
	_menu_expanded = expanded
	if expanded:
		_wrist_visible = true
	elif quest_hand_raise and _in_room and _last_anchor_source == AnchorSource.HAND_WRIST:
		# Recheck the hand pose before showing the pill again after closing the deck.
		_wrist_visible = false
		_raise_time = 0.0
		_hide_grace = 0.0
	_sync_panel_visibility()
	watch_expanded_changed.emit(_menu_expanded)


func is_menu_expanded() -> bool:
	return _menu_expanded


func set_locomotion_mode(mode: int) -> void:
	_locomotion_mode = mode
	_update_locomotion_button()


func get_locomotion_mode() -> int:
	return _locomotion_mode


func is_ui_blocking_locomotion() -> bool:
	return _menu_expanded or _main_menu_visible or (_keyboard_panel != null and _keyboard_panel.visible)


func set_browser_panel(panel: Node) -> void:
	_browser_panel = panel


func get_browser_panel() -> Node:
	return _browser_panel


func enable_openxr_layers(origin: XROrigin3D) -> void:
	_ensure_rig_nodes()
	if origin == null:
		return
	_main_menu_panel.enable_openxr_layer(origin, -3)
	_deck_panel.enable_openxr_layer(origin, -2)
	_keyboard_panel.enable_openxr_layer(origin, -1)
	if _browser_panel != null and is_instance_valid(_browser_panel) and _browser_panel.has_method("enable_openxr_layers"):
		_browser_panel.enable_openxr_layers(origin, -4)


func get_pill_panel() -> XrSpatialUiPanelScript:
	_ensure_rig_nodes()
	return _pill_panel


func get_deck_panel() -> XrSpatialUiPanelScript:
	_ensure_rig_nodes()
	return _deck_panel


func get_main_menu_panel() -> XrSpatialUiPanelScript:
	_ensure_rig_nodes()
	return _main_menu_panel


func get_keyboard_panel() -> XrSpatialUiPanelScript:
	return _keyboard_panel


func _focused_field(panel: XrSpatialUiPanelScript) -> LineEdit:
	if not panel.visible or not panel.is_visible_in_tree():
		return null
	var viewport := panel.get_sub_viewport()
	# Embedded dialogs (including server passwords) own their own GUI focus.
	for window in viewport.get_embedded_subwindows():
		if window.visible and window.has_focus():
			return window.gui_get_focus_owner() as LineEdit
	return viewport.gui_get_focus_owner() as LineEdit


func _sync_keyboard() -> void:
	var host_panel: XrSpatialUiPanelScript = null
	var field := _focused_field(_main_menu_panel)
	if field != null:
		host_panel = _main_menu_panel
	if field == null and _browser_panel != null and is_instance_valid(_browser_panel) and _browser_panel.has_method("get_chrome_panel"):
		var b_chrome: XrSpatialUiPanelScript = _browser_panel.get_chrome_panel()
		if b_chrome != null:
			field = _focused_field(b_chrome)
			# The cinema screen is across the room. Use the nearby typing position.
			if field != null and not (_browser_panel.has_method("is_cinema_docked") and _browser_panel.is_cinema_docked()):
				host_panel = b_chrome
	if field == null:
		field = _focused_field(_deck_panel)
	if field == null or not field.editable or not field.is_visible_in_tree():
		_keyboard.target = null
		_keyboard_panel.visible = false
		return

	if host_panel != null and not _keyboard_panel.manually_positioned:
		var offset := Vector3(0, -host_panel.get_physical_size().y * 0.5 - 0.29, 0.16)
		if _keyboard_panel.is_inside_tree() and host_panel.is_inside_tree():
			_keyboard_panel.global_transform = host_panel.global_transform.translated_local(offset)
		else:
			_keyboard_panel.transform = host_panel.transform.translated_local(offset)
		_keyboard_panel.rotate_object_local(Vector3.RIGHT, deg_to_rad(-32.0))
	elif host_panel == null and _keyboard.target != field:
		# Keep the keyboard still after placing it in front of the user.
		_keyboard_panel.manually_positioned = false
		var yaw := Basis(Vector3.UP, _last_hmd_rot.get_euler().y)
		_keyboard_panel.global_position = _last_hmd_pos + yaw * Vector3(0, -0.42, -0.94)
		_keyboard_panel.global_basis = yaw * Basis(Vector3.RIGHT, deg_to_rad(-24.0))
	_keyboard.target = field
	_keyboard_panel.visible = true


func get_interactive_panels() -> Array[XrSpatialUiPanelScript]:
	_ensure_rig_nodes()
	var out: Array[XrSpatialUiPanelScript] = []
	for p: XrSpatialUiPanelScript in [_pill_panel, _deck_panel, _main_menu_panel, _menu_handle, _keyboard_panel, _keyboard_handle]:
		if p.visible and (p.drag_target == null or p.drag_target.visible):
			out.append(p)
	if _browser_panel != null and is_instance_valid(_browser_panel) and _browser_panel.has_method("get_interactive_panels"):
		for bp: Variant in _browser_panel.get_interactive_panels():
			if bp is XrSpatialUiPanelScript:
				out.append(bp as XrSpatialUiPanelScript)
	return out


func recenter_main_menu(hmd_pos: Vector3, hmd_rot: Quaternion) -> void:
	_ensure_rig_nodes()
	_keyboard_panel.manually_positioned = false
	var fwd := hmd_rot.normalized() * Vector3(0.0, 0.0, -1.0)
	var flat_fwd := Vector3(fwd.x, 0.0, fwd.z)
	if flat_fwd.length_squared() < 1e-6:
		flat_fwd = Vector3(0.0, 0.0, -1.0)
	else:
		flat_fwd = flat_fwd.normalized()
	var menu_pos := Vector3(hmd_pos.x, hmd_pos.y + MAIN_MENU_HEIGHT_OFFSET_M, hmd_pos.z) + flat_fwd * MAIN_MENU_DISTANCE_M
	var menu_rot := XrWatchPoseSolverScript.look_at_pos_z(menu_pos, hmd_pos)
	if _main_menu_panel.is_inside_tree():
		_main_menu_panel.global_position = menu_pos
		_main_menu_panel.global_basis = Basis(menu_rot)
	else:
		_main_menu_panel.position = menu_pos
		_main_menu_panel.quaternion = menu_rot


func update_from_tracking(frame: Dictionary, dt: float) -> void:
	_ensure_rig_nodes()

	var hmd_tracked := bool(frame.get("hmd_tracked", false))
	var hmd_pos: Vector3 = frame.get("hmd_pos", _last_hmd_pos)
	var hmd_rot: Quaternion = frame.get("hmd_rot", _last_hmd_rot)
	if hmd_tracked:
		_last_hmd_pos = hmd_pos
		_last_hmd_rot = hmd_rot

	var left_ctrl: Dictionary = frame.get("left_controller", {})
	var left_ctrl_tracked := bool(left_ctrl.get("tracked", false))
	if left_ctrl_tracked:
		var menu_pressed := bool(left_ctrl.get("menu_pressed", false))
		var by_pressed := bool(left_ctrl.get("by_pressed", false))
		var menu_edge := menu_pressed and not _prev_left_menu_pressed
		var y_edge := by_pressed and not _prev_left_by_pressed
		_prev_left_menu_pressed = menu_pressed
		_prev_left_by_pressed = by_pressed
		if y_edge:
			if _in_room:
				if _main_menu_visible:
					set_main_menu_visible(false)
					close_main_menu_requested.emit()
				else:
					set_menu_expanded(false)
					set_main_menu_visible(true)
					open_main_menu_requested.emit("worlds")
			elif _main_menu_visible:
				recenter_main_menu(hmd_pos, hmd_rot)
		elif menu_edge:
			set_menu_expanded(not _menu_expanded)
	else:
		_prev_left_menu_pressed = false
		_prev_left_by_pressed = false

	var right_ctrl: Dictionary = frame.get("right_controller", {})
	if bool(right_ctrl.get("tracked", false)):
		var r_menu := bool(right_ctrl.get("menu_pressed", false))
		var r_by := bool(right_ctrl.get("by_pressed", false))
		var r_menu_edge := r_menu and not _prev_right_menu_pressed
		var r_by_edge := r_by and not _prev_right_by_pressed
		_prev_right_menu_pressed = r_menu
		_prev_right_by_pressed = r_by
		if _in_room:
			# Reserve right B button strictly for in-room Jump; only Menu button toggles/closes UI here.
			if r_menu_edge:
				if _main_menu_visible:
					set_main_menu_visible(false)
					close_main_menu_requested.emit()
				elif _menu_expanded:
					set_menu_expanded(false)
				else:
					set_main_menu_visible(true)
					open_main_menu_requested.emit("worlds")
		elif (r_menu_edge or r_by_edge) and _main_menu_visible:
			recenter_main_menu(hmd_pos, hmd_rot)
	else:
		_prev_right_menu_pressed = false
		_prev_right_by_pressed = false

	if _main_menu_visible and _main_menu_needs_placement and hmd_tracked:
		recenter_main_menu(hmd_pos, hmd_rot)
		_main_menu_needs_placement = false

	var left_hand: Dictionary = frame.get("left_hand", {})
	var wrist_pose := _extract_valid_wrist_pose(left_hand)
	var quest_watch := quest_hand_raise and _in_room and not force_head_fallback
	if quest_watch and wrist_pose.is_empty():
		# The EXT profile can have a hand pose before the skeleton is available.
		if left_hand.get("tracked", false) and left_hand.get("ext_aim_valid", false):
			wrist_pose = {"position": left_hand["aim_origin"], "rotation": Quaternion.IDENTITY}
		elif left_ctrl_tracked and left_ctrl.get("hand_interaction", false):
			wrist_pose = {"position": left_ctrl["grip_pos"], "rotation": Quaternion.IDENTITY}

	var using_controller := left_ctrl_tracked and wrist_pose.is_empty()
	if not quest_watch or _main_menu_visible or _menu_expanded or using_controller:
		_raise_time = 0.0
		_hide_grace = 0.0
	elif wrist_pose.is_empty():
		_raise_time = 0.0
		_hide_grace = maxf(0.0, _hide_grace - dt)
		if _hide_grace > 0.0:
			return

	var next_pos := _current_root_pos
	var next_rot := Quaternion.IDENTITY
	var next_vis := false
	var next_source := AnchorSource.NONE

	if not force_head_fallback and not wrist_pose.is_empty():
		var wrist_pos: Vector3 = wrist_pose["position"]
		var wrist_rot: Quaternion = wrist_pose["rotation"]
		if not _has_initialized_root or _last_anchor_source != AnchorSource.HAND_WRIST:
			_current_root_pos = wrist_pos
			_has_initialized_root = true
		var res := XrWatchPoseSolverScript.step(
			_current_root_pos,
			wrist_pos,
			wrist_rot,
			hmd_pos,
			hmd_rot,
			dt,
			_menu_expanded,
			_solver_config
		)
		next_pos = res["root_position"]
		next_rot = res["root_rotation"]
		next_vis = bool(res["visible"])
		if quest_watch and not _menu_expanded:
			next_vis = not _main_menu_visible and _update_hand_raise(wrist_pose, hmd_pos, hmd_rot, dt)
			if next_vis and not _wrist_visible:
				# Start at the raised wrist, without smoothing up from the user's side.
				next_pos = wrist_pos
				next_rot = XrWatchPoseSolverScript.look_at_neg_z(next_pos, hmd_pos)
		next_source = AnchorSource.HAND_WRIST
	elif not force_head_fallback and left_ctrl_tracked:
		var grip_pos: Vector3 = left_ctrl.get("grip_pos", Vector3.ZERO)
		var grip_rot: Quaternion = left_ctrl.get("grip_rot", Quaternion.IDENTITY)
		var converted := XrWatchPoseSolverScript.left_controller_grip_to_wrist_pose(grip_pos, grip_rot)
		var wrist_pos: Vector3 = converted["position"]
		var wrist_rot: Quaternion = converted["rotation"]
		if not _has_initialized_root or _last_anchor_source != AnchorSource.LEFT_CONTROLLER:
			_current_root_pos = wrist_pos
			_has_initialized_root = true
		var res := XrWatchPoseSolverScript.step(
			_current_root_pos,
			wrist_pos,
			wrist_rot,
			hmd_pos,
			hmd_rot,
			dt,
			_menu_expanded,
			_solver_config
		)
		next_pos = res["root_position"]
		next_rot = res["root_rotation"]
		next_vis = bool(res["visible"])
		next_source = AnchorSource.LEFT_CONTROLLER
	elif force_head_fallback or (auto_head_fallback_when_expanded and _menu_expanded):
		var fb := XrWatchPoseSolverScript.compute_head_fallback_transform(
			hmd_pos,
			hmd_rot,
			_solver_config.head_fallback_offset
		)
		next_pos = fb["position"]
		next_rot = fb["rotation"]
		_has_initialized_root = true
		next_vis = true
		next_source = AnchorSource.HEAD_FALLBACK
	else:
		_last_anchor_source = AnchorSource.NONE
		_wrist_visible = false
		_sync_panel_visibility()
		return

	_current_root_pos = next_pos
	_last_anchor_source = next_source
	_wrist_visible = next_vis

	if _wrist_anchor.is_inside_tree():
		_wrist_anchor.global_position = next_pos
		_wrist_anchor.global_basis = Basis(next_rot)
	else:
		_wrist_anchor.position = next_pos
		_wrist_anchor.quaternion = next_rot

	_sync_panel_visibility()


func _update_hand_raise(wrist_pose: Dictionary, hmd_pos: Vector3, hmd_rot: Quaternion, dt: float) -> bool:
	var wrist_pos: Vector3 = wrist_pose["position"]
	var offset := wrist_pos - hmd_pos
	var view_pos := hmd_rot.inverse() * offset
	var alignment := view_pos.normalized().dot(Vector3.FORWARD)
	var raised := (
		offset.y >= -0.31 and offset.y <= 0.15
		and view_pos.z < -0.20 and view_pos.x < 0.14
		and view_pos.length() <= 0.60
		and alignment >= cos(deg_to_rad(42.0))
	)
	# A watch check points the left hand across the body. Use the knuckle
	# instead of the fingertip so curling the fingers doesn't move this axis.
	var joints: Dictionary = wrist_pose.get("joints", {})
	var knuckle: Variant = joints.get(
		XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL,
		joints.get(XRHandTracker.HAND_JOINT_PALM)
	)
	if knuckle is Transform3D:
		var hand_direction := wrist_pos.direction_to((knuckle as Transform3D).origin)
		var across := hand_direction.dot(hmd_rot * Vector3.RIGHT)
		raised = raised and across >= (0.40 if _hide_grace > 0.0 else 0.55)
	else:
		# EXT aim alone has no reliable wrist axis. Require a close, centered pose.
		raised = raised and offset.y >= -0.23 and view_pos.length() <= 0.48
		raised = raised and alignment >= cos(deg_to_rad(30.0))

	if raised:
		_raise_time += dt
		if _hide_grace > 0.0 or _raise_time >= HAND_RAISE_SEC:
			_hide_grace = HAND_HIDE_GRACE_SEC
	else:
		_raise_time = 0.0
		_hide_grace = maxf(0.0, _hide_grace - dt)
	return _hide_grace > 0.0


func _sync_panel_visibility() -> void:
	if _pill_panel != null:
		var show_pill := _wrist_visible and not _menu_expanded
		if OS.is_debug_build() and quest_hand_raise and _in_room and show_pill != _pill_panel.visible:
			print("[Quest] Wrist menu visible" if show_pill else "[Quest] Wrist menu hidden")
		_pill_panel.visible = show_pill
	if _deck_panel != null:
		_deck_panel.visible = _wrist_visible and _menu_expanded
	if _main_menu_panel != null:
		_main_menu_panel.visible = _main_menu_visible
	_sync_keyboard()


func _extract_valid_wrist_pose(left_hand: Dictionary) -> Dictionary:
	if not bool(left_hand.get("tracked", false)):
		return {}
	var joints: Dictionary = left_hand.get("joints_world", {})
	if not joints.has(HAND_JOINT_WRIST):
		return {}
	var wrist_val: Variant = joints[HAND_JOINT_WRIST]
	if not (wrist_val is Transform3D):
		return {}
	var tf := wrist_val as Transform3D
	if not tf.origin.is_finite():
		return {}
	var rot := tf.basis.get_rotation_quaternion()
	if not rot.is_finite() or rot.length_squared() < 1e-8:
		return {}
	return {
		"position": tf.origin,
		"rotation": rot.normalized(),
		"joints": joints,
	}
