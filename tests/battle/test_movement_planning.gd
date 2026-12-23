extends SceneTree

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const UA := preload("res://scripts/battle/unit_ai.gd")
const MP := preload("res://scripts/battle/movement_planner.gd")
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	_test_perception()
	_test_escape_routes()
	_test_unreachable_escape_keeps_attack()
	_test_intercept()
	_test_guard_lane()
	_test_seeded_replay()
	if failures.is_empty():
		print("PASS test_movement_planning: %d checks" % checks)
		quit(0)
	else:
		for message in failures:
			printerr("FAIL: ", message)
		quit(1)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func duel(seed_value: int = 9100):
	var cfg = BC.load_default()
	cfg.data["barrels"]["interval"] = 0.0
	cfg.data["moves"]["test_warning"] = {"kind": "signature", "power": 40, "type": "normal"}
	var sim = BS.new(cfg, seed_value, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["machop"]}, {"side": "opponent", "roster": ["squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var u = sim.get_active_unit(side)
		u.state = "idle"
		u.position = Vector2(240, 400 if side == "player" else 200)
	sim.drain_events()
	return sim

func warning(sim, id: String, center: Vector2, radius: float, left: float) -> Dictionary:
	return {"id": id, "unit_id": "opponent_0", "side": "opponent", "move_id": "test_warning",
		"shape": "circle", "center": center, "radius": radius, "time_left": left}

func notice(ai, u, id: String) -> void:
	ai._mem(u)["seen"][id] = {"react": true, "at_tick": 0, "sign": 1.0}

func _test_perception() -> void:
	var sim = duel()
	var u = sim.get_active_unit("player")
	var ai := UA.new()
	var tele := warning(sim, "slow", u.position, 70, 1.0)
	sim.telegraphs = [tele]
	u.role = "speedster"
	var agile := MP.profile(u)
	u.role = "defender"
	var heavy := MP.profile(u)
	check(float(agile.react_max) < float(heavy.react_max), "agile and defensive roles have different warning response windows")
	check(float(heavy.notice) < float(agile.notice) and float(agile.notice) < 1.0, "warning reactions are no longer guaranteed for every role")
	ai._mem(u)["seen"]["slow"] = {"react": true, "at_tick": 20, "sign": 1.0}
	check(not ai._goal_in_telegraph(sim, u, u.position) and ai._zone_threat(sim, u) == null, "standing and destination checks both respect the reaction delay")
	sim.tick = 20
	check(ai._goal_in_telegraph(sim, u, u.position) and ai._zone_threat(sim, u) != null, "warning becomes actionable after the delay")
	ai._mem(u)["seen"]["slow"]["react"] = false
	check(not ai._goal_in_telegraph(sim, u, u.position), "a missed warning is not secretly avoided by the destination picker")
	var rng_state: int = sim.rng.state
	for i in 12:
		ai._noticed_zone(sim, u, tele)
	check(sim.rng.state == rng_state, "existing warning reactions are not rerolled per tick")
	sim.telegraphs = [warning(sim, "later", u.position, 50, 1.0), warning(sim, "soon", u.position, 50, 0.4)]
	notice(ai, u, "later")
	notice(ai, u, "soon")
	check(ai._zone_threat(sim, u)["id"] == "soon", "most imminent overlapping warning wins regardless of array order")
	ai._mem(u)["zone_plan"] = {"id": "gone", "until": 999}
	ai._forget_stale(sim, u)
	check((ai._mem(u)["zone_plan"] as Dictionary).is_empty() and not ai._mem(u)["seen"].has("slow"), "expired warnings and plans are removed")
	var friendly := warning(sim, "friendly", u.position, 90, 0.2)
	friendly["side"] = "player"
	sim.telegraphs = [friendly]
	check(ai._zone_threat(sim, u) == null, "allied warnings do not trigger escape")

func _test_escape_routes() -> void:
	var sim = duel()
	var u = sim.get_active_unit("player")
	u.speed = 125.0
	var primary := warning(sim, "center", u.position, 45, 1.0)
	var trap := warning(sim, "right", u.position + Vector2(65, 0), 65, 0.75)
	sim.telegraphs = [primary, trap]
	var ai := UA.new()
	notice(ai, u, "center")
	notice(ai, u, "right")
	var plan := MP.escape_plan(sim, u, primary, ai._mem(u)["seen"], Vector2.RIGHT)
	check(bool(plan.evade) and float(plan.move_cost) < float(plan.stay_cost), "reachable escape lowers combined threat cost")
	check(sim.telegraph_depth(primary, plan.goal, u.radius) <= 0.0 and sim.telegraph_depth(trap, plan.goal, u.radius) <= 0.0, "escape clears both warnings instead of entering the second")
	check(Vector2(plan.goal).x <= u.position.x + 1.0, "danger on the right beats the previous rightward heading preference")
	var danger := MP.hazards(sim, u, ai._mem(u)["seen"])
	var shot := {"side": "opponent", "position": u.position + Vector2(-80, 0), "velocity": Vector2(180, 0), "travel_left": 200.0}
	sim.projectiles = [shot]
	var with_shot := MP.hazards(sim, u, ai._mem(u)["seen"])
	check(MP.path_cost(sim, u, u.position, 1.0, with_shot) > MP.path_cost(sim, u, u.position, 1.0, danger), "projectile crossings contribute to the same route evaluation")
	sim.projectiles.clear()
	ai._flee_zone(sim, u, primary, sim.tick_delta)
	var cached_goal: Vector2 = ai._mem(u)["zone_plan"]["goal"]
	sim.tick += 1
	ai._flee_zone(sim, u, primary, sim.tick_delta)
	check(Vector2(ai._mem(u)["zone_plan"]["goal"]) == cached_goal, "escape goal is committed for several ticks")
	u.position = Vector2(u.radius + 4, 400)
	primary = warning(sim, "wall", u.position, 45, 1.0)
	sim.telegraphs = [primary]
	notice(ai, u, "wall")
	plan = MP.escape_plan(sim, u, primary, ai._mem(u)["seen"], Vector2.LEFT)
	check(bool(plan.evade) and Vector2(plan.goal).x >= u.radius, "wall-clamped escape chooses a reachable alternative")
	u.role = "defender"
	u.hp = 2000
	u.max_hp = 2000 # Isolate the light-hit decision, not a balance fixture.
	u.shield_time_left = 2.0
	u.shield_reduction = 0.4
	plan = MP.escape_plan(sim, u, primary, ai._mem(u)["seen"], Vector2.ZERO)
	check(not bool(plan.evade), "shielded healthy defender holds its line through a light warning")
	for i in 12:
		var id := "extra_%d" % i
		sim.telegraphs.append(warning(sim, id, Vector2(450, 100), 10, 0.1))
		notice(ai, u, id)
	var bounded := MP.hazards(sim, u, ai._mem(u)["seen"], "wall")
	check(bounded.zones.size() <= MP.MAX_ZONES and bounded.zones[0].tele.id == "wall", "bounded planning keeps the warning currently covering the unit")

func _test_unreachable_escape_keeps_attack() -> void:
	var sim = duel()
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	u.move_ids.assign(["tackle"])
	u.position = enemy.position + Vector2(0, u.radius + enemy.radius + 10)
	var tele := warning(sim, "huge", u.position, 400, 0.10)
	sim.telegraphs = [tele]
	var ai := UA.new()
	notice(ai, u, "huge")
	var plan := MP.escape_plan(sim, u, tele, ai._mem(u)["seen"], Vector2.ZERO)
	check(not bool(plan.evade), "physically impossible escape does not promise a safe route")
	ai._think(sim, u, sim.tick_delta)
	check(u.state == "attacking" and u.current_move_id == "tackle", "unavoidable warning does not suppress a legal contact attack")
	u.state = "idle"
	u.current_move_id = ""
	u.action_cooldown = 0.0
	u.move_cooldowns["tackle"] = 0.0
	u.role = "speedster"
	u.hp = 1
	ai.roles._m(u)["mode"] = "disengage"
	ai.roles._m(u)["disengage_until"] = sim.tick + 60
	ai._think(sim, u, sim.tick_delta)
	check(u.state == "attacking", "hopeless escape also releases retreat hold-fire for a last available attack")

func _test_intercept() -> void:
	var sim = duel()
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	u.position = Vector2(170, 420)
	enemy.position = Vector2(240, 240)
	enemy.velocity = Vector2(70, 0)
	var ai := UA.new()
	var predicted := ai._pursuit_point(sim, u, enemy)
	check(predicted.x > enemy.position.x + 5.0, "melee intercept leads a lateral moving target")
	check(predicted.distance_to(enemy.position) <= MP.MAX_LEAD_PX, "prediction has a strict displacement cap")
	enemy.velocity = Vector2(-70, 0)
	check(ai._pursuit_point(sim, u, enemy) == predicted, "small prediction interval prevents frame-by-frame chase flips")
	sim.tick += 10
	check(ai._pursuit_point(sim, u, enemy).x < enemy.position.x, "target reversal is picked up after a bounded interval")
	var barrier := warning(sim, "route", u.position.lerp(enemy.position, 0.5), 15, 0.8)
	sim.telegraphs = [barrier]
	notice(ai, u, "route")
	sim.tick += 10
	check(ai._pursuit_point(sim, u, enemy) == enemy.position, "interception falls back when its cut-across route crosses a noticed warning")
	sim.telegraphs.clear()
	enemy.state = "channeling"
	check(MP.observed_position(sim, enemy, 0.8) == enemy.position, "stationary cast does not inherit stale movement velocity")
	enemy.state = "idle"
	u.position = enemy.position + Vector2(0, u.radius + enemy.radius + 5)
	check(ai._pursuit_point(sim, u, enemy) == enemy.position, "available melee contact takes priority over interception")
	u.move_ids.assign(["tackle"])
	ai._think(sim, u, sim.tick_delta)
	check(u.state == "attacking", "contact unit attacks rather than chasing an imaginary future target")
	enemy.position = Vector2(470, 240)
	enemy.velocity = Vector2(300, 0)
	var edge := MP.observed_position(sim, enemy, 5.0)
	check(edge.x <= sim.arena.size.x - enemy.radius, "predicted position respects map bounds")

func _test_guard_lane() -> void:
	var cfg = BC.load_default()
	var sim = BS.new(cfg, 801, {}, {"mode": "2v2", "seats": [
		{"side": "a1", "team": "A", "roster": ["snorlax"]}, {"side": "a2", "team": "A", "roster": ["pikachu"]},
		{"side": "b1", "team": "B", "roster": ["machop"]}, {"side": "b2", "team": "B", "roster": ["squirtle"]}]})
	var u = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var enemy = sim.get_active_unit("b1")
	for unit in sim.all_on_field_units():
		unit.state = "idle"
	u.position = Vector2(180, 380)
	ally.position = Vector2(240, 400)
	ally.velocity = Vector2(65, 0)
	enemy.position = Vector2(240, 250)
	enemy.target_id = ally.id
	sim.get_active_unit("b2").position = Vector2(450, 100)
	var ai := UA.new()
	ai.roles.think(sim, u, ai, ai._target_info(sim, enemy.id), sim.tick_delta)
	sim.tick += 30
	var intent: Dictionary = ai.roles.think(sim, u, ai, ai._target_info(sim, enemy.id), sim.tick_delta)
	check(intent.has("goal") and Vector2(intent.goal).x > ally.position.x, "guard advances toward the moving ally's future interception lane")

func _test_seeded_replay() -> void:
	var seats := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["rattata", "pikachu", "machop"]},
		{"side": "opponent", "roster": ["squirtle", "snorlax", "bulbasaur"]}]}
	var a = BS.new(BC.load_default(), 929, {}, seats)
	var b = BS.new(BC.load_default(), 929, {}, seats)
	for tick in 30 * 90:
		a.step()
		b.step()
		check(a.drain_events() == b.drain_events(), "seeded movement/events agree at tick %d" % tick)
		if a.is_over:
			break
	check(a.snapshot("player") == b.snapshot("player"), "first-stage three-unit match remains deterministic")
