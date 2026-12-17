extends RefCounted

# 战斗表现层（画面 + HUD）共用的席位 / 队伍判定、观察者关系配色与 2v2 短标签。
# 席位（side）与队伍（team）见 docs/progression_2v2_contract.md 第 1 节：sim 提供 sides / mode / team_of / teammates /
# enemy_sides 时以其为准；旧版 1v1 sim（无这些成员）按席位名推断：player → A、opponent → B；其余 b 开头 → B，否则 A。
# 关系：self（观察者本人）/ mate（同队队友）/ enemy（敌队）。底圈、HP 条标记、预警区域、飘字、顶部状态卡都用同一套关系色，
# 1v1 只出现 self / enemy，颜色与 v3 画面一致（青 / 红），外观不变。

const Loc := preload("res://scripts/i18n/loc.gd")

const SELF := Color("4fc3f7")            # 观察者本人（与 v3 画面的本方色一致）
const MATE := Color("b48cff")            # 队友（紫）：友方但不是自己
const ENEMY := Color("ff6b5e")           # 敌队
const PARTNER_TEAM := Color("7cf2c2")    # 本队伙伴（薄荷绿；外圈仍用 self / mate 色区分是谁的伙伴）
const PARTNER_ENEMY := Color("ffb15e")   # 敌队伙伴
const MATE_TELEGRAPH_EDGE := Color("efe6ff")


static func _has(sim, method: String) -> bool:
	return sim != null and sim is Object and (sim as Object).has_method(method)


static func _field(sim, key: String):
	if sim == null or not (sim is Object):
		return null
	return (sim as Object).get(key)


# 全部席位（契约 sim.sides 的顺序）；旧 sim 取 active 的键，再缺省为 player / opponent
static func sides(sim) -> Array:
	var s = _field(sim, "sides")
	if s is Array and not (s as Array).is_empty():
		return (s as Array).duplicate()
	var act = _field(sim, "active")
	if act is Dictionary and not (act as Dictionary).is_empty():
		return (act as Dictionary).keys()
	return ["player", "opponent"]


static func mode(sim) -> String:
	var m = _field(sim, "mode")
	if m != null and str(m) != "":
		return str(m)
	return "2v2" if sides(sim).size() > 2 else "1v1"


# 多席位：2v2，以及冒险合作挑战的 2v1（两名训练家对一只首领）。
static func is_team_mode(sim) -> bool:
	return mode(sim) != "1v1"


static func team_of(sim, side: String) -> String:
	if side == "":
		return ""
	if _has(sim, "team_of"):
		var t = sim.team_of(side)
		if t != null and str(t) != "":
			return str(t)
	return guess_team(side)


# 无 sim 时（如 set_viewer_side 先于 setup 调用）按席位名推断
static func guess_team(side: String) -> String:
	if side == "opponent" or side.begins_with("b"):
		return "B"
	return "A"


static func teammates(sim, side: String) -> Array:
	if _has(sim, "teammates"):
		var t = sim.teammates(side)
		if t is Array:
			return (t as Array).duplicate()
	var out: Array = []
	var team := team_of(sim, side)
	for s in sides(sim):
		if str(s) != side and team_of(sim, str(s)) == team:
			out.append(str(s))
	return out


static func enemy_sides(sim, side: String) -> Array:
	if _has(sim, "enemy_sides"):
		var e = sim.enemy_sides(side)
		if e is Array:
			return (e as Array).duplicate()
	var out: Array = []
	var team := team_of(sim, side)
	for s in sides(sim):
		if team_of(sim, str(s)) != team:
			out.append(str(s))
	return out


# self / mate / enemy；side 为空（中立，如无主木桶）返回 ""
static func relation(sim, viewer: String, side: String) -> String:
	if side == "":
		return ""
	if side == viewer:
		return "self"
	return "mate" if team_of(sim, side) == team_of(sim, viewer) else "enemy"


static func relation_color(rel: String) -> Color:
	match rel:
		"self":
			return SELF
		"mate":
			return MATE
	return ENEMY


static func partner_color(rel: String) -> Color:
	return PARTNER_ENEMY if rel == "enemy" else PARTNER_TEAM


# 观察者所在队伍是否显示在屏幕上方的 B 队（需要旋转 180°）
static func viewer_flipped(sim, viewer: String) -> bool:
	return team_of(sim, viewer) == "B"


# 2v2 短标签（顶部状态卡头像下的小牌、战场单位脚下的标签共用）：我方 / 队友 / 对手 1、2（按 enemy_sides 顺序）
static func tag_ref(sim, viewer: String, side: String) -> Dictionary:
	match relation(sim, viewer, side):
		"self":
			return {"loc": "battle.tag.you", "params": {}}
		"mate":
			return {"loc": "battle.tag.mate", "params": {}}
		"enemy":
			var idx: int = enemy_sides(sim, viewer).find(side)
			return {"loc": "battle.tag.foe", "params": {"n": maxi(1, idx + 1)}}
	return {}
