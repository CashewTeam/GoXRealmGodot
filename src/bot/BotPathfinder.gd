class_name BotPathfinder
extends RefCounted

const DEFAULT_CELL_SIZE: float = 0.30
const DEFAULT_PLAYER_HEIGHT: float = 1.65
const DEFAULT_CLEARANCE_MARGIN: float = 0.02
const DEFAULT_MAX_EXPANDED: int = 1600
const DEFAULT_SEARCH_PADDING: float = 6.0

const NEIGHBORS: Array = [
	[1, 0, 1.0],
	[-1, 0, 1.0],
	[0, 1, 1.0],
	[0, -1, 1.0],
	[1, 1, 1.41421356237],
	[1, -1, 1.41421356237],
	[-1, 1, 1.41421356237],
	[-1, -1, 1.41421356237],
]


class BotNavWorld:
	extends RefCounted

	func get_geometry_version() -> int:
		return 0

	func probe_ground_y(_x: float, ref_y: float, _z: float, _step_clearance: float = 0.45) -> float:
		return ref_y

	func is_position_blocked(_x: float, _base_y: float, _z: float, _player_height: float = DEFAULT_PLAYER_HEIGHT, _margin: float = DEFAULT_CLEARANCE_MARGIN) -> bool:
		return false

	func can_traverse_segment(_from_x: float, _from_y: float, _from_z: float, _to_x: float, _to_z: float, _player_height: float = DEFAULT_PLAYER_HEIGHT, _margin: float = DEFAULT_CLEARANCE_MARGIN) -> Dictionary:
		return {"passable": true, "end_y": _from_y}

	func find_safe_position_near(
		target_x: float,
		target_y: float,
		target_z: float,
		preferred_dir_x: float,
		preferred_dir_z: float,
		desired_dist: float,
		player_height: float = DEFAULT_PLAYER_HEIGHT
	) -> Variant:
		var base_angle := atan2(preferred_dir_x, preferred_dir_z)
		if preferred_dir_x * preferred_dir_x + preferred_dir_z * preferred_dir_z < 1e-6:
			base_angle = 0.0
		var radii: Array[float] = [desired_dist, maxf(0.45, desired_dist * 0.7), minf(3.0, desired_dist + 0.65)]
		for r in radii:
			for step in range(12):
				var sign := 1.0 if (step % 2 == 0) else -1.0
				var offset := float((step + 1) >> 1) * (PI / 6.0) * sign
				var ang := base_angle + offset
				var cx := target_x + sin(ang) * r
				var cz := target_z + cos(ang) * r
				var cy := probe_ground_y(cx, target_y, cz)
				if not is_position_blocked(cx, cy, cz, player_height, DEFAULT_CLEARANCE_MARGIN):
					return Vector3(cx, cy, cz)
		return null


class JoltBotNavWorld:
	extends BotNavWorld

	const STEP_HEIGHT: float = 0.38
	const MAX_STEP_DOWN: float = 1.20
	const PLAYER_RADIUS: float = 0.26
	const SEGMENT_STEP_M: float = 0.22

	var _world_node: Node3D = null
	var _xr_mesh_world: Node = null
	var _exclude_rids: Array[RID] = []
	var _geometry_version: int = 0
	var _xr_mode: bool = false
	var _capsule: CapsuleShape3D = CapsuleShape3D.new()

	func _init(world_node: Node3D = null, exclude_rids: Array[RID] = []) -> void:
		_world_node = world_node
		_exclude_rids = exclude_rids.duplicate()
		_capsule.radius = PLAYER_RADIUS
		_capsule.height = DEFAULT_PLAYER_HEIGHT

	func set_xr_mesh_world(mesh_world: Node) -> void:
		_xr_mesh_world = mesh_world
		_geometry_version += 1

	func set_geometry_version(ver: int) -> void:
		_geometry_version = ver

	func bump_geometry_version() -> void:
		_geometry_version += 1

	func set_xr_mode(enabled: bool) -> void:
		if _xr_mode != enabled:
			_xr_mode = enabled
			_geometry_version += 1

	func set_exclude_rids(rids: Array[RID]) -> void:
		_exclude_rids = rids.duplicate()

	func get_geometry_version() -> int:
		return _geometry_version

	func _space_state() -> PhysicsDirectSpaceState3D:
		if _world_node == null or not is_instance_valid(_world_node) or not _world_node.is_inside_tree():
			return null
		var w3d := _world_node.get_world_3d()
		if w3d == null:
			return null
		return w3d.direct_space_state

	func probe_ground_y(x: float, ref_y: float, z: float, step_clearance: float = 0.45) -> float:
		if not _xr_mode:
			return 0.0
		var fallback_y := 0.0
		var cleared_y0 := false
		if _xr_mesh_world != null and is_instance_valid(_xr_mesh_world):
			fallback_y = float(_xr_mesh_world.get_fallback_floor_y())
			if ref_y >= -0.05:
				cleared_y0 = bool(_xr_mesh_world.is_cleared_by_stairway(x, 0.0, z, true))
		var best_y := fallback_y
		if ref_y >= -0.05 and not cleared_y0:
			best_y = maxf(best_y, 0.0)

		var space := _space_state()
		if space == null:
			return best_y
		var q := PhysicsRayQueryParameters3D.create(
			Vector3(x, ref_y + step_clearance, z),
			Vector3(x, minf(ref_y - 2.5, fallback_y - 0.5), z)
		)
		q.exclude = _exclude_rids
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			var pos: Vector3 = hit.get("position", Vector3(x, ref_y, z))
			if pos.y <= ref_y + step_clearance:
				best_y = maxf(best_y, pos.y)
		return best_y

	func is_position_blocked(
		x: float,
		base_y: float,
		z: float,
		player_height: float = DEFAULT_PLAYER_HEIGHT,
		margin: float = DEFAULT_CLEARANCE_MARGIN
	) -> bool:
		var space := _space_state()
		if space == null:
			return false
		var r := maxf(0.14, PLAYER_RADIUS + maxf(0.0, margin))
		var usable_h := maxf(r * 2.1, player_height - STEP_HEIGHT)
		_capsule.radius = r
		_capsule.height = usable_h
		var center_y := base_y + STEP_HEIGHT + usable_h * 0.5
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = _capsule
		q.transform = Transform3D(Basis.IDENTITY, Vector3(x, center_y, z))
		q.exclude = _exclude_rids
		q.margin = 0.005
		var hits: Array = space.intersect_shape(q, 4)
		return not hits.is_empty()

	func can_traverse_segment(
		from_x: float,
		from_y: float,
		from_z: float,
		to_x: float,
		to_z: float,
		player_height: float = DEFAULT_PLAYER_HEIGHT,
		margin: float = DEFAULT_CLEARANCE_MARGIN
	) -> Dictionary:
		var dx := to_x - from_x
		var dz := to_z - from_z
		var dist := sqrt(dx * dx + dz * dz)
		if dist < 1e-4:
			var y0 := probe_ground_y(from_x, from_y, from_z)
			return {"passable": not is_position_blocked(from_x, y0, from_z, player_height, margin), "end_y": y0}

		var steps := maxi(1, int(ceil(dist / SEGMENT_STEP_M)))
		var cur_y := from_y
		for s in range(1, steps + 1):
			var t := float(s) / float(steps)
			var sx := from_x + dx * t
			var sz := from_z + dz * t
			var next_y := probe_ground_y(sx, cur_y, sz, STEP_HEIGHT)
			if _xr_mode:
				if next_y - cur_y > STEP_HEIGHT + 0.05:
					return {"passable": false, "end_y": cur_y}
				if cur_y - next_y > MAX_STEP_DOWN:
					return {"passable": false, "end_y": cur_y}
			if is_position_blocked(sx, next_y, sz, player_height, margin):
				return {"passable": false, "end_y": cur_y}
			cur_y = next_y
		return {"passable": true, "end_y": cur_y}


class _SearchNode:
	extends RefCounted
	var key: String = ""
	var ix: int = 0
	var iz: int = 0
	var x: float = 0.0
	var y: float = 0.0
	var z: float = 0.0
	var g: float = 0.0
	var f: float = 0.0
	var parent: _SearchNode = null


class _MinHeap:
	extends RefCounted
	var items: Array[_SearchNode] = []

	func size() -> int:
		return items.size()

	func push(node: _SearchNode) -> void:
		items.append(node)
		var idx := items.size() - 1
		while idx > 0:
			var parent_idx := (idx - 1) >> 1
			if items[parent_idx].f <= items[idx].f:
				break
			var tmp := items[parent_idx]
			items[parent_idx] = items[idx]
			items[idx] = tmp
			idx = parent_idx

	func pop() -> _SearchNode:
		var count := items.size()
		if count == 0:
			return null
		var top := items[0]
		var last: _SearchNode = items.pop_back()
		if count > 1:
			items[0] = last
			var idx := 0
			var half := items.size() >> 1
			while idx < half:
				var smallest := (idx << 1) + 1
				var right := smallest + 1
				if right < items.size() and items[right].f < items[smallest].f:
					smallest = right
				if items[idx].f <= items[smallest].f:
					break
				var tmp := items[idx]
				items[idx] = items[smallest]
				items[smallest] = tmp
				idx = smallest
		return top


static func _make_node_key(ix: int, y: float, iz: int) -> String:
	return "%d,%d,%d" % [ix, int(round(y / 0.45)), iz]


static func _heuristic_3d(x: float, y: float, z: float, gx: float, gy: float, gz: float) -> float:
	var dx := gx - x
	var dy := gy - y
	var dz := gz - z
	return sqrt(dx * dx + dy * dy + dz * dz)


static func _smooth_waypoints(
	world: BotNavWorld,
	start: Vector3,
	raw_points: Array[Vector3],
	player_height: float,
	clearance_margin: float
) -> Array[Vector3]:
	if raw_points.size() <= 1:
		return raw_points
	var smoothed: Array[Vector3] = []
	var anchor := start
	var idx := 0
	while idx < raw_points.size():
		var furthest := idx
		for j in range(raw_points.size() - 1, idx, -1):
			var target := raw_points[j]
			var seg := world.can_traverse_segment(
				anchor.x,
				anchor.y,
				anchor.z,
				target.x,
				target.z,
				player_height,
				clearance_margin
			)
			if bool(seg.get("passable", false)) and absf(float(seg.get("end_y", target.y)) - target.y) <= 0.65:
				furthest = j
				break
		var chosen := raw_points[furthest]
		smoothed.append(chosen)
		anchor = chosen
		idx = furthest + 1
	return smoothed


static func find_nav_path(world: BotNavWorld, start: Vector3, goal: Vector3, opts: Dictionary = {}) -> Dictionary:
	var cell_size := float(opts.get("cell_size", DEFAULT_CELL_SIZE))
	var player_height := float(opts.get("player_height", DEFAULT_PLAYER_HEIGHT))
	var clearance_margin := float(opts.get("clearance_margin", DEFAULT_CLEARANCE_MARGIN))
	var goal_radius := maxf(0.0, float(opts.get("goal_radius", 0.0)))
	var max_expanded := int(opts.get("max_expanded", DEFAULT_MAX_EXPANDED))
	var search_padding := float(opts.get("search_padding", DEFAULT_SEARCH_PADDING))

	var start_y := world.probe_ground_y(start.x, start.y, start.z)
	var start_norm := Vector3(start.x, start_y, start.z)
	var goal_ground_y := world.probe_ground_y(goal.x, goal.y, goal.z)

	var direct := world.can_traverse_segment(
		start_norm.x,
		start_norm.y,
		start_norm.z,
		goal.x,
		goal.z,
		player_height,
		clearance_margin
	)
	if bool(direct.get("passable", false)) and absf(float(direct.get("end_y", goal_ground_y)) - goal_ground_y) <= 0.85:
		return {
			"reachable": true,
			"waypoints": [Vector3(goal.x, float(direct.get("end_y", goal_ground_y)), goal.z)],
		}

	var eff_goal := Vector3(goal.x, goal_ground_y, goal.z)
	var direct_dist_xz := hypot2(goal.x - start_norm.x, goal.z - start_norm.z)
	if goal_radius > 0.35 and direct_dist_xz > goal_radius:
		var dir_to_start_x := (start_norm.x - goal.x) / direct_dist_xz
		var dir_to_start_z := (start_norm.z - goal.z) / direct_dist_xz
		var stop_dist := maxf(0.45, goal_radius * 0.85)
		var stop_x := goal.x + dir_to_start_x * stop_dist
		var stop_z := goal.z + dir_to_start_z * stop_dist
		var stop_y := world.probe_ground_y(stop_x, goal_ground_y, stop_z)
		var direct_stop := world.can_traverse_segment(
			start_norm.x,
			start_norm.y,
			start_norm.z,
			stop_x,
			stop_z,
			player_height,
			clearance_margin
		)
		if bool(direct_stop.get("passable", false)) and absf(float(direct_stop.get("end_y", stop_y)) - stop_y) <= 0.85:
			var final_check := world.can_traverse_segment(
				stop_x,
				float(direct_stop.get("end_y", stop_y)),
				stop_z,
				goal.x,
				goal.z,
				player_height,
				0.0
			)
			if bool(final_check.get("passable", false)):
				return {
					"reachable": true,
					"waypoints": [Vector3(stop_x, float(direct_stop.get("end_y", stop_y)), stop_z)],
				}

	if world.is_position_blocked(eff_goal.x, eff_goal.y, eff_goal.z, player_height, clearance_margin):
		var snap_r := maxf(0.45, minf(goal_radius if goal_radius > 0.0 else 0.65, 1.5))
		var snapped: Variant = world.find_safe_position_near(
			goal.x,
			goal.y,
			goal.z,
			start_norm.x - goal.x,
			start_norm.z - goal.z,
			snap_r,
			player_height
		)
		if snapped is Vector3:
			eff_goal = snapped

	var origin_x := start_norm.x
	var origin_z := start_norm.z
	var min_x := minf(start_norm.x, eff_goal.x) - search_padding
	var max_x := maxf(start_norm.x, eff_goal.x) + search_padding
	var min_z := minf(start_norm.z, eff_goal.z) - search_padding
	var max_z := maxf(start_norm.z, eff_goal.z) + search_padding

	var start_blocked := world.is_position_blocked(
		start_norm.x,
		start_norm.y,
		start_norm.z,
		player_height,
		clearance_margin
	)

	var open := _MinHeap.new()
	var best_g: Dictionary = {}
	var closed: Dictionary = {}

	var start_node := _SearchNode.new()
	start_node.key = _make_node_key(0, start_norm.y, 0)
	start_node.x = start_norm.x
	start_node.y = start_norm.y
	start_node.z = start_norm.z
	start_node.g = 0.0
	start_node.f = _heuristic_3d(start_norm.x, start_norm.y, start_norm.z, eff_goal.x, eff_goal.y, eff_goal.z)
	open.push(start_node)
	best_g[start_node.key] = 0.0

	var expanded := 0
	var reached: _SearchNode = null

	while open.size() > 0 and expanded < max_expanded:
		var cur := open.pop()
		if cur == null:
			break
		if closed.has(cur.key):
			continue
		closed[cur.key] = true
		expanded += 1

		var dist_eff := hypot2(cur.x - eff_goal.x, cur.z - eff_goal.z)
		if dist_eff <= cell_size * 0.9 and absf(cur.y - eff_goal.y) <= 0.65:
			var tail := world.can_traverse_segment(cur.x, cur.y, cur.z, eff_goal.x, eff_goal.z, player_height, clearance_margin)
			if bool(tail.get("passable", false)) or dist_eff <= cell_size * 0.55:
				reached = cur
				break

		if goal_radius > 0.35:
			var dist_raw := hypot2(cur.x - goal.x, cur.z - goal.z)
			if dist_raw <= goal_radius * 0.85 and absf(cur.y - goal_ground_y) <= 0.65:
				var line_ok := world.can_traverse_segment(cur.x, cur.y, cur.z, goal.x, goal.z, player_height, 0.0)
				if bool(line_ok.get("passable", false)):
					reached = cur
					break

		var edge_margin := 0.0 if (cur.parent == null and start_blocked) else clearance_margin

		for nb in NEIGHBORS:
			var dix: int = int(nb[0])
			var diz: int = int(nb[1])
			var step_mult: float = float(nb[2])
			var nix := cur.ix + dix
			var niz := cur.iz + diz
			var nx := origin_x + float(nix) * cell_size
			var nz := origin_z + float(niz) * cell_size
			if nx < min_x or nx > max_x or nz < min_z or nz > max_z:
				continue

			var seg := world.can_traverse_segment(cur.x, cur.y, cur.z, nx, nz, player_height, edge_margin)
			if not bool(seg.get("passable", false)):
				continue

			var end_y := float(seg.get("end_y", cur.y))
			if dix != 0 and diz != 0:
				var cx1 := origin_x + float(cur.ix + dix) * cell_size
				var cz1 := origin_z + float(cur.iz) * cell_size
				var cx2 := origin_x + float(cur.ix) * cell_size
				var cz2 := origin_z + float(cur.iz + diz) * cell_size
				var c1 := world.can_traverse_segment(cur.x, cur.y, cur.z, cx1, cz1, player_height, edge_margin)
				var c2 := world.can_traverse_segment(cur.x, cur.y, cur.z, cx2, cz2, player_height, edge_margin)
				if not bool(c1.get("passable", false)) and not bool(c2.get("passable", false)):
					continue

			var n_key := _make_node_key(nix, end_y, niz)
			if closed.has(n_key):
				continue

			var tent_g := cur.g + cell_size * step_mult + absf(end_y - cur.y) * 0.25
			if best_g.has(n_key) and tent_g >= float(best_g[n_key]):
				continue

			best_g[n_key] = tent_g
			var h := _heuristic_3d(nx, end_y, nz, eff_goal.x, eff_goal.y, eff_goal.z)
			var n_node := _SearchNode.new()
			n_node.key = n_key
			n_node.ix = nix
			n_node.iz = niz
			n_node.x = nx
			n_node.y = end_y
			n_node.z = nz
			n_node.g = tent_g
			n_node.f = tent_g + h * 1.15
			n_node.parent = cur
			open.push(n_node)

	if reached == null:
		return {"reachable": false, "waypoints": [] as Array[Vector3]}

	var raw_path: Array[Vector3] = []
	var cursor: _SearchNode = reached
	while cursor != null and cursor.parent != null:
		raw_path.append(Vector3(cursor.x, cursor.y, cursor.z))
		cursor = cursor.parent
	raw_path.reverse()

	if goal_radius <= 0.35:
		var has_last := not raw_path.is_empty()
		var last_pt: Vector3 = raw_path[raw_path.size() - 1] if has_last else start_norm
		if (not has_last) or hypot2(last_pt.x - eff_goal.x, last_pt.z - eff_goal.z) > 0.08:
			var tail_seg := world.can_traverse_segment(last_pt.x, last_pt.y, last_pt.z, eff_goal.x, eff_goal.z, player_height, 0.0)
			if bool(tail_seg.get("passable", false)):
				raw_path.append(Vector3(eff_goal.x, float(tail_seg.get("end_y", eff_goal.y)), eff_goal.z))

	if raw_path.is_empty():
		raw_path.append(eff_goal)

	var smoothed := _smooth_waypoints(world, start_norm, raw_path, player_height, clearance_margin)
	return {"reachable": true, "waypoints": smoothed}


static func hypot2(dx: float, dz: float) -> float:
	return sqrt(dx * dx + dz * dz)
