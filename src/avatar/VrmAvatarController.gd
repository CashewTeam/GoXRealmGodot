class_name VrmAvatarController
extends Node3D

const StickmanAvatar = preload("res://src/avatar/StickmanAvatar.gd")
const VrmLoader = preload("res://src/avatar/VrmLoader.gd")
const OscVmcCodec = preload("res://src/avatar/OscVmcCodec.gd")
const CharacterAnimator = preload("res://src/avatar/CharacterAnimator.gd")
const VrmaPlayer = preload("res://src/avatar/VrmaPlayer.gd")
const XrAvatarIKScript = preload("res://src/xr/XrAvatarIK.gd")

const UPPER_BODY_VMC_BONES: Dictionary = {
	"spine": true,
	"chest": true,
	"upperChest": true,
	"neck": true,
	"head": true,
	"leftEye": true,
	"rightEye": true,
	"jaw": true,
	"leftShoulder": true,
	"leftUpperArm": true,
	"leftLowerArm": true,
	"leftHand": true,
	"rightShoulder": true,
	"rightUpperArm": true,
	"rightLowerArm": true,
	"rightHand": true,
	"leftThumbMetacarpal": true,
	"leftThumbProximal": true,
	"leftThumbDistal": true,
	"leftIndexProximal": true,
	"leftIndexIntermediate": true,
	"leftIndexDistal": true,
	"leftMiddleProximal": true,
	"leftMiddleIntermediate": true,
	"leftMiddleDistal": true,
	"leftRingProximal": true,
	"leftRingIntermediate": true,
	"leftRingDistal": true,
	"leftLittleProximal": true,
	"leftLittleIntermediate": true,
	"leftLittleDistal": true,
	"rightThumbMetacarpal": true,
	"rightThumbProximal": true,
	"rightThumbDistal": true,
	"rightIndexProximal": true,
	"rightIndexIntermediate": true,
	"rightIndexDistal": true,
	"rightMiddleProximal": true,
	"rightMiddleIntermediate": true,
	"rightMiddleDistal": true,
	"rightRingProximal": true,
	"rightRingIntermediate": true,
	"rightRingDistal": true,
	"rightLittleProximal": true,
	"rightLittleIntermediate": true,
	"rightLittleDistal": true,
}

class BotExpressionMixer:
	extends RefCounted
	# expr_name -> {target, current, hold_remaining, fade_sec, phase ("in"|"hold"|"out")}
	var _tracks: Dictionary = {}

	func set_expressions(blends: Dictionary, duration_ms: float = 0.0, fade_ms: float = 250.0) -> Dictionary:
		var fade_sec: float = clampf(fade_ms if is_finite(fade_ms) else 250.0, 0.0, 5000.0) / 1000.0
		var hold_sec: float = (duration_ms / 1000.0) if (is_finite(duration_ms) and duration_ms > 0.0) else INF

		var clean: Dictionary = {}
		for k in blends.keys():
			var expr_name := str(k).strip_edges()
			var raw_v: Variant = blends[k]
			if expr_name.is_empty() or not (raw_v is float or raw_v is int):
				continue
			var fv := float(raw_v)
			if not is_finite(fv):
				continue
			var val := clampf(fv, 0.0, 1.0)
			if val > 0.001:
				clean[expr_name] = val

		if clean.is_empty():
			if fade_sec <= 0.001:
				for k in _tracks.keys():
					var tr: Dictionary = _tracks[k]
					tr["target"] = 0.0
					tr["current"] = 0.0
					tr["phase"] = "out"
				_tracks.clear()
				return {}
			for k in _tracks.keys():
				var tr: Dictionary = _tracks[k]
				tr["target"] = 0.0
				tr["fade_sec"] = fade_sec
				tr["phase"] = "out"
			return get_active_snapshot()

		for k in _tracks.keys():
			if not clean.has(k):
				var tr: Dictionary = _tracks[k]
				tr["target"] = 0.0
				tr["fade_sec"] = fade_sec
				tr["phase"] = "out"

		for expr_name in clean.keys():
			var target_val: float = float(clean[expr_name])
			var start_curr: float = float((_tracks[expr_name] as Dictionary).get("current", 0.0)) if _tracks.has(expr_name) else 0.0
			var immediate := fade_sec <= 0.001
			_tracks[expr_name] = {
				"target": target_val,
				"current": target_val if immediate else start_curr,
				"hold_remaining": hold_sec,
				"fade_sec": fade_sec,
				"phase": "hold" if immediate else "in",
			}
		return get_active_snapshot()

	func update(dt: float) -> Dictionary:
		var safe_dt := clampf(dt, 0.0, 0.2)
		var values: Dictionary = {}
		var cleared: Array[String] = []
		var to_erase: Array[String] = []

		for expr_name in _tracks.keys():
			var tr: Dictionary = _tracks[expr_name]
			var fade_sec: float = float(tr.get("fade_sec", 0.25))
			var step_rate: float = (safe_dt / fade_sec) if fade_sec > 0.001 else 1.0
			var phase: String = str(tr.get("phase", "hold"))
			var curr: float = float(tr.get("current", 0.0))
			var target: float = float(tr.get("target", 0.0))

			if phase == "in":
				if fade_sec <= 0.001:
					curr = target
					phase = "hold"
				else:
					curr += (target - curr) * clampf(step_rate * 2.2, 0.0, 1.0)
					if absf(target - curr) <= 0.015:
						curr = target
						phase = "hold"

			if phase == "hold":
				curr = target
				var hold_rem: float = float(tr.get("hold_remaining", INF))
				if is_finite(hold_rem):
					hold_rem -= safe_dt
					tr["hold_remaining"] = hold_rem
					if hold_rem <= 0.0:
						target = 0.0
						phase = "out"

			if phase == "out":
				if fade_sec <= 0.001:
					curr = 0.0
				else:
					curr -= maxf(0.01, curr) * clampf(step_rate * 2.2, 0.0, 1.0)
				if curr <= 0.005:
					to_erase.append(str(expr_name))
					cleared.append(str(expr_name))
					continue

			tr["current"] = curr
			tr["target"] = target
			tr["phase"] = phase
			values[str(expr_name)] = clampf(curr, 0.0, 1.0)

		for expr_name in to_erase:
			_tracks.erase(expr_name)
		return {"values": values, "cleared": cleared}

	func get_active_snapshot() -> Dictionary:
		var out: Dictionary = {}
		for k in _tracks.keys():
			var tr: Dictionary = _tracks[k]
			var v := float(tr.get("current", 0.0))
			if v <= 0.001 and float(tr.get("target", 0.0)) > 0.001:
				v = float(tr.get("target", 0.0))
			if v > 0.001:
				out[str(k)] = roundf(v * 1000.0) / 1000.0
		return out

	func clear() -> Array[String]:
		var cleared: Array[String] = []
		for k in _tracks.keys():
			cleared.append(str(k))
		_tracks.clear()
		return cleared

signal avatar_changed()

var is_custom_vrm: bool = false
var is_local_player: bool = false
var head_height: float = 1.80
var rest_eye_height: float = 1.54
var auto_blink_enabled: bool = true
var lip_sync_enabled: bool = true
var lip_gain: float = 5.5
var avatar_label: String = "默认占位体"

var loaded_vrm: VrmLoader.LoadedVrmAvatar = null
var character_animator: CharacterAnimator = CharacterAnimator.new()
var vrma_player: VrmaPlayer = VrmaPlayer.new()
var xr_ik_active: bool = false
var xr_ik: XrAvatarIKScript = XrAvatarIKScript.new()
var manual_expressions: Dictionary = {} # expr_name -> float
var bot_expression_mixer: BotExpressionMixer = BotExpressionMixer.new()
var ext_vmc_blend_mode: String = "upper_body"

var _blink_timer: float = 2.6
var _target_lip_level: float = 0.0
var _current_lip_level: float = 0.0
var _last_raw_rms: float = 0.0
var _walk_phase: float = 0.0
var _idle_time: float = 0.0

var _ext_vmc_last_ms: int = 0
var _ext_vmc_bones: Dictionary = {}
var _ext_vmc_hips_pos: Variant = null
var _ext_vmc_blends: Dictionary = {}
var _prev_ext_vmc_blends: Dictionary = {}
var _ext_vmc_weight: float = 0.0
var _active_bot_blends: Dictionary = {}

var _current_norm_bones: Dictionary = {} # bone_name -> Quaternion
var _rest_hips_pos: Vector3 = Vector3.ZERO
var _last_sent_blends: Dictionary = {}

# Remote VMC targets
var _target_bone_quats: Dictionary = {} # bone_name -> Quaternion
var _target_hips_pos: Variant = null
var _target_blends: Dictionary = {}


func _init(p_is_local: bool = false, _fallback_color: Color = Color(0.28, 0.56, 0.96, 1.0)) -> void:
	is_local_player = p_is_local
	_mount_stickman()


func has_vrm() -> bool:
	return is_custom_vrm and loaded_vrm != null and is_instance_valid(loaded_vrm.root)


func _mount_stickman() -> void:
	if loaded_vrm != null and is_instance_valid(loaded_vrm.root):
		if loaded_vrm.root.get_parent() != null:
			loaded_vrm.root.get_parent().remove_child(loaded_vrm.root)
		loaded_vrm.root.queue_free()
	loaded_vrm = StickmanAvatar.build_stickman_avatar(is_local_player)
	is_custom_vrm = false
	avatar_label = "默认占位体"
	add_child(loaded_vrm.root)
	if loaded_vrm.skeleton != null:
		loaded_vrm.skeleton.reset_bone_poses()
	head_height = loaded_vrm.head_height
	rest_eye_height = loaded_vrm.rest_eye_height
	_rest_hips_pos = Vector3(0.0, 0.92, 0.0)
	_current_norm_bones.clear()
	_target_bone_quats.clear()
	_target_hips_pos = null
	_target_blends.clear()
	_last_sent_blends.clear()
	character_animator.reset("idle")
	character_animator.update(loaded_vrm, _rest_hips_pos, 0.016, {"move_speed": 0.0, "is_grounded": true, "posture": "stand"})
	xr_ik.bind_avatar(loaded_vrm)


func set_vrm_bytes(bytes: PackedByteArray, source_name: String = "avatar.vrm") -> Dictionary:
	var res := VrmLoader.load_vrm_from_bytes(bytes, source_name, is_local_player)
	return apply_vrm(res, source_name)


func apply_vrm(res: Dictionary, source_name: String) -> Dictionary:
	if not bool(res.get("ok", false)):
		return res

	if loaded_vrm != null and is_instance_valid(loaded_vrm.root):
		if loaded_vrm.root.get_parent() != null:
			loaded_vrm.root.get_parent().remove_child(loaded_vrm.root)
		loaded_vrm.root.queue_free()

	loaded_vrm = res["avatar"]
	is_custom_vrm = true
	avatar_label = source_name
	for mesh in loaded_vrm.mesh_instances:
		if not is_instance_valid(mesh):
			continue
		if mesh.layers == VrmLoader.LAYER_THIRD_PERSON:
			mesh.set_meta("third_person_only", true)
		elif mesh.layers == VrmLoader.LAYER_FIRST_PERSON:
			mesh.set_meta("first_person_only", true)
	add_child(loaded_vrm.root)
	if loaded_vrm.skeleton != null:
		loaded_vrm.skeleton.reset_bone_poses()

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

	character_animator.reset("idle")
	if is_local_player:
		character_animator.update(loaded_vrm, _rest_hips_pos, 0.016, {"move_speed": 0.0, "is_grounded": true, "posture": "stand"})
	xr_ik.bind_avatar(loaded_vrm)

	avatar_changed.emit()
	return res


func clear_vrm() -> void:
	_mount_stickman()
	avatar_changed.emit()


func set_camera_visibility(is_first_person: bool, hide_body_in_first_person: bool) -> void:
	if loaded_vrm == null:
		return
	for mesh in loaded_vrm.mesh_instances:
		if not is_instance_valid(mesh):
			continue
		var head_only: bool = bool(mesh.get_meta("third_person_only", false))
		var first_person_only: bool = bool(mesh.get_meta("first_person_only", false))
		if is_local_player:
			if head_only:
				mesh.layers = VrmLoader.LAYER_THIRD_PERSON
			elif first_person_only:
				mesh.layers = VrmLoader.LAYER_THIRD_PERSON if (is_first_person and hide_body_in_first_person) else VrmLoader.LAYER_FIRST_PERSON
			elif is_first_person and hide_body_in_first_person:
				mesh.layers = VrmLoader.LAYER_THIRD_PERSON
			else:
				mesh.layers = VrmLoader.LAYER_WORLD
		else:
			mesh.layers = VrmLoader.LAYER_WORLD


func reset_spring_bones() -> void:
	if loaded_vrm != null:
		loaded_vrm.reset_spring_bones()


func set_voice_rms(rms: float) -> void:
	_last_raw_rms = rms
	if not lip_sync_enabled:
		return
	var normalized := clampf(maxf(0.0, rms - 0.008) * lip_gain, 0.0, 1.0)
	_target_lip_level = maxf(_target_lip_level, normalized)


func get_lip_debug_state() -> Dictionary:
	return {
		"raw_rms": _last_raw_rms,
		"target_lip": _target_lip_level,
		"current_lip": _current_lip_level,
	}


func apply_external_vmc_packet(osc_bytes: PackedByteArray) -> void:
	var frame := OscVmcCodec.decode_vmc_packet(osc_bytes)
	var bones: Array = frame.get("bones", [])
	for b in bones:
		var bone_name := str(b.get("bone", ""))
		if bone_name.is_empty():
			continue
		var q_vmc: Quaternion = b.get("rot", Quaternion.IDENTITY)
		_ext_vmc_bones[bone_name] = OscVmcCodec.vmc_to_vrm1_rotation(q_vmc).normalized()
		if bone_name == "hips":
			var p_vmc: Vector3 = b.get("pos", Vector3.ZERO)
			if p_vmc.length_squared() > 1e-8:
				_ext_vmc_hips_pos = OscVmcCodec.vmc_to_vrm1_position(p_vmc)
	var blends: Dictionary = frame.get("blends", {})
	for k in blends.keys():
		_ext_vmc_blends[str(k)] = clampf(float(blends[k]), 0.0, 1.0)
	if not bones.is_empty() or not blends.is_empty():
		_ext_vmc_last_ms = Time.get_ticks_msec()


func set_ext_vmc_blend_mode(mode: String) -> void:
	ext_vmc_blend_mode = "full" if mode.strip_edges().to_lower() == "full" else "upper_body"


func _should_override_ext_vmc_bone(bone_name: String) -> bool:
	if ext_vmc_blend_mode == "full":
		return true
	return UPPER_BODY_VMC_BONES.has(bone_name)


func set_xr_ik_active(active: bool) -> void:
	xr_ik_active = active
	if active:
		xr_ik.bind_avatar(loaded_vrm)
	else:
		xr_ik.reset()
		if loaded_vrm != null and loaded_vrm.root != null and is_instance_valid(loaded_vrm.root):
			loaded_vrm.root.scale = Vector3.ONE


func calibrate_xr_standing(hmd_world_y: float, floor_y: float) -> Dictionary:
	return xr_ik.calibrate_standing(hmd_world_y, floor_y)


func snap_xr_body_yaw(yaw_rad: float, hmd_world_pos: Vector3) -> void:
	xr_ik.snap_body_yaw(yaw_rad, hmd_world_pos)


func update_local_xr(frame: Dictionary, dt: float) -> Dictionary:
	if loaded_vrm == null or loaded_vrm.skeleton == null:
		return {}
	_idle_time += dt
	var res := xr_ik.solve_into_avatar(loaded_vrm, frame, dt)
	_apply_bot_expressions(dt)
	_apply_auto_blink(dt)
	_apply_lip_sync(dt)
	for expr_name in manual_expressions.keys():
		loaded_vrm.set_expression(str(expr_name), float(manual_expressions[expr_name]))
	return res


func update_local(dt: float, locomotion: Dictionary) -> void:
	if loaded_vrm == null or loaded_vrm.skeleton == null:
		return

	_idle_time += dt
	if not xr_ik_active:
		if vrma_player.active_pose and vrma_player.has_clip():
			vrma_player.update(loaded_vrm, _rest_hips_pos, dt)
		else:
			character_animator.update(loaded_vrm, _rest_hips_pos, dt, locomotion)

		_apply_external_vmc_overlay(dt)
	_apply_bot_expressions(dt)
	_apply_auto_blink(dt)
	_apply_lip_sync(dt)
	for expr_name in manual_expressions.keys():
		loaded_vrm.set_expression(str(expr_name), float(manual_expressions[expr_name]))


func _apply_external_vmc_overlay(dt: float) -> void:
	if loaded_vrm == null or loaded_vrm.skeleton == null:
		return
	var now := Time.get_ticks_msec()
	var active := _ext_vmc_last_ms > 0 and (now - _ext_vmc_last_ms) <= 400
	if active:
		_ext_vmc_weight = minf(1.0, _ext_vmc_weight + dt / 0.12)
	else:
		_ext_vmc_weight = maxf(0.0, _ext_vmc_weight - dt / 0.25)
		if _ext_vmc_weight <= 0.001:
			_ext_vmc_bones.clear()
			_ext_vmc_hips_pos = null
			_ext_vmc_blends.clear()
			for prev_k in _prev_ext_vmc_blends.keys():
				var ename := str(prev_k)
				if not manual_expressions.has(ename) and not _active_bot_blends.has(ename):
					loaded_vrm.set_expression(ename, 0.0)
			_prev_ext_vmc_blends.clear()
			return

	var w := _ext_vmc_weight * _ext_vmc_weight * (3.0 - 2.0 * _ext_vmc_weight)
	var skel := loaded_vrm.skeleton
	for bone_name in _ext_vmc_bones.keys():
		if not _should_override_ext_vmc_bone(str(bone_name)):
			continue
		if not loaded_vrm.bone_indices.has(bone_name):
			continue
		var idx: int = int(loaded_vrm.bone_indices[bone_name])
		var p_idx := skel.get_bone_parent(idx)
		var g_parent_rest: Quaternion = loaded_vrm.rest_global_rots[p_idx] if p_idx >= 0 else Quaternion.IDENTITY
		var l_rest: Quaternion = loaded_vrm.rest_local_rots[idx]
		var target_pose := OscVmcCodec.normalized_rot_to_bone_pose(g_parent_rest, l_rest, _ext_vmc_bones[bone_name])
		var base_pose := skel.get_bone_pose_rotation(idx)
		skel.set_bone_pose_rotation(idx, base_pose.slerp(target_pose, w))

	if ext_vmc_blend_mode == "full" and _ext_vmc_hips_pos is Vector3 and loaded_vrm.bone_indices.has("hips"):
		var hips_idx: int = int(loaded_vrm.bone_indices["hips"])
		var cur_pos := skel.get_bone_pose_position(hips_idx)
		skel.set_bone_pose_position(hips_idx, cur_pos.lerp(_ext_vmc_hips_pos, w))

	var next_ext_blends: Dictionary = {}
	for k in _ext_vmc_blends.keys():
		var ename := str(k)
		var scaled := clampf(float(_ext_vmc_blends[k]) * w, 0.0, 1.0)
		if scaled > 0.001:
			next_ext_blends[ename] = scaled
			if not manual_expressions.has(ename) and ename != "aa" and ename != "blink":
				loaded_vrm.set_expression(ename, scaled)
	for prev_k in _prev_ext_vmc_blends.keys():
		var ename := str(prev_k)
		if not next_ext_blends.has(ename) and not manual_expressions.has(ename) and not _active_bot_blends.has(ename):
			loaded_vrm.set_expression(ename, 0.0)
	_prev_ext_vmc_blends = next_ext_blends


func _apply_bot_expressions(dt: float) -> void:
	if loaded_vrm == null:
		return
	var res: Dictionary = bot_expression_mixer.update(dt)
	var values: Dictionary = res.get("values", {})
	var cleared: Array = res.get("cleared", [])
	_active_bot_blends = values
	for k in cleared:
		var ename := str(k)
		if not manual_expressions.has(ename) and not _prev_ext_vmc_blends.has(ename):
			loaded_vrm.set_expression(ename, 0.0)
	for k in values.keys():
		var ename := str(k)
		if not manual_expressions.has(ename):
			loaded_vrm.set_expression(ename, float(values[k]))


func set_bot_expressions(blends: Dictionary, duration_ms: float = 0.0, fade_ms: float = 250.0) -> Dictionary:
	var snap := bot_expression_mixer.set_expressions(blends, duration_ms, fade_ms)
	if loaded_vrm != null and fade_ms <= 1.0:
		for k in _active_bot_blends.keys():
			if not snap.has(k) and not manual_expressions.has(str(k)):
				loaded_vrm.set_expression(str(k), 0.0)
		for k in snap.keys():
			if not manual_expressions.has(str(k)):
				loaded_vrm.set_expression(str(k), float(snap[k]))
	_active_bot_blends = snap.duplicate()
	return snap


func get_bot_expressions() -> Dictionary:
	return bot_expression_mixer.get_active_snapshot()


func clear_bot_expressions() -> void:
	var cleared := bot_expression_mixer.clear()
	_active_bot_blends.clear()
	if loaded_vrm != null:
		for ename in cleared:
			if not manual_expressions.has(ename):
				loaded_vrm.set_expression(ename, 0.0)


func set_manual_expression(expr_name: String, weight: float) -> void:
	if weight <= 0.001:
		manual_expressions.erase(expr_name)
		if loaded_vrm != null:
			loaded_vrm.set_expression(expr_name, 0.0)
	else:
		manual_expressions[expr_name] = clampf(weight, 0.0, 1.0)
		if loaded_vrm != null:
			loaded_vrm.set_expression(expr_name, float(manual_expressions[expr_name]))


func clear_manual_expressions() -> void:
	for expr_name in manual_expressions.keys():
		if loaded_vrm != null:
			loaded_vrm.set_expression(str(expr_name), 0.0)
	manual_expressions.clear()


func get_available_expressions() -> Array[String]:
	var out: Array[String] = []
	if loaded_vrm != null:
		for k in loaded_vrm.expressions.keys():
			out.append(str(k))
	out.sort()
	return out


func load_vrma_bytes(bytes: PackedByteArray, anim_name: String = "anim.vrma", loop_playback: bool = true) -> Dictionary:
	var res := vrma_player.load_from_bytes(bytes, anim_name)
	if bool(res.get("ok", false)):
		vrma_player.set_loop(loop_playback)
	return res


func stop_vrma() -> void:
	vrma_player.stop()


func get_vrma_player() -> VrmaPlayer:
	return vrma_player


func is_vrma_playing() -> bool:
	return vrma_player.is_playing() or (vrma_player.active_pose and vrma_player.has_clip())


func get_vrma_name() -> String:
	return vrma_player.get_source_name()


func get_anim_state() -> String:
	return character_animator.current_state


func _apply_auto_blink(dt: float) -> void:
	if not auto_blink_enabled or loaded_vrm == null or manual_expressions.has("blink") or _active_bot_blends.has("blink"):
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
	if not lip_sync_enabled:
		_target_lip_level = 0.0
	_current_lip_level += (_target_lip_level - _current_lip_level) * smooth
	_target_lip_level = maxf(0.0, _target_lip_level - dt * 4.5)
	_last_raw_rms = maxf(0.0, _last_raw_rms - dt * 1.5)
	if manual_expressions.has("aa") or _active_bot_blends.has("aa"):
		return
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
		var val: float = float(loaded_vrm.current_weights.get(expr_name, 0.0))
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
