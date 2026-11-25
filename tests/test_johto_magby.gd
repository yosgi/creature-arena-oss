extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const SMOG := "johto_magby_clear_smog"
const WHEEL := "johto_magby_flame_wheel"

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and content.validate().is_empty(), "shared roster validates")
	check(content.forms_of_family("magmar") == ["magby", "magmar"] and not content.has_family("magby"), "Magby shares the existing team and unlock ID")
	var save := {"unlocked": ["magmar", "charmander", "squirtle"], "team": ["magmar", "charmander", "squirtle"],
		"online_team": ["squirtle", "magmar", "charmander"], "eggs": [
			{"egg_id": "0123456789abcdef0123456789abcdef", "source_reward_id": "stage:old-match:first_clear", "tier": "uncommon", "family_id": "magmar"}]}
	var clean: Dictionary = SaveStore.sanitize(save, content)
	check(clean.team == save.team and clean.online_team == save.online_team and clean.unlocked.has("magmar"), "old Magmar unlock and both teams remain valid")
	check(clean.eggs.size() == 1 and clean.eggs[0].family_id == "magmar", "old Magmar egg keeps its family")
	var coop := CoopCatalog.new()
	check(coop.load_default() and not coop.validate_team(save.online_team).ok, "online rooms reject teams containing a catalog-only route")

	var sim = BattleSim.new(cfg, 24015, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["magmar", "sentret", "marill"]},
		{"side": "opponent", "roster": ["rattata", "squirtle", "charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var kid = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	kid.position = Vector2(220, 440)
	rival.position = Vector2(220, 355)
	rival.max_hp = 5000
	rival.hp = 5000
	check(kid.form_id == "magby" and kid.type == "fire" and kid.move_ids.map(func(mid): return cfg.base_move_id(mid)) == [SMOG, WHEEL], "Magby has its own poison and fire moves")
	kid.signature_charge = 1.0
	check(sim.rules.find_signature_card("player", kid.id).is_empty(), "Magby can bank charge before Fire Blast unlocks")

	sim.apply_status(rival, "attack_up_1", 5.0, rival.id)
	sim.apply_status(rival, "defense_up_1", 5.0, rival.id)
	sim.apply_status(rival, "crit_up_2", 5.0, rival.id)
	sim.apply_status(rival, "speed_down_1", 5.0, kid.id)
	sim.apply_shield(rival, 2.0, .4)
	rival.secondary_type = "steel"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(kid, rival, SMOG) == 0 and rival.has_status("attack_up_1"), "Protect blocks Clear Smog and its buff removal")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	kid.current_move_id = SMOG
	kid.target_id = rival.id
	sim.resolve_attack(kid)
	check(sim.projectiles.size() == 1 and sim.projectiles.back().move_id == SMOG, "Clear Smog launches a single dodgeable projectile")
	for i in 14:
		sim.step()
	check(not rival.has_status("attack_up_1") and not rival.has_status("defense_up_1") and not rival.has_status("crit_up_2"), "the damaging hit clears all positive stages")
	check(rival.has_status("speed_down_1") and rival.has_shield(), "negative stages and a shield are unaffected")

	kid.move_cooldowns[SMOG] = 2.0
	sim.apply_hit(kid, rival, WHEEL)
	check(rival.has_status("burn") and is_equal_approx(kid.move_cooldowns[SMOG], 2.0), "first Flame Wheel ignites rather than advancing the smoke")
	sim.apply_hit(kid, rival, WHEEL)
	check(kid.has_status("partner_speed") and is_equal_approx(kid.move_cooldowns[SMOG], 1.3), "contact with an already burned target enables the chase")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	sim.apply_status(ally, "stun", 1.2, rival.id)
	check(ally.has_status("stun"), "the assist fixture starts with a stunned ally")
	sim.summon_partner("player", kid.id, 5.0)
	check(not ally.has_status("stun") and rival.has_status("slow"), "Smokescreen cleanses the ally and slows the enemy")
	sim.return_partner("player", "test")
	sim.swap_in("player", kid.id, false)
	kid.hp = kid.max_hp - 36
	sim.evolve_unit(kid)
	check(kid.form_id == "magmar" and kid.identity_key == "magma_heat" and kid.max_hp - kid.hp == 36, "evolution preserves damage and restores Magmar's identity")
	check(kid.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_ember", "canon_will_o_wisp"] and kid.partner_skill_id == "canon_helping_hand", "Magmar keeps its original loadout")
	check(sim.rules.find_signature_card("player", kid.id).get("move_id") == "canon_fire_blast", "Magmar unlocks the banked Fire Blast")
	if failures == 0:
		print("PASS test_johto_magby")
	quit(failures)
