extends RefCounted

# 每个形态在召唤时触发一次确定性的支援效果。只复用现有状态、护盾、治疗和全局场地结算，
# 不增加常驻单位、碰撞体或逐 tick 区域；2v2 同队仍只有一只伙伴。

static func apply(sim, partner) -> bool:
	var profile: Dictionary = sim.config.partner_profile(partner.form_id)
	if profile.is_empty():
		return false
	var ally = _ally(sim, partner)
	var weakest = _weakest_ally(sim, partner)
	var enemy = _enemy(sim, partner)
	var applied := 0
	var target_id := ""
	for raw in profile.get("effects", []):
		if not raw is Dictionary:
			continue
		var effect: Dictionary = raw
		var kind := String(effect.get("kind", ""))
		var scope := String(effect.get("target", "ally"))
		var target = enemy if scope == "enemy" else (weakest if scope == "weakest_ally" else ally)
		if scope == "self":
			target = partner
		if (kind == "heal" or kind == "shield") and scope == "ally":
			target = weakest
		match kind:
			"status":
				var sid := String(effect.get("status", ""))
				if target != null and not sim.config.status_def(sid).is_empty():
					if sim.apply_status(target, sid, maxf(0.1, float(effect.get("duration", 0.0))), partner.id, partner.partner_skill_id):
						applied += 1
						target_id = target.id
			"heal":
				if target != null and target.hp < target.max_hp:
					var pct := clampf(float(effect.get("pct", 0.0)), 0.0, 0.08)
					var amount := mini(roundi(float(target.max_hp) * pct), target.max_hp - target.hp)
					if amount > 0:
						sim.heal_unit(target, amount, partner.id, partner.partner_skill_id)
						applied += 1
						target_id = target.id
			"shield":
				if target != null:
					var reduction := clampf(float(effect.get("reduction", 0.0)), 0.0, 0.28)
					# 1 球护盾牌可能已经生效；支援不能用较弱护盾覆盖它。
					if reduction > target.shield_reduction or not target.has_shield():
						sim.apply_shield(target, clampf(float(effect.get("duration", 0.0)), 0.1, 2.7), reduction)
						applied += 1
						target_id = target.id
			"shorten_shield":
				var seconds := clampf(float(effect.get("seconds", 0.0)), 0.0, 1.2)
				if target != null and sim.shorten_shield(target, seconds):
					applied += 1
					target_id = target.id
			"clear_positive_stages":
				if target != null and _clear_positive_stages(sim, target):
					applied += 1
					target_id = target.id
			"extend_cooldown", "advance_cooldown":
				var seconds := clampf(float(effect.get("seconds", 0.0)), 0.0, 1.2)
				var delta := seconds if kind == "extend_cooldown" else -seconds
				if target != null and _shift_cooldown(target, delta):
					applied += 1
					target_id = target.id
			"clear_control":
				var control: String = sim.control_status(target) if target != null else ""
				if control != "":
					sim.remove_status(target, control, "partner_cleanse")
					applied += 1
					target_id = target.id
			"terrain":
				var tid := String(effect.get("terrain", ""))
				if not sim.config.terrain(tid).is_empty():
					var duration := clampf(float(effect.get("duration", 4.0)), 0.1, 4.0)
					if sim.terrain != tid or sim.terrain_time_left < duration:
						sim.set_terrain(tid, partner.side, partner.id, duration)
						applied += 1
	if applied > 0:
		var focus = sim.units.get(target_id)
		sim.emit_event("partner_support_triggered", {"side": partner.side, "unit_id": partner.id,
			"profile_id": String(profile["id"]), "target_id": target_id,
			"position": focus.position if focus != null else partner.position})
	return applied > 0


static func _clear_positive_stages(sim, target) -> bool:
	var cleared := false
	for status_id in target.statuses.keys():
		var definition: Dictionary = sim.config.status_def(str(status_id))
		if not str(definition.get("stat", "")).is_empty() and int(definition.get("stage_delta", 0)) > 0:
			sim.remove_status(target, str(status_id), "haze")
			cleared = true
	return cleared


static func _shift_cooldown(target, delta: float) -> bool:
	var chosen := ""
	var remaining := 0.0
	for move_id in target.move_ids:
		var cooldown := float(target.move_cooldowns.get(move_id, 0.0))
		if cooldown > remaining:
			chosen = move_id
			remaining = cooldown
	if chosen.is_empty() or is_zero_approx(delta):
		return false
	target.move_cooldowns[chosen] = maxf(0.0, remaining + delta)
	return true


static func _ally(sim, partner):
	var owner = sim.get_active_unit(partner.side)
	if owner != null and owner.is_alive() and owner.is_on_field():
		return owner
	for u in sim.allied_on_field_units(partner.side):
		if u != partner and u.is_alive() and u.is_on_field() and not u.is_partner:
			return u
	return null


static func _weakest_ally(sim, partner):
	var best = null
	for u in sim.allied_on_field_units(partner.side):
		if u == partner or not u.is_alive() or not u.is_on_field() or u.is_partner:
			continue
		if best == null or u.hp_ratio() < best.hp_ratio():
			best = u
	return best


static func _enemy(sim, partner):
	var origin = _ally(sim, partner)
	var pos: Vector2 = origin.position if origin != null else partner.position
	var best = null
	var dist := INF
	for u in sim.enemy_on_field_units(partner.side):
		if not u.is_alive() or not u.is_on_field() or u.is_partner:
			continue
		var d: float = pos.distance_squared_to(u.position)
		if d < dist:
			best = u
			dist = d
	return best
