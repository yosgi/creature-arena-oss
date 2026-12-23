extends SceneTree
# suite: quick-args --seeds=4

# Balance regression of the co-op adventure (docs/coop_duel_adventure.md). For each difficulty it
# draws opponents from fixed seeds as the server does and plays both lanes and any deciding duel
# through tests/support/coop_duel_proxy.gd, with starter teams and the default tactics AI as
# players.
#   godot --headless --path . -s res://tests/battle/test_coop_balance.gd
#   Options: -- --seeds=N  --seed-base=N (default 7000)  --file=<json path>  --difficulty=<id>
# CI uses 4 seeds; FULL_BALANCE=1 runs all 12 (7000 to 7011). Assertions are sanity checks: the
# content passes server validation, every template forms a legal encounter, every lane ends in time,
# the outcome follows room.gd, the AI gets no card_rejected and a rerun matches. Two floors catch a
# broken game:
# - the knockout share of all duels is at least MIN_KNOCKOUT_SHARE;
# - a difficulty in FLOOR_DIFFICULTIES must not win zero adventures and zero lanes, given at least
#   FLOOR_MIN_LANES lanes.
# Missing a win-rate target only prints WARN: samples are small and shift with tuning.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")
const CoopDuelProxy := preload("res://tests/support/coop_duel_proxy.gd")

const DEFAULT_SEEDS := 12
const SEED_BASE := 7000
const PLAYER_TEAM := ["bulbasaur", "charmander", "squirtle"]
const LIMIT_PAD := 5.0
# Win-rate targets [low, high] from docs/pve_encounters.md
const COOP_TARGETS := {"easy": [0.80, 1.0], "normal": [0.50, 0.70], "hard": [0.20, 0.45]}
# Lowest share of duels ending by knockout. 12 seeds had no timeout at all, so less than 75% means a
# stuck AI or broken damage.
const MIN_KNOCKOUT_SHARE := 0.75
# Difficulties that fail on zero adventure and zero lane wins. Over 160 seeds players win about 87%,
# 68% and 45% of the lanes, so losing all 8 lanes of a 4-seed run has a chance of about 1% on hard
# and below 0.01% on the others. Seeds are fixed, so only a balance change can cause it.
const FLOOR_DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
const FLOOR_MIN_LANES := 8

var _seed_base := SEED_BASE  # Override with --seed-base=N to split a run
var _passes := 0
var _duels := 0  # All duels of this run, deciding ones included
var _knockouts := 0  # Duels ending by knockout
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
				# A typo would silently become 0 and count another part's seeds twice, so fail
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


# Plays every seed of one difficulty and prints each result. Returns the first for the rerun check.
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


# Every template of a difficulty must form a legal encounter: seats b1 and b2 with 3 members and a
# profile.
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


# Drawn opponents: seats b1 and b2 with 3 members each, from 6 different families.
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


# The outcome must follow the round rules, which play() in tests/support/coop_duel_proxy.gd copies
# from _check_coop_round in room.gd. Lanes end in time without card_rejected.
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
		# Round 1: s0 meets b1, s1 meets b2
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
		# When round 1 decides, the reason is time_limit only if both lanes timed out
		var both_timed := String(lanes[0]["reason"]) == "time_limit" and String(lanes[1]["reason"]) == "time_limit"
		_check(String(r["reason"]) == ("time_limit" if both_timed else "knockout"), "%s: adventure reason (%s)" % [where, r["reason"]])


# Replaying the same opponents and seed must give identical lanes, so the statistics are
# reproducible.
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
