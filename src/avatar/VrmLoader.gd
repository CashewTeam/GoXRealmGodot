class_name VrmLoader
extends RefCounted

const GltfTextureMipmaps = preload("res://src/rendering/GltfTextureMipmaps.gd")
const VrmExtensionScript = preload("res://addons/vrm/vrm_extension.gd")
const VrmConstantsScript = preload("res://addons/vrm/vrm_constants.gd")
const VrmcVrmScript = preload("res://addons/vrm/1.0/VRMC_vrm.gd")
const VrmcNodeConstraintScript = preload("res://addons/vrm/1.0/VRMC_node_constraint.gd")
const VrmcSpringBoneScript = preload("res://addons/vrm/1.0/VRMC_springBone.gd")
const VrmcHdrEmissiveScript = preload("res://addons/vrm/1.0/VRMC_materials_hdr_emissiveMultiplier.gd")
const VrmcMtoonScript = preload("res://addons/vrm/1.0/VRMC_materials_mtoon.gd")
const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")

const IMPORT_USE_NAMED_SKIN_BINDS: int = 16
const LAYER_WORLD: int = 1
const LAYER_FIRST_PERSON: int = 2
const LAYER_THIRD_PERSON: int = 4

const EXPRESSION_MORPH_ALIASES: Dictionary = {
	"aa": ["aa", "a", "あ", "moutha", "mtha", "vrcvaa", "jawopen", "lipa"],
	"ih": ["ih", "i", "い", "mouthi", "mthi", "vrcvih", "lipi"],
	"ou": ["ou", "u", "う", "mouthu", "mthu", "vrcvou", "lipu"],
	"ee": ["ee", "e", "え", "mouthe", "mthe", "vrcvee", "lipe"],
	"oh": ["oh", "o", "お", "moutho", "mtho", "vrcvoh", "lipo"],
	"blink": ["blink", "eyeclose", "close", "まばたき"],
	"blinkLeft": ["blinkleft", "blinkl", "eyeblinkleft", "winkl"],
	"blinkRight": ["blinkright", "blinkr", "eyeblinkright", "winkr"],
	"happy": ["happy", "joy", "smile", "笑い", "facehappy"],
	"angry": ["angry", "anger", "eyebrowangry", "怒り", "faceangry"],
	"sad": ["sad", "sorrow", "eyebrowsad", "悲しみ", "facesad"],
	"relaxed": ["relaxed", "fun", "nagomi", "smile2", "楽し", "facerelax"],
	"surprised": ["surprised", "surprise", "shocked", "驚き", "facesurprise"],
}


class LoadedVrmAvatar:
	extends RefCounted
	var root: Node3D
	var skeleton: Skeleton3D
	var anim_player: AnimationPlayer
	var secondary_node: Node
	var is_vrm0: bool = false
	var spec_version: String = ""
	var faces_plus_z: bool = true
	var rest_eye_height: float = 1.52
	var head_height: float = 1.95
	var bone_indices: Dictionary = {} # vrm_camel -> int
	var rest_global_rots: Array[Quaternion] = []
	var rest_local_rots: Array[Quaternion] = []
	var expressions: Dictionary = {} # expr_name -> Array[Dictionary]
	var current_weights: Dictionary = {} # expr_name -> float
	var mesh_instances: Array[MeshInstance3D] = []

	func set_expression(expr_name: String, weight: float) -> void:
		var binds: Array = expressions.get(expr_name, [])
		var clamped := clampf(weight, 0.0, 1.0)
		current_weights[expr_name] = clamped
		for b in binds:
			var mesh: MeshInstance3D = b.get("mesh", null)
			if mesh == null or not is_instance_valid(mesh):
				continue
			var prop_path: String = b.get("prop_path", "")
			if not prop_path.is_empty():
				var target_w := float(b.get("weight", 1.0)) * clamped
				mesh.set(prop_path, target_w)

	func clear_all_expressions() -> void:
		for expr_name in expressions.keys():
			set_expression(expr_name, 0.0)
		current_weights.clear()

	func reset_spring_bones() -> void:
		if secondary_node != null and is_instance_valid(secondary_node) and secondary_node.has_method("_ready"):
			secondary_node.call("_ready")


static func _make_vrm_extensions() -> Array[GLTFDocumentExtension]:
	return [
		VrmExtensionScript.new(),
		VrmcHdrEmissiveScript.new(),
		VrmcMtoonScript.new(),
		VrmcVrmScript.new(),
		VrmcNodeConstraintScript.new(),
		VrmcSpringBoneScript.new(),
	]


static func load_vrm_from_bytes(
	bytes: PackedByteArray,
	source_name: String = "avatar.vrm",
	is_local_player: bool = false,
	progress: Callable = Callable()
) -> Dictionary:
	if bytes.is_empty():
		return {"ok": false, "error": "empty VRM byte array"}

	if progress.is_valid():
		progress.call("解析模型与贴图", 12)
	var gltf := GLTFDocument.new()
	var exts := _make_vrm_extensions()
	# register_gltf_document_extension(..., true) prepends to index 0, so register in reverse order
	# to ensure VRM extensions execute in exts[0..5] order before ConvertImporterMesh.
	for i in range(exts.size() - 1, -1, -1):
		GLTFDocument.register_gltf_document_extension(exts[i], true)

	var state := GLTFState.new()
	if is_local_player:
		state.set_additional_data(&"vrm/head_hiding_method", VrmConstantsScript.HeadHidingSetting.BothLayersWithShadow)
		state.set_additional_data(&"vrm/first_person_layers", LAYER_FIRST_PERSON)
		state.set_additional_data(&"vrm/third_person_layers", LAYER_THIRD_PERSON)
	else:
		state.set_additional_data(&"vrm/head_hiding_method", VrmConstantsScript.HeadHidingSetting.IgnoreHeadHiding)
	var mipmaps := GltfTextureMipmaps.new()
	mipmaps.register_for(state)
	var err := gltf.append_from_buffer(bytes, "", state, IMPORT_USE_NAMED_SKIN_BINDS)
	GLTFDocument.unregister_gltf_document_extension(mipmaps)
	var root: Node = null
	if err == OK:
		if progress.is_valid():
			progress.call("生成骨架与材质", 60)
		root = gltf.generate_scene(state)

	for ext in exts:
		GLTFDocument.unregister_gltf_document_extension(ext)

	if err != OK or root == null or not (root is Node3D):
		if root != null:
			root.free()
		return {"ok": false, "error": "GLTFDocument failed to parse VRM (%s, err=%d)" % [source_name, err]}

	if progress.is_valid():
		progress.call("准备骨骼与表情", 88)
	var root3d := root as Node3D
	var json_dict: Dictionary = state.json
	var is_vrm0: bool = not json_dict.get("extensions", {}).has("VRMC_vrm")
	var spec_version := "0.x" if is_vrm0 else str(json_dict.get("extensions", {}).get("VRMC_vrm", {}).get("specVersion", "1.0"))

	var skel := _find_humanoid_skeleton(root3d)
	if skel == null:
		root3d.free()
		return {"ok": false, "error": "VRM contains no Skeleton3D (%s)" % source_name}

	var avatar := LoadedVrmAvatar.new()
	avatar.root = root3d
	avatar.skeleton = skel
	avatar.is_vrm0 = is_vrm0
	avatar.spec_version = spec_version
	avatar.anim_player = root3d.get_node_or_null("AnimationPlayer") as AnimationPlayer
	avatar.secondary_node = root3d.get_node_or_null("secondary")

	# Collect all MeshInstance3D nodes and ensure remote avatars stay on default layer 1.
	for child in root3d.find_children("*", "MeshInstance3D", true, false):
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			avatar.mesh_instances.append(mi)
			if not is_local_player:
				mi.layers = LAYER_WORLD

	# Build bone lookup & rest transforms.
	for vrm_camel in OscVmcCodecScript.VRM_TO_GODOT_BONE.keys():
		var godot_name: String = OscVmcCodecScript.VRM_TO_GODOT_BONE[vrm_camel]
		var idx := skel.find_bone(godot_name)
		if idx >= 0:
			avatar.bone_indices[vrm_camel] = idx

	avatar.rest_global_rots = OscVmcCodecScript.compute_rest_global_rotations(skel)
	var bcount := skel.get_bone_count()
	avatar.rest_local_rots.resize(bcount)
	for i in range(bcount):
		avatar.rest_local_rots[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion().normalized()

	avatar.faces_plus_z = _detect_faces_plus_z(skel, avatar.bone_indices)
	avatar.rest_eye_height = _measure_eye_height(skel, avatar.bone_indices)
	avatar.head_height = _measure_head_height(skel, avatar.bone_indices)
	avatar.expressions = _build_expression_table(root3d, avatar.anim_player, avatar.mesh_instances, json_dict)

	return {"ok": true, "avatar": avatar}


static func _find_humanoid_skeleton(root: Node3D) -> Skeleton3D:
	var gen := root.get_node_or_null("%GeneralSkeleton")
	if gen is Skeleton3D:
		return gen as Skeleton3D
	var skels := root.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty() and skels[0] is Skeleton3D:
		return skels[0] as Skeleton3D
	return null


static func _detect_faces_plus_z(skel: Skeleton3D, bone_indices: Dictionary) -> bool:
	# In right-handed Y-up space:
	# If model faces +Z, LeftUpperArm is at +X and RightUpperArm is at -X.
	# If model faces -Z, LeftUpperArm is at -X and RightUpperArm is at +X.
	var l_arm: int = bone_indices.get("leftUpperArm", -1)
	var r_arm: int = bone_indices.get("rightUpperArm", -1)
	if l_arm >= 0 and r_arm >= 0:
		var lx := skel.get_bone_global_rest(l_arm).origin.x
		var rx := skel.get_bone_global_rest(r_arm).origin.x
		return lx > rx
	var l_eye: int = bone_indices.get("leftEye", -1)
	var r_eye: int = bone_indices.get("rightEye", -1)
	if l_eye >= 0 and r_eye >= 0:
		return skel.get_bone_global_rest(l_eye).origin.x > skel.get_bone_global_rest(r_eye).origin.x
	return true


static func _measure_eye_height(skel: Skeleton3D, bone_indices: Dictionary) -> float:
	var head_idx: int = bone_indices.get("head", -1)
	if head_idx >= 0:
		var y := skel.get_bone_global_rest(head_idx).origin.y + 0.08
		if y > 0.5 and y < 3.0:
			return y
	return 1.52


static func _measure_head_height(skel: Skeleton3D, bone_indices: Dictionary) -> float:
	var head_idx: int = bone_indices.get("head", -1)
	if head_idx >= 0:
		var y := skel.get_bone_global_rest(head_idx).origin.y
		if y > 0.5 and y < 3.5:
			return y + 0.42
	return 1.95


static func _normalize_morph_key(raw: String) -> String:
	var s := raw.to_lower().strip_edges()
	for prefix in ["face_blendshape.", "fcl_all_", "fcl_mth_", "fcl_eye_", "fcl_brw_"]:
		if s.begins_with(prefix):
			s = s.substr(prefix.length())
	var out := ""
	for i in range(s.length()):
		var c := s[i]
		if c != " " and c != "_" and c != "-" and c != ".":
			out += c
	return out


static func _match_mesh_for_gltf_node(
	meshes: Array[MeshInstance3D],
	gltf_nodes: Array,
	node_idx: int
) -> MeshInstance3D:
	if node_idx < 0 or node_idx >= gltf_nodes.size():
		return null
	var gnode: Dictionary = gltf_nodes[node_idx]
	var raw_name: String = str(gnode.get("name", ""))
	if raw_name.is_empty():
		return null
	for mi in meshes:
		if mi.name == raw_name:
			return mi
	for mi in meshes:
		if mi.name.begins_with(raw_name):
			return mi
	return null


static func _build_expression_table(
	root: Node3D,
	anim_player: AnimationPlayer,
	meshes: Array[MeshInstance3D],
	json_dict: Dictionary
) -> Dictionary:
	var table: Dictionary = {}

	# 1. Extract blend shape tracks from godot-vrm's AnimationPlayer
	if anim_player != null:
		var anim_parent := anim_player.get_parent()
		if anim_parent == null:
			anim_parent = root
		for anim_name_sn in anim_player.get_animation_list():
			var anim_name := str(anim_name_sn)
			if anim_name == "RESET":
				continue
			var anim: Animation = anim_player.get_animation(anim_name_sn)
			if anim == null:
				continue
			var binds: Array = []
			for t in range(anim.get_track_count()):
				if anim.track_get_type(t) != Animation.TYPE_BLEND_SHAPE:
					continue
				var path := anim.track_get_path(t)
				var node_path := NodePath(str(path.get_concatenated_names()))
				var target_node := anim_parent.get_node_or_null(node_path)
				if not (target_node is MeshInstance3D):
					continue
				var mi := target_node as MeshInstance3D
				var bs_name := str(path.get_concatenated_subnames())
				var bs_idx := mi.find_blend_shape_by_name(bs_name)
				if bs_idx < 0:
					continue
				var prop_path := "blend_shapes/" + bs_name
				var key_w := 1.0
				if anim.track_get_key_count(t) > 0:
					key_w = float(anim.track_get_key_value(t, 0))
				binds.append({
					"mesh": mi,
					"blend_idx": bs_idx,
					"prop_path": prop_path,
					"weight": key_w,
				})
			if not binds.is_empty():
				table[anim_name] = binds

	# 2. JSON-backed repair for VRM 1.0 / VRM 0.x expressions missed by AnimationPlayer
	var gltf_nodes: Array = json_dict.get("nodes", [])
	var extensions_json: Dictionary = json_dict.get("extensions", {})
	var v1_exprs: Dictionary = extensions_json.get("VRMC_vrm", {}).get("expressions", {})
	if not v1_exprs.is_empty():
		for bucket in ["preset", "custom"]:
			var group_dict: Dictionary = v1_exprs.get(bucket, {})
			for expr_name in group_dict.keys():
				var ename := str(expr_name)
				if table.has(ename) and not (table[ename] as Array).is_empty():
					continue
				var schema: Dictionary = group_dict[expr_name]
				var repaired: Array = []
				for bind in schema.get("morphTargetBinds", []):
					var mi := _match_mesh_for_gltf_node(meshes, gltf_nodes, int(bind.get("node", -1)))
					var bs_idx := int(bind.get("index", -1))
					if mi == null or mi.mesh == null or bs_idx < 0 or bs_idx >= mi.mesh.get_blend_shape_count():
						continue
					var bs_name := str(mi.mesh.get_blend_shape_name(bs_idx))
					repaired.append({
						"mesh": mi,
						"blend_idx": bs_idx,
						"prop_path": "blend_shapes/" + bs_name,
						"weight": float(bind.get("weight", 1.0)),
					})
				if not repaired.is_empty():
					table[ename] = repaired

	var v0_groups: Array = extensions_json.get("VRM", {}).get("blendShapeMaster", {}).get("blendShapeGroups", [])
	for grp in v0_groups:
		var preset_key := str(grp.get("presetName", "")).to_lower()
		var ename: String = VrmExtensionScript.vrm0_to_vrm1_presets.get(preset_key, str(grp.get("name", "")))
		if ename.is_empty():
			continue
		if table.has(ename) and not (table[ename] as Array).is_empty():
			continue
		var repaired0: Array = []
		for bind in grp.get("binds", []):
			var mesh_idx := int(bind.get("mesh", -1))
			var bs_idx := int(bind.get("index", -1))
			if mesh_idx < 0 or bs_idx < 0:
				continue
			for ni in range(gltf_nodes.size()):
				if int(gltf_nodes[ni].get("mesh", -1)) != mesh_idx:
					continue
				var mi := _match_mesh_for_gltf_node(meshes, gltf_nodes, ni)
				if mi != null and mi.mesh != null and bs_idx < mi.mesh.get_blend_shape_count():
					var bs_name := str(mi.mesh.get_blend_shape_name(bs_idx))
					repaired0.append({
						"mesh": mi,
						"blend_idx": bs_idx,
						"prop_path": "blend_shapes/" + bs_name,
						"weight": 0.01 * float(bind.get("weight", 100.0)),
					})
		if not repaired0.is_empty():
			table[ename] = repaired0

	# 3. Fallback: scan MeshInstance3D blend shapes directly by alias for missing standard presets.
	var morph_lookup: Dictionary = {} # norm_key -> Array[{mesh, bs_name, bs_idx}]
	for mi in meshes:
		if mi.mesh == null:
			continue
		var count: int = mi.mesh.get_blend_shape_count()
		for idx in range(count):
			var bs_name := str(mi.mesh.get_blend_shape_name(idx))
			var norm := _normalize_morph_key(bs_name)
			if norm.is_empty():
				continue
			if not morph_lookup.has(norm):
				morph_lookup[norm] = []
			morph_lookup[norm].append({"mesh": mi, "bs_name": bs_name, "bs_idx": idx})

	if not morph_lookup.is_empty():
		for preset in EXPRESSION_MORPH_ALIASES.keys():
			if table.has(preset) and not (table[preset] as Array).is_empty():
				continue
			var candidates: Array[String] = [_normalize_morph_key(preset)]
			for alias in EXPRESSION_MORPH_ALIASES[preset]:
				if not candidates.has(alias):
					candidates.append(alias)
			for cand in candidates:
				if morph_lookup.has(cand):
					var fb_binds: Array = []
					for item in morph_lookup[cand]:
						fb_binds.append({
							"mesh": item["mesh"],
							"blend_idx": item["bs_idx"],
							"prop_path": "blend_shapes/" + str(item["bs_name"]),
							"weight": 1.0,
						})
					table[preset] = fb_binds
					break

	return table


static func inspect_vrma_from_bytes(bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty():
		return {"ok": false, "error": "empty VRMA byte array"}
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_buffer(bytes, "", state, IMPORT_USE_NAMED_SKIN_BINDS)
	if err != OK:
		return {"ok": false, "error": "GLTFDocument failed to parse VRMA (err=%d)" % err}

	var root := gltf.generate_scene(state)
	var anim_names: Array[String] = []
	var max_duration: float = 0.0
	var max_tracks: int = 0
	if root != null:
		var players := root.find_children("*", "AnimationPlayer", true, false)
		for p in players:
			if p is AnimationPlayer:
				var ap := p as AnimationPlayer
				for aname in ap.get_animation_list():
					anim_names.append(str(aname))
					var anim := ap.get_animation(aname)
					if anim != null:
						max_duration = maxf(max_duration, anim.length)
						max_tracks = maxi(max_tracks, anim.get_track_count())
		root.free()

	var vrma_ext: Dictionary = state.json.get("extensions", {}).get("VRMC_vrm_animation", {})
	var human_bones: Dictionary = vrma_ext.get("humanoid", {}).get("humanBones", {})
	var expr_presets: Dictionary = vrma_ext.get("expressions", {}).get("preset", {})
	return {
		"ok": true,
		"spec_version": str(vrma_ext.get("specVersion", "")),
		"human_bone_count": human_bones.size(),
		"expression_preset_count": expr_presets.size(),
		"animation_names": anim_names,
		"max_duration": max_duration,
		"max_tracks": max_tracks,
	}
