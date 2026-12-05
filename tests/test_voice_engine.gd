extends SceneTree

const VoiceEngineScript = preload("res://src/audio/VoiceEngine.gd")
const OscVmcCodecScript = preload("res://src/avatar/OscVmcCodec.gd")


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
	if not _test_pcm16_codec():
		return
	if not _test_resample_vad_ptt():
		return
	if not _test_remote_voice_jitter():
		return
	print("ALL VoiceEngine TESTS PASSED")
	quit(0)


func _test_pcm16_codec() -> bool:
	var src := PackedFloat32Array()
	src.resize(320)
	for i in range(320):
		src[i] = sin(float(i) * 0.15) * 0.5
	var pcm := VoiceEngineScript.encode_pcm16_le(src)
	if not _assert_true(pcm.size() == 640, "expected 640 bytes PCM16 frame"):
		return false
	var dec := VoiceEngineScript.decode_pcm16_le(pcm)
	var samples: PackedFloat32Array = dec["samples"]
	if not _assert_true(samples.size() == 320, "expected 320 decoded samples"):
		return false
	for i in range(320):
		if not _assert_near(samples[i], src[i], 0.001, "pcm sample %d" % i):
			return false
	var rms := float(dec["rms"])
	if not _assert_near(rms, 0.5 * sqrt(0.5), 0.02, "sine RMS mismatch"):
		return false
	return true


func _test_resample_vad_ptt() -> bool:
	var ve := VoiceEngineScript.new()
	root.add_child(ve)
	var sent_frames: Array[PackedByteArray] = []
	var activities: Array = []
	ve.voice_frame_ready.connect(func(codec_flag: int, bytes: PackedByteArray) -> void:
		if codec_flag == OscVmcCodecScript.FLAG_VOICE_PCM16:
			sent_frames.append(bytes)
	)
	ve.local_activity.connect(func(rms: float, tx: bool) -> void:
		activities.append({"rms": rms, "tx": tx})
	)

	ve.set_mode("vad")
	ve.set_vad_threshold(0.02)
	ve.start_mic()

	# Push 960 stereo frames at 48kHz (= 20ms => 1 frame of 320 samples at 16kHz) of loud 440Hz tone
	var loud := PackedVector2Array()
	loud.resize(960)
	for i in range(960):
		var v := sin(2.0 * PI * 440.0 * float(i) / 48000.0) * 0.25
		loud[i] = Vector2(v, v)

	var emitted := ve.push_capture_frames(loud, 48000.0)
	if not _assert_true(emitted == 1 and sent_frames.size() == 1 and sent_frames[0].size() == 640, "expected 1x640B resampled VAD frame"):
		return false

	# Hangover check: pushing 15 silent 20ms chunks should emit only 12 more frames (total 13 with triggering frame: hangover=13 decremented once during trigger frame)
	sent_frames.clear()
	var silent := PackedVector2Array()
	silent.resize(960)
	for i in range(15):
		ve.push_capture_frames(silent, 48000.0)
	if not _assert_true(sent_frames.size() == VoiceEngineScript.VAD_HANGOVER_FRAMES - 1, "expected %d hangover frames, got %d" % [VoiceEngineScript.VAD_HANGOVER_FRAMES - 1, sent_frames.size()]):
		return false

	# Mute blocks transmission
	sent_frames.clear()
	ve.set_muted(true)
	ve.push_capture_frames(loud, 48000.0)
	if not _assert_true(sent_frames.is_empty(), "muted mic should emit 0 frames"):
		return false

	# PTT mode gating
	ve.set_muted(false)
	ve.set_mode("ptt")
	ve.set_ptt_pressed(false)
	ve.push_capture_frames(loud, 48000.0)
	if not _assert_true(sent_frames.is_empty(), "PTT released should emit 0 frames"):
		return false
	ve.set_ptt_pressed(true)
	ve.push_capture_frames(loud, 48000.0)
	if not _assert_true(sent_frames.size() == 1, "PTT pressed should emit 1 frame"):
		return false

	ve.stop_mic()
	ve.queue_free()
	return true


func _test_remote_voice_jitter() -> bool:
	var ve := VoiceEngineScript.new()
	root.add_child(ve)
	var host := Node3D.new()
	root.add_child(host)
	var p3d := ve.attach_remote_player(77, host, 1.55)
	if not _assert_true(p3d != null and is_instance_valid(p3d), "AudioStreamPlayer3D should attach"):
		return false

	var remote_events: Array = []
	ve.remote_activity.connect(func(pid: int, rms: float, speaking: bool) -> void:
		remote_events.append({"pid": pid, "rms": rms, "speaking": speaking})
	)

	var samples := PackedFloat32Array()
	samples.resize(320)
	for i in range(320):
		samples[i] = 0.2
	var pcm := VoiceEngineScript.encode_pcm16_le(samples)

	for _k in range(20):
		var rms := ve.handle_remote_voice(77, OscVmcCodecScript.FLAG_VOICE_PCM16, pcm)
		if not _assert_near(rms, 0.2, 0.01, "remote rms"):
			return false

	if not _assert_true(remote_events.size() == 20 and bool(remote_events[0]["speaking"]), "remote_activity speaking expected"):
		return false
	if not _assert_true(ve.get_remote_queue_size(77) <= VoiceEngineScript.JITTER_MAX_FRAMES, "jitter queue exceeded max bound"):
		return false

	ve.remove_remote_player(77)
	ve.queue_free()
	host.queue_free()
	return true
