extends RefCounted

# Damage formula and hits: computing and estimating damage, applying a hit with its statuses, defensive reactions, and healing.
const UnitRotation := preload("res://scripts/battle/unit_rotation.gd")
const MoveFollowups := preload("res://scripts/battle/move_followups.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const MoveFields := preload("res://scripts/battle/move_fields.gd")
const ReactionObjects := preload("res://scripts/battle/reaction_objects.gd")


# Extra weight for ordinary damaging moves. Signatures, partner skills and damage over time are unchanged.
static func basic_attack_multiplier(sim, attacker, move_id: String, mv: Dictionary) -> float:
	if attacker != null and attacker.move_ids.has(move_id) and String(mv.get("kind", "")) in ["melee", "projectile", "dash", "volley"] and float(mv.get("power", 0.0)) > 0.0:
		return maxf(0.0, sim.config.get_float("combat", "basic_attack_damage_mult", 1.0))
	return 1.0


# Damage = power x attack / defense (with statuses and stat stages) x type effectiveness x terrain x (1 - shield)
# x damage_taken_mult x partner attack_mult x rng(1 +- variance) x crit multiplier, rounded, at least damage.min.
# Order of rolls on sim.rng: variance first, then crit, which is only rolled when its chance is strictly between 0 and 1.
# override may supply power / type for identity pseudo-moves.
static func compute_damage(sim, attacker, target, move_id: String, from_partner: bool = false, override: Dictionary = {}) -> Dictionary:
	var mv: Dictionary = sim.config.move(move_id)
	var mtype := String(override.get("type", mv.get("type", "normal")))
	var effectiveness: float = sim.config.type_damage_multiplier(mtype, target.type, target.secondary_type)
	var terrain_mult: float = sim._terrain_attack_multiplier(attacker, mtype)
	var shield_mult: float = 1.0 - target.shield_reduction if target.has_shield() else 1.0
	var taken_mult: float = damage_taken_mult(sim, target, attacker) * MoveFields.defense_mult(sim, target)
	var pmult: float = sim.partner_mult("attack_mult") if from_partner else 1.0
	var variance: float = sim.config.get_float("damage", "variance", 0.0)
	var roll: float = sim.rng.randf_range(1.0 - variance, 1.0 + variance)
	var critical := false
	var rate: float = sim.crit_rate(attacker, target, move_id)
	if rate >= 1.0:
		critical = true
	elif rate > 0.0:
		critical = sim.rng.randf() < rate
	var crit_mult: float = maxf(1.0, float((sim.config.section("combat").get("crit", {}) as Dictionary).get("mult", 1.5))) if critical else 1.0
	var basic_mult := basic_attack_multiplier(sim, attacker, move_id, mv)
	var raw: float = float(override.get("power", mv.get("power", 0.0))) * basic_mult * sim._move_offense(attacker, mv) / sim.effective_defense(target) * effectiveness * terrain_mult * shield_mult * taken_mult * pmult * roll * crit_mult
	var amount := maxi(sim.config.get_int("damage", "min", 1), int(round(raw)))
	return {"amount": amount, "effectiveness": effectiveness, "terrain_multiplier": terrain_mult, "shield_multiplier": shield_mult, "critical": critical}


# Damage estimate for the AI; consumes no random numbers. worst = true uses the top of the variance range and the
# expected crit bonus.
static func estimate_damage(sim, attacker, target, move_id: String, worst: bool = true) -> float:
	var mv: Dictionary = sim.config.move(move_id)
	var power := float(mv.get("power", 0.0))
	if power <= 0.0 or attacker == null or target == null:
		return 0.0
	var mtype := String(mv.get("type", "normal"))
	var shield_mult: float = 1.0 - target.shield_reduction if target.has_shield() else 1.0
	var variance: float = sim.config.get_float("damage", "variance", 0.0) if worst else 0.0
	var crit_cfg: Dictionary = sim.config.section("combat").get("crit", {}) if sim.config.section("combat").get("crit", {}) is Dictionary else {}
	var crit_exp: float = 1.0 + sim.crit_rate(attacker, target, move_id) * (maxf(1.0, float(crit_cfg.get("mult", 1.0))) - 1.0)
	var pmult: float = sim.partner_mult("attack_mult") if attacker.is_partner else 1.0
	return power * basic_attack_multiplier(sim, attacker, move_id, mv) * sim._move_offense(attacker, mv) / sim.effective_defense(target) * sim.config.type_damage_multiplier(mtype, target.type, target.secondary_type) \
		* sim._terrain_attack_multiplier(attacker, mtype) * shield_mult * damage_taken_mult(sim, target, attacker) * pmult * (1.0 + variance) * crit_exp


# Damage taken: statuses x temporary identity stances x full-HP reduction for forms that have one (Multiscale).
static func damage_taken_mult(sim, target, attacker = null) -> float:
	var full_hp_mult: float = target.full_hp_damage_mult if target.hp == target.max_hp else 1.0
	return sim.status_mult(target, "damage_taken_mult") * sim.identity.damage_taken_mult(target, attacker) * full_hp_mult


# Hits one unit: removes HP, emits damage, advances resources and applies the move's status.
# defer = true leaves faint handling to the caller, so a signature that hits several units settles all damage first and
# then processes faint -> partner leaves -> forced swap in order.
# from_partner: -1 = whether the attacker is a partner now; 0 / 1 = given by the caller (projectiles record it at launch).
# A protected target only emits protect_blocked. Moves with power <= 0 only apply their status: no damage event, draw
# progress or crit roll. Damage wakes a sleeper. A status_chance below 1 (default 1.0) is rolled on the public stream.
static func apply_hit(sim, attacker, target, move_id: String, defer: bool = false, from_partner: int = -1, damage_scale: float = 1.0, allow_field_chain: bool = true, signature_cast_id: String = "", incoming: Vector2 = Vector2.ZERO, periodic: bool = false, followup_style: String = "") -> int:
	if sim.is_over or target == null or not target.is_targetable():
		return 0
	# Safety net: callers already select enemies only.
	if attacker != null and sim.same_team(attacker.side, target.side):
		return 0
	var fp: bool = (attacker != null and attacker.is_partner) if from_partner < 0 else from_partner == 1
	var mv: Dictionary = sim.config.move(move_id)
	if UltimatePatterns.intercept_clone(sim, target, move_id, mv):
		return 0
	if sim.is_protected(target):
		sim._emit("protect_blocked", {"unit_id": target.id, "side": target.side, "source_id": attacker.id if attacker != null else "",
			"move_id": move_id, "protect_move_id": target.status_sources.get("protect", {}).get("move_id", ""), "incoming": incoming.normalized()})
		if attacker != null and float(mv.get("power", 0.0)) > 0.0:
			MoveFollowups.on_block(sim, target, attacker)
		return 0
	var amount := 0
	if float(mv.get("power", 0.0)) > 0.0:
		var dmg := compute_damage(sim, attacker, target, move_id, fp)
		amount = maxi(0, int(round(float(dmg["amount"]) * damage_scale)))
		# Guard redirection first moves part of the damage to a teammate that is guarding.
		amount = sim.identity.redirect_damage(sim, attacker, target, move_id, amount, fp)
		if sim.timed != null and not periodic:
			amount = sim.timed.soften(sim, attacker, target, move_id, amount)
		# Events, resource progress and damage numbers use the HP actually lost, without overkill.
		amount = sim.take_damage_hp(target, amount)
		var damage_event := {
			"source_id": attacker.id,
			"target_id": target.id,
			"move_id": move_id,
			"amount": amount,
			"hp": target.hp,
			"max_hp": target.max_hp,
			"effectiveness": float(dmg["effectiveness"]),
			"terrain_multiplier": float(dmg["terrain_multiplier"]),
			"shielded": float(dmg["shield_multiplier"]) < 1.0,
			"incoming": incoming.normalized(),
			"critical": bool(dmg["critical"]),
			"by_partner": fp,
			"signature_cast_id": signature_cast_id,
		}
		if periodic:
			damage_event["periodic"] = true
		if followup_style != "":
			damage_event["followup_style"] = followup_style
		sim._emit("damage", damage_event)
		sim.rules.on_damage(sim, attacker, target, amount, move_id, fp)
		if attacker != null and amount > 0 and not periodic and float(dmg["shield_multiplier"]) < 1.0:
			ReactionObjects.charge_reprisal(sim, target, mv, incoming, attacker)
		if amount > 0 and not periodic and allow_field_chain and followup_style.is_empty():
			UltimatePatterns.try_rescue_toss(sim, attacker, target)
		if amount > 0 and target.hp > 0 and sim.control_kind(target) == "sleep":
			sim.remove_status(target, sim.control_status(target), "woke")
	if amount > 0 and target.hp > 0 and bool(mv.get("clear_positive_stages", false)):
		sim.clear_positive_stages(target)
	var status_id := String(mv.get("status", "")) if followup_style == "" else ""
	if target.hp > 0 and status_id != "" and String(mv.get("kind", "")) != "heal":
		var chance := float(mv.get("status_chance", 1.0))
		if chance >= 1.0 or sim.rng.randf() < chance:
			sim.apply_status(target, status_id, float(mv.get("duration", 0.0)), attacker.id, move_id)
	var options: Variant = mv.get("status_options", [])
	if followup_style == "" and amount > 0 and target.hp > 0 and options is Array and not options.is_empty():
		if sim.rng.randf() < clampf(float(mv.get("status_option_chance", 1.0)), 0.0, 1.0):
			var option: Variant = options[sim.rng.randi_range(0, options.size() - 1)]
			if option is Dictionary and option.has("status") and option.has("duration"):
				sim.apply_status(target, String(option["status"]), float(option["duration"]), attacker.id, move_id)
	# Identity rule order: attacker's hit -> defender's damaged (may reflect) -> attacker's kill. Pseudo-move damage does
	# not pass through here, so this cannot recurse.
	if amount > 0 and attacker != null:
		if not periodic and followup_style == "":
			_apply_defense_on_hit(sim, attacker, target, move_id, mv)
			sim.identity.on_hit(sim, attacker, target, move_id, amount)
		sim.identity.on_damaged(sim, target, attacker, move_id, amount)
		MoveFollowups.on_damaged(sim, target)
		if target.has_status("mirror_wall") and mv.get("kind") in ["melee", "dash"] and attacker.is_targetable():
			sim.identity.deal_fixed(sim, target, attacker, "johto_chikorita_reflect", maxi(1, roundi(amount * 0.28)), false)
		if target.hp <= 0:
			sim.identity.on_kill(sim, attacker, target, move_id)
		UltimatePatterns.record_damage(sim, target, amount)
		if allow_field_chain:
			UltimatePatterns.chain_hit(sim, attacker, target, move_id)
	if not defer:
		UnitRotation.process_faints(sim)
	return amount


static func _apply_defense_on_hit(sim, attacker, target, move_id: String, move: Dictionary) -> void:
	if not (move.has("steal_defense_duration") or move.has("hit_defense_stages")) or not attacker.move_ids.has(move_id):
		return
	var steal_seconds := float(move.get("steal_defense_duration", 0.0))
	if steal_seconds > 0.0 and attacker.is_alive() and sim.apply_status(target, "defense_down_1", steal_seconds, attacker.id, move_id):
		if sim.apply_status(attacker, "defense_up_1", steal_seconds, attacker.id, move_id):
			sim._emit("defense_transferred", {"unit_id": attacker.id, "side": attacker.side, "move_id": move_id, "target_id": target.id})
	var stages := clampi(int(move.get("hit_defense_stages", 0)), 0, 2)
	if stages > 0:
		var before := _effective_defense_stage(sim, attacker)
		var status_id := "defense_up_%d" % stages
		if sim.apply_status(attacker, status_id, float(move.get("hit_defense_duration", 0.0)), attacker.id, move_id):
			var added := maxi(0, _effective_defense_stage(sim, attacker) - before)
			sim._emit("defense_gain", {"unit_id": attacker.id, "side": attacker.side, "move_id": move_id, "stages": added})


static func _effective_defense_stage(sim, u) -> int:
	var stage := 0
	for status_id in u.statuses:
		var definition: Dictionary = sim.config.status_def(String(status_id))
		if definition.get("stat") == "defense" and u.has_status(status_id):
			stage += int(definition.get("stage_delta", 0)) * u.stacks_of(status_id)
	var cap := maxi(0, sim.config.get_int("combat", "stat_stage_max", 6))
	return clampi(stage, -cap, cap)


# Healing from moves, terrain or regen. Capped at max_hp; emits nothing when 0 HP is restored.
static func heal_unit(sim, u, amount: int, source_id: String, move_id: String, periodic: bool = false) -> int:
	if u == null or not u.is_alive() or u.has_status("heal_block"):
		return 0
	amount = mini(amount, u.max_hp - u.hp)
	if amount <= 0:
		return 0
	u.hp += amount
	var fields := {"unit_id": u.id, "amount": amount, "hp": u.hp, "max_hp": u.max_hp, "source_id": source_id, "move_id": move_id}
	if periodic:
		fields["periodic"] = true
	sim._emit("heal", fields)
	return amount
