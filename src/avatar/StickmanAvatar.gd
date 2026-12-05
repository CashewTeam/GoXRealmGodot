class_name StickmanAvatar
extends Node3D

const VrmLoader = preload("res://src/avatar/VrmLoader.gd")

var head_height: float = 1.95
var rest_eye_height: float = 1.52

var _is_local_player: bool = false
var _mesh_root: Node3D = null
var _head_mesh: MeshInstance3D = null
var _body_meshes: Array[MeshInstance3D] = []
var _left_arm: MeshInstance3D = null
var _right_arm: MeshInstance3D = null
var _left_leg: MeshInstance3D = null
var _right_leg: MeshInstance3D = null
var _walk_phase: float = 0.0


func _init(p_is_local: bool = false, accent_color: Color = Color(0.28, 0.56, 0.96, 1.0)) -> void:
	_is_local_player = p_is_local
	_build_meshes(accent_color)


func _build_meshes(accent_color: Color) -> void:
	_mesh_root = Node3D.new()
	_mesh_root.name = "StickmanRoot"
	add_child(_mesh_root)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = accent_color
	body_mat.roughness = 0.65

	var limb_mat := StandardMaterial3D.new()
	limb_mat.albedo_color = accent_color.darkened(0.25)
	limb_mat.roughness = 0.75

	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.95, 0.87, 0.8, 1.0)
	head_mat.roughness = 0.6

	# Head sphere
	_head_mesh = MeshInstance3D.new()
	var head_sphere := SphereMesh.new()
	head_sphere.radius = 0.14
	head_sphere.height = 0.28
	_head_mesh.mesh = head_sphere
	_head_mesh.material_override = head_mat
	_head_mesh.position = Vector3(0.0, 1.58, 0.0)
	_head_mesh.layers = VrmLoader.LAYER_THIRD_PERSON if _is_local_player else VrmLoader.LAYER_WORLD
	_mesh_root.add_child(_head_mesh)

	# Forward visor cue (+Z is forward)
	var visor := MeshInstance3D.new()
	var visor_box := BoxMesh.new()
	visor_box.size = Vector3(0.18, 0.055, 0.06)
	visor.mesh = visor_box
	var visor_mat := StandardMaterial3D.new()
	visor_mat.albedo_color = Color(0.08, 0.14, 0.24, 1.0)
	visor.material_override = visor_mat
	visor.position = Vector3(0.0, 0.02, 0.12)
	visor.layers = _head_mesh.layers
	_head_mesh.add_child(visor)

	# Torso
	var torso := MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.16
	torso_mesh.height = 0.64
	torso.mesh = torso_mesh
	torso.material_override = body_mat
	torso.position = Vector3(0.0, 1.12, 0.0)
	_mesh_root.add_child(torso)
	_body_meshes.append(torso)

	# Limbs
	var arm_mesh := CapsuleMesh.new()
	arm_mesh.radius = 0.055
	arm_mesh.height = 0.56

	_left_arm = MeshInstance3D.new()
	_left_arm.mesh = arm_mesh
	_left_arm.material_override = limb_mat
	_left_arm.position = Vector3(0.24, 1.12, 0.0)
	_mesh_root.add_child(_left_arm)
	_body_meshes.append(_left_arm)

	_right_arm = MeshInstance3D.new()
	_right_arm.mesh = arm_mesh
	_right_arm.material_override = limb_mat
	_right_arm.position = Vector3(-0.24, 1.12, 0.0)
	_mesh_root.add_child(_right_arm)
	_body_meshes.append(_right_arm)

	var leg_mesh := CapsuleMesh.new()
	leg_mesh.radius = 0.068
	leg_mesh.height = 0.72

	_left_leg = MeshInstance3D.new()
	_left_leg.mesh = leg_mesh
	_left_leg.material_override = limb_mat
	_left_leg.position = Vector3(0.1, 0.42, 0.0)
	_mesh_root.add_child(_left_leg)
	_body_meshes.append(_left_leg)

	_right_leg = MeshInstance3D.new()
	_right_leg.mesh = leg_mesh
	_right_leg.material_override = limb_mat
	_right_leg.position = Vector3(-0.1, 0.42, 0.0)
	_mesh_root.add_child(_right_leg)
	_body_meshes.append(_right_leg)


func set_local_player(is_local: bool, hide_body_in_first_person: bool = false) -> void:
	_is_local_player = is_local
	if _head_mesh != null:
		var head_layer := VrmLoader.LAYER_THIRD_PERSON if is_local else VrmLoader.LAYER_WORLD
		_head_mesh.layers = head_layer
		for child in _head_mesh.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).layers = head_layer
	var body_layer := VrmLoader.LAYER_THIRD_PERSON if (is_local and hide_body_in_first_person) else VrmLoader.LAYER_WORLD
	for m in _body_meshes:
		if is_instance_valid(m):
			m.layers = body_layer


func update_local(dt: float, locomotion: Dictionary) -> void:
	var speed: float = float(locomotion.get("move_speed", 0.0))
	var posture: String = str(locomotion.get("posture", "stand"))
	var target_scale_y := 1.0
	if posture == "crouch":
		target_scale_y = 0.68
	elif posture == "prone":
		target_scale_y = 0.35
	_mesh_root.scale.y = lerpf(_mesh_root.scale.y, target_scale_y, 1.0 - exp(-12.0 * dt))

	if speed > 0.08:
		_walk_phase += dt * (9.5 if bool(locomotion.get("is_sprinting", false)) else 6.8)
		var swing := sin(_walk_phase) * 0.45
		_left_arm.rotation.x = swing
		_right_arm.rotation.x = -swing
		_left_leg.rotation.x = -swing
		_right_leg.rotation.x = swing
	else:
		var blend := 1.0 - exp(-10.0 * dt)
		_left_arm.rotation.x = lerpf(_left_arm.rotation.x, 0.0, blend)
		_right_arm.rotation.x = lerpf(_right_arm.rotation.x, 0.0, blend)
		_left_leg.rotation.x = lerpf(_left_leg.rotation.x, 0.0, blend)
		_right_leg.rotation.x = lerpf(_right_leg.rotation.x, 0.0, blend)
