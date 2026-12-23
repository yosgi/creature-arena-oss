extends "res://tests/support/identity_suite.gd"

# Adds frozen duels to the identity base: fixed positions, a durable foe and training moves.

const FORM_KEYS := ["playstyle", "strength", "weakness", "counter", "ai_loop", "moves", "ultimate", "partner"]
const ROLE_DECISIONS := {
	"attacker": ["line_of_fire", "kite_step"],
	"speedster": ["wait_window", "flank_commit", "disengage"],
	"all_rounder": ["trade_commit", "tactical_retreat"],
	"defender": ["guard_intercept", "hold_line"],
	"supporter": ["support_assist", "self_sustain"],
}


func _cfg(mutate: Callable = Callable()):
	return super(func(d: Dictionary) -> void:
		d["moves"]["t_big"] = {"kind": "melee", "type": "normal", "power": 20, "range": 999, "windup": 0.6, "cooldown": 1.0}
		d["moves"]["t_weak"] = {"kind": "melee", "type": "normal", "power": 5, "range": 999, "windup": 0.3, "cooldown": 1.0}
		if mutate.is_valid():
			mutate.call(d))


# Scripted 1v1 with a frozen AI and fixed positions. A tank foe has enough HP to observe values.
func _duel(family: String, stage: int, foe: String, me_pos: Vector2, foe_pos: Vector2, foe_tank: bool = true):
	var sim = _sim(_cfg(), 11, _match([family], [foe], stage, 1))
	var me = sim.get_active_unit("player")
	var en = sim.get_active_unit("opponent")
	_freeze(sim)
	me.position = me_pos
	en.position = foe_pos
	me.facing = (foe_pos - me_pos).normalized()
	en.facing = (me_pos - foe_pos).normalized()
	me.target_id = en.id
	en.target_id = me.id
	if foe_tank:
		en.max_hp = 100000
		en.hp = 100000
	_mute(sim, me)
	sim.identity.reset_positions(sim)
	return sim


func _duo(a1: String, a1_stage: int, a2: String, b1: String, b2: String) -> Dictionary:
	return {"mode": "2v2", "seats": [
		{"side": "a1", "roster": [a1], "start_stage": a1_stage}, {"side": "a2", "roster": [a2]},
		{"side": "b1", "roster": [b1]}, {"side": "b2", "roster": [b2]}]}


# Silences every other unit's identity rules, whose content may change and would disturb the scene.
func _mute(sim, keep) -> void:
	for uid in sim.units:
		var u = sim.units[uid]
		if u != keep:
			u.identity_key = ""


# Pushes a unit by dist pixels at 12 per tick, below the distance that counts as a teleport.
# Returns the events seen on the way.
func _walk(sim, u, dir: Vector2, dist: float) -> Array:
	var evs: Array = []
	var moved := 0.0
	while moved < dist - 0.01:
		var s := minf(12.0, dist - moved)
		u.position += dir.normalized() * s
		moved += s
		sim.step()
		evs.append_array(sim.drain_events())
	return evs


func _sum_damage(evs: Array, filter: Dictionary) -> int:
	var n := 0
	for ev in _find(evs, "damage", filter):
		n += int(ev["amount"])
	return n


func _move(sim, u, base: String) -> String:
	for m in u.move_ids:
		if String(m) == base or sim.config.base_move_id(String(m)) == base:
			return String(m)
	return ""


# Resolves one move as if its windup had just ended.
func _resolve(sim, u, move_id: String, target) -> void:
	u.current_move_id = move_id
	u.target_id = target.id
	sim.set_unit_state(u, "attacking", target.id)
	sim.resolve_attack(u)
	u.current_move_id = ""
	sim.set_unit_state(u, "idle", target.id)


func _clear_icd(u) -> void:
	u.identity_state["icd"] = {}
