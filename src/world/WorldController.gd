class_name WorldController
extends Node3D

const SeatingMath = preload("res://src/world/SeatingMath.gd")
const LocalPlayerController = preload("res://src/avatar/LocalPlayerController.gd")
const VrmAvatarController = preload("res://src/avatar/VrmAvatarController.gd")
const OverheadHud3D = preload("res://src/world/OverheadHud3D.gd")
const XrMeshWorld = preload("res://src/world/XrMeshWorld.gd")
const VoiceEngine = preload("res://src/audio/VoiceEngine.gd")

signal local_coords_updated(pos: Vector3)

class RemotePlayerEntry:
	extends RefCounted
	var player_id: int = 0
	var player_name: String = ""
	var seat_index: int = 0
	var root: Node3D = null
	var avatar_ctrl: VrmAvatarController = null
	var hud_3d: OverheadHud3D = null
	var target_pos: Vector3 = Vector3.ZERO
	var target_quat: Quaternion = Quaternion.IDENTITY
	var avatar_hash: String = ""
	var loading_key: String = ""

var session_active: bool = false
var default_world_group: Node3D = null
var seating_guides_group: Node3D = null
var xr_world_root: Node3D = null
var xr_fallback_grid: MeshInstance3D = null
var xr_mesh_world: XrMeshWorld = null
var voice_engine: VoiceEngine = null
var idle_camera: Camera3D = null
var local_player: LocalPlayerController = null
var sun_light: DirectionalLight3D = null

var _idle_orbit_t: float = 0.0
var _remotes: Dictionary = {} # int player_id -> RemotePlayerEntry
var _default_colliders: Array[CollisionShape3D] = []


func _ready() -> void:
	_build_environment()
	_build_default_world()
	_build_seating_guides(SeatingMath.ROOM_LAYOUT_ROUND, SeatingMath.DEFAULT_ROUND_RADIUS)
	_build_idle_camera()
	_build_voice_engine()
	_build_local_player()
	_connect_bridge_signals()


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.06, 0.09, 0.16, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.82, 0.96, 1.0)
	env.ambient_light_energy = 0.55

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.name = "SunLight"
	sun_light.light_color = Color.WHITE
	sun_light.light_energy = 1.25
	sun_light.shadow_enabled = true
	sun_light.position = Vector3(12.0, 20.0, 10.0)
	sun_light.look_at_from_position(Vector3(12.0, 20.0, 10.0), Vector3.ZERO, Vector3.UP)
	add_child(sun_light)


func _build_default_world() -> void:
	default_world_group = Node3D.new()
	default_world_group.name = "DefaultWorldGroup"
	add_child(default_world_group)

	# Floor visual + collider
	var floor_body := StaticBody3D.new()
	floor_body.name = "FloorBody"
	var floor_col := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(120.0, 0.2, 120.0)
	floor_col.shape = floor_shape
	floor_col.position = Vector3(0.0, -0.1, 0.0)
	floor_body.add_child(floor_col)
	_default_colliders.append(floor_col)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120.0, 120.0)
	floor_mesh.mesh = plane
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.102, 0.133, 0.196, 1.0)
	floor_mat.roughness = 0.9
	floor_mesh.material_override = floor_mat
	floor_body.add_child(floor_mesh)
	default_world_group.add_child(floor_body)

	# 100x100 Grid lines
	var grid_mesh := _create_grid_mesh(100, 1.0, Color(0.23, 0.39, 0.66, 0.9), Color(0.14, 0.19, 0.29, 0.7))
	grid_mesh.position.y = 0.004
	default_world_group.add_child(grid_mesh)

	# Four reference pillars at (±8, ±8)
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.17, 0.23, 0.33, 1.0)
	pillar_mat.roughness = 0.6
	var ring_points: Array[Vector2] = [
		Vector2(8.0, 8.0),
		Vector2(-8.0, 8.0),
		Vector2(8.0, -8.0),
		Vector2(-8.0, -8.0),
	]
	for pt in ring_points:
		var p_body := StaticBody3D.new()
		p_body.position = Vector3(pt.x, 1.6, pt.y)
		var p_col := CollisionShape3D.new()
		var cyl_col := CylinderShape3D.new()
		cyl_col.radius = 0.55
		cyl_col.height = 3.2
		p_col.shape = cyl_col
		p_body.add_child(p_col)
		_default_colliders.append(p_col)

		var p_mesh := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.45
		cyl.bottom_radius = 0.55
		cyl.height = 3.2
		cyl.radial_segments = 16
		p_mesh.mesh = cyl
		p_mesh.material_override = pillar_mat
		p_body.add_child(p_mesh)
		default_world_group.add_child(p_body)

	xr_world_root = Node3D.new()
	xr_world_root.name = "XrWorldRoot"
	xr_world_root.visible = false
	add_child(xr_world_root)

	xr_fallback_grid = _create_grid_mesh(60, 1.0, Color(0.165, 0.231, 0.345, 0.7), Color(0.102, 0.141, 0.212, 0.5))
	xr_fallback_grid.position.y = -0.02
	xr_world_root.add_child(xr_fallback_grid)

	xr_mesh_world = XrMeshWorld.new()
	xr_world_root.add_child(xr_mesh_world)


func _create_grid_mesh(size: int, step: float, axis_color: Color, line_color: Color) -> MeshInstance3D:
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var half := float(size) * 0.5 * step
	var count := size / 2
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for i in range(-count, count + 1):
		var c := float(i) * step
		var is_major := (i == 0) or (i % 5 == 0)
		var col := axis_color if is_major else line_color
		im.surface_set_color(col)
		im.surface_add_vertex(Vector3(c, 0.0, -half))
		im.surface_add_vertex(Vector3(c, 0.0, half))
		im.surface_set_color(col)
		im.surface_add_vertex(Vector3(-half, 0.0, c))
		im.surface_add_vertex(Vector3(half, 0.0, c))
	im.surface_end()

	var inst := MeshInstance3D.new()
	inst.mesh = im
	return inst


func _build_seating_guides(layout_type: int, round_radius: float) -> void:
	if seating_guides_group != null and is_instance_valid(seating_guides_group):
		seating_guides_group.queue_free()
	seating_guides_group = Node3D.new()
	seating_guides_group.name = "SeatingGuides"
	add_child(seating_guides_group)

	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = Color(0.22, 0.45, 0.85, 0.35)
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	for seat_idx in range(1, 8):
		var tf := SeatingMath.compute_seat_transform(layout_type, seat_idx, round_radius)
		var pos: Vector3 = tf["pos"]
		var marker := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.28
		cyl.bottom_radius = 0.28
		cyl.height = 0.015
		cyl.radial_segments = 24
		marker.mesh = cyl
		marker.material_override = disc_mat
		marker.position = Vector3(pos.x, 0.008, pos.z)
		seating_guides_group.add_child(marker)

	if SeatingMath.normalize_room_layout(layout_type) == SeatingMath.ROOM_LAYOUT_SIDE_BY_SIDE:
		var screen_bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(4.2, 0.12, 0.08)
		screen_bar.mesh = box
		screen_bar.material_override = disc_mat
		screen_bar.position = Vector3(0.0, 0.08, 0.0)
		seating_guides_group.add_child(screen_bar)


func _build_idle_camera() -> void:
	idle_camera = Camera3D.new()
	idle_camera.name = "IdleCamera"
	idle_camera.fov = 60.0
	idle_camera.current = true
	idle_camera.position = Vector3(0.0, 5.5, 10.0)
	add_child(idle_camera)
	idle_camera.look_at(Vector3(0.0, 1.2, 0.0), Vector3.UP)


func _build_voice_engine() -> void:
	voice_engine = VoiceEngine.new()
	voice_engine.name = "VoiceEngine"
	add_child(voice_engine)
	voice_engine.voice_frame_ready.connect(_on_voice_frame_ready)
	voice_engine.local_activity.connect(_on_local_voice_activity)
	voice_engine.remote_activity.connect(_on_remote_voice_activity)


func _build_local_player() -> void:
	local_player = LocalPlayerController.new()
	local_player.name = "LocalPlayer"
	add_child(local_player)
	local_player.set_active(false)
	local_player.transform_sample.connect(_on_local_transform_sample)
	local_player.vmc_sample.connect(_on_local_vmc_sample)
	local_player.coords_updated.connect(func(pos: Vector3) -> void: local_coords_updated.emit(pos))
	local_player.camera_mode_toggled.connect(_on_local_camera_mode_toggled)
	local_player.ptt_changed.connect(func(pressed: bool) -> void:
		if voice_engine != null:
			voice_engine.set_ptt_pressed(pressed)
	)


func _connect_bridge_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state != null:
		state.connected.connect(_on_session_connected)
		state.disconnected.connect(_on_session_disconnected)
		state.player_joined.connect(_on_player_joined)
		state.player_left.connect(_on_player_left)
		state.avatar_updated.connect(_on_avatar_updated)
		state.room_switched.connect(_on_room_switched)
		state.seat_updated.connect(_on_seat_updated)
		state.room_layout_updated.connect(_on_room_layout_updated)
		state.room_world_updated.connect(_on_room_world_updated)
		state.xr_world_sync_received.connect(_on_xr_world_sync_received)
		state.chat_received.connect(_on_chat_received)
		state.camera_mode_changed.connect(_on_state_camera_mode_changed)
	if client != null:
		client.transform_received.connect(_on_remote_transform)
		client.vmc_received.connect(_on_remote_vmc)
		client.voice_received.connect(_on_remote_voice)


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if not session_active and idle_camera != null:
		_idle_orbit_t += dt * 0.15
		idle_camera.position = Vector3(sin(_idle_orbit_t) * 10.0, 5.5, cos(_idle_orbit_t) * 10.0)
		idle_camera.look_at(Vector3(0.0, 1.2, 0.0), Vector3.UP)
		return

	var alpha := 1.0 - exp(-14.0 * dt)
	for pid in _remotes.keys():
		var r: RemotePlayerEntry = _remotes[pid]
		if r.root != null and is_instance_valid(r.root):
			r.root.position = r.root.position.lerp(r.target_pos, alpha)
			r.root.quaternion = r.root.quaternion.slerp(r.target_quat, alpha)
		if r.avatar_ctrl != null and is_instance_valid(r.avatar_ctrl):
			r.avatar_ctrl.update_remote(dt)


func _on_local_transform_sample(pos: Vector3, rot: Quaternion) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and session_active:
		client.send_transform(pos, rot)


func _on_local_vmc_sample(osc_bytes: PackedByteArray) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and session_active:
		client.send_vmc(osc_bytes)


func _on_local_camera_mode_toggled(mode: String) -> void:
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state != null:
		state.set_camera_mode_local(mode)
	if client != null and client.is_sidecar_running():
		client.save_camera_mode(mode)


func _on_state_camera_mode_changed(mode: String) -> void:
	if local_player != null:
		local_player.set_camera_mode(mode)


func _on_session_connected(welcome: Dictionary) -> void:
	session_active = true
	if idle_camera != null:
		idle_camera.current = false
	_clear_remotes()

	var state := get_node_or_null("/root/AppState")
	var layout_type: int = int(welcome.get("roomLayoutType", 0))
	var round_radius: float = float(welcome.get("roomRoundRadius", SeatingMath.DEFAULT_ROUND_RADIUS))
	_build_seating_guides(layout_type, round_radius)
	set_world_type(str(welcome.get("roomWorldType", "default")))

	var local_pid := int(welcome.get("playerId", 0))
	var local_seat := int(welcome.get("seatIndex", 1))
	if state != null:
		local_player.set_camera_mode(state.camera_mode)

	local_player.set_active(true)
	_move_local_to_seat(layout_type, local_seat, round_radius)

	var plist: Variant = welcome.get("players", [])
	if typeof(plist) == TYPE_ARRAY:
		for p in plist:
			if typeof(p) == TYPE_DICTIONARY and int(p.get("playerId", 0)) != local_pid:
				_spawn_or_update_remote(p)


func _on_session_disconnected(_reason: String) -> void:
	session_active = false
	_clear_remotes()
	if voice_engine != null:
		voice_engine.stop_mic()
	set_world_type("default")
	if local_player != null:
		local_player.set_active(false)
	if idle_camera != null:
		idle_camera.current = true


func _on_player_joined(player: Dictionary) -> void:
	var state := get_node_or_null("/root/AppState")
	var local_pid: int = state.local_player_id if state != null else 0
	if int(player.get("playerId", 0)) == local_pid:
		return
	_spawn_or_update_remote(player)


func _on_player_left(pid: int, _reason: String) -> void:
	_remove_remote(pid)


func _on_avatar_updated(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	var state := get_node_or_null("/root/AppState")
	if state != null and pid == state.local_player_id:
		return
	if _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		_load_remote_avatar_if_needed(
			r,
			str(ev.get("avatarHash", "")),
			bool(ev.get("encrypted", ev.get("avatarEncrypted", false))),
			str(ev.get("iv", ev.get("avatarIv", ""))),
			str(ev.get("fileName", "avatar.vrm"))
		)


func _on_room_switched(ev: Dictionary) -> void:
	_clear_remotes()
	var state := get_node_or_null("/root/AppState")
	var local_pid: int = state.local_player_id if state != null else 0
	var layout_type: int = int(ev.get("roomLayoutType", 0))
	var round_radius: float = float(ev.get("roomRoundRadius", SeatingMath.DEFAULT_ROUND_RADIUS))
	_build_seating_guides(layout_type, round_radius)
	set_world_type(str(ev.get("roomWorldType", "default")))

	var plist: Variant = ev.get("players", [])
	if typeof(plist) == TYPE_ARRAY:
		for p in plist:
			if typeof(p) != TYPE_DICTIONARY:
				continue
			var pid := int(p.get("playerId", 0))
			if pid == local_pid:
				_move_local_to_seat(layout_type, int(p.get("seatIndex", 1)), round_radius)
			elif pid > 0:
				_spawn_or_update_remote(p)


func _on_seat_updated(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	var seat_idx := int(ev.get("seatIndex", 1))
	var state := get_node_or_null("/root/AppState")
	var layout_type: int = state.room_layout_type if state != null else SeatingMath.ROOM_LAYOUT_ROUND
	var round_radius: float = state.room_round_radius if state != null else SeatingMath.DEFAULT_ROUND_RADIUS
	if state != null and pid == state.local_player_id:
		_move_local_to_seat(layout_type, seat_idx, round_radius)
	elif _remotes.has(pid):
		var tf := SeatingMath.compute_seat_transform(layout_type, seat_idx, round_radius)
		var r: RemotePlayerEntry = _remotes[pid]
		r.seat_index = seat_idx
		r.target_pos = tf["pos"]
		r.target_quat = tf["rot"]


func _on_room_layout_updated(ev: Dictionary) -> void:
	var layout_type := int(ev.get("layoutType", ev.get("roomLayoutType", 0)))
	var round_radius := float(ev.get("roundRadius", ev.get("roomRoundRadius", SeatingMath.DEFAULT_ROUND_RADIUS)))
	_build_seating_guides(layout_type, round_radius)


func _on_room_world_updated(ev: Dictionary) -> void:
	set_world_type(str(ev.get("worldType", "default")))


func _on_xr_world_sync_received(ev: Dictionary) -> void:
	if xr_mesh_world != null:
		xr_mesh_world.apply_sync(ev)


func set_world_type(world_type: String) -> void:
	var is_xr := (world_type.strip_edges().to_lower() == "xr")
	if default_world_group != null:
		default_world_group.visible = not is_xr
	for c in _default_colliders:
		if is_instance_valid(c):
			c.disabled = is_xr
	if xr_world_root != null:
		xr_world_root.visible = is_xr
	if xr_mesh_world != null:
		xr_mesh_world.set_collision_enabled(is_xr)
		if not is_xr:
			xr_mesh_world.clear()
	if local_player != null:
		local_player.xr_mode = is_xr


func _on_voice_frame_ready(codec_flag: int, pcm_bytes: PackedByteArray) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and session_active:
		client.send_voice(codec_flag, pcm_bytes)


func _on_local_voice_activity(rms: float, _transmitting: bool) -> void:
	if local_player != null and local_player.avatar_ctrl != null:
		local_player.avatar_ctrl.set_voice_rms(rms)


func _on_remote_voice(pid: int, flags: int, audio_bytes: PackedByteArray) -> void:
	if voice_engine != null:
		voice_engine.handle_remote_voice(pid, flags, audio_bytes)


func _on_remote_voice_activity(pid: int, rms: float, speaking: bool) -> void:
	if _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		if r.avatar_ctrl != null:
			r.avatar_ctrl.set_voice_rms(rms)
		if r.hud_3d != null and speaking:
			r.hud_3d.set_speaking(true)


func _on_chat_received(msg: Dictionary) -> void:
	var pid := int(msg.get("playerId", 0))
	var text := str(msg.get("text", ""))
	if text.is_empty():
		return
	if _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		if r.hud_3d != null:
			r.hud_3d.show_chat_bubble(text)


func _on_remote_transform(pid: int, pos: Vector3, rot: Quaternion) -> void:
	var state := get_node_or_null("/root/AppState")
	if state != null and pid == state.local_player_id:
		return
	if _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		r.target_pos = pos
		r.target_quat = rot.normalized()


func _on_remote_vmc(pid: int, osc_bytes: PackedByteArray, is_external_local: bool) -> void:
	if is_external_local:
		if local_player != null and local_player.avatar_ctrl != null:
			local_player.avatar_ctrl.apply_vmc_packet(osc_bytes)
		return
	var state := get_node_or_null("/root/AppState")
	if state != null and pid == state.local_player_id:
		return
	if _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		if r.avatar_ctrl != null:
			r.avatar_ctrl.apply_vmc_packet(osc_bytes)


func _move_local_to_seat(layout_type: int, seat_idx: int, round_radius: float) -> void:
	if local_player == null:
		return
	if seat_idx <= 0:
		local_player.teleport_to(Vector3.ZERO, 0.0, PI)
		return
	var tf := SeatingMath.compute_seat_transform(layout_type, seat_idx, round_radius)
	var pos: Vector3 = tf["pos"]
	var rot: Quaternion = tf["rot"]
	var yaw := SeatingMath.extract_yaw_from_quat(rot)
	var cam_yaw := SeatingMath.compute_camera_yaw_for_seat(tf)
	local_player.teleport_to(pos, yaw, cam_yaw)


func _spawn_or_update_remote(player: Dictionary) -> void:
	var pid := int(player.get("playerId", 0))
	if pid <= 0:
		return
	var state := get_node_or_null("/root/AppState")
	var layout_type: int = state.room_layout_type if state != null else SeatingMath.ROOM_LAYOUT_ROUND
	var round_radius: float = state.room_round_radius if state != null else SeatingMath.DEFAULT_ROUND_RADIUS

	var entry: RemotePlayerEntry
	if _remotes.has(pid):
		entry = _remotes[pid]
	else:
		entry = RemotePlayerEntry.new()
		entry.player_id = pid
		entry.root = Node3D.new()
		entry.root.name = "Remote_%d" % pid
		add_child(entry.root)

		var hue := fposmod(float(pid) * 0.27, 1.0)
		entry.avatar_ctrl = VrmAvatarController.new(false, Color.from_hsv(hue, 0.55, 0.92))
		entry.root.add_child(entry.avatar_ctrl)

		entry.hud_3d = OverheadHud3D.new(str(player.get("name", "Player %d" % pid)), entry.avatar_ctrl.head_height)
		entry.root.add_child(entry.hud_3d)
		entry.avatar_ctrl.avatar_changed.connect(func() -> void:
			if entry.hud_3d != null and entry.avatar_ctrl != null:
				entry.hud_3d.set_base_height(entry.avatar_ctrl.head_height)
		)
		if voice_engine != null:
			voice_engine.attach_remote_player(pid, entry.root, entry.avatar_ctrl.rest_eye_height)
		_remotes[pid] = entry

	entry.player_name = str(player.get("name", "Player %d" % pid))
	if entry.hud_3d != null:
		entry.hud_3d.set_player_name(entry.player_name)

	var tf := _extract_player_transform(player, layout_type, round_radius)
	entry.seat_index = int(player.get("seatIndex", 0))
	entry.target_pos = tf["pos"]
	entry.target_quat = tf["rot"]
	entry.root.position = entry.target_pos
	entry.root.quaternion = entry.target_quat

	var avatar_hash := str(player.get("avatarHash", ""))
	if not avatar_hash.is_empty():
		_load_remote_avatar_if_needed(
			entry,
			avatar_hash,
			bool(player.get("avatarEncrypted", false)),
			str(player.get("avatarIv", "")),
			str(player.get("avatarFileName", "avatar.vrm"))
		)


func _extract_player_transform(player: Dictionary, layout_type: int, round_radius: float) -> Dictionary:
	var tf_val: Variant = player.get("transform", null)
	if typeof(tf_val) == TYPE_DICTIONARY:
		var tf_dict: Dictionary = tf_val
		var pos_arr: Variant = tf_dict.get("pos", null)
		var rot_arr: Variant = tf_dict.get("rot", null)
		if typeof(pos_arr) == TYPE_ARRAY and pos_arr.size() >= 3 and typeof(rot_arr) == TYPE_ARRAY and rot_arr.size() >= 4:
			return {
				"pos": Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2])),
				"rot": Quaternion(float(rot_arr[0]), float(rot_arr[1]), float(rot_arr[2]), float(rot_arr[3])).normalized(),
			}
	var seat_idx := int(player.get("seatIndex", 0))
	if seat_idx > 0:
		return SeatingMath.compute_seat_transform(layout_type, seat_idx, round_radius)
	return {"pos": Vector3.ZERO, "rot": Quaternion.IDENTITY}


func _load_remote_avatar_if_needed(
	entry: RemotePlayerEntry,
	avatar_hash: String,
	encrypted: bool,
	iv: String,
	file_name: String
) -> void:
	if avatar_hash.is_empty():
		if not entry.avatar_hash.is_empty():
			entry.avatar_hash = ""
			entry.loading_key = ""
			entry.avatar_ctrl.clear_vrm()
		return
	var key := "%s|%s|%s" % [avatar_hash, "1" if encrypted else "0", iv]
	if entry.avatar_hash == key or entry.loading_key == key:
		return
	entry.loading_key = key

	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var resp: Dictionary = await client.fetch_avatar(avatar_hash, encrypted, iv)
	if not is_instance_valid(entry.avatar_ctrl):
		return
	if not bool(resp.get("ok", false)):
		entry.loading_key = ""
		return
	var bytes: PackedByteArray = resp.get("body", PackedByteArray())
	if bytes.is_empty():
		entry.loading_key = ""
		return
	var load_res := entry.avatar_ctrl.set_vrm_bytes(bytes, file_name if not file_name.is_empty() else "remote.vrm")
	if bool(load_res.get("ok", false)):
		entry.avatar_hash = key
	entry.loading_key = ""


func _remove_remote(pid: int) -> void:
	if voice_engine != null:
		voice_engine.remove_remote_player(pid)
	if not _remotes.has(pid):
		return
	var r: RemotePlayerEntry = _remotes[pid]
	_remotes.erase(pid)
	if r.root != null and is_instance_valid(r.root):
		r.root.queue_free()


func _clear_remotes() -> void:
	if voice_engine != null:
		voice_engine.clear_remote_players()
	for pid in _remotes.keys():
		var r: RemotePlayerEntry = _remotes[pid]
		if r.root != null and is_instance_valid(r.root):
			r.root.queue_free()
	_remotes.clear()


func load_local_vrm_bytes(bytes: PackedByteArray, file_name: String = "local.vrm") -> Dictionary:
	if local_player == null or local_player.avatar_ctrl == null:
		return {"ok": false, "error": "local player not ready"}
	var res := local_player.avatar_ctrl.set_vrm_bytes(bytes, file_name)
	if bool(res.get("ok", false)):
		local_player.set_camera_mode(local_player.camera_mode)
	return res
