extends SceneTree
# Breaks down one family's 1v1 matches against a group of opponents, starting from stage 1.
#   TL_FAMS=drowzee,tentacool godot --headless --path . -s res://tools/balance/trace_line.gd
# Environment: TL_FAMS, TL_OPPS, TL_SEEDS (per seat), TL_START_STAGE=max for final forms.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

const DEFAULT_OPPS := "charmander,squirtle,bulbasaur,pikachu,machop,geodude,nidoran-m,poliwag,psyduck,rattata"
const CONTROL := ["sleep", "paralysis", "stun"]


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var opps: Array = (OS.get_environment("TL_OPPS") if OS.get_environment("TL_OPPS") != "" else DEFAULT_OPPS).split(",")
	var seeds := maxi(1, int(OS.get_environment("TL_SEEDS")) if OS.get_environment("TL_SEEDS") != "" else 1)
	for fam in OS.get_environment("TL_FAMS").split(","):
		_trace(cfg, fam, opps, seeds)
	quit()


func _trace(cfg, fam: String, opps: Array, seeds: int) -> void:
	var dealt := {}
	var taken := 0
	var healed := 0
	var ctrl_ticks := 0
	var states := {}
	var casts := {}
	var wins := 0
	var games := 0
	var secs := 0.0
	var ticks := 0
	var evolutions := 0
	var peak_stage_total := 0
	var opening_stage := OS.get_environment("TL_START_STAGE")
	for opp in opps:
		if opp == fam:
			continue
		for s in seeds:
			for flip in 2:
				var a: String = fam if flip == 0 else opp
				var b: String = opp if flip == 0 else fam
				var side := "player" if flip == 0 else "opponent"
				var a_stage := int(cfg.data["creatures"][a]["evolution"]["max_stage"]) if opening_stage == "max" else 1
				var b_stage := int(cfg.data["creatures"][b]["evolution"]["max_stage"]) if opening_stage == "max" else 1
				var m := {"mode": "1v1", "seats": [
					{"side": "player", "roster": [a], "start_stage": a_stage},
					{"side": "opponent", "roster": [b], "start_stage": b_stage}]}
				var sim = BattleSim.new(cfg, 9100 + s * 101 + flip, {}, m)
				sim.set_tactics("player", true)
				sim.set_tactics("opponent", true)
				var me = sim.get_active_unit(side)
				var peak_stage: int = me.evolution_stage
				var other_side := "opponent" if side == "player" else "player"
				var time_cap: float = cfg.get_float("sim", "match_time_limit", 480.0) + 1.0
				while not sim.is_over and sim.elapsed < time_cap:
					sim.step()
					ticks += 1
					states[me.state] = int(states.get(me.state, 0)) + 1
					var en = sim.get_active_unit(other_side)
					if en != null:
						for c in CONTROL:
							if en.has_status(c):
								ctrl_ticks += 1
								break
					for ev in sim.drain_events():
						var t := String(ev["type"])
						if t == "evolved" and String(ev.get("side", "")) == side:
							evolutions += 1
							peak_stage = maxi(peak_stage, int(ev.get("stage", 1)))
						if t == "damage":
							if String(ev.get("source_id", "")) == me.id:
								var mid := String(ev.get("move_id", "")) if String(ev.get("move_id", "")) != "" else "(dot:" + String(ev.get("status", "")) + ")"
								dealt[mid] = int(dealt.get(mid, 0)) + int(ev["amount"])
							elif String(ev.get("target_id", "")) == me.id:
								taken += int(ev["amount"])
						elif t == "heal" and String(ev.get("unit_id", ev.get("target_id", ""))) == me.id:
							healed += int(ev.get("amount", 0))
						elif t in ["attack_started", "skill_used"] and String(ev.get("unit_id", "")) == me.id:
							var k := String(ev.get("move_id", ""))
							casts[k] = int(casts.get(k, 0)) + 1
				games += 1
				peak_stage_total += peak_stage
				secs += sim.elapsed
				if sim.winner == side:
					wins += 1
	var total := 0
	for k in dealt:
		total += int(dealt[k])
	print("TL %s (start %s): win %d/%d, avg %.0fs, evolutions %d, avg peak stage %.2f, dealt %d (%.1f/s), taken %d (%.1f/s), healed %d (%.1f/s), enemy controlled %.0f%%" % [
		fam, "max" if opening_stage == "max" else "1", wins, games, secs / games, evolutions, float(peak_stage_total) / games,
		total, total / secs, taken, taken / secs, healed, healed / secs, 100.0 * ctrl_ticks / maxf(1.0, ticks)])
	if OS.get_environment("TL_JSON") != "":
		var ident := 0
		for k in dealt:
			if String(k).begins_with("identity:"):
				ident += int(dealt[k])
		var share := {}
		for k in states:
			share[k] = float(states[k]) / maxf(1.0, ticks)
		print("TLJSON " + JSON.stringify({"fam": fam, "start_stage": "max" if opening_stage == "max" else "1", "win": float(wins) / games,
			"secs": secs / games, "evolutions": evolutions, "peak_stage_avg": float(peak_stage_total) / games, "dealt_ps": total / secs, "taken_ps": taken / secs,
			"healed_ps": healed / secs, "control": float(ctrl_ticks) / maxf(1.0, ticks), "identity_share": float(ident) / maxf(1.0, total), "states": share}))
		return
	var keys := dealt.keys()
	keys.sort_custom(func(x, y): return int(dealt[x]) > int(dealt[y]))
	for k in keys:
		print("TL   dmg %-34s %6d  casts %d" % [k, int(dealt[k]), int(casts.get(k, 0))])
	for k in casts:
		if not dealt.has(k):
			print("TL   cast %-33s %d" % [k, int(casts[k])])
	var st := ""
	for k in states:
		st += "%s %.0f%%  " % [k, 100.0 * int(states[k]) / maxf(1.0, ticks)]
	print("TL   states: ", st)
