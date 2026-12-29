extends RefCounted

# Two ultimates at once, in a battle for two. When both partners on the field are fully grown and the ultimate of either is
# charged, both trainers can press their ultimate together: both go at once, the other one even if it was not charged yet, and
# both begin to charge from nothing. Whoever presses first waits a moment for the friend; if nobody answers, a charged
# ultimate goes alone and one that was not charged does nothing and loses nothing.
# Only the adventure referee attaches this. It draws no random numbers and emits nothing but its own events; without a press
# the battle is step by step the same.

const WAIT := 0.9        # seconds the first press waits for the second, as both see it
const ON_THE_WAY := 0.2  # and for the message of the second, which may come from another home
const NOTICE := 0.3      # the offer goes dark this long before a charged ultimate may go off by itself: a press that was made
                         # while it was lit still arrives in time

var _first := {}         # {side, until, ready}: the press that waits


# {a, b} -> what the hands show: whether both can go now, who waits and how long still. A charged ultimate that nobody
# uses goes off by itself some seconds later (UnitAI); the offer ends a little before that.
# people: the sides played by somebody who is there. Anything else (a friend who is away, an AI) offers nothing.
func state(sim, people: Array) -> Dictionary:
	var on := offered(sim, people) and (not _first.is_empty() or _until_auto(sim, people) > NOTICE)
	return {"on": on, "first": str(_first.get("side", "")) if on else "", "left": maxf(0.0, float(_first.get("until", 0.0)) - ON_THE_WAY - sim.elapsed) if on and not _first.is_empty() else 0.0}


static func offered(sim, people: Array) -> bool:
	if people.size() != 2 or not sim.same_team(str(people[0]), str(people[1])):
		return false
	return people.all(func(side): return _could(sim, side)) and people.any(func(side): return ready(sim, side))


# Seconds until the first of the charged ultimates may go off by itself.
static func _until_auto(sim, people: Array) -> float:
	var out := INF
	for side in people:
		var u = sim.get_active_unit(side)
		if u != null and u.signature_ready_time > 0.0:
			out = minf(out, float(sim.config.card("signature").get("manual_priority_window", 0.0)) - u.signature_ready_time)
	return out


# The ultimate card of the creature on the field, or {}.
static func card_of(sim, side: String) -> Dictionary:
	var u = sim.get_active_unit(side)
	return sim.rules.find_signature_card(side, u.id) if u != null and u.is_alive() and u.is_final_stage() else {}


# It could go by itself right now.
static func ready(sim, side: String) -> bool:
	var card := card_of(sim, side)
	if card.is_empty():
		return false
	return bool(sim.can_play_card(side, str(card["card_id"]), _aim(sim, side, card)).get("ok", false))


# It could go if it were charged: nothing but the charge is in the way.
static func _could(sim, side: String) -> bool:
	var u = sim.get_active_unit(side)
	if u == null:
		return false
	var charge: float = u.signature_charge
	var rest: float = u.signature_cooldown
	u.signature_charge = 1.0
	u.signature_cooldown = 0.0
	var out := ready(sim, side)
	u.signature_charge = charge
	u.signature_cooldown = rest
	return out


static func _aim(sim, side: String, card: Dictionary) -> Dictionary:
	var u = sim.get_active_unit(side)
	return {"point": sim.best_signature_aim(u, str(card["move_id"])).get("point", u.position)}


# A trainer pressed their ultimate. True when it belongs here: it waits for the friend, or both went. False: it is an
# ordinary ultimate. A second press of the same trainer while they wait changes nothing.
func press(sim, people: Array, side: String) -> bool:
	if not side in people or not offered(sim, people) or _first.is_empty() and _until_auto(sim, people) <= 0.0:
		return false
	if _first.is_empty():
		for each in people:
			sim.held_ultimates[each] = true
		_first = {"side": side, "until": sim.elapsed + WAIT + ON_THE_WAY}
		sim.emit_event("tandem_waiting", {"side": side, "left": WAIT})
	elif str(_first["side"]) != side:
		_first = {}
		sim.held_ultimates.clear()
		_both(sim, people)
	return true


# Every step, before the battle goes on: ends the waiting when nobody answered, or when the friend cannot any more.
func tick(sim, people: Array) -> void:
	if _first.is_empty() or offered(sim, people) and sim.elapsed < float(_first["until"]):
		return
	var side := str(_first["side"])
	_first = {}
	sim.held_ultimates.clear()
	sim.emit_event("tandem_over", {"side": side})
	if side in sim.sides and ready(sim, side):
		_play(sim, side)


# Both were asked whether they could a moment ago, in this same step, so both go.
func _both(sim, people: Array) -> void:
	var units := []
	var before := []
	for side in people:
		var u = sim.get_active_unit(side)
		before.append([u, u.signature_charge, u.signature_cooldown])
		u.signature_charge = 1.0
		u.signature_cooldown = 0.0
		units.append(u.id)
	sim.emit_event("tandem_started", {"sides": people.duplicate(), "units": units})
	for i in people.size():
		if not _play(sim, people[i]):
			push_error("tandem: the ultimate of %s did not go" % people[i])
			before[i][0].signature_charge = before[i][1]
			before[i][0].signature_cooldown = before[i][2]


static func _play(sim, side: String) -> bool:
	var card := card_of(sim, side)
	return not card.is_empty() and bool(sim.play_card(side, str(card["card_id"]), _aim(sim, side, card)))
