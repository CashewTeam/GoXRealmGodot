class_name XrWorldCollisionRules
extends RefCounted

const XrMeshCodec = preload("res://src/world/XrMeshCodec.gd")

const PLAYER_RADIUS: float = 0.26
const PLAYER_STEP_HEIGHT: float = 0.38
const STAIR_HEADROOM_HEIGHT: float = 2.2
const STAIR_EDGE_MARGIN: float = 0.14
const STAIR_HEADROOM_MIN_NORMAL_Y: float = 0.08
const WALKABLE_NORMAL_MIN_Y: float = 0.55
const STAIR_NORMAL_MIN_Y: float = 0.35
const GLOBAL_ZERO_PREV_Y_EPS: float = -0.05

const SUBDIV_MAX_EDGE_LEN: float = 0.35
const SUBDIV_MAX_DEPTH: int = 4
const GRID_CELL_SIZE: float = 0.5
const GRID_THRESHOLD_TRIANGLES: int = 24


class _ChunkRecord:
	extends RefCounted
	var id: String = ""
	var min_y: float = 0.0
	var max_y: float = 0.0
	var stair_tris: Array = []
	var has_stairway: bool = false
	var stair_aabb: AABB = AABB()
	var stair_grid: Dictionary = {} # Vector2i -> Array[Dictionary]


var _chunks: Dictionary = {} # String id -> _ChunkRecord
var _stairway_chunk_ids: Array[String] = []
var _fallback_floor_y: float = 0.0


func clear() -> void:
	_chunks.clear()
	_stairway_chunk_ids.clear()
	_fallback_floor_y = 0.0


func upsert_chunk(id: String, min_y: float, max_y: float, stair_tris: Array) -> void:
	var rec := _ChunkRecord.new()
	rec.id = id
	rec.min_y = min_y
	rec.max_y = max_y
	rec.stair_tris = stair_tris.duplicate()
	rec.has_stairway = not rec.stair_tris.is_empty()
	if rec.has_stairway:
		var smin := Vector3(INF, INF, INF)
		var smax := Vector3(-INF, -INF, -INF)
		for tri_var in rec.stair_tris:
			var tri: Dictionary = tri_var
			smin.x = minf(smin.x, float(tri["min_x"]))
			smin.y = minf(smin.y, float(tri["min_y"]))
			smin.z = minf(smin.z, float(tri["min_z"]))
			smax.x = maxf(smax.x, float(tri["max_x"]))
			smax.y = maxf(smax.y, float(tri["max_y"]))
			smax.z = maxf(smax.z, float(tri["max_z"]))
		smin.x -= STAIR_EDGE_MARGIN
		smin.z -= STAIR_EDGE_MARGIN
		smin.y += 0.01
		smax.x += STAIR_EDGE_MARGIN
		smax.z += STAIR_EDGE_MARGIN
		smax.y += STAIR_HEADROOM_HEIGHT
		rec.stair_aabb = AABB(smin, (smax - smin).max(Vector3(0.01, 0.01, 0.01)))
		rec.stair_grid = _build_stair_grid(rec.stair_tris)
	_chunks[id] = rec
	_rebuild_caches()


func remove_chunk(id: String) -> bool:
	if not _chunks.has(id):
		return false
	_chunks.erase(id)
	_rebuild_caches()
	return true


func get_fallback_floor_y() -> float:
	return _fallback_floor_y


func has_stairways() -> bool:
	return not _stairway_chunk_ids.is_empty()


func chunk_has_stairway(id: String) -> bool:
	if not _chunks.has(id):
		return false
	return (_chunks[id] as _ChunkRecord).has_stairway


func get_stairway_headroom_aabbs() -> Array[AABB]:
	var out: Array[AABB] = []
	for cid in _stairway_chunk_ids:
		var rec: _ChunkRecord = _chunks[cid]
		if rec.has_stairway:
			out.append(rec.stair_aabb)
	return out


func _rebuild_caches() -> void:
	_stairway_chunk_ids.clear()
	var min_world_y := INF
	for cid_var in _chunks.keys():
		var cid := str(cid_var)
		var rec: _ChunkRecord = _chunks[cid]
		if is_finite(rec.min_y) and rec.min_y < min_world_y:
			min_world_y = rec.min_y
		if rec.has_stairway:
			_stairway_chunk_ids.append(cid)
	_fallback_floor_y = min_world_y if (is_finite(min_world_y) and min_world_y < 0.0) else 0.0


static func _build_stair_grid(tris: Array) -> Dictionary:
	if tris.size() <= GRID_THRESHOLD_TRIANGLES:
		return {}
	var grid: Dictionary = {}
	for tri_var in tris:
		var tri: Dictionary = tri_var
		var min_ix := int(floor((float(tri["min_x"]) - STAIR_EDGE_MARGIN) / GRID_CELL_SIZE))
		var max_ix := int(floor((float(tri["max_x"]) + STAIR_EDGE_MARGIN) / GRID_CELL_SIZE))
		var min_iz := int(floor((float(tri["min_z"]) - STAIR_EDGE_MARGIN) / GRID_CELL_SIZE))
		var max_iz := int(floor((float(tri["max_z"]) + STAIR_EDGE_MARGIN) / GRID_CELL_SIZE))
		for ix in range(min_ix, max_ix + 1):
			for iz in range(min_iz, max_iz + 1):
				var key := Vector2i(ix, iz)
				if not grid.has(key):
					grid[key] = []
				(grid[key] as Array).append(tri)
	return grid


static func closest_point_on_tri_xz(
	px: float,
	pz: float,
	ax: float,
	az: float,
	bx: float,
	bz: float,
	cx: float,
	cz: float
) -> Dictionary:
	var abx := bx - ax
	var abz := bz - az
	var acx := cx - ax
	var acz := cz - az
	var apx := px - ax
	var apz := pz - az

	var d1 := abx * apx + abz * apz
	var d2 := acx * apx + acz * apz
	var v := 0.0
	var w := 0.0

	if d1 <= 0.0 and d2 <= 0.0:
		v = 0.0
		w = 0.0
	else:
		var bpx := px - bx
		var bpz := pz - bz
		var d3 := abx * bpx + abz * bpz
		var d4 := acx * bpx + acz * bpz
		if d3 >= 0.0 and d4 <= d3:
			v = 1.0
			w = 0.0
		else:
			var vc := d1 * d4 - d3 * d2
			if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
				v = d1 / (d1 - d3) if absf(d1 - d3) > 1e-12 else 0.0
				w = 0.0
			else:
				var cpx := px - cx
				var cpz := pz - cz
				var d5 := abx * cpx + abz * cpz
				var d6 := acx * cpx + acz * cpz
				if d6 >= 0.0 and d5 <= d6:
					v = 0.0
					w = 1.0
				else:
					var vb := d5 * d2 - d1 * d6
					if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
						v = 0.0
						w = d2 / (d2 - d6) if absf(d2 - d6) > 1e-12 else 0.0
					else:
						var va := d3 * d6 - d5 * d4
						if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
							var denom_e := (d4 - d3) + (d5 - d6)
							var t := (d4 - d3) / denom_e if absf(denom_e) > 1e-12 else 0.0
							v = 1.0 - t
							w = t
						else:
							var sum_uvw := va + vb + vc
							var denom := 1.0 / sum_uvw if absf(sum_uvw) > 1e-12 else 0.0
							v = vb * denom
							w = vc * denom

	var u := 1.0 - v - w
	var qx := u * ax + v * bx + w * cx
	var qz := u * az + v * bz + w * cz
	var dx := px - qx
	var dz := pz - qz
	return {"u": u, "v": v, "w": w, "dist_sq": dx * dx + dz * dz}


static func sample_triangle_y_at_xz(x: float, z: float, tri: Dictionary, max_edge_dist: float) -> Variant:
	var a: Vector3 = tri["a"]
	var b: Vector3 = tri["b"]
	var c: Vector3 = tri["c"]
	var res := closest_point_on_tri_xz(x, z, a.x, a.z, b.x, b.z, c.x, c.z)
	if float(res["dist_sq"]) > max_edge_dist * max_edge_dist:
		return null
	return float(res["u"]) * a.y + float(res["v"]) * b.y + float(res["w"]) * c.y


func is_cleared_by_stairway(x: float, y: float, z: float, for_global_zero_floor: bool = false) -> bool:
	return _is_cleared_by_stairway_impl(x, y, z, for_global_zero_floor, 0.05)


func is_cleared_by_stairway_with_min_offset(x: float, y: float, z: float, min_offset_y: float) -> bool:
	return _is_cleared_by_stairway_impl(x, y, z, false, min_offset_y)


func _is_cleared_by_stairway_impl(
	x: float,
	y: float,
	z: float,
	for_global_zero_floor: bool,
	min_offset_y: float
) -> bool:
	if _stairway_chunk_ids.is_empty():
		return false
	for cid in _stairway_chunk_ids:
		var rec: _ChunkRecord = _chunks[cid]
		var box := rec.stair_aabb
		if x < box.position.x or x > box.end.x or z < box.position.z or z > box.end.z:
			continue
		if y < box.position.y or y > box.end.y:
			continue

		var candidates: Array
		if rec.stair_grid.is_empty():
			candidates = rec.stair_tris
		else:
			var cell := Vector2i(int(floor(x / GRID_CELL_SIZE)), int(floor(z / GRID_CELL_SIZE)))
			if not rec.stair_grid.has(cell):
				continue
			candidates = rec.stair_grid[cell]

		for tri_var in candidates:
			var tri: Dictionary = tri_var
			if float(tri["ny_abs"]) < STAIR_HEADROOM_MIN_NORMAL_Y:
				continue
			if (
				x < float(tri["min_x"]) - STAIR_EDGE_MARGIN
				or x > float(tri["max_x"]) + STAIR_EDGE_MARGIN
				or z < float(tri["min_z"]) - STAIR_EDGE_MARGIN
				or z > float(tri["max_z"]) + STAIR_EDGE_MARGIN
			):
				continue
			var stair_y_var: Variant = sample_triangle_y_at_xz(x, z, tri, STAIR_EDGE_MARGIN)
			if stair_y_var == null:
				continue
			var stair_y := float(stair_y_var)
			if for_global_zero_floor:
				if stair_y < -0.01 and y > stair_y + 0.01 and y < stair_y + STAIR_HEADROOM_HEIGHT:
					return true
			elif y > stair_y + min_offset_y and y < stair_y + STAIR_HEADROOM_HEIGHT:
				return true
	return false


func filter_chunk_collision_faces(
	raw_faces_local: PackedVector3Array,
	face_sem_ids: PackedByteArray,
	xform: Transform3D,
	chunk_world_aabb: AABB
) -> PackedVector3Array:
	if raw_faces_local.is_empty() or _stairway_chunk_ids.is_empty():
		return raw_faces_local

	var stair_aabbs := get_stairway_headroom_aabbs()
	if not _aabb_intersects_any(chunk_world_aabb, stair_aabbs):
		return raw_faces_local

	var tri_count := raw_faces_local.size() / 3
	if face_sem_ids.size() != tri_count:
		return raw_faces_local

	var out := PackedVector3Array()
	var t := 0
	while t < tri_count:
		var base := t * 3
		var la := raw_faces_local[base]
		var lb := raw_faces_local[base + 1]
		var lc := raw_faces_local[base + 2]
		var sem_id := int(face_sem_ids[t])
		t += 1

		if sem_id == XrMeshCodec.SEMANTIC_ID_STAIRWAY:
			out.append(la)
			out.append(lb)
			out.append(lc)
			continue

		var wa := xform * la
		var wb := xform * lb
		var wc := xform * lc
		var tri_aabb := _tri_aabb(wa, wb, wc)
		if not _aabb_intersects_any(tri_aabb, stair_aabbs):
			out.append(la)
			out.append(lb)
			out.append(lc)
			continue

		var wn := (wb - wa).cross(wc - wa)
		var wn_len_sq := wn.length_squared()
		var ny_abs := absf(wn.y) / sqrt(wn_len_sq) if wn_len_sq > 1e-10 else 0.0
		var min_clearance := (
			PLAYER_STEP_HEIGHT
			if (sem_id == XrMeshCodec.SEMANTIC_ID_FLOOR and ny_abs >= WALKABLE_NORMAL_MIN_Y)
			else 0.05
		)
		_filter_triangle_recursive(la, lb, lc, wa, wb, wc, min_clearance, stair_aabbs, 0, out)

	return out


func _filter_triangle_recursive(
	la: Vector3,
	lb: Vector3,
	lc: Vector3,
	wa: Vector3,
	wb: Vector3,
	wc: Vector3,
	min_clearance: float,
	stair_aabbs: Array[AABB],
	depth: int,
	out: PackedVector3Array
) -> void:
	var tri_aabb := _tri_aabb(wa, wb, wc)
	if not _aabb_intersects_any(tri_aabb, stair_aabbs):
		out.append(la)
		out.append(lb)
		out.append(lc)
		return

	var max_edge_sq := maxf(wa.distance_squared_to(wb), maxf(wb.distance_squared_to(wc), wc.distance_squared_to(wa)))
	if depth < SUBDIV_MAX_DEPTH and max_edge_sq > SUBDIV_MAX_EDGE_LEN * SUBDIV_MAX_EDGE_LEN:
		var l_ab := (la + lb) * 0.5
		var l_bc := (lb + lc) * 0.5
		var l_ca := (lc + la) * 0.5
		var w_ab := (wa + wb) * 0.5
		var w_bc := (wb + wc) * 0.5
		var w_ca := (wc + wa) * 0.5
		_filter_triangle_recursive(la, l_ab, l_ca, wa, w_ab, w_ca, min_clearance, stair_aabbs, depth + 1, out)
		_filter_triangle_recursive(l_ab, lb, l_bc, w_ab, wb, w_bc, min_clearance, stair_aabbs, depth + 1, out)
		_filter_triangle_recursive(l_ca, l_bc, lc, w_ca, w_bc, wc, min_clearance, stair_aabbs, depth + 1, out)
		_filter_triangle_recursive(l_ab, l_bc, l_ca, w_ab, w_bc, w_ca, min_clearance, stair_aabbs, depth + 1, out)
		return

	var centroid := (wa + wb + wc) / 3.0
	if not is_cleared_by_stairway_with_min_offset(centroid.x, centroid.y, centroid.z, min_clearance):
		out.append(la)
		out.append(lb)
		out.append(lc)


static func _tri_aabb(a: Vector3, b: Vector3, c: Vector3) -> AABB:
	var mn := Vector3(minf(a.x, minf(b.x, c.x)), minf(a.y, minf(b.y, c.y)), minf(a.z, minf(b.z, c.z)))
	var mx := Vector3(maxf(a.x, maxf(b.x, c.x)), maxf(a.y, maxf(b.y, c.y)), maxf(a.z, maxf(b.z, c.z)))
	return AABB(mn, (mx - mn).max(Vector3(1e-4, 1e-4, 1e-4)))


static func _aabb_intersects_any(box: AABB, aabbs: Array[AABB]) -> bool:
	for other in aabbs:
		if (
			box.position.x <= other.end.x
			and box.end.x >= other.position.x
			and box.position.y <= other.end.y
			and box.end.y >= other.position.y
			and box.position.z <= other.end.z
			and box.end.z >= other.position.z
		):
			return true
	return false
