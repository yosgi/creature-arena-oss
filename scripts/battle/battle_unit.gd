extends RefCounted

# State of one battle unit. Plain data; unit_ai and battle_sim drive it.
const ON_FIELD_STATES := ["entering", "idle", "seeking", "approaching", "retreating", "attacking", "recovering", "hurt", "channeling"]
# Body scale per stage when the config has no body_scale.stage_defaults.
const DEFAULT_STAGE_SCALES := {"1": [1.0], "2": [1.0, 1.12], "3": [1.0, 1.1, 1.2]}
# Role by older style, for creatures without identity data (creature.unite_role), such as test fixtures.
const LEGACY_ROLE_MAP := {"ranged": "attacker", "melee": "all_rounder", "tank": "defender", "support": "supporter"}
# Engine-defined untargetable status; its duration is capped by identity limits.untargetable_max.
const UNTARGETABLE_STATUS := "untargetable"

var id: String = ""
var side: String = ""  # Seat id (1v1: player / opponent; 2v2: a1 / a2 / b1 / b2)
var team: String = ""  # Team "A" | "B", set by the sim
var slot: int = 0
var creature_id: String = ""
var display_name: String = ""
var type: String = "normal"
var secondary_type: String = ""
# Role (attacker / speedster / all_rounder / defender / supporter), fixed per evolution line. Movement reads only
# move_style (ranged / melee / tank / support).
var role: String = ""
var move_style: String = ""
var stance: String = ""  # Stance of the current form (an id in roles.json stances), "" without identity data
var form_id: String = ""  # Current form id such as raichu, "" without identity data
var identity_key: String = ""  # Identity of the current form (a key in identities), "" = no identity rules
var ai_profile: Dictionary = {}  # Merged AI parameters (role_profiles -> stance -> form)
var action_interval_mult: float = 1.0  # Multiplies the shared action interval
var move_speed_mult: float = 1.0  # Already included in speed
var identity_vfx: String = ""  # vfx / sfx profile ids of the current form, defaults for identity_proc
var identity_sfx: String = ""
# Serializable identity state, included in snapshots: counters {id: {n, t}}, icd {key: seconds}, temp {id, t, ...},
# timers {rule: seconds}, moved {rule: pixels}, motion {vx, vy, t, kind}, redirect {fraction, t, radius}.
# See identity_rules.gd.
var identity_state: Dictionary = {}

# Stats of the current stage, always computed from the base form so that multipliers do not compound.
var max_hp: int = 1
var hp: int = 1
var attack: int = 1
var defense: int = 1
var full_hp_damage_mult: float = 1.0
var speed: float = 0.0
var radius: float = 16.0  # Collision and hit radius = base_radius x radius_mult
var preferred_range: float = 100.0
var move_ids: Array[String] = []
var move_cooldowns: Dictionary = {}  # move_id -> seconds left
var action_cooldown: float = 0.0  # Shared interval between any two regular or utility moves
var last_direct_hit_tick: int = -1  # Tick of the last direct hit by an enemy; read by the shield AI and included in snapshots

# Stats of the base form (stage 1), the basis of every stage multiplier.
var base_max_hp: int = 1
var base_attack: int = 1
var base_defense: int = 1
var base_speed: float = 0.0
var base_preferred_range: float = 100.0
var base_move_ids: Array[String] = []
var base_signature: String = ""
var base_partner_skill: String = ""
# Body size: stage 1 radius (creature.radius), and the current stage's visual and radius multipliers.
var base_radius: float = 16.0
var visual_scale: float = 1.0
var radius_mult: float = 1.0
# Default scales {"<max_stage>": [multiplier per stage]} from config.body_scale; the sim sets them before setup.
var scale_defaults: Dictionary = {}
# Seat bonus: HP / attack / defense multipliers applied after the stage multiplier, set at construction or by
# load_snapshot and kept through evolution. 1.0 = none.
var bonus_hp_mult: float = 1.0
var bonus_attack_mult: float = 1.0
var bonus_defense_mult: float = 1.0

var position: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2.DOWN

var state: String = "benched"
var target_id: String = ""
var current_move_id: String = ""
var action_time_left: float = 0.0

# Signature move and shield
var signature_move_id: String = ""
var signature_charge: float = 0.0  # Charge 0..1; a full charge creates a free signature card
var signature_cooldown: float = 0.0  # Extra wait in seconds (cooldown_after_play)
var shield_time_left: float = 0.0
var shield_move_id: String = ""
var shield_reduction: float = 0.0  # Damage reduction of the current shield
# Movement over the last tick / dt, for leading shots and for views; zero off the field.
var velocity: Vector2 = Vector2.ZERO

# Evolution, partner, statuses and automatic signature
# Set only by the adventure referee. Never change the true final stage (signature unlock).
var evolution_gates: Array = []
var evolution_stage: int = 1
var max_evolution_stage: int = 1
var partner_skill_id: String = ""  # Move id of the current stage's partner skill
var is_partner: bool = false
var partner_time_left: float = 0.0
var partner_skill_used: bool = false
var partner_cooldown: float = 0.0  # Seconds until it can be called in again after leaving
var statuses: Dictionary = {}  # status id -> seconds left; stacks are in status_stacks
# status id -> stacks (>= 1), and immunity tag -> seconds left of the window after control or protection ends.
var status_stacks: Dictionary = {}
var status_immune: Dictionary = {}
# Paralysis: seconds left of the current stop and until the next roll. Internal, not in snapshots.
var control_stop_left: float = 0.0
var para_check_left: float = 0.0
var signature_ready_time: float = 0.0  # Seconds since the signature card appeared (the player's priority window)

# Status sources (status id -> {source_id, move_id}) and the fractional HP carried by per-second effects.
var status_sources: Dictionary = {}
var status_carry: Dictionary = {}
var heal_carry: float = 0.0


func has_type(element: String) -> bool:
	return type == element or secondary_type == element


func setup(p_id: String, p_side: String, p_slot: int, p_creature_id: String, creature: Dictionary, p_scale_defaults: Dictionary = {}) -> void:
	id = p_id
	side = p_side
	slot = p_slot
	creature_id = p_creature_id
	identity_state = empty_identity_state()
	_read_base(creature)
	if not p_scale_defaults.is_empty():
		scale_defaults = p_scale_defaults
	move_cooldowns.clear()
	action_cooldown = 0.0
	last_direct_hit_tick = -1
	apply_stage(creature, 1)
	hp = max_hp
	facing = Vector2.UP if side == "player" else Vector2.DOWN


# Continue the battle as a creature of another family. The caller applies the stage and sets the HP.
func change_family(p_creature_id: String, creature: Dictionary) -> void:
	creature_id = p_creature_id
	_read_base(creature)


# The values of a creature that every stage is computed from.
func _read_base(creature: Dictionary) -> void:
	display_name = String(creature.get("display_name", creature_id.to_upper()))
	type = String(creature.get("type", "normal"))
	role = String(creature.get("role", ""))
	base_max_hp = maxi(1, int(creature.get("max_hp", 1)))
	base_attack = maxi(1, int(creature.get("attack", 1)))
	base_defense = maxi(1, int(creature.get("defense", 1)))
	base_speed = float(creature.get("speed", 0.0))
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


# Evolution entry of a stage, or an empty dictionary.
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


# stage_defaults["<max_stage>"][stage - 1], or 1.0 if missing.
static func default_scale(defaults: Dictionary, max_stage: int, stage: int) -> float:
	var row: Variant = (defaults if not defaults.is_empty() else DEFAULT_STAGE_SCALES).get(str(max_stage), [])
	if row is Array and stage >= 1 and stage <= (row as Array).size():
		return float((row as Array)[stage - 1])
	return 1.0


# Recomputes stats, size and moves for a stage, relative to the base form. Does not change hp; sim.evolve_unit owns that
# rule. move_overrides, partner_skill and signature use the latest definition among stages 1..stage.
func apply_stage(creature: Dictionary, stage: int) -> void:
	max_evolution_stage = max_stage_of(creature)
	evolution_stage = clampi(stage, 1, max_evolution_stage)
	var entry := stage_entry(creature, evolution_stage)
	type = String(entry.get("type", creature.get("type", "normal")))
	secondary_type = String(entry.get("secondary_type", creature.get("secondary_type", "")))
	# The older style is only a movement fallback; role, stance and identity come from the entry that
	# BattleConfig.apply_identity wrote.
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
		# A replaced move inherits the remaining cooldown of its slot.
		var prev_id: String = old_ids[i] if i < old_ids.size() else mid
		move_cooldowns[mid] = float(old_cd.get(prev_id, old_cd.get(mid, 0.0)))
	partner_skill_id = partner_skill
	signature_move_id = signature


# Whether any seat bonus differs from 1.0.
func has_stat_bonus() -> bool:
	return bonus_hp_mult != 1.0 or bonus_attack_mult != 1.0 or bonus_defense_mult != 1.0


# Seat bonus for snapshots: {hp, attack, defense}.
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


# Can be attacked: on the field, not under entry protection and not untargetable (e.g. while underground).
func is_targetable() -> bool:
	return is_alive() and is_on_field() and state != "entering" and not is_untargetable()


func is_untargetable() -> bool:
	return float(statuses.get(UNTARGETABLE_STATUS, 0.0)) > 0.000001


static func empty_identity_state() -> Dictionary:
	return {"counters": {}, "icd": {}, "temp": {}, "timers": {}, "moved": {}, "motion": {}, "redirect": {}, "move_followup": {}}


# Identity counter value, 0 if absent.
func counter(id: String) -> int:
	var c: Variant = (identity_state.get("counters", {}) as Dictionary).get(id, {})
	return int((c as Dictionary).get("n", 0)) if c is Dictionary else 0


# Current temporary stance id, or "".
func temp_stance() -> String:
	var t: Dictionary = identity_state.get("temp", {}) if identity_state.get("temp", {}) is Dictionary else {}
	return String(t.get("id", "")) if float(t.get("t", 0.0)) > 0.000001 else ""


func has_shield() -> bool:
	return shield_time_left > 0.000001


func has_status(status_id: String) -> bool:
	return float(statuses.get(status_id, 0.0)) > 0.000001


# Current stacks, 0 if absent.
func stacks_of(status_id: String) -> int:
	if not has_status(status_id):
		return 0
	return maxi(1, int(status_stacks.get(status_id, 1)))


# Statuses for snapshots and the HUD: {status_id: {time_left, stacks, source, source_id[, by_partner]}}. source is the
# move id or "". source_id keeps lasting damage credited after a reconnect. by_partner appears only when true.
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
