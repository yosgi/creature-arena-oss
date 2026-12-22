extends RefCounted

# 单个单位的画面状态：动画选择与计时、受击闪白/抖动、入场/倒地淡出、攻击前摇提示、HP 条缓动。
# 不持有 Node；由 arena_view 的单位层在 _draw 中调用 draw_* 绘制。
# v3：伙伴（虚线描边 + 徽章 + 助战剩余时间环）、进化阶段（星标 1–3、体型略增、进化闪光与光环、可选的阶段精灵）、
# 职业小徽章、状态图标（atk_up / def_up / slow / regen / burn / mark / taunt），以及自动绝招倒计时所需的本地计时。
# v5：体型 visual_scale（快照字段；缺省时按阶段 +6%）以脚底为锚点绘制，形态切换时短暂放大过渡；碰撞半径随快照 radius 更新；
# 状态为 {id: {time_left, stacks}}（兼容旧的 {id: 秒}），类别见 vfx_library.gd；控制状态（麻痹 / 睡眠 / 眩晕）改变精灵着色与动作，
# 速度增益记录最近位置供残影。状态图标行（含层数与剩余秒数）由 arena_view 在 Overlay 屏幕层绘制，保证手机字号。
# position / dir 均为"显示坐标"：flip（viewer_side == opponent）时世界坐标绕战场中心旋转 180°，
# 朝向向量取反后再取八方向索引。remote 模式下 position 对 sim 位置做指数逼近（快照之间平滑）。
# v7：血条左侧为五定位徽章（role_badge.gd，旧职业 id 仍按旧样式）；血条下方为个性计数层数标记（identity_state.counters，
# 每个计数最多 5 个）；被击退时精灵短暂压扁回弹（on_knockback）。
# 顿帧（hit_stop）：重击 / 暴击 / 绝招命中时攻守双方的精灵动画与受击计时（闪白、受击、抖动、压扁）短暂停住；
# 只冻结画面时钟，位置、朝向、前摇与倒地仍按 sim 推进。单次 ≤ HIT_STOP_MAX，连续受击一串合计 ≤ HIT_STOP_CHAIN，
# 解冻满 HIT_STOP_RECOVER 后才重新计串，密集命中不会叠成长时间定格。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const RoleBadge := preload("res://scripts/view/role_badge.gd")
const CombatMotion := preload("res://scripts/view/combat_motion.gd")

const SPRITE_SCALE := 2.5        # 源像素 → 世界单位（略大于地形的 2×，保证手机上角色可读）
const OVERSIZE_THRESHOLD := 130.0
const OVERSIZE_SCALE := 0.80
const HURT_TIME := 0.32
const FLASH_TIME := 0.10
const BASIC_FLASH_TIME := 0.07
const SHAKE_TIME := 0.22
const ENTER_TIME := 0.45
const ENTER_BALL_TIME := 0.2      # 精灵球飞行段：精灵与血条隐藏，落地开球后才开始入场回弹（0.2 + 0.45 仍在 0.6 秒 entering 内基本完成）
const FAINT_DIM := Color(0.5, 0.5, 0.56)   # 倒地时压暗 + 偏冷灰（兼容渲染器无着色器，用调制近似去饱和）
const FAINT_FADE_TIME := 0.7
const FAINT_HOLD_TIME := 0.25
const HP_BAR_W := 44.0
const HP_BAR_H := 6.0
const WALK_STATES := ["seeking", "approaching", "retreating"]
const WALK_ANIM_RATE := 0.84
const IDLE_ANIM_RATE := 0.9
const REMOTE_RATE := 14.0        # 远程插值指数逼近速率（1/秒）：每帧 position += (目标 - position) × (1 - e^(-rate·dt))
const REMOTE_SNAP_DIST := 96.0   # 超过该距离直接跳到目标（换人出生点等瞬移）
const REMOTE_TURN_MARGIN := 0.14  # 八方向边界额外约 8°，抑制快照在边界两侧来回切换
const REMOTE_TURN_HOLD := 0.09    # 非攻击转身后短暂保持；大幅转向仍立即响应
const EVOLUTION_CUE_TIME := 0.28
const STAGE_SCALE_STEP := 0.06   # 快照没有 visual_scale 时：每进化一阶体型放大（缺进化形态图时也能看出变化）
const SCALE_TRANSITION := 0.45   # 体型切换过渡时长（秒）
const SCALE_BUMP := 0.12         # 过渡中的短暂额外放大
const HEAD_H := 64.0             # 体型 1.0 时 HP 条相对脚底的高度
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
# 状态类别配色（v5 图标按类别画；旧状态 id 的颜色见 STATUS_COLORS）
const CATEGORY_COLORS := {
	"attack_up": Color("ff6b5e"), "defense_up": Color("4fa3ff"), "speed_up": Color("4fe0ff"), "crit_up": Color("ffcf5a"),
	"speed_down": Color("a88bff"), "attack_down": Color("c98a7e"), "defense_down": Color("7e98c9"),
	"paralysis": Color("ffe14d"), "sleep": Color("a6a5ff"), "stun": Color("ffb347"), "rooted": Color("9cdb76"), "protect": Color("a8ffe0"),
	"freeze": Color("a7eaff"), "guard": Color("f1ce82"), "phasing": Color("c2d3ea"),
	"heal_block": Color("fc7890"), "action_down": Color("bab4dc"),
	"heal": Color("6cd36c"), "burn": Color("ff8a3d"), "poison": Color("be67df"), "mark": Color("ff3b5c"), "taunt": Color("ffd23f"),
	"other": Color("c4ced5"),
}
const AILMENT_TINTS := {
	"burn": Color(1.13, 0.83, 0.69),
	"poison": Color(1.07, 0.76, 1.14),
	"phasing": Color(0.72, 0.83, 1.02, 0.74),
}
const ROLE_COLORS := RoleBadge.LEGACY_COLORS   # 旧职业配色（兼容旧调用；五定位配色见 RoleBadge.COLORS）
const ROLE_BADGE_R := 8.5       # 血条左侧定位徽章半径（世界单位；手机竖屏下约 6 物理像素，外形仍可辨）
const COUNTER_PIPS_MAX := 5      # 个性计数（identity_state.counters）最多显示的层数标记
const BELLY_HIT_TIME := 0.29
const AQUA_RING_PULSE_TIME := 0.28
const SQUASH_TIME := 0.22        # 被击退时的压扁回弹时长
const HIT_STOP_MAX := 0.08       # 单次顿帧上限（秒）
const HIT_STOP_CHAIN := 0.1      # 一串连续顿帧的合计上限
const HIT_STOP_RECOVER := 0.2    # 解冻后恢复这么久才重新计串

var unit_id := ""
var side := ""
var ailment_tint := Color.WHITE
var team := ""                   # "A"（世界下方）| "B"（世界上方）；1v1 player = A、opponent = B
var creature_id := ""
var sprites = null               # SpriteLibrary.SpriteSet
var appearance_sprites = null
var action_scale := 1.0
var body_drop_press := 0.0
var bear_paw_heat := 0.0
var waterfall_left := 0.0
var position := Vector2.ZERO
var hop_height := 0.0              # Visual lift above the ground marker during Earthquake.
var radius := 18.0
var dir := 0
var state := ""
var target_id := ""
var anim_name := "idle"
var anim_time := 0.0
var anim_rate := 1.0
var hurt_timer := 0.0
var flash_timer := 0.0
var _soft_hit_flash := false
var shake_timer := 0.0
var enter_timer := 0.0
var enter_hold := 0.0            # >0：精灵球仍在飞，精灵隐藏，enter_timer 暂停
var faint_time := -1.0           # >=0 表示正在播放倒地
var hp_ratio := 1.0
var veil := 1.0                 # 剧情战退场时整只渐渐隐进雨雾（1 = 正常；ArenaView 按 sim.story_view 设置）
var hp_shown := 1.0              # 缓动显示的 HP
var hp_lag := 1.0                # 受击后延迟下落的白色残影
var visible := true
# 攻击前摇
var signature_recoil := Vector2.ZERO
var belly_windup := 0.0
var belly_hit := 0.0
var belly_push := Vector2.ZERO
var aqua_ring_pulse := 0.0
var root_close_left := 0.0
var root_mesh_axis := Vector2.LEFT
var wing_rush_left := 0.0
var horn_drill_left := 0.0
var horn_drill_heading := Vector2.RIGHT
var wing_rush_heading := Vector2.RIGHT
var shield_hit_left := 0.0
var shield_hit_side := Vector2.UP
var recovery_cue_left := 0.0
var recovery_cue_total := 0.0
var _clash_pose_left := 0.0
var _clash_strike_left := 0.0
var _clash_strike_seconds := 0.17
var clash_victory_left := 0.0
var shear_tint_left := 0.0
const FLAME_POUNCE_LIFT_TIME := 0.235
const ELASTIC_RECOIL_TIME := 0.32
const RETURN_KICK_TURN_TIME := 0.21
var return_kick_plant := 0.0
var flame_pounce_left := 0.0
var elastic_recoil_left := 0.0
var _elastic_axis := Vector2.RIGHT
var _clash_victory_seconds := 0.49
var windup_total := 0.0
var windup_t := -1.0             # <0 表示没有前摇
var windup_move_id := ""
var windup_direction := Vector2.ZERO
var windup_target_id := ""
var alive_view := true           # 倒地淡出完成后为 false
# v2
var flip := false                # 显示坐标是否旋转 180°
var arena_size := Vector2(480, 576)
var remote := false              # 远程模式：位置插值
var target_position := Vector2.ZERO   # sim 位置换算到显示坐标后的目标
var _remote_turn_hold := 0.0
var shield_left := 0.0
var shield_move_id := ""
var signature_charge := 0.0
# v3
var role := ""
var is_partner := false
var partner_left := 0.0
var partner_total := 8.0
var evolution_stage := 1
var max_stage := 1
var statuses: Dictionary = {}    # status id -> {time_left, stacks}（每帧由快照归一，兼容旧格式）
var status_defs: Dictionary = {} # config.statuses（类别推断用，arena_view 注入）
var status_sources: Dictionary = {}  # 本地核心的 status_sources（{id: {source_id, move_id}}），用于按招式取持续特效
var signature_cooldown := 0.0
var sig_ready_t := 0.0           # 专属牌生成以来的秒数（快照之间本地连续递增）
var _sig_ready_sim := -1.0
var evolution_cue := 0.0
var stage_sprites: Dictionary = {}   # stage -> SpriteSet（配置给出阶段 sprite_dir 时）
var stage_sprite_dirs: Dictionary = {} # stage -> sprite_dir；到达该阶段才解码
var sprite_library = null
var placeholder_color := Color("c4ced5")
var base_sprites = null
# v5 体型与控制
var visual_scale := 1.0          # 目标体型（快照 visual_scale）
var scale_shown := 1.0           # 当前显示体型（过渡中）
var breath_active := false
var hold_attack_pose := false
var shell_active := false
var brace_left := 0.0
var _scale_from := 1.0
var _scale_t := -1.0             # >=0 过渡中
var _has_visual_scale := false
var control := ""                # 当前控制类别：paralysis / sleep / stun / ""
var protected := false
# v7 个性（docs/v7_unite_contract.md 第 2 节；快照缺字段时取缺省）
var stance := ""
var counters: Array = []         # [{id, n}]（identity_state.counters 中 n > 0 的计数，按 id 排序）
var counter_flash := 0.0         # 计数变化 / counter_add 时的标记闪光
var squash_t := 0.0              # 被击退：横向拉伸、纵向压扁后回弹
var hit_stop_left := 0.0         # 剩余顿帧（>0 时画面时钟停住）
var _hit_stop_chain := 0.0       # 本串已累计的顿帧
var _hit_stop_rest := 0.0        # 解冻后经过的时间
var _squash_dir := Vector2.RIGHT
var last_pips: Array = []        # 最近一次 draw_hp_bar 画出的计数标记（测试用）
var motion = CombatMotion.new()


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
	_read_v5(u, 0.0, true)
	motion.clock = float(absi(unit_id.hash()) % 1000) * TAU / 1000.0


func _ratio(u) -> float:
	var mx: float = maxf(1.0, float(u.max_hp))
	return clampf(float(u.hp) / mx, 0.0, 1.0)


func _anim_for_state(s: String) -> String:
	if s == "attacking" or s == "channeling":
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
	motion.cancel()


# 每帧同步 sim 中的单位
func update(delta: float, u, keep_attack_pose := false) -> void:
	hold_attack_pose = keep_attack_pose
	target_position = to_display(_vec(u.position))
	if remote and position.distance_to(target_position) <= REMOTE_SNAP_DIST:
		position += (target_position - position) * (1.0 - exp(-REMOTE_RATE * delta))
	else:
		position = target_position
	var f: Vector2 = _vec(u.facing)
	if f.length_squared() > 0.0001:
		var display_facing: Vector2 = -f if flip else f
		if remote:
			_remote_turn_hold = maxf(0.0, _remote_turn_hold - delta)
			var desired := SpriteLibrary.dir_index(display_facing)
			var turning_angle := absf(SpriteLibrary.dir_vector(dir).angle_to(display_facing))
			var fast_turn := str(u.state) == "attacking" or str(u.state) == "channeling" or turning_angle >= PI * 0.5
			if fast_turn or (desired != dir and _remote_turn_hold <= 0.0 and turning_angle >= PI * 0.125 + REMOTE_TURN_MARGIN):
				dir = desired
				_remote_turn_hold = 0.0 if fast_turn else REMOTE_TURN_HOLD
		else:
			dir = SpriteLibrary.dir_index(display_facing)
			_remote_turn_hold = 0.0
	var sl = u.get("shield_time_left")
	shield_left = float(sl) if sl != null else 0.0
	var shield_source = u.get("shield_move_id")
	shield_move_id = str(shield_source) if shield_left > 0.0 and shield_source != null else ""
	var sc = u.get("signature_charge")
	signature_charge = float(sc) if sc != null else 0.0
	hp_ratio = _ratio(u)
	target_id = str(u.target_id)
	_read_v3(u, delta)
	_read_v5(u, delta, false)
	# 顿帧期间受击相关的画面计时与动画停住（vd = 画面时钟增量）
	var vd := tick_hit_stop(delta)
	brace_left = maxf(0.0, brace_left - vd)
	evolution_cue = maxf(0.0, evolution_cue - delta)
	counter_flash = maxf(0.0, counter_flash - delta)
	squash_t = maxf(0.0, squash_t - vd)
	var s: String = str(u.state)
	if s != state:
		_on_state_changed(state, s)
		state = s
	_clash_pose_left = maxf(0.0, _clash_pose_left - delta) if state in ["attacking", "channeling", "recovering", "idle"] else 0.0
	_clash_strike_left = maxf(0.0, _clash_strike_left - delta)
	clash_victory_left = maxf(0.0, clash_victory_left - delta)
	shear_tint_left = maxf(0.0, shear_tint_left - delta)
	flame_pounce_left = maxf(0.0, flame_pounce_left - delta)
	bear_paw_heat = maxf(0.0, bear_paw_heat - delta)
	return_kick_plant = maxf(0.0, return_kick_plant - delta) if state == "recovering" else 0.0
	elastic_recoil_left = maxf(0.0, elastic_recoil_left - vd)
	signature_recoil = signature_recoil.move_toward(Vector2.ZERO, delta * 62.0)
	belly_windup = maxf(0.0, belly_windup - delta)
	belly_hit = maxf(0.0, belly_hit - delta)
	aqua_ring_pulse = maxf(0.0, aqua_ring_pulse - delta)
	root_close_left = maxf(0.0, root_close_left - delta)
	shield_hit_left = maxf(0.0, shield_hit_left - delta)
	recovery_cue_left = maxf(0.0, recovery_cue_left - delta)
	hurt_timer = maxf(0.0, hurt_timer - vd)
	flash_timer = maxf(0.0, flash_timer - vd)
	shake_timer = maxf(0.0, shake_timer - vd)
	if enter_hold > 0.0 and state != "entering":
		enter_hold = 0.0   # 远程延迟：快照已离开 entering（可被攻击）时立刻现身，不再等精灵球
	if enter_hold > 0.0:
		enter_hold = maxf(0.0, enter_hold - delta)
	else:
		enter_timer = maxf(0.0, enter_timer - delta)
	if windup_t >= 0.0:
		windup_t += delta
		if windup_t > windup_total + 0.08 or (state != "attacking" and windup_t > 0.05):
			windup_t = -1.0
	motion.advance(delta, vd, state, control, SpriteLibrary.dir_vector(dir))
	# 动画选择：倒地 > 受击短暂覆盖 > 状态
	var want := _anim_for_state(state)
	if brace_left > 0.0 and state == "attacking":
		want = "idle"
	if state == "fainted":
		want = "faint"
	elif is_belly_braced() and state in ["attacking", "recovering", "idle"]:
		want = "idle"
	elif hold_attack_pose:
		want = "attack"
	elif hurt_timer > 0.0 and state != "attacking":
		want = "hurt"
	elif _clash_pose_left > 0.0 or _clash_strike_left > 0.0 or clash_victory_left > 0.0 \
			or (motion.recovering() and motion.kind != "signature"):
		want = "attack" # Finish the existing return frames while position keeps updating.
	_set_anim(want)
	var ctrl_rate := 1.0
	if control == "sleep":
		ctrl_rate = 0.0          # 睡眠：动作停住
	elif control == "paralysis":
		ctrl_rate = 0.45
	elif control in ["stun", "freeze"]:
		ctrl_rate = 0.2
	anim_time += vd * anim_rate * ctrl_rate * (WALK_ANIM_RATE * float(motion.profile.walk_rate) if anim_name == "walk" else (IDLE_ANIM_RATE if anim_name == "idle" else 1.0))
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
		if alt == null and sprite_library != null and stage_sprite_dirs.has(stage):
			var loaded = sprite_library.get_sprite_set(str(stage_sprite_dirs[stage]), placeholder_color)
			if loaded != null and not loaded.is_placeholder:
				alt = loaded
				stage_sprites[stage] = loaded
		sprites = alt if alt != null else base_sprites
	statuses = VfxLibrary.normalize_statuses(_g(u, "statuses", {}), _g(u, "status_stacks", null))
	var srcs = _g(u, "status_sources", {})
	status_sources = srcs if srcs is Dictionary else {}
	signature_cooldown = float(_g(u, "signature_cooldown", 0.0))
	stance = str(_g(u, "stance", ""))
	_read_counters(_g(u, "identity_state", {}))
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


# identity_state.counters：{id: {n, t}}（也兼容 {id: n}）；只保留 n > 0 的计数。层数增加时短暂闪光。
func _read_counters(state: Variant) -> void:
	var out: Array = []
	if state is Dictionary:
		var raw: Variant = (state as Dictionary).get("counters", {})
		if raw is Dictionary:
			var ids: Array = (raw as Dictionary).keys()
			ids.sort()
			for cid in ids:
				var v: Variant = (raw as Dictionary)[cid]
				var n := 0
				if v is Dictionary:
					n = int((v as Dictionary).get("n", 0))
				elif v is int or v is float:
					n = int(v)
				if n > 0:
					out.append({"id": str(cid), "n": n})
	if _counter_total(out) > _counter_total(counters):
		counter_flash = 0.35
	counters = out


static func _counter_total(list: Array) -> int:
	var n := 0
	for e in list:
		n += int((e as Dictionary)["n"])
	return n


func on_knockback(dir_disp: Vector2) -> void:
	squash_t = SQUASH_TIME
	if dir_disp.length_squared() > 0.0001:
		_squash_dir = dir_disp.normalized()


# v5：体型、半径、控制 / 保护、速度残影采样
func _read_v5(u, delta: float, first: bool) -> void:
	var r_v = u.get("radius")
	if r_v != null:
		radius = float(r_v)
	var form := str(_g(u, "form_id", creature_id))
	motion.configure(form if form != "" else creature_id, radius, str(_g(u, "type", "")), str(_g(u, "secondary_type", "")))
	var vs_v = u.get("visual_scale")
	var want := 1.0 + STAGE_SCALE_STEP * float(evolution_stage - 1)
	_has_visual_scale = vs_v != null
	if vs_v != null and float(vs_v) > 0.0:
		want = float(vs_v)
	if first:
		visual_scale = want
		scale_shown = want
		_scale_t = -1.0
	elif not is_equal_approx(want, visual_scale):
		_scale_from = scale_shown
		visual_scale = want
		_scale_t = 0.0
	if _scale_t >= 0.0:
		_scale_t += delta
		var k := clampf(_scale_t / SCALE_TRANSITION, 0.0, 1.0)
		var eased := 1.0 - (1.0 - k) * (1.0 - k)
		scale_shown = lerpf(_scale_from, visual_scale, eased) * (1.0 + SCALE_BUMP * sin(k * PI))
		if k >= 1.0:
			_scale_t = -1.0
			scale_shown = visual_scale
	control = ""
	protected = false
	var ailment := ""
	for sid in statuses:
		var dv: Variant = status_defs.get(sid)
		var cat := VfxLibrary.status_category(str(sid), dv as Dictionary if dv is Dictionary else {})
		if VfxLibrary.is_control(cat) and (control == "" or cat == "freeze"):
			control = cat
		elif cat == "protect":
			protected = true
		if cat == "phasing" or (ailment != "phasing" and cat == "poison") or (ailment == "" and cat == "burn"):
			ailment = cat
	ailment_tint = AILMENT_TINTS.get(ailment, Color.WHITE)


func is_scaling() -> bool:
	return _scale_t >= 0.0


# 身体中心 / 头顶相对脚底的高度（随体型）
func body_height(base: float = 22.0) -> float:
	return base * scale_shown


func _oversize_factor(src) -> float:
	var silhouette: Vector3 = src.arena_silhouette
	var extent: float = maxf(silhouette.x * src.arena_width_scale, silhouette.y)
	# Measure the resting and walking artwork at the target scale, so pose and
	# evolution interpolation cannot make the shrink toggle from frame to frame.
	return OVERSIZE_SCALE if extent * src.arena_draw_scale * SPRITE_SCALE * visual_scale > OVERSIZE_THRESHOLD else 1.0


func head_height() -> float:
	if sprites == null:
		return HEAD_H * maxf(1.0, scale_shown)
	var factor := _oversize_factor(sprites)
	var height: float = sprites.arena_standing_height
	if factor < 1.0:
		height = sprites.arena_silhouette.z
	if height > 0.0:
		return height * sprites.arena_draw_scale * factor * SPRITE_SCALE * scale_shown + 9.0
	return HEAD_H * maxf(1.0, scale_shown)


func status_left(sid: String) -> float:
	var e: Variant = statuses.get(sid)
	return float((e as Dictionary).get("time_left", 0.0)) if e is Dictionary else 0.0


func status_stacks(sid: String) -> int:
	var e: Variant = statuses.get(sid)
	return int((e as Dictionary).get("stacks", 1)) if e is Dictionary else 0


func on_evolved() -> void:
	evolution_cue = EVOLUTION_CUE_TIME


func _on_state_changed(old: String, s: String) -> void:
	if old in ["attacking", "channeling"] and s not in ["attacking", "channeling"]:
		if s == "hurt" or control in ["sleep", "stun", "freeze"]:
			motion.cancel()
		else:
			motion.release()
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


# 倒地动作中身体着地的时刻（脚下扬尘用）
func faint_landing_time() -> float:
	return clampf(_faint_total() * 0.6, 0.12, 0.45)


func _faint_total() -> float:
	if sprites == null:
		return 0.6
	var a = sprites.get_anim("faint")
	return a.total_time if a != null else 0.6


func start_faint() -> void:
	if faint_time < 0.0:
		motion.cancel()
		faint_time = 0.0
		evolution_cue = 0.0
		_set_anim("faint", true)
		windup_t = -1.0


# ball > 0：先隐藏 ball 秒（精灵球飞行），再播放入场回弹
func start_enter(ball: float = 0.0) -> void:
	motion.cancel()
	enter_timer = ENTER_TIME
	enter_hold = maxf(0.0, ball)
	alive_view = true
	faint_time = -1.0
	evolution_cue = 0.0


func on_attack_started(move_id: String, p_target_id: String, windup: float, kind: String = "melee", direction: Vector2 = Vector2.ZERO) -> void:
	windup_move_id = move_id
	windup_direction = direction
	windup_target_id = p_target_id
	windup_total = maxf(0.05, windup)
	windup_t = 0.0
	motion.start(move_id, kind, windup, direction if direction != Vector2.ZERO else SpriteLibrary.dir_vector(dir))
	_set_anim("attack", true)
	# 攻击动画拉伸到前摇 + 少许收招时间
	var a = sprites.get_anim("attack") if sprites != null else null
	if a != null and a.total_time > 0.0:
		anim_rate = clampf(a.total_time / (windup_total + 0.15), 0.5, 2.0)


# 绝招没有独立的角色序列帧时，以该宝可梦自己的八方向 Attack 动作完成施放。
# 动作时长对齐预警；持续技保持末帧，直到模拟器退出 channeling。
func on_signature_started(windup: float, move_id: String = "") -> void:
	motion.start(move_id, "signature", windup, SpriteLibrary.dir_vector(dir))
	_set_anim("attack", true)
	var a = sprites.get_anim("attack") if sprites != null else null
	if a != null and a.total_time > 0.0:
		anim_rate = clampf(a.total_time / maxf(0.15, windup), 0.45, 2.0)


func on_attack_released(move_id: String) -> void:
	motion.release(move_id)


func play_return_kick(axis: Vector2) -> void:
	return_kick_plant = 0.0
	motion.start("hoenn_flame_return", "melee", 0.06, axis)
	motion.release("hoenn_flame_return")
	_set_anim("attack", true)


func stretch_elastic(axis: Vector2) -> void:
	_elastic_axis = axis
	elastic_recoil_left = ELASTIC_RECOIL_TIME


func on_attack_interrupted(move_id: String) -> void:
	if move_id.is_empty() or faint_time >= 0.0 or (windup_move_id != move_id and motion.move_id != move_id):
		return
	windup_t = -1.0
	windup_move_id = ""
	belly_windup = 0.0
	motion.cancel()
	_set_anim("hurt", true)


func hold_clash_pose(seconds: float) -> void:
	windup_t = -1.0
	_clash_pose_left = seconds
	_set_anim("attack")


func play_clash_strike(seconds: float) -> void:
	motion.cancel()
	_clash_strike_seconds = seconds
	_clash_strike_left = seconds
	hold_clash_pose(seconds)


func clear_clash_pose() -> void:
	_clash_pose_left = 0.0
	_clash_strike_left = 0.0


func on_clash_won(seconds: float) -> void:
	clear_clash_pose()
	motion.cancel()
	_clash_victory_seconds = seconds
	clash_victory_left = seconds
	_set_anim("attack", true)


func on_clash_lost(seconds: float, direction: Vector2) -> void:
	clear_clash_pose()
	clash_victory_left = 0.0
	hold_attack_pose = false
	on_damaged(true, direction)
	hurt_timer = maxf(hurt_timer, seconds)


func on_damaged(heavy: bool = false, away: Vector2 = Vector2.ZERO, soften_flash: bool = false) -> void:
	# A normal hit during a special hit's flash must not cut it short.
	if not soften_flash or flash_timer <= 0.0 or _soft_hit_flash:
		_soft_hit_flash = soften_flash
		flash_timer = BASIC_FLASH_TIME if soften_flash else FLASH_TIME
	if heavy:
		motion.hit(away)
		hurt_timer = HURT_TIME
		shake_timer = SHAKE_TIME
		if state != "fainted" and state != "attacking":
			_set_anim("hurt", true)
	else:
		motion.graze(away)


# 请求顿帧 duration 秒；返回本单位此刻实际的剩余定格（受单次与整串上限约束，可能为 0）。
func hit_stop(duration: float) -> float:
	var want := clampf(duration, 0.0, HIT_STOP_MAX)
	var add := clampf(want - hit_stop_left, 0.0, maxf(0.0, HIT_STOP_CHAIN - _hit_stop_chain))
	hit_stop_left += add
	_hit_stop_chain += add
	return hit_stop_left


# 推进顿帧，返回本帧画面时钟应走的时间（定格中为 0，解冻那一帧只走剩余部分）
func tick_hit_stop(delta: float) -> float:
	if hit_stop_left > 0.0:
		var used := minf(delta, hit_stop_left)
		hit_stop_left -= used
		_hit_stop_rest = 0.0
		return delta - used
	_hit_stop_rest += delta
	if _hit_stop_rest >= HIT_STOP_RECOVER:
		_hit_stop_chain = 0.0
	return delta


func windup_progress() -> float:
	if windup_t < 0.0:
		return -1.0
	return clampf(windup_t / windup_total, 0.0, 1.0)


func is_drawable() -> bool:
	return alive_view and visible


# 当前帧贴图（可能为 null）
func current_texture() -> Texture2D:
	var source = appearance_sprites if appearance_sprites != null else sprites
	if source == null:
		return null
	if breath_active or (hold_attack_pose and faint_time < 0.0):
		var attack = source.get_anim("attack")
		if attack != null:
			return attack.get_frame(dir, attack.impact_time(), false)
	var a = source.get_anim(anim_name)
	if a == null:
		return null
	var looping: bool = a.loop
	if anim_name == "attack" and a.name == "attack" and (_clash_pose_left > 0.0 or clash_victory_left > 0.0 or (motion.phase != "" and motion.kind != "signature")):
		return a.get_frame(dir, _attack_frame_time(a), false)
	return a.get_frame(dir, anim_time, looping)


func _attack_frame_time(anim) -> float:
	var hit: float = anim.impact_time()
	if clash_victory_left > 0.0:
		return hit
	if _clash_strike_left > 0.0:
		var beat := 1.0 - _clash_strike_left / _clash_strike_seconds
		if beat < 0.20:
			return lerpf(hit * 0.30, hit, beat / 0.20)
		return lerpf(hit, anim.total_time * 0.97, smoothstep(0.43, 1.0, beat))
	if _clash_pose_left > 0.0:
		return hit
	if motion.phase == "prepare":
		var p: float = motion.progress()
		var rush: float = anim.frame_start(anim.rush_frame) if anim.rush_frame >= 0 else hit * 0.25
		return lerpf(0.0, rush, p / 0.65) if p < 0.65 else lerpf(rush, hit, (p - 0.65) / 0.35)
	if motion.phase == "active":
		return hit
	var p: float = motion.recovery_progress()
	var back: float = anim.frame_start(anim.return_frame) if anim.return_frame >= 0 else lerpf(hit, anim.total_time, 0.5)
	back = maxf(hit, back) # Partial/old metadata must never rewind the attack on release.
	return lerpf(hit, back, p / 0.45) if p < 0.45 else lerpf(back, anim.total_time, (p - 0.45) / 0.55)


func sprite_rect(tex: Texture2D, extra_scale: float = 1.0, sprite_set = null) -> Rect2:
	var src = sprite_set
	if src == null:
		src = appearance_sprites if appearance_sprites != null else sprites
	var foot: Vector2 = src.foot_offset if src != null else Vector2(0, 4)
	var draw_scale := Vector2.ONE * SPRITE_SCALE * extra_scale
	if src != null:
		draw_scale *= Vector2(src.arena_width_scale, 1.0) * float(src.arena_draw_scale) * _oversize_factor(src)
	var size := tex.get_size() * draw_scale
	var center := position - foot * draw_scale - Vector2(0, hop_height)
	return Rect2(center - size * 0.5, size)


func is_belly_braced() -> bool:
	return belly_windup > 0.0 or belly_hit > 0.0 or status_sources.get("protect", {}).get("move_id", "") == "adventure_belly_block"


func posed_rect(tex: Texture2D, extra_scale: float = 1.0) -> Rect2:
	var rect := sprite_rect(tex, extra_scale)
	if faint_time < 0.0:
		rect = motion.apply(rect, position - Vector2(0, hop_height))
		rect.position += signature_recoil
		if body_drop_press > 0.0:
			var shape := rect.size * Vector2(body_drop_press * 0.81, -body_drop_press)
			rect.size += shape
			rect.position -= shape * Vector2(0.5, 1.0)
		if state == "attacking" and motion.phase == "prepare" and windup_move_id == "adventure_flame_pounce" and flame_pounce_left <= 0.0:
			var squeeze := rect.size.y * 0.20 * smoothstep(0.0, 0.75, motion.progress())
			rect.size.y -= squeeze
			rect.position.y += squeeze
		if return_kick_plant > 0.0:
			var turn := sin(PI * (1.0 - return_kick_plant / RETURN_KICK_TURN_TIME))
			var knee := rect.size.y * turn * 0.13
			rect.position.y += knee
			rect.size.y -= knee
			rect.position += SpriteLibrary.dir_vector(dir).orthogonal() * turn * 6.0
		if elastic_recoil_left > 0.0:
			var phase := 1.0 - elastic_recoil_left / ELASTIC_RECOIL_TIME
			var pull := 1.0 - smoothstep(0.10, 0.77, phase)
			var extra := rect.size * Vector2(0.53 * absf(_elastic_axis.x), 0.38 * absf(_elastic_axis.y)) * pull
			rect.size += extra
			rect.position += _elastic_axis * (14.0 * pull) - extra * 0.5
		if _clash_strike_left > 0.0:
			var strike := 1.0 - _clash_strike_left / _clash_strike_seconds
			rect.position += SpriteLibrary.dir_vector(dir) * (4.0 * sin(PI * strike))
		if clash_victory_left > 0.0:
			var phase := 1.0 - clash_victory_left / _clash_victory_seconds
			var lift := sin(PI * phase) * 8.0
			var rise := rect.size.y * 0.08 * sin(PI * phase)
			rect.size.y += rise
			rect.position.y -= rise + lift
		if shield_move_id == "hoenn_compression_coat" and shield_left > 0.0:
			var stance := (1.0 - smoothstep(1.49, 1.8, shield_left)) * smoothstep(0.0, 0.17, shield_left)
			var shrink := rect.size * Vector2(0.12, 0.10) * stance
			rect.size -= shrink
			rect.position += shrink * Vector2(0.5, 1.0)
		if is_belly_braced():
			var phase := 1.0 - belly_hit / BELLY_HIT_TIME
			var squeeze := (1.0 - smoothstep(0.0, 0.45, phase)) - 0.32 * sin(PI * smoothstep(0.32, 0.87, phase))
			var width_before := rect.size.x
			rect.size.x *= 1.12 - 0.24 * squeeze
			rect.position.x += (width_before - rect.size.x) * 0.5
			rect.position -= belly_push * (5.0 * squeeze)
			var height_before := rect.size.y
			rect.size.y *= 0.96 - 0.09 * squeeze
			rect.position.y += height_before - rect.size.y
		if state == "channeling" and motion.phase == "prepare" and windup_move_id.get_slice("@", 0) in ["hydro_cannon", "canon_hydro_cannon"]:
			rect.position.y += 5.0 * smoothstep(0.0, 0.55, motion.progress())
	return rect


# 透明度：入场闪烁渐显、倒地淡出
func current_alpha() -> float:
	var a := veil
	if enter_hold > 0.0:
		return 0.0
	if enter_timer > 0.0:
		var p := 1.0 - enter_timer / ENTER_TIME
		a *= p
		if int(enter_timer * 20.0) % 2 == 0:
			a *= 0.45
	if faint_time >= 0.0:
		var fade_start := _faint_total() + FAINT_HOLD_TIME
		if faint_time > fade_start:
			a *= clampf(1.0 - (faint_time - fade_start) / FAINT_FADE_TIME, 0.0, 1.0)
	return a


func current_scale() -> float:
	var base := scale_shown * action_scale
	if brace_left > 0.0:
		base *= 1.0 + 0.21 * sin(PI * (1.0 - brace_left / 0.58))
	if enter_timer > 0.0:
		var p := 1.0 - enter_timer / ENTER_TIME
		# 轻微回弹
		return base * (0.4 + 0.6 * p + sin(p * PI) * 0.12)
	return base


func shake_offset(now: float) -> Vector2:
	if control == "paralysis" and int(now * 14.0) % 5 == 0:
		return Vector2(sin(now * 120.0) * 2.0, 0.0)   # 麻痹：间歇抽动
	if control == "stun":
		return Vector2(sin(now * 9.0) * 2.5, 0.0)       # 眩晕：左右摇晃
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
	ci.draw_circle(Vector2.ZERO, r * motion.shadow_scale * clampf(1.0 - hop_height / 250.0, 0.72, 1.0), Color(0, 0, 0, 0.32 * a))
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
		if evolution_cue > 0.0:
			var fade := evolution_cue / EVOLUTION_CUE_TIME
			ci.draw_arc(Vector2.ZERO, r + lerpf(14.0, 6.0, fade), 0.0, TAU, 32, Color(GOLD, 0.55 * fade * a), 2.0, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func draw_sprite(ci: CanvasItem, now: float) -> void:
	var tex := current_texture()
	var a := current_alpha()
	if tex == null or a <= 0.01:
		return
	var r := _squashed(posed_rect(tex, current_scale()))
	r.position += shake_offset(now)
	var mod := Color(ailment_tint, a * ailment_tint.a)
	match control:
		"paralysis":
			mod = Color(1.11, 1.07, 0.68, mod.a)
		"sleep":
			mod = Color(0.62, 0.66, 0.9, mod.a)
		"stun":
			mod = Color(1.1, 0.95, 0.75, mod.a)
		"freeze":
			mod = Color(0.65, 0.9, 1.22, mod.a)
	if faint_time >= 0.0:
		# 倒地：随倒下动作逐渐压暗、褪色，淡出前定格在灰暗色
		var dim := clampf(faint_time / (_faint_total() + FAINT_HOLD_TIME * 0.5), 0.0, 1.0)
		mod = Color(Color.WHITE.lerp(FAINT_DIM, dim * (2.0 - dim)), a)
	if (flash_timer > 0.0 and not _soft_hit_flash) or enter_timer > ENTER_TIME * 0.5:
		# 超过 1 的调制在兼容渲染器中会被夹到接近纯白，用作闪白
		mod = Color(4.0, 4.0, 4.0, a)
	elif flash_timer > 0.0:
		var brightness := 1.0 + 0.3 * flash_timer / BASIC_FLASH_TIME
		mod *= Color(brightness, brightness, brightness, 1.0)
	elif evolution_cue > 0.0 and faint_time < 0.0:
		mod *= Color(1.12, 1.06, 1.0).lerp(Color.WHITE, 1.0 - evolution_cue / EVOLUTION_CUE_TIME)
	elif shear_tint_left > 0.0 and faint_time < 0.0:
		mod *= Color.WHITE.lerp(Color(0.56, 1.30, 1.54), clampf(shear_tint_left / 0.22, 0.0, 1.0))
	ci.draw_texture_rect(tex, r, false, mod)


# 被击退：沿推开方向横向拉伸、纵向压扁（脚底不动），随后回弹
func _squashed(r: Rect2) -> Rect2:
	if squash_t <= 0.0:
		return r
	var k := squash_t / SQUASH_TIME
	var sx := 1.0 + 0.22 * k * absf(_squash_dir.x) + 0.08 * k
	var sy := 1.0 - 0.18 * k
	var foot := Vector2(r.get_center().x, r.end.y)
	r = Rect2(foot.x - r.size.x * sx * 0.5, foot.y - r.size.y * sy, r.size.x * sx, r.size.y * sy)
	r.position += _squash_dir * 3.0 * k
	return r


func draw_hp_bar(ci: CanvasItem, side_color: Color, partner_color: Color = Color("7cf2c2"), bounds: Rect2 = Rect2()) -> void:
	if faint_time >= 0.0 or enter_hold > 0.0 or enter_timer > ENTER_TIME * 0.6:
		last_pips = []
		return
	var a := current_alpha()
	var top := position.y - head_height()
	var x := position.x
	if bounds.has_area():
		var half_width := HP_BAR_W * 0.5
		x = clampf(x, bounds.position.x + half_width + 4.0, bounds.end.x - half_width - (24.0 if is_partner else 4.0))
		top = clampf(top, bounds.position.y + 9.0, bounds.end.y - HP_BAR_H - 6.0)
	var bar := Rect2(x - HP_BAR_W * 0.5, top, HP_BAR_W, HP_BAR_H)
	ci.draw_rect(bar.grow(2.0), Color(0.04, 0.07, 0.09, 0.85 * a))
	ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_lag, bar.size.y)), Color(1, 0.95, 0.85, 0.85 * a))
	var fill_color := Color("8fd3ff") if shield_left > 0.0 else hp_color(hp_shown)
	ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_shown, bar.size.y)), Color(fill_color, a))
	if shield_left > 0.0:
		ci.draw_rect(bar.grow(1.0), Color("b9edff", 0.9 * a), false, 1.0)
	# 阵营色小标记（伙伴为伙伴色）
	ci.draw_rect(Rect2(bar.position + Vector2(-2.0, -5.0), Vector2(10.0, 3.0)), Color(partner_color if is_partner else side_color, a))
	if is_partner:
		_draw_partner_badge(ci, Vector2(bar.end.x + 11.0, top + HP_BAR_H * 0.5), partner_color, a)
	last_pips = draw_counter_pips(ci, Vector2(x, bar.end.y + 6.5), a)


# 个性计数层数标记（血条下方）：每个计数一行实心小菱形，最多 COUNTER_PIPS_MAX 个；超出上限时最后一格加白边。
# 返回实际画出的 [{id, n, shown}]（测试用）。
func draw_counter_pips(ci: CanvasItem, center: Vector2, a: float) -> Array:
	var drawn: Array = []
	if counters.is_empty():
		return drawn
	var r := 2.6
	var step := 7.0
	var y := center.y
	var flash := counter_flash / 0.35 if counter_flash > 0.0 else 0.0
	for e in counters.slice(0, 2):
		var n: int = int((e as Dictionary)["n"])
		var shown: int = mini(n, COUNTER_PIPS_MAX)
		var col := counter_color(str((e as Dictionary)["id"]))
		var x0 := center.x - step * float(shown - 1) * 0.5
		var plate := Rect2(x0 - r - 2.5, y - r - 2.0, step * float(shown - 1) + r * 2.0 + 5.0, r * 2.0 + 4.0)
		ci.draw_rect(plate, Color(0.04, 0.07, 0.09, 0.8 * a))
		for i in shown:
			var c := Vector2(x0 + step * float(i), y)
			var rr := r * (1.0 + 0.35 * flash)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -rr * 1.2), c + Vector2(rr, 0), c + Vector2(0, rr * 1.2), c + Vector2(-rr, 0)]), Color(col.lerp(Color.WHITE, 0.5 * flash), a))
			if i == shown - 1 and n > COUNTER_PIPS_MAX:
				ci.draw_arc(c, rr + 1.6, 0.0, TAU, 10, Color(1, 1, 1, a), 1.0, true)
		drawn.append({"id": str((e as Dictionary)["id"]), "n": n, "shown": shown})
		y += r * 2.0 + 5.0
	return drawn


# 计数标记颜色：按计数 id 稳定取色（同一计数在所有单位上颜色一致）
static func counter_color(counter_id: String) -> Color:
	const PALETTE: Array[Color] = [Color("ffd23f"), Color("7fe7ff"), Color("ff7ab8"), Color("9dff7a"), Color("c9a2ff")]
	return PALETTE[absi(counter_id.hash()) % PALETTE.size()]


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


# 状态图标行的锚点（显示坐标）：星标之上；arena_view 在 Overlay 中按屏幕像素排版图标、层数与剩余秒数
func status_row_anchor() -> Vector2:
	return Vector2(position.x, position.y - head_height() - (26.0 if max_stage > 1 else 13.0))


# 状态图标（按类别）：底色圆 + 白色符号；剩余不足 1 秒时闪烁。cat 也可传旧的状态 id（自动归类）。
static func draw_status_icon(ci: CanvasItem, c: Vector2, cat: String, r: float, a: float, left: float = 9.0) -> void:
	if not CATEGORY_COLORS.has(cat):
		cat = VfxLibrary.status_category(cat)
	var col: Color = CATEGORY_COLORS.get(cat, CATEGORY_COLORS["other"])
	if left < 1.0 and int(float(Time.get_ticks_msec()) / 120.0) % 2 == 0:
		a *= 0.45
	ci.draw_circle(c, r + 1.5, Color(0.04, 0.07, 0.09, 0.85 * a))
	ci.draw_circle(c, r, Color(col, a))
	var w := Color(1, 1, 1, a)
	var ink := Color(0.1, 0.08, 0.02, a)
	var lw := maxf(1.2, r * 0.28)
	match cat:
		"attack_up":
			EffectLayer.draw_glyph(ci, "sword", c, r * 0.72, w)
		"defense_up", "guard":
			var sh := PackedVector2Array([c + Vector2(-r * 0.5, -r * 0.5), c + Vector2(r * 0.5, -r * 0.5), c + Vector2(r * 0.5, 0.0), c + Vector2(0, r * 0.6), c + Vector2(-r * 0.5, 0.0), c + Vector2(-r * 0.5, -r * 0.5)])
			ci.draw_polyline(sh, w, lw)
		"speed_up", "speed_down":
			ci.draw_arc(c, r * 0.48, -PI, PI, 12, w, lw, true)
			ci.draw_line(c, c + Vector2(r * 0.26, -r * 0.23), w, lw, true)
		"crit_up":
			EffectLayer.draw_glyph(ci, "crit", c, r * 0.72, ink)
		"attack_down", "defense_down", "action_down":
			ci.draw_line(c - Vector2(r * 0.48, 0), c + Vector2(r * 0.48, 0), w, lw, true)
		"paralysis":
			EffectLayer.draw_glyph(ci, "bolt", c, r * 0.65, ink)
		"sleep":
			EffectLayer.draw_glyph(ci, "zzz", c, r * 0.6, w)
		"stun":
			EffectLayer._draw_starburst_static(ci, c, r * 0.7, 5, ink, 0.45)
		"freeze":
			for i in 3:
				var axis := Vector2.RIGHT.rotated(float(i) * PI / 3.0) * r * 0.65
				ci.draw_line(c - axis, c + axis, ink, lw, true)
		"rooted":
			ci.draw_arc(c, r * 0.52, 0.0, TAU, 12, w, lw, true)
			ci.draw_line(c + Vector2(-r * 0.7, r * 0.5), c + Vector2(r * 0.7, -r * 0.5), ink, lw)
		"protect":
			EffectLayer.draw_lattice_shape(ci, c, r * 0.6, Color(0.05, 0.2, 0.3, a), maxf(1.0, lw * 0.7))
		"phasing":
			ci.draw_arc(c, r * 0.55, 0.3, 2.7, 8, ink, lw, true)
			ci.draw_arc(c, r * 0.55, 3.4, 5.8, 8, ink, lw, true)
		"heal_block":
			ci.draw_line(c - Vector2(r * 0.5, 0), c + Vector2(r * 0.5, 0), w, lw)
			ci.draw_line(c - Vector2(0, r * 0.5), c + Vector2(0, r * 0.5), w, lw)
			ci.draw_line(c + Vector2(-r * 0.7, r * 0.7), c + Vector2(r * 0.7, -r * 0.7), ink, lw)
		"heal":
			ci.draw_line(c + Vector2(-r * 0.55, 0), c + Vector2(r * 0.55, 0), w, lw * 1.2)
			ci.draw_line(c + Vector2(0, -r * 0.55), c + Vector2(0, r * 0.55), w, lw * 1.2)
		"burn":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.7), c + Vector2(r * 0.45, r * 0.15), c + Vector2(0, r * 0.6), c + Vector2(-r * 0.45, r * 0.15)]), w)
		"poison":
			ci.draw_circle(c + Vector2(-r * 0.25, r * 0.12), r * 0.23, w)
			ci.draw_circle(c + Vector2(r * 0.24, -r * 0.28), r * 0.16, w)
		"mark":
			ci.draw_arc(c, r * 0.5, 0.0, TAU, 12, w, lw, true)
			ci.draw_line(c + Vector2(-r * 0.8, 0), c + Vector2(-r * 0.25, 0), w, lw)
			ci.draw_line(c + Vector2(r * 0.25, 0), c + Vector2(r * 0.8, 0), w, lw)
		"taunt":
			ci.draw_line(c + Vector2(0, -r * 0.6), c + Vector2(0, r * 0.15), ink, lw * 1.2)
			ci.draw_circle(c + Vector2(0, r * 0.45), lw * 0.6, ink)
		_:
			ci.draw_circle(c, r * 0.3, w)


# 定位徽章：五种 UNITE 定位（外形 + 颜色）与旧职业的回退样式见 role_badge.gd
static func draw_role_badge(ci: CanvasItem, c: Vector2, p_role: String, r: float, a: float) -> void:
	RoleBadge.draw(ci, c, p_role, r, a)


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
