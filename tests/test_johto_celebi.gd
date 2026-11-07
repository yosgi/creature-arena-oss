extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const LEAF := "johto_celebi_magical_leaf"
const STONE := "johto_celebi_ancient_power"
const ROOM := "johto_celebi_trick_room"

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var content = ContentIndex.load_default()
	check(content.tier_of_family("celebi") == "legendary" and not content.starter_families.has("celebi"), "Celebi enters the existing rarest egg and encounter tier")
	var spec := {"mode": "2v2", "seats": [
		{"side": "a1", "roster": ["celebi", "sentret", "marill"]}, {"side": "a2", "roster": ["snorlax"]},
		{"side": "b1", "roster": ["pikachu"]}, {"side": "b2", "roster": ["squirtle"]}]}
	var sim = BattleSim.new(cfg, 25117, {}, spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.speed = 0
		unit.action_cooldown = 120.0
	var caster = sim.get_active_unit("a1")
	var ally = sim.get_active_unit("a2")
	var fast_enemy = sim.get_active_unit("b1")
	var slow_enemy = sim.get_active_unit("b2")
	check(caster.type == "psychic" and caster.secondary_type == "grass" and caster.role == "supporter" and caster.move_ids == [LEAF, STONE], "Celebi uses its authored support kit")
	ally.hp -= 90
	var hp: int = ally.hp
	sim.apply_hit(caster, fast_enemy, LEAF)
	sim.apply_hit(caster, fast_enemy, LEAF)
	check(caster.counter("seeds") == 1, "simultaneous leaves cannot fill both seed slots")
	sim.apply_hit(caster, fast_enemy, STONE)
	check(ally.hp == hp and caster.counter("seeds") == 1, "Ancient Power requires two seeds to heal")
	for i in 24:
		sim.step()
	sim.apply_hit(caster, fast_enemy, LEAF)
	sim.apply_hit(caster, fast_enemy, STONE)
	check(ally.hp == hp + roundi(float(ally.max_hp) * .05) and caster.counter("seeds") == 0, "two seeds heal the weakest active ally on a damaging Ancient Power hit")

	caster.position = Vector2(220, 480)
	ally.position = Vector2(120, 365)
	fast_enemy.position = Vector2(158, 320)
	slow_enemy.position = Vector2(410, 400)
	caster.speed = 107
	ally.speed = 80
	fast_enemy.speed = 124
	slow_enemy.speed = 80
	var auto_aim: Dictionary = sim.best_signature_aim(caster, ROOM)
	check(int(auto_aim.get("hits", 0)) == 2, "AI can place the room to favor a slow ally and hinder a fast enemy")
	ally.speed = 108
	fast_enemy.speed = 92
	check(sim.best_signature_aim(caster, ROOM).is_empty(), "AI withholds the room when every placement favors the other team")
	for unit in [caster, ally, fast_enemy, slow_enemy]:
		unit.speed = 0
	var aim := Vector2(135, 340)
	var enemy_hp: int = fast_enemy.hp
	caster.signature_charge = 1.0
	var card: Dictionary = sim.rules.find_signature_card("a1", caster.id)
	check(not card.is_empty() and sim.play_card("a1", str(card.get("card_id", "")), {"point": aim}), "Trick Room is placed using the signature card")
	for i in 35:
		sim.step()
	check(fast_enemy.hp == enemy_hp and not fast_enemy.has_status("slow"), "Trick Room deals no damage and applies no movement slow")
	check(sim.field_zones.size() == 1 and sim.field_zones[0].kind == "time_room" and sim.field_zones[0].center.is_equal_approx(aim), "Trick Room opens one fixed field at the selected point")

	var resumed = BattleSim.new(cfg, 25117, {}, spec)
	resumed.load_snapshot(sim.snapshot("a1"))
	caster = resumed.get_active_unit("a1")
	ally = resumed.get_active_unit("a2")
	fast_enemy = resumed.get_active_unit("b1")
	slow_enemy = resumed.get_active_unit("b2")
	caster.speed = 107
	ally.speed = 100
	fast_enemy.speed = 124
	slow_enemy.speed = 80
	check(resumed.field_zones.size() == 1 and resumed.field_zones[0].center.is_equal_approx(aim), "the live field is restored from a snapshot")
	check(is_equal_approx(resumed.action_interval_multiplier(ally) / ally.action_interval_mult, .78), "the 100-Speed allied unit gets the shorter interval")
	check(is_equal_approx(resumed.action_interval_multiplier(fast_enemy) / fast_enemy.action_interval_mult, 1.22), "the fast enemy gets the longer interval")
	check(is_equal_approx(resumed.action_interval_multiplier(slow_enemy) / slow_enemy.action_interval_mult, 1.0), "outside the room, interval is unchanged")
	slow_enemy.position = Vector2(89, 330)
	caster.position = Vector2(178, 363)
	check(is_equal_approx(resumed.action_interval_multiplier(slow_enemy) / slow_enemy.action_interval_mult, .78), "slow enemies also benefit when entering")
	check(is_equal_approx(resumed.action_interval_multiplier(caster) / caster.action_interval_mult, 1.22), "fast allies also slow their cadence when entering")
	for side in resumed.sides:
		resumed.set_tactics(side, false)
		var unit = resumed.get_active_unit(side)
		unit.speed = 0
		unit.action_cooldown = 120.0
	for i in 162:
		resumed.step()
	check(resumed.field_zones.is_empty() and is_equal_approx(resumed.action_interval_multiplier(ally) / ally.action_interval_mult, 1.0), "the room expires and restores the normal interval")

	resumed.swap_in("a1", "a1_1", false)
	resumed.apply_status(ally, "stun", 2.0, fast_enemy.id)
	resumed.apply_status(ally, "poisoned", 4.0, fast_enemy.id)
	resumed.summon_partner("a1", caster.id, 5.0)
	check(not ally.has_status("stun") and not ally.has_status("poisoned") and ally.has_status("haste"), "Heal Bell clears control and poison and grants brief haste to the weakest active ally")

	if failures == 0:
		print("PASS test_johto_celebi")
	quit(failures)
