extends SceneTree

# Win counts of the default room teams with the default tactics AI on every seat, for scanning seeds
# in parallel processes.
#   godot --headless --path . -s res://tools/balance/probe.gd -- --mode=room1v1 --seeds=60 [--start=1] [--swap]
#   --mode=room1v1|room2v2; --swap exchanges the teams, to tell team strength from seat bias
#   --rosters=a.json replaces room_rosters ({"1v1": {...}, "2v2": {...}})
# Prints "RESULT <label> A=<n> B=<n> draw=<n> mean_time=<s>".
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
	if mode != "room1v1" and mode != "room2v2":
		printerr("probe: unknown --mode=%s (room1v1 | room2v2)" % mode)
		quit(1)
		return
	var n := int(args.get("seeds", "20"))
	var start := int(args.get("start", "1"))
	var swap := args.has("swap")
	var m := "1v1" if mode == "room1v1" else "2v2"
	var tally := {"A": 0, "B": 0, "draw": 0, "time": 0.0, "n": 0}
	for s in range(start, start + n):
		var spec: Dictionary = BattleSim.default_match(_cfg(), m)
		if swap:
			spec = _swapped(spec)
		var sim = BattleSim.new(_cfg(), s, {}, spec)
		for side in sim.sides:
			sim.set_tactics(side, true, "default")
		var limit: float = float(_base["sim"]["match_time_limit"]) + 5.0
		while not sim.is_over and sim.elapsed < limit:
			sim.step()
			sim.drain_events()
		var w := String(sim.get("winner_team")) if sim.get("winner_team") != null else String(sim.winner)
		if not tally.has(w) or w == "time" or w == "n":
			w = "draw"
		tally[w] = int(tally[w]) + 1
		tally["time"] = float(tally["time"]) + sim.elapsed
		tally["n"] = int(tally["n"]) + 1
	print("RESULT %s%s A=%d B=%d draw=%d mean_time=%.1f" % [mode, " swapped" if swap else "", int(tally["A"]), int(tally["B"]), int(tally["draw"]),
		float(tally["time"]) / float(maxi(1, int(tally["n"])))])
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
