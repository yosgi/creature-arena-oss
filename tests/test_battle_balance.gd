extends SceneTree

# 战斗平衡与性能统计（交接文档第 3、9 节）：20 个固定种子的单人（玩家 bot vs 战术 AI）、房间 1v1（room_rosters，两席位战术 AI）
# 与 2v2（room_rosters，四席位战术 AI），以及（核心提供 coop_match 且关卡带 coop 字段时）合作剧情代表关卡（两名真人席位由
# default 战术 AI 代打）。只用事件与公开接口统计，旧版核心也能跑，
# 用于与上一版对比：时长、换人次数（手动 / 被迫）、来回换人、进化频率、伙伴出牌与在场时长、伙伴伤害 / 回血 / 护盾 /
# 抽牌进度贡献占比、绝招（自动 / 手动）、暴击率。另测 1v1 / 2v2 每 step 与快照编码（scripts/net/serde.gd）耗时。
#   godot --headless --path . -s res://tests/test_battle_balance.gd
#   可选参数：-- --seeds=N  --no-perf
# 调参时用 tools/balance/probe.gd 多进程并行扫种子（只统计胜负，可交换阵容、覆盖关卡字段）。
# 注意：AI 对 AI 时同一 tick 内按席位顺序决策，后决策的 B 席位能对 A 刚换上的单位立刻反制（真人对局不存在），
# 两边首发相同且触发克制换人时会明显偏向 B；判断阵容强弱请同时看交换阵容后的结果。
# 断言只做健全性检查（全部对局结束、bot / AI 无 card_rejected、v5 下无来回换人）；数值供人工对比。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")
const Serde := preload("res://scripts/net/serde.gd")

const DEFAULT_SEEDS := 20
const BOT_INTERVAL := 0.25
const BOT_SWAP_HP := 0.4
const BOT_EVOLVE_MIN_HP := 0.3
const PERF_SNAPSHOT_EVERY := 15
const LIMIT_PAD := 5.0

var _base: Dictionary = {}
var _passes: int = 0
var _failures: Array[String] = []
var _v5: bool = false
var _bot_mem: Dictionary = {}
var _seed_count: int = DEFAULT_SEEDS


func _initialize() -> void:
	_base = BattleConfig.load_default().data
	_v5 = int(_base.get("version", 0)) >= 5
	var seeds := DEFAULT_SEEDS
	var perf := true
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--seeds="):
			seeds = maxi(1, int(String(a).trim_prefix("--seeds=")))
		elif String(a) == "--no-perf":
			perf = false
	_seed_count = seeds
	print("BAL core config version %d (%s)" % [int(_base.get("version", 0)), "v5 rules" if _v5 else "pre-v5 rules"])
	var solo := _series("1v1", seeds)
	_report("SOLO", solo)
	var room := _series("room1v1", seeds)
	_report("ROOM1V1", room)
	var duo := _series("2v2", seeds)
	_report("2V2", duo)
	_coop_series()
	if perf:
		_perf()
	for r in solo + room + duo:
		_check(bool(r["over"]), "every match ends (%s seed %d)" % [r["mode"], int(r["seed"])])
		_check(int(r["rejected"]) == 0, "no card_rejected (%s seed %d: %d)" % [r["mode"], int(r["seed"]), int(r["rejected"])])
		if _v5:
			_check(int(r["ping_pong"]) == 0, "v5: no back-and-forth swaps (%s seed %d)" % [r["mode"], int(r["seed"])])
	if _failures.is_empty():
		print("PASS test_battle_balance: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		printerr("test_battle_balance: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passes += 1
	else:
		_failures.append(msg)
	return cond


func _cfg():
	return BattleConfig.from_dict(_base.duplicate(true))


# ---------------------------------------------------------------- 对局

func _series(mode: String, n: int) -> Array:
	var rows: Array = []
	for s in range(1, n + 1):
		var sim
		if mode == "2v2" or mode == "room1v1":
			# 房间默认阵容（room_rosters），所有席位 default 战术 AI
			sim = BattleSim.new(_cfg(), s, {}, BattleSim.default_match(_cfg(), "2v2" if mode == "2v2" else "1v1"))
			for side in sim.sides:
				sim.set_tactics(side, true, "default")
		else:
			sim = BattleSim.new(_cfg(), s)
		rows.append(_play(sim, mode, s, mode == "1v1"))
	return rows


# 合作剧情代表关卡：首关 / 中段 / 末段（核心提供 coop_match 且关卡数据带 coop_enemy_teams 时）。
# 两名真人席位（a1 / a2）用初始三只、default 战术 AI 代打；每关 min(seeds, 10) 个种子。
func _coop_series() -> void:
	var probe = BattleSim.new(_cfg(), 1)
	if not probe.has_method("apply_coop"):
		print("COOP skipped: core has no coop_match")
		return
	var text := FileAccess.get_file_as_string("res://data/npc_stages.json")
	var parsed: Variant = JSON.parse_string(text) if text != "" else null
	if not parsed is Dictionary:
		print("COOP skipped: npc_stages.json unreadable")
		return
	var stages: Array = (parsed as Dictionary).get("stages", [])
	var picks: Array = []
	for i in [0, stages.size() / 2, stages.size() - 1]:
		if i >= 0 and i < stages.size() and not picks.has(stages[i]):
			picks.append(stages[i])
	var starters: Array = (parsed as Dictionary).get("starter_families", ["bulbasaur", "charmander", "squirtle"])
	var rows: Array = []
	var per_stage := mini(10, maxi(1, _seed_count))
	var wins := {}
	for st in picks:
		var sd: Dictionary = st
		var has_coop := sd.has("coop_enemy_teams")
		for s in range(1, per_stage + 1):
			# 动态调用：旧版核心没有 coop_match（本脚本需能在旧版上解析）
			var sim_script: Variant = BattleSim
			var coop: Dictionary = sim_script.call("coop_match", sd, starters, starters)
			var sim = BattleSim.new(_cfg(), 900 + s, {}, coop["match"])
			sim.apply_coop(coop)
			sim.set_tactics("a1", true, "default")
			sim.set_tactics("a2", true, "default")
			var r := _play(sim, "coop", s, false)
			r["stage"] = String(sd.get("id", "?")) + ("" if has_coop else " (no coop data: default B rosters)")
			rows.append(r)
			if String(r["winner_team"]) == "A":
				wins[r["stage"]] = int(wins.get(r["stage"], 0)) + 1
	print("")
	print("COOP stage | seed | time  winner reason   | evo | partners | faints A/B | A hp left")
	for r in rows:
		print("COOP %-40s | %d | %5.1f %-6s %-9s | %3d | %d | %d/%d | %.2f" % [r["stage"], int(r["seed"]), float(r["time"]), r["winner_team"], r["reason"],
			int(r["evolutions"]), int(r["partners"]), int(r["faints_team"].get("A", 0)), int(r["faints_team"].get("B", 0)), float(r["hp_left_a"])])
	for st in picks:
		var sid := String((st as Dictionary).get("id", "?"))
		print("COOP summary %s: team A (AI-driven humans) wins %d/%d" % [sid, int(wins.get(sid, 0)), per_stage])


func _play(sim, mode: String, rng_seed: int, with_bot: bool) -> Dictionary:
	_bot_mem = {}
	var bot_every := maxi(1, int(round(BOT_INTERVAL * float(sim.tick_rate))))
	var limit: float = float(_base["sim"]["match_time_limit"]) + LIMIT_PAD
	var dr: Dictionary = _base["resources"]["draw"]
	var draw_ratio: float = float(dr.get("on_damage_dealt_per_hp_ratio", 0.0))
	var draw_cap: float = float(dr.get("per_hit_cap", 0.0))
	var p_draw_mult: float = float(_base["cards"]["partner"].get("draw_progress_mult", 1.0))
	var st := {
		"mode": mode, "seed": rng_seed, "rejected": 0,
		"swaps_manual": 0, "swaps_forced": 0, "ping_pong": 0,
		"evolutions": 0, "partners": 0, "partner_time": 0.0,
		"dmg_total": 0.0, "dmg_partner": 0.0, "hits": 0, "crits": 0,
		"heal_total": 0.0, "heal_partner": 0.0, "shield_total": 0.0, "shield_partner": 0.0,
		"draw_hit": 0.0, "draw_partner": 0.0,
		"sig_auto": 0, "sig_manual": 0, "faints": 0, "faints_team": {},
	}
	var partners := {}       # unit id -> 召唤时间
	var card_shields := {}   # "tick:unit_id"：护盾牌带来的 shield_applied（其余视为伙伴 / 招式护盾）
	var last_swap := {}      # side -> {time, out}
	while not sim.is_over and sim.elapsed < limit:
		if with_bot and sim.tick % bot_every == 0:
			_player_bot(sim)
		sim.step()
		for ev in sim.drain_events():
			match String(ev["type"]):
				"card_rejected":
					st["rejected"] = int(st["rejected"]) + 1
				"card_played":
					if String(ev["kind"]) == "shield":
						card_shields["%d:%s" % [int(ev["tick"]), String((ev["target"] as Dictionary).get("unit_id", ""))]] = true
					if String(ev["kind"]) == "signature":
						if bool(ev.get("auto", false)):
							st["sig_auto"] = int(st["sig_auto"]) + 1
						else:
							st["sig_manual"] = int(st["sig_manual"]) + 1
				"unit_swapped":
					if bool(ev["forced"]):
						st["swaps_forced"] = int(st["swaps_forced"]) + 1
					else:
						st["swaps_manual"] = int(st["swaps_manual"]) + 1
						var side := String(ev["side"])
						if last_swap.has(side) and String(ev["in_id"]) == String(last_swap[side]["out"]) and float(ev["time"]) - float(last_swap[side]["time"]) < 6.0:
							st["ping_pong"] = int(st["ping_pong"]) + 1
						last_swap[side] = {"time": float(ev["time"]), "out": String(ev["out_id"])}
				"evolved":
					st["evolutions"] = int(st["evolutions"]) + 1
				"partner_summoned":
					st["partners"] = int(st["partners"]) + 1
					partners[String(ev["unit_id"])] = float(ev["time"])
				"partner_returned":
					var pid := String(ev["unit_id"])
					if partners.has(pid):
						st["partner_time"] = float(st["partner_time"]) + float(ev["time"]) - float(partners[pid])
						partners.erase(pid)
				"damage":
					var src := String(ev["source_id"])
					var amount := float(ev["amount"])
					var by_partner: bool = bool(ev["by_partner"]) if ev.has("by_partner") else partners.has(src)
					st["dmg_total"] = float(st["dmg_total"]) + amount
					if by_partner:
						st["dmg_partner"] = float(st["dmg_partner"]) + amount
					if String(ev["move_id"]) != "":
						st["hits"] = int(st["hits"]) + 1
						if bool(ev.get("critical", false)):
							st["crits"] = int(st["crits"]) + 1
					if src != "" and sim.units.has(src) and sim.units.has(String(ev["target_id"])) \
							and sim.team_of(sim.units[src].side) != sim.team_of(sim.units[String(ev["target_id"])].side):
						var g := minf(draw_cap, amount / maxf(1.0, float(ev["max_hp"])) * draw_ratio)
						if by_partner:
							g *= p_draw_mult
						st["draw_hit"] = float(st["draw_hit"]) + g
						if by_partner:
							st["draw_partner"] = float(st["draw_partner"]) + g
				"heal":
					st["heal_total"] = float(st["heal_total"]) + float(ev["amount"])
					if partners.has(String(ev["source_id"])):
						st["heal_partner"] = float(st["heal_partner"]) + float(ev["amount"])
				"shield_applied":
					# 有效量 = 减伤比例 × 秒数
					var amt := float(ev["reduction"]) * float(ev["duration"])
					st["shield_total"] = float(st["shield_total"]) + amt
					if not card_shields.has("%d:%s" % [int(ev["tick"]), String(ev["unit_id"])]):
						st["shield_partner"] = float(st["shield_partner"]) + amt
				"unit_fainted":
					st["faints"] = int(st["faints"]) + 1
					var t := String(sim.team_of(String(ev["side"])))
					st["faints_team"][t] = int(st["faints_team"].get(t, 0)) + 1
	for pid in partners:
		st["partner_time"] = float(st["partner_time"]) + sim.elapsed - float(partners[pid])
	st["over"] = sim.is_over
	st["time"] = sim.elapsed
	st["winner"] = sim.winner
	st["winner_team"] = String(sim.get("winner_team")) if sim.get("winner_team") != null else String(sim.winner)
	st["reason"] = sim.end_reason
	var hp_a := 0.0
	for side in sim.sides:
		if String(sim.team_of(side)) == "A":
			for uid in sim.teams[side]:
				hp_a += sim.units[uid].hp_ratio()
	st["hp_left_a"] = hp_a
	return st


# ---------------------------------------------------------------- 玩家 bot（与 test_battle_v3 同一策略；v5 下遵守与默认战术 AI 相同的换人门槛与间隔）

func _player_bot(sim) -> void:
	var side := "player"
	var u = sim.get_active_unit(side)
	if u == null or sim.is_over or not u.is_on_field():
		return
	var enemy = sim.get_active_unit("opponent")
	var hand: Array = sim.get_hand(side)
	var targeted := false
	for t in sim.telegraphs:
		if String(t["side"]) == "opponent" and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			targeted = true
	if targeted and not u.has_shield() and _bot_play(sim, hand, "shield", {}):
		return
	if u.hp_ratio() < BOT_SWAP_HP and u.state != "channeling":
		var best_id: String = TacticsAI.low_hp_swap_target(sim, side, u, enemy)
		if best_id != "" and _bot_swap_ok(sim, best_id, u, enemy) and _bot_play(sim, hand, "swap", {"unit_id": best_id}):
			_bot_note_swap(sim, u)
			return
	if u.state != "channeling" and enemy != null and enemy.is_alive() and sim.elapsed - float(_bot_mem.get("matchup_swap", -100.0)) >= 10.0:
		var sid: String = TacticsAI.matchup_swap_target(sim, side, u, enemy)
		if sid == "":
			sid = TacticsAI.evolve_swap_target(sim, side, u, enemy, hand)
		if sid != "" and _bot_swap_ok(sim, sid, u, null) and _bot_play(sim, hand, "swap", {"unit_id": sid}):
			_bot_mem["matchup_swap"] = sim.elapsed
			_bot_note_swap(sim, u)
			return
	for c in hand:
		if String(c["kind"]) != "signature" or String(c["unit_id"]) != u.id:
			continue
		var aim: Dictionary = sim.best_signature_aim(u, String(c["move_id"]))
		if aim.is_empty() or int(aim["hits"]) <= 0:
			continue
		if u.is_final_stage() and int(aim["hits"]) < 2:
			continue
		if _bot_play_card(sim, c, {"point": aim["point"]}):
			return
	if not u.is_final_stage() and u.hp_ratio() >= BOT_EVOLVE_MIN_HP and _bot_play(sim, hand, "evolve", {}):
		return
	if enemy != null and enemy.is_alive() and u.position.distance_to(enemy.position) < 300.0:
		var pid: String = TacticsAI.pick_partner(sim, side, u)
		if pid != "" and _bot_play(sim, hand, "partner", {"unit_id": pid}):
			return
	if u.hp_ratio() < 0.5 and not u.has_shield() and enemy != null and enemy.state == "attacking":
		_bot_play(sim, hand, "shield", {})


# v5：与默认战术画像相同的收益门槛（低血换人时）、最短间隔与回换锁。旧版核心不限制。
func _bot_swap_ok(sim, target_id: String, u, enemy) -> bool:
	if not _v5:
		return true
	var prof: Dictionary = TacticsAI.resolve_params(sim.config, "default")
	var interval := float(prof.get("swap_min_interval", 0.0))
	var last := float(_bot_mem.get("swap_time", -1000.0))
	if sim.elapsed - last < interval:
		return false
	if target_id == String(_bot_mem.get("swap_out", "")) and sim.elapsed - last < 2.0 * interval:
		return false
	var tai: Variant = TacticsAI
	if enemy != null and float(tai.call("swap_gain", sim, sim.units[target_id], u, enemy)) < float(prof.get("swap_gain_threshold", 0.0)):
		return false
	return true


func _bot_note_swap(sim, u) -> void:
	_bot_mem["swap_time"] = sim.elapsed
	_bot_mem["swap_out"] = u.id


func _bot_play(sim, hand: Array, kind: String, target: Dictionary) -> bool:
	for c in hand:
		if String(c["kind"]) == kind and _bot_play_card(sim, c, target):
			return true
	return false


func _bot_play_card(sim, card: Dictionary, target: Dictionary) -> bool:
	if not bool(sim.can_play_card("player", String(card["card_id"]), target)["ok"]):
		return false
	return sim.play_card("player", String(card["card_id"]), target)


# ---------------------------------------------------------------- 报告

func _median(values: Array) -> float:
	if values.is_empty():
		return -1.0
	var v := values.duplicate()
	v.sort()
	return float(v[v.size() / 2])


func _report(label: String, rows: Array) -> void:
	print("")
	print("%s seed |  time  winner   reason     | swaps man/forced | evo | partners (avg s) | partner dmg%% | crit%% | sig auto/manual" % label)
	var tot := {}
	var times: Array = []
	var wins := {}
	for r in rows:
		var d: Dictionary = r
		var pdmg: float = 100.0 * float(d["dmg_partner"]) / maxf(1.0, float(d["dmg_total"]))
		var crit: float = 100.0 * float(d["crits"]) / float(maxi(1, int(d["hits"])))
		print("%s %4d | %5.1f %-8s %-10s | %3d/%-3d          | %3d | %2d (%4.1f)        | %5.1f%%      | %4.1f%% | %d/%d" % [label, int(d["seed"]), float(d["time"]),
			String(d["winner_team"]), String(d["reason"]), int(d["swaps_manual"]), int(d["swaps_forced"]), int(d["evolutions"]), int(d["partners"]),
			float(d["partner_time"]) / float(maxi(1, int(d["partners"]))), pdmg, crit, int(d["sig_auto"]), int(d["sig_manual"])])
		times.append(float(d["time"]))
		wins[String(d["winner_team"])] = int(wins.get(String(d["winner_team"]), 0)) + 1
		for k in ["swaps_manual", "swaps_forced", "ping_pong", "evolutions", "partners", "partner_time", "dmg_total", "dmg_partner", "hits", "crits",
				"heal_total", "heal_partner", "shield_total", "shield_partner", "draw_hit", "draw_partner", "sig_auto", "sig_manual", "faints", "time"]:
			tot[k] = float(tot.get(k, 0.0)) + float(d[k])
	var n := float(maxi(1, rows.size()))
	var sorted := times.duplicate()
	sorted.sort()
	print("%s summary (%d seeds): wins %s" % [label, rows.size(), str(wins)])
	print("%s duration min/median/mean/max = %.1f/%.1f/%.1f/%.1f s" % [label, sorted[0], _median(times), float(tot["time"]) / n, sorted[-1]])
	print("%s swaps per match: manual %.2f, forced %.2f, back-and-forth %d" % [label, float(tot["swaps_manual"]) / n, float(tot["swaps_forced"]) / n, int(tot["ping_pong"])])
	print("%s evolutions per match %.2f, faints per match %.2f" % [label, float(tot["evolutions"]) / n, float(tot["faints"]) / n])
	print("%s partners per match %.2f, avg on-field %.1f s" % [label, float(tot["partners"]) / n, float(tot["partner_time"]) / maxf(1.0, float(tot["partners"]))])
	print("%s partner share: damage %.1f%%, healing %.1f%%, shield (reduction x s) %.1f%%, hit draw progress %.1f%%" % [label, 100.0 * float(tot["dmg_partner"]) / maxf(1.0, float(tot["dmg_total"])),
		100.0 * float(tot["heal_partner"]) / maxf(1.0, float(tot["heal_total"])), 100.0 * float(tot["shield_partner"]) / maxf(0.0001, float(tot["shield_total"])),
		100.0 * float(tot["draw_partner"]) / maxf(0.0001, float(tot["draw_hit"]))])
	print("%s partner absolute per match: damage %.0f, healing %.0f, hit draw progress %.2f cards" % [label, float(tot["dmg_partner"]) / n, float(tot["heal_partner"]) / n, float(tot["draw_partner"]) / n])
	print("%s signatures per match %.2f (auto %d / manual %d), crit rate %.2f%% (%d/%d hits)" % [label, (float(tot["sig_auto"]) + float(tot["sig_manual"])) / n,
		int(tot["sig_auto"]), int(tot["sig_manual"]), 100.0 * float(tot["crits"]) / maxf(1.0, float(tot["hits"])), int(tot["crits"]), int(tot["hits"])])


# ---------------------------------------------------------------- 性能

func _perf() -> void:
	print("")
	for mode in ["1v1", "2v2"]:
		var steps := 0
		var step_us := 0
		var step_max := 0
		var snap_us := 0
		var snap_n := 0
		var snap_bytes := 0
		var snap_max := 0
		for s in range(1, 6):
			var sim
			if mode == "2v2":
				sim = BattleSim.new(_cfg(), 300 + s, {}, BattleSim.default_match(_cfg(), "2v2"))
				for side in sim.sides:
					sim.set_tactics(side, true, "default")
			else:
				sim = BattleSim.new(_cfg(), 300 + s)
				sim.set_tactics("player", true, "default")
			while not sim.is_over and sim.elapsed < 185.0:
				var t0 := Time.get_ticks_usec()
				sim.step()
				var dt := Time.get_ticks_usec() - t0
				step_us += dt
				step_max = maxi(step_max, dt)
				steps += 1
				sim.drain_events()
				if sim.tick % PERF_SNAPSHOT_EVERY == 0:
					var t1 := Time.get_ticks_usec()
					var text: String = Serde.to_json(sim.snapshot(String(sim.sides[0])))
					var dt2 := Time.get_ticks_usec() - t1
					snap_us += dt2
					snap_max = maxi(snap_max, dt2)
					snap_n += 1
					snap_bytes += text.length()
		var avg_step := float(step_us) / float(maxi(1, steps))
		print("PERF %s step: %d steps, avg %.1f us, max %d us (%.2f%% of one core at %d Hz)" % [mode, steps, avg_step, step_max,
			avg_step * float(_base["sim"]["tick_rate"]) / 10000.0, int(_base["sim"]["tick_rate"])])
		print("PERF %s snapshot(viewer)+Serde.to_json: avg %.1f us, max %d us, avg %.0f bytes (%d samples)" % [mode, float(snap_us) / float(maxi(1, snap_n)), snap_max,
			float(snap_bytes) / float(maxi(1, snap_n)), snap_n])
