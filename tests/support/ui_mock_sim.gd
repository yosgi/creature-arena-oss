extends "res://tests/support/view_mock_sim.gd"

# HUD 测试 / 演示用的 v3 BattleSim 替身：复用画面 mock（契约鸭子类型），默认关闭自动战斗、演示脚本、资源自然增长、
# 木桶空投与伙伴自动放技能，使测试完全确定。测试用 give_card / grant_signature / set_pokeballs / summon_partner /
# evolve_unit / spawn_barrel 等构造状态，ui_demo 可按需重新打开开关。


func _init(rng_seed: int = 1, start_elapsed: float = 0.0, config_data: Dictionary = {}, p_match: Dictionary = {}) -> void:
	super(rng_seed, start_elapsed, config_data, p_match)
	auto_battle = false
	scripted = false
	natural_resources = false
	barrels_enabled = false
	partner_ai = false
	crit_enabled = false      # 暴击只在测试显式 force_crit_next 时出现
	settle()


# 调用计数（U-9 回归：HUD 每帧取手牌 / 卡牌目标的次数）
var call_counts := {"get_hand": 0, "card_targets": 0}


func get_hand(side: String) -> Array:
	call_counts["get_hand"] = int(call_counts["get_hand"]) + 1
	return super.get_hand(side)


func card_targets(side: String, card_id: String) -> Array:
	call_counts["card_targets"] = int(call_counts["card_targets"]) + 1
	return super.card_targets(side, card_id)
