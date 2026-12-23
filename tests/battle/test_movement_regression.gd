extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const RoleTactics := preload("res://scripts/battle/role_tactics.gd")

const DT := 1.0 / 30.0

var failures: Array[String] = []


func _initialize() -> void:
	_test_blocked_detour()
	_test_hold_hysteresis_and_step()
	_test_goal_inside_attack_range()
	_test_direct_goal_hysteresis()
	_test_retreat_goal_is_fixed()
	_test_team_battle_motion()
	if failures.is_empty():
		print("PASS test_movement_regression")
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: " + f)
		quit(1)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)


func _sim():
	return BattleSim.new(BattleConfig.load_default(), 7832)


func _test_blocked_detour() -> void:
	var sim = _sim()
	var ai := UnitAI.new()
	var u = sim.get_active_unit("player")
	var blocker = sim.get_active_unit("opponent")
	u.position = Vector2(160, 288)
	blocker.position = u.position + Vector2(u.radius + blocker.radius + UnitAI.BODY_GAP, 0)
	var start: Vector2 = u.position
	for i in 45:
		sim.tick += 1
		ai._steer(sim, u, Vector2.RIGHT, 1.0, INF, DT)
	_check(absf(u.position.y - start.y) > 8.0, "blocked unit takes a side route")
	_check(u.position.distance_to(blocker.position) >= u.radius + blocker.radius - 0.5, "detour does not overlap blocker")


func _test_hold_hysteresis_and_step() -> void:
	var sim = _sim()
	var ai := UnitAI.new()
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	enemy.position = Vector2(240, 220)
	u.position = enemy.position + Vector2(0, 140)
	u.move_style = "melee"
	var melee_id: String = ai._pick_move(sim, u, "melee")
	_check(melee_id != "", "fixture has a melee move")
	if melee_id == "":
		return
	var threshold: float = float(sim.config.move(melee_id).get("range", 0.0)) * 0.8
	u.position = enemy.position + Vector2(0, u.radius + enemy.radius + threshold - 1.0)
	var t := ai._target_info(sim, enemy.id)
	ai._move_to_goal(sim, u, t, DT)
	_check(bool(ai._mem(u)["holding"]), "melee enters hold band")
	u.position.y += 6.0
	ai._move_to_goal(sim, u, t, DT)
	_check(bool(ai._mem(u)["holding"]), "small range change does not restart chase")
	u.position.y += UnitAI.HOLD_HYSTERESIS + 6.0
	ai._move_to_goal(sim, u, t, DT)
	_check(not bool(ai._mem(u)["holding"]), "large range change resumes chase")
	u.move_style = "ranged"
	u.position = enemy.position + Vector2(0, u.radius + enemy.radius + u.preferred_range * 0.9)
	u.action_cooldown = 2.0
	ai._mem(u)["holding"] = false
	ai._move_to_goal(sim, u, t, DT)
	_check(int(ai._mem(u)["step_until"]) > sim.tick, "ranged unit takes a deliberate cooldown step")
	_check(u.state != "idle", "cooldown step is visible as movement")


func _test_retreat_goal_is_fixed() -> void:
	var sim = _sim()
	var ai := UnitAI.new()
	var tactics := RoleTactics.new()
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	u.role = "all_rounder"
	u.hp = maxi(1, int(u.max_hp * 0.1))
	for mid in u.move_ids:
		u.move_cooldowns[mid] = 5.0
	var profile := RoleTactics.profile(sim, u)
	var first: Dictionary = tactics._all_rounder(sim, u, ai, enemy, profile)
	_check(first.has("goal"), "low-health all-rounder starts retreat")
	if not first.has("goal"):
		return
	u.position += Vector2(12, 0)
	sim.tick += 1
	var next: Dictionary = tactics._all_rounder(sim, u, ai, enemy, profile)
	_check(Vector2(next.get("goal", Vector2.ZERO)).distance_to(Vector2(first["goal"])) < 0.01, "retreat goal stays fixed across ticks")


func _test_goal_inside_attack_range() -> void:
	var sim = _sim()
	var ai := UnitAI.new()
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	u.move_style = "ranged"
	u.preferred_range = 500.0
	var shot: String = ai._pick_move(sim, u, "projectile")
	_check(shot != "", "fixture has a projectile move")
	if shot == "":
		return
	var t := ai._target_info(sim, enemy.id)
	ai._decide_goal(sim, u, t)
	var goal: Vector2 = ai._goal_pos(sim, u, t)
	var reach: float = float(sim.config.move(shot).get("range", 0.0))
	_check(goal.distance_to(enemy.position) <= reach - 8.0, "preferred range cannot leave unit outside projectile reach")


func _test_direct_goal_hysteresis() -> void:
	var sim = _sim()
	var ai := UnitAI.new()
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	var t := ai._target_info(sim, enemy.id)
	ai._move_direct(sim, u, t, u.position + Vector2(4, 0), DT)
	_check(bool(ai._mem(u)["direct_holding"]), "direct goal enters arrival band")
	ai._move_direct(sim, u, t, u.position + Vector2(12, 0), DT)
	_check(u.state == "idle", "slightly moving goal does not restart walking")
	ai._move_direct(sim, u, t, u.position + Vector2(30, 0), DT)
	_check(not bool(ai._mem(u)["direct_holding"]), "distant direct goal resumes walking")


func _test_team_battle_motion() -> void:
	var match := {"mode": "2v2", "seats": [
		{"side": "a1", "team": "A", "roster": ["pikachu", "squirtle", "bulbasaur"]},
		{"side": "a2", "team": "A", "roster": ["charmander", "pidgey", "weedle"]},
		{"side": "b1", "team": "B", "roster": ["rattata", "meowth", "diglett"]},
		{"side": "b2", "team": "B", "roster": ["onix", "moltres", "articuno"]},
	]}
	var sim = BattleSim.new(BattleConfig.load_default(), 9345, {}, match)
	var mirror = BattleSim.new(BattleConfig.load_default(), 9345, {}, match)
	for u in sim.units.values():
		u.max_hp = 100000
		u.hp = u.max_hp
	for u in mirror.units.values():
		u.max_hp = 100000
		u.hp = u.max_hp
	var motion: Dictionary = {}
	for i in 30 * 35:
		var before: Dictionary = {}
		for u in sim.all_on_field_units():
			before[u.id] = u.position
		sim.step()
		sim.drain_events()
		mirror.step()
		mirror.drain_events()
		for u in sim.all_on_field_units():
			if before.has(u.id) and u.position.distance_to(before[u.id]) > 0.2:
				motion[u.id] = int(motion.get(u.id, 0)) + 1
	_check(not sim.is_over, "team battle remains active during movement sample")
	_check(motion.size() >= 4, "each side has moving combatants")
	for uid in motion:
		_check(int(motion[uid]) > 15, "%s does not stand still throughout battle" % uid)
	for uid in sim.units:
		_check(sim.units[uid].position == mirror.units[uid].position and sim.units[uid].state == mirror.units[uid].state,
			"%s movement remains deterministic" % uid)
