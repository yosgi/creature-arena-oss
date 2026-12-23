extends SceneTree

# 端到端（v2 单人）：实例化应用主场景，从菜单进入单人练习，手动推进时间，
# 经 HUD 的出牌信号走完 护盾 / 换人 / 地形 / 绝招 / 拒绝 / 结算 / 重赛 / 回菜单。
# 分别在"有本地角色素材"与"强制占位角色"两种情况下各跑一整场。
const MAIN_SCENE := "res://scenes/main.tscn"
const DT := 1.0 / 30.0
const MAX_SECONDS := 300.0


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
var seen_events: Dictionary = {}


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		print("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	_run_all.call_deferred()


func _run_all() -> void:
	await _run_match(false)
	await _run_match(true)
	# 音效播放实例由音频线程异步释放：退出前多等几帧，避免 "resources still in use at exit"
	for i in 10:
		await process_frame
	_finish()


func _finish() -> void:
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("PASS test_integration: %d checks" % checks)
		quit(0)
	else:
		printerr("test_integration: %d/%d failed" % [failures.size(), checks])
		quit(1)


func _battle(main: Node) -> Node:
	return main.get_node_or_null("BattleScreen")


# 手动推进：会话（sim）→ 战斗屏分发事件 → 画面 / HUD 动画。事件经 HUD 时顺便记录类型。
func _tick(main: Node, seconds: float) -> void:
	var steps := int(round(seconds / DT))
	for i in steps:
		var battle := _battle(main)
		if battle == null:
			return
		main._process(DT)
		var sim = main.session.sim
		# battle_screen 的 _process 会 drain；这里先窥视事件类型再放回不可行，改为直接分发
		var events: Array = main.session.drain_events()
		for ev in events:
			seen_events[str(ev.get("type", ""))] = true
			battle.arena_view.handle_event(ev)
			battle.hud.handle_event(ev)
		battle.arena_view._process(DT)
		battle.hud._process(DT)
		if sim != main.session.sim:
			return


func _wait_for(main: Node, cond: Callable, max_seconds: float) -> bool:
	var waited := 0.0
	while waited < max_seconds and not cond.call():
		_tick(main, 0.5)
		waited += 0.5
	return cond.call()


func _find_card(sim, kind: String) -> Dictionary:
	for c in sim.get_hand("player"):
		var card: Dictionary = c
		if str(card.get("kind", "")) == kind:
			return card
	return {}


func _balls(sim) -> int:
	return int(sim.get_side_state("player")["pokeballs"])


# 让本方有足够精灵球且手里有指定种类的牌（必要时等待自然抽牌）；返回卡牌或 {}。
func _ready_card(main: Node, kind: String, max_seconds: float) -> Dictionary:
	var sim = main.session.sim
	var ok := _wait_for(main, func(): return sim.is_over or (not _find_card(sim, kind).is_empty()), max_seconds)
	if not ok or sim.is_over:
		return {}
	var card := _find_card(sim, kind)
	var cost: int = sim.get_card_cost(str(card["card_id"]), "player")
	# 资源靠战斗事件积累，测试不等满：直接补足精灵球（只影响本测试的进度，不影响规则路径）
	var st: Dictionary = sim.rules.sides["player"]
	if int(st["pokeballs"]) < cost:
		st["pokeballs"] = cost
	return card


func _run_match(placeholders: bool) -> void:
	var tag := "placeholders" if placeholders else "local_assets"
	seen_events.clear()
	var main: Control = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(main.get_node_or_null("MenuScreen") != null, tag + ": starts on menu")
	main.sprites.force_placeholders = placeholders
	main.start_solo()
	await process_frame
	await process_frame
	var battle := _battle(main)
	_check(battle != null, tag + ": solo opens battle screen")
	if battle == null:
		main.queue_free()
		return
	var hud: Control = battle.hud
	var sim = main.session.sim
	_check(sim != null and not main.session.is_remote(), tag + ": local sim")
	var field: Rect2 = hud.get_field_rect()
	# 8567ac4（v8 开阔战场）：顶部只剩计时与队伍圆点（TOP_H 206 → 62），场地从顶栏下方开始
	_check(field.size.y > hud.size.y * 0.5 and field.position.y > 0.0 and field.end.y < hud.size.y, tag + ": field rect sane %s" % field)

	# 无输入也推进：伤害、资源与手牌由战斗与时间产生
	_tick(main, 12.0)
	_check(sim.elapsed > 11.0, tag + ": battle advances without input")
	var dmg := 0
	for id in sim.units:
		dmg += sim.units[id].max_hp - sim.units[id].hp
	_check(dmg > 0, tag + ": units deal damage automatically")
	# 8567ac4（v8 固定操作）：不再自然抽牌；手牌常驻换人 / 护盾 / 助战 / 进化四个操作
	_check(not seen_events.has("card_drawn"), tag + ": no natural card draws")
	var kinds: Array = []
	for c in sim.get_hand("player"):
		kinds.append(str((c as Dictionary).get("kind", "")))
	for kind in ["swap", "shield", "partner", "evolve"]:
		_check(kinds.has(kind), tag + ": persistent %s action in hand" % kind)
	_check(seen_events.has("projectile_launched"), tag + ": projectiles fired")

	# 拒绝：不在手里的卡 → card_rejected，状态不变
	var balls_before := _balls(sim)
	var hand_before: int = sim.get_hand("player").size()
	var feedback_before: String = hud.get_feedback_text()
	hud.card_play_requested.emit("player_c99999", {})
	# 拒绝是同步的：不推进时间就检查，避免自然回球 / 抽牌造成的抖动（评审 T1）
	_check(_balls(sim) == balls_before and sim.get_hand("player").size() == hand_before, tag + ": bogus card rejected without side effects")
	_tick(main, DT)
	# 战斗屏在出牌后同帧分发事件，拒绝反馈直接体现在 HUD 文案上
	_check(hud.get_feedback_text() != feedback_before, tag + ": rejection shown in HUD (%s)" % hud.get_feedback_text())

	# 精灵球不足 → 拒绝且卡留在手里
	var any_card: Dictionary = {}
	for c in sim.get_hand("player"):
		if str((c as Dictionary).get("kind", "")) != "signature":
			any_card = c
			break
	if not any_card.is_empty():
		var st: Dictionary = sim.rules.sides["player"]
		var saved := int(st["pokeballs"])
		st["pokeballs"] = 0
		hud.card_play_requested.emit(str(any_card["card_id"]), {})
		_check(not _find_card_id(sim, str(any_card["card_id"])).is_empty(), tag + ": card stays in hand with no pokeballs")
		st["pokeballs"] = saved

	# 护盾
	var shield := _ready_card(main, "shield", 60.0)
	if not shield.is_empty():
		var active = sim.get_active_unit("player")
		var b := _balls(sim)
		hud.card_play_requested.emit(str(shield["card_id"]), {"unit_id": active.id})
		_check(active.shield_time_left > 0.0, tag + ": shield applied")
		_check(_balls(sim) == b - sim.config.card("shield").get("cost", 1), tag + ": shield spends pokeballs")

	# 换人
	var swap := _ready_card(main, "swap", 90.0)
	# v3 击倒更快：等在场单位入场完成（不处于 entering / channeling）再换人，避免 swap_in_progress
	_wait_for(main, func():
		var a = sim.get_active_unit("player")
		return sim.is_over or (a != null and a.state != "entering" and a.state != "channeling"), 10.0)
	if not swap.is_empty() and not _find_card_id(sim, str(swap["card_id"])).is_empty() and sim.get_swap_target("player") != "" and not sim.is_over:
		var before: String = sim.active["player"]
		hud.card_play_requested.emit(str(swap["card_id"]), {"unit_id": sim.get_swap_target("player")})
		_check(sim.active["player"] != before, tag + ": swap card changes active unit")

	# 地形
	var terrain := _ready_card(main, "terrain", 90.0)
	if not terrain.is_empty():
		var arg: String = str(terrain["arg"])
		if sim.terrain != arg:
			hud.card_play_requested.emit(str(terrain["card_id"]), {"point": Vector2(240, 300)})
			_check(sim.terrain == arg, tag + ": terrain card changes field to " + arg)
			_tick(main, 1.0)
			_check(battle.arena_view.get_terrain_renderer() != null, tag + ": terrain renderer exists")

	# 绝招：等在场宝可梦蓄满，瞄准敌方在场单位
	var sig_ok := _wait_for(main, func():
		if sim.is_over:
			return true
		var a = sim.get_active_unit("player")
		for c in sim.get_hand("player"):
			var card: Dictionary = c
			if str(card.get("kind", "")) == "signature" and a != null and str(card.get("unit_id", "")) == a.id and a.state != "entering":
				return true
		return false, 90.0)
	if sig_ok and not sim.is_over:
		var a = sim.get_active_unit("player")
		var foe = sim.get_active_unit("opponent")
		var sig_card: Dictionary = {}
		for c in sim.get_hand("player"):
			if str((c as Dictionary).get("kind", "")) == "signature" and str((c as Dictionary).get("unit_id", "")) == a.id:
				sig_card = c
		var st2: Dictionary = sim.rules.sides["player"]
		st2["pokeballs"] = maxi(int(st2["pokeballs"]), sim.get_card_cost(str(sig_card["card_id"]), "player"))
		var aim: Vector2 = foe.position if foe != null else Vector2(240, 120)
		hud.card_play_requested.emit(str(sig_card["card_id"]), {"point": aim})
		_check(sim.telegraphs.size() > 0, tag + ": signature telegraph appears")
		_check(a.state == "channeling", tag + ": caster channels")
		_wait_for(main, func(): return seen_events.has("signature_resolved") or seen_events.has("signature_cancelled"), 5.0)
		_check(seen_events.has("signature_resolved") or seen_events.has("signature_cancelled"), tag + ": signature resolves")
	else:
		_check(sim.is_over, tag + ": signature became ready before battle end")

	# 跑到结束：结算覆盖层
	_wait_for(main, func(): return sim.is_over, MAX_SECONDS)
	_check(sim.is_over, tag + ": battle ends")
	_check(sim.winner in ["player", "opponent", "draw"], tag + ": winner decided (%s)" % sim.winner)
	_tick(main, 1.0)
	_check(hud.is_overlay_visible(), tag + ": result overlay shown")

	# 重赛 → 新 sim；回菜单
	var old_sim = sim
	hud.restart_requested.emit()
	await process_frame
	_check(main.session != null and main.session.sim != old_sim and not main.session.sim.is_over, tag + ": rematch creates fresh sim")
	var battle2 := _battle(main)
	if battle2 != null:
		battle2.hud.exit_requested.emit()
	await process_frame
	await process_frame
	_check(main.get_node_or_null("MenuScreen") != null, tag + ": exit returns to menu")

	print("%s: winner=%s elapsed=%.1fs events=%d types" % [tag, old_sim.winner, old_sim.elapsed, seen_events.size()])
	main.queue_free()
	await process_frame


func _find_card_id(sim, card_id: String) -> Dictionary:
	for c in sim.get_hand("player"):
		if str((c as Dictionary).get("card_id", "")) == card_id:
			return c
	return {}
