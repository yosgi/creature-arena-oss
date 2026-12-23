extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var config = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(config.merge_issues.is_empty() and content.validate().is_empty(), "Politoed route validates")
	check(content.forms_of_family("politoed") == ["poliwag","poliwhirl","politoed"] and content.forms_of_family("poliwag") == ["poliwag","poliwhirl","poliwrath"], "route preserves both three-stage paths")
	var saved := {"unlocked":["poliwag","sentret","bulbasaur"], "team":["poliwag","totodile","sentret"], "online_team":["sentret","poliwag","bulbasaur"]}
	var restored := SaveStore.sanitize(saved, content)
	check(restored.team == saved.team and restored.online_team == saved.online_team and not restored.unlocked.has("politoed"), "old teams retain Poliwrath and the new route still needs its egg")
	var coop := CoopCatalog.new()
	check(coop.load_default() and not coop.validate_team(["politoed","totodile","sentret"]).ok, "online rooms reject teams containing a catalog-only route")
	_test_battle(config)
	if failures == 0:
		print("PASS test_johto_politoed")
	quit(failures)


func _test_battle(config) -> void:
	var sim = BattleSim.new(config, 18610, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["politoed","totodile","sentret"]},
		{"side":"a2","team":"A","roster":["poliwag","marill","ledyba"]},
		{"side":"b1","team":"B","roster":["charmander","squirtle","rattata"]},
		{"side":"b2","team":"B","roster":["geodude","chinchou","cyndaquil"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120
	var branch = sim.get_active_unit("a1")
	var original = sim.get_active_unit("a2")
	var near = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	branch.signature_charge = 1.0
	for id in ["poliwag","poliwhirl"]:
		check(branch.form_id == id and original.form_id == id, "both routes play " + id)
		check(branch.role == original.role and branch.ai_profile == original.ai_profile and branch.move_ids == original.move_ids, "shared stages preserve the original role, AI and tuned moves")
		check(sim.rules.find_signature_card("a1", branch.id).is_empty() and branch.signature_charge == 1.0, "shared stages bank charge but cannot cast the ultimate")
		sim.evolve_unit(branch)
		sim.evolve_unit(original)
	check(branch.form_id == "politoed" and branch.role == "supporter" and original.form_id == "poliwrath" and original.role == "all_rounder", "only the branch ending changes the role")
	branch.position = Vector2(210,430)
	original.position = Vector2(380,450)
	near.position = Vector2(205,310)
	far.position = Vector2(255,310)
	for target in [near,far]:
		target.max_hp = 5000
		target.hp = 5000
	var far_hp: int = far.hp
	branch.move_cooldowns[branch.move_ids[0]] = 3.2
	sim.apply_hit(branch, near, branch.move_ids[1])
	check(far.hp == far_hp, "Water Pulse does not splash without a slowed target")
	sim.apply_hit(branch, near, branch.move_ids[0])
	sim.apply_hit(branch, near, branch.move_ids[1])
	check(near.has_status("slow") and far.hp < far_hp, "Mud Shot enables one Water Pulse splash")
	check(is_equal_approx(float(branch.move_cooldowns[branch.move_ids[0]]), 2.6), "the ripple refunds 0.6 seconds of Mud Shot cooldown")
	far.position = Vector2(65,125)
	var spot: Vector2 = near.position
	check(sim.rules.find_signature_card("a1", branch.id).get("move_id") == "johto_politoed_perish_song", "Perish Song unlocks only at the final form")
	branch.speed = 0
	original.speed = 0
	sim.start_signature(branch, branch.signature_move_id, spot)
	var debuffed := false
	var resolved := false
	for i in 95:
		sim.step()
		debuffed = debuffed or near.has_status("attack_down_1")
		if i == 42:
			near.position = Vector2(420,120)
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == branch.signature_move_id:
				resolved = event.center == spot and event.hit_ids.is_empty()
	check(debuffed and resolved, "Perish Song weakens the first target and the delayed note misses enemies that leave")
	sim.swap_in("a1", "a1_1", false)
	sim.summon_partner("a1", branch.id, 5.0)
	check(sim.terrain == "water" and is_equal_approx(sim.terrain_time_left, 3.4), "Rain Dance creates short shared rain when entering as a partner")
