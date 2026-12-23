extends RefCounted

# Battle driver of one room. Holds the sim (duck-typed: BattleSim in production, a stub in tests), advances it in real time,
# filters events per seat, creates snapshots, and validates and plays cards. Uses only the public interface described in
# docs/battle_contract.md and docs/progression_2v2_contract.md.
# Private events: only the owner sees the card field.
const PRIVATE_CARD_EVENTS: Array[String] = ["card_drawn", "signature_ready"]
# Events sent only to the side that played.
const OWNER_ONLY_EVENTS: Array[String] = ["card_rejected"]
# The opponent may know that a card was recycled, but not which one.
const PRIVATE_RECYCLE_FIELDS: Array[String] = ["card_id", "def_id", "reason"]  # the reason would reveal the kind of card
# Most real time handled by one advance() after a server stall; the sim limits its own catch-up as well.
const MAX_ADVANCE := 0.5

var sim_factory: Callable   # func(rng_seed: int, draw_seeds: Dictionary, match: Dictionary) -> sim
var sim = null
var rng_seed: int = 0
var sides: Array[String] = []  # every side of the battle (1v1: player / opponent; 2v2: a1 / b1 / a2 / b2)
var _pending_events: Array = []


func _init(factory: Callable) -> void:
	sim_factory = factory


func has_sim() -> bool:
	return sim != null


# Creates a battle for a countdown or rematch, with tactics AI off on every side; enable_tactics then turns on the AI seats of
# coop_pve. draw_seeds is {side: int}, one independent draw seed per side, and its keys define all sides. Seeds stay in
# memory. match is the sim's match parameter; empty = default 1v1.
func prepare(p_seed: int, draw_seeds: Dictionary = {}, match: Dictionary = {}) -> void:
	rng_seed = p_seed
	sim = sim_factory.call(p_seed, draw_seeds, match)
	sides = []
	for side in draw_seeds:
		sides.append(str(side))
	for side in sides:
		if sim.has_method("set_tactics"):
			sim.set_tactics(side, false)
		else:
			sim.set_tactics_enabled(side, false)
	# Events from construction (battle_started, opening hands) are sent when the battle starts.
	_pending_events = sim.drain_events()


# coop_pve: turns on tactics AI for a server seat (b1 / b2) with this battle's profile.
func enable_tactics(side: String, profile: String) -> void:
	if sim == null or not sides.has(side):
		return
	if sim.has_method("set_tactics"):
		sim.set_tactics(side, true, profile)
	else:
		sim.set_tactics_enabled(side, true)


# coop_pve: lets the opponent set the opening terrain once, as in single player; "" and neutral do nothing. Call it after
# construction and before the start: the sim is idle during the countdown, so the terrain's time counts from the start.
# Returns whether it was set.
func apply_opening_terrain(terrain: String, by_side: String) -> bool:
	if sim == null or terrain.is_empty() or terrain == "neutral" or not sides.has(by_side):
		return false
	if not sim.has_method("set_terrain"):
		return false
	sim.set_terrain(terrain, by_side)
	return true


func discard() -> void:
	sim = null
	_pending_events = []


func advance(delta: float) -> void:
	if sim == null or delta <= 0.0:
		return
	sim.advance(minf(delta, MAX_ADVANCE))


# Clients may simulate a co-op lane locally only if the core supports single ticks and state hashes.
func supports_local() -> bool:
	return sim != null and sim.has_method("step") and sim.has_method("state_hash")


# Advances exactly one tick (server replay of a local lane); does not share advance()'s accumulated time.
func step_tick() -> void:
	if sim != null:
		sim.step()


func state_hash() -> String:
	return "" if sim == null or not sim.has_method("state_hash") else str(sim.state_hash())


# Takes all pending events, unfiltered.
func drain() -> Array:
	if sim == null:
		return []
	var out: Array = _pending_events
	_pending_events = []
	out.append_array(sim.drain_events())
	return out


func tick() -> int:
	if sim == null:
		return 0
	return int(sim.get("tick"))


func tick_rate() -> int:
	if sim == null:
		return 0
	return int(sim.get("tick_rate"))


func config_version() -> int:
	if sim == null:
		return 0
	var cfg = sim.get("config")
	if cfg == null:
		return 0
	var data: Variant = cfg.get("data")
	if data is Dictionary:
		var d: Dictionary = data
		return int(d.get("version", 0))
	return 0


# Battle content fingerprint (BattleConfig.fingerprint), or "" for stubs without one.
func config_hash() -> String:
	if sim == null:
		return ""
	var cfg = sim.get("config")
	if cfg == null or not (cfg is Object) or not cfg.has_method("fingerprint"):
		return ""
	return str(cfg.fingerprint())


func is_over() -> bool:
	return sim != null and bool(sim.get("is_over"))


func winner() -> String:
	return "" if sim == null else str(sim.get("winner"))


# Winning team "A" | "B" | "draw". Uses winner_team if the core has it, else derives it from player = A / opponent = B.
func winner_team() -> String:
	if sim == null:
		return ""
	var wt: Variant = sim.get("winner_team")
	if wt is String and not str(wt).is_empty():
		return str(wt)
	var w := winner()
	if w == "draw" or w == "A" or w == "B":
		return w
	if sim.has_method("team_of"):
		return str(sim.team_of(w))
	return "A" if w == "player" else ("B" if w == "opponent" else "")


func end_reason() -> String:
	return "" if sim == null else str(sim.get("end_reason"))


func snapshot_for(side: String) -> Dictionary:
	if sim == null:
		return {}
	var snap: Dictionary = sim.snapshot(side)
	return snap


# Plays a card: can_play_card gives the reason for a refusal, then play_card. Returns {ok, reason}.
func try_play(side: String, card_id: String, target: Dictionary) -> Dictionary:
	if sim == null:
		return {"ok": false, "reason": "not_playing"}
	var check: Dictionary = sim.can_play_card(side, card_id, target)
	if not bool(check.get("ok", false)):
		return {"ok": false, "reason": str(check.get("reason", "rejected"))}
	var played: bool = sim.play_card(side, card_id, target)
	if not played:
		return {"ok": false, "reason": "rejected"}
	return {"ok": true, "reason": ""}


# Filters events for one seat: card_drawn / signature_ready of other sides (teammates included) lose `card`,
# card_recycled loses card_id / def_id / reason, and card_rejected goes only to the player who caused it.
# Returns deep copies and leaves the originals unchanged.
static func filter_events(events: Array, viewer_side: String) -> Array:
	var out: Array = []
	for ev in events:
		if not ev is Dictionary:
			continue
		var e: Dictionary = ev
		var type := str(e.get("type", ""))
		var owner := str(e.get("side", ""))
		if OWNER_ONLY_EVENTS.has(type) and owner != viewer_side:
			continue
		var copy: Dictionary = e.duplicate(true)
		if PRIVATE_CARD_EVENTS.has(type) and owner != viewer_side:
			copy.erase("card")
		if type == "card_recycled" and owner != viewer_side:
			for f in PRIVATE_RECYCLE_FIELDS:
				copy.erase(f)
		out.append(copy)
	return out


# Groups events by tick, keeping their order: [{tick, events}].
static func group_by_tick(events: Array, fallback_tick: int) -> Array:
	var groups: Array = []
	for ev in events:
		var e: Dictionary = ev
		var t := int(e.get("tick", fallback_tick))
		if groups.is_empty() or int(groups[-1]["tick"]) != t:
			groups.append({"tick": t, "events": []})
		var g: Dictionary = groups[-1]
		var list: Array = g["events"]
		list.append(e)
	return groups
