extends RefCounted

# Battle core and public entry point: fixed-step advance, damage and knockouts, win conditions, the event
# queue, and the state every rule module reads and writes.
# A side is one trainer's seat (1v1: player / opponent; 2v2: a1, a2 against b1, b2); a team is "A" or "B".
# Hand, resources, signature move, active unit and partner belong to a side. Each team fields at most one partner,
# teammates never hurt each other, and a team loses once all of its sides are out of living units.
# Uses no Node, scene tree, textures, input or network, so solo play and the server run the same code.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleReport := preload("res://scripts/battle/battle_report.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const PartnerSupport := preload("res://scripts/battle/partner_support.gd")
const BattleArena := preload("res://scripts/battle/battle_arena.gd")
const CardRules := preload("res://scripts/battle/card_rules.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")
# Trigger and effect rules of each creature's combat identity, including the lasting areas in `zones`.
const IdentityRules := preload("res://scripts/battle/identity_rules.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const MoveFollowups := preload("res://scripts/battle/move_followups.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

# Seat order per mode. Events and resolution follow this order, so it must stay fixed for determinism.
const SIDES: Array[String] = ["player", "opponent"]
const SIDES_2V2: Array[String] = ["a1", "a2", "b1", "b2"]
# Two trainers (a1, a2) against one boss (b1); rules match 2v2 apart from the missing b2 seat.
const SIDES_2V1: Array[String] = ["a1", "a2", "b1"]
const TEAM_IDS: Array[String] = ["A", "B"]
const MODES: Array[String] = ["1v1", "2v2", "2v1"]
# Upper bound on ticks caught up in one advance() call, so a stall does not snowball.
const MAX_CATCHUP_STEPS := 10
# Remaining time below this counts as zero; otherwise float subtraction can add a tick to a timer.
const TIME_EPSILON := 0.000001
# Melee may still connect slightly beyond its range because the target can move during the windup.
const MELEE_REACH_TOLERANCE := 1.5
const MELEE_CLASH_COOLDOWN := "@melee_clash"
const CLASH_DAMAGE_MULTIPLIER := 1.5
const MELEE_CLASH_BEAT_SECONDS := 0.17
const MELEE_CLASH_BEATS := 3
const CLASH_FINISH_SECONDS := 0.49
# Minimum pixel gap between a barrel spawn point and units or other barrels, measured outside both radii.
# BARREL_RETRY_SECONDS is the wait after no free point was found.
const BARREL_UNIT_GAP := 24.0
const BARREL_SPAWN_ATTEMPTS := 16
const BARREL_RETRY_SECONDS := 1.0
# Older status definitions put the multiplier under these keys; the newer form uses `stat` + `mult`.
const LEGACY_STAT_KEYS := {"attack": "attack_mult", "defense": "defense_mult", "speed": "speed_mult"}
# When a status is cleared by default: on swap (including a partner leaving) and on faint.
const DEFAULT_CLEAR_ON := ["swap", "faint"]

var config
var arena
# Seat order, mode and side -> team. Fixed at construction; load_snapshot may rebuild them.
var sides: Array[String] = ["player", "opponent"]
var mode: String = "1v1"
enum TrainingOpponent { MOVE_ONLY, FIGHT, STATIONARY }
var training_mode := false
var training_opponent := TrainingOpponent.MOVE_ONLY
var side_teams: Dictionary = {}     # side -> "A" | "B"
# Problems found while validating the match (empty = none). See _setup_match for the fallbacks.
var match_issues: Array[String] = []
# When false, match problems are only collected in match_issues and not logged (for tests with invalid input).
static var report_match_issues: bool = true
# Validated seat bonuses: side -> {start_stage: int, stat_mult: {hp, attack, defense}}. Only seats that
# declare a bonus appear. Applied once at construction; the resulting numbers live in the units and snapshots.
var seat_bonus: Dictionary = {}
# Whether partner cards are dealt (match.partner_cards). Co-op challenges turn them off because the two trainers
# already support each other. Sent in snapshots so a mirror also skips the partner card.
var partner_cards_enabled: bool = true
# Allowed range of a seat stat multiplier.
const SEAT_STAT_MULT_MIN := 1.0
const SEAT_STAT_MULT_MAX := 1.25
const SEAT_STAT_KEYS: Array[String] = ["hp", "attack", "defense"]
# Random streams are split so hidden information cannot be derived from public values:
# - rng: public. Damage variance, unit AI positioning, barrel spawns and rewards; its output is visible to all.
# - draw_rng[side]: one per side. Only decides that side's hand and never affects a public roll.
# Seeds are fixed at construction and never written to snapshots.
var rng := RandomNumberGenerator.new()
var draw_rng: Dictionary = {}       # side -> RandomNumberGenerator
var rules  # CardRules: pokeballs, hands and signature charge
var tick_rate: int = 30
var tick_delta: float = 1.0 / 30.0
var tick: int = 0
var elapsed: float = 0.0
var units: Dictionary = {}          # unit_id -> BattleUnit
var teams: Dictionary = {}  # side -> Array[String], roster order
var active: Dictionary = {}  # side -> unit_id, "" when nobody is on the field
var partner: Dictionary = {}  # side -> partner unit_id or ""
# Support in a co-op decider duel. `guests` are the losing trainer's creatures, created on this side as guest units.
# Only the supporting trainer can call them in, through play_support. They are not in `teams`, so they cannot be
# swapped in and do not count towards winning or the timeout score.
# support[side] = {pokeballs, progress} is the supporter's own pool, with the same regeneration and cap as
# resources.pokeballs; it never spends this side's pokeballs.
var guests: Dictionary = {}  # side -> Array[String] of guest unit ids
var support: Dictionary = {}        # side -> {pokeballs: int, progress: float}
var terrain: String = "neutral"
var terrain_time_left: float = 0.0
# Dictionary: id, move_id, owner_id, side, position, velocity, travel_left (plus internal target_id, ended)
var projectiles: Array = []
var _scatter_hits: Dictionary = {}
const SCATTER_DAMAGE := [1.45, 0.82, 0.58, 0.45, 0.40]
const MAX_REFLECTIONS := 3
var bubble_bursts: Array = []       # Pending shots from Bubble Beam and other timed bursts.
# Dictionary: id, unit_id, side, move_id, shape, center, origin, direction, radius, length, width, time_left, windup
var telegraphs: Array = []
# Dictionary: id, position, hp, max_hp, state("warning"|"landed"), time_left
var barrels: Array = []
# Lasting identity areas (not solid), maintained by `identity`: id, def_id, owner, side, position, radius,
# time_left, interval, tick_left, affects(enemy|ally), vfx, follow, power, type, dot_pct, status, status_duration,
# heal_pct, move_id, rule_id, partner.
var zones: Array = []
var battle_clashes: Array = []
var ultimate_effects: Array = []  # Lasting ultimates and channelled moves, advanced deterministically every tick
var field_zones: Array = []  # Local fields created by moves (not solid)
var identity                        # IdentityRules
var is_over: bool = false
# 1v1: the winning side (player / opponent / draw). Team modes: same as winner_team.
var winner: String = ""
var winner_team: String = ""  # "A" | "B" | "draw", "" while the battle runs
var end_reason: String = ""
# Story battle rules (story_stand.gd), attached only by the adventure referee; null in ordinary battles.
# story_view is the copy for presentation, which a mirror fills from the snapshot.
var story = null
var story_view: Dictionary = {}
# Field rules of gym leader battles (gym_rules.gd), null elsewhere. A mirror only receives gym_view.
var gym = null
var gym_view: Dictionary = {}

var battle_report = BattleReport.new()
var _events: Array = []
var _accumulator: float = 0.0
var _next_projectile_id: int = 1
var _next_telegraph_id: int = 1
var _next_barrel_id: int = 1
var _barrel_timer: float = 0.0
var _unit_ai
var _tactics: Dictionary = {}           # side -> TacticsAI
var _tactics_enabled: Dictionary = {}   # side -> bool
var _tactics_profile: Dictionary = {}   # side -> profile id
var _prev_positions: Dictionary = {}  # unit_id -> position at the end of the previous tick


# draw_seeds: optional {side: int}. A server must pass an independent, cryptographically random 64-bit seed for each
# side. Missing sides derive theirs from rng_seed, which keeps solo play and tests deterministic. Every seed goes
# through SHA-256 with a domain label, so the public stream's seed reveals neither the master nor a draw seed.
# p_match: empty means the default 1v1 with rosters from config.teams. Otherwise
# {"mode": "1v1" | "2v2" | "2v1", "seats": [{"side", "team", "roster": [creature id x3]}, ...]}
# where missing seats use default_roster. A seat may add start_stage (clamped to [1, max_stage], enters at full HP)
# and stat_mult {hp, attack, defense} (applied after the stage multiplier); see _parse_seat_bonus.
func _init(p_config = null, rng_seed: int = 1, draw_seeds: Dictionary = {}, p_match: Dictionary = {}) -> void:
	config = p_config if p_config != null else BattleConfig.load_default()
	var rosters := _setup_match(p_match)
	rng.seed = derive_seed(rng_seed, "public")
	for side in sides:
		var r := RandomNumberGenerator.new()
		var src: Variant = draw_seeds.get(side)
		if typeof(src) == TYPE_INT:
			r.seed = derive_seed(int(src), "draw:" + side)
		else:
			if src != null:
				push_error("BattleSim: draw_seeds.%s must be int, got %s; falling back to master seed" % [side, type_string(typeof(src))])
			r.seed = derive_seed(rng_seed, "draw:" + side)
		draw_rng[side] = r
	tick_rate = maxi(1, config.get_int("sim", "tick_rate", 30))
	tick_delta = 1.0 / float(tick_rate)
	arena = BattleArena.new()
	arena.setup(config.section("arena"))
	for side in sides:
		arena.set_side_flipped(side, team_of(side) == "B")
	rules = CardRules.new()
	rules.setup(self)
	identity = IdentityRules.new()
	_unit_ai = UnitAI.new()
	for side in sides:
		_tactics[side] = TacticsAI.new(side)
		_tactics_profile[side] = "default"
		# In 1v1 only the opponent may default to on. Team modes start with all off; callers use set_tactics.
		_tactics_enabled[side] = false
	if mode == "1v1":
		_tactics_enabled["opponent"] = bool(config.section("tactics").get("opponent_enabled", true))
	for side in sides:
		active[side] = ""
		partner[side] = ""
		var roster: Array[String] = []
		var slot := 0
		for creature_id in rosters.get(side, []):
			var cid := String(creature_id)
			var u := BattleUnit.new()
			u.setup("%s_%d" % [side, slot], side, slot, cid, config.creature(cid), _scale_defaults())
			if seat_bonus.has(side):
				_apply_seat_bonus(u, config.creature(cid), seat_bonus[side])
			u.team = team_of(side)
			u.facing = _forward(side)
			u.position = arena.clamp_unit(arena.spawn_point(side), u.radius)
			units[u.id] = u
			_prev_positions[u.id] = u.position
			roster.append(u.id)
			slot += 1
		teams[side] = roster
	_setup_guests(p_match)
	battle_report.setup(units, sides)
	_emit("battle_started", {})
	for side in sides:
		var first := pick_swap_target(side, "")
		if first != "":
			_send_in(side, first)
	rules.deal_start_hands(self)
	# Settle at once if a side starts without a usable unit.
	_check_end()


# Sets mode, sides and side_teams from the match and returns side -> array of creature ids.
# Invalid input is recorded in match_issues and falls back: unknown mode -> 1v1; bad seat or team -> ignored or the
# canonical team; unknown creature ids -> skipped; an empty or missing roster -> default_roster, never an empty seat.
func _setup_match(p_match: Dictionary) -> Dictionary:
	var rosters := {}
	if p_match.is_empty():
		mode = "1v1"
		sides = SIDES.duplicate()
		for side in sides:
			side_teams[side] = canonical_team(side)
			var ids: Variant = config.section("teams").get(side, [])
			rosters[side] = ids if ids is Array else []
		return rosters
	mode = String(p_match.get("mode", "1v1"))
	partner_cards_enabled = bool(p_match.get("partner_cards", true))
	if not MODES.has(mode):
		_match_issue("unknown match mode '%s'; falling back to 1v1" % mode, true)
		mode = "1v1"
	sides = canonical_sides(mode)
	for side in sides:
		side_teams[side] = canonical_team(side)
	var seats: Variant = p_match.get("seats", [])
	if seats is Array:
		for seat in seats:
			if not seat is Dictionary:
				_match_issue("match seat must be a Dictionary", true)
				continue
			var side := String((seat as Dictionary).get("side", ""))
			if not sides.has(side):
				_match_issue("seat side '%s' is not valid in %s" % [side, mode], true)
				continue
			if rosters.has(side):
				_match_issue("duplicate seat '%s'" % side, true)
				continue
			var team := String((seat as Dictionary).get("team", side_teams[side]))
			if team != String(side_teams[side]):
				_match_issue("seat %s must be on team %s, got '%s'" % [side, side_teams[side], team], true)
			var src: Variant = (seat as Dictionary).get("roster", [])
			if not src is Array:
				_match_issue("seat %s roster must be an Array" % side, true)
				src = []
			var roster := _known_creatures(src as Array, "seat " + side)
			if roster.is_empty():
				_match_issue("seat %s has no valid creatures; using default roster" % side, false)
				continue
			rosters[side] = roster
			var bonus := _parse_seat_bonus(seat as Dictionary, side)
			if not bonus.is_empty():
				seat_bonus[side] = bonus
	elif seats != null:
		_match_issue("match.seats must be an Array", true)
	for side in sides:
		if not rosters.has(side):
			rosters[side] = _known_creatures(default_roster(config, mode, side), "default roster of " + side)
			if (rosters[side] as Array).is_empty():
				_match_issue("default roster for %s is empty (check config.room_rosters / teams)" % side, true)
	return rosters


# Parses a seat bonus; empty result = no bonus. Every correction below is recorded in match_issues.
# start_stage: integer >= 1 (whole floats from JSON are accepted); non-numbers are ignored, values below 1 become 1.
# Values above a unit's max_stage are clamped per unit in _apply_seat_bonus and are not a problem.
# stat_mult: any subset of {hp, attack, defense}; non-numbers and NaN count as 1.0, values are clamped to the allowed
# range and unknown keys are ignored.
func _parse_seat_bonus(seat: Dictionary, side: String) -> Dictionary:
	if not seat.has("start_stage") and not seat.has("stat_mult"):
		return {}
	var start_stage := 1
	if seat.has("start_stage"):
		var raw: Variant = seat["start_stage"]
		if typeof(raw) == TYPE_INT or (typeof(raw) == TYPE_FLOAT and is_finite(float(raw)) and float(raw) == floorf(float(raw))):
			start_stage = int(raw)
			if start_stage < 1:
				_match_issue("seat %s start_stage %d < 1; clamped to 1" % [side, start_stage], false)
				start_stage = 1
		else:
			_match_issue("seat %s start_stage must be an integer; ignored" % side, false)
	var mult := {"hp": 1.0, "attack": 1.0, "defense": 1.0}
	if seat.has("stat_mult"):
		var sm: Variant = seat["stat_mult"]
		if sm is Dictionary:
			for k in sm:
				var key := String(k)
				if not SEAT_STAT_KEYS.has(key):
					_match_issue("seat %s stat_mult has unknown key '%s'; ignored" % [side, key], false)
					continue
				var v: Variant = (sm as Dictionary)[k]
				if (typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT) or not is_finite(float(v)):
					_match_issue("seat %s stat_mult.%s must be a number; ignored" % [side, key], false)
					continue
				var f := float(v)
				if f < SEAT_STAT_MULT_MIN or f > SEAT_STAT_MULT_MAX:
					_match_issue("seat %s stat_mult.%s %.4f outside [%.2f, %.2f]; clamped" % [side, key, f, SEAT_STAT_MULT_MIN, SEAT_STAT_MULT_MAX], false)
					f = clampf(f, SEAT_STAT_MULT_MIN, SEAT_STAT_MULT_MAX)
				mult[key] = f
		else:
			_match_issue("seat %s stat_mult must be a Dictionary; ignored" % side, false)
	if start_stage == 1 and float(mult["hp"]) == 1.0 and float(mult["attack"]) == 1.0 and float(mult["defense"]) == 1.0:
		return {}
	return {"start_stage": start_stage, "stat_mult": mult}


# Applies a seat bonus to a freshly set up unit, recomputes its stage stats, moves and size, and fills its HP.
func _apply_seat_bonus(u, creature: Dictionary, bonus: Dictionary) -> void:
	var sm: Dictionary = bonus.get("stat_mult", {})
	u.bonus_hp_mult = float(sm.get("hp", 1.0))
	u.bonus_attack_mult = float(sm.get("attack", 1.0))
	u.bonus_defense_mult = float(sm.get("defense", 1.0))
	u.apply_stage(creature, clampi(int(bonus.get("start_stage", 1)), 1, BattleUnit.max_stage_of(creature)))
	u.hp = u.max_hp


# Keeps only creature ids that exist in the config; unknown ones go to match_issues.
func _known_creatures(src: Array, where: String) -> Array:
	var out: Array = []
	for cid in src:
		if config.creature(String(cid)).is_empty():
			_match_issue("unknown creature '%s' in %s" % [String(cid), where], true)
			continue
		out.append(String(cid))
	return out


# Records a match problem and also logs it unless report_match_issues is off.
func _match_issue(msg: String, is_error: bool) -> void:
	match_issues.append(msg)
	if not report_match_issues:
		return
	if is_error:
		push_error("BattleSim: " + msg)
	else:
		push_warning("BattleSim: " + msg)


# Seat order of a mode.
static func canonical_sides(p_mode: String) -> Array[String]:
	if p_mode == "2v2":
		return SIDES_2V2.duplicate()
	if p_mode == "2v1":
		return SIDES_2V1.duplicate()
	return SIDES.duplicate()


# More than one seat per team (2v2 / 2v1): results are per team and events carry a team field.
func is_team_mode() -> bool:
	return mode != "1v1"


# Team of a seat: player / a1 / a2 -> A, opponent / b1 / b2 -> B.
static func canonical_team(side: String) -> String:
	match side:
		"player", "a1", "a2":
			return "A"
		"opponent", "b1", "b2":
			return "B"
	return ""


# Default roster of a seat: config.room_rosters[mode][side], else config.teams of the 1v1 side on the same team.
static func default_roster(cfg, p_mode: String, side: String) -> Array:
	var rr: Variant = cfg.section("room_rosters").get(p_mode, {})
	if rr is Dictionary and (rr as Dictionary).get(side, []) is Array and not ((rr as Dictionary).get(side, []) as Array).is_empty():
		return ((rr as Dictionary)[side] as Array).duplicate()
	var key := side
	if p_mode != "1v1":
		key = "player" if canonical_team(side) == "A" else "opponent"
	var ids: Variant = cfg.section("teams").get(key, [])
	return (ids as Array).duplicate() if ids is Array else []


# A complete match built from default rosters, for the server and tests.
static func default_match(cfg, p_mode: String) -> Dictionary:
	var seats: Array = []
	for side in canonical_sides(p_mode):
		seats.append({"side": side, "team": canonical_team(side), "roster": default_roster(cfg, p_mode, side)})
	return {"mode": p_mode, "seats": seats}


# Default size per evolution stage (config.body_scale.stage_defaults).
func _scale_defaults() -> Dictionary:
	var sd: Variant = config.section("body_scale").get("stage_defaults", {})
	return sd as Dictionary if sd is Dictionary else {}


# Co-op story battle: humans a1 / a2 (team A) against AI b1 / b2 (team B), played as a 2v2 match.
# stage_def is an entry of data/npc_stages.json: coop_enemy_teams = two rosters of 3 families, coop_profiles = the
# b1 and b2 profiles (default: the stage's tactics_profile, then "default"). team_a1 / team_a2 are family ids the
# server has already validated. Returns {match, profiles: {b1, b2}, tactics: {side: bool}, issues}.
# Without valid coop_enemy_teams the b seats are left out, so BattleSim falls back to default_roster, and issues says so.
static func coop_match(stage_def: Dictionary, team_a1: Array, team_a2: Array) -> Dictionary:
	var issues: Array[String] = []
	var sid := String(stage_def.get("id", "?"))
	var seats: Array = [
		{"side": "a1", "team": "A", "roster": team_a1.duplicate()},
		{"side": "a2", "team": "A", "roster": team_a2.duplicate()},
	]
	var enemy: Variant = stage_def.get("coop_enemy_teams", [])
	if enemy is Array and (enemy as Array).size() >= 2 and (enemy as Array)[0] is Array and (enemy as Array)[1] is Array \
			and not ((enemy as Array)[0] as Array).is_empty() and not ((enemy as Array)[1] as Array).is_empty():
		seats.append({"side": "b1", "team": "B", "roster": ((enemy as Array)[0] as Array).duplicate()})
		seats.append({"side": "b2", "team": "B", "roster": ((enemy as Array)[1] as Array).duplicate()})
	else:
		issues.append("stage %s has no valid coop_enemy_teams" % sid)
	var fallback := String(stage_def.get("tactics_profile", "default"))
	if fallback == "":
		fallback = "default"
	var profiles := {"b1": fallback, "b2": fallback}
	var cp: Variant = stage_def.get("coop_profiles", [])
	if cp is Array:
		for i in mini(2, (cp as Array).size()):
			if String((cp as Array)[i]) != "":
				profiles["b1" if i == 0 else "b2"] = String((cp as Array)[i])
	elif cp != null:
		issues.append("stage %s coop_profiles must be an Array" % sid)
	return {
		"match": {"mode": "2v2", "seats": seats},
		"profiles": profiles,
		"tactics": {"a1": false, "a2": false, "b1": true, "b2": true},
		"issues": issues,
	}


# Applies the tactics settings of a coop_match result: AI trainers on b1 / b2, humans on a1 / a2.
# Unit AI still runs for every unit on the field.
func apply_coop(coop: Dictionary) -> void:
	var tactics: Dictionary = coop.get("tactics", {}) if coop.get("tactics", {}) is Dictionary else {}
	var profiles: Dictionary = coop.get("profiles", {}) if coop.get("profiles", {}) is Dictionary else {}
	for side in sides:
		set_tactics(side, bool(tactics.get(side, false)), String(profiles.get(side, "default")))


# 64-bit seed: first 8 bytes of SHA-256("creature-arena/rng/v1|" + label + "|" + seed as 8 little-endian bytes).
static func derive_seed(seed_value: int, label: String) -> int:
	var buf := PackedByteArray()
	buf.append_array(("creature-arena/rng/v1|%s|" % label).to_utf8_buffer())
	var tail := PackedByteArray()
	tail.resize(8)
	tail.encode_s64(0, seed_value)
	buf.append_array(tail)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(buf)
	var digest := ctx.finish()
	return digest.decode_s64(0)


# Read-only fingerprint used to verify local co-op matches: public and hidden state that affects the result, encoded
# bit for bit, first 16 hex digits of its SHA-256. The same constructor arguments and inputs must give the same
# value on every platform.
func state_hash() -> String:
	var parts: Array = [tick, is_over, winner, terrain, terrain_time_left, rng.state, _barrel_timer]
	for side in draw_rng:
		parts.append((draw_rng[side] as RandomNumberGenerator).state)
	for side in sides:
		var st: Dictionary = get_side_state(side)
		parts.append([side, st, get_hand(side), String(partner.get(side, "")), support.get(side, {})])
	for uid in units:
		var u = units[uid]
		parts.append([u.id, u.hp, u.max_hp, u.state, u.position, u.velocity, u.facing, u.target_id, u.current_move_id,
			u.action_time_left, u.action_cooldown, u.move_cooldowns, u.shield_time_left, u.signature_charge,
			u.signature_cooldown, u.evolution_stage, u.partner_time_left, u.status_view(), u.status_immune, u.identity_state])
	for p in projectiles:
		parts.append([p["id"], p["position"], p["velocity"], p["travel_left"], p.get("weight", 1),
			p.get("age", 0.0), p.get("bounces", 0), p.get("damage_scale", 1.0), p["owner_id"], p.get("deflected", false)])
		if p.has("pierced_units"):
			parts.append(p["pierced_units"])
		if p.has("crosswind_fields"):
			parts.append(p["crosswind_fields"])
		if p.has("chime_beat"):
			parts.append(p["chime_beat"])
		if p.has("return_pass"):
			parts.append(p["return_pass"])
	parts.append([telegraphs, barrels, bubble_bursts, ultimate_effects, field_zones, battle_clashes])
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(var_to_bytes(parts))
	return ctx.finish().hex_encode().substr(0, 16)


# ---------------------------------------------------------------- decider support

# Builds this side's guest units and support pool from match seat `guests` (at most 3 creature ids, unknown skipped).
func _setup_guests(p_match: Dictionary) -> void:
	var seats: Variant = p_match.get("seats", [])
	if not seats is Array:
		return
	var pb: Dictionary = config.section("resources").get("pokeballs", {})
	for seat in seats:
		if not seat is Dictionary or not sides.has(String((seat as Dictionary).get("side", ""))):
			continue
		var side := String(seat["side"])
		var raw: Variant = (seat as Dictionary).get("guests", [])
		if not raw is Array or (raw as Array).is_empty():
			continue
		var ids: Array[String] = []
		for creature_id in raw:
			var cid := String(creature_id)
			if ids.size() >= 3 or config.creature(cid).is_empty():
				continue
			var u := BattleUnit.new()
			u.setup("%s_g%d" % [side, ids.size()], side, 100 + ids.size(), cid, config.creature(cid), _scale_defaults())
			u.team = team_of(side)
			u.facing = _forward(side)
			u.position = arena.clamp_unit(arena.spawn_point(side), u.radius)
			units[u.id] = u
			_prev_positions[u.id] = u.position
			ids.append(u.id)
		if not ids.is_empty():
			guests[side] = ids
			support[side] = {"pokeballs": int(pb.get("start", 0)), "progress": 0.0}


func is_guest(unit_id: String) -> bool:
	for side in guests:
		if (guests[side] as Array).has(unit_id):
			return true
	return false


func _tick_support() -> void:
	var pb: Dictionary = config.section("resources").get("pokeballs", {})
	var max_balls := int(pb.get("max", 0))
	var interval := float(pb.get("natural_interval", 0.0))
	for side in support:
		var st: Dictionary = support[side]
		if int(st["pokeballs"]) >= max_balls or interval <= 0.0:
			st["progress"] = 0.0
			continue
		st["progress"] = float(st["progress"]) + tick_delta / interval
		if float(st["progress"]) >= 1.0 - TIME_EPSILON:
			st["progress"] = maxf(0.0, float(st["progress"]) - 1.0)
			st["pokeballs"] = int(st["pokeballs"]) + 1
			_emit("support_pokeballs_changed", {"side": side, "pokeballs": int(st["pokeballs"])})


# Whether support can act now. kind is "shield" (shields this side's active unit) or "partner" (calls in a guest);
# cost and duration match the card of the same name. Returns {ok, reason}; reasons are checked in this order:
# no_support / battle_over / bad_kind / no_target / not_guest / partner_active / fainted / on_field / cooldown /
# insufficient_pokeballs
func can_support(side: String, kind: String, unit_id: String = "") -> Dictionary:
	if not support.has(side):
		return {"ok": false, "reason": "no_support"}
	if is_over:
		return {"ok": false, "reason": "battle_over"}
	if kind != "shield" and kind != "partner":
		return {"ok": false, "reason": "bad_kind"}
	var act = get_active_unit(side)
	if act == null or not act.is_alive() or not act.is_on_field():
		return {"ok": false, "reason": "no_target"}
	if kind == "partner":
		if not (guests.get(side, []) as Array).has(unit_id):
			return {"ok": false, "reason": "not_guest"}
		if String(partner.get(side, "")) != "":
			return {"ok": false, "reason": "partner_active"}
		var g = units[unit_id]
		if not g.is_alive():
			return {"ok": false, "reason": "fainted"}
		if g.state != "benched" or unit_id == String(active.get(side, "")):
			return {"ok": false, "reason": "on_field"}
		if g.partner_cooldown > 0.0:
			return {"ok": false, "reason": "cooldown"}
	if int(support[side]["pokeballs"]) < int(config.card(kind).get("cost", 0)):
		return {"ok": false, "reason": "insufficient_pokeballs"}
	return {"ok": true, "reason": ""}


# Uses support. Called on the same tick by the server replay and the client, so it must be deterministic. When it
# cannot act it changes nothing and emits support_failed.
func play_support(side: String, kind: String, unit_id: String = "") -> bool:
	var check := can_support(side, kind, unit_id)
	if not bool(check["ok"]):
		_emit("support_failed", {"side": side, "kind": kind, "unit_id": unit_id, "reason": String(check["reason"])})
		return false
	var def: Dictionary = config.card(kind)
	support[side]["pokeballs"] = int(support[side]["pokeballs"]) - int(def.get("cost", 0))
	_emit("support_used", {"side": side, "kind": kind, "unit_id": unit_id, "pokeballs": int(support[side]["pokeballs"])})
	if kind == "shield":
		apply_shield(get_active_unit(side), float(def.get("duration", 0.0)), float(def.get("damage_reduction", 0.0)))
	else:
		summon_partner(side, unit_id, float(def.get("duration", 0.0)))
	return true


# ---------------------------------------------------------------- time

func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	_accumulator += delta
	var steps := 0
	while _accumulator >= tick_delta and steps < MAX_CATCHUP_STEPS:
		step()
		_accumulator -= tick_delta
		steps += 1
	if _accumulator >= tick_delta:
		# Catch-up limit reached: drop the backlog.
		_accumulator = 0.0


func step() -> void:
	if is_over:
		return
	tick += 1
	elapsed += tick_delta
	if story != null and story.frozen():
		# The opponent is leaving the stage: freeze the field and advance only the story.
		story.tick(self)
		_update_velocities()
		return
	_tick_terrain()
	UltimatePatterns.tick(self)
	_tick_shields()
	_tick_statuses()
	_update_battle_clashes()
	_tick_partners()
	_tick_support()
	rules.tick(self, tick_delta)
	identity.tick(self, tick_delta)
	for side in sides:
		if bool(_tactics_enabled.get(side, false)) and not is_over:
			_tactics[side].update(self, tick_delta)
	for u in all_on_field_units():
		_tick_appearance(u)
		var stationary: bool = training_mode and training_opponent == TrainingOpponent.STATIONARY and u.side == "opponent"
		if u.is_on_field() and not is_over and (u.state == "entering" or not stationary) \
				and not is_held_by_toss(u.id):
			_unit_ai.update(self, u, tick_delta)
	_separate_units()
	for u in all_on_field_units():
		MoveFollowups.tick(self, u)
	_tick_bubble_bursts()
	_update_projectiles()
	_update_telegraphs()
	if not training_mode:
		_update_barrels()
	_apply_terrain_heal()
	if gym != null:
		gym.tick(self)
	_update_velocities()
	if story != null:
		story.tick(self)
	_check_end()


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


# ---------------------------------------------------------------- queries

func get_active_unit(side: String):
	var uid: String = String(active.get(side, ""))
	if uid == "":
		return null
	return units.get(uid)


func get_partner_unit(side: String):
	var uid: String = String(partner.get(side, ""))
	if uid == "":
		return null
	return units.get(uid)


# This side's units on the field: the active unit, then its partner.
func get_on_field_units(side: String) -> Array:
	var out: Array = []
	var a = get_active_unit(side)
	if a != null and a.is_on_field():
		out.append(a)
	var p = get_partner_unit(side)
	if p != null and p.is_on_field():
		out.append(p)
	return out


# Every unit on the field in `sides` order; within a side the active unit comes before the partner.
func all_on_field_units() -> Array:
	var out: Array = []
	for side in sides:
		out.append_array(get_on_field_units(side))
	return out


# On-field units of all enemy sides, in `sides` order.
func enemy_on_field_units(side: String) -> Array:
	var out: Array = []
	for s in enemy_sides(side):
		out.append_array(get_on_field_units(s))
	return out


# On-field units of the same team: this side first, then teammates in `sides` order.
func allied_on_field_units(side: String) -> Array:
	var out: Array = get_on_field_units(side)
	for s in teammates(side):
		out.append_array(get_on_field_units(s))
	return out


# Enemy units on the field that can be attacked, i.e. not under entry protection.
func targetable_enemies(side: String) -> Array:
	var out: Array = []
	for u in enemy_on_field_units(side):
		if u.is_targetable():
			out.append(u)
	return out


# The enemy that tactics AI reasons about. 1v1: the opponent's active unit (may be null); team modes: the nearest
# living enemy active unit on the field.
func primary_enemy(side: String, from: Vector2):
	if not is_team_mode():
		return get_active_unit(other_side(side))
	var best = null
	for s in enemy_sides(side):
		var e = get_active_unit(s)
		if e == null or not e.is_alive() or not e.is_on_field():
			continue
		if best == null or from.distance_to(e.position) < from.distance_to(best.position):
			best = e
	return best


# ---------------------------------------------------------------- sides and teams

func team_of(side: String) -> String:
	return String(side_teams.get(side, ""))


# Other sides on the same team.
func teammates(side: String) -> Array:
	var out: Array = []
	var team := team_of(side)
	for s in sides:
		if s != side and team != "" and team_of(s) == team:
			out.append(s)
	return out


# Sides of the enemy team.
func enemy_sides(side: String) -> Array:
	var out: Array = []
	var team := team_of(side)
	for s in sides:
		if team_of(s) != "" and team_of(s) != team:
			out.append(s)
	return out


func team_sides(team: String) -> Array:
	var out: Array = []
	for s in sides:
		if team_of(s) == team:
			out.append(s)
	return out


func same_team(a: String, b: String) -> bool:
	var ta := team_of(a)
	return ta != "" and ta == team_of(b)


# Id of the team's current partner (at most one per team), or "".
func partner_of_team(team: String) -> String:
	for s in team_sides(team):
		var pid := String(partner.get(s, ""))
		if pid != "":
			return pid
	return ""


func team_has_alive(team: String) -> bool:
	for s in team_sides(team):
		if side_has_alive(s):
			return true
	return false


# Forward direction: team A is at the bottom of the screen and faces up, team B faces down.
func _forward(side: String) -> Vector2:
	return Vector2.UP if team_of(side) == "A" else Vector2.DOWN


# Units that can be swapped in: living and benched, in roster order. A partner is on the field, so it does not count.
func get_bench_units(side: String) -> Array:
	var out: Array = []
	var roster: Array = teams.get(side, [])
	for uid in roster:
		if uid == String(active.get(side, "")):
			continue
		var u = units.get(uid)
		if u != null and u.state == "benched" and u.is_alive():
			out.append(u)
	return out


# Ids a partner card may target: this side's living benched units off recall cooldown. Empty while the team has a partner.
func get_partner_targets(side: String) -> Array:
	var out: Array = []
	if partner_of_team(team_of(side)) != "":
		return out
	for u in get_bench_units(side):
		if u.partner_cooldown <= TIME_EPSILON:
			out.append(u.id)
	return out


# 1v1: the other side. Team modes: the facing enemy side (a1-b1, a2-b2), for callers such as the HUD that need one
# opponent.
func other_side(side: String) -> String:
	if is_team_mode():
		match side:
			"a1":
				return "b1"
			"a2":
				# 2v1 has a single enemy side.
				return "b2" if sides.has("b2") else "b1"
			"b1":
				return "a1"
			"b2":
				return "a2"
	return "opponent" if side == "player" else "player"


func _terrain_attack_multiplier(attacker, move_type: String) -> float:
	if attacker == null or not attacker.has_type(move_type):
		return 1.0
	return config.terrain_type_multiplier(terrain, move_type) * UltimatePatterns.attack_mult(self, attacker, move_type)


func terrain_speed_multiplier() -> float:
	return float(config.terrain(terrain).get("speed_multiplier", 1.0))


# Unit id an untargeted swap would bring in (HUD preview), or "".
func get_swap_target(side: String) -> String:
	return pick_swap_target(side, "")


func side_has_alive(side: String) -> bool:
	for uid in teams.get(side, []):
		var u = units.get(uid)
		if u != null and u.is_alive():
			return true
	return false


func find_barrel(barrel_id: String) -> Dictionary:
	for b in barrels:
		if String(b["id"]) == barrel_id:
			return b
	return {}


# Turns tactics AI on or off without changing its profile.
func set_tactics_enabled(side: String, enabled: bool) -> void:
	if sides.has(side):
		_tactics_enabled[side] = enabled


# Turns tactics AI on or off and picks its play profile (an id in config.tactics_profiles; unknown ids warn and use
# "default").
func set_tactics(side: String, enabled: bool, profile_id: String = "default") -> void:
	if not sides.has(side):
		push_error("BattleSim.set_tactics: unknown side '%s'" % side)
		return
	var pid := profile_id
	if pid != "default" and not config.section("tactics_profiles").has(pid):
		push_warning("BattleSim.set_tactics: unknown tactics profile '%s', using default" % pid)
		pid = "default"
	_tactics_enabled[side] = enabled
	_tactics_profile[side] = pid
	_tactics[side].set_profile(config, pid)


func is_tactics_enabled(side: String) -> bool:
	return bool(_tactics_enabled.get(side, false))


func tactics_profile(side: String) -> String:
	return String(_tactics_profile.get(side, "default"))


# ---------------------------------------------------------------- statuses and effective stats
# Status definition (config.statuses.<id>):
# stat (attack / defense / speed / crit_stage) + mult (per stack) or stage_delta (stat stages per stack),
# duration (used when the move gives none), max_stacks (default 1),
# refresh (refresh_duration by default | add_stack | ignore), clear_on (default ["swap", "faint"]; faint always clears),
# control (paralysis | sleep | stun), priority (which control wins, as only one can be active),
# dot_pct / heal_pct (fraction of max HP per second, per stack), protect (blocks direct damage and enemy statuses),
# immune_tag + immune_duration (immunity window after it ends, is woken or is replaced), crit_immune, taunt,
# immune_types (units with one of these types cannot receive it, e.g. leech seed on grass).
# The older keys attack_mult / defense_mult / speed_mult / damage_taken_mult / heal_pct_per_second /
# damage_pct_per_second still work.

# key is attack_mult / defense_mult / speed_mult / damage_taken_mult.
func status_mult(u, key: String) -> float:
	match key:
		"attack_mult":
			return stat_mult(u, "attack")
		"defense_mult":
			return stat_mult(u, "defense")
		"speed_mult":
			return stat_mult(u, "speed")
	var m := 1.0
	for sid in u.statuses:
		if float(u.statuses[sid]) > TIME_EPSILON:
			var def: Dictionary = config.status_def(String(sid))
			if def.has(key):
				m *= pow(float(def[key]), u.stacks_of(String(sid)))
	return m


# Combined status multiplier of attack / defense / speed: older keys x mult^stacks x stat stages (sum clamped to
# +-stat_stage_max).
func stat_mult(u, stat: String) -> float:
	var m := 1.0
	var stage := 0
	var legacy: String = String(LEGACY_STAT_KEYS.get(stat, ""))
	for sid in u.statuses:
		if float(u.statuses[sid]) <= TIME_EPSILON:
			continue
		var def: Dictionary = config.status_def(String(sid))
		var n: int = u.stacks_of(String(sid))
		if legacy != "" and def.has(legacy):
			m *= pow(float(def[legacy]), n)
		if String(def.get("stat", "")) == stat:
			if def.has("mult"):
				m *= pow(float(def["mult"]), n)
			stage += int(def.get("stage_delta", 0)) * n
	if stage != 0:
		m *= stage_multiplier(stat, stage)
	return m


# Stat stage -> multiplier: +n gives 1 + step x n, -n gives 1 / (1 + step x n); step is per stat.
func stage_multiplier(stat: String, stage: int) -> float:
	var cap := maxi(0, config.get_int("combat", "stat_stage_max", 6))
	var st := clampi(stage, -cap, cap)
	var steps: Variant = config.section("combat").get("stat_stage_step", 0.5)
	var step := 0.5
	if steps is Dictionary:
		step = float((steps as Dictionary).get(stat, 0.5))
	elif typeof(steps) == TYPE_FLOAT or typeof(steps) == TYPE_INT:
		step = float(steps)
	if st >= 0:
		return 1.0 + step * float(st)
	return 1.0 / (1.0 + step * float(-st))


func effective_attack(u) -> float:
	return float(u.attack) * stat_mult(u, "attack")


func effective_defense(u) -> float:
	return maxf(0.01, float(u.defense) * stat_mult(u, "defense"))


func _move_offense(u, move: Dictionary) -> float:
	return effective_defense(u) if String(move.get("damage_stat", "")) == "defense" else effective_attack(u)


# Movement speed: base x status x terrain.
func effective_speed(u) -> float:
	return u.speed * config.get_float("sim", "movement_speed_multiplier", 1.0) * stat_mult(u, "speed") * terrain_speed_multiplier() * UltimatePatterns.speed_mult(self, u)


func field_target_penalty(u, reacquiring: bool) -> float:
	return UltimatePatterns.target_penalty(self, u, reacquiring)


func is_taunting(u) -> bool:
	return _has_flag(u, "taunt")


# Under a protect status: immune to direct damage and new enemy statuses.
func is_protected(u) -> bool:
	return _has_flag(u, "protect")


func crit_immune(u) -> bool:
	return _has_flag(u, "crit_immune")


func _has_flag(u, key: String) -> bool:
	for sid in u.statuses:
		if float(u.statuses[sid]) > TIME_EPSILON and bool(config.status_def(String(sid)).get(key, false)):
			return true
	return false


# Id of the current control status (at most one at a time), or "".
func control_status(u) -> String:
	for sid in u.statuses:
		if float(u.statuses[sid]) > TIME_EPSILON and String(config.status_def(String(sid)).get("control", "")) != "":
			return String(sid)
	return ""


func control_kind(u) -> String:
	var sid := control_status(u)
	return "" if sid == "" else String(config.status_def(sid).get("control", ""))


# Cannot act: asleep, stunned or in a paralysis stop. A signature that is already channelling is not affected.
func is_incapacitated(u) -> bool:
	var k := control_kind(u)
	return k == "sleep" or k == "stun" or u.control_stop_left > TIME_EPSILON


# Sum of crit_stage stage_delta x stacks over all statuses, not clamped.
func crit_stage(u) -> int:
	var stage := 0
	for sid in u.statuses:
		if float(u.statuses[sid]) <= TIME_EPSILON:
			continue
		var def: Dictionary = config.status_def(String(sid))
		if String(def.get("stat", "")) == "crit_stage":
			stage += int(def.get("stage_delta", 0)) * u.stacks_of(String(sid))
	return stage


# Crit chance of this hit: combat.crit.stage_rates[stage], where stage = attacker's crit stage + the move's
# crit_stage, clamped to 0..max_stage. Zero against crit-immune targets, and always zero without combat.crit, in which
# case no random number is consumed.
func crit_rate(attacker, target, move_id: String) -> float:
	var crit: Dictionary = config.section("combat").get("crit", {}) if config.section("combat").get("crit", {}) is Dictionary else {}
	if crit.is_empty() or attacker == null:
		return 0.0
	if target != null and crit_immune(target):
		return 0.0
	var max_stage := maxi(0, int(crit.get("max_stage", 3)))
	var stage := clampi(crit_stage(attacker) + int(config.move(move_id).get("crit_stage", 0)), 0, max_stage)
	var rates: Variant = crit.get("stage_rates", [])
	if rates is Array and not (rates as Array).is_empty():
		return clampf(float((rates as Array)[mini(stage, (rates as Array).size() - 1)]), 0.0, 1.0)
	return clampf(float(crit.get("base_rate", 0.0)), 0.0, 1.0)


# Type immunity, or mist protection, which only blocks new negative stat stages.
func status_application_immune(u, status_id: String) -> bool:
	if u == null:
		return false
	var def: Dictionary = config.status_def(status_id)
	if u.has_status("mist_ward") and int(def.get("stage_delta", 0)) < 0:
		return true
	# A malformed (non-array) value counts as no immunity rather than failing mid-battle.
	var raw: Variant = def.get("immune_types", [])
	if not raw is Array:
		return false
	var types: Array = raw
	return types.has(u.type) or (u.secondary_type != "" and types.has(u.secondary_type))


# Applies a status and returns whether it took effect. duration <= 0 uses the definition's duration; control
# statuses are capped at combat.control_max_duration.
# Rejected when: undefined; the unit is type-immune (moves also emit status_no_effect); the unit has fainted; it is in
# the immunity window of the same immune_tag; it is protected and the source is an enemy; another control of equal or
# higher priority is active; or refresh=ignore and it already has the status.
# refresh_duration resets the time and keeps stacks (status_applied); add_stack adds one up to the cap, then only
# refreshes the time (status_stacks_changed when the count changes). Sleep and stun interrupt a windup but not a
# signature that is already channelling.
func apply_status(u, status_id: String, duration: float, source_id: String, move_id: String = "") -> bool:
	if u == null or not u.is_alive() or status_id == "":
		return false
	var def: Dictionary = config.status_def(status_id)
	if def.is_empty():
		return false
	if status_application_immune(u, status_id):
		# Announce "no effect" only when the status is the move's main effect. Side effects of damaging moves,
		# ultimate pulses, identity pseudo-moves (kind identity, including area pulses) and applications without a move_id
		# stay silent, otherwise every hit would spam the message. This check comes before protection, so a protected but
		# immune target still reports it. The AI also skips immune targets (unit_ai._status_useful).
		if _status_is_main_effect(move_id):
			_emit("status_no_effect", {"unit_id": u.id, "side": u.side, "status": status_id, "source_id": source_id, "move_id": move_id})
		return false
	var dur := duration if duration > TIME_EPSILON else float(def.get("duration", 0.0))
	dur *= UltimatePatterns.status_duration_mult(self, u, status_id)
	if dur <= TIME_EPSILON:
		return false
	var control := String(def.get("control", ""))
	if control != "":
		dur = minf(dur, maxf(0.1, config.get_float("combat", "control_max_duration", 4.0)))
	# Untargetable statuses are capped by the identity limit untargetable_max.
	if bool(def.get("untargetable", false)):
		dur = minf(dur, identity.lim(self, "untargetable_max"))
	var src = units.get(source_id)
	if src != null and not same_team(src.side, u.side) and is_protected(u):
		return false
	var tag := String(def.get("immune_tag", ""))
	if tag != "" and float(u.status_immune.get(tag, 0.0)) > TIME_EPSILON:
		return false
	if control != "":
		var cur := control_status(u)
		if cur != "" and cur != status_id:
			if int(config.status_def(cur).get("priority", 0)) >= int(def.get("priority", 0)):
				return false
			remove_status(u, cur, "replaced")
	var max_stacks := maxi(1, int(def.get("max_stacks", 1)))
	var refresh := String(def.get("refresh", "refresh_duration"))
	if u.has_status(status_id):
		var n: int = u.stacks_of(status_id)
		# Never extend an active control status; alternating hits could otherwise lock a unit forever and bypass
		# control_max_duration and the immunity window.
		if refresh == "ignore" or control != "":
			return false
		# A refresh may lengthen the time but never shorten it.
		u.statuses[status_id] = maxf(dur, float(u.statuses[status_id]))
		u.status_sources[status_id] = _status_source(src, source_id, move_id)
		if refresh == "add_stack" and n < max_stacks:
			u.status_stacks[status_id] = n + 1
			_emit("status_stacks_changed", {"unit_id": u.id, "side": u.side, "status": status_id, "stacks": n + 1,
				"duration": float(u.statuses[status_id]), "source_id": source_id, "move_id": move_id})
			identity.on_status_applied(self, src, u, status_id, move_id)
			return true
		_emit("status_applied", {"unit_id": u.id, "side": u.side, "status": status_id, "duration": float(u.statuses[status_id]),
			"source_id": source_id, "stacks": n, "move_id": move_id, "refreshed": true})
		identity.on_status_applied(self, src, u, status_id, move_id)
		return true
	u.statuses[status_id] = dur
	u.status_stacks[status_id] = 1
	u.status_sources[status_id] = _status_source(src, source_id, move_id)
	u.status_carry[status_id] = 0.0
	if status_id == "rooted":
		cancel_dash(u)
		if String(u.identity_state.get("motion", {}).get("kind", "")) == "self_dash":
			u.identity_state["motion"] = {}
	if control == "paralysis":
		u.para_check_left = maxf(0.1, float(def.get("check_interval", 1.0)))
	_emit("status_applied", {"unit_id": u.id, "side": u.side, "status": status_id, "duration": dur, "source_id": source_id, "stacks": 1, "move_id": move_id})
	if control == "sleep" or control == "stun":
		_interrupt(u)
	# Fires the source's status_applied identity rules. Statuses applied by rules do not fire them again (identity._depth).
	identity.on_status_applied(self, src, u, status_id, move_id)
	return true


# Whether applying the status is the move's main effect: kind status, or power <= 0, excluding identity pseudo-moves.
func _status_is_main_effect(move_id: String) -> bool:
	if move_id == "":
		return false
	var mv: Dictionary = config.move(move_id)
	if mv.is_empty():
		return false
	var kind := String(mv.get("kind", ""))
	if kind == "identity":
		return false
	return kind == "status" or float(mv.get("power", 0.0)) <= 0.0


# Source record of a status. by_partner is fixed when applied because the effect can outlast the partner: damage
# over time from a partner is scaled by cards.partner.attack_mult, healing over time by support_mult and draw progress
# by draw_progress_mult.
func _status_source(src, source_id: String, move_id: String) -> Dictionary:
	return {"source_id": source_id, "move_id": move_id, "by_partner": src != null and bool(src.is_partner)}


# Cancels a windup or dash without resolving it. A channelling signature and field entry are not affected.
func _interrupt(u) -> void:
	_cancel_unit_telegraphs(u, "interrupted", false)
	if u.state != "attacking":
		return
	u.current_move_id = ""
	u.action_time_left = 0.0
	_unit_ai.interrupt(u)
	set_unit_state(u, "idle", u.target_id)


# Removes a status and emits status_expired (reason: expired / woke / replaced / swap / faint). Ending naturally,
# being woken or being replaced opens the immune_tag window (immune_duration; control statuses default to
# combat.control_immune_seconds).
func remove_status(u, status_id: String, reason: String) -> void:
	if not u.statuses.has(status_id):
		return
	var def: Dictionary = config.status_def(status_id)
	var old_move: String = str(u.status_sources.get(status_id, {}).get("move_id", ""))
	u.statuses.erase(status_id)
	u.status_sources.erase(status_id)
	u.status_carry.erase(status_id)
	u.status_stacks.erase(status_id)
	if String(def.get("control", "")) == "paralysis":
		u.control_stop_left = 0.0
	_emit("status_expired", {"unit_id": u.id, "side": u.side, "status": status_id, "reason": reason, "move_id": old_move})
	var tag := String(def.get("immune_tag", ""))
	if tag != "" and (reason == "expired" or reason == "woke" or reason == "replaced"):
		var fallback: float = config.get_float("combat", "control_immune_seconds", 3.0) if String(def.get("control", "")) != "" else 0.0
		var secs := float(def.get("immune_duration", fallback))
		if secs > TIME_EPSILON:
			u.status_immune[tag] = secs


# Control cleanse also releases movement-only roots. Rooted units can still
# attack, so rooted intentionally remains separate from control_status().
func clear_crowd_control(u, reason: String) -> bool:
	var cleared := false
	var control := control_status(u)
	if control != "":
		remove_status(u, control, reason)
		cleared = true
	if u.has_status("rooted"):
		remove_status(u, "rooted", reason)
		cleared = true
	return cleared


func clear_positive_stages(target) -> bool:
	var cleared := false
	for status_id in target.statuses.keys():
		var definition: Dictionary = config.status_def(str(status_id))
		if not str(definition.get("stat", "")).is_empty() and int(definition.get("stage_delta", 0)) > 0:
			remove_status(target, str(status_id), "haze")
			cleared = true
	return cleared


# Clears statuses when a unit leaves or faints, one status_expired each. "swap" (also a partner leaving) only
# removes statuses whose clear_on contains swap; "faint" removes everything, including immunity windows.
func clear_statuses(u, reason: String = "faint") -> void:
	for sid in u.statuses.keys():
		var clear_on: Variant = config.status_def(String(sid)).get("clear_on", DEFAULT_CLEAR_ON)
		if reason == "faint" or not clear_on is Array or (clear_on as Array).has(reason):
			remove_status(u, String(sid), reason)
	if reason == "faint":
		u.status_immune.clear()
	u.control_stop_left = 0.0


# Settles per-second effects (x stacks) in whole HP, then counts down; expiry emits status_expired and opens the
# immunity window. Every check_interval, paralysis rolls sim.rng for a short stop (stop_chance -> stop_seconds).
# Immunity windows and stops only count down while the unit is on the field.
func _tick_statuses() -> void:
	for u in all_on_field_units():
		if not u.status_immune.is_empty():
			for tag in u.status_immune.keys():
				var rest: float = float(u.status_immune[tag]) - tick_delta
				if rest <= TIME_EPSILON:
					u.status_immune.erase(tag)
				else:
					u.status_immune[tag] = rest
		if u.control_stop_left > 0.0:
			var stop_rest: float = u.control_stop_left - tick_delta
			u.control_stop_left = stop_rest if stop_rest > TIME_EPSILON else 0.0
		if u.statuses.is_empty() or not u.is_alive():
			continue
		for sid in u.statuses.keys():
			var status_id := String(sid)
			if not u.statuses.has(status_id):
				continue
			var def: Dictionary = config.status_def(status_id)
			var src: Dictionary = u.status_sources.get(status_id, {})
			var n: int = u.stacks_of(status_id)
			var by_partner := bool(src.get("by_partner", false))
			var heal_pct: float = float(def.get("heal_pct_per_second", def.get("heal_pct", 0.0))) * float(n)
			var dmg_pct: float = float(def.get("damage_pct_per_second", def.get("dot_pct", 0.0))) * float(n)
			if by_partner:
				heal_pct *= partner_mult("support_mult")
				dmg_pct *= partner_mult("attack_mult")
			if heal_pct > 0.0 or dmg_pct > 0.0:
				var carry: float = float(u.status_carry.get(status_id, 0.0)) + float(u.max_hp) * (heal_pct + dmg_pct) * tick_delta
				var amount := int(floor(carry))
				u.status_carry[status_id] = carry - float(amount)
				if amount >= 1 and u.is_alive():
					if heal_pct > 0.0:
						heal_unit(u, amount, String(src.get("source_id", "")), String(src.get("move_id", "")), true)
					else:
						var dealt := _status_damage(u, status_id, amount, String(src.get("source_id", "")), by_partner)
						if dealt > 0 and bool(def.get("drain_to_source", false)):
							var seed_owner = units.get(String(src.get("source_id", "")))
							if seed_owner != null:
								var beneficiary = get_active_unit(seed_owner.side)
								if beneficiary != null and beneficiary.is_on_field():
									heal_unit(beneficiary, dealt, seed_owner.id, String(src.get("move_id", "")), true)
			if String(def.get("control", "")) == "paralysis":
				u.para_check_left -= tick_delta
				if u.para_check_left <= TIME_EPSILON:
					u.para_check_left += maxf(0.1, float(def.get("check_interval", 1.0)))
					if rng.randf() < float(def.get("stop_chance", 0.0)):
						u.control_stop_left = maxf(u.control_stop_left, float(def.get("stop_seconds", 0.0)))
			if not u.statuses.has(status_id):
				continue
			var left: float = float(u.statuses.get(status_id, 0.0)) - tick_delta
			if left <= TIME_EPSILON:
				remove_status(u, status_id, "expired")
			else:
				u.statuses[status_id] = left
	_process_faints()


func is_held_by_toss(unit_id: String) -> bool:
	return UltimatePatterns.toss_for_unit(self, unit_id).get("grabbed_id", "") == unit_id


func training_actions_disabled(u) -> bool:
	return training_mode and training_opponent != TrainingOpponent.FIGHT and u.side == "opponent"


# Training preserves damage values for hit feedback, status effects and triggers.
func take_damage_hp(u, amount: int) -> int:
	if story != null:
		amount = story.limit(self, u, amount)
	var damage := clampi(amount, 0, u.hp)
	if not training_mode:
		u.hp -= damage
	return damage


# Damage over time such as burn. Its damage event has an empty move_id, a status field and critical = false. The
# source still gains draw progress (scaled by draw_progress_mult for a partner, as recorded when applied).
# Protection does not block it and it does not wake a sleeper.
func _status_damage(u, status_id: String, amount: int, source_id: String, by_partner: bool = false) -> int:
	if is_over or not u.is_targetable():
		return 0
	amount = take_damage_hp(u, amount)
	if amount <= 0:
		return 0
	_emit("damage", {
		"source_id": source_id,
		"target_id": u.id,
		"move_id": "",
		"amount": amount,
		"hp": u.hp,
		"max_hp": u.max_hp,
		"effectiveness": 1.0,
		"terrain_multiplier": 1.0,
		"shielded": false,
		"critical": false,
		"by_partner": by_partner,
		"status": status_id,
		"periodic": true,
	})
	var src = units.get(source_id)
	rules.on_damage(self, src, u, amount, "", by_partner)
	return amount


# Healing from moves, terrain or regen. Capped at max_hp; emits nothing when 0 HP is restored.
func heal_unit(u, amount: int, source_id: String, move_id: String, periodic: bool = false) -> int:
	if u == null or not u.is_alive() or u.has_status("heal_block"):
		return 0
	amount = mini(amount, u.max_hp - u.hp)
	if amount <= 0:
		return 0
	u.hp += amount
	var fields := {"unit_id": u.id, "amount": amount, "hp": u.hp, "max_hp": u.max_hp, "source_id": source_id, "move_id": move_id}
	if periodic:
		fields["periodic"] = true
	_emit("heal", fields)
	return amount


# ---------------------------------------------------------------- hand (rules live in card_rules)

func get_side_state(side: String) -> Dictionary:
	var st: Dictionary = rules.get_side_state(side)
	st["partner_unit_id"] = String(partner.get(side, ""))
	return st


func get_hand(side: String) -> Array:
	return rules.get_hand(side)


func get_card_cost(card_id: String, side: String) -> int:
	return rules.get_card_cost(self, card_id, side)


func can_play_card(side: String, card_id: String, target: Dictionary = {}) -> Dictionary:
	return rules.can_play(self, side, card_id, target)


# Spends pokeballs and takes effect only if valid; otherwise emits card_rejected and changes nothing.
func play_card(side: String, card_id: String, target: Dictionary = {}) -> bool:
	return rules.play(self, side, card_id, target)


# A signature played by the unit AI: same checks and resolution as a manual play, but card_played.auto = true and a
# failure emits nothing.
func play_card_auto(side: String, card_id: String, target: Dictionary) -> bool:
	return rules.play(self, side, card_id, target, true)


# Targets of a card, for HUD labels such as "swap in: <name>". card_id is a hand instance id or a card definition id.
# Each entry is {unit_id, creature_id, stage, name_key, ok, reason}. swap / partner list this side's roster except the
# active unit (fainted ones with reason "fainted"); evolve gives the active unit plus next_stage / max_stage /
# next_name_key; shield gives the active unit; signature gives its owner plus move_id.
# ok / reason match can_play_card for that target, so an id not in hand gives card_not_in_hand for every target.
# preview = true assumes the card is held.
func card_targets(side: String, card_id: String, preview: bool = false) -> Array:
	return rules.card_targets(self, side, card_id, preview)


# ---------------------------------------------------------------- card effects (called by card_rules)

# Empty arg: the first living benched unit after the active one in roster order. A unit id: must be a living benched
# unit of this side (a partner is not benched). Returns "" if there is none.
func pick_swap_target(side: String, arg: String) -> String:
	var roster: Array = teams.get(side, [])
	var cur_id := String(active.get(side, ""))
	if arg != "":
		if not units.has(arg):
			return ""
		var u = units[arg]
		# Only roster members may be swapped in; the guests of a decider duel are not in `teams`.
		if u.side == side and roster.has(arg) and arg != cur_id and u.state == "benched" and u.is_alive():
			return arg
		return ""
	if roster.is_empty():
		return ""
	var start := roster.find(cur_id) + 1
	for i in roster.size():
		var uid: String = roster[(start + i) % roster.size()]
		if uid == cur_id:
			continue
		var c = units[uid]
		if c.state == "benched" and c.is_alive():
			return uid
	return ""


# Swaps units. The outgoing unit loses its pending signature, shield and swap-cleared statuses, and returns to the
# bench with its HP, stage and signature charge.
func swap_in(side: String, in_id: String, forced: bool) -> void:
	var out_id := String(active.get(side, ""))
	var out_u = units.get(out_id) if out_id != "" else null
	if out_u != null and out_u.is_alive():
		_cancel_unit_telegraphs(out_u, "swapped", true)
		_clear_shield(out_u)
		clear_statuses(out_u, "swap")
		identity.on_leave(self, out_u, "swap")
		out_u.current_move_id = ""
		out_u.action_time_left = 0.0
		out_u.heal_carry = 0.0
		out_u.velocity = Vector2.ZERO
		set_unit_state(out_u, "benched", "")
	if out_id != "":
		_unit_ai.forget(out_id)
	_emit("unit_swapped", {"side": side, "out_id": out_id, "in_id": in_id, "forced": forced})
	_send_in(side, in_id)


# The unit enters at its side's spawn point and is `entering` for enter_delay seconds: it cannot act or be hit.
func _send_in(side: String, unit_id: String) -> void:
	var u = units[unit_id]
	u.last_direct_hit_tick = -1
	active[side] = unit_id
	_unit_ai.forget(unit_id)
	u.is_partner = false
	u.partner_time_left = 0.0
	u.position = _free_spawn_point(u, arena.clamp_unit(arena.spawn_point(side), u.radius))
	_prev_positions[unit_id] = u.position
	u.velocity = Vector2.ZERO
	u.facing = _forward(side)
	u.current_move_id = ""
	u.heal_carry = 0.0
	u.action_time_left = float(config.card("swap").get("enter_delay", 0.0))
	_emit("unit_spawned", {"side": side, "unit_id": unit_id, "creature_id": u.creature_id, "position": u.position, "is_partner": false})
	set_unit_state(u, "entering", "")


# A partner enters beside its side's spawn point and acts on its own after `entering`, for `duration` seconds.
func summon_partner(side: String, unit_id: String, duration: float) -> void:
	var u = units[unit_id]
	u.last_direct_hit_tick = -1
	partner[side] = unit_id
	_unit_ai.forget(unit_id)
	u.is_partner = true
	u.partner_time_left = duration
	u.partner_skill_used = false
	u.partner_cooldown = 0.0
	u.position = _free_spawn_point(u, arena.clamp_unit(arena.partner_spawn_point(side), u.radius))
	_prev_positions[unit_id] = u.position
	u.velocity = Vector2.ZERO
	u.facing = _forward(side)
	u.current_move_id = ""
	u.heal_carry = 0.0
	u.action_time_left = float(config.card("swap").get("enter_delay", 0.0))
	_emit("partner_summoned", {"side": side, "unit_id": unit_id, "duration": duration})
	_emit("unit_spawned", {"side": side, "unit_id": unit_id, "creature_id": u.creature_id, "position": u.position, "is_partner": true})
	set_unit_state(u, "entering", "")
	PartnerSupport.apply(self, u)


# When the spawn point is occupied (a swap can happen after this tick's _separate_units), tries nearby points: sideways,
# then back, then diagonal, in steps of the unit's own radius. Deterministic and uses no random stream. If all are
# taken, keeps the original point and lets the next tick separate the units.
func _free_spawn_point(u, base: Vector2) -> Vector2:
	if _spawn_clear(u, base):
		return base
	var fwd := _forward(u.side)
	var lateral := Vector2(-fwd.y, fwd.x)
	var dirs := [lateral, -lateral, -fwd, (lateral - fwd).normalized(), (-lateral - fwd).normalized(), fwd,
		(lateral + fwd).normalized(), (-lateral + fwd).normalized()]
	for step in range(1, 7):
		for dir in dirs:
			var cand: Vector2 = arena.clamp_unit(base + dir * u.radius * float(step), u.radius)
			if _spawn_clear(u, cand):
				return cand
	return base


func _spawn_clear(u, pos: Vector2) -> bool:
	for o in all_on_field_units():
		if o.id != u.id and o.position.distance_to(pos) < o.radius + u.radius:
			return false
	return true


# A partner leaves. timeout / battle_over: back to benched with its HP, without shield or statuses (timeout also
# starts the recall cooldown). fainted: only ends the partner role. promoted: ends the role, and the caller then makes
# it the active unit.
func return_partner(side: String, reason: String) -> void:
	var pid := String(partner.get(side, ""))
	if pid == "":
		return
	var u = units[pid]
	partner[side] = ""
	u.is_partner = false
	u.partner_time_left = 0.0
	if reason == "fainted" or reason == "promoted":
		_emit("partner_returned", {"side": side, "unit_id": pid, "reason": reason})
		return
	_cancel_unit_telegraphs(u, reason, true)
	_clear_shield(u)
	clear_statuses(u, "swap")
	identity.on_leave(self, u, "swap")
	u.current_move_id = ""
	u.action_time_left = 0.0
	u.heal_carry = 0.0
	u.velocity = Vector2.ZERO
	if reason == "timeout":
		u.partner_cooldown = float(config.card("partner").get("recall_cooldown", 0.0))
	_unit_ai.forget(pid)
	_emit("partner_returned", {"side": side, "unit_id": pid, "reason": reason})
	set_unit_state(u, "benched", "")


func _tick_partners() -> void:
	for side in sides:
		var p = get_partner_unit(side)
		if p == null:
			continue
		p.partner_time_left -= tick_delta
		if p.partner_time_left <= TIME_EPSILON:
			p.partner_time_left = 0.0
			return_partner(side, "timeout")
	for uid in units:
		var u = units[uid]
		if u.partner_cooldown > 0.0 and not u.is_partner:
			var rest: float = u.partner_cooldown - tick_delta
			u.partner_cooldown = rest if rest > TIME_EPSILON else 0.0


# Evolves one stage. Stats are recomputed from the base form and lost HP is kept:
# new_hp = clamp(new_max_hp - (old_max_hp - old_hp), 1, new_max_hp); living units only.
# Shield, statuses and signature cooldown carry over. Moves and body size are replaced (the position is clamped again
# because the radius may grow), and a held signature card becomes the new signature.
func evolve_unit(u) -> void:
	if u.is_final_stage() or not u.is_alive() or u.evolution_lock() > 0:
		return
	var lost: int = u.max_hp - u.hp
	var creature: Dictionary = config.creature(u.creature_id)
	var prev_key: String = u.identity_key
	_cancel_unit_telegraphs(u, "evolved", false)
	u.apply_stage(creature, u.evolution_stage + 1)
	u.hp = clampi(u.max_hp - lost, 1, u.max_hp)
	if u.is_on_field():
		u.position = arena.clamp_unit(u.position, u.radius)
	rules.unlock_signature_card(self, u)
	var entry: Dictionary = BattleUnit.stage_entry(creature, u.evolution_stage)
	_emit("evolved", {
		"side": u.side,
		"unit_id": u.id,
		"stage": u.evolution_stage,
		"max_stage": u.max_evolution_stage,
		"name_key": String(entry.get("name_key", "pokemon.%s.stage%d" % [u.creature_id, u.evolution_stage])),
		"auto_signature_unlocked": u.is_final_stage(),
		"max_hp": u.max_hp,
		"hp": u.hp,
		"visual_scale": u.visual_scale,
		"radius": u.radius,
		"role": u.role,
		"stance": u.stance,
		"move_style": u.move_style,
		"form": u.form_id,
		"identity_key": u.identity_key,
	})
	# Stance and identity follow the new form while the role stays. Counters obey keep_on_evolve, then evolve rules fire.
	identity.on_evolve(self, u, u.creature_id, prev_key)
	_process_faints()


# Shields do not stack: applying one again replaces the remaining time and the reduction.
func apply_shield(u, duration: float, reduction: float, move_id := "") -> void:
	u.shield_time_left = duration
	u.shield_move_id = move_id if duration > TIME_EPSILON else ""
	u.shield_reduction = clampf(reduction, 0.0, 1.0)
	_emit("shield_applied", {"unit_id": u.id, "side": u.side, "duration": duration, "reduction": u.shield_reduction, "move_id": move_id})


func shorten_shield(u, seconds: float) -> bool:
	if not u.has_shield() or seconds <= 0.0:
		return false
	if u.shield_time_left <= seconds:
		_clear_shield(u, true)
	else:
		u.shield_time_left -= seconds
	return true


func _clear_shield(u, broken: bool = false) -> void:
	var move_id: String = u.shield_move_id
	var active: bool = u.has_shield()
	u.shield_time_left = 0.0
	u.shield_move_id = ""
	if active:
		_emit("shield_expired", {"unit_id": u.id, "side": u.side, "broken": broken, "move_id": move_id})


# Terrain comes from moves of kind "field"; by_unit is the caster. A positive max_duration caps the time (used for
# partners, through cards.partner.field_max_duration).
func set_terrain(terrain_id: String, by_side: String, by_unit: String = "", max_duration: float = -1.0) -> void:
	terrain = terrain_id
	terrain_time_left = float(config.terrain(terrain_id).get("duration", 0.0))
	if max_duration > 0.0:
		terrain_time_left = minf(terrain_time_left, max_duration)
	for uid in units:
		units[uid].heal_carry = 0.0
	_emit("terrain_changed", {"terrain": terrain, "duration": terrain_time_left, "by_side": by_side, "by_unit": by_unit})


# Plays a signature. The warned area is fixed now from the target point, and the caster starts channelling, which
# cancels any windup in progress.
func start_signature(u, move_id: String, point: Vector2) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	if bool(mv.get("clear_control_on_cast", false)):
		clear_crowd_control(u, "signature_cleanse")
	var shape := String(mv.get("shape", "circle"))
	var max_range: float = float(mv.get("range", 0.0))
	var windup: float = float(mv.get("windup", 0.0))
	var origin: Vector2 = u.position
	if float(mv.get("pulse_damage_scale", 0.0)) > 0.0 and mv.get("ultimate_target") == "ally":
		point = origin
	var to_point: Vector2 = point - origin
	var dir: Vector2 = to_point.normalized() if to_point.length_squared() > 0.000001 else u.facing
	var center: Vector2
	var radius := 0.0
	var length := 0.0
	var width := 0.0
	if shape == "line":
		length = max_range
		width = float(mv.get("width", 0.0))
		center = origin + dir * length * 0.5
	else:
		shape = "circle"
		radius = float(mv.get("radius", 0.0))
		length = minf(to_point.length(), max_range)
		center = origin + dir * length
	var tid := "tele_%d" % _next_telegraph_id
	_next_telegraph_id += 1
	var tele := {
		"id": tid,
		"unit_id": u.id,
		"side": u.side,
		"move_id": move_id,
		"shape": shape,
		"center": center,
		"origin": origin,
		"direction": dir,
		"radius": radius,
		"length": length,
		"width": width,
		"time_left": windup,
		"windup": windup,
	}
	if float(mv.get("beam_turn_deg", 0.0)) > 0.0:
		var closest := INF
		for enemy in targetable_enemies(u.side):
			var aim_error: float = enemy.position.distance_squared_to(point)
			if aim_error < closest:
				closest = aim_error
				tele["beam_target"] = enemy.id
	telegraphs.append(tele)
	_unit_ai.cancel_dash(u)
	u.current_move_id = move_id
	u.action_time_left = windup
	u.facing = dir
	set_unit_state(u, "channeling", "")
	_emit("signature_telegraph", {
		"telegraph_id": tid,
		"unit_id": u.id,
		"side": u.side,
		"move_id": move_id,
		"shape": shape,
		"center": center,
		"origin": origin,
		"direction": dir,
		"radius": radius,
		"length": length,
		"width": width,
		"windup": windup,
	})
	identity.on_windup(self, u, move_id)
	return tele


# The caster fainted or left the field: cancel its warned area. The card stays spent.
func cancel_signature(u, reason: String) -> void:
	_cancel_unit_telegraphs(u, reason, true)
	u.current_move_id = ""
	u.action_time_left = 0.0


func _cancel_unit_telegraphs(u, reason: String, include_signatures: bool) -> void:
	var keep: Array = []
	for t in telegraphs:
		var pattern := String(t.get("pattern", ""))
		if t["unit_id"] != u.id or pattern == "bomb" or (pattern == "" and not include_signatures):
			keep.append(t)
		elif pattern != "":
			_emit("attack_pattern_cancelled", {"id": t["id"], "unit_id": u.id, "side": u.side})
		else:
			_emit("signature_cancelled", {"telegraph_id": String(t["id"]), "unit_id": u.id, "side": u.side,
				"move_id": t.get("move_id", ""), "reason": reason})
	telegraphs = keep


# How far a circle of radius r overlaps a warned area; > 0 means inside. A line is a capsule with round ends.
static func telegraph_depth(tele: Dictionary, pos: Vector2, r: float) -> float:
	if tele.get("shape") == "rect":
		var offset: Vector2 = pos - Vector2(tele["origin"])
		var axis: Vector2 = tele["direction"]
		var local := Vector2(offset.dot(axis), axis.cross(offset))
		var half := float(tele["width"]) * 0.5
		var length := float(tele["length"])
		var inside := minf(minf(local.x, length - local.x), half - absf(local.y))
		if inside >= 0.0:
			return r + inside
		var closest := local.clamp(Vector2(0.0, -half), Vector2(length, half))
		return r - local.distance_to(closest)
	if String(tele.get("shape", "")) == "cone":
		return AttackPatterns.cone_depth(tele, pos, r)
	if String(tele.get("shape", "circle")) == "line":
		var origin: Vector2 = tele["origin"]
		var dir: Vector2 = tele["direction"]
		var along := (pos - origin).dot(dir)
		if (tele.get("guarded", false) or tele.get("clash_retreat", false)) and along > float(tele["length"]):
			return -INF
		var s := clampf(along, 0.0, float(tele["length"]))
		var closest: Vector2 = origin + dir * s
		return float(tele["width"]) * 0.5 + r - pos.distance_to(closest)
	if tele.has("lob_spacing"):
		var depth := -INF
		for landing in AttackPatterns.rock_lob_points(tele):
			depth = maxf(depth, float(tele["radius"]) + r - pos.distance_to(landing))
		return depth
	var center: Vector2 = tele["center"]
	return float(tele["radius"]) + r - pos.distance_to(center)


# Aim point (led by aim_lead) that covers the most targetable enemies for u's move_id.
# Returns {point: Vector2, hits: int}, or {} when no target is in range.
func best_signature_aim(u, move_id: String) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	if mv.is_empty():
		return {}
	# Recovery pulses are centered on the caster.
	if String(mv.get("ultimate_target", "")) == "ally":
		var useful_targets := 0
		var pulse_radius := maxf(44.0, float(mv.get("radius", 0.0))) if int(mv.get("heal_pulse_count", 0)) > 0 else INF
		for ally in allied_on_field_units(u.side):
			if ally.is_alive() and ally.state != "entering" and ally.hp_ratio() <= 0.82 \
					and ally.position.distance_to(u.position) <= pulse_radius and not ally.has_status("heal_block"):
				useful_targets += 1
		if float(mv.get("pulse_damage_scale", 0.0)) > 0.0:
			for enemy in targetable_enemies(u.side):
				if not is_protected(enemy) and enemy.position.distance_to(u.position) <= pulse_radius + enemy.radius:
					useful_targets += 1
		return {"point": u.position, "hits": useful_targets} if useful_targets > 0 else {}
	# Self buffs aim at the caster, but wait until an opponent is close enough to engage.
	if String(mv.get("ultimate_target", "")) == "self_buff":
		var buff_range := maxf(0.0, float(mv.get("auto_use_range", 0.0)))
		for enemy in targetable_enemies(u.side):
			if u.position.distance_to(enemy.position) <= buff_range:
				return {"point": u.position, "hits": 1}
		return {}
	if String(mv.get("ultimate_target", "")) == "self_area":
		var tele := _preview_telegraph(u, mv, u.position)
		var hits := 0
		for enemy in targetable_enemies(u.side):
			if telegraph_depth(tele, enemy.position, enemy.radius) > 0.0:
				hits += 1
		return {"point": u.position, "hits": hits} if hits > 0 else {}
	if String(mv.get("ultimate_target", "")) == "time_room":
		return _best_time_room_aim(u, mv)
	var reach: float = float(mv.get("range", 0.0))
	if String(mv.get("shape", "circle")) == "line":
		reach += float(mv.get("width", 0.0)) * 0.5
	else:
		reach += float(mv.get("radius", 0.0)) * 0.5
	var lead: float = clampf(config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
	var enemies := targetable_enemies(u.side)
	var best := {}
	for e in enemies:
		if u.position.distance_to(e.position) > reach:
			continue
		var aim: Vector2 = arena.clamp_to_bounds(e.position + e.velocity * float(mv.get("windup", 0.0)) * lead, 0.0)
		var tele := _preview_telegraph(u, mv, aim)
		var hits := 0
		for o in enemies:
			if telegraph_depth(tele, o.position, o.radius) > 0.0:
				hits += 1
		if best.is_empty() or hits > int(best["hits"]):
			best = {"point": aim, "hits": hits}
	return best


func _best_time_room_aim(caster, move: Dictionary) -> Dictionary:
	var on_field := all_on_field_units()
	var best := {}
	var best_score := 0
	var cooldown_field := float(move.get("field_cooldown_shift", 0.0)) > 0.0
	var candidates: Array = on_field.filter(func(unit): return unit.state != "entering" and unit.is_alive()) 		.map(func(unit): return unit.position)
	if cooldown_field:
		for enemy in targetable_enemies(caster.side):
			candidates.append(caster.position.lerp(enemy.position, 0.5))
	for point in candidates:
		var tele := _preview_telegraph(caster, move, point)
		var center: Vector2 = tele["center"]
		var radius: float = tele["radius"]
		var score := 0
		var targets := 0
		for unit in on_field:
			if unit.state == "entering" or not unit.is_alive() or unit.position.distance_to(center) > radius:
				continue
			var enemy: bool = not same_team(caster.side, unit.side)
			if cooldown_field:
				targets += int(enemy)
				score += 2 if enemy else 1
			else:
				var fast: bool = unit.speed > UltimatePatterns.TIME_ROOM_SPEED
				score += 1 if enemy == fast else -1
		if score > best_score and (not cooldown_field or targets > 0):
			best_score = score
			best = {"point": center, "hits": score}
	return best


# The area start_signature would create, without queueing it.
func _preview_telegraph(u, mv: Dictionary, point: Vector2) -> Dictionary:
	var to_point: Vector2 = point - u.position
	var dir: Vector2 = to_point.normalized() if to_point.length_squared() > 0.000001 else u.facing
	if String(mv.get("shape", "circle")) == "line":
		return {"shape": "line", "origin": u.position, "direction": dir, "length": float(mv.get("range", 0.0)), "width": float(mv.get("width", 0.0))}
	return {"shape": "circle", "center": u.position + dir * minf(to_point.length(), float(mv.get("range", 0.0))), "radius": float(mv.get("radius", 0.0))}


# ---------------------------------------------------------------- used by unit AI

# Emits ai_state_changed only when the state or target actually changes.
func set_unit_state(u, new_state: String, target_id: String) -> void:
	if u.state == new_state and u.target_id == target_id:
		return
	u.state = new_state
	u.target_id = target_id
	_emit("ai_state_changed", {"unit_id": u.id, "state": new_state, "target_id": target_id})


func emit_event(type: String, fields: Dictionary) -> void:
	_emit(type, fields)


func arm_move_followup(u, move_id: String) -> void:
	MoveFollowups.arm(self, u, move_id)


func queue_move_followup_hit(u, target, move_id: String, heading: Vector2, finisher: bool = false) -> bool:
	return MoveFollowups.queue_hit(self, u, target, move_id, heading, finisher)


func bend_active_dash(runner, source, move_id: String, degrees: float) -> bool:
	return _unit_ai.bend_dash(self, runner, source, move_id, degrees)


func queue_short_throw(u, target, move_id: String, heading: Vector2) -> bool:
	return MoveFollowups.throw_enemy(self, u, target, move_id, heading)


func fire_move_followup(u, move_id: String, move: Dictionary, profile: Dictionary, aim: Vector2, target) -> bool:
	return MoveFollowups.fire(self, u, move_id, move, profile, aim, target)


# Partner multiplier cards.partner.<key>, default 1.0.
func partner_mult(key: String) -> float:
	return maxf(0.0, float(config.card("partner").get(key, 1.0)))


# Resolves a move at the end of its windup, by kind. target_id may be a unit or a barrel.
# melee / projectile miss if the target has left, fainted, is under entry protection or the barrel is destroyed.
# unit_ai moves a dash and calls apply_hit on contact. A partner's healing and shielding are scaled by support_mult and
# its terrain lasts at most field_max_duration.
func resolve_attack(u) -> void:
	var move_id: String = u.current_move_id
	if move_id == "":
		return
	var mv: Dictionary = config.move(move_id)
	var kind := String(mv.get("kind", "melee"))
	var appearance: Dictionary = u.identity_state.get("appearance", {})
	if not appearance.is_empty() and not appearance.has("until_tick") and float(mv.get("power", 0.0)) > 0.0:
		appearance["until_tick"] = tick + ceili(0.14 / tick_delta)
	var profile: Dictionary = config.attack_pattern(u.form_id, move_id)
	if mode == "1v1" and kind == "melee" and _try_melee_clash(u, mv):
		return
	# `cast` identity rules fire when the move resolves.
	identity.on_cast(self, u, move_id)
	if is_over or not u.is_on_field():
		return
	if not profile.is_empty() and AttackPatterns.resolve(self, u, move_id, mv, profile):
		return
	match kind:
		"heal":
			_resolve_heal(u, move_id, mv)
			return
		"status":
			_resolve_status_skill(u, move_id, mv)
			return
		"protect":
			if apply_status(u, String(mv.get("status", "protect")), float(mv.get("duration", 0.0)), u.id, move_id):
				arm_move_followup(u, move_id)
			return
		"field":
			var tid := String(mv.get("terrain", ""))
			if tid != "" and not config.terrain(tid).is_empty() and tid != terrain:
				var cap := -1.0
				if u.is_partner:
					cap = float(config.card("partner").get("field_max_duration", config.card("partner").get("duration", 0.0)))
				set_terrain(tid, u.side, u.id, cap)
			return
		"guard":
			var a = get_active_unit(u.side)
			if a != null and a.is_alive() and a.is_on_field():
				var red := float(mv.get("shield_reduction", 0.0)) * (partner_mult("support_mult") if u.is_partner else 1.0)
				apply_shield(a, float(mv.get("duration", 0.0)), red)
			apply_status(u, "taunt", float(mv.get("duration", 0.0)), u.id, move_id)
			return
	if kind == "melee":
		var cut := {"arc": 110.0, "reach": melee_reach(mv)}
		var shape := AttackPatterns.area(u.position, u.facing, u.radius, mv, cut)
		UltimatePatterns.cut_tethers(self, u, shape)
		UltimatePatterns.strike_reaction_objects(self, u, shape, u.facing)
	var barrel := find_barrel(u.target_id)
	var target = units.get(u.target_id) if barrel.is_empty() else null
	var aim := Vector2.ZERO
	var target_radius := 0.0
	if not barrel.is_empty():
		if String(barrel["state"]) != "landed":
			return
		aim = barrel["position"]
		target_radius = barrel_radius()
	else:
		if target == null or not target.is_targetable():
			return
		aim = target.position
		target_radius = target.radius
	match kind:
		"projectile":
			var copy_id := sketch_projectile_id(u, move_id, target)
			if copy_id != move_id:
				var shot: Dictionary = config.move(copy_id).duplicate()
				shot["range"] = mv["range"]
				u.identity_state.erase("sketch")
				_launch_projectile(u, aim, target.velocity, u.target_id, copy_id, shot, 0.0, sketch_power_scale(mv, shot))
			elif int(mv.get("burst_count", 1)) > 1:
				_start_bubble_burst(u, aim, target, move_id, mv)
			else:
				_launch_projectile(u, aim, target.velocity if target != null else Vector2.ZERO, u.target_id, move_id, mv)
				_observe_sketch_projectile(u, target, move_id, mv)
		"volley":
			var count := maxi(1, int(mv.get("count", 1)))
			var spread: float = deg_to_rad(float(mv.get("spread_deg", 0.0)))
			var shot := scatter_profile({}) if count > 1 and spread != 0.0 else {}
			for i in count:
				var off := 0.0 if count == 1 else -spread * 0.5 + spread * float(i) / float(count - 1)
				_launch_projectile(u, aim, target.velocity if target != null else Vector2.ZERO, u.target_id, move_id, mv, off, 1.0, 0.0, "", shot)
		_:
			var edge: float = u.position.distance_to(aim) - u.radius - target_radius
			if edge <= melee_reach(mv):
				if target != null:
					apply_hit(u, target, move_id)
				else:
					damage_barrel(barrel, barrel_damage(u, move_id), u)
			elif target != null and is_close_melee_duel(u, target) and not same_team(u.side, target.side) and is_heavy_melee(mv):
				var seconds := float(config.section("combat").get("melee_exchange", {}).get("miss_recovery", 0.70))
				_begin_recovery(u, seconds)
				report_melee_miss(u, move_id)


func is_heavy_melee(move: Dictionary) -> bool:
	var tuning: Dictionary = config.section("combat").get("melee_exchange", {})
	return mode == "1v1" and String(move.get("kind", "")) == "melee" and float(move.get("power", 0.0)) >= float(tuning.get("heavy_power", INF)) \
		and float(move.get("windup", 0.0)) >= 0.22


func note_projectile_cut(u, move_id: String, enemy_id: String) -> void:
	var move: Dictionary = config.move(move_id)
	if move.has("defense_followup"):
		_unit_ai.note_defense_followup(self, u, enemy_id, String(move["defense_followup"]), "cut")


func report_melee_miss(attacker, move_id: String) -> void:
	var defender = units.get(attacker.target_id)
	if defender != null:
		_unit_ai.note_melee_miss(defender, attacker)
	_emit("melee_missed", {"unit_id": attacker.id, "side": attacker.side, "target_id": attacker.target_id,
		"move_id": move_id, "position": attacker.position, "recovery": attacker.action_time_left})


func melee_clash_available(first, second) -> bool:
	return not first.identity_state["icd"].has(MELEE_CLASH_COOLDOWN) and not second.identity_state["icd"].has(MELEE_CLASH_COOLDOWN)


func is_close_melee_duel(u, rival) -> bool:
	return mode == "1v1" and not u.is_partner and not rival.is_partner \
		and u.move_style in ["melee", "tank"] and rival.move_style in ["melee", "tank"]


func melee_reach(move: Dictionary) -> float:
	return float(move.get("range", 0.0)) * MELEE_REACH_TOLERANCE


# Use the same reach and shape that the normal melee hit uses.
func melee_reaches(attacker, defender, move_id: String, move: Dictionary, facing: Vector2) -> bool:
	var profile: Dictionary = config.attack_pattern(attacker.form_id, move_id)
	if profile.is_empty():
		var gap: float = attacker.position.distance_to(defender.position) - attacker.radius - defender.radius
		return gap <= melee_reach(move)
	if profile.get("kind") not in AttackPatterns.CONTACT:
		return false
	var area := AttackPatterns.area(attacker.position, facing, attacker.radius, move, profile)
	return telegraph_depth(area, defender.position, defender.radius) > 0.0


func _begin_recovery(u, seconds: float) -> void:
	_unit_ai.interrupt(u)
	u.current_move_id = ""
	u.action_time_left = seconds
	set_unit_state(u, "recovering", u.target_id)


func _try_melee_clash(u, move: Dictionary) -> bool:
	if u.state != "attacking" or is_incapacitated(u):
		return false
	var rival = units.get(u.target_id)
	if rival == null or rival.state != "attacking" or rival.target_id != u.id or same_team(u.side, rival.side) or not is_close_melee_duel(u, rival):
		return false
	if not u.is_targetable() or not rival.is_targetable() or is_protected(u) or is_protected(rival) or is_incapacitated(rival):
		return false
	var tuning: Dictionary = config.section("combat").get("melee_exchange", {})
	if rival.action_time_left > float(tuning.get("clash_window", 0.10)) + TIME_EPSILON:
		return false
	var reply: Dictionary = config.move(rival.current_move_id)
	var min_power := float(tuning.get("clash_power", INF))
	if String(reply.get("kind", "")) != "melee" or minf(float(move.get("power", 0.0)), float(reply.get("power", 0.0))) < min_power:
		return false
	var first_timers: Dictionary = u.identity_state["icd"]
	var reply_timers: Dictionary = rival.identity_state["icd"]
	if not melee_clash_available(u, rival):
		return false
	if not melee_reaches(u, rival, u.current_move_id, move, u.facing) \
			or not melee_reaches(rival, u, rival.current_move_id, reply, rival.facing):
		return false
	var first_move: String = u.current_move_id
	var reply_move: String = rival.current_move_id
	var between: Vector2 = rival.position - u.position
	var dir := between.normalized() if between.length_squared() > TIME_EPSILON else Vector2.RIGHT
	var contact: Vector2 = u.position.lerp(rival.position, u.radius / maxf(1.0, u.radius + rival.radius))
	var hold := MELEE_CLASH_BEAT_SECONDS * MELEE_CLASH_BEATS
	var cooldown := float(tuning.get("clash_cooldown", 3.5))
	first_timers[MELEE_CLASH_COOLDOWN] = cooldown
	reply_timers[MELEE_CLASH_COOLDOWN] = cooldown
	_begin_recovery(u, hold)
	_begin_recovery(rival, hold)
	var clash := {"clash_id": "blade:%s:%d" % [u.id, tick], "unit_id": u.id, "side": u.side, "target_id": rival.id,
		"move_id": first_move, "reply_move_id": reply_move, "position": contact, "direction": dir, "hold": hold,
		"beat_seconds": MELEE_CLASH_BEAT_SECONDS}
	_start_battle_clash(clash, "melee")
	return true


func is_clashing(unit_id: String) -> bool:
	for clash: Dictionary in battle_clashes:
		if unit_id == clash["unit_id"] or unit_id == clash["target_id"]:
			return true
	return false


func _start_battle_clash(clash: Dictionary, kind: String) -> void:
	clash["kind"] = kind
	clash["age"] = 0.0
	clash["beat"] = 1
	battle_clashes.append(clash)
	_emit(kind + "_clash", clash)


func _clash_strike_scale(unit, move_id: String, pulse: int) -> float:
	var move: Dictionary = config.move(move_id)
	if move.get("kind") == "signature":
		var base := UltimatePatterns.base_damage_scale(move)
		if base > 0.0:
			return base
		return UltimatePatterns.pulse_damage_scale(move, {"pattern": move.get("ultimate_pattern", "")}, pulse, 0.0)
	var profile: Dictionary = config.attack_pattern(unit.form_id, move_id)
	return float(profile.get("scale", 1.0))


func _update_battle_clashes() -> void:
	for i in range(battle_clashes.size() - 1, -1, -1):
		var clash: Dictionary = battle_clashes[i]
		var first = units.get(String(clash["unit_id"]))
		var reply = units.get(String(clash["target_id"]))
		var interrupted := not _clash_fighter_ready(first) or not _clash_fighter_ready(reply)
		clash["age"] = float(clash["age"]) + tick_delta
		if not interrupted and float(clash["age"]) + TIME_EPSILON < float(clash["hold"]):
			if clash["kind"] == "beam" and float(clash["age"]) >= float(clash["beat"]) * 0.96 \
					and float(clash["hold"]) - float(clash["age"]) > 0.38:
				clash["beat"] = int(clash["beat"]) + 1
				_emit("beam_clash_surge", clash)
			if clash["kind"] == "melee" and int(clash["beat"]) < MELEE_CLASH_BEATS \
					and float(clash["age"]) + TIME_EPSILON >= float(clash["beat"]) * MELEE_CLASH_BEAT_SECONDS:
				clash["beat"] = int(clash["beat"]) + 1
				_emit("melee_clash_beat", clash)
			continue
		battle_clashes.remove_at(i)
		var clash_id: String = clash["clash_id"]
		for index in range(ultimate_effects.size() - 1, -1, -1):
			if ultimate_effects[index].get("clash_id") == clash_id:
				ultimate_effects.remove_at(index)
		for fighter in [first, reply]:
			if fighter != null and fighter.is_on_field() and fighter.is_alive() and fighter.current_move_id.is_empty():
				_begin_recovery(fighter, 0.08 if interrupted else CLASH_FINISH_SECONDS)
		if interrupted:
			_emit("battle_clash_cancelled", clash)
		else:
			_resolve_battle_clash(clash, first, reply)


func _clash_fighter_ready(unit) -> bool:
	return unit != null and unit.is_targetable() and not is_incapacitated(unit) and not is_held_by_toss(unit.id)


func _resolve_battle_clash(clash: Dictionary, first, reply) -> void:
	var first_wins := rng.randi_range(0, 1) == 0
	var victor = first if first_wins else reply
	var defeated = reply if first_wins else first
	var move_id := String(clash["move_id"] if first_wins else clash["reply_move_id"])
	var scales: Array = clash.get("strike_scales", [])
	var scale := float(scales[0 if first_wins else 1]) if not scales.is_empty() else _clash_strike_scale(victor, move_id, 0)
	var direction: Vector2 = victor.position.direction_to(defeated.position)
	if direction.is_zero_approx():
		direction = Vector2(clash["direction"]) * (1.0 if first_wins else -1.0)
	var damage := apply_hit(victor, defeated, move_id, true, -1, scale * CLASH_DAMAGE_MULTIPLIER,
		false, "", direction, false, String(clash["kind"]) + "_clash_finish")
	var result := clash.duplicate()
	result.merge({"winner_id": victor.id, "loser_id": defeated.id, "winner_move_id": move_id, "amount": damage,
		"damage_multiplier": CLASH_DAMAGE_MULTIPLIER, "finish_direction": direction, "pose_seconds": CLASH_FINISH_SECONDS})
	_emit("battle_clash_resolved", result)
	if damage > 0 and defeated.is_alive() and defeated.current_move_id.is_empty():
		identity.push(self, defeated, victor, direction, 30.0 if clash["kind"] == "melee" else 42.0, 0.24, "clash_recoil")
	_process_faints()


# Heal target: target / status_target = self | ally | active_ally (default self).
func _resolve_heal(u, move_id: String, mv: Dictionary) -> void:
	var tgt = u
	match String(mv.get("target", mv.get("status_target", "self"))):
		"active_ally":
			tgt = get_active_unit(u.side)
		"ally":
			tgt = units.get(u.target_id) if u.target_id != "" else u
	# Healing stays within the team, but may reach a teammate's unit.
	if tgt == null or not tgt.is_alive() or not tgt.is_on_field() or not same_team(tgt.side, u.side):
		return
	if tgt != u and u.position.distance_to(tgt.position) > float(mv.get("range", 0.0)) + tgt.radius + u.radius:
		return
	var pct := float(mv.get("heal_pct", 0.0)) * (partner_mult("support_mult") if u.is_partner else 1.0)
	var amount := int(round(float(tgt.max_hp) * pct))
	heal_unit(tgt, amount, u.id, move_id)
	if String(mv.get("status", "")) != "":
		apply_status(tgt, String(mv["status"]), float(mv.get("duration", 0.0)), u.id, move_id)
	arm_move_followup(u, move_id)


# Target of a status move (status_target, older key target): self / ally / enemy / area_enemy / area_ally; default enemy.
func status_target_type(mv: Dictionary) -> String:
	return String(mv.get("status_target", mv.get("target", "enemy")))


# Radius of an area status move: radius, default range.
static func status_area_radius(mv: Dictionary) -> float:
	return float(mv.get("radius", mv.get("range", 0.0)))


func _tick_appearance(u) -> void:
	var appearance: Dictionary = u.identity_state.get("appearance", {})
	var expires := int(appearance.get("until_tick", -1))
	if expires >= 0 and expires <= tick:
		u.identity_state.erase("appearance")


func random_copy_sprite(u) -> String:
	var sprites: Array[String] = []
	for family in config.section("creatures"):
		if family == u.creature_id:
			continue
		var creature: Dictionary = config.creature(family)
		for stage in range(1, BattleUnit.max_stage_of(creature) + 1):
			var entry := BattleUnit.stage_entry(creature, stage)
			var path := String(entry.get("sprite_dir", creature.get("sprite_dir", "")))
			if path != "" and path not in sprites:
				sprites.append(path)
	return sprites[rng.randi_range(0, sprites.size() - 1)] if not sprites.is_empty() else ""


# Enemy kinds only affect the enemy team (not protected units); self / ally kinds only affect the own team. area_*
# takes every valid unit within status_area_radius of the caster. The default duration comes from the status definition.
func _resolve_status_skill(u, move_id: String, mv: Dictionary) -> void:
	if bool(mv.get("copy_appearance", false)):
		u.identity_state["appearance"] = {"sprite": random_copy_sprite(u)}
		return
	var evade_distance := float(mv.get("evade_distance", 0.0))
	if evade_distance > 0.0:
		if identity.can_self_move(self, u):
			if bool(mv.get("evade_blink", false)):
				identity.blink_to(self, u, u.position + u.facing * evade_distance, "evade")
			else:
				identity.push(self, u, u, u.facing, evade_distance, float(mv.get("evade_slide_seconds", UnitAI.SKILL_EVADE_SLIDE)), "self_dash", 0.0, move_id)
			if mv.has("defense_followup"):
				_unit_ai.note_skill_evasion_moved(u)
		return
	var status_id := String(mv.get("status", ""))
	var dur := float(mv.get("duration", 0.0))
	var tt := status_target_type(mv)
	match tt:
		"area_enemy", "area_ally":
			var r := status_area_radius(mv)
			var pool: Array = targetable_enemies(u.side) if tt == "area_enemy" else allied_on_field_units(u.side)
			for o in pool:
				if not o.is_alive() or not o.is_on_field() or o.state == "entering":
					continue
				if o != u and u.position.distance_to(o.position) > r + o.radius + u.radius:
					continue
				apply_status(o, status_id, dur, u.id, move_id)
			return
	var tgt = u
	if tt == "enemy" or tt == "ally":
		tgt = units.get(u.target_id)
	if tgt == null or not tgt.is_alive() or not tgt.is_on_field():
		return
	# Never debuff a teammate or buff an enemy.
	if tt == "enemy" and (same_team(tgt.side, u.side) or not tgt.is_targetable()):
		return
	if tt != "enemy" and not same_team(tgt.side, u.side):
		return
	if tgt != u and u.position.distance_to(tgt.position) > float(mv.get("range", 0.0)) + tgt.radius + u.radius:
		return
	apply_status(tgt, status_id, dur, u.id, move_id)
	arm_move_followup(u, move_id)


func scatter_profile(profile: Dictionary) -> Dictionary:
	var shot := profile.duplicate()
	shot["scatter_id"] = str(_next_projectile_id)
	return shot


# Projectiles do not home: the direction is set at launch from the aim point led by aim_lead (plus angle_offset radians)
# and the shot flies straight. Being a partner is recorded at launch, so hits keep the partner multiplier after it leaves.
func _launch_projectile(u, aim_pos: Vector2, aim_vel: Vector2, target_id: String, move_id: String, mv: Dictionary, angle_offset: float = 0.0, damage_scale: float = 1.0, hit_radius: float = 0.0, signature_cast_id: String = "", profile: Dictionary = {}, spawn: Variant = null) -> void:
	var pattern := String(profile.get("kind", ""))
	var speed: float = maxf(1.0, float(profile.get("speed", mv.get("projectile_speed", 300.0))))
	var travel: float = float(profile.get("travel", AttackPatterns.reach(profile, mv) * config.get_float("projectiles", "max_travel_factor", 1.0)))
	if pattern == "return":
		travel *= 2.0
	if pattern == "fox_fire":
		travel *= 1.5
	var lead: float = clampf(config.get_float("projectiles", "aim_lead", 0.0), 0.0, 1.0)
	var aim: Vector2 = aim_pos
	if lead > 0.0:
		var flight: float = u.position.distance_to(aim_pos) / speed
		aim = aim_pos + aim_vel * flight * lead
	var dir: Vector2 = aim - (spawn if spawn is Vector2 else u.position)
	dir = dir.normalized() if dir.length_squared() > 0.000001 else u.facing
	if angle_offset != 0.0:
		dir = dir.rotated(angle_offset)
		aim = u.position + dir * u.position.distance_to(aim)
	var from: Vector2 = spawn if spawn is Vector2 else u.position + dir * u.radius
	var pid := "proj_%d" % _next_projectile_id
	_next_projectile_id += 1
	var vel: Vector2 = dir * speed
	projectiles.append({
		"id": pid,
		"move_id": move_id,
		"owner_id": u.id,
		"side": u.side,
		"scatter_id": profile.get("scatter_id", ""),
		"position": from,
		"velocity": vel,
		"travel_left": travel,
		"target_id": target_id,
		"ended": false,
		"partner": bool(u.is_partner),
		"damage_scale": damage_scale,
		"hit_radius": hit_radius,
		"signature_cast_id": signature_cast_id,
		"pattern": pattern,
		"form": u.form_id if pattern != "" else "",
		"shape": String(profile.get("shape", "")),
		"hold_seconds": float(profile.get("hold_seconds", 0.14 if pattern == "fox_fire" else 0.0)),
		"followup_style": String(profile.get("followup_style", "")),
		"age": 0.0,
		"weight": int(profile.get("weight", 1)),
		"bounces": int(profile.get("bounces", 0)),
		"return_origin": u.position,
	})
	if profile.get("pierce_units", false):
		projectiles.back()["pierced_units"] = {}
	if profile.has("chime_beat"):
		projectiles.back()["chime_beat"] = profile["chime_beat"]
	_emit("projectile_launched", {
		"projectile_id": pid,
		"unit_id": u.id,
		"target_id": target_id,
		"move_id": move_id,
		"side": u.side,
		"from": from,
		"to": aim,
		"velocity": vel,
		"pattern": pattern,
		"followup_style": String(profile.get("followup_style", "")),
	})


func _is_sketchable_projectile(mv: Dictionary) -> bool:
	return String(mv.get("kind", "")) == "projectile" and float(mv.get("power", 0.0)) > 0.0 \
		and int(mv.get("burst_count", 1)) == 1 and not mv.has("ultimate_pattern") \
		and String(mv.get("status", "")).is_empty() and not mv.has("status_options") and not mv.has("sketch_power_cap")


func _observe_sketch_projectile(shooter, target, move_id: String, mv: Dictionary) -> void:
	if target == null or target.is_partner or shooter.is_partner or not shooter.move_ids.has(move_id):
		return
	if same_team(shooter.side, target.side) or target.move_ids.has(move_id) or not _is_sketchable_projectile(mv):
		return
	for candidate in target.move_ids:
		if config.move(candidate).has("sketch_power_cap"):
			target.identity_state["sketch"] = {"move": move_id}
			return


# The same release and range rules apply to the ink shot and the observed shot.
func sketch_projectile_id(u, move_id: String, target) -> String:
	if target == null or u.is_partner or not config.move(move_id).has("sketch_power_cap"):
		return move_id
	var copied_id := String(u.identity_state.get("sketch", {}).get("move", ""))
	if copied_id.is_empty():
		return move_id
	var copied: Dictionary = config.move(copied_id)
	if not _is_sketchable_projectile(copied):
		return move_id
	return copied_id


func sketch_power_scale(sketch: Dictionary, copied: Dictionary) -> float:
	return minf(0.86, float(sketch["sketch_power_cap"]) / maxf(1.0, float(copied["power"])))


func _start_bubble_burst(u, aim: Vector2, target, move_id: String, mv: Dictionary, profile: Dictionary = {}) -> void:
	var spread := float(profile.get("spread", mv.get("burst_step_deg", 12.0) if profile.is_empty() else 0.0))
	var burst := {"owner_id": u.id, "move_id": move_id, "target_id": u.target_id,
		"scatter_id": str(_next_projectile_id) if spread != 0.0 else "",
		"target_unit": target != null, "aim": aim, "shot": 0,
		"form": u.form_id if not profile.is_empty() else "",
		"count": maxi(2, int(profile.get("count", mv.get("burst_count", 4)))),
		"interval": maxf(tick_delta, float(profile.get("interval", mv.get("burst_interval", 0.24)))), "time_left": 0.0}
	_fire_bubble_shot(burst, u, mv)
	if int(burst["shot"]) < int(burst["count"]):
		burst["time_left"] = burst["interval"]
		bubble_bursts.append(burst)


func _tick_bubble_bursts() -> void:
	for i in range(bubble_bursts.size() - 1, -1, -1):
		var burst: Dictionary = bubble_bursts[i]
		var caster = units.get(String(burst["owner_id"]))
		if caster == null or not caster.is_alive() or not caster.is_on_field() or is_incapacitated(caster) \
				or (String(burst.get("form", "")) != "" and caster.form_id != burst["form"]):
			bubble_bursts.remove_at(i)
			continue
		burst["time_left"] = float(burst["time_left"]) - tick_delta
		if float(burst["time_left"]) > 0.000001:
			continue
		var mv: Dictionary = config.move(String(burst["move_id"]))
		_fire_bubble_shot(burst, caster, mv)
		if int(burst["shot"]) >= int(burst["count"]):
			bubble_bursts.remove_at(i)
		else:
			burst["time_left"] = float(burst["time_left"]) + float(burst["interval"])


func _fire_bubble_shot(burst: Dictionary, caster, mv: Dictionary) -> void:
	var aim: Vector2 = burst["aim"]
	var velocity := Vector2.ZERO
	var target_id: String = String(burst["target_id"])
	var profile: Dictionary = config.attack_pattern(String(burst.get("form", "")), String(burst["move_id"]))
	var stagger := String(profile.get("kind", "")) == "stagger"
	if bool(burst["target_unit"]) and not stagger:
		var target = units.get(target_id)
		if target == null or not target.is_targetable():
			target = null
			var nearest := INF
			for enemy in enemy_on_field_units(caster.side):
				if enemy.is_targetable() and caster.position.distance_squared_to(enemy.position) < nearest:
					nearest = caster.position.distance_squared_to(enemy.position)
					target = enemy
		if target != null:
			target_id = target.id
			aim = target.position
			velocity = target.velocity
	var shot: int = int(burst["shot"])
	var count: int = int(burst["count"])
	var step_deg: float = float(mv.get("burst_step_deg", 12.0))
	var angle := deg_to_rad((float(shot) - float(count - 1) * 0.5) * step_deg) if bool(burst["target_unit"]) else 0.0
	if not profile.is_empty():
		angle = 0.0
		if stagger and bool(burst["target_unit"]) and shot > 0:
			var side_offset := -1.0 if shot % 2 == 1 else 1.0
			angle = deg_to_rad(float(profile["spread"]) * side_offset * float((shot + 1) >> 1) / float(count - 1))
	profile = profile.duplicate()
	profile["scatter_id"] = burst.get("scatter_id", "")
	if profile.get("harmony", false):
		profile["chime_beat"] = shot
	if burst["move_id"] == "canon_thunderbolt@jolteon":
		profile["shape"] = "jolteon_volt_%d" % shot
	_launch_projectile(caster, aim, velocity, target_id, String(burst["move_id"]), mv, angle,
		float(profile.get("scale", mv.get("burst_damage_scale", 0.45))),
		float(profile.get("hit_radius", mv.get("projectile_hit_radius", 0.0))), "", profile)
	burst["shot"] = shot + 1


# Extra weight for ordinary damaging moves. Signatures, partner skills and damage over time are unchanged.
func basic_attack_multiplier(attacker, move_id: String, mv: Dictionary) -> float:
	if attacker != null and attacker.move_ids.has(move_id) and String(mv.get("kind", "")) in ["melee", "projectile", "dash", "volley"] and float(mv.get("power", 0.0)) > 0.0:
		return maxf(0.0, config.get_float("combat", "basic_attack_damage_mult", 1.0))
	return 1.0


# Damage = power x attack / defense (with statuses and stat stages) x type effectiveness x terrain x (1 - shield)
# x damage_taken_mult x partner attack_mult x rng(1 +- variance) x crit multiplier, rounded, at least damage.min.
# Order of rolls on sim.rng: variance first, then crit, which is only rolled when its chance is strictly between 0 and 1.
# override may supply power / type for identity pseudo-moves.
func compute_damage(attacker, target, move_id: String, from_partner: bool = false, override: Dictionary = {}) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	var mtype := String(override.get("type", mv.get("type", "normal")))
	var effectiveness: float = config.type_damage_multiplier(mtype, target.type, target.secondary_type)
	var terrain_mult: float = _terrain_attack_multiplier(attacker, mtype)
	var shield_mult: float = 1.0 - target.shield_reduction if target.has_shield() else 1.0
	var taken_mult: float = damage_taken_mult(target, attacker) * UltimatePatterns.defense_mult(self, target)
	var pmult: float = partner_mult("attack_mult") if from_partner else 1.0
	var variance: float = config.get_float("damage", "variance", 0.0)
	var roll: float = rng.randf_range(1.0 - variance, 1.0 + variance)
	var critical := false
	var rate := crit_rate(attacker, target, move_id)
	if rate >= 1.0:
		critical = true
	elif rate > 0.0:
		critical = rng.randf() < rate
	var crit_mult: float = maxf(1.0, float((config.section("combat").get("crit", {}) as Dictionary).get("mult", 1.5))) if critical else 1.0
	var basic_mult := basic_attack_multiplier(attacker, move_id, mv)
	var raw: float = float(override.get("power", mv.get("power", 0.0))) * basic_mult * _move_offense(attacker, mv) / effective_defense(target) * effectiveness * terrain_mult * shield_mult * taken_mult * pmult * roll * crit_mult
	var amount := maxi(config.get_int("damage", "min", 1), int(round(raw)))
	return {"amount": amount, "effectiveness": effectiveness, "terrain_multiplier": terrain_mult, "shield_multiplier": shield_mult, "critical": critical}


# Damage estimate for the AI; consumes no random numbers. worst = true uses the top of the variance range and the
# expected crit bonus.
func estimate_damage(attacker, target, move_id: String, worst: bool = true) -> float:
	var mv: Dictionary = config.move(move_id)
	var power := float(mv.get("power", 0.0))
	if power <= 0.0 or attacker == null or target == null:
		return 0.0
	var mtype := String(mv.get("type", "normal"))
	var shield_mult: float = 1.0 - target.shield_reduction if target.has_shield() else 1.0
	var variance: float = config.get_float("damage", "variance", 0.0) if worst else 0.0
	var crit_cfg: Dictionary = config.section("combat").get("crit", {}) if config.section("combat").get("crit", {}) is Dictionary else {}
	var crit_exp := 1.0 + crit_rate(attacker, target, move_id) * (maxf(1.0, float(crit_cfg.get("mult", 1.0))) - 1.0)
	var pmult: float = partner_mult("attack_mult") if attacker.is_partner else 1.0
	return power * basic_attack_multiplier(attacker, move_id, mv) * _move_offense(attacker, mv) / effective_defense(target) * config.type_damage_multiplier(mtype, target.type, target.secondary_type) \
		* _terrain_attack_multiplier(attacker, mtype) * shield_mult * damage_taken_mult(target, attacker) * pmult * (1.0 + variance) * crit_exp


# Damage taken: statuses x temporary identity stances x full-HP reduction for forms that have one (Multiscale).
func damage_taken_mult(target, attacker = null) -> float:
	var full_hp_mult: float = target.full_hp_damage_mult if target.hp == target.max_hp else 1.0
	return status_mult(target, "damage_taken_mult") * identity.damage_taken_mult(target, attacker) * full_hp_mult


# Action pace: the form's action_interval_mult x status action_interval_mult (e.g. haste).
func move_cooldown_time_multiplier(u) -> float:
	return UltimatePatterns.cooldown_time_multiplier(self, u)


func action_interval_multiplier(u) -> float:
	return maxf(0.1, u.action_interval_mult * status_mult(u, "action_interval_mult") * UltimatePatterns.action_interval_mult(self, u))


# Cancels a dash without resolving it; used by identity knockbacks and blinks.
func cancel_dash(u) -> void:
	if not _unit_ai.cancel_dash(u):
		return
	u.current_move_id = ""
	u.action_time_left = 0.0
	if u.state == "attacking":
		set_unit_state(u, "idle", u.target_id)


# Hits one unit: removes HP, emits damage, advances resources and applies the move's status.
# defer = true leaves faint handling to the caller, so a signature that hits several units settles all damage first and
# then processes faint -> partner leaves -> forced swap in order.
# from_partner: -1 = whether the attacker is a partner now; 0 / 1 = given by the caller (projectiles record it at launch).
# A protected target only emits protect_blocked. Moves with power <= 0 only apply their status: no damage event, draw
# progress or crit roll. Damage wakes a sleeper. A status_chance below 1 (default 1.0) is rolled on the public stream.
func apply_hit(attacker, target, move_id: String, defer: bool = false, from_partner: int = -1, damage_scale: float = 1.0, allow_field_chain: bool = true, signature_cast_id: String = "", incoming: Vector2 = Vector2.ZERO, periodic: bool = false, followup_style: String = "") -> int:
	if is_over or target == null or not target.is_targetable():
		return 0
	# Safety net: callers already select enemies only.
	if attacker != null and same_team(attacker.side, target.side):
		return 0
	var fp: bool = (attacker != null and attacker.is_partner) if from_partner < 0 else from_partner == 1
	var mv: Dictionary = config.move(move_id)
	if UltimatePatterns.intercept_clone(self, target, move_id, mv):
		return 0
	if is_protected(target):
		_emit("protect_blocked", {"unit_id": target.id, "side": target.side, "source_id": attacker.id if attacker != null else "",
			"move_id": move_id, "protect_move_id": target.status_sources.get("protect", {}).get("move_id", ""), "incoming": incoming.normalized()})
		if attacker != null and float(mv.get("power", 0.0)) > 0.0:
			MoveFollowups.on_block(self, target, attacker)
		return 0
	var amount := 0
	if float(mv.get("power", 0.0)) > 0.0:
		var dmg := compute_damage(attacker, target, move_id, fp)
		amount = maxi(0, int(round(float(dmg["amount"]) * damage_scale)))
		# Guard redirection first moves part of the damage to a teammate that is guarding.
		amount = identity.redirect_damage(self, attacker, target, move_id, amount, fp)
		# Events, resource progress and damage numbers use the HP actually lost, without overkill.
		amount = take_damage_hp(target, amount)
		var damage_event := {
			"source_id": attacker.id,
			"target_id": target.id,
			"move_id": move_id,
			"amount": amount,
			"hp": target.hp,
			"max_hp": target.max_hp,
			"effectiveness": float(dmg["effectiveness"]),
			"terrain_multiplier": float(dmg["terrain_multiplier"]),
			"shielded": float(dmg["shield_multiplier"]) < 1.0,
			"incoming": incoming.normalized(),
			"critical": bool(dmg["critical"]),
			"by_partner": fp,
			"signature_cast_id": signature_cast_id,
		}
		if periodic:
			damage_event["periodic"] = true
		if followup_style != "":
			damage_event["followup_style"] = followup_style
		_emit("damage", damage_event)
		rules.on_damage(self, attacker, target, amount, move_id, fp)
		if attacker != null and amount > 0 and not periodic and float(dmg["shield_multiplier"]) < 1.0:
			UltimatePatterns.charge_reprisal(self, target, mv, incoming, attacker)
		if amount > 0 and not periodic and allow_field_chain and followup_style.is_empty():
			UltimatePatterns.try_rescue_toss(self, attacker, target)
		if amount > 0 and target.hp > 0 and control_kind(target) == "sleep":
			remove_status(target, control_status(target), "woke")
	if amount > 0 and target.hp > 0 and bool(mv.get("clear_positive_stages", false)):
		clear_positive_stages(target)
	var status_id := String(mv.get("status", "")) if followup_style == "" else ""
	if target.hp > 0 and status_id != "" and String(mv.get("kind", "")) != "heal":
		var chance := float(mv.get("status_chance", 1.0))
		if chance >= 1.0 or rng.randf() < chance:
			apply_status(target, status_id, float(mv.get("duration", 0.0)), attacker.id, move_id)
	var options: Variant = mv.get("status_options", [])
	if followup_style == "" and amount > 0 and target.hp > 0 and options is Array and not options.is_empty():
		if rng.randf() < clampf(float(mv.get("status_option_chance", 1.0)), 0.0, 1.0):
			var option: Variant = options[rng.randi_range(0, options.size() - 1)]
			if option is Dictionary and option.has("status") and option.has("duration"):
				apply_status(target, String(option["status"]), float(option["duration"]), attacker.id, move_id)
	# Identity rule order: attacker's hit -> defender's damaged (may reflect) -> attacker's kill. Pseudo-move damage does
	# not pass through here, so this cannot recurse.
	if amount > 0 and attacker != null:
		if not periodic and followup_style == "":
			_apply_defense_on_hit(attacker, target, move_id, mv)
			identity.on_hit(self, attacker, target, move_id, amount)
		identity.on_damaged(self, target, attacker, move_id, amount)
		MoveFollowups.on_damaged(self, target)
		if target.has_status("mirror_wall") and mv.get("kind") in ["melee", "dash"] and attacker.is_targetable():
			identity.deal_fixed(self, target, attacker, "johto_chikorita_reflect", maxi(1, roundi(amount * 0.28)), false)
		if target.hp <= 0:
			identity.on_kill(self, attacker, target, move_id)
		UltimatePatterns.record_damage(self, target, amount)
		if allow_field_chain:
			UltimatePatterns.chain_hit(self, attacker, target, move_id)
	if not defer:
		_process_faints()
	return amount


func _apply_defense_on_hit(attacker, target, move_id: String, move: Dictionary) -> void:
	if not (move.has("steal_defense_duration") or move.has("hit_defense_stages")) or not attacker.move_ids.has(move_id):
		return
	var steal_seconds := float(move.get("steal_defense_duration", 0.0))
	if steal_seconds > 0.0 and attacker.is_alive() and apply_status(target, "defense_down_1", steal_seconds, attacker.id, move_id):
		if apply_status(attacker, "defense_up_1", steal_seconds, attacker.id, move_id):
			_emit("defense_transferred", {"unit_id": attacker.id, "side": attacker.side, "move_id": move_id, "target_id": target.id})
	var stages := clampi(int(move.get("hit_defense_stages", 0)), 0, 2)
	if stages > 0:
		var before := _effective_defense_stage(attacker)
		var status_id := "defense_up_%d" % stages
		if apply_status(attacker, status_id, float(move.get("hit_defense_duration", 0.0)), attacker.id, move_id):
			var added := maxi(0, _effective_defense_stage(attacker) - before)
			_emit("defense_gain", {"unit_id": attacker.id, "side": attacker.side, "move_id": move_id, "stages": added})


func _effective_defense_stage(u) -> int:
	var stage := 0
	for status_id in u.statuses:
		var definition: Dictionary = config.status_def(String(status_id))
		if definition.get("stat") == "defense" and u.has_status(status_id):
			stage += int(definition.get("stage_delta", 0)) * u.stacks_of(status_id)
	var cap := maxi(0, config.get_int("combat", "stat_stage_max", 6))
	return clampi(stage, -cap, cap)


# ---------------------------------------------------------------- barrels

func barrel_radius() -> float:
	return float(config.section("barrels").get("radius", 16.0))


# Damage to a barrel, without variance, type effectiveness or crits: power x effective attack / barrels.defense (partners
# x attack_mult), at least damage.min. Moves with power <= 0 do nothing.
func barrel_damage(attacker, move_id: String, from_partner: int = -1) -> int:
	var move: Dictionary = config.move(move_id)
	var power: float = float(move.get("power", 0.0))
	if power <= 0.0:
		return 0
	var fp: bool = (attacker != null and attacker.is_partner) if from_partner < 0 else from_partner == 1
	var def: float = maxf(0.01, float(config.section("barrels").get("defense", 10.0)))
	var pmult: float = partner_mult("attack_mult") if fp else 1.0
	return maxi(config.get_int("damage", "min", 1), int(round(power * _move_offense(attacker, move) * pmult / def)))


# Barrel damage gives no draw progress. When its HP reaches zero, the last hitter gains a bonus rolled on sim.rng.
func damage_barrel(barrel: Dictionary, amount: int, attacker) -> void:
	if barrel.is_empty() or String(barrel["state"]) != "landed" or int(barrel["hp"]) <= 0 or attacker == null or amount <= 0:
		return
	barrel["hp"] = maxi(0, int(barrel["hp"]) - amount)
	_emit("barrel_damaged", {"barrel_id": String(barrel["id"]), "hp": int(barrel["hp"]), "max_hp": int(barrel["max_hp"]),
		"amount": amount, "source_id": attacker.id, "side": attacker.side})
	if int(barrel["hp"]) > 0:
		return
	barrels.erase(barrel)
	var reward: Dictionary = config.section("barrels").get("reward", {}) if config.section("barrels").get("reward", {}) is Dictionary else {}
	var kind := "pokeball"
	var amount_r: float = float(reward.get("amount", 0.0))
	_emit("barrel_broken", {"barrel_id": String(barrel["id"]), "position": barrel["position"], "side": attacker.side,
		"reward_kind": kind, "amount": amount_r})
	rules.add_pokeball_progress(self, attacker.side, amount_r, "barrel")


func _update_barrels() -> void:
	var cfg: Dictionary = config.section("barrels")
	if cfg.is_empty():
		return
	for b in barrels:
		if String(b["state"]) != "warning":
			continue
		var left: float = float(b["time_left"]) - tick_delta
		if left <= TIME_EPSILON:
			b["time_left"] = 0.0
			b["state"] = "landed"
			_emit("barrel_landed", {"barrel_id": String(b["id"]), "position": b["position"], "hp": int(b["hp"])})
		else:
			b["time_left"] = left
	var interval: float = float(cfg.get("interval", 0.0))
	if interval <= 0.0 or barrels.size() >= int(cfg.get("max_active", 0)):
		return
	_barrel_timer += tick_delta
	if _barrel_timer < interval - TIME_EPSILON:
		return
	var pos := _pick_barrel_position(cfg)
	if pos.x < 0.0:
		_barrel_timer = maxf(0.0, interval - BARREL_RETRY_SECONDS)
		return
	_barrel_timer = 0.0
	var hp := maxi(1, int(cfg.get("hp", 1)))
	var warning: float = maxf(0.0, float(cfg.get("warning", 0.0)))
	var b := {"id": "barrel_%d" % _next_barrel_id, "position": pos, "hp": hp, "max_hp": hp, "state": "warning", "time_left": warning}
	_next_barrel_id += 1
	barrels.append(b)
	_emit("barrel_warning", {"barrel_id": String(b["id"]), "position": pos, "land_in": warning})
	if warning <= TIME_EPSILON:
		b["state"] = "landed"
		b["time_left"] = 0.0
		_emit("barrel_landed", {"barrel_id": String(b["id"]), "position": pos, "hp": hp})


# Random point in the neutral zone away from both spawn points (including partner spots), units on the field, other
# barrels and warned signature areas. Returns (-1, -1) when none is found.
func _pick_barrel_position(cfg: Dictionary) -> Vector2:
	var margin: float = float(cfg.get("spawn_margin", 0.0))
	var avoid: float = float(cfg.get("avoid_spawn_radius", 0.0))
	var r := barrel_radius()
	var lo := Vector2(margin, margin)
	var hi: Vector2 = arena.size - lo
	if hi.x <= lo.x or hi.y <= lo.y:
		return Vector2(-1, -1)
	for attempt in BARREL_SPAWN_ATTEMPTS:
		var p := Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y))
		var ok := true
		for side in sides:
			if p.distance_to(arena.spawn_point(side)) < avoid or p.distance_to(arena.partner_spawn_point(side)) < avoid:
				ok = false
		for u in all_on_field_units():
			if p.distance_to(u.position) < u.radius + r + BARREL_UNIT_GAP:
				ok = false
		for b in barrels:
			if p.distance_to(Vector2(b["position"])) < r * 2.0 + BARREL_UNIT_GAP:
				ok = false
		for t in telegraphs:
			if telegraph_depth(t, p, r) > 0.0:
				ok = false
		if ok:
			return p
	return Vector2(-1, -1)


# ---------------------------------------------------------------- internals

# Faint handling. Event order within a tick: damage (already sent) -> unit_fainted -> partner_returned ->
# unit_swapped(forced). Each phase goes in `sides` order, then roster order, so simultaneous faints are deterministic.
# The result is decided at the end of step. A fainted active unit is replaced by a living benched non-partner; if only
# the partner is left, it is promoted. A side without living units has active "" while its teammate fights on.
func _process_faints() -> void:
	var newly: Array = []
	for side in sides:
		for uid in teams.get(side, []) + guests.get(side, []):
			var u = units[uid]
			if u.hp <= 0 and u.is_on_field():
				newly.append(u)
	if newly.is_empty():
		return
	for u in newly:
		_cancel_unit_telegraphs(u, "fainted", true)
		_clear_shield(u)
		clear_statuses(u, "faint")
		identity.on_leave(self, u, "faint")
		u.current_move_id = ""
		u.action_time_left = 0.0
		u.velocity = Vector2.ZERO
		_emit("unit_fainted", {"unit_id": u.id, "side": u.side})
		set_unit_state(u, "fainted", "")
		_unit_ai.forget(u.id)
		rules.remove_signature_cards(u.side, u.id)
	for side in sides:
		var pid := String(partner.get(side, ""))
		if pid != "" and units[pid].state == "fainted":
			return_partner(side, "fainted")
	for side in sides:
		var aid := String(active.get(side, ""))
		if aid == "" or units[aid].state != "fainted":
			continue
		var next_id := pick_swap_target(side, "")
		if next_id != "":
			swap_in(side, next_id, true)
		elif String(partner.get(side, "")) != "" and not is_guest(String(partner[side])):
			var pid := String(partner[side])
			return_partner(side, "promoted")
			swap_in(side, pid, true)
		else:
			active[side] = ""


# Makes a unit faint immediately, in the usual order. Used by tests.
func _on_fainted(u) -> void:
	u.hp = 0
	_process_faints()


func _tick_terrain() -> void:
	if terrain == "neutral":
		return
	terrain_time_left -= tick_delta
	if terrain_time_left <= TIME_EPSILON:
		var old := terrain
		terrain = "neutral"
		terrain_time_left = 0.0
		_emit("terrain_expired", {"terrain": old})


func _tick_shields() -> void:
	for u in all_on_field_units():
		if not u.has_shield():
			continue
		if u.shield_time_left - tick_delta <= TIME_EPSILON:
			_clear_shield(u)
		else:
			u.shield_time_left -= tick_delta


# Safety net: overlapping units each move back half way, except that a channelling unit stays and the other yields.
# Unit AI already slides around bodies, so this rarely triggers.
func _separate_units() -> void:
	var on_field := all_on_field_units()
	for i in on_field.size():
		for j in range(i + 1, on_field.size()):
			var a = on_field[i]
			var b = on_field[j]
			var diff: Vector2 = b.position - a.position
			var min_d: float = a.radius + b.radius
			var dist: float = diff.length()
			if dist >= min_d:
				continue
			var n: Vector2 = diff / dist if dist > 0.0001 else Vector2.RIGHT
			var overlap: float = min_d - dist
			var share_a := 0.5
			if a.state == "channeling" and b.state != "channeling":
				share_a = 0.0
			elif b.state == "channeling" and a.state != "channeling":
				share_a = 1.0
			if share_a > 0.0:
				a.position = arena.clamp_unit(a.position - n * overlap * share_a, a.radius)
			if share_a < 1.0:
				b.position = arena.clamp_unit(b.position + n * overlap * (1.0 - share_a), b.radius)


# Trace every shot to its first possible impact. Opposing shots can only clash
# before either would have hit a unit, barrel, or wall.
func _update_projectiles() -> void:
	if projectiles.is_empty():
		return
	var paths: Array = []
	var forks: Array = []
	var hit_any := bool(config.section("projectiles").get("hit_any_enemy", true))
	for p in projectiles:
		if p["ended"]:
			continue
		var velocity: Vector2 = p["velocity"]
		if String(p.get("form", "")) != "":
			var profile: Dictionary = config.attack_pattern(String(p["form"]), String(p["move_id"]))
			if float(p["age"]) + TIME_EPSILON < float(p.get("hold_seconds", 0.0)):
				p["age"] = float(p["age"]) + tick_delta
				if float(p["hold_seconds"]) > 0.14 and float(p["age"]) + TIME_EPSILON >= float(p["hold_seconds"]):
					_emit("fox_flame_released", {"unit_id": p["owner_id"], "position": p["position"],
						"direction": velocity.normalized()})
				continue
			if p.get("pattern", "") == "fork" and float(p["age"]) + TIME_EPSILON >= float(profile["split_after"]):
				forks.append({"shot": p, "profile": profile})
				continue
			velocity = AttackPatterns.steer(self, p, profile, tick_delta)
			p["velocity"] = velocity
			p["age"] = float(p.get("age", 0.0)) + tick_delta
			if velocity.is_zero_approx():
				_end_projectile(p, p["position"], "returned", "")
				continue
		var from: Vector2 = p["position"]
		var distance := minf(velocity.length() * tick_delta, maxf(float(p["travel_left"]), 0.0))
		var to := from + velocity.normalized() * distance
		paths.append({"projectile": p, "from": from, "to": to, "distance": distance,
			"impact": _trace_projectile(p, from, to, hit_any)})
	_resolve_projectile_clashes(paths)
	var targets_changed := false
	for path in paths:
		var p: Dictionary = path["projectile"]
		if is_over or p["ended"]:
			continue
		var from: Vector2 = path["from"]
		var to: Vector2 = path["to"]
		# An earlier hit may have made a target or barrel unavailable.
		var impact: Dictionary = _trace_projectile(p, from, to, hit_any) if targets_changed else path["impact"]
		var reason: String = impact["reason"]
		var point := from.lerp(to, float(impact["t"])) if reason != "" else to
		if p.has("dodge_origins"):
			_report_projectile_dodges(p, from, point, impact["unit"])
		if reason != "":
			if reason == "reaction_object":
				_end_projectile(p, point, "field_obstacle", "")
				UltimatePatterns.hit_reaction_with_shot(self, impact["object"])
				targets_changed = true
				continue
			if reason == "reflect_stance":
				_reflect_in_stance(p, point, impact["stance"])
				targets_changed = true
				continue
			if reason == "crosswind":
				_bend_projectile_in_crosswind(p, point, impact["field"])
				continue
			if reason == "bounds":
				var profile: Dictionary = config.attack_pattern(String(p.get("form", "")), String(p["move_id"]))
				if profile.get("retrace", false) and not p.get("return_pass", false):
					p["position"] = point.move_toward(p["return_origin"], 1.0)
					AttackPatterns.turn_tide_arc(self, p, profile)
					continue
				if profile.get("wall_split", false):
					_split_projectile_at_wall(p, point, profile)
					continue
				if int(p.get("bounces", 0)) > 0:
					_bounce_projectile(p, point)
					continue
			var target = impact["unit"]
			var barrel: Dictionary = impact["barrel"]
			if target != null and target.has_status("mirror_wall") and can_reflect_projectile(p) \
					and not is_incapacitated(target) and not is_protected(target):
				p["position"] = point
				_deflect_projectile(p, target, "johto_chikorita_reflect", 0.88)
				continue
			if target != null and p.has("pierced_units"):
				p["pierced_units"][target.id] = true
				p["travel_left"] = maxf(0.0, float(p["travel_left"]) - from.distance_to(point))
				p["position"] = point
				_emit("projectile_pierced", {"move_id": p["move_id"], "position": point, "direction": p["velocity"]})
			else:
				_end_projectile(p, point, reason, target.id if target != null else "", String(barrel.get("id", "")))
			var owner = units.get(String(p["owner_id"]))
			if owner != null:
				var fp := int(bool(p.get("partner", false)))
				var scale := float(p.get("damage_scale", 1.0))
				if target != null:
					var units_before := all_on_field_units().size()
					var followup_style := String(p.get("followup_style", ""))
					var group := String(p.get("scatter_id", ""))
					var ledger: Dictionary = _scatter_hits.get(group, {})
					var hits := int(ledger.get(target.id, 0))
					if not group.is_empty():
						scale *= float(SCATTER_DAMAGE[mini(hits, SCATTER_DAMAGE.size() - 1)])
					var dealt := apply_hit(owner, target, String(p["move_id"]), false, fp, scale, followup_style == "",
						String(p.get("signature_cast_id", "")), to - from, false, followup_style)
					if not group.is_empty() and dealt > 0:
						ledger[target.id] = hits + 1
						_scatter_hits[group] = ledger
					if dealt > 0 and p.has("chime_beat"):
						_resolve_chime(ledger, p, owner, target)
					var push := float(config.move(String(p["move_id"])).get("impact_push", 0.0)) if hits == 0 else 0.0
					if dealt > 0 and push > 0.0 and target.is_alive():
						identity.push(self, target, owner, (to - from).normalized(), push, 0.14, "push")
					targets_changed = targets_changed or not target.is_targetable() or not owner.is_alive() or all_on_field_units().size() != units_before
				elif not barrel.is_empty():
					damage_barrel(barrel, maxi(1, roundi(float(barrel_damage(owner, String(p["move_id"]), fp)) * scale)), owner)
					targets_changed = targets_changed or int(barrel["hp"]) <= 0
			continue
		p["position"] = to
		p["travel_left"] = maxf(0.0, float(p["travel_left"]) - float(path["distance"]))
		if float(p["travel_left"]) <= TIME_EPSILON:
			_end_projectile(p, to, "range", "")
	if not is_over:
		for fork in forks:
			_split_projectile(fork["shot"], fork["profile"])
	_prune_projectiles()


func _resolve_chime(ledger: Dictionary, shot: Dictionary, owner, target) -> void:
	var key := "chime:" + String(target.id)
	var beat := int(shot["chime_beat"])
	var heard := int(ledger.get(key, 0))
	if beat == 0 or (heard & (1 << beat)) != 0:
		return
	ledger[key] = heard | (1 << beat)
	if int(ledger[key]) != 6 or target.state != "attacking" or target.action_time_left <= TIME_EPSILON:
		return
	var interrupted_move: String = target.current_move_id
	if interrupted_move.is_empty():
		return
	_begin_recovery(target, 0.36)
	_emit("chime_interrupted", {"unit_id": owner.id, "target_id": target.id, "side": owner.side,
		"move_id": shot["move_id"], "interrupted_move_id": interrupted_move, "position": target.position})


func _report_projectile_dodges(p: Dictionary, from: Vector2, to: Vector2, hit_unit) -> void:
	var origins: Dictionary = p["dodge_origins"]
	for id in origins.keys():
		var unit = units.get(id)
		if unit == null or unit == hit_unit or not unit.is_targetable() or same_team(unit.side, p["side"]):
			origins.erase(id)
			continue
		var start: Vector2 = origins[id]
		var radius: float = unit.radius + float(p.get("hit_radius", 0.0))
		if unit.position.distance_squared_to(start) < 36.0 or _segment_circle_t(from, to, start, radius) < 0.0:
			continue
		var heading := (to - from).normalized()
		if (start - to).dot(heading) > 0.0:
			continue
		if absf((unit.position - to).cross(heading)) <= radius and (unit.position - to).dot(heading) > 0.0:
			continue
		origins.erase(id)
		_unit_ai.note_skill_dodge(self, unit, String(p["owner_id"]), String(p["id"]), heading)
		_emit("projectile_dodged", {"unit_id": unit.id, "side": unit.side, "move_id": p["move_id"],
			"position": start, "direction": (to - from).normalized()})
	if origins.is_empty():
		p.erase("dodge_origins")


# Branches can hit, clash or be cut independently on the following tick.
# Moves with a center scale keep a weaker straight shot through the split.
func _split_projectile(p: Dictionary, profile: Dictionary) -> void:
	var point: Vector2 = p["position"]
	var velocity: Vector2 = p["velocity"]
	var angle := deg_to_rad(float(profile["split_spread"])) * 0.5
	var distance := float(p["travel_left"])
	_spawn_projectile_branches(p, point, velocity, angle, distance, float(profile["split_scale"]), 0.75)
	var center_scale := float(profile.get("split_center_scale", 0.0))
	if center_scale > 0.0:
		p["damage_scale"] = float(p["damage_scale"]) * center_scale
		p["split_center"] = true
		p["pattern"] = "dart"
		p["form"] = ""
	else:
		_end_projectile(p, point, "split", "")
	_emit("projectile_split", {"move_id": p["move_id"], "side": p["side"], "position": point, "direction": velocity.normalized()})


func _spawn_projectile_branches(p: Dictionary, point: Vector2, velocity: Vector2, angle: float, distance: float,
		scale: float, radius_scale: float, at_wall: bool = false) -> void:
	for sign in [-1.0, 1.0]:
		var branch := p.duplicate()
		branch.erase("dodge_origins")
		branch.erase("pierced_units")
		branch["split_child"] = true
		branch["id"] = "proj_%d" % _next_projectile_id
		_next_projectile_id += 1
		branch["position"] = point
		var heading := velocity.rotated(angle * sign)
		branch["velocity"] = _wall_reflection(point, heading) if at_wall else heading
		branch["damage_scale"] = float(p["damage_scale"]) * scale
		branch["hit_radius"] = float(p.get("hit_radius", 0.0)) * radius_scale
		branch["travel_left"] = distance
		branch["pattern"] = "dart"
		branch["form"] = ""
		branch["weight"] = 1
		if at_wall:
			branch["bounces"] = 0
			branch["return_origin"] = point
			branch["age"] = 0.0
		projectiles.append(branch)
		_emit("projectile_launched", {
			"projectile_id": branch["id"], "unit_id": p["owner_id"], "target_id": p["target_id"], "move_id": p["move_id"],
			"side": p["side"], "from": point, "to": point + Vector2(branch["velocity"]).normalized() * distance,
			"velocity": branch["velocity"], "pattern": "dart", "split_child": true,
		})


func _split_projectile_at_wall(p: Dictionary, point: Vector2, profile: Dictionary) -> void:
	var reflected := _wall_reflection(point, p["velocity"])
	var angle := deg_to_rad(float(profile["wall_split_spread"])) * 0.5
	_spawn_projectile_branches(p, point, reflected, angle, float(profile["wall_split_travel"]), float(profile["wall_split_scale"]), 0.5, true)
	_end_projectile(p, point, "bounds", "")
	_emit("projectile_split", {"move_id": p["move_id"], "side": p["side"], "position": point, "direction": reflected.normalized()})


func can_reflect_projectile(p: Dictionary) -> bool:
	return int(p.get("reflect_count", int(bool(p.get("deflected", false))))) < MAX_REFLECTIONS \
		and String(p.get("signature_cast_id", "")).is_empty()


func _deflect_projectile(p: Dictionary, defender, deflect_move: String, strength: float) -> void:
	var previous_owner: String = p["owner_id"]
	p.erase("dodge_origins")
	p.erase("pierced_units")
	p.erase("chime_beat")
	p["owner_id"] = defender.id
	p["target_id"] = previous_owner
	p["side"] = defender.side
	p["partner"] = defender.is_partner
	p["velocity"] = -Vector2(p["velocity"]) * 0.9
	var origin: Vector2 = p["position"]
	var source = units.get(previous_owner)
	if source != null and source.is_targetable():
		var direction: Vector2 = origin.direction_to(source.position)
		if not direction.is_zero_approx():
			p["velocity"] = direction * Vector2(p["velocity"]).length()
	var reach: float = origin.distance_to(source.position) + 30.0 if source != null and source.is_targetable() else 150.0
	p["travel_left"] = clampf(maxf(reach, float(p["travel_left"])), 110.0, 420.0)
	p["scatter_id"] = ""
	p["reflect_count"] = int(p.get("reflect_count", int(bool(p.get("deflected", false))))) + 1
	p["damage_scale"] = float(p.get("damage_scale", 1.0)) * strength
	p["pattern"] = "dart"
	p["hold_seconds"] = 0.0
	p["form"] = ""
	p["bounces"] = 0
	p["deflected"] = true
	_emit("projectile_deflected", {"projectile_id": p["id"], "move_id": deflect_move, "reply_move_id": p["move_id"],
		"unit_id": defender.id, "side": defender.side, "position": p["position"], "direction": Vector2(p["velocity"]).normalized(), "reflect_count": p["reflect_count"]})


func _trace_projectile(p: Dictionary, from: Vector2, to: Vector2, hit_any: bool) -> Dictionary:
	var best_t := INF
	var reason := ""
	var target = null
	var barrel := {}
	for cand in enemy_on_field_units(String(p["side"])):
		if not cand.is_targetable() or (not hit_any and cand.id != String(p["target_id"])) or p.get("pierced_units", {}).has(cand.id):
			continue
		var t := _segment_circle_t(from, to, cand.position, cand.radius + float(p.get("hit_radius", 0.0)))
		if t >= 0.0 and t < best_t:
			best_t = t
			reason = "unit"
			target = cand
	for b in barrels:
		if b["state"] != "landed" or int(b["hp"]) <= 0 or (not hit_any and String(b["id"]) != String(p["target_id"])):
			continue
		var t := _segment_circle_t(from, to, b["position"], barrel_radius())
		if t >= 0.0 and t < best_t:
			best_t = t
			reason = "barrel"
			target = null
			barrel = b
	var exit := _segment_exit_bounds_t(from, to)
	if exit >= 0.0 and exit < best_t:
		best_t = exit
		reason = "bounds"
		target = null
		barrel = {}
	var bend_field := {}
	if int(p.get("weight", 1)) == 1 and String(p.get("signature_cast_id", "")).is_empty():
		for field: Dictionary in field_zones:
			if not field.has("crosswind_id") or p.get("crosswind_fields", []).has(field["crosswind_id"]):
				continue
			var t := _segment_circle_t(from, to, field["center"], float(field["radius"]))
			if t >= 0.0 and t < best_t:
				best_t = t
				bend_field = field
	var guard := _trace_reflect_stance(p, from, to, best_t)
	var object_hit := _trace_reaction_objects(p, from, to, float(guard.get("t", best_t)))
	if not object_hit.is_empty():
		return object_hit
	if not guard.is_empty():
		return guard
	if not bend_field.is_empty():
		return {"t": best_t, "reason": "crosswind", "unit": null, "barrel": {}, "field": bend_field}
	return {"t": best_t, "reason": reason, "unit": target, "barrel": barrel}


func bend_light_shot(shot: Dictionary, direction: Vector2, event: String, move_id: String, side: String) -> void:
	var velocity: Vector2 = shot["velocity"]
	shot["velocity"] = direction * velocity.length()
	if shot["pattern"] in ["homing", "curve", "return", "fork"]:
		shot["form"] = ""
		shot["pattern"] = "dart"
	shot.erase("dodge_origins")
	_emit(event, {"move_id": move_id, "side": side, "position": shot["position"],
		"previous_direction": velocity.normalized(), "direction": direction})


func _trace_reaction_objects(p: Dictionary, from: Vector2, to: Vector2, limit: float) -> Dictionary:
	if not String(p.get("signature_cast_id", "")).is_empty():
		return {}
	var hit := {}
	for effect: Dictionary in ultimate_effects:
		if effect.get("spent", false):
			continue
		var kind: String = effect.get("pattern", "")
		if kind != UltimatePatterns.SPORE and (kind != UltimatePatterns.RIDGE or int(p.get("weight", 1)) != 1 or same_team(effect["side"], p["side"])):
			continue
		var t := _segment_circle_t(from, to, effect["center"], float(effect["radius"]))
		if t >= 0.0 and t < limit:
			hit = {"t": t, "reason": "reaction_object", "unit": null, "barrel": {}, "object": effect}
			limit = t
	return hit


func _trace_reflect_stance(p: Dictionary, from: Vector2, to: Vector2, limit: float) -> Dictionary:
	if int(p.get("weight", 1)) != 1 or not can_reflect_projectile(p):
		return {}
	var hit := {}
	for stance: Dictionary in ultimate_effects:
		if stance.get("pattern") != UltimatePatterns.REFLECT_STANCE or int(stance["charges"]) < 1 \
				or float(stance["age"]) + TIME_EPSILON < float(stance["ready_at"]) or same_team(stance["side"], p["side"]):
			continue
		var owner = units.get(stance["owner_id"])
		if owner == null or not owner.is_targetable() or is_incapacitated(owner) or owner.form_id != stance["form"]:
			continue
		var profile: Dictionary = config.attack_pattern(owner.form_id, stance["move_id"])
		var direction: Vector2 = stance["direction"]
		var coverage := deg_to_rad(float(profile["arc"]) * 0.5)
		var t := _segment_circle_t(from, to, owner.position, owner.radius + float(profile["reach"]))
		var approach: Vector2 = owner.position - from
		if t >= 0.0 and t < limit and approach.dot(to - from) > 0.0 \
				and absf(direction.angle_to(-approach)) <= coverage:
			hit = {"t": t, "reason": "reflect_stance", "unit": null, "barrel": {}, "stance": stance}
			limit = t
	return hit


func _reflect_in_stance(p: Dictionary, point: Vector2, stance: Dictionary) -> void:
	var owner = units[stance["owner_id"]]
	var profile: Dictionary = config.attack_pattern(owner.form_id, stance["move_id"])
	var source: String = p["owner_id"]
	stance["charges"] = int(stance["charges"]) - 1
	stance["ready_at"] = float(stance["age"]) + float(profile["reflect_interval"])
	p["position"] = point
	_deflect_projectile(p, owner, stance["move_id"], float(profile["reflect"]))
	note_projectile_cut(owner, stance["move_id"], source)
	_emit("reflect_stance_hit", {"unit_id": owner.id, "side": owner.side, "move_id": stance["move_id"],
		"position": point, "direction": stance["direction"], "charges": stance["charges"]})


func _bend_projectile_in_crosswind(p: Dictionary, point: Vector2, field: Dictionary) -> void:
	var visited: Array = p.get("crosswind_fields", [])
	p["crosswind_fields"] = visited + [field["crosswind_id"]]
	var velocity: Vector2 = p["velocity"]
	var previous := velocity.normalized()
	var angle := deg_to_rad(float(field["crosswind_deg"])) * previous.cross(Vector2(field["crosswind_axis"]))
	p["travel_left"] = maxf(0.0, float(p["travel_left"]) - point.distance_to(p["position"]))
	p["position"] = point
	p["velocity"] = velocity.rotated(angle)
	if absf(angle) > 0.01:
		p.erase("dodge_origins")
		_emit("projectile_wind_bent", {"projectile_id": p["id"], "move_id": field["move_id"],
			"position": point, "previous_direction": previous, "direction": Vector2(p["velocity"]).normalized()})


func _wall_reflection(point: Vector2, velocity: Vector2) -> Vector2:
	if (point.x <= 0.001 and velocity.x < 0.0) or (point.x >= arena.size.x - 0.001 and velocity.x > 0.0):
		velocity.x = -velocity.x
	if (point.y <= 0.001 and velocity.y < 0.0) or (point.y >= arena.size.y - 0.001 and velocity.y > 0.0):
		velocity.y = -velocity.y
	return velocity


func _bounce_projectile(p: Dictionary, point: Vector2) -> void:
	var velocity := _wall_reflection(point, p["velocity"])
	p["travel_left"] = maxf(0.0, float(p["travel_left"]) - point.distance_to(p["position"]))
	p["position"] = point.clamp(Vector2.ZERO, arena.size)
	p["velocity"] = velocity
	p["bounces"] = int(p["bounces"]) - 1
	p.erase("dodge_origins")
	_emit("projectile_ricochet", {"move_id": p["move_id"], "side": p["side"], "position": point,
		"direction": velocity.normalized()})


func _resolve_projectile_clashes(paths: Array) -> void:
	var crossings: Array = []
	for i in paths.size():
		var a: Dictionary = paths[i]
		var first: Dictionary = a["projectile"]
		if String(first.get("signature_cast_id", "")) != "":
			continue
		for j in range(i + 1, paths.size()):
			var b: Dictionary = paths[j]
			var second: Dictionary = b["projectile"]
			if same_team(String(first["side"]), String(second["side"])) or String(second.get("signature_cast_id", "")) != "":
				continue
			if String(first.get("pattern", "")) == "" and String(second.get("pattern", "")) == "":
				continue
			var radius := 7.0 + 0.45 * (float(first.get("hit_radius", 0.0)) + float(second.get("hit_radius", 0.0)))
			var t := _segment_circle_t(a["from"] - b["from"], a["to"] - b["to"], Vector2.ZERO, radius)
			if t >= 0.0 and t < minf(float(a["impact"]["t"]), float(b["impact"]["t"])):
				crossings.append({"t": t, "a": i, "b": j})
	crossings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["t"] != b["t"]:
			return a["t"] < b["t"]
		return a["a"] < b["a"] or (a["a"] == b["a"] and a["b"] < b["b"]))
	for crossing in crossings:
		var a: Dictionary = paths[crossing["a"]]
		var b: Dictionary = paths[crossing["b"]]
		var first: Dictionary = a["projectile"]
		var second: Dictionary = b["projectile"]
		if first["ended"] or second["ended"]:
			continue
		var pa: Vector2 = Vector2(a["from"]).lerp(a["to"], crossing["t"])
		var pb: Vector2 = Vector2(b["from"]).lerp(b["to"], crossing["t"])
		var aw := int(first.get("weight", 1))
		var bw := int(second.get("weight", 1))
		_apply_projectile_clash(first, pa, aw, bw)
		_apply_projectile_clash(second, pb, bw, aw)
		var event := {"move_id": first["move_id"], "reply_move_id": second["move_id"],
			"position": (pa + pb) * 0.5, "heavy": maxi(aw, bw) > 1}
		if first["move_id"] == "adventure_wind_break" and bw == 1:
			_mark_wind_wall_contact(event, first, pa)
		elif second["move_id"] == "adventure_wind_break" and aw == 1:
			_mark_wind_wall_contact(event, second, pb)
		_emit("projectile_clash", event)



func _mark_wind_wall_contact(event: Dictionary, wall: Dictionary, wall_at: Vector2) -> void:
	var direction := Vector2(wall["velocity"]).normalized()
	event["wind_projectile_id"] = wall["id"]
	event["direction"] = direction
	event["wind_offset"] = (Vector2(event["position"]) - wall_at).dot(direction.orthogonal()) / float(wall["hit_radius"])


func _apply_projectile_clash(p: Dictionary, point: Vector2, weight: int, opposing: int) -> void:
	if weight <= opposing:
		_end_projectile(p, point, "clash", "")
	else:
		p["weight"] = weight - opposing
		p["damage_scale"] = float(p.get("damage_scale", 1.0)) * 0.72


# Earliest parameter (0..1) at which segment a-b meets the circle: 0 if it starts inside, -1 if it misses.
static func _segment_circle_t(a: Vector2, b: Vector2, c: Vector2, r: float) -> float:
	var d: Vector2 = b - a
	var f: Vector2 = a - c
	var cc: float = f.dot(f) - r * r
	if cc <= 0.0:
		return 0.0
	var aa: float = d.dot(d)
	if aa < 0.000001:
		return -1.0
	var bb: float = 2.0 * f.dot(d)
	var disc: float = bb * bb - 4.0 * aa * cc
	if disc < 0.0:
		return -1.0
	var t: float = (-bb - sqrt(disc)) / (2.0 * aa)
	return t if t >= 0.0 and t <= 1.0 else -1.0


# Parameter (0..1) at which segment a-b leaves the arena, or -1.
func _segment_exit_bounds_t(a: Vector2, b: Vector2) -> float:
	var best := INF
	for axis in 2:
		var lo := 0.0
		var hi: float = arena.size[axis]
		var pa: float = a[axis]
		var pb: float = b[axis]
		if pb < lo and pb < pa:
			best = minf(best, (lo - pa) / (pb - pa))
		elif pb > hi and pb > pa:
			best = minf(best, (hi - pa) / (pb - pa))
	return clampf(best, 0.0, 1.0) if best != INF else -1.0


func _end_projectile(p: Dictionary, pos: Vector2, reason: String, unit_id: String, barrel_id: String = "") -> void:
	if bool(p["ended"]):
		return
	p["ended"] = true
	p["position"] = pos
	var event := {
		"projectile_id": String(p["id"]),
		"move_id": String(p["move_id"]),
		"owner_id": String(p["owner_id"]),
		"position": pos,
		"velocity": p["velocity"],
		"hit": reason == "unit",
		"reason": reason,
		"unit_id": unit_id,
		"barrel_id": barrel_id,
	}
	if p.get("shape") == "water_wall":
		var velocity: Vector2 = p["velocity"]
		event["trail_from"] = pos - velocity.normalized() * 35.0 if p.get("deflected", false) else p["return_origin"]
		event["hit_radius"] = p["hit_radius"]
	_emit("projectile_ended", event)


func _prune_projectiles() -> void:
	var keep: Array = []
	for p in projectiles:
		if not bool(p["ended"]):
			keep.append(p)
	projectiles = keep
	if not _scatter_hits.is_empty():
		var live := {}
		for shot in projectiles + bubble_bursts:
			live[shot.get("scatter_id", "")] = true
		for unit in all_on_field_units():
			var follow: Dictionary = unit.identity_state.get("move_followup", {}).get("pending", {})
			if follow.has("scatter_id"):
				live[follow["scatter_id"]] = true
		for group in _scatter_hits.keys():
			if not live.has(group):
				_scatter_hits.erase(group)


# Queues a regular move's delayed area. The area is fixed now and resolved when the warning runs out.
func queue_attack_pattern(u, move_id: String, shape: Dictionary, profile: Dictionary, delay: float) -> void:
	var tele := shape.duplicate()
	tele.merge({"id": "tel_%d" % _next_telegraph_id, "unit_id": u.id, "side": u.side, "move_id": move_id,
		"form": u.form_id, "pattern": profile["kind"], "partner": u.is_partner,
		"time_left": delay, "windup": delay})
	_next_telegraph_id += 1
	telegraphs.append(tele)
	_emit("attack_pattern_warning", tele.duplicate())


func _update_telegraphs() -> void:
	if telegraphs.is_empty():
		return
	var due: Array = []
	var keep: Array = []
	for t in telegraphs:
		var left: float = float(t["time_left"]) - tick_delta
		t["time_left"] = left if left > TIME_EPSILON else 0.0
		if left <= TIME_EPSILON:
			due.append(t)
		else:
			keep.append(t)
	telegraphs = keep
	for t in due:
		if is_over:
			return
		if t.get("spent", false):
			continue
		if t.get("pattern") == "beam" or _is_guardable_beam(t):
			_try_beam_clash(t, due)
		if not t.get("spent", false):
			_release_telegraph(t)


func _is_guardable_beam(tele: Dictionary) -> bool:
	return not tele.has("pattern") and tele.get("shape") == "line" and bool(config.move(tele["move_id"]).get("beam_guardable", false))


func _release_telegraph(tele: Dictionary) -> void:
	if tele.has("pattern"):
		_resolve_attack_pattern(tele)
	else:
		_resolve_signature(tele)


func _resolve_attack_pattern(tele: Dictionary) -> void:
	var caster = units.get(String(tele["unit_id"]))
	if caster == null:
		return
	var kind: String = tele["pattern"]
	if kind != "bomb" and (not caster.is_on_field() or is_incapacitated(caster) or caster.form_id != tele["form"]):
		return
	if kind == "combo" and caster.position.distance_to(tele["origin"]) > 18.0:
		return
	if tele.has("clash_id"):
		_emit("attack_pattern_resolved", tele.duplicate())
		return
	var profile: Dictionary = config.attack_pattern(String(tele["form"]), String(tele["move_id"]))
	if tele.get("dash_trail", false):
		profile = {"kind": "thrust", "scale": float(profile["trail"]["scale"])}
	if not profile.is_empty():
		if kind == "beam":
			_report_beam_dodges(tele)
		AttackPatterns.strike(self, caster, String(tele["move_id"]), profile, tele, int(bool(tele.get("partner", false))))


func resolve_regular_pulse(caster, move_id: String, shape: Dictionary) -> void:
	var profile: Dictionary = config.attack_pattern(caster.form_id, move_id)
	if not profile.is_empty() and float(shape["length"]) > 0.0:
		AttackPatterns.strike(self, caster, move_id, profile, shape)


func _report_beam_dodges(lane: Dictionary) -> void:
	for target in enemy_on_field_units(String(lane["side"])):
		if target.is_targetable():
			_unit_ai.note_beam_passed(self, target, lane)


func _beam_caster(tele: Dictionary):
	var caster = units.get(String(tele["unit_id"]))
	if caster == null or not caster.is_on_field() or is_incapacitated(caster) or is_clashing(caster.id):
		return null
	if tele.has("form") and caster.form_id != tele["form"]:
		return null
	if not tele.has("pattern") and caster.state != "channeling":
		return null
	return caster


func _try_beam_clash(first: Dictionary, due: Array) -> void:
	var caster = _beam_caster(first)
	if caster == null:
		return
	var first_ultimate := not first.has("pattern")
	var adventure_clash: bool = not config.section("adventure_ultimates").is_empty()
	for second in due + telegraphs:
		var second_basic: bool = second.get("pattern") == "beam"
		if (not second_basic and ((first_ultimate and not adventure_clash) or not _is_guardable_beam(second))) \
				or second.get("spent", false) or same_team(first["side"], second["side"]):
			continue
		if float(second["time_left"]) > AttackPatterns.BEAM_CLASH_WINDOW + TIME_EPSILON:
			continue
		var rival = _beam_caster(second)
		if rival == null:
			continue
		var contact := AttackPatterns.beam_contact(first, second)
		if contact.x < 0.0 or contact.y < 0.0:
			continue
		_mark_beam_clash(first, second, caster, rival, contact, first_ultimate or not second_basic)
		if first_ultimate:
			first["channel_length"] = first["length"]
		if not second_basic:
			second["channel_length"] = second["length"]
		first["length"] = contact.x
		second["length"] = contact.y
		first["spent"] = true
		second["spent"] = true
		telegraphs.erase(second)
		_release_telegraph(first)
		_release_telegraph(second)
		return
	if not first_ultimate or adventure_clash:
		_try_guard_active_beam(first, caster)


func _try_guard_active_beam(beam: Dictionary, caster) -> void:
	for effect in ultimate_effects:
		if not bool(config.move(effect["move_id"]).get("beam_guardable", false)) or same_team(beam["side"], effect["side"]):
			continue
		var rival = units.get(String(effect["owner_id"]))
		if rival == null or not rival.is_on_field() or rival.state != "channeling" or is_incapacitated(rival):
			continue
		if UltimatePatterns.beam_guarded(effect) or is_clashing(rival.id):
			continue
		var geometry: Dictionary = UltimatePatterns.beam_geometry(effect) if effect.has("track_angle") else effect
		var contact := AttackPatterns.beam_contact(beam, geometry)
		if contact.x < 0.0 or contact.y < 0.0:
			continue
		_mark_beam_clash(beam, effect, caster, rival, contact, true)
		if not beam.has("pattern"):
			beam["channel_length"] = beam["length"]
		beam["length"] = contact.x
		effect["guard_length"] = contact.y
		effect["guard_until"] = float(effect["age"]) + float(beam["clash_hold"])
		return


func _mark_beam_clash(first: Dictionary, second: Dictionary, caster, rival, contact: Vector2, ultimate: bool) -> void:
	var point_a: Vector2 = first["origin"] + first["direction"] * contact.x
	var point_b: Vector2 = second["origin"] + second["direction"] * contact.y
	var point := (point_a + point_b) * 0.5
	var hold := AttackPatterns.BEAM_CLASH_HOLD
	var tuning: Dictionary = config.section("adventure_ultimates")
	var gap: float = caster.position.distance_to(rival.position)
	var spread := float(tuning.get("beam_clash_gap", 0.0)) - gap
	var retreat := spread > 1.0 and gap > 1.0
	if retreat:
		hold = float(tuning.get("beam_clash_hold", hold))
	var recoil_seconds := hold * 0.72
	hold += AttackPatterns.BEAM_CLASH_EXTRA_SECONDS
	for unit in [caster, rival]:
		if unit.state != "channeling" and unit.current_move_id.is_empty():
			_begin_recovery(unit, maxf(hold, unit.action_time_left))
	var event := {"move_id": first["move_id"], "reply_move_id": second["move_id"],
		"position": point, "direction": first["direction"], "hold": hold, "ultimate": ultimate,
		"caster_id": caster.id, "reply_id": rival.id, "unit_id": caster.id, "target_id": rival.id, "side": caster.side,
		"clash_id": "beam:" + String(first["id"]), "caster_position": caster.position, "reply_position": rival.position}
	event["strike_scales"] = [_clash_strike_scale(caster, String(first["move_id"]), 0),
		_clash_strike_scale(rival, String(second["move_id"]), int(second.get("pulse", 0)))]
	if retreat:
		var axis: Vector2 = caster.position.direction_to(rival.position)
		var room_a := _beam_retreat_room(caster, -axis)
		var room_b := _beam_retreat_room(rival, axis)
		var a := minf(room_a, maxf(spread * 0.5, spread - room_b))
		var b := minf(room_b, spread - a)
		identity.push(self, caster, rival, -axis, a, recoil_seconds, "beam_recoil")
		identity.push(self, rival, caster, axis, b, recoil_seconds, "beam_recoil")
		event["caster_position"] = caster.position - axis * a
		event["reply_position"] = rival.position + axis * b
	_start_battle_clash(event, "beam")
	for lane in [first, second]:
		lane["clash_point"] = point
		lane["clash_hold"] = hold
		lane["clash_retreat"] = true
		lane["clash_id"] = event["clash_id"]


func _beam_retreat_room(unit, direction: Vector2) -> float:
	var pos: Vector2 = unit.position
	var radius: float = unit.radius
	var limits: Vector2 = arena.size - Vector2.ONE * radius
	var x := INF if absf(direction.x) < TIME_EPSILON else ((limits.x if direction.x > 0.0 else radius) - pos.x) / direction.x
	var y := INF if absf(direction.y) < TIME_EPSILON else ((limits.y if direction.y > 0.0 else radius) - pos.y) / direction.y
	return maxf(0.0, minf(x, y))


func _resolve_signature(t: Dictionary) -> void:
	var caster = units.get(String(t["unit_id"]))
	var move: Dictionary = config.move(String(t["move_id"]))
	var paths: Array[Dictionary] = []
	var sweeps := move.has("beam_turn_deg")
	if sweeps:
		var lane := t.duplicate()
		lane["guarded"] = lane.has("clash_point")
		paths = UltimatePatterns.beam_paths(lane, move, arena.size)
	var hits: Array = []
	for target in enemy_on_field_units(String(t["side"])):
		var hit := UltimatePatterns.beams_reach(self, paths, target.position, target.radius) if sweeps else telegraph_depth(t, target.position, target.radius) > 0.0
		if target.is_targetable() and hit:
			hits.append(target)
	var hit_barrels: Array = []
	for b in barrels:
		var hit := UltimatePatterns.beams_reach(self, paths, b["position"], barrel_radius()) if sweeps else telegraph_depth(t, b["position"], barrel_radius()) > 0.0
		if String(b["state"]) == "landed" and hit:
			hit_barrels.append(b)
	var base_scale: float = UltimatePatterns.base_damage_scale(move)
	if t.has("clash_id") or String(move.get("ultimate_target", "")) in ["self_buff", "time_room"] or int(move.get("heal_pulse_count", 0)) > 0:
		hits.clear()
		hit_barrels.clear()
	var hit_ids: Array = []
	if base_scale > 0.0:
		for h in hits:
			hit_ids.append(h.id)
	if caster != null and caster.state == "channeling":
		caster.current_move_id = ""
		caster.action_time_left = 0.0
		set_unit_state(caster, "idle", "")
	var recoil := 0
	if caster != null and caster.is_alive() and not training_mode:
		var fraction := clampf(float(move.get("self_recoil_pct", 0.0)), 0.0, 0.35)
		if fraction > 0.0:
			recoil = mini(caster.hp - 1, roundi(float(caster.max_hp) * fraction))
			caster.hp -= recoil
	_emit("signature_resolved", {
		"telegraph_id": String(t["id"]),
		"unit_id": String(t["unit_id"]),
		"side": String(t["side"]),
		"move_id": String(t["move_id"]),
		"hit_ids": hit_ids,
		"form": caster.form_id if caster != null else "",
		"geometry": t.duplicate(),
		"deferred_impact": base_scale <= 0.0,
		"self_recoil": recoil,
	})
	if caster == null:
		return
	identity.on_cast(self, caster, String(t["move_id"]))
	if base_scale > 0.0 and _is_guardable_beam(t):
		_report_beam_dodges(t)
	# Signatures whose warning deals no damage (base_scale = 0, e.g. Earthquake) fire signature_hit from their damaging
	# pulse instead (UltimatePatterns.pulse).
	if base_scale > 0.0:
		for h in hits:
			if apply_hit(caster, h, String(t["move_id"]), true, -1, base_scale, true, String(t["id"])) > 0:
				identity.on_signature_hit(self, caster, h, String(t["move_id"]))
		for b in hit_barrels:
			damage_barrel(b, barrel_damage(caster, String(t["move_id"])), caster)
	UltimatePatterns.activate(self, caster, t)
	_process_faints()


func _apply_terrain_heal() -> void:
	var pct: float = float(config.terrain(terrain).get("heal_per_second_pct", 0.0))
	if pct <= 0.0:
		return
	for u in all_on_field_units():
		if not u.is_alive():
			continue
		if not u.has_type(terrain) or u.hp >= u.max_hp:
			u.heal_carry = 0.0
			continue
		u.heal_carry += float(u.max_hp) * pct * tick_delta
		var amount := int(floor(u.heal_carry))
		if amount < 1:
			continue
		u.heal_carry -= float(amount)
		heal_unit(u, amount, "", "", true)


# velocity = movement over the last tick / dt; zero for units off the field.
func _update_velocities() -> void:
	for uid in units:
		var u = units[uid]
		var prev: Vector2 = _prev_positions.get(uid, u.position)
		u.velocity = (u.position - prev) / tick_delta if u.is_on_field() else Vector2.ZERO
		_prev_positions[uid] = u.position


# Victory is per team: a team without living units loses, and both on the same tick is a draw. On timeout the team with
# the higher sum of HP fractions wins.
func _check_end() -> void:
	if is_over or training_mode:
		return
	var alive_a := team_has_alive("A")
	var alive_b := team_has_alive("B")
	if not alive_a and not alive_b:
		_end("draw", "knockout")
	elif not alive_a:
		_end("B", "knockout")
	elif not alive_b:
		_end("A", "knockout")
	elif elapsed >= config.get_float("sim", "match_time_limit", 180.0) - TIME_EPSILON:
		var diff: float = team_hp_score("A") - team_hp_score("B")
		if absf(diff) < 0.000001:
			_end("draw", "time_limit")
		else:
			_end("A" if diff > 0.0 else "B", "time_limit")


# Sum of the team's remaining HP fractions, for the timeout decision.
func team_hp_score(team: String) -> float:
	var total := 0.0
	for side in team_sides(team):
		for uid in teams.get(side, []):
			total += units[uid].hp_ratio()
	return total


# Winning team -> `winner`: its side in 1v1, the team id in team modes, or "draw".
func _winner_label(team: String) -> String:
	if team == "draw" or is_team_mode():
		return team
	var ss := team_sides(team)
	return String(ss[0]) if not ss.is_empty() else team


func _end(p_winner_team: String, reason: String) -> void:
	is_over = true
	winner_team = p_winner_team
	winner = _winner_label(p_winner_team)
	end_reason = reason
	for p in projectiles:
		_end_projectile(p, p["position"], "range", "")
	_prune_projectiles()
	bubble_bursts.clear()
	battle_clashes.clear()
	telegraphs = []
	for side in sides:
		if String(partner.get(side, "")) != "" and units[String(partner[side])].is_alive():
			return_partner(side, "battle_over")
	# Living units on the field stop attacking.
	for side in sides:
		var u = get_active_unit(side)
		if u != null and u.is_alive() and u.is_on_field():
			u.current_move_id = ""
			u.action_time_left = 0.0
			u.velocity = Vector2.ZERO
			set_unit_state(u, "idle", "")
	_emit("battle_ended", {"winner": winner, "reason": reason, "winner_team": winner_team})


# In team modes an event with a side also carries its team; 1v1 events do not.
func _emit(type: String, fields: Dictionary) -> void:
	battle_report.record(type, fields, config)
	# Every direct hit, including signatures and counters, counts as recent. Damage over time does not refresh it.
	if type == "damage" and int(fields.get("amount", 0)) > 0 and not bool(fields.get("periodic", false)):
		var target = units.get(String(fields.get("target_id", "")))
		var source = units.get(String(fields.get("source_id", "")))
		if target != null and source != null and not same_team(target.side, source.side):
			target.last_direct_hit_tick = tick
	var ev := {"type": type, "time": elapsed, "tick": tick}
	ev.merge(fields)
	if type == "battle_ended":
		ev["battle_report"] = battle_report.summary().duplicate(true)
	if is_team_mode() and ev.has("side") and not ev.has("team"):
		ev["team"] = team_of(String(ev["side"]))
	_events.append(ev)


# ---------------------------------------------------------------- snapshots

# Contains only JSON types and Vector2. `hand` holds viewer_side's cards only (empty for "" or an unknown side; the
# standing swap card comes first), and viewer_side tells load_snapshot whose hand it is.
# units.*.statuses is {status_id: {time_left, stacks}}; immunities maps immune tag -> seconds left.
func snapshot(viewer_side: String) -> Dictionary:
	var us := {}
	for uid in units:
		var u = units[uid]
		us[uid] = {
			"id": u.id,
			"side": u.side,
			"team": u.team,
			"slot": u.slot,
			"creature_id": u.creature_id,
			"hp": u.hp,
			"max_hp": u.max_hp,
			"position": u.position,
			"facing": u.facing,
			"velocity": u.velocity,
			"state": u.state,
			"target_id": u.target_id,
			"current_move_id": u.current_move_id,
			"action_time_left": u.action_time_left,
			"action_cooldown": u.action_cooldown,
			"last_direct_hit_tick": u.last_direct_hit_tick,
			"move_cooldowns": u.move_cooldowns.duplicate(),
			"shield_time_left": u.shield_time_left,
			"shield_move_id": u.shield_move_id,
			"shield_reduction": u.shield_reduction if u.has_shield() else 0.0,
			"signature_charge": u.signature_charge,
			"signature_cooldown": u.signature_cooldown,
			"role": u.role,
			"evolution_stage": u.evolution_stage,
			"max_evolution_stage": u.max_evolution_stage,
			"is_partner": u.is_partner,
			"partner_time_left": u.partner_time_left,
			"partner_skill_used": u.partner_skill_used,
			"partner_cooldown": u.partner_cooldown,
			"statuses": u.status_view(),
			"immunities": u.status_immune.duplicate(),
			"signature_ready_time": u.signature_ready_time,
			"visual_scale": u.visual_scale,
			"radius": u.radius,
			# Role, stance, movement style, form and identity runtime state.
			"stance": u.stance,
			"move_style": u.move_style,
			"form": u.form_id,
			"identity_key": u.identity_key,
			"identity_state": u.identity_state.duplicate(true),
		}
		# Written only when a multiplier differs from 1, so default snapshots stay byte-identical. hp / max_hp are already
		# final values.
		if u.has_stat_bonus():
			us[uid]["stat_mult"] = u.stat_bonus_view()
	var teams_out := {}
	for side in teams:
		var roster: Array = []
		for uid in teams[side]:
			roster.append(String(uid))
		teams_out[side] = roster
	var projs: Array = []
	for p in projectiles:
		projs.append({
			"id": String(p["id"]),
			"move_id": String(p["move_id"]),
			"owner_id": String(p["owner_id"]),
			"side": String(p["side"]),
			"position": p["position"],
			"velocity": p["velocity"],
			"travel_left": float(p["travel_left"]),
			# Lets hits resolve the same after a reconnect (partner multiplier, intended target).
			"target_id": String(p.get("target_id", "")),
			"partner": bool(p.get("partner", false)),
			"damage_scale": float(p.get("damage_scale", 1.0)),
			"hit_radius": float(p.get("hit_radius", 0.0)),
			"split_child": bool(p.get("split_child", false)),
			"split_center": bool(p.get("split_center", false)),
			"signature_cast_id": String(p.get("signature_cast_id", "")),
			"pattern": String(p.get("pattern", "")),
			"form": String(p.get("form", "")),
			"shape": String(p.get("shape", "")),
			"hold_seconds": float(p.get("hold_seconds", 0.14 if p.get("pattern") == "fox_fire" else 0.0)),
			"followup_style": String(p.get("followup_style", "")),
			"age": float(p.get("age", 0.0)),
			"weight": int(p.get("weight", 1)),
			"bounces": int(p.get("bounces", 0)),
			"deflected": bool(p.get("deflected", false)),
			"scatter_id": String(p.get("scatter_id", "")),
			"reflect_count": int(p.get("reflect_count", int(bool(p.get("deflected", false))))),
			"return_origin": p.get("return_origin", Vector2.ZERO),
		})
		if p.has("pierced_units"):
			projs.back()["pierced_units"] = p["pierced_units"].duplicate()
		if p.has("crosswind_fields"):
			projs.back()["crosswind_fields"] = p["crosswind_fields"].duplicate()
		if p.has("chime_beat"):
			projs.back()["chime_beat"] = p["chime_beat"]
		if p.has("return_pass"):
			projs.back()["return_pass"] = p["return_pass"]
	var teles: Array = []
	for t in telegraphs:
		teles.append((t as Dictionary).duplicate())
	var bars: Array = []
	for b in barrels:
		bars.append((b as Dictionary).duplicate())
	var sides_out := {}
	for side in sides:
		sides_out[side] = get_side_state(side)
	var viewer := viewer_side if sides.has(viewer_side) else ""
	var order: Array = []
	for side in sides:
		order.append(side)
	var out := {
		"mode": mode,
		"side_order": order,
		"side_teams": side_teams.duplicate(),
		"tick": tick,
		"elapsed": elapsed,
		"terrain": terrain,
		"terrain_time_left": terrain_time_left,
		"is_over": is_over,
		"winner": winner,
		"winner_team": winner_team,
		"end_reason": end_reason,
		"battle_report": battle_report.snapshot(),
		"teams": teams_out,
		"active": active.duplicate(),
		"partner": partner.duplicate(),
		"guests": guests.duplicate(true),
		"support": support.duplicate(true),
		"units": us,
		"projectiles": projs,
		"scatter_hits": _scatter_hits.duplicate(true),
		"next_projectile_id": _next_projectile_id,
		"next_telegraph_id": _next_telegraph_id,
		"bubble_bursts": bubble_bursts.duplicate(true),
		"telegraphs": teles,
		"barrels": bars,
		"zones": identity.zones_view(self),
		"ultimate_effects": ultimate_effects.duplicate(true),
		"battle_clashes": battle_clashes.duplicate(true),
		"field_zones": field_zones.duplicate(true),
		"zones_next_id": identity.next_zone_id,
		"sides": sides_out,
		"hand": rules.get_hand(viewer) if viewer != "" else [],
		"viewer_side": viewer,
		"partner_cards": partner_cards_enabled,
	}
	# Only story battles carry this field; other snapshots stay byte-identical.
	if story != null:
		out["story"] = story.view(self)
	if gym != null:
		out["gym"] = gym.view(self)
	return out


# Client mirror: overwrites the state from a snapshot without advancing, and drops events created during construction.
# JSON turns integers into floats, so every value is converted here. Stage-dependent stats and moves are rebuilt from
# the config. Seats follow the snapshot, so a mirror built as 1v1 can load a 2v2 match; snapshots without seats are 1v1.
func load_snapshot(snap: Dictionary) -> void:
	# Must precede the seats: dealing standing cards to a new seat depends on it.
	partner_cards_enabled = bool(snap.get("partner_cards", true))
	_load_seats(snap)
	tick = int(snap.get("tick", 0))
	elapsed = float(snap.get("elapsed", 0.0))
	terrain = String(snap.get("terrain", "neutral"))
	terrain_time_left = float(snap.get("terrain_time_left", 0.0))
	is_over = bool(snap.get("is_over", false))
	winner = String(snap.get("winner", ""))
	end_reason = String(snap.get("end_reason", ""))
	story_view = snap["story"] if snap.get("story") is Dictionary else {}
	gym_view = snap["gym"] if snap.get("gym") is Dictionary else {}
	winner_team = String(snap.get("winner_team", ""))
	if winner_team == "" and winner != "":
		winner_team = winner if winner == "draw" or TEAM_IDS.has(winner) else team_of(winner)
	var teams_snap: Dictionary = snap.get("teams", {}) if snap.get("teams", {}) is Dictionary else {}
	teams = {}
	for side in sides:
		var roster: Array[String] = []
		var ids: Variant = teams_snap.get(side, [])
		if ids is Array:
			for uid in ids:
				roster.append(String(uid))
		teams[side] = roster
	var active_snap: Dictionary = snap.get("active", {}) if snap.get("active", {}) is Dictionary else {}
	var partner_snap: Dictionary = snap.get("partner", {}) if snap.get("partner", {}) is Dictionary else {}
	active = {}
	partner = {}
	for side in sides:
		active[side] = String(active_snap.get(side, ""))
		partner[side] = String(partner_snap.get(side, ""))
	guests = {}
	support = {}
	var guests_snap: Dictionary = snap.get("guests", {}) if snap.get("guests", {}) is Dictionary else {}
	var support_snap: Dictionary = snap.get("support", {}) if snap.get("support", {}) is Dictionary else {}
	for side in sides:
		if guests_snap.get(side, null) is Array:
			var ids: Array[String] = []
			for gid in guests_snap[side]:
				ids.append(String(gid))
			guests[side] = ids
		if support_snap.get(side, null) is Dictionary:
			var sp: Dictionary = support_snap[side]
			support[side] = {"pokeballs": int(sp.get("pokeballs", 0)), "progress": float(sp.get("progress", 0.0))}
	var units_snap: Dictionary = snap.get("units", {}) if snap.get("units", {}) is Dictionary else {}
	var shield_cut: float = float(config.card("shield").get("damage_reduction", 0.0))
	for uid in units.keys():
		if not units_snap.has(uid):
			units.erase(uid)
			_prev_positions.erase(uid)
			_unit_ai.forget(uid)
	for key in units_snap:
		var uid := String(key)
		var d: Dictionary = units_snap[key]
		var u = units.get(uid)
		var cid := String(d.get("creature_id", ""))
		if u == null or u.creature_id != cid:
			u = BattleUnit.new()
			u.setup(uid, String(d.get("side", "")), int(d.get("slot", 0)), cid, config.creature(cid), _scale_defaults())
			units[uid] = u
		u.side = String(d.get("side", u.side))
		u.team = String(d.get("team", team_of(u.side)))
		u.slot = int(d.get("slot", u.slot))
		# Restore the seat bonus (attack and defense follow from it), or reset it when absent.
		var sm_snap: Dictionary = d.get("stat_mult", {}) if d.get("stat_mult", {}) is Dictionary else {}
		u.bonus_hp_mult = clampf(float(sm_snap.get("hp", 1.0)), SEAT_STAT_MULT_MIN, SEAT_STAT_MULT_MAX)
		u.bonus_attack_mult = clampf(float(sm_snap.get("attack", 1.0)), SEAT_STAT_MULT_MIN, SEAT_STAT_MULT_MAX)
		u.bonus_defense_mult = clampf(float(sm_snap.get("defense", 1.0)), SEAT_STAT_MULT_MIN, SEAT_STAT_MULT_MAX)
		u.apply_stage(config.creature(cid), int(d.get("evolution_stage", 1)))
		u.max_evolution_stage = int(d.get("max_evolution_stage", u.max_evolution_stage))
		if d.has("radius"):
			u.radius = float(d["radius"])
		if d.has("visual_scale"):
			u.visual_scale = float(d["visual_scale"])
		u.role = String(d.get("role", u.role))
		u.stance = String(d.get("stance", u.stance))
		u.move_style = String(d.get("move_style", u.move_style))
		u.identity_state = IdentityRules.normalize_state(d.get("identity_state", {}))
		u.hp = int(d.get("hp", u.hp))
		u.max_hp = int(d.get("max_hp", u.max_hp))
		u.position = _vec(d.get("position"))
		u.facing = _vec(d.get("facing"))
		u.velocity = _vec(d.get("velocity"))
		u.state = String(d.get("state", u.state))
		u.target_id = String(d.get("target_id", ""))
		u.current_move_id = String(d.get("current_move_id", ""))
		u.action_time_left = float(d.get("action_time_left", 0.0))
		u.action_cooldown = maxf(0.0, float(d.get("action_cooldown", 0.0)))
		u.last_direct_hit_tick = clampi(int(d.get("last_direct_hit_tick", -1)), -1, tick)
		var move_cds: Variant = d.get("move_cooldowns", {})
		if move_cds is Dictionary:
			for move_id in u.move_ids:
				u.move_cooldowns[move_id] = maxf(0.0, float((move_cds as Dictionary).get(move_id, 0.0)))
		u.shield_time_left = float(d.get("shield_time_left", 0.0))
		u.shield_move_id = String(d.get("shield_move_id", "")) if u.has_shield() else ""
		# Actual reduction, since guard and identity shields differ from the shield card; older snapshots imply the card's.
		u.shield_reduction = (float(d.get("shield_reduction", shield_cut)) if u.shield_time_left > 0.0 else 0.0)
		u.signature_charge = float(d.get("signature_charge", 0.0))
		u.signature_cooldown = float(d.get("signature_cooldown", 0.0))
		u.is_partner = bool(d.get("is_partner", false))
		u.partner_time_left = float(d.get("partner_time_left", 0.0))
		u.partner_skill_used = bool(d.get("partner_skill_used", false))
		u.partner_cooldown = float(d.get("partner_cooldown", 0.0))
		u.signature_ready_time = float(d.get("signature_ready_time", 0.0))
		u.statuses.clear()
		u.status_sources.clear()
		u.status_carry.clear()
		u.status_stacks.clear()
		u.status_immune.clear()
		u.control_stop_left = 0.0
		var st_snap: Variant = d.get("statuses", {})
		if st_snap is Dictionary:
			for sid in st_snap:
				var sv: Variant = (st_snap as Dictionary)[sid]
				# {time_left, stacks}; older snapshots hold the remaining seconds.
				if sv is Dictionary:
					u.statuses[String(sid)] = float((sv as Dictionary).get("time_left", 0.0))
					u.status_stacks[String(sid)] = maxi(1, int((sv as Dictionary).get("stacks", 1)))
					# `source` is the move id, which views use to restore per-move effects. source_id is "" in older snapshots.
					# by_partner is present only when true and keeps the partner multiplier on lasting effects.
					u.status_sources[String(sid)] = {"source_id": String((sv as Dictionary).get("source_id", "")), "move_id": String((sv as Dictionary).get("source", "")),
						"by_partner": bool((sv as Dictionary).get("by_partner", false))}
				else:
					u.statuses[String(sid)] = float(sv)
					u.status_stacks[String(sid)] = 1
		var im_snap: Variant = d.get("immunities", {})
		if im_snap is Dictionary:
			for tag in im_snap:
				u.status_immune[String(tag)] = float((im_snap as Dictionary)[tag])
		_prev_positions[uid] = u.position
	projectiles = []
	_scatter_hits = Dictionary(snap.get("scatter_hits", {})).duplicate(true)
	_next_projectile_id = int(snap.get("next_projectile_id", 1))
	_next_telegraph_id = int(snap.get("next_telegraph_id", 1))
	bubble_bursts = []
	for item in snap.get("bubble_bursts", []):
		if item is Dictionary:
			var burst: Dictionary = item
			bubble_bursts.append({"owner_id": String(burst.get("owner_id", "")), "move_id": String(burst.get("move_id", "")),
				"target_id": String(burst.get("target_id", "")), "target_unit": bool(burst.get("target_unit", true)),
				"aim": _vec(burst.get("aim")), "shot": int(burst.get("shot", 0)), "form": String(burst.get("form", "")), "scatter_id": String(burst.get("scatter_id", "")),
				"count": int(burst.get("count", 4)), "interval": float(burst.get("interval", 0.24)),
				"time_left": float(burst.get("time_left", 0.0))})
	for item in snap.get("projectiles", []):
		var p: Dictionary = item
		_next_projectile_id = maxi(_next_projectile_id, String(p.get("id", "")).get_slice("_", 1).to_int() + 1)
		projectiles.append({
			"id": String(p.get("id", "")),
			"move_id": String(p.get("move_id", "")),
			"owner_id": String(p.get("owner_id", "")),
			"side": String(p.get("side", "")),
			"position": _vec(p.get("position")),
			"velocity": _vec(p.get("velocity")),
			"travel_left": float(p.get("travel_left", 0.0)),
			"target_id": String(p.get("target_id", "")),
			"ended": false,
			"partner": bool(p.get("partner", false)),
			"damage_scale": float(p.get("damage_scale", 1.0)),
			"hit_radius": float(p.get("hit_radius", 0.0)),
			"split_child": bool(p.get("split_child", false)),
			"split_center": bool(p.get("split_center", false)),
			"signature_cast_id": String(p.get("signature_cast_id", "")),
			"pattern": String(p.get("pattern", "")),
			"form": String(p.get("form", "")),
			"shape": String(p.get("shape", "")),
			"hold_seconds": float(p.get("hold_seconds", 0.14 if p.get("pattern") == "fox_fire" else 0.0)),
			"followup_style": String(p.get("followup_style", "")),
			"age": float(p.get("age", 0.0)),
			"weight": int(p.get("weight", 1)),
			"bounces": int(p.get("bounces", 0)),
			"deflected": bool(p.get("deflected", false)),
			"scatter_id": String(p.get("scatter_id", "")),
			"reflect_count": int(p.get("reflect_count", int(bool(p.get("deflected", false))))),
			"return_origin": _vec(p.get("return_origin")),
		})
		if p.get("pierced_units") is Dictionary:
			projectiles.back()["pierced_units"] = p["pierced_units"].duplicate()
		if p.get("crosswind_fields") is Array:
			projectiles.back()["crosswind_fields"] = p["crosswind_fields"].duplicate()
		if p.has("chime_beat"):
			projectiles.back()["chime_beat"] = int(p["chime_beat"])
		if p.has("return_pass"):
			projectiles.back()["return_pass"] = bool(p["return_pass"])
	telegraphs = []
	for item in snap.get("telegraphs", []):
		var t: Dictionary = item
		var restored := {
			"id": String(t.get("id", "")),
			"unit_id": String(t.get("unit_id", "")),
			"side": String(t.get("side", "")),
			"move_id": String(t.get("move_id", "")),
			"shape": String(t.get("shape", "circle")),
			"center": _vec(t.get("center")),
			"origin": _vec(t.get("origin")),
			"direction": _vec(t.get("direction")),
			"radius": float(t.get("radius", 0.0)),
			"length": float(t.get("length", 0.0)),
			"width": float(t.get("width", 0.0)),
			"time_left": float(t.get("time_left", 0.0)),
			"windup": float(t.get("windup", 0.0)),
		}
		if t.has("pattern"):
			restored["pattern"] = String(t["pattern"])
			restored["form"] = String(t.get("form", ""))
			restored["partner"] = bool(t.get("partner", false))
			restored["half_angle"] = float(t.get("half_angle", 0.0))
		if t.has("beat"):
			restored["beat"] = int(t["beat"])
		if t.has("spore_pop"):
			restored["spore_pop"] = bool(t["spore_pop"])
		if t.has("lob_spacing"):
			restored["lob_spacing"] = float(t["lob_spacing"])
			restored["lob_bounds"] = arena.size
		telegraphs.append(restored)
		_next_telegraph_id = maxi(_next_telegraph_id, String(restored["id"]).get_slice("_", 1).to_int() + 1)
	barrels = []
	for item in snap.get("barrels", []):
		var b: Dictionary = item
		barrels.append({
			"id": String(b.get("id", "")),
			"position": _vec(b.get("position")),
			"hp": int(b.get("hp", 0)),
			"max_hp": int(b.get("max_hp", 0)),
			"state": String(b.get("state", "warning")),
			"time_left": float(b.get("time_left", 0.0)),
		})
	identity.load_zones(self, snap.get("zones", []), int(snap.get("zones_next_id", 1)))
	ultimate_effects = UltimatePatterns.restore_effects(snap.get("ultimate_effects", []))
	var pending_clashes: Variant = snap.get("battle_clashes", [])
	battle_clashes = pending_clashes.duplicate(true) if pending_clashes is Array else []
	field_zones = UltimatePatterns.restore_fields(snap.get("field_zones", []))
	identity.reset_positions(self)
	var hand_snap: Array = snap.get("hand", []) if snap.get("hand", []) is Array else []
	var viewer := String(snap.get("viewer_side", ""))
	if viewer == "" and not hand_snap.is_empty():
		# Without viewer_side, infer it from the card instance id "<side>_c<n>".
		var first_id := String((hand_snap[0] as Dictionary).get("card_id", ""))
		for side in sides:
			if first_id.begins_with(side + "_"):
				viewer = side
	if not sides.has(viewer):
		viewer = ""
	var sides_snap: Dictionary = snap.get("sides", {}) if snap.get("sides", {}) is Dictionary else {}
	battle_report.restore(snap.get("battle_report"), units, sides)
	rules.load_snapshot(self, sides_snap, viewer, hand_snap)
	_events = []
	_accumulator = 0.0


# Rebuilds the seats from a snapshot: mode, sides, side_teams and every per-side dictionary, removing keys of seats that
# no longer exist. A mirror never advances, so tactics AI is always turned off for all sides.
func _load_seats(snap: Dictionary) -> void:
	var new_mode := String(snap.get("mode", "1v1"))
	if not MODES.has(new_mode):
		new_mode = "1v1"
	var new_sides: Array[String] = []
	var order: Variant = snap.get("side_order", [])
	if order is Array and not (order as Array).is_empty():
		for s in order:
			new_sides.append(String(s))
	else:
		new_sides = canonical_sides(new_mode)
	var st_snap: Dictionary = snap.get("side_teams", {}) if snap.get("side_teams", {}) is Dictionary else {}
	var new_teams := {}
	for s in new_sides:
		new_teams[s] = String(st_snap.get(s, canonical_team(s)))
	mode = new_mode
	side_teams = new_teams
	if new_sides != sides:
		sides = new_sides
		for d in [draw_rng, _tactics, _tactics_enabled, _tactics_profile, arena.flipped_sides]:
			for s in (d as Dictionary).keys():
				if not sides.has(String(s)):
					(d as Dictionary).erase(s)
		for s in sides:
			arena.set_side_flipped(s, team_of(s) == "B")
			if not draw_rng.has(s):
				# A mirror never draws; this only keeps the per-side dictionary complete.
				var r := RandomNumberGenerator.new()
				r.seed = derive_seed(0, "draw:" + s)
				draw_rng[s] = r
			if not _tactics.has(s):
				_tactics[s] = TacticsAI.new(s)
				_tactics_profile[s] = "default"
		rules.ensure_sides(self)
	for s in sides:
		_tactics_enabled[s] = false


static func _vec(v: Variant) -> Vector2:
	match typeof(v):
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return Vector2(v)
		TYPE_ARRAY:
			var a: Array = v
			if a.size() >= 2:
				return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO
