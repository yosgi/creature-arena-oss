extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")

var cfg
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	cfg = BattleConfig.load_default()
	var idx = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and idx.validate().is_empty(), "cross-generation family merges into the shared catalog")
	check(idx.forms_of_family("zubat") == ["zubat", "golbat", "crobat"] and int(idx.form("crobat").dex) == 169, "Crobat is stage three of the original family")
	check(not idx.has_family("crobat") and idx.tier_of_family("zubat") == "common", "no separate Crobat unlock or egg entry")
	var sprites := SpriteLibrary.new()
	var sprite = sprites.get_sprite_set(String(idx.form("crobat").sprite_dir), Color.WHITE)
	check(not sprite.is_placeholder and sprite.get_anim("walk").frame_count > 0, "Crobat has its own walk animation")
	var vfx := VfxLibrary.new()
	var approach: Dictionary = cfg.move("johto_crobat_acrobatics")
	check(vfx.resolve_id("johto_crobat_acrobatics", approach) == "johto_crobat_flight", "Crobat uses its own approach effects")
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		for field in ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner", "evolve"]:
			check(Loc.has_key("identity.crobat." + field), "Crobat has %s text in %s" % [field, locale])
	var old := {"unlocked":["zubat", "pikachu", "charmander", "squirtle"], "team":["zubat", "pikachu", "charmander"],
		"online_team":["pikachu", "squirtle", "zubat"]}
	var restored: Dictionary = SaveStore.sanitize(old, idx)
	check(restored.unlocked.has("zubat") and restored.team == old.team and restored.online_team == old.online_team, "older Zubat unlock and both team orders survive")
	_test_battle()
	_test_dodge_and_counter()
	if failures == 0:
		print("PASS test_johto_crobat")
	quit(failures)

func _test_battle() -> void:
	var sim = BattleSim.new(cfg, 16911, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["zubat","spinarak","ledyba"]},
		{"side":"opponent","roster":["squirtle","bulbasaur","charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
	var unit = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	check(unit.form_id == "zubat" and unit.move_ids.any(func(mid): return cfg.base_move_id(mid) == "canon_air_cutter"), "Zubat retains its opening kit")
	unit.signature_charge = 1.0
	sim.evolve_unit(unit)
	check(unit.form_id == "golbat" and unit.move_ids.any(func(mid): return cfg.base_move_id(mid) == "canon_air_slash"), "Golbat retains its ordinary moves")
	check(unit.signature_charge == 1.0 and sim.rules.find_signature_card("player", unit.id).is_empty(), "Golbat holds its charge for Crobat")
	var old_speed: float = unit.speed
	sim.evolve_unit(unit)
	check(unit.form_id == "crobat" and unit.move_ids.size() == 2 and unit.speed > old_speed, "stage three has distinct moves and is faster")
	var card: Dictionary = sim.rules.find_signature_card("player", unit.id)
	check(not card.is_empty() and card.get("move_id") == "johto_crobat_venoshock", "Crobat receives the saved ultimate charge")
	unit.state = "idle"
	rival.state = "idle"
	unit.position = Vector2(240, 400)
	rival.position = unit.position + Vector2(0, -unit.radius-rival.radius-100)
	var ai := UnitAI.new()
	var hp: int = rival.hp
	ai._start_attack(sim, unit, ai._target_info(sim, rival.id), unit.move_ids[1])
	for tick in 30:
		ai.update(sim, unit, 1.0/30.0)
		if unit.current_move_id == "":
			break
	check(rival.hp < hp and unit.position.distance_to(rival.position) <= unit.radius + rival.radius + 10, "Acrobatics closes the distance and deals contact damage")
	check(unit.identity_state.get("motion", {}).has("vx") and absf(float(unit.identity_state["motion"].get("vx", 0.0))) > 0.0, "Acrobatics sweeps sideways after contact")
	sim.apply_hit(unit, rival, unit.move_ids[0])
	check(rival.has_status("toxic"), "Poison Fang primes Venoshock")
	unit.move_ids.clear()
	rival.move_ids.clear()
	unit.speed = 0
	rival.speed = 0
	rival.hp = 10000
	rival.max_hp = 10000
	unit.state = "idle"
	sim.start_signature(unit, unit.signature_move_id, rival.position)
	var bonus := false
	var burst := false
	for i in 84:
		sim.step()
		for event in sim.drain_events():
			if event.get("rule_id") == "crobat_venoshock_bonus":
				bonus = true
			if event.type == "ultimate_pulse" and event.move_id == unit.signature_move_id:
				burst = true
	check(bonus and burst, "marked poison gains the conditional first-hit bonus and delayed burst")


func _test_dodge_and_counter() -> void:
	var sim = BattleSim.new(cfg, 16912, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["zubat","spinarak","ledyba"]},
		{"side":"opponent","roster":["murkrow","bulbasaur","charmander"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
	var bat = sim.get_active_unit("player")
	var bird = sim.get_active_unit("opponent")
	sim.evolve_unit(bat)
	sim.evolve_unit(bat)
	bat.state = "idle"
	bird.state = "idle"
	bird.action_cooldown = 99.0
	bat.position = Vector2(230, 380)
	bird.position = Vector2(230, 255)
	var ai = sim._unit_ai
	ai._start_attack(sim, bat, ai._target_info(sim, bird.id), bat.move_ids[1])
	# Move sideways during the windup, just outside the charge's contact width.
	bird.position.x += bat.radius + bird.radius + 12.0
	var bird_hp: int = bird.hp
	var missed := false
	for i in 40:
		ai.update(sim, bat, sim.tick_delta)
		for event in sim.drain_events():
			missed = missed or (event.type == "dash_missed" and event.unit_id == bat.id)
		if missed:
			break
	check(missed and bird.hp == bird_hp and is_equal_approx(bat.position.x, 230.0), "sidestep evades the fixed charge during windup")
	check(bat.state == "recovering" and bat.is_targetable(), "a missed charge leaves a targetable recovery window")
	if not missed:
		return
	bird.action_cooldown = 0.5
	bird.position = bat.position + Vector2(bat.radius + bird.radius + 27.0, 0.0)
	var bat_hp: int = bat.hp
	var counter := false
	for i in 16:
		sim.step()
		for event in sim.drain_events():
			counter = counter or (event.type == "attack_started" and event.unit_id == bird.id and bool(event.get("counter", false)))
	check(counter and bat.hp < bat_hp and bat.state == "recovering", "Murkrow chooses a follow-up that lands during recovery")
