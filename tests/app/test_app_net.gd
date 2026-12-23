extends SceneTree

# 应用层联网部分的 headless 测试（不依赖真实服务器）：
# /join/<token> 路径解析、命令行与凭证、room_api 响应解析与错误码 → 错误页文案、
# battle_socket 的 hello / seq 单调 / ack / 重发 / 心跳 / 断线退避重连 / 按 welcome.last_seq 续号 / 等待快照、
# play_card 时效作废（超时 / rate_limited）与 seq 不复用、关闭码 4000（席位被另一标签页顶替）终止不重连。
# 协议 v3：席位 → side / team 映射、恢复票据存取（到期、按房间 / 票据删除）、新错误码
#（room_not_found / ticket_invalid / server_draining / server_update）与 hello room_not_found 终止不重连。
# 运行：godot --headless --path . -s res://tests/app/test_app_net.gd

const Serde := preload("res://scripts/net/serde.gd")
const WebBridge := preload("res://scripts/app/web_bridge.gd")
const AppSettings := preload("res://scripts/app/app_settings.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const AppErrors := preload("res://scripts/app/app_errors.gd")
const RoomApi := preload("res://scripts/app/room_api.gd")
const BattleSocket := preload("res://scripts/app/battle_socket.gd")

const TOKEN := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
const TICKET := "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


# 假传输层：脚本化就绪状态、记录发出的文本、注入入站消息
class FakeTransport extends RefCounted:
	var url := ""
	var ready_state := 0
	var connect_error := OK
	var sent: Array[String] = []
	var inbox: Array[String] = []
	var closed := false
	var close_code := -1

	func connect_to_url(u: String) -> int:
		url = u
		return connect_error

	func poll() -> void:
		pass

	func get_ready_state() -> int:
		return ready_state

	func send_text(text: String) -> int:
		if ready_state != 1:
			return ERR_UNAVAILABLE
		sent.append(text)
		return OK

	func get_available_packet_count() -> int:
		return inbox.size()

	func get_packet_text() -> String:
		return inbox.pop_front()

	func close(_code: int, _reason: String) -> void:
		closed = true
		ready_state = 3

	func get_close_code() -> int:
		return close_code

	func push(msg: Dictionary) -> void:
		inbox.append(Serde.to_json(msg))

	func sent_of_type(t: String) -> Array:
		var out: Array = []
		for m in sent_messages():
			if str((m as Dictionary).get("t", "")) == t:
				out.append(m)
		return out

	func sent_messages() -> Array:
		var out: Array = []
		for t in sent:
			out.append(Serde.from_json(t))
		return out

	func last_sent() -> Dictionary:
		var all := sent_messages()
		return all[-1] if not all.is_empty() else {}


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0

var transports: Array = []
var acks: Array = []
var reconnects: Array = []
var welcomes: Array = []
var snapshots: Array = []
var event_batches: Array = []
var fatal: Array = []
var server_errors: Array = []
var lost := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	_test_join_path()
	_test_settings()
	_test_resume_ticket_storage()
	_test_parse_response()
	_test_error_texts()
	_test_socket_basic_flow()
	_test_socket_reconnect_resume()
	_test_socket_reconnect_drops_unsent()
	_test_socket_refresh_continues_seq()
	_test_socket_fatal_and_give_up()
	_test_socket_play_card_timeout()
	_test_socket_rate_limited_voids_play_cards()
	_test_socket_play_card_expires_while_offline()
	_test_socket_session_replaced()
	_test_socket_v3_room_end()
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_app_net: %d checks" % checks)
		quit(0)
	else:
		printerr("test_app_net: %d/%d failed" % [failures.size(), checks])
		quit(1)


# ---------------------------------------------------------------- 路径与设置

func _test_join_path() -> void:
	_check(WebBridge.parse_join_token("/join/" + TOKEN) == TOKEN, "join path parsed")
	_check(WebBridge.parse_join_token("/join/" + TOKEN + "/") == TOKEN, "join path with trailing slash")
	_check(WebBridge.parse_join_token("/join/" + TOKEN.to_upper()) == TOKEN.to_upper(), "upper-case hex accepted")
	_check(WebBridge.parse_join_token("/") == "", "root is not a join path")
	_check(WebBridge.parse_join_token("") == "", "empty path")
	_check(WebBridge.parse_join_token("/join/") == "", "missing token")
	_check(WebBridge.parse_join_token("/join/abc") == "", "too short token rejected")
	_check(WebBridge.parse_join_token("/join/" + TOKEN + "/extra") == "", "extra segment rejected")
	_check(WebBridge.parse_join_token("/join/" + TOKEN.substr(0, 60) + "zzzz") == "", "non-hex rejected")
	_check(WebBridge.parse_join_token("/xjoin/" + TOKEN) == "", "prefix must match exactly")
	_check(WebBridge.parse_join_token("/join/" + TOKEN + "?a=1") == "", "query is not part of pathname")
	# 非 Web 平台：桥降级为内存存储，不访问 JavaScript
	var bridge := WebBridge.new()
	_check(not bridge.is_web(), "headless is not web")
	_check(bridge.get_pathname() == "" and bridge.get_origin() == "", "desktop has no location")
	_check(not bridge.can_share(), "desktop cannot share")
	bridge.session_set("k", "v")
	_check(bridge.session_get("k") == "v", "memory storage set/get")
	bridge.session_remove("k")
	_check(bridge.session_get("k") == "", "memory storage remove")
	bridge.local_set("lk", "lv")
	_check(bridge.local_get("lk") == "lv" and bridge.local_has("lk"), "memory localStorage set/get")
	bridge.local_remove("lk")
	_check(bridge.local_get("lk") == "" and not bridge.local_has("lk"), "memory localStorage remove")


func _test_settings() -> void:
	var args := PackedStringArray(["--server=https://example.test/", "--join=" + TOKEN, "--placeholders"])
	_check(AppSettings.cmdline_value(args, "server") == "https://example.test/", "cmdline value")
	_check(AppSettings.cmdline_value(args, "missing") == "", "missing cmdline value")
	var bridge := WebBridge.new()
	_check(AppSettings.resolve_server_url(bridge, args) == "https://example.test", "server override, trailing slash removed")
	# data/client_config.json 配置了 api_base_url 时优先于桌面默认地址
	var configured := AppSettings.configured_api_base_url()
	while configured.ends_with("/"):
		configured = configured.substr(0, configured.length() - 1)
	var expected_default := configured if configured != "" else "http://localhost:8080"
	_check(AppSettings.resolve_server_url(bridge, PackedStringArray()) == expected_default, "desktop default server (%s)" % expected_default)
	# 房间协议 v5（双人合作随机挑战）起协议版本为 5（data/server_config.json）
	_check(AppSettings.protocol_version() == 6, "protocol version from server_config.json (%d)" % AppSettings.protocol_version())
	_check(AppSettings.protocol_version() >= AppSettings.COOP_MIN_PROTOCOL, "server protocol supports co-op challenge (v5)")
	# 席位 → side / team（契约第 3 节）
	_check(AppSettings.side_for_seat("s0", "1v1") == "player" and AppSettings.side_for_seat("s1", "1v1") == "opponent", "1v1 seat -> side")
	_check(AppSettings.team_for_seat("s0", "1v1") == "A" and AppSettings.team_for_seat("s1", "1v1") == "B", "1v1 seat -> team")
	var sides2: Array = []
	var teams2: Array = []
	for s in ["s0", "s1", "s2", "s3"]:
		sides2.append(AppSettings.side_for_seat(s, "2v2"))
		teams2.append(AppSettings.team_for_seat(s, "2v2"))
	_check(sides2 == ["a1", "b1", "a2", "b2"] and teams2 == ["A", "B", "A", "B"], "2v2 seat -> side / team (%s %s)" % [sides2, teams2])
	_check(AppSettings.side_for_seat("s2", "1v1") == "" and AppSettings.side_for_seat("x", "2v2") == "", "unknown seat -> no side")
	_check(AppSettings.side_for_seat("host") == "player" and AppSettings.side_for_seat("guest") == "opponent", "legacy seat -> side")
	_check(AppSettings.seat_ids_for("2v2") == ["s0", "s1", "s2", "s3"] and AppSettings.seat_ids_for("1v1") == ["s0", "s1"], "seat ids per mode")
	_check(AppSettings.normalize_mode("3v3") == "1v1" and AppSettings.seat_count("2v2") == 4, "mode normalized, 2v2 has 4 seats")
	var creds := {"room_id": "r1", "seat": "s3", "session_token": "s" + TOKEN, "ws_url": "ws://localhost:8081", "extra": 1, "resume_ticket": TICKET}
	AppSettings.save_credentials(bridge, creds)
	var loaded := AppSettings.load_credentials(bridge)
	_check(loaded.size() == 4 and str(loaded.get("seat", "")) == "s3" and not loaded.has("extra"), "credentials stored as exactly 4 fields")
	_check(not bridge.session_get(AppSettings.CREDENTIALS_KEY).contains(TICKET), "resume ticket never stored with session credentials")
	_check(AppSettings.decode_credentials("{\"room_id\":\"r\",\"seat\":\"admin\",\"session_token\":\"t\",\"ws_url\":\"w\"}").is_empty(), "invalid seat rejected")
	_check(AppSettings.decode_credentials("not json").is_empty(), "garbage credentials rejected")
	AppSettings.clear_credentials(bridge)
	_check(AppSettings.load_credentials(bridge).is_empty(), "credentials cleared")


# ---------------------------------------------------------------- HTTP 响应

func _body(d: Dictionary) -> PackedByteArray:
	return JSON.stringify(d).to_utf8_buffer()


# 恢复票据：localStorage 键 creature_arena.resume；未过期才返回；过期顺带删除；删除可按房间 / 票据限定
func _test_resume_ticket_storage() -> void:
	var bridge := WebBridge.new()
	var now := 1_800_000_000.0
	_check(is_equal_approx(AppSettings.resume_expiry_from_response({}, now), now + 900.0), "default ticket ttl 15 minutes")
	_check(is_equal_approx(AppSettings.resume_expiry_from_response({"resume_ticket_ttl": 60}, now), now + 60.0), "server ttl honoured")
	_check(is_equal_approx(AppSettings.resume_expiry_from_response({"resume_ticket_expires_at": now + 120.0}, now), now + 120.0), "server expiry honoured")
	_check(is_equal_approx(AppSettings.resume_expiry_from_response({"resume_ticket_ttl": 10.0 ** 9}, now), now + AppSettings.RESUME_MAX_TTL), "absurd ttl capped")
	AppSettings.save_resume_ticket(bridge, {"room_id": "r1", "resume_ticket": TICKET, "ws_url": "ws://h:8081", "expires_at": now + 900.0, "session_token": "nope"})
	var raw: String = bridge.local_get(AppSettings.RESUME_KEY)
	_check(AppSettings.RESUME_KEY == "creature_arena.resume" and raw.contains(TICKET) and not raw.contains("nope"), "ticket record stored under creature_arena.resume without session token")
	var rec := AppSettings.load_resume_ticket(bridge, now + 10.0)
	_check(str(rec.get("room_id", "")) == "r1" and str(rec.get("resume_ticket", "")) == TICKET and str(rec.get("ws_url", "")) == "ws://h:8081" and int(rec.get("expires_at", 0)) == int(now + 900.0), "unexpired ticket loaded (%s)" % [rec.keys()])
	_check(AppSettings.load_resume_ticket(bridge, now + 900.0).is_empty(), "expired ticket not used")
	_check(bridge.local_get(AppSettings.RESUME_KEY) == "", "expired ticket deleted")
	bridge.local_set(AppSettings.RESUME_KEY, "{broken")
	_check(AppSettings.load_resume_ticket(bridge, now).is_empty() and bridge.local_get(AppSettings.RESUME_KEY) == "", "corrupt ticket record dropped")
	bridge.local_set(AppSettings.RESUME_KEY, JSON.stringify({"room_id": "r1", "resume_ticket": TICKET, "ws_url": "w", "expires_at": "soon"}))
	_check(AppSettings.load_resume_ticket(bridge, now).is_empty(), "non-numeric expiry rejected")
	# 按房间 / 票据限定删除：不误删另一房间或另一标签页换到的新票据
	AppSettings.save_resume_ticket(bridge, {"room_id": "r2", "resume_ticket": "new-ticket", "ws_url": "w", "expires_at": now + 60.0})
	AppSettings.clear_resume_ticket(bridge, "r1")
	_check(not AppSettings.peek_resume_ticket(bridge).is_empty(), "clearing another room keeps this ticket")
	AppSettings.clear_resume_ticket(bridge, "", TICKET)
	_check(not AppSettings.peek_resume_ticket(bridge).is_empty(), "clearing an older ticket keeps the rotated one")
	AppSettings.clear_resume_ticket(bridge, "r2")
	_check(AppSettings.peek_resume_ticket(bridge).is_empty(), "matching room clears the ticket")
	AppSettings.save_resume_ticket(bridge, {"room_id": "r3", "resume_ticket": TICKET, "ws_url": "w", "expires_at": now + 60.0})
	AppSettings.clear_resume_ticket(bridge)
	_check(bridge.local_get(AppSettings.RESUME_KEY) == "", "unconditional clear")
	# 多席位：按 room_id + seat 区分；旧版单条记录可读；非法席位拒绝；最多 RESUME_MAX_RECORDS 条
	AppSettings.save_resume_ticket(bridge, {"room_id": "r5", "seat": "s0", "resume_ticket": "t0", "ws_url": "w", "expires_at": now + 100.0})
	AppSettings.save_resume_ticket(bridge, {"room_id": "r5", "seat": "s1", "resume_ticket": "t1", "ws_url": "w", "expires_at": now + 50.0})
	AppSettings.save_resume_ticket(bridge, {"room_id": "r5", "seat": "s0", "resume_ticket": "t0b", "ws_url": "w", "expires_at": now + 120.0})
	_check(AppSettings.list_resume_records(bridge).size() == 2 and str(AppSettings.peek_resume_ticket(bridge, "r5", "s0")["resume_ticket"]) == "t0b" and str(AppSettings.peek_resume_ticket(bridge, "r5", "s1")["resume_ticket"]) == "t1", "per-seat records, same seat replaced")
	AppSettings.clear_resume_ticket(bridge, "r5", "", "s0")
	_check(AppSettings.peek_resume_ticket(bridge, "r5", "s0").is_empty() and not AppSettings.peek_resume_ticket(bridge, "r5", "s1").is_empty(), "seat-scoped clear")
	_check(AppSettings.load_resume_ticket(bridge, now + 60.0).is_empty() and bridge.local_get(AppSettings.RESUME_KEY) == "", "expired per-seat record pruned")
	bridge.local_set(AppSettings.RESUME_KEY, JSON.stringify({"room_id": "old", "resume_ticket": "legacy", "ws_url": "w", "expires_at": now + 30.0}))
	_check(str(AppSettings.load_resume_ticket(bridge, now).get("resume_ticket", "")) == "legacy" and str(AppSettings.peek_resume_ticket(bridge).get("seat", "x")) == "", "legacy single record still readable")
	_check(AppSettings.normalize_resume({"room_id": "r", "seat": "admin", "resume_ticket": "t", "ws_url": "w", "expires_at": 1}).is_empty() and AppSettings.normalize_resume({"room_id": "r", "seat": 3, "resume_ticket": "t", "ws_url": "w", "expires_at": 1}).is_empty(), "invalid seat rejected")
	for i in 12:
		AppSettings.save_resume_ticket(bridge, {"room_id": "m%d" % i, "seat": "s0", "resume_ticket": "k%d" % i, "ws_url": "w", "expires_at": now + 100.0 + i})
	_check(AppSettings.list_resume_records(bridge).size() == AppSettings.RESUME_MAX_RECORDS and str(AppSettings.peek_resume_ticket(bridge)["room_id"]) == "m11", "record count capped, newest first")
	AppSettings.clear_resume_ticket(bridge)
	_check(AppSettings.str_of(null) == "" and AppSettings.str_of(5.0) == "" and AppSettings.reason_of("forfeit") == "forfeit" and AppSettings.reason_of("Knock Out") == "" and AppSettings.team_of_result("C") == "", "string field sanitizers")


func _test_parse_response() -> void:
	var ok := RoomApi.parse_response(HTTPRequest.RESULT_SUCCESS, 201, _body({"room_id": "r", "seat": "host", "protocol_version": 1}), 1)
	_check(bool(ok["ok"]) and str(ok["error"]) == "" and str((ok["data"] as Dictionary).get("seat", "")) == "host", "201 success parsed")
	var cases := [
		[400, "version_mismatch"], [404, "invite_not_found"], [409, "room_full"], [410, "room_closed"],
		[429, "rate_limited"], [503, "server_full"], [401, "unauthorized"], [404, "room_not_found"],
		[503, "server_draining"], [401, "ticket_invalid"],
	]
	for c in cases:
		var r := RoomApi.parse_response(HTTPRequest.RESULT_SUCCESS, int(c[0]), _body({"error": c[1], "message": "x", "protocol_version": 1}), 1)
		_check(not bool(r["ok"]) and str(r["error"]) == str(c[1]) and int(r["status"]) == int(c[0]), "HTTP %d -> %s" % [int(c[0]), str(c[1])])
	for result in [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_TIMEOUT, HTTPRequest.RESULT_CONNECTION_ERROR]:
		var r := RoomApi.parse_response(result, 0, PackedByteArray(), 1)
		_check(str(r["error"]) == "network_error", "transport failure %d -> network_error" % result)
	var garbage := RoomApi.parse_response(HTTPRequest.RESULT_SUCCESS, 502, "<html>bad gateway</html>".to_utf8_buffer(), 1)
	_check(str(garbage["error"]) == "service_unavailable", "non-JSON error body -> service_unavailable")
	var bad_ok := RoomApi.parse_response(HTTPRequest.RESULT_SUCCESS, 200, "[1,2]".to_utf8_buffer(), 1)
	_check(str(bad_ok["error"]) == "service_unavailable", "non-object success body -> service_unavailable")
	var ver := RoomApi.parse_response(HTTPRequest.RESULT_SUCCESS, 200, _body({"room_id": "r", "protocol_version": 2}), 1)
	_check(not bool(ver["ok"]) and str(ver["error"]) == "version_mismatch", "success with other protocol_version -> version_mismatch")


func _test_error_texts() -> void:
	Loc.set_locale("en")
	var seen_titles := {}
	for code in ["invite_not_found", "room_full", "room_closed", "version_mismatch", "network_error", "connection_lost", "unauthorized", "session_replaced",
			"room_not_found", "ticket_invalid", "server_draining", "server_update"]:
		var info := AppErrors.describe(code)
		var title: String = str(info["title"])
		var message: String = str(info["message"])
		_check(AppErrors.is_known(code), "error code known: " + code)
		_check(title != "" and not title.begins_with("error."), "title localized: " + code)
		_check(message != "" and not message.begins_with("error."), "message localized: " + code)
		_check(not seen_titles.has(title), "distinct title for " + code)
		seen_titles[title] = true
	_check(AppErrors.describe("network_error")["title"] == "Server Unreachable", "network error page title")
	_check(AppErrors.describe("invite_not_found")["title"] == "Invite Not Found", "invite error page title")
	_check(AppErrors.describe("session_replaced")["title"] == "Opened in Another Tab", "replaced seat error page title")
	_check(str(AppErrors.describe("some_new_code")["title"]) == Loc.t("error.unknown.title"), "unknown code falls back")
	_check(not AppErrors.is_known("some_new_code"), "unknown code is not known")
	# 切到中文：同一错误码给出中文文案，错误码本身不变
	Loc.set_locale("zh_CN")
	var zh := AppErrors.describe("session_replaced")
	_check(str(zh["code"]) == "session_replaced" and str(zh["title"]) == "已在其他标签页打开", "error page title in Chinese")
	# 服务器重启 / 排空的提示（交接文档要求的原文）
	_check(str(AppErrors.describe("room_not_found")["title"]) == "房间已结束" and str(AppErrors.describe("room_not_found")["message"]).contains("房间已结束（服务器已更新或重启）"), "room_not_found -> room ended (server updated or restarted)")
	_check(str(AppErrors.describe("ticket_invalid")["message"]).contains("房间已结束（服务器已更新或重启）"), "ticket_invalid mentions room ended")
	_check(str(AppErrors.describe("server_draining")["message"]) == "服务器即将更新，请稍后再开房。", "server_draining prompt")
	_check(str(AppErrors.describe("server_update")["message"]).contains("请稍后再开房"), "server_update prompt")
	Loc.set_locale("en")


# ---------------------------------------------------------------- BattleSocket

func _new_socket() -> RefCounted:
	transports.clear()
	acks.clear()
	reconnects.clear()
	welcomes.clear()
	snapshots.clear()
	event_batches.clear()
	fatal.clear()
	server_errors.clear()
	lost = 0
	var s: RefCounted = BattleSocket.new()
	s.backoff_jitter = 0.0
	s.transport_factory = func() -> RefCounted:
		var t := FakeTransport.new()
		transports.append(t)
		return t
	s.ack_received.connect(func(seq: int, ok: bool, reason: String, intent: String) -> void: acks.append([seq, ok, reason, intent]))
	s.reconnecting.connect(func(attempt: int, delay: float) -> void: reconnects.append([attempt, delay]))
	s.welcomed.connect(func(seat: String, side: String, room: Dictionary, reconnected: bool) -> void: welcomes.append([seat, side, room, reconnected]))
	s.snapshot_received.connect(func(tick: int, state: Dictionary) -> void: snapshots.append([tick, state]))
	s.events_received.connect(func(tick: int, events: Array) -> void: event_batches.append([tick, events]))
	s.fatal_error.connect(func(code: String, _message: String) -> void: fatal.append(code))
	s.server_error.connect(func(code: String, _message: String) -> void: server_errors.append(code))
	s.connection_lost.connect(func() -> void: lost += 1)
	return s


func _cur() -> FakeTransport:
	return transports[-1]


# 打开传输层并完成 hello / welcome
func _go_online(s: RefCounted, last_seq: int, room_state: String = "both_joined") -> void:
	var t := _cur()
	t.ready_state = 1
	s.update(0.016)
	t.push({"t": "welcome", "seat": "guest", "side": "opponent", "last_seq": last_seq, "room": {"state": room_state}})
	s.update(0.016)


func _test_socket_basic_flow() -> void:
	var s := _new_socket()
	_check(s.send_ready(true) == -1, "intent before open is rejected locally")
	s.open("ws://localhost:8081", "room1", "sess-token", 1)
	_check(transports.size() == 1 and _cur().url == "ws://localhost:8081", "transport connects to ws_url")
	_check(s.state == BattleSocket.State.CONNECTING, "state connecting")
	_cur().ready_state = 1
	s.update(0.016)
	var hello := _cur().last_sent()
	_check(str(hello.get("t", "")) == "hello" and int(hello.get("v", 0)) == 1 and str(hello.get("room_id", "")) == "room1" and str(hello.get("session_token", "")) == "sess-token", "hello sent first with v/room_id/session_token")
	_check(s.state == BattleSocket.State.AUTHENTICATING, "authenticating until welcome")
	_check(s.send_ready(true) == -1, "intent before welcome is rejected locally")
	_cur().push({"t": "room", "room": {"state": "x"}})
	_cur().push({"t": "welcome", "seat": "guest", "side": "opponent", "last_seq": 0, "room": {"state": "both_joined"}})
	s.update(0.016)
	_check(s.is_online() and welcomes.size() == 1 and not bool(welcomes[0][3]), "welcome -> online, not a reconnect")
	_cur().inbox.append("not json {")
	_cur().inbox.append("[1, 2]")
	s.update(0.016)
	_check(s.is_online(), "malformed frames ignored quietly")
	_check(s.seat == "guest" and s.side == "opponent", "seat/side from welcome")
	var seq1: int = s.send_ready(true)
	var seq2: int = s.send_play_card("opponent_c1", {"point": Vector2(120.5, 64.0)})
	var seq3: int = s.send_rematch()
	_check(seq1 == 1 and seq2 == 2 and seq3 == 3, "seq starts at 1 and increases by one")
	var msg := _cur().sent_messages()[-2] as Dictionary
	_check(str(msg["t"]) == "play_card" and int(msg["seq"]) == 2 and str(msg["card_id"]) == "opponent_c1", "play_card message fields")
	var target: Dictionary = msg["target"]
	_check(target.get("point") is Vector2 and (target["point"] as Vector2).is_equal_approx(Vector2(120.5, 64.0)), "target point round-trips through serde")
	_check(_cur().sent[-2].contains("__v2"), "Vector2 encoded as __v2 on the wire")
	_check(s.pending_seqs() == [1, 2, 3], "three intents pending")
	_cur().push({"t": "ack", "seq": 1, "ok": true, "reason": ""})
	_cur().push({"t": "ack", "seq": 2, "ok": false, "reason": "insufficient_pokeballs"})
	s.update(0.016)
	_check(acks.size() == 2 and acks[0] == [1, true, "", "ready"] and acks[1] == [2, false, "insufficient_pokeballs", "play_card"], "acks matched to intents")
	_check(s.pending_seqs() == [3], "acked intents removed")
	_cur().push({"t": "ack", "seq": 2, "ok": false, "reason": "insufficient_pokeballs"})
	s.update(0.016)
	_check(acks.size() == 2, "duplicate ack ignored")
	# ack 超时：按原 seq 重发
	var before := _cur().sent.size()
	s.update(s.ack_timeout + 0.1)
	var resent := _cur().sent_messages().slice(before)
	var rematch_resent := false
	for m in resent:
		if str((m as Dictionary).get("t", "")) == "rematch":
			rematch_resent = int((m as Dictionary)["seq"]) == 3
	_check(rematch_resent, "unacked intent retransmitted with the same seq")
	# 心跳
	var pings := 0
	for m in _cur().sent_messages():
		if str((m as Dictionary).get("t", "")) == "ping":
			pings += 1
	_check(pings == 0, "no ping before interval")
	_cur().push({"t": "ack", "seq": 3, "ok": true, "reason": ""})
	s.update(0.016)
	for i in 6:
		_cur().push({"t": "pong", "ts": 0})
		s.update(1.0)
	pings = 0
	for m in _cur().sent_messages():
		if str((m as Dictionary).get("t", "")) == "ping":
			pings += 1
	_check(pings >= 1, "ping sent every interval")
	# 快照 / 事件
	_cur().push({"t": "start", "seed_hidden": true, "config_version": 1, "tick_rate": 30})
	_cur().push({"t": "events", "tick": 1, "events": [{"type": "early"}]})
	_cur().push({"t": "snapshot", "tick": 2, "state": {"tick": 2, "units": {}}})
	_cur().push({"t": "events", "tick": 3, "events": [{"type": "hit"}]})
	s.update(0.016)
	_check(snapshots.size() == 1 and int(snapshots[0][0]) == 2, "snapshot delivered with tick")
	_check(event_batches.size() == 1 and str((event_batches[0][1] as Array)[0]["type"]) == "hit", "events before start snapshot dropped, after delivered")
	# 空闲超时：长时间无入站消息视为断线
	s.update(s.idle_timeout + 1.0)
	_check(s.state == BattleSocket.State.WAITING_RETRY, "idle timeout -> reconnect wait")
	s.close()
	_check(s.state == BattleSocket.State.CLOSED, "close() -> closed")
	s.update(30.0)
	_check(transports.size() == 1, "no reconnect after close()")


func _test_socket_reconnect_resume() -> void:
	var s := _new_socket()
	# 本用例验证"已处理未确认"的重发路径：放宽出牌时效，使断线退避期间出牌不被作废（作废见专门用例）
	s.play_card_timeout = 60.0
	s.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s, 0, "playing")
	_cur().push({"t": "snapshot", "tick": 10, "state": {}})
	s.update(0.016)
	var a: int = s.send_play_card("opponent_c1", {})
	var b: int = s.send_play_card("opponent_c2", {})
	_check(a == 1 and b == 2, "seq 1, 2 sent")
	# 断线：传输层关闭 → 指数退避
	_cur().ready_state = 3
	s.update(0.016)
	_check(s.state == BattleSocket.State.WAITING_RETRY and reconnects.size() == 1, "closed transport -> waiting retry")
	_check(is_equal_approx(float(reconnects[0][1]), s.backoff_base), "first backoff = base")
	_check(s.is_reconnecting(), "is_reconnecting while waiting")
	_check(s.send_rematch() == -1, "intents rejected while reconnecting")
	s.update(s.backoff_base * 0.5)
	_check(transports.size() == 1, "no reconnect before backoff elapses")
	s.update(s.backoff_base)
	_check(transports.size() == 2, "reconnect after backoff")
	# 第二次也失败 → 退避翻倍
	_cur().ready_state = 3
	s.update(0.016)
	_check(reconnects.size() == 2 and is_equal_approx(float(reconnects[1][1]), s.backoff_base * 2.0), "second backoff doubles")
	s.update(s.backoff_base * 2.0 + 0.01)
	_check(transports.size() == 3, "third connection attempt")
	_cur().ready_state = 1
	s.update(0.016)
	_check(str(_cur().sent_messages()[0]["t"]) == "hello", "hello sent again on reconnect")
	# 服务端已处理到 seq 2：两条都按原 seq 重发以取回缓存 ack，不判失败
	var before := _cur().sent.size()
	_cur().push({"t": "welcome", "seat": "guest", "side": "opponent", "last_seq": 2, "room": {"state": "playing"}})
	_cur().push({"t": "events", "tick": 11, "events": [{"type": "stale"}]})
	s.update(0.016)
	_check(welcomes.size() == 2 and bool(welcomes[1][3]), "second welcome flagged as reconnect")
	_check(s.attempt == 0, "attempt counter reset after welcome")
	var resent_seqs: Array = []
	for m in _cur().sent_messages().slice(before):
		if str((m as Dictionary).get("t", "")) == "play_card":
			resent_seqs.append(int((m as Dictionary)["seq"]))
	_check(resent_seqs == [1, 2], "processed-but-unacked intents resent with original seq")
	_check(acks.is_empty(), "no local failure for intents the server processed")
	_check(s.awaiting_snapshot, "awaiting full snapshot after reconnect into playing room")
	_check(event_batches.is_empty(), "events before resync snapshot dropped")
	_cur().push({"t": "ack", "seq": 1, "ok": true, "reason": ""})
	_cur().push({"t": "ack", "seq": 2, "ok": false, "reason": "card_not_in_hand"})
	_cur().push({"t": "snapshot", "tick": 40, "state": {}})
	_cur().push({"t": "events", "tick": 41, "events": [{"type": "fresh"}]})
	s.update(0.016)
	_check(acks.size() == 2 and bool(acks[0][1]) and str(acks[1][2]) == "card_not_in_hand", "cached acks delivered once")
	_check(not s.awaiting_snapshot and event_batches.size() == 1, "events resume after snapshot")
	_check(s.send_rematch() == 3, "next seq continues from welcome.last_seq + 1")


func _test_socket_reconnect_drops_unsent() -> void:
	var s := _new_socket()
	s.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s, 0)
	s.send_ready(true)
	s.send_ready(false)
	s.send_ready(true)
	_cur().push({"t": "ack", "seq": 1, "ok": true, "reason": ""})
	s.update(0.016)
	_cur().ready_state = 3
	s.update(0.016)
	s.update(1.0)
	var before_count := transports.size()
	_check(before_count == 2, "reconnected transport")
	_cur().ready_state = 1
	s.update(0.016)
	var before := _cur().sent.size()
	# 服务端只处理到 seq 2：seq 3 从未到达 → 本地判失败，不在重连后补发过期操作
	_cur().push({"t": "welcome", "seat": "guest", "side": "opponent", "last_seq": 2, "room": {"state": "both_joined"}})
	s.update(0.016)
	var resent: Array = []
	for m in _cur().sent_messages().slice(before):
		if str((m as Dictionary).get("t", "")) == "ready":
			resent.append(int((m as Dictionary)["seq"]))
	_check(resent == [2], "only the processed unacked intent is resent")
	_check(acks.size() == 2 and acks[1] == [3, false, "disconnected", "ready"], "never-delivered intent fails locally")
	_check(not s.awaiting_snapshot, "no snapshot wait outside playing")
	_check(s.send_ready(true) == 4, "seq numbers already sent are never reused (3 was sent before the drop)")


func _test_socket_refresh_continues_seq() -> void:
	# 页面刷新：新客户端从 seq 1 起步，但服务端已处理到 7 → 从 8 续号
	var s := _new_socket()
	s.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s, 7)
	_check(s.next_seq == 8, "next seq = last_seq + 1 after fresh welcome")
	_check(s.send_ready(true) == 8, "first intent after refresh uses seq 8")


func _test_socket_fatal_and_give_up() -> void:
	var s := _new_socket()
	s.open("ws://h:8081", "room1", "bad", 1)
	_cur().ready_state = 1
	s.update(0.016)
	_cur().push({"t": "error", "code": "unauthorized", "message": "bad token"})
	s.update(0.016)
	_check(fatal == ["unauthorized"] and s.state == BattleSocket.State.CLOSED, "unauthorized is fatal")
	s.update(60.0)
	_check(transports.size() == 1, "no reconnect after fatal error")

	var s2 := _new_socket()
	s2.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s2, 0)
	_cur().push({"t": "error", "code": "rate_limited", "message": "slow down"})
	s2.update(0.016)
	_check(s2.is_online() and fatal.is_empty(), "rate_limited is not fatal")

	# 服务器一直不可达：连续失败超过上限 → connection_lost
	var s3 := _new_socket()
	s3.max_reconnect_attempts = 3
	s3.open("ws://h:8081", "room1", "tok", 1)
	for i in 10:
		_cur().ready_state = 3
		s3.update(0.016)
		s3.update(s3.backoff_max + 0.1)
	_check(lost == 1 and s3.state == BattleSocket.State.CLOSED, "gives up after max attempts")
	_check(transports.size() == 4, "1 initial + 3 retries")
	var delays: Array = []
	for r in reconnects:
		delays.append(float(r[1]))
	_check(delays == [0.5, 1.0, 2.0], "exponential backoff 0.5 / 1 / 2")
	# 连接超时（一直停在 CONNECTING）
	var s4 := _new_socket()
	s4.open("ws://h:8081", "room1", "tok", 1)
	s4.update(s4.connect_timeout + 0.5)
	_check(s4.state == BattleSocket.State.WAITING_RETRY, "connect timeout -> retry")


# N7：play_card 待确认超过 play_card_timeout 即作废，不重发；迟到的 ack 不再上报；seq 不复用。幂等意图照常重发。
func _test_socket_play_card_timeout() -> void:
	var s := _new_socket()
	s.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s, 0, "playing")
	_check(is_equal_approx(s.play_card_timeout, 1.5), "play_card timeout defaults to HUD PENDING_SECONDS (1.5s)")
	var p1: int = s.send_play_card("opponent_c1", {})
	var r2: int = s.send_ready(true)
	_check(p1 == 1 and r2 == 2, "play_card seq 1, ready seq 2")
	s.update(1.0)
	_check(acks.is_empty() and s.pending_seqs() == [1, 2], "nothing expires before the timeout")
	s.update(0.6)
	_check(acks.size() == 1 and acks[0] == [1, false, "timeout", "play_card"], "overdue play_card voided with reason timeout (%s)" % [acks])
	_check(s.pending_seqs() == [2] and s.voided_seqs() == [1], "voided seq tracked separately, ready still pending")
	s.update(s.ack_timeout)
	_check(_cur().sent_of_type("play_card").size() == 1, "voided play_card never retransmitted")
	var readies := _cur().sent_of_type("ready")
	_check(readies.size() == 2 and int(readies[1]["seq"]) == 2, "idempotent ready still retransmitted with the same seq")
	# 服务端其实执行了 seq 1：迟到的 ok:true 不再上报（本地已提示过一次），以后续快照为准
	_cur().push({"t": "ack", "seq": 1, "ok": true, "reason": ""})
	_cur().push({"t": "ack", "seq": 2, "ok": true, "reason": ""})
	s.update(0.016)
	_check(acks.size() == 2 and acks[1] == [2, true, "", "ready"], "late ack for voided play_card swallowed, ready ack delivered")
	_check(s.voided_seqs().is_empty(), "late ack clears the voided record")
	_cur().push({"t": "ack", "seq": 1, "ok": true, "reason": ""})
	s.update(0.016)
	_check(acks.size() == 2, "repeated late ack still swallowed")
	_check(s.send_play_card("opponent_c2", {}) == 3, "next play_card takes a fresh seq")
	# 及时确认的出牌不受时效影响
	_cur().push({"t": "ack", "seq": 3, "ok": true, "reason": ""})
	s.update(0.016)
	s.update(2.0)
	_check(acks.size() == 3 and acks[2] == [3, true, "", "play_card"], "timely play_card ack delivered normally, no later timeout")


# N7：收到 error rate_limited（被丢弃的消息不回 ack）→ 立即作废全部待确认出牌；幂等意图保留重发。
func _test_socket_rate_limited_voids_play_cards() -> void:
	var s := _new_socket()
	s.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s, 0, "playing")
	s.send_play_card("opponent_c1", {})
	s.send_play_card("opponent_c2", {})
	s.send_rematch()
	_cur().push({"t": "error", "code": "rate_limited", "message": "Too many messages."})
	s.update(0.016)
	_check(acks == [[1, false, "timeout", "play_card"], [2, false, "timeout", "play_card"]], "rate_limited voids pending play_cards at once (%s)" % [acks])
	_check(server_errors == ["rate_limited"] and s.is_online(), "rate_limited still reported, connection kept")
	_check(s.pending_seqs() == [3] and s.voided_seqs() == [1, 2], "rematch stays pending")
	s.update(s.ack_timeout + 0.1)
	_check(_cur().sent_of_type("play_card").size() == 2, "dropped play_cards not resent after rate limit")
	_check(_cur().sent_of_type("rematch").size() == 2, "rematch resent after ack timeout")
	_cur().push({"t": "ack", "seq": 2, "ok": false, "reason": "card_not_in_hand"})
	s.update(0.016)
	_check(acks.size() == 2, "late ok:false for voided play_card not reported twice")
	_check(s.send_play_card("opponent_c3", {}) == 4, "voided seqs not reused")


# N7：断线等待期间出牌同样到期作废；重连后不补发；续号不回退到已发出的 seq。
func _test_socket_play_card_expires_while_offline() -> void:
	var s := _new_socket()
	s.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s, 0, "playing")
	s.send_play_card("opponent_c1", {})
	s.send_play_card("opponent_c2", {})
	_cur().ready_state = 3
	s.update(0.016)
	_check(s.state == BattleSocket.State.WAITING_RETRY, "dropped while play_cards pending")
	s.update(0.6)
	_check(transports.size() == 2, "reconnect attempt started")
	s.update(1.0)
	_check(acks.size() == 2 and str(acks[0][2]) == "timeout" and str(acks[1][2]) == "timeout", "pending play_cards expire while offline")
	# 服务端处理过 seq 1（未处理 2）：作废的出牌不按原 seq 重发；下一个 seq 为 3 而不是 2
	_go_online(s, 1, "playing")
	_check(_cur().sent_of_type("play_card").is_empty(), "voided play_cards not resent after reconnect")
	_check(acks.size() == 2, "no extra disconnected failure for already-voided play_cards")
	_check(s.next_seq == 3, "next seq never rewinds below already-sent numbers (%d)" % s.next_seq)


# N5：服务端以 4000 / "replaced" 关闭（同一凭证在另一标签页上线）→ 终止，不重连；其他关闭码照常重连。
func _test_socket_session_replaced() -> void:
	var s := _new_socket()
	s.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s, 3, "playing")
	s.send_ready(true)
	_cur().close_code = BattleSocket.CLOSE_REPLACED
	_cur().ready_state = 3
	s.update(0.016)
	_check(fatal == ["session_replaced"] and s.fatal_code == "session_replaced", "close code 4000 -> fatal session_replaced")
	_check(s.state == BattleSocket.State.CLOSED and reconnects.is_empty(), "replaced connection does not schedule a reconnect")
	_check(s.pending_seqs().is_empty() and acks.is_empty(), "pending intents dropped silently on replace")
	s.update(60.0)
	_check(transports.size() == 1 and not s.is_reconnecting(), "no reconnect after being replaced")
	_check(s.send_ready(false) == -1, "no intents after being replaced")
	# 4000 发生在鉴权阶段也终止
	var s2 := _new_socket()
	s2.open("ws://h:8081", "room1", "tok", 1)
	_cur().ready_state = 1
	s2.update(0.016)
	_cur().close_code = 4000
	_cur().ready_state = 3
	s2.update(0.016)
	_check(fatal == ["session_replaced"] and s2.state == BattleSocket.State.CLOSED, "4000 before welcome is also terminal")
	# 其他关闭码（如服务器重启 1001、异常断开 -1）仍然重连
	var s3 := _new_socket()
	s3.open("ws://h:8081", "room1", "tok", 1)
	_go_online(s3, 0)
	_cur().close_code = 1001
	_cur().ready_state = 3
	s3.update(0.016)
	_check(fatal.is_empty() and s3.state == BattleSocket.State.WAITING_RETRY, "non-4000 close still reconnects")


# 协议 v3：hello 收到 room_not_found（服务器重启后房间不存在）→ 终止不重连；room_closed 的 reason 记录下来；
# welcome 带出 team / mode。
func _test_socket_v3_room_end() -> void:
	var s := _new_socket()
	s.open("ws://h:8081", "room1", "tok", 3)
	_cur().ready_state = 1
	s.update(0.016)
	_cur().push({"t": "error", "code": "room_not_found", "message": "Room not found."})
	s.update(0.016)
	_check(fatal == ["room_not_found"] and s.state == BattleSocket.State.CLOSED, "hello room_not_found is terminal")
	s.update(120.0)
	_check(transports.size() == 1 and reconnects.is_empty() and lost == 0, "no reconnect loop after room_not_found")
	# 对战中服务器重启：断线 → 重连 → hello room_not_found → 终止
	var s2 := _new_socket()
	s2.open("ws://h:8081", "room1", "tok", 3)
	_go_online(s2, 0, "playing")
	_cur().close_code = 1001
	_cur().ready_state = 3
	s2.update(0.016)
	s2.update(1.0)
	_check(transports.size() == 2, "reconnect attempted after the server went away")
	_cur().ready_state = 1
	s2.update(0.016)
	_cur().push({"t": "error", "code": "room_not_found", "message": "Room not found."})
	s2.update(0.016)
	s2.update(120.0)
	_check(fatal == ["room_not_found"] and transports.size() == 2 and s2.state == BattleSocket.State.CLOSED, "restart mid-match ends without endless reconnecting")
	# room_closed 带 reason（部署排空）
	var s3 := _new_socket()
	s3.open("ws://h:8081", "room1", "tok", 3)
	_go_online(s3, 0)
	_cur().push({"t": "error", "code": "room_closed", "reason": "server_update", "message": "Room is closed."})
	s3.update(0.016)
	_check(fatal == ["room_closed"] and s3.fatal_reason == "server_update", "room_closed reason kept (%s)" % s3.fatal_reason)
	# welcome 的 team / mode
	var s4 := _new_socket()
	s4.open("ws://h:8081", "room1", "tok", 3)
	_cur().ready_state = 1
	s4.update(0.016)
	_cur().push({"t": "welcome", "seat": "s3", "side": "b2", "last_seq": 0, "room": {"state": "waiting_for_players", "mode": "2v2", "seats": {"s3": {"team": "B"}}}})
	s4.update(0.016)
	_check(s4.seat == "s3" and s4.side == "b2" and s4.team == "B" and s4.mode == "2v2", "welcome seat / side / team / mode")
	_check(not _cur().sent[0].contains("resume"), "hello carries no resume ticket")
