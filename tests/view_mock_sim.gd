extends RefCounted

# 画面演示用的 mock sim：鸭子类型模拟 docs/battle_contract.md 中 BattleSim 的公开字段与 drain_events。
# 不是战斗规则实现，只按脚本让双方单位移动、互相攻击（近战/远程）、受击、倒地、换人、切换地形，
# 以便在战斗核心未完成时验证画面层。节奏刻意加快（每击约扣 damage_scale × 最大 HP），12 秒内覆盖全部事件。

const TICK_RATE := 30
const ROAM_SPEED := 95.0

var config = null
var arena = null
var tick_rate: int = TICK_RATE
var elapsed: float = 0.0
var units: Dictionary = {}
var teams: Dictionary = {"player": [], "opponent": []}
var active: Dictionary = {"player": "", "opponent": ""}
var energy: Dictionary = {"player": 20, "opponent": 20}
var cooldowns: Dictionary = {"player": {"swap": 0.0, "terrain": 0.0}, "opponent": {"swap": 0.0, "terrain": 0.0}}
var terrain: String = "neutral"
var terrain_time_left: float = 0.0
var projectiles: Array = []
var is_over: bool = false
var winner: String = ""
var damage_scale: float = 0.25  # 每次命中约扣目标最大 HP 的比例，不随配置数值调参而变化

var _events: Array = []
var _acc: float = 0.0
var _next_projectile: int = 1
var _brains: Dictionary = {}       # unit_id -> 脚本状态
var _script_done: Dictionary = {}  # 已触发的时间点
var _heal_acc: float = 0.0
var _pending_swaps: Array = []     # [{time, side}]


class MockConfig extends RefCounted:
	var data: Dictionary = {}

	func creature(id: String) -> Dictionary:
		return data.get("creatures", {}).get(id, {})

	func move(id: String) -> Dictionary:
		return data.get("moves", {}).get(id, {})

	func terrain(id: String) -> Dictionary:
		return data.get("terrains", {}).get(id, {})

	func type_multiplier(atk: String, def: String) -> float:
		var row: Dictionary = data.get("type_chart", {}).get(atk, {})
		return float(row.get(def, 1.0))


class MockUnit extends RefCounted:
	var id: String = ""
	var side: String = ""
	var slot: int = 0
	var creature_id: String = ""
	var display_name: String = ""
	var type: String = "normal"
	var max_hp: int = 100
	var hp: int = 100
	var attack: float = 10.0
	var defense: float = 10.0
	var speed: float = 80.0
	var radius: float = 18.0
	var preferred_range: float = 140.0
	var move_ids: Array[String] = []
	var position: Vector2 = Vector2.ZERO
	var facing: Vector2 = Vector2.DOWN
	var state: String = "benched"
	var target_id: String = ""
	var current_move_id: String = ""
	var action_time_left: float = 0.0
	var move_cooldowns: Dictionary = {}

	func is_alive() -> bool:
		return hp > 0

	func is_on_field() -> bool:
		return state in ["entering", "idle", "seeking", "approaching", "retreating", "attacking", "hurt"]

	func hp_ratio() -> float:
		return float(hp) / float(maxi(1, max_hp))


func _init(rng_seed: int = 1) -> void:
	config = MockConfig.new()
	var text := FileAccess.get_file_as_string("res://data/battle_config.json")
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		config.data = parsed
	var team_cfg: Dictionary = config.data.get("teams", {})
	var spawns: Dictionary = config.data.get("arena", {}).get("spawns", {})
	for side: String in ["player", "opponent"]:
		var roster: Array = team_cfg.get(side, [])
		var sp: Array = spawns.get(side, [240, 300])
		for i in roster.size():
			var cid: String = str(roster[i])
			var c: Dictionary = config.creature(cid)
			var u := MockUnit.new()
			u.id = "%s_%d" % [side, i]
			u.side = side
			u.slot = i
			u.creature_id = cid
			u.display_name = str(c.get("display_name", cid))
			u.type = str(c.get("type", "normal"))
			u.max_hp = int(c.get("max_hp", 100))
			u.hp = u.max_hp
			u.attack = float(c.get("attack", 10))
			u.defense = float(c.get("defense", 10))
			u.speed = float(c.get("speed", 80))
			u.radius = float(c.get("radius", 18))
			u.preferred_range = float(c.get("preferred_range", 140))
			for m in c.get("moves", []):
				u.move_ids.append(str(m))
			u.position = Vector2(float(sp[0]), float(sp[1]))
			u.facing = Vector2.UP if side == "player" else Vector2.DOWN
			units[u.id] = u
			teams[side].append(u.id)
			_brains[u.id] = {"mode": "roam", "timer": 0.6 + 0.3 * i + (0.0 if side == "player" else 0.5), "wp": 0, "move_idx": 0, "windup": 0.0}
	_emit({"type": "battle_started"})
	for side: String in ["player", "opponent"]:
		_send_in(side, teams[side][0], false)


func advance(delta: float) -> void:
	_acc += delta
	var step_dt := 1.0 / float(tick_rate)
	var n := 0
	while _acc >= step_dt and n < 10:
		_acc -= step_dt
		step()
		n += 1
	if n >= 10:
		_acc = 0.0


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


func get_active_unit(side: String):
	return units.get(active.get(side, ""))


func get_bench_units(side: String) -> Array:
	var out: Array = []
	for uid in teams.get(side, []):
		if uid != active.get(side, "") and units[uid].is_alive():
			out.append(units[uid])
	return out


func other_side(side: String) -> String:
	return "opponent" if side == "player" else "player"


func _emit(ev: Dictionary) -> void:
	ev["time"] = elapsed
	_events.append(ev)


func step() -> void:
	var dt := 1.0 / float(tick_rate)
	elapsed += dt
	_run_script()
	if terrain != "neutral":
		terrain_time_left -= dt
		if terrain_time_left <= 0.0:
			var old := terrain
			terrain = "neutral"
			terrain_time_left = 0.0
			_emit({"type": "terrain_expired", "terrain": old})
	# 草地回血
	if terrain == "grass":
		_heal_acc += dt
		if _heal_acc >= 1.0:
			_heal_acc -= 1.0
			for side: String in ["player", "opponent"]:
				var u = get_active_unit(side)
				if u != null and u.is_on_field() and u.hp < u.max_hp:
					var amt: int = maxi(1, roundi(u.max_hp * 0.02))
					u.hp = mini(u.max_hp, u.hp + amt)
					_emit({"type": "heal", "unit_id": u.id, "amount": amt, "hp": u.hp, "max_hp": u.max_hp})
	for uid in units:
		_step_unit(units[uid], dt)
	_step_projectiles(dt)
	var i := 0
	while i < _pending_swaps.size():
		var ps: Dictionary = _pending_swaps[i]
		if elapsed >= float(ps["time"]):
			_pending_swaps.remove_at(i)
			_forced_swap(str(ps["side"]))
		else:
			i += 1


# 固定时间点：改地形、主动换人（12 秒一轮）
func _run_script() -> void:
	var cycle := fmod(elapsed, 12.0)
	var round_idx := int(elapsed / 12.0)
	_once("grass_%d" % round_idx, cycle >= 1.2, func() -> void: _set_terrain("grass", "player", 3.5))
	_once("water_%d" % round_idx, cycle >= 5.2, func() -> void: _set_terrain("water", "opponent", 3.0))
	_once("swap_%d" % round_idx, cycle >= 3.4, func() -> void: _voluntary_swap("player"))


func _once(key: String, cond: bool, fn: Callable) -> void:
	if cond and not _script_done.has(key):
		_script_done[key] = true
		fn.call()


func _set_terrain(t: String, by_side: String, duration: float) -> void:
	terrain = t
	terrain_time_left = duration
	_heal_acc = 0.0
	_emit({"type": "terrain_changed", "terrain": t, "duration": duration, "by_side": by_side})


func _send_in(side: String, uid: String, forced: bool) -> void:
	var u: MockUnit = units[uid]
	var spawn: Array = config.data.get("arena", {}).get("spawns", {}).get(side, [240, 300])
	u.position = Vector2(float(spawn[0]), float(spawn[1]))
	u.state = "entering"
	u.action_time_left = 0.6
	u.target_id = ""
	active[side] = uid
	var b: Dictionary = _brains[uid]
	b["mode"] = "entering"
	b["timer"] = 0.6
	_emit({"type": "unit_spawned", "unit_id": uid, "side": side, "creature_id": u.creature_id, "position": u.position})


func _voluntary_swap(side: String) -> void:
	var cur: String = active[side]
	for uid: String in teams[side]:
		if uid != cur and units[uid].is_alive():
			var out: MockUnit = units[cur]
			out.state = "benched"
			_send_in(side, uid, false)
			_emit({"type": "unit_swapped", "side": side, "out_id": cur, "in_id": uid, "forced": false})
			return


func _forced_swap(side: String) -> void:
	var cur: String = active[side]
	var next := ""
	for uid: String in teams[side]:
		if uid != cur and units[uid].is_alive():
			next = uid
			break
	if next == "":
		# 演示循环：全队倒下后复活全部，继续演示
		for uid: String in teams[side]:
			units[uid].hp = units[uid].max_hp
			units[uid].state = "benched"
		next = teams[side][0]
	_send_in(side, next, true)
	_emit({"type": "unit_swapped", "side": side, "out_id": cur, "in_id": next, "forced": true})


func _waypoints(side: String) -> Array:
	if side == "player":
		return [Vector2(150, 440), Vector2(330, 400), Vector2(250, 360), Vector2(380, 470), Vector2(110, 380)]
	return [Vector2(320, 150), Vector2(150, 190), Vector2(240, 220), Vector2(100, 120), Vector2(370, 200)]


func _step_unit(u: MockUnit, dt: float) -> void:
	if not u.is_on_field():
		return
	var b: Dictionary = _brains[u.id]
	var foe = get_active_unit(other_side(u.side))
	var mode: String = b["mode"]
	b["timer"] = float(b["timer"]) - dt
	if foe != null and foe.is_on_field():
		u.target_id = foe.id
	match mode:
		"entering":
			if float(b["timer"]) <= 0.0:
				u.state = "idle"
				b["mode"] = "roam"
				b["timer"] = 0.5
				_emit({"type": "ai_state_changed", "unit_id": u.id, "state": "idle", "target_id": u.target_id})
		"hurt":
			if float(b["timer"]) <= 0.0:
				b["mode"] = "roam"
				b["timer"] = 0.3
				u.state = "seeking"
		"roam":
			var wps := _waypoints(u.side)
			var wp: Vector2 = wps[int(b["wp"]) % wps.size()]
			var spd := ROAM_SPEED * (0.8 if terrain == "water" else 1.0)
			var to := wp - u.position
			if to.length() < 6.0:
				b["wp"] = int(b["wp"]) + 1
			else:
				u.position += to.normalized() * minf(spd * dt, to.length())
				u.facing = to.normalized()
			u.state = "retreating" if (u.side == "player" and to.y > 0) or (u.side == "opponent" and to.y < 0) else "seeking"
			if float(b["timer"]) <= 0.0 and foe != null and foe.is_on_field():
				var mid: String = u.move_ids[int(b["move_idx"]) % u.move_ids.size()]
				b["move_idx"] = int(b["move_idx"]) + 1
				b["move"] = mid
				var m: Dictionary = config.move(mid)
				if str(m.get("kind", "")) == "melee":
					b["mode"] = "approach"
					b["timer"] = 2.0
					u.state = "approaching"
				else:
					_start_attack(u, foe, mid)
		"approach":
			var m2: Dictionary = config.move(str(b["move"]))
			if foe == null or not foe.is_on_field():
				b["mode"] = "roam"
				return
			var to2: Vector2 = foe.position - u.position
			var reach: float = float(m2.get("range", 44)) + float(foe.radius) * 0.5
			u.facing = to2.normalized()
			if to2.length() <= reach or float(b["timer"]) <= 0.0:
				_start_attack(u, foe, str(b["move"]))
			else:
				u.position += to2.normalized() * ROAM_SPEED * 1.4 * dt
				u.state = "approaching"
		"attacking":
			if foe != null:
				var to3: Vector2 = foe.position - u.position
				if to3.length() > 1.0:
					u.facing = to3.normalized()
			u.action_time_left = maxf(0.0, u.action_time_left - dt)
			if float(b["timer"]) <= 0.0 and not bool(b.get("fired", false)):
				b["fired"] = true
				_resolve_attack(u, foe, str(b["move"]))
				b["timer"] = 0.25
			elif bool(b.get("fired", false)) and float(b["timer"]) <= 0.0:
				b["mode"] = "roam"
				b["timer"] = 1.1 + 0.2 * float(u.slot)
				u.state = "seeking"
				u.current_move_id = ""


func _start_attack(u: MockUnit, foe, mid: String) -> void:
	var m: Dictionary = config.move(mid)
	var windup := float(m.get("windup", 0.4))
	var b: Dictionary = _brains[u.id]
	b["mode"] = "attacking"
	b["move"] = mid
	b["timer"] = windup
	b["fired"] = false
	u.state = "attacking"
	u.current_move_id = mid
	u.action_time_left = windup
	_emit({"type": "ai_state_changed", "unit_id": u.id, "state": "attacking", "target_id": foe.id})
	_emit({"type": "attack_started", "unit_id": u.id, "target_id": foe.id, "move_id": mid, "windup": windup})


func _resolve_attack(u: MockUnit, foe, mid: String) -> void:
	if foe == null or not foe.is_on_field():
		return
	var m: Dictionary = config.move(mid)
	if str(m.get("kind", "")) == "projectile":
		var spd := float(m.get("projectile_speed", 340))
		var dirv: Vector2 = (foe.position - u.position).normalized()
		var p := {
			"id": "p%d" % _next_projectile, "move_id": mid, "owner_id": u.id, "target_id": foe.id,
			"position": u.position + dirv * u.radius, "velocity": dirv * spd,
		}
		_next_projectile += 1
		projectiles.append(p)
		_emit({"type": "projectile_launched", "projectile_id": p["id"], "unit_id": u.id, "target_id": foe.id, "move_id": mid, "from": p["position"], "to": foe.position})
	else:
		_apply_damage(u, foe, mid)


func _step_projectiles(dt: float) -> void:
	var i := 0
	while i < projectiles.size():
		var p: Dictionary = projectiles[i]
		var target = units.get(str(p["target_id"]))
		var pos: Vector2 = p["position"]
		var vel: Vector2 = p["velocity"]
		if target != null and target.is_on_field():
			# 轻度追踪
			var want: Vector2 = (target.position - pos).normalized() * vel.length()
			vel = vel.lerp(want, 0.15)
		pos += vel * dt
		p["position"] = pos
		p["velocity"] = vel
		var hit: bool = target != null and target.is_on_field() and pos.distance_to(target.position) <= target.radius + 6.0
		var out := pos.x < -20 or pos.y < -20 or pos.x > 500 or pos.y > 600
		if hit or out:
			projectiles.remove_at(i)
			_emit({"type": "projectile_ended", "projectile_id": p["id"], "position": pos, "hit": hit})
			if hit:
				_apply_damage(units[str(p["owner_id"])], target, str(p["move_id"]))
		else:
			i += 1


func _apply_damage(src: MockUnit, dst: MockUnit, mid: String) -> void:
	if not dst.is_on_field():
		return
	var m: Dictionary = config.move(mid)
	var mtype := str(m.get("type", "normal"))
	var eff: float = config.type_multiplier(mtype, dst.type)
	var tmul: float = float(config.terrain(terrain).get("type_multiplier", {}).get(mtype, 1.0))
	var amount: int = maxi(1, roundi(float(dst.max_hp) * damage_scale * eff * tmul))
	dst.hp = maxi(0, dst.hp - amount)
	_emit({"type": "damage", "source_id": src.id, "target_id": dst.id, "move_id": mid, "amount": amount, "hp": dst.hp, "max_hp": dst.max_hp, "effectiveness": eff, "terrain_multiplier": tmul})
	if dst.hp <= 0:
		dst.state = "fainted"
		projectiles = projectiles.filter(func(p: Dictionary) -> bool: return str(p["target_id"]) != dst.id)
		_emit({"type": "unit_fainted", "unit_id": dst.id, "side": dst.side})
		_pending_swaps.append({"time": elapsed + 1.6, "side": dst.side})
	elif _brains[dst.id]["mode"] != "attacking":
		dst.state = "hurt"
		_brains[dst.id]["mode"] = "hurt"
		_brains[dst.id]["timer"] = 0.3
