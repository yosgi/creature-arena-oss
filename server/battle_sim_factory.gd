extends RefCounted

# Creates the production battle core, one BattleSim per battle. Loaded only when needed, so tests that inject a stub do not
# depend on it.
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")

# Interface the server needs (docs/battle_contract.md).
const REQUIRED_METHODS: Array[String] = [
	"advance", "drain_events", "set_tactics_enabled", "can_play_card", "play_card", "snapshot",
]
# Interface needed for 2v2 (docs/progression_2v2_contract.md, section 1).
const MATCH_METHODS: Array[String] = ["team_of", "teammates", "enemy_sides", "team_sides"]
# Team -> roster key in config.teams, used when room_rosters is not configured.
const TEAM_FALLBACK := {"A": "player", "B": "opponent"}

static var _config = null


static func _get_config():
	if _config == null:
		_config = BattleConfig.load_default().for_adventure()
	return _config


# draw_seeds: {side: int}, an independent 64-bit draw seed per side; derived from the main seed when empty.
# match: empty = default 1v1 with rosters from config.teams. Otherwise
# {"mode", "seats": [{"side", "team", "roster"?, "start_stage"?, "stat_mult"?}]}; missing rosters are filled in here and
# seat bonuses (used by coop_pve AI seats) are passed through unchanged.
static func create(rng_seed: int, draw_seeds: Dictionary = {}, match: Dictionary = {}):
	var cfg = _get_config()
	if match.is_empty():
		return BattleSim.new(cfg, rng_seed, draw_seeds)
	# Called dynamically, so this file still parses with a core whose _init takes 3 arguments. Callers check supports_match()
	# first; game_server probes it at startup and refuses 2v2 rooms otherwise.
	var script: Variant = BattleSim
	return script.new(cfg, rng_seed, draw_seeds, with_rosters(match))


# Whether the core accepts a match parameter. Does not create an instance, which would log an error on cores without it.
static func supports_match() -> bool:
	var names := {}
	for m in (BattleSim as Script).get_script_method_list():
		var d: Dictionary = m
		names[str(d.get("name", ""))] = d
	for m in MATCH_METHODS:
		if not names.has(m):
			return false
	if not names.has("_init"):
		return false
	var init: Dictionary = names["_init"]
	var args: Array = init.get("args", [])
	return args.size() >= 4


# Fills in rosters: room_rosters[mode][side] -> room_rosters[side] -> teams[A: player / B: opponent].
static func with_rosters(match: Dictionary) -> Dictionary:
	var out: Dictionary = match.duplicate(true)
	var cfg = _get_config()
	var rosters: Dictionary = cfg.section("room_rosters") if cfg.has_method("section") else {}
	var teams: Dictionary = cfg.section("teams") if cfg.has_method("section") else {}
	var mode := str(out.get("mode", ""))
	var seats: Array = out.get("seats", [])
	for s in seats:
		var seat: Dictionary = s
		if seat.has("roster"):
			continue
		var side := str(seat.get("side", ""))
		var roster: Variant = null
		var by_mode: Variant = rosters.get(mode, null)
		if by_mode is Dictionary:
			roster = (by_mode as Dictionary).get(side, null)
		if not roster is Array:
			roster = rosters.get(side, null)
		if not roster is Array:
			roster = teams.get(str(TEAM_FALLBACK.get(str(seat.get("team", "")), "")), [])
		seat["roster"] = (roster as Array).duplicate()
	return out


# Names of missing methods; empty = the core offers everything the server needs.
static func missing_methods(sim) -> Array[String]:
	var missing: Array[String] = []
	for m in REQUIRED_METHODS:
		if sim == null or not sim.has_method(m):
			missing.append(m)
	return missing
