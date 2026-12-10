class_name VisionCapture
extends RefCounted

const VrmLoader = preload("res://src/avatar/VrmLoader.gd")

var _viewport: SubViewport = null
var _camera: Camera3D = null


static func compute_vision_camera_pose(
	mode: String,
	local_pos: Vector3,
	local_yaw: float,
	local_eye_height: float,
	local_look_pitch: float,
	candidates: Array,
	target_player_id: int = 0
) -> Dictionary:
	if mode == "look_at":
		var id := maxi(0, target_player_id)
		var candidate: Dictionary = {}
		var found := false
		var avail_ids: Array[String] = []
		for c_var in candidates:
			if typeof(c_var) != TYPE_DICTIONARY:
				continue
			var c: Dictionary = c_var
			avail_ids.append(str(c.get("playerId", 0)))
			if int(c.get("playerId", 0)) == id:
				candidate = c
				found = true
		if not found:
			var avail_str := ", ".join(avail_ids) if not avail_ids.is_empty() else "无"
			return {"ok": false, "error": "目标玩家 #%d 不在当前房间内（当前其他玩家 ID: %s）" % [id, avail_str]}

		var p_arr: Array = candidate.get("pos", [0.0, 0.0, 0.0])
		var r_arr: Array = candidate.get("rot", [0.0, 0.0, 0.0, 1.0])
		var tx := float(p_arr[0])
		var ty := float(p_arr[1])
		var tz := float(p_arr[2])

		var dx := local_pos.x - tx
		var dz := local_pos.z - tz
		var dist := sqrt(dx * dx + dz * dz)
		if dist < 0.25:
			var qx := float(r_arr[0])
			var qy := float(r_arr[1])
			var qz := float(r_arr[2])
			var qw := float(r_arr[3])
			var target_yaw := atan2(2.0 * (qw * qy + qx * qz), 1.0 - 2.0 * (qy * qy + qz * qz))
			dx = sin(target_yaw)
			dz = cos(target_yaw)
		else:
			dx /= dist
			dz /= dist
		var cam_dist := 2.35
		var head_h := float(candidate.get("headHeight", 1.7))
		var focus_y := ty + minf(1.15, maxf(0.8, head_h * 0.56))
		return {
			"ok": true,
			"position": Vector3(tx + dx * cam_dist, ty + 1.12, tz + dz * cam_dist),
			"target": Vector3(tx, focus_y, tz),
		}

	if mode == "overview":
		var min_x := local_pos.x
		var max_x := local_pos.x
		var min_z := local_pos.z
		var max_z := local_pos.z
		for c_var in candidates:
			if typeof(c_var) != TYPE_DICTIONARY:
				continue
			var p_arr: Array = (c_var as Dictionary).get("pos", [0.0, 0.0, 0.0])
			var px := float(p_arr[0])
			var pz := float(p_arr[2])
			min_x = minf(min_x, px)
			max_x = maxf(max_x, px)
			min_z = minf(min_z, pz)
			max_z = maxf(max_z, pz)
		var cx := (min_x + max_x) * 0.5
		var cz := (min_z + max_z) * 0.5
		var span := maxf(2.0, sqrt((max_x - min_x) * (max_x - min_x) + (max_z - min_z) * (max_z - min_z)) * 0.5)
		return {
			"ok": true,
			"position": Vector3(cx, maxf(6.5, span * 1.45 + 4.0), cz + maxf(5.5, span * 1.2 + 3.5)),
			"target": Vector3(cx, 0.8, cz),
		}

	# first_person: localYaw is VRM body forward (+Z -> sin(yaw), cos(yaw))
	var clamped_pitch := clampf(local_look_pitch, -1.25, 1.25)
	var cos_pitch := cos(clamped_pitch)
	var dir_x := sin(local_yaw) * cos_pitch
	var dir_y := -sin(clamped_pitch)
	var dir_z := cos(local_yaw) * cos_pitch

	var eye_x := local_pos.x + sin(local_yaw) * 0.16
	var eye_y := local_pos.y + local_eye_height
	var eye_z := local_pos.z + cos(local_yaw) * 0.16
	return {
		"ok": true,
		"position": Vector3(eye_x, eye_y, eye_z),
		"target": Vector3(eye_x + dir_x, eye_y + dir_y, eye_z + dir_z),
	}


static func _build_camera_basis(cam_pos: Vector3, cam_target: Vector3) -> Dictionary:
	var forward := cam_target - cam_pos
	if forward.length_squared() < 1e-8:
		forward = Vector3(0.0, 0.0, 1.0)
	else:
		forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	if right.length_squared() < 1e-8:
		right = forward.cross(Vector3.RIGHT)
	right = right.normalized()
	var up := right.cross(forward).normalized()
	var back := -forward
	return {"right": right, "up": up, "back": back}


static func project_visible_players(
	cam_pos: Vector3,
	cam_target: Vector3,
	fov_deg: float,
	aspect: float,
	near_plane: float,
	far_plane: float,
	local_pos: Vector3,
	local_yaw: float,
	candidates: Array
) -> Array:
	var basis_d := _build_camera_basis(cam_pos, cam_target)
	var right: Vector3 = basis_d["right"]
	var up: Vector3 = basis_d["up"]
	var back: Vector3 = basis_d["back"]

	var tan_half_fov := tan(deg_to_rad(fov_deg) * 0.5)
	var fwd_x := sin(local_yaw)
	var fwd_z := cos(local_yaw)
	var right_x := -cos(local_yaw)
	var right_z := sin(local_yaw)

	var visible: Array = []
	for c_var in candidates:
		if typeof(c_var) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = c_var
		var p_arr: Array = c.get("pos", [0.0, 0.0, 0.0])
		var px := float(p_arr[0])
		var py := float(p_arr[1])
		var pz := float(p_arr[2])
		var head_h := maxf(1.2, float(c.get("headHeight", 1.85)))
		var b_min := Vector3(px - 0.35, py, pz - 0.35)
		var b_max := Vector3(px + 0.35, py + head_h, pz + 0.35)

		var x_min := 1.0
		var y_min := 1.0
		var x_max := 0.0
		var y_max := 0.0
		var any_in_frustum := false

		for bx in [b_min.x, b_max.x]:
			for by in [b_min.y, b_max.y]:
				for bz in [b_min.z, b_max.z]:
					var rel := Vector3(bx, by, bz) - cam_pos
					var vx := rel.dot(right)
					var vy := rel.dot(up)
					var vz := rel.dot(back)
					var depth := -vz
					if depth <= near_plane or depth >= far_plane:
						continue
					var ndc_x := vx / (depth * tan_half_fov * aspect)
					var ndc_y := vy / (depth * tan_half_fov)
					if absf(ndc_x) <= 1.25 and absf(ndc_y) <= 1.25:
						any_in_frustum = true
					var u := clampf((ndc_x + 1.0) * 0.5, 0.0, 1.0)
					var v := clampf((1.0 - ndc_y) * 0.5, 0.0, 1.0)
					x_min = minf(x_min, u)
					x_max = maxf(x_max, u)
					y_min = minf(y_min, v)
					y_max = maxf(y_max, v)

		if not any_in_frustum or x_max <= x_min or y_max <= y_min:
			continue

		var dx := px - local_pos.x
		var dz := pz - local_pos.z
		var dist := sqrt(dx * dx + dz * dz)
		var bearing_deg := atan2(dx * right_x + dz * right_z, dx * fwd_x + dz * fwd_z) * (180.0 / PI)

		visible.append({
			"playerId": int(c.get("playerId", 0)),
			"name": str(c.get("name", "")),
			"distance": roundf(dist * 1000.0) / 1000.0,
			"bearingDeg": roundf(bearing_deg * 10.0) / 10.0,
			"screenBbox": [
				roundf(x_min * 1000.0) / 1000.0,
				roundf(y_min * 1000.0) / 1000.0,
				roundf(x_max * 1000.0) / 1000.0,
				roundf(y_max * 1000.0) / 1000.0,
			],
			"speaking": bool(c.get("speaking", false)),
			"hasVrm": bool(c.get("hasVrm", false)),
		})

	visible.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("distance", 0.0)) < float(b.get("distance", 0.0))
	)
	return visible


func _ensure_viewport(parent_node: Node, world_3d: World3D, width: int, height: int) -> void:
	if _viewport == null or not is_instance_valid(_viewport):
		_viewport = SubViewport.new()
		_viewport.name = "BotVisionViewport"
		_viewport.own_world_3d = false
		_viewport.transparent_bg = false
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_viewport.handle_input_locally = false
		_viewport.gui_disable_input = true
		parent_node.add_child(_viewport)

		_camera = Camera3D.new()
		_camera.name = "BotVisionCamera"
		_camera.near = 0.06
		_camera.far = 4000.0
		_camera.current = true
		_viewport.add_child(_camera)

	_viewport.world_3d = world_3d
	_viewport.size = Vector2i(width, height)


func capture(parent_node: Node, world_3d: World3D, opts: Dictionary) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return {"ok": false, "error": "vision capture requires GPU renderer (unavailable in headless mode)"}
	if parent_node == null or not is_instance_valid(parent_node) or world_3d == null:
		return {"ok": false, "error": "world 3d context unavailable"}

	var req: Dictionary = opts.get("request", {})
	var raw_mode := str(req.get("mode", "first_person")).strip_edges().to_lower()
	var mode := raw_mode if (raw_mode == "look_at" or raw_mode == "overview") else "first_person"
	var width := int(round(clampf(float(req.get("width", 640)), 160.0, 1280.0)))
	var height := int(round(clampf(float(req.get("height", 360)), 120.0, 720.0)))
	var quality := clampf(float(req.get("quality", 0.78)), 0.3, 0.95)
	var fov := clampf(float(req.get("fov", 62.0)), 30.0, 110.0)
	var target_pid := int(req.get("playerId", 0))

	var local_pos: Vector3 = opts.get("local_pos", Vector3.ZERO)
	var local_yaw: float = float(opts.get("local_yaw", 0.0))
	var local_eye_height: float = float(opts.get("local_eye_height", 1.5))
	var local_look_pitch: float = float(opts.get("local_look_pitch", 0.0))
	var candidates: Array = opts.get("candidates", [])

	var pose := compute_vision_camera_pose(
		mode,
		local_pos,
		local_yaw,
		local_eye_height,
		local_look_pitch,
		candidates,
		target_pid
	)
	if not bool(pose.get("ok", false)):
		return {"ok": false, "error": str(pose.get("error", "failed computing camera pose"))}

	var cam_pos: Vector3 = pose["position"]
	var cam_target: Vector3 = pose["target"]
	var visible_players := project_visible_players(
		cam_pos,
		cam_target,
		fov,
		float(width) / float(height),
		0.06,
		200.0,
		local_pos,
		local_yaw,
		candidates
	)

	_ensure_viewport(parent_node, world_3d, width, height)
	_camera.fov = fov
	_camera.cull_mask = (VrmLoader.LAYER_WORLD | VrmLoader.LAYER_FIRST_PERSON) if mode == "first_person" else (VrmLoader.LAYER_WORLD | VrmLoader.LAYER_THIRD_PERSON)
	_camera.look_at_from_position(cam_pos, cam_target, Vector3.UP)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	if _viewport == null or not is_instance_valid(_viewport):
		return {"ok": false, "error": "vision viewport disposed"}

	var tex := _viewport.get_texture()
	var img := tex.get_image() if tex != null else null
	if img == null or img.is_empty():
		return {"ok": false, "error": "failed to read rendered viewport image"}

	var jpg := img.save_jpg_to_buffer(quality)
	if jpg.is_empty():
		return {"ok": false, "error": "failed encoding JPEG image"}

	return {
		"ok": true,
		"result": {
			"mimeType": "image/jpeg",
			"width": width,
			"height": height,
			"mode": mode,
			"imageBase64": Marshalls.raw_to_base64(jpg),
			"cameraPos": [
				roundf(cam_pos.x * 1000.0) / 1000.0,
				roundf(cam_pos.y * 1000.0) / 1000.0,
				roundf(cam_pos.z * 1000.0) / 1000.0,
			],
			"cameraTarget": [
				roundf(cam_target.x * 1000.0) / 1000.0,
				roundf(cam_target.y * 1000.0) / 1000.0,
				roundf(cam_target.z * 1000.0) / 1000.0,
			],
			"visiblePlayers": visible_players,
			"capturedAt": int(Time.get_unix_time_from_system() * 1000.0),
		},
	}


func dispose() -> void:
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.queue_free()
	_viewport = null
	_camera = null
