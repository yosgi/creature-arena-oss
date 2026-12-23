extends RefCounted

# AI tactics per role, on top of unit_ai's shared layer. unit_ai calls it before attacking and moving, after dodging,
# escaping signatures and utility moves have been handled.
# think() returns an intent: {} = shared behaviour, otherwise {mode, goal?: Vector2 (this tick's goal), hold_fire?: bool,
# no_retreat?: bool (ignore retreat_when_closer_than)}. Entering a mode emits one ai_decision
# {unit_id, side, decision, target_id}.
# Parameters are config.identity.role_profiles[u.role] merged with u.ai_profile (the form wins). Without an identity
# section nothing here applies. sim.rng is used only when switching modes or reading a window (reaction delay, misread).
# Modes:
# attacker    line_of_fire (reposition when out of range or blocked by another enemy's body), kite_step (limited steps
# back when crowded: cooldown and a budget per time window)
# speedster   wait_window (circle at the edge of the threat range) -> flank_commit (go in when a key enemy move is in
# windup or on cooldown) -> disengage
# all_rounder trade_commit (keep trading) / tactical_retreat (when HP and cooldowns are unfavourable)
# defender    guard_intercept (stand between the threat and an ally) / hold_line (alone: advance and never retreat)
# supporter   support_assist (stay behind an ally; heals and buffs come from the shared layer) / self_sustain (alone:
# keep distance, attack and heal itself)
const IdentityRules := preload("res://scripts/battle/identity_rules.gd")

const TIME_EPSILON := 0.000001
const DECISIONS := {
	"attacker": ["line_of_fire", "kite_step"],
	"speedster": ["wait_window", "flank_commit", "disengage"],
	"all_rounder": ["trade_commit", "tactical_retreat"],
	"defender": ["guard_intercept", "hold_line"],
	"supporter": ["support_assist", "self_sustain"],
}
# Used for keys missing from the profile.
const DEFAULTS := {
	"aggression": 0.5, "flank_bias": 0.0, "strafe_bias": 0.3, "retreat_hp_ratio": 0.3, "chase_seconds": 1.5, "guard_bias": 0.0,
	"kite_bias": 0.3, "commit_seconds": 2.0, "react_min": 0.2, "react_max": 0.5, "misread_chance": 0.15,
	"kite_step_px": 80.0, "kite_cooldown": 3.5, "kite_budget": 3, "kite_window": 12.0,
	"wait_patience": 3.5, "disengage_seconds": 1.4, "threat_margin": 70.0,
	"retreat_seconds": 2.0, "trade_margin": 0.12, "intercept_radius": 220.0, "escort_px": 70.0,
}
# speedster: a key enemy move with at least this much cooldown left is a window.
const WINDOW_CD_SECONDS := 0.8
# all_rounder: minimum seconds between two tactical retreats.
const RETREAT_GAP := 4.0
# Seconds allowed for closing in, separate from the attack window so that the chase does not use it up.
const COMMIT_APPROACH_MAX := 8.0
const COMMIT_ATTACK_MARGIN := 0.35
# attacker: range ratios for entering and leaving line_of_fire; the gap prevents flickering at the border.
const LOF_ENTER := 1.0
const LOF_EXIT := 0.85

var _mem: Dictionary = {}  # unit_id -> memory


func forget(unit_id: String) -> void:
	_mem.erase(unit_id)


func _m(u) -> Dictionary:
	if not _mem.has(u.id):
		_mem[u.id] = {"mode": "", "until": -1, "kites": [], "kite_cd": -1, "window": {}, "wait_since": -1, "commit_until": -1,
			"disengage_until": -1, "retreat_until": -1, "last_retreat": -100000, "sign": 1.0 if u.team == "A" else -1.0, "goal": Vector2.ZERO,
			"guard": {}, "commit_target": "", "commit_attacked": false, "approach_until": -1}
	return _mem[u.id]


# Merged parameters, or {} without an identity section.
static func profile(sim, u) -> Dictionary:
	var sec: Dictionary = sim.config.identity_section()
	if sec.is_empty():
		return {}
	var rp: Dictionary = sec.get("role_profiles", {}) if sec.get("role_profiles", {}) is Dictionary else {}
	var out: Dictionary = DEFAULTS.duplicate()
	if rp.get(u.role) is Dictionary:
		out.merge(rp[u.role], true)
	out.merge(u.ai_profile, true)
	return out


func think(sim, u, ai, t: Dictionary, dt: float) -> Dictionary:
	var prof := profile(sim, u)
	if prof.is_empty() or not DECISIONS.has(u.role):
		return {}
	var e = t.get("unit")
	if e == null or not bool(t.get("attackable", false)):
		_set_mode(sim, u, "", "")
		return {}
	match u.role:
		"attacker":
			return _attacker(sim, u, ai, e, prof)
		"speedster":
			return _speedster(sim, u, ai, e, prof)
		"all_rounder":
			return _all_rounder(sim, u, ai, e, prof)
		"defender":
			return _defender(sim, u, ai, e, prof)
		"supporter":
			return _supporter(sim, u, ai, e, prof)
	return {}


func _set_mode(sim, u, mode: String, target_id: String) -> void:
	var m := _m(u)
	if String(m["mode"]) == mode:
		return
	m["mode"] = mode
	if mode != "":
		sim.emit_event("ai_decision", {"unit_id": u.id, "side": u.side, "decision": mode, "target_id": target_id, "role": u.role})


func mode_of(u) -> String:
	return String(_m(u)["mode"]) if _mem.has(u.id) else ""


func _ticks(sim, secs: float) -> int:
	return maxi(1, int(round(secs * float(sim.tick_rate))))


func _react_ticks(sim, prof: Dictionary) -> int:
	var lo := maxf(0.0, float(prof["react_min"]))
	var hi := maxf(lo, float(prof["react_max"]))
	return int(round(sim.rng.randf_range(lo, hi) * float(sim.tick_rate)))


func _edge(u, e) -> float:
	return u.position.distance_to(e.position) - u.radius - e.radius


# Longest range of a damaging projectile or volley, or 0.
func _shot_range(sim, u) -> float:
	var best := 0.0
	for mid in u.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		if String(mv.get("kind", "")) in ["projectile", "volley"] and float(mv.get("power", 0.0)) > 0.0:
			best = maxf(best, float(mv.get("range", 0.0)))
	return best


# Point at `dist` from center along dir, clamped to the border. If it is warned or clamped too much, tries +-35 and
# +-70 degrees.
func _pick_point(sim, u, ai, center: Vector2, dir: Vector2, dist: float) -> Vector2:
	var best: Vector2 = center + dir * dist
	var best_cost := INF
	for deg in [0.0, 35.0, -35.0, 70.0, -70.0]:
		var p: Vector2 = center + dir.rotated(deg_to_rad(deg)) * dist
		var c: Vector2 = sim.arena.clamp_unit(p, u.radius, ai.WALL_MARGIN)
		var cost: float = c.distance_to(p) + absf(deg) * 0.1
		if ai._goal_in_telegraph(sim, u, c):
			cost += 1000.0
		if cost < best_cost:
			best_cost = cost
			best = c
	return best


# ---------------------------------------------------------------- Attacker

func _attacker(sim, u, ai, e, prof: Dictionary) -> Dictionary:
	var m := _m(u)
	var tick: int = sim.tick
	var away: Vector2 = u.position - e.position
	away = away.normalized() if away.length_squared() > 0.0001 else Vector2.DOWN if u.team == "A" else Vector2.UP
	# Units with only melee moves never step back: they hold fire while doing so and would retreat forever.
	var reach := _shot_range(sim, u)
	if reach <= 0.0:
		_set_mode(sim, u, "", "")
		return {}
	# Stepping back.
	if String(m["mode"]) == "kite_step" and tick < int(m["until"]):
		return {"mode": "kite_step", "goal": Vector2(m["goal"]), "hold_fire": true}
	var edge := _edge(u, e)
	var kite_edge: float = u.preferred_range * (0.2 + 0.35 * clampf(float(prof["kite_bias"]), 0.0, 1.0))
	if edge < kite_edge and tick >= int(m["kite_cd"]):
		var kites: Array = m["kites"]
		var window := _ticks(sim, float(prof["kite_window"]))
		while not kites.is_empty() and int(kites[0]) < tick - window:
			kites.pop_front()
		if kites.size() < int(prof["kite_budget"]):
			var step := maxf(20.0, float(prof["kite_step_px"]))
			var goal := _pick_point(sim, u, ai, u.position, away, step)
			kites.append(tick)
			m["kite_cd"] = tick + _ticks(sim, float(prof["kite_cooldown"]))
			m["until"] = tick + _ticks(sim, step / maxf(20.0, sim.effective_speed(u)) + 0.1)
			m["goal"] = goal
			_set_mode(sim, u, "kite_step", e.id)
			return {"mode": "kite_step", "goal": goal, "hold_fire": true}
	# Line of fire and range.
	var dist: float = u.position.distance_to(e.position)
	var blocked: bool = IdentityRules.line_blocked(sim, u, u.position, e)
	var in_lof := String(m["mode"]) == "line_of_fire"
	var out_of_range: bool = dist > reach * (LOF_EXIT if in_lof else LOF_ENTER)
	if blocked or out_of_range:
		var want: float = minf(u.preferred_range + u.radius + e.radius, reach * 0.85)
		var center: Vector2 = ai._pursuit_point(sim, u, e)
		var goal2 := _pick_point(sim, u, ai, center, away, want)
		if blocked:
			# Go around the blocker, on the side fixed by `sign` when the mode was entered.
			var perp := Vector2(-away.y, away.x) * float(m["sign"])
			goal2 = _pick_point(sim, u, ai, center, (away + perp * 0.9).normalized(), want)
		_set_mode(sim, u, "line_of_fire", e.id)
		return {"mode": "line_of_fire", "goal": goal2}
	_set_mode(sim, u, "", "")
	return {}


# ---------------------------------------------------------------- Speedster

# Whether the enemy's key move (highest power among its regular moves) leaves an opening: it is in a windup or channelling
# a signature, or the key move has at least WINDOW_CD_SECONDS left.
func _window_open(sim, e) -> bool:
	if e.state == "channeling":
		return true
	var key := ""
	var kp := -1.0
	for mid in e.move_ids:
		var p := float(sim.config.move(mid).get("power", 0.0))
		if p > kp:
			kp = p
			key = mid
	if e.state == "attacking" and e.current_move_id != "" and float(sim.config.move(e.current_move_id).get("power", 0.0)) > 0.0:
		return true
	return key != "" and float(e.move_cooldowns.get(key, 0.0)) >= WINDOW_CD_SECONDS


# Threat range of an enemy: longest damaging move + both radii + threat_margin.
func _threat_dist(sim, u, e, prof: Dictionary) -> float:
	var r := 0.0
	for mid in e.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		if float(mv.get("power", 0.0)) > 0.0:
			r = maxf(r, float(mv.get("range", 0.0)))
	return minf(r, 260.0) + u.radius + e.radius + float(prof["threat_margin"]) * 0.5


# Starts a commit. Closing in, the current recovery and one utility action have their own budgets; the attack window starts
# with the first damaging move.
func _begin_speedster_commit(sim, u, e, prof: Dictionary) -> void:
	var m := _m(u)
	var reach := 0.0
	for mid in u.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		if String(mv.get("kind", "")) in ["melee", "dash"] and float(mv.get("power", 0.0)) > 0.0:
			reach = maxf(reach, float(mv.get("range", 0.0)))
	var travel: float = maxf(0.0, _edge(u, e) - reach) / maxf(1.0, sim.effective_speed(u))
	var beat: float = sim.config.get_float("combat", "action_start_interval", 2.35) * sim.action_interval_multiplier(u)
	var budget := clampf(travel + u.action_cooldown + beat + 1.0, maxf(3.0, float(prof["chase_seconds"])), COMMIT_APPROACH_MAX)
	m["approach_until"] = int(sim.tick) + _ticks(sim, budget)
	m["commit_until"] = -1
	m["commit_target"] = e.id
	m["commit_attacked"] = false
	m["window"] = {}
	_set_mode(sim, u, "flank_commit", e.id)


# Called only for damaging regular moves, so utility moves cannot use up the attack window. An attempt is enough; requiring
# a hit would make the unit chase an evasive or immune target forever.
func on_attack_started(sim, u, target_id: String) -> void:
	if u.role != "speedster" or not _mem.has(u.id):
		return
	var m := _m(u)
	if String(m["mode"]) != "flank_commit" or String(m["commit_target"]) != target_id or bool(m["commit_attacked"]):
		return
	var seconds := maxf(float(profile(sim, u)["commit_seconds"]), u.action_cooldown + COMMIT_ATTACK_MARGIN)
	m["commit_attacked"] = true
	m["commit_until"] = int(sim.tick) + _ticks(sim, seconds)


func _speedster(sim, u, ai, e, prof: Dictionary) -> Dictionary:
	var m := _m(u)
	var tick: int = sim.tick
	var mode := String(m["mode"])
	var away: Vector2 = u.position - e.position
	away = away.normalized() if away.length_squared() > 0.0001 else Vector2.DOWN if u.team == "A" else Vector2.UP
	var threat := _threat_dist(sim, u, e, prof)
	# A speedster with a ranged move can harass while circling, but must stay within its own range.
	var poke_range := _shot_range(sim, u)
	if poke_range > 0.0:
		threat = minf(threat, maxf(60.0, poke_range - 24.0))
	# While sped up, commit at once and do not disengage: these units do not melee while circling or leaving, so the speed
	# would only make them circle faster.
	var hasted: bool = sim.stat_mult(u, "speed") > 1.0 + TIME_EPSILON and u.hp_ratio() > float(prof["retreat_hp_ratio"]) * 0.5
	if hasted and mode != "flank_commit":
		_begin_speedster_commit(sim, u, e, prof)
		return {"mode": "flank_commit"}
	if mode == "flank_commit":
		if String(m["commit_target"]) != e.id:
			_begin_speedster_commit(sim, u, e, prof)
		var healthy: bool = u.hp_ratio() > float(prof["retreat_hp_ratio"]) * 0.5
		if healthy and not bool(m["commit_attacked"]) and tick < int(m["approach_until"]):
			return {"mode": mode}
		if healthy and bool(m["commit_attacked"]):
			# Keep the window open while sped up, so the follow-up attack still fits after the speed ends.
			if hasted:
				m["commit_until"] = maxi(int(m["commit_until"]), tick + _ticks(sim, maxf(0.5, float(prof["commit_seconds"]))))
			if tick < int(m["commit_until"]):
				return {"mode": mode}
		m["disengage_until"] = tick + _ticks(sim, float(prof["disengage_seconds"]))
		_set_mode(sim, u, "disengage", e.id)
		mode = "disengage"
	if mode == "disengage":
		if tick < int(m["disengage_until"]):
			return {"mode": mode, "goal": _pick_point(sim, u, ai, e.position, away, threat * 1.1), "hold_fire": u.hp_ratio() <= float(prof["retreat_hp_ratio"]) * 0.5}
		m["window"] = {}
		m["wait_since"] = tick
	# wait_window: circle at the edge of the threat range and go in when an opening is read (after the delay, not misread).
	if String(m["mode"]) != "wait_window":
		m["wait_since"] = tick
		m["window"] = {}
		m["sign"] = 1.0 if sim.rng.randf() < 0.5 else -1.0
		_set_mode(sim, u, "wait_window", e.id)
	var win: Dictionary = m["window"]
	var open := _window_open(sim, e)
	var commit := false
	if open and win.is_empty():
		win["at"] = tick + _react_ticks(sim, prof)
		win["misread"] = sim.rng.randf() < float(prof["misread_chance"])
	elif not open and not win.is_empty() and tick >= int(win["at"]):
		m["window"] = {}
		win = m["window"]
	if not win.is_empty() and tick >= int(win["at"]):
		if bool(win["misread"]):
			# Misread: skip this opening and look again after it closes.
			pass
		else:
			commit = true
	if tick - int(m["wait_since"]) >= _ticks(sim, float(prof["wait_patience"])):
		commit = true
	if commit:
		_begin_speedster_commit(sim, u, e, prof)
		return {"mode": "flank_commit"}
	var ang := deg_to_rad(30.0 + 60.0 * clampf(float(prof["flank_bias"]), 0.0, 1.0)) * float(m["sign"])
	var goal := _pick_point(sim, u, ai, e.position, away.rotated(ang), threat)
	# Do not hold fire while waiting, so an opponent that comes close gets attacked. At low HP, disengage still wins.
	return {"mode": "wait_window", "goal": goal}


# ---------------------------------------------------------------- All-Rounder

func _all_rounder(sim, u, ai, e, prof: Dictionary) -> Dictionary:
	var m := _m(u)
	var tick: int = sim.tick
	if String(m["mode"]) == "tactical_retreat" and tick < int(m["retreat_until"]):
		return {"mode": "tactical_retreat", "goal": Vector2(m["goal"])}
	var ready := false
	for mid in u.move_ids:
		if float(sim.config.move(mid).get("power", 0.0)) > 0.0 and float(u.move_cooldowns.get(mid, 0.0)) <= TIME_EPSILON:
			ready = true
	var mine: float = u.hp_ratio()
	var theirs: float = e.hp_ratio()
	var losing: bool = mine < theirs - float(prof["trade_margin"])
	if mine < float(prof["retreat_hp_ratio"]) and losing and not ready and tick - int(m["last_retreat"]) >= _ticks(sim, RETREAT_GAP):
		m["retreat_until"] = tick + _ticks(sim, float(prof["retreat_seconds"]))
		m["last_retreat"] = tick
		_set_mode(sim, u, "tactical_retreat", e.id)
		var away2: Vector2 = u.position - ai._anticipate(sim, e, 0.4)
		away2 = away2.normalized() if away2.length_squared() > 0.0001 else Vector2.DOWN if u.team == "A" else Vector2.UP
		m["goal"] = _pick_point(sim, u, ai, u.position, away2, 90.0)
		return {"mode": "tactical_retreat", "goal": Vector2(m["goal"])}
	_set_mode(sim, u, "trade_commit", e.id)
	return {"mode": "trade_commit", "no_retreat": true}


# ---------------------------------------------------------------- Defender

func _defender(sim, u, ai, e, prof: Dictionary) -> Dictionary:
	var m := _m(u)
	var tick: int = sim.tick
	var ally = ai._ally(sim, u)
	if ally != null and ally.is_alive() and ally.state != "entering":
		# Threat: the enemy closest to the ally that is within intercept_radius or targeting the ally.
		var threat = null
		var bd := INF
		for o in sim.targetable_enemies(u.side):
			var d: float = o.position.distance_to(ally.position)
			if (d <= float(prof["intercept_radius"]) or o.target_id == ally.id) and d < bd:
				bd = d
				threat = o
		if threat != null:
			var g: Dictionary = m["guard"]
			if String(g.get("id", "")) != threat.id:
				g.clear()
				g["id"] = threat.id
				g["at"] = tick + _react_ticks(sim, prof)
			if tick >= int(g["at"]):
				var ally_next: Vector2 = ai._anticipate(sim, ally, 0.35)
				var dir: Vector2 = ai._anticipate(sim, threat, 0.35) - ally_next
				dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector2.UP
				var gap: float = ally.radius + u.radius + 24.0 + 30.0 * (1.0 - clampf(float(prof["guard_bias"]), 0.0, 1.0))
				var goal: Vector2 = sim.arena.clamp_unit(ally_next + dir * minf(gap, maxf(0.0, bd - threat.radius - u.radius)), u.radius, ai.WALL_MARGIN)
				_set_mode(sim, u, "guard_intercept", threat.id)
				return {"mode": "guard_intercept", "goal": goal, "no_retreat": true}
			return {"mode": String(m["mode"]), "no_retreat": true}
		m["guard"] = {}
	_set_mode(sim, u, "hold_line", e.id)
	return {"mode": "hold_line", "no_retreat": true}


# ---------------------------------------------------------------- Supporter

func _supporter(sim, u, ai, e, prof: Dictionary) -> Dictionary:
	var ally = ai._ally(sim, u)
	if ally != null and ally.is_alive() and ally.state != "entering":
		var dir: Vector2 = ally.position - e.position
		dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector2.DOWN if u.team == "A" else Vector2.UP
		var goal := _pick_point(sim, u, ai, ally.position, dir, ally.radius + u.radius + float(prof["escort_px"]))
		_set_mode(sim, u, "support_assist", ally.id)
		# Do not hold fire when out of range; the goal only takes over when too far from the ally.
		if u.position.distance_to(ally.position) > ally.radius + u.radius + float(prof["escort_px"]) * 2.0:
			return {"mode": "support_assist", "goal": goal}
		return {"mode": "support_assist"}
	_set_mode(sim, u, "self_sustain", e.id)
	var edge := _edge(u, e)
	if edge < u.preferred_range * 0.7:
		var away: Vector2 = u.position - e.position
		away = away.normalized() if away.length_squared() > 0.0001 else Vector2.DOWN if u.team == "A" else Vector2.UP
		return {"mode": "self_sustain", "goal": _pick_point(sim, u, ai, e.position, away, u.preferred_range + u.radius + e.radius)}
	return {"mode": "self_sustain"}
