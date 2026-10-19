extends Node2D

# HUD 可视化演示（v2）：mock sim + 真实 ArenaView + BattleHud，脚本化触摸拖拽出牌，用于 --write-movie 截图检查。
# 运行：godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 150 res://tests/ui_demo.tscn [-- 参数]
# 参数（-- 之后）：--viewer=opponent 以 opponent 席位操作（视角翻转）；--viewport=720x1600 等检查其他长宽比。
# 项目以 canvas_items 拉伸到 720×1280 逻辑画布，Movie Maker 按窗口 360×640 录制，即真机 360×640 物理像素的效果。
# 手势经 Input.parse_input_event 注入 ScreenTouch / ScreenDrag，与真机一样会触发 emulate_mouse_from_touch，可验证不会重复出牌。
#
# 时间轴（秒）：0.6 轻点护盾看说明 → 1.2–2.4 拖草地到战场（全场色调预览）→ 3.0–4.6 拖绝招（先拖到射程外：区域截到射程边缘，再拖到对手）
# → 5.2 对手绝招预警（RIVAL CHARGING）→ 6.6–7.6 护盾拖到本方单位 → 8.2–9.6 换人牌（目标条）→ 10.0–10.8 拖回手牌区取消
# → 11.2–12.0 精灵球不足被拒（抖动）→ 12.2–13.2 断线横幅 → 13.4 结算覆盖层（双人模式）→ 14.2 点 REMATCH（WAITING FOR RIVAL）。

const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const MockSim := preload("res://tests/ui_mock_sim.gd")

# [开始, 结束, 起点, 终点, 是否松手]
const GESTURES: Array = [
	[0.6, 0.6, "card:shield", "card:shield", true],
	[1.2, 2.4, "card:terrain_grass", "field:0.55,0.42", true],
	[3.0, 4.6, "sig", "foe", true],
	[6.6, 7.6, "card:shield", "self", true],
	[8.2, 9.6, "card:swap", "chip0", true],
	[10.0, 10.8, "card:terrain_water", "hand", true],
	[11.2, 12.0, "card:terrain_water", "field:0.5,0.5", true],
	[14.2, 14.2, "rematch", "rematch", true],
]

var sim = null
var frame: Control
var hud: Control
var view: Node2D
var viewer := "player"
var t := 0.0
var _g_index := 0
var _active_gesture: Array = []
var _last_pos := Vector2.ZERO
var _done: Dictionary = {}


func _ready() -> void:
	var vp_size: Vector2 = get_viewport_rect().size
	var logical: Vector2 = _logical_size_arg(vp_size)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--viewer="):
			viewer = arg.trim_prefix("--viewer=")
	var k: float = minf(vp_size.x / logical.x, vp_size.y / logical.y)
	frame = Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.size = logical
	frame.scale = Vector2(k, k)
	frame.position = (vp_size - logical * k) * 0.5
	add_child(frame)
	view = ArenaView.new()
	frame.add_child(view)
	hud = BattleHud.new()
	hud.card_play_requested.connect(_on_card_play_requested)
	hud.restart_requested.connect(func() -> void: print("[demo t=%.1f] restart_requested" % t))
	hud.exit_requested.connect(func() -> void: print("[demo t=%.1f] exit_requested" % t))
	frame.add_child(hud)
	print("[demo] logical size %s scale %.3f viewer %s" % [str(logical), k, viewer])
	_new_battle()


func _logical_size_arg(fallback: Vector2) -> Vector2:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--viewport="):
			var parts: PackedStringArray = arg.trim_prefix("--viewport=").split("x")
			if parts.size() == 2:
				return Vector2(float(parts[0]), float(parts[1]))
	return fallback


func _rival() -> String:
	return "opponent" if viewer == "player" else "player"


func _new_battle() -> void:
	sim = MockSim.new(7, 120.0)
	sim.auto_battle = true
	sim.natural_resources = true
	sim.damage_scale = 0.06
	sim.clear_hand(viewer)
	for def_id: String in ["shield", "terrain_grass", "swap", "shield"]:
		sim.give_card(viewer, def_id)
	sim.set_pokeballs(viewer, 5)
	sim.grant_signature(str(sim.active[viewer]))
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side(viewer)
	hud.setup(sim, viewer)
	hud.set_arena_view(view)
	hud.set_result_actions("duo")
	t = 0.0
	_g_index = 0


func _on_card_play_requested(card_id: String, target: Dictionary) -> void:
	print("[demo t=%.1f] card_play_requested %s %s" % [t, card_id, str(target)])
	sim.play_card(viewer, card_id, target)


func _process(delta: float) -> void:
	t += delta
	_run_timeline()
	_run_gestures()
	sim.advance(delta)
	for ev in sim.drain_events():
		var e: Dictionary = ev
		if str(e.get("type", "")) in ["card_played", "card_rejected", "signature_telegraph", "signature_resolved", "battle_ended"]:
			print("[demo t=%.1f] event %s" % [t, str(e)])
		hud.handle_event(e)
		view.handle_event(e)


func _once(key: String, at: float, fn: Callable) -> void:
	if t >= at and not _done.has(key):
		_done[key] = true
		fn.call()


func _run_timeline() -> void:
	_once("rival_water", 1.8, func() -> void: sim._force_play(_rival(), "terrain_water", {}))
	_once("rival_sig", 5.2, func() -> void: sim._force_signature(_rival()))
	_once("more_balls", 6.2, func() -> void: sim.set_pokeballs(viewer, 4))
	_once("give_water", 9.8, func() -> void: sim.give_card(viewer, "terrain_water"))
	_once("no_balls", 11.0, func() -> void: sim.set_pokeballs(viewer, 0))
	_once("banner_on", 12.2, func() -> void: hud.set_status_banner("OPPONENT DISCONNECTED 24S"))
	_once("banner_off", 13.2, func() -> void: hud.set_status_banner(""))
	_once("end", 13.4, func() -> void: sim.force_end(viewer, "knockout"))


func _resolve(spec: String) -> Vector2:
	var ar: Rect2 = view.get_arena_screen_rect()
	if spec.begins_with("card:"):
		var def_id := spec.trim_prefix("card:")
		for c in sim.get_hand(viewer):
			if str(c["def_id"]) == def_id:
				return hud.get_card_rect(str(c["card_id"])).get_center()
		return hud.get_hand_slot_rect(0).get_center()
	if spec.begins_with("field:"):
		var parts := spec.trim_prefix("field:").split(",")
		return ar.position + ar.size * Vector2(float(parts[0]), float(parts[1]))
	match spec:
		"sig":
			return hud.get_signature_slot_rect().get_center()
		"foe":
			var foe = sim.get_active_unit(_rival())
			return view.get_unit_screen_position(foe.id) if foe != null else ar.get_center()
		"self":
			return view.get_unit_screen_position(str(sim.active[viewer]))
		"chip0":
			var chips: Array = hud.get_drop_chips("swap")
			return (chips[0]["rect"] as Rect2).get_center() if not chips.is_empty() else ar.get_center()
		"hand":
			return hud.get_hand_slot_rect(2).get_center() + Vector2(0, -20)
		"rematch":
			return hud.get_result_button_rect("rematch").get_center()
	return ar.get_center()


func _to_screen(local: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * (frame.get_transform() * local)


func _send_touch(local: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = pressed
	ev.position = _to_screen(local)
	Input.parse_input_event(ev)


func _send_drag(local: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = _to_screen(local)
	ev.relative = _to_screen(local) - _to_screen(_last_pos)
	Input.parse_input_event(ev)
	_last_pos = local


func _run_gestures() -> void:
	if not _active_gesture.is_empty():
		var g: Array = _active_gesture
		var t0: float = g[0]
		var t1: float = g[1]
		var from: Vector2 = g[5]
		var k: float = clampf((t - t0) / maxf(0.01, t1 - t0), 0.0, 1.0)
		var to := _resolve(str(g[3]))
		var p := from.lerp(to, k * k * (3.0 - 2.0 * k))
		if str(g[3]) == "hand":
			# 取消：先拖进战场，再拖回手牌区
			var mid := _resolve("field:0.4,0.7")
			p = from.lerp(mid, clampf(k / 0.5, 0.0, 1.0)) if k < 0.5 else mid.lerp(to, clampf((k - 0.5) / 0.4, 0.0, 1.0))
		elif str(g[2]) == "sig" and k < 0.55:
			# 绝招：先拖到射程外（预览变红），再拖到对手身上
			var far := _resolve("field:0.12,0.08")
			p = from.lerp(far, clampf(k / 0.4, 0.0, 1.0))
		elif str(g[2]) == "sig":
			var far2 := _resolve("field:0.12,0.08")
			p = far2.lerp(to, clampf((k - 0.55) / 0.35, 0.0, 1.0))
		if t >= t1:
			if bool(g[4]):
				_send_drag(to)
				_send_touch(to, false)
				print("[demo t=%.1f] release %s at %s" % [t, str(g[3]), str(to)])
			_active_gesture = []
		else:
			_send_drag(p)
		return
	if _g_index < GESTURES.size() and t >= float(GESTURES[_g_index][0]):
		var g2: Array = (GESTURES[_g_index] as Array).duplicate()
		_g_index += 1
		var from2 := _resolve(str(g2[2]))
		g2.append(from2)
		_last_pos = from2
		_send_touch(from2, true)
		print("[demo t=%.1f] press %s at %s" % [t, str(g2[2]), str(from2)])
		if float(g2[1]) <= float(g2[0]):
			_send_touch(from2, false)
		else:
			_active_gesture = g2


func _draw() -> void:
	draw_rect(get_viewport_rect(), Color("05080b"))
