class_name SocialTab
extends MarginContainer

const UiTheme = preload("res://src/ui/UiTheme.gd")
const AppStateScript = preload("res://src/autoload/AppState.gd")

signal status_feedback(msg: String, is_err: bool)
signal joined_room_from_social()

var _split_box: HBoxContainer = null
var _left_col: PanelContainer = null
var _friends_nav_btn: Button = null
var _room_section_box: VBoxContainer = null
var _room_players_box: VBoxContainer = null
var _dm_convs_box: VBoxContainer = null

# Right pane switching between "chat" and "friends"
var _right_mode: String = "friends" # "chat" | "friends"
var _chat_mode: String = "dm" # "room" | "dm"
var _active_peer_uuid: String = ""
var _active_peer_name: String = ""
var _active_peer_server_id: String = ""

var _chat_view: VBoxContainer = null
var _chat_hdr_panel: PanelContainer = null
var _chat_dot: PanelContainer = null
var _chat_title_lbl: Label = null
var _chat_sub_lbl: Label = null
var _chat_join_peer_btn: Button = null
var _fav_btn: Button = null
var _msg_scroll: ScrollContainer = null
var _msg_box: VBoxContainer = null
var _msg_input: LineEdit = null
var _msg_send_btn: Button = null

var _friends_view: VBoxContainer = null
var _friend_search_edit: LineEdit = null
var _friends_count_lbl: Label = null
var _friends_box: VBoxContainer = null

var _room_chat_history: Array[Dictionary] = []


func _ready() -> void:
	add_theme_constant_override("margin_left", 14)
	add_theme_constant_override("margin_right", 14)
	add_theme_constant_override("margin_top", 12)
	add_theme_constant_override("margin_bottom", 12)
	_build_ui()
	_bind_signals()
	resized.connect(_apply_responsive)
	call_deferred("_apply_responsive")
	call_deferred("refresh")


func _apply_responsive() -> void:
	if _left_col != null:
		var compact := size.x > 0.0 and size.x < 1040.0
		_left_col.custom_minimum_size = Vector2(235.0 if compact else 278.0, 0.0)


func _build_ui() -> void:
	_split_box = HBoxContainer.new()
	_split_box.add_theme_constant_override("separation", 12)
	add_child(_split_box)

	# --- Left Column: Friends Button + In-Room Players + DM Threads ---
	_left_col = PanelContainer.new()
	_left_col.custom_minimum_size = Vector2(278, 0)
	_left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(_left_col, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 10, 10)
	_split_box.add_child(_left_col)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	_left_col.add_child(lv)

	_friends_nav_btn = Button.new()
	_friends_nav_btn.text = "★ 好友列表 (0)"
	_friends_nav_btn.custom_minimum_size = Vector2(0, 36)
	_friends_nav_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_friends_nav_btn.clip_text = true
	UiTheme.style_nav_button(_friends_nav_btn, true)
	_friends_nav_btn.pressed.connect(func() -> void: show_friends_page())
	lv.add_child(_friends_nav_btn)

	lv.add_child(HSeparator.new())

	var left_scroll := ScrollContainer.new()
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(left_scroll)

	var left_inner := VBoxContainer.new()
	left_inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_inner.add_theme_constant_override("separation", 10)
	left_scroll.add_child(left_inner)

	_room_section_box = VBoxContainer.new()
	_room_section_box.add_theme_constant_override("separation", 5)
	left_inner.add_child(_room_section_box)

	var r_hdr := Label.new()
	r_hdr.text = "当前房间"
	r_hdr.add_theme_font_size_override("font_size", 11)
	r_hdr.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_room_section_box.add_child(r_hdr)

	var room_chat_btn := Button.new()
	room_chat_btn.text = "# 当前房间公聊"
	room_chat_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	room_chat_btn.clip_text = true
	UiTheme.style_nav_button(room_chat_btn, false)
	room_chat_btn.pressed.connect(func() -> void: open_room_chat())
	_room_section_box.add_child(room_chat_btn)

	_room_players_box = VBoxContainer.new()
	_room_players_box.add_theme_constant_override("separation", 4)
	_room_section_box.add_child(_room_players_box)

	var dm_hdr := Label.new()
	dm_hdr.text = "最近私信"
	dm_hdr.add_theme_font_size_override("font_size", 11)
	dm_hdr.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	left_inner.add_child(dm_hdr)

	_dm_convs_box = VBoxContainer.new()
	_dm_convs_box.add_theme_constant_override("separation", 4)
	left_inner.add_child(_dm_convs_box)

	# --- Right Column: Chat View OR Friends Sub-Page ---
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiTheme.style_panel(right_panel, UiTheme.COL_MENU_SIDEBAR, UiTheme.COL_BORDER, 10, 12, 10)
	_split_box.add_child(right_panel)

	var right_stack := Control.new()
	right_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_child(right_stack)

	# 1. Chat View
	_chat_view = VBoxContainer.new()
	_chat_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chat_view.add_theme_constant_override("separation", 8)
	_chat_view.visible = false
	right_stack.add_child(_chat_view)

	_chat_hdr_panel = PanelContainer.new()
	UiTheme.style_panel(_chat_hdr_panel, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 9, 12, 8)
	_chat_view.add_child(_chat_hdr_panel)

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	_chat_hdr_panel.add_child(hdr_row)

	_chat_dot = UiTheme.make_status_dot(10, UiTheme.COL_STATUS_OFFLINE)
	hdr_row.add_child(_chat_dot)

	var hdr_info := VBoxContainer.new()
	hdr_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_info.add_theme_constant_override("separation", 2)
	hdr_row.add_child(hdr_info)

	_chat_title_lbl = Label.new()
	_chat_title_lbl.text = "选择好友或房间玩家开始聊天"
	_chat_title_lbl.add_theme_font_size_override("font_size", 14)
	_chat_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hdr_info.add_child(_chat_title_lbl)

	_chat_sub_lbl = Label.new()
	_chat_sub_lbl.text = ""
	_chat_sub_lbl.add_theme_font_size_override("font_size", 11)
	_chat_sub_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	_chat_sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hdr_info.add_child(_chat_sub_lbl)

	_chat_join_peer_btn = Button.new()
	_chat_join_peer_btn.text = "加入 TA 的房间"
	_chat_join_peer_btn.visible = false
	_chat_join_peer_btn.add_theme_font_size_override("font_size", 11)
	UiTheme.style_primary_button(_chat_join_peer_btn)
	_chat_join_peer_btn.pressed.connect(_on_join_active_peer_room)
	hdr_row.add_child(_chat_join_peer_btn)

	_fav_btn = Button.new()
	_fav_btn.text = "☆ 收藏好友"
	_fav_btn.custom_minimum_size = Vector2(102, 30)
	_fav_btn.add_theme_font_size_override("font_size", 12)
	UiTheme.style_star_button(_fav_btn, false)
	_fav_btn.pressed.connect(_on_toggle_favorite_pressed)
	hdr_row.add_child(_fav_btn)

	_msg_scroll = ScrollContainer.new()
	_msg_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_msg_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chat_view.add_child(_msg_scroll)

	_msg_box = VBoxContainer.new()
	_msg_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_msg_box.add_theme_constant_override("separation", 6)
	_msg_scroll.add_child(_msg_box)

	var comp_row := HBoxContainer.new()
	comp_row.add_theme_constant_override("separation", 8)
	_chat_view.add_child(comp_row)

	_msg_input = LineEdit.new()
	_msg_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_msg_input.placeholder_text = "输入消息，Enter 发送..."
	_msg_input.max_length = 2000
	_msg_input.text_submitted.connect(func(_t: String) -> void: await _on_send_message_pressed())
	comp_row.add_child(_msg_input)

	_msg_send_btn = Button.new()
	_msg_send_btn.text = "发送"
	_msg_send_btn.custom_minimum_size = Vector2(78, 32)
	UiTheme.style_primary_button(_msg_send_btn)
	_msg_send_btn.pressed.connect(_on_send_message_pressed)
	comp_row.add_child(_msg_send_btn)

	# 2. Friends Sub-Page View
	_friends_view = VBoxContainer.new()
	_friends_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_friends_view.add_theme_constant_override("separation", 10)
	_friends_view.visible = true
	right_stack.add_child(_friends_view)

	var f_hdr := HBoxContainer.new()
	f_hdr.add_theme_constant_override("separation", 8)
	_friends_view.add_child(f_hdr)

	var ft_col := VBoxContainer.new()
	ft_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ft_col.add_theme_constant_override("separation", 2)
	f_hdr.add_child(ft_col)

	var ft_lbl := Label.new()
	ft_lbl.text = "好友列表"
	ft_lbl.add_theme_font_size_override("font_size", 15)
	ft_col.add_child(ft_lbl)

	_friends_count_lbl = Label.new()
	_friends_count_lbl.text = "已收藏 0 位好友 · 在任意私信窗口顶部点击「收藏好友」即可添加"
	_friends_count_lbl.add_theme_font_size_override("font_size", 11)
	_friends_count_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
	ft_col.add_child(_friends_count_lbl)

	_friend_search_edit = LineEdit.new()
	_friend_search_edit.placeholder_text = "搜索好友昵称 / 房间..."
	_friend_search_edit.custom_minimum_size = Vector2(180, 0)
	_friend_search_edit.text_changed.connect(func(_q: String) -> void: _render_friends_page())
	f_hdr.add_child(_friend_search_edit)

	var f_ref_btn := Button.new()
	f_ref_btn.text = "刷新状态"
	f_ref_btn.pressed.connect(func() -> void:
		var client := get_node_or_null("/root/BridgeClient")
		if client != null:
			await client.refresh_friends_presence()
			status_feedback.emit("已刷新跨服好友在线状态", false)
	)
	f_hdr.add_child(f_ref_btn)

	_friends_view.add_child(HSeparator.new())

	var f_scroll := ScrollContainer.new()
	f_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	f_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_friends_view.add_child(f_scroll)

	_friends_box = VBoxContainer.new()
	_friends_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_friends_box.add_theme_constant_override("separation", 8)
	f_scroll.add_child(_friends_box)


func _bind_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	state.players_changed.connect(func() -> void: _render_left_column())
	state.connected.connect(func(_w: Dictionary) -> void: _render_all())
	state.room_switched.connect(func(_e: Dictionary) -> void: _render_all())
	state.room_left.connect(func(_r: String) -> void:
		_room_chat_history.clear()
		if _right_mode == "chat" and _chat_mode == "room":
			show_friends_page()
		else:
			_render_all()
	)
	state.disconnected.connect(func(_r: String) -> void:
		_room_chat_history.clear()
		_render_all()
	)
	state.friends_updated.connect(func(_f: Array) -> void:
		_render_left_column()
		_render_chat_header()
		_render_friends_page()
	)
	state.presence_updated.connect(func(_p: Dictionary) -> void:
		_render_left_column()
		_render_chat_header()
		_render_friends_page()
	)
	state.dm_conversations_updated.connect(func(_c: Array, _u: int) -> void:
		_render_left_column()
	)
	state.dm_message_received.connect(_on_dm_message_received)
	state.dm_ack_received.connect(func(_p: Dictionary) -> void:
		if _right_mode == "chat" and _chat_mode == "dm":
			_render_messages()
	)
	state.chat_received.connect(func(msg: Dictionary) -> void:
		_room_chat_history.append(msg.duplicate(true))
		if _room_chat_history.size() > 200:
			_room_chat_history = _room_chat_history.slice(_room_chat_history.size() - 200)
		if _right_mode == "chat" and _chat_mode == "room":
			_render_messages()
	)


func refresh() -> void:
	if not is_inside_tree():
		return
	_render_all()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.transport != null:
		await client.get_friends()
		await client.get_dm_conversations()
		if _right_mode == "chat" and _chat_mode == "dm" and not _active_peer_uuid.is_empty():
			await client.get_dm_history(_active_peer_uuid)
			_render_messages()


func show_friends_page() -> void:
	_right_mode = "friends"
	_friends_view.visible = true
	_chat_view.visible = false
	UiTheme.style_nav_button(_friends_nav_btn, true)
	_render_friends_page()
	_render_left_column()


func open_room_chat() -> void:
	_right_mode = "chat"
	_chat_mode = "room"
	_friends_view.visible = false
	_chat_view.visible = true
	UiTheme.style_nav_button(_friends_nav_btn, false)
	_render_chat_header()
	_render_messages()
	_render_left_column()


func open_dm(peer_uuid: String, peer_name: String = "", server_id: String = "") -> void:
	var norm := AppStateScript.normalize_uuid_key(peer_uuid)
	if norm.is_empty():
		return
	_right_mode = "chat"
	_chat_mode = "dm"
	_active_peer_uuid = norm
	if not peer_name.is_empty():
		_active_peer_name = peer_name
	elif _active_peer_name.is_empty():
		_active_peer_name = "Player"
	if not server_id.is_empty():
		_active_peer_server_id = server_id
	_friends_view.visible = false
	_chat_view.visible = true
	UiTheme.style_nav_button(_friends_nav_btn, false)
	_render_chat_header()
	_render_messages()
	_render_left_column()

	var client := get_node_or_null("/root/BridgeClient")
	if client != null and client.transport != null:
		await client.get_dm_history(norm)
		await client.mark_dm_read(norm)
		_render_messages()


func _render_all() -> void:
	if not is_inside_tree():
		return
	_render_left_column()
	_render_chat_header()
	if _right_mode == "chat":
		_render_messages()
	else:
		_render_friends_page()


func _render_left_column() -> void:
	if not is_inside_tree() or _friends_nav_btn == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return

	var total_fr: int = state.friends.size()
	var online_fr := 0
	for fr_var in state.friends:
		if typeof(fr_var) == TYPE_DICTIONARY:
			var u := str((fr_var as Dictionary).get("uuid", ""))
			var p: Dictionary = state.get_presence(u)
			if bool(p.get("online", (fr_var as Dictionary).get("online", false))):
				online_fr += 1
	_friends_nav_btn.text = "★ 好友列表 (%d/%d 在线)" % [online_fr, total_fr]
	UiTheme.style_nav_button(_friends_nav_btn, _right_mode == "friends")

	var in_room := bool(state.session_connected)
	_room_section_box.visible = in_room
	if in_room:
		for ch in _room_players_box.get_children():
			ch.queue_free()
		for pid in state.players.keys():
			if int(pid) == int(state.local_player_id):
				continue
			var p: Dictionary = state.players[pid]
			var pname := str(p.get("name", "Player #%d" % int(pid)))
			var puuid := AppStateScript.normalize_uuid_key(str(p.get("uuid", "")))
			var btn := Button.new()
			var star_prefix := "★ " if (not puuid.is_empty() and state.is_friend(puuid)) else ""
			var role_tag := " [管理员]" if bool(p.get("isAdmin", false)) else ""
			btn.text = "  %s%s%s" % [star_prefix, pname, role_tag]
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.clip_text = true
			btn.add_theme_font_size_override("font_size", 12)
			var is_active_dm := (_right_mode == "chat" and _chat_mode == "dm" and not puuid.is_empty() and puuid == _active_peer_uuid)
			UiTheme.style_nav_button(btn, is_active_dm)
			btn.disabled = puuid.is_empty()
			var cap_u := puuid
			var cap_n := pname
			var cap_sid := str(state.active_server_id)
			btn.pressed.connect(func() -> void: await open_dm(cap_u, cap_n, cap_sid))
			_room_players_box.add_child(btn)

	for ch in _dm_convs_box.get_children():
		ch.queue_free()
	if state.dm_conversations.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "暂无私信记录。\n点击房间玩家或好友发起私信。"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 11)
		empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_dm_convs_box.add_child(empty_lbl)
		return

	for c_var in state.dm_conversations:
		if typeof(c_var) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = c_var
		var puuid := AppStateScript.normalize_uuid_key(str(c.get("peerUuid", "")))
		var pname := str(c.get("peerName", "Player"))
		var unread := int(c.get("unreadCount", 0))
		var last_txt := str(c.get("lastText", ""))
		var last_sid := str(c.get("lastServerId", ""))
		var is_sel := (_right_mode == "chat" and _chat_mode == "dm" and puuid == _active_peer_uuid)

		var btn := Button.new()
		var badge := " (%d)" % unread if unread > 0 else ""
		btn.text = "%s%s\n  %s" % [pname, badge, last_txt]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.custom_minimum_size = Vector2(0, 42)
		btn.add_theme_font_size_override("font_size", 12)
		UiTheme.style_nav_button(btn, is_sel)
		var cap_u := puuid
		var cap_n := pname
		var cap_sid := last_sid
		btn.pressed.connect(func() -> void: await open_dm(cap_u, cap_n, cap_sid))
		_dm_convs_box.add_child(btn)


func _render_chat_header() -> void:
	if not is_inside_tree() or _chat_hdr_panel == null:
		return
	var state := get_node_or_null("/root/AppState")
	if _chat_mode == "room":
		_fav_btn.visible = false
		_chat_join_peer_btn.visible = false
		UiTheme.style_panel(_chat_dot, UiTheme.COL_STATUS_IN_ROOM if (state != null and state.session_connected) else UiTheme.COL_STATUS_OFFLINE, Color.TRANSPARENT, 5, 0, 0)
		var rid := int(state.room_id) if state != null else 0
		var rname := str(state.room_name) if (state != null and not str(state.room_name).is_empty()) else "Public Lobby"
		_chat_title_lbl.text = "#%d %s · 房间公聊" % [rid, rname]
		_chat_sub_lbl.text = "当前房间内 %d 位玩家" % (state.players.size() if state != null else 0)
		return

	if _active_peer_uuid.is_empty():
		_fav_btn.visible = false
		_chat_join_peer_btn.visible = false
		_chat_title_lbl.text = "未选择对话"
		_chat_sub_lbl.text = ""
		return

	var fr: Dictionary = state.get_friend(_active_peer_uuid) if state != null else {}
	var pres: Dictionary = state.get_presence(_active_peer_uuid) if state != null else {}
	var display_name := _active_peer_name
	if not str(pres.get("name", "")).is_empty():
		display_name = str(pres["name"])
	elif not str(fr.get("nickname", "")).is_empty():
		display_name = str(fr["nickname"])
	_active_peer_name = display_name

	var online := bool(pres.get("online", false))
	var in_room := bool(pres.get("inRoom", false))
	var is_priv := bool(pres.get("isPrivateRoom", false))
	var can_direct := bool(pres.get("canDirectJoin", not is_priv)) if pres.has("canDirectJoin") else (not is_priv)
	var dot_col := UiTheme.COL_STATUS_OFFLINE
	var st_txt := "离线"
	if in_room:
		dot_col = UiTheme.COL_STATUS_IN_ROOM
		var srv_name := str(pres.get("serverName", ""))
		if is_priv and not can_direct:
			st_txt = "在线 · 🔒 私密房间中%s" % ((" (" + srv_name + ")") if not srv_name.is_empty() else "")
		else:
			var wname := str(pres.get("worldName", "")).strip_edges()
			var rname := str(pres.get("roomName", "#%d" % int(pres.get("roomId", 0))))
			var loc_txt := ("%s · %s" % [wname, rname]) if not wname.is_empty() else rname
			st_txt = "在线 · 房间: %s%s%s" % ["🔒 " if is_priv else "", loc_txt, (" (" + srv_name + ")") if not srv_name.is_empty() else ""]
	elif online:
		dot_col = UiTheme.COL_STATUS_ONLINE
		var srv_name := str(pres.get("serverName", ""))
		st_txt = "在线 · 大厅未进房%s" % ((" (" + srv_name + ")") if not srv_name.is_empty() else "")

	UiTheme.style_panel(_chat_dot, dot_col, Color.TRANSPARENT, 5, 0, 0)
	_chat_title_lbl.text = display_name
	_chat_sub_lbl.text = "%s · UUID: %s..." % [st_txt, _active_peer_uuid.substr(0, 8)]

	var is_fav: bool = state != null and state.is_friend(_active_peer_uuid)
	_fav_btn.visible = true
	_fav_btn.text = "★ 已收藏好友" if is_fav else "☆ 收藏好友"
	UiTheme.style_star_button(_fav_btn, is_fav)

	var can_join := in_room and can_direct and (not str(pres.get("serverId", "")).is_empty() or not str(pres.get("serverAddr", "")).is_empty())
	_chat_join_peer_btn.visible = can_join
	_chat_join_peer_btn.text = "🔒 加入私密房" if is_priv else "加入 TA 的房间"


func _render_messages() -> void:
	if _msg_box == null:
		return
	for ch in _msg_box.get_children():
		ch.queue_free()

	var state := get_node_or_null("/root/AppState")
	if _chat_mode == "room":
		if _room_chat_history.is_empty():
			var empty_lbl := Label.new()
			empty_lbl.text = "当前房间暂无公聊消息。"
			empty_lbl.add_theme_font_size_override("font_size", 12)
			empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
			_msg_box.add_child(empty_lbl)
			return
		for m in _room_chat_history:
			_add_message_row(str(m.get("name", m.get("playerName", "Player"))), str(m.get("text", "")), "", false)
		return

	var list: Array = []
	if state != null and state.dm_messages_by_peer.has(_active_peer_uuid):
		var v: Variant = state.dm_messages_by_peer[_active_peer_uuid]
		if typeof(v) == TYPE_ARRAY:
			list = v
	if list.is_empty():
		var empty_dm := Label.new()
		empty_dm.text = "暂无与 %s 的私信记录。发送第一条加密即时消息吧！" % _active_peer_name
		empty_dm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_dm.add_theme_font_size_override("font_size", 12)
		empty_dm.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_msg_box.add_child(empty_dm)
		return

	for rec_var in list:
		if typeof(rec_var) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = rec_var
		var outgoing := bool(rec.get("outgoing", false))
		var sender := "我" if outgoing else str(rec.get("fromName", _active_peer_name))
		var meta := ""
		if outgoing:
			var err_str := str(rec.get("error", ""))
			if not err_str.is_empty():
				meta = "未送达 (%s)" % ("对方不在线" if err_str == "offline" else err_str)
			elif bool(rec.get("delivered", false)):
				meta = "已送达"
			else:
				meta = "发送中..."
		_add_message_row(sender, str(rec.get("text", "")), meta, outgoing)

	call_deferred("_scroll_messages_bottom")


func _scroll_messages_bottom() -> void:
	if _msg_scroll != null:
		var bar := _msg_scroll.get_v_scroll_bar()
		if bar != null:
			_msg_scroll.scroll_vertical = int(bar.max_value)


func _add_message_row(sender: String, body_txt: String, status_txt: String, outgoing: bool) -> void:
	var card := PanelContainer.new()
	var bg := Color(0.039, 0.518, 1.0, 0.14) if outgoing else UiTheme.COL_MENU_CARD
	var brd := Color(0.039, 0.518, 1.0, 0.35) if outgoing else UiTheme.COL_BORDER
	UiTheme.style_panel(card, bg, brd, 8, 10, 7)
	_msg_box.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	card.add_child(v)

	var top := HBoxContainer.new()
	v.add_child(top)
	var sl := Label.new()
	sl.text = sender
	sl.add_theme_font_size_override("font_size", 11)
	sl.add_theme_color_override("font_color", Color("#7cc0ff") if outgoing else UiTheme.COL_STATUS_ONLINE)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sl)

	if not status_txt.is_empty():
		var ml := Label.new()
		ml.text = status_txt
		ml.add_theme_font_size_override("font_size", 10)
		ml.add_theme_color_override("font_color", UiTheme.COL_DANGER if "未送达" in status_txt else UiTheme.COL_MUTED)
		top.add_child(ml)

	var body := Label.new()
	body.text = body_txt
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 13)
	v.add_child(body)


func _render_friends_page() -> void:
	if not is_inside_tree() or _friends_box == null:
		return
	for ch in _friends_box.get_children():
		ch.queue_free()

	var state := get_node_or_null("/root/AppState")
	if state == null:
		return

	var query := _friend_search_edit.text.strip_edges().to_lower() if _friend_search_edit != null else ""
	var total: int = state.friends.size()
	var online_cnt := 0
	var shown := 0

	for fr_var in state.friends:
		if typeof(fr_var) != TYPE_DICTIONARY:
			continue
		var fr: Dictionary = fr_var
		var fuuid := AppStateScript.normalize_uuid_key(str(fr.get("uuid", "")))
		var pres: Dictionary = state.get_presence(fuuid)
		var nick := str(fr.get("nickname", pres.get("name", "Friend")))
		var online := bool(pres.get("online", fr.get("online", false)))
		var in_room := bool(pres.get("inRoom", fr.get("inRoom", false)))
		var srv_id := str(pres.get("serverId", fr.get("serverId", "")))
		var srv_name := str(pres.get("serverName", fr.get("serverName", "")))
		var srv_addr := str(pres.get("serverAddr", fr.get("serverAddr", fr.get("lastServerAddr", ""))))
		var rid := int(pres.get("roomId", fr.get("roomId", 0)))
		var room_name := str(pres.get("roomName", fr.get("roomName", "")))
		var world_name := str(pres.get("worldName", fr.get("worldName", ""))).strip_edges()
		var is_priv := bool(pres.get("isPrivateRoom", fr.get("isPrivateRoom", false)))
		var can_direct := bool(pres.get("canDirectJoin", not is_priv)) if pres.has("canDirectJoin") else (bool(fr.get("canDirectJoin", not is_priv)) if fr.has("canDirectJoin") else (not is_priv))

		if online:
			online_cnt += 1

		var search_hay := (nick + " " + world_name + " " + room_name + " " + srv_name + " " + fuuid).to_lower()
		if not query.is_empty() and not (query in search_hay):
			continue
		shown += 1

		var card := PanelContainer.new()
		UiTheme.style_panel(card, UiTheme.COL_MENU_CARD, UiTheme.COL_BORDER, 9, 12, 10)
		_friends_box.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		var dot_col := UiTheme.COL_STATUS_OFFLINE
		var status_text := "离线"
		var room_text := "未加入房间"
		if in_room:
			dot_col = UiTheme.COL_STATUS_IN_ROOM
			status_text = "在线 · 🔒 私密房" if is_priv else "在线 · 房间中"
			var sn := srv_name if not srv_name.is_empty() else "服务器"
			if is_priv and not can_direct:
				room_text = "%s / 🔒 私密房间中（需联机码）" % sn
			else:
				var rn := room_name if not room_name.is_empty() else ("Room #%d" % rid)
				var wp := (world_name + " · ") if not world_name.is_empty() else ""
				room_text = "%s / %s%s%s (#%d)" % [sn, "🔒 " if is_priv else "", wp, rn, rid]
		elif online:
			dot_col = UiTheme.COL_STATUS_ONLINE
			status_text = "在线 · 大厅"
			room_text = "%s (未进房)" % (srv_name if not srv_name.is_empty() else "已连接服务器")

		row.add_child(UiTheme.make_status_dot(10, dot_col))

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 3)
		row.add_child(info)

		var top_line := HBoxContainer.new()
		top_line.add_theme_constant_override("separation", 8)
		info.add_child(top_line)

		var nick_lbl := Label.new()
		nick_lbl.text = nick
		nick_lbl.add_theme_font_size_override("font_size", 14)
		top_line.add_child(nick_lbl)

		var st_lbl := Label.new()
		st_lbl.text = "[%s]" % status_text
		st_lbl.add_theme_font_size_override("font_size", 11)
		st_lbl.add_theme_color_override("font_color", dot_col)
		top_line.add_child(st_lbl)

		var rm_lbl := Label.new()
		rm_lbl.text = "所处房间: %s  ·  UUID: %s..." % [room_text, fuuid.substr(0, 8)]
		rm_lbl.add_theme_font_size_override("font_size", 11)
		rm_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		rm_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		info.add_child(rm_lbl)

		var dm_btn := Button.new()
		dm_btn.text = "发私信"
		dm_btn.add_theme_font_size_override("font_size", 11)
		UiTheme.style_primary_button(dm_btn)
		var cap_u := fuuid
		var cap_n := nick
		var cap_sid := srv_id
		dm_btn.pressed.connect(func() -> void: await open_dm(cap_u, cap_n, cap_sid))
		row.add_child(dm_btn)

		if in_room and can_direct and (not srv_id.is_empty() or not srv_addr.is_empty()):
			var join_btn := Button.new()
			join_btn.text = "🔒 加入好友房" if is_priv else "加入房间"
			join_btn.add_theme_font_size_override("font_size", 11)
			var cap_r := rid
			var cap_addr := srv_addr
			join_btn.pressed.connect(func() -> void:
				var client := get_node_or_null("/root/BridgeClient")
				if client != null:
					var resp: Dictionary = await client.join_server_room(cap_sid, cap_r, cap_addr)
					if bool(resp.get("ok", false)):
						joined_room_from_social.emit()
					else:
						status_feedback.emit("加入好友房间失败: " + str(resp.get("error", "")), true)
			)
			row.add_child(join_btn)

		var unfav_btn := Button.new()
		unfav_btn.text = "取消收藏"
		unfav_btn.add_theme_font_size_override("font_size", 11)
		unfav_btn.pressed.connect(func() -> void:
			var client := get_node_or_null("/root/BridgeClient")
			if client != null:
				await client.remove_friend(cap_u)
		)
		row.add_child(unfav_btn)

	if _friends_count_lbl != null:
		_friends_count_lbl.text = "共收藏 %d 位好友 · %d 位当前在线" % [total, online_cnt]

	if shown == 0:
		var empty_lbl := Label.new()
		empty_lbl.text = "暂无收藏好友。可在私信对话顶部点击「★ 收藏好友」收藏对方。" if total == 0 else "未找到匹配的好友。"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.add_theme_color_override("font_color", UiTheme.COL_MUTED)
		_friends_box.add_child(empty_lbl)


func _on_toggle_favorite_pressed() -> void:
	if _active_peer_uuid.is_empty():
		return
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state == null or client == null:
		return
	if state.is_friend(_active_peer_uuid):
		var resp: Dictionary = await client.remove_friend(_active_peer_uuid)
		if bool(resp.get("ok", false)):
			status_feedback.emit("已从好友列表移除 %s" % _active_peer_name, false)
	else:
		var pres: Dictionary = state.get_presence(_active_peer_uuid)
		var srv_addr := str(pres.get("serverAddr", ""))
		var resp: Dictionary = await client.add_friend(_active_peer_uuid, _active_peer_name, "", srv_addr)
		if bool(resp.get("ok", false)):
			status_feedback.emit("已收藏好友 %s" % _active_peer_name, false)
	_render_chat_header()
	_render_friends_page()
	_render_left_column()


func _on_join_active_peer_room() -> void:
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state == null or client == null or _active_peer_uuid.is_empty():
		return
	var pres: Dictionary = state.get_presence(_active_peer_uuid)
	if not bool(pres.get("inRoom", false)):
		return
	var sid := str(pres.get("serverId", _active_peer_server_id))
	var addr := str(pres.get("serverAddr", ""))
	var rid := int(pres.get("roomId", 0))
	var resp: Dictionary = await client.join_server_room(sid, rid, addr)
	if bool(resp.get("ok", false)):
		joined_room_from_social.emit()
	else:
		status_feedback.emit("加入房间失败: " + str(resp.get("error", "")), true)


func _on_send_message_pressed() -> void:
	var txt := _msg_input.text.strip_edges()
	if txt.is_empty():
		return
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	if _chat_mode == "room":
		var resp: Dictionary = await client.send_chat(txt)
		if bool(resp.get("ok", false)):
			_msg_input.text = ""
		else:
			status_feedback.emit("发送公聊失败: " + str(resp.get("error", "")), true)
		return

	if _active_peer_uuid.is_empty():
		status_feedback.emit("请先选择一个私信对象", true)
		return
	_msg_input.text = ""
	var resp: Dictionary = await client.send_dm(_active_peer_uuid, txt, _active_peer_server_id, _active_peer_name)
	if not bool(resp.get("ok", false)):
		status_feedback.emit("发送私信失败: " + str(resp.get("error", "")), true)
	_render_messages()
	_render_left_column()


func _on_dm_message_received(payload: Dictionary) -> void:
	var rec_val: Variant = payload.get("record", null)
	if typeof(rec_val) != TYPE_DICTIONARY:
		return
	var rec: Dictionary = rec_val
	var p_uuid := AppStateScript.normalize_uuid_key(str(rec.get("peerUuid", "")))
	if _right_mode == "chat" and _chat_mode == "dm" and p_uuid == _active_peer_uuid:
		_render_messages()
		var client := get_node_or_null("/root/BridgeClient")
		if is_visible_in_tree() and client != null and not bool(rec.get("outgoing", false)):
			await client.mark_dm_read(p_uuid)
	_render_left_column()
