extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const SNOW := "johto_smoochum_powder_snow"
const MIND := "johto_smoochum_confusion"

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and content.validate().is_empty(), "shared roster validates")
	check(content.forms_of_family("jynx") == ["smoochum", "jynx"] and not content.has_family("smoochum"), "one family ID covers both forms")
	var save := {"unlocked": ["jynx", "charmander", "squirtle"], "team": ["jynx", "charmander", "squirtle"],
		"online_team": ["squirtle", "jynx", "charmander"], "eggs": [
			{"egg_id": "0123456789abcdef0123456789abcdef", "source_reward_id": "stage:old-match:first_clear", "tier": "uncommon", "family_id": "jynx"}]}
	var clean: Dictionary = SaveStore.sanitize(save, content)
	check(clean.team == save.team and clean.online_team == save.online_team and clean.unlocked.has("jynx"), "old Jynx saves and both teams remain valid")
	check(clean.eggs.size() == 1 and clean.eggs[0].family_id == "jynx", "old Jynx egg keeps its family")
	var coop := CoopCatalog.new()
	check(coop.load_default() and not coop.validate_team(save.online_team).ok, "online rooms reject teams containing a catalog-only route")

	var sim = BattleSim.new(cfg, 23812, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["jynx", "sentret", "marill"]},
		{"side": "opponent", "roster": ["rattata", "squirtle", "charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var child = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	child.position = Vector2(220, 440)
	rival.position = Vector2(220, 350)
	rival.max_hp = 5000
	rival.hp = 5000
	check(child.form_id == "smoochum" and child.type == "ice" and child.secondary_type == "psychic"
		and child.move_ids == [SNOW, MIND] and child.visual_scale < 1.0, "Smoochum enters as a small Ice/Psychic fighter with its own kit")
	child.signature_charge = 1.0
	check(sim.rules.find_signature_card("player", child.id).is_empty(), "the opening form banks charge")
	child.move_cooldowns[SNOW] = 2.0
	sim.apply_hit(child, rival, MIND)
	check(is_equal_approx(child.move_cooldowns[SNOW], 2.0), "an unchilled target does not activate the follow-up")
	child.current_move_id = SNOW
	child.target_id = rival.id
	sim.resolve_attack(child)
	check(sim.projectiles.size() == 3, "Powder Snow launches three non-homing shards")
	if sim.projectiles.size() == 3:
		var left: Vector2 = sim.projectiles[0].velocity
		var middle: Vector2 = sim.projectiles[1].velocity
		var right: Vector2 = sim.projectiles[2].velocity
		check(is_equal_approx(absf(rad_to_deg(left.angle_to(right))), 36.0) and is_zero_approx(middle.x), "the snow spreads around the intended target")
	for i in 15:
		sim.step()
	check(rival.has_status("slow"), "actual snow projectile damage briefly slows the rival")
	child.move_cooldowns[SNOW] = 2.0
	child.speed = 95.0
	rival.secondary_type = "dark"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	sim.apply_hit(child, rival, MIND)
	check(is_equal_approx(child.move_cooldowns[SNOW], 2.0) and child.identity_state.motion.is_empty(), "Protect prevents the psychic follow-up")
	sim.remove_status(rival, "protect", "test")
	rival.secondary_type = ""
	sim.apply_hit(child, rival, MIND)
	check(is_equal_approx(child.move_cooldowns[SNOW], 1.35) and not child.identity_state.motion.is_empty(), "the psychic follow-up primes the side step and advances Powder Snow")
	for i in 6:
		sim.step()
	check(absf(child.position.x - 220.0) >= 30.0, "the follow-up moves Smoochum sideways away from the line")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", child.id, 5.0)
	check(rival.has_status("quashed") and rival.has_status("attack_down_1"), "Sweet Kiss delays and weakens enemy attacks on assist entry")
	sim.return_partner("player", "test")
	child.hp = child.max_hp - 31
	sim.swap_in("player", child.id, false)
	sim.evolve_unit(child)
	check(child.form_id == "jynx" and child.identity_key == "frost_waltz" and child.max_hp - child.hp == 31, "evolution preserves damage and restores Jynx's Frost Waltz")
	check(child.move_ids.map(func(mid: String) -> String: return cfg.base_move_id(mid)) == ["canon_icy_wind", "canon_sing"] and child.partner_skill_id == "canon_light_screen", "Jynx keeps its previous kit")
	check(sim.rules.find_signature_card("player", child.id).get("move_id") == "canon_ice_beam", "Jynx unlocks the stored Ice Beam")
	if failures == 0:
		print("PASS test_johto_smoochum")
	quit(failures)
