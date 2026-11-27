extends SceneTree

const Config := preload("res://scripts/battle/battle_config.gd")
const Sim := preload("res://scripts/battle/battle_sim.gd")
const Training := preload("res://scripts/app/training_session.gd")
const Attacks := preload("res://scripts/battle/attack_patterns.gd")
const Ultimate := preload("res://scripts/battle/ultimate_patterns.gd")
const Followups := preload("res://scripts/battle/move_followups.gd")

const FAMILIES := {
	"treecko": ["treecko", "grovyle", "sceptile"],
	"torchic": ["torchic", "combusken", "blaziken"],
	"mudkip": ["mudkip", "marshtomp", "swampert"],
	"ralts": ["ralts", "kirlia", "gardevoir"],
	"bagon": ["bagon", "shelgon", "salamence"],
	"absol": ["absol"],
}
var cfg
var failures := 0


func _initialize() -> void:
	var base = Config.load_default()
	cfg = base.for_adventure()
	var training = Training.new(base)
	for family in FAMILIES:
		var forms: Array = FAMILIES[family]
		check(training.content.adventure_allows(family), "%s is released in Adventure" % family)
		for form in forms:
			check(training.can_select_form(form), "%s is playable in Training" % form)
		var sim = duel(family, 110.0)
		var actor = sim.get_active_unit("player")
		check(actor.form_id == forms.back() and actor.move_ids.size() == 3, "%s has a full Adventure kit" % family)
		check(not cfg.move(actor.signature_move_id).is_empty(), "%s has an ultimate" % family)
	training.dispose()
	_leaf_trail()
	_kick()
	_mudflat()
	_prism()
	_dive()
	check(cfg.move("adventure_hoenn_shadow_wait").get("defense_followup") == "hoenn_shadow_answer", "Absol uses the existing verified dodge counter")
	print("Hoenn first six routes: %d failures" % failures)
	quit(1 if failures else 0)


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label)


func duel(family: String, distance: float):
	var sim = Sim.new(cfg, 25211, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [family], "start_stage": FAMILIES[family].size()},
		{"side": "opponent", "roster": ["snorlax"], "start_stage": 1},
	]})
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	a.position = Vector2(150, 230)
	a.state = "idle"
	a.facing = Vector2.RIGHT
	a.target_id = b.id
	b.position = a.position + Vector2(distance, 0)
	b.state = "idle"
	sim.drain_events()
	return sim


func dash(sim, actor, foe, mid: String, sidestep := false) -> void:
	actor.current_move_id = mid
	actor.target_id = foe.id
	actor.state = "attacking"
	sim._unit_ai._start_dash(sim, actor, cfg.move(mid))
	if sidestep:
		foe.position += Vector2(0, 100)
	for i in 24:
		if actor.current_move_id.is_empty():
			break
		sim._unit_ai._dash_step(sim, actor, sim.tick_delta)


func _leaf_trail() -> void:
	var sim = duel("treecko", 102.0)
	var actor = sim.get_active_unit("player")
	var foe = sim.get_active_unit("opponent")
	dash(sim, actor, foe, "hoenn_leaf_dash", true)
	var lane: Dictionary = {}
	for shape in sim.telegraphs:
		if shape.get("dash_trail", false):
			lane = shape
	check(not lane.is_empty(), "Sceptile queues a leaf trail after its dash")
	if lane.is_empty():
		return
	check(Vector2(lane["center"]).distance_to(Vector2(150, 230)) > 30.0, "the trail covers Sceptile's actual dash")
	foe.position = lane["center"]
	var hp: int = foe.hp
	for i in ceili(float(lane["windup"]) / sim.tick_delta) + 1:
		sim._update_telegraphs()
	check(foe.hp < hp, "stepping into the delayed trail causes damage")


func _kick() -> void:
	var mid := "hoenn_flame_kick"
	var sim = duel("torchic", 92.0)
	var actor = sim.get_active_unit("player")
	var foe = sim.get_active_unit("opponent")
	dash(sim, actor, foe, mid)
	check(actor.identity_state["move_followup"].has("pending"), "a clean kick queues a second kick")
	var hp: int = foe.hp
	for i in 12:
		sim.tick += 1
		Followups.tick(sim, actor)
	check(foe.hp < hp, "the second kick hits a foe who stays in range")
	sim = duel("torchic", 92.0)
	actor = sim.get_active_unit("player")
	foe = sim.get_active_unit("opponent")
	dash(sim, actor, foe, mid, true)
	check(actor.state == "recovering" and not actor.identity_state["move_followup"].has("pending"),
		"a missed kick enters recovery without a second kick")


func _mudflat() -> void:
	var sim = duel("mudkip", 80.0)
	var actor = sim.get_active_unit("player")
	var foe = sim.get_active_unit("opponent")
	var mid := "adventure_hoenn_mudflat"
	Attacks.resolve(sim, actor, mid, cfg.move(mid), cfg.attack_pattern(actor.form_id, mid))
	for i in 18:
		sim._update_telegraphs()
	check(sim.field_zones.size() == 1 and sim.field_zones[0]["kind"] == "mudflat", "mud lands and leaves a field")
	if sim.field_zones.is_empty():
		return
	foe.position = sim.field_zones[0]["center"]
	actor.position = foe.position
	check(is_equal_approx(Ultimate.speed_mult(sim, foe), 0.70), "mud slows an enemy inside the field")
	check(is_equal_approx(Ultimate.speed_mult(sim, actor), 1.0), "the caster can move across its own mud")


func _prism() -> void:
	var sim = duel("ralts", 76.0)
	var caster = sim.get_active_unit("player")
	var foe = sim.get_active_unit("opponent")
	var ward := "hoenn_prism_ward"
	Attacks.resolve(sim, caster, ward, cfg.move(ward), cfg.attack_pattern(caster.form_id, ward))
	check(caster.has_shield(), "Prism Ward applies a real shield")
	var spell := "adventure_water_ribbon"
	sim._launch_projectile(foe, caster.position, Vector2.ZERO, caster.id, spell, cfg.move(spell), 0.0, 1.0, 7.0, "", {"kind": "dart", "shape": "droplet"})
	var shot: Dictionary = sim.projectiles.back()
	shot["position"] = caster.position + Vector2(35, 0)
	var intercept := "adventure_hoenn_prism_intercept"
	Attacks.resolve(sim, caster, intercept, cfg.move(intercept), cfg.attack_pattern(caster.form_id, intercept))
	check(shot["side"] == caster.side, "Prism Intercept reverses the incoming projectile")
	check(sim._unit_ai._mem(caster).has("defense_followup"), "a clean Prism Intercept opens the countercast")

	sim = duel("ralts", 126.0)
	caster = sim.get_active_unit("player")
	foe = sim.get_active_unit("opponent")
	var hp: int = foe.hp
	var reply := "hoenn_prism_reply"
	Attacks.resolve(sim, caster, reply, cfg.move(reply), cfg.attack_pattern(caster.form_id, reply))
	for tick in 24:
		sim._update_projectiles()
	check(foe.hp < hp, "Prism Reply curves back toward a target at regular attack distance")


func _dive() -> void:
	var sim = duel("bagon", 165.0)
	var actor = sim.get_active_unit("player")
	var foe = sim.get_active_unit("opponent")
	var mid := "hoenn_crescent_dive"
	var starting_y: float = actor.position.y
	var hp: int = foe.hp
	sim.start_signature(actor, mid, foe.position)
	for i in ceili(float(cfg.move(mid)["windup"]) / sim.tick_delta) + 2:
		sim._update_telegraphs()
	for i in 10:
		Ultimate.tick(sim)
	check(absf(actor.position.y - starting_y) > 32.0 and foe.hp == hp, "Salamence arcs away from the landing line before dealing damage")
	for i in 20:
		Ultimate.tick(sim)
	check(foe.hp < hp and actor.position.distance_to(foe.position) < 12.0, "Salamence hits at the marked landing point")
