extends SceneTree

# The server end to end in one process, with raw TCP for HTTP and WebSocketPeer clients: room API,
# authentication, room states, battle messages, idempotence, rate limits, pause, reconnect, forfeit,
# rematch, static files and redacted logs, on the stub battle core. Ends as a failure after
# TEST_TIMEOUT seconds instead of hanging.

# Room protocol version, as in data/server_config.json
const PROTO := 6
const GameServer := preload("res://server/game_server.gd")
const RoomManager := preload("res://server/room_manager.gd")
const ServerConfig := preload("res://server/server_config.gd")
const ServerLog := preload("res://server/server_log.gd")
const BattleRunner := preload("res://server/battle_runner.gd")
const HttpRouter := preload("res://server/http_router.gd")
const StubSim := preload("res://tests/support/server_stub_sim.gd")
const Serde := preload("res://scripts/net/serde.gd")
const CaptureLogger := preload("res://tests/support/capture_logger.gd")

const TEST_TIMEOUT := 150.0
const HTTP_A := 18080
const WS_A := 18081
const HTTP_B := 18082
const WS_B := 18083
const HTTP_C := 18084
const WS_C := 18085
const GRACE := 1.5
const WEB_ROOT := "user://server_test_web"
const SECRET_FILE := "user://server_test_secret.txt"
const SECRET_MARKER := "TOP-SECRET-OUTSIDE-WEBROOT"
const INDEX_MARKER := "CREATURE-ARENA-INDEX"


# WebSocket test client: decoded messages go to inbox, and all events are also kept separately
class WsClient:
	extends RefCounted
	const SerdeRef := preload("res://scripts/net/serde.gd")
	var peer := WebSocketPeer.new()
	var inbox: Array = []
	var events: Array = []
	var received: Array = []
	var closed: bool = false

	func poll() -> void:
		if closed:
			return
		peer.poll()
		while peer.get_available_packet_count() > 0:
			var text := peer.get_packet().get_string_from_utf8()
			var json := JSON.new()
			if json.parse(text) != OK:
				continue
			var decoded: Variant = SerdeRef.decode(json.data)
			var m: Dictionary = decoded
			inbox.append(m)
			received.append(m)
			if str(m.get("t", "")) == "events":
				var evs: Array = m["events"]
				events.append_array(evs)
		if peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			closed = true

	func send(msg: Dictionary) -> void:
		peer.send_text(SerdeRef.to_json(msg))

	func is_open() -> bool:
		return peer.get_ready_state() == WebSocketPeer.STATE_OPEN

	func has(t: String) -> bool:
		for m in inbox:
			if str(m.get("t", "")) == t:
				return true
		return false

	# Takes the first message of type t out of the inbox, or returns {}.
	func take(t: String) -> Dictionary:
		for i in inbox.size():
			var m: Dictionary = inbox[i]
			if str(m.get("t", "")) == t:
				inbox.remove_at(i)
				return m
		return {}

	func count(t: String) -> int:
		var n := 0
		for m in received:
			if str(m.get("t", "")) == t:
				n += 1
		return n

	# Finds the ack of seq in the inbox.
	func has_ack(seq: int) -> bool:
		for m in inbox:
			if str(m.get("t", "")) == "ack" and int(m.get("seq", -1)) == seq:
				return true
		return false

	func take_ack(seq: int) -> Dictionary:
		for i in inbox.size():
			var m: Dictionary = inbox[i]
			if str(m.get("t", "")) == "ack" and int(m.get("seq", -1)) == seq:
				inbox.remove_at(i)
				return m
		return {}

	# Waits for a matching room message.
	func last_room() -> Dictionary:
		for i in range(received.size() - 1, -1, -1):
			var m: Dictionary = received[i]
			if str(m.get("t", "")) == "room" or str(m.get("t", "")) == "welcome":
				var r: Dictionary = m["room"]
				return r
		return {}

	func last_snapshot() -> Dictionary:
		for i in range(received.size() - 1, -1, -1):
			var m: Dictionary = received[i]
			if str(m.get("t", "")) == "snapshot":
				return m
		return {}

	func close() -> void:
		peer.close()


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var servers: Array = []
var clients: Array = []
var log_lines: Array[String] = []
var issued_tokens: Array[String] = []
var sims: Array = []
var stub_time_limit: float = 600.0
var use_real_core: bool = false
var stub_hook: Callable = Callable()  # optional func(stub_sim), called for each new stub, for example to set the winner
var fake_wall_clock: Callable = Callable()  # optional server wall clock, for the retention tests
var temp_store_paths: Array[String] = []  # co-op result files, deleted at the end
var suite_name: String = "test_server_rooms"
var _start_ms: int = 0
var _done: bool = false


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	# The test waits in real time; a frame limit keeps the count below --quit-after in
	# tests/run_all.gd
	Engine.max_fps = 100
	_start_ms = Time.get_ticks_msec()
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if not _done and Time.get_ticks_msec() - _start_ms > int(TEST_TIMEOUT * 1000.0):
		_done = true
		printerr("FAIL: %s timed out after %.0fs (%d checks, failures: %s)" % [suite_name, TEST_TIMEOUT, checks, failures])
		_shutdown()
		quit(1)
	return false


# Protocol version and the privacy filter of card_recycled.
func _unit_v3_filters() -> void:
	var cfg_text := FileAccess.get_file_as_string("res://data/server_config.json")
	var cfg: Dictionary = JSON.parse_string(cfg_text)
	_check(int(cfg.get("protocol_version", 0)) == PROTO, "tests use configured protocol version %d" % PROTO)
	var evs: Array = [{"type": "card_recycled", "side": "player", "card_id": "player_c4", "def_id": "evolve", "reason": "max_stage", "refund": 0.5}]
	var mine: Array = BattleRunner.filter_events(evs, "player")
	var theirs: Array = BattleRunner.filter_events(evs, "opponent")
	_check(str((mine[0] as Dictionary).get("def_id", "")) == "evolve", "own card_recycled keeps card details")
	_check(not (theirs[0] as Dictionary).has("card_id") and not (theirs[0] as Dictionary).has("def_id") and not (theirs[0] as Dictionary).has("reason"), "opponent card_recycled hides card id, kind and reason")
	_check(str((mine[0] as Dictionary).get("reason", "")) == "max_stage", "own card_recycled keeps reason")
	_check(str((theirs[0] as Dictionary).get("type", "")) == "card_recycled", "opponent still sees that a card was recycled")


func _run() -> void:
	_prepare_web_root()
	_unit_tests()
	_unit_v3_filters()
	var a = _start_server(HTTP_A, WS_A, {
		"countdown_seconds": 0.4, "reconnect_grace": GRACE, "max_pauses_per_seat": 1,
		"max_messages_per_second": 100, "max_rooms_per_ip_per_minute": 1000, "max_rooms": 100,
		"max_live_rooms_per_ip": 1000, "web_root": WEB_ROOT,
	})
	var b = _start_server(HTTP_B, WS_B, {
		"max_rooms_per_ip_per_minute": 2, "max_rooms": 3, "web_root": "user://does_not_exist_dir",
	})
	var c = _start_server(HTTP_C, WS_C, {"room_idle_timeout": 0.4, "max_rooms_per_ip_per_minute": 1000, "max_live_rooms_per_ip": 1000})
	_check(a != null and b != null and c != null, "servers started")
	if a != null and b != null and c != null:
		await _test_http_api()
		await _test_ws_auth()
		await _test_battle_flow(a)
		await _test_grace_forfeit()
		await _test_rematch()
		await _test_countdown_disconnect_and_guest_rejoin()
		await _test_static(a)
		await _test_http_limits(a)
		await _test_rate_limits()
		await _test_expiry()
		_test_logs()
	_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	_shutdown()
	for p in temp_store_paths:
		var abs_path := ProjectSettings.globalize_path(p)
		for f in [abs_path, abs_path + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(f)
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS %s: %d checks (%.1fs, %d frames)" % [suite_name, checks, (Time.get_ticks_msec() - _start_ms) / 1000.0, Engine.get_process_frames()])
		quit(0)
	else:
		printerr("%s: %d/%d failed" % [suite_name, failures.size(), checks])
		quit(1)


func _shutdown() -> void:
	for cl in clients:
		var w: WsClient = cl
		w.peer.close()
	clients.clear()
	for s in servers:
		s.stop()
	servers.clear()


# --- Infrastructure

func _start_server(http_port: int, ws_port: int, overrides: Dictionary):
	var base := ServerConfig.load_file(ServerConfig.DEFAULT_PATH)
	var o := overrides.duplicate()
	if not o.has("pvp_2v2_enabled"):
		o["pvp_2v2_enabled"] = true # Legacy 2v2 protocol tests opt in explicitly.
	o["http_port"] = http_port
	o["ws_port"] = ws_port
	# A result file per port, so a running service's user://coop_results.json is untouched
	if not o.has("coop_results_path"):
		o["coop_results_path"] = "user://test_coop_results_%d.json" % http_port
		if not temp_store_paths.has(str(o["coop_results_path"])):
			temp_store_paths.append(str(o["coop_results_path"]))
	var cfg := ServerConfig.merged(base, o)
	var options := {
		"bind": "127.0.0.1",
		"log_echo": false,
		"log_sink": func(line: String) -> void: log_lines.append(line),
	}
	if not use_real_core:
		options["sim_factory"] = func(rng_seed: int, draw_seeds: Dictionary, match: Dictionary):
			var s := StubSim.new(rng_seed, draw_seeds, match)
			s.time_limit = stub_time_limit
			if stub_hook.is_valid():
				stub_hook.call(s)
			sims.append(s)
			return s
	if fake_wall_clock.is_valid():
		options["wall_clock"] = fake_wall_clock
	var srv = GameServer.new(cfg, options)
	if srv.start() != OK:
		return null
	servers.append(srv)
	return srv


func _pump() -> void:
	for s in servers:
		s.poll()
	for cl in clients:
		var w: WsClient = cl
		w.poll()


func _wait(cond: Callable, timeout: float = 3.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while true:
		_pump()
		if cond.call():
			return true
		if Time.get_ticks_msec() - t0 > int(timeout * 1000.0):
			return false
		await process_frame
	return false


func _sleep(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		_pump()
		await process_frame


# Raw HTTP request. Returns {status, headers, body (String), raw_body (PackedByteArray), json}.
func _raw_http(port: int, raw: PackedByteArray, timeout: float = 5.0) -> Dictionary:
	var tcp := StreamPeerTCP.new()
	if tcp.connect_to_host("127.0.0.1", port) != OK:
		return {"status": 0}
	var t0 := Time.get_ticks_msec()
	while true:
		_pump()
		tcp.poll()
		if tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			break
		if tcp.get_status() == StreamPeerTCP.STATUS_ERROR or Time.get_ticks_msec() - t0 > 2000:
			return {"status": 0}
		await process_frame
	if not raw.is_empty():
		tcp.put_data(raw)
	var buf := PackedByteArray()
	t0 = Time.get_ticks_msec()
	while true:
		_pump()
		tcp.poll()
		# After the peer closes, poll leaves CONNECTED only once no data remains, so check the
		# status first
		if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			break
		var n := tcp.get_available_bytes()
		if n > 0:
			var res: Array = tcp.get_partial_data(n)
			var chunk: PackedByteArray = res[1]
			buf.append_array(chunk)
		if Time.get_ticks_msec() - t0 > int(timeout * 1000.0):
			tcp.disconnect_from_host()
			return {"status": -1, "partial": buf.size()}
		await process_frame
	return _parse_response(buf)


static func _parse_response(buf: PackedByteArray) -> Dictionary:
	var sep := -1
	for i in range(0, buf.size() - 3):
		if buf[i] == 13 and buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10:
			sep = i
			break
	if sep < 0:
		return {"status": 0, "raw": buf.get_string_from_utf8()}
	var head := buf.slice(0, sep).get_string_from_ascii()
	var lines := head.split("\r\n")
	var parts := lines[0].split(" ")
	var headers := {}
	for i in range(1, lines.size()):
		var colon := lines[i].find(":")
		if colon > 0:
			headers[lines[i].substr(0, colon).strip_edges().to_lower()] = lines[i].substr(colon + 1).strip_edges()
	var raw_body := buf.slice(sep + 4)
	var body := raw_body.get_string_from_utf8()
	var json := JSON.new()
	var parsed: Variant = null
	if json.parse(body) == OK:
		parsed = json.data
	return {"status": int(parts[1]) if parts.size() > 1 else 0, "headers": headers, "body": body, "raw_body": raw_body, "json": parsed if parsed is Dictionary else {}}


func _http(port: int, method: String, path: String, headers: Dictionary = {}, body: String = "") -> Dictionary:
	var req := "%s %s HTTP/1.1\r\nHost: 127.0.0.1:%d\r\n" % [method, path, port]
	for k in headers:
		req += "%s: %s\r\n" % [str(k), str(headers[k])]
	var body_bytes := body.to_utf8_buffer()
	if method == "POST" or not body.is_empty():
		req += "Content-Length: %d\r\n" % body_bytes.size()
	req += "\r\n"
	var raw := req.to_utf8_buffer()
	raw.append_array(body_bytes)
	return await _raw_http(port, raw)


func _api(port: int, method: String, path: String, body: Variant = null, token: String = "", extra: Dictionary = {}) -> Dictionary:
	var headers := {"Content-Type": "application/json"}
	if not token.is_empty():
		headers["Authorization"] = "Bearer " + token
	headers.merge(extra, true)
	var text := "" if body == null else JSON.stringify(body)
	var res := await _http(port, method, path, headers, text)
	var j: Dictionary = res.get("json", {})
	for key in ["session_token", "invite_token", "resume_ticket"]:
		if j.has(key):
			issued_tokens.append(str(j[key]))
	return res


func _create_room(port: int = HTTP_A, extra: Dictionary = {}) -> Dictionary:
	var res := await _api(port, "POST", "/api/rooms", {"protocol_version": PROTO}, "", extra)
	var j: Dictionary = res.get("json", {})
	return j


func _join_room(invite: String, port: int = HTTP_A, extra: Dictionary = {}) -> Dictionary:
	return await _api(port, "POST", "/api/rooms/join", {"protocol_version": PROTO, "invite_token": invite}, "", extra)


func _ws_open(ws_port: int) -> WsClient:
	var w := WsClient.new()
	clients.append(w)
	w.peer.connect_to_url("ws://127.0.0.1:%d" % ws_port)
	await _wait(func() -> bool: return w.is_open() or w.closed, 3.0)
	return w


func _ws_hello(ws_port: int, room_id: String, token: String, caps: Array = []) -> WsClient:
	var w := await _ws_open(ws_port)
	var hello := {"t": "hello", "v": PROTO, "room_id": room_id, "session_token": token}
	if not caps.is_empty():
		hello["caps"] = caps
	w.send(hello)
	var ok := await _wait(func() -> bool: return w.has("welcome") or w.closed, 3.0)
	_check(ok and w.has("welcome"), "hello accepted for room %s" % room_id.left(6))
	return w


func _drop(w: WsClient) -> void:
	w.peer.close()
	clients.erase(w)
	await _wait(func() -> bool:
		w.peer.poll()
		return w.peer.get_ready_state() == WebSocketPeer.STATE_CLOSED, 2.0)


# Creates, joins, connects and readies both seats until both get start. Returns {room_id, host,
# guest, host_token, guest_token, invite}.
func _setup_playing(http_port: int = HTTP_A, ws_port: int = WS_A) -> Dictionary:
	var created := await _create_room(http_port)
	var joined := await _join_room(str(created.get("invite_token", "")), http_port)
	var jj: Dictionary = joined.get("json", {})
	var room_id := str(created.get("room_id", ""))
	var host := await _ws_hello(ws_port, room_id, str(created.get("session_token", "")))
	var guest := await _ws_hello(ws_port, room_id, str(jj.get("session_token", "")))
	host.send({"t": "ready", "seq": 1, "ready": true})
	guest.send({"t": "ready", "seq": 1, "ready": true})
	var ok := await _wait(func() -> bool: return host.has("start") and guest.has("start"), 5.0)
	_check(ok, "both seats receive start")
	return {
		"room_id": room_id, "host": host, "guest": guest,
		"host_token": str(created.get("session_token", "")), "guest_token": str(jj.get("session_token", "")),
		"invite": str(created.get("invite_token", "")),
	}


static func _is_hex(s: String, n: int) -> bool:
	if s.length() != n:
		return false
	for i in s.length():
		if not "0123456789abcdef".contains(s[i]):
			return false
	return true


# --- Unit checks

func _unit_tests() -> void:
	# Event filter: the opponent's card_drawn and signature_ready lose the card, card_rejected
	# reaches only its player, the original is unchanged
	var card := {"card_id": "player_c1", "def_id": "shield"}
	var evs: Array = [
		{"type": "card_drawn", "side": "player", "card": card, "reason": "start", "tick": 0, "time": 0.0},
		{"type": "signature_ready", "side": "player", "unit_id": "player_0", "card": card, "tick": 0, "time": 0.0},
		{"type": "card_rejected", "side": "player", "card_id": "player_c1", "reason": "invalid_target", "tick": 1, "time": 0.0},
		{"type": "card_played", "side": "player", "card_id": "player_c1", "tick": 1, "time": 0.0},
	]
	var for_opp := BattleRunner.filter_events(evs, "opponent")
	var for_me := BattleRunner.filter_events(evs, "player")
	_check(for_opp.size() == 3 and for_me.size() == 4, "card_rejected only to owner")
	_check(not for_opp[0].has("card") and not for_opp[1].has("card"), "private card stripped for opponent")
	_check(str(for_opp[1].get("unit_id", "")) == "player_0", "signature_ready public part kept")
	_check(for_me[0].has("card") and for_me[1].has("card"), "owner keeps private card")
	var e0: Dictionary = evs[0]
	_check(e0.has("card"), "filter does not mutate source events")
	var groups := BattleRunner.group_by_tick(for_me, 0)
	_check(groups.size() == 2 and int(groups[0]["tick"]) == 0 and int(groups[1]["tick"]) == 1, "events grouped per tick")

	# Configuration: command line overrides
	var parsed := ServerConfig.parse_args(PackedStringArray([
		"--http-port=9000", "--ws-port=9001", "--web-root=/srv/web", "--public-ws-url=wss://x.example/ws",
		"--config=res://data/server_config.json", "--reconnect-grace=12.5", "--bogus=1", "--http-port=abc",
	]))
	var ov: Dictionary = parsed["overrides"]
	_check(int(ov.get("http_port", 0)) == 9000 and int(ov.get("ws_port", 0)) == 9001, "cli ports parsed")
	_check(str(ov.get("web_root", "")) == "/srv/web" and str(ov.get("public_ws_url", "")) == "wss://x.example/ws", "cli strings parsed")
	_check(is_equal_approx(float(ov.get("reconnect_grace", 0.0)), 12.5), "cli float key parsed")
	var errs: Array = parsed["errors"]
	_check(errs.size() == 2, "unknown / malformed cli options reported: %s" % [errs])
	var file_cfg := ServerConfig.load_file(ServerConfig.DEFAULT_PATH)
	_check(not file_cfg.has("error") and int(file_cfg["protocol_version"]) == PROTO, "server_config.json loads")
	_check(file_cfg.get("pvp_2v2_enabled") == false and ServerConfig.coerce("true", false) == true and ServerConfig.coerce("false", false) == false, "four-player PvP is disabled by default but can be enabled explicitly")
	var bool_cli := ServerConfig.parse_args(PackedStringArray(["--pvp-2v2-enabled=true", "--pvp-2v2-enabled=maybe"]))
	_check(bool_cli["overrides"].get("pvp_2v2_enabled") == true and (bool_cli["errors"] as Array).size() == 1, "boolean room-mode override is validated")
	var paused_manager = RoomManager.new(file_cfg, ServerLog.new(), func(_seed: int, _draw: Dictionary, _match: Dictionary): return null)
	var paused: Dictionary = paused_manager.create_room("127.0.0.1", 1.0, "2v2")
	_check(int(paused.get("status", 0)) == 400 and str((paused.get("body", {}) as Dictionary).get("error", "")) == "mode_unavailable", "new 2v2 PvP rooms are refused")

	# Last-resort redaction in logs
	var lines: Array[String] = []
	var l := ServerLog.new()
	l.echo = false
	l.sink = func(line: String) -> void: lines.append(line)
	var fake := "ab".repeat(32)
	l.info("unit", "", {"session_token": fake, "invite_token": fake, "note": "x" + fake, "nested": {"authorization": "Bearer " + fake}})
	_check(lines.size() == 1 and not lines[0].contains(fake) and not lines[0].contains("session_token"), "log scrubs token-like values: %s" % [lines])
	var rec: Variant = JSON.parse_string(lines[0])
	_check(rec is Dictionary and str(rec.get("ts", "")).ends_with("Z") and rec.has("level") and rec.has("event") and rec.has("room_id"), "log line is JSON with ts/level/event/room_id")

	# Static path normalisation
	_check(HttpRouter.normalize_static_path("/") == "", "root path")
	_check(HttpRouter.normalize_static_path("/a/./b.js") == "a/b.js", "dot segments dropped")
	for bad in ["/../x", "/%2e%2e/x", "/a/../../x", "/..%2fx", "/.godot/x", "/a\\b", "/%00x", "/c:/x"]:
		_check(HttpRouter.normalize_static_path(bad) == HttpRouter.null_path(), "traversal rejected: %s" % bad)


# --- HTTP API

func _test_http_api() -> void:
	var health := await _http(HTTP_A, "GET", "/healthz")
	var hj: Dictionary = health["json"]
	_check(int(health["status"]) == 200 and bool(hj.get("ok", false)) and int(hj.get("protocol_version", 0)) == PROTO, "healthz")

	var pre := await _http(HTTP_A, "OPTIONS", "/api/rooms", {"Origin": "http://localhost:9999", "Access-Control-Request-Method": "POST"})
	var ph: Dictionary = pre.get("headers", {})
	_check(int(pre["status"]) == 204 and str(ph.get("access-control-allow-origin", "")) == "*", "CORS preflight 204")
	_check(str(ph.get("access-control-allow-headers", "")).contains("Authorization") and str(ph.get("access-control-allow-headers", "")).contains("Content-Type"), "CORS allows Authorization, Content-Type")

	var vm := await _api(HTTP_A, "POST", "/api/rooms", {"protocol_version": PROTO + 1})
	var vmj: Dictionary = vm["json"]
	_check(int(vm["status"]) == 400 and str(vmj.get("error", "")) == "version_mismatch" and int(vmj.get("protocol_version", 0)) == PROTO, "create version_mismatch 400")
	_check(str(vm["headers"].get("access-control-allow-origin", "")) == "*", "CORS header on API error")
	var nv := await _api(HTTP_A, "POST", "/api/rooms", {})
	_check(int(nv["status"]) == 400 and str(nv["json"].get("error", "")) == "version_mismatch", "create without version -> version_mismatch")
	var bad := await _http(HTTP_A, "POST", "/api/rooms", {"Content-Type": "application/json"}, "not json")
	_check(int(bad["status"]) == 400, "malformed body 400")

	var created := await _create_room()
	var room_id := str(created.get("room_id", ""))
	var host_token := str(created.get("session_token", ""))
	var invite := str(created.get("invite_token", ""))
	_check(_is_hex(room_id, 32), "room_id is 16-byte hex")
	_check(_is_hex(host_token, 64) and _is_hex(invite, 64) and host_token != invite, "session/invite tokens are distinct 32-byte hex")
	_check(str(created.get("seat", "")) == "s0" and str(created.get("side", "")) == "player" and str(created.get("team", "")) == "A" and str(created.get("mode", "")) == "1v1", "creator is s0/player/A in 1v1")
	_check(_is_hex(str(created.get("resume_ticket", "")), 64) and str(created.get("resume_ticket", "")) != host_token, "create returns a separate resume_ticket")
	_check(str(created.get("invite_path", "")) == "/join/" + invite, "invite_path")
	_check(str(created.get("ws_url", "")) == "ws://127.0.0.1:%d" % WS_A, "ws_url from Host header: %s" % created.get("ws_url", ""))
	_check(int(created.get("protocol_version", 0)) == PROTO, "create response has protocol_version")

	var jvm := await _api(HTTP_A, "POST", "/api/rooms/join", {"protocol_version": 9, "invite_token": invite})
	_check(int(jvm["status"]) == 400 and str(jvm["json"].get("error", "")) == "version_mismatch", "join version_mismatch 400")
	var unknown := await _join_room("cd".repeat(32))
	_check(int(unknown["status"]) == 404 and str(unknown["json"].get("error", "")) == "invite_not_found", "unknown invite 404")
	var garbage := await _join_room("../../etc")
	_check(int(garbage["status"]) == 404, "malformed invite 404")

	var joined := await _join_room(invite)
	var jj: Dictionary = joined["json"]
	_check(int(joined["status"]) == 200 and str(jj.get("seat", "")) == "s1" and str(jj.get("side", "")) == "opponent" and str(jj.get("team", "")) == "B" and _is_hex(str(jj.get("resume_ticket", "")), 64), "guest joins 200 as s1/opponent/B with resume_ticket")
	_check(_is_hex(str(jj.get("session_token", "")), 64) and str(jj.get("session_token", "")) != host_token, "guest gets own session token")
	_check(str(jj.get("ws_url", "")) == "ws://127.0.0.1:%d" % WS_A, "join ws_url")
	var third := await _join_room(invite)
	_check(int(third["status"]) == 409 and str(third["json"].get("error", "")) == "room_full", "third player 409 room_full")

	var path := "/api/rooms/" + room_id
	var noauth := await _api(HTTP_A, "GET", path)
	_check(int(noauth["status"]) == 401 and str(noauth["json"].get("error", "")) == "unauthorized", "GET room without token 401")
	var wrong := await _api(HTTP_A, "GET", path, null, "ef".repeat(32))
	_check(int(wrong["status"]) == 401, "GET room wrong token 401")
	var inv_as_session := await _api(HTTP_A, "GET", path, null, invite)
	_check(int(inv_as_session["status"]) == 401, "invite token is not a session token")
	var ok_get := await _api(HTTP_A, "GET", path, null, host_token)
	var room: Dictionary = ok_get["json"].get("room", {})
	_check(int(ok_get["status"]) == 200 and str(room.get("state", "")) == "both_joined", "GET room state both_joined")
	_check(_room_shape_ok(room), "RoomState shape: %s" % [room])
	var unknown_room := await _api(HTTP_A, "GET", "/api/rooms/" + "0".repeat(32), null, host_token)
	_check(int(unknown_room["status"]) == 404 and str(unknown_room["json"].get("error", "")) == "room_not_found", "unknown room 404")

	# Credentials of another room give no access
	var other := await _create_room()
	var cross := await _api(HTTP_A, "GET", path, null, str(other.get("session_token", "")))
	_check(int(cross["status"]) == 401, "token of another room rejected")
	# The host leaving the lobby closes the room: the invite gives 410 and the credentials are void
	var left := await _api(HTTP_A, "POST", "/api/rooms/%s/leave" % str(other.get("room_id", "")), null, str(other.get("session_token", "")))
	_check(int(left["status"]) == 200 and str(left["json"].get("room", {}).get("state", "")) == "closed", "host leave closes waiting room")
	var gone := await _join_room(str(other.get("invite_token", "")))
	_check(int(gone["status"]) == 410 and str(gone["json"].get("error", "")) == "room_closed", "join closed room 410")
	var after := await _api(HTTP_A, "GET", "/api/rooms/" + str(other.get("room_id", "")), null, str(other.get("session_token", "")))
	_check(int(after["status"]) == 401, "left seat token invalidated")
	var nf := await _api(HTTP_A, "GET", "/api/nothing")
	_check(int(nf["status"]) == 404, "unknown api path 404")
	var mna := await _api(HTTP_A, "GET", "/api/rooms")
	_check(int(mna["status"]) == 405, "wrong method 405")


func _room_shape_ok(room: Dictionary) -> bool:
	for k in ["room_id", "state", "protocol_version", "seats", "paused", "pause_seat", "grace_left", "result", "rematch"]:
		if not room.has(k):
			return false
	var seats: Dictionary = room["seats"]
	for k in ["mode", "draining"]:
		if not room.has(k):
			return false
	for s in ["s0", "s1"]:
		if not seats.has(s):
			return false
		var seat: Dictionary = seats[s]
		for k in ["joined", "connected", "ready", "side", "team", "is_host", "pauses_used"]:
			if not seat.has(k):
				return false
	var rm: Dictionary = room["rematch"]
	return rm.has("s0") and rm.has("s1") and str(seats["s0"]["side"]) == "player" and str(seats["s1"]["side"]) == "opponent" and bool(seats["s0"]["is_host"]) and not bool(seats["s1"]["is_host"]) and str(seats["s0"]["team"]) == "A" and str(seats["s1"]["team"]) == "B"


# --- WebSocket authentication

func _test_ws_auth() -> void:
	var created := await _create_room()
	var room_id := str(created.get("room_id", ""))
	var host_token := str(created.get("session_token", ""))

	var w1 := await _ws_open(WS_A)
	w1.send({"t": "hello", "v": PROTO + 1, "room_id": room_id, "session_token": host_token})
	await _wait(func() -> bool: return w1.closed, 3.0)
	var e1 := w1.take("error")
	_check(str(e1.get("code", "")) == "version_mismatch" and w1.closed, "ws hello version_mismatch then closed")

	var w2 := await _ws_open(WS_A)
	w2.send({"t": "hello", "v": PROTO, "room_id": room_id, "session_token": "00".repeat(32)})
	await _wait(func() -> bool: return w2.closed, 3.0)
	_check(str(w2.take("error").get("code", "")) == "unauthorized" and w2.closed, "ws hello bad token unauthorized")

	var w3 := await _ws_open(WS_A)
	w3.send({"t": "ping", "ts": 1})
	await _wait(func() -> bool: return w3.closed, 3.0)
	_check(str(w3.take("error").get("code", "")) == "unauthorized" and w3.closed, "ws first message must be hello")

	var w4 := await _ws_open(WS_A)
	w4.peer.send_text("{not json")
	await _wait(func() -> bool: return w4.closed, 3.0)
	_check(str(w4.take("error").get("code", "")) == "bad_message" and w4.closed, "ws garbage -> bad_message")

	# Valid credentials for a closed room give room_closed
	var r2 := await _create_room()
	var j2 := await _join_room(str(r2.get("invite_token", "")))
	await _api(HTTP_A, "POST", "/api/rooms/%s/leave" % str(r2.get("room_id", "")), null, str(r2.get("session_token", "")))
	var w5 := await _ws_open(WS_A)
	w5.send({"t": "hello", "v": PROTO, "room_id": str(r2.get("room_id", "")), "session_token": str(j2["json"].get("session_token", ""))})
	await _wait(func() -> bool: return w5.closed, 3.0)
	_check(str(w5.take("error").get("code", "")) == "room_closed", "ws hello to closed room -> room_closed")

	# Normal hello
	var ok := await _ws_hello(WS_A, room_id, host_token)
	var welcome := ok.take("welcome")
	_check(str(welcome.get("seat", "")) == "s0" and str(welcome.get("side", "")) == "player" and str(welcome.get("team", "")) == "A" and int(welcome.get("last_seq", -1)) == 0, "welcome fields")
	_check(str(welcome.get("room", {}).get("state", "")) == "waiting_for_guest", "welcome room state waiting_for_guest")
	ok.send({"t": "ready", "seq": 1, "ready": true})
	await _wait(func() -> bool: return ok.has_ack(1), 2.0)
	var ack := ok.take_ack(1)
	await _wait(func() -> bool: return bool(ok.last_room().get("seats", {}).get("s0", {}).get("ready", false)), 2.0)
	_check(bool(ack.get("ok", false)) and str(ok.last_room().get("state", "")) == "waiting_for_guest" and bool(ok.last_room()["seats"]["s0"]["ready"]), "v3: ready while waiting for players accepted, no countdown")
	await _drop(ok)


# --- Main battle flow

func _test_battle_flow(_srv) -> void:
	var created := await _create_room()
	var joined := await _join_room(str(created.get("invite_token", "")))
	var room_id := str(created.get("room_id", ""))
	var host_token := str(created.get("session_token", ""))
	var guest_token := str(joined["json"].get("session_token", ""))
	var host := await _ws_hello(WS_A, room_id, host_token)
	var guest := await _ws_hello(WS_A, room_id, guest_token)
	_check(str(guest.take("welcome").get("side", "")) == "opponent", "guest welcome side opponent")

	# Ready, countdown, cancel, ready again, start
	host.send({"t": "ready", "seq": 1, "ready": true})
	await _wait(func() -> bool: return host.has_ack(1) and bool(guest.last_room().get("seats", {}).get("s0", {}).get("ready", false)), 2.0)
	_check(bool(host.take_ack(1).get("ok", false)), "host ready ack ok")
	guest.send({"t": "ready", "seq": 1, "ready": true})
	var cd := await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "countdown", 2.0)
	_check(cd and host.last_room().has("countdown_left"), "both ready -> countdown with countdown_left")
	host.send({"t": "ready", "seq": 2, "ready": false})
	var back := await _wait(func() -> bool: return str(guest.last_room().get("state", "")) == "both_joined", 2.0)
	_check(back and not host.last_room().has("countdown_left"), "unready during countdown -> both_joined")
	host.send({"t": "ready", "seq": 3, "ready": true})
	var started := await _wait(func() -> bool: return host.has("start") and guest.has("start"), 4.0)
	_check(started, "countdown -> playing, start sent")
	var start := host.take("start")
	_check(bool(start.get("seed_hidden", false)) and int(start.get("tick_rate", 0)) > 0 and start.has("config_version"), "start fields")
	_check(str(host.last_room().get("state", "")) == "playing", "room playing")
	await _wait(func() -> bool: return not host.last_snapshot().is_empty() and not guest.last_snapshot().is_empty(), 2.0)

	var sim = null if use_real_core else sims[sims.size() - 1]
	await _check_privacy(host, guest)

	# Plays: accepted; a repeated seq is not executed again; the same card is refused; an illegal
	# target is refused
	var hs: Dictionary = host.last_snapshot()["state"]
	var hand: Array = hs.get("hand", [])
	var card := _pick_card(hand, ["shield", "swap", "evolve", "partner"])
	_check(not card.is_empty(), "host has a playable card")
	if not use_real_core:
		var balls_before: int = int(sim.pokeballs["player"])
		host.send({"t": "play_card", "seq": 4, "card_id": card["card_id"], "target": {}})
		await _wait(func() -> bool: return host.has_ack(4), 2.0)
		var a4 := host.take_ack(4)
		_check(bool(a4.get("ok", false)) and str(a4.get("reason", "x")) == "", "play_card ok")
		_check(sim.play_count == 1 and int(sim.pokeballs["player"]) <= balls_before, "card executed once, pokeball spent")
		var balls_after: int = int(sim.pokeballs["player"])
		await _wait(func() -> bool: return _count_events(guest, "card_played") >= 1, 2.0)
		host.send({"t": "play_card", "seq": 4, "card_id": card["card_id"], "target": {}})
		await _wait(func() -> bool: return host.has_ack(4), 2.0)
		var dup := host.take_ack(4)
		_check(dup == a4, "duplicate seq returns identical ack: %s vs %s" % [dup, a4])
		await _sleep(0.1)
		_check(sim.play_count == 1, "duplicate seq not executed again")
		_check(int(sim.pokeballs["player"]) >= balls_after, "no second pokeball deduction")
		_check(_count_events(guest, "card_played") == 1, "opponent sees exactly one card_played")
		host.send({"t": "play_card", "seq": 5, "card_id": card["card_id"], "target": {}})
		await _wait(func() -> bool: return host.has_ack(5), 2.0)
		var a5 := host.take_ack(5)
		_check(not bool(a5.get("ok", true)) and str(a5.get("reason", "")) == "card_not_in_hand", "same card twice -> card_not_in_hand")
		var terrain := _pick_card(hand, ["terrain"])
		host.send({"t": "play_card", "seq": 6, "card_id": terrain.get("card_id", ""), "target": {"point": Vector2(9999, 9999)}})
		host.send({"t": "play_card", "seq": 7, "card_id": terrain.get("card_id", ""), "target": "nope"})
		host.send({"t": "play_card", "seq": 8, "card_id": terrain.get("card_id", ""), "target": {"point": "1,2"}})
		await _wait(func() -> bool: return host.has_ack(6) and host.has_ack(7) and host.has_ack(8), 2.0)
		_check(str(host.take_ack(6).get("reason", "")) == "invalid_target", "out-of-field point -> invalid_target")
		_check(str(host.take_ack(7).get("reason", "")) == "bad_message", "non-dict target -> bad_message ack")
		_check(str(host.take_ack(8).get("reason", "")) == "bad_message", "non-Vector2 point -> bad_message ack")
		guest.send({"t": "play_card", "seq": 2, "card_id": terrain.get("card_id", ""), "target": {}})
		await _wait(func() -> bool: return guest.has_ack(2), 2.0)
		_check(str(guest.take_ack(2).get("reason", "")) == "card_not_in_hand", "cannot play opponent's card")
		_check(sim.play_count == 1, "rejected plays change nothing")
		# Signature card (in hand after tick 20): invalid_target without a point, accepted with one
		await _wait(func() -> bool: return _find_kind(sim.get_hand("player"), "signature") != "", 3.0)
		var sig := _find_kind(sim.get_hand("player"), "signature")
		host.send({"t": "play_card", "seq": 9, "card_id": sig, "target": {}})
		host.send({"t": "play_card", "seq": 10, "card_id": sig, "target": {"point": Vector2(200, 150)}})
		await _wait(func() -> bool: return host.has_ack(9) and host.has_ack(10), 2.0)
		_check(str(host.take_ack(9).get("reason", "")) == "invalid_target", "signature without point rejected")
		_check(bool(host.take_ack(10).get("ok", false)), "signature with point accepted (Vector2 via serde)")
	else:
		await _real_core_play(host, guest, card)

	# Intents that do not fit the state
	host.send({"t": "ready", "seq": 11, "ready": true})
	host.send({"t": "rematch", "seq": 12})
	host.send({"t": "ready", "seq": 13, "ready": "yes"})
	await _wait(func() -> bool: return host.has_ack(11) and host.has_ack(12) and host.has_ack(13), 2.0)
	_check(str(host.take_ack(11).get("reason", "")) == "invalid_state", "ready during playing rejected")
	_check(str(host.take_ack(12).get("reason", "")) == "invalid_state", "rematch during playing rejected")
	_check(str(host.take_ack(13).get("reason", "")) == "bad_message", "non-bool ready -> bad_message ack")
	host.send({"t": "play_card", "seq": "abc", "card_id": "x"})
	host.send({"t": "nonsense", "seq": 14})
	await _wait(func() -> bool: return host.count("error") >= 2, 2.0)
	_check(host.count("error") >= 2 and host.is_open(), "bad seq / unknown type -> error, connection kept")
	host.send({"t": "ping", "ts": 12345})
	await _wait(func() -> bool: return host.has("pong"), 2.0)
	_check(int(host.take("pong").get("ts", 0)) == 12345, "ping -> pong echoes ts")

	# An old seq outside the cache gives stale_seq, inside it the original ack
	await _sleep(1.05)
	for i in 66:
		host.send({"t": "rematch", "seq": 100 + i})
	await _wait(func() -> bool: return host.has_ack(165), 3.0)
	for i in 66:
		host.take_ack(100 + i)
	host.send({"t": "rematch", "seq": 101})
	host.send({"t": "rematch", "seq": 165})
	host.send({"t": "rematch", "seq": 50})
	await _wait(func() -> bool: return host.has_ack(101) and host.has_ack(165) and host.has_ack(50), 2.0)
	_check(str(host.take_ack(101).get("reason", "")) == "stale_seq", "evicted seq -> stale_seq")
	_check(str(host.take_ack(165).get("reason", "")) == "invalid_state", "cached seq -> original ack")
	_check(str(host.take_ack(50).get("reason", "")) == "stale_seq", "old seq -> stale_seq")

	# Messages above the limit per second are dropped with one rate_limited per window
	await _sleep(1.05)
	var pongs_before := host.count("pong")
	var errors_before := host.count("error")
	for i in 150:
		host.send({"t": "ping", "ts": i})
	await _wait(func() -> bool: return host.count("pong") - pongs_before >= 100 and host.count("error") > errors_before, 3.0)
	await _sleep(0.1)
	_check(host.count("pong") - pongs_before == 100, "only max_messages_per_second processed: %d" % (host.count("pong") - pongs_before))
	_check(host.count("error") - errors_before == 1 and _last_error(host) == "rate_limited", "one rate_limited error per window")
	_check(host.is_open(), "rate-limited client stays connected")
	await _sleep(1.05)
	host.send({"t": "ping", "ts": 7})
	await _wait(func() -> bool: return host.count("pong") - pongs_before > 100, 2.0)
	_check(host.count("pong") - pongs_before == 101, "messages accepted again after window")

	if not use_real_core:
		host = await _test_pause_and_reconnect(room_id, host, guest, host_token, sim)
	else:
		host = await _test_pause_and_reconnect_generic(room_id, host, guest, host_token)

	# Leaving during a battle forfeits at once
	guest.send({"t": "leave", "seq": 20})
	var fin := await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "finished", 2.0)
	var result: Dictionary = host.last_room().get("result", {})
	_check(fin and str(result.get("reason", "")) == "forfeit" and str(result.get("winner_team", "")) == "A" and str(result.get("winner_side", "")) == "player" and str(result.get("forfeit_seat", "")) == "s1", "leave during play -> forfeit: %s" % [result])
	_check(not bool(host.last_room()["seats"]["s1"]["joined"]), "opponent shown as left")
	await _wait(func() -> bool: return guest.closed, 2.0)
	_check(guest.closed, "leaver connection closed")
	host.send({"t": "rematch", "seq": 200})
	await _wait(func() -> bool: return host.has_ack(200), 2.0)
	_check(str(host.take_ack(200).get("reason", "")) == "opponent_left", "rematch after opponent left rejected")
	var gone := await _api(HTTP_A, "GET", "/api/rooms/" + room_id, null, guest_token)
	_check(int(gone["status"]) == 401, "leaver session token invalidated")
	host.send({"t": "leave", "seq": 201})
	await _wait(func() -> bool: return host.closed, 2.0)
	var closed_check := await _join_room(str(created.get("invite_token", "")))
	_check(int(closed_check["status"]) == 410, "both left -> room closed (410)")


func _check_privacy(host: WsClient, guest: WsClient) -> void:
	var hs: Dictionary = host.last_snapshot()["state"]
	var gs: Dictionary = guest.last_snapshot()["state"]
	var host_hand: Array = hs.get("hand", [])
	var guest_hand: Array = gs.get("hand", [])
	_check(not host_hand.is_empty() and not guest_hand.is_empty(), "each side sees own hand in snapshot")
	var host_ids := {}
	for c in host_hand:
		host_ids[str(c["card_id"])] = true
	var leaked := false
	for c in guest_hand:
		if host_ids.has(str(c["card_id"])):
			leaked = true
	_check(not leaked, "guest snapshot has no host cards")
	var gtext := JSON.stringify(Serde.encode(gs))
	for id in host_ids:
		_check(not gtext.contains('"%s"' % id), "host card id %s not in guest snapshot" % id)
	var sides: Dictionary = gs.get("sides", {})
	_check(int(sides.get("player", {}).get("hand_count", -1)) == host_hand.size(), "guest sees host hand_count only")
	_check(gs.has("units") and gs.has("sides") and gs.has("tick"), "snapshot shape")
	# The opponent's draw has no card field
	var saw_public := false
	var leaked_ev := false
	for ev in guest.events:
		var e: Dictionary = ev
		if str(e.get("type", "")) in ["card_drawn", "signature_ready"] and str(e.get("side", "")) == "player":
			saw_public = true
			if e.has("card"):
				leaked_ev = true
		if str(e.get("type", "")) == "card_rejected" and str(e.get("side", "")) == "player":
			leaked_ev = true
	_check(saw_public or not host_hand.is_empty(), "initial hand is available through the seat snapshot")
	_check(not leaked_ev, "guest never receives host private card fields")
	var own_has_card := false
	for ev in host.events:
		var e: Dictionary = ev
		if str(e.get("type", "")) == "card_drawn" and str(e.get("side", "")) == "player" and e.has("card"):
			own_has_card = true
	_check(own_has_card or not host_hand.is_empty(), "host receives own hand through snapshot or draw event")


func _test_pause_and_reconnect(room_id: String, host: WsClient, guest: WsClient, host_token: String, sim) -> WsClient:
	var last_seq_expected := 165  # highest seq the server has handled from the host
	await _drop(host)
	var paused := await _wait(func() -> bool: return guest.has("paused"), 2.0)
	var pm := guest.take("paused")
	_check(paused and str(pm.get("seat", "")) == "s0" and float(pm.get("grace_left", 0.0)) > 0.0, "disconnect -> opponent gets paused")
	await _wait(func() -> bool: return bool(guest.last_room().get("paused", false)), 1.0)
	var room := guest.last_room()
	_check(bool(room.get("paused", false)) and str(room.get("pause_seat", "")) == "s0" and int(room["seats"]["s0"]["pauses_used"]) == 1, "RoomState paused/pause_seat/pauses_used")
	var t0: int = sim.tick
	await _sleep(0.3)
	_check(sim.tick == t0, "sim not advanced while paused")
	guest.send({"t": "play_card", "seq": 3, "card_id": "opponent_c1", "target": {}})
	await _wait(func() -> bool: return guest.has_ack(3), 2.0)
	_check(str(guest.take_ack(3).get("reason", "")) == "paused", "play_card while paused -> paused")
	var host2 := await _ws_hello(WS_A, room_id, host_token)
	var welcome := host2.take("welcome")
	_check(int(welcome.get("last_seq", -1)) == last_seq_expected, "welcome.last_seq after reconnect: %s" % welcome.get("last_seq", -1))
	_check(not bool(welcome.get("room", {}).get("paused", true)), "welcome room already resumed")
	await _wait(func() -> bool: return host2.has("snapshot") and guest.has("resumed"), 2.0)
	_check(guest.has("resumed"), "opponent gets resumed")
	_check(host2.has("start"), "reconnected client gets start")
	var snap: Dictionary = host2.take("snapshot")
	var st: Dictionary = snap.get("state", {})
	_check(st.has("units") and st.has("hand") and not (st["hand"] as Array).is_empty(), "reconnect gets full snapshot with own hand")
	await _sleep(0.2)
	_check(sim.tick > t0, "sim advances after resume")
	# With all pauses used (max_pauses_per_seat = 1) another disconnect does not pause
	var paused_before := guest.count("paused")
	await _drop(host2)
	await _wait(func() -> bool: return not bool(guest.last_room().get("seats", {}).get("s0", {}).get("connected", true)), 2.0)
	var t1: int = sim.tick
	await _sleep(0.3)
	_check(guest.count("paused") == paused_before and not bool(guest.last_room().get("paused", true)), "no pause after pauses exhausted")
	_check(sim.tick > t1, "battle continues while exhausted seat is away")
	var host3 := await _ws_hello(WS_A, room_id, host_token)
	host3.take("welcome")
	return host3


# Disconnect and reconnect on the real core, without reading the sim's internals.
func _test_pause_and_reconnect_generic(room_id: String, host: WsClient, guest: WsClient, host_token: String) -> WsClient:
	await _drop(host)
	var paused := await _wait(func() -> bool: return guest.has("paused"), 2.0)
	_check(paused, "real core: disconnect -> paused")
	var host2 := await _ws_hello(WS_A, room_id, host_token)
	await _wait(func() -> bool: return host2.has("snapshot") and guest.has("resumed"), 2.0)
	_check(guest.has("resumed") and host2.has("snapshot"), "real core: reconnect -> resumed + snapshot")
	return host2


func _real_core_play(host: WsClient, guest: WsClient, card: Dictionary) -> void:
	var target := _target_for(card)
	host.send({"t": "play_card", "seq": 4, "card_id": card.get("card_id", ""), "target": target})
	await _wait(func() -> bool: return host.has_ack(4), 2.0)
	var a4 := host.take_ack(4)
	print("real core play_card ack: ", a4, " card: ", card)
	_check(a4.has("ok") and a4.has("reason"), "real core: play_card acked")
	host.send({"t": "play_card", "seq": 4, "card_id": card.get("card_id", ""), "target": target})
	await _wait(func() -> bool: return host.has_ack(4), 2.0)
	_check(host.take_ack(4) == a4, "real core: duplicate seq returns identical ack")
	if bool(a4.get("ok", false)):
		await _wait(func() -> bool: return _count_events(guest, "card_played") >= 1, 2.0)
		await _sleep(0.2)
		_check(_count_events(guest, "card_played") == 1, "real core: one card_played for duplicate seq")
		host.send({"t": "play_card", "seq": 5, "card_id": card.get("card_id", ""), "target": target})
		await _wait(func() -> bool: return host.has_ack(5), 2.0)
		var a5: Dictionary = host.take_ack(5)
		_check(a5.has("ok") and (not bool(a5.get("ok", false)) or str(card.get("def_id", "")) in ["shield", "swap", "evolve"]), "real core: repeated card intent follows current persistent-card rules")
	var any_card := _pick_card(host.last_snapshot()["state"].get("hand", []), ["shield", "terrain", "swap", "signature"])
	host.send({"t": "play_card", "seq": 6, "card_id": any_card.get("card_id", "none"), "target": {"point": Vector2(99999, 99999), "unit_id": "nobody"}})
	host.send({"t": "play_card", "seq": 7, "card_id": "player_c999", "target": {}})
	await _wait(func() -> bool: return host.has_ack(6) and host.has_ack(7), 2.0)
	var a6 := host.take_ack(6)
	print("real core invalid target ack: ", a6)
	_check(not bool(a6.get("ok", true)), "real core: bogus target rejected")
	_check(str(host.take_ack(7).get("reason", "")) == "card_not_in_hand", "real core: unknown card rejected")


static func _target_for(card: Dictionary) -> Dictionary:
	match str(card.get("kind", "")):
		"signature":
			return {"point": Vector2(240, 200)}
		"terrain":
			return {"point": Vector2(240, 288)}
		_:
			return {}


static func _pick_card(hand: Array, kinds: Array) -> Dictionary:
	for k in kinds:
		for c in hand:
			var card: Dictionary = c
			if str(card.get("kind", "")) == str(k):
				return card
	return {}


static func _find_kind(hand: Array, kind: String) -> String:
	for c in hand:
		var card: Dictionary = c
		if str(card.get("kind", "")) == kind:
			return str(card["card_id"])
	return ""


static func _count_events(w: WsClient, type: String) -> int:
	var n := 0
	for ev in w.events:
		var e: Dictionary = ev
		if str(e.get("type", "")) == type:
			n += 1
	return n


static func _last_error(w: WsClient) -> String:
	for i in range(w.received.size() - 1, -1, -1):
		var m: Dictionary = w.received[i]
		if str(m.get("t", "")) == "error":
			return str(m.get("code", ""))
	return ""


# --- Forfeit after the grace period

func _test_grace_forfeit() -> void:
	var r := await _setup_playing()
	var host: WsClient = r["host"]
	var guest: WsClient = r["guest"]
	await _drop(guest)
	var paused := await _wait(func() -> bool: return host.has("paused"), 2.0)
	_check(paused and str(host.take("paused").get("seat", "")) == "s1", "guest disconnect -> host paused")
	var fin := await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "finished", GRACE + 2.0)
	var result: Dictionary = host.last_room().get("result", {})
	_check(fin and str(result.get("reason", "")) == "forfeit" and str(result.get("winner_team", "")) == "A" and str(result.get("forfeit_seat", "")) == "s1", "grace expired -> forfeit: %s" % [result])
	_check(not bool(host.last_room().get("paused", true)), "not paused after forfeit")
	# The side that forfeited sees the result when it returns
	var g2 := await _ws_hello(WS_A, str(r["room_id"]), str(r["guest_token"]))
	var w := g2.take("welcome")
	_check(str(w.get("room", {}).get("state", "")) == "finished", "forfeited seat can reconnect and see result")
	g2.send({"t": "leave", "seq": 2})
	host.send({"t": "leave", "seq": 2})
	await _wait(func() -> bool: return g2.closed and host.closed, 2.0)


# --- Natural end and rematch

func _test_rematch() -> void:
	stub_time_limit = 0.6
	var sims_before := sims.size()
	var r := await _setup_playing()
	var host: WsClient = r["host"]
	var guest: WsClient = r["guest"]
	var fin := await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "finished" and str(guest.last_room().get("state", "")) == "finished", 4.0)
	var result: Dictionary = host.last_room().get("result", {})
	_check(fin and str(result.get("reason", "")) == "time_limit" and str(result.get("winner_side", "")) == "player" and str(result.get("winner_team", "")) == "A", "time limit -> finished with result: %s" % [result])
	_check(bool(host.last_snapshot().get("state", {}).get("is_over", false)), "final snapshot sent")
	var seed1: int = sims[sims.size() - 1].rng_seed
	stub_time_limit = 600.0
	host.send({"t": "rematch", "seq": 2})
	await _wait(func() -> bool: return bool(guest.last_room().get("rematch", {}).get("s0", false)), 2.0)
	_check(bool(guest.last_room()["rematch"]["s0"]) and str(guest.last_room()["state"]) == "finished", "one rematch vote recorded")
	host.take("start")
	guest.take("start")
	guest.send({"t": "rematch", "seq": 2})
	var cd := await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "countdown", 2.0)
	_check(cd and (host.last_room()["result"] as Dictionary).is_empty(), "both rematch -> countdown, result cleared")
	var st := await _wait(func() -> bool: return host.has("start") and guest.has("start"), 3.0)
	_check(st and str(host.last_room().get("state", "")) == "playing", "rematch -> new battle")
	_check(sims.size() == sims_before + 2, "new sim created for rematch")
	_check(sims[sims.size() - 1].rng_seed != seed1, "rematch uses a new seed")
	_check(not sims[sims.size() - 1].tactics_enabled["player"] and not sims[sims.size() - 1].tactics_enabled["opponent"], "tactics disabled for both sides")
	host.send({"t": "leave", "seq": 3})
	guest.send({"t": "leave", "seq": 3})
	await _wait(func() -> bool: return host.closed and guest.closed, 2.0)


# --- Countdown disconnects and a guest rejoining

func _test_countdown_disconnect_and_guest_rejoin() -> void:
	var created := await _create_room()
	var room_id := str(created.get("room_id", ""))
	var invite := str(created.get("invite_token", ""))
	var joined := await _join_room(invite)
	var guest_token := str(joined["json"].get("session_token", ""))
	var host := await _ws_hello(WS_A, room_id, str(created.get("session_token", "")))
	var guest := await _ws_hello(WS_A, room_id, guest_token)
	host.send({"t": "ready", "seq": 1, "ready": true})
	guest.send({"t": "ready", "seq": 1, "ready": true})
	await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "countdown", 2.0)
	await _drop(guest)
	var back := await _wait(func() -> bool: return str(host.last_room().get("state", "")) == "both_joined", 2.0)
	_check(back and not bool(host.last_room()["seats"]["s1"]["ready"]) and not bool(host.last_room()["seats"]["s1"]["connected"]), "disconnect during countdown -> both_joined, unready")
	await _sleep(0.6)
	_check(str(host.last_room().get("state", "")) == "both_joined" and not host.has("start"), "battle did not start without guest")
	# The guest leaves over HTTP: waiting_for_guest, the invite works again, the old credentials are
	# void
	var lv := await _api(HTTP_A, "POST", "/api/rooms/%s/leave" % room_id, null, guest_token)
	_check(int(lv["status"]) == 200 and str(lv["json"]["room"]["state"]) == "waiting_for_guest", "guest leave -> waiting_for_guest")
	var again := await _join_room(invite)
	_check(int(again["status"]) == 200 and str(again["json"].get("session_token", "")) != guest_token, "vacated guest seat can be re-joined with the invite")
	var old := await _api(HTTP_A, "GET", "/api/rooms/" + room_id, null, guest_token)
	_check(int(old["status"]) == 401, "old guest token invalid after leave")
	host.send({"t": "leave", "seq": 2})
	await _wait(func() -> bool: return host.closed, 2.0)


# --- Static files

func _prepare_web_root() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(WEB_ROOT + "/sub"))
	_write(WEB_ROOT + "/index.html", "<!doctype html><title>x</title>" + INDEX_MARKER)
	_write(WEB_ROOT + "/app.js", "console.log('app');")
	_write(WEB_ROOT + "/sub/data.json", "{\"a\":1}")
	_write(WEB_ROOT + "/.hidden", "hidden")
	var f := FileAccess.open(WEB_ROOT + "/game.wasm", FileAccess.WRITE)
	f.store_buffer(PackedByteArray([0, 97, 115, 109, 1, 0, 0, 0]))
	f.close()
	var big := PackedByteArray()
	big.resize(700 * 1024)
	for i in big.size():
		big[i] = i % 251
	var g := FileAccess.open(WEB_ROOT + "/game.pck", FileAccess.WRITE)
	g.store_buffer(big)
	g.close()
	_write(SECRET_FILE, SECRET_MARKER)


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _test_static(_srv) -> void:
	var root := await _http(HTTP_A, "GET", "/")
	_check(int(root["status"]) == 200 and str(root["body"]).contains(INDEX_MARKER), "GET / -> index.html")
	_check(str(root["headers"].get("content-type", "")).begins_with("text/html"), "html MIME")
	_check(str(root["headers"].get("referrer-policy", "")) == "no-referrer", "Referrer-Policy no-referrer")
	_check(str(root["headers"].get("connection", "")) == "close", "Connection: close")
	var created := await _create_room()
	var join_page := await _http(HTTP_A, "GET", "/join/" + str(created.get("invite_token", "")))
	_check(int(join_page["status"]) == 200 and str(join_page["body"]).contains(INDEX_MARKER), "/join/<token> falls back to index.html")
	var js := await _http(HTTP_A, "GET", "/app.js?v=3")
	_check(int(js["status"]) == 200 and str(js["headers"].get("content-type", "")) == "application/javascript" and str(js["body"]).contains("console.log"), "js MIME + query string ignored")
	var wasm := await _http(HTTP_A, "GET", "/game.wasm")
	_check(int(wasm["status"]) == 200 and str(wasm["headers"].get("content-type", "")) == "application/wasm" and (wasm["raw_body"] as PackedByteArray).size() == 8, "wasm MIME")
	var pck := await _http(HTTP_A, "GET", "/game.pck")
	var pck_body: PackedByteArray = pck["raw_body"]
	_check(int(pck["status"]) == 200 and pck_body.size() == 700 * 1024 and pck_body[1000] == 1000 % 251, "large file streamed intact (%d bytes)" % pck_body.size())
	var json := await _http(HTTP_A, "GET", "/sub/data.json")
	_check(int(json["status"]) == 200 and str(json["headers"].get("content-type", "")) == "application/json", "nested json file")
	var head := await _http(HTTP_A, "HEAD", "/app.js")
	_check(int(head["status"]) == 200 and int(str(head["headers"].get("content-length", "0"))) > 0 and (head["raw_body"] as PackedByteArray).is_empty(), "HEAD has length but no body")
	var missing := await _http(HTTP_A, "GET", "/missing.js")
	_check(int(missing["status"]) == 404, "missing file 404")
	var dir := await _http(HTTP_A, "GET", "/sub")
	_check(int(dir["status"]) == 404, "directory not listed")
	for bad in ["/../server_test_secret.txt", "/%2e%2e/server_test_secret.txt", "/sub/../../server_test_secret.txt", "/..%2fserver_test_secret.txt", "/%2e%2e%2fserver_test_secret.txt", "/.hidden"]:
		var res := await _http(HTTP_A, "GET", bad)
		_check(int(res["status"]) != 200 and not str(res["body"]).contains(SECRET_MARKER) and not str(res["body"]).contains("hidden"), "traversal blocked: %s -> %d" % [bad, int(res["status"])])
	var post := await _http(HTTP_A, "POST", "/index.html")
	_check(int(post["status"]) == 405, "POST static 405")
	# Without web_root, / and /join/* show an information page and everything else is 404
	var nb := await _http(HTTP_B, "GET", "/")
	_check(int(nb["status"]) == 200 and str(nb["body"]).contains("web build was not found"), "missing web_root -> info page")
	var nbj := await _http(HTTP_B, "GET", "/join/abc")
	_check(int(nbj["status"]) == 200, "missing web_root /join -> info page")
	var nbf := await _http(HTTP_B, "GET", "/app.js")
	_check(int(nbf["status"]) == 404, "missing web_root other files 404")


# --- HTTP protection

func _test_http_limits(srv) -> void:
	srv.http.request_timeout = 0.5
	var slow := await _raw_http(HTTP_A, "GET / HTTP/1.1\r\nHost: x\r\n".to_utf8_buffer(), 3.0)
	_check(int(slow["status"]) == 408, "slow request -> 408 and closed (got %s)" % slow.get("status"))
	var idle := await _raw_http(HTTP_A, PackedByteArray(), 3.0)
	_check(int(idle["status"]) == 408, "idle connection closed after timeout")
	srv.http.request_timeout = 10.0
	var big_head := "GET / HTTP/1.1\r\nHost: x\r\nX-Pad: %s\r\n\r\n" % "a".repeat(9000)
	var r431 := await _raw_http(HTTP_A, big_head.to_utf8_buffer())
	_check(int(r431["status"]) == 431, "oversized headers -> 431")
	var r413 := await _raw_http(HTTP_A, "POST /api/rooms HTTP/1.1\r\nHost: x\r\nContent-Length: 100000\r\n\r\n".to_utf8_buffer())
	_check(int(r413["status"]) == 413, "oversized body -> 413")
	var r501 := await _raw_http(HTTP_A, "POST /api/rooms HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n".to_utf8_buffer())
	_check(int(r501["status"]) == 501, "chunked request body -> 501")
	var r400 := await _raw_http(HTTP_A, "GARBAGE\r\n\r\n".to_utf8_buffer())
	_check(int(r400["status"]) == 400, "malformed request line -> 400")
	var dup := await _raw_http(HTTP_A, "POST /api/rooms HTTP/1.1\r\nHost: x\r\nContent-Length: 2\r\nContent-Length: 5\r\n\r\n{}".to_utf8_buffer())
	_check(int(dup["status"]) == 400, "conflicting Content-Length -> 400")
	_check(srv.http.connection_count() == 0, "no lingering HTTP connections")


# --- Create and join rate limits, room cap

func _test_rate_limits() -> void:
	var ip1 := {"X-Forwarded-For": "10.0.0.1"}
	var a := await _api(HTTP_B, "POST", "/api/rooms", {"protocol_version": PROTO}, "", ip1)
	var b := await _api(HTTP_B, "POST", "/api/rooms", {"protocol_version": PROTO}, "", ip1)
	var c := await _api(HTTP_B, "POST", "/api/rooms", {"protocol_version": PROTO}, "", ip1)
	_check(int(a["status"]) == 201 and int(b["status"]) == 201, "creates under per-IP limit")
	_check(int(c["status"]) == 429 and str(c["json"].get("error", "")) == "rate_limited", "per-IP create limit -> 429")
	var d := await _api(HTTP_B, "POST", "/api/rooms", {"protocol_version": PROTO}, "", {"X-Forwarded-For": "1.2.3.4, 10.0.0.2"})
	_check(int(d["status"]) == 201, "other client IP (rightmost XFF) not limited")
	var e := await _api(HTTP_B, "POST", "/api/rooms", {"protocol_version": PROTO}, "", {"X-Forwarded-For": "10.0.0.3"})
	_check(int(e["status"]) == 503 and str(e["json"].get("error", "")) == "server_full", "max_rooms -> 503 server_full")
	var ipj := {"X-Forwarded-For": "10.0.0.9"}
	var j1 := await _api(HTTP_B, "POST", "/api/rooms/join", {"protocol_version": PROTO, "invite_token": "aa".repeat(32)}, "", ipj)
	var j2 := await _api(HTTP_B, "POST", "/api/rooms/join", {"protocol_version": PROTO, "invite_token": "bb".repeat(32)}, "", ipj)
	var j3 := await _api(HTTP_B, "POST", "/api/rooms/join", {"protocol_version": PROTO, "invite_token": "cc".repeat(32)}, "", ipj)
	_check(int(j1["status"]) == 404 and int(j2["status"]) == 404 and int(j3["status"]) == 429, "join attempts rate limited per IP")


# --- Expiry

func _test_expiry() -> void:
	var created := await _create_room(HTTP_C)
	var room_id := str(created.get("room_id", ""))
	var token := str(created.get("session_token", ""))
	var invite := str(created.get("invite_token", ""))
	await _sleep(0.7)
	var st := await _api(HTTP_C, "GET", "/api/rooms/" + room_id, null, token)
	_check(int(st["status"]) == 200 and str(st["json"]["room"]["state"]) == "closed", "idle waiting room closes")
	var gone := await _join_room(invite, HTTP_C)
	_check(int(gone["status"]) == 410, "closed room invite -> 410 before purge")
	await _sleep(1.5)
	var nf := await _join_room(invite, HTTP_C)
	_check(int(nf["status"]) == 404 and str(nf["json"].get("error", "")) == "invite_not_found", "expired invite -> 404 after purge")
	var nr := await _api(HTTP_C, "GET", "/api/rooms/" + room_id, null, token)
	_check(int(nr["status"]) == 404, "purged room -> 404")


# --- Logs

func _test_logs() -> void:
	_check(log_lines.size() > 20, "server produced logs (%d lines)" % log_lines.size())
	_check(issued_tokens.size() > 10, "tokens were issued (%d)" % issued_tokens.size())
	var leaks := 0
	for line in log_lines:
		for tok in issued_tokens:
			if line.contains(tok):
				leaks += 1
	_check(leaks == 0, "no session/invite token in %d log lines (%d leaks)" % [log_lines.size(), leaks])
	var saw_join := false
	var all_json := true
	for line in log_lines:
		if line.contains("/join/[redacted]"):
			saw_join = true
		var parsed: Variant = JSON.parse_string(line)
		if not parsed is Dictionary:
			all_json = false
	_check(saw_join, "access log redacts /join/<token>")
	_check(all_json, "every log line is a JSON object")
