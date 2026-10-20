extends Node2D

# 战场画面（v3）：把 480×576 世界等比缩放居中进 HUD 给出的战场矩形（四周深色留边），
# 每帧读 sim 状态绘制地形、单位（主战 + 伙伴）、木桶、非追踪投射物、绝招预警、护盾、状态，并消费事件触发一次性反馈。
# v3 增量：删除固定障碍物；木桶（落点预警阴影与倒计时 → 空投落地 → HP 条 → 受击闪烁 → 破坏碎片 + 奖励飘字图标）；
# 伙伴（虚线描边 + 徽章 + 助战剩余时间环、入场 / 退场特效、伙伴技能演出 volley / dash / guard / heal）；
# 进化（阶段星标、进化爆发与短暂光环、缺进化形态图时保持原图）；状态图标与持续表现、治疗绿色飘字、场地技能的地形变化；
# 职业徽章；满级主战在手动优先窗口内头顶"即将自动释放"倒计时（自动释放走同一套预警演出）。
# 所有玩家可见文字经 Loc（scripts/ui/battle_text.gd），字体一律 Loc.font()；切换语言时重绘（飘字按 key 渲染）。
#
# 坐标：
#   世界坐标 —— sim 中的坐标（原点左上，player 在下方）。
#   显示坐标 —— World 节点内部使用的坐标。viewer_side == "opponent" 时 = arena_size - 世界坐标
#                （绕战场中心旋转 180°），使本方永远在屏幕下方；否则与世界坐标相同。
#   屏幕坐标 —— 本节点局部坐标（与 HUD 局部坐标一致）。screen = view_origin + 显示坐标 × view_scale。
#   精灵、HP 条、文字不随视角旋转（只旋转位置与朝向），所以翻转在数据层做，而不是旋转 World 节点。
#
# 节点结构（全部在 setup 前自动创建）：
#   ArenaView (本节点，屏幕坐标；_draw 画留边)
#   ├─ World (Node2D，position/scale = 显示→屏幕变换，叠加屏幕震动偏移)
#   │   ├─ Terrain (terrain_renderer.gd，nearest)
#   │   ├─ Units (绝招预警、木桶预警、瞄准预览、前摇范围、阴影、木桶、精灵、护盾、状态、投射物、HP 条 / 徽章，nearest)
#   │   ├─ Effects (effect_layer.gd，linear)
#   │   └─ PixelEffects (effect_layer.gd，nearest：绝招结算、护盾序列帧)
#   ├─ Overlay (屏幕坐标：伤害飘字、施放者头顶招式名、自动绝招倒计时、木桶倒计时、瞄准标签)
#   └─ Flash (屏幕坐标：绝招结算的短促全屏闪光，只覆盖战场矩形)
#
# 公开接口（见 docs/battle_contract.md「画面、HUD、应用层接口」）：setup(sim, sprites)、set_field_rect(rect)、
# set_viewer_side(side)、world_to_screen(p)、screen_to_world(p)、handle_event(ev)、set_aim_preview(preview)、
# set_remote_mode(on)。sim 按鸭子类型访问契约中的公开字段（v3：partner、barrels、单位 v3 字段）。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const TerrainRenderer := preload("res://scripts/view/terrain_renderer.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const MARGIN_COLOR := Color("0d151c")
const ALLY_COLOR := TeamView.SELF          # 观察者本人
const MATE_COLOR := TeamView.MATE          # 2v2 队友
const ENEMY_COLOR := TeamView.ENEMY        # 敌队
const ALLY_TELEGRAPH := Color("4fc3f7")
const ALLY_TELEGRAPH_EDGE := Color("e8fbff")
const ENEMY_TELEGRAPH := Color("ff1e3c")
const ENEMY_TELEGRAPH_EDGE := Color("ffd23f")
const INVALID_COLOR := Color("ff3b30")
const AIM_COLOR := Color("ffe14d")
const SHIELD_COLOR := Color("8fe3ff")
const PARTNER_ALLY := TeamView.PARTNER_TEAM     # 本队伙伴描边 / 徽章
const PARTNER_ENEMY := TeamView.PARTNER_ENEMY   # 敌队伙伴
const HEAL_COLOR := Color("7dff9a")
const GOLD := Color("f4cb61")
const WOOD := Color("a8743f")
const WOOD_DARK := Color("6b4423")
const BARREL_WARN := Color("ffd23f")
const BARREL_DROP_TIME := 0.28      # 落地动画时长
const BARREL_FLASH_TIME := 0.14
const TYPE_COLORS := {
	"normal": Color("efe6d2"),
	"fire": Color("ff8a3d"),
	"water": Color("4aa8ff"),
	"grass": Color("6cd36c"),
	"electric": Color("ffe14d"),
	"bug": Color("a8e04f"),
	"poison": Color("be67df"),
	"ground": Color("c79a63"),
	"rock": Color("b5aa8a"),
	"fighting": Color("f2795d"),
	"psychic": Color("ff7dc7"),
	"ghost": Color("a58beb"),
	"fairy": Color("ffb6df"),
}
const TERRAIN_COLORS := {
	"neutral": Color("e0c08f"),
	"grass": Color("8fe36a"),
	"water": Color("7fd6ff"),
}
const SHIELD_VFX := "res://assets/effects/spells/pixelart_shield.png"
const PROJECTILE_SIZE := 40.0       # 投射物显示边长（世界单位）
const PROJECTILE_FPS := 14.0
const MELEE_VFX_SIZE := 78.0
const BODY_HEIGHT := 22.0           # 身体中心相对脚底的高度，用于特效/飘字定位
const TEXT_LIFE := 0.95
const TEXT_RISE := 46.0             # 飘字上升距离（基准像素）
const MAX_TEXTS := 24
const GHOST_LIFE := 0.4
const MIN_TEXT_PX := 10             # 屏幕文字下限（物理像素）
const EXTRAPOLATE_MAX := 0.35       # 远程模式投射物外推上限（秒），防止快照长时间不到时飞出太远
const SHAKE_LIFE := 0.35
const SHAKE_AMP := 9.0              # 基准像素（随 view_scale / 1.5 缩放）
const FLASH_LIFE := 0.16
const FLASH_ALPHA := 0.5
const BIG_TEXT_LIFE := 1.0
const CROWDED_DENSITY := 0.6        # 2v2 / 同屏 5 个以上单位时的特效密度
const LABEL_GAP := 4.0              # 标签避让的最小间距（屏幕像素）

var sim = null
var sprites = null                  # SpriteLibrary 实例
var field_rect := Rect2(0, 166, 720, 868)
var arena_size := Vector2(480, 576)
var tile_size := 32.0
var view_scale := 1.0
var view_origin := Vector2.ZERO
var viewer_side := "player"
var remote_mode := false

var _flip := false
var _cfg: Dictionary = {}
var _moves: Dictionary = {}
var _creatures: Dictionary = {}
var _auto_window := 4.0            # cards.signature.manual_priority_window
var _partner_duration := 8.0
var _barrel_radius := 16.0
# 木桶本地副本：id -> {pos(世界), state, time_left, sim_tl, warn, hp, max_hp, shown_hp, flash, land_t, wobble, seen}
var _barrels: Dictionary = {}
var _partner_fx_at: Dictionary = {}   # unit_id -> _time（伙伴入场特效去重：partner_summoned 与 unit_spawned 都可能到达）
var _time := 0.0
var _world: Node2D
var _terrain: Node2D
var _units_layer: Node2D
var _fx: Node2D
var _pfx: Node2D
var _overlay: Node2D
var _flash_node: Node2D
var _views: Dictionary = {}         # unit_id -> UnitView
var _order: Array = []              # 复用的绘制顺序数组
var _ghosts: Array[Dictionary] = []
var _texts: Array[Dictionary] = []
var _cone := PackedVector2Array()
var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
# 绝招预警本地副本：id -> {data(世界坐标字典), time_left, sim_tl, seen, gone, gone_t}。
# sim 中消失（seen 后缺席）的条目标记 gone 并保留 1 秒不绘制：远程模式下快照可能先于 signature_resolved 事件到达。
var _tele: Dictionary = {}
# 远程投射物外推：id -> {pos(上次快照世界坐标), age}
var _proj_track: Dictionary = {}
var _aim: Dictionary = {}
var _aim_shape: Dictionary = {}     # 最近一次计算的绝招瞄准区域（世界坐标），供测试核对
var _shake_t := 0.0
var _shake_amp := 0.0
var _flash_t := 0.0
var _flash_color := Color.WHITE
var _min_text_px := 9999
var _phys := 1.0                    # Overlay 本地像素 → 物理像素
var _rel_cache: Dictionary = {}     # side -> self / mate / enemy（观察者关系，setup / 换视角时清空）
var _density_override := -1.0       # <0 自动（2v2 / 拥挤时降级），否则固定密度
var _labels: Array = []             # 最近一帧实际绘制的头顶 / 脚下标签：[{rect, text, prio, kind}]


func _init() -> void:
	_ensure_nodes()


func _ready() -> void:
	_ensure_nodes()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


# 切换语言：飘字 / 标签都在绘制时按 key 解析，这里只需重绘
func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _on_locale_changed(_code: String) -> void:
	_queue_all()


func _ensure_nodes() -> void:
	if _world != null:
		return
	_world = Node2D.new()
	_world.name = "World"
	add_child(_world)
	_terrain = TerrainRenderer.new()
	_terrain.name = "Terrain"
	_world.add_child(_terrain)
	_units_layer = Node2D.new()
	_units_layer.name = "Units"
	_units_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_units_layer.draw.connect(_draw_units)
	_world.add_child(_units_layer)
	_fx = EffectLayer.new()
	_fx.name = "Effects"
	_world.add_child(_fx)
	_pfx = EffectLayer.new()
	_pfx.name = "PixelEffects"
	_pfx.pixel = true
	_world.add_child(_pfx)
	_overlay = Node2D.new()
	_overlay.name = "Overlay"
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_flash_node = Node2D.new()
	_flash_node.name = "Flash"
	_flash_node.draw.connect(_draw_flash)
	add_child(_flash_node)
	_cone.resize(14)


# ---------------------------------------------------------------- 公开接口

func setup(p_sim, p_sprites) -> void:
	_ensure_nodes()
	sim = p_sim
	sprites = p_sprites if p_sprites != null else SpriteLibrary.new()
	_cfg = _config_dict()
	_moves = _cfg.get("moves", {})
	_creatures = _cfg.get("creatures", {})
	var arena: Dictionary = _cfg.get("arena", {})
	var size_arr: Array = arena.get("size", [480, 576])
	if size_arr.size() >= 2:
		arena_size = Vector2(float(size_arr[0]), float(size_arr[1]))
	tile_size = float(arena.get("tile", 32))
	var cards: Dictionary = _cfg.get("cards", {})
	_auto_window = float((cards.get("signature", {}) as Dictionary).get("manual_priority_window", 4.0))
	_partner_duration = float((cards.get("partner", {}) as Dictionary).get("duration", 8.0))
	_barrel_radius = float((_cfg.get("barrels", {}) as Dictionary).get("radius", 16.0))
	_rel_cache.clear()
	_flip = TeamView.viewer_flipped(sim, viewer_side)
	_setup_terrain()
	_fx.arena_rect = Rect2(Vector2.ZERO, arena_size)
	_fx.clear()
	_pfx.arena_rect = Rect2(Vector2.ZERO, arena_size)
	_pfx.clear()
	_views.clear()
	_ghosts.clear()
	_texts.clear()
	_tele.clear()
	_proj_track.clear()
	_barrels.clear()
	_partner_fx_at.clear()
	_aim = {}
	_aim_shape = {}
	_shake_t = 0.0
	_flash_t = 0.0
	_time = 0.0
	_sync_units(0.0)
	_apply_layout()


func set_field_rect(rect: Rect2) -> void:
	field_rect = rect
	_apply_layout()


# 观察者所在队伍为 B（1v1 的 opponent、2v2 的 b1 / b2）：整体绕战场中心旋转 180° 显示（本队永远在下方）。
# 可在 setup 之前调用（按席位名推断队伍），setup 时再按 sim.team_of 校正。
func set_viewer_side(side: String) -> void:
	viewer_side = side if side != "" else "player"
	_rel_cache.clear()
	var want := TeamView.viewer_flipped(sim, viewer_side)
	if want == _flip:
		return
	_flip = want
	_setup_terrain()
	# 已有画面状态全部换算到新显示坐标
	for uid in _views:
		var v = _views[uid]
		v.flip = _flip
		v.snap_to(arena_size - v.position)
		v.dir = (int(v.dir) + 4) % 8
	_ghosts.clear()
	_texts.clear()
	_fx.clear()
	_pfx.clear()
	_queue_all()


func is_flipped() -> bool:
	return _flip


# 远程镜像模式：单位显示位置指数逼近快照位置，投射物按 velocity 外推到下一个快照
func set_remote_mode(on: bool) -> void:
	remote_mode = on
	for uid in _views:
		_views[uid].remote = on
	_proj_track.clear()


func world_to_screen(p: Vector2) -> Vector2:
	return view_origin + to_display(p) * view_scale


func screen_to_world(p: Vector2) -> Vector2:
	return to_display((p - view_origin) / maxf(view_scale, 0.0001))


# 世界 ↔ 显示（翻转是对合变换，两个方向相同）
func to_display(p: Vector2) -> Vector2:
	return arena_size - p if _flip else p


func dir_to_display(v: Vector2) -> Vector2:
	return -v if _flip else v


# 当前战场在屏幕上的实际矩形（不含留边）
func get_arena_screen_rect() -> Rect2:
	return Rect2(view_origin, arena_size * view_scale)


# 拖拽瞄准预览：{} 清除；{kind, point(世界), unit_id, valid}，可选 arg（地形 id）、move_id（绝招，缺省取单位的绝招）
func set_aim_preview(preview: Dictionary) -> void:
	_aim = preview.duplicate()
	_aim_shape = {}
	if str(_aim.get("kind", "")) == "signature":
		_aim_shape = _compute_aim_shape(_aim)
	if _units_layer != null:
		_units_layer.queue_redraw()
		_overlay.queue_redraw()


func get_aim_preview() -> Dictionary:
	return _aim


# 绝招瞄准区域（世界坐标），与契约结算一致；没有预览或不是绝招时为 {}
func get_aim_shape() -> Dictionary:
	return _aim_shape


# 契约「绝招结算」的区域计算：circle 中心 = 目标点（距施放者超过 range 截到 range）；
# line 起点 = 施放者位置，方向指向目标点，长度 = range。目标点与施放者重合时方向取 fallback_dir。
static func signature_area(caster_pos: Vector2, point: Vector2, move: Dictionary, fallback_dir: Vector2 = Vector2.UP) -> Dictionary:
	var shape: String = str(move.get("shape", "circle"))
	var rng: float = float(move.get("range", 200.0))
	var to := point - caster_pos
	var dir := to.normalized() if to.length() > 0.001 else fallback_dir.normalized()
	var out := {"shape": shape, "origin": caster_pos, "direction": dir, "range": rng}
	if shape == "line":
		out["length"] = rng
		out["width"] = float(move.get("width", 48.0))
		out["center"] = caster_pos + dir * rng * 0.5
		out["radius"] = 0.0
	else:
		out["center"] = point if to.length() <= rng else caster_pos + dir * rng
		out["radius"] = float(move.get("radius", 64.0))
		out["length"] = 0.0
		out["width"] = 0.0
	return out


func get_unit_view(unit_id: String):
	return _views.get(unit_id)


# 单位当前显示位置（世界坐标，含远程插值）
func get_unit_display_position(unit_id: String) -> Vector2:
	var v = _views.get(unit_id)
	if v == null:
		var u = _unit(unit_id)
		return _vec(u.position) if u != null else Vector2.ZERO
	return to_display(v.position)


# 单位当前在屏幕上的脚底位置（HUD 用于拖拽目标判定）
func get_unit_screen_position(unit_id: String) -> Vector2:
	return world_to_screen(get_unit_display_position(unit_id))


# 木桶：正在显示（预警或落地）的 id
func get_barrel_ids() -> Array:
	return _barrels.keys()


# 木桶本地显示状态（测试用）：{state, time_left, hp, max_hp, pos}；不存在返回 {}
func get_barrel_state(barrel_id: String) -> Dictionary:
	var b: Dictionary = _barrels.get(barrel_id, {})
	if b.is_empty():
		return {}
	return {"state": b["state"], "time_left": b["time_left"], "hp": b["hp"], "max_hp": b["max_hp"], "pos": b["pos"]}


# 木桶落点在屏幕上的位置（含视角翻转）；不存在时返回 null
func get_barrel_screen_position(barrel_id: String):
	var b: Dictionary = _barrels.get(barrel_id, {})
	if b.is_empty():
		return null
	return world_to_screen(b["pos"])


# 满级主战的自动绝招倒计时：>0 = 手动优先窗口剩余秒；0 = 窗口已过、等待合法目标；-1 = 不适用
func get_auto_countdown(unit_id: String) -> float:
	var u = _unit(unit_id)
	var v = _views.get(unit_id)
	if u == null or v == null:
		return -1.0
	if _active_id(str(u.side)) != unit_id or not bool(u.is_on_field()) or str(u.state) == "channeling" or str(u.state) == "entering":
		return -1.0
	if v.max_stage <= 1 or v.evolution_stage < v.max_stage:
		return -1.0
	if v.signature_charge < 0.999 or v.signature_cooldown > 0.0:
		return -1.0
	return maxf(0.0, _auto_window - v.sig_ready_t)


# 投射物当前显示位置（世界坐标，远程模式含外推）；不存在时返回 null
func get_projectile_display_position(projectile_id: String):
	var projs = sim.get("projectiles") if sim != null else null
	if not (projs is Array):
		return null
	for p in projs:
		if p is Dictionary and str((p as Dictionary).get("id", "")) == projectile_id:
			return _projectile_world_pos(p)
	return null


# 特效密度：d <= 0 恢复自动（2v2 或同屏 5 个以上单位时降到 CROWDED_DENSITY），否则固定为 d（0.3–1.0，低端机可调低）
func set_effect_density(d: float) -> void:
	_density_override = clampf(d, 0.3, 1.0) if d > 0.0 else -1.0


func get_effect_density() -> float:
	return _fx.density


func _crowded() -> bool:
	if TeamView.is_team_mode(sim):
		return true
	var n := 0
	for uid in _views:
		var v = _views[uid]
		if v.visible and v.is_drawable() and v.faint_time < 0.0:
			n += 1
	return n >= 5


func get_terrain_renderer() -> Node2D:
	return _terrain


func get_effect_layer() -> Node2D:
	return _fx


func get_pixel_effect_layer() -> Node2D:
	return _pfx


func floating_text_count() -> int:
	return _texts.size()


# 正在显示的绝招预警 id
func get_telegraph_ids() -> Array:
	var out: Array = []
	for id in _tele:
		if not bool((_tele[id] as Dictionary)["gone"]):
			out.append(id)
	return out


func get_shake_strength() -> float:
	return _shake_amp * (_shake_t / SHAKE_LIFE) if _shake_t > 0.0 else 0.0


func get_flash_alpha() -> float:
	return FLASH_ALPHA * (_flash_t / FLASH_LIFE) if _flash_t > 0.0 else 0.0


# 自上次调用以来绘制过的最小屏幕字号（物理像素，测试用），调用后重置
func take_min_text_px() -> int:
	var v := _min_text_px
	_min_text_px = 9999
	return v


func handle_event(ev: Dictionary) -> void:
	if sim == null:
		return
	var t: String = str(ev.get("type", ""))
	match t:
		"unit_spawned":
			var uid0: String = str(ev.get("unit_id", ""))
			var v = _ensure_view(uid0)
			if v != null:
				# 换回曾下场的单位时，视图缓存的是旧位置；以事件中的出生点为准
				if ev.has("position"):
					v.snap_to(to_display(_vec(ev["position"])))
				v.start_enter()
				var u0 = _unit(uid0)
				if bool(ev.get("is_partner", false)) or (u0 != null and bool(_ug(u0, "is_partner", false))):
					_partner_enter_fx(v)
				else:
					_fx.spawn_beam(v.position, _side_color(v.side))
					_fx.spawn_ring(v.position, 8.0, 46.0, _side_color(v.side), 4.0, 0.45, 0.45)
		"partner_summoned":
			_on_partner_summoned(ev)
		"partner_skill_used":
			_on_partner_skill(ev)
		"partner_returned":
			_on_partner_returned(ev)
		"evolved":
			_on_evolved(ev)
		"status_applied":
			_on_status_applied(ev)
		"skill_used":
			_on_skill_used(ev)
		"barrel_warning":
			_on_barrel_warning(ev)
		"barrel_landed":
			_on_barrel_landed(ev)
		"barrel_damaged":
			_on_barrel_damaged(ev)
		"barrel_broken":
			_on_barrel_broken(ev)
		"attack_started":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.on_attack_started(str(ev.get("move_id", "")), str(ev.get("target_id", "")), float(ev.get("windup", 0.4)))
		"projectile_launched":
			var from: Vector2 = to_display(_vec(ev.get("from", Vector2.ZERO)))
			var col := _move_color(str(ev.get("move_id", "")))
			_fx.spawn_ring(from + Vector2(0, -BODY_HEIGHT), 4.0, 20.0, col, 3.0, 0.2)
		"projectile_ended":
			_on_projectile_ended(ev)
		"damage":
			_on_damage(ev)
		"heal":
			var v = _views.get(str(ev.get("unit_id", "")))
			if v != null and int(ev.get("amount", 0)) > 0:
				_spawn_raw("+%d" % int(ev.get("amount", 0)), v.position + Vector2(14, -BODY_HEIGHT * 2.0), HEAL_COLOR, 34.0)
				_fx.spawn_plus(v.position + Vector2(0, -BODY_HEIGHT), HEAL_COLOR, 5, 0.8)
		"unit_fainted":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.start_faint()
				_fx.spawn_ring(v.position, 10.0, 44.0, Color(0.8, 0.75, 0.7), 4.0, 0.5, 0.45)
		"unit_swapped":
			_on_swapped(ev)
		"terrain_changed":
			var terrain: String = str(ev.get("terrain", "neutral"))
			var origin := arena_size * 0.5
			# v3：场地由技能触发，波纹从施放者（by_unit）扩散；缺省时用该方主战
			var src_id: String = str(ev.get("by_unit", ""))
			if src_id == "" or not _views.has(src_id):
				src_id = _active_id(str(ev.get("by_side", "")))
			if src_id != "" and _views.has(src_id):
				origin = (_views[src_id]).position
			_terrain.set_terrain(terrain, true, origin)
			_fx.spawn_field_wave(origin, TERRAIN_COLORS.get(terrain, Color.WHITE), 0.9)
			if terrain != "neutral":
				_spawn_ref(BattleText.terrain_ref(terrain, _cfg), origin + Vector2(0, -BODY_HEIGHT * 3.6), TERRAIN_COLORS.get(terrain, Color.WHITE), 32.0, 1.3)
		"terrain_expired":
			_terrain.set_terrain(_sim_terrain(), true)
			_fx.spawn_field_wave(arena_size * 0.5, TERRAIN_COLORS["neutral"], 0.7)
		"card_played":
			_on_card_played(ev)
		"shield_applied":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.shield_left = float(ev.get("duration", 2.0))
				var c: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
				_pfx.spawn_frames(c, 78.0, _pfx.get_frames(SHIELD_VFX), SHIELD_COLOR, 0.45)
				_fx.spawn_ring(c, 10.0, 46.0, SHIELD_COLOR, 5.0, 0.4)
		"shield_expired":
			var v = _views.get(str(ev.get("unit_id", "")))
			if v != null and v.is_drawable():
				v.shield_left = 0.0
				_fx.spawn_ring(v.position + Vector2(0, -BODY_HEIGHT), 30.0, 44.0, Color(SHIELD_COLOR, 0.8), 3.0, 0.3)
		"status_expired":
			pass
		"signature_telegraph":
			_on_signature_telegraph(ev)
		"signature_resolved":
			_on_signature_resolved(ev)
		"signature_cancelled":
			_on_signature_cancelled(ev)
		_:
			pass


# ---------------------------------------------------------------- 内部：数据访问

func _config_dict() -> Dictionary:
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


func _sim_terrain() -> String:
	if sim == null:
		return "neutral"
	var t = sim.get("terrain")
	return str(t) if t != null else "neutral"


func _active_id(side: String) -> String:
	if sim == null or side == "":
		return ""
	var act = sim.get("active")
	if act is Dictionary:
		return str((act as Dictionary).get(side, ""))
	return ""


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


# 观察者关系：self / mate / enemy（缓存；中立返回 ""）
func _rel(side: String) -> String:
	if side == "":
		return ""
	if not _rel_cache.has(side):
		_rel_cache[side] = TeamView.relation(sim, viewer_side, side)
	return str(_rel_cache[side])


func _is_enemy(side: String) -> bool:
	return _rel(side) == "enemy"


func _side_color(side: String) -> Color:
	return TeamView.relation_color(_rel(side))


func _partner_color(side: String) -> Color:
	return TeamView.partner_color(_rel(side))


func _team_of(side: String) -> String:
	return TeamView.team_of(sim, side)


static func _ug(u, key: String, fallback):
	var v = u.get(key)
	return v if v != null else fallback


func _move(move_id: String) -> Dictionary:
	var m = _moves.get(move_id)
	return m if m is Dictionary else {}


func _move_color(move_id: String) -> Color:
	var m := _move(move_id)
	return TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)


func _move_ref(move_id: String) -> Dictionary:
	return BattleText.move_ref(move_id, _cfg)


func _move_name(move_id: String) -> String:
	return BattleText.resolve(_move_ref(move_id))


func _unit_ref(unit_id: String) -> Dictionary:
	return BattleText.unit_ref(_unit(unit_id), _cfg)


func _unit(unit_id: String):
	if sim == null:
		return null
	var units = sim.get("units")
	if units is Dictionary:
		return (units as Dictionary).get(unit_id)
	return null


func _ensure_view(unit_id: String):
	if unit_id == "":
		return null
	if _views.has(unit_id):
		return _views[unit_id]
	var u = _unit(unit_id)
	if u == null:
		return null
	var v := UnitView.new()
	var creature: Dictionary = _creatures.get(str(u.creature_id), {})
	# 进化阶段可选的独立精灵（stages[i].sprite_dir）；缺图时 UnitView 保持基础形态并靠星标 / 体型 / 光环区分
	var stages: Array = (creature.get("evolution", {}) as Dictionary).get("stages", [])
	for st in stages:
		if st is Dictionary and str((st as Dictionary).get("sprite_dir", "")) != "":
			var alt: Dictionary = creature.duplicate()
			alt["sprite_dir"] = str((st as Dictionary)["sprite_dir"])
			var sset = sprites.get_for_creature(alt)
			if sset != null and not sset.is_placeholder:
				v.stage_sprites[int((st as Dictionary).get("stage", 1))] = sset
	v.init_from_unit(u, sprites.get_for_creature(creature), _flip, arena_size, _team_of(str(u.side)))
	v.remote = remote_mode
	_views[unit_id] = v
	return v


func _setup_terrain() -> void:
	var current: String = _sim_terrain()
	_terrain.setup(arena_size, tile_size)
	_terrain.set_terrain(current, false)


# ---------------------------------------------------------------- 内部：布局与每帧

func _apply_layout() -> void:
	var sx := field_rect.size.x / maxf(arena_size.x, 1.0)
	var sy := field_rect.size.y / maxf(arena_size.y, 1.0)
	view_scale = maxf(0.01, minf(sx, sy))
	view_origin = field_rect.position + (field_rect.size - arena_size * view_scale) * 0.5
	_apply_world_transform()
	_queue_all()


func _apply_world_transform() -> void:
	if _world == null:
		return
	var off := _shake_offset()
	_world.position = view_origin + off
	_world.scale = Vector2(view_scale, view_scale)
	_overlay.position = off


func _shake_offset() -> Vector2:
	if _shake_t <= 0.0:
		return Vector2.ZERO
	var k := _shake_t / SHAKE_LIFE
	var amp := _shake_amp * k * view_scale / 1.5
	return Vector2(sin(_time * 91.0) * amp, cos(_time * 67.0) * amp * 0.7)


func _queue_all() -> void:
	queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()
		_units_layer.queue_redraw()
		_flash_node.queue_redraw()


func _process(delta: float) -> void:
	if sim == null:
		return
	_time += delta
	_sync_units(delta)
	_sync_telegraphs(delta)
	_sync_barrels(delta)
	_track_projectiles(delta)
	var dens := _density_override if _density_override > 0.0 else (CROWDED_DENSITY if _crowded() else 1.0)
	_fx.density = dens
	_pfx.density = dens
	# 兜底：直接读 sim.terrain，漏掉事件时也能切换
	var t := _sim_terrain()
	if t != _terrain.get_terrain():
		_terrain.set_terrain(t, true)
	var i := 0
	while i < _ghosts.size():
		var g: Dictionary = _ghosts[i]
		g["t"] = float(g["t"]) + delta
		if float(g["t"]) >= GHOST_LIFE:
			_ghosts.remove_at(i)
		else:
			i += 1
	i = 0
	while i < _texts.size():
		var tx: Dictionary = _texts[i]
		tx["t"] = float(tx["t"]) + delta
		if float(tx["t"]) >= float(tx["life"]):
			_texts.remove_at(i)
		else:
			i += 1
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
	_apply_world_transform()
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - delta)
	_flash_node.queue_redraw()
	_units_layer.queue_redraw()
	_overlay.queue_redraw()


func _sync_units(delta: float) -> void:
	var units = sim.get("units")
	if not (units is Dictionary):
		return
	for uid in units:
		var u = units[uid]
		var on_field: bool = u.is_on_field()
		var v = _views.get(uid)
		if v == null:
			if not on_field:
				continue
			v = _ensure_view(str(uid))
			if v == null:
				continue
		v.update(delta, u)
		v.visible = on_field or (v.faint_time >= 0.0 and v.alive_view)


# sim.telegraphs 是权威；本地副本让倒计时在快照之间连续，并在结算事件时还能拿到区域形状
func _sync_telegraphs(delta: float) -> void:
	var present: Dictionary = {}
	var tgs = sim.get("telegraphs")
	if tgs is Array:
		for t in tgs:
			if not (t is Dictionary):
				continue
			var td: Dictionary = t
			var id: String = str(td.get("id", ""))
			present[id] = true
			var tl: float = float(td.get("time_left", 0.0))
			if not _tele.has(id):
				_tele[id] = {"data": td.duplicate(), "time_left": tl, "sim_tl": tl, "seen": true, "gone": false, "gone_t": 0.0}
				continue
			var e: Dictionary = _tele[id]
			e["seen"] = true
			e["gone"] = false
			if not is_equal_approx(tl, float(e["sim_tl"])):
				e["sim_tl"] = tl
				e["time_left"] = tl
				e["data"] = td.duplicate()
			else:
				e["time_left"] = float(e["time_left"]) - delta
	for id in _tele.keys():
		var e: Dictionary = _tele[id]
		if present.has(id):
			continue
		e["time_left"] = float(e["time_left"]) - delta
		if bool(e["seen"]):
			e["gone"] = true
			e["gone_t"] = float(e["gone_t"]) + delta
			if float(e["gone_t"]) > 1.0:
				_tele.erase(id)
		elif float(e["time_left"]) < -0.4:
			_tele.erase(id)


func _track_projectiles(delta: float) -> void:
	if not remote_mode:
		return
	var projs = sim.get("projectiles")
	var present: Dictionary = {}
	if projs is Array:
		for p in projs:
			if not (p is Dictionary):
				continue
			var pd: Dictionary = p
			var id: String = str(pd.get("id", ""))
			present[id] = true
			var pos: Vector2 = _vec(pd.get("position", Vector2.ZERO))
			var tr: Dictionary = _proj_track.get(id, {})
			if tr.is_empty() or not (tr["pos"] as Vector2).is_equal_approx(pos):
				_proj_track[id] = {"pos": pos, "age": 0.0}
			else:
				tr["age"] = float(tr["age"]) + delta
	for id in _proj_track.keys():
		if not present.has(id):
			_proj_track.erase(id)


func _projectile_world_pos(pd: Dictionary) -> Vector2:
	var pos: Vector2 = _vec(pd.get("position", Vector2.ZERO))
	if not remote_mode:
		return pos
	var tr: Dictionary = _proj_track.get(str(pd.get("id", "")), {})
	if tr.is_empty():
		return pos
	var vel: Vector2 = _vec(pd.get("velocity", Vector2.ZERO))
	var age: float = minf(float(tr["age"]), EXTRAPOLATE_MAX)
	var step := vel * age
	if pd.has("travel_left"):
		var left: float = maxf(0.0, float(pd["travel_left"]))
		if step.length() > left:
			step = step.normalized() * left
	return pos + step


# ---------------------------------------------------------------- 事件细节

func _on_projectile_ended(ev: Dictionary) -> void:
	var pos: Vector2 = to_display(_vec(ev.get("position", Vector2.ZERO))) + Vector2(0, -BODY_HEIGHT)
	var reason: String = str(ev.get("reason", "unit" if bool(ev.get("hit", false)) else "range"))
	var col := _move_color(str(ev.get("move_id", "")))
	match reason:
		"unit":
			_fx.spawn_sparks(pos, col, 8, 30.0, 0.28)
		"barrel":
			# 命中木桶：木屑火花（木桶受击闪烁由 barrel_damaged 负责）
			_fx.spawn_sparks(pos, WOOD.lightened(0.3), 7, 24.0, 0.25)
		"obstacle", "bounds":
			# 撞墙：碎屑 + 扁圆尘环
			_fx.spawn_sparks(pos, Color(0.85, 0.8, 0.7), 6, 22.0, 0.25)
			_fx.spawn_ring(pos + Vector2(0, BODY_HEIGHT * 0.6), 4.0, 22.0, Color(0.85, 0.8, 0.7), 3.0, 0.3, 0.5)
		_:
			# 射程耗尽：淡出小环
			_fx.spawn_ring(pos, 4.0, 16.0, Color(col, 0.7), 2.0, 0.3)


func _on_damage(ev: Dictionary) -> void:
	var target_id: String = str(ev.get("target_id", ""))
	var v = _ensure_view(target_id)
	if v == null:
		return
	v.on_damaged()
	var move_id: String = str(ev.get("move_id", ""))
	var m := _move(move_id)
	var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var hit_pos: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
	var kind: String = str(m.get("kind", ""))
	if kind == "melee" or kind == "dash":
		var src = _views.get(str(ev.get("source_id", "")))
		var ang := 0.0
		if src != null:
			ang = (v.position - src.position).angle()
		_fx.spawn_particle(str(m.get("vfx", "")), hit_pos, ang, MELEE_VFX_SIZE, col)
	elif kind != "signature":
		_fx.spawn_ring(hit_pos, 6.0, 34.0, col, 4.0, 0.3)
	if kind != "signature":
		_fx.spawn_elemental_impact(str(m.get("type", "normal")), hit_pos, col)
	if v.shield_left > 0.0:
		_fx.spawn_ring(hit_pos, 26.0, 34.0, SHIELD_COLOR, 4.0, 0.25)
	var eff: float = float(ev.get("effectiveness", 1.0))
	var amount: int = int(ev.get("amount", 0))
	var base: Vector2 = v.position + Vector2(0, -BODY_HEIGHT * 2.2)
	var big := 1.25 if kind == "signature" else 1.0
	if str(ev.get("status", "")) in ["burn", "poisoned"] or (move_id == "" and str(ev.get("source_id", "")) == ""):
		# 持续伤害（灼伤等）：小号橙色数字
		_spawn_raw(str(amount), base, UnitView.STATUS_COLORS.get(str(ev.get("status", "burn")), UnitView.STATUS_COLORS["burn"]), 28.0)
		return
	if eff > 1.01:
		_spawn_raw(str(amount), base, Color("ffb22e"), 54.0 * big)
		_spawn_key("battle.fx.super", {}, base + Vector2(0, -26), Color("ffe08a"), 28.0)
	elif eff < 0.99:
		_spawn_raw(str(amount), base, Color("c3ccd2"), 32.0 * big)
		_spawn_key("battle.fx.resist", {}, base + Vector2(0, -20), Color("c3ccd2"), 22.0)
	else:
		_spawn_raw(str(amount), base, Color.WHITE, 42.0 * big)
	# 场地加成：飘字下方小字提示
	var tm: float = float(ev.get("terrain_multiplier", 1.0))
	if tm > 1.01:
		_spawn_key("battle.fx.field_up", {}, base + Vector2(0, 14), TERRAIN_COLORS.get(_sim_terrain(), Color.WHITE), 22.0)
	elif tm < 0.99:
		_spawn_key("battle.fx.field_down", {}, base + Vector2(0, 14), Color("c3ccd2"), 22.0)


func _on_swapped(ev: Dictionary) -> void:
	var side: String = str(ev.get("side", ""))
	var col := _side_color(side)
	var out = _views.get(str(ev.get("out_id", "")))
	if out != null and out.is_drawable() and out.faint_time < 0.0:
		var tex: Texture2D = out.current_texture()
		if tex != null:
			_ghosts.append({"tex": tex, "rect": out.sprite_rect(tex), "t": 0.0, "color": col})
		_fx.spawn_beam(out.position, col, 0.4)
		out.visible = false
		out.shield_left = 0.0
	# 入场表现由随后的 unit_spawned 统一处理（带出生点坐标），这里只确保视图存在
	_ensure_view(str(ev.get("in_id", "")))


func _on_card_played(ev: Dictionary) -> void:
	var kind: String = str(ev.get("kind", ""))
	var side: String = str(ev.get("side", ""))
	if kind == "signature" and bool(ev.get("auto", false)):
		# 自动释放：与手动同一套预警演出（随后的 signature_telegraph），这里只在施放者头顶标注"自动"
		var caster = _views.get(str(ev.get("unit_id", "")))
		if caster == null:
			caster = _views.get(_active_id(side))
		if caster != null:
			_spawn_key("battle.fx.auto_cast", {}, caster.position + Vector2(0, -BODY_HEIGHT * 4.2), GOLD, 32.0, 1.2)
			_fx.spawn_ring(caster.position, 10.0, 70.0, GOLD, 6.0, 0.5, 0.45)
		return
	if kind != "shield":
		return   # 换人 / 伙伴 / 进化 / 绝招由各自的后续事件演出
	var actor = _views.get(_active_id(side))
	if actor == null:
		return
	_spawn_ref(BattleText.card_ref(str(ev.get("def_id", "shield")), _cfg), actor.position + Vector2(0, -BODY_HEIGHT * 3.4), SHIELD_COLOR, 30.0, 1.2)


func _on_signature_telegraph(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	if id != "" and not _tele.has(id):
		var data := ev.duplicate()
		data["id"] = id
		var w: float = float(ev.get("windup", 1.0))
		data["time_left"] = w
		_tele[id] = {"data": data, "time_left": w, "sim_tl": w, "seen": false, "gone": false, "gone_t": 0.0}
	var v = _views.get(str(ev.get("unit_id", "")))
	if v != null:
		var col := _move_color(str(ev.get("move_id", "")))
		_fx.spawn_ring(v.position, 6.0, 60.0, col, 6.0, 0.5, 0.45)
		_fx.spawn_beam(v.position, col, 0.5)


func _on_signature_resolved(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	var move_id: String = str(ev.get("move_id", ""))
	var m := _move(move_id)
	var col := _move_color(move_id)
	var frames: Dictionary = _pfx.get_frames(str(m.get("vfx", "")))
	var entry: Dictionary = _tele.get(id, {})
	var focus := arena_size * 0.5
	if not entry.is_empty():
		var d: Dictionary = entry["data"]
		if str(d.get("shape", "circle")) == "line":
			var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
			var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
			var length: float = float(d.get("length", m.get("range", 200.0)))
			_pfx.spawn_signature_line(o + Vector2(0, -BODY_HEIGHT * 0.6), dir, length, float(d.get("width", 48.0)), col, frames)
			focus = o + dir * length * 0.5
		else:
			focus = to_display(_vec(d.get("center", Vector2.ZERO)))
			_pfx.spawn_signature_circle(focus, float(d.get("radius", 64.0)), col, frames, 0.75, str(m.get("type", "normal")))
		_tele.erase(id)
	else:
		var caster = _views.get(str(ev.get("unit_id", "")))
		if caster != null:
			focus = caster.position
		_fx.spawn_ring(focus, 10.0, 90.0, col, 8.0, 0.5)
	_pfx.spawn_elemental_impact(str(m.get("type", "normal")), focus, col, 2.1, 0.8)
	_spawn_key("battle.fx.move_shout", {"move": _move_ref(move_id)}, focus + Vector2(0, -40), col.lightened(0.35), 50.0, BIG_TEXT_LIFE)
	var hits: Array = ev.get("hit_ids", [])
	if hits.is_empty():
		_spawn_key("battle.fx.miss", {}, focus + Vector2(0, -6), Color("c3ccd2"), 30.0, BIG_TEXT_LIFE)
	_shake_t = SHAKE_LIFE
	_shake_amp = SHAKE_AMP * (1.0 if not hits.is_empty() else 0.6)
	_flash_t = FLASH_LIFE
	_flash_color = col.lightened(0.6)


func _on_signature_cancelled(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	var entry: Dictionary = _tele.get(id, {})
	var pts := PackedVector2Array()
	var center := arena_size * 0.5
	if not entry.is_empty():
		var d: Dictionary = entry["data"]
		if str(d.get("shape", "circle")) == "line":
			var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
			var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
			var n := Vector2(-dir.y, dir.x)
			var length: float = float(d.get("length", 200.0))
			var hw: float = float(d.get("width", 48.0)) * 0.5
			for k in 9:
				var along := length * float(k) / 8.0
				pts.append(o + dir * along + n * hw)
				pts.append(o + dir * along - n * hw)
			center = o + dir * length * 0.5
		else:
			center = to_display(_vec(d.get("center", Vector2.ZERO)))
			var r: float = float(d.get("radius", 64.0))
			for k in 16:
				var a := TAU * float(k) / 16.0
				pts.append(center + Vector2(cos(a), sin(a)) * r)
		_tele.erase(id)
		_fx.spawn_shards(pts, center, Color("9aa4ab"), 0.65)
	var caster = _views.get(str(ev.get("unit_id", "")))
	var at: Vector2 = caster.position + Vector2(0, -BODY_HEIGHT * 3.0) if caster != null else center
	_spawn_key("battle.fx.cancelled", {}, at, Color("c3ccd2"), 34.0, 1.1)
	if caster != null:
		_fx.spawn_sparks(caster.position + Vector2(0, -BODY_HEIGHT), Color("9aa4ab"), 10, 34.0, 0.4)


# ---------------------------------------------------------------- v3 事件：伙伴

func _partner_enter_fx(v) -> void:
	var last: float = float(_partner_fx_at.get(v.unit_id, -10.0))
	if _time - last < 0.3:
		return
	_partner_fx_at[v.unit_id] = _time
	var col := _partner_color(v.side)
	var c: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
	_fx.spawn_beam(v.position, col, 0.55)
	_fx.spawn_ring(v.position, 6.0, 58.0, col, 5.0, 0.55, 0.45)
	_fx.spawn_ring(c, 4.0, 40.0, Color.WHITE, 3.0, 0.35)
	_fx.spawn_sparks(c, col, 12, 46.0, 0.5)
	_spawn_key("battle.fx.partner_in", {}, v.position + Vector2(0, -BODY_HEIGHT * 4.0), col, 34.0, 1.2)


func _on_partner_summoned(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = _ensure_view(uid)
	if v == null:
		return
	if ev.has("position"):
		v.snap_to(to_display(_vec(ev["position"])))
	v.visible = true
	v.partner_total = maxf(float(ev.get("duration", _partner_duration)), 0.1)
	v.start_enter()
	_partner_enter_fx(v)


func _on_partner_returned(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var reason: String = str(ev.get("reason", "timeout"))
	var v = _views.get(uid)
	if v == null:
		return
	var col := _partner_color(str(ev.get("side", v.side)))
	if reason == "fainted":
		return   # 倒地表现由 unit_fainted 负责
	if reason == "promoted":
		# 只剩伙伴时转为主战：原地光圈，不消失
		_fx.spawn_ring(v.position, 8.0, 50.0, _side_color(v.side), 4.0, 0.45, 0.45)
		return
	if v.is_drawable() and v.faint_time < 0.0:
		var tex: Texture2D = v.current_texture()
		if tex != null:
			_ghosts.append({"tex": tex, "rect": v.sprite_rect(tex), "t": 0.0, "color": col})
		_fx.spawn_beam(v.position, col, 0.45)
		_fx.spawn_ring(v.position, 30.0, 8.0, col, 4.0, 0.4, 0.45)
		_spawn_key("battle.fx.partner_out", {}, v.position + Vector2(0, -BODY_HEIGHT * 3.4), col, 28.0, 1.0)
	v.visible = false
	v.shield_left = 0.0


func _on_partner_skill(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = _views.get(uid)
	if v == null:
		return
	var move_id: String = str(ev.get("move_id", ""))
	var m := _move(move_id)
	var kind: String = str(m.get("kind", ""))
	var col := _move_color(move_id)
	var pcol := _partner_color(v.side)
	var tv = _views.get(str(ev.get("target_id", "")))
	var from: Vector2 = v.position
	# 契约：position 为技能目标位置（目标单位视图不存在时用它）
	var to: Vector2 = from + SpriteLibrary.dir_vector(v.dir) * 120.0
	if tv != null:
		to = tv.position
	elif ev.has("position"):
		to = to_display(_vec(ev["position"]))
	match kind:
		"volley":
			var dir := to - from
			_fx.spawn_fan(from + Vector2(0, -BODY_HEIGHT), dir, deg_to_rad(float(m.get("spread_deg", 18.0))), int(m.get("count", 3)), minf(float(m.get("range", 200.0)), dir.length() + 20.0), col)
		"dash":
			_fx.spawn_streak(from + Vector2(0, -BODY_HEIGHT * 0.6), to + Vector2(0, -BODY_HEIGHT * 0.6), col)
			_fx.spawn_ring(to + Vector2(0, -BODY_HEIGHT), 8.0, 48.0, col, 5.0, 0.4)
		"guard":
			if tv != null:
				_fx.spawn_dome(tv.position + Vector2(0, -BODY_HEIGHT), 44.0, SHIELD_COLOR, 0.9)
			_fx.spawn_ring(from, 10.0, 56.0, UnitView.STATUS_COLORS["taunt"], 4.0, 0.5, 0.45)
		"heal":
			if tv != null:
				_fx.spawn_plus(tv.position + Vector2(0, -BODY_HEIGHT), HEAL_COLOR, 8, 1.0)
				_fx.spawn_ring(tv.position, 8.0, 50.0, HEAL_COLOR, 4.0, 0.5, 0.45)
			_fx.spawn_streak(from + Vector2(0, -BODY_HEIGHT), to + Vector2(0, -BODY_HEIGHT), HEAL_COLOR, 0.35)
		_:
			_fx.spawn_ring(from, 8.0, 50.0, col, 4.0, 0.4, 0.45)
	_fx.spawn_ring(from + Vector2(0, -BODY_HEIGHT), 6.0, 34.0, pcol, 4.0, 0.35)
	_spawn_ref(_move_ref(move_id), from + Vector2(0, -BODY_HEIGHT * 4.2), pcol.lightened(0.2), 32.0, 1.3)


# ---------------------------------------------------------------- v3 事件：进化 / 状态 / 技能

func _on_evolved(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = _ensure_view(uid)
	if v == null:
		return
	v.on_evolved()
	var c: Vector2 = v.position
	_pfx.spawn_pillars(c, GOLD, 1.1)
	_fx.spawn_ring(c + Vector2(0, -BODY_HEIGHT), 6.0, 72.0, GOLD, 6.0, 0.6)
	_fx.spawn_ring(c, 10.0, 64.0, Color.WHITE, 4.0, 0.5, 0.45)
	_fx.spawn_sparks(c + Vector2(0, -BODY_HEIGHT), GOLD, 14, 56.0, 0.6)
	var u = _unit(uid)
	var stage: int = int(ev.get("stage", 2))
	var name_ref := BattleText.creature_ref(str(u.creature_id) if u != null else "", stage, _cfg)
	var nk: String = str(ev.get("name_key", ""))
	if nk != "":
		name_ref = BattleText.content_ref(nk, str(name_ref.get("fb", "")))
	_spawn_key("battle.fx.evolved", {"name": name_ref, "stage": stage}, c + Vector2(0, -BODY_HEIGHT * 4.4), GOLD, 40.0, 1.6)
	if bool(ev.get("auto_signature_unlocked", false)):
		_spawn_key("battle.fx.auto_unlocked", {}, c + Vector2(0, -BODY_HEIGHT * 2.8), GOLD.lightened(0.3), 26.0, 1.8)
	_flash_t = FLASH_LIFE * 0.6
	_flash_color = GOLD.lightened(0.5)


func _on_status_applied(ev: Dictionary) -> void:
	var v = _views.get(str(ev.get("unit_id", "")))
	if v == null or not v.visible:
		return
	var sid: String = str(ev.get("status", ""))
	var col: Color = UnitView.STATUS_COLORS.get(sid, Color.WHITE)
	_fx.spawn_ring(v.position + Vector2(0, -BODY_HEIGHT), 8.0, 36.0, col, 3.0, 0.35)
	_spawn_ref(BattleText.status_ref(sid), v.position + Vector2(-16, -BODY_HEIGHT * 2.6), col, 24.0, 1.0)


func _on_skill_used(ev: Dictionary) -> void:
	var v = _views.get(str(ev.get("unit_id", "")))
	if v == null:
		return
	var move_id: String = str(ev.get("move_id", ""))
	var col := _move_color(move_id)
	var kind: String = str(ev.get("kind", ""))
	_fx.spawn_ring(v.position, 8.0, 52.0, col, 4.0, 0.45, 0.45)
	if kind == "heal":
		var tv = _views.get(str(ev.get("target_id", "")))
		_fx.spawn_plus((tv.position if tv != null else v.position) + Vector2(0, -BODY_HEIGHT), HEAL_COLOR, 6, 0.9)
	_spawn_ref(_move_ref(move_id), v.position + Vector2(0, -BODY_HEIGHT * 3.8), col.lightened(0.3), 28.0, 1.1)


# ---------------------------------------------------------------- v3：木桶

func _barrel_entry(id: String, pos: Vector2) -> Dictionary:
	if not _barrels.has(id):
		_barrels[id] = {"pos": pos, "state": "warning", "time_left": 1.0, "sim_tl": -1.0, "warn": 1.0, "hp": 1, "max_hp": 1,
			"shown_hp": 1.0, "flash": 0.0, "land_t": -1.0, "wobble": 0.0, "seen": false}
	return _barrels[id]


func _on_barrel_warning(ev: Dictionary) -> void:
	var b := _barrel_entry(str(ev.get("barrel_id", "")), _vec(ev.get("position", Vector2.ZERO)))
	var land_in: float = float(ev.get("land_in", 1.0))
	b["warn"] = maxf(0.1, land_in)
	b["time_left"] = land_in
	b["state"] = "warning"


func _on_barrel_landed(ev: Dictionary) -> void:
	var b := _barrel_entry(str(ev.get("barrel_id", "")), _vec(ev.get("position", Vector2.ZERO)))
	_land_local(b, int(ev.get("hp", b["max_hp"])))


func _land_local(b: Dictionary, hp: int) -> void:
	if str(b["state"]) == "landed":
		return
	b["state"] = "landed"
	b["time_left"] = 0.0
	b["land_t"] = 0.0
	b["hp"] = hp
	b["max_hp"] = maxi(int(b["max_hp"]), hp)
	b["shown_hp"] = 1.0


func _on_barrel_damaged(ev: Dictionary) -> void:
	var b: Dictionary = _barrels.get(str(ev.get("barrel_id", "")), {})
	if b.is_empty():
		return
	b["hp"] = int(ev.get("hp", b["hp"]))
	b["max_hp"] = maxi(1, int(ev.get("max_hp", b["max_hp"])))
	b["flash"] = BARREL_FLASH_TIME
	b["wobble"] = 0.3
	var p := to_display(b["pos"]) + Vector2(0, -_barrel_radius)
	_fx.spawn_sparks(p, WOOD.lightened(0.35), 6, 22.0, 0.25)
	_spawn_raw(str(int(ev.get("amount", 0))), p + Vector2(10, -30), Color("f3e2c0"), 26.0, 0.7)


func _on_barrel_broken(ev: Dictionary) -> void:
	var id: String = str(ev.get("barrel_id", ""))
	var pos: Vector2 = _vec(ev.get("position", Vector2.ZERO))
	var b: Dictionary = _barrels.get(id, {})
	if not b.is_empty():
		pos = b["pos"]
	_barrels.erase(id)
	var p := to_display(pos)
	_fx.spawn_debris(p + Vector2(0, -_barrel_radius), WOOD, 12, 0.8)
	_fx.spawn_ring(p, 8.0, 44.0, Color(0.95, 0.85, 0.6), 4.0, 0.4, 0.45)
	var side: String = str(ev.get("side", ""))
	var kind: String = str(ev.get("reward_kind", "draw"))
	var pct: int = roundi(float(ev.get("amount", 0.5)) * 100.0)
	var col: Color = Color("8fd3ff") if kind == "draw" else Color("ff8f86")
	if _rel(side) != "self":
		col = col.darkened(0.25)
	var key := "battle.fx.barrel_draw" if kind == "draw" else "battle.fx.barrel_ball"
	_spawn_key(key, {"percent": pct}, p + Vector2(0, -_barrel_radius * 3.0), col, 30.0, 1.6, "draw" if kind == "draw" else "ball")


# sim.barrels 为权威；本地副本让预警倒计时在快照之间连续，并保留落地 / 受击动画状态
func _sync_barrels(delta: float) -> void:
	var present: Dictionary = {}
	var list = sim.get("barrels")
	if list is Array:
		for item in list:
			if not (item is Dictionary):
				continue
			var bd: Dictionary = item
			var id: String = str(bd.get("id", ""))
			present[id] = true
			var b := _barrel_entry(id, _vec(bd.get("position", Vector2.ZERO)))
			b["seen"] = true
			b["pos"] = _vec(bd.get("position", b["pos"]))
			b["max_hp"] = maxi(1, int(bd.get("max_hp", b["max_hp"])))
			b["hp"] = int(bd.get("hp", b["hp"]))
			var st: String = str(bd.get("state", "landed"))
			if st == "warning":
				var tl: float = float(bd.get("time_left", 0.0))
				if not is_equal_approx(tl, float(b["sim_tl"])):
					b["sim_tl"] = tl
					b["time_left"] = tl
					b["warn"] = maxf(float(b["warn"]), tl)
				else:
					b["time_left"] = float(b["time_left"]) - delta
			else:
				_land_local(b, int(b["hp"]))
	for id in _barrels.keys():
		var b: Dictionary = _barrels[id]
		if str(b["state"]) == "warning" and not present.has(id):
			b["time_left"] = float(b["time_left"]) - delta
		if bool(b["seen"]) and not present.has(id):
			# 快照已移除（远程模式下 barrel_broken 可能晚到）：不再绘制
			_barrels.erase(id)
			continue
		b["flash"] = maxf(0.0, float(b["flash"]) - delta)
		b["wobble"] = maxf(0.0, float(b["wobble"]) - delta)
		if float(b["land_t"]) >= 0.0:
			var before: float = float(b["land_t"])
			b["land_t"] = before + delta
			if before < BARREL_DROP_TIME and float(b["land_t"]) >= BARREL_DROP_TIME:
				var p := to_display(b["pos"])
				_fx.spawn_ring(p, 6.0, 40.0, Color(0.85, 0.75, 0.6), 4.0, 0.35, 0.45)
				_fx.spawn_sparks(p, Color(0.85, 0.78, 0.65), 8, 28.0, 0.3)
				if _shake_t < SHAKE_LIFE * 0.4:
					_shake_t = SHAKE_LIFE * 0.4
					_shake_amp = SHAKE_AMP * 0.35
		var ratio := float(b["hp"]) / float(maxi(1, int(b["max_hp"])))
		b["shown_hp"] = move_toward(float(b["shown_hp"]), ratio, delta * 2.5)


func _draw_barrel_warning(ci: CanvasItem, b: Dictionary) -> void:
	var c := to_display(b["pos"])
	var warn: float = maxf(0.1, float(b["warn"]))
	var tl: float = clampf(float(b["time_left"]), 0.0, warn)
	var p := 1.0 - tl / warn
	var r := _barrel_radius * 1.6
	# 落点阴影：随倒计时变大变深
	ci.draw_set_transform(c, 0.0, Vector2(1.0, 0.45))
	ci.draw_circle(Vector2.ZERO, r * (0.35 + 0.65 * p), Color(0, 0, 0, 0.18 + 0.3 * p))
	var blink := sin(_time * TAU * lerpf(3.0, 10.0, p)) > 0.0
	ci.draw_arc(Vector2.ZERO, r + 6.0, 0.0, TAU, 32, Color(BARREL_WARN, 0.9 if blink else 0.45), 3.0, true)
	var segs := 8
	var spin := _time * 2.2
	for k in segs:
		var a0 := spin + TAU * float(k) / float(segs)
		ci.draw_arc(Vector2.ZERO, r + 14.0 - 8.0 * p, a0, a0 + TAU / float(segs) * 0.5, 6, Color(BARREL_WARN, 0.7), 3.0, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# 下落箭头
	var y0 := c.y - 70.0 + 30.0 * p
	for k in 2:
		var yy := y0 + float(k) * 12.0
		ci.draw_polyline(PackedVector2Array([Vector2(c.x - 9.0, yy - 6.0), Vector2(c.x, yy + 2.0), Vector2(c.x + 9.0, yy - 6.0)]), Color(BARREL_WARN, 0.9), 3.0)


func _draw_barrel(ci: CanvasItem, b: Dictionary) -> void:
	var c := to_display(b["pos"])
	var r := _barrel_radius * 1.25
	var land_t: float = float(b["land_t"])
	var drop := 0.0
	var squash := 1.0
	if land_t >= 0.0 and land_t < BARREL_DROP_TIME:
		var k := land_t / BARREL_DROP_TIME
		drop = -(1.0 - k * k) * 220.0
	elif land_t >= BARREL_DROP_TIME and land_t < BARREL_DROP_TIME + 0.2:
		var k2 := (land_t - BARREL_DROP_TIME) / 0.2
		squash = 1.0 - 0.18 * sin(k2 * PI)
	var wob: float = sin(_time * 50.0) * 2.5 * (float(b["wobble"]) / 0.3)
	# 阴影
	ci.draw_set_transform(c, 0.0, Vector2(1.0, 0.42))
	ci.draw_circle(Vector2.ZERO, r * (1.0 if drop > -1.0 else 0.6), Color(0, 0, 0, 0.35))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	var h := r * 2.1 * squash
	var w := r * 1.7 * (2.0 - squash)
	var base := c + Vector2(wob, drop)
	var body := Rect2(base.x - w * 0.5, base.y - h, w, h)
	var flash: bool = float(b["flash"]) > 0.0
	var wood: Color = Color(1.0, 0.95, 0.85) if flash else WOOD
	ci.draw_rect(body.grow(2.0), Color(0.12, 0.07, 0.03))
	ci.draw_rect(body, wood)
	# 木板竖纹
	for k in 3:
		var x := body.position.x + w * (0.25 + 0.25 * float(k))
		ci.draw_line(Vector2(x, body.position.y + 3.0), Vector2(x, body.end.y - 3.0), Color(WOOD_DARK, 0.6), 1.5)
	# 铁箍
	for yk in [0.18, 0.82]:
		var y: float = body.position.y + h * float(yk)
		ci.draw_rect(Rect2(body.position.x - 1.0, y - 2.5, w + 2.0, 5.0), Color("5d6670") if not flash else Color.WHITE)
	# 顶面
	ci.draw_set_transform(Vector2(base.x, body.position.y), 0.0, Vector2(1.0, 0.32))
	ci.draw_circle(Vector2.ZERO, w * 0.5, wood.lightened(0.15))
	ci.draw_arc(Vector2.ZERO, w * 0.5, 0.0, TAU, 20, Color(0.12, 0.07, 0.03), 2.0, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# HP 条（落地后）
	if land_t >= BARREL_DROP_TIME:
		var bar := Rect2(base.x - 20.0, body.position.y - 14.0, 40.0, 5.0)
		ci.draw_rect(bar.grow(1.5), Color(0.04, 0.07, 0.09, 0.85))
		var ratio := float(b["hp"]) / float(maxi(1, int(b["max_hp"])))
		ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(b["shown_hp"]), bar.size.y)), Color(1, 0.95, 0.85, 0.85))
		ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("e0a050"))


# 单位持续状态表现（图标之外）：灼伤火苗、标记准星、嘲讽光环、缓慢地面漩涡、增益箭头
func _draw_status_fx(ci: CanvasItem, v) -> void:
	if v.statuses.is_empty() or v.faint_time >= 0.0:
		return
	var a: float = v.current_alpha()
	var c: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
	if v.statuses.has("taunt"):
		var pulse := 0.5 + 0.5 * sin(_time * 8.0)
		ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.42))
		ci.draw_arc(Vector2.ZERO, v.radius + 14.0 + pulse * 6.0, 0.0, TAU, 32, Color(UnitView.STATUS_COLORS["taunt"], 0.85 * a), 4.0, true)
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	if v.statuses.has("slow"):
		ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.42))
		var sp := _time * 3.0
		ci.draw_arc(Vector2.ZERO, v.radius + 4.0, sp, sp + PI, 16, Color(UnitView.STATUS_COLORS["slow"], 0.7 * a), 3.0, true)
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	if v.statuses.has("mark"):
		var rr := 26.0 + sin(_time * 5.0) * 2.0
		var spin := _time * 1.5
		for k in 4:
			var ang := spin + PI * 0.5 * float(k)
			ci.draw_arc(c, rr, ang - 0.35, ang + 0.35, 6, Color(UnitView.STATUS_COLORS["mark"], 0.9 * a), 2.5, true)
	if v.statuses.has("burn"):
		for k in 3:
			var ph := fmod(_time * 2.2 + float(k) * 0.33, 1.0)
			var x: float = c.x + (float(k) - 1.0) * 10.0
			var y: float = c.y + 6.0 - ph * 26.0
			ci.draw_circle(Vector2(x, y), 4.0 * (1.0 - ph) + 1.0, Color(UnitView.STATUS_COLORS["burn"], (1.0 - ph) * 0.9 * a))
	if v.statuses.has("atk_up") or v.statuses.has("def_up"):
		var col: Color = UnitView.STATUS_COLORS["atk_up" if v.statuses.has("atk_up") else "def_up"]
		for k in 2:
			var ph2 := fmod(_time * 1.4 + float(k) * 0.5, 1.0)
			var x2: float = v.position.x + (-16.0 if k == 0 else 16.0)
			var y2: float = v.position.y - ph2 * 40.0
			ci.draw_polyline(PackedVector2Array([Vector2(x2 - 5.0, y2 + 4.0), Vector2(x2, y2 - 2.0), Vector2(x2 + 5.0, y2 + 4.0)]), Color(col, (1.0 - ph2) * a), 2.5)
	if v.statuses.has("regen"):
		var ph3 := fmod(_time * 1.2, 1.0)
		var p3 := Vector2(v.position.x + 14.0, v.position.y - 20.0 - ph3 * 30.0)
		var hc := Color(HEAL_COLOR, (1.0 - ph3) * a)
		ci.draw_line(p3 - Vector2(4, 0), p3 + Vector2(4, 0), hc, 2.5)
		ci.draw_line(p3 - Vector2(0, 4), p3 + Vector2(0, 4), hc, 2.5)


# 飘字：raw 为不需翻译的数字；key / ref 在绘制时经 Loc 解析（切换语言后在飞的飘字也会变）。icon："draw" | "ball" | ""
func _spawn_raw(text: String, display_pos: Vector2, color: Color, size: float, life: float = TEXT_LIFE, icon: String = "") -> void:
	_push_text({"text": text}, display_pos, color, size, life, icon)


func _spawn_key(key: String, params: Dictionary, display_pos: Vector2, color: Color, size: float, life: float = TEXT_LIFE, icon: String = "") -> void:
	_push_text({"ref": BattleText.loc_ref(key, params)}, display_pos, color, size, life, icon)


func _spawn_ref(ref: Dictionary, display_pos: Vector2, color: Color, size: float, life: float = TEXT_LIFE, icon: String = "") -> void:
	_push_text({"ref": ref}, display_pos, color, size, life, icon)


func _push_text(entry: Dictionary, display_pos: Vector2, color: Color, size: float, life: float, icon: String) -> void:
	# 2v2 / 拥挤时同时存在的飘字减半（特效密度降级的一部分）
	var cap: int = MAX_TEXTS if _fx.density >= 0.999 else maxi(8, roundi(float(MAX_TEXTS) * _fx.density * 0.8))
	while _texts.size() >= cap:
		_texts.remove_at(0)
	# 同一位置连续飘字时横向错开，避免重叠
	var jitter := float((_texts.size() * 7) % 5 - 2) * 4.0
	entry["pos"] = display_pos + Vector2(jitter, 0)
	entry["t"] = 0.0
	entry["color"] = color
	entry["size"] = size
	entry["life"] = life
	entry["icon"] = icon
	_texts.append(entry)


# 当前飘字的文本（按当前语言解析，测试用）
func get_floating_texts() -> Array[String]:
	var out: Array[String] = []
	for tx in _texts:
		out.append(_text_of(tx))
	return out


func _text_of(tx: Dictionary) -> String:
	if tx.has("ref"):
		return BattleText.resolve(tx["ref"])
	return str(tx.get("text", ""))


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(field_rect, MARGIN_COLOR)
	var ar := get_arena_screen_rect()
	draw_rect(Rect2(ar.position + Vector2(0, 6), ar.size), Color(0, 0, 0, 0.35))


func _draw_units() -> void:
	if sim == null:
		return
	var ci := _units_layer
	# 1. 绝招预警区域（最底层，单位画在上面）
	for id in _tele:
		if not bool((_tele[id] as Dictionary)["gone"]):
			_draw_signature_telegraph(ci, _tele[id])
	# 1b. 木桶落点预警
	for id in _barrels:
		if str((_barrels[id] as Dictionary)["state"]) == "warning":
			_draw_barrel_warning(ci, _barrels[id])
	# 2. 地面层：前摇范围 / 瞄准线、目标标记、施法光环
	for uid in _views:
		var v = _views[uid]
		if not v.visible or not v.is_drawable() or v.faint_time >= 0.0:
			continue
		if str(v.state) == "channeling":
			_draw_channel_aura(ci, v)
		var wp: float = v.windup_progress()
		if wp >= 0.0:
			_draw_attack_windup(ci, v, wp)
		elif v.target_id != "" and _views.has(v.target_id):
			var tv = _views[v.target_id]
			if tv.visible and tv.faint_time < 0.0:
				_draw_target_mark(ci, tv.position, _side_color(v.side), 0.55)
	# 3. 瞄准预览（绝招区域 / 单位高亮 / 伙伴落点）
	_draw_aim_preview(ci)
	# 4. 阴影与阵营底圈（伙伴虚线环）
	_order.clear()
	for uid in _views:
		var v = _views[uid]
		if v.visible and v.is_drawable():
			v.draw_ground(ci, _side_color(v.side), _partner_color(v.side))
			_order.append(v)
	# 5. 落地木桶（地面物件，单位可从上面经过：不参与碰撞）
	for id in _barrels:
		if str((_barrels[id] as Dictionary)["state"]) == "landed":
			_draw_barrel(ci, _barrels[id])
	# 6. 精灵按 y 排序（单位很少，插入排序无分配）
	for a in range(1, _order.size()):
		var item = _order[a]
		var b := a - 1
		while b >= 0 and (_order[b]).position.y > item.position.y:
			_order[b + 1] = _order[b]
			b -= 1
		_order[b + 1] = item
	for v in _order:
		v.draw_sprite(ci, _time)
	# 7. 换下单位的残影：收缩、闪白、淡出
	for g in _ghosts:
		var p: float = float(g["t"]) / GHOST_LIFE
		var r: Rect2 = g["rect"]
		var sc := 1.0 - p * 0.8
		var c := r.get_center()
		var sz := Vector2(r.size.x * sc, r.size.y * (1.0 + p * 0.3) * sc)
		ci.draw_texture_rect(g["tex"], Rect2(c - sz * 0.5 + Vector2(0, -p * 30.0), sz), false, Color(4, 4, 4, 1.0 - p))
	# 8. 护盾气泡与持续状态
	for v in _order:
		if v.shield_left > 0.0 and v.faint_time < 0.0:
			_draw_shield_bubble(ci, v)
		_draw_status_fx(ci, v)
	# 9. 投射物
	_draw_projectiles(ci)
	# 10. HP 条、职业 / 伙伴徽章、阶段星标、状态图标
	for v in _order:
		v.draw_hp_bar(ci, _side_color(v.side), _partner_color(v.side))


# 预警配色：本人青 / 队友紫 / 敌队红黄（敌我一眼可分）
func _telegraph_colors(side: String) -> Array[Color]:
	match _rel(side):
		"self":
			return [ALLY_TELEGRAPH, ALLY_TELEGRAPH_EDGE]
		"mate":
			return [MATE_COLOR, TeamView.MATE_TELEGRAPH_EDGE]
	return [ENEMY_TELEGRAPH, ENEMY_TELEGRAPH_EDGE]


# 绝招预警：区域填充随前摇加深；外圈从 1.6 倍收缩到区域边界（倒计时）；边框闪烁频率随剩余时间加快。
# 对方预警用红 / 黄警示色并加旋转虚线与行进箭头，本方用青色。
func _draw_signature_telegraph(ci: CanvasItem, entry: Dictionary) -> void:
	var d: Dictionary = entry["data"]
	var windup: float = maxf(0.05, float(d.get("windup", 1.0)))
	var tl: float = clampf(float(entry["time_left"]), 0.0, windup)
	var progress := 1.0 - tl / windup
	var cols := _telegraph_colors(str(d.get("side", "")))
	var base: Color = cols[0]
	var edge: Color = cols[1]
	var enemy := _is_enemy(str(d.get("side", "")))
	var blink_hz := lerpf(3.0, 12.0, progress)
	var blink := sin(_time * TAU * blink_hz) > 0.0
	var edge_col := edge if blink else base
	if str(d.get("shape", "circle")) == "line":
		var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
		var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
		var n := Vector2(-dir.y, dir.x)
		var length: float = float(d.get("length", 200.0))
		var w: float = float(d.get("width", 48.0))
		if enemy:
			_fill_rect_dir(ci, o, dir, length, w, Color(0.1, 0.0, 0.02, 0.28))
		_fill_rect_dir(ci, o, dir, length, w, Color(base, (0.34 if enemy else 0.2) + 0.08 * progress))
		_fill_rect_dir(ci, o, dir, length * progress, w, Color(base, 0.4 if enemy else 0.32))
		# 收缩边：从 1.7 倍宽收到区域宽度
		var ww := w * (1.0 + 0.7 * (1.0 - progress))
		for s in [-1.0, 1.0]:
			ci.draw_line(o + n * ww * 0.5 * s, o + dir * length + n * ww * 0.5 * s, Color(base, 0.55), 2.0)
			ci.draw_line(o + n * w * 0.5 * s, o + dir * length + n * w * 0.5 * s, edge_col, 4.0)
		ci.draw_line(o + dir * length + n * w * 0.5, o + dir * length - n * w * 0.5, edge_col, 4.0)
		if enemy:
			# 行进箭头：沿方向流动的 V 形
			var spacing := 46.0
			var off := fmod(_time * 140.0, spacing)
			var k := 0
			while k * spacing + off < length - 10.0:
				var c := o + dir * (float(k) * spacing + off)
				var hw := w * 0.28
				ci.draw_polyline(PackedVector2Array([c - dir * 10.0 + n * hw, c + dir * 4.0, c - dir * 10.0 - n * hw]), Color(edge, 0.85), 4.0)
				k += 1
	else:
		var c := to_display(_vec(d.get("center", Vector2.ZERO)))
		var r: float = float(d.get("radius", 64.0))
		if enemy:
			ci.draw_circle(c, r, Color(0.1, 0.0, 0.02, 0.28))
		ci.draw_circle(c, r, Color(base, (0.34 if enemy else 0.2) + 0.08 * progress))
		ci.draw_circle(c, r * progress, Color(base, 0.4 if enemy else 0.3))
		ci.draw_arc(c, r * (1.0 + 0.6 * (1.0 - progress)), 0.0, TAU, 48, Color(base, 0.6), 3.0, true)
		ci.draw_arc(c, r, 0.0, TAU, 48, edge_col, 4.0, true)
		if enemy:
			var segs := 12
			var spin := _time * 1.6
			for k in segs:
				var a0 := spin + TAU * float(k) / float(segs)
				ci.draw_arc(c, r + 9.0, a0, a0 + TAU / float(segs) * 0.5, 6, Color(edge, 0.9), 3.0, true)
			# 中心警示符号
			ci.draw_line(c + Vector2(0, -14), c + Vector2(0, 4), Color(edge, 0.9), 5.0)
			ci.draw_circle(c + Vector2(0, 11), 3.0, Color(edge, 0.9))
		# 施放者到区域中心的连线
		var caster = _views.get(str(d.get("unit_id", "")))
		if caster != null:
			ci.draw_dashed_line(caster.position, c, Color(base, 0.6), 2.0, 8.0)


func _fill_rect_dir(ci: CanvasItem, o: Vector2, dir: Vector2, length: float, width: float, col: Color) -> void:
	if length <= 0.5:
		return
	var n := Vector2(-dir.y, dir.x) * width * 0.5
	_quad[0] = o + n
	_quad[1] = o + dir * length + n
	_quad[2] = o + dir * length - n
	_quad[3] = o - n
	ci.draw_colored_polygon(_quad, col)


func _draw_channel_aura(ci: CanvasItem, v) -> void:
	var m := _move(_channel_move(str(v.unit_id)))
	var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var pulse := 0.5 + 0.5 * sin(_time * 14.0)
	ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.45))
	ci.draw_arc(Vector2.ZERO, v.radius + 10.0 + pulse * 6.0, 0.0, TAU, 32, Color(col, 0.9), 4.0, true)
	ci.draw_circle(Vector2.ZERO, v.radius + 6.0, Color(col, 0.18 + 0.12 * pulse))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# 上升的能量线
	for k in 4:
		var ph := fmod(_time * 1.8 + float(k) * 0.25, 1.0)
		var x: float = v.position.x + (float(k) - 1.5) * 10.0
		var y0: float = v.position.y - ph * 56.0
		ci.draw_line(Vector2(x, y0), Vector2(x, y0 - 10.0), Color(col.lightened(0.3), 1.0 - ph), 3.0)


func _channel_move(unit_id: String) -> String:
	for id in _tele:
		var d: Dictionary = (_tele[id] as Dictionary)["data"]
		if str(d.get("unit_id", "")) == unit_id:
			return str(d.get("move_id", ""))
	var u = _unit(unit_id)
	if u != null:
		var sm = u.get("signature_move_id")
		if sm != null:
			return str(sm)
	return ""


func _draw_shield_bubble(ci: CanvasItem, v) -> void:
	var a: float = v.current_alpha()
	if v.shield_left < 0.6 and int(_time * 10.0) % 2 == 0:
		a *= 0.4
	var c: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
	var r := 32.0 + sin(_time * 4.0) * 1.5
	ci.draw_circle(c, r, Color(SHIELD_COLOR, 0.16 * a))
	ci.draw_arc(c, r, 0.0, TAU, 40, Color(SHIELD_COLOR, 0.85 * a), 3.0, true)
	ci.draw_arc(c, r - 6.0, PI * 1.1, PI * 1.45, 10, Color(1, 1, 1, 0.8 * a), 3.0, true)
	var sweep := fmod(_time * 2.2, TAU)
	ci.draw_arc(c, r + 3.0, sweep, sweep + 0.6, 8, Color(1, 1, 1, 0.5 * a), 2.0, true)


func _compute_aim_shape(preview: Dictionary) -> Dictionary:
	if not (preview.get("point") is Vector2):
		return {}
	var uid: String = str(preview.get("unit_id", ""))
	var u = _unit(uid)
	if u == null:
		return {}
	var move_id: String = str(preview.get("move_id", ""))
	if move_id == "":
		var sm = u.get("signature_move_id")
		move_id = str(sm) if sm != null else ""
	if move_id == "":
		var cr: Dictionary = _creatures.get(str(u.creature_id), {})
		move_id = str(cr.get("signature", ""))
	var m := _move(move_id)
	if m.is_empty():
		return {}
	var shape := signature_area(_vec(u.position), preview["point"], m, _vec(u.facing))
	shape["move_id"] = move_id
	shape["unit_id"] = uid
	return shape


func _draw_aim_preview(ci: CanvasItem) -> void:
	if _aim.is_empty():
		return
	var kind: String = str(_aim.get("kind", ""))
	var valid := bool(_aim.get("valid", true))
	match kind:
		"signature":
			_aim_shape = _compute_aim_shape(_aim)   # 施放者在移动：每帧按当前位置重算
			if _aim_shape.is_empty():
				return
			var col: Color = AIM_COLOR if valid else INVALID_COLOR
			var origin := to_display(_aim_shape["origin"])
			var dir := dir_to_display(_aim_shape["direction"])
			var aim_pt := to_display(_aim["point"])
			# 射程圈（虚线）
			var rng: float = float(_aim_shape["range"])
			var dashes := 36
			var bounds := Rect2(Vector2.ZERO, arena_size).grow(-2.0)
			for k in dashes:
				if k % 2 == 0:
					var a0 := TAU * float(k) / float(dashes)
					var a1 := a0 + TAU / float(dashes)
					# 只画落在战场内的虚线段（World 层不裁剪）
					if bounds.has_point(origin + Vector2(cos(a0), sin(a0)) * rng) and bounds.has_point(origin + Vector2(cos(a1), sin(a1)) * rng):
						ci.draw_arc(origin, rng, a0, a1, 4, Color(col, 0.45), 2.0, true)
			if str(_aim_shape["shape"]) == "line":
				var length: float = float(_aim_shape["length"])
				var w: float = float(_aim_shape["width"])
				var n := Vector2(-dir.y, dir.x)
				_fill_rect_dir(ci, origin, dir, length, w, Color(col, 0.26))
				for s in [-1.0, 1.0]:
					ci.draw_line(origin + n * w * 0.5 * s, origin + dir * length + n * w * 0.5 * s, Color(col, 0.95), 4.0)
				ci.draw_line(origin + dir * length + n * w * 0.5, origin + dir * length - n * w * 0.5, Color(col, 0.95), 4.0)
			else:
				var c := to_display(_aim_shape["center"])
				var r: float = float(_aim_shape["radius"])
				ci.draw_circle(c, r, Color(col, 0.26))
				ci.draw_arc(c, r, 0.0, TAU, 48, Color(col, 0.95), 4.0, true)
				ci.draw_dashed_line(origin, c, Color(col, 0.7), 2.0, 8.0)
			_draw_reticle(ci, aim_pt + Vector2(0, BODY_HEIGHT * 0.6), col, 0.5)
		"partner":
			# 伙伴入场点（本方主战出生点 + 偏移）：虚线环 + 落下箭头
			var colp: Color = PARTNER_ALLY if valid else INVALID_COLOR
			var at := to_display(partner_spawn_world(viewer_side))
			var pulse := 0.5 + 0.5 * sin(_time * 6.0)
			ci.draw_set_transform(at, 0.0, Vector2(1.0, 0.45))
			ci.draw_circle(Vector2.ZERO, 30.0, Color(colp, 0.16 + 0.1 * pulse))
			for k in 10:
				var a0 := _time * 2.0 + TAU * float(k) / 10.0
				ci.draw_arc(Vector2.ZERO, 34.0, a0, a0 + TAU / 20.0, 6, Color(colp, 0.95), 4.0, true)
			ci.draw_set_transform_matrix(Transform2D.IDENTITY)
			for k in 2:
				var yy := at.y - 60.0 + float(k) * 12.0 + pulse * 6.0
				ci.draw_polyline(PackedVector2Array([Vector2(at.x - 10.0, yy - 6.0), Vector2(at.x, yy + 3.0), Vector2(at.x + 10.0, yy - 6.0)]), Color(colp, 0.9), 4.0)
		"evolve":
			var cole: Color = GOLD if valid else INVALID_COLOR
			var ve = _views.get(_active_id(viewer_side))
			if ve == null or not ve.visible:
				return
			var ce: Vector2 = ve.position + Vector2(0, -BODY_HEIGHT)
			ci.draw_circle(ce, 42.0, Color(cole, 0.16))
			ci.draw_arc(ce, 42.0, 0.0, TAU, 40, Color(cole, 0.95), 4.0, true)
			for k in 3:
				var ph := fmod(_time * 1.5 + float(k) / 3.0, 1.0)
				var yy2: float = ce.y + 24.0 - ph * 56.0
				var xx: float = ce.x + (float(k) - 1.0) * 18.0
				ci.draw_polyline(PackedVector2Array([Vector2(xx - 7.0, yy2 + 5.0), Vector2(xx, yy2 - 3.0), Vector2(xx + 7.0, yy2 + 5.0)]), Color(cole, 1.0 - ph), 3.5)
			_draw_target_mark(ci, ve.position, cole, 0.95)
		"blocked":
			# 不可作为目标的单位（2v2 队友）：红色目标框
			var vb = _views.get(str(_aim.get("unit_id", "")))
			if vb != null and vb.visible:
				ci.draw_circle(vb.position + Vector2(0, -BODY_HEIGHT), 38.0, Color(INVALID_COLOR, 0.16))
				_draw_target_mark(ci, vb.position, INVALID_COLOR, 0.95)
		"swap", "shield":
			var col2: Color = (Color("c4a5e5") if kind == "swap" else SHIELD_COLOR) if valid else INVALID_COLOR
			var target_id: String = str(_aim.get("unit_id", ""))
			if kind == "swap" or not _views.has(target_id):
				target_id = _active_id(viewer_side)
			var v = _views.get(target_id)
			if v == null or not v.visible:
				return
			var c2: Vector2 = v.position + Vector2(0, -BODY_HEIGHT)
			var spin := _time * 3.0
			ci.draw_circle(c2, 40.0, Color(col2, 0.18))
			for k in 2:
				var a := spin + PI * float(k)
				ci.draw_arc(c2, 40.0, a, a + PI * 0.7, 12, Color(col2, 0.95), 5.0, true)
				var tip := c2 + Vector2(cos(a + PI * 0.7), sin(a + PI * 0.7)) * 40.0
				ci.draw_circle(tip, 5.0, Color(col2, 0.95))
			_draw_target_mark(ci, v.position, col2, 0.95)


# 伙伴入场点（世界坐标）：本席位主战出生点 + arena.partner_spawn_offset（B 队取反）。
# 2v2 出生点取 arena.spawns_2v2；配置尚未提供时退回该席位当前主战位置。
func partner_spawn_world(side: String) -> Vector2:
	var arena: Dictionary = _cfg.get("arena", {})
	var off: Array = arena.get("partner_spawn_offset", [56, 0])
	var o := Vector2(float(off[0]), float(off[1])) * (1.0 if _team_of(side) == "A" else -1.0)
	var spawns: Dictionary = arena.get("spawns_2v2", {}) if TeamView.is_team_mode(sim) else arena.get("spawns", {})
	if spawns.has(side):
		var sp: Array = spawns[side]
		return Vector2(float(sp[0]), float(sp[1])) + o
	var act = _unit(_active_id(side))
	if act != null:
		return _vec(act.position) + o
	return Vector2(240, 470) + o


func _draw_attack_windup(ci: CanvasItem, v, progress: float) -> void:
	var m: Dictionary = _move(str(v.windup_move_id))
	var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var tv = _views.get(v.windup_target_id)
	var origin: Vector2 = v.position
	var target: Vector2 = tv.position if tv != null else origin + SpriteLibrary.dir_vector(v.dir) * 80.0
	if tv == null and _barrels.has(str(v.windup_target_id)):
		# v3：目标是木桶
		target = to_display((_barrels[str(v.windup_target_id)] as Dictionary)["pos"])
	var dirv := target - origin
	if dirv.length_squared() < 1.0:
		dirv = SpriteLibrary.dir_vector(v.dir)
	dirv = dirv.normalized()
	var rng: float = float(m.get("range", 44.0))
	if str(m.get("kind", "melee")) == "melee":
		# 近战：扇形范围，内圈随前摇填满
		var reach: float = rng + v.radius
		var half := deg_to_rad(42.0)
		var base_ang := dirv.angle()
		_fill_cone(ci, origin, base_ang, half, reach, Color(col, 0.16 + 0.12 * progress))
		_fill_cone(ci, origin, base_ang, half, reach * progress, Color(col, 0.30))
		ci.draw_arc(origin, reach, base_ang - half, base_ang + half, 12, Color(col, 0.85), 2.5, true)
	else:
		# 远程（非追踪）：直线瞄准线指向发射瞬间的目标位置；射程弧淡显
		var start: Vector2 = origin + dirv * (v.radius + 4.0)
		var end := target
		var w := 2.0 + 2.0 * progress
		ci.draw_dashed_line(start, end, Color(col, 0.45 + 0.45 * progress), w, 8.0)
		ci.draw_arc(origin, rng, dirv.angle() - 0.35, dirv.angle() + 0.35, 10, Color(col, 0.35), 2.0, true)
		_draw_reticle(ci, target, col, progress)


func _fill_cone(ci: CanvasItem, origin: Vector2, base_ang: float, half: float, reach: float, col: Color) -> void:
	if reach <= 1.0:
		return
	var n := _cone.size()
	_cone[0] = origin
	for k in range(1, n):
		var a := base_ang - half + 2.0 * half * float(k - 1) / float(n - 2)
		_cone[k] = origin + Vector2(cos(a), sin(a)) * reach
	ci.draw_colored_polygon(_cone, col)


func _draw_reticle(ci: CanvasItem, pos: Vector2, col: Color, progress: float) -> void:
	var r := 30.0 - 10.0 * progress
	var spin := _time * 3.0
	var c := pos + Vector2(0, -BODY_HEIGHT * 0.6)
	for k in 4:
		var a := spin + float(k) * PI * 0.5
		ci.draw_arc(c, r, a - 0.4, a + 0.4, 6, Color(col, 0.9), 3.0, true)
	ci.draw_circle(c, 3.0, Color(col, 0.9))


# 目标标记：四角括号，轻微呼吸
func _draw_target_mark(ci: CanvasItem, pos: Vector2, col: Color, alpha: float) -> void:
	var c := pos + Vector2(0, -BODY_HEIGHT * 0.8)
	var h := 30.0 + sin(_time * 5.0) * 2.0
	var l := 9.0
	var cc := Color(col, alpha)
	for k in 4:
		var sx := -1.0 if k % 2 == 0 else 1.0
		var sy := -1.0 if k < 2 else 1.0
		var corner: Vector2 = c + Vector2(h * sx, h * sy)
		ci.draw_line(corner, corner - Vector2(l * sx, 0), cc, 3.0)
		ci.draw_line(corner, corner - Vector2(0, l * sy), cc, 3.0)


func _draw_projectiles(ci: CanvasItem) -> void:
	var projs = sim.get("projectiles")
	if not (projs is Array):
		return
	for p in projs:
		if not (p is Dictionary):
			continue
		var pd: Dictionary = p
		var pos: Vector2 = to_display(_projectile_world_pos(pd)) + Vector2(0, -BODY_HEIGHT)
		var vel: Vector2 = dir_to_display(_vec(pd.get("velocity", Vector2.RIGHT)))
		var m := _move(str(pd.get("move_id", "")))
		var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
		# 地面投影 + 发光底 + 运动拖尾（非追踪，拖尾即飞行方向）
		ci.draw_set_transform(pos + Vector2(0, BODY_HEIGHT), 0.0, Vector2(1.0, 0.4))
		ci.draw_circle(Vector2.ZERO, 9.0, Color(0, 0, 0, 0.25))
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		if vel.length_squared() > 1.0:
			var back := -vel.normalized()
			ci.draw_line(pos, pos + back * 26.0, Color(col, 0.35), 8.0)
			ci.draw_line(pos, pos + back * 14.0, Color(col.lightened(0.4), 0.6), 4.0)
		ci.draw_circle(pos, 13.0, Color(col, 0.28))
		var info: Dictionary = _fx.get_frames(str(m.get("vfx", "")))
		if info.is_empty():
			ci.draw_circle(pos, 7.0, col)
			ci.draw_circle(pos, 3.0, Color.WHITE)
			continue
		var regions: Array[Rect2] = info["regions"]
		var seed_offset := float(str(pd.get("id", "")).hash() % 7) * 0.05
		var idx := int((_time + seed_offset) * PROJECTILE_FPS) % regions.size()
		var s := PROJECTILE_SIZE
		ci.draw_set_transform(pos, vel.angle(), Vector2.ONE)
		ci.draw_texture_rect_region(info["tex"], Rect2(-s * 0.5, -s * 0.5, s, s), regions[idx])
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _disp_to_screen(p: Vector2) -> Vector2:
	return view_origin + p * view_scale


# Overlay：头顶 / 脚下标签与飘字。标签（瞄准、绝招预警施放者、自动绝招倒计时、木桶倒计时、2v2 单位标签）先收集，
# 再按优先级避让：依次尝试原位 / 上下错开，仍放不下时改用简短版本（只留秒数），可选标签（2v2 脚下标签、木桶倒计时）直接省略。
# 4 主战 + 2 伙伴同屏时名字与倒计时不互相重叠；最近一帧的结果见 get_overlay_labels()。
func _draw_overlay() -> void:
	_update_phys()
	var font: Font = Loc.font()
	var k := view_scale / 1.5    # 文本随战场缩放（基准 720 宽 ≈ 1.5）
	var team_mode := TeamView.is_team_mode(sim)
	var specs: Array = []
	if not _aim.is_empty():
		var aim_spec := _aim_label_spec(k)
		if not aim_spec.is_empty():
			specs.append(aim_spec)
	# 施放者头顶：招式名 + 倒计时（敌队红底、本人青底、队友紫底）
	for id in _tele:
		var e: Dictionary = _tele[id]
		if bool(e["gone"]):
			continue
		var d: Dictionary = e["data"]
		var v = _views.get(str(d.get("unit_id", "")))
		if v == null or not v.visible:
			continue
		var rel := _rel(str(d.get("side", "")))
		var tl: float = maxf(0.0, float(e["time_left"]))
		var bg := Color(0.55, 0.05, 0.05, 0.9)
		var fg := Color("ffe14d")
		if rel == "self":
			bg = Color(0.03, 0.2, 0.3, 0.9)
			fg = Color("e8fbff")
		elif rel == "mate":
			bg = Color(0.22, 0.1, 0.38, 0.9)
			fg = TeamView.MATE_TELEGRAPH_EDGE
		specs.append({"kind": "telegraph", "prio": 1 if rel == "enemy" else 2, "anchor": _disp_to_screen(v.position + Vector2(0, -104.0)),
			"text": "%s %.1f" % [_move_name(str(d.get("move_id", ""))), tl], "short": "%.1f" % tl,
			"px": maxi(_min_px(), roundi(26.0 * k)), "bg": bg, "fg": fg, "blink": rel == "enemy", "dirs": [0, -1, -2, 1]})
	# 满级主战：手动优先窗口内"即将自动释放"倒计时环 + 文案；窗口已过则显示等待自动释放。2v2 中他人的倒计时只显示秒数
	for side in TeamView.sides(sim):
		var uid := _active_id(str(side))
		var left := get_auto_countdown(uid)
		if left < 0.0:
			continue
		var v2 = _views.get(uid)
		if v2 == null or not v2.visible:
			continue
		var rel2 := _rel(str(side))
		var enemy2 := rel2 == "enemy"
		var txt: String
		if left > 0.0:
			txt = BattleText.t("battle.fx.auto_countdown", {"seconds": "%.1f" % left})
		else:
			txt = BattleText.t("battle.fx.auto_ready")
		var short := ("%.1f" % left) if left > 0.0 else BattleText.t("battle.fx.auto_short")
		var col2: Color = ENEMY_TELEGRAPH_EDGE if enemy2 else (TeamView.MATE_TELEGRAPH_EDGE if rel2 == "mate" else GOLD)
		var bg2 := Color(0.45, 0.08, 0.05, 0.9) if enemy2 else (Color(0.22, 0.1, 0.38, 0.9) if rel2 == "mate" else Color(0.25, 0.18, 0.02, 0.9))
		specs.append({"kind": "auto", "prio": 3 if rel2 == "self" else 4, "anchor": _disp_to_screen(v2.position + Vector2(0, -104.0)),
			"text": short if (team_mode and rel2 != "self") else txt, "short": short,
			"px": maxi(_min_px(), roundi(22.0 * k)), "bg": bg2, "fg": col2, "blink": left <= 1.0, "dirs": [0, -1, -2, 1],
			"ring": clampf(left / maxf(0.1, _auto_window), 0.0, 1.0), "ring_r": 15.0 * k + 4.0, "ring_k": k})
	# 木桶预警倒计时
	for id in _barrels:
		var b: Dictionary = _barrels[id]
		if str(b["state"]) != "warning":
			continue
		var bt := "%.1f" % maxf(0.0, float(b["time_left"]))
		specs.append({"kind": "barrel", "prio": 5, "anchor": _disp_to_screen(to_display(b["pos"]) + Vector2(0, -84.0)), "text": bt, "short": "",
			"px": maxi(_min_px(), roundi(22.0 * k)), "bg": Color(0.3, 0.22, 0.02, 0.9), "fg": BARREL_WARN, "blink": true, "dirs": [0, -1, 1], "optional": true})
	# 2v2：在场主战脚下的玩家标签（我方 / 队友 / 对手 n），与顶部状态卡头像下的小牌一致；放不下时省略
	if team_mode:
		for side in TeamView.sides(sim):
			var v3 = _views.get(_active_id(str(side)))
			if v3 == null or not v3.visible or not v3.is_drawable() or v3.faint_time >= 0.0:
				continue
			var rel3 := _rel(str(side))
			var rc := TeamView.relation_color(rel3)
			specs.append({"kind": "tag", "prio": 6, "anchor": _disp_to_screen(v3.position + Vector2(0, 22.0)),
				"text": BattleText.resolve(TeamView.tag_ref(sim, viewer_side, str(side))), "short": "",
				"px": maxi(_min_px(), roundi(20.0 * k)), "bg": Color(rc.darkened(0.6), 0.85), "fg": rc.lightened(0.35), "blink": false,
				"dirs": [0, 1, -1], "optional": true, "side": str(side)})
	_labels = _layout_labels(font, specs)
	for lab in _labels:
		_draw_label(font, lab)
	for tx in _texts:
		var t: float = float(tx["t"])
		var life: float = float(tx["life"])
		var p := t / life
		var pop := 1.0 + 0.45 * maxf(0.0, 1.0 - t / 0.12)
		var size_px: int = maxi(_min_px(), roundi(float(tx["size"]) * k * pop))
		var rise := TEXT_RISE * k * (1.0 - (1.0 - p) * (1.0 - p))
		var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
		var raw: String = _text_of(tx)
		var text := BattleText.shown(font, raw)
		var sp2 := _disp_to_screen(tx["pos"]) - Vector2(0, rise)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		if team_mode:
			sp2 = _float_avoid(sp2, w, float(size_px))
		var icon: String = str(tx.get("icon", ""))
		var icon_w := float(size_px) * 1.1 if icon != "" else 0.0
		# 不越出战场矩形（对方半场顶部的飘字不压到顶部面板）
		var half_w := (w + icon_w) * 0.5
		if field_rect.size.x > half_w * 2.0:
			sp2.x = clampf(sp2.x, field_rect.position.x + half_w, field_rect.end.x - half_w)
		sp2.y = clampf(sp2.y, field_rect.position.y + float(size_px) * 1.2 + 4.0, field_rect.end.y - 2.0)
		var at2 := Vector2(sp2.x - (w + icon_w) * 0.5 + icon_w, sp2.y)
		var col: Color = tx["color"]
		if icon != "":
			_draw_reward_icon(Vector2(at2.x - icon_w * 0.55, sp2.y - float(size_px) * 0.35), float(size_px) * 0.45, icon, a)
		_note_text(size_px)
		BattleText.draw_text(_overlay, font, at2, text, size_px, Color(col, a), text != raw, maxi(4, size_px / 5), Color(0.05, 0.07, 0.1, a))


# 2v2 拥挤时飘字避开已放置的标签（向上错开，最多 3 次）
func _float_avoid(base: Vector2, w: float, px: float) -> Vector2:
	var p := base
	for _i in 3:
		var r := Rect2(p.x - w * 0.5, p.y - px, w, px * 1.2)
		var hit: Rect2 = Rect2()
		for lab in _labels:
			if r.intersects(lab["rect"]):
				hit = lab["rect"]
				break
		if hit.size == Vector2.ZERO:
			return p
		p.y = hit.position.y - LABEL_GAP - 2.0
	return p


# 最近一帧实际绘制的标签：[{kind, prio, rect(屏幕), text}]（测试用：检查互不重叠、简化与省略）
func get_overlay_labels() -> Array:
	var out: Array = []
	for lab in _labels:
		out.append({"kind": lab["kind"], "prio": lab["prio"], "rect": lab["rect"], "text": lab["text"], "side": str(lab.get("side", ""))})
	return out


# 标签矩形（屏幕坐标，含自动绝招的倒计时环）；横向夹在战场矩形内，纵向不越过战场顶 / 底
func _label_rect(font: Font, spec: Dictionary, text: String, offset_steps: int) -> Rect2:
	var px: int = int(spec["px"])
	var shown_text := BattleText.shown(font, text)
	var w := font.get_string_size(shown_text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var h := float(px) * 1.45
	var extra_top := 0.0
	if spec.has("ring"):
		extra_top = float(spec["ring_r"]) * 2.0 + 14.0 * float(spec["ring_k"]) + 2.0
	var full_h := h + extra_top
	var c: Vector2 = spec["anchor"]
	c.y += float(offset_steps) * (full_h + LABEL_GAP)
	var half := w * 0.5 + h * 0.4
	if field_rect.size.x > half * 2.0:
		c.x = clampf(c.x, field_rect.position.x + half, field_rect.end.x - half)
	var top := c.y - h * 0.5 - extra_top
	if field_rect.size.y > full_h * 2.0:
		top = clampf(top, field_rect.position.y + 2.0, field_rect.end.y - full_h - 2.0)
	return Rect2(c.x - half, top, half * 2.0, full_h)


func _layout_labels(font: Font, specs: Array) -> Array:
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["prio"]) < int(b["prio"]))
	var placed: Array = []
	for item in specs:
		var spec: Dictionary = item
		var variants: Array[String] = [str(spec["text"])]
		var short: String = str(spec.get("short", ""))
		if short != "" and short != str(spec["text"]):
			variants.append(short)
		var done := false
		for text in variants:
			for d in spec["dirs"]:
				var r := _label_rect(font, spec, text, int(d))
				if not _label_hits(r, placed):
					var lab := spec.duplicate()
					lab["text"] = text
					lab["rect"] = r
					placed.append(lab)
					done = true
					break
			if done:
				break
		if not done and not bool(spec.get("optional", false)):
			# 必须显示（瞄准 / 预警 / 本人倒计时）：用简短版本放到离原位最远的候选处（极端拥挤时允许重叠）
			var text2: String = variants[variants.size() - 1]
			var dirs: Array = spec["dirs"]
			var lab2 := spec.duplicate()
			lab2["text"] = text2
			lab2["rect"] = _label_rect(font, spec, text2, int(dirs[dirs.size() - 1]))
			placed.append(lab2)
	return placed


func _label_hits(r: Rect2, placed: Array) -> bool:
	for lab in placed:
		if r.grow(LABEL_GAP * 0.5).intersects((lab["rect"] as Rect2).grow(LABEL_GAP * 0.5)):
			return true
	return false


func _draw_label(font: Font, lab: Dictionary) -> void:
	var r: Rect2 = lab["rect"]
	var px: int = int(lab["px"])
	var h := float(px) * 1.45
	var pill := Rect2(r.position.x, r.end.y - h, r.size.x, h)
	if lab.has("ring"):
		var k: float = float(lab["ring_k"])
		var rr: float = float(lab["ring_r"])
		var ring_c := Vector2(pill.get_center().x, pill.position.y - rr - 14.0 * k + h * 0.5 - 2.0)
		ring_c.y = maxf(ring_c.y, r.position.y + rr + 2.0)
		_overlay.draw_circle(ring_c, rr + 2.0, Color(0.05, 0.07, 0.1, 0.85))
		_overlay.draw_arc(ring_c, rr, -PI * 0.5, -PI * 0.5 + TAU * float(lab["ring"]), 28, lab["fg"], maxf(2.0, 4.0 * k), false)
	_draw_pill_rect(font, pill, str(lab["text"]), px, lab["bg"], lab["fg"], bool(lab["blink"]))


func _draw_pill_rect(font: Font, r: Rect2, text: String, size_px: int, bg: Color, fg: Color, blink_edge: bool) -> void:
	var shown_text := BattleText.shown(font, text)
	var w := font.get_string_size(shown_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	_overlay.draw_rect(r, bg)
	var edge := fg if (not blink_edge or int(_time * 8.0) % 2 == 0) else Color(fg, 0.3)
	_overlay.draw_rect(r, edge, false, maxf(1.5, float(size_px) * 0.1))
	_note_text(size_px)
	BattleText.draw_text(_overlay, font, Vector2(r.get_center().x - w * 0.5, r.get_center().y + float(size_px) * 0.36), shown_text, size_px, fg, shown_text != text)


# 奖励图标：draw = 卡牌（蓝色卡面 + 加号），ball = 精灵球
func _draw_reward_icon(c: Vector2, r: float, icon: String, a: float) -> void:
	if icon == "ball":
		_overlay.draw_circle(c, r, Color(1, 1, 1, a))
		var top := PackedVector2Array()
		for k in 13:
			var ang := PI + PI * float(k) / 12.0
			top.append(c + Vector2(cos(ang), sin(ang)) * r)
		_overlay.draw_colored_polygon(top, Color("e8463c", a))
		_overlay.draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0.08, 0.08, 0.1, a), maxf(1.0, r * 0.2))
		_overlay.draw_circle(c, r * 0.3, Color(0.08, 0.08, 0.1, a))
		_overlay.draw_circle(c, r * 0.16, Color(1, 1, 1, a))
	else:
		var rect := Rect2(c - Vector2(r * 0.75, r), Vector2(r * 1.5, r * 2.0))
		_overlay.draw_rect(rect, Color("8fd3ff", a))
		_overlay.draw_rect(rect, Color(0.05, 0.07, 0.1, a), false, maxf(1.0, r * 0.15))
		_overlay.draw_line(c - Vector2(r * 0.4, 0), c + Vector2(r * 0.4, 0), Color(0.05, 0.07, 0.1, a), maxf(1.0, r * 0.22))
		_overlay.draw_line(c - Vector2(0, r * 0.4), c + Vector2(0, r * 0.4), Color(0.05, 0.07, 0.1, a), maxf(1.0, r * 0.22))


# 瞄准标签：换人"换上：名字"、伙伴"召唤：名字"、进化"当前 → 下一形态"、护盾"护盾：名字"、绝招"所属宝可梦：招式"；不合法时加原因
func _aim_label_spec(k: float) -> Dictionary:
	var kind: String = str(_aim.get("kind", ""))
	var valid := bool(_aim.get("valid", true))
	var text := ""
	var at := Vector2.ZERO
	match kind:
		"swap":
			text = BattleText.t("battle.fx.aim_swap", {"name": _unit_ref(str(_aim.get("unit_id", "")))})
			var v = _views.get(_active_id(viewer_side))
			if v == null:
				return {}
			at = _disp_to_screen(v.position + Vector2(0, -104.0))
		"shield":
			var v2 = _views.get(str(_aim.get("unit_id", "")))
			if v2 == null:
				v2 = _views.get(_active_id(viewer_side))
			if v2 == null:
				return {}
			text = BattleText.t("battle.fx.aim_shield", {"card": BattleText.card_ref("shield", _cfg), "name": _unit_ref(str(v2.unit_id))})
			at = _disp_to_screen(v2.position + Vector2(0, -104.0))
		"partner":
			text = BattleText.t("battle.fx.aim_partner", {"name": _unit_ref(str(_aim.get("unit_id", "")))})
			at = _disp_to_screen(to_display(partner_spawn_world(viewer_side)) + Vector2(0, -84.0))
		"evolve":
			var ve = _views.get(_active_id(viewer_side))
			if ve == null:
				return {}
			var u = _unit(_active_id(viewer_side))
			text = BattleText.t("battle.fx.aim_evolve", {"from": _unit_ref(_active_id(viewer_side)), "to": BattleText.next_form_ref(u, _cfg)})
			at = _disp_to_screen(ve.position + Vector2(0, -104.0))
		"blocked":
			var vb = _views.get(str(_aim.get("unit_id", "")))
			if vb == null:
				return {}
			return {"kind": "aim", "prio": 0, "anchor": _disp_to_screen(vb.position + Vector2(0, -104.0)), "text": str(_aim.get("reason_text", "")),
				"short": "", "px": maxi(_min_px(), roundi(26.0 * k)), "bg": Color(0.5, 0.05, 0.05, 0.9), "fg": Color.WHITE, "blink": false, "dirs": [0, -1, 1, -2]}
		"signature":
			if _aim_shape.is_empty() or not (_aim.get("point") is Vector2):
				return {}
			text = BattleText.t("battle.fx.aim_signature", {"name": _unit_ref(str(_aim_shape.get("unit_id", ""))), "move": _move_ref(str(_aim_shape.get("move_id", "")))})
			at = _disp_to_screen(to_display(_aim["point"]) + Vector2(0, -56.0))
	if text == "":
		return {}
	if (kind == "swap" or kind == "partner") and str(_aim.get("unit_id", "")) == "":
		# 没有任何可选后备：直接说明，不显示占位名字
		text = BattleText.t("battle.chip.none_swap" if kind == "swap" else "battle.chip.none_partner")
		at = _disp_to_screen(to_display(partner_spawn_world(viewer_side)) + Vector2(0, -84.0)) if kind == "partner" else at
		return {"kind": "aim", "prio": 0, "anchor": at, "text": text, "short": "", "px": maxi(_min_px(), roundi(26.0 * k)),
			"bg": Color(0.5, 0.05, 0.05, 0.9), "fg": Color.WHITE, "blink": false, "dirs": [0, -1, 1, -2]}
	if not valid:
		var reason: String = str(_aim.get("reason_text", ""))
		text = BattleText.t("battle.fx.aim_invalid", {"text": text, "reason": reason if reason != "" else BattleText.t("battle.fx.no_target")})
	var bg := Color(0.5, 0.05, 0.05, 0.9) if not valid else Color(0.08, 0.1, 0.14, 0.88)
	var fg := Color.WHITE if not valid else AIM_COLOR
	return {"kind": "aim", "prio": 0, "anchor": at, "text": text, "short": "", "px": maxi(_min_px(), roundi(26.0 * k)),
		"bg": bg, "fg": fg, "blink": false, "dirs": [0, -1, 1, -2]}


func _note_text(px: int) -> void:
	_min_text_px = mini(_min_text_px, roundi(float(px) * _phys))


# 文字下限按物理像素计（含 canvas_items 拉伸与父节点缩放）
func _min_px() -> int:
	return ceili(float(MIN_TEXT_PX) / _phys - 0.001)


func _update_phys() -> void:
	if not is_inside_tree():
		_phys = 1.0
		return
	var xf: Transform2D = get_viewport().get_final_transform() * _overlay.get_global_transform_with_canvas()
	_phys = maxf(0.05, xf.get_scale().x)


func _draw_flash() -> void:
	# 对方绝招预警期间：战场边框红色脉冲（不遮挡战场内部）
	if has_enemy_telegraph():
		var pulse := 0.5 + 0.5 * sin(_time * 14.0)
		var ar := get_arena_screen_rect()
		var wpx := maxf(3.0, 6.0 * view_scale / 1.5)
		_flash_node.draw_rect(ar.grow(-wpx * 0.5), Color(ENEMY_TELEGRAPH, 0.35 + 0.5 * pulse), false, wpx)
	if _flash_t <= 0.0:
		return
	var a := get_flash_alpha()
	_flash_node.draw_rect(field_rect, Color(_flash_color, a))


func has_enemy_telegraph() -> bool:
	for id in _tele:
		if bool((_tele[id] as Dictionary)["gone"]):
			continue
		var d: Dictionary = (_tele[id] as Dictionary)["data"]
		if _is_enemy(str(d.get("side", ""))):
			return true
	return false
