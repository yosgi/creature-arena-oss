extends RefCounted

# WebSocket battle connections on their own port, implementing the server subset of RFC 6455 (HTTP Upgrade and framing).
# WebSocketPeer.accept_stream is not used because it hides the handshake headers, so connections could not be limited by the
# client IP that a reverse proxy forwards, and because it prints engine errors when its buffer is full.
# Limits (data/server_config.json, docs/server_runbook.md):
# - max_ws_connections in total, max_pending_ws before authentication and max_ws_per_ip per client IP. When full, the oldest
# unauthenticated connection is evicted (closing ones first); authenticated ones never are, so a valid hello or reconnect
# can always get in. The IP counts from accept, or from the parsed handshake behind a trusted proxy.
# - Handshake and hello each have a deadline.
# - Frames are limited before decoding: at most ws_preauth_max_frames before authentication, then a disconnect above
# max_messages_per_second x 5. Complete messages also pass the seat's soft limit (Room.admit_message); dropped ones are
# neither unmasked nor parsed.
# - Messages go through Wire.parse_json_object, Serde and WsSchema. A failure counts as bad_message: an error and a close before
# authentication, an ack or error from Room afterwards.
# - A message may have 16 KB (else close code 1009). A send backlog of 1 MB counts as a disconnect, and the client may reconnect.
# - An authenticated connection without any incoming frame for ws_idle_timeout counts as lost (clients ping every 5 s).
# - Abuse logs (rejections, evictions, bad frames, failed logins) are limited to 10 lines per event in 10 seconds; the rest is
# summed up in one log_suppressed line.

const Serde := preload("res://scripts/net/serde.gd")
const Wire := preload("res://server/wire.gd")
const WsSchema := preload("res://server/ws_schema.gd")
const ClientIp := preload("res://server/client_ip.gd")

const MAX_MESSAGE_BYTES := 16384
const MAX_HANDSHAKE_BYTES := 8192
const MAX_FRAME_HEADER := 14
const READ_BUDGET := 32768
const FRAMES_PER_POLL := 64
# After sending a close frame, read at most this many frames while waiting for the peer's, then disconnect.
const CLOSING_FRAME_BUDGET := 64
const CLOSE_LINGER := 2.0
const DRAIN_TIMEOUT := 1.0
# Delay between the last error or ack and the close. A native WebSocketPeer drops unread messages if the close handshake completes
# within the same poll, so the client would miss them. Incoming messages are ignored during the delay.
const CLOSE_DELAY := 0.25
const CLOSE_GOING_AWAY := 1001
const CLOSE_PROTOCOL := 1002
const CLOSE_POLICY := 1008
const CLOSE_TOO_BIG := 1009
const CLOSE_INTERNAL := 1011
const MAX_OUTBOUND_BUFFERED := 1 << 20
const RATE_HARD_FACTOR := 5
const WS_GUID := "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
const ABUSE_LOG_WINDOW := 10.0
const ABUSE_LOG_MAX := 10

enum { PH_HANDSHAKE, PH_OPEN, PH_DRAIN, PH_DEAD }

var max_connections: int = 512
var max_pending: int = 64
var max_per_ip: int = 8
var hello_timeout: float = 3.0  # TCP accept -> finished Upgrade handshake; stops idle connections from holding slots
var auth_timeout: float = 10.0  # handshake -> hello; generous because a browser's main loop may stall briefly
var preauth_max_frames: int = 4
var idle_timeout: float = 30.0
var max_messages_per_second: int = 20
var trusted_header: String = ""
var trusted_proxies: Array[String] = []

var config: Dictionary = {}
var log = null
var manager = null
var port: int = 0
# Counters for tests and monitoring.
var stats := {"evicted": 0, "rejected": 0, "preauth_flood": 0, "bad_handshake": 0, "protocol_error": 0, "hello_timeout": 0}
var _server: TCPServer = TCPServer.new()
const RoomManager = preload("res://server/room_manager.gd")
var _prologue = preload("res://server/prologue_hub.gd").new()
var _conns: Array = []
var _log_windows: Dictionary = {}
var _last_sweep: float = 0.0
var _warned_no_ip_header: bool = false


class WsConn:
	extends RefCounted
	const SerdeRef := preload("res://scripts/net/serde.gd")
	const OUT_LIMIT := 1 << 20
	var tcp: StreamPeerTCP
	var peer_ip: String = ""
	var ip: String = ""
	var ip_known: bool = false
	var ip_exempt: bool = false  # a trusted proxy sent no client IP: only the total and pending limits apply
	var opened_at: float = 0.0
	var upgraded_at: float = -1.0  # when the handshake finished; -1 = not yet
	var last_rx: float = 0.0
	var phase: int = 0
	var inbuf: PackedByteArray = PackedByteArray()
	var outbuf: PackedByteArray = PackedByteArray()
	var out_pos: int = 0
	var story_id: int = 0
	var authed: bool = false
	var room = null
	var seat: String = ""
	var closing: bool = false
	var close_code: int = 1000
	var close_reason: String = ""
	var close_at: float = -1.0  # when to send the close frame; -1 = not scheduled
	var close_sent: bool = false
	var closing_since: float = -1.0
	var closing_frames: int = 0
	var peer_close_code: int = 0
	var send_failed: bool = false
	var dead: bool = false
	var drain_deadline: float = 0.0
	var frag_opcode: int = -1
	var frag_buf: PackedByteArray = PackedByteArray()
	var rate_window_start: float = -1.0
	var rate_count: int = 0
	var preauth_frames: int = 0

	func buffered() -> int:
		return outbuf.size() - out_pos

	func is_open() -> bool:
		return phase == 1 and not dead

	func send(msg: Dictionary) -> void:
		send_text(SerdeRef.to_json(msg).to_utf8_buffer())

	func send_text(payload: PackedByteArray) -> void:
		if closing or dead or phase != 1:
			return
		var frame := frame_bytes(0x1, payload)
		if buffered() + frame.size() > OUT_LIMIT:
			send_failed = true
			return
		outbuf.append_array(frame)

	# Marks the connection as closing: nothing more is sent or handled, and the close frame follows after CLOSE_DELAY.
	func close_with(code: int, reason: String) -> void:
		if closing or dead:
			return
		closing = true
		close_code = code
		close_reason = reason

	# Control frames are small and exempt from the backlog limit.
	func queue_control(opcode: int, payload: PackedByteArray) -> void:
		outbuf.append_array(frame_bytes(opcode, payload))

	static func frame_bytes(opcode: int, payload: PackedByteArray) -> PackedByteArray:
		var n := payload.size()
		var out := PackedByteArray()
		out.append(0x80 | opcode)
		if n < 126:
			out.append(n)
		elif n < 65536:
			out.append(126)
			out.append((n >> 8) & 0xff)
			out.append(n & 0xff)
		else:
			out.append(127)
			for i in range(7, -1, -1):
				out.append((n >> (8 * i)) & 0xff)
		out.append_array(payload)
		return out

	static func close_payload(code: int, reason: String) -> PackedByteArray:
		var p := PackedByteArray([(code >> 8) & 0xff, code & 0xff])
		var r := reason.to_utf8_buffer()
		if r.size() > 123:
			r = r.slice(0, 123)
		p.append_array(r)
		return p


func _init(p_config: Dictionary, p_log, p_manager) -> void:
	config = p_config
	log = p_log
	manager = p_manager
	max_connections = maxi(1, int(config.get("max_ws_connections", 512)))
	max_pending = maxi(1, int(config.get("max_pending_ws", 64)))
	max_per_ip = maxi(1, int(config.get("max_ws_per_ip", 8)))
	hello_timeout = maxf(0.1, float(config.get("ws_hello_timeout", 3.0)))
	auth_timeout = maxf(0.1, float(config.get("ws_auth_timeout", 10.0)))
	preauth_max_frames = maxi(1, int(config.get("ws_preauth_max_frames", 4)))
	idle_timeout = float(config.get("ws_idle_timeout", 30.0))
	max_messages_per_second = maxi(1, int(config.get("max_messages_per_second", 20)))
	trusted_header = str(config.get("trusted_client_ip_header", ""))
	trusted_proxies = ClientIp.parse_list(str(config.get("trusted_proxies", "")))


func start(p_port: int, bind_address: String) -> Error:
	port = p_port
	return _server.listen(p_port, bind_address)


func stop() -> void:
	for c in _conns:
		var conn: WsConn = c
		if conn.dead:
			continue
		if conn.phase == PH_OPEN and not conn.close_sent:
			conn.queue_control(0x8, WsConn.close_payload(CLOSE_GOING_AWAY, "server_shutdown"))
			conn.close_sent = true
		_flush_out(conn)
		conn.tcp.disconnect_from_host()
		conn.dead = true
		conn.phase = PH_DEAD
	_prologue.stop()
	_conns.clear()
	_server.stop()


func connection_count() -> int:
	return _conns.size()


# Connections without authentication: in the handshake, waiting for hello, or closing before it.
func pending_count() -> int:
	var n := 0
	for c in _conns:
		var conn: WsConn = c
		if not conn.dead and not conn.authed:
			n += 1
	return n


func authed_count() -> int:
	var n := 0
	for c in _conns:
		var conn: WsConn = c
		if not conn.dead and conn.authed:
			n += 1
	return n


func poll(now: float) -> void:
	_prologue.poll()
	if manager is RoomManager:
		manager.prologue_matches = _prologue.active_matches
	_accept(now)
	for c in _conns.duplicate():
		var conn: WsConn = c
		if not conn.dead:
			_poll_conn(conn, now)
	_conns = _conns.filter(func(x): return not x.dead)
	if now - _last_sweep >= 1.0:
		_last_sweep = now
		_sweep_log_windows(now)


# Call at the end of each frame, after the rooms advanced: writes queued output now instead of one frame later.
func flush(now: float) -> void:
	for c in _conns:
		var conn: WsConn = c
		if not conn.dead:
			_flush_out(conn, now)


# ---------------------------------------------------------------- accepting and quotas

func _accept(now: float) -> void:
	while _server.is_connection_available():
		var tcp := _server.take_connection()
		if tcp == null:
			break
		var peer_ip := tcp.get_connected_host()
		var trusted := ClientIp.is_trusted_peer(peer_ip, trusted_proxies)
		if pending_count() >= max_pending or _live_count() >= max_connections:
			if not _evict_pending("", null, now):
				_reject(tcp, peer_ip, "capacity", now)
				continue
		if not trusted and _count_ip(peer_ip, null) >= max_per_ip:
			if not _evict_pending(peer_ip, null, now):
				_reject(tcp, peer_ip, "per_ip_limit", now)
				continue
		tcp.set_no_delay(true)
		var c := WsConn.new()
		c.tcp = tcp
		c.peer_ip = peer_ip
		c.ip = "" if trusted else peer_ip
		c.ip_known = not trusted
		c.opened_at = now
		c.last_rx = now
		c.phase = PH_HANDSHAKE
		_conns.append(c)


func _live_count() -> int:
	var n := 0
	for c in _conns:
		var conn: WsConn = c
		if not conn.dead:
			n += 1
	return n


func _count_ip(ip: String, exclude) -> int:
	var n := 0
	for c in _conns:
		var conn: WsConn = c
		if conn != exclude and not conn.dead and conn.ip_known and not conn.ip_exempt and conn.ip == ip:
			n += 1
	return n


# Evicts one unauthenticated connection (ip = "": any IP). Closing or rejected ones first, then unfinished handshakes, then those
# waiting for hello; the oldest within each group. Returns true if one was evicted.
func _evict_pending(ip: String, exclude, now: float) -> bool:
	var victim: WsConn = null
	var victim_rank := 0
	for c in _conns:
		var conn: WsConn = c
		if conn == exclude or conn.dead or conn.authed:
			continue
		if not ip.is_empty() and not (conn.ip_known and not conn.ip_exempt and conn.ip == ip):
			continue
		var rank := 2 if (conn.closing or conn.phase == PH_DRAIN) else (1 if conn.upgraded_at < 0.0 else 0)
		if victim == null or rank > victim_rank or (rank == victim_rank and conn.opened_at < victim.opened_at):
			victim = conn
			victim_rank = rank
	if victim == null:
		return false
	stats["evicted"] += 1
	_abuse_log("ws_evicted", "", {"ip": victim.ip, "reason": "per_ip_limit" if not ip.is_empty() else "pending_limit"}, now)
	_kill(victim, now, "evicted")
	return true


func _reject(tcp: StreamPeerTCP, ip: String, why: String, now: float) -> void:
	stats["rejected"] += 1
	_abuse_log("ws_rejected", "", {"ip": ip, "reason": why}, now)
	tcp.disconnect_from_host()


# ---------------------------------------------------------------- polling a connection

func _poll_conn(c: WsConn, now: float) -> void:
	c.tcp.poll()
	if c.tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_mark_dead(c, now, "closed")
		return
	match c.phase:
		PH_HANDSHAKE:
			_poll_handshake(c, now)
		PH_OPEN:
			_poll_open(c, now)
		PH_DRAIN:
			_flush_out(c, now)
			if not c.dead and (c.buffered() == 0 or now > c.drain_deadline):
				_kill(c, now, c.close_reason)


func _poll_open(c: WsConn, now: float) -> void:
	if c.closing:
		if not c.close_sent:
			if c.close_at < 0.0:
				c.close_at = now + CLOSE_DELAY
			elif now >= c.close_at:
				c.queue_control(0x8, WsConn.close_payload(c.close_code, c.close_reason))
				c.close_sent = true
				c.closing_since = now
			_flush_out(c, now)
			return
		# Close frame sent: read only to wait for the peer's close frame.
		_read_frames(c, now)
		if c.dead:
			return
		_flush_out(c, now)
		if c.dead:
			return
		if c.peer_close_code != 0:
			_kill(c, now, "closed")
		elif now - c.closing_since > CLOSE_LINGER:
			_kill(c, now, "close_timeout")
		return
	_read_frames(c, now)
	if c.dead or c.closing:
		return
	if c.send_failed:
		_abuse_log("ws_slow_client", _room_id(c), {"seat": c.seat}, now)
		c.close_with(CLOSE_INTERNAL, "send_failed")
		return
	# The handshake is done but hello is late, e.g. a background tab or shader compilation. Use a non-fatal code so that the client
	# reconnects with backoff; `unauthorized` is only for credentials that really failed.
	if not c.authed and c.upgraded_at >= 0.0 and now - c.upgraded_at > auth_timeout:
		stats["hello_timeout"] += 1
		_abuse_log("ws_hello_timeout", "", {"ip": c.ip if c.ip_known else c.peer_ip}, now)
		_fail(c, "hello_timeout", "Hello not received in time; reconnect.")
		return
	if c.authed and idle_timeout > 0.0 and now - c.last_rx > idle_timeout:
		log.info("ws_idle_timeout", _room_id(c), {"seat": c.seat})
		c.close_with(CLOSE_GOING_AWAY, "idle_timeout")


func _mark_dead(c: WsConn, now: float, why: String) -> void:
	if c.dead:
		return
	c.dead = true
	c.phase = PH_DEAD
	if c.authed:
		log.info("ws_closed", _room_id(c), {"seat": c.seat, "why": why, "code": c.peer_close_code})
	if c.story_id != 0:
		_prologue.detach(c)
	if c.room != null:
		c.room.on_conn_closed(c, now)


# Drops the TCP connection at once, without a close handshake.
func _kill(c: WsConn, now: float, why: String) -> void:
	if c.dead:
		return
	c.tcp.disconnect_from_host()
	_mark_dead(c, now, why)


func _read_into(c: WsConn, max_bytes: int, now: float) -> bool:
	var avail := c.tcp.get_available_bytes()
	var n := mini(mini(avail, READ_BUDGET), max_bytes)
	if n <= 0:
		return true
	var res: Array = c.tcp.get_partial_data(n)
	if int(res[0]) != OK:
		_mark_dead(c, now, "read_error")
		return false
	var data: PackedByteArray = res[1]
	c.inbuf.append_array(data)
	return true


func _flush_out(c: WsConn, now: float = 0.0) -> void:
	while c.buffered() > 0:
		var end := mini(c.outbuf.size(), c.out_pos + 65536)
		var chunk := c.outbuf.slice(c.out_pos, end)
		var res: Array = c.tcp.put_partial_data(chunk)
		if int(res[0]) != OK:
			c.out_pos = c.outbuf.size()
			if not c.dead:
				_mark_dead(c, now, "write_error")
			break
		var sent: int = res[1]
		if sent <= 0:
			break
		c.out_pos += sent
	if c.out_pos > 0 and c.out_pos >= c.outbuf.size():
		c.outbuf = PackedByteArray()
		c.out_pos = 0
	elif c.out_pos > 262144:
		c.outbuf = c.outbuf.slice(c.out_pos)
		c.out_pos = 0


# ---------------------------------------------------------------- handshake

func _poll_handshake(c: WsConn, now: float) -> void:
	if now - c.opened_at > hello_timeout:
		stats["hello_timeout"] += 1
		_abuse_log("ws_handshake_timeout", "", {"ip": c.ip if c.ip_known else c.peer_ip}, now)
		_kill(c, now, "handshake_timeout")
		return
	if not _read_into(c, MAX_HANDSHAKE_BYTES + 4 - c.inbuf.size(), now):
		return
	var end := _find_crlfcrlf(c.inbuf)
	if end < 0:
		if c.inbuf.size() > MAX_HANDSHAKE_BYTES:
			_http_fail(c, 431, "Request Header Fields Too Large", {}, now)
		return
	var head: Variant = Wire.ascii_text(c.inbuf.slice(0, end))
	if head == null:
		_http_fail(c, 400, "Bad Request", {}, now)
		return
	var req := _parse_upgrade(str(head))
	if req.has("error"):
		var status := int(req["error"])
		var extra := {"Sec-WebSocket-Version": "13"} if status == 426 else {}
		_http_fail(c, status, "Upgrade Required" if status == 426 else "Bad Request", extra, now)
		return
	var headers: Dictionary = req["headers"]
	if not c.ip_known:
		c.ip = ClientIp.effective(c.peer_ip, headers, trusted_header, trusted_proxies)
		c.ip_known = true
		if c.ip == c.peer_ip:
			# The trusted proxy (or a local client) sent no client IP: clients cannot be told apart, so only the total and pending limits
			# apply.
			c.ip_exempt = true
			if not _warned_no_ip_header:
				_warned_no_ip_header = true
				log.warn("ws_no_client_ip_header", "", {"peer": c.peer_ip, "hint": "proxy should set X-Forwarded-For (or trusted_client_ip_header); per-IP WS limits are off for such connections"})
		elif _count_ip(c.ip, c) >= max_per_ip and not _evict_pending(c.ip, c, now):
			stats["rejected"] += 1
			_abuse_log("ws_rejected", "", {"ip": c.ip, "reason": "per_ip_limit"}, now)
			_http_fail(c, 429, "Too Many Requests", {}, now)
			return
	c.inbuf = c.inbuf.slice(end + 4)
	var accept := Marshalls.raw_to_base64(_sha1((str(headers["sec-websocket-key"]) + WS_GUID).to_ascii_buffer()))
	var resp := "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n" % accept
	c.outbuf.append_array(resp.to_ascii_buffer())
	c.phase = PH_OPEN
	c.upgraded_at = now
	_flush_out(c, now)
	if not c.dead and not c.inbuf.is_empty():
		_poll_open(c, now)


# Parses the Upgrade request. Returns {headers} (lower-case keys, repeated headers joined with ", ") or {error: HTTP status}.
static func _parse_upgrade(head: String) -> Dictionary:
	var lines := head.split("\r\n")
	var parts := lines[0].split(" ")
	if parts.size() != 3 or parts[0] != "GET" or parts[2] != "HTTP/1.1":
		return {"error": 400}
	if not parts[1].begins_with("/") or parts[1].length() > 2048:
		return {"error": 400}
	var headers := {}
	for i in range(1, lines.size()):
		var line := lines[i]
		if line.is_empty():
			continue
		if line.begins_with(" ") or line.begins_with("\t"):
			return {"error": 400}
		var colon := line.find(":")
		if colon <= 0:
			return {"error": 400}
		var name := line.substr(0, colon).strip_edges().to_lower()
		if name.contains(" "):
			return {"error": 400}
		var value := line.substr(colon + 1).strip_edges()
		headers[name] = (str(headers[name]) + ", " + value) if headers.has(name) else value
	if not _has_token(str(headers.get("upgrade", "")), "websocket"):
		return {"error": 400}
	if not _has_token(str(headers.get("connection", "")), "upgrade"):
		return {"error": 400}
	if str(headers.get("sec-websocket-version", "")) != "13":
		return {"error": 426}
	if not _is_ws_key(str(headers.get("sec-websocket-key", ""))):
		return {"error": 400}
	return {"headers": headers}


static func _has_token(value: String, token: String) -> bool:
	for item in value.split(","):
		if item.strip_edges().to_lower() == token:
			return true
	return false


# Base64 of 16 random bytes: 22 characters + "==".
static func _is_ws_key(key: String) -> bool:
	if key.length() != 24 or not key.ends_with("=="):
		return false
	for i in 22:
		var ch := key.unicode_at(i)
		var ok := (ch >= 65 and ch <= 90) or (ch >= 97 and ch <= 122) or (ch >= 48 and ch <= 57) or ch == 43 or ch == 47
		if not ok:
			return false
	return true


static func _sha1(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update(data)
	return ctx.finish()


static func _find_crlfcrlf(b: PackedByteArray) -> int:
	var n := b.size()
	var i := 0
	while i + 3 < n:
		if b[i] == 13 and b[i + 1] == 10 and b[i + 2] == 13 and b[i + 3] == 10:
			return i
		i += 1
	return -1


func _http_fail(c: WsConn, status: int, text: String, extra: Dictionary, now: float) -> void:
	stats["bad_handshake"] += 1
	if status != 429:
		_abuse_log("ws_bad_handshake", "", {"ip": c.ip if c.ip_known else c.peer_ip, "status": status}, now)
	var head := "HTTP/1.1 %d %s\r\nContent-Length: 0\r\nConnection: close\r\n" % [status, text]
	for k in extra:
		head += "%s: %s\r\n" % [str(k), str(extra[k])]
	c.outbuf = (head + "\r\n").to_ascii_buffer()
	c.out_pos = 0
	c.inbuf = PackedByteArray()
	c.phase = PH_DRAIN
	c.close_reason = "bad_handshake"
	c.drain_deadline = now + DRAIN_TIMEOUT
	_flush_out(c, now)


# ---------------------------------------------------------------- framing

func _read_frames(c: WsConn, now: float) -> void:
	var cap := 2 * (MAX_MESSAGE_BYTES + MAX_FRAME_HEADER)
	if c.inbuf.size() < cap and not _read_into(c, cap - c.inbuf.size(), now):
		return
	var buf := c.inbuf
	var pos := 0
	var frames := 0
	while frames < FRAMES_PER_POLL and not c.dead:
		var avail := buf.size() - pos
		if avail < 2:
			break
		var b0: int = buf[pos]
		var b1: int = buf[pos + 1]
		var fin := (b0 & 0x80) != 0
		var opcode := b0 & 0x0f
		if (b0 & 0x70) != 0 or (b1 & 0x80) == 0:
			_protocol_error(c, now, "bad_frame_header")
			return
		var plen := b1 & 0x7f
		var hlen := 2
		if plen == 126:
			if avail < 4:
				break
			plen = (int(buf[pos + 2]) << 8) | int(buf[pos + 3])
			hlen = 4
		elif plen == 127:
			if avail < 10:
				break
			var high := 0
			for i in range(2, 6):
				high |= int(buf[pos + i])
			if high != 0:
				_too_big(c, now)
				return
			plen = 0
			for i in range(6, 10):
				plen = (plen << 8) | int(buf[pos + i])
			hlen = 10
		var is_control := opcode >= 8
		if is_control and (not fin or plen > 125):
			_protocol_error(c, now, "bad_control_frame")
			return
		if not is_control and plen + (c.frag_buf.size() if opcode == 0 else 0) > MAX_MESSAGE_BYTES:
			_too_big(c, now)
			return
		if avail < hlen + 4 + plen:
			break
		var mask := buf.slice(pos + hlen, pos + hlen + 4)
		var start := pos + hlen + 4
		pos = start + plen
		frames += 1
		c.last_rx = now
		if c.close_sent:
			c.closing_frames += 1
			if opcode == 0x8:
				c.peer_close_code = _close_code_of(_unmask(buf.slice(start, start + plen), mask))
				break
			if c.closing_frames > CLOSING_FRAME_BUDGET:
				_kill(c, now, "close_flood")
				return
			continue
		if not _admit_frame(c, now):
			if c.dead or c.closing:
				break
			continue
		var payload := _unmask(buf.slice(start, start + plen), mask)
		match opcode:
			0x1, 0x2:
				if c.frag_opcode >= 0:
					_protocol_error(c, now, "unexpected_data_frame")
					return
				if fin:
					_deliver(c, payload, opcode == 0x1, now)
				else:
					c.frag_opcode = opcode
					c.frag_buf = payload
			0x0:
				if c.frag_opcode < 0:
					_protocol_error(c, now, "unexpected_continuation")
					return
				c.frag_buf.append_array(payload)
				if fin:
					var op := c.frag_opcode
					var data := c.frag_buf
					c.frag_opcode = -1
					c.frag_buf = PackedByteArray()
					_deliver(c, data, op == 0x1, now)
			0x8:
				# The peer closes: answer with the same code, then disconnect.
				c.peer_close_code = _close_code_of(payload)
				var echo := c.peer_close_code if c.peer_close_code >= 1000 and c.peer_close_code < 5000 and c.peer_close_code != 1005 else 1000
				c.closing = true
				c.queue_control(0x8, WsConn.close_payload(echo, ""))
				c.close_sent = true
				_flush_out(c, now)
				_kill(c, now, "peer_closed")
				return
			0x9:
				c.queue_control(0xA, payload)
			0xA:
				pass
			_:
				_protocol_error(c, now, "bad_opcode")
				return
		if c.closing:
			break
	if not c.dead:
		c.inbuf = buf.slice(pos) if pos > 0 else buf


static func _close_code_of(payload: PackedByteArray) -> int:
	if payload.size() < 2:
		return 1005
	return (int(payload[0]) << 8) | int(payload[1])


# Unmasks 4 bytes at a time, about 4x faster than byte by byte.
static func _unmask(data: PackedByteArray, mask: PackedByteArray) -> PackedByteArray:
	var n := data.size()
	if n == 0:
		return data
	var padded := data.duplicate()
	padded.resize(n + ((4 - n % 4) % 4))
	var ints := padded.to_int32_array()
	var m := mask.decode_s32(0)
	for i in ints.size():
		ints[i] = ints[i] ^ m
	var out := ints.to_byte_array()
	out.resize(n)
	return out


# Frame limit per connection, before unmasking and decoding. Returns false if the frame is dropped; the connection may be closed.
func _admit_frame(c: WsConn, now: float) -> bool:
	if c.rate_window_start < 0.0 or now - c.rate_window_start >= 1.0:
		c.rate_window_start = now
		c.rate_count = 0
	c.rate_count += 1
	if not c.authed:
		c.preauth_frames += 1
		if c.preauth_frames > preauth_max_frames:
			stats["preauth_flood"] += 1
			_abuse_log("ws_preauth_flood", "", {"ip": c.ip}, now)
			_kill(c, now, "preauth_flood")
			return false
		return true
	if c.rate_count > max_messages_per_second * RATE_HARD_FACTOR:
		_abuse_log("ws_frame_flood", _room_id(c), {"seat": c.seat, "ip": c.ip}, now)
		c.close_with(CLOSE_POLICY, "rate_limited")
		return false
	return true


func _protocol_error(c: WsConn, now: float, why: String) -> void:
	stats["protocol_error"] += 1
	_abuse_log("ws_protocol_error", _room_id(c), {"ip": c.ip, "why": why}, now)
	if c.authed:
		c.closing = true
		c.close_code = CLOSE_PROTOCOL
		c.queue_control(0x8, WsConn.close_payload(CLOSE_PROTOCOL, why))
		c.close_sent = true
		_flush_out(c, now)
	_kill(c, now, why)


func _too_big(c: WsConn, now: float) -> void:
	stats["protocol_error"] += 1
	_abuse_log("ws_message_too_big", _room_id(c), {"ip": c.ip}, now)
	c.closing = true
	c.queue_control(0x8, WsConn.close_payload(CLOSE_TOO_BIG, "message_too_big"))
	c.close_sent = true
	_flush_out(c, now)
	_kill(c, now, "message_too_big")


# ---------------------------------------------------------------- messages

func _deliver(c: WsConn, payload: PackedByteArray, is_text: bool, now: float) -> void:
	# The seat's soft limit comes before decoding: dropped messages are neither parsed nor executed.
	if c.authed and c.story_id == 0 and not c.room.admit_message(c.seat, now):
		return
	if not is_text:
		_bad(c, null, "Expected a JSON text frame.", now)
		return
	var parsed: Variant = Wire.parse_json_object(payload)
	if parsed == null:
		_bad(c, null, "Message must be a JSON object.", now)
		return
	if c.story_id != 0 or (not c.authed and str(parsed.get("t", "")) == "prologue"):
		if parsed.get("action") == "ping" and c.authed:
			return
		_prologue.forward(c, payload, manager.draining)
		return
	var decoded: Variant = Serde.decode(parsed)
	if not decoded is Dictionary:
		_bad(c, null, "Message must be a JSON object.", now)
		return
	var msg: Dictionary = decoded
	var problem := WsSchema.validate(msg)
	if problem != "":
		_bad(c, msg, problem, now)
		return
	if not c.authed:
		_hello(c, msg, now)
		return
	c.room.handle_message(c.seat, msg, now)


# Handles a bad message: error and close before authentication; afterwards, already counted by the limits, it goes to Room.
func _bad(c: WsConn, msg: Variant, message: String, now: float) -> void:
	if c.story_id != 0:
		c.close_with(CLOSE_POLICY, "bad_message")
	elif c.authed:
		c.room.handle_bad_message(c.seat, msg, message, now)
	else:
		_abuse_log("ws_bad_message", "", {"ip": c.ip}, now)
		_fail(c, "bad_message", message)


func _hello(c: WsConn, msg: Dictionary, now: float) -> void:
	if str(msg.get("t", "")) != "hello":
		_abuse_log("ws_auth_failed", "", {"ip": c.ip, "reason": "not_hello"}, now)
		_fail(c, "unauthorized", "First message must be hello.")
		return
	if float(msg["v"]) != float(int(config.get("protocol_version", 1))):
		_abuse_log("ws_version_mismatch", "", {"ip": c.ip}, now)
		_fail(c, "version_mismatch", "Client protocol version does not match the server.")
		return
	var auth: Dictionary = manager.authorize(str(msg["room_id"]), str(msg["session_token"]))
	var status := int(auth.get("status", 401))
	if status == 404:
		# No such room (server restarted or room removed): a final error, so the client offers a new room instead of reconnecting.
		_abuse_log("ws_auth_failed", "", {"ip": c.ip, "reason": "room_not_found"}, now)
		_fail(c, "room_not_found", "Room not found (it ended or the server restarted).")
		return
	if status != 200:
		_abuse_log("ws_auth_failed", "", {"ip": c.ip, "reason": "bad_credentials"}, now)
		_fail(c, "unauthorized", "Invalid session token.")
		return
	var room = auth["room"]
	if room.is_closed():
		_fail(c, "room_closed", "Room is closed.", {"reason": str(room.close_reason)})
		return
	c.authed = true
	c.room = room
	c.seat = str(auth["seat"])
	c.rate_window_start = -1.0
	c.rate_count = 0
	log.info("ws_hello", room.room_id, {"seat": c.seat, "ip": c.ip})
	room.attach(c.seat, c, now, msg.get("caps", []) if msg.get("caps", []) is Array else [])


func _fail(c: WsConn, code: String, message: String, extra: Dictionary = {}) -> void:
	var msg := {"t": "error", "code": code, "message": message}
	msg.merge(extra)
	c.send(msg)
	c.close_with(CLOSE_POLICY, code)


func _room_id(c: WsConn) -> String:
	return "" if c.room == null else str(c.room.room_id)


# ---------------------------------------------------------------- bounded logging

# Abuse events: at most ABUSE_LOG_MAX lines per event in ABUSE_LOG_WINDOW seconds; the rest is counted in a summary line.
func _abuse_log(event: String, room_id: String, fields: Dictionary, now: float) -> void:
	var w: Dictionary = _log_windows.get(event, {})
	if w.is_empty() or now - float(w["start"]) >= ABUSE_LOG_WINDOW:
		_emit_suppressed(event, w)
		w = {"start": now, "count": 0, "suppressed": 0}
		_log_windows[event] = w
	if int(w["count"]) < ABUSE_LOG_MAX:
		w["count"] = int(w["count"]) + 1
		log.warn(event, room_id, fields)
	else:
		w["suppressed"] = int(w["suppressed"]) + 1


func _sweep_log_windows(now: float) -> void:
	for event in _log_windows.keys():
		var w: Dictionary = _log_windows[event]
		if now - float(w["start"]) >= ABUSE_LOG_WINDOW:
			_emit_suppressed(str(event), w)
			_log_windows.erase(event)


func _emit_suppressed(event: String, w: Dictionary) -> void:
	if not w.is_empty() and int(w["suppressed"]) > 0:
		log.warn("log_suppressed", "", {"event": event, "suppressed": int(w["suppressed"]), "window_s": ABUSE_LOG_WINDOW})
