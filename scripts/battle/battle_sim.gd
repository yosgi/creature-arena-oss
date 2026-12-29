extends RefCounted

# Battle core and public entry point: owns the battle state, advances it in fixed steps, and answers questions about sides
# and units. The rules themselves live in stateless modules that take the sim as first argument; the short functions here
# that only call one of them are the interface for views, the server, tools and tests.
# A side is one trainer's seat (1v1: player / opponent; 2v2: a1, a2 against b1, b2); a team is "A" or "B".
# Hand, resources, signature move, active unit and partner belong to a side. Each team fields at most one partner,
# teammates never hurt each other, and a team loses once all of its sides are out of living units.
# Uses no Node, scene tree, textures, input or network, so solo play and the server run the same code.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleRewind := preload("res://scripts/battle/battle_rewind.gd")
const BattleReport := preload("res://scripts/battle/battle_report.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const BattleArena := preload("res://scripts/battle/battle_arena.gd")
const CardRules := preload("res://scripts/battle/card_rules.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")
# Trigger and effect rules of each creature's combat identity, including the lasting areas in `zones`.
const IdentityRules := preload("res://scripts/battle/identity_rules.gd")
const MoveFollowups := preload("res://scripts/battle/move_followups.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const MoveFields := preload("res://scripts/battle/move_fields.gd")
const StatusEffects := preload("res://scripts/battle/status_effects.gd")
const ProjectileLaunch := preload("res://scripts/battle/projectile_launch.gd")
const ProjectileFlight := preload("res://scripts/battle/projectile_flight.gd")
const BarrelRules := preload("res://scripts/battle/barrel_rules.gd")
const MeleeClash := preload("res://scripts/battle/melee_clash.gd")
const SignatureMoves := preload("res://scripts/battle/signature_moves.gd")
const TelegraphResolution := preload("res://scripts/battle/telegraph_resolution.gd")
const DamageRules := preload("res://scripts/battle/damage_rules.gd")
const MoveResolution := preload("res://scripts/battle/move_resolution.gd")
const UnitRotation := preload("res://scripts/battle/unit_rotation.gd")
const MatchSetup := preload("res://scripts/battle/match_setup.gd")
const DeciderSupport := preload("res://scripts/battle/decider_support.gd")
const BattleSnapshot := preload("res://scripts/battle/battle_snapshot.gd")

# Upper bound on ticks caught up in one advance() call, so a stall does not snowball.
const MAX_CATCHUP_STEPS := 10
# Remaining time below this counts as zero; otherwise float subtraction can add a tick to a timer.
const TIME_EPSILON := 0.000001
# Kept here for tools and tests.
const MELEE_REACH_TOLERANCE := MeleeClash.MELEE_REACH_TOLERANCE
const MAX_REFLECTIONS := ProjectileFlight.MAX_REFLECTIONS
# Damage scale of the 1st, 2nd, ... hit when several shots of one volley strike the same target.
const SCATTER_DAMAGE := [1.45, 0.82, 0.58, 0.45, 0.40]

var config
var arena
# Seat order, mode and side -> team. Fixed at construction; load_snapshot may rebuild them.
var sides: Array[String] = ["player", "opponent"]
var mode: String = "1v1"
enum TrainingOpponent { MOVE_ONLY, FIGHT, STATIONARY }
var training_mode := false
var training_opponent := TrainingOpponent.MOVE_ONLY
var side_teams: Dictionary = {}     # side -> "A" | "B"
# Problems found while validating the match (empty = none). See match_setup.gd for the fallbacks.
var match_issues: Array[String] = []
# When false, match problems are only collected in match_issues and not logged (for tests with invalid input).
static var report_match_issues: bool = true
# Validated seat bonuses: side -> {start_stage: int, stat_mult: {hp, attack, defense}}. Only seats that
# declare a bonus appear. Applied once at construction; the resulting numbers live in the units and snapshots.
var seat_bonus: Dictionary = {}
# Whether partner cards are dealt (match.partner_cards). Co-op challenges turn them off because the two trainers
# already support each other. Sent in snapshots so a mirror also skips the partner card.
var partner_cards_enabled: bool = true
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
# Evolution under pressure (comeback.gd), attached only by the adventure referee; null in ordinary battles.
var comeback = null
# side -> unit the trainer has chosen to come in next (adventure referee only). Used when the active one faints; empty for
# everybody who never chose, and for the AI.
var next_up: Dictionary = {}
# side -> true while a trainer waits for the friend's ultimate (tandem.gd): theirs does not go off by itself meanwhile.
var held_ultimates: Dictionary = {}
# Timed presses (timed_press.gd), attached only by the adventure referee; null in ordinary battles.
var timed = null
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
# and stat_mult {hp, attack, defense} (applied after the stage multiplier); see match_setup.gd.
func _init(p_config = null, rng_seed: int = 1, draw_seeds: Dictionary = {}, p_match: Dictionary = {}) -> void:
	config = p_config if p_config != null else BattleConfig.load_default()
	var rosters := MatchSetup.setup_match(self, p_match)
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
	DeciderSupport.setup_guests(self, p_match)
	battle_report.setup(units, sides)
	_emit("battle_started", {})
	for side in sides:
		var first := pick_swap_target(side, "")
		if first != "":
			_send_in(side, first)
	rules.deal_start_hands(self)
	# Settle at once if a side starts without a usable unit.
	_check_end()


func _apply_seat_bonus(u, creature: Dictionary, bonus: Dictionary) -> void:
	MatchSetup.apply_seat_bonus(u, creature, bonus)


static func canonical_sides(p_mode: String) -> Array[String]:
	return MatchSetup.canonical_sides(p_mode)


# More than one seat per team (2v2 / 2v1): results are per team and events carry a team field.
func is_team_mode() -> bool:
	return mode != "1v1"


static func canonical_team(side: String) -> String:
	return MatchSetup.canonical_team(side)


static func default_roster(cfg, p_mode: String, side: String) -> Array:
	return MatchSetup.default_roster(cfg, p_mode, side)


static func default_match(cfg, p_mode: String) -> Dictionary:
	return MatchSetup.default_match(cfg, p_mode)


# Default size per evolution stage (config.body_scale.stage_defaults).
func _scale_defaults() -> Dictionary:
	var sd: Variant = config.section("body_scale").get("stage_defaults", {})
	return sd as Dictionary if sd is Dictionary else {}


static func coop_match(stage_def: Dictionary, team_a1: Array, team_a2: Array) -> Dictionary:
	return MatchSetup.coop_match(stage_def, team_a1, team_a2)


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


func state_hash() -> String:
	return BattleSnapshot.state_hash(self)


# ---------------------------------------------------------------- decider support

func is_guest(unit_id: String) -> bool:
	return DeciderSupport.is_guest(self, unit_id)


func can_support(side: String, kind: String, unit_id: String = "") -> Dictionary:
	return DeciderSupport.can_support(self, side, kind, unit_id)


func play_support(side: String, kind: String, unit_id: String = "") -> bool:
	return DeciderSupport.play_support(self, side, kind, unit_id)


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
	if comeback != null and comeback.frozen():
		# A partner evolves: everything else stands still. Neither clock advances, because rules count in ticks as well.
		comeback.tick(self, tick_delta)
		if timed != null:
			timed.wait(self, tick_delta)
		return
	if timed != null and timed.standing(self, tick_delta):
		return   # a blow that would beat a creature waits for the press that may still be on its way
	if timed != null and not timed.trainers.is_empty() and timed.at_stake(self):
		var before := BattleRewind.take(self)
		_step()
		timed.hold(self, before)
	else:
		_step()


# One tick of the battle itself.
func _step() -> void:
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
	UnitRotation.tick_partners(self)
	DeciderSupport.tick_support(self)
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
		BarrelRules.update_barrels(self)
	_apply_terrain_heal()
	if gym != null:
		gym.tick(self)
	_update_velocities()
	if story != null:
		story.tick(self)
	_check_end()
	if comeback != null:
		comeback.watch(self)
	if timed != null:
		timed.tick(self)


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
	return config.terrain_type_multiplier(terrain, move_type) * MoveFields.attack_mult(self, attacker, move_type)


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

func status_mult(u, key: String) -> float:
	return StatusEffects.status_mult(self, u, key)


func stat_mult(u, stat: String) -> float:
	return StatusEffects.stat_mult(self, u, stat)


func stage_multiplier(stat: String, stage: int) -> float:
	return StatusEffects.stage_multiplier(self, stat, stage)


func effective_attack(u) -> float:
	return StatusEffects.effective_attack(self, u)


func effective_defense(u) -> float:
	return StatusEffects.effective_defense(self, u)


func _move_offense(u, move: Dictionary) -> float:
	return effective_defense(u) if String(move.get("damage_stat", "")) == "defense" else effective_attack(u)


func effective_speed(u) -> float:
	return StatusEffects.effective_speed(self, u)


func field_target_penalty(u, reacquiring: bool) -> float:
	return MoveFields.target_penalty(self, u, reacquiring)


func is_taunting(u) -> bool:
	return StatusEffects.is_taunting(self, u)


func is_protected(u) -> bool:
	return StatusEffects.is_protected(self, u)


func crit_immune(u) -> bool:
	return StatusEffects.crit_immune(self, u)


func control_status(u) -> String:
	return StatusEffects.control_status(self, u)


func control_kind(u) -> String:
	return StatusEffects.control_kind(self, u)


func is_incapacitated(u) -> bool:
	return StatusEffects.is_incapacitated(self, u)


func crit_stage(u) -> int:
	return StatusEffects.crit_stage(self, u)


func crit_rate(attacker, target, move_id: String) -> float:
	return StatusEffects.crit_rate(self, attacker, target, move_id)


func status_application_immune(u, status_id: String) -> bool:
	return StatusEffects.status_application_immune(self, u, status_id)


func apply_status(u, status_id: String, duration: float, source_id: String, move_id: String = "") -> bool:
	return StatusEffects.apply_status(self, u, status_id, duration, source_id, move_id)


func _interrupt(u) -> void:
	StatusEffects.interrupt(self, u)


func remove_status(u, status_id: String, reason: String) -> void:
	StatusEffects.remove_status(self, u, status_id, reason)


func clear_crowd_control(u, reason: String) -> bool:
	return StatusEffects.clear_crowd_control(self, u, reason)


func clear_positive_stages(target) -> bool:
	return StatusEffects.clear_positive_stages(self, target)


func clear_statuses(u, reason: String = "faint") -> void:
	StatusEffects.clear_statuses(self, u, reason)


func _tick_statuses() -> void:
	StatusEffects.tick_statuses(self)


func is_held_by_toss(unit_id: String) -> bool:
	return UltimatePatterns.toss_for_unit(self, unit_id).get("grabbed_id", "") == unit_id


func training_actions_disabled(u) -> bool:
	return training_mode and training_opponent != TrainingOpponent.FIGHT and u.side == "opponent"


# The HP a hit of this strength would take now, after every limit. Changes nothing.
func hp_loss(u, amount: int) -> int:
	if story != null:
		amount = story.limit(self, u, amount)
	return clampi(amount, 0, u.hp)


# Training preserves damage values for hit feedback, status effects and triggers.
func take_damage_hp(u, amount: int) -> int:
	var damage := hp_loss(u, amount)
	if not training_mode:
		u.hp -= damage
	return damage


func _status_damage(u, status_id: String, amount: int, source_id: String, by_partner: bool = false) -> int:
	return StatusEffects.status_damage(self, u, status_id, amount, source_id, by_partner)


func heal_unit(u, amount: int, source_id: String, move_id: String, periodic: bool = false) -> int:
	return DamageRules.heal_unit(self, u, amount, source_id, move_id, periodic)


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

func pick_swap_target(side: String, arg: String) -> String:
	return UnitRotation.pick_swap_target(self, side, arg)


func swap_in(side: String, in_id: String, forced: bool) -> void:
	UnitRotation.swap_in(self, side, in_id, forced)


func _send_in(side: String, unit_id: String) -> void:
	UnitRotation.send_in(self, side, unit_id)


func summon_partner(side: String, unit_id: String, duration: float) -> void:
	UnitRotation.summon_partner(self, side, unit_id, duration)


func return_partner(side: String, reason: String) -> void:
	UnitRotation.return_partner(self, side, reason)


func evolve_unit(u) -> void:
	UnitRotation.evolve_unit(self, u)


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


func start_signature(u, move_id: String, point: Vector2) -> Dictionary:
	return SignatureMoves.start_signature(self, u, move_id, point)


func cancel_signature(u, reason: String) -> void:
	SignatureMoves.cancel_signature(self, u, reason)


func _cancel_unit_telegraphs(u, reason: String, include_signatures: bool) -> void:
	SignatureMoves.cancel_unit_telegraphs(self, u, reason, include_signatures)


static func telegraph_depth(tele: Dictionary, pos: Vector2, r: float) -> float:
	return SignatureMoves.telegraph_depth(tele, pos, r)


func best_signature_aim(u, move_id: String) -> Dictionary:
	return SignatureMoves.best_signature_aim(self, u, move_id)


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


func resolve_attack(u) -> void:
	MoveResolution.resolve_attack(self, u)


func is_heavy_melee(move: Dictionary) -> bool:
	return MeleeClash.is_heavy_melee(self, move)


func note_projectile_cut(u, move_id: String, enemy_id: String) -> void:
	MoveResolution.note_projectile_cut(self, u, move_id, enemy_id)


func report_melee_miss(attacker, move_id: String) -> void:
	MoveResolution.report_melee_miss(self, attacker, move_id)


func melee_clash_available(first, second) -> bool:
	return MeleeClash.melee_clash_available(first, second)


func is_close_melee_duel(u, rival) -> bool:
	return MeleeClash.is_close_melee_duel(self, u, rival)


func melee_reach(move: Dictionary) -> float:
	return MeleeClash.melee_reach(move)


func melee_reaches(attacker, defender, move_id: String, move: Dictionary, facing: Vector2) -> bool:
	return MeleeClash.melee_reaches(self, attacker, defender, move_id, move, facing)


func _begin_recovery(u, seconds: float) -> void:
	MoveResolution.begin_recovery(self, u, seconds)


func is_clashing(unit_id: String) -> bool:
	return MeleeClash.is_clashing(self, unit_id)


func _update_battle_clashes() -> void:
	MeleeClash.update_battle_clashes(self)


func status_target_type(mv: Dictionary) -> String:
	return MoveResolution.status_target_type(mv)


static func status_area_radius(mv: Dictionary) -> float:
	return MoveResolution.status_area_radius(mv)


func _tick_appearance(u) -> void:
	MoveResolution.tick_appearance(self, u)


func random_copy_sprite(u) -> String:
	return MoveResolution.random_copy_sprite(self, u)


func _resolve_status_skill(u, move_id: String, mv: Dictionary) -> void:
	MoveResolution.resolve_status_skill(self, u, move_id, mv)


func scatter_profile(profile: Dictionary) -> Dictionary:
	return ProjectileLaunch.scatter_profile(self, profile)


func _launch_projectile(u, aim_pos: Vector2, aim_vel: Vector2, target_id: String, move_id: String, mv: Dictionary, angle_offset: float = 0.0, damage_scale: float = 1.0, hit_radius: float = 0.0, signature_cast_id: String = "", profile: Dictionary = {}, spawn: Variant = null) -> void:
	ProjectileLaunch.launch_projectile(self, u, aim_pos, aim_vel, target_id, move_id, mv, angle_offset, damage_scale, hit_radius, signature_cast_id, profile, spawn)


func _observe_sketch_projectile(shooter, target, move_id: String, mv: Dictionary) -> void:
	ProjectileLaunch.observe_sketch_projectile(self, shooter, target, move_id, mv)


func sketch_projectile_id(u, move_id: String, target) -> String:
	return ProjectileLaunch.sketch_projectile_id(self, u, move_id, target)


func sketch_power_scale(sketch: Dictionary, copied: Dictionary) -> float:
	return ProjectileLaunch.sketch_power_scale(sketch, copied)


func _start_bubble_burst(u, aim: Vector2, target, move_id: String, mv: Dictionary, profile: Dictionary = {}) -> void:
	ProjectileLaunch.start_bubble_burst(self, u, aim, target, move_id, mv, profile)


func _tick_bubble_bursts() -> void:
	ProjectileLaunch.tick_bubble_bursts(self)


func basic_attack_multiplier(attacker, move_id: String, mv: Dictionary) -> float:
	return DamageRules.basic_attack_multiplier(self, attacker, move_id, mv)


func compute_damage(attacker, target, move_id: String, from_partner: bool = false, override: Dictionary = {}) -> Dictionary:
	return DamageRules.compute_damage(self, attacker, target, move_id, from_partner, override)


func estimate_damage(attacker, target, move_id: String, worst: bool = true) -> float:
	return DamageRules.estimate_damage(self, attacker, target, move_id, worst)


func damage_taken_mult(target, attacker = null) -> float:
	return DamageRules.damage_taken_mult(self, target, attacker)


# Action pace: the form's action_interval_mult x status action_interval_mult (e.g. haste).
func move_cooldown_time_multiplier(u) -> float:
	return MoveFields.cooldown_time_multiplier(self, u)


func action_interval_multiplier(u) -> float:
	return maxf(0.1, u.action_interval_mult * status_mult(u, "action_interval_mult") * MoveFields.action_interval_mult(self, u))


# Cancels a dash without resolving it; used by identity knockbacks and blinks.
func cancel_dash(u) -> void:
	if not _unit_ai.cancel_dash(u):
		return
	u.current_move_id = ""
	u.action_time_left = 0.0
	if u.state == "attacking":
		set_unit_state(u, "idle", u.target_id)


func apply_hit(attacker, target, move_id: String, defer: bool = false, from_partner: int = -1, damage_scale: float = 1.0, allow_field_chain: bool = true, signature_cast_id: String = "", incoming: Vector2 = Vector2.ZERO, periodic: bool = false, followup_style: String = "") -> int:
	return DamageRules.apply_hit(self, attacker, target, move_id, defer, from_partner, damage_scale, allow_field_chain, signature_cast_id, incoming, periodic, followup_style)


# ---------------------------------------------------------------- barrels

func barrel_radius() -> float:
	return BarrelRules.barrel_radius(self)


func barrel_damage(attacker, move_id: String, from_partner: int = -1) -> int:
	return BarrelRules.barrel_damage(self, attacker, move_id, from_partner)


func damage_barrel(barrel: Dictionary, amount: int, attacker) -> void:
	BarrelRules.damage_barrel(self, barrel, amount, attacker)


# ---------------------------------------------------------------- internals

func _process_faints() -> void:
	UnitRotation.process_faints(self)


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


func _update_projectiles() -> void:
	ProjectileFlight.update_projectiles(self)


func can_reflect_projectile(p: Dictionary) -> bool:
	return ProjectileFlight.can_reflect_projectile(p)


func _deflect_projectile(p: Dictionary, defender, deflect_move: String, strength: float) -> void:
	ProjectileFlight.deflect_projectile(self, p, defender, deflect_move, strength)


func bend_light_shot(shot: Dictionary, direction: Vector2, event: String, move_id: String, side: String) -> void:
	ProjectileFlight.bend_light_shot(self, shot, direction, event, move_id, side)


static func _segment_circle_t(a: Vector2, b: Vector2, c: Vector2, r: float) -> float:
	return ProjectileFlight.segment_circle_t(a, b, c, r)


func _segment_exit_bounds_t(a: Vector2, b: Vector2) -> float:
	return ProjectileFlight.segment_exit_bounds_t(self, a, b)


func _end_projectile(p: Dictionary, pos: Vector2, reason: String, unit_id: String, barrel_id: String = "") -> void:
	ProjectileFlight.end_projectile(self, p, pos, reason, unit_id, barrel_id)


func _prune_projectiles() -> void:
	ProjectileFlight.prune_projectiles(self)


func queue_attack_pattern(u, move_id: String, shape: Dictionary, profile: Dictionary, delay: float) -> void:
	TelegraphResolution.queue_attack_pattern(self, u, move_id, shape, profile, delay)


func _update_telegraphs() -> void:
	TelegraphResolution.update_telegraphs(self)


func _is_guardable_beam(tele: Dictionary) -> bool:
	return TelegraphResolution.is_guardable_beam(self, tele)


func resolve_regular_pulse(caster, move_id: String, shape: Dictionary) -> void:
	TelegraphResolution.resolve_regular_pulse(self, caster, move_id, shape)


func _resolve_signature(t: Dictionary) -> void:
	SignatureMoves.resolve_signature(self, t)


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

func snapshot(viewer_side: String) -> Dictionary:
	return BattleSnapshot.snapshot(self, viewer_side)


func load_snapshot(snap: Dictionary) -> void:
	BattleSnapshot.load_snapshot(self, snap)


static func _vec(v: Variant) -> Vector2:
	return BattleSnapshot.vec(v)
