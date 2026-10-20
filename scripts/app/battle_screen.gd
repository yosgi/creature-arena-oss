extends Control

# 战斗屏：持有 ArenaView + BattleHud，接受一个会话对象（solo_session.gd 或 remote_session.gd）。
# - 会话的 update(delta) 由 app_main 每帧调用；本屏每帧 drain_events 并分发给画面与 HUD。
# - 视角：把会话的 viewer_side 原样交给 view.set_viewer_side / hud.setup(sim, viewer_side)。1v1 为 player / opponent；
#   2v2 为本席位 side（a1 / a2 / b1 / b2，来自服务端），画面与 HUD 按 sim.team_of(viewer_side) 翻转（B 队观察者旋转 180°）。
# - 远程会话开启 view.set_remote_mode(true)（单位插值、投射物外推）。
# - HUD 信号：card_play_requested → session.play_card；restart_requested → session.rematch；
#   exit_requested → session.leave；会话 rematch_rejected（重赛被拒）→ 重新 set_result_actions，"再来一局"恢复可按；ui_sound(ui_id) → sfx.play_ui；settings_requested → 本屏 settings_requested
#   （app_main 弹出设置覆盖层，不暂停战斗时钟）。会话横幅 → hud.set_status_banner；语言切换时重新取横幅文案。
# - 音效：每个分发给画面 / HUD 的已结算事件同时交给 sfx.play_event(ev, viewer_side)（battle_ended 带 winner_team 时按观察者队伍判断胜负）；
#   事件时间落后当前 sim 时间超过 SFX_STALE_SECONDS（切后台回来、重连后补到的旧事件）只更新画面，不补播声音。
# 用法：（可选）设置 sfx，add_child 之后调用 setup(session, sprites)。

const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

signal settings_requested()

const BACKGROUND := Color("17232f")
const SFX_STALE_SECONDS := 0.75

# 测试钩子：替换画面 / HUD 的构造（无效时使用真实 ArenaView / BattleHud）
var view_factory: Callable
var hud_factory: Callable

var session = null
var sprites = null
var arena_view = null           # ArenaView（Node2D）
var hud = null                  # BattleHud（Control）
var sfx = null                  # sfx_player.gd（可空：无音频时战斗照常）


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_session, p_sprites) -> void:
	session = p_session
	sprites = p_sprites
	arena_view = view_factory.call() if view_factory.is_valid() else ArenaView.new()
	arena_view.name = "ArenaView"
	add_child(arena_view)
	hud = hud_factory.call() if hud_factory.is_valid() else BattleHud.new()
	hud.name = "BattleHud"
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	hud.card_play_requested.connect(_on_card_play_requested)
	hud.restart_requested.connect(_on_restart_requested)
	hud.exit_requested.connect(_on_exit_requested)
	hud.layout_changed.connect(_on_layout_changed)
	# v3 HUD 新信号；旧 HUD / 测试替身没有时跳过
	if hud.has_signal("ui_sound"):
		hud.connect("ui_sound", _on_hud_ui_sound)
	if hud.has_signal("settings_requested"):
		hud.connect("settings_requested", _on_hud_settings_requested)
	session.sim_changed.connect(_bind_sim)
	session.banner_changed.connect(_on_banner_changed)
	if session.has_signal("rematch_rejected"):
		session.connect("rematch_rejected", _on_rematch_rejected)
	_bind_sim()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _process(_delta: float) -> void:
	_dispatch_events()


# 语言切换：只刷新文案（横幅由会话按 key 重新生成），不触碰 sim、手牌或房间凭证
func _on_locale_changed(_locale: String) -> void:
	if hud != null and session != null:
		hud.set_status_banner(str(session.get_banner()))


# 新 sim（开局 / 重赛）：重新装配画面与 HUD
func _bind_sim() -> void:
	if session == null or session.sim == null:
		return
	var sim = session.sim
	var side: String = str(session.viewer_side)
	var remote: bool = session.is_remote()
	arena_view.set_viewer_side(side)
	arena_view.set_remote_mode(remote)
	arena_view.setup(sim, sprites)
	hud.setup(sim, side)
	hud.set_arena_view(arena_view)
	_apply_result_actions(remote)
	arena_view.set_field_rect(hud.get_field_rect())
	hud.set_status_banner(str(session.get_banner()))


func _dispatch_events() -> void:
	if session == null or session.sim == null:
		return
	var events: Array = session.drain_events()
	if events.is_empty():
		return
	var now: float = float(session.sim.elapsed) if "elapsed" in session.sim else 0.0
	var side: String = str(session.viewer_side)
	for ev in events:
		arena_view.handle_event(ev)
		hud.handle_event(ev)
		if sfx != null and ev is Dictionary and _sfx_fresh(ev as Dictionary, now):
			sfx.play_event(_sfx_event(ev as Dictionary, side), side)


# 音效规则（data/sfx_config.json）用 battle_ended.winner 与观察者 side 比较判断胜利；2v2 的 winner 是队伍 id。
# 事件带 winner_team 时改按观察者所在队伍判断：本队获胜 → winner 换成观察者 side（只影响交给音效的副本）。
func _sfx_event(ev: Dictionary, side: String) -> Dictionary:
	if str(ev.get("type", "")) != "battle_ended":
		return ev
	var wt: Variant = ev.get("winner_team", "")
	if not wt is String or str(wt) == "" or str(wt) == "draw":
		return ev
	var my_team := _viewer_team(side)
	if my_team == "":
		return ev
	var out := ev.duplicate()
	out["winner"] = side if str(wt) == my_team else str(wt)
	return out


func _viewer_team(side: String) -> String:
	if session == null:
		return ""
	var s = session.sim
	if s != null and s.has_method("team_of"):
		var t: Variant = s.team_of(side)
		if t is String and str(t) != "":
			return str(t)
	if session.has_method("get_my_team"):
		return str(session.get_my_team())
	return ""


# 事件是否足够新以播放声音（没有时间戳的事件视为新）
static func _sfx_fresh(ev: Dictionary, now: float) -> bool:
	if not ev.has("time"):
		return true
	return now - float(ev["time"]) <= SFX_STALE_SECONDS


# 结算覆盖层按钮：单人 REMATCH / MENU，双人 REMATCH（投票）/ LEAVE。
func _apply_result_actions(remote: bool) -> void:
	if hud.has_method("set_result_actions"):
		hud.call("set_result_actions", "duo" if remote else "solo")


func _on_card_play_requested(card_id: String, target: Dictionary) -> void:
	session.play_card(card_id, target)
	# 单人会话出牌后立即产生事件，同帧分发，反馈不延迟一帧
	_dispatch_events()


func _on_restart_requested() -> void:
	session.rematch()


# 重赛投票未成功（被拒 / 未连接）：重新设置结算按钮，HUD 的"再来一局"恢复可按（set_result_actions 会清除已投票状态）
func _on_rematch_rejected(_reason: String) -> void:
	if hud != null and session != null:
		_apply_result_actions(session.is_remote())


func _on_exit_requested() -> void:
	session.leave()


func _on_hud_ui_sound(ui_id: String) -> void:
	if sfx != null:
		sfx.play_ui(ui_id)


func _on_hud_settings_requested() -> void:
	settings_requested.emit()


func _on_layout_changed(field_rect: Rect2) -> void:
	if arena_view != null:
		arena_view.set_field_rect(field_rect)


func _on_banner_changed(text: String) -> void:
	if hud != null:
		hud.set_status_banner(text)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
