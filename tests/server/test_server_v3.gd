extends "res://tests/server/test_server_rooms.gd"

# Room protocol end to end (docs/rooms_and_protocol.md): 2v2 with four
# clients, private hands and events, disconnects and forfeits, resume tickets (rotation, expiry,
# revocation), unknown rooms after a restart, and draining before a deployment. Drain requests are
# signed with a temporary ed25519 key; tools/ci/drain_server.sh runs against a local instance on
# 19080/19081. Other ports: 18092 to 18095.

const Room := preload("res://server/room.gd")
const DrainAuth := preload("res://server/drain_auth.gd")

const HTTP_V := 18092
const WS_V := 18093
const HTTP_W := 18094
const WS_W := 18095
const HTTP_S := 19080
const WS_S := 19081
const HTTP_LEGACY := 19082
const TICKET_TTL := 1.0
const SEAT_TIMEOUT_W := 0.6
const DRAIN_LINGER := 0.6
const KEY_DIR := "user://server_v3_keys"
const SIDES_2V2 := {"s0": "a1", "s1": "b1", "s2": "a2", "s3": "b2"}
const TEAMS_2V2 := {"s0": "A", "s1": "B", "s2": "A", "s3": "B"}

var key_path: String = ""
var wrong_key_path: String = ""
var signers_path: String = ""
var _seqs: Dictionary = {}


class FakeConn:
	extends RefCounted
	var sent: Array = []
	var closed: bool = false
	var code: int = 0

	func send(m: Dictionary) -> void:
		sent.append(m)

	func close_with(p_code: int, _reason: String) -> void:
		closed = true
		code = p_code

	func has(t: String) -> bool:
		for m in sent:
			if str(m.get("t", "")) == t:
				return true
		return false


func _run() -> void:
	suite_name = "test_server_v3"
	_unit_rooms_v3()
	var keys_ok := _make_keys()
	_check(keys_ok, "temporary ed25519 keys and allowed_signers created")
	var v = _start_server(HTTP_V, WS_V, {
		"countdown_seconds": 0.3, "reconnect_grace": GRACE, "max_pauses_per_seat": 2,
		"max_messages_per_second": 100, "max_rooms_per_ip_per_minute": 1000, "max_rooms": 100,
		"max_live_rooms_per_ip": 1000, "resume_ticket_ttl": TICKET_TTL, "web_root": "user://does_not_exist_dir",
	})
	var w = _start_server(HTTP_W, WS_W, {
		"countdown_seconds": 0.3, "reconnect_grace": 5.0, "seat_connect_timeout": SEAT_TIMEOUT_W,
		"max_rooms_per_ip_per_minute": 1000, "max_live_rooms_per_ip": 1000, "max_rooms": 4, "room_weight_2v2": 2,
		"drain_result_linger": DRAIN_LINGER, "deploy_signers_path": signers_path,
		"web_root": "user://does_not_exist_dir",
	})
	var s = _start_server(HTTP_S, WS_S, {
		"countdown_seconds": 0.3, "max_rooms_per_ip_per_minute": 1000, "max_live_rooms_per_ip": 1000,
		"drain_result_linger": DRAIN_LINGER, "deploy_signers_path": signers_path,
		"web_root": "user://does_not_exist_dir",
	})
	_check(v != null and w != null and s != null, "v3 servers started")
	if v != null and w != null and s != null and keys_ok:
		await _test_modes(v)
		await _test_2v2_flow()
		await _test_2v2_disconnect_forfeit()
		await _test_double_connection()
		await _test_resume_tickets()
		await _test_waiting_room_and_errors()
		await _test_capacity_weight()
		await _test_drain_endpoint(w)
		await _test_drain_script(s)
		await _test_restart(v)
		_test_logs_v3()
	_remove_keys()
	_finish()


# The server requires increasing seq per seat, so a new connection continues after welcome.last_seq.
func _seq(w: WsClient) -> int:
	var id := w.get_instance_id()
	if not _seqs.has(id):
		var base := 0
		for m in w.received:
			if str(m.get("t", "")) == "welcome":
				base = int(m.get("last_seq", 0))
		_seqs[id] = base
	var n: int = int(_seqs[id]) + 1
	_seqs[id] = n
	return n


func _intent(w: WsClient, msg: Dictionary) -> int:
	var seq := _seq(w)
	var m := msg.duplicate(true)
	m["seq"] = seq
	w.send(m)
	return seq


func _create(port: int, mode: String, extra: Dictionary = {}) -> Dictionary:
	return await _api(port, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": mode}, "", extra)


func _resume(port: int, ticket: String, room_id: String = "") -> Dictionary:
	var body := {"protocol_version": PROTO, "resume_ticket": ticket}
	if not room_id.is_empty():
		body["room_id"] = room_id
	return await _api(port, "POST", "/api/rooms/resume", body)


static func _err_of(res: Dictionary) -> String:
	var j: Dictionary = res.get("json", {})
	return str(j.get("error", ""))


func _health(port: int) -> Dictionary:
	var h := await _http(port, "GET", "/healthz")
	var j: Dictionary = h.get("json", {})
	return j


# Creates a 2v2 room with four connected seats. Returns {room_id, invite, seats: {s0: {w, token,
# ticket, side, team}}}.
func _setup_2v2(http_port: int, ws_port: int, ready: bool) -> Dictionary:
	var created := await _create(http_port, "2v2")
	var cj: Dictionary = created.get("json", {})
	var room_id := str(cj.get("room_id", ""))
	var invite := str(cj.get("invite_token", ""))
	var seats := {"s0": {"token": str(cj.get("session_token", "")), "ticket": str(cj.get("resume_ticket", "")), "side": str(cj.get("side", "")), "team": str(cj.get("team", ""))}}
	for i in 3:
		var jr := await _join_room(invite, http_port)
		var jj: Dictionary = jr.get("json", {})
		seats[str(jj.get("seat", "?%d" % i))] = {"token": str(jj.get("session_token", "")), "ticket": str(jj.get("resume_ticket", "")), "side": str(jj.get("side", "")), "team": str(jj.get("team", ""))}
	for n in ["s0", "s1", "s2", "s3"]:
		if not seats.has(n):
			_check(false, "2v2 seat %s assigned" % n)
			return {}
		var sd: Dictionary = seats[n]
		sd["w"] = await _ws_hello(ws_port, room_id, str(sd["token"]))
	if ready:
		for n in ["s0", "s1", "s2", "s3"]:
			var sd: Dictionary = seats[n]
			_intent(sd["w"], {"t": "ready", "ready": true})
		var ok := await _wait(func() -> bool: return _all_seats(seats, func(c: WsClient) -> bool: return c.has("start")), 5.0)
		_check(ok, "2v2: all four seats receive start")
	return {"room_id": room_id, "invite": invite, "seats": seats}


static func _all_seats(seats: Dictionary, pred: Callable) -> bool:
	for n in seats:
		var sd: Dictionary = seats[n]
		if not pred.call(sd["w"]):
			return false
	return true


static func _client(r: Dictionary, seat: String) -> WsClient:
	var seats: Dictionary = r["seats"]
	var sd: Dictionary = seats[seat]
	return sd["w"]


func _leave_all(r: Dictionary) -> void:
	var seats: Dictionary = r.get("seats", {})
	for n in seats:
		var c: WsClient = (seats[n] as Dictionary)["w"]
		if c.is_open():
			_intent(c, {"t": "leave"})
	await _wait(func() -> bool: return _all_seats(seats, func(c: WsClient) -> bool: return c.closed), 3.0)


func _close_code(w: WsClient) -> int:
	return w.peer.get_close_code()


# 1v1 room with both sides connected, optionally started. Returns {room_id, invite, host, guest,
# host_token, guest_token, host_ticket, guest_ticket}.
func _setup_1v1(http_port: int, ws_port: int, play: bool) -> Dictionary:
	var created := await _create(http_port, "1v1")
	var cj: Dictionary = created.get("json", {})
	var joined := await _join_room(str(cj.get("invite_token", "")), http_port)
	var jj: Dictionary = joined.get("json", {})
	var room_id := str(cj.get("room_id", ""))
	var host := await _ws_hello(ws_port, room_id, str(cj.get("session_token", "")))
	var guest := await _ws_hello(ws_port, room_id, str(jj.get("session_token", "")))
	if play:
		_intent(host, {"t": "ready", "ready": true})
		_intent(guest, {"t": "ready", "ready": true})
		var ok := await _wait(func() -> bool: return host.has("start") and guest.has("start"), 4.0)
		_check(ok, "1v1 room reaches playing")
	return {
		"room_id": room_id, "invite": str(cj.get("invite_token", "")), "host": host, "guest": guest,
		"host_token": str(cj.get("session_token", "")), "guest_token": str(jj.get("session_token", "")),
		"host_ticket": str(cj.get("resume_ticket", "")), "guest_ticket": str(jj.get("resume_ticket", "")),
	}


# --- Unit checks

func _unit_rooms_v3() -> void:
	var cfg: Dictionary = ServerConfig.DEFAULTS.duplicate(true)
	cfg["countdown_seconds"] = 0.1
	cfg["reconnect_grace"] = 1.0
	cfg["max_pauses_per_seat"] = 1
	var file_cfg := ServerConfig.load_file(ServerConfig.DEFAULT_PATH)
	_check(int(file_cfg["protocol_version"]) == PROTO and PROTO == 6 and is_equal_approx(float(file_cfg["resume_ticket_ttl"]), 900.0), "server_config: protocol 6, resume_ticket_ttl 900 s")
	var made: Array = []
	var factory := func(sd: int, ds: Dictionary, m: Dictionary):
		var st := StubSim.new(sd, ds, m)
		made.append(st)
		return st
	# 2v2 seat mapping and match parameters
	var r2 = Room.new("cd".repeat(16), cfg, null, factory, 0.0, "2v2")
	r2.open_for_host(0.0)
	var order: Array = []
	for i in 3:
		var c: Dictionary = r2.join_next(0.0)
		order.append(str(c["seat"]))
	_check(order == ["s1", "s2", "s3"] and r2.state == "both_joined" and r2.join_status() == "full", "unit: 2v2 seats fill s1, s2, s3 in order")
	var rs: Dictionary = r2.room_state()
	var seats: Dictionary = rs["seats"]
	var map_ok := true
	for n in SIDES_2V2:
		var sd: Dictionary = seats[n]
		map_ok = map_ok and str(sd["side"]) == str(SIDES_2V2[n]) and str(sd["team"]) == str(TEAMS_2V2[n]) and bool(sd["is_host"]) == (n == "s0")
	_check(map_ok and str(rs["mode"]) == "2v2", "unit: seat -> side / team mapping s0 a1 A, s1 b1 B, s2 a2 A, s3 b2 B")
	var conns := {}
	for n in ["s0", "s1", "s2"]:
		conns[n] = FakeConn.new()
		r2.attach(n, conns[n], 0.0)
		r2.handle_message(n, {"t": "ready", "seq": 1, "ready": true}, 0.0)
	_check(r2.state == "both_joined", "unit: 3 of 4 ready (4th offline) -> no countdown")
	conns["s3"] = FakeConn.new()
	r2.attach("s3", conns["s3"], 0.0)
	_check(r2.state == "both_joined", "unit: 4th online but not ready -> no countdown")
	r2.handle_message("s3", {"t": "ready", "seq": 1, "ready": true}, 0.0)
	_check(r2.state == "countdown" and made.size() == 1, "unit: all four ready -> countdown")
	var st = made[0]
	var mp: Dictionary = st.match_param
	var seat_list: Array = mp.get("seats", [])
	_check(str(mp.get("mode", "")) == "2v2" and seat_list.size() == 4 and str((seat_list[2] as Dictionary)["side"]) == "a2" and str((seat_list[2] as Dictionary)["team"]) == "A", "unit: sim gets match {mode 2v2, seats side/team}")
	var ds: Dictionary = st.draw_seeds
	var distinct := {}
	for k in ds:
		distinct[int(ds[k])] = true
	_check(ds.size() == 4 and distinct.size() == 4 and ds.has("a1") and ds.has("b2"), "unit: independent draw seed per seat")
	_check(st.tactics_enabled.values().all(func(x): return not bool(x)), "unit: tactics AI disabled for all four seats")

	# With no pauses left a disconnect does not pause, but the grace period still ends in a forfeit
	var r1 = Room.new("ef".repeat(16), cfg, null, factory, 0.0, "1v1")
	r1.open_for_host(0.0)
	r1.join_next(0.0)
	var h := FakeConn.new()
	var g := FakeConn.new()
	r1.attach("s0", h, 0.0)
	r1.attach("s1", g, 0.0)
	r1.handle_message("s0", {"t": "ready", "seq": 1, "ready": true}, 0.0)
	r1.handle_message("s1", {"t": "ready", "seq": 1, "ready": true}, 0.0)
	r1.tick(0.2, 0.2)
	_check(r1.state == "playing", "unit: 1v1 playing")
	r1.on_conn_closed(g, 0.3)
	_check(r1.paused and r1.pause_seat == "s1", "unit: disconnect pauses")
	var g2 := FakeConn.new()
	r1.attach("s1", g2, 0.5)
	_check(not r1.paused, "unit: reconnect resumes")
	r1.on_conn_closed(g2, 0.6)
	_check(not r1.paused, "unit: pauses exhausted -> no pause")
	var gl: float = float(r1.room_state()["seats"]["s1"]["grace_left"])
	_check(gl > 0.5 and gl <= 1.0 and float(r1.room_state()["seats"]["s0"]["grace_left"]) == 0.0, "unit: RoomState shows grace_left for an offline seat without a pause (%s)" % gl)
	r1.tick(0.1, 1.5)
	_check(r1.state == "playing", "unit: exhausted seat still within grace")
	r1.tick(0.1, 1.7)
	var res: Dictionary = r1.result
	_check(r1.state == "finished" and str(res.get("winner_team", "")) == "A" and str(res.get("winner_side", "")) == "player" and str(res.get("forfeit_seat", "")) == "s1", "unit: exhausted seat's grace expires -> its team forfeits: %s" % [res])

	# /resume is not activity: a seat that never connects is freed as usual and the room's idle time
	# goes on
	var cfg2: Dictionary = ServerConfig.DEFAULTS.duplicate(true)
	var r3 = Room.new("ab".repeat(16), cfg2, null, factory, 0.0, "1v1")
	r3.open_for_host(0.0)
	r3.attach("s0", FakeConn.new(), 0.0)
	r3.join_next(0.0)
	var act0: float = r3.last_activity
	r3.tick(0.1, 30.0)
	r3.resume_seat("s1", 30.0)
	r3.resume_seat("s1", 55.0)
	_check(is_equal_approx(r3.last_activity, act0), "unit: /resume does not refresh room idle timer")
	r3.tick(0.1, 61.0)
	_check(not bool(r3.seats["s1"].joined), "unit: repeated /resume without WS hello does not keep a seat alive")
	# An online seat replaced by /resume: no pause, pauses_used unchanged, usual grace period
	var r4 = Room.new("ac".repeat(16), cfg, null, factory, 0.0, "1v1")
	r4.open_for_host(0.0)
	r4.join_next(0.0)
	var h4 := FakeConn.new()
	var g4 := FakeConn.new()
	r4.attach("s0", h4, 0.0)
	r4.attach("s1", g4, 0.0)
	r4.handle_message("s0", {"t": "ready", "seq": 1, "ready": true}, 0.0)
	r4.handle_message("s1", {"t": "ready", "seq": 1, "ready": true}, 0.0)
	r4.tick(0.2, 0.2)
	r4.resume_seat("s1", 0.3)
	_check(g4.closed and g4.code == 4000 and not r4.paused and int(r4.seats["s1"].pauses_used) == 0, "unit: /resume of an online seat -> old conn 4000, no pause, pauses_used unchanged")
	_check(float(r4.room_state()["seats"]["s1"]["grace_left"]) > 0.0, "unit: resumed-away seat shows grace_left")
	r4.attach("s1", FakeConn.new(), 0.4)
	_check(r4.state == "playing" and int(r4.seats["s1"].pauses_used) == 0, "unit: seat back, still no pause counted")


# --- Mode validation

func _test_modes(v) -> void:
	var bad := await _create(HTTP_V, "3v3")
	_check(int(bad["status"]) == 400 and _err_of(bad) == "bad_request", "mode 3v3 -> 400 bad_request")
	var bad2 := await _api(HTTP_V, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": 2})
	_check(int(bad2["status"]) == 400, "non-string mode -> 400")
	var def := await _api(HTTP_V, "POST", "/api/rooms", {"protocol_version": PROTO})
	var dj: Dictionary = def.get("json", {})
	_check(int(def["status"]) == 201 and str(dj.get("mode", "")) == "1v1", "missing mode defaults to 1v1")
	await _api(HTTP_V, "POST", "/api/rooms/%s/leave" % str(dj.get("room_id", "")), null, str(dj.get("session_token", "")))
	var old: Array[String] = v.manager.modes
	var only: Array[String] = ["1v1"]
	v.manager.modes = only
	var na := await _create(HTTP_V, "2v2")
	_check(int(na["status"]) == 400 and _err_of(na) == "mode_unavailable", "2v2 without core support -> 400 mode_unavailable")
	v.manager.modes = old
	var old_v := await _api(HTTP_V, "POST", "/api/rooms", {"protocol_version": 2, "mode": "1v1"})
	_check(int(old_v["status"]) == 400 and _err_of(old_v) == "version_mismatch", "protocol v2 client -> version_mismatch")


# --- Main 2v2 flow

func _test_2v2_flow() -> void:
	stub_time_limit = 1.5
	var sims_before := sims.size()
	var created := await _create(HTTP_V, "2v2")
	var cj: Dictionary = created.get("json", {})
	_check(int(created["status"]) == 201 and str(cj.get("seat", "")) == "s0" and str(cj.get("side", "")) == "a1" and str(cj.get("team", "")) == "A" and str(cj.get("mode", "")) == "2v2", "2v2 create -> s0 / a1 / A")
	_check(_is_hex(str(cj.get("resume_ticket", "")), 64) and str(cj.get("invite_path", "")).begins_with("/join/"), "2v2 create returns resume_ticket and invite_path")
	var room_id := str(cj.get("room_id", ""))
	var invite := str(cj.get("invite_token", ""))
	var seats := {"s0": {"token": str(cj.get("session_token", ""))}}
	var joins_ok := true
	for i in 3:
		var jr := await _join_room(invite, HTTP_V)
		var jj: Dictionary = jr.get("json", {})
		var n := "s%d" % (i + 1)
		joins_ok = joins_ok and int(jr["status"]) == 200 and str(jj.get("seat", "")) == n and str(jj.get("side", "")) == str(SIDES_2V2[n]) and str(jj.get("team", "")) == str(TEAMS_2V2[n]) and str(jj.get("mode", "")) == "2v2"
		seats[n] = {"token": str(jj.get("session_token", ""))}
		if i == 1:
			var st := await _api(HTTP_V, "GET", "/api/rooms/" + room_id, null, str((seats["s0"] as Dictionary)["token"]))
			_check(str(st["json"].get("room", {}).get("state", "")) == "waiting_for_guest", "2v2 with 3 seats still waiting")
	_check(joins_ok, "2v2 joins fill s1 (b1/B), s2 (a2/A), s3 (b2/B)")
	var fifth := await _join_room(invite, HTTP_V)
	_check(int(fifth["status"]) == 409 and _err_of(fifth) == "room_full", "5th player -> 409 room_full")
	for n in ["s0", "s1", "s2", "s3"]:
		var sd: Dictionary = seats[n]
		sd["w"] = await _ws_hello(WS_V, room_id, str(sd["token"]))
		var wel: Dictionary = (sd["w"] as WsClient).take("welcome")
		_check(str(wel.get("seat", "")) == n and str(wel.get("side", "")) == str(SIDES_2V2[n]) and str(wel.get("team", "")) == str(TEAMS_2V2[n]) and str(wel.get("mode", "")) == "2v2", "welcome %s fields" % n)
	var r := {"room_id": room_id, "seats": seats}
	var s0 := _client(r, "s0")
	var rs := s0.last_room()
	_check(str(rs.get("state", "")) == "both_joined" and (rs.get("seats", {}) as Dictionary).size() == 4 and (rs.get("rematch", {}) as Dictionary).size() == 4 and rs.has("draining"), "2v2 RoomState has four seats, rematch map and draining")
	# Three ready seats start nothing; the fourth starts the countdown
	for n in ["s0", "s1", "s2"]:
		_intent(_client(r, n), {"t": "ready", "ready": true})
	await _wait(func() -> bool: return bool(s0.last_room().get("seats", {}).get("s2", {}).get("ready", false)), 2.0)
	await _sleep(0.2)
	_check(str(s0.last_room().get("state", "")) == "both_joined", "3 of 4 ready -> no countdown")
	_intent(_client(r, "s3"), {"t": "ready", "ready": true})
	var started := await _wait(func() -> bool: return _all_seats(seats, func(c: WsClient) -> bool: return c.has("start")), 4.0)
	_check(started, "all four ready -> countdown -> all four get start")
	_check(sims.size() == sims_before + 1, "one sim for the 2v2 battle")
	var sim = sims[sims.size() - 1]
	_check(str(sim.mode) == "2v2" and sim.sides.size() == 4, "server built the sim with match mode 2v2")
	await _wait(func() -> bool: return _all_seats(seats, func(c: WsClient) -> bool: return not c.last_snapshot().is_empty()), 2.0)
	_check_hands_2v2(r)
	# Each seat plays its own shield; a2 cannot play a1's card
	var acks := {}
	for n in ["s0", "s1", "s2", "s3"]:
		var side := str(SIDES_2V2[n])
		acks[n] = _intent(_client(r, n), {"t": "play_card", "card_id": "%s_c1" % side, "target": {}})
	var all_acked := await _wait(func() -> bool:
		for n in acks:
			if not _client(r, n).has_ack(int(acks[n])):
				return false
		return true, 2.0)
	var plays_ok := all_acked
	for n in acks:
		plays_ok = plays_ok and bool(_client(r, n).take_ack(int(acks[n])).get("ok", false))
	_check(plays_ok, "each seat plays its own card (4 ok acks)")
	var steal := _intent(_client(r, "s2"), {"t": "play_card", "card_id": "a1_c2", "target": {}})
	await _wait(func() -> bool: return _client(r, "s2").has_ack(steal), 2.0)
	_check(str(_client(r, "s2").take_ack(steal).get("reason", "")) == "card_not_in_hand", "teammate cannot play a1's card")
	var sides_played: Array = sim.plays.map(func(p): return str(p["side"]))
	sides_played.sort()
	_check(sim.play_count == 4 and sides_played == ["a1", "a2", "b1", "b2"], "exactly one play per seat executed: %s" % [sides_played])
	# After the play the teammate sees only the public part of the refill
	await _wait(func() -> bool: return _drawn_after_play(_client(r, "s2"), "a1"), 2.0)
	_check(_drawn_after_play(_client(r, "s2"), "a1") and not _private_leak(_client(r, "s2"), "a2"), "teammate sees a1's draw without card face")
	# Result
	var fin := await _wait(func() -> bool: return _all_seats(seats, func(c: WsClient) -> bool: return str(c.last_room().get("state", "")) == "finished"), 4.0)
	var res: Dictionary = s0.last_room().get("result", {})
	_check(fin and str(res.get("winner_team", "")) == "A" and str(res.get("winner_side", "")) == "A" and str(res.get("reason", "")) == "time_limit", "2v2 finished: winner_team A by time_limit (%s)" % [res])
	_check(bool(_client(r, "s3").last_snapshot().get("state", {}).get("is_over", false)), "final snapshot sent to every seat")
	# Rematch: three votes are not enough, the fourth starts it
	stub_time_limit = 600.0
	for n in seats:
		_client(r, n).take("start")
	for n in ["s0", "s1", "s2"]:
		_intent(_client(r, n), {"t": "rematch"})
	await _wait(func() -> bool: return bool(_client(r, "s3").last_room().get("rematch", {}).get("s2", false)), 2.0)
	await _sleep(0.2)
	var rm: Dictionary = _client(r, "s3").last_room().get("rematch", {})
	_check(str(_client(r, "s3").last_room().get("state", "")) == "finished" and bool(rm.get("s0", false)) and not bool(rm.get("s3", true)), "3 of 4 rematch votes -> still finished")
	_intent(_client(r, "s3"), {"t": "rematch"})
	var again := await _wait(func() -> bool: return _all_seats(seats, func(c: WsClient) -> bool: return c.has("start")), 4.0)
	_check(again and sims.size() == sims_before + 2, "4th rematch vote -> new battle for all four")
	var s2 = sims[sims.size() - 1]
	_check(int(s2.draw_seeds.get("a1", 0)) != int(sim.draw_seeds.get("a1", 0)), "rematch uses new draw seeds")
	# One player leaving during the battle makes the team lose at once
	_intent(_client(r, "s1"), {"t": "leave"})
	var ff := await _wait(func() -> bool: return str(s0.last_room().get("state", "")) == "finished", 2.0)
	var fres: Dictionary = s0.last_room().get("result", {})
	_check(ff and str(fres.get("winner_team", "")) == "A" and str(fres.get("reason", "")) == "forfeit" and str(fres.get("forfeit_seat", "")) == "s1", "leave during 2v2 -> team B forfeits")
	var rem := _intent(s0, {"t": "rematch"})
	await _wait(func() -> bool: return s0.has_ack(rem), 2.0)
	_check(str(s0.take_ack(rem).get("reason", "")) == "opponent_left", "rematch with an empty seat rejected")
	await _leave_all(r)
	var closed := await _join_room(invite, HTTP_V)
	_check(int(closed["status"]) == 410, "all left -> room closed")


func _check_hands_2v2(r: Dictionary) -> void:
	for n in ["s0", "s1", "s2", "s3"]:
		var c := _client(r, n)
		var side := str(SIDES_2V2[n])
		var st: Dictionary = c.last_snapshot().get("state", {})
		var hand: Array = st.get("hand", [])
		var own := not hand.is_empty() and hand.all(func(x): return str(x["card_id"]).begins_with(side + "_c"))
		var text := JSON.stringify(Serde.encode(st))
		var leak := false
		for other in SIDES_2V2.values():
			if str(other) != side and text.contains("\"%s_c" % str(other)):
				leak = true
		var sides_st: Dictionary = st.get("sides", {})
		_check(own and not leak and sides_st.size() == 4, "%s snapshot: only own hand (no other seat's card ids, teammate included)" % n)
		_check(not _private_leak(c, side), "%s events: no private card fields of other seats" % n)
		var own_drawn := false
		for ev in c.events:
			var e: Dictionary = ev
			if str(e.get("type", "")) == "card_drawn" and str(e.get("side", "")) == side and e.has("card"):
				own_drawn = true
		_check(own_drawn, "%s receives own card_drawn with card" % n)


# True when another seat's private event reached this viewer with its card.
static func _private_leak(c: WsClient, viewer_side: String) -> bool:
	for ev in c.events:
		var e: Dictionary = ev
		var t := str(e.get("type", ""))
		var owner := str(e.get("side", ""))
		if owner == viewer_side:
			continue
		if t in ["card_drawn", "signature_ready"] and e.has("card"):
			return true
		if t == "card_rejected":
			return true
		if t == "card_recycled" and (e.has("card_id") or e.has("def_id")):
			return true
	return false


static func _drawn_after_play(c: WsClient, side: String) -> bool:
	for ev in c.events:
		var e: Dictionary = ev
		if str(e.get("type", "")) == "card_drawn" and str(e.get("side", "")) == side and str(e.get("reason", "")) == "draw":
			return true
	return false


# --- 2v2 disconnects

func _test_2v2_disconnect_forfeit() -> void:
	stub_time_limit = 600.0
	var r := await _setup_2v2(HTTP_V, WS_V, true)
	if r.is_empty():
		return
	var seats: Dictionary = r["seats"]
	var sim = sims[sims.size() - 1]
	var s3 := _client(r, "s3")
	await _drop(s3)
	var paused := await _wait(func() -> bool:
		for n in ["s0", "s1", "s2"]:
			if not _client(r, n).has("paused"):
				return false
		return true, 2.0)
	var pm := _client(r, "s1").take("paused")
	_check(paused and str(pm.get("seat", "")) == "s3", "2v2: one seat drops -> all three others paused (seat s3)")
	_check(bool(_client(r, "s0").last_room().get("paused", false)) and str(_client(r, "s0").last_room().get("pause_seat", "")) == "s3", "RoomState paused / pause_seat s3")
	var t0: int = sim.tick
	await _sleep(0.3)
	_check(sim.tick == t0, "2v2: whole battle frozen while paused")
	var back := await _ws_hello(WS_V, str(r["room_id"]), str((seats["s3"] as Dictionary)["token"]))
	(seats["s3"] as Dictionary)["w"] = back
	var resumed := await _wait(func() -> bool:
		for n in ["s0", "s1", "s2"]:
			if not _client(r, n).has("resumed"):
				return false
		return back.has("snapshot"), 2.0)
	_check(resumed, "2v2: reconnect -> everyone resumed, returning seat gets snapshot")
	_check(not (back.last_snapshot().get("state", {}).get("hand", []) as Array).is_empty(), "returning seat gets own hand")
	# s2 (team A) disconnects for good: team A loses
	await _drop(_client(r, "s2"))
	var fin := await _wait(func() -> bool: return str(_client(r, "s1").last_room().get("state", "")) == "finished", GRACE + 2.0)
	var res: Dictionary = _client(r, "s1").last_room().get("result", {})
	_check(fin and str(res.get("winner_team", "")) == "B" and str(res.get("reason", "")) == "forfeit" and str(res.get("forfeit_seat", "")) == "s2", "2v2: grace expires -> the dropped seat's team loses (%s)" % [res])
	seats.erase("s2")
	await _leave_all(r)


# --- Two connections with one credential

func _test_double_connection() -> void:
	var r := await _setup_1v1(HTTP_V, WS_V, false)
	var host: WsClient = r["host"]
	var tab2 := await _ws_hello(WS_V, str(r["room_id"]), str(r["host_token"]))
	var replaced := await _wait(func() -> bool: return host.closed, 2.0)
	_check(replaced and _close_code(host) == 4000, "same credentials on a second connection -> old one closed with 4000 (%d)" % _close_code(host))
	_check(tab2.is_open() and tab2.has("welcome"), "new connection kept")
	var guest: WsClient = r["guest"]
	await _sleep(0.2)
	_check(bool(guest.last_room().get("seats", {}).get("s0", {}).get("connected", false)), "host still shown online")
	_intent(tab2, {"t": "leave"})
	await _wait(func() -> bool: return guest.closed, 2.0)


# --- Resume tickets

func _test_resume_tickets() -> void:
	var r := await _setup_1v1(HTTP_V, WS_V, true)
	var host: WsClient = r["host"]
	var guest: WsClient = r["guest"]
	var room_id := str(r["room_id"])
	var t1 := str(r["guest_ticket"])
	_check(t1 != str(r["guest_token"]), "resume ticket differs from session token")
	# A ticket is not a session credential
	var as_bearer := await _api(HTTP_V, "GET", "/api/rooms/" + room_id, null, t1)
	_check(int(as_bearer["status"]) == 401, "resume ticket is not a session token")
	# Success rotates session and ticket, closes the old connection with 4000 and voids the old
	# credentials
	var res := await _resume(HTTP_V, t1, room_id)
	var rj: Dictionary = res.get("json", {})
	var s2 := str(rj.get("session_token", ""))
	var t2 := str(rj.get("resume_ticket", ""))
	_check(int(res["status"]) == 200 and str(rj.get("seat", "")) == "s1" and str(rj.get("side", "")) == "opponent" and str(rj.get("team", "")) == "B" and str(rj.get("mode", "")) == "1v1" and str(rj.get("room_id", "")) == room_id and rj.has("ws_url"), "resume -> 200 with seat / side / team / ws_url")
	_check(_is_hex(s2, 64) and _is_hex(t2, 64) and s2 != str(r["guest_token"]) and t2 != t1 and s2 != t2, "resume rotates session token and ticket")
	var killed := await _wait(func() -> bool: return guest.closed, 2.0)
	_check(killed and _close_code(guest) == 4000, "old connection closed with 4000 after resume (%d)" % _close_code(guest))
	await _wait(func() -> bool: return not bool(host.last_room().get("seats", {}).get("s1", {}).get("connected", true)), 2.0)
	var rs1: Dictionary = host.last_room()["seats"]["s1"]
	_check(not host.has("paused") and int(rs1["pauses_used"]) == 0 and float(rs1["grace_left"]) > 0.0, "/resume of an online seat: no pause, pauses_used 0, grace_left shown (%s)" % [rs1])
	var old_get := await _api(HTTP_V, "GET", "/api/rooms/" + room_id, null, str(r["guest_token"]))
	_check(int(old_get["status"]) == 401, "old session token invalid after resume")
	var old_ws := await _ws_open(WS_V)
	old_ws.send({"t": "hello", "v": PROTO, "room_id": room_id, "session_token": str(r["guest_token"])})
	await _wait(func() -> bool: return old_ws.closed, 2.0)
	_check(str(old_ws.take("error").get("code", "")) == "unauthorized", "old session token rejected on WS")
	var reuse := await _resume(HTTP_V, t1, room_id)
	_check(int(reuse["status"]) == 401 and _err_of(reuse) == "ticket_invalid", "used ticket second time -> 401 ticket_invalid")
	var g2 := await _ws_hello(WS_V, room_id, s2)
	var wel := g2.take("welcome")
	_check(str(wel.get("seat", "")) == "s1" and not bool(wel.get("room", {}).get("paused", true)), "new session reconnects to the same seat, battle resumes")
	await _wait(func() -> bool: return g2.has("snapshot") and bool(host.last_room().get("seats", {}).get("s1", {}).get("connected", false)), 2.0)
	_check(g2.has("start") and g2.has("snapshot") and float(host.last_room()["seats"]["s1"]["grace_left"]) == 0.0, "resume: start + snapshot to returning seat, seat online again")
	# The ticket of an online seat outlives its TTL; using it replaces the host's connection (4000)
	await _sleep(TICKET_TTL + 0.2)
	var hres := await _resume(HTTP_V, str(r["host_ticket"]), room_id)
	var hj: Dictionary = hres.get("json", {})
	_check(int(hres["status"]) == 200 and str(hj.get("seat", "")) == "s0", "ticket of an online seat does not expire while connected")
	await _wait(func() -> bool: return host.closed, 2.0)
	_check(_close_code(host) == 4000, "host's old connection closed 4000")
	var h2 := await _ws_hello(WS_V, room_id, str(hj.get("session_token", "")))
	# Leaving revokes the ticket
	_intent(g2, {"t": "leave"})
	await _wait(func() -> bool: return g2.closed and str(h2.last_room().get("state", "")) == "finished", 2.0)
	var after_leave := await _resume(HTTP_V, t2, room_id)
	_check(int(after_leave["status"]) == 401 and _err_of(after_leave) == "ticket_invalid", "leave revokes the seat's ticket")
	# A ticket of a closed room gives room_not_found
	var host_t2 := str(hj.get("resume_ticket", ""))
	_intent(h2, {"t": "leave"})
	await _wait(func() -> bool: return h2.closed, 2.0)
	var closed := await _resume(HTTP_V, host_t2, room_id)
	_check(int(closed["status"]) == 404 and _err_of(closed) == "room_not_found", "ticket of a closed room -> 404 room_not_found")

	# Expiry: neither seat ever connected and the TTL has passed
	var created := await _create(HTTP_V, "1v1")
	var cj: Dictionary = created.get("json", {})
	var jr := await _join_room(str(cj.get("invite_token", "")), HTTP_V)
	var jj: Dictionary = jr.get("json", {})
	var fresh := await _resume(HTTP_V, str(jj.get("resume_ticket", "")))
	var fj: Dictionary = fresh.get("json", {})
	_check(int(fresh["status"]) == 200, "fresh ticket of an offline seat works")
	await _sleep(TICKET_TTL + 0.3)
	var expired := await _resume(HTTP_V, str(fj.get("resume_ticket", "")))
	_check(int(expired["status"]) == 401 and _err_of(expired) == "ticket_invalid", "ticket older than resume_ticket_ttl (seat offline) -> ticket_invalid")
	var expired_host := await _resume(HTTP_V, str(cj.get("resume_ticket", "")))
	_check(int(expired_host["status"]) == 401, "host ticket expired too")
	_check(log_lines.any(func(l: String) -> bool: return l.contains("\"resume_ticket_expired\"")), "expiry logged (without the ticket)")
	await _api(HTTP_V, "POST", "/api/rooms/%s/leave" % str(cj.get("room_id", "")), null, str(cj.get("session_token", "")))
	# Malformed and unknown tickets
	var garbage := await _resume(HTTP_V, "../../etc")
	_check(int(garbage["status"]) == 401 and _err_of(garbage) == "ticket_invalid", "malformed ticket -> ticket_invalid")
	var unknown := await _resume(HTTP_V, "ab".repeat(32), "0".repeat(32))
	_check(int(unknown["status"]) == 404 and _err_of(unknown) == "room_not_found", "unknown ticket + unknown room_id -> room_not_found")
	var vm := await _api(HTTP_V, "POST", "/api/rooms/resume", {"protocol_version": 2, "resume_ticket": "ab".repeat(32)})
	_check(int(vm["status"]) == 400 and _err_of(vm) == "version_mismatch", "resume version_mismatch")
	var wrong := await _api(HTTP_V, "GET", "/api/rooms/resume")
	_check(int(wrong["status"]) == 405, "GET /api/rooms/resume -> 405")


# --- Waiting room disconnects and error codes

func _test_waiting_room_and_errors() -> void:
	var created := await _create(HTTP_W, "2v2")
	var cj: Dictionary = created.get("json", {})
	var room_id := str(cj.get("room_id", ""))
	var invite := str(cj.get("invite_token", ""))
	var host := await _ws_hello(WS_W, room_id, str(cj.get("session_token", "")))
	var jr := await _join_room(invite, HTTP_W)
	var jj: Dictionary = jr.get("json", {})
	var p1 := await _ws_hello(WS_W, room_id, str(jj.get("session_token", "")))
	_intent(p1, {"t": "ready", "ready": true})
	await _wait(func() -> bool: return bool(host.last_room().get("seats", {}).get("s1", {}).get("ready", false)), 2.0)
	_check(bool(host.last_room()["seats"]["s1"]["ready"]), "waiting room: s1 ready")
	await _drop(p1)
	await _wait(func() -> bool: return not bool(host.last_room().get("seats", {}).get("s1", {}).get("connected", true)), 2.0)
	var rs := host.last_room()
	_check(not bool(rs["seats"]["s1"]["ready"]) and bool(rs["seats"]["s1"]["joined"]), "waiting room disconnect -> ready cancelled, seat kept for now")
	var released := await _wait(func() -> bool: return not bool(host.last_room().get("seats", {}).get("s1", {}).get("joined", true)), SEAT_TIMEOUT_W + 1.5)
	_check(released and str(host.last_room().get("state", "")) == "waiting_for_guest", "offline seat released after seat_connect_timeout")
	var tk := await _resume(HTTP_W, str(jj.get("resume_ticket", "")))
	_check(int(tk["status"]) == 401 and _err_of(tk) == "ticket_invalid", "released seat's ticket revoked")
	var tok := await _api(HTTP_W, "GET", "/api/rooms/" + room_id, null, str(jj.get("session_token", "")))
	_check(int(tok["status"]) == 401, "released seat's session token revoked")
	var again := await _join_room(invite, HTTP_W)
	_check(int(again["status"]) == 200 and str(again["json"].get("seat", "")) == "s1", "freed seat can be taken again with the invite")
	# The host leaves: the invite gives 410 room_closed with reason host_left
	await _api(HTTP_W, "POST", "/api/rooms/%s/leave" % room_id, null, str(cj.get("session_token", "")))
	await _wait(func() -> bool: return host.closed, 2.0)
	var gone := await _join_room(invite, HTTP_W)
	var gj: Dictionary = gone.get("json", {})
	_check(int(gone["status"]) == 410 and str(gj.get("error", "")) == "room_closed" and str(gj.get("reason", "")) == "host_left", "join after host left -> 410 room_closed reason host_left")
	# 1v1 full
	var c2 := await _create(HTTP_W, "1v1")
	var c2j: Dictionary = c2.get("json", {})
	await _join_room(str(c2j.get("invite_token", "")), HTTP_W)
	var full := await _join_room(str(c2j.get("invite_token", "")), HTTP_W)
	_check(int(full["status"]) == 409 and _err_of(full) == "room_full", "1v1 second join -> 409 room_full")
	await _api(HTTP_W, "POST", "/api/rooms/%s/leave" % str(c2j.get("room_id", "")), null, str(c2j.get("session_token", "")))
	var unknown := await _join_room("ee".repeat(32), HTTP_W)
	_check(int(unknown["status"]) == 404 and _err_of(unknown) == "invite_not_found", "unknown / expired invite -> 404 invite_not_found")
	# hello for an unknown room gives room_not_found, which is final, not unauthorized
	var ws := await _ws_open(WS_W)
	ws.send({"t": "hello", "v": PROTO, "room_id": "0f".repeat(16), "session_token": "ab".repeat(32)})
	await _wait(func() -> bool: return ws.closed, 2.0)
	_check(str(ws.take("error").get("code", "")) == "room_not_found" and ws.closed, "hello for an unknown room -> error room_not_found, closed")


# --- Capacity weights

func _test_capacity_weight() -> void:
	var made: Array = []
	var a := await _create(HTTP_W, "2v2")
	var b := await _create(HTTP_W, "1v1")
	var c := await _create(HTTP_W, "1v1")
	made.append_array([a, b, c])
	_check(int(a["status"]) == 201 and int(b["status"]) == 201 and int(c["status"]) == 201, "capacity: 2v2 (weight 2) + 2 × 1v1 fit in max_rooms 4")
	var d := await _create(HTTP_W, "1v1")
	_check(int(d["status"]) == 503 and _err_of(d) == "server_full", "capacity: 5th load unit -> 503 server_full")
	await _api(HTTP_W, "POST", "/api/rooms/%s/leave" % str(c["json"].get("room_id", "")), null, str(c["json"].get("session_token", "")))
	var e := await _create(HTTP_W, "2v2")
	_check(int(e["status"]) == 503, "capacity: 2v2 needs two free units")
	for x in made:
		var j: Dictionary = x.get("json", {})
		await _api(HTTP_W, "POST", "/api/rooms/%s/leave" % str(j.get("room_id", "")), null, str(j.get("session_token", "")))
	var h := await _health(HTTP_W)
	_check(int(h.get("rooms", -1)) == 0, "capacity rooms closed")


# --- Drain endpoint

func _make_keys() -> bool:
	var dir := ProjectSettings.globalize_path(KEY_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	key_path = dir.path_join("ci_key")
	wrong_key_path = dir.path_join("wrong_key")
	signers_path = dir.path_join("allowed_signers")
	_remove_keys()
	DirAccess.make_dir_recursive_absolute(dir)
	for k in [key_path, wrong_key_path]:
		if DrainAuth.run_argv("ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-C", "creature-arena-ci-test", "-f", k], 10000) != 0:
			return false
	var pub := FileAccess.get_file_as_string(key_path + ".pub").strip_edges()
	if not pub.begins_with("ssh-ed25519 "):
		return false
	var f := FileAccess.open(signers_path, FileAccess.WRITE)
	f.store_string("creature-arena-ci namespaces=\"creature-arena-drain\" %s\n" % pub)
	f.close()
	return true


func _remove_keys() -> void:
	for p in [key_path, key_path + ".pub", wrong_key_path, wrong_key_path + ".pub", signers_path]:
		if not str(p).is_empty() and FileAccess.file_exists(str(p)):
			DirAccess.remove_absolute(str(p))


# Signs with ssh-keygen -Y sign in the namespace of drain_server.sh, feeding the message through
# stdin.
func _sign(message: String, key: String) -> String:
	var msg := ProjectSettings.globalize_path(KEY_DIR).path_join("sign_msg")
	var f := FileAccess.open(msg, FileAccess.WRITE)
	f.store_string(message)
	f.close()
	var code := DrainAuth.run_argv("/bin/sh", ["-c", "ssh-keygen -q -Y sign -n creature-arena-drain -f \"$0\" < \"$1\" > \"$1.sig\" 2>/dev/null", key, msg], 10000)
	var sig := FileAccess.get_file_as_string(msg + ".sig") if code == 0 else ""
	for p in [msg, msg + ".sig"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	return sig


static func _nonce() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func _now_unix() -> int:
	return int(Time.get_unix_time_from_system())


# Builds and sends a drain request. signed_action is the action in the signature; tampering tests
# make it differ.
func _drain_req(port: int, action: String, ip: String, opts: Dictionary = {}) -> Dictionary:
	var ts: int = int(opts.get("ts", _now_unix()))
	var nonce := str(opts.get("nonce", _nonce()))
	var signed_action := str(opts.get("signed_action", action))
	var key := str(opts.get("key", key_path))
	var sig := _sign("creature-arena-drain\n%s\n%d\n%s\n" % [signed_action, ts, nonce], key)
	var body := {"action": action, "ts": ts, "nonce": nonce, "signature": sig}
	if opts.has("body"):
		body = opts["body"]
	var text := JSON.stringify(body)
	var res := await _http(port, "POST", "/api/admin/drain", {"Content-Type": "application/json", "X-Forwarded-For": ip}, text)
	res["sent_body"] = text
	return res


func _test_drain_endpoint(w) -> void:
	_check(not _sign("x", key_path).is_empty(), "test can sign with ssh-keygen -Y sign")
	var h0 := await _health(HTTP_W)
	_check(h0.has("draining") and not bool(h0["draining"]) and int(h0.get("active_matches", -1)) == 0, "healthz has draining=false and active_matches=0")
	var get_res := await _http(HTTP_W, "GET", "/api/admin/drain")
	_check(int(get_res["status"]) == 405, "GET /api/admin/drain -> 405")
	var wrong := await _drain_req(HTTP_W, "drain", "10.20.0.1", {"key": wrong_key_path})
	_check(int(wrong["status"]) == 401 and _err_of(wrong) == "unauthorized", "signature by a key not in deploy_signers -> 401")
	var tampered := await _drain_req(HTTP_W, "undrain", "10.20.0.2", {"signed_action": "drain"})
	_check(int(tampered["status"]) == 401, "signature over a different action -> 401")
	var stale := await _drain_req(HTTP_W, "drain", "10.20.0.3", {"ts": _now_unix() - 400})
	_check(int(stale["status"]) == 401, "ts older than 300 s -> 401")
	var future := await _drain_req(HTTP_W, "drain", "10.20.0.4", {"ts": _now_unix() + 400})
	_check(int(future["status"]) == 401, "ts 400 s in the future -> 401")
	var bad := await _drain_req(HTTP_W, "drain", "10.20.0.5", {"body": {"action": "drain", "ts": _now_unix(), "nonce": "XYZ", "signature": "nope"}})
	_check(int(bad["status"]) == 400, "malformed drain body -> 400")
	var saved: String = w.router.drain_auth.signers_path
	w.router.drain_auth.signers_path = saved + ".missing"
	var missing := await _drain_req(HTTP_W, "drain", "10.20.0.6")
	w.router.drain_auth.signers_path = saved
	_check(int(missing["status"]) == 401 and _err_of(missing) == "unauthorized", "deploy_signers file missing -> 401 (same generic error)")
	_check(not w.manager.draining, "rejected requests never drain")
	_check(not str(wrong.get("body", "")).contains("signers") and not str(missing.get("body", "")).contains("signers"), "401 body does not reveal the reason")

	# Before draining: a waiting 2v2 room and a 1v1 in battle
	var created := await _create(HTTP_W, "2v2")
	var cj: Dictionary = created.get("json", {})
	var waiting := await _ws_hello(WS_W, str(cj.get("room_id", "")), str(cj.get("session_token", "")))
	stub_time_limit = 2.0
	var p := await _setup_1v1(HTTP_W, WS_W, true)
	stub_time_limit = 600.0
	var ph: WsClient = p["host"]
	var pg: WsClient = p["guest"]
	var sim = sims[sims.size() - 1]
	var ok := await _drain_req(HTTP_W, "drain", "10.20.0.7")
	var oj: Dictionary = ok.get("json", {})
	_check(int(ok["status"]) == 200 and bool(oj.get("draining", false)) and int(oj.get("active_matches", -1)) == 1, "valid signed drain -> 200 draining, 1 active match")
	var replay := await _http(HTTP_W, "POST", "/api/admin/drain", {"Content-Type": "application/json", "X-Forwarded-For": "10.20.0.8"}, str(ok["sent_body"]))
	_check(int(replay["status"]) == 401, "replayed nonce -> 401")
	var closed := await _wait(func() -> bool: return waiting.closed, 2.0)
	var err := waiting.take("error")
	_check(closed and str(err.get("code", "")) == "room_closed" and str(err.get("reason", "")) == "server_update", "drain closes rooms that have not started (room_closed, reason server_update)")
	_check(str(waiting.last_room().get("close_reason", "")) == "server_update", "closed RoomState carries close_reason server_update")
	var drained_ticket := await _resume(HTTP_W, str(cj.get("resume_ticket", "")), str(cj.get("room_id", "")))
	var drained_reason := str(drained_ticket["json"].get("reason", ""))
	_check(int(drained_ticket["status"]) == 404 and _err_of(drained_ticket) == "room_not_found" and drained_reason in ["", "server_update"], "resume into a room closed by drain -> room_not_found (%s %s)" % [drained_ticket.get("status", 0), drained_ticket.get("json", {})])
	var h1 := await _health(HTTP_W)
	_check(bool(h1.get("draining", false)) and int(h1.get("active_matches", -1)) == 1 and int(h1.get("rooms", -1)) == 1, "healthz while draining: draining true, active_matches 1 (%s)" % [h1])
	var nc := await _create(HTTP_W, "1v1")
	_check(int(nc["status"]) == 503 and _err_of(nc) == "server_draining", "create while draining -> 503 server_draining")
	var nj := await _join_room(str(cj.get("invite_token", "")), HTTP_W)
	_check(int(nj["status"]) == 503 and _err_of(nj) == "server_draining", "join while draining -> 503 server_draining")
	await _wait(func() -> bool: return bool(ph.last_room().get("draining", false)), 2.0)
	_check(bool(ph.last_room().get("draining", false)) and str(ph.last_room().get("state", "")) == "playing", "playing room continues and sees draining")
	var t0: int = sim.tick
	await _sleep(0.2)
	_check(sim.tick > t0, "battle keeps running while draining")
	# Resuming works during the battle
	var rs := await _resume(HTTP_W, str(p["guest_ticket"]))
	var rsj: Dictionary = rs.get("json", {})
	_check(int(rs["status"]) == 200, "resume into a playing room is allowed while draining")
	var pg2 := await _ws_hello(WS_W, str(p["room_id"]), str(rsj.get("session_token", "")))
	await _wait(func() -> bool: return pg.closed, 2.0)
	var fin := await _wait(func() -> bool: return str(ph.last_room().get("state", "")) == "finished", 4.0)
	_check(fin and str(ph.last_room().get("result", {}).get("reason", "")) == "time_limit", "playing match runs to its natural end")
	var rem := _intent(ph, {"t": "rematch"})
	await _wait(func() -> bool: return ph.has_ack(rem), 2.0)
	_check(str(ph.take_ack(rem).get("reason", "")) == "server_draining", "rematch while draining -> ack server_draining")
	var h2 := await _health(HTTP_W)
	_check(int(h2.get("active_matches", -1)) == 0, "finished match no longer active")
	var shut := await _wait(func() -> bool: return ph.closed and pg2.closed, DRAIN_LINGER + 2.0)
	_check(shut and str(ph.last_room().get("close_reason", "")) == "server_update", "finished room closes after showing the result")
	# undrain
	var un := await _drain_req(HTTP_W, "undrain", "10.20.0.9")
	_check(int(un["status"]) == 200 and not bool(un["json"].get("draining", true)), "signed undrain -> 200 draining false")
	var c3 := await _create(HTTP_W, "1v1")
	_check(int(c3["status"]) == 201, "create works again after undrain")
	await _api(HTTP_W, "POST", "/api/rooms/%s/leave" % str(c3["json"].get("room_id", "")), null, str(c3["json"].get("session_token", "")))
	# Limit: 10 requests per minute and IP
	var statuses: Array = []
	for i in 11:
		var x := await _http(HTTP_W, "POST", "/api/admin/drain", {"Content-Type": "application/json", "X-Forwarded-For": "10.20.9.9"}, "{\"action\":\"drain\"}")
		statuses.append(int(x["status"]))
	_check(statuses.slice(0, 10).all(func(s): return s == 400) and int(statuses[10]) == 429, "drain endpoint rate limited per IP: %s" % [statuses])
	_check(not w.manager.draining, "server not draining at the end")
	# A flood of well-formed requests with invalid signatures from many IPs must not block a valid
	# one; checks run asynchronously
	var bogus: Array = []
	for i in 24:
		var ts := _now_unix()
		var nonce := _nonce()
		var sig := _sign("creature-arena-drain\ndrain\n%d\n%s\n" % [ts, nonce], wrong_key_path)
		bogus.append({"ip": "10.30.%d.%d" % [i / 200, i % 200 + 1], "text": JSON.stringify({"action": "drain", "ts": ts, "nonce": nonce, "signature": sig})})
	# Slow each check by 0.3 s with a wrapper around ssh-keygen, so that the queue really fills
	var slow := ProjectSettings.globalize_path(KEY_DIR).path_join("slow_keygen.sh")
	var sf := FileAccess.open(slow, FileAccess.WRITE)
	sf.store_string("#!/bin/sh\nsleep 0.3\nexec ssh-keygen \"$@\"\n")
	sf.close()
	DrainAuth.run_argv("chmod", ["755", slow], 2000)
	var saved_keygen: String = w.router.drain_auth.keygen
	w.router.drain_auth.keygen = slow
	var max_poll_ms := 0.0
	# Durations of the polls that started a verification and returned while it was still active.
	var start_poll_ms: Array[float] = []
	# Durations of all polls during which a verification was active.
	var busy_poll_ms: Array[float] = []
	var socks: Array = []
	for i in bogus.size():
		var b: Dictionary = bogus[i]
		var sock := _raw_post(HTTP_W, "/api/admin/drain", str(b["text"]), str(b["ip"]))
		socks.append(sock)
		# Few connections may wait to be accepted, and the system refuses the rest. That is not what is tested here.
		var tcp: StreamPeerTCP = sock["tcp"]
		var t_open := Time.get_ticks_msec()
		while tcp.get_status() == StreamPeerTCP.STATUS_CONNECTING and Time.get_ticks_msec() - t_open < 500:
			_pump()
			tcp.poll()
		if i % 6 == 5:
			_pump()
			_raw_progress(socks)
			await process_frame
	var flood_statuses: Array = []
	var legit_status := 0
	var legit_tries := 0
	var t_flood := Time.get_ticks_msec()
	var legit_sock: Dictionary = {}
	var next_try := t_flood + 100
	while Time.get_ticks_msec() - t_flood < 12000:
		var running: Array = w.router.drain_auth._active.duplicate()
		var p0 := Time.get_ticks_usec()
		_pump()
		var poll_ms := float(Time.get_ticks_usec() - p0) / 1000.0
		max_poll_ms = maxf(max_poll_ms, poll_ms)
		if not running.is_empty() or not w.router.drain_auth._active.is_empty():
			busy_poll_ms.append(poll_ms)
		if w.router.drain_auth._active.any(func(job): return not running.has(job)):
			start_poll_ms.append(poll_ms)
		_raw_progress(socks)
		# The valid client retries with back-off (5, 10, 20 s in drain_server.sh, 0.4 s here)
		if legit_sock.is_empty() and legit_status != 200 and Time.get_ticks_msec() >= next_try:
			legit_tries += 1
			next_try = Time.get_ticks_msec() + 400
			var ts2 := _now_unix()
			var n2 := _nonce()
			var sig2 := _sign("creature-arena-drain\nundrain\n%d\n%s\n" % [ts2, n2], key_path)
			legit_sock = _raw_post(HTTP_W, "/api/admin/drain", JSON.stringify({"action": "undrain", "ts": ts2, "nonce": n2, "signature": sig2}), "10.31.0.1")
		if not legit_sock.is_empty():
			_raw_progress([legit_sock])
			if bool(legit_sock["done"]):
				legit_status = int(legit_sock["status"])
				legit_sock = {}
				if legit_status == 200:
					pass
		if legit_status == 200 and socks.all(func(x): return bool(x["done"])):
			break
		await process_frame
	for x in socks:
		flood_statuses.append(int(x["status"]))
	var n401 := flood_statuses.filter(func(v): return v == 401).size()
	var n429 := flood_statuses.filter(func(v): return v == 429).size()
	var start_cost_ms: float = start_poll_ms.min() if not start_poll_ms.is_empty() else INF
	print("metric drain_flood: 401=%d 429=%d legit_tries=%d max_poll_ms=%.1f start_poll_ms=%.1f (%d polls)" % [n401, n429, legit_tries, max_poll_ms, start_cost_ms, start_poll_ms.size()])
	_check(n401 + n429 == 24 and n401 >= 1 and n429 >= 1, "flood: invalid signatures rejected (401) and queue overflow gets 429 for new arrivals (%d / %d)" % [n401, n429])
	_check(legit_status == 200 and legit_tries <= 10, "legit signed request succeeds during the flood (tries %d)" % legit_tries)
	# The slowest poll also contains the pauses in which the OS ran other processes, so it depends on the load of the machine
	# and is only printed. Waiting for ssh-keygen shows up elsewhere: when a job starts, in the fastest starting poll; while a
	# job runs, in the median, and in the number of polls that return with their job still active.
	_check(start_poll_ms.size() >= 5, "polls return while the verification they started is active (%d)" % start_poll_ms.size())
	_check(start_cost_ms < 30.0, "verification is async: starting one keeps the server poll short (%.1f ms)" % start_cost_ms)
	busy_poll_ms.sort()
	var median_ms: float = busy_poll_ms[busy_poll_ms.size() / 2] if not busy_poll_ms.is_empty() else INF
	_check(median_ms < 30.0, "server polls stay short while verifications run (median %.1f ms of %d)" % [median_ms, busy_poll_ms.size()])
	_check(w.router.drain_auth.pending_count() == 0, "verification queue drained")
	w.router.drain_auth.keygen = saved_keygen
	DirAccess.remove_absolute(slow)
	for x in socks:
		(x["tcp"] as StreamPeerTCP).disconnect_from_host()
	socks.clear()

	# A drain that is not undone within drain_max_seconds ends by itself
	w.manager.config["drain_max_seconds"] = 0.5
	var dm := await _drain_req(HTTP_W, "drain", "10.20.0.10")
	_check(int(dm["status"]) == 200 and w.manager.draining, "drain accepted (dead-man test)")
	var lifted := await _wait(func() -> bool: return not w.manager.draining, 3.0)
	_check(lifted and log_lines.any(func(l: String) -> bool: return l.contains("\"drain_expired\"")), "drain lifts itself after drain_max_seconds")
	w.manager.config["drain_max_seconds"] = 2700.0


# --- drain_server.sh

# Runs tools/ci/drain_server.sh as a child process while polling the server. Returns {code, output}.
func _run_drain_script(action: String, key_file: String, signers: String, timeout_s: int, limit: float, on_tick: Callable = Callable(), base_url: String = "", attempts: int = 6) -> Dictionary:
	var dir := ProjectSettings.globalize_path(KEY_DIR)
	var log_file := dir.path_join("drain_%d.log" % Time.get_ticks_usec())
	var script := ProjectSettings.globalize_path("res://tools/ci/drain_server.sh")
	var cmd := "export DRAIN_SSH_KEY=\"$(cat \"$1\")\" DRAIN_BASE_URL=\"$2\" DEPLOY_SIGNERS=\"$3\" DRAIN_TIMEOUT=\"$4\" DRAIN_POLL_INTERVAL=1 DRAIN_SEND_ATTEMPTS=\"$8\"; exec bash \"$5\" \"$6\" > \"$7\" 2>&1"
	var pid := OS.create_process("/bin/sh", ["-c", cmd, "sh", key_file, base_url if not base_url.is_empty() else "http://127.0.0.1:%d" % HTTP_S, signers, str(timeout_s), script, action, log_file, str(attempts)])
	if pid <= 0:
		return {"code": -1, "output": "spawn failed"}
	var t0 := Time.get_ticks_msec()
	while OS.is_process_running(pid):
		_pump()
		if on_tick.is_valid():
			on_tick.call()
		if Time.get_ticks_msec() - t0 > int(limit * 1000.0):
			OS.kill(pid)
			break
		await process_frame
	await _sleep(0.05)
	var code := OS.get_process_exit_code(pid)
	var output := FileAccess.get_file_as_string(log_file) if FileAccess.file_exists(log_file) else ""
	if FileAccess.file_exists(log_file):
		DirAccess.remove_absolute(log_file)
	return {"code": code, "output": output}


func _test_drain_script(s) -> void:
	# 1) One battle: sign, drain, wait for its natural end, exit 0
	stub_time_limit = 3.0
	var p := await _setup_1v1(HTTP_S, WS_S, true)
	stub_time_limit = 600.0
	var ph: WsClient = p["host"]
	var seen := {"draining_while_playing": false}
	var r := await _run_drain_script("drain", key_path, signers_path, 30, 25.0, func() -> void:
		if s.manager.draining and s.manager.active_matches() == 1:
			seen["draining_while_playing"] = true)
	print("drain_server.sh output:\n", r["output"])
	_check(int(r["code"]) == 0 and str(r["output"]).contains("safe to deploy"), "drain_server.sh: sign -> drain -> wait idle -> exit 0 (code %d)" % int(r["code"]))
	_check(bool(seen["draining_while_playing"]), "drain_server.sh drained while the match was still playing")
	_check(s.manager.draining and s.manager.active_matches() == 0 and str(ph.last_room().get("state", "")) in ["finished", "closed"], "script returned only after the match finished")
	var r2 := await _run_drain_script("undrain", key_path, signers_path, 30, 10.0)
	_check(int(r2["code"]) == 0 and not s.manager.draining, "drain_server.sh undrain -> server accepts rooms again")
	await _wait(func() -> bool: return ph.closed or str(ph.last_room().get("state", "")) == "finished", 1.0)
	if ph.is_open():
		_intent(ph, {"t": "leave"})
		_intent(p["guest"], {"t": "leave"})
	# 2) Timeout: the battle goes on, so undrain and exit with a failure
	var q := await _setup_1v1(HTTP_S, WS_S, true)
	var qh: WsClient = q["host"]
	var r3 := await _run_drain_script("drain", key_path, signers_path, 2, 20.0)
	_check(int(r3["code"]) != 0 and str(r3["output"]).contains("did not finish"), "drain_server.sh timeout -> exit non-zero (code %d)" % int(r3["code"]))
	_check(not s.manager.draining and str(qh.last_room().get("state", "")) == "playing", "timeout undrains and leaves the match running")
	# 3) deploy_signers missing or without the key: fail at once without contacting the server
	var r4 := await _run_drain_script("drain", key_path, signers_path + ".missing", 30, 10.0)
	_check(int(r4["code"]) != 0 and str(r4["output"]).contains("deploy_signers") and str(r4["output"]).contains("missing"), "missing deploy_signers -> immediate failure with explanation")
	var r5 := await _run_drain_script("drain", wrong_key_path, signers_path, 30, 10.0)
	_check(int(r5["code"]) != 0 and str(r5["output"]).contains("not listed"), "CI key not in deploy_signers -> immediate failure")
	_check(not s.manager.draining, "failed pre-checks never drained the server")
	# 4) A 401 fails at once with an explanation, without retries
	var saved: String = s.router.drain_auth.signers_path
	s.router.drain_auth.signers_path = saved + ".gone"
	var t401 := Time.get_ticks_msec()
	var r6 := await _run_drain_script("drain", key_path, signers_path, 30, 15.0)
	var ms401 := Time.get_ticks_msec() - t401
	s.router.drain_auth.signers_path = saved
	var out6 := str(r6["output"])
	_check(int(r6["code"]) != 0 and out6.contains("HTTP 401") and out6.count("HTTP 401") == 1 and not out6.contains("will retry") and ms401 < 4000, "server 401 -> no retry, explicit error (%d ms)" % ms401)
	_check(not s.manager.draining, "401 never drained")
	# 5) A 429 is retried with back-off; the quota is used up here, so it gives up after 2 attempts
	var saved_limit: int = s.router.drain_auth.per_ip_limit
	s.router.drain_auth._hist["127.0.0.1"] = [Time.get_ticks_usec() / 1000000.0]
	s.router.drain_auth.per_ip_limit = 1
	var r7 := await _run_drain_script("drain", key_path, signers_path, 30, 20.0, Callable(), "", 2)
	s.router.drain_auth.per_ip_limit = saved_limit
	s.router.drain_auth._hist.clear()
	var out7 := str(r7["output"])
	_check(int(r7["code"]) != 0 and out7.count("HTTP 429") == 2 and out7.contains("will retry") and out7.contains("failed after 2 attempts"), "server 429 -> bounded backoff retry, then fail")
	# 6) An old server without the draining field: wait for rooms == 0, fail on timeout
	var legacy_dir := ProjectSettings.globalize_path(KEY_DIR).path_join("legacy")
	DirAccess.make_dir_recursive_absolute(legacy_dir)
	var hf := FileAccess.open(legacy_dir.path_join("healthz"), FileAccess.WRITE)
	hf.store_string("{\"ok\":true,\"rooms\":1,\"protocol_version\":2}")
	hf.close()
	var py := OS.create_process("python3", ["-I", "-m", "http.server", str(HTTP_LEGACY), "--bind", "127.0.0.1", "--directory", legacy_dir])
	await _sleep(0.8)
	var legacy_url := "http://127.0.0.1:%d" % HTTP_LEGACY
	var r8 := await _run_drain_script("drain", key_path, signers_path, 2, 15.0, Callable(), legacy_url)
	_check(int(r8["code"]) != 0 and str(r8["output"]).contains("still had open rooms"), "legacy server with rooms -> wait, then stop at timeout")
	hf = FileAccess.open(legacy_dir.path_join("healthz"), FileAccess.WRITE)
	hf.store_string("{\"ok\":true,\"rooms\":0,\"protocol_version\":2}")
	hf.close()
	var r9 := await _run_drain_script("drain", key_path, signers_path, 10, 15.0, Callable(), legacy_url)
	_check(int(r9["code"]) == 0 and str(r9["output"]).contains("legacy server is idle"), "legacy server with no rooms -> deploy allowed")
	OS.kill(py)
	for f in ["healthz"]:
		DirAccess.remove_absolute(legacy_dir.path_join(f))
	DirAccess.remove_absolute(legacy_dir)
	_intent(qh, {"t": "leave"})
	_intent(q["guest"], {"t": "leave"})
	await _wait(func() -> bool: return qh.closed, 2.0)


# --- Server restart

func _test_restart(v) -> void:
	var r := await _setup_1v1(HTTP_V, WS_V, false)
	var room_id := str(r["room_id"])
	v.stop()
	servers.erase(v)
	clients.erase(r["host"])
	clients.erase(r["guest"])
	await _sleep(0.1)
	var v2 = _start_server(HTTP_V, WS_V, {"max_rooms_per_ip_per_minute": 1000, "web_root": "user://does_not_exist_dir"})
	_check(v2 != null, "server restarted on the same ports")
	if v2 == null:
		return
	var ws := await _ws_open(WS_V)
	ws.send({"t": "hello", "v": PROTO, "room_id": room_id, "session_token": str(r["guest_token"])})
	await _wait(func() -> bool: return ws.closed, 2.0)
	_check(str(ws.take("error").get("code", "")) == "room_not_found" and ws.closed, "after restart: hello -> room_not_found (terminal)")
	var t := await _resume(HTTP_V, str(r["guest_ticket"]))
	_check(int(t["status"]) == 401 and _err_of(t) == "ticket_invalid", "after restart: /resume without room_id -> ticket_invalid")
	var t2 := await _resume(HTTP_V, str(r["guest_ticket"]), room_id)
	_check(int(t2["status"]) == 404 and _err_of(t2) == "room_not_found", "after restart: /resume with room_id -> room_not_found")
	var h := await _health(HTTP_V)
	_check(not bool(h.get("draining", true)), "new process starts non-draining")


# --- Logs

func _test_logs_v3() -> void:
	var tickets := 0
	for t in issued_tokens:
		if _is_hex(t, 64):
			tickets += 1
	_check(tickets > 20, "tokens / tickets were issued (%d)" % tickets)
	var leaks := 0
	var sig_leak := false
	for line in log_lines:
		for tok in issued_tokens:
			if line.contains(tok):
				leaks += 1
		if line.contains("SSH SIGNATURE") or line.contains("\"resume_ticket\"") or line.contains("\"nonce\""):
			sig_leak = true
	_check(leaks == 0, "no session token / invite / resume ticket in %d log lines (%d leaks)" % [log_lines.size(), leaks])
	_check(not sig_leak, "no signature, nonce or ticket field in logs")
	var drain_logged := log_lines.any(func(l: String) -> bool: return l.contains("\"admin_drain_rejected\"") and l.contains("\"stale_ts\""))
	_check(drain_logged, "drain rejection reason logged server-side only")


# Non-blocking raw HTTP POST for the flood test. Returns {tcp, sent, buf, done, status}.
func _raw_post(port: int, path: String, body: String, ip: String) -> Dictionary:
	var tcp := StreamPeerTCP.new()
	tcp.connect_to_host("127.0.0.1", port)
	var bytes := body.to_utf8_buffer()
	var req := "POST %s HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nX-Forwarded-For: %s\r\nContent-Length: %d\r\n\r\n" % [path, ip, bytes.size()]
	var raw := req.to_utf8_buffer()
	raw.append_array(bytes)
	return {"tcp": tcp, "raw": raw, "sent": false, "buf": PackedByteArray(), "done": false, "status": 0}


func _raw_progress(list: Array) -> void:
	for x in list:
		var d: Dictionary = x
		if bool(d["done"]):
			continue
		var tcp: StreamPeerTCP = d["tcp"]
		tcp.poll()
		var st := tcp.get_status()
		if st == StreamPeerTCP.STATUS_CONNECTED:
			if not bool(d["sent"]):
				tcp.put_data(d["raw"])
				d["sent"] = true
			var n := tcp.get_available_bytes()
			if n > 0:
				var buf: PackedByteArray = d["buf"]
				buf.append_array(tcp.get_partial_data(n)[1])
				d["buf"] = buf
		elif bool(d["sent"]) or st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE:
			var res := _parse_response(d["buf"])
			d["status"] = int(res.get("status", 0))
			d["done"] = true
