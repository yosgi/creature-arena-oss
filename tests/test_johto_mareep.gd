extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var config
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	config = BattleConfig.load_default()
	_test_charge()
	_test_cannon()
	if failures == 0:
		print("PASS test_johto_mareep")
	quit(failures)

func battle(lead: String = "mareep"):
	var reserve := "mareep" if lead != "mareep" else "totodile"
	var sim = BattleSim.new(config, 17904, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":[lead,reserve,"sentret"]},
		{"side":"opponent","roster":["squirtle","geodude","charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120
	return sim

func _test_charge() -> void:
	var sim = battle()
	var unit = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	rival.max_hp = 10000
	rival.hp = 10000
	var original_type: String = rival.type
	rival.type = "ground"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(unit, rival, unit.move_ids[0]) == 0 and unit.counter("wool_charge") == 0, "Protect prevents the opening hit from charging Mareep")
	sim.remove_status(rival, "protect", "test")
	rival.type = original_type
	unit.signature_charge = 1.0
	for form in ["mareep", "flaaffy", "ampharos"]:
		check(unit.form_id == form, "%s enters at its intended stage" % form)
		if form != "ampharos":
			check(sim.rules.find_signature_card("player", unit.id).is_empty(), "%s can charge but cannot cast" % form)
		sim.remove_status(unit, "partner_guard", "test")
		sim.apply_hit(unit, rival, unit.move_ids[0])
		check(unit.counter("wool_charge") == 1, "%s banks one charge with its opening hit" % form)
		unit.move_cooldowns[unit.move_ids[0]] = 6.0
		sim.apply_hit(unit, rival, unit.move_ids[1])
		check(unit.counter("wool_charge") == 0 and unit.has_status("partner_guard"), "%s spends the charge for short mitigation" % form)
		if form == "flaaffy":
			check(rival.has_status("slow"), "charged Thunder Punch slows its target")
		elif form == "ampharos":
			check(is_equal_approx(unit.move_cooldowns[unit.move_ids[0]], 5.15), "Power Gem pays back some Charge Beam cooldown")
		else:
			check(not rival.has_status("slow"), "Mareep's charge is defensive")
		if form != "ampharos":
			sim.evolve_unit(unit)

func _test_cannon() -> void:
	var sim = battle()
	var unit = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.evolve_unit(unit)
	sim.evolve_unit(unit)
	unit.position = Vector2(240,400)
	rival.position = Vector2(240,290)
	unit.speed = 0
	rival.hp = 10000
	rival.max_hp = 10000
	sim.start_signature(unit, unit.signature_move_id, rival.position)
	for i in 58:
		sim.step()
	var pulses := 0
	for event in sim.drain_events():
		if event.type == "ultimate_pulse" and event.move_id == unit.signature_move_id and event.line:
			pulses += 1
	check(pulses == 1 and unit.state == "channeling", "Zap Cannon fires a directional pulse and holds the caster in place")
	sim.apply_status(unit, "stun", 1.0, rival.id)
	sim.step()
	check(sim.ultimate_effects.is_empty(), "hard control interrupts later cannon pulses")
	var support = battle("totodile")
	support.summon_partner("player", "player_1", 5.0)
	check(support.terrain == "electric" and support.terrain_time_left <= 3.1, "Mareep's partner effect creates a bounded shared field")
