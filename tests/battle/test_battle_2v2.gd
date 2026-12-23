extends "res://tests/support/battle_suite.gd"
# suite: slow
# 2v2 matches: seats and teams, no friendly fire, targeting, one partner per team, plays limited to own
# units, elimination, timeout, private snapshots and mirrors, tactics profiles, determinism and every
# family in play. `-- --balance-seeds=50` raises the number of balance matches.

const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")

const SIDES_2V2 := ["a1", "a2", "b1", "b2"]
const SNAPSHOT_UNIT_FIELDS := ["id", "side", "team", "slot", "creature_id", "hp", "max_hp", "position", "facing", "velocity", "state",
	"target_id", "current_move_id", "action_time_left", "shield_time_left", "signature_charge", "signature_cooldown", "role",
	"evolution_stage", "max_evolution_stage", "is_partner", "partner_time_left", "partner_skill_used", "partner_cooldown",
	"statuses", "signature_ready_time"]
const PROFILES := ["default", "aggressive", "defensive", "evolver"]
const BALANCE_SEEDS := 20
const PERF_SNAPSHOT_EVERY := 15

var _balance_seeds: int = BALANCE_SEEDS


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if String(arg).begins_with("--balance-seeds="):
			_balance_seeds = maxi(1, int(String(arg).get_slice("=", 1)))
	_base = BattleConfig.load_default().data
	_check(not _base.is_empty(), "config loads")
	_run("config_2v2_sections", _test_config)
	_run("seats_and_teams", _test_seats)
	_run("spawns_and_partner_offsets", _test_spawns)
	_run("explicit_1v1_match_equals_legacy", _test_1v1_compat)
	_run("no_friendly_fire_projectile", _test_ff_projectile)
	_run("no_friendly_fire_melee_signature_status", _test_ff_other)
	_run("ai_targets_enemy_team_only", _test_ai_enemy_only)
	_run("taunt_priority_across_seats", _test_taunt)
	_run("partner_cap_per_team", _test_partner_cap)
	_run("cards_only_own_pokemon", _test_own_only)
	_run("team_elimination", _test_elimination)
	_run("simultaneous_team_wipe_draw", _test_double_wipe)
	_run("timeout_by_team_hp", _test_timeout)
	_run("multi_seat_faint_order", _test_faint_order)
	_run("barrel_reward_to_last_hit_seat", _test_barrel_reward)
	_run("card_targets", _test_card_targets)
	_run("snapshot_privacy_and_mirror", _test_snapshot)
	_run("tactics_profiles", _test_profiles)
	_run("determinism_2v2", _test_determinism)
	_run("mirror_tactics_off_and_stale_seats", _test_mirror_seats)
	_run("ally_status_range_for_teammates", _test_ally_status_range)
	_run("match_roster_fallback", _test_roster_fallback)
	_run("all_families_as_2v2_rosters", _test_all_families)
	_run("balance_and_perf_2v2", _test_balance)
	_finish("test_battle_2v2")


func _match(rosters: Dictionary = {}) -> Dictionary:
	var m: Dictionary = BattleSim.default_match(_cfg(), "2v2")
	for seat in m["seats"]:
		var side := String(seat["side"])
		if rosters.has(side):
			seat["roster"] = rosters[side]
	return m


func _new_2v2(rng_seed: int = 1, mutate: Callable = Callable(), draw_seeds: Dictionary = {}, rosters: Dictionary = {}):
	return BattleSim.new(_cfg(mutate), rng_seed, draw_seeds, _match(rosters))


func _validate_event(sim, ev: Dictionary) -> void:
	super(sim, ev)
	var type := String(ev.get("type", ""))
	if type == "battle_ended" and not ev.has("winner_team"):
		_check(false, "battle_ended missing field winner_team")
	if sim.mode == "2v2" and ev.has("side"):
		if String(ev.get("team", "")) != sim.team_of(String(ev["side"])):
			_check(false, "%s team field %s != team_of(%s)" % [type, ev.get("team"), ev["side"]])
	elif sim.mode == "1v1" and ev.has("team"):
		_check(false, "1v1 event %s carries team (must stay v3-compatible)" % type)


func _clear_hand(sim, side: String) -> void:
	(sim.rules.sides[side]["hand"] as Array).clear()


func _freeze(u) -> void:
	u.base_speed = 0.0
	u.speed = 0.0


func _first_move(sim, u, kind: String) -> String:
	for m in u.move_ids:
		if String(sim.config.move(m).get("kind", "")) == kind:
			return m
	return ""


# Faints a seat's whole team, going through each forced swap.
func _wipe_seat(sim, side: String) -> void:
	for i in 10:
		var a = sim.get_active_unit(side)
		if a == null:
			break
		sim._on_fainted(a)
	for uid in sim.teams[side]:
		sim.units[uid].hp = 0


func _hand_ids(sim, side: String) -> Array:
	var out: Array = []
	for c in sim.get_hand(side):
		out.append(String((c as Dictionary)["card_id"]))
	return out


# --- Config and seats

func _test_config() -> void:
	var arena: Dictionary = _base["arena"]
	_check(arena.has("spawns_2v2"), "arena.spawns_2v2 exists")
	for side in SIDES_2V2:
		_check((arena["spawns_2v2"] as Dictionary).has(side), "spawns_2v2.%s" % side)
	var rr: Dictionary = _base.get("room_rosters", {})
	_check(rr.has("1v1") and rr.has("2v2"), "room_rosters has 1v1 and 2v2")
	for side in SIDES_2V2:
		var roster: Array = (rr["2v2"] as Dictionary).get(side, [])
		_check(roster.size() == 3, "room_rosters.2v2.%s has 3" % side)
		for cid in roster:
			_check((_base["creatures"] as Dictionary).has(String(cid)), "room roster creature %s exists" % cid)
	var tp: Dictionary = _base.get("tactics_profiles", {})
	for pid in PROFILES:
		_check(tp.has(pid), "tactics_profiles.%s" % pid)
	# Profiles may only use known keys besides description, so a typo cannot be ignored silently
	for pid in tp:
		for k in tp[pid]:
			if String(k) != "description" and not TacticsAI.DEFAULT_PARAMS.has(String(k)):
				_check(false, "tactics_profiles.%s unknown key %s" % [pid, k])


func _test_seats() -> void:
	var sim = _new_2v2(3)
	_drain(sim)
	_check(sim.mode == "2v2", "mode 2v2")
	_check(sim.sides == ["a1", "a2", "b1", "b2"], "sides order %s" % str(sim.sides))
	_check(sim.team_of("a1") == "A" and sim.team_of("a2") == "A" and sim.team_of("b1") == "B" and sim.team_of("b2") == "B", "team_of")
	_check(sim.teammates("a1") == ["a2"] and sim.teammates("b2") == ["b1"], "teammates")
	_check(sim.enemy_sides("a2") == ["b1", "b2"] and sim.enemy_sides("b1") == ["a1", "a2"], "enemy_sides")
	_check(sim.team_sides("A") == ["a1", "a2"] and sim.team_sides("B") == ["b1", "b2"], "team_sides")
	_check(sim.partner_of_team("A") == "" and sim.partner_of_team("B") == "", "no partners at start")
	_check(sim.winner_team == "" and not sim.is_over, "not over")
	for side in SIDES_2V2:
		var roster: Array = sim.teams[side]
		_check(roster.size() == 3 and String(roster[0]) == "%s_0" % side, "%s roster ids" % side)
		_check(String(sim.active[side]) == "%s_0" % side, "%s first active" % side)
		# Four fixed actions per seat with swap first; a first-stage unit has no signature card
		var ids: Array = sim.get_hand(side).map(func(c: Dictionary) -> String: return String(c["card_id"]))
		_check(ids == ["%s_swap" % side, "%s_shield" % side, "%s_partner" % side, "%s_evolve" % side], "%s start hand %s" % [side, str(ids)])
		for uid in roster:
			_check(sim.units[uid].team == sim.team_of(side), "unit %s team" % uid)
		for c in sim.get_hand(side):
			_check(String(c["card_id"]).begins_with(side + "_"), "%s card id prefix" % side)
	# Default construction is 1v1
	var legacy = BattleSim.new(_cfg(), 3)
	_check(legacy.mode == "1v1" and legacy.sides == ["player", "opponent"], "legacy sides")
	_check(legacy.team_of("player") == "A" and legacy.team_of("opponent") == "B", "legacy teams")
	_check(legacy.teammates("player").is_empty() and legacy.enemy_sides("player") == ["opponent"], "legacy teammates / enemies")
	_check(legacy.other_side("player") == "opponent" and sim.other_side("a2") == "b2" and sim.other_side("b1") == "a1", "other_side")
	# In 2v2 every tactics AI starts off; set_tactics turns it on with a profile, the old alias
	# keeps the profile
	for side in SIDES_2V2:
		_check(not sim.is_tactics_enabled(side), "%s tactics off by default" % side)
	sim.set_tactics("b2", true, "aggressive")
	_check(sim.is_tactics_enabled("b2") and sim.tactics_profile("b2") == "aggressive", "set_tactics enables with profile")
	sim.set_tactics_enabled("b2", false)
	_check(not sim.is_tactics_enabled("b2") and sim.tactics_profile("b2") == "aggressive", "set_tactics_enabled alias keeps profile")
	# A match with only a mode fills missing seats from room_rosters
	var short = BattleSim.new(_cfg(), 3, {}, {"mode": "2v2"})
	for side in SIDES_2V2:
		var expect: Array = _base["room_rosters"]["2v2"][side]
		var got: Array = []
		for uid in short.teams[side]:
			got.append(short.units[uid].creature_id)
		_check(got == expect, "default roster %s" % side)
	# Custom team
	var custom = _new_2v2(3, Callable(), {}, {"a1": ["onix", "voltorb", "farfetchd"]})
	_check(custom.units["a1_0"].creature_id == "onix" and custom.units["a1_2"].creature_id == "farfetchd", "custom seat roster")


func _test_spawns() -> void:
	var sim = _new_2v2(4, _quiet)
	_drain(sim)
	var sp: Dictionary = _base["arena"]["spawns_2v2"]
	var off_a: Array = _base["arena"]["partner_spawn_offset"]
	var off := Vector2(float(off_a[0]), float(off_a[1]))
	for side in SIDES_2V2:
		var u = sim.get_active_unit(side)
		var want := Vector2(float(sp[side][0]), float(sp[side][1]))
		_check(u.position.distance_to(want) < 0.01, "%s spawns at spawns_2v2" % side)
		var fwd := Vector2.UP if sim.team_of(side) == "A" else Vector2.DOWN
		_check(u.facing.distance_to(fwd) < 0.01, "%s faces its team direction" % side)
		var p_off: Vector2 = off if sim.team_of(side) == "A" else -off
		_check(sim.arena.partner_spawn_point(side).distance_to(want + p_off) < 0.01, "%s partner offset by team direction" % side)
	_settle(sim)
	_set_balls(sim, "b1", 5)
	var cid := _give(sim, "b1", "partner")
	_check(sim.play_card("b1", cid, {"unit_id": "b1_2"}), "b1 summons partner")
	var p = sim.get_partner_unit("b1")
	var want_p: Vector2 = sim.arena.clamp_to_bounds(Vector2(float(sp["b1"][0]), float(sp["b1"][1])) - off, p.radius)
	_check(p.position.distance_to(want_p) < 0.01 and p.facing.distance_to(Vector2.DOWN) < 0.01, "B partner spawns at offset rotated 180°, facing down")
	# The 1v1 partner offset is mirrored for the opponent
	var legacy = BattleSim.new(_cfg(), 4)
	_check(legacy.arena.partner_spawn_point("opponent").distance_to(legacy.arena.spawn_point("opponent") - off) < 0.01, "1v1 opponent partner offset unchanged")
	_check(legacy.arena.partner_spawn_point("player").distance_to(legacy.arena.spawn_point("player") + off) < 0.01, "1v1 player partner offset unchanged")


func _run_log(sim, seconds: float) -> Array:
	var log: Array = []
	for ev in sim.drain_events():
		log.append(var_to_str(ev))
	var n := int(round(seconds * float(sim.tick_rate)))
	for i in n:
		if sim.is_over:
			break
		sim.step()
		for ev in sim.drain_events():
			log.append(var_to_str(ev))
	return log


func _test_1v1_compat() -> void:
	var cfg = _cfg()
	var teams: Dictionary = _base["teams"]
	var m := {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": teams["player"]},
		{"side": "opponent", "team": "B", "roster": teams["opponent"]}]}
	var ds := {"player": 11, "opponent": 22}
	var a = BattleSim.new(cfg, 5, ds)
	var b = BattleSim.new(cfg, 5, ds.duplicate(), m)
	a.set_tactics_enabled("player", true)
	b.set_tactics_enabled("player", true)
	# Run past match_time_limit so the rules end the match, not the test
	var limit: float = float((_base.get("sim", {}) as Dictionary).get("match_time_limit", 480.0)) + 20.0
	var la := _run_log(a, limit)
	var lb := _run_log(b, limit)
	_check(la.size() > 300 and la == lb, "explicit 1v1 match == legacy construction (%d events)" % la.size())
	_check(var_to_str(a.snapshot("player")) == var_to_str(b.snapshot("player")), "same final snapshot")
	_check(a.is_over and a.winner in ["player", "opponent", "draw"], "1v1 winner is a side id (%s)" % a.winner)
	_check(a.winner_team == ("draw" if a.winner == "draw" else a.team_of(a.winner)), "1v1 winner_team matches winner")
	var ended := _find(_drain_log(la), "battle_ended")
	_check(ended.size() == 1 and String(ended[0]["winner_team"]) == a.winner_team, "battle_ended carries winner_team in 1v1")
	# 1v1 events carry no team field
	var with_team := 0
	for e in _drain_log(la):
		if (e as Dictionary).has("team"):
			with_team += 1
	_check(with_team == 0, "1v1 events have no team field")


func _drain_log(log: Array) -> Array:
	var out: Array = []
	for s in log:
		out.append(str_to_var(String(s)))
	return out


# --- No friendly fire

func _test_ff_projectile() -> void:
	var sim = _new_2v2(6, _quiet)
	_settle(sim)
	_drain(sim)
	var shooter = sim.get_active_unit("a1")  # Pikachu, ranged
	var mate = sim.get_active_unit("a2")
	var foe = sim.get_active_unit("b1")
	var proj_id := _first_move(sim, shooter, "projectile")
	if not _check(proj_id != "", "a1 has a projectile move"):
		return
	var rng_px: float = float(sim.config.move(proj_id).get("range", 0.0))
	shooter.position = Vector2(240, 420)
	mate.position = Vector2(240, 420 - rng_px * 0.35)
	foe.position = Vector2(240, 420 - rng_px * 0.8)
	var other = sim.get_active_unit("b2")
	other.position = Vector2(60, 60)
	var mate_hp: int = mate.hp
	shooter.current_move_id = proj_id
	shooter.target_id = foe.id
	sim.resolve_attack(shooter)
	shooter.current_move_id = ""
	_check(sim.projectiles.size() == 1, "projectile launched")
	var evs: Array = _drain(sim)
	for i in 120:
		if sim.projectiles.is_empty():
			break
		sim._update_projectiles()
		evs.append_array(_drain(sim))
	var ended := _find(evs, "projectile_ended")
	_check(ended.size() == 1 and String(ended[0]["reason"]) == "unit" and String(ended[0]["unit_id"]) == foe.id, "projectile passes teammate and hits enemy (%s)" % str(ended))
	_check(mate.hp == mate_hp and _find(evs, "damage", {"target_id": mate.id}).is_empty(), "teammate not damaged by projectile")
	_check(_find(evs, "damage", {"target_id": foe.id}).size() == 1, "enemy damaged")
	# Allies do not block projectiles either: b1 shoots at a1 straight through b2
	var s2 = _new_2v2(6, _quiet)
	_settle(s2)
	_drain(s2)
	var b_shooter = s2.get_active_unit("b2")    # pikachu
	var b_mate = s2.get_active_unit("b1")
	var a_target = s2.get_active_unit("a2")
	var pid2 := _first_move(s2, b_shooter, "projectile")
	var r2: float = float(s2.config.move(pid2).get("range", 0.0))
	b_shooter.position = Vector2(240, 150)
	b_mate.position = Vector2(240, 150 + r2 * 0.35)
	a_target.position = Vector2(240, 150 + r2 * 0.8)
	s2.get_active_unit("a1").position = Vector2(420, 520)
	b_shooter.current_move_id = pid2
	b_shooter.target_id = a_target.id
	s2.resolve_attack(b_shooter)
	b_shooter.current_move_id = ""
	var ev2: Array = _drain(s2)
	for i in 120:
		if s2.projectiles.is_empty():
			break
		s2._update_projectiles()
		ev2.append_array(_drain(s2))
	_check(_find(ev2, "damage", {"target_id": b_mate.id}).is_empty() and _find(ev2, "damage", {"target_id": a_target.id}).size() == 1, "team B projectile passes b1, hits a2")


func _test_ff_other() -> void:
	var sim = _new_2v2(7, func(d: Dictionary) -> void:
		_quiet(d)
		d["moves"]["test_mark"] = {"kind": "status", "target": "enemy", "status": "mark", "duration": 3.0, "range": 600, "windup": 0.1, "cooldown": 1.0, "vfx": "", "sfx": ""}
		d["moves"]["test_buff"] = {"kind": "status", "target": "ally", "status": "atk_up", "duration": 3.0, "range": 600, "windup": 0.1, "cooldown": 1.0, "vfx": "", "sfx": ""}
		d["moves"]["test_heal"] = {"kind": "heal", "target": "ally", "heal_pct": 0.2, "range": 600, "windup": 0.1, "cooldown": 1.0, "vfx": "", "sfx": ""})
	_settle(sim)
	_drain(sim)
	var a1 = sim.get_active_unit("a1")
	var a2 = sim.get_active_unit("a2")
	var b1 = sim.get_active_unit("b1")
	var b2 = sim.get_active_unit("b2")
	# Direct hits: apply_hit on an ally does nothing
	var hp0: int = a2.hp
	_check(sim.apply_hit(a1, a2, a1.move_ids[0]) == 0 and a2.hp == hp0, "apply_hit on teammate does nothing")
	_check(_drain(sim).is_empty(), "no events for teammate hit")
	var melee := _first_move(sim, sim.get_active_unit("a2"), "melee")   # charmander
	if _check(melee != "", "a2 has melee"):
		a2.position = Vector2(240, 300)
		a1.position = Vector2(240, 300 + a1.radius + a2.radius + 2.0)
		a2.current_move_id = melee
		a2.target_id = a1.id
		sim.resolve_attack(a2)
		a2.current_move_id = ""
		_check(_find(_drain(sim), "damage").is_empty() and a1.hp == a1.max_hp, "melee aimed at teammate deals no damage")
	# Enemy statuses cannot land on allies; ally statuses and heals can
	a1.current_move_id = "test_mark"
	a1.target_id = a2.id
	sim.resolve_attack(a1)
	_check(_find(_drain(sim), "status_applied").is_empty() and not a2.has_status("mark"), "enemy status not applied to teammate")
	a1.current_move_id = "test_mark"
	a1.target_id = b1.id
	sim.resolve_attack(a1)
	_check(b1.has_status("mark"), "enemy status applied to enemy")
	a1.current_move_id = "test_buff"
	a1.target_id = b2.id
	sim.resolve_attack(a1)
	_check(not b2.has_status("atk_up"), "ally buff not applied to enemy")
	a1.current_move_id = "test_buff"
	a1.target_id = a2.id
	sim.resolve_attack(a1)
	_check(a2.has_status("atk_up"), "ally buff applies to teammate's unit")
	a2.hp = a2.max_hp / 2
	a1.current_move_id = "test_heal"
	a1.target_id = a2.id
	sim.resolve_attack(a1)
	_check(_find(_drain(sim), "heal", {"unit_id": a2.id, "source_id": a1.id}).size() == 1, "heal can target teammate's unit")
	b1.hp = b1.max_hp / 2
	var bhp: int = b1.hp
	a1.current_move_id = "test_heal"
	a1.target_id = b1.id
	sim.resolve_attack(a1)
	a1.current_move_id = ""
	_check(b1.hp == bhp, "heal never targets enemies")
	# A signature area over both an ally and enemies hits only enemies
	var s2 = _new_2v2(8, _quiet)
	_settle(s2)
	_drain(s2)
	_immortal(s2)
	var caster = s2.get_active_unit("a1")
	var mate = s2.get_active_unit("a2")
	var foe = s2.get_active_unit("b1")
	var foe2 = s2.get_active_unit("b2")
	var mv: Dictionary = s2.config.move(caster.signature_move_id)
	caster.position = Vector2(240, 450)
	var center := Vector2(240, 300)
	mate.position = center + Vector2(-10, 0)
	foe.position = center + Vector2(10, 0)
	foe2.position = Vector2(60, 60)
	for u in [caster, mate, foe, foe2]:
		_freeze(u)
	s2.start_signature(caster, caster.signature_move_id, center)
	var evs: Array = _drain(s2)
	for i in int(ceil(float(mv.get("windup", 1.0)) * float(s2.tick_rate))) + 3:
		s2._update_telegraphs()
		evs.append_array(_drain(s2))
	var res := _find(evs, "signature_resolved")
	if _check(res.size() == 1, "signature resolved"):
		var hits: Array = res[0]["hit_ids"]
		_check(hits.has(foe.id) and not hits.has(mate.id), "signature hits enemy, not teammate (%s)" % str(hits))
	_check(_find(evs, "damage", {"target_id": mate.id}).is_empty(), "no signature damage to teammate")
	# best_signature_aim counts only enemies
	var aim: Dictionary = s2.best_signature_aim(caster, caster.signature_move_id)
	_check(not aim.is_empty() and int(aim["hits"]) >= 1, "signature aim finds enemy")


# With tactics AI on all four seats, damage and targets always cross teams and a team never has two
# partners.
func _test_ai_enemy_only() -> void:
	var friendly := 0
	var attacks := 0
	var cap_violations := 0
	var partners_seen := 0
	for s in [11, 12, 13]:
		var sim = _new_2v2(s)
		for side in SIDES_2V2:
			sim.set_tactics(side, true, PROFILES[(s + SIDES_2V2.find(side)) % PROFILES.size()])
		while not sim.is_over and sim.elapsed < 200.0:
			sim.step()
			for ev in _drain(sim):
				match String(ev["type"]):
					"damage":
						var src = sim.units.get(String(ev["source_id"]))
						var tgt = sim.units.get(String(ev["target_id"]))
						if src != null and tgt != null and src.team == tgt.team:
							friendly += 1
					"attack_started":
						attacks += 1
						var a = sim.units.get(String(ev["unit_id"]))
						var t = sim.units.get(String(ev["target_id"]))
						if a != null and t != null and a.team == t.team:
							friendly += 1
					"partner_summoned":
						partners_seen += 1
			for team in ["A", "B"]:
				var n := 0
				for side in sim.team_sides(team):
					if String(sim.partner[side]) != "":
						n += 1
				if n > 1:
					cap_violations += 1
		_check(sim.is_over, "seed %d match ends (%.1fs)" % [s, sim.elapsed])
	_check(attacks > 50, "AI attacked (%d)" % attacks)
	_check(friendly == 0, "no friendly attacks / damage (%d)" % friendly)
	_check(cap_violations == 0, "never two partners on one team")
	_check(partners_seen > 0, "partners used in 2v2 (%d)" % partners_seen)


func _test_taunt() -> void:
	var sim = _new_2v2(9, _quiet)
	_settle(sim)
	_drain(sim)
	_immortal(sim)
	var me = sim.get_active_unit("a1")
	var near = sim.get_active_unit("b1")
	var far = sim.get_active_unit("b2")
	me.position = Vector2(150, 420)
	near.position = Vector2(150, 300)
	far.position = Vector2(400, 120)
	sim.get_active_unit("a2").position = Vector2(420, 500)
	for u in [near, far]:
		_freeze(u)
	_step_seconds(sim, 1.5)
	_check(me.target_id == near.id, "a1 targets the nearest enemy first (%s)" % me.target_id)
	sim.apply_status(far, "taunt", 6.0, far.id)
	var switched := false
	for i in 30:
		sim.step()
		_drain(sim)
		if me.target_id == far.id:
			switched = true
			break
	_check(switched, "a1 switches to the taunting enemy on the other seat")


# --- Cards

func _test_partner_cap() -> void:
	var sim = _new_2v2(10, _quiet)
	_settle(sim)
	_drain(sim)
	_immortal(sim)
	for side in SIDES_2V2:
		_set_balls(sim, side, 5)
	var c1 := _give(sim, "a1", "partner")
	var c2 := _give(sim, "a2", "partner")
	var c3 := _give(sim, "b1", "partner")
	_check(sim.play_card("a1", c1, {"unit_id": "a1_1"}), "a1 summons a partner")
	_drain(sim)
	_check(sim.partner_of_team("A") == "a1_1" and sim.partner_of_team("B") == "", "partner_of_team")
	_check(sim.get_partner_targets("a2").is_empty(), "a2 has no partner targets while teammate's partner is out")
	var chk: Dictionary = sim.can_play_card("a2", c2, {"unit_id": "a2_1"})
	_check(not bool(chk["ok"]) and String(chk["reason"]) == "partner_active", "teammate partner -> partner_active (%s)" % chk["reason"])
	_check(not sim.play_card("a2", c2, {"unit_id": "a2_1"}), "a2 partner rejected")
	var rej := _find(_drain(sim), "card_rejected", {"side": "a2", "reason": "partner_active"})
	_check(rej.size() == 1, "card_rejected partner_active for a2")
	_check(_hand_ids(sim, "a2").has(c2) and int(sim.get_side_state("a2")["pokeballs"]) == 5, "rejected card kept, no balls spent")
	for t in sim.card_targets("a2", c2):
		_check(not bool(t["ok"]) and String(t["reason"]) == "partner_active", "card_targets a2 partner -> partner_active")
	_check(sim.play_card("b1", c3, {"unit_id": "b1_1"}), "other team can still summon")
	_drain(sim)
	# A teammate's partner also applies partner_weight_when_active to a2's partner card
	var w_mult: float = float(_base["cards"]["draw_rules"]["partner_weight_when_active"])
	_check(is_equal_approx(sim.rules.draw_weight(sim, "a2", "partner"), float(_base["cards"]["partner"]["weight"]) * w_mult), "team partner scales a2 partner draw weight")
	# Once the partner leaves, the teammate may summon
	var dur: float = float(_base["cards"]["partner"]["duration"])
	_step_seconds(sim, dur + 0.5)
	_check(sim.partner_of_team("A") == "", "a1 partner returned after duration")
	_check(sim.play_card("a2", c2, {"unit_id": "a2_1"}), "a2 can summon after teammate's partner left")
	_check(sim.partner_of_team("A") == "a2_1", "team A partner is now a2_1")


func _test_own_only() -> void:
	var sim = _new_2v2(14, _quiet)
	_settle(sim)
	_drain(sim)
	_immortal(sim)
	_set_balls(sim, "a1", 5)
	var sw := _give(sim, "a1", "swap")
	var ev := _give(sim, "a1", "evolve")
	var sh := _give(sim, "a1", "shield")
	var pa := _give(sim, "a1", "partner")
	for pair in [[sw, {"unit_id": "a2_1"}], [sw, {"unit_id": "b1_1"}], [ev, {"unit_id": "a2_0"}],
			[sh, {"unit_id": "b1_0"}], [pa, {"unit_id": "a2_2"}], [pa, {"unit_id": "b2_1"}]]:
		var r: Dictionary = sim.can_play_card("a1", String(pair[0]), pair[1])
		_check(not bool(r["ok"]) and String(r["reason"]) == "invalid_target", "a1 cannot target %s (%s)" % [str(pair[1]), r["reason"]])
	# A card held by another seat
	var foreign := _give(sim, "a2", "shield")
	var r2: Dictionary = sim.can_play_card("a1", foreign, {})
	_check(String(r2["reason"]) == "card_not_in_hand", "teammate's card is not in a1's hand")
	_check(sim.can_play_card("z9", sw, {})["reason"] == "card_not_in_hand", "unknown side rejected")
	# Own targets are fine
	_check(bool(sim.can_play_card("a1", sw, {"unit_id": "a1_1"})["ok"]) and bool(sim.can_play_card("a1", sh, {})["ok"]), "own targets ok")
	_check(bool(sim.can_play_card("a1", sh, {"unit_id": "a2_0"})["ok"]), "shield may target teammate active")
	_check(sim.play_card("a1", sh, {"unit_id": "a2_0"}), "shield teammate active")
	_check(sim.units["a2_0"].shield_time_left > 0.0, "teammate receives shield")
	_check(int(sim.get_side_state("a1")["pokeballs"]) == 5 - int(_base["cards"]["shield"]["cost"]), "caster pays teammate shield cost")
	_set_balls(sim, "a1", 5)
	_check(not bool(sim.can_play_card("a1", sh, {"unit_id": "a2_1"})["ok"]), "shield rejects teammate reserve")
	_check(sim.play_card("a1", ev, {}), "evolve own active")
	_check(sim.units["a1_0"].evolution_stage == 2 and sim.units["a2_0"].evolution_stage == 1, "only own active evolved")
	# Resources are separate: a1 pays with its own balls
	_check(int(sim.get_side_state("a1")["pokeballs"]) == 5 - int(_base["cards"]["evolve"]["cost"]) and int(sim.get_side_state("a2")["pokeballs"]) == int(_base["resources"]["pokeballs"]["start"]), "per-seat pokeballs")


func _test_elimination() -> void:
	# Let resources grow, to show that an eliminated seat is frozen
	var sim = _new_2v2(15, func(d: Dictionary) -> void:
		(d["barrels"] as Dictionary)["interval"] = 0.0)
	_settle(sim)
	_drain(sim)
	var evs: Array = []
	_wipe_seat(sim, "a1")
	sim.step()
	evs.append_array(_drain(sim))
	_check(not sim.is_over, "battle continues after one seat of team A is wiped")
	_check(String(sim.active["a1"]) == "" and not sim.side_has_alive("a1") and sim.team_has_alive("A"), "a1 out, team A alive")
	_check(_find(evs, "battle_ended").is_empty(), "no battle_ended yet")
	var hand_before: Array = sim.get_hand("a1")
	var st_before: Dictionary = sim.get_side_state("a1")
	var a2_before: Dictionary = sim.get_side_state("a2")
	for c in hand_before:
		var r: Dictionary = sim.can_play_card("a1", String(c["card_id"]), {})
		_check(not bool(r["ok"]) and String(r["reason"]) == "owner_not_active", "eliminated seat cannot play %s (%s)" % [c["def_id"], r["reason"]])
	# Shield is a fixed action: _give returns the existing card instead of adding one
	var extra := _give(sim, "a1", "shield")
	_check(String(sim.can_play_card("a1", extra, {})["reason"]) == "owner_not_active", "eliminated seat shield -> owner_not_active")
	_check(var_to_str(sim.get_hand("a1")) == var_to_str(hand_before), "giving a persistent action adds no card")
	_drain(sim)
	evs.clear()
	_immortal_team(sim, "A")
	_immortal_team(sim, "B")
	_step_seconds(sim, 20.0, evs)
	_check(not sim.is_over, "teammate keeps fighting")
	var st_after: Dictionary = sim.get_side_state("a1")
	_check(var_to_str(sim.get_hand("a1")) == var_to_str(hand_before) and var_to_str(st_after) == var_to_str(st_before), "eliminated seat resources and hand frozen")
	_check(var_to_str(sim.get_side_state("a2")) != var_to_str(a2_before), "teammate resources keep moving")
	_check(_find(evs, "card_drawn", {"side": "a1"}).is_empty() and _find(evs, "pokeballs_changed", {"side": "a1"}).is_empty(), "no a1 draws / balls after elimination")
	# The enemy AI no longer targets a1, which has no unit left
	for u in sim.enemy_on_field_units("b1"):
		_check(u.side == "a2", "only a2 units remain as targets for team B")
	# The teammate falls too, so B wins
	for uid in sim.teams["a2"]:
		sim.units[uid].max_hp = 100
		sim.units[uid].hp = mini(sim.units[uid].hp, 100)
	_wipe_seat(sim, "a2")
	sim.step()
	var end_evs := _drain(sim)
	_check(sim.is_over and sim.winner == "B" and sim.winner_team == "B" and sim.end_reason == "knockout", "team A wiped -> B wins (%s/%s)" % [sim.winner, sim.winner_team])
	var ended := _find(end_evs, "battle_ended")
	_check(ended.size() == 1 and String(ended[0]["winner"]) == "B" and String(ended[0]["winner_team"]) == "B" and String(ended[0]["reason"]) == "knockout", "battle_ended winner/winner_team B")
	_check(String(sim.can_play_card("b1", "b1_c1", {})["reason"]) == "battle_over", "cards rejected after battle over")


func _immortal_team(sim, team: String) -> void:
	for side in sim.team_sides(team):
		for uid in sim.teams[side]:
			var u = sim.units[uid]
			if u.is_alive():
				u.max_hp = 100000
				u.hp = 100000


func _test_double_wipe() -> void:
	var sim = _new_2v2(16, _quiet)
	_settle(sim)
	_drain(sim)
	for side in SIDES_2V2:
		for uid in sim.teams[side]:
			sim.units[uid].hp = 0
	sim._process_faints()
	sim.step()
	var evs := _drain(sim)
	_check(sim.is_over and sim.winner == "draw" and sim.winner_team == "draw", "both teams wiped same tick -> draw")
	_check(_find(evs, "battle_ended", {"winner": "draw", "winner_team": "draw"}).size() == 1, "battle_ended draw")
	# Only one team loses its last unit on this tick: the other wins
	var s2 = _new_2v2(16, _quiet)
	_settle(s2)
	_drain(s2)
	_wipe_seat(s2, "b2")
	s2.step()
	_check(not s2.is_over, "b2 wiped, b1 continues")
	_wipe_seat(s2, "b1")
	s2.step()
	_drain(s2)
	_check(s2.is_over and s2.winner_team == "A" and s2.winner == "A", "team B wiped -> A wins")


func _test_timeout() -> void:
	var sim = _new_2v2(17, func(d: Dictionary) -> void:
		_quiet(d)
		(d["sim"] as Dictionary)["match_time_limit"] = 3.0)
	_immortal(sim)
	# Team A has one unit at half HP and team B is full: B wins
	sim.units["a1_0"].hp = 50000
	var evs: Array = []
	_step_seconds(sim, 3.5, evs)
	_check(sim.is_over and sim.end_reason == "time_limit", "time limit reached")
	_check(sim.winner_team == "B" and sim.winner == "B", "timeout by team HP ratio sum -> B (%s)" % sim.winner_team)
	_check(sim.team_hp_score("A") < sim.team_hp_score("B"), "team score A < B")
	var s2 = _new_2v2(17, func(d: Dictionary) -> void:
		_quiet(d)
		(d["sim"] as Dictionary)["match_time_limit"] = 3.0)
	_immortal(s2)
	# A's summed HP shares are 4.0 with one a2 unit left; B's are 3.9 with six alive: A wins
	s2.units["a2_1"].hp = 0
	s2.units["a2_2"].hp = 0
	for uid in ["b1_0", "b1_1", "b1_2"]:
		s2.units[uid].hp = 30000
	_step_seconds(s2, 3.5)
	_check(s2.is_over and s2.winner_team == "A", "timeout sums all seats of the team (A %.3f vs B %.3f)" % [s2.team_hp_score("A"), s2.team_hp_score("B")])


func _test_faint_order() -> void:
	var sim = _new_2v2(18, _quiet)
	_settle(sim)
	_drain(sim)
	_immortal(sim)
	for side in ["a1", "b1"]:
		_set_balls(sim, side, 5)
	_check(sim.play_card("a1", _give(sim, "a1", "partner"), {"unit_id": "a1_1"}), "a1 partner")
	_check(sim.play_card("b1", _give(sim, "b1", "partner"), {"unit_id": "b1_1"}), "b1 partner")
	_settle(sim)
	_drain(sim)
	# The active units of a1, a2 and b2 and the partner of b1 faint on the same tick
	for uid in ["a1_0", "a2_0", "b1_1", "b2_0"]:
		sim.units[uid].hp = 0
	sim._process_faints()
	var evs := _drain(sim)
	var order: Array = []
	for ev in evs:
		match String(ev["type"]):
			"unit_fainted":
				order.append("F:" + String(ev["unit_id"]))
			"partner_returned":
				order.append("R:" + String(ev["unit_id"]) + ":" + String(ev["reason"]))
			"unit_swapped":
				order.append("S:" + String(ev["side"]) + ":" + String(ev["in_id"]))
	var want := ["F:a1_0", "F:a2_0", "F:b1_1", "F:b2_0", "R:b1_1:fainted", "S:a1:a1_2", "S:a2:a2_1", "S:b2:b2_1"]
	_check(order == want, "deterministic multi-seat order %s" % str(order))
	_check(String(sim.partner["a1"]) == "a1_1" and sim.partner_of_team("B") == "", "a1 partner stays, b1 partner gone")
	# With only a partner left it is promoted; another seat's forced swap follows on the same tick
	var s2 = _new_2v2(19, _quiet)
	_settle(s2)
	_drain(s2)
	_immortal(s2)
	_set_balls(s2, "a2", 5)
	_check(s2.play_card("a2", _give(s2, "a2", "partner"), {"unit_id": "a2_2"}), "a2 partner")
	_settle(s2)
	_drain(s2)
	s2.units["a2_1"].hp = 0
	s2.units["a2_0"].hp = 0
	s2.units["b1_0"].hp = 0
	s2._process_faints()
	var ev2 := _drain(s2)
	var i_f := _index(ev2, "unit_fainted", {"unit_id": "b1_0"})
	var i_r := _index(ev2, "partner_returned", {"unit_id": "a2_2", "reason": "promoted"})
	var i_sa := _index(ev2, "unit_swapped", {"side": "a2", "in_id": "a2_2"})
	var i_sb := _index(ev2, "unit_swapped", {"side": "b1"})
	_check(i_f >= 0 and i_r > i_f and i_sa > i_r and i_sb > i_sa, "faint -> promoted -> swaps in sides order (%d %d %d %d)" % [i_f, i_r, i_sa, i_sb])


func _test_barrel_reward() -> void:
	var sim = _new_2v2(20, _quiet)
	_settle(sim)
	_drain(sim)
	var me = sim.get_active_unit("a2")  # Charmander, melee
	var melee := _first_move(sim, me, "melee")
	var b := {"id": "barrel_77", "position": Vector2(240, 300), "hp": 1, "max_hp": 1, "state": "landed", "time_left": 0.0}
	sim.barrels.append(b)
	me.position = Vector2(240, 300 + me.radius + sim.barrel_radius() + 4.0)
	var before := {}
	for side in SIDES_2V2:
		before[side] = var_to_str(sim.get_side_state(side))
	me.current_move_id = melee
	me.target_id = "barrel_77"
	sim.resolve_attack(me)
	me.current_move_id = ""
	var evs := _drain(sim)
	var br := _find(evs, "barrel_broken")
	_check(br.size() == 1 and String(br[0]["side"]) == "a2" and String(br[0]["team"]) == "A", "barrel_broken credited to a2")
	_check(var_to_str(sim.get_side_state("a2")) != String(before["a2"]), "a2 got the reward progress")
	for side in ["a1", "b1", "b2"]:
		_check(var_to_str(sim.get_side_state(side)) == String(before[side]), "%s unchanged by a2's barrel" % side)


func _test_card_targets() -> void:
	var sim = _new_2v2(21, _quiet)
	_settle(sim)
	_drain(sim)
	_immortal(sim)
	_set_balls(sim, "a1", 5)
	var sw := _give(sim, "a1", "swap")
	var t: Array = sim.card_targets("a1", sw)
	_check(t.size() == 2, "swap lists both reserves (%d)" % t.size())
	if t.size() == 2:
		_check(String(t[0]["unit_id"]) == "a1_1" and String(t[1]["unit_id"]) == "a1_2", "roster order")
		for e in t:
			_check(bool(e["ok"]) and String(e["reason"]) == "", "reserve %s ok" % e["unit_id"])
			var u = sim.units[String(e["unit_id"])]
			_check(String(e["creature_id"]) == u.creature_id and int(e["stage"]) == 1 and String(e["name_key"]) == "pokemon.%s.stage1" % u.creature_id, "entry fields %s" % e["unit_id"])
	# Agrees with can_play_card
	for e in t:
		var r: Dictionary = sim.can_play_card("a1", sw, {"unit_id": String(e["unit_id"])})
		_check(bool(r["ok"]) == bool(e["ok"]) and String(r["reason"]) == String(e["reason"]), "card_targets matches can_play_card")
	_set_balls(sim, "a1", 0)
	for e in sim.card_targets("a1", sw):
		_check(not bool(e["ok"]) and String(e["reason"]) == "insufficient_pokeballs", "no balls -> insufficient_pokeballs (%s)" % e["reason"])
	_set_balls(sim, "a1", 5)
	sim.units["a1_1"].hp = 0
	var t2: Array = sim.card_targets("a1", sw)
	_check(t2.size() == 2 and String(t2[0]["reason"]) == "fainted" and not bool(t2[0]["ok"]) and bool(t2[1]["ok"]), "fainted reserve listed with reason fainted")
	sim.units["a1_1"].hp = sim.units["a1_1"].max_hp
	# With a partner out, swap lists it as invalid_target and still allows the other bench unit
	var pa := _give(sim, "a1", "partner")
	var tp: Array = sim.card_targets("a1", pa)
	_check(tp.size() == 2 and bool(tp[0]["ok"]) and bool(tp[1]["ok"]), "partner card lists both reserves ok")
	_check(sim.play_card("a1", pa, {"unit_id": "a1_2"}), "summon a1_2")
	_settle_partner(sim, "a1")
	var t3: Array = sim.card_targets("a1", sw)
	var by := {}
	for e in t3:
		by[String(e["unit_id"])] = e
	_check(bool(by["a1_1"]["ok"]) and String(by["a1_2"]["reason"]) == "invalid_target", "partner on field -> swap invalid_target (%s)" % by["a1_2"]["reason"])
	# An unheld card id gives card_not_in_hand, as can_play_card does; preview = true assumes it is
	# held
	var pa_held: Array = sim.card_targets("a1", "partner")
	_check(pa_held.size() == 2, "def id query lists targets")
	for e in pa_held:
		_check(not bool(e["ok"]) and String(e["reason"]) == "card_not_in_hand", "def query without preview -> card_not_in_hand (%s)" % e["reason"])
		var r: Dictionary = sim.can_play_card("a1", "partner", {"unit_id": String(e["unit_id"])})
		_check(String(r["reason"]) == String(e["reason"]) and bool(r["ok"]) == bool(e["ok"]), "def query matches can_play_card")
	var pa2: Array = sim.card_targets("a1", "partner", true)
	_check(pa2.size() == 2, "def id preview query works")
	for e in pa2:
		_check(String(e["reason"]) == "partner_active", "preview partner -> partner_active (%s)" % e["reason"])
	# Recall cooldown
	_step_seconds(sim, float(_base["cards"]["partner"]["duration"]) + 0.2)
	var cd := {}
	for e in sim.card_targets("a1", "partner", true):
		cd[String(e["unit_id"])] = String(e["reason"])
	_check(String(cd.get("a1_2", "")) == "partner_cooldown" and String(cd.get("a1_1", "x")) == "", "recall cooldown reason (%s)" % str(cd))
	# Evolve: the active unit and its next stage
	var evo := _give(sim, "a1", "evolve")
	var te: Array = sim.card_targets("a1", evo)
	var a = sim.get_active_unit("a1")
	if _check(te.size() == 1, "evolve lists active"):
		_check(String(te[0]["unit_id"]) == a.id and int(te[0]["next_stage"]) == 2 and int(te[0]["max_stage"]) == a.max_evolution_stage, "evolve next_stage")
		_check(String(te[0]["next_name_key"]) == "pokemon.%s.stage2" % a.creature_id, "evolve next_name_key")
	while not a.is_final_stage():
		sim.evolve_unit(a)
	var te2: Array = sim.card_targets("a1", evo)
	_check(te2.size() == 1 and String(te2[0]["reason"]) == "max_stage" and int(te2[0]["next_stage"]) == a.max_evolution_stage, "final stage -> max_stage")
	# Shield: the own active unit first, then the teammate's
	var ts: Array = sim.card_targets("a1", "shield", true)
	var mate = sim.get_active_unit("a2")
	_check(ts.size() == 2 and String(ts[0]["unit_id"]) == a.id and bool(ts[0]["ok"]) and String(ts[1]["unit_id"]) == mate.id and bool(ts[1]["ok"]), "shield lists own active, then teammate's active")
	# Signature: owner and move
	a.signature_charge = 1.0
	sim.step()
	_drain(sim)
	var sig: Dictionary = sim.rules.find_signature_card("a1", a.id)
	if _check(not sig.is_empty(), "signature ready"):
		var tg: Array = sim.card_targets("a1", String(sig["card_id"]))
		_check(tg.size() == 1 and String(tg[0]["unit_id"]) == a.id and String(tg[0]["move_id"]) == a.signature_move_id, "signature target owner + move")
		_check(bool(tg[0]["ok"]) == bool(sim.can_play_card("a1", String(sig["card_id"]), {"point": a.position})["ok"]), "signature ok parity")
	_check(sim.card_targets("a1", "signature").is_empty(), "signature def id alone has no targets")
	_check(sim.card_targets("a1", "b1_c1").is_empty() and sim.card_targets("zz", sw).is_empty(), "foreign / unknown -> []")
	# It also works in 1v1
	var legacy = BattleSim.new(_cfg(_quiet), 21)
	_settle(legacy)
	_drain(legacy)
	_check(legacy.card_targets("player", "swap", true).size() == 2, "1v1 card_targets swap")
	for e in legacy.card_targets("player", "swap", true):
		_check(bool(e["ok"]) or String(e["reason"]) == "insufficient_pokeballs", "1v1 preview swap reason (%s)" % e["reason"])
	# After the match an unheld id gives battle_over, as can_play_card does
	for side in ["b1", "b2"]:
		_wipe_seat(sim, side)
	sim.step()
	_drain(sim)
	if _check(sim.is_over, "team B wiped for the over case"):
		for e in sim.card_targets("a1", "swap"):
			_check(String(e["reason"]) == String(sim.can_play_card("a1", "swap", {"unit_id": String(e["unit_id"])})["reason"]) and String(e["reason"]) == "battle_over", "over -> battle_over (%s)" % e["reason"])


func _settle_partner(sim, side: String) -> void:
	for i in 120:
		var p = sim.get_partner_unit(side)
		if p == null or p.state != "entering":
			return
		sim.step()
		_drain(sim)


# --- Snapshots

func _approx(a: Variant, b: Variant) -> bool:
	if a is Dictionary and b is Dictionary:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for key in a:
			if not (b as Dictionary).has(key) or not _approx(a[key], b[key]):
				return false
		return true
	if typeof(a) == TYPE_VECTOR2 or typeof(b) == TYPE_VECTOR2:
		return Vector2(a).distance_to(Vector2(b)) < 0.01
	if typeof(a) == TYPE_FLOAT or typeof(b) == TYPE_FLOAT:
		return absf(float(a) - float(b)) < 0.0001
	return a == b


func _snapshot_check(sim, label: String) -> void:
	var viewers: Array = sim.sides.duplicate()
	viewers.append("")
	for viewer in viewers:
		var lab := "%s/%s" % [label, viewer if viewer != "" else "spectator"]
		var snap: Dictionary = sim.snapshot(viewer)
		_check(String(snap["viewer_side"]) == viewer and String(snap["mode"]) == sim.mode, "%s viewer_side / mode" % lab)
		_check(JSON.stringify(snap["side_order"]) == JSON.stringify(sim.sides) and (snap["side_teams"] as Dictionary).size() == sim.sides.size(), "%s side_order / side_teams" % lab)
		for uid in snap["units"]:
			for f in SNAPSHOT_UNIT_FIELDS:
				if not (snap["units"][uid] as Dictionary).has(f):
					_check(false, "%s unit field %s" % [lab, f])
		var text: String = Serde.to_json(snap)
		for other in sim.sides:
			if other != viewer and text.contains("\"%s_c" % other):
				_check(false, "%s leaks %s hand" % [lab, other])
		_check((snap["hand"] as Array).size() == (sim.get_hand(viewer).size() if viewer != "" else 0), "%s only own hand" % lab)
		var back: Variant = Serde.from_json(text)
		if not _check(back is Dictionary, "%s serde roundtrip" % lab):
			continue
		# The mirror starts as a default 1v1 and rebuilds its seats from the 2v2 snapshot
		var mirror = BattleSim.new(_cfg(), 4242)
		mirror.load_snapshot(back as Dictionary)
		_check(mirror.drain_events().is_empty(), "%s mirror has no stale events" % lab)
		_compare_mirror(sim, mirror, viewer, lab)


func _compare_mirror(orig, mirror, viewer: String, label: String) -> void:
	_check(mirror.mode == orig.mode and mirror.sides == orig.sides, "%s mirror seats" % label)
	for side in orig.sides:
		_check(mirror.team_of(side) == orig.team_of(side), "%s team_of(%s)" % [label, side])
	_check(mirror.tick == orig.tick and mirror.is_over == orig.is_over and mirror.winner == orig.winner and mirror.winner_team == orig.winner_team, "%s result" % label)
	_check(var_to_str(mirror.teams) == var_to_str(orig.teams) and var_to_str(mirror.active) == var_to_str(orig.active) and var_to_str(mirror.partner) == var_to_str(orig.partner), "%s teams/active/partner" % label)
	_check(mirror.units.size() == orig.units.size(), "%s unit count" % label)
	for uid in orig.units:
		var a = orig.units[uid]
		var b = mirror.units.get(uid)
		if not _check(b != null, "%s unit %s present" % [label, uid]):
			continue
		for f in SNAPSHOT_UNIT_FIELDS:
			if not _approx(a.get(f), b.get(f)):
				_check(false, "%s unit %s.%s %s != %s" % [label, uid, f, str(b.get(f)), str(a.get(f))])
		_check(var_to_str(b.move_ids) == var_to_str(a.move_ids) and b.attack == a.attack, "%s unit %s stage stats" % [label, uid])
	for side in orig.sides:
		var sa: Dictionary = orig.get_side_state(side)
		var sb: Dictionary = mirror.get_side_state(side)
		for k in sa:
			if not _approx(sa[k], sb.get(k)):
				_check(false, "%s side %s.%s %s != %s" % [label, side, k, str(sb.get(k)), str(sa[k])])
		if side != viewer:
			_check(mirror.get_hand(side).is_empty(), "%s %s hand hidden in mirror" % [label, side])
	_check(mirror.partner_of_team("A") == orig.partner_of_team("A") and mirror.partner_of_team("B") == orig.partner_of_team("B"), "%s partner_of_team" % label)
	if viewer == "":
		return
	_check(var_to_str(mirror.get_hand(viewer)) == var_to_str(orig.get_hand(viewer)), "%s viewer hand" % label)
	var targets: Array = [{}, {"point": Vector2(240, 288)}, {"point": Vector2(-1, 5)}]
	for uid in orig.units:
		targets.append({"unit_id": uid})
	for side in orig.sides:
		var e = orig.get_active_unit(side)
		if e != null:
			targets.append({"point": e.position})
	var ids: Array = ["%s_c999" % viewer, "swap", "partner"]
	for side in orig.sides:
		ids.append("%s_c1" % side)
	for c in orig.get_hand(viewer):
		ids.append(String(c["card_id"]))
	var bad := 0
	for cid in ids:
		for t in targets:
			if var_to_str(orig.can_play_card(viewer, cid, t)) != var_to_str(mirror.can_play_card(viewer, cid, t)):
				bad += 1
		if var_to_str(orig.card_targets(viewer, cid)) != var_to_str(mirror.card_targets(viewer, cid)):
			_check(false, "%s card_targets(%s) parity" % [label, cid])
	_check(bad == 0, "%s can_play_card parity (%d mismatches)" % [label, bad])


func _test_snapshot() -> void:
	var sim = _new_2v2(22, func(d: Dictionary) -> void:
		(d["resources"]["pokeballs"] as Dictionary)["start"] = 5)
	for side in SIDES_2V2:
		sim.set_tactics(side, true, PROFILES[SIDES_2V2.find(side)])
	_step_seconds(sim, 6.0)
	_snapshot_check(sim, "t6")
	var got_partner := false
	var got_tele := false
	var got_out := false
	while not sim.is_over and sim.elapsed < 200.0 and not (got_partner and got_tele and got_out):
		sim.step()
		_drain(sim)
		if not got_partner and (sim.partner_of_team("A") != "" or sim.partner_of_team("B") != ""):
			got_partner = true
			_snapshot_check(sim, "partner")
		if not got_tele and not sim.telegraphs.is_empty():
			got_tele = true
			_snapshot_check(sim, "telegraph")
		if not got_out:
			for side in SIDES_2V2:
				if not sim.side_has_alive(side) and not sim.is_over:
					got_out = true
			if got_out:
				_snapshot_check(sim, "seat_out")
	_check(got_partner and got_tele, "captured partner and telegraph states")
	while not sim.is_over:
		sim.step()
		_drain(sim)
	_snapshot_check(sim, "over")
	# The reverse: a 2v2 mirror loads a 1v1 snapshot
	var legacy = BattleSim.new(_cfg(), 23)
	legacy.set_tactics_enabled("player", true)
	_step_seconds(legacy, 5.0)
	var m2 = _new_2v2(1)
	m2.load_snapshot(Serde.from_json(Serde.to_json(legacy.snapshot("player"))) as Dictionary)
	_check(m2.mode == "1v1" and m2.sides == ["player", "opponent"] and m2.units.size() == legacy.units.size(), "2v2 mirror reloads a 1v1 snapshot")
	_check(var_to_str(m2.get_hand("player")) == var_to_str(legacy.get_hand("player")) and m2.get_hand("opponent").is_empty(), "1v1 mirror hands")
	_check(not m2.rules.sides.has("a1"), "stale 2v2 seats dropped from card state")


# --- Tactics profiles

func _profile_sim(rng_seed: int, profile: String, hp_ratio: float = 1.0, opp_lead: String = ""):
	var sim = BattleSim.new(_cfg(func(d: Dictionary) -> void:
		_quiet(d)
		if opp_lead != "":
			(d["teams"]["opponent"] as Array)[0] = opp_lead), rng_seed)
	sim.set_tactics_enabled("opponent", false)
	_settle(sim)
	_drain(sim)
	_immortal(sim)
	var me = sim.get_active_unit("opponent")
	var foe = sim.get_active_unit("player")
	me.position = Vector2(240, 220)
	foe.position = Vector2(240, 330)
	me.hp = int(float(me.max_hp) * hp_ratio)
	_clear_hand(sim, "opponent")
	sim.set_tactics("opponent", false, profile)
	return sim


func _test_profiles() -> void:
	var cfg = _cfg()
	var dflt: Dictionary = TacticsAI.resolve_params(cfg, "default")
	_check(is_equal_approx(float(dflt["decision_interval"]), float(_base["tactics"]["decision_interval"])), "default decision_interval from tactics")
	_check(is_equal_approx(float(dflt["swap_hp_threshold"]), float(_base["tactics"]["swap_hp_threshold"])) and is_equal_approx(float(dflt["shield_hp_threshold"]), float(_base["tactics"]["shield_hp_threshold"])), "default thresholds from tactics")
	_check(is_equal_approx(float(dflt["evolve_min_hp"]), TacticsAI.EVOLVE_MIN_HP) and int(dflt["manual_multi_hits"]) == TacticsAI.MANUAL_MULTI_HITS and int(dflt["pokeball_reserve"]) == 0, "default = legacy constants")
	_check(dflt["priority"] == ["evolve", "partner", "signature"], "default priority")
	var seen := {}
	for pid in PROFILES:
		var p: Dictionary = TacticsAI.resolve_params(cfg, pid)
		_check((p["priority"] as Array).size() == 3, "%s priority complete" % pid)
		seen[var_to_str(p)] = true
	_check(seen.size() == PROFILES.size(), "four distinct profiles")
	# Defensive keeps one ball for a shield, so with 2 balls it skips the 2-cost partner that
	# default plays
	for pid in ["default", "defensive"]:
		var sim = _profile_sim(30, pid)
		_set_balls(sim, "opponent", 2)
		var c := _give(sim, "opponent", "partner")
		var played: bool = sim._tactics["opponent"].decide(sim)
		_check(played == (pid == "default"), "%s plays partner with 2 balls: %s" % [pid, played])
		if pid == "defensive":
			_set_balls(sim, "opponent", 3)
			# The partner card stays in hand, so judge by the summon itself
			_check(sim._tactics["opponent"].decide(sim) and String(sim.partner["opponent"]) != "" and _hand_ids(sim, "opponent").has(c), "defensive plays partner when a ball stays in reserve")
	# Evolver evolves even at 20% HP, default does not
	for pid in ["default", "evolver"]:
		var sim = _profile_sim(31, pid, 0.2)
		_set_balls(sim, "opponent", 5)
		var me = sim.get_active_unit("opponent")
		# Leave only the evolve card in hand; swapping at low HP would otherwise come first
		var evo := _give(sim, "opponent", "evolve")
		sim.rules.sides["opponent"]["hand"] = [sim.rules.find_card("opponent", evo)]
		_drain(sim)
		sim._tactics["opponent"].decide(sim)
		var evolved: bool = not _find(_drain(sim), "card_played", {"side": "opponent", "kind": "evolve"}).is_empty()
		_check(evolved == (pid == "evolver") and (me.evolution_stage > 1) == evolved, "%s evolves at 20%% HP: %s" % [pid, evolved])
	# Aggressive prefers the signature, default the partner (it leaves single-target signatures to
	# the automatic release). Single-stage Snorlax has a signature from the start and is neutral to
	# Pikachu, so no type swap interferes
	for pid in ["default", "aggressive"]:
		var sim = _profile_sim(32, pid, 1.0, "snorlax")
		_set_balls(sim, "opponent", 5)
		var me = sim.get_active_unit("opponent")
		_check(me.is_final_stage(), "setup: final-stage lead (%s)" % me.creature_id)
		sim.rules.ensure_fixed_cards(sim, "opponent")
		sim.rules.ensure_signature_cards(sim, "opponent")
		me.signature_charge = 1.0
		sim.rules._check_signature_ready(sim, me)
		_drain(sim)
		sim._tactics["opponent"].decide(sim)
		var evs := _drain(sim)
		var played := _find(evs, "card_played", {"side": "opponent"})
		var kind := String(played[0]["kind"]) if not played.is_empty() else ""
		_check(kind == ("signature" if pid == "aggressive" else "partner"), "%s first card: %s" % [pid, kind])
	# In 2v2 every seat has its own profile
	var s2 = _new_2v2(33)
	s2.set_tactics("a1", true, "evolver")
	s2.set_tactics("b1", true, "defensive")
	_check(s2._tactics["a1"].profile_id == "evolver" and s2._tactics["b1"].profile_id == "defensive" and s2._tactics["a2"].profile_id == "default", "per-seat profiles")


# --- Determinism

func _play_2v2(rng_seed: int, draw_seeds: Dictionary, tactics: bool, seconds: float = 200.0) -> Dictionary:
	var sim = _new_2v2(rng_seed, Callable(), draw_seeds)
	if tactics:
		for side in SIDES_2V2:
			sim.set_tactics(side, true, PROFILES[SIDES_2V2.find(side)])
	var log: Array = []
	var pub: Array = []
	for ev in sim.drain_events():
		log.append(var_to_str(ev))
	var n := int(round(seconds * float(sim.tick_rate)))
	for i in n:
		if sim.is_over:
			break
		sim.step()
		for ev in sim.drain_events():
			var s := var_to_str(ev)
			log.append(s)
			if not ["card_drawn", "card_recycled"].has(String(ev["type"])):
				# The server filters a private signature card_id per seat; compare only the public
				# fields
				var public_ev: Dictionary = (ev as Dictionary).duplicate(true)
				if String(ev["type"]) == "signature_ready":
					public_ev.erase("card")
				pub.append(var_to_str(public_ev))
	return {"sim": sim, "log": log, "pub": pub}


func _test_determinism() -> void:
	var seeds := {"a1": 0x1111_2222_3333, "a2": -77, "b1": 0x4444, "b2": 987654321}
	var a := _play_2v2(7, seeds, true)
	var b := _play_2v2(7, seeds.duplicate(), true)
	_check((a["log"] as Array).size() > 500, "2v2 match produced events (%d)" % (a["log"] as Array).size())
	var same: bool = a["log"] == b["log"]
	if not same:
		var la: Array = a["log"]
		var lb: Array = b["log"]
		for i in mini(la.size(), lb.size()):
			if la[i] != lb[i]:
				printerr("first divergence at %d:\n  %s\n  %s" % [i, la[i], lb[i]])
				break
	_check(same, "same seed + draw_seeds + inputs -> identical 2v2 event sequence")
	for side in SIDES_2V2 + [""]:
		_check(var_to_str(a["sim"].snapshot(side)) == var_to_str(b["sim"].snapshot(side)), "identical final snapshot (%s)" % side)
	var c := _play_2v2(7, {"a1": 5, "a2": -77, "b1": 0x4444, "b2": 987654321}, true)
	# Nothing is drawn, so another draw seed does not change the match
	_check(c["log"] == a["log"], "different a1 draw seed leaves the match unchanged (no draws since fixed actions)")
	var d := _play_2v2(8, seeds, true)
	_check(d["log"] != a["log"], "different master seed -> different sequence")
	# Without tactics AI, changing a2's draw seed leaves every public event and all four hands the
	# same
	var e := _play_2v2(9, seeds, false, 60.0)
	var f := _play_2v2(9, {"a1": 0x1111_2222_3333, "a2": 31337, "b1": 0x4444, "b2": 987654321}, false, 60.0)
	_check(e["pub"] == f["pub"], "public stream unaffected by a2 draw seed")
	for side in ["a1", "a2", "b1", "b2"]:
		_check(var_to_str(e["sim"].get_hand(side)) == var_to_str(f["sim"].get_hand(side)), "%s hand unchanged" % side)
	# Draw streams are derived per seat
	var s1 = _new_2v2(1)
	var seeds_seen := {}
	for side in SIDES_2V2:
		seeds_seen[(s1.draw_rng[side] as RandomNumberGenerator).seed] = true
	_check(seeds_seen.size() == 4, "four distinct draw streams")


# --- All families

func _test_all_families() -> void:
	var roster_text := FileAccess.get_file_as_string("res://data/roster_001_100.json")
	var roster_data: Dictionary = JSON.parse_string(roster_text)
	var forms: Array = roster_data["forms"]
	_check(forms.size() == 100, "100 forms")
	var families: Array = []
	for f in forms:
		var fd: Dictionary = f
		if int(fd["stage"]) == 1:
			families.append(String(fd["family_id"]))
	_check(families.size() == 44, "44 families (%d)" % families.size())
	var reached := {}
	var group := 0
	var start := 0
	var matches := 0
	while start < families.size():
		var picks: Array = []
		for i in 12:
			picks.append(families[(start + i) % families.size()])
		start += 12
		var rosters := {}
		for i in 4:
			rosters[SIDES_2V2[i]] = picks.slice(i * 3, i * 3 + 3)
		var sim = _new_2v2(100 + group, func(d: Dictionary) -> void:
			(d["sim"] as Dictionary)["match_time_limit"] = 45.0, {}, rosters)
		group += 1
		for side in SIDES_2V2:
			sim.set_tactics(side, true, PROFILES[(group + SIDES_2V2.find(side)) % PROFILES.size()])
		for uid in sim.units:
			reached["%s:%d" % [sim.units[uid].creature_id, sim.units[uid].evolution_stage]] = true
		_drain(sim)
		var dmg := 0
		_step_seconds_count(sim, 15.0, reached)
		# Evolve everybody fully, bench included, to cover all forms, then play a short match
		for uid in sim.units:
			var u = sim.units[uid]
			reached["%s:%d" % [u.creature_id, u.evolution_stage]] = true
			while u.is_alive() and not u.is_final_stage():
				sim.evolve_unit(u)
				reached["%s:%d" % [u.creature_id, u.evolution_stage]] = true
			if not u.is_alive():
				# Check the stages of a fainted unit on a detached one
				var probe = sim.units[uid]
				for st in range(probe.evolution_stage, probe.max_evolution_stage + 1):
					probe.apply_stage(sim.config.creature(probe.creature_id), st)
					_check(probe.max_hp >= 1 and probe.move_ids.size() >= 1, "%s stage %d stats" % [probe.creature_id, st])
					reached["%s:%d" % [probe.creature_id, st]] = true
		_drain(sim)
		var was_over: bool = sim.is_over
		var guard := 0
		while not sim.is_over and guard < 3000:
			sim.step()
			for ev in _drain(sim):
				if String(ev["type"]) == "damage":
					dmg += 1
			guard += 1
		_check(sim.is_over, "group %d short match ends (%.1fs, %s)" % [group, sim.elapsed, sim.winner_team])
		_check(was_over or dmg > 0, "group %d fights after evolving" % group)
		matches += 1
	var missing: Array = []
	for f in forms:
		var fd: Dictionary = f
		var key := "%s:%d" % [String(fd["family_id"]), int(fd["stage"])]
		if not reached.has(key):
			missing.append(String(fd["id"]))
	_check(missing.is_empty(), "all 100 forms reached in 2v2 matches (missing %s)" % str(missing))
	print("  families: %d matches, %d family-stage forms reached" % [matches, reached.size()])


func _step_seconds_count(sim, seconds: float, reached: Dictionary) -> void:
	var n := int(round(seconds * float(sim.tick_rate)))
	for i in n:
		if sim.is_over:
			return
		sim.step()
		for ev in _drain(sim):
			if String(ev["type"]) == "evolved":
				var u = sim.units[String(ev["unit_id"])]
				reached["%s:%d" % [u.creature_id, int(ev["stage"])]] = true


# --- Balance and performance


func _test_balance() -> void:
	var wins := {"A": 0, "B": 0, "draw": 0}
	var durations: Array = []
	var knockouts := 0
	var tot := {"partner_played": 0, "partner_drawn": 0, "evolutions": 0, "faints": 0, "sig_auto": 0, "sig_manual": 0, "barrels": 0, "cards": 0, "seat_out": 0}
	var by_seat := {}
	for side in SIDES_2V2:
		by_seat[side] = {"cards": 0, "partner": 0, "evolve": 0}
	var step_usec := 0
	var steps := 0
	var step_max := 0
	var snap_usec := 0
	var snap_n := 0
	var snap_bytes := 0
	var friendly := 0
	print("BALANCE2 seed |  time  winner reason    | partner A/B | evolve | faints | sig auto/manual | cards a1/a2/b1/b2")
	for s in range(1, _balance_seeds + 1):
		var draw := {}
		for side in SIDES_2V2:
			draw[side] = BattleSim.derive_seed(s, "test-draw:" + side)
		var sim = _new_2v2(s, Callable(), draw)
		for side in SIDES_2V2:
			sim.set_tactics(side, true, "default")
		var st := {"partner_A": 0, "partner_B": 0, "evolve": 0, "faints": 0, "sig_auto": 0, "sig_manual": 0}
		var seat_out := {}
		var cards := {}
		for side in SIDES_2V2:
			cards[side] = 0
		var limit: float = float(_base["sim"]["match_time_limit"]) + 5.0
		while not sim.is_over and sim.elapsed < limit:
			var t0 := Time.get_ticks_usec()
			sim.step()
			var dt_us := Time.get_ticks_usec() - t0
			step_usec += dt_us
			step_max = maxi(step_max, dt_us)
			steps += 1
			if sim.tick % PERF_SNAPSHOT_EVERY == 0:
				# As in a server broadcast: one trimmed snapshot per seat
				for viewer in SIDES_2V2:
					var t1 := Time.get_ticks_usec()
					var text: String = Serde.to_json(sim.snapshot(viewer))
					snap_usec += Time.get_ticks_usec() - t1
					snap_bytes += text.length()
					snap_n += 1
			for ev in _drain(sim):
				match String(ev["type"]):
					"card_played":
						var side := String(ev["side"])
						cards[side] = int(cards[side]) + 1
						(by_seat[side] as Dictionary)["cards"] = int(by_seat[side]["cards"]) + 1
						match String(ev["kind"]):
							"partner":
								st["partner_" + sim.team_of(side)] = int(st["partner_" + sim.team_of(side)]) + 1
								(by_seat[side] as Dictionary)["partner"] = int(by_seat[side]["partner"]) + 1
							"evolve":
								(by_seat[side] as Dictionary)["evolve"] = int(by_seat[side]["evolve"]) + 1
							"signature":
								if bool(ev["auto"]):
									st["sig_auto"] = int(st["sig_auto"]) + 1
								else:
									st["sig_manual"] = int(st["sig_manual"]) + 1
					"card_drawn":
						if String((ev["card"] as Dictionary)["kind"]) == "partner":
							tot["partner_drawn"] = int(tot["partner_drawn"]) + 1
					"evolved":
						st["evolve"] = int(st["evolve"]) + 1
					"unit_fainted":
						st["faints"] = int(st["faints"]) + 1
					"barrel_broken":
						tot["barrels"] = int(tot["barrels"]) + 1
					"damage":
						var src = sim.units.get(String(ev["source_id"]))
						var tgt = sim.units.get(String(ev["target_id"]))
						if src != null and tgt != null and src.team == tgt.team:
							friendly += 1
			for side in SIDES_2V2:
				if not sim.side_has_alive(side) and not sim.is_over:
					seat_out[side] = true
		_check(sim.is_over, "seed %d ends" % s)
		wins[sim.winner_team] = int(wins.get(sim.winner_team, 0)) + 1
		durations.append(sim.elapsed)
		if sim.end_reason == "knockout":
			knockouts += 1
		tot["partner_played"] = int(tot["partner_played"]) + int(st["partner_A"]) + int(st["partner_B"])
		tot["evolutions"] = int(tot["evolutions"]) + int(st["evolve"])
		tot["faints"] = int(tot["faints"]) + int(st["faints"])
		tot["sig_auto"] = int(tot["sig_auto"]) + int(st["sig_auto"])
		tot["sig_manual"] = int(tot["sig_manual"]) + int(st["sig_manual"])
		tot["seat_out"] = int(tot["seat_out"]) + seat_out.size()
		print("BALANCE2 %4d | %6.1f %-6s %-9s | %3d / %-3d   | %6d | %6d | %4d / %-4d     | %d/%d/%d/%d" % [s, sim.elapsed, sim.winner_team, sim.end_reason,
			int(st["partner_A"]), int(st["partner_B"]), int(st["evolve"]), int(st["faints"]), int(st["sig_auto"]), int(st["sig_manual"]),
			int(cards["a1"]), int(cards["a2"]), int(cards["b1"]), int(cards["b2"])])
	var n := float(_balance_seeds)
	durations.sort()
	print("BALANCE2 summary (%d seeds, all seats tactics=default): wins A/B/draw = %d/%d/%d, knockouts %d" % [_balance_seeds, int(wins["A"]), int(wins["B"]), int(wins["draw"]), knockouts])
	print("BALANCE2 duration min/median/max = %.1f/%.1f/%.1f s" % [float(durations[0]), _median(durations), float(durations[durations.size() - 1])])
	print("BALANCE2 partners played per match = %.2f (drawn %.2f, usage %d%%), evolutions per match = %.2f, faints per match = %.2f" % [
		float(tot["partner_played"]) / n, float(tot["partner_drawn"]) / n, int(100.0 * float(tot["partner_played"]) / maxf(1.0, float(tot["partner_drawn"]))),
		float(tot["evolutions"]) / n, float(tot["faints"]) / n])
	print("BALANCE2 signatures auto/manual = %d/%d, barrels broken per match = %.2f, seats wiped before match end = %.2f per match" % [
		int(tot["sig_auto"]), int(tot["sig_manual"]), float(tot["barrels"]) / n, float(tot["seat_out"]) / n])
	print("BALANCE2 per seat cards/partner/evolve: %s" % str(by_seat))
	var avg_step: float = float(step_usec) / float(maxi(1, steps))
	var avg_snap: float = float(snap_usec) / float(maxi(1, snap_n))
	print("PERF2 step: %d steps, avg %.1f us, max %d us (tick %d Hz -> %.2f%% of one core per match)" % [steps, avg_step, step_max, int(_base["sim"]["tick_rate"]),
		avg_step * float(_base["sim"]["tick_rate"]) / 10000.0])
	print("PERF2 snapshot(viewer)+Serde.to_json: avg %.1f us, avg %.0f bytes (%d samples)" % [avg_snap, float(snap_bytes) / float(maxi(1, snap_n)), snap_n])
	# 1v1 for comparison
	var s1_usec := 0
	var s1_steps := 0
	var s1_snap := 0
	var s1_n := 0
	for s in range(1, 6):
		var sim = BattleSim.new(_cfg(), s)
		sim.set_tactics_enabled("player", true)
		while not sim.is_over and sim.elapsed < 185.0:
			var t0 := Time.get_ticks_usec()
			sim.step()
			s1_usec += Time.get_ticks_usec() - t0
			s1_steps += 1
			sim.drain_events()
			if sim.tick % PERF_SNAPSHOT_EVERY == 0:
				var t1 := Time.get_ticks_usec()
				Serde.to_json(sim.snapshot("player"))
				s1_snap += Time.get_ticks_usec() - t1
				s1_n += 1
	print("PERF1 1v1 reference: step avg %.1f us, snapshot+encode avg %.1f us" % [float(s1_usec) / float(maxi(1, s1_steps)), float(s1_snap) / float(maxi(1, s1_n))])
	_check(friendly == 0, "no friendly damage across balance runs")
	_check(int(wins["A"]) + int(wins["B"]) + int(wins["draw"]) == _balance_seeds, "every match has a result")
	_check(float(durations[0]) >= 20.0 and float(durations[durations.size() - 1]) <= float(_base["sim"]["match_time_limit"]) + 0.1, "durations within [20, limit]")
	_check(tot["partner_played"] > 0 and tot["evolutions"] > 0, "partners and evolutions used")
	# With mirrored teams neither side may dominate
	_check(absi(int(wins["A"]) - int(wins["B"])) <= maxi(4, _balance_seeds / 2), "no lopsided team advantage (A %d / B %d)" % [int(wins["A"]), int(wins["B"])])


# --- Seat edge cases

# Loading a snapshot turns off a mirror's tactics AI for every seat, even when the seats stay the
# same. Going from 2v2 to 1v1 leaves no keys of the old seats.
func _test_mirror_seats() -> void:
	var src = _new_2v2(41)
	_step_seconds(src, 3.0)
	var snap2: Dictionary = Serde.from_json(Serde.to_json(src.snapshot("b1")))
	var mirror = _new_2v2(1)
	for side in SIDES_2V2:
		mirror.set_tactics(side, true, "aggressive")
	mirror.load_snapshot(snap2)
	for side in SIDES_2V2:
		_check(not mirror.is_tactics_enabled(side), "same-seat mirror: %s tactics off" % side)
	var legacy_src = BattleSim.new(_cfg(), 42)
	_step_seconds(legacy_src, 3.0)
	var snap1: Dictionary = Serde.from_json(Serde.to_json(legacy_src.snapshot("player")))
	var m1 = BattleSim.new(_cfg(), 1)
	_check(m1.is_tactics_enabled("opponent"), "fresh 1v1 sim has opponent tactics on (v3 default)")
	m1.load_snapshot(snap1)
	_check(not m1.is_tactics_enabled("opponent") and not m1.is_tactics_enabled("player"), "1v1 mirror: tactics off after load")
	# Back to 1v1: dictionaries keyed by seat hold only player and opponent
	mirror.load_snapshot(snap1)
	_check(mirror.mode == "1v1" and mirror.sides == ["player", "opponent"], "mirror switched to 1v1")
	var dicts := {
		"draw_rng": mirror.draw_rng, "_tactics": mirror._tactics, "_tactics_enabled": mirror._tactics_enabled,
		"_tactics_profile": mirror._tactics_profile, "arena.flipped_sides": mirror.arena.flipped_sides,
		"rules.sides": mirror.rules.sides, "rules.hidden_hand_count": mirror.rules.hidden_hand_count,
		"teams": mirror.teams, "active": mirror.active, "partner": mirror.partner, "side_teams": mirror.side_teams,
	}
	for name in dicts:
		var keys: Array = (dicts[name] as Dictionary).keys()
		keys.sort()
		_check(keys == ["opponent", "player"], "%s keys %s" % [name, str(keys)])
	_check(mirror.arena.flipped_sides.get("opponent", false) and not mirror.arena.flipped_sides.get("player", true), "1v1 flip restored")
	for uid in mirror._prev_positions:
		_check(mirror.units.has(uid), "no stale _prev_positions for %s" % uid)
	_check(mirror.units.size() == legacy_src.units.size(), "only 1v1 units remain")
	for side in ["player", "opponent"]:
		_check(not mirror.is_tactics_enabled(side), "%s tactics off after switch" % side)
	# And back to a complete 2v2
	mirror.load_snapshot(snap2)
	var k2: Array = mirror._tactics.keys()
	k2.sort()
	_check(mirror.sides == ["a1", "a2", "b1", "b2"] and k2 == ["a1", "a2", "b1", "b2"], "switch back to 2v2 seats")


# Ally status skills reach a teammate's unit only within range; the seat's own partner is
# unaffected.
func _test_ally_status_range() -> void:
	var sim = _new_2v2(43, func(d: Dictionary) -> void:
		_quiet(d)
		d["moves"]["test_buff"] = {"kind": "status", "target": "ally", "status": "atk_up", "duration": 3.0, "range": 120, "windup": 0.1, "cooldown": 1.0, "vfx": "", "sfx": ""})
	_settle(sim)
	_drain(sim)
	var me = sim.get_active_unit("a1")
	var mate = sim.get_active_unit("a2")
	var foe = sim.get_active_unit("b1")
	var mv: Dictionary = sim.config.move("test_buff")
	me.position = Vector2(150, 400)
	foe.position = Vector2(150, 250)
	sim.get_active_unit("b2").position = Vector2(400, 60)
	mate.position = Vector2(450, 520)
	_check(sim._unit_ai._status_target(sim, me, mv) == null, "teammate out of range -> no ally status target")
	mate.position = me.position + Vector2(80, 0)
	_check(sim._unit_ai._status_target(sim, me, mv) == mate, "teammate in range -> ally status target")
	# The seat's own partner comes first
	_set_balls(sim, "a1", 5)
	_check(sim.play_card("a1", _give(sim, "a1", "partner"), {"unit_id": "a1_1"}), "a1 partner")
	_settle_partner(sim, "a1")
	var p = sim.get_partner_unit("a1")
	_check(sim._unit_ai._status_target(sim, me, mv) == p, "own partner preferred over teammate")


# An empty or fully unknown roster falls back to the default team; unknown ids in a mixed one are
# skipped.
func _test_roster_fallback() -> void:
	BattleSim.report_match_issues = false
	var m := {"mode": "2v2", "seats": [
		{"side": "a1", "team": "A", "roster": []},
		{"side": "a2", "team": "A", "roster": ["no_such_mon", "also_missing"]},
		{"side": "b1", "team": "B", "roster": ["onix", "no_such_mon"]},
		{"side": "b2", "team": "B", "roster": "pikachu"}]}
	var sim = BattleSim.new(_cfg(), 44, {}, m)
	BattleSim.report_match_issues = true
	for side in SIDES_2V2:
		_check((sim.teams[side] as Array).size() > 0 and sim.active[side] != "", "%s not empty" % side)
	var names := {}
	for side in SIDES_2V2:
		var got: Array = []
		for uid in sim.teams[side]:
			got.append(sim.units[uid].creature_id)
		names[side] = got
	_check(names["a1"] == _base["room_rosters"]["2v2"]["a1"], "empty roster -> default (%s)" % str(names["a1"]))
	_check(names["a2"] == _base["room_rosters"]["2v2"]["a2"], "all-unknown roster -> default (%s)" % str(names["a2"]))
	_check(names["b1"] == ["onix"], "partially unknown keeps known ids (%s)" % str(names["b1"]))
	_check(names["b2"] == _base["room_rosters"]["2v2"]["b2"], "non-array roster -> default (%s)" % str(names["b2"]))
	_check(sim.match_issues.size() >= 6, "issues recorded (%d)" % sim.match_issues.size())
	_check(not sim.is_over, "battle starts normally")
	_step_seconds(sim, 2.0)
	var ok_sim = _new_2v2(44)
	_check(ok_sim.match_issues.is_empty() and BattleSim.new(_cfg(), 44).match_issues.is_empty(), "valid matches have no issues")
