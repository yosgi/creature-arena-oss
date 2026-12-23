extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.forms_of_family("scyther") == ["scyther"] and content.forms_of_family("scizor") == ["scyther","scizor"], "Scyther and its evolution route are selectable separately")
	var saved := {
		"unlocked":["scyther","charmander","squirtle","bulbasaur"],
		"team":["scyther","charmander","squirtle"],
		"online_team":["squirtle","scyther","bulbasaur"]
	}
	var clean: Dictionary = SaveStore.sanitize(saved, content)
	check(clean.team == saved.team and clean.online_team == saved.online_team and not clean.unlocked.has("scizor"), "old teams stay on the independent Scyther route")
	var catalog := CoopCatalog.new()
	check(catalog.load_default() and catalog.validate_team(["scizor","totodile","sentret"]).ok, "co-op can select the Scizor route")
	var sim = BattleSim.new(cfg, 21213, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["scizor","marill","sentret"]},
		{"side":"opponent","roster":["scyther","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var mantis = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(mantis.form_id == rival.form_id and mantis.form_id == "scyther" and mantis.role == "speedster", "both routes share Scyther's opening speedster style")
	check(mantis.move_ids == rival.move_ids and mantis.partner_skill_id == rival.partner_skill_id and mantis.max_hp == rival.max_hp and is_equal_approx(mantis.visual_scale, rival.visual_scale), "the shared opening preserves the original kit")
	mantis.signature_charge = 1.0
	rival.signature_charge = 1.0
	check(sim.rules.find_signature_card("player", mantis.id).is_empty() and not sim.rules.find_signature_card("opponent", rival.id).is_empty(), "only the route that evolves must bank charge")
	mantis.hp -= 40
	sim.evolve_unit(mantis)
	check(mantis.form_id == "scizor" and mantis.role == "all_rounder" and mantis.type == "bug" and mantis.secondary_type == "steel" and mantis.max_hp - mantis.hp == 40, "Scizor changes typing and role while preserving damage")
	check(is_equal_approx(cfg.type_multiplier("fire", mantis.type, mantis.secondary_type), 4.0), "Scizor retains its fourfold Fire weakness")
	check(sim.rules.find_signature_card("player", mantis.id).get("move_id") == "johto_scizor_x_scissor", "Scizor can use its stored charge")
	mantis.position = Vector2(220,420)
	rival.position = Vector2(220,297)
	rival.max_hp = 5000
	rival.hp = 5000
	var hp: int = mantis.hp
	sim.apply_hit(mantis, rival, mantis.move_ids[1])
	check(mantis.hp == hp and not mantis.has_status("defense_up_1"), "Fury Cutter alone does not grant recovery")
	var ai := UnitAI.new()
	var start: Vector2 = mantis.position
	ai._start_attack(sim, mantis, ai._target_info(sim, rival.id), mantis.move_ids[0])
	for i in 30:
		ai.update(sim, mantis, 1.0 / 30.0)
		if mantis.current_move_id == "":
			break
	check(mantis.counter("technician_window") == 1 and mantis.position.distance_to(start) <= 110.01, "Bullet Punch contact opens a bounded window")
	sim.apply_hit(mantis, rival, mantis.move_ids[1])
	check(mantis.hp > hp and mantis.counter("technician_window") == 0 and mantis.has_status("defense_up_1"), "Fury Cutter spends the window for recovery and defense")
	mantis.speed = 0
	mantis.action_cooldown = 120.0
	mantis.state = "idle"
	sim.start_signature(mantis, mantis.signature_move_id, rival.position)
	for i in 40:
		sim.step()
	check(not UltimatePatterns.intercept_clone(sim, mantis, "test_signature", {"kind":"signature"}), "the afterimages cannot intercept a signature")
	var intercepted := 0
	var ordinary := {"kind":"projectile"}
	for i in 50:
		if UltimatePatterns.intercept_clone(sim, mantis, "test_projectile", ordinary):
			intercepted += 1
	check(intercepted == 2, "the afterimages can intercept at most two ordinary attacks")
	var pulses := 0
	for i in 100:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == mantis.signature_move_id:
				pulses += 1
	check(pulses == 5, "the afterimages strike five times")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.move_cooldowns[ally.move_ids[0]] = 2.0
	sim.summon_partner("player", mantis.id, 5.0)
	check(ally.has_status("partner_crit") and not rival.has_status("partner_crit") and is_equal_approx(ally.move_cooldowns[ally.move_ids[0]], 1.5), "Focus Energy buffs the active ally and refunds one move")
	if failures == 0:
		print("PASS test_johto_scizor")
	quit(failures)
