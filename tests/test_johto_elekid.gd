extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const WAVE := "johto_elekid_shock_wave"
const DASH := "johto_elekid_quick_attack"

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and content.validate().is_empty(), "shared roster validates")
	check(content.forms_of_family("electabuzz") == ["elekid", "electabuzz"] and not content.has_family("elekid"), "Elekid shares the existing team and unlock ID")
	var save := {"unlocked": ["electabuzz", "charmander", "squirtle"], "team": ["electabuzz", "charmander", "squirtle"],
		"online_team": ["squirtle", "electabuzz", "charmander"], "eggs": [
			{"egg_id": "0123456789abcdef0123456789abcdef", "source_reward_id": "stage:old-match:first_clear", "tier": "uncommon", "family_id": "electabuzz"}]}
	var clean: Dictionary = SaveStore.sanitize(save, content)
	check(clean.team == save.team and clean.online_team == save.online_team and clean.unlocked.has("electabuzz"), "old Electabuzz unlock and both teams remain valid")
	check(clean.eggs.size() == 1 and clean.eggs[0].family_id == "electabuzz", "old Electabuzz egg keeps its family")
	var coop := CoopCatalog.new()
	check(coop.load_default() and not coop.validate_team(save.online_team).ok, "online rooms reject teams containing a catalog-only route")

	var match_spec := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["electabuzz", "sentret", "marill"]},
		{"side": "opponent", "roster": ["rattata", "squirtle", "charmander"]}]}
	var sim = BattleSim.new(cfg, 23915, {}, match_spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var kid = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	kid.position = Vector2(180, 440)
	rival.position = Vector2(270, 350)
	rival.max_hp = 5000
	rival.hp = 5000
	check(kid.form_id == "elekid" and kid.type == "electric" and kid.move_ids.map(func(mid): return cfg.base_move_id(mid)) == [WAVE, DASH], "Elekid has its own electric and normal damage moves")
	kid.signature_charge = 1.0
	check(sim.rules.find_signature_card("player", kid.id).is_empty(), "Elekid banks charge without exposing Thunder")
	sim.apply_hit(kid, rival, WAVE)
	check(not rival.has_status("quashed"), "an uncharged hit does not slow the rival's actions")
	sim.identity.reset_positions(sim)
	for i in 6:
		kid.position.x += 17.0
		sim.step()
	check(kid.counter("current") == 0, "travel below the threshold does not charge")
	kid.position.x += 17.0
	sim.step()
	check(kid.counter("current") == 1, "movement across the threshold stores exactly one charge")
	var mirror = BattleSim.new(cfg, 23915, {}, match_spec)
	mirror.load_snapshot(sim.snapshot("player"))
	check(mirror.get_active_unit("player").counter("current") == 1, "the charge survives a room snapshot")
	rival.secondary_type = "ground"
	sim.apply_status(rival, "protect", 1.0, rival.id)
	check(sim.apply_hit(kid, rival, WAVE) == 0 and kid.counter("current") == 1 and not rival.has_status("quashed"), "Protect stops Shock Wave without spending the charge")
	sim.remove_status(rival, "protect", "test")
	check(sim.apply_hit(kid, rival, DASH) > 0 and kid.counter("current") == 1 and kid.has_status("partner_guard"), "Quick Attack is a non-electric fallback and preserves the charge")
	rival.secondary_type = ""
	sim.apply_hit(kid, rival, WAVE)
	check(kid.counter("current") == 0 and rival.has_status("quashed") and kid.has_status("partner_speed"), "a valid Shock Wave spends the charge on tempo and movement")

	for i in 25:
		sim.step()
	for i in 7:
		kid.position.x -= 17.0
		sim.step()
	check(kid.counter("current") == 1, "travel can recharge after spending")
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.move_cooldowns[ally.move_ids[0]] = 2.0
	sim.summon_partner("player", kid.id, 5.0)
	check(kid.counter("current") == 0 and ally.has_status("partner_guard"), "switching clears the charge and the assist guards the active ally")
	check(is_equal_approx(ally.move_cooldowns[ally.move_ids[0]], 1.15), "Charge advances one allied running cooldown")
	sim.return_partner("player", "test")
	sim.swap_in("player", kid.id, false)
	kid.hp = kid.max_hp - 36
	sim.evolve_unit(kid)
	check(kid.form_id == "electabuzz" and kid.identity_key == "static_overload" and kid.max_hp - kid.hp == 36, "evolution preserves damage and restores Static Overload")
	check(kid.move_ids.map(func(mid): return cfg.base_move_id(mid)) == ["canon_thunderbolt", "canon_bulk_up"] and kid.partner_skill_id == "canon_light_screen", "Electabuzz keeps its original loadout")
	check(sim.rules.find_signature_card("player", kid.id).get("move_id") == "canon_thunder", "Electabuzz can spend the banked charge")
	if failures == 0:
		print("PASS test_johto_elekid")
	quit(failures)
