extends RefCounted

# Tactics AI: evaluates a side's hand every decision_interval seconds and plays at most one card, through the same
# sim.can_play_card / sim.play_card path as a player (it never causes card_rejected).
# Order: shield under an enemy signature warning; swap at low HP to a healthier bench unit; shield at low HP under
# pressure; then evolve / partner / manual signature in the profile's `priority`.
# Profiles (config.tactics_profiles) only change parameters and order. Defaults are the constants below plus the older
# keys in config.tactics. In team modes the main enemy is the nearest enemy active unit, and cards only affect this side.
# Swaps for low HP or matchup need a gain (HP ratio difference + matchup improvement) of at least swap_gain_threshold.
# All swaps are swap_min_interval apart, and a unit just swapped out cannot return within twice that time.
# Evolving at low HP (below evolve_min_hp) needs evolve_rescue and must change the outcome: the unit would not survive the
# expected damage now but would with the extra HP. Evolution is instant and cannot be interrupted.
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const TIME_EPSILON := 0.000001
# A recent direct hit counts as pressure for this long; it spans the decision interval, so the AI need not catch a windup.
const RECENT_DAMAGE_SECONDS := 1.25
# Do not evolve below this HP ratio; the unit is likely to be swapped or to faint.
const EVOLVE_MIN_HP := 0.35
# Partner: enemies within this distance count as fighting; at low HP a tank or support partner is preferred.
const ENGAGED_RANGE := 320.0
const PARTNER_DEFENSIVE_HP := 0.5
# At the final stage, play a signature manually only if it hits at least this many enemies; otherwise the unit releases it.
const MANUAL_MULTI_HITS := 2
# Matchup swap: when the active unit's matchup (damage dealt / damage taken multiplier) is at most BAD_MATCHUP, bring in a
# bench unit with at least GOOD_MATCHUP and MATCHUP_SWAP_MIN_HP. At least MATCHUP_SWAP_GAP seconds apart.
const BAD_MATCHUP := 0.5
const GOOD_MATCHUP := 1.0
const MATCHUP_SWAP_MIN_HP := 0.5
const MATCHUP_SWAP_GAP := 10.0
# Evolve swap: with a fully evolved active unit and at least EVOLVE_SWAP_CARDS evolve cards in hand, bring in a healthy
# bench unit (at least EVOLVE_SWAP_MIN_HP) that can still evolve and is not at a disadvantage.
const EVOLVE_SWAP_CARDS := 2
const EVOLVE_SWAP_MIN_HP := 0.6

# Defaults of the profile parameters.
const DEFAULT_PARAMS := {
	"decision_interval": 1.0,
	"swap_hp_threshold": 0.35,
	"shield_hp_threshold": 0.5,
	"evolve_min_hp": EVOLVE_MIN_HP,
	"engaged_range": ENGAGED_RANGE,
	"partner_defensive_hp": PARTNER_DEFENSIVE_HP,
	"manual_multi_hits": MANUAL_MULTI_HITS,
	"matchup_swap": true,
	"evolve_swap_cards": EVOLVE_SWAP_CARDS,
	"evolve_swap_min_hp": EVOLVE_SWAP_MIN_HP,
	"pokeball_reserve": 0,
	"priority": ["evolve", "partner", "signature"],
	"swap_gain_threshold": 0.2,
	"swap_min_interval": 6.0,
	"evolve_rescue": true,
}
# Weight of the matchup in the low-HP swap gain; same as in low_hp_swap_target.
const MATCHUP_GAIN_WEIGHT := 0.25
# An enemy counts towards the expected damage within its move range + this many pixels, measured edge to edge.
const THREAT_REACH_SLACK := 60.0
# Seconds of damage over time included in the estimate.
const THREAT_DOT_SECONDS := 2.0
# Older config.tactics keys that a profile may override.
const LEGACY_KEYS := ["decision_interval", "swap_hp_threshold", "shield_hp_threshold"]
const PRIORITY_STEPS := ["evolve", "partner", "signature"]

var side: String = "opponent"
var profile_id: String = "default"
var _params: Dictionary = {}
var _timer: float = 0.0
var _last_matchup_swap: float = -INF
# When this AI last swapped and which units, to prevent swapping back and forth.
var _last_swap_time: float = -INF
var _last_swap_out: String = ""


func _init(p_side: String = "opponent") -> void:
	side = p_side


# DEFAULT_PARAMS <- older config.tactics keys <- config.tactics_profiles[profile].
static func resolve_params(config, p_profile: String) -> Dictionary:
	var out := DEFAULT_PARAMS.duplicate(true)
	var legacy: Dictionary = config.section("tactics")
	for k in LEGACY_KEYS:
		if legacy.has(k):
			out[k] = legacy[k]
	var prof: Variant = config.section("tactics_profiles").get(p_profile, {})
	if prof is Dictionary:
		for k in prof:
			if out.has(String(k)):
				out[String(k)] = (prof as Dictionary)[k]
	var pri: Array = []
	if out["priority"] is Array:
		for s in out["priority"]:
			if PRIORITY_STEPS.has(String(s)) and not pri.has(String(s)):
				pri.append(String(s))
	out["priority"] = pri
	return out


func set_profile(config, p_profile: String) -> void:
	profile_id = p_profile
	_params = resolve_params(config, p_profile)


func params(sim) -> Dictionary:
	if _params.is_empty():
		_params = resolve_params(sim.config, profile_id)
	return _params


func update(sim, dt: float) -> void:
	var interval: float = maxf(0.0001, float(params(sim).get("decision_interval", 1.0)))
	_timer += dt
	if _timer + TIME_EPSILON < interval:
		return
	_timer -= interval
	decide(sim)


# One decision; returns whether a card was played.
func decide(sim) -> bool:
	if sim.is_over:
		return false
	var cfg := params(sim)
	var u = sim.get_active_unit(side)
	if u == null or not u.is_alive() or not u.is_on_field():
		return false
	var enemy = sim.primary_enemy(side, u.position)
	var hand: Array = sim.get_hand(side)
	# 1) An enemy signature is about to land on the active unit: shield.
	if not u.has_shield() and _under_telegraph(sim, u):
		if _try_kind(sim, hand, "shield", {"unit_id": u.id}):
			return true
	# 2) Low HP and a bench unit with enough gain: swap. Not while channelling, which would cancel the signature.
	if u.state != "channeling" and u.hp_ratio() < float(cfg.get("swap_hp_threshold", 0.35)):
		var best_id := low_hp_swap_target(sim, side, u, enemy)
		if best_id != "" and swap_gain(sim, sim.units[best_id], u, enemy) >= float(cfg["swap_gain_threshold"]) and _try_swap(sim, hand, best_id, u, cfg):
			return true
	# 2b) Bad matchup and a healthy counter on the bench: swap, with the same gain, interval and swap-back limits.
	if bool(cfg.get("matchup_swap", true)) and u.state != "channeling" and enemy != null and enemy.is_alive() and sim.elapsed - _last_matchup_swap >= MATCHUP_SWAP_GAP:
		var swap_id := matchup_swap_target(sim, side, u, enemy)
		if swap_id != "" and swap_gain(sim, sim.units[swap_id], u, enemy) >= float(cfg["swap_gain_threshold"]) and _try_swap(sim, hand, swap_id, u, cfg):
			_last_matchup_swap = sim.elapsed
			return true
	# 3) Low HP under pressure (enemy windup, signature or projectile in flight): shield.
	if not u.has_shield() and u.hp_ratio() < float(cfg.get("shield_hp_threshold", 0.5)) and _under_pressure(sim):
		if _try_kind(sim, hand, "shield", {"unit_id": u.id}):
			return true
	# 3b) Fully evolved with unused evolve cards: bring in a unit that can evolve.
	if u.state != "channeling" and sim.elapsed - _last_matchup_swap >= MATCHUP_SWAP_GAP:
		var evo_id := evolve_swap_target(sim, side, u, enemy, hand, int(cfg["evolve_swap_cards"]), float(cfg["evolve_swap_min_hp"]))
		if evo_id != "" and _try_swap(sim, hand, evo_id, u, cfg):
			_last_matchup_swap = sim.elapsed
			return true
	# 4-6) In profile order: evolve / partner / manual signature.
	for step in cfg["priority"]:
		match String(step):
			"evolve":
				if _step_evolve(sim, u, hand, cfg):
					return true
			"partner":
				if _step_partner(sim, u, enemy, hand, cfg):
					return true
			"signature":
				if _step_signature(sim, u, hand, cfg):
					return true
	return false


# Evolve: not at the final stage, entering or channelling, and either healthy enough or saved by it (evolve_rescue).
func _step_evolve(sim, u, hand: Array, cfg: Dictionary) -> bool:
	if u.is_final_stage():
		return false
	if u.hp_ratio() < float(cfg["evolve_min_hp"]):
		if not bool(cfg.get("evolve_rescue", true)) or not evolve_changes_outcome(sim, u):
			return false
	return _try_kind(sim, hand, "evolve", {"unit_id": u.id}, int(cfg["pokeball_reserve"]))


# HP gained by evolving (max HP difference, since lost HP is kept); 0 at the final stage.
static func evolve_hp_gain(sim, u) -> int:
	if u.is_final_stage():
		return 0
	var entry: Dictionary = BattleUnit.stage_entry(sim.config.creature(u.creature_id), u.evolution_stage + 1)
	var new_max := maxi(1, int(round(float(u.base_max_hp) * float(entry.get("hp_mult", 1.0)))))
	return maxi(0, new_max - u.max_hp)


# Whether evolving changes the outcome: current HP does not survive the expected damage, but the added HP would.
static func evolve_changes_outcome(sim, u) -> bool:
	var gain := evolve_hp_gain(sim, u)
	if gain <= 0:
		return false
	var threat := incoming_threat(sim, u)
	return float(u.hp) <= threat and float(u.hp + gain) > threat


# Expected incoming damage, without using random numbers: the strongest damaging move of each enemy near its range (top of
# the variance plus expected crit), enemy signature areas over the unit, enemy projectiles heading for it, and
# THREAT_DOT_SECONDS of damage over time.
static func incoming_threat(sim, u) -> float:
	var total := 0.0
	for e in sim.targetable_enemies(u.side):
		var best := 0.0
		var edge: float = u.position.distance_to(e.position) - u.radius - e.radius
		for mid in e.move_ids:
			var mv: Dictionary = sim.config.move(mid)
			if edge > float(mv.get("range", 0.0)) + THREAT_REACH_SLACK:
				continue
			best = maxf(best, sim.estimate_damage(e, u, mid))
		total += best
	for t in sim.telegraphs:
		if sim.same_team(String(t["side"]), u.side) or sim.telegraph_depth(t, u.position, u.radius) <= 0.0:
			continue
		var caster = sim.units.get(String(t["unit_id"]))
		if caster != null:
			total += sim.estimate_damage(caster, u, String(t["move_id"]))
	for p in sim.projectiles:
		if sim.same_team(String(p["side"]), u.side) or String(p.get("target_id", "")) != u.id:
			continue
		var owner = sim.units.get(String(p["owner_id"]))
		if owner != null:
			total += sim.estimate_damage(owner, u, String(p["move_id"]))
	for sid in u.statuses:
		var def: Dictionary = sim.config.status_def(String(sid))
		var pct := float(def.get("damage_pct_per_second", def.get("dot_pct", 0.0))) * float(u.stacks_of(String(sid)))
		total += pct * float(u.max_hp) * minf(THREAT_DOT_SECONDS, float(u.statuses[sid]))
	return total


# Swap gain: HP ratio difference + difference of log2 matchups (each clamped to +-2) x MATCHUP_GAIN_WEIGHT.
static func swap_gain(sim, b, u, enemy) -> float:
	var gain: float = b.hp_ratio() - u.hp_ratio()
	if enemy != null and enemy.is_alive():
		var mb := clampf(log(matchup(sim, b, enemy)) / log(2.0), -2.0, 2.0)
		var mu := clampf(log(matchup(sim, u, enemy)) / log(2.0), -2.0, 2.0)
		gain += MATCHUP_GAIN_WEIGHT * (mb - mu)
	return gain


# All swaps go through here. Refuses within swap_min_interval of the last one, and within twice that for a unit that was just
# swapped out.
func _try_swap(sim, hand: Array, target_id: String, u, cfg: Dictionary) -> bool:
	var interval := float(cfg.get("swap_min_interval", 0.0))
	if sim.elapsed - _last_swap_time < interval - TIME_EPSILON:
		return false
	if target_id == _last_swap_out and sim.elapsed - _last_swap_time < 2.0 * interval - TIME_EPSILON:
		return false
	if not _try_kind(sim, hand, "swap", {"unit_id": target_id}):
		return false
	_last_swap_time = sim.elapsed
	_last_swap_out = u.id
	return true


# Partner: while fighting and the team has none, chosen for the situation.
func _step_partner(sim, u, enemy, hand: Array, cfg: Dictionary) -> bool:
	if enemy == null or not enemy.is_alive() or u.position.distance_to(enemy.position) >= float(cfg["engaged_range"]):
		return false
	var pid := pick_partner(sim, side, u, float(cfg["partner_defensive_hp"]))
	return pid != "" and _try_kind(sim, hand, "partner", {"unit_id": pid}, int(cfg["pokeball_reserve"]))


# Signature: played manually before the final stage. At the final stage only with at least manual_multi_hits targets;
# otherwise the unit AI releases it.
func _step_signature(sim, u, hand: Array, cfg: Dictionary) -> bool:
	for c in hand:
		var card: Dictionary = c
		if String(card["kind"]) != "signature" or String(card["unit_id"]) != u.id:
			continue
		var aim: Dictionary = sim.best_signature_aim(u, String(card["move_id"]))
		if aim.is_empty() or int(aim["hits"]) <= 0:
			continue
		if u.is_final_stage() and int(aim["hits"]) < int(cfg["manual_multi_hits"]):
			continue
		if _try(sim, card, {"point": aim["point"]}):
			return true
	return false


# Matchup: best type multiplier of u's damaging moves on the enemy / the enemy's best on u.
static func matchup(sim, u, enemy) -> float:
	return _best_multiplier(sim, u, enemy) / maxf(0.01, _best_multiplier(sim, enemy, u))


static func _best_multiplier(sim, attacker, defender) -> float:
	var best := 0.0
	for move_id in attacker.move_ids:
		var mv: Dictionary = sim.config.move(move_id)
		var kind := String(mv.get("kind", ""))
		if kind != "melee" and kind != "projectile":
			continue
		best = maxf(best, sim.config.type_damage_multiplier(String(mv.get("type", "normal")), defender.type, defender.secondary_type))
	return maxf(best, 0.01)


# Bench unit to counter a bad matchup: dealt multiplier and matchup at least GOOD_MATCHUP and healthy enough; the best
# matchup wins. "" if none.
static func matchup_swap_target(sim, p_side: String, u, enemy) -> String:
	if enemy == null or (matchup(sim, u, enemy) > BAD_MATCHUP and _best_multiplier(sim, u, enemy) > BAD_MATCHUP):
		return ""
	var best := ""
	var best_score := GOOD_MATCHUP - 0.0001
	for b in sim.get_bench_units(p_side):
		if b.hp_ratio() < MATCHUP_SWAP_MIN_HP or _best_multiplier(sim, b, enemy) < GOOD_MATCHUP:
			continue
		var score := matchup(sim, b, enemy)
		if score > best_score:
			best_score = score
			best = b.id
	return best


# Bench unit to use up evolve cards: can still evolve, healthy and not at a disadvantage. "" if none.
static func evolve_swap_target(sim, p_side: String, u, enemy, hand: Array, min_cards: int = EVOLVE_SWAP_CARDS, min_hp: float = EVOLVE_SWAP_MIN_HP) -> String:
	if not u.is_final_stage():
		return ""
	var n := 0
	for c in hand:
		if String((c as Dictionary)["kind"]) == "evolve":
			n += 1
	if n < min_cards:
		return ""
	var best := ""
	var best_score := -INF
	for b in sim.get_bench_units(p_side):
		if b.is_final_stage() or b.hp_ratio() < min_hp:
			continue
		var score: float = b.hp_ratio()
		if enemy != null and enemy.is_alive():
			var m := matchup(sim, b, enemy)
			if m < GOOD_MATCHUP:
				continue
			score += m
		if score > best_score:
			best_score = score
			best = b.id
	return best


# Low-HP swap target: the best "HP ratio + matchup bonus" among healthier bench units. "" if none.
static func low_hp_swap_target(sim, p_side: String, u, enemy) -> String:
	var best := ""
	var best_score := -INF
	for b in sim.get_bench_units(p_side):
		if b.hp_ratio() <= u.hp_ratio():
			continue
		var score: float = b.hp_ratio()
		if enemy != null and enemy.is_alive():
			score += 0.25 * clampf(log(matchup(sim, b, enemy)) / log(2.0), -2.0, 2.0)
		if score > best_score:
			best_score = score
			best = b.id
	return best


# Partner choice: support or tank when the active unit is low, otherwise damage dealers; then by HP ratio. "" if none.
static func pick_partner(sim, p_side: String, active_unit, defensive_hp: float = PARTNER_DEFENSIVE_HP) -> String:
	var defensive: bool = active_unit.hp_ratio() < defensive_hp
	var best := ""
	var best_score := -INF
	for uid in sim.get_partner_targets(p_side):
		var b = sim.units[uid]
		var score: float = b.hp_ratio()
		# Judged by movement style, not by role.
		var support_like: bool = b.move_style == "support" or b.move_style == "tank"
		if defensive == support_like:
			score += 1.0
		if score > best_score:
			best_score = score
			best = uid
	return best


func _under_telegraph(sim, u) -> bool:
	for t in sim.telegraphs:
		if not sim.same_team(String(t["side"]), side) and sim.telegraph_depth(t, u.position, u.radius) > 0.0:
			return true
	return false


func _under_pressure(sim) -> bool:
	var u = sim.get_active_unit(side)
	if u != null and u.last_direct_hit_tick >= 0 and float(sim.tick - u.last_direct_hit_tick) / float(sim.tick_rate) <= RECENT_DAMAGE_SECONDS:
		return true
	for e in sim.enemy_on_field_units(side):
		if e.state == "attacking" or e.state == "channeling":
			return true
	for p in sim.projectiles:
		if not sim.same_team(String(p["side"]), side):
			return true
	return false


# reserve: pokeballs that must remain afterwards (the defensive profile saves for a shield); 0 = no limit.
func _try_kind(sim, hand: Array, kind: String, target: Dictionary, reserve: int = 0) -> bool:
	for c in hand:
		var card: Dictionary = c
		if String(card["kind"]) == kind:
			return _try(sim, card, target, reserve)
	return false


func _try(sim, card: Dictionary, target: Dictionary, reserve: int = 0) -> bool:
	var card_id := String(card["card_id"])
	var check: Dictionary = sim.can_play_card(side, card_id, target)
	if not bool(check.get("ok", false)):
		return false
	if reserve > 0 and int(sim.get_side_state(side)["pokeballs"]) - int(check.get("cost", 0)) < reserve:
		return false
	return sim.play_card(side, card_id, target)
