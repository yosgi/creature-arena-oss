extends SceneTree
const BC := preload("res://scripts/battle/battle_config.gd")
const BS := preload("res://scripts/battle/battle_sim.gd")
const UA := preload("res://scripts/battle/unit_ai.gd")
const CI := preload("res://scripts/progress/content_index.gd")
const SL := preload("res://scripts/view/sprite_library.gd")
const VL := preload("res://scripts/view/vfx_library.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
var cfg
var checks := 0
var failures: Array[String] = []
func _initialize() -> void:
	cfg = BC.load_default()
	check(cfg.merge_issues.is_empty(), "all content merges cleanly")
	_test_forms()
	_test_heat_and_blaze()
	_test_flame_wheel()
	_test_eruption()
	if failures.is_empty():
		print("PASS test_johto_cyndaquil: %d checks" % checks)
		quit(0)
	else:
		for why in failures: printerr("FAIL: ", why)
		quit(1)
func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok: failures.append(why)
func duel():
	var sim = BS.new(cfg, 15501, {}, {"mode":"1v1", "seats":[
		{"side":"player", "roster":["cyndaquil", "chikorita", "squirtle"]},
		{"side":"opponent", "roster":["squirtle", "bulbasaur", "charmander"]}]})
	for side in sim.sides: sim.set_tactics(side, false)
	return sim
func _test_forms() -> void:
	var idx = CI.load_default()
	check(idx.starter_families.has("cyndaquil"), "Cyndaquil is a free starter")
	var sprites := SL.new()
	var vfx := VL.new()
	for i in 3:
		var form: String = ["cyndaquil", "quilava", "typhlosion"][i]
		var meta: Dictionary = idx.form(form)
		check(int(meta.get("dex",0)) == 155+i, "%s is at the correct dex number" % form)
		var sprite = sprites.get_sprite_set(str(meta.get("sprite_dir", "")), Color.WHITE)
		check(not sprite.is_placeholder, "%s has real art" % form)
		for action in SL.ANIM_NAMES:
			var animation = sprite.get_anim(action)
			check(animation != null and animation.frame_count > 0, "%s has %s" % [form,action])
		var sim = duel()
		var u = sim.get_active_unit("player")
		for stage in i: sim.evolve_unit(u)
		check(u.move_ids.size() == 2 and u.role == "attacker" and u.form_id == form, "%s preserves two skills and its authored role" % form)
		for mid in u.move_ids + [u.signature_move_id, u.partner_skill_id]:
			var move: Dictionary = cfg.move(mid)
			check(not move.is_empty() and Loc.has_key("move."+mid+".desc"), "%s move is playable and explained" % mid)
			check(vfx.resolve_id(mid, move) == str(move.get("vfx_profile", "")), "%s has its actual VFX" % mid)
		check(not cfg.partner_profile(form).is_empty(), "%s has a partner effect" % form)
func _test_heat_and_blaze() -> void:
	for stage in 3:
		var sim = duel()
		var u = sim.get_active_unit("player")
		var enemy = sim.get_active_unit("opponent")
		for i in stage: sim.evolve_unit(u)
		u.state = "idle"
		enemy.state = "idle"
		enemy.max_hp = 10000
		enemy.hp = 10000
		for hit in 2:
			sim.apply_hit(u, enemy, u.move_ids[0])
			sim.identity.tick(sim, 0.6)
		check(not enemy.has_status("burn"), "stage %d does not ignite every ordinary hit" % [stage+1])
		sim.apply_hit(u, enemy, u.move_ids[0])
		check(enemy.has_status("burn") and u.counter("heat") == 0, "stage %d third hit ignites and consumes its heat" % [stage+1])
		if stage == 1: check(u.has_status("speed_up_2"), "Quilava gains a short reposition window")
		if stage == 2: check(sim.zones.size() == 1, "Typhlosion leaves one bounded residual fire patch")
		u.hp = int(u.max_hp * 0.3)
		sim.identity.on_damaged(sim, u, enemy, enemy.move_ids[0], 1)
		check(u.has_status("attack_up_1"), "low-health Blaze gives its actual offensive buff")
		var stacks: int = int(u.status_stacks.get("attack_up_1", 0))
		sim.identity.on_damaged(sim, u, enemy, enemy.move_ids[0], 1)
		check(int(u.status_stacks.get("attack_up_1", 0)) == stacks, "Blaze cannot stack on every damage tick")
func _test_flame_wheel() -> void:
	var sim = duel()
	var u = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	sim.evolve_unit(u)
	u.state = "idle"
	enemy.state = "idle"
	u.position = Vector2(240,420)
	enemy.position = u.position + Vector2(0,-u.radius-enemy.radius-110)
	var before: Vector2 = u.position
	var ai := UA.new()
	ai._start_attack(sim,u,ai._target_info(sim,enemy.id),"johto_quilava_flame_wheel")
	for i in 12: ai.update(sim,u,1.0/30.0)
	check(u.position.distance_to(before) > 15, "Flame Wheel really moves the body")
	check(float(u.move_cooldowns.get("johto_quilava_flame_wheel",0)) > 4, "dash uses the normal move slot and cooldown")
	sim.apply_status(u,"sleep",1.0,enemy.id)
	var stopped: Vector2 = u.position
	var hp: int = enemy.hp
	for i in 12: ai.update(sim,u,1.0/30.0)
	check(u.position.distance_to(stopped) < 0.001 and enemy.hp == hp, "sleep interrupts the dash without a ghost hit")
func _test_eruption() -> void:
	var sim = duel()
	var u = sim.get_active_unit("player")
	u.signature_charge = 1.0
	sim.evolve_unit(u)
	check(sim.rules.find_signature_card("player",u.id).is_empty(), "Quilava keeps charge but cannot use a premature ultimate")
	sim.evolve_unit(u)
	check(not sim.rules.find_signature_card("player",u.id).is_empty(), "final evolution unlocks the already charged ultimate")
	check(cfg.move(u.signature_move_id).get("ultimate_pattern") == "storm", "Eruption has its actual lasting explosion mechanic")
	var enemy = sim.get_active_unit("opponent")
	u.state = "idle"
	enemy.state = "idle"
	enemy.position = u.position + Vector2(0,-100)
	enemy.speed = 0
	enemy.move_ids.clear()
	u.move_ids.clear()
	var hp: int = enemy.hp
	sim.start_signature(u,u.signature_move_id,enemy.position)
	for i in 145: sim.step()
	check(enemy.hp < hp and sim.ultimate_effects.is_empty(), "Eruption damages the warned area and its lingering effect expires")
