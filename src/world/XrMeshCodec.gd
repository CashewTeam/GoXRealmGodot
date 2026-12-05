class_name XrMeshCodec
extends RefCounted

const XR_MESH_MAX_VERTICES: int = 16384
const XR_MESH_MAX_INDICES: int = 98304
const XR_MESH_BINARY_HEADER_BYTES: int = 7
const XR_MESH_FLAG_HAS_SEMANTICS: int = 0x01
const XR_MESH_FLAG_ZLIB: int = 0x02

const SEMANTIC_ID_UNKNOWN: int = 0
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


static func xr_semantic_code(id: int) -> String:
	if id >= 0 and id < XR_SEMANTIC_NAMES.size():
		return XR_SEMANTIC_NAMES[id]
	return "UNKNOWN"


static func xr_semantic_id(sem_name: String) -> int:
	var norm := sem_name.strip_edges().to_upper()
	var idx := XR_SEMANTIC_NAMES.find(norm)
	return idx if idx >= 0 else 0


static func get_semantic_color(id: int) -> Color:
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
	for i in range(s.length()):
		var c := s.unicode_at(i)
		var is_alnum := (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 48 and c <= 57)
		var is_sym := (c == 43) or (c == 47) or (c == 61) # + / =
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
		var px := float(_decode_i16_le(body, off)) * 0.001
		var py := float(_decode_i16_le(body, off + 2)) * 0.001
		var pz := float(_decode_i16_le(body, off + 4)) * 0.001
		positions[v] = Vector3(px, py, pz)
		off += 6

	var indices := PackedInt32Array()
	indices.resize(index_count)
	for i in range(index_count):
		var idx := _decode_u16_le(body, off)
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


static func cluster_semantic_labels(chunk_entries: Array, min_area_m2: float = 0.25) -> Array:
	var by_sem: Dictionary = {} # int sem_id -> Array[Dictionary]

	for entry in chunk_entries:
		var chunk_raw: Dictionary = entry.get("raw", {})
		var decoded: Dictionary = entry.get("decoded", {})
		if not bool(decoded.get("has_semantics", false)):
			continue
		var semantics: PackedByteArray = decoded["semantics"]
		var positions: PackedVector3Array = decoded["positions"]
		var indices: PackedInt32Array = decoded["indices"]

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
		var xform := Transform3D(Basis(rot), pos)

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

			var n := cross / cross_len
			var t_min := Vector3(minf(va.x, minf(vb.x, vc.x)), minf(va.y, minf(vb.y, vc.y)), minf(va.z, minf(vb.z, vc.z)))
			var t_max := Vector3(maxf(va.x, maxf(vb.x, vc.x)), maxf(va.y, maxf(vb.y, vc.y)), maxf(va.z, maxf(vb.z, vc.z)))
			var centroid := (va + vb + vc) / 3.0

			if not by_sem.has(sem_id):
				by_sem[sem_id] = []
			(by_sem[sem_id] as Array).append({
				"area": area,
				"centroid": centroid,
				"normal": n,
				"min": t_min,
				"max": t_max,
			})

	var clusters: Array = []
	for sem_id_var in by_sem.keys():
		var sem_id: int = int(sem_id_var)
		var tris: Array = by_sem[sem_id_var]
		var count: int = tris.size()
		if count == 0:
			continue

		var rule := _get_semantic_cluster_rule(sem_id, min_area_m2)
		var max_gap: float = float(rule["max_gap"])
		var max_gap_sq: float = max_gap * max_gap
		var cell_size: float = float(rule["cell_size"])
		var min_normal_dot: float = float(rule["min_normal_dot"])
		var min_area: float = float(rule["min_area"])
		var half_gap := max_gap * 0.5

		var parent := PackedInt32Array()
		parent.resize(count)
		for i in range(count):
			parent[i] = i

		var cells: Dictionary = {} # String key -> Array[Dictionary]

		for idx in range(count):
			var tri: Dictionary = tris[idx]
			var t_min: Vector3 = tri["min"]
			var t_max: Vector3 = tri["max"]
			var tri_c: Vector3 = tri["centroid"]
			var tri_n: Vector3 = tri["normal"]

			var ix0 := int(floor((t_min.x - half_gap) / cell_size))
			var ix1 := int(floor((t_max.x + half_gap) / cell_size))
			var iy0 := int(floor((t_min.y - half_gap) / cell_size))
			var iy1 := int(floor((t_max.y + half_gap) / cell_size))
			var iz0 := int(floor((t_min.z - half_gap) / cell_size))
			var iz1 := int(floor((t_max.z + half_gap) / cell_size))

			if ix1 - ix0 >= MAX_CELL_SPAN_PER_AXIS:
				var mid_x := int(floor(tri_c.x / cell_size))
				ix0 = mid_x - 12
				ix1 = mid_x + 11
			if iy1 - iy0 >= MAX_CELL_SPAN_PER_AXIS:
				var mid_y := int(floor(tri_c.y / cell_size))
				iy0 = mid_y - 12
				iy1 = mid_y + 11
			if iz1 - iz0 >= MAX_CELL_SPAN_PER_AXIS:
				var mid_z := int(floor(tri_c.z / cell_size))
				iz0 = mid_z - 12
				iz1 = mid_z + 11

			for ix in range(ix0, ix1 + 1):
				for iy in range(iy0, iy1 + 1):
					for iz in range(iz0, iz1 + 1):
						var key := "%d:%d:%d" % [ix, iy, iz]
						if not cells.has(key):
							cells[key] = [{
								"root": _uf_find(parent, idx),
								"min": t_min,
								"max": t_max,
								"normal": tri_n,
							}]
							continue

						var bucket: Array = cells[key]
						var cur_root := _uf_find(parent, idx)
						var merged_entry: Dictionary = {}
						var has_merged := false
						var b := bucket.size() - 1
						while b >= 0:
							var c_entry: Dictionary = bucket[b]
							var entry_root := _uf_find(parent, int(c_entry["root"]))
							c_entry["root"] = entry_root

							if _aabb_gap_sq(t_min, t_max, c_entry["min"], c_entry["max"]) > max_gap_sq:
								b -= 1
								continue
							if min_normal_dot > -1.0:
								var e_n: Vector3 = c_entry["normal"]
								if tri_n.dot(e_n) < min_normal_dot:
									b -= 1
									continue

							if entry_root != cur_root:
								var keep := mini(entry_root, cur_root)
								var drop := maxi(entry_root, cur_root)
								parent[drop] = keep
								cur_root = keep

							if not has_merged:
								c_entry["root"] = cur_root
								c_entry["min"] = (c_entry["min"] as Vector3).min(t_min)
								c_entry["max"] = (c_entry["max"] as Vector3).max(t_max)
								merged_entry = c_entry
								has_merged = true
							else:
								merged_entry["root"] = cur_root
								merged_entry["min"] = (merged_entry["min"] as Vector3).min(c_entry["min"])
								merged_entry["max"] = (merged_entry["max"] as Vector3).max(c_entry["max"])
								bucket.remove_at(b)
							b -= 1

						if not has_merged:
							bucket.append({
								"root": cur_root,
								"min": t_min,
								"max": t_max,
								"normal": tri_n,
							})

		var comps: Dictionary = {}
		for i in range(count):
			var r := _uf_find(parent, i)
			var tri: Dictionary = tris[i]
			var area: float = float(tri["area"])
			var c: Vector3 = tri["centroid"]
			var n: Vector3 = tri["normal"]
			var t_min: Vector3 = tri["min"]
			var t_max: Vector3 = tri["max"]
			if not comps.has(r):
				comps[r] = {
					"area": 0.0,
					"c_sum": Vector3.ZERO,
					"n_sum": Vector3.ZERO,
					"min": t_min,
					"max": t_max,
				}
			var agg: Dictionary = comps[r]
			agg["area"] = float(agg["area"]) + area
			agg["c_sum"] = (agg["c_sum"] as Vector3) + c * area
			agg["n_sum"] = (agg["n_sum"] as Vector3) + n * area
			agg["min"] = (agg["min"] as Vector3).min(t_min)
			agg["max"] = (agg["max"] as Vector3).max(t_max)

		for agg_var in comps.values():
			var agg: Dictionary = agg_var
			var total_area: float = float(agg["area"])
			if total_area < min_area:
				continue
			var centroid: Vector3 = (agg["c_sum"] as Vector3) / total_area
			var normal: Vector3 = agg["n_sum"]
			if normal.length_squared() < 1e-6:
				normal = Vector3.UP
			else:
				normal = normal.normalized()

			var b_min: Vector3 = agg["min"]
			var b_max: Vector3 = agg["max"]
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
