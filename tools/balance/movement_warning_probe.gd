extends SceneTree
# Controlled warning geometry comparison, NOT a Pokémon strength/win-rate test.
# Real stage-one move sets/speeds face a synthetic 75px circle at three windups.
# godot --headless --path . -s res://tools/balance/movement_warning_probe.gd -- /tmp/warnings.json
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
func _initialize() -> void:
	var cfg = BC.load_default()
	cfg.data["barrels"]["interval"] = 0.0
	cfg.data["moves"]["probe_ult"] = {"kind": "signature", "power": 40, "type": "normal", "shape": "circle", "radius": 75, "range": 400, "windup": 1.2}
	var rows: Array = []
	for family in ["pikachu", "rattata", "machop", "snorlax", "chansey"]:
		var count := 0
		var hits := 0
		var fleeing := 0
		for seed_value in range(8):
			for windup in [0.9, 1.2, 1.6]:
				cfg.data["moves"]["probe_ult"]["windup"] = windup
				var sim = BS.new(cfg, 8100 + seed_value, {}, {"mode": "1v1", "seats": [
					{"side": "player", "roster": [family]}, {"side": "opponent", "roster": ["charmander"]}]})
				for side in sim.sides:
					sim.set_tactics(side, false)
					var unit = sim.get_active_unit(side)
					unit.state = "idle"
				var u = sim.get_active_unit("player")
				var enemy = sim.get_active_unit("opponent")
				u.position = Vector2(240, 380)
				enemy.position = Vector2(240, 180)
				sim.drain_events()
				sim.start_signature(enemy, "probe_ult", u.position + Vector2((seed_value % 3 - 1) * 25, 0))
				for tick in range(int(ceil(windup * sim.tick_rate)) + 3):
					sim.step()
					if u.state == "retreating":
						fleeing += 1
					for ev in sim.drain_events():
						if ev.get("type") == "signature_resolved":
							count += 1
							if u.id in ev.get("hit_ids", []):
								hits += 1
		rows.append({"family": family, "casts": count, "hits": hits, "flee_ticks": fleeing})
	var args := OS.get_cmdline_user_args()
	var path := args[0] if not args.is_empty() else "/tmp/rumblefield-warnings.json"
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(rows))
	print(JSON.stringify(rows))
	quit()
