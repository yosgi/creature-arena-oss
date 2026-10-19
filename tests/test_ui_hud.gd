extends SceneTree

# 移动端 HUD 的 headless 测试：布局、按钮命中、战场穿透、触摸去重、事件反馈、结束覆盖层。
# 运行：godot --headless --path . -s res://tests/test_ui_hud.gd

const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const MockSim := preload("res://tests/ui_mock_sim.gd")

var _failures: Array[String] = []
var _checks := 0
var _requests: Array = []
var _restarts := 0
var _layouts: Array = []
var _below_clicks := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_layout_sizes()
	await _test_input_in_viewport()
	_test_button_info_from_sim()
	_test_event_feedback()
	if _failures.is_empty():
		print("test_ui_hud: ALL %d CHECKS PASSED" % _checks)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL: ", f)
		printerr("test_ui_hud: %d / %d checks failed" % [_failures.size(), _checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)


# ---------------------------------------------------------------- 布局

func _make_hud(sz: Vector2) -> Control:
	var hud: Control = BattleHud.new()
	hud.size = sz
	return hud


func _test_layout_sizes() -> void:
	for sz in [Vector2(720, 1280), Vector2(720, 1600), Vector2(720, 1100), Vector2(360, 640), Vector2(1280, 720)]:
		var hud := _make_hud(sz)
		hud.setup(MockSim.new())
		hud.call("_update_layout")
		var field: Rect2 = hud.get_field_rect()
		var tag := "%dx%d" % [int(sz.x), int(sz.y)]
		var s: float = minf(sz.x / 720.0, sz.y / 1280.0)
		_check(field.size.x > 0.0 and field.size.y > 0.0, tag + " field rect non-empty")
		_check(is_equal_approx(field.position.y, 206.0 * s), tag + " field starts below top band")
		_check(field.position.y >= sz.y * 0.10 and field.position.y <= sz.y * 0.20, tag + " top area 10-20%% of height (got %.1f)" % field.position.y)
		_check(field.end.y <= sz.y, tag + " field inside screen")
		var top_y: float = sz.y
		for id in ["swap", "grass", "water"]:
			var r: Rect2 = hud.get_button_rect(id)
			_check(r.size.y >= 90.0 * s - 0.01, tag + " button %s >= 90 logical px tall" % id)
			_check(r.position.y >= field.end.y, tag + " button %s below field" % id)
			_check(r.end.y <= sz.y and r.position.x >= 0.0 and r.end.x <= sz.x, tag + " button %s on screen" % id)
			top_y = minf(top_y, r.position.y)
		_check(not hud.get_button_rect("swap").intersects(hud.get_button_rect("grass")), tag + " swap/grass no overlap")
		_check(not hud.get_button_rect("grass").intersects(hud.get_button_rect("water")), tag + " grass/water no overlap")
		if sz == Vector2(720, 1280):
			# 基准尺寸：战场约 64%，顶部约 16%，底部约 19.5%
			_check(field.size.y >= 1280.0 * 0.60, "720x1280 field >= 60% height")
			_check(field.position.y < 220.0 and sz.y - field.end.y <= 260.0, "720x1280 top/bottom bands reasonable")
		hud.free()


# ---------------------------------------------------------------- 输入（经真实 Viewport GUI 路由）

func _test_input_in_viewport() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(720, 1280)
	vp.gui_disable_input = false
	root.add_child(vp)
	# 下层 Control 模拟战场画面层接收点击，验证穿透
	var below := Control.new()
	below.mouse_filter = Control.MOUSE_FILTER_STOP
	below.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	below.gui_input.connect(_on_below_input)
	vp.add_child(below)
	var hud: Control = BattleHud.new()
	hud.layout_changed.connect(func(r: Rect2) -> void: _layouts.append(r))
	vp.add_child(hud)
	await process_frame
	var sim = MockSim.new()
	hud.setup(sim)
	hud.command_requested.connect(func(c: String, a: String) -> void: _requests.append([c, a]))
	hud.restart_requested.connect(func() -> void: _restarts += 1)

	_check(hud.size == Vector2(720, 1280), "hud fills viewport (got %s)" % str(hud.size))
	_check(not _layouts.is_empty(), "layout_changed emitted")
	var field: Rect2 = hud.get_field_rect()

	# 三个按钮：鼠标点击发出对应命令（能量不足时也发）
	var expected := {"swap": ["swap", ""], "grass": ["terrain", "grass"], "water": ["terrain", "water"]}
	for id in ["swap", "grass", "water"]:
		_requests.clear()
		var c: Vector2 = hud.get_button_rect(id).get_center()
		_click_mouse(vp, c)
		_check(_requests.size() == 1, "%s click emits once (got %d)" % [id, _requests.size()])
		if _requests.size() == 1:
			_check(_requests[0] == expected[id], "%s click emits %s (got %s)" % [id, str(expected[id]), str(_requests[0])])

	# 战场区：HUD 不拦截、不发信号，下层收到
	_requests.clear()
	_below_clicks = 0
	_click_mouse(vp, field.get_center())
	_click_touch(vp, field.get_center() + Vector2(40, 60))
	_check(_requests.is_empty(), "field click does not emit command")
	_check(_below_clicks >= 2, "field clicks pass through to node below (got %d)" % _below_clicks)
	_check(not hud.call("_has_point", field.get_center()), "_has_point false in field")
	_check(hud.call("_has_point", hud.get_button_rect("swap").get_center()), "_has_point true on button")

	# 按钮区点击不应漏到下层
	_below_clicks = 0
	_click_mouse(vp, hud.get_button_rect("grass").get_center())
	_check(_below_clicks == 0, "button click not leaked below")

	# 触摸 + 模拟鼠标（emulate_mouse_from_touch）只触发一次；随后的第二次真实触摸仍然有效
	_requests.clear()
	var sc: Vector2 = hud.get_button_rect("swap").get_center()
	_click_touch(vp, sc)
	_click_mouse(vp, sc, -1)
	_check(_requests.size() == 1, "touch + emulated mouse triggers once (got %d)" % _requests.size())
	_click_touch(vp, sc)
	_click_mouse(vp, sc, -1)
	_check(_requests.size() == 2, "second tap triggers again (got %d)" % _requests.size())

	# 结束：覆盖层出现并拦截全部输入，REMATCH 发 restart_requested
	hud.handle_event({"type": "battle_ended", "time": 95.0, "winner": "player", "reason": "knockout"})
	_check(hud.is_overlay_visible(), "overlay visible after battle_ended")
	_check(hud.get_result_text() == "VICTORY|KNOCKOUT", "result text VICTORY|KNOCKOUT (got %s)" % hud.get_result_text())
	_requests.clear()
	_below_clicks = 0
	_click_mouse(vp, field.get_center())
	_click_mouse(vp, hud.get_button_rect("water").get_center())
	_check(_requests.is_empty(), "overlay blocks command buttons")
	_check(_below_clicks == 0, "overlay blocks field passthrough")
	_check(_restarts == 0, "no restart before tapping REMATCH")
	_click_touch(vp, hud.get_rematch_rect().get_center())
	_click_mouse(vp, hud.get_rematch_rect().get_center(), -1)
	_check(_restarts == 1, "REMATCH emits restart_requested once (got %d)" % _restarts)
	# 重新 setup 后覆盖层消失
	hud.setup(MockSim.new())
	_check(not hud.is_overlay_visible(), "setup() hides overlay")

	# 尺寸变化发 layout_changed
	_layouts.clear()
	vp.size = Vector2i(720, 1600)
	await process_frame
	_check(not _layouts.is_empty(), "layout_changed emitted on resize")
	if not _layouts.is_empty():
		var r: Rect2 = _layouts[_layouts.size() - 1]
		_check(is_equal_approx(r.end.y, 1600.0 - 250.0), "resized field rect bottom (got %s)" % str(r))
	vp.queue_free()
	await process_frame


func _on_below_input(ev: InputEvent) -> void:
	if (ev is InputEventMouseButton and ev.pressed) or (ev is InputEventScreenTouch and ev.pressed):
		_below_clicks += 1


func _click_mouse(vp: SubViewport, pos: Vector2, device: int = 0) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.device = device
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		vp.push_input(ev, true)


func _click_touch(vp: SubViewport, pos: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventScreenTouch.new()
		ev.index = 0
		ev.pressed = pressed
		ev.position = pos
		vp.push_input(ev, true)


# ---------------------------------------------------------------- 按钮状态来自 sim

func _test_button_info_from_sim() -> void:
	var hud := _make_hud(Vector2(720, 1280))
	var cfg: Dictionary = _load_config()
	# 改费用，确认按钮文字不写死
	cfg["commands"]["swap"]["cost"] = 17
	cfg["commands"]["terrain"]["cost"] = 23
	cfg["energy"]["start"] = 0
	var sim = MockSim.new(cfg)
	hud.setup(sim)
	var swap: Dictionary = hud.get_button_state("swap")
	var grass: Dictionary = hud.get_button_state("grass")
	_check(str(swap["cost_text"]) == "17 ENERGY", "swap cost text from sim (got %s)" % str(swap["cost_text"]))
	_check(str(grass["cost_text"]) == "23 ENERGY", "grass cost text from sim (got %s)" % str(grass["cost_text"]))
	_check(not bool(swap["ok"]) and str(swap["status"]) == "LOW ENERGY", "swap low energy status (got %s)" % str(swap["status"]))

	sim.energy["player"] = 80
	swap = hud.get_button_state("swap")
	_check(bool(swap["ok"]), "swap available with energy")
	_check(str(swap["status"]) == "IN: SQUIRTLE", "swap shows bench name (got %s)" % str(swap["status"]))
	var water: Dictionary = hud.get_button_state("water")
	_check(str(water["status"]) == "LASTS 15S", "terrain shows duration (got %s)" % str(water["status"]))

	sim.execute_command("player", "swap", "")
	swap = hud.get_button_state("swap")
	_check(not bool(swap["ok"]) and str(swap["status"]).begins_with("COOLDOWN"), "swap cooldown status (got %s)" % str(swap["status"]))
	_check(float(swap["cooldown_frac"]) > 0.9, "cooldown progress near full right after swap")
	sim.advance(2.5)
	swap = hud.get_button_state("swap")
	_check(str(swap["status"]) == "COOLDOWN 2.5S", "cooldown countdown text (got %s)" % str(swap["status"]))
	_check(absf(float(swap["cooldown_frac"]) - 0.5) < 0.01, "cooldown progress halfway")

	sim.execute_command("player", "terrain", "grass")
	grass = hud.get_button_state("grass")
	_check(str(grass["status"]) == "COOLDOWN 8.0S", "terrain cooldown shared (got %s)" % str(grass["status"]))
	sim.cooldowns["player"]["terrain"] = 0.0
	grass = hud.get_button_state("grass")
	_check(str(grass["status"]) == "ACTIVE", "same terrain shows ACTIVE (got %s)" % str(grass["status"]))

	# 后备全部倒地 → NO BENCH
	sim.cooldowns["player"]["swap"] = 0.0
	for u in sim.get_bench_units("player"):
		u.hp = 0
		u.state = "fainted"
	swap = hud.get_button_state("swap")
	_check(str(swap["status"]) == "NO BENCH", "no bench status (got %s)" % str(swap["status"]))
	hud.free()


func _load_config() -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle_config.json"))
	var d: Dictionary = parsed
	return d


# ---------------------------------------------------------------- 事件反馈

func _test_event_feedback() -> void:
	var hud := _make_hud(Vector2(720, 1280))
	var sim = MockSim.new()
	hud.setup(sim)
	_check(hud.get_feedback_text() == "AUTO BATTLE", "default feedback")

	# 能量不足被拒 → 文案 + 抖动
	sim.execute_command("player", "terrain", "water")
	_feed(hud, sim)
	_check(hud.get_feedback_text() == "NOT ENOUGH ENERGY", "rejected feedback (got %s)" % hud.get_feedback_text())
	_check(hud.get("_shake_start").has("water"), "rejected button shakes")

	sim.energy["player"] = 100
	sim.execute_command("player", "swap", "")
	_feed(hud, sim)
	_check(hud.get_feedback_text() == "SWAPPED TO SQUIRTLE", "swap feedback (got %s)" % hud.get_feedback_text())
	sim.execute_command("player", "swap", "")
	_feed(hud, sim)
	_check(hud.get_feedback_text() == "SWAP ON COOLDOWN", "cooldown feedback (got %s)" % hud.get_feedback_text())
	sim.execute_command("player", "terrain", "grass")
	_feed(hud, sim)
	_check(hud.get_feedback_text() == "GRASS FIELD: GRASS MOVES X1.5, ACTIVE UNITS HEAL 2% HP/S", "grass feedback (got %s)" % hud.get_feedback_text())

	sim.energy["opponent"] = 100
	sim.execute_command("opponent", "terrain", "water")
	_feed(hud, sim)
	_check(hud.get_feedback_text() == "RIVAL SET WATER FIELD", "rival terrain feedback (got %s)" % hud.get_feedback_text())
	sim.execute_command("opponent", "swap", "")
	_feed(hud, sim)
	_check(hud.get_feedback_text() == "RIVAL SWAPPED TO BULBASAUR", "rival swap feedback (got %s)" % hud.get_feedback_text())
	# 对手被拒不在玩家反馈里刷屏
	sim.execute_command("opponent", "swap", "")
	_feed(hud, sim)
	_check(hud.get_feedback_text() == "RIVAL SWAPPED TO BULBASAUR", "rival rejection ignored")

	hud.handle_event({"type": "unit_fainted", "time": 1.0, "unit_id": "player_1", "side": "player"})
	_check(hud.get_feedback_text() == "SQUIRTLE FAINTED", "faint feedback (got %s)" % hud.get_feedback_text())
	hud.handle_event({"type": "unit_swapped", "time": 1.0, "side": "player", "out_id": "player_1", "in_id": "player_0", "forced": true})
	_check(hud.get_feedback_text() == "SQUIRTLE DOWN • PIKACHU SENT OUT", "forced swap feedback (got %s)" % hud.get_feedback_text())
	hud.handle_event({"type": "terrain_expired", "time": 1.0, "terrain": "water"})
	_check(hud.get_feedback_text() == "WATER FIELD EXPIRED", "terrain expired feedback (got %s)" % hud.get_feedback_text())

	# 能量增长动画：显示值逐步追上
	sim.energy["player"] = 10
	hud.call("_process", 5.0)
	sim.energy["player"] = 90
	hud.handle_event({"type": "energy_changed", "time": 1.0, "side": "player", "energy": 90, "delta": 80, "reason": "hit_dealt"})
	hud.call("_process", 0.1)
	var shown: float = hud.get("_shown_energy")
	_check(shown > 10.0 and shown < 90.0, "energy bar animates (shown %.1f)" % shown)
	hud.call("_process", 3.0)
	shown = hud.get("_shown_energy")
	_check(is_equal_approx(shown, 90.0), "energy bar reaches target (shown %.1f)" % shown)

	# 反馈若干秒后回到默认
	_check(hud.get_feedback_text() == "AUTO BATTLE", "feedback reverts to default (got %s)" % hud.get_feedback_text())

	hud.handle_event({"type": "battle_ended", "time": 180.0, "winner": "draw", "reason": "time_limit"})
	_check(hud.get_result_text() == "DRAW|TIME UP", "draw/time up result (got %s)" % hud.get_result_text())
	hud.handle_event({"type": "battle_ended", "time": 50.0, "winner": "opponent", "reason": "knockout"})
	_check(hud.get_result_text() == "DEFEAT|KNOCKOUT", "defeat result (got %s)" % hud.get_result_text())
	hud.free()


func _feed(hud: Control, sim) -> void:
	for ev in sim.drain_events():
		hud.handle_event(ev)
