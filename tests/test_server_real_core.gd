extends "res://tests/test_server_rooms.gd"

# 用真实 BattleSim 跑服务端端到端主流程（1v1 旧流程 + 2v2 四席位）：建房 / 加入 / 准备 / 倒计时 / 开战、
# 快照与事件的席位隐私、出牌 ack 与重复 seq 幂等、非法出牌、限流、断线暂停与重连、弃权。
# 战斗核心缺少 v2 接口时服务端拒绝启动，本测试判失败（而不是静默跳过）。
# 运行：godot --headless --path . -s res://tests/test_server_real_core.gd

const RealFactory := preload("res://server/battle_sim_factory.gd")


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
		_test_logs_real()
	_finish()


# 真实核心 2v2（契约 1 节 match 参数）：四席位建房 → 入房 → 准备 → 开战 → 出牌 → 手牌隔离 → 离开判负。
# 核心未实现 match 时判失败（2v2 房间会被拒绝为 mode_unavailable）。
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
	# 手牌隔离：每席位有自己的手牌，与其他席位不相交，其他席位的卡 id 不出现在自己的快照里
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
	# 每席位出一张牌：都得到 ack（是否成功取决于核心规则）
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
	# 抢队友的牌被拒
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


func _test_logs_real() -> void:
	var leaks := 0
	for line in log_lines:
		for tok in issued_tokens:
			if line.contains(tok):
				leaks += 1
	_check(leaks == 0, "no tokens in logs (real core)")
