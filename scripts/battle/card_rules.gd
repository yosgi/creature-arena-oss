extends RefCounted

# Card rules: pokeballs, draw progress, weighted draws, recycling of dead cards, signature charge and the player's
# priority window, validation and playing of cards, and target queries. Owns all of this state, per side; battle_sim calls
# it every tick and it calls back into the sim's public card effects.
# The swap card is a fixed instance "<side>_swap", always first in hand. Playing it costs pokeballs but never removes it;
# it is not in the draw pool, is never recycled and does not count towards resources.draw.hand_max. Two manual swaps of a
# side are at least cards.swap.min_interval apart. The partner limit is per team.
# `sim` is untyped to avoid a circular preload. Draws use only sim.draw_rng[side], so equal seeds and inputs give equal
# results and the opponent cannot infer a hand from public snapshots or damage values.

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const TIME_EPSILON := 0.000001
const KINDS: Array[String] = ["swap", "shield", "partner", "evolve", "signature"]

# side -> { pokeballs: int, pokeball_progress: float, draw_progress: float,
# hand: Array[card instance], next_card: int, draw_reason: String, swap_cd_left: float }
var sides: Dictionary = {}
# Mirror only: number of hidden cards per side, -1 when the hand's content is known.
var hidden_hand_count: Dictionary = {}
var hidden_random_count: Dictionary = {}


func setup(sim) -> void:
	sides = {}
	hidden_hand_count = {}
	ensure_sides(sim)


# Adds or removes per-side state to match sim.sides (construction, or a mirror rebuilding seats). New sides start fresh.
func ensure_sides(sim) -> void:
	var pb := _res(sim, "pokeballs")
	var start_balls := clampi(int(pb.get("start", 0)), 0, maxi(0, int(pb.get("max", 0))))
	for side in sides.keys():
		if not sim.sides.has(side):
			sides.erase(side)
			hidden_hand_count.erase(side)
			hidden_random_count.erase(side)
	for side in sim.sides:
		if sides.has(side):
			continue
		sides[side] = {
			"pokeballs": start_balls,
			"pokeball_progress": 0.0,
			"draw_progress": 0.0,
			"hand": [],
			"next_card": 0,
			"draw_reason": "natural",
			"swap_cd_left": 0.0,
		}
		hidden_hand_count[side] = -1
		hidden_random_count[side] = -1
		ensure_fixed_cards(sim, side)


# Whether this battle deals partner cards; cores and test stubs without the field count as on.
static func partner_cards_on(sim) -> bool:
	var v: Variant = sim.get("partner_cards_enabled") if sim is Object else null
	return v == null or bool(v)


# Fixed id of the standing swap card, stable across snapshots and reconnects.
static func swap_card_id(side: String) -> String:
	return "%s_swap" % side


# Ensures exactly one swap card, first in hand, and returns it ({} when the config has no swap definition).
func ensure_swap(sim, side: String) -> Dictionary:
	if not sides.has(side) or sim.config.card("swap").is_empty():
		return {}
	var hand: Array = sides[side]["hand"]
	var found := {}
	for i in range(hand.size() - 1, -1, -1):
		var c: Dictionary = hand[i]
		if String(c.get("kind", "")) == "swap":
			if found.is_empty() and String(c.get("card_id", "")) == swap_card_id(side):
				found = c
			hand.remove_at(i)
	if found.is_empty():
		found = {"card_id": swap_card_id(side), "def_id": "swap", "kind": "swap", "arg": "", "unit_id": "", "move_id": ""}
	hand.insert(0, found)
	return found


# Standing actions are unique per side; random cards from older snapshots are removed here. Signature cards still come from
# their own charge.
func ensure_fixed_cards(sim, side: String) -> void:
	if not sides.has(side):
		return
	var hand: Array = sides[side]["hand"]
	for i in range(hand.size() - 1, -1, -1):
		if String((hand[i] as Dictionary).get("kind", "")) != "signature":
			hand.remove_at(i)
	# Standing actions go before signature cards, as in the opening deal, so loading a snapshot keeps the hand order.
	var at := 0
	for kind in ["swap", "shield", "partner", "evolve"]:
		if sim.config.card(kind).is_empty():
			continue
		if kind == "partner" and not partner_cards_on(sim):
			continue
		hand.insert(at, {
			"card_id": "%s_%s" % [side, kind], "def_id": kind, "kind": kind,
			"arg": "", "unit_id": "", "move_id": ""})
		at += 1


func deal_start_hands(sim) -> void:
	for side in sim.sides:
		ensure_fixed_cards(sim, side)
		ensure_signature_cards(sim, side)


func ensure_signature_cards(sim, side: String) -> void:
	# Older snapshots may hold signature cards of unevolved units; drop them but keep the charge.
	var hand: Array = sides[side]["hand"]
	for i in range(hand.size() - 1, -1, -1):
		var existing: Dictionary = hand[i]
		if String(existing.get("kind", "")) != "signature":
			continue
		var owner = sim.units.get(String(existing.get("unit_id", "")))
		if owner == null or not owner.is_final_stage() or owner.signature_move_id == "":
			hand.remove_at(i)
		else:
			existing["move_id"] = owner.signature_move_id
	for uid in sim.teams.get(side, []):
		var u = sim.units.get(uid)
		if u == null or u.signature_move_id == "" or not u.is_alive() or not u.is_final_stage():
			continue
		if not find_signature_card(side, u.id).is_empty():
			continue
		(sides[side]["hand"] as Array).append({
			"card_id": "%s_sig_%s" % [side, u.id], "def_id": "signature",
			"kind": "signature", "arg": "", "unit_id": u.id, "move_id": u.signature_move_id})


# ---------------------------------------------------------------- per tick

func tick(sim, dt: float) -> void:
	for side in sim.sides:
		if side_out(sim, side):
			continue
		var cd: float = float(sides[side].get("swap_cd_left", 0.0))
		if cd > 0.0:
			sides[side]["swap_cd_left"] = cd - dt if cd - dt > TIME_EPSILON else 0.0
		_tick_pokeballs(sim, side, dt)
		_tick_signature(sim, side, dt)
		_tick_signature_ready_time(sim, side, dt)


func _tick_pokeballs(sim, side: String, dt: float) -> void:
	var st: Dictionary = sides[side]
	var pb := _res(sim, "pokeballs")
	if int(st["pokeballs"]) >= int(pb.get("max", 0)):
		st["pokeball_progress"] = 0.0
		return
	var interval: float = float(pb.get("natural_interval", 0.0))
	if interval > 0.0:
		st["pokeball_progress"] = float(st["pokeball_progress"]) + dt / interval
	_settle_pokeballs(sim, side, "natural")


# Turns full progress into pokeballs. At the cap, progress resets to 0 and stops accumulating.
func _settle_pokeballs(sim, side: String, reason: String) -> void:
	var st: Dictionary = sides[side]
	var max_balls: int = int(_res(sim, "pokeballs").get("max", 0))
	while float(st["pokeball_progress"]) >= 1.0 - TIME_EPSILON and int(st["pokeballs"]) < max_balls:
		st["pokeball_progress"] = maxf(0.0, float(st["pokeball_progress"]) - 1.0)
		st["pokeballs"] = int(st["pokeballs"]) + 1
		sim.emit_event("pokeballs_changed", {"side": side, "pokeballs": int(st["pokeballs"]), "delta": 1, "reason": reason})
	if int(st["pokeballs"]) >= max_balls:
		st["pokeball_progress"] = 0.0


# Adds pokeball progress from outside sources such as barrels; nothing accumulates at the cap.
func add_pokeball_progress(sim, side: String, amount: float, reason: String) -> void:
	var st: Dictionary = sides[side]
	if int(st["pokeballs"]) >= int(_res(sim, "pokeballs").get("max", 0)):
		return
	st["pokeball_progress"] = float(st["pokeball_progress"]) + maxf(0.0, amount)
	_settle_pokeballs(sim, side, reason)


func _tick_draw(sim, side: String, dt: float) -> void:
	var interval: float = float(_res(sim, "draw").get("natural_interval", 0.0))
	if interval > 0.0:
		_add_draw_progress(sim, side, dt / interval, "natural")
	_settle_draw(sim, side)


# Adds draw progress and settles it at once (barrel rewards, recycled cards).
func add_draw_progress(sim, side: String, amount: float, reason: String) -> void:
	_add_draw_progress(sim, side, maxf(0.0, amount), reason)
	_settle_draw(sim, side)


# Adds draw progress, capped at 1.0 with a full hand. The source that crosses 1.0 becomes the draw reason.
func _add_draw_progress(sim, side: String, amount: float, reason: String) -> void:
	var st: Dictionary = sides[side]
	var before: float = float(st["draw_progress"])
	var after := before + amount
	if normal_hand_count(side) >= int(_res(sim, "draw").get("hand_max", 0)):
		after = minf(1.0, after)
	if before < 1.0 - TIME_EPSILON and after >= 1.0 - TIME_EPSILON:
		st["draw_reason"] = reason
	st["draw_progress"] = after


# Draws one card when progress is full and there is room. If nothing is eligible, progress waits at 1.0.
func _settle_draw(sim, side: String) -> void:
	var st: Dictionary = sides[side]
	var hand_max: int = int(_res(sim, "draw").get("hand_max", 0))
	while float(st["draw_progress"]) >= 1.0 - TIME_EPSILON and normal_hand_count(side) < hand_max:
		var def_id := _pick_draw(sim, side)
		if def_id == "":
			st["draw_progress"] = minf(1.0, float(st["draw_progress"]))
			break
		st["draw_progress"] = maxf(0.0, float(st["draw_progress"]) - 1.0)
		add_card(sim, side, def_id, String(st["draw_reason"]))
	if normal_hand_count(side) >= hand_max:
		st["draw_progress"] = minf(1.0, float(st["draw_progress"]))


# The active unit charges its signature by stage while on the field (not while entering) and gets a free card when full.
# Charging pauses on the bench; partners never charge.
func _tick_signature(sim, side: String, dt: float) -> void:
	var u = sim.get_active_unit(side)
	if u == null or not u.is_alive() or not u.is_on_field() or u.state == "entering":
		return
	if u.signature_move_id == "" or sim.config.move(u.signature_move_id).is_empty():
		return
	var cooldown_tick: float = dt / sim.move_cooldown_time_multiplier(u)
	if u.signature_cooldown > TIME_EPSILON:
		var rest: float = u.signature_cooldown - cooldown_tick
		u.signature_cooldown = rest if rest > TIME_EPSILON else 0.0
		return
	var was_ready: bool = u.signature_charge >= 1.0 - TIME_EPSILON
	if not was_ready:
		var secs := BattleConfig.signature_charge_seconds(sim.config.card("signature"), sim.config.section("combat"), u.evolution_stage, u.speed, sim.config.move(u.signature_move_id))
		if secs > 0.0:
			u.signature_charge = minf(1.0, u.signature_charge + cooldown_tick / secs)
		_check_signature_ready(sim, u)


# Runs the priority window only while the card is in hand, the unit is fully evolved and it is active and done entering.
# Otherwise it resets, so the player always gets a full window after evolving or swapping back in.
func _tick_signature_ready_time(sim, side: String, dt: float) -> void:
	var active_id := str(sim.active.get(side, ""))
	for uid in sim.teams.get(side, []):
		var u = sim.units.get(uid)
		if u == null:
			continue
		var counting: bool = u.signature_charge >= 1.0 - TIME_EPSILON and not find_signature_card(side, u.id).is_empty() \
			and u.id == active_id and u.state != "entering" and u.is_alive() \
			and int(u.evolution_stage) >= int(u.max_evolution_stage)
		if counting:
			u.signature_ready_time += dt
		else:
			u.signature_ready_time = 0.0


func _check_signature_ready(sim, u) -> void:
	if u.signature_charge < 1.0 - TIME_EPSILON:
		return
	u.signature_charge = 1.0
	if not u.is_final_stage():
		return
	var card := find_signature_card(u.side, u.id)
	if card.is_empty():
		return
	u.signature_ready_time = 0.0
	sim.emit_event("signature_ready", {"side": u.side, "unit_id": u.id, "card": card.duplicate()})


# Units charge before their final stage but cannot hold or use a signature card. On reaching it, the card is dealt, and is
# ready at once if already charged.
func unlock_signature_card(sim, u) -> void:
	if not u.is_final_stage() or u.signature_move_id == "" or not u.is_alive():
		return
	var card := find_signature_card(u.side, u.id)
	if card.is_empty():
		card = {"card_id": "%s_sig_%s" % [u.side, u.id], "def_id": "signature",
			"kind": "signature", "arg": "", "unit_id": u.id, "move_id": u.signature_move_id}
		(sides[u.side]["hand"] as Array).append(card)
	else:
		card["move_id"] = u.signature_move_id
	if u.signature_charge >= 1.0 - TIME_EPSILON:
		_check_signature_ready(sim, u)


# ---------------------------------------------------------------- battle events

# After damage: the defender gains pokeball progress and the attacker draw progress (scaled by
# cards.partner.draw_progress_mult for a partner). Hits may also speed up the active unit's signature, never a partner's.
func on_damage(sim, attacker, target, amount: int, move_id: String, from_partner: bool = false) -> void:
	if target == null or amount <= 0:
		return
	var ratio: float = float(amount) / float(maxi(1, target.max_hp))
	var pb := _res(sim, "pokeballs")
	var st_t: Dictionary = sides[target.side]
	if int(st_t["pokeballs"]) < int(pb.get("max", 0)):
		var gain := minf(float(pb.get("per_hit_cap", 0.0)), ratio * float(pb.get("on_damage_taken_per_hp_ratio", 0.0)))
		if gain > 0.0:
			st_t["pokeball_progress"] = float(st_t["pokeball_progress"]) + gain
			_settle_pokeballs(sim, target.side, "damage_taken")
	if attacker == null or sim.same_team(attacker.side, target.side):
		return
	# Off by default (0), available to special moves. Signatures and identity pseudo-moves never speed it up.
	var dmg_kind := String(sim.config.move(move_id).get("kind", "")) if move_id != "" else ""
	if move_id == "" or dmg_kind == "signature" or dmg_kind == "identity":
		return
	if from_partner or String(sim.active.get(attacker.side, "")) != attacker.id or not attacker.is_on_field() or attacker.state == "entering":
		return
	if attacker.signature_move_id == "" or attacker.signature_cooldown > TIME_EPSILON:
		return
	var sig: Dictionary = sim.config.card("signature")
	var sig_gain := minf(float(sig.get("per_hit_cap", 0.0)), ratio * float(sig.get("on_damage_dealt_per_hp_ratio", 0.0)))
	if sig_gain > 0.0:
		var was_ready: bool = attacker.signature_charge >= 1.0 - TIME_EPSILON
		attacker.signature_charge = minf(1.0, attacker.signature_charge + sig_gain)
		if not was_ready:
			_check_signature_ready(sim, attacker)


# A fainted unit can never play its signature card, so remove it.
func remove_signature_cards(side: String, unit_id: String) -> void:
	if not sides.has(side):
		return
	var hand: Array = sides[side]["hand"]
	for i in range(hand.size() - 1, -1, -1):
		var c: Dictionary = hand[i]
		if String(c["kind"]) == "signature" and String(c["unit_id"]) == unit_id:
			hand.remove_at(i)


# Evolution replaced the signature: point the held card at the new move.
func update_signature_card(side: String, unit_id: String, move_id: String) -> void:
	var card := find_signature_card(side, unit_id)
	if not card.is_empty():
		card["move_id"] = move_id


# Team modes: a side without living units freezes its resources and hand while its teammate fights on. Always false in
# 1v1, where the battle is over by then.
static func side_out(sim, side: String) -> bool:
	return not sim.side_has_alive(side) and sim.team_has_alive(sim.team_of(side))


# ---------------------------------------------------------------- eligibility and recycling

# Living members of the side that are not active, including a partner, which will return to the bench.
static func alive_reserve_count(sim, side: String) -> int:
	var n := 0
	var cur := String(sim.active.get(side, ""))
	for uid in sim.teams.get(side, []):
		var u = sim.units.get(uid)
		if u != null and u.id != cur and u.is_alive():
			n += 1
	return n


# Every living member has reached its final stage.
static func team_fully_evolved(sim, side: String) -> bool:
	for uid in sim.teams.get(side, []):
		var u = sim.units.get(uid)
		if u != null and u.is_alive() and not u.is_final_stage():
			return false
	return true


# Why a card can never be played again (the recycle reason), or "" if it still might be.
static func dead_card_reason(sim, side: String, card: Dictionary) -> String:
	match String(card.get("kind", "")):
		"partner":
			if alive_reserve_count(sim, side) == 0:
				return "no_bench"
		"evolve":
			if team_fully_evolved(sim, side):
				return "max_stage"
	return ""


# Recycles dead cards at once: removes them, refunds draw progress and emits the private card_recycled. The swap card is
# never recycled, only greyed out.
func recycle_dead_cards(sim, side: String) -> void:
	if not sides.has(side) or int(hidden_hand_count.get(side, -1)) >= 0:
		return
	var hand: Array = sides[side]["hand"]
	var refund: float = float(sim.config.card("draw_rules").get("recycle_draw_progress", 0.0))
	var i := 0
	while i < hand.size():
		var card: Dictionary = hand[i]
		var reason := dead_card_reason(sim, side, card)
		if reason == "":
			i += 1
			continue
		hand.remove_at(i)
		sim.emit_event("card_recycled", {"side": side, "card_id": String(card["card_id"]), "def_id": String(card["def_id"]), "reason": reason, "refund": refund})
		if refund > 0.0:
			add_draw_progress(sim, side, refund, "natural")


# Draw weight of a card under the current conditions.
func draw_weight(sim, side: String, def_id: String) -> float:
	var kind: String = sim.config.card_kind(def_id)
	# Swap and signature cards are not in the draw pool.
	if kind == "signature" or kind == "swap" or not KINDS.has(kind):
		return 0.0
	var w := float(sim.config.card(def_id).get("weight", 0.0))
	match kind:
		"partner":
			if not partner_cards_on(sim) or sim.get_bench_units(side).is_empty():
				w = 0.0
			elif sim.partner_of_team(sim.team_of(side)) != "":
				w *= float(sim.config.card("draw_rules").get("partner_weight_when_active", 0.0))
		"evolve":
			if team_fully_evolved(sim, side):
				w = 0.0
			else:
				# Evolve cannot be played while the active unit is fully evolved, so lower its weight to avoid filling the hand.
				var a = sim.get_active_unit(side)
				if a != null and a.is_final_stage():
					w *= float(sim.config.card("draw_rules").get("evolve_weight_when_active_final", 1.0))
	return maxf(0.0, w)


# Weighted draw over the eligible cards, in sorted id order, so the result depends only on sim.draw_rng[side].
func _pick_draw(sim, side: String) -> String:
	var defs: Dictionary = sim.config.section("cards")
	var ids: Array = defs.keys()
	ids.sort()
	var pool: Array[String] = []
	var weights: Array[float] = []
	var total := 0.0
	for id in ids:
		var def_id := String(id)
		if not defs[id] is Dictionary:
			continue
		var w := draw_weight(sim, side, def_id)
		if w <= 0.0:
			continue
		pool.append(def_id)
		weights.append(w)
		total += w
	if pool.is_empty():
		return ""
	var r: float = (sim.draw_rng[side] as RandomNumberGenerator).randf() * total
	for i in pool.size():
		r -= weights[i]
		if r < 0.0:
			return pool[i]
	return pool[pool.size() - 1]


# ---------------------------------------------------------------- hand

# For swap, returns the side's only standing card (creating it if needed) and emits nothing.
func add_card(sim, side: String, def_id: String, reason: String, unit_id: String = "", move_id: String = "") -> Dictionary:
	if ["swap", "shield", "partner", "evolve"].has(sim.config.card_kind(def_id)):
		for c in sides[side]["hand"]:
			if String((c as Dictionary).get("kind", "")) == sim.config.card_kind(def_id):
				return c
		ensure_fixed_cards(sim, side)
		return find_card(side, "%s_%s" % [side, sim.config.card_kind(def_id)])
	var st: Dictionary = sides[side]
	st["next_card"] = int(st["next_card"]) + 1
	var def: Dictionary = sim.config.card(def_id)
	var card := {
		"card_id": "%s_c%d" % [side, int(st["next_card"])],
		"def_id": def_id,
		"kind": sim.config.card_kind(def_id),
		"arg": String(def.get("arg", "")),
		"unit_id": unit_id,
		"move_id": move_id,
	}
	(st["hand"] as Array).append(card)
	if String(card["kind"]) != "signature":
		sim.emit_event("card_drawn", {"side": side, "card": card.duplicate(), "reason": reason})
	return card


# Number of random cards (shield / partner / evolve), which hand_max limits.
func random_hand_count(side: String) -> int:
	if not sides.has(side):
		return 0
	var n := 0
	for c in sides[side]["hand"]:
		var k := String((c as Dictionary)["kind"])
		if k != "signature" and k != "swap":
			n += 1
	return n


# Older name of random_hand_count.
func normal_hand_count(side: String) -> int:
	return random_hand_count(side)


func find_card(side: String, card_id: String) -> Dictionary:
	if not sides.has(side):
		return {}
	for c in sides[side]["hand"]:
		if String((c as Dictionary)["card_id"]) == card_id:
			return c
	return {}


func find_signature_card(side: String, unit_id: String) -> Dictionary:
	if not sides.has(side):
		return {}
	for c in sides[side]["hand"]:
		var card: Dictionary = c
		if String(card["kind"]) == "signature" and String(card["unit_id"]) == unit_id:
			return card
	return {}


func get_hand(side: String) -> Array:
	var out: Array = []
	if not sides.has(side):
		return out
	for c in sides[side]["hand"]:
		out.append((c as Dictionary).duplicate())
	return out


func get_side_state(side: String) -> Dictionary:
	if not sides.has(side):
		return {"pokeballs": 0, "pokeball_progress": 0.0, "draw_progress": 0.0, "hand_count": 0, "random_hand_count": 0, "swap_cooldown": 0.0}
	var st: Dictionary = sides[side]
	var hidden: int = int(hidden_hand_count.get(side, -1))
	var hidden_r: int = int(hidden_random_count.get(side, -1))
	return {
		"pokeballs": int(st["pokeballs"]),
		"pokeball_progress": float(st["pokeball_progress"]),
		"draw_progress": float(st["draw_progress"]),
		"hand_count": hidden if hidden >= 0 else (st["hand"] as Array).size(),
		"random_hand_count": hidden_r if hidden >= 0 else random_hand_count(side),
		"swap_cooldown": float(st.get("swap_cd_left", 0.0)),
	}


# card_id is a hand instance id or a card definition id; 0 if neither exists.
func get_card_cost(sim, card_id: String, side: String) -> int:
	var card := find_card(side, card_id)
	var def_id: String = String(card["def_id"]) if not card.is_empty() else card_id
	return int(sim.config.card(def_id).get("cost", 0))


# ---------------------------------------------------------------- playing

# auto = true: signature released by the unit AI, which is free and skips the pokeball check unless auto_costs_pokeballs.
func can_play(sim, side: String, card_id: String, target: Dictionary, auto: bool = false) -> Dictionary:
	var card := find_card(side, card_id)
	var cost := 0
	if not card.is_empty():
		cost = int(sim.config.card(String(card["def_id"])).get("cost", 0))
		if auto and String(card["kind"]) == "signature" and not bool(sim.config.card("signature").get("auto_costs_pokeballs", false)):
			cost = 0
	var reason := _check(sim, side, card, target, cost, auto)
	return {"ok": reason == "", "reason": reason, "cost": cost}


# Checks in order: battle state, hand, card definition, field state, cost, target.
func _check(sim, side: String, card: Dictionary, target: Dictionary, cost: int, auto: bool) -> String:
	if sim.is_over:
		return "battle_over"
	if not sim.sides.has(side):
		return "card_not_in_hand"
	# A team that has just lost its last unit counts as over even before is_over is set at the end of the tick.
	if not sim.team_has_alive(sim.team_of(side)):
		return "battle_over"
	for es in sim.enemy_sides(side):
		if not sim.team_has_alive(sim.team_of(es)):
			return "battle_over"
	if card.is_empty():
		return "card_not_in_hand"
	var def_id := String(card["def_id"])
	var kind := String(card["kind"])
	if sim.config.card(def_id).is_empty() or not KINDS.has(kind):
		return "unknown_card"
	if auto and kind != "signature":
		return "unknown_card"
	# Team modes: a side without living units cannot play its remaining cards.
	if not sim.side_has_alive(side):
		return "owner_not_active"
	var st: Dictionary = sides[side]
	match kind:
		"swap":
			var cur = sim.get_active_unit(side)
			if cur != null and cur.state == "entering":
				return "swap_in_progress"
			if sim.get_bench_units(side).is_empty():
				return "no_bench"
			if float(st.get("swap_cd_left", 0.0)) > TIME_EPSILON:
				return "swap_cooldown"
		"partner":
			if not partner_cards_on(sim):
				return "unknown_card"
			# At most one partner per team, including the teammate's.
			if sim.partner_of_team(sim.team_of(side)) != "":
				return "partner_active"
			var bench: Array = sim.get_bench_units(side)
			if bench.is_empty():
				return "no_bench"
			if target.has("unit_id"):
				var t = sim.units.get(String(target["unit_id"]))
				if t != null and bench.has(t) and t.partner_cooldown > TIME_EPSILON:
					return "partner_cooldown"
			elif sim.get_partner_targets(side).is_empty():
				return "partner_cooldown"
		"evolve":
			var cur = sim.get_active_unit(side)
			if cur == null or not cur.is_alive() or not cur.is_on_field():
				return "owner_not_active"
			if cur.is_final_stage():
				return "max_stage"
			if cur.evolution_lock() > 0:
				return "level_locked"
			if cur.state == "entering" or cur.state == "channeling" or sim.is_clashing(cur.id):
				return "unit_busy"
		"signature":
			if sim.config.move(String(card["move_id"])).is_empty():
				return "unknown_card"
			var owner = sim.units.get(String(card["unit_id"]))
			if owner == null or String(sim.active.get(side, "")) != owner.id or not owner.is_alive() or not owner.is_on_field():
				return "owner_not_active"
			if not owner.is_final_stage():
				return "signature_cooldown"
			if owner.state == "entering" or owner.state == "channeling" or sim.is_held_by_toss(owner.id) or sim.is_clashing(owner.id):
				return "unit_busy"
			if owner.signature_cooldown > TIME_EPSILON or owner.signature_charge < 1.0 - TIME_EPSILON:
				return "signature_cooldown"
	if int(st["pokeballs"]) < cost:
		return "insufficient_pokeballs"
	if resolve_target(sim, side, card, target).is_empty():
		return "invalid_target"
	return ""


# Resolves the requested target to the one that will be used, or {} if it is invalid.
func resolve_target(sim, side: String, card: Dictionary, target: Dictionary) -> Dictionary:
	match String(card["kind"]):
		"swap":
			if target.has("unit_id"):
				var uid := String(target["unit_id"])
				if uid == "" or sim.pick_swap_target(side, uid) == "":
					return {}
				return {"unit_id": uid}
			var auto_id: String = sim.get_swap_target(side)
			return {"unit_id": auto_id} if auto_id != "" else {}
		"shield":
			var uid := String(target.get("unit_id", ""))
			if uid == "":
				uid = String(sim.active.get(side, ""))
			for ally in sim.sides:
				if not sim.same_team(side, String(ally)) or String(sim.active.get(ally, "")) != uid:
					continue
				var protected_unit = sim.get_active_unit(String(ally))
				if protected_unit != null and protected_unit.is_alive() and protected_unit.is_on_field():
					return {"unit_id": uid}
			return {}
		"evolve":
			var cur = sim.get_active_unit(side)
			if cur == null or not cur.is_alive() or not cur.is_on_field():
				return {}
			if target.has("unit_id") and String(target["unit_id"]) != cur.id:
				return {}
			return {"unit_id": cur.id}
		"partner":
			var valid: Array = sim.get_partner_targets(side)
			if target.has("unit_id"):
				var pid := String(target["unit_id"])
				return {"unit_id": pid} if valid.has(pid) else {}
			return {"unit_id": String(valid[0])} if not valid.is_empty() else {}
		"signature":
			if not target.has("point"):
				return {}
			var sp: Variant = target["point"]
			if not _is_vec(sp) or not _in_arena(sim, Vector2(sp)):
				return {}
			return {"point": Vector2(sp)}
	return {}


func play(sim, side: String, card_id: String, target: Dictionary, auto: bool = false) -> bool:
	var check := can_play(sim, side, card_id, target, auto)
	if not bool(check["ok"]):
		if not auto:
			sim.emit_event("card_rejected", {"side": side, "card_id": card_id, "reason": String(check["reason"])})
		return false
	var card := find_card(side, card_id)
	var cost: int = int(check["cost"])
	var resolved := resolve_target(sim, side, card, target)
	var st: Dictionary = sides[side]
	var hand: Array = st["hand"]
	if String(card["kind"]) == "swap":
		# The standing card stays in hand and starts its minimum interval.
		st["swap_cd_left"] = maxf(0.0, float(sim.config.card("swap").get("min_interval", 0.0)))
	sim.emit_event("card_played", {
		"side": side,
		"card_id": card_id,
		"def_id": String(card["def_id"]),
		"kind": String(card["kind"]),
		"arg": String(card["arg"]),
		"unit_id": String(card["unit_id"]),
		"target": resolved.duplicate(),
		"cost": cost,
		"auto": auto,
	})
	if cost != 0:
		st["pokeballs"] = int(st["pokeballs"]) - cost
		sim.emit_event("pokeballs_changed", {"side": side, "pokeballs": int(st["pokeballs"]), "delta": -cost, "reason": "card"})
	var def: Dictionary = sim.config.card(String(card["def_id"]))
	match String(card["kind"]):
		"swap":
			sim.swap_in(side, String(resolved["unit_id"]), false)
		"shield":
			sim.apply_shield(sim.units[String(resolved["unit_id"])], float(def.get("duration", 0.0)), float(def.get("damage_reduction", 0.0)))
		"partner":
			sim.summon_partner(side, String(resolved["unit_id"]), float(def.get("duration", 0.0)))
		"evolve":
			sim.evolve_unit(sim.units[String(resolved["unit_id"])])
		"signature":
			var owner = sim.units[String(card["unit_id"])]
			owner.signature_charge = 0.0
			owner.signature_ready_time = 0.0
			owner.signature_cooldown = maxf(0.0, float(def.get("cooldown_after_play", 0.0)))
			sim.start_signature(owner, String(card["move_id"]), Vector2(resolved["point"]))
	return true


# ---------------------------------------------------------------- target queries

# See battle_sim.card_targets. An id that is not in hand is read as a card definition (a signature must be an instance).
# preview = false: ok / reason match can_play_card (card_not_in_hand, or battle_over once the battle has ended).
# preview = true: computed as if the card were held.
func card_targets(sim, side: String, card_id: String, preview: bool = false) -> Array:
	var out: Array = []
	if not sim.sides.has(side):
		return out
	var card := find_card(side, card_id)
	var held := not card.is_empty()
	if not held:
		var def: Dictionary = sim.config.card(card_id)
		var kind: String = sim.config.card_kind(card_id)
		if def.is_empty() or not KINDS.has(kind) or kind == "signature":
			return out
		card = {"card_id": "", "def_id": card_id, "kind": kind, "arg": String(def.get("arg", "")), "unit_id": "", "move_id": ""}
	var cost := int(sim.config.card(String(card["def_id"])).get("cost", 0))
	match String(card["kind"]):
		"swap", "partner":
			var cur := String(sim.active.get(side, ""))
			for uid in sim.teams.get(side, []):
				if String(uid) == cur:
					continue
				var u = sim.units.get(uid)
				if u == null:
					continue
				var reason := "fainted" if not u.is_alive() else _check(sim, side, card, {"unit_id": u.id}, cost, false)
				out.append(_target_entry(sim, u, reason))
		"evolve", "shield":
			var a = sim.get_active_unit(side)
			if a != null:
				var e := _target_entry(sim, a, _check(sim, side, card, {"unit_id": a.id}, cost, false))
				if String(card["kind"]) == "evolve":
					var nxt: int = mini(a.evolution_stage + 1, a.max_evolution_stage)
					e["next_stage"] = nxt
					e["max_stage"] = a.max_evolution_stage
					e["next_name_key"] = _stage_name_key(sim, a, nxt)
				out.append(e)
			if String(card["kind"]) == "shield":
				for ally in sim.sides:
					if String(ally) == side or not sim.same_team(side, String(ally)):
						continue
					var protected_unit = sim.get_active_unit(String(ally))
					if protected_unit != null:
						out.append(_target_entry(sim, protected_unit, _check(sim, side, card, {"unit_id": protected_unit.id}, cost, false)))
		"signature":
			var owner = sim.units.get(String(card["unit_id"]))
			if owner != null:
				var p: Vector2 = sim.arena.clamp_to_bounds(owner.position, 0.0)
				var e2 := _target_entry(sim, owner, _check(sim, side, card, {"point": p}, cost, false))
				e2["move_id"] = String(card["move_id"])
				out.append(e2)
	if not held and not preview:
		# Not in hand: the same card-level reason as can_play_card applies to every target.
		var not_held := _check(sim, side, {}, {}, 0, false)
		for e3 in out:
			e3["ok"] = false
			e3["reason"] = not_held
	return out


func _target_entry(sim, u, reason: String) -> Dictionary:
	return {
		"unit_id": u.id,
		"creature_id": u.creature_id,
		"stage": u.evolution_stage,
		"name_key": _stage_name_key(sim, u, u.evolution_stage),
		"ok": reason == "",
		"reason": reason,
	}


static func _stage_name_key(sim, u, stage: int) -> String:
	var creature: Dictionary = sim.config.creature(u.creature_id)
	var evo: Variant = creature.get("evolution", {})
	if evo is Dictionary and (evo as Dictionary).get("stages", []) is Array:
		for s in (evo as Dictionary)["stages"]:
			if s is Dictionary and int((s as Dictionary).get("stage", 0)) == stage:
				return String((s as Dictionary).get("name_key", "pokemon.%s.stage%d" % [u.creature_id, stage]))
	return "pokemon.%s.stage%d" % [u.creature_id, stage]


# ---------------------------------------------------------------- snapshots

func snapshot_sides(sim) -> Dictionary:
	var out := {}
	for side in sim.sides:
		out[side] = get_side_state(side)
	return out


# Only viewer_side's hand is known; for other sides, and for all when it is "", only the count is.
func load_snapshot(sim, sides_snap: Dictionary, viewer_side: String, hand_snap: Array) -> void:
	ensure_sides(sim)
	for side in sim.sides:
		var src: Dictionary = sides_snap.get(side, {}) if sides_snap.get(side, {}) is Dictionary else {}
		var st: Dictionary = sides.get(side, {})
		st["pokeballs"] = int(src.get("pokeballs", 0))
		st["pokeball_progress"] = float(src.get("pokeball_progress", 0.0))
		st["draw_progress"] = float(src.get("draw_progress", 0.0))
		st["swap_cd_left"] = float(src.get("swap_cooldown", 0.0))
		var hand: Array = []
		if side == viewer_side:
			for c in hand_snap:
				if not c is Dictionary:
					continue
				var d: Dictionary = c
				hand.append({
					"card_id": String(d.get("card_id", "")),
					"def_id": String(d.get("def_id", "")),
					"kind": String(d.get("kind", "")),
					"arg": String(d.get("arg", "")),
					"unit_id": String(d.get("unit_id", "")),
					"move_id": String(d.get("move_id", "")),
				})
			hidden_hand_count[side] = -1
			hidden_random_count[side] = -1
		else:
			hidden_hand_count[side] = int(src.get("hand_count", 0))
			hidden_random_count[side] = int(src.get("random_hand_count", maxi(0, int(src.get("hand_count", 0)) - 1)))
		st["hand"] = hand
		sides[side] = st
		if side == viewer_side:
			# Removes duplicates and keeps the standing swap card first with its fixed id; older snapshots may lack it.
			ensure_fixed_cards(sim, side)
			ensure_signature_cards(sim, side)


# ---------------------------------------------------------------- helpers

static func _res(sim, group: String) -> Dictionary:
	var v: Variant = sim.config.section("resources").get(group, {})
	return v as Dictionary if v is Dictionary else {}


static func _is_vec(v: Variant) -> bool:
	return typeof(v) == TYPE_VECTOR2 or typeof(v) == TYPE_VECTOR2I


static func _in_arena(sim, p: Vector2) -> bool:
	return p.x >= 0.0 and p.y >= 0.0 and p.x <= sim.arena.size.x and p.y <= sim.arena.size.y
