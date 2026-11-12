extends SceneTree
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const AI := preload("res://scripts/battle/unit_ai.gd")
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	var cfg = BC.load_default()
	for spec in [["short", "melee", 12.0, 18.0, 0.3], ["long", "melee", 14.0, 60.0, 0.3], ["shot", "projectile", 16.0, 280.0, 0.25], ["slow", "projectile", 80.0, 280.0, 1.5], ["fast", "projectile", 35.0, 280.0, 0.1]]:
		cfg.data.moves[spec[0]] = {"kind": spec[1], "power": spec[2], "range": spec[3], "windup": spec[4], "cooldown": 4.0, "projectile_speed": 400.0, "type": "normal"}
	cfg.data.moves["water"] = cfg.data.moves.shot.duplicate()
	cfg.data.moves.water.type = "water"
	cfg.data.moves["control"] = cfg.data.moves.shot.duplicate()
	cfg.data.moves.control.status = "slow"
	cfg.data.moves.control.duration = 2.0
	var sim = BS.new(cfg, 9377, {}, {"mode": "1v1", "seats": [{"side": "player", "roster": ["eevee"]}, {"side": "opponent", "roster": ["rattata"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
	var u = sim.get_active_unit("player")
	var e = sim.get_active_unit("opponent")
	u.state = "idle"
	e.state = "idle"
	u.position = Vector2(240, 350)
	e.position = Vector2(240, 350 - u.radius - e.radius - 10)
	var ai := AI.new()
	u.move_ids.assign(["short", "long"])
	u.move_cooldowns = {"short": 2.0, "long": 0.0}
	var target: Dictionary = ai._target_info(sim, e.id)
	_check(ai._pick_move(sim, u, "melee") == "long", "structural range planning sees a later ready move")
	_check(ai._attack_choice(sim, u, target) == "long", "cooling first move does not block ready second move")
	u.move_cooldowns.short = 0.0
	e.position.y -= 24
	target = ai._target_info(sim, e.id)
	_check(ai._attack_choice(sim, u, target) == "long", "short ready move does not block reachable longer move")
	u.move_ids.assign(["shot", "water"])
	e.type = "ghost"
	e.secondary_type = ""
	target = ai._target_info(sim, e.id)
	_check(ai._attack_choice(sim, u, target) == "water", "avoids immune move when another reachable damage type works")
	e.type = "normal"
	u.move_ids.assign(["slow", "fast"])
	e.hp = 1
	_check(ai._attack_choice(sim, u, target) == "fast", "a quicker conservative finisher wins over a larger slow hit")
	e.hp = e.max_hp
	u.move_ids.assign(["shot", "control"])
	_check(ai._attack_choice(sim, u, target) == "control", "useful control can distinguish otherwise equal damage moves")
	sim.apply_status(e, "slow", 3.0, u.id)
	_check(ai._attack_choice(sim, u, target) == "shot", "duplicate status does not get an extra preference")
	var rng_state: int = sim.rng.state
	for i in 20:
		ai._attack_choice(sim, u, target)
	_check(sim.rng.state == rng_state, "choice does not consume random damage/AI rolls")
	u.move_ids.assign(["short", "shot"])
	u.move_style = "ranged"
	ai._mem(u).pressing = true
	e.position = u.position + Vector2(0, -180)
	target = ai._target_info(sim, e.id)
	_check(ai._try_attack(sim, u, target) and u.current_move_id == "shot", "pressing does not suppress a ready in-range projectile")
	u.state = "idle"
	u.action_cooldown = 0.0
	u.move_cooldowns.shot = 0.0
	u.role = "attacker"
	u.hp = u.max_hp
	e.move_ids.assign(["short"])
	var intent := {"mode": "kite_step", "hold_fire": true}
	_check(ai._can_fire_before_reposition(sim, u, target, intent), "safe optional reposition can wait for one shot")
	e.position = u.position + Vector2(0, -u.radius - e.radius - 15)
	target = ai._target_info(sim, e.id)
	_check(not ai._can_fire_before_reposition(sim, u, target, intent), "contact danger keeps retreat priority")
	e.position = u.position + Vector2(0, -180)
	target = ai._target_info(sim, e.id)
	e.state = "attacking"
	_check(not ai._can_fire_before_reposition(sim, u, target, intent), "active enemy windup keeps retreat priority")
	e.state = "idle"
	u.hp = 1
	_check(not ai._can_fire_before_reposition(sim, u, target, intent), "low health does not cancel retreat")
	_check(not ai._can_fire_before_reposition(sim, u, target, {"mode": "disengage"}), "other tactical retreat modes remain intact")
	u.hp = u.max_hp
	u.action_cooldown = 1.0
	sim.drain_events()
	ai._think(sim, u, sim.tick_delta)
	var attacks := 0
	for ev in sim.drain_events():
		if ev.type == "attack_started": attacks += 1
	_check(attacks == 0, "normal global action interval is preserved")
	_test_actual_eevee()
	if failures.is_empty():
		print("PASS test_combat_choices: %d checks" % checks)
		quit(0)
	else:
		for message in failures: printerr("FAIL: ", message)
		quit(1)

func _check(value: bool, label: String) -> void:
	checks += 1
	if not value: failures.append(label)


func _test_actual_eevee() -> void:
	var cfg = BC.load_default()
	var sim = BS.new(cfg, 9488, {}, {"mode": "1v1", "seats": [{"side": "player", "roster": ["eevee"]}, {"side": "opponent", "roster": ["rattata"]}]})
	for side in sim.sides: sim.set_tactics(side, false)
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	me.position = Vector2(240, 300)
	enemy.position = me.position + Vector2(0, me.radius + enemy.radius + 8)
	enemy.speed = 0.0
	enemy.move_ids.clear()
	enemy.hp = 10000
	enemy.max_hp = 10000
	var query := AI.new()
	sim.identity.counter_change(sim, me, "adapt", 1, true)
	var identity_before: Dictionary = me.identity_state.duplicate(true)
	var rng_before: int = sim.rng.state
	query._attack_choice(sim, me, query._target_info(sim, enemy.id))
	_check(me.identity_state == identity_before and sim.rng.state == rng_before, "conditional combo scoring neither spends counters/ICDs nor consumes RNG")
	sim.identity.counter_change(sim, me, "adapt", 0, true)
	var moves := {}
	for i in 30 * 18:
		sim.step()
		for ev in sim.drain_events():
			if ev.type == "damage" and ev.source_id == me.id:
				moves[cfg.base_move_id(str(ev.move_id))] = true
	_check(me.evolution_stage == 1, "real Eevee test starts and stays at stage one")
	_check(moves.has("canon_quick_attack") and moves.has("canon_bite"), "real stage-one Eevee actually uses and hits with both Quick Attack and Bite")
