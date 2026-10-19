extends "res://tests/test_server_rooms.gd"

# 用真实 BattleSim（v2）跑服务端端到端主流程：建房 / 加入 / 准备 / 倒计时 / 开战、
# 快照与事件的席位隐私、出牌 ack 与重复 seq 幂等、非法出牌、限流、断线暂停与重连、弃权。
# 战斗核心缺少 v2 接口时服务端拒绝启动，本测试判失败（而不是静默跳过）。
# 运行：godot --headless --path . -s res://tests/test_server_real_core.gd

const RealFactory := preload("res://server/battle_sim_factory.gd")


func _run() -> void:
	suite_name = "test_server_real_core"
	use_real_core = true
	var probe = RealFactory.create(7)
	var missing := RealFactory.missing_methods(probe)
	_check(missing.is_empty(), "battle core exposes v2 server interface (missing: %s)" % [missing])
	var a = _start_server(HTTP_A, WS_A, {
		"countdown_seconds": 0.4, "reconnect_grace": GRACE, "max_pauses_per_seat": 1,
		"max_messages_per_second": 100, "max_rooms_per_ip_per_minute": 1000, "max_rooms": 100,
		"max_live_rooms_per_ip": 1000, "web_root": "user://does_not_exist_dir",
	})
	_check(a != null, "server started with real battle core")
	if a != null:
		await _test_battle_flow(a)
		await _test_grace_forfeit()
		_test_logs_real()
	_finish()


func _test_logs_real() -> void:
	var leaks := 0
	for line in log_lines:
		for tok in issued_tokens:
			if line.contains(tok):
				leaks += 1
	_check(leaks == 0, "no tokens in logs (real core)")
