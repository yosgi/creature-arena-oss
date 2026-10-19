extends Control

# 移动端竖屏战斗 HUD（契约见 docs/battle_contract.md「画面与 UI 接口」）。
# 顶部：双方状态卡 + 跨界倒计时 + 地形信息带；中部：战场区（输入穿透）；底部：能量条、反馈文字、三个指令按钮。
# HUD 只读 sim 状态，命令一律通过 command_requested 信号交给集成方，绝不直接修改 sim。
# 全部 _draw 自绘，单节点；输入穿透靠 _has_point 在战场区返回 false 实现。

signal command_requested(command: String, arg: String)
signal restart_requested()
signal layout_changed(field_rect: Rect2)

# 基准画布与分区高度（逻辑像素，乘以 _scale 使用）
const BASE_W := 720.0
const BASE_H := 1280.0
const PAD := 18.0
const PANEL_H := 150.0        # 状态卡面板
const TOP_H := 206.0          # 面板 + 地形信息带
const BOTTOM_H := 250.0       # 能量 + 反馈 + 按钮 + 底部安全边
const BUTTON_TOP := 112.0     # 按钮相对底部区域顶边的偏移
const BUTTON_H := 106.0

# 配色沿用早期界面样机（见 docs/mobile_battle_ui.md）
const BASE := Color("17232f")
const PANEL := Color("17212b")
const PANEL_EDGE := Color("526373")
const CARD := Color("283641")
const BUTTON_BG := Color("2b3945")
const BAR_BG := Color("10191f")
const BAND := Color("121b23")
const WHITE := Color("f4f7f5")
const MUTED := Color("c4ced5")
const DIM := Color("7d8b96")
const ENERGY := Color("f4cb61")
const GREEN := Color("60df85")
const RED := Color("ef6b5b")
const PLAYER_ACCENT := Color("f2d664")
const RIVAL_ACCENT := Color("ee965d")
const TERRAIN_COLORS := {
	"neutral": Color("c4ced5"),
	"grass": Color("7ed39c"),
	"water": Color("83c5df"),
}

const DEFAULT_FEEDBACK := "AUTO BATTLE"
const FEEDBACK_SECONDS := 2.6
const SHAKE_SECONDS := 0.45
const PRESS_SECONDS := 0.14
# 触摸与模拟鼠标去重窗口：同一位置、不同来源、该时间内的第二次按下视为同一次点击
const DEDUPE_MS := 350
const DEDUPE_DIST := 48.0

const BUTTON_ORDER: Array[String] = ["swap", "grass", "water"]
const BUTTON_DEFS := {
	"swap": {"command": "swap", "arg": "", "title": "SWAP", "accent": Color("c4a5e5")},
	"grass": {"command": "terrain", "arg": "grass", "title": "GRASS", "accent": Color("7ed39c")},
	"water": {"command": "terrain", "arg": "water", "title": "WATER", "accent": Color("83c5df")},
}

# 按钮上的不可用原因简写
const REASON_SHORT := {
	"insufficient_energy": "LOW ENERGY",
	"cooldown": "COOLDOWN",
	"no_bench": "NO BENCH",
	"swap_in_progress": "SWAPPING",
	"same_terrain": "ACTIVE",
	"battle_over": "OVER",
	"unknown_command": "N/A",
}

var sim = null                # 鸭子类型：契约中的 BattleSim 公开字段与方法

var _font: Font
var _scale := 1.0
var _field_rect := Rect2()
var _last_emitted_rect := Rect2(-1.0, -1.0, -1.0, -1.0)
var _button_rects: Dictionary = {}     # id -> Rect2（未抖动的命中区域）
var _rematch_rect := Rect2()

var _clock := 0.0                       # HUD 自身动画时钟（真实时间，与 sim 时间无关）
var _feedback := DEFAULT_FEEDBACK
var _feedback_color := MUTED
var _feedback_until := -1.0
var _press_until: Dictionary = {}       # id -> _clock
var _shake_start: Dictionary = {}       # id -> _clock
var _shown_energy := 0.0
var _energy_flash_until := -1.0
var _shown_hp: Dictionary = {"player": 1.0, "opponent": 1.0}
var _shown_hp_unit: Dictionary = {"player": "", "opponent": ""}
var _hit_flash_until: Dictionary = {"player": -1.0, "opponent": -1.0}
var _last_active_id: Dictionary = {"player": "", "opponent": ""}
var _terrain_pulse_until := -1.0

var _overlay_visible := false
var _result_title := ""
var _result_reason := ""
var _result_time := 0.0
var _result_color := WHITE

var _pending_press_kind := ""
var _pending_press_ms := -100000
var _pending_press_pos := Vector2.ZERO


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

func setup(battle_sim) -> void:
	sim = battle_sim
	_overlay_visible = false
	_result_title = ""
	_feedback = DEFAULT_FEEDBACK
	_feedback_color = MUTED
	_feedback_until = -1.0
	_press_until.clear()
	_shake_start.clear()
	_last_active_id = {"player": "", "opponent": ""}
	if sim != null:
		for side in ["player", "opponent"]:
			_last_active_id[side] = str(sim.active.get(side, ""))
	_shown_hp = {"player": 1.0, "opponent": 1.0}
	_shown_hp_unit = {"player": "", "opponent": ""}
	_shown_energy = float(_energy_of("player"))
	if sim != null and bool(sim.is_over):
		_show_result(str(sim.winner), "", float(sim.elapsed))
	_update_layout()
	if is_inside_tree():
		layout_changed.emit(_field_rect)
	queue_redraw()


func get_field_rect() -> Rect2:
	return _field_rect


func handle_event(ev: Dictionary) -> void:
	var type: String = str(ev.get("type", ""))
	var side: String = str(ev.get("side", ""))
	match type:
		"battle_started":
			_overlay_visible = false
			_set_feedback(DEFAULT_FEEDBACK, MUTED, 0.0)
		"command_executed":
			_on_command_executed(ev, side)
		"command_rejected":
			if side == "player":
				_on_player_rejected(ev)
		"unit_fainted":
			var unit_id: String = str(ev.get("unit_id", ""))
			if side == "player":
				_set_feedback("%s FAINTED" % _unit_name(unit_id), RED)
			else:
				_set_feedback("RIVAL %s FAINTED" % _unit_name(unit_id), GREEN)
		"unit_swapped":
			_on_unit_swapped(ev, side)
		"terrain_changed":
			_terrain_pulse_until = _clock + 0.8
		"terrain_expired":
			var expired: String = str(ev.get("terrain", ""))
			_set_feedback("%s FIELD EXPIRED" % _terrain_name(expired), MUTED)
			_terrain_pulse_until = _clock + 0.8
		"energy_changed":
			if side == "player" and int(ev.get("delta", 0)) > 0:
				_energy_flash_until = _clock + 0.45
		"damage":
			var target_side: String = _side_of(str(ev.get("target_id", "")))
			if target_side != "":
				_hit_flash_until[target_side] = _clock + 0.25
		"battle_ended":
			_show_result(str(ev.get("winner", "")), str(ev.get("reason", "")), float(ev.get("time", _sim_elapsed())))
	queue_redraw()


# 以下为测试与演示用的只读辅助接口（契约之外，集成方无需使用）

func get_button_rect(id: String) -> Rect2:
	return _button_rects.get(id, Rect2())


func get_rematch_rect() -> Rect2:
	return _rematch_rect


func is_overlay_visible() -> bool:
	return _overlay_visible


func get_feedback_text() -> String:
	return _feedback


func get_result_text() -> String:
	return "%s|%s" % [_result_title, _result_reason]


func get_button_state(id: String) -> Dictionary:
	return _button_info(id)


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
	var pad: float = PAD * s
	var gap: float = 12.0 * s
	var bw: float = (w - pad * 2.0 - gap * 2.0) / 3.0
	var by: float = h - bottom + BUTTON_TOP * s
	for i in BUTTON_ORDER.size():
		_button_rects[BUTTON_ORDER[i]] = Rect2(pad + (bw + gap) * float(i), by, bw, BUTTON_H * s)
	_rematch_rect = Rect2(w * 0.5 - 160.0 * s, h * 0.5 + 92.0 * s, 320.0 * s, 100.0 * s)
	if _field_rect != _last_emitted_rect:
		_last_emitted_rect = _field_rect
		layout_changed.emit(_field_rect)


# 战场区返回 false，让触摸/鼠标落到下层（画面层 _unhandled_input 或其他 Control）
func _has_point(point: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return false
	if _overlay_visible:
		return true
	return point.y < _field_rect.position.y or point.y >= _field_rect.end.y


# ---------------------------------------------------------------- 输入

func _gui_input(event: InputEvent) -> void:
	var pos := Vector2.ZERO
	var kind := ""
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if not touch.pressed:
			return
		pos = touch.position
		kind = "touch"
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed or mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		pos = mouse.position
		kind = "mouse"
	else:
		return
	if is_inside_tree():
		accept_event()
	if not _accept_press(kind, pos):
		return
	_handle_press(pos)


# emulate_mouse_from_touch 打开时，一次触摸会先后到达 ScreenTouch 与模拟的 MouseButton。
# 记录上一次按下；另一种来源在短时间、近位置再次按下时视为同一次，消费掉配对后不再拦截。
func _accept_press(kind: String, pos: Vector2) -> bool:
	var now: int = Time.get_ticks_msec()
	if _pending_press_kind != "" and _pending_press_kind != kind \
			and now - _pending_press_ms <= DEDUPE_MS and pos.distance_to(_pending_press_pos) <= DEDUPE_DIST * maxf(_scale, 0.25):
		_pending_press_kind = ""
		return false
	_pending_press_kind = kind
	_pending_press_ms = now
	_pending_press_pos = pos
	return true


func _handle_press(pos: Vector2) -> void:
	if _overlay_visible:
		if _rematch_rect.has_point(pos):
			_press_until["rematch"] = _clock + PRESS_SECONDS
			restart_requested.emit()
			queue_redraw()
		return
	for id in BUTTON_ORDER:
		var rect: Rect2 = _button_rects.get(id, Rect2())
		if rect.has_point(pos):
			_press_until[id] = _clock + PRESS_SECONDS
			var def: Dictionary = BUTTON_DEFS[id]
			# 无论是否可用都发出，由 sim 判定并产生 command_rejected，HUD 再给反馈
			command_requested.emit(str(def["command"]), str(def["arg"]))
			queue_redraw()
			return


# ---------------------------------------------------------------- 事件反馈

func _on_command_executed(ev: Dictionary, side: String) -> void:
	var command: String = str(ev.get("command", ""))
	var arg: String = str(ev.get("arg", ""))
	if command == "swap":
		var incoming: String = _predict_swap_in(side)
		if side == "player":
			_set_feedback("SWAPPED TO %s" % incoming, GREEN)
		else:
			_set_feedback("RIVAL SWAPPED TO %s" % incoming, RIVAL_ACCENT)
	elif command == "terrain":
		if side == "player":
			_set_feedback("%s FIELD: %s" % [_terrain_name(arg), _terrain_description(arg)], _terrain_color(arg))
		else:
			_set_feedback("RIVAL SET %s FIELD" % _terrain_name(arg), RIVAL_ACCENT)
		_terrain_pulse_until = _clock + 0.8


func _on_player_rejected(ev: Dictionary) -> void:
	var command: String = str(ev.get("command", ""))
	var arg: String = str(ev.get("arg", ""))
	var reason: String = str(ev.get("reason", ""))
	var text := "COMMAND REJECTED"
	match reason:
		"insufficient_energy":
			text = "NOT ENOUGH ENERGY"
		"cooldown":
			text = "SWAP ON COOLDOWN" if command == "swap" else "FIELD ON COOLDOWN"
		"no_bench":
			text = "NO BENCH UNIT TO SWAP IN"
		"swap_in_progress":
			text = "SWAP IN PROGRESS"
		"same_terrain":
			text = "%s FIELD ALREADY ACTIVE" % _terrain_name(arg)
		"battle_over":
			text = "BATTLE IS OVER"
		"unknown_command":
			text = "UNKNOWN COMMAND"
	_set_feedback(text, RED)
	var id: String = _button_id_for(command, arg)
	if id != "":
		_shake_start[id] = _clock


func _on_unit_swapped(ev: Dictionary, side: String) -> void:
	var in_name: String = _unit_name(str(ev.get("in_id", "")))
	var out_name: String = _unit_name(str(ev.get("out_id", "")))
	var forced: bool = bool(ev.get("forced", false))
	if forced:
		if side == "player":
			_set_feedback("%s DOWN • %s SENT OUT" % [out_name, in_name], WHITE)
		else:
			_set_feedback("RIVAL SENT OUT %s" % in_name, RIVAL_ACCENT)
	elif side == "player":
		_set_feedback("SWAPPED TO %s" % in_name, GREEN)
	else:
		_set_feedback("RIVAL SWAPPED TO %s" % in_name, RIVAL_ACCENT)


func _show_result(winner: String, reason: String, time_sec: float) -> void:
	_overlay_visible = true
	match winner:
		"player":
			_result_title = "VICTORY"
			_result_color = GREEN
		"opponent":
			_result_title = "DEFEAT"
			_result_color = RED
		_:
			_result_title = "DRAW"
			_result_color = ENERGY
	match reason:
		"knockout":
			_result_reason = "KNOCKOUT"
		"time_limit":
			_result_reason = "TIME UP"
		_:
			_result_reason = reason.to_upper()
	_result_time = time_sec


func _set_feedback(text: String, color: Color, seconds: float = FEEDBACK_SECONDS) -> void:
	_feedback = text.to_upper()
	_feedback_color = color
	_feedback_until = _clock + seconds if seconds > 0.0 else -1.0


# ---------------------------------------------------------------- 每帧

func _process(delta: float) -> void:
	_clock += delta
	if _feedback_until > 0.0 and _clock >= _feedback_until:
		_feedback = DEFAULT_FEEDBACK
		_feedback_color = MUTED
		_feedback_until = -1.0
	if sim != null:
		var target: float = float(_energy_of("player"))
		# 增长时平滑动画，消耗时更快回落
		var speed: float = 70.0 if target >= _shown_energy else 200.0
		_shown_energy = move_toward(_shown_energy, target, speed * delta)
		for side in ["player", "opponent"]:
			_update_shown_hp(side, delta)
	queue_redraw()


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

func _cfg() -> Dictionary:
	if sim == null or sim.config == null:
		return {}
	var d: Dictionary = sim.config.data
	return d


func _cfg_section(name: String) -> Dictionary:
	var d: Dictionary = _cfg().get(name, {})
	return d


func _energy_of(side: String) -> int:
	if sim == null:
		return 0
	return int(sim.energy.get(side, 0))


func _energy_max() -> int:
	return maxi(1, int(_cfg_section("energy").get("max", 100)))


func _sim_elapsed() -> float:
	return float(sim.elapsed) if sim != null else 0.0


func _time_limit() -> float:
	return float(_cfg_section("sim").get("match_time_limit", 0.0))


func _terrain_def(id: String) -> Dictionary:
	var d: Dictionary = _cfg_section("terrains").get(id, {})
	return d


func _terrain_name(id: String) -> String:
	return str(_terrain_def(id).get("display_name", id)).to_upper()


func _terrain_description(id: String) -> String:
	return str(_terrain_def(id).get("description", "")).to_upper()


func _terrain_color(id: String) -> Color:
	var c: Color = TERRAIN_COLORS.get(id, MUTED)
	return c


func _command_cooldown_total(command: String) -> float:
	var d: Dictionary = _cfg_section("commands").get(command, {})
	return float(d.get("cooldown", 0.0))


func _cooldown_left(side: String, command: String) -> float:
	if sim == null:
		return 0.0
	var cds: Dictionary = sim.cooldowns.get(side, {})
	return float(cds.get(command, 0.0))


func _unit_name(unit_id: String) -> String:
	if sim == null or unit_id == "":
		return "???"
	var unit = sim.units.get(unit_id)
	if unit == null:
		return unit_id.to_upper()
	return str(unit.display_name).to_upper()


func _side_of(unit_id: String) -> String:
	if sim == null or unit_id == "":
		return ""
	var unit = sim.units.get(unit_id)
	if unit == null:
		return ""
	return str(unit.side)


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
	return sim.units.get(last_id)


func _first_alive_bench(side: String):
	if sim == null:
		return null
	if sim.has_method("get_swap_target"):
		var target_id: String = sim.get_swap_target(side)
		return sim.units.get(target_id) if target_id != "" else null
	var bench: Array = sim.get_bench_units(side)
	for unit in bench:
		if unit != null and unit.is_alive():
			return unit
	return null


# command_executed(swap) 不带入场单位 id：若在场单位已不同于上一帧记录（或处于 entering）视为已换上，
# 否则取第一个存活后备。随后的 unit_swapped 事件会用确切的 in_id 再刷新一次文案。
func _predict_swap_in(side: String) -> String:
	if sim == null:
		return "???"
	var active_unit = sim.get_active_unit(side)
	if active_unit != null:
		var changed: bool = str(active_unit.id) != str(_last_active_id.get(side, ""))
		if changed or str(active_unit.state) == "entering":
			return str(active_unit.display_name).to_upper()
	var next_unit = _first_alive_bench(side)
	if next_unit != null:
		return str(next_unit.display_name).to_upper()
	if active_unit != null:
		return str(active_unit.display_name).to_upper()
	return "???"


func _button_id_for(command: String, arg: String) -> String:
	for id in BUTTON_ORDER:
		var def: Dictionary = BUTTON_DEFS[id]
		if str(def["command"]) == command and str(def["arg"]) == arg:
			return id
	return ""


# 汇总一个按钮当前的显示状态：费用、可用性、原因简写、冷却进度、附加说明
func _button_info(id: String) -> Dictionary:
	var def: Dictionary = BUTTON_DEFS[id]
	var command: String = str(def["command"])
	var arg: String = str(def["arg"])
	var info := {
		"title": str(def["title"]),
		"cost": 0,
		"cost_text": "",
		"ok": false,
		"reason": "",
		"status": "",
		"cooldown_frac": 0.0,
	}
	if sim == null:
		return info
	var cost: int = int(sim.get_command_cost(command, arg))
	var check: Dictionary = sim.can_execute("player", command, arg)
	var ok: bool = bool(check.get("ok", false))
	var reason: String = str(check.get("reason", ""))
	info["cost"] = cost
	info["cost_text"] = "%d ENERGY" % cost
	info["ok"] = ok
	info["reason"] = reason
	var cd_left: float = _cooldown_left("player", command)
	var cd_total: float = _command_cooldown_total(command)
	if cd_left > 0.0 and cd_total > 0.0:
		info["cooldown_frac"] = clampf(cd_left / cd_total, 0.0, 1.0)
	if ok:
		if command == "swap":
			var next_unit = _first_alive_bench("player")
			if next_unit != null:
				info["status"] = "IN: %s" % str(next_unit.display_name).to_upper()
			else:
				info["status"] = "READY"
		else:
			var dur: float = float(_terrain_def(arg).get("duration", 0.0))
			info["status"] = ("LASTS %dS" % roundi(dur)) if dur > 0.0 else "READY"
	elif reason == "cooldown":
		info["status"] = "COOLDOWN %.1fS" % cd_left
	else:
		info["status"] = str(REASON_SHORT.get(reason, reason.to_upper()))
	return info


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	if _font == null:
		_font = ThemeDB.fallback_font
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	_draw_top(w)
	_draw_bottom(w, h)
	if _overlay_visible:
		_draw_overlay(w, h)


func _draw_top(w: float) -> void:
	var s: float = _scale
	var pad: float = PAD * s
	var panel_h: float = PANEL_H * s
	var top_h: float = TOP_H * s
	draw_rect(Rect2(0.0, 0.0, w, panel_h), PANEL)
	# 地形信息带
	var band := Rect2(0.0, panel_h, w, top_h - panel_h)
	var terrain_id: String = str(sim.terrain) if sim != null else "neutral"
	var tcolor: Color = _terrain_color(terrain_id)
	draw_rect(band, BAND)
	if _clock < _terrain_pulse_until:
		var k: float = (_terrain_pulse_until - _clock) / 0.8
		draw_rect(band, Color(tcolor, 0.25 * k))
	draw_line(Vector2(0.0, panel_h), Vector2(w, panel_h), PANEL_EDGE, 2.0 * s)
	draw_line(Vector2(0.0, top_h), Vector2(w, top_h), PANEL_EDGE, 3.0 * s)

	var card_w: float = (w - pad * 3.0) * 0.5
	_draw_status_card(Rect2(pad, 12.0 * s, card_w, 116.0 * s), "player", "YOU", PLAYER_ACCENT)
	_draw_status_card(Rect2(pad * 2.0 + card_w, 12.0 * s, card_w, 116.0 * s), "opponent", "RIVAL", RIVAL_ACCENT)

	# 信息带第一行：左侧当前地形与剩余时间，右侧对手能量；中间留给计时器
	var side_w: float = w * 0.5 - 62.0 * s - pad
	var terrain_text := "FIELD: %s" % _terrain_name(terrain_id)
	if sim != null and terrain_id != "neutral" and float(sim.terrain_time_left) > 0.0:
		terrain_text += "  %dS" % ceili(float(sim.terrain_time_left))
	_text(terrain_text, Vector2(pad, panel_h + 26.0 * s), 20.0 * s, tcolor, 0, side_w)
	_text("RIVAL ENERGY %d" % _energy_of("opponent"), Vector2(w - pad, panel_h + 26.0 * s), 20.0 * s, MUTED, 2, side_w)
	# 第二行：地形效果描述
	_text(_terrain_description(terrain_id), Vector2(w * 0.5, panel_h + 50.0 * s), 18.0 * s, Color(MUTED, 0.85), 1, w - pad * 2.0)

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
		tcol = ENERGY
		edge = ENERGY
	var timer_rect := Rect2(w * 0.5 - 54.0 * s, panel_h - 20.0 * s, 108.0 * s, 40.0 * s)
	draw_rect(timer_rect, BASE)
	draw_rect(timer_rect, edge, false, 2.0 * s)
	_text("%02d:%02d" % [int(shown_sec / 60.0), shown_sec % 60], Vector2(timer_rect.get_center().x, timer_rect.position.y + 29.0 * s), 24.0 * s, tcol, 1)


func _draw_status_card(rect: Rect2, side: String, label: String, accent: Color) -> void:
	var s: float = _scale
	draw_rect(rect, CARD)
	var hit: bool = _clock < float(_hit_flash_until.get(side, -1.0))
	draw_rect(rect, RED if hit else PANEL_EDGE, false, 2.0 * s)
	draw_rect(Rect2(rect.position, Vector2(8.0 * s, rect.size.y)), accent)
	var x: float = rect.position.x + 20.0 * s
	var y: float = rect.position.y
	var inner_w: float = rect.size.x - 36.0 * s
	_text(label, Vector2(x, y + 24.0 * s), 19.0 * s, accent)
	_draw_team_dots(Vector2(rect.end.x - 16.0 * s, y + 17.0 * s), side, accent)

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
	# 掉血拖尾：先画较长的浅色，再画实际值
	if shown > actual:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * shown, inner.size.y)), Color(WHITE, 0.55))
	var hp_color := GREEN
	if actual <= 0.2:
		hp_color = RED
	elif actual <= 0.5:
		hp_color = ENERGY
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), inner.size.y)), hp_color)
	_text("HP %d / %d" % [hp, max_hp], Vector2(x, y + 106.0 * s), 20.0 * s, WHITE, 0, inner_w)


# 队伍余量圆点（从右往左）：在场 = 实心强调色带白圈；存活后备 = 实心灰；倒地 = 空心暗色
func _draw_team_dots(right_center: Vector2, side: String, accent: Color) -> void:
	if sim == null:
		return
	var s: float = _scale
	var ids: Array = sim.teams.get(side, [])
	var active_id: String = str(sim.active.get(side, ""))
	var n: int = ids.size()
	for i in n:
		var uid: String = str(ids[i])
		var center := right_center - Vector2(float(n - 1 - i) * 22.0 * s, 0.0)
		var unit = sim.units.get(uid)
		var alive: bool = unit != null and unit.is_alive()
		if not alive:
			draw_arc(center, 6.5 * s, 0.0, TAU, 20, DIM, 2.0 * s, true)
			draw_line(center - Vector2(4.0, 4.0) * s, center + Vector2(4.0, 4.0) * s, DIM, 2.0 * s)
		elif uid == active_id:
			draw_circle(center, 7.0 * s, accent)
			draw_arc(center, 9.5 * s, 0.0, TAU, 24, WHITE, 1.5 * s, true)
		else:
			draw_circle(center, 7.0 * s, MUTED)


func _draw_bottom(w: float, h: float) -> void:
	var s: float = _scale
	var pad: float = PAD * s
	var y: float = h - BOTTOM_H * s
	draw_rect(Rect2(0.0, y, w, h - y), PANEL)
	draw_line(Vector2(0.0, y), Vector2(w, y), PANEL_EDGE, 3.0 * s)

	var emax: int = _energy_max()
	var energy_now: int = _energy_of("player")
	_text("TACTICAL ENERGY", Vector2(pad, y + 32.0 * s), 20.0 * s, WHITE)
	_text("%d / %d" % [energy_now, emax], Vector2(w - pad, y + 32.0 * s), 22.0 * s, ENERGY, 2)
	var bar := Rect2(pad, y + 42.0 * s, w - pad * 2.0, 20.0 * s)
	draw_rect(bar, BAR_BG)
	var inner := Rect2(bar.position + Vector2(2.0, 2.0) * s, bar.size - Vector2(4.0, 4.0) * s)
	var frac: float = clampf(_shown_energy / float(emax), 0.0, 1.0)
	var fill_color := ENERGY
	if _clock < _energy_flash_until:
		fill_color = ENERGY.lerp(WHITE, 0.45 * (_energy_flash_until - _clock) / 0.45)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * frac, inner.size.y)), fill_color)
	if _clock < _energy_flash_until:
		draw_rect(bar, Color(ENERGY, 0.8), false, 2.0 * s)
	# 各指令费用刻度
	if sim != null:
		var marks: Array[int] = [int(sim.get_command_cost("swap", "")), int(sim.get_command_cost("terrain", "grass"))]
		for cost in marks:
			if cost > 0 and cost < emax:
				var mx: float = inner.position.x + inner.size.x * float(cost) / float(emax)
				draw_line(Vector2(mx, bar.position.y - 3.0 * s), Vector2(mx, bar.end.y + 3.0 * s), Color(WHITE, 0.55), 2.0 * s)

	_text(_feedback, Vector2(pad, y + 95.0 * s), 22.0 * s, _feedback_color, 0, w - pad * 2.0)

	for id in BUTTON_ORDER:
		_draw_command_button(id)


func _draw_command_button(id: String) -> void:
	var s: float = _scale
	var base_rect: Rect2 = _button_rects.get(id, Rect2())
	var def: Dictionary = BUTTON_DEFS[id]
	var accent: Color = def["accent"]
	var info: Dictionary = _button_info(id)
	var ok: bool = bool(info["ok"])
	var rect := base_rect
	# 抖动（命令被拒）
	var shake_t: float = _clock - float(_shake_start.get(id, -100.0))
	var shaking: bool = shake_t >= 0.0 and shake_t < SHAKE_SECONDS
	if shaking:
		rect.position.x += sin(shake_t * 55.0) * 10.0 * s * (1.0 - shake_t / SHAKE_SECONDS)
	# 按下：内缩 + 提亮
	var pressed: bool = _clock < float(_press_until.get(id, -1.0))
	if pressed:
		rect = rect.grow(-4.0 * s)
	var alpha: float = 1.0 if ok else 0.45
	draw_rect(rect, BUTTON_BG.lerp(accent, 0.22) if pressed else BUTTON_BG)
	# 冷却进度：从按钮底部向上的暗色遮罩随剩余时间缩短
	var cd: float = float(info["cooldown_frac"])
	if cd > 0.0:
		var cover_h: float = rect.size.y * cd
		draw_rect(Rect2(rect.position.x, rect.end.y - cover_h, rect.size.x, cover_h), Color(0.0, 0.0, 0.0, 0.35))
		draw_rect(Rect2(rect.position.x, rect.end.y - 6.0 * s, rect.size.x * (1.0 - cd), 6.0 * s), Color(accent, 0.9))
	var edge_color := Color(accent, alpha)
	if shaking:
		edge_color = RED
	draw_rect(rect, edge_color, false, 3.0 * s)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 7.0 * s)), Color(accent, alpha))
	var cx: float = rect.get_center().x
	var max_w: float = rect.size.x - 12.0 * s
	_text(str(info["title"]), Vector2(cx, rect.position.y + 42.0 * s), 28.0 * s, Color(WHITE, alpha), 1, max_w)
	_text(str(info["cost_text"]), Vector2(cx, rect.position.y + 68.0 * s), 19.0 * s, Color(ENERGY if ok else MUTED, maxf(alpha, 0.7)), 1, max_w)
	var status_color := Color(MUTED, 0.95)
	if not ok:
		status_color = RED if shaking else Color("f0a868")
	_text(str(info["status"]), Vector2(cx, rect.position.y + 94.0 * s), 19.0 * s, status_color, 1, max_w)


func _draw_overlay(w: float, h: float) -> void:
	var s: float = _scale
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.07, 0.10, 0.78))
	var panel := Rect2(w * 0.5 - 290.0 * s, h * 0.5 - 220.0 * s, 580.0 * s, 440.0 * s)
	draw_rect(panel, PANEL)
	draw_rect(panel, _result_color, false, 4.0 * s)
	draw_rect(Rect2(panel.position, Vector2(panel.size.x, 10.0 * s)), _result_color)
	var cx: float = w * 0.5
	_text(_result_title, Vector2(cx, panel.position.y + 120.0 * s), 72.0 * s, _result_color, 1, panel.size.x - 40.0 * s)
	_text(_result_reason, Vector2(cx, panel.position.y + 178.0 * s), 30.0 * s, WHITE, 1)
	var t: int = int(_result_time)
	_text("TIME %02d:%02d" % [int(t / 60.0), t % 60], Vector2(cx, panel.position.y + 222.0 * s), 24.0 * s, MUTED, 1)
	var r := _rematch_rect
	if _clock < float(_press_until.get("rematch", -1.0)):
		r = r.grow(-4.0 * s)
	draw_rect(r, BUTTON_BG)
	draw_rect(r, ENERGY, false, 3.0 * s)
	draw_rect(Rect2(r.position, Vector2(r.size.x, 7.0 * s)), ENERGY)
	_text("REMATCH", Vector2(r.get_center().x, r.position.y + 64.0 * s), 34.0 * s, WHITE, 1)


# align: 0 左对齐 / 1 居中 / 2 右对齐；超过 max_width 时按比例缩小字号
func _text(value: String, at: Vector2, font_size: float, color: Color, align: int = 0, max_width: float = -1.0) -> void:
	if value == "":
		return
	var px: int = maxi(8, roundi(font_size))
	var width: float = _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if max_width > 0.0 and width > max_width:
		px = maxi(8, int(floor(float(px) * max_width / width)))
		width = _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var x: float = at.x
	if align == 1:
		x -= width * 0.5
	elif align == 2:
		x -= width
	draw_string(_font, Vector2(x, at.y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)
