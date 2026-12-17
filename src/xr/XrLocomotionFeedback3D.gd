class_name XrLocomotionFeedback3D
extends Node3D

const BEAD_COUNT: int = 28
const MIN_LINE_LEN_M: float = 0.004
const TURN_BADGE_OFFSET_Y_M: float = 0.045

const GESTURE_TURN_OPACITY_NONE: float = 0.48
const GESTURE_OPACITY_IDLE: float = 0.68
const GESTURE_OPACITY_ENGAGED: float = 0.98
const GESTURE_OPACITY_BOOST: float = 1.0

const COLOR_WHITE := Color(1.0, 1.0, 1.0, 1.0)
const COLOR_CYAN_BOOST := Color(0.2196, 0.7412, 0.9725, 1.0) # #38BDF8
const COLOR_VALID_ARC := Color(0.18, 0.88, 0.98, 0.92)
const COLOR_INVALID_ARC := Color(0.96, 0.30, 0.30, 0.75)
const COLOR_VALID_RING := Color(0.20, 0.92, 0.70, 0.45)
const COLOR_INVALID_RING := Color(0.96, 0.30, 0.30, 0.35)


class _HandDragIndicator:
	extends Node3D

	var _show_turn_badge: bool
	var _indicator_mat: StandardMaterial3D
	var _start_dot: MeshInstance3D
	var _line: MeshInstance3D
	var _end_dot: MeshInstance3D
	var _boost_halo_mat: StandardMaterial3D = null
	var _boost_halo: MeshInstance3D = null
	var _turn_badges: Dictionary = {} # int deg -> Node3D
	var _badge_labels: Dictionary = {} # int deg -> Label3D
	var _badge_materials: Array[StandardMaterial3D] = []
	var _badge_textures: Array[ImageTexture] = []

	var _last_visible: bool = false
	var _last_line_visible: bool = false
	var _last_boost_visible: bool = false
	var _last_visual_tier: int = -1
	var _last_badge_key: int = 999999

	func _init(
		name_prefix: String,
		show_turn_badge: bool,
		start_dot_mesh: Mesh,
		line_mesh: Mesh,
		end_dot_mesh: Mesh,
		boost_halo_mesh: Mesh,
		badge_plane_mesh: Mesh
	) -> void:
		name = name_prefix
		_show_turn_badge = show_turn_badge

		var init_alpha := GESTURE_TURN_OPACITY_NONE if show_turn_badge else GESTURE_OPACITY_IDLE
		_indicator_mat = _make_unshaded_mat(
			Color(COLOR_WHITE.r, COLOR_WHITE.g, COLOR_WHITE.b, init_alpha),
			9
		)

		_start_dot = MeshInstance3D.new()
		_start_dot.name = "%s_StartDot" % name_prefix
		_start_dot.mesh = start_dot_mesh
		_start_dot.material_override = _indicator_mat
		_start_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_start_dot.visible = false
		add_child(_start_dot)

		_line = MeshInstance3D.new()
		_line.name = "%s_Line" % name_prefix
		_line.mesh = line_mesh
		_line.material_override = _indicator_mat
		_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_line.visible = false
		add_child(_line)

		_end_dot = MeshInstance3D.new()
		_end_dot.name = "%s_EndDot" % name_prefix
		_end_dot.mesh = end_dot_mesh
		_end_dot.material_override = _indicator_mat
		_end_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_end_dot.visible = false
		add_child(_end_dot)

		if show_turn_badge:
			_boost_halo_mat = _make_unshaded_mat(
				Color(COLOR_CYAN_BOOST.r, COLOR_CYAN_BOOST.g, COLOR_CYAN_BOOST.b, 0.38),
				9
			)
			_boost_halo = MeshInstance3D.new()
			_boost_halo.name = "%s_BoostHalo" % name_prefix
			_boost_halo.mesh = boost_halo_mesh
			_boost_halo.material_override = _boost_halo_mat
			_boost_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_boost_halo.visible = false
			add_child(_boost_halo)

			var tex_zero := _create_pill_texture(
				Color(0.055, 0.071, 0.102, 0.78),
				Color("#94A3B8")
			)
			var tex_45 := _create_pill_texture(
				Color(0.055, 0.071, 0.102, 0.86),
				Color("#FFFFFF")
			)
			var tex_90 := _create_pill_texture(
				Color(0.039, 0.118, 0.180, 0.90),
				Color("#38BDF8")
			)
			_badge_textures.append(tex_zero)
			_badge_textures.append(tex_45)
			_badge_textures.append(tex_90)

			var mat_zero := _make_badge_mat(tex_zero)
			var mat_45 := _make_badge_mat(tex_45)
			var mat_90 := _make_badge_mat(tex_90)
			_badge_materials.append(mat_zero)
			_badge_materials.append(mat_45)
			_badge_materials.append(mat_90)

			_turn_badges[0] = _create_turn_badge(name_prefix, "0", "0°", Color("#CBD5E1"), badge_plane_mesh, mat_zero, 0)
			_turn_badges[-45] = _create_turn_badge(name_prefix, "L45", "← 45°", Color("#FFFFFF"), badge_plane_mesh, mat_45, -45)
			_turn_badges[45] = _create_turn_badge(name_prefix, "R45", "45° →", Color("#FFFFFF"), badge_plane_mesh, mat_45, 45)
			_turn_badges[-90] = _create_turn_badge(name_prefix, "L90", "←← 90°", Color("#67E8F9"), badge_plane_mesh, mat_90, -90)
			_turn_badges[90] = _create_turn_badge(name_prefix, "R90", "90° →→", Color("#67E8F9"), badge_plane_mesh, mat_90, 90)

	func _make_badge_mat(tex: Texture2D) -> StandardMaterial3D:
		var mat := _make_unshaded_mat(COLOR_WHITE, 10)
		mat.albedo_texture = tex
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		return mat

	func _create_turn_badge(
		name_prefix: String,
		key_tag: String,
		text: String,
		text_color: Color,
		plane_mesh: Mesh,
		bg_mat: StandardMaterial3D,
		badge_key: int
	) -> Node3D:
		var holder := Node3D.new()
		holder.name = "%s_Badge_%s" % [name_prefix, key_tag]
		holder.visible = false

		var bg := MeshInstance3D.new()
		bg.name = "Bg"
		bg.mesh = plane_mesh
		bg.material_override = bg_mat
		bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(bg)

		var lbl := Label3D.new()
		lbl.name = "Label"
		lbl.text = text
		lbl.font_size = 44
		lbl.pixel_size = 0.00046
		lbl.outline_size = 0
		lbl.modulate = text_color
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.render_priority = 11
		holder.add_child(lbl)
		_badge_labels[badge_key] = lbl

		add_child(holder)
		return holder

	func sync(feedback: Dictionary, root_node: Node3D, hmd_local_pos: Vector3) -> void:
		var active := bool(feedback.get("active", false))
		if not active:
			if _last_visible:
				_start_dot.visible = false
				_line.visible = false
				_end_dot.visible = false
				if _last_boost_visible and _boost_halo != null:
					_boost_halo.visible = false
					_last_boost_visible = false
				if _last_badge_key != 999999 and _turn_badges.has(_last_badge_key):
					(_turn_badges[_last_badge_key] as Node3D).visible = false
					_last_badge_key = 999999
				_last_visible = false
				_last_line_visible = false
			return

		var preview_turn_deg := int(feedback.get("preview_turn_deg", 0))
		var engaged := bool(feedback.get("engaged", false))
		var tier := 0
		if _show_turn_badge:
			if absi(preview_turn_deg) >= 90:
				tier = 2
			elif preview_turn_deg != 0:
				tier = 1
		else:
			tier = 1 if engaged else 0

		if tier != _last_visual_tier:
			_last_visual_tier = tier
			match tier:
				0:
					var alpha0 := GESTURE_TURN_OPACITY_NONE if _show_turn_badge else GESTURE_OPACITY_IDLE
					_indicator_mat.albedo_color = Color(COLOR_WHITE.r, COLOR_WHITE.g, COLOR_WHITE.b, alpha0)
				1:
					_indicator_mat.albedo_color = Color(COLOR_WHITE.r, COLOR_WHITE.g, COLOR_WHITE.b, GESTURE_OPACITY_ENGAGED)
				_:
					_indicator_mat.albedo_color = Color(COLOR_CYAN_BOOST.r, COLOR_CYAN_BOOST.g, COLOR_CYAN_BOOST.b, GESTURE_OPACITY_BOOST)

		var start_world: Vector3 = feedback.get("start_pos", Vector3.ZERO)
		var current_world: Vector3 = feedback.get("current_pos", Vector3.ZERO)
		var s_local := _world_to_root_local(root_node, start_world)
		var c_local := _world_to_root_local(root_node, current_world)

		var dot_scale := 0.95
		if _show_turn_badge:
			dot_scale = 1.32 if tier == 2 else (1.15 if tier == 1 else 0.88)
		else:
			dot_scale = 1.15 if tier >= 1 else 0.95
		_start_dot.position = s_local
		_start_dot.scale = Vector3.ONE * dot_scale

		var diff := c_local - s_local
		var len := diff.length()
		if len < MIN_LINE_LEN_M:
			if _last_line_visible:
				_line.visible = false
				_end_dot.visible = false
				_last_line_visible = false
		else:
			var mid := (s_local + c_local) * 0.5
			var thickness := 0.95
			if _show_turn_badge:
				thickness = 1.55 if tier == 2 else (1.20 if tier == 1 else 0.85)
			else:
				thickness = 1.25 if tier >= 1 else 0.95
			_line.position = mid
			_line.quaternion = _quat_from_to_y(diff)
			_line.scale = Vector3(thickness, len, thickness)

			var end_scale := 1.25 if tier >= 2 else 1.0
			_end_dot.position = c_local
			_end_dot.scale = Vector3.ONE * end_scale
			if not _last_line_visible:
				_line.visible = true
				_end_dot.visible = true
				_last_line_visible = true

		if _boost_halo != null:
			var show_boost := tier >= 2
			if show_boost:
				_boost_halo.position = c_local
			if show_boost != _last_boost_visible:
				_boost_halo.visible = show_boost
				_last_boost_visible = show_boost

		if _show_turn_badge and not _turn_badges.is_empty():
			var badge_key := 0
			if preview_turn_deg in [-90, -45, 45, 90]:
				badge_key = preview_turn_deg
			var target_badge: Node3D = _turn_badges.get(badge_key, null)
			if target_badge != null:
				var badge_pos := Vector3(c_local.x, c_local.y + TURN_BADGE_OFFSET_Y_M, c_local.z)
				target_badge.position = badge_pos
				var to_hmd := hmd_local_pos - badge_pos
				if to_hmd.length_squared() > 1e-6 and absf(to_hmd.normalized().dot(Vector3.UP)) < 0.999:
					target_badge.basis = Basis.looking_at(to_hmd, Vector3.UP, true)
			if badge_key != _last_badge_key:
				if _last_badge_key != 999999 and _turn_badges.has(_last_badge_key):
					(_turn_badges[_last_badge_key] as Node3D).visible = false
				if target_badge != null:
					target_badge.visible = true
				_last_badge_key = badge_key

		if not _last_visible:
			_start_dot.visible = true
			_last_visible = true

	func get_active_badge_text() -> String:
		if not _last_visible or _last_badge_key == 999999:
			return ""
		var lbl: Label3D = _badge_labels.get(_last_badge_key, null)
		return lbl.text if lbl != null else ""

	func is_boost_halo_visible() -> bool:
		return _boost_halo != null and _boost_halo.visible

	static func _make_unshaded_mat(color: Color, priority: int) -> StandardMaterial3D:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.no_depth_test = true
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mat.render_priority = priority
		mat.albedo_color = color
		return mat

	static func _world_to_root_local(root_node: Node3D, world_pos: Vector3) -> Vector3:
		if root_node != null and root_node.is_inside_tree():
			return root_node.to_local(world_pos)
		return world_pos

	static func _quat_from_to_y(dir: Vector3) -> Quaternion:
		var d := dir.normalized()
		var dot := clampf(Vector3.UP.dot(d), -1.0, 1.0)
		if dot > 0.99999:
			return Quaternion.IDENTITY
		if dot < -0.99999:
			return Quaternion(Vector3.RIGHT, PI)
		var axis := Vector3.UP.cross(d).normalized()
		var angle := acos(dot)
		return Quaternion(axis, angle)

	static func _create_pill_texture(bg_color: Color, border_color: Color) -> ImageTexture:
		var w := 128
		var h := 52
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var half_w := float(w) * 0.5
		var half_h := float(h) * 0.5
		var radius := half_h - 2.0
		var inner_half_w := half_w - radius - 2.0
		var border_w := 2.0

		for y in range(h):
			var dy := absf((float(y) + 0.5) - half_h)
			for x in range(w):
				var dx := maxf(0.0, absf((float(x) + 0.5) - half_w) - inner_half_w)
				var dist := sqrt(dx * dx + dy * dy) - radius
				if dist > 0.5:
					img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				elif dist > -border_w - 0.5:
					var outer_alpha := clampf(0.5 - dist, 0.0, 1.0)
					var border_t := clampf(dist + border_w + 0.5, 0.0, 1.0)
					var col := bg_color.lerp(border_color, border_t)
					col.a *= outer_alpha
					img.set_pixel(x, y, col)
				else:
					img.set_pixel(x, y, bg_color)

		img.generate_mipmaps()
		return ImageTexture.create_from_image(img)


var _arc_root: Node3D
var _beads: Array[MeshInstance3D] = []
var _inner_disc: MeshInstance3D
var _outer_ring: MeshInstance3D

var _valid_arc_mat: StandardMaterial3D
var _invalid_arc_mat: StandardMaterial3D
var _valid_ring_mat: StandardMaterial3D
var _invalid_ring_mat: StandardMaterial3D

var _bead_mesh: SphereMesh
var _inner_disc_mesh: CylinderMesh
var _outer_ring_mesh: TorusMesh

var _gesture_start_dot_mesh: SphereMesh
var _gesture_end_dot_mesh: SphereMesh
var _gesture_boost_halo_mesh: SphereMesh
var _gesture_line_mesh: CylinderMesh
var _turn_badge_plane_mesh: QuadMesh

var _left_indicator: _HandDragIndicator
var _right_indicator: _HandDragIndicator

var _last_arc_enabled: bool = false
var _last_valid: bool = true


func _init() -> void:
	name = "XrLocomotionFeedback3D"

	_valid_arc_mat = _HandDragIndicator._make_unshaded_mat(COLOR_VALID_ARC, 8)
	_invalid_arc_mat = _HandDragIndicator._make_unshaded_mat(COLOR_INVALID_ARC, 8)
	_valid_ring_mat = _HandDragIndicator._make_unshaded_mat(COLOR_VALID_RING, 8)
	_invalid_ring_mat = _HandDragIndicator._make_unshaded_mat(COLOR_INVALID_RING, 8)

	_bead_mesh = SphereMesh.new()
	_bead_mesh.radius = 0.022
	_bead_mesh.height = 0.044
	_bead_mesh.radial_segments = 12
	_bead_mesh.rings = 6

	_inner_disc_mesh = CylinderMesh.new()
	_inner_disc_mesh.top_radius = 0.14
	_inner_disc_mesh.bottom_radius = 0.14
	_inner_disc_mesh.height = 0.012
	_inner_disc_mesh.radial_segments = 24
	_inner_disc_mesh.rings = 1

	_outer_ring_mesh = TorusMesh.new()
	_outer_ring_mesh.inner_radius = 0.255
	_outer_ring_mesh.outer_radius = 0.280
	_outer_ring_mesh.rings = 24
	_outer_ring_mesh.ring_segments = 12

	_gesture_start_dot_mesh = SphereMesh.new()
	_gesture_start_dot_mesh.radius = 0.012
	_gesture_start_dot_mesh.height = 0.024
	_gesture_start_dot_mesh.radial_segments = 14
	_gesture_start_dot_mesh.rings = 7

	_gesture_end_dot_mesh = SphereMesh.new()
	_gesture_end_dot_mesh.radius = 0.006
	_gesture_end_dot_mesh.height = 0.012
	_gesture_end_dot_mesh.radial_segments = 12
	_gesture_end_dot_mesh.rings = 6

	_gesture_boost_halo_mesh = SphereMesh.new()
	_gesture_boost_halo_mesh.radius = 0.018
	_gesture_boost_halo_mesh.height = 0.036
	_gesture_boost_halo_mesh.radial_segments = 14
	_gesture_boost_halo_mesh.rings = 7

	_gesture_line_mesh = CylinderMesh.new()
	_gesture_line_mesh.top_radius = 0.003
	_gesture_line_mesh.bottom_radius = 0.003
	_gesture_line_mesh.height = 1.0
	_gesture_line_mesh.radial_segments = 10
	_gesture_line_mesh.rings = 1

	_turn_badge_plane_mesh = QuadMesh.new()
	_turn_badge_plane_mesh.size = Vector2(0.092, 0.038)

	_arc_root = Node3D.new()
	_arc_root.name = "TeleportArcRoot"
	_arc_root.visible = false
	add_child(_arc_root)

	for idx in range(BEAD_COUNT):
		var bead := MeshInstance3D.new()
		bead.name = "TeleportBead_%d" % idx
		bead.mesh = _bead_mesh
		bead.material_override = _valid_arc_mat
		bead.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bead.visible = false
		_arc_root.add_child(bead)
		_beads.append(bead)

	_inner_disc = MeshInstance3D.new()
	_inner_disc.name = "TeleportTargetInner"
	_inner_disc.mesh = _inner_disc_mesh
	_inner_disc.material_override = _valid_ring_mat
	_inner_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_inner_disc.visible = false
	_arc_root.add_child(_inner_disc)

	_outer_ring = MeshInstance3D.new()
	_outer_ring.name = "TeleportTargetOuter"
	_outer_ring.mesh = _outer_ring_mesh
	_outer_ring.material_override = _valid_arc_mat
	_outer_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_outer_ring.visible = false
	_arc_root.add_child(_outer_ring)

	_left_indicator = _HandDragIndicator.new(
		"LeftHandGesture",
		false,
		_gesture_start_dot_mesh,
		_gesture_line_mesh,
		_gesture_end_dot_mesh,
		_gesture_boost_halo_mesh,
		_turn_badge_plane_mesh
	)
	add_child(_left_indicator)

	_right_indicator = _HandDragIndicator.new(
		"RightHandGesture",
		true,
		_gesture_start_dot_mesh,
		_gesture_line_mesh,
		_gesture_end_dot_mesh,
		_gesture_boost_halo_mesh,
		_turn_badge_plane_mesh
	)
	add_child(_right_indicator)


func sync(
	preview: Dictionary,
	left_feedback: Dictionary,
	right_feedback: Dictionary,
	hmd_world_pos: Vector3
) -> void:
	var hmd_local := _HandDragIndicator._world_to_root_local(self, hmd_world_pos)
	_left_indicator.sync(left_feedback, self, hmd_local)
	_right_indicator.sync(right_feedback, self, hmd_local)

	var pts_var: Variant = preview.get("points", [])
	var pts: Array = pts_var if pts_var is Array else []
	var arc_visible := bool(preview.get("active", false)) and not pts.is_empty()

	if arc_visible != _last_arc_enabled:
		_last_arc_enabled = arc_visible
		_arc_root.visible = arc_visible
		if not arc_visible:
			for b in _beads:
				b.visible = false
			_inner_disc.visible = false
			_outer_ring.visible = false

	if not arc_visible:
		return

	var valid := bool(preview.get("valid", false))
	if valid != _last_valid:
		_last_valid = valid
		var arc_mat := _valid_arc_mat if valid else _invalid_arc_mat
		var ring_mat := _valid_ring_mat if valid else _invalid_ring_mat
		for b in _beads:
			b.material_override = arc_mat
		_outer_ring.material_override = arc_mat
		_inner_disc.material_override = ring_mat

	var total := pts.size()
	if total == 1:
		for idx in range(BEAD_COUNT):
			var bead := _beads[idx]
			if idx == 0:
				bead.position = _HandDragIndicator._world_to_root_local(self, pts[0] as Vector3)
				bead.visible = true
			else:
				bead.visible = false
	else:
		var active_beads := mini(BEAD_COUNT, total)
		for i in range(BEAD_COUNT):
			var bead := _beads[i]
			if i >= active_beads:
				bead.visible = false
				continue
			@warning_ignore("integer_division")
			var sample_idx := 0 if active_beads <= 1 else ((i * (total - 1)) / (active_beads - 1))
			bead.position = _HandDragIndicator._world_to_root_local(self, pts[sample_idx] as Vector3)
			bead.visible = true

	var target_local := _HandDragIndicator._world_to_root_local(self, preview.get("target_pos", Vector3.ZERO) as Vector3)
	_inner_disc.position = Vector3(target_local.x, target_local.y + 0.008, target_local.z)
	_outer_ring.position = Vector3(target_local.x, target_local.y + 0.004, target_local.z)
	_inner_disc.visible = true
	_outer_ring.visible = true
