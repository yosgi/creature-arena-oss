extends RefCounted

# 单个房间的战斗驱动：持有本局 sim（鸭子类型，生产为 BattleSim，测试为桩），
# 负责按真实时间推进、按席位过滤事件、生成快照、校验并执行出牌。
# 只调用 battle_contract.md 与 progression_2v2_contract.md 第 1 节中的公开接口。
# 私有事件：card 字段只给本方
const PRIVATE_CARD_EVENTS: Array[String] = ["card_drawn", "signature_ready"]
# 只发给出牌方的事件
const OWNER_ONLY_EVENTS: Array[String] = ["card_rejected"]
# 对方只能知道"回收了一张牌"，不能知道是哪张（v3）
const PRIVATE_RECYCLE_FIELDS: Array[String] = ["card_id", "def_id", "reason"]   # reason 能推出牌的种类（评审 B1）
# 单次 advance 的最大真实时间（服务器卡顿后不一次性追太多；sim 自身也限制追帧步数）
const MAX_ADVANCE := 0.5

var sim_factory: Callable   # func(rng_seed: int, draw_seeds: Dictionary, match: Dictionary) -> sim
var sim = null
var rng_seed: int = 0
var sides: Array[String] = []   # 本局全部席位 side（1v1：player / opponent；2v2：a1 / b1 / a2 / b2）
var _pending_events: Array = []


func _init(factory: Callable) -> void:
	sim_factory = factory


func has_sim() -> bool:
	return sim != null


# 新建一局（倒计时开始 / 重赛时调用）。先关闭所有席位的战术 AI（玩家席位只由玩家出牌）；
# coop_pve 的 AI 席位随后由 enable_tactics 开启。
# draw_seeds：{side: int}，每席位独立的抽牌种子（BattleSim 第三个构造参数），其键即本局全部席位。种子只留在内存中。
# match：契约 1 节的 match 参数；空字典 = 旧版 1v1。
func prepare(p_seed: int, draw_seeds: Dictionary = {}, match: Dictionary = {}) -> void:
	rng_seed = p_seed
	sim = sim_factory.call(p_seed, draw_seeds, match)
	sides = []
	for side in draw_seeds:
		sides.append(str(side))
	for side in sides:
		if sim.has_method("set_tactics"):
			sim.set_tactics(side, false)
		else:
			sim.set_tactics_enabled(side, false)
	# 构造期间产生的事件（battle_started、开局抽牌）留到开战时发出
	_pending_events = sim.drain_events()


# coop_pve：开启服务端 AI 席位（b1 / b2）的战术 AI 与本场对手画像（set_tactics(side, true, profile)）
func enable_tactics(side: String, profile: String) -> void:
	if sim == null or not sides.has(side):
		return
	if sim.has_method("set_tactics"):
		sim.set_tactics(side, true, profile)
	else:
		sim.set_tactics_enabled(side, true)


# coop_pve：本场对手模板的开局地形由对手方（by_side）展开一次（与客户端单人一致）；空 / neutral 不处理。
# 构造后、开战前调用：倒计时期间 sim 不推进，地形持续时间从开战起算。返回是否已设置。
func apply_opening_terrain(terrain: String, by_side: String) -> bool:
	if sim == null or terrain.is_empty() or terrain == "neutral" or not sides.has(by_side):
		return false
	if not sim.has_method("set_terrain"):
		return false
	sim.set_terrain(terrain, by_side)
	return true


func discard() -> void:
	sim = null
	_pending_events = []


func advance(delta: float) -> void:
	if sim == null or delta <= 0.0:
		return
	sim.advance(minf(delta, MAX_ADVANCE))


# 合作本地对局（docs/coop_local_lanes.md）：核心支持逐 tick 推进与状态指纹时，客户端才可在本机运行这一局
func supports_local() -> bool:
	return sim != null and sim.has_method("step") and sim.has_method("state_hash")


# 推进恰好一个 tick（本地对局的服务端重放；与 advance 不共用累积时间）
func step_tick() -> void:
	if sim != null:
		sim.step()


func state_hash() -> String:
	return "" if sim == null or not sim.has_method("state_hash") else str(sim.state_hash())


# 取出全部待发事件（原始，未过滤）
func drain() -> Array:
	if sim == null:
		return []
	var out: Array = _pending_events
	_pending_events = []
	out.append_array(sim.drain_events())
	return out


func tick() -> int:
	if sim == null:
		return 0
	return int(sim.get("tick"))


func tick_rate() -> int:
	if sim == null:
		return 0
	return int(sim.get("tick_rate"))


func config_version() -> int:
	if sim == null:
		return 0
	var cfg = sim.get("config")
	if cfg == null:
		return 0
	var data: Variant = cfg.get("data")
	if data is Dictionary:
		var d: Dictionary = data
		return int(d.get("version", 0))
	return 0


# 战斗内容指纹（BattleConfig.fingerprint，含招式库）；桩核心 / 旧核心没有时为 ""。
func config_hash() -> String:
	if sim == null:
		return ""
	var cfg = sim.get("config")
	if cfg == null or not (cfg is Object) or not cfg.has_method("fingerprint"):
		return ""
	return str(cfg.fingerprint())


func is_over() -> bool:
	return sim != null and bool(sim.get("is_over"))


func winner() -> String:
	return "" if sim == null else str(sim.get("winner"))


# 获胜队伍 "A" | "B" | "draw"：优先读核心的 winner_team；旧核心（1v1、无该字段）按 player=A / opponent=B 推出
func winner_team() -> String:
	if sim == null:
		return ""
	var wt: Variant = sim.get("winner_team")
	if wt is String and not str(wt).is_empty():
		return str(wt)
	var w := winner()
	if w == "draw" or w == "A" or w == "B":
		return w
	if sim.has_method("team_of"):
		return str(sim.team_of(w))
	return "A" if w == "player" else ("B" if w == "opponent" else "")


func end_reason() -> String:
	return "" if sim == null else str(sim.get("end_reason"))


func snapshot_for(side: String) -> Dictionary:
	if sim == null:
		return {}
	var snap: Dictionary = sim.snapshot(side)
	return snap


# 出牌：先用 can_play_card 取拒绝原因，通过后再 play_card。返回 {ok, reason}
func try_play(side: String, card_id: String, target: Dictionary) -> Dictionary:
	if sim == null:
		return {"ok": false, "reason": "not_playing"}
	var check: Dictionary = sim.can_play_card(side, card_id, target)
	if not bool(check.get("ok", false)):
		return {"ok": false, "reason": str(check.get("reason", "rejected"))}
	var played: bool = sim.play_card(side, card_id, target)
	if not played:
		return {"ok": false, "reason": "rejected"}
	return {"ok": true, "reason": ""}


# 按观察席位过滤事件：其他席位（含 2v2 队友）的 card_drawn / signature_ready 删 card；
# card_recycled 删 card_id / def_id / reason；card_rejected 只给出牌方。
# 返回深拷贝，不修改原事件。
static func filter_events(events: Array, viewer_side: String) -> Array:
	var out: Array = []
	for ev in events:
		if not ev is Dictionary:
			continue
		var e: Dictionary = ev
		var type := str(e.get("type", ""))
		var owner := str(e.get("side", ""))
		if OWNER_ONLY_EVENTS.has(type) and owner != viewer_side:
			continue
		var copy: Dictionary = e.duplicate(true)
		if PRIVATE_CARD_EVENTS.has(type) and owner != viewer_side:
			copy.erase("card")
		if type == "card_recycled" and owner != viewer_side:
			for f in PRIVATE_RECYCLE_FIELDS:
				copy.erase(f)
		out.append(copy)
	return out


# 按 tick 分组（保持顺序），每组 {tick, events}
static func group_by_tick(events: Array, fallback_tick: int) -> Array:
	var groups: Array = []
	for ev in events:
		var e: Dictionary = ev
		var t := int(e.get("tick", fallback_tick))
		if groups.is_empty() or int(groups[-1]["tick"]) != t:
			groups.append({"tick": t, "events": []})
		var g: Dictionary = groups[-1]
		var list: Array = g["events"]
		list.append(e)
	return groups
