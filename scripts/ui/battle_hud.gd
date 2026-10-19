extends Control

# 移动端竖屏战斗 HUD（v2，契约见 docs/battle_contract.md「画面、HUD、应用层接口」，布局见 docs/mobile_battle_ui.md）。
# 顶部：双方状态卡（按 viewer_side 显示 YOU / RIVAL）+ 跨界倒计时 + 地形信息带；
# 中部：战场区（输入穿透给下层）；底部：精灵球 x/5 与进度、抽牌进度、反馈文字、手牌（最多 4 张）+ 绝招卡槽。
# 出牌：按下卡牌拖动，战场上经 ArenaView.set_aim_preview 显示瞄准；松手落在合法目标 → card_play_requested，
# 否则卡牌飞回、不发信号。HUD 只读 sim，绝不直接修改 sim。全部 _draw 自绘，单节点。
#
# 拖拽目标（单手拇指可达，详见 docs/mobile_battle_ui.md）：
#   swap   —— 拖动时战场底部（紧贴手牌区上方）弹出"目标条"，每个存活后备一个大号头像卡；也可放到本方在场单位附近
#             （默认后备）或顶部 YOU 状态卡（最近的后备圆点，否则默认后备）。target = {"unit_id": 后备}
#   shield —— 目标条显示本方在场单位；也可放到本方在场单位附近或 YOU 状态卡。target = {"unit_id": 在场单位}
#   terrain—— 战场任意处。target = {"point": 世界坐标}
#   signature —— 战场任意处，松手点即瞄准点（经 ArenaView.screen_to_world，含视角翻转）。target = {"point": 世界坐标}
#   拖回底部手牌区或其它位置 = 取消。

signal card_play_requested(card_id: String, target: Dictionary)
signal restart_requested()
signal exit_requested()
signal layout_changed(field_rect: Rect2)

# 基准画布与分区高度（逻辑像素，乘以 _scale 使用）
const BASE_W := 720.0
const BASE_H := 1280.0
const PAD := 18.0
const PANEL_H := 150.0        # 状态卡面板
const TOP_H := 206.0          # 面板 + 地形信息带
const BOTTOM_H := 316.0       # 资源行 + 反馈行 + 卡牌行 + 底部安全边
const RES_ROW_Y := 38.0       # 资源行中心（相对底部区域顶边）
const FEED_Y := 96.0          # 反馈文字基线
const CARDS_TOP := 112.0
const CARD_H := 180.0
const SIG_W := 164.0
const CARD_GAP := 10.0
const MINI_W := 136.0
const MINI_H := 52.0
const CHIP_W := 220.0
const CHIP_H := 118.0
const MIN_FONT_PX := 10       # 文字下限（物理像素）；360×640 下基准字号 ≥ 20

const BASE := Color("17232f")
const PANEL := Color("17212b")
const PANEL_EDGE := Color("526373")
const CARD := Color("283641")
const CARD_DARK := Color("1d2831")
const BUTTON_BG := Color("2b3945")
const BAR_BG := Color("10191f")
const BAND := Color("121b23")
const WHITE := Color("f4f7f5")
const MUTED := Color("c4ced5")
const DIM := Color("7d8b96")
const GOLD := Color("f4cb61")
const GREEN := Color("60df85")
const RED := Color("ef6b5b")
const ORANGE := Color("f0a868")
const ALERT := Color("ff3b4e")
const PLAYER_ACCENT := Color("f2d664")
const RIVAL_ACCENT := Color("ee965d")
const BALL_RED := Color("e8463c")
const TERRAIN_COLORS := {
	"neutral": Color("c4ced5"),
	"grass": Color("7ed39c"),
	"water": Color("83c5df"),
}
const KIND_COLORS := {
	"swap": Color("c4a5e5"),
	"shield": Color("8fd3ff"),
	"terrain": Color("7ed39c"),
	"signature": Color("f4cb61"),
}

const DEFAULT_FEEDBACK := "DRAG A CARD TO PLAY"
const FEEDBACK_SECONDS := 2.6
const SHAKE_SECONDS := 0.45
const FLYBACK_SECONDS := 0.22
const PENDING_SECONDS := 1.5       # 已发出出牌请求、等待 sim / 服务器结果的最长时间
const TIP_SECONDS := 2.4
const DRAG_THRESHOLD := 14.0       # 基准像素：超过即视为拖拽，否则为轻点
const UNIT_DROP_RADIUS := 110.0    # 基准像素：落在本方在场单位附近即算命中
# 触摸与模拟鼠标去重窗口：不同来源、该时间内、近位置的第二次按下视为同一次
const DEDUPE_MS := 350
const DEDUPE_DIST := 48.0

# 卡牌上的不可用原因简写
const REASON_SHORT := {
	"insufficient_pokeballs": "LOW BALLS",
	"owner_not_active": "OWNER BENCHED",
	"unit_busy": "BUSY",
	"signature_cooldown": "COOLDOWN",
	"no_bench": "NO BENCH",
	"swap_in_progress": "SWAPPING",
	"same_terrain": "ACTIVE",
	"battle_over": "OVER",
	"card_not_in_hand": "USED",
	"invalid_target": "NO TARGET",
	"unknown_card": "N/A",
}
# 被拒时的反馈文案
const REASON_LONG := {
	"insufficient_pokeballs": "NOT ENOUGH POKE BALLS",
	"owner_not_active": "OWNER IS ON THE BENCH",
	"unit_busy": "POKEMON IS BUSY",
	"signature_cooldown": "SIGNATURE ON COOLDOWN",
	"no_bench": "NO BENCH POKEMON TO SWAP IN",
	"swap_in_progress": "SWAP IN PROGRESS",
	"same_terrain": "FIELD ALREADY ACTIVE",
	"battle_over": "BATTLE IS OVER",
	"card_not_in_hand": "CARD ALREADY USED",
	"invalid_target": "INVALID TARGET",
	"unknown_card": "UNKNOWN CARD",
	"not_playing": "BATTLE NOT RUNNING",
	"paused": "BATTLE PAUSED",
	"stale_seq": "REQUEST EXPIRED",
	"timeout": "REQUEST TIMED OUT",
	"disconnected": "CONNECTION LOST",
	"rate_limited": "TOO MANY REQUESTS",
}

var sim = null                # 鸭子类型：契约中的 BattleSim 公开字段与方法
var viewer_side := "player"

var _font: Font
var _scale := 1.0
var _field_rect := Rect2()
var _last_emitted_rect := Rect2(-1.0, -1.0, -1.0, -1.0)
var _arena_view = null

var _clock := 0.0                       # HUD 自身动画时钟（真实时间，与 sim 时间无关）
var _feedback := DEFAULT_FEEDBACK
var _feedback_color := MUTED
var _feedback_until := -1.0
var _feedback_priority := 0
var _feedback_blink := false
var _shown_balls := 0.0
var _ball_flash_until := -1.0
var _shown_hp: Dictionary = {"player": 1.0, "opponent": 1.0}
var _shown_hp_unit: Dictionary = {"player": "", "opponent": ""}
var _hit_flash_until: Dictionary = {"player": -1.0, "opponent": -1.0}
var _last_active_id: Dictionary = {"player": "", "opponent": ""}
var _terrain_pulse_until := -1.0
var _banner := ""

# 卡牌动画状态（键为 card_id）
var _shake_start: Dictionary = {}
var _pending: Dictionary = {}           # card_id -> {until, pos}
var _flyback: Dictionary = {}           # card_id -> {from, t0}
var _drawn_at: Dictionary = {}          # card_id -> _clock（新抽到的卡弹出）
var _sig_ready_at := -100.0
var _tip: Dictionary = {}               # {title, body, until, rect}

# 拖拽状态
var _press: Dictionary = {}             # {kind, index, card, start, pos, dragging, slot}
var _hover_target: Dictionary = {}      # 最近一次的落点判定结果
var _last_press: Dictionary = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _last_release: Dictionary = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _ignored_kind := ""                 # 被去重吞掉的按下来源：其后续事件直到松开都忽略

# 结算覆盖层
var _overlay_visible := false
var _result_title := ""
var _result_reason := ""
var _result_time := 0.0
var _result_color := WHITE
var _result_mode := "solo"
var _rematch_voted := false
var _button_press_until: Dictionary = {}

var _min_font_px := 9999


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	# 父节点是 Node2D 等非 Control 的 CanvasItem 时锚点按空矩形计算，改为手动跟随视口尺寸
	var parent := get_parent()
	if parent is CanvasItem and not (parent is Control):
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		get_viewport().size_changed.connect(_fit_viewport)
		_fit_viewport()
	else:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_update_layout()


func _fit_viewport() -> void:
	var rect: Rect2 = get_viewport().get_visible_rect()
	position = rect.position
	size = rect.size


# ---------------------------------------------------------------- 公开接口

func setup(battle_sim, p_viewer_side: String = "player") -> void:
	sim = battle_sim
	viewer_side = "opponent" if p_viewer_side == "opponent" else "player"
	_overlay_visible = false
	_result_title = ""
	_rematch_voted = false
	_feedback = DEFAULT_FEEDBACK
	_feedback_color = MUTED
	_feedback_until = -1.0
	_feedback_priority = 0
	_shake_start.clear()
	_pending.clear()
	_flyback.clear()
	_drawn_at.clear()
	_tip = {}
	_cancel_drag()
	_last_active_id = {"player": "", "opponent": ""}
	if sim != null:
		for side in ["player", "opponent"]:
			_last_active_id[side] = str(_active_map().get(side, ""))
	_shown_hp = {"player": 1.0, "opponent": 1.0}
	_shown_hp_unit = {"player": "", "opponent": ""}
	_shown_balls = float(_side_state(viewer_side).get("pokeballs", 0))
	if sim != null and bool(sim.is_over):
		_show_result(str(sim.winner), str(_sim_get("end_reason", "")), float(sim.elapsed))
	_update_layout()
	if is_inside_tree():
		layout_changed.emit(_field_rect)
	queue_redraw()


# 画面层：屏幕↔世界换算、单位屏幕位置与瞄准预览。HUD 与 ArenaView 须处于同一坐标系（同一父节点、原点对齐）。
func set_arena_view(view) -> void:
	_arena_view = view
	if _arena_view != null and _field_rect.size.x > 0.0:
		_arena_view.set_field_rect(_field_rect)


func get_field_rect() -> Rect2:
	return _field_rect


# 结算覆盖层按钮："solo" → REMATCH + MENU；"duo" → REMATCH（投票，按下后显示 WAITING FOR RIVAL）+ LEAVE。
# 兼容并行开发期的旧调用形式 set_result_actions("REMATCH", "LEAVE" | "MENU")：第二个参数为 LEAVE 视为 duo。
func set_result_actions(mode: String, exit_label: String = "") -> void:
	if mode == "duo" or mode == "solo":
		_result_mode = mode
	else:
		_result_mode = "duo" if exit_label.to_upper() == "LEAVE" else "solo"
	_rematch_voted = false
	queue_redraw()


# 暂停 / 断线横幅（战场顶部），"" 清除
func set_status_banner(text: String) -> void:
	_banner = text.to_upper()
	queue_redraw()


func handle_event(ev: Dictionary) -> void:
	var type: String = str(ev.get("type", ""))
	var side: String = str(ev.get("side", ""))
	var mine := side == viewer_side
	match type:
		"battle_started":
			_overlay_visible = false
			_set_feedback(DEFAULT_FEEDBACK, MUTED, 0.0, 0, true)
		"card_played":
			_on_card_played(ev, mine)
		"card_rejected":
			if mine:
				_on_rejected(str(ev.get("card_id", "")), str(ev.get("reason", "")))
		"card_drawn":
			if mine:
				var card: Dictionary = ev.get("card", {})
				var cid: String = str(card.get("card_id", ""))
				if cid != "":
					_drawn_at[cid] = _clock
				if str(ev.get("reason", "")) != "start" and not card.is_empty():
					_set_feedback("DREW %s" % _card_title(card), MUTED, 1.6, 0)
		"pokeballs_changed":
			if mine and int(ev.get("delta", 0)) > 0:
				_ball_flash_until = _clock + 0.5
				if str(ev.get("reason", "")) == "damage_taken":
					_set_feedback("+1 POKE BALL FROM DAMAGE", GOLD, 1.4, 0)
		"signature_ready":
			if mine:
				_sig_ready_at = _clock
				var uid: String = str(ev.get("unit_id", ""))
				_set_feedback("%s READY!" % _move_name(_unit_signature_move(uid)), GOLD, 2.2, 1)
		"signature_telegraph":
			var move_name := _move_name(str(ev.get("move_id", "")))
			if mine:
				_set_feedback("%s CHARGING %s" % [_unit_name(str(ev.get("unit_id", ""))), move_name], GOLD, 2.0, 2)
			else:
				_set_feedback("RIVAL CHARGING %s!" % move_name, ALERT, maxf(1.6, float(ev.get("windup", 1.0)) + 0.4), 3, false, true)
		"signature_resolved":
			_on_signature_resolved(ev, mine)
		"signature_cancelled":
			var mname := _move_name(_unit_signature_move(str(ev.get("unit_id", ""))))
			if mine:
				_set_feedback("%s INTERRUPTED" % mname, RED, FEEDBACK_SECONDS, 2, true)
			else:
				_set_feedback("RIVAL %s CANCELLED" % mname, GREEN, FEEDBACK_SECONDS, 2, true)
		"shield_applied":
			var red_pct: int = roundi(float(ev.get("reduction", 0.4)) * 100.0)
			if mine:
				_set_feedback("SHIELD UP: -%d%% DMG %dS" % [red_pct, roundi(float(ev.get("duration", 2.0)))], KIND_COLORS["shield"], FEEDBACK_SECONDS, 1)
			else:
				_set_feedback("RIVAL SHIELDED %s" % _unit_name(str(ev.get("unit_id", ""))), RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"shield_expired":
			if mine:
				_set_feedback("SHIELD FADED", MUTED, 1.2, 0)
		"unit_fainted":
			var unit_id: String = str(ev.get("unit_id", ""))
			if mine:
				_set_feedback("%s FAINTED" % _unit_name(unit_id), RED, FEEDBACK_SECONDS, 2, true)
			else:
				_set_feedback("RIVAL %s FAINTED" % _unit_name(unit_id), GREEN, FEEDBACK_SECONDS, 2, true)
		"unit_swapped":
			_on_unit_swapped(ev, mine)
		"terrain_changed":
			_terrain_pulse_until = _clock + 0.8
		"terrain_expired":
			var expired: String = str(ev.get("terrain", ""))
			_set_feedback("%s FIELD EXPIRED" % _terrain_name(expired), MUTED, FEEDBACK_SECONDS, 1)
			_terrain_pulse_until = _clock + 0.8
		"damage":
			var target_side: String = _side_of(str(ev.get("target_id", "")))
			if target_side != "":
				_hit_flash_until[target_side] = _clock + 0.25
		"battle_ended":
			_show_result(str(ev.get("winner", "")), str(ev.get("reason", "")), float(ev.get("time", _sim_elapsed())))
	queue_redraw()


# ---------------------------------------------------------------- 测试与演示用只读辅助（契约之外）

func get_feedback_text() -> String:
	return _feedback


func is_overlay_visible() -> bool:
	return _overlay_visible


func get_result_text() -> String:
	return "%s|%s" % [_result_title, _result_reason]


func get_result_button_rect(id: String) -> Rect2:
	var rects := _result_button_rects()
	return rects.get(id, Rect2())


func get_result_button_label(id: String) -> String:
	return _result_button_label(id)


func is_dragging() -> bool:
	return not _press.is_empty() and bool(_press.get("dragging", false))


func get_status_card_rect(which: String) -> Rect2:
	var s: float = _scale
	var pad: float = PAD * s
	var card_w: float = (size.x - pad * 3.0) * 0.5
	if which == "you":
		return Rect2(pad, 12.0 * s, card_w, 116.0 * s)
	return Rect2(pad * 2.0 + card_w, 12.0 * s, card_w, 116.0 * s)


func get_signature_slot_rect() -> Rect2:
	var s: float = _scale
	var y0: float = size.y - BOTTOM_H * s
	return Rect2(size.x - PAD * s - SIG_W * s, y0 + CARDS_TOP * s, SIG_W * s, CARD_H * s)


func get_hand_slot_rect(index: int) -> Rect2:
	var s: float = _scale
	var y0: float = size.y - BOTTOM_H * s
	var avail: float = size.x - PAD * s * 2.0 - SIG_W * s - CARD_GAP * s * 4.0
	var cw: float = avail / 4.0
	return Rect2(PAD * s + (cw + CARD_GAP * s) * float(index), y0 + CARDS_TOP * s, cw, CARD_H * s)


# 卡牌当前所在矩形（手牌槽 / 绝招槽 / 后备小卡）；不在手中返回空矩形
func get_card_rect(card_id: String) -> Rect2:
	for e in _card_slots():
		var d: Dictionary = e
		if str((d["card"] as Dictionary)["card_id"]) == card_id:
			return d["rect"]
	return Rect2()


# 拖拽某类卡时的目标条（战场底部）：[{unit_id, rect}]
func get_drop_chips(kind: String) -> Array:
	return _strip_chips(kind)


func get_card_state(card_id: String) -> Dictionary:
	for c in _hand():
		var cd: Dictionary = c
		if str(cd["card_id"]) == card_id:
			return _card_info(cd)
	return {}


# 自上次调用以来绘制过的最小字号（物理像素），调用后重置
func take_min_font_px() -> int:
	var v := _min_font_px
	_min_font_px = 9999
	return v


# ---------------------------------------------------------------- 布局

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_update_layout()
		queue_redraw()


func _update_layout() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	_scale = minf(w / BASE_W, h / BASE_H)
	var s: float = _scale
	var top: float = TOP_H * s
	var bottom: float = BOTTOM_H * s
	_field_rect = Rect2(0.0, top, w, maxf(0.0, h - top - bottom))
	if _field_rect != _last_emitted_rect:
		_last_emitted_rect = _field_rect
		if _arena_view != null:
			_arena_view.set_field_rect(_field_rect)
		layout_changed.emit(_field_rect)


func _bottom_top() -> float:
	return size.y - BOTTOM_H * _scale


# 战场区返回 false，让触摸/鼠标落到下层（画面层或其他 Control）；拖拽中的事件由 GUI 焦点继续送到 HUD
func _has_point(point: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return false
	if _overlay_visible:
		return true
	return point.y < _field_rect.position.y or point.y >= _field_rect.end.y


# ---------------------------------------------------------------- 输入

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_on_pointer_down("touch", touch.index, touch.position)
		else:
			_on_pointer_up("touch", touch.index, touch.position)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_on_pointer_move("touch", drag.index, drag.position)
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		if mouse.pressed:
			_on_pointer_down("mouse", 0, mouse.position)
		else:
			_on_pointer_up("mouse", 0, mouse.position)
	elif event is InputEventMouseMotion:
		_on_pointer_move("mouse", 0, (event as InputEventMouseMotion).position)
	else:
		return
	if is_inside_tree():
		accept_event()


# emulate_mouse_from_touch 打开时，一次触摸会同时产生 ScreenTouch/Drag 与模拟的 MouseButton/Motion（顺序因平台而异；
# Web 浏览器还可能在 touchend 后补发兼容鼠标事件）。规则：同一时刻只跟随一个来源；
# 另一来源在 DEDUPE_MS 内、DEDUPE_DIST 内的按下（相对上一次按下或松开位置）视为同一次触摸的影子，连同其后续事件一起忽略。
func _accept_press(kind: String, pos: Vector2) -> bool:
	var now: int = Time.get_ticks_msec()
	var dist: float = DEDUPE_DIST * maxf(_scale, 0.25)
	for rec: Dictionary in [_last_press, _last_release]:
		if str(rec["kind"]) != "" and str(rec["kind"]) != kind and now - int(rec["ms"]) <= DEDUPE_MS \
				and pos.distance_to(rec["pos"]) <= dist:
			return false
	return true


func _on_pointer_down(kind: String, index: int, pos: Vector2) -> void:
	if not _press.is_empty():
		if str(_press["kind"]) != kind:
			_ignored_kind = kind   # 正在跟随另一来源：这一来源的整次按下都忽略
		return
	if not _accept_press(kind, pos):
		_ignored_kind = kind
		return
	_ignored_kind = ""
	_last_press = {"kind": kind, "ms": Time.get_ticks_msec(), "pos": pos}
	if _overlay_visible:
		_press_result_button(pos)
		return
	_tip = {}
	for e in _card_slots():
		var d: Dictionary = e
		var rect: Rect2 = d["rect"]
		if rect.has_point(pos):
			_press = {"kind": kind, "index": index, "card": d["card"], "start": pos, "pos": pos, "dragging": false, "slot": rect, "mini": bool(d.get("mini", false))}
			queue_redraw()
			return
	# 绝招槽里还没有卡：轻点显示蓄力说明
	if get_signature_slot_rect().has_point(pos):
		_show_charge_tip()


func _on_pointer_move(kind: String, index: int, pos: Vector2) -> void:
	if _press.is_empty() or str(_press["kind"]) != kind or int(_press["index"]) != index:
		return
	_press["pos"] = pos
	if not bool(_press["dragging"]) and pos.distance_to(_press["start"]) > DRAG_THRESHOLD * _scale:
		if bool(_press["mini"]):
			return   # 后备的绝招小卡不可拖
		_press["dragging"] = true
	if bool(_press["dragging"]):
		_hover_target = _drop_target(_press["card"], pos)
		_update_preview()
	queue_redraw()


func _on_pointer_up(kind: String, index: int, pos: Vector2) -> void:
	if kind == _ignored_kind and (_press.is_empty() or str(_press["kind"]) != kind):
		_ignored_kind = ""
		return
	if _press.is_empty() or str(_press["kind"]) != kind or int(_press["index"]) != index:
		return
	_last_release = {"kind": kind, "ms": Time.get_ticks_msec(), "pos": pos}
	var card: Dictionary = _press["card"]
	var cid: String = str(card["card_id"])
	if bool(_press["dragging"]):
		var drop := _drop_target(card, pos)
		if bool(drop.get("legal", false)):
			_pending[cid] = {"until": _clock + PENDING_SECONDS, "pos": pos}
			var target: Dictionary = drop["target"]
			_press = {}
			_clear_preview()
			card_play_requested.emit(cid, target)
		else:
			_flyback[cid] = {"from": pos, "t0": _clock}
			_press = {}
			_clear_preview()
	else:
		_press = {}
		_show_card_tip(card)
	queue_redraw()


func _cancel_drag() -> void:
	if not _press.is_empty():
		var card: Dictionary = _press["card"]
		_flyback[str(card["card_id"])] = {"from": _press["pos"], "t0": _clock}
	_press = {}
	_hover_target = {}
	_clear_preview()


func _clear_preview() -> void:
	_hover_target = {}
	if _arena_view != null:
		_arena_view.set_aim_preview({})


# 落点判定：{legal, target, where, unit_id, point, chip_unit}
func _drop_target(card: Dictionary, pos: Vector2) -> Dictionary:
	var kind: String = str(card["kind"])
	var out := {"legal": false, "target": {}, "where": "none"}
	if pos.y >= _bottom_top():
		out["where"] = "hand"
		return out
	match kind:
		"swap", "shield":
			for chip in _strip_chips(kind):
				var cd: Dictionary = chip
				if (cd["rect"] as Rect2).has_point(pos):
					return {"legal": true, "target": {"unit_id": str(cd["unit_id"])}, "where": "chip", "chip_unit": str(cd["unit_id"])}
			var unit_id := ""
			var you := get_status_card_rect("you")
			if you.has_point(pos):
				unit_id = _nearest_bench_dot(pos) if kind == "swap" else _active_id(viewer_side)
				if unit_id == "" and kind == "swap":
					unit_id = _swap_default()
				out["where"] = "status"
			elif _field_rect.has_point(pos):
				var act_id: String = _active_id(viewer_side)
				if act_id != "" and pos.distance_to(_unit_screen_pos(act_id)) <= UNIT_DROP_RADIUS * _scale:
					unit_id = _swap_default() if kind == "swap" else act_id
					out["where"] = "unit"
				else:
					out["where"] = "field"
			if unit_id != "":
				out["legal"] = true
				out["target"] = {"unit_id": unit_id}
		"terrain", "signature":
			if _arena_screen_rect().has_point(pos):
				var world := _screen_to_world(pos)
				out["legal"] = true
				out["target"] = {"point": world}
				out["where"] = "field"
			elif _field_rect.has_point(pos):
				out["where"] = "field"
	return out


func _update_preview() -> void:
	if _arena_view == null or _press.is_empty():
		return
	var card: Dictionary = _press["card"]
	var kind: String = str(card["kind"])
	var drop := _hover_target
	var preview := {}
	match kind:
		"signature", "terrain":
			if str(drop.get("where", "")) == "field" and bool(drop.get("legal", false)):
				var target: Dictionary = drop["target"]
				var check := _can_play(card, target)
				preview = {"kind": kind, "point": target["point"], "unit_id": str(card.get("unit_id", "")), "valid": bool(check.get("ok", false)),
					"arg": str(card.get("arg", "")), "move_id": str(card.get("move_id", "")), "reason_text": _reason_short(str(check.get("reason", "")))}
		"swap", "shield":
			var where: String = str(drop.get("where", "none"))
			if where != "hand":
				var target2: Dictionary = drop.get("target", {})
				var uid: String = str(target2.get("unit_id", ""))
				if uid == "":
					uid = _swap_default() if kind == "swap" else _active_id(viewer_side)
				var check2 := _can_play(card, {"unit_id": uid} if uid != "" else {})
				preview = {"kind": kind, "unit_id": uid, "valid": bool(check2.get("ok", false)), "reason_text": _reason_short(str(check2.get("reason", "")))}
	_arena_view.set_aim_preview(preview)


func _show_card_tip(card: Dictionary) -> void:
	var title := "%s  -  %d BALL%s" % [_card_title(card), _cost_of(card), "" if _cost_of(card) == 1 else "S"]
	var body := ""
	match str(card["kind"]):
		"swap":
			var nxt := _unit_name(_swap_default())
			body = "SEND IN %s. DROP ON THE BENCH TARGETS" % nxt
		"shield":
			var def: Dictionary = _cfg_section("cards").get("shield", {})
			body = "-%d%% DAMAGE FOR %dS. DROP ON YOUR POKEMON" % [roundi(float(def.get("damage_reduction", 0.4)) * 100.0), roundi(float(def.get("duration", 2.0)))]
		"terrain":
			body = "%s. DROP ON THE FIELD" % _terrain_description(str(card.get("arg", "")))
		"signature":
			var m := _move_def(str(card.get("move_id", "")))
			var shape := "LINE" if str(m.get("shape", "")) == "line" else "AREA"
			body = "%s %s, RANGE %d, %.1fS WINDUP. DRAG TO AIM" % [_unit_name(str(card.get("unit_id", ""))), shape, roundi(float(m.get("range", 0))), float(m.get("windup", 1.0))]
	var info := _card_info(card)
	if not bool(info["ok"]) and str(info["reason_short"]) != "":
		body = "%s - %s" % [str(info["reason_short"]), body]
	_tip = {"title": title, "body": body, "until": _clock + TIP_SECONDS, "rect": get_card_rect(str(card["card_id"]))}


func _show_charge_tip() -> void:
	var u = _display_unit(viewer_side)
	if u == null:
		return
	var move_id := _unit_signature_move(str(u.id))
	var charge := _unit_charge(u)
	_tip = {"title": "%s - %s" % [str(u.display_name).to_upper(), _move_name(move_id)],
		"body": "CHARGING %d%%. GROWS WHILE ACTIVE AND ON HITS" % roundi(charge * 100.0),
		"until": _clock + TIP_SECONDS, "rect": get_signature_slot_rect()}


func _press_result_button(pos: Vector2) -> void:
	var rects := _result_button_rects()
	if (rects["rematch"] as Rect2).has_point(pos):
		_button_press_until["rematch"] = _clock + 0.14
		if _result_mode == "duo":
			if _rematch_voted:
				return
			_rematch_voted = true
		restart_requested.emit()
	elif (rects["exit"] as Rect2).has_point(pos):
		_button_press_until["exit"] = _clock + 0.14
		exit_requested.emit()
	queue_redraw()


# ---------------------------------------------------------------- 事件反馈

func _on_card_played(ev: Dictionary, mine: bool) -> void:
	var cid: String = str(ev.get("card_id", ""))
	_pending.erase(cid)
	var kind: String = str(ev.get("kind", ""))
	var arg: String = str(ev.get("arg", ""))
	var target: Dictionary = ev.get("target", {})
	match kind:
		"swap":
			var in_name := _unit_name(str(target.get("unit_id", "")))
			if mine:
				_set_feedback("GO, %s!" % in_name, GREEN, FEEDBACK_SECONDS, 1)
			else:
				_set_feedback("RIVAL SWAPPED TO %s" % in_name, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"shield":
			if not mine:
				_set_feedback("RIVAL PLAYED SHIELD", RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"terrain":
			if mine:
				_set_feedback("%s FIELD: %s" % [_terrain_name(arg), _terrain_description(arg)], _terrain_color(arg), FEEDBACK_SECONDS, 1)
			else:
				_set_feedback("RIVAL SET %s FIELD" % _terrain_name(arg), RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
			_terrain_pulse_until = _clock + 0.8
		"signature":
			pass   # 随后的 signature_telegraph 给出更具体的文案


func _on_rejected(card_id: String, reason: String) -> void:
	var p: Dictionary = _pending.get(card_id, {})
	_pending.erase(card_id)
	if not p.is_empty():
		_flyback[card_id] = {"from": p["pos"], "t0": _clock}
	_shake_start[card_id] = _clock
	_set_feedback(str(REASON_LONG.get(reason, "CARD REJECTED")), RED, FEEDBACK_SECONDS, 2, true)


func _on_signature_resolved(ev: Dictionary, mine: bool) -> void:
	var move_name := _move_name(str(ev.get("move_id", "")))
	var hits: Array = ev.get("hit_ids", [])
	if mine:
		if hits.is_empty():
			_set_feedback("%s MISSED" % move_name, MUTED, FEEDBACK_SECONDS, 2, true)
		else:
			_set_feedback("%s HIT!" % move_name, GREEN, FEEDBACK_SECONDS, 2, true)
	else:
		if hits.is_empty():
			_set_feedback("DODGED %s!" % move_name, GREEN, FEEDBACK_SECONDS, 2, true)
		else:
			_set_feedback("RIVAL %s HIT!" % move_name, RED, FEEDBACK_SECONDS, 2, true)


func _on_unit_swapped(ev: Dictionary, mine: bool) -> void:
	var in_name: String = _unit_name(str(ev.get("in_id", "")))
	var out_name: String = _unit_name(str(ev.get("out_id", "")))
	var forced: bool = bool(ev.get("forced", false))
	if forced:
		if mine:
			_set_feedback("%s DOWN - %s SENT OUT" % [out_name, in_name], WHITE, FEEDBACK_SECONDS, 2, true)
		else:
			_set_feedback("RIVAL SENT OUT %s" % in_name, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
	elif mine:
		_set_feedback("GO, %s!" % in_name, GREEN, FEEDBACK_SECONDS, 1)
	else:
		_set_feedback("RIVAL SWAPPED TO %s" % in_name, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)


func _show_result(winner: String, reason: String, time_sec: float) -> void:
	_overlay_visible = true
	_cancel_drag()
	_tip = {}
	if winner == viewer_side:
		_result_title = "VICTORY"
		_result_color = GREEN
	elif winner == "player" or winner == "opponent":
		_result_title = "DEFEAT"
		_result_color = RED
	else:
		_result_title = "DRAW"
		_result_color = GOLD
	match reason:
		"knockout":
			_result_reason = "KNOCKOUT"
		"time_limit":
			_result_reason = "TIME UP"
		"forfeit":
			_result_reason = "FORFEIT"
		_:
			_result_reason = reason.to_upper()
	_result_time = time_sec


# priority：0 信息（抽牌 / 得球）< 1 普通 < 2 重要（被拒 / 结算 / 倒地）< 3 警报（对方绝招预警）。
# 低优先级文案不覆盖仍在显示的高优先级文案；force 忽略优先级。
func _set_feedback(text: String, color: Color, seconds: float = FEEDBACK_SECONDS, priority: int = 1, force: bool = false, blink: bool = false) -> void:
	if not force and _feedback_until > 0.0 and _clock < _feedback_until and priority < _feedback_priority:
		return
	_feedback = text.to_upper()
	_feedback_color = color
	_feedback_priority = priority
	_feedback_blink = blink
	_feedback_until = _clock + seconds if seconds > 0.0 else -1.0


# ---------------------------------------------------------------- 每帧

func _process(delta: float) -> void:
	_clock += delta
	if _feedback_until > 0.0 and _clock >= _feedback_until:
		_feedback = DEFAULT_FEEDBACK
		_feedback_color = MUTED
		_feedback_until = -1.0
		_feedback_priority = 0
		_feedback_blink = false
	if not _tip.is_empty() and _clock >= float(_tip["until"]):
		_tip = {}
	if sim != null:
		var target: float = float(_side_state(viewer_side).get("pokeballs", 0))
		_shown_balls = move_toward(_shown_balls, target, (6.0 if target >= _shown_balls else 20.0) * delta)
		for side in ["player", "opponent"]:
			_update_shown_hp(side, delta)
		_expire_card_anims()
		if _overlay_visible and not _press.is_empty():
			_cancel_drag()
		# 拖拽中施放者在动：持续刷新预览
		if is_dragging():
			_hover_target = _drop_target(_press["card"], _press["pos"])
			_update_preview()
	queue_redraw()


func _expire_card_anims() -> void:
	var in_hand: Dictionary = {}
	for c in _hand():
		in_hand[str((c as Dictionary)["card_id"])] = true
	for cid in _pending.keys():
		var p: Dictionary = _pending[cid]
		if not in_hand.has(cid):
			_pending.erase(cid)
		elif _clock >= float(p["until"]):
			_pending.erase(cid)
			_flyback[cid] = {"from": p["pos"], "t0": _clock}
	for cid in _flyback.keys():
		if _clock - float((_flyback[cid] as Dictionary)["t0"]) > FLYBACK_SECONDS or not in_hand.has(cid):
			_flyback.erase(cid)
	for cid in _shake_start.keys():
		if _clock - float(_shake_start[cid]) > SHAKE_SECONDS:
			_shake_start.erase(cid)
	for cid in _drawn_at.keys():
		if _clock - float(_drawn_at[cid]) > 0.4:
			_drawn_at.erase(cid)


func _update_shown_hp(side: String, delta: float) -> void:
	var unit = _display_unit(side)
	if unit == null:
		return
	var uid: String = str(unit.id)
	var ratio: float = float(unit.hp) / float(maxi(1, int(unit.max_hp)))
	if uid != str(_shown_hp_unit.get(side, "")):
		_shown_hp_unit[side] = uid
		_shown_hp[side] = ratio
		return
	var cur: float = float(_shown_hp.get(side, ratio))
	_shown_hp[side] = move_toward(cur, ratio, 1.2 * delta)


# ---------------------------------------------------------------- sim 读取（只读）

func _sim_get(key: String, fallback = null):
	if sim == null:
		return fallback
	var v = sim.get(key)
	return v if v != null else fallback


func _cfg() -> Dictionary:
	if sim == null:
		return {}
	var c = sim.get("config")
	if c is Dictionary:
		return c
	if c is Object and "data" in c:
		var d = c.data
		if d is Dictionary:
			return d
	return {}


func _cfg_section(name: String) -> Dictionary:
	var d = _cfg().get(name, {})
	return d if d is Dictionary else {}


func _active_map() -> Dictionary:
	var a = _sim_get("active", {})
	return a if a is Dictionary else {}


func _active_id(side: String) -> String:
	return str(_active_map().get(side, ""))


func _units() -> Dictionary:
	var u = _sim_get("units", {})
	return u if u is Dictionary else {}


func _side_state(side: String) -> Dictionary:
	if sim == null or not sim.has_method("get_side_state"):
		return {}
	var d = sim.get_side_state(side)
	return d if d is Dictionary else {}


func _hand() -> Array:
	if sim == null or not sim.has_method("get_hand"):
		return []
	var h = sim.get_hand(viewer_side)
	return h if h is Array else []


func _can_play(card: Dictionary, target: Dictionary) -> Dictionary:
	if sim == null:
		return {"ok": false, "reason": ""}
	var r = sim.can_play_card(viewer_side, str(card["card_id"]), target)
	return r if r is Dictionary else {"ok": false, "reason": ""}


func _cost_of(card: Dictionary) -> int:
	if sim != null and sim.has_method("get_card_cost"):
		return int(sim.get_card_cost(str(card["card_id"]), viewer_side))
	var def: Dictionary = _cfg_section("cards").get(str(card.get("def_id", "")), {})
	return int(def.get("cost", 0))


func _sim_elapsed() -> float:
	return float(_sim_get("elapsed", 0.0))


func _time_limit() -> float:
	return float(_cfg_section("sim").get("match_time_limit", 0.0))


func _terrain_def(id: String) -> Dictionary:
	var d = _cfg_section("terrains").get(id, {})
	return d if d is Dictionary else {}


func _terrain_name(id: String) -> String:
	return str(_terrain_def(id).get("display_name", id)).to_upper()


func _terrain_description(id: String) -> String:
	return str(_terrain_def(id).get("description", "")).to_upper()


func _terrain_color(id: String) -> Color:
	var c: Color = TERRAIN_COLORS.get(id, MUTED)
	return c


func _move_def(move_id: String) -> Dictionary:
	var d = _cfg_section("moves").get(move_id, {})
	return d if d is Dictionary else {}


func _move_name(move_id: String) -> String:
	return str(_move_def(move_id).get("display_name", move_id)).to_upper()


func _unit_name(unit_id: String) -> String:
	if sim == null or unit_id == "":
		return "???"
	var unit = _units().get(unit_id)
	if unit == null:
		return unit_id.to_upper()
	return str(unit.display_name).to_upper()


func _unit_signature_move(unit_id: String) -> String:
	var unit = _units().get(unit_id)
	if unit == null:
		return ""
	var sm = unit.get("signature_move_id")
	if sm != null and str(sm) != "":
		return str(sm)
	var cr = _cfg_section("creatures").get(str(unit.creature_id), {})
	return str((cr as Dictionary).get("signature", "")) if cr is Dictionary else ""


func _unit_charge(unit) -> float:
	var c = unit.get("signature_charge")
	return clampf(float(c), 0.0, 1.0) if c != null else 0.0


func _side_of(unit_id: String) -> String:
	var unit = _units().get(unit_id)
	return str(unit.side) if unit != null else ""


# 在场单位；暂时无在场单位（换人进场中）时回退到最近一次的在场单位
func _display_unit(side: String):
	if sim == null:
		return null
	var unit = sim.get_active_unit(side)
	if unit != null:
		_last_active_id[side] = str(unit.id)
		return unit
	var last_id: String = str(_last_active_id.get(side, ""))
	if last_id == "":
		return null
	return _units().get(last_id)


func _swap_default() -> String:
	if sim == null:
		return ""
	if sim.has_method("get_swap_target"):
		return str(sim.get_swap_target(viewer_side))
	for unit in sim.get_bench_units(viewer_side):
		if unit != null and unit.is_alive():
			return str(unit.id)
	return ""


func _bench_units() -> Array:
	var out: Array = []
	if sim == null:
		return out
	for unit in sim.get_bench_units(viewer_side):
		if unit != null and unit.is_alive():
			out.append(unit)
	return out


func _card_title(card: Dictionary) -> String:
	if str(card.get("kind", "")) == "signature":
		return _move_name(str(card.get("move_id", "")))
	var def = _cfg_section("cards").get(str(card.get("def_id", "")), {})
	if def is Dictionary:
		return str((def as Dictionary).get("display_name", card.get("def_id", ""))).to_upper()
	return str(card.get("def_id", "")).to_upper()


func _reason_short(reason: String) -> String:
	if reason == "":
		return ""
	return str(REASON_SHORT.get(reason, reason.to_upper()))


# 卡面显示状态：可否打出用"探测目标"判定（绝招用对方在场单位位置作瞄准点，其余用缺省目标）
func _card_info(card: Dictionary) -> Dictionary:
	var probe: Dictionary = {}
	if str(card["kind"]) == "signature":
		var foe = sim.get_active_unit(sim.other_side(viewer_side)) if sim != null else null
		var me = _units().get(str(card.get("unit_id", "")))
		var pt: Vector2 = Vector2(240, 288)
		if foe != null:
			pt = _vec(foe.position)
		elif me != null:
			pt = _vec(me.position)
		probe = {"point": pt}
	var check := _can_play(card, probe)
	var reason: String = str(check.get("reason", ""))
	return {"ok": bool(check.get("ok", false)), "reason": reason, "reason_short": _reason_short(reason), "cost": _cost_of(card)}


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


# ---------------------------------------------------------------- 坐标（委托 ArenaView，缺省时按同样规则自算）

func _arena_size() -> Vector2:
	var a: Array = _cfg_section("arena").get("size", [480, 576])
	return Vector2(float(a[0]), float(a[1])) if a.size() >= 2 else Vector2(480, 576)


func _fallback_mapping() -> Array:
	var asz := _arena_size()
	var k: float = maxf(0.01, minf(_field_rect.size.x / asz.x, _field_rect.size.y / asz.y))
	var origin: Vector2 = _field_rect.position + (_field_rect.size - asz * k) * 0.5
	return [origin, k, asz]


func _arena_screen_rect() -> Rect2:
	if _arena_view != null:
		return _arena_view.get_arena_screen_rect()
	var m := _fallback_mapping()
	return Rect2(m[0], (m[2] as Vector2) * float(m[1]))


func _screen_to_world(p: Vector2) -> Vector2:
	if _arena_view != null:
		return _arena_view.screen_to_world(p)
	var m := _fallback_mapping()
	var d: Vector2 = (p - (m[0] as Vector2)) / float(m[1])
	return (m[2] as Vector2) - d if viewer_side == "opponent" else d


func _world_to_screen(p: Vector2) -> Vector2:
	if _arena_view != null:
		return _arena_view.world_to_screen(p)
	var m := _fallback_mapping()
	var d: Vector2 = (m[2] as Vector2) - p if viewer_side == "opponent" else p
	return (m[0] as Vector2) + d * float(m[1])


func _unit_screen_pos(unit_id: String) -> Vector2:
	if _arena_view != null:
		return _arena_view.get_unit_screen_position(unit_id)
	var u = _units().get(unit_id)
	return _world_to_screen(_vec(u.position)) if u != null else Vector2(-9999, -9999)


func _nearest_bench_dot(pos: Vector2) -> String:
	var best := ""
	var best_d := 30.0 * _scale
	for e in _team_dot_centers(viewer_side, get_status_card_rect("you")):
		var d: Dictionary = e
		var u = _units().get(str(d["unit_id"]))
		if u == null or str(d["unit_id"]) == _active_id(viewer_side) or not u.is_alive() or str(u.state) != "benched":
			continue
		var dist: float = pos.distance_to(d["center"])
		if dist <= best_d:
			best_d = dist
			best = str(d["unit_id"])
	return best


# ---------------------------------------------------------------- 卡槽

# 当前可交互的卡牌位置：[{card, rect, mini}]（手牌槽、绝招槽、后备的绝招小卡）
func _card_slots() -> Array:
	var out: Array = []
	var hand := _hand()
	var normal_i := 0
	var active_id := _active_id(viewer_side)
	var minis: Array = []
	for c in hand:
		var cd: Dictionary = c
		if str(cd["kind"]) == "signature":
			if str(cd.get("unit_id", "")) == active_id:
				out.append({"card": cd, "rect": get_signature_slot_rect(), "mini": false, "sig": true})
			else:
				minis.append(cd)
		elif normal_i < 4:
			out.append({"card": cd, "rect": get_hand_slot_rect(normal_i), "mini": false, "sig": false})
			normal_i += 1
	for i in minis.size():
		out.append({"card": minis[i], "rect": _mini_rect(i), "mini": true, "sig": true})
	return out


func _mini_rect(i: int) -> Rect2:
	var s: float = _scale
	var sig := get_signature_slot_rect()
	return Rect2(sig.end.x - MINI_W * s * float(i + 1) - 8.0 * s * float(i), sig.position.y - MINI_H * s - 8.0 * s, MINI_W * s, MINI_H * s)


func _strip_chips(kind: String) -> Array:
	var units: Array = []
	if kind == "swap":
		units = _bench_units()
	elif kind == "shield":
		var a = sim.get_active_unit(viewer_side) if sim != null else null
		if a != null:
			units = [a]
	var out: Array = []
	var s: float = _scale
	var n := units.size()
	if n == 0:
		return out
	var cw: float = minf(CHIP_W * s, (size.x - PAD * s * 2.0 - 16.0 * s * float(n - 1)) / float(n))
	var total: float = cw * float(n) + 16.0 * s * float(n - 1)
	var x0: float = (size.x - total) * 0.5
	var y: float = _field_rect.end.y - (CHIP_H + 16.0) * s
	for i in n:
		out.append({"unit_id": str(units[i].id), "rect": Rect2(x0 + (cw + 16.0 * s) * float(i), y, cw, CHIP_H * s)})
	return out


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	if _font == null:
		_font = ThemeDB.fallback_font
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	_draw_top(w)
	if _banner != "":
		_draw_banner(w)
	_draw_bottom(w, h)
	if is_dragging():
		_draw_drag_layer()
	if not _tip.is_empty():
		_draw_tip(w)
	if _overlay_visible:
		_draw_overlay(w, h)


func _draw_top(w: float) -> void:
	var s: float = _scale
	var pad: float = PAD * s
	var panel_h: float = PANEL_H * s
	var top_h: float = TOP_H * s
	draw_rect(Rect2(0.0, 0.0, w, panel_h), PANEL)
	var band := Rect2(0.0, panel_h, w, top_h - panel_h)
	var terrain_id: String = str(_sim_get("terrain", "neutral"))
	var tcolor: Color = _terrain_color(terrain_id)
	draw_rect(band, BAND)
	if _clock < _terrain_pulse_until:
		var k: float = (_terrain_pulse_until - _clock) / 0.8
		draw_rect(band, Color(tcolor, 0.25 * k))
	draw_line(Vector2(0.0, panel_h), Vector2(w, panel_h), PANEL_EDGE, 2.0 * s)
	draw_line(Vector2(0.0, top_h), Vector2(w, top_h), PANEL_EDGE, 3.0 * s)

	var rival := "opponent" if viewer_side == "player" else "player"
	_draw_status_card(get_status_card_rect("you"), viewer_side, "YOU", PLAYER_ACCENT)
	_draw_status_card(get_status_card_rect("rival"), rival, "RIVAL", RIVAL_ACCENT)

	# 信息带第一行：左侧当前地形与剩余时间，右侧对手精灵球与手牌数（公开信息）；中间留给计时器
	var side_w: float = w * 0.5 - 62.0 * s - pad
	var terrain_text := "FIELD: %s" % _terrain_name(terrain_id)
	if terrain_id != "neutral" and float(_sim_get("terrain_time_left", 0.0)) > 0.0:
		terrain_text += "  %dS" % ceili(float(_sim_get("terrain_time_left", 0.0)))
	_text(terrain_text, Vector2(pad, panel_h + 26.0 * s), 21.0 * s, tcolor, 0, side_w)
	var rs := _side_state(rival)
	_text("RIVAL BALLS %d  HAND %d" % [int(rs.get("pokeballs", 0)), int(rs.get("hand_count", 0))], Vector2(w - pad, panel_h + 26.0 * s), 21.0 * s, MUTED, 2, side_w)
	_text(_terrain_description(terrain_id), Vector2(w * 0.5, panel_h + 50.0 * s), 20.0 * s, Color(MUTED, 0.85), 1, w - pad * 2.0)

	# 跨界倒计时（剩余对战时间），接近上限变色
	var limit: float = _time_limit()
	var elapsed: float = _sim_elapsed()
	var remaining: float = maxf(0.0, limit - elapsed) if limit > 0.0 else elapsed
	var shown_sec: int = ceili(remaining) if limit > 0.0 else int(elapsed)
	var tcol := WHITE
	var edge := PANEL_EDGE
	if limit > 0.0 and remaining <= 10.0:
		tcol = RED
		edge = RED
		if int(_clock * 4.0) % 2 == 0 and remaining > 0.0:
			tcol = WHITE
	elif limit > 0.0 and remaining <= 30.0:
		tcol = GOLD
		edge = GOLD
	var timer_rect := Rect2(w * 0.5 - 54.0 * s, panel_h - 20.0 * s, 108.0 * s, 40.0 * s)
	draw_rect(timer_rect, BASE)
	draw_rect(timer_rect, edge, false, 2.0 * s)
	_text("%02d:%02d" % [int(shown_sec / 60.0), shown_sec % 60], Vector2(timer_rect.get_center().x, timer_rect.position.y + 29.0 * s), 24.0 * s, tcol, 1)


func _draw_status_card(rect: Rect2, side: String, label: String, accent: Color) -> void:
	var s: float = _scale
	draw_rect(rect, CARD)
	var hit: bool = _clock < float(_hit_flash_until.get(side, -1.0))
	var edge := RED if hit else PANEL_EDGE
	# 拖拽换人 / 护盾时，YOU 卡也是落点：高亮
	if side == viewer_side and is_dragging():
		var kind: String = str((_press["card"] as Dictionary)["kind"])
		if kind == "swap" or kind == "shield":
			var over := str(_hover_target.get("where", "")) == "status"
			edge = KIND_COLORS[kind] if not over else WHITE
	draw_rect(rect, edge, false, 2.0 * s if edge == PANEL_EDGE else 4.0 * s)
	draw_rect(Rect2(rect.position, Vector2(8.0 * s, rect.size.y)), accent)
	var x: float = rect.position.x + 20.0 * s
	var y: float = rect.position.y
	var inner_w: float = rect.size.x - 36.0 * s
	_text(label, Vector2(x, y + 24.0 * s), 21.0 * s, accent)
	for e in _team_dot_centers(side, rect):
		_draw_team_dot(e, side, accent)

	var unit = _display_unit(side)
	var unit_name := "---"
	var hp := 0
	var max_hp := 1
	if unit != null:
		unit_name = str(unit.display_name).to_upper()
		hp = maxi(0, int(unit.hp))
		max_hp = maxi(1, int(unit.max_hp))
	_text(unit_name, Vector2(x, y + 56.0 * s), 28.0 * s, WHITE, 0, inner_w)

	var bar := Rect2(x, y + 66.0 * s, inner_w, 18.0 * s)
	draw_rect(bar, BAR_BG)
	var actual: float = float(hp) / float(max_hp)
	var shown: float = clampf(float(_shown_hp.get(side, actual)), 0.0, 1.0)
	var inner := Rect2(bar.position + Vector2(2.0, 2.0) * s, bar.size - Vector2(4.0, 4.0) * s)
	if shown > actual:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * shown, inner.size.y)), Color(WHITE, 0.55))
	var hp_color := GREEN
	if actual <= 0.2:
		hp_color = RED
	elif actual <= 0.5:
		hp_color = GOLD
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), inner.size.y)), hp_color)
	if unit != null and float(_sim_unit_get(unit, "shield_time_left", 0.0)) > 0.0:
		draw_rect(bar.grow(2.0 * s), KIND_COLORS["shield"], false, 2.0 * s)
	_text("HP %d / %d" % [hp, max_hp], Vector2(x, y + 106.0 * s), 21.0 * s, WHITE, 0, inner_w)


func _sim_unit_get(unit, key: String, fallback):
	var v = unit.get(key)
	return v if v != null else fallback


# 队伍圆点（从右往左）：[{unit_id, center}]
func _team_dot_centers(side: String, rect: Rect2) -> Array:
	var out: Array = []
	if sim == null:
		return out
	var s: float = _scale
	var teams = _sim_get("teams", {})
	var ids: Array = (teams as Dictionary).get(side, []) if teams is Dictionary else []
	var n: int = ids.size()
	var right_center := Vector2(rect.end.x - 18.0 * s, rect.position.y + 18.0 * s)
	for i in n:
		out.append({"unit_id": str(ids[i]), "center": right_center - Vector2(float(n - 1 - i) * 26.0 * s, 0.0)})
	return out


# 在场 = 实心强调色带白圈；存活后备 = 实心灰；倒地 = 空心暗色 + 斜线
func _draw_team_dot(e: Dictionary, side: String, accent: Color) -> void:
	var s: float = _scale
	var uid: String = str(e["unit_id"])
	var center: Vector2 = e["center"]
	var unit = _units().get(uid)
	var alive: bool = unit != null and unit.is_alive()
	if not alive:
		draw_arc(center, 8.0 * s, 0.0, TAU, 20, DIM, 2.0 * s, true)
		draw_line(center - Vector2(5.0, 5.0) * s, center + Vector2(5.0, 5.0) * s, DIM, 2.0 * s)
	elif uid == _active_id(side):
		draw_circle(center, 8.5 * s, accent)
		draw_arc(center, 11.0 * s, 0.0, TAU, 24, WHITE, 1.5 * s, true)
	else:
		draw_circle(center, 8.5 * s, MUTED)
		if side == viewer_side and is_dragging() and str((_press["card"] as Dictionary)["kind"]) == "swap":
			draw_arc(center, 12.0 * s, 0.0, TAU, 24, KIND_COLORS["swap"], 2.5 * s, true)


func _draw_banner(w: float) -> void:
	var s: float = _scale
	var r := Rect2(PAD * s, _field_rect.position.y + 10.0 * s, w - PAD * s * 2.0, 54.0 * s)
	draw_rect(r, Color(0.12, 0.09, 0.02, 0.92))
	draw_rect(r, GOLD, false, 3.0 * s)
	_text(_banner, Vector2(r.get_center().x, r.position.y + 36.0 * s), 26.0 * s, GOLD, 1, r.size.x - 20.0 * s)


func _draw_bottom(w: float, h: float) -> void:
	var s: float = _scale
	var pad: float = PAD * s
	var y0: float = _bottom_top()
	draw_rect(Rect2(0.0, y0, w, h - y0), PANEL)
	draw_line(Vector2(0.0, y0), Vector2(w, y0), PANEL_EDGE, 3.0 * s)

	# 资源行：精灵球 x/5（下一个球的进度画成扇形）+ 抽牌进度条与手牌数
	var st := _side_state(viewer_side)
	var balls: int = int(st.get("pokeballs", 0))
	var bmax: int = maxi(1, int((_cfg_section("resources").get("pokeballs", {}) as Dictionary).get("max", 5)))
	var bprog: float = clampf(float(st.get("pokeball_progress", 0.0)), 0.0, 1.0)
	var cy: float = y0 + RES_ROW_Y * s
	var r: float = 18.0 * s
	var flash: bool = _clock < _ball_flash_until
	for i in bmax:
		var c := Vector2(pad + r + float(i) * 44.0 * s, cy)
		if i < balls:
			_draw_ball(c, r, 1.0, flash and i == balls - 1)
		elif i == balls:
			_draw_ball(c, r, 0.0, false)
			if bprog > 0.0:
				draw_arc(c, r * 0.62, -PI * 0.5, -PI * 0.5 + TAU * bprog, 24, Color(GOLD, 0.9), r * 0.55, false)
		else:
			_draw_ball(c, r, 0.0, false)
	var bx: float = pad + float(bmax) * 44.0 * s + 2.0 * s
	_text("%d/%d" % [balls, bmax], Vector2(bx, cy + 9.0 * s), 26.0 * s, GOLD)
	var hand_max: int = maxi(1, int((_cfg_section("resources").get("draw", {}) as Dictionary).get("hand_max", 4)))
	# hand_count 含专属绝招牌；上限只约束普通牌，这里只数普通牌
	var hc: int = 0
	for c in _hand():
		if str((c as Dictionary).get("kind", "")) != "signature":
			hc += 1
	var dprog: float = clampf(float(st.get("draw_progress", 0.0)), 0.0, 1.0)
	var dx0: float = w * 0.5 + 40.0 * s
	_text("DRAW", Vector2(dx0, cy + 8.0 * s), 21.0 * s, MUTED)
	var bar := Rect2(dx0 + 66.0 * s, cy - 9.0 * s, w - pad - 64.0 * s - (dx0 + 66.0 * s), 18.0 * s)
	draw_rect(bar, BAR_BG)
	var full: bool = hc >= hand_max
	draw_rect(Rect2(bar.position + Vector2(2, 2) * s, Vector2((bar.size.x - 4.0 * s) * dprog, bar.size.y - 4.0 * s)), DIM if full else Color("8fd3ff"))
	_text("%d/%d" % [hc, hand_max], Vector2(w - pad, cy + 9.0 * s), 24.0 * s, WHITE if not full else ORANGE, 2)

	# 反馈行（为后备的绝招小卡让出右侧空间）
	var minis := 0
	for e in _card_slots():
		if bool((e as Dictionary)["mini"]):
			minis += 1
	var fb_w: float = w - pad * 2.0 - (float(minis) * (MINI_W + 8.0) * s)
	var ftext := _feedback
	var fcol := _feedback_color
	if _feedback_blink and int(_clock * 6.0) % 2 == 0:
		fcol = WHITE
	if is_dragging():
		var hint := _drag_hint()
		ftext = str(hint[0])
		fcol = hint[1]
	_text(ftext, Vector2(pad, y0 + FEED_Y * s), 24.0 * s, fcol, 0, fb_w)

	# 卡牌行
	var slots := _card_slots()
	var used: Dictionary = {}
	for e in slots:
		var d: Dictionary = e
		if not bool(d["sig"]):
			used[(d["rect"] as Rect2).position.x] = true
	for i in 4:
		var rr := get_hand_slot_rect(i)
		if not used.has(rr.position.x):
			_draw_empty_slot(rr, i == hc and not full, dprog)
	var has_sig := false
	for e in slots:
		var d: Dictionary = e
		if bool(d["sig"]) and not bool(d["mini"]):
			has_sig = true
	if not has_sig:
		_draw_signature_charging(get_signature_slot_rect())
	for e in slots:
		var d: Dictionary = e
		var card: Dictionary = d["card"]
		var cid: String = str(card["card_id"])
		if _pending.has(cid):
			continue
		if is_dragging() and str((_press["card"] as Dictionary)["card_id"]) == cid:
			_draw_slot_hole(d["rect"])
			continue
		var rect: Rect2 = d["rect"]
		var fb: Dictionary = _flyback.get(cid, {})
		if not fb.is_empty():
			var k: float = clampf((_clock - float(fb["t0"])) / FLYBACK_SECONDS, 0.0, 1.0)
			var e2: float = 1.0 - (1.0 - k) * (1.0 - k)
			var from: Vector2 = fb["from"]
			rect.position = from.lerp(rect.get_center(), e2) - rect.size * 0.5
		if _drawn_at.has(cid):
			var kk: float = clampf((_clock - float(_drawn_at[cid])) / 0.25, 0.0, 1.0)
			rect = rect.grow(-(1.0 - kk) * rect.size.x * 0.2)
		if _shake_start.has(cid):
			var t: float = _clock - float(_shake_start[cid])
			rect.position.x += sin(t * 55.0) * 10.0 * s * maxf(0.0, 1.0 - t / SHAKE_SECONDS)
		if bool(d["mini"]):
			_draw_mini_card(rect, card)
		elif bool(d["sig"]):
			_draw_signature_card(rect, card, 1.0)
		else:
			_draw_card(rect, card, 1.0)


func _draw_empty_slot(r: Rect2, next: bool, prog: float) -> void:
	var s: float = _scale
	draw_rect(r, CARD_DARK)
	var col := Color(DIM, 0.6)
	var dash: float = 12.0 * s
	var x: float = r.position.x
	while x < r.end.x:
		var x1: float = minf(x + dash, r.end.x)
		draw_line(Vector2(x, r.position.y), Vector2(x1, r.position.y), col, 2.0 * s)
		draw_line(Vector2(x, r.end.y), Vector2(x1, r.end.y), col, 2.0 * s)
		x += dash * 2.0
	if next and prog > 0.0:
		# 下一张牌的抽牌进度：从底部向上填充
		var fh: float = r.size.y * prog
		draw_rect(Rect2(r.position.x, r.end.y - fh, r.size.x, fh), Color("8fd3ff", 0.12))
		_text("%d%%" % roundi(prog * 100.0), Vector2(r.get_center().x, r.get_center().y + 8.0 * s), 22.0 * s, Color(MUTED, 0.8), 1)


func _draw_slot_hole(r: Rect2) -> void:
	draw_rect(r, CARD_DARK)
	draw_rect(r, Color(DIM, 0.5), false, 2.0 * _scale)


func _card_accent(card: Dictionary) -> Color:
	var kind: String = str(card["kind"])
	if kind == "terrain":
		return _terrain_color(str(card.get("arg", "")))
	var c: Color = KIND_COLORS.get(kind, MUTED)
	return c


# 普通卡：顶色条、费用（精灵球）、图标、名称（最多两行）、不可用原因
func _draw_card(rect: Rect2, card: Dictionary, alpha: float) -> void:
	var s: float = rect.size.y / CARD_H
	var info := _card_info(card)
	var ok: bool = bool(info["ok"])
	var accent := _card_accent(card)
	var a: float = alpha * (1.0 if ok else 0.55)
	var cid: String = str(card["card_id"])
	draw_rect(rect, Color(CARD, alpha))
	var edge := Color(accent, a)
	if _shake_start.has(cid):
		edge = RED
	draw_rect(rect, edge, false, 3.0 * s)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8.0 * s)), Color(accent, a))
	_draw_cost(Vector2(rect.position.x + 16.0 * s, rect.position.y + 28.0 * s), int(info["cost"]), s, a)
	_draw_glyph(str(card["kind"]), str(card.get("arg", "")), Vector2(rect.get_center().x, rect.position.y + 74.0 * s), 24.0 * s, Color(accent, a))
	var title := _card_title(card)
	var words := title.split(" ")
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 10.0 * s
	if words.size() >= 2:
		_text(words[0], Vector2(cx, rect.position.y + 124.0 * s), 23.0 * s, Color(WHITE, maxf(a, 0.7)), 1, mw)
		_text(" ".join(words.slice(1)), Vector2(cx, rect.position.y + 148.0 * s), 23.0 * s, Color(WHITE, maxf(a, 0.7)), 1, mw)
	else:
		_text(title, Vector2(cx, rect.position.y + 136.0 * s), 24.0 * s, Color(WHITE, maxf(a, 0.7)), 1, mw)
	if not ok:
		_text(str(info["reason_short"]), Vector2(cx, rect.position.y + 172.0 * s), 20.0 * s, RED if _shake_start.has(cid) else ORANGE, 1, mw)


# 绝招卡（就绪）：金色发光边框、宝可梦名、招式名、满蓄力环
func _draw_signature_card(rect: Rect2, card: Dictionary, alpha: float) -> void:
	var s: float = rect.size.y / CARD_H
	var info := _card_info(card)
	var ok: bool = bool(info["ok"])
	var a: float = alpha * (1.0 if ok else 0.6)
	var cid: String = str(card["card_id"])
	if ok:
		var pulse: float = 0.5 + 0.5 * sin(_clock * 6.0)
		for k in 3:
			draw_rect(rect.grow((4.0 + 4.0 * float(k)) * s), Color(GOLD, (0.35 - 0.1 * float(k)) * (0.5 + 0.5 * pulse) * alpha), false, 3.0 * s)
		var fresh: float = clampf(1.0 - (_clock - _sig_ready_at) / 0.6, 0.0, 1.0)
		if fresh > 0.0:
			draw_rect(rect.grow(16.0 * s * fresh), Color(WHITE, 0.6 * fresh), false, 4.0 * s)
	draw_rect(rect, Color(Color("332c18"), alpha))
	draw_rect(rect, RED if _shake_start.has(cid) else Color(GOLD, a), false, 3.0 * s)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8.0 * s)), Color(GOLD, a))
	var owner_name := _unit_name(str(card.get("unit_id", "")))
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 12.0 * s
	_text(owner_name, Vector2(rect.position.x + 10.0 * s, rect.position.y + 32.0 * s), 20.0 * s, Color(MUTED, maxf(a, 0.7)), 0, rect.size.x * 0.56)
	_draw_cost(Vector2(rect.end.x - 14.0 * s - 18.0 * s * float(maxi(0, int(info["cost"]) - 1)), rect.position.y + 26.0 * s), int(info["cost"]), s * 0.9, a)
	var rc := Vector2(cx, rect.position.y + 84.0 * s)
	draw_arc(rc, 34.0 * s, 0.0, TAU, 40, Color(GOLD, a), 7.0 * s, true)
	_draw_glyph("signature", "", rc, 20.0 * s, Color(WHITE, a))
	_text(_move_name(str(card.get("move_id", ""))), Vector2(cx, rect.position.y + 144.0 * s), 23.0 * s, Color(GOLD.lightened(0.3), maxf(a, 0.75)), 1, mw)
	if ok:
		_text("READY", Vector2(cx, rect.position.y + 171.0 * s), 21.0 * s, GREEN, 1, mw)
	else:
		_text(str(info["reason_short"]), Vector2(cx, rect.position.y + 171.0 * s), 21.0 * s, RED if _shake_start.has(cid) else ORANGE, 1, mw)


# 绝招槽（尚未蓄满）：在场宝可梦、招式名、蓄力进度环与百分比（冷却时显示剩余秒数）
func _draw_signature_charging(rect: Rect2) -> void:
	var s: float = rect.size.y / CARD_H
	draw_rect(rect, CARD_DARK)
	draw_rect(rect, Color(GOLD, 0.45), false, 2.0 * s)
	var u = _display_unit(viewer_side)
	if u == null:
		return
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 12.0 * s
	_text(str(u.display_name).to_upper(), Vector2(rect.position.x + 10.0 * s, rect.position.y + 32.0 * s), 20.0 * s, MUTED, 0, rect.size.x - 20.0 * s)
	var charge := _unit_charge(u)
	var rc := Vector2(cx, rect.position.y + 84.0 * s)
	draw_arc(rc, 34.0 * s, 0.0, TAU, 40, BAR_BG, 7.0 * s, true)
	if charge > 0.0:
		draw_arc(rc, 34.0 * s, -PI * 0.5, -PI * 0.5 + TAU * charge, 40, Color(GOLD, 0.85), 7.0 * s, false)
	var cd: float = float(_sim_unit_get(u, "signature_cooldown", 0.0))
	var center_text := ("%dS" % ceili(cd)) if cd > 0.0 else ("%d%%" % floori(charge * 100.0))
	_text(center_text, Vector2(cx, rc.y + 8.0 * s), 23.0 * s, WHITE, 1)
	_text(_move_name(_unit_signature_move(str(u.id))), Vector2(cx, rect.position.y + 144.0 * s), 23.0 * s, Color(GOLD, 0.7), 1, mw)
	_text("COOLDOWN" if cd > 0.0 else "CHARGING", Vector2(cx, rect.position.y + 171.0 * s), 20.0 * s, DIM.lightened(0.2), 1, mw)


# 后备宝可梦已生成的绝招小卡（禁用）
func _draw_mini_card(rect: Rect2, card: Dictionary) -> void:
	var s: float = _scale
	draw_rect(rect, Color("2a2618"))
	draw_rect(rect, Color(GOLD, 0.5), false, 2.0 * s)
	var cx: float = rect.get_center().x
	_text(_move_name(str(card.get("move_id", ""))), Vector2(cx, rect.position.y + 22.0 * s), 20.0 * s, Color(GOLD, 0.8), 1, rect.size.x - 10.0 * s)
	_text("OWNER BENCHED", Vector2(cx, rect.position.y + 44.0 * s), 20.0 * s, ORANGE, 1, rect.size.x - 10.0 * s)


func _draw_cost(left_center: Vector2, cost: int, s: float, a: float) -> void:
	for i in cost:
		_draw_ball(left_center + Vector2(float(i) * 18.0 * s, 0.0), 8.0 * s, a, false)


# 精灵球图标：fill > 0 为实心（透明度 = fill），0 为空槽
func _draw_ball(c: Vector2, r: float, fill: float, flash: bool) -> void:
	if fill <= 0.0:
		draw_circle(c, r, BAR_BG)
		draw_arc(c, r, 0.0, TAU, 24, Color(DIM, 0.9), maxf(1.0, r * 0.12), true)
		return
	var a := fill
	var rr := r * (1.15 if flash else 1.0)
	draw_circle(c, rr, Color(WHITE, a))
	var top := PackedVector2Array()
	var n := 12
	for k in n + 1:
		var ang := PI + PI * float(k) / float(n)
		top.append(c + Vector2(cos(ang), sin(ang)) * rr)
	draw_colored_polygon(top, Color(BALL_RED, a))
	draw_line(c - Vector2(rr, 0), c + Vector2(rr, 0), Color(0.08, 0.08, 0.1, a), maxf(1.0, rr * 0.2))
	draw_circle(c, rr * 0.32, Color(0.08, 0.08, 0.1, a))
	draw_circle(c, rr * 0.18, Color(WHITE, a))
	if flash:
		draw_arc(c, rr + 3.0, 0.0, TAU, 24, GOLD, 2.0, true)


func _draw_glyph(kind: String, arg: String, c: Vector2, r: float, col: Color) -> void:
	match kind:
		"swap":
			draw_arc(c, r * 0.8, PI * 1.1, PI * 1.9, 12, col, r * 0.2, true)
			draw_arc(c, r * 0.8, PI * 0.1, PI * 0.9, 12, col, r * 0.2, true)
			var t1 := c + Vector2(cos(PI * 1.9), sin(PI * 1.9)) * r * 0.8
			var t2 := c + Vector2(cos(PI * 0.9), sin(PI * 0.9)) * r * 0.8
			draw_colored_polygon(PackedVector2Array([t1 + Vector2(-r * 0.3, -r * 0.15), t1 + Vector2(r * 0.25, -r * 0.25), t1 + Vector2(0, r * 0.3)]), col)
			draw_colored_polygon(PackedVector2Array([t2 + Vector2(r * 0.3, r * 0.15), t2 + Vector2(-r * 0.25, r * 0.25), t2 + Vector2(0, -r * 0.3)]), col)
		"shield":
			var pts := PackedVector2Array([c + Vector2(-r * 0.8, -r * 0.8), c + Vector2(r * 0.8, -r * 0.8), c + Vector2(r * 0.8, 0.0), c + Vector2(0.0, r), c + Vector2(-r * 0.8, 0.0)])
			draw_colored_polygon(pts, Color(col, col.a * 0.35))
			pts.append(pts[0])
			draw_polyline(pts, col, r * 0.14, true)
		"terrain":
			if arg == "water":
				draw_circle(c + Vector2(0, r * 0.25), r * 0.6, col)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.52, r * 0.0), c + Vector2(0, -r * 0.95), c + Vector2(r * 0.52, r * 0.0)]), col)
			else:
				for k in 3:
					var bx := c.x + (float(k) - 1.0) * r * 0.55
					var h := r * (1.1 if k == 1 else 0.8)
					draw_colored_polygon(PackedVector2Array([Vector2(bx - r * 0.22, c.y + r * 0.7), Vector2(bx, c.y + r * 0.7 - h * 1.5), Vector2(bx + r * 0.22, c.y + r * 0.7)]), col)
		"signature":
			var star := PackedVector2Array()
			for k in 10:
				var ang := -PI * 0.5 + PI * float(k) / 5.0
				var rad := r if k % 2 == 0 else r * 0.45
				star.append(c + Vector2(cos(ang), sin(ang)) * rad)
			draw_colored_polygon(star, col)


# 拖拽层：目标条、跟手卡牌（偏到手指侧上方，不挡落点；在战场上缩小以免遮挡预览）、落点十字
func _draw_drag_layer() -> void:
	var s: float = _scale
	var card: Dictionary = _press["card"]
	var kind: String = str(card["kind"])
	var pos: Vector2 = _press["pos"]
	if kind == "swap" or kind == "shield":
		for chip in _strip_chips(kind):
			_draw_chip(chip, kind, (chip["rect"] as Rect2).has_point(pos))
	var over_field: bool = _field_rect.has_point(pos)
	var k: float = 0.55 if over_field else 0.85
	var slot: Rect2 = _press["slot"]
	var sz: Vector2 = slot.size * k
	var side_sign: float = -1.0 if pos.x > size.x * 0.5 else 1.0
	var center := pos + Vector2(side_sign * (sz.x * 0.5 + 26.0 * s), -(sz.y * 0.5 + 26.0 * s))
	center.x = clampf(center.x, sz.x * 0.5 + 4.0 * s, size.x - sz.x * 0.5 - 4.0 * s)
	# 手指在目标条上：卡牌整体抬到目标条上方，不遮挡头像卡
	if kind == "swap" or kind == "shield":
		var strip_top: float = _field_rect.end.y - (CHIP_H + 16.0) * s
		if pos.y >= strip_top - 8.0 * s and pos.y < _bottom_top():
			center.y = minf(center.y, strip_top - sz.y * 0.5 - 10.0 * s)
	var r := Rect2(center - sz * 0.5, sz)
	var legal: bool = bool(_hover_target.get("legal", false))
	var alpha: float = 0.85 if over_field else 1.0
	if kind == "signature":
		_draw_signature_card(r, card, alpha)
	else:
		_draw_card(r, card, alpha)
	var mark := WHITE if legal else Color(RED, 0.9)
	draw_rect(r.grow(3.0 * s), mark, false, 3.0 * s)
	draw_line(pos - Vector2(14.0 * s, 0), pos + Vector2(14.0 * s, 0), mark, 2.0 * s)
	draw_line(pos - Vector2(0, 14.0 * s), pos + Vector2(0, 14.0 * s), mark, 2.0 * s)
	draw_arc(pos, 8.0 * s, 0.0, TAU, 16, mark, 2.0 * s, true)


# 拖拽中反馈行显示的操作提示：[文案, 颜色]
func _drag_hint() -> Array:
	var card: Dictionary = _press["card"]
	var kind: String = str(card["kind"])
	var where: String = str(_hover_target.get("where", "none"))
	if where == "hand":
		return ["RELEASE TO CANCEL", MUTED]
	if bool(_hover_target.get("legal", false)):
		var check := _can_play(card, _hover_target.get("target", {}))
		if not bool(check.get("ok", false)):
			return ["%s - RELEASE TO TRY ANYWAY" % _reason_short(str(check.get("reason", ""))), ORANGE]
		return ["RELEASE TO PLAY", GREEN]
	match kind:
		"swap":
			return ["DROP ON A BENCH POKEMON", KIND_COLORS["swap"]]
		"shield":
			return ["DROP ON YOUR POKEMON", KIND_COLORS["shield"]]
		"terrain":
			return ["DROP ANYWHERE ON THE FIELD", _card_accent(card)]
	return ["AIM ON THE FIELD AND RELEASE", GOLD]


func _draw_chip(chip: Dictionary, kind: String, hover: bool) -> void:
	var s: float = _scale
	var r: Rect2 = chip["rect"]
	var accent: Color = KIND_COLORS[kind]
	var u = _units().get(str(chip["unit_id"]))
	if u == null:
		return
	draw_rect(r, Color(0.06, 0.09, 0.12, 0.9))
	if hover:
		draw_rect(r, Color(accent, 0.25))
	draw_rect(r, WHITE if hover else accent, false, (5.0 if hover else 3.0) * s)
	var cx: float = r.get_center().x
	var cr: Dictionary = _cfg_section("creatures").get(str(u.creature_id), {})
	var dot_col := Color.from_string(str(cr.get("placeholder_color", "c4ced5")), MUTED)
	draw_circle(Vector2(r.position.x + 26.0 * s, r.position.y + 50.0 * s), 14.0 * s, dot_col)
	_text("SWAP IN" if kind == "swap" else "SHIELD", Vector2(cx, r.position.y + 26.0 * s), 20.0 * s, accent, 1, r.size.x - 12.0 * s)
	_text(str(u.display_name).to_upper(), Vector2(r.position.x + 48.0 * s, r.position.y + 60.0 * s), 26.0 * s, WHITE, 0, r.size.x - 56.0 * s)
	var ratio: float = float(u.hp) / float(maxi(1, int(u.max_hp)))
	var bar := Rect2(r.position.x + 14.0 * s, r.position.y + 74.0 * s, r.size.x - 28.0 * s, 12.0 * s)
	draw_rect(bar, BAR_BG)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), GREEN if ratio > 0.5 else (GOLD if ratio > 0.2 else RED))
	_text("HP %d / %d" % [int(u.hp), int(u.max_hp)], Vector2(cx, r.position.y + 108.0 * s), 20.0 * s, MUTED, 1, r.size.x - 12.0 * s)


func _draw_tip(w: float) -> void:
	var s: float = _scale
	var anchor: Rect2 = _tip["rect"]
	var tw: float = minf(w - PAD * s * 2.0, 560.0 * s)
	var th: float = 84.0 * s
	var x: float = clampf(anchor.get_center().x - tw * 0.5, PAD * s, w - PAD * s - tw)
	var y: float = _bottom_top() - th - 12.0 * s
	var r := Rect2(x, y, tw, th)
	draw_rect(r, Color(0.05, 0.08, 0.11, 0.95))
	draw_rect(r, GOLD, false, 2.0 * s)
	_text(str(_tip["title"]), Vector2(r.position.x + 14.0 * s, r.position.y + 32.0 * s), 23.0 * s, GOLD, 0, tw - 28.0 * s)
	_text(str(_tip["body"]), Vector2(r.position.x + 14.0 * s, r.position.y + 66.0 * s), 20.0 * s, WHITE, 0, tw - 28.0 * s)


func _result_button_rects() -> Dictionary:
	var s: float = _scale
	var w: float = size.x
	var h: float = size.y
	var bw: float = 250.0 * s
	var bh: float = 100.0 * s
	var gap: float = 24.0 * s
	var y: float = h * 0.5 + 92.0 * s
	return {
		"rematch": Rect2(w * 0.5 - gap * 0.5 - bw, y, bw, bh),
		"exit": Rect2(w * 0.5 + gap * 0.5, y, bw, bh),
	}


func _result_button_label(id: String) -> String:
	if id == "rematch":
		return "WAITING FOR RIVAL" if (_result_mode == "duo" and _rematch_voted) else "REMATCH"
	return "LEAVE" if _result_mode == "duo" else "MENU"


func _draw_overlay(w: float, h: float) -> void:
	var s: float = _scale
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.07, 0.10, 0.78))
	var panel := Rect2(w * 0.5 - 300.0 * s, h * 0.5 - 220.0 * s, 600.0 * s, 440.0 * s)
	draw_rect(panel, PANEL)
	draw_rect(panel, _result_color, false, 4.0 * s)
	draw_rect(Rect2(panel.position, Vector2(panel.size.x, 10.0 * s)), _result_color)
	var cx: float = w * 0.5
	_text(_result_title, Vector2(cx, panel.position.y + 120.0 * s), 72.0 * s, _result_color, 1, panel.size.x - 40.0 * s)
	_text(_result_reason, Vector2(cx, panel.position.y + 178.0 * s), 30.0 * s, WHITE, 1)
	var t: int = int(_result_time)
	_text("TIME %02d:%02d" % [int(t / 60.0), t % 60], Vector2(cx, panel.position.y + 222.0 * s), 24.0 * s, MUTED, 1)
	var rects := _result_button_rects()
	for id in ["rematch", "exit"]:
		var r: Rect2 = rects[id]
		if _clock < float(_button_press_until.get(id, -1.0)):
			r = r.grow(-4.0 * s)
		var accent: Color = GOLD if id == "rematch" else MUTED
		var waiting: bool = id == "rematch" and _result_mode == "duo" and _rematch_voted
		draw_rect(r, BUTTON_BG)
		draw_rect(r, Color(accent, 0.5 if waiting else 1.0), false, 3.0 * s)
		draw_rect(Rect2(r.position, Vector2(r.size.x, 7.0 * s)), Color(accent, 0.5 if waiting else 1.0))
		var label := _result_button_label(id)
		var fs: float = 22.0 if waiting else 32.0
		var col := WHITE
		if waiting:
			col = Color(GOLD, 0.6 + 0.4 * sin(_clock * 4.0))
		_text(label, Vector2(r.get_center().x, r.position.y + (60.0 if not waiting else 58.0) * s), fs * s, col, 1, r.size.x - 16.0 * s)


# align: 0 左对齐 / 1 居中 / 2 右对齐；超过 max_width 时按比例缩小字号，但不低于 MIN_FONT_PX
func _text(value: String, at: Vector2, font_size: float, color: Color, align: int = 0, max_width: float = -1.0) -> void:
	if value == "":
		return
	var px: int = maxi(MIN_FONT_PX, roundi(font_size))
	var width: float = _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if max_width > 0.0 and width > max_width:
		px = maxi(MIN_FONT_PX, int(floor(float(px) * max_width / width)))
		width = _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var x: float = at.x
	if align == 1:
		x -= width * 0.5
	elif align == 2:
		x -= width
	_min_font_px = mini(_min_font_px, px)
	draw_string(_font, Vector2(x, at.y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)
