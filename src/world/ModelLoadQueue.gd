extends Node

## GLTFDocument's extension list is process-wide. Run one import at a time,
## and only attach the resulting detached trees from the main thread.
signal progress(key: String, stage: String, percent: int)
signal changed

class Job:
	extends RefCounted
	signal finished(result: Dictionary)
	signal advanced(stage: String, percent: int)

	var key: String
	var title: String
	var work: Callable
	var cancelled := false
	var result: Dictionary

	func run() -> void:
		result = work.call(advanced.emit)

	func discard() -> void:
		var root: Node = result.get("root")
		if is_instance_valid(root):
			root.free()


var _pending: Array[Job] = []
var _active: Job
var _thread := Thread.new()
var _closing := false
var message := ""
var percent := 0


func submit(key: String, title: String, work: Callable) -> Dictionary:
	if _closing:
		return {"ok": false, "cancelled": true}
	cancel(key)
	var job := Job.new()
	job.key = key
	job.title = title
	job.work = work
	if key == "world":
		_pending.push_front(job)
	else:
		_pending.append(job)
	_refresh_waiting()
	set_process(true)
	return await job.finished


func cancel(key: String) -> void:
	if _active != null and _active.key == key and not _active.cancelled:
		_active.cancelled = true
		_active.finished.emit({"ok": false, "cancelled": true})
	for job in _pending.duplicate():
		if job.key == key:
			_pending.erase(job)
			job.finished.emit({"ok": false, "cancelled": true})
	_refresh_waiting()


func _refresh_waiting() -> void:
	if _active != null and not _active.cancelled:
		return
	var next := "" if _pending.is_empty() else _pending[0].title + " · 等待加载"
	if message != next:
		message = next
		percent = -1
		changed.emit()


func _show_stage(stage: String, value: int, job_id: int) -> void:
	if _active == null or _active.get_instance_id() != job_id or _active.cancelled:
		return
	message = _active.title + " · " + stage
	percent = value
	progress.emit(_active.key, stage, value)
	changed.emit()


func _process(_delta: float) -> void:
	if _active != null:
		if _thread.is_alive():
			return
		_thread.wait_to_finish()
		var done := _active
		_active = null
		if done.cancelled:
			done.discard()
		else:
			done.finished.emit(done.result)
		_refresh_waiting()
		# Leave a frame for the new scene to enter the tree before the next import.
		return
	if _pending.is_empty():
		set_process(false)
		return
	_active = _pending.pop_front()
	_active.advanced.connect(_show_stage.bind(_active.get_instance_id()), CONNECT_DEFERRED)
	_show_stage("准备资源", 2, _active.get_instance_id())
	var err := _thread.start(_active.run)
	if err != OK:
		var failed := _active
		_active = null
		failed.finished.emit({"ok": false, "error": err})
		_refresh_waiting()


func shutdown() -> void:
	_closing = true
	for job in _pending:
		job.finished.emit({"ok": false, "cancelled": true})
	_pending.clear()
	if _active != null:
		cancel(_active.key)
	# An import can request shaders and GPU resources. Keep processing frames
	# until it finishes, before SceneTree.quit tears down the rendering server.
	while _thread.is_alive():
		await get_tree().process_frame


func _exit_tree() -> void:
	# Also handle a world node being removed without an application quit.
	if _thread.is_started():
		# No further frames are guaranteed during shutdown. GLTF imports can
		# still need a render-server response before the worker can finish.
		while _thread.is_alive():
			RenderingServer.force_sync()
			OS.delay_msec(1)
		_thread.wait_to_finish()
		_active.discard()
		if not _active.cancelled:
			_active.finished.emit({"ok": false, "cancelled": true})
		_active = null
