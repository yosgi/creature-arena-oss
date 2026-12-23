extends "res://tests/support/battle_suite.gd"
# suite: slow
# Battle engine basics: time stepping, arena geometry, damage, fainting and victory for teams of three,
# terrain, untracked projectiles including barrels, AI dodging, smooth movement and determinism.

const BattleArena := preload("res://scripts/battle/battle_arena.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

const UNIT_STATES := ["benched", "entering", "idle", "seeking", "approaching", "retreating", "attacking", "recovering", "hurt", "fainted", "channeling"]
const PROJECTILE_END_REASONS := ["unit", "barrel", "bounds", "range", "cut", "clash", "returned", "split"]
# A single-tick turn above this angle while moving counts as sharp. The two shares cap how often
# sharp turns and jitter may occur.
const MOVE_STATES := ["approaching", "retreating", "seeking"]
const SHARP_TURN_DEG := 25.0
const SHARP_TURN_MAX_SHARE := 0.005
const JITTER_WINDOW_TICKS := 30
const JITTER_MAX_SHARE := 0.02
const MIN_MOVE_SPEED := 15.0

const MATCH_SECONDS_CAP := 500.0

var _last_state: Dictionary = {}     # "<sim id>/<unit id>" -> "state|target"


func _initialize() -> void:
	_base = BattleConfig.load_default().data
	_check(not _base.is_empty(), "config loads")
	_run("fixed_step_and_catchup_cap", _test_fixed_step)
	_run("config_accessors", _test_config_accessors)
	_run("arena_bounds_only", _test_arena_geometry)
	_run("faint_auto_swap_and_knockout", _test_faint_flow)
	_run("time_limit_and_battle_over", _test_time_limit)
	_run("terrain_damage_multipliers", _test_terrain_damage)
	_run("water_slows_movement", _test_water_speed)
	_run("grass_heals", _test_grass_heal)
	_run("terrain_expires", _test_terrain_expiry)
	_run("velocity_tracks_movement", _test_velocity)
	_run("projectile_flies_straight", _test_projectile_straight)
	_run("projectile_dodged_by_lateral_move", _test_projectile_lateral_dodge)
	_run("projectile_barrel_bounds_range", _test_projectile_collisions)
	_run("projectile_survives_target_swap", _test_projectile_target_swap)
	_run("projectile_aim_lead", _test_projectile_aim_lead)
	_run("ai_dodges_some_projectiles", _test_ai_dodge_rate)
	_run("ai_reacts_to_dash_windup", _test_ai_dash_dodge)
	_run("close_melee_clash_and_counter", _test_melee_exchange)
	_run("melee_clash_uses_both_attack_shapes", _test_melee_clash_reach)
	_run("ai_flees_telegraph_and_caster_still", _test_ai_flees_telegraph)
	_run("shared_action_pacing_and_snapshot", _test_shared_action_pacing)
	_run("speed_changes_reuse_and_charge", _test_speed_timing)
	_run("smooth_continuous_movement", _test_smooth_movement)
	_run("determinism", _test_determinism)
	_run("draw_streams_isolated_from_public", _test_draw_stream_isolation)
	_run("snapshot_has_no_rng_state", _test_snapshot_no_rng)
	_run("match_always_ends", _test_match_always_ends)
	_run("swap_in_avoids_occupied_spawn", _test_swap_in_avoids_occupied_spawn)
	_finish("test_battle_core")


func _validate_event(sim, ev: Dictionary) -> void:
	super(sim, ev)
	var type := String(ev.get("type", ""))
	match type:
		"projectile_ended":
			if typeof(ev.get("hit")) != TYPE_BOOL:
				_check(false, "projectile_ended.hit not bool")
			if not PROJECTILE_END_REASONS.has(String(ev.get("reason"))):
				_check(false, "projectile_ended bad reason %s" % ev.get("reason"))
			if bool(ev.get("hit")) != (String(ev.get("reason")) == "unit"):
				_check(false, "projectile_ended hit/reason mismatch")
			if String(ev.get("reason")) == "unit" and String(ev.get("unit_id", "")) == "":
				_check(false, "projectile_ended unit hit without unit_id")
			if String(ev.get("reason")) == "barrel" and String(ev.get("barrel_id", "")) == "":
				_check(false, "projectile_ended barrel hit without barrel_id")
		"unit_swapped":
			if typeof(ev.get("forced")) != TYPE_BOOL:
				_check(false, "unit_swapped.forced not bool")
		"ai_state_changed":
			var st := String(ev.get("state"))
			if not UNIT_STATES.has(st):
				_check(false, "bad unit state %s" % st)
			var key := "%d/%s" % [sim.get_instance_id(), String(ev.get("unit_id"))]
			var sig := "%s|%s" % [st, String(ev.get("target_id"))]
			if _last_state.get(key, "benched|") == sig:
				_check(false, "ai_state_changed emitted without change: %s %s" % [key, sig])
			_last_state[key] = sig
		"card_played":
			if typeof(ev.get("auto")) != TYPE_BOOL:
				_check(false, "card_played.auto not bool")
		"unit_spawned", "projectile_launched":
			var pos_field := "position" if type == "unit_spawned" else "from"
			if typeof(ev.get(pos_field)) != TYPE_VECTOR2:
				_check(false, "%s.%s not Vector2" % [type, pos_field])


# Steps until the active unit of both sides has finished entering.
func _settle(sim, sink: Array = []) -> void:
	for i in 600:
		var p = sim.get_active_unit("player")
		var o = sim.get_active_unit("opponent")
		if p != null and o != null and p.state != "entering" and o.state != "entering":
			return
		sim.step()
		sink.append_array(_drain(sim))


# Stops resources and charge so a test observes only the fight.
func _quiet(d: Dictionary) -> void:
	var res: Dictionary = d["resources"]
	(res["pokeballs"] as Dictionary)["natural_interval"] = 0.0
	# Fixed actions removed resources.draw; writing to a missing key would abort this override.
	if res.has("draw"):
		(res["draw"] as Dictionary)["natural_interval"] = 0.0
	(d["cards"]["signature"] as Dictionary)["charge_seconds"] = 0.0
	(d["barrels"] as Dictionary)["interval"] = 0.0


func _test_shared_action_pacing() -> void:
	var mutate := func(d: Dictionary) -> void:
		_quiet(d)
		for creature in (d["creatures"] as Dictionary).values():
			(creature as Dictionary)["max_hp"] = 100000
	var sim = _new_sim(53, mutate)
	var interval := float(sim.config.section("combat").get("action_start_interval", 0.0))
	_check(interval >= 1.5, "shared action interval is configured")
	var starts := {}
	var checked_snapshot := false
	for i in 450:
		sim.step()
		for ev in _drain(sim):
			if String(ev.get("type", "")) != "attack_started":
				continue
			var uid := String(ev["unit_id"])
			var time := float(ev["time"])
			if starts.has(uid) and not bool(ev.get("counter", false)):
				var previous: Dictionary = starts[uid]
				_check(time - float(previous["time"]) >= float(previous["interval"]) - 1.0 / float(sim.tick_rate) - 0.001,
					"%s cannot alternate moves faster than shared interval" % uid)
			var mv: Dictionary = sim.config.move(String(ev["move_id"]))
			# A form's action_interval_multiplier shares the beat with statuses such as haste
			starts[uid] = {"time": time, "interval": float(mv.get("action_start_interval", interval)) * sim.action_interval_multiplier(sim.units[uid])}
			if not checked_snapshot:
				var snap: Dictionary = sim.snapshot("player")
				var restored = BattleSim.new(sim.config, 53)
				restored.load_snapshot(snap)
				var live = sim.units[uid]
				var copy = restored.units[uid]
				_check(is_equal_approx(live.action_cooldown, copy.action_cooldown), "shared cooldown survives snapshot")
				_check(live.move_cooldowns == copy.move_cooldowns, "individual move cooldowns survive snapshot")
				checked_snapshot = true
	_check(checked_snapshot and starts.size() >= 2, "both sides cast during pacing test")


func _test_speed_timing() -> void:
	var sim = _new_sim(55)
	var fast = sim.get_active_unit("player")
	var slow = sim.get_active_unit("opponent")
	fast.speed = 200.0
	slow.speed = 20.0
	fast.state = "idle"
	slow.state = "idle"
	var mid: String = fast.move_ids[0]
	var base := float(sim.config.move(mid)["cooldown"])
	var ai = sim._unit_ai
	ai._start_attack(sim, fast, ai._target_info(sim, slow.id), mid)
	ai._start_attack(sim, slow, ai._target_info(sim, fast.id), mid)
	_check(is_equal_approx(float(fast.move_cooldowns[mid]), base * 0.88), "fast unit reaches the ordinary cooldown floor")
	_check(is_equal_approx(float(slow.move_cooldowns[mid]), base * 1.12), "slow unit reaches the ordinary cooldown ceiling")
	sim.rules._tick_signature(sim, fast.side, 1.0)
	sim.rules._tick_signature(sim, slow.side, 1.0)
	_check(fast.signature_charge > slow.signature_charge, "the faster form gains more signature charge at the same stage")
	var before: float = fast.signature_charge
	sim.apply_status(fast, "rooted", 2.0, slow.id)
	sim.rules._tick_signature(sim, fast.side, 1.0)
	_check(is_equal_approx(float(fast.signature_charge) - before, before), "rooted movement does not slow passive charge")


func _close_exchange(seed: int):
	var sim = _new_sim(seed, _quiet)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	for unit in [a, b]:
		unit.state = "idle"
		unit.identity_key = ""
		unit.move_style = "melee"
		unit.type = "normal"
		unit.secondary_type = ""
		unit.action_cooldown = 0.0
	a.position = Vector2(235, 325)
	b.position = a.position + Vector2(0, -a.radius - b.radius - 4.0)
	return sim


func _test_melee_exchange() -> void:
	var sim = _close_exchange(17)
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	var ai = sim._unit_ai
	var slam := "canon_body_slam"
	var start: float = a.position.distance_to(b.position)
	ai._start_attack(sim, a, ai._target_info(sim, b.id), slam)
	ai._start_attack(sim, b, ai._target_info(sim, a.id), slam)
	b.action_time_left += 0.045
	var clash_events: Array = []
	var dt := 1.0 / float(sim.tick_rate)
	for i in range(int(0.6 / dt)):
		_step_seconds(sim, dt, clash_events)
		if not _find(clash_events, "melee_clash").is_empty():
			var first: Vector2 = a.position
			var reply: Vector2 = b.position
			_step_seconds(sim, 0.08, clash_events)
			_check(a.position == first and b.position == reply and _find(clash_events, "knockback").is_empty(),
				"locked blades hold both fighters still before recoil")
			_step_seconds(sim, 0.32, clash_events)
			_check(_find(clash_events, "melee_clash_beat").size() == 2 and _find(clash_events, "damage").is_empty(),
				"three exchanges play before either fighter takes damage")
			_step_seconds(sim, 0.36, clash_events)
			break
	var results := _find(clash_events, "battle_clash_resolved")
	var hits := _find(clash_events, "damage")
	_check(_find(clash_events, "melee_clash").size() == 1 and results.size() == 1 and hits.size() == 1,
		"three blade exchanges lead to one decisive hit")
	if results.size() == 1 and hits.size() == 1:
		_check(results[0]["damage_multiplier"] == 1.5 and hits[0]["target_id"] == results[0]["loser_id"]
			and hits[0]["source_id"] == results[0]["winner_id"], "only the loser takes the boosted hit")
	var recoils := _find(clash_events, "knockback")
	_check(recoils.size() == 1 and results.size() == 1 and recoils[0]["unit_id"] == results[0]["loser_id"],
		"the defeated fighter recoils while the winner holds their stance")
	_check(a.position.distance_to(b.position) > start + 24.0, "only the loser gives up ground")
	_check(a.current_move_id == "" and b.current_move_id == "", "the two interrupted heavy swings cannot resolve afterward")
	b.position = a.position + Vector2(0, -a.radius - b.radius - 4.0)
	ai._start_attack(sim, a, ai._target_info(sim, b.id), slam)
	ai._start_attack(sim, b, ai._target_info(sim, a.id), slam)
	var next_exchange: Array = []
	_step_seconds(sim, 0.55, next_exchange)
	_check(_find(next_exchange, "melee_clash").is_empty() and not _find(next_exchange, "damage").is_empty(), "repeated clashes cannot stall the next exchange")

	sim = _close_exchange(18)
	a = sim.get_active_unit("player")
	b = sim.get_active_unit("opponent")
	ai = sim._unit_ai
	var replies: Array[String] = ["tackle"]
	b.move_ids = replies
	b.role = "speedster"
	b.speed = 122.0
	b.action_cooldown = 0.65
	ai._start_attack(sim, a, ai._target_info(sim, b.id), slam)
	ai._mem(b)["seen"]["melee:" + a.id] = {"react": true, "at_tick": 0, "sign": 1.0}
	var exchange: Array = []
	_step_seconds(sim, 0.93, exchange)
	_check(_find(exchange, "melee_missed", {"unit_id": a.id}).size() == 1 and _find(exchange, "damage", {"source_id": a.id}).is_empty(), "the backstep clears a heavy hit and opens recovery")
	_check(_find(exchange, "attack_started", {"unit_id": b.id, "counter": true}).size() == 1, "the defender answers the miss with a ready attack")
	_check(not _find(exchange, "damage", {"source_id": b.id, "target_id": a.id}).is_empty(), "the close-range counter reconnects")


func _test_melee_clash_reach() -> void:
	for reach in [52.0, 35.0]:
		var sim = _close_exchange(19)
		var a = sim.get_active_unit("player")
		var b = sim.get_active_unit("opponent")
		var ai = sim._unit_ai
		var slam := "canon_body_slam"
		var blade := "fixture_clash_blade"
		var move: Dictionary = sim.config.move(slam).duplicate()
		move["range"] = 20.0
		sim.config.section("moves")[blade] = move
		sim.config.section("attack_patterns")[b.form_id] = {
			blade: {"kind": "cleave", "arc": 72.0, "reach": reach},
		}
		b.move_ids.assign([blade])
		b.position = a.position + Vector2(0.0, -a.radius - b.radius - 45.0)
		var can_reach: bool = reach > 45.0
		if can_reach:
			var forward: Vector2 = b.position.direction_to(a.position)
			_check(sim.melee_reaches(b, a, blade, move, forward) and not sim.melee_reaches(b, a, blade, move, forward.orthogonal()),
				"the authored swing reaches at the same distance only when it faces the target")
		ai._start_attack(sim, a, ai._target_info(sim, b.id), slam)
		var replied: bool = ai._try_melee_reply(sim, b)
		_check(replied == can_reach, "the AI checks the authored reach outside the old body-gap limit")
		if not replied:
			ai._start_attack(sim, b, ai._target_info(sim, a.id), blade)
		b.action_time_left += 0.045
		var events: Array = []
		_step_seconds(sim, 0.56, events)
		_check(_find(events, "melee_clash").size() == int(can_reach), "both swings must reach across the actual gap")
		var first_hit := _find(events, "damage", {"source_id": a.id, "target_id": b.id})
		_check(first_hit.is_empty() == can_reach, "the longer attack lands when the shorter one cannot clash")


# Puts a ranged unit at the end of its windup and fires through resolve_attack.
func _fire(sim, u, target) -> Dictionary:
	var proj_id := ""
	for m in u.move_ids:
		if String(sim.config.move(m).get("kind", "")) == "projectile":
			proj_id = m
	u.current_move_id = proj_id
	u.target_id = target.id
	sim.resolve_attack(u)
	u.current_move_id = ""
	return sim.projectiles[sim.projectiles.size() - 1] if not sim.projectiles.is_empty() else {}


func _test_fixed_step() -> void:
	var sim = _new_sim(1)
	_check(sim.tick_rate == int(_base["sim"]["tick_rate"]), "tick_rate from config")
	_check(sim.tick == 0, "tick starts at 0")
	sim.advance(0.0)
	_check(is_zero_approx(sim.elapsed), "advance(0) does nothing")
	sim.advance(1.0 / float(sim.tick_rate) * 3.0 + 0.0001)
	_check(is_equal_approx(sim.elapsed, 3.0 / float(sim.tick_rate)) and sim.tick == 3, "advance runs whole ticks only")
	var before: float = sim.elapsed
	sim.advance(10.0)
	var ticks := int(round((sim.elapsed - before) * float(sim.tick_rate)))
	_check(ticks == 10 and sim.tick == 13, "advance catches up at most 10 ticks (got %d)" % ticks)
	sim.advance(0.5 / float(sim.tick_rate))
	_check(is_equal_approx(sim.elapsed, before + 10.0 / float(sim.tick_rate)), "excess backlog dropped")
	var evs: Array = sim.drain_events()
	_check(not _find(evs, "battle_started").is_empty(), "battle_started emitted")
	_check(_find(evs, "unit_spawned").size() == 2, "two unit_spawned at start")
	_check(int(_find(evs, "battle_started")[0]["tick"]) == 0, "constructor events have tick 0")


func _test_config_accessors() -> void:
	var cfg = _cfg()
	_check(not cfg.creature("pikachu").is_empty(), "creature accessor")
	_check(String(cfg.move("ember").get("kind")) == "projectile", "move accessor")
	_check(String(cfg.move("thunderbolt").get("kind")) == "signature", "signature move accessor")
	_check(float(cfg.terrain("water").get("speed_multiplier")) == 1.0, "elemental terrain leaves shared movement speed unchanged")
	_check(int(cfg.card("swap").get("cost")) > 0, "card accessor")
	_check(cfg.card_kind("swap") == "swap" and cfg.card_kind("partner") == "partner" and cfg.card_kind("evolve") == "evolve" and cfg.card_kind("signature") == "signature", "card_kind default")
	_check(not (_base["cards"] as Dictionary).has("terrain_grass") and not (_base["cards"] as Dictionary).has("terrain_water"), "v3: terrain cards removed")
	_check(not (_base["arena"] as Dictionary).has("obstacles"), "v3: fixed obstacles removed")
	_check(int(_base["version"]) == 5, "config version 5")
	for side in ["player", "opponent"]:
		_check((_base["teams"][side] as Array).size() == 3, "%s team has 3 creatures" % side)
	for r in ["ranged", "melee", "tank", "support"]:
		_check(not cfg.move_style(r).is_empty() and cfg.role(r) == cfg.move_style(r), "move_style profile %s" % r)
	for sid in ["atk_up", "def_up", "slow", "regen", "burn", "mark", "taunt"]:
		_check(not cfg.status_def(sid).is_empty(), "status %s defined" % sid)
	_check(is_equal_approx(cfg.type_multiplier("water", "fire"), 2.0), "type multiplier")
	_check(is_equal_approx(cfg.type_multiplier("normal", "fire"), 1.0), "type multiplier default")
	_check(not _base.has("energy") and not _base.has("commands"), "v1 energy/commands sections removed")
	var sim = BattleSim.new(cfg, 1)
	_check(sim.get_card_cost("swap", "player") == int(_base["cards"]["swap"]["cost"]), "cost by def id")
	_check(sim.get_card_cost("evolve", "player") == int(_base["cards"]["evolve"]["cost"]), "evolve cost")
	_check(sim.other_side("player") == "opponent" and sim.other_side("opponent") == "player", "other_side")
	_check(not sim.is_tactics_enabled("player") and sim.is_tactics_enabled("opponent") == bool(_base["tactics"]["opponent_enabled"]), "default tactics switches")
	for uid in sim.units:
		var u = sim.units[uid]
		_check(u.signature_move_id == String(_base["creatures"][u.creature_id]["signature"]), "%s signature move" % uid)
		# u.role is one of the five roles; the shared movement profile is u.move_style
		var st1: Dictionary = BattleUnit.stage_entry(_base["creatures"][u.creature_id], 1)
		_check(u.role == String(_base["creatures"][u.creature_id].get("unite_role", "")) and u.evolution_stage == 1, "%s role / stage 1" % uid)
		_check(u.move_style == String(st1.get("move_style", _base["creatures"][u.creature_id]["role"])), "%s move_style" % uid)
		_check(u.partner_skill_id == String(_base["creatures"][u.creature_id]["partner_skill"]), "%s partner skill" % uid)


func _test_arena_geometry() -> void:
	var arena := BattleArena.new()
	arena.setup(_base["arena"])
	_check(not "obstacles" in arena, "arena has no obstacle list")
	_check(arena.has_line_of_sight(Vector2(20, 20), Vector2(460, 556)), "line of sight always clear")
	_check(arena.has_line_of_sight(Vector2(240, 100), Vector2(240, 500), 6.0), "line of sight with margin")
	var p := Vector2(240, 300)
	var q: Vector2 = arena.resolve_move(p, p + Vector2(3, 3), 18.0)
	_check(q.is_equal_approx(p + Vector2(3, 3)), "free movement in the middle")
	var b: Vector2 = arena.resolve_move(Vector2(20, 20), Vector2(-50, -50), 18.0)
	_check(b.x >= 18.0 and b.y >= 18.0, "resolve_move clamps to bounds")
	_check(arena.is_blocked(Vector2(5, 300), 18.0) and not arena.is_blocked(Vector2(240, 300), 18.0), "is_blocked only at bounds")
	var off: Vector2 = arena.partner_spawn_point("player") - arena.spawn_point("player")
	var off_o: Vector2 = arena.partner_spawn_point("opponent") - arena.spawn_point("opponent")
	_check(off.is_equal_approx(Vector2(_base["arena"]["partner_spawn_offset"][0], _base["arena"]["partner_spawn_offset"][1])) and off_o.is_equal_approx(-off), "partner spawn offset (mirrored for opponent)")


func _test_faint_flow() -> void:
	var sim = _new_sim(3, _quiet)
	_settle(sim)
	_drain(sim)
	var first_id: String = sim.active["opponent"]
	sim.units[first_id].hp = 1
	var balls_before: int = int(sim.get_side_state("opponent")["pokeballs"])
	var evs: Array = []
	for i in 30 * 30:
		sim.step()
		evs.append_array(_drain(sim))
		if not _find(evs, "unit_fainted", {"unit_id": first_id}).is_empty():
			break
	_check(_find(evs, "unit_fainted", {"unit_id": first_id}).size() == 1, "unit_fainted emitted")
	var fi := -1
	var si := -1
	for i in evs.size():
		if String(evs[i]["type"]) == "unit_fainted" and fi < 0:
			fi = i
		if String(evs[i]["type"]) == "unit_swapped" and si < 0:
			si = i
	_check(fi >= 0 and si > fi, "unit_fainted before forced unit_swapped")
	_check(sim.units[first_id].state == "fainted" and not sim.units[first_id].is_alive(), "fainted state")
	var swapped := _find(evs, "unit_swapped", {"side": "opponent", "forced": true})
	_check(swapped.size() == 1 and String(swapped[0]["out_id"]) == first_id, "forced swap after faint")
	var second_id: String = sim.active["opponent"]
	_check(second_id != first_id and second_id != "", "replacement active")
	_check(_find(evs, "card_played", {"side": "opponent"}).is_empty(), "forced swap uses no card")
	_check(_find(evs, "pokeballs_changed", {"side": "opponent", "reason": "card"}).is_empty(), "forced swap costs no pokeballs")
	_check(int(sim.get_side_state("opponent")["pokeballs"]) >= balls_before, "pokeballs not spent on forced swap")
	_check(not sim.is_over, "battle continues with bench")
	# The remaining two members must also faint before the battle is lost
	for k in 2:
		_settle(sim, evs)
		_check(not sim.is_over, "battle continues while a creature remains (%d)" % k)
		var cur_id: String = sim.active["opponent"]
		sim.units[cur_id].hp = 1
		var atk = sim.get_active_unit("player")
		sim.apply_hit(atk, sim.units[cur_id], atk.move_ids[0])
		evs.append_array(_drain(sim))
		_check(sim.units[cur_id].state == "fainted", "opponent %s fainted" % cur_id)
		sim.step()
		evs.append_array(_drain(sim))
	_check(_find(evs, "unit_fainted", {"side": "opponent"}).size() == 3, "all three opponent creatures fainted")
	_check(sim.is_over and sim.winner == "player" and sim.end_reason == "knockout", "knockout win")
	_check(sim.active["opponent"] == "", "no active after wipe")
	var ended := _find(evs, "battle_ended")
	_check(ended.size() == 1 and String(ended[0]["winner"]) == "player" and String(ended[0]["reason"]) == "knockout", "battle_ended knockout")
	_check(sim.projectiles.is_empty() and sim.telegraphs.is_empty(), "projectiles/telegraphs cleared at end")
	var t: float = sim.elapsed
	sim.advance(1.0)
	_check(is_equal_approx(sim.elapsed, t) and _drain(sim).is_empty(), "no ticks after battle end")
	var hand: Array = sim.get_hand("player")
	if not hand.is_empty():
		var rej: Dictionary = sim.can_play_card("player", String(hand[0]["card_id"]), {})
		_check(String(rej["reason"]) == "battle_over", "battle_over reason")


func _test_time_limit() -> void:
	var sim = _new_sim(1, func(d: Dictionary) -> void:
		(d["sim"] as Dictionary)["match_time_limit"] = 3.0)
	var evs: Array = []
	_settle(sim, evs)
	for unit in sim.all_on_field_units():
		unit.move_ids.clear()
	sim.units[sim.active["opponent"]].hp -= 30
	_step_seconds(sim, 4.0, evs)
	_check(sim.is_over and sim.end_reason == "time_limit", "time limit ends match")
	_check(sim.winner == "player", "higher HP ratio wins on time")
	_check(_find(evs, "battle_ended", {"reason": "time_limit", "winner": "player"}).size() == 1, "battle_ended time_limit")
	_check(absf(sim.elapsed - 3.0) < 1.5 / float(sim.tick_rate), "ends at the limit")


func _test_terrain_damage() -> void:
	# Two sims with the same seed and state differ only in terrain, so the same move must differ in
	# damage
	var cases := [
		# Units carry derived moves named <id>@<form> when move_tuning applies to them
		["water", "player", "canon_water_gun@squirtle", 1.5],
		["water", "opponent", "ember", 1.0],
		["grass", "opponent", "razor_leaf", 1.5],
	]
	for c in cases:
		var terrain_id: String = c[0]
		var atk_side: String = c[1]
		var move_id: String = c[2]
		var base_id: String = move_id.split("@")[0]
		var expected: float = c[3]
		var mutate := func(d: Dictionary) -> void:
			for id in d["moves"]:
				var move: Dictionary = d["moves"][id]
				if String(move.get("base_id", String(id).split("@")[0])) == base_id:
					move["power"] = 60
			# The cases assume the starters, whatever the default line-up is
			d["teams"]["opponent"] = ["charmander", "squirtle", "bulbasaur"]
		var a = _new_sim(11, mutate)
		var b = _new_sim(11, mutate)
		_settle(a)
		_settle(b)
		b.set_terrain(terrain_id, "player")
		_drain(a)
		_drain(b)
		var atk_a = null
		for uid in a.teams[atk_side]:
			for candidate in a.units[uid].move_ids:
				if a.config.base_move_id(candidate) == base_id:
					atk_a = a.units[uid]
					move_id = candidate
					break
			if atk_a != null:
				break
		if not _check(atk_a != null, "team carries canonical move %s" % base_id):
			continue
		var atk_b = b.units[atk_a.id]
		var tgt_a = a.get_active_unit(a.other_side(atk_side))
		var tgt_b = b.get_active_unit(b.other_side(atk_side))
		for t in [tgt_a, tgt_b]:
			t.max_hp = 100000
			t.hp = 100000
		a.apply_hit(atk_a, tgt_a, move_id)
		b.apply_hit(atk_b, tgt_b, move_id)
		var da := _find(_drain(a), "damage")
		var db := _find(_drain(b), "damage")
		if not _check(da.size() == 1 and db.size() == 1, "damage events for %s" % move_id):
			continue
		var na: int = int(da[0]["amount"])
		var nb: int = int(db[0]["amount"])
		_check((na == nb) == is_equal_approx(expected, 1.0), "%s only changes for a matching field" % move_id)
		_check(absf(float(nb) / float(na) - expected) < 0.05, "%s ratio %.3f ~ %.2f" % [move_id, float(nb) / float(na), expected])
		_check(is_equal_approx(float(db[0]["terrain_multiplier"]), expected) and is_equal_approx(float(da[0]["terrain_multiplier"]), 1.0), "terrain_multiplier field")
		_check(tgt_b.hp == 100000 - nb, "damage applied to hp")


func _setup_far_apart(sim) -> void:
	_settle(sim)
	var p = sim.get_active_unit("player")
	var o = sim.get_active_unit("opponent")
	p.position = Vector2(240, 550)
	o.position = Vector2(240, 26)


func _test_water_speed() -> void:
	var a = _new_sim(5)
	var b = _new_sim(5)
	_setup_far_apart(a)
	_setup_far_apart(b)
	b.set_terrain("water", "player")
	_check(is_equal_approx(b.terrain_speed_multiplier(), float(_base["terrains"]["water"]["speed_multiplier"])), "speed multiplier")
	var pa: Vector2 = a.get_active_unit("player").position
	var pb: Vector2 = b.get_active_unit("player").position
	_step_seconds(a, 0.5)
	_step_seconds(b, 0.5)
	var ma: float = a.get_active_unit("player").position.distance_to(pa)
	var mb: float = b.get_active_unit("player").position.distance_to(pb)
	_check(ma > 1.0, "unit moves in neutral (%.1f)" % ma)
	_check(absf(mb / ma - 1.0) < 0.05, "water field does not slow off-type movement (%.1f vs %.1f)" % [mb, ma])


func _test_grass_heal() -> void:
	var a = _new_sim(5)
	var b = _new_sim(5)
	_setup_far_apart(a)
	_setup_far_apart(b)
	for s in [a, b]:
		for side in ["player", "opponent"]:
			var u = s.get_active_unit(side)
			u.hp = u.max_hp / 2
			if side == "player":
				u.secondary_type = "grass"
			u.speed = 0.0  # Far apart and still, so they cannot hit each other

	b.set_terrain("grass", "player")
	_drain(a)
	_drain(b)
	var evs_a: Array = []
	var evs_b: Array = []
	var secs := 3.0
	_step_seconds(a, secs, evs_a)
	_step_seconds(b, secs, evs_b)
	for side in ["player", "opponent"]:
		var ua = a.get_active_unit(side)
		var ub = b.get_active_unit(side)
		var expected: int = int(floor(float(ub.max_hp) * float(_base["terrains"]["grass"]["heal_per_second_pct"]) * secs))
		_check(ua.hp == ua.max_hp / 2, "%s no heal in neutral" % side)
		var terrain_heals := _find(evs_b, "heal", {"unit_id": ub.id})
		if side == "player":
			_check(ub.hp >= ub.max_hp / 2 + maxi(1, expected - 1), "Grass as a secondary type qualifies for healing")
			_check(not terrain_heals.is_empty() and bool(terrain_heals[0].get("periodic", false)), "terrain healing is tagged periodic")
		else:
			_check(ub.hp == ub.max_hp / 2 and terrain_heals.is_empty(), "off-type opponents do not receive grass healing")
	_check(_find(evs_a, "heal").is_empty(), "no heal events in neutral")


func _test_terrain_expiry() -> void:
	var sim = _new_sim(2, func(d: Dictionary) -> void:
		(d["terrains"]["water"] as Dictionary)["duration"] = 2.0)
	_drain(sim)
	sim.set_terrain("water", "player")
	var t0: float = sim.elapsed
	var evs: Array = []
	_step_seconds(sim, 1.9, evs)
	_check(sim.terrain == "water", "still water before duration")
	_step_seconds(sim, 0.2, evs)
	_check(sim.terrain == "neutral" and is_zero_approx(sim.terrain_time_left), "back to neutral")
	var expired := _find(evs, "terrain_expired")
	_check(expired.size() == 1 and String(expired[0]["terrain"]) == "water", "terrain_expired water")
	if expired.size() == 1:
		_check(absf(float(expired[0]["time"]) - t0 - 2.0) <= 1.5 / float(sim.tick_rate), "expires after duration")
	_check(is_equal_approx(sim.terrain_speed_multiplier(), 1.0), "speed effect removed")


func _test_velocity() -> void:
	var sim = _new_sim(5)
	_setup_far_apart(sim)
	sim.step()
	_drain(sim)
	for i in 10:
		var before: Vector2 = sim.get_active_unit("player").position
		sim.step()
		_drain(sim)
		var u = sim.get_active_unit("player")
		var expect: Vector2 = (u.position - before) * float(sim.tick_rate)
		_check(u.velocity.distance_to(expect) < 0.01, "velocity = displacement / dt (%s vs %s)" % [u.velocity, expect])
	var bench = sim.get_bench_units("player")[0]
	_check(bench.velocity == Vector2.ZERO, "benched unit has zero velocity")


# A projectile keeps its direction and speed when the target moves after launch.
func _test_projectile_straight() -> void:
	var sim = _new_sim(4, _quiet)
	_settle(sim)
	var p = sim.get_active_unit("player")
	var o = sim.get_active_unit("opponent")
	p.position = Vector2(240, 400)
	o.position = Vector2(240, 250)
	var proj := _fire(sim, p, o)
	if not _check(not proj.is_empty(), "projectile launched"):
		return
	var launched := _find(_drain(sim), "projectile_launched")
	_check(launched.size() == 1 and String(launched[0]["side"]) == "player" and typeof(launched[0]["velocity"]) == TYPE_VECTOR2, "launch event has side and velocity")
	for k in ["id", "move_id", "owner_id", "side", "position", "velocity", "travel_left"]:
		_check(proj.has(k), "projectile field %s" % k)
	var v0: Vector2 = proj["velocity"]
	_check(absf(v0.x) < 0.001 and v0.y < 0.0, "aimed straight up at target")
	# Move the target sideways; the projectile must not turn
	o.position = Vector2(400, 250)
	for i in 5:
		sim.step()
		_drain(sim)
		if sim.projectiles.is_empty():
			break
		var cur: Dictionary = sim.projectiles[0]
		_check(Vector2(cur["velocity"]).is_equal_approx(v0), "velocity unchanged in flight")
		_check(absf(Vector2(cur["position"]).x - 240.0) < 0.001, "flies on a straight line")


# The same projectile hits a still target and misses one that steps 40 px aside after launch.
func _test_projectile_lateral_dodge() -> void:
	for dodge in [false, true]:
		var sim = _new_sim(4, _quiet)
		_settle(sim)
		var p = sim.get_active_unit("player")
		var o = sim.get_active_unit("opponent")
		p.position = Vector2(240, 420)
		o.position = Vector2(240, 270)
		_fire(sim, p, o)
		_drain(sim)
		var evs: Array = []
		for i in 60:
			# Step only the projectile; the test owns the unit positions
			o.position = Vector2(240.0 + (40.0 if dodge else 0.0), 270.0)
			sim._update_projectiles()
			evs.append_array(_drain(sim))
			if sim.projectiles.is_empty():
				break
		var ended := _find(evs, "projectile_ended")
		if not _check(ended.size() == 1, "projectile ended (dodge=%s)" % dodge):
			continue
		if dodge:
			_check(not bool(ended[0]["hit"]) and String(ended[0]["reason"]) != "unit", "lateral move dodges (reason %s)" % ended[0]["reason"])
			_check(_find(evs, "damage").is_empty(), "no damage when dodged")
		else:
			_check(bool(ended[0]["hit"]) and String(ended[0]["unit_id"]) == o.id, "stationary target is hit")
			_check(_find(evs, "damage", {"target_id": o.id}).size() == 1, "damage on hit")


func _test_projectile_collisions() -> void:
	# A landed barrel in front of the target stops the projectile and takes the damage
	var sim = _new_sim(6, _quiet)
	_settle(sim)
	var p = sim.get_active_unit("player")
	var o = sim.get_active_unit("opponent")
	p.position = Vector2(240, 420)
	o.position = Vector2(240, 220)
	var bpos := Vector2(240, 320)
	sim.barrels.append({"id": "barrel_99", "position": bpos, "hp": 40, "max_hp": 40, "state": "landed", "time_left": 0.0})
	var draw_before: float = float(sim.get_side_state("player")["draw_progress"])
	_fire(sim, p, o)
	var evs: Array = []
	for i in 60:
		sim._update_projectiles()
		evs.append_array(_drain(sim))
		if sim.projectiles.is_empty():
			break
	var ended := _find(evs, "projectile_ended")
	if _check(ended.size() == 1 and String(ended[0]["reason"]) == "barrel" and String(ended[0]["barrel_id"]) == "barrel_99", "projectile stopped by barrel"):
		var pos: Vector2 = ended[0]["position"]
		_check(absf(pos.distance_to(bpos) - sim.barrel_radius()) < 1.0, "ends at barrel edge (%s)" % pos)
		_check(not bool(ended[0]["hit"]), "barrel hit is not a unit hit")
	_check(_find(evs, "damage").is_empty(), "no unit damage through barrel")
	_check(_find(evs, "barrel_damaged", {"barrel_id": "barrel_99", "side": "player", "source_id": p.id}).size() == 1, "barrel damaged by projectile")
	_check(is_equal_approx(float(sim.get_side_state("player")["draw_progress"]), draw_before), "barrel damage gives no draw progress")
	# A telegraphed barrel does not block projectiles
	var simw = _new_sim(6, _quiet)
	_settle(simw)
	p = simw.get_active_unit("player")
	o = simw.get_active_unit("opponent")
	p.position = Vector2(240, 420)
	o.position = Vector2(240, 220)
	o.speed = 0.0
	simw.barrels.append({"id": "barrel_98", "position": bpos, "hp": 40, "max_hp": 40, "state": "warning", "time_left": 5.0})
	_fire(simw, p, o)
	evs.clear()
	for i in 60:
		simw._update_projectiles()
		evs.append_array(_drain(simw))
		if simw.projectiles.is_empty():
			break
	ended = _find(evs, "projectile_ended")
	_check(ended.size() == 1 and String(ended[0]["reason"]) == "unit", "warning barrel does not block projectiles")
	# Once the target is pulled away, the projectile vanishes at range * max_travel_factor
	var sim2 = _new_sim(6, _quiet)
	_settle(sim2)
	p = sim2.get_active_unit("player")
	o = sim2.get_active_unit("opponent")
	p.position = Vector2(240, 560)
	o.position = Vector2(240, 400)
	var proj := _fire(sim2, p, o)
	var from: Vector2 = proj["position"]
	o.position = Vector2(60, 40)
	evs.clear()
	for i in 120:
		sim2._update_projectiles()
		evs.append_array(_drain(sim2))
		if sim2.projectiles.is_empty():
			break
	ended = _find(evs, "projectile_ended")
	var mv: Dictionary = _base["moves"][String(proj["move_id"])]
	var max_travel: float = float(mv["range"]) * float(_base["projectiles"]["max_travel_factor"])
	if _check(ended.size() == 1 and String(ended[0]["reason"]) == "range", "projectile expires by range"):
		var dist: float = Vector2(ended[0]["position"]).distance_to(from)
		_check(absf(dist - max_travel) < 1.0, "travel distance %.1f ~ %.1f" % [dist, max_travel])
	# A diagonal shot near the edge leaves the arena
	var sim3 = _new_sim(6, _quiet)
	_settle(sim3)
	p = sim3.get_active_unit("player")
	o = sim3.get_active_unit("opponent")
	p.position = Vector2(100, 60)
	o.position = Vector2(30, 30)
	_fire(sim3, p, o)
	o.position = Vector2(400, 500)
	evs.clear()
	for i in 60:
		sim3._update_projectiles()
		evs.append_array(_drain(sim3))
		if sim3.projectiles.is_empty():
			break
	ended = _find(evs, "projectile_ended")
	if _check(ended.size() == 1 and String(ended[0]["reason"]) == "bounds", "projectile leaves through bounds"):
		var bp: Vector2 = ended[0]["position"]
		_check(bp.x <= 0.5 or bp.y <= 0.5, "ends on the boundary (%s)" % bp)


# A target that leaves does not cancel the projectile, and an entering replacement cannot be hit.
func _test_projectile_target_swap() -> void:
	var sim = _new_sim(4, _quiet)
	_settle(sim)
	var p = sim.get_active_unit("player")
	var o = sim.get_active_unit("opponent")
	p.position = Vector2(240, 450)
	o.position = Vector2(240, 250)
	var proj := _fire(sim, p, o)
	var pid := String(proj["id"])
	_drain(sim)
	sim.swap_in("opponent", sim.get_swap_target("opponent"), false)
	var evs := _drain(sim)
	_check(_find(evs, "projectile_ended", {"projectile_id": pid}).is_empty(), "swap does not cancel projectile")
	_check(sim.projectiles.size() == 1, "projectile still in flight")
	sim._update_projectiles()
	_check(_find(_drain(sim), "projectile_ended", {"projectile_id": pid}).is_empty(), "keeps flying after swap")


func _test_projectile_aim_lead() -> void:
	var sim = _new_sim(4, func(d: Dictionary) -> void:
		_quiet(d)
		(d["projectiles"] as Dictionary)["aim_lead"] = 1.0)
	_settle(sim)
	var p = sim.get_active_unit("player")
	var o = sim.get_active_unit("opponent")
	p.position = Vector2(240, 450)
	o.position = Vector2(240, 250)
	o.velocity = Vector2(80, 0)
	_drain(sim)
	var proj := _fire(sim, p, o)
	var mv: Dictionary = _base["moves"][String(proj["move_id"])]
	var flight: float = 200.0 / float(mv["projectile_speed"])
	var expect := Vector2(240, 250) + Vector2(80, 0) * flight
	var ev := _find(_drain(sim), "projectile_launched")
	_check(ev.size() == 1 and Vector2(ev[0]["to"]).distance_to(expect) < 0.5, "aim point leads moving target (%s vs %s)" % [ev[0]["to"] if ev.size() == 1 else "-", expect])
	_check(Vector2(proj["velocity"]).x > 0.0, "direction leads to the right")


# Over whole matches some projectiles hit and some miss, so dodging is observable.
func _test_ai_dodge_rate() -> void:
	var launched := 0
	var hits := 0
	var dodge_moves := 0
	for s in [1, 2, 3, 4]:
		var sim = _new_sim(s, Callable(), true)
		while not sim.is_over and sim.elapsed < 90.0:
			sim.step()
			for ev in _drain(sim):
				match String(ev["type"]):
					"projectile_launched":
						launched += 1
					"projectile_ended":
						if bool(ev["hit"]):
							hits += 1
			# Units move sideways while an enemy projectile approaches
			for side in ["player", "opponent"]:
				var u = sim.get_active_unit(side)
				if u == null or u.velocity.length() < 1.0:
					continue
				for pr in sim.projectiles:
					if String(pr["side"]) == side:
						continue
					var pv: Vector2 = pr["velocity"]
					if absf(u.velocity.normalized().dot(pv.normalized())) < 0.3:
						dodge_moves += 1
	var rate: float = float(hits) / float(maxi(1, launched))
	print("  projectile hit rate %.2f (%d/%d), lateral-move ticks %d" % [rate, hits, launched, dodge_moves])
	_check(launched > 20, "projectiles launched")
	_check(rate > 0.3 and rate < 0.95, "hit rate neither always nor never (%.2f)" % rate)
	_check(dodge_moves > 10, "lateral movement under fire observed")


func _test_ai_dash_dodge() -> void:
	var responded := 0
	for seed in range(1, 9):
		var sim = _new_sim(seed, _quiet)
		_settle(sim)
		var attacker = sim.get_active_unit("player")
		var target = sim.get_active_unit("opponent")
		attacker.position = Vector2(240, 420)
		target.position = Vector2(240, 270)
		attacker.current_move_id = "flame_dash"
		attacker.action_time_left = 0.3
		sim.set_unit_state(attacker, "attacking", target.id)
		var before: Vector2 = target.position
		for i in 8:
			sim.tick += 1
			var dodge: Vector2 = sim._unit_ai._dash_dodge_dir(sim, target)
			if dodge != Vector2.ZERO:
				sim._unit_ai._steer(sim, target, dodge, 1.55, INF, 1.0 / float(sim.tick_rate))
				responded += 1
				break
		_check(absf(target.position.y - before.y) < 0.01, "dash dodge stays lateral")
	_check(responded >= 4, "most targets react to a dash warning (%d/8)" % responded)


func _test_ai_flees_telegraph() -> void:
	var sim = _new_sim(3, func(d: Dictionary) -> void:
		_quiet(d)
		(d["moves"]["flamethrower"] as Dictionary)["windup"] = 2.0
		(d["moves"]["thunderbolt"] as Dictionary)["windup"] = 2.0)
	_settle(sim)
	var p = sim.get_active_unit("player")      # pikachu
	var o = sim.get_active_unit("opponent")    # charmander
	p.position = Vector2(240, 380)
	o.position = Vector2(240, 180)
	# The opponent aims a line signature at the player: the area is fixed, the caster stays and the
	# player leaves
	var tele: Dictionary = sim.start_signature(o, o.signature_move_id, p.position)
	var caster_pos: Vector2 = o.position
	var center: Vector2 = tele["center"]
	var evs: Array = _drain(sim)
	_check(sim.telegraph_depth(tele, p.position, p.radius) > 0.0, "setup: player inside telegraph")
	var resolved: Array = []
	for i in 120:
		sim.step()
		var batch := _drain(sim)
		evs.append_array(batch)
		if o.state == "channeling":
			_check(o.position.distance_to(caster_pos) < 0.001, "caster does not move while channeling")
		if not sim.telegraphs.is_empty():
			_check(Vector2(sim.telegraphs[0]["center"]) == center, "area fixed after play")
		resolved = _find(batch, "signature_resolved")
		if not resolved.is_empty():
			break
	if _check(resolved.size() == 1, "signature resolved"):
		_check((resolved[0]["hit_ids"] as Array).is_empty(), "player escaped the telegraph")
	_check(_find(evs, "ai_state_changed", {"unit_id": p.id, "state": "retreating"}).size() >= 1, "player retreats out of zone")
	# Channel, laser and quake patterns keep pulsing after the first resolve, so channeling ends
	# later
	var pattern := String(sim.config.move(o.signature_move_id).get("ultimate_pattern", ""))
	if ["channel", "laser", "quake"].has(pattern):
		_check(o.state == "channeling", "caster keeps channeling during the %s pattern" % pattern)
		for i in 4 * sim.tick_rate:
			if sim.ultimate_effects.is_empty():
				break
			sim.step()
			_drain(sim)
	_check(o.state != "channeling", "caster leaves channeling after the ultimate ends")


# Tracks how each active unit's step direction changes from tick to tick:
# - between movement states at real speed, sharp turns (above SHARP_TURN_DEG) must stay very rare;
# stops for attacking, casting or starting a dodge are excluded;
# - 1 s windows with a long path but almost no net movement (jitter) must stay very rare;
# - only the arena edge limits a unit, and it must not push against that edge for long.
func _test_smooth_movement() -> void:
	var pairs := 0
	var sharp := 0
	var windows := 0
	var jitter := 0
	var wall_push := 0
	var moving_ticks := 0
	for s in [1, 2, 3, 4]:
		var sim = _new_sim(s, Callable(), true)
		sim.set_tactics_enabled("player", true)
		var prev := {}
		var trail := {}
		while not sim.is_over and sim.elapsed < 90.0:
			var forced_pre := {}
			for u in sim.all_on_field_units():
				forced_pre[u.id] = sim.identity.is_displaced(u)
			sim.step()
			_drain(sim)
			for u in sim.all_on_field_units():
				var pv = prev.get(u.id)
				# Knockback and identity dashes are deliberate bursts, not turns
				var forced: bool = bool(forced_pre.get(u.id, false)) or sim.identity.is_displaced(u)
				var moving_now: bool = MOVE_STATES.has(u.state) and u.velocity.length() > MIN_MOVE_SPEED and not forced
				if moving_now:
					moving_ticks += 1
					if sim.arena.is_blocked(u.position, u.radius + 0.5) and u.velocity.length() < u.speed * 0.2:
						wall_push += 1
				if pv != null and moving_now and not bool(pv[2]) and MOVE_STATES.has(String(pv[1])) and (pv[0] as Vector2).length() > MIN_MOVE_SPEED:
					pairs += 1
					if rad_to_deg(absf((pv[0] as Vector2).angle_to(u.velocity))) > SHARP_TURN_DEG:
						sharp += 1
				prev[u.id] = [u.velocity, u.state, forced]
				var tr: Array = trail.get(u.id, [])
				tr.append(u.position)
				if tr.size() > JITTER_WINDOW_TICKS:
					tr.pop_front()
				trail[u.id] = tr
				if tr.size() == JITTER_WINDOW_TICKS and sim.tick % (JITTER_WINDOW_TICKS / 2) == 0:
					var path := 0.0
					for i in range(1, tr.size()):
						path += (tr[i] as Vector2).distance_to(tr[i - 1])
					windows += 1
					if path > 30.0 and (tr[-1] as Vector2).distance_to(tr[0]) < path * 0.15:
						jitter += 1
			for uid in prev.keys():
				if not sim.units[uid].is_on_field():
					prev.erase(uid)
					trail.erase(uid)
	var sharp_share: float = float(sharp) / float(maxi(1, pairs))
	var jitter_share: float = float(jitter) / float(maxi(1, windows))
	print("  movement: %d tick pairs, sharp turns %d (%.3f%%), jitter windows %d/%d (%.2f%%), wall-push ticks %d/%d" % [
		pairs, sharp, 100.0 * sharp_share, jitter, windows, 100.0 * jitter_share, wall_push, moving_ticks])
	_check(pairs > 5000, "enough moving samples (%d)" % pairs)
	_check(sharp_share <= SHARP_TURN_MAX_SHARE, "sharp turns outside decision moments %.3f%% <= %.1f%%" % [100.0 * sharp_share, 100.0 * SHARP_TURN_MAX_SHARE])
	_check(jitter_share <= JITTER_MAX_SHARE, "in-place jitter windows %.2f%% <= %.0f%%" % [100.0 * jitter_share, 100.0 * JITTER_MAX_SHARE])
	_check(wall_push <= moving_ticks / 200, "units rarely push against the boundary (%d)" % wall_push)


func _play(rng_seed: int, both_tactics: bool, draw_seeds: Dictionary = {}) -> Dictionary:
	var sim = BattleSim.new(_cfg(), rng_seed, draw_seeds)
	sim.set_tactics_enabled("player", both_tactics)
	var log: Array = []
	while not sim.is_over and sim.elapsed < MATCH_SECONDS_CAP:
		sim.step()
		for ev in _drain(sim):
			log.append(var_to_str(ev))
		var field: Array = sim.all_on_field_units()
		for i in field.size():
			for j in range(i + 1, field.size()):
				var p = field[i]
				var o = field[j]
				if p.position.distance_to(o.position) < p.radius + o.radius - 2.0:
					_check(false, "seed %d: %s/%s overlap at t=%.2f" % [rng_seed, p.id, o.id, sim.elapsed])
	var final := []
	for uid in sim.units:
		var u = sim.units[uid]
		final.append("%s:%d:%s:%s:%.4f" % [uid, u.hp, u.state, u.position, u.signature_charge])
	return {"sim": sim, "log": log, "final": final, "time": sim.elapsed,
		"hands": [sim.get_hand("player"), sim.get_hand("opponent")]}


func _test_determinism() -> void:
	var a := _play(7, true)
	var b := _play(7, true)
	_check(a["log"].size() > 100, "match produced events")
	var same: bool = a["log"] == b["log"]
	if not same:
		var n: int = mini(a["log"].size(), b["log"].size())
		for i in n:
			if a["log"][i] != b["log"][i]:
				printerr("first divergence at %d:\n  %s\n  %s" % [i, a["log"][i], b["log"][i]])
				break
	_check(same, "same seed -> identical event sequence (incl. draws)")
	_check(a["final"] == b["final"] and a["hands"] == b["hands"] and is_equal_approx(float(a["time"]), float(b["time"])), "same seed -> identical final state")
	var c := _play(8, true)
	_check(c["log"] != a["log"], "different seed -> different sequence")
	# As on the server: a main seed plus a draw seed per side must replay event by event
	var seeds := {"player": 0x5eed_0001_dead_beef, "opponent": -0x0123_4567_89ab_cdef}
	var d1 := _play(7, true, seeds)
	var d2 := _play(7, true, seeds.duplicate())
	_check(d1["log"] == d2["log"] and d1["final"] == d2["final"] and d1["hands"] == d2["hands"], "same seed + same draw_seeds -> identical event sequence and hands")
	# Hands are fixed, so draw seeds no longer change a match
	_check(d1["log"] == a["log"] and d1["hands"] == a["hands"], "explicit draw_seeds leave the match unchanged (no draws since fixed actions)")
	var s1 = BattleSim.new(_cfg(), 9)
	var s2 = BattleSim.new(_cfg(), 9)
	for i in 300:
		s1.advance(1.0 / 60.0)
	var ticks: int = s1.tick
	_check(absi(ticks - 150) <= 1, "advance(1/60) x300 ~ 150 ticks (%d)" % ticks)
	for i in ticks:
		s2.step()
	var l1: Array = []
	var l2: Array = []
	for ev in s1.drain_events():
		l1.append(var_to_str(ev))
	for ev in s2.drain_events():
		l2.append(var_to_str(ev))
	_check(l1 == l2, "advance() and step() give identical events for same tick count")


# With no input and tactics AI on both sides, a match always ends within the time limit.
func _test_match_always_ends() -> void:
	var limit: float = float(_base["sim"]["match_time_limit"])
	for s in range(1, 6):
		var r := _play(100 + s, true)
		var sim = r["sim"]
		_check(sim.is_over, "seed %d ends" % (100 + s))
		_check(float(r["time"]) <= limit + 0.1, "seed %d within time limit (%.1f)" % [100 + s, float(r["time"])])
		_check(["player", "opponent", "draw"].has(sim.winner) and ["knockout", "time_limit"].has(sim.end_reason), "seed %d result fields" % (100 + s))


# A unit swapped in while an enemy stands on its spawn point enters nearby without overlapping.
func _test_swap_in_avoids_occupied_spawn() -> void:
	var sim = _new_sim(7)
	var enemy = sim.units[String(sim.active["opponent"])]
	var spawn: Vector2 = sim.arena.clamp_to_bounds(sim.arena.spawn_point("player"), enemy.radius)
	enemy.position = spawn
	var in_id := ""
	for uid in sim.teams["player"]:
		if String(uid) != String(sim.active["player"]):
			in_id = String(uid)
			break
	sim.swap_in("player", in_id, false)
	var u = sim.units[in_id]
	var d: float = u.position.distance_to(enemy.position)
	_check(d >= u.radius + enemy.radius - 0.01, "swapped-in unit clears occupied spawn (dist %.2f, min %.2f)" % [d, u.radius + enemy.radius])
	_check(u.position.distance_to(spawn) <= u.radius * 2.0 + 0.01, "nudged spawn stays near the spawn point")
	_check(enemy.position == spawn, "enemy on the spawn point is not moved")
	# A free spawn point is used as is
	var sim2 = _new_sim(7)
	var in2 := ""
	for uid in sim2.teams["player"]:
		if String(uid) != String(sim2.active["player"]):
			in2 = String(uid)
			break
	sim2.swap_in("player", in2, false)
	_check(sim2.units[in2].position == sim2.arena.clamp_to_bounds(sim2.arena.spawn_point("player"), sim2.units[in2].radius), "free spawn point unchanged")


# The draw stream is separate from the public stream: changing one side's draw seed leaves
# positions, speeds, damage and everything the other side can see identical on every tick.
func _test_draw_stream_isolation() -> void:
	var seeds_a := {"player": 1001, "opponent": 2002}
	var seeds_b := {"player": 1001, "opponent": 3003}
	var a := _run_public_trace(11, seeds_a)
	var b := _run_public_trace(11, seeds_b)
	_check((a["damage"] as Array).size() > 10, "trace has damage (%d hits)" % (a["damage"] as Array).size())
	_check(int(a["ticks"]) > 600 and int(a["ticks"]) == int(b["ticks"]), "same tick count (%d)" % int(a["ticks"]))
	_check(a["damage"] == b["damage"], "damage sequence identical when only opponent draw seed changes")
	_check(a["motion"] == b["motion"], "unit positions / velocities identical every tick")
	_check(a["player_view"] == b["player_view"], "player-view snapshot identical every tick (incl. player hand and opponent hand_count)")
	_check(a["public_events"] == b["public_events"], "public events identical (opponent card contents stripped)")
	_check(a["player_draws"] == b["player_draws"], "player draws unchanged")
	# With fixed hands a draw seed has no visible effect; derive_seed and draw_rng are checked below
	_check(a["opponent_draws"] == b["opponent_draws"], "opponent draw seed has no observable effect on cards (no draws)")
	_check((a["opponent_draws"] as Array).size() == (b["opponent_draws"] as Array).size(), "opponent draw count unchanged (only contents differ)")
	# The same for the player's draw seed
	var c := _run_public_trace(11, {"player": 4004, "opponent": 2002})
	_check(c["damage"] == a["damage"] and c["motion"] == a["motion"], "player draw seed does not touch public stream")
	_check(c["opponent_view"] == a["opponent_view"], "opponent-view snapshot identical every tick")
	_check(c["player_draws"] == a["player_draws"] and c["opponent_draws"] == a["opponent_draws"], "player draw seed has no observable effect on cards (no draws)")
	# Seeds derived from the main seed use the same public stream as explicit ones
	var d := _run_public_trace(11, {})
	_check(d["damage"] == a["damage"] and d["motion"] == a["motion"], "public stream depends only on master seed")
	var derived = BattleSim.new(_cfg(), 11)
	var explicit = BattleSim.new(_cfg(), 11, seeds_a)
	_check(derived.draw_rng["player"].seed != explicit.draw_rng["player"].seed and derived.draw_rng["opponent"].seed != explicit.draw_rng["opponent"].seed, "derived draw seeds differ from explicit ones")
	# With one explicit seed, the other side derives its own
	var e := _run_public_trace(11, {"opponent": 2002})
	_check(e["player_draws"] == d["player_draws"] and e["opponent_draws"] == a["opponent_draws"], "partial draw_seeds: missing side falls back to master derivation")
	# Derivation is deterministic and separates domains
	var pub: int = BattleSim.derive_seed(11, "public")
	_check(pub == BattleSim.derive_seed(11, "public"), "derive_seed deterministic")
	_check(pub != 11 and pub != BattleSim.derive_seed(11, "draw:player") and BattleSim.derive_seed(11, "draw:player") != BattleSim.derive_seed(11, "draw:opponent"), "derive_seed separates domains")
	_check(BattleSim.derive_seed(11, "public") != BattleSim.derive_seed(12, "public"), "derive_seed depends on seed")
	var sim = BattleSim.new(_cfg(), 11, seeds_a)
	_check(sim.rng.seed == pub, "public rng seeded from SHA-256(master, public)")
	_check(sim.draw_rng["opponent"].seed == BattleSim.derive_seed(2002, "draw:opponent") and sim.draw_rng["opponent"].seed != sim.rng.seed, "draw rng seeded from injected seed, independent of public seed")


# Runs 90 s without tactics and records public values and draws. HP is raised so nobody faints:
# recycling cards after a faint changes the public hand count by design and would hide the result.
func _run_public_trace(rng_seed: int, draw_seeds: Dictionary) -> Dictionary:
	var sim = BattleSim.new(_cfg(func(d: Dictionary) -> void:
		for cid in d["creatures"]:
			(d["creatures"][cid] as Dictionary)["max_hp"] = int(d["creatures"][cid]["max_hp"]) * 20), rng_seed, draw_seeds)
	sim.set_tactics_enabled("player", false)
	sim.set_tactics_enabled("opponent", false)
	var out := {"damage": [], "motion": [], "player_view": [], "opponent_view": [], "public_events": [],
		"player_draws": [], "opponent_draws": [], "ticks": 0}
	var record := func(evs: Array) -> void:
		for ev in evs:
			var e: Dictionary = (ev as Dictionary).duplicate()
			var type := String(e["type"])
			if type == "card_drawn":
				(out[String(e["side"]) + "_draws"] as Array).append(String((e["card"] as Dictionary)["def_id"]))
			if type == "card_drawn" or type == "signature_ready":
				e.erase("card")
			if type == "card_played" or type == "card_rejected" or type == "card_recycled":
				_check(false, "no card should be played or recycled in public trace")
			if type == "damage":
				(out["damage"] as Array).append("%d:%s>%s:%d" % [int(e["tick"]), e["source_id"], e["target_id"], int(e["amount"])])
			(out["public_events"] as Array).append(var_to_str(e))
	record.call(_drain(sim))
	while not sim.is_over and sim.elapsed < 90.0:
		sim.step()
		record.call(_drain(sim))
		var m: Array = []
		for uid in sim.units:
			var u = sim.units[uid]
			m.append("%s:%s:%s:%d" % [uid, u.position, u.velocity, u.hp])
		(out["motion"] as Array).append(",".join(m))
		(out["player_view"] as Array).append(var_to_str(sim.snapshot("player")))
		(out["opponent_view"] as Array).append(var_to_str(sim.snapshot("opponent")))
	out["ticks"] = sim.tick
	return out


# Snapshots carry no RNG state or seed, and loading one leaves the mirror's own RNG alone.
func _test_snapshot_no_rng() -> void:
	var sim = BattleSim.new(_cfg(), 31337, {"player": 77, "opponent": 88})
	for i in 600:
		sim.step()
	_drain(sim)
	for viewer in ["player", "opponent", ""]:
		var snap: Dictionary = sim.snapshot(viewer)
		var bad: Array = []
		_scan_for_rng(snap, "snap", bad, sim.config)
		_check(bad.is_empty(), "snapshot(%s) has no rng/seed fields %s" % [viewer, str(bad)])
		var text := var_to_str(snap)
		for v in [sim.rng.seed, sim.rng.state, sim.draw_rng["player"].seed, sim.draw_rng["player"].state, sim.draw_rng["opponent"].seed, sim.draw_rng["opponent"].state]:
			_check(not text.contains(str(v)), "snapshot(%s) does not leak rng value" % viewer)
	var mirror = BattleSim.new(_cfg(), 1)
	var before := [mirror.rng.state, mirror.draw_rng["player"].state, mirror.draw_rng["opponent"].state]
	mirror.load_snapshot(sim.snapshot("player"))
	_check([mirror.rng.state, mirror.draw_rng["player"].state, mirror.draw_rng["opponent"].state] == before, "load_snapshot leaves mirror rng untouched")
	_check(mirror.rng.state != sim.rng.state, "mirror does not inherit server rng state")


# Allowed field name: a count of cards, not RNG state.
const RNG_SCAN_ALLOWED := ["random_hand_count"]


func _scan_for_rng(v: Variant, path: String, bad: Array, cfg = null) -> void:
	match typeof(v):
		TYPE_OBJECT:
			bad.append(path)
		TYPE_DICTIONARY:
			for k in v:
				var key := str(k).to_lower()
				if RNG_SCAN_ALLOWED.has(key):
					continue
				# Move and status ids used as keys, such as canon_bullet_seed or seeded, are not RNG
				# fields
				var is_config_id: bool = cfg != null and (not cfg.move(str(k)).is_empty() or not cfg.status_def(str(k)).is_empty())
				if not is_config_id and (key.contains("rng") or key.contains("seed") or key.contains("random")):
					bad.append("%s.%s" % [path, k])
				_scan_for_rng(v[k], "%s.%s" % [path, k], bad, cfg)
		TYPE_ARRAY:
			for i in (v as Array).size():
				_scan_for_rng(v[i], "%s[%d]" % [path, i], bad, cfg)
