extends SceneTree

const Config := preload("res://scripts/battle/battle_config.gd")
const Training := preload("res://scripts/app/training_session.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const Progress := preload("res://scripts/progress/progress_service.gd")
const Solo := preload("res://scripts/app/solo_session.gd")
const PveRules := preload("res://scripts/progress/pve_rules.gd")
const Finals := [
	"rayquaza", "flygon", "metagross", "jirachi", "milotic", "aggron", "latias", "altaria",
	"kyogre", "mawile", "breloom", "latios", "groudon", "deoxys", "banette", "sableye",
]

var failures := 0


func _initialize() -> void:
	var base = Config.load_default()
	var public = base.for_adventure()
	var training := Training.new(base)
	training.start()
	var content = training.content
	var encounters := PveRules.load_data()
	check(bool(encounters.get("ok", false)), "encounter data accepts the new families")
	check(content.load_errors.is_empty(), "content index loads with the expansion")
	var forms := 0
	for form: String in Finals:
		var family: String = content.family_of(form)
		var family_forms: Array = content.forms_of_family(family)
		check(not family_forms.is_empty() and family_forms.back() == form, "%s is the final form" % form)
		var members: Array = encounters.get("data", {}).get("procedural", {}).get("pools", {}).get(content.family_tier.get(family, ""), [])
		check(members.has(family), "%s has encounter data for the developer preview" % family)
		check(not content.adventure_allows(family), "%s is gated from the public Adventure pool" % family)
		for stage in family_forms:
			check(training.can_select_form(stage), "%s can be selected in Training" % stage)
			forms += 1
		check(training.set_fighter("player", form), "%s loads in a Training battle" % form)
		var actor = training.sim.get_active_unit("player")
		check(actor.form_id == form and actor.move_ids.size() == 3, "%s has three regular slots" % form)
		check(public.creature(family).get("moves", []).size() == 2, "%s keeps the preview slot out of the public configuration" % form)
		for move_id: String in Array(actor.move_ids) + [actor.signature_move_id]:
			check(not training.config.move(move_id).is_empty(), "%s resolves to a move definition" % move_id)
			for lang in ["zh_CN", "en"]:
				Loc.set_locale(lang)
				check(Loc.has_key("move.%s.desc" % move_id), "%s has a %s description" % [move_id, lang])
		check(not training.config.move(actor.signature_move_id).get("ultimate_pattern", "").is_empty(), "%s has an ultimate pattern" % form)
	check(forms == 26, "all requested routes and pre-evolutions are registered")
	_magnetic_pull(training)
	_marked_fork(training)
	training.dispose()
	_check_developer_adventure(base)
	if failures == 0:
		print("PASS test_hoenn_popular_routes: 16 kits and 26 forms")
	quit(1 if failures > 0 else 0)


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)


func _ready_duel(training: Training, actor_form: String, gap: float) -> Array:
	training.set_fighter("player", actor_form)
	var sim = training.sim
	var actor = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	actor.position = Vector2(200, 230)
	actor.facing = Vector2.RIGHT
	actor.target_id = target.id
	actor.state = "idle"
	target.position = actor.position + Vector2(gap, 0)
	target.state = "idle"
	sim.drain_events()
	return [sim, actor, target]


func _magnetic_pull(training: Training) -> void:
	var duel := _ready_duel(training, "metagross", 105.0)
	var sim = duel[0]
	var actor = duel[1]
	var target = duel[2]
	var mid := "hoenn_magnetic_grip"
	AttackPatterns.resolve(sim, actor, mid, sim.config.move(mid), sim.config.attack_pattern(actor.form_id, mid))
	var found_pull := false
	for event: Dictionary in sim.drain_events():
		if event.get("type") == "knockback" and event.get("kind") == "pull":
			found_pull = true
			check(Vector2(event["to"]).distance_to(actor.position) < Vector2(event["from"]).distance_to(actor.position), "Magnetic Grip pulls inward")
			check(Vector2(event["to"]).distance_to(actor.position) + 0.01 >= actor.radius + target.radius, "Magnetic Grip leaves room for both bodies")
	check(found_pull, "Magnetic Grip emits a displacement when it connects")


func _marked_fork(training: Training) -> void:
	var duel := _ready_duel(training, "banette", 167.0)
	var sim = duel[0]
	var actor = duel[1]
	var target = duel[2]
	var mid := "hoenn_loose_thread"
	var move: Dictionary = sim.config.move(mid)
	var profile: Dictionary = sim.config.attack_pattern(actor.form_id, mid)
	for count in [2, 4]:
		if count == 4:
			sim.apply_status(target, "mark", 3.0, actor.id)
		AttackPatterns.resolve(sim, actor, mid, move, profile)
		for step in 7:
			sim._update_projectiles()
		check(sim.projectiles.size() == count, "Banette splits into %d shots" % count)
		sim.projectiles.clear()


func _check_developer_adventure(base) -> void:
	var progress = Progress.create_developer()
	var team := ["beldum", "trapinch", "latias"]
	check(progress.set_team(team)["ok"], "the development team accepts the new routes")
	var result: Dictionary = progress.begin_pve("normal")
	check(result.get("ok", false), "a developer Adventure match can start")
	if not result.get("ok", false):
		return
	var session := Solo.new(base)
	session.setup_pve(progress, result)
	session.start()
	var sim = session.sim
	check(sim != null and sim.config.creature("beldum").get("moves", []).has("adventure_hoenn_iron_clamp"),
		"developer Adventure loads the full Hoenn kit")
	session.dispose()
