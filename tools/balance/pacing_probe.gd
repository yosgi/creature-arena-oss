extends SceneTree

# Compare action cadence without editing combat data.
# godot --headless --path . -s res://tools/balance/pacing_probe.gd
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

func _initialize() -> void:
	var base: Dictionary = BattleConfig.load_default().data
	const SEEDS := 12
	for candidate in [[2.35, 1.25], [2.25, 1.25]]:
		var interval: float = candidate[0]
		var basic_mult: float = candidate[1]
		for mode in ["1v1", "2v2"]:
			var starts := 0
			var battle_time := 0.0
			var timeouts := 0
			var gaps: Array[float] = []
			for seed in range(1, SEEDS + 1):
				var data: Dictionary = base.duplicate(true)
				data["combat"]["action_start_interval"] = interval
				data["combat"]["basic_attack_damage_mult"] = basic_mult
				var cfg = BattleConfig.from_dict(data)
				var sim = BattleSim.new(cfg, seed, {}, BattleSim.default_match(cfg, mode))
				for side in sim.sides:
					sim.set_tactics(side, true, "default")
				var last_start := {}
				while not sim.is_over and sim.elapsed < 485.0:
					sim.step()
					for ev in sim.drain_events():
						if str(ev.get("type", "")) != "attack_started":
							continue
						starts += 1
						var uid := str(ev.get("unit_id", ""))
						if last_start.has(uid):
							gaps.append(float(ev.get("time", sim.elapsed)) - float(last_start[uid]))
						last_start[uid] = float(ev.get("time", sim.elapsed))
				battle_time += sim.elapsed
				if sim.end_reason == "time_limit":
					timeouts += 1
			gaps.sort()
			var median_gap := gaps[gaps.size() / 2] if not gaps.is_empty() else 0.0
			print("PACE %.2f basic=%.2f %s mean_time=%.1f starts_per_unit_min=%.1f median_gap=%.2f timeouts=%d/%d" % [
				interval, basic_mult, mode, battle_time / float(SEEDS), float(starts) * 60.0 / maxf(1.0, battle_time * (2.0 if mode == "1v1" else 4.0)),
				median_gap, timeouts, SEEDS])
	quit()
