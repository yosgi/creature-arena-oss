extends "res://tests/server/test_server_rooms.gd"

# Attacks on the server; each repeats an attack and checks its defence:
# - floods of odd JSON, wrong types, invalid UTF-8 and binary frames, before and after
#   authentication:
# closed or limited, without engine errors, unbounded logs or slow polls;
# - hundreds of idle TCP connections: the real host still reconnects; limits per client IP;
# - hand-made WebSocket frames: fragments, control floods, unmasked frames, bad handshakes;
# - room limits per IP, unused rooms and seats, votes and countdowns of offline seats;
# - 64-bit seeds that never appear in messages or logs;
# - trusted_client_ip_header counts only from a trusted peer.

const Room := preload("res://server/room.gd")
const Wire := preload("res://server/wire.gd")
const WsSchema := preload("res://server/ws_schema.gd")
const ClientIp := preload("res://server/client_ip.gd")
const Secure := preload("res://server/secure.gd")

const HTTP_D := 18086
const WS_D := 18087
const HTTP_E := 18088
const WS_E := 18089
const SEAT_TIMEOUT := 0.6
const GRACE_D := 8.0
const SAMPLE_KEY := "dGhlIHNhbXBsZSBub25jZQ=="

var raw_socks: Array = []
var track_poll: bool = false
var max_poll_ms: float = 0.0


# The adventure hub without its worker process.
class IdleHub:
	extends "res://server/prologue_hub.gd"

	func _start() -> bool:
		return true


class FakeConn:
	extends RefCounted
	var sent: Array = []
	var closed: bool = false

	func send(m: Dictionary) -> void:
		sent.append(m)

	func close_with(_code: int, _reason: String) -> void:
		closed = true

	func has(t: String) -> bool:
		for m in sent:
			if str(m.get("t", "")) == t:
				return true
		return false


func _run() -> void:
	suite_name = "test_server_abuse"
	_unit_abuse()
	var d = _start_server(HTTP_D, WS_D, {
		"countdown_seconds": 0.3, "reconnect_grace": GRACE_D, "max_rooms_per_ip_per_minute": 1000,
		"max_live_rooms_per_ip": 1000, "max_rooms": 60, "web_root": "user://does_not_exist_dir",
	})
	var e = _start_server(HTTP_E, WS_E, {
		"seat_connect_timeout": SEAT_TIMEOUT, "max_rooms_per_ip_per_minute": 1000, "max_live_rooms_per_ip": 3,
		"trusted_client_ip_header": "CF-Connecting-IP", "web_root": "user://does_not_exist_dir",
	})
	_check(d != null and e != null, "abuse servers started")
	if d != null and e != null:
		await _test_raw_framing(d)
		await _test_late_hello_not_fatal(d)
		await _test_preauth_abuse(d)
		await _test_authed_abuse(d)
		await _test_conn_exhaustion(d)
		await _test_ip_caps(d)
		await _test_room_caps_and_seat_release()
		await _test_rematch_offline_and_seeds()
		_test_logs_bounded_json()
	_finish()


func _pump() -> void:
	for s in servers:
		var t0 := Time.get_ticks_usec()
		s.poll()
		if track_poll:
			max_poll_ms = maxf(max_poll_ms, float(Time.get_ticks_usec() - t0) / 1000.0)
	for cl in clients:
		var w: WsClient = cl
		w.poll()
	for t in raw_socks:
		var tcp: StreamPeerTCP = t
		tcp.poll()


func _shutdown() -> void:
	for t in raw_socks:
		var tcp: StreamPeerTCP = t
		tcp.disconnect_from_host()
	raw_socks.clear()
	super._shutdown()


# --- Unit checks

func _unit_abuse() -> void:
	# Wire rejects every input that would make the engine print an error, and prints nothing itself
	var bad_inputs: Array = [
		PackedByteArray([0x7b, 0xff, 0xfe, 0x7d]),  # invalid UTF-8
		"{\"t\":\"\\u0000\"}".to_utf8_buffer(),  # escaped \u0000
		"{\"t\":\"ping\",\"ts\":1e999}".to_utf8_buffer(),  # exponent too large
		"{\"t\":\"ping\",\"ts\":-1E-0512}".to_utf8_buffer(),
		PackedByteArray([0x7b, 0x7d, 0x00]),                            # NUL
		"[1,2]".to_utf8_buffer(), "\"s\"".to_utf8_buffer(), "5".to_utf8_buffer(), "{".to_utf8_buffer(),
		"{\"t\":\"\u00e9\"}".to_utf8_buffer(),  # valid UTF-8 beyond ASCII
	]
	var all_null := true
	for b in bad_inputs:
		if Wire.parse_json_object(b) != null:
			all_null = false
	_check(all_null, "Wire rejects malformed / engine-noisy inputs")
	var ok: Variant = Wire.parse_json_object("{\"t\":\"x\",\"room_id\":\"5e123abc\",\"p\":{\"__v2\":[1.5e2,2]}}".to_utf8_buffer())
	_check(ok is Dictionary and str(ok["room_id"]) == "5e123abc", "exponent-like text inside strings is fine")
	_check(logger.lines.is_empty(), "Wire produced no engine output: %s" % [logger.lines])

	# WsSchema
	var cases := {
		"no_t": {"__v2": null}, "t_num": {"t": 7}, "unknown": {"t": "nope"},
		"hello_v_str": {"t": "hello", "v": "1", "room_id": "a", "session_token": "b"},
		"hello_room_v2": {"t": "hello", "v": PROTO, "room_id": {"__v2": null}, "session_token": "b"},
		"ping_ts_dict": {"t": "ping", "ts": {"__v2": null}}, "ping_ts_inf": {"t": "ping", "ts": INF},
		"ready_no_seq": {"t": "ready", "ready": true}, "ready_str": {"t": "ready", "seq": 1, "ready": "yes"},
		"card_num": {"t": "play_card", "seq": 1, "card_id": 5},
		"target_str": {"t": "play_card", "seq": 1, "card_id": "c", "target": "x"},
		"point_str": {"t": "play_card", "seq": 1, "card_id": "c", "target": {"point": "1,2"}},
		"point_bad_v2": {"t": "play_card", "seq": 1, "card_id": "c", "target": {"point": {"__v2": null}}},
		"point_inf": {"t": "play_card", "seq": 1, "card_id": "c", "target": {"point": Vector2(INF, 0)}},
		"unit_num": {"t": "play_card", "seq": 1, "card_id": "c", "target": {"unit_id": 3}},
		"seq_frac": {"t": "rematch", "seq": 1.5}, "seq_neg": {"t": "leave", "seq": -1},
	}
	for name in cases:
		_check(WsSchema.validate(cases[name]) != "", "schema rejects %s" % name)
	for good in [
		{"t": "hello", "v": PROTO, "room_id": "a", "session_token": "b"}, {"t": "ping", "ts": 5}, {"t": "ping"},
		{"t": "ready", "seq": 1.0, "ready": false}, {"t": "rematch", "seq": 2}, {"t": "leave", "seq": 3},
		{"t": "play_card", "seq": 4, "card_id": "c", "target": {"point": Vector2(1, 2), "unit_id": "u"}},
		{"t": "play_card", "seq": 5, "card_id": "c"},
	]:
		_check(WsSchema.validate(good) == "", "schema accepts %s" % [good])

	# 64-bit seeds
	var big := false
	var positive := true
	for i in 16:
		var s := Secure.random_seed()
		positive = positive and s > 0
		big = big or s > 0xffffffff
	_check(positive and big, "random_seed is a positive 63-bit value (not truncated to 31 bits)")

	# Client IP
	var none: Array[String] = []
	var proxies: Array[String] = ["10.0.0.5"]
	var h := {"x-forwarded-for": "1.1.1.1, 2.2.2.2", "x-real-ip": "3.3.3.3", "cf-connecting-ip": "4.4.4.4"}
	_check(ClientIp.effective("127.0.0.1", h, "", none) == "2.2.2.2", "loopback peer: XFF rightmost")
	_check(ClientIp.effective("127.0.0.1", h, "CF-Connecting-IP", none) == "4.4.4.4", "loopback peer: trusted header wins")
	_check(ClientIp.effective("8.8.8.8", h, "CF-Connecting-IP", none) == "8.8.8.8", "untrusted peer: headers ignored")
	_check(ClientIp.effective("10.0.0.5", h, "CF-Connecting-IP", proxies) == "4.4.4.4", "configured trusted proxy honoured")
	_check(ClientIp.effective("127.0.0.1", {"cf-connecting-ip": "<script>", "x-forwarded-for": "evil\nx"}, "CF-Connecting-IP", none) == "127.0.0.1", "malformed header values ignored")
	_check(ClientIp.effective("127.0.0.1", {"x-real-ip": "::1"}, "", none) == "::1", "X-Real-IP fallback")
	# The adventure limits rooms per address: a proxy that names no player must not count as one address.
	for exempt: bool in [false, true]:
		var hub := IdleHub.new()
		var visitor = load("res://server/ws_server.gd").WsConn.new()
		visitor.ip = "10.0.0.5"
		visitor.ip_exempt = exempt
		hub.forward(visitor, "{}".to_ascii_buffer(), false)
		var hello: Dictionary = JSON.parse_string(hub._pending[0].get_string_from_ascii())
		_check(str(hello["ip"]) == ("" if exempt else "10.0.0.5"), "adventure hub passes the player address (exempt %s)" % exempt)

	# Default configuration
	var cfg := ServerConfig.load_file(ServerConfig.DEFAULT_PATH)
	_check(int(cfg["max_rooms"]) == 30 and int(cfg["max_live_rooms_per_ip"]) == 3 and is_equal_approx(float(cfg["seat_connect_timeout"]), 60.0), "capacity defaults: max_rooms 30, 3 live rooms per IP, 60 s seat timeout")
	_check(int(cfg["max_pending_ws"]) == 64 and int(cfg["max_ws_per_ip"]) == 8 and is_equal_approx(float(cfg["ws_hello_timeout"]), 3.0), "ws defaults: 64 pending, 8 per IP, 3 s hello")

	# A seat that is offline when the countdown ends cancels the start and returns to both_joined
	var rcfg: Dictionary = ServerConfig.DEFAULTS.duplicate(true)
	rcfg["countdown_seconds"] = 0.3
	var room = Room.new("ab".repeat(16), rcfg, null, func(s: int, ds: Dictionary, m: Dictionary): return StubSim.new(s, ds, m), 0.0)
	room.open_for_host(0.0)
	room.join_next(0.0)
	var hc := FakeConn.new()
	var gc := FakeConn.new()
	room.attach("s0", hc, 0.0)
	room.attach("s1", gc, 0.0)
	room.handle_message("s0", {"t": "ready", "seq": 1, "ready": true}, 0.1)
	room.handle_message("s1", {"t": "ready", "seq": 1, "ready": true}, 0.1)
	_check(room.state == "countdown", "unit: both ready -> countdown")
	room.seats["s1"].connected = false
	room.tick(0.5, 0.6)
	_check(room.state == "both_joined" and not room.seats["s1"].is_ready and not hc.has("start"), "unit: countdown end with offline seat -> both_joined, no start")
	# A bad message with a valid seq uses it up with a bad_message ack; a repeated seq gets the
	# cached ack
	room.handle_bad_message("s0", {"t": "ready", "seq": 2, "ready": "x"}, "bad", 1.0)
	room.handle_bad_message("s0", {"t": "ready", "seq": 2, "ready": "x"}, "bad", 1.0)
	var acks := hc.sent.filter(func(m): return str(m.get("t", "")) == "ack" and int(m.get("seq", 0)) == 2)
	_check(acks.size() == 2 and acks[0] == acks[1] and str(acks[0]["reason"]) == "bad_message" and room.seats["s0"].last_seq == 2, "unit: bad intent consumes seq once, replay returns cached ack")


# --- Raw WebSocket frames

func _raw_connect(port: int) -> StreamPeerTCP:
	var tcp := StreamPeerTCP.new()
	tcp.connect_to_host("127.0.0.1", port)
	raw_socks.append(tcp)
	return tcp


func _raw_wait_connected(tcp: StreamPeerTCP) -> bool:
	return await _wait(func() -> bool: return tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED, 2.0)


# Completes the handshake. Returns {ok, status, rest}.
func _raw_handshake(tcp: StreamPeerTCP, extra: String = "", key: String = SAMPLE_KEY, version: String = "13", upgrade: bool = true) -> Dictionary:
	if not await _raw_wait_connected(tcp):
		return {"ok": false, "status": 0}
	var req := "GET /ws HTTP/1.1\r\nHost: x\r\n"
	if upgrade:
		req += "Upgrade: websocket\r\nConnection: Upgrade\r\n"
	req += "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: %s\r\n%s\r\n" % [key, version, extra]
	tcp.put_data(req.to_ascii_buffer())
	var buf := PackedByteArray()
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2000:
		_pump()
		var n := tcp.get_available_bytes() if tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED else 0
		if n > 0:
			buf.append_array(tcp.get_partial_data(n)[1])
			var text := buf.get_string_from_ascii()
			var end := text.find("\r\n\r\n")
			if end >= 0:
				var status := int(text.split(" ")[1]) if text.split(" ").size() > 1 else 0
				var accept_ok := text.contains(_expected_accept(key))
				return {"ok": status == 101 and accept_ok, "status": status, "rest": buf.slice(end + 4)}
		if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			break
		await process_frame
	return {"ok": false, "status": 0}


static func _expected_accept(key: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").to_ascii_buffer())
	return Marshalls.raw_to_base64(ctx.finish())


static func _client_frame(opcode: int, payload: PackedByteArray, fin: bool = true, masked: bool = true) -> PackedByteArray:
	var out := PackedByteArray()
	out.append((0x80 if fin else 0) | opcode)
	var n := payload.size()
	var mbit := 0x80 if masked else 0
	if n < 126:
		out.append(mbit | n)
	elif n < 65536:
		out.append(mbit | 126)
		out.append((n >> 8) & 0xff)
		out.append(n & 0xff)
	else:
		out.append(mbit | 127)
		for i in range(7, -1, -1):
			out.append((n >> (8 * i)) & 0xff)
	if not masked:
		out.append_array(payload)
		return out
	var mask := PackedByteArray([0x37, 0xfa, 0x21, 0x3d])
	out.append_array(mask)
	for i in n:
		out.append(payload[i] ^ mask[i % 4])
	return out


# Reads the server's unmasked frames as [{opcode, text}].
func _raw_read(tcp: StreamPeerTCP, buf: PackedByteArray, until: Callable, timeout: float = 2.0) -> Array:
	var frames: Array = []
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(timeout * 1000.0):
		_pump()
		var n := tcp.get_available_bytes() if tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED else 0
		if n > 0:
			buf.append_array(tcp.get_partial_data(n)[1])
		while buf.size() >= 2:
			var plen := buf[1] & 0x7f
			var h := 2
			if plen == 126:
				if buf.size() < 4:
					break
				plen = (buf[2] << 8) | buf[3]
				h = 4
			if buf.size() < h + plen:
				break
			frames.append({"opcode": buf[0] & 0x0f, "text": buf.slice(h, h + plen).get_string_from_ascii()})
			buf = buf.slice(h + plen)
		if until.call(frames) or tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			break
		await process_frame
	return frames


func _raw_closed(tcp: StreamPeerTCP, timeout: float = 2.0) -> bool:
	return await _wait(func() -> bool:
		tcp.poll()
		if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return true
		if tcp.get_available_bytes() > 0:
			tcp.get_partial_data(tcp.get_available_bytes())
		return false, timeout)


# --- Fragmented frames

# A late hello, as from a stalled browser, gets a non-fatal hello_timeout and the credentials stay
# valid.
func _test_late_hello_not_fatal(srv) -> void:
	var created := await _create_room(HTTP_D)
	var room_id := str(created.get("room_id", ""))
	var token := str(created.get("session_token", ""))
	var saved: float = srv.ws.auth_timeout
	srv.ws.auth_timeout = 0.6
	var t := _raw_connect(WS_D)
	var hs := await _raw_handshake(t)
	_check(bool(hs["ok"]), "late-hello: handshake ok")
	# After the handshake the 3 s ws_hello_timeout no longer applies, so wait beyond auth_timeout
	var frames := await _raw_read(t, hs.get("rest", PackedByteArray()), func(f: Array) -> bool:
		return f.any(func(x): return x["opcode"] == 1), 3.0)
	var texts: Array = frames.filter(func(x): return x["opcode"] == 1).map(func(x): return str(x["text"]))
	_check(texts.any(func(s: String): return s.contains("\"hello_timeout\"")), "late hello -> error hello_timeout (%s)" % [texts])
	_check(not texts.any(func(s: String): return s.contains("unauthorized")), "late hello is not reported as unauthorized")
	# After its close frame the server waits for the peer's (CLOSE_LINGER); this raw client never
	# answers, so check only the frame
	var close_frames := await _raw_read(t, PackedByteArray(), func(f: Array) -> bool:
		return f.any(func(x): return x["opcode"] == 8), 2.0)
	_check(frames.any(func(x): return x["opcode"] == 8) or close_frames.any(func(x): return x["opcode"] == 8), "late hello connection gets a close frame")
	t.disconnect_from_host()
	srv.ws.auth_timeout = saved
	# The same credentials reconnect at once
	var w := await _ws_hello(WS_D, room_id, token)
	_check(w.has("welcome"), "same credentials still valid after hello_timeout")
	w.send({"t": "leave", "seq": 1})
	await _wait(func() -> bool: return w.closed, 2.0)
	# A connection past its handshake is evicted last from the queue waiting for authentication
	var a := _raw_connect(WS_D)
	var b := _raw_connect(WS_D)
	var hsb := await _raw_handshake(b)
	_check(bool(hsb["ok"]), "upgraded pending connection open")
	await _sleep(0.1)
	_check(srv.ws._evict_pending("", null, Time.get_ticks_usec() / 1000000.0), "eviction picks a victim")
	await _sleep(0.1)
	_check(not await _raw_closed(b, 0.3), "upgraded connection kept while a pre-handshake one exists")
	a.disconnect_from_host()
	b.disconnect_from_host()


func _test_raw_framing(srv) -> void:
	var created := await _create_room(HTTP_D)
	var room_id := str(created.get("room_id", ""))
	var token := str(created.get("session_token", ""))
	# A hello in fragments with a 126-length frame
	var t1 := _raw_connect(WS_D)
	var hs := await _raw_handshake(t1)
	_check(bool(hs["ok"]), "raw handshake 101 with correct Sec-WebSocket-Accept")
	var hello := JSON.stringify({"t": "hello", "v": PROTO, "room_id": room_id, "session_token": token, "pad": "p".repeat(300)}).to_utf8_buffer()
	var cut := 50
	var data := _client_frame(0x1, hello.slice(0, cut), false)
	data.append_array(_client_frame(0x9, "hb".to_utf8_buffer()))  # control frame between fragments, as the RFC allows
	data.append_array(_client_frame(0x0, hello.slice(cut), true))
	t1.put_data(data)
	var frames := await _raw_read(t1, hs.get("rest", PackedByteArray()), func(f: Array) -> bool:
		return f.any(func(x): return x["opcode"] == 1 and str(x["text"]).contains("\"welcome\"")))
	_check(frames.any(func(x): return x["opcode"] == 0xA and x["text"] == "hb"), "ping answered with pong")
	_check(frames.any(func(x): return x["opcode"] == 1 and str(x["text"]).contains("\"welcome\"")), "fragmented 126-length hello accepted")
	t1.put_data(_client_frame(0x8, PackedByteArray([0x03, 0xe8])))
	_check(await _raw_closed(t1), "client close -> server closes TCP")

	# A flood of control frames before authentication is cut at ws_preauth_max_frames
	var before := int(srv.ws.stats["preauth_flood"])
	var t2 := _raw_connect(WS_D)
	var hs2 := await _raw_handshake(t2)
	var pings := PackedByteArray()
	for i in 6:
		pings.append_array(_client_frame(0x9, PackedByteArray()))
	t2.put_data(pings)
	_check(bool(hs2["ok"]) and await _raw_closed(t2), "pre-auth frame flood -> closed")
	_check(int(srv.ws.stats["preauth_flood"]) == before + 1, "pre-auth limit counted")

	# Protocol errors (unmasked, reserved bits, oversized) disconnect
	var proto_before := int(srv.ws.stats["protocol_error"])
	var t3 := _raw_connect(WS_D)
	await _raw_handshake(t3)
	t3.put_data(_client_frame(0x1, "{}".to_utf8_buffer(), true, false))
	_check(await _raw_closed(t3), "unmasked frame -> closed")
	var t4 := _raw_connect(WS_D)
	await _raw_handshake(t4)
	t4.put_data(PackedByteArray([0x81, 0xff, 0, 0, 0, 0, 0, 1, 0, 0, 1, 2, 3, 4]))  # announces 65536 bytes
	_check(await _raw_closed(t4), "oversized frame header -> closed")
	_check(int(srv.ws.stats["protocol_error"]) == proto_before + 2, "protocol errors counted")

	# Bad handshakes
	var t5 := _raw_connect(WS_D)
	var h5 := await _raw_handshake(t5, "", SAMPLE_KEY, "13", false)
	_check(int(h5["status"]) == 400, "non-upgrade request -> 400")
	var t6 := _raw_connect(WS_D)
	var h6 := await _raw_handshake(t6, "", SAMPLE_KEY, "8")
	_check(int(h6["status"]) == 426, "unsupported WS version -> 426")
	var t7 := _raw_connect(WS_D)
	var h7 := await _raw_handshake(t7, "", "short")
	_check(int(h7["status"]) == 400, "malformed Sec-WebSocket-Key -> 400")
	var t8 := _raw_connect(WS_D)
	await _raw_wait_connected(t8)
	t8.put_data(PackedByteArray([0x47, 0x45, 0x54, 0x20, 0x2f, 0xff, 0xfe, 0x20, 0x0d, 0x0a, 0x0d, 0x0a]))
	_check(await _raw_closed(t8), "non-ASCII handshake -> rejected")
	await _api(HTTP_D, "POST", "/api/rooms/%s/leave" % room_id, null, token)


# --- Before authentication

func _send_bytes(w: WsClient, bytes: PackedByteArray, text: bool = true) -> void:
	if not w.is_open():
		return
	w.peer.send(bytes, WebSocketPeer.WRITE_MODE_TEXT if text else WebSocketPeer.WRITE_MODE_BINARY)


# Opens connections one after another: the listen backlog is 8, and the kernel refuses more.
func _open_many(n: int, headers: PackedStringArray = PackedStringArray()) -> Array:
	var out: Array = []
	for i in n:
		var w := WsClient.new()
		clients.append(w)
		w.peer.handshake_headers = headers
		w.peer.connect_to_url("ws://127.0.0.1:%d" % WS_D)
		out.append(w)
		# One at a time: few connections may wait to be accepted, and the system refuses the rest.
		await _wait(func() -> bool: return w.is_open() or w.closed, 1.0)
	await _wait(func() -> bool: return out.all(func(w): return w.is_open() or w.closed), 3.0)
	return out


func _test_preauth_abuse(srv) -> void:
	var lines_before := log_lines.size()
	track_poll = true
	max_poll_ms = 0.0
	var payloads: Array = [
		"{\"__v2\":5}", "[1,2]", "\"str\"", "5", "null", "{\"t\":7}",
		"{\"t\":\"hello\",\"v\":\"1\",\"room_id\":5,\"session_token\":[]}",
		"{\"t\":\"hello\",\"v\":1,\"room_id\":{\"__v2\":5},\"session_token\":\"x\"}",
		"{\"t\":\"ping\",\"ts\":1e999}", "{\"t\":\"x\\u0000\"}",
	]
	var firsts: Array = []
	for p in payloads:
		firsts.append({"first": str(p).to_utf8_buffer(), "text": true})
	firsts.append({"first": PackedByteArray([0x7b, 0xff, 0xfe, 0x7d]), "text": true})  # invalid UTF-8
	firsts.append({"first": PackedByteArray([1, 2, 3]), "text": false})  # binary frame
	var opened := await _open_many(firsts.size())
	_check(opened.all(func(w): return w.is_open()), "pre-auth attack connections opened")
	var conns: Array = []
	for i in firsts.size():
		var c: Dictionary = firsts[i]
		c["w"] = opened[i]
		conns.append(c)
	var flood := "{\"__v2\":5}".to_utf8_buffer()
	for c in conns:
		var w: WsClient = c["w"]
		_send_bytes(w, c["first"], c["text"])
		for i in 200:
			_send_bytes(w, flood)
	var all_closed := await _wait(func() -> bool: return conns.all(func(c): return c["w"].closed), 4.0)
	_check(all_closed, "pre-auth bad messages -> every connection closed")
	var all_bad := true
	var processed_one := true
	for c in conns:
		var w: WsClient = c["w"]
		if _first_error(w) != "bad_message":
			all_bad = false
		if w.count("error") != 1:
			processed_one = false
	_check(all_bad, "pre-auth: non-object / wrong types / bad UTF-8 / \\u0000 / 1e999 / binary -> bad_message")
	_check(processed_one, "pre-auth: only the first of 201 frames processed (rest never decoded)")

	# At scale: 40 unauthenticated connections send 300 frames of {"__v2":5} each
	var mass: Array = await _open_many(40)
	_check(mass.all(func(w): return w.is_open()), "40 pre-auth flood connections opened")
	for w in mass:
		for i in 300:
			_send_bytes(w, flood)
	var t0 := Time.get_ticks_msec()
	var health := await _http(HTTP_D, "GET", "/healthz")
	var health_ms := Time.get_ticks_msec() - t0
	_check(int(health["status"]) == 200 and health_ms < 300, "/healthz fast during pre-auth flood (%d ms)" % health_ms)
	var mass_closed := await _wait(func() -> bool: return mass.all(func(w): return w.closed), 4.0)
	_check(mass_closed, "12000 pre-auth junk frames: all 40 connections closed")
	track_poll = false
	_check(max_poll_ms < 50.0, "server poll stays bounded under pre-auth flood (max %.1f ms)" % max_poll_ms)
	var added := log_lines.size() - lines_before
	print("metric preauth_flood: healthz_ms=%d max_poll_ms=%.1f log_lines=%d" % [health_ms, max_poll_ms, added])
	_check(added <= 40, "pre-auth flood log lines bounded (%d lines for 14k frames)" % added)
	for w in conns + mass:
		clients.erase(w)
	var drained := await _wait(func() -> bool: return srv.ws.pending_count() == 0, 3.0)
	_check(drained, "no pre-auth connections left behind (%d)" % srv.ws.pending_count())


static func _first_error(w: WsClient) -> String:
	for m in w.received:
		if str(m.get("t", "")) == "error":
			return str(m.get("code", ""))
	return ""


# --- After authentication

func _test_authed_abuse(_srv) -> void:
	var r := await _setup_playing(HTTP_D, WS_D)
	var host: WsClient = r["host"]
	var guest: WsClient = r["guest"]
	var sim = sims[sims.size() - 1]
	await _sleep(1.05)
	var lines_before := log_lines.size()
	var errors_before := host.count("error")
	var bad_texts: Array = [
		"{\"__v2\":5}", "[1,2]", "\"x\"", "{\"t\":\"ping\",\"ts\":{\"__v2\":5}}", "{\"t\":\"ping\",\"ts\":1e999}",
		"{\"t\":\"x\\u0000\"}", "{\"t\":\"play_card\",\"seq\":\"abc\",\"card_id\":\"x\"}",
	]
	for t in bad_texts:
		_send_bytes(host, str(t).to_utf8_buffer())
	_send_bytes(host, PackedByteArray([0x7b, 0xff, 0x7d]))
	_send_bytes(host, PackedByteArray([1, 2]), false)
	host.send({"t": "play_card", "seq": 2, "card_id": "player_c1", "target": {"point": "1,2"}})
	host.send({"t": "play_card", "seq": 2, "card_id": "player_c1", "target": {}})
	host.send({"t": "ready", "seq": 3, "ready": "yes"})
	host.send({"t": "play_card", "seq": 4, "card_id": 5})
	host.send({"t": "play_card", "seq": 5, "card_id": "player_c1", "target": {"point": {"__v2": 5}}})
	await _wait(func() -> bool: return host.count("error") - errors_before >= 9 and host.has_ack(5), 3.0)
	_check(host.count("error") - errors_before == 9 and _all_errors_since(host, errors_before, "bad_message"), "authed: 9 malformed frames -> 9 error bad_message (got %d)" % (host.count("error") - errors_before))
	var a2 := host.take_ack(2)
	var a2b := host.take_ack(2)
	_check(str(a2.get("reason", "")) == "bad_message" and a2b == a2, "non-Vector2 point -> ack bad_message; same seq replays cached ack (not executed)")
	_check(str(host.take_ack(3).get("reason", "")) == "bad_message" and str(host.take_ack(4).get("reason", "")) == "bad_message" and str(host.take_ack(5).get("reason", "")) == "bad_message", "wrong-type ready / card_id / malformed __v2 point -> ack bad_message")
	_check(sim.play_count == 0, "no malformed message executed")
	_check(host.is_open(), "authed client with malformed messages under the limit stays connected")
	host.send({"t": "ping", "ts": 77})
	await _wait(func() -> bool: return host.has("pong"), 2.0)
	_check(int(host.take("pong").get("ts", 0)) == 77, "ping still served")

	# 400 frames at once: limited, then disconnected beyond 5 times the limit
	await _sleep(1.05)
	track_poll = true
	max_poll_ms = 0.0
	errors_before = host.count("error")
	var flood := "{\"__v2\":5}".to_utf8_buffer()
	for i in 400:
		_send_bytes(host, flood)
	var t0 := Time.get_ticks_msec()
	var health := await _http(HTTP_D, "GET", "/healthz")
	var health_ms := Time.get_ticks_msec() - t0
	_check(int(health["status"]) == 200 and health_ms < 300, "/healthz fast during authed flood (%d ms)" % health_ms)
	var closed := await _wait(func() -> bool: return host.closed, 3.0)
	track_poll = false
	_check(closed, "authed flood -> connection closed")
	var errs := host.count("error") - errors_before
	_check(_last_error(host) == "rate_limited" and errs <= 21, "authed flood: <= max_messages_per_second processed then one rate_limited (%d errors)" % errs)
	_check(max_poll_ms < 50.0, "server poll bounded under authed flood (max %.1f ms)" % max_poll_ms)
	var paused := await _wait(func() -> bool: return guest.has("paused"), 2.0)
	_check(paused, "flooding seat treated as disconnect (opponent paused)")
	_check(sim.play_count == 0, "flood executed nothing")
	var added := log_lines.size() - lines_before
	print("metric authed_flood: healthz_ms=%d max_poll_ms=%.1f log_lines=%d errors=%d" % [health_ms, max_poll_ms, added, errs])
	_check(added <= 30, "authed abuse log lines bounded (%d)" % added)
	clients.erase(host)
	var host2 := await _ws_hello(WS_D, str(r["room_id"]), str(r["host_token"]))
	await _wait(func() -> bool: return guest.has("resumed"), 2.0)
	_check(guest.has("resumed"), "flooder can reconnect normally afterwards")
	host2.send({"t": "leave", "seq": 100})
	guest.send({"t": "leave", "seq": 100})
	await _wait(func() -> bool: return host2.closed and guest.closed, 2.0)


static func _all_errors_since(w: WsClient, skip: int, code: String) -> bool:
	var seen := 0
	for m in w.received:
		if str(m.get("t", "")) == "error":
			seen += 1
			if seen > skip and str(m.get("code", "")) != code:
				return false
	return true


# --- Connection exhaustion

func _test_conn_exhaustion(srv) -> void:
	var r := await _setup_playing(HTTP_D, WS_D)
	var host: WsClient = r["host"]
	var guest: WsClient = r["guest"]
	await _drop(host)
	await _wait(func() -> bool: return guest.has("paused"), 2.0)
	_check(guest.has("paused"), "host offline -> paused (grace %.0fs)" % GRACE_D)
	var evicted_before := int(srv.ws.stats["evicted"])
	var lines_before := log_lines.size()
	# The attacker opens 520 TCP connections without a handshake, one after another because of the
	# listen backlog; more would be refused by the kernel and never take a server slot
	var attackers: Array = []
	for i in 520:
		var tcp := _raw_connect(WS_D)
		attackers.append(tcp)
		var t_open := Time.get_ticks_msec()
		while tcp.get_status() == StreamPeerTCP.STATUS_CONNECTING and Time.get_ticks_msec() - t_open < 500:
			_pump()
		if i % 8 == 7:
			await process_frame
	await _wait(func() -> bool: return attackers.all(func(t): return t.get_status() != StreamPeerTCP.STATUS_CONNECTING), 5.0)
	await _sleep(0.2)
	var evicted := int(srv.ws.stats["evicted"]) - evicted_before
	_check(srv.ws.pending_count() <= 64, "pending (unauthenticated) WS connections capped at 64 (now %d)" % srv.ws.pending_count())
	_check(evicted >= 400, "oldest unauthenticated connections evicted (%d)" % evicted)
	_check(srv.ws.authed_count() == 1, "authenticated guest connection untouched")
	# The real host reconnects within the grace period
	var t0 := Time.get_ticks_msec()
	var host2 := await _ws_hello(WS_D, str(r["room_id"]), str(r["host_token"]))
	var resumed := await _wait(func() -> bool: return guest.has("resumed") and host2.has("snapshot"), 2.0)
	print("metric conn_flood: pending=%d evicted=%d reconnect_ms=%d log_lines=%d" % [srv.ws.pending_count(), evicted, Time.get_ticks_msec() - t0, log_lines.size() - lines_before])
	_check(resumed and Time.get_ticks_msec() - t0 < int(GRACE_D * 1000.0), "legit host reconnects within grace despite 520 idle sockets (%d ms)" % (Time.get_ticks_msec() - t0))
	_check(str(guest.last_room().get("state", "")) == "playing", "battle continues, no forfeit")
	_check(log_lines.size() - lines_before <= 30, "connection flood log lines bounded (%d)" % (log_lines.size() - lines_before))
	# The 3 s hello timeout clears all idle connections
	await _sleep(3.3)
	_check(srv.ws.pending_count() == 0, "idle sockets dropped after ws_hello_timeout")
	_check(srv.ws.authed_count() == 2, "both players still connected")
	for t in attackers:
		(t as StreamPeerTCP).disconnect_from_host()
		raw_socks.erase(t)
	host2.send({"t": "leave", "seq": 300})
	guest.send({"t": "leave", "seq": 300})
	await _wait(func() -> bool: return host2.closed and guest.closed, 2.0)


# Connections are limited by the client IP in the handshake headers; the loopback peer acts as the
# proxy.
func _test_ip_caps(srv) -> void:
	var attackers: Array = []
	var stop_at := Time.get_ticks_msec() + 1000
	var created := await _create_room(HTTP_D, {"X-Forwarded-For": "7.7.7.7"})
	var room_id := str(created.get("room_id", ""))
	# 6.6.6.6 keeps opening connections without a hello while 7.7.7.7 enters a room
	attackers.append_array(await _open_many(12, PackedStringArray(["X-Forwarded-For: 9.9.9.9, 6.6.6.6"])))
	_check(srv.ws._count_ip("6.6.6.6", null) <= 8, "12 handshakes from one client IP -> at most 8 kept")
	var legit := WsClient.new()
	legit.peer.handshake_headers = PackedStringArray(["X-Forwarded-For: 7.7.7.7"])
	clients.append(legit)
	legit.peer.connect_to_url("ws://127.0.0.1:%d" % WS_D)
	var hello_sent := false
	while Time.get_ticks_msec() < stop_at:
		for i in 2:
			var w := WsClient.new()
			w.peer.handshake_headers = PackedStringArray(["X-Forwarded-For: 6.6.6.6"])
			w.peer.connect_to_url("ws://127.0.0.1:%d" % WS_D)
			clients.append(w)
			attackers.append(w)
		_pump()
		if legit.is_open() and not hello_sent:
			hello_sent = true
			legit.send({"t": "hello", "v": PROTO, "room_id": room_id, "session_token": str(created.get("session_token", ""))})
		await process_frame
	await _wait(func() -> bool: return legit.has("welcome") or legit.closed, 2.0)
	_check(legit.has("welcome"), "legit client from another IP authenticates during per-IP flood")
	_check(srv.ws._count_ip("6.6.6.6", null) <= 8, "connections per client IP (rightmost XFF) capped at 8 (now %d)" % srv.ws._count_ip("6.6.6.6", null))
	var hello_ip := false
	for line in log_lines:
		if line.contains("\"ws_hello\"") and line.contains(room_id) and line.contains("\"ip\":\"7.7.7.7\""):
			hello_ip = true
	_check(hello_ip, "WS client IP taken from handshake X-Forwarded-For (loopback proxy)")
	for w in attackers:
		(w as WsClient).peer.close()
		clients.erase(w)
	legit.send({"t": "leave", "seq": 1})
	await _wait(func() -> bool: return legit.closed, 2.0)
	clients.erase(legit)
	await _sleep(0.3)


# --- Room limits and seat release

func _test_room_caps_and_seat_release() -> void:
	var ip := {"X-Forwarded-For": "10.1.1.1"}
	var made: Array = []
	for i in 3:
		var res := await _api(HTTP_E, "POST", "/api/rooms", {"protocol_version": PROTO}, "", ip)
		made.append(res)
	_check(made.all(func(x): return int(x["status"]) == 201), "3 live rooms per IP allowed")
	var fourth := await _api(HTTP_E, "POST", "/api/rooms", {"protocol_version": PROTO}, "", ip)
	_check(int(fourth["status"]) == 429 and str(fourth["json"].get("error", "")) == "rate_limited", "4th live room from same IP -> 429")
	var other := await _api(HTTP_E, "POST", "/api/rooms", {"protocol_version": PROTO}, "", {"X-Forwarded-For": "10.1.1.2"})
	_check(int(other["status"]) == 201, "other IP unaffected")
	# With CF-Connecting-IP from a trusted peer that value counts, whatever X-Forwarded-For says
	var cf: Array = []
	for i in 4:
		cf.append(await _api(HTTP_E, "POST", "/api/rooms", {"protocol_version": PROTO}, "", {"CF-Connecting-IP": "10.9.9.9", "X-Forwarded-For": "172.16.0.%d" % (i + 1)}))
	_check(int(cf[2]["status"]) == 201 and int(cf[3]["status"]) == 429, "trusted_client_ip_header (CF-Connecting-IP) keys per-IP limits")
	# A host that never connects: the room closes after seat_connect_timeout and frees the IP's
	# quota
	await _sleep(SEAT_TIMEOUT + 0.4)
	var first: Dictionary = made[0]["json"]
	var st := await _api(HTTP_E, "GET", "/api/rooms/" + str(first.get("room_id", "")), null, str(first.get("session_token", "")))
	_check(str(st["json"].get("room", {}).get("state", "")) == "closed", "room whose host never connected is closed")
	var again := await _api(HTTP_E, "POST", "/api/rooms", {"protocol_version": PROTO}, "", ip)
	_check(int(again["status"]) == 201, "IP quota freed after rooms closed")

	# A guest that never connects frees its seat, and the same invite works again
	var created := await _create_room(HTTP_E, {"X-Forwarded-For": "10.3.3.3"})
	var room_id := str(created.get("room_id", ""))
	var host := await _ws_hello(WS_E, room_id, str(created.get("session_token", "")))
	var joined := await _join_room(str(created.get("invite_token", "")), HTTP_E, {"X-Forwarded-For": "10.4.4.4"})
	var ghost_token := str(joined["json"].get("session_token", ""))
	await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "both_joined", 1.0)
	var released := await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "waiting_for_guest", SEAT_TIMEOUT + 1.0)
	_check(released and not bool(host.last_room()["seats"]["s1"]["joined"]), "guest that never connected WS is released -> waiting_for_guest")
	var old := await _api(HTTP_E, "GET", "/api/rooms/" + room_id, null, ghost_token)
	_check(int(old["status"]) == 401, "ghost guest token invalidated")
	var rejoin := await _join_room(str(created.get("invite_token", "")), HTTP_E, {"X-Forwarded-For": "10.4.4.4"})
	_check(int(rejoin["status"]) == 200, "invite usable again after ghost release (no permanent 409)")
	var g := await _ws_hello(WS_E, room_id, str(rejoin["json"].get("session_token", "")))
	await _sleep(SEAT_TIMEOUT + 0.3)
	_check(str(host.last_room().get("state", "")) == "both_joined", "connected guest is not released")
	host.send({"t": "leave", "seq": 1})
	await _wait(func() -> bool: return host.closed and g.closed, 2.0)


# --- Rematch and seeds

func _test_rematch_offline_and_seeds() -> void:
	stub_time_limit = 0.6
	var r := await _setup_playing(HTTP_D, WS_D)
	var host: WsClient = r["host"]
	var guest: WsClient = r["guest"]
	await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "finished", 4.0)
	stub_time_limit = 600.0
	host.take("start")
	guest.take("start")
	guest.send({"t": "rematch", "seq": 2})
	await _wait(func() -> bool: return bool(host.last_room().get("rematch", {}).get("s1", false)), 2.0)
	_check(bool(host.last_room()["rematch"]["s1"]), "guest rematch vote recorded")
	await _drop(guest)
	await _wait(func() -> bool: return not bool(host.last_room()["seats"]["s1"]["connected"]), 2.0)
	var rs := host.last_room()
	_check(not bool(rs["rematch"]["s1"]) and not bool(rs["seats"]["s1"]["ready"]), "offline seat's rematch vote / ready cleared in finished")
	host.send({"t": "rematch", "seq": 2})
	await _wait(func() -> bool: return host.has_ack(2), 2.0)
	_check(bool(host.take_ack(2).get("ok", false)), "host rematch vote accepted")
	await _sleep(0.5)
	_check(str(host.last_room().get("state", "")) == "finished" and not host.has("start"), "no countdown while opponent offline")
	var guest2 := await _ws_hello(WS_D, str(r["room_id"]), str(r["guest_token"]))
	guest2.send({"t": "rematch", "seq": 3})
	var started := await _wait(func() -> bool: return host.has("start") and guest2.has("start"), 3.0)
	_check(started, "rematch starts once both online and voted")

	# Main seed and the seed per side
	var distinct := true
	var big := false
	for s in sims:
		var ds: Dictionary = s.draw_seeds
		var p := int(ds.get("player", 0))
		var o := int(ds.get("opponent", 0))
		if p <= 0 or o <= 0 or p == o or p == s.rng_seed or o == s.rng_seed:
			distinct = false
		big = big or p > 0xffffffff or o > 0xffffffff or s.rng_seed > 0xffffffff
	_check(sims.size() >= 4 and distinct, "each battle gets distinct positive per-side draw seeds")
	_check(big, "seeds use 64-bit range")
	var leaks := 0
	var texts: Array[String] = []
	for cl in [host, guest2, guest]:
		var w: WsClient = cl
		for m in w.received:
			texts.append(JSON.stringify(Serde.encode(m)))
	texts.append_array(log_lines)
	for s in sims:
		for v in [s.rng_seed, int(s.draw_seeds.get("player", 0)), int(s.draw_seeds.get("opponent", 0))]:
			var needle := str(v)
			for t in texts:
				if t.contains(needle):
					leaks += 1
	_check(leaks == 0, "seeds never appear in WS messages or logs (%d leaks)" % leaks)
	host.send({"t": "leave", "seq": 4})
	guest2.send({"t": "leave", "seq": 4})
	await _wait(func() -> bool: return host.closed and guest2.closed, 2.0)


func _test_logs_bounded_json() -> void:
	var all_json := true
	for line in log_lines:
		if line.contains("\n") or not JSON.parse_string(line) is Dictionary:
			all_json = false
	_check(all_json, "every log line is single-line JSON (%d lines)" % log_lines.size())
	var leaks := 0
	for line in log_lines:
		for tok in issued_tokens:
			if line.contains(tok):
				leaks += 1
	_check(leaks == 0, "no tokens in abuse-suite logs")
