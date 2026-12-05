extends Control

const WorldController = preload("res://src/world/WorldController.gd")
const SeatingMath = preload("res://src/world/SeatingMath.gd")

signal input_blocking_changed(blocked: bool)

const EXPRESSION_SLIDER_NAMES: Array[String] = [
	"happy", "angry", "sad", "relaxed", "surprised",
	"aa", "ih", "ou", "ee", "oh", "blink",
]

var world_ctrl: WorldController = null

var _top_label: Label = null
var _menu_btn: Button = null
var _chat_log: RichTextLabel = null
var _chat_input: LineEdit = null
var _crosshair: ColorRect = null

var _tab_panel: PanelContainer = null
var _tab_players_list: ItemList = null

var _esc_panel: PanelContainer = null
var _tabs: TabContainer = null

# Rooms & Seats tab
var _rooms_list: ItemList = null
var _new_room_edit: LineEdit = null
var _new_room_layout_opt: OptionButton = null
var _new_room_radius_spin: SpinBox = null
var _layout_opt: OptionButton = null
var _radius_slider: HSlider = null
var _radius_lbl: Label = null

# World & Players tab
var _sub_world_chk: CheckBox = null
var _xr_wire_chk: CheckBox = null
var _xr_labels_chk: CheckBox = null
var _members_list: ItemList = null
var _members_pids: Array[int] = []

# Avatar & VRMA tab
var _hud_models_list: ItemList = null
var _hud_models_cache: Array = []
var _vrm_fd: FileDialog = null
var _vrma_fd: FileDialog = null
var _expr_sliders: Dictionary = {}
var _vrma_status_lbl: Label = null
var _vrma_play_btn: Button = null
var _vrma_loop_chk: CheckBox = null
var _vrma_speed_slider: HSlider = null
var _vrma_scrub_slider: HSlider = null
var _scrubbing_vrma: bool = false

# Voice & Camera tab
var _mic_toggle_btn: Button = null
var _out_mute_chk: CheckBox = null
var _voice_mode_opt: OptionButton = null
var _vad_slider: HSlider = null
var _gain_slider: HSlider = null
var _loopback_chk: CheckBox = null
var _rms_bar: ProgressBar = null
var _cam_toggle_btn: Button = null

var _local_coords: Vector3 = Vector3.ZERO
var _mouse_captured: bool = false
var _rooms_cache: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	_bind_signals()


func bind_world(wc: WorldController) -> void:
	world_ctrl = wc
	if world_ctrl != null:
		world_ctrl.local_coords_updated.connect(func(pos: Vector3) -> void:
			_local_coords = pos
			_refresh_top_label()
		)
		if world_ctrl.local_player != null:
			world_ctrl.local_player.mouse_capture_changed.connect(func(captured: bool) -> void:
				_mouse_captured = captured
				_sync_crosshair()
			)
		if world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.local_activity.connect(func(rms: float, _tx: bool) -> void:
				if _rms_bar != null:
					_rms_bar.value = clampf(rms * 4.0, 0.0, 1.0) * 100.0
			)


func reset_for_session() -> void:
	if _chat_log != null:
		_chat_log.clear()
	_esc_panel.visible = false
	_tab_panel.visible = false
	append_chat("[System] Connected to room.")
	_refresh_all()
	_emit_blocking()


func append_chat(line: String) -> void:
	if _chat_log != null:
		_chat_log.append_text(line + "\n")


func is_input_blocking() -> bool:
	var chat_focused := _chat_input != null and _chat_input.has_focus()
	var menu_open := _esc_panel != null and _esc_panel.visible
	var vrm_open := _vrm_fd != null and _vrm_fd.visible
	var vrma_open := _vrma_fd != null and _vrma_fd.visible
	return chat_focused or menu_open or vrm_open or vrma_open


func _emit_blocking() -> void:
	_sync_crosshair()
	input_blocking_changed.emit(is_input_blocking())


func _sync_crosshair() -> void:
	if _crosshair != null:
		_crosshair.visible = _mouse_captured and not is_input_blocking()


func _build_ui() -> void:
	# Top-left HUD Card
	var top_bar := PanelContainer.new()
	top_bar.anchor_left = 0.0
	top_bar.anchor_top = 0.0
	top_bar.offset_left = 14
	top_bar.offset_top = 14
	add_child(top_bar)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 10)
	top_bar.add_child(top_hbox)

	_top_label = Label.new()
	_top_label.text = "Room | Online: 1 | Pos: (0.00, 0.00, 0.00)"
	top_hbox.add_child(_top_label)

	_menu_btn = Button.new()
	_menu_btn.text = "Menu [ESC]"
	_menu_btn.pressed.connect(func() -> void: _toggle_esc_menu(not _esc_panel.visible))
	top_hbox.add_child(_menu_btn)

	# Bottom-left Chat
	var chat_box := VBoxContainer.new()
	chat_box.anchor_left = 0.0
	chat_box.anchor_top = 1.0
	chat_box.anchor_bottom = 1.0
	chat_box.offset_left = 14
	chat_box.offset_top = -230
	chat_box.offset_bottom = -14
	chat_box.offset_right = 410
	chat_box.add_theme_constant_override("separation", 6)
	add_child(chat_box)

	var chat_panel := PanelContainer.new()
	chat_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_panel.modulate = Color(1.0, 1.0, 1.0, 0.88)
	chat_box.add_child(chat_panel)

	_chat_log = RichTextLabel.new()
	_chat_log.scroll_following = true
	_chat_log.bbcode_enabled = false
	chat_panel.add_child(_chat_log)

	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "Press [T] to chat, Enter to send..."
	_chat_input.text_submitted.connect(_on_chat_submitted)
	_chat_input.focus_entered.connect(_emit_blocking)
	_chat_input.focus_exited.connect(_emit_blocking)
	chat_box.add_child(_chat_input)

	# Bottom-center Hotkey Hint
	var hint := Label.new()
	hint.anchor_left = 0.5
	hint.anchor_right = 0.5
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = -310
	hint.offset_right = 310
	hint.offset_top = -32
	hint.offset_bottom = -8
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.text = "Click 3D: Look | WASD+Shift/Space/C/Z/R | F5 1P/3P | T Chat | V PTT | Tab Players | Esc Menu"
	add_child(hint)

	# Center Crosshair
	_crosshair = ColorRect.new()
	_crosshair.anchor_left = 0.5
	_crosshair.anchor_right = 0.5
	_crosshair.anchor_top = 0.5
	_crosshair.anchor_bottom = 0.5
	_crosshair.offset_left = -2
	_crosshair.offset_top = -2
	_crosshair.offset_right = 2
	_crosshair.offset_bottom = 2
	_crosshair.color = Color(1.0, 1.0, 1.0, 0.72)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.visible = false
	add_child(_crosshair)

	# Tab Online Players Overlay
	_tab_panel = PanelContainer.new()
	_tab_panel.anchor_left = 0.5
	_tab_panel.anchor_right = 0.5
	_tab_panel.anchor_top = 0.15
	_tab_panel.offset_left = -260
	_tab_panel.offset_right = 260
	_tab_panel.offset_bottom = 360
	_tab_panel.visible = false
	add_child(_tab_panel)

	var tab_v := VBoxContainer.new()
	_tab_panel.add_child(tab_v)
	var tab_lbl := Label.new()
	tab_lbl.text = "Room Players [Tab]"
	tab_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tab_v.add_child(tab_lbl)
	_tab_players_list = ItemList.new()
	_tab_players_list.custom_minimum_size = Vector2(480, 220)
	tab_v.add_child(_tab_players_list)

	# ESC Management Drawer
	_esc_panel = PanelContainer.new()
	_esc_panel.anchor_left = 0.5
	_esc_panel.anchor_right = 0.5
	_esc_panel.anchor_top = 0.5
	_esc_panel.anchor_bottom = 0.5
	_esc_panel.offset_left = -380
	_esc_panel.offset_right = 380
	_esc_panel.offset_top = -280
	_esc_panel.offset_bottom = 280
	_esc_panel.visible = false
	add_child(_esc_panel)

	var esc_vbox := VBoxContainer.new()
	esc_vbox.add_theme_constant_override("separation", 8)
	_esc_panel.add_child(esc_vbox)

	var esc_header := HBoxContainer.new()
	esc_vbox.add_child(esc_header)
	var esc_title := Label.new()
	esc_title.text = "Room & Client Console"
	esc_title.add_theme_font_size_override("font_size", 17)
	esc_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	esc_header.add_child(esc_title)

	var resume_btn := Button.new()
	resume_btn.text = "Resume [ESC]"
	resume_btn.pressed.connect(func() -> void: _toggle_esc_menu(false))
	esc_header.add_child(resume_btn)

	var disc_btn := Button.new()
	disc_btn.text = "Disconnect to Lobby"
	disc_btn.pressed.connect(_on_disconnect_pressed)
	esc_header.add_child(disc_btn)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	esc_vbox.add_child(_tabs)

	_build_tab_rooms_seats()
	_build_tab_world_players()
	_build_tab_avatar_vrma()
	_build_tab_voice_camera()

	# FileDialogs
	_vrm_fd = FileDialog.new()
	_vrm_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_vrm_fd.access = FileDialog.ACCESS_FILESYSTEM
	_vrm_fd.filters = PackedStringArray(["*.vrm ; VRM Avatar Files"])
	_vrm_fd.file_selected.connect(_on_local_vrm_file_selected)
	_vrm_fd.canceled.connect(_emit_blocking)
	add_child(_vrm_fd)

	_vrma_fd = FileDialog.new()
	_vrma_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_vrma_fd.access = FileDialog.ACCESS_FILESYSTEM
	_vrma_fd.filters = PackedStringArray(["*.vrma ; VRM Animation Files"])
	_vrma_fd.file_selected.connect(_on_vrma_file_selected)
	_vrma_fd.canceled.connect(_emit_blocking)
	add_child(_vrma_fd)


func _build_tab_rooms_seats() -> void:
	var root := VBoxContainer.new()
	root.name = "Rooms & Seats"
	root.add_theme_constant_override("separation", 8)
	_tabs.add_child(root)

	var rh := HBoxContainer.new()
	root.add_child(rh)
	var ref_btn := Button.new()
	ref_btn.text = "Refresh Rooms"
	ref_btn.pressed.connect(_refresh_rooms)
	rh.add_child(ref_btn)
	var sw_btn := Button.new()
	sw_btn.text = "Switch Selected Room"
	sw_btn.pressed.connect(_on_switch_room_pressed)
	rh.add_child(sw_btn)

	_rooms_list = ItemList.new()
	_rooms_list.custom_minimum_size = Vector2(0, 120)
	_rooms_list.item_activated.connect(func(_idx: int) -> void: _on_switch_room_pressed())
	root.add_child(_rooms_list)

	var cr := HBoxContainer.new()
	root.add_child(cr)
	_new_room_edit = LineEdit.new()
	_new_room_edit.placeholder_text = "New Room Name"
	_new_room_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cr.add_child(_new_room_edit)
	_new_room_layout_opt = OptionButton.new()
	_new_room_layout_opt.add_item("Round", 0)
	_new_room_layout_opt.add_item("Side by side", 1)
	cr.add_child(_new_room_layout_opt)
	_new_room_radius_spin = SpinBox.new()
	_new_room_radius_spin.min_value = 0.6
	_new_room_radius_spin.max_value = 5.0
	_new_room_radius_spin.step = 0.05
	_new_room_radius_spin.value = 1.125
	cr.add_child(_new_room_radius_spin)
	var cr_btn := Button.new()
	cr_btn.text = "Create Room"
	cr_btn.pressed.connect(_on_create_room_pressed)
	cr.add_child(cr_btn)

	root.add_child(HSeparator.new())

	var sl := Label.new()
	sl.text = "Seat Selection & Room Layout:"
	root.add_child(sl)

	var seat_row := HBoxContainer.new()
	root.add_child(seat_row)
	for s_idx in range(0, 8):
		var b := Button.new()
		b.text = "Free" if s_idx == 0 else "#%d" % s_idx
		var captured := s_idx
		b.pressed.connect(func() -> void: _on_select_seat(captured))
		seat_row.add_child(b)
	var reset_btn := Button.new()
	reset_btn.text = "Reset [R]"
	reset_btn.pressed.connect(func() -> void:
		if world_ctrl != null and world_ctrl.local_player != null:
			world_ctrl.local_player.teleport_to(Vector3.ZERO, 0.0, PI)
	)
	seat_row.add_child(reset_btn)

	var lay_row := HBoxContainer.new()
	root.add_child(lay_row)
	_layout_opt = OptionButton.new()
	_layout_opt.add_item("Round", 0)
	_layout_opt.add_item("Side by side", 1)
	lay_row.add_child(_layout_opt)

	_radius_slider = HSlider.new()
	_radius_slider.min_value = 0.6
	_radius_slider.max_value = 5.0
	_radius_slider.step = 0.05
	_radius_slider.value = 1.125
	_radius_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_radius_slider.value_changed.connect(func(v: float) -> void: _radius_lbl.text = "Radius: %.2fm" % v)
	lay_row.add_child(_radius_slider)

	_radius_lbl = Label.new()
	_radius_lbl.text = "Radius: 1.13m"
	lay_row.add_child(_radius_lbl)

	var apply_lay := Button.new()
	apply_lay.text = "Apply Layout"
	apply_lay.pressed.connect(_on_apply_layout_pressed)
	lay_row.add_child(apply_lay)


func _build_tab_world_players() -> void:
	var root := VBoxContainer.new()
	root.name = "World & Players"
	root.add_theme_constant_override("separation", 8)
	_tabs.add_child(root)

	var wt_row := HBoxContainer.new()
	root.add_child(wt_row)
	wt_row.add_child(_mk_lbl("World Type:"))
	for wt in ["default", "xr", "usd"]:
		var b := Button.new()
		b.text = wt.to_upper()
		var w_type: String = wt
		b.pressed.connect(func() -> void: _on_world_action("set_type", w_type))
		wt_row.add_child(b)

	var xr_take := Button.new()
	xr_take.text = "Takeover XR"
	xr_take.pressed.connect(func() -> void: _on_world_action("takeover", "xr"))
	wt_row.add_child(xr_take)

	var xr_rel := Button.new()
	xr_rel.text = "Release XR"
	xr_rel.pressed.connect(func() -> void: _on_world_action("release", "default"))
	wt_row.add_child(xr_rel)

	var xr_orig := Button.new()
	xr_orig.text = "Reset Origin"
	xr_orig.pressed.connect(func() -> void: _on_world_action("reset_origin", "xr"))
	wt_row.add_child(xr_orig)

	var opt_row := HBoxContainer.new()
	root.add_child(opt_row)
	_sub_world_chk = CheckBox.new()
	_sub_world_chk.text = "Subscribe World Mesh"
	_sub_world_chk.button_pressed = true
	_sub_world_chk.toggled.connect(func(on: bool) -> void:
		var c := get_node_or_null("/root/BridgeClient")
		if c != null:
			await c.set_world_subscribed(on)
	)
	opt_row.add_child(_sub_world_chk)

	_xr_wire_chk = CheckBox.new()
	_xr_wire_chk.text = "XR Wireframe"
	_xr_wire_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.set_wireframe_enabled(on)
	)
	opt_row.add_child(_xr_wire_chk)

	_xr_labels_chk = CheckBox.new()
	_xr_labels_chk.text = "XR Semantic Labels"
	_xr_labels_chk.button_pressed = true
	_xr_labels_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.xr_mesh_world != null:
			world_ctrl.xr_mesh_world.set_labels_visible(on)
	)
	opt_row.add_child(_xr_labels_chk)

	root.add_child(_mk_lbl("Room Members (Admin Role Control):"))
	_members_list = ItemList.new()
	_members_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_members_list)

	var role_btn := Button.new()
	role_btn.text = "Toggle Admin Role for Selected Member"
	role_btn.pressed.connect(_on_toggle_selected_member_admin)
	root.add_child(role_btn)


func _build_tab_avatar_vrma() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Avatar & VRMA"
	_tabs.add_child(scroll)

	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 8)
	scroll.add_child(root)

	var row1 := HBoxContainer.new()
	root.add_child(row1)
	var wear_btn := Button.new()
	wear_btn.text = "Wear Selected Model"
	wear_btn.pressed.connect(_on_wear_selected_library_model)
	row1.add_child(wear_btn)
	var pick_btn := Button.new()
	pick_btn.text = "Load & Upload Local .vrm..."
	pick_btn.pressed.connect(func() -> void:
		_vrm_fd.popup_centered_ratio(0.65)
		_emit_blocking()
	)
	row1.add_child(pick_btn)

	_hud_models_list = ItemList.new()
	_hud_models_list.custom_minimum_size = Vector2(0, 95)
	_hud_models_list.item_activated.connect(func(_idx: int) -> void: _on_wear_selected_library_model())
	root.add_child(_hud_models_list)

	# VRMA Section
	root.add_child(HSeparator.new())
	var vh := HBoxContainer.new()
	root.add_child(vh)
	var load_vrma_btn := Button.new()
	load_vrma_btn.text = "Load .vrma..."
	load_vrma_btn.pressed.connect(func() -> void:
		_vrma_fd.popup_centered_ratio(0.65)
		_emit_blocking()
	)
	vh.add_child(load_vrma_btn)

	_vrma_play_btn = Button.new()
	_vrma_play_btn.text = "Play"
	_vrma_play_btn.pressed.connect(_on_vrma_play_pause)
	vh.add_child(_vrma_play_btn)

	var stop_vrma_btn := Button.new()
	stop_vrma_btn.text = "Stop"
	stop_vrma_btn.pressed.connect(_on_vrma_stop)
	vh.add_child(stop_vrma_btn)

	_vrma_loop_chk = CheckBox.new()
	_vrma_loop_chk.text = "Loop"
	_vrma_loop_chk.button_pressed = true
	_vrma_loop_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.get_vrma_player().set_loop(on)
	)
	vh.add_child(_vrma_loop_chk)

	_vrma_status_lbl = Label.new()
	_vrma_status_lbl.text = "VRMA: None"
	_vrma_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vh.add_child(_vrma_status_lbl)

	var vr2 := HBoxContainer.new()
	root.add_child(vr2)
	vr2.add_child(_mk_lbl("Speed:"))
	_vrma_speed_slider = HSlider.new()
	_vrma_speed_slider.min_value = 0.25
	_vrma_speed_slider.max_value = 2.0
	_vrma_speed_slider.step = 0.05
	_vrma_speed_slider.value = 1.0
	_vrma_speed_slider.custom_minimum_size = Vector2(140, 0)
	_vrma_speed_slider.value_changed.connect(func(v: float) -> void:
		if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.get_vrma_player().set_speed(v)
	)
	vr2.add_child(_vrma_speed_slider)

	vr2.add_child(_mk_lbl("Timeline:"))
	_vrma_scrub_slider = HSlider.new()
	_vrma_scrub_slider.min_value = 0.0
	_vrma_scrub_slider.max_value = 1.0
	_vrma_scrub_slider.step = 0.01
	_vrma_scrub_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vrma_scrub_slider.drag_started.connect(func() -> void: _scrubbing_vrma = true)
	_vrma_scrub_slider.drag_ended.connect(func(_ch: bool) -> void: _scrubbing_vrma = false)
	_vrma_scrub_slider.value_changed.connect(func(v: float) -> void:
		if _scrubbing_vrma and world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
			world_ctrl.local_player.avatar_ctrl.get_vrma_player().seek(v)
	)
	vr2.add_child(_vrma_scrub_slider)

	# Expression Debug Sliders
	root.add_child(HSeparator.new())
	var eh := HBoxContainer.new()
	root.add_child(eh)
	eh.add_child(_mk_lbl("Expression Overrides:"))
	var rst_expr := Button.new()
	rst_expr.text = "Reset All"
	rst_expr.pressed.connect(_on_reset_expressions)
	eh.add_child(rst_expr)

	var grid := GridContainer.new()
	grid.columns = 4
	root.add_child(grid)
	for ename in EXPRESSION_SLIDER_NAMES:
		grid.add_child(_mk_lbl(ename))
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.02
		sl.custom_minimum_size = Vector2(130, 0)
		var captured_name: String = ename
		sl.value_changed.connect(func(v: float) -> void:
			if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
				world_ctrl.local_player.avatar_ctrl.set_manual_expression(captured_name, v)
		)
		grid.add_child(sl)
		_expr_sliders[ename] = sl


func _build_tab_voice_camera() -> void:
	var root := VBoxContainer.new()
	root.name = "Voice & Camera"
	root.add_theme_constant_override("separation", 10)
	_tabs.add_child(root)

	var r1 := HBoxContainer.new()
	root.add_child(r1)
	_mic_toggle_btn = Button.new()
	_mic_toggle_btn.text = "Enable Mic"
	_mic_toggle_btn.pressed.connect(_on_toggle_mic)
	r1.add_child(_mic_toggle_btn)

	_out_mute_chk = CheckBox.new()
	_out_mute_chk.text = "Mute Output Audio"
	_out_mute_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_output_muted(on)
	)
	r1.add_child(_out_mute_chk)

	_voice_mode_opt = OptionButton.new()
	_voice_mode_opt.add_item("VAD (Auto)", 0)
	_voice_mode_opt.add_item("PTT (Hold V)", 1)
	_voice_mode_opt.item_selected.connect(func(idx: int) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_mode("ptt" if idx == 1 else "vad")
			_refresh_top_label()
	)
	r1.add_child(_voice_mode_opt)

	_loopback_chk = CheckBox.new()
	_loopback_chk.text = "Loopback Self-Test"
	_loopback_chk.toggled.connect(func(on: bool) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_loopback_test(on)
	)
	r1.add_child(_loopback_chk)

	var r2 := HBoxContainer.new()
	root.add_child(r2)
	r2.add_child(_mk_lbl("VAD Threshold:"))
	_vad_slider = HSlider.new()
	_vad_slider.min_value = 0.002
	_vad_slider.max_value = 0.2
	_vad_slider.step = 0.002
	_vad_slider.value = 0.018
	_vad_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vad_slider.value_changed.connect(func(v: float) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_vad_threshold(v)
	)
	r2.add_child(_vad_slider)

	r2.add_child(_mk_lbl("Mic Gain:"))
	_gain_slider = HSlider.new()
	_gain_slider.min_value = 0.2
	_gain_slider.max_value = 3.0
	_gain_slider.step = 0.05
	_gain_slider.value = 1.0
	_gain_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gain_slider.value_changed.connect(func(v: float) -> void:
		if world_ctrl != null and world_ctrl.voice_engine != null:
			world_ctrl.voice_engine.set_mic_gain(v)
	)
	r2.add_child(_gain_slider)

	var r3 := HBoxContainer.new()
	root.add_child(r3)
	r3.add_child(_mk_lbl("Mic Level:"))
	_rms_bar = ProgressBar.new()
	_rms_bar.min_value = 0.0
	_rms_bar.max_value = 100.0
	_rms_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r3.add_child(_rms_bar)

	root.add_child(HSeparator.new())

	var r4 := HBoxContainer.new()
	root.add_child(r4)
	_cam_toggle_btn = Button.new()
	_cam_toggle_btn.text = "Camera: Third Person [F5]"
	_cam_toggle_btn.pressed.connect(_on_toggle_camera)
	r4.add_child(_cam_toggle_btn)


static func _mk_lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state != null:
		state.players_changed.connect(_refresh_players_and_members)
		state.rooms_updated.connect(_on_rooms_updated)
		state.profiles_updated.connect(_on_profiles_updated)
		state.pong_received.connect(func(_r: int) -> void: _refresh_top_label())
		state.chat_received.connect(func(msg: Dictionary) -> void:
			append_chat("%s: %s" % [str(msg.get("playerName", msg.get("name", "Player"))), str(msg.get("text", ""))])
		)
		state.server_error.connect(func(ev: Dictionary) -> void:
			append_chat("[Server Error] %s" % str(ev.get("message", ev)))
		)
		state.camera_mode_changed.connect(func(mode: String) -> void:
			if _cam_toggle_btn != null:
				_cam_toggle_btn.text = "Camera: First Person [F5]" if mode == "first" else "Camera: Third Person [F5]"
			_refresh_top_label()
		)


func _process(_delta: float) -> void:
	if visible and _esc_panel.visible and world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var vp := world_ctrl.local_player.avatar_ctrl.get_vrma_player()
		if vp.has_clip():
			_vrma_play_btn.text = "Pause" if vp.is_playing() else "Play"
			if not _scrubbing_vrma:
				_vrma_scrub_slider.max_value = vp.get_duration()
				_vrma_scrub_slider.value = vp.get_time()
			_vrma_status_lbl.text = "%s (%.1f / %.1fs)" % [vp.clip_name, vp.get_time(), vp.get_duration()]


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.keycode == KEY_TAB and not _chat_input.has_focus():
			if k.pressed and not k.echo:
				_tab_panel.visible = true
				_refresh_players_and_members()
				get_viewport().set_input_as_handled()
			elif not k.pressed:
				_tab_panel.visible = false
				get_viewport().set_input_as_handled()
			return

		if not k.pressed or k.echo:
			return
		if k.keycode == KEY_ESCAPE:
			if _chat_input.has_focus():
				_chat_input.release_focus()
				_emit_blocking()
				get_viewport().set_input_as_handled()
			else:
				_toggle_esc_menu(not _esc_panel.visible)
				get_viewport().set_input_as_handled()
		elif k.keycode == KEY_T and not _chat_input.has_focus() and not _esc_panel.visible:
			if world_ctrl != null and world_ctrl.local_player != null:
				world_ctrl.local_player.release_mouse()
			_chat_input.grab_focus()
			_emit_blocking()
			get_viewport().set_input_as_handled()


func _toggle_esc_menu(open_menu: bool) -> void:
	_esc_panel.visible = open_menu
	if open_menu:
		if world_ctrl != null and world_ctrl.local_player != null:
			world_ctrl.local_player.release_mouse()
		_refresh_all()
	_emit_blocking()


func _refresh_all() -> void:
	_refresh_top_label()
	_refresh_players_and_members()
	var state := get_node_or_null("/root/AppState")
	if state != null:
		_on_rooms_updated(state.rooms)
		_on_profiles_updated(state.profile_store)
		_layout_opt.select(1 if int(state.room_layout_type) == 1 else 0)
		_radius_slider.value = float(state.room_round_radius)
		_radius_lbl.text = "Radius: %.2fm" % float(state.room_round_radius)
	await _refresh_rooms()


func _refresh_top_label() -> void:
	if _top_label == null or not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var rn := str(state.room_name)
	var room_label: String = rn if not rn.is_empty() else "Room #%d" % int(state.room_id)
	var rtt_str: String = "%dms" % int(state.rtt_ms) if int(state.rtt_ms) >= 0 else "--"
	var cam_str: String = "1P" if str(state.camera_mode) == "first" else "3P"
	var mic_str: String = "Mic:Off"
	if world_ctrl != null and world_ctrl.voice_engine != null and world_ctrl.voice_engine.mic_active:
		mic_str = "Mic:Muted" if world_ctrl.voice_engine.muted else ("PTT" if world_ctrl.voice_engine.mode == "ptt" else "VAD")
	_top_label.text = "%s | %d Online | RTT:%s | %s | %s | (%.1f, %.1f, %.1f)" % [
		room_label, maxi(1, state.players.size()), rtt_str, cam_str, mic_str,
		_local_coords.x, _local_coords.y, _local_coords.z
	]


func _refresh_players_and_members() -> void:
	if not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	_tab_players_list.clear()
	_members_list.clear()
	_members_pids.clear()
	for pid_var in state.players.keys():
		var pid := int(pid_var)
		var p: Dictionary = state.players[pid_var]
		var role := "Admin" if bool(p.get("isAdmin", false)) else "Member"
		var ctype := int(p.get("clientType", 2))
		var t_lbl := "XR" if ctype == 1 else ("Bot" if ctype == 3 else "Desktop")
		var seat := int(p.get("seatIndex", 0))
		var me := " (You)" if pid == int(state.local_player_id) else ""
		var line := "%s%s | #%d | Seat:%d | %s | %s" % [str(p.get("name", "Player")), me, pid, seat, t_lbl, role]
		_tab_players_list.add_item(line)
		_members_list.add_item(line)
		_members_pids.append(pid)
	_refresh_top_label()


func _on_rooms_updated(rooms_arr: Array) -> void:
	_rooms_cache = rooms_arr.duplicate(true)
	_rooms_list.clear()
	for r_var in _rooms_cache:
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var lay := SeatingMath.get_room_layout_label(int(r.get("layoutType", 0)))
		var wtype := str(r.get("worldType", "default")).to_upper()
		_rooms_list.add_item("#%d %s — %d online | %s | %s" % [
			int(r.get("roomId", 0)), str(r.get("name", "")), int(r.get("playerCount", 0)), lay, wtype
		])


func _on_profiles_updated(store: Dictionary) -> void:
	var m_val: Variant = store.get("models", [])
	_hud_models_cache = m_val if typeof(m_val) == TYPE_ARRAY else []
	_hud_models_list.clear()
	var sel_id := str(store.get("selectedModelId", ""))
	for m_var in _hud_models_cache:
		if typeof(m_var) != TYPE_DICTIONARY:
			continue
		var m: Dictionary = m_var
		var mark := "★ " if str(m.get("id", "")) == sel_id else ""
		_hud_models_list.add_item("%s%s (%s)" % [mark, str(m.get("alias", m.get("fileName", ""))), str(m.get("fileName", ""))])


# --- Actions ---

func _on_chat_submitted(text: String) -> void:
	_chat_input.text = ""
	_chat_input.release_focus()
	_emit_blocking()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and not text.strip_edges().is_empty():
		await client.send_chat(text)


func _on_disconnect_pressed() -> void:
	_esc_panel.visible = false
	_emit_blocking()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.disconnect_from_server()


func _refresh_rooms() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.fetch_rooms()


func _on_switch_room_pressed() -> void:
	var sel := _rooms_list.get_selected_items()
	var client := get_node_or_null("/root/BridgeClient")
	if client == null or sel.is_empty():
		return
	var rid := int(_rooms_cache[sel[0]].get("roomId", 0))
	await client.switch_room(rid)


func _on_create_room_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	var rname := _new_room_edit.text.strip_edges()
	if client == null or rname.is_empty():
		return
	_new_room_edit.text = ""
	await client.create_room(rname, _new_room_layout_opt.get_selected_id(), float(_new_room_radius_spin.value))
	await _refresh_rooms()


func _on_select_seat(seat_idx: int) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.select_seat(seat_idx)


func _on_apply_layout_pressed() -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.update_room_layout(_layout_opt.get_selected_id(), float(_radius_slider.value))


func _on_world_action(action: String, world_type: String) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		await client.update_room_world(action, world_type, "")


func _on_toggle_selected_member_admin() -> void:
	var sel := _members_list.get_selected_items()
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if sel.is_empty() or state == null or client == null:
		return
	var pid := _members_pids[sel[0]]
	if not state.players.has(pid):
		return
	var p: Dictionary = state.players[pid]
	await client.update_player_role(pid, str(p.get("uuid", "")), not bool(p.get("isAdmin", false)))


func _on_wear_selected_library_model() -> void:
	var sel := _hud_models_list.get_selected_items()
	var client := get_node_or_null("/root/BridgeClient")
	if sel.is_empty() or client == null:
		return
	var m: Dictionary = _hud_models_cache[sel[0]]
	var res: Dictionary = await client.select_model(str(m.get("id", "")), true)
	if bool(res.get("ok", false)) and world_ctrl != null:
		var plain_hash := str(m.get("plainHash", ""))
		if not plain_hash.is_empty():
			var fetched: Dictionary = await client.fetch_local_plain_avatar(plain_hash)
			if bool(fetched.get("ok", false)):
				world_ctrl.load_local_vrm_bytes(fetched["body"], str(m.get("fileName", "avatar.vrm")))


func _on_local_vrm_file_selected(file_path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(file_path)
	if not bytes.is_empty() and world_ctrl != null:
		var fname := file_path.get_file()
		world_ctrl.load_local_vrm_bytes(bytes, fname)
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			await client.upload_avatar(bytes, fname)
	_emit_blocking()


func _on_vrma_file_selected(file_path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(file_path)
	if not bytes.is_empty() and world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		var res := world_ctrl.local_player.avatar_ctrl.load_vrma_bytes(bytes, file_path.get_file())
		if bool(res.get("ok", false)):
			var vp := world_ctrl.local_player.avatar_ctrl.get_vrma_player()
			vp.set_loop(_vrma_loop_chk.button_pressed)
			vp.set_speed(float(_vrma_speed_slider.value))
			_vrma_status_lbl.text = "%s (%.1fs)" % [vp.clip_name, vp.get_duration()]
		else:
			_vrma_status_lbl.text = "VRMA err: " + str(res.get("error", ""))
	_emit_blocking()


func _on_vrma_play_pause() -> void:
	if world_ctrl == null or world_ctrl.local_player == null or world_ctrl.local_player.avatar_ctrl == null:
		return
	var vp := world_ctrl.local_player.avatar_ctrl.get_vrma_player()
	if not vp.has_clip():
		return
	if vp.is_playing():
		vp.pause()
	else:
		vp.play()


func _on_vrma_stop() -> void:
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		world_ctrl.local_player.avatar_ctrl.stop_vrma()
		_vrma_status_lbl.text = "VRMA: Stopped"


func _on_reset_expressions() -> void:
	for k in _expr_sliders.keys():
		(_expr_sliders[k] as HSlider).value = 0.0
	if world_ctrl != null and world_ctrl.local_player != null and world_ctrl.local_player.avatar_ctrl != null:
		world_ctrl.local_player.avatar_ctrl.clear_manual_expressions()


func _on_toggle_mic() -> void:
	if world_ctrl == null or world_ctrl.voice_engine == null:
		return
	var ve := world_ctrl.voice_engine
	if not ve.mic_active:
		ve.start_mic()
		ve.set_muted(false)
		_mic_toggle_btn.text = "Mute Mic"
	else:
		ve.set_muted(not ve.muted)
		_mic_toggle_btn.text = "Unmute Mic" if ve.muted else "Mute Mic"
	_refresh_top_label()


func _on_toggle_camera() -> void:
	if world_ctrl == null or world_ctrl.local_player == null:
		return
	var next := "first" if world_ctrl.local_player.camera_mode == "third" else "third"
	world_ctrl.local_player.set_camera_mode(next)
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state != null:
		state.set_camera_mode_local(next)
	if client != null:
		await client.save_camera_mode(next)
