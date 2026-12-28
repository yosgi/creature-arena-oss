extends RefCounted

# The timed press: at moments that matter a ring closes on the trainer's own creature, and a press at the right time helps.
# GUARD: a clear attack is about to hit the creature. FOLLOW: its own strong move is about to land.
# Only the adventure referee attaches it; elsewhere sim.timed is null. Without presses the battle is exactly the same:
# nothing here draws random numbers or changes the simulation before a press counts.
#
# The referee decides everything. A press names its prompt and says how far from the moment it was made; the claim is
# only believed within the time a message may honestly take (LATENCY), so a forged one gains nothing worth having.
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")

const GOOD := 0.17             # seconds around the moment
const PERFECT := 0.07
const WIDE := 1.8              # factor of both windows with the "wider" setting, and for a trainer's first prompt
const LEAD := 0.9              # the ring is visible for at most this long before the moment
const MIN_LEAD := 0.6          # attacks that leave less time get no prompt
const FIRST_LEAD := 0.7       # the same for a trainer who has not managed one yet
const GAP := 5.0               # seconds between two prompts of one trainer
const FOLLOW_GAP := 7.5        # the same before a FOLLOW prompt, so that GUARD goes first
const OPENING := 3.0           # none before the battle has begun properly
const GUARD_SHARE := 0.05      # smaller hits (share of max HP) are not worth a prompt
const FOLLOW_POWER := 0.85     # share of the creature's strongest ordinary move
const CHARGE := {"good": 0.06, "perfect": 0.10}    # of the ultimate
const ENERGY := {"good": 0.12, "perfect": 0.20}    # of one energy ball, while there is no ultimate to charge
const CUT := {"good": 0.15, "perfect": 0.30}       # of the damage of the guarded attack
const GUARD_TIME := 0.5        # the guard also covers later hits of the same attack
const TOGETHER := 2.0          # two partners who both press in time within this get a small shared moment, worth nothing
const LATENCY := 0.3           # how late a press may arrive: a slow line between two homes
const STEP := 0.08             # presses made between two referee steps are a little ahead of the simulation

var trainers: Dictionary = {}  # side -> {mode: "on" | "wide" | "off", known: bool}; only seats played by a person
var known: Dictionary = {}     # side -> true once that trainer has pressed in time
var _open: Dictionary = {}     # side -> prompt
var _last: Dictionary = {}     # side -> time of the last prompt
var _hits: Dictionary = {}     # side -> time of its last press in time, until it was part of a shared moment
var _next := 1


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
		if evolving and not sim.is_over and prompt["grade"] == "" and trainers.has(side) and String(sim.active.get(side, "")) == String(prompt["unit_id"]) \
				and sim.elapsed - float(prompt["moment"]) >= -float(prompt["good"]):
			continue
		_follow_up(sim, side, prompt, still)
	if still or sim.elapsed < OPENING:
		return
	for side in trainers:
		if _open.has(side) or trainers[side]["mode"] == "off" or not sim.active.has(side):
			continue
		var since: float = sim.elapsed - float(_last.get(side, -INF))
		if since < GAP:
			continue
		var mine = sim.get_active_unit(side)
		if mine == null or not mine.is_targetable() or mine.state in ["entering", "channeling"]:
			continue
		var found := _incoming(sim, mine)
		if found.is_empty() and since >= FOLLOW_GAP:
			found = _outgoing(sim, mine)
		if not found.is_empty():
			_start(sim, side, mine, found)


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


func _close(sim, side: String, prompt: Dictionary) -> void:
	_open.erase(side)
	sim.emit_event("timing_closed", {"prompt": prompt["id"], "side": side, "unit_id": prompt["unit_id"]})


func _start(sim, side: String, mine, found: Dictionary) -> void:
	var trainer: Dictionary = trainers[side]
	var first := _is_new(side)
	var wide := WIDE if first or trainer["mode"] == "wide" else 1.0
	var prompt := {"id": _next, "unit_id": mine.id, "moment": sim.elapsed + float(found["left"]), "good": GOOD * wide,
		"perfect": PERFECT * wide, "waited": 0.0, "max_hp": mine.max_hp, "taken": 0, "spare": {}, "flying": false, "grade": ""}
	prompt.merge(found)
	_next += 1
	_open[side] = prompt
	_last[side] = sim.elapsed
	sim.emit_event("timing_open", {"prompt": prompt["id"], "side": side, "unit_id": mine.id, "kind": prompt["kind"],
		"left": prompt["left"], "good": prompt["good"], "perfect": prompt["perfect"], "first": first})


func _is_new(side: String) -> bool:
	return not bool(trainers[side]["known"]) and not known.has(side)


func _least(side: String) -> float:
	return FIRST_LEAD if _is_new(side) else MIN_LEAD


# The attack about to hit this creature, or {}: the hardest one that leaves enough time.
func _incoming(sim, mine) -> Dictionary:
	var best := {}
	var least := _least(mine.side)
	var most := float(mine.max_hp) * GUARD_SHARE
	for tele in sim.telegraphs:
		if tele.has("pattern") or sim.same_team(mine.side, String(tele["side"])):
			continue
		var left := float(tele["time_left"])
		var foe = sim.units.get(String(tele["unit_id"]))
		if foe == null or left < least or left > LEAD or sim.telegraph_depth(tele, mine.position, mine.radius) <= 0.0:
			continue
		var harm: float = sim.estimate_damage(foe, mine, String(tele["move_id"]), false)
		if harm > most:
			most = harm
			best = {"kind": "guard", "foe": foe.id, "move": String(tele["move_id"]), "left": left, "tele": String(tele["id"])}
	for foe in sim.enemy_on_field_units(mine.side):
		var found := _attack(sim, foe, mine, least)
		if found.is_empty():
			continue
		var harm: float = sim.estimate_damage(foe, mine, foe.current_move_id, false)
		if harm > most:
			most = harm
			best = {"kind": "guard", "foe": foe.id, "move": foe.current_move_id, "left": found["left"], "tele": ""}
	return best


func _outgoing(sim, mine) -> Dictionary:
	for tele in sim.telegraphs:
		if not tele.has("pattern"):
			return {}   # an ultimate has the stage
	var foe = sim.units.get(mine.target_id)
	if foe == null:
		return {}
	var found := _attack(sim, mine, foe, _least(mine.side))
	if found.is_empty():
		return {}
	var strongest := 0.0
	for mid in mine.move_ids:
		strongest = maxf(strongest, float(sim.config.move(mid).get("power", 0.0)))
	if float(sim.config.move(mine.current_move_id).get("power", 0.0)) < strongest * FOLLOW_POWER:
		return {}
	return {"kind": "follow", "foe": foe.id, "move": mine.current_move_id, "left": found["left"], "tele": ""}


# {left}: seconds until the attack that `from` is winding up reaches `to`; {} when there is none or the time does not fit.
static func _attack(sim, from, to, least := MIN_LEAD) -> Dictionary:
	if from.state != "attacking" or from.target_id != to.id or from.has_status("mirror_transform") or not to.is_targetable():
		return {}
	var move: Dictionary = sim.config.move(from.current_move_id)
	if float(move.get("power", 0.0)) <= 0.0 or from.action_time_left <= 0.0:
		return {}
	var left: float = from.action_time_left + _travel(sim, from, to, move)
	return {"left": left} if left >= least and left <= LEAD else {}


# Time between the end of the windup and the hit.
static func _travel(sim, from, to, move: Dictionary) -> float:
	var profile: Dictionary = sim.config.attack_pattern(from.form_id, from.current_move_id)
	var gap: float = maxf(0.0, from.position.distance_to(to.position) - from.radius - to.radius)
	var time := float(profile.get("delay", 0.0))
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
	if String(prompt["grade"]) != "":
		if over > GUARD_TIME or sim.is_over:
			_open.erase(side)
		return
	var gone: bool = still or not trainers.has(side) or String(sim.active.get(side, "")) != String(prompt["unit_id"]) \
		or over > float(prompt["good"]) + LATENCY + STEP
	if not gone and int(prompt["taken"]) == 0 and over < -float(prompt["good"]):
		gone = not _still_coming(sim, prompt)
	if gone:
		_close(sim, side, prompt)


func _still_coming(sim, prompt: Dictionary) -> bool:
	if String(prompt["tele"]) != "":
		for tele in sim.telegraphs:
			if String(tele["id"]) == String(prompt["tele"]):
				return true
		return false
	var from = sim.units.get(String(prompt["foe"]) if prompt["kind"] == "guard" else String(prompt["unit_id"]))
	var to = sim.units.get(String(prompt["unit_id"]) if prompt["kind"] == "guard" else String(prompt["foe"]))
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
	return false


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


# A press of one trainer. off: seconds from the moment as the trainer saw it, negative before it.
# Returns the grade ("perfect", "good", "early", "late"), or "" when there is nothing to press.
func press(sim, side: String, id: Variant, off: Variant) -> String:
	var prompt: Dictionary = _open.get(side, {})
	if sim.is_over or prompt.is_empty() or not (id is int or id is float) or float(id) != float(prompt["id"]) or prompt["grade"] != "":
		return ""
	var arrived: float = sim.elapsed + float(prompt["waited"]) - float(prompt["moment"])
	var at := arrived
	if (off is int or off is float) and is_finite(float(off)):
		at = clampf(float(off), arrived - LATENCY, arrived + STEP)
	var grade := "early" if at < 0.0 else "late"
	if absf(at) <= float(prompt["perfect"]):
		grade = "perfect"
	elif absf(at) <= float(prompt["good"]):
		grade = "good"
	prompt["grade"] = grade
	var event := {"prompt": prompt["id"], "side": side, "unit_id": prompt["unit_id"], "kind": prompt["kind"], "grade": grade,
		"reward": "", "amount": 0.0}
	if CHARGE.has(grade):
		known[side] = true
		_reward(sim, side, sim.units[String(prompt["unit_id"])], grade, event)
	sim.emit_event("timing_result", event)
	if CHARGE.has(grade):
		if prompt["kind"] == "guard" and int(prompt["taken"]) > 0:
			# The hit was a moment before the press: give back what the guard would have kept.
			var mine = sim.units[String(prompt["unit_id"])]
			if mine.is_alive():
				var before: int = mine.hp
				# A creature that has just evolved keeps its share of HP, and the hit was measured before.
				var spare := roundi(float(prompt["spare"][grade]) * mine.max_hp / float(prompt["max_hp"]))
				mine.hp = mini(mine.max_hp, mine.hp + spare)
				_kept(sim, prompt, mine.hp - before)
		_together(sim, side)
	return grade


# Tells the picture that the guard really kept some damage off. A guarded attack may also miss: then nothing is said.
func _kept(sim, prompt: Dictionary, amount: int) -> void:
	if amount > 0:
		sim.emit_event("timing_guarded", {"prompt": prompt["id"], "side": side_of(sim, prompt), "unit_id": prompt["unit_id"], "amount": amount})


func _together(sim, side: String) -> void:
	for other in _hits:
		if other != side and trainers.has(other) and sim.same_team(side, String(other)) and sim.elapsed - float(_hits[other]) <= TOGETHER:
			_hits.erase(other)
			_hits.erase(side)
			sim.emit_event("timing_together", {"sides": [other, side]})
			return
	_hits[side] = sim.elapsed


func _reward(sim, side: String, mine, grade: String, event: Dictionary) -> void:
	if mine.is_final_stage() and mine.signature_charge < 1.0:
		event["reward"] = "ultimate"
		event["amount"] = minf(float(CHARGE[grade]), 1.0 - mine.signature_charge)
		mine.signature_charge = minf(1.0, mine.signature_charge + float(CHARGE[grade]))
		sim.rules._check_signature_ready(sim, mine)
		return
	if int(sim.rules.sides[side]["pokeballs"]) >= int(sim.config.section("resources")["pokeballs"]["max"]):
		return   # nothing left to fill
	event["reward"] = "energy"
	event["amount"] = float(ENERGY[grade])
	sim.rules.add_pokeball_progress(sim, side, float(ENERGY[grade]), "timed_press")


# Called for every direct hit before it takes HP: the damage left after a guard.
func soften(sim, attacker, target, move_id: String, amount: int) -> int:
	if attacker == null or amount <= 0:
		return amount
	var prompt: Dictionary = _open.get(target.side, {})
	if prompt.is_empty() or prompt["kind"] != "guard" or prompt["unit_id"] != target.id or prompt["foe"] != attacker.id \
			or prompt["move"] != move_id:
		return amount
	if CUT.has(prompt["grade"]):
		_kept(sim, prompt, _spared(sim, target, amount, prompt["grade"]))
		return _softer(amount, prompt["grade"])
	if prompt["grade"] == "":
		prompt["taken"] = int(prompt["taken"]) + mini(amount, target.hp)
		for grade in CUT:
			prompt["spare"][grade] = int(prompt["spare"].get(grade, 0)) + _spared(sim, target, amount, grade)
	return amount


static func _softer(amount: int, grade: String) -> int:
	return maxi(1, roundi(amount * (1.0 - float(CUT[grade]))))


# HP a guard really saves on this hit: what the hit would take without it, less what it takes with it, after every other limit
# (a story battle, the last HP). In a story battle that can be more or less than the share, or nothing.
static func _spared(sim, target, amount: int, grade: String) -> int:
	return maxi(0, sim.hp_loss(target, amount) - sim.hp_loss(target, _softer(amount, grade)))
