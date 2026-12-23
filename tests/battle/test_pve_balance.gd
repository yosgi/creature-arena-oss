extends SceneTree

# 随机 AI 挑战平衡统计工具（不进 run_all）：对 data/pve_encounters.json 的每个模板，
# 用初始队伍（妙蛙种子 / 小火龙 / 杰尼龟）在玩家席位、战术 AI default 画像作代理玩家，
# 对手按模板的阵容 / 画像 / 是否开战术 / 席位加成 / 开局地形，跑固定种子统计胜率。
# 合作：双人冒险的双线 1v1（docs/coop_duel_adventure.md，tests/support/coop_duel_proxy.gd）：两名代理玩家各带一支初始队伍
#（default 画像），第一轮分别对 b1 / b2，一胜一败时胜者补赛另一名 AI；对手经服务端 coop_catalog 同一套校验。
#   CI 只跑单人（--mode=solo）；合作的门禁统计在 tests/battle/test_coop_balance.gd（随机生成对手，与服务端一致）。
#   godot --headless --path . -s res://tests/battle/test_pve_balance.gd
#   可选参数：-- --seeds=N  --seed-base=N（默认 7000）  --file=<json 路径>  --mode=solo|coop|both  --only=<id,id,…>  --difficulty=<id>  --generated（按难度随机生成对手，代替逐模板）
# 断言只做健全性检查（数据通过 PveRules.validate、全部对局结束）；胜率目标见 docs/pve_encounters.md，
# 不达标时只打印 WARN，不判失败（数值随战斗调参变化，供人工复核）。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")
const CoopDuelProxy := preload("res://tests/support/coop_duel_proxy.gd")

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
var _coop = null   # CoopDuelProxy（只在跑合作时创建）
var _seed_base := SEED_BASE   # --seed-base=N 覆盖（分段并行统计用）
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
		elif s.begins_with("--seed-base="):
			var seed_arg := s.trim_prefix("--seed-base=")
			if not seed_arg.is_valid_int():
				# 分段并行统计时写错会静默变成 0、与其他段重叠重复计数：直接失败
				printerr("bad --seed-base=%s (expected an integer)" % seed_arg)
				quit(2)
				return
			_seed_base = seed_arg.to_int()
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
	print("PVE file %s, seeds %d (base %d), player %s profile %s" % [path, seeds, _seed_base, str(PLAYER_TEAM), PLAYER_PROFILE])
	var t0 := Time.get_ticks_msec()
	if mode == "coop" or mode == "both":
		_coop = CoopDuelProxy.new(path, float(_base["sim"]["match_time_limit"]) + LIMIT_PAD)
		if not _check(_coop.is_ready(), "coop catalog loads %s: %s" % [path, _coop.error]):
			mode = "solo" if mode == "both" else ""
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
			var seed := _seed_base + i
			# 合作与服务端开战时相同：coop_catalog.pick_encounter（PveRules.pick + 服务端校验）
			var enc: Dictionary = PveRules.pick(data, diff, mode, seed) if mode == "solo" else _coop.generated(diff, seed)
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
			var duel_enc: Dictionary = _coop.from_template(data, t, diff) if mode == "coop" else {}
			if mode == "coop" and not _check(not duel_enc.is_empty(), "coop %s passes server checks" % tid):
				continue
			var wins := 0
			var time_sum := 0.0
			var timeouts := 0
			var hp_sum := 0.0
			for i in seeds:
				var r := _play(enc if mode == "solo" else duel_enc, mode, _seed_base + i)
				_check(bool(r["over"]), "%s %s seed %d ends" % [mode, tid, _seed_base + i])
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


# 一场对局。solo：player = 初始队伍（战术 default），opponent = 模板；
# coop：enc 为服务端格式的遭遇（bots），两名代理玩家各带初始队伍跑完双线 1v1（见 tests/support/coop_duel_proxy.gd），
#   time = 第一轮较长一条 + 补赛，hp_left_a = 决胜轮玩家剩余 HP 比之和，reason 与 room.gd 的冒险结果一致。
func _play(enc: Dictionary, mode: String, rng_seed: int) -> Dictionary:
	if mode == "coop":
		var r: Dictionary = _coop.play(enc, [PLAYER_TEAM.duplicate(), PLAYER_TEAM.duplicate()], rng_seed)
		_check((r["issues"] as Array).is_empty(), "coop %s seed %d: %s" % [enc.get("template_id", "?"), rng_seed, str(r["issues"])])
		var over := not (r["lanes"] as Array).is_empty()
		for l in r["lanes"]:
			over = over and bool((l as Dictionary)["over"])
		return {"over": over, "time": r["time"], "winner_team": r["winner_team"], "reason": r["reason"], "hp_left_a": r["hp_left_a"]}
	var solo: Dictionary = enc["solo"]
	var opp := {"side": "opponent", "team": "B", "roster": solo["team"]}
	opp.merge(PveRules.seat_fields(solo["seat_bonus"]))
	var sim = BattleSim.new(_cfg(), rng_seed, {}, {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": PLAYER_TEAM.duplicate()}, opp]})
	sim.set_tactics("player", true, PLAYER_PROFILE)
	sim.set_tactics("opponent", bool(solo["tactics_enabled"]), String(solo["profile"]))
	_check(sim.match_issues.is_empty(), "no match issues (%s %s): %s" % [mode, enc["template_id"], str(sim.match_issues)])
	var terrain := String(enc["terrain"])
	if terrain != "" and terrain != "neutral":
		sim.set_terrain(terrain, "opponent")
	var limit: float = float(_base["sim"]["match_time_limit"]) + LIMIT_PAD
	while not sim.is_over and sim.elapsed < limit:
		sim.step()
		sim.drain_events()
	var hp_a := 0.0
	for uid in sim.teams["player"]:
		hp_a += sim.units[uid].hp_ratio()
	return {"over": sim.is_over, "time": sim.elapsed, "winner_team": String(sim.winner_team), "reason": sim.end_reason, "hp_left_a": hp_a}
