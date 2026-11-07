extends SceneTree
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const UA := preload("res://scripts/battle/unit_ai.gd")
const CI := preload("res://scripts/progress/content_index.gd")
const Store := preload("res://scripts/progress/save_store.gd")
const SL := preload("res://scripts/view/sprite_library.gd")
const VL := preload("res://scripts/view/vfx_library.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
var cfg
var checks := 0
var failures: Array[String] = []
func _initialize() -> void:
	cfg = BC.load_default()
	check(cfg.merge_issues.is_empty(), "all Johto content merges without fallback")
	_test_forms_and_unlocks()
	_test_pursuit_combo()
	_test_bounded_dash()
	_test_rage_and_partner()
	if failures.is_empty():
		print("PASS test_johto_totodile: %d checks" % checks)
		quit(0)
	else:
		for why in failures: printerr("FAIL: ", why)
		quit(1)
func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok: failures.append(why)
func duel():
	var sim = BS.new(cfg,15801,{}, {"mode":"1v1", "seats":[
		{"side":"player", "roster":["totodile", "cyndaquil", "chikorita"]},
		{"side":"opponent", "roster":["squirtle", "bulbasaur", "charmander"]}]})
	for side in sim.sides: sim.set_tactics(side,false)
	return sim
func _test_forms_and_unlocks() -> void:
	var idx = CI.load_default()
	var expected := ["chikorita", "bayleef", "meganium", "cyndaquil", "quilava", "typhlosion", "totodile", "croconaw", "feraligatr"]
	for i in expected.size():
		check(String(idx.forms[151+i].get("id", "")) == expected[i], "Johto starter %s remains in dex order" % expected[i])
	check(idx.starter_families == ["bulbasaur","charmander","squirtle","chikorita","cyndaquil","totodile"], "the starter catalog includes Kanto choices and the automatic Johto unlocks")
	var old := {"unlocked":["pikachu","bulbasaur","charmander","squirtle"],"team":["pikachu","charmander","squirtle"],"online_team":["squirtle","pikachu","bulbasaur"]}
	var upgraded: Dictionary = Store.sanitize(old,idx)
	for family in ["chikorita","cyndaquil","totodile"]:
		check(upgraded.unlocked.has(family), "existing saves receive %s" % family)
	check(upgraded.team == old.team, "all starter grants leave the selected team intact")
	check(upgraded.online_team == old.online_team, "all starter grants preserve the separate online team too")
	var sprites := SL.new()
	var vfx := VL.new()
	for i in 3:
		var id: String = ["totodile","croconaw","feraligatr"][i]
		var f: Dictionary = idx.form(id)
		check(int(f.get("dex",0)) == 158+i, "%s dex number" % id)
		var sprite = sprites.get_sprite_set(str(f.get("sprite_dir","")),Color.WHITE)
		check(not sprite.is_placeholder, "%s has its actual sprite" % id)
		for action in SL.ANIM_NAMES:
			var animation = sprite.get_anim(action)
			check(animation != null and animation.frame_count > 0, "%s has %s" % [id,action])
		var sim = duel()
		var u = sim.get_active_unit("player")
		for stage in i: sim.evolve_unit(u)
		check(u.role == "all_rounder" and u.move_style == "melee" and u.move_ids.size() == 2, "%s stays a two-skill contact fighter" % id)
		for mid in u.move_ids + [u.signature_move_id,u.partner_skill_id]:
			var move: Dictionary = cfg.move(mid)
			check(not move.is_empty() and Loc.has_key("move."+mid+".desc"), "%s is connected and explained" % mid)
			check(vfx.resolve_id(mid,move) == str(move.get("vfx_profile","")), "%s has its assigned VFX" % mid)
func _test_pursuit_combo() -> void:
	for stage in [2,3]:
		var sim = duel()
		var u = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		for i in stage-1: sim.evolve_unit(u)
		u.state = "idle"
		enemy.state = "idle"
		u.position = Vector2(240,420)
		enemy.position = u.position + Vector2(0,-u.radius-enemy.radius-100)
		var before: Vector2 = enemy.position
		var ai := UA.new()
		var hp: int = enemy.hp
		ai._start_attack(sim,u,ai._target_info(sim,enemy.id),u.move_ids[1])
		for tick in 30:
			ai.update(sim,u,1.0/30.0)
			if u.current_move_id == "": break
		check(enemy.hp < hp and enemy.has_status("slow"), "stage %d dash hits and actually slows" % stage)
		check(enemy.position == before, "contact skill does not knock the victim out of bite range")
		sim.drain_events()
		sim.apply_hit(u,enemy,u.move_ids[0])
		var combo := false
		for event in sim.drain_events():
			if event.type == "identity_proc" and str(event.get("rule_id","")).ends_with("_bite"): combo = true
		check(combo, "stage %d bite cashes in the water approach slow" % stage)
		if stage == 3: check(enemy.has_status("defense_down_1"), "Feraligatr's committed combo lowers Defense")
func _test_bounded_dash() -> void:
	var sim = duel()
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	sim.evolve_unit(u)
	sim.evolve_unit(u)
	u.state = "idle"
	enemy.state = "idle"
	u.position = Vector2(240,420)
	enemy.position = u.position + Vector2(0,-u.radius-enemy.radius-130)
	var start: Vector2 = u.position
	var ai := UA.new()
	ai._start_attack(sim,u,ai._target_info(sim,enemy.id),u.move_ids[1])
	for tick in 9: ai.update(sim,u,1.0/30.0)
	enemy.position = Vector2(40,40)
	var hp: int = enemy.hp
	for tick in 30:
		ai.update(sim,u,1.0/30.0)
		if u.current_move_id == "": break
	check(u.position.distance_to(start) <= 145.01, "Waterfall cannot chase beyond its movement budget")
	check(enemy.hp == hp and not enemy.has_status("slow"), "a dodged approach has no remote hit or free control")
	u.state = "idle"
	u.move_cooldowns[u.move_ids[1]] = 0
	var barrel_target := {"id":"barrel_test","pos":u.position+Vector2(0,-40),"radius":12.0,"unit":null,"barrel":{},"attackable":true}
	check(ai._attack_choice(sim,u,barrel_target) == u.move_ids[0], "barrels use a real bite rather than an unresolvable body dash")
	enemy.position = u.position + Vector2(0,-u.radius-enemy.radius-10)
	u.move_cooldowns[u.move_ids[0]] = 2.0
	check(ai._attack_choice(sim,u,ai._target_info(sim,enemy.id)) == "", "an approach move is saved instead of spent while already in contact")
func _test_rage_and_partner() -> void:
	var sim = duel()
	var u = sim.get_active_unit("player")
	u.signature_charge = 1.0
	sim.evolve_unit(u)
	check(sim.rules.find_signature_card("player",u.id).is_empty(), "Croconaw can charge without unlocking an early ultimate")
	sim.evolve_unit(u)
	check(cfg.move(u.signature_move_id).get("ultimate_pattern") == "rage", "Thrash is connected to an actual rage window")
	u.state = "idle"
	sim.start_signature(u,u.signature_move_id,u.position)
	for tick in 31: sim.step()
	check(u.has_status("attack_up_2") and u.has_status("haste"), "Thrash increases Attack and action speed")
	var partner_sim = BS.new(cfg,15802,{}, {"mode":"1v1","seats":[
		{"side":"player","roster":["chikorita","totodile","cyndaquil"]},
		{"side":"opponent","roster":["squirtle","bulbasaur","charmander"]}]})
	var ally = partner_sim.get_active_unit("player")
	ally.state = "idle"
	partner_sim.summon_partner("player","player_1",5.0)
	check(ally.has_status("partner_attack") and ally.has_status("partner_speed"), "Dragon Dance helps the main battler rather than only the partner")
