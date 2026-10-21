extends SceneTree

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
	for form in roster["forms"]:
		var id := String(form["id"])
		var c: Dictionary = cfg.creature(String(form["family_id"]))
		var unit = BattleUnit.new()
		unit.setup("audit", "player", 0, String(form["family_id"]), c)
		unit.apply_stage(c, int(form["stage"]))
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
	# 同一场地风暴表现可用于冲浪；水属性绝不能触发冰冻。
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
	print("PASS test_curated_loadouts_151: 151 forms, no generic moves, evolution unlock and snapshot")
	quit(0)

func _fail(message: String) -> void:
	printerr("FAIL test_curated_loadouts_151: " + message)
	quit(1)
