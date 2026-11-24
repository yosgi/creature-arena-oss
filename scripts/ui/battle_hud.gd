extends Control

# 移动端竖屏战斗 HUD（v3，契约见 docs/battle_contract.md v3 节与「画面、HUD、应用层接口」，布局见 docs/mobile_battle_ui.md）。
# 顶部：双方状态卡（YOU / RIVAL：当前主战 + 阶段星标、3 枚队员圆点〔在场 / 后备 / 助战中 / 倒地〕、HP、伙伴剩余时间）
#       + 跨界倒计时 + 场地信息带（技能触发的地形、对手精灵球与手牌数）；
# 中部：战场区（输入穿透给下层）；底部：精灵球 x/5 与进度、抽牌进度、设置齿轮、反馈文字、手牌（最多 4 张）+ 绝招卡槽。
# 出牌：按下卡牌拖动，战场上经 ArenaView.set_aim_preview 显示预览；松手落在合法目标 → card_play_requested，
# 否则卡牌飞回、不发信号。HUD 只读 sim，绝不直接修改 sim。全部 _draw 自绘，单节点。
# 文字：一律 Loc.t（battle.* 在 data/i18n/battle.json；名称类 content key 见 scripts/ui/battle_text.gd），字体 Loc.font()；
# 反馈 / 说明以 key + 参数保存，绘制时解析，切换语言（Loc.subscribe）即重绘，不影响手牌、HP 等状态。
# 字号下限按物理像素计算（含 canvas_items 拉伸与父节点缩放）：不低于 MIN_FONT_PX；放不下时先换行、再缩小、最后省略号，不溢出卡牌 / 按钮。
#
# 拖拽目标（单手拇指可达，详见 docs/mobile_battle_ui.md）：
#   swap      —— 战场底部"目标条"（每个存活后备一张头像卡）；也可放到本方主战附近（默认后备）或 YOU 卡（最近的后备圆点）。
#   shield    —— 目标条中的本方主战；也可放到本方主战附近或 YOU 卡。
#   partner   —— 目标条列出全部非主战队员：可召唤的为合法目标；助战中 / 冷却（剩余秒数）/ 倒地 / 已有伙伴等不可召唤的变灰并写明原因，
#                落在其上不出牌（抖动 + 原因提示）。也可放到 YOU 卡上对应的队员圆点。target = {"unit_id": 后备}
#   evolve    —— 目标条中的本方主战卡（显示"阶段 n → n+1"，满级显示 MAX 且不可落）；也可放到本方主战附近或 YOU 卡。
#   signature —— 战场任意处，松手点即瞄准点（经 ArenaView.screen_to_world，含视角翻转）。target = {"point": 世界坐标}
#   拖回底部手牌区或其它位置 = 取消。
# 音效：HUD 不播放音频，只发 ui_sound(ui_id)：card_pick（开始拖牌）、card_drop（合法松手出牌）、card_reject（被拒 / 落在不可用目标）、
#       card_return（取消飞回）、ui_click（轻点卡牌说明、结算按钮、设置齿轮）。战斗事件的声音由应用层按已结算事件播放。
#
# 卡面（P0：不查文档也能看懂）：费用（精灵球）+ 类型图标、短名称、一句效果、目标预览（换人 / 伙伴 = 可选后备头像，
#   进化 = 当前主战头像 → 下一形态头像，护盾 = 主战头像）；不可打时目标行换成原因。轻点看详情气泡（列出可换上 / 可召唤的名字、
#   进化"当前 → 下一形态"）。拖动时目标条与反馈行写出目标名字："换上：<名字>"、"召唤：<名字>"、"皮卡丘 → 雷丘"、
#   绝招"<所属宝可梦>：<招式>"；无效目标写出原因。目标来自核心契约 sim.card_targets(side, card_id)（缺失时按 v3 规则回退）。
# 2v2：顶部保留计时器和双方剩余宝可梦数；左侧箭头展开四席位的头像、HP、队员状态与精灵球。
#   护盾可作用于队友当前主战，其他卡牌仍只能作用于自己的宝可梦。
#   结算按 winner_team 与观察者队伍判断胜负，并显示队伍结果与双方剩余宝可梦数。1v1 外观与交互不变。
# 结算面板：击倒结束时先留 RESULT_BEAT 秒给战场收尾演出（arena_view：终结慢动作、K.O.、胜利彩纸 / 失败压暗），
#   再以 RESULT_INTRO 秒入场（胜利放大回弹 + 顶条高光，失败轻落）；面板就位前点按只跳过入场。
# v5（docs/v5_contract.md 第 2 节）：第 1 卡槽固定渲染常驻换人牌 "<side>_swap"（卡面"常驻 · 每次 n 球"、内框标记；打出后不隐藏、
#   不播消失 / 补抽 / 飞回动画；不可用时置灰写原因，含 swap_cooldown 剩余秒数），第 2–4 槽为随机牌；资源行"手牌 x/3"
#   （random_hand_count，常驻换人与绝招不计）。进化卡与详情写明"进化增加最大 HP，已损 HP 保留"，伙伴详情写新时长与伤害 / 抽牌倍率。
#   1v1 状态卡上主战与伙伴各一条状态图标条（类别图标 + 层数 + 剩余秒）。头像在固定圆框内按不透明区域裁切，不同体型都看得见。
# v7（docs/v7_unite_contract.md 第 5 节）：定位徽章（role_badge.gd，五定位外形 + 颜色；旧职业 id 按旧样式）画在 1v1 状态卡名字前、
#   2v2 紧凑卡头像右上、换人 / 伙伴牌目标头像与拖拽目标条头像右下角；get_role_badges() 返回最近一帧画出的徽章。
#   派生招式（<id>@<form>）的名称与定义按基础招式取（battle_text.gd base_move_id / move_def）。

signal card_play_requested(card_id: String, target: Dictionary)
signal restart_requested()
signal next_opponent_requested()
signal team_ping_requested(kind: String)
signal tutorial_step_completed(bit: int)
signal exit_requested()
signal layout_changed(field_rect: Rect2)
signal ui_sound(ui_id: String)
signal settings_requested()

const BattleText := preload("res://scripts/ui/battle_text.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const RoleBadge := preload("res://scripts/view/role_badge.gd")

# 基准画布与分区高度（逻辑像素，乘以 _scale 使用）
const BASE_W := 720.0
const BASE_H := 1280.0
const PAD := 18.0
const PANEL_H := 0.0        # 状态卡面板
const TOP_H := 62.0          # 面板 + 场地信息带
const TOP_H_2V2 := 62.0      # 四席位详情放入可折叠侧栏
const TOP_TIMER_W := 92.0
const TOP_TIMER_GAP := 14.0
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
const CHIP_W_SINGLE := 340.0  # 只有一个目标（进化 / 护盾）时目标条更宽，放得下"当前 → 下一形态"
const MINI_CARD_H := 68.0     # 2v2 紧凑状态卡
const MINI_CARD_STEP := 74.0
const GEAR_SIZE := 64.0       # 设置齿轮（资源行右端，右手拇指可达，不占战场）
const MIN_FONT_PX := 10       # 文字下限（物理像素）

const BASE := Color("102225")
const PANEL := Color("172c2d")
const PANEL_EDGE := Color("89764b")
const CARD := Color("27403d")
const CARD_DARK := Color("172d2e")
const BUTTON_BG := Color("20383a")
const BAR_BG := Color("0c1b1f")
const BAND := Color("0d1c20")
const WHITE := Color("f7eed9")
const MUTED := Color("c9cbb9")
const DIM := Color("7d8b96")
const GOLD := Color("f2cf70")
const GREEN := Color("60df85")
const RED := Color("ef6b5b")
const ORANGE := Color("f0a868")
const ALERT := Color("ff3b4e")
const PLAYER_ACCENT := Color("f2d664")
const RIVAL_ACCENT := Color("ee965d")
const PARTNER_COLOR := Color("7cf2c2")
const BALL_RED := Color("e8463c")
const TERRAIN_COLORS := {
	"neutral": Color("c4ced5"),
	"grass": Color("7ed39c"),
	"water": Color("83c5df"),
}
const KIND_COLORS := {
	"swap": Color("c4a5e5"),
	"shield": Color("8fd3ff"),
	"partner": Color("7cf2c2"),
	"evolve": Color("ffb347"),
	"signature": Color("f4cb61"),
}

const FEEDBACK_SECONDS := 2.6
const SHAKE_SECONDS := 0.45
const FLYBACK_SECONDS := 0.22
const RECYCLE_SECONDS := 0.8
const PENDING_SECONDS := 1.5       # 已发出出牌请求、等待 sim / 服务器结果的最长时间
const TIP_SECONDS := 2.6
const DRAG_THRESHOLD := 14.0       # 基准像素：超过即视为拖拽，否则为轻点
const UNIT_DROP_RADIUS := 110.0    # 基准像素：落在本方在场单位附近即算命中
# 触摸与模拟鼠标去重窗口：不同来源、该时间内、近位置的第二次按下视为同一次
const DEDUPE_MS := 350
const DEDUPE_DIST := 48.0

# 契约中的全部拒绝原因（卡面简写 battle.short.<reason>；长文案 reject.<reason> 由应用 agent 维护）
const REASONS: Array[String] = ["battle_over", "card_not_in_hand", "unknown_card", "insufficient_pokeballs", "invalid_target",
	"swap_in_progress", "no_bench", "same_terrain", "owner_not_active", "unit_busy", "signature_cooldown",
	"max_stage", "partner_active", "partner_cooldown", "swap_cooldown"]
# 目标条上会让目标"不可落"的原因（其余如精灵球不足、忙碌为临时状态：仍可松手，由权威方裁决）。
# fainted 是 card_targets 对倒地队员给出的原因（不是出牌拒绝原因）。
const BLOCKING_REASONS: Array[String] = ["max_stage", "partner_active", "partner_cooldown", "invalid_target", "no_bench",
	"battle_over", "card_not_in_hand", "unknown_card", "owner_not_active", "fainted"]
const RESULT_REASONS: Array[String] = ["knockout", "time_limit", "forfeit", "aborted"]
# 击倒结束时先留给战场收尾演出（终结慢动作、K.O. 字样、胜利彩纸 / 失败压暗）的时间，再弹出结算面板；
# 其余原因（超时 / 弃权 / 中止）直接进入面板动画。期间覆盖层已拦截输入，点按立即跳到面板。
const RESULT_BEAT := {"victory": 0.75, "defeat": 0.6}
const BattleAwards := preload("res://scripts/ui/battle_awards.gd")
const RESULT_INTRO := 0.28              # 面板入场：遮罩渐深 + 面板放大回弹（胜利）/ 轻微下落（失败）

var sim = null                # 鸭子类型：契约中的 BattleSim 公开字段与方法
var viewer_side := "player"

var _font: Font
var _scale := 1.0
var _phys := 1.0                        # 本地像素 → 物理像素
var _field_rect := Rect2()
var _last_emitted_rect := Rect2(-1.0, -1.0, -1.0, -1.0)
var _arena_view = null

var _clock := 0.0                       # HUD 自身动画时钟（真实时间，与 sim 时间无关）
# 合作开场 VS 画面：{top, top_sub, bottom, bottom_sub, caption}；剩余秒数由应用层每帧给出（服务端开场等待期间战斗不推进）
var _vs: Dictionary = {}
var _vs_left := 0.0
var _vs_total := 0.0
var _frame_cache: Dictionary = {}       # U-9：_process / _draw 期间的手牌与卡牌目标缓存（"hand" / "targets:<card_id>"）
var _frame_cache_on := false
var _feedback: Dictionary = {}          # 可翻译引用 {"loc", "params"}；空 = 默认提示
var _feedback_color := MUTED
var _feedback_until := -1.0
var _feedback_priority := 0
var _feedback_blink := false
var _feedback_last_ref: Dictionary = {}
var _feedback_last_at := -100.0
var _shown_balls := 0.0
var _ball_flash_until := -1.0
# 以下按席位记录（setup 时按 sim 的全部席位重建）
var _shown_hp: Dictionary = {"player": 1.0, "opponent": 1.0}
var _shown_hp_unit: Dictionary = {"player": "", "opponent": ""}
var _hit_flash_until: Dictionary = {"player": -1.0, "opponent": -1.0}
var _alert_until: Dictionary = {"player": -1.0, "opponent": -1.0}   # 状态卡醒目闪框（对手伙伴 / 进化 / 自动绝招）
var _last_active_id: Dictionary = {"player": "", "opponent": ""}
var _avatar_cache: Dictionary = {}       # "creature:stage" -> Texture2D（或 null）
var _avatar_crop: Dictionary = {}        # "creature:stage" -> Rect2（不透明区域裁切；不可读时为空矩形）
var _status_strips: Dictionary = {}      # side -> {active: [items], partner: [items]}（最近一帧，测试用）
var _role_badges: Array = []            # 最近一帧画出的定位徽章：[{where, unit_id, role, center, r}]（测试用）
var _terrain_pulse_until := -1.0
var _banner := ""
var _info_open := false
var _armed_card: Dictionary = {}

# 卡牌动画状态（键为 card_id）
var _shake_start: Dictionary = {}
var _pending: Dictionary = {}           # card_id -> {until, pos}
var _flyback: Dictionary = {}           # card_id -> {from, t0}
var _drawn_at: Dictionary = {}          # card_id -> _clock（新抽到的卡弹出）
var _recycling: Dictionary = {}         # card_id -> {card, rect, t0, sig, mini}（回收消失动画）
var _slot_cache: Dictionary = {}        # card_id -> {card, rect, sig, mini}（最近一次的卡牌位置，供回收动画）
var _sig_ready_at := -100.0
var _tip: Dictionary = {}               # {title(ref), body(ref), until, rect}

# 拖拽状态
var _press: Dictionary = {}             # {kind, index, card, start, pos, dragging, slot, mini}
var _hover_target: Dictionary = {}      # 最近一次的落点判定结果
var _last_press: Dictionary = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _last_release: Dictionary = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _ignored_kind := ""                 # 被去重吞掉的按下来源：其后续事件直到松开都忽略

# 结算覆盖层
var _overlay_visible := false
var _result_title := ""                 # victory / defeat / draw
var _result_reason := ""
var _result_time := 0.0
var _result_color := WHITE
var _result_mode := "solo"
var _result_team := ""                  # 2v2：win / lose / draw（队伍结果）；1v1 为空
var _result_at := -100.0                # 结算面板开始入场的 _clock（之前为战场收尾演出）
var _rematch_voted := false
var _button_press_until: Dictionary = {}
var _last_team_ping_at := -100.0
var _tutorial_steps := 7
var _tutorial_active := false
var _next_idle_hint_at := 9.0
var _idle_hint_until := -1.0
var _idle_hint_key := ""
var _battle_stats := {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
var _stats_seen := false
var _final_report: Dictionary = {}
var _report_open := false
var _report_side := ""
var _skip_award_animation := false

var _min_font_px := 9999
var _overflow_count := 0
var _ellipsis_count := 0
var _ellipsized: Array[String] = []     # 最近被截断的原文（测试诊断用）


func _ready() -> void:
	_font = Loc.font()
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


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


# 切换语言：所有文字都在绘制时按 key 解析，只需重绘（手牌、HP、拖拽等状态不变）
func _on_locale_changed(_code: String) -> void:
	_font = Loc.font()
	queue_redraw()


func _fit_viewport() -> void:
	var rect: Rect2 = get_viewport().get_visible_rect()
	position = rect.position
	size = rect.size


# ---------------------------------------------------------------- 公开接口

func setup(battle_sim, p_viewer_side: String = "player") -> void:
	sim = battle_sim
	viewer_side = p_viewer_side if p_viewer_side != "" else "player"
	_overlay_visible = false
	_result_title = ""
	_final_report = {}
	_report_open = false
	_skip_award_animation = false
	_report_side = viewer_side
	_rematch_voted = false
	_feedback = {}
	_feedback_color = MUTED
	_feedback_until = -1.0
	_feedback_priority = 0
	_feedback_last_ref = {}
	_feedback_last_at = -100.0
	_shake_start.clear()
	_pending.clear()
	_flyback.clear()
	_drawn_at.clear()
	_recycling.clear()
	_slot_cache.clear()
	_tip = {}
	_info_open = false
	_armed_card = {}
	_cancel_drag(false)
	_result_team = ""
	_next_idle_hint_at = _clock + 9.0
	_idle_hint_until = -1.0
	_idle_hint_key = ""
	_battle_stats = {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
	_stats_seen = false
	_avatar_cache.clear()
	_avatar_crop.clear()
	_status_strips.clear()
	_last_active_id = {}
	_alert_until = {}
	_shown_hp = {}
	_shown_hp_unit = {}
	_hit_flash_until = {}
	for side in _all_sides():
		_last_active_id[side] = str(_active_map().get(side, "")) if sim != null else ""
		_alert_until[side] = -1.0
		_shown_hp[side] = 1.0
		_shown_hp_unit[side] = ""
		_hit_flash_until[side] = -1.0
	_shown_balls = float(_side_state(viewer_side).get("pokeballs", 0))
	if sim != null and bool(sim.is_over):
		# 接入已结束的对局（重连 / 换屏）：没有收尾演出，面板直接就位
		_show_result(str(sim.winner), str(_sim_get("end_reason", "")), float(sim.elapsed), str(_sim_get("winner_team", "")), false)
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


# 结算覆盖层按钮："solo" → 再来一局 + 主菜单；"duo" → 再来一局（投票，按下后显示等待对手）+ 离开。
# 兼容并行开发期的旧调用形式 set_result_actions("REMATCH", "LEAVE" | "MENU")：第二个参数为 LEAVE 视为 duo。
func set_result_actions(mode: String, exit_label: String = "") -> void:
	if mode in ["duo", "solo", "coop", "random"]:
		_result_mode = mode
	else:
		_result_mode = "duo" if exit_label.to_upper() == "LEAVE" else "solo"
	_rematch_voted = false
	queue_redraw()


# 暂停 / 断线横幅（战场顶部），"" 清除。文案由调用方（应用层）本地化后传入，HUD 原样显示。
func set_status_banner(text: String) -> void:
	_banner = text
	queue_redraw()


# 开场 VS 画面：info 为空或 seconds <= 0 时隐藏。同一场内重复调用只更新剩余时间（总时长取首次）。
# 显示期间吞掉全部指针输入（开场不能出牌）。
func set_vs_intro(info: Dictionary, seconds: float) -> void:
	if info.is_empty() or seconds <= 0.0:
		if _vs_left > 0.0:
			queue_redraw()
		_vs_left = 0.0
		return
	if _vs_left <= 0.0 or _vs != info:
		_vs_total = maxf(seconds, 0.01)
	_vs = info
	_vs_left = minf(seconds, _vs_total)
	queue_redraw()


func get_vs_intro_left() -> float:
	return _vs_left


func set_tutorial_steps(bits: int, enabled: bool = true) -> void:
	_tutorial_steps = clampi(bits, 0, 7)
	_tutorial_active = enabled
	queue_redraw()


func show_team_ping(kind: String) -> void:
	if kind in ["focus", "shield"]:
		_feed("battle.ping.received." + kind, {}, TeamView.MATE, 2.5, 2, true)
		queue_redraw()


func show_team_ping_sent(kind: String) -> void:
	if kind in ["focus", "shield"]:
		_feed("battle.ping.sent." + kind, {}, TeamView.MATE, 1.8, 1)
		queue_redraw()


# 决胜战支援的提示（文案由调用方给 key / 参数；mate = 队友支援我，否则为支援方自己的反馈）
func show_support_feedback(key: String, params: Dictionary, mate: bool) -> void:
	_feed(key, params, TeamView.MATE if mate else GOLD, 2.5, 2, true)
	queue_redraw()


func show_reconnect_summary(info: Dictionary) -> void:
	var seconds := maxi(0, int(info.get("seconds", 0)))
	var clock_text := "%02d:%02d" % [seconds / 60, seconds % 60]
	if int(info.get("our_loss", -1)) >= 0:
		_feed("battle.reconnect.changes", {"time": clock_text, "ours": int(info.get("our_loss", 0)), "theirs": int(info.get("their_loss", 0))}, GOLD, 4.0, 2, true)
	else:
		_feed("battle.reconnect.current", {"time": clock_text}, GOLD, 4.0, 2, true)
	queue_redraw()


func handle_event(ev: Dictionary) -> void:
	var type: String = str(ev.get("type", ""))
	var side: String = str(ev.get("side", ""))
	var rel: String = _rel(side)
	var mine := rel == "self"
	var mate := rel == "mate"     # 2v2 队友：友方文案，不当作"对手"
	_track_battle_stats(ev, type)
	match type:
		"battle_started":
			_final_report = {}
			_report_open = false
			_report_side = viewer_side
			_overlay_visible = false
			_set_feedback({}, MUTED, 0.0, 0, true)
		"card_played":
			_on_card_played(ev, rel)
		"card_rejected":
			if mine:
				_on_rejected(str(ev.get("card_id", "")), str(ev.get("reason", "")))
		"card_recycled":
			if mine:
				_on_recycled(ev)
		"card_drawn":
			if mine:
				var card: Dictionary = ev.get("card", {})
				var cid: String = str(card.get("card_id", ""))
				if cid != "" and not _is_fixed_swap(card):
					_drawn_at[cid] = _clock   # 常驻换人牌不播补抽弹出
				if str(ev.get("reason", "")) != "start" and not card.is_empty():
					_feed("battle.feed.drew", {"card": _card_title_ref(card)}, MUTED, 1.6, 0)
		"pokeballs_changed":
			if mine and int(ev.get("delta", 0)) > 0:
				_ball_flash_until = _clock + 0.5
				if str(ev.get("reason", "")) == "damage_taken":
					_feed("battle.feed.ball_from_damage", {}, GOLD, 1.4, 0)
		"signature_ready":
			if mine:
				_sig_ready_at = _clock
				var uid: String = str(ev.get("unit_id", ""))
				_feed("battle.feed.sig_ready", {"move": _move_ref(_unit_signature_move(uid))}, GOLD, 2.2, 1)
		"signature_telegraph":
			var mref := _move_ref(str(ev.get("move_id", "")))
			if mine:
				_feed("battle.feed.sig_charging", {"name": _unit_ref(str(ev.get("unit_id", ""))), "move": mref}, GOLD, 2.0, 2)
			elif mate:
				_feed("battle.feed.mate_sig_charging", {"move": mref}, TeamView.MATE, 2.0, 1)
			else:
				_feed("battle.feed.rival_sig_charging", {"move": mref}, ALERT, maxf(1.6, float(ev.get("windup", 1.0)) + 0.4), 3, false, true)
		"signature_resolved":
			_on_signature_resolved(ev, rel)
		"signature_cancelled":
			var cref := _move_ref(_unit_signature_move(str(ev.get("unit_id", ""))))
			if mine:
				_feed("battle.feed.sig_interrupted", {"move": cref}, RED, FEEDBACK_SECONDS, 2, true)
			elif not mate:
				_feed("battle.feed.rival_sig_cancelled", {"move": cref}, GREEN, FEEDBACK_SECONDS, 2, true)
		"shield_applied":
			var red_pct: int = roundi(float(ev.get("reduction", 0.4)) * 100.0)
			if mine:
				_feed("battle.feed.shield_up", {"pct": red_pct, "seconds": roundi(float(ev.get("duration", 2.0)))}, KIND_COLORS["shield"], FEEDBACK_SECONDS, 1)
			elif not mate:
				_feed("battle.feed.rival_shield", {"name": _unit_ref(str(ev.get("unit_id", "")))}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"shield_expired":
			if mine and _side_of(str(ev.get("unit_id", ""))) == viewer_side:
				_feed("battle.feed.shield_faded", {}, MUTED, 1.2, 0)
		"unit_fainted":
			var unit_id: String = str(ev.get("unit_id", ""))
			if mine:
				_feed("battle.feed.fainted", {"name": _unit_ref(unit_id)}, RED, FEEDBACK_SECONDS, 2, true)
			elif mate:
				_feed("battle.feed.mate_fainted", {"name": _unit_ref(unit_id)}, TeamView.MATE, FEEDBACK_SECONDS, 1)
			else:
				_feed("battle.feed.rival_fainted", {"name": _unit_ref(unit_id)}, GREEN, FEEDBACK_SECONDS, 2, true)
		"unit_swapped":
			_on_unit_swapped(ev, rel)
		"partner_summoned":
			var pref := _unit_ref(str(ev.get("unit_id", "")))
			if mine:
				_feed("battle.feed.partner_in", {"name": pref}, PARTNER_COLOR, FEEDBACK_SECONDS, 1)
			elif mate:
				_feed("battle.feed.mate_partner_in", {"name": pref}, PARTNER_COLOR, FEEDBACK_SECONDS, 1)
			else:
				_feed("battle.feed.rival_partner_in", {"name": pref}, ALERT, FEEDBACK_SECONDS + 0.4, 3, false, true)
				_alert_until[side] = _clock + 1.6
		"partner_skill_used":
			var sref := _move_ref(str(ev.get("move_id", "")))
			if mine or mate:
				_feed("battle.feed.partner_skill", {"name": _unit_ref(str(ev.get("unit_id", ""))), "move": sref}, PARTNER_COLOR, FEEDBACK_SECONDS, 1 if mine else 0)
			else:
				_feed("battle.feed.rival_partner_skill", {"move": sref}, ALERT, FEEDBACK_SECONDS, 2, false, true)
		"partner_returned":
			var reason: String = str(ev.get("reason", ""))
			if reason == "timeout":
				if mine:
					_feed("battle.feed.partner_back", {"name": _unit_ref(str(ev.get("unit_id", "")))}, MUTED, 1.8, 1)
				elif not mate:
					_feed("battle.feed.rival_partner_back", {}, GREEN, 1.8, 1)
		"evolved":
			_on_evolved(ev, rel)
		"status_applied":
			if not bool(ev.get("refreshed", false)):
				var stref := BattleText.status_ref(str(ev.get("status", "")))
				var tname := _unit_ref(str(ev.get("unit_id", "")))
				var sdef: Dictionary = (_cfg_section("statuses").get(str(ev.get("status", "")), {}) as Dictionary)
				var importance := 2 if str(sdef.get("control", "")) != "" else 0
				if mine or mate:
					_feed("battle.feed.status", {"name": tname, "status": stref}, MUTED, 1.4, importance)
				else:
					_feed("battle.feed.rival_status", {"name": tname, "status": stref}, MUTED, 1.4, importance)
		"status_no_effect":
			# 招式状态被属性免疫拒绝（寄生种子对草属性）：说明招式没有效果，免得施放方以为技能没放出去
			var iref := _move_ref(str(ev.get("move_id", "")))
			var iname := _unit_ref(str(ev.get("unit_id", "")))
			# 本方施放的招式落空时提到普通优先级（不被抽牌等信息行盖掉）
			var ipri := 1 if _rel(_side_of(str(ev.get("source_id", "")))) == "self" else 0
			if mine or mate:
				_feed("battle.feed.status_no_effect", {"name": iname, "move": iref}, MUTED, 1.6, ipri)
			else:
				_feed("battle.feed.rival_status_no_effect", {"name": iname, "move": iref}, MUTED, 1.6, ipri)
		"skill_used":
			if str(ev.get("kind", "")) != "field":
				var kref := _move_ref(str(ev.get("move_id", "")))
				if mine or mate:
					_feed("battle.feed.skill", {"name": _unit_ref(str(ev.get("unit_id", ""))), "move": kref}, MUTED, 1.6, 0)
				else:
					_feed("battle.feed.rival_skill", {"name": _unit_ref(str(ev.get("unit_id", ""))), "move": kref}, RIVAL_ACCENT, 1.6, 0)
		"terrain_changed":
			_terrain_pulse_until = _clock + 0.8
			var tid: String = str(ev.get("terrain", ""))
			if tid != "" and tid != "neutral":
				var by_rel: String = _rel(str(ev.get("by_side", side)))
				var fref := BattleText.terrain_ref(tid, _cfg())
				if by_rel == "self":
					_feed("battle.feed.field_set", {"name": _unit_ref(str(ev.get("by_unit", ""))), "field": fref}, _terrain_color(tid), FEEDBACK_SECONDS, 1)
				elif by_rel == "mate":
					_feed("battle.feed.mate_field_set", {"field": fref}, _terrain_color(tid), FEEDBACK_SECONDS, 1)
				else:
					_feed("battle.feed.rival_field_set", {"field": fref}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"terrain_expired":
			var expired: String = str(ev.get("terrain", ""))
			_feed("battle.feed.field_expired", {"field": BattleText.terrain_ref(expired, _cfg())}, MUTED, FEEDBACK_SECONDS, 1)
			_terrain_pulse_until = _clock + 0.8
		"barrel_warning":
			_feed("battle.feed.barrel_incoming", {}, Color("ffd23f"), 1.6, 0)
		"barrel_broken":
			var pct: int = roundi(float(ev.get("amount", 0.5)) * 100.0)
			if mine:
				var key := "battle.feed.barrel_reward_ball"
				_feed(key, {"percent": pct}, GOLD, FEEDBACK_SECONDS, 1)
				_ball_flash_until = _clock + 0.5
			elif mate:
				_feed("battle.feed.mate_barrel", {}, TeamView.MATE, 1.8, 1)
		"protect_blocked":
			_feed("battle.feed.protected", {"name": _unit_ref(str(ev.get("unit_id", "")))}, KIND_COLORS["shield"], 1.4, 0)
		"damage":
			var target_side: String = _side_of(str(ev.get("target_id", "")))
			if target_side != "" and int(ev.get("amount", 1)) > 0 and not bool(ev.get("periodic", false)):
				_hit_flash_until[target_side] = _clock + 0.25
			# v5：暴击 / 守住挡下
			var src_id: String = str(ev.get("source_id", ""))
			if bool(ev.get("critical", false)) and src_id != "":
				var src_rel := _rel(_side_of(src_id))
				if src_rel == "self" or src_rel == "mate":
					_feed("battle.feed.crit", {"name": _unit_ref(src_id)}, GOLD, 1.6, 1)
				elif src_rel == "enemy":
					_feed("battle.feed.rival_crit", {"name": _unit_ref(src_id)}, RIVAL_ACCENT, 1.6, 1)
			elif int(ev.get("amount", 1)) <= 0 and bool(ev.get("protected", ev.get("blocked", false))):
				_feed("battle.feed.protected", {"name": _unit_ref(str(ev.get("target_id", "")))}, KIND_COLORS["shield"], 1.4, 0)
		"battle_ended":
			if ev.get("battle_report") is Dictionary:
				_final_report = ev["battle_report"].duplicate(true)
			_show_result(str(ev.get("winner", "")), str(ev.get("reason", "")), float(ev.get("time", _sim_elapsed())), str(ev.get("winner_team", "")))
	queue_redraw()


func _track_battle_stats(ev: Dictionary, type: String) -> void:
	if type == "battle_started":
		_battle_stats = {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
		_stats_seen = true
	elif type == "damage" and _rel(_side_of(str(ev.get("source_id", "")))) == "self":
		_battle_stats["damage"] += maxi(0, int(ev.get("amount", 0)))
		_stats_seen = true
	elif type == "heal" and _rel(_side_of(str(ev.get("unit_id", "")))) == "self":
		_battle_stats["healing"] += maxi(0, int(ev.get("amount", 0)))
		_stats_seen = true
	elif type == "card_played" and str(ev.get("side", "")) == viewer_side and not bool(ev.get("auto", false)):
		_battle_stats["cards"] += 1
		_stats_seen = true
		var step: int = int({"shield": 1, "evolve": 2, "signature": 4}.get(str(ev.get("kind", "")), 0))
		if step != 0 and (_tutorial_steps & step) == 0:
			_tutorial_steps |= step
			tutorial_step_completed.emit(step)
	elif type == "evolved" and str(ev.get("side", "")) == viewer_side:
		_battle_stats["evolutions"] += 1
		_stats_seen = true


func get_result_report_text() -> String:
	var report := _authoritative_report()
	if report.has("available") and not bool(report.available):
		return Loc.t("battle.result.data_unavailable")
	if bool(report.get("available", false)):
		var totals := {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
		for row in get_result_unit_rows(viewer_side):
			totals.damage += int(row.damage)
			totals.healing += int(row.healing)
		var seat: Dictionary = report.get("seats", {}).get(viewer_side, {})
		totals.cards = int(seat.get("cards", 0))
		totals.evolutions = int(seat.get("evolutions", 0))
		return Loc.t("battle.result.report", totals)
	if not _stats_seen:
		return ""
	return Loc.t("battle.result.report", _battle_stats)


func get_result_advice_text() -> String:
	var report := _authoritative_report()
	if report.has("available") and not bool(report.available):
		return ""
	if (not _stats_seen and not bool(report.get("available", false))) or _result_title != "defeat":
		return ""
	var stats: Dictionary = report.get("seats", {}).get(viewer_side, _battle_stats) if bool(report.get("available", false)) else _battle_stats
	if int(stats.get("cards", 0)) <= 1:
		return Loc.t("battle.result.tip.cards")
	if int(stats.get("evolutions", 0)) == 0:
		return Loc.t("battle.result.tip.evolve")
	return Loc.t("battle.result.tip.swap")


func _authoritative_report() -> Dictionary:
	if not _final_report.is_empty():
		return _final_report
	var report = _sim_get("battle_report")
	return report.summary() if report != null and report.has_method("summary") else {}


# Each evolution line retains one row; guest partners get their own row. This
# reads the current snapshot, not HUD event history, so reconnects are complete.
func get_result_unit_rows(side: String = "") -> Array:
	var report := _authoritative_report()
	if not bool(report.get("available", false)):
		return []
	var wanted := side if side != "" else viewer_side
	var rows: Array = []
	var counters: Dictionary = report.get("units", {})
	for uid in _units():
		var u = _units()[uid]
		if str(u.side) != wanted or not counters.has(str(uid)):
			continue
		var row: Dictionary = counters[str(uid)].duplicate()
		row["unit_id"] = str(uid)
		row["name"] = BattleText.resolve(_unit_ref(str(uid)))
		row["ultimate"] = Loc.t("battle.result.hit_casts", {"hits": int(row.get("hit_casts", 0)), "casts": int(row.get("attempts", 0))}) if int(row.get("attempts", 0)) > 0 else Loc.t("battle.result.no_offensive_casts", {"casts": int(row.get("casts", 0))})
		rows.append(row)
	return rows


# Award only the viewer's team; defeat uses "team standout", never a victory
# MVP label. Draw/aborted or incomplete data cannot fabricate an award.
func get_result_awards() -> Dictionary:
	if _result_title not in ["victory", "defeat"]:
		return {}
	var report := _authoritative_report()
	if not bool(report.get("available", false)):
		return {}
	var rows: Array = []
	var counters: Dictionary = report.get("units", {})
	for uid in counters:
		var u = _units().get(str(uid))
		if u == null or TeamView.team_of(sim, str(u.side)) != TeamView.team_of(sim, viewer_side):
			continue
		var row: Dictionary = counters[uid].duplicate()
		row["unit_id"] = str(uid)
		rows.append(row)
	return BattleAwards.select(rows)


func get_award_reveal_progress() -> float:
	return 1.0 if _skip_award_animation else clampf((_clock - _result_at - RESULT_INTRO - 0.08) / 0.55, 0.0, 1.0)


func _tutorial_card() -> Dictionary:
	if not _tutorial_active or _tutorial_steps == 7 or _overlay_visible:
		return {}
	for kind in ["shield", "evolve", "signature"]:
		var bit: int = {"shield": 1, "evolve": 2, "signature": 4}[kind]
		if (_tutorial_steps & bit) != 0:
			continue
		for slot in _card_slots():
			var card: Dictionary = slot["card"]
			if str(card.get("kind", "")) != kind or bool(slot.get("mini", false)):
				continue
			var active = _display_unit(viewer_side)
			if active == null:
				continue
			var target: Dictionary = {"unit_id": _active_id(viewer_side)} if kind != "signature" else {"point": _vec(active.position)}
			if bool(_can_play(card, target).get("ok", false)):
				return {"kind": kind, "rect": slot["rect"]}
	return {}


# ---------------------------------------------------------------- 测试与演示用只读辅助（契约之外）

# 当前反馈行文字（按当前语言解析）
func get_feedback_text() -> String:
	return BattleText.resolve(_feedback_ref())


func is_overlay_visible() -> bool:
	return _overlay_visible


# "标题|原因"（按当前语言解析）
func get_result_text() -> String:
	return "%s|%s" % [_result_title_text(), _result_reason_text()]


# 2v2 队伍结果行（按当前语言解析）；1v1 为空
func get_result_team_text() -> String:
	if _result_team == "" or not _overlay_visible:
		return ""
	var alive := _alive_by_relation()
	return BattleText.t("battle.result.team_line", {"result": BattleText.loc_ref("battle.result.team_%s" % _result_team), "ours": alive.x, "theirs": alive.y})


func get_result_button_rect(id: String) -> Rect2:
	var rects := _result_button_rects()
	return rects.get(id, Rect2())


func get_result_button_label(id: String) -> String:
	return _result_button_label(id)


func is_dragging() -> bool:
	return not _press.is_empty() and bool(_press.get("dragging", false))


# 状态卡矩形。which：1v1 为 "you" / "rival"；2v2 另有 "mate"、"foe1"（= "rival"）、"foe2"。不存在返回空矩形。
func get_status_card_rect(which: String) -> Rect2:
	if _team_mode():
		var side := ""
		match which:
			"you":
				side = viewer_side
			"mate":
				var m := _mates()
				side = str(m[0]) if not m.is_empty() else ""
			"rival", "foe1", "foe2":
				var e := _enemies()
				var i := 1 if which == "foe2" else 0
				side = str(e[i]) if e.size() > i else ""
		return get_player_card_rect(side)
	if which == "you":
		return get_player_card_rect(viewer_side)
	return get_player_card_rect(_rival_side())


# 某席位的状态卡矩形：1v1 为 YOU / RIVAL 卡；2v2 为紧凑卡（左列 我方 / 队友，右列 对手 1 / 2）
func get_player_card_rect(side: String) -> Rect2:
	var cards := _player_cards()
	return cards.get(side, Rect2())


func _player_cards() -> Dictionary:
	var out: Dictionary = {}
	if sim == null:
		return out
	var s: float = _scale
	var pad: float = PAD * s
	if not _team_mode():
		var timer := _top_timer_rect()
		var left := Rect2(pad, 8.0 * s, maxf(0.0, timer.position.x - TOP_TIMER_GAP * s - pad), 44.0 * s)
		var right_x := timer.end.x + TOP_TIMER_GAP * s
		var right := Rect2(right_x, 8.0 * s, maxf(0.0, size.x - pad - right_x), 44.0 * s)
		out[viewer_side] = left
		out[_rival_side()] = right
		return out
	var sides: Array = [viewer_side] + _mates() + _enemies()
	var width: float = minf(340.0 * s, size.x - pad * 2.0)
	var y: float = _field_rect.position.y + 66.0 * s
	for i in sides.size():
		out[str(sides[i])] = Rect2(pad, y + float(i) * MINI_CARD_STEP * s, width, MINI_CARD_H * s)
	return out


func _top_timer_rect() -> Rect2:
	var s: float = _scale
	var y := 8.0 * s
	return Rect2(size.x * 0.5 - TOP_TIMER_W * s * 0.5, y, TOP_TIMER_W * s, 38.0 * s)


# 状态卡上某队员圆点的中心（任一席位）；不存在返回 (-1, -1)
func get_team_dot_center(unit_id: String) -> Vector2:
	var cards := _player_cards()
	for side in cards:
		for e in _team_dot_centers(str(side), cards[side]):
			if str((e as Dictionary)["unit_id"]) == unit_id:
				return (e as Dictionary)["center"]
	return Vector2(-1, -1)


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


# 设置齿轮：资源行右端
func get_settings_button_rect() -> Rect2:
	var s: float = _scale
	var gs: float = GEAR_SIZE * s
	return Rect2(size.x - PAD * s - gs, _bottom_top() + RES_ROW_Y * s - gs * 0.5, gs, gs)


# 卡牌当前所在矩形（手牌槽 / 绝招槽 / 后备小卡）；不在手中返回空矩形
func get_card_rect(card_id: String) -> Rect2:
	for e in _card_slots():
		var d: Dictionary = e
		if str((d["card"] as Dictionary)["card_id"]) == card_id:
			return d["rect"]
	return Rect2()


# 拖拽某类卡时的目标条（战场底部）：[{unit_id, rect, legal, reason, label}]
func get_drop_chips(kind: String) -> Array:
	var card: Dictionary = {}
	for c in _hand():
		if str((c as Dictionary)["kind"]) == kind:
			card = c
			break
	if card.is_empty():
		card = {"card_id": "", "def_id": kind, "kind": kind, "arg": "", "unit_id": "", "move_id": ""}
	var out: Array = []
	for chip in _strip_chips(card):
		var d: Dictionary = (chip as Dictionary).duplicate()
		d["label"] = BattleText.resolve(d["label_ref"])
		d.erase("label_ref")
		d["name"] = BattleText.resolve(_unit_ref(str(d["unit_id"])))
		if kind == "evolve":
			d["next_name"] = BattleText.resolve(BattleText.next_form_ref(_units().get(str(d["unit_id"])), _cfg(), int(d.get("next_stage", 0))))
		out.append(d)
	return out


# 正在拖拽时反馈行的提示文字（按当前语言解析）；未拖拽返回 ""
func get_drag_hint_text() -> String:
	if not is_dragging():
		return ""
	return str(_drag_hint()[0])


# 卡面显示的文字（测试用）：{name, effect, reason, cost, targets: [目标行头像的 unit_id], owner, move}
func get_card_face(card_id: String) -> Dictionary:
	for c in _hand():
		var cd: Dictionary = c
		if str(cd["card_id"]) != card_id:
			continue
		var info := _card_info(cd)
		var out := {"name": BattleText.resolve(_card_face_name_ref(cd)), "effect": BattleText.resolve(_card_effect_ref(cd)),
			"reason": BattleText.resolve(info["short_ref"]) if not bool(info["ok"]) else "", "cost": int(info["cost"]), "targets": [], "owner": "", "move": ""}
		for t in _face_targets(cd):
			(out["targets"] as Array).append(str((t as Dictionary)["unit_id"]))
		if str(cd["kind"]) == "signature":
			out["owner"] = BattleText.resolve(_unit_ref(str(cd.get("unit_id", ""))))
			out["move"] = BattleText.resolve(_move_ref(str(cd.get("move_id", ""))))
		return out
	return {}


func get_card_state(card_id: String) -> Dictionary:
	for c in _hand():
		var cd: Dictionary = c
		if str(cd["card_id"]) == card_id:
			var info := _card_info(cd)
			var out := info.duplicate()
			out["reason_short"] = BattleText.resolve(info["short_ref"])
			out["status_text"] = BattleText.resolve(info["status_ref"]) if not (info["status_ref"] as Dictionary).is_empty() else ""
			out.erase("short_ref")
			out.erase("status_ref")
			return out
	return {}


# 资源行的随机手牌计数文字（"手牌 x/3"，按当前语言解析）
func get_hand_count_text() -> String:
	var hand_max: int = maxi(1, int((_cfg_section("resources").get("draw", {}) as Dictionary).get("hand_max", 3)))
	return Loc.t("battle.hud.hand_count", {"n": _random_hand_count(), "max": hand_max})


# 正在播放回收消失动画的卡牌 id
func get_recycling_ids() -> Array:
	return _recycling.keys()


# 自上次调用以来绘制过的最小字号（物理像素），调用后重置
func take_min_font_px() -> int:
	var v := _min_font_px
	_min_font_px = 9999
	return v


# 自上次调用以来超出可用宽度的文字次数（应恒为 0）与被省略号截断的次数，调用后重置
func take_overflow_count() -> int:
	var v := _overflow_count
	_overflow_count = 0
	return v


func take_ellipsis_count() -> int:
	var v := _ellipsis_count
	_ellipsis_count = 0
	return v


func take_ellipsized_texts() -> Array[String]:
	var v := _ellipsized.duplicate()
	_ellipsized.clear()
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
	var top: float = (TOP_H_2V2 if _team_mode() else TOP_H) * s
	var bottom: float = BOTTOM_H * s
	_field_rect = Rect2(0.0, top, w, maxf(0.0, h - top - bottom))
	if _field_rect != _last_emitted_rect:
		_last_emitted_rect = _field_rect
		if _arena_view != null:
			_arena_view.set_field_rect(_field_rect)
		layout_changed.emit(_field_rect)


# 底部区域里反馈文字行以下的起点（决胜战支援面板放在这里：盖住支援方用不到的手牌行，不挡反馈、资源行与齿轮）
func get_bottom_free_top() -> float:
	return _bottom_top() + (FEED_Y + 16.0) * _scale


func _bottom_top() -> float:
	return size.y - BOTTOM_H * _scale


# 本地像素 → 物理像素（含 canvas_items 拉伸与父节点缩放）
func _update_phys() -> void:
	if not is_inside_tree():
		_phys = 1.0
		return
	var xf: Transform2D = get_viewport().get_final_transform() * get_global_transform_with_canvas()
	_phys = maxf(0.05, xf.get_scale().x)


# 战场区返回 false，让触摸/鼠标落到下层（画面层或其他 Control）；拖拽中的事件由 GUI 焦点继续送到 HUD
func _has_point(point: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return false
	if _overlay_visible:
		return true
	if (_team_mode() and (_info_toggle_rect().has_point(point) or (_info_open and _info_panel_rect().has_point(point)))) or not _armed_card.is_empty():
		return true
	return point.y < _field_rect.position.y or point.y >= _field_rect.end.y


# ---------------------------------------------------------------- 输入

func _gui_input(event: InputEvent) -> void:
	if _vs_left > 0.0:
		if is_inside_tree():
			accept_event()
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.canceled:
			# 系统手势 / 来电打断：取消拖拽，不当作松手出牌
			_cancel_drag()
		elif touch.pressed:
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
	# 设置齿轮：任何时候可用（含结算覆盖层）
	if not (_overlay_visible and (_report_open or not get_result_awards().is_empty())) and get_settings_button_rect().grow(6.0 * _scale).has_point(pos):
		_button_press_until["gear"] = _clock + 0.14
		ui_sound.emit("ui_click")
		settings_requested.emit()
		queue_redraw()
		return
	if _overlay_visible:
		# 面板未就位时点按只跳过入场，避免收尾演出期间误触"再来一局 / 主菜单"
		if get_result_intro_progress() < 1.0:
			skip_result_intro()
			return
		_press_result_button(pos)
		return
	if _team_mode() and _info_toggle_rect().has_point(pos):
		_info_open = not _info_open
		ui_sound.emit("ui_click")
		queue_redraw()
		return
	if _team_mode() and _info_open:
		for ping_kind in _team_ping_rects():
			if (_team_ping_rects()[ping_kind] as Rect2).has_point(pos):
				if _clock - _last_team_ping_at >= 4.0:
					_last_team_ping_at = _clock
					team_ping_requested.emit(str(ping_kind))
					ui_sound.emit("ui_click")
				queue_redraw()
				return
	if not _armed_card.is_empty() and not _card_rect_at(pos):
		var armed := _armed_card
		_armed_card = {}
		_clear_preview()
		var picked := _drop_target(armed, pos)
		if bool(picked.get("legal", false)):
			_request_card(armed, picked["target"], pos)
		else:
			ui_sound.emit("card_return")
		queue_redraw()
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
		ui_sound.emit("ui_click")
		_show_charge_tip()


func _on_pointer_move(kind: String, index: int, pos: Vector2) -> void:
	if _press.is_empty() or str(_press["kind"]) != kind or int(_press["index"]) != index:
		return
	_press["pos"] = pos
	if not bool(_press["dragging"]) and pos.distance_to(_press["start"]) > DRAG_THRESHOLD * _scale:
		if bool(_press["mini"]):
			return   # 后备的绝招小卡不可拖
		_press["dragging"] = true
		ui_sound.emit("card_pick")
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
		_press = {}
		_clear_preview()
		if bool(drop.get("legal", false)):
			_request_card(card, drop["target"], pos)
		else:
			_flyback[cid] = {"from": pos, "t0": _clock}
			var blocked: String = str(drop.get("blocked_reason", ""))
			if blocked != "":
				# 落在不可用目标（如冷却中的后备、已满级）：抖动并提示原因，不出牌
				_shake_start[cid] = _clock
				_feed("battle.hint.blocked", {"reason": drop.get("blocked_ref", _short_ref(blocked))}, RED, FEEDBACK_SECONDS, 2, true)
				ui_sound.emit("card_reject")
			else:
				ui_sound.emit("card_return")
	else:
		_press = {}
		ui_sound.emit("ui_click")
		if str(card.get("kind", "")) == "evolve" or (str(card.get("kind", "")) == "shield" and not _team_mode()):
			var target_id := _active_id(viewer_side)
			if target_id != "" and bool(_can_play(card, {"unit_id": target_id}).get("ok", false)):
				_request_card(card, {"unit_id": target_id}, pos)
			else:
				_show_card_tip(card)
		else:
			_armed_card = {} if str(_armed_card.get("card_id", "")) == cid else card
			_update_armed_preview()
			if _armed_card.is_empty():
				_show_card_tip(card)
	queue_redraw()


func _request_card(card: Dictionary, target: Dictionary, pos: Vector2) -> void:
	var cid: String = str(card["card_id"])
	_pending[cid] = {"until": _clock + PENDING_SECONDS, "pos": pos}
	_armed_card = {}
	_clear_preview()
	_idle_hint_until = -1.0
	_next_idle_hint_at = _clock + 12.0
	ui_sound.emit("card_drop")
	card_play_requested.emit(cid, target)
	if str(card.get("kind", "")) != "signature":
		_flyback.erase(cid)


func _card_rect_at(pos: Vector2) -> bool:
	for slot in _card_slots():
		if (slot["rect"] as Rect2).has_point(pos):
			return true
	return false


func _cancel_drag(sound: bool = true) -> void:
	if not _press.is_empty():
		var card: Dictionary = _press["card"]
		if str(card.get("kind", "")) == "signature":
			_flyback[str(card["card_id"])] = {"from": _press["pos"], "t0": _clock}
		if sound and bool(_press.get("dragging", false)):
			ui_sound.emit("card_return")
	_press = {}
	_hover_target = {}
	_clear_preview()


func _clear_preview() -> void:
	_hover_target = {}
	if _arena_view != null:
		_arena_view.set_aim_preview({})


func _update_armed_preview() -> void:
	if _arena_view == null:
		return
	if _armed_card.is_empty() or str(_armed_card.get("kind", "")) != "signature":
		_clear_preview()
		return
	var enemies := _enemies()
	var foe = _display_unit(str(enemies[0])) if not enemies.is_empty() else null
	var point := _vec(foe.position) if foe != null else Vector2(240, 288)
	_arena_view.set_aim_preview({"kind": "signature", "point": point,
		"unit_id": str(_armed_card.get("unit_id", "")), "move_id": str(_armed_card.get("move_id", "")), "valid": true})


# 落点判定：{legal, target, where, chip_unit, blocked_reason, blocked_ref}
func _drop_target(card: Dictionary, pos: Vector2) -> Dictionary:
	var kind: String = str(card["kind"])
	var out := {"legal": false, "target": {}, "where": "none"}
	if pos.y >= _bottom_top():
		out["where"] = "hand"
		return out
	match kind:
		"swap", "shield", "partner", "evolve":
			for chip in _strip_chips(card):
				var cd: Dictionary = chip
				if (cd["rect"] as Rect2).has_point(pos):
					if bool(cd["legal"]):
						return {"legal": true, "target": {"unit_id": str(cd["unit_id"])}, "where": "chip", "chip_unit": str(cd["unit_id"])}
					return {"legal": false, "target": {}, "where": "chip", "chip_unit": str(cd["unit_id"]), "blocked_reason": str(cd["reason"]), "blocked_ref": cd["label_ref"]}
			var unit_id := ""
			var you := get_status_card_rect("you")
			var mate_hit := _teammate_target_at(pos)
			if mate_hit != "" and not you.has_point(pos):
				if kind == "shield" and mate_hit == _active_id(str(_mates()[0])):
					return {"legal": true, "target": {"unit_id": mate_hit}, "where": "mate", "chip_unit": mate_hit}
				# 换人、进化和伙伴仍只作用于自己的队伍。
				return {"legal": false, "target": {}, "where": "mate", "chip_unit": mate_hit, "blocked_reason": "not_yours",
					"blocked_ref": BattleText.loc_ref("battle.hint.not_yours")}
			if (not _team_mode() or _info_open) and you.has_point(pos):
				out["where"] = "status"
				match kind:
					"swap":
						unit_id = _nearest_team_dot(pos, true)
						if unit_id == "":
							unit_id = _swap_default()
					"partner":
						unit_id = _nearest_team_dot(pos, false)
						if unit_id == "":
							unit_id = _partner_default()
					_:
						unit_id = _active_id(viewer_side)
			elif _field_rect.has_point(pos) and kind != "partner":
				var act_id: String = _active_id(viewer_side)
				if act_id != "" and pos.distance_to(_unit_screen_pos(act_id)) <= UNIT_DROP_RADIUS * _scale:
					unit_id = _swap_default() if kind == "swap" else act_id
					out["where"] = "unit"
				else:
					out["where"] = "field"
			elif _field_rect.has_point(pos):
				out["where"] = "field"
			if unit_id != "":
				var check := _can_play(card, {"unit_id": unit_id})
				var reason: String = str(check.get("reason", ""))
				if BLOCKING_REASONS.has(reason):
					out["blocked_reason"] = reason
					out["blocked_ref"] = _target_block_ref(card, unit_id, reason)
					out["chip_unit"] = unit_id
				else:
					out["legal"] = true
					out["target"] = {"unit_id": unit_id}
		"signature":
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
		"signature":
			if str(drop.get("where", "")) == "field" and bool(drop.get("legal", false)):
				var target: Dictionary = drop["target"]
				var check := _can_play(card, target)
				preview = {"kind": kind, "point": target["point"], "unit_id": str(card.get("unit_id", "")), "valid": bool(check.get("ok", false)),
					"move_id": str(card.get("move_id", "")), "reason_text": BattleText.resolve(_short_ref(str(check.get("reason", ""))))}
		"swap", "shield", "partner", "evolve":
			var where: String = str(drop.get("where", "none"))
			if where == "mate":
				if kind == "shield" and bool(drop.get("legal", false)):
					preview = {"kind": kind, "unit_id": str(drop.get("chip_unit", "")), "valid": true}
				else:
					preview = {"kind": "blocked", "unit_id": str(drop.get("chip_unit", "")), "valid": false, "reason_text": Loc.t("battle.hint.not_yours")}
			elif where != "hand":
				var target2: Dictionary = drop.get("target", {})
				var uid: String = str(target2.get("unit_id", drop.get("chip_unit", "")))
				if uid == "":
					match kind:
						"swap":
							uid = _swap_default()
						"partner":
							uid = _partner_default()
						_:
							uid = _active_id(viewer_side)
				var check2 := _can_play(card, {"unit_id": uid} if uid != "" else {})
				preview = {"kind": kind, "unit_id": uid, "valid": bool(check2.get("ok", false)), "reason_text": BattleText.resolve(_short_ref(str(check2.get("reason", ""))))}
	_arena_view.set_aim_preview(preview)


# 2v2：落点处的队友目标（队友状态卡或队友在场的主战 / 伙伴附近）；没有返回 ""
func _teammate_target_at(pos: Vector2) -> String:
	if not _team_mode():
		return ""
	if _info_open:
		var cards := _player_cards()
		for side in _mates():
			var r: Rect2 = cards.get(side, Rect2())
			if r.has_point(pos):
				return _active_id(str(side))
	if not _field_rect.has_point(pos):
		return ""
	var own_id := _active_id(viewer_side)
	var own_d: float = pos.distance_to(_unit_screen_pos(own_id)) if own_id != "" else INF
	var best := ""
	var best_d := UNIT_DROP_RADIUS * _scale
	for side in _mates():
		for uid in [_active_id(str(side)), _partner_id(str(side))]:
			if str(uid) == "":
				continue
			var u = _units().get(str(uid))
			if u == null or not u.is_alive() or not bool(u.is_on_field()):
				continue
			var d: float = pos.distance_to(_unit_screen_pos(str(uid)))
			if d <= best_d and d < own_d:
				best_d = d
				best = str(uid)
	return best


func _show_card_tip(card: Dictionary) -> void:
	var cost := _cost_of(card)
	var title := BattleText.loc_ref("battle.tip.title", {"name": _card_title_ref(card), "cost": cost})
	var body: Dictionary = {}
	match str(card["kind"]):
		"swap":
			if _is_fixed_swap(card):
				body = BattleText.loc_ref("battle.tip.swap_fixed", {"cost": cost, "names": _target_names_ref(card)})
			else:
				body = BattleText.loc_ref("battle.tip.swap", {"names": _target_names_ref(card)})
		"shield":
			var def: Dictionary = _cfg_section("cards").get("shield", {})
			body = BattleText.loc_ref("battle.tip.shield", {"pct": roundi(float(def.get("damage_reduction", 0.4)) * 100.0), "seconds": roundi(float(def.get("duration", 2.0)))})
		"partner":
			var pdef: Dictionary = _cfg_section("cards").get("partner", {})
			# v5：伙伴削弱写进说明（时长、伤害倍率、抽牌进度倍率、召回冷却）
			body = BattleText.loc_ref("battle.tip.partner", {"seconds": roundi(float(pdef.get("duration", 5.0))), "cooldown": roundi(float(pdef.get("recall_cooldown", 18.0))),
				"atk": roundi(float(pdef.get("attack_mult", 0.8)) * 100.0), "names": _target_names_ref(card)})
		"evolve":
			var u = _display_unit(viewer_side)
			var st := _unit_stage(u)
			if st.x >= st.y:
				body = BattleText.loc_ref("battle.tip.evolve_max", {"name": _unit_ref(str(u.id) if u != null else "")})
			else:
				body = BattleText.loc_ref("battle.tip.evolve", {"from": _unit_ref(str(u.id) if u != null else ""), "to": BattleText.next_form_ref(u, _cfg()), "stage": st.x + 1, "max": st.y})
		"signature":
			var m := _move_def(str(card.get("move_id", "")))
			var shape := "battle.tip.shape_line" if str(m.get("shape", "")) == "line" else "battle.tip.shape_circle"
			var params := {"name": _unit_ref(str(card.get("unit_id", ""))), "shape": BattleText.loc_ref(shape), "range": roundi(float(m.get("range", 0))), "windup": "%.1f" % float(m.get("windup", 1.0))}
			if _auto_unlocked(str(card.get("unit_id", ""))):
				params["auto"] = BattleText.loc_ref("battle.tip.auto_note", {"seconds": "%.0f" % _auto_window()})
			else:
				params["auto"] = ""
			body = BattleText.loc_ref("battle.tip.signature", params)
	var info := _card_info(card)
	if not bool(info["ok"]) and str(info["reason"]) != "":
		body = BattleText.loc_ref("battle.tip.with_reason", {"reason": info["short_ref"], "body": body})
	_tip = {"title": title, "body": body, "until": _clock + TIP_SECONDS, "rect": get_card_rect(str(card["card_id"]))}


func _show_charge_tip() -> void:
	var u = _display_unit(viewer_side)
	if u == null:
		return
	var stage := _unit_stage(u)
	var locked := stage.x < stage.y
	var move_id := _charging_signature_move(u, stage)
	var charge := _unit_charge(u)
	_tip = {"title": BattleText.loc_ref("battle.tip.charge_title", {"name": _unit_ref(str(u.id)), "move": _move_ref(move_id)}),
		"body": BattleText.loc_ref("battle.tip.charge_locked" if locked else "battle.tip.charge", {"pct": roundi(charge * 100.0)}),
		"until": _clock + TIP_SECONDS, "rect": get_signature_slot_rect()}


func _press_result_button(pos: Vector2) -> void:
	if get_result_details_rect().has_point(pos):
		_report_open = not _report_open
		ui_sound.emit("ui_click")
		queue_redraw()
		return
	if _report_open:
		for side in _report_seat_rects():
			if (_report_seat_rects()[side] as Rect2).has_point(pos):
				_report_side = str(side)
				ui_sound.emit("ui_click")
				queue_redraw()
				return
	var rects := _result_button_rects()
	if (rects["rematch"] as Rect2).has_point(pos):
		_button_press_until["rematch"] = _clock + 0.14
		if _result_mode == "coop":
			ui_sound.emit("ui_click")
			next_opponent_requested.emit()
			queue_redraw()
			return
		if _result_mode == "duo":
			if _rematch_voted:
				return
			_rematch_voted = true
		ui_sound.emit("ui_click")
		restart_requested.emit()
	elif (rects["exit"] as Rect2).has_point(pos):
		_button_press_until["exit"] = _clock + 0.14
		ui_sound.emit("ui_click")
		exit_requested.emit()
	queue_redraw()


# ---------------------------------------------------------------- 事件反馈

func _on_card_played(ev: Dictionary, rel: String) -> void:
	var cid: String = str(ev.get("card_id", ""))
	if rel == "self":
		_pending.erase(cid)
	var kind: String = str(ev.get("kind", ""))
	var target: Dictionary = ev.get("target", {})
	match kind:
		"swap":
			var in_ref := _unit_ref(str(target.get("unit_id", "")))
			if rel == "self":
				_feed("battle.feed.go", {"name": in_ref}, GREEN, FEEDBACK_SECONDS, 1)
			elif rel == "mate":
				_feed("battle.feed.mate_swapped", {"name": in_ref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
			else:
				_feed("battle.feed.rival_swapped", {"name": in_ref}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"shield":
			if rel == "enemy":
				_feed("battle.feed.rival_shield", {"name": _unit_ref(str(target.get("unit_id", _active_id(str(ev.get("side", ""))))))}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"signature":
			if bool(ev.get("auto", false)):
				var mref := _move_ref(_unit_signature_move(str(ev.get("unit_id", ""))))
				if rel == "self":
					_feed("battle.feed.auto_cast", {"move": mref}, GOLD, FEEDBACK_SECONDS, 2, true)
				elif rel == "mate":
					_feed("battle.feed.mate_auto_cast", {"move": mref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
				else:
					_feed("battle.feed.rival_auto_cast", {"move": mref}, ALERT, FEEDBACK_SECONDS, 3, true, true)
					_alert_until[str(ev.get("side", ""))] = _clock + 1.6
		_:
			pass   # 伙伴 / 进化：随后的 partner_summoned / evolved 给出具体文案


func _on_rejected(card_id: String, reason: String) -> void:
	var p: Dictionary = _pending.get(card_id, {})
	_pending.erase(card_id)
	if not p.is_empty() and not card_id.begins_with("%s_" % viewer_side):
		_flyback[card_id] = {"from": p["pos"], "t0": _clock}
	_shake_start[card_id] = _clock
	_feed_ref(BattleText.reject_ref(reason), RED, FEEDBACK_SECONDS, 2, true)
	ui_sound.emit("card_reject")


func _on_recycled(ev: Dictionary) -> void:
	var cid: String = str(ev.get("card_id", ""))
	if str(_armed_card.get("card_id", "")) == cid:
		_armed_card = {}
	var cached: Dictionary = _slot_cache.get(cid, {})
	var def_id: String = str(ev.get("def_id", ""))
	var card: Dictionary = cached.get("card", {"card_id": cid, "def_id": def_id, "kind": def_id, "arg": "", "unit_id": "", "move_id": ""})
	if not cached.is_empty():
		_recycling[cid] = {"card": card, "rect": cached["rect"], "t0": _clock, "sig": bool(cached["sig"]), "mini": bool(cached["mini"])}
	_pending.erase(cid)
	_flyback.erase(cid)
	var pct: int = roundi(float(ev.get("refund", 0.0)) * 100.0)
	_feed("battle.feed.recycled", {"card": BattleText.card_ref(def_id if def_id != "" else str(card.get("def_id", "")), _cfg()), "percent": pct}, ORANGE, FEEDBACK_SECONDS, 1)


func _on_signature_resolved(ev: Dictionary, rel: String) -> void:
	if bool(ev.get("deferred_impact", false)):
		return
	var mref := _move_ref(str(ev.get("move_id", "")))
	var hits: Array = ev.get("hit_ids", [])
	var move := _move_def(str(ev.get("move_id", "")))
	if float(move.get("power", 1.0)) <= 0.0 or (str(move.get("ultimate_pattern", "")) == "rage" and hits.is_empty()):
		var friendly := rel in ["self", "mate"]
		_feed("battle.feed.support_sig" if friendly else "battle.feed.rival_support_sig", {"move": mref}, GREEN if friendly else RIVAL_ACCENT, FEEDBACK_SECONDS, 2, true)
		return
	if rel == "mate":
		_feed("battle.feed.mate_sig_miss" if hits.is_empty() else "battle.feed.mate_sig_hit", {"move": mref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
		return
	if rel == "self":
		if hits.is_empty():
			_feed("battle.feed.sig_miss", {"move": mref}, MUTED, FEEDBACK_SECONDS, 2, true)
		else:
			_feed("battle.feed.sig_hit", {"move": mref}, GREEN, FEEDBACK_SECONDS, 2, true)
	else:
		if hits.is_empty():
			_feed("battle.feed.dodged", {"move": mref}, GREEN, FEEDBACK_SECONDS, 2, true)
		else:
			_feed("battle.feed.rival_sig_hit", {"move": mref}, RED, FEEDBACK_SECONDS, 2, true)


func _on_unit_swapped(ev: Dictionary, rel: String) -> void:
	var in_ref := _unit_ref(str(ev.get("in_id", "")))
	var out_ref := _unit_ref(str(ev.get("out_id", "")))
	var forced: bool = bool(ev.get("forced", false))
	var mine := rel == "self"
	if rel == "mate":
		_feed("battle.feed.mate_swapped", {"name": in_ref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
		return
	if forced:
		if mine:
			_feed("battle.feed.forced_swap", {"out": out_ref, "in": in_ref}, WHITE, FEEDBACK_SECONDS, 2, true)
		else:
			_feed("battle.feed.rival_sent_out", {"name": in_ref}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
	elif mine:
		_feed("battle.feed.go", {"name": in_ref}, GREEN, FEEDBACK_SECONDS, 1)
	else:
		_feed("battle.feed.rival_swapped", {"name": in_ref}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)


func _on_evolved(ev: Dictionary, rel: String) -> void:
	var mine := rel == "self"
	var uid: String = str(ev.get("unit_id", ""))
	var u = _units().get(uid)
	var stage: int = int(ev.get("stage", 2))
	var name_ref := BattleText.creature_ref(str(u.creature_id) if u != null else "", stage, _cfg())
	if str(ev.get("name_key", "")) != "":
		name_ref = BattleText.content_ref(str(ev["name_key"]), str(name_ref.get("fb", "")))
	if mine:
		_feed("battle.feed.evolved", {"name": name_ref, "stage": stage}, GOLD, FEEDBACK_SECONDS, 2, true)
	elif rel == "mate":
		_feed("battle.feed.mate_evolved", {"name": name_ref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
	else:
		_feed("battle.feed.rival_evolved", {"name": name_ref, "stage": stage}, ALERT, FEEDBACK_SECONDS + 0.4, 3, false, true)
		_alert_until[str(ev.get("side", ""))] = _clock + 1.6


# 胜负：有 winner_team（v4 核心；2v2 的 winner 本身就是队伍）时与观察者所在队伍比较；否则按旧 1v1 规则比较席位。
func _show_result(winner: String, reason: String, time_sec: float, winner_team: String = "", intro: bool = true) -> void:
	_overlay_visible = true
	_cancel_drag(false)
	_tip = {}
	var wt := winner_team
	if wt == "" and _team_mode():
		wt = winner
	var outcome := "draw"
	if wt != "":
		if wt != "draw" and wt == TeamView.team_of(sim, viewer_side):
			outcome = "victory"
		elif wt == "A" or wt == "B":
			outcome = "defeat"
	elif winner == viewer_side:
		outcome = "victory"
	elif winner != "" and winner != "draw" and _all_sides().has(winner):
		outcome = "defeat"
	# 服务端中止（如进程关闭）：winner_team = "none" / reason = "aborted"，不判平局
	if wt == "none" or reason == "aborted":
		outcome = "aborted"
	_result_title = outcome
	_result_color = GREEN if outcome == "victory" else (RED if outcome == "defeat" else GOLD)
	_result_team = ""
	if _team_mode() and outcome != "aborted":
		_result_team = {"victory": "win", "defeat": "lose"}.get(outcome, "draw")
	_result_reason = reason
	_result_time = time_sec
	_skip_award_animation = not intro
	if not intro:
		_result_at = _clock - RESULT_INTRO
	else:
		_result_at = _clock + (float(RESULT_BEAT.get(outcome, 0.0)) if reason == "knockout" else 0.0)


# 结算面板入场进度：0 = 仍在战场收尾演出（不画覆盖层），1 = 面板完全就位（按钮可按）
func get_result_intro_progress() -> float:
	if not _overlay_visible:
		return 0.0
	return clampf((_clock - _result_at) / RESULT_INTRO, 0.0, 1.0)


# 跳过收尾演出与面板入场（点按覆盖层 / 测试）
func skip_result_intro() -> void:
	if _overlay_visible:
		_result_at = minf(_result_at, _clock - RESULT_INTRO)
		_skip_award_animation = true
		queue_redraw()


func _result_title_text() -> String:
	if _result_title == "":
		return ""
	return Loc.t("battle.result.%s" % _result_title)


func _result_reason_text() -> String:
	if _result_reason == "":
		return ""
	if RESULT_REASONS.has(_result_reason):
		return Loc.t("battle.result.reason.%s" % _result_reason)
	return ""   # 未知原因不显示原始码


func _feed(key: String, params: Dictionary, color: Color, seconds: float = FEEDBACK_SECONDS, priority: int = 1, force: bool = false, blink: bool = false) -> void:
	_set_feedback(BattleText.loc_ref(key, params), color, seconds, priority, force, blink)


func _feed_ref(ref: Dictionary, color: Color, seconds: float = FEEDBACK_SECONDS, priority: int = 1, force: bool = false, blink: bool = false) -> void:
	_set_feedback(ref, color, seconds, priority, force, blink)


# priority：0 信息（抽牌 / 得球 / 状态）< 1 普通 < 2 重要（被拒 / 结算 / 倒地 / 进化）< 3 警报（对手绝招预警、伙伴、进化、自动绝招）。
# 低优先级文案不覆盖仍在显示的高优先级文案；force 忽略优先级。ref 为空 = 默认提示。
func _set_feedback(ref: Dictionary, color: Color, seconds: float = FEEDBACK_SECONDS, priority: int = 1, force: bool = false, blink: bool = false) -> void:
	if not force and priority < 2:
		if _team_mode() and priority == 0:
			return
		if ref == _feedback_last_ref and _clock - _feedback_last_at < 1.25:
			return
	if not force and _feedback_until > _clock:
		if priority < _feedback_priority:
			return
		# Routine events must remain readable instead of replacing each other
		# several times in one frame. Urgent alerts still replace immediately.
		if priority == 0 and _feedback_priority == 0 and _clock - _feedback_last_at < 0.9:
			return
	_feedback_last_ref = ref.duplicate(true)
	_feedback_last_at = _clock
	_feedback = ref
	_feedback_color = color
	_feedback_priority = priority
	_feedback_blink = blink
	_feedback_until = _clock + seconds if seconds > 0.0 else -1.0


func _feedback_ref() -> Dictionary:
	if _feedback.is_empty():
		return BattleText.loc_ref("battle.feed.default")
	return _feedback


# ---------------------------------------------------------------- 每帧

func _process(delta: float) -> void:
	_begin_frame_cache()
	_process_frame(delta)
	_end_frame_cache()


# U-9：一次 _process / _draw 内多处要手牌与卡牌目标（目标探测会对每个队员调 can_play_card），每次都向核心取会在
# 低端机上制造大量临时数组。只在 _process / _draw 执行期间缓存（结束即清空），期间核心状态不变；
# 帧外调用（输入处理、测试直接查询）照旧每次实时读取。
func _begin_frame_cache() -> void:
	_frame_cache.clear()
	_frame_cache_on = true


func _end_frame_cache() -> void:
	_frame_cache_on = false
	_frame_cache.clear()


func _process_frame(delta: float) -> void:
	_clock += delta
	if _vs_left > 0.0:
		queue_redraw()
	if _clock >= _next_idle_hint_at and not _overlay_visible and _feedback_until < _clock:
		_idle_hint_key = ""
		var state := _side_state(viewer_side)
		if int(state.get("pokeballs", 0)) >= 4:
			_idle_hint_key = "battle.hint.balls_ready"
		else:
			var active = _display_unit(viewer_side)
			if active != null:
				var stage := _unit_stage(active)
				if stage.x == stage.y and _unit_charge(active) >= 0.8:
					_idle_hint_key = "battle.hint.ultimate_soon"
		_idle_hint_until = _clock + 2.8 if _idle_hint_key != "" else -1.0
		_next_idle_hint_at = _clock + 14.0
	if not _armed_card.is_empty() and get_card_rect(str(_armed_card.get("card_id", ""))).size == Vector2.ZERO:
		_armed_card = {}
	if _feedback_until > 0.0 and _clock >= _feedback_until:
		_feedback = {}
		_feedback_color = MUTED
		_feedback_until = -1.0
		_feedback_priority = 0
		_feedback_blink = false
	if not _tip.is_empty() and _clock >= float(_tip["until"]):
		_tip = {}
	if sim != null:
		var target: float = float(_side_state(viewer_side).get("pokeballs", 0))
		_shown_balls = move_toward(_shown_balls, target, (6.0 if target >= _shown_balls else 20.0) * delta)
		for side in _all_sides():
			_update_shown_hp(str(side), delta)
		_expire_card_anims()
		if _overlay_visible and not _press.is_empty():
			_cancel_drag(false)
		# 拖拽中施放者在动：持续刷新预览
		if is_dragging():
			_hover_target = _drop_target(_press["card"], _press["pos"])
			_update_preview()
	queue_redraw()


func _expire_card_anims() -> void:
	var in_hand: Dictionary = {}
	for e in _card_slots():
		var d: Dictionary = e
		var cid: String = str((d["card"] as Dictionary)["card_id"])
		in_hand[cid] = true
		_slot_cache[cid] = {"card": d["card"], "rect": d["rect"], "sig": bool(d["sig"]), "mini": bool(d["mini"])}
	for cid in _slot_cache.keys():
		if not in_hand.has(cid):
			_slot_cache.erase(cid)
	for cid in _pending.keys():
		var p: Dictionary = _pending[cid]
		if not in_hand.has(cid):
			_pending.erase(cid)
		elif _clock >= float(p["until"]):
			_pending.erase(cid)
			if not cid.begins_with("%s_" % viewer_side):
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
	for cid in _recycling.keys():
		if _clock - float((_recycling[cid] as Dictionary)["t0"]) > RECYCLE_SECONDS:
			_recycling.erase(cid)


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


# 1v1 的对手席位；2v2 为第一个敌方席位
func _rival_side() -> String:
	var e := _enemies()
	if not e.is_empty():
		return str(e[0])
	return "opponent" if viewer_side == "player" else "player"


func _all_sides() -> Array:
	return TeamView.sides(sim)


func _team_mode() -> bool:
	return sim != null and TeamView.is_team_mode(sim)


func _rel(side: String) -> String:
	return TeamView.relation(sim, viewer_side, side)


func _enemies() -> Array:
	return TeamView.enemy_sides(sim, viewer_side) if sim != null else []


func _mates() -> Array:
	return TeamView.teammates(sim, viewer_side) if sim != null else []


# (本队存活宝可梦数, 敌队存活宝可梦数)
func _alive_by_relation() -> Vector2i:
	var ours := 0
	var theirs := 0
	for side in _all_sides():
		var enemy := _rel(str(side)) == "enemy"
		for uid in _team_ids(str(side)):
			var u = _units().get(str(uid))
			if u != null and u.is_alive():
				if enemy:
					theirs += 1
				else:
					ours += 1
	return Vector2i(ours, theirs)


func _active_map() -> Dictionary:
	var a = _sim_get("active", {})
	return a if a is Dictionary else {}


func _active_id(side: String) -> String:
	return str(_active_map().get(side, ""))


func _partner_id(side: String) -> String:
	var p = _sim_get("partner", {})
	if p is Dictionary:
		return str((p as Dictionary).get(side, ""))
	return str(_side_state(side).get("partner_unit_id", ""))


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
	if _frame_cache_on and _frame_cache.has("hand"):
		return _frame_cache["hand"]
	var h = sim.get_hand(viewer_side)
	var out: Array = h if h is Array else []
	if _frame_cache_on:
		_frame_cache["hand"] = out
	return out


func _can_play(card: Dictionary, target: Dictionary) -> Dictionary:
	if sim == null or str(card.get("card_id", "")) == "":
		return {"ok": false, "reason": ""}
	var r = sim.can_play_card(viewer_side, str(card["card_id"]), target)
	return r if r is Dictionary else {"ok": false, "reason": ""}


func _cost_of(card: Dictionary) -> int:
	if sim != null and sim.has_method("get_card_cost") and str(card.get("card_id", "")) != "":
		return int(sim.get_card_cost(str(card["card_id"]), viewer_side))
	var def: Dictionary = _cfg_section("cards").get(str(card.get("def_id", "")), {})
	return int(def.get("cost", 0))


func _sim_elapsed() -> float:
	return float(_sim_get("elapsed", 0.0))


func _time_limit() -> float:
	return float(_cfg_section("sim").get("match_time_limit", 0.0))


func _terrain_color(id: String) -> Color:
	var c: Color = TERRAIN_COLORS.get(id, MUTED)
	return c


func _move_def(move_id: String) -> Dictionary:
	return BattleText.move_def(move_id, _cfg())


func _move_ref(move_id: String) -> Dictionary:
	return BattleText.move_ref(move_id, _cfg())


func _unit_ref(unit_id: String) -> Dictionary:
	if sim == null or unit_id == "":
		return BattleText.content_ref("", "---")
	var unit = _units().get(unit_id)
	if unit == null:
		return BattleText.content_ref("", unit_id)
	return BattleText.unit_ref(unit, _cfg())


func _ug(unit, key: String, fallback):
	if unit == null:
		return fallback
	var v = unit.get(key)
	return v if v != null else fallback


# (当前阶段, 最终阶段)
func _unit_stage(unit) -> Vector2i:
	if unit == null:
		return Vector2i(1, 1)
	var st: int = maxi(1, int(_ug(unit, "evolution_stage", 1)))
	return Vector2i(st, maxi(st, int(_ug(unit, "max_evolution_stage", 1))))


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


func _charging_signature_move(unit, stage: Vector2i) -> String:
	if stage.x < stage.y:
		var creature: Dictionary = _cfg_section("creatures").get(str(unit.creature_id), {})
		var evolution: Dictionary = creature.get("evolution", {})
		for form in evolution.get("stages", []):
			if int(form.get("stage", 0)) == stage.y and str(form.get("signature", "")) != "":
				return str(form["signature"])
	return _unit_signature_move(str(unit.id))


func _signature_cycle_seconds(unit) -> float:
	var sig: Dictionary = _cfg_section("cards").get("signature", {"charge_seconds": 30.0})
	var stage := int(_ug(unit, "evolution_stage", 1))
	var speed := float(_ug(unit, "speed", 0.0))
	var secs := BattleConfig.signature_charge_seconds(sig, _cfg_section("combat"), stage, speed)
	return maxf(0.1, secs)


func _side_of(unit_id: String) -> String:
	var unit = _units().get(unit_id)
	return str(unit.side) if unit != null else ""


func _auto_window() -> float:
	return float((_cfg_section("cards").get("signature", {}) as Dictionary).get("manual_priority_window", 4.0))


func _auto_unlocked(unit_id: String) -> bool:
	var st := _unit_stage(_units().get(unit_id))
	return st.y > 1 and st.x >= st.y


# 满级主战的自动绝招剩余秒（-1 不适用）：优先用画面层的本地连续计时
func _auto_left(unit_id: String) -> float:
	if not _auto_unlocked(unit_id) or _active_id(viewer_side) != unit_id:
		return -1.0
	if _arena_view != null and _arena_view.has_method("get_auto_countdown"):
		return float(_arena_view.get_auto_countdown(unit_id))
	var u = _units().get(unit_id)
	return maxf(0.0, _auto_window() - float(_ug(u, "signature_ready_time", 0.0)))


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


func _partner_default() -> String:
	if sim == null:
		return ""
	if sim.has_method("get_partner_targets"):
		var t = sim.get_partner_targets(viewer_side)
		if t is Array and not (t as Array).is_empty():
			return str((t as Array)[0])
	return ""


func _bench_units() -> Array:
	var out: Array = []
	if sim == null:
		return out
	for unit in sim.get_bench_units(viewer_side):
		if unit != null and unit.is_alive() and not bool(_ug(unit, "is_partner", false)):
			out.append(unit)
	return out


func _card_title_ref(card: Dictionary) -> Dictionary:
	if str(card.get("kind", "")) == "signature":
		return _move_ref(str(card.get("move_id", "")))
	return BattleText.card_ref(str(card.get("def_id", "")), _cfg())


# 卡面简写原因（battle.short.<reason>）；伙伴冷却带最短剩余秒数
func _short_ref(reason: String) -> Dictionary:
	if reason == "":
		return {}
	if reason == "partner_cooldown":
		return BattleText.loc_ref("battle.short.partner_cooldown", {"seconds": ceili(_min_partner_cooldown())})
	if reason == "swap_cooldown":
		return BattleText.loc_ref("battle.short.swap_cooldown", {"seconds": maxi(1, ceili(_swap_cooldown_left()))})
	if reason == "fainted":
		return BattleText.loc_ref("battle.chip.fainted")
	if REASONS.has(reason):
		return BattleText.loc_ref("battle.short.%s" % reason)
	return BattleText.loc_ref("battle.short.unavailable")


func _min_partner_cooldown() -> float:
	var best := 0.0
	for uid in _team_ids(viewer_side):
		var u = _units().get(uid)
		if u == null or not u.is_alive():
			continue
		var cd: float = float(_ug(u, "partner_cooldown", 0.0))
		if cd > 0.0 and (best <= 0.0 or cd < best):
			best = cd
	return best


func _team_ids(side: String) -> Array:
	var teams = _sim_get("teams", {})
	return (teams as Dictionary).get(side, []) if teams is Dictionary else []


# 卡面显示状态：可否打出用"探测目标"判定（绝招用对方在场单位位置作瞄准点，其余用缺省目标）
func _card_info(card: Dictionary) -> Dictionary:
	var probe: Dictionary = {}
	var kind: String = str(card["kind"])
	if kind == "signature":
		var foe = sim.get_active_unit(_rival_side()) if sim != null else null
		var me = _units().get(str(card.get("unit_id", "")))
		var pt: Vector2 = Vector2(240, 288)
		if foe != null:
			pt = _vec(foe.position)
		elif me != null:
			pt = _vec(me.position)
		probe = {"point": pt}
	var check := _can_play(card, probe)
	var reason: String = str(check.get("reason", ""))
	var ok: bool = bool(check.get("ok", false))
	var status_ref: Dictionary = {}
	if kind == "signature" and _auto_unlocked(str(card.get("unit_id", ""))):
		var left := _auto_left(str(card.get("unit_id", "")))
		if left > 0.0:
			status_ref = BattleText.loc_ref("battle.card.auto_in", {"seconds": "%.1f" % left})
		elif left == 0.0:
			status_ref = BattleText.loc_ref("battle.card.auto")
	var short_ref := _short_ref(reason)
	if reason == "insufficient_pokeballs":
		var missing := maxi(1, _cost_of(card) - int(_side_state(viewer_side).get("pokeballs", 0)))
		short_ref = BattleText.loc_ref("battle.short.need_balls", {"count": missing})
	return {"ok": ok, "reason": reason, "short_ref": short_ref, "cost": _cost_of(card), "status_ref": status_ref}


# 目标不可用时的显示文案
func _target_block_ref(card: Dictionary, unit_id: String, reason: String) -> Dictionary:
	var u = _units().get(unit_id)
	if u != null and not u.is_alive():
		return BattleText.loc_ref("battle.chip.fainted")
	if u != null and bool(_ug(u, "is_partner", false)):
		return BattleText.loc_ref("battle.chip.assisting")
	if str(card["kind"]) == "partner":
		var cd: float = float(_ug(u, "partner_cooldown", 0.0))
		if cd > 0.0:
			return BattleText.loc_ref("battle.chip.cooldown", {"seconds": ceili(cd)})
	if reason == "max_stage":
		return BattleText.loc_ref("battle.chip.max")
	return _short_ref(reason)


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
	return (m[2] as Vector2) - d if TeamView.viewer_flipped(sim, viewer_side) else d


func _world_to_screen(p: Vector2) -> Vector2:
	if _arena_view != null:
		return _arena_view.world_to_screen(p)
	var m := _fallback_mapping()
	var d: Vector2 = (m[2] as Vector2) - p if TeamView.viewer_flipped(sim, viewer_side) else p
	return (m[0] as Vector2) + d * float(m[1])


func _unit_screen_pos(unit_id: String) -> Vector2:
	if _arena_view != null:
		return _arena_view.get_unit_screen_position(unit_id)
	var u = _units().get(unit_id)
	return _world_to_screen(_vec(u.position)) if u != null else Vector2(-9999, -9999)


# YOU 卡上离落点最近的非主战队员圆点；bench_only 时只取存活 benched 非伙伴
func _nearest_team_dot(pos: Vector2, bench_only: bool) -> String:
	var best := ""
	var best_d := 30.0 * _scale
	for e in _team_dot_centers(viewer_side, get_status_card_rect("you")):
		var d: Dictionary = e
		var uid: String = str(d["unit_id"])
		var u = _units().get(uid)
		if u == null or uid == _active_id(viewer_side):
			continue
		if bench_only and (not u.is_alive() or str(u.state) != "benched" or bool(_ug(u, "is_partner", false))):
			continue
		var dist: float = pos.distance_to(d["center"])
		if dist <= best_d:
			best_d = dist
			best = uid
	return best


# ---------------------------------------------------------------- 卡槽

# 当前可交互的卡牌位置：[{card, rect, mini, sig}]（手牌槽、绝招槽、后备的绝招小卡）
# v5：常驻换人牌固定第 1 槽（index 0），随机牌从第 2 槽开始；手中没有常驻换人牌（旧核心）时按旧规则从第 1 槽排。
func _card_slots() -> Array:
	var out: Array = []
	var hand := _hand()
	var fixed := _has_fixed_swap(hand)
	var normal_i := 1 if fixed else 0
	var active_id := _active_id(viewer_side)
	var minis: Array = []
	var fixed_done := false
	for c in hand:
		var cd: Dictionary = c
		if str(cd["kind"]) == "signature":
			if str(cd.get("unit_id", "")) == active_id:
				out.append({"card": cd, "rect": get_signature_slot_rect(), "mini": false, "sig": true})
		elif fixed and not fixed_done and _is_fixed_swap(cd):
			fixed_done = true
			out.append({"card": cd, "rect": get_hand_slot_rect(0), "mini": false, "sig": false, "fixed": true})
		elif normal_i < 4:
			out.append({"card": cd, "rect": get_hand_slot_rect(normal_i), "mini": false, "sig": false})
			normal_i += 1
	for i in minis.size():
		out.append({"card": minis[i], "rect": _mini_rect(i), "mini": true, "sig": true})
	return out


# 常驻换人牌（契约 v5：card_id = "<side>_swap"）
func _is_fixed_swap_id(card_id: String) -> bool:
	return card_id == "%s_swap" % viewer_side


func _is_fixed_swap(card: Dictionary) -> bool:
	return str(card.get("kind", "")) == "swap" and str(card.get("card_id", "")) == "%s_swap" % viewer_side


func _has_fixed_swap(hand: Array) -> bool:
	for c in hand:
		if _is_fixed_swap(c as Dictionary):
			return true
	return false


# 随机手牌数（不含常驻换人与绝招）：优先 side_state.random_hand_count
func _random_hand_count() -> int:
	var st := _side_state(viewer_side)
	if st.has("random_hand_count"):
		return int(st["random_hand_count"])
	var n := 0
	for c in _hand():
		var cd: Dictionary = c
		if str(cd.get("kind", "")) != "signature" and not _is_fixed_swap(cd):
			n += 1
	return n


func _swap_cooldown_left() -> float:
	var st := _side_state(viewer_side)
	return float(st.get("swap_cooldown", st.get("swap_cooldown_left", 0.0)))


func _mini_rect(i: int) -> Rect2:
	var s: float = _scale
	var sig := get_signature_slot_rect()
	return Rect2(sig.end.x - MINI_W * s * float(i + 1) - 8.0 * s * float(i), sig.position.y - MINI_H * s - 8.0 * s, MINI_W * s, MINI_H * s)


# 卡牌目标（契约 v4 sim.card_targets(side, card_id)）：[{unit_id, creature_id, stage, ok, reason, next_stage?, move_id?}]。
# sim 没有该方法（旧核心 / 无 card_id 的探测卡）时按 v3 规则自行列出：swap = 存活后备，partner = 全部非主战队员，
# shield / evolve = 主战，signature = 所属单位。
func _card_targets(card: Dictionary) -> Array:
	var cid: String = str(card.get("card_id", ""))
	var kind: String = str(card.get("kind", ""))
	var cache_key := "targets:" + cid
	if _frame_cache_on and cid != "" and _frame_cache.has(cache_key):
		return _frame_cache[cache_key]
	var out := _card_targets_uncached(card, cid, kind)
	if _frame_cache_on and cid != "":
		_frame_cache[cache_key] = out
	return out


func _card_targets_uncached(card: Dictionary, cid: String, kind: String) -> Array:
	if sim != null and cid != "" and sim.has_method("card_targets"):
		var t = sim.card_targets(viewer_side, cid)
		if t is Array:
			return t
	var units_list: Array = []
	match kind:
		"swap":
			units_list = _bench_units()
		"partner":
			for uid in _team_ids(viewer_side):
				if str(uid) == _active_id(viewer_side):
					continue
				var u = _units().get(str(uid))
				if u != null:
					units_list.append(u)
		"shield", "evolve":
			var a = sim.get_active_unit(viewer_side) if sim != null else null
			if a != null:
				units_list = [a]
		"signature":
			var o = _units().get(str(card.get("unit_id", "")))
			if o != null:
				units_list = [o]
	var out: Array = []
	for u in units_list:
		var uid: String = str(u.id)
		var check := {"ok": true, "reason": ""}
		if cid != "":
			check = _can_play(card, {"point": _vec(u.position)} if kind == "signature" else {"unit_id": uid})
		var st := _unit_stage(u)
		var e := {"unit_id": uid, "creature_id": str(u.creature_id), "stage": st.x, "ok": bool(check.get("ok", false)), "reason": str(check.get("reason", ""))}
		if kind == "evolve":
			e["next_stage"] = mini(st.x + 1, st.y)
		if kind == "signature":
			e["move_id"] = str(card.get("move_id", ""))
		out.append(e)
	return out


# 卡面目标行要显示的目标（换人 / 伙伴：可选的后备；护盾 / 进化：主战）
func _face_targets(card: Dictionary) -> Array:
	var kind: String = str(card.get("kind", ""))
	var out: Array = []
	for t in _card_targets(card):
		var e: Dictionary = t
		match kind:
			"swap", "partner":
				var u = _units().get(str(e["unit_id"]))
				if u != null and u.is_alive() and not BLOCKING_REASONS.has(str(e.get("reason", ""))):
					out.append(e)
			"shield", "evolve":
				out.append(e)
	return out


# 详情气泡里的名字列表（"皮卡丘、杰尼龟"）；没有时为"暂无"
func _target_names_ref(card: Dictionary) -> Dictionary:
	var parts: Array = []
	for t in _face_targets(card):
		var uid := str((t as Dictionary)["unit_id"])
		var name := BattleText.resolve(_unit_ref(uid))
		if str(card.get("kind", "")) == "partner":
			var effect := _partner_profile_ref(uid)
			if not effect.is_empty():
				name += " · " + BattleText.resolve(effect)
		parts.append(name)
	if parts.is_empty():
		return BattleText.loc_ref("battle.tip.no_names")
	return {"content": "", "fb": Loc.t("battle.tip.list_sep").join(PackedStringArray(parts))}


# 选中目标后写出的文字："换上：X"、"召唤：X"、"X → Y"、"护盾：X"
func _target_text_ref(card: Dictionary, uid: String) -> Dictionary:
	match str(card.get("kind", "")):
		"swap":
			return BattleText.loc_ref("battle.hint.swap_to", {"name": _unit_ref(uid)})
		"partner":
			var effect := _partner_profile_desc_ref(uid)
			if not effect.is_empty():
				return BattleText.loc_ref("battle.hint.partner_profile_to", {"name": _unit_ref(uid), "effect": effect})
			return BattleText.loc_ref("battle.hint.partner_to", {"name": _unit_ref(uid)})
		"evolve":
			return BattleText.loc_ref("battle.hint.evolve_to", {"from": _unit_ref(uid), "to": BattleText.next_form_ref(_units().get(uid), _cfg())})
		"shield":
			return BattleText.loc_ref("battle.hint.shield_to", {"card": BattleText.card_ref("shield", _cfg()), "name": _unit_ref(uid)})
	return {}


func _partner_profile_ref(uid: String) -> Dictionary:
	var unit = _units().get(uid)
	if unit == null:
		return {}
	var support := _cfg_section("partner_support")
	var forms: Dictionary = support.get("forms", {})
	var profile_id := str(forms.get(str(_ug(unit, "form_id", "")), ""))
	return BattleText.loc_ref("partner.%s" % profile_id) if profile_id != "" else {}


func _partner_profile_desc_ref(uid: String) -> Dictionary:
	var profile := _partner_profile_ref(uid)
	if profile.is_empty():
		return {}
	return BattleText.loc_ref(str(profile["loc"]) + ".desc")


func _card_face_name_ref(card: Dictionary) -> Dictionary:
	if str(card.get("kind", "")) == "signature":
		return _move_ref(str(card.get("move_id", "")))
	return BattleText.card_short_ref(str(card.get("def_id", card.get("kind", ""))), _cfg())


# 卡面一句效果
func _card_effect_ref(card: Dictionary) -> Dictionary:
	var cards := _cfg_section("cards")
	match str(card.get("kind", "")):
		"swap":
			if _is_fixed_swap(card):
				return BattleText.loc_ref("battle.card.effect.swap_fixed", {"cost": _cost_of(card)})
			return BattleText.loc_ref("battle.card.effect.swap")
		"shield":
			var def: Dictionary = cards.get("shield", {})
			return BattleText.loc_ref("battle.card.effect.shield", {"pct": roundi(float(def.get("damage_reduction", 0.4)) * 100.0), "seconds": roundi(float(def.get("duration", 2.0)))})
		"partner":
			var pdef: Dictionary = cards.get("partner", {})
			return BattleText.loc_ref("battle.card.effect.partner", {"seconds": roundi(float(pdef.get("duration", 5.0)))})
		"evolve":
			return BattleText.loc_ref("battle.card.effect.evolve")
		"signature":
			var m := _move_def(str(card.get("move_id", "")))
			if str(m.get("ultimate_pattern", "")) == "healing":
				return BattleText.loc_ref("battle.card.effect.signature_healing")
			if str(m.get("ultimate_pattern", "")) == "rage":
				return BattleText.loc_ref("battle.card.effect.signature_rage")
			return BattleText.loc_ref("battle.card.effect.signature_line" if str(m.get("shape", "")) == "line" else "battle.card.effect.signature_circle")
	return {}


# 目标条：[{unit_id, rect, legal, reason, label_ref, next_stage?}]（目标来自 _card_targets）
func _strip_chips(card: Dictionary) -> Array:
	var kind: String = str(card.get("kind", ""))
	var entries: Array = []
	for t in _card_targets(card):
		var e: Dictionary = t
		var u = _units().get(str(e["unit_id"]))
		if u == null:
			continue
		if kind == "swap" and not u.is_alive():
			continue
		entries.append(e)
	var out: Array = []
	var s: float = _scale
	var n := entries.size()
	if n == 0 or kind == "signature":
		return out
	var gap: float = 16.0 * s
	var cw: float = minf((CHIP_W_SINGLE if n == 1 else CHIP_W) * s, (size.x - PAD * s * 2.0 - gap * float(n - 1)) / float(n))
	var total: float = cw * float(n) + gap * float(n - 1)
	var x0: float = (size.x - total) * 0.5
	var y: float = _strip_top()
	for i in n:
		var e: Dictionary = entries[i]
		var uid: String = str(e["unit_id"])
		var u = _units().get(uid)
		var reason: String = str(e.get("reason", ""))
		var legal := not BLOCKING_REASONS.has(reason)
		var label: Dictionary
		if not legal:
			label = _target_block_ref(card, uid, reason)
		else:
			match kind:
				"swap":
					label = BattleText.loc_ref("battle.chip.swap")
				"shield":
					label = BattleText.card_ref("shield", _cfg())
				"partner":
					label = _partner_profile_ref(uid)
					if label.is_empty():
						label = BattleText.loc_ref("battle.chip.partner")
				"evolve":
					label = BattleText.loc_ref("battle.chip.evolve", {"from": _unit_ref(uid), "to": BattleText.next_form_ref(u, _cfg(), int(e.get("next_stage", 0)))})
				_:
					label = {}
		var chip := {"unit_id": uid, "rect": Rect2(x0 + (cw + gap) * float(i), y, cw, CHIP_H * s), "legal": legal, "reason": reason, "label_ref": label}
		if e.has("next_stage"):
			chip["next_stage"] = int(e["next_stage"])
		out.append(chip)
	return out


func _strip_top() -> float:
	return _field_rect.end.y - (CHIP_H + 16.0) * _scale


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	_begin_frame_cache()
	_draw_frame()
	_end_frame_cache()


func _draw_frame() -> void:
	if _font == null:
		_font = Loc.font()
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	_update_phys()
	_role_badges = []
	_draw_top(w)
	if _team_mode():
		_draw_info_drawer()
	if _banner != "":
		_draw_banner(w)
	_draw_bottom(w, h)
	if not _armed_card.is_empty() and not is_dragging():
		var armed_rect := get_card_rect(str(_armed_card.get("card_id", "")))
		if armed_rect.size != Vector2.ZERO:
			draw_rect(armed_rect.grow(3.0 * _scale), KIND_COLORS.get(str(_armed_card.get("kind", "")), GOLD), false, 4.0 * _scale)
		for chip in _strip_chips(_armed_card):
			_draw_chip(chip, str(_armed_card.get("kind", "")), false)
	if is_dragging():
		_draw_drag_layer()
	if not _tip.is_empty():
		_draw_tip(w)
	if _overlay_visible:
		_draw_overlay(w, h)
	if _vs_left > 0.0:
		_draw_vs_intro(w, h)
		return
	if not (_overlay_visible and (_report_open or not get_result_awards().is_empty())):
		_draw_gear()


func _draw_top(w: float) -> void:
	var k: float = _scale
	var band := Rect2(0.0, 0.0, w, _field_rect.position.y)
	draw_rect(band, BAND)
	draw_line(Vector2(0.0, band.end.y), Vector2(w, band.end.y), PANEL_EDGE, 2.0 * k)
	if _team_mode():
		var alive := _alive_by_relation()
		for group in 2:
			var count: int = alive.x if group == 0 else alive.y
			var x: float = 32.0 * k if group == 0 else w - 130.0 * k
			for i in mini(count, 6):
				_draw_ball(Vector2(x + float(i) * 19.0 * k, 27.0 * k), 7.0 * k, 1.0, false)
			if count > 6:
				_text(str(count), Vector2(x + 113.0 * k, 34.0 * k), 18.0 * k, WHITE, 0, 24.0 * k)
	else:
		var cards := _player_cards()
		for side in cards:
			var r: Rect2 = cards[side]
			var rel := _rel(str(side))
			var accent: Color = TeamView.relation_color(rel)
			var tag := BattleText.resolve(TeamView.tag_ref(sim, viewer_side, str(side)))
			_text(tag, Vector2(r.position.x + 6.0 * k, r.position.y + 25.0 * k), 20.0 * k, accent, 0, r.size.x * 0.45)
			for e in _team_dot_centers(str(side), r):
				if rel == "enemy":
					var unit = _units().get(str(e["unit_id"]))
					_draw_ball(e["center"], 8.5 * k, 1.0 if unit != null and unit.is_alive() else 0.0, false)
				else:
					_draw_team_dot(e, str(side), accent)
	var limit: float = _time_limit()
	var elapsed: float = _sim_elapsed()
	var remaining: float = maxf(0.0, limit - elapsed) if limit > 0.0 else elapsed
	var shown_sec: int = ceili(remaining) if limit > 0.0 else int(elapsed)
	var timer_rect := _top_timer_rect()
	draw_rect(timer_rect, BASE)
	draw_rect(timer_rect, PANEL_EDGE, false, 2.0 * k)
	_text("%02d:%02d" % [int(shown_sec / 60.0), shown_sec % 60], Vector2(timer_rect.get_center().x, timer_rect.end.y - 8.0 * k), 22.0 * k, GOLD if limit > 0.0 and remaining <= 30.0 else WHITE, 1, timer_rect.size.x - 6.0 * k)


func _info_toggle_rect() -> Rect2:
	var x: float = _info_panel_rect().end.x - 52.0 * _scale if _info_open else 0.0
	return Rect2(x, _field_rect.position.y + 10.0 * _scale, 52.0 * _scale, 56.0 * _scale)


func _info_panel_rect() -> Rect2:
	var height: float = (140.0 + float(_all_sides().size()) * MINI_CARD_STEP) * _scale
	return Rect2(0.0, _field_rect.position.y + 4.0 * _scale, minf(374.0 * _scale, size.x * 0.78), minf(height, _field_rect.size.y - 8.0 * _scale))


func _team_ping_rects() -> Dictionary:
	var panel := _info_panel_rect()
	var s := _scale
	var y := _field_rect.position.y + (72.0 + float(_all_sides().size()) * MINI_CARD_STEP) * s
	var width := (panel.size.x - 30.0 * s) * 0.5
	return {"focus": Rect2(10.0 * s, y, width, 52.0 * s),
		"shield": Rect2(20.0 * s + width, y, width, 52.0 * s)}


func _draw_info_drawer() -> void:
	var s: float = _scale
	if _info_open:
		var panel := _info_panel_rect()
		draw_rect(panel, Color(0.04, 0.09, 0.11, 0.94))
		draw_rect(panel, PANEL_EDGE, false, 2.0 * s)
		var cards := _player_cards()
		for side in cards:
			_draw_compact_card(cards[side], str(side))
		for ping_kind in _team_ping_rects():
			var ping_rect: Rect2 = _team_ping_rects()[ping_kind]
			draw_rect(ping_rect, BUTTON_BG)
			draw_rect(ping_rect, TeamView.MATE, false, 2.0 * s)
			_text(Loc.t("battle.ping." + str(ping_kind)), Vector2(ping_rect.get_center().x, ping_rect.end.y - 14.0 * s), 22.0 * s, WHITE, 1, ping_rect.size.x - 8.0 * s)
	var button := _info_toggle_rect()
	if not _info_open:
		draw_rect(button, Color(0.04, 0.09, 0.11, 0.88))
		draw_rect(button, PANEL_EDGE, false, 2.0 * s)
	var cy := button.get_center()
	var dir := -1.0 if _info_open else 1.0
	var arrow := PackedVector2Array([cy + Vector2(-5.0 * dir, -10.0) * s, cy + Vector2(6.0 * dir, 0.0), cy + Vector2(-5.0 * dir, 10.0) * s])
	for i in 2:
		draw_line(arrow[i], arrow[i + 1], GOLD, 3.0 * s, true)


func _draw_status_card(rect: Rect2, side: String, label: String, accent: Color) -> void:
	var s: float = _scale
	draw_rect(rect, CARD)
	var hit: bool = _clock < float(_hit_flash_until.get(side, -1.0))
	var edge := RED if hit else PANEL_EDGE
	var alert: bool = _clock < float(_alert_until.get(side, -1.0))
	if alert and int(_clock * 8.0) % 2 == 0:
		edge = ALERT
	# 拖拽换人 / 护盾 / 伙伴 / 进化时，YOU 卡也是落点：高亮
	if side == viewer_side and is_dragging():
		var kind: String = str((_press["card"] as Dictionary)["kind"])
		if kind != "signature":
			var over := str(_hover_target.get("where", "")) == "status"
			edge = KIND_COLORS.get(kind, WHITE) if not over else WHITE
	draw_rect(rect, edge, false, 2.0 * s if edge == PANEL_EDGE else 4.0 * s)
	draw_rect(Rect2(rect.position, Vector2(8.0 * s, rect.size.y)), accent)
	var x: float = rect.position.x + 20.0 * s
	var y: float = rect.position.y
	var inner_w: float = rect.size.x - 36.0 * s
	var dots := _team_dot_centers(side, rect)
	var dots_left: float = rect.end.x - 20.0 * s
	if not dots.is_empty():
		dots_left = ((dots[0] as Dictionary)["center"] as Vector2).x - 14.0 * s
	var label_w := _text(label, Vector2(x, y + 24.0 * s), 21.0 * s, accent, 0, maxf(10.0, dots_left - x - 4.0 * s))
	for e in dots:
		_draw_team_dot(e, side, accent)

	var unit = _display_unit(side)
	var name_text := "---"
	var hp := 0
	var max_hp := 1
	var st := Vector2i(1, 1)
	if unit != null:
		name_text = BattleText.resolve(_unit_ref(str(unit.id)))
		hp = maxi(0, int(unit.hp))
		max_hp = maxi(1, int(unit.max_hp))
		st = _unit_stage(unit)
	# 名字 + 阶段星标（星标宽度先预留）；名字行右侧为主战的状态图标条
	var star_r: float = 7.0 * s
	var stars_w: float = (star_r * 2.4) * float(st.y) if st.y > 1 else 0.0
	var strips: Dictionary = {"active": [], "partner": []}
	var strip_w: float = 0.0
	if unit != null:
		strip_w = _draw_status_strip(rect.end.x - 12.0 * s, y + 47.0 * s, unit, inner_w * 0.5, Color(0, 0, 0, 0), strips["active"])
	var drawn_w := _text(name_text, Vector2(x, y + 56.0 * s), 27.0 * s, WHITE, 0, inner_w - stars_w - strip_w - 6.0 * s)
	if st.y > 1:
		_draw_stars(Vector2(x + drawn_w + 6.0 * s + star_r, y + 47.0 * s), st.x, st.y, star_r)
	# 定位徽章：标签行（"你" / "对手"）文字之后，不占名字行宽度
	var badge_r: float = 9.0 * s
	var badge_x: float = x + label_w + 8.0 * s + badge_r
	if badge_x + badge_r < dots_left - 4.0 * s:
		_draw_unit_badge("status_" + side, unit, Vector2(badge_x, y + 17.0 * s), badge_r)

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
	if unit != null and float(_ug(unit, "shield_time_left", 0.0)) > 0.0:
		draw_rect(bar.grow(2.0 * s), KIND_COLORS["shield"], false, 2.0 * s)
	# 底行：HP 数字（左）+ 伙伴剩余时间（右，伙伴色）
	var pid := _partner_id(side)
	var pu = _units().get(pid) if pid != "" else null
	var right_w := 0.0
	if pu != null:
		var ptxt := Loc.t("battle.hud.partner_time", {"seconds": ceili(float(_ug(pu, "partner_time_left", 0.0)))})
		right_w = _text(ptxt, Vector2(rect.end.x - 12.0 * s, y + 106.0 * s), 20.0 * s, PARTNER_COLOR, 2, inner_w * 0.55)
		# 伙伴自己的状态条（伙伴色描边，与主战分开）
		right_w += _draw_status_strip(rect.end.x - 12.0 * s - right_w - 6.0 * s, y + 99.0 * s, pu, inner_w * 0.22, PARTNER_COLOR, strips["partner"]) + 6.0 * s
	_status_strips[side] = strips
	_text(Loc.t("battle.hud.hp", {"hp": hp, "max": max_hp}), Vector2(x, y + 106.0 * s), 21.0 * s, WHITE, 0, inner_w - right_w - 8.0 * s)


# 2v2 紧凑状态卡（基准 333×68）：左侧关系色竖条；头像（当前主战，关系色描边）+ 头像下的玩家标签（我方 / 队友 / 对手 n）；
# 第一行主战名 + 阶段星、右上 3 枚队员圆点；第二行 HP 条（条内 HP 数值），他人卡右侧显示精灵球数。
func _draw_compact_card(rect: Rect2, side: String) -> void:
	var s: float = _scale
	var rel := _rel(side)
	var accent := TeamView.relation_color(rel)
	draw_rect(rect, CARD)
	var edge := PANEL_EDGE
	if _clock < float(_hit_flash_until.get(side, -1.0)):
		edge = RED
	if _clock < float(_alert_until.get(side, -1.0)) and int(_clock * 8.0) % 2 == 0:
		edge = ALERT
	if is_dragging() and str((_press["card"] as Dictionary)["kind"]) != "signature":
		if rel == "self":
			edge = KIND_COLORS.get(str((_press["card"] as Dictionary)["kind"]), WHITE) if str(_hover_target.get("where", "")) != "status" else WHITE
		elif rel == "mate" and str(_hover_target.get("where", "")) == "mate" and rect.has_point(_press["pos"]):
			edge = RED
	draw_rect(rect, edge, false, 2.0 * s if edge == PANEL_EDGE else 4.0 * s)
	draw_rect(Rect2(rect.position, Vector2(6.0 * s, rect.size.y)), accent)
	var unit = _display_unit(side)
	var alive: bool = unit != null and unit.is_alive()
	var st := _unit_stage(unit)
	var av_r: float = 20.0 * s
	var av_c := Vector2(rect.position.x + 34.0 * s, rect.position.y + 25.0 * s)
	if unit != null:
		_draw_avatar(av_c, av_r, str(unit.creature_id), st.x, accent, not alive)
		_draw_unit_badge("compact_" + side, unit, av_c + Vector2(av_r * 0.78, -av_r * 0.62), 6.5 * s, 1.0 if alive else 0.55)
	else:
		draw_circle(av_c, av_r, BAR_BG)
	# 玩家标签：压在头像下沿
	var tag := BattleText.resolve(TeamView.tag_ref(sim, viewer_side, side))
	var tag_h: float = 22.0 * s
	var tag_w: float = 58.0 * s
	var tag_r := Rect2(av_c.x - tag_w * 0.5, rect.end.y - tag_h - 2.0 * s, tag_w, tag_h)
	draw_rect(tag_r, Color(accent.darkened(0.55), 0.95))
	draw_rect(tag_r, accent, false, 1.5 * s)
	_text(tag, Vector2(tag_r.get_center().x, tag_r.end.y - 5.0 * s), 20.0 * s, accent.lightened(0.4), 1, tag_w - 4.0 * s)
	# 队员圆点
	var dots := _team_dot_centers(side, rect)
	var dots_left: float = rect.end.x - 12.0 * s
	if not dots.is_empty():
		dots_left = ((dots[0] as Dictionary)["center"] as Vector2).x - 12.0 * s
	for e in dots:
		_draw_team_dot(e, side, accent)
	# 主战名 + 阶段星
	var x: float = rect.position.x + 62.0 * s
	var star_r: float = 5.5 * s
	var stars_w: float = (star_r * 2.4) * float(st.y) if st.y > 1 else 0.0
	var name_text := BattleText.resolve(_unit_ref(str(unit.id))) if unit != null else "---"
	var nw := _text(name_text, Vector2(x, rect.position.y + 24.0 * s), 22.0 * s, WHITE if alive else MUTED, 0, maxf(10.0, dots_left - x - stars_w - 6.0 * s))
	if st.y > 1:
		_draw_stars(Vector2(x + nw + 5.0 * s + star_r, rect.position.y + 17.0 * s), st.x, st.y, star_r)
	# 他人：精灵球数（公开信息）
	var res_w: float = 0.0
	if rel != "self":
		var balls: int = int(_side_state(side).get("pokeballs", 0))
		res_w = 50.0 * s
		var bc := Vector2(rect.end.x - res_w + 10.0 * s, rect.position.y + 48.0 * s)
		_draw_ball(bc, 8.0 * s, 1.0, false)
		_text(str(balls), Vector2(bc.x + 13.0 * s, bc.y + 7.0 * s), 20.0 * s, GOLD, 0, res_w - 26.0 * s)
	# HP 条（条内数值）
	var hp := 0
	var max_hp := 1
	if unit != null:
		hp = maxi(0, int(unit.hp))
		max_hp = maxi(1, int(unit.max_hp))
	var bar := Rect2(x, rect.position.y + 36.0 * s, rect.end.x - x - res_w - 10.0 * s, 24.0 * s)
	draw_rect(bar, BAR_BG)
	var actual: float = float(hp) / float(max_hp)
	var shown: float = clampf(float(_shown_hp.get(side, actual)), 0.0, 1.0)
	var inner := Rect2(bar.position + Vector2(2.0, 2.0) * s, bar.size - Vector2(4.0, 4.0) * s)
	if shown > actual:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * shown, inner.size.y)), Color(WHITE, 0.45))
	# 条内要写白色数值：填充色压暗，保证对比度
	var hp_color := GREEN if actual > 0.5 else (GOLD if actual > 0.2 else RED)
	var shielded := unit != null and float(_ug(unit, "shield_time_left", 0.0)) > 0.0
	if shielded:
		hp_color = KIND_COLORS["shield"]
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), inner.size.y)), hp_color.darkened(0.45))
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), 3.0 * s)), hp_color)
	if shielded:
		draw_rect(bar.grow(2.0 * s), KIND_COLORS["shield"], false, 2.0 * s)
	_text_outlined(Loc.t("battle.hud.hp", {"hp": hp, "max": max_hp}), Vector2(bar.get_center().x, bar.end.y - 5.0 * s), 20.0 * s, WHITE, bar.size.x - 8.0 * s)


# 状态图标条（右对齐，从右往左排）：类别图标 + "×层 秒"。ring 透明 = 主战；伙伴传伙伴色描边。
# 放不下的状态省略（画面上的头顶状态行完整显示）。out 收集绘制的条目（测试用）。返回占用宽度。
func _draw_status_strip(right_x: float, cy: float, unit, max_w: float, ring: Color, out: Array) -> float:
	var raw = _ug(unit, "statuses", {})
	var sts := VfxLibrary.normalize_statuses(raw, _ug(unit, "status_stacks", null))
	if sts.is_empty():
		return 0.0
	var entries: Array = VfxLibrary.status_entries(sts, _cfg_section("statuses"))
	var s: float = _scale
	var r: float = 9.0 * s
	var px: int = maxi(_min_local_px(), roundi(18.0 * s))
	var gap: float = 5.0 * s
	var x: float = right_x
	var used := 0.0
	for e in entries:
		var ed: Dictionary = e
		var secs: int = ceili(maxf(0.0, float(ed["time_left"])))
		var st: int = int(ed["stacks"])
		var txt := ("×%d " % st if st > 1 else "") + str(secs)
		var tw: float = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var w: float = r * 2.0 + 2.0 * s + tw
		if used + w > max_w:
			break
		var left: float = x - w
		var ic := Vector2(left + r, cy)
		if ring.a > 0.0:
			draw_arc(ic, r + 2.5 * s, 0.0, TAU, 20, ring, 2.0 * s, true)
		UnitView.draw_status_icon(self, ic, str(ed["category"]), r, 1.0, float(ed["time_left"]))
		_note_px(px)
		var col: Color = UnitView.CATEGORY_COLORS.get(str(ed["category"]), WHITE)
		BattleText.draw_text(self, _font, Vector2(left + r * 2.0 + 2.0 * s, cy + float(px) * 0.36), txt, px, col.lightened(0.3))
		out.append({"id": str(ed["id"]), "category": str(ed["category"]), "stacks": st, "seconds": secs, "text": txt, "rect": Rect2(left, cy - r, w, r * 2.0)})
		used += w + gap
		x = left - gap
	return maxf(0.0, used - gap)


# 1v1 状态卡上的状态条（最近一帧）：{active: [{id, category, stacks, seconds, text, rect}], partner: [...]}
func get_status_strip(side: String) -> Dictionary:
	return _status_strips.get(side, {"active": [], "partner": []})


# 最近一帧画出的定位徽章（状态卡 / 换人与伙伴牌的目标头像 / 拖拽目标条）：[{where, unit_id, role, center, r}]
func get_role_badges() -> Array:
	return _role_badges


# 单位的定位徽章（v7 五定位；旧快照的 ranged / melee / tank / support 按旧样式）：压在头像右下角。没有定位时不画。
func _draw_unit_badge(where: String, unit, c: Vector2, r: float, alpha: float = 1.0) -> void:
	if unit == null:
		return
	var role: String = str(_ug(unit, "role", ""))
	if role == "":
		return
	RoleBadge.draw(self, c, role, r, alpha)
	_role_badges.append({"where": where, "unit_id": str(unit.id), "role": role, "center": c, "r": r})


func _draw_stars(center_first: Vector2, stage: int, p_max: int, r: float) -> void:
	for i in p_max:
		var c := center_first + Vector2(float(i) * r * 2.4, 0.0)
		var pts := PackedVector2Array()
		for k in 10:
			var ang := -PI * 0.5 + PI * float(k) / 5.0
			var rad := r if k % 2 == 0 else r * 0.45
			pts.append(c + Vector2(cos(ang), sin(ang)) * rad)
		if i < stage:
			draw_colored_polygon(pts, GOLD)
		else:
			pts.append(pts[0])
			draw_polyline(pts, Color(DIM, 0.9), maxf(1.0, r * 0.18), true)


# 队伍圆点（从右往左）：[{unit_id, center}]
func _team_dot_centers(side: String, rect: Rect2) -> Array:
	var out: Array = []
	if sim == null:
		return out
	var s: float = _scale
	var ids: Array = _team_ids(side)
	var n: int = ids.size()
	var compact := _team_mode()
	var right_center := Vector2(rect.end.x - (13.0 if compact else 18.0) * s, rect.position.y + (15.0 if compact else 18.0) * s)
	var step: float = (21.0 if compact else 28.0) * s
	for i in n:
		out.append({"unit_id": str(ids[i]), "center": right_center - Vector2(float(n - 1 - i) * step, 0.0)})
	return out


# 在场 = 实心强调色带白圈；助战中 = 伙伴色 + 剩余时间环；存活后备 = 实心灰（召回冷却中加暗色扇形）；倒地 = 空心暗色 + 斜线
func _draw_team_dot(e: Dictionary, side: String, accent: Color) -> void:
	var s: float = _scale
	var uid: String = str(e["unit_id"])
	var center: Vector2 = e["center"]
	var unit = _units().get(uid)
	var alive: bool = unit != null and unit.is_alive()
	var r: float = (6.5 if _team_mode() else 8.5) * s
	if not alive:
		draw_arc(center, r, 0.0, TAU, 20, DIM, 2.0 * s, true)
		draw_line(center - Vector2(5.0, 5.0) * s, center + Vector2(5.0, 5.0) * s, DIM, 2.0 * s)
	elif uid == _active_id(side):
		draw_circle(center, r, accent)
		draw_arc(center, r + 2.5 * s, 0.0, TAU, 24, WHITE, 1.5 * s, true)
	elif bool(_ug(unit, "is_partner", false)) or uid == _partner_id(side):
		var total: float = float((_cfg_section("cards").get("partner", {}) as Dictionary).get("duration", 5.0))
		var frac: float = clampf(float(_ug(unit, "partner_time_left", 0.0)) / maxf(0.1, total), 0.0, 1.0)
		draw_circle(center, r + 4.0 * s, Color(PARTNER_COLOR, 0.2 + 0.1 * sin(_clock * 6.0)))
		draw_circle(center, r, PARTNER_COLOR)
		draw_arc(center, r + 3.0 * s, -PI * 0.5, -PI * 0.5 + TAU * frac, 24, WHITE, 2.0 * s, false)
	else:
		draw_circle(center, r, MUTED)
		var cd: float = float(_ug(unit, "partner_cooldown", 0.0))
		if cd > 0.0:
			var total_cd: float = maxf(0.1, float((_cfg_section("cards").get("partner", {}) as Dictionary).get("recall_cooldown", 18.0)))
			var frac2: float = clampf(cd / total_cd, 0.0, 1.0)
			var pts := PackedVector2Array([center])
			for k in 17:
				var ang := -PI * 0.5 + TAU * frac2 * float(k) / 16.0
				pts.append(center + Vector2(cos(ang), sin(ang)) * r)
			if frac2 > 0.02:
				draw_colored_polygon(pts, Color(0.1, 0.13, 0.16, 0.75))
		if side == viewer_side and is_dragging():
			var kind: String = str((_press["card"] as Dictionary)["kind"])
			if kind == "swap" or kind == "partner":
				draw_arc(center, r + 3.5 * s, 0.0, TAU, 24, KIND_COLORS[kind], 2.5 * s, true)


func _draw_banner(w: float) -> void:
	var s: float = _scale
	var r := Rect2(PAD * s, _field_rect.position.y + 8.0 * s, w - PAD * s * 2.0, 36.0 * s)
	draw_rect(r, Color(0.12, 0.09, 0.02, 0.92))
	draw_rect(r, GOLD, false, 2.0 * s)
	_text(_banner, Vector2(r.get_center().x, r.position.y + 25.0 * s), 21.0 * s, GOLD, 1, r.size.x - 16.0 * s)


func _draw_bottom(w: float, h: float) -> void:
	var s: float = _scale
	var pad: float = PAD * s
	var y0: float = _bottom_top()
	draw_rect(Rect2(0.0, y0, w, h - y0), PANEL)
	draw_line(Vector2(0.0, y0), Vector2(w, y0), PANEL_EDGE, 3.0 * s)

	# 资源行：精灵球 x/5（下一个球的进度画成扇形）+ 抽牌进度条与手牌数 + 设置齿轮（右端）
	var st := _side_state(viewer_side)
	var balls: int = int(st.get("pokeballs", 0))
	var bmax: int = maxi(1, int((_cfg_section("resources").get("pokeballs", {}) as Dictionary).get("max", 5)))
	var bprog: float = clampf(float(st.get("pokeball_progress", 0.0)), 0.0, 1.0)
	var cy: float = y0 + RES_ROW_Y * s
	var r: float = 17.0 * s
	var flash: bool = _clock < _ball_flash_until
	for i in bmax:
		var c := Vector2(pad + r + float(i) * 40.0 * s, cy)
		if i < balls:
			_draw_ball(c, r, 1.0, flash and i == balls - 1)
		elif i == balls:
			_draw_ball(c, r, 0.0, false)
			if bprog > 0.0:
				draw_arc(c, r * 0.62, -PI * 0.5, -PI * 0.5 + TAU * bprog, 24, Color(GOLD, 0.9), r * 0.55, false)
		else:
			_draw_ball(c, r, 0.0, false)
	var bx: float = pad + float(bmax) * 40.0 * s
	_text("%d/%d" % [balls, bmax], Vector2(bx, cy + 9.0 * s), 24.0 * s, GOLD, 0, 60.0 * s)
	var gear := get_settings_button_rect()
	var terrain_id: String = str(_sim_get("terrain", "neutral"))
	var terrain_label := BattleText.t("battle.hud.field", {"field": BattleText.terrain_ref(terrain_id, _cfg())})
	_text(terrain_label, Vector2(gear.position.x - 12.0 * s, cy + 8.0 * s), 20.0 * s, _terrain_color(terrain_id), 2, maxf(20.0 * s, gear.position.x - bx - 90.0 * s))

	# 反馈行（为后备的绝招小卡让出右侧空间）
	var minis := 0
	for e in _card_slots():
		if bool((e as Dictionary)["mini"]):
			minis += 1
	var fb_w: float = w - pad * 2.0 - (float(minis) * (MINI_W + 8.0) * s)
	var fcol := _feedback_color
	var ftext := BattleText.resolve(_feedback_ref())
	var guide := _tutorial_card() if _clock >= _feedback_until else {}
	if _feedback_blink and int(_clock * 6.0) % 2 == 0:
		fcol = WHITE
	if is_dragging():
		var hint := _drag_hint()
		ftext = str(hint[0])
		fcol = hint[1]
	elif _clock >= _feedback_until:
		if not guide.is_empty():
			ftext = Loc.t("battle.tutorial." + str(guide["kind"]))
			fcol = GOLD
		elif _clock < _idle_hint_until:
			ftext = Loc.t(_idle_hint_key)
			fcol = GOLD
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
			_draw_empty_slot(rr, false, 0.0)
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
		var fixed: bool = str(card.get("kind", "")) != "signature"
		if _pending.has(cid) and not fixed:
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
			var u = _display_unit(viewer_side)
			if u != null and _unit_charge(u) < 1.0:
				_draw_signature_charging(rect)
			else:
				_draw_signature_card(rect, card, 1.0)
		else:
			# 常驻换人牌出牌请求未结算时原地变暗（不隐藏、不飞回）
			_draw_card(rect, card, 0.6 if (fixed and _pending.has(cid)) else 1.0)
		if not guide.is_empty() and str(guide.get("kind", "")) == str(card.get("kind", "")):
			draw_rect(rect.grow(3.0 * s), Color(GOLD, 0.75 + 0.25 * sin(_clock * 4.0)), false, 4.0 * s)
	# 回收消失动画：卡牌缩小、变灰、上浮淡出，画一个回收标记
	for cid in _recycling:
		var rc: Dictionary = _recycling[cid]
		var k3: float = clampf((_clock - float(rc["t0"])) / RECYCLE_SECONDS, 0.0, 1.0)
		var r0: Rect2 = rc["rect"]
		var sz: Vector2 = r0.size * (1.0 - 0.5 * k3)
		var ctr: Vector2 = r0.get_center() + Vector2(0.0, -40.0 * s * k3)
		var rr2 := Rect2(ctr - sz * 0.5, sz)
		var a3: float = 1.0 - k3 * k3
		draw_rect(rr2, Color(CARD_DARK, a3))
		draw_rect(rr2, Color(DIM, a3), false, 3.0 * s)
		var cc: Vector2 = rr2.get_center()
		var arm: float = minf(sz.x, sz.y) * 0.25
		draw_arc(cc, arm, 0.0, TAU * 0.8, 20, Color(ORANGE, a3), 4.0 * s, true)
		draw_colored_polygon(PackedVector2Array([cc + Vector2(arm, -arm * 0.1), cc + Vector2(arm + 7.0 * s, -arm * 0.1 - 9.0 * s), cc + Vector2(arm - 8.0 * s, -arm * 0.1 - 6.0 * s)]), Color(ORANGE, a3))


func _draw_gear() -> void:
	var s: float = _scale
	var r := get_settings_button_rect()
	if _clock < float(_button_press_until.get("gear", -1.0)):
		r = r.grow(-3.0 * s)
	var c := r.get_center()
	var rad: float = r.size.x * 0.5
	draw_circle(c, rad, BUTTON_BG)
	draw_arc(c, rad, 0.0, TAU, 28, PANEL_EDGE, 2.0 * s, true)
	# 齿轮：8 齿 + 中孔
	var outer: float = rad * 0.62
	var inner: float = rad * 0.46
	var pts := PackedVector2Array()
	for k in 16:
		var ang := TAU * float(k) / 16.0
		var rr: float = outer if k % 2 == 0 else inner
		pts.append(c + Vector2(cos(ang - 0.12), sin(ang - 0.12)) * rr)
		pts.append(c + Vector2(cos(ang + 0.12), sin(ang + 0.12)) * rr)
	draw_colored_polygon(pts, MUTED)
	draw_circle(c, rad * 0.2, BUTTON_BG)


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
		_text("%d%%" % roundi(prog * 100.0), Vector2(r.get_center().x, r.get_center().y + 8.0 * s), 22.0 * s, Color(MUTED, 0.8), 1, r.size.x - 8.0 * s)


func _draw_slot_hole(r: Rect2) -> void:
	draw_rect(r, CARD_DARK)
	draw_rect(r, Color(DIM, 0.5), false, 2.0 * _scale)


func _card_accent(card: Dictionary) -> Color:
	var c: Color = KIND_COLORS.get(str(card["kind"]), MUTED)
	return c


# 普通卡（基准 180 高）：顶色条；第 1 行 费用精灵球（左）+ 类型图标（右）；第 2 行 短名称；第 3 行 一句效果（最多两行）；
# 第 4 行 目标预览（换人 / 伙伴 = 可选后备头像，进化 = 当前主战 → 下一形态头像，护盾 = 主战头像）；不可打时第 4 行写原因。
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
	var fixed := str(card.get("kind", "")) != "signature"
	if fixed:
		# 常驻：内框双线 + 顶条上的钉形标记
		draw_rect(rect.grow(-6.0 * s), Color(accent, a * 0.6), false, 1.5 * s)
		draw_circle(Vector2(rect.get_center().x, rect.position.y + 4.0 * s), 4.0 * s, Color(WHITE, a))
	var icon_r: float = 15.0 * s
	_draw_cost(Vector2(rect.position.x + 16.0 * s, rect.position.y + 27.0 * s), int(info["cost"]), s, a, rect.size.x - 24.0 * s - icon_r * 2.0)
	_draw_glyph(str(card["kind"]), Vector2(rect.end.x - icon_r - 8.0 * s, rect.position.y + 28.0 * s), icon_r, Color(accent, a))
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 10.0 * s
	_text(BattleText.resolve(_card_face_name_ref(card)), Vector2(cx, rect.position.y + 66.0 * s), 24.0 * s, Color(WHITE, maxf(a, 0.7)), 1, mw)
	_text_box(BattleText.resolve(_card_effect_ref(card)), cx, rect.position.y + 72.0 * s, 50.0 * s, 20.0 * s, Color(PARTNER_COLOR if fixed else MUTED, maxf(a, 0.7)), mw)
	if not ok:
		var reason_text := BattleText.resolve(info["short_ref"])
		# "还差 N 球"在窄屏英文下放不下（会被省略号截断）：退回简短的"球不足"，详情气泡仍写明差几球
		if str(info["reason"]) == "insufficient_pokeballs" and not _fits_line(reason_text, mw):
			reason_text = BattleText.resolve(_short_ref("insufficient_pokeballs"))
		_text(reason_text, Vector2(cx, rect.position.y + 160.0 * s), 20.0 * s, RED if _shake_start.has(cid) else ORANGE, 1, mw)
	else:
		_draw_face_targets(Rect2(rect.position.x, rect.position.y + 124.0 * s, rect.size.x, 52.0 * s), card, s, a)


# 卡面目标行：头像（最多 2 个）；进化为 当前 → 下一形态
func _draw_face_targets(row: Rect2, card: Dictionary, s: float, a: float) -> void:
	var targets := _face_targets(card)
	if targets.is_empty():
		return
	var cy: float = row.get_center().y
	var cx: float = row.get_center().x
	var kind: String = str(card.get("kind", ""))
	var ring: Color = Color(_card_accent(card), a)
	if kind == "evolve":
		var e: Dictionary = targets[0]
		var r: float = 17.0 * s
		var st: int = int(e.get("stage", 1))
		var nxt: int = int(e.get("next_stage", st + 1))
		_draw_avatar(Vector2(cx - r - 9.0 * s, cy), r, str(e["creature_id"]), st, ring, false, a)
		BattleText.draw_arrow(self, Vector2(cx, cy), 14.0 * s, 20.0 * s, Color(WHITE, a))
		_draw_avatar(Vector2(cx + r + 9.0 * s, cy), r, str(e["creature_id"]), nxt, Color(GOLD, a), false, a)
		return
	var n: int = mini(2, targets.size())
	var r2: float = 19.0 * s
	var gap: float = 8.0 * s
	var total: float = r2 * 2.0 * float(n) + gap * float(n - 1)
	for i in n:
		var t: Dictionary = targets[i]
		var c := Vector2(cx - total * 0.5 + r2 + float(i) * (r2 * 2.0 + gap), cy)
		_draw_avatar(c, r2, str(t["creature_id"]), int(t.get("stage", 1)), ring, false, a)
		if kind == "swap" or kind == "partner":
			_draw_unit_badge("card_" + kind, _units().get(str(t.get("unit_id", ""))), c + Vector2(r2 * 0.74, r2 * 0.7), 7.0 * s, a)


# 宝可梦头像：深色圆底 + idle 朝下第一帧的中心区域 + 描边环；精灵库不可用时画配置的占位色圆点
func _draw_avatar(c: Vector2, r: float, creature_id: String, stage: int, ring: Color, dim: bool, alpha: float = 1.0) -> void:
	draw_circle(c, r, Color(0.07, 0.1, 0.13, alpha))
	var tex := _avatar_tex(creature_id, stage)
	var mod := Color(1, 1, 1, alpha * (0.4 if dim else 1.0))
	if tex != null:
		var src := _avatar_src(tex, "%s:%d" % [creature_id, stage])
		draw_texture_rect_region(tex, Rect2(c - Vector2(r, r) * 0.9, Vector2(r, r) * 1.8), src, mod)
	else:
		var cr: Dictionary = _cfg_section("creatures").get(creature_id, {})
		var col := Color.from_string(str(cr.get("placeholder_color", "c4ced5")), MUTED)
		draw_circle(c, r * 0.62, Color(col.darkened(0.5) if dim else col, alpha))
	draw_arc(c, r, 0.0, TAU, 28, ring, maxf(1.5, r * 0.12), true)


# 头像裁切区域：按帧的不透明包围盒取正方形（体型大小不同的精灵都能填满固定圆框）；读不到像素时退回中心 62% 区域
func _avatar_src(tex: Texture2D, key: String) -> Rect2:
	var ts: Vector2 = tex.get_size()
	var side_len: float = minf(ts.x, ts.y) * 0.62
	var fallback := Rect2((ts.x - side_len) * 0.5, (ts.y - side_len) * 0.5 - ts.y * 0.04, side_len, side_len)
	if _avatar_crop.has(key):
		var cached: Rect2 = _avatar_crop[key]
		return cached if cached.size.x > 0.0 else fallback
	var crop := Rect2()
	var img: Image = tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed():
			img.decompress()
		var used: Rect2i = img.get_used_rect()
		if used.size.x >= 4 and used.size.y >= 4:
			# 正方形：取包围盒较长边，略放大留边；偏上（头部更有辨识度）
			var side2: float = minf(maxf(float(used.size.x), float(used.size.y)) * 1.08, minf(ts.x, ts.y))
			var cx: float = float(used.position.x) + float(used.size.x) * 0.5
			var cy: float = float(used.position.y) + minf(float(used.size.y) * 0.5, side2 * 0.5)
			crop = Rect2(clampf(cx - side2 * 0.5, 0.0, ts.x - side2), clampf(cy - side2 * 0.5, 0.0, ts.y - side2), side2, side2)
	_avatar_crop[key] = crop
	return crop if crop.size.x > 0.0 else fallback


func _avatar_tex(creature_id: String, stage: int) -> Texture2D:
	var key := "%s:%d" % [creature_id, stage]
	if _avatar_cache.has(key):
		return _avatar_cache[key]
	var tex: Texture2D = null
	var lib = _arena_view.get("sprites") if _arena_view != null else null
	var cr: Dictionary = _cfg_section("creatures").get(creature_id, {})
	if lib != null and not cr.is_empty():
		var c2: Dictionary = cr
		var stages: Array = (cr.get("evolution", {}) as Dictionary).get("stages", [])
		if stage >= 2 and stage <= stages.size() and stages[stage - 1] is Dictionary:
			var sd: String = str((stages[stage - 1] as Dictionary).get("sprite_dir", ""))
			if sd != "":
				c2 = cr.duplicate()
				c2["sprite_dir"] = sd
		var sset = lib.get_for_creature(c2)
		if sset != null:
			var anim = sset.get_anim("idle")
			if anim != null:
				tex = anim.get_frame(0, 0.0, true)
	# 精灵库尚未就绪时不缓存失败结果（set_arena_view 之后再取）
	if tex != null or _arena_view != null:
		_avatar_cache[key] = tex
	return tex


# 开场 VS：压暗战场；对手条从右侧滑入（上方，对应战场上方的对手），本方条从左侧滑入（下方），中间 "VS" 弹出；
# 最后 0.3 秒整体淡出。每条：名字、副标题、该方全部宝可梦头像（按当前进化阶段）。
func _draw_vs_intro(w: float, h: float) -> void:
	var shown := _vs_total - _vs_left
	var fade := clampf(_vs_left / 0.3, 0.0, 1.0)
	var slide := 1.0 - pow(1.0 - clampf(shown / 0.35, 0.0, 1.0), 3.0)
	draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.03, 0.05, 0.62 * fade))
	var s := _scale
	var band_h := minf(h * 0.2, 150.0 * s)
	var cy := h * 0.5
	var gap := maxf(46.0 * s, band_h * 0.42)
	var top := Rect2(lerpf(w, 0.0, slide), cy - gap - band_h, w, band_h)
	var bottom := Rect2(lerpf(-w, 0.0, slide), cy + gap, w, band_h)
	_draw_vs_band(top, str(_vs.get("top", "")), str(_vs.get("top_sub", "")), _rival_side(), TeamView.ENEMY, fade)
	_draw_vs_band(bottom, str(_vs.get("bottom", "")), str(_vs.get("bottom_sub", "")), viewer_side, TeamView.SELF, fade)
	var pop := clampf((shown - 0.25) / 0.2, 0.0, 1.0)
	if pop > 0.0:
		var vs_px := 64.0 * s * (1.0 + 0.35 * (1.0 - pop))
		_text_outlined("VS", Vector2(w * 0.5, cy + vs_px * 0.35), vs_px, Color(GOLD, pop * fade), w)
	var caption := str(_vs.get("caption", ""))
	if caption != "":
		_text(caption, Vector2(w * 0.5, top.position.y - 14.0 * s), 18.0 * s, Color(MUTED, fade), 1, w - 32.0 * s)


func _draw_vs_band(r: Rect2, title: String, sub: String, side: String, accent: Color, alpha: float) -> void:
	var s := _scale
	draw_rect(r, Color(0.06, 0.08, 0.11, 0.88 * alpha))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 3.0 * s)), Color(accent, alpha))
	draw_rect(Rect2(r.position + Vector2(0, r.size.y - 3.0 * s), Vector2(r.size.x, 3.0 * s)), Color(accent, alpha))
	var pad := 16.0 * s
	var ids: Array = _team_ids(side)
	var units := _units()
	var av_r := minf(r.size.y * 0.3, 30.0 * s)
	var name_w := r.size.x - pad * 2.0 - av_r * 2.3 * float(maxi(1, ids.size()))
	var title_px := minf(30.0 * s, r.size.y * 0.3)
	var sub_px := title_px * 0.55
	var base := r.position.y + r.size.y * 0.5 + (title_px * 0.35 if sub == "" else -sub_px * 0.2)
	_text(title, Vector2(r.position.x + pad, base), title_px, Color(accent.lerp(WHITE, 0.35), alpha), 0, name_w)
	if sub != "":
		_text(sub, Vector2(r.position.x + pad, base + sub_px * 1.5), sub_px, Color(MUTED, alpha), 0, name_w)
	var x := r.end.x - pad - av_r
	for i in range(ids.size() - 1, -1, -1):
		var u = units.get(str(ids[i]))
		if u == null:
			continue
		_draw_avatar(Vector2(x, r.position.y + r.size.y * 0.5), av_r, str(_ug(u, "creature_id", "")), int(_ug(u, "evolution_stage", 1)), Color(accent, alpha), false, alpha)
		x -= av_r * 2.3


# 绝招卡（就绪）：金色发光边框；所属宝可梦名；就绪环（满级时为自动倒计时环）；招式名；一句效果（范围 / 直线伤害）；
# 底部 READY / 自动倒计时 / 原因
func _draw_signature_card(rect: Rect2, card: Dictionary, alpha: float) -> void:
	var s: float = rect.size.y / CARD_H
	var info := _card_info(card)
	var ok: bool = bool(info["ok"])
	var status_ref: Dictionary = info["status_ref"]
	var auto_on: bool = not status_ref.is_empty()
	# 满级自动释放不扣球：精灵球不足时仍视为"会发生"
	var lively: bool = ok or (auto_on and str(info["reason"]) == "insufficient_pokeballs")
	var a: float = alpha * (1.0 if lively else 0.6)
	var cid: String = str(card["card_id"])
	if lively:
		var pulse: float = 0.5 + 0.5 * sin(_clock * (10.0 if auto_on else 6.0))
		for k in 3:
			draw_rect(rect.grow((4.0 + 4.0 * float(k)) * s), Color(GOLD, (0.35 - 0.1 * float(k)) * (0.5 + 0.5 * pulse) * alpha), false, 3.0 * s)
		var fresh: float = clampf(1.0 - (_clock - _sig_ready_at) / 0.6, 0.0, 1.0)
		if fresh > 0.0:
			draw_rect(rect.grow(16.0 * s * fresh), Color(WHITE, 0.6 * fresh), false, 4.0 * s)
	draw_rect(rect, Color(Color("332c18"), alpha))
	draw_rect(rect, RED if _shake_start.has(cid) else Color(GOLD, a), false, 3.0 * s)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8.0 * s)), Color(GOLD, a))
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 12.0 * s
	var cost_w := _draw_cost_right(Vector2(rect.end.x - 12.0 * s, rect.position.y + 26.0 * s), int(info["cost"]), s * 0.9, a)
	_text(BattleText.resolve(_unit_ref(str(card.get("unit_id", "")))), Vector2(rect.position.x + 10.0 * s, rect.position.y + 32.0 * s), 20.0 * s, Color(MUTED, maxf(a, 0.7)), 0, rect.size.x - 26.0 * s - cost_w)
	var rc := Vector2(cx, rect.position.y + 70.0 * s)
	var ring_r: float = 26.0 * s
	if auto_on:
		# 自动倒计时环：剩余比例
		var left := _auto_left(str(card.get("unit_id", "")))
		var frac: float = clampf(left / maxf(0.1, _auto_window()), 0.0, 1.0)
		draw_arc(rc, ring_r, 0.0, TAU, 40, Color(GOLD, 0.35 * a), 6.0 * s, true)
		draw_arc(rc, ring_r, -PI * 0.5, -PI * 0.5 + TAU * frac, 40, Color(WHITE, a), 6.0 * s, false)
	else:
		draw_arc(rc, ring_r, 0.0, TAU, 40, Color(GOLD, a), 6.0 * s, true)
	_draw_glyph("signature", rc, 16.0 * s, Color(WHITE, a))
	_text(BattleText.resolve(_move_ref(str(card.get("move_id", "")))), Vector2(cx, rect.position.y + 124.0 * s), 22.0 * s, Color(GOLD.lightened(0.3), maxf(a, 0.75)), 1, mw)
	_text(BattleText.resolve(_card_effect_ref(card)), Vector2(cx, rect.position.y + 149.0 * s), 20.0 * s, Color(MUTED, maxf(a, 0.7)), 1, mw)
	if auto_on:
		var blink := int(_clock * 4.0) % 2 == 0
		_text(BattleText.resolve(status_ref), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, WHITE if blink else GOLD, 1, mw)
	elif ok:
		_text(Loc.t("battle.sig.ready"), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, GREEN, 1, mw)
	else:
		_text(BattleText.resolve(info["short_ref"]), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, RED if _shake_start.has(cid) else ORANGE, 1, mw)


# 绝招槽（CD 未好）：在场宝可梦、招式名、冷却进度环和剩余秒数。
func _draw_signature_charging(rect: Rect2) -> void:
	var s: float = rect.size.y / CARD_H
	draw_rect(rect, CARD_DARK)
	draw_rect(rect, Color(GOLD, 0.45), false, 2.0 * s)
	var u = _display_unit(viewer_side)
	if u == null:
		return
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 12.0 * s
	_text(BattleText.resolve(_unit_ref(str(u.id))), Vector2(rect.position.x + 10.0 * s, rect.position.y + 32.0 * s), 20.0 * s, MUTED, 0, rect.size.x - 20.0 * s)
	var charge := _unit_charge(u)
	var rc := Vector2(cx, rect.position.y + 82.0 * s)
	draw_arc(rc, 34.0 * s, 0.0, TAU, 40, BAR_BG, 7.0 * s, true)
	if charge > 0.0:
		draw_arc(rc, 34.0 * s, -PI * 0.5, -PI * 0.5 + TAU * charge, 40, Color(GOLD, 0.85), 7.0 * s, false)
	var cd: float = float(_ug(u, "signature_cooldown", 0.0))
	var remaining := cd + (1.0 - charge) * _signature_cycle_seconds(u)
	var stage := _unit_stage(u)
	var locked := stage.x < stage.y
	var center_text := "%d%%" % roundi(charge * 100.0) if locked else Loc.t("battle.sig.seconds", {"seconds": ceili(remaining)})
	_text(center_text, Vector2(cx, rc.y + 8.0 * s), 23.0 * s, WHITE, 1, 60.0 * s)
	_text_box(BattleText.resolve(_move_ref(_charging_signature_move(u, stage))), cx, rect.position.y + 122.0 * s, 32.0 * s, 22.0 * s, Color(GOLD, 0.7), mw)
	_text(Loc.t("battle.sig.evolve" if locked else "battle.sig.cooldown"), Vector2(cx, rect.position.y + 171.0 * s), 20.0 * s, DIM.lightened(0.2), 1, mw)


# 后备宝可梦已生成的绝招小卡（禁用）
func _draw_mini_card(rect: Rect2, card: Dictionary) -> void:
	var s: float = _scale
	draw_rect(rect, Color("2a2618"))
	draw_rect(rect, Color(GOLD, 0.5), false, 2.0 * s)
	var cx: float = rect.get_center().x
	_text(BattleText.resolve(_move_ref(str(card.get("move_id", "")))), Vector2(cx, rect.position.y + 22.0 * s), 20.0 * s, Color(GOLD, 0.8), 1, rect.size.x - 10.0 * s)
	_text(Loc.t("battle.short.owner_not_active"), Vector2(cx, rect.position.y + 44.0 * s), 20.0 * s, ORANGE, 1, rect.size.x - 10.0 * s)


# 费用：精灵球小图标（个数 = 费用），超过可用宽度时改为"球 ×N"
func _draw_cost(left_center: Vector2, cost: int, s: float, a: float, max_w: float = 9999.0) -> void:
	if cost <= 0:
		return
	if float(cost) * 18.0 * s > max_w:
		_draw_ball(left_center, 8.0 * s, a, false)
		_text(Loc.t("battle.card.cost_n", {"n": cost}), Vector2(left_center.x + 11.0 * s, left_center.y + 7.0 * s), 18.0 * s, Color(WHITE, a), 0, max_w - 14.0 * s)
		return
	for i in cost:
		_draw_ball(left_center + Vector2(float(i) * 18.0 * s, 0.0), 8.0 * s, a, false)


# 右对齐的费用图标，返回占用宽度
func _draw_cost_right(right_center: Vector2, cost: int, s: float, a: float) -> float:
	if cost <= 0:
		return 0.0
	for i in cost:
		_draw_ball(right_center - Vector2(float(i) * 18.0 * s, 0.0), 8.0 * s, a, false)
	return float(cost) * 18.0 * s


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


func _draw_glyph(kind: String, c: Vector2, r: float, col: Color) -> void:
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
		"partner":
			# 两个并肩的头像（前实后虚）+ 小加号
			draw_circle(c + Vector2(-r * 0.32, -r * 0.25), r * 0.36, Color(col, col.a * 0.45))
			draw_circle(c + Vector2(r * 0.25, -r * 0.3), r * 0.4, col)
			draw_arc(c + Vector2(r * 0.25, r * 0.75), r * 0.62, PI, TAU, 12, col, r * 0.2, true)
			draw_line(c + Vector2(-r * 0.95, r * 0.55), c + Vector2(-r * 0.45, r * 0.55), col, r * 0.16)
			draw_line(c + Vector2(-r * 0.7, r * 0.3), c + Vector2(-r * 0.7, r * 0.8), col, r * 0.16)
		"evolve":
			# 向上箭头 + 星
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.95), c + Vector2(r * 0.6, -r * 0.25), c + Vector2(r * 0.22, -r * 0.25),
				c + Vector2(r * 0.22, r * 0.8), c + Vector2(-r * 0.22, r * 0.8), c + Vector2(-r * 0.22, -r * 0.25), c + Vector2(-r * 0.6, -r * 0.25)]), col)
			var star := PackedVector2Array()
			var sc := c + Vector2(r * 0.72, r * 0.45)
			for k in 10:
				var ang := -PI * 0.5 + PI * float(k) / 5.0
				star.append(sc + Vector2(cos(ang), sin(ang)) * (r * 0.32 if k % 2 == 0 else r * 0.14))
			draw_colored_polygon(star, Color(WHITE, col.a))
		"signature":
			var star2 := PackedVector2Array()
			for k in 10:
				var ang := -PI * 0.5 + PI * float(k) / 5.0
				var rad := r if k % 2 == 0 else r * 0.45
				star2.append(c + Vector2(cos(ang), sin(ang)) * rad)
			draw_colored_polygon(star2, col)


# 拖拽层：目标条、跟手卡牌（偏到手指侧上方，不挡落点；在战场上缩小以免遮挡预览）、落点十字
func _draw_drag_layer() -> void:
	var s: float = _scale
	var card: Dictionary = _press["card"]
	var kind: String = str(card["kind"])
	var pos: Vector2 = _press["pos"]
	var chips := _strip_chips(card) if kind != "signature" else []
	for chip in chips:
		_draw_chip(chip, kind, ((chip as Dictionary)["rect"] as Rect2).has_point(pos))
	if chips.is_empty() and (kind == "swap" or kind == "partner"):
		_draw_strip_notice(Loc.t("battle.chip.none_swap" if kind == "swap" else "battle.chip.none_partner"))
	var over_field: bool = _field_rect.has_point(pos)
	var k: float = 0.55 if over_field else 0.85
	var slot: Rect2 = _press["slot"]
	var sz: Vector2 = slot.size * k
	var side_sign: float = -1.0 if pos.x > size.x * 0.5 else 1.0
	var center := pos + Vector2(side_sign * (sz.x * 0.5 + 26.0 * s), -(sz.y * 0.5 + 26.0 * s))
	center.x = clampf(center.x, sz.x * 0.5 + 4.0 * s, size.x - sz.x * 0.5 - 4.0 * s)
	# 手指在目标条上：卡牌整体抬到目标条上方，不遮挡头像卡
	if not chips.is_empty():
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
		return [Loc.t("battle.hint.cancel"), MUTED]
	if bool(_hover_target.get("legal", false)):
		var target: Dictionary = _hover_target.get("target", {})
		var check := _can_play(card, target)
		# 写出目标名字：换上：X / 召唤：X / X → Y / 护盾：X / 所属宝可梦：招式
		var tref: Dictionary = {}
		if kind == "signature":
			tref = BattleText.loc_ref("battle.hint.sig_release", {"name": _unit_ref(str(card.get("unit_id", ""))), "move": _move_ref(str(card.get("move_id", "")))})
		elif target.has("unit_id"):
			tref = _target_text_ref(card, str(target["unit_id"]))
		if not bool(check.get("ok", false)):
			if kind == "signature":
				tref = BattleText.loc_ref("battle.fx.aim_signature", {"name": _unit_ref(str(card.get("unit_id", ""))), "move": _move_ref(str(card.get("move_id", "")))})
			if not tref.is_empty():
				return [BattleText.t("battle.hint.target_try", {"target": tref, "reason": _short_ref(str(check.get("reason", "")))}), ORANGE]
			return [BattleText.t("battle.hint.try_anyway", {"reason": _short_ref(str(check.get("reason", "")))}), ORANGE]
		if tref.is_empty():
			return [Loc.t("battle.hint.play"), GREEN]
		return [BattleText.resolve(tref), GREEN]
	if str(_hover_target.get("blocked_reason", "")) != "":
		return [BattleText.t("battle.hint.blocked", {"reason": _hover_target.get("blocked_ref", {})}), RED]
	if kind == "signature":
		return [BattleText.t("battle.hint.sig_aim", {"name": _unit_ref(str(card.get("unit_id", ""))), "move": _move_ref(str(card.get("move_id", "")))}), GOLD]
	if (kind == "swap" or kind == "partner") and _strip_chips(card).is_empty():
		return [BattleText.t("battle.hint.blocked", {"reason": BattleText.loc_ref("battle.chip.none_swap" if kind == "swap" else "battle.chip.none_partner")}), RED]
	match kind:
		"swap":
			return [Loc.t("battle.hint.swap"), KIND_COLORS["swap"]]
		"shield":
			return [Loc.t("battle.hint.shield"), KIND_COLORS["shield"]]
		"partner":
			return [Loc.t("battle.hint.partner"), KIND_COLORS["partner"]]
		"evolve":
			return [Loc.t("battle.hint.evolve"), KIND_COLORS["evolve"]]
	return [Loc.t("battle.hint.aim"), GOLD]


# 目标条中的一张头像卡：顶部标签（"换上" / "召唤伙伴" / "当前 → 下一形态" / 不可用原因）、头像 + 名字 + 星标、HP 条与数值。
# 进化卡：头像行为 当前 → 下一形态（下一形态用阶段精灵）。
func _draw_chip(chip: Dictionary, kind: String, hover: bool) -> void:
	var s: float = _scale
	var r: Rect2 = chip["rect"]
	var legal: bool = bool(chip["legal"])
	var accent: Color = KIND_COLORS.get(kind, MUTED)
	if not legal:
		accent = DIM
	var u = _units().get(str(chip["unit_id"]))
	if u == null:
		return
	draw_rect(r, Color(0.06, 0.09, 0.12, 0.92 if legal else 0.8))
	if hover:
		draw_rect(r, Color(accent if legal else RED, 0.25))
	draw_rect(r, (WHITE if legal else RED) if hover else accent, false, (5.0 if hover else 3.0) * s)
	var cx: float = r.get_center().x
	var label_col: Color = accent if legal else ORANGE
	_text(BattleText.resolve(chip["label_ref"]), Vector2(cx, r.position.y + 26.0 * s), 20.0 * s, label_col, 1, r.size.x - 12.0 * s)
	var st := _unit_stage(u)
	var av_r: float = 15.0 * s
	var av_c := Vector2(r.position.x + 12.0 * s + av_r, r.position.y + 52.0 * s)
	var name_x: float = av_c.x + av_r + 8.0 * s
	if kind == "evolve" and legal:
		var nxt: int = int(chip.get("next_stage", mini(st.x + 1, st.y)))
		_draw_avatar(av_c, av_r, str(u.creature_id), st.x, accent, false)
		var c2 := Vector2(av_c.x + av_r * 2.0 + 22.0 * s, av_c.y)
		BattleText.draw_arrow(self, Vector2((av_c.x + c2.x) * 0.5, av_c.y), 14.0 * s, 20.0 * s, WHITE)
		_draw_avatar(c2, av_r, str(u.creature_id), nxt, GOLD, false)
		name_x = c2.x + av_r + 8.0 * s
		_text(Loc.t("battle.chip.stage", {"from": st.x, "to": nxt}), Vector2(name_x, r.position.y + 60.0 * s), 20.0 * s, WHITE, 0, r.end.x - name_x - 8.0 * s)
	else:
		_draw_avatar(av_c, av_r, str(u.creature_id), st.x, accent if legal else DIM, not legal)
		if kind == "swap" or kind == "partner":
			_draw_unit_badge("chip_" + kind, u, av_c + Vector2(av_r * 0.78, av_r * 0.72), 6.5 * s, 1.0 if legal else 0.55)
		var name_w: float = r.end.x - name_x - 8.0 * s
		if st.y > 1:
			name_w -= 5.0 * s * 2.4 * float(st.y)
		var nw := _text(BattleText.resolve(_unit_ref(str(u.id))), Vector2(name_x, r.position.y + 60.0 * s), 24.0 * s, WHITE if legal else MUTED, 0, name_w)
		if st.y > 1:
			_draw_stars(Vector2(name_x + nw + 10.0 * s, r.position.y + 52.0 * s), st.x, st.y, 5.0 * s)
	var ratio: float = float(u.hp) / float(maxi(1, int(u.max_hp)))
	var bar := Rect2(r.position.x + 14.0 * s, r.position.y + 76.0 * s, r.size.x - 28.0 * s, 12.0 * s)
	draw_rect(bar, BAR_BG)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(ratio, 0.0, 1.0), bar.size.y)), (GREEN if ratio > 0.5 else (GOLD if ratio > 0.2 else RED)) if legal else DIM)
	_text(Loc.t("battle.chip.hp", {"hp": int(u.hp), "max": int(u.max_hp)}), Vector2(cx, r.position.y + 110.0 * s), 20.0 * s, MUTED, 1, r.size.x - 12.0 * s)
	if not legal:
		# 不可用：斜线遮罩
		draw_line(r.position + Vector2(6.0, 6.0) * s, r.end - Vector2(6.0, 6.0) * s, Color(RED, 0.35), 3.0 * s)


# 换人 / 伙伴牌没有任何目标时，目标条位置写明原因
func _draw_strip_notice(text: String) -> void:
	var s: float = _scale
	var r := Rect2(PAD * s, _strip_top() + CHIP_H * s * 0.3, size.x - PAD * s * 2.0, CHIP_H * s * 0.5)
	draw_rect(r, Color(0.06, 0.09, 0.12, 0.9))
	draw_rect(r, Color(RED, 0.8), false, 3.0 * s)
	_text(text, Vector2(r.get_center().x, r.get_center().y + 8.0 * s), 22.0 * s, ORANGE, 1, r.size.x - 20.0 * s)


func _draw_tip(w: float) -> void:
	var s: float = _scale
	var anchor: Rect2 = _tip["rect"]
	var tw: float = minf(w - PAD * s * 2.0, 600.0 * s)
	var th: float = 104.0 * s
	var x: float = clampf(anchor.get_center().x - tw * 0.5, PAD * s, w - PAD * s - tw)
	var y: float = _bottom_top() - th - 12.0 * s
	var r := Rect2(x, y, tw, th)
	draw_rect(r, Color(0.05, 0.08, 0.11, 0.95))
	draw_rect(r, GOLD, false, 2.0 * s)
	_text(BattleText.resolve(_tip["title"]), Vector2(r.position.x + 14.0 * s, r.position.y + 30.0 * s), 23.0 * s, GOLD, 0, tw - 28.0 * s)
	_text_box(BattleText.resolve(_tip["body"]), r.position.x + 14.0 * s, r.position.y + 42.0 * s, 56.0 * s, 20.0 * s, WHITE, tw - 28.0 * s, 0)


func _result_button_rects() -> Dictionary:
	var s: float = _scale
	var w: float = size.x
	var h: float = size.y
	var bw: float = 250.0 * s
	var bh: float = 100.0 * s
	var gap: float = 24.0 * s
	var y: float = _report_panel_rect().end.y - 120.0 * s if _report_open else _award_panel_rect().end.y - 120.0 * s if not get_result_awards().is_empty() else h * 0.5 + 140.0 * s
	return {
		"rematch": Rect2(w * 0.5 - gap * 0.5 - bw, y, bw, bh),
		"exit": Rect2(w * 0.5 + gap * 0.5, y, bw, bh),
	}


func _award_panel_rect() -> Rect2:
	return Rect2(size.x * 0.5 - 330.0 * _scale, size.y * 0.5 - 480.0 * _scale, 660.0 * _scale, 960.0 * _scale)


func _report_panel_rect() -> Rect2:
	var counts := {}
	var count := 3
	for u in _units().values():
		var side := str(u.side)
		counts[side] = int(counts.get(side, 0)) + 1
		count = maxi(count, int(counts[side]))
	var height := (440.0 + 96.0 * mini(count, 6)) * _scale
	return Rect2(size.x * 0.5 - 330.0 * _scale, (size.y - height) * 0.5, 660.0 * _scale, height)


func get_result_details_rect() -> Rect2:
	if _report_open:
		return Rect2(_report_panel_rect().position + Vector2(16, 18) * _scale, Vector2(154, 68) * _scale)
	if not get_result_awards().is_empty():
		var panel := _award_panel_rect()
		return Rect2(panel.get_center().x - 150.0 * _scale, panel.position.y + 758.0 * _scale, 300.0 * _scale, 58.0 * _scale)
	return Rect2(size.x * 0.5 - 150.0 * _scale, size.y * 0.5 + 68.0 * _scale, 300.0 * _scale, 54.0 * _scale)


func _report_seat_rects() -> Dictionary:
	var out := {}
	var sides: Array = [viewer_side] + _mates() + _enemies()
	var panel := _report_panel_rect()
	var width: float = (panel.size.x - 40.0 * _scale) / maxf(1.0, sides.size())
	for i in sides.size():
		out[str(sides[i])] = Rect2(panel.position + Vector2(20.0 * _scale + i * width, 104.0 * _scale), Vector2(width - 6.0 * _scale, 70.0 * _scale))
	return out


func _draw_report_data(panel: Rect2) -> void:
	var s := _scale
	var cx := panel.get_center().x
	_text(Loc.t("battle.result.details"), Vector2(cx + 50.0 * s, panel.position.y + 62.0 * s), 32.0 * s, WHITE, 1, 380.0 * s)
	for side in _report_seat_rects():
		var r: Rect2 = _report_seat_rects()[side]
		var selected: bool = str(side) == _report_side
		draw_rect(r, BUTTON_BG)
		draw_rect(r, GOLD if selected else DIM, false, 2.0 * s)
		var relation := _rel(str(side))
		var key := "battle.result.seat_self" if relation == "self" else "battle.result.seat_mate" if relation == "mate" else "battle.result.seat_enemy"
		var enemies := _enemies()
		var label := Loc.t(key, {"n": enemies.find(str(side)) + 1})
		_text_box(label, r.get_center().x, r.position.y + 12.0 * s, 46.0 * s, 24.0 * s, GOLD if selected else WHITE, r.size.x - 10.0 * s)
	var left := panel.position.x
	for col in [["damage", 330.0], ["healing", 450.0], ["received", 570.0]]:
		_text(Loc.t("battle.result.column." + str(col[0])), Vector2(left + float(col[1]) * s, panel.position.y + 209.0 * s), 23.0 * s, MUTED, 1, 110.0 * s)
	var rows := get_result_unit_rows(_report_side)
	if rows.is_empty():
		_text_box(Loc.t("battle.result.data_unavailable"), cx, panel.position.y + 260.0 * s, 220.0 * s, 28.0 * s, MUTED, panel.size.x - 60.0 * s)
	for i in mini(rows.size(), 6):
		var row: Dictionary = rows[i]
		var y: float = panel.position.y + (252.0 + 96.0 * i) * s
		var u = _units().get(str(row.unit_id))
		if u != null:
			var st := _unit_stage(u)
			_draw_avatar(Vector2(left + 44.0 * s, y + 6.0 * s), 21.0 * s, str(u.creature_id), st.x, GOLD, false)
		_text(str(row.name), Vector2(left + 76.0 * s, y + 12.0 * s), 24.0 * s, WHITE, 0, 180.0 * s)
		for col in [["damage", 330.0], ["healing", 450.0], ["received", 570.0]]:
			_text(str(int(row.get(col[0], 0))), Vector2(left + float(col[1]) * s, y + 12.0 * s), 27.0 * s, WHITE, 1, 110.0 * s)
		_text(str(row.ultimate), Vector2(left + 76.0 * s, y + 47.0 * s), 22.0 * s, GOLD, 0, 540.0 * s)
		draw_line(Vector2(left + 22.0 * s, y + 65.0 * s), Vector2(panel.end.x - 22.0 * s, y + 65.0 * s), DIM, 1.0)
	_text_box(Loc.t("battle.result.data_note"), cx, panel.end.y - 186.0 * s, 58.0 * s, 21.0 * s, MUTED, panel.size.x - 44.0 * s)


func _draw_award_overview(panel: Rect2, intro: float) -> void:
	var s := _scale
	var cx := panel.get_center().x
	var victory := _result_title == "victory"
	var awards := get_result_awards()
	var uid := str(awards.get("mvp", ""))
	var u = _units().get(uid)
	if u == null:
		return
	_text(_result_title_text(), Vector2(cx, panel.position.y + 82.0 * s), 62.0 * s * (1.0 + 0.1 * (1.0 - intro)), _result_color, 1, panel.size.x - 36.0 * s)
	_text(_result_reason_text(), Vector2(cx, panel.position.y + 125.0 * s), 26.0 * s, WHITE, 1, panel.size.x - 40.0 * s)
	var seconds := maxi(0, int(_result_time))
	_text(Loc.t("battle.result.time", {"time": "%02d:%02d" % [seconds / 60, seconds % 60]}), Vector2(cx, panel.position.y + 164.0 * s), 23.0 * s, MUTED, 1, panel.size.x - 40.0 * s)
	_text(get_result_team_text(), Vector2(cx, panel.position.y + 185.0 * s), 24.0 * s, WHITE, 1, panel.size.x - 40.0 * s)
	var reveal := get_award_reveal_progress()
	var ease := 1.0 - pow(1.0 - reveal, 3.0)
	var center := Vector2(cx, panel.position.y + (342.0 + 12.0 * (1.0 - ease)) * s)
	var low: bool = _arena_view != null and _arena_view.has_method("is_low_effects") and bool(_arena_view.is_low_effects())
	var color := GOLD if victory else MUTED
	# Fixed geometry, no particle nodes or new texture sheets. Rays settle after
	# the reveal; low effects draws only the static halo.
	if victory and not low:
		var turn := 0.12 * minf(1.0, maxf(0.0, _clock - _result_at - RESULT_INTRO)) if not _skip_award_animation else 0.12
		for i in 8:
			var angle := TAU * float(i) / 8.0 + turn
			var points := PackedVector2Array([center + Vector2.RIGHT.rotated(angle - 0.05) * 82.0 * s,
				center + Vector2.RIGHT.rotated(angle - 0.12) * 124.0 * s,
				center + Vector2.RIGHT.rotated(angle + 0.12) * 124.0 * s,
				center + Vector2.RIGHT.rotated(angle + 0.05) * 82.0 * s])
			draw_colored_polygon(points, Color(GOLD, 0.11 * ease))
	draw_circle(center, (82.0 + 5.0 * ease) * s, Color(color, 0.08 * ease))
	draw_arc(center, 80.0 * s, 0, TAU, 40, Color(color, 0.65 * ease), 2.5 * s, true)
	_text(Loc.t("battle.result.mvp" if victory else "battle.result.standout"), Vector2(cx, panel.position.y + 228.0 * s), 30.0 * s, Color(color, maxf(0.2, ease)), 1, panel.size.x - 60.0 * s)
	var stage := _unit_stage(u)
	_draw_avatar(center, (52.0 + 18.0 * ease) * s, str(u.creature_id), stage.x, color, false, maxf(0.15, ease))
	if victory:
		var crown := PackedVector2Array([Vector2(-18, 0), Vector2(-23, -23), Vector2(-9, -13), Vector2(0, -30), Vector2(9, -13), Vector2(23, -23), Vector2(18, 0)])
		for i in crown.size(): crown[i] = center + (crown[i] + Vector2(0, -80)) * s
		draw_colored_polygon(crown, Color(GOLD, ease))
	_text(BattleText.resolve(_unit_ref(uid)), Vector2(cx, panel.position.y + 453.0 * s), 35.0 * s, Color(WHITE, maxf(0.2, ease)), 1, panel.size.x - 46.0 * s)
	var own := str(u.side) == viewer_side
	_text(Loc.t("battle.result.seat_self" if own else "battle.result.seat_mate"), Vector2(cx, panel.position.y + 484.0 * s), 22.0 * s, MUTED, 1, panel.size.x - 40.0 * s)
	var row: Dictionary = _authoritative_report().get("units", {}).get(uid, {})
	_text(Loc.t("battle.result.mvp_stats", {"damage": int(row.get("damage", 0)), "healing": int(row.get("healing", 0)), "taken": int(row.get("received", 0))}), Vector2(cx, panel.position.y + 520.0 * s), 24.0 * s, WHITE, 1, panel.size.x - 40.0 * s)
	var leaders: Dictionary = awards.get("leaders", {})
	var categories: Array = []
	for metric in BattleAwards.WEIGHTS:
		if leaders.has(metric): categories.append(metric)
	var chip_width := (panel.size.x - 40.0 * s) / maxf(1.0, categories.size())
	for i in categories.size():
		var metric: String = str(categories[i])
		var leader: Dictionary = leaders[metric]
		var chip := Rect2(panel.position.x + 20.0 * s + i * chip_width, panel.position.y + 548.0 * s, chip_width - 6.0 * s, 102.0 * s)
		draw_rect(chip, BUTTON_BG)
		draw_rect(chip, Color(color, 0.5), false, 1.5 * s)
		_text(Loc.t("battle.result.award." + metric), Vector2(chip.get_center().x, chip.position.y + 27.0 * s), 22.0 * s, color, 1, chip.size.x - 12.0 * s)
		_text(BattleText.resolve(_unit_ref(str(leader.unit_id))), Vector2(chip.get_center().x, chip.position.y + 59.0 * s), 22.0 * s, WHITE, 1, chip.size.x - 12.0 * s)
		_text(str(int(leader.amount)), Vector2(chip.get_center().x, chip.position.y + 88.0 * s), 23.0 * s, MUTED, 1, chip.size.x - 12.0 * s)
	_text_box(Loc.t("battle.result.mvp_basis"), cx, panel.position.y + 670.0 * s, 52.0 * s, 21.0 * s, MUTED, panel.size.x - 46.0 * s)
	# Keep the advice concise; the complete team totals are in Battle data.
	_text(get_result_advice_text(), Vector2(cx, panel.position.y + 741.0 * s), 22.0 * s, GOLD, 1, panel.size.x - 40.0 * s)


func _result_button_label(id: String) -> String:
	if id == "rematch":
		if _result_mode == "duo" and _rematch_voted:
			return Loc.t("battle.result.waiting_all") if _team_mode() else Loc.t("battle.result.waiting")
		if _result_mode == "random":
			return Loc.t("battle.result.reroll")
		return Loc.t("battle.result.next_opponent") if _result_mode == "coop" else Loc.t("battle.result.rematch")
	return Loc.t("battle.result.leave") if _result_mode == "duo" else Loc.t("battle.result.menu")


func _draw_overlay(w: float, h: float) -> void:
	var s: float = _scale
	var p := get_result_intro_progress()
	if p <= 0.0:
		return   # 战场收尾演出中：不遮挡画面（输入仍被覆盖层拦截）
	var e := 1.0 - (1.0 - p) * (1.0 - p)
	var victory := _result_title == "victory"
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.07, 0.10, 0.78 * e))
	var panel := _report_panel_rect() if _report_open else _award_panel_rect() if not get_result_awards().is_empty() else Rect2(w * 0.5 - 300.0 * s, h * 0.5 - 280.0 * s, 600.0 * s, 560.0 * s)
	# 入场：胜利从 0.86 放大并略微回弹；失败 / 其他从上方轻轻落下，不回弹
	var sc := 1.0
	var drop := 0.0
	if p < 1.0:
		if victory:
			var c1 := 1.70158
			var q := p - 1.0
			sc = 0.86 + 0.14 * (1.0 + (c1 + 1.0) * q * q * q + c1 * q * q)
		else:
			sc = 0.97 + 0.03 * e
			drop = -26.0 * s * (1.0 - e)
	var pc := panel.get_center()
	draw_set_transform(pc * (1.0 - sc) + Vector2(0.0, drop), 0.0, Vector2(sc, sc))
	draw_rect(panel, PANEL)
	draw_rect(panel, _result_color, false, 4.0 * s)
	draw_rect(Rect2(panel.position, Vector2(panel.size.x, 10.0 * s)), _result_color)
	# 胜利：面板就位后顶条扫过一道高光
	var since := _clock - _result_at - RESULT_INTRO
	if victory and since >= 0.0 and since < 0.6:
		var sx: float = panel.position.x + panel.size.x * (since / 0.6)
		var sw := 70.0 * s
		var band := Rect2(maxf(panel.position.x, sx - sw * 0.5), panel.position.y, 0.0, 10.0 * s)
		band.end = Vector2(minf(panel.end.x, sx + sw * 0.5), panel.position.y + 10.0 * s)
		if band.size.x > 0.0:
			draw_rect(band, Color(1, 1, 1, 0.75 * (1.0 - since / 0.6)))
	if _report_open:
		_draw_report_data(panel)
	elif not get_result_awards().is_empty():
		_draw_award_overview(panel, e)
	else:
		var cx: float = w * 0.5
		var title_k := 1.0 + (0.22 * (1.0 - e) if victory else 0.0)
		_text(_result_title_text(), Vector2(cx, panel.position.y + 96.0 * s), 64.0 * s * title_k, _result_color, 1, panel.size.x - 40.0 * s)
		_text(_result_reason_text(), Vector2(cx, panel.position.y + 150.0 * s), 30.0 * s, WHITE, 1, panel.size.x - 40.0 * s)
		var t: int = int(_result_time)
		_text(Loc.t("battle.result.time", {"time": "%02d:%02d" % [int(t / 60.0), t % 60]}), Vector2(cx, panel.position.y + 194.0 * s), 24.0 * s, MUTED, 1, panel.size.x - 40.0 * s)
		# 2v2：队伍结果 + 双方剩余宝可梦数
		var team_line := get_result_team_text()
		if team_line != "":
			_text(team_line, Vector2(cx, panel.position.y + 232.0 * s), 26.0 * s, _result_color.lightened(0.25), 1, panel.size.x - 40.0 * s)
		var report := get_result_report_text()
		if report != "":
			_text(report, Vector2(cx, panel.position.y + 282.0 * s), 24.0 * s, WHITE, 1, panel.size.x - 36.0 * s)
		var advice := get_result_advice_text()
		if advice != "":
			_text(advice, Vector2(cx, panel.position.y + 332.0 * s), 23.0 * s, GOLD, 1, panel.size.x - 36.0 * s)
	var details := get_result_details_rect()
	draw_rect(details, BUTTON_BG)
	draw_rect(details, GOLD, false, 2.0 * s)
	_text_box(Loc.t("battle.result.overview" if _report_open else "battle.result.details"), details.get_center().x, details.position.y + 9.0 * s, details.size.y - 14.0 * s, 24.0 * s, GOLD, details.size.x - 16.0 * s)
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
		var fs: float = 24.0 if waiting else 32.0
		var col := WHITE
		if waiting:
			col = Color(GOLD, 0.6 + 0.4 * sin(_clock * 4.0))
		_text_box(label, r.get_center().x, r.position.y + 18.0 * s, r.size.y - 26.0 * s, fs * s, col, r.size.x - 16.0 * s)
	draw_set_transform_matrix(Transform2D.IDENTITY)


# ---------------------------------------------------------------- 文字排版

func _min_local_px() -> int:
	return ceili(float(MIN_FONT_PX) / _phys - 0.001)


func _note_px(px: int) -> void:
	_min_font_px = mini(_min_font_px, roundi(float(px) * _phys))


# 单行文字缩到字号下限后能否不省略地放进 max_width
func _fits_line(value: String, max_width: float) -> bool:
	return _font.get_string_size(BattleText.shown(_font, value), HORIZONTAL_ALIGNMENT_LEFT, -1, _min_local_px()).x <= max_width


# 单行文字。align: 0 左对齐 / 1 居中 / 2 右对齐；超过 max_width 时按比例缩小字号（不低于物理 MIN_FONT_PX），
# 仍放不下时截断加省略号。返回实际绘制宽度。
func _text(value: String, at: Vector2, font_size: float, color: Color, align: int = 0, max_width: float = -1.0) -> float:
	return _text_impl(value, at, font_size, color, align, max_width, 0)


# 居中、带深色描边的单行文字（HP 条内的数值等）
func _text_outlined(value: String, at: Vector2, font_size: float, color: Color, max_width: float) -> float:
	return _text_impl(value, at, font_size, color, 1, max_width, maxi(1, roundi(font_size * 0.1)))


func _text_impl(raw: String, at: Vector2, font_size: float, color: Color, align: int, max_width: float, outline: int) -> float:
	if raw == "":
		return 0.0
	# 缺"→"字形时用占位字符排版，绘制时补画矢量箭头
	var value := BattleText.shown(_font, raw)
	var arrows := value != raw
	var floor_px := _min_local_px()
	var px: int = maxi(floor_px, roundi(font_size))
	var width: float = _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var shown := value
	if max_width > 0.0 and width > max_width:
		px = maxi(floor_px, int(floor(float(px) * max_width / width)))
		width = _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if width > max_width:
			shown = _ellipsize(value, px, max_width)
			width = _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			_note_ellipsis(value)
	if max_width > 0.0 and width > max_width + 0.5:
		_overflow_count += 1
	var x: float = at.x
	if align == 1:
		x -= width * 0.5
	elif align == 2:
		x -= width
	_note_px(px)
	BattleText.draw_text(self, _font, Vector2(x, at.y), shown, px, color, arrows, outline, Color(0.04, 0.06, 0.08, 0.9))
	return width


func _note_ellipsis(value: String) -> void:
	_ellipsis_count += 1
	if _ellipsized.size() < 16 and not _ellipsized.has(value):
		_ellipsized.append(value)


func _ellipsize(value: String, px: int, max_width: float) -> String:
	var n := value.length()
	while n > 1:
		n -= 1
		var cand := value.substr(0, n).strip_edges() + "…"
		if _font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
			return cand
	return "…"


# 多行文字框：在 [top, top + box_h] 内最多 2 行（按空格断词，中文按字），先换行、再缩小（不低于下限）、最后省略号。
# align 1 = 以 x 为中心，0 = 以 x 为左边。
func _text_box(raw: String, x: float, top: float, box_h: float, font_size: float, color: Color, max_width: float, align: int = 1) -> void:
	if raw == "":
		return
	var value := BattleText.shown(_font, raw)
	var arrows := value != raw
	var floor_px := _min_local_px()
	var px: int = maxi(floor_px, roundi(font_size))
	var lines: Array[String] = [value]
	if _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > max_width:
		lines = _wrap_two(value, px, max_width)
	# 两行时字号受框高限制
	var line_h_k := 1.15
	if lines.size() > 1:
		px = maxi(floor_px, mini(px, int(floor(box_h / (2.0 * line_h_k)))))
		lines = _wrap_two(value, px, max_width)
	# 仍有行放不下：逐步缩小
	var widest := 0.0
	for ln in lines:
		widest = maxf(widest, _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	while widest > max_width and px > floor_px:
		px -= 1
		lines = _wrap_two(value, px, max_width) if lines.size() > 1 else lines
		widest = 0.0
		for ln in lines:
			widest = maxf(widest, _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	var n := lines.size()
	var lh: float = float(px) * line_h_k
	var block_h: float = lh * float(n)
	var y0: float = top + (box_h - block_h) * 0.5 + float(px) * 0.9
	for i in n:
		var ln: String = lines[i]
		var wln := _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if wln > max_width:
			ln = _ellipsize(ln, px, max_width)
			wln = _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			_note_ellipsis(value)
		if wln > max_width + 0.5:
			_overflow_count += 1
		var lx: float = x - wln * 0.5 if align == 1 else x
		_note_px(px)
		BattleText.draw_text(self, _font, Vector2(lx, y0 + lh * float(i)), ln, px, color, arrows)


# 拆成最多两行：有空格时在最接近中点且第一行放得下的空格处断开；否则（中文）按字数尽量填满第一行
func _wrap_two(value: String, px: int, max_width: float) -> Array[String]:
	var out: Array[String] = []
	if _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
		out.append(value)
		return out
	var words := value.split(" ", false)
	if words.size() >= 2:
		var best_i := -1
		for i in range(1, words.size()):
			var first := " ".join(words.slice(0, i))
			if _font.get_string_size(first, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
				best_i = i
		if best_i < 0:
			best_i = 1
		out.append(" ".join(words.slice(0, best_i)))
		out.append(" ".join(words.slice(best_i)))
		return out
	var n := value.length()
	var cut := int(n / 2.0)
	for i in range(n - 1, 0, -1):
		if _font.get_string_size(value.substr(0, i), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
			cut = i
			break
	# 尽量均分两行（避免第二行只剩一两个字）
	cut = maxi(cut, 1)
	if n - cut < cut and float(n - cut) < float(cut) * 0.5:
		cut = maxi(1, int((n + 1) / 2.0))
	out.append(value.substr(0, cut))
	out.append(value.substr(cut))
	return out
