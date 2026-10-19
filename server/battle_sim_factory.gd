extends RefCounted

# 生产用战斗核心工厂：每局一个真实 BattleSim。
# 单独成文件并只在需要时 load()，这样注入了桩的测试不受战斗核心并行开发中的解析状态影响。
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")

# 服务端需要的 v2 公开接口（见 docs/battle_contract.md）
const REQUIRED_METHODS: Array[String] = [
	"advance", "drain_events", "set_tactics_enabled", "can_play_card", "play_card", "snapshot",
]

static var _config = null


# draw_seeds：{"player": int, "opponent": int}，每方独立的 64 位抽牌种子；空字典时由主种子派生
static func create(rng_seed: int, draw_seeds: Dictionary = {}):
	if _config == null:
		_config = BattleConfig.load_default()
	return BattleSim.new(_config, rng_seed, draw_seeds)


# 返回缺失的方法名；空数组表示核心满足服务端所需接口
static func missing_methods(sim) -> Array[String]:
	var missing: Array[String] = []
	for m in REQUIRED_METHODS:
		if sim == null or not sim.has_method(m):
			missing.append(m)
	return missing
