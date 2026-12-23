extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var content = ContentIndex.load_default()
	var cfg = BattleConfig.load_default()
	check(content.forms_of_family("porygon") == ["porygon","porygon2"] and content.forms_of_family("porygon2").is_empty(), "Porygon2 extends the old team ID")
	var saved := {"unlocked":["porygon","charmander","squirtle","bulbasaur"],"team":["porygon","charmander","squirtle"],"online_team":["squirtle","porygon","bulbasaur"]}
	var clean: Dictionary = SaveStore.sanitize(saved, content)
	check(clean.team == saved.team and clean.online_team == saved.online_team and clean.unlocked.has("porygon") and not clean.unlocked.has("porygon2"), "old Porygon teams and unlock remain valid")
	var coop := CoopCatalog.new()
	check(coop.load_default() and not coop.validate_team(saved.team).ok, "online rooms reject teams containing a catalog-only route")
	var variant: Dictionary = cfg.data.duplicate(true)
	check(is_equal_approx(float(variant.moves.johto_porygon2_tri_attack.status_option_chance), .27), "the retail proc chance is bounded")
	variant.moves.johto_porygon2_tri_attack.status_option_chance = 1.0
	var sim = BattleSim.new(BattleConfig.from_dict(variant), 23313, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["porygon","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var model = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(model.form_id == "porygon" and model.identity_key == "cyber_code" and model.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_psybeam","canon_recover"] and model.partner_skill_id == "canon_reflect", "Porygon preserves the original kit")
	model.signature_charge = 1.0
	check(sim.rules.find_signature_card("player", model.id).is_empty(), "the first form banks charge")
	model.hp -= 44
	sim.evolve_unit(model)
	check(model.form_id == "porygon2" and model.type == "normal" and model.max_hp - model.hp == 44, "evolution preserves damage and Normal typing")
	check(sim.rules.find_signature_card("player", model.id).get("move_id") == "johto_porygon2_zap_cannon", "the second form spends the banked charge")
	model.position = Vector2(220,420)
	rival.position = Vector2(220,268)
	rival.max_hp = 10000
	rival.hp = 10000
	var seen := {}
	for i in 24:
		rival.statuses.clear()
		rival.status_immune.clear()
		sim.drain_events()
		sim.apply_hit(model, rival, model.move_ids[0])
		var count := 0
		for event in sim.drain_events():
			if event.type == "status_applied" and event.get("unit_id") == rival.id:
				seen[event.status] = true
				count += 1
		check(count == 1, "each forced Tri Attack proc produces a single status")
	check(seen.has("burn") and seen.has("freeze") and seen.has("paralysis") and seen.size() == 3, "Tri Attack can roll only its three authored conditions")
	rival.statuses.clear()
	rival.status_immune.clear()
	rival.secondary_type = "ghost"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(model, rival, model.move_ids[0]) == 0 and rival.statuses.size() == 1 \
		and rival.has_status("protect"), "Protect prevents Tri Attack from rolling a condition")
	sim.remove_status(rival, "protect", "test")
	sim.apply_hit(model, rival, model.move_ids[1])
	check(model.has_status("partner_guard"), "Shadow Ball’s hit grants a brief defensive window")
	rival.secondary_type = "ground"
	var hp: int = rival.hp
	var point: Vector2 = rival.position
	model.speed = 0
	sim.start_signature(model, model.signature_move_id, point)
	for i in 45:
		sim.step()
	check(rival.hp < hp and rival.has_status("paralysis"), "the first Zap Cannon hit chips and paralyzes a Ground target")
	hp = rival.hp
	sim.remove_status(rival, "paralysis", "test")
	rival.status_immune.clear()
	rival.secondary_type = ""
	for i in 52:
		sim.step()
	check(rival.hp < hp and rival.has_status("paralysis"), "the delayed fixed burst paralyzes a vulnerable target")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.hp -= 45
	sim.apply_status(ally, "stun", 1.3, rival.id)
	sim.summon_partner("player", model.id, 5.0)
	check(not ally.has_status("stun") and ally.has_status("defense_up_1"), "Conversion 2 clears control and raises allied Defense")
	if failures == 0:
		print("PASS test_johto_porygon2")
	quit(failures)
