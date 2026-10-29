extends SceneTree

# 双人冒险平衡回归（双线 1v1，docs/coop_duel_adventure.md）：每个难度用固定种子按服务端方式抽取随机合作对手
#（server/coop_catalog.gd pick_encounter），两名代理玩家各带初始队伍（妙蛙种子 / 小火龙 / 杰尼龟，战术 AI default 画像），
# 由 tests/coop_duel_proxy.gd 按 room.gd 的规则跑完第一轮两条线与可能的补赛，统计冒险胜率。
# 取代旧的同屏 2v2 合作统计（npc_stages.json 删除后 test_battle_balance 的合作段一直被跳过）。
#   godot --headless --path . -s res://tests/test_coop_balance.gd
#   可选参数：-- --seeds=N  --seed-base=N（默认 7000）  --file=<json 路径>  --difficulty=<id>
# CI 默认 4 个种子（tools/ci/run_tests.sh 的 test_args），FULL_BALANCE=1 跑完整 12 个（7000–7011，与随机冒险代理同一组种子）。
# 断言只做健全性检查：素材通过服务端校验、每个合作模板都能组成合法遭遇（不跑对局）、每局抽得出对手、
# 每条线在时限内结束、补赛只在一胜一败时出现、冒险胜负与结果 reason 与 room.gd 一致、AI 无 card_rejected、
# 同一种子重跑结果相同。另有两条“明显坏掉”的下限（阈值依据 12 种子实测，见下方常量）：
#   - 全部 1v1 中以击倒结束的比例 ≥ MIN_KNOCKOUT_SHARE（12 种子实测 100%，没有一条线打到时限）；
#   - FLOOR_DIFFICULTIES 中的难度，冒险胜场与第一轮单线胜场不能同时为 0（样本 ≥ FLOOR_MIN_LANES 条线时才判）。
# 胜率目标见 docs/pve_encounters.md，不达标只打印 WARN，不判失败（样本小且随战斗调参变化，供人工复核）。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")
const CoopDuelProxy := preload("res://tests/coop_duel_proxy.gd")

const DEFAULT_SEEDS := 12
const SEED_BASE := 7000
const PLAYER_TEAM := ["bulbasaur", "charmander", "squirtle"]
const LIMIT_PAD := 5.0
# 合作胜率目标 [下限, 上限]（docs/pve_encounters.md 第 3 节）
const COOP_TARGETS := {"easy": [0.80, 1.0], "normal": [0.50, 0.70], "hard": [0.20, 0.45]}
# 以击倒结束的 1v1 比例下限（全部难度合计）。12 种子实测 0 条超时；低于 75% 说明对局普遍拖到时限（AI 卡住或伤害失效）。
const MIN_KNOCKOUT_SHARE := 0.75
# “冒险 0 胜且第一轮单线 0 胜”判失败的难度。2026-10-29 合作难度调整后（docs/balance_coop_difficulty_2026_10_29.md），
# 160 种子（7000–7159）实测第一轮单线胜率：简单约 87%、普通约 68%、困难约 45%（12 种子：21/24、15/24、8/24）。
# 按此估算 CI 4 个种子（8 条线）全败的概率：简单、普通 < 0.01%，困难约 1%（种子固定，只有战斗数值变化才会改变结果；
# 种子 7000–7003 实测困难 4/8）。调整前困难单线约 8–19%，全败概率约 50%，所以当时困难不设此下限。
const FLOOR_DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const FLOOR_MIN_LANES := 8

var _seed_base := SEED_BASE   # --seed-base=N 覆盖（分段并行统计用）
var _passes := 0
var _duels := 0       # 本次运行全部 1v1（含补赛）
var _knockouts := 0   # 其中以击倒结束的
var _failures: Array[String] = []


func _initialize() -> void:
	var base: Dictionary = BattleConfig.load_default().data
	var seeds := DEFAULT_SEEDS
	var path := PveRules.DEFAULT_PATH
	var only_diff := ""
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
		elif s.begins_with("--difficulty="):
			only_diff = s.trim_prefix("--difficulty=")
	var proxy := CoopDuelProxy.new(path, float(base["sim"]["match_time_limit"]) + LIMIT_PAD)
	if _check(proxy.is_ready(), "coop catalog loads %s: %s %s" % [path, proxy.error, str(proxy.catalog.issues.slice(0, 5))]):
		print("COOP file %s, seeds %d (base %d), both players %s profile %s" % [path, seeds, _seed_base, str(PLAYER_TEAM), proxy.player_profile])
		var t0 := Time.get_ticks_msec()
		_check_templates(proxy)
		var first := {}
		for diff in PveRules.DIFFICULTIES:
			if only_diff == "" or diff == only_diff:
				var row := _difficulty(proxy, diff, seeds)
				if first.is_empty():
					first = row
		if not first.is_empty():
			_determinism(proxy, first)
		if _duels > 0:
			var share := float(_knockouts) / float(_duels)
			print("COOP duels ended by knockout %d/%d (%.0f%%, floor %.0f%%)" % [_knockouts, _duels, share * 100.0, MIN_KNOCKOUT_SHARE * 100.0])
			_check(share >= MIN_KNOCKOUT_SHARE, "only %d/%d duels ended by knockout (< %.0f%%): matches stall to the time limit" % [_knockouts, _duels, MIN_KNOCKOUT_SHARE * 100.0])
		print("elapsed %.1fs" % (float(Time.get_ticks_msec() - t0) / 1000.0))
	if _failures.is_empty():
		print("PASS test_coop_balance: %d checks, 0 failures" % _passes)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL ", f)
		printerr("test_coop_balance: %d checks passed, %d FAILED" % [_passes, _failures.size()])
		quit(1)


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_passes += 1
	else:
		_failures.append(msg)
	return cond


# 一个难度：逐种子抽对手并跑完冒险，打印每局与汇总。返回第一局 {diff, seed, encounter, result}（供重跑比对）。
func _difficulty(proxy, diff: String, seeds: int) -> Dictionary:
	print("")
	print("COOP %s seed  template            profiles               terrain  round1(s0/s1)  final  rounds  time   b1 / b2" % diff)
	var first := {}
	var agg := {"wins": 0, "n": 0, "lane_wins": 0, "lanes1": 0, "clean": 0, "split": 0, "split_won": 0, "wiped": 0,
		"time": 0.0, "timeouts": 0}
	for i in seeds:
		var seed := _seed_base + i
		var enc: Dictionary = proxy.generated(diff, seed)
		if not _check(not enc.is_empty(), "%s seed %d: encounter generated" % [diff, seed]):
			continue
		_check_encounter(enc, diff, seed)
		var r: Dictionary = proxy.play(enc, [PLAYER_TEAM.duplicate(), PLAYER_TEAM.duplicate()], seed)
		_check_result(r, diff, seed)
		if first.is_empty():
			first = {"diff": diff, "seed": seed, "encounter": enc, "result": r}
		var r1: Dictionary = r["round1"]
		agg["n"] = int(agg["n"]) + 1
		agg["lanes1"] = int(agg["lanes1"]) + 2
		agg["time"] = float(agg["time"]) + float(r["time"])
		if String(r["winner_team"]) == "A":
			agg["wins"] = int(agg["wins"]) + 1
		for seat in r1:
			if String(r1[seat]) == "win":
				agg["lane_wins"] = int(agg["lane_wins"]) + 1
		if int(r["rounds"]) == 2:
			agg["split"] = int(agg["split"]) + 1
			if String(r["winner_team"]) == "A":
				agg["split_won"] = int(agg["split_won"]) + 1
		elif String(r["winner_team"]) == "A":
			agg["clean"] = int(agg["clean"]) + 1
		else:
			agg["wiped"] = int(agg["wiped"]) + 1
		if String(r["reason"]) != "knockout":
			agg["timeouts"] = int(agg["timeouts"]) + 1
		for l in r["lanes"]:
			_duels += 1
			if String((l as Dictionary)["reason"]) == "knockout":
				_knockouts += 1
		var bots: Array = enc["bots"]
		print("COOP %-6s %d  %-19s %-22s %-8s %-4s / %-4s    %-5s  %d       %5.1f  %s / %s" % [diff, seed, enc["template_id"],
			"%s+%s" % [bots[0]["profile"], bots[1]["profile"]], enc["terrain"] if String(enc["terrain"]) != "" else "-",
			r1["s0"], r1["s1"], "win" if String(r["winner_team"]) == "A" else "lose", int(r["rounds"]), float(r["time"]),
			",".join(bots[0]["roster"]), ",".join(bots[1]["roster"])])
	var n := int(agg["n"])
	if n == 0:
		return first
	var rate := float(agg["wins"]) / float(n)
	var tg: Array = COOP_TARGETS[diff]
	var ok := rate >= float(tg[0]) - 0.0001 and rate <= float(tg[1]) + 0.0001
	print("COOP AGG %-7s win %5.1f%% (%d/%d) target %.0f-%.0f%% %s | round-1 lanes won %d/%d | 2-0 %d, split %d (survivor won %d), 0-2 %d | avg %.1fs, timeouts %d" % [
		diff, rate * 100.0, int(agg["wins"]), n, float(tg[0]) * 100.0, float(tg[1]) * 100.0, "OK" if ok else "WARN",
		int(agg["lane_wins"]), int(agg["lanes1"]), int(agg["clean"]), int(agg["split"]), int(agg["split_won"]), int(agg["wiped"]),
		float(agg["time"]) / float(n), int(agg["timeouts"])])
	if FLOOR_DIFFICULTIES.has(diff) and int(agg["lanes1"]) >= FLOOR_MIN_LANES:
		_check(int(agg["wins"]) > 0 or int(agg["lane_wins"]) > 0,
			"%s: 0/%d adventures and 0/%d round-1 duels won — co-op %s is clearly broken" % [diff, n, int(agg["lanes1"]), diff])
	return first


# 每个难度的每个合作模板（CI 不再逐模板跑对局）都能经服务端校验组成合法遭遇：两个 AI 席位 b1 / b2、各 3 只、画像非空
func _check_templates(proxy) -> void:
	var data: Dictionary = proxy.catalog.data
	for diff in PveRules.DIFFICULTIES:
		var list: Array = PveRules.candidates(data, diff, "coop")
		_check(not list.is_empty(), "%s: has co-op templates" % diff)
		for t in list:
			var tid := String((t as Dictionary).get("id", "?"))
			var enc: Dictionary = proxy.from_template(data, t, diff)
			if not _check(not enc.is_empty(), "template %s (%s): builds a server encounter" % [tid, diff]):
				continue
			_check(String(enc["template_id"]) == tid and String(enc["difficulty"]) == diff, "template %s (%s): id / difficulty echoed" % [tid, diff])
			var bots: Array = enc.get("bots", [])
			if not _check(bots.size() == 2, "template %s (%s): two AI seats" % [tid, diff]):
				continue
			for i in 2:
				var b: Dictionary = bots[i]
				_check(String(b.get("side", "")) == "b%d" % (i + 1) and (b.get("roster", []) as Array).size() == 3 and String(b.get("profile", "")) != "",
					"template %s (%s): bot %d well formed %s" % [tid, diff, i, str(b)])


# 服务端抽出的对手：两个 AI 席位 b1 / b2，各 3 只，全场 6 条不同进化线（docs/procedural_pve.md）
func _check_encounter(enc: Dictionary, diff: String, seed: int) -> void:
	var where := "%s seed %d (%s)" % [diff, seed, enc.get("template_id", "?")]
	_check(String(enc.get("difficulty", "")) == diff, "%s: difficulty echoed" % where)
	var bots: Array = enc.get("bots", [])
	if not _check(bots.size() == 2, "%s: two AI seats" % where):
		return
	var seen := {}
	for i in 2:
		var b: Dictionary = bots[i]
		_check(String(b.get("side", "")) == "b%d" % (i + 1), "%s: bot %d side" % [where, i])
		var roster: Array = b.get("roster", [])
		_check(roster.size() == 3, "%s: bot %d roster size %d" % [where, i, roster.size()])
		for id in roster:
			seen[String(id)] = true
	_check(seen.size() == 6, "%s: six distinct families across both rosters (%d)" % [where, seen.size()])


# 冒险结果与 room.gd 的推进规则一致（规则写在 tests/coop_duel_proxy.gd 的 play()，room.gd 的 _check_coop_round
# 不是纯函数、无法直接调用，两处互相注明需同步）；各线在时限内结束、AI 无 card_rejected
func _check_result(r: Dictionary, diff: String, seed: int) -> void:
	var where := "%s seed %d" % [diff, seed]
	_check((r["issues"] as Array).is_empty(), "%s: %s" % [where, str(r["issues"])])
	var lanes: Array = r["lanes"]
	var r1: Dictionary = r["round1"]
	var split := r1.size() == 2 and String(r1["s0"]) != String(r1["s1"])
	_check(r1.size() == 2, "%s: both round-1 duels resolve" % where)
	_check(int(r["rounds"]) == (2 if split else 1) and lanes.size() == (3 if split else 2),
		"%s: rematch iff split (rounds %d, lanes %d)" % [where, int(r["rounds"]), lanes.size()])
	for l in lanes:
		var lane: Dictionary = l
		var lw := "%s %s round %d" % [where, lane["seat"], int(lane["round"])]
		_check(bool(lane["over"]), "%s: duel ends" % lw)
		_check(["knockout", "time_limit"].has(String(lane["reason"])), "%s: end reason '%s'" % [lw, lane["reason"]])
		_check(int(lane["rejected"]) == 0, "%s: no card_rejected (%d)" % [lw, int(lane["rejected"])])
	if lanes.size() >= 2:
		# 第一轮：s0 对 b1、s1 对 b2
		_check(String(lanes[0]["seat"]) == "s0" and String(lanes[0]["bot"]) == "b1" and String(lanes[1]["seat"]) == "s1" and String(lanes[1]["bot"]) == "b2",
			"%s: round-1 pairing s0-b1 / s1-b2" % where)
	if split and lanes.size() == 3:
		var survivor := "s0" if String(r1["s0"]) == "win" else "s1"
		var other_bot := "b2" if survivor == "s0" else "b1"
		_check(String(r["survivor"]) == survivor and String(lanes[2]["seat"]) == survivor and String(lanes[2]["bot"]) == other_bot,
			"%s: survivor %s faces %s" % [where, survivor, other_bot])
		_check(String(r["winner_team"]) == ("A" if String(lanes[2]["winner_team"]) == "A" else "B"), "%s: rematch decides the adventure" % where)
		_check(String(r["reason"]) == String(lanes[2]["reason"]), "%s: adventure reason is the rematch's (%s)" % [where, r["reason"]])
	elif r1.size() == 2 and lanes.size() == 2:
		_check(String(r["winner_team"]) == ("A" if String(r1["s0"]) == "win" else "B"), "%s: unanimous round decides the adventure" % where)
		# room.gd：第一轮定胜负时，两条线都超时才算 time_limit
		var both_timed := String(lanes[0]["reason"]) == "time_limit" and String(lanes[1]["reason"]) == "time_limit"
		_check(String(r["reason"]) == ("time_limit" if both_timed else "knockout"), "%s: adventure reason (%s)" % [where, r["reason"]])


# 同一对手与种子重跑一次，每条线的结果须完全相同（统计可复现）
func _determinism(proxy, first: Dictionary) -> void:
	var again: Dictionary = proxy.generated(String(first["diff"]), int(first["seed"]))
	_check(again == first["encounter"], "%s seed %d: encounter generation is deterministic" % [first["diff"], int(first["seed"])])
	var r: Dictionary = proxy.play(again, [PLAYER_TEAM.duplicate(), PLAYER_TEAM.duplicate()], int(first["seed"]))
	var a: Array = (first["result"] as Dictionary)["lanes"]
	var b: Array = r["lanes"]
	var same := a.size() == b.size()
	for i in mini(a.size(), b.size()):
		for k in ["winner_team", "reason", "time", "hp_left_a"]:
			if str((a[i] as Dictionary)[k]) != str((b[i] as Dictionary)[k]):
				same = false
	_check(same, "%s seed %d: replay gives identical duels" % [first["diff"], int(first["seed"])])
