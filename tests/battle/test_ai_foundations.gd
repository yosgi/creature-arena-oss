extends SceneTree

# Unit AI basics: combo damage, stopping for melee, moves that suit the movement style, shielding
# after hits.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")
const DT := 1.0 / 30.0
var _cfg
var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_cfg = BattleConfig.load_default()
	_test_exeggcute_fires_volley()
	_test_short_melee_reengages()
	_test_movement_follows_current_loadout()
	_test_shield_remembers_direct_hit()
	_test_periodic_and_partner_damage_do_not_spend_main_shield()
	_test_hit_memory_snapshot()
	if _failures.is_empty():
		print("PASS test_ai_foundations: %d checks" % _checks)
		quit(0)
	else:
		for message in _failures:
			printerr("FAIL: ", message)
		quit(1)


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(message)


func _sim(family: String, enemy: String = "charmander", bench: Array = []):
	var roster: Array = [family]
	roster.append_array(bench)
	var sim = BattleSim.new(_cfg, 9345, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": roster},
		{"side": "opponent", "roster": [enemy]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var u = sim.get_active_unit(side)
		u.state = "idle"
		u.position = Vector2(240, 340 if side == "player" else 200)
	sim.drain_events()
	return sim


func _test_exeggcute_fires_volley() -> void:
	var sim = _sim("exeggcute", "magikarp")
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	enemy.speed = 0.0
	enemy.move_ids.clear()
	enemy.hp = 10000
	enemy.max_hp = enemy.hp
	var shots := 0
	var hits := 0
	for i in 30 * 18:
		sim.step()
		for ev in sim.drain_events():
			if ev.get("type") == "projectile_launched" and ev.get("unit_id") == me.id and _cfg.move(str(ev.get("move_id"))).get("kind") == "volley":
				shots += 1
			if ev.get("type") == "damage" and ev.get("source_id") == me.id and _cfg.base_move_id(str(ev.get("move_id"))) == "canon_bullet_seed":
				hits += 1
	_check(me.evolution_stage == 1, "Exeggcute attacks before evolution")
	_check(shots > 0 and hits > 0, "stage-one Exeggcute autonomously fires and lands Bullet Seed (%d shots, %d hits)" % [shots, hits])


func _test_short_melee_reengages() -> void:
	for family in ["eevee", "hitmonchan"]:
		var sim = _sim(family)
		var ai := UnitAI.new()
		var me = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		# Exercise the shared movement layer independently of role-specific retreat decisions.
		me.role = ""
		var mid := ai._pick_move(sim, me, "melee")
		var reach := float(_cfg.move(mid).get("range", 0.0))
		me.position = enemy.position + Vector2(0, me.radius + enemy.radius + reach + 1.0)
		ai._mem(me)["holding"] = true
		ai._mem(me)["hold_target"] = enemy.id
		var before: Vector2 = me.position
		ai._move_to_goal(sim, me, ai._target_info(sim, enemy.id), DT)
		_check(not bool(ai._mem(me)["holding"]), "%s releases its hold when beyond actual melee reach" % family)
		_check(me.position.distance_to(enemy.position) < before.distance_to(enemy.position), "%s closes the short melee gap" % family)
		var attacked := false
		for i in 90:
			sim.tick += 1
			ai.update(sim, me, DT)
			for ev in sim.drain_events():
				if ev.get("type") == "attack_started" and ev.get("unit_id") == me.id:
					attacked = true
		_check(attacked, "%s reaches the stationary target and attacks" % family)


func _test_movement_follows_current_loadout() -> void:
	for family in ["dratini", "jigglypuff", "lapras", "omanyte", "paras", "shellder"]:
		var sim = _sim(family)
		var ai := UnitAI.new()
		var me = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		var declared: String = me.move_style
		_check(ai._movement_style(sim, me) in ["ranged", "support"], "%s uses its ranged loadout for movement" % family)
		me.position = enemy.position + Vector2(0, me.radius + enemy.radius + me.preferred_range * 0.85)
		me.action_cooldown = 0.5
		ai._mem(me)["next_step_tick"] = 99999
		ai._move_to_goal(sim, me, ai._target_info(sim, enemy.id), DT)
		_check(bool(ai._mem(me)["holding"]), "%s can settle at firing distance instead of oscillating" % family)
		_check(me.move_style == declared, "%s retains its declared stance and role" % family)
	var sim = _sim("dratini")
	var ai := UnitAI.new()
	var me = sim.get_active_unit("player")
	sim.evolve_unit(me)
	_check(ai._movement_style(sim, me) == "ranged", "Dragonair remains a ranged combatant")
	sim.evolve_unit(me)
	_check(ai._movement_style(sim, me) == me.move_style and ai._pick_move(sim, me, "melee") != "", "Dragonite switches back to its real melee loadout")
	for family in ["caterpie", "eevee"]:
		sim = _sim(family)
		me = sim.get_active_unit("player")
		_check(ai._movement_style(sim, me) == me.move_style and ai._pick_move(sim, me, "melee") != "", "%s keeps its existing melee behaviour" % family)


func _direct_hit(sim) -> void:
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	sim.tick = 60
	me.hp = maxi(30, roundi(me.max_hp * 0.4))
	for mid in enemy.move_ids:
		if float(_cfg.move(mid).get("power", 0.0)) > 0.0:
			sim.apply_hit(enemy, me, mid)
			break
	enemy.state = "idle"
	sim.projectiles.clear()


func _test_shield_remembers_direct_hit() -> void:
	var sim = _sim("snorlax")
	var ai := TacticsAI.new("player")
	var me = sim.get_active_unit("player")
	_direct_hit(sim)
	sim.drain_events()
	sim.tick += 15
	_check(ai._under_pressure(sim), "shield AI remembers a direct hit after the enemy windup has ended")
	ai.update(sim, 0.5)
	_check(me.has_shield(), "low-health AI actually plays its shield on the next scheduled decision")
	sim.tick += 45
	_check(not ai._under_pressure(sim), "hit memory expires without further pressure")


func _test_periodic_and_partner_damage_do_not_spend_main_shield() -> void:
	var sim = _sim("snorlax", "charmander", ["bulbasaur"])
	var ai := TacticsAI.new("player")
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	sim.tick = 60
	sim._status_damage(me, "poisoned", 3, enemy.id)
	_check(me.last_direct_hit_tick == -1 and not ai._under_pressure(sim), "periodic poison does not trigger direct-hit shield memory")
	sim.apply_hit(me, me, enemy.move_ids[0])
	_check(me.last_direct_hit_tick == -1, "friendly or rejected hits do not count as enemy pressure")
	sim.summon_partner("player", "player_1", 5.0)
	var partner = sim.get_partner_unit("player")
	partner.state = "idle"
	for mid in enemy.move_ids:
		if float(_cfg.move(mid).get("power", 0.0)) > 0.0:
			sim.apply_hit(enemy, partner, mid)
			break
	_check(partner.last_direct_hit_tick == sim.tick and me.last_direct_hit_tick == -1 and not ai._under_pressure(sim), "a hit on the partner does not spend a shield on the unharmed main")
	sim.return_partner("player", "timeout")
	sim.swap_in("player", partner.id, false)
	_check(partner.last_direct_hit_tick == -1, "a new main appearance clears the previous partner hit memory")


func _test_hit_memory_snapshot() -> void:
	var sim = _sim("snorlax")
	_direct_hit(sim)
	var snap: Dictionary = sim.snapshot("player")
	var restored = _sim("snorlax")
	restored.load_snapshot(snap)
	_check(restored.get_active_unit("player").last_direct_hit_tick == sim.tick, "recent-hit memory survives snapshot restore")
	var ai := TacticsAI.new("player")
	_check(ai._under_pressure(restored), "restored AI still sees recent pressure")
	for row in snap["units"].values():
		row.erase("last_direct_hit_tick")
	restored.load_snapshot(snap)
	_check(restored.get_active_unit("player").last_direct_hit_tick == -1, "older snapshots have no invented hit memory")
