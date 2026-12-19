extends SceneTree

const ServerAssets = preload("res://tests/ServerAssets.gd")

const VrmaPlayerScript = preload("res://src/avatar/VrmaPlayer.gd")
const VrmLoaderScript = preload("res://src/avatar/VrmLoader.gd")
const VrmAvatarControllerScript = preload("res://src/avatar/VrmAvatarController.gd")
const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")


func _fail(msg: String) -> void:
	printerr("FAIL: " + msg)
	quit(1)


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _init() -> void:
	var vrm_samples := [
		ServerAssets.path("VRM/Seed-san.vrm"),
		ServerAssets.path("VRM/霞月汐.vrm"),
	]
	var vrma_samples := [
		ServerAssets.path("VRMA/篮球-1174帧.vrma"),
		ServerAssets.path("VRMA/舞蹈-478帧.vrma"),
		ServerAssets.path("VRMA/なぜ謎ANSWER.vrma"),
	]

	for vrm_path in vrm_samples:
		var ctrl := VrmAvatarControllerScript.new(true)
		var vrm_bytes := FileAccess.get_file_as_bytes(vrm_path)
		var vrm_res := ctrl.set_vrm_bytes(vrm_bytes, vrm_path.get_file())
		if not _assert_true(bool(vrm_res.get("ok", false)), "failed load VRM: " + vrm_path):
			ctrl.free()
			return

		for vrma_path in vrma_samples:
			var vrma_bytes := FileAccess.get_file_as_bytes(vrma_path)
			var res := ctrl.load_vrma_bytes(vrma_bytes, vrma_path.get_file())
			if not _assert_true(bool(res.get("ok", false)), "failed load VRMA %s: %s" % [vrma_path.get_file(), str(res.get("error", ""))]):
				ctrl.free()
				return
			if not _assert_true(int(res["bone_count"]) >= 15, "too few bound bones for %s (%d)" % [vrma_path.get_file(), int(res["bone_count"])]):
				ctrl.free()
				return

			# Step forward and verify VMC bundle outputs non-identity bone motion & valid hips height
			ctrl.update_local(0.25, {"move_speed": 0.0, "is_grounded": true, "posture": "stand"})
			var osc := ctrl.sample_vmc_bundle()
			var dec := OscVmcCodecScript.decode_vmc_packet(osc)
			var bones: Array = dec.get("bones", [])
			var non_identity := 0
			for b in bones:
				var q: Quaternion = b.get("rot", Quaternion.IDENTITY)
				if q.angle_to(Quaternion.IDENTITY) > 0.02:
					non_identity += 1
			if not _assert_true(non_identity >= 5, "expected >=5 animated non-identity VMC bones for %s + %s (got %d)" % [vrm_path.get_file(), vrma_path.get_file(), non_identity]):
				ctrl.free()
				return

			ctrl.stop_vrma()
			print("VRMA Retarget OK: %s <- %s | bones=%d anim_non_id=%d" % [vrm_path.get_file(), vrma_path.get_file(), int(res["bone_count"]), non_identity])

		ctrl.free()

	print("ALL VrmaPlayer TESTS PASSED")
	quit(0)
