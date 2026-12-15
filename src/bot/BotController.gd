class_name BotController
extends RefCounted

const BotPathfinder = preload("res://src/bot/BotPathfinder.gd")

const ARRIVAL_STOP_RADIUS: float = 0.12
const ARRIVAL_SLOW_RADIUS: float = 0.85
const FOLLOW_HYSTERESIS: float = 0.18
const FOLLOW_STOP_TOLERANCE: float = 0.08
const FOLLOW_RESUME_HYSTERESIS: float = 0.40
const FOLLOW_SLOW_RADIUS: float = 1.20
const FOLLOW_SPRINT_ENTER_DIST: float = 3.20
const FOLLOW_SPRINT_EXIT_DIST: float = 2.10
const FOLLOW_MIN_APPROACH_SPEED: float = 0.55
const WAYPOINT_REACH_RADIUS: float = 0.30
const REPLAN_GOAL_SHIFT: float = 0.65
const REPLAN_COOLDOWN_SEC: float = 0.45
const TELEPORT_COOLDOWN_SEC: float = 1.50

var mode: String = "idle" # "idle" | "move_to" | "follow" | "look_at" | "joystick"
var paused: bool = false
var target_x: float = 0.0
var target_z: float = 0.0
var target_player_id: int = 0
var follow_distance: float = 1.6
var teleport_distance: Variant = null # float or null
var explicit_yaw: Variant = null # float or null
var explicit_pitch: Variant = null # float or null
var sprint: bool = false
var arrived: bool = true

var _waypoints: Array[Vector3] = []
var _waypoint_index: int = 0
var _replan_cooldown: float = 0.0
var _last_planned_goal: Variant = null # Vector3 or null
var _last_geometry_version: int = -1
var _path_blocked: bool = false
var _stuck_timer: float = 0.0
var _last_progress_pos: Variant = null # Vector3 or null
var _teleport_cooldown: float = 0.0
var _follow_prev_target: Variant = null # Vector3 or null
var _follow_vel_xz: Vector2 = Vector2.ZERO
var _follow_sample_accum: float = 0.0
var _follow_sprinting: bool = false

var _joy_x: float = 0.0
var _joy_z: float = 0.0
var _joy_yaw: Variant = null
var _joy_pitch: Variant = null
var _joy_ttl_remaining: float = 0.0


static func normalize_angle(rad: float) -> float:
	var a := rad
	while a > PI:
		a -= TAU
	while a < -PI:
		a += TAU
	return a


static func lerp_angle_rad(current: float, target: float, alpha: float) -> float:
	var diff := normalize_angle(target - current)
	return normalize_angle(current + diff * alpha)


func _reset_navigation_state() -> void:
	_waypoints.clear()
	_waypoint_index = 0
	_replan_cooldown = 0.0
	_last_planned_goal = null
	_last_geometry_version = -1
	_path_blocked = false
	_stuck_timer = 0.0
	_last_progress_pos = null
	_follow_prev_target = null
	_follow_vel_xz = Vector2.ZERO
	_follow_sample_accum = 0.0
	_follow_sprinting = false


func _update_follow_target_velocity(target: Vector3, dt: float) -> void:
	if not (_follow_prev_target is Vector3):
		_follow_prev_target = target
		_follow_vel_xz = Vector2.ZERO
		_follow_sample_accum = 0.0
		return
	var prev: Vector3 = _follow_prev_target
	_follow_sample_accum += dt
	var move_delta := Vector2(target.x - prev.x, target.z - prev.z)
	if move_delta.length_squared() > 1e-6 or _follow_sample_accum >= 0.12:
		var sample_dt := maxf(_follow_sample_accum, 0.016)
		var inst_vel := move_delta / sample_dt
		var inst_speed := inst_vel.length()
		if inst_speed > 8.0:
			inst_vel = inst_vel * (8.0 / inst_speed)
		var vel_alpha := 1.0 - exp(-sample_dt / 0.16)
		_follow_vel_xz = _follow_vel_xz.lerp(inst_vel, vel_alpha)
		if _follow_vel_xz.length_squared() < 1e-4 and move_delta.length_squared() <= 1e-6:
			_follow_vel_xz = Vector2.ZERO
		_follow_prev_target = target
		_follow_sample_accum = 0.0


func _effective_teleport_distance() -> float:
	if teleport_distance is float or teleport_distance is int:
		return float(teleport_distance)
	return maxf(follow_distance + 6.0, 10.0)


func _update_stuck_progress(local_pos: Vector3, dt: float) -> bool:
	if not (_last_progress_pos is Vector3):
		_last_progress_pos = local_pos
		_stuck_timer = 0.0
		return false
	var prev: Vector3 = _last_progress_pos
	var moved := BotPathfinder.hypot2(local_pos.x - prev.x, local_pos.z - prev.z)
	if moved >= 0.1:
		_last_progress_pos = local_pos
		_stuck_timer = 0.0
		return false
	_stuck_timer += dt
	return _stuck_timer >= 0.7


func _ensure_navigation_path(
	nav_world: BotPathfinder.BotNavWorld,
	local_pos: Vector3,
	goal: Vector3,
	goal_radius: float,
	player_height: float,
	force_replan: bool
) -> void:
	var geom_ver := nav_world.get_geometry_version()
	var geom_changed := geom_ver != _last_geometry_version
	var goal_shifted := true
	if _last_planned_goal is Vector3:
		var pg: Vector3 = _last_planned_goal
		goal_shifted = BotPathfinder.hypot2(goal.x - pg.x, goal.z - pg.z) > REPLAN_GOAL_SHIFT or absf(goal.y - pg.y) > 0.6
	var needs_initial := (not (_last_planned_goal is Vector3)) or (_waypoints.is_empty() and not _path_blocked)
	var should_replan := needs_initial or geom_changed or (_replan_cooldown <= 0.0 and (goal_shifted or force_replan or _path_blocked))
	if not should_replan:
		return

	var res := BotPathfinder.find_nav_path(nav_world, local_pos, goal, {
		"goal_radius": goal_radius,
		"player_height": player_height,
	})
	_last_planned_goal = goal
	_last_geometry_version = geom_ver
	_replan_cooldown = REPLAN_COOLDOWN_SEC

	var wps: Array = res.get("waypoints", [])
	if bool(res.get("reachable", false)) and not wps.is_empty():
		_waypoints.clear()
		for w in wps:
			if w is Vector3:
				_waypoints.append(w)
		_waypoint_index = 0
		_path_blocked = false
	else:
		_waypoints.clear()
		_waypoint_index = 0
		_path_blocked = true


func _advance_waypoint(local_pos: Vector3) -> Variant:
	while _waypoint_index < _waypoints.size() - 1:
		var wp := _waypoints[_waypoint_index]
		var d_xz := BotPathfinder.hypot2(wp.x - local_pos.x, wp.z - local_pos.z)
		if d_xz <= WAYPOINT_REACH_RADIUS and absf(wp.y - local_pos.y) <= 0.85:
			_waypoint_index += 1
		else:
			break
	if _waypoint_index < _waypoints.size():
		return _waypoints[_waypoint_index]
	return null


func set_paused(p: bool) -> void:
	paused = p


func is_paused() -> bool:
	return paused


func stop() -> Dictionary:
	mode = "idle"
	target_player_id = 0
	teleport_distance = null
	explicit_yaw = null
	explicit_pitch = null
	sprint = false
	arrived = true
	_reset_navigation_state()
	_joy_x = 0.0
	_joy_z = 0.0
	_joy_yaw = null
	_joy_pitch = null
	_joy_ttl_remaining = 0.0
	return get_state()


func set_command(cmd: Dictionary) -> Dictionary:
	var cmd_mode := str(cmd.get("mode", "stop")).strip_edges().to_lower()
	if cmd_mode == "stop":
		return stop()

	_joy_x = 0.0
	_joy_z = 0.0
	_joy_yaw = null
	_joy_pitch = null
	_joy_ttl_remaining = 0.0
	_reset_navigation_state()

	if cmd_mode == "move_to":
		mode = "move_to"
		target_x = float(cmd["x"]) if (cmd.has("x") and (cmd["x"] is float or cmd["x"] is int) and is_finite(float(cmd["x"]))) else 0.0
		target_z = float(cmd["z"]) if (cmd.has("z") and (cmd["z"] is float or cmd["z"] is int) and is_finite(float(cmd["z"]))) else 0.0
		target_player_id = 0
		teleport_distance = null
		explicit_yaw = float(cmd["yaw"]) if (cmd.has("yaw") and (cmd["yaw"] is float or cmd["yaw"] is int) and is_finite(float(cmd["yaw"]))) else null
		explicit_pitch = clampf(float(cmd["pitch"]), -1.2, 1.2) if (cmd.has("pitch") and (cmd["pitch"] is float or cmd["pitch"] is int) and is_finite(float(cmd["pitch"]))) else null
		sprint = bool(cmd.get("sprint", false))
		arrived = false
		return get_state()

	if cmd_mode == "follow":
		mode = "follow"
		var pid_v: Variant = cmd.get("playerId", 0)
		target_player_id = maxi(0, int(pid_v)) if (pid_v is int or pid_v is float) else 0
		var dist_v: Variant = cmd.get("distance", null)
		follow_distance = clampf(float(dist_v), 0.5, 10.0) if ((dist_v is float or dist_v is int) and is_finite(float(dist_v))) else 1.6
		var tp_v: Variant = cmd.get("teleportDistance", null)
		teleport_distance = clampf(float(tp_v), 3.0, 50.0) if ((tp_v is float or tp_v is int) and is_finite(float(tp_v))) else null
		explicit_yaw = null
		explicit_pitch = null
		sprint = bool(cmd.get("sprint", false))
		arrived = false
		return get_state()

	# look_at
	mode = "look_at"
	var look_pid: Variant = cmd.get("playerId", 0)
	target_player_id = maxi(0, int(look_pid)) if (look_pid is int or look_pid is float) else 0
	target_x = float(cmd["x"]) if (cmd.has("x") and (cmd["x"] is float or cmd["x"] is int) and is_finite(float(cmd["x"]))) else 0.0
	target_z = float(cmd["z"]) if (cmd.has("z") and (cmd["z"] is float or cmd["z"] is int) and is_finite(float(cmd["z"]))) else 0.0
	teleport_distance = null
	explicit_yaw = float(cmd["yaw"]) if (cmd.has("yaw") and (cmd["yaw"] is float or cmd["yaw"] is int) and is_finite(float(cmd["yaw"]))) else null
	explicit_pitch = clampf(float(cmd["pitch"]), -1.2, 1.2) if (cmd.has("pitch") and (cmd["pitch"] is float or cmd["pitch"] is int) and is_finite(float(cmd["pitch"]))) else null
	sprint = false
	arrived = true
	return get_state()


func push_joystick(input: Dictionary) -> void:
	var raw_x := float(input["moveX"]) if (input.has("moveX") and (input["moveX"] is float or input["moveX"] is int) and is_finite(float(input["moveX"]))) else 0.0
	var raw_z := float(input["moveZ"]) if (input.has("moveZ") and (input["moveZ"] is float or input["moveZ"] is int) and is_finite(float(input["moveZ"]))) else 0.0
	var mag := BotPathfinder.hypot2(raw_x, raw_z)
	if mag > 1.0:
		_joy_x = raw_x / mag
		_joy_z = raw_z / mag
	else:
		_joy_x = clampf(raw_x, -1.0, 1.0)
		_joy_z = clampf(raw_z, -1.0, 1.0)
	_joy_yaw = float(input["yaw"]) if (input.has("yaw") and (input["yaw"] is float or input["yaw"] is int) and is_finite(float(input["yaw"]))) else null
	_joy_pitch = clampf(float(input["pitch"]), -1.2, 1.2) if (input.has("pitch") and (input["pitch"] is float or input["pitch"] is int) and is_finite(float(input["pitch"]))) else null
	sprint = bool(input.get("sprint", false))
	var ttl_ms := float(input.get("ttlMs", 350.0)) if (input.get("ttlMs", null) is float or input.get("ttlMs", null) is int) else 350.0
	_joy_ttl_remaining = clampf(ttl_ms / 1000.0, 0.05, 2.0)
	mode = "joystick"
	arrived = false


func get_state() -> Dictionary:
	var st: Dictionary = {
		"mode": mode,
		"paused": paused,
		"sprint": sprint,
		"arrived": arrived,
	}
	if mode == "move_to" or (mode == "look_at" and target_player_id == 0 and explicit_yaw == null):
		st["targetPos"] = [target_x, target_z]
	if target_player_id > 0:
		st["targetPlayerId"] = target_player_id
	if mode == "follow":
		st["followDistance"] = follow_distance
		st["teleportDistance"] = _effective_teleport_distance()
	if mode == "follow" or mode == "move_to":
		st["waypointCount"] = _waypoints.size()
		st["pathBlocked"] = _path_blocked
	return st


func _idle_output() -> Dictionary:
	return {
		"world_move_x": 0.0,
		"world_move_z": 0.0,
		"speed_multiplier": 0.0,
		"sprint": false,
		"target_body_yaw": null,
		"target_cam_yaw": null,
		"target_look_pitch": null,
		"arrived": arrived,
		"teleport_to": null,
	}


func step(dt: float, ctx: Dictionary) -> Dictionary:
	if paused or mode == "idle":
		return _idle_output()

	var safe_dt := clampf(dt, 0.0, 0.2)
	_replan_cooldown = maxf(0.0, _replan_cooldown - safe_dt)
	_teleport_cooldown = maxf(0.0, _teleport_cooldown - safe_dt)

	var local_pos: Vector3 = ctx.get("local_pos", Vector3.ZERO)
	var local_yaw: float = float(ctx.get("local_yaw", 0.0))
	var eye_height: float = float(ctx.get("eye_height", 1.5))
	var posture_height: float = float(ctx.get("posture_height", 1.65))
	var eye_y := local_pos.y + eye_height
	var nav_world: BotPathfinder.BotNavWorld = ctx.get("nav_world", null)
	var get_player_pos: Callable = ctx.get("get_player_pos", Callable())

	if mode == "move_to":
		var dx_goal := target_x - local_pos.x
		var dz_goal := target_z - local_pos.z
		var dist_goal := BotPathfinder.hypot2(dx_goal, dz_goal)
		if dist_goal <= ARRIVAL_STOP_RADIUS:
			var final_yaw: Variant = explicit_yaw
			var final_pitch: Variant = explicit_pitch
			mode = "idle"
			sprint = false
			arrived = true
			_reset_navigation_state()
			return {
				"world_move_x": 0.0,
				"world_move_z": 0.0,
				"speed_multiplier": 0.0,
				"sprint": false,
				"target_body_yaw": final_yaw,
				"target_cam_yaw": normalize_angle(float(final_yaw) + PI) if final_yaw != null else null,
				"target_look_pitch": final_pitch,
				"arrived": true,
				"teleport_to": null,
			}

		var steer_x := target_x
		var steer_z := target_z
		var is_final_leg := true
		if nav_world != null:
			var stuck := _update_stuck_progress(local_pos, safe_dt)
			var goal_y := nav_world.probe_ground_y(target_x, local_pos.y, target_z)
			_ensure_navigation_path(nav_world, local_pos, Vector3(target_x, goal_y, target_z), 0.0, posture_height, stuck)
			var wp: Variant = _advance_waypoint(local_pos)
			if wp is Vector3:
				steer_x = (wp as Vector3).x
				steer_z = (wp as Vector3).z
				is_final_leg = _waypoint_index >= _waypoints.size() - 1

		var dx := steer_x - local_pos.x
		var dz := steer_z - local_pos.z
		var dist := BotPathfinder.hypot2(dx, dz)
		if dist <= 1e-5:
			return _idle_output()

		var dir_x := dx / dist
		var dir_z := dz / dist
		var slow_dist := dist_goal if is_final_leg else dist
		var speed_mult := clampf(slow_dist / ARRIVAL_SLOW_RADIUS, 0.25, 1.0) if (is_final_leg and slow_dist < ARRIVAL_SLOW_RADIUS) else 1.0
		var body_yaw := atan2(dir_x, dir_z)
		return {
			"world_move_x": dir_x,
			"world_move_z": dir_z,
			"speed_multiplier": speed_mult,
			"sprint": sprint and ((not is_final_leg) or slow_dist > ARRIVAL_SLOW_RADIUS),
			"target_body_yaw": body_yaw,
			"target_cam_yaw": normalize_angle(body_yaw + PI),
			"target_look_pitch": explicit_pitch,
			"arrived": false,
			"teleport_to": null,
		}

	if mode == "follow":
		var target_var: Variant = get_player_pos.call(target_player_id) if (target_player_id > 0 and get_player_pos.is_valid()) else null
		if not (target_var is Vector3):
			return _idle_output()
		var target: Vector3 = target_var
		_update_follow_target_velocity(target, safe_dt)
		var walk_speed := maxf(0.1, float(ctx.get("walk_speed", 3.6)))

		var dx := target.x - local_pos.x
		var dy := target.y - local_pos.y
		var dz := target.z - local_pos.z
		var dist := BotPathfinder.hypot2(dx, dz)
		var dist_3d := sqrt(dx * dx + dy * dy + dz * dz)
		var face_yaw := atan2(dx, dz) if dist > 1e-3 else local_yaw
		var target_head_y := target.y + 1.48
		var look_pitch := clampf(-atan2(target_head_y - eye_y, maxf(0.25, dist)), -1.2, 1.2)
		var target_away_speed := ((_follow_vel_xz.x * dx + _follow_vel_xz.y * dz) / dist) if dist > 1e-4 else 0.0

		var has_clear_line := true
		if nav_world != null:
			var seg_clear := nav_world.can_traverse_segment(local_pos.x, local_pos.y, local_pos.z, target.x, target.z, posture_height, 0.0)
			has_clear_line = bool(seg_clear.get("passable", false))

		var direct_level := absf(dy) <= 1.2 and has_clear_line
		var should_hold_arrived := false
		if direct_level:
			if arrived:
				should_hold_arrived = dist <= follow_distance + FOLLOW_RESUME_HYSTERESIS
			else:
				var target_moving_away := target_away_speed > 0.22
				var too_close := dist <= maxf(0.45, follow_distance - 0.15)
				should_hold_arrived = too_close or (dist <= follow_distance + FOLLOW_STOP_TOLERANCE and not target_moving_away)

		if should_hold_arrived:
			arrived = true
			_follow_sprinting = false
			_stuck_timer = 0.0
			_last_progress_pos = local_pos
			_path_blocked = false
			_waypoints.clear()
			_waypoint_index = 0
			return {
				"world_move_x": 0.0,
				"world_move_z": 0.0,
				"speed_multiplier": 0.0,
				"sprint": false,
				"target_body_yaw": face_yaw,
				"target_cam_yaw": normalize_angle(face_yaw + PI),
				"target_look_pitch": look_pitch,
				"arrived": true,
				"teleport_to": null,
			}

		arrived = false
		var stuck := false
		if nav_world != null:
			stuck = _update_stuck_progress(local_pos, safe_dt)
			if direct_level:
				# Clear line of sight: steer directly toward the live target instead of stale 0.45s waypoints.
				_waypoints.clear()
				_waypoint_index = 0
				_path_blocked = false
				_last_planned_goal = target
			else:
				_ensure_navigation_path(nav_world, local_pos, target, follow_distance, posture_height, stuck)

		var tp_threshold := _effective_teleport_distance()
		var needs_dist_tp := dist_3d >= tp_threshold
		var needs_blocked_tp := (_path_blocked and dist_3d > follow_distance + 1.5 and _stuck_timer >= 2.0) or (_stuck_timer >= 3.0 and dist_3d > follow_distance + 1.2)

		if _teleport_cooldown <= 0.0 and (needs_dist_tp or needs_blocked_tp):
			var tp_dist_want := clampf(follow_distance, 0.9, 2.0)
			var dest_var: Variant = null
			if nav_world != null:
				dest_var = nav_world.find_safe_position_near(target.x, target.y, target.z, -dx, -dz, tp_dist_want, posture_height)
			var dest: Vector3
			if dest_var is Vector3:
				dest = dest_var
			else:
				var inv := (1.0 / dist) if dist > 1e-3 else 0.0
				dest = Vector3(
					target.x - (dx * inv * tp_dist_want if inv > 0.0 else 0.0),
					target.y,
					target.z - (dz * inv * tp_dist_want if inv > 0.0 else tp_dist_want)
				)
			var tp_dx := target.x - dest.x
			var tp_dz := target.z - dest.z
			var tp_d := BotPathfinder.hypot2(tp_dx, tp_dz)
			var tp_yaw := atan2(tp_dx, tp_dz) if tp_d > 1e-3 else face_yaw
			var tp_pitch := clampf(-atan2(target.y + 1.48 - (dest.y + eye_height), maxf(0.25, tp_d)), -1.2, 1.2)
			_teleport_cooldown = TELEPORT_COOLDOWN_SEC
			_reset_navigation_state()
			arrived = true
			return {
				"world_move_x": 0.0,
				"world_move_z": 0.0,
				"speed_multiplier": 0.0,
				"sprint": false,
				"target_body_yaw": tp_yaw,
				"target_cam_yaw": normalize_angle(tp_yaw + PI),
				"target_look_pitch": tp_pitch,
				"arrived": true,
				"teleport_to": {
					"x": dest.x,
					"y": dest.y,
					"z": dest.z,
					"yaw": tp_yaw,
				},
			}

		var steer_x := target.x
		var steer_z := target.z
		var is_final_leg := true
		if nav_world != null and not direct_level:
			var wp: Variant = _advance_waypoint(local_pos)
			if wp is Vector3:
				var wp_v: Vector3 = wp
				var wp_dist := BotPathfinder.hypot2(wp_v.x - local_pos.x, wp_v.z - local_pos.z)
				if _waypoint_index >= _waypoints.size() - 1 and wp_dist <= WAYPOINT_REACH_RADIUS and dist > follow_distance + FOLLOW_STOP_TOLERANCE:
					_replan_cooldown = 0.0
					_ensure_navigation_path(nav_world, local_pos, target, follow_distance, posture_height, true)
					wp = _advance_waypoint(local_pos)
			if wp is Vector3:
				steer_x = (wp as Vector3).x
				steer_z = (wp as Vector3).z
				is_final_leg = _waypoint_index >= _waypoints.size() - 1

		var step_dx := steer_x - local_pos.x
		var step_dz := steer_z - local_pos.z
		var step_dist := BotPathfinder.hypot2(step_dx, step_dz)
		if step_dist <= 1e-5:
			return {
				"world_move_x": 0.0,
				"world_move_z": 0.0,
				"speed_multiplier": 0.0,
				"sprint": false,
				"target_body_yaw": face_yaw,
				"target_cam_yaw": normalize_angle(face_yaw + PI),
				"target_look_pitch": look_pitch,
				"arrived": false,
				"teleport_to": null,
			}

		var dir_x := step_dx / step_dist
		var dir_z := step_dz / step_dist
		var remaining := maxf(0.0, dist - follow_distance)
		if sprint:
			_follow_sprinting = true
		elif _follow_sprinting:
			if remaining < FOLLOW_SPRINT_EXIT_DIST:
				_follow_sprinting = false
		else:
			if remaining > FOLLOW_SPRINT_ENTER_DIST:
				_follow_sprinting = true
		var should_sprint := _follow_sprinting

		var speed_mult := 1.0
		if is_final_leg and not should_sprint:
			var ff_speed := clampf(target_away_speed, 0.0, walk_speed)
			var gap_ratio := clampf(remaining / FOLLOW_SLOW_RADIUS, 0.0, 1.0)
			var desired_speed := clampf(ff_speed + gap_ratio * (walk_speed - ff_speed * 0.65), 0.0, walk_speed)
			if remaining > FOLLOW_STOP_TOLERANCE and desired_speed < FOLLOW_MIN_APPROACH_SPEED:
				desired_speed = minf(walk_speed, FOLLOW_MIN_APPROACH_SPEED)
			speed_mult = clampf(desired_speed / walk_speed, 0.0, 1.0)

		var move_yaw := face_yaw if (is_final_leg and has_clear_line) else atan2(dir_x, dir_z)
		return {
			"world_move_x": dir_x,
			"world_move_z": dir_z,
			"speed_multiplier": speed_mult,
			"sprint": should_sprint,
			"target_body_yaw": move_yaw,
			"target_cam_yaw": normalize_angle(move_yaw + PI),
			"target_look_pitch": look_pitch,
			"arrived": false,
			"teleport_to": null,
		}

	if mode == "look_at":
		if target_player_id > 0:
			var target_var: Variant = get_player_pos.call(target_player_id) if get_player_pos.is_valid() else null
			if not (target_var is Vector3):
				return _idle_output()
			var target: Vector3 = target_var
			var dx := target.x - local_pos.x
			var dz := target.z - local_pos.z
			var dist := BotPathfinder.hypot2(dx, dz)
			var body_yaw := atan2(dx, dz) if dist > 1e-3 else local_yaw
			var look_pitch := clampf(-atan2(target.y + 1.48 - eye_y, maxf(0.25, dist)), -1.2, 1.2)
			return {
				"world_move_x": 0.0,
				"world_move_z": 0.0,
				"speed_multiplier": 0.0,
				"sprint": false,
				"target_body_yaw": body_yaw,
				"target_cam_yaw": normalize_angle(body_yaw + PI),
				"target_look_pitch": look_pitch,
				"arrived": true,
				"teleport_to": null,
			}

		if explicit_yaw != null or explicit_pitch != null:
			return {
				"world_move_x": 0.0,
				"world_move_z": 0.0,
				"speed_multiplier": 0.0,
				"sprint": false,
				"target_body_yaw": explicit_yaw,
				"target_cam_yaw": normalize_angle(float(explicit_yaw) + PI) if explicit_yaw != null else null,
				"target_look_pitch": explicit_pitch,
				"arrived": true,
				"teleport_to": null,
			}

		var dx := target_x - local_pos.x
		var dz := target_z - local_pos.z
		var dist := BotPathfinder.hypot2(dx, dz)
		var body_yaw := atan2(dx, dz) if dist > 1e-3 else local_yaw
		return {
			"world_move_x": 0.0,
			"world_move_z": 0.0,
			"speed_multiplier": 0.0,
			"sprint": false,
			"target_body_yaw": body_yaw,
			"target_cam_yaw": normalize_angle(body_yaw + PI),
			"target_look_pitch": explicit_pitch if explicit_pitch != null else 0.0,
			"arrived": true,
			"teleport_to": null,
		}

	# joystick mode with TTL expiry
	_joy_ttl_remaining -= safe_dt
	if _joy_ttl_remaining <= 0.0:
		stop()
		return {
			"world_move_x": 0.0,
			"world_move_z": 0.0,
			"speed_multiplier": 0.0,
			"sprint": false,
			"target_body_yaw": null,
			"target_cam_yaw": null,
			"target_look_pitch": null,
			"arrived": true,
			"teleport_to": null,
		}

	var base_yaw: float = float(_joy_yaw) if _joy_yaw != null else local_yaw
	var fwd_x := sin(base_yaw)
	var fwd_z := cos(base_yaw)
	var right_x := cos(base_yaw)
	var right_z := -sin(base_yaw)
	var wx := fwd_x * _joy_z + right_x * _joy_x
	var wz := fwd_z * _joy_z + right_z * _joy_x
	var w_mag := BotPathfinder.hypot2(wx, wz)
	var out_body_yaw: Variant = _joy_yaw if _joy_yaw != null else (atan2(wx, wz) if w_mag > 0.15 else null)
	return {
		"world_move_x": wx / maxf(1.0, w_mag) if w_mag > 1e-4 else 0.0,
		"world_move_z": wz / maxf(1.0, w_mag) if w_mag > 1e-4 else 0.0,
		"speed_multiplier": clampf(BotPathfinder.hypot2(_joy_x, _joy_z), 0.0, 1.0),
		"sprint": sprint,
		"target_body_yaw": out_body_yaw,
		"target_cam_yaw": normalize_angle(float(_joy_yaw) + PI) if _joy_yaw != null else null,
		"target_look_pitch": _joy_pitch,
		"arrived": false,
		"teleport_to": null,
	}
