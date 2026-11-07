extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const SaveStore := preload("res://scripts/progress/save_store.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.forms_of_family("espeon") == ["eevee","espeon"] and content.forms_of_family("eevee") == ["eevee","vaporeon"], "Eevee retains its original path")
	var old := {"unlocked":["eevee","charmander","squirtle","bulbasaur"], "team":["eevee","charmander","squirtle"], "online_team":["squirtle","eevee","bulbasaur"]}
	var clean: Dictionary = SaveStore.sanitize(old, content)
	check(clean.team == old.team and clean.online_team == old.online_team and not clean.unlocked.has("espeon"), "legacy line and both teams survive save migration")
	var sim = BattleSim.new(cfg, 19614, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["espeon","eevee","totodile"]},
		{"side":"opponent","roster":["charmander","squirtle","rattata"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var branch = sim.get_active_unit("player")
	var old_unit = sim.units["player_1"]
	var rival = sim.get_active_unit("opponent")
	check(branch.form_id == "eevee" and branch.role == old_unit.role and branch.ai_profile == old_unit.ai_profile and branch.move_ids == old_unit.move_ids, "branch opens with the existing Eevee kit")
	branch.signature_charge = 1.0
	check(sim.rules.find_signature_card("player", branch.id).is_empty(), "opening form cannot spend ultimate charge")
	sim.evolve_unit(branch)
	check(branch.form_id == "espeon" and branch.role == "attacker" and branch.type == "psychic", "Espeon changes role and typing after evolution")
	branch.position = Vector2(220,420)
	rival.position = Vector2(220,280)
	rival.max_hp = 5000
	rival.hp = 4800
	branch.current_move_id = branch.move_ids[0]
	branch.target_id = rival.id
	sim.resolve_attack(branch)
	check(sim.projectiles.size() == 3, "Psyshock fires three independent projectiles")
	sim.projectiles.clear()
	branch.move_cooldowns[branch.move_ids[0]] = 2.8
	sim.apply_hit(branch, rival, branch.move_ids[1])
	check(is_equal_approx(float(branch.move_cooldowns[branch.move_ids[0]]), 2.25) and branch.identity_state["motion"].get("kind") == "self_dash", "a distant fairy hit pivots and reduces Psyshock cooldown")
	branch.identity_state["motion"] = {}
	branch.speed = 0
	branch.state = "idle"
	var center: Vector2 = rival.position
	sim.start_signature(branch, branch.signature_move_id, center)
	var stunned := false
	var escaped := false
	for i in 100:
		sim.step()
		stunned = stunned or rival.has_status("stun")
		if i == 52:
			rival.position = Vector2(70,110)
		for ev in sim.drain_events():
			if ev.type == "ultimate_pulse" and ev.get("move_id") == branch.signature_move_id:
				escaped = ev.center == center and ev.hit_ids.is_empty()
	check(stunned and escaped, "Psychic controls the first hit and the delayed burst keeps its original point")
	sim.swap_in("player", old_unit.id, false)
	sim.summon_partner("player", branch.id, 5.0)
	check(rival.has_status("heal_block") and not old_unit.has_status("heal_block"), "Psychic Noise targets the enemy only")
	check(sim.heal_unit(rival, 40, rival.id, "") == 0 and sim.heal_unit(rival, 1, rival.id, "", true) == 0, "both burst and periodic healing are blocked")
	sim.remove_status(rival, "heal_block", "test")
	check(sim.heal_unit(rival, 40, rival.id, "") == 40, "healing resumes when the effect ends")
	if failures == 0:
		print("PASS test_johto_espeon")
	quit(failures)
