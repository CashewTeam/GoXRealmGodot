class_name WorldController
extends Node3D

const SeatingMath = preload("res://src/world/SeatingMath.gd")
const LocalPlayerController = preload("res://src/avatar/LocalPlayerController.gd")
const VrmAvatarController = preload("res://src/avatar/VrmAvatarController.gd")
const OverheadHud3D = preload("res://src/world/OverheadHud3D.gd")
const XrMeshWorld = preload("res://src/world/XrMeshWorld.gd")
const UsdWorldSceneScript = preload("res://src/world/UsdWorldScene.gd")
const BuiltInDemoWorldRegistry = preload("res://src/world/BuiltInDemoWorldRegistry.gd")
const BuiltInVrmRegistry = preload("res://src/avatar/BuiltInVrmRegistry.gd")
const VrmLoader = preload("res://src/avatar/VrmLoader.gd")
const VrmaPlayer = preload("res://src/avatar/VrmaPlayer.gd")
const ModelLoadQueue = preload("res://src/world/ModelLoadQueue.gd")
const CacheManager = preload("res://src/ui/CacheManager.gd")
const VoiceEngine = preload("res://src/audio/VoiceEngine.gd")
const AppStateScript = preload("res://src/autoload/AppState.gd")
const BotPathfinder = preload("res://src/bot/BotPathfinder.gd")
const VisionCapture = preload("res://src/bot/VisionCapture.gd")
const OpenXrManagerScript = preload("res://src/xr/OpenXrManager.gd")
const OpenXrRigScript = preload("res://src/xr/OpenXrRig.gd")
const XrLocomotionFeedback3DScript = preload("res://src/xr/XrLocomotionFeedback3D.gd")
const XrWatchUiRigScript = preload("res://src/xr/XrWatchUiRig.gd")
const XrUiPointerScript = preload("res://src/xr/XrUiPointer.gd")

signal local_coords_updated(pos: Vector3)
signal loading_changed
signal loading_failed(message: String)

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
	var speaking_until_ms: int = 0

var session_active: bool = false
var default_world_group: Node3D = null
var seating_guides_group: Node3D = null
var xr_world_root: Node3D = null
var xr_fallback_grid: MeshInstance3D = null
var xr_mesh_world: XrMeshWorld = null
var usd_world_scene: UsdWorldSceneScript = null
var voice_engine: VoiceEngine = null
var idle_camera: Camera3D = null
var local_player: LocalPlayerController = null
var sun_light: DirectionalLight3D = null
var world_env: WorldEnvironment = null

var xr_manager: OpenXrManagerScript = null
var xr_rig: OpenXrRigScript = null
var xr_locomotion_feedback: XrLocomotionFeedback3DScript = null
var xr_watch_ui: XrWatchUiRigScript = null
var xr_ui_pointer: XrUiPointerScript = null
var xr_client_active: bool = false
var _passthrough_active: bool = false
var _world_type := AppStateScript.WORLD_TYPE_DEFAULT

var _idle_orbit_t: float = 0.0
var _remotes: Dictionary = {} # int player_id -> RemotePlayerEntry
var _default_colliders: Array[CollisionShape3D] = []
var _assigned_seat_index: int = 1
var _assigned_spawn_tf: Dictionary = {}
var _vision_capture: VisionCapture = null
var _bot_nav_world: BotPathfinder.JoltBotNavWorld = null
var _bot_low_power_active: bool = false
var _last_xr_world_owner_id: int = -1
var _last_xr_world_epoch: int = -1
var _last_xr_sync_msec: int = 0
var _last_xr_recovery_msec: int = 0
var _active_usd_glb_hash: String = ""
var _requested_usd_glb_hash: String = ""
var _importing_glb := ""
var _pending_players: Array[int] = []
var _room_player_count := 0
var _preparing_seats := false
var model_loads := ModelLoadQueue.new()


func _ready() -> void:
	add_child(model_loads)
	model_loads.progress.connect(_on_import_progress)
	model_loads.changed.connect(loading_changed.emit)
	_build_environment()
	_build_default_world()
	_build_seating_guides(SeatingMath.ROOM_LAYOUT_ROUND, SeatingMath.DEFAULT_ROUND_RADIUS)
	_build_idle_camera()
	_build_voice_engine()
	_build_local_player()
	_build_xr_nodes()
	_connect_bridge_signals()


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.06, 0.09, 0.16, 1.0)
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 1.6
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.84, 0.96, 1.0)
	env.ambient_light_energy = 0.30

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.name = "SunLight"
	sun_light.light_color = Color.WHITE
	sun_light.light_energy = 0.82
	sun_light.shadow_enabled = not OS.has_feature("quest")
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
	floor_mat.albedo_color = Color(0.13, 0.17, 0.25, 1.0)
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
	pillar_mat.albedo_color = Color(0.21, 0.28, 0.40, 1.0)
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
	xr_mesh_world.async_streaming_enabled = true
	xr_mesh_world.chunks_changed.connect(_on_xr_chunks_changed)
	xr_world_root.add_child(xr_mesh_world)

	usd_world_scene = UsdWorldSceneScript.new()
	usd_world_scene.visible = false
	add_child(usd_world_scene)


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


static func _create_ring_mesh(inner_r: float, outer_r: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segments):
		var a0 := float(i) / float(segments) * TAU
		var a1 := float(i + 1) / float(segments) * TAU
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var i0 := Vector3(c0 * inner_r, 0.0, s0 * inner_r)
		var i1 := Vector3(c1 * inner_r, 0.0, s1 * inner_r)
		var o0 := Vector3(c0 * outer_r, 0.0, s0 * outer_r)
		var o1 := Vector3(c1 * outer_r, 0.0, s1 * outer_r)
		st.set_normal(Vector3.UP)
		st.add_vertex(i0)
		st.set_normal(Vector3.UP)
		st.add_vertex(o0)
		st.set_normal(Vector3.UP)
		st.add_vertex(o1)
		if inner_r > 1e-4:
			st.set_normal(Vector3.UP)
			st.add_vertex(i0)
			st.set_normal(Vector3.UP)
			st.add_vertex(o1)
			st.set_normal(Vector3.UP)
			st.add_vertex(i1)
	return st.commit()


static func _make_floor_unshaded_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	return mat


func _build_seating_guides(
	layout_type: int,
	round_radius: float,
	max_seats: int = 7,
	local_seat: int = 0,
	occupied_by_others: Dictionary = {}
) -> void:
	if seating_guides_group != null and is_instance_valid(seating_guides_group):
		seating_guides_group.get_parent().remove_child(seating_guides_group)
		seating_guides_group.queue_free()
	seating_guides_group = Node3D.new()
	seating_guides_group.name = "SeatingGuides"
	_sync_default_world_visibility()
	add_child(seating_guides_group)

	var norm_layout := SeatingMath.normalize_room_layout(layout_type)
	var radius := SeatingMath.normalize_round_radius(round_radius)
	var total_seats := clampi(max_seats, 1, 28)

	# 1. Reference ring (Round layout)
	if norm_layout == SeatingMath.ROOM_LAYOUT_ROUND:
		var ring_inst := MeshInstance3D.new()
		ring_inst.name = "RoundRefRing"
		ring_inst.mesh = _create_ring_mesh(maxf(0.05, radius - 0.018), radius + 0.018, 64)
		ring_inst.material_override = _make_floor_unshaded_mat(Color(0.231, 0.388, 0.659, 0.48))
		ring_inst.position = Vector3(0.0, 0.008, 0.0)
		seating_guides_group.add_child(ring_inst)

	# 2. Shared Screen ("屏占 Screen") focal marker at 12 o'clock / -Z in both layouts
	var scr_mat := _make_floor_unshaded_mat(Color(0.361, 0.486, 0.980, 0.72))
	var screen_bar := MeshInstance3D.new()
	screen_bar.name = "ScreenBar"
	var bar_box := BoxMesh.new()
	bar_box.size = Vector3(2.8 if norm_layout == SeatingMath.ROOM_LAYOUT_SIDE_BY_SIDE else 0.9, 0.025, 0.07)
	screen_bar.mesh = bar_box
	screen_bar.material_override = scr_mat
	screen_bar.position = Vector3(0.0, 0.014, -radius)
	seating_guides_group.add_child(screen_bar)

	var scr_lbl := Label3D.new()
	scr_lbl.name = "ScreenLabel"
	scr_lbl.text = "屏占 Screen"
	scr_lbl.font_size = 34
	scr_lbl.pixel_size = 0.0038
	scr_lbl.shaded = false
	scr_lbl.modulate = Color("#9ec5ff")
	scr_lbl.outline_size = 6
	scr_lbl.outline_modulate = Color(0.0, 0.0, 0.0, 0.72)
	scr_lbl.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	scr_lbl.position = Vector3(0.0, 0.016, -radius - 0.24)
	seating_guides_group.add_child(scr_lbl)

	# 3. Per-seat radial pads oriented with tf["rot"]
	for seat_idx in range(1, total_seats + 1):
		var tf := SeatingMath.compute_seat_transform(norm_layout, seat_idx, radius)
		var pos: Vector3 = tf["pos"]
		var rot: Quaternion = tf["rot"]
		var is_local := (seat_idx == local_seat)
		var occ_name := str(occupied_by_others.get(seat_idx, ""))
		var is_other := (not is_local) and (not occ_name.is_empty())

		var pad_col := Color("#0a84ff") if is_local else (Color("#30d158") if is_other else Color("#56647a"))
		var lbl_col := Color("#dbeeff") if is_local else (Color("#b7f7c4") if is_other else Color("#9aa6ba"))
		var disc_alpha := 0.55 if is_local else (0.38 if is_other else 0.22)
		var rim_alpha := 0.95 if is_local else 0.65

		var pad_group := Node3D.new()
		pad_group.name = "SeatPad_%d" % seat_idx
		pad_group.position = Vector3(pos.x, 0.01, pos.z)
		pad_group.quaternion = rot
		seating_guides_group.add_child(pad_group)

		var disc_inst := MeshInstance3D.new()
		disc_inst.mesh = _create_ring_mesh(0.0, 0.26, 24)
		var dc := pad_col
		dc.a = disc_alpha
		disc_inst.material_override = _make_floor_unshaded_mat(dc)
		pad_group.add_child(disc_inst)

		var rim_inst := MeshInstance3D.new()
		rim_inst.mesh = _create_ring_mesh(0.25, 0.285, 24)
		var rc := pad_col
		rc.a = rim_alpha
		var rim_mat := _make_floor_unshaded_mat(rc)
		rim_inst.material_override = rim_mat
		rim_inst.position = Vector3(0.0, 0.002, 0.0)
		pad_group.add_child(rim_inst)

		# Forward facing chevron cone on local +Z edge of seat pad
		var arrow_inst := MeshInstance3D.new()
		arrow_inst.name = "SeatArrow"
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.065
		cone.height = 0.14
		cone.radial_segments = 3
		arrow_inst.mesh = cone
		arrow_inst.material_override = rim_mat
		arrow_inst.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		arrow_inst.position = Vector3(0.0, 0.015, 0.34)
		pad_group.add_child(arrow_inst)

		# Flat floor decal oriented with pad_group (faces radially outward like desktop)
		var num_lbl := Label3D.new()
		num_lbl.name = "SeatLabel"
		num_lbl.text = "#%d" % seat_idx
		num_lbl.font_size = 44
		num_lbl.pixel_size = 0.004
		num_lbl.shaded = false
		num_lbl.modulate = lbl_col
		num_lbl.outline_size = 6
		num_lbl.outline_modulate = Color(0.0, 0.0, 0.0, 0.72)
		num_lbl.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
		num_lbl.position = Vector3(0.0, 0.008, 0.0)
		pad_group.add_child(num_lbl)


func _refresh_seating_guides_from_state() -> void:
	var state := get_node_or_null("/root/AppState")
	if state == null:
		return
	var occ: Dictionary = {}
	var local_pid := int(state.local_player_id)
	for pid_var in state.players.keys():
		var pid := int(pid_var)
		if pid == local_pid:
			continue
		var p: Dictionary = state.players[pid_var]
		var s_idx := int(p.get("seatIndex", 0))
		if s_idx > 0:
			occ[s_idx] = str(p.get("name", "#%d" % pid))
	_build_seating_guides(
		int(state.room_layout_type),
		float(state.room_round_radius),
		int(state.room_max_players),
		int(state.local_seat_index),
		occ
	)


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
	local_player.reset_seat_requested.connect(reset_local_to_assigned_seat)
	local_player.ptt_changed.connect(func(pressed: bool) -> void:
		if voice_engine == null:
			return
		if voice_engine.mode == "ptt":
			if pressed and not voice_engine.mic_active:
				voice_engine.start_mic()
				voice_engine.set_muted(false)
			voice_engine.set_ptt_pressed(pressed)
		elif pressed:
			if voice_engine.mic_active and not voice_engine.muted:
				voice_engine.stop_mic()
			else:
				voice_engine.start_mic()
				voice_engine.set_muted(false)
	)
	if local_player.hud_3d != null:
		local_player.hud_3d.visible = true
		local_player.hud_3d.set_nametag_visible(false)
	_bot_nav_world = BotPathfinder.JoltBotNavWorld.new(self, [local_player.get_rid()])
	_bot_nav_world.set_xr_mesh_world(xr_mesh_world)
	local_player.xr_mesh_world = xr_mesh_world
	local_player.bot_nav_world = _bot_nav_world
	local_player.get_remote_player_pos_cb = Callable(self, "_lookup_remote_player_pos")


func _build_xr_nodes() -> void:
	xr_manager = OpenXrManagerScript.new()
	xr_manager.name = "OpenXrManager"
	xr_manager.passthrough_changed.connect(_on_xr_passthrough_changed)
	add_child(xr_manager)

	xr_rig = OpenXrRigScript.new()
	xr_rig.name = "OpenXrRig"
	add_child(xr_rig)
	xr_rig.set_xr_active(false)

	xr_locomotion_feedback = XrLocomotionFeedback3DScript.new()
	xr_locomotion_feedback.name = "XrLocomotionFeedback3D"
	xr_locomotion_feedback.visible = false
	add_child(xr_locomotion_feedback)

	xr_watch_ui = XrWatchUiRigScript.new()
	xr_watch_ui.name = "XrWatchUiRig"
	xr_watch_ui.visible = false
	xr_watch_ui.locomotion_mode_changed.connect(func(mode: int) -> void:
		if local_player != null:
			local_player.set_xr_locomotion_mode(mode)
	)
	xr_watch_ui.calibrate_height_requested.connect(func() -> void:
		if local_player != null:
			local_player.calibrate_xr_height()
	)
	add_child(xr_watch_ui)
	if OS.has_feature("quest"):
		xr_watch_ui.get_main_menu_panel().enable_quest_layer(xr_rig, -3)
		xr_watch_ui.get_deck_panel().enable_quest_layer(xr_rig, -2)
		xr_watch_ui.get_keyboard_panel().enable_quest_layer(xr_rig, -1)

	xr_ui_pointer = XrUiPointerScript.new()
	xr_ui_pointer.name = "XrUiPointer"
	xr_ui_pointer.visible = false
	xr_ui_pointer.bind_xr_rig(xr_rig)
	add_child(xr_ui_pointer)

	if local_player != null:
		local_player.bind_xr_nodes(xr_rig, xr_locomotion_feedback, xr_watch_ui, xr_ui_pointer)


func enter_xr_mode(viewport: Viewport = null, enable_passthrough: bool = false) -> Dictionary:
	if xr_manager == null:
		return {"ok": false, "error": "OpenXrManager not ready"}
	var vp := viewport if viewport != null else get_viewport()
	if OS.has_feature("quest"):
		enable_passthrough = _world_type == AppStateScript.WORLD_TYPE_DEFAULT
	var res := xr_manager.start_xr(vp, enable_passthrough)
	if not bool(res.get("ok", false)):
		return res
	xr_client_active = true
	if idle_camera != null:
		idle_camera.current = false
	if xr_watch_ui != null:
		xr_watch_ui.visible = true
		xr_watch_ui.set_in_room(session_active)
		xr_watch_ui.set_menu_expanded(false)
		xr_watch_ui.set_main_menu_visible(not session_active)
	if xr_ui_pointer != null:
		xr_ui_pointer.visible = true
	if local_player != null:
		local_player.set_xr_active(true)
		if not session_active:
			local_player.set_active(false)
	if xr_rig != null:
		xr_rig.set_controller_visuals_visible(xr_watch_ui != null and xr_watch_ui.is_main_menu_visible())
		if not session_active:
			xr_rig.sync_origin_to_player(Vector3.ZERO)
			if xr_watch_ui != null:
				xr_watch_ui.recenter_main_menu(xr_rig.get_hmd_world_pos(), xr_rig.get_hmd_world_rot())
	return res


func exit_xr_mode(viewport: Viewport = null) -> void:
	var vp := viewport if viewport != null else get_viewport()
	xr_client_active = false
	_apply_passthrough_world_visibility(false)
	if local_player != null:
		local_player.set_xr_active(false)
	if xr_locomotion_feedback != null:
		xr_locomotion_feedback.visible = false
	if xr_ui_pointer != null:
		xr_ui_pointer.visible = false
	if xr_watch_ui != null:
		xr_watch_ui.visible = false
	if xr_manager != null:
		xr_manager.stop_xr(vp)
	if not session_active and idle_camera != null:
		idle_camera.current = true


func _on_xr_passthrough_changed(enabled: bool) -> void:
	_apply_passthrough_world_visibility(enabled)


func sync_quest_passthrough() -> void:
	if not OS.has_feature("quest") or not xr_client_active:
		return
	var wants_passthrough := _world_type == AppStateScript.WORLD_TYPE_DEFAULT
	if wants_passthrough != xr_manager.passthrough_enabled:
		xr_manager.set_passthrough(wants_passthrough)


func _sync_default_world_visibility() -> void:
	if default_world_group != null:
		default_world_group.visible = _world_type == AppStateScript.WORLD_TYPE_DEFAULT and not _passthrough_active
	if seating_guides_group != null:
		# Entering or leaving a default room doesn't toggle Quest passthrough.
		seating_guides_group.visible = session_active or not (OS.has_feature("quest") and _passthrough_active)


func _apply_passthrough_world_visibility(enabled: bool) -> void:
	_passthrough_active = enabled
	_sync_default_world_visibility()
	if world_env != null and world_env.environment != null:
		world_env.environment.background_color = Color(0.0, 0.0, 0.0, 0.0) if _passthrough_active else Color(0.06, 0.09, 0.16, 1.0)
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			vp.transparent_bg = _passthrough_active


func _connect_bridge_signals() -> void:
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if state != null:
		state.connected.connect(_on_session_connected)
		state.disconnected.connect(_on_session_disconnected)
		state.room_left.connect(_on_session_disconnected)
		state.player_joined.connect(_on_player_joined)
		state.player_left.connect(_on_player_left)
		state.avatar_updated.connect(_on_avatar_updated)
		state.room_switched.connect(_on_room_switched)
		state.seat_updated.connect(_on_seat_updated)
		state.room_layout_updated.connect(_on_room_layout_updated)
		state.room_world_updated.connect(_on_room_world_updated)
		state.xr_world_sync_received.connect(_on_xr_world_sync_received)
		state.chat_received.connect(_on_chat_received)
		state.player_photo_received.connect(_on_player_photo_received)
		state.player_status_received.connect(_on_player_status_received)
		state.camera_mode_changed.connect(_on_state_camera_mode_changed)
		state.bot_move_input_received.connect(_on_bot_move_input_received)
		state.bot_voice_rms_received.connect(_on_bot_voice_rms_received)
	if client != null:
		client.ws_connected.connect(_on_bridge_ws_connected)
		client.transform_received.connect(_on_remote_transform)
		client.vmc_received.connect(_on_remote_vmc)
		client.voice_received.connect(_on_remote_voice)
		client.world_asset_progress.connect(_on_world_asset_progress)


func _on_bridge_ws_connected() -> void:
	if not session_active:
		return
	var state := get_node_or_null("/root/AppState")
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and (state == null or bool(state.world_subscribed)):
		client.set_world_subscribed(true)


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if session_active and _preparing_seats:
		_preparing_seats = false
		_refresh_seating_guides_from_state()
		loading_changed.emit()
	elif session_active and not _pending_players.is_empty():
		# Build at most one placeholder, nameplate and audio source per frame.
		var pid: int = _pending_players.pop_front()
		var state := get_node_or_null("/root/AppState")
		if state != null and state.players.has(pid) and not _remotes.has(pid):
			_spawn_or_update_remote(state.players[pid])
		loading_changed.emit()
	if not session_active:
		if xr_client_active and xr_rig != null:
			if idle_camera != null and idle_camera.current:
				idle_camera.current = false
			xr_rig.set_controller_visuals_visible(xr_watch_ui != null and xr_watch_ui.is_main_menu_visible())
			var frame := xr_rig.sample_tracking_frame()
			if xr_watch_ui != null:
				xr_watch_ui.update_from_tracking(frame, dt)
			if xr_ui_pointer != null and xr_watch_ui != null:
				xr_ui_pointer.update_from_tracking(frame, xr_watch_ui.get_interactive_panels(), dt)
			if xr_locomotion_feedback != null:
				xr_locomotion_feedback.visible = false
		elif idle_camera != null:
			_idle_orbit_t += dt * 0.15
			idle_camera.position = Vector3(sin(_idle_orbit_t) * 10.0, 5.5, cos(_idle_orbit_t) * 10.0)
			idle_camera.look_at(Vector3(0.0, 1.2, 0.0), Vector3.UP)
		return

	if OS.has_feature("quest") and xr_client_active and voice_engine.mic_active:
		var left := xr_rig.left_controller
		var can_talk := voice_engine.mode == "ptt" and not local_player.user_input_suppressed
		voice_engine.set_ptt_pressed(can_talk and left.get_has_tracking_data() and left.is_button_pressed(&"ax_button"))

	var alpha := 1.0 - exp(-14.0 * dt)
	for pid in _remotes.keys():
		var r: RemotePlayerEntry = _remotes[pid]
		if r.root != null and is_instance_valid(r.root):
			r.root.position = r.root.position.lerp(r.target_pos, alpha)
			r.root.quaternion = r.root.quaternion.slerp(r.target_quat, alpha)
		if r.avatar_ctrl != null and is_instance_valid(r.avatar_ctrl):
			r.avatar_ctrl.update_remote(dt)

	if xr_mesh_world != null and xr_world_root != null and xr_world_root.visible:
		var state := get_node_or_null("/root/AppState")
		if state != null and bool(state.world_subscribed):
			var expected := xr_mesh_world.get_expected_chunk_count()
			var have := xr_mesh_world.get_chunk_count()
			if expected > 0 and have < expected and not xr_mesh_world.has_pending_work() and _last_xr_sync_msec > 0:
				var now := Time.get_ticks_msec()
				if now - _last_xr_sync_msec >= 3500 and now - _last_xr_recovery_msec >= 6000:
					refresh_xr_world_snapshot()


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
	var layout_type: int = int(state.room_layout_type) if state != null else 0
	var round_radius: float = float(state.room_round_radius) if state != null else SeatingMath.DEFAULT_ROUND_RADIUS
	var world_type_val: Variant = state.room_world_type if state != null else 0
	var local_pid: int = int(state.local_player_id) if state != null else int(welcome.get("playerId", 0))
	var local_seat: int = int(state.local_seat_index) if state != null else int(welcome.get("seatIndex", 1))
	var wt: int = AppStateScript.normalize_world_type(world_type_val)
	set_world_type(wt)
	_last_xr_world_owner_id = int(state.room_world_owner_player_id) if (state != null and wt == 1) else -1
	_last_xr_world_epoch = int(state.room_world_epoch) if (state != null and wt == 1 and int(state.room_world_epoch) > 0) else -1
	_last_xr_sync_msec = 0
	_last_xr_recovery_msec = 0
	_sync_xr_stats_to_state()

	var client := get_node_or_null("/root/BridgeClient")
	if client != null:
		var want_sub := bool(state.world_subscribed) if state != null else true
		client.set_world_subscribed(want_sub)
	if wt == 2:
		_sync_usd_world_from_state()

	if state != null:
		local_player.set_camera_mode(state.camera_mode)

	local_player.set_active(true)
	_assigned_seat_index = local_seat
	_assigned_spawn_tf = state.local_spawn_transform if state != null else {}
	if not _assigned_spawn_tf.is_empty():
		_move_local_to_transform(_assigned_spawn_tf)
	else:
		_move_local_to_seat(layout_type, local_seat, round_radius)

	_queue_room_players(welcome.get("players", []), local_pid)
	if xr_watch_ui != null:
		xr_watch_ui.set_in_room(true)
		xr_watch_ui.set_menu_expanded(false)
		xr_watch_ui.set_main_menu_visible(false)


func _on_session_disconnected(_reason: String) -> void:
	session_active = false
	_clear_remotes()
	if voice_engine != null:
		voice_engine.stop_mic()
	_last_xr_world_owner_id = -1
	_last_xr_world_epoch = -1
	_last_xr_sync_msec = 0
	_last_xr_recovery_msec = 0
	_active_usd_glb_hash = ""
	_requested_usd_glb_hash = ""
	set_world_type(0)
	_sync_xr_stats_to_state()
	if local_player != null:
		local_player.set_active(false)
	if xr_watch_ui != null:
		xr_watch_ui.set_in_room(false)
		xr_watch_ui.set_menu_expanded(false)
		xr_watch_ui.set_main_menu_visible(xr_client_active)
	if idle_camera != null:
		idle_camera.current = not xr_client_active


func _on_player_joined(player: Dictionary) -> void:
	var state := get_node_or_null("/root/AppState")
	var local_pid: int = state.local_player_id if state != null else 0
	if int(player.get("playerId", 0)) == local_pid:
		return
	_spawn_or_update_remote(player)
	_refresh_seating_guides_from_state()


func _on_player_left(pid: int, _reason: String) -> void:
	_remove_remote(pid)
	_refresh_seating_guides_from_state()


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
	var local_pid: int = int(state.local_player_id) if state != null else 0
	var layout_type: int = int(state.room_layout_type) if state != null else 0
	var round_radius: float = float(state.room_round_radius) if state != null else SeatingMath.DEFAULT_ROUND_RADIUS
	var wt: int = int(state.room_world_type) if state != null else 0
	if xr_mesh_world != null:
		xr_mesh_world.clear()
	set_world_type(wt)
	_last_xr_world_owner_id = int(state.room_world_owner_player_id) if (state != null and wt == 1) else -1
	_last_xr_world_epoch = int(state.room_world_epoch) if (state != null and wt == 1 and int(state.room_world_epoch) > 0) else -1
	_last_xr_sync_msec = 0
	_last_xr_recovery_msec = 0
	_sync_xr_stats_to_state()
	if wt == 1 and (state == null or bool(state.world_subscribed)):
		var client := get_node_or_null("/root/BridgeClient")
		if client != null and session_active:
			client.set_world_subscribed(true)
	elif wt == 2:
		_sync_usd_world_from_state()

	_assigned_seat_index = int(state.local_seat_index) if state != null else 1
	_assigned_spawn_tf = state.local_spawn_transform if state != null else {}
	if not _assigned_spawn_tf.is_empty():
		_move_local_to_transform(_assigned_spawn_tf)
	else:
		_move_local_to_seat(layout_type, _assigned_seat_index, round_radius)

	_queue_room_players(ev.get("players", []), local_pid)


func _queue_room_players(players: Variant, local_pid: int) -> void:
	_preparing_seats = true
	_pending_players.clear()
	if players is Array:
		for player in players:
			if player is Dictionary:
				var pid := int(player.get("playerId", 0))
				if pid > 0 and pid != local_pid:
					_pending_players.append(pid)
	_room_player_count = _pending_players.size()
	loading_changed.emit()


func room_players_progress() -> Dictionary:
	if _preparing_seats:
		return {"text": "进入世界 · 准备座位", "percent": -1.0}
	if _pending_players.is_empty():
		return {}
	var loaded := _room_player_count - _pending_players.size()
	return {"text": "进入世界 · 准备玩家 %d / %d" % [loaded, _room_player_count], "percent": 100.0 * loaded / _room_player_count}


func _on_seat_updated(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	var seat_idx := int(ev.get("seatIndex", 1))
	var state := get_node_or_null("/root/AppState")
	var layout_type: int = int(state.room_layout_type) if state != null else SeatingMath.ROOM_LAYOUT_ROUND
	var round_radius: float = float(state.room_round_radius) if state != null else SeatingMath.DEFAULT_ROUND_RADIUS
	if state != null and pid == int(state.local_player_id):
		_assigned_seat_index = seat_idx
		var parsed_tf: Dictionary = state.local_spawn_transform
		if not parsed_tf.is_empty():
			_assigned_spawn_tf = parsed_tf
			_move_local_to_transform(parsed_tf)
		else:
			_move_local_to_seat(layout_type, seat_idx, round_radius)
	elif _remotes.has(pid):
		var tf := SeatingMath.compute_seat_transform(layout_type, seat_idx, round_radius)
		var r: RemotePlayerEntry = _remotes[pid]
		r.seat_index = seat_idx
		r.target_pos = tf["pos"]
		r.target_quat = tf["rot"]
		r.root.position = r.target_pos
		r.root.quaternion = r.target_quat
		if r.avatar_ctrl != null:
			r.avatar_ctrl.reset_spring_bones()
	_refresh_seating_guides_from_state()


func _on_room_layout_updated(ev: Dictionary) -> void:
	var seats_val: Variant = ev.get("seats", null)
	_apply_seat_batch_to_world(seats_val)
	_refresh_seating_guides_from_state()


func _on_room_world_updated(ev: Dictionary) -> void:
	var wt: int = AppStateScript.normalize_world_type(ev.get("worldType", 0))
	var owner_id: int = int(ev.get("worldOwnerPlayerId", ev.get("ownerPlayerId", 0)))
	var epoch: int = int(ev.get("worldEpoch", 0))
	var was_xr_visible := xr_world_root != null and xr_world_root.visible
	var epoch_changed: bool = epoch > 0 and _last_xr_world_epoch > 0 and epoch != _last_xr_world_epoch
	var owner_changed: bool = owner_id != _last_xr_world_owner_id
	set_world_type(wt)
	var state := get_node_or_null("/root/AppState")
	var want_sub := bool(state.world_subscribed) if state != null else true
	if wt == 1:
		if (epoch_changed or owner_changed) and xr_mesh_world != null:
			xr_mesh_world.clear()
			_last_xr_sync_msec = 0
		if (not was_xr_visible) or owner_changed or (epoch > 0 and epoch != _last_xr_world_epoch):
			_last_xr_world_owner_id = owner_id
			if epoch > 0:
				_last_xr_world_epoch = epoch
			var client := get_node_or_null("/root/BridgeClient")
			if want_sub and client != null and session_active:
				client.set_world_subscribed(true)
	else:
		_last_xr_world_owner_id = -1
		_last_xr_world_epoch = -1
		_last_xr_sync_msec = 0
	if wt == 2:
		_sync_usd_world_from_state()
	_sync_xr_stats_to_state()
	_apply_seat_batch_to_world(ev.get("seats", null))
	_refresh_seating_guides_from_state()


func _apply_seat_batch_to_world(seats_val: Variant) -> void:
	if typeof(seats_val) != TYPE_ARRAY:
		return
	var state := get_node_or_null("/root/AppState")
	var local_pid := int(state.local_player_id) if state != null else 0
	for s_var in (seats_val as Array):
		if typeof(s_var) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = s_var
		var pid := int(s.get("playerId", 0))
		var seat_idx := int(s.get("seatIndex", 0))
		var tf_val: Variant = s.get("transform", null)
		if typeof(tf_val) != TYPE_DICTIONARY:
			continue
		var pos_arr: Variant = (tf_val as Dictionary).get("pos", null)
		var rot_arr: Variant = (tf_val as Dictionary).get("rot", null)
		if typeof(pos_arr) != TYPE_ARRAY or (pos_arr as Array).size() < 3:
			continue
		var pos := Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
		var rot := Quaternion.IDENTITY
		if typeof(rot_arr) == TYPE_ARRAY and (rot_arr as Array).size() >= 4:
			rot = Quaternion(float(rot_arr[0]), float(rot_arr[1]), float(rot_arr[2]), float(rot_arr[3])).normalized()
		var tf := {"pos": pos, "rot": rot}
		if pid == local_pid:
			_assigned_seat_index = seat_idx
			_assigned_spawn_tf = tf
			_move_local_to_transform(tf)
		elif _remotes.has(pid):
			var r: RemotePlayerEntry = _remotes[pid]
			r.seat_index = seat_idx
			r.target_pos = pos
			r.target_quat = rot
			r.root.position = pos
			r.root.quaternion = rot
			if r.avatar_ctrl != null:
				r.avatar_ctrl.reset_spring_bones()


func _on_xr_chunks_changed(_chunk_count: int, _expected_count: int) -> void:
	_last_xr_sync_msec = Time.get_ticks_msec()
	_sync_xr_stats_to_state()
	if _bot_nav_world != null:
		_bot_nav_world.bump_geometry_version()


func _on_xr_world_sync_received(ev: Dictionary) -> void:
	var state := get_node_or_null("/root/AppState")
	if state != null and not bool(state.world_subscribed):
		return
	var ev_rid := int(ev.get("roomId", 0))
	if state != null and ev_rid > 0 and int(state.room_id) > 0 and ev_rid != int(state.room_id):
		return
	if xr_world_root != null and not xr_world_root.visible and state != null and int(state.room_world_type) == 1:
		set_world_type(1)
	if xr_mesh_world != null:
		_last_xr_sync_msec = Time.get_ticks_msec()
		xr_mesh_world.apply_sync(ev)
	_sync_xr_stats_to_state()


func refresh_xr_world_snapshot() -> void:
	if xr_mesh_world != null:
		xr_mesh_world.clear()
	_last_xr_sync_msec = 0
	_last_xr_recovery_msec = Time.get_ticks_msec()
	var state := get_node_or_null("/root/AppState")
	if state != null and state.has_method("set_world_subscribed_state"):
		state.set_world_subscribed_state(true)
	_sync_xr_stats_to_state()
	var client := get_node_or_null("/root/BridgeClient")
	if client != null and session_active:
		client.set_world_subscribed(true)


func _sync_xr_stats_to_state() -> void:
	var chunk_cnt := xr_mesh_world.get_chunk_count() if xr_mesh_world != null else 0
	var expected_cnt := xr_mesh_world.get_expected_chunk_count() if xr_mesh_world != null else 0
	if local_player != null:
		local_player.xr_has_mesh = (chunk_cnt > 0)
	if not is_inside_tree():
		return
	var state := get_node_or_null("/root/AppState")
	if state != null and state.has_method("set_xr_world_stats"):
		state.set_xr_world_stats(chunk_cnt, expected_cnt)


func set_world_type(world_type: Variant) -> void:
	var wt := AppStateScript.normalize_world_type(world_type)
	var is_xr := (wt == 1)
	var is_usd := (wt == 2)
	_world_type = wt
	sync_quest_passthrough()
	_sync_default_world_visibility()
	var usd_ready: bool = is_usd and usd_world_scene != null and usd_world_scene.has_world_geometry()
	for c in _default_colliders:
		if is_instance_valid(c):
			c.disabled = is_xr or usd_ready
	if xr_world_root != null:
		xr_world_root.visible = is_xr
	if xr_mesh_world != null:
		xr_mesh_world.set_collision_enabled(is_xr)
		if not is_xr:
			xr_mesh_world.clear()
	if usd_world_scene != null:
		usd_world_scene.visible = is_usd
		if not is_usd:
			_cancel_world_load()
			usd_world_scene.clear()
			_active_usd_glb_hash = ""
			_requested_usd_glb_hash = ""
			_restore_default_environment()
	if local_player != null:
		local_player.xr_mode = is_xr
		local_player.set_usd_world_mode(is_usd, usd_ready, usd_world_scene.floor_min_y if usd_world_scene != null else 0.0)
	if _bot_nav_world != null:
		_bot_nav_world.set_xr_mode(is_xr)
		_bot_nav_world.bump_geometry_version()


func _cancel_world_load() -> void:
	_importing_glb = ""
	_requested_usd_glb_hash = ""
	model_loads.cancel("world")


func _sync_usd_world_from_state() -> void:
	if usd_world_scene == null:
		return
	var state := get_node_or_null("/root/AppState")
	if state == null or int(state.room_world_type) != AppStateScript.WORLD_TYPE_USD:
		return
	var glb_hash := str(state.room_world_glb_hash).strip_edges().to_lower()
	var glb_iv := str(state.room_world_glb_iv).strip_edges()
	var glb_size := int(state.room_world_glb_size)
	var asset_name := str(state.room_world_asset_name)
	var rot_deg: Vector3 = state.room_world_rotation_deg

	if glb_hash.is_empty():
		_cancel_world_load()
		usd_world_scene.clear()
		_active_usd_glb_hash = ""
		_requested_usd_glb_hash = ""
		set_world_type(AppStateScript.WORLD_TYPE_USD)
		state.set_usd_world_status("unsupported", 0.0, "该 USD 房间暂未生成 Godot 配套模型 (.glb)")
		return

	if _active_usd_glb_hash == glb_hash and usd_world_scene.has_world_geometry():
		usd_world_scene.set_world_rotation_deg(rot_deg)
		if world_env != null and world_env.environment != null and world_env.environment.sky != null:
			world_env.environment.sky_rotation = Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))
		if local_player != null:
			local_player.set_usd_world_mode(true, true, usd_world_scene.floor_min_y)
		state.set_usd_world_status("ready", 100.0, "")
		return

	if _requested_usd_glb_hash == glb_hash:
		return

	_cancel_world_load()
	usd_world_scene.clear()
	_active_usd_glb_hash = ""
	_requested_usd_glb_hash = glb_hash
	set_world_type(AppStateScript.WORLD_TYPE_USD)
	if BuiltInDemoWorldRegistry.is_builtin_glb_blob_hash(glb_hash):
		_load_ready_usd_glb("", glb_hash)
		return
	state.set_usd_world_status("checking", 0.0, "正在准备 USD 世界资源...")
	_start_ensure_usd_world(glb_hash, glb_iv, glb_size, asset_name)


func _start_ensure_usd_world(glb_hash: String, glb_iv: String, glb_size: int, asset_name: String) -> void:
	var client := get_node_or_null("/root/BridgeClient")
	if client == null:
		return
	var resp: Dictionary = await client.ensure_world_asset(glb_hash, glb_iv, glb_size, asset_name)
	if not is_inside_tree() or _requested_usd_glb_hash != glb_hash or _importing_glb == glb_hash:
		return
	if _active_usd_glb_hash == glb_hash:
		return
	var state := get_node_or_null("/root/AppState")
	if not bool(resp.get("ok", false)):
		if _requested_usd_glb_hash == glb_hash and state != null:
			_requested_usd_glb_hash = ""
			state.set_usd_world_status("error", 0.0, "USD 世界请求失败: " + str(resp.get("error", "unknown")))
		return
	var d: Variant = resp.get("data", {})
	if typeof(d) == TYPE_DICTIONARY and bool((d as Dictionary).get("ready", false)):
		var local_path := str((d as Dictionary).get("localPath", ""))
		if not local_path.is_empty():
			_load_ready_usd_glb(local_path, glb_hash)


func _on_world_asset_progress(ev: Dictionary) -> void:
	var state := get_node_or_null("/root/AppState")
	if not session_active or state == null or int(state.room_world_type) != AppStateScript.WORLD_TYPE_USD:
		return
	var h := str(ev.get("hash", "")).strip_edges().to_lower()
	if h.is_empty() or h != _requested_usd_glb_hash or h == _importing_glb or h == _active_usd_glb_hash:
		return
	var phase := str(ev.get("phase", ""))
	var done_mb := float(ev.get("bytesDone", 0)) / (1024.0 * 1024.0)
	var total_mb := float(ev.get("bytesTotal", 0)) / (1024.0 * 1024.0)
	var pct := float(ev.get("percent", 0))
	match phase:
		"checking":
			state.set_usd_world_status("checking", 0.0, "正在检查本地 USD 世界缓存...")
		"downloading":
			if total_mb > 0.0:
				state.set_usd_world_status("downloading", pct * 0.45, "下载世界 %.1f / %.1f MB" % [done_mb, total_mb])
			else:
				state.set_usd_world_status("downloading", pct * 0.45, "下载世界 %.1f MB" % done_mb)
		"verifying":
			state.set_usd_world_status("verifying", 47.0, "校验世界模型")
		"decrypting":
			state.set_usd_world_status("decrypting", 49.0, "解密世界模型")
		"ready":
			var local_path := str(ev.get("localPath", ""))
			if not local_path.is_empty():
				_load_ready_usd_glb(local_path, h)
		"error":
			_requested_usd_glb_hash = ""
			state.set_usd_world_status("error", 0.0, "USD 世界加载失败: " + str(ev.get("error", "")))


static func _prepare_world(report: Callable, path: String, rotation: Vector3, glb_hash: String) -> Dictionary:
	if path.is_empty():
		path = BuiltInDemoWorldRegistry.ensure_glb_file()
		if path.is_empty():
			return {"ok": false, "missing_builtin": true}
	var scene := UsdWorldSceneScript.new()
	var err := scene.load_glb(path, rotation, glb_hash, report)
	if err != OK:
		scene.free()
		return {"ok": false, "error": err}
	CacheManager.enforce_limit(-1, [glb_hash, path.get_file().get_basename()])
	return {"ok": true, "root": scene}


func _on_import_progress(key: String, stage: String, percent: int) -> void:
	if key != "world" or _importing_glb.is_empty():
		return
	var state := get_node_or_null("/root/AppState")
	if state != null:
		var start := 0.0 if BuiltInDemoWorldRegistry.is_builtin_glb_blob_hash(_importing_glb) else 50.0
		state.set_usd_world_status("loading", lerpf(start, 100.0, percent / 100.0), "进入世界 · " + stage)


func _load_ready_usd_glb(local_path: String, glb_hash: String) -> void:
	if usd_world_scene == null:
		return
	var state := get_node_or_null("/root/AppState")
	if not session_active or state == null or int(state.room_world_type) != AppStateScript.WORLD_TYPE_USD:
		return
	if _requested_usd_glb_hash != glb_hash or _importing_glb == glb_hash:
		return
	if _active_usd_glb_hash == glb_hash and usd_world_scene.has_world_geometry():
		return

	_importing_glb = glb_hash
	state.set_usd_world_status("loading", 0.0 if local_path.is_empty() else 50.0, "进入世界 · 等待加载模型")
	var work := _prepare_world.bind(local_path, state.room_world_rotation_deg, glb_hash)
	var result := await model_loads.submit("world", "进入世界", work)
	if result.get("cancelled", false):
		return
	if result.get("missing_builtin", false):
		_importing_glb = ""
		_start_ensure_usd_world(glb_hash, state.room_world_glb_iv, state.room_world_glb_size, state.room_world_asset_name)
		return
	if not result.get("ok", false):
		_importing_glb = ""
		_requested_usd_glb_hash = ""
		state.set_usd_world_status("error", 0.0, "USD 场景解析失败 (err=%d)" % result.get("error", FAILED))
		return

	var scene: UsdWorldSceneScript = result.root
	if not session_active or _requested_usd_glb_hash != glb_hash or _world_type != AppStateScript.WORLD_TYPE_USD:
		scene.free()
		return
	var rot_deg: Vector3 = state.room_world_rotation_deg
	if scene.loaded_rotation_deg != rot_deg:
		scene.set_world_rotation_deg(rot_deg)
	remove_child(usd_world_scene)
	usd_world_scene.queue_free()
	usd_world_scene = scene
	state.set_usd_world_status("loading", 97.0, "进入世界 · 显示场景")
	add_child(usd_world_scene)
	# Let the renderer submit the mesh work before setting up sky reflections.
	await get_tree().process_frame
	if _importing_glb != glb_hash or usd_world_scene != scene or scene.loaded_hash != glb_hash:
		return
	rot_deg = state.room_world_rotation_deg
	if scene.loaded_rotation_deg != rot_deg:
		scene.set_world_rotation_deg(rot_deg)
	state.set_usd_world_status("loading", 99.0, "进入世界 · 设置环境光照")
	_apply_usd_world_environment(
		usd_world_scene.sky_panorama_texture,
		rot_deg,
		usd_world_scene.has_scene_lights,
	)
	set_world_type(AppStateScript.WORLD_TYPE_USD)
	await get_tree().process_frame
	if _importing_glb != glb_hash or usd_world_scene != scene or scene.loaded_hash != glb_hash:
		return
	_importing_glb = ""
	_active_usd_glb_hash = glb_hash
	state.set_usd_world_status("ready", 100.0, "")


func _apply_usd_world_environment(sky_tex: Texture2D, rot_deg: Vector3, has_scene_lights: bool) -> void:
	if world_env == null or world_env.environment == null:
		return
	var env := world_env.environment
	if sky_tex != null:
		var sky_mat := PanoramaSkyMaterial.new()
		sky_mat.panorama = sky_tex
		var sky := Sky.new()
		sky.sky_material = sky_mat
		env.sky = sky
		env.sky_rotation = Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))
		env.background_mode = Environment.BG_COLOR if _passthrough_active else Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_sky_contribution = 1.0
		env.ambient_light_energy = 0.72 if has_scene_lights else 0.85
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		if sun_light != null:
			sun_light.light_energy = 0.20 if has_scene_lights else 0.45
	else:
		env.sky = null
		env.background_mode = Environment.BG_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.78, 0.84, 0.96, 1.0)
		env.ambient_light_energy = 0.42 if has_scene_lights else 0.48
		env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
		if sun_light != null:
			sun_light.light_energy = 0.25 if has_scene_lights else 0.72


func _restore_default_environment() -> void:
	if sun_light != null:
		sun_light.light_energy = 0.82
	if world_env != null and world_env.environment != null:
		var env := world_env.environment
		env.sky = null
		env.background_mode = Environment.BG_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.78, 0.84, 0.96, 1.0)
		env.ambient_light_energy = 0.30
		env.reflected_light_source = Environment.REFLECTION_SOURCE_BG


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
		if speaking:
			r.speaking_until_ms = Time.get_ticks_msec() + 380
		if r.avatar_ctrl != null:
			r.avatar_ctrl.set_voice_rms(rms)
		if r.hud_3d != null and speaking:
			r.hud_3d.set_speaking(true)


func _on_bot_move_input_received(input: Dictionary) -> void:
	if local_player != null:
		local_player.push_bot_joystick_input(input)


func _on_bot_voice_rms_received(rms: float, speaking: bool) -> void:
	if local_player == null:
		return
	if local_player.avatar_ctrl != null:
		local_player.avatar_ctrl.set_voice_rms(rms)
	if local_player.hud_3d != null and speaking:
		local_player.hud_3d.set_speaking(true)


func _lookup_remote_player_pos(pid: int) -> Variant:
	if _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		if r.root != null and is_instance_valid(r.root):
			return r.root.position
	return null


func _on_chat_received(msg: Dictionary) -> void:
	var pid := int(msg.get("playerId", 0))
	var text := str(msg.get("text", ""))
	if text.is_empty():
		return
	var state := get_node_or_null("/root/AppState")
	if state != null and pid == int(state.local_player_id):
		if local_player != null and local_player.hud_3d != null:
			local_player.hud_3d.show_chat_bubble(text)
	elif _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		if r.hud_3d != null:
			r.hud_3d.show_chat_bubble(text)


func _on_player_photo_received(photo: Dictionary) -> void:
	var image_b64 := str(photo.get("imageB64", ""))
	if image_b64.is_empty():
		return
	var pid := int(photo.get("playerId", 0))
	var mime := str(photo.get("mimeType", "image/jpeg"))
	var sender := str(photo.get("name", "Player #%d" % pid))
	var state := get_node_or_null("/root/AppState")
	if state != null and pid == int(state.local_player_id):
		if local_player != null and local_player.hud_3d != null:
			local_player.hud_3d.show_photo_bubble(image_b64, mime, sender)
	elif _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		if r.hud_3d != null:
			r.hud_3d.show_photo_bubble(image_b64, mime, sender)


func _on_player_status_received(ev: Dictionary) -> void:
	var pid := int(ev.get("playerId", 0))
	var active := (str(ev.get("status", "")) == "thinking")
	var text := str(ev.get("text", "思考中"))
	var ttl := int(ev.get("ttlMs", 30000))
	var state := get_node_or_null("/root/AppState")
	if state != null and pid == int(state.local_player_id):
		if local_player != null and local_player.hud_3d != null:
			local_player.hud_3d.set_thinking(active, text, ttl)
	elif _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		if r.hud_3d != null:
			r.hud_3d.set_thinking(active, text, ttl)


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
			local_player.avatar_ctrl.apply_external_vmc_packet(osc_bytes)
		return
	var state := get_node_or_null("/root/AppState")
	if state != null and pid == state.local_player_id:
		return
	if _remotes.has(pid):
		var r: RemotePlayerEntry = _remotes[pid]
		if r.avatar_ctrl != null:
			r.avatar_ctrl.apply_vmc_packet(osc_bytes)


func reset_local_to_assigned_seat() -> int:
	var state := get_node_or_null("/root/AppState")
	if state != null and not _assigned_spawn_tf.is_empty():
		_move_local_to_transform(_assigned_spawn_tf)
		return _assigned_seat_index
	var layout_type: int = int(state.room_layout_type) if state != null else SeatingMath.ROOM_LAYOUT_ROUND
	var round_radius: float = float(state.room_round_radius) if state != null else SeatingMath.DEFAULT_ROUND_RADIUS
	_move_local_to_seat(layout_type, _assigned_seat_index, round_radius)
	return _assigned_seat_index


func _move_local_to_transform(tf: Dictionary) -> void:
	if local_player == null:
		return
	var pos: Vector3 = tf.get("pos", Vector3.ZERO)
	var rot: Quaternion = tf.get("rot", Quaternion.IDENTITY)
	var yaw := SeatingMath.extract_yaw_from_quat(rot)
	var cam_yaw := SeatingMath.compute_camera_yaw_for_seat(tf)
	local_player.teleport_to(pos, yaw, cam_yaw)


func _move_local_to_seat(layout_type: int, seat_idx: int, round_radius: float) -> void:
	if local_player == null:
		return
	if seat_idx <= 0:
		local_player.teleport_to(Vector3.ZERO, 0.0, PI)
		return
	var tf := SeatingMath.compute_seat_transform(layout_type, seat_idx, round_radius)
	_assigned_spawn_tf = tf
	_move_local_to_transform(tf)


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


static func _prepare_avatar(report: Callable, bytes: PackedByteArray, file_name: String, local: bool, avatar_hash: String = "") -> Dictionary:
	if bytes.is_empty() and not avatar_hash.is_empty() and BuiltInVrmRegistry.is_builtin_hash(avatar_hash):
		bytes = BuiltInVrmRegistry.read_builtin_bytes(avatar_hash)
		if bytes.is_empty():
			return {"ok": false, "missing_builtin": true}
	var result := VrmLoader.load_vrm_from_bytes(bytes, file_name, local, report)
	if result.get("ok", false):
		result["root"] = result.avatar.root
		if not avatar_hash.is_empty():
			CacheManager.enforce_limit(-1, [avatar_hash])
	return result


func _load_remote_avatar_if_needed(
	entry: RemotePlayerEntry,
	avatar_hash: String,
	encrypted: bool,
	iv: String,
	file_name: String
) -> void:
	var key := "%s|%s|%s" % [avatar_hash, "1" if encrypted else "0", iv]
	if entry.loading_key == key:
		return
	var job_key := "remote:%d" % entry.player_id
	model_loads.cancel(job_key)
	entry.loading_key = ""
	if avatar_hash.is_empty():
		if not entry.avatar_hash.is_empty():
			entry.avatar_hash = ""
			entry.avatar_ctrl.clear_vrm()
		return
	if entry.avatar_hash == key:
		return
	entry.loading_key = key
	if file_name.is_empty():
		file_name = "remote.vrm"
	var title := "加载角色 · " + entry.player_name
	var result := {}
	if not encrypted and BuiltInVrmRegistry.is_builtin_hash(avatar_hash):
		var work := _prepare_avatar.bind(PackedByteArray(), file_name, false, avatar_hash)
		result = await model_loads.submit(job_key, title, work)
	if result.is_empty() or result.get("missing_builtin", false):
		var client := get_node_or_null("/root/BridgeClient")
		if client == null:
			entry.loading_key = ""
			return
		var resp: Dictionary = await client.fetch_avatar(avatar_hash, encrypted, iv)
		if _remotes.get(entry.player_id) != entry or entry.loading_key != key:
			return
		if not resp.get("ok", false):
			entry.loading_key = ""
			return
		var work := _prepare_avatar.bind(resp.get("body", PackedByteArray()), file_name, false, avatar_hash)
		result = await model_loads.submit(job_key, title, work)
	if result.get("cancelled", false):
		return
	entry.loading_key = ""
	if result.get("ok", false):
		entry.avatar_ctrl.apply_vrm(result, file_name)
		entry.avatar_hash = key
	else:
		loading_failed.emit("角色加载失败 · " + entry.player_name)


func _remove_remote(pid: int) -> void:
	if voice_engine != null:
		voice_engine.remove_remote_player(pid)
	if not _remotes.has(pid):
		return
	var r: RemotePlayerEntry = _remotes[pid]
	_remotes.erase(pid)
	model_loads.cancel("remote:%d" % pid)
	if r.root != null and is_instance_valid(r.root):
		r.root.queue_free()


func _clear_remotes() -> void:
	_preparing_seats = false
	_pending_players.clear()
	if voice_engine != null:
		voice_engine.clear_remote_players()
	for pid in _remotes.keys():
		model_loads.cancel("remote:%d" % pid)
		var r: RemotePlayerEntry = _remotes[pid]
		if r.root != null and is_instance_valid(r.root):
			r.root.queue_free()
	_remotes.clear()
	loading_changed.emit()


func load_local_vrm_bytes(bytes: PackedByteArray, file_name: String = "local.vrm") -> Dictionary:
	if local_player == null or local_player.avatar_ctrl == null:
		return {"ok": false, "error": "local player not ready"}
	var work := _prepare_avatar.bind(bytes, file_name, true)
	var res := await model_loads.submit("local", "加载我的角色", work)
	if res.get("ok", false):
		local_player.avatar_ctrl.apply_vrm(res, file_name)
		local_player.set_camera_mode(local_player.camera_mode)
	elif not res.get("cancelled", false):
		loading_failed.emit("角色加载失败 · " + file_name)
	return res


static func _prepare_animation(report: Callable, bytes: PackedByteArray, file_name: String, path: String) -> Dictionary:
	if not path.is_empty():
		bytes = FileAccess.get_file_as_bytes(path)
	report.call("解析动画", 25)
	var player := VrmaPlayer.new()
	var result := player.load_from_bytes(bytes, file_name)
	result["player"] = player
	return result


func load_vrma(bytes: PackedByteArray, file_name: String, loop: bool, path: String = "") -> Dictionary:
	var work := _prepare_animation.bind(bytes, file_name, path)
	var res := await model_loads.submit("animation", "加载动作", work)
	if res.get("ok", false):
		local_player.avatar_ctrl.vrma_player = res.player
		local_player.avatar_ctrl.vrma_player.set_loop(loop)
	return res


func set_bot_control_active(active: bool) -> void:
	if local_player != null:
		local_player.set_bot_control_active(active)


func set_bot_vmc_blend_mode(mode: String) -> void:
	if local_player != null and local_player.avatar_ctrl != null:
		local_player.avatar_ctrl.set_ext_vmc_blend_mode(mode)


func set_bot_low_power(enabled: bool) -> void:
	_bot_low_power_active = enabled
	if sun_light != null and is_instance_valid(sun_light):
		sun_light.shadow_enabled = not enabled


func get_bot_world_snapshot() -> Dictionary:
	var lpos := Vector3.ZERO
	var lyaw := 0.0
	var lrot := Quaternion.IDENTITY
	var lpitch := 0.0
	var lposture := "stand"
	var anim_state := "idle"
	var motion_st: Dictionary = {"mode": "idle", "paused": false, "sprint": false, "arrived": true}
	var has_local_vrm := false
	var vrma_playing := false
	var vrma_name := ""
	var active_exprs: Dictionary = {}
	var avail_exprs: Array[String] = []

	if local_player != null:
		lpos = local_player.global_position
		lyaw = local_player.get_body_yaw()
		if local_player.avatar_root != null:
			lrot = local_player.avatar_root.quaternion.normalized()
		lpitch = local_player.get_effective_look_pitch()
		lposture = local_player.posture
		motion_st = local_player.bot_controller.get_state()
		if local_player.avatar_ctrl != null:
			var ac := local_player.avatar_ctrl
			has_local_vrm = ac.has_vrm()
			vrma_playing = ac.is_vrma_playing()
			vrma_name = ac.get_vrma_name()
			active_exprs = ac.get_bot_expressions()
			avail_exprs = ac.get_available_expressions()
			anim_state = ac.get_anim_state()

	var now_ms := Time.get_ticks_msec()
	var remotes_snap: Array = []
	for pid in _remotes.keys():
		var r: RemotePlayerEntry = _remotes[pid]
		var rpos := r.root.position if (r.root != null and is_instance_valid(r.root)) else r.target_pos
		var rrot := r.root.quaternion.normalized() if (r.root != null and is_instance_valid(r.root)) else r.target_quat
		remotes_snap.append({
			"playerId": r.player_id,
			"name": r.player_name,
			"pos": [rpos.x, rpos.y, rpos.z],
			"rot": [rrot.x, rrot.y, rrot.z, rrot.w],
			"speaking": now_ms < r.speaking_until_ms,
			"hasVrm": r.avatar_ctrl != null and r.avatar_ctrl.has_vrm(),
		})

	return {
		"inWorld": session_active,
		"localTransform": {
			"pos": [lpos.x, lpos.y, lpos.z],
			"rot": [lrot.x, lrot.y, lrot.z, lrot.w],
		},
		"yaw": lyaw,
		"pitch": lpitch,
		"posture": lposture,
		"animState": anim_state,
		"motion": motion_st,
		"hasLocalVrm": has_local_vrm,
		"vrmaPlaying": vrma_playing,
		"vrmaName": vrma_name,
		"activeExpressions": active_exprs,
		"availableExpressions": avail_exprs,
		"remotePlayers": remotes_snap,
	}


func capture_bot_vision(req: Dictionary) -> Dictionary:
	if not session_active or local_player == null:
		return {"ok": false, "error": "当前未连接到房间，请先连接服务器后再抓取视觉画面"}
	if _vision_capture == null:
		_vision_capture = VisionCapture.new()

	var raw_mode := str(req.get("mode", "first_person")).strip_edges().to_lower()
	var mode := raw_mode if (raw_mode == "look_at" or raw_mode == "overview") else "first_person"
	var now_ms := Time.get_ticks_msec()
	var candidates: Array = []
	for pid in _remotes.keys():
		var r: RemotePlayerEntry = _remotes[pid]
		var rpos := r.root.position if (r.root != null and is_instance_valid(r.root)) else r.target_pos
		var rrot := r.root.quaternion.normalized() if (r.root != null and is_instance_valid(r.root)) else r.target_quat
		var head_h := (r.avatar_ctrl.head_height - 0.15) if r.avatar_ctrl != null else 1.65
		candidates.append({
			"playerId": r.player_id,
			"name": r.player_name,
			"pos": [rpos.x, rpos.y, rpos.z],
			"rot": [rrot.x, rrot.y, rrot.z, rrot.w],
			"headHeight": head_h,
			"speaking": now_ms < r.speaking_until_ms,
			"hasVrm": r.avatar_ctrl != null and r.avatar_ctrl.has_vrm(),
		})

	var prev_hud_vis := local_player.hud_3d.visible if local_player.hud_3d != null else true
	if mode == "first_person" and local_player.hud_3d != null:
		local_player.hud_3d.visible = false

	var res := await _vision_capture.capture(self, get_world_3d(), {
		"request": req,
		"local_pos": local_player.global_position,
		"local_yaw": local_player.get_body_yaw(),
		"local_eye_height": local_player.get_eye_height(),
		"local_look_pitch": local_player.get_effective_look_pitch(),
		"candidates": candidates,
	})

	if mode == "first_person" and local_player != null and local_player.hud_3d != null:
		local_player.hud_3d.visible = prev_hud_vis
	return res
