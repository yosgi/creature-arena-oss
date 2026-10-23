extends SceneTree

# 随机 AI 挑战平衡统计工具（不进 run_all）：对 data/pve_encounters.json 的每个模板，
# 用初始队伍（妙蛙种子 / 小火龙 / 杰尼龟）在玩家席位、战术 AI default 画像作代理玩家，
# 对手按模板的阵容 / 画像 / 是否开战术 / 席位加成 / 开局地形，跑固定种子统计胜率。
# 合作：a1 / a2 各一支初始队伍（default 画像）对 b1 / b2 两支模板合作阵容。
#   godot --headless --path . -s res://tests/test_pve_balance.gd
#   可选参数：-- --seeds=N  --file=<json 路径>  --mode=solo|coop|both  --only=<id,id,…>  --difficulty=<id>
# 断言只做健全性检查（数据通过 PveRules.validate、全部对局结束）；胜率目标见 docs/pve_encounters.md，
# 不达标时只打印 WARN，不判失败（数值随战斗调参变化，供人工复核）。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")

const DEFAULT_SEEDS := 20
const SEED_BASE := 7000
const PLAYER_TEAM := ["bulbasaur", "charmander", "squirtle"]
const PLAYER_PROFILE := "default"
const LIMIT_PAD := 5.0
# 胜率目标（单人 / 合作，[下限, 上限]）与简单档单模板下限。
const SOLO_TARGETS := {"easy": [0.85, 1.0], "normal": [0.55, 0.70], "hard": [0.25, 0.45]}
const COOP_TARGETS := {"easy": [0.80, 1.0], "normal": [0.50, 0.70], "hard": [0.20, 0.45]}
const EASY_TEMPLATE_MIN := 0.70

var _base: Dictionary = {}
var _passes := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_base = BattleConfig.load_default().data
	var seeds := DEFAULT_SEEDS
	var path := PveRules.DEFAULT_PATH
	var mode := "both"
	var only := ""
	var only_diff := ""
	var generated := false
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--seeds="):
			seeds = maxi(1, int(s.trim_prefix("--seeds=")))
		elif s.begins_with("--file="):
			path = s.trim_prefix("--file=")
		elif s.begins_with("--mode="):
			mode = s.trim_prefix("--mode=")
		elif s.begins_with("--only="):
			only = s.trim_prefix("--only=")
		elif s.begins_with("--difficulty="):
			only_diff = s.trim_prefix("--difficulty=")
		elif s == "--generated":
			generated = true
	var loaded := PveRules.load_data(path)
	_check(bool(loaded["ok"]), "load %s: %s" % [path, str(loaded["issues"])])
	var data: Dictionary = loaded["data"]
	var known := {}
	for cid in (_base["creatures"] as Dictionary):
		known[String(cid)] = true
	var issues := PveRules.validate(data, known)
	_check(issues.is_empty(), "validate: %s" % str(issues))
	print("PVE file %s, seeds %d (base %d), player %s profile %s" % [path, seeds, SEED_BASE, str(PLAYER_TEAM), PLAYER_PROFILE])
	var t0 := Time.get_ticks_msec()
	if mode == "solo" or mode == "both":
		if generated:
			_generated_series(data, "solo", seeds, only_diff)
		else:
			_series(data, "solo", seeds, only, only_diff)
	if mode == "coop" or mode == "both":
		if generated:
			_generated_series(data, "coop", seeds, only_diff)
		else:
			_series(data, "coop", seeds, only, only_diff)
	print("elapsed %.1fs" % (float(Time.get_ticks_msec() - t0) / 1000.0))
	if _failures.is_empty():
		print("PASS test_pve_balance: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		printerr("test_pve_balance: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passes += 1
	else:
		_failures.append(msg)
	return cond


func _cfg():
	return BattleConfig.from_dict(_base.duplicate(true))


func _generated_series(data: Dictionary, mode: String, seeds: int, only_diff: String) -> void:
	for diff in PveRules.DIFFICULTIES:
		if only_diff != "" and diff != only_diff:
			continue
		var wins := 0
		var time_sum := 0.0
		var timeouts := 0
		for i in seeds:
			var seed := SEED_BASE + i
			var enc := PveRules.pick(data, diff, mode, seed)
			_check(not enc.is_empty(), "generated %s %s seed %d" % [mode, diff, seed])
			if enc.is_empty():
				continue
			var result := _play(enc, mode, seed)
			_check(bool(result["over"]), "generated %s %s seed %d ends" % [mode, diff, seed])
			if str(result["winner_team"]) == "A":
				wins += 1
			time_sum += float(result["time"])
			if str(result["reason"]) != "knockout":
				timeouts += 1
		print("%s GENERATED %-7s win %.1f%% (%d/%d), avg %.1fs, timeouts %d" % [mode.to_upper(), diff,
			100.0 * float(wins) / float(seeds), wins, seeds, time_sum / float(seeds), timeouts])


func _series(data: Dictionary, mode: String, seeds: int, only: String, only_diff: String) -> void:
	print("")
	print("%s template            diff    profile     stage mult(h/a/d)    win%%   avg_t  timeouts  hpA" % mode.to_upper())
	var agg := {}
	for diff in PveRules.DIFFICULTIES:
		if only_diff != "" and diff != only_diff:
			continue
		agg[diff] = {"wins": 0, "n": 0, "rates": []}
		for t in PveRules.candidates(data, diff, mode):
			var tid := String((t as Dictionary)["id"])
			if only != "" and not only.split(",").has(tid):
				continue
			var enc := PveRules.encounter_of(data, t)
			var wins := 0
			var time_sum := 0.0
			var timeouts := 0
			var hp_sum := 0.0
			for i in seeds:
				var r := _play(enc, mode, SEED_BASE + i)
				_check(bool(r["over"]), "%s %s seed %d ends" % [mode, tid, SEED_BASE + i])
				if String(r["winner_team"]) == "A":
					wins += 1
				time_sum += float(r["time"])
				hp_sum += float(r["hp_left_a"])
				if String(r["reason"]) != "knockout":
					timeouts += 1
			var rate := float(wins) / float(seeds)
			agg[diff]["wins"] = int(agg[diff]["wins"]) + wins
			agg[diff]["n"] = int(agg[diff]["n"]) + seeds
			(agg[diff]["rates"] as Array).append(rate)
			var bonus: Dictionary = enc["solo"]["seat_bonus"] if mode == "solo" else enc["coop"][0]["seat_bonus"]
			var sm: Dictionary = bonus["stat_mult"]
			var prof := String(enc["solo"]["profile"]) if mode == "solo" else "%s+%s" % [enc["coop"][0]["profile"], enc["coop"][1]["profile"]]
			print("%s %-20s %-7s %-11s %d     %.2f/%.2f/%.2f   %5.1f  %5.1f  %2d       %.2f" % [mode.to_upper(), tid, diff, prof, int(bonus["start_stage"]),
				float(sm["hp"]), float(sm["attack"]), float(sm["defense"]), rate * 100.0, time_sum / float(seeds), timeouts, hp_sum / float(seeds)])
			if mode == "solo" and diff == "easy" and rate < EASY_TEMPLATE_MIN:
				print("WARN easy template %s win rate %.0f%% < %.0f%%" % [tid, rate * 100.0, EASY_TEMPLATE_MIN * 100.0])
	var targets: Dictionary = SOLO_TARGETS if mode == "solo" else COOP_TARGETS
	for diff in agg:
		var n := int(agg[diff]["n"])
		if n == 0:
			continue
		var rate := float(agg[diff]["wins"]) / float(n)
		var tg: Array = targets[diff]
		var ok := rate >= float(tg[0]) - 0.0001 and rate <= float(tg[1]) + 0.0001
		print("%s AGG %-7s win %5.1f%% (%d/%d) target %.0f-%.0f%% %s" % [mode.to_upper(), diff, rate * 100.0, int(agg[diff]["wins"]), n,
			float(tg[0]) * 100.0, float(tg[1]) * 100.0, "OK" if ok else "WARN"])


# 一场对局。solo：player = 初始队伍（战术 default），opponent = 模板；coop：a1 / a2 = 初始队伍，b1 / b2 = 合作阵容。
func _play(enc: Dictionary, mode: String, rng_seed: int) -> Dictionary:
	var sim
	var terrain_side := ""
	if mode == "solo":
		var solo: Dictionary = enc["solo"]
		var opp := {"side": "opponent", "team": "B", "roster": solo["team"]}
		opp.merge(PveRules.seat_fields(solo["seat_bonus"]))
		sim = BattleSim.new(_cfg(), rng_seed, {}, {"mode": "1v1", "seats": [
			{"side": "player", "team": "A", "roster": PLAYER_TEAM.duplicate()}, opp]})
		sim.set_tactics("player", true, PLAYER_PROFILE)
		sim.set_tactics("opponent", bool(solo["tactics_enabled"]), String(solo["profile"]))
		terrain_side = "opponent"
	else:
		var seats: Array = [
			{"side": "a1", "team": "A", "roster": PLAYER_TEAM.duplicate()},
			{"side": "a2", "team": "A", "roster": PLAYER_TEAM.duplicate()},
		]
		var coop: Array = enc["coop"]
		for i in 2:
			var seat := {"side": "b%d" % (i + 1), "team": "B", "roster": (coop[i] as Dictionary)["roster"]}
			seat.merge(PveRules.seat_fields((coop[i] as Dictionary)["seat_bonus"]))
			seats.append(seat)
		sim = BattleSim.new(_cfg(), rng_seed, {}, {"mode": "2v2", "seats": seats})
		sim.set_tactics("a1", true, PLAYER_PROFILE)
		sim.set_tactics("a2", true, PLAYER_PROFILE)
		sim.set_tactics("b1", true, String((coop[0] as Dictionary)["profile"]))
		sim.set_tactics("b2", true, String((coop[1] as Dictionary)["profile"]))
		terrain_side = "b1"
	_check(sim.match_issues.is_empty(), "no match issues (%s %s): %s" % [mode, enc["template_id"], str(sim.match_issues)])
	var terrain := String(enc["terrain"])
	if terrain != "" and terrain != "neutral":
		sim.set_terrain(terrain, terrain_side)
	var limit: float = float(_base["sim"]["match_time_limit"]) + LIMIT_PAD
	while not sim.is_over and sim.elapsed < limit:
		sim.step()
		sim.drain_events()
	var hp_a := 0.0
	for side in sim.sides:
		if String(sim.team_of(side)) == "A":
			for uid in sim.teams[side]:
				hp_a += sim.units[uid].hp_ratio()
	return {"over": sim.is_over, "time": sim.elapsed, "winner_team": String(sim.winner_team), "reason": sim.end_reason, "hp_left_a": hp_a}
