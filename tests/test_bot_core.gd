extends SceneTree

const BotPathfinder = preload("res://src/bot/BotPathfinder.gd")
const BotController = preload("res://src/bot/BotController.gd")
const VisionCapture = preload("res://src/bot/VisionCapture.gd")
const VrmAvatarController = preload("res://src/avatar/VrmAvatarController.gd")
const OscVmcCodec = preload("res://src/avatar/OscVmcCodec.gd")


class GridObstacleNavWorld:
	extends BotPathfinder.BotNavWorld

	var boxes: Array[Rect2] = [] # Rect2(x_min, z_min, width, depth)
	var geom_ver: int = 1

	func get_geometry_version() -> int:
		return geom_ver

	func probe_ground_y(_x: float, _ref_y: float, _z: float, _step_clearance: float = 0.45) -> float:
		return 0.0

	func is_position_blocked(x: float, _base_y: float, z: float, _player_height: float = 1.65, margin: float = 0.02) -> bool:
		var r := 0.25 + maxf(0.0, margin)
		for b in boxes:
			if x + r > b.position.x and x - r < b.end.x and z + r > b.position.y and z - r < b.end.y:
				return true
		return false

	func can_traverse_segment(from_x: float, _from_y: float, from_z: float, to_x: float, to_z: float, player_height: float = 1.65, margin: float = 0.02) -> Dictionary:
		var dx := to_x - from_x
		var dz := to_z - from_z
		var dist := sqrt(dx * dx + dz * dz)
		var steps := maxi(1, int(ceil(dist / 0.15)))
		for s in range(steps + 1):
			var t := float(s) / float(steps)
			if is_position_blocked(from_x + dx * t, 0.0, from_z + dz * t, player_height, margin):
				return {"passable": false, "end_y": 0.0}
		return {"passable": true, "end_y": 0.0}


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _assert_near(a: float, b: float, eps: float, msg: String) -> bool:
	if absf(a - b) > eps:
		_fail("%s (got=%f expected=%f)" % [msg, a, b])
		return false
	return true


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	if not _test_pathfinder():
		return
	if not _test_bot_controller():
		return
	if not _test_follow_smoothness_and_hysteresis():
		return
	if not _test_expression_mixer_and_vmc():
		return
	if not _test_vision_capture_math():
		return
	print("ALL Bot Core TESTS PASSED")
	quit(0)


func _test_pathfinder() -> bool:
	var nav := GridObstacleNavWorld.new()
	# 1. Open path goes direct
	var open_res := BotPathfinder.find_nav_path(nav, Vector3(0, 0, 0), Vector3(0, 0, 3))
	if not _assert_true(bool(open_res.get("reachable", false)), "open path should be reachable"):
		return false
	if not _assert_true((open_res["waypoints"] as Array).size() == 1, "open path should have 1 direct waypoint"):
		return false

	# 2. Obstacle wall in middle forces detour
	nav.boxes.append(Rect2(-1.2, 1.0, 2.4, 0.6))
	var blocked_res := BotPathfinder.find_nav_path(nav, Vector3(0, 0, 0), Vector3(0, 0, 3))
	if not _assert_true(bool(blocked_res.get("reachable", false)), "detour path around barrier should be reachable"):
		return false
	var wps: Array = blocked_res["waypoints"]
	if not _assert_true(wps.size() >= 2, "detour path should have >=2 waypoints"):
		return false
	var prev := Vector3(0, 0, 0)
	for wp_v in wps:
		var wp: Vector3 = wp_v
		var seg := nav.can_traverse_segment(prev.x, prev.y, prev.z, wp.x, wp.z)
		if not _assert_true(bool(seg["passable"]), "each waypoint segment must be obstacle-free"):
			return false
		prev = wp

	# 3. Enclosed goal becomes unreachable
	nav.boxes.clear()
	nav.boxes.append(Rect2(-10.0, 1.5, 20.0, 1.0))
	var unreach := BotPathfinder.find_nav_path(nav, Vector3(0, 0, 0), Vector3(0, 0, 4), {"max_expanded": 400})
	if not _assert_true(not bool(unreach.get("reachable", true)), "wide barrier should be unreachable within small max_expanded"):
		return false

	return true


func _test_bot_controller() -> bool:
	var bc := BotController.new()
	var st := bc.set_command({"mode": "move_to", "x": 0.0, "z": 2.0, "yaw": 1.2, "pitch": 0.25, "sprint": true})
	if not _assert_true(str(st["mode"]) == "move_to" and not bool(st["arrived"]), "move_to init state"):
		return false

	var step1 := bc.step(0.05, {
		"local_pos": Vector3(0, 0, 0),
		"local_yaw": 0.0,
		"get_player_pos": Callable(),
	})
	if not _assert_true(bool(step1["sprint"]), "should sprint at distance"):
		return false
	if not _assert_near(float(step1["world_move_z"]), 1.0, 0.01, "move_to should head +Z"):
		return false

	# Arrival stops and applies explicit yaw/pitch
	var step_arr := bc.step(0.05, {
		"local_pos": Vector3(0.02, 0, 1.96),
		"local_yaw": 0.0,
		"get_player_pos": Callable(),
	})
	if not _assert_true(bool(step_arr["arrived"]), "move_to arrival"):
		return false
	if not _assert_near(float(step_arr["target_body_yaw"]), 1.2, 0.001, "explicit arrival yaw"):
		return false
	if not _assert_near(float(step_arr["target_look_pitch"]), 0.25, 0.001, "explicit arrival pitch"):
		return false
	if not _assert_true(str(bc.get_state()["mode"]) == "idle", "move_to returns to idle after arrival"):
		return false

	# Follow + distance auto-teleport
	bc.set_command({"mode": "follow", "playerId": 7, "distance": 1.5, "teleportDistance": 6.0})
	var follow_tp := bc.step(0.05, {
		"local_pos": Vector3(0, 0, 0),
		"local_yaw": 0.0,
		"get_player_pos": func(pid: int) -> Variant:
			return Vector3(12.0, 0.0, 0.0) if pid == 7 else null,
	})
	if not _assert_true(follow_tp["teleport_to"] != null, "follow should trigger teleport past teleportDistance"):
		return false
	var tp: Dictionary = follow_tp["teleport_to"]
	if not _assert_true(float(tp["x"]) > 9.0, "teleport destination should be near followed player"):
		return false

	# Joystick TTL expiry
	bc.push_joystick({"moveX": 0.0, "moveZ": 1.0, "ttlMs": 120.0})
	var j1 := bc.step(0.05, {"local_pos": Vector3.ZERO, "local_yaw": 0.0})
	if not _assert_true(not bool(j1["arrived"]) and float(j1["world_move_z"]) > 0.9, "joystick active step"):
		return false
	var j2 := bc.step(0.10, {"local_pos": Vector3.ZERO, "local_yaw": 0.0})
	if not _assert_true(bool(j2["arrived"]) and str(bc.get_state()["mode"]) == "idle", "joystick TTL expiry stops"):
		return false

	return true


func _test_follow_smoothness_and_hysteresis() -> bool:
	var nav := GridObstacleNavWorld.new()
	var bc := BotController.new()
	bc.set_command({"mode": "follow", "playerId": 9, "distance": 1.6, "teleportDistance": 12.0})

	# 1. Steady 25Hz stepped target walking at 1.8 m/s while Bot runs at 60Hz for 4 seconds.
	# Previously this oscillated arrived=true/false and stalled on 0.45s stale waypoints.
	var bot_pos := Vector3(0.0, 0.0, 0.0)
	var bot_vel := Vector2.ZERO
	var target_state := {"pos": Vector3(0.0, 0.0, 2.2), "true_z": 2.2}
	var dt := 1.0 / 60.0
	var net_accum := 0.0
	var started_moving := false
	var mid_walk_dropouts := 0

	for i in range(240):
		target_state["true_z"] = float(target_state["true_z"]) + 1.8 * dt
		net_accum += dt
		if net_accum >= 0.04:
			net_accum -= 0.04
			target_state["pos"] = Vector3(0.0, 0.0, float(target_state["true_z"]))

		var out := bc.step(dt, {
			"local_pos": bot_pos,
			"local_yaw": 0.0,
			"walk_speed": 3.6,
			"nav_world": nav,
			"get_player_pos": func(pid: int) -> Variant:
				return target_state["pos"] if pid == 9 else null,
		})
		var desired_speed := (6.6 if bool(out["sprint"]) else 3.6) * float(out["speed_multiplier"])
		var desired_vel := Vector2(float(out["world_move_x"]) * desired_speed, float(out["world_move_z"]) * desired_speed)
		var smooth_rate := 11.0 if desired_speed < 0.05 else 9.0
		bot_vel = bot_vel.lerp(desired_vel, 1.0 - exp(-smooth_rate * dt))
		bot_pos.x += bot_vel.x * dt
		bot_pos.z += bot_vel.y * dt

		if i >= 20:
			if bot_vel.length() > 0.4:
				started_moving = true
			if started_moving and (bool(out["arrived"]) or bot_vel.length() < 0.35):
				mid_walk_dropouts += 1

	if not _assert_true(started_moving, "follow should accelerate and walk behind moving target"):
		return false
	if not _assert_true(mid_walk_dropouts == 0, "steady follow must not stutter/drop to idle (dropouts=%d)" % mid_walk_dropouts):
		return false

	# 2. Target stops -> Bot smoothly reaches arrived, then ignores small fidgets within resume hysteresis.
	var reached_stop := false
	for _i in range(200):
		var out := bc.step(dt, {
			"local_pos": bot_pos,
			"local_yaw": 0.0,
			"walk_speed": 3.6,
			"nav_world": nav,
			"get_player_pos": func(pid: int) -> Variant:
				return target_state["pos"] if pid == 9 else null,
		})
		var desired_speed := (6.6 if bool(out["sprint"]) else 3.6) * float(out["speed_multiplier"])
		var desired_vel := Vector2(float(out["world_move_x"]) * desired_speed, float(out["world_move_z"]) * desired_speed)
		bot_vel = bot_vel.lerp(desired_vel, 1.0 - exp(-11.0 * dt))
		bot_pos.x += bot_vel.x * dt
		bot_pos.z += bot_vel.y * dt
		if bool(out["arrived"]):
			reached_stop = true
			break

	if not _assert_true(reached_stop, "follow should arrive smoothly once target stops"):
		return false

	# Small +0.18m fidget stays calmly arrived (inside FOLLOW_RESUME_HYSTERESIS = 0.40m)
	var stop_pos: Vector3 = target_state["pos"]
	var small_fidget := Vector3(stop_pos.x, stop_pos.y, bot_pos.z + 1.6 + 0.18)
	var out_fidget := bc.step(dt, {
		"local_pos": bot_pos,
		"local_yaw": 0.0,
		"walk_speed": 3.6,
		"nav_world": nav,
		"get_player_pos": func(pid: int) -> Variant:
			return small_fidget if pid == 9 else null,
	})
	if not _assert_true(bool(out_fidget["arrived"]) and float(out_fidget["speed_multiplier"]) == 0.0, "small target shift inside hysteresis must stay arrived"):
		return false

	# Larger +0.55m shift past resume hysteresis resumes walking cleanly
	var resume_target := Vector3(stop_pos.x, stop_pos.y, bot_pos.z + 1.6 + 0.55)
	var out_resume := bc.step(dt, {
		"local_pos": bot_pos,
		"local_yaw": 0.0,
		"walk_speed": 3.6,
		"nav_world": nav,
		"get_player_pos": func(pid: int) -> Variant:
			return resume_target if pid == 9 else null,
	})
	if not _assert_true(not bool(out_resume["arrived"]) and float(out_resume["speed_multiplier"]) > 0.15, "target moving past resume hysteresis must resume walking"):
		return false

	# 3. Obstacle between bot and target still triggers detour steering
	nav.boxes.append(Rect2(-1.2, 1.0, 2.4, 0.6))
	var bc_obs := BotController.new()
	bc_obs.set_command({"mode": "follow", "playerId": 9, "distance": 1.4, "teleportDistance": 12.0})
	var out_obs := bc_obs.step(dt, {
		"local_pos": Vector3(0.0, 0.0, 0.0),
		"local_yaw": 0.0,
		"walk_speed": 3.6,
		"nav_world": nav,
		"get_player_pos": func(pid: int) -> Variant:
			return Vector3(0.0, 0.0, 3.2) if pid == 9 else null,
	})
	if not _assert_true(not bool(out_obs["arrived"]) and absf(float(out_obs["world_move_x"])) > 0.1, "follow around barrier must steer sideways via A* detour"):
		return false

	return true


func _test_expression_mixer_and_vmc() -> bool:
	var mixer := VrmAvatarController.BotExpressionMixer.new()
	mixer.set_expressions({"happy": 0.85}, 150.0, 50.0)
	var r1 := mixer.update(0.06)
	var vals1: Dictionary = r1["values"]
	if not _assert_true(vals1.has("happy") and float(vals1["happy"]) > 0.5, "expression mixer fades in"):
		return false
	# Wait past hold + fade-out
	var held_out := false
	for _i in range(25):
		var step_r := mixer.update(0.05)
		if (step_r["cleared"] as Array).has("happy"):
			held_out = true
			break
	if not _assert_true(held_out and mixer.get_active_snapshot().is_empty(), "expression mixer auto-clears after durationMs"):
		return false

	# Test VrmAvatarController upper_body vs full bone filter & VMC timeout cleanup
	var ctrl := VrmAvatarController.new(true)
	ctrl.ext_vmc_blend_mode = "upper_body"
	if not _assert_true(ctrl._should_override_ext_vmc_bone("head"), "upper_body should override head"):
		return false
	if not _assert_true(ctrl._should_override_ext_vmc_bone("rightHand"), "upper_body should override rightHand"):
		return false
	if not _assert_true(not ctrl._should_override_ext_vmc_bone("leftUpperLeg"), "upper_body must NOT override leftUpperLeg"):
		return false
	if not _assert_true(not ctrl._should_override_ext_vmc_bone("hips"), "upper_body must NOT override hips"):
		return false
	ctrl.set_ext_vmc_blend_mode("full")
	if not _assert_true(ctrl._should_override_ext_vmc_bone("leftUpperLeg") and ctrl._should_override_ext_vmc_bone("hips"), "full overrides all bones"):
		return false

	# Apply external VMC bundle with Joy expression and verify state update
	var bundle := OscVmcCodec.pack_vmc_bundle(
		[{"bone": "hips", "pos": Vector3(0.0, 0.1, 0.0), "rot": Quaternion.IDENTITY}],
		{"happy": 0.9}
	)
	ctrl.apply_external_vmc_packet(bundle)
	ctrl.update_local(0.15, {"move_speed": 0.0, "is_grounded": true, "posture": "stand"})
	if not _assert_true(ctrl._prev_ext_vmc_blends.has("happy"), "external VMC tracked active blend"):
		return false
	ctrl.free()
	return true


func _test_vision_capture_math() -> bool:
	var candidates := [
		{
			"playerId": 2,
			"name": "Alice",
			"pos": [0.0, 0.0, 3.0],
			"rot": [0.0, 1.0, 0.0, 0.0],
			"headHeight": 1.65,
			"speaking": true,
			"hasVrm": true,
		},
		{
			"playerId": 3,
			"name": "Bob",
			"pos": [-2.0, 0.0, 4.0],
			"rot": [0.0, 1.0, 0.0, 0.0],
			"headHeight": 1.70,
			"speaking": false,
			"hasVrm": false,
		},
	]

	var fp := VisionCapture.compute_vision_camera_pose("first_person", Vector3.ZERO, 0.0, 1.5, 0.0, candidates, 0)
	if not _assert_true(bool(fp["ok"]), "first_person pose ok"):
		return false
	if not _assert_near((fp["position"] as Vector3).z, 0.16, 0.001, "first_person eye forward offset"):
		return false
	if not _assert_true((fp["target"] as Vector3).z > (fp["position"] as Vector3).z, "first_person yaw=0 looks +Z"):
		return false

	var vis := VisionCapture.project_visible_players(
		fp["position"],
		fp["target"],
		62.0,
		16.0 / 9.0,
		0.06,
		200.0,
		Vector3.ZERO,
		0.0,
		candidates
	)
	if not _assert_true(vis.size() == 2, "both players in front should be visible"):
		return false
	if not _assert_true(int(vis[0]["playerId"]) == 2, "Alice is closer and sorted first"):
		return false
	if not _assert_true(float(vis[1]["bearingDeg"]) > 0.0, "Bob at -X with +Z forward has positive bearingDeg"):
		return false
	var bbox: Array = vis[0]["screenBbox"]
	if not _assert_true(float(bbox[0]) >= 0.0 and float(bbox[2]) <= 1.0 and float(bbox[0]) < float(bbox[2]), "screenBbox normalized"):
		return false

	var missing_look := VisionCapture.compute_vision_camera_pose("look_at", Vector3.ZERO, 0.0, 1.5, 0.0, candidates, 999)
	if not _assert_true(not bool(missing_look["ok"]), "look_at missing playerId must fail"):
		return false

	var ov := VisionCapture.compute_vision_camera_pose("overview", Vector3.ZERO, 0.0, 1.5, 0.0, candidates, 0)
	if not _assert_true(bool(ov["ok"]) and (ov["position"] as Vector3).y >= 6.5, "overview camera high above players"):
		return false

	return true
