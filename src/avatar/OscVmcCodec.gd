class_name OscVmcCodec
extends RefCounted

const PROTOCOL_VERSION: int = 2
const BINARY_HEADER_SIZE: int = 12
const TRANSFORM_PAYLOAD_SIZE: int = 28

const MSG_TRANSFORM: int = 0x01
const MSG_VMC_OSC: int = 0x02
const MSG_VOICE: int = 0x03

const FLAG_VOICE_OPUS: int = 0x0001
const FLAG_VOICE_PCM16: int = 0x0002
const FLAG_VMC_EXTERNAL_LOCAL: int = 0x0010

const CORE_BODY_BONES: Array[String] = [
	"hips",
	"spine",
	"chest",
	"upperChest",
	"neck",
	"head",
	"leftShoulder",
	"leftUpperArm",
	"leftLowerArm",
	"leftHand",
	"rightShoulder",
	"rightUpperArm",
	"rightLowerArm",
	"rightHand",
	"leftUpperLeg",
	"leftLowerLeg",
	"leftFoot",
	"leftToes",
	"rightUpperLeg",
	"rightLowerLeg",
	"rightFoot",
	"rightToes",
]

const VRM_TO_GODOT_BONE: Dictionary = {
	"hips": "Hips",
	"spine": "Spine",
	"chest": "Chest",
	"upperChest": "UpperChest",
	"neck": "Neck",
	"head": "Head",
	"leftEye": "LeftEye",
	"rightEye": "RightEye",
	"jaw": "Jaw",
	"leftShoulder": "LeftShoulder",
	"leftUpperArm": "LeftUpperArm",
	"leftLowerArm": "LeftLowerArm",
	"leftHand": "LeftHand",
	"leftThumbMetacarpal": "LeftThumbMetacarpal",
	"leftThumbProximal": "LeftThumbProximal",
	"leftThumbDistal": "LeftThumbDistal",
	"leftIndexProximal": "LeftIndexProximal",
	"leftIndexIntermediate": "LeftIndexIntermediate",
	"leftIndexDistal": "LeftIndexDistal",
	"leftMiddleProximal": "LeftMiddleProximal",
	"leftMiddleIntermediate": "LeftMiddleIntermediate",
	"leftMiddleDistal": "LeftMiddleDistal",
	"leftRingProximal": "LeftRingProximal",
	"leftRingIntermediate": "LeftRingIntermediate",
	"leftRingDistal": "LeftRingDistal",
	"leftLittleProximal": "LeftLittleProximal",
	"leftLittleIntermediate": "LeftLittleIntermediate",
	"leftLittleDistal": "LeftLittleDistal",
	"rightShoulder": "RightShoulder",
	"rightUpperArm": "RightUpperArm",
	"rightLowerArm": "RightLowerArm",
	"rightHand": "RightHand",
	"rightThumbMetacarpal": "RightThumbMetacarpal",
	"rightThumbProximal": "RightThumbProximal",
	"rightThumbDistal": "RightThumbDistal",
	"rightIndexProximal": "RightIndexProximal",
	"rightIndexIntermediate": "RightIndexIntermediate",
	"rightIndexDistal": "RightIndexDistal",
	"rightMiddleProximal": "RightMiddleProximal",
	"rightMiddleIntermediate": "RightMiddleIntermediate",
	"rightMiddleDistal": "RightMiddleDistal",
	"rightRingProximal": "RightRingProximal",
	"rightRingIntermediate": "RightRingIntermediate",
	"rightRingDistal": "RightRingDistal",
	"rightLittleProximal": "RightLittleProximal",
	"rightLittleIntermediate": "RightLittleIntermediate",
	"rightLittleDistal": "RightLittleDistal",
	"leftUpperLeg": "LeftUpperLeg",
	"leftLowerLeg": "LeftLowerLeg",
	"leftFoot": "LeftFoot",
	"leftToes": "LeftToes",
	"rightUpperLeg": "RightUpperLeg",
	"rightLowerLeg": "RightLowerLeg",
	"rightFoot": "RightFoot",
	"rightToes": "RightToes",
}

const SYNC_EXPRESSION_PRESETS: Array[String] = [
	"blink",
	"blinkLeft",
	"blinkRight",
	"happy",
	"angry",
	"sad",
	"relaxed",
	"surprised",
	"aa",
	"ih",
	"ou",
	"ee",
	"oh",
]

const VRM_TO_VMC_BLEND: Dictionary = {
	"blink": "Blink",
	"blinkLeft": "Blink_L",
	"blinkRight": "Blink_R",
	"happy": "Joy",
	"angry": "Angry",
	"sad": "Sorrow",
	"relaxed": "Fun",
	"surprised": "Surprised",
	"aa": "A",
	"ih": "I",
	"ou": "U",
	"ee": "E",
	"oh": "O",
}

const VMC_TO_VRM_BLEND: Dictionary = {
	"Blink": "blink",
	"Blink_L": "blinkLeft",
	"Blink_R": "blinkRight",
	"Joy": "happy",
	"Happy": "happy",
	"Angry": "angry",
	"Sorrow": "sad",
	"Sad": "sad",
	"Fun": "relaxed",
	"Relaxed": "relaxed",
	"Surprised": "surprised",
	"Neutral": "neutral",
	"LookUp": "lookUp",
	"LookDown": "lookDown",
	"LookLeft": "lookLeft",
	"LookRight": "lookRight",
	"A": "aa",
	"I": "ih",
	"U": "ou",
	"E": "ee",
	"O": "oh",
}

static var _vrm_to_vmc_bone: Dictionary = {}
static var _vmc_to_vrm_bone: Dictionary = {}
static var _godot_to_vrm_bone: Dictionary = {}
static var _vmc_to_vrm_blend_lower: Dictionary = {}
static var _core_bone_set: Dictionary = {}
static var _tables_init: bool = false


static func _ensure_tables() -> void:
	if _tables_init:
		return
	_tables_init = true

	for b in CORE_BODY_BONES:
		_core_bone_set[b] = true

	for vrm_camel in VRM_TO_GODOT_BONE.keys():
		var pascal: String = VRM_TO_GODOT_BONE[vrm_camel]
		_vrm_to_vmc_bone[vrm_camel] = pascal
		_vmc_to_vrm_bone[pascal] = vrm_camel
		_vmc_to_vrm_bone[vrm_camel] = vrm_camel
		_godot_to_vrm_bone[pascal] = vrm_camel

	# Standard Unity HumanBodyBones thumb names:
	# Unity uses LeftThumbProximal -> LeftThumbIntermediate -> LeftThumbDistal,
	# while VRM 1.0 uses leftThumbMetacarpal -> leftThumbProximal -> leftThumbDistal.
	_vrm_to_vmc_bone["leftThumbMetacarpal"] = "LeftThumbProximal"
	_vrm_to_vmc_bone["leftThumbProximal"] = "LeftThumbIntermediate"
	_vrm_to_vmc_bone["rightThumbMetacarpal"] = "RightThumbProximal"
	_vrm_to_vmc_bone["rightThumbProximal"] = "RightThumbIntermediate"

	_vmc_to_vrm_bone["LeftThumbMetacarpal"] = "leftThumbMetacarpal"
	_vmc_to_vrm_bone["LeftThumbProximal"] = "leftThumbMetacarpal"
	_vmc_to_vrm_bone["LeftThumbIntermediate"] = "leftThumbProximal"
	_vmc_to_vrm_bone["RightThumbMetacarpal"] = "rightThumbMetacarpal"
	_vmc_to_vrm_bone["RightThumbProximal"] = "rightThumbMetacarpal"
	_vmc_to_vrm_bone["RightThumbIntermediate"] = "rightThumbProximal"

	for k in VMC_TO_VRM_BLEND.keys():
		_vmc_to_vrm_blend_lower[str(k).to_lower()] = VMC_TO_VRM_BLEND[k]


static func is_core_bone(vrm_bone: String) -> bool:
	_ensure_tables()
	return _core_bone_set.has(vrm_bone)


static func vrm_bone_to_godot(vrm_bone: String) -> String:
	return VRM_TO_GODOT_BONE.get(vrm_bone, "")


static func godot_bone_to_vrm(godot_bone: String) -> String:
	_ensure_tables()
	return _godot_to_vrm_bone.get(godot_bone, "")


static func vmc_to_vrm1_rotation(q: Quaternion) -> Quaternion:
	return Quaternion(q.x, -q.y, -q.z, q.w)


static func vrm1_to_vmc_rotation(q: Quaternion) -> Quaternion:
	return Quaternion(q.x, -q.y, -q.z, q.w)


static func vmc_to_vrm1_position(p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, p.z)


static func vrm1_to_vmc_position(p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, p.z)


static func compute_rest_global_rotations(skel: Skeleton3D) -> Array[Quaternion]:
	var count := skel.get_bone_count()
	var globals: Array[Quaternion] = []
	globals.resize(count)
	for i in range(count):
		globals[i] = Quaternion.IDENTITY

	# Topological traversal via BFS from parentless roots so parent index > child index is safe.
	var queue: Array[int] = []
	for root_idx in skel.get_parentless_bones():
		queue.append(root_idx)

	var head := 0
	while head < queue.size():
		var idx := queue[head]
		head += 1
		var parent := skel.get_bone_parent(idx)
		var l_rest := skel.get_bone_rest(idx).basis.get_rotation_quaternion().normalized()
		if parent >= 0:
			globals[idx] = (globals[parent] * l_rest).normalized()
		else:
			globals[idx] = l_rest
		for child in skel.get_bone_children(idx):
			queue.append(child)
	return globals


static func normalized_rot_to_bone_pose(
	g_parent_rest: Quaternion,
	l_rest: Quaternion,
	q_norm: Quaternion
) -> Quaternion:
	return (g_parent_rest.inverse() * q_norm * g_parent_rest * l_rest).normalized()


static func bone_pose_to_normalized_rot(
	g_parent_rest: Quaternion,
	l_rest: Quaternion,
	q_pose: Quaternion
) -> Quaternion:
	return (g_parent_rest * (q_pose * l_rest.inverse()) * g_parent_rest.inverse()).normalized()


static func _put_header(spb: StreamPeerBuffer, msg_type: int, flags: int, player_id: int, seq_num: int) -> void:
	spb.put_u8(PROTOCOL_VERSION)
	spb.put_u8(msg_type)
	spb.put_u16(flags & 0xFFFF)
	spb.put_u32(player_id & 0xFFFFFFFF)
	spb.put_u32(seq_num & 0xFFFFFFFF)


static func encode_transform_frame(player_id: int, seq_num: int, pos: Vector3, rot: Quaternion) -> PackedByteArray:
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	_put_header(spb, MSG_TRANSFORM, 0, player_id, seq_num)
	spb.put_float(pos.x)
	spb.put_float(pos.y)
	spb.put_float(pos.z)
	spb.put_float(rot.x)
	spb.put_float(rot.y)
	spb.put_float(rot.z)
	spb.put_float(rot.w)
	return spb.data_array


static func encode_vmc_frame(player_id: int, seq_num: int, osc_payload: PackedByteArray, flags: int = 0) -> PackedByteArray:
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	_put_header(spb, MSG_VMC_OSC, flags, player_id, seq_num)
	if osc_payload.size() > 0:
		spb.put_data(osc_payload)
	return spb.data_array


static func encode_voice_frame(player_id: int, seq_num: int, codec_flag: int, audio_payload: PackedByteArray) -> PackedByteArray:
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	_put_header(spb, MSG_VOICE, codec_flag, player_id, seq_num)
	if audio_payload.size() > 0:
		spb.put_data(audio_payload)
	return spb.data_array


static func decode_binary_frame(buf: PackedByteArray) -> Dictionary:
	if buf.size() < BINARY_HEADER_SIZE:
		return {"ok": false}
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	spb.data_array = buf
	var version := spb.get_u8()
	if version != PROTOCOL_VERSION:
		return {"ok": false}
	var msg_type := spb.get_u8()
	var flags := spb.get_u16()
	var player_id := spb.get_u32()
	var seq_num := spb.get_u32()
	var payload := buf.slice(BINARY_HEADER_SIZE)
	return {
		"ok": true,
		"version": version,
		"msg_type": msg_type,
		"flags": flags,
		"player_id": player_id,
		"seq_num": seq_num,
		"payload": payload,
	}


static func decode_transform_payload(payload: PackedByteArray) -> Dictionary:
	if payload.size() != TRANSFORM_PAYLOAD_SIZE:
		return {"ok": false}
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	spb.data_array = payload
	var pos := Vector3(spb.get_float(), spb.get_float(), spb.get_float())
	var rot := Quaternion(spb.get_float(), spb.get_float(), spb.get_float(), spb.get_float())
	return {"ok": true, "pos": pos, "rot": rot}


static func _pad4(n: int) -> int:
	return (n + 3) & ~3


static func _encode_osc_string(s: String) -> PackedByteArray:
	var raw := s.to_utf8_buffer()
	var total := _pad4(raw.size() + 1)
	var out := PackedByteArray()
	out.resize(total)
	for i in range(raw.size()):
		out[i] = raw[i]
	return out


static func _read_osc_string(bytes: PackedByteArray, offset: int) -> Dictionary:
	var end := offset
	var n := bytes.size()
	while end < n and bytes[end] != 0:
		end += 1
	if end >= n:
		return {"ok": false}
	var val := bytes.slice(offset, end).get_string_from_utf8()
	return {"ok": true, "value": val, "next": _pad4(end + 1)}


static func _read_f32_be(bytes: PackedByteArray, offset: int) -> float:
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	spb.data_array = bytes.slice(offset, offset + 4)
	return spb.get_float()


static func _read_i32_be(bytes: PackedByteArray, offset: int) -> int:
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	spb.data_array = bytes.slice(offset, offset + 4)
	return spb.get_32()


static func _encode_bone_pos_message(pose: Dictionary) -> PackedByteArray:
	var bone: String = str(pose.get("bone", ""))
	var vmc_name: String = _vrm_to_vmc_bone.get(bone, bone)
	var pos: Vector3 = pose.get("pos", Vector3.ZERO)
	var rot: Quaternion = pose.get("rot", Quaternion.IDENTITY)

	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	spb.put_data(_encode_osc_string("/VMC/Ext/Bone/Pos"))
	spb.put_data(_encode_osc_string(",sfffffff"))
	spb.put_data(_encode_osc_string(vmc_name))
	spb.put_float(pos.x)
	spb.put_float(pos.y)
	spb.put_float(pos.z)
	spb.put_float(rot.x)
	spb.put_float(rot.y)
	spb.put_float(rot.z)
	spb.put_float(rot.w)
	return spb.data_array


static func _encode_blend_val_message(preset: String, val: float) -> PackedByteArray:
	var vmc_blend: String = VRM_TO_VMC_BLEND.get(preset, preset)
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	spb.put_data(_encode_osc_string("/VMC/Ext/Blend/Val"))
	spb.put_data(_encode_osc_string(",sf"))
	spb.put_data(_encode_osc_string(vmc_blend))
	spb.put_float(val)
	return spb.data_array


static func _encode_blend_apply_message() -> PackedByteArray:
	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	spb.put_data(_encode_osc_string("/VMC/Ext/Blend/Apply"))
	spb.put_data(_encode_osc_string(","))
	return spb.data_array


static func pack_vmc_bundle(bones: Array, blends: Dictionary) -> PackedByteArray:
	_ensure_tables()
	var messages: Array[PackedByteArray] = []
	for b in bones:
		messages.append(_encode_bone_pos_message(b))
	var blend_keys := blends.keys()
	for k in blend_keys:
		messages.append(_encode_blend_val_message(str(k), float(blends[k])))
	if blend_keys.size() > 0:
		messages.append(_encode_blend_apply_message())

	var spb := StreamPeerBuffer.new()
	spb.big_endian = true
	spb.put_data(_encode_osc_string("#bundle"))
	# OSC immediate timetag: 0x0000000000000001
	spb.put_u32(0)
	spb.put_u32(1)
	for m in messages:
		spb.put_32(m.size())
		spb.put_data(m)
	return spb.data_array


static func _decode_osc_message(bytes: PackedByteArray, target: Dictionary) -> void:
	var addr_res := _read_osc_string(bytes, 0)
	if not addr_res.get("ok", false):
		return
	var tag_res := _read_osc_string(bytes, int(addr_res["next"]))
	if not tag_res.get("ok", false):
		return
	var tags: String = tag_res["value"]
	if not tags.begins_with(","):
		return
	var addr: String = addr_res["value"]
	var arg_start: int = int(tag_res["next"])

	if addr == "/VMC/Ext/Bone/Pos" and tags == ",sfffffff":
		var name_res := _read_osc_string(bytes, arg_start)
		if not name_res.get("ok", false):
			return
		var next_off := int(name_res["next"])
		if next_off + 28 > bytes.size():
			return
		var vmc_name: String = name_res["value"]
		if not _vmc_to_vrm_bone.has(vmc_name):
			return
		var bone_name: String = _vmc_to_vrm_bone[vmc_name]
		var spb := StreamPeerBuffer.new()
		spb.big_endian = true
		spb.data_array = bytes.slice(next_off, next_off + 28)
		var pos := Vector3(spb.get_float(), spb.get_float(), spb.get_float())
		var rot := Quaternion(spb.get_float(), spb.get_float(), spb.get_float(), spb.get_float())
		target["bones"].append({
			"bone": bone_name,
			"pos": pos,
			"rot": rot,
		})
	elif addr == "/VMC/Ext/Blend/Val" and tags == ",sf":
		var name_res := _read_osc_string(bytes, arg_start)
		if not name_res.get("ok", false):
			return
		var next_off := int(name_res["next"])
		if next_off + 4 > bytes.size():
			return
		var raw_name: String = name_res["value"]
		var preset: String = VMC_TO_VRM_BLEND.get(
			raw_name,
			_vmc_to_vrm_blend_lower.get(raw_name.to_lower(), raw_name)
		)
		target["blends"][preset] = _read_f32_be(bytes, next_off)
	elif addr == "/VMC/Ext/Blend/Apply":
		target["apply_blend"] = true


static func decode_vmc_packet(bytes: PackedByteArray) -> Dictionary:
	_ensure_tables()
	var frame := {
		"bones": [] as Array,
		"blends": {},
		"apply_blend": false,
	}
	if bytes.size() < 4:
		return frame

	if (
		bytes.size() >= 16
		and bytes[0] == 0x23
		and bytes[1] == 0x62
		and bytes[2] == 0x75
		and bytes[3] == 0x6e
		and bytes[4] == 0x64
		and bytes[5] == 0x6c
		and bytes[6] == 0x65
		and bytes[7] == 0x00
	):
		var off := 16
		while off + 4 <= bytes.size():
			var length := _read_i32_be(bytes, off)
			off += 4
			if length <= 0 or off + length > bytes.size():
				break
			var elem := bytes.slice(off, off + length)
			if elem.size() >= 8 and elem[0] == 0x23:
				var nested := decode_vmc_packet(elem)
				for b in nested["bones"]:
					frame["bones"].append(b)
				for k in nested["blends"].keys():
					frame["blends"][k] = nested["blends"][k]
				frame["apply_blend"] = bool(frame["apply_blend"]) or bool(nested["apply_blend"])
			else:
				_decode_osc_message(elem, frame)
			off += length
		return frame

	_decode_osc_message(bytes, frame)
	return frame
