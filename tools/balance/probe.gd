extends SceneTree

# 数值调参探针（不进总控，不随导出）：所有席位都由战术 AI 代打，只统计胜负，便于多进程并行扫种子。
#   godot --headless --path . -s res://tools/balance/probe.gd -- --mode=room1v1 --seeds=60 [--start=1] [--swap]
#   --mode=room1v1 | room2v2：默认 room_rosters，四个 / 两个席位都用 default 画像；--swap 交换 A / B 阵容（排除席位偏差）
#   --mode=solo  [--stages=stage_01,stage_02]：初始三只（default 画像）对关卡阵容（关卡画像 / tactics_enabled），与单人关卡一致
#   --mode=coop  [--stages=...]：两个真人席位都用初始三只、default 画像代打，对关卡 coop_enemy_teams / coop_profiles
#   --rosters=a.json：覆盖 room_rosters（{"1v1": {...}, "2v2": {...}}，用于比较候选阵容）
#   --stage-patch=b.json：按关卡 id 覆盖关卡字段（{"stage_08": {"coop_enemy_teams": [...], "coop_profiles": [...]}}）
# 输出：每组一行 "RESULT <label> A=<n> B=<n> draw=<n> mean_time=<s>"。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var _base: Dictionary = {}


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var s := String(a).trim_prefix("--")
		var eq := s.find("=")
		if eq < 0:
			args[s] = "1"
		else:
			args[s.substr(0, eq)] = s.substr(eq + 1)
	_base = BattleConfig.load_default().data
	if args.has("rosters"):
		var rr: Variant = JSON.parse_string(FileAccess.get_file_as_string(String(args["rosters"])))
		if rr is Dictionary:
			_base["room_rosters"] = rr
	var mode := String(args.get("mode", "room1v1"))
	var n := int(args.get("seeds", "20"))
	var start := int(args.get("start", "1"))
	var swap := args.has("swap")
	var stages_doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npc_stages.json"))
	var starters: Array = stages_doc.get("starter_families", ["bulbasaur", "charmander", "squirtle"])
	var only: Array = String(args.get("stages", "")).split(",", false)
	if args.has("stage-patch"):
		var patch: Variant = JSON.parse_string(FileAccess.get_file_as_string(String(args["stage-patch"])))
		if patch is Dictionary:
			for st in stages_doc.get("stages", []):
				var over: Variant = (patch as Dictionary).get(String(st["id"]), null)
				if over is Dictionary:
					(st as Dictionary).merge(over, true)
	match mode:
		"room1v1", "room2v2":
			var m := "1v1" if mode == "room1v1" else "2v2"
			var tally := _new_tally()
			for s in range(start, start + n):
				var spec: Dictionary = BattleSim.default_match(_cfg(), m)
				if swap:
					spec = _swapped(spec)
				var sim = BattleSim.new(_cfg(), s, {}, spec)
				for side in sim.sides:
					sim.set_tactics(side, true, "default")
				_add(tally, _run(sim))
			_print("%s%s" % [mode, " swapped" if swap else ""], tally)
		"solo", "coop":
			for st in stages_doc.get("stages", []):
				var sd: Dictionary = st
				if not only.is_empty() and not only.has(String(sd["id"])):
					continue
				var tally := _new_tally()
				for s in range(start, start + n):
					var sim
					if mode == "solo":
						sim = BattleSim.new(_cfg(), s, {}, {"mode": "1v1", "seats": [
							{"side": "player", "team": "A", "roster": starters.duplicate()},
							{"side": "opponent", "team": "B", "roster": (sd.get("team", []) as Array).duplicate()}]})
						sim.set_tactics("player", true, "default")
						sim.set_tactics("opponent", bool(sd.get("tactics_enabled", true)), String(sd.get("tactics_profile", "default")))
					else:
						var coop: Dictionary = BattleSim.coop_match(sd, starters, starters)
						sim = BattleSim.new(_cfg(), 900 + s, {}, coop["match"])
						sim.apply_coop(coop)
						sim.set_tactics("a1", true, "default")
						sim.set_tactics("a2", true, "default")
					_add(tally, _run(sim))
				_print("%s %s%s" % [mode, String(sd["id"]), (" " + String(args["tag"])) if args.has("tag") else ""], tally)
	quit(0)


func _cfg():
	return BattleConfig.from_dict(_base.duplicate(true))


func _swapped(spec: Dictionary) -> Dictionary:
	var by_side := {}
	for seat in spec["seats"]:
		by_side[String(seat["side"])] = seat["roster"]
	var pair := {"player": "opponent", "opponent": "player", "a1": "b1", "b1": "a1", "a2": "b2", "b2": "a2"}
	var seats: Array = []
	for seat in spec["seats"]:
		seats.append({"side": seat["side"], "team": seat["team"], "roster": by_side[pair[String(seat["side"])]]})
	return {"mode": spec["mode"], "seats": seats}


func _run(sim) -> Dictionary:
	var limit: float = float(_base["sim"]["match_time_limit"]) + 5.0
	while not sim.is_over and sim.elapsed < limit:
		sim.step()
		sim.drain_events()
	var wt := String(sim.get("winner_team")) if sim.get("winner_team") != null else String(sim.winner)
	return {"winner": wt if wt != "" else "draw", "time": sim.elapsed}


func _new_tally() -> Dictionary:
	return {"A": 0, "B": 0, "draw": 0, "time": 0.0, "n": 0}


func _add(t: Dictionary, r: Dictionary) -> void:
	var w := String(r["winner"])
	if not t.has(w):
		w = "draw"
	t[w] = int(t[w]) + 1
	t["time"] = float(t["time"]) + float(r["time"])
	t["n"] = int(t["n"]) + 1


func _print(label: String, t: Dictionary) -> void:
	print("RESULT %s A=%d B=%d draw=%d mean_time=%.1f" % [label, int(t["A"]), int(t["B"]), int(t["draw"]), float(t["time"]) / float(maxi(1, int(t["n"])))])
