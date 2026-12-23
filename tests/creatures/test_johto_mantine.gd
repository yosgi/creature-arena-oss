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
	var sim = BattleSim.new(cfg, 22613, {}, {"mode":"2v2","seats":[
		{"side":"a1","team":"A","roster":["mantine","marill","sentret"]},
		{"side":"a2","team":"A","roster":["pikachu","sentret","marill"]},
		{"side":"b1","team":"B","roster":["charmander","geodude","squirtle"]},
		{"side":"b2","team":"B","roster":["bulbasaur","geodude","squirtle"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var ray = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var rival = sim.get_active_unit("b1")
	ray.position = Vector2(220,420)
	ally.position = Vector2(280,420)
	rival.position = Vector2(270,270)
	sim.get_active_unit("b2").position = Vector2(410,150)
	rival.max_hp = 5000
	rival.hp = 5000
	check(ray.type == "water" and ray.secondary_type == "flying" and ray.is_final_stage(), "Mantine is the single-stage Johto Water/Flying form")
	check(cfg.type_multiplier("electric", ray.type, ray.secondary_type) == 4.0, "Electric remains fourfold effective")
	sim.apply_hit(ray, rival, ray.move_ids[0])
	check(ray.has_status("partner_speed"), "a distant Air Slash grants speed")
	rival.position = Vector2(270,320)
	sim.apply_hit(ray, rival, ray.move_ids[1])
	check(ray.has_status("partner_guard"), "Waterfall contact grants guard")
	var old_hp: int = ray.hp
	sim.apply_hit(rival, ally, rival.move_ids[0])
	check(ray.hp < old_hp, "Mantine shares direct damage to its nearby teammate")
	ally.position = Vector2(430,475)
	old_hp = ray.hp
	sim.apply_hit(rival, ally, rival.move_ids[0])
	check(ray.hp == old_hp, "the escort does not share damage at long range")
	var path_end := Vector2(220,265)
	sim.start_signature(ray, ray.signature_move_id, path_end)
	for i in 41:
		sim.step()
	var halfway: Vector2 = ray.position
	check(halfway.y < 412 and halfway.y > 370 and ray.state == "channeling", "Surf glides before its first pulse")
	var restored = BattleSim.new(cfg, 22613)
	restored.load_snapshot(sim.snapshot("a1"))
	var restored_ray = restored.get_active_unit("a1")
	check(restored_ray.position.is_equal_approx(halfway) and bool(restored.ultimate_effects[0].continuous_travel), "the snapshot restores the mid-glide position and travel mode")
	check(restored.apply_status(restored_ray, "stun", .7, rival.id), "stun applies to a gliding target")
	restored.step()
	var interrupted := false
	for event in restored.drain_events():
		interrupted = interrupted or event.type == "ultimate_pattern_interrupted"
	check(interrupted and restored.ultimate_effects.is_empty() and restored_ray.position.is_equal_approx(halfway), "control interrupts a glide restored from a snapshot")
	var centers: Array[Vector2] = []
	var hp: int = rival.hp
	for i in 66:
		sim.step()
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == ray.signature_move_id:
				centers.append(event.center)
	check(centers.size() == 3 and centers[0].y > centers[1].y and centers[1].y > centers[2].y, "three Surf waves advance toward the destination")
	check(ray.position.is_equal_approx(path_end) and rival.hp < hp and sim.field_zones[0].kind == "water", "Surf reaches its fixed point and leaves a water zone")
	sim.swap_in("a1", "a1_1", false)
	ally.hp -= 45
	sim.summon_partner("a1", ray.id, 5.0)
	check(ally.has_shield() and is_equal_approx(ally.shield_reduction, .24) and ray.has_status("partner_guard"), "Wide Guard shields the wounded ally and protects Mantine")
	if failures == 0:
		print("PASS test_johto_mantine")
	quit(failures)
