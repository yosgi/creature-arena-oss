extends RefCounted

# 五定位 AI 战术包（v7，契约 docs/v7_unite_contract.md 第 4 节）。建在 unit_ai 的共享层之上
#（寻路 / 软避让 / 弹道闪避 / 绝招逃离 / 辅助技能仍由 unit_ai 先处理），由 unit_ai._think 在出手与走位前调用。
# think() 返回意图：{} = 走共享层默认逻辑；否则 {mode, goal?: Vector2（覆盖本 tick 的目标点）, hold_fire?: bool,
# no_retreat?: bool（共享层不因 retreat_when_closer_than 后撤）}。
# 每次进入一种模式发一次 ai_decision {unit_id, side, decision, target_id}（不是每 tick）。
# 参数 = config.identity.role_profiles[u.role] 与 u.ai_profile 合并（形态值覆盖）；无 identity 段时不生效（旧行为）。
# 随机只来自 sim.rng，且只在模式切换 / 窗口识别时抽取（反应延迟 react_min..react_max、误判 misread_chance）。
# 模式（按定位）：
#   attacker    line_of_fire（出射程或射线被其他敌方身体挡住时选位）、kite_step（被贴近时有限撤步：冷却 + 窗口内次数预算）
#   speedster   wait_window（威胁距离边缘侧翼游走）→ flank_commit（读到敌方关键招式前摇 / CD 窗口后切入 commit_seconds）→ disengage
#   all_rounder trade_commit（继续换血）/ tactical_retreat（血量比与 CD 不利时撤离 retreat_seconds）
#   defender    guard_intercept（站到威胁与队友之间）/ hold_line（无队友：稳步压近、不撤退）
#   supporter   support_assist（有队友：跟在队友身后，治疗 / 增益由共享层判断）/ self_sustain（独自在场：拉开距离、伤害技 + 自疗）
const IdentityRules := preload("res://scripts/battle/identity_rules.gd")

const TIME_EPSILON := 0.000001
const DECISIONS := {
	"attacker": ["line_of_fire", "kite_step"],
	"speedster": ["wait_window", "flank_commit", "disengage"],
	"all_rounder": ["trade_commit", "tactical_retreat"],
	"defender": ["guard_intercept", "hold_line"],
	"supporter": ["support_assist", "self_sustain"],
}
# 参数缺省（profile 缺键时）。
const DEFAULTS := {
	"aggression": 0.5, "flank_bias": 0.0, "strafe_bias": 0.3, "retreat_hp_ratio": 0.3, "chase_seconds": 1.5, "guard_bias": 0.0,
	"kite_bias": 0.3, "commit_seconds": 2.0, "react_min": 0.2, "react_max": 0.5, "misread_chance": 0.15,
	"kite_step_px": 80.0, "kite_cooldown": 3.5, "kite_budget": 3, "kite_window": 12.0,
	"wait_patience": 3.5, "disengage_seconds": 1.4, "threat_margin": 70.0,
	"retreat_seconds": 2.0, "trade_margin": 0.12, "intercept_radius": 220.0, "escort_px": 70.0,
}
# speedster：敌方关键招式剩余 CD 不低于此值视为窗口。
const WINDOW_CD_SECONDS := 0.8
# all_rounder：两次战术撤离的最短间隔（秒）。
const RETREAT_GAP := 4.0
# 切入的接敌预算独立于输出窗口，避免追击时间吃掉整个窗口；仍限制追击时长。
const COMMIT_APPROACH_MAX := 8.0
const COMMIT_ATTACK_MARGIN := 0.35
# attacker：进入 / 离开 line_of_fire 的射程比例（滞回，避免边界上反复进出）。
const LOF_ENTER := 1.0
const LOF_EXIT := 0.85

var _mem: Dictionary = {}   # unit_id -> 记忆


func forget(unit_id: String) -> void:
	_mem.erase(unit_id)


func _m(u) -> Dictionary:
	if not _mem.has(u.id):
		_mem[u.id] = {"mode": "", "until": -1, "kites": [], "kite_cd": -1, "window": {}, "wait_since": -1, "commit_until": -1,
			"disengage_until": -1, "retreat_until": -1, "last_retreat": -100000, "sign": 1.0 if u.team == "A" else -1.0, "goal": Vector2.ZERO,
			"guard": {}, "commit_target": "", "commit_attacked": false, "approach_until": -1}
	return _mem[u.id]


# 合并后的参数；无 identity 段返回 {}。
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


# 伤害弹道招式射程（projectile / volley，power > 0）；没有返回 0。
func _shot_range(sim, u) -> float:
	var best := 0.0
	for mid in u.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		if String(mv.get("kind", "")) in ["projectile", "volley"] and float(mv.get("power", 0.0)) > 0.0:
			best = maxf(best, float(mv.get("range", 0.0)))
	return best


# 落点：从 center 沿 dir 走 dist，夹在边界内；若被预警覆盖或夹边过多则依次尝试 ±35° / ±70°。
func _pick_point(sim, u, ai, center: Vector2, dir: Vector2, dist: float) -> Vector2:
	var best: Vector2 = center + dir * dist
	var best_cost := INF
	for deg in [0.0, 35.0, -35.0, 70.0, -70.0]:
		var p: Vector2 = center + dir.rotated(deg_to_rad(deg)) * dist
		var c: Vector2 = sim.arena.clamp_to_bounds(p, u.radius + ai.WALL_MARGIN)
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
	# 没有伤害弹道（只有近战）的输出手不撤步：撤步时 hold_fire，近战永远贴不上去，只会一直后退
	var reach := _shot_range(sim, u)
	if reach <= 0.0:
		_set_mode(sim, u, "", "")
		return {}
	# 撤步进行中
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
	# 射线 / 射程
	var dist: float = u.position.distance_to(e.position)
	var blocked: bool = IdentityRules.line_blocked(sim, u, u.position, e)
	var in_lof := String(m["mode"]) == "line_of_fire"
	var out_of_range: bool = dist > reach * (LOF_EXIT if in_lof else LOF_ENTER)
	if blocked or out_of_range:
		var want: float = minf(u.preferred_range + u.radius + e.radius, reach * 0.85)
		var center: Vector2 = ai._pursuit_point(sim, u, e)
		var goal2 := _pick_point(sim, u, ai, center, away, want)
		if blocked:
			# 绕开遮挡：沿切向偏转，侧向由 sign 决定（进入模式时固定）
			var perp := Vector2(-away.y, away.x) * float(m["sign"])
			goal2 = _pick_point(sim, u, ai, center, (away + perp * 0.9).normalized(), want)
		_set_mode(sim, u, "line_of_fire", e.id)
		return {"mode": "line_of_fire", "goal": goal2}
	_set_mode(sim, u, "", "")
	return {}


# ---------------------------------------------------------------- Speedster

# 敌方关键招式（最高 power 的小技能）当前是否露出窗口：正在前摇 / 施放绝招，或关键招式剩余 CD ≥ WINDOW_CD_SECONDS。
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


# 敌方威胁距离：其伤害小技能最大射程 + 双方半径 + threat_margin。
func _threat_dist(sim, u, e, prof: Dictionary) -> float:
	var r := 0.0
	for mid in e.move_ids:
		var mv: Dictionary = sim.config.move(mid)
		if float(mv.get("power", 0.0)) > 0.0:
			r = maxf(r, float(mv.get("range", 0.0)))
	return minf(r, 260.0) + u.radius + e.radius + float(prof["threat_margin"]) * 0.5


# 开始切入：接敌 + 当前收招 + 一次辅助行动各有预算；输出窗口从首次伤害招式起手算。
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


# 只由普通伤害招式起手通知；吐丝、聚气等辅助技能不能消耗切入的输出窗口。
# 一次攻击尝试即可启动窗口，不以命中为条件，避免追着闪避/免疫目标永不撤离。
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
	# 有远程小技能的敏捷型可以在盘旋时骚扰；站位不能超过自身射程。
	var poke_range := _shot_range(sim, u)
	if poke_range > 0.0:
		threat = minf(threat, maxf(60.0, poke_range - 24.0))
	# 加速状态（高速移动、顺风等）期间直接切入、不撤离：否则游走 / 撤离阶段近战不出手，加速只让它绕得更快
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
			# 加速期间维持窗口余量；加速结束后还能完成后续出手，不会下一拍立即强制撤离。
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
	# wait_window：在威胁距离边缘侧翼游走，读到窗口（反应延迟后、未误判）切入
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
			# 误判：这次窗口不切入，等窗口关闭后重新识别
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
	# 等窗口时不压火：对手主动贴近就顺手出招（残血 disengage 阶段仍优先逃生）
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
		# 威胁：离队友最近、且在 intercept_radius 内或正瞄准队友的敌人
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
				var goal: Vector2 = sim.arena.clamp_to_bounds(ally_next + dir * minf(gap, maxf(0.0, bd - threat.radius - u.radius)), u.radius + ai.WALL_MARGIN)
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
		# 射程不够时不压住火力（goal 只在离队友过远时接管走位）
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
