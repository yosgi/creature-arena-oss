extends SceneTree

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const SKETCH := "johto_smeargle_sketch"
const SHADE := "johto_smeargle_night_shade"
const CONFUSION := "johto_stantler_confusion"
const TRI_ATTACK := "johto_porygon2_tri_attack"

var failures := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func cast(sim, caster, target, move_id: String) -> void:
	caster.current_move_id = move_id
	caster.target_id = target.id
	sim.resolve_attack(caster)


func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var match_spec := {"mode": "1v1", "seats": [
		{"side": "player", "roster": ["smeargle", "sentret", "marill"]},
		{"side": "opponent", "roster": ["stantler", "porygon", "rattata"]}]}
	var sim = BattleSim.new(cfg, 23511, {}, match_spec)
	for side in sim.sides:
		sim.set_tactics(side, false)
		var unit = sim.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var artist = sim.get_active_unit("player")
	var rival = sim.get_active_unit("opponent")
	artist.position = Vector2(220, 440)
	rival.position = Vector2(220, 310)
	rival.max_hp = 5000
	rival.hp = 5000
	check(artist.is_final_stage() and artist.move_ids == [SKETCH, SHADE], "Smeargle has two ordinary slots and can use its signature immediately")
	cast(sim, artist, rival, SKETCH)
	check(sim.projectiles.back().move_id == SKETCH, "without an observed attack Sketch uses the ink shot")
	cast(sim, rival, artist, CONFUSION)
	check(artist.identity_state.get("sketch", {}).get("move") == CONFUSION, "the rival's actual launch is recorded before it can hit or miss")
	rival.move_ids.append(TRI_ATTACK)
	cast(sim, rival, artist, TRI_ATTACK)
	check(artist.identity_state.get("sketch", {}).get("move") == CONFUSION, "a projectile with conditional statuses does not overwrite the copy")
	var resumed = BattleSim.new(cfg, 23511, {}, match_spec)
	resumed.load_snapshot(sim.snapshot("player"))
	var restored = resumed.get_active_unit("player")
	var restored_rival = resumed.get_active_unit("opponent")
	check(resumed.sketch_projectile_id(restored, SKETCH, restored_rival) == CONFUSION, "the stored move survives a room snapshot")
	rival.secondary_type = "dark"
	cast(sim, artist, rival, SKETCH)
	check(sim.projectiles.back().move_id == SKETCH and artist.identity_state.has("sketch"), "an immune target gets the fallback and the copy stays stored")
	rival.secondary_type = ""
	cast(sim, artist, rival, SKETCH)
	var replay: Dictionary = sim.projectiles.back()
	check(replay.move_id == CONFUSION and replay.owner_id == artist.id and not artist.identity_state.has("sketch"), "the copy uses the original move and is spent once")
	check(float(replay.damage_scale) > 0.0 and float(replay.damage_scale) <= 0.86, "the copy is capped")
	var saved = BattleSim.new(cfg, 23511, {}, match_spec)
	saved.load_snapshot(sim.snapshot("player"))
	check(saved.projectiles.back().move_id == CONFUSION and is_equal_approx(saved.projectiles.back().damage_scale, replay.damage_scale), "an in-flight copy keeps type and damage scale on snapshot")
	var copy_hit := false
	for i in 30:
		sim.step()
		for event in sim.drain_events():
			if event.type == "damage" and event.get("move_id") == CONFUSION and event.get("source_id") == artist.id:
				copy_hit = true
	check(copy_hit, "the copied projectile actually hits under the artist's ownership")
	cast(sim, rival, artist, CONFUSION)
	sim.swap_in("player", "player_1", false)
	var ally = sim.get_active_unit("player")
	ally.move_cooldowns[ally.move_ids[0]] = 2.0
	sim.summon_partner("player", artist.id, 5.0)
	check(not artist.identity_state.has("sketch") and ally.has_status("attack_up_1"), "switching clears the sketch and Decorate boosts the active ally")
	check(is_equal_approx(ally.move_cooldowns[ally.move_ids[0]], 1.25), "Decorate advances one running allied cooldown")

	var arena = BattleSim.new(cfg, 23513, {}, match_spec)
	for side in arena.sides:
		arena.set_tactics(side, false)
		var unit = arena.get_active_unit(side)
		unit.state = "idle"
		unit.action_cooldown = 120.0
		unit.speed = 0
	var painter = arena.get_active_unit("player")
	var opponent = arena.get_active_unit("opponent")
	var aim := Vector2(220, 320)
	painter.position = Vector2(220, 440)
	opponent.position = Vector2(390, 320)
	opponent.max_hp = 5000
	opponent.hp = 5000
	arena.start_signature(painter, painter.signature_move_id, aim)
	for i in 44:
		arena.step()
	check(opponent.hp == 5000, "leaving the painted circle avoids the initial impact")
	opponent.position = aim
	var pulses := 0
	for i in 101:
		arena.step()
		for event in arena.drain_events():
			if event.type == "ultimate_pulse" and event.get("move_id") == painter.signature_move_id:
				pulses += 1
				check(event.center == aim, "each wave stays at the marked point")
	check(pulses == 5 and opponent.hp < 5000, "Muddy Water resolves all five waves and hits an enemy entering the puddle")
	check(arena.field_zones.any(func(z: Dictionary) -> bool: return z.kind == "water" and z.center == aim), "Muddy Water leaves a temporary water field")
	if failures == 0:
		print("PASS test_johto_smeargle")
	quit(failures)
