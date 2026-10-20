extends RefCounted

# 生产用战斗核心工厂：每局一个真实 BattleSim。
# 单独成文件并只在需要时 load()，这样注入了桩的测试不受战斗核心并行开发中的解析状态影响。
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")

# 服务端需要的 v2 公开接口（见 docs/battle_contract.md）
const REQUIRED_METHODS: Array[String] = [
	"advance", "drain_events", "set_tactics_enabled", "can_play_card", "play_card", "snapshot",
]
# 2v2 需要的接口（docs/progression_2v2_contract.md 第 1 节）
const MATCH_METHODS: Array[String] = ["team_of", "teammates", "enemy_sides", "team_sides"]
# 队伍 → 旧版 config.teams 中的阵容键（room_rosters 未配置时的兜底）
const TEAM_FALLBACK := {"A": "player", "B": "opponent"}

static var _config = null


static func _get_config():
	if _config == null:
		_config = BattleConfig.load_default()
	return _config


# draw_seeds：{side: int}，每席位独立的 64 位抽牌种子；空字典时由主种子派生。
# match：空 = 旧版 1v1（席位 player / opponent，阵容取 config.teams）；
# 否则 {"mode", "seats": [{"side", "team"}]}，这里按席位补上 roster 后交给核心。
static func create(rng_seed: int, draw_seeds: Dictionary = {}, match: Dictionary = {}):
	var cfg = _get_config()
	if match.is_empty():
		return BattleSim.new(cfg, rng_seed, draw_seeds)
	# 动态调用：旧核心的 _init 只有 3 个参数，静态写 4 个参数会让本文件在旧核心下解析失败。
	# 调用方须先确认 supports_match()（game_server 启动时探测，不支持则拒绝创建 2v2 房间）。
	var script: Variant = BattleSim
	return script.new(cfg, rng_seed, draw_seeds, with_rosters(match))


# 核心是否已实现契约 1 节的 match 参数（不实例化，避免旧核心收到 4 个参数时报引擎错误）
static func supports_match() -> bool:
	var names := {}
	for m in (BattleSim as Script).get_script_method_list():
		var d: Dictionary = m
		names[str(d.get("name", ""))] = d
	for m in MATCH_METHODS:
		if not names.has(m):
			return false
	if not names.has("_init"):
		return false
	var init: Dictionary = names["_init"]
	var args: Array = init.get("args", [])
	return args.size() >= 4


# 按席位补 roster：room_rosters[mode][side] → room_rosters[side] → teams[A→player / B→opponent]
static func with_rosters(match: Dictionary) -> Dictionary:
	var out: Dictionary = match.duplicate(true)
	var cfg = _get_config()
	var rosters: Dictionary = cfg.section("room_rosters") if cfg.has_method("section") else {}
	var teams: Dictionary = cfg.section("teams") if cfg.has_method("section") else {}
	var mode := str(out.get("mode", ""))
	var seats: Array = out.get("seats", [])
	for s in seats:
		var seat: Dictionary = s
		if seat.has("roster"):
			continue
		var side := str(seat.get("side", ""))
		var roster: Variant = null
		var by_mode: Variant = rosters.get(mode, null)
		if by_mode is Dictionary:
			roster = (by_mode as Dictionary).get(side, null)
		if not roster is Array:
			roster = rosters.get(side, null)
		if not roster is Array:
			roster = teams.get(str(TEAM_FALLBACK.get(str(seat.get("team", "")), "")), [])
		seat["roster"] = (roster as Array).duplicate()
	return out


# coop_story 的 2v2 match（docs/v5_contract.md 1.8 节）：核心提供 BattleSim.coop_match(stage_def, team_a1, team_a2)
# 时交给它构造（静态或实例方法均可，动态调用以免旧核心解析失败）。返回值可以是 match 本身，或
# {match, profiles, tactics, issues}（取其中的 match；战术画像仍由服务端按 server/coop_catalog.gd 校验后的关卡画像设置）。
# 结果不是含 a1 / a2 / b1 / b2 四个席位的 2v2 match（如关卡缺 coop_enemy_teams）时，用服务端自行构造的 fallback
#（两个 AI 各用完整的单人关卡阵容），不让核心回落到通用的 room_rosters。
static func coop_match(stage_def: Dictionary, team_a1: Array, team_a2: Array, fallback: Dictionary) -> Dictionary:
	var info := _method_info("coop_match")
	if info.is_empty():
		return fallback
	var built: Variant = null
	var script: Variant = BattleSim
	if int(info.get("flags", 0)) & METHOD_FLAG_STATIC:
		built = script.coop_match(stage_def, team_a1, team_a2)
	else:
		var probe = script.new(_get_config(), 1)
		built = probe.coop_match(stage_def, team_a1, team_a2)
	if built is Dictionary and (built as Dictionary).get("match", null) is Dictionary:
		built = (built as Dictionary)["match"]
	if _is_coop_match(built):
		return built
	return fallback


static func _is_coop_match(v: Variant) -> bool:
	if not v is Dictionary:
		return false
	var d: Dictionary = v
	if str(d.get("mode", "")) != "2v2" or not d.get("seats", null) is Array:
		return false
	var found := {}
	for s in d["seats"]:
		if s is Dictionary:
			found[str((s as Dictionary).get("side", ""))] = true
	return found.has("a1") and found.has("a2") and found.has("b1") and found.has("b2")


static func _method_info(method_name: String) -> Dictionary:
	for m in (BattleSim as Script).get_script_method_list():
		var d: Dictionary = m
		if str(d.get("name", "")) == method_name:
			return d
	return {}


# 返回缺失的方法名；空数组表示核心满足服务端所需接口
static func missing_methods(sim) -> Array[String]:
	var missing: Array[String] = []
	for m in REQUIRED_METHODS:
		if sim == null or not sim.has_method(m):
			missing.append(m)
	return missing
