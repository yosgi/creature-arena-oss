extends RefCounted

# 单个单位的画面状态：动画选择与计时、受击闪白/抖动、入场/倒地淡出、攻击前摇提示、HP 条缓动。
# 不持有 Node；由 arena_view 的单位层在 _draw 中调用 draw_* 绘制（世界坐标）。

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

var unit_id := ""
var side := ""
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


func init_from_unit(u, sprite_set) -> void:
	unit_id = str(u.id)
	side = str(u.side)
	creature_id = str(u.creature_id)
	sprites = sprite_set
	position = u.position
	radius = float(u.radius)
	var f: Vector2 = u.facing
	dir = SpriteLibrary.dir_index(f) if f.length_squared() > 0.0001 else (4 if side == "player" else 0)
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


# 每帧同步 sim 中的单位
func update(delta: float, u) -> void:
	position = u.position
	var f: Vector2 = u.facing
	if f.length_squared() > 0.0001:
		dir = SpriteLibrary.dir_index(f)
	hp_ratio = _ratio(u)
	target_id = str(u.target_id)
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
	anim_time += delta * anim_rate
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


func _on_state_changed(old: String, s: String) -> void:
	if s == "entering":
		enter_timer = ENTER_TIME
		alive_view = true
		faint_time = -1.0
	elif s == "fainted":
		start_faint()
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
	if enter_timer > 0.0:
		var p := 1.0 - enter_timer / ENTER_TIME
		# 轻微回弹
		return 0.4 + 0.6 * p + sin(p * PI) * 0.12
	return 1.0


func shake_offset(now: float) -> Vector2:
	if shake_timer <= 0.0:
		return Vector2.ZERO
	var k := shake_timer / SHAKE_TIME
	return Vector2(sin(now * 75.0) * 3.0 * k, 0.0)


# ---------------------------------------------------------------- 绘制

# 脚下阴影 + 阵营底圈（椭圆，用变换压扁）
func draw_ground(ci: CanvasItem, side_color: Color) -> void:
	var a := current_alpha()
	if a <= 0.01:
		return
	var r := radius * 1.05
	ci.draw_set_transform(position, 0.0, Vector2(1.0, 0.42))
	ci.draw_circle(Vector2.ZERO, r, Color(0, 0, 0, 0.32 * a))
	if faint_time < 0.0:
		ci.draw_arc(Vector2.ZERO, r + 2.0, 0.0, TAU, 32, Color(side_color, 0.9 * a), 3.0, true)
		ci.draw_arc(Vector2.ZERO, r + 5.0, 0.0, TAU, 32, Color(side_color, 0.28 * a), 2.0, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func draw_sprite(ci: CanvasItem, now: float) -> void:
	var tex := current_texture()
	var a := current_alpha()
	if tex == null or a <= 0.01:
		return
	var r := sprite_rect(tex, current_scale())
	r.position += shake_offset(now)
	var mod := Color(1, 1, 1, a)
	if flash_timer > 0.0 or enter_timer > ENTER_TIME * 0.5:
		# 超过 1 的调制在兼容渲染器中会被夹到接近纯白，用作闪白
		mod = Color(4.0, 4.0, 4.0, a)
	ci.draw_texture_rect(tex, r, false, mod)


func draw_hp_bar(ci: CanvasItem, side_color: Color) -> void:
	if faint_time >= 0.0 or enter_timer > ENTER_TIME * 0.6:
		return
	var a := current_alpha()
	var top := position.y - 64.0
	var bar := Rect2(position.x - HP_BAR_W * 0.5, top, HP_BAR_W, HP_BAR_H)
	ci.draw_rect(bar.grow(2.0), Color(0.04, 0.07, 0.09, 0.85 * a))
	ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_lag, bar.size.y)), Color(1, 0.95, 0.85, 0.85 * a))
	ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_shown, bar.size.y)), Color(hp_color(hp_shown), a))
	# 阵营色小标记
	ci.draw_rect(Rect2(bar.position + Vector2(-2.0, -5.0), Vector2(10.0, 3.0)), Color(side_color, a))


static func hp_color(r: float) -> Color:
	if r > 0.5:
		return Color("60df85")
	if r > 0.22:
		return Color("f4cb61")
	return Color("f0584d")
