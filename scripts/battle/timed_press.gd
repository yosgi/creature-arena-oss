extends RefCounted

# Cards played at the right moment. When a hard attack is about to land on the trainer's own creature and the card that
# answers it could be played right now, that card lights up; played as the attack lands it does more than usual.
# The card itself never changes: early, late or without a light it does what it always did, and costs the same.
# Only the adventure referee attaches this; elsewhere sim.timed is null. While nobody times a card the battle is exactly
# the same: nothing here draws random numbers or changes the simulation.
#
# The referee decides everything. A card says which prompt it answers and how far from the moment it was played; the claim
# is only believed within the time a message may honestly take (LATENCY), so a forged one gains nothing worth having.
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const UltimateForecast := preload("res://scripts/battle/ultimate_forecast.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const BattleRewind := preload("res://scripts/battle/battle_rewind.gd")

const GOOD := 0.17             # seconds around the moment
const PERFECT := 0.07
const WIDE := 1.8              # factor of both windows with the "wider" setting, and for a trainer's first prompt
const LEAD := 0.9              # the card is lit for at most this long before the moment
const LEAD_ULTIMATE := 1.5     # an ultimate announces itself longer
const MIN_LEAD := 0.6          # attacks that leave less time light nothing
const GAP := 5.0               # seconds between two prompts of one trainer; an ultimate does not wait for it
const OPENING := 3.0           # none before the battle has begun properly
const GUARD_SHARE := 0.08      # smaller hits (share of max HP) are not worth a card
const CARDS := {"guard": "shield", "dodge": "swap"} # kind of prompt -> kind of card that answers it
const ASIDE := 70.0            # an ultimate that still hits this far to both sides is one to get away from
const COVER := 1.5             # after a switch in time what is left of that ultimate hits the newcomer softer for this long, as a shield in time would
const CUT := {"good": 0.25, "perfect": 0.50}       # of the damage a shield lets through
const BACK := {"good": 0.20, "perfect": 0.40}      # of an energy ball, returned
const LOOK_AGAIN := 0.15       # seconds between two forecasts of an ultimate that a card is waiting for
const GUARD_TIME := 0.5        # the guard also covers later hits of the same attack
const TOGETHER := 2.0          # two partners who both press in time within this get a small shared moment, worth nothing
const LATENCY := 0.3           # how late a press may arrive: a slow line between two homes
const STEP := 0.08             # presses made between two referee steps are a little ahead of the simulation

var trainers: Dictionary = {}  # side -> {mode: "on" | "wide" | "off", known: bool}; only seats played by a person
var known: Dictionary = {}     # side -> true once that trainer has pressed in time
var _open: Dictionary = {}     # side -> prompt
var _last: Dictionary = {}     # side -> time of the last prompt
var _hits: Dictionary = {}     # side -> time of its last press in time, until it was part of a shared moment
var _answered: Dictionary = {} # side -> the last ultimate that lit a card
var _again: Dictionary = {}    # side -> the last ultimate that may light its card a second time
var _looked: Dictionary = {}   # "side cast" -> time of the last forecast for a card that is not lit yet
var _next := 1
var _fatal: Dictionary = {}    # side -> true: the blow of its open prompt was more than the creature had left in this tick
var _stakes: Dictionary = {}   # side -> {unit, hurt}: prompts that could still be answered as this tick began
var _standing: Array = []      # sides whose creature is about to be beaten, while their press may still arrive
var _fallen: Dictionary = {}   # side -> number of the last prompt whose creature was beaten


# mode: the setting of the trainer. known: false slows the first prompts down with wider windows.
func seat(side: String, mode: String, is_known: bool) -> void:
	trainers[side] = {"mode": mode if mode in ["on", "wide", "off"] else "on", "known": is_known}


func leave(side: String) -> void:
	trainers.erase(side)


# Runs at the end of every step.
func tick(sim) -> void:
	var evolving: bool = sim.comeback != null and sim.comeback.frozen()
	var still: bool = sim.is_over or evolving or (sim.story != null and sim.story.frozen())
	for side in _open.keys():
		var prompt: Dictionary = _open[side]
		# The hit a press answers may be the one that makes a partner evolve: the press is on its way (see wait).
		if evolving and not sim.is_over and prompt["kind"] == "guard" and prompt["grade"] == "" and trainers.has(side) and String(sim.active.get(side, "")) == String(prompt["unit_id"]) \
				and sim.elapsed - float(prompt["moment"]) >= -float(prompt["good"]):
			continue
		_follow_up(sim, side, prompt, still)
	if still or sim.elapsed < OPENING:
		return
	for side in trainers:
		if _open.has(side) or trainers[side]["mode"] == "off" or not sim.active.has(side):
			continue
		var mine = sim.get_active_unit(side)
		if mine == null or not mine.is_targetable() or mine.state in ["entering", "channeling"]:
			continue
		var found := _incoming(sim, mine)
		if found.is_empty() or not found["cast"] and sim.elapsed - float(_last.get(side, -INF)) < GAP or not can_answer(sim, side, found["kind"], found["left"]):
			continue
		_start(sim, side, mine, found)


# Whether the trainer holds the card, can pay for it and may play it now, and it would add something: a shield that is
# still up when the attack lands is already the answer.
static func can_answer(sim, side: String, kind: String, left := 0.0) -> bool:
	var mine = sim.get_active_unit(side)
	if mine == null or kind == "guard" and mine.shield_time_left > left:
		return false
	for card in sim.rules.get_hand(side):
		if String(card["kind"]) == CARDS[kind]:
			var whom: String = sim.pick_swap_target(side, "") if kind == "dodge" else mine.id
			return whom != "" and bool(sim.can_play_card(side, String(card["card_id"]), {"unit_id": whom}).get("ok", false))
	return false


# While a partner evolves the battle and its clock stand still, but a press made in time still arrives. Only the prompts it
# could be for stay open, as long as they would have, and nothing else happens here.
func wait(sim, delta: float) -> void:
	for side in _open.keys():
		var prompt: Dictionary = _open[side]
		if String(prompt["grade"]) != "":
			continue
		prompt["waited"] += delta
		if not trainers.has(side) or sim.elapsed + float(prompt["waited"]) - float(prompt["moment"]) > float(prompt["good"]) + LATENCY + STEP:
			_close(sim, side, prompt)


# A blow that beats the creature it lit a card for must not count before a press in time could have arrived: a press at the
# moment would be worth less than an early one. So such a tick is taken back before anybody has seen it, and the field stands
# still, at most for as long as a press may take. Then the same tick runs for good, with the card that was played or, without
# one, exactly as it was. Neither clock advances meanwhile, as in an evolution (comeback.gd).
func at_stake(sim) -> bool:
	_fatal.clear()
	_stakes.clear()
	for side in _open:
		var prompt: Dictionary = _open[side]
		if _may_answer(sim, side) and sim.elapsed + sim.tick_delta - float(prompt["moment"]) >= -float(prompt["good"]):
			_stakes[side] = {"unit": String(prompt["unit_id"]), "hurt": int(prompt["taken"]) > 0}
	return not _stakes.is_empty()


func _may_answer(sim, side: String) -> bool:
	var prompt: Dictionary = _open.get(side, {})
	return not prompt.is_empty() and prompt["grade"] == "" and not prompt.get("held", false) and not prompt.get("passed", false) and trainers.has(side) \
		and can_answer(sim, side, String(prompt["kind"]))


# After that tick. before: the battle as it was ahead of it.
# A blow that has landed may leave so little that something else beats the creature before the press arrives: that counts too.
func hold(sim, before) -> void:
	var beaten: Array = _stakes.keys().filter(func(side): return not sim.units[_stakes[side]["unit"]].is_alive() and (_stakes[side]["hurt"] or _fatal.has(side)))
	if beaten.is_empty():
		return
	before.put_back()
	_standing = beaten
	for side in _standing:
		_open[side]["held"] = true
		sim.emit_event("timing_held", {"prompt": _open[side]["id"], "side": side, "unit_id": _open[side]["unit_id"]})


# True while the field stands still. The rings of the others stand still with it.
func standing(sim, delta: float) -> bool:
	if _standing.is_empty():
		return false
	for side in _standing:
		if _open.has(side):
			_open[side]["waited"] += delta
	_standing = _standing.filter(func(side): return _awaited(sim, side))
	if _standing.is_empty():
		return false
	for side in _open:
		var prompt: Dictionary = _open[side]
		var left: float = float(prompt["moment"]) - sim.elapsed
		if not side in _standing and prompt["grade"] == "" and left > float(prompt["good"]):
			sim.emit_event("timing_moved", {"prompt": prompt["id"], "side": side, "unit_id": prompt["unit_id"], "left": left})
	return true


func _awaited(sim, side: String) -> bool:
	var prompt: Dictionary = _open.get(side, {})
	return not prompt.is_empty() and prompt["grade"] == "" and not prompt.get("passed", false) and trainers.has(side) \
		and sim.elapsed + float(prompt["waited"]) - float(prompt["moment"]) <= float(prompt["good"]) + LATENCY + STEP


# Whether a card of this trainer asks to be pressed right now.
func lit(sim, side: String) -> bool:
	var prompt: Dictionary = _open.get(side, {})
	return not prompt.is_empty() and prompt["grade"] == "" and not prompt.get("passed", false) \
		and sim.elapsed + float(prompt["waited"]) <= float(prompt["moment"]) + float(prompt["good"])


func is_standing() -> bool:
	return not _standing.is_empty()


# A card meant for a prompt whose creature has been beaten: it is not for whoever came in.
func missed(side: String, claim: Variant) -> bool:
	return claim is Dictionary and _fallen.has(side) and (claim.get("prompt") is int or claim.get("prompt") is float) and float(claim["prompt"]) == float(_fallen[side])


# Whether the creature falls to the answered attack although the card was played in time.
func _doomed(sim, side: String, prompt: Dictionary, grade: String) -> bool:
	var unit := String(prompt["unit_id"])
	var before := BattleRewind.take(sim)
	_answer(sim, side, prompt, grade)
	while sim.units[unit].is_alive() and not sim.is_over and sim.elapsed <= float(prompt["moment"]) + GUARD_TIME:
		sim._step()
	var out: bool = not sim.units[unit].is_alive() and (prompt.get("free", false) or int(prompt["taken"]) > 0)
	before.put_back()
	return out


# The page of this trainer says that the time for a press is over and none was made: the field need not wait any longer.
# It speaks for its own prompt alone, and a press that comes afterwards is too late.
# The page counts in real time. While the server is held up the clock of the battle stands, and the word comes before the
# blow, which the trainer can still answer: such a word is not heard. An honest one is never more than STEP early by this
# clock: the page sends it after the window, and the last state it counts from is up to one referee step old.
func let_go(sim, side: String, id: int) -> void:
	var prompt: Dictionary = _open.get(side, {})
	if not prompt.is_empty() and int(prompt["id"]) == id and prompt["grade"] == "" \
			and sim.elapsed + float(prompt["waited"]) - float(prompt["moment"]) >= float(prompt["good"]) - STEP:
		prompt["passed"] = true


# The card did not keep the creature up, so it was free. given: what the good moment has paid already.
func _free(sim, side: String, card_kind: String, given := 0.0) -> void:
	sim.rules.add_pokeball_progress(sim, side, float(sim.config.card(card_kind).get("cost", 1)) - given, "timed_press")


func _close(sim, side: String, prompt: Dictionary) -> void:
	_open.erase(side)
	if not sim.units[String(prompt["unit_id"])].is_alive():
		_fallen[side] = prompt["id"]
	sim.emit_event("timing_closed", {"prompt": prompt["id"], "side": side, "unit_id": prompt["unit_id"]})


func _start(sim, side: String, mine, found: Dictionary) -> void:
	var trainer: Dictionary = trainers[side]
	var first := _is_new(side)
	var wide := WIDE if first or trainer["mode"] == "wide" else 1.0
	var prompt := {"id": _next, "unit_id": mine.id, "moment": sim.elapsed + float(found["left"]), "good": GOOD * wide,
		"perfect": PERFECT * wide, "waited": 0.0, "max_hp": mine.max_hp, "taken": 0, "spare": {}, "flying": false, "grade": "", "looked": sim.elapsed}
	prompt.merge(found)
	_next += 1
	_open[side] = prompt
	_last[side] = sim.elapsed
	if prompt["cast"]:
		_answered[side] = prompt["tele"]
	sim.emit_event("timing_open", {"prompt": prompt["id"], "side": side, "unit_id": mine.id, "kind": prompt["kind"],
		"card": CARDS[prompt["kind"]], "foe": prompt["foe"], "ultimate": prompt["cast"], "left": prompt["left"], "good": prompt["good"], "perfect": prompt["perfect"], "first": first})


func _is_new(side: String) -> bool:
	return not bool(trainers[side]["known"]) and not known.has(side)


# The attack about to hit this creature, or {}: the hardest one that leaves enough time.
func _incoming(sim, mine) -> Dictionary:
	var best := {}
	var most := float(mine.max_hp) * GUARD_SHARE
	var casts: Array = sim.telegraphs.filter(func(tele): return not tele.has("pattern"))
	casts.append_array(sim.ultimate_effects)
	for cast in casts:
		var id := String(cast.get("id", "")) if cast.has("time_left") and cast.has("windup") else String(cast.get("cast_id", ""))
		var foe = sim.units.get(String(cast.get("unit_id", cast.get("owner_id", ""))))
		if foe == null or id == "" or sim.same_team(mine.side, foe.side) or _answered.get(mine.side, "") == id:
			continue   # an ultimate that hits several times lights a card once
		var look: String = mine.side + " " + id
		if sim.elapsed - float(_looked.get(look, -INF)) < LOOK_AGAIN:
			continue
		_looked[look] = sim.elapsed
		var found := UltimateForecast.first_hit(sim, cast, mine)
		if found.is_empty() or float(found["left"]) < MIN_LEAD or float(found["left"]) > LEAD_ULTIMATE:
			continue
		var harm: float = sim.estimate_damage(foe, mine, String(cast["move_id"]), false) * float(found["scale"])
		if harm > most:
			most = harm
			best = {"kind": "dodge" if _wide(sim, cast, mine) and can_answer(sim, mine.side, "dodge") else "guard", "foe": foe.id, "move": String(cast["move_id"]), "left": float(found["left"]), "tele": id, "cast": true}
	for foe in sim.enemy_on_field_units(mine.side):
		var found := _attack(sim, foe, mine)
		if found.is_empty():
			continue
		var harm: float = sim.estimate_damage(foe, mine, foe.current_move_id, false)
		if harm > most:
			most = harm
			best = {"kind": "guard", "foe": foe.id, "move": foe.current_move_id, "left": found["left"], "tele": "", "cast": false}
	return best


# Nobody walks out of this one in time.
static func _wide(sim, cast: Dictionary, mine) -> bool:
	var foe = sim.units[String(cast.get("unit_id", cast.get("owner_id", "")))]
	var side: Vector2 = foe.position.direction_to(mine.position).orthogonal() * ASIDE
	var spot: Vector2 = mine.position
	var out := true
	for step in [side, -side]:
		mine.position = spot + step
		out = out and not UltimateForecast.first_hit(sim, cast, mine).is_empty()
	mine.position = spot
	return out


# {left}: seconds until the attack that `from` is winding up reaches `to`; {} when there is none or the time does not fit.
static func _attack(sim, from, to) -> Dictionary:
	if from.state != "attacking" or from.target_id != to.id or from.has_status("mirror_transform") or not to.is_targetable():
		return {}
	var move: Dictionary = sim.config.move(from.current_move_id)
	if float(move.get("power", 0.0)) <= 0.0 or from.action_time_left <= 0.0:
		return {}
	var left: float = from.action_time_left + _travel(sim, from, to, move)
	return {"left": left} if left >= MIN_LEAD and left <= LEAD else {}


# Time between the end of the windup and the hit.
static func _travel(sim, from, to, move: Dictionary) -> float:
	var profile: Dictionary = sim.config.attack_pattern(from.form_id, from.current_move_id)
	var gap: float = maxf(0.0, from.position.distance_to(to.position) - from.radius - to.radius)
	var time := float(profile.get("delay", 0.0))
	# A breath, a sweeping tail or a body that drops begins with the end of the windup and hurts one beat later.
	if String(profile.get("kind", "")) in UltimatePatterns.REGULAR_EFFECTS and profile["kind"] != "copy_echo":
		return time + float(profile["interval"])
	match String(move.get("kind", "melee")):
		"dash":
			time += gap / maxf(1.0, float(move.get("dash_speed", 400.0)))
		"projectile", "volley":
			var pattern := String(profile.get("kind", ""))
			if pattern == "" or pattern in AttackPatterns.SHOTS:
				time += float(profile.get("hold_seconds", 0.14 if pattern == "fox_fire" else 0.0)) \
					+ gap / maxf(1.0, float(profile.get("speed", move.get("projectile_speed", 300.0))))
	return time


# Watches the attack behind an open prompt: takes the prompt back without a word when there is nothing left to answer.
# Once a press would count the prompt stays, even if the attack ends early or misses: the hand is already on its way. The
# exceptions are the trainer's creature fainting or leaving the field, a battle that stands still for a story, and its end.
func _follow_up(sim, side: String, prompt: Dictionary, still: bool) -> void:
	var over: float = sim.elapsed - float(prompt["moment"])
	if prompt.get("pending", false):
		if not sim.units[String(prompt["unit_id"])].is_alive():
			if not prompt.get("free", false):
				_free(sim, side, CARDS[prompt["kind"]])
			_close(sim, side, prompt)
		elif over > GUARD_TIME:   # somebody else changed what was coming, and it still stands
			prompt["pending"] = false
			_praise(sim, side, prompt, prompt["grade"])
			_kept(sim, prompt, int(prompt.get("kept", 0)))
			_together(sim, side)
			_open.erase(side)
		return
	if String(prompt["grade"]) != "":
		if over > (COVER if prompt["kind"] == "dodge" else GUARD_TIME) or sim.is_over:
			_open.erase(side)
		return
	var gone: bool = still or not trainers.has(side) or String(sim.active.get(side, "")) != String(prompt["unit_id"]) \
		or over > float(prompt["good"]) + LATENCY + STEP
	if not gone and int(prompt["taken"]) == 0 and over < -float(prompt["good"]):
		gone = not _still_coming(sim, prompt)
	# The energy went into another card, or a friend's shield came first.
	if not gone and int(prompt["taken"]) == 0 and over < 0.0:
		gone = not can_answer(sim, side, String(prompt["kind"]), -over)
	if gone:
		# The creature walked out of an ultimate, but may walk into it again: that lights the card once more.
		if prompt["cast"] and int(prompt["taken"]) == 0 and over < -float(prompt["good"]) and not still and _again.get(side, "") != prompt["tele"]:
			_again[side] = prompt["tele"]
			_answered.erase(side)
		_close(sim, side, prompt)


func _still_coming(sim, prompt: Dictionary) -> bool:
	if prompt["cast"]:
		return _cast_coming(sim, prompt)
	var from = sim.units.get(String(prompt["foe"]))
	var to = sim.units.get(String(prompt["unit_id"]))
	if from == null or to == null or not to.is_targetable() or not from.is_alive():
		return false
	if from.state == "attacking" and from.current_move_id == String(prompt["move"]):
		return true
	for shot in sim.projectiles:
		if String(shot["owner_id"]) == from.id and String(shot["move_id"]) == String(prompt["move"]) and not shot["ended"]:
			if not prompt["flying"]:
				prompt["flying"] = true
				_correct(sim, prompt, shot, to)
			return true
	for tele in sim.telegraphs:
		if String(tele["unit_id"]) == from.id and String(tele["move_id"]) == String(prompt["move"]):
			return true
	for effect in sim.ultimate_effects:
		if String(effect.get("owner_id", "")) == from.id and String(effect.get("move_id", "")) == String(prompt["move"]):
			return true
	return false


# An ultimate: first its warning, then what it does to the field. Both creatures move, so the forecast is made again.
func _cast_coming(sim, prompt: Dictionary) -> bool:
	var cast := {}
	for tele in sim.telegraphs:
		if String(tele["id"]) == String(prompt["tele"]):
			cast = tele
	for effect in sim.ultimate_effects:
		if String(effect.get("cast_id", "")) == String(prompt["tele"]):
			cast = effect
	for shot in sim.projectiles:
		if String(shot.get("signature_cast_id", "")) == String(prompt["tele"]) and not shot["ended"]:
			return true
	if cast.is_empty():
		return false
	if sim.elapsed - float(prompt["looked"]) < LOOK_AGAIN:
		return true
	prompt["looked"] = sim.elapsed
	var found := UltimateForecast.first_hit(sim, cast, sim.units[String(prompt["unit_id"])])
	if found.is_empty():
		return false
	var left: float = found["left"]
	if absf(sim.elapsed + left - float(prompt["moment"])) >= 0.03 and left >= 0.2:
		prompt["moment"] = sim.elapsed + left
		sim.emit_event("timing_moved", {"prompt": prompt["id"], "side": side_of(sim, prompt), "unit_id": prompt["unit_id"], "left": left})
	return true


# The shot is in the air, so the time of the hit is known better than when the windup began.
func _correct(sim, prompt: Dictionary, shot: Dictionary, to) -> void:
	var speed: float = (shot["velocity"] as Vector2).length()
	if speed < 1.0:
		return
	var gap: float = maxf(0.0, (shot["position"] as Vector2).distance_to(to.position) - to.radius - float(shot["hit_radius"]))
	var left: float = gap / speed + maxf(0.0, float(shot.get("hold_seconds", 0.0)) - float(shot.get("age", 0.0)))
	var shift: float = sim.elapsed + left - float(prompt["moment"])
	if absf(shift) < 0.03 or left < 0.2:
		return
	prompt["moment"] = sim.elapsed + left
	sim.emit_event("timing_moved", {"prompt": prompt["id"], "side": side_of(sim, prompt), "unit_id": prompt["unit_id"], "left": left})


static func side_of(sim, prompt: Dictionary) -> String:
	return String(sim.units[String(prompt["unit_id"])].side)


# A card this trainer has just played, after the simulation took it. claim: {prompt, off} from the page, off in seconds
# from the moment as the trainer saw it, negative before it; without one the arrival counts.
# unit_id: the creature it was played for; with a switch the one that left.
# Returns the grade ("perfect", "good", "early", "late"), or "" when the card answered nothing.
func played(sim, side: String, card_kind: String, unit_id: String, claim: Variant = null) -> String:
	var prompt: Dictionary = _open.get(side, {})
	if sim.is_over or prompt.is_empty() or prompt["grade"] != "" or CARDS[prompt["kind"]] != card_kind or prompt["unit_id"] != unit_id:
		return ""
	var grade := _judge(sim, prompt, claim)
	if grade == "":
		return ""
	if CUT.has(grade) and _doomed(sim, side, prompt, grade):
		# Not even this keeps it up. The card works, but nobody is praised for a fall (see _follow_up).
		prompt["grade"] = grade
		prompt["pending"] = true
		_give_back(sim, prompt, grade)
		return ""
	return _answer(sim, side, prompt, grade)


# While a partner evolves cards wait, but not the one that answers the hit which brought the evolution on.
func answers(side: String, card_kind: String) -> bool:
	var prompt: Dictionary = _open.get(side, {})
	return (card_kind == "shield" or side in _standing) and not prompt.is_empty() and prompt["grade"] == "" and not prompt.get("passed", false) and CARDS[prompt["kind"]] == card_kind


# "" when the card names another prompt.
func _judge(sim, prompt: Dictionary, claim: Variant) -> String:
	var arrived: float = sim.elapsed + float(prompt["waited"]) - float(prompt["moment"])
	var at := arrived
	if claim is Dictionary:
		var id: Variant = claim.get("prompt")
		var off: Variant = claim.get("off")
		if not (id is int or id is float) or float(id) != float(prompt["id"]):
			return ""
		if (off is int or off is float) and is_finite(float(off)):
			at = clampf(float(off), arrived - LATENCY, arrived + STEP)
	if prompt.get("passed", false):
		return "late"
	if absf(at) <= float(prompt["perfect"]):
		return "perfect"
	if absf(at) <= float(prompt["good"]):
		return "good"
	return "early" if at < 0.0 else "late"


func _praise(sim, side: String, prompt: Dictionary, grade: String) -> void:
	var event := {"prompt": prompt["id"], "side": side, "unit_id": prompt["unit_id"], "kind": prompt["kind"], "card": CARDS[prompt["kind"]], "grade": grade,
		"reward": "", "amount": 0.0}
	if CUT.has(grade):
		known[side] = true
		_reward(sim, side, grade, event)
		prompt["given"] = event["amount"]
	sim.emit_event("timing_result", event)


func _answer(sim, side: String, prompt: Dictionary, grade: String) -> String:
	prompt["grade"] = grade
	_praise(sim, side, prompt, grade)
	if prompt["kind"] == "dodge" and CUT.has(grade):
		prompt["went"] = prompt["unit_id"]
		prompt["unit_id"] = String(sim.active.get(side, ""))
	if CUT.has(grade):
		_give_back(sim, prompt, grade)
		_together(sim, side)
	return grade


# The hit was a moment before the press: give back what this shield would have kept.
func _give_back(sim, prompt: Dictionary, grade: String) -> void:
	var mine = sim.units[String(prompt.get("went", prompt["unit_id"]))]
	if int(prompt["taken"]) > 0 and mine.is_alive():
		var before: int = mine.hp
		# A creature that has just evolved keeps its share of HP, and the hit was measured before.
		var spare := roundi(float(prompt["spare"][grade]) * mine.max_hp / float(prompt["max_hp"]))
		mine.hp = mini(mine.max_hp, mine.hp + spare)
		_kept(sim, prompt, mine.hp - before)


# Tells the picture what the shield and its good moment really kept off. The attack may also miss: then nothing is said.
# While the creature is about to fall all the same this waits, too (see _follow_up).
func _kept(sim, prompt: Dictionary, amount: int) -> void:
	if prompt.get("pending", false):
		prompt["kept"] = int(prompt.get("kept", 0)) + amount
	elif amount > 0:
		sim.emit_event("timing_guarded", {"prompt": prompt["id"], "side": side_of(sim, prompt), "unit_id": prompt["unit_id"], "amount": amount})


func _together(sim, side: String) -> void:
	for other in _hits:
		if other != side and trainers.has(other) and sim.same_team(side, String(other)) and sim.elapsed - float(_hits[other]) <= TOGETHER:
			_hits.erase(other)
			_hits.erase(side)
			sim.emit_event("timing_together", {"sides": [other, side]})
			return
	_hits[side] = sim.elapsed


func _reward(sim, side: String, grade: String, event: Dictionary) -> void:
	if int(sim.rules.sides[side]["pokeballs"]) >= int(sim.config.section("resources")["pokeballs"]["max"]):
		return   # nothing left to fill
	event["reward"] = "energy"
	event["amount"] = float(BACK[grade])
	sim.rules.add_pokeball_progress(sim, side, float(BACK[grade]), "timed_press")


# Called for every direct hit before it takes HP: the damage left after a guard.
func soften(sim, attacker, target, move_id: String, amount: int) -> int:
	if attacker == null or amount <= 0:
		return amount
	var prompt: Dictionary = _open.get(target.side, {})
	if prompt.is_empty() or prompt["unit_id"] != target.id or prompt["foe"] != attacker.id \
			or prompt["move"] != move_id:
		return amount
	if CUT.has(prompt["grade"]):
		var left := _softer(amount, prompt["grade"])
		if prompt["kind"] == "guard" and sim.hp_loss(target, left) >= target.hp and not prompt.get("free", false):
			prompt["free"] = true   # pressed before the blow, and it falls all the same
			_free(sim, target.side, "shield", float(prompt.get("given", 0.0)))
		var bare := roundi(amount / maxf(0.05, 1.0 - float(target.shield_reduction))) if target.has_shield() else amount
		_kept(sim, prompt, maxi(0, sim.hp_loss(target, bare) - sim.hp_loss(target, left)))
		return left
	if prompt["grade"] == "":
		if sim.hp_loss(target, amount) >= target.hp:
			_fatal[target.side] = true
		prompt["taken"] = int(prompt["taken"]) + mini(amount, target.hp)
		if prompt["kind"] == "dodge":   # whoever has left is not hit at all
			for grade in CUT:
				prompt["spare"][grade] = int(prompt["spare"].get(grade, 0)) + sim.hp_loss(target, amount)
			return amount
		for grade in CUT:
			prompt["spare"][grade] = int(prompt["spare"].get(grade, 0)) + _spared(sim, target, amount, grade, not target.has_shield())
	return amount


static func _softer(amount: int, grade: String) -> int:
	return maxi(1, roundi(amount * (1.0 - float(CUT[grade]))))


# HP a timed shield would have saved on this hit: what the hit takes without it, less what it takes with it, after every
# other limit (a story battle, the last HP). In a story battle that can be more or less than the share, or nothing.
# bare: the hit came before the shield, so the shield's own share counts as well.
static func _spared(sim, target, amount: int, grade: String, bare := false) -> int:
	var after := _softer(amount, grade)
	if bare:
		after = _softer(maxi(1, roundi(amount * (1.0 - float(sim.config.card("shield").get("damage_reduction", 0.0))))), grade)
	return maxi(0, sim.hp_loss(target, amount) - sim.hp_loss(target, after))
