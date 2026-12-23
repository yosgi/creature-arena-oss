extends RefCounted

# What a move does when its windup ends: melee, projectiles, heals, status and field moves, guards and protection.
const ProjectileLaunch := preload("res://scripts/battle/projectile_launch.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const MeleeClash := preload("res://scripts/battle/melee_clash.gd")


# Resolves a move at the end of its windup, by kind. target_id may be a unit or a barrel.
# melee / projectile miss if the target has left, fainted, is under entry protection or the barrel is destroyed.
# unit_ai moves a dash and calls apply_hit on contact. A partner's healing and shielding are scaled by support_mult and
# its terrain lasts at most field_max_duration.
static func resolve_attack(sim, u) -> void:
	var move_id: String = u.current_move_id
	if move_id == "":
		return
	var mv: Dictionary = sim.config.move(move_id)
	var kind := String(mv.get("kind", "melee"))
	var appearance: Dictionary = u.identity_state.get("appearance", {})
	if not appearance.is_empty() and not appearance.has("until_tick") and float(mv.get("power", 0.0)) > 0.0:
		appearance["until_tick"] = sim.tick + ceili(0.14 / sim.tick_delta)
	var profile: Dictionary = sim.config.attack_pattern(u.form_id, move_id)
	if sim.mode == "1v1" and kind == "melee" and MeleeClash.try_melee_clash(sim, u, mv):
		return
	# `cast` identity rules fire when the move resolves.
	sim.identity.on_cast(sim, u, move_id)
	if sim.is_over or not u.is_on_field():
		return
	if not profile.is_empty() and AttackPatterns.resolve(sim, u, move_id, mv, profile):
		return
	match kind:
		"heal":
			_resolve_heal(sim, u, move_id, mv)
			return
		"status":
			resolve_status_skill(sim, u, move_id, mv)
			return
		"protect":
			if sim.apply_status(u, String(mv.get("status", "protect")), float(mv.get("duration", 0.0)), u.id, move_id):
				sim.arm_move_followup(u, move_id)
			return
		"field":
			var tid := String(mv.get("terrain", ""))
			if tid != "" and not sim.config.terrain(tid).is_empty() and tid != sim.terrain:
				var cap := -1.0
				if u.is_partner:
					cap = float(sim.config.card("partner").get("field_max_duration", sim.config.card("partner").get("duration", 0.0)))
				sim.set_terrain(tid, u.side, u.id, cap)
			return
		"guard":
			var a = sim.get_active_unit(u.side)
			if a != null and a.is_alive() and a.is_on_field():
				var red: float = float(mv.get("shield_reduction", 0.0)) * (sim.partner_mult("support_mult") if u.is_partner else 1.0)
				sim.apply_shield(a, float(mv.get("duration", 0.0)), red)
			sim.apply_status(u, "taunt", float(mv.get("duration", 0.0)), u.id, move_id)
			return
	if kind == "melee":
		var cut := {"arc": 110.0, "reach": sim.melee_reach(mv)}
		var shape := AttackPatterns.area(u.position, u.facing, u.radius, mv, cut)
		UltimatePatterns.cut_tethers(sim, u, shape)
		UltimatePatterns.strike_reaction_objects(sim, u, shape, u.facing)
	var barrel: Dictionary = sim.find_barrel(u.target_id)
	var target = sim.units.get(u.target_id) if barrel.is_empty() else null
	var aim := Vector2.ZERO
	var target_radius := 0.0
	if not barrel.is_empty():
		if String(barrel["state"]) != "landed":
			return
		aim = barrel["position"]
		target_radius = sim.barrel_radius()
	else:
		if target == null or not target.is_targetable():
			return
		aim = target.position
		target_radius = target.radius
	match kind:
		"projectile":
			var copy_id: String = sim.sketch_projectile_id(u, move_id, target)
			if copy_id != move_id:
				var shot: Dictionary = sim.config.move(copy_id).duplicate()
				shot["range"] = mv["range"]
				u.identity_state.erase("sketch")
				ProjectileLaunch.launch_projectile(sim, u, aim, target.velocity, u.target_id, copy_id, shot, 0.0, sim.sketch_power_scale(mv, shot))
			elif int(mv.get("burst_count", 1)) > 1:
				ProjectileLaunch.start_bubble_burst(sim, u, aim, target, move_id, mv)
			else:
				ProjectileLaunch.launch_projectile(sim, u, aim, target.velocity if target != null else Vector2.ZERO, u.target_id, move_id, mv)
				ProjectileLaunch.observe_sketch_projectile(sim, u, target, move_id, mv)
		"volley":
			var count := maxi(1, int(mv.get("count", 1)))
			var spread: float = deg_to_rad(float(mv.get("spread_deg", 0.0)))
			var shot: Dictionary = sim.scatter_profile({}) if count > 1 and spread != 0.0 else {}
			for i in count:
				var off := 0.0 if count == 1 else -spread * 0.5 + spread * float(i) / float(count - 1)
				ProjectileLaunch.launch_projectile(sim, u, aim, target.velocity if target != null else Vector2.ZERO, u.target_id, move_id, mv, off, 1.0, 0.0, "", shot)
		_:
			var edge: float = u.position.distance_to(aim) - u.radius - target_radius
			if edge <= sim.melee_reach(mv):
				if target != null:
					sim.apply_hit(u, target, move_id)
				else:
					sim.damage_barrel(barrel, sim.barrel_damage(u, move_id), u)
			elif target != null and sim.is_close_melee_duel(u, target) and not sim.same_team(u.side, target.side) and sim.is_heavy_melee(mv):
				var seconds := float(sim.config.section("combat").get("melee_exchange", {}).get("miss_recovery", 0.70))
				begin_recovery(sim, u, seconds)
				report_melee_miss(sim, u, move_id)


# Heal target: target / status_target = self | ally | active_ally (default self).
static func _resolve_heal(sim, u, move_id: String, mv: Dictionary) -> void:
	var tgt = u
	match String(mv.get("target", mv.get("status_target", "self"))):
		"active_ally":
			tgt = sim.get_active_unit(u.side)
		"ally":
			tgt = sim.units.get(u.target_id) if u.target_id != "" else u
	# Healing stays within the team, but may reach a teammate's unit.
	if tgt == null or not tgt.is_alive() or not tgt.is_on_field() or not sim.same_team(tgt.side, u.side):
		return
	if tgt != u and u.position.distance_to(tgt.position) > float(mv.get("range", 0.0)) + tgt.radius + u.radius:
		return
	var pct: float = float(mv.get("heal_pct", 0.0)) * (sim.partner_mult("support_mult") if u.is_partner else 1.0)
	var amount := int(round(float(tgt.max_hp) * pct))
	sim.heal_unit(tgt, amount, u.id, move_id)
	if String(mv.get("status", "")) != "":
		sim.apply_status(tgt, String(mv["status"]), float(mv.get("duration", 0.0)), u.id, move_id)
	sim.arm_move_followup(u, move_id)


# Target of a status move (status_target, older key target): self / ally / enemy / area_enemy / area_ally; default enemy.
static func status_target_type(mv: Dictionary) -> String:
	return String(mv.get("status_target", mv.get("target", "enemy")))


# Radius of an area status move: radius, default range.
static func status_area_radius(mv: Dictionary) -> float:
	return float(mv.get("radius", mv.get("range", 0.0)))


static func tick_appearance(sim, u) -> void:
	var appearance: Dictionary = u.identity_state.get("appearance", {})
	var expires := int(appearance.get("until_tick", -1))
	if expires >= 0 and expires <= sim.tick:
		u.identity_state.erase("appearance")


static func random_copy_sprite(sim, u) -> String:
	var sprites: Array[String] = []
	for family in sim.config.section("creatures"):
		if family == u.creature_id:
			continue
		var creature: Dictionary = sim.config.creature(family)
		for stage in range(1, BattleUnit.max_stage_of(creature) + 1):
			var entry := BattleUnit.stage_entry(creature, stage)
			var path := String(entry.get("sprite_dir", creature.get("sprite_dir", "")))
			if path != "" and path not in sprites:
				sprites.append(path)
	return sprites[sim.rng.randi_range(0, sprites.size() - 1)] if not sprites.is_empty() else ""


# Enemy kinds only affect the enemy team (not protected units); self / ally kinds only affect the own team. area_*
# takes every valid unit within status_area_radius of the caster. The default duration comes from the status definition.
static func resolve_status_skill(sim, u, move_id: String, mv: Dictionary) -> void:
	if bool(mv.get("copy_appearance", false)):
		u.identity_state["appearance"] = {"sprite": random_copy_sprite(sim, u)}
		return
	var evade_distance := float(mv.get("evade_distance", 0.0))
	if evade_distance > 0.0:
		if sim.identity.can_self_move(sim, u):
			if bool(mv.get("evade_blink", false)):
				sim.identity.blink_to(sim, u, u.position + u.facing * evade_distance, "evade")
			else:
				sim.identity.push(sim, u, u, u.facing, evade_distance, float(mv.get("evade_slide_seconds", UnitAI.SKILL_EVADE_SLIDE)), "self_dash", 0.0, move_id)
			if mv.has("defense_followup"):
				sim._unit_ai.note_skill_evasion_moved(u)
		return
	var status_id := String(mv.get("status", ""))
	var dur := float(mv.get("duration", 0.0))
	var tt := status_target_type(mv)
	match tt:
		"area_enemy", "area_ally":
			var r := status_area_radius(mv)
			var pool: Array = sim.targetable_enemies(u.side) if tt == "area_enemy" else sim.allied_on_field_units(u.side)
			for o in pool:
				if not o.is_alive() or not o.is_on_field() or o.state == "entering":
					continue
				if o != u and u.position.distance_to(o.position) > r + o.radius + u.radius:
					continue
				sim.apply_status(o, status_id, dur, u.id, move_id)
			return
	var tgt = u
	if tt == "enemy" or tt == "ally":
		tgt = sim.units.get(u.target_id)
	if tgt == null or not tgt.is_alive() or not tgt.is_on_field():
		return
	# Never debuff a teammate or buff an enemy.
	if tt == "enemy" and (sim.same_team(tgt.side, u.side) or not tgt.is_targetable()):
		return
	if tt != "enemy" and not sim.same_team(tgt.side, u.side):
		return
	if tgt != u and u.position.distance_to(tgt.position) > float(mv.get("range", 0.0)) + tgt.radius + u.radius:
		return
	sim.apply_status(tgt, status_id, dur, u.id, move_id)
	sim.arm_move_followup(u, move_id)


static func begin_recovery(sim, u, seconds: float) -> void:
	sim._unit_ai.interrupt(u)
	u.current_move_id = ""
	u.action_time_left = seconds
	sim.set_unit_state(u, "recovering", u.target_id)


static func note_projectile_cut(sim, u, move_id: String, enemy_id: String) -> void:
	var move: Dictionary = sim.config.move(move_id)
	if move.has("defense_followup"):
		sim._unit_ai.note_defense_followup(sim, u, enemy_id, String(move["defense_followup"]), "cut")


static func report_melee_miss(sim, attacker, move_id: String) -> void:
	var defender = sim.units.get(attacker.target_id)
	if defender != null:
		sim._unit_ai.note_melee_miss(defender, attacker)
	sim._emit("melee_missed", {"unit_id": attacker.id, "side": attacker.side, "target_id": attacker.target_id,
		"move_id": move_id, "position": attacker.position, "recovery": attacker.action_time_left})
