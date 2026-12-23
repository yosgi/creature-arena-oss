extends RefCounted

# 剧情战「撑住，等援军」：对面打不倒，我方越打越吃力，援军赶到后一起把它逼退。
# 只有冒险的裁判（adventure/battle/referee.gd）在 spec.stand 存在时才挂到 sim.story；其余模式 sim.story 恒为 null，
# 所有挂钩都先判 null，行为逐位不变。时间只用 sim.elapsed（由调用方的 delta 推进），不读系统时钟。
#
# 四个阶段（phase）：
#   hold   —— 对手的伤口会一次次合上（mend）；我方血量被牵着沿一条下降线走：
#             队伍弱就少掉一点，强或者一直开盾就多掉一点，不会被秒杀，也不会一直满血。
#   call   —— 有一席只剩最后一只、血量见底（或到了 CALL_AT）：停手一拍，出一行字。
#   helper —— 援军以客串伙伴的身份上场，对手不再回血，血条第一次真的往下掉。
#   leave  —— 对手收手，战场停住，它往后退进雨雾；演完才结束。
# 结局固定是 _end("A", "driven_off")：不是打败，也没有落败的可能。
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")

const REASON := "driven_off"
const HOLD_FROM := 2.0          # 下降线从这里开始
const CALL_MIN := 26.0          # 再弱的队伍也至少撑这么久
const CALL_AT := 44.0           # 再强的队伍到这时援军也来
const CALL_HP := 0.36           # 最后一只掉到这么低，算撑不住了
const LAST_HP := 0.28           # 下降线的终点：最后一只还剩这么多
const FLOOR := 0.10             # 每席最后一只（援军到了以后是所有上场的）不会掉到这以下
const CALL_TIME := 1.8
const HELP_MIN := 11.0
const HELP_MAX := 17.0
const FOE_FLOOR := 0.22         # 援军到了以后，对手血条最低掉到这里
const LEAVE_TIME := 4.2
const MEND_EVERY := 13.0        # 就算打不动它，隔这么久也会看见伤口合上一次
const MEND_GAP := 5.5           # 两次回满之间至少隔这么久
const MEND_HP := 0.58
const LINE_TIME := 3.6

var phase := "hold"
var since := 0.0                # 本阶段开始的 elapsed
var mends := 0
var line := ""                  # 战场上方那行字的文案 key（battle.story.*）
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


# ---------------------------------------------------------------- 血量

func _side_share(sim, side: String) -> float:
	var ids: Array = sim.teams.get(side, [])
	var total := 0.0
	for uid in ids:
		total += sim.units[uid].hp_ratio()
	return total / maxf(1.0, float(ids.size()))


# 我方这一席此刻应有的血量占比（全队平均）：从满血匀速降到「只剩最后一只、还剩 LAST_HP」。
func party_line(at: float, size: int) -> float:
	var end := LAST_HP / maxf(1.0, float(size))
	return lerpf(1.0, end, clampf((at - HOLD_FROM) / (CALL_AT - 4.0 - HOLD_FROM), 0.0, 1.0))


func _last_one(sim, u) -> bool:
	for uid in sim.teams.get(u.side, []):
		if uid != u.id and sim.units[uid].is_alive():
			return false
	return true


# take_damage_hp 的唯一挂钩：返回这一下实际该扣多少。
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
		# 援军来了以后，我方不再往下掉多少。
		return mini(room, maxi(1, roundi(float(amount) * 0.3)))
	var share := _side_share(sim, u.side)
	var target := party_line(sim.elapsed, size)
	var cut := roundi(float(amount) * clampf(1.0 + (share - target) * 7.0, 0.2, 4.0))
	# 单独一下最多把全队占比打到下降线以下 0.12，弱队也看得见血是一点点少的。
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
		# 队伍再弱，两边合力也看得见血条在掉：落后时每一下至少追回一截。
		least = maxi(1, roundi((ratio - line_at) * 0.5 * float(u.max_hp)))
	else:
		line_at = 1.0 - (1.0 - MEND_HP) * clampf((sim.elapsed - _mended_at) / MEND_GAP, 0.0, 1.0)
	var allowed := roundi((ratio - (line_at - 0.1)) * float(u.max_hp))
	return clampi(mini(maxi(least, roundi(float(amount) * scale)), allowed), 1, maxi(1, u.hp - ceili(float(u.max_hp) * bottom)))


# ---------------------------------------------------------------- 推进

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
			# 面朝我方，一步步退向战场远端。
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
	# 一队只能有一只伙伴：我方自己的伙伴先回去歇着。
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
	# 客串伙伴：不进我方名单，换不上、收不走。时长给足，由剧情决定什么时候结束。
	sim.summon_partner(host, u.id, 999.0)
	sim.set_terrain("electric", host, u.id)
	sim.apply_status(foe, "paralysis", 1.2, u.id)
	for side in sim.team_sides("A"):
		var ally = sim.get_active_unit(side)
		if ally != null and ally.is_alive():
			sim.apply_shield(ally, 3.0, 0.4)
	say(sim, "battle.story.stand.helper", 4.2)


# 电龙入场后放两次绝招；落点由正常的瞄准函数决定，伤害照常结算。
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
