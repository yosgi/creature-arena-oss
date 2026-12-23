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
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.forms_of_family("horsea") == ["horsea","seadra","kingdra"] and content.forms_of_family("kingdra").is_empty(), "Kingdra extends the original family")
	var save := {
		"unlocked":["horsea","charmander","squirtle","bulbasaur"],
		"team":["horsea","charmander","squirtle"],
		"online_team":["squirtle","horsea","bulbasaur"]
	}
	var clean: Dictionary = SaveStore.sanitize(save, content)
	check(clean.team == save.team and clean.online_team == save.online_team and clean.unlocked.has("horsea") and not clean.unlocked.has("kingdra"), "existing team slots and unlock are retained")
	var catalog := CoopCatalog.new()
	check(catalog.load_default() and not catalog.validate_team(save.team).ok, "online rooms reject teams containing a catalog-only route")
	var sim = BattleSim.new(cfg, 23013, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["horsea","marill","sentret"]},
		{"side":"opponent","roster":["charmander","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var dragon = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(dragon.form_id == "horsea" and dragon.type == "water" and dragon.secondary_type == "" and dragon.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_water_gun","canon_agility"], "Horsea keeps its old kit and type")
	dragon.signature_charge = 1.0
	sim.evolve_unit(dragon)
	check(dragon.form_id == "seadra" and dragon.identity_key == "sniper_current" and dragon.type == "water" and dragon.secondary_type == "" and dragon.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_water_pulse","canon_agility"], "Seadra retains its kit, identity, and type")
	check(sim.rules.find_signature_card("player", dragon.id).is_empty(), "the old second form now banks charge for Kingdra")
	dragon.hp -= 33
	var seadra_max_hp: int = dragon.max_hp
	var seadra_attack: int = dragon.attack
	sim.evolve_unit(dragon)
	check(dragon.form_id == "kingdra" and dragon.type == "water" and dragon.secondary_type == "dragon" and dragon.max_hp - dragon.hp == 33, "Kingdra gains Dragon and preserves missing HP")
	check(dragon.max_hp > seadra_max_hp and dragon.attack > seadra_attack, "the third form grows beyond Seadra’s effective stage stats")
	check(sim.rules.find_signature_card("player", dragon.id).get("move_id") == "johto_kingdra_whirlpool", "Kingdra can spend the banked charge")
	dragon.position = Vector2(220,448)
	rival.position = Vector2(220,286)
	rival.max_hp = 5000
	rival.hp = 5000
	dragon.move_cooldowns[dragon.move_ids[0]] = 2.0
	sim.apply_hit(dragon, rival, dragon.move_ids[1])
	check(dragon.has_status("partner_speed") and is_equal_approx(dragon.move_cooldowns[dragon.move_ids[0]], 1.34), "a distant Dragon Pulse grants speed and advances Brine")
	rival.hp = 2000
	var hp: int = rival.hp
	var dealt: int = sim.apply_hit(dragon, rival, dragon.move_ids[0])
	check(rival.hp < hp - dealt, "Brine adds damage against a weakened foe")
	dragon.speed = 0
	dragon.action_cooldown = 120.0
	var point := Vector2(220,285)
	rival.position = Vector2(297,285)
	var initial_x: float = rival.position.x
	sim.start_signature(dragon, dragon.signature_move_id, point)
	var pulses := 0
	var pull := false
	for i in 136:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == dragon.signature_move_id and event.center.is_equal_approx(point):
				pulses += 1
			if event.type == "knockback" and event.get("kind") == "whirlpool":
				pull = true
	check(pulses == 5 and pull and rival.position.x < initial_x and rival.position.x >= point.x, "Whirlpool pulls a nearby enemy inward from a fixed point")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	sim.summon_partner("player", dragon.id, 5.0)
	check(ally.has_status("partner_attack") and ally.has_status("partner_speed") and not rival.has_status("partner_attack"), "Dragon Dance buffs the active ally")
	if failures == 0:
		print("PASS test_johto_kingdra")
	quit(failures)
