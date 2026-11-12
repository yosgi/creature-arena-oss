extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const ProgressService := preload("res://scripts/progress/progress_service.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const StorageBackends := preload("res://scripts/progress/storage_backends.gd")

const ROUTES := ["hitmonlee", "hitmonchan", "hitmontop"]
const SIGNATURES := ["canon_close_combat", "canon_dynamic_punch", "johto_hitmontop_triple_kick"]

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and content.validate().is_empty(), "all three routes validate")
	_check_collection(content)
	_check_routes(cfg)
	_check_hitmontop(cfg)
	if failures == 0:
		print("PASS test_johto_hitmontop")
	quit(failures)


func _check_collection(content) -> void:
	for route in ROUTES:
		check(content.forms_of_family(route) == ["tyrogue", route] and content.team_form(route) == route, route + " shares the opening and has a unique team tile")
	check(content.forms.filter(func(f: Dictionary) -> bool: return f.id == "tyrogue").size() == 1, "Tyrogue occupies one Dex row")
	var save := {"unlocked": ["hitmonlee", "hitmonchan", "charmander", "squirtle"], "team": ["hitmonlee", "hitmonchan", "charmander"],
		"online_team": ["hitmonchan", "squirtle", "hitmonlee"], "seen": ["hitmonchan"]}
	var clean: Dictionary = SaveStore.sanitize(save, content)
	check(clean.team == save.team and clean.online_team == save.online_team and clean.seen.has("hitmonchan"), "existing teams and discovery survive sanitization")
	var progress := ProgressService.new(StorageBackends.MemoryBackend.new(), content)
	progress.store.data = clean
	check(progress.dex_state("tyrogue") == "unlocked" and progress.dex_state("hitmonlee") == "unlocked"
		and progress.dex_state("hitmonchan") == "unlocked" and progress.dex_state("hitmontop") == "unseen", "owning two routes does not unlock the third")
	check(content.egg_tier_families("uncommon").has("hitmontop"), "the new route is obtainable from eggs")
	var coop := CoopCatalog.new()
	check(coop.load_default() and coop.validate_team(ROUTES).ok, "online team validation accepts the original IDs and the new branch")
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		var labels := {}
		for route in ROUTES:
			var label: String = content.family_name(route)
			check(label.contains("→") and label.begins_with(content.form_name("tyrogue")), "localized route names identify their common opening")
			labels[label] = true
		check(labels.size() == 3, "all three team labels are distinct in " + locale)


func _duel(cfg, route: String):
	var sim = BattleSim.new(cfg, 23710, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [route, "sentret", "marill"]},
		{"side": "opponent", "roster": ["rattata", "squirtle", "charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
	var rival = sim.get_active_unit("opponent")
	rival.speed = 0
	rival.max_hp = 5000
	rival.hp = 5000
	return sim


func _check_routes(cfg) -> void:
	var openings: Array = []
	for i in ROUTES.size():
		var route: String = ROUTES[i]
		var sim = _duel(cfg, route)
		var fighter = sim.get_active_unit("player")
		var rival = sim.get_active_unit("opponent")
		openings.append([fighter.max_hp, fighter.attack, fighter.defense, snappedf(fighter.speed, .001),
			snappedf(fighter.radius, .001), fighter.visual_scale, fighter.role, fighter.ai_profile, fighter.move_ids.duplicate()])
		check(fighter.form_id == "tyrogue" and fighter.identity_key == "eager_footwork", route + " starts with Tyrogue")
		fighter.signature_charge = 1.0
		check(sim.rules.find_signature_card("player", fighter.id).is_empty(), "Tyrogue can bank its charge without a usable signature")
		fighter.position = Vector2(220, 430)
		rival.position = Vector2(220, 380)
		sim.apply_hit(fighter, rival, fighter.move_ids[1])
		check(not rival.has_status("stun"), "Fake Out needs an opening before it can interrupt")
		sim.apply_hit(fighter, rival, fighter.move_ids[0])
		sim.apply_hit(fighter, rival, fighter.move_ids[1])
		check(rival.has_status("stun") and fighter.counter("momentum") == 0, "Mach Punch contact prepares one interrupt")
		fighter.hp -= 24
		sim.evolve_unit(fighter)
		check(fighter.form_id == route and fighter.max_hp - fighter.hp == 24, route + " evolution preserves damage")
		check(sim.rules.find_signature_card("player", fighter.id).get("move_id") == SIGNATURES[i], route + " unlocks its own signature")
		if route == "hitmonlee":
			check(fighter.max_hp == 192 and fighter.attack == 16 and fighter.defense == 14 and is_equal_approx(fighter.speed, 99.0)
				and is_equal_approx(fighter.radius, 19.0) and fighter.move_ids.map(func(mid: String) -> String: return cfg.base_move_id(mid)) == ["canon_low_kick", "canon_focus_energy"]
				and fighter.partner_skill_id == "canon_wide_guard", "legacy Hitmonlee keeps its original combat stats and kit")
		elif route == "hitmonchan":
			check(fighter.max_hp == 201 and fighter.attack == 16 and fighter.defense == 15 and is_equal_approx(fighter.speed, 90.0)
				and is_equal_approx(fighter.radius, 18.0) and fighter.move_ids == ["canon_low_kick@hitmonchan", "canon_bulk_up"]
				and fighter.partner_skill_id == "canon_quick_guard", "legacy Hitmonchan keeps its original combat stats and kit")
	check(openings[0] == openings[1] and openings[0] == openings[2], "all branches use the same opening stats and moves")


func _check_hitmontop(cfg) -> void:
	var sim = _duel(cfg, "hitmontop")
	var dancer = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	dancer.position = Vector2(220, 455)
	rival.position = Vector2(220, 395)
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", dancer.id, 5.0)
	check(sim.get_active_unit("player").has_status("partner_crit"), "Tyrogue's Focus Energy benefits its ally")
	sim = _duel(cfg, "hitmontop")
	dancer = sim.get_active_unit("player")
	rival = sim.get_active_unit("opponent")
	sim.evolve_unit(dancer)
	dancer.speed = 0
	dancer.position = Vector2(220, 455)
	rival.position = Vector2(220, 395)
	sim.apply_hit(dancer, rival, dancer.move_ids[0])
	check(dancer.has_status("partner_guard") and dancer.counter("balance") == 1, "Rapid Spin grants a brief guard and prepares the step")
	dancer.move_cooldowns[dancer.move_ids[0]] = 2.0
	sim.apply_hit(dancer, rival, dancer.move_ids[1])
	check(rival.has_status("slow") and dancer.counter("balance") == 0 and is_equal_approx(dancer.move_cooldowns[dancer.move_ids[0]], 1.3), "Low Sweep slows and spends the step to advance Rapid Spin")
	dancer.identity_state["motion"] = {}
	dancer.position = Vector2(220, 455)
	rival.position = Vector2(220, 382)
	var aim := Vector2(220, 320)
	var hp: int = rival.hp
	sim.start_signature(dancer, dancer.signature_move_id, aim)
	for i in 35:
		sim.step()
	check(rival.hp == hp, "the Triple Kick windup deals no damage")
	var centers: Array[Vector2] = []
	var amounts: Array[int] = []
	for i in 66:
		sim.step()
		for event in sim.drain_events():
			if event.get("move_id") != dancer.signature_move_id:
				continue
			if event.type == "ultimate_pulse":
				centers.append(event.center)
			elif event.type == "damage":
				amounts.append(event.amount)
	check(centers.size() == 3 and centers[0].y > centers[1].y and centers[1].y > centers[2].y, "three kicks advance along the chosen path")
	check(amounts.size() == 3 and amounts[0] < amounts[1] and amounts[1] < amounts[2], "the three kicks increase in damage")
	dancer.position = Vector2(220, 455)
	sim.start_signature(dancer, dancer.signature_move_id, aim)
	for i in 53:
		sim.step()
	check(not sim.ultimate_effects.is_empty() and int(sim.ultimate_effects[0].pulse) == 1, "the interruption test starts after the first kick")
	sim.apply_status(dancer, "stun", .6, rival.id)
	sim.step()
	check(sim.ultimate_effects.is_empty(), "hard control cancels the remaining kicks")
	sim.swap_in("player", "player_1", false)
	sim.summon_partner("player", dancer.id, 5.0)
	var ally = sim.get_active_unit("player")
	check(ally.has_shield() and ally.has_status("partner_speed"), "Quick Guard protects and speeds up the ally")
