extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const CoopCatalog := preload("res://server/coop_catalog.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.forms_of_family("umbreon") == ["eevee","umbreon"] and content.forms_of_family("espeon") == ["eevee","espeon"], "Eevee has independent day and night routes")
	var coop := CoopCatalog.new()
	check(coop.load_default() and coop.validate_team(["eevee","espeon","umbreon"]).ok, "co-op accepts the original and both new route IDs")
	var sim = BattleSim.new(cfg, 19714, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["umbreon","totodile","sentret"]},
		{"side":"a2","team":"A","roster":["eevee","marill","ledyba"]},
		{"side":"b1","team":"B","roster":["charmander","squirtle","rattata"]},
		{"side":"b2","team":"B","roster":["geodude","chinchou","cyndaquil"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var branch = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	check(branch.form_id == "eevee" and branch.role == ally.role and branch.move_ids == ally.move_ids, "both routes use the original Eevee opening")
	sim.evolve_unit(branch)
	check(branch.form_id == "umbreon" and branch.role == "defender" and branch.type == "dark", "Umbreon changes to a Dark defender")
	branch.position = Vector2(220,420)
	ally.position = Vector2(355,470)
	rival.position = Vector2(220,360)
	far.position = Vector2(395,160)
	rival.max_hp = 5000
	rival.hp = 5000
	branch.hp = int(branch.max_hp * .6)
	var hp: int = branch.hp
	sim.apply_hit(branch, rival, branch.move_ids[0])
	check(branch.hp == hp, "unmarked Foul Play does not heal")
	branch.current_move_id = branch.move_ids[1]
	branch.target_id = rival.id
	var rival_speed: float = rival.speed
	rival.speed = 70
	sim.resolve_attack(branch)
	check(rival.has_status("gaze_lock") and not sim.is_incapacitated(rival) and is_equal_approx(sim.effective_speed(rival), 70.0 * .88 * .55), "Mean Look limits movement without preventing attacks")
	rival.speed = rival_speed
	sim.identity.on_windup(sim, rival, rival.move_ids[0])
	check(branch.has_status("partner_guard"), "a nearby marked enemy attack lets Umbreon brace")
	sim.apply_hit(branch, rival, branch.move_ids[0])
	check(branch.hp > hp, "marked Foul Play heals Umbreon")
	sim.apply_hit(rival, branch, rival.move_ids[0])
	check(branch.counter("retaliation") == 1, "taking damage stores a retaliation")
	sim.apply_hit(branch, rival, branch.move_ids[0])
	check(branch.counter("retaliation") == 0, "Foul Play releases the stored retaliation")
	branch.speed = 0
	branch.state = "idle"
	sim.start_signature(branch, branch.signature_move_id, branch.position)
	var pulses := 0
	var weakened := false
	for i in 130:
		sim.step()
		weakened = weakened or rival.has_status("attack_down_1")
		for ev in sim.drain_events():
			if ev.type == "ultimate_pulse" and ev.get("move_id") == branch.signature_move_id:
				pulses += 1
	check(weakened and pulses == 5 and not far.has_status("attack_down_1"), "Snarl weakens its nearby target before five pulses")
	ally.hp = int(ally.max_hp * .25)
	var ally_hp: int = ally.hp
	sim.swap_in("a1", "a1_1", false)
	sim.summon_partner("a1", branch.id, 5.0)
	check(ally.hp > ally_hp and ally.has_status("regen"), "Wish supports the weakest allied battler across seats")
	if failures == 0:
		print("PASS test_johto_umbreon")
	quit(failures)
