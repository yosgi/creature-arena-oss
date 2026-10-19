extends Node2D

# HUD 可视化演示（v3）：mock sim + 真实 ArenaView + BattleHud，脚本化触摸拖拽出牌，用于 --write-movie 截图检查。
# 运行：godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 150 res://tests/ui_demo.tscn [-- 参数]
# 参数（-- 之后）：--viewer=opponent 以 opponent 席位操作（视角翻转）；--locale=zh_CN|en 界面语言（默认 en）；
#   --viewport=720x1600 等检查其他长宽比。
# 项目以 canvas_items 拉伸到 720×1280 逻辑画布，Movie Maker 按窗口 360×640 录制，即真机 360×640 物理像素的效果。
# 手势经 Input.parse_input_event 注入 ScreenTouch / ScreenDrag，与真机一样会触发 emulate_mouse_from_touch，可验证不会重复出牌。
#
# 时间轴（秒）：0.4 轻点伙伴牌看说明 → 1.0–2.4 拖伙伴牌：先停在冷却中的后备（红色原因），再落到可召唤的后备 → 伙伴入场
# → 2.8 对手召唤伙伴 + 进化（醒目提示）→ 3.4–4.4 拖进化牌到 YOU 卡（进化到最终阶段，解锁自动绝招）→ 4.6 生成专属牌（自动倒计时）
# → 5.2–6.2 第二张进化牌拖到目标条（MAX，不可落：抖动 + 原因）→ 6.4 木桶预警 / 7.4 落地 → 8.6 本方击破木桶（奖励）
# → 8.8 自动绝招释放 → 9.6 队伍全满级：进化牌被回收（消失动画）→ 10.4–11.2 精灵球不足拖护盾被拒（抖动）
# → 11.6 轻点设置齿轮 → 12.2–13.2 断线横幅 → 13.4 结算覆盖层（双人模式）→ 14.2 点再来一局（等待对手）。

const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const MockSim := preload("res://tests/ui_mock_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

# [开始, 结束, 起点, 终点, 是否松手]
const GESTURES: Array = [
	[0.4, 0.4, "card:partner", "card:partner", true],
	[1.0, 2.4, "card:partner", "chip:partner:1", true],
	[3.4, 4.4, "card:evolve", "you", true],
	[5.2, 6.2, "card:evolve", "chip:evolve:0", true],
	[10.4, 11.2, "card:shield", "self", true],
	[11.6, 11.6, "gear", "gear", true],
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
	Loc.set_locale("en")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--viewer="):
			viewer = arg.trim_prefix("--viewer=")
		elif arg.begins_with("--locale="):
			Loc.set_locale(arg.trim_prefix("--locale="))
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
	hud.settings_requested.connect(func() -> void: print("[demo t=%.1f] settings_requested" % t))
	hud.ui_sound.connect(func(id: String) -> void: print("[demo t=%.1f] ui_sound %s" % [t, id]))
	frame.add_child(hud)
	print("[demo] logical size %s scale %.3f viewer %s locale %s" % [str(logical), k, viewer, Loc.get_locale()])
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
	sim.auto_battle = false      # 单位不追打，保持战场清爽，便于检查 HUD
	sim.natural_resources = false
	sim.damage_scale = 0.05
	sim.clear_hand(viewer)
	for def_id: String in ["partner", "evolve", "evolve", "shield"]:
		sim.give_card(viewer, def_id)
	sim.set_pokeballs(viewer, 5)
	# 第三只队员刚助战结束：召回冷却中（目标条显示冷却秒数）
	var team: Array = sim.teams[viewer]
	(sim.units[str(team[2])]).partner_cooldown = 9.0
	sim.settle()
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
		if str(e.get("type", "")) in ["card_played", "card_rejected", "card_recycled", "partner_summoned", "evolved", "barrel_broken", "battle_ended"]:
			print("[demo t=%.1f] event %s" % [t, str(e)])
		hud.handle_event(e)
		view.handle_event(e)


func _once(key: String, at: float, fn: Callable) -> void:
	if t >= at and not _done.has(key):
		_done[key] = true
		fn.call()


func _run_timeline() -> void:
	_once("rival_partner", 2.8, func() -> void: sim._force_play(_rival(), "partner", {}))
	_once("rival_evolve", 3.1, func() -> void: sim._force_play(_rival(), "evolve", {}))
	_once("partner_skill", 3.3, func() -> void: sim.use_partner_skill(str(sim.partner[viewer])))
	_once("grant_sig", 4.6, func() -> void: sim.grant_signature(str(sim.active[viewer])))
	_once("barrel", 6.4, func() -> void: sim.spawn_barrel(Vector2(300, 300)))
	_once("barrel_hit", 7.8, func() -> void: sim._hit_any_barrel(viewer, 15))
	_once("barrel_break", 8.6, func() -> void: sim._hit_any_barrel(viewer, 999))
	_once("all_max", 9.6, _max_team)
	_once("no_balls", 10.2, func() -> void: sim.set_pokeballs(viewer, 0))
	_once("banner_on", 12.2, func() -> void: hud.set_status_banner(Loc.t("battle.result.waiting")))
	_once("banner_off", 13.2, func() -> void: hud.set_status_banner(""))
	_once("end", 13.4, func() -> void: sim.force_end(viewer, "knockout"))


# 全队到最终阶段：手中的进化牌永久失效 → mock 回收（card_recycled）
func _max_team() -> void:
	for uid in sim.teams[viewer]:
		var u = sim.units[str(uid)]
		u.evolution_stage = u.max_evolution_stage


func _resolve(spec: String) -> Vector2:
	var ar: Rect2 = view.get_arena_screen_rect()
	if spec.begins_with("card:"):
		var def_id := spec.trim_prefix("card:")
		for c in sim.get_hand(viewer):
			if str(c["def_id"]) == def_id:
				return hud.get_card_rect(str(c["card_id"])).get_center()
		return hud.get_hand_slot_rect(0).get_center()
	if spec.begins_with("chip:"):
		var parts := spec.split(":")
		var chips: Array = hud.get_drop_chips(parts[1])
		var idx := int(parts[2])
		if idx < chips.size():
			return (chips[idx]["rect"] as Rect2).get_center()
		return ar.get_center()
	if spec.begins_with("field:"):
		var parts2 := spec.trim_prefix("field:").split(",")
		return ar.position + ar.size * Vector2(float(parts2[0]), float(parts2[1]))
	match spec:
		"you":
			return hud.get_status_card_rect("you").get_center()
		"self":
			return view.get_unit_screen_position(str(sim.active[viewer]))
		"gear":
			return hud.get_settings_button_rect().get_center()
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
		if str(g[3]) == "chip:partner:1":
			# 伙伴：先停在冷却中的后备（第 2 个头像，红色原因），再移到可召唤的后备
			var blocked := _resolve("chip:partner:1")
			var ok := _resolve("chip:partner:0")
			if k < 0.6:
				p = from.lerp(blocked, clampf(k / 0.35, 0.0, 1.0))
			else:
				p = blocked.lerp(ok, clampf((k - 0.6) / 0.3, 0.0, 1.0))
			to = ok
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
