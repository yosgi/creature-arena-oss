extends RefCounted

# 单个战斗单位的状态。纯数据，行为由 unit_ai / battle_sim 驱动。
const ON_FIELD_STATES := ["entering", "idle", "seeking", "approaching", "retreating", "attacking", "hurt", "channeling"]

var id: String = ""
var side: String = ""
var slot: int = 0
var creature_id: String = ""
var display_name: String = ""
var type: String = "normal"

var max_hp: int = 1
var hp: int = 1
var attack: int = 1
var defense: int = 1
var speed: float = 0.0
var radius: float = 16.0
var preferred_range: float = 100.0
var move_ids: Array[String] = []

var position: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2.DOWN

var state: String = "benched"
var target_id: String = ""
var current_move_id: String = ""
var action_time_left: float = 0.0
var move_cooldowns: Dictionary = {}   # move_id -> 剩余秒数

# v2：专属绝招与护盾
var signature_move_id: String = ""
var signature_charge: float = 0.0      # 0..1，满 1.0 时生成绝招牌
var signature_cooldown: float = 0.0    # 打出绝招后的等待秒数（cooldown_after_play）
var shield_time_left: float = 0.0
var shield_reduction: float = 0.0      # 当前护盾的减伤比例（打出时从配置读取）
# 上一 tick 位移 / dt，供投射物预判与画面使用；不在场时为零。
var velocity: Vector2 = Vector2.ZERO

# 内部：草地回血的小数累计（HP 为整数）。
var heal_carry: float = 0.0


# 按配置初始化。creature 为 config.creature(creature_id) 的结果。
func setup(p_id: String, p_side: String, p_slot: int, p_creature_id: String, creature: Dictionary) -> void:
	id = p_id
	side = p_side
	slot = p_slot
	creature_id = p_creature_id
	display_name = String(creature.get("display_name", p_creature_id.to_upper()))
	type = String(creature.get("type", "normal"))
	max_hp = maxi(1, int(creature.get("max_hp", 1)))
	hp = max_hp
	attack = maxi(1, int(creature.get("attack", 1)))
	defense = maxi(1, int(creature.get("defense", 1)))
	speed = float(creature.get("speed", 0.0))
	radius = float(creature.get("radius", 16.0))
	preferred_range = float(creature.get("preferred_range", 100.0))
	move_ids.clear()
	var moves: Variant = creature.get("moves", [])
	if moves is Array:
		for m in moves:
			move_ids.append(String(m))
			move_cooldowns[String(m)] = 0.0
	signature_move_id = String(creature.get("signature", ""))
	facing = Vector2.UP if side == "player" else Vector2.DOWN


func is_alive() -> bool:
	return hp > 0


func is_on_field() -> bool:
	return ON_FIELD_STATES.has(state)


# 可被攻击：在场且不处于入场保护。
func is_targetable() -> bool:
	return is_alive() and is_on_field() and state != "entering"


func has_shield() -> bool:
	return shield_time_left > 0.000001


func hp_ratio() -> float:
	return clampf(float(hp) / float(max_hp), 0.0, 1.0)
