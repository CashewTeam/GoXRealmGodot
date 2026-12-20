class_name VoiceEngine
extends Node

const OscVmcCodec = preload("res://src/avatar/OscVmcCodec.gd")

const VOICE_SAMPLE_RATE: int = 16000
const VOICE_FRAME_SAMPLES: int = 320 # 20ms at 16kHz
const VOICE_FRAME_BYTES: int = 640
const MAX_CAPTURE_AGE_MS := 80
const DEFAULT_VAD_THRESHOLD: float = 0.018
const VAD_HANGOVER_FRAMES: int = 13 # ~260ms hangover
const JITTER_PREBUFFER_FRAMES: int = 2 # 40ms jitter buffer
const JITTER_MAX_FRAMES: int = 12 # 240ms max latency clamp
const MIC_BUS_NAME: String = "VRMMicCapture"
const RECORD_AUDIO_PERMISSION := "android.permission.RECORD_AUDIO"

signal voice_frame_ready(codec_flag: int, pcm_bytes: PackedByteArray)
signal local_activity(rms: float, transmitting: bool)
signal remote_activity(player_id: int, rms: float, speaking: bool)
signal mic_state_changed(active: bool, muted: bool, mode: String)
signal peer_mute_changed(player_id: int, is_muted: bool)

var mic_active: bool = false
var muted: bool = false
var output_muted: bool = false
var mode: String = "vad" # "vad" | "ptt"
var ptt_pressed: bool = false
var vad_threshold: float = DEFAULT_VAD_THRESHOLD
var mic_gain: float = 1.0
var loopback_test: bool = false
var last_raw_rms: float = 0.0
var selected_input_device: String = "Default"

var _vad_hangover_remaining: int = 0
var _capture_buf: PackedFloat32Array = PackedFloat32Array()
var _resample_read_pos: float = 0.0

var _mic_bus_idx: int = -1
var _capture_effect: AudioEffectCapture = null
var _mic_player: AudioStreamPlayer = null

var _loopback_player: AudioStreamPlayer = null
var _loopback_playback: AudioStreamGeneratorPlayback = null
var _loopback_queue: Array[PackedFloat32Array] = []

class RemoteVoiceChannel:
	extends RefCounted
	var player_id: int = 0
	var player_3d: AudioStreamPlayer3D = null
	var playback: AudioStreamGeneratorPlayback = null
	var frame_queue: Array[PackedFloat32Array] = []
	var buffering: bool = true
	var last_voice_ms: int = 0

var _remotes: Dictionary = {} # int player_id -> RemoteVoiceChannel
var _muted_peers: Dictionary = {} # int player_id -> bool


func _exit_tree() -> void:
	stop_mic()
	clear_remote_players()


static func compute_rms(samples: PackedFloat32Array) -> float:
	if samples.is_empty():
		return 0.0
	var sum_sq := 0.0
	for s in samples:
		sum_sq += s * s
	return sqrt(sum_sq / float(samples.size()))


static func encode_pcm16_le(samples: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(samples.size() * 2)
	for i in range(samples.size()):
		var c := clampf(samples[i], -1.0, 1.0)
		var v: int = int(round(c * 32768.0)) if c < 0.0 else int(round(c * 32767.0))
		v = clampi(v, -32768, 32767)
		var u := v & 0xffff
		out[i * 2] = u & 0xff
		out[i * 2 + 1] = (u >> 8) & 0xff
	return out


static func decode_pcm16_le(pcm_bytes: PackedByteArray) -> Dictionary:
	var sample_count: int = pcm_bytes.size() / 2
	var samples := PackedFloat32Array()
	if sample_count <= 0:
		return {"samples": samples, "rms": 0.0}
	samples.resize(sample_count)
	var sum_sq := 0.0
	for i in range(sample_count):
		var lo := int(pcm_bytes[i * 2])
		var hi := int(pcm_bytes[i * 2 + 1])
		var u := lo | (hi << 8)
		var signed := u - 65536 if (u & 0x8000) != 0 else u
		var f := float(signed) / 32768.0
		samples[i] = f
		sum_sq += f * f
	return {
		"samples": samples,
		"rms": sqrt(sum_sq / float(sample_count)),
	}


func set_muted(m: bool) -> void:
	muted = m
	if muted:
		_vad_hangover_remaining = 0
		local_activity.emit(0.0, false)
	mic_state_changed.emit(mic_active, muted, mode)


func is_peer_muted(player_id: int) -> bool:
	return bool(_muted_peers.get(player_id, false))


func set_peer_muted(player_id: int, is_muted: bool) -> void:
	if is_muted:
		_muted_peers[player_id] = true
	else:
		_muted_peers.erase(player_id)
	if _remotes.has(player_id):
		var ch: RemoteVoiceChannel = _remotes[player_id]
		if ch.player_3d != null and is_instance_valid(ch.player_3d):
			ch.player_3d.volume_db = -80.0 if (output_muted or is_muted) else 0.0
		if is_muted:
			ch.frame_queue.clear()
			ch.buffering = true
	peer_mute_changed.emit(player_id, is_muted)


func toggle_peer_muted(player_id: int) -> bool:
	var next := not is_peer_muted(player_id)
	set_peer_muted(player_id, next)
	return next


func set_output_muted(m: bool) -> void:
	output_muted = m
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, output_muted)
	for ch_var in _remotes.values():
		var ch: RemoteVoiceChannel = ch_var
		if ch.player_3d != null and is_instance_valid(ch.player_3d):
			ch.player_3d.volume_db = -80.0 if (output_muted or is_peer_muted(ch.player_id)) else 0.0
	mic_state_changed.emit(mic_active, muted, mode)


func set_mode(new_mode: String) -> void:
	mode = "ptt" if new_mode == "ptt" else "vad"
	_vad_hangover_remaining = 0
	mic_state_changed.emit(mic_active, muted, mode)


func set_ptt_pressed(pressed: bool) -> void:
	if ptt_pressed == pressed:
		return
	ptt_pressed = pressed
	mic_state_changed.emit(mic_active, muted, mode)


func set_vad_threshold(threshold: float) -> void:
	vad_threshold = clampf(threshold, 0.002, 0.2)
	mic_state_changed.emit(mic_active, muted, mode)


func set_mic_gain(gain: float) -> void:
	mic_gain = clampf(gain, 0.1, 4.0)


func get_vad_hangover_remaining() -> int:
	return _vad_hangover_remaining


func get_input_devices() -> PackedStringArray:
	if OS.has_feature("headless") or AudioServer.get_driver_name() == "Dummy":
		return PackedStringArray(["Default"])
	var list := AudioServer.get_input_device_list()
	if list.is_empty():
		return PackedStringArray(["Default"])
	return list


func set_input_device(device_name: String) -> void:
	selected_input_device = "Default" if device_name.strip_edges().is_empty() else device_name
	if not OS.has_feature("headless") and AudioServer.get_driver_name() != "Dummy":
		AudioServer.input_device = selected_input_device


func set_loopback_test(enabled: bool) -> void:
	loopback_test = enabled
	_loopback_queue.clear()
	if enabled and _loopback_player == null:
		_ensure_loopback_player()
	mic_state_changed.emit(mic_active, muted, mode)


func start_mic() -> bool:
	if mic_active:
		return true
	if OS.has_feature("quest") and not OS.request_permission(RECORD_AUDIO_PERMISSION):
		var result := get_tree().on_request_permissions_result
		if not result.is_connected(_on_mic_permission):
			result.connect(_on_mic_permission)
		return false
	if OS.has_feature("headless") or AudioServer.get_driver_name() == "Dummy":
		mic_active = true
		_resample_read_pos = 0.0
		_capture_buf.clear()
		_vad_hangover_remaining = 0
		mic_state_changed.emit(mic_active, muted, mode)
		return true

	_mic_bus_idx = AudioServer.get_bus_index(MIC_BUS_NAME)
	if _mic_bus_idx < 0:
		_mic_bus_idx = AudioServer.bus_count
		AudioServer.add_bus(_mic_bus_idx)
		AudioServer.set_bus_name(_mic_bus_idx, MIC_BUS_NAME)
		AudioServer.set_bus_mute(_mic_bus_idx, true)

	_capture_effect = null
	for i in range(AudioServer.get_bus_effect_count(_mic_bus_idx)):
		var eff := AudioServer.get_bus_effect(_mic_bus_idx, i)
		if eff is AudioEffectCapture:
			_capture_effect = eff as AudioEffectCapture
			break
	if _capture_effect == null:
		_capture_effect = AudioEffectCapture.new()
		_capture_effect.buffer_length = 0.25
		AudioServer.add_bus_effect(_mic_bus_idx, _capture_effect)
	_capture_effect.clear_buffer()

	if _mic_player == null:
		_mic_player = AudioStreamPlayer.new()
		_mic_player.name = "MicCaptureInput"
		_mic_player.bus = MIC_BUS_NAME
		_mic_player.stream = AudioStreamMicrophone.new()
		add_child(_mic_player)
	_mic_player.play()

	_resample_read_pos = 0.0
	_capture_buf.clear()
	_vad_hangover_remaining = 0
	mic_active = true
	mic_state_changed.emit(mic_active, muted, mode)
	return true


func _on_mic_permission(permission: String, granted: bool) -> void:
	if permission != RECORD_AUDIO_PERMISSION:
		return
	get_tree().on_request_permissions_result.disconnect(_on_mic_permission)
	if granted:
		start_mic()
	else:
		var state := get_node_or_null("/root/AppState")
		if state != null:
			state.status_message.emit("未获得麦克风权限，语音输入已关闭")


func stop_mic() -> void:
	var was_active := mic_active
	mic_active = false
	last_raw_rms = 0.0
	_vad_hangover_remaining = 0
	_capture_buf.clear()
	_resample_read_pos = 0.0
	if _mic_player != null and is_instance_valid(_mic_player):
		_mic_player.stop()
	if _capture_effect != null:
		_capture_effect.clear_buffer()
	local_activity.emit(0.0, false)
	if was_active:
		mic_state_changed.emit(mic_active, muted, mode)


func push_capture_frames(frames: PackedVector2Array, input_rate: float = 48000.0) -> int:
	if not mic_active or frames.is_empty() or input_rate <= 100.0:
		return 0

	var ratio: float = input_rate / float(VOICE_SAMPLE_RATE)
	var pos: float = _resample_read_pos
	var in_len: int = frames.size()
	var emitted_count: int = 0

	while pos < float(in_len):
		var idx := int(floor(pos))
		var frac := pos - float(idx)
		var f0 := frames[idx]
		var f1 := frames[idx + 1] if (idx + 1) < in_len else f0
		var m0 := (f0.x + f0.y) * 0.5
		var m1 := (f1.x + f1.y) * 0.5
		var sample := clampf((m0 + (m1 - m0) * frac) * mic_gain, -1.0, 1.0)
		_capture_buf.append(sample)

		if _capture_buf.size() >= VOICE_FRAME_SAMPLES:
			var frame_samples := _capture_buf.slice(0, VOICE_FRAME_SAMPLES)
			_capture_buf = _capture_buf.slice(VOICE_FRAME_SAMPLES)
			var rms := compute_rms(frame_samples)
			last_raw_rms = rms
			var should_send := false
			if not muted:
				if mode == "ptt":
					should_send = ptt_pressed
				else:
					if rms >= vad_threshold:
						_vad_hangover_remaining = VAD_HANGOVER_FRAMES
					if _vad_hangover_remaining > 0:
						_vad_hangover_remaining -= 1
						should_send = true

			local_activity.emit(0.0 if muted else rms, should_send)
			if should_send:
				var pcm := encode_pcm16_le(frame_samples)
				voice_frame_ready.emit(OscVmcCodec.FLAG_VOICE_PCM16, pcm)
				emitted_count += 1
				if loopback_test:
					_queue_loopback_samples(frame_samples)

		pos += ratio

	_resample_read_pos = pos - float(in_len)
	if _resample_read_pos < 0.0:
		_resample_read_pos = 0.0
	return emitted_count


func attach_remote_player(player_id: int, parent_node: Node3D, head_y: float = 1.55) -> AudioStreamPlayer3D:
	remove_remote_player(player_id)
	var p3d := AudioStreamPlayer3D.new()
	p3d.name = "VoiceAudio3D_%d" % player_id
	p3d.position = Vector3(0.0, head_y, 0.0)
	p3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p3d.unit_size = 2.0
	p3d.max_distance = 35.0
	p3d.volume_db = -80.0 if (output_muted or is_peer_muted(player_id)) else 0.0

	var gen := AudioStreamGenerator.new()
	gen.mix_rate = float(VOICE_SAMPLE_RATE)
	gen.buffer_length = 0.25
	p3d.stream = gen

	if parent_node != null:
		parent_node.add_child(p3d)
	else:
		add_child(p3d)

	if not OS.has_feature("headless") and AudioServer.get_driver_name() != "Dummy":
		p3d.play()

	var ch := RemoteVoiceChannel.new()
	ch.player_id = player_id
	ch.player_3d = p3d
	if p3d.playing:
		ch.playback = p3d.get_stream_playback() as AudioStreamGeneratorPlayback
	_remotes[player_id] = ch
	return p3d


func remove_remote_player(player_id: int) -> void:
	if not _remotes.has(player_id):
		return
	var ch: RemoteVoiceChannel = _remotes[player_id]
	_remotes.erase(player_id)
	if ch.player_3d != null and is_instance_valid(ch.player_3d):
		ch.player_3d.queue_free()


func clear_remote_players() -> void:
	for pid in _remotes.keys():
		var ch: RemoteVoiceChannel = _remotes[pid]
		if ch.player_3d != null and is_instance_valid(ch.player_3d):
			ch.player_3d.queue_free()
	_remotes.clear()
	_muted_peers.clear()


func handle_remote_voice(player_id: int, flags: int, audio_bytes: PackedByteArray) -> float:
	if is_peer_muted(player_id):
		remote_activity.emit(player_id, 0.0, false)
		return 0.0
	if (flags & 0x000f) != OscVmcCodec.FLAG_VOICE_PCM16 or audio_bytes.size() < 2:
		return 0.0
	var dec := decode_pcm16_le(audio_bytes)
	var samples: PackedFloat32Array = dec["samples"]
	var rms: float = float(dec["rms"])
	if samples.is_empty():
		return 0.0

	if _remotes.has(player_id):
		var ch: RemoteVoiceChannel = _remotes[player_id]
		ch.last_voice_ms = Time.get_ticks_msec()
		ch.frame_queue.append(samples)
		while ch.frame_queue.size() > JITTER_MAX_FRAMES:
			ch.frame_queue.pop_front()
			ch.buffering = false
		if ch.buffering and ch.frame_queue.size() >= JITTER_PREBUFFER_FRAMES:
			ch.buffering = false
		_drain_remote_channel(ch)

	remote_activity.emit(player_id, rms, rms >= 0.015)
	return rms


func get_remote_queue_size(player_id: int) -> int:
	if not _remotes.has(player_id):
		return 0
	return (_remotes[player_id] as RemoteVoiceChannel).frame_queue.size()


func _ensure_loopback_player() -> void:
	if _loopback_player != null:
		return
	_loopback_player = AudioStreamPlayer.new()
	_loopback_player.name = "VoiceLoopbackPlayer"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = float(VOICE_SAMPLE_RATE)
	gen.buffer_length = 0.25
	_loopback_player.stream = gen
	add_child(_loopback_player)
	if not OS.has_feature("headless") and AudioServer.get_driver_name() != "Dummy":
		_loopback_player.play()
		_loopback_playback = _loopback_player.get_stream_playback() as AudioStreamGeneratorPlayback


func _queue_loopback_samples(samples: PackedFloat32Array) -> void:
	_ensure_loopback_player()
	_loopback_queue.append(samples)
	while _loopback_queue.size() > JITTER_MAX_FRAMES:
		_loopback_queue.pop_front()
	_drain_loopback()


func _drain_loopback() -> void:
	if _loopback_playback == null and _loopback_player != null and _loopback_player.playing:
		_loopback_playback = _loopback_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _loopback_playback == null:
		_loopback_queue.clear()
		return
	while not _loopback_queue.is_empty():
		var frame: PackedFloat32Array = _loopback_queue[0]
		if _loopback_playback.get_frames_available() < frame.size():
			break
		_loopback_queue.pop_front()
		var stereo := PackedVector2Array()
		stereo.resize(frame.size())
		for i in range(frame.size()):
			var s := frame[i]
			stereo[i] = Vector2(s, s)
		_loopback_playback.push_buffer(stereo)


func _drain_remote_channel(ch: RemoteVoiceChannel) -> void:
	if ch.buffering:
		return
	if ch.playback == null and ch.player_3d != null and ch.player_3d.playing:
		ch.playback = ch.player_3d.get_stream_playback() as AudioStreamGeneratorPlayback
	if ch.playback == null:
		return

	var first_burst := (Time.get_ticks_msec() - ch.last_voice_ms) < 50 and ch.playback.get_frames_available() > 3800
	while not ch.frame_queue.is_empty():
		var frame: PackedFloat32Array = ch.frame_queue[0]
		if ch.playback.get_frames_available() < frame.size():
			break
		ch.frame_queue.pop_front()
		var stereo := PackedVector2Array()
		stereo.resize(frame.size())
		var n := frame.size()
		var fade := mini(16, n) if first_burst else 0
		first_burst = false
		for i in range(n):
			var s := frame[i]
			if i < fade:
				s *= float(i) / float(fade)
			stereo[i] = Vector2(s, s)
		ch.playback.push_buffer(stereo)

	if ch.frame_queue.is_empty():
		ch.buffering = true


func _process(_delta: float) -> void:
	if mic_active and _capture_effect != null:
		var avail := _capture_effect.get_frames_available()
		if avail > 0:
			var mix_rate := AudioServer.get_mix_rate()
			var max_frames := int(mix_rate * MAX_CAPTURE_AGE_MS / 1000.0)
			# A stalled render thread must not replay stale speech in a burst.
			if avail > max_frames:
				_capture_effect.get_buffer(avail - max_frames)
				_capture_buf.clear()
				_resample_read_pos = 0.0
				avail = max_frames
			var captured := _capture_effect.get_buffer(avail)
			if not captured.is_empty():
				push_capture_frames(captured, mix_rate)

	if loopback_test:
		_drain_loopback()

	for ch_var in _remotes.values():
		_drain_remote_channel(ch_var as RemoteVoiceChannel)
