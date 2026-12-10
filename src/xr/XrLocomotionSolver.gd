class_name XrLocomotionSolver
extends RefCounted

enum Mode {
	CONTINUOUS = 0,
	TELEPORT = 1,
}

const SNAP_TURN_RAD: float = PI / 4.0
const SNAP_TURN_90_RAD: float = PI / 2.0
const CONTINUOUS_CONTROLLER_SPEED_MPS: float = 2.2
const CONTINUOUS_HAND_SPEED_MPS: float = 1.8

const STICK_MOVE_DEADZONE: float = 0.18
const STICK_TELEPORT_ENGAGE: float = 0.55
const STICK_TELEPORT_RELEASE: float = 0.25
const TURN_STICK_ENGAGE: float = 0.65
const TURN_STICK_RELEASE: float = 0.25

const PINCH_ENGAGE_DIST_M: float = 0.018
const PINCH_RELEASE_DIST_M: float = 0.030
const INDEX_MIN_CLEARANCE_M: float = 0.026
const INDEX_STRICT_MARGIN_M: float = 0.005
const PINCH_CONFIRM_SEC: float = 0.060

const RIGHT_TURN_PINCH_ENGAGE_DIST_M: float = 0.025
const RIGHT_TURN_PINCH_RELEASE_DIST_M: float = 0.036
const RIGHT_TURN_INDEX_MIN_CLEARANCE_M: float = 0.022
const RIGHT_TURN_INDEX_MARGIN_M: float = 0.003
const RIGHT_TURN_PINCH_CONFIRM_SEC: float = 0.035
const RIGHT_TURN_TRACKING_LOSS_GRACE_SEC: float = 0.080
const RIGHT_TURN_RELEASE_LATERAL_M: float = 0.045
const RIGHT_TURN_RELEASE_90_LATERAL_M: float = 0.14
const RIGHT_TURN_MIN_LATERAL_TO_FORWARD_RATIO: float = 0.6

const LEFT_MOVE_DEADZONE_M: float = 0.03
const LEFT_MOVE_FULL_SPEED_M: float = 0.16

const TELEPORT_SPEED_MPS: float = 7.2
const TELEPORT_GRAVITY_MPS2: float = 9.8
const TELEPORT_STEP_DT: float = 0.055
const TELEPORT_MAX_STEPS: int = 28
const TELEPORT_MAX_HORIZONTAL_DIST: float = 8.0


class _PinchTracker:
	extends RefCounted

	var engage_dist_m: float
	var release_dist_m: float
	var index_min_clearance_m: float
	var index_strict_margin_m: float
	var confirm_sec: float
	var tracking_loss_grace_sec: float

	var pinched: bool = false
	var _hold_sec: float = 0.0
	var _lost_sec: float = 0.0

	func _init(
		p_engage: float,
		p_release: float,
		p_index_clearance: float,
		p_index_margin: float,
		p_confirm: float,
		p_loss_grace: float = 0.0
	) -> void:
		engage_dist_m = p_engage
		release_dist_m = p_release
		index_min_clearance_m = p_index_clearance
		index_strict_margin_m = p_index_margin
		confirm_sec = p_confirm
		tracking_loss_grace_sec = p_loss_grace

	func is_confirming() -> bool:
		return (not pinched) and _hold_sec > 0.0

	func reset() -> void:
		pinched = false
		_hold_sec = 0.0
		_lost_sec = 0.0

	func update(hand: Dictionary, dt_sec: float) -> bool:
		if not bool(hand.get("tracked", false)):
			if pinched and tracking_loss_grace_sec > 0.0:
				_lost_sec += dt_sec
				if _lost_sec < tracking_loss_grace_sec:
					return true
			reset()
			return false

		_lost_sec = 0.0
		var thumb_tip: Vector3 = hand["thumb_tip"]
		var middle_tip: Vector3 = hand["middle_tip"]
		var middle_dist := (thumb_tip - middle_tip).length()

		if pinched:
			if middle_dist < release_dist_m:
				return true
			pinched = false
			_hold_sec = 0.0
			return false

		if middle_dist > engage_dist_m:
			_hold_sec = 0.0
			return false

		var index_tip_var: Variant = hand.get("index_tip", null)
		if index_tip_var is Vector3:
			var index_dist := (thumb_tip - (index_tip_var as Vector3)).length()
			if index_dist < index_min_clearance_m or (middle_dist + index_strict_margin_m) > index_dist:
				_hold_sec = 0.0
				return false

		_hold_sec += dt_sec
		if _hold_sec + 1e-5 >= confirm_sec:
			pinched = true
		return pinched


var _last_mode: int = -1
var _controller_teleport_aiming: bool = false
var _last_controller_teleport_preview: Dictionary = _empty_teleport_preview()

var _right_stick_turn_armed: bool = true
var _prev_right_by_pressed: bool = false
var _prev_right_ax_pressed: bool = false

var _left_pinch_tracker := _PinchTracker.new(
	PINCH_ENGAGE_DIST_M,
	PINCH_RELEASE_DIST_M,
	INDEX_MIN_CLEARANCE_M,
	INDEX_STRICT_MARGIN_M,
	PINCH_CONFIRM_SEC,
	0.0
)
var _right_pinch_tracker := _PinchTracker.new(
	RIGHT_TURN_PINCH_ENGAGE_DIST_M,
	RIGHT_TURN_PINCH_RELEASE_DIST_M,
	RIGHT_TURN_INDEX_MIN_CLEARANCE_M,
	RIGHT_TURN_INDEX_MARGIN_M,
	RIGHT_TURN_PINCH_CONFIRM_SEC,
	RIGHT_TURN_TRACKING_LOSS_GRACE_SEC
)

var _left_hand_pinched: bool = false
var _left_hand_anchor_active: bool = false
var _left_hand_anchor_rel_xz: Vector3 = Vector3.ZERO
var _left_hand_anchor_rel_y: float = 0.0
var _left_hand_teleport_aiming: bool = false
var _last_left_hand_teleport_preview: Dictionary = _empty_teleport_preview()

var _right_hand_pinched: bool = false
var _right_hand_turn_armed: bool = false
var _right_hand_anchor_pending: bool = false
var _right_hand_anchor_rel_xz: Vector3 = Vector3.ZERO
var _right_hand_anchor_rel_y: float = 0.0
var _right_hand_anchor_right_xz: Vector3 = Vector3(1.0, 0.0, 0.0)
var _right_hand_anchor_fwd_xz: Vector3 = Vector3(0.0, 0.0, -1.0)
var _right_hand_last_rel_xz: Vector3 = Vector3.ZERO
var _right_hand_last_rel_y: float = 0.0


func reset() -> void:
	_last_mode = -1
	_controller_teleport_aiming = false
	_last_controller_teleport_preview = _empty_teleport_preview()
	_right_stick_turn_armed = true
	_prev_right_by_pressed = false
	_prev_right_ax_pressed = false
	_left_pinch_tracker.reset()
	_right_pinch_tracker.reset()
	_left_hand_pinched = false
	_left_hand_anchor_active = false
	_left_hand_anchor_rel_xz = Vector3.ZERO
	_left_hand_anchor_rel_y = 0.0
	_left_hand_teleport_aiming = false
	_last_left_hand_teleport_preview = _empty_teleport_preview()
	_right_hand_pinched = false
	_right_hand_turn_armed = false
	_right_hand_anchor_pending = false
	_right_hand_anchor_rel_xz = Vector3.ZERO
	_right_hand_anchor_rel_y = 0.0
	_right_hand_anchor_right_xz = Vector3(1.0, 0.0, 0.0)
	_right_hand_anchor_fwd_xz = Vector3(0.0, 0.0, -1.0)
	_right_hand_last_rel_xz = Vector3.ZERO
	_right_hand_last_rel_y = 0.0


static func hmd_horizontal_forward_xz(hmd_rot: Quaternion) -> Vector3:
	var raw := hmd_rot.normalized() * Vector3(0.0, 0.0, -1.0)
	var flat := Vector3(raw.x, 0.0, raw.z)
	var len_sq := flat.length_squared()
	if len_sq > 1e-10:
		return flat / sqrt(len_sq)
	return Vector3(0.0, 0.0, -1.0)


static func hmd_horizontal_right_xz(hmd_rot: Quaternion) -> Vector3:
	var fwd := hmd_horizontal_forward_xz(hmd_rot)
	return Vector3(-fwd.z, 0.0, fwd.x).normalized()


static func solve_teleport_arc(
	origin: Vector3,
	dir: Vector3,
	floor_y: float,
	raycast_surface_cb: Callable = Callable(),
	speed_mps: float = TELEPORT_SPEED_MPS,
	gravity_mps2: float = TELEPORT_GRAVITY_MPS2,
	step_dt: float = TELEPORT_STEP_DT,
	max_steps: int = TELEPORT_MAX_STEPS,
	max_horiz_dist: float = TELEPORT_MAX_HORIZONTAL_DIST
) -> Dictionary:
	var points: Array[Vector3] = []
	if dir.length_squared() <= 1e-10:
		return {
			"active": true,
			"valid": false,
			"points": points,
			"target_pos": Vector3.ZERO,
		}

	var d_norm := dir.normalized()
	var pos := origin
	var vel := d_norm * speed_mps
	points.append(pos)

	var has_cb := raycast_surface_cb.is_valid()
	for _step in range(max_steps):
		var next_vel := Vector3(vel.x, vel.y - gravity_mps2 * step_dt, vel.z)
		var next_pos := pos + (vel + next_vel) * (0.5 * step_dt)
		var seg := next_pos - pos
		var seg_len := seg.length()

		if has_cb and seg_len > 1e-5:
			var hit_var: Variant = raycast_surface_cb.call(pos, seg / seg_len, seg_len)
			if hit_var is Vector3:
				var hit_pos: Vector3 = hit_var
				points.append(hit_pos)
				var horiz := Vector2(hit_pos.x - origin.x, hit_pos.z - origin.z).length()
				return {
					"active": true,
					"valid": horiz <= max_horiz_dist,
					"points": points,
					"target_pos": hit_pos,
				}

		if pos.y >= floor_y and next_pos.y <= floor_y and (pos.y - next_pos.y) > 1e-5:
			var t := clampf((pos.y - floor_y) / (pos.y - next_pos.y), 0.0, 1.0)
			var hit_fb := Vector3(pos.x + seg.x * t, floor_y, pos.z + seg.z * t)
			points.append(hit_fb)
			var horiz_fb := Vector2(hit_fb.x - origin.x, hit_fb.z - origin.z).length()
			return {
				"active": true,
				"valid": horiz_fb <= max_horiz_dist,
				"points": points,
				"target_pos": hit_fb,
			}

		points.append(next_pos)
		pos = next_pos
		vel = next_vel

	var end_horiz := Vector2(pos.x - origin.x, pos.z - origin.z).length()
	return {
		"active": true,
		"valid": false,
		"points": points,
		"target_pos": pos if end_horiz > 0.0 else origin,
	}


func step(input: Dictionary, raycast_surface_cb: Callable = Callable()) -> Dictionary:
	var mode := int(input.get("mode", Mode.CONTINUOUS))
	if _last_mode != mode:
		_last_mode = mode
		_controller_teleport_aiming = false
		_last_controller_teleport_preview = _empty_teleport_preview()
		_left_hand_anchor_active = false
		_left_hand_anchor_rel_xz = Vector3.ZERO
		_left_hand_anchor_rel_y = 0.0
		_left_hand_teleport_aiming = false
		_last_left_hand_teleport_preview = _empty_teleport_preview()

	if not bool(input.get("enabled", false)):
		reset()
		return _empty_step_result()

	var dt := clampf(float(input.get("dt", 0.0)), 0.0, 0.1)
	var hmd_pos: Vector3 = input.get("hmd_pos", Vector3.ZERO)
	var hmd_rot: Quaternion = input.get("hmd_rot", Quaternion.IDENTITY)
	var floor_y := float(input.get("floor_y", 0.0))

	var left_ctrl: Dictionary = input.get("left_controller", {})
	var right_ctrl: Dictionary = input.get("right_controller", {})
	var left_hand := _extract_hand_data(input.get("left_hand", {}))
	var right_hand := _extract_hand_data(input.get("right_hand", {}))

	var hmd_fwd_xz := hmd_horizontal_forward_xz(hmd_rot)
	var hmd_right_xz := hmd_horizontal_right_xz(hmd_rot)

	var move_delta_xz := Vector3.ZERO
	var teleport_target: Variant = null
	var snap_turn_rad := 0.0
	var snapped_turn_deg := 0
	var teleport_executed := false
	var preview := _empty_teleport_preview()
	var left_hand_feedback := _empty_hand_feedback()
	var right_hand_feedback := _empty_hand_feedback()

	# 1. Update thumb+middle pinch debounce & hysteresis trackers
	_left_hand_pinched = _left_pinch_tracker.update(left_hand, dt)
	if not _left_hand_pinched:
		_left_hand_anchor_active = false
	var prev_right_pinched := _right_hand_pinched
	_right_hand_pinched = _right_pinch_tracker.update(right_hand, dt)

	# 2. Controller right stick 45-deg snap turn (Schmitt trigger)
	var right_ctrl_tracked := bool(right_ctrl.get("tracked", true))
	var rx := float((right_ctrl.get("stick", Vector2.ZERO) as Vector2).x) if right_ctrl_tracked else 0.0
	if absf(rx) < TURN_STICK_RELEASE:
		_right_stick_turn_armed = true
	elif _right_stick_turn_armed and rx >= TURN_STICK_ENGAGE:
		snap_turn_rad = -SNAP_TURN_RAD
		snapped_turn_deg = 45
		_right_stick_turn_armed = false
	elif _right_stick_turn_armed and rx <= -TURN_STICK_ENGAGE:
		snap_turn_rad = +SNAP_TURN_RAD
		snapped_turn_deg = -45
		_right_stick_turn_armed = false

	# 2b. Right controller B=Jump / A=Crouch toggle (suppressed while aiming teleport)
	var jump_requested := false
	var crouch_toggle_requested := false
	if right_ctrl_tracked:
		var right_by := bool(right_ctrl.get("by_pressed", false))
		var right_ax := bool(right_ctrl.get("ax_pressed", false))
		if not _controller_teleport_aiming:
			jump_requested = right_by and not _prev_right_by_pressed
			crouch_toggle_requested = right_ax and not _prev_right_ax_pressed
		_prev_right_by_pressed = right_by
		_prev_right_ax_pressed = right_ax
	else:
		_prev_right_by_pressed = false
		_prev_right_ax_pressed = false

	# 3. Right hand thumb+middle pinch 45/90-deg snap turn on release
	if snapped_turn_deg != 0:
		_right_hand_turn_armed = false

	if not _right_hand_pinched:
		if prev_right_pinched:
			if _right_hand_turn_armed and snapped_turn_deg == 0 and bool(right_hand.get("tracked", false)):
				var release_pos: Vector3 = (right_hand["thumb_tip"] + right_hand["middle_tip"]) * 0.5
				var release_rel_xz := Vector3(release_pos.x - hmd_pos.x, 0.0, release_pos.z - hmd_pos.z)
				var turn_deg := _resolve_right_hand_turn_deg(release_rel_xz - _right_hand_anchor_rel_xz)
				if turn_deg != 0:
					var turn_rad := SNAP_TURN_90_RAD if absi(turn_deg) >= 90 else SNAP_TURN_RAD
					snap_turn_rad = +turn_rad if turn_deg < 0 else -turn_rad
					snapped_turn_deg = turn_deg
			_right_hand_turn_armed = false
			_right_hand_anchor_pending = false
		elif _right_pinch_tracker.is_confirming() and bool(right_hand.get("tracked", false)):
			if not _right_hand_anchor_pending:
				var pinch_pos: Vector3 = (right_hand["thumb_tip"] + right_hand["middle_tip"]) * 0.5
				_right_hand_anchor_rel_xz = Vector3(pinch_pos.x - hmd_pos.x, 0.0, pinch_pos.z - hmd_pos.z)
				_right_hand_anchor_rel_y = pinch_pos.y - hmd_pos.y
				_right_hand_last_rel_xz = _right_hand_anchor_rel_xz
				_right_hand_last_rel_y = _right_hand_anchor_rel_y
				_right_hand_anchor_right_xz = hmd_right_xz
				_right_hand_anchor_fwd_xz = hmd_fwd_xz
				_right_hand_anchor_pending = true
		else:
			_right_hand_turn_armed = false
			_right_hand_anchor_pending = false
	else:
		if not prev_right_pinched:
			if (not _right_hand_anchor_pending) and bool(right_hand.get("tracked", false)):
				var pinch_pos: Vector3 = (right_hand["thumb_tip"] + right_hand["middle_tip"]) * 0.5
				_right_hand_anchor_rel_xz = Vector3(pinch_pos.x - hmd_pos.x, 0.0, pinch_pos.z - hmd_pos.z)
				_right_hand_anchor_rel_y = pinch_pos.y - hmd_pos.y
				_right_hand_last_rel_xz = _right_hand_anchor_rel_xz
				_right_hand_last_rel_y = _right_hand_anchor_rel_y
				_right_hand_anchor_right_xz = hmd_right_xz
				_right_hand_anchor_fwd_xz = hmd_fwd_xz
			_right_hand_anchor_pending = false
			_right_hand_turn_armed = (snapped_turn_deg == 0)

		if _right_hand_turn_armed:
			if bool(right_hand.get("tracked", false)):
				var pinch_pos: Vector3 = (right_hand["thumb_tip"] + right_hand["middle_tip"]) * 0.5
				_right_hand_last_rel_xz = Vector3(pinch_pos.x - hmd_pos.x, 0.0, pinch_pos.z - hmd_pos.z)
				_right_hand_last_rel_y = pinch_pos.y - hmd_pos.y
			var start_stage := Vector3(
				hmd_pos.x + _right_hand_anchor_rel_xz.x,
				hmd_pos.y + _right_hand_anchor_rel_y,
				hmd_pos.z + _right_hand_anchor_rel_xz.z
			)
			var current_stage := Vector3(
				hmd_pos.x + _right_hand_last_rel_xz.x,
				hmd_pos.y + _right_hand_last_rel_y,
				hmd_pos.z + _right_hand_last_rel_xz.z
			)
			var preview_turn_deg := _resolve_right_hand_turn_deg(_right_hand_last_rel_xz - _right_hand_anchor_rel_xz)
			right_hand_feedback = {
				"active": true,
				"start_pos": start_stage,
				"current_pos": current_stage,
				"engaged": preview_turn_deg != 0,
				"preview_turn_deg": preview_turn_deg,
			}

	# 4. Translation / Teleport (left controller stick takes priority over left hand)
	var left_ctrl_tracked := bool(left_ctrl.get("tracked", true))
	var stick: Vector2 = left_ctrl.get("stick", Vector2.ZERO) if left_ctrl_tracked else Vector2.ZERO
	var stick_mag := stick.length()
	var cancel_pressed := (
		(left_ctrl_tracked and (bool(left_ctrl.get("ax_pressed", false)) or bool(left_ctrl.get("by_pressed", false))))
		or (right_ctrl_tracked and (bool(right_ctrl.get("ax_pressed", false)) or bool(right_ctrl.get("by_pressed", false))))
	)

	match mode:
		Mode.CONTINUOUS:
			if stick_mag >= STICK_MOVE_DEADZONE:
				_left_hand_anchor_active = false
				var scale := clampf((stick_mag - STICK_MOVE_DEADZONE) / (1.0 - STICK_MOVE_DEADZONE), 0.0, 1.0)
				var move_dir := (hmd_right_xz * (stick.x / stick_mag) + hmd_fwd_xz * (stick.y / stick_mag)).normalized()
				move_delta_xz = move_dir * (CONTINUOUS_CONTROLLER_SPEED_MPS * scale * dt)
			elif _left_hand_pinched:
				var pinch_pos: Vector3 = (left_hand["thumb_tip"] + left_hand["middle_tip"]) * 0.5
				var current_rel_xz := Vector3(pinch_pos.x - hmd_pos.x, 0.0, pinch_pos.z - hmd_pos.z)
				if not _left_hand_anchor_active:
					_left_hand_anchor_active = true
					_left_hand_anchor_rel_xz = current_rel_xz
					_left_hand_anchor_rel_y = pinch_pos.y - hmd_pos.y
					left_hand_feedback = {
						"active": true,
						"start_pos": pinch_pos,
						"current_pos": pinch_pos,
						"engaged": false,
						"preview_turn_deg": 0,
					}
				else:
					var disp_xz := current_rel_xz - _left_hand_anchor_rel_xz
					var disp_len := disp_xz.length()
					var start_stage := Vector3(
						hmd_pos.x + _left_hand_anchor_rel_xz.x,
						hmd_pos.y + _left_hand_anchor_rel_y,
						hmd_pos.z + _left_hand_anchor_rel_xz.z
					)
					var engaged := disp_len >= LEFT_MOVE_DEADZONE_M
					left_hand_feedback = {
						"active": true,
						"start_pos": start_stage,
						"current_pos": pinch_pos,
						"engaged": engaged,
						"preview_turn_deg": 0,
					}
					if engaged:
						var speed_scale := clampf(
							(disp_len - LEFT_MOVE_DEADZONE_M) / (LEFT_MOVE_FULL_SPEED_M - LEFT_MOVE_DEADZONE_M),
							0.0,
							1.0
						)
						var move_dir_xz := disp_xz / disp_len
						move_delta_xz = move_dir_xz * (CONTINUOUS_HAND_SPEED_MPS * speed_scale * dt)

		Mode.TELEPORT:
			if cancel_pressed and _controller_teleport_aiming:
				_controller_teleport_aiming = false
				_last_controller_teleport_preview = _empty_teleport_preview()
			elif stick_mag >= STICK_TELEPORT_ENGAGE or (_controller_teleport_aiming and stick_mag >= STICK_TELEPORT_RELEASE):
				_controller_teleport_aiming = true
				_left_hand_teleport_aiming = false
				var ray_origin := Vector3(hmd_pos.x, hmd_pos.y - 0.25, hmd_pos.z)
				var ray_dir := Vector3(hmd_fwd_xz.x, -0.35, hmd_fwd_xz.z).normalized()
				if left_ctrl_tracked and left_ctrl.has("aim_pos") and left_ctrl["aim_pos"] is Vector3:
					ray_origin = left_ctrl["aim_pos"]
				if left_ctrl_tracked and left_ctrl.has("aim_rot") and left_ctrl["aim_rot"] is Quaternion:
					var aim_fwd := (left_ctrl["aim_rot"] as Quaternion).normalized() * Vector3(0.0, 0.0, -1.0)
					if aim_fwd.length_squared() > 1e-10:
						ray_dir = aim_fwd.normalized()
				preview = solve_teleport_arc(ray_origin, ray_dir, floor_y, raycast_surface_cb)
				_last_controller_teleport_preview = preview
			elif _controller_teleport_aiming:
				_controller_teleport_aiming = false
				if bool(_last_controller_teleport_preview.get("valid", false)):
					teleport_target = _last_controller_teleport_preview["target_pos"]
					teleport_executed = true
				_last_controller_teleport_preview = _empty_teleport_preview()

			if not _controller_teleport_aiming and not teleport_executed:
				if _left_hand_pinched:
					_left_hand_teleport_aiming = true
					var pinch_mid: Vector3 = (left_hand["thumb_tip"] + left_hand["middle_tip"]) * 0.5
					var hand_origin := pinch_mid
					var aim_origin_var: Variant = left_hand.get("aim_origin", null)
					var aim_fwd_var: Variant = left_hand.get("aim_forward", null)
					if aim_origin_var is Vector3:
						var ao: Vector3 = aim_origin_var
						if ao != Vector3.ZERO or (aim_fwd_var is Vector3 and (aim_fwd_var as Vector3).length_squared() > 1e-10):
							hand_origin = ao
					var hand_dir := _resolve_left_hand_aim_dir(left_hand, hmd_fwd_xz)
					preview = solve_teleport_arc(hand_origin, hand_dir, floor_y, raycast_surface_cb)
					_last_left_hand_teleport_preview = preview
				elif _left_hand_teleport_aiming:
					_left_hand_teleport_aiming = false
					if bool(_last_left_hand_teleport_preview.get("valid", false)):
						teleport_target = _last_left_hand_teleport_preview["target_pos"]
						teleport_executed = true
					_last_left_hand_teleport_preview = _empty_teleport_preview()

	return {
		"move_delta_xz": move_delta_xz,
		"teleport_target": teleport_target,
		"snap_turn_rad": snap_turn_rad,
		"snapped_turn_deg": snapped_turn_deg,
		"teleport_executed": teleport_executed,
		"teleport_preview": preview,
		"left_hand_feedback": left_hand_feedback,
		"right_hand_feedback": right_hand_feedback,
		"jump_requested": jump_requested,
		"crouch_toggle_requested": crouch_toggle_requested,
	}


func _resolve_right_hand_turn_deg(disp_xz: Vector3) -> int:
	var lateral := disp_xz.dot(_right_hand_anchor_right_xz)
	var forward := disp_xz.dot(_right_hand_anchor_fwd_xz)
	var abs_lateral := absf(lateral)
	if abs_lateral < RIGHT_TURN_RELEASE_LATERAL_M or abs_lateral < absf(forward) * RIGHT_TURN_MIN_LATERAL_TO_FORWARD_RATIO:
		return 0
	var mag_deg := 90 if abs_lateral >= RIGHT_TURN_RELEASE_90_LATERAL_M else 45
	return -mag_deg if lateral < 0.0 else mag_deg


static func _resolve_left_hand_aim_dir(hand: Dictionary, fallback_fwd_xz: Vector3) -> Vector3:
	var aim_fwd_var: Variant = hand.get("aim_forward", null)
	if aim_fwd_var is Vector3:
		var af: Vector3 = aim_fwd_var
		if af.length_squared() > 1e-10:
			return af.normalized()
	var wrist_var: Variant = hand.get("wrist", null)
	var meta_var: Variant = hand.get("middle_metacarpal", null)
	if wrist_var is Vector3 and meta_var is Vector3:
		var delta := (meta_var as Vector3) - (wrist_var as Vector3)
		if delta.length_squared() > 1e-8:
			return delta.normalized()
	return Vector3(fallback_fwd_xz.x, -0.35, fallback_fwd_xz.z).normalized()


static func _extract_hand_data(hand_dict: Dictionary) -> Dictionary:
	if not bool(hand_dict.get("tracked", false)):
		return {"tracked": false}
	var joints_var: Variant = hand_dict.get("joints_world", {})
	if not (joints_var is Dictionary):
		return {"tracked": false}
	var joints: Dictionary = joints_var
	var thumb_tip: Variant = _get_joint_pos(joints, XRHandTracker.HAND_JOINT_THUMB_TIP)
	var middle_tip: Variant = _get_joint_pos(joints, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP)
	if not (thumb_tip is Vector3) or not (middle_tip is Vector3):
		return {"tracked": false}
	return {
		"tracked": true,
		"thumb_tip": thumb_tip,
		"middle_tip": middle_tip,
		"index_tip": _get_joint_pos(joints, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP),
		"wrist": _get_joint_pos(joints, XRHandTracker.HAND_JOINT_WRIST),
		"middle_metacarpal": _get_joint_pos(joints, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL),
		"aim_origin": hand_dict.get("aim_origin", null),
		"aim_forward": hand_dict.get("aim_forward", null),
	}


static func _get_joint_pos(joints: Dictionary, joint_id: int) -> Variant:
	if not joints.has(joint_id):
		return null
	var val: Variant = joints[joint_id]
	if val is Transform3D:
		return (val as Transform3D).origin
	if val is Vector3:
		return val
	return null


static func _empty_teleport_preview() -> Dictionary:
	var pts: Array[Vector3] = []
	return {
		"active": false,
		"valid": false,
		"points": pts,
		"target_pos": Vector3.ZERO,
	}


static func _empty_hand_feedback() -> Dictionary:
	return {
		"active": false,
		"start_pos": Vector3.ZERO,
		"current_pos": Vector3.ZERO,
		"engaged": false,
		"preview_turn_deg": 0,
	}


static func _empty_step_result() -> Dictionary:
	return {
		"move_delta_xz": Vector3.ZERO,
		"teleport_target": null,
		"snap_turn_rad": 0.0,
		"snapped_turn_deg": 0,
		"teleport_executed": false,
		"teleport_preview": _empty_teleport_preview(),
		"left_hand_feedback": _empty_hand_feedback(),
		"right_hand_feedback": _empty_hand_feedback(),
		"jump_requested": false,
		"crouch_toggle_requested": false,
	}
