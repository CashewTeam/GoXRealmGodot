class_name XrMeshCodec
extends RefCounted

const XR_MESH_MAX_VERTICES: int = 16384
const XR_MESH_MAX_INDICES: int = 98304
const XR_MESH_BINARY_HEADER_BYTES: int = 7
const XR_MESH_FLAG_HAS_SEMANTICS: int = 0x01
const XR_MESH_FLAG_ZLIB: int = 0x02

const SEMANTIC_ID_UNKNOWN: int = 0
const SEMANTIC_ID_FLOOR: int = 1
const SEMANTIC_ID_DOOR: int = 4
const SEMANTIC_ID_WINDOW: int = 5
const SEMANTIC_ID_OPENING: int = 6
const SEMANTIC_ID_STAIRWAY: int = 24

const MAX_CELL_SPAN_PER_AXIS: int = 24

const XR_SEMANTIC_NAMES: Array[String] = [
	"UNKNOWN",
	"FLOOR",
	"CEILING",
	"WALL",
	"DOOR",
	"WINDOW",
	"OPENING",
	"TABLE",
	"SOFA",
	"CHAIR",
	"HUMAN",
	"BEAM",
	"COLUMN",
	"CURTAIN",
	"CABINET",
	"BED",
	"PLANT",
	"SCREEN",
	"VIRTUAL_WALL",
	"REFRIGERATOR",
	"WASHING_MACHINE",
	"AIR_CONDITIONER",
	"LAMP",
	"WALL_ART",
	"STAIRWAY",
]

const XR_SEMANTIC_COLOR_HEX: Dictionary = {
	"UNKNOWN": 0xc2cbd6,
	"FLOOR": 0xb8c7b8,
	"CEILING": 0xd4d4e0,
	"WALL": 0xcbd5e1,
	"DOOR": 0xfdba74,
	"WINDOW": 0x93c5fd,
	"OPENING": 0xa7d8d0,
	"TABLE": 0xd9b8a8,
	"SOFA": 0xd4b5c4,
	"CHAIR": 0xdec4a4,
	"HUMAN": 0xe6b8b8,
	"BEAM": 0xbcc4dc,
	"COLUMN": 0xb4bed8,
	"CURTAIN": 0xdcc0cb,
	"CABINET": 0xc9bdb0,
	"BED": 0xc9bdd6,
	"PLANT": 0xa8c8ae,
	"SCREEN": 0x9ec5db,
	"VIRTUAL_WALL": 0xd9bfb4,
	"REFRIGERATOR": 0xb6dce2,
	"WASHING_MACHINE": 0xb0d6de,
	"AIR_CONDITIONER": 0xc2e2e8,
	"LAMP": 0xe3d8a8,
	"WALL_ART": 0xe0bcc9,
	"STAIRWAY": 0xc2d4a8,
}

const SEMANTIC_ZH_MAP: Dictionary = {
	"FLOOR": "地板",
	"CEILING": "天花板",
	"WALL": "墙体",
	"DOOR": "门",
	"WINDOW": "窗",
	"OPENING": "开口",
	"TABLE": "桌子",
	"COUCH": "沙发",
	"SOFA": "沙发",
	"SEAT": "座椅",
	"CHAIR": "座椅",
	"BED": "床",
	"SCREEN": "屏幕",
	"LAMP": "灯具",
	"PLANT": "绿植",
	"STORAGE": "储物柜",
	"CABINET": "柜子",
	"HUMAN": "人类",
	"BEAM": "房梁",
	"COLUMN": "柱子",
	"CURTAIN": "窗帘",
	"VIRTUAL_WALL": "虚拟墙",
	"REFRIGERATOR": "冰箱",
	"WASHING_MACHINE": "洗衣机",
	"AIR_CONDITIONER": "空调",
	"WALL_ART": "墙面装饰",
	"STAIRWAY": "楼梯",
	"OTHER": "其他",
	"UNKNOWN": "网格",
}

static var _semantic_colors: PackedColorArray = PackedColorArray()


static func _static_init() -> void:
	_semantic_colors.resize(XR_SEMANTIC_NAMES.size())
	for i in range(XR_SEMANTIC_NAMES.size()):
		var code := XR_SEMANTIC_NAMES[i]
		var rgb: int = int(XR_SEMANTIC_COLOR_HEX.get(code, 0xc2cbd6))
		_semantic_colors[i] = Color.hex((rgb << 8) | 0xff)


static func xr_semantic_code(id: int) -> String:
	if id >= 0 and id < XR_SEMANTIC_NAMES.size():
		return XR_SEMANTIC_NAMES[id]
	return "UNKNOWN"


static func xr_semantic_id(sem_name: String) -> int:
	var norm := sem_name.strip_edges().to_upper()
	var idx := XR_SEMANTIC_NAMES.find(norm)
	return idx if idx >= 0 else 0


static func get_semantic_color(id: int) -> Color:
	if id >= 0 and id < _semantic_colors.size():
		return _semantic_colors[id]
	var code := xr_semantic_code(id)
	var rgb: int = int(XR_SEMANTIC_COLOR_HEX.get(code, 0xc2cbd6))
	return Color.hex((rgb << 8) | 0xff)


static func resolve_triangle_semantic_id(s0: int, s1: int, s2: int) -> int:
	if s0 == s1 or s0 == s2:
		return s0
	if s1 == s2:
		return s1
	if s0 != 0:
		return s0
	if s1 != 0:
		return s1
	return s2


static func format_semantic_label(semantics: String, size_w: float, size_h: float) -> String:
	var code := semantics.strip_edges().to_upper()
	if code.is_empty():
		code = "UNKNOWN"
	var zh: String = str(SEMANTIC_ZH_MAP.get(code, code))
	return "%s · %s %.1f×%.1fm" % [zh, code, maxf(0.0, size_w), maxf(0.0, size_h)]


static func _encode_u16_le(buf: PackedByteArray, off: int, v: int) -> void:
	buf[off] = v & 0xff
	buf[off + 1] = (v >> 8) & 0xff


static func _encode_i16_le(buf: PackedByteArray, off: int, v: int) -> void:
	var u := v & 0xffff
	buf[off] = u & 0xff
	buf[off + 1] = (u >> 8) & 0xff


static func _encode_u32_le(buf: PackedByteArray, off: int, v: int) -> void:
	buf[off] = v & 0xff
	buf[off + 1] = (v >> 8) & 0xff
	buf[off + 2] = (v >> 16) & 0xff
	buf[off + 3] = (v >> 24) & 0xff


static func _decode_u16_le(buf: PackedByteArray, off: int) -> int:
	return int(buf[off]) | (int(buf[off + 1]) << 8)


static func _decode_i16_le(buf: PackedByteArray, off: int) -> int:
	var u := _decode_u16_le(buf, off)
	return u - 65536 if (u & 0x8000) != 0 else u


static func _decode_u32_le(buf: PackedByteArray, off: int) -> int:
	return int(buf[off]) | (int(buf[off + 1]) << 8) | (int(buf[off + 2]) << 16) | (int(buf[off + 3]) << 24)


static func _is_valid_base64(s: String) -> bool:
	if s.is_empty() or (s.length() % 4) != 0:
		return false
	var ascii := s.to_ascii_buffer()
	if ascii.size() != s.length():
		return false
	for b in ascii:
		var is_alnum := (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or (b >= 48 and b <= 57)
		var is_sym := (b == 43) or (b == 47) or (b == 61) # + / =
		if not is_alnum and not is_sym:
			return false
	return true


static func encode_payload(
	vertices_mm: PackedInt32Array,
	indices: PackedInt32Array,
	semantics: PackedByteArray = PackedByteArray(),
	compress: bool = true
) -> String:
	if vertices_mm.is_empty() or (vertices_mm.size() % 3) != 0:
		push_error("XrMeshCodec.encode_payload: vertices_mm length must be a non-zero multiple of 3")
		return ""
	var vertex_count: int = vertices_mm.size() / 3
	if vertex_count > XR_MESH_MAX_VERTICES:
		push_error("XrMeshCodec.encode_payload: vertex_count exceeds limit")
		return ""
	var index_count: int = indices.size()
	if index_count < 3 or (index_count % 3) != 0 or index_count > XR_MESH_MAX_INDICES:
		push_error("XrMeshCodec.encode_payload: invalid index_count")
		return ""
	var has_sem: bool = not semantics.is_empty()
	if has_sem and semantics.size() != vertex_count:
		push_error("XrMeshCodec.encode_payload: semantics length mismatch")
		return ""

	var raw_body_len := vertex_count * 6 + index_count * 2 + (vertex_count if has_sem else 0)
	var raw_body := PackedByteArray()
	raw_body.resize(raw_body_len)

	var off := 0
	for i in range(vertices_mm.size()):
		_encode_i16_le(raw_body, off, vertices_mm[i])
		off += 2
	for i in range(index_count):
		var idx := indices[i]
		if idx < 0 or idx >= vertex_count:
			push_error("XrMeshCodec.encode_payload: index out of bounds")
			return ""
		_encode_u16_le(raw_body, off, idx)
		off += 2
	if has_sem:
		for i in range(vertex_count):
			raw_body[off + i] = semantics[i] & 0xff

	var flags := XR_MESH_FLAG_HAS_SEMANTICS if has_sem else 0
	var body := raw_body
	if compress:
		var compressed := raw_body.compress(FileAccess.COMPRESSION_DEFLATE)
		if not compressed.is_empty() and compressed.size() < raw_body.size():
			flags |= XR_MESH_FLAG_ZLIB
			body = compressed

	var out := PackedByteArray()
	out.resize(XR_MESH_BINARY_HEADER_BYTES + body.size())
	_encode_u16_le(out, 0, vertex_count)
	_encode_u32_le(out, 2, index_count)
	out[6] = flags
	for i in range(body.size()):
		out[XR_MESH_BINARY_HEADER_BYTES + i] = body[i]
	return Marshalls.raw_to_base64(out)


static func decode_payload(payload_b64: String) -> Dictionary:
	var trimmed := payload_b64.strip_edges()
	if not _is_valid_base64(trimmed):
		return {"ok": false, "error": "invalid base64"}
	var bytes := Marshalls.base64_to_raw(trimmed)
	if bytes.size() < XR_MESH_BINARY_HEADER_BYTES:
		return {"ok": false, "error": "payload shorter than 7B header"}

	var vertex_count := _decode_u16_le(bytes, 0)
	var index_count := _decode_u32_le(bytes, 2)
	var flags := int(bytes[6])

	if vertex_count <= 0 or vertex_count > XR_MESH_MAX_VERTICES:
		return {"ok": false, "error": "invalid vertex_count=%d" % vertex_count}
	if index_count < 3 or (index_count % 3) != 0 or index_count > XR_MESH_MAX_INDICES:
		return {"ok": false, "error": "invalid index_count=%d" % index_count}

	var has_semantics := (flags & XR_MESH_FLAG_HAS_SEMANTICS) != 0
	var is_zlib := (flags & XR_MESH_FLAG_ZLIB) != 0
	var expected_body_len := vertex_count * 6 + index_count * 2 + (vertex_count if has_semantics else 0)

	var body: PackedByteArray
	if is_zlib:
		var compressed := bytes.slice(XR_MESH_BINARY_HEADER_BYTES)
		if compressed.is_empty():
			return {"ok": false, "error": "empty zlib payload"}
		body = compressed.decompress_dynamic(expected_body_len + 64, FileAccess.COMPRESSION_DEFLATE)
		if body.size() != expected_body_len:
			return {"ok": false, "error": "zlib decompressed size mismatch (%d != %d)" % [body.size(), expected_body_len]}
	else:
		if bytes.size() != XR_MESH_BINARY_HEADER_BYTES + expected_body_len:
			return {"ok": false, "error": "raw body size mismatch"}
		body = bytes.slice(XR_MESH_BINARY_HEADER_BYTES)

	var positions := PackedVector3Array()
	positions.resize(vertex_count)
	var off := 0
	for v in range(vertex_count):
		var px := float(body.decode_s16(off)) * 0.001
		var py := float(body.decode_s16(off + 2)) * 0.001
		var pz := float(body.decode_s16(off + 4)) * 0.001
		positions[v] = Vector3(px, py, pz)
		off += 6

	var indices := PackedInt32Array()
	indices.resize(index_count)
	for i in range(index_count):
		var idx := body.decode_u16(off)
		if idx >= vertex_count:
			return {"ok": false, "error": "index %d out of range [0, %d)" % [idx, vertex_count]}
		indices[i] = idx
		off += 2

	var semantics := PackedByteArray()
	if has_semantics:
		semantics = body.slice(off, off + vertex_count)

	return {
		"ok": true,
		"vertex_count": vertex_count,
		"index_count": index_count,
		"positions": positions,
		"indices": indices,
		"semantics": semantics,
		"has_semantics": has_semantics,
	}


static func _get_semantic_cluster_rule(sem_id: int, default_min_area: float) -> Dictionary:
	match sem_id:
		17: # SCREEN
			return {"max_gap": 0.08, "cell_size": 0.16, "min_normal_dot": -1.0, "min_area": minf(default_min_area, 0.08)}
		23: # WALL_ART
			return {"max_gap": 0.08, "cell_size": 0.16, "min_normal_dot": -1.0, "min_area": minf(default_min_area, 0.10)}
		9: # CHAIR
			return {"max_gap": 0.10, "cell_size": 0.20, "min_normal_dot": -1.0, "min_area": minf(default_min_area, 0.15)}
		1, 2: # FLOOR, CEILING
			return {"max_gap": 0.25, "cell_size": 0.50, "min_normal_dot": 0.50, "min_area": default_min_area}
		3, 18: # WALL, VIRTUAL_WALL
			return {"max_gap": 0.25, "cell_size": 0.50, "min_normal_dot": 0.55, "min_area": default_min_area}
		_:
			return {"max_gap": 0.12, "cell_size": 0.24, "min_normal_dot": -1.0, "min_area": default_min_area}


static func _aabb_gap_sq(a_min: Vector3, a_max: Vector3, b_min: Vector3, b_max: Vector3) -> float:
	var gx := maxf(0.0, maxf(a_min.x - b_max.x, b_min.x - a_max.x))
	var gy := maxf(0.0, maxf(a_min.y - b_max.y, b_min.y - a_max.y))
	var gz := maxf(0.0, maxf(a_min.z - b_max.z, b_min.z - a_max.z))
	return gx * gx + gy * gy + gz * gz


static func _uf_find(parent: PackedInt32Array, x: int) -> int:
	var cur := x
	while parent[cur] != cur:
		parent[cur] = parent[parent[cur]]
		cur = parent[cur]
	return cur


static func build_wireframe_verts(decoded: Dictionary) -> PackedVector3Array:
	var positions: PackedVector3Array = decoded.get("positions", PackedVector3Array())
	var indices: PackedInt32Array = decoded.get("indices", PackedInt32Array())
	var has_sem: bool = bool(decoded.get("has_semantics", false))
	var semantics: PackedByteArray = decoded.get("semantics", PackedByteArray())

	var tri_cap := indices.size() / 3
	if tri_cap <= 0:
		return PackedVector3Array()

	var wire_verts := PackedVector3Array()
	wire_verts.resize(tri_cap * 6)
	var w_used := 0
	var i := 0
	while i + 2 < indices.size():
		var ia := indices[i]
		var ib := indices[i + 1]
		var ic := indices[i + 2]
		i += 3
		var sem_id := 0
		if has_sem:
			sem_id = resolve_triangle_semantic_id(semantics[ia], semantics[ib], semantics[ic])
		if sem_id == SEMANTIC_ID_WINDOW or sem_id == SEMANTIC_ID_DOOR:
			continue
		var va := positions[ia]
		var vb := positions[ib]
		var vc := positions[ic]
		wire_verts[w_used] = va
		wire_verts[w_used + 1] = vb
		wire_verts[w_used + 2] = vb
		wire_verts[w_used + 3] = vc
		wire_verts[w_used + 4] = vc
		wire_verts[w_used + 5] = va
		w_used += 6
	wire_verts.resize(w_used)
	return wire_verts


static func build_semantic_summary(decoded: Dictionary, xform: Transform3D) -> Dictionary:
	if not bool(decoded.get("has_semantics", false)):
		return {}
	var positions: PackedVector3Array = decoded["positions"]
	var indices: PackedInt32Array = decoded["indices"]
	var semantics: PackedByteArray = decoded["semantics"]
	var tri_cap := indices.size() / 3
	if tri_cap <= 0:
		return {}

	var sem_ids := PackedByteArray()
	sem_ids.resize(tri_cap)
	var areas := PackedFloat32Array()
	areas.resize(tri_cap)
	var centroids := PackedVector3Array()
	centroids.resize(tri_cap)
	var normals := PackedVector3Array()
	normals.resize(tri_cap)
	var mins := PackedVector3Array()
	mins.resize(tri_cap)
	var maxs := PackedVector3Array()
	maxs.resize(tri_cap)

	var used := 0
	var i := 0
	while i + 2 < indices.size():
		var ia := indices[i]
		var ib := indices[i + 1]
		var ic := indices[i + 2]
		i += 3
		var sem_id := resolve_triangle_semantic_id(semantics[ia], semantics[ib], semantics[ic])
		if sem_id == 0:
			continue
		var va: Vector3 = xform * positions[ia]
		var vb: Vector3 = xform * positions[ib]
		var vc: Vector3 = xform * positions[ic]
		var cross := (vb - va).cross(vc - va)
		var cross_len := cross.length()
		var area := cross_len * 0.5
		if area < 1e-6:
			continue
		sem_ids[used] = sem_id
		areas[used] = area
		centroids[used] = (va + vb + vc) / 3.0
		normals[used] = cross / cross_len
		mins[used] = Vector3(minf(va.x, minf(vb.x, vc.x)), minf(va.y, minf(vb.y, vc.y)), minf(va.z, minf(vb.z, vc.z)))
		maxs[used] = Vector3(maxf(va.x, maxf(vb.x, vc.x)), maxf(va.y, maxf(vb.y, vc.y)), maxf(va.z, maxf(vb.z, vc.z)))
		used += 1

	if used == 0:
		return {}
	sem_ids.resize(used)
	areas.resize(used)
	centroids.resize(used)
	normals.resize(used)
	mins.resize(used)
	maxs.resize(used)
	return {
		"sem_ids": sem_ids,
		"areas": areas,
		"centroids": centroids,
		"normals": normals,
		"mins": mins,
		"maxs": maxs,
	}


static func build_chunk_geometry(decoded: Dictionary, xform: Transform3D, include_wireframe: bool = false) -> Dictionary:
	var positions: PackedVector3Array = decoded["positions"]
	var indices: PackedInt32Array = decoded["indices"]
	var has_sem: bool = bool(decoded.get("has_semantics", false))
	var semantics: PackedByteArray = decoded["semantics"]

	var tri_cap := indices.size() / 3
	var vert_cap := tri_cap * 3

	var solid_verts := PackedVector3Array()
	solid_verts.resize(vert_cap)
	var solid_normals := PackedVector3Array()
	solid_normals.resize(vert_cap)
	var solid_colors := PackedColorArray()
	solid_colors.resize(vert_cap)
	var solid_used := 0

	var wire_verts := PackedVector3Array()
	var wire_used := 0
	if include_wireframe:
		wire_verts.resize(tri_cap * 6)

	var win_verts := PackedVector3Array()
	var win_normals := PackedVector3Array()
	var door_verts := PackedVector3Array()
	var door_normals := PackedVector3Array()

	var collision_faces := PackedVector3Array()
	collision_faces.resize(vert_cap)
	var collision_face_sem_ids := PackedByteArray()
	collision_face_sem_ids.resize(tri_cap)
	var col_used := 0
	var col_tri_used := 0

	var world_min := Vector3(INF, INF, INF)
	var world_max := Vector3(-INF, -INF, -INF)
	var has_world_verts := false
	for pv in positions:
		var wv: Vector3 = xform * pv
		has_world_verts = true
		world_min.x = minf(world_min.x, wv.x)
		world_min.y = minf(world_min.y, wv.y)
		world_min.z = minf(world_min.z, wv.z)
		world_max.x = maxf(world_max.x, wv.x)
		world_max.y = maxf(world_max.y, wv.y)
		world_max.z = maxf(world_max.z, wv.z)

	var stairway_world_tris: Array = []

	var sem_ids := PackedByteArray()
	var sem_areas := PackedFloat32Array()
	var sem_centroids := PackedVector3Array()
	var sem_normals := PackedVector3Array()
	var sem_mins := PackedVector3Array()
	var sem_maxs := PackedVector3Array()
	var sem_used := 0
	if has_sem:
		sem_ids.resize(tri_cap)
		sem_areas.resize(tri_cap)
		sem_centroids.resize(tri_cap)
		sem_normals.resize(tri_cap)
		sem_mins.resize(tri_cap)
		sem_maxs.resize(tri_cap)

	var i := 0
	while i + 2 < indices.size():
		var ia := indices[i]
		var ib := indices[i + 1]
		var ic := indices[i + 2]
		i += 3

		var va := positions[ia]
		var vb := positions[ib]
		var vc := positions[ic]
		var raw_cross := (vb - va).cross(vc - va)
		var raw_len_sq := raw_cross.length_squared()
		var n := raw_cross / sqrt(raw_len_sq) if raw_len_sq > 1e-10 else Vector3.UP

		var sem_id := 0
		var wa := Vector3.ZERO
		var wb := Vector3.ZERO
		var wc := Vector3.ZERO
		var w_normal := Vector3.ZERO
		var w_area := 0.0
		var has_world_tri := false
		if has_sem:
			sem_id = resolve_triangle_semantic_id(semantics[ia], semantics[ib], semantics[ic])
			if sem_id != 0:
				wa = xform * va
				wb = xform * vb
				wc = xform * vc
				var w_cross := (wb - wa).cross(wc - wa)
				var w_len := w_cross.length()
				w_area = w_len * 0.5
				if w_area >= 1e-6:
					has_world_tri = true
					w_normal = w_cross / w_len
					sem_ids[sem_used] = sem_id
					sem_areas[sem_used] = w_area
					sem_centroids[sem_used] = (wa + wb + wc) / 3.0
					sem_normals[sem_used] = w_normal
					sem_mins[sem_used] = Vector3(minf(wa.x, minf(wb.x, wc.x)), minf(wa.y, minf(wb.y, wc.y)), minf(wa.z, minf(wb.z, wc.z)))
					sem_maxs[sem_used] = Vector3(maxf(wa.x, maxf(wb.x, wc.x)), maxf(wa.y, maxf(wb.y, wc.y)), maxf(wa.z, maxf(wb.z, wc.z)))
					sem_used += 1

		if has_world_tri and sem_id == SEMANTIC_ID_STAIRWAY:
			var ny_abs := absf(w_normal.y)
			if ny_abs >= 0.08:
				stairway_world_tris.append({
					"a": wa,
					"b": wb,
					"c": wc,
					"ny_abs": ny_abs,
					"min_x": minf(wa.x, minf(wb.x, wc.x)),
					"max_x": maxf(wa.x, maxf(wb.x, wc.x)),
					"min_y": minf(wa.y, minf(wb.y, wc.y)),
					"max_y": maxf(wa.y, maxf(wb.y, wc.y)),
					"min_z": minf(wa.z, minf(wb.z, wc.z)),
					"max_z": maxf(wa.z, maxf(wb.z, wc.z)),
				})

		# Doors, windows, and openings remain walkable/pass-through (excluded from static collider)
		if sem_id != SEMANTIC_ID_DOOR and sem_id != SEMANTIC_ID_WINDOW and sem_id != SEMANTIC_ID_OPENING:
			collision_faces[col_used] = va
			collision_faces[col_used + 1] = vc
			collision_faces[col_used + 2] = vb
			collision_face_sem_ids[col_tri_used] = sem_id
			col_used += 3
			col_tri_used += 1

		if sem_id == SEMANTIC_ID_WINDOW:
			win_verts.append(va)
			win_verts.append(vc)
			win_verts.append(vb)
			win_normals.append(n)
			win_normals.append(n)
			win_normals.append(n)
		elif sem_id == SEMANTIC_ID_DOOR:
			door_verts.append(va)
			door_verts.append(vc)
			door_verts.append(vb)
			door_normals.append(n)
			door_normals.append(n)
			door_normals.append(n)
		else:
			var col := get_semantic_color(sem_id)
			# Flip winding (va, vc, vb) so front faces follow Godot counter-clockwise convention
			solid_verts[solid_used] = va
			solid_verts[solid_used + 1] = vc
			solid_verts[solid_used + 2] = vb
			solid_normals[solid_used] = n
			solid_normals[solid_used + 1] = n
			solid_normals[solid_used + 2] = n
			solid_colors[solid_used] = col
			solid_colors[solid_used + 1] = col
			solid_colors[solid_used + 2] = col
			solid_used += 3

			if include_wireframe:
				wire_verts[wire_used] = va
				wire_verts[wire_used + 1] = vb
				wire_verts[wire_used + 2] = vb
				wire_verts[wire_used + 3] = vc
				wire_verts[wire_used + 4] = vc
				wire_verts[wire_used + 5] = va
				wire_used += 6

	solid_verts.resize(solid_used)
	solid_normals.resize(solid_used)
	solid_colors.resize(solid_used)
	collision_faces.resize(col_used)
	collision_face_sem_ids.resize(col_tri_used)
	if include_wireframe:
		wire_verts.resize(wire_used)

	var world_aabb := AABB()
	var min_world_y := 0.0
	var max_world_y := 0.0
	if has_world_verts:
		min_world_y = world_min.y
		max_world_y = world_max.y
		world_aabb = AABB(world_min, (world_max - world_min).max(Vector3(1e-4, 1e-4, 1e-4)))

	var sem_summary := {}
	if has_sem and sem_used > 0:
		sem_ids.resize(sem_used)
		sem_areas.resize(sem_used)
		sem_centroids.resize(sem_used)
		sem_normals.resize(sem_used)
		sem_mins.resize(sem_used)
		sem_maxs.resize(sem_used)
		sem_summary = {
			"sem_ids": sem_ids,
			"areas": sem_areas,
			"centroids": sem_centroids,
			"normals": sem_normals,
			"mins": sem_mins,
			"maxs": sem_maxs,
		}

	return {
		"solid_verts": solid_verts,
		"solid_normals": solid_normals,
		"solid_colors": solid_colors,
		"wire_verts": wire_verts,
		"win_verts": win_verts,
		"win_normals": win_normals,
		"door_verts": door_verts,
		"door_normals": door_normals,
		"collision_faces": collision_faces,
		"collision_face_sem_ids": collision_face_sem_ids,
		"world_aabb": world_aabb,
		"min_world_y": min_world_y,
		"max_world_y": max_world_y,
		"stairway_world_tris": stairway_world_tris,
		"sem_summary": sem_summary,
	}


static func build_world_physics_bounds(decoded: Dictionary, xform: Transform3D) -> Dictionary:
	var positions: PackedVector3Array = decoded.get("positions", PackedVector3Array())
	var indices: PackedInt32Array = decoded.get("indices", PackedInt32Array())
	var has_sem: bool = bool(decoded.get("has_semantics", false))
	var semantics: PackedByteArray = decoded.get("semantics", PackedByteArray())
	var world_min := Vector3(INF, INF, INF)
	var world_max := Vector3(-INF, -INF, -INF)
	var has_world_verts := false
	for pv in positions:
		var wv: Vector3 = xform * pv
		has_world_verts = true
		world_min.x = minf(world_min.x, wv.x)
		world_min.y = minf(world_min.y, wv.y)
		world_min.z = minf(world_min.z, wv.z)
		world_max.x = maxf(world_max.x, wv.x)
		world_max.y = maxf(world_max.y, wv.y)
		world_max.z = maxf(world_max.z, wv.z)

	var stairway_world_tris: Array = []
	if has_sem:
		var i := 0
		while i + 2 < indices.size():
			var ia := indices[i]
			var ib := indices[i + 1]
			var ic := indices[i + 2]
			i += 3
			var sem_id := resolve_triangle_semantic_id(semantics[ia], semantics[ib], semantics[ic])
			if sem_id != SEMANTIC_ID_STAIRWAY:
				continue
			var wa: Vector3 = xform * positions[ia]
			var wb: Vector3 = xform * positions[ib]
			var wc: Vector3 = xform * positions[ic]
			var w_cross := (wb - wa).cross(wc - wa)
			var w_len := w_cross.length()
			if w_len * 0.5 < 1e-6:
				continue
			var ny_abs := absf(w_cross.y) / w_len
			if ny_abs >= 0.08:
				stairway_world_tris.append({
					"a": wa,
					"b": wb,
					"c": wc,
					"ny_abs": ny_abs,
					"min_x": minf(wa.x, minf(wb.x, wc.x)),
					"max_x": maxf(wa.x, maxf(wb.x, wc.x)),
					"min_y": minf(wa.y, minf(wb.y, wc.y)),
					"max_y": maxf(wa.y, maxf(wb.y, wc.y)),
					"min_z": minf(wa.z, minf(wb.z, wc.z)),
					"max_z": maxf(wa.z, maxf(wb.z, wc.z)),
				})

	var world_aabb := AABB()
	var min_world_y := 0.0
	var max_world_y := 0.0
	if has_world_verts:
		min_world_y = world_min.y
		max_world_y = world_max.y
		world_aabb = AABB(world_min, (world_max - world_min).max(Vector3(1e-4, 1e-4, 1e-4)))
	return {
		"world_aabb": world_aabb,
		"min_world_y": min_world_y,
		"max_world_y": max_world_y,
		"stairway_world_tris": stairway_world_tris,
	}


static func cluster_semantic_labels(chunk_entries: Array, min_area_m2: float = 0.25) -> Array:
	var summaries: Array = []
	for entry in chunk_entries:
		var pre_sum: Variant = entry.get("sem_summary", null)
		if typeof(pre_sum) == TYPE_DICTIONARY and not (pre_sum as Dictionary).is_empty():
			summaries.append(pre_sum)
			continue
		var decoded: Dictionary = entry.get("decoded", {})
		if not bool(decoded.get("has_semantics", false)):
			continue
		var chunk_raw: Dictionary = entry.get("raw", {})
		var tf_val: Variant = chunk_raw.get("transform", {})
		var pos := Vector3.ZERO
		var rot := Quaternion.IDENTITY
		if typeof(tf_val) == TYPE_DICTIONARY:
			var p_arr: Variant = tf_val.get("pos", null)
			var r_arr: Variant = tf_val.get("rot", null)
			if typeof(p_arr) == TYPE_ARRAY and p_arr.size() >= 3:
				pos = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
			if typeof(r_arr) == TYPE_ARRAY and r_arr.size() >= 4:
				rot = Quaternion(float(r_arr[0]), float(r_arr[1]), float(r_arr[2]), float(r_arr[3])).normalized()
		var s := build_semantic_summary(decoded, Transform3D(Basis(rot), pos))
		if not s.is_empty():
			summaries.append(s)
	return cluster_semantic_labels_from_summaries(summaries, min_area_m2)


class _SemTriGroup:
	extends RefCounted
	var areas: PackedFloat32Array
	var centroids: PackedVector3Array
	var normals: PackedVector3Array
	var mins: PackedVector3Array
	var maxs: PackedVector3Array
	var used: int = 0

	func _init(cap: int) -> void:
		areas.resize(cap)
		centroids.resize(cap)
		normals.resize(cap)
		mins.resize(cap)
		maxs.resize(cap)


static func cluster_semantic_labels_from_summaries(summaries: Array, min_area_m2: float = 0.25) -> Array:
	var count_by_sem: Dictionary = {} # int sem_id -> int
	for s_var in summaries:
		if typeof(s_var) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = s_var
		if s.is_empty():
			continue
		var s_ids: PackedByteArray = s["sem_ids"]
		for sem_id in s_ids:
			if sem_id == 0:
				continue
			count_by_sem[sem_id] = int(count_by_sem.get(sem_id, 0)) + 1

	if count_by_sem.is_empty():
		return []

	var by_sem: Dictionary = {} # int sem_id -> _SemTriGroup
	for sem_id_var in count_by_sem.keys():
		var sem_id := int(sem_id_var)
		by_sem[sem_id] = _SemTriGroup.new(int(count_by_sem[sem_id_var]))

	for s_var in summaries:
		if typeof(s_var) != TYPE_DICTIONARY:
			continue
		var s: Dictionary = s_var
		if s.is_empty():
			continue
		var s_ids: PackedByteArray = s["sem_ids"]
		var s_areas: PackedFloat32Array = s["areas"]
		var s_centroids: PackedVector3Array = s["centroids"]
		var s_normals: PackedVector3Array = s["normals"]
		var s_mins: PackedVector3Array = s["mins"]
		var s_maxs: PackedVector3Array = s["maxs"]
		for t in range(s_ids.size()):
			var sem_id := int(s_ids[t])
			if sem_id == 0:
				continue
			var grp: _SemTriGroup = by_sem[sem_id]
			var u := grp.used
			grp.areas[u] = s_areas[t]
			grp.centroids[u] = s_centroids[t]
			grp.normals[u] = s_normals[t]
			grp.mins[u] = s_mins[t]
			grp.maxs[u] = s_maxs[t]
			grp.used = u + 1

	var clusters: Array = []
	for sem_id_var in by_sem.keys():
		var sem_id: int = int(sem_id_var)
		var grp: _SemTriGroup = by_sem[sem_id_var]
		var count: int = grp.used
		if count == 0:
			continue
		var g_areas := grp.areas
		var g_centroids := grp.centroids
		var g_normals := grp.normals
		var g_mins := grp.mins
		var g_maxs := grp.maxs

		var rule := _get_semantic_cluster_rule(sem_id, min_area_m2)
		var max_gap: float = float(rule["max_gap"])
		var max_gap_sq: float = max_gap * max_gap
		var cell_size: float = float(rule["cell_size"])
		var inv_cell_size: float = 1.0 / cell_size
		var min_normal_dot: float = float(rule["min_normal_dot"])
		var min_area: float = float(rule["min_area"])
		var half_gap := max_gap * 0.5

		var parent := PackedInt32Array()
		parent.resize(count)
		for i in range(count):
			parent[i] = i

		var cells: Dictionary = {} # Vector3i key -> Array[Array] ([root, min, max, normal])

		for idx in range(count):
			var t_min := g_mins[idx]
			var t_max := g_maxs[idx]
			var tri_c := g_centroids[idx]
			var tri_n := g_normals[idx]

			var ix0 := int(floor((t_min.x - half_gap) * inv_cell_size))
			var ix1 := int(floor((t_max.x + half_gap) * inv_cell_size))
			var iy0 := int(floor((t_min.y - half_gap) * inv_cell_size))
			var iy1 := int(floor((t_max.y + half_gap) * inv_cell_size))
			var iz0 := int(floor((t_min.z - half_gap) * inv_cell_size))
			var iz1 := int(floor((t_max.z + half_gap) * inv_cell_size))

			if ix1 - ix0 >= MAX_CELL_SPAN_PER_AXIS:
				var mid_x := int(floor(tri_c.x * inv_cell_size))
				ix0 = mid_x - 12
				ix1 = mid_x + 11
			if iy1 - iy0 >= MAX_CELL_SPAN_PER_AXIS:
				var mid_y := int(floor(tri_c.y * inv_cell_size))
				iy0 = mid_y - 12
				iy1 = mid_y + 11
			if iz1 - iz0 >= MAX_CELL_SPAN_PER_AXIS:
				var mid_z := int(floor(tri_c.z * inv_cell_size))
				iz0 = mid_z - 12
				iz1 = mid_z + 11

			for ix in range(ix0, ix1 + 1):
				for iy in range(iy0, iy1 + 1):
					for iz in range(iz0, iz1 + 1):
						var key := Vector3i(ix, iy, iz)
						if not cells.has(key):
							cells[key] = [[_uf_find(parent, idx), t_min, t_max, tri_n]]
							continue

						var bucket: Array = cells[key]
						var cur_root := _uf_find(parent, idx)
						var merged_entry: Array = []
						var has_merged := false
						var b := bucket.size() - 1
						while b >= 0:
							var c_entry: Array = bucket[b]
							var entry_root := _uf_find(parent, int(c_entry[0]))
							c_entry[0] = entry_root

							if _aabb_gap_sq(t_min, t_max, c_entry[1], c_entry[2]) > max_gap_sq:
								b -= 1
								continue
							if min_normal_dot > -1.0:
								var e_n: Vector3 = c_entry[3]
								if tri_n.dot(e_n) < min_normal_dot:
									b -= 1
									continue

							if entry_root != cur_root:
								var keep := mini(entry_root, cur_root)
								var drop := maxi(entry_root, cur_root)
								parent[drop] = keep
								cur_root = keep

							if not has_merged:
								c_entry[0] = cur_root
								c_entry[1] = (c_entry[1] as Vector3).min(t_min)
								c_entry[2] = (c_entry[2] as Vector3).max(t_max)
								merged_entry = c_entry
								has_merged = true
							else:
								merged_entry[0] = cur_root
								merged_entry[1] = (merged_entry[1] as Vector3).min(c_entry[1])
								merged_entry[2] = (merged_entry[2] as Vector3).max(c_entry[2])
								bucket.remove_at(b)
							b -= 1

						if not has_merged:
							bucket.append([cur_root, t_min, t_max, tri_n])

		var comps: Dictionary = {}
		for i in range(count):
			var r := _uf_find(parent, i)
			var area := g_areas[i]
			var c := g_centroids[i]
			var n := g_normals[i]
			var t_min := g_mins[i]
			var t_max := g_maxs[i]
			if not comps.has(r):
				comps[r] = [
					0.0,
					Vector3.ZERO,
					Vector3.ZERO,
					t_min,
					t_max,
				]
			var agg: Array = comps[r]
			agg[0] = float(agg[0]) + area
			agg[1] = (agg[1] as Vector3) + c * area
			agg[2] = (agg[2] as Vector3) + n * area
			agg[3] = (agg[3] as Vector3).min(t_min)
			agg[4] = (agg[4] as Vector3).max(t_max)

		for agg_var in comps.values():
			var agg: Array = agg_var
			var total_area: float = float(agg[0])
			if total_area < min_area:
				continue
			var centroid: Vector3 = (agg[1] as Vector3) / total_area
			var normal: Vector3 = agg[2]
			if normal.length_squared() < 1e-6:
				normal = Vector3.UP
			else:
				normal = normal.normalized()

			var b_min: Vector3 = agg[3]
			var b_max: Vector3 = agg[4]
			var span := (b_max - b_min).max(Vector3(0.1, 0.1, 0.1))
			var size_w: float
			var size_h: float
			if absf(normal.y) < 0.85:
				size_w = maxf(0.2, Vector2(span.x, span.z).length())
				size_h = maxf(0.2, span.y)
			else:
				size_w = maxf(0.2, maxf(span.x, span.z))
				size_h = maxf(0.2, minf(span.x, span.z))

			var ckey := "%d:%d:%d:%d" % [sem_id, int(round(centroid.x * 20.0)), int(round(centroid.y * 20.0)), int(round(centroid.z * 20.0))]
			clusters.append({
				"key": ckey,
				"semantic_id": sem_id,
				"semantics": xr_semantic_code(sem_id),
				"area": total_area,
				"centroid": centroid,
				"normal": normal,
				"size_w": size_w,
				"size_h": size_h,
			})

	clusters.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := float(a["area"])
		var db := float(b["area"])
		if absf(da - db) > 1e-6:
			return da > db
		return str(a["key"]) < str(b["key"])
	)
	return clusters
