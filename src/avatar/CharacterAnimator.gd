class_name CharacterAnimator
extends RefCounted

const OscVmcCodec = preload("res://src/avatar/OscVmcCodec.gd")
const VrmLoader = preload("res://src/avatar/VrmLoader.gd")

const DEFAULT_ANIM_JSON_PATH := "res://src/avatar/characterAnimations.json"
const JUMP_START_DURATION := 0.16
const LAND_DURATION := 0.18

var anim_set: Dictionary = {}
var current_state: String = "idle"
var state_phase: float = 0.0
var _jump_start_timer: float = 0.0
var _land_timer: float = 0.0

var _blend_elapsed: float = 0.0
var _blend_duration: float = 0.0
var _from_hips_pos: Vector3 = Vector3(0.0, 0.9, 0.0)
var _from_bone_quats: Dictionary = {} # bone_name -> Quaternion
var _curr_hips_pos: Vector3 = Vector3(0.0, 0.9, 0.0)
var _curr_bone_quats: Dictionary = {} # bone_name -> Quaternion
var _target_hips_pos: Vector3 = Vector3(0.0, 0.9, 0.0)
var _target_bone_quats: Dictionary = {} # bone_name -> Quaternion
var _has_evaluated: bool = false
var _time_since_gait: float = 99.0
var _last_gait_phase: float = 0.0


func _init(custom_anim_set: Dictionary = {}) -> void:
	if not custom_anim_set.is_empty():
		anim_set = custom_anim_set
	else:
		anim_set = _load_default_anim_set()


static func _load_default_anim_set() -> Dictionary:
	var txt := FileAccess.get_file_as_string(DEFAULT_ANIM_JSON_PATH)
	if txt.is_empty():
		push_warning("CharacterAnimator: failed to read " + DEFAULT_ANIM_JSON_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed as Dictionary
	push_warning("CharacterAnimator: failed to parse " + DEFAULT_ANIM_JSON_PATH)
	return {}


static func quat_from_euler_xyz(rx: float, ry: float, rz: float) -> Quaternion:
	# Three.js Euler default order is intrinsic XYZ (qx * qy * qz), whereas Godot Quaternion.from_euler uses YXZ.
	return (Quaternion(Vector3.RIGHT, rx) * Quaternion(Vector3.UP, ry) * Quaternion(Vector3.BACK, rz)).normalized()


static func _evaluate_wave(phase: float, wave_shape: String) -> float:
	match wave_shape:
		"cos":
			return cos(phase)
		"absSin":
			return absf(sin(phase))
		"posSin":
			return maxf(0.0, sin(phase))
		"negSin":
			return maxf(0.0, -sin(phase))
		_:
			return sin(phase)


static func _accumulate_waves(base_val: Variant, waves_val: Variant, phase: float, amp_scale: float = 1.0) -> Vector3:
	var x := 0.0
	var y := 0.0
	var z := 0.0
	if typeof(base_val) == TYPE_ARRAY and (base_val as Array).size() >= 3:
		var b: Array = base_val
		x = float(b[0])
		y = float(b[1])
		z = float(b[2])
	if typeof(waves_val) == TYPE_ARRAY:
		for w_var in (waves_val as Array):
			if typeof(w_var) != TYPE_DICTIONARY:
				continue
			var w: Dictionary = w_var
			var freq_mul := float(w.get("freqMul", 1.0))
			var offset := float(w.get("phaseOffset", 0.0))
			var amp := float(w.get("amp", 0.0))
			var shape := str(w.get("wave", "sin"))
			var delta := amp * amp_scale * _evaluate_wave(phase * freq_mul + offset, shape)
			var axis := str(w.get("axis", "x"))
			if axis == "x":
				x += delta
			elif axis == "y":
				y += delta
			else:
				z += delta
	return Vector3(x, y, z)


func reset(state_name: String = "idle") -> void:
	current_state = state_name
	state_phase = 0.0
	_jump_start_timer = 0.0
	_land_timer = 0.0
	_blend_elapsed = 0.0
	_blend_duration = 0.0
	_from_bone_quats.clear()
	_curr_bone_quats.clear()
	_target_bone_quats.clear()
	_has_evaluated = false
	_time_since_gait = 99.0
	_last_gait_phase = 0.0


func lookup_transition_duration(from_state: String, to_state: String) -> float:
	var trans_map: Variant = anim_set.get("transitions", {})
	if typeof(trans_map) == TYPE_DICTIONARY:
		var m: Dictionary = trans_map
		var exact_key := "%s->%s" % [from_state, to_state]
		if m.has(exact_key):
			return float(m[exact_key])
		var wild_from := "*->%s" % to_state
		if m.has(wild_from):
			return float(m[wild_from])
		var wild_to := "%s->*" % from_state
		if m.has(wild_to):
			return float(m[wild_to])
	return float(anim_set.get("defaultTransitionSec", 0.18))


func resolve_state(input: Dictionary, dt: float) -> String:
	var just_jumped := bool(input.get("just_jumped", false))
	var just_landed := bool(input.get("just_landed", false))
	var posture := str(input.get("posture", "stand"))
	var grounded := bool(input.get("is_grounded", true))
	var vert_vel := float(input.get("vertical_velocity", 0.0))
	var move_speed := float(input.get("move_speed", 0.0))
	var is_sprinting := bool(input.get("is_sprinting", false))

	if just_jumped:
		_jump_start_timer = JUMP_START_DURATION
		_land_timer = 0.0
	if just_landed and posture != "prone":
		_land_timer = LAND_DURATION
		_jump_start_timer = 0.0

	if not grounded:
		if _jump_start_timer > 0.0:
			_jump_start_timer = maxf(0.0, _jump_start_timer - dt)
			if vert_vel > 0.6:
				return "jumpStart"
		return "jumpAir"

	_jump_start_timer = 0.0
	var was_moving := current_state == "walk" or current_state == "run" or current_state == "crouchWalk" or current_state == "proneCrawl"
	var moving := move_speed > (0.14 if was_moving else 0.28)

	if posture == "prone":
		_land_timer = 0.0
		return "proneCrawl" if moving else "proneIdle"

	if posture == "crouch":
		if _land_timer > 0.0:
			_land_timer = maxf(0.0, _land_timer - dt)
		return "crouchWalk" if moving else "crouchIdle"

	if _land_timer > 0.0:
		_land_timer = maxf(0.0, _land_timer - dt)
		if not moving:
			return "land"
		_land_timer = 0.0

	if not moving:
		return "idle"
	var run_thresh := 4.5 if current_state == "run" else 5.2
	if is_sprinting or move_speed > run_thresh:
		return "run"
	return "walk"


func evaluate_pose(
	state_name: String,
	phase: float,
	rest_hips_pos: Vector3,
	look_pitch: float,
	out_quats: Dictionary,
	wave_amp_scale: float = 1.0
) -> Vector3:
	var states_dict: Dictionary = anim_set.get("states", {})
	var clip: Dictionary = states_dict.get(state_name, states_dict.get("idle", {}))
	if clip.is_empty():
		out_quats.clear()
		return rest_hips_pos

	var hips_spec: Dictionary = clip.get("hipsPosition", {})
	var h_delta := _accumulate_waves(hips_spec.get("offset", null), hips_spec.get("waves", null), phase, wave_amp_scale)
	var y_scale := float(hips_spec.get("yScale", 1.0))
	var out_hips := Vector3(
		rest_hips_pos.x + h_delta.x,
		maxf(0.08, rest_hips_pos.y * y_scale + h_delta.y),
		rest_hips_pos.z + h_delta.z
	)

	out_quats.clear()
	var bones_dict: Variant = clip.get("bones", {})
	if typeof(bones_dict) == TYPE_DICTIONARY:
		for bone_key in (bones_dict as Dictionary).keys():
			var track: Dictionary = bones_dict[bone_key]
			var rot_vec := _accumulate_waves(track.get("base", null), track.get("waves", null), phase, wave_amp_scale)
			out_quats[str(bone_key)] = quat_from_euler_xyz(rot_vec.x, rot_vec.y, rot_vec.z)

	var hand_profiles: Variant = anim_set.get("handProfiles", {})
	var profile_name := str(clip.get("handProfile", "relaxed"))
	if typeof(hand_profiles) == TYPE_DICTIONARY and (hand_profiles as Dictionary).has(profile_name):
		var hand_pose: Dictionary = hand_profiles[profile_name]
		for finger_bone in hand_pose.keys():
			var f_name := str(finger_bone)
			if out_quats.has(f_name):
				continue
			var r_arr: Array = hand_pose[finger_bone]
			if r_arr.size() >= 3:
				out_quats[f_name] = quat_from_euler_xyz(float(r_arr[0]), float(r_arr[1]), float(r_arr[2]))

	var pitch_weight := float(clip.get("lookPitchWeight", 0.5))
	var clamped_pitch := clampf(look_pitch * pitch_weight, -0.65, 0.65)
	if absf(clamped_pitch) > 1e-4:
		var head_q: Quaternion = out_quats.get("head", Quaternion.IDENTITY)
		var pitch_q := quat_from_euler_xyz(clamped_pitch, 0.0, 0.0)
		out_quats["head"] = (head_q * pitch_q).normalized()

	return out_hips


func update(
	loaded_vrm: VrmLoader.LoadedVrmAvatar,
	rest_hips_pos: Vector3,
	dt: float,
	input: Dictionary
) -> String:
	if anim_set.is_empty():
		return current_state

	var safe_dt := clampf(dt, 0.0, 0.1)
	var next_state := resolve_state(input, safe_dt)
	var states_dict: Dictionary = anim_set.get("states", {})

	if not _has_evaluated:
		current_state = next_state
		_has_evaluated = true
	elif next_state != current_state:
		var prev_clip: Dictionary = states_dict.get(current_state, {})
		var next_clip: Dictionary = states_dict.get(next_state, {})
		_from_hips_pos = _curr_hips_pos
		_from_bone_quats.clear()
		for b_key in _curr_bone_quats.keys():
			_from_bone_quats[b_key] = _curr_bone_quats[b_key]

		_blend_duration = maxf(0.01, lookup_transition_duration(current_state, next_state))
		_blend_elapsed = 0.0

		var prev_gait := str(prev_clip.get("syncPhaseGroup", ""))
		var next_gait := str(next_clip.get("syncPhaseGroup", ""))
		var keep_recent_gait := next_gait == "gait" and _time_since_gait <= 0.45
		if prev_gait.is_empty() or prev_gait != next_gait:
			state_phase = _last_gait_phase if keep_recent_gait else 0.0
		current_state = next_state

	var active_clip: Dictionary = states_dict.get(current_state, states_dict.get("idle", {}))
	var in_gait := str(active_clip.get("syncPhaseGroup", "")) == "gait"
	if in_gait:
		_time_since_gait = 0.0
	else:
		_time_since_gait = minf(99.0, _time_since_gait + safe_dt)

	var freq := float(active_clip.get("freq", 2.0))
	var speed_scale := float(active_clip.get("speedFreqScale", 0.0))
	var move_speed := maxf(0.0, float(input.get("move_speed", 0.0)))
	var cadence_scale := 1.0
	var wave_amp_scale := 1.0
	if current_state == "walk":
		cadence_scale = clampf(0.45 + 0.55 * (move_speed / 3.6), 0.45, 1.0)
		wave_amp_scale = clampf(0.35 + 0.65 * (move_speed / 2.8), 0.35, 1.0)
	state_phase += safe_dt * (freq + speed_scale * move_speed) * cadence_scale
	if in_gait:
		_last_gait_phase = state_phase

	var look_pitch := float(input.get("look_pitch", 0.0))
	_target_hips_pos = evaluate_pose(current_state, state_phase, rest_hips_pos, look_pitch, _target_bone_quats, wave_amp_scale)

	var alpha := 1.0
	if _blend_duration > 0.0 and _blend_elapsed < _blend_duration:
		_blend_elapsed += safe_dt
		var u := clampf(_blend_elapsed / _blend_duration, 0.0, 1.0)
		alpha = u * u * (3.0 - 2.0 * u)

	if alpha < 1.0:
		_curr_hips_pos = _from_hips_pos.lerp(_target_hips_pos, alpha)
	else:
		_curr_hips_pos = _target_hips_pos
		_blend_duration = 0.0

	var animated_bones: Dictionary = {}
	for b in _target_bone_quats.keys():
		animated_bones[b] = true
	for b in _curr_bone_quats.keys():
		animated_bones[b] = true
	if alpha < 1.0:
		for b in _from_bone_quats.keys():
			animated_bones[b] = true

	for b_var in animated_bones.keys():
		var bone_name := str(b_var)
		var target_q: Quaternion = _target_bone_quats.get(bone_name, Quaternion.IDENTITY)
		var out_q: Quaternion
		if alpha < 1.0:
			var from_q: Quaternion = _from_bone_quats.get(bone_name, Quaternion.IDENTITY)
			out_q = from_q.slerp(target_q, alpha).normalized()
			_curr_bone_quats[bone_name] = out_q
		elif not _target_bone_quats.has(bone_name):
			out_q = Quaternion.IDENTITY
			_curr_bone_quats.erase(bone_name)
		else:
			out_q = target_q
			_curr_bone_quats[bone_name] = out_q

		if loaded_vrm != null and loaded_vrm.skeleton != null and loaded_vrm.bone_indices.has(bone_name):
			var idx: int = int(loaded_vrm.bone_indices[bone_name])
			var skel := loaded_vrm.skeleton
			var p_idx := skel.get_bone_parent(idx)
			var g_parent_rest: Quaternion = loaded_vrm.rest_global_rots[p_idx] if p_idx >= 0 else Quaternion.IDENTITY
			var l_rest: Quaternion = loaded_vrm.rest_local_rots[idx]
			skel.set_bone_pose_rotation(idx, OscVmcCodec.normalized_rot_to_bone_pose(g_parent_rest, l_rest, out_q))

	if loaded_vrm != null and loaded_vrm.skeleton != null and loaded_vrm.bone_indices.has("hips"):
		var hips_idx: int = int(loaded_vrm.bone_indices["hips"])
		loaded_vrm.skeleton.set_bone_pose_position(hips_idx, _curr_hips_pos)

	return current_state
