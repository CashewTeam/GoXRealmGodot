class_name BrowserSyncController
extends RefCounted

## Room-level shared browser sync state machine matching Go server & PICO client protocol.
## Policy:
## - First-open-takes-control + any member can take control / operate immediately.
## - 1.5s drift threshold before triggering a sync seek.
## - Live streams skip seek and play/pause synchronization completely.
## - Local volume is 10%-stepped (0..100, default 70%), strictly local (never broadcast).

const DEFAULT_URL: String = "https://www.bilibili.com"
const MAX_URL_LEN: int = 2048
const DRIFT_SEEK_THRESHOLD_SEC: float = 1.5
const ECHO_SUPPRESS_MS: int = 800
const HEARTBEAT_INTERVAL_SEC: float = 3.0
const VOLUME_STEP_PERCENT: int = 10
const DEFAULT_VOLUME_PERCENT: int = 70

const BLOCKED_SCHEMES: PackedStringArray = [
	"javascript:",
	"file:",
	"about:",
	"data:",
	"blob:",
	"vbscript:",
	"bilibili:",
	"intent:",
	"snssdk:",
	"market:",
	"tel:",
	"mailto:",
]

signal room_state_changed(state: Dictionary)
signal local_media_changed(media: Dictionary)
signal local_volume_changed(percent: int, volume01: float)

var room_state: Dictionary = {}
var local_media: Dictionary = {
	"url": "",
	"title": "",
	"hasVideo": false,
	"isLive": false,
	"playing": false,
	"currentTime": 0.0,
	"duration": 0.0,
	"playbackRate": 1.0,
}

var local_player_id: int = 0
var is_panel_open: bool = false
var local_volume_percent: int = DEFAULT_VOLUME_PERCENT
var _pre_mute_volume_percent: int = DEFAULT_VOLUME_PERCENT
var suppress_outbound_until_ms: int = 0
var last_applied_revision: int = 0
var _last_applied_remote_url: String = ""
var _pending_follower_video_sync: bool = false
var _next_follower_sync_ms: int = 0
var _heartbeat_accum: float = 0.0
var _send_callback: Callable = Callable()


static func normalize_url_for_compare(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return ""
	var low := s.to_lower()
	var scheme_end := -1
	if low.begins_with("https://"):
		scheme_end = 8
	elif low.begins_with("http://"):
		scheme_end = 7
	if scheme_end > 0:
		var scheme := low.substr(0, scheme_end)
		var rest := s.substr(scheme_end)
		var slash_idx := rest.find("/")
		var query_idx := rest.find("?")
		var hash_idx := rest.find("#")
		var host_end := rest.length()
		for idx in [slash_idx, query_idx, hash_idx]:
			if idx >= 0 and idx < host_end:
				host_end = idx
		var host := rest.substr(0, host_end).to_lower()
		var tail := rest.substr(host_end)
		# Strip trailing slashes on path (before query/hash) so https://a.com == https://a.com/
		if tail == "/":
			tail = ""
		elif tail.ends_with("/") and not tail.contains("?") and not tail.contains("#"):
			while tail.ends_with("/"):
				tail = tail.substr(0, tail.length() - 1)
		return scheme + host + tail
	while s.ends_with("/"):
		s = s.substr(0, s.length() - 1)
	return s


static func urls_equivalent(a: String, b: String) -> bool:
	var na := normalize_url_for_compare(a)
	var nb := normalize_url_for_compare(b)
	return (not na.is_empty()) and na == nb


static func is_blocked_custom_scheme(raw: String) -> bool:
	var low := raw.strip_edges().to_lower()
	for prefix in BLOCKED_SCHEMES:
		if low.begins_with(prefix):
			return true
	var scheme_idx := low.find(":")
	if scheme_idx > 0:
		var before_colon := low.substr(0, scheme_idx)
		if before_colon == "http" or before_colon == "https":
			return false
		# Distinguish "example.com:8080/path" from "customscheme:..."
		var looks_like_scheme := true
		for i in range(before_colon.length()):
			var c := before_colon.unicode_at(i)
			var is_alpha := (c >= 97 and c <= 122)
			var is_digit := (c >= 48 and c <= 57)
			if i == 0 and not is_alpha:
				looks_like_scheme = false
				break
			if not (is_alpha or is_digit or c == 43 or c == 45 or c == 46): # + - .
				looks_like_scheme = false
				break
		if looks_like_scheme and not before_colon.contains("."):
			return true
	return false


static func is_allowed_http_url(url: String) -> bool:
	var s := url.strip_edges()
	if s.is_empty() or s.length() > MAX_URL_LEN:
		return false
	var low := s.to_lower()
	if not (low.begins_with("http://") or low.begins_with("https://")):
		return false
	var rest := s.substr(8) if low.begins_with("https://") else s.substr(7)
	if rest.is_empty():
		return false
	var host := rest.split("/", true, 1)[0].split("?", true, 1)[0].split("#", true, 1)[0].strip_edges()
	return not host.is_empty() and not host.contains(" ")


static func normalize_input_url(raw: String) -> String:
	var trimmed := raw.strip_edges()
	if trimmed.is_empty():
		return ""
	if trimmed.contains("\n") or trimmed.contains("\r"):
		return ""
	if is_blocked_custom_scheme(trimmed):
		return ""
	var low := trimmed.to_lower()
	var candidate := trimmed
	if not (low.begins_with("http://") or low.begins_with("https://")):
		if trimmed.contains(" "):
			return ""
		candidate = "https://" + trimmed
	if candidate.length() > MAX_URL_LEN:
		return ""
	return candidate if is_allowed_http_url(candidate) else ""


static func step_volume_percent(percent: int) -> int:
	var clamped := clampi(percent, 0, 100)
	var snapped := int(round(float(clamped) / float(VOLUME_STEP_PERCENT))) * VOLUME_STEP_PERCENT
	return clampi(snapped, 0, 100)


static func volume_percent_to_float(percent: int) -> float:
	return clampf(float(step_volume_percent(percent)) / 100.0, 0.0, 1.0)


static func compute_target_playback_position(state: Dictionary, now_unix_ms: int) -> float:
	if bool(state.get("isLive", false)):
		return 0.0
	var base_pos := maxf(0.0, float(state.get("positionSec", 0.0)))
	if not bool(state.get("playing", false)):
		return base_pos
	# Anchor elapsed projection to local receipt clock (receivedAtMs) to avoid
	# client/server wall-clock skew; fall back to serverTimeMs if absent.
	var anchor_ms := int(state.get("receivedAtMs", 0))
	if anchor_ms <= 0:
		anchor_ms = int(state.get("serverTimeMs", 0))
	var rate := float(state.get("playbackRate", 1.0))
	if rate <= 0.0:
		rate = 1.0
	var elapsed_sec := 0.0
	if anchor_ms > 0 and now_unix_ms > anchor_ms:
		elapsed_sec = float(now_unix_ms - anchor_ms) / 1000.0
	var target := base_pos + elapsed_sec * rate
	var dur := float(state.get("durationSec", 0.0))
	if dur > 0.0:
		target = minf(target, dur)
	return maxf(0.0, target)


static func should_apply_drift_seek(
	local_sec: float,
	target_sec: float,
	is_live: bool,
	threshold_sec: float = DRIFT_SEEK_THRESHOLD_SEC
) -> bool:
	if is_live:
		return false
	if is_nan(local_sec) or is_nan(target_sec) or is_inf(local_sec) or is_inf(target_sec):
		return false
	return absf(local_sec - target_sec) >= threshold_sec


static func format_time_sec(sec: float) -> String:
	var total := maxi(0, int(floor(maxf(0.0, sec))))
	var hours := total / 3600
	var mins := (total % 3600) / 60
	var secs := total % 60
	if hours > 0:
		return "%d:%02d:%02d" % [hours, mins, secs]
	return "%02d:%02d" % [mins, secs]


static func now_unix_msec() -> int:
	return int(round(Time.get_unix_time_from_system() * 1000.0))


func set_send_callback(cb: Callable) -> void:
	_send_callback = cb


func reset_room_state() -> void:
	room_state = {}
	last_applied_revision = 0
	_last_applied_remote_url = ""
	suppress_outbound_until_ms = 0
	_pending_follower_video_sync = false
	_next_follower_sync_ms = 0
	_heartbeat_accum = 0.0
	local_media = {
		"url": "",
		"title": "",
		"hasVideo": false,
		"isLive": false,
		"playing": false,
		"currentTime": 0.0,
		"duration": 0.0,
		"playbackRate": 1.0,
	}
	room_state_changed.emit(room_state)
	local_media_changed.emit(local_media)


func is_local_controller() -> bool:
	var cid := int(room_state.get("controllerPlayerId", 0))
	return local_player_id > 0 and cid == local_player_id


func has_active_room_session() -> bool:
	return bool(room_state.get("active", false)) and not str(room_state.get("url", "")).strip_edges().is_empty()


func get_effective_url() -> String:
	var u := str(room_state.get("url", "")).strip_edges()
	if not u.is_empty():
		return u
	var lu := str(local_media.get("url", "")).strip_edges()
	return lu if not lu.is_empty() else DEFAULT_URL


func get_controller_label() -> String:
	var cid := int(room_state.get("controllerPlayerId", 0))
	if cid <= 0:
		return "暂无主控"
	if local_player_id > 0 and cid == local_player_id:
		return "我为主控"
	var cname := str(room_state.get("controllerName", "")).strip_edges()
	if cname.is_empty():
		cname = "Player #%d" % cid
	return "主控：%s" % cname


func set_local_volume_percent(percent: int) -> int:
	var stepped := step_volume_percent(percent)
	if stepped > 0:
		_pre_mute_volume_percent = stepped
	local_volume_percent = stepped
	local_volume_changed.emit(local_volume_percent, volume_percent_to_float(local_volume_percent))
	return local_volume_percent


func toggle_local_mute() -> int:
	if local_volume_percent > 0:
		_pre_mute_volume_percent = local_volume_percent
		return set_local_volume_percent(0)
	var restore := _pre_mute_volume_percent if _pre_mute_volume_percent > 0 else DEFAULT_VOLUME_PERCENT
	return set_local_volume_percent(restore)


func get_local_volume_float() -> float:
	return volume_percent_to_float(local_volume_percent)


func is_outbound_suppressed(now_ms: int = -1) -> bool:
	var t := now_ms if now_ms >= 0 else now_unix_msec()
	return t < suppress_outbound_until_ms


func apply_remote_state(state: Dictionary, now_ms: int = -1, force_sync: bool = false) -> Dictionary:
	var out := {
		"state_changed": false,
		"load_url": "",
		"set_playing": null,
		"seek_to": null,
	}
	if state.is_empty():
		return out

	var t := now_ms if now_ms >= 0 else now_unix_msec()
	var rev := int(state.get("revision", 0))
	if not force_sync and rev > 0 and rev < last_applied_revision:
		return out
	if rev > 0:
		last_applied_revision = rev

	var next_state := state.duplicate(true)
	if int(next_state.get("receivedAtMs", 0)) <= 0:
		next_state["receivedAtMs"] = t
	room_state = next_state
	out["state_changed"] = true
	room_state_changed.emit(room_state)

	if not is_panel_open and not force_sync:
		return out
	if not bool(room_state.get("active", false)):
		return out

	var is_ctrl := is_local_controller()
	if is_ctrl and not force_sync:
		return out

	var remote_url := str(room_state.get("url", "")).strip_edges()
	var local_url := str(local_media.get("url", "")).strip_edges()
	# Opening a new WebView must navigate even when the last instance reported the same URL.
	var already_loaded := urls_equivalent(remote_url, local_url) or urls_equivalent(remote_url, _last_applied_remote_url)
	if is_allowed_http_url(remote_url) and (force_sync or not already_loaded):
		out["load_url"] = remote_url
		_last_applied_remote_url = remote_url
		_pending_follower_video_sync = true
		suppress_outbound_until_ms = t + ECHO_SUPPRESS_MS
		return out
	if not remote_url.is_empty():
		_last_applied_remote_url = remote_url

	var follow := compute_follower_sync_directive(t, force_sync)
	out["set_playing"] = follow["set_playing"]
	out["seek_to"] = follow["seek_to"]
	return out


func compute_follower_sync_directive(now_ms: int = -1, force_sync: bool = false) -> Dictionary:
	var out := {
		"load_url": "",
		"set_playing": null,
		"seek_to": null,
	}
	if not is_panel_open and not force_sync:
		return out
	if room_state.is_empty() or not bool(room_state.get("active", false)):
		return out
	if is_local_controller() and not force_sync:
		return out

	var remote_url := str(room_state.get("url", "")).strip_edges()
	var local_url := str(local_media.get("url", "")).strip_edges()
	var url_matches := urls_equivalent(remote_url, local_url) or urls_equivalent(remote_url, _last_applied_remote_url)
	if not remote_url.is_empty() and not local_url.is_empty() and not url_matches:
		return out

	var has_video := bool(room_state.get("hasVideo", false)) or bool(local_media.get("hasVideo", false))
	var is_live := bool(room_state.get("isLive", false)) or bool(local_media.get("isLive", false))
	if not has_video or is_live:
		# Live streams strictly skip play/pause and seek sync.
		_pending_follower_video_sync = false
		return out

	var t := now_ms if now_ms >= 0 else now_unix_msec()
	if not force_sync and not _pending_follower_video_sync and t < _next_follower_sync_ms:
		return out

	var remote_playing := bool(room_state.get("playing", false))
	var local_playing := bool(local_media.get("playing", false))
	var did_sync := false
	if remote_playing != local_playing or force_sync or _pending_follower_video_sync:
		if remote_playing != local_playing or force_sync:
			out["set_playing"] = remote_playing
			did_sync = true

	var target_pos := compute_target_playback_position(room_state, t)
	var local_pos := float(local_media.get("currentTime", 0.0))
	if should_apply_drift_seek(local_pos, target_pos, false):
		out["seek_to"] = target_pos
		did_sync = true

	if bool(local_media.get("hasVideo", false)):
		_pending_follower_video_sync = false
	if did_sync:
		suppress_outbound_until_ms = t + ECHO_SUPPRESS_MS
		_next_follower_sync_ms = t + ECHO_SUPPRESS_MS
	return out


func handle_local_media_report(report: Dictionary, now_ms: int = -1) -> Dictionary:
	var prev_playing := bool(local_media.get("playing", false))
	var prev_pos := float(local_media.get("currentTime", 0.0))
	var prev_url := str(local_media.get("url", ""))
	var prev_has_video := bool(local_media.get("hasVideo", false))

	var u := str(report.get("url", prev_url))
	var title := str(report.get("title", local_media.get("title", "")))
	var has_video := bool(report.get("hasVideo", false))
	var is_live := bool(report.get("isLive", false))
	var playing := bool(report.get("playing", false))
	var cur_time := 0.0 if is_live else maxf(0.0, float(report.get("currentTime", 0.0)))
	var dur := 0.0 if is_live else maxf(0.0, float(report.get("duration", 0.0)))
	var rate := float(report.get("playbackRate", 1.0))
	if rate <= 0.0:
		rate = 1.0

	local_media = {
		"url": u,
		"title": title,
		"hasVideo": has_video,
		"isLive": is_live,
		"playing": playing,
		"currentTime": cur_time,
		"duration": dur,
		"playbackRate": rate,
	}
	local_media_changed.emit(local_media)

	var t := now_ms if now_ms >= 0 else now_unix_msec()
	var js_suppressed := bool(report.get("suppressed", false))
	if js_suppressed or is_outbound_suppressed(t):
		return {}

	# Only broadcast spontaneous page events if we are the current controller (or SPA navigation while controlling).
	if not is_local_controller():
		return {}

	if not u.is_empty() and not urls_equivalent(u, prev_url) and is_allowed_http_url(u):
		return build_navigate_payload(u, title)

	if has_video and not is_live:
		if prev_has_video and playing != prev_playing:
			return build_play_payload() if playing else build_pause_payload()
		if prev_has_video and absf(cur_time - prev_pos) >= DRIFT_SEEK_THRESHOLD_SEC * 1.5 and str(report.get("reason", "")) == "event":
			return build_seek_payload(cur_time)
	elif has_video != prev_has_video:
		return build_heartbeat_payload()

	return {}


func build_control_payload(action: String, overrides: Dictionary = {}) -> Dictionary:
	var is_live := bool(overrides.get("isLive", local_media.get("isLive", false)))
	var has_video := bool(overrides.get("hasVideo", local_media.get("hasVideo", false)))
	var payload: Dictionary = {
		"action": action,
		"url": str(overrides.get("url", get_effective_url())),
		"title": str(overrides.get("title", local_media.get("title", room_state.get("title", "")))),
		"hasVideo": has_video,
		"isLive": is_live,
		"playing": bool(overrides.get("playing", local_media.get("playing", false))),
		"positionSec": 0.0 if is_live else maxf(0.0, float(overrides.get("positionSec", local_media.get("currentTime", 0.0)))),
		"durationSec": 0.0 if is_live else maxf(0.0, float(overrides.get("durationSec", local_media.get("duration", 0.0)))),
		"playbackRate": float(overrides.get("playbackRate", local_media.get("playbackRate", 1.0))),
	}
	return payload


func build_take_control_payload() -> Dictionary:
	return build_control_payload("take_control")


func build_release_control_payload() -> Dictionary:
	return {"action": "release_control"}


func build_navigate_payload(url: String, title: String = "") -> Dictionary:
	var norm := normalize_input_url(url)
	if norm.is_empty():
		return {}
	return {
		"action": "navigate",
		"url": norm,
		"title": title,
		"hasVideo": false,
		"isLive": false,
		"playing": false,
		"positionSec": 0.0,
		"durationSec": 0.0,
		"playbackRate": 1.0,
	}


func build_play_payload() -> Dictionary:
	return build_control_payload("play", {"playing": true})


func build_pause_payload() -> Dictionary:
	if bool(local_media.get("isLive", false)):
		return {}
	return build_control_payload("pause", {"playing": false})


func build_seek_payload(sec: float) -> Dictionary:
	if bool(local_media.get("isLive", false)):
		return {}
	return build_control_payload("seek", {"positionSec": maxf(0.0, sec)})


func build_heartbeat_payload() -> Dictionary:
	return build_control_payload("heartbeat")


func build_close_payload() -> Dictionary:
	return {"action": "close"}


func send_control(payload: Dictionary) -> void:
	if payload.is_empty():
		return
	if _send_callback.is_valid():
		_send_callback.call(payload)


func on_panel_opened(claim_empty_room: bool = true) -> Dictionary:
	is_panel_open = true
	_heartbeat_accum = 0.0
	if has_active_room_session():
		# Sync immediately to existing room browser state (do not steal control unless user acts).
		return apply_remote_state(room_state, now_unix_msec(), true)
	# Recreating a panel on room entry must not overwrite the server snapshot.
	var start_url := DEFAULT_URL
	if claim_empty_room:
		send_control(build_navigate_payload(start_url))
	return {
		"state_changed": false,
		"load_url": start_url,
		"set_playing": null,
		"seek_to": null,
	}


func on_panel_closed() -> void:
	is_panel_open = false
	_last_applied_remote_url = ""
	_pending_follower_video_sync = false
	_heartbeat_accum = 0.0
	if is_local_controller():
		send_control(build_release_control_payload())


func tick_heartbeat(delta: float) -> bool:
	if not is_panel_open or not is_local_controller():
		_heartbeat_accum = 0.0
		return false
	if not bool(local_media.get("hasVideo", false)):
		_heartbeat_accum = 0.0
		return false
	_heartbeat_accum += maxf(0.0, delta)
	if _heartbeat_accum >= HEARTBEAT_INTERVAL_SEC:
		_heartbeat_accum = 0.0
		send_control(build_heartbeat_payload())
		return true
	return false
