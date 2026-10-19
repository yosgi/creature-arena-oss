extends Control

# 战场画面演示（v3）：mock sim 驱动 ArenaView，模拟 HUD 占位的上下面板，并按时间轴演示拖拽预览。
# 运行：godot --path . res://tests/view_demo.tscn
# 截图：godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 150 res://tests/view_demo.tscn [-- 参数]
# 用户参数（放在 -- 之后）：
#   --viewer=opponent   以 opponent 视角显示（整体旋转 180°，本方在下方）
#   --remote            远程镜像模式：每 0.1 秒才把 mock 状态"快照"给画面，验证插值 / 外推
#   --placeholders      强制占位角色；--no-terrain-atlas 强制纯色地形
#   --locale=zh_CN|en   界面语言（默认 en）
# mock 演示脚本每 20 秒一轮：1.0 本方召唤伙伴、1.6 木桶预警（1 秒后落地）、2.6 对手进化、3.4 对手伙伴、4.2 对手护盾、
# 5.0 本方绝招、6.4 本方进化到最终阶段、7.0 生成专属牌（头顶"即将自动释放"倒计时 4 秒后自动释放）、8.0 木桶受击、
# 9.0 对手场地技能（草地）、9.8 木桶破坏（奖励飘字）、12.0 对手绝招 + 0.6 秒后换人（取消）、15.0 本方换人、17.0 本方护盾。
# 瞄准预览（观察者本方）：0.3–0.9 伙伴入场点、5.6–6.3 进化、13.0–14.4 绝招（先射程外红色，再拖到对手）。

const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const MockSim := preload("res://tests/view_mock_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const BASE := Color("17232f")
const PANEL := Color("17212b")
const PANEL_EDGE := Color("526373")
const WHITE := Color("f4f7f5")
const MUTED := Color("c4ced5")
const SNAPSHOT_INTERVAL := 0.1

var sim = null
var view: Node2D = null
var sprites = null
var viewer := "player"
var remote := false
var _field := Rect2()
var _scale := 1.0
var _t := 0.0
var _snap_acc := 0.0
var _mirror = null       # 远程模式：画面读取的"快照镜像"


# 远程模式下的极简镜像：只拷贝画面需要的只读字段（真实客户端用 BattleSim.load_snapshot）
class Mirror extends RefCounted:
	var config = null
	var units: Dictionary = {}
	var teams: Dictionary = {}
	var active: Dictionary = {}
	var partner: Dictionary = {}
	var barrels: Array = []
	var terrain := "neutral"
	var terrain_time_left := 0.0
	var projectiles: Array = []
	var telegraphs: Array = []
	var tick := 0

	func copy_from(src) -> void:
		config = src.config
		units = src.units      # 单位对象共享；位置由画面插值，直接共享即可模拟"快照到达"
		teams = src.teams
		active = src.active.duplicate()
		partner = src.partner.duplicate()
		barrels = src.barrels.duplicate(true)
		terrain = src.terrain
		terrain_time_left = src.terrain_time_left
		projectiles = src.projectiles.duplicate(true)
		telegraphs = src.telegraphs.duplicate(true)
		tick = src.tick


func _ready() -> void:
	get_viewport().transparent_bg = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var args := OS.get_cmdline_user_args()
	Loc.set_locale("en")
	for a in args:
		if a.begins_with("--viewer="):
			viewer = a.trim_prefix("--viewer=")
		elif a.begins_with("--locale="):
			Loc.set_locale(a.trim_prefix("--locale="))
	remote = args.has("--remote")
	sprites = SpriteLibrary.new()
	sprites.force_placeholders = args.has("--placeholders")
	sim = MockSim.new()
	view = ArenaView.new()
	view.name = "ArenaView"
	add_child(view)
	if args.has("--no-terrain-atlas"):
		view.get_terrain_renderer().use_atlas = false
	if remote:
		_mirror = Mirror.new()
		_mirror.copy_from(sim)
		view.setup(_mirror, sprites)
	else:
		view.setup(sim, sprites)
	view.set_viewer_side(viewer)
	view.set_remote_mode(remote)
	resized.connect(_layout)
	_layout()
	_dispatch()


func _layout() -> void:
	_scale = minf(size.x / 720.0, size.y / 1280.0)
	var top := 206.0 * _scale
	var bottom := 316.0 * _scale
	_field = Rect2(0, top, size.x, size.y - top - bottom)
	view.set_field_rect(_field)
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	sim.advance(delta)
	if remote:
		_snap_acc += delta
		if _snap_acc >= SNAPSHOT_INTERVAL:
			_snap_acc = 0.0
			_mirror.copy_from(sim)
	_dispatch()
	_update_aim()
	queue_redraw()


func _dispatch() -> void:
	for ev in sim.drain_events():
		view.handle_event(ev)


func _own_active():
	return sim.get_active_unit(viewer)


func _foe_active():
	return sim.get_active_unit(sim.other_side(viewer))


# 时间轴上的拖拽预览演示（只调用 set_aim_preview，不出牌；真正出牌由 mock 脚本完成）。瞄准者为观察者本方在场单位。
func _update_aim() -> void:
	var cyc := fmod(_t, 20.0)
	var me = _own_active()
	var foe = _foe_active()
	if me == null or foe == null:
		view.set_aim_preview({})
		return
	if cyc >= 0.3 and cyc < 0.9:
		var bench: Array = sim.get_partner_targets(viewer)
		view.set_aim_preview({"kind": "partner", "unit_id": str(bench[0]) if not bench.is_empty() else "", "valid": true})
	elif cyc >= 5.6 and cyc < 6.3:
		view.set_aim_preview({"kind": "evolve", "unit_id": me.id, "valid": true})
	elif cyc >= 13.0 and cyc < 14.4:
		var k := (cyc - 13.0) / 1.4
		var far: Vector2 = me.position + (foe.position - me.position).normalized() * 380.0 + Vector2(-60, 0)
		var pt: Vector2 = far.lerp(foe.position, clampf(k * 1.6 - 0.3, 0.0, 1.0))
		var ok: bool = k > 0.5
		view.set_aim_preview({"kind": "signature", "point": pt, "unit_id": me.id, "valid": ok, "reason_text": "" if ok else Loc.t("battle.short.insufficient_pokeballs")})
	else:
		view.set_aim_preview({})


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BASE)
	var font := Loc.font()
	var s := _scale
	draw_rect(Rect2(0, 0, size.x, _field.position.y), PANEL)
	draw_line(Vector2(0, _field.position.y), Vector2(size.x, _field.position.y), PANEL_EDGE, 3 * s)
	var y2 := _field.end.y
	draw_rect(Rect2(0, y2, size.x, size.y - y2), PANEL)
	draw_line(Vector2(0, y2), Vector2(size.x, y2), PANEL_EDGE, 3 * s)
	var fs := maxi(20, roundi(26 * s))
	draw_string(font, Vector2(18 * s, 60 * s), "VIEW DEMO v3  %.1fs  %s  %s" % [sim.elapsed, viewer.to_upper(), Loc.get_locale()], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, WHITE)
	var mode := "PLACEHOLDER" if sprites.force_placeholders else "ASSETS"
	draw_string(font, Vector2(18 * s, 110 * s), "%s  |  %s%s" % [Loc.t("battle.hud.field", {"field": sim.terrain}), mode, "  |  REMOTE" if remote else ""], HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(20, roundi(22 * s)), MUTED)
	draw_string(font, Vector2(18 * s, y2 + 60 * s), "MOCK SIM v3 - NO HUD", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(20, roundi(22 * s)), MUTED)
