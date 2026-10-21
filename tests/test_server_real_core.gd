extends "res://tests/test_server_rooms.gd"

# 用真实 BattleSim 跑服务端端到端主流程（1v1 旧流程 + 2v2 四席位 + coop_pve 双人合作随机挑战）：建房 / 加入 / 准备 / 倒计时 / 开战、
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
		await _test_real_coop(a)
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
	# 战斗内容指纹：start.config_hash 与 /healthz 的 config_hash 都等于服务端 BattleConfig 指纹（含招式库）
	var local_hash: String = RealFactory._get_config().fingerprint()
	var start_msg: Dictionary = {}
	for m in (ws["s0"] as WsClient).inbox:
		if str((m as Dictionary).get("t", "")) == "start":
			start_msg = m
			break
	_check(local_hash.length() == 16 and str(start_msg.get("config_hash", "")) == local_hash, "real core: start carries config_hash %s (got %s)" % [local_hash, start_msg.get("config_hash", "")])
	var health := await _http(HTTP_A, "GET", "/healthz")
	_check(str((health["json"] as Dictionary).get("config_hash", "")) == local_hash, "real core: /healthz reports config_hash")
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


# 真实核心 coop_pve（困难，生产素材 data/pve_encounters.json + PveRules）：两真人（a1 / a2）对两个服务端 AI（b1 / b2）。
# 开战时服务端随机生成对手：AI 席位开启战术 AI 与本场画像，真人席位关闭；AI 阵容 = 本场模板的 coop 阵容；
# 席位加成（start_stage / stat_mult）真实作用在 AI 单位上、真人单位不受影响；模板地形由 b1 开局展开；
# 两个 AI 都在行动；真人出牌；一人离开 → A 队判负并产生 coop_result（带 difficulty / template_id）。
func _test_real_coop(srv) -> void:
	_check(srv.manager.modes.has("coop_pve"), "real core + production encounters: coop_pve available (%s)" % [srv.catalog.error if srv.catalog != null else "no catalog"])
	if not srv.manager.modes.has("coop_pve"):
		return
	var team_a1 := ["bulbasaur", "charmander", "squirtle"]
	var team_a2 := ["pikachu", "geodude", "abra"]
	var created := await _api(HTTP_A, "POST", "/api/rooms", {"protocol_version": PROTO, "mode": "coop_pve", "difficulty": "hard", "team": team_a1})
	var cj: Dictionary = created.get("json", {})
	_check(int(created["status"]) == 201 and str(cj.get("side", "")) == "a1" and str(cj.get("difficulty", "")) == "hard", "real core: coop room created (%s)" % [cj.get("error", "")])
	if int(created["status"]) != 201:
		return
	var room_id := str(cj.get("room_id", ""))
	var jr := await _api(HTTP_A, "POST", "/api/rooms/join", {"protocol_version": PROTO, "invite_token": str(cj.get("invite_token", "")), "team": team_a2})
	var jj: Dictionary = jr.get("json", {})
	_check(int(jr["status"]) == 200 and str(jj.get("side", "")) == "a2", "real core: coop join -> a2")
	var h := await _ws_hello(WS_A, room_id, str(cj.get("session_token", "")))
	var g := await _ws_hello(WS_A, room_id, str(jj.get("session_token", "")))
	h.send({"t": "ready", "seq": 1, "ready": true})
	g.send({"t": "ready", "seq": 1, "ready": true})
	var started := await _wait(func() -> bool: return h.has("start") and g.has("start") and not h.last_snapshot().is_empty(), 6.0)
	_check(started, "real core: coop battle starts")
	if not started:
		return
	var room = srv.manager.get_room(room_id)
	var sim = room.runner.sim
	var enc: Dictionary = room.encounter
	var bots: Array = enc.get("bots", [])
	var st: Dictionary = h.take("start")
	_check(bots.size() == 2 and str(st.get("encounter", {}).get("template_id", "")) == str(enc.get("template_id", "")) and str(st.get("difficulty", "")) == "hard", "real core coop: start carries the generated encounter (%s)" % [st.get("encounter", {})])
	_check(str(sim.mode) == "2v2" and not sim.is_tactics_enabled("a1") and not sim.is_tactics_enabled("a2") and sim.is_tactics_enabled("b1") and sim.is_tactics_enabled("b2"), "real core coop: tactics AI on for b1 / b2 only")
	if bots.size() != 2:
		return
	_check(sim.tactics_profile("b1") == str((bots[0] as Dictionary)["profile"]) and sim.tactics_profile("b2") == str((bots[1] as Dictionary)["profile"]), "real core coop: AI seats use the encounter profiles")
	var creatures := {}
	for side in ["a1", "a2", "b1", "b2"]:
		var ids: Array = []
		for uid in sim.teams[side]:
			ids.append(str(sim.units[uid].creature_id))
		creatures[side] = ids
	_check(creatures["a1"] == team_a1 and creatures["a2"] == team_a2 and creatures["b1"] == (bots[0] as Dictionary)["roster"] and creatures["b2"] == (bots[1] as Dictionary)["roster"], "real core coop: rosters from submitted teams and the encounter (%s)" % [creatures])
	# 席位加成：AI 单位按 start_stage 登场（夹到该线最大阶段）、stat_mult 生效；真人单位保持阶段 1、无加成
	var bonus_ok := true
	for i in 2:
		var side := "b1" if i == 0 else "b2"
		var sb: Dictionary = (bots[i] as Dictionary).get("seat_bonus", {})
		var want_stage := int(sb.get("start_stage", 1))
		var sm: Dictionary = sb.get("stat_mult", {})
		for uid in sim.teams[side]:
			var u = sim.units[uid]
			if int(u.evolution_stage) != mini(want_stage, int(u.max_evolution_stage)) or not is_equal_approx(float(u.bonus_hp_mult), float(sm.get("hp", 1.0))) or not is_equal_approx(float(u.bonus_attack_mult), float(sm.get("attack", 1.0))) or u.hp != u.max_hp:
				bonus_ok = false
				printerr("seat bonus mismatch on ", uid, ": stage ", u.evolution_stage, " want ", want_stage, " mult ", u.bonus_hp_mult, " ", sm)
	for side in ["a1", "a2"]:
		for uid in sim.teams[side]:
			var u = sim.units[uid]
			if int(u.evolution_stage) != 1 or not is_equal_approx(float(u.bonus_hp_mult), 1.0):
				bonus_ok = false
	_check(bonus_ok and sim.match_issues.is_empty(), "real core coop: seat bonus applied to AI units only, no match issues (%s)" % [sim.match_issues])
	var terrain := str(enc.get("terrain", ""))
	var tev := false
	for ev in h.events:
		var e: Dictionary = ev
		if str(e.get("type", "")) == "terrain_changed" and str(e.get("by_side", "")) == "b1" and str(e.get("terrain", "")) == terrain:
			tev = true
	_check(tev if terrain != "" else true, "real core coop: template terrain '%s' opened by b1" % terrain)
	var hand: Array = h.last_snapshot()["state"].get("hand", [])
	var card := _pick_card(hand, ["shield", "terrain", "swap", "evolve", "partner"])
	h.send({"t": "play_card", "seq": 2, "card_id": card.get("card_id", "none"), "target": _target_for(card)})
	await _wait(func() -> bool: return h.has_ack(2), 2.0)
	_check(h.has_ack(2), "real core coop: human play_card acked")
	var acted := await _wait(func() -> bool: return _ai_acted(h, "b1") and _ai_acted(h, "b2"), 8.0)
	_check(acted, "real core coop: both AI seats act (attack / skill events from b1 and b2)")
	var cards := 0
	for ev in h.events:
		if str((ev as Dictionary).get("type", "")) == "card_played" and str((ev as Dictionary).get("side", "")) in ["b1", "b2"]:
			cards += 1
	print("real core coop: template %s, AI card plays seen by a1 = %d" % [enc.get("template_id", ""), cards])
	var leak := false
	for ev in h.events:
		var e: Dictionary = ev
		if str(e.get("type", "")) in ["card_drawn", "signature_ready"] and str(e.get("side", "")) != "a1" and e.has("card"):
			leak = true
	_check(not leak, "real core coop: no AI / teammate card faces in a1's events")
	g.send({"t": "leave", "seq": 2})
	var fin := await _wait(func() -> bool: return h.has("coop_result"), 3.0)
	var cr: Dictionary = h.take("coop_result").get("result", {})
	_check(fin and str(cr.get("winner_team", "")) == "B" and str(cr.get("reason", "")) == "teammate_forfeit" and str(cr.get("difficulty", "")) == "hard" and str(cr.get("template_id", "")) == str(enc.get("template_id", "")) and not bool(cr.get("rewardable", true)), "real core coop: teammate leaves -> forfeit, coop_result not rewardable (%s)" % [cr])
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
