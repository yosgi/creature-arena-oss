extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const ProgressService := preload("res://scripts/progress/progress_service.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const StorageBackends := preload("res://scripts/progress/storage_backends.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and content.validate().is_empty(), "route validates")
	_check_collection(content)
	_check_battle(cfg)
	if failures == 0:
		print("PASS test_johto_bellossom")
	quit(failures)


func _check_collection(content) -> void:
	check(content.forms_of_family("oddish") == ["oddish", "gloom", "vileplume"], "old family stays on the Vileplume route")
	check(content.forms_of_family("bellossom") == ["oddish", "gloom", "bellossom"], "new route shares two stages")
	check(content.family_of("gloom") == "oddish" and content.team_form("bellossom") == "bellossom", "shared forms retain their dex IDs and route selection uses the destination")
	var saved := {"unlocked":["oddish","charmander","squirtle","bulbasaur"], "team":["oddish","charmander","squirtle"], "online_team":["squirtle","oddish","bulbasaur"]}
	var sanitized: Dictionary = SaveStore.sanitize(saved, content)
	check(sanitized.team == saved.team and sanitized.online_team == saved.online_team, "existing saved routes are preserved")
	var progress := ProgressService.new(StorageBackends.MemoryBackend.new(), content)
	progress.store.data = sanitized
	check(progress.dex_state("vileplume") == "unlocked" and progress.dex_state("bellossom") == "unseen", "owning Vileplume does not reveal the Bellossom route")
	progress.store.data["unlocked"] = ["bellossom"]
	check(progress.dex_state("oddish") == "unlocked" and progress.dex_state("gloom") == "unlocked" and progress.dex_state("vileplume") == "unseen", "owning Bellossom unlocks the shared forms only")
	check(content.egg_tier_families("uncommon").has("bellossom"), "Bellossom can be hatched")
	var coop := CoopCatalog.new()
	check(coop.load_default() and not coop.validate_team(["bellossom","totodile","sentret"]).ok, "online rooms reject teams containing a catalog-only route")
	for locale in ["en","zh_CN"]:
		Loc.set_locale(locale)
		check(content.family_name("bellossom") != content.family_name("oddish"), "route selection has its own %s label" % locale)


func _check_battle(cfg) -> void:
	var sim = BattleSim.new(cfg, 18209, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["bellossom","totodile","sentret"]},
		{"side":"opponent","roster":["oddish","charmander","squirtle"]}]})
	var branch = sim.get_active_unit("player")
	var original = sim.get_active_unit("opponent")
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120
	branch.signature_charge = 1.0
	for form_id in ["oddish", "gloom"]:
		check(branch.form_id == form_id and branch.form_id == original.form_id, "both routes open with " + form_id)
		check(branch.move_ids == original.move_ids and branch.partner_skill_id == original.partner_skill_id, "shared stages retain the original kit")
		check(branch.type == original.type and branch.secondary_type == original.secondary_type and branch.visual_scale == original.visual_scale and branch.max_hp == original.max_hp, "shared stages retain typing, size and HP")
		check(cfg.identity_def("bellossom", branch.identity_key) == cfg.identity_def("oddish", original.identity_key), "shared stages retain their identity rules")
		check(BattleText.resolve(BattleText.unit_ref(branch, cfg.data)) == BattleText.resolve(BattleText.unit_ref(original, cfg.data)), "shared stages show the actual form name")
		check(sim.rules.find_signature_card("player", branch.id).is_empty() and branch.signature_charge == 1.0, "shared stages bank but cannot cast the ultimate")
		sim.evolve_unit(branch)
		sim.evolve_unit(original)
	check(branch.form_id == "bellossom" and branch.secondary_type == "" and original.form_id == "vileplume" and original.secondary_type == "poison", "third-stage typing and forms diverge")
	var restored = BattleSim.new(cfg, 18209)
	restored.load_snapshot(sim.snapshot("player"))
	check(restored.get_active_unit("player").form_id == "bellossom" and restored.get_active_unit("player").creature_id == "bellossom", "snapshot retains the selected route")
	branch.hp -= 50
	var hp: int = branch.hp
	sim.apply_hit(branch, original, branch.move_ids[0])
	check(branch.hp > hp, "a damaging Giga Drain hit restores HP")
	hp = branch.hp
	sim.apply_hit(branch, original, branch.move_ids[0])
	check(branch.hp == hp, "Giga Drain respects its internal recovery cooldown")
	branch.move_cooldowns[branch.move_ids[0]] = 2.9
	branch.current_move_id = branch.move_ids[1]
	sim.resolve_attack(branch)
	check(branch.has_status("partner_speed") and branch.has_status("partner_crit") and is_equal_approx(float(branch.move_cooldowns[branch.move_ids[0]]), 2.25), "Quiver Dance grants speed, critical chance, and a short cooldown refund")
	check(sim.rules.find_signature_card("player", branch.id).get("move_id") == "johto_bellossom_petal_dance", "third stage unlocks Petal Dance")
	branch.state = "idle"
	branch.position = Vector2(220,420)
	original.position = Vector2(220,350)
	branch.speed = 0
	original.speed = 0
	original.hp = 5000
	original.max_hp = 5000
	sim.start_signature(branch, branch.signature_move_id, branch.position)
	var pulses := 0
	var follows := false
	for i in 140:
		sim.step()
		if i == 58:
			branch.position = Vector2(260,420)
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == branch.signature_move_id:
				pulses += 1
				if i > 58:
					follows = follows or event.center == branch.position
	check(pulses == 5 and follows and not sim.field_zones.is_empty(), "Petal Dance sends five mobile pulses and leaves a grass patch")
	var ally = sim.units.get("player_1")
	sim.swap_in("player", ally.id, false)
	sim.summon_partner("player", branch.id, 5.0)
	check(ally.has_status("partner_attack") and ally.has_status("partner_speed") and not original.has_status("partner_attack"), "Helping Hand buffs the allied active unit only")
