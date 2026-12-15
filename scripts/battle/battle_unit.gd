extends RefCounted

# 单个战斗单位的状态。纯数据，行为由 unit_ai / battle_sim 驱动。
const ON_FIELD_STATES := ["entering", "idle", "seeking", "approaching", "retreating", "attacking", "recovering", "hurt", "channeling"]
# 配置缺少 body_scale.stage_defaults 时的阶段体型缺省（契约 v5 1.7）。
const DEFAULT_STAGE_SCALES := {"1": [1.0], "2": [1.0, 1.12], "3": [1.0, 1.1, 1.2]}
# 没有个性数据（creature.unite_role 缺失，如测试夹具）时由旧职业推出五定位。
const LEGACY_ROLE_MAP := {"ranged": "attacker", "melee": "all_rounder", "tank": "defender", "support": "supporter"}
# 引擎定义的不可选中状态 id（battle_config statuses.untargetable，时长受 identity limits.untargetable_max 限制）。
const UNTARGETABLE_STATUS := "untargetable"

var id: String = ""
var side: String = ""                 # 席位 id（1v1：player / opponent；2v2：a1 / a2 / b1 / b2）
var team: String = ""                 # v4：所属队伍 "A" | "B"（由 sim 设置）
var slot: int = 0
var creature_id: String = ""
var display_name: String = ""
var type: String = "normal"
var secondary_type: String = ""
# v7：role 改义为 UNITE 五定位（attacker / speedster / all_rounder / defender / supporter），由进化线固定
#（creature.unite_role；缺失时按旧职业映射 LEGACY_ROLE_MAP）。共享移动层只读 move_style（ranged / melee / tank / support）。
var role: String = ""
var move_style: String = ""
var stance: String = ""               # 当前形态的姿态（roles.json stances 的 id；无个性数据时为 ""）
var form_id: String = ""              # 当前形态 id（如 raichu）；无个性数据时为 ""
var identity_key: String = ""         # 当前形态的个性 id（identities 的键）；"" = 无个性规则
var ai_profile: Dictionary = {}       # 合并后的 AI 参数（role_profiles → stance → 形态）
var action_interval_mult: float = 1.0 # 乘到共用出手节拍（combat.action_start_interval / 招式 action_start_interval）
var move_speed_mult: float = 1.0      # 已乘进 speed
var identity_vfx: String = ""         # 当前形态 vfx / sfx profile id（identity_proc 缺省值）
var identity_sfx: String = ""
# 个性运行时状态（可序列化，进快照）：counters {id: {n, t}}、icd {key: 秒}、temp {id, t, …}、timers {rule: 秒}、
# moved {rule: 像素}、motion {vx, vy, t, kind}、redirect {fraction, t, radius}。见 identity_rules.gd。
var identity_state: Dictionary = {}

# 当前阶段的属性（进化后按"相对基础形态的总倍率"重算，不复利）
var max_hp: int = 1
var hp: int = 1
var attack: int = 1
var defense: int = 1
var full_hp_damage_mult: float = 1.0
var speed: float = 0.0
var radius: float = 16.0            # 当前阶段的碰撞 / 受击半径 = base_radius × radius_mult（v5）
var preferred_range: float = 100.0
var move_ids: Array[String] = []
var move_cooldowns: Dictionary = {}   # move_id -> 剩余秒数
var action_cooldown: float = 0.0       # 任意普通 / 辅助技能的共用出手节拍
var last_direct_hit_tick: int = -1     # 最近一次敌方直接伤害；护盾 AI 的短期受压记忆，进快照

# 基础形态（阶段 1）的数值，进化倍率以此为基准
var base_max_hp: int = 1
var base_attack: int = 1
var base_defense: int = 1
var base_speed: float = 0.0
var base_preferred_range: float = 100.0
var base_move_ids: Array[String] = []
var base_signature: String = ""
var base_partner_skill: String = ""
# v5 体型：基础半径（阶段 1，creature.radius）、当前阶段的画面倍率与半径倍率。
var base_radius: float = 16.0
var visual_scale: float = 1.0
var radius_mult: float = 1.0
# 阶段缺省体型表（config.body_scale.stage_defaults：{"<max_stage>": [各阶段倍率]}），由 sim 在 setup 前设置。
var scale_defaults: Dictionary = {}
# v6 席位加成（契约 v6 第 3 节）：在阶段倍率之后再乘的 HP / 攻击 / 防御倍率，各项 [1.0, 1.25]；
# 缺省 1.0 = 无加成（乘 1.0 在浮点下精确，旧行为逐位不变）。由 sim 在构造 / load_snapshot 时设置，进化后继续生效。
var bonus_hp_mult: float = 1.0
var bonus_attack_mult: float = 1.0
var bonus_defense_mult: float = 1.0

var position: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2.DOWN

var state: String = "benched"
var target_id: String = ""
var current_move_id: String = ""
var action_time_left: float = 0.0

# v2：专属绝招与护盾
var signature_move_id: String = ""
var signature_charge: float = 0.0      # 0..1 的阶段冷却进度，满 1.0 时生成免费绝招牌
var signature_cooldown: float = 0.0    # 额外等待秒数（cooldown_after_play，默认 0）
var shield_time_left: float = 0.0
var shield_move_id: String = ""
var shield_reduction: float = 0.0      # 当前护盾的减伤比例
# 上一 tick 位移 / dt，供投射物预判与画面使用；不在场时为零。
var velocity: Vector2 = Vector2.ZERO

# v3：进化、伙伴、状态、自动绝招
# Set only by the adventure referee. Never change the true final stage (signature unlock).
var evolution_gates: Array = []
var evolution_stage: int = 1
var max_evolution_stage: int = 1
var partner_skill_id: String = ""      # 当前阶段的伙伴技能 move id
var is_partner: bool = false
var partner_time_left: float = 0.0
var partner_skill_used: bool = false
var partner_cooldown: float = 0.0      # 退场后不可再被召唤的剩余秒数
var statuses: Dictionary = {}          # status id -> 剩余秒（视图兼容；层数见 status_stacks）
# v5 状态框架：status id -> 层数（>= 1）；免疫标签 -> 剩余秒（控制 / 保护结束后的同类免疫窗口）。
var status_stacks: Dictionary = {}
var status_immune: Dictionary = {}
# 麻痹的短停剩余秒数与下次判定倒计时（内部，不进快照）。
var control_stop_left: float = 0.0
var para_check_left: float = 0.0
var signature_ready_time: float = 0.0  # 专属牌生成以来的秒数（手动优先窗口）

# 内部（不进快照）：状态来源（status id -> {source_id, move_id}）、持续效果的小数累计、草地回血累计
var status_sources: Dictionary = {}
var status_carry: Dictionary = {}
var heal_carry: float = 0.0


# 按配置初始化。creature 为 config.creature(creature_id) 的结果。
func has_type(element: String) -> bool:
	return type == element or secondary_type == element


func setup(p_id: String, p_side: String, p_slot: int, p_creature_id: String, creature: Dictionary, p_scale_defaults: Dictionary = {}) -> void:
	id = p_id
	side = p_side
	slot = p_slot
	creature_id = p_creature_id
	display_name = String(creature.get("display_name", p_creature_id.to_upper()))
	type = String(creature.get("type", "normal"))
	role = String(creature.get("role", ""))
	identity_state = empty_identity_state()
	base_max_hp = maxi(1, int(creature.get("max_hp", 1)))
	base_attack = maxi(1, int(creature.get("attack", 1)))
	base_defense = maxi(1, int(creature.get("defense", 1)))
	base_speed = float(creature.get("speed", 0.0))
	if not p_scale_defaults.is_empty():
		scale_defaults = p_scale_defaults
	base_radius = float(creature.get("radius", 16.0))
	radius = base_radius
	preferred_range = float(creature.get("preferred_range", 100.0))
	base_preferred_range = preferred_range
	base_move_ids.clear()
	var moves: Variant = creature.get("moves", [])
	if moves is Array:
		for m in moves:
			base_move_ids.append(String(m))
	base_signature = String(creature.get("signature", ""))
	base_partner_skill = String(creature.get("partner_skill", ""))
	move_cooldowns.clear()
	action_cooldown = 0.0
	last_direct_hit_tick = -1
	apply_stage(creature, 1)
	hp = max_hp
	facing = Vector2.UP if side == "player" else Vector2.DOWN


# 进化配置中阶段 stage 的条目（缺失返回空字典）。
static func stage_entry(creature: Dictionary, stage: int) -> Dictionary:
	var evo: Variant = creature.get("evolution", {})
	if not evo is Dictionary:
		return {}
	var stages: Variant = (evo as Dictionary).get("stages", [])
	if not stages is Array:
		return {}
	for s in stages:
		if s is Dictionary and int((s as Dictionary).get("stage", 0)) == stage:
			return s
	return {}


static func max_stage_of(creature: Dictionary) -> int:
	var evo: Variant = creature.get("evolution", {})
	if not evo is Dictionary:
		return 1
	return maxi(1, int((evo as Dictionary).get("max_stage", 1)))


# 阶段缺省体型倍率：stage_defaults["<max_stage>"][stage-1]，缺失时 1.0。
static func default_scale(defaults: Dictionary, max_stage: int, stage: int) -> float:
	var row: Variant = (defaults if not defaults.is_empty() else DEFAULT_STAGE_SCALES).get(str(max_stage), [])
	if row is Array and stage >= 1 and stage <= (row as Array).size():
		return float((row as Array)[stage - 1])
	return 1.0


# 按阶段重算属性与技能（倍率相对基础形态，不复利）。不改 hp：进化的 HP 规则由调用方（sim.evolve_unit）处理。
# v5：同时按阶段的 visual_scale / radius_mult（缺省取 scale_defaults）重算体型与半径。
# move_overrides / partner_skill / signature 取阶段 1..stage 中最近一次定义（配置里通常已逐阶写全）。
func apply_stage(creature: Dictionary, stage: int) -> void:
	max_evolution_stage = max_stage_of(creature)
	evolution_stage = clampi(stage, 1, max_evolution_stage)
	var entry := stage_entry(creature, evolution_stage)
	type = String(entry.get("type", creature.get("type", "normal")))
	secondary_type = String(entry.get("secondary_type", creature.get("secondary_type", "")))
	# v7：旧职业只作移动画像回退；五定位 / 姿态 / 个性来自个性层写入的阶段条目（BattleConfig.apply_identity）
	var legacy_style := String(entry.get("role", creature.get("role", "ranged")))
	move_style = String(entry.get("move_style", legacy_style))
	role = String(entry.get("unite_role", creature.get("unite_role", "")))
	if role == "":
		role = String(LEGACY_ROLE_MAP.get(String(creature.get("role", legacy_style)), "attacker"))
	stance = String(entry.get("stance", ""))
	form_id = String(entry.get("form_id", ""))
	identity_key = String(entry.get("identity_key", ""))
	ai_profile = (entry.get("ai_profile", {}) as Dictionary).duplicate(true) if entry.get("ai_profile", {}) is Dictionary else {}
	action_interval_mult = float(entry.get("action_interval_mult", 1.0))
	move_speed_mult = float(entry.get("move_speed_mult", 1.0))
	identity_vfx = String(entry.get("identity_vfx", ""))
	identity_sfx = String(entry.get("identity_sfx", ""))
	preferred_range = float(entry.get("preferred_range", base_preferred_range))
	max_hp = maxi(1, int(round(float(base_max_hp) * float(entry.get("hp_mult", 1.0)) * bonus_hp_mult)))
	attack = maxi(1, int(round(float(base_attack) * float(entry.get("attack_mult", 1.0)) * bonus_attack_mult)))
	defense = maxi(1, int(round(float(base_defense) * float(entry.get("defense_mult", 1.0)) * bonus_defense_mult)))
	full_hp_damage_mult = clampf(float(entry.get("full_hp_damage_mult", 1.0)), 0.5, 1.0)
	speed = base_speed * float(entry.get("speed_mult", 1.0)) * move_speed_mult
	var base_visual_scale := maxf(0.1, float(creature.get("visual_scale", 1.0)))
	var dflt := base_visual_scale * default_scale(scale_defaults, max_evolution_stage, evolution_stage)
	visual_scale = maxf(0.1, float(entry.get("visual_scale", dflt)))
	radius_mult = maxf(0.1, float(entry.get("radius_mult", visual_scale / base_visual_scale)))
	radius = maxf(1.0, base_radius * radius_mult)
	var overrides := {}
	var partner_skill := base_partner_skill
	var signature := base_signature
	for s in range(1, evolution_stage + 1):
		var e := stage_entry(creature, s)
		var ov: Variant = e.get("move_overrides", {})
		if ov is Dictionary:
			for k in ov:
				overrides[String(k)] = String((ov as Dictionary)[k])
		if e.has("partner_skill"):
			partner_skill = String(e["partner_skill"])
		if e.has("signature"):
			signature = String(e["signature"])
	var old_cd := move_cooldowns.duplicate()
	var old_ids := move_ids.duplicate()
	move_ids.clear()
	move_cooldowns.clear()
	for i in base_move_ids.size():
		var base_id: String = base_move_ids[i]
		var mid: String = String(overrides.get(base_id, base_id))
		move_ids.append(mid)
		# 被替换的招式继承原槽位的剩余冷却
		var prev_id: String = old_ids[i] if i < old_ids.size() else mid
		move_cooldowns[mid] = float(old_cd.get(prev_id, old_cd.get(mid, 0.0)))
	partner_skill_id = partner_skill
	signature_move_id = signature


# 是否带有非缺省的席位数值加成。
func has_stat_bonus() -> bool:
	return bonus_hp_mult != 1.0 or bonus_attack_mult != 1.0 or bonus_defense_mult != 1.0


# 席位数值加成视图（快照用）：{hp, attack, defense}。
func stat_bonus_view() -> Dictionary:
	return {"hp": bonus_hp_mult, "attack": bonus_attack_mult, "defense": bonus_defense_mult}


func evolution_lock() -> int:
	if evolution_stage < 1 or evolution_stage > evolution_gates.size():
		return 0
	return int(evolution_gates[evolution_stage - 1])


func is_final_stage() -> bool:
	return evolution_stage >= max_evolution_stage


func is_alive() -> bool:
	return hp > 0


func is_on_field() -> bool:
	return ON_FIELD_STATES.has(state)


# 可被攻击：在场、不处于入场保护、不在 untargetable 状态（个性原语，如潜地，≤ limits.untargetable_max 秒）。
func is_targetable() -> bool:
	return is_alive() and is_on_field() and state != "entering" and not is_untargetable()


func is_untargetable() -> bool:
	return float(statuses.get(UNTARGETABLE_STATUS, 0.0)) > 0.000001


static func empty_identity_state() -> Dictionary:
	return {"counters": {}, "icd": {}, "temp": {}, "timers": {}, "moved": {}, "motion": {}, "redirect": {}, "move_followup": {}}


# 计数层数（未持有为 0）。
func counter(id: String) -> int:
	var c: Variant = (identity_state.get("counters", {}) as Dictionary).get(id, {})
	return int((c as Dictionary).get("n", 0)) if c is Dictionary else 0


# 当前临时姿态 id（无为 ""）。
func temp_stance() -> String:
	var t: Dictionary = identity_state.get("temp", {}) if identity_state.get("temp", {}) is Dictionary else {}
	return String(t.get("id", "")) if float(t.get("t", 0.0)) > 0.000001 else ""


func has_shield() -> bool:
	return shield_time_left > 0.000001


func has_status(status_id: String) -> bool:
	return float(statuses.get(status_id, 0.0)) > 0.000001


# 当前层数（未持有为 0）。
func stacks_of(status_id: String) -> int:
	if not has_status(status_id):
		return 0
	return maxi(1, int(status_stacks.get(status_id, 1)))


# 快照 / HUD 用的状态视图：{status_id: {time_left, stacks, source, source_id[, by_partner]}}；source 为施加该状态的招式 id（无则 ""），
# source_id 为施加者单位 id（v7 起写出，重连后持续伤害仍归属施加者）；by_partner 只在伙伴施加时出现（true）。
func status_view() -> Dictionary:
	var out := {}
	for sid in statuses:
		if float(statuses[sid]) > 0.000001:
			var src: Dictionary = status_sources.get(sid, {}) if status_sources.get(sid, {}) is Dictionary else {}
			var v := {"time_left": float(statuses[sid]), "stacks": stacks_of(String(sid)), "source": String(src.get("move_id", "")),
				"source_id": String(src.get("source_id", ""))}
			if bool(src.get("by_partner", false)):
				v["by_partner"] = true
			out[String(sid)] = v
	return out


func hp_ratio() -> float:
	return clampf(float(hp) / float(max_hp), 0.0, 1.0)
