extends RefCounted

# Story battle "hold on until help arrives": the foe cannot be beaten, the party struggles more and more, and a helper joins
# to drive it off. Only the adventure referee attaches it, when spec.stand is set; elsewhere sim.story is null and every
# hook checks for that first. Time comes only from sim.elapsed, never from the system clock.
# Phases:
# hold   - The foe's wounds close again (mend). The party's HP follows a falling line: weak parties lose a little less,
# strong or shielding ones a little more, so nobody is knocked out at once or stays at full HP.
# call   - One side is down to its last unit at low HP (or CALL_AT has passed): a short pause and a line of text.
# helper - The helper joins as a guest partner. The foe no longer heals and its HP finally drops.
# leave  - The foe stops, the field freezes and it backs away into the rain; the battle ends after that.
# It always ends with _end("A", "driven_off"): not a defeat of the foe, and never a loss.
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

const REASON := "driven_off"
const HOLD_FROM := 2.0  # the falling line starts here
const CALL_MIN := 26.0  # even a weak party holds at least this long
const CALL_AT := 44.0  # help arrives by now even for a strong party
const CALL_HP := 0.36  # the last unit is in trouble below this HP ratio
const LAST_HP := 0.28  # end of the falling line: HP ratio left on the last unit
const FLOOR := 0.10  # floor for each side's last unit (for every fielded unit once the helper is in)
const CALL_TIME := 1.8
const HELP_MIN := 11.0
const HELP_MAX := 17.0
const FOE_FLOOR := 0.22  # the foe's HP never drops below this after help arrives
const LEAVE_TIME := 4.2
const MEND_EVERY := 13.0  # a wound closes visibly at least this often, even if the foe takes little damage
const MEND_GAP := 5.5  # minimum seconds between two mends
const MEND_HP := 0.58
const LINE_TIME := 3.6

var phase := "hold"
var since := 0.0  # `elapsed` at the start of the phase
var mends := 0
var line := ""  # text key of the line shown above the field (battle.story.*)
var line_until := 0.0
var host := ""
var foe_side := ""
var helper_spec: Dictionary = {}
var helper_id := ""
var _mended_at := 0.0
var _casts := 0
var _line_no := 0


func _init(p_host: String, p_foe: String, p_helper: Dictionary) -> void:
	host = p_host
	foe_side = p_foe
	helper_spec = p_helper


func view(sim) -> Dictionary:
	return {"phase": phase, "t": sim.elapsed - since, "foe": String(sim.active.get(foe_side, "")), "helper": helper_id,
		"line": line if sim.elapsed < line_until else "", "n": _line_no}


# ---------------------------------------------------------------- HP

func _side_share(sim, side: String) -> float:
	var ids: Array = sim.teams.get(side, [])
	var total := 0.0
	for uid in ids:
		total += sim.units[uid].hp_ratio()
	return total / maxf(1.0, float(ids.size()))


# HP share this side should have now (roster average), falling evenly from full to one last unit at LAST_HP.
func party_line(at: float, size: int) -> float:
	var end := LAST_HP / maxf(1.0, float(size))
	return lerpf(1.0, end, clampf((at - HOLD_FROM) / (CALL_AT - 4.0 - HOLD_FROM), 0.0, 1.0))


func _last_one(sim, u) -> bool:
	for uid in sim.teams.get(u.side, []):
		if uid != u.id and sim.units[uid].is_alive():
			return false
	return true


# The only hook of take_damage_hp: returns how much this hit may actually remove.
func limit(sim, u, amount: int) -> int:
	if amount <= 0:
		return amount
	if phase == "leave":
		return 0
	if u.side == foe_side:
		return _limit_foe(sim, u, amount)
	if u.id == helper_id:
		return mini(maxi(1, roundi(float(amount) * 0.4)), maxi(0, u.hp - ceili(float(u.max_hp) * 0.35)))
	var size := maxi(1, sim.teams.get(u.side, []).size())
	var floor_hp := ceili(float(u.max_hp) * FLOOR) if phase != "hold" or _last_one(sim, u) else 0
	var room := maxi(0, u.hp - floor_hp)
	if phase != "hold":
		# With the helper in, the party hardly loses any more.
		return mini(room, maxi(1, roundi(float(amount) * 0.3)))
	var share := _side_share(sim, u.side)
	var target := party_line(sim.elapsed, size)
	var cut := roundi(float(amount) * clampf(1.0 + (share - target) * 7.0, 0.2, 4.0))
	# One hit may take the roster share at most 0.12 below the line, so weak parties also see their HP fall gradually.
	var allowed := roundi((share - (target - 0.12)) * float(size) * float(u.max_hp))
	return mini(room, maxi(1, mini(cut, allowed)))


func _limit_foe(sim, u, amount: int) -> int:
	var ratio: float = u.hp_ratio()
	var line_at := 1.0
	var bottom := 0.4
	var scale := 1.0
	var least := 1
	if phase == "helper":
		line_at = lerpf(1.0, FOE_FLOOR, clampf((sim.elapsed - since) / (HELP_MIN + 1.0), 0.0, 1.0))
		bottom = FOE_FLOOR
		scale = clampf(1.0 + (ratio - line_at) * 8.0, 0.5, 6.0)
		# Even a weak party should see the bar move together with the helper: each hit catches up part of the lag.
		least = maxi(1, roundi((ratio - line_at) * 0.5 * float(u.max_hp)))
	else:
		line_at = 1.0 - (1.0 - MEND_HP) * clampf((sim.elapsed - _mended_at) / MEND_GAP, 0.0, 1.0)
	var allowed := roundi((ratio - (line_at - 0.1)) * float(u.max_hp))
	return clampi(mini(maxi(least, roundi(float(amount) * scale)), allowed), 1, maxi(1, u.hp - ceili(float(u.max_hp) * bottom)))


# ---------------------------------------------------------------- phases

func say(sim, key: String, seconds: float = LINE_TIME) -> void:
	line = key
	line_until = sim.elapsed + seconds
	_line_no += 1


func _enter(sim, next: String) -> void:
	phase = next
	since = sim.elapsed
	sim.emit_event("story_beat", {"phase": next, "unit_id": helper_id if next == "helper" else String(sim.active.get(foe_side, ""))})


func frozen() -> bool:
	return phase == "leave"


func tick(sim) -> void:
	var foe = sim.get_active_unit(foe_side)
	if foe == null:
		return
	var t: float = sim.elapsed - since
	match phase:
		"hold":
			_tick_mend(sim, foe)
			if sim.elapsed >= CALL_AT or (sim.elapsed >= CALL_MIN and _spent(sim)):
				say(sim, "battle.story.stand.spent", CALL_TIME)
				_enter(sim, "call")
		"call":
			if t >= CALL_TIME:
				_bring_helper(sim, foe)
		"helper":
			_tick_helper(sim, foe, t)
			if t >= HELP_MAX or (t >= HELP_MIN and foe.hp_ratio() <= FOE_FLOOR + 0.06):
				_start_leaving(sim, foe)
		"leave":
			# Back away towards the far end while facing the party.
			var back := Vector2.UP if sim.team_of(foe_side) == "B" else Vector2.DOWN
			foe.position = sim.arena.clamp_unit(foe.position + back * 26.0 * sim.tick_delta, foe.radius)
			if t >= LEAVE_TIME * 0.5 and line == "battle.story.stand.leave":
				say(sim, "battle.story.stand.gone", LEAVE_TIME)
			if t >= LEAVE_TIME:
				sim._end("A", REASON)


func _spent(sim) -> bool:
	for side in sim.team_sides("A"):
		var standing: Array = sim.teams.get(side, []).filter(func(uid): return sim.units[uid].is_alive())
		if standing.size() <= 1 and (standing.is_empty() or sim.units[standing[0]].hp_ratio() <= CALL_HP):
			return true
	return false


func _tick_mend(sim, foe) -> void:
	var waited: float = sim.elapsed - _mended_at
	var ratio: float = foe.hp_ratio()
	if waited < MEND_GAP or not (ratio <= MEND_HP + 0.06 or waited >= MEND_EVERY and ratio < 0.94):
		return
	_mended_at = sim.elapsed
	mends += 1
	var amount: int = foe.max_hp - foe.hp
	foe.hp = foe.max_hp
	sim.emit_event("heal", {"unit_id": foe.id, "amount": amount, "hp": foe.hp, "max_hp": foe.max_hp, "source_id": foe.id, "move_id": "", "story": true})
	sim.emit_event("story_beat", {"phase": "mend", "unit_id": foe.id, "n": mends})
	sim.set_terrain("water", foe_side, foe.id)
	say(sim, "battle.story.stand.mend%d" % mini(mends, 3))


func _bring_helper(sim, foe) -> void:
	# One partner per team: send the party's own partner back first.
	for side in sim.team_sides("A"):
		if String(sim.partner.get(side, "")) != "":
			sim.return_partner(side, "timeout")
	var family := String(helper_spec.get("family", "mareep"))
	var u = BattleUnit.new()
	u.setup(host + "_story", host, 100, family, sim.config.creature(family), sim._scale_defaults())
	var boost := float(helper_spec.get("mult", 1.0))
	sim._apply_seat_bonus(u, sim.config.creature(family), {"start_stage": int(helper_spec.get("stage", 1)),
		"stat_mult": {"hp": boost, "attack": boost, "defense": boost}})
	u.team = sim.team_of(host)
	helper_id = u.id
	var report: Dictionary = sim.battle_report.snapshot()
	sim.units[u.id] = u
	sim._prev_positions[u.id] = u.position
	var ids: Array[String] = [u.id]
	sim.guests[host] = ids
	sim.battle_report.restore(report, sim.units, sim.sides)
	_enter(sim, "helper")
	# The guest partner is not on the roster, so it cannot be swapped in or recalled. The long duration leaves its end to the
	# story.
	sim.summon_partner(host, u.id, 999.0)
	sim.set_terrain("electric", host, u.id)
	sim.apply_status(foe, "paralysis", 1.2, u.id)
	for side in sim.team_sides("A"):
		var ally = sim.get_active_unit(side)
		if ally != null and ally.is_alive():
			sim.apply_shield(ally, 3.0, 0.4)
	say(sim, "battle.story.stand.helper", 4.2)


# The helper uses its signature twice after entering, aimed and resolved by the normal rules.
func _tick_helper(sim, foe, t: float) -> void:
	var u = sim.units.get(helper_id)
	if u == null:
		return
	if line != "battle.story.stand.push" and t >= 6.0 and sim.elapsed >= line_until:
		say(sim, "battle.story.stand.push")
	var due := [2.2, 9.0]
	if _casts >= due.size() or t < float(due[_casts]):
		return
	if u.state in ["entering", "channeling"] or sim.is_incapacitated(u) or not foe.is_targetable() or u.signature_move_id == "":
		return
	_casts += 1
	var aim: Dictionary = sim.best_signature_aim(u, u.signature_move_id)
	sim.start_signature(u, u.signature_move_id, aim.get("point", foe.position))


func _start_leaving(sim, foe) -> void:
	for p in sim.projectiles:
		sim._end_projectile(p, p["position"], "range", "")
	sim._prune_projectiles()
	sim.bubble_bursts.clear()
	sim.battle_clashes.clear()
	sim.telegraphs = []
	sim.ultimate_effects = []
	for u in sim.all_on_field_units():
		if not u.is_alive():
			continue
		sim.clear_statuses(u, "story")
		u.current_move_id = ""
		u.action_time_left = 0.0
		u.velocity = Vector2.ZERO
		sim.set_unit_state(u, "idle", "")
	foe.facing = Vector2.DOWN if sim.team_of(foe_side) == "B" else Vector2.UP
	say(sim, "battle.story.stand.leave", LEAVE_TIME)
	_enter(sim, "leave")
