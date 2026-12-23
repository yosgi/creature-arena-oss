extends SceneTree

# Four active units under poison, regeneration, and grass terrain at once.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 2301, {}, BattleSim.default_match(cfg, "2v2"))
	if sim.sides.size() != 4:
		printerr("periodic feedback: invalid 2v2 match")
		quit(1)
		return
	sim.set_terrain("grass", "a1")
	for side in sim.sides:
		var unit = sim.get_active_unit(side)
		unit.max_hp = 1000
		unit.hp = 500
		unit.state = "idle"
		sim.apply_status(unit, "poisoned", 4.0, "b1_0")
		sim.apply_status(unit, "regen", 4.0, "a1_0")
	# A duration refresh is a state update, not a new on-screen application.
	sim.apply_status(sim.get_active_unit(sim.sides[0]), "regen", 4.0, "a1_0")
	var refresh := false
	for ev in sim.drain_events():
		if str(ev.get("type", "")) == "status_applied" and bool(ev.get("refreshed", false)):
			refresh = true
	var heals := 0
	var damage := 0
	for i in 90:
		sim.elapsed += sim.tick_delta
		sim._tick_statuses()
		sim._apply_terrain_heal()
		for ev in sim.drain_events():
			if str(ev.get("type", "")) == "heal":
				if not bool(ev.get("periodic", false)):
					printerr("periodic feedback: untagged heal")
					quit(1)
					return
				heals += 1
			elif str(ev.get("type", "")) == "damage":
				if not bool(ev.get("periodic", false)):
					printerr("periodic feedback: untagged damage")
					quit(1)
					return
				damage += 1
	var owner = sim.get_active_unit("a1")
	sim.identity._pulse(sim, {"position": owner.position, "radius": 2000.0, "move_id": "", "partner": false,
		"affects": "ally", "heal_pct": 0.01, "status": ""}, owner)
	sim.identity._pulse(sim, {"position": owner.position, "radius": 2000.0, "move_id": "", "partner": false,
		"affects": "enemy", "power": 0.0, "dot_pct": 0.01, "status": ""}, owner)
	var zone_heal := false
	var zone_damage := false
	for ev in sim.drain_events():
		if str(ev.get("type", "")) == "heal":
			zone_heal = zone_heal or bool(ev.get("periodic", false))
		elif str(ev.get("type", "")) == "damage":
			zone_damage = zone_damage or bool(ev.get("periodic", false))
	if not refresh or heals == 0 or damage == 0 or not zone_heal or not zone_damage:
		printerr("periodic feedback: missing expected events: refresh=%s heal=%d damage=%d zone_heal=%s zone_damage=%s" % [refresh, heals, damage, zone_heal, zone_damage])
		quit(1)
		return
	print("PASS test_periodic_feedback: 2v2 poison + regen + grass; %d heal and %d damage ticks" % [heals, damage])
	quit(0)
