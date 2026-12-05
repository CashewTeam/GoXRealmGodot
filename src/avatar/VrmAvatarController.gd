class_name VrmAvatarController
extends Node3D

const StickmanAvatar = preload("res://src/avatar/StickmanAvatar.gd")
const VrmLoader = preload("res://src/avatar/VrmLoader.gd")
const OscVmcCodec = preload("res://src/avatar/OscVmcCodec.gd")

signal avatar_changed()

var is_local_player: bool = false
var head_height: float = 1.95
var rest_eye_height: float = 1.52
var auto_blink_enabled: bool = true

var stickman: StickmanAvatar = null
var loaded_vrm: VrmLoader.LoadedVrmAvatar = null

var _blink_timer: float = 2.6
var _target_lip_level: float = 0.0
var _current_lip_level: float = 0.0
var _walk_phase: float = 0.0
var _idle_time: float = 0.0

var _current_norm_bones: Dictionary = {} # bone_name -> Quaternion
var _rest_hips_pos: Vector3 = Vector3.ZERO
var _last_sent_blends: Dictionary = {}

# Remote VMC targets
var _target_bone_quats: Dictionary = {} # bone_name -> Quaternion
var _target_hips_pos: Variant = null
var _target_blends: Dictionary = {}


func _init(p_is_local: bool = false, fallback_color: Color = Color(0.28, 0.56, 0.96, 1.0)) -> void:
	is_local_player = p_is_local
	stickman = StickmanAvatar.new(p_is_local, fallback_color)
	add_child(stickman)
	head_height = stickman.head_height
	rest_eye_height = stickman.rest_eye_height


func has_vrm() -> bool:
	return loaded_vrm != null and is_instance_valid(loaded_vrm.root)


func set_vrm_bytes(bytes: PackedByteArray, source_name: String = "avatar.vrm") -> Dictionary:
	var res := VrmLoader.load_vrm_from_bytes(bytes, source_name, is_local_player)
	if not bool(res.get("ok", false)):
		return res

	clear_vrm()
	loaded_vrm = res["avatar"]
	add_child(loaded_vrm.root)
	stickman.visible = false

	head_height = loaded_vrm.head_height
	rest_eye_height = loaded_vrm.rest_eye_height
	_current_norm_bones.clear()
	_target_bone_quats.clear()
	_target_hips_pos = null
	_target_blends.clear()
	_last_sent_blends.clear()

	if loaded_vrm.skeleton != null and loaded_vrm.bone_indices.has("hips"):
		var hips_idx: int = int(loaded_vrm.bone_indices["hips"])
		_rest_hips_pos = loaded_vrm.skeleton.get_bone_rest(hips_idx).origin
	else:
		_rest_hips_pos = Vector3(0.0, 0.9, 0.0)

	# Initialize neutral relaxed arm pose for local VRM so T-pose drops cleanly
	if is_local_player:
		_init_relaxed_pose()

	avatar_changed.emit()
	return res


func clear_vrm() -> void:
	if loaded_vrm != null:
		if is_instance_valid(loaded_vrm.root):
			loaded_vrm.root.queue_free()
		loaded_vrm = null
	_current_norm_bones.clear()
	_target_bone_quats.clear()
	_target_hips_pos = null
	_target_blends.clear()
	if stickman != null:
		stickman.visible = true
		head_height = stickman.head_height
		rest_eye_height = stickman.rest_eye_height
	avatar_changed.emit()


func set_camera_visibility(is_first_person: bool, hide_body_in_first_person: bool) -> void:
	if stickman != null:
		stickman.set_local_player(is_local_player, is_first_person and hide_body_in_first_person)
	if loaded_vrm != null:
		var layer := VrmLoader.LAYER_THIRD_PERSON if (is_local_player and is_first_person and hide_body_in_first_person) else VrmLoader.LAYER_WORLD
		for mesh in loaded_vrm.mesh_instances:
			if is_instance_valid(mesh):
				if is_local_player and is_first_person and hide_body_in_first_person:
					mesh.layers = VrmLoader.LAYER_THIRD_PERSON
				elif is_local_player:
					# Keep head hidden in 1P when VRM metadata set LAYER_THIRD_PERSON, or keep mesh layers as tagged
					if mesh.layers == VrmLoader.LAYER_THIRD_PERSON:
						pass
					else:
						mesh.layers = layer


func reset_spring_bones() -> void:
	if loaded_vrm != null:
		loaded_vrm.reset_spring_bones()


func set_voice_rms(rms: float) -> void:
	var normalized := clampf((rms - 0.015) * 8.5, 0.0, 1.0)
	_target_lip_level = maxf(_target_lip_level, normalized)


func update_local(dt: float, locomotion: Dictionary) -> void:
	if loaded_vrm == null or loaded_vrm.skeleton == null:
		stickman.update_local(dt, locomotion)
		return

	_idle_time += dt
	_step_local_procedural_pose(dt, locomotion)
	_apply_auto_blink(dt)
	_apply_lip_sync(dt)


func _init_relaxed_pose() -> void:
	_set_norm_bone_target("leftUpperArm", Quaternion.from_euler(Vector3(0.0, 0.0, 1.15)), 1.0)
	_set_norm_bone_target("rightUpperArm", Quaternion.from_euler(Vector3(0.0, 0.0, -1.15)), 1.0)


func _set_norm_bone_target(bone_name: String, q_norm: Quaternion, blend: float) -> void:
	if loaded_vrm == null or loaded_vrm.skeleton == null:
		return
	if not loaded_vrm.bone_indices.has(bone_name):
		return
	var idx: int = int(loaded_vrm.bone_indices[bone_name])
	var prev: Quaternion = _current_norm_bones.get(bone_name, Quaternion.IDENTITY)
	var next_q: Quaternion = prev.slerp(q_norm.normalized(), blend).normalized()
	_current_norm_bones[bone_name] = next_q

	var skel := loaded_vrm.skeleton
	var parent_idx := skel.get_bone_parent(idx)
	var g_parent_rest: Quaternion = loaded_vrm.rest_global_rots[parent_idx] if parent_idx >= 0 else Quaternion.IDENTITY
	var l_rest: Quaternion = loaded_vrm.rest_local_rots[idx]
	var pose_q := OscVmcCodec.normalized_rot_to_bone_pose(g_parent_rest, l_rest, next_q)
	skel.set_bone_pose_rotation(idx, pose_q)


func _step_local_procedural_pose(dt: float, locomotion: Dictionary) -> void:
	var speed: float = float(locomotion.get("move_speed", 0.0))
	var sprinting: bool = bool(locomotion.get("is_sprinting", false))
	var grounded: bool = bool(locomotion.get("is_grounded", true))
	var posture: String = str(locomotion.get("posture", "stand"))
	var look_pitch: float = float(locomotion.get("look_pitch", 0.0))

	var smooth := 1.0 - exp(-14.0 * dt)
	var hips_offset := Vector3.ZERO
	var spine_pitch := 0.0
	var chest_pitch := 0.0
	var leg_swing := 0.0
	var knee_base := 0.04
	var arm_down := 1.18

	if posture == "crouch":
		hips_offset.y = -0.36
		spine_pitch = 0.25
		knee_base = 0.72
	elif posture == "prone":
		hips_offset.y = -0.78
		spine_pitch = 1.28
		chest_pitch = -0.35

	var l_hip_x := -0.04
	var r_hip_x := -0.04
	var l_knee_x := knee_base
	var r_knee_x := knee_base
	var l_arm_x := 0.04
	var r_arm_x := 0.04
	var l_elbow_y := 0.18
	var r_elbow_y := -0.18

	if not grounded:
		l_hip_x = -0.35
		r_hip_x = 0.15
		l_knee_x = 0.75
		r_knee_x = 0.25
		arm_down = 0.75
	elif speed > 0.1:
		var freq := 10.0 if sprinting else 6.8
		_walk_phase += dt * freq
		var amp := 0.62 if sprinting else 0.42
		if posture == "crouch":
			amp = 0.30
		elif posture == "prone":
			amp = 0.18
		leg_swing = sin(_walk_phase) * amp
		l_hip_x += leg_swing
		r_hip_x -= leg_swing
		l_knee_x += maxf(0.0, -cos(_walk_phase)) * amp * 0.85
		r_knee_x += maxf(0.0, cos(_walk_phase)) * amp * 0.85
		l_arm_x = -leg_swing * 0.75
		r_arm_x = leg_swing * 0.75
		hips_offset.y += absf(cos(_walk_phase)) * 0.03
		if sprinting:
			spine_pitch += 0.14
	else:
		# Subtle idle breathing
		var breath := sin(_idle_time * 1.9) * 0.025
		chest_pitch += breath

	if loaded_vrm.bone_indices.has("hips"):
		var hips_idx: int = int(loaded_vrm.bone_indices["hips"])
		var cur_pos := loaded_vrm.skeleton.get_bone_pose_position(hips_idx)
		var target_pos := _rest_hips_pos + hips_offset
		loaded_vrm.skeleton.set_bone_pose_position(hips_idx, cur_pos.lerp(target_pos, smooth))

	_set_norm_bone_target("hips", Quaternion.IDENTITY, smooth)
	_set_norm_bone_target("spine", Quaternion.from_euler(Vector3(spine_pitch, 0.0, 0.0)), smooth)
	_set_norm_bone_target("chest", Quaternion.from_euler(Vector3(chest_pitch, 0.0, 0.0)), smooth)
	_set_norm_bone_target("neck", Quaternion.from_euler(Vector3(clampf(-look_pitch * 0.35, -0.5, 0.5), 0.0, 0.0)), smooth)
	_set_norm_bone_target("head", Quaternion.from_euler(Vector3(clampf(-look_pitch * 0.55, -0.8, 0.8), 0.0, 0.0)), smooth)

	# Note: in VRM1 normalized space (+Z forward, +Y up, +X left):
	# Rotating leftUpperArm down from T-pose (+X) toward -Y is +Z rotation (~ +1.15 rad)
	# Rotating rightUpperArm down from T-pose (-X) toward -Y is -Z rotation (~ -1.15 rad)
	_set_norm_bone_target("leftUpperArm", Quaternion.from_euler(Vector3(l_arm_x, 0.0, arm_down)), smooth)
	_set_norm_bone_target("rightUpperArm", Quaternion.from_euler(Vector3(r_arm_x, 0.0, -arm_down)), smooth)
	_set_norm_bone_target("leftLowerArm", Quaternion.from_euler(Vector3(0.0, -l_elbow_y, 0.0)), smooth)
	_set_norm_bone_target("rightLowerArm", Quaternion.from_euler(Vector3(0.0, -r_elbow_y, 0.0)), smooth)

	_set_norm_bone_target("leftUpperLeg", Quaternion.from_euler(Vector3(l_hip_x, 0.0, 0.0)), smooth)
	_set_norm_bone_target("rightUpperLeg", Quaternion.from_euler(Vector3(r_hip_x, 0.0, 0.0)), smooth)
	_set_norm_bone_target("leftLowerLeg", Quaternion.from_euler(Vector3(l_knee_x, 0.0, 0.0)), smooth)
	_set_norm_bone_target("rightLowerLeg", Quaternion.from_euler(Vector3(r_knee_x, 0.0, 0.0)), smooth)


func _apply_auto_blink(dt: float) -> void:
	if not auto_blink_enabled or loaded_vrm == null:
		return
	_blink_timer -= dt
	var blink_val := 0.0
	if _blink_timer <= 0.0:
		if _blink_timer > -0.14:
			blink_val = sin(((0.0 - _blink_timer) / 0.14) * PI)
		else:
			_blink_timer = 2.4 + randf() * 2.8
	loaded_vrm.set_expression("blink", blink_val)


func _apply_lip_sync(dt: float) -> void:
	if loaded_vrm == null:
		return
	var smooth := 1.0 - exp(-22.0 * dt)
	_current_lip_level += (_target_lip_level - _current_lip_level) * smooth
	_target_lip_level = maxf(0.0, _target_lip_level - dt * 4.5)
	if _current_lip_level > 0.01:
		loaded_vrm.set_expression("aa", _current_lip_level)
	elif _current_lip_level > 0.0:
		_current_lip_level = 0.0
		loaded_vrm.set_expression("aa", 0.0)


func sample_vmc_bundle() -> PackedByteArray:
	if loaded_vrm == null or loaded_vrm.skeleton == null:
		return PackedByteArray()

	var skel := loaded_vrm.skeleton
	var bones: Array = []
	for bone_name in OscVmcCodec.VRM_TO_GODOT_BONE.keys():
		if not loaded_vrm.bone_indices.has(bone_name):
			continue
		var idx: int = int(loaded_vrm.bone_indices[bone_name])
		var parent_idx := skel.get_bone_parent(idx)
		var g_parent_rest: Quaternion = loaded_vrm.rest_global_rots[parent_idx] if parent_idx >= 0 else Quaternion.IDENTITY
		var l_rest: Quaternion = loaded_vrm.rest_local_rots[idx]
		var q_pose := skel.get_bone_pose_rotation(idx)
		var q_norm := OscVmcCodec.bone_pose_to_normalized_rot(g_parent_rest, l_rest, q_pose)

		if not OscVmcCodec.is_core_bone(bone_name):
			if q_norm.angle_to(Quaternion.IDENTITY) < 1e-4:
				continue

		var vmc_pos := Vector3.ZERO
		if bone_name == "hips":
			var p := skel.get_bone_pose_position(idx)
			vmc_pos = OscVmcCodec.vrm1_to_vmc_position(p)

		bones.append({
			"bone": bone_name,
			"pos": vmc_pos,
			"rot": OscVmcCodec.vrm1_to_vmc_rotation(q_norm),
		})

	var blends: Dictionary = {}
	for expr_name in loaded_vrm.expressions.keys():
		var expr_data: Dictionary = loaded_vrm.expressions[expr_name]
		var val: float = float(expr_data.get("weight", 0.0))
		var prev: float = float(_last_sent_blends.get(expr_name, 0.0))
		if val > 0.005 or prev > 0.005 or expr_name == "blink":
			blends[expr_name] = val
			if val > 0.005:
				_last_sent_blends[expr_name] = val
			else:
				_last_sent_blends.erase(expr_name)

	return OscVmcCodec.pack_vmc_bundle(bones, blends)


func apply_vmc_packet(osc_bytes: PackedByteArray) -> void:
	var frame := OscVmcCodec.decode_vmc_packet(osc_bytes)
	var bones: Array = frame.get("bones", [])
	for b in bones:
		var bone_name := str(b.get("bone", ""))
		if bone_name.is_empty():
			continue
		var q_vmc: Quaternion = b.get("rot", Quaternion.IDENTITY)
		_target_bone_quats[bone_name] = OscVmcCodec.vmc_to_vrm1_rotation(q_vmc).normalized()
		if bone_name == "hips":
			var p_vmc: Vector3 = b.get("pos", Vector3.ZERO)
			if p_vmc.length_squared() > 1e-8:
				_target_hips_pos = OscVmcCodec.vmc_to_vrm1_position(p_vmc)

	var blends: Dictionary = frame.get("blends", {})
	for k in blends.keys():
		_target_blends[str(k)] = float(blends[k])


func update_remote(dt: float) -> void:
	if loaded_vrm == null or loaded_vrm.skeleton == null:
		return
	var alpha := 1.0 - exp(-18.0 * dt)
	var skel := loaded_vrm.skeleton
	for bone_name in _target_bone_quats.keys():
		if not loaded_vrm.bone_indices.has(bone_name):
			continue
		var target_q: Quaternion = _target_bone_quats[bone_name]
		var prev_q: Quaternion = _current_norm_bones.get(bone_name, Quaternion.IDENTITY)
		var next_q := prev_q.slerp(target_q, alpha).normalized()
		_current_norm_bones[bone_name] = next_q
		var idx: int = int(loaded_vrm.bone_indices[bone_name])
		var parent_idx := skel.get_bone_parent(idx)
		var g_parent_rest: Quaternion = loaded_vrm.rest_global_rots[parent_idx] if parent_idx >= 0 else Quaternion.IDENTITY
		var l_rest: Quaternion = loaded_vrm.rest_local_rots[idx]
		skel.set_bone_pose_rotation(idx, OscVmcCodec.normalized_rot_to_bone_pose(g_parent_rest, l_rest, next_q))

	if _target_hips_pos is Vector3 and loaded_vrm.bone_indices.has("hips"):
		var hips_idx: int = int(loaded_vrm.bone_indices["hips"])
		var cur_p := skel.get_bone_pose_position(hips_idx)
		skel.set_bone_pose_position(hips_idx, cur_p.lerp(_target_hips_pos, alpha))

	for k in _target_blends.keys():
		loaded_vrm.set_expression(str(k), float(_target_blends[k]))
	_apply_lip_sync(dt)
