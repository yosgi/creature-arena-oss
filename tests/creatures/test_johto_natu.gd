extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

var failures := 0

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var sim = BattleSim.new(cfg, 17704, {}, {"mode":"1v1","seats":[
		{"side":"player","roster":["natu","togepi","sentret"]},
		{"side":"opponent","roster":["charmander","squirtle","bulbasaur"]}]})
	for side in sim.sides:
		sim.set_tactics(side, false)
	var unit = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	unit.state = "idle"
	target.state = "idle"
	unit.position = Vector2(240,400)
	target.position = Vector2(240,332)
	sim.apply_hit(unit, target, unit.move_ids[1])
	check(unit.has_status("partner_speed"), "Peck opens a short escape window")
	sim.evolve_unit(unit)
	var origin: Vector2 = unit.position
	var before: Vector2 = target.position
	sim.apply_hit(unit, target, unit.move_ids[1])
	var shifted: float = unit.position.distance_to(origin)
	check(shifted > 1.0 and shifted <= 63.01 and before == target.position, "U-turn changes only Xatu's position within its movement budget")
	unit.state = "idle"
	unit.speed = 0
	target.speed = 0
	unit.move_ids.clear()
	target.move_ids.clear()
	target.hp = 10000
	target.max_hp = 10000
	var point: Vector2 = target.position
	sim.start_signature(unit, unit.signature_move_id, point)
	var marked := false
	var pulse := false
	for i in 83:
		sim.step()
		marked = marked or target.has_status("exposed")
		if i == 42:
			target.position = Vector2(70,110)
		for event in sim.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == unit.signature_move_id:
				pulse = event.center == point and not event.hit_ids.has(target.id)
	check(marked and pulse, "Future Sight marks its first hit, then stays at the original point after the target escapes")
	if failures == 0:
		print("PASS test_johto_natu")
	quit(failures)
