extends RefCounted

# 战斗模拟核心：固定步长推进、伤害/倒地/胜负、能量、指令校验、地形、投射物与事件队列。
# 不依赖任何 Node / 场景树 / 贴图 / 输入，可 headless 运行。
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const BattleArena := preload("res://scripts/battle/battle_arena.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const TacticsAI := preload("res://scripts/battle/tactics_ai.gd")

const SIDES: Array[String] = ["player", "opponent"]
const COMMANDS: Array[String] = ["swap", "terrain"]
# 单次 advance 最多补的 tick 数，防止卡顿后追帧爆炸。
const MAX_CATCHUP_STEPS := 10
# 浮点累减的残差容差：低于此值的剩余时间视为 0，避免计时多出 1 tick
const TIME_EPSILON := 0.000001
# 近战结算时允许目标比出手时稍远（前摇期间目标可能移动）。
const MELEE_REACH_TOLERANCE := 1.5
# 投射物最大飞行距离 = 招式射程 × 此倍数，超出视为落空。
const PROJECTILE_TRAVEL_FACTOR := 2.0

var config
var arena
var rng := RandomNumberGenerator.new()
var tick_rate: int = 30
var tick_delta: float = 1.0 / 30.0
var elapsed: float = 0.0
var units: Dictionary = {}          # unit_id -> BattleUnit
var teams: Dictionary = {}          # side -> Array[String]（roster 顺序）
var active: Dictionary = {}         # side -> unit_id，无在场单位为 ""
var energy: Dictionary = {}         # side -> int
var cooldowns: Dictionary = {}      # side -> { "swap": float, "terrain": float }
var terrain: String = "neutral"
var terrain_time_left: float = 0.0
var projectiles: Array = []         # Dictionary: id, move_id, owner_id, target_id, position, velocity (+ 内部字段)
var is_over: bool = false
var winner: String = ""
var end_reason: String = ""

var _events: Array = []
var _accumulator: float = 0.0
var _next_projectile_id: int = 1
var _unit_ai
var _tactics: Dictionary = {}       # side -> TacticsAI


func _init(p_config = null, rng_seed: int = 1) -> void:
	config = p_config if p_config != null else BattleConfig.load_default()
	rng.seed = rng_seed
	tick_rate = maxi(1, config.get_int("sim", "tick_rate", 30))
	tick_delta = 1.0 / float(tick_rate)
	arena = BattleArena.new()
	arena.setup(config.section("arena"))
	_unit_ai = UnitAI.new()
	_tactics["opponent"] = TacticsAI.new("opponent")
	var team_cfg: Dictionary = config.section("teams")
	for side in SIDES:
		energy[side] = clampi(config.get_int("energy", "start", 0), 0, config.get_int("energy", "max", 100))
		cooldowns[side] = {"swap": 0.0, "terrain": 0.0}
		active[side] = ""
		var roster: Array[String] = []
		var ids: Variant = team_cfg.get(side, [])
		if ids is Array:
			var slot := 0
			for creature_id in ids:
				var cid := String(creature_id)
				var u := BattleUnit.new()
				u.setup("%s_%d" % [side, slot], side, slot, cid, config.creature(cid))
				u.position = arena.push_out(arena.spawn_point(side), u.radius)
				units[u.id] = u
				roster.append(u.id)
				slot += 1
		teams[side] = roster
	_emit("battle_started", {})
	for side in SIDES:
		var first := _pick_swap_target(side, "")
		if first != "":
			_send_in(side, first)
	# 开局就有一方无可用单位时直接结算
	_check_end()


# ---------------------------------------------------------------- 时间推进

func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	_accumulator += delta
	var steps := 0
	while _accumulator >= tick_delta and steps < MAX_CATCHUP_STEPS:
		step()
		_accumulator -= tick_delta
		steps += 1
	if _accumulator >= tick_delta:
		# 超过追帧上限：丢弃积压时间
		_accumulator = 0.0


func step() -> void:
	if is_over:
		return
	elapsed += tick_delta
	_tick_command_cooldowns()
	_tick_terrain()
	for side in SIDES:
		if _tactics.has(side):
			_tactics[side].update(self, tick_delta)
	for side in SIDES:
		var u = get_active_unit(side)
		if u != null and u.is_on_field() and not is_over:
			_unit_ai.update(self, u, tick_delta)
	_separate_units()
	_update_projectiles()
	_apply_terrain_heal()
	_check_end()


func drain_events() -> Array:
	var out := _events
	_events = []
	return out


# ---------------------------------------------------------------- 查询

func get_active_unit(side: String):
	var uid: String = String(active.get(side, ""))
	if uid == "":
		return null
	return units.get(uid)


# 本方可换上的后备：非在场且处于 benched（存活）的单位，按 roster 顺序。
func get_bench_units(side: String) -> Array:
	var out: Array = []
	var roster: Array = teams.get(side, [])
	for uid in roster:
		if uid == String(active.get(side, "")):
			continue
		var u = units[uid]
		if u.state == "benched" and u.is_alive():
			out.append(u)
	return out


func other_side(side: String) -> String:
	return "opponent" if side == "player" else "player"


func terrain_speed_multiplier() -> float:
	return float(config.terrain(terrain).get("speed_multiplier", 1.0))


func get_command_cost(command: String, _arg: String = "") -> int:
	if not COMMANDS.has(command):
		return 0
	return int(config.command(command).get("cost", 0))


# ---------------------------------------------------------------- 指令

func can_execute(side: String, command: String, arg: String = "") -> Dictionary:
	var cost := get_command_cost(command, arg)
	var reason := _check_command(side, command, arg, cost)
	return {"ok": reason == "", "reason": reason, "cost": cost}


func _check_command(side: String, command: String, arg: String, cost: int) -> String:
	if is_over:
		return "battle_over"
	if not SIDES.has(side) or not COMMANDS.has(command):
		return "unknown_command"
	# 最后一只倒地到本 tick 结算 is_over 之间也视为对战结束
	if not _side_has_alive(side) or not _side_has_alive(other_side(side)):
		return "battle_over"
	match command:
		"swap":
			var cur = get_active_unit(side)
			if cur != null and cur.state == "entering":
				return "swap_in_progress"
			if _pick_swap_target(side, arg) == "":
				return "no_bench"
		"terrain":
			if arg == "neutral" or config.terrain(arg).is_empty():
				return "unknown_command"
			if arg == terrain:
				return "same_terrain"
	var side_cd: Dictionary = cooldowns[side]
	if float(side_cd.get(command, 0.0)) > TIME_EPSILON:
		return "cooldown"
	if int(energy[side]) < cost:
		return "insufficient_energy"
	return ""


# 校验通过才扣能量、进冷却并生效；失败发 command_rejected，状态不变。
func execute_command(side: String, command: String, arg: String = "") -> bool:
	var check := can_execute(side, command, arg)
	if not bool(check["ok"]):
		_emit("command_rejected", {"side": side, "command": command, "arg": arg, "reason": String(check["reason"])})
		return false
	var cost: int = int(check["cost"])
	_emit("command_executed", {"side": side, "command": command, "arg": arg, "cost": cost})
	_add_energy(side, -cost, "command")
	var side_cd: Dictionary = cooldowns[side]
	side_cd[command] = float(config.command(command).get("cooldown", 0.0))
	match command:
		"swap":
			_do_swap(side, _pick_swap_target(side, arg), false)
		"terrain":
			_set_terrain(arg, side)
	return true


# 不带 arg 的 SWAP 将换上的单位 id（HUD 预告用）；无可换时返回 ""。
func get_swap_target(side: String) -> String:
	return _pick_swap_target(side, "")


func _side_has_alive(side: String) -> bool:
	for uid in teams.get(side, []):
		if units[uid].is_alive():
			return true
	return false


# arg 为空：按 roster 顺序从当前在场的下一个开始找第一个存活后备；
# arg 为单位 id：必须是本方存活后备。找不到返回 ""。
func _pick_swap_target(side: String, arg: String) -> String:
	var roster: Array = teams.get(side, [])
	var cur_id := String(active.get(side, ""))
	if arg != "":
		if not units.has(arg):
			return ""
		var u = units[arg]
		if u.side == side and arg != cur_id and u.state == "benched" and u.is_alive():
			return arg
		return ""
	if roster.is_empty():
		return ""
	var start := roster.find(cur_id) + 1
	for i in roster.size():
		var uid: String = roster[(start + i) % roster.size()]
		if uid == cur_id:
			continue
		var c = units[uid]
		if c.state == "benched" and c.is_alive():
			return uid
	return ""


func _do_swap(side: String, in_id: String, forced: bool) -> void:
	var out_id := String(active.get(side, ""))
	var out_u = units.get(out_id) if out_id != "" else null
	if out_u != null and out_u.is_alive():
		out_u.current_move_id = ""
		out_u.action_time_left = 0.0
		out_u.heal_carry = 0.0
		set_unit_state(out_u, "benched", "")
	if out_id != "":
		_cancel_projectiles_targeting(out_id)
		_unit_ai.forget(out_id)
	_emit("unit_swapped", {"side": side, "out_id": out_id, "in_id": in_id, "forced": forced})
	_send_in(side, in_id)


# 新单位在本方出生点入场，enter_delay 秒内为 entering（不可行动、不可被打）。
func _send_in(side: String, unit_id: String) -> void:
	var u = units[unit_id]
	active[side] = unit_id
	u.position = arena.push_out(arena.spawn_point(side), u.radius)
	u.facing = Vector2.UP if side == "player" else Vector2.DOWN
	u.current_move_id = ""
	u.heal_carry = 0.0
	u.action_time_left = float(config.command("swap").get("enter_delay", 0.0))
	_emit("unit_spawned", {"side": side, "unit_id": unit_id, "creature_id": u.creature_id, "position": u.position})
	set_unit_state(u, "entering", "")


func _set_terrain(terrain_id: String, by_side: String) -> void:
	terrain = terrain_id
	terrain_time_left = float(config.terrain(terrain_id).get("duration", 0.0))
	for uid in units:
		units[uid].heal_carry = 0.0
	_emit("terrain_changed", {"terrain": terrain, "duration": terrain_time_left, "by_side": by_side})


# ---------------------------------------------------------------- 供 AI 调用

# 状态或目标变化时才发 ai_state_changed。
func set_unit_state(u, new_state: String, target_id: String) -> void:
	if u.state == new_state and u.target_id == target_id:
		return
	u.state = new_state
	u.target_id = target_id
	_emit("ai_state_changed", {"unit_id": u.id, "state": new_state, "target_id": target_id})


func emit_event(type: String, fields: Dictionary) -> void:
	_emit(type, fields)


# 前摇结束：近战直接结算，远程发射投射物。目标已离场/倒地/入场保护则落空。
func resolve_attack(u) -> void:
	var move_id: String = u.current_move_id
	if move_id == "":
		return
	var mv: Dictionary = config.move(move_id)
	var target = units.get(u.target_id) if u.target_id != "" else null
	if target == null or not target.is_targetable():
		return
	if String(mv.get("kind", "melee")) == "projectile":
		_launch_projectile(u, target, move_id, mv)
	else:
		var edge: float = u.position.distance_to(target.position) - u.radius - target.radius
		if edge <= float(mv.get("range", 0.0)) * MELEE_REACH_TOLERANCE:
			apply_hit(u, target, move_id)


func _launch_projectile(u, target, move_id: String, mv: Dictionary) -> void:
	var dir: Vector2 = target.position - u.position
	dir = dir.normalized() if dir.length_squared() > 0.000001 else u.facing
	var speed: float = float(mv.get("projectile_speed", 300.0))
	var from: Vector2 = u.position + dir * u.radius
	var pid := "proj_%d" % _next_projectile_id
	_next_projectile_id += 1
	projectiles.append({
		"id": pid,
		"move_id": move_id,
		"owner_id": u.id,
		"target_id": target.id,
		"position": from,
		"velocity": dir * speed,
		"speed": speed,
		"travel_left": float(mv.get("range", 0.0)) * PROJECTILE_TRAVEL_FACTOR,
		"ended": false,
	})
	_emit("projectile_launched", {
		"projectile_id": pid,
		"unit_id": u.id,
		"target_id": target.id,
		"move_id": move_id,
		"from": from,
		"to": target.position,
	})


# 伤害公式：power × attack / defense × 属性相克 × 地形倍率 × rng(1 ± variance)，取整，下限 damage.min。
func compute_damage(attacker, target, move_id: String) -> Dictionary:
	var mv: Dictionary = config.move(move_id)
	var mtype := String(mv.get("type", "normal"))
	var effectiveness: float = config.type_multiplier(mtype, target.type)
	var terrain_mult: float = config.terrain_type_multiplier(terrain, mtype)
	var variance: float = config.get_float("damage", "variance", 0.0)
	var roll: float = rng.randf_range(1.0 - variance, 1.0 + variance)
	var raw: float = float(mv.get("power", 0.0)) * float(attacker.attack) / float(target.defense) * effectiveness * terrain_mult * roll
	var amount := maxi(config.get_int("damage", "min", 1), int(round(raw)))
	return {"amount": amount, "effectiveness": effectiveness, "terrain_multiplier": terrain_mult}


func apply_hit(attacker, target, move_id: String) -> void:
	if is_over or target == null or not target.is_targetable():
		return
	var dmg := compute_damage(attacker, target, move_id)
	var amount: int = int(dmg["amount"])
	target.hp = maxi(0, target.hp - amount)
	_emit("damage", {
		"source_id": attacker.id,
		"target_id": target.id,
		"move_id": move_id,
		"amount": amount,
		"hp": target.hp,
		"max_hp": target.max_hp,
		"effectiveness": float(dmg["effectiveness"]),
		"terrain_multiplier": float(dmg["terrain_multiplier"]),
	})
	_add_energy(attacker.side, config.get_int("energy", "per_hit_dealt", 0), "hit_dealt")
	_add_energy(target.side, config.get_int("energy", "per_hit_taken", 0), "hit_taken")
	if target.hp <= 0:
		_on_fainted(target)


# ---------------------------------------------------------------- 内部

func _on_fainted(u) -> void:
	u.current_move_id = ""
	u.action_time_left = 0.0
	_emit("unit_fainted", {"unit_id": u.id, "side": u.side})
	set_unit_state(u, "fainted", "")
	_cancel_projectiles_targeting(u.id)
	_unit_ai.forget(u.id)
	_add_energy(u.side, config.get_int("energy", "on_ally_fainted", 0), "ally_fainted")
	var next_id := _pick_swap_target(u.side, "")
	if next_id != "":
		_do_swap(u.side, next_id, true)
	else:
		active[u.side] = ""


func _add_energy(side: String, amount: int, reason: String) -> void:
	var before: int = int(energy[side])
	var after := clampi(before + amount, 0, config.get_int("energy", "max", 100))
	if after == before:
		return
	energy[side] = after
	_emit("energy_changed", {"side": side, "energy": after, "delta": after - before, "reason": reason})


func _tick_command_cooldowns() -> void:
	for side in SIDES:
		var side_cd: Dictionary = cooldowns[side]
		for key in side_cd.keys():
			var left: float = float(side_cd[key]) - tick_delta
			side_cd[key] = left if left > TIME_EPSILON else 0.0


func _tick_terrain() -> void:
	if terrain == "neutral":
		return
	terrain_time_left -= tick_delta
	if terrain_time_left <= 0.000001:
		var old := terrain
		terrain = "neutral"
		terrain_time_left = 0.0
		_emit("terrain_expired", {"terrain": old})


# 简单分离：重叠的在场单位各退一半，移动仍经 arena.resolve_move。
func _separate_units() -> void:
	var on_field: Array = []
	for side in SIDES:
		var u = get_active_unit(side)
		if u != null and u.is_on_field():
			on_field.append(u)
	for i in on_field.size():
		for j in range(i + 1, on_field.size()):
			var a = on_field[i]
			var b = on_field[j]
			var diff: Vector2 = b.position - a.position
			var min_d: float = a.radius + b.radius
			var dist: float = diff.length()
			if dist >= min_d:
				continue
			var n: Vector2 = diff / dist if dist > 0.0001 else Vector2.RIGHT
			var push: float = (min_d - dist) * 0.5
			a.position = arena.resolve_move(a.position, a.position - n * push, a.radius)
			b.position = arena.resolve_move(b.position, b.position + n * push, b.radius)


func _update_projectiles() -> void:
	for p in projectiles.duplicate():
		if bool(p["ended"]):
			continue
		var target = units.get(String(p["target_id"]))
		var pos: Vector2 = p["position"]
		if target == null or not target.is_targetable():
			_end_projectile(p, pos, false)
			continue
		var speed: float = float(p["speed"])
		var to_target: Vector2 = target.position - pos
		var vel: Vector2 = to_target.normalized() * speed if to_target.length_squared() > 0.000001 else p["velocity"]
		var next: Vector2 = pos + vel * tick_delta
		p["velocity"] = vel
		# 线段-圆检测，避免高速穿过目标
		var closest := Geometry2D.get_closest_point_to_segment(target.position, pos, next)
		if closest.distance_to(target.position) <= target.radius:
			_end_projectile(p, closest, true)
			var owner = units.get(String(p["owner_id"]))
			if owner != null:
				apply_hit(owner, target, String(p["move_id"]))
			continue
		if arena.is_inside_obstacle(next) or next.x < 0.0 or next.y < 0.0 or next.x > arena.size.x or next.y > arena.size.y:
			_end_projectile(p, next, false)
			continue
		var left: float = float(p["travel_left"]) - speed * tick_delta
		p["travel_left"] = left
		p["position"] = next
		if left <= 0.0:
			_end_projectile(p, next, false)
	_prune_projectiles()


func _end_projectile(p: Dictionary, pos: Vector2, hit: bool) -> void:
	if bool(p["ended"]):
		return
	p["ended"] = true
	p["position"] = pos
	_emit("projectile_ended", {"projectile_id": String(p["id"]), "move_id": String(p["move_id"]), "position": pos, "hit": hit})


func _cancel_projectiles_targeting(unit_id: String) -> void:
	for p in projectiles:
		if String(p["target_id"]) == unit_id:
			_end_projectile(p, p["position"], false)
	_prune_projectiles()


func _prune_projectiles() -> void:
	var keep: Array = []
	for p in projectiles:
		if not bool(p["ended"]):
			keep.append(p)
	projectiles = keep


func _apply_terrain_heal() -> void:
	var pct: float = float(config.terrain(terrain).get("heal_per_second_pct", 0.0))
	if pct <= 0.0:
		return
	for side in SIDES:
		var u = get_active_unit(side)
		if u == null or not u.is_alive() or not u.is_on_field():
			continue
		if u.hp >= u.max_hp:
			u.heal_carry = 0.0
			continue
		u.heal_carry += float(u.max_hp) * pct * tick_delta
		var amount := int(floor(u.heal_carry))
		if amount < 1:
			continue
		u.heal_carry -= float(amount)
		amount = mini(amount, u.max_hp - u.hp)
		u.hp += amount
		_emit("heal", {"unit_id": u.id, "amount": amount, "hp": u.hp, "max_hp": u.max_hp})


func _check_end() -> void:
	if is_over:
		return
	var alive := {}
	for side in SIDES:
		var any := false
		for uid in teams[side]:
			if units[uid].is_alive():
				any = true
				break
		alive[side] = any
	if not alive["player"] and not alive["opponent"]:
		_end("draw", "knockout")
	elif not alive["player"]:
		_end("opponent", "knockout")
	elif not alive["opponent"]:
		_end("player", "knockout")
	elif elapsed >= config.get_float("sim", "match_time_limit", 180.0) - 0.000001:
		var score := {}
		for side in SIDES:
			var total := 0.0
			for uid in teams[side]:
				total += units[uid].hp_ratio()
			score[side] = total
		var diff: float = float(score["player"]) - float(score["opponent"])
		if absf(diff) < 0.000001:
			_end("draw", "time_limit")
		else:
			_end("player" if diff > 0.0 else "opponent", "time_limit")


func _end(p_winner: String, reason: String) -> void:
	is_over = true
	winner = p_winner
	end_reason = reason
	for p in projectiles:
		_end_projectile(p, p["position"], false)
	_prune_projectiles()
	# 场上存活单位停手
	for side in SIDES:
		var u = get_active_unit(side)
		if u != null and u.is_alive() and u.is_on_field():
			u.current_move_id = ""
			u.action_time_left = 0.0
			set_unit_state(u, "idle", "")
	_emit("battle_ended", {"winner": winner, "reason": reason})


func _emit(type: String, fields: Dictionary) -> void:
	var ev := {"type": type, "time": elapsed}
	ev.merge(fields)
	_events.append(ev)
