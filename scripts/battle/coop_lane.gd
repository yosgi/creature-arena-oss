extends RefCounted

# 合作本地对局（docs/coop_local_lanes.md）：服务端 room._prepare_coop_runner 与客户端本地模拟共用的 1v1 构造参数。
# 客户端用同一组种子与参数在本机跑这一局（画面与出牌都不等网络），服务端按客户端报告的 tick 重放同一输入序列并比对状态指纹，
# 结果仍以服务端为准。构造步骤必须与 server/battle_runner.gd 的 prepare + enable_tactics + apply_opening_terrain 完全一致
#（tests/test_coop_local_lanes.gd 断言两条路径逐 tick 指纹相同）。
#
# spec：{seed: int, draw_seeds: {player: int, opponent: int}, match: {mode, seats}, profile: String, terrain: String}

const BattleSim := preload("res://scripts/battle/battle_sim.gd")

const SIDES: Array[String] = ["player", "opponent"]
const MAX_STR := 128


static func make_spec(rng_seed: int, draw_seeds: Dictionary, match_info: Dictionary, profile: String, terrain: String) -> Dictionary:
	return {"seed": rng_seed, "draw_seeds": draw_seeds.duplicate(), "match": match_info.duplicate(true), "profile": profile, "terrain": terrain}


# 线格式：种子写成十进制字符串（JSON 数字是双精度，63 位种子会丢精度）。
static func to_wire(spec: Dictionary) -> Dictionary:
	var seeds := {}
	for side in SIDES:
		seeds[side] = str(int((spec["draw_seeds"] as Dictionary).get(side, 0)))
	return {"seed": str(int(spec["seed"])), "draw_seeds": seeds, "match": (spec["match"] as Dictionary).duplicate(true),
		"profile": str(spec.get("profile", "")), "terrain": str(spec.get("terrain", ""))}


# 解析服务端 start.lane；任何字段不合法返回 {}（客户端退回服务端快照模式）。
# draw_seeds 按 SIDES 顺序重建（JSON 往返会把键排序）；match.seats 只保留 1v1 两席所需字段。
static func from_wire(v: Variant) -> Dictionary:
	if not v is Dictionary:
		return {}
	var d: Dictionary = v
	var rng_seed: Variant = _parse_seed(d.get("seed", null))
	var seeds_v: Variant = d.get("draw_seeds", null)
	var match_v: Variant = d.get("match", null)
	if rng_seed == null or not seeds_v is Dictionary or not match_v is Dictionary:
		return {}
	var seeds := {}
	for side in SIDES:
		var sv: Variant = _parse_seed((seeds_v as Dictionary).get(side, null))
		if sv == null:
			return {}
		seeds[side] = sv
	var seats_v: Variant = (match_v as Dictionary).get("seats", null)
	if str((match_v as Dictionary).get("mode", "")) != "1v1" or not seats_v is Array or (seats_v as Array).size() != 2:
		return {}
	var seats: Array = []
	for i in 2:
		var sv: Variant = (seats_v as Array)[i]
		if not sv is Dictionary or str((sv as Dictionary).get("side", "")) != SIDES[i]:
			return {}
		var seat: Dictionary = (sv as Dictionary).duplicate(true)
		var roster: Variant = seat.get("roster", null)
		if not roster is Array or (roster as Array).is_empty() or (roster as Array).size() > 6:
			return {}
		for id in roster:
			if not id is String or str(id).length() > MAX_STR:
				return {}
		seats.append(seat)
	var profile: Variant = d.get("profile", "")
	var terrain: Variant = d.get("terrain", "")
	if not profile is String or not terrain is String or str(profile).length() > MAX_STR or str(terrain).length() > MAX_STR:
		return {}
	return make_spec(int(rng_seed), seeds, {"mode": "1v1", "seats": seats}, str(profile), str(terrain))


# 与服务端 BattleRunner 路径相同的一局：先关闭两侧战术 AI（玩家只由真人出牌），再按画像开启对手，最后由对手展开开局地形。
# 构造期间的事件（battle_started、开局抽牌）留在 sim 中，由调用方 drain。
static func build(cfg, spec: Dictionary):
	var sim = BattleSim.new(cfg, int(spec["seed"]), spec["draw_seeds"], spec["match"])
	for side in (spec["draw_seeds"] as Dictionary):
		sim.set_tactics(str(side), false)
	sim.set_tactics("opponent", true, str(spec.get("profile", "")))
	var terrain := str(spec.get("terrain", ""))
	if terrain != "" and terrain != "neutral":
		sim.set_terrain(terrain, "opponent")
	return sim


static func _parse_seed(v: Variant) -> Variant:
	if not v is String:
		return null
	var s := str(v)
	if s.is_empty() or s.length() > 20 or not s.is_valid_int():
		return null
	return s.to_int()
