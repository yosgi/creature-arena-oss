extends RefCounted

# 单个单位的画面状态：动画选择与计时、受击闪白/抖动、入场/倒地淡出、攻击前摇提示、HP 条缓动。
# 不持有 Node；由 arena_view 的单位层在 _draw 中调用 draw_* 绘制。
# v3：伙伴（虚线描边 + 徽章 + 助战剩余时间环）、进化阶段（星标 1–3、体型略增、进化闪光与光环、可选的阶段精灵）、
# 职业小徽章、状态图标（atk_up / def_up / slow / regen / burn / mark / taunt），以及自动绝招倒计时所需的本地计时。
# position / dir 均为"显示坐标"：flip（viewer_side == opponent）时世界坐标绕战场中心旋转 180°，
# 朝向向量取反后再取八方向索引。remote 模式下 position 对 sim 位置做指数逼近（快照之间平滑）。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

const SPRITE_SCALE := 2.5        # 源像素 → 世界单位（略大于地形的 2×，保证手机上角色可读）
const HURT_TIME := 0.32
const FLASH_TIME := 0.10
const SHAKE_TIME := 0.22
const ENTER_TIME := 0.45
const FAINT_FADE_TIME := 0.7
const FAINT_HOLD_TIME := 0.25
const HP_BAR_W := 44.0
const HP_BAR_H := 6.0
const WALK_STATES := ["seeking", "approaching", "retreating"]
const WALK_ANIM_RATE := 0.84
const IDLE_ANIM_RATE := 0.9
const REMOTE_RATE := 14.0        # 远程插值指数逼近速率（1/秒）：每帧 position += (目标 - position) × (1 - e^(-rate·dt))
const REMOTE_SNAP_DIST := 96.0   # 超过该距离直接跳到目标（换人出生点等瞬移）
const EVO_FLASH_TIME := 0.6
const EVO_AURA_TIME := 2.2
const STAGE_SCALE_STEP := 0.06   # 每进化一阶体型放大（缺进化形态图时也能看出变化）
const GOLD := Color("f4cb61")
const STATUS_ORDER: Array[String] = ["taunt", "mark", "burn", "poisoned", "slow", "atk_up", "def_up", "regen"]
const STATUS_COLORS := {
	"atk_up": Color("ff6b5e"),
	"def_up": Color("4fa3ff"),
	"slow": Color("a88bff"),
	"regen": Color("6cd36c"),
	"burn": Color("ff8a3d"),
	"poisoned": Color("be67df"),
	"mark": Color("ff3b5c"),
	"taunt": Color("ffd23f"),
}
const ROLE_COLORS := {
	"ranged": Color("ffe14d"),
	"melee": Color("ff8a3d"),
	"tank": Color("4fa3ff"),
	"support": Color("6cd36c"),
}

var unit_id := ""
var side := ""
var team := ""                   # "A"（世界下方）| "B"（世界上方）；1v1 player = A、opponent = B
var creature_id := ""
var sprites = null               # SpriteLibrary.SpriteSet
var position := Vector2.ZERO
var radius := 18.0
var dir := 0
var state := ""
var target_id := ""
var anim_name := "idle"
var anim_time := 0.0
var anim_rate := 1.0
var hurt_timer := 0.0
var flash_timer := 0.0
var shake_timer := 0.0
var enter_timer := 0.0
var faint_time := -1.0           # >=0 表示正在播放倒地
var hp_ratio := 1.0
var hp_shown := 1.0              # 缓动显示的 HP
var hp_lag := 1.0                # 受击后延迟下落的白色残影
var visible := true
# 攻击前摇
var windup_total := 0.0
var windup_t := -1.0             # <0 表示没有前摇
var windup_move_id := ""
var windup_target_id := ""
var alive_view := true           # 倒地淡出完成后为 false
# v2
var flip := false                # 显示坐标是否旋转 180°
var arena_size := Vector2(480, 576)
var remote := false              # 远程模式：位置插值
var target_position := Vector2.ZERO   # sim 位置换算到显示坐标后的目标
var shield_left := 0.0
var signature_charge := 0.0
# v3
var role := ""
var is_partner := false
var partner_left := 0.0
var partner_total := 8.0
var evolution_stage := 1
var max_stage := 1
var statuses: Dictionary = {}    # status id -> 剩余秒（只读引用 sim 数据）
var signature_cooldown := 0.0
var sig_ready_t := 0.0           # 专属牌生成以来的秒数（快照之间本地连续递增）
var _sig_ready_sim := -1.0
var evo_flash := 0.0
var evo_aura := 0.0
var stage_sprites: Dictionary = {}   # stage -> SpriteSet（配置给出阶段 sprite_dir 时）
var base_sprites = null


static func _g(u, key: String, fallback):
	var v = u.get(key)
	return v if v != null else fallback


func to_display(p: Vector2) -> Vector2:
	return arena_size - p if flip else p


func init_from_unit(u, sprite_set, p_flip: bool = false, p_arena_size: Vector2 = Vector2(480, 576), p_team: String = "") -> void:
	unit_id = str(u.id)
	side = str(u.side)
	team = p_team if p_team != "" else ("B" if side == "opponent" or side.begins_with("b") else "A")
	creature_id = str(u.creature_id)
	sprites = sprite_set
	base_sprites = sprite_set
	flip = p_flip
	arena_size = p_arena_size
	position = to_display(_vec(u.position))
	target_position = position
	radius = float(u.radius)
	var f: Vector2 = _vec(u.facing)
	if flip:
		f = -f
	var own_up := (team == "A") != flip
	dir = SpriteLibrary.dir_index(f) if f.length_squared() > 0.0001 else (4 if own_up else 0)
	state = str(u.state)
	hp_ratio = _ratio(u)
	hp_shown = hp_ratio
	hp_lag = hp_ratio
	anim_name = _anim_for_state(state)
	if state == "entering":
		enter_timer = ENTER_TIME
	if state == "fainted":
		# 首次出现就已倒地：直接视为淡出完成
		alive_view = false
	_read_v3(u, 0.0)


func _ratio(u) -> float:
	var mx: float = maxf(1.0, float(u.max_hp))
	return clampf(float(u.hp) / mx, 0.0, 1.0)


func _anim_for_state(s: String) -> String:
	if s == "attacking":
		return "attack"
	if s == "hurt":
		return "hurt"
	if s == "fainted":
		return "faint"
	if WALK_STATES.has(s):
		return "walk"
	return "idle"


func _set_anim(n: String, restart: bool = false) -> void:
	if n != anim_name or restart:
		anim_name = n
		anim_time = 0.0
		anim_rate = 1.0


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


# 直接跳到目标位置（出生 / 换人）
func snap_to(display_pos: Vector2) -> void:
	position = display_pos
	target_position = display_pos


# 每帧同步 sim 中的单位
func update(delta: float, u) -> void:
	target_position = to_display(_vec(u.position))
	if remote and position.distance_to(target_position) <= REMOTE_SNAP_DIST:
		position += (target_position - position) * (1.0 - exp(-REMOTE_RATE * delta))
	else:
		position = target_position
	var f: Vector2 = _vec(u.facing)
	if f.length_squared() > 0.0001:
		dir = SpriteLibrary.dir_index(-f if flip else f)
	var sl = u.get("shield_time_left")
	shield_left = float(sl) if sl != null else 0.0
	var sc = u.get("signature_charge")
	signature_charge = float(sc) if sc != null else 0.0
	hp_ratio = _ratio(u)
	target_id = str(u.target_id)
	_read_v3(u, delta)
	evo_flash = maxf(0.0, evo_flash - delta)
	evo_aura = maxf(0.0, evo_aura - delta)
	var s: String = str(u.state)
	if s != state:
		_on_state_changed(state, s)
		state = s
	hurt_timer = maxf(0.0, hurt_timer - delta)
	flash_timer = maxf(0.0, flash_timer - delta)
	shake_timer = maxf(0.0, shake_timer - delta)
	enter_timer = maxf(0.0, enter_timer - delta)
	if windup_t >= 0.0:
		windup_t += delta
		if windup_t > windup_total + 0.08 or (state != "attacking" and windup_t > 0.05):
			windup_t = -1.0
	# 动画选择：倒地 > 受击短暂覆盖 > 状态
	var want := _anim_for_state(state)
	if state == "fainted":
		want = "faint"
	elif hurt_timer > 0.0 and state != "attacking":
		want = "hurt"
	_set_anim(want)
	anim_time += delta * anim_rate * (WALK_ANIM_RATE if anim_name == "walk" else (IDLE_ANIM_RATE if anim_name == "idle" else 1.0))
	if faint_time >= 0.0:
		faint_time += delta
		if faint_time > _faint_total() + FAINT_HOLD_TIME + FAINT_FADE_TIME:
			alive_view = false
	# HP 条：显示值快速跟随，残影延迟下落
	hp_shown = move_toward(hp_shown, hp_ratio, delta * 2.5)
	if hp_lag < hp_shown:
		hp_lag = hp_shown
	elif hurt_timer <= 0.0:
		hp_lag = move_toward(hp_lag, hp_shown, delta * 0.8)


# v3 字段（鸭子类型：核心尚未提供的字段取缺省值）
func _read_v3(u, delta: float) -> void:
	role = str(_g(u, "role", ""))
	is_partner = bool(_g(u, "is_partner", false))
	partner_left = float(_g(u, "partner_time_left", 0.0))
	if is_partner and partner_left > partner_total:
		partner_total = partner_left
	var st = _g(u, "evolution_stage", 1)
	var stage := maxi(1, int(st))
	max_stage = maxi(stage, int(_g(u, "max_evolution_stage", 1)))
	if stage != evolution_stage:
		evolution_stage = stage
		var alt = stage_sprites.get(stage)
		sprites = alt if alt != null else base_sprites
	var sts = _g(u, "statuses", {})
	statuses = sts if sts is Dictionary else {}
	signature_cooldown = float(_g(u, "signature_cooldown", 0.0))
	var srt: float = float(_g(u, "signature_ready_time", 0.0))
	if signature_charge < 0.999:
		sig_ready_t = 0.0
		_sig_ready_sim = -1.0
	elif not is_equal_approx(srt, _sig_ready_sim):
		_sig_ready_sim = srt
		sig_ready_t = srt
	elif srt > 0.0:
		# 两次快照之间本地推进；sim 侧尚未开始计时（srt == 0：入场中 / 未满级）时不推进
		sig_ready_t += delta


func on_evolved() -> void:
	evo_flash = EVO_FLASH_TIME
	evo_aura = EVO_AURA_TIME


func _on_state_changed(old: String, s: String) -> void:
	if s == "entering":
		enter_timer = ENTER_TIME
		alive_view = true
		faint_time = -1.0
	elif s == "fainted":
		start_faint()
		shield_left = 0.0
	elif old == "fainted":
		faint_time = -1.0
		alive_view = true


func _faint_total() -> float:
	if sprites == null:
		return 0.6
	var a = sprites.get_anim("faint")
	return a.total_time if a != null else 0.6


func start_faint() -> void:
	if faint_time < 0.0:
		faint_time = 0.0
		_set_anim("faint", true)
		windup_t = -1.0


func start_enter() -> void:
	enter_timer = ENTER_TIME
	alive_view = true
	faint_time = -1.0


func on_attack_started(move_id: String, p_target_id: String, windup: float) -> void:
	windup_move_id = move_id
	windup_target_id = p_target_id
	windup_total = maxf(0.05, windup)
	windup_t = 0.0
	_set_anim("attack", true)
	# 攻击动画拉伸到前摇 + 少许收招时间
	var a = sprites.get_anim("attack") if sprites != null else null
	if a != null and a.total_time > 0.0:
		anim_rate = clampf(a.total_time / (windup_total + 0.15), 0.5, 2.0)


func on_damaged() -> void:
	hurt_timer = HURT_TIME
	flash_timer = FLASH_TIME
	shake_timer = SHAKE_TIME
	if state != "fainted" and state != "attacking":
		_set_anim("hurt", true)


func windup_progress() -> float:
	if windup_t < 0.0:
		return -1.0
	return clampf(windup_t / windup_total, 0.0, 1.0)


func is_drawable() -> bool:
	return alive_view and visible


# 当前帧贴图（可能为 null）
func current_texture() -> Texture2D:
	if sprites == null:
		return null
	var a = sprites.get_anim(anim_name)
	if a == null:
		return null
	var looping: bool = a.loop
	return a.get_frame(dir, anim_time, looping)


func sprite_rect(tex: Texture2D, extra_scale: float = 1.0) -> Rect2:
	var foot: Vector2 = sprites.foot_offset if sprites != null else Vector2(0, 4)
	var size := tex.get_size() * SPRITE_SCALE * extra_scale
	var center := position - foot * SPRITE_SCALE * extra_scale
	return Rect2(center - size * 0.5, size)


# 透明度：入场闪烁渐显、倒地淡出
func current_alpha() -> float:
	var a := 1.0
	if enter_timer > 0.0:
		var p := 1.0 - enter_timer / ENTER_TIME
		a = p
		if int(enter_timer * 20.0) % 2 == 0:
			a *= 0.45
	if faint_time >= 0.0:
		var fade_start := _faint_total() + FAINT_HOLD_TIME
		if faint_time > fade_start:
			a *= clampf(1.0 - (faint_time - fade_start) / FAINT_FADE_TIME, 0.0, 1.0)
	return a


func current_scale() -> float:
	var base := 1.0 + STAGE_SCALE_STEP * float(evolution_stage - 1)
	if evo_flash > 0.0:
		base *= 1.0 + 0.18 * sin((1.0 - evo_flash / EVO_FLASH_TIME) * PI)
	if enter_timer > 0.0:
		var p := 1.0 - enter_timer / ENTER_TIME
		# 轻微回弹
		return base * (0.4 + 0.6 * p + sin(p * PI) * 0.12)
	return base


func shake_offset(now: float) -> Vector2:
	if shake_timer <= 0.0:
		return Vector2.ZERO
	var k := shake_timer / SHAKE_TIME
	return Vector2(sin(now * 75.0) * 3.0 * k, 0.0)


# ---------------------------------------------------------------- 绘制

# 脚下阴影 + 阵营底圈（椭圆，用变换压扁）
func draw_ground(ci: CanvasItem, side_color: Color, partner_color: Color = Color("7cf2c2")) -> void:
	var a := current_alpha()
	if a <= 0.01:
		return
	var r := radius * 1.05
	ci.draw_set_transform(position, 0.0, Vector2(1.0, 0.42))
	ci.draw_circle(Vector2.ZERO, r, Color(0, 0, 0, 0.32 * a))
	if faint_time < 0.0:
		if is_partner:
			# 伙伴：底部柔光 + 旋转虚线双环，与主战的实线底圈区分
			ci.draw_circle(Vector2.ZERO, r + 8.0, Color(partner_color, 0.16 * a))
			var segs := 10
			var spin := fmod(float(Time.get_ticks_msec()) * 0.0012, TAU)
			for k in segs:
				var a0 := spin + TAU * float(k) / float(segs)
				ci.draw_arc(Vector2.ZERO, r + 3.0, a0, a0 + TAU / float(segs) * 0.55, 6, Color(partner_color, 0.95 * a), 3.5, true)
			ci.draw_arc(Vector2.ZERO, r + 8.0, 0.0, TAU, 32, Color(side_color, 0.45 * a), 2.0, true)
		else:
			ci.draw_arc(Vector2.ZERO, r + 2.0, 0.0, TAU, 32, Color(side_color, 0.9 * a), 3.0, true)
			ci.draw_arc(Vector2.ZERO, r + 5.0, 0.0, TAU, 32, Color(side_color, 0.28 * a), 2.0, true)
		if max_stage > 1 and evolution_stage >= max_stage:
			# 最终形态：常驻细金环
			ci.draw_arc(Vector2.ZERO, r + 11.0, 0.0, TAU, 40, Color(GOLD, 0.55 * a), 2.0, true)
		if evo_aura > 0.0:
			var k2 := evo_aura / EVO_AURA_TIME
			var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.012)
			ci.draw_circle(Vector2.ZERO, r + 14.0 + 6.0 * pulse, Color(GOLD, 0.22 * k2 * a))
			ci.draw_arc(Vector2.ZERO, r + 16.0 + 6.0 * pulse, 0.0, TAU, 40, Color(GOLD, 0.8 * k2 * a), 3.0, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func draw_sprite(ci: CanvasItem, now: float) -> void:
	var tex := current_texture()
	var a := current_alpha()
	if tex == null or a <= 0.01:
		return
	var r := sprite_rect(tex, current_scale())
	r.position += shake_offset(now)
	var mod := Color(1, 1, 1, a)
	if evo_flash > EVO_FLASH_TIME * 0.35:
		mod = Color(4.0, 3.6, 2.2, a)
	elif flash_timer > 0.0 or enter_timer > ENTER_TIME * 0.5:
		# 超过 1 的调制在兼容渲染器中会被夹到接近纯白，用作闪白
		mod = Color(4.0, 4.0, 4.0, a)
	ci.draw_texture_rect(tex, r, false, mod)


func draw_hp_bar(ci: CanvasItem, side_color: Color, partner_color: Color = Color("7cf2c2")) -> void:
	if faint_time >= 0.0 or enter_timer > ENTER_TIME * 0.6:
		return
	var a := current_alpha()
	var top := position.y - 64.0
	var bar := Rect2(position.x - HP_BAR_W * 0.5, top, HP_BAR_W, HP_BAR_H)
	ci.draw_rect(bar.grow(2.0), Color(0.04, 0.07, 0.09, 0.85 * a))
	ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_lag, bar.size.y)), Color(1, 0.95, 0.85, 0.85 * a))
	ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_shown, bar.size.y)), Color(hp_color(hp_shown), a))
	# 阵营色小标记（伙伴为伙伴色）
	ci.draw_rect(Rect2(bar.position + Vector2(-2.0, -5.0), Vector2(10.0, 3.0)), Color(partner_color if is_partner else side_color, a))
	if role != "":
		draw_role_badge(ci, Vector2(bar.position.x - 10.0, top + HP_BAR_H * 0.5), role, 7.0, a)
	if is_partner:
		_draw_partner_badge(ci, Vector2(bar.end.x + 11.0, top + HP_BAR_H * 0.5), partner_color, a)
	if max_stage > 1:
		draw_stage_stars(ci, Vector2(position.x, top - 10.0), evolution_stage, max_stage, 6.5, a)
	_draw_status_icons(ci, Vector2(position.x, top - (26.0 if max_stage > 1 else 13.0)), a)


# 伙伴徽章：伙伴色菱形 + 双点（"成对"），外圈为助战剩余时间环
func _draw_partner_badge(ci: CanvasItem, c: Vector2, col: Color, a: float) -> void:
	var r := 7.0
	ci.draw_circle(c, r + 4.0, Color(0.04, 0.07, 0.09, 0.85 * a))
	var frac := clampf(partner_left / maxf(0.1, partner_total), 0.0, 1.0)
	ci.draw_arc(c, r + 2.5, -PI * 0.5, -PI * 0.5 + TAU * frac, 24, Color(col, a), 3.0, false)
	var dia := PackedVector2Array([c + Vector2(0, -r * 0.8), c + Vector2(r * 0.8, 0), c + Vector2(0, r * 0.8), c + Vector2(-r * 0.8, 0)])
	ci.draw_colored_polygon(dia, Color(col, a))
	ci.draw_circle(c + Vector2(-2.2, 0), 1.6, Color(0.04, 0.07, 0.09, a))
	ci.draw_circle(c + Vector2(2.2, 0), 1.6, Color(0.04, 0.07, 0.09, a))


func _draw_status_icons(ci: CanvasItem, center: Vector2, a: float) -> void:
	if statuses.is_empty():
		return
	var ids: Array[String] = []
	for sid in STATUS_ORDER:
		if statuses.has(sid):
			ids.append(sid)
	for sid in statuses:
		if not ids.has(str(sid)):
			ids.append(str(sid))
	var n := mini(ids.size(), 5)
	var step := 18.0
	var x0 := center.x - step * float(n - 1) * 0.5
	for i in n:
		draw_status_icon(ci, Vector2(x0 + step * float(i), center.y), ids[i], 7.5, a, float(statuses.get(ids[i], 0.0)))


# 状态图标：底色圆 + 白色符号；剩余不足 1 秒时闪烁
static func draw_status_icon(ci: CanvasItem, c: Vector2, sid: String, r: float, a: float, left: float = 9.0) -> void:
	var col: Color = STATUS_COLORS.get(sid, Color("c4ced5"))
	if left < 1.0 and int(float(Time.get_ticks_msec()) / 120.0) % 2 == 0:
		a *= 0.45
	ci.draw_circle(c, r + 1.5, Color(0.04, 0.07, 0.09, 0.85 * a))
	ci.draw_circle(c, r, Color(col, a))
	var w := Color(1, 1, 1, a)
	var lw := maxf(1.2, r * 0.28)
	match sid:
		"atk_up":
			ci.draw_line(c + Vector2(0, r * 0.6), c + Vector2(0, -r * 0.55), w, lw)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.45, -r * 0.1), c + Vector2(0, -r * 0.6), c + Vector2(r * 0.45, -r * 0.1)]), w, lw)
		"def_up":
			var sh := PackedVector2Array([c + Vector2(-r * 0.5, -r * 0.5), c + Vector2(r * 0.5, -r * 0.5), c + Vector2(r * 0.5, 0.0), c + Vector2(0, r * 0.6), c + Vector2(-r * 0.5, 0.0), c + Vector2(-r * 0.5, -r * 0.5)])
			ci.draw_polyline(sh, w, lw)
		"slow":
			for k in 2:
				var y := -r * 0.3 + float(k) * r * 0.45
				ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.45, y - r * 0.2), c + Vector2(0, y + r * 0.15), c + Vector2(r * 0.45, y - r * 0.2)]), w, lw)
		"regen":
			ci.draw_line(c + Vector2(-r * 0.55, 0), c + Vector2(r * 0.55, 0), w, lw * 1.2)
			ci.draw_line(c + Vector2(0, -r * 0.55), c + Vector2(0, r * 0.55), w, lw * 1.2)
		"burn":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.7), c + Vector2(r * 0.45, r * 0.15), c + Vector2(0, r * 0.6), c + Vector2(-r * 0.45, r * 0.15)]), w)
		"poisoned":
			ci.draw_circle(c + Vector2(-r * 0.25, r * 0.12), r * 0.23, w)
			ci.draw_circle(c + Vector2(r * 0.24, -r * 0.28), r * 0.16, w)
		"mark":
			ci.draw_arc(c, r * 0.5, 0.0, TAU, 12, w, lw, true)
			ci.draw_line(c + Vector2(-r * 0.8, 0), c + Vector2(-r * 0.25, 0), w, lw)
			ci.draw_line(c + Vector2(r * 0.25, 0), c + Vector2(r * 0.8, 0), w, lw)
		"taunt":
			ci.draw_line(c + Vector2(0, -r * 0.6), c + Vector2(0, r * 0.15), Color(0.1, 0.08, 0.02, a), lw * 1.2)
			ci.draw_circle(c + Vector2(0, r * 0.45), lw * 0.6, Color(0.1, 0.08, 0.02, a))
		_:
			ci.draw_circle(c, r * 0.3, w)


# 职业徽章：远程 = 箭、近战 = 爪痕、肉盾 = 盾、辅助 = 十字
static func draw_role_badge(ci: CanvasItem, c: Vector2, p_role: String, r: float, a: float) -> void:
	var col: Color = ROLE_COLORS.get(p_role, Color("c4ced5"))
	ci.draw_circle(c, r + 1.5, Color(0.04, 0.07, 0.09, 0.85 * a))
	ci.draw_arc(c, r, 0.0, TAU, 20, Color(col, a), 1.6, true)
	var lw := maxf(1.2, r * 0.26)
	var cc := Color(col, a)
	match p_role:
		"ranged":
			ci.draw_line(c + Vector2(-r * 0.55, r * 0.55), c + Vector2(r * 0.5, -r * 0.5), cc, lw)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.65, -r * 0.65), c + Vector2(r * 0.05, -r * 0.5), c + Vector2(r * 0.5, -r * 0.05)]), cc)
		"melee":
			for k in 3:
				var dx := (float(k) - 1.0) * r * 0.38
				ci.draw_line(c + Vector2(dx - r * 0.25, -r * 0.55), c + Vector2(dx + r * 0.25, r * 0.55), cc, lw)
		"tank":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.5, -r * 0.55), c + Vector2(r * 0.5, -r * 0.55), c + Vector2(r * 0.5, 0.0), c + Vector2(0, r * 0.65), c + Vector2(-r * 0.5, 0.0)]), cc)
		"support":
			ci.draw_line(c + Vector2(-r * 0.55, 0), c + Vector2(r * 0.55, 0), cc, lw * 1.3)
			ci.draw_line(c + Vector2(0, -r * 0.55), c + Vector2(0, r * 0.55), cc, lw * 1.3)


# 阶段星标：已达阶段实心金星，未达阶段空心暗星
static func draw_stage_stars(ci: CanvasItem, center: Vector2, stage: int, p_max: int, r: float, a: float) -> void:
	var n := maxi(1, p_max)
	var step := r * 2.4
	var x0 := center.x - step * float(n - 1) * 0.5
	for i in n:
		var c := Vector2(x0 + step * float(i), center.y)
		var pts := PackedVector2Array()
		for k in 10:
			var ang := -PI * 0.5 + PI * float(k) / 5.0
			var rad := r if k % 2 == 0 else r * 0.45
			pts.append(c + Vector2(cos(ang), sin(ang)) * rad)
		if i < stage:
			ci.draw_colored_polygon(pts, Color(GOLD, a))
			pts.append(pts[0])
			ci.draw_polyline(pts, Color(0.25, 0.15, 0.0, a), 1.0, true)
		else:
			pts.append(pts[0])
			ci.draw_polyline(pts, Color(0.75, 0.75, 0.75, 0.7 * a), 1.2, true)


static func hp_color(r: float) -> Color:
	if r > 0.5:
		return Color("60df85")
	if r > 0.22:
		return Color("f4cb61")
	return Color("f0584d")
