extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var config
var failures := 0

func _initialize() -> void:
	config = BattleConfig.load_default()
	check(config.merge_issues.is_empty(), "catalog and identity merge cleanly")
	_test_forms()
	_test_hypnosis()
	_test_close_wind()
	_test_hurricane()
	_test_feather_dance()
	if failures == 0:
		print("PASS test_johto_hoothoot")
	quit(failures)

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)

func battle(lead: String = "hoothoot"):
	var partner := "bulbasaur" if lead == "hoothoot" else "hoothoot"
	var sim = BattleSim.new(config, 16342, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":[lead, partner, "chikorita"]},
		{"side":"opponent","roster":["squirtle", "charmander", "rattata"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
	var caster = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	caster.state = "idle"
	rival.state = "idle"
	caster.position = Vector2(240, 400)
	rival.position = Vector2(240, 285)
	return sim

func _test_forms() -> void:
	var index = ContentIndex.load_default()
	var sprites := SpriteLibrary.new()
	var sim = battle()
	var unit = sim.get_active_unit("player")
	check(index.tier_of_family("hoothoot") == "common" and not index.starter_families.has("hoothoot"), "Hoothoot hatches from ordinary eggs")
	for form in ["hoothoot", "noctowl"]:
		var entry: Dictionary = index.form(form)
		var sprite = sprites.get_sprite_set(String(entry.sprite_dir), Color.WHITE)
		check(not sprite.is_placeholder, "%s uses its own sprite" % form)
		for action in SpriteLibrary.ANIM_NAMES:
			var anim = sprite.get_anim(action)
			check(anim != null and anim.frame_count > 0, "%s has a %s animation" % [form, action])
		check(unit.form_id == form and unit.move_ids.size() == 2 and unit.type == "normal" and unit.secondary_type == "flying", "%s keeps its two slots and both types" % form)
		for id in unit.move_ids + [unit.partner_skill_id, unit.signature_move_id]:
			check(Loc.has_key("move." + id + ".desc"), "%s has a player-facing move description" % id)
		if form == "hoothoot":
			unit.signature_charge = 1.0
			check(sim.rules.find_signature_card("player", unit.id).is_empty(), "charge is held until final evolution")
			sim.evolve_unit(unit)

func _test_hypnosis() -> void:
	var sim = battle()
	var owl = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	var original_hp: int = rival.hp
	owl.current_move_id = owl.move_ids[1]
	owl.target_id = rival.id
	var near: Vector2 = rival.position
	rival.position = Vector2(240, 120)
	sim.resolve_attack(owl)
	check(not rival.has_status("sleep") and not owl.has_status("partner_speed"), "stepping out of range avoids Hypnosis and denies the followup speed")
	rival.position = near
	sim.resolve_attack(owl)
	check(rival.has_status("sleep") and rival.hp == original_hp, "Hypnosis creates an opening without dealing damage")
	check(is_equal_approx(float(rival.statuses.get("sleep", 0.0)), 0.85), "sleep is intentionally short")
	check(owl.has_status("partner_speed"), "a successful Hypnosis grants Hoothoot its brief movement boost")
	sim.apply_hit(owl, rival, owl.move_ids[0])
	check(not rival.has_status("sleep"), "damage wakes the target")

func _test_close_wind() -> void:
	var sim = battle()
	var owl = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.evolve_unit(owl)
	rival.position = Vector2(240, 204)
	sim.apply_hit(owl, rival, owl.move_ids[0])
	check(not rival.has_status("slow"), "long-range Air Slash deals damage without the close-range rider")
	rival.position = Vector2(240, 315)
	sim.apply_hit(owl, rival, owl.move_ids[0])
	check(rival.has_status("slow"), "close-range Air Slash slows a pursuer")

func _test_hurricane() -> void:
	var sim = battle()
	var owl = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.evolve_unit(owl)
	owl.state = "idle"
	owl.speed = 0
	rival.speed = 0
	owl.move_ids.clear()
	rival.move_ids.clear()
	rival.hp = 10000
	rival.max_hp = 10000
	var center: Vector2 = rival.position
	sim.start_signature(owl, owl.signature_move_id, center)
	var pulses := 0
	var early_slow := false
	for i in 132:
		sim.step()
		early_slow = early_slow or rival.has_status("slow")
		for ev in sim.drain_events():
			if ev.type == "ultimate_pulse" and ev.move_id == owl.signature_move_id:
				pulses += 1
				check(ev.center == center and is_equal_approx(float(ev.radius), 120.0), "storm keeps its warning's location and radius")
	check(pulses == 5 and rival.hp < 10000, "Hurricane deals repeated damage")
	check(early_slow and not rival.has_status("freeze"), "wind slows without freezing")

func _test_feather_dance() -> void:
	var sim = battle("pikachu")
	var main = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	sim.summon_partner("player", "player_1", 5.0)
	check(rival.has_status("attack_down_1") and rival.has_status("slow"), "Feather Dance weakens the opposing battler on entry")
	check(not main.has_status("attack_down_1") and not main.has_status("slow"), "Feather Dance never weakens the allied battler")
