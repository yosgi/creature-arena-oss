extends SceneTree

# 端到端：实例化主场景，手动推进时间，覆盖首版验收中的核心路径。
# 分别在"有本地角色素材"与"强制占位角色"两种情况下各跑一整场。
const MAIN_SCENE := "res://scenes/main.tscn"
const DT := 1.0 / 30.0
const MAX_SECONDS := 240.0


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	_run_all.call_deferred()


func _run_all() -> void:
	await _run_match(false, 11)
	await _run_match(true, 23)
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_integration: %d checks" % checks)
		quit(0)
	else:
		printerr("test_integration: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _tick(main: Node, seconds: float) -> void:
	var view: Node = main.get_node("ArenaView")
	var hud: Node = main.get_node("BattleHud")
	var steps := int(round(seconds / DT))
	for i in steps:
		main._process(DT)
		view._process(DT)
		hud._process(DT)


func _run_match(placeholders: bool, rng_seed: int) -> void:
	var tag := "placeholders" if placeholders else "local_assets"
	var main: Control = (load(MAIN_SCENE) as PackedScene).instantiate()
	main.force_placeholders = placeholders
	main.fixed_seed = rng_seed
	root.add_child(main)
	await process_frame
	await process_frame
	var hud: Control = main.get_node("BattleHud")
	_check(hud.size.x > 0 and hud.size.y > 0, tag + ": hud has size %s" % hud.size)
	var sim = main.sim
	_check(sim != null, tag + ": sim created")

	# 布局：战场区在顶部状态与底部按钮之间
	var field: Rect2 = hud.get_field_rect()
	_check(field.size.y > hud.size.y * 0.55 and field.position.y > 100 and field.end.y < hud.size.y - 150, tag + ": field rect sane %s" % field)

	# 无输入也推进：时间流逝、产生伤害与能量
	var start_energy: int = sim.energy["player"]
	var start_unit: String = sim.active["player"]
	_tick(main, 12.0)
	_check(sim.elapsed > 11.0, tag + ": battle advances without input")
	var total_damage := 0
	for id in sim.units:
		total_damage += sim.units[id].max_hp - sim.units[id].hp
	_check(total_damage > 0, tag + ": units deal damage automatically")
	_check(int(sim.energy["player"]) != start_energy, tag + ": energy comes from combat")

	# 能量不足时，命令被拒绝且状态不变
	sim.energy["player"] = 0
	hud.command_requested.emit("swap", "")
	_check(sim.active["player"] == start_unit, tag + ": swap rejected with no energy")
	_check(int(sim.energy["player"]) == 0, tag + ": rejected swap does not spend energy")

	# 等能量足够后，通过 HUD 信号换人
	_wait_for(main, func(): return sim.can_execute("player", "swap")["ok"], 60.0)
	var before_swap: String = sim.active["player"]
	var energy_before: int = sim.energy["player"]
	hud.command_requested.emit("swap", "")
	_check(sim.active["player"] != before_swap and sim.active["player"] != "", tag + ": swap changes active unit")
	_check(int(sim.energy["player"]) == energy_before - sim.get_command_cost("swap"), tag + ": swap spends energy")

	# 改场地：外观（view 的地形）与规则（sim.terrain 及速度倍率）同时变化
	_wait_for(main, func(): return sim.can_execute("player", "terrain", "water")["ok"], 60.0)
	if sim.terrain != "water":
		hud.command_requested.emit("terrain", "water")
		_check(sim.terrain == "water", tag + ": water terrain active in sim")
		_check(is_equal_approx(sim.terrain_speed_multiplier(), 0.8), tag + ": water slows movement")
		_tick(main, 1.0)
		var view: Node = main.get_node("ArenaView")
		var renderer = view.get_terrain_renderer()
		_check(renderer != null, tag + ": terrain renderer exists")

	# 跑到结束：HP 归零 → 倒地 → 胜负 → 结算覆盖层
	_wait_for(main, func(): return sim.is_over, MAX_SECONDS)
	_check(sim.is_over, tag + ": battle ends")
	_check(sim.winner in ["player", "opponent", "draw"], tag + ": winner decided (%s)" % sim.winner)
	_tick(main, 1.0)
	_check(hud.is_overlay_visible(), tag + ": result overlay shown")
	_check(hud.get_result_text() != "", tag + ": result text shown")

	# 重开
	var old_sim = main.sim
	hud.restart_requested.emit()
	_check(main.sim != old_sim and not main.sim.is_over, tag + ": rematch creates fresh sim")
	_tick(main, 2.0)
	_check(not hud.is_overlay_visible(), tag + ": overlay hidden after rematch")

	main.queue_free()
	await process_frame
	print("%s: winner=%s elapsed=%.1fs" % [tag, sim.winner, sim.elapsed])


func _wait_for(main: Node, cond: Callable, max_seconds: float) -> void:
	var waited := 0.0
	while waited < max_seconds and not cond.call():
		_tick(main, 0.5)
		waited += 0.5
