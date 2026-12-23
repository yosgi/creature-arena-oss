extends SceneTree

# Read-only trace of one unit, to reproduce a finding of the audit. Prints time, state, role mode,
# distance, cooldowns, speed and key memory every few ticks.
#   perl -e 'alarm 120; exec @ARGV' godot --headless --path . -s res://tools/ai_audit/trace_unit.gd
#   \
#     -- --a=ponyta --b=geodude --stage=max --seed=1 --unit=player_0 --from=0 --to=40 --every=3 <
#     /dev/null
# --a and --b are comma-separated teams, --from and --to are seconds, --every counts ticks,
# --tactics=0 turns off both tactics AIs, --events=1 also prints the unit's events.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")


func _initialize() -> void:
	var o := {"a": "ponyta", "b": "geodude", "stage": "max", "seed": "1", "unit": "player_0", "from": "0", "to": "40", "every": "3",
		"tactics": "1", "events": "1"}
	for a in OS.get_cmdline_user_args():
		var kv := String(a).trim_prefix("--").split("=", true, 1)
		if kv.size() == 2 and o.has(kv[0]):
			o[kv[0]] = kv[1]
	var cfg = BattleConfig.load_default()
	var a: Array = String(o["a"]).split(",", false)
	var b: Array = String(o["b"]).split(",", false)
	var sa := int(cfg.data["creatures"][a[0]]["evolution"]["max_stage"]) if o["stage"] == "max" else 1
	var sb := int(cfg.data["creatures"][b[0]]["evolution"]["max_stage"]) if o["stage"] == "max" else 1
	var sim = BattleSim.new(cfg, int(o["seed"]), {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": a, "start_stage": sa}, {"side": "opponent", "roster": b, "start_stage": sb}]})
	var tac := String(o["tactics"]) != "0"
	sim.set_tactics("player", tac)
	sim.set_tactics("opponent", tac)
	var uid := String(o["unit"])
	var every := maxi(1, int(o["every"]))
	var t_from := float(o["from"])
	var t_to := float(o["to"])
	while not sim.is_over and sim.elapsed < t_to:
		sim.step()
		var evs: Array = sim.drain_events()
		if sim.elapsed < t_from:
			continue
		var u = sim.units.get(uid)
		if u == null:
			continue
		if String(o["events"]) == "1":
			for ev in evs:
				var tp := String(ev.get("type", ""))
				if tp in ["ai_state_changed", "damage", "projectile_launched", "projectile_ended", "card_drawn", "pokeballs_changed"]:
					continue
				if String(ev.get("unit_id", "")) == uid or String(ev.get("source_id", "")) == uid or String(ev.get("in_id", "")) == uid \
						or String(ev.get("out_id", "")) == uid or tp in ["card_played", "unit_fainted"]:
					print("    ev %6.2f %s %s" % [sim.elapsed, tp, _brief(ev)])
		if int(sim.tick) % every != 0 or not u.is_on_field():
			continue
		var t = sim.units.get(u.target_id)
		var edge := -1.0
		if t != null:
			edge = u.position.distance_to(t.position) - u.radius - t.radius
		var cds := []
		for mid in u.move_ids:
			cds.append("%s=%.2f" % [String(mid).get_slice("@", 0).trim_prefix("canon_"), float(u.move_cooldowns.get(mid, 0.0))])
		var mem: Dictionary = sim._unit_ai._memory.get(u.id, {})
		print("%6.2f %-11s mode=%-14s tgt=%-11s edge=%6.1f act_cd=%.2f %s spd=x%.2f v=%5.1f hp=%.2f chase=%.2f press=%s hold=%s st=%s" % [
			sim.elapsed, u.state, sim._unit_ai.roles.mode_of(u), u.target_id, edge, u.action_cooldown, " ".join(cds),
			sim.stat_mult(u, "speed"), u.velocity.length(), u.hp_ratio(), float(mem.get("chase_time", 0.0)), str(mem.get("pressing", false)),
			str(mem.get("holding", false)), ",".join(u.statuses.keys())])
	print("end t=%.2f winner=%s" % [sim.elapsed, sim.winner])
	quit()


func _brief(ev: Dictionary) -> String:
	var parts := []
	for k in ["unit_id", "move_id", "kind", "status", "target_id", "def_id", "side", "stacks", "amount", "decision", "in_id", "out_id"]:
		if ev.has(k):
			parts.append("%s=%s" % [k, str(ev[k])])
	return " ".join(parts)
