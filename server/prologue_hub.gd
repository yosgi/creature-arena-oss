extends RefCounted

# One lazy worker shared by all adventure rooms. Only this server assigns peer IDs.
# Keep the normal battle protocol and its admission path separate.
var _worker: Dictionary = {}
var _peers: Dictionary = {}
var _serial := 0
var _buffer := ""
var _pending: Array[PackedByteArray] = []
var _retry_after := 0
var active_matches := 0


func _start() -> bool:
	if not _worker.is_empty():
		return true
	if Time.get_ticks_msec() < _retry_after:
		return false
	_retry_after = Time.get_ticks_msec() + 3000
	var path := ProjectSettings.globalize_path("res://adventure/server/worker.py")
	var args := PackedStringArray(["-u", "-B", path, OS.get_executable_path(), OS.get_user_data_dir().path_join("prologue")])
	_worker = OS.execute_with_pipe("python3", args, false)
	return _worker.has("stdio")


func forward(c, payload: PackedByteArray, draining: bool) -> void:
	if payload.size() > 1024 or _pending.size() >= 512:
		c.close_with(1008, "prologue_limit")
		return
	if c.story_id == 0:
		if not _start():
			c.close_with(1011, "prologue_unavailable")
			return
		_serial += 1
		c.story_id = _serial
		_peers[_serial] = c
		# A proxy that does not name the player is no address of a player: the limits per address are off then.
		var ip: String = "" if c.ip_exempt else c.ip
		_enqueue({"id": _serial, "hello": payload.get_string_from_ascii(), "ip": ip, "draining": draining})
	elif c.authed:
		_enqueue({"id": c.story_id, "message": payload.get_string_from_ascii()})
	else:
		c.close_with(1008, "pending")


func detach(c) -> void:
	if _peers.erase(c.story_id):
		_enqueue({"id": c.story_id})
	c.story_id = 0


func _enqueue(packet: Dictionary) -> void:
	_pending.append((JSON.stringify(packet) + "\n").to_ascii_buffer())


func _dispatch(line: String) -> void:
	var parts := line.split(" ", true, 2)
	if parts.size() != 3:
		return
	var id := parts[0].to_int()
	if id == 0 and parts[1] == "matches":
		active_matches = parts[2].to_int()
		return
	var c = _peers.get(id)
	if c == null or c.closing:
		return
	match parts[1]:
		"close":
			c.close_with(parts[2].to_int(), "prologue_closed")
		"auth", "send":
			if parts[1] == "auth":
				c.authed = true
				c.seat = "prologue"
			c.send_text(parts[2].to_ascii_buffer())


func poll() -> void:
	if _worker.is_empty():
		return
	if not OS.is_process_running(_worker.pid):
		stop()
		return
	var stream: FileAccess = _worker.stdio
	# Messages fit in PIPE_BUF. Retry next poll if the nonblocking pipe is full.
	while not _pending.is_empty():
		if not stream.store_buffer(_pending[0]):
			break
		_pending.pop_front()
	for i in 16:
		var bytes := stream.get_buffer(65536)
		if bytes.is_empty():
			break
		_buffer += bytes.get_string_from_ascii()
		var lines := _buffer.split("\n")
		_buffer = lines[-1]
		for j in lines.size() - 1:
			_dispatch(lines[j])
		if _buffer.length() > 1048576:
			stop()
			return
	if not _worker.stderr.get_buffer(4096).is_empty():
		# Worker diagnostics must not log user input or seat credentials.
		printerr("Prologue worker reported an error.")


func stop() -> void:
	for c in _peers.values():
		c.close_with(1011, "prologue_unavailable")
	_peers.clear()
	_pending.clear()
	_buffer = ""
	active_matches = 0
	if not _worker.is_empty():
		_worker.stdio.close()
		_worker.stderr.close()
		_worker.clear()
