class_name SeatingMath
extends RefCounted

const ROOM_LAYOUT_ROUND := 0
const ROOM_LAYOUT_SIDE_BY_SIDE := 1

const DEFAULT_ROUND_RADIUS := 1.125
const MIN_ROUND_RADIUS := 0.6
const MAX_ROUND_RADIUS := 5.0
const ROUND_BASE_RADIUS := DEFAULT_ROUND_RADIUS
const ROUND_RING_STEP := 1.5
const SIDE_BY_SIDE_SPACING := 0.96
const SIDE_BY_SIDE_BASE_Z := 1.25
const SIDE_BY_SIDE_ROW_STEP := 1.2
const SEATS_PER_GROUP := 7


static func normalize_round_radius(radius: Variant) -> float:
	if typeof(radius) != TYPE_FLOAT and typeof(radius) != TYPE_INT:
		return DEFAULT_ROUND_RADIUS
	var r: float = float(radius)
	if is_nan(r) or is_inf(r) or r <= 0.0:
		return DEFAULT_ROUND_RADIUS
	if r < MIN_ROUND_RADIUS:
		return MIN_ROUND_RADIUS
	if r > MAX_ROUND_RADIUS:
		return MAX_ROUND_RADIUS
	return r


static func normalize_room_layout(layout: Variant) -> int:
	if int(layout) == ROOM_LAYOUT_SIDE_BY_SIDE:
		return ROOM_LAYOUT_SIDE_BY_SIDE
	return ROOM_LAYOUT_ROUND


static func get_room_layout_label(layout: Variant) -> String:
	return "Side by side" if normalize_room_layout(layout) == ROOM_LAYOUT_SIDE_BY_SIDE else "Round"


static func compute_seat_transform(layout: int, seat_index: int, round_radius: Variant = DEFAULT_ROUND_RADIUS) -> Dictionary:
	var seat: int = maxi(1, seat_index)
	var norm_layout: int = normalize_room_layout(layout)
	var base_radius: float = normalize_round_radius(round_radius)

	var x := 0.0
	var z := 0.0
	var face_yaw := PI

	if norm_layout == ROOM_LAYOUT_SIDE_BY_SIDE:
		var row: int = (seat - 1) / SEATS_PER_GROUP
		var slot: int = (seat - 1) % SEATS_PER_GROUP
		var offsets: Array[int] = [0, -1, 1, -2, 2, -3, 3]
		x = float(offsets[slot]) * SIDE_BY_SIDE_SPACING
		z = SIDE_BY_SIDE_BASE_Z + float(row) * SIDE_BY_SIDE_ROW_STEP
		face_yaw = PI
	else:
		var ring: int = (seat - 1) / SEATS_PER_GROUP
		var slot: int = (seat - 1) % SEATS_PER_GROUP
		var r: float = base_radius + float(ring) * ROUND_RING_STEP
		var d: float = sqrt(0.5)
		var unit_dirs: Array[Vector2] = [
			Vector2(-1.0, 0.0), # #1: 9 o'clock left
			Vector2(1.0, 0.0),  # #2: 3 o'clock right
			Vector2(0.0, 1.0),  # #3: 6 o'clock bottom
			Vector2(-d, d),     # #4: 7:30 bottom-left
			Vector2(d, d),      # #5: 4:30 bottom-right
			Vector2(-d, -d),    # #6: 10:30 top-left
			Vector2(d, -d),     # #7: 1:30 top-right
		]
		var dir: Vector2 = unit_dirs[slot]
		x = dir.x * r
		z = dir.y * r
		face_yaw = atan2(-x, -z)

	var half_yaw := face_yaw * 0.5
	return {
		"pos": Vector3(x, 0.0, z),
		"rot": Quaternion(0.0, sin(half_yaw), 0.0, cos(half_yaw)),
	}


static func extract_yaw_from_quat(rot: Quaternion) -> float:
	return atan2(2.0 * (rot.w * rot.y + rot.x * rot.z), 1.0 - 2.0 * (rot.y * rot.y + rot.z * rot.z))


static func compute_camera_yaw_for_seat(tf: Dictionary) -> float:
	var rot: Quaternion = tf.get("rot", Quaternion.IDENTITY)
	return extract_yaw_from_quat(rot) + PI
