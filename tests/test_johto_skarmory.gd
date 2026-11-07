extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var data: Dictionary = BattleConfig.load_default().data.duplicate(true)
	data.damage.variance = 0.0
	data.combat.crit.base_rate = 0.0
	data.combat.crit.stage_rates[0] = 0.0
	var cfg = BattleConfig.from_dict(data)
	var sim = BattleSim.new(cfg, 22713, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["skarmory","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var bird = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	bird.position = Vector2(220,420)
	rival.position = Vector2(220,350)
	rival.max_hp = 5000
	rival.hp = 5000
	check(bird.type == "steel" and bird.secondary_type == "flying" and bird.is_final_stage(), "Skarmory retains Steel/Flying typing")
	check(cfg.type_multiplier("ground", bird.type, bird.secondary_type) == 0.0, "Flying immunity protects the Steel form from Ground")
	var wing: String = bird.move_ids[0]
	var press: String = bird.move_ids[1]
	var base_press: int = sim.compute_damage(bird, rival, press).amount
	var base_wing: int = sim.compute_damage(bird, rival, wing).amount
	var base_barrel: int = sim.barrel_damage(bird, press)
	var base_estimate: float = sim.estimate_damage(bird, rival, press, false)
	sim.apply_status(bird, "attack_up_2", 3.0, bird.id)
	check(sim.compute_damage(bird, rival, press).amount == base_press and sim.compute_damage(bird, rival, wing).amount > base_wing, "Attack stages boost Steel Wing but not Body Press")
	sim.apply_hit(bird, rival, wing)
	var armor_press: int = sim.apply_hit(bird, rival, press)
	check(bird.has_status("defense_up_1") and armor_press > base_press, "Steel Wing’s Defense stage boosts actual Body Press damage")
	check(sim.barrel_damage(bird, press) > base_barrel and sim.estimate_damage(bird, rival, press, false) > base_estimate, "barrels and the AI estimate use the same Defense scaling")
	sim.apply_status(bird, "defense_down_1", 3.0, rival.id)
	check(sim.compute_damage(bird, rival, press).amount == base_press, "lowering Defense reduces Body Press")
	bird.hp = 6
	var point := Vector2(220,246)
	rival.position = Vector2(250,323)
	sim.start_signature(bird, bird.signature_move_id, point)
	for i in 37:
		sim.step()
	check(bird.hp == 1 and bird.state == "channeling", "Brave Bird pays recoil at release and cannot self-KO")
	var pulses := 0
	for i in 26:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == bird.signature_move_id:
				pulses += 1
	check(pulses == 1 and bird.position.is_equal_approx(point), "Brave Bird dives once to its fixed endpoint")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	sim.summon_partner("player", bird.id, 5.0)
	check(ally.has_status("partner_speed") and ally.has_status("partner_haste") and not rival.has_status("partner_speed"), "Tailwind helps the active ally move and attack sooner")
	if failures == 0:
		print("PASS test_johto_skarmory")
	quit(failures)
