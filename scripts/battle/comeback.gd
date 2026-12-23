extends RefCounted

# Evolution under pressure: a partner that is one battle away from evolving does so in the middle of the battle, the
# first time it is down to HP_SHARE. Only the adventure referee attaches it; elsewhere sim.comeback is null. The server
# decides before the battle who may evolve and into what (adventure/server/battle/comeback.py).
#
# The field stands still for TIME seconds: BattleSim.step runs nothing else, and sim.elapsed waits as well, so moves,
# projectiles, statuses and cooldowns go on exactly where they stopped and nobody can be hurt.
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const UnitRotation := preload("res://scripts/battle/unit_rotation.gd")

const HP_SHARE := 0.5   # at or below this HP ratio
const HEAL := 0.10      # added to the kept HP ratio
const TIME := 1.5       # length of the whole moment
const CHANGE := 0.8     # when the new form appears

var chances: Dictionary = {}       # unit id -> {family, stage}; removed once used
var absent: Dictionary = {}        # side -> true while an AI plays for its trainer: the moment waits for the person
var done: Array[String] = []       # units that evolved, in order
var unit_id := ""                  # the unit evolving right now
var _left := 0.0
var _changed := false


# Takes the chances of one side from its party: members with a "comeback" entry, in roster order.
func allow(side: String, party: Array) -> void:
	for slot in party.size():
		var into: Variant = party[slot].get("comeback")
		if into is Dictionary:
			chances["%s_%d" % [side, slot]] = into


func frozen() -> bool:
	return unit_id != ""


# Looks for a unit whose moment has come. Runs at the end of a normal step, so faints are already settled.
func watch(sim) -> void:
	if chances.is_empty() or sim.is_over:
		return
	for side in sim.sides:
		var uid := String(sim.active.get(side, ""))
		if not chances.has(uid) or absent.has(side):
			continue
		var u = sim.units[uid]
		if not u.is_alive() or u.hp_ratio() > HP_SHARE or u.state in ["entering", "channeling"] or sim.is_held_by_toss(uid):
			continue
		unit_id = uid
		_left = TIME
		_changed = false
		sim.emit_event("comeback_started", {"unit_id": uid, "side": side, "seconds": TIME, "change": CHANGE})
		return


func tick(sim, delta: float) -> void:
	_left -= delta
	if not _changed and _left <= TIME - CHANGE:
		_changed = true
		_evolve(sim, sim.units[unit_id])
	if _left <= 0.0:
		unit_id = ""
		# The other player's partner may have been waiting for its own moment.
		watch(sim)


func _evolve(sim, u) -> void:
	var into: Dictionary = chances[u.id]
	chances.erase(u.id)
	var share := minf(1.0, u.hp_ratio() + HEAL)
	UnitRotation.evolve_into(sim, u, String(into.family), int(into.stage), share)
	done.append(u.id)
