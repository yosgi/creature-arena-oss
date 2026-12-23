extends SceneTree

const ContentIndex := preload("res://scripts/progress/content_index.gd")

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	if not cfg.merge_issues.is_empty():
		_fail("loadout merge issues: " + str(cfg.merge_issues))
		return
	var content: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/curated_loadouts_151.json"))
	var forms: Dictionary = content["forms"]
	if forms.size() != 151:
		_fail("expected 151 curated forms")
		return
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_001_151.json"))
	var index = ContentIndex.load_default()
	for form in roster["forms"]:
		var id := String(form["id"])
		var c: Dictionary = cfg.creature(String(form["family_id"]))
		var unit = BattleUnit.new()
		unit.setup("audit", "player", 0, String(form["family_id"]), c)
		unit.apply_stage(c, index.form_stage(id))
		if unit.form_id != id or unit.move_ids.size() != 2:
			_fail(id + " form or move count")
			return
		for mid in unit.move_ids + [unit.partner_skill_id, unit.signature_move_id]:
			if String(mid).begins_with("roster_") or cfg.move(String(mid)).is_empty():
				_fail(id + " template or missing move: " + String(mid))
				return
		var pattern := String(cfg.move(unit.signature_move_id).get("ultimate_pattern", ""))
		if not UltimatePatterns.PATTERNS.has(pattern):
			_fail(id + " ultimate pattern")
			return
	var sim = BattleSim.new(cfg, 88)
	sim.set_tactics_enabled("player", false)
	sim.set_tactics_enabled("opponent", false)
	var active = sim.get_active_unit("player")
	if active == null or active.is_final_stage():
		_fail("fixture must start with a nonfinal active form")
		return
	if not sim.rules.find_signature_card("player", active.id).is_empty():
		_fail("pre-final ultimate card appeared")
		return
	active.state = "idle"
	active.signature_charge = 0.99
	sim.rules._tick_signature(sim, "player", 2.0)
	if not sim.rules.find_signature_card("player", active.id).is_empty() or active.signature_charge != 1.0:
		_fail("pre-final charge or card")
		return
	var saved := sim.snapshot("player")
	var loaded = BattleSim.new(cfg, 88)
	loaded.load_snapshot(saved)
	var restored = loaded.get_active_unit("player")
	if restored.signature_charge != 1.0 or not loaded.rules.find_signature_card("player", restored.id).is_empty():
		_fail("snapshot restored a locked ultimate incorrectly")
		return
	while not restored.is_final_stage():
		loaded.evolve_unit(restored)
	var card: Dictionary = loaded.rules.find_signature_card("player", restored.id)
	if card.is_empty() or String(card["move_id"]) != restored.signature_move_id or restored.signature_charge != 1.0:
		_fail("charged ultimate not unlocked on final evolution")
		return
	# Surf may use the same storm visuals, but a Water move must never freeze.
	var storm = BattleSim.new(cfg, 91)
	var caster = storm.get_active_unit("player")
	var target = storm.get_active_unit("opponent")
	caster.position = Vector2(240, 300)
	target.position = Vector2(240, 240)
	UltimatePatterns.activate(storm, caster, {"move_id": "canon_surf", "center": target.position,
		"direction": Vector2.UP, "radius": 120.0, "length": 200.0, "width": 100.0})
	for i in 100:
		UltimatePatterns.tick(storm)
	for ev in storm.drain_events():
		if String(ev.get("type", "")) == "status_applied" and String(ev.get("status", "")) == "freeze":
			_fail("water storm froze target")
			return
	# Three formerly visual-only profiles must resolve on the intended live forms.
	for assignment in [
		["snorlax", "curated_hyper_beam", "hyper_beam", "laser"],
		["articuno", "curated_blizzard", "blizzard", "storm"],
		["ivysaur", "curated_leech_seed", "leech_seed", ""],
	]:
		var form_id: String = assignment[0]
		var family_id := "bulbasaur" if form_id == "ivysaur" else form_id
		var unit = BattleUnit.new()
		unit.setup("assigned", "player", 0, family_id, cfg.creature(family_id))
		if form_id == "ivysaur":
			unit.apply_stage(cfg.creature(family_id), 2)
		var move_id: String = assignment[1]
		if unit.signature_move_id != move_id and not unit.move_ids.has(move_id):
			_fail(form_id + " has no assigned " + move_id)
			return
		var move: Dictionary = cfg.move(move_id)
		if String(move.get("vfx_profile", "")) != assignment[2] or String(move.get("ultimate_pattern", "")) != assignment[3]:
			_fail(form_id + " move visual or ultimate pattern")
			return
	# Seed damage restores only the damage actually dealt, including near faint.
	var seed_sim = BattleSim.new(cfg, 934)
	var seeder = seed_sim.get_active_unit("player")
	var victim = seed_sim.get_active_unit("opponent")
	seeder.state = "idle"
	victim.state = "idle"
	seeder.hp = seeder.max_hp - 30
	victim.hp = 3
	# Delivered like the other powder moves: the status cast path, within range of the target.
	victim.position = seeder.position + Vector2(120, 0)
	seeder.target_id = victim.id
	seed_sim._resolve_status_skill(seeder, "curated_leech_seed", cfg.move("curated_leech_seed"))
	if not victim.has_status("seeded") or victim.hp != 3:
		_fail("leech seed did not apply")
		return
	var initial_hp: int = seeder.hp
	for i in 30:
		seed_sim._tick_statuses()
	if victim.hp >= 3 or seeder.hp - initial_hp != 3 - victim.hp:
		_fail("leech seed did not transfer actual damage")
		return
	# immune_types must be an array of known lower-case type names; a typo would silently grant no immunity.
	var known_types: Dictionary = {}
	for fam in cfg.data.get("creatures", {}):
		var c: Dictionary = cfg.creature(str(fam))
		known_types[str(c.get("type", ""))] = true
		known_types[str(c.get("secondary_type", ""))] = true
	for sid in cfg.data.get("statuses", {}):
		var imm: Variant = (cfg.data["statuses"][sid] as Dictionary).get("immune_types", [])
		if not imm is Array:
			_fail("status %s immune_types is not an array" % sid)
			return
		for t in imm:
			if not known_types.has(str(t)) or str(t) == "":
				_fail("status %s immune_types has unknown type %s" % [sid, t])
				return
	# Canon: Grass types (primary or secondary) cannot be seeded, and the AI does not spend the move on them.
	for grass_family in ["oddish", "paras"]:
		var grass_sim = BattleSim.new(cfg, 935, {}, {"mode": "1v1", "seats": [
			{"side": "player", "roster": ["bulbasaur"], "start_stage": 2},
			{"side": "opponent", "roster": [grass_family], "start_stage": 1}]})
		var g_seeder = grass_sim.get_active_unit("player")
		var g_victim = grass_sim.get_active_unit("opponent")
		if g_victim.type != "grass" and g_victim.secondary_type != "grass":
			_fail(grass_family + " is not grass-typed")
			return
		g_seeder.state = "idle"
		g_victim.state = "idle"
		g_victim.position = g_seeder.position + Vector2(120, 0)
		g_seeder.target_id = g_victim.id
		grass_sim.drain_events()
		grass_sim._resolve_status_skill(g_seeder, "curated_leech_seed", cfg.move("curated_leech_seed"))
		if g_victim.has_status("seeded") or grass_sim.apply_status(g_victim, "seeded", 0.0, g_seeder.id, "curated_leech_seed"):
			_fail("leech seed applied to grass-type " + grass_family)
			return
		for ev in grass_sim.drain_events():
			if String(ev.get("type", "")) == "status_applied":
				_fail("grass immunity still emitted status_applied")
				return
		if grass_sim._unit_ai._status_useful(grass_sim, g_victim, "seeded", true):
			_fail("AI still considers leech seed useful on grass-type " + grass_family)
			return
	print("PASS test_curated_loadouts_151: 151 forms, no generic moves, evolution unlock and snapshot")
	quit(0)

func _fail(message: String) -> void:
	printerr("FAIL test_curated_loadouts_151: " + message)
	quit(1)
