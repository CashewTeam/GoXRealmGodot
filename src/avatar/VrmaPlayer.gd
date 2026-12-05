class_name VrmaPlayer
extends RefCounted

const OscVmcCodec = preload("res://src/avatar/OscVmcCodec.gd")
const VrmLoader = preload("res://src/avatar/VrmLoader.gd")

class BoneTrackBinding:
	extends RefCounted
	var bone_name: String = ""
	var rot_track_idx: int = -1
	var pos_track_idx: int = -1
	var g_parent_rest: Quaternion = Quaternion.IDENTITY
	var l_rest: Quaternion = Quaternion.IDENTITY
	var p_rest: Vector3 = Vector3.ZERO

class ExprTrackBinding:
	extends RefCounted
	var expr_name: String = ""
	var pos_track_idx: int = -1

var source_name: String = ""
var clip_name: String = ""
var animation: Animation = null
var duration: float = 0.0
var current_time: float = 0.0
var speed: float = 1.0
var loop: bool = true
var playing: bool = false
var active_pose: bool = false

var _bone_bindings: Array[BoneTrackBinding] = []
var _expr_bindings: Array[ExprTrackBinding] = []
var _hips_rest_world_y: float = 0.9


func has_clip() -> bool:
	return animation != null and not _bone_bindings.is_empty()


func is_playing() -> bool:
	return playing and has_clip()


func play() -> void:
	if not has_clip():
		return
	playing = true
	active_pose = true


func pause() -> void:
	playing = false


func stop() -> void:
	playing = false
	active_pose = false
	current_time = 0.0


func clear() -> void:
	stop()
	animation = null
	source_name = ""
	clip_name = ""
	duration = 0.0
	_bone_bindings.clear()
	_expr_bindings.clear()


func get_source_name() -> String:
	return source_name


func set_loop(v: bool) -> void:
	loop = v


func set_speed(s: float) -> void:
	speed = clampf(s, 0.05, 4.0)


func seek(t: float) -> void:
	if duration > 0.0:
		current_time = clampf(t, 0.0, duration)
	else:
		current_time = 0.0


func get_time() -> float:
	return current_time


func get_duration() -> float:
	return duration


func get_bound_bone_names() -> Array[String]:
	var out: Array[String] = []
	for b in _bone_bindings:
		out.append(b.bone_name)
	return out


func load_from_bytes(bytes: PackedByteArray, p_source_name: String = "anim.vrma") -> Dictionary:
	clear()
	if bytes.is_empty():
		return {"ok": false, "error": "empty VRMA byte array"}
	source_name = p_source_name

	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_buffer(bytes, "", state, VrmLoader.IMPORT_USE_NAMED_SKIN_BINDS)
	if err != OK:
		return {"ok": false, "error": "GLTFDocument failed to parse VRMA (err=%d)" % err}

	var root_node := gltf.generate_scene(state)
	if root_node == null or not (root_node is Node3D):
		if root_node != null:
			root_node.free()
		return {"ok": false, "error": "failed to generate VRMA scene"}

	var root3d := root_node as Node3D
	var players := root3d.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty() or not (players[0] is AnimationPlayer):
		root3d.free()
		return {"ok": false, "error": "VRMA contains no AnimationPlayer"}

	var ap := players[0] as AnimationPlayer
	var anim_list := ap.get_animation_list()
	if anim_list.is_empty():
		root3d.free()
		return {"ok": false, "error": "VRMA AnimationPlayer has no animation clips"}

	var raw_anim := ap.get_animation(anim_list[0])
	if raw_anim == null:
		root3d.free()
		return {"ok": false, "error": "VRMA animation resource is null"}

	var anim_copy := raw_anim.duplicate(true) as Animation
	var track_by_key: Dictionary = {} # "type:path_str" -> track_idx
	for ti in range(anim_copy.get_track_count()):
		var t_type := anim_copy.track_get_type(ti)
		var t_path := str(anim_copy.track_get_path(ti))
		track_by_key["%d:%s" % [int(t_type), t_path]] = ti

	var vrma_ext: Dictionary = state.json.get("extensions", {}).get("VRMC_vrm_animation", {})
	var human_bones: Dictionary = vrma_ext.get("humanoid", {}).get("humanBones", {})

	for bone_key in human_bones.keys():
		var b_name := str(bone_key)
		var entry: Variant = human_bones[bone_key]
		if typeof(entry) != TYPE_DICTIONARY or not (entry as Dictionary).has("node"):
			continue
		var gltf_node_idx := int((entry as Dictionary)["node"])
		var scene_node := state.get_scene_node(gltf_node_idx) as Node3D
		if scene_node == null:
			continue

		var path_str := str(root3d.get_path_to(scene_node))
		var rot_idx := int(track_by_key.get("%d:%s" % [int(Animation.TYPE_ROTATION_3D), path_str], -1))
		var pos_idx := int(track_by_key.get("%d:%s" % [int(Animation.TYPE_POSITION_3D), path_str], -1))
		if rot_idx < 0 and pos_idx < 0:
			continue

		var g_parent_rest := _compute_parent_global_rot(root3d, scene_node)
		var l_rest := scene_node.quaternion.normalized()
		if b_name == "hips":
			_hips_rest_world_y = _compute_node_world_y(root3d, scene_node)

		var binding := BoneTrackBinding.new()
		binding.bone_name = b_name
		binding.rot_track_idx = rot_idx
		binding.pos_track_idx = pos_idx
		binding.g_parent_rest = g_parent_rest
		binding.l_rest = l_rest
		binding.p_rest = scene_node.position
		_bone_bindings.append(binding)

	# Bind optional expression proxy nodes (position.x stores weight)
	var expr_ext: Dictionary = vrma_ext.get("expressions", {})
	for bucket_name in ["preset", "custom"]:
		var bucket: Variant = expr_ext.get(bucket_name, {})
		if typeof(bucket) != TYPE_DICTIONARY:
			continue
		for expr_key in (bucket as Dictionary).keys():
			var e_entry: Variant = bucket[expr_key]
			if typeof(e_entry) != TYPE_DICTIONARY or not (e_entry as Dictionary).has("node"):
				continue
			var e_node := state.get_scene_node(int((e_entry as Dictionary)["node"])) as Node3D
			if e_node == null:
				continue
			var e_path := str(root3d.get_path_to(e_node))
			var e_track := int(track_by_key.get("%d:%s" % [int(Animation.TYPE_POSITION_3D), e_path], -1))
			if e_track >= 0:
				var eb := ExprTrackBinding.new()
				eb.expr_name = str(expr_key)
				eb.pos_track_idx = e_track
				_expr_bindings.append(eb)

	root3d.free()

	if _bone_bindings.is_empty():
		return {"ok": false, "error": "no matching VRMC_vrm_animation bone tracks in " + source_name}

	animation = anim_copy
	clip_name = str(anim_list[0]) if not str(anim_list[0]).is_empty() else source_name
	duration = maxf(0.001, anim_copy.length)
	current_time = 0.0
	active_pose = true
	playing = true
	return {
		"ok": true,
		"clip_name": clip_name,
		"duration": duration,
		"bone_count": _bone_bindings.size(),
		"expr_count": _expr_bindings.size(),
	}


static func _compute_parent_global_rot(root: Node3D, node: Node3D) -> Quaternion:
	var q := Quaternion.IDENTITY
	var cur := node.get_parent()
	while cur != null and cur != root:
		if cur is Node3D:
			q = (cur as Node3D).quaternion.normalized() * q
		cur = cur.get_parent()
	return q.normalized()


static func _compute_node_world_y(root: Node3D, node: Node3D) -> float:
	var y := 0.0
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D:
			y += (cur as Node3D).position.y
		cur = cur.get_parent()
	return maxf(0.1, y)


func update(
	loaded_vrm: VrmLoader.LoadedVrmAvatar,
	rest_hips_pos: Vector3,
	dt: float
) -> bool:
	if not active_pose or not has_clip() or loaded_vrm == null or loaded_vrm.skeleton == null:
		return false

	if playing:
		current_time += maxf(0.0, dt) * speed
		if current_time >= duration:
			if loop:
				current_time = fmod(current_time, duration)
			else:
				current_time = duration
				playing = false

	var skel := loaded_vrm.skeleton
	var hips_scale := rest_hips_pos.y / maxf(0.1, _hips_rest_world_y)

	for b in _bone_bindings:
		if not loaded_vrm.bone_indices.has(b.bone_name):
			continue
		var target_idx: int = int(loaded_vrm.bone_indices[b.bone_name])
		if b.rot_track_idx >= 0:
			var q_anim := animation.rotation_track_interpolate(b.rot_track_idx, current_time).normalized()
			var q_norm := OscVmcCodec.bone_pose_to_normalized_rot(b.g_parent_rest, b.l_rest, q_anim)
			var p_idx := skel.get_bone_parent(target_idx)
			var t_parent_rest: Quaternion = loaded_vrm.rest_global_rots[p_idx] if p_idx >= 0 else Quaternion.IDENTITY
			var t_l_rest: Quaternion = loaded_vrm.rest_local_rots[target_idx]
			skel.set_bone_pose_rotation(target_idx, OscVmcCodec.normalized_rot_to_bone_pose(t_parent_rest, t_l_rest, q_norm))

		if b.bone_name == "hips" and b.pos_track_idx >= 0:
			var p_anim := animation.position_track_interpolate(b.pos_track_idx, current_time)
			var pos_delta := (p_anim - b.p_rest) * hips_scale
			skel.set_bone_pose_position(target_idx, rest_hips_pos + pos_delta)

	for eb in _expr_bindings:
		var w := clampf(animation.position_track_interpolate(eb.pos_track_idx, current_time).x, 0.0, 1.0)
		loaded_vrm.set_expression(eb.expr_name, w)

	return true
