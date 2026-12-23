extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 22213, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["corsola","marill","sentret"]},
		{"side":"a2","team":"A","roster":["pikachu","sentret","marill"]},
		{"side":"b1","team":"B","roster":["charmander","geodude","squirtle"]},
		{"side":"b2","team":"B","roster":["bulbasaur","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var coral = sim.get_active_unit("a1")
	var friend = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	coral.position = Vector2(170,420)
	friend.position = Vector2(355,420)
	rival.position = Vector2(180,352)
	sim.get_active_unit("b2").position = Vector2(380,170)
	check(coral.type == "water" and coral.secondary_type == "rock" and coral.is_final_stage(), "Corsola is the standalone Johto Water/Rock form")
	check(cfg.type_multiplier("grass", coral.type, coral.secondary_type) == 4.0, "Grass stays a fourfold weakness")
	sim.apply_hit(coral, rival, coral.move_ids[1])
	check(not coral.has_status("partner_guard"), "Power Gem alone does not add guard")
	sim.apply_hit(coral, rival, coral.move_ids[0])
	sim.apply_hit(coral, rival, coral.move_ids[1])
	check(rival.has_status("slow") and coral.has_status("partner_guard"), "Water Pulse sets up the coral guard")
	friend.hp -= 50
	check(sim.best_signature_aim(coral, coral.signature_move_id).is_empty(), "auto-cast ignores an injured ally outside the ring")
	friend.position = Vector2(230,420)
	sim.apply_status(friend, "heal_block", 2.5, rival.id)
	check(sim.best_signature_aim(coral, coral.signature_move_id).is_empty(), "auto-cast waits for the only nearby ally to be healable")
	sim.remove_status(friend, "heal_block", "test")
	check(sim.best_signature_aim(coral, coral.signature_move_id).get("point") == coral.position, "the ring is aimed at Corsola")
	coral.hp -= 60
	var start_hp: int = coral.hp
	var friend_hp: int = friend.hp
	var rival_hp: int = rival.hp
	sim.start_signature(coral, coral.signature_move_id, coral.position)
	for i in 37:
		sim.step()
	check(coral.hp == start_hp and not coral.has_shield(), "Aqua Ring grants no instant heal or shield")
	var pulses := 0
	var followed := false
	for i in 118:
		if i == 32:
			coral.position = Vector2(160,535)
		if i == 62:
			friend.position = Vector2(220,535)
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == coral.signature_move_id:
				pulses += 1
				followed = followed or event.center == Vector2(160,535)
	var coral_pulse := roundi(coral.max_hp * .035)
	var friend_pulse := roundi(friend.max_hp * .035)
	check(pulses == 4 and followed and coral.hp == start_hp + 4 * coral_pulse, "four pulses follow Corsola and heal it")
	check(friend.hp == friend_hp + 3 * friend_pulse and rival.hp == rival_hp, "only allies in range receive each pulse")
	check(sim.field_zones.is_empty(), "the mobile healing effect leaves no persistent offensive terrain")
	sim.swap_in("a1", "a1_1", false)
	var replacement = sim.get_active_unit("a1")
	replacement.hp -= 60
	var replacement_hp: int = replacement.hp
	var coral_hp: int = coral.hp
	sim.summon_partner("a1", coral.id, 5.0)
	check(replacement.hp > replacement_hp and coral.hp == coral_hp + roundi(coral.max_hp * .04), "Life Dew heals the wounded ally and the partner on entry")
	sim.return_partner("a1", "timeout")
	sim.swap_in("a1", coral.id, false)
	coral_hp = coral.hp
	sim.identity.on_enter(sim, coral)
	check(coral.hp == coral_hp + roundi(coral.max_hp * .065), "Regenerator heals a wounded returning main")
	if failures == 0:
		print("PASS test_johto_corsola")
	quit(failures)
