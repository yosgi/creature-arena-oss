extends RefCounted

# Mock of the public BattleSim interface (docs/battle_contract.md) for view and HUD work.
# It is not a rule implementation: units follow waypoints and trade untracked projectiles, while
# partners, evolution, statuses, barrels and signatures advance roughly by the config. Plays use the
# contract's validation order, rejection reasons and events. Switches:
#   auto_battle       units move and attack; when false only time, resources and telegraphs advance
#   scripted          demo script: each demo_cycle shows partners, evolution, barrels, signatures and swaps
#   natural_resources poké balls and signature charge grow on their own
#   barrels_enabled   drops barrels at the configured interval
#   auto_signature    a final-stage fighter fires its signature after the manual window
#   partner_ai        partners use their skill about 1.8 s after arriving
#   opponent_script   [{time, def_id, target, side?}]: plays by the opponent (b1 in 2v2)
# An empty match is a 1v1. default_match_2v2() puts a1 and a2 (team A) at the bottom, b1 and b2
# (team B) at the top; a team has at most one partner and never hurts its own units.
# Test hooks: give_card / grant_signature / set_pokeballs / clear_hand / force_end / settle /
#   summon_partner / evolve_unit / spawn_barrel / damage_barrel / apply_status /
#   use_partner_skill / use_skill.
# Each seat keeps a persistent swap card "<side>_swap" as its first card, limited by swap_cooldown.
# Statuses are {id: {time_left, stacks}}. Criticals use their own RNG. When the config lacks the
# newer sections, _apply_v5_defaults fills in sample moves and statuses.

const TICK_RATE := 30
const ROAM_SPEED := 95.0
const ON_FIELD := ["entering", "idle", "seeking", "approaching", "retreating", "attacking", "hurt", "channeling"]

var config = null
var arena = null
var tick_rate: int = TICK_RATE
var tick: int = 0
var elapsed: float = 0.0
var units: Dictionary = {}
var teams: Dictionary = {}
var active: Dictionary = {}
var partner: Dictionary = {}  # side -> partner unit id; a 2v2 team shares one, see partner_of_team
var barrels: Array = []
var terrain: String = "neutral"
var terrain_time_left: float = 0.0
var projectiles: Array = []
var telegraphs: Array = []
var is_over: bool = false
var winner: String = ""
var end_reason: String = ""
# Seats and teams
var mode: String = "1v1"
var sides: Array[String] = []
var winner_team: String = ""
# Snapshot zones: [{id, owner_id, side, position, radius, time_left, duration, affects, vfx, type}].
# The mock never creates any; tests write them. Null imitates a snapshot without the field.
var zones = []

var auto_battle: bool = true
var scripted: bool = true
var natural_resources: bool = true
var barrels_enabled: bool = true
var auto_signature: bool = true
var partner_ai: bool = true
var damage_scale: float = 0.1  # Share of the target's max HP removed by one skill hit
var signature_damage_scale: float = 0.3
var demo_cycle: float = 20.0
var barrel_first_delay: float = 2.0
var opponent_script: Array = []
var crit_enabled: bool = true  # Natural criticals, on their own RNG so they do not shift draws or barrels
var force_crit_next: bool = false  # The next hit is critical

var _events: Array = []
var _acc: float = 0.0
var _start_elapsed: float = 0.0
var _next_projectile: int = 1
var _next_telegraph: int = 1
var _next_barrel: int = 1
var _barrel_timer: float = 0.0
var _brains: Dictionary = {}
var _script_done: Dictionary = {}
var _heal_acc: float = 0.0
var _status_acc: float = 0.0
var _pending_swaps: Array = []
var _cancel_swap_at: float = -1.0
var _sides: Dictionary = {}          # side -> {pokeballs, pokeball_progress, draw_progress, hand, next_card, tactics}
var _rng := RandomNumberGenerator.new()
var _team: Dictionary = {}           # side -> "A" | "B"
var _crit_rng := RandomNumberGenerator.new()
var _last_swap: Dictionary = {}  # side -> elapsed time of the last manual swap


class MockConfig extends RefCounted:
	var data: Dictionary = {}

	func section(name: String) -> Dictionary:
		var v: Variant = data.get(name, {})
		return v as Dictionary if v is Dictionary else {}

	func creature(id: String) -> Dictionary:
		var v: Variant = section("creatures").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func move(id: String) -> Dictionary:
		var v: Variant = section("moves").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func terrain(id: String) -> Dictionary:
		var v: Variant = section("terrains").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func card(id: String) -> Dictionary:
		var v: Variant = section("cards").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func status(id: String) -> Dictionary:
		var v: Variant = section("statuses").get(id, {})
		return v as Dictionary if v is Dictionary else {}

	func type_multiplier(atk: String, def: String) -> float:
		var row: Variant = section("type_chart").get(atk, {})
		if row is Dictionary:
			return float((row as Dictionary).get(def, 1.0))
		return 1.0


class MockUnit extends RefCounted:
	var id: String = ""
	var side: String = ""
	var team: String = "A"
	var slot: int = 0
	var creature_id: String = ""
	var display_name: String = ""
	var type: String = "normal"
	var role: String = ""
	var max_hp: int = 100
	var hp: int = 100
	var base_max_hp: int = 100
	var attack: float = 10.0
	var defense: float = 10.0
	var speed: float = 80.0
	var radius: float = 18.0
	var preferred_range: float = 140.0
	var move_ids: Array[String] = []
	var base_move_ids: Array[String] = []
	var position: Vector2 = Vector2.ZERO
	var facing: Vector2 = Vector2.DOWN
	var velocity: Vector2 = Vector2.ZERO
	var state: String = "benched"
	var target_id: String = ""
	var current_move_id: String = ""
	var action_time_left: float = 0.0
	var move_cooldowns: Dictionary = {}
	var signature_move_id: String = ""
	var signature_charge: float = 0.0
	var signature_cooldown: float = 0.0
	var shield_time_left: float = 0.0
	var evolution_stage: int = 1
	var max_evolution_stage: int = 1
	var is_partner: bool = false
	var partner_time_left: float = 0.0
	var partner_skill_used: bool = false
	var partner_cooldown: float = 0.0
	var partner_skill_id: String = ""
	var statuses: Dictionary = {}        # status id -> {time_left, stacks}
	var signature_ready_time: float = 0.0
	var visual_scale: float = 1.0
	var base_radius: float = 18.0
	# Identity fields the view reads: stance, movement profile and state (counters {id: {n, t}})
	var stance: String = ""
	var move_style: String = ""
	var identity_state: Dictionary = {}

	func is_alive() -> bool:
		return hp > 0

	func is_on_field() -> bool:
		return ON_FIELD.has(state)

	func is_targetable() -> bool:
		return is_alive() and is_on_field() and state != "entering"

	func hp_ratio() -> float:
		return float(hp) / float(maxi(1, max_hp))


# battle_config.json defines only Pikachu and the starters. Team members defined in the roster or
# identity layers are copied from the merged config with their moves, or the mock would have none.
static func _fill_layered_team_creatures(d: Dictionary) -> void:
	var creatures: Dictionary = d.get("creatures", {})
	var moves: Dictionary = d.get("moves", {})
	var merged: Dictionary = {}
	for side in (d.get("teams", {}) as Dictionary):
		for cid in d["teams"][side]:
			if creatures.has(str(cid)):
				continue
			if merged.is_empty():
				merged = load("res://scripts/battle/battle_config.gd").load_default().data
			var c: Dictionary = (merged["creatures"] as Dictionary).get(str(cid), {})
			if c.is_empty():
				continue
			creatures[str(cid)] = c.duplicate(true)
			var ids: Array = (c.get("moves", []) as Array).duplicate()
			ids.append(c.get("signature", ""))
			ids.append(c.get("partner_skill", ""))
			for st in (c.get("evolution", {}) as Dictionary).get("stages", []):
				ids.append_array((st.get("move_overrides", {}) as Dictionary).values())
				ids.append(st.get("signature", ""))
				ids.append(st.get("partner_skill", ""))
			for mid in ids:
				if str(mid) != "" and not moves.has(str(mid)) and (merged["moves"] as Dictionary).has(str(mid)):
					moves[str(mid)] = (merged["moves"][str(mid)] as Dictionary).duplicate(true)


# An empty match is a 1v1 with teams from config.teams; otherwise {mode, seats: [{side, team,
# roster}]}.
func _init(rng_seed: int = 1, start_elapsed: float = 0.0, config_data: Dictionary = {}, p_match: Dictionary = {}) -> void:
	_rng.seed = rng_seed
	_crit_rng.seed = rng_seed * 7919 + 13
	config = MockConfig.new()
	var d: Dictionary = config_data
	if d.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle_config.json"))
		if parsed is Dictionary:
			d = parsed
			_fill_layered_team_creatures(d)
	_apply_v5_defaults(d)
	config.data = d
	elapsed = start_elapsed
	_start_elapsed = start_elapsed
	_barrel_timer = barrel_first_delay
	var team_cfg: Dictionary = config.section("teams")
	var rosters: Dictionary = {}
	if p_match.is_empty():
		mode = "1v1"
		for side: String in ["player", "opponent"]:
			sides.append(side)
			_team[side] = "A" if side == "player" else "B"
			rosters[side] = team_cfg.get(side, [])
	else:
		mode = str(p_match.get("mode", "2v2"))
		for seat in p_match.get("seats", []):
			var sd: Dictionary = seat
			var sname: String = str(sd.get("side", ""))
			sides.append(sname)
			_team[sname] = str(sd.get("team", "A"))
			rosters[sname] = sd.get("roster", [])
	var balls: Dictionary = config.section("resources").get("pokeballs", {})
	for si in sides.size():
		var side: String = sides[si]
		teams[side] = []
		active[side] = ""
		partner[side] = ""
		_sides[side] = {
			"pokeballs": int(balls.get("start", 2)), "pokeball_progress": 0.0, "draw_progress": 0.0,
			"hand": [], "next_card": 1, "tactics": true,
		}
		var roster: Array = rosters.get(side, [])
		var sp: Array = _spawn_of(side)
		for i in roster.size():
			var cid: String = str(roster[i])
			var c: Dictionary = config.creature(cid)
			var u := MockUnit.new()
			u.id = "%s_%d" % [side, i]
			u.side = side
			u.slot = i
			u.creature_id = cid
			u.display_name = str(c.get("display_name", cid))
			u.type = str(c.get("type", "normal"))
			u.role = str(c.get("role", ""))
			u.base_max_hp = int(c.get("max_hp", 100))
			u.max_hp = u.base_max_hp
			u.hp = u.max_hp
			u.attack = float(c.get("attack", 10))
			u.defense = float(c.get("defense", 10))
			u.speed = float(c.get("speed", 80))
			u.radius = float(c.get("radius", 18))
			u.base_radius = u.radius
			u.preferred_range = float(c.get("preferred_range", 140))
			u.signature_move_id = str(c.get("signature", ""))
			u.partner_skill_id = str(c.get("partner_skill", ""))
			var evo: Dictionary = c.get("evolution", {})
			u.max_evolution_stage = maxi(1, int(evo.get("max_stage", 1)))
			for m in c.get("moves", []):
				u.move_ids.append(str(m))
				u.base_move_ids.append(str(m))
			u.team = str(_team[side])
			u.position = Vector2(float(sp[0]), float(sp[1]))
			u.facing = Vector2.UP if u.team == "A" else Vector2.DOWN
			units[u.id] = u
			(teams[side] as Array).append(u.id)
			_brains[u.id] = {"mode": "roam", "timer": 0.6 + 0.3 * i + 0.5 * float(si), "wp": i * 2, "move_idx": 0}
	_emit({"type": "battle_started"})
	for side: String in sides:
		_send_in(side, str((teams[side] as Array)[0]))
	var draw_cfg: Dictionary = config.section("resources").get("draw", {})
	for side: String in sides:
		# The persistent swap card is always first and does not count towards the random hand limit
		var sw := _make_swap_card(side)
		((_sides[side] as Dictionary)["hand"] as Array).insert(0, sw)
		_emit({"type": "card_drawn", "side": side, "card": sw.duplicate(), "reason": "start"})
		for _k in int(draw_cfg.get("start_hand", 2)):
			_draw_card(side, "start")


# --- BattleSim interface

func advance(delta: float) -> void:
	_acc += delta
	var step_dt := 1.0 / float(tick_rate)
	var n := 0
	while _acc >= step_dt and n < 10:
		_acc -= step_dt
		step()
		n += 1
	if n >= 10:
		_acc = 0.0


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


func get_active_unit(side: String):
	var uid: String = str(active.get(side, ""))
	return units.get(uid) if uid != "" else null


func get_partner_unit(side: String):
	var uid: String = str(partner.get(side, ""))
	return units.get(uid) if uid != "" else null


func get_on_field_units(side: String) -> Array:
	var out: Array = []
	for uid in [str(active.get(side, "")), str(partner.get(side, ""))]:
		if uid == "":
			continue
		var u: MockUnit = units.get(uid)
		if u != null and u.is_on_field():
			out.append(u)
	return out


# Living bench members that are not partners.
func get_bench_units(side: String) -> Array:
	var out: Array = []
	for uid in teams.get(side, []):
		var u: MockUnit = units[uid]
		if str(uid) != str(active.get(side, "")) and u.is_alive() and u.state == "benched" and not u.is_partner:
			out.append(u)
	return out


# Members a partner card may summon: alive, benched, not on recall cooldown. Empty while the team
# has one.
func get_partner_targets(side: String) -> Array:
	var out: Array = []
	if _team_partner_id(side) != "":
		return out
	for u in get_bench_units(side):
		if (u as MockUnit).partner_cooldown <= 0.0:
			out.append((u as MockUnit).id)
	return out


# The opposing seat, or the first enemy seat in 2v2.
func other_side(side: String) -> String:
	var e := enemy_sides(side)
	return str(e[0]) if not e.is_empty() else ""


# --- Seats and teams

static func default_match_2v2() -> Dictionary:
	return {"mode": "2v2", "seats": [
		{"side": "a1", "team": "A", "roster": ["pikachu", "squirtle", "bulbasaur"]},
		{"side": "b1", "team": "B", "roster": ["charmander", "squirtle", "bulbasaur"]},
		{"side": "a2", "team": "A", "roster": ["charmander", "bulbasaur", "squirtle"]},
		{"side": "b2", "team": "B", "roster": ["bulbasaur", "pikachu", "charmander"]},
	]}


func team_of(side: String) -> String:
	return str(_team.get(side, ""))


func teammates(side: String) -> Array:
	var out: Array = []
	for s in sides:
		if s != side and team_of(s) == team_of(side):
			out.append(s)
	return out


func enemy_sides(side: String) -> Array:
	var out: Array = []
	for s in sides:
		if team_of(s) != team_of(side):
			out.append(s)
	return out


func team_sides(team: String) -> Array:
	var out: Array = []
	for s in sides:
		if team_of(s) == team:
			out.append(s)
	return out


func partner_of_team(team: String) -> String:
	for s in team_sides(team):
		if str(partner.get(s, "")) != "":
			return str(partner[s])
	return ""


func _team_partner_id(side: String) -> String:
	return partner_of_team(team_of(side))


# Uses arena.spawns or arena.spawns_2v2, with mock positions when the config has none.
func _spawn_of(side: String) -> Array:
	var arena_cfg: Dictionary = config.section("arena")
	if mode == "2v2":
		var sp2: Dictionary = arena_cfg.get("spawns_2v2", {})
		if sp2.has(side):
			return sp2[side]
		var fallback := {"a1": [160, 470], "a2": [320, 470], "b1": [320, 106], "b2": [160, 106]}
		return fallback.get(side, [240, 300])
	return (arena_cfg.get("spawns", {}) as Dictionary).get(side, [240, 300])


# Target rows [{unit_id, creature_id, stage, ok, reason}], matching card_rules.card_targets: swap
# and partner list every bench member of the seat, shield the active unit, evolve the active unit
# with next_stage and max_stage, signature the owner with move_id.
func card_targets(side: String, card_id: String) -> Array:
	var c := _find_card(side, card_id)
	var out: Array = []
	if c.is_empty():
		return out
	var kind: String = str(c["kind"])
	var units_list: Array = []
	match kind:
		"swap", "partner":
			for uid in teams.get(side, []):
				if str(uid) != str(active.get(side, "")):
					units_list.append(units[uid])
		"shield", "evolve":
			var a = get_active_unit(side)
			if a != null:
				units_list = [a]
			if kind == "shield":
				for mate in teammates(side):
					var ally = get_active_unit(str(mate))
					if ally != null:
						units_list.append(ally)
		"signature":
			var o = units.get(str(c.get("unit_id", "")))
			if o != null:
				units_list = [o]
	for u in units_list:
		var mu: MockUnit = u
		var tgt: Dictionary = {"point": mu.position} if kind == "signature" else {"unit_id": mu.id}
		var check := can_play_card(side, card_id, tgt)
		if not mu.is_alive() and kind != "signature":
			check = {"ok": false, "reason": "fainted"}
		var e := {"unit_id": mu.id, "creature_id": mu.creature_id, "stage": mu.evolution_stage, "ok": bool(check["ok"]), "reason": str(check["reason"])}
		if kind == "evolve":
			e["next_stage"] = mini(mu.evolution_stage + 1, mu.max_evolution_stage)
			e["max_stage"] = mu.max_evolution_stage
		if kind == "signature":
			e["move_id"] = str(c.get("move_id", ""))
		out.append(e)
	return out


func get_swap_target(side: String) -> String:
	var bench := get_bench_units(side)
	return (bench[0] as MockUnit).id if not bench.is_empty() else ""


func set_tactics_enabled(side: String, enabled: bool) -> void:
	(_sides[side] as Dictionary)["tactics"] = enabled


func get_side_state(side: String) -> Dictionary:
	var s: Dictionary = _sides.get(side, {})
	return {
		"pokeballs": int(s.get("pokeballs", 0)),
		"pokeball_progress": float(s.get("pokeball_progress", 0.0)),
		"draw_progress": float(s.get("draw_progress", 0.0)),
		"hand_count": (s.get("hand", []) as Array).size(),
		"random_hand_count": _normal_count(side) if _sides.has(side) else 0,
		"swap_cooldown": swap_cooldown_left(side),
		"partner_unit_id": str(partner.get(side, "")),
	}


# Seconds until this seat may swap by hand again.
func swap_cooldown_left(side: String) -> float:
	if not _last_swap.has(side):
		return 0.0
	var gap: float = float(config.card("swap").get("min_interval", 3.0))
	return maxf(0.0, gap - (elapsed - float(_last_swap[side])))


func get_hand(side: String) -> Array:
	var s: Dictionary = _sides.get(side, {})
	var hand: Array = s.get("hand", [])
	return hand.duplicate(true)


func get_card_cost(card_id: String, side: String) -> int:
	var c := _find_card(side, card_id)
	if c.is_empty():
		return 0
	return int(config.card(str(c["def_id"])).get("cost", 0))


# Contract order: battle_over, card_not_in_hand, unknown_card, field state, insufficient_pokeballs,
# invalid_target.
func can_play_card(side: String, card_id: String, target: Dictionary = {}) -> Dictionary:
	var cost := get_card_cost(card_id, side)
	var res := {"ok": false, "reason": "", "cost": cost}
	if is_over:
		res["reason"] = "battle_over"
		return res
	var c := _find_card(side, card_id)
	if c.is_empty():
		res["reason"] = "card_not_in_hand"
		return res
	if config.card(str(c["def_id"])).is_empty():
		res["reason"] = "unknown_card"
		return res
	var state_reason := ""
	var target_reason := ""
	match str(c["kind"]):
		"swap":
			if _swap_in_progress(side):
				state_reason = "swap_in_progress"
			elif get_bench_units(side).is_empty():
				state_reason = "no_bench"
			elif swap_cooldown_left(side) > 0.0:
				state_reason = "swap_cooldown"
			elif target.has("unit_id"):
				var tu: MockUnit = units.get(str(target["unit_id"]))
				if tu == null or tu.side != side or tu.state != "benched" or not tu.is_alive() or tu.is_partner:
					target_reason = "invalid_target"
		"shield":
			var act = get_active_unit(side)
			if act == null or not act.is_on_field():
				state_reason = "swap_in_progress"
			elif target.has("unit_id") and str(target["unit_id"]) != act.id:
				var valid_ally := false
				for mate in teammates(side):
					var ally = get_active_unit(str(mate))
					if ally != null and ally.is_alive() and ally.is_on_field() and str(target["unit_id"]) == ally.id:
						valid_ally = true
				if not valid_ally:
					target_reason = "invalid_target"
		"partner":
			var tu2: MockUnit = units.get(str(target.get("unit_id", ""))) if target.has("unit_id") else null
			if get_bench_units(side).is_empty() and _team_partner_id(side) == "":
				state_reason = "no_bench"
			elif _team_partner_id(side) != "":
				state_reason = "partner_active"
			elif tu2 != null and tu2.side == side and tu2.is_alive() and tu2.state == "entering":
				state_reason = "swap_in_progress"
			elif tu2 != null and tu2.side == side and tu2.is_alive() and tu2.state == "benched" and tu2.partner_cooldown > 0.0:
				state_reason = "partner_cooldown"
			elif not target.has("unit_id") and get_partner_targets(side).is_empty():
				state_reason = "no_bench" if get_bench_units(side).is_empty() else "partner_cooldown"
			elif target.has("unit_id") and (tu2 == null or tu2.side != side or not tu2.is_alive() or tu2.state != "benched" or tu2.is_partner):
				target_reason = "invalid_target"
		"evolve":
			var act2 = get_active_unit(side)
			if act2 == null:
				state_reason = "swap_in_progress"
			elif act2.evolution_stage >= act2.max_evolution_stage:
				state_reason = "max_stage"
			elif act2.state == "entering" or act2.state == "channeling":
				state_reason = "unit_busy"
			elif target.has("unit_id") and str(target["unit_id"]) != act2.id:
				target_reason = "invalid_target"
		"signature":
			var owner: MockUnit = units.get(str(c["unit_id"]))
			if owner == null or str(active.get(side, "")) != owner.id or not owner.is_on_field():
				state_reason = "owner_not_active"
			elif owner.state == "entering" or owner.state == "channeling":
				state_reason = "unit_busy"
			elif owner.signature_cooldown > 0.0:
				state_reason = "signature_cooldown"
			elif not (target.get("point") is Vector2):
				target_reason = "invalid_target"
	var reason := state_reason
	if reason == "" and int((_sides[side] as Dictionary)["pokeballs"]) < cost:
		reason = "insufficient_pokeballs"
	if reason == "":
		reason = target_reason
	res["reason"] = reason
	res["ok"] = reason == ""
	return res


func play_card(side: String, card_id: String, target: Dictionary = {}) -> bool:
	return _play(side, card_id, target, false)


func _play(side: String, card_id: String, target: Dictionary, auto: bool) -> bool:
	var check := can_play_card(side, card_id, target)
	var free_auto: bool = auto and not bool(config.card("signature").get("auto_costs_pokeballs", false))
	if not bool(check["ok"]) and not (free_auto and str(check["reason"]) == "insufficient_pokeballs"):
		if not auto:
			_emit({"type": "card_rejected", "side": side, "card_id": card_id, "reason": str(check["reason"])})
		return false
	var c := _find_card(side, card_id)
	var s: Dictionary = _sides[side]
	var cost: int = 0 if free_auto else int(check["cost"])
	if str(c["kind"]) == "swap":
		_last_swap[side] = elapsed  # The persistent swap card stays in hand; only the interval starts
	else:
		(s["hand"] as Array).erase(c)
	if cost > 0:
		s["pokeballs"] = int(s["pokeballs"]) - cost
		_emit({"type": "pokeballs_changed", "side": side, "pokeballs": int(s["pokeballs"]), "delta": -cost, "reason": "card"})
	var kind: String = str(c["kind"])
	var tgt := target.duplicate()
	if (kind == "swap") and not tgt.has("unit_id"):
		tgt["unit_id"] = get_swap_target(side)
	if kind == "partner" and not tgt.has("unit_id"):
		var cands := get_partner_targets(side)
		tgt["unit_id"] = str(cands[0]) if not cands.is_empty() else ""
	if (kind == "shield" or kind == "evolve") and not tgt.has("unit_id"):
		tgt["unit_id"] = str(active.get(side, ""))
	_emit({"type": "card_played", "side": side, "card_id": card_id, "def_id": str(c["def_id"]), "kind": kind,
		"arg": str(c["arg"]), "unit_id": str(c["unit_id"]), "target": tgt, "cost": cost, "auto": auto})
	match kind:
		"swap":
			_voluntary_swap(side, str(tgt["unit_id"]))
		"shield":
			var u: MockUnit = units[str(tgt["unit_id"])]
			var def: Dictionary = config.card("shield")
			_apply_shield(u, float(def.get("duration", 2.0)), float(def.get("damage_reduction", 0.4)))
		"partner":
			summon_partner(side, str(tgt["unit_id"]))
		"evolve":
			evolve_unit(str(tgt["unit_id"]))
		"signature":
			_start_signature(units[str(c["unit_id"])], str(c["move_id"]), tgt["point"])
	return true


# --- Test hooks

func give_card(side: String, def_id: String) -> Dictionary:
	if def_id == "swap":
		# A seat has only one swap card: return the existing one without a draw event
		for existing in (_sides[side] as Dictionary)["hand"]:
			if str((existing as Dictionary)["kind"]) == "swap":
				return existing
		var sw := _make_swap_card(side)
		((_sides[side] as Dictionary)["hand"] as Array).insert(0, sw)
		return sw
	var c := _make_card(side, def_id)
	((_sides[side] as Dictionary)["hand"] as Array).append(c)
	_emit({"type": "card_drawn", "side": side, "card": c.duplicate(), "reason": "natural"})
	return c


func grant_signature(unit_id: String) -> Dictionary:
	var u: MockUnit = units[unit_id]
	u.signature_charge = 1.0
	u.signature_cooldown = 0.0
	var existing := _signature_card(u)
	if not existing.is_empty():
		return existing
	u.signature_ready_time = 0.0
	var c := _make_card(u.side, "signature", u)
	((_sides[u.side] as Dictionary)["hand"] as Array).append(c)
	_emit({"type": "signature_ready", "side": u.side, "unit_id": u.id, "card": c.duplicate()})
	return c


func set_pokeballs(side: String, n: int) -> void:
	var s: Dictionary = _sides[side]
	var before: int = int(s["pokeballs"])
	s["pokeballs"] = n
	if n != before:
		_emit({"type": "pokeballs_changed", "side": side, "pokeballs": n, "delta": n - before, "reason": "natural"})


# Clears the hand. keep_swap = false also removes the swap card, like a sim that has none.
func clear_hand(side: String, keep_swap: bool = true) -> void:
	var hand: Array = (_sides[side] as Dictionary)["hand"]
	var i := 0
	while i < hand.size():
		if keep_swap and str((hand[i] as Dictionary)["kind"]) == "swap":
			i += 1
		else:
			hand.remove_at(i)


func force_end(win: String, reason: String = "knockout") -> void:
	_end(win, reason)


# Skips the entrance so every unit on the field, partners included, can act.
func settle() -> void:
	for side: String in sides:
		for u in [get_active_unit(side), get_partner_unit(side)]:
			if u != null and u.state == "entering":
				u.state = "idle"
				var b: Dictionary = _brains[u.id]
				b["mode"] = "roam"
				b["timer"] = 0.5


func summon_partner(side: String, uid: String) -> void:
	var u: MockUnit = units.get(uid)
	if u == null or _team_partner_id(side) != "":
		return
	var def: Dictionary = config.card("partner")
	var sp: Array = _spawn_of(side)
	var off_arr: Array = config.section("arena").get("partner_spawn_offset", [56, 0])
	var off := Vector2(float(off_arr[0]), float(off_arr[1])) * (1.0 if team_of(side) == "A" else -1.0)
	u.is_partner = true
	u.partner_time_left = float(def.get("duration", 8.0))
	u.partner_skill_used = false
	u.position = Vector2(float(sp[0]), float(sp[1])) + off
	u.state = "entering"
	u.target_id = ""
	partner[side] = uid
	var b: Dictionary = _brains[uid]
	b["mode"] = "entering"
	b["timer"] = 0.6
	b["assist_t"] = 0.0
	_emit({"type": "partner_summoned", "side": side, "unit_id": uid, "duration": u.partner_time_left, "position": u.position})


func evolve_unit(uid: String) -> void:
	var u: MockUnit = units.get(uid)
	if u == null or u.evolution_stage >= u.max_evolution_stage:
		return
	var c: Dictionary = config.creature(u.creature_id)
	var stages: Array = (c.get("evolution", {}) as Dictionary).get("stages", [])
	var next := u.evolution_stage + 1
	var st: Dictionary = stages[next - 1] if stages.size() >= next else {}
	# Evolution keeps the HP already lost
	var lost: int = u.max_hp - u.hp
	u.max_hp = roundi(float(u.base_max_hp) * float(st.get("hp_mult", 1.0)))
	u.hp = clampi(u.max_hp - lost, 1, u.max_hp)
	var defaults: Array = [1.0, 1.12] if u.max_evolution_stage <= 2 else [1.0, 1.1, 1.2]
	var dflt: float = float(defaults[mini(next - 1, defaults.size() - 1)])
	u.visual_scale = float(st.get("visual_scale", dflt))
	u.radius = u.base_radius * float(st.get("radius_mult", dflt))
	u.attack = float(c.get("attack", 10)) * float(st.get("attack_mult", 1.0))
	u.defense = float(c.get("defense", 10)) * float(st.get("defense_mult", 1.0))
	u.speed = float(c.get("speed", 80)) * float(st.get("speed_mult", 1.0))
	var overrides: Dictionary = st.get("move_overrides", {})
	u.move_ids.clear()
	for m in u.base_move_ids:
		u.move_ids.append(str(overrides.get(m, m)))
	if st.has("partner_skill"):
		u.partner_skill_id = str(st["partner_skill"])
	if st.has("signature"):
		u.signature_move_id = str(st["signature"])
		var card := _signature_card(u)
		if not card.is_empty():
			card["move_id"] = u.signature_move_id
	u.evolution_stage = next
	_emit({"type": "evolved", "side": u.side, "unit_id": u.id, "stage": next, "max_stage": u.max_evolution_stage,
		"name_key": str(st.get("name_key", "pokemon.%s.stage%d" % [u.creature_id, next])),
		"auto_signature_unlocked": next >= u.max_evolution_stage, "max_hp": u.max_hp, "hp": u.hp})


# Drops a barrel now; land_now skips the telegraph.
func spawn_barrel(pos: Vector2, land_now: bool = false) -> Dictionary:
	var cfg: Dictionary = config.section("barrels")
	var warn: float = float(cfg.get("warning", 1.0))
	var b := {"id": "barrel_%d" % _next_barrel, "position": pos, "hp": int(cfg.get("hp", 40)), "max_hp": int(cfg.get("hp", 40)),
		"state": "warning", "time_left": warn}
	_next_barrel += 1
	barrels.append(b)
	_emit({"type": "barrel_warning", "barrel_id": b["id"], "position": pos, "land_in": warn})
	if land_now:
		_land_barrel(b)
	return b


func damage_barrel(barrel_id: String, amount: int, side: String, source_id: String = "") -> void:
	for b in barrels:
		if str((b as Dictionary)["id"]) == barrel_id:
			_damage_barrel(b, amount, source_id, side)
			return


func apply_status(uid: String, status: String, duration: float, source_id: String = "", move_id: String = "") -> void:
	var u: MockUnit = units.get(uid)
	if u != null:
		_apply_status(u, status, duration, source_id, move_id)


# --- Per tick

func step() -> void:
	if is_over:
		return
	var dt := 1.0 / float(tick_rate)
	tick += 1
	elapsed += dt
	var prev: Dictionary = {}
	for uid in units:
		prev[uid] = (units[uid] as MockUnit).position
	if scripted:
		_run_demo_script()
	_run_opponent_script()
	_step_terrain(dt)
	_step_resources(dt)
	_step_telegraphs(dt)
	_step_barrels(dt)
	_step_statuses(dt)
	for uid in units:
		var u: MockUnit = units[uid]
		if u.shield_time_left > 0.0:
			u.shield_time_left = maxf(0.0, u.shield_time_left - dt)
			if u.shield_time_left <= 0.0:
				_emit({"type": "shield_expired", "unit_id": u.id, "side": u.side})
		if u.partner_cooldown > 0.0:
			u.partner_cooldown = maxf(0.0, u.partner_cooldown - dt)
		_step_unit(u, dt)
	_step_partners(dt)
	_step_projectiles(dt)
	var i := 0
	while i < _pending_swaps.size():
		var ps: Dictionary = _pending_swaps[i]
		if elapsed >= float(ps["time"]):
			_pending_swaps.remove_at(i)
			_forced_swap(str(ps["side"]))
		else:
			i += 1
	_step_auto_signature(dt)
	_recycle_dead_cards()
	for uid in units:
		var u: MockUnit = units[uid]
		var p0: Vector2 = prev[uid]
		u.velocity = (u.position - p0) / dt if u.position.distance_to(p0) < 60.0 else Vector2.ZERO
	var limit: float = float(config.section("sim").get("match_time_limit", 0.0))
	if limit > 0.0 and elapsed >= limit:
		_end("draw", "time_limit")


func _emit(ev: Dictionary) -> void:
	ev["time"] = elapsed
	ev["tick"] = tick
	_events.append(ev)


# --- Cards and resources

func _make_card(side: String, def_id: String, owner: MockUnit = null) -> Dictionary:
	var s: Dictionary = _sides[side]
	var n: int = int(s["next_card"])
	s["next_card"] = n + 1
	var def: Dictionary = config.card(def_id)
	var kind: String = str(def.get("kind", def_id))
	return {
		"card_id": "%s_c%d" % [side, n], "def_id": def_id, "kind": kind, "arg": str(def.get("arg", "")),
		"unit_id": owner.id if owner != null else "", "move_id": owner.signature_move_id if owner != null else "",
	}


func _make_swap_card(side: String) -> Dictionary:
	return {"card_id": "%s_swap" % side, "def_id": "swap", "kind": "swap", "arg": "", "unit_id": "", "move_id": ""}


func _find_card(side: String, card_id: String) -> Dictionary:
	var s: Dictionary = _sides.get(side, {})
	for c in s.get("hand", []):
		if str((c as Dictionary)["card_id"]) == card_id:
			return c
	return {}


func _signature_card(u: MockUnit) -> Dictionary:
	for c in (_sides[u.side] as Dictionary)["hand"]:
		var cd: Dictionary = c
		if str(cd["kind"]) == "signature" and str(cd["unit_id"]) == u.id:
			return cd
	return {}


# Cards that count towards the hand limit: neither the swap card nor a signature.
func _normal_count(side: String) -> int:
	var n := 0
	for c in (_sides[side] as Dictionary)["hand"]:
		var k: String = str((c as Dictionary)["kind"])
		if k != "signature" and k != "swap":
			n += 1
	return n


func _reserves_alive(side: String) -> bool:
	for uid in teams.get(side, []):
		if str(uid) != str(active.get(side, "")) and (units[uid] as MockUnit).is_alive():
			return true
	return false


func _team_all_max(side: String) -> bool:
	for uid in teams.get(side, []):
		var u: MockUnit = units[uid]
		if u.is_alive() and u.evolution_stage < u.max_evolution_stage:
			return false
	return true


func _draw_card(side: String, reason: String) -> void:
	var rules: Dictionary = config.card("draw_rules")
	var pool: Array[String] = []
	var weights: Array[float] = []
	var total := 0.0
	for def_id: String in config.section("cards"):
		var def: Dictionary = config.card(def_id)
		if not def.has("weight") or def_id == "swap":
			continue
		var w := float(def["weight"])
		if (def_id == "swap" or def_id == "partner") and not _reserves_alive(side):
			w = 0.0
		if def_id == "partner" and _team_partner_id(side) != "":
			w *= float(rules.get("partner_weight_when_active", 0.0))
		if def_id == "evolve" and _team_all_max(side):
			w = 0.0
		if w <= 0.0:
			continue
		pool.append(def_id)
		weights.append(w)
		total += w
	if pool.is_empty():
		return
	var r := _rng.randf() * total
	var pick := pool[pool.size() - 1]
	for k in pool.size():
		r -= weights[k]
		if r <= 0.0:
			pick = pool[k]
			break
	var c := _make_card(side, pick)
	((_sides[side] as Dictionary)["hand"] as Array).append(c)
	_emit({"type": "card_drawn", "side": side, "card": c.duplicate(), "reason": reason})


# Recycles dead cards: swap and partner without a living bench, evolve once all are at their final
# stage.
func _recycle_dead_cards() -> void:
	var refund: float = float(config.card("draw_rules").get("recycle_draw_progress", 0.5))
	for side: String in sides:
		var hand: Array = (_sides[side] as Dictionary)["hand"]
		var i := 0
		while i < hand.size():
			var c: Dictionary = hand[i]
			var kind: String = str(c["kind"])
			var reason := ""
			if kind == "partner" and not _reserves_alive(side):
				reason = "no_bench"
			elif kind == "evolve" and _team_all_max(side):
				reason = "max_stage"
			if reason == "":
				i += 1
				continue
			hand.remove_at(i)
			_emit({"type": "card_recycled", "side": side, "card_id": str(c["card_id"]), "def_id": str(c["def_id"]), "reason": reason, "refund": refund})
			_add_draw_progress(side, refund, "recycle")


func _step_resources(dt: float) -> void:
	var res: Dictionary = config.section("resources")
	var bcfg: Dictionary = res.get("pokeballs", {})
	var dcfg: Dictionary = res.get("draw", {})
	var scfg: Dictionary = config.card("signature")
	for side: String in sides:
		if natural_resources:
			_add_ball_progress(side, dt / maxf(0.1, float(bcfg.get("natural_interval", 12.0))), "natural")
			_add_draw_progress(side, dt / maxf(0.1, float(dcfg.get("natural_interval", 15.0))), "natural")
		var u = get_active_unit(side)
		if u == null:
			continue
		var unit: MockUnit = u
		if unit.signature_cooldown > 0.0:
			unit.signature_cooldown = maxf(0.0, unit.signature_cooldown - dt)
		elif natural_resources and unit.is_on_field() and unit.state != "entering" and unit.signature_charge < 1.0:
			_add_signature_charge(unit, dt / maxf(0.1, float(scfg.get("charge_seconds", 30.0))))
	# Seconds since the signature card appeared, for the manual window
	for uid in units:
		var uu: MockUnit = units[uid]
		if not _signature_card(uu).is_empty():
			uu.signature_ready_time += dt


func _add_ball_progress(side: String, amount: float, reason: String) -> void:
	var s: Dictionary = _sides[side]
	var mx: int = int(config.section("resources").get("pokeballs", {}).get("max", 5))
	if int(s["pokeballs"]) >= mx:
		s["pokeball_progress"] = 0.0
		return
	var p: float = float(s["pokeball_progress"]) + amount
	if p >= 1.0:
		p -= 1.0
		s["pokeballs"] = int(s["pokeballs"]) + 1
		_emit({"type": "pokeballs_changed", "side": side, "pokeballs": int(s["pokeballs"]), "delta": 1, "reason": reason})
		if int(s["pokeballs"]) >= mx:
			p = 0.0
	s["pokeball_progress"] = p


func _add_draw_progress(side: String, amount: float, reason: String) -> void:
	var s: Dictionary = _sides[side]
	var mx: int = int(config.section("resources").get("draw", {}).get("hand_max", 4))
	var p: float = float(s["draw_progress"]) + amount
	if p >= 1.0 and _normal_count(side) < mx:
		p -= 1.0
		_draw_card(side, reason)
	s["draw_progress"] = minf(p, 1.0)


func _add_signature_charge(u: MockUnit, amount: float) -> void:
	if u.signature_charge >= 1.0 or u.signature_move_id == "":
		return
	u.signature_charge = minf(1.0, u.signature_charge + amount)
	if u.signature_charge >= 1.0 and _signature_card(u).is_empty():
		grant_signature(u.id)


func _swap_in_progress(side: String) -> bool:
	var a = get_active_unit(side)
	return a == null or a.state == "entering"


# A final-stage fighter plays its own signature card once the manual window ends and a target
# exists.
func _step_auto_signature(_dt: float) -> void:
	if not auto_signature:
		return
	var window: float = float(config.card("signature").get("manual_priority_window", 4.0))
	for side: String in sides:
		var u = get_active_unit(side)
		if u == null:
			continue
		var unit: MockUnit = u
		if unit.evolution_stage < unit.max_evolution_stage or not unit.is_targetable() or unit.state == "channeling":
			continue
		var card := _signature_card(unit)
		if card.is_empty() or unit.signature_ready_time < window:
			continue
		var foe = _pick_foe(unit)
		if foe == null or not foe.is_targetable():
			continue
		_play(side, str(card["card_id"]), {"point": foe.position}, true)


# --- Demo script

func _run_demo_script() -> void:
	if mode == "2v2":
		_run_demo_script_2v2()
		return
	var rel := elapsed - _start_elapsed
	var cycle := fmod(rel, demo_cycle)
	var r := int(rel / demo_cycle)
	_once("p_partner_%d" % r, cycle >= 1.0, func() -> void: _force_play("player", "partner", _partner_pick("player", r + 1)))
	_once("barrel_%d" % r, cycle >= 1.6, func() -> void: spawn_barrel(Vector2(170, 300)))
	_once("o_evolve_%d" % r, cycle >= 2.6, func() -> void: _force_evolve("opponent"))
	_once("o_partner_%d" % r, cycle >= 3.4, func() -> void: _force_play("opponent", "partner", _partner_pick("opponent", r)))
	_once("o_shield_%d" % r, cycle >= 4.2, func() -> void: _force_play("opponent", "shield", {}))
	_once("p_sig_%d" % r, cycle >= 5.0, func() -> void: _force_signature("player"))
	_once("p_evolve_%d" % r, cycle >= 6.4, func() -> void: _force_evolve("player"))
	# Hold the card back to show the countdown until it fires by itself
	_once("p_grant_%d" % r, cycle >= 7.0, func() -> void: _grant_active_signature("player"))
	_once("barrel_hit_%d" % r, cycle >= 8.0, func() -> void: _hit_any_barrel("player", 18))
	_once("o_field_%d" % r, cycle >= 9.0, func() -> void: _force_field("opponent"))
	_once("barrel_break_%d" % r, cycle >= 9.8, func() -> void: _hit_any_barrel("player", 999))
	# The opponent swaps 0.6 s into its signature, which cancels it; retried until 14 s if the
	# caster is busy
	if cycle >= 12.0 and cycle < 14.0 and not _script_done.has("o_sig2_%d" % r):
		if _force_signature("opponent"):
			_script_done["o_sig2_%d" % r] = true
			_cancel_swap_at = elapsed + 0.6
	if _cancel_swap_at > 0.0 and elapsed >= _cancel_swap_at:
		_cancel_swap_at = -1.0
		var caster = get_active_unit("opponent")
		if not get_bench_units("opponent").is_empty() and caster != null and caster.state == "channeling":
			_force_play("opponent", "swap", {})
	_once("p_swap_%d" % r, cycle >= 15.0, func() -> void: _force_play("player", "swap", {}))
	_once("p_shield_%d" % r, cycle >= 17.0, func() -> void: _force_play("player", "shield", {}))
	_once("barrel2_%d" % r, cycle >= 17.5, func() -> void: spawn_barrel(Vector2(320, 260)))


# 2v2 demo seen from a1: a partner per team, evolutions, telegraphs from both sides, one cancelled
# by a swap, the automatic signature countdown, a barrel, field skills, swaps and shields.
func _run_demo_script_2v2() -> void:
	var rel := elapsed - _start_elapsed
	var cycle := fmod(rel, demo_cycle)
	var r := int(rel / demo_cycle)
	_once("a1_partner_%d" % r, cycle >= 1.0, func() -> void: _force_play("a1", "partner", _partner_pick("a1", r + 1)))
	_once("barrel_%d" % r, cycle >= 1.6, func() -> void: spawn_barrel(Vector2(240, 300)))
	_once("b1_evolve_%d" % r, cycle >= 2.6, func() -> void: _force_evolve("b1"))
	_once("b2_partner_%d" % r, cycle >= 3.4, func() -> void: _force_play("b2", "partner", _partner_pick("b2", r)))
	_once("b1_shield_%d" % r, cycle >= 4.2, func() -> void: _force_play("b1", "shield", {}))
	_once("a1_sig_%d" % r, cycle >= 5.0, func() -> void: _force_signature("a1"))
	_once("a2_evolve_%d" % r, cycle >= 6.0, func() -> void: _force_evolve("a2"))
	_once("a1_evolve_%d" % r, cycle >= 6.4, func() -> void: _force_evolve("a1"))
	_once("a1_grant_%d" % r, cycle >= 7.0, func() -> void: _grant_active_signature("a1"))
	_once("barrel_hit_%d" % r, cycle >= 8.0, func() -> void: _hit_any_barrel("a2", 18))
	_once("b2_field_%d" % r, cycle >= 9.0, func() -> void: _force_field("b2"))
	_once("barrel_break_%d" % r, cycle >= 9.8, func() -> void: _hit_any_barrel("a1", 999))
	_once("b2_sig_%d" % r, cycle >= 10.6, func() -> void: _force_signature("b2"))
	_once("a2_sig_%d" % r, cycle >= 11.0, func() -> void: _force_signature("a2"))
	if cycle >= 12.0 and cycle < 14.0 and not _script_done.has("b1_sig2_%d" % r):
		if _force_signature("b1"):
			_script_done["b1_sig2_%d" % r] = true
			_cancel_swap_at = elapsed + 0.6
	if _cancel_swap_at > 0.0 and elapsed >= _cancel_swap_at:
		_cancel_swap_at = -1.0
		var caster = get_active_unit("b1")
		if not get_bench_units("b1").is_empty() and caster != null and caster.state == "channeling":
			_force_play("b1", "swap", {})
	_once("a1_swap_%d" % r, cycle >= 15.0, func() -> void: _force_play("a1", "swap", {}))
	_once("a2_shield_%d" % r, cycle >= 17.0, func() -> void: _force_play("a2", "shield", {}))


# Picks another partner each round so that every skill kind appears.
func _partner_pick(side: String, r: int) -> Dictionary:
	var cands := get_partner_targets(side)
	if cands.is_empty():
		return {}
	return {"unit_id": str(cands[r % cands.size()])}


func _run_opponent_script() -> void:
	var rel := elapsed - _start_elapsed
	for item in opponent_script:
		var e: Dictionary = item
		if bool(e.get("done", false)) or rel < float(e.get("time", 0.0)):
			continue
		e["done"] = true
		var who: String = str(e.get("side", "opponent" if mode == "1v1" else "b1"))
		var def_id: String = str(e.get("def_id", ""))
		if def_id == "signature":
			var _ok := _force_signature(who)
		else:
			var tgt: Dictionary = e.get("target", {})
			_force_play(who, def_id, tgt)


func _once(key: String, cond: bool, fn: Callable) -> void:
	if cond and not _script_done.has(key):
		_script_done[key] = true
		fn.call()


# Supplies the card and balls, then plays. Skips impossible plays to avoid rejection events.
func _force_play(side: String, def_id: String, target: Dictionary) -> void:
	var card: Dictionary = {}
	for c in (_sides[side] as Dictionary)["hand"]:
		if str((c as Dictionary)["def_id"]) == def_id:
			card = c
			break
	if card.is_empty():
		card = give_card(side, def_id)
	var cost := get_card_cost(str(card["card_id"]), side)
	if int((_sides[side] as Dictionary)["pokeballs"]) < cost:
		set_pokeballs(side, cost)
	if bool(can_play_card(side, str(card["card_id"]), target)["ok"]):
		play_card(side, str(card["card_id"]), target)


func _force_evolve(side: String) -> void:
	var u = get_active_unit(side)
	if u == null:
		return
	if u.evolution_stage >= u.max_evolution_stage:
		# Start over so that every round shows an evolution
		u.evolution_stage = 1
		u.max_hp = u.base_max_hp
		u.hp = mini(u.hp, u.max_hp)
		u.move_ids = u.base_move_ids.duplicate()
		var c: Dictionary = config.creature(u.creature_id)
		u.signature_move_id = str(c.get("signature", ""))
		u.partner_skill_id = str(c.get("partner_skill", ""))
	_force_play(side, "evolve", {})


func _grant_active_signature(side: String) -> void:
	var u = get_active_unit(side)
	if u != null and u.is_on_field():
		grant_signature(u.id)


func _force_field(side: String) -> void:
	for uid in [str(partner.get(side, "")), str(active.get(side, ""))]:
		if uid == "":
			continue
		var u: MockUnit = units[uid]
		if u.is_targetable():
			use_skill(u.id, "grassy_terrain")
			return


func _hit_any_barrel(side: String, amount: int) -> void:
	for b in barrels:
		var bd: Dictionary = b
		if str(bd["state"]) == "landed":
			var src = get_active_unit(side)
			_damage_barrel(bd, amount, src.id if src != null else "", side)
			return


func _force_signature(side: String) -> bool:
	var u = get_active_unit(side)
	var foe = _pick_foe(u) if u != null else null
	if u == null or foe == null or not u.is_targetable() or u.state == "channeling" or not foe.is_on_field():
		return false
	var card := grant_signature(u.id)
	var cost := get_card_cost(str(card["card_id"]), side)
	if int((_sides[side] as Dictionary)["pokeballs"]) < cost:
		set_pokeballs(side, cost)
	return play_card(side, str(card["card_id"]), {"point": foe.position})


# --- Signature moves

# Contract: a circle is centred on the target point, clamped to range; a line starts at the caster.
func _start_signature(u: MockUnit, move_id: String, point: Vector2) -> void:
	var m: Dictionary = config.move(move_id)
	var shape: String = str(m.get("shape", "circle"))
	var rng: float = float(m.get("range", 200.0))
	var to := point - u.position
	var dir := to.normalized() if to.length() > 0.001 else u.facing.normalized()
	var center := point if to.length() <= rng else u.position + dir * rng
	var windup: float = float(m.get("windup", 1.0))
	var tg := {
		"id": "t%d" % _next_telegraph, "unit_id": u.id, "side": u.side, "move_id": move_id, "shape": shape,
		"center": center if shape == "circle" else u.position + dir * rng * 0.5,
		"origin": u.position, "direction": dir,
		"radius": float(m.get("radius", 0.0)) if shape == "circle" else 0.0,
		"length": rng if shape == "line" else 0.0,
		"width": float(m.get("width", 0.0)) if shape == "line" else 0.0,
		"time_left": windup, "windup": windup,
	}
	_next_telegraph += 1
	telegraphs.append(tg)
	u.state = "channeling"
	u.facing = dir
	u.signature_charge = 0.0
	u.signature_ready_time = 0.0
	u.signature_cooldown = float(config.card("signature").get("cooldown_after_play", 0.0))
	(_brains[u.id] as Dictionary)["mode"] = "channeling"
	var ev := {"type": "signature_telegraph", "telegraph_id": tg["id"]}
	for k in ["unit_id", "side", "move_id", "shape", "center", "origin", "direction", "radius", "length", "width", "windup"]:
		ev[k] = tg[k]
	_emit(ev)


func _step_telegraphs(dt: float) -> void:
	var i := 0
	while i < telegraphs.size():
		var tg: Dictionary = telegraphs[i]
		tg["time_left"] = float(tg["time_left"]) - dt
		if float(tg["time_left"]) <= 0.0:
			telegraphs.remove_at(i)
			_resolve_signature(tg)
		else:
			i += 1


func _resolve_signature(tg: Dictionary) -> void:
	var caster: MockUnit = units[str(tg["unit_id"])]
	var hit_ids: Array = []
	for uid in units:
		var u: MockUnit = units[uid]
		if u.team == caster.team or not u.is_targetable():
			continue
		if in_telegraph(tg, u.position, u.radius):
			hit_ids.append(u.id)
	_emit({"type": "signature_resolved", "telegraph_id": tg["id"], "unit_id": caster.id, "side": caster.side, "move_id": tg["move_id"], "hit_ids": hit_ids})
	for hid in hit_ids:
		_apply_damage(caster, units[hid], str(tg["move_id"]), signature_damage_scale)
	for b in barrels.duplicate():
		var bd: Dictionary = b
		if str(bd["state"]) == "landed" and in_telegraph(tg, bd["position"], float(config.section("barrels").get("radius", 16))):
			_damage_barrel(bd, 30, caster.id, caster.side)
	if caster.state == "channeling":
		caster.state = "seeking"
		(_brains[caster.id] as Dictionary)["mode"] = "roam"
		(_brains[caster.id] as Dictionary)["timer"] = 0.8


func _cancel_telegraphs_of(unit_id: String, reason: String) -> void:
	var i := 0
	while i < telegraphs.size():
		var tg: Dictionary = telegraphs[i]
		if str(tg["unit_id"]) == unit_id:
			telegraphs.remove_at(i)
			_emit({"type": "signature_cancelled", "telegraph_id": tg["id"], "unit_id": unit_id, "side": tg["side"], "reason": reason})
		else:
			i += 1


static func in_telegraph(tg: Dictionary, p: Vector2, r: float) -> bool:
	if str(tg["shape"]) == "circle":
		var c: Vector2 = tg["center"]
		return p.distance_to(c) <= float(tg["radius"]) + r
	var o: Vector2 = tg["origin"]
	var d: Vector2 = tg["direction"]
	var along := (p - o).dot(d)
	if along < -r or along > float(tg["length"]) + r:
		return false
	var perp := absf((p - o).cross(d))
	return perp <= float(tg["width"]) * 0.5 + r


func _enemy_telegraph_at(u: MockUnit) -> Dictionary:
	for t in telegraphs:
		var tg: Dictionary = t
		if team_of(str(tg["side"])) != u.team and in_telegraph(tg, u.position, u.radius):
			return tg
	return {}


# --- Barrels

func _step_barrels(dt: float) -> void:
	var cfg: Dictionary = config.section("barrels")
	for b in barrels.duplicate():
		var bd: Dictionary = b
		if str(bd["state"]) == "warning":
			bd["time_left"] = float(bd["time_left"]) - dt
			if float(bd["time_left"]) <= 0.0:
				_land_barrel(bd)
	if not barrels_enabled or cfg.is_empty():
		return
	_barrel_timer -= dt
	if _barrel_timer > 0.0:
		return
	_barrel_timer = float(cfg.get("interval", 16.0))
	if barrels.size() >= int(cfg.get("max_active", 1)):
		return
	var size_arr: Array = config.section("arena").get("size", [480, 576])
	var margin: float = float(cfg.get("spawn_margin", 48))
	for _attempt in 12:
		var p := Vector2(_rng.randf_range(margin, float(size_arr[0]) - margin), _rng.randf_range(float(size_arr[1]) * 0.3, float(size_arr[1]) * 0.7))
		var ok := true
		for uid in units:
			var u: MockUnit = units[uid]
			if u.is_on_field() and u.position.distance_to(p) < 60.0:
				ok = false
		if ok:
			spawn_barrel(p)
			return


func _land_barrel(bd: Dictionary) -> void:
	bd["state"] = "landed"
	bd["time_left"] = 0.0
	_emit({"type": "barrel_landed", "barrel_id": bd["id"], "position": bd["position"], "hp": int(bd["hp"])})


func _damage_barrel(bd: Dictionary, amount: int, source_id: String, side: String) -> void:
	if str(bd["state"]) != "landed":
		return
	var dmg: int = mini(amount, int(bd["hp"]))
	bd["hp"] = int(bd["hp"]) - dmg
	_emit({"type": "barrel_damaged", "barrel_id": bd["id"], "hp": int(bd["hp"]), "max_hp": int(bd["max_hp"]), "amount": dmg, "source_id": source_id, "side": side})
	if int(bd["hp"]) > 0:
		return
	barrels.erase(bd)
	var reward: Dictionary = config.section("barrels").get("reward", {})
	var kinds: Array = reward.get("kinds", ["draw", "pokeball"])
	var kind: String = str(kinds[_rng.randi() % kinds.size()]) if not kinds.is_empty() else "draw"
	var amt: float = float(reward.get("amount", 0.5))
	_emit({"type": "barrel_broken", "barrel_id": bd["id"], "position": bd["position"], "side": side, "reward_kind": kind, "amount": amt})
	if _sides.has(side):
		if kind == "pokeball":
			_add_ball_progress(side, amt, "barrel")
		else:
			_add_draw_progress(side, amt, "barrel")


# --- Statuses

func _apply_status(u: MockUnit, status: String, duration: float, source_id: String, move_id: String = "") -> void:
	if status == "" or not u.is_alive():
		return
	# Protect blocks new statuses from others
	if u.statuses.has("protect") and source_id != u.id and source_id != "":
		return
	var def: Dictionary = config.status(status)
	var max_stacks: int = maxi(1, int(def.get("max_stacks", 1)))
	var refresh: String = str(def.get("refresh", "refresh_duration"))
	var cur: Dictionary = u.statuses.get(status, {})
	if not cur.is_empty():
		if refresh == "ignore":
			return
		var before: int = int(cur.get("stacks", 1))
		cur["time_left"] = maxf(float(cur.get("time_left", 0.0)), duration)
		if refresh == "add_stack" and before < max_stacks:
			cur["stacks"] = before + 1
			_emit({"type": "status_stacks_changed", "unit_id": u.id, "side": u.side, "status": status, "stacks": before + 1, "duration": duration, "move_id": move_id})
		return
	u.statuses[status] = {"time_left": duration, "stacks": 1}
	_emit({"type": "status_applied", "unit_id": u.id, "side": u.side, "status": status, "duration": duration, "stacks": 1,
		"source_id": source_id, "move_id": move_id})


func _step_statuses(dt: float) -> void:
	_status_acc += dt
	var pulse := false
	if _status_acc >= 1.0:
		_status_acc -= 1.0
		pulse = true
	for uid in units:
		var u: MockUnit = units[uid]
		if u.statuses.is_empty():
			continue
		for sid in u.statuses.keys():
			var e: Dictionary = u.statuses[sid]
			var left: float = float(e["time_left"]) - dt
			if left <= 0.0 or not u.is_alive():
				u.statuses.erase(sid)
				_emit({"type": "status_expired", "unit_id": u.id, "side": u.side, "status": str(sid)})
			else:
				e["time_left"] = left
		if not pulse or not u.is_targetable():
			continue
		if u.statuses.has("regen") and u.hp < u.max_hp:
			var amt: int = maxi(1, roundi(float(u.max_hp) * 0.02))
			u.hp = mini(u.max_hp, u.hp + amt)
			_emit({"type": "heal", "unit_id": u.id, "amount": amt, "hp": u.hp, "max_hp": u.max_hp, "source_id": "", "move_id": ""})
		if u.statuses.has("burn"):
			var amt2: int = maxi(1, roundi(float(u.max_hp) * 0.015))
			u.hp = maxi(1, u.hp - amt2)
			_emit({"type": "damage", "source_id": "", "target_id": u.id, "move_id": "", "amount": amt2, "hp": u.hp,
				"max_hp": u.max_hp, "effectiveness": 1.0, "terrain_multiplier": 1.0, "shielded": false, "status": "burn"})


# --- Field and units

func _set_terrain(t: String, by_side: String, duration: float, by_unit: String = "") -> void:
	terrain = t
	terrain_time_left = duration
	_heal_acc = 0.0
	_emit({"type": "terrain_changed", "terrain": t, "duration": duration, "by_side": by_side, "by_unit": by_unit})


func _step_terrain(dt: float) -> void:
	if terrain == "neutral":
		return
	terrain_time_left -= dt
	if terrain_time_left <= 0.0:
		var old := terrain
		terrain = "neutral"
		terrain_time_left = 0.0
		_emit({"type": "terrain_expired", "terrain": old})
		return
	if terrain == "grass":
		_heal_acc += dt
		if _heal_acc >= 1.0:
			_heal_acc -= 1.0
			for side: String in sides:
				for u in get_on_field_units(side):
					var unit: MockUnit = u
					if unit.hp < unit.max_hp:
						var amt: int = maxi(1, roundi(unit.max_hp * 0.02))
						unit.hp = mini(unit.max_hp, unit.hp + amt)
						_emit({"type": "heal", "unit_id": unit.id, "amount": amt, "hp": unit.hp, "max_hp": unit.max_hp, "source_id": "", "move_id": ""})


func _send_in(side: String, uid: String) -> void:
	var u: MockUnit = units[uid]
	var spawn: Array = _spawn_of(side)
	u.position = Vector2(float(spawn[0]), float(spawn[1]))
	u.state = "entering"
	u.action_time_left = 0.6
	u.target_id = ""
	active[side] = uid
	var b: Dictionary = _brains[uid]
	b["mode"] = "entering"
	b["timer"] = float(config.card("swap").get("enter_delay", 0.6))
	_emit({"type": "unit_spawned", "unit_id": uid, "side": side, "creature_id": u.creature_id, "position": u.position})


func _voluntary_swap(side: String, in_id: String) -> void:
	var cur: String = str(active[side])
	if in_id == "" or in_id == cur:
		return
	_cancel_telegraphs_of(cur, "swapped")
	var out: MockUnit = units[cur]
	out.state = "benched"
	out.shield_time_left = 0.0
	_emit({"type": "unit_swapped", "side": side, "out_id": cur, "in_id": in_id, "forced": false})
	_send_in(side, in_id)


func _return_partner(side: String, reason: String) -> void:
	var uid: String = str(partner.get(side, ""))
	if uid == "":
		return
	var u: MockUnit = units[uid]
	partner[side] = ""
	u.is_partner = false
	u.partner_time_left = 0.0
	if reason == "timeout" or reason == "battle_over":
		u.state = "benched"
		u.shield_time_left = 0.0
		for sid in u.statuses.keys():
			_emit({"type": "status_expired", "unit_id": u.id, "side": u.side, "status": str(sid)})
		u.statuses.clear()
		u.partner_cooldown = float(config.card("partner").get("recall_cooldown", 12.0))
	_emit({"type": "partner_returned", "side": side, "unit_id": uid, "reason": reason})


func _forced_swap(side: String) -> void:
	var cur: String = str(active[side])
	var next := get_swap_target(side)
	if next == "" and str(partner.get(side, "")) != "":
		# The partner becomes the active unit where it stands
		var pid: String = str(partner[side])
		_return_partner(side, "promoted")
		active[side] = pid
		_emit({"type": "unit_swapped", "side": side, "out_id": cur, "in_id": pid, "forced": true})
		return
	if next == "":
		# Revive everybody to keep the demo running
		for uid in teams[side]:
			var u: MockUnit = units[uid]
			u.hp = u.max_hp
			u.state = "benched"
		next = str((teams[side] as Array)[0])
	_emit({"type": "unit_swapped", "side": side, "out_id": cur, "in_id": next, "forced": true})
	_send_in(side, next)


func _waypoints(u: MockUnit) -> Array:
	var wps: Array
	if u.team == "A":
		wps = [Vector2(150, 440), Vector2(330, 400), Vector2(250, 360), Vector2(380, 470), Vector2(110, 380)]
	else:
		wps = [Vector2(320, 150), Vector2(150, 190), Vector2(240, 220), Vector2(100, 120), Vector2(370, 200)]
	if mode == "2v2":
		# Teammates take the left and right halves to reduce overlap
		var x0 := 60.0 if u.side.ends_with("1") else 270.0
		var shifted2: Array = []
		for p in wps:
			var q: Vector2 = p
			shifted2.append(Vector2(x0 + (q.x - 100.0) / 280.0 * 150.0, q.y))
		wps = shifted2
	if u.is_partner:
		var shifted: Array = []
		for p in wps:
			shifted.append((p as Vector2) + Vector2(60, 0))
		return shifted
	return wps


# Picks a taunting foe first, then an active unit, then a partner.
func _pick_foe(u: MockUnit):
	var foes: Array = []
	for es in enemy_sides(u.side):
		foes.append_array(get_on_field_units(str(es)))
	var best = null
	var best_d := INF
	for f in foes:
		var fu: MockUnit = f
		if not fu.is_targetable():
			continue
		if fu.statuses.has("taunt"):
			return fu
		# Prefer the active unit, then the closest
		var d: float = u.position.distance_to(fu.position) + (400.0 if fu.is_partner else 0.0)
		if d < best_d:
			best_d = d
			best = fu
	return best


func _step_partners(dt: float) -> void:
	for side: String in sides:
		var pu = get_partner_unit(side)
		if pu == null:
			continue
		var u: MockUnit = pu
		if not u.is_alive():
			continue
		u.partner_time_left = maxf(0.0, u.partner_time_left - dt)
		var b: Dictionary = _brains[u.id]
		b["assist_t"] = float(b.get("assist_t", 0.0)) + dt
		if partner_ai and not u.partner_skill_used and float(b["assist_t"]) >= 1.8 and u.is_targetable():
			use_partner_skill(u.id)
		if u.partner_time_left <= 0.0:
			_cancel_telegraphs_of(u.id, "swapped")
			_return_partner(side, "timeout")


# Partner skills: volley fires a fan, dash strikes, guard shields the ally and taunts, heal restores
# HP.
func use_partner_skill(uid: String) -> void:
	var u: MockUnit = units.get(uid)
	if u == null or u.partner_skill_used:
		return
	var mid := u.partner_skill_id
	var m: Dictionary = config.move(mid)
	var kind: String = str(m.get("kind", ""))
	var ally = get_active_unit(u.side)
	var foe = _pick_foe(u)
	var target = ally if kind == "guard" or kind == "heal" else foe
	if target == null:
		return
	u.partner_skill_used = true
	_emit({"type": "partner_skill_used", "side": u.side, "unit_id": u.id, "move_id": mid, "target_id": target.id, "position": target.position})
	match kind:
		"volley":
			var base: Vector2 = (target.position - u.position).normalized()
			var count: int = int(m.get("count", 3))
			var spread: float = deg_to_rad(float(m.get("spread_deg", 18)))
			for k in count:
				var ang := (float(k) - float(count - 1) * 0.5) * (spread / maxf(1.0, float(count - 1)))
				_launch(u, base.rotated(ang), mid, m, target.id)
		"dash":
			var b: Dictionary = _brains[u.id]
			b["mode"] = "dash"
			b["dash_target"] = target.id
			b["timer"] = 1.2
			u.state = "approaching"
		"guard":
			_apply_shield(target, float(m.get("duration", 3.0)), float(m.get("shield_reduction", 0.4)))
			_apply_status(u, "taunt", float(m.get("duration", 3.0)), u.id)
		"heal":
			_heal(target, float(m.get("heal_pct", 0.18)), u.id, mid)
			if m.has("status"):
				_apply_status(target, str(m["status"]), float(m.get("duration", 4.0)), u.id)


# Support skills: heal, status and field.
func use_skill(uid: String, move_id: String) -> void:
	var u: MockUnit = units.get(uid)
	if u == null:
		return
	var m: Dictionary = config.move(move_id)
	var kind: String = str(m.get("kind", ""))
	var target_id := u.id
	match kind:
		"heal":
			var tgt: MockUnit = u
			if str(m.get("target", "self")) != "self" and get_active_unit(u.side) != null:
				tgt = get_active_unit(u.side)
			target_id = tgt.id
			_emit({"type": "skill_used", "unit_id": u.id, "side": u.side, "move_id": move_id, "kind": kind, "target_id": target_id})
			_heal(tgt, float(m.get("heal_pct", 0.1)), u.id, move_id)
			if m.has("status"):
				_apply_status(tgt, str(m["status"]), float(m.get("duration", 4.0)), u.id, move_id)
		"status", "protect":
			var tgt2: MockUnit = u
			if str(m.get("status_target", "self")) in ["enemy", "area_enemy"]:
				var foe = _pick_foe(u)
				if foe == null:
					return
				tgt2 = foe
			target_id = tgt2.id
			_emit({"type": "skill_used", "unit_id": u.id, "side": u.side, "move_id": move_id, "kind": kind, "target_id": target_id})
			_apply_status(tgt2, str(m.get("status", "atk_up")), float(m.get("duration", 4.0)), u.id, move_id)
		"field":
			_emit({"type": "skill_used", "unit_id": u.id, "side": u.side, "move_id": move_id, "kind": kind, "target_id": ""})
			var t: String = str(m.get("terrain", "grass"))
			_set_terrain(t, u.side, float(config.terrain(t).get("duration", 15.0)), u.id)


func _heal(u: MockUnit, pct: float, source_id: String, move_id: String) -> void:
	var amt: int = maxi(1, roundi(float(u.max_hp) * pct))
	amt = mini(amt, u.max_hp - u.hp)
	if amt <= 0:
		amt = 0
	u.hp = mini(u.max_hp, u.hp + amt)
	_emit({"type": "heal", "unit_id": u.id, "amount": amt, "hp": u.hp, "max_hp": u.max_hp, "source_id": source_id, "move_id": move_id})


func _apply_shield(u: MockUnit, duration: float, reduction: float) -> void:
	u.shield_time_left = duration
	_emit({"type": "shield_applied", "unit_id": u.id, "side": u.side, "duration": duration, "reduction": reduction})


func _step_unit(u: MockUnit, dt: float) -> void:
	if not u.is_on_field():
		return
	var b: Dictionary = _brains[u.id]
	var foe = _pick_foe(u)
	var mode: String = str(b["mode"])
	b["timer"] = float(b["timer"]) - dt
	if foe != null:
		u.target_id = foe.id
	if mode == "entering":
		if float(b["timer"]) <= 0.0:
			u.state = "idle"
			b["mode"] = "roam"
			b["timer"] = 0.5
			_emit({"type": "ai_state_changed", "unit_id": u.id, "state": "idle", "target_id": u.target_id})
		return
	if mode == "channeling" or u.state == "channeling":
		return
	# Sleep and stun stop the unit; paralysis slows it further below
	if u.statuses.has("sleep") or u.statuses.has("stun"):
		if u.state == "attacking":
			u.state = "idle"
			b["mode"] = "roam"
		return
	if mode == "dash":
		var dt_u: MockUnit = units.get(str(b.get("dash_target", "")))
		var m_d: Dictionary = config.move(u.partner_skill_id)
		if dt_u == null or not dt_u.is_targetable() or float(b["timer"]) <= 0.0:
			b["mode"] = "roam"
			return
		var to_d: Vector2 = dt_u.position - u.position
		u.facing = to_d.normalized()
		if to_d.length() <= u.radius + dt_u.radius + 6.0:
			_apply_damage(u, dt_u, u.partner_skill_id, damage_scale * 1.6)
			if m_d.has("status"):
				_apply_status(dt_u, str(m_d["status"]), float(m_d.get("duration", 4.0)), u.id)
			b["mode"] = "roam"
			b["timer"] = 0.6
			u.state = "seeking"
		else:
			u.position += to_d.normalized() * minf(float(m_d.get("dash_speed", 420)) * dt, to_d.length())
			u.state = "approaching"
		return
	if not auto_battle:
		return
	# Leave an enemy telegraph first
	var tg := _enemy_telegraph_at(u)
	if not tg.is_empty() and mode != "attacking":
		var away: Vector2
		if str(tg["shape"]) == "circle":
			away = (u.position - (tg["center"] as Vector2)).normalized()
		else:
			var d: Vector2 = tg["direction"]
			away = Vector2(-d.y, d.x)
			if (u.position - (tg["origin"] as Vector2)).dot(away) < 0.0:
				away = -away
		if away.length() < 0.1:
			away = Vector2.RIGHT
		u.position = _clamp_arena(u.position + away * ROAM_SPEED * 1.3 * dt)
		u.facing = away
		u.state = "retreating"
		return
	match mode:
		"hurt":
			if float(b["timer"]) <= 0.0:
				b["mode"] = "roam"
				b["timer"] = 0.3
				u.state = "seeking"
		"roam":
			var wps := _waypoints(u)
			var wp: Vector2 = wps[int(b["wp"]) % wps.size()]
			var spd := ROAM_SPEED * (0.8 if terrain == "water" else 1.0) * (0.7 if u.statuses.has("slow") else 1.0) \
				* (0.5 if u.statuses.has("paralysis") else 1.0) * (1.5 if u.statuses.has("speed_up") else 1.0)
			var to := wp - u.position
			if to.length() < 6.0:
				b["wp"] = int(b["wp"]) + 1
			else:
				u.position += to.normalized() * minf(spd * dt, to.length())
				u.facing = to.normalized()
			u.state = "retreating" if (u.team == "A" and to.y > 0) or (u.team == "B" and to.y < 0) else "seeking"
			if float(b["timer"]) <= 0.0 and foe != null and foe.is_targetable():
				var mid: String = u.move_ids[int(b["move_idx"]) % u.move_ids.size()]
				b["move_idx"] = int(b["move_idx"]) + 1
				b["move"] = mid
				var kind: String = str(config.move(mid).get("kind", ""))
				if kind == "melee":
					b["mode"] = "approach"
					b["timer"] = 2.0
					u.state = "approaching"
				elif kind == "heal" or kind == "status" or kind == "field":
					if kind != "heal" or u.hp < u.max_hp:
						use_skill(u.id, mid)
					b["timer"] = 1.0
				else:
					var aim_barrel := _barrel_target(u)
					if not aim_barrel.is_empty() and _rng.randf() < 0.4:
						_start_attack_at(u, str(aim_barrel["id"]), aim_barrel["position"], mid)
					else:
						_start_attack(u, foe, mid)
		"approach":
			var m2: Dictionary = config.move(str(b["move"]))
			if foe == null or not foe.is_targetable():
				b["mode"] = "roam"
				return
			var to2: Vector2 = foe.position - u.position
			var reach: float = float(m2.get("range", 44)) + float(foe.radius) * 0.5
			u.facing = to2.normalized()
			if to2.length() <= reach or float(b["timer"]) <= 0.0:
				_start_attack(u, foe, str(b["move"]))
			else:
				u.position += to2.normalized() * ROAM_SPEED * 1.4 * dt
				u.state = "approaching"
		"attacking":
			var aim_at: Vector2 = b.get("aim_point", Vector2.ZERO)
			if foe != null and str(b.get("aim_barrel", "")) == "":
				aim_at = foe.position
			var to3: Vector2 = aim_at - u.position
			if to3.length() > 1.0:
				u.facing = to3.normalized()
			u.action_time_left = maxf(0.0, u.action_time_left - dt)
			if float(b["timer"]) <= 0.0 and not bool(b.get("fired", false)):
				b["fired"] = true
				_resolve_attack(u, foe, str(b["move"]))
				b["timer"] = 0.25
			elif bool(b.get("fired", false)) and float(b["timer"]) <= 0.0:
				b["mode"] = "roam"
				b["timer"] = 0.6 + 0.15 * float(u.slot)
				b["aim_barrel"] = ""
				u.state = "seeking"
				u.current_move_id = ""


func _barrel_target(u: MockUnit) -> Dictionary:
	for b in barrels:
		var bd: Dictionary = b
		if str(bd["state"]) == "landed" and u.position.distance_to(bd["position"]) < 260.0:
			return bd
	return {}


func _clamp_arena(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 40.0, 440.0), clampf(p.y, 40.0, 536.0))


func _start_attack(u: MockUnit, foe, mid: String) -> void:
	_start_attack_at(u, foe.id, foe.position, mid)
	(_brains[u.id] as Dictionary)["aim_barrel"] = ""


func _start_attack_at(u: MockUnit, target_id: String, point: Vector2, mid: String) -> void:
	var m: Dictionary = config.move(mid)
	var windup := float(m.get("windup", 0.4))
	var b: Dictionary = _brains[u.id]
	b["mode"] = "attacking"
	b["move"] = mid
	b["timer"] = windup
	b["fired"] = false
	b["aim_point"] = point
	b["aim_barrel"] = target_id if target_id.begins_with("barrel_") else ""
	u.state = "attacking"
	u.current_move_id = mid
	u.action_time_left = windup
	u.target_id = target_id
	_emit({"type": "ai_state_changed", "unit_id": u.id, "state": "attacking", "target_id": target_id})
	_emit({"type": "attack_started", "unit_id": u.id, "target_id": target_id, "move_id": mid, "windup": windup})


func _resolve_attack(u: MockUnit, foe, mid: String) -> void:
	var b: Dictionary = _brains[u.id]
	var m: Dictionary = config.move(mid)
	var barrel_id: String = str(b.get("aim_barrel", ""))
	if barrel_id != "":
		var aim: Vector2 = b.get("aim_point", u.position)
		_launch(u, (aim - u.position).normalized(), mid, m, barrel_id)
		return
	if foe == null or not foe.is_targetable():
		return
	if str(m.get("kind", "")) == "projectile":
		# Untracked: the direction is fixed at launch
		_launch(u, (foe.position - u.position).normalized(), mid, m, foe.id)
	elif u.position.distance_to(foe.position) <= float(m.get("range", 44)) + foe.radius + 8.0:
		_apply_damage(u, foe, mid, damage_scale)


func _launch(u: MockUnit, dirv: Vector2, mid: String, m: Dictionary, target_id: String) -> void:
	var spd := float(m.get("projectile_speed", 340))
	var travel: float = float(m.get("range", 200)) * float(config.section("projectiles").get("max_travel_factor", 1.4))
	var p := {
		"id": "p%d" % _next_projectile, "move_id": mid, "owner_id": u.id, "side": u.side,
		"position": u.position + dirv * u.radius, "velocity": dirv * spd, "travel_left": travel,
	}
	_next_projectile += 1
	projectiles.append(p)
	_emit({"type": "projectile_launched", "projectile_id": p["id"], "unit_id": u.id, "target_id": target_id, "move_id": mid,
		"side": u.side, "from": p["position"], "to": u.position + dirv * 100.0, "velocity": p["velocity"]})


func _step_projectiles(dt: float) -> void:
	var barrel_r: float = float(config.section("barrels").get("radius", 16))
	var i := 0
	while i < projectiles.size():
		var p: Dictionary = projectiles[i]
		var vel: Vector2 = p["velocity"]
		var pos: Vector2 = (p["position"] as Vector2) + vel * dt
		p["position"] = pos
		p["travel_left"] = float(p["travel_left"]) - vel.length() * dt
		var reason := ""
		var hit_id := ""
		var hit_barrel: Dictionary = {}
		for uid in units:
			var u: MockUnit = units[uid]
			if u.team != team_of(str(p["side"])) and u.is_targetable() and pos.distance_to(u.position) <= u.radius + 6.0:
				reason = "unit"
				hit_id = u.id
				break
		if reason == "":
			for b in barrels:
				var bd: Dictionary = b
				if str(bd["state"]) == "landed" and pos.distance_to(bd["position"]) <= barrel_r + 6.0:
					reason = "barrel"
					hit_barrel = bd
					break
		if reason == "":
			if pos.x < 0.0 or pos.y < 0.0 or pos.x > 480.0 or pos.y > 576.0:
				reason = "bounds"
			elif float(p["travel_left"]) <= 0.0:
				reason = "range"
		if reason == "":
			i += 1
			continue
		projectiles.remove_at(i)
		var ev := {"type": "projectile_ended", "projectile_id": p["id"], "position": pos, "hit": reason == "unit", "reason": reason, "move_id": p["move_id"], "owner_id": p["owner_id"], "unit_id": hit_id}
		if not hit_barrel.is_empty():
			ev["barrel_id"] = hit_barrel["id"]
		_emit(ev)
		if hit_id != "":
			var m: Dictionary = config.move(str(p["move_id"]))
			_apply_damage(units[str(p["owner_id"])], units[hit_id], str(p["move_id"]), damage_scale)
			if str(m.get("kind", "")) == "volley" and m.has("status"):
				_apply_status(units[hit_id], str(m["status"]), float(m.get("duration", 4.0)), str(p["owner_id"]))
		elif not hit_barrel.is_empty():
			_damage_barrel(hit_barrel, 10, str(p["owner_id"]), str(p["side"]))


func _apply_damage(src: MockUnit, dst: MockUnit, mid: String, scale: float) -> void:
	if not dst.is_targetable():
		return
	if dst.statuses.has("protect"):
		# Protect stops the hit: no HP loss and no resources, only protect_blocked
		_emit({"type": "protect_blocked", "unit_id": dst.id, "side": dst.side, "source_id": src.id, "move_id": mid})
		return
	var m: Dictionary = config.move(mid)
	var mtype := str(m.get("type", "normal"))
	var eff: float = config.type_multiplier(mtype, dst.type)
	var tmul: float = float(config.terrain(terrain).get("type_multiplier", {}).get(mtype, 1.0))
	var shield: float = float(config.card("shield").get("damage_reduction", 0.4)) if dst.shield_time_left > 0.0 else 0.0
	var mark: float = 1.25 if dst.statuses.has("mark") else 1.0
	var pdef: Dictionary = config.card("partner")
	var pmul: float = float(pdef.get("attack_mult", 1.0)) if src.is_partner else 1.0
	var crit := _roll_crit(src)
	var cmul: float = float((config.section("combat").get("crit", {}) as Dictionary).get("mult", 1.5)) if crit else 1.0
	var amount: int = maxi(1, roundi(float(dst.max_hp) * scale * eff * tmul * (1.0 - shield) * mark * pmul * cmul))
	dst.hp = maxi(0, dst.hp - amount)
	_emit({"type": "damage", "source_id": src.id, "target_id": dst.id, "move_id": mid, "amount": amount, "hp": dst.hp,
		"max_hp": dst.max_hp, "effectiveness": eff, "terrain_multiplier": tmul, "shielded": shield > 0.0, "critical": crit})
	var bcfg: Dictionary = config.section("resources").get("pokeballs", {})
	var dcfg: Dictionary = config.section("resources").get("draw", {})
	var ratio := float(amount) / float(maxi(1, dst.max_hp))
	_add_ball_progress(dst.side, minf(float(bcfg.get("per_hit_cap", 0.35)), ratio * float(bcfg.get("on_damage_taken_per_hp_ratio", 2.0))), "damage_taken")
	var dmul: float = float(pdef.get("draw_progress_mult", 1.0)) if src.is_partner else 1.0
	_add_draw_progress(src.side, minf(float(dcfg.get("per_hit_cap", 0.35)), ratio * float(dcfg.get("on_damage_dealt_per_hp_ratio", 2.5))) * dmul, "hit")
	if src.is_on_field() and str(active.get(src.side, "")) == src.id:
		var scfg: Dictionary = config.card("signature")
		_add_signature_charge(src, minf(float(scfg.get("per_hit_cap", 0.08)), ratio * float(scfg.get("on_damage_dealt_per_hp_ratio", 0.6))))
	if dst.hp <= 0:
		dst.state = "fainted"
		dst.shield_time_left = 0.0
		_cancel_telegraphs_of(dst.id, "fainted")
		_emit({"type": "unit_fainted", "unit_id": dst.id, "side": dst.side})
		if dst.is_partner:
			_return_partner(dst.side, "fainted")
		else:
			# A fainted fighter loses its signature card
			var card := _signature_card(dst)
			if not card.is_empty():
				((_sides[dst.side] as Dictionary)["hand"] as Array).erase(card)
			_pending_swaps.append({"time": elapsed + 1.6, "side": dst.side})
	elif str((_brains[dst.id] as Dictionary)["mode"]) in ["roam", "approach"]:
		dst.state = "hurt"
		(_brains[dst.id] as Dictionary)["mode"] = "hurt"
		(_brains[dst.id] as Dictionary)["timer"] = 0.3


# Rolls on a separate RNG. crit_up stacks index combat.crit.stage_rates.
func _roll_crit(src: MockUnit) -> bool:
	if force_crit_next:
		force_crit_next = false
		return true
	if not crit_enabled:
		return false
	var ccfg: Dictionary = config.section("combat").get("crit", {})
	var rates: Array = ccfg.get("stage_rates", [0.0625, 0.125, 0.5, 1.0])
	var stage := 0
	for sid in src.statuses:
		if str(sid) == "crit_up" or str(config.status(str(sid)).get("stat", "")) == "crit_stage":
			stage += int((src.statuses[sid] as Dictionary).get("stacks", 1))
	stage = mini(stage, mini(int(ccfg.get("max_stage", 3)), rates.size() - 1))
	return _crit_rng.randf() < float(rates[stage]) if not rates.is_empty() else false


# Fills in config sections the mock needs. These are not the values of the real core.
static func _apply_v5_defaults(d: Dictionary) -> void:
	var cards: Dictionary = d.get("cards", {})
	var swap: Dictionary = cards.get("swap", {})
	if not swap.has("min_interval"):
		swap["min_interval"] = 3.0
		swap.erase("weight")
		var partner_def: Dictionary = cards.get("partner", {})
		partner_def["duration"] = 5.0
		partner_def["recall_cooldown"] = 18.0
		partner_def["attack_mult"] = 0.8
		partner_def["support_mult"] = 0.8
		partner_def["draw_progress_mult"] = 0.5
		var res: Dictionary = d.get("resources", {})
		var draw: Dictionary = res.get("draw", {})
		draw["hand_max"] = 3
	if not d.has("combat"):
		d["combat"] = {"crit": {"base_rate": 0.0625, "mult": 1.5, "max_stage": 3, "stage_rates": [0.0625, 0.125, 0.5, 1.0]}}
	var sts: Dictionary = d.get("statuses", {})
	var v5_statuses := {
		"speed_up": {"stat": "speed", "mult": 1.5, "duration": 6.0, "max_stacks": 2, "refresh": "add_stack", "clear_on": ["swap", "faint"]},
		"attack_up": {"stat": "attack", "mult": 1.25, "duration": 8.0, "max_stacks": 3, "refresh": "add_stack", "clear_on": ["swap", "faint"]},
		"crit_up": {"stat": "crit_stage", "stage_delta": 1, "duration": 10.0, "max_stacks": 3, "refresh": "add_stack", "clear_on": ["swap", "faint"]},
		"paralysis": {"stat": "speed", "mult": 0.5, "control": "paralysis", "duration": 3.0, "max_stacks": 1, "refresh": "ignore", "immune_tag": "paralysis"},
		"sleep": {"control": "sleep", "duration": 2.5, "max_stacks": 1, "refresh": "ignore", "immune_tag": "sleep"},
		"stun": {"control": "stun", "duration": 1.0, "max_stacks": 1, "refresh": "ignore", "immune_tag": "stun"},
		"protect": {"protect": true, "duration": 1.5, "max_stacks": 1, "refresh": "ignore"},
	}
	for k in v5_statuses:
		if not sts.has(k):
			sts[k] = v5_statuses[k]
	d["statuses"] = sts
	var moves: Dictionary = d.get("moves", {})
	var samples := {
		"agility": {"display_name": "Agility", "type": "psychic", "kind": "status", "status": "speed_up", "status_target": "self", "duration": 6.0, "cooldown": 8.0, "vfx_profile": "agility"},
		"swords_dance": {"display_name": "Swords Dance", "type": "normal", "kind": "status", "status": "attack_up", "status_target": "self", "duration": 8.0, "cooldown": 8.0, "vfx_profile": "swords_dance"},
		"focus_energy": {"display_name": "Focus Energy", "type": "normal", "kind": "status", "status": "crit_up", "status_target": "self", "duration": 10.0, "cooldown": 10.0, "vfx_profile": "focus_energy"},
		"thunder_wave": {"display_name": "Thunder Wave", "type": "electric", "kind": "status", "status": "paralysis", "status_target": "enemy", "duration": 3.0, "cooldown": 9.0, "vfx_profile": "thunder_wave"},
		"protect": {"display_name": "Protect", "type": "normal", "kind": "protect", "status": "protect", "status_target": "self", "duration": 1.5, "cooldown": 10.0, "vfx_profile": "protect"},
		"recover": {"display_name": "Recover", "type": "normal", "kind": "heal", "heal_pct": 0.4, "target": "self", "cooldown": 12.0, "vfx_profile": "recover"},
	}
	for k in samples:
		if not moves.has(k):
			moves[k] = samples[k]
	d["moves"] = moves


# win: the winning side in 1v1, the team "A" or "B" in 2v2, or "draw".
func _end(win: String, reason: String) -> void:
	if is_over:
		return
	is_over = true
	winner = win
	if win == "draw" or win == "":
		winner_team = "draw"
	elif win == "A" or win == "B":
		winner_team = win
	else:
		winner_team = team_of(win)
	end_reason = reason
	for side: String in sides:
		if str(partner.get(side, "")) != "":
			_return_partner(side, "battle_over")
	_emit({"type": "battle_ended", "winner": win, "winner_team": winner_team, "reason": reason})
