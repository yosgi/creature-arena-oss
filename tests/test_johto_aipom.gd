extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 19013, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["aipom","marill","totodile"]},
		{"side":"opponent","roster":["charmander","geodude","ledyba"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
	var ape = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	rival.max_hp = 5000
	rival.hp = 5000
	ape.position = Vector2(220,425)
	rival.position = Vector2(220,300)
	check(ape.role == "speedster" and ape.move_style == "melee" and ape.is_final_stage(), "Johto Aipom is a single-stage close speedster")
	var ai := UnitAI.new()
	ai._start_attack(sim, ape, ai._target_info(sim, rival.id), ape.move_ids[1])
	check(ape.counter("pivot_angle") == 0, "U-turn needs contact")
	for i in 30:
		ai.update(sim, ape, 1.0 / 30.0)
		if ape.current_move_id == "":
			break
	check(ape.counter("pivot_angle") == 1 and sim.get_active_unit("player") == ape, "U-turn contact banks a pivot without swapping")
	check(float(ape.identity_state.get("motion", {}).get("vy", 0.0)) > 0.0, "U-turn contact rebounds away from the opponent")
	sim.drain_events()
	sim.apply_hit(ape, rival, ape.move_ids[0])
	var packets := 0
	for event in sim.drain_events():
		if event.type == "damage" and event.get("source_id") == ape.id:
			packets += 1
	var motion: Dictionary = ape.identity_state["motion"]
	check(packets == 2 and ape.counter("pivot_angle") == 0 and absf(float(motion.get("vx", 0.0))) > 0.0, "Double Hit lands twice and spends the charge on a sidestep")
	ape.identity_state["motion"] = {}
	ape.position = Vector2(220,425)
	rival.position = Vector2(220,375)
	ape.state = "idle"
	ape.speed = 0
	rival.speed = 0
	ape.action_cooldown = 120.0
	sim.start_signature(ape, ape.signature_move_id, ape.position)
	var pulses := 0
	var follows := false
	for i in 125:
		sim.step()
		if i == 52:
			ape.position += Vector2(32, 0)
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == ape.signature_move_id:
				pulses += 1
				follows = follows or (i > 52 and event.center == ape.position)
	check(pulses == 5 and follows, "Fury Swipes sends five close pulses that follow Aipom")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", ape.id, 5.0)
	check(rival.has_status("attack_down_1") and rival.has_status("slow"), "Tickle briefly weakens and slows the enemy on partner entry")
	if failures == 0:
		print("PASS test_johto_aipom")
	quit(failures)
