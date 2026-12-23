extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 19112, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["sunkern","marill","sentret"]},
		{"side":"a2","team":"A","roster":["aipom","hoppip","mareep"]},
		{"side":"b1","team":"B","roster":["squirtle","rattata","charmander"]},
		{"side":"b2","team":"B","roster":["geodude","chinchou","cyndaquil"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var seed = sim.get_active_unit("a1")
	var near = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	seed.position = Vector2(220,420)
	near.position = Vector2(220,288)
	far.position = Vector2(365,288)
	near.hp = 5000
	near.max_hp = 5000
	far.hp = 5000
	far.max_hp = 5000
	seed.hp = int(seed.max_hp * .48)
	var hp: int = seed.hp
	sim.apply_hit(seed, near, seed.move_ids[0])
	check(seed.hp > hp, "Absorb restores HP on damaging contact")
	hp = seed.hp
	sim.apply_hit(seed, near, seed.move_ids[0])
	check(seed.hp == hp, "Absorb does not repeat its heal within the internal cooldown")
	seed.move_cooldowns[seed.move_ids[0]] = 2.78
	seed.current_move_id = seed.move_ids[1]
	sim.resolve_attack(seed)
	check(seed.has_status("partner_attack") and is_equal_approx(float(seed.move_cooldowns[seed.move_ids[0]]), 2.06), "Growth empowers and advances the next Absorb")
	seed.signature_charge = 1.0
	check(sim.rules.find_signature_card("a1", seed.id).is_empty(), "Sunkern can bank charge before the final form")
	sim.evolve_unit(seed)
	check(seed.form_id == "sunflora" and sim.rules.find_signature_card("a1", seed.id).get("move_id") == "johto_sunflora_solar_beam", "Sunflora unlocks Solar Beam")
	sim.apply_hit(seed, near, seed.move_ids[0])
	check(not near.has_status("slow"), "Energy Ball does not slow without roots")
	seed.current_move_id = seed.move_ids[1]
	sim.resolve_attack(seed)
	check(sim.identity.blocks_movement(seed) and not sim.identity.blocks_attack(seed) and seed.has_status("regen") and seed.has_status("partner_guard"), "Ingrain temporarily anchors movement while leaving attacks available")
	sim.apply_hit(seed, near, seed.move_ids[0])
	check(near.has_status("slow"), "Energy Ball hitting during Ingrain slows the enemy")
	seed.speed = 0
	seed.state = "idle"
	seed.action_cooldown = 120.0
	var near_hp: int = near.hp
	var far_hp: int = far.hp
	sim.start_signature(seed, seed.signature_move_id, near.position)
	for i in 60:
		sim.step()
	check(near.hp < near_hp and far.hp == far_hp and sim.ultimate_effects.is_empty(), "Solar Beam hits only its line and does not create an ongoing laser")
	check(sim.field_zones.size() == 1 and sim.field_zones[0].kind == "grass", "Solar Beam leaves one local grass patch")
	sim.swap_in("a1", "a1_1", false)
	sim.summon_partner("a1", seed.id, 5.0)
	check(sim.terrain == "grass" and is_equal_approx(sim.terrain_time_left, 3.2), "Grassy Terrain support creates short shared grass")
	if failures == 0:
		print("PASS test_johto_sunkern")
	quit(failures)
