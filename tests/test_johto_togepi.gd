extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var idx = ContentIndex.load_default()
	check(cfg.merge_issues.is_empty() and idx.validate().is_empty(), "the authored family and rare egg pool validate")
	check(idx.forms_of_family("togepi") == ["togepi", "togetic"] and idx.tier_of_family("togepi") == "rare", "the Johto family has two stages and a rare egg")
	var sprites := SpriteLibrary.new()
	for form in ["togepi", "togetic"]:
		var sprite = sprites.get_sprite_set(String(idx.form(form).sprite_dir), Color.WHITE)
		check(not sprite.is_placeholder and sprite.get_anim("walk").frame_count > 0, "%s uses its own animation" % form)
	var sim = BattleSim.new(cfg, 17501, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["togepi","pikachu","totodile"]},
		{"side":"a2","team":"A","roster":["sentret","togepi","spinarak"]},
		{"side":"b1","team":"B","roster":["charmander","squirtle","rattata"]},
		{"side":"b2","team":"B","roster":["bulbasaur","chinchou","cyndaquil"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var battler = sim.get_active_unit(side)
		battler.state = "idle"
		battler.speed = 0
		battler.action_cooldown = 120
	var unit = sim.get_active_unit("a1")
	var mate = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	unit.position = Vector2(210,400)
	mate.position = Vector2(260,400)
	rival.position = Vector2(210,285)
	unit.signature_charge = 1.0
	check(sim.rules.find_signature_card("a1", unit.id).is_empty(), "Togepi saves its charge for Togetic")
	unit.current_move_id = unit.move_ids[1]
	sim.resolve_attack(unit)
	check(unit.has_status("crit_guard") and mate.has_status("crit_guard") and not rival.has_status("crit_guard"), "Safeguard blocks crits on nearby allies only")
	mate.hp = int(mate.max_hp * .55)
	sim.evolve_unit(unit)
	check(unit.form_id == "togetic" and unit.secondary_type == "flying" and unit.move_ids.size() == 2, "Togetic gains Flying type and keeps two skills")
	sim.apply_hit(unit, rival, unit.move_ids[0])
	check(mate.has_status("partner_speed") and not unit.has_status("partner_speed"), "Fairy Wind speeds the weakest ally")
	unit.current_move_id = unit.move_ids[1]
	sim.resolve_attack(unit)
	check(unit.has_status("partner_guard") and mate.has_status("partner_guard"), "Togetic's Safeguard adds mitigation")
	check(sim.rules.find_signature_card("a1", unit.id).get("move_id") == unit.signature_move_id, "evolution unlocks the banked Ancient Power")
	sim.summon_partner("a2", "a2_1", 5.0)
	check(mate.has_shield() and is_equal_approx(mate.shield_reduction, .24), "Follow Me protects the weakest active ally on entry")
	var partner = sim.units["a2_1"]
	partner.current_move_id = partner.partner_skill_id
	sim.resolve_attack(partner)
	check(sim.is_taunting(partner), "the partner can redirect attention to itself")
	rival.hp = 10000
	rival.max_hp = 10000
	var center: Vector2 = rival.position
	sim.start_signature(unit, unit.signature_move_id, center)
	var burst := false
	for i in 86:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == unit.signature_move_id:
				burst = event.center == center
	check(burst and rival.hp < 10000 and sim.field_zones[0].kind == "rock", "Ancient Power erupts at the marked point and leaves rock terrain")
	if failures == 0:
		print("PASS test_johto_togepi")
	quit(failures)
