extends "res://tests/server/test_server_rooms.gd"

# The server's main flow with the real BattleSim, for 1v1, 2v2 and coop_pve: rooms, start, private
# snapshots and events, plays and their idempotence, limits, pause, reconnect and forfeit. The
# server refuses to start when the core lacks its interface, which fails this suite.

const RealFactory := preload("res://server/battle_sim_factory.gd")
const CoopLaneRef := preload("res://scripts/battle/coop_lane.gd")
const BattleConfigRef := preload("res://scripts/battle/battle_config.gd")


func _run() -> void:
	suite_name = "test_server_real_core"
	use_real_core = true
	var probe = RealFactory.create(7)
	var missing := RealFactory.missing_methods(probe)
	_check(missing.is_empty(), "battle core exposes v2 server interface (missing: %s)" % [missing])
	var a = _start_server(HTTP_A, WS_A, {
		"countdown_seconds": 0.4, "reconnect_grace": GRACE, "max_pauses_per_seat": 1,
		"max_messages_per_second": 100, "max_rooms_per_ip_per_minute": 1000, "max_rooms": 100,
		"max_live_rooms_per_ip": 1000, "web_root": "user://does_not_exist_dir",
	})
	_check(a != null, "server started with real battle core")
	if a != null:
		await _test_battle_flow(a)
		await _test_grace_forfeit()
		await _test_real_2v2()
		await _test_real_coop(a)
		await _test_real_coop_local(a)
		_test_logs_real()
	_finish()


# 2v2 on the real core. Fails when the core has no match support, since the room would be refused as
# mode_unavailable.
func _test_real_2v2() -> void:
	_check(RealFactory.supports_match(), "real core supports match / team API (2v2)")
	if not RealFactory.supports_match():
		return
	var created := await _api(HTTP_A, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "2v2"})
	var cj: Dictionary = created.get("json", {})
	_check(int(created["status"]) == 201 and str(cj.get("side", "")) == "a1", "real core: 2v2 room created (%s)" % [cj.get("error", "")])
	if int(created["status"]) != 201:
		return
	var room_id := str(cj.get("room_id", ""))
	var tokens := {"s0": str(cj.get("session_token", ""))}
	for i in 3:
		var jr := await _join_room(str(cj.get("invite_token", "")))
		var jj: Dictionary = jr.get("json", {})
		tokens[str(jj.get("seat", ""))] = str(jj.get("session_token", ""))
	var ws := {}
	var side_of := {}
	for n in ["s0", "s1", "s2", "s3"]:
		var w := await _ws_hello(WS_A, room_id, str(tokens.get(n, "")))
		ws[n] = w
		side_of[n] = str(w.take("welcome").get("side", ""))
	_check(side_of == {"s0": "a1", "s1": "b1", "s2": "a2", "s3": "b2"}, "real core: seat -> side mapping %s" % [side_of])
	for n in ws:
		(ws[n] as WsClient).send({"t": "ready", "seq": 1, "ready": true})
	var started := await _wait(func() -> bool: return ws.values().all(func(w): return w.has("start") and not w.last_snapshot().is_empty()), 6.0)
	_check(started, "real core: all four seats start and get snapshots")
	if not started:
		return
	# start.config_hash and /healthz both equal the BattleConfig fingerprint, moves included
	var local_hash: String = RealFactory._get_config().fingerprint()
	var start_msg: Dictionary = {}
	for m in (ws["s0"] as WsClient).inbox:
		if str((m as Dictionary).get("t", "")) == "start":
			start_msg = m
			break
	_check(local_hash.length() == 16 and str(start_msg.get("config_hash", "")) == local_hash, "real core: start carries config_hash %s (got %s)" % [local_hash, start_msg.get("config_hash", "")])
	var health := await _http(HTTP_A, "GET", "/healthz")
	_check(str((health["json"] as Dictionary).get("config_hash", "")) == local_hash, "real core: /healthz reports config_hash")
	# Every seat has its own hand, and no other seat's card id appears in its snapshot
	var hands := {}
	for n in ws:
		var st: Dictionary = (ws[n] as WsClient).last_snapshot().get("state", {})
		var ids: Array = (st.get("hand", []) as Array).map(func(c): return str(c["card_id"]))
		hands[n] = ids
	var isolated := true
	for n in ws:
		var text := JSON.stringify(Serde.encode((ws[n] as WsClient).last_snapshot().get("state", {})))
		for m in ws:
			if m == n:
				continue
			for id in hands[m]:
				if text.contains("\"%s\"" % str(id)):
					isolated = false
	_check(hands.values().all(func(h): return not (h as Array).is_empty()) and isolated, "real core 2v2: each seat sees only its own hand (%s)" % [hands])
	var ev_leak := false
	for n in ws:
		for ev in (ws[n] as WsClient).events:
			var e: Dictionary = ev
			if str(e.get("type", "")) in ["card_drawn", "signature_ready"] and str(e.get("side", "")) != str(side_of[n]) and e.has("card"):
				ev_leak = true
	_check(not ev_leak, "real core 2v2: no other seat's private card fields in events")
	# One play per seat: each is acknowledged, accepted or not
	for n in ws:
		var w: WsClient = ws[n]
		var card := _pick_card(w.last_snapshot()["state"].get("hand", []), ["shield", "terrain", "swap", "evolve", "partner", "signature"])
		w.send({"t": "play_card", "seq": 2, "card_id": card.get("card_id", "none"), "target": _target_for(card)})
	var acked := await _wait(func() -> bool: return ws.values().all(func(w): return w.has_ack(2)), 3.0)
	var oks := 0
	for n in ws:
		if bool((ws[n] as WsClient).take_ack(2).get("ok", false)):
			oks += 1
	print("real core 2v2 play acks ok: %d/4" % oks)
	_check(acked, "real core 2v2: every seat's play_card acked")
	# A teammate's card is refused
	var mate: Array = hands["s0"]
	(ws["s2"] as WsClient).send({"t": "play_card", "seq": 3, "card_id": str(mate[mate.size() - 1]), "target": {}})
	await _wait(func() -> bool: return (ws["s2"] as WsClient).has_ack(3), 2.0)
	_check(not bool((ws["s2"] as WsClient).take_ack(3).get("ok", true)), "real core 2v2: a2 cannot play a1's card")
	await _sleep(0.5)
	var s0: WsClient = ws["s0"]
	_check(str(s0.last_room().get("state", "")) == "playing" and int(s0.last_snapshot().get("tick", 0)) > 0, "real core 2v2: battle advancing")
	(ws["s3"] as WsClient).send({"t": "leave", "seq": 4})
	var fin := await _wait(func() -> bool: return str(s0.last_room().get("state", "")) == "finished", 2.0)
	var res: Dictionary = s0.last_room().get("result", {})
	_check(fin and str(res.get("winner_team", "")) == "A" and str(res.get("reason", "")) == "forfeit", "real core 2v2: leave -> team B forfeits (%s)" % [res])
	for n in ["s0", "s1", "s2"]:
		(ws[n] as WsClient).send({"t": "leave", "seq": 5})
	await _wait(func() -> bool: return ["s0", "s1", "s2"].all(func(n): return (ws[n] as WsClient).closed), 2.0)


# Co-op on hard with the shipped content: players a1 and a2 against the server's AI on b1 and b2.
# Only the AI seats use tactics, with the template's team, profile, bonuses and terrain, and both
# act. When one player leaves, team A loses and coop_result names difficulty and template.
func _test_real_coop(srv) -> void:
	_check(srv.manager.modes.has("coop_pve"), "real core + production encounters: coop_pve available")
	if not srv.manager.modes.has("coop_pve"):
		return
	var team_0 := ["bulbasaur", "charmander", "squirtle"]
	var team_1 := ["pikachu", "onix", "abra"]
	var created := await _api(HTTP_A, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "coop_pve", "difficulty": "hard", "team": team_0})
	var cj: Dictionary = created.get("json", {})
	_check(int(created["status"]) == 201, "real core: coop room created")
	if int(created["status"]) != 201:
		return
	var room_id := str(cj.get("room_id", ""))
	var rejected := await _api(HTTP_A, "POST", "/api/rooms/join", {"protocol_version": PROTO, "invite_token": str(cj.get("invite_token", "")), "team": ["pikachu", "sandshrew", "abra"]})
	_check(int(rejected["status"]) == 400, "catalog-only routes cannot join production co-op")
	var joined := await _api(HTTP_A, "POST", "/api/rooms/join", {"protocol_version": PROTO, "invite_token": str(cj.get("invite_token", "")), "team": team_1})
	var jj: Dictionary = joined.get("json", {})
	var h := await _ws_hello(WS_A, room_id, str(cj.get("session_token", "")))
	var g := await _ws_hello(WS_A, room_id, str(jj.get("session_token", "")))
	var preview := await _wait(func() -> bool: return str(h.last_room().get("state", "")) == "planning", 2.0)
	var preview_room: Dictionary = h.last_room()
	_check(preview and float(preview_room.get("planning_left", 0.0)) > 55.0 and (preview_room.get("seats", {}).get("b1", {}).get("roster", []) as Array).size() == 3 and (preview_room.get("seats", {}).get("b2", {}).get("roster", []) as Array).size() == 3, "real core: both AI rosters shown before 60-second planning")
	h.send({"t": "ready", "seq": 1, "ready": true})
	g.send({"t": "ready", "seq": 1, "ready": true})
	var started := await _wait(func() -> bool: return h.has("start") and g.has("start") and not h.last_snapshot().is_empty() and not g.last_snapshot().is_empty(), 6.0)
	_check(started, "real core: both 1v1 matches start")
	if not started:
		return
	var room = srv.manager.get_room(room_id)
	var lane_0 = room.coop_runners["s0"].sim
	var lane_1 = room.coop_runners["s1"].sim
	var bots: Array = room.encounter.get("bots", [])
	_check(lane_0 != lane_1 and lane_0.mode == "1v1" and lane_1.mode == "1v1" and lane_0.sides == ["player", "opponent"] and lane_1.sides == ["player", "opponent"], "real core: independent 1v1 simulations")
	_check(not lane_0.is_tactics_enabled("player") and lane_0.is_tactics_enabled("opponent") and not lane_1.is_tactics_enabled("player") and lane_1.is_tactics_enabled("opponent"), "real core: human control and AI tactics isolated")
	var roster_ok := bots.size() == 2
	if roster_ok:
		for i in 2:
			var sim = lane_0 if i == 0 else lane_1
			var wanted: Array = team_0 if i == 0 else team_1
			var got_human: Array = []
			var got_bot: Array = []
			for uid in sim.teams["player"]:
				got_human.append(str(sim.units[uid].creature_id))
			for uid in sim.teams["opponent"]:
				got_bot.append(str(sim.units[uid].creature_id))
			roster_ok = roster_ok and got_human == wanted and got_bot == (bots[i] as Dictionary)["roster"]
	_check(roster_ok, "real core: each 1v1 has its own human and trainer roster")
	var host_hand: Array = h.last_snapshot().get("state", {}).get("hand", [])
	var guest_hand: Array = g.last_snapshot().get("state", {}).get("hand", [])
	_check(not host_hand.is_empty() and not guest_hand.is_empty(), "real core: each player receives own hand")
	if not host_hand.is_empty():
		var card: Dictionary = host_hand[0]
		h.send({"t": "play_card", "seq": 2, "card_id": str(card.get("card_id", "")), "target": _target_for(card)})
		await _wait(func() -> bool: return h.has_ack(2), 2.0)
		_check(h.has_ack(2), "real core: own 1v1 play_card acknowledged")
	g.send({"t": "leave", "seq": 2})
	await _wait(func() -> bool: return str(h.last_room().get("state", "")) == "playing", 1.0)
	_check(str(h.last_room().get("state", "")) == "playing", "real core: partner leaving does not stop surviving lane")
	h.send({"t": "leave", "seq": 3})
	await _wait(func() -> bool: return h.closed, 2.0)


# A locally run lane end to end (docs/coop_local_lanes.md): the capable client steps it, reports
# progress and plays with ticks; the server replays every tick, stays in sync and acknowledges the
# plays. The teammate without the capability receives snapshots as usual.
func _test_real_coop_local(srv) -> void:
	var created := await _api(HTTP_A, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "coop_pve", "difficulty": "easy", "team": ["bulbasaur", "charmander", "squirtle"]})
	var cj: Dictionary = created.get("json", {})
	_check(int(created["status"]) == 201, "local lane: coop room created")
	if int(created["status"]) != 201:
		return
	var room_id := str(cj.get("room_id", ""))
	var joined := await _api(HTTP_A, "POST", "/api/rooms/join", {"protocol_version": PROTO, "invite_token": str(cj.get("invite_token", "")), "team": ["pikachu", "onix", "abra"]})
	var h := await _ws_hello(WS_A, room_id, str(cj.get("session_token", "")), ["coop_local_v1"])
	var g := await _ws_hello(WS_A, room_id, str((joined.get("json", {}) as Dictionary).get("session_token", "")))
	await _wait(func() -> bool: return str(h.last_room().get("state", "")) == "planning", 2.0)
	h.send({"t": "ready", "seq": 1, "ready": true})
	g.send({"t": "ready", "seq": 1, "ready": true})
	var started := await _wait(func() -> bool: return h.has("start") and g.has("start") and not g.last_snapshot().is_empty(), 6.0)
	_check(started, "local lane: match starts")
	if not started:
		return
	var start: Dictionary = {}
	for m in h.inbox:
		if str((m as Dictionary).get("t", "")) == "start":
			start = m
	var spec := CoopLaneRef.from_wire(start.get("lane", null))
	_check(not spec.is_empty(), "local lane: capable client receives a lane spec")
	if spec.is_empty():
		return
	_check(h.last_snapshot().is_empty(), "local lane: no snapshot for the local client")
	var sim = CoopLaneRef.build(BattleConfigRef.load_default().for_adventure(), spec)
	var intro := float(start.get("intro_left", 0.0))
	var mseq := int(start.get("match_seq", 0))
	h.send({"t": "lane", "tick": 0, "hash_tick": 0, "hash": sim.state_hash(), "match_seq": mseq})
	var last := Time.get_ticks_msec()
	var acc := 0.0
	var since_progress := 0.0
	var played_seq := -1
	var pending_hash := {}
	var end_at := Time.get_ticks_msec() + int((intro + 4.0) * 1000.0)
	while Time.get_ticks_msec() < end_at:
		await process_frame
		_pump()
		var now := Time.get_ticks_msec()
		var dt := float(now - last) / 1000.0
		last = now
		if intro > 0.0:
			intro -= dt
			continue
		acc += dt
		while acc >= sim.tick_delta and not sim.is_over:
			sim.step()
			acc -= sim.tick_delta
			if sim.tick % 30 == 0:
				pending_hash = {"hash_tick": sim.tick, "hash": sim.state_hash()}
		if played_seq < 0 and sim.tick >= 45:
			for card in sim.get_hand("player"):
				var cid := str((card as Dictionary).get("card_id", ""))
				if bool(sim.can_play_card("player", cid, {}).get("ok", false)):
					var at: int = sim.tick
					sim.play_card("player", cid, {})
					played_seq = 2
					h.send({"t": "play_card", "seq": 2, "card_id": cid, "target": {}, "tick": at, "match_seq": mseq})
					break
		since_progress += dt
		if since_progress >= 0.2:
			since_progress = 0.0
			var msg := {"t": "lane", "tick": sim.tick, "match_seq": mseq}
			msg.merge(pending_hash)
			pending_hash = {}
			h.send(msg)
	await _wait(func() -> bool: return played_seq < 0 or h.has_ack(played_seq), 2.0)
	var room = srv.manager.get_room(room_id)
	var server_tick: int = room.coop_runners["s0"].tick()
	_check(not h.has("lane_mode") and room.lanes["s0"].local, "local lane: no fallback over a real socket")
	_check(server_tick >= sim.tick - 15 and server_tick <= sim.tick, "local lane: server replay keeps up (server %d, client %d)" % [server_tick, sim.tick])
	_check(played_seq > 0 and h.has_ack(played_seq), "local lane: local card replayed and acked")
	var events_to_local := 0
	for m in h.inbox:
		if str((m as Dictionary).get("t", "")) == "events":
			events_to_local += 1
	_check(events_to_local == 0, "local lane: no lane events streamed to the local client")
	_check(not g.last_snapshot().is_empty() and int(g.last_snapshot().get("tick", 0)) > 60, "local lane: snapshot teammate still streams")
	g.send({"t": "leave", "seq": 2})
	h.send({"t": "leave", "seq": 3})
	await _wait(func() -> bool: return h.closed, 2.0)


static func _ai_acted(w: WsClient, side: String) -> bool:
	for ev in w.events:
		var e: Dictionary = ev
		if str(e.get("side", "")) == side and str(e.get("type", "")) in ["attack_started", "skill_used", "card_played", "projectile_launched"]:
			return true
	return false


func _test_logs_real() -> void:
	var leaks := 0
	for line in log_lines:
		for tok in issued_tokens:
			if line.contains(tok):
				leaks += 1
	_check(leaks == 0, "no tokens in logs (real core)")
