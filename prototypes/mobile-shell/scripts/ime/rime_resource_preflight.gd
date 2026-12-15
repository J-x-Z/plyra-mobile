# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## A disposable file-verification job. It never touches the SceneTree, a field,
## GDExtensionManager, ClassDB, or Rime. Cancellation revokes publication even
## when a filesystem read has already started; a read is bounded to 64 KiB.
const CHUNK_BYTES := 65536
var _mutex := Mutex.new()
var _canceled := false
var _result: Dictionary = {}
var _entries: Array = []
var _task: int = -1
var _done := false
var _keepalive: RefCounted

func _init(entries: Array = []) -> void:
	_entries = entries.duplicate(true)

func start() -> bool:
	if OS.get_thread_caller_id() != OS.get_main_thread_id() or _task >= 0: return false
	# A method Callable does not retain its RefCounted target. Cancellation may
	# release the engine's last reference while the worker is still reading.
	_keepalive = self
	# A focused keyboard is waiting for this one cancellable, bounded job.
	# Leaving it in the background pool delays the first printable key.
	_task = WorkerThreadPool.add_task(_execute, true, "Plyra Rime resource verification")
	if _task < 0: _keepalive = null
	return _task >= 0

func _execute() -> void:
	run()
	_mutex.lock()
	_done = true
	_mutex.unlock()
	# The queued callable owns this disposable job after the engine revokes it.
	# It reaps only a completed task; no UI/shutdown wait on a live file read.
	_reap.call_deferred()

func completed() -> bool:
	_mutex.lock()
	var value := _done
	_mutex.unlock()
	return value

func _reap() -> void:
	if _task < 0: return
	if WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_keepalive = null
	else:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null: tree.process_frame.connect(_reap, CONNECT_ONE_SHOT)

func cancel() -> void:
	_mutex.lock()
	_canceled = true
	_result = {}
	_mutex.unlock()

func canceled() -> bool:
	_mutex.lock()
	var value := _canceled
	_mutex.unlock()
	return value

func result() -> Dictionary:
	_mutex.lock()
	var value := _result.duplicate(true)
	_mutex.unlock()
	return value

func run() -> void:
	var started := Time.get_ticks_usec()
	var checked: Array = []
	var bytes_read := 0
	for entry: Dictionary in _entries:
		if canceled(): return
		var verified := _verify(entry)
		if not verified.get("accepted", false):
			_publish({"accepted": false, "reason": str(verified.get("reason", "resource_mismatch"))})
			return
		checked.append(verified.stamp)
		bytes_read += int(entry.bytes)
	_publish({"accepted": true, "stamps": checked, "bytes": bytes_read,
		"worker_us": Time.get_ticks_usec() - started,
		"worker_thread": OS.get_thread_caller_id()})

func _publish(value: Dictionary) -> void:
	_mutex.lock()
	if not _canceled: _result = value
	_mutex.unlock()

static func safe_absolute(path: String) -> bool:
	if not path.is_absolute_path() or path.simplify_path() != path or path.contains("\\"): return false
	var cursor := "/"
	for part: String in path.substr(1).split("/", false):
		var parent := DirAccess.open(cursor)
		if parent == null or parent.is_link(part): return false
		cursor = cursor.path_join(part)
	return true

static func stamp(path: String) -> Dictionary:
	# No DirAccess on the worker: its Unix open/change_dir implementation
	# temporarily changes process cwd. The owning engine validates every
	# ancestor on main before dispatch and again before accepting these stamps.
	if not path.is_absolute_path() or path.simplify_path() != path or path.contains("\\"): return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return {}
	var length := file.get_length()
	file.close()
	return {"path": path, "bytes": length, "modified": FileAccess.get_modified_time(path),
		"permissions": FileAccess.get_unix_permissions(path)}

static func still_current(stamps: Array) -> bool:
	# Pins were checked by the worker. Recheck ancestry and observable file
	# identity before activation, without reading the multi-megabyte files again.
	# This does not claim protection against a concurrent rewrite
	# preserving size/mtime (the former synchronous loader did not provide that).
	for previous: Dictionary in stamps:
		var path: String = str(previous.get("path", ""))
		if not safe_absolute(path) or stamp(path) != previous: return false
	return true

static func _elf(header: PackedByteArray, architecture: String) -> bool:
	if header.size() != 64 or architecture not in ["arm64", "x86_64"]: return false
	if header.slice(0, 7) != PackedByteArray([127, 69, 76, 70, 2, 1, 1]): return false
	if header[16] != 3 or header[17] != 0 or header[20] != 1 or header[21] != 0 or header[22] != 0 or header[23] != 0 or header[52] != 64 or header[53] != 0: return false
	return (int(header[18]) | (int(header[19]) << 8)) == (183 if architecture == "arm64" else 62)

func _verify(entry: Dictionary) -> Dictionary:
	var path: String = entry.get("path", "")
	var before := stamp(path)
	if before.is_empty() or before.bytes != int(entry.get("bytes", -1)): return {"accepted": false, "reason": "resource_length_or_path"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return {"accepted": false, "reason": "resource_open"}
	var architecture: String = entry.get("architecture", "")
	if not architecture.is_empty():
		if not _elf(file.get_buffer(64), architecture):
			file.close()
			return {"accepted": false, "reason": "resource_elf"}
		file.seek(0)
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK:
		file.close()
		return {"accepted": false, "reason": "resource_hash"}
	var remaining: int = int(entry.bytes)
	while remaining > 0:
		if canceled():
			file.close()
			return {"accepted": false, "reason": "canceled"}
		var chunk := file.get_buffer(mini(CHUNK_BYTES, remaining))
		if chunk.is_empty() or hash.update(chunk) != OK:
			file.close()
			return {"accepted": false, "reason": "resource_read"}
		remaining -= chunk.size()
	var valid: bool = file.get_length() == int(entry.bytes) and file.get_error() == OK and hash.finish().hex_encode() == str(entry.get("sha256", ""))
	file.close()
	if not valid or stamp(path) != before: return {"accepted": false, "reason": "resource_hash_or_changed"}
	return {"accepted": true, "stamp": before}
