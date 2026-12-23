extends RefCounted

# Reusable ultimate mechanics, advanced on fixed ticks with state that is part of room snapshots. The move defines the shape
# and `pattern` the phases that follow the hit. Projectiles keep their launch direction and never home.
const ReactionObjects := preload("res://scripts/battle/reaction_objects.gd")
const MoveFields := preload("res://scripts/battle/move_fields.gd")
const EffectGeometry := preload("res://scripts/battle/effect_geometry.gd")

const DAMAGE_FIELDS := MoveFields.DAMAGE_FIELDS

const TETHER := ReactionObjects.TETHER
const REFLECT_STANCE := ReactionObjects.REFLECT_STANCE
const REPRISAL := ReactionObjects.REPRISAL
const SPORE := ReactionObjects.SPORE
const RIDGE := ReactionObjects.RIDGE
const TETHER_HIT_SCALE := ReactionObjects.TETHER_HIT_SCALE
const PATTERNS := ["status", "healing", "channel", "orbit", "dash", "rage", "delayed", "aura", "counter", "ricochet", "clones", "slam", "quake", "laser", "orb", "storm", "spikes", "ring", "toss", "sky_flight"]
const ONE_SHOT_PATTERNS := ["cannon", "strike"]
const REGULAR_EFFECTS := ["breath", "shell_spin", "orbiting_blades", "body_drop", "rebound_combo", "copy_echo", "tail_wave"]


static func base_damage_scale(move: Dictionary) -> float:
	var pattern: String = String(move.get("ultimate_pattern", ""))
	if bool(move.get("phase_only", false)) or pattern in ["quake", "toss"] or bool(move.get("lane_strikes", false)) or float(move.get("beam_burst_seconds", 0.0)) > 0.0: return 0.0
	if pattern == "delayed" or pattern == "orb": return 0.25
	if pattern == "counter": return 0.35
	if ["channel", "laser", "storm", "aura", "ring", "spikes", "clones", "ricochet", "slam", "dash"].has(pattern): return 0.45
	return 1.0


static func activate(sim, caster, tele: Dictionary) -> void:
	var move_id: String = String(tele["move_id"])
	var mv: Dictionary = sim.config.move(move_id)
	var pattern: String = String(mv.get("ultimate_pattern", ""))
	if pattern not in PATTERNS and pattern not in ONE_SHOT_PATTERNS:
		return
	var center: Vector2 = tele["center"]
	var direction: Vector2 = tele["direction"]
	if pattern == "quake" and String(tele.get("shape", "circle")) == "line":
		center = Vector2(tele["origin"]) + direction * float(tele["length"])
	var effect := {"cast_id": String(tele.get("id", "")), "pattern": pattern, "owner_id": caster.id, "side": caster.side, "move_id": move_id,
		"center": center, "direction": direction, "origin": tele["origin"] if bool(mv.get("lane_strikes", false)) else caster.position, "radius": maxf(44.0, float(tele.get("radius", 0.0))),
		"length": maxf(100.0, float(tele.get("length", 0.0))), "width": maxf(44.0, float(tele.get("width", 0.0))),
		"age": 0.0, "duration": 0.0, "interval": 0.5, "next_pulse": 0.0, "pulse": 0}
	if (mv.has("beam_style") or float(mv.get("beam_turn_deg", 0.0)) > 0.0) and pattern in ["channel", "laser"]:
		effect["track_angle"] = direction.angle()
		effect["beam_target"] = String(tele.get("beam_target", ""))
		effect["width"] = float(tele["width"])
		effect["length"] = float(tele["length"])
	if tele.has("channel_length"):
		effect["length"] = tele["channel_length"]
		effect["guard_length"] = tele["length"]
		effect["guard_until"] = tele["clash_hold"]
		effect["clash_point"] = tele["clash_point"]
		effect["clash_retreat"] = bool(tele.get("clash_retreat", false))
		if tele.has("clash_id"):
			effect["clash_id"] = tele["clash_id"]
	var healing_pulses := clampi(int(mv.get("heal_pulse_count", 0)), 0, 5) if pattern == "healing" else 0
	match pattern:
		"sky_flight":
			for i in range(sim.ultimate_effects.size() - 1, -1, -1):
				var old: Dictionary = sim.ultimate_effects[i]
				if old["pattern"] == "sky_flight" and old["owner_id"] == caster.id:
					sim.ultimate_effects.remove_at(i)
			effect["duration"] = float(mv["flight_seconds"])
			effect["interval"] = float(mv["flight_pulse_interval"])
			effect["direction"] = caster.facing
		"status":
			if String(mv.get("ultimate_target", "")) == "time_room":
				var radius: float = float(effect["radius"])
				var duration := clampf(float(mv.get("field_duration", 5.0)), 1.0, 7.0)
				var field_move := move_id if mv.has("field_cooldown_shift") else ""
				add_field(sim, "time_room", caster, center, radius, duration, field_move, "", String(tele.get("id", "")))
			else:
				for target in sim.enemy_on_field_units(caster.side):
					if target.is_targetable() and sim.telegraph_depth(tele, target.position, target.radius) > 0.0:
						sim.apply_status(target, "slow", 2.0, caster.id, move_id)
		"toss":
			var grabbed = null
			for enemy in sim.targetable_enemies(caster.side):
				if sim.is_protected(enemy) or sim.telegraph_depth(tele, enemy.position, enemy.radius) <= 0.0 \
						or toss_for_unit(sim, enemy.id).size() > 0:
					continue
				if grabbed == null or enemy.position.distance_to(center) < grabbed.position.distance_to(center):
					grabbed = enemy
			if grabbed != null:
				effect["grabbed_id"] = grabbed.id
				effect["center"] = grabbed.position
				effect["duration"] = float(mv.get("toss_duration", 0.84))
				effect["interval"] = effect["duration"]
				sim.cancel_signature(grabbed, "grabbed")
				sim.cancel_dash(grabbed)
				sim.set_unit_state(grabbed, "idle", "")
			if grabbed != null and mv.get("ally_can_break_grab", false):
				sim.emit_event("toss_clamped", {"unit_id": caster.id, "target_id": grabbed.id,
					"move_id": move_id, "position": grabbed.position, "direction": direction})
		"healing":
			if healing_pulses > 0:
				effect["interval"] = clampf(float(mv.get("pulse_interval", 0.9)), 0.6, 1.3)
				effect["duration"] = float(effect["interval"]) * healing_pulses
			else:
				for ally in sim.allied_on_field_units(caster.side):
					sim.heal_unit(ally, maxi(1, int(round(ally.max_hp * 0.18))), caster.id, move_id)
					if not ally.has_shield() or ally.shield_reduction < 0.25 \
							or (is_equal_approx(ally.shield_reduction, 0.25) and ally.shield_time_left < 1.6):
						sim.apply_shield(ally, 1.6, 0.25)
		"rage":
			sim.apply_status(caster, "attack_up_2", 5.0, caster.id, move_id)
			sim.apply_status(caster, "haste", 5.0, caster.id, move_id)
			sim.arm_move_followup(caster, move_id)
		"counter":
			sim.apply_shield(caster, 2.5, 0.5)
			effect["duration"] = 2.5
			effect["interval"] = 2.5
		"channel", "laser":
			var interval := clampf(float(mv.get("pulse_interval", 0.6)), 0.35, 0.95)
			effect["duration"] = interval * clampi(int(mv.get("pulse_count", 4)), 1, 5)
			effect["interval"] = interval
		"cannon":
			var muzzle: Vector2 = sim.arena.clamp_to_bounds(Vector2(caster.position) + direction * caster.radius, 1.0)
			var shot := {"kind": "dart", "weight": 4, "shape": "cannon_orb"}
			sim._launch_projectile(caster, muzzle + direction * float(effect["length"]), Vector2.ZERO, "",
				move_id, mv, 0.0, 1.0, float(effect["width"]) * 0.36, str(effect["cast_id"]), shot, muzzle)
		"orbit":
			effect["duration"] = 1.8
			effect["interval"] = 0.45
		"dash":
			var interval := clampf(float(mv.get("pulse_interval", 0.6)), 0.35, 0.95)
			effect["duration"] = interval * clampi(int(mv.get("pulse_count", 3)), 1, 5)
			effect["interval"] = interval
			if bool(mv.get("dash_to_line_end", false)) and String(tele["shape"]) == "line":
				effect["dash_destination"] = Vector2(tele["origin"]) + direction * float(tele["length"])
			if float(mv.get("charge_seconds", 0.0)) > 0.0:
				var start: Vector2 = caster.position
				var arc := float(mv.get("flight_arc", 0.0))
				var aim: Vector2 = tele["center"] if arc > 0.0 else Vector2(tele["origin"]) + direction * float(tele["length"])
				var endpoint: Vector2 = sim.arena.clamp_unit(aim, caster.radius)
				effect["center"] = endpoint
				effect["dash_destination"] = endpoint
				effect["length"] = start.distance_to(endpoint)
				effect["width"] = float(tele["width"])
				if arc > 0.0:
					var middle := start.lerp(endpoint, 0.5)
					var offset := direction.orthogonal() * arc
					var near: Vector2 = sim.arena.clamp_unit(middle + offset, caster.radius)
					var far: Vector2 = sim.arena.clamp_unit(middle - offset, caster.radius)
					effect["flight_offset"] = offset if near.distance_squared_to(middle) >= far.distance_squared_to(middle) else -offset
					effect["width"] = float(tele["radius"]) * 2.0
				effect["duration"] = maxf(sim.tick_delta, float(mv["charge_seconds"]))
				effect["interval"] = float(effect["duration"]) + 1.0
				effect["charge_hits"] = []
				effect["charge_front"] = start
		"ricochet", "slam":
			effect["duration"] = 2.4
			effect["interval"] = 0.36 if pattern == "ricochet" else 0.6
		"quake":
			# Timed impacts travel toward the chosen point. Each impact
			# emits its own damage pulse; the telegraph does no upfront damage.
			effect["interval"] = clampf(float(mv.get("pulse_interval", 0.9)), 0.5, 1.2)
			effect["duration"] = clampi(int(mv.get("pulse_count", 3)), 1, 5) * float(effect["interval"])
			if bool(mv.get("continuous_travel", false)):
				effect["continuous_travel"] = true
		"delayed", "orb":
			effect["duration"] = 1.5
			effect["interval"] = 1.5
			if mv.get("pulse_fx") in ["sky_bolt", "venom_splash"]:
				effect["radius"] = float(tele["radius"])
				effect["interval"] = 0.46 if mv.get("pulse_fx") == "sky_bolt" else 0.62
				effect["duration"] = effect["interval"]
			elif float(mv.get("pulse_interval", 0.0)) > 0.0 and (mv.has("pulse_damage_scales") or mv.get("pulse_fx") in [
					"earth_heave", "sacred_feather", "psychic_lift", "prism_crush", "hammer_fist", "icicle_fall", "tandem_fists", "shadow_implode"]):
				effect["interval"] = float(mv["pulse_interval"])
				effect["duration"] = float(effect["interval"]) * clampi(int(mv.get("pulse_count", 1)), 1, 5)
		"aura", "storm", "spikes", "ring", "clones":
			effect["duration"] = 3.0
			effect["interval"] = 0.6
			if mv.get("pulse_fx") == "eruption_columns":
				effect["eruption"] = true
				effect["radius"] = float(tele["radius"])
				effect["interval"] = 0.34
				effect["duration"] = float(effect["interval"]) * 5.0
			if pattern == "spikes" and bool(mv.get("lane_strikes", false)):
				effect["interval"] = float(mv.get("pulse_interval", 0.60))
				effect["duration"] = float(effect["interval"]) * lane_strike_count(mv)
			if mv.get("pulse_fx") == "water_whirlpool":
				effect["interval"] = float(mv["pulse_interval"])
				effect["duration"] = float(effect["interval"]) * clampi(int(mv.get("pulse_count", 4)), 1, 5)
			if mv.get("pulse_fx") == "voice_pressure":
				effect["interval"] = float(mv["pulse_interval"])
				effect["duration"] = float(effect["interval"]) * int(mv["pulse_count"])
			if pattern == "ring" and float(mv.get("pulse_band_width", 0.0)) > 0.0:
				effect["duration"] = 0.6 * clampi(int(mv.get("pulse_count", 3)), 1, 5)
			if pattern == "clones":
				effect["charges"] = 2
				if mv.get("pulse_fx") == "surround":
					effect["surround"] = true
					effect["charges"] = 0
					effect["interval"] = 0.30
					effect["duration"] = 1.50
				var rapid := float(mv.get("rapid_attack_seconds", 0.0))
				if rapid > 0.0:
					sim.apply_status(caster, "mirror_transform", rapid, caster.id, move_id)
					effect["duration"] = rapid
					effect["interval"] = rapid
	if mv.has("wave_seconds"):
		effect["wave_front"] = 0.0
		effect["wave_hits"] = []
		if mv.get("wave_barrel_cover", false):
			effect["wave_covers"] = []
		effect["duration"] = float(mv["wave_seconds"])
		effect["interval"] = float(effect["duration"]) + 1.0
	if float(effect["duration"]) > 0.0:
		var burst := float(mv.get("beam_burst_seconds", 0.0))
		effect["next_pulse"] = maxf(0.27, float(effect["interval"]) - burst * 0.8) if burst > 0.0 else float(effect["interval"])
		if pattern == "sky_flight":
			effect["next_pulse"] = float(mv["flight_first_pulse"])
		sim.ultimate_effects.append(effect)
		if _channels(effect):
			sim.set_unit_state(caster, "channeling", "")
	var field: String = MoveFields.FIELD_BY_TYPE.get(String(mv.get("type", "")), "")
	if field != "" and healing_pulses == 0 and bool(mv.get("leave_field", true)):
		add_field(sim, field, caster, center, 108.0, 7.0, move_id)
	sim.emit_event("ultimate_pattern_started", {"pattern": pattern, "unit_id": caster.id, "side": caster.side,
		"move_id": move_id, "center": center, "duration": effect["duration"]})


static func tick(sim) -> void:
	MoveFields.tick_fields(sim)
	for i in range(sim.ultimate_effects.size() - 1, -1, -1):
		var e: Dictionary = sim.ultimate_effects[i]
		var caster = sim.units.get(String(e["owner_id"]))
		if caster == null or not caster.is_on_field() or not caster.is_alive():
			sim.ultimate_effects.remove_at(i)
			continue
		if e.has("clash_id"):
			continue
		if e["pattern"] in [SPORE, RIDGE, REPRISAL]:
			e["age"] = float(e["age"]) + sim.tick_delta
			if e.get("spent", false) or float(e["age"]) + 0.000001 >= float(e["duration"]):
				sim.ultimate_effects.remove_at(i)
			elif e["pattern"] == SPORE:
				ReactionObjects.check_spore_step(sim, caster, e)
			continue
		if e["pattern"] == REFLECT_STANCE:
			e["age"] = float(e["age"]) + sim.tick_delta
			if int(e["charges"]) < 1 or float(e["age"]) >= float(e["duration"]) or caster.form_id != e["form"] \
					or sim.is_incapacitated(caster) or sim.is_held_by_toss(caster.id):
				sim.ultimate_effects.remove_at(i)
			continue
		if e["pattern"] == TETHER:
			if ReactionObjects.tick_tether(sim, caster, e):
				sim.ultimate_effects.remove_at(i)
			continue
		if e.get("rescued", false):
			sim.ultimate_effects.remove_at(i)
			continue
		var breathing: bool = e["pattern"] == "breath"
		var locked: bool = breathing or e["pattern"] in ["shell_spin", "body_drop", "rebound_combo", "tail_wave"]
		if e["pattern"] in REGULAR_EFFECTS and ((locked and caster.state != "recovering") or sim.is_incapacitated(caster) or caster.form_id != e["form"] or sim.is_held_by_toss(caster.id)):
			if locked and caster.state == "recovering":
				caster.action_time_left = 0.0
				sim.set_unit_state(caster, "idle", caster.target_id)
			sim.ultimate_effects.remove_at(i)
			continue
		if _channels(e) and sim.is_incapacitated(caster):
			sim.emit_event("ultimate_pattern_interrupted", {"unit_id": caster.id, "move_id": e["move_id"], "pattern": e["pattern"]})
			sim.set_unit_state(caster, "idle", "")
			sim.ultimate_effects.remove_at(i)
			continue
		e["age"] = float(e["age"]) + sim.tick_delta
		if e["pattern"] == "sky_flight":
			_advance_sky_flight(sim, caster, e)
		if e["pattern"] in ["breath", "shell_spin", "orbiting_blades"]:
			e["origin"] = caster.position
			e["center"] = caster.position
		if e["pattern"] == "body_drop":
			var travel := smoothstep(0.22, 0.77, float(e["age"]))
			caster.position = Vector2(e["origin"]).lerp(e["center"], travel)
		elif e["pattern"] == "rebound_combo":
			var beat := mini(int(e["pulse"]), int(e["count"]) - 1)
			var phase := clampf((float(e["age"]) - beat * float(e["interval"])) / float(e["interval"]), 0.0, 1.0)
			var from: Vector2 = e["origin"] if beat == 0 else _rebound_point(sim, caster, e, beat - 1)
			caster.position = from.lerp(_rebound_point(sim, caster, e, beat), smoothstep(0.0, 1.0, phase))
		if e.has("track_angle"):
			var tuning: Dictionary = sim.config.attack_pattern(caster.form_id, e["move_id"]) if breathing else sim.config.move(e["move_id"])
			_turn_beam(sim, caster, e, tuning)
		if e["pattern"] == "toss":
			var grabbed = sim.units.get(e["grabbed_id"])
			if grabbed == null or not grabbed.is_targetable():
				sim.set_unit_state(caster, "idle", "")
				sim.ultimate_effects.remove_at(i)
				continue
			var progress := clampf(float(e["age"]) / float(e["duration"]), 0.0, 1.0)
			var approach: Vector2 = Vector2(e["center"]) - Vector2(e["direction"]) * (caster.radius + grabbed.radius + 3.0)
			caster.position = sim.arena.clamp_unit(Vector2(e["origin"]).lerp(approach, smoothstep(0.0, 0.34, progress)), caster.radius)
		if String(e["pattern"]) == "quake":
			var interval: float = float(e["interval"])
			var count := maxi(1, roundi(float(e["duration"]) / interval))
			var hop: int = clampi(int(floor((float(e["age"]) - 0.000001) / interval)), 0, count - 1)
			var phase: float = clampf((float(e["age"]) - float(hop) * interval) / interval, 0.0, 1.0)
			var eased: float = smoothstep(0.0, 0.82, phase)
			var origin: Vector2 = e["origin"]
			var destination: Vector2 = e["center"]
			var travel := (float(hop) + eased) / float(count)
			if bool(e.get("continuous_travel", false)):
				travel = clampf(float(e["age"]) / float(e["duration"]), 0.0, 1.0)
			caster.position = sim.arena.clamp_unit(origin.lerp(destination, travel), caster.radius)
		if e.has("charge_front"):
			_advance_signature_charge(sim, caster, e)
		if e.has("wave_front"):
			_advance_wave(sim, caster, e)
		while float(e["age"]) + 0.000001 >= float(e["next_pulse"]) and float(e["next_pulse"]) <= float(e["duration"]) + 0.000001:
			pulse(sim, caster, e)
			e["next_pulse"] = float(e["next_pulse"]) + float(e["interval"])
		if float(e["age"]) + 0.000001 >= float(e["duration"]):
			if (_channels(e) and caster.state == "channeling") or e["pattern"] == "sky_flight":
				sim.set_unit_state(caster, "idle", "")
			sim.ultimate_effects.remove_at(i)


static func sky_flight_active(sim, caster) -> bool:
	for effect: Dictionary in sim.ultimate_effects:
		if effect["pattern"] == "sky_flight" and effect["owner_id"] == caster.id:
			return true
	return false


static func _advance_sky_flight(sim, caster, effect: Dictionary) -> void:
	var move: Dictionary = sim.config.move(effect["move_id"])
	if sim.is_held_by_toss(caster.id) or sim.identity.is_displaced(caster) or not sim.identity.can_self_move(sim, caster):
		effect.erase("flight_aim")
		sim.set_unit_state(caster, "idle", caster.target_id)
		return
	var target = _nearest(sim, caster)
	var margin := Vector2.ONE * 138.0
	var focus: Vector2 = Vector2(target.position).clamp(margin, sim.arena.size - margin) if target != null else sim.arena.size * 0.5
	var offset: Vector2 = caster.position - focus
	var old_heading: Vector2 = effect["direction"]
	var radial := offset.normalized() if offset.length_squared() > 1.0 else old_heading.orthogonal()
	var turn_sign := 1.0 if caster.team == "A" else -1.0
	var preferred := (radial.orthogonal() * turn_sign + radial * clampf((113.0 - offset.length()) / 43.0, -1.9, 1.9)).normalized()
	var max_turn: float = 8.8 * sim.tick_delta
	var heading := old_heading.rotated(clampf(old_heading.angle_to(preferred), -max_turn, max_turn)).normalized()
	var speed: float = sim.effective_speed(caster) * float(move["flight_speed"])
	var next: Vector2 = sim.arena.clamp_unit(caster.position + heading * speed * sim.tick_delta, caster.radius, 17.0)
	caster.position = next
	caster.facing = heading
	effect["direction"] = heading
	sim.set_unit_state(caster, "seeking", target.id if target != null else "")
	if target != null and not effect.has("flight_aim") and float(effect["next_pulse"]) - float(effect["age"]) <= 0.19:
		effect["flight_aim"] = target.position


static func _fire_sky_flight(sim, caster, effect: Dictionary, move: Dictionary) -> void:
	if not effect.has("flight_aim"):
		return
	var aim: Vector2 = effect["flight_aim"]
	effect.erase("flight_aim")
	var heading: Vector2 = effect["direction"]
	var start: Vector2 = sim.arena.clamp_unit(caster.position + heading * caster.radius * 0.62, 0.0)
	var axis := start.direction_to(aim)
	if axis.is_zero_approx():
		axis = heading
	var segment := EffectGeometry.beam_segment(start, axis, float(move["flight_ray_range"]), float(move["flight_ray_width"]), sim.arena.size)
	var tip: Vector2 = start + axis * float(segment["length"])
	var half := float(move["flight_ray_width"]) * 0.5
	var hits: Array = []
	for enemy in sim.targetable_enemies(caster.side):
		var closest := Geometry2D.get_closest_point_to_segment(enemy.position, start, tip)
		if closest.distance_to(enemy.position) <= half + enemy.radius and sim.apply_hit(caster, enemy,
				effect["move_id"], true, -1, float(move["flight_pulse_scale"]), true, str(effect["cast_id"])) > 0:
			hits.append(enemy.id)
			sim.identity.on_signature_hit(sim, caster, enemy, effect["move_id"])
	sim.emit_event("sky_flight_ray", {"unit_id": caster.id, "side": caster.side, "move_id": effect["move_id"],
		"origin": start, "end": tip, "direction": axis, "width": move["flight_ray_width"], "hit_ids": hits,
		"caster_position": caster.position, "flight_heading": heading})
	sim._process_faints()


static func _advance_signature_charge(sim, caster, effect: Dictionary) -> void:
	var from: Vector2 = effect["charge_front"]
	var travel := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	var to: Vector2 = Vector2(effect["origin"]).lerp(effect["dash_destination"], travel)
	var flying := effect.has("flight_offset")
	if flying:
		to = sim.arena.clamp_unit(to + Vector2(effect["flight_offset"]) * sin(PI * travel), caster.radius)
	effect["charge_front"] = to
	caster.position = to
	if flying:
		if not from.is_equal_approx(to):
			caster.facing = from.direction_to(to)
		if travel < 1.0:
			return
		from = to
	elif from.is_equal_approx(to):
		return
	var width := float(effect["width"])
	var hit_ids: Array = []
	var contact := to
	var cast_hits: Array = effect["charge_hits"]
	var move_id := str(effect["move_id"])
	for target in sim.targetable_enemies(caster.side):
		var touch := to if flying else Geometry2D.get_closest_point_to_segment(target.position, from, to)
		if target.id in cast_hits or touch.distance_to(target.position) > width * 0.5 + target.radius:
			continue
		cast_hits.append(target.id)
		var amount: int = sim.apply_hit(caster, target, move_id, true, -1, 1.0, true, str(effect["cast_id"]))
		if amount > 0:
			hit_ids.append(target.id)
			contact = target.position
			sim.identity.on_signature_hit(sim, caster, target, move_id)
	for barrel in sim.barrels.duplicate():
		var touch := to if flying else Geometry2D.get_closest_point_to_segment(barrel["position"], from, to)
		if barrel["state"] == "landed" and barrel["id"] not in cast_hits and touch.distance_to(barrel["position"]) <= width * 0.5 + sim.barrel_radius():
			cast_hits.append(barrel["id"])
			sim.damage_barrel(barrel, sim.barrel_damage(caster, move_id), caster)
	sim._process_faints()
	if not hit_ids.is_empty():
		sim.emit_event("ultimate_pulse", {"pattern": "dash", "unit_id": caster.id, "side": caster.side,
			"move_id": move_id, "center": contact, "origin": from, "direction": effect["direction"],
			"radius": width * 0.5, "length": from.distance_to(to), "width": width,
			"line": not flying, "pulse": int(effect["pulse"]), "hit_ids": hit_ids})
		effect["pulse"] = int(effect["pulse"]) + 1


static func _advance_wave(sim, caster, effect: Dictionary) -> void:
	var move_id := str(effect["move_id"])
	var move: Dictionary = sim.config.move(move_id)
	var center: Vector2 = effect["center"]
	var front := float(effect["radius"]) * clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	var inner := maxf(float(effect["wave_front"]) - float(move["wave_depth"]), 0.0)
	effect["wave_front"] = front
	var hits: Array = effect["wave_hits"]
	if effect.has("wave_covers"):
		for barrel: Dictionary in sim.barrels:
			var point: Vector2 = barrel["position"]
			if barrel["state"] == "landed" and barrel["id"] not in hits and center.distance_to(point) - sim.barrel_radius() <= front \
					and center.distance_to(point) + sim.barrel_radius() >= inner:
				effect["wave_covers"].append({"center": point, "radius": sim.barrel_radius()})
				sim.emit_event("wave_split_at_barrel", {"move_id": move_id, "position": point, "direction": center.direction_to(point)})
	for target in sim.targetable_enemies(caster.side):
		var distance: float = target.position.distance_to(center)
		if target.id in hits or distance - target.radius > front or distance + target.radius < inner:
			continue
		hits.append(target.id)
		if EffectGeometry.wave_shadowed(center, target.position, effect.get("wave_covers", [])):
			sim.emit_event("wave_cover_saved", {"unit_id": target.id, "move_id": move_id, "position": target.position})
			continue
		if sim.apply_hit(caster, target, move_id, true, -1, 1.0, true, str(effect["cast_id"])) > 0:
			sim.identity.on_signature_hit(sim, caster, target, move_id)
			sim.emit_event("ultimate_pulse", {"pattern": "ring", "unit_id": caster.id, "side": caster.side,
				"move_id": move_id, "center": target.position, "origin": center, "radius": front,
				"direction": center.direction_to(target.position), "hit_ids": [target.id]})
	for barrel in sim.barrels.duplicate():
		var distance: float = Vector2(barrel["position"]).distance_to(center)
		if barrel["state"] == "landed" and barrel["id"] not in hits and distance - sim.barrel_radius() <= front and distance + sim.barrel_radius() >= inner:
			hits.append(barrel["id"])
			sim.damage_barrel(barrel, sim.barrel_damage(caster, move_id), caster)
	sim._process_faints()


static func start_regular_effect(sim, caster, move_id: String, profile: Dictionary) -> void:
	var duration := float(profile.get("duration", 0.0))
	var interval := float(profile["interval"])
	var kind: String = profile["kind"]
	var effect := {"pattern": kind, "owner_id": caster.id, "side": caster.side, "form": caster.form_id,
		"move_id": move_id, "origin": caster.position, "center": caster.position, "direction": caster.facing,
		"length": float(profile["reach"]) + caster.radius, "age": 0.0, "duration": duration, "interval": interval,
		"next_pulse": interval, "pulse": 0}
	if kind == "breath":
		effect.merge({"beam_target": caster.target_id, "track_angle": caster.facing.angle(),
			"length": float(profile["reach"]) - caster.radius * 0.34, "mouth_offset": caster.radius * 0.68,
			"half_angle": deg_to_rad(float(profile["arc"]) * 0.5)}, true)
	if kind == "tail_wave":
		effect["half_angle"] = deg_to_rad(float(profile["arc"]) * 0.5)
	if kind in ["body_drop", "rebound_combo", "copy_echo"]:
		var target = sim.units.get(caster.target_id)
		var aim: Vector2 = target.position if target != null else caster.position + caster.facing * float(profile["reach"])
		var distance: float = minf(caster.position.distance_to(aim), float(profile["reach"]) + caster.radius)
		effect["center"] = sim.arena.clamp_unit(caster.position + caster.position.direction_to(aim) * distance, caster.radius)
		effect["radius"] = float(profile.get("radius", 52.0))
	if kind == "rebound_combo":
		effect["count"] = sim.rng.randi_range(3, 5)
		effect["duration"] = float(effect["count"]) * interval
	if kind == "copy_echo":
		effect["echo_sprite"] = sim.random_copy_sprite(caster)
		effect["origin"] = sim.arena.clamp_unit(caster.position + caster.facing.orthogonal() * 22.0, caster.radius)
		var lead := {"shape": "circle", "origin": caster.position, "center": caster.position, "length": effect["length"], "radius": effect["length"]}
		sim.resolve_regular_pulse(caster, move_id, lead)
	if kind != "orbiting_blades":
		var recovery := float(effect["duration"])
		if kind in ["body_drop", "rebound_combo", "copy_echo", "tail_wave"]:
			recovery += float(sim.tick_delta)
		sim._begin_recovery(caster, recovery)

	sim.ultimate_effects.append(effect)
	sim.emit_event("regular_effect_started", {"unit_id": caster.id, "side": caster.side, "move_id": move_id, "pattern": kind})


static func _rebound_point(sim, caster, effect: Dictionary, beat: int) -> Vector2:
	var axis: Vector2 = effect["direction"]
	var sign_side := 1.0 if beat % 2 == 0 else -1.0
	return sim.arena.clamp_unit(Vector2(effect["center"]) + axis * sign_side * 24.0 + axis.orthogonal() * sign_side * 16.0, caster.radius)


static func _channels(effect: Dictionary) -> bool:
	return ["channel", "laser", "quake", "toss"].has(String(effect["pattern"])) or effect.has("dash_destination") or bool(effect.get("surround", false))


static func toss_for_unit(sim, uid: String) -> Dictionary:
	for e in sim.ultimate_effects:
		if e.get("pattern") == "toss" and not e.get("rescued", false) and uid in [e.get("grabbed_id"), e["owner_id"]]:
			return e
	return {}


static func try_rescue_toss(sim, attacker, caster) -> void:
	if attacker == null or not attacker.is_on_field():
		return
	var effect := toss_for_unit(sim, caster.id)
	if effect.is_empty() or effect["owner_id"] != caster.id or not sim.config.move(effect["move_id"]).get("ally_can_break_grab", false):
		return
	var freed = sim.units.get(effect["grabbed_id"])
	if freed == null or freed.id == attacker.id or not sim.same_team(freed.side, attacker.side):
		return
	effect["rescued"] = true
	if caster.state == "channeling":
		sim._begin_recovery(caster, 0.26)
	sim.emit_event("toss_rescued", {"unit_id": caster.id, "target_id": freed.id, "rescuer_id": attacker.id,
		"move_id": effect["move_id"], "position": freed.position, "direction": caster.facing})


static func _turn_beam(sim, caster, effect: Dictionary, tuning: Dictionary) -> void:
	effect["origin"] = caster.position
	if beam_guarded(effect):
		return
	var target = sim.units.get(effect["beam_target"])
	if target == null or not target.is_targetable():
		return
	var offset: Vector2 = target.position - caster.position
	if offset.length_squared() < 1.0:
		return
	var initial := float(effect["track_angle"])
	var sweep := deg_to_rad(float(tuning["beam_sweep_deg"]))
	var wanted := initial + clampf(angle_difference(initial, offset.angle()), -sweep, sweep)
	var previous := Vector2(effect["direction"]).angle()
	var step: float = deg_to_rad(float(tuning["beam_turn_deg"])) * sim.tick_delta
	var aim := Vector2.from_angle(previous + clampf(angle_difference(previous, wanted), -step, step))
	effect["direction"] = aim
	caster.facing = aim


static func pulse_damage_scale(move: Dictionary, effect: Dictionary, pulse_index: int, aura_damage_scale: float) -> float:
	var pattern := String(effect["pattern"])
	# Repeated pulses deal a reduced share of the move's power so that they do not outweigh a single-hit ultimate.
	var scale: float = (minf(0.9, 0.2 + float(effect.get("stored_damage", 0)) / 250.0) if pattern == "counter" else (0.65 if ["delayed", "orb"].has(pattern) else 0.25 if pattern == "quake" else 0.24))
	var periodic := aura_damage_scale > 0.0
	if periodic:
		scale = aura_damage_scale
	elif move.get("pulse_fx") in ["sky_bolt", "earth_heave", "sacred_feather", "psychic_lift", "prism_crush", "hammer_fist", "shadow_implode"]:
		scale = 1.0
	elif move.get("pulse_fx") == "voice_pressure":
		scale = 0.35
	elif move.get("pulse_fx") == "water_whirlpool":
		scale = 0.40
	elif move.get("pulse_fx") == "rage_rebound":
		scale = minf(1.0, 0.45 + float(effect["stored_damage"]) / 90.0)
	elif bool(effect.get("eruption", false)):
		scale = 0.68 if pulse_index == 0 else 0.43
	elif move.get("pulse_fx") == "venom_splash":
		scale = 0.95
	if float(move.get("beam_burst_seconds", 0.0)) > 0.0:
		scale += 0.45 / clampi(int(move.get("pulse_count", 4)), 1, 5)
	var scales: Variant = move.get("pulse_damage_scales", [])
	if scales is Array and pulse_index < scales.size():
		scale = clampf(float(scales[pulse_index]), 0.0, 1.0)
	return scale


static func pulse(sim, caster, e: Dictionary) -> void:
	var pattern: String = String(e["pattern"])
	var move: Dictionary = sim.config.move(String(e["move_id"]))
	var pulse_index: int = int(e["pulse"])
	e["pulse"] = pulse_index + 1
	if pattern in ["body_drop", "rebound_combo", "copy_echo"]:
		var center: Vector2 = caster.position if pattern != "copy_echo" else e["center"]
		var radius := float(e["radius"])
		var shape := {"shape": "circle", "origin": caster.position if pattern != "copy_echo" else e["origin"],
			"center": center, "direction": e["direction"], "length": radius, "radius": radius, "beat": pulse_index, "finisher": pulse_index == int(e.get("count", 2)) - 1}
		sim.resolve_regular_pulse(caster, e["move_id"], shape)
		return
	if pattern == "tail_wave":
		sim.resolve_regular_pulse(caster, e["move_id"], {"shape": "cone", "origin": e["origin"], "center": e["origin"],
			"direction": e["direction"], "length": e["length"], "radius": e["length"], "half_angle": e["half_angle"]})
		return
	if pattern == "breath":
		sim.resolve_regular_pulse(caster, e["move_id"], breath_geometry(e, sim.arena.size))
		return
	if pattern in ["shell_spin", "orbiting_blades"]:
		sim.resolve_regular_pulse(caster, e["move_id"], {"shape": "circle", "center": caster.position,
			"origin": caster.position, "length": e["length"], "radius": e["length"]})
		return
	if pattern == "clones" and float(move.get("rapid_attack_seconds", 0.0)) > 0.0:
		return
	var center: Vector2 = e["center"]
	if pattern == "sky_flight":
		_fire_sky_flight(sim, caster, e, move)
		return
	if pattern == "toss":
		var grabbed = sim.units.get(e["grabbed_id"])
		var hits: Array = []
		if grabbed != null and grabbed.is_targetable() \
				and sim.apply_hit(caster, grabbed, String(e["move_id"]), true, -1, 1.0, true, String(e["cast_id"])) > 0:
			hits.append(grabbed.id)
			sim.identity.on_signature_hit(sim, caster, grabbed, String(e["move_id"]))
		sim.emit_event("ultimate_pulse", {"pattern": pattern, "unit_id": caster.id, "side": caster.side,
			"move_id": e["move_id"], "center": center, "origin": caster.position,
			"direction": e["direction"], "radius": 50.0, "hit_ids": hits})
		sim._process_faints()
		return
	var radius: float = float(e["radius"])
	var band := 0.0
	var guarded := beam_guarded(e)
	var direction: Vector2 = e["direction"]
	var line := false
	var damage := true
	var aura_damage_scale := 0.0
	var funnels := PackedVector2Array()
	var stars := PackedVector2Array()
	var star_radius := float(move.get("wish_star_radius", 0.0))
	var healed_ids: Array[String] = []
	var funnel_radius := float(move.get("funnel_radius", 0.0))
	match pattern:
		"healing":
			center = caster.position
			if move.has("wind_funnels"):
				funnels = wind_funnel_sites(center, radius, move, float(e["age"]))
			aura_damage_scale = clampf(float(move.get("pulse_damage_scale", 0.0)), 0.0, 1.0)
			damage = aura_damage_scale > 0.0
			var pct := clampf(float(move.get("pulse_heal_pct", 0.0)), 0.0, 0.05)
			for ally in sim.allied_on_field_units(caster.side):
				if ally.state != "entering" and ally.position.distance_to(center) <= radius:
					var recovered: int = sim.heal_unit(ally, roundi(float(ally.max_hp) * pct), caster.id, String(e["move_id"]), true)
					if recovered > 0 and not funnels.is_empty():
						healed_ids.append(ally.id)
					if move.get("pulse_fx") == "sunlight" and pulse_index == 0 and (not ally.has_shield() or ally.shield_reduction < 0.25):
						sim.apply_shield(ally, 1.6, 0.25)
		"counter":
			center = caster.position
			radius = 88.0
			if int(e.get("stored_damage", 0)) <= 0:
				damage = false
		"channel", "laser":
			line = true
			center = caster.position
		"orbit":
			# Four charges around the caster fire one after another in straight lines, each aimed at the moment of launch.
			var target = _nearest(sim, caster)
			var aim: Vector2 = target.position if target != null else caster.position + caster.facing * 120.0
			sim._launch_projectile(caster, aim, Vector2.ZERO, "", String(e["move_id"]), move, 0.0, 0.24, 0.0, String(e.get("cast_id", "")))
			center = caster.position
			damage = false
		"dash", "ricochet":
			var to: Vector2 = e.get("dash_destination", e["center"]) if pattern == "dash" else Vector2(sim.arena.size.x * (0.82 if pulse_index % 2 == 0 else 0.18), sim.arena.size.y * (0.25 if pulse_index % 2 == 0 else 0.75))
			var start: Vector2 = caster.position
			caster.position = sim.arena.clamp_unit(to, caster.radius)
			center = start.lerp(caster.position, 0.5)
			line = true
			direction = (caster.position - start).normalized()
			e["length"] = start.distance_to(caster.position)
			e["origin"] = start
		"slam":
			center = Vector2(e["center"].x, sim.arena.size.y * (0.2 if pulse_index % 2 == 0 else 0.8))
			caster.position = sim.arena.clamp_unit(center, caster.radius)
			radius = 80.0
		"quake":
			center = caster.position
			radius = clampf(float(move.get("pulse_radius", 100.0)), 32.0, 120.0)
		"delayed", "orb":
			if move.has("pulse_radius_growth"):
				radius = delayed_pulse_radius(move, radius, pulse_index)
			elif not move.has("pulse_damage_scales") and not move.get("pulse_fx") in ["earth_heave", "sacred_feather", "psychic_lift", "prism_crush", "hammer_fist", "icicle_fall", "tandem_fists", "shadow_implode"]:
				radius = 105.0 if pattern == "delayed" else 125.0
			if move.get("pulse_fx") == "tandem_fists" and pulse_index == 0:
				center += direction.orthogonal() * 12.0 - direction * 12.0
				radius *= 0.76
			if star_radius > 0.0 and pulse_index == 0:
				stars = wish_star_sites(center, radius, star_radius)
			var ally_heal := clampf(float(move.get("pulse_ally_heal_pct", 0.0)), 0.0, 0.1)
			if ally_heal > 0.0:
				for ally in sim.allied_on_field_units(caster.side):
					if ally.state == "entering":
						continue
					var inside: bool = ally.position.distance_to(center) <= radius if stars.is_empty() \
						else EffectGeometry.inside_sites(stars, ally.position, star_radius)
					if inside:
						sim.heal_unit(ally, roundi(float(ally.max_hp) * ally_heal), caster.id, String(e["move_id"]))
		"aura":
			center = caster.position
			radius = 82.0
		"storm":
			if bool(e.get("eruption", false)):
				center = eruption_site(e, pulse_index, sim.arena.size)
				radius = eruption_radius(pulse_index)
			elif move.get("pulse_fx") != "water_whirlpool":
				radius = 120.0
		"spikes":
			if bool(move.get("lane_strikes", false)):
				center = lane_strike_center(e["origin"], direction, float(e["length"]), pulse_index, lane_strike_count(move))
				radius = lane_strike_radius(float(e["width"]))
			else:
				center = e["center"] + direction * (float(pulse_index) - 2.0) * 35.0
				radius = 36.0
		"ring":
			band = clampf(float(move.get("pulse_band_width", 0.0)), 0.0, 54.0)
			if band <= 0.0:
				center = caster.position
			radius = ring_pulse_radius(pulse_index, band)
			if move.get("pulse_fx") == "voice_pressure":
				radius = float(e["radius"]) * (0.58 + 0.21 * pulse_index)
		"clones":
			if not bool(e.get("surround", false)):
				center = caster.position + Vector2.RIGHT.rotated(TAU * float(pulse_index) / 5.0) * 76.0
				radius = 55.0
	var cast_length := float(e.get("guard_length", e["length"])) if guarded else float(e["length"])
	var sweep := beam_geometry(e) if e.has("track_angle") else {}
	var paths: Array[Dictionary] = []
	if not sweep.is_empty():
		direction = sweep["direction"]
		cast_length = sweep["length"]
		paths = beam_paths(sweep, move, sim.arena.size)
		e["last_beam_pulse"] = e["age"]
	var hit_ids: Array = []
	if move.get("compression", false) and pulse_index == 0:
		for shot: Dictionary in sim.projectiles:
			if shot["ended"] or int(shot.get("weight", 1)) != 1 or sim.same_team(caster.side, shot["side"]) \
					or not String(shot.get("signature_cast_id", "")).is_empty() or Vector2(shot["position"]).distance_to(center) > radius:
				continue
			var away := center.direction_to(shot["position"])
			if not away.is_zero_approx():
				sim.bend_light_shot(shot, away, "compression_shot_bent", e["move_id"], caster.side)
	if damage:
		var signature_hit_on_pulse: bool = base_damage_scale(move) <= 0.0
		var periodic := aura_damage_scale > 0.0
		var scale := pulse_damage_scale(move, e, pulse_index, aura_damage_scale)
		for target in sim.enemy_on_field_units(caster.side):
			if not target.is_targetable():
				continue
			var distance: float = target.position.distance_to(center)
			var hit: bool = distance <= radius + target.radius
			if not funnels.is_empty():
				hit = EffectGeometry.inside_sites(funnels, target.position, funnel_radius + target.radius)
			if not stars.is_empty():
				hit = EffectGeometry.inside_sites(stars, target.position, star_radius + target.radius)
			if band > 0.0 and distance + target.radius < radius - band:
				hit = false
			if line:
				var start: Vector2 = e["origin"] if ["dash", "ricochet"].has(pattern) else caster.position
				var end: Vector2 = start + direction * cast_length
				var d := end - start
				var projected := clampf((target.position - start).dot(d) / maxf(1.0, d.length_squared()), 0.0, 1.0)
				hit = target.position.distance_to(start + d * projected) <= float(e["width"]) * 0.5 + target.radius
				if not sweep.is_empty():
					hit = beams_reach(sim, paths, target.position, target.radius)
			if hit:
				var amt: int = sim.apply_hit(caster, target, String(e["move_id"]), true, -1, scale, not periodic,
					String(e.get("cast_id", "")), Vector2.ZERO, periodic)
				if not periodic or amt > 0:
					hit_ids.append(target.id)
				# Ultimates whose warning deals no damage (Earthquake) count their landing pulse as the signature hit and fire
				# signature_hit here. For the others signature_moves.resolve_signature already did.
				if amt > 0 and signature_hit_on_pulse:
					sim.identity.on_signature_hit(sim, caster, target, String(e["move_id"]))
				if amt > 0 and move.get("compression", false) and pulse_index == 1:
					var inward: Vector2 = target.position.direction_to(center)
					var pull := minf(float(move["pulse_pull"]), target.position.distance_to(center))
					sim.identity.push(sim, target, caster, inward, pull, 0.23, "compression_pull")
					sim.emit_event("compression_pull", {"move_id": e["move_id"], "position": target.position, "direction": inward})
				if amt > 0 and pattern == "storm" and not bool(e.get("eruption", false)):
					var pull := clampf(float(move.get("pulse_pull", 0.0)), 0.0, 18.0)
					var inward: Vector2 = center - target.position
					if pull > 0.0 and inward.length_squared() > 36.0 * 36.0:
						sim.identity.push(sim, target, caster, inward.normalized(), pull, 0.15, "whirlpool")
					# A storm may be water, wind or ice; only ice can freeze.
					if pulse_index == 2 and String(move.get("type", "")) == "ice":
						sim.apply_status(target, "freeze", 0.45, caster.id, String(e["move_id"]))
					elif pulse_index <= 2:
						sim.apply_status(target, "slow", 1.2, caster.id, String(e["move_id"]))
		for barrel in sim.barrels.duplicate():
			var distance: float = barrel["position"].distance_to(center)
			var inside: bool = distance <= radius + sim.barrel_radius()
			if not funnels.is_empty():
				inside = EffectGeometry.inside_sites(funnels, barrel["position"], funnel_radius + sim.barrel_radius())
			if not stars.is_empty():
				inside = EffectGeometry.inside_sites(stars, barrel["position"], star_radius + sim.barrel_radius())
			if not sweep.is_empty():
				inside = beams_reach(sim, paths, barrel["position"], sim.barrel_radius())
			elif guarded:
				var start: Vector2 = caster.position
				var touch := Geometry2D.get_closest_point_to_segment(barrel["position"], start, start + direction * cast_length)
				inside = touch.distance_to(barrel["position"]) <= float(e["width"]) * 0.5 + sim.barrel_radius()
			if String(barrel.get("state", "")) == "landed" and inside \
					and (band <= 0.0 or distance + sim.barrel_radius() >= radius - band):
				sim.damage_barrel(barrel, maxi(1, int(round(float(sim.barrel_damage(caster, String(e["move_id"]))) * 0.35))), caster)
		sim._process_faints()
	var event := {"pattern": pattern, "unit_id": caster.id, "side": caster.side, "move_id": e["move_id"],
		"center": center, "origin": e["origin"] if ["dash", "ricochet"].has(pattern) else caster.position,
		"form": caster.form_id,
		"radius": radius, "direction": direction, "length": cast_length, "width": e["width"], "line": line,
		"pulse": pulse_index, "hit_ids": hit_ids}
	if not funnels.is_empty():
		event.merge({"funnel_centers": funnels, "funnel_radius": funnel_radius, "healed_ids": healed_ids})
	if not stars.is_empty():
		event.merge({"star_sites": stars, "star_radius": star_radius})
	sim.emit_event("ultimate_pulse", event)


static func _nearest(sim, caster):
	var best = null
	var dist := INF
	for target in sim.enemy_on_field_units(caster.side):
		if target.is_targetable():
			var d: float = caster.position.distance_squared_to(target.position)
			if d < dist:
				dist = d
				best = target
	return best


static func intercept_clone(sim, target, move_id: String, move: Dictionary) -> bool:
	if String(move.get("kind", "")) == "signature":
		return false
	for e in sim.ultimate_effects:
		if String(e["pattern"]) == "clones" and String(e["owner_id"]) == target.id and int(e.get("charges", 0)) > 0:
			if sim.rng.randf() < 0.35:
				e["charges"] = int(e["charges"]) - 1
				sim.emit_event("clone_intercept", {"unit_id": target.id, "side": target.side, "move_id": move_id, "charges": e["charges"]})
				return true
	return false


static func chain_hit(sim, attacker, first_target, move_id: String) -> void:
	if not attacker.has_type("electric") or MoveFields.field_at(sim, attacker) != "electric" or String(sim.config.move(move_id).get("type", "")) != "electric":
		return
	var other = null
	var dist := 110.0 * 110.0
	for target in sim.enemy_on_field_units(attacker.side):
		if target.id == first_target.id or not target.is_targetable():
			continue
		var d: float = first_target.position.distance_squared_to(target.position)
		if d < dist:
			dist = d
			other = target
	if other != null:
		sim.apply_hit(attacker, other, move_id, true, -1, 0.22, false)
		sim.emit_event("field_chain", {"from": first_target.position, "to": other.position, "move_id": move_id})


static func record_damage(sim, target, amount: int) -> void:
	for e in sim.ultimate_effects:
		if String(e["pattern"]) == "counter" and String(e["owner_id"]) == target.id:
			e["stored_damage"] = mini(200, int(e.get("stored_damage", 0)) + amount)


static func restore_effects(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for item in raw:
			if item is Dictionary and (item.get("pattern") in REGULAR_EFFECTS or item.get("pattern") in ReactionObjects.REACTION_EFFECTS or PATTERNS.has(String(item.get("pattern", "")))):
				var e: Dictionary = item.duplicate()
				for key in ["center", "direction", "origin", "flight_aim"]:
					if e.has(key):
						e[key] = EffectGeometry.vec(e[key])
				if e.has("charge_front"):
					e["charge_front"] = EffectGeometry.vec(e["charge_front"])
				if e.has("dash_destination"):
					e["dash_destination"] = EffectGeometry.vec(e["dash_destination"])
				if e.has("clash_point"):
					e["clash_point"] = EffectGeometry.vec(e["clash_point"])
				if e.has("wave_covers"):
					var covers: Array = e["wave_covers"].duplicate(true)
					for cover: Dictionary in covers:
						cover["center"] = EffectGeometry.vec(cover["center"])
					e["wave_covers"] = covers
				out.append(e)
	return out


# ---------------------------------------------------------------- shapes and fields, for the views, tools and tests

static func ring_pulse_radius(pulse_index: int, band: float = 0.0) -> float:
	return EffectGeometry.ring_pulse_radius(pulse_index, band)


static func lane_strike_count(move: Dictionary) -> int:
	return EffectGeometry.lane_strike_count(move)


static func lane_strike_center(origin: Vector2, direction: Vector2, length: float, index: int, count: int) -> Vector2:
	return EffectGeometry.lane_strike_center(origin, direction, length, index, count)


static func lane_strike_radius(width: float) -> float:
	return EffectGeometry.lane_strike_radius(width)


static func breath_geometry(effect: Dictionary, bounds: Vector2) -> Dictionary:
	return EffectGeometry.breath_geometry(effect, bounds)


static func beam_guarded(effect: Dictionary) -> bool:
	return EffectGeometry.beam_guarded(effect)


static func spore_sites(center: Vector2, direction: Vector2, bounds: Vector2) -> PackedVector2Array:
	return EffectGeometry.spore_sites(center, direction, bounds)


static func tether_point(from: Vector2, to: Vector2, effect: Dictionary, t: float) -> Vector2:
	return EffectGeometry.tether_point(from, to, effect, t)


static func beam_geometry(effect: Dictionary) -> Dictionary:
	return EffectGeometry.beam_geometry(effect)


static func beam_visible(effect: Dictionary, move: Dictionary) -> bool:
	return EffectGeometry.beam_visible(effect, move)


static func beam_paths(lane: Dictionary, move: Dictionary, arena_size: Vector2) -> Array[Dictionary]:
	return EffectGeometry.beam_paths(lane, move, arena_size)


static func beams_reach(sim, paths: Array[Dictionary], target_pos: Vector2, radius: float) -> bool:
	return EffectGeometry.beams_reach(sim, paths, target_pos, radius)


static func eruption_radius(index: int) -> float:
	return EffectGeometry.eruption_radius(index)


static func eruption_site(effect: Dictionary, index: int, bounds: Vector2) -> Vector2:
	return EffectGeometry.eruption_site(effect, index, bounds)


static func wish_star_sites(center: Vector2, radius: float, star_radius: float) -> PackedVector2Array:
	return EffectGeometry.wish_star_sites(center, radius, star_radius)


static func wind_funnel_sites(center: Vector2, radius: float, move: Dictionary, age: float) -> PackedVector2Array:
	return EffectGeometry.wind_funnel_sites(center, radius, move, age)


static func delayed_pulse_radius(move: Dictionary, radius: float, index: int) -> float:
	return EffectGeometry.delayed_pulse_radius(move, radius, index)


static func add_field(sim, kind: String, caster, center: Vector2, radius: float, duration: float, move_id: String = "", follow_id: String = "", cast_id: String = "") -> void:
	MoveFields.add_field(sim, kind, caster, center, radius, duration, move_id, follow_id, cast_id)


static func speed_mult(sim, unit) -> float:
	return MoveFields.speed_mult(sim, unit)
