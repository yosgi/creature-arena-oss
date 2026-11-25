extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const VOICE := "johto_blissey_disarming_voice"
const HEAL := "johto_blissey_soft_boiled"
const BOMB := "johto_blissey_egg_bomb"

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and content.validate().is_empty(), "shared roster validates")
	check(content.forms_of_family("chansey") == ["chansey", "blissey"] and not content.has_family("blissey"), "Blissey shares the existing team and unlock ID")
	var save := {"unlocked": ["chansey", "charmander", "squirtle"], "team": ["chansey", "charmander", "squirtle"],
		"online_team": ["squirtle", "chansey", "charmander"], "eggs": [
			{"egg_id": "0123456789abcdef0123456789abcdef", "source_reward_id": "stage:old-match:first_clear", "tier": "rare", "family_id": "chansey"}]}
	var clean: Dictionary = SaveStore.sanitize(save, content)
	check(clean.team == save.team and clean.online_team == save.online_team and clean.unlocked.has("chansey"), "old Chansey unlock and both teams remain valid")
	check(clean.eggs.size() == 1 and clean.eggs[0].family_id == "chansey", "old Chansey egg keeps its family")
	var coop := CoopCatalog.new()
	check(coop.load_default() and not coop.validate_team(save.online_team).ok, "online rooms reject teams containing a catalog-only route")

	var sim = BattleSim.new(cfg, 24212, {}, {"mode": "2v2", "seats": [
		{"side": "a1", "roster": ["chansey", "sentret", "marill"]}, {"side": "a2", "roster": ["pikachu"]},
		{"side": "b1", "roster": ["rattata"]}, {"side": "b2", "roster": ["squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var medic = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	check(medic.form_id == "chansey" and medic.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_dazzling_gleam", "canon_life_dew"]
		and medic.partner_skill_id == "canon_heal_pulse" and medic.identity_key == "lucky_egg", "Chansey keeps its kit and identity")
	medic.signature_charge = 1.0
	check(sim.rules.find_signature_card("a1", medic.id).is_empty(), "Chansey stores signature charge")
	medic.hp -= 44
	var original_max: int = medic.max_hp
	sim.evolve_unit(medic)
	medic.speed = 0
	check(medic.form_id == "blissey" and medic.role == "supporter" and medic.move_ids.map(func(mid): return cfg.base_move_id(mid)) == [VOICE, HEAL], "Blissey evolves into the authored supporter")
	check(medic.max_hp > original_max and medic.max_hp - medic.hp == 44, "evolution preserves lost HP")
	check(sim.rules.find_signature_card("a1", medic.id).get("move_id") == BOMB, "evolving unlocks Egg Bomb")

	medic.position = Vector2(220, 440)
	ally.position = Vector2(280, 427)
	rival.position = Vector2(280, 345)
	ally.hp -= 65
	var hp: int = ally.hp
	medic.current_move_id = HEAL
	medic.target_id = ally.id
	sim.resolve_attack(medic)
	check(ally.hp == hp + roundi(ally.max_hp * .072), "Soft-Boiled heals the nearby wounded ally for the authored amount")
	hp = medic.hp
	var strike: String = rival.move_ids[0]
	sim.apply_hit(rival, ally, strike)
	check(medic.hp < hp and not medic.identity_state.redirect.is_empty(), "the link redirects some direct damage")
	ally.position = Vector2(430, 440)
	hp = medic.hp
	sim.apply_hit(rival, ally, strike)
	check(medic.hp == hp, "moving outside the link stops redirection")

	medic.position = Vector2(220, 440)
	rival.position = Vector2(365, 330)
	rival.max_hp = 5000
	rival.hp = 5000
	var aim := Vector2(220, 330)
	sim.start_signature(medic, BOMB, aim)
	for i in 40:
		sim.step()
	check(rival.hp == 5000, "an enemy outside the marked circle avoids the landing")
	rival.position = aim
	for i in 52:
		sim.step()
	check(rival.hp < 5000, "the later egg burst stays at the marked point")

	sim.swap_in("a1", "a1_1", false)
	var active = sim.get_active_unit("a1")
	active.move_cooldowns[active.move_ids[0]] = 2.0
	sim.summon_partner("a1", medic.id, 5.0)
	check(active.has_status("partner_haste") and is_equal_approx(active.move_cooldowns[active.move_ids[0]], 1.2), "Helping Hand accelerates the active ally")
	if failures == 0:
		print("PASS test_johto_blissey")
	quit(failures)
