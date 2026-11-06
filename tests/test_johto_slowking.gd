extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.forms_of_family("slowking") == ["slowpoke","slowking"] and content.forms_of_family("slowpoke") == ["slowpoke","slowbro"], "Slowpoke keeps its original path alongside the new route")
	var old := {"unlocked":["slowpoke","charmander","squirtle","bulbasaur"],"team":["slowpoke","charmander","squirtle"],"online_team":["squirtle","slowpoke","bulbasaur"]}
	var clean: Dictionary = SaveStore.sanitize(old, content)
	check(clean.team == old.team and clean.online_team == old.online_team and not clean.unlocked.has("slowking"), "both legacy team slots retain Slowbro")
	var sim = BattleSim.new(cfg, 19911, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["slowking","totodile","sentret"]},
		{"side":"a2","team":"A","roster":["slowpoke","marill","ledyba"]},
		{"side":"b1","team":"B","roster":["charmander","squirtle","rattata"]},
		{"side":"b2","team":"B","roster":["geodude","chinchou","cyndaquil"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var king = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var near = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	check(king.form_id == "slowpoke" and king.role == ally.role and king.move_ids == ally.move_ids, "shared Slowpoke keeps its original defender behavior")
	king.signature_charge = 1.0
	sim.evolve_unit(king)
	check(king.form_id == "slowking" and king.role == "supporter" and sim.rules.find_signature_card("a1", king.id).get("move_id") == "johto_slowking_trick_room", "Slowking evolves into its own support kit")
	king.position = Vector2(220,420)
	ally.position = Vector2(275,440)
	near.position = Vector2(215,305)
	far.position = Vector2(410,160)
	king.move_cooldowns[king.move_ids[1]] = 8.0
	sim.apply_hit(king, near, king.move_ids[0])
	check(near.has_status("attack_down_1") and is_equal_approx(float(king.move_cooldowns[king.move_ids[1]]), 7.35), "Chilling Water weakens the enemy and advances healing")
	ally.hp -= 50
	var ally_hp: int = ally.hp
	king.current_move_id = king.move_ids[1]
	king.target_id = ally.id
	sim.resolve_attack(king)
	check(ally.hp > ally_hp, "Heal Pulse heals an ally in another seat")
	king.speed = 0
	king.state = "idle"
	var hp: int = near.hp
	sim.start_signature(king, king.signature_move_id, king.position)
	for i in 38:
		sim.step()
	check(near.hp == hp and near.has_status("quashed") and near.has_status("slow") and not far.has_status("quashed"), "Trick Room changes nearby enemy timing without damage")
	check(king.has_status("partner_haste") and ally.has_status("partner_haste") and not near.has_status("partner_haste"), "Trick Room accelerates nearby allied actions only")
	check(sim.field_zones.size() == 1 and sim.field_zones[0].kind == "mist", "Trick Room leaves a local psychic mist")
	sim.swap_in("a1", "a1_1", false)
	sim.summon_partner("a1", king.id, 5.0)
	check(sim.terrain == "ice" and is_equal_approx(sim.terrain_time_left, 3.4), "Chilly Reception creates brief shared ice")
	if failures == 0:
		print("PASS test_johto_slowking")
	quit(failures)
