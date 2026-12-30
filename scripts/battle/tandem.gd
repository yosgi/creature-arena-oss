extends RefCounted

# Two ultimates at once, in a battle for two. When both partners on the field are fully grown and the ultimate of either is
# charged, both trainers can press their ultimate together: both go at once, the other one even if it was not charged yet, and
# both begin to charge from nothing. Whoever presses first waits a moment for the friend; if nobody answers, a charged
# ultimate goes alone and one that was not charged does nothing and loses nothing. Alone goes only the creature whose trainer
# pressed: one that came in meanwhile keeps its charge.
# One trainer is asked for one thing at a time. While a card of the friend is lit against an attack (timed_press.gd) nobody
# calls them: the waiting goes on, and begins anew when that card is over, or when whoever it brought in has arrived. If they
# press their ultimate meanwhile both go at once, and the lit card can still be played; only somebody who is just coming in
# is waited for.
# Only the adventure referee attaches this. It draws no random numbers and emits nothing but its own events; without a press
# the battle is step by step the same.

const WAIT := 0.9        # seconds the first press waits for the second, as both see it
const ON_THE_WAY := 0.2  # and for the message of the second, which may come from another home
const NOTICE := 0.3      # the offer goes dark this long before a charged ultimate may go off by itself: a press that was made
                         # while it was lit still arrives in time

const LONGEST := 4.0     # seconds after which even a friend with a lit card is waited for no more: the card against an
                         # ultimate that lights at the very end of the wait still fits, with the whole wait after it

var _first := {}         # {side, until, began, answered, cards, units}: the press that waits. cards: side -> the creature that had a lit card;
                         # units: side -> the creature its trainer pressed for


# {a, b} -> what the hands show: whether both can go now, who waits and how long still. A charged ultimate that nobody
# uses goes off by itself some seconds later (UnitAI); the offer ends a little before that.
# people: the sides played by somebody who is there. Anything else (a friend who is away, an AI) offers nothing.
# busy: the sides that have something else to do first; their hand asks for nothing here, but a press counts.
func state(sim, people: Array) -> Dictionary:
	var busy := people.filter(func(side): return _lit(sim, side) or _coming(sim, side))
	if _first.is_empty():
		return {"on": offered(sim, people) and _until_auto(sim, people) > NOTICE, "first": "", "left": 0.0, "busy": busy, "answered": false}
	if not _goes_on(sim, people):
		return {"on": false, "first": "", "left": 0.0, "busy": busy, "answered": false}
	var left: float = WAIT if _first["answered"] or _put_off(sim, people) else clampf(float(_first["until"]) - ON_THE_WAY - sim.elapsed, 0.0, WAIT)
	return {"on": true, "first": str(_first["side"]), "left": left, "busy": busy, "answered": _first["answered"]}


# A card of this trainer is lit right now.
static func _lit(sim, side: String) -> bool:
	return sim.timed != null and sim.timed.lit(sim, side)


# The lit card was a switch, and whoever it brought in is on the way. (After a fall nobody is waited for.)
func _coming(sim, side: String) -> bool:
	var before := str(_first.get("cards", {}).get(side, ""))
	var u = sim.get_active_unit(side)
	return before != "" and u != null and u.id != before and u.state == "entering" and u.is_alive() and u.is_final_stage() and sim.units[before].is_alive()


func _goes_on(sim, people: Array) -> bool:
	return people.size() == 2 and (offered(sim, people) or people.any(func(side): return _coming(sim, side)))


# The time of the friend does not run yet. The one who waits may have a lit card as well: that alone puts nothing off.
func _put_off(sim, people: Array) -> bool:
	return people.any(func(side): return _coming(sim, side) or side != str(_first["side"]) and _lit(sim, side))


func _notice_cards(sim, people: Array) -> void:
	for side in people:
		if _lit(sim, side):
			_first["cards"][side] = str(sim.active.get(side, ""))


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
# ordinary ultimate. A second press of the same trainer while they wait changes nothing, unless it is for another creature.
func press(sim, people: Array, side: String) -> bool:
	if _first.is_empty():
		if not side in people or not offered(sim, people) or _until_auto(sim, people) <= 0.0:
			return false
		for each in people:
			sim.held_ultimates[each] = true
		_first = {"side": side, "until": sim.elapsed + WAIT + ON_THE_WAY, "began": sim.elapsed, "answered": false, "cards": {}, "units": {side: str(sim.active.get(side, ""))}}
		_notice_cards(sim, people)
		sim.emit_event("tandem_waiting", {"side": side, "left": WAIT})
		return true
	if not side in people or not _goes_on(sim, people):
		return false
	_first["units"][side] = str(sim.active.get(side, ""))
	if str(_first["side"]) != side:
		_first["answered"] = true
		_go(sim, people)
	return true


# Both pressed: they go at once, or as soon as whoever is just coming in is there.
func _go(sim, people: Array) -> bool:
	if not _first["answered"] or not offered(sim, people) \
			or sim.elapsed - float(_first["began"]) < LONGEST and people.any(func(side): return _coming(sim, side)):
		return false
	_first = {}
	sim.held_ultimates.clear()
	_both(sim, people)
	return true


# Every step, before the battle goes on: ends the waiting when nobody answered, or when the friend cannot any more.
func tick(sim, people: Array) -> void:
	if _first.is_empty():
		return
	_notice_cards(sim, people)
	if _go(sim, people):
		return
	var end: float = float(_first["began"]) + LONGEST
	if _goes_on(sim, people) and sim.elapsed < end:
		if _first["answered"]:
			return
		# The friend always gets the whole time once the card is over; what does not fit any more is not begun.
		if _put_off(sim, people) and sim.elapsed + WAIT + ON_THE_WAY <= end:
			_first["until"] = sim.elapsed + WAIT + ON_THE_WAY
		if sim.elapsed < float(_first["until"]) and not (_put_off(sim, people) and sim.elapsed + WAIT + ON_THE_WAY > end):
			return
	var side := str(_first["side"])
	var units: Dictionary = _first["units"]
	_first = {}
	sim.held_ultimates.clear()
	sim.emit_event("tandem_over", {"side": side})
	for each in units:
		if each in sim.sides and str(sim.active.get(each, "")) == units[each] and ready(sim, each):
			_play(sim, each)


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
