extends SceneTree
# suite: slow
# suite: quick-args --seeds=3 --mode=solo

# Win-rate statistics of the random AI challenges: a starter team under the default tactics AI plays
# every template of data/pve_encounters.json with its team, profile, bonuses and terrain.
# Co-op mode plays the adventure through tests/support/coop_duel_proxy.gd. CI runs solo only, since
# test_coop_balance.gd covers co-op with drawn opponents.
#   godot --headless --path . -s res://tests/battle/test_pve_balance.gd
#   Options: -- --seeds=N  --seed-base=N (default 7000)  --file=<json path>  --mode=solo|coop|both
#   --only=<id,id,...>  --difficulty=<id>  --generated (random opponents instead of each template)
# Assertions are sanity checks: PveRules.validate accepts the data and every match ends. Missing a
# target from docs/pve_encounters.md only prints WARN, because tuning moves the numbers.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")
const CoopDuelProxy := preload("res://tests/support/coop_duel_proxy.gd")

const DEFAULT_SEEDS := 20
const SEED_BASE := 7000
const PLAYER_TEAM := ["bulbasaur", "charmander", "squirtle"]
const PLAYER_PROFILE := "default"
const LIMIT_PAD := 5.0
# Win-rate targets [low, high], and the lowest rate for a single easy template
const SOLO_TARGETS := {"easy": [0.85, 1.0], "normal": [0.55, 0.70], "hard": [0.25, 0.45]}
const COOP_TARGETS := {"easy": [0.80, 1.0], "normal": [0.50, 0.70], "hard": [0.20, 0.45]}
const EASY_TEMPLATE_MIN := 0.70

var _base: Dictionary = {}
var _coop = null  # CoopDuelProxy, created only for co-op runs
var _seed_base := SEED_BASE  # Override with --seed-base=N to split a run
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
				# A typo would silently become 0 and count another part's seeds twice, so fail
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
			# Co-op draws opponents as the server does, through coop_catalog.pick_encounter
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


# Plays one match. Solo puts the starter team against the template. Co-op takes a server-format
# encounter and follows the proxy: time is the longer first lane plus any deciding duel, hp_left_a
# the summed player HP share in the deciding round, and reason matches room.gd.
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
