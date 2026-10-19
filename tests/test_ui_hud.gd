extends SceneTree

# 移动端 HUD（v2）的 headless 测试：godot --headless --path . -s res://tests/test_ui_hud.gd
# 输入全部经 SubViewport.push_input 走真实 GUI 路由（触摸焦点 / 鼠标焦点），ArenaView 为真实画面层：
#   布局；四种牌拖到合法目标的 card_play_requested 与 target；非法落点 / 拖回手牌区不发信号且卡回手；轻点出说明；
#   opponent 视角拖绝招得到翻转后的世界坐标；触摸 + 模拟鼠标不重复出牌；被拒抖动与文案；事件文案；
#   结算覆盖层 solo / duo 按钮；状态横幅；战场穿透；360×640 文字下限；全程零 error/warning。

const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const MockSim := preload("res://tests/ui_mock_sim.gd")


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


var _failures: Array[String] = []
var _checks := 0
var _requests: Array = []
var _restarts := 0
var _exits := 0
var _layouts: Array = []
var _below_clicks := 0
var _apply_to_sim := true
var logger := CaptureLogger.new()

# 当前测试场景
var vp: SubViewport
var hud: Control
var view: Node2D
var sim


func _initialize() -> void:
	OS.add_logger(logger)
	_run.call_deferred()


func _run() -> void:
	_test_layout_sizes()
	await _test_drag_each_kind()
	await _test_illegal_and_cancel()
	await _test_opponent_flip()
	await _test_touch_mouse_dedupe()
	await _test_rejection()
	await _test_overlay_and_passthrough()
	_test_event_feedback()
	await _test_font_floor()
	OS.remove_logger(logger)
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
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


# ---------------------------------------------------------------- 场景搭建

func _setup_scene(sz: Vector2i, viewer: String) -> void:
	vp = SubViewport.new()
	vp.size = sz
	vp.gui_disable_input = false
	root.add_child(vp)
	# 下层 Control 模拟战场画面层接收点击，验证穿透
	var below := Control.new()
	below.mouse_filter = Control.MOUSE_FILTER_STOP
	below.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	below.gui_input.connect(_on_below_input)
	vp.add_child(below)
	view = ArenaView.new()
	vp.add_child(view)
	hud = BattleHud.new()
	hud.layout_changed.connect(func(r: Rect2) -> void: _layouts.append(r))
	vp.add_child(hud)
	await process_frame
	sim = MockSim.new()
	view.setup(sim, null)
	view.set_viewer_side(viewer)
	hud.setup(sim, viewer)
	hud.set_arena_view(view)
	hud.card_play_requested.connect(_on_request)
	hud.restart_requested.connect(func() -> void: _restarts += 1)
	hud.exit_requested.connect(func() -> void: _exits += 1)
	_requests.clear()
	await process_frame


func _teardown() -> void:
	vp.queue_free()
	await process_frame


func _on_request(card_id: String, target: Dictionary) -> void:
	_requests.append([card_id, target])
	if _apply_to_sim:
		sim.play_card(hud.viewer_side, card_id, target)
		for ev in sim.drain_events():
			hud.handle_event(ev)
			view.handle_event(ev)


func _on_below_input(ev: InputEvent) -> void:
	if (ev is InputEventMouseButton and ev.pressed) or (ev is InputEventScreenTouch and ev.pressed):
		_below_clicks += 1


# 测试步骤之间清空去重记录（真实时间间隔太短，会把相邻步骤误判为同一次触摸）
func _settle() -> void:
	hud.set("_last_press", {"kind": "", "ms": -100000, "pos": Vector2.ZERO})
	hud.set("_last_release", {"kind": "", "ms": -100000, "pos": Vector2.ZERO})
	hud.set("_ignored_kind", "")
	await process_frame


func _card_id(def_id: String) -> String:
	for c in sim.get_hand(hud.viewer_side):
		if str(c["def_id"]) == def_id:
			return str(c["card_id"])
	return ""


# ---------------------------------------------------------------- 输入辅助

func _touch(pos: Vector2, pressed: bool, idx: int = 0) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.pressed = pressed
	ev.position = pos
	vp.push_input(ev, true)


func _touch_move(pos: Vector2, rel: Vector2, idx: int = 0) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = pos
	ev.relative = rel
	vp.push_input(ev, true)


func _mouse(pos: Vector2, pressed: bool, device: int = 0) -> void:
	var ev := InputEventMouseButton.new()
	ev.device = device
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	vp.push_input(ev, true)


func _mouse_move(pos: Vector2, rel: Vector2, device: int = 0) -> void:
	var ev := InputEventMouseMotion.new()
	ev.device = device
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(ev, true)


# 拖拽：按下 → 6 步移动 → 松开；mode = "touch" | "mouse"
func _drag(from: Vector2, to: Vector2, mode: String) -> void:
	if mode == "touch":
		_touch(from, true)
	else:
		_mouse(from, true)
	var prev := from
	for i in range(1, 7):
		var p := from.lerp(to, float(i) / 6.0)
		if mode == "touch":
			_touch_move(p, p - prev)
		else:
			_mouse_move(p, p - prev)
		prev = p
	await process_frame
	if mode == "touch":
		_touch(to, false)
	else:
		_mouse(to, false)
	await process_frame


# ---------------------------------------------------------------- 布局

func _test_layout_sizes() -> void:
	for sz in [Vector2(720, 1280), Vector2(720, 1600), Vector2(720, 1100), Vector2(360, 640), Vector2(1280, 720)]:
		var h: Control = BattleHud.new()
		h.size = sz
		h.setup(MockSim.new())
		h.call("_update_layout")
		var field: Rect2 = h.get_field_rect()
		var tag := "%dx%d" % [int(sz.x), int(sz.y)]
		var s: float = minf(sz.x / 720.0, sz.y / 1280.0)
		_check(field.size.x > 0.0 and field.size.y > 0.0, tag + " field rect non-empty")
		_check(is_equal_approx(field.position.y, 206.0 * s), tag + " field starts below top band")
		_check(field.end.y <= sz.y, tag + " field inside screen")
		var rects: Array[Rect2] = [h.get_signature_slot_rect()]
		for i in 4:
			rects.append(h.get_hand_slot_rect(i))
		for i in rects.size():
			var r: Rect2 = rects[i]
			_check(r.size.y >= 170.0 * s - 0.01, tag + " card slot %d tall enough" % i)
			_check(r.size.x >= 100.0 * s, tag + " card slot %d wide enough (%.1f)" % [i, r.size.x])
			_check(r.position.y >= field.end.y and r.end.y <= sz.y and r.position.x >= 0.0 and r.end.x <= sz.x, tag + " card slot %d on screen below field" % i)
			for j in range(i + 1, rects.size()):
				_check(not r.intersects(rects[j]), tag + " slots %d/%d no overlap" % [i, j])
		var bottom_pad: float = sz.y - h.get_signature_slot_rect().end.y
		_check(bottom_pad >= 16.0 * s, tag + " cards keep bottom safe margin")
		if sz == Vector2(720, 1280):
			_check(field.size.y >= 1280.0 * 0.55, "720x1280 field >= 55% height")
		h.free()


# ---------------------------------------------------------------- 拖拽每种牌

func _test_drag_each_kind() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	_check(hud.size == Vector2(720, 1280), "hud fills viewport (got %s)" % str(hud.size))
	_check(not _layouts.is_empty(), "layout_changed emitted")
	_check(view.field_rect == hud.get_field_rect(), "set_arena_view syncs field rect")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	sim.give_card("player", "swap")
	sim.give_card("player", "shield")
	sim.give_card("player", "terrain_grass")
	var sig: Dictionary = sim.grant_signature("player_0")
	for ev in sim.drain_events():
		hud.handle_event(ev)
	await process_frame

	# swap → 目标条中的后备头像（单手：紧贴手牌区上方）
	var cid := _card_id("swap")
	var chips: Array = hud.get_drop_chips("swap")
	_check(chips.size() == 1 and str(chips[0]["unit_id"]) == "player_1", "swap chips list alive bench (got %s)" % str(chips))
	var chip_rect: Rect2 = chips[0]["rect"]
	_check(chip_rect.end.y <= hud.get_field_rect().end.y and chip_rect.position.y >= hud.get_field_rect().end.y - 160.0, "swap chips sit at field bottom (thumb reach)")
	await _settle()
	await _drag(hud.get_card_rect(cid).get_center(), chip_rect.get_center(), "touch")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": "player_1"}], "swap to chip -> unit_id player_1 (got %s)" % str(_requests))
	_check(view.get_aim_preview().is_empty(), "preview cleared after drop")

	# swap → 战场上本方在场单位附近（默认后备）。上一步已换人：在场 player_1，后备 player_0
	sim.settle()
	sim.give_card("player", "swap")
	for ev in sim.drain_events():
		hud.handle_event(ev)
		view.handle_event(ev)
	await process_frame
	await process_frame
	_requests.clear()
	cid = _card_id("swap")
	var act_screen: Vector2 = view.get_unit_screen_position(str(sim.active["player"]))
	await _settle()
	await _drag(hud.get_card_rect(cid).get_center(), act_screen + Vector2(20, -30), "mouse")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": "player_0"}], "swap onto own active -> default bench (got %s)" % str(_requests))
	sim.settle()

	# shield → 本方在场单位
	_requests.clear()
	cid = _card_id("shield")
	act_screen = view.get_unit_screen_position(str(sim.active["player"]))
	await _settle()
	await _drag(hud.get_card_rect(cid).get_center(), act_screen, "touch")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": str(sim.active["player"])}], "shield onto own active (got %s)" % str(_requests))

	# shield → 顶部 YOU 状态卡
	sim.give_card("player", "shield")
	sim.set_pokeballs("player", 5)
	for ev in sim.drain_events():
		hud.handle_event(ev)
	await process_frame
	_requests.clear()
	cid = _card_id("shield")
	await _settle()
	await _drag(hud.get_card_rect(cid).get_center(), hud.get_status_card_rect("you").get_center(), "mouse")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": str(sim.active["player"])}], "shield onto YOU card (got %s)" % str(_requests))

	# terrain → 战场任意点
	_requests.clear()
	cid = _card_id("terrain_grass")
	var ar: Rect2 = view.get_arena_screen_rect()
	var tp := ar.position + ar.size * Vector2(0.3, 0.25)
	await _settle()
	await _drag(hud.get_card_rect(cid).get_center(), tp, "touch")
	_check(_requests.size() == 1 and str(_requests[0][0]) == cid, "terrain emits once (got %s)" % str(_requests))
	if _requests.size() == 1:
		var tgt: Dictionary = _requests[0][1]
		_check(tgt.has("point") and (tgt["point"] as Vector2).distance_to(view.screen_to_world(tp)) < 0.01, "terrain target point = screen_to_world (got %s)" % str(tgt))

	# signature → 战场某点；拖动途中画面出现绝招预览
	sim.set_pokeballs("player", 5)
	sim.settle()
	_requests.clear()
	# 换人后在场的是 player_1：重新给在场单位一张绝招
	sig = sim.grant_signature(str(sim.active["player"]))
	for ev in sim.drain_events():
		hud.handle_event(ev)
	await process_frame
	cid = str(sig["card_id"])
	_check(hud.get_card_rect(cid) == hud.get_signature_slot_rect(), "active signature card sits in signature slot")
	var sp := ar.position + ar.size * Vector2(0.62, 0.3)
	await _settle()
	_mouse(hud.get_card_rect(cid).get_center(), true)
	_mouse_move(sp + Vector2(0, 40), sp + Vector2(0, 40) - hud.get_card_rect(cid).get_center())
	_mouse_move(sp, Vector2(0, -40))
	await process_frame
	_check(hud.is_dragging(), "signature drag in progress")
	var pv: Dictionary = view.get_aim_preview()
	_check(str(pv.get("kind", "")) == "signature" and str(pv.get("unit_id", "")) == str(sim.active["player"]) and bool(pv.get("valid", false)), "signature drag shows valid preview (got %s)" % str(pv))
	_check(not view.get_aim_shape().is_empty(), "signature preview shape computed")
	_mouse(sp, false)
	await process_frame
	_check(_requests.size() == 1 and str(_requests[0][0]) == cid, "signature emits once (got %s)" % str(_requests))
	if _requests.size() == 1:
		var tgt2: Dictionary = _requests[0][1]
		_check((tgt2.get("point", Vector2(-1, -1)) as Vector2).distance_to(view.screen_to_world(sp)) < 0.01, "signature target point (got %s)" % str(tgt2))
	_check(not sim.telegraphs.is_empty(), "mock started telegraph from HUD request")
	await _teardown()


# ---------------------------------------------------------------- 非法落点 / 取消 / 轻点

func _test_illegal_and_cancel() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	sim.give_card("player", "shield")
	sim.give_card("player", "swap")
	for ev in sim.drain_events():
		hud.handle_event(ev)
	await process_frame
	var ar: Rect2 = view.get_arena_screen_rect()
	var cid := _card_id("shield")
	var slot: Rect2 = hud.get_card_rect(cid)
	# 护盾拖到远离本方单位的空地（对方半场左上角）→ 非法
	var far := ar.position + Vector2(20, 20)
	await _settle()
	await _drag(slot.get_center(), far, "touch")
	_check(_requests.is_empty(), "shield on empty field emits nothing")
	_check(not hud.is_dragging(), "drag ended")
	_check((hud.get("_flyback") as Dictionary).has(cid), "card flies back after illegal drop")
	_check(view.get_aim_preview().is_empty(), "preview cleared after illegal drop")
	for i in 20:
		await process_frame
	hud.call("_process", 0.5)
	_check(hud.get_card_rect(cid) == slot, "card back in its slot")
	# 拖回手牌区 → 取消
	await _settle()
	await _drag(slot.get_center(), slot.get_center() + Vector2(150, -20), "mouse")
	_check(_requests.is_empty(), "drag back into hand area emits nothing")
	# 换人牌拖到战场空地（不在单位附近、不在目标条）→ 非法
	var scid := _card_id("swap")
	await _settle()
	await _drag(hud.get_card_rect(scid).get_center(), ar.position + Vector2(ar.size.x * 0.5, 30), "touch")
	_check(_requests.is_empty(), "swap on empty field emits nothing")
	# 轻点：显示说明，不出牌
	await _settle()
	_touch(slot.get_center(), true)
	_touch(slot.get_center(), false)
	await process_frame
	_check(_requests.is_empty(), "tap does not play")
	var tip: Dictionary = hud.get("_tip")
	_check(not tip.is_empty() and str(tip.get("title", "")).begins_with("SHIELD"), "tap shows card tip (got %s)" % str(tip))
	await _teardown()


# ---------------------------------------------------------------- opponent 视角

func _test_opponent_flip() -> void:
	await _setup_scene(Vector2i(720, 1280), "opponent")
	sim.clear_hand("opponent")
	sim.set_pokeballs("opponent", 5)
	var sig: Dictionary = sim.grant_signature("opponent_0")
	sim.give_card("opponent", "swap")
	for ev in sim.drain_events():
		hud.handle_event(ev)
	await process_frame
	_check(hud.get_card_rect(str(sig["card_id"])) == hud.get_signature_slot_rect(), "opponent viewer: own signature in slot")
	var ar: Rect2 = view.get_arena_screen_rect()
	# 本方（opponent）在场单位显示在屏幕下半部
	var own_screen: Vector2 = view.get_unit_screen_position("opponent_0")
	_check(own_screen.y > ar.get_center().y, "opponent viewer: own unit shown in lower half (%s)" % own_screen)
	var sp := ar.position + ar.size * Vector2(0.25, 0.2)
	await _settle()
	await _drag(hud.get_card_rect(str(sig["card_id"])).get_center(), sp, "touch")
	_check(_requests.size() == 1, "opponent signature emits once (got %d)" % _requests.size())
	if _requests.size() == 1:
		var pt: Vector2 = (_requests[0][1] as Dictionary).get("point", Vector2(-1, -1))
		var expect: Vector2 = Vector2(480, 576) - (sp - ar.position) / view.view_scale
		_check(pt.distance_to(expect) < 0.01, "opponent: flipped world point %s expect %s" % [pt, expect])
		# 屏幕左上方 → 世界右下方（player 半场）
		_check(pt.x > 240.0 and pt.y > 288.0, "opponent: upper-left screen maps to world lower-right")
	# swap 目标条列出 opponent 的后备
	var chips: Array = hud.get_drop_chips("swap")
	_check(chips.size() == 1 and str(chips[0]["unit_id"]) == "opponent_1", "opponent: swap chips list own bench")
	_requests.clear()
	await _settle()
	await _drag(hud.get_card_rect(_card_id("swap")).get_center(), (chips[0]["rect"] as Rect2).get_center(), "mouse")
	_check(_requests.size() == 1 and (_requests[0][1] as Dictionary) == {"unit_id": "opponent_1"}, "opponent: swap target (got %s)" % str(_requests))
	await _teardown()


# ---------------------------------------------------------------- 触摸 + 模拟鼠标

func _test_touch_mouse_dedupe() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	var ar: Rect2 = view.get_arena_screen_rect()
	for order: String in ["touch_first", "mouse_first"]:
		sim.clear_hand("player")
		sim.set_pokeballs("player", 5)
		var c: Dictionary = sim.give_card("player", "terrain_water")
		for ev in sim.drain_events():
			hud.handle_event(ev)
		await process_frame
		_requests.clear()
		await _settle()
		var from: Vector2 = hud.get_card_rect(str(c["card_id"])).get_center()
		var to := ar.get_center()
		if order == "touch_first":
			_touch(from, true)
			_mouse(from, true, -1)
		else:
			_mouse(from, true, -1)
			_touch(from, true)
		var prev := from
		for i in range(1, 6):
			var p := from.lerp(to, float(i) / 5.0)
			if order == "touch_first":
				_touch_move(p, p - prev)
				_mouse_move(p, p - prev, -1)
			else:
				_mouse_move(p, p - prev, -1)
				_touch_move(p, p - prev)
			prev = p
		await process_frame
		if order == "touch_first":
			_touch(to, false)
			_mouse(to, false, -1)
		else:
			_mouse(to, false, -1)
			_touch(to, false)
		await process_frame
		_check(_requests.size() == 1, "%s: touch + emulated mouse plays once (got %d)" % [order, _requests.size()])
		_check(not hud.is_dragging(), "%s: no lingering drag" % order)
	# 紧接着的第二次真实拖拽仍然有效（不同位置）
	sim.set_pokeballs("player", 5)
	var c2: Dictionary = sim.give_card("player", "shield")
	for ev in sim.drain_events():
		hud.handle_event(ev)
	await process_frame
	_requests.clear()
	await _drag(hud.get_card_rect(str(c2["card_id"])).get_center(), view.get_unit_screen_position("player_0"), "touch")
	_check(_requests.size() == 1, "next real drag works (got %d)" % _requests.size())
	await _teardown()


# ---------------------------------------------------------------- 被拒

func _test_rejection() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 0)
	var c: Dictionary = sim.give_card("player", "terrain_water")
	for ev in sim.drain_events():
		hud.handle_event(ev)
	await process_frame
	var cid: String = str(c["card_id"])
	var st: Dictionary = hud.get_card_state(cid)
	_check(not bool(st.get("ok", true)) and str(st.get("reason_short", "")) == "LOW BALLS", "card shows LOW BALLS (got %s)" % str(st))
	await _settle()
	await _drag(hud.get_card_rect(cid).get_center(), view.get_arena_screen_rect().get_center(), "mouse")
	# 合法落点仍发请求（服务器是权威），sim 拒绝 → card_rejected → 抖动 + 文案 + 卡回手
	_check(_requests.size() == 1, "low-ball drop still requests (authority decides)")
	_check(hud.get_feedback_text() == "NOT ENOUGH POKE BALLS", "rejection feedback (got %s)" % hud.get_feedback_text())
	_check((hud.get("_shake_start") as Dictionary).has(cid), "rejected card shakes")
	_check(not (hud.get("_pending") as Dictionary).has(cid), "rejected card no longer pending")
	_check(hud.get_card_rect(cid).size.x > 0.0, "rejected card still in hand")
	# 远程模式下 ack 迟迟不来：待定超时后卡牌回手
	_apply_to_sim = false
	sim.set_pokeballs("player", 5)
	await _settle()
	await _drag(hud.get_card_rect(cid).get_center(), view.get_arena_screen_rect().get_center(), "touch")
	_check((hud.get("_pending") as Dictionary).has(cid), "card pending while waiting for result")
	hud.call("_process", 2.0)
	_check(not (hud.get("_pending") as Dictionary).has(cid), "pending times out")
	_apply_to_sim = true
	await _teardown()


# ---------------------------------------------------------------- 覆盖层 / 横幅 / 穿透

func _test_overlay_and_passthrough() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	var field: Rect2 = hud.get_field_rect()
	# 战场区：HUD 不拦截，下层收到；横幅不影响穿透
	hud.set_status_banner("Opponent disconnected 24s")
	await process_frame
	_below_clicks = 0
	await _settle()
	_mouse(field.get_center(), true)
	_mouse(field.get_center(), false)
	await _settle()
	_touch(field.get_center() + Vector2(40, 60), true)
	_touch(field.get_center() + Vector2(40, 60), false)
	_check(_below_clicks >= 2, "field clicks pass through to node below (got %d)" % _below_clicks)
	_check(not hud.call("_has_point", field.get_center()), "_has_point false in field")
	_check(hud.call("_has_point", hud.get_hand_slot_rect(0).get_center()), "_has_point true on hand")
	_check(hud.get("_banner") == "OPPONENT DISCONNECTED 24S", "status banner upper-cased")
	hud.set_status_banner("")
	_below_clicks = 0
	await _settle()
	_mouse(hud.get_hand_slot_rect(1).get_center(), true)
	_mouse(hud.get_hand_slot_rect(1).get_center(), false)
	_check(_below_clicks == 0, "hand click not leaked below")

	# solo：REMATCH + MENU
	hud.handle_event({"type": "battle_ended", "time": 95.0, "winner": "player", "reason": "knockout"})
	_check(hud.is_overlay_visible(), "overlay visible after battle_ended")
	_check(hud.get_result_text() == "VICTORY|KNOCKOUT", "result text (got %s)" % hud.get_result_text())
	_check(hud.get_result_button_label("rematch") == "REMATCH" and hud.get_result_button_label("exit") == "MENU", "solo labels")
	_requests.clear()
	_below_clicks = 0
	await _settle()
	_mouse(field.get_center(), true)
	_mouse(field.get_center(), false)
	_check(_below_clicks == 0, "overlay blocks field passthrough")
	_restarts = 0
	_exits = 0
	await _settle()
	var rr: Rect2 = hud.get_result_button_rect("rematch")
	_touch(rr.get_center(), true)
	_mouse(rr.get_center(), true, -1)
	_touch(rr.get_center(), false)
	_mouse(rr.get_center(), false, -1)
	_check(_restarts == 1, "REMATCH emits restart_requested once (got %d)" % _restarts)
	await _settle()
	var er: Rect2 = hud.get_result_button_rect("exit")
	_mouse(er.get_center(), true)
	_mouse(er.get_center(), false)
	_check(_exits == 1, "MENU emits exit_requested (got %d)" % _exits)
	_check(not rr.intersects(er), "result buttons do not overlap")

	# duo：REMATCH（投票）+ LEAVE
	hud.setup(sim, "player")
	_check(not hud.is_overlay_visible(), "setup() hides overlay")
	hud.set_result_actions("duo")
	hud.handle_event({"type": "battle_ended", "time": 50.0, "winner": "opponent", "reason": "forfeit"})
	_check(hud.get_result_text() == "DEFEAT|FORFEIT", "duo defeat text (got %s)" % hud.get_result_text())
	_check(hud.get_result_button_label("rematch") == "REMATCH" and hud.get_result_button_label("exit") == "LEAVE", "duo labels")
	_restarts = 0
	_exits = 0
	await _settle()
	_mouse(rr.get_center(), true)
	_mouse(rr.get_center(), false)
	_check(_restarts == 1 and hud.get_result_button_label("rematch") == "WAITING FOR RIVAL", "duo rematch votes and waits")
	await _settle()
	_mouse(rr.get_center(), true)
	_mouse(rr.get_center(), false)
	_check(_restarts == 1, "duo rematch vote only once (got %d)" % _restarts)
	await _settle()
	_touch(er.get_center(), true)
	_touch(er.get_center(), false)
	_check(_exits == 1, "LEAVE emits exit_requested")

	# 旧调用形式兼容：("REMATCH", "LEAVE") → duo，("REMATCH", "MENU") → solo
	hud.set_result_actions("REMATCH", "LEAVE")
	_check(hud.get_result_button_label("exit") == "LEAVE", "legacy set_result_actions form -> duo")
	hud.set_result_actions("REMATCH", "MENU")
	_check(hud.get_result_button_label("exit") == "MENU", "legacy set_result_actions form -> solo")

	# 尺寸变化发 layout_changed，并同步画面层
	_layouts.clear()
	vp.size = Vector2i(720, 1600)
	await process_frame
	_check(not _layouts.is_empty(), "layout_changed emitted on resize")
	if not _layouts.is_empty():
		var r: Rect2 = _layouts[_layouts.size() - 1]
		_check(is_equal_approx(r.end.y, 1600.0 - 316.0), "resized field rect bottom (got %s)" % str(r))
		_check(view.field_rect == r, "arena view follows layout")
	await _teardown()


# ---------------------------------------------------------------- 事件文案

func _test_event_feedback() -> void:
	var h: Control = BattleHud.new()
	h.size = Vector2(720, 1280)
	var s = MockSim.new()
	h.setup(s, "player")
	_check(h.get_feedback_text() == "DRAG A CARD TO PLAY", "default feedback")
	var feed := func(ev: Dictionary) -> String:
		h.handle_event(ev)
		return h.get_feedback_text()
	_check(feed.call({"type": "signature_telegraph", "telegraph_id": "t1", "unit_id": "opponent_1", "side": "opponent", "move_id": "solar_beam", "windup": 1.4}) == "RIVAL CHARGING SOLAR BEAM!", "rival telegraph text")
	# 低优先级（抽牌 / 得球）不覆盖对方绝招警报
	_check(feed.call({"type": "card_drawn", "side": "player", "card": {"card_id": "player_c9", "def_id": "shield", "kind": "shield", "arg": "", "unit_id": "", "move_id": ""}, "reason": "natural"}) == "RIVAL CHARGING SOLAR BEAM!", "card_drawn does not override alert")
	_check(feed.call({"type": "signature_resolved", "telegraph_id": "t1", "unit_id": "opponent_1", "side": "opponent", "move_id": "solar_beam", "hit_ids": []}) == "DODGED SOLAR BEAM!", "rival miss -> dodged")
	_check(feed.call({"type": "signature_resolved", "telegraph_id": "t2", "unit_id": "player_0", "side": "player", "move_id": "thunderbolt", "hit_ids": ["opponent_0"]}) == "THUNDERBOLT HIT!", "own hit text")
	_check(feed.call({"type": "signature_cancelled", "telegraph_id": "t3", "unit_id": "player_0", "side": "player", "reason": "fainted"}) == "THUNDERBOLT INTERRUPTED", "own cancel text")
	_check(feed.call({"type": "signature_cancelled", "telegraph_id": "t4", "unit_id": "opponent_0", "side": "opponent", "reason": "swapped"}) == "RIVAL FLAMETHROWER CANCELLED", "rival cancel text")
	h.set("_feedback_until", -1.0)
	_check(feed.call({"type": "shield_applied", "unit_id": "player_0", "side": "player", "duration": 2.0, "reduction": 0.4}) == "SHIELD UP: -40% DMG 2S", "own shield text")
	h.set("_feedback_until", -1.0)
	_check(feed.call({"type": "card_played", "side": "opponent", "card_id": "opponent_c3", "def_id": "terrain_water", "kind": "terrain", "arg": "water", "unit_id": "", "target": {}, "cost": 2}) == "RIVAL SET WATER FIELD", "rival terrain card")
	_check(feed.call({"type": "card_played", "side": "player", "card_id": "player_c3", "def_id": "swap", "kind": "swap", "arg": "", "unit_id": "", "target": {"unit_id": "player_1"}, "cost": 1}) == "GO, SQUIRTLE!", "own swap card")
	_check(feed.call({"type": "card_played", "side": "opponent", "card_id": "opponent_c4", "def_id": "shield", "kind": "shield", "arg": "", "unit_id": "", "target": {"unit_id": "opponent_0"}, "cost": 1}) == "RIVAL PLAYED SHIELD", "rival shield card")
	_check(feed.call({"type": "signature_ready", "side": "player", "unit_id": "player_0", "card": {}}) == "THUNDERBOLT READY!", "signature ready text")
	h.set("_feedback_until", -1.0)
	_check(feed.call({"type": "card_drawn", "side": "player", "card": {"card_id": "player_c9", "def_id": "terrain_grass", "kind": "terrain", "arg": "grass", "unit_id": "", "move_id": ""}, "reason": "hit"}) == "DREW GRASS FIELD", "card drawn text")
	_check(feed.call({"type": "card_drawn", "side": "opponent", "card": {}, "reason": "hit"}) == "DREW GRASS FIELD", "rival draw ignored")
	h.set("_feedback_until", -1.0)
	_check(feed.call({"type": "pokeballs_changed", "side": "player", "pokeballs": 3, "delta": 1, "reason": "damage_taken"}) == "+1 POKE BALL FROM DAMAGE", "pokeball from damage text")
	_check(feed.call({"type": "card_rejected", "side": "player", "card_id": "player_c1", "reason": "owner_not_active"}) == "OWNER IS ON THE BENCH", "rejected owner benched text")
	_check(feed.call({"type": "card_rejected", "side": "opponent", "card_id": "opponent_c1", "reason": "unit_busy"}) == "OWNER IS ON THE BENCH", "rival rejection ignored")
	_check(feed.call({"type": "unit_fainted", "unit_id": "player_1", "side": "player"}) == "SQUIRTLE FAINTED", "faint text")
	_check(feed.call({"type": "unit_swapped", "side": "player", "out_id": "player_1", "in_id": "player_0", "forced": true}) == "SQUIRTLE DOWN - PIKACHU SENT OUT", "forced swap text")
	# 普通优先级不覆盖仍在显示的重要文案
	_check(feed.call({"type": "terrain_expired", "terrain": "water"}) == "SQUIRTLE DOWN - PIKACHU SENT OUT", "lower priority waits")
	h.set("_feedback_until", -1.0)
	_check(feed.call({"type": "terrain_expired", "terrain": "water"}) == "WATER FIELD EXPIRED", "terrain expired text")
	h.call("_process", 5.0)
	_check(h.get_feedback_text() == "DRAG A CARD TO PLAY", "feedback reverts to default (got %s)" % h.get_feedback_text())
	# 视角：opponent 观察者看到的是相反的 YOU / RIVAL
	h.setup(s, "opponent")
	_check(feed.call({"type": "signature_telegraph", "telegraph_id": "t5", "unit_id": "player_0", "side": "player", "move_id": "thunderbolt", "windup": 1.1}) == "RIVAL CHARGING THUNDERBOLT!", "opponent viewer sees player as rival")
	h.handle_event({"type": "battle_ended", "time": 50.0, "winner": "opponent", "reason": "knockout"})
	_check(h.get_result_text() == "VICTORY|KNOCKOUT", "opponent viewer wins (got %s)" % h.get_result_text())
	h.handle_event({"type": "battle_ended", "time": 180.0, "winner": "draw", "reason": "time_limit"})
	_check(h.get_result_text() == "DRAW|TIME UP", "draw/time up result (got %s)" % h.get_result_text())
	h.free()


# ---------------------------------------------------------------- 360×640 文字下限

func _test_font_floor() -> void:
	await _setup_scene(Vector2i(360, 640), "player")
	_check(is_equal_approx(hud.get_field_rect().position.y, 103.0), "360x640 field top")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 1)
	sim.give_card("player", "terrain_grass")
	sim.give_card("player", "terrain_water")
	sim.give_card("player", "swap")
	sim.give_card("player", "shield")
	sim.grant_signature("player_0")
	sim.grant_signature("player_1")       # 后备的绝招小卡
	sim.get_active_unit("player").signature_cooldown = 0.0
	for ev in sim.drain_events():
		hud.handle_event(ev)
	hud.handle_event({"type": "signature_telegraph", "telegraph_id": "t9", "unit_id": "opponent_0", "side": "opponent", "move_id": "flamethrower", "windup": 1.1})
	hud.set_status_banner("OPPONENT DISCONNECTED 24S")
	view.handle_event({"type": "damage", "source_id": "opponent_0", "target_id": "player_0", "move_id": "ember", "amount": 12, "effectiveness": 2.0, "terrain_multiplier": 1.5})
	for i in 3:
		await process_frame
	hud.take_min_font_px()
	view.take_min_text_px()
	await process_frame
	await process_frame
	var hud_min: int = hud.take_min_font_px()
	_check(hud_min >= 10 and hud_min < 9999, "360x640 HUD text >= 10px (min %d)" % hud_min)
	# 拖拽中（目标条 + 跟手卡）与轻点说明
	await _settle()
	var cid := _card_id("swap")
	var from: Vector2 = hud.get_card_rect(cid).get_center()
	_touch(from, true)
	_touch_move(from + Vector2(0, -120), Vector2(0, -120))
	await process_frame
	await process_frame
	var drag_min: int = hud.take_min_font_px()
	_check(hud.is_dragging() and drag_min >= 10, "360x640 drag layer text >= 10px (min %d)" % drag_min)
	var chips: Array = hud.get_drop_chips("swap")
	_check(chips.size() == 1 and (chips[0]["rect"] as Rect2).size.y >= 50.0, "360x640 swap chip >= 50px tall (thumb target)")
	_touch(from + Vector2(0, -120), false)
	await _settle()
	_touch(hud.get_card_rect(_card_id("shield")).get_center(), true)
	_touch(hud.get_card_rect(_card_id("shield")).get_center(), false)
	await process_frame
	await process_frame
	var tip_min: int = hud.take_min_font_px()
	_check(tip_min >= 10, "360x640 tip text >= 10px (min %d)" % tip_min)
	var view_min: int = view.take_min_text_px()
	_check(view_min >= 10, "360x640 arena overlay text >= 10px (min %d)" % view_min)
	hud.handle_event({"type": "battle_ended", "time": 50.0, "winner": "player", "reason": "knockout"})
	hud.set_result_actions("duo")
	await process_frame
	await process_frame
	var ov_min: int = hud.take_min_font_px()
	_check(ov_min >= 10, "360x640 overlay text >= 10px (min %d)" % ov_min)
	await _teardown()
