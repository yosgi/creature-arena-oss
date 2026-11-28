extends RefCounted

# 战斗个性规则引擎（v7）。契约见 docs/v7_unite_contract.md 第 3 节，字段语义见同文“引擎实现说明”。
# 规则数据来自 config.identity.families[<family>].identities[<identity_key>]（BattleConfig.apply_identity 从
# data/identity/<family>.json 合并）：{counters: {id: {max, decay_seconds, decay_step, keep_on_evolve, keep_on_swap}}, rules: [...]}。
# 规则 = {id, trigger: {on, moves?, require?, interval? / distance? / radius? / min_power?}, chance?, icd?, icd_scope?, effects: [...], decision?, vfx?, sfx?}。
# 由 battle_sim 在 hit / damaged / cast / dash_end / status_applied / enter / evolve / kill / signature_hit / enemy_windup 时调用，
# 每 tick 的 tick() 负责 periodic / moved / ally_low 触发、计数衰减、ICD、临时姿态、位移（击退 / 突进）、转伤与持续区域（sim.zones）。
# 不变量（契约 3.2）：随机只来自 sim.rng、按 tick 推进；个性伤害走伪招式 identity:<family>:<rule>（kind identity），
# 经 compute_damage 与 rules.on_damage（按实际伤害推进抽牌、不推进绝招、不乘 basic_attack_damage_mult）；
# 规则效果执行期间（_depth > 0）不再触发任何规则（无递归）；hit / status_applied / damaged 规则 ICD ≥ limits.min_hit_icd；
# 伙伴的治疗 / 护盾 / 转伤 × support_mult 且单次不超过上限；不改地形、不生成碰撞体。
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

const TIME_EPSILON := 0.000001
const TRIGGERS: Array[String] = ["hit", "cast", "damaged", "dash_end", "status_applied", "ally_low", "periodic", "moved",
	"enter", "evolve", "kill", "signature_hit", "enemy_windup"]
const HIT_TRIGGERS: Array[String] = ["hit", "status_applied", "damaged"]
const MOVE_FILTERS: Array[String] = ["basic", "signature", "partner", "any"]
const REQUIRE_KEYS: Array[String] = ["move_type", "target_status", "target_status_not", "target_status_stacks", "self_status", "self_status_not",
	"counter", "counter_below", "target_hp_below", "target_hp_above", "self_hp_below", "self_hp_above", "distance_min", "distance_max",
	"dash_hit", "target_is_active", "ally_present", "alone", "stance_temp", "ally_hp_below", "self_is_partner"]
const EFFECTS: Array[String] = ["bonus_damage", "chain", "apply_status", "knockback", "self_dash", "blink", "zone", "shield", "heal",
	"counter_add", "counter_set", "counter_consume", "buff", "cooldown", "temp_stance", "redirect", "reflect", "grab"]
const TEMP_FLAGS: Array[String] = ["immobile", "no_attack", "untargetable", "damage_taken_mult", "front_arc_deg"]
# 配置缺少 identity.limits 时的缺省上限（与 data/identity/roles.json 一致）。
const DEFAULT_LIMITS := {
	"min_hit_icd": 0.5, "partner_support_cap": 0.12, "partner_shield_cap": 0.35, "untargetable_max": 1.2, "untargetable_immune": 3.0,
	"temp_stance_max": 3.0, "temp_damage_taken_min": 0.3, "max_zones_per_unit": 3, "zone_radius_max": 180.0, "zone_duration_max": 6.0,
	"zone_interval_min": 0.25, "knockback_max": 160.0, "motion_duration_max": 0.6, "blink_max": 220.0, "self_dash_max": 200.0,
	"chain_count_max": 4, "chain_radius_max": 220.0, "redirect_fraction_max": 0.5, "redirect_duration_max": 4.0,
	"reflect_fraction_max": 0.4, "grab_max": 1.0, "bonus_power_max": 30.0, "heal_pct_max": 0.15, "shield_reduction_max": 0.6,
	"cooldown_reduce_max": 3.0, "ally_low_interval": 0.5, "periodic_interval_min": 0.5, "moved_distance_min": 60.0,
}
# moved 触发：单 tick 位移超过此值视为瞬移 / 入场重置，不计入累计距离。
const TELEPORT_GUARD := 60.0
# 单位之间的贴身间隙（像素，grab / behind_target 落点）。
const CONTACT_GAP := 4.0
# enemy_windup 缺省半径。
const DEFAULT_WINDUP_RADIUS := 200.0
const ALLY_LOW_TIMER := "@ally_low"

var _depth: int = 0              # > 0：规则效果执行中，不再触发规则
var next_zone_id: int = 1        # 进快照（zones_next_id），保证重连后区域 id 一致
var _last_pos: Dictionary = {}   # unit_id -> 上次 tick 结束时的位置（moved 触发，内部；载入快照时重置）


# ---------------------------------------------------------------- 查询

func lim(sim, key: String) -> float:
	return sim.config.identity_limit(key, float(DEFAULT_LIMITS.get(key, 0.0)))


func identity_of(sim, u) -> Dictionary:
	if u == null or u.identity_key == "":
		return {}
	return sim.config.identity_def(u.creature_id, u.identity_key)


func is_running() -> bool:
	return _depth > 0


# 当前临时姿态（含合并后的标志），无则 {}。
func temp_flags(u) -> Dictionary:
	var t: Dictionary = _st(u, "temp")
	return t if float(t.get("t", 0.0)) > TIME_EPSILON else {}


# 正在被击退 / 自身突进位移中（单位 AI 不转向、不移动）。
func is_displaced(u) -> bool:
	return float(_st(u, "motion").get("t", 0.0)) > TIME_EPSILON


func blocks_movement(u) -> bool:
	return bool(temp_flags(u).get("immobile", false)) or is_displaced(u)


func blocks_attack(u) -> bool:
	return bool(temp_flags(u).get("no_attack", false))


# 受伤倍率中的个性部分：临时姿态的 damage_taken_mult（front_arc_deg > 0 时只对正面 ±arc/2 内的攻击方生效，绕侧翼无效）。
func damage_taken_mult(u, attacker) -> float:
	var t := temp_flags(u)
	if t.is_empty() or not t.has("damage_taken_mult"):
		return 1.0
	var arc := float(t.get("front_arc_deg", 0.0))
	if arc > 0.0 and arc < 360.0 and attacker != null:
		var to_a: Vector2 = attacker.position - u.position
		if to_a.length_squared() > 0.0001 and u.facing.length_squared() > 0.0001:
			if rad_to_deg(absf(u.facing.angle_to(to_a))) > arc * 0.5:
				return 1.0
	return float(t["damage_taken_mult"])


func _st(u, key: String) -> Dictionary:
	if u == null:
		return {}
	if not u.identity_state is Dictionary or u.identity_state.is_empty():
		u.identity_state = BattleUnit.empty_identity_state()
	var v: Variant = u.identity_state.get(key)
	if not v is Dictionary:
		v = {}
		u.identity_state[key] = v
	return v


# ---------------------------------------------------------------- 每 tick

func tick(sim, dt: float) -> void:
	for u in sim.all_on_field_units():
		if sim.is_over:
			return
		_tick_unit(sim, u, dt)
	_tick_zones(sim, dt)
	sim._process_faints()


func _tick_unit(sim, u, dt: float) -> void:
	var icd := _st(u, "icd")
	for k in icd.keys():
		var rest: float = float(icd[k]) - dt
		if rest <= TIME_EPSILON:
			icd.erase(k)
		else:
			icd[k] = rest
	var ident := identity_of(sim, u)
	var cdefs: Dictionary = ident.get("counters", {}) if ident.get("counters", {}) is Dictionary else {}
	var counters := _st(u, "counters")
	for cid in counters.keys():
		var c: Dictionary = counters[cid]
		if float(c.get("t", 0.0)) <= 0.0:
			continue
		c["t"] = float(c["t"]) - dt
		if float(c["t"]) <= TIME_EPSILON:
			var cdef: Dictionary = cdefs.get(cid, {}) if cdefs.get(cid, {}) is Dictionary else {}
			if bool(cdef.get("decay_step", false)) and int(c.get("n", 0)) > 1:
				c["n"] = int(c["n"]) - 1
				c["t"] = float(cdef.get("decay_seconds", 0.0))
			else:
				counters.erase(cid)
	var temp := _st(u, "temp")
	if not temp.is_empty():
		temp["t"] = float(temp.get("t", 0.0)) - dt
		if float(temp["t"]) <= TIME_EPSILON:
			u.identity_state["temp"] = {}
	var red := _st(u, "redirect")
	if not red.is_empty():
		red["t"] = float(red.get("t", 0.0)) - dt
		if float(red["t"]) <= TIME_EPSILON:
			u.identity_state["redirect"] = {}
	# moved：先结算上一 tick 的位移（AI 移动 + 分离），再推进强制位移（不计入）
	var last: Vector2 = _last_pos.get(u.id, u.position)
	var step_d: float = u.position.distance_to(last)
	var rules: Array = ident.get("rules", []) if ident.get("rules", []) is Array else []
	if not rules.is_empty() and u.state != "entering" and u.is_alive():
		var moved := _st(u, "moved")
		var timers := _st(u, "timers")
		for r in rules:
			if not r is Dictionary:
				continue
			var rule: Dictionary = r
			var trig: Dictionary = rule.get("trigger", {}) if rule.get("trigger", {}) is Dictionary else {}
			var rid := String(rule.get("id", ""))
			match String(trig.get("on", "")):
				"moved":
					if step_d < TELEPORT_GUARD:
						moved[rid] = float(moved.get(rid, 0.0)) + step_d
					var need := maxf(lim(sim, "moved_distance_min"), float(trig.get("distance", 0.0)))
					if float(moved.get(rid, 0.0)) >= need:
						moved[rid] = 0.0
						_try_rule(sim, u, rule, "moved", {})
				"periodic":
					timers[rid] = float(timers.get(rid, 0.0)) + dt
					var every := maxf(lim(sim, "periodic_interval_min"), float(trig.get("interval", 0.0)))
					if float(timers[rid]) >= every - TIME_EPSILON:
						timers[rid] = float(timers[rid]) - every
						_try_rule(sim, u, rule, "periodic", {})
		if _has_trigger(rules, "ally_low"):
			timers[ALLY_LOW_TIMER] = float(timers.get(ALLY_LOW_TIMER, 0.0)) + dt
			var iv := maxf(0.1, lim(sim, "ally_low_interval"))
			if float(timers[ALLY_LOW_TIMER]) >= iv - TIME_EPSILON:
				timers[ALLY_LOW_TIMER] = float(timers[ALLY_LOW_TIMER]) - iv
				_check_ally_low(sim, u, rules)
	_tick_motion(sim, u, dt)
	_last_pos[u.id] = u.position


func _has_trigger(rules: Array, on: String) -> bool:
	for r in rules:
		if r is Dictionary and String(((r as Dictionary).get("trigger", {}) as Dictionary).get("on", "")) == on:
			return true
	return false


# ally_low：同队其他在场单位中 HP 比例最低者低于 require.ally_hp_below（缺省 0.5）时触发；ctx.ally = 该队友，
# ctx.target = 离该队友最近的可攻击敌人（威胁来源）。
func _check_ally_low(sim, u, rules: Array) -> void:
	for r in rules:
		if not r is Dictionary:
			continue
		var rule: Dictionary = r
		var trig: Dictionary = rule.get("trigger", {}) if rule.get("trigger", {}) is Dictionary else {}
		if String(trig.get("on", "")) != "ally_low":
			continue
		var req: Dictionary = trig.get("require", {}) if trig.get("require", {}) is Dictionary else {}
		var below := float(req.get("ally_hp_below", 0.5))
		var low = null
		for a in sim.allied_on_field_units(u.side):
			if a == u or not a.is_alive() or a.state == "entering":
				continue
			if a.hp_ratio() < below and (low == null or a.hp_ratio() < low.hp_ratio()):
				low = a
		if low == null:
			continue
		_try_rule(sim, u, rule, "ally_low", {"ally": low, "target": _nearest_enemy(sim, low, INF)})


func _tick_motion(sim, u, dt: float) -> void:
	var m := _st(u, "motion")
	if m.is_empty():
		return
	if (u.state == "channeling" and m.get("kind") != "beam_recoil") or not u.is_on_field() or sim.is_held_by_toss(u.id):
		u.identity_state["motion"] = {}
		return
	if String(m.get("kind", "")) == "self_dash" and u.has_status("rooted"):
		u.identity_state["motion"] = {}
		return
	var remaining := float(m.get("t", 0.0))
	var velocity := Vector2(float(m.get("vx", 0.0)), float(m.get("vy", 0.0)))
	var delay := float(m.get("delay", 0.0))
	if delay > 0.0:
		if delay - dt > TIME_EPSILON:
			m["delay"] = delay - dt
			return
		m.erase("delay")
		dt = maxf(0.0, dt - delay)
		_emit_knockback(sim, u, str(m["source_id"]), velocity * remaining, remaining, str(m["kind"]), str(m.get("move_id", "")))
	u.position = sim.arena.clamp_unit(u.position + velocity * minf(dt, remaining), u.radius)
	m["t"] = remaining - dt
	if float(m["t"]) <= TIME_EPSILON:
		u.identity_state["motion"] = {}


# ---------------------------------------------------------------- 区域（sim.zones）

func _tick_zones(sim, dt: float) -> void:
	if sim.zones.is_empty():
		return
	var keep: Array = []
	for z in sim.zones:
		var owner = sim.units.get(String(z["owner"]))
		if owner == null or not owner.is_alive() or not owner.is_on_field():
			_emit_zone_expired(sim, z, "owner_left")
			continue
		if bool(z.get("follow", false)):
			z["position"] = owner.position
		z["tick_left"] = float(z["tick_left"]) - dt
		if float(z["tick_left"]) <= TIME_EPSILON:
			z["tick_left"] = float(z["tick_left"]) + maxf(lim(sim, "zone_interval_min"), float(z["interval"]))
			_pulse(sim, z, owner)
		z["time_left"] = float(z["time_left"]) - dt
		if float(z["time_left"]) <= TIME_EPSILON:
			z["time_left"] = 0.0
			_emit_zone_expired(sim, z, "expired")
			continue
		keep.append(z)
	sim.zones = keep


func _pulse(sim, z: Dictionary, owner) -> void:
	var pos: Vector2 = z["position"]
	var r := float(z["radius"])
	var pid := String(z["move_id"])
	var fp := bool(z.get("partner", false))
	_depth += 1
	if String(z["affects"]) == "ally":
		for a in sim.allied_on_field_units(owner.side):
			if not a.is_alive() or a.state == "entering" or a.position.distance_to(pos) > r + a.radius:
				continue
			if float(z.get("heal_pct", 0.0)) > 0.0:
				_heal(sim, owner, a, float(z["heal_pct"]), pid, fp, true)
			if String(z.get("status", "")) != "":
				sim.apply_status(a, String(z["status"]), float(z.get("status_duration", 0.0)), owner.id, pid)
	else:
		for e in sim.targetable_enemies(owner.side):
			if e.position.distance_to(pos) > r + e.radius:
				continue
			if float(z.get("power", 0.0)) > 0.0:
				deal_damage(sim, owner, e, pid, float(z["power"]), String(z.get("type", "")), fp, true)
			if float(z.get("dot_pct", 0.0)) > 0.0 and e.is_targetable():
				deal_fixed(sim, owner, e, pid, maxi(1, int(round(float(e.max_hp) * float(z["dot_pct"])))), fp, true)
			if String(z.get("status", "")) != "" and e.is_alive():
				sim.apply_status(e, String(z["status"]), float(z.get("status_duration", 0.0)), owner.id, pid)
	_depth -= 1


func _emit_zone_expired(sim, z: Dictionary, reason: String) -> void:
	sim.emit_event("zone_expired", {"zone_id": String(z["id"]), "def_id": String(z["def_id"]), "unit_id": String(z["owner"]),
		"side": String(z["side"]), "position": z["position"], "reason": reason})


func expire_zones_of(sim, unit_id: String, reason: String) -> void:
	if sim.zones.is_empty():
		return
	var keep: Array = []
	for z in sim.zones:
		if String(z["owner"]) == unit_id:
			_emit_zone_expired(sim, z, reason)
		else:
			keep.append(z)
	sim.zones = keep


# 快照用的区域列表（只含 JSON 基础类型与 Vector2）。
func zones_view(sim) -> Array:
	var out: Array = []
	for z in sim.zones:
		out.append((z as Dictionary).duplicate(true))
	return out


func load_zones(sim, arr: Variant, next_id: int) -> void:
	sim.zones = []
	if arr is Array:
		for item in arr:
			if not item is Dictionary:
				continue
			var d: Dictionary = item
			sim.zones.append({
				"id": String(d.get("id", "")), "def_id": String(d.get("def_id", "")), "owner": String(d.get("owner", "")),
				"side": String(d.get("side", "")), "position": sim._vec(d.get("position")), "radius": float(d.get("radius", 0.0)),
				"time_left": float(d.get("time_left", 0.0)), "interval": float(d.get("interval", 0.5)), "tick_left": float(d.get("tick_left", 0.0)),
				"affects": String(d.get("affects", "enemy")), "vfx": String(d.get("vfx", "")), "follow": bool(d.get("follow", false)),
				"power": float(d.get("power", 0.0)), "type": String(d.get("type", "")), "dot_pct": float(d.get("dot_pct", 0.0)),
				"status": String(d.get("status", "")), "status_duration": float(d.get("status_duration", 0.0)),
				"heal_pct": float(d.get("heal_pct", 0.0)), "move_id": String(d.get("move_id", "")), "rule_id": String(d.get("rule_id", "")),
				"partner": bool(d.get("partner", false)),
			})
	next_zone_id = maxi(1, next_id)
	for z in sim.zones:
		var n := int(String(z["id"]).trim_prefix("zone_"))
		next_zone_id = maxi(next_zone_id, n + 1)


# 载入快照后：moved 的位置基准重置为当前位置。
func reset_positions(sim) -> void:
	_last_pos = {}
	for uid in sim.units:
		_last_pos[uid] = sim.units[uid].position


# 快照里 identity_state 的规范化（JSON 往返后整数变 float）。
static func normalize_state(v: Variant) -> Dictionary:
	var out := BattleUnit.empty_identity_state()
	if not v is Dictionary:
		return out
	var d: Dictionary = v
	for key in out:
		if d.get(key) is Dictionary:
			out[key] = (d[key] as Dictionary).duplicate(true)
	if d.get("sketch") is Dictionary:
		var move: Variant = d["sketch"].get("move")
		if move is String and not move.is_empty():
			out["sketch"] = {"move": move}
	if d.get("appearance") is Dictionary and d["appearance"].get("sprite") is String:
		out["appearance"] = d["appearance"].duplicate()

	var counters: Dictionary = out["counters"]
	for cid in counters.keys():
		var c: Variant = counters[cid]
		if not c is Dictionary:
			counters.erase(cid)
			continue
		counters[cid] = {"n": int((c as Dictionary).get("n", 0)), "t": float((c as Dictionary).get("t", 0.0))}
	return out


# ---------------------------------------------------------------- 触发入口（battle_sim / unit_ai 调用）

# 本单位招式对敌造成伤害后（amount > 0；伪招式伤害不触发）。
func on_hit(sim, attacker, target, move_id: String, amount: int) -> void:
	if attacker == null or amount <= 0 or _is_identity_move(sim, move_id):
		return
	fire(sim, attacker, "hit", {"target": target, "move_id": move_id, "amount": amount})


# 受到敌方招式伤害后（ctx.target = 攻击方）。
func on_damaged(sim, target, attacker, move_id: String, amount: int) -> void:
	if target == null or amount <= 0 or _is_identity_move(sim, move_id):
		return
	fire(sim, target, "damaged", {"target": attacker, "move_id": move_id, "amount": amount})


func on_kill(sim, attacker, target, move_id: String) -> void:
	if attacker == null or _is_identity_move(sim, move_id):
		return
	fire(sim, attacker, "kill", {"target": target, "move_id": move_id})


# 招式结算时（resolve_attack 开始 / 突进开始 / 绝招结算开始）。
func on_cast(sim, u, move_id: String) -> void:
	var t = sim.units.get(u.target_id)
	if t != null and (sim.same_team(t.side, u.side) or not t.is_alive()):
		t = null
	fire(sim, u, "cast", {"target": t, "move_id": move_id})


func on_dash_end(sim, u, target, move_id: String, hit: bool) -> void:
	fire(sim, u, "dash_end", {"target": target, "move_id": move_id, "dash_hit": hit})


# source 给敌方 target 施加了状态（规则自身施加的状态不触发）。
func on_status_applied(sim, source, target, status_id: String, move_id: String) -> void:
	if source == null or target == null or sim.same_team(source.side, target.side):
		return
	fire(sim, source, "status_applied", {"target": target, "move_id": move_id, "status": status_id})


func on_enter(sim, u) -> void:
	_last_pos[u.id] = u.position
	fire(sim, u, "enter", {})


func on_signature_hit(sim, u, target, move_id: String) -> void:
	fire(sim, u, "signature_hit", {"target": target, "move_id": move_id})


# u 开始前摇（普通招式 / 辅助技 / 伙伴技 / 绝招预警）：通知半径内带 enemy_windup 规则的敌方单位。
func on_windup(sim, u, move_id: String) -> void:
	if _depth > 0:
		return
	var power := float(sim.config.move(move_id).get("power", 0.0))
	for e in sim.enemy_on_field_units(u.side):
		if not e.is_alive() or e.state == "entering":
			continue
		var ident := identity_of(sim, e)
		if ident.is_empty():
			continue
		for r in (ident.get("rules", []) if ident.get("rules", []) is Array else []):
			if not r is Dictionary:
				continue
			var trig: Dictionary = (r as Dictionary).get("trigger", {}) if (r as Dictionary).get("trigger", {}) is Dictionary else {}
			if String(trig.get("on", "")) != "enemy_windup":
				continue
			if power < float(trig.get("min_power", 0.0)):
				continue
			if e.position.distance_to(u.position) > float(trig.get("radius", DEFAULT_WINDUP_RADIUS)) + u.radius + e.radius:
				continue
			_try_rule(sim, e, r, "enemy_windup", {"target": u, "move_id": move_id})


# 进化后（apply_stage 之后）：counters 按旧定义的 keep_on_evolve 保留或清零，临时姿态 / 计时 / 位移清除，ICD 保留；然后触发 evolve。
func on_evolve(sim, u, prev_family: String, prev_key: String) -> void:
	var old_def: Dictionary = sim.config.identity_def(prev_family, prev_key)
	_filter_counters(u, old_def, "keep_on_evolve")
	u.identity_state["temp"] = {}
	u.identity_state["timers"] = {}
	u.identity_state["moved"] = {}
	u.identity_state["move_followup"] = {}
	fire(sim, u, "evolve", {})


# 离场（reason：swap = 换下 / 伙伴退场，faint = 倒地）：counters 按 keep_on_swap 保留（倒地全清），
# 临时姿态 / 位移 / 转伤 / 计时清除，本单位的区域结束（zone_expired reason owner_left）。
func on_leave(sim, u, reason: String) -> void:
	if reason == "faint":
		u.identity_state["counters"] = {}
		u.identity_state["icd"] = {}
	else:
		_filter_counters(u, identity_of(sim, u), "keep_on_swap")
	for k in ["temp", "motion", "redirect", "timers", "moved", "move_followup"]:
		u.identity_state[k] = {}
	u.identity_state.erase("sketch")
	expire_zones_of(sim, u.id, "owner_left")
	_last_pos.erase(u.id)


func _filter_counters(u, def: Dictionary, flag: String) -> void:
	var cdefs: Dictionary = def.get("counters", {}) if def.get("counters", {}) is Dictionary else {}
	var counters := _st(u, "counters")
	for cid in counters.keys():
		var cdef: Dictionary = cdefs.get(cid, {}) if cdefs.get(cid, {}) is Dictionary else {}
		if not bool(cdef.get(flag, false)):
			counters.erase(cid)


func _is_identity_move(sim, move_id: String) -> bool:
	return move_id != "" and String(sim.config.move(move_id).get("kind", "")) == "identity"


# ---------------------------------------------------------------- 规则匹配与执行

func fire(sim, u, trigger: String, ctx: Dictionary) -> void:
	if _depth > 0 or u == null or sim.is_over or not u.is_alive() or not u.is_on_field():
		return
	var ident := identity_of(sim, u)
	if ident.is_empty():
		return
	for r in (ident.get("rules", []) if ident.get("rules", []) is Array else []):
		if not r is Dictionary:
			continue
		var trig: Dictionary = (r as Dictionary).get("trigger", {}) if (r as Dictionary).get("trigger", {}) is Dictionary else {}
		if String(trig.get("on", "")) != trigger:
			continue
		_try_rule(sim, u, r, trigger, ctx)
		if sim.is_over or not u.is_alive():
			return


func _try_rule(sim, u, rule: Dictionary, trigger: String, ctx: Dictionary) -> bool:
	if _depth > 0 or sim.is_over or sim.training_actions_disabled(u):
		return false
	var trig: Dictionary = rule.get("trigger", {}) if rule.get("trigger", {}) is Dictionary else {}
	var filter_owner = ctx.get("target") if trigger == "enemy_windup" else u
	if ctx.has("move_id") and not moves_match(sim, filter_owner, trig.get("moves", null), String(ctx["move_id"])):
		return false
	# status_applied 可选 trigger.statuses：只对列出的状态 id 触发
	if trigger == "status_applied" and trig.get("statuses") is Array and not (trig["statuses"] as Array).is_empty():
		if not (trig["statuses"] as Array).has(String(ctx.get("status", ""))):
			return false
	var req: Dictionary = trig.get("require", {}) if trig.get("require", {}) is Dictionary else {}
	if not requires_ok(sim, u, req, ctx):
		return false
	var rid := String(rule.get("id", ""))
	var target = ctx.get("target")
	var icd_key := rid
	if String(rule.get("icd_scope", "self")) == "target" and target != null:
		icd_key = "%s|%s" % [rid, String(target.id)]
	var icd := _st(u, "icd")
	if float(icd.get(icd_key, 0.0)) > TIME_EPSILON:
		return false
	var chance := float(rule.get("chance", 1.0))
	if chance <= 0.0:
		return false
	if chance < 1.0 and sim.rng.randf() >= chance:
		return false
	var secs := float(rule.get("icd", 0.0))
	if HIT_TRIGGERS.has(trigger):
		secs = maxf(secs, lim(sim, "min_hit_icd"))
	if secs > TIME_EPSILON:
		icd[icd_key] = secs
	var pid: String = sim.config.identity_move_id(u.creature_id, rid)
	var out := {"to": null, "target_id": String(target.id) if target != null else "", "hops": []}
	var names: Array = []
	_depth += 1
	var effects: Array = rule.get("effects", []) if rule.get("effects", []) is Array else []
	var max_n := int(lim(sim, "max_effects_per_rule")) if lim(sim, "max_effects_per_rule") > 0.0 else effects.size()
	for i in mini(effects.size(), max_n):
		if not effects[i] is Dictionary:
			continue
		var ef: Dictionary = effects[i]
		names.append(String(ef.get("do", "")))
		_run_effect(sim, u, rule, ef, ctx, pid, out)
		if sim.is_over:
			break
	_depth -= 1
	var ev := {
		"unit_id": u.id, "side": u.side, "family": u.creature_id, "form": u.form_id, "identity_key": u.identity_key,
		"rule_id": rid, "trigger": trigger, "effects": names, "target_id": String(out["target_id"]), "position": u.position,
		"vfx": String(rule.get("vfx", u.identity_vfx)), "sfx": String(rule.get("sfx", u.identity_sfx)), "move_id": pid,
	}
	if out["to"] != null:
		ev["to"] = out["to"]
	if not (out["hops"] as Array).is_empty():
		ev["hops"] = out["hops"]
	if out.has("cooldown_reduced"):
		ev["cooldown_reduced"] = out["cooldown_reduced"]
	if rule.has("decision"):
		ev["decision"] = String(rule["decision"])
	sim.emit_event("identity_proc", ev)
	return true


# trigger.moves：缺省 / null = any；字符串或数组，元素为 basic（两小技能）/ signature / partner / any 或具体 id（可写 base_id）。
func moves_match(sim, owner, filter: Variant, move_id: String) -> bool:
	if filter == null:
		return true
	var items: Array = filter if filter is Array else [filter]
	if items.is_empty():
		return true
	var base: String = sim.config.base_move_id(move_id)
	for it in items:
		var f := String(it)
		match f:
			"any":
				return true
			"basic":
				if owner != null and owner.move_ids.has(move_id):
					return true
			"signature":
				if String(sim.config.move(move_id).get("kind", "")) == "signature" or (owner != null and owner.signature_move_id == move_id):
					return true
			"partner":
				if owner != null and owner.partner_skill_id == move_id and move_id != "":
					return true
			_:
				if f == move_id or f == base:
					return true
	return false


# require 条件全部满足才触发；未知键视为不满足（校验器会报）。距离为两单位边缘距离。
func requires_ok(sim, u, req: Dictionary, ctx: Dictionary) -> bool:
	var t = ctx.get("target")
	for k in req:
		var v: Variant = req[k]
		match String(k):
			"move_type":
				var move: Dictionary = sim.config.move(String(ctx.get("move_id", "")))
				if String(move.get("type", "")) != String(v):
					return false
			"target_status":
				if t == null or not t.has_status(String(v)):
					return false
			"target_status_not":
				if t == null or t.has_status(String(v)):
					return false
			"target_status_stacks":
				var d: Dictionary = v if v is Dictionary else {}
				if t == null or t.stacks_of(String(d.get("status", ""))) < int(d.get("min", 1)):
					return false
			"self_status":
				if not u.has_status(String(v)):
					return false
			"self_status_not":
				if u.has_status(String(v)):
					return false
			"counter":
				var c: Dictionary = v if v is Dictionary else {}
				if u.counter(String(c.get("id", ""))) < int(c.get("min", 1)):
					return false
			"counter_below":
				var c2: Dictionary = v if v is Dictionary else {}
				if u.counter(String(c2.get("id", ""))) >= int(c2.get("max", 1)):
					return false
			"target_hp_below":
				if t == null or t.hp_ratio() >= float(v):
					return false
			"target_hp_above":
				if t == null or t.hp_ratio() <= float(v):
					return false
			"self_hp_below":
				if u.hp_ratio() >= float(v):
					return false
			"self_hp_above":
				if u.hp_ratio() <= float(v):
					return false
			"distance_min":
				if t == null or u.position.distance_to(t.position) - u.radius - t.radius < float(v):
					return false
			"distance_max":
				if t == null or u.position.distance_to(t.position) - u.radius - t.radius > float(v):
					return false
			"dash_hit":
				if bool(ctx.get("dash_hit", false)) != bool(v):
					return false
			"target_is_active":
				var act: bool = t != null and String(sim.active.get(t.side, "")) == t.id
				if act != bool(v):
					return false
			"ally_present", "alone":
				var has_ally := false
				for a in sim.allied_on_field_units(u.side):
					if a != u and a.is_alive():
						has_ally = true
				var want: bool = bool(v) if String(k) == "ally_present" else not bool(v)
				if has_ally != want:
					return false
			"stance_temp":
				if u.temp_stance() != String(v):
					return false
			"ally_hp_below":
				var al = ctx.get("ally")
				if al == null or al.hp_ratio() >= float(v):
					return false
			"self_is_partner":
				if bool(u.is_partner) != bool(v):
					return false
			_:
				return false
	return true


# ---------------------------------------------------------------- 效果

func _run_effect(sim, u, rule: Dictionary, ef: Dictionary, ctx: Dictionary, pid: String, out: Dictionary) -> void:
	var fp: bool = u.is_partner
	match String(ef.get("do", "")):
		"bonus_damage":
			var power := minf(float(ef.get("power", 0.0)), lim(sim, "bonus_power_max"))
			var t = _ctx_target(sim, u, ctx)
			if String(ef.get("to", "target")) == "area":
				var center: Vector2 = u.position if (t == null or String(ef.get("at", "target")) == "self") else t.position
				var r := minf(float(ef.get("radius", 60.0)), lim(sim, "zone_radius_max"))
				for e in sim.targetable_enemies(u.side):
					if e.position.distance_to(center) <= r + e.radius:
						deal_damage(sim, u, e, pid, power, String(ef.get("type", "")), fp)
				out["to"] = center
			elif t != null:
				deal_damage(sim, u, t, pid, power, String(ef.get("type", "")), fp)
				out["target_id"] = t.id
		"chain":
			_chain(sim, u, ef, ctx, pid, fp, out)
		"apply_status":
			var sid := String(ef.get("status", ""))
			if sim.config.status_def(sid).is_empty():
				return
			var dur := float(ef.get("duration", 0.0))
			for o in _status_targets(sim, u, ef, ctx):
				sim.apply_status(o, sid, dur, u.id, pid)
		"knockback":
			var t2 = _ctx_target(sim, u, ctx)
			if t2 != null:
				var dir: Vector2 = t2.position - u.position
				dir = dir.normalized() if dir.length_squared() > 0.0001 else u.facing
				push(sim, t2, u, dir, minf(float(ef.get("distance", 0.0)), lim(sim, "knockback_max")), float(ef.get("duration", 0.2)), "knockback")
				out["target_id"] = t2.id
		"self_dash":
			_self_dash(sim, u, ef, ctx, out)
		"blink":
			_blink(sim, u, ef, ctx, out)
		"zone":
			_spawn_zone(sim, u, rule, ef, ctx, pid, fp, out)
		"shield":
			var tgt = _friendly_target(sim, u, String(ef.get("to", "self")), ctx)
			if tgt != null:
				var redu := minf(float(ef.get("reduction", 0.0)), lim(sim, "shield_reduction_max"))
				if tgt != u and fp:
					redu = minf(redu * sim.partner_mult("support_mult"), lim(sim, "partner_shield_cap"))
				if redu > 0.0:
					sim.apply_shield(tgt, maxf(0.1, float(ef.get("duration", 1.0))), redu)
		"heal":
			var tgt2 = _friendly_target(sim, u, String(ef.get("to", "self")), ctx)
			if tgt2 != null:
				_heal(sim, u, tgt2, minf(float(ef.get("pct", 0.0)), lim(sim, "heal_pct_max")), pid, fp and tgt2 != u)
		"counter_add":
			counter_change(sim, u, String(ef.get("id", "")), int(ef.get("n", 1)), false)
		"counter_set":
			counter_change(sim, u, String(ef.get("id", "")), int(ef.get("n", 0)), true)
		"counter_consume":
			var cid := String(ef.get("id", ""))
			var have: int = u.counter(cid)
			var take: int = have if int(ef.get("n", 0)) <= 0 else mini(have, int(ef.get("n", 0)))
			if take <= 0:
				return
			counter_change(sim, u, cid, have - take, true)
			var per := float(ef.get("per_stack_power", 0.0))
			var t3 = _ctx_target(sim, u, ctx)
			if per > 0.0 and t3 != null:
				deal_damage(sim, u, t3, pid, minf(per * float(take), lim(sim, "bonus_power_max")), String(ef.get("type", "")), fp)
				out["target_id"] = t3.id
		"buff":
			var bs := String(ef.get("status", ""))
			if not sim.config.status_def(bs).is_empty():
				sim.apply_status(u, bs, float(ef.get("duration", 0.0)), u.id, pid)
		"cooldown":
			out["cooldown_reduced"] = float(out.get("cooldown_reduced", 0.0)) + _cooldown(sim, u, ef)
		"temp_stance":
			_temp_stance(sim, u, ef, pid)
		"redirect":
			u.identity_state["redirect"] = {
				"fraction": clampf(float(ef.get("fraction", 0.0)), 0.0, lim(sim, "redirect_fraction_max")),
				"t": clampf(float(ef.get("duration", 0.0)), 0.0, lim(sim, "redirect_duration_max")),
				"radius": maxf(0.0, float(ef.get("radius", 120.0))),
			}
		"reflect":
			var src = ctx.get("target")
			var amt := int(ctx.get("amount", 0))
			if src != null and amt > 0:
				var back := int(round(float(amt) * clampf(float(ef.get("fraction", 0.0)), 0.0, lim(sim, "reflect_fraction_max"))))
				if back >= 1:
					deal_fixed(sim, u, src, pid, back, fp)
					out["target_id"] = src.id
		"grab":
			var t4 = _ctx_target(sim, u, ctx)
			if t4 != null and t4.is_targetable():
				var dur2 := clampf(float(ef.get("duration", 0.5)), 0.1, lim(sim, "grab_max"))
				if sim.apply_status(t4, "stun", dur2, u.id, pid) and t4.state != "channeling":
					var d2: Vector2 = t4.position - u.position
					d2 = d2.normalized() if d2.length_squared() > 0.0001 else u.facing
					var from: Vector2 = t4.position
					t4.position = sim.arena.clamp_unit(u.position + d2 * (u.radius + t4.radius + CONTACT_GAP), t4.radius)
					t4.identity_state["motion"] = {}
					sim.emit_event("knockback", {"unit_id": t4.id, "side": t4.side, "source_id": u.id, "from": from, "to": t4.position,
						"distance": from.distance_to(t4.position), "duration": 0.0, "kind": "grab"})
				out["target_id"] = t4.id


# 效果的敌方目标：ctx.target → 本单位当前目标（敌方）→ 最近的可攻击敌人。
func _ctx_target(sim, u, ctx: Dictionary):
	var t = ctx.get("target")
	if t != null and t.is_alive() and not sim.same_team(t.side, u.side):
		return t
	var cur = sim.units.get(u.target_id)
	if cur != null and not sim.same_team(cur.side, u.side) and cur.is_targetable():
		return cur
	return _nearest_enemy(sim, u, INF)


func _nearest_enemy(sim, u, reach: float):
	var best = null
	var bd := INF
	for e in sim.targetable_enemies(u.side):
		var d: float = u.position.distance_to(e.position)
		if d <= reach and d < bd:
			bd = d
			best = e
	return best


# 友方目标：self / ally（ctx.ally，否则最近的其他同队在场单位）/ active_ally（本席位主战）/ lowest_ally（同队 HP 比例最低，含自己）。
func _friendly_target(sim, u, to: String, ctx: Dictionary):
	match to:
		"self":
			return u
		"active_ally":
			var a = sim.get_active_unit(u.side)
			return a if a != null and a.is_alive() and a.is_on_field() else null
		"ally":
			var al = ctx.get("ally")
			if al != null and al.is_alive() and al.is_on_field():
				return al
			var best = null
			for o in sim.allied_on_field_units(u.side):
				if o == u or not o.is_alive():
					continue
				if best == null or u.position.distance_to(o.position) < u.position.distance_to(best.position):
					best = o
			return best
		"lowest_ally":
			var low = u
			for o in sim.allied_on_field_units(u.side):
				if o.is_alive() and o.state != "entering" and o.hp_ratio() < low.hp_ratio():
					low = o
			return low
	return null


func _status_targets(sim, u, ef: Dictionary, ctx: Dictionary) -> Array:
	var out: Array = []
	var to := String(ef.get("to", "target"))
	match to:
		"target":
			var t = _ctx_target(sim, u, ctx)
			if t != null and t.is_targetable():
				out.append(t)
		"self", "ally", "active_ally", "lowest_ally":
			var f = _friendly_target(sim, u, to, ctx)
			if f != null:
				out.append(f)
		"area_enemy", "area_ally":
			var r := minf(float(ef.get("radius", 80.0)), lim(sim, "zone_radius_max"))
			var pool: Array = sim.targetable_enemies(u.side) if to == "area_enemy" else sim.allied_on_field_units(u.side)
			for o in pool:
				if o.is_alive() and o.state != "entering" and (o == u or u.position.distance_to(o.position) <= r + o.radius):
					out.append(o)
	return out


func _chain(sim, u, ef: Dictionary, ctx: Dictionary, pid: String, fp: bool, out: Dictionary) -> void:
	var t = _ctx_target(sim, u, ctx)
	if t == null:
		return
	var count := mini(int(ef.get("count", 1)), int(lim(sim, "chain_count_max")))
	var radius := minf(float(ef.get("radius", 120.0)), lim(sim, "chain_radius_max"))
	var falloff := clampf(float(ef.get("falloff", 1.0)), 0.0, 1.0)
	var power := minf(float(ef.get("power", 0.0)), lim(sim, "bonus_power_max"))
	var visited := {t.id: true}
	var cur: Vector2 = t.position
	var hops: Array = out["hops"]
	for i in count:
		var best_unit = null
		var best_barrel := {}
		var bd := INF
		for e in sim.targetable_enemies(u.side):
			if visited.has(e.id):
				continue
			var d: float = cur.distance_to(e.position) - e.radius
			if d <= radius and d < bd:
				bd = d
				best_unit = e
				best_barrel = {}
		for b in sim.barrels:
			if String(b["state"]) != "landed" or visited.has(String(b["id"])):
				continue
			var d2: float = cur.distance_to(b["position"]) - sim.barrel_radius()
			if d2 <= radius and d2 < bd:
				bd = d2
				best_unit = null
				best_barrel = b
		var p := power * pow(falloff, float(i))
		if best_unit != null:
			visited[best_unit.id] = true
			hops.append({"id": best_unit.id, "position": best_unit.position})
			cur = best_unit.position
			deal_damage(sim, u, best_unit, pid, p, String(ef.get("type", "")), fp)
		elif not best_barrel.is_empty():
			visited[String(best_barrel["id"])] = true
			hops.append({"id": String(best_barrel["id"]), "position": best_barrel["position"]})
			cur = best_barrel["position"]
			var def: float = maxf(0.01, float(sim.config.section("barrels").get("defense", 10.0)))
			var pm: float = sim.partner_mult("attack_mult") if fp else 1.0
			var amount := maxi(sim.config.get_int("damage", "min", 1), int(round(p * sim.effective_attack(u) * pm / def)))
			if p > 0.0:
				sim.damage_barrel(best_barrel, amount, u)
		else:
			break


# 强制位移（击退 / 自身突进）：沿 dir 推 distance 像素，duration 秒内匀速完成（≤ motion_duration_max；0 = 瞬间），
# 每 tick 夹在边界内。施放绝招中（channeling）的单位不受击退。目标正在突进时取消突进（不结算）。发 knockback 事件。
func push(sim, target, source, dir: Vector2, distance: float, duration: float, kind: String, delay: float = 0.0, move_id := "") -> void:
	if target == null or distance <= 0.0 or not target.is_on_field() or not target.is_alive():
		return
	if target.state == "channeling" and kind != "beam_recoil":
		return
	var dur := clampf(duration, 0.0, lim(sim, "motion_duration_max"))
	var offset := dir * distance
	var source_id: String = source.id if source != null else ""
	sim.cancel_dash(target)
	if dur > TIME_EPSILON:
		var velocity := offset / dur
		var motion := {"vx": velocity.x, "vy": velocity.y, "t": dur, "kind": kind}
		if delay > 0.0:
			motion["delay"] = delay
			motion["source_id"] = source_id
			if not move_id.is_empty():
				motion["move_id"] = move_id
		target.identity_state["motion"] = motion
		if delay > 0.0:
			return
	var destination := _emit_knockback(sim, target, source_id, offset, dur, kind, move_id)
	if dur <= TIME_EPSILON:
		target.position = destination
		target.identity_state["motion"] = {}


func _emit_knockback(sim, target, source_id: String, offset: Vector2, duration: float, kind: String, move_id := "") -> Vector2:
	var from: Vector2 = target.position
	var to: Vector2 = sim.arena.clamp_unit(from + offset, target.radius)
	var event := {"unit_id": target.id, "side": target.side, "source_id": source_id,
		"from": from, "to": to, "distance": from.distance_to(to), "duration": duration, "kind": kind}
	if not move_id.is_empty():
		event["move_id"] = move_id
	sim.emit_event("knockback", event)
	return to


# 自身位移（self_dash / blink）不能绕过控制：睡眠 / 眩晕 / 麻痹短停中、或有效速度为 0（被定身）时不生效。
func can_self_move(sim, u) -> bool:
	return not sim.is_incapacitated(u) and sim.effective_speed(u) > 0.01 and u.state != "channeling"


func _self_dash(sim, u, ef: Dictionary, ctx: Dictionary, out: Dictionary) -> void:
	if not can_self_move(sim, u):
		return
	var t = _ctx_target(sim, u, ctx)
	var dist := minf(float(ef.get("distance", 0.0)), lim(sim, "self_dash_max"))
	var to_t: Vector2 = (t.position - u.position) if t != null else u.facing
	var fwd: Vector2 = to_t.normalized() if to_t.length_squared() > 0.0001 else u.facing
	var dir := fwd
	match String(ef.get("dir", "toward")):
		"away":
			dir = -fwd
		"strafe":
			dir = _side_dir(sim, u, fwd, dist)
		"behind_target":
			if t == null:
				return
			var dest: Vector2 = t.position + fwd * (t.radius + u.radius + CONTACT_GAP)
			dist = minf(u.position.distance_to(dest), lim(sim, "self_dash_max"))
			var dv: Vector2 = dest - u.position
			dir = dv.normalized() if dv.length_squared() > 0.0001 else fwd
		_:
			if t != null:
				dist = minf(dist, maxf(0.0, u.position.distance_to(t.position) - u.radius - t.radius - CONTACT_GAP))
	push(sim, u, u, dir, dist, float(ef.get("duration", 0.25)), "self_dash")
	out["to"] = sim.arena.clamp_unit(u.position + dir * dist, u.radius)


# 侧移方向：与 fwd 垂直，选落点离墙更远的一侧；两侧相同时交替（identity_state.temp 之外单独记 strafe_sign）。
func _side_dir(sim, u, fwd: Vector2, dist: float) -> Vector2:
	var perp := Vector2(-fwd.y, fwd.x)
	var sign := float(_st(u, "timers").get("@strafe_sign", 1.0))
	var a: Vector2 = u.position + perp * sign * dist
	var b: Vector2 = u.position - perp * sign * dist
	var ca: Vector2 = sim.arena.clamp_unit(a, u.radius)
	var cb: Vector2 = sim.arena.clamp_unit(b, u.radius)
	var la: float = ca.distance_to(u.position)
	var lb: float = cb.distance_to(u.position)
	var pick := sign
	if lb > la + 1.0:
		pick = -sign
	_st(u, "timers")["@strafe_sign"] = -pick
	return perp * pick


func _blink(sim, u, ef: Dictionary, ctx: Dictionary, out: Dictionary) -> void:
	if not can_self_move(sim, u):
		return
	var t = _ctx_target(sim, u, ctx)
	var dist := minf(float(ef.get("distance", 0.0)), lim(sim, "blink_max"))
	var mode := String(ef.get("to", "away"))
	var from: Vector2 = u.position
	var dest: Vector2 = from
	var fwd: Vector2 = (t.position - from).normalized() if t != null and t.position.distance_squared_to(from) > 0.0001 else u.facing
	match mode:
		"away":
			dest = from - fwd * dist
		"flank":
			if t == null:
				return
			var perp: Vector2 = _side_dir(sim, u, fwd, dist)
			dest = t.position + perp * maxf(dist, t.radius + u.radius + CONTACT_GAP)
		"behind_target":
			if t == null:
				return
			dest = t.position + fwd * (t.radius + u.radius + CONTACT_GAP)
			if from.distance_to(dest) > lim(sim, "blink_max"):
				return
		"line_of_fire":
			if t == null:
				return
			dest = _line_of_fire_point(sim, u, t, dist)
		_:
			return
	out["to"] = blink_to(sim, u, dest, mode)


func blink_to(sim, u, point: Vector2, mode: String) -> Vector2:
	var from: Vector2 = u.position
	var dest: Vector2 = sim.arena.clamp_unit(point, u.radius)
	if from.distance_to(dest) > lim(sim, "blink_max") + 0.5:
		dest = from + (dest - from).normalized() * lim(sim, "blink_max")
	sim.cancel_dash(u)
	u.position = dest
	u.identity_state["motion"] = {}
	_last_pos[u.id] = dest
	sim.emit_event("blink", {"unit_id": u.id, "side": u.side, "from": from, "to": dest, "mode": mode})
	return dest


# 射线落点：以自己为圆心 dist 半径上 12 个候选点，选到目标无其他敌方身体遮挡、且边缘距离最接近 preferred_range 的点。
func _line_of_fire_point(sim, u, t, dist: float) -> Vector2:
	var best: Vector2 = u.position
	var best_cost := INF
	for i in 12:
		var p: Vector2 = sim.arena.clamp_unit(u.position + Vector2.RIGHT.rotated(TAU * float(i) / 12.0) * dist, u.radius)
		var cost: float = absf(p.distance_to(t.position) - t.radius - u.radius - u.preferred_range)
		if line_blocked(sim, u, p, t):
			cost += 1000.0
		if cost < best_cost:
			best_cost = cost
			best = p
	return best


# from → target 的线段是否穿过其他敌方单位身体（target 以外）。共享给 role_tactics。
static func line_blocked(sim, u, from: Vector2, target) -> bool:
	var seg: Vector2 = target.position - from
	var len2 := seg.length_squared()
	if len2 < 0.0001:
		return false
	for e in sim.enemy_on_field_units(u.side):
		if e == target or not e.is_alive():
			continue
		var s := clampf((e.position - from).dot(seg) / len2, 0.0, 1.0)
		if (from + seg * s).distance_to(e.position) < e.radius + 4.0:
			return true
	return false


func _spawn_zone(sim, u, rule: Dictionary, ef: Dictionary, ctx: Dictionary, pid: String, fp: bool, out: Dictionary) -> void:
	var at := String(ef.get("at", "target"))
	var pos: Vector2 = u.position
	var follow := false
	match at:
		"target":
			var t = _ctx_target(sim, u, ctx)
			if t != null:
				pos = t.position
		"self":
			follow = true
		_:
			pass   # trail：落在自身当前位置，不跟随
	var affects := "ally" if String(ef.get("affects", "enemy")) == "ally" else "enemy"
	var cap := maxi(1, int(lim(sim, "max_zones_per_unit")))
	var mine: Array = []
	for z in sim.zones:
		if String(z["owner"]) == u.id:
			mine.append(z)
	while mine.size() >= cap:
		var old: Dictionary = mine.pop_front()
		sim.zones.erase(old)
		_emit_zone_expired(sim, old, "replaced")
	var zid := "zone_%d" % next_zone_id
	next_zone_id += 1
	var z := {
		"id": zid, "def_id": String(ef.get("id", rule.get("id", ""))), "owner": u.id, "side": u.side, "position": pos,
		"radius": clampf(float(ef.get("radius", 60.0)), 8.0, lim(sim, "zone_radius_max")),
		"time_left": clampf(float(ef.get("duration", 2.0)), 0.1, lim(sim, "zone_duration_max")),
		"interval": maxf(lim(sim, "zone_interval_min"), float(ef.get("interval", 0.5))), "tick_left": 0.0,
		"affects": affects, "vfx": String(ef.get("vfx", rule.get("vfx", u.identity_vfx))), "follow": follow,
		"power": minf(float(ef.get("power", 0.0)), lim(sim, "bonus_power_max")), "type": String(ef.get("type", "")),
		"dot_pct": clampf(float(ef.get("dot_pct", 0.0)), 0.0, 0.1), "status": String(ef.get("status", "")),
		"status_duration": float(ef.get("status_duration", 0.0)), "heal_pct": clampf(float(ef.get("heal_pct", 0.0)), 0.0, lim(sim, "heal_pct_max")),
		"move_id": pid, "rule_id": String(rule.get("id", "")), "partner": fp,
	}
	sim.zones.append(z)
	out["to"] = pos
	sim.emit_event("zone_spawned", {"zone_id": zid, "def_id": String(z["def_id"]), "unit_id": u.id, "side": u.side, "position": pos,
		"radius": float(z["radius"]), "duration": float(z["time_left"]), "affects": affects, "vfx": String(z["vfx"]), "follow": follow})


func _cooldown(sim, u, ef: Dictionary) -> float:
	var total := 0.0
	var which: Variant = ef.get("moves", "basic")
	var items: Array = which if which is Array else [which]
	var reduce := clampf(float(ef.get("reduce", 0.0)), 0.0, lim(sim, "cooldown_reduce_max"))
	var reset := bool(ef.get("reset", false))
	for mid in u.move_ids:
		if String(sim.config.move(mid).get("kind", "")) == "signature":
			continue
		var hit := false
		for it in items:
			var f := String(it)
			if f == "basic" or f == mid or f == sim.config.base_move_id(mid):
				hit = true
		if not hit:
			continue
		var cd := float(u.move_cooldowns.get(mid, 0.0))
		var remaining := 0.0 if reset else maxf(0.0, cd - reduce)
		u.move_cooldowns[mid] = remaining
		total += cd - remaining
	return total


# 临时姿态：roles.json temp_stances[id] 与效果里同名字段合并；时长 ≤ temp_stance_max。
# untargetable 通过状态 untargetable 实现（≤ untargetable_max，到期后 immune_tag 免疫窗口内不能再次进入）；被拒时整段不生效。
# no_attack 打断进行中的前摇 / 突进（施放中的绝招不受影响）。
func _temp_stance(sim, u, ef: Dictionary, pid: String) -> void:
	var id := String(ef.get("id", ""))
	if id == "":
		return
	var defs: Dictionary = sim.config.identity_section().get("temp_stances", {}) if sim.config.identity_section().get("temp_stances", {}) is Dictionary else {}
	var flags: Dictionary = (defs.get(id, {}) as Dictionary).duplicate() if defs.get(id, {}) is Dictionary else {}
	for k in TEMP_FLAGS:
		if ef.has(k):
			flags[k] = ef[k]
	var dur := clampf(float(ef.get("duration", 1.0)), 0.1, lim(sim, "temp_stance_max"))
	if bool(flags.get("untargetable", false)):
		# 不可选中的临时姿态整段 ≤ untargetable_max（姿态与状态同时结束）
		dur = minf(dur, lim(sim, "untargetable_max"))
		if not sim.apply_status(u, BattleUnit.UNTARGETABLE_STATUS, dur, u.id, pid):
			return
	if flags.has("damage_taken_mult"):
		flags["damage_taken_mult"] = maxf(lim(sim, "temp_damage_taken_min"), float(flags["damage_taken_mult"]))
	var temp := {"id": id, "t": dur}
	temp.merge(flags)
	u.identity_state["temp"] = temp
	if bool(flags.get("no_attack", false)) and u.state == "attacking":
		sim._interrupt(u)


# 计数变化：set=false 时加 n（夹到 [0, max]），set=true 时设为 n；有变化时刷新衰减计时（decay_seconds）。n = 0 删除。
func counter_change(sim, u, cid: String, n: int, set_value: bool) -> void:
	if cid == "":
		return
	var ident := identity_of(sim, u)
	var cdefs: Dictionary = ident.get("counters", {}) if ident.get("counters", {}) is Dictionary else {}
	var cdef: Dictionary = cdefs.get(cid, {}) if cdefs.get(cid, {}) is Dictionary else {}
	var mx := maxi(1, int(cdef.get("max", 99)))
	var counters := _st(u, "counters")
	var cur: int = u.counter(cid)
	var nv := clampi(n if set_value else cur + n, 0, mx)
	if nv <= 0:
		counters.erase(cid)
		return
	counters[cid] = {"n": nv, "t": float(cdef.get("decay_seconds", 0.0))}


func _heal(sim, src, tgt, pct: float, pid: String, partner_other: bool, periodic: bool = false) -> void:
	var amount := float(tgt.max_hp) * pct
	if partner_other:
		amount = minf(amount * sim.partner_mult("support_mult"), float(tgt.max_hp) * lim(sim, "partner_support_cap"))
	var n := int(round(amount))
	if n >= 1:
		sim.heal_unit(tgt, n, src.id, pid, periodic)


# ---------------------------------------------------------------- 伤害

# 个性伤害：伪招式 pid 的 power / type 可由效果覆盖；经 compute_damage（相克、地形、护盾、受伤倍率、伙伴倍率、浮动、暴击）
# 与 rules.on_damage（受击方得球、攻击方按实际伤害推进抽牌，伙伴 × draw_progress_mult）。保护屏障挡住时发 protect_blocked。
func deal_damage(sim, src, target, pid: String, power: float, mtype: String, fp: bool, periodic: bool = false) -> int:
	if sim.is_over or src == null or target == null or not target.is_targetable() or sim.same_team(src.side, target.side) or power <= 0.0:
		return 0
	if sim.is_protected(target):
		sim.emit_event("protect_blocked", {"unit_id": target.id, "side": target.side, "source_id": src.id, "move_id": pid})
		return 0
	var over := {"power": power}
	if mtype != "":
		over["type"] = mtype
	var dmg: Dictionary = sim.compute_damage(src, target, pid, fp, over)
	return _apply(sim, src, target, pid, int(dmg["amount"]), float(dmg["effectiveness"]), float(dmg["terrain_multiplier"]),
		float(dmg["shield_multiplier"]) < 1.0, bool(dmg["critical"]), fp, periodic)


# 固定量个性伤害（反伤、区域 dot_pct）：只受目标护盾减免，不判相克 / 暴击。
func deal_fixed(sim, src, target, pid: String, amount: int, fp: bool, periodic: bool = false) -> int:
	if sim.is_over or src == null or target == null or not target.is_targetable() or sim.same_team(src.side, target.side) or amount <= 0:
		return 0
	if sim.is_protected(target):
		sim.emit_event("protect_blocked", {"unit_id": target.id, "side": target.side, "source_id": src.id, "move_id": pid})
		return 0
	var shielded: bool = target.has_shield()
	var n := maxi(1, int(round(float(amount) * (1.0 - target.shield_reduction if shielded else 1.0))))
	return _apply(sim, src, target, pid, n, 1.0, 1.0, shielded, false, fp, periodic)


func _apply(sim, src, target, pid: String, amount: int, eff: float, terr: float, shielded: bool, crit: bool, fp: bool, periodic: bool = false) -> int:
	amount = sim.take_damage_hp(target, amount)
	if amount <= 0:
		return 0
	var fields := {"source_id": src.id, "target_id": target.id, "move_id": pid, "amount": amount, "hp": target.hp,
		"max_hp": target.max_hp, "effectiveness": eff, "terrain_multiplier": terr, "shielded": shielded, "critical": crit,
		"by_partner": fp, "identity": true}
	if periodic:
		fields["periodic"] = true
	sim.emit_event("damage", fields)
	sim.rules.on_damage(sim, src, target, amount, pid, fp)
	if target.hp > 0 and sim.control_kind(target) == "sleep":
		sim.remove_status(target, sim.control_status(target), "woke")
	return amount


# 招式命中时的转伤（只对招式直接命中；个性伤害与持续伤害不转）：同队在 radius 内、redirect 生效中的护卫者
# 承担 fraction（伙伴 × support_mult，且不超过 partner_support_cap × 被护者最大 HP）。返回被护者实际承受的伤害。
func redirect_damage(sim, attacker, target, move_id: String, amount: int, fp: bool) -> int:
	if amount <= 0 or _depth > 0 or target == null:
		return amount
	for g in sim.allied_on_field_units(target.side):
		if g == target or not g.is_targetable():
			continue
		var r: Dictionary = _st(g, "redirect")
		if float(r.get("t", 0.0)) <= TIME_EPSILON:
			continue
		if g.position.distance_to(target.position) > float(r.get("radius", 0.0)) + target.radius + g.radius:
			continue
		var frac := float(r.get("fraction", 0.0))
		var moved := float(amount) * frac
		if g.is_partner:
			moved = minf(moved * sim.partner_mult("support_mult"), float(target.max_hp) * lim(sim, "partner_support_cap"))
		var n: int = sim.take_damage_hp(g, mini(int(round(moved)), amount))
		if n <= 0:
			continue
		sim.emit_event("damage", {"source_id": attacker.id if attacker != null else "", "target_id": g.id, "move_id": move_id, "amount": n,
			"hp": g.hp, "max_hp": g.max_hp, "effectiveness": 1.0, "terrain_multiplier": 1.0, "shielded": false, "critical": false,
			"by_partner": fp, "redirected_from": target.id})
		sim.rules.on_damage(sim, attacker, g, n, move_id, fp)
		return amount - n
	return amount
