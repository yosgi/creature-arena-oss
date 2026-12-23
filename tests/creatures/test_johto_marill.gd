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
	var sim = BattleSim.new(cfg, 18309, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["marill","totodile","sentret"]},
		{"side":"a2","team":"A","roster":["mareep","marill","ledyba"]},
		{"side":"b1","team":"B","roster":["charmander","squirtle","rattata"]},
		{"side":"b2","team":"B","roster":["bulbasaur","chinchou","cyndaquil"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var lead = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var near = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	lead.position = Vector2(230,410)
	ally.position = Vector2(410,490)
	near.position = Vector2(230,310)
	far.position = Vector2(420,100)
	near.max_hp = 5000
	near.hp = 5000
	check(lead.form_id == "marill" and lead.move_style == "ranged" and lead.secondary_type == "fairy", "Marill opens with a Water/Fairy ranged kit")
	lead.signature_charge = 1.0
	check(sim.rules.find_signature_card("a1", lead.id).is_empty(), "Marill banks charge before evolution")
	sim.apply_hit(lead, near, lead.move_ids[0])
	check(near.has_status("slow"), "Bubble Beam slows on a damaging hit")
	var ai := UnitAI.new()
	ai._start_attack(sim, lead, ai._target_info(sim, near.id), lead.move_ids[1])
	check(not lead.has_status("partner_guard"), "beginning a roll without contact does not grant mitigation")
	var near_before: Vector2 = near.position
	for tick in 30:
		ai.update(sim, lead, 1.0 / 30.0)
		if lead.current_move_id == "":
			break
	check(lead.has_status("partner_guard") and near.position == near_before, "Rollout contact grants mitigation without pushing the enemy away")
	lead.hp = int(lead.max_hp * .3)
	ally.hp = int(ally.max_hp * .7)
	var hp: int = lead.hp
	var ally_hp: int = ally.hp
	sim.summon_partner("a2", "a2_1", 5.0)
	check(lead.hp > hp and lead.has_status("regen") and ally.hp == ally_hp and not near.has_status("regen"), "Aqua Ring targets the weakest allied active")
	sim.evolve_unit(lead)
	check(lead.form_id == "azumarill" and lead.move_style == "tank" and lead.preferred_range < 60, "Azumarill becomes a close defender")
	check(sim.rules.find_signature_card("a1", lead.id).get("move_id") == "johto_azumarill_whirlpool", "evolving unlocks Whirlpool")
	sim.remove_status(lead, "partner_guard", "test")
	lead.hp = int(lead.max_hp * .32)
	sim.apply_hit(lead, near, lead.move_ids[0])
	check(lead.has_status("partner_guard"), "low-health Play Rough triggers the short counter window")
	hp = lead.hp
	sim.apply_hit(lead, near, lead.move_ids[1])
	check(lead.hp > hp, "Liquidation hit restores HP when injured")
	lead.state = "idle"
	lead.speed = 0
	var point: Vector2 = near.position
	sim.start_signature(lead, lead.signature_move_id, point)
	var pulses := 0
	var fixed := true
	var caught := false
	for i in 140:
		sim.step()
		if i == 60:
			lead.position = Vector2(310,410)
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == lead.signature_move_id:
				pulses += 1
				fixed = fixed and event.center == point and not event.hit_ids.has(far.id)
				caught = caught or event.hit_ids.has(near.id)
	check(pulses == 5 and fixed and caught, "Whirlpool stays at the previewed spot and reaches neither the far enemy nor the whole arena")
	if failures == 0:
		print("PASS test_johto_marill")
	quit(failures)
