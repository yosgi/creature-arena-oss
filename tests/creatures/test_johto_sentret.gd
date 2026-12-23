extends SceneTree

const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const CI := preload("res://scripts/progress/content_index.gd")
const Store := preload("res://scripts/progress/save_store.gd")
const PvE := preload("res://scripts/progress/pve_rules.gd")
const Sprites := preload("res://scripts/view/sprite_library.gd")
const Vfx := preload("res://scripts/view/vfx_library.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var cfg
var failed := 0

func _initialize() -> void:
	cfg = BC.load_default()
	check(cfg.merge_issues.is_empty(), "content merges without fallback")
	_test_catalog()
	_test_scout()
	_test_flank()
	_test_voice_and_support()
	if failed == 0:
		print("PASS test_johto_sentret")
	quit(failed)

func check(ok: bool, reason: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL: ", reason)

func duel(lead: String = "sentret", rival: String = "squirtle"):
	var ally := "pikachu" if lead == "sentret" else "sentret"
	var sim = BS.new(cfg, 16102, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":[lead, ally, "chikorita"]},
		{"side":"opponent","roster":[rival, "charmander", "bulbasaur"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
	for side in ["player", "opponent"]:
		sim.get_active_unit(side).state = "idle"
	return sim

func _test_catalog() -> void:
	var idx = CI.load_default()
	check(idx.forms[160].id == "sentret" and idx.forms[161].id == "furret", "national dex order includes both distinct forms")
	check(idx.tier_of_family("sentret") == "common", "one common egg unlocks the family")
	check(not Store.sanitize({}, idx).unlocked.has("sentret"), "Sentret is not granted by starter migration")
	check(PvE.load_data().data.procedural.pools.common.has("sentret"), "available in randomized adventure opponents")
	var sprites := Sprites.new()
	var vfx := Vfx.new()
	var sim = duel()
	var unit = sim.get_active_unit("player")
	var early_speed: float = unit.speed
	for id in ["sentret", "furret"]:
		check(unit.form_id == id and unit.role == "speedster" and unit.move_ids.size() == 2, "%s has exactly two ordinary moves" % id)
		var sprite = sprites.get_sprite_set(String(idx.form(id).sprite_dir), Color.WHITE)
		check(not sprite.is_placeholder, "%s has distinct art" % id)
		for action in Sprites.ANIM_NAMES:
			var animation = sprite.get_anim(action)
			check(animation != null and animation.frame_count > 0, "%s has a %s animation" % [id, action])
		for mid in unit.move_ids + [unit.signature_move_id, unit.partner_skill_id]:
			var move: Dictionary = cfg.move(mid)
			check(Loc.has_key("move."+mid+".desc") and vfx.resolve_id(mid, move) == move.vfx_profile, "%s has readable text and assigned VFX" % mid)
		if id == "sentret":
			unit.signature_charge = 1.0
			check(sim.rules.find_signature_card("player", unit.id).is_empty(), "Sentret can charge but cannot cast")
			sim.evolve_unit(unit)
	check(unit.speed > early_speed * 1.2, "Furret evolution noticeably increases movement speed")

func _test_scout() -> void:
	var sim = duel()
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	check(not target.has_status("slow"), "no free slow on entry")
	check(sim.apply_hit(unit, target, unit.move_ids[1]) > 0 and target.has_status("slow"), "Mud-Slap slow requires a damaging hit")
	sim.drain_events()
	sim.apply_hit(unit, target, unit.move_ids[0])
	var procs := 0
	for ev in sim.drain_events():
		if ev.get("rule_id") == "sentret_mud_followup":
			procs += 1
	check(procs == 1, "Quick Attack earns a single bonus on a slowed enemy")
	var immune_sim = duel("sentret", "pidgey")
	var bird = immune_sim.get_active_unit("opponent")
	immune_sim.apply_hit(immune_sim.get_active_unit("player"), bird, unit.move_ids[1])
	check(bird.has_status("slow"), "resisted Mud-Slap still applies its slow")

func _test_flank() -> void:
	var sim = duel()
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	sim.evolve_unit(unit)
	unit.state = "idle"
	unit.position = Vector2(240, 400)
	target.position = Vector2(240, 350)
	var before: Vector2 = target.position
	sim.apply_hit(unit, target, unit.move_ids[1])
	var end := unit.position as Vector2
	for ev in sim.drain_events():
		if ev.type == "identity_proc" and ev.get("rule_id") == "furret_side_step":
			end = ev.get("to", end)
	check(is_equal_approx(end.y, 400.0) and absf(end.x - 240.0) > 50.0, "U-turn creates a bounded sideways motion")
	check(target.position == before, "U-turn does not push the enemy out of melee range")
	sim.apply_hit(unit, target, unit.move_ids[0])
	check(target.has_status("attack_down_1"), "Knock Off weakens Attack")

func _test_voice_and_support() -> void:
	var sim = duel()
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	sim.evolve_unit(unit)
	unit.state = "idle"
	unit.position = Vector2(240, 390)
	target.position = Vector2(240, 335)
	unit.move_ids.clear()
	target.move_ids.clear()
	unit.speed = 0
	target.speed = 0
	target.hp = 10000
	target.max_hp = 10000
	check(sim.best_signature_aim(unit, unit.signature_move_id).get("point") == unit.position, "AI can use a centered cast across its full warning area")
	var saved_type: String = target.type
	target.type = "ghost"
	check(sim.best_signature_aim(unit, unit.signature_move_id).get("point") == unit.position, "AI can use Hyper Voice against a heavily resistant target")
	target.type = saved_type
	var tele: Dictionary = sim.start_signature(unit, unit.signature_move_id, unit.position)
	check(tele.center == unit.position and is_equal_approx(float(tele.radius),84.0), "Hyper Voice starts with an honest centered telegraph")
	var radii: Array[int] = []
	for i in 135:
		sim.step()
		for ev in sim.drain_events():
			if ev.type == "ultimate_pulse" and ev.get("pattern") == "ring":
				radii.append(int(ev.radius))
	check(radii == [42,66,90,114,138], "Hyper Voice sends exactly five expanding waves")
	check(target.hp < 10000, "waves damage units in range")
	var partner_sim = duel("pikachu")
	var ally = partner_sim.get_active_unit("player")
	partner_sim.summon_partner("player","player_1",5.0)
	check(ally.has_status("partner_speed") and ally.has_status("partner_haste"), "Baton Pass boosts the main battler")
	check(partner_sim.get_active_unit("player") == ally, "Baton Pass never swaps out the main battler")
