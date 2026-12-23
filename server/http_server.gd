extends RefCounted

# Minimal HTTP/1.1 server: polls a TCPServer without blocking and handles one request per connection (Connection: close).
# Slow clients cannot exhaust it: header and body sizes, read time, stalled writes, total connections and connections per IP are
# limited. Transfer-Encoding bodies get 501, which avoids request smuggling. Large files (.wasm / .pck) are streamed from disk
# in chunks, neither loaded into memory nor blocking the main loop.

const ClientIp := preload("res://server/client_ip.gd")

const MAX_HEADER_BYTES := 8192
const MAX_BODY_BYTES := 16384
const MAX_CLOUD_BODY_BYTES := 2100000
const MAX_CLOUD_CONNECTIONS := 8
const READ_CHUNK := 16384
const FILE_CHUNK := 65536
const WRITE_BUDGET_PER_POLL := 262144
const STATUS_TEXT := {
	200: "OK", 201: "Created", 204: "No Content", 400: "Bad Request", 401: "Unauthorized",
	404: "Not Found", 405: "Method Not Allowed", 408: "Request Timeout", 409: "Conflict",
	410: "Gone", 413: "Content Too Large", 429: "Too Many Requests",
	431: "Request Header Fields Too Large", 500: "Internal Server Error", 501: "Not Implemented",
	503: "Service Unavailable",
}

# Limits the caller (tests) may adjust.
var request_timeout: float = 10.0
var write_idle_timeout: float = 30.0
var max_connections: int = 256
var max_connections_per_ip: int = 32  # not applied to trusted proxies (loopback / trusted_proxies)
# Client IP detection (server/client_ip.gd), configured by game_server.
var trusted_header: String = ""
var trusted_proxies: Array[String] = []

# handler: an object with
# handle_request(req: Dictionary) -> Dictionary (response)
# error_response(status: int, code: String, message: String) -> Dictionary
# on_request_logged(req: Dictionary, status: int, ms: float) -> void
var handler = null
var _server: TCPServer = TCPServer.new()
var _conns: Array = []
var port: int = 0


class Conn:
	extends RefCounted
	var tcp: StreamPeerTCP
	var peer_ip: String = ""
	var started: float = 0.0
	var last_progress: float = 0.0
	var buf: PackedByteArray = PackedByteArray()
	var scan_from: int = 0
	var header_end: int = -1  # index where "\r\n\r\n" starts
	var content_length: int = 0
	var request: Dictionary = {}
	var responding: bool = false
	var out: PackedByteArray = PackedByteArray()
	var out_pos: int = 0
	var file: FileAccess = null
	var file_left: int = 0
	var closed: bool = false
	var deferred: Callable = Callable()  # asynchronous response (e.g. drain verification): called every frame, {} = not finished


func start(p_port: int, bind_address: String) -> Error:
	port = p_port
	return _server.listen(p_port, bind_address)


func stop() -> void:
	for c in _conns:
		_close(c)
	_conns.clear()
	_server.stop()


func connection_count() -> int:
	return _conns.size()


func poll(now: float) -> void:
	while _server.is_connection_available():
		var tcp := _server.take_connection()
		if tcp == null:
			break
		var ip := tcp.get_connected_host()
		if _conns.size() >= max_connections or (not ClientIp.is_trusted_peer(ip, trusted_proxies) and _count_ip(ip) >= max_connections_per_ip):
			tcp.disconnect_from_host()
			continue
		var c := Conn.new()
		c.tcp = tcp
		c.peer_ip = ip
		c.started = now
		c.last_progress = now
		_conns.append(c)
	for c in _conns.duplicate():
		_poll_conn(c, now)
	_conns = _conns.filter(func(x): return not x.closed)


func _poll_conn(c: Conn, now: float) -> void:
	c.tcp.poll()
	if c.tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_close(c)
		return
	if c.responding:
		_pump_write(c, now)
		return
	if c.deferred.is_valid():
		var out: Dictionary = c.deferred.call(now)
		if not out.is_empty():
			c.deferred = Callable()
			_start_response(c, out, now)
		return
	var avail := c.tcp.get_available_bytes()
	if avail > 0:
		var body_limit := MAX_CLOUD_BODY_BYTES if c.header_end >= 0 and str(c.request.get("target", "")).begins_with("/api/saves/") else MAX_BODY_BYTES
		var room := MAX_HEADER_BYTES + body_limit + 4 - c.buf.size()
		if room > 0:
			var res: Array = c.tcp.get_partial_data(mini(mini(avail, READ_CHUNK), room))
			var err: int = res[0]
			if err != OK:
				_close(c)
				return
			var data: PackedByteArray = res[1]
			c.buf.append_array(data)
	var read_timeout := 40.0 if c.header_end >= 0 and str(c.request.get("target", "")).begins_with("/api/saves/") else request_timeout
	if now - c.started > read_timeout:
		_respond_error(c, 408, "request_timeout", "Request not received in time.", now)
		return
	if c.header_end < 0:
		c.header_end = _find_header_end(c)
		if c.header_end < 0:
			if c.buf.size() > MAX_HEADER_BYTES:
				_respond_error(c, 431, "headers_too_large", "Request headers too large.", now)
			return
		if c.header_end > MAX_HEADER_BYTES:
			_respond_error(c, 431, "headers_too_large", "Request headers too large.", now)
			return
		var parse_err := _parse_head(c)
		if parse_err != 0:
			var codes := {400: "bad_request", 413: "payload_too_large", 429: "rate_limited", 501: "not_implemented"}
			_respond_error(c, parse_err, str(codes.get(parse_err, "bad_request")), "Malformed or unsupported request.", now)
			return
	var body_start := c.header_end + 4
	if c.buf.size() - body_start < c.content_length:
		return
	c.request["body"] = c.buf.slice(body_start, body_start + c.content_length)
	var resp: Dictionary = {}
	resp = handler.handle_request(c.request)
	var d: Variant = resp.get("deferred", null)
	if d is Callable:
		c.deferred = d
		return
	_start_response(c, resp, now)


# Finds CRLFCRLF in the buffer.
func _find_header_end(c: Conn) -> int:
	var b := c.buf
	var i := maxi(0, c.scan_from)
	var n := b.size()
	while i + 3 < n:
		if b[i] == 13 and b[i + 1] == 10 and b[i + 2] == 13 and b[i + 3] == 10:
			return i
		i += 1
	c.scan_from = maxi(0, n - 3)
	return -1


# Parses the request line and headers. Returns 0, or an HTTP status on failure.
func _parse_head(c: Conn) -> int:
	var head := c.buf.slice(0, c.header_end).get_string_from_ascii()
	var lines := head.split("\r\n")
	if lines.is_empty():
		return 400
	var parts := lines[0].split(" ")
	if parts.size() != 3:
		return 400
	var method := parts[0]
	var target := parts[1]
	var version := parts[2]
	if not version.begins_with("HTTP/1."):
		return 400
	if method.is_empty() or method.length() > 16 or method != method.to_upper():
		return 400
	if not target.begins_with("/") or target.length() > 2048:
		return 400
	if target.begins_with("/api/saves/"):
		var cloud_count := 0
		for other in _conns:
			if other != c and str(other.request.get("target", "")).begins_with("/api/saves/") and not other.closed:
				cloud_count += 1
		if cloud_count >= MAX_CLOUD_CONNECTIONS:
			return 429
	var headers := {}
	for i in range(1, lines.size()):
		var line := lines[i]
		if line.is_empty():
			continue
		if line.begins_with(" ") or line.begins_with("\t"):
			return 400  # folded headers are not accepted
		var colon := line.find(":")
		if colon <= 0:
			return 400
		var name := line.substr(0, colon).strip_edges().to_lower()
		var value := line.substr(colon + 1).strip_edges()
		if name.contains(" "):
			return 400
		if name == "content-length" and headers.has(name) and str(headers[name]) != value:
			return 400
		headers[name] = value
	if headers.has("transfer-encoding"):
		return 501
	var length := 0
	if headers.has("content-length"):
		var cl := str(headers["content-length"])
		if cl.is_empty() or not cl.is_valid_int() or cl.begins_with("-") or cl.begins_with("+"):
			return 400
		length = cl.to_int()
		var body_limit := MAX_CLOUD_BODY_BYTES if target.begins_with("/api/saves/") else MAX_BODY_BYTES
		if length > body_limit:
			return 413
	c.content_length = length
	c.request = {
		"method": method, "target": target, "headers": headers,
		"peer_ip": c.peer_ip, "ip": ClientIp.effective(c.peer_ip, headers, trusted_header, trusted_proxies),
		"started": c.started,
	}
	return 0


func _count_ip(ip: String) -> int:
	var n := 0
	for c in _conns:
		if c.peer_ip == ip:
			n += 1
	return n


func _respond_error(c: Conn, status: int, code: String, message: String, now: float) -> void:
	if c.request.is_empty():
		c.request = {"method": "", "target": "", "headers": {}, "peer_ip": c.peer_ip, "ip": c.peer_ip, "started": c.started}
	_start_response(c, handler.error_response(status, code, message), now)


# resp: {status, headers: Dictionary, body: PackedByteArray} or {status, headers, file_path, file_size}.
func _start_response(c: Conn, resp: Dictionary, now: float) -> void:
	var status := int(resp.get("status", 500))
	var headers: Dictionary = resp.get("headers", {})
	var is_head := str(c.request.get("method", "")) == "HEAD"
	var body: PackedByteArray = PackedByteArray()
	var length := 0
	if resp.has("file_path"):
		c.file = FileAccess.open(str(resp["file_path"]), FileAccess.READ)
		if c.file == null:
			resp = handler.error_response(404, "not_found", "Not found.")
			status = 404
			headers = resp.get("headers", {})
		else:
			length = int(c.file.get_length())
			c.file_left = 0 if is_head else length
	if not resp.has("file_path") or c.file == null:
		body = resp.get("body", PackedByteArray())
		length = body.size()
	var head := "HTTP/1.1 %d %s\r\n" % [status, str(STATUS_TEXT.get(status, "Status"))]
	for k in headers:
		head += "%s: %s\r\n" % [str(k), str(headers[k])]
	head += "Content-Length: %d\r\nConnection: close\r\n\r\n" % length
	c.out = head.to_utf8_buffer()
	if not is_head and c.file == null:
		c.out.append_array(body)
	c.out_pos = 0
	c.responding = true
	c.last_progress = now
	handler.on_request_logged(c.request, status, (now - c.started) * 1000.0)
	_pump_write(c, now)


func _pump_write(c: Conn, now: float) -> void:
	var budget := WRITE_BUDGET_PER_POLL
	while budget > 0:
		if c.out_pos >= c.out.size():
			if c.file != null and c.file_left > 0:
				c.out = c.file.get_buffer(mini(FILE_CHUNK, c.file_left))
				c.out_pos = 0
				if c.out.is_empty():
					_close(c)
					return
				c.file_left -= c.out.size()
			else:
				# Everything is handed to the kernel: close normally (FIN) and let it send the rest.
				_close(c)
				return
		var chunk: PackedByteArray = c.out if c.out_pos == 0 else c.out.slice(c.out_pos)
		var res: Array = c.tcp.put_partial_data(chunk)
		var err: int = res[0]
		var sent: int = res[1]
		if err != OK:
			_close(c)
			return
		if sent <= 0:
			break
		c.out_pos += sent
		budget -= sent
		c.last_progress = now
	if now - c.last_progress > write_idle_timeout:
		_close(c)


func _close(c: Conn) -> void:
	if c.closed:
		return
	c.closed = true
	if c.file != null:
		c.file.close()
		c.file = null
	if c.tcp != null:
		c.tcp.disconnect_from_host()
