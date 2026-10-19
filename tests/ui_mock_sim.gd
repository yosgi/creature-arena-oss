extends "res://tests/view_mock_sim.gd"

# HUD 测试 / 演示用的 v2 BattleSim 替身：复用画面 mock（契约鸭子类型），默认关闭自动战斗、演示脚本与资源自然增长，
# 使测试完全确定。测试用 give_card / grant_signature / set_pokeballs 构造手牌与资源，ui_demo 可按需重新打开开关。


func _init(rng_seed: int = 1, start_elapsed: float = 0.0, config_data: Dictionary = {}) -> void:
	super(rng_seed, start_elapsed, config_data)
	auto_battle = false
	scripted = false
	natural_resources = false
	settle()
