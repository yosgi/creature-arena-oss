extends RefCounted

# Field rules of gym leader battles. Only the adventure referee (adventure/battle/referee.gd) attaches them, when spec.gym is
# set; elsewhere sim.gym is null and every hook checks for that first.
# tide  - A bell rings, the water rises and the arena edges flood. Waves sweep across; a rock or a shield keeps a unit
# from being washed away. The arena recovers at ebb.
# wind  - The wind turns every few seconds after a chime. Moving with it is faster, against it slower.
# bento - A lunch box appears. Standing still to finish it heals the unit and its ally; being hit spills it.
# Fairness: both sides follow the same rules, positions and wind order are symmetric about the centre, and sim.rng picks
# the first direction.
# Determinism: time comes only from sim.elapsed and randomness from sim.rng. All state lives here; snapshots carry only
# what views need. Every change is announced by a bell / warn phase first, which is also when the AI starts to react.
const KINDS := ["tide", "wind", "bento"]
const LINE_TIME := 3.0

# ---- tide ----
const TIDE_FIRST := 13.0  # first bell
const TIDE_LOW := 11.0
const TIDE_BELL := 2.5
const TIDE_RISE := 2.2
const TIDE_HIGH := 17.0
const TIDE_INSET := Vector2(58, 66)
const WAVES := [2.5, 8.0, 13.5]  # seconds after high tide at which each wave is announced
const WAVE_WARN := 2.0
const WAVE_SWEEP := 0.9
const WAVE_PUSH := 78.0
const WAVE_SHOVE := 0.4  # seconds a unit is carried along
const WAVE_DAZE := 0.5  # minimum seconds before a washed-away unit can act again
const ROCK_RADIUS := 34.0
const ROCKS := [Vector2(-92, -84), Vector2(92, 84), Vector2(92, -84), Vector2(-92, 84)]  # relative to the arena centre
const ROCK_CHANCE := 0.75

# ---- wind ----
const WIND_FIRST := 7.0
const WIND_EVERY := 9.0
const WIND_WARN := 2.0
const WIND_WITH := 0.22
const WIND_AGAINST := 0.18
const WIND_SETTLE := 2.6  # seconds after a turn during which ranged partners move upwind
const UPWIND_CHANCE := 0.6
const RANGED_FROM := 120.0

# ---- bento ----
const BENTO_FIRST := 9.0
const BENTO_EVERY := 13.0  # seconds after the previous box was eaten or removed
const BENTO_WARN := 2.0
const BENTO_STAY := 8.0
const BENTO_EAT := 1.5
const BENTO_RADIUS := 36.0
const BENTO_HEAL := 0.09
const BENTO_SPOTS := [Vector2(-128, 0), Vector2(128, 0)]
const RUNNER_CHANCE := 0.85

var kind := ""
var phase := "calm"
var since := 0.0
var line := ""
var line_until := 0.0
var _line_no := 0
var _flip := 0  # rolled on the first beat: which direction comes first
var _round := 0
var _plans: Dictionary = {}  # what each unit intends during this change, rolled once

var _inset := 0.0  # 0..1, how far the water has risen
var _wave := {}                  # {dir, at, state: warn|sweep, hit: {id: true}}
var _wave_no := 0
var _shoved: Dictionary = {}     # id -> {dir, until}

var wind := Vector2.ZERO
var next_wind := Vector2.ZERO

var _box := Vector2.ZERO
var _eat := {}                   # team -> {since, from_tick}
var _runners := {}               # team -> unit id


static func create(p_kind: String):
	if not KINDS.has(p_kind):
		return null
	return new(p_kind)


func _init(p_kind: String) -> void:
	kind = p_kind


# The part views need. A mirror only draws it and never advances the rules.
func view(sim) -> Dictionary:
	var out := {"kind": kind, "phase": phase, "t": sim.elapsed - since, "line": line if sim.elapsed < line_until else "", "n": _line_no}
	match kind:
		"tide":
			out["water"] = _inset
			if not _wave.is_empty():
				out["wave"] = {"dir": _wave["dir"], "state": _wave["state"], "t": sim.elapsed - float(_wave["at"])}
		"wind":
			out["wind"] = [wind.x, wind.y]
			out["next"] = [next_wind.x, next_wind.y]
		"bento":
			if phase in ["warn", "out"]:
				out["box"] = [_box.x, _box.y]
				for team in _eat:
					out["eat"] = {"team": team, "k": clampf((sim.elapsed - float(_eat[team]["since"])) / BENTO_EAT, 0.0, 1.0)}
	return out


func _say(sim, key: String, seconds: float = LINE_TIME) -> void:
	line = "battle.gym.%s.%s" % [kind, key]
	line_until = sim.elapsed + seconds
	_line_no += 1


func _enter(sim, next: String, extra: Dictionary = {}) -> void:
	phase = next
	since = sim.elapsed
	_beat(sim, next, extra)


# Events for visuals and sound only.
func _beat(sim, what: String, extra: Dictionary = {}) -> void:
	var fields := {"kind": kind, "phase": what}
	fields.merge(extra)
	sim.emit_event("gym_beat", fields)


func tick(sim) -> void:
	if sim.is_over:
		return
	if _flip == 0:
		_flip = 1 if sim.rng.randf() < 0.5 else -1
	match kind:
		"tide":
			_tick_tide(sim)
		"wind":
			_tick_wind(sim)
		"bento":
			_tick_bento(sim)


# ---------------------------------------------------------------- hooks for AI and movement

# Movement speed multiplier (used by unit_ai steering).
func pace(heading: Vector2) -> float:
	if wind == Vector2.ZERO:
		return 1.0
	var along := heading.dot(wind)
	return 1.0 + along * (WIND_WITH if along > 0.0 else WIND_AGAINST)


# Where the unit wants to go, or null. Attacks and dodging are handled earlier and take precedence.
func goal(sim, u, target: Dictionary) -> Variant:
	match kind:
		"tide":
			return _rock_goal(sim, u)
		"wind":
			return _upwind_goal(sim, u, target)
		"bento":
			return _bento_goal(sim, u)
	return null


# ---------------------------------------------------------------- tide

func rock_points(sim) -> Array:
	return ROCKS.map(func(p): return sim.arena.size * 0.5 + p)


func _tick_tide(sim) -> void:
	var t: float = sim.elapsed - since
	match phase:
		"calm":
			if t >= (TIDE_FIRST if _round == 0 else TIDE_LOW):
				_round += 1
				_say(sim, "bell")
				_enter(sim, "bell")
		"bell":
			if t >= TIDE_BELL:
				_enter(sim, "rise")
		"rise":
			_set_water(sim, smoothstep(0.0, 1.0, t / TIDE_RISE))
			if t >= TIDE_RISE:
				_wave_no = 0
				_say(sim, "high")
				_enter(sim, "high")
		"high":
			_tick_waves(sim, t)
			if t >= TIDE_HIGH and _wave.is_empty():
				_enter(sim, "fall")
		"fall":
			_set_water(sim, 1.0 - smoothstep(0.0, 1.0, t / TIDE_RISE))
			if t >= TIDE_RISE:
				_enter(sim, "calm")
	_tick_shoves(sim)


func _set_water(sim, k: float) -> void:
	_inset = k
	sim.arena.inset = TIDE_INSET * k
	for u in sim.all_on_field_units():
		u.position = sim.arena.clamp_unit(u.position, u.radius)


func _tick_waves(sim, t: float) -> void:
	if _wave.is_empty():
		if _wave_no < WAVES.size() and t >= float(WAVES[_wave_no]):
			var dir: int = _flip * (1 if _wave_no % 2 == 0 else -1)
			_wave_no += 1
			_plans.clear()
			_wave = {"dir": dir, "at": sim.elapsed, "state": "warn", "hit": {}}
			_say(sim, "wave", WAVE_WARN)
			_beat(sim, "wave_warn", {"dir": dir})
		return
	var age: float = sim.elapsed - float(_wave["at"])
	if String(_wave["state"]) == "warn":
		if age >= WAVE_WARN:
			_wave["state"] = "sweep"
			_wave["at"] = sim.elapsed
			_beat(sim, "wave", {"dir": _wave["dir"]})
		return
	var dir := float(_wave["dir"])
	var width: float = sim.arena.size.x
	var front := wave_front(age, dir, width)
	for u in sim.all_on_field_units():
		if _wave["hit"].has(u.id) or not u.is_targetable() or (u.position.x - front) * dir > 0.0:
			continue
		_wave["hit"][u.id] = true
		if is_safe(sim, u) or sim.is_held_by_toss(u.id):
			_beat(sim, "wave_held", {"unit_id": u.id})
			continue
		_shoved[u.id] = {"dir": dir, "until": sim.elapsed + WAVE_SHOVE}
		u.action_cooldown = maxf(u.action_cooldown, WAVE_DAZE)
		_beat(sim, "wave_hit", {"unit_id": u.id, "dir": dir})
	if age >= WAVE_SWEEP:
		_wave = {}


static func wave_front(age: float, dir: float, width: float) -> float:
	var k := clampf(age / WAVE_SWEEP, 0.0, 1.0)
	return lerpf(-30.0, width + 30.0, k if dir > 0.0 else 1.0 - k)


func is_safe(sim, u) -> bool:
	if u.shield_time_left > 0.0 or sim.is_protected(u):
		return true
	for p in rock_points(sim):
		if u.position.distance_to(p) <= ROCK_RADIUS:
			return true
	return false


func _tick_shoves(sim) -> void:
	for id in _shoved.keys():
		var u = sim.units.get(id)
		if u == null or not u.is_on_field() or sim.elapsed >= float(_shoved[id]["until"]):
			_shoved.erase(id)
			continue
		var step: float = WAVE_PUSH / WAVE_SHOVE * sim.tick_delta
		u.position = sim.arena.clamp_unit(u.position + Vector2(float(_shoved[id]["dir"]) * step, 0), u.radius)


func _rock_goal(sim, u) -> Variant:
	if _wave.is_empty():
		return null
	if not _plans.has(u.id):
		var pick: Variant = null
		if sim.rng.randf() < ROCK_CHANCE and u.shield_time_left <= 0.0:
			var best := INF
			for p in rock_points(sim):
				var taken := false
				for id in _plans:
					taken = taken or _plans[id] is Vector2 and _plans[id] == p and sim.units[id].team == u.team
				var d: float = u.position.distance_to(p)
				if d < best and not taken:
					best = d
					pick = p
		_plans[u.id] = pick
	return _plans[u.id]


# ---------------------------------------------------------------- wind

func wind_at(n: int) -> Vector2:
	# Crosswinds, which favour nobody, alternate with winds along the sides' axis, so a full round is even.
	return [Vector2.RIGHT, Vector2.UP, Vector2.LEFT, Vector2.DOWN][n % 4] * float(_flip)


func _tick_wind(sim) -> void:
	var t: float = sim.elapsed - since
	if phase != "warn":
		if t >= (WIND_FIRST if _round == 0 else WIND_EVERY) - WIND_WARN:
			next_wind = wind_at(_round)
			_say(sim, "first" if _round == 0 else "shift", WIND_WARN)
			_enter(sim, "warn", {"x": next_wind.x, "y": next_wind.y})
	elif t >= WIND_WARN:
		wind = next_wind
		_round += 1
		_plans.clear()
		_enter(sim, "blow", {"x": wind.x, "y": wind.y})


func _upwind_goal(sim, u, target: Dictionary) -> Variant:
	if phase != "blow" or sim.elapsed - since > WIND_SETTLE or u.preferred_range < RANGED_FROM:
		return null
	if not _plans.has(u.id):
		_plans[u.id] = sim.rng.randf() < UPWIND_CHANCE
	if not _plans[u.id] or not target.has("pos"):
		return null
	# Stand upwind, so the opponent has to chase against the wind.
	var at: Vector2 = Vector2(target["pos"]) - wind * u.preferred_range * 0.75
	return sim.arena.clamp_unit(at, u.radius)


# ---------------------------------------------------------------- bento

func _tick_bento(sim) -> void:
	var t: float = sim.elapsed - since
	match phase:
		"calm":
			if t >= (BENTO_FIRST if _round == 0 else BENTO_EVERY) - BENTO_WARN:
				_box = sim.arena.size * 0.5 + BENTO_SPOTS[(_round + (0 if _flip > 0 else 1)) % 2]
				_round += 1
				_eat.clear()
				_runners.clear()
				_plans.clear()
				_say(sim, "bell")
				_enter(sim, "warn", {"point": [_box.x, _box.y]})
		"warn":
			if t >= BENTO_WARN:
				_enter(sim, "out", {"point": [_box.x, _box.y]})
		"out":
			_tick_eating(sim)
			if phase == "out" and t >= BENTO_STAY:
				_enter(sim, "calm")


func _tick_eating(sim) -> void:
	var inside := {}
	for u in sim.all_on_field_units():
		if u.is_targetable() and not u.is_partner and u.position.distance_to(_box) <= BENTO_RADIUS:
			inside[u.team] = u
	# Both sides are inside the circle: nobody eats.
	if inside.size() != 1:
		_eat.clear()
		return
	var team: String = inside.keys()[0]
	var eater = inside[team]
	var now := {"since": sim.elapsed, "from_tick": sim.tick, "id": eater.id}
	if not _eat.has(team) or String(_eat[team]["id"]) != eater.id:
		_eat = {team: now}
		return
	if eater.last_direct_hit_tick >= int(_eat[team]["from_tick"]):
		# Hit and spilled: start over.
		if sim.elapsed - float(_eat[team]["since"]) > 0.4:
			_beat(sim, "spill", {"unit_id": eater.id})
		_eat = {team: now}
		return
	if sim.elapsed - float(_eat[team]["since"]) < BENTO_EAT:
		return
	var fed := []
	for u in sim.all_on_field_units():
		if u.team == team and not u.is_partner and u.is_targetable():
			sim.heal_unit(u, roundi(float(u.max_hp) * BENTO_HEAL), eater.id, "")
			fed.append(u.id)
	_eat.clear()
	_say(sim, "share")
	_beat(sim, "share", {"unit_id": eater.id, "fed": fed, "team": team, "point": [_box.x, _box.y]})
	_enter(sim, "calm")


func _bento_goal(sim, u) -> Variant:
	if not phase in ["warn", "out"] or u.is_partner:
		return null
	var id := String(_runners.get(u.team, ""))
	var runner = sim.units.get(id)
	if runner == null or not runner.is_targetable():
		# Each team sends its nearest unit; one roll decides whether it goes this time.
		if not _plans.has(u.team):
			_plans[u.team] = sim.rng.randf() < RUNNER_CHANCE
		if not _plans[u.team]:
			return null
		var best := INF
		for ally in sim.all_on_field_units():
			if ally.team == u.team and not ally.is_partner and ally.is_targetable() and ally.position.distance_to(_box) < best:
				best = ally.position.distance_to(_box)
				id = ally.id
		_runners[u.team] = id
	return _box if id == u.id else null
