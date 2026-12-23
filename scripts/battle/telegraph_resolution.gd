extends RefCounted

# Counts down warned areas and resolves them, including delayed areas of regular moves and beams that clash or are guarded.
const MoveResolution := preload("res://scripts/battle/move_resolution.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const MeleeClash := preload("res://scripts/battle/melee_clash.gd")

const TIME_EPSILON := 0.000001


# Queues a regular move's delayed area. The area is fixed now and resolved when the warning runs out.
static func queue_attack_pattern(sim, u, move_id: String, shape: Dictionary, profile: Dictionary, delay: float) -> void:
	var tele := shape.duplicate()
	tele.merge({"id": "tel_%d" % sim._next_telegraph_id, "unit_id": u.id, "side": u.side, "move_id": move_id,
		"form": u.form_id, "pattern": profile["kind"], "partner": u.is_partner,
		"time_left": delay, "windup": delay})
	sim._next_telegraph_id += 1
	sim.telegraphs.append(tele)
	sim._emit("attack_pattern_warning", tele.duplicate())


static func update_telegraphs(sim) -> void:
	if sim.telegraphs.is_empty():
		return
	var due: Array = []
	var keep: Array = []
	for t in sim.telegraphs:
		var left: float = float(t["time_left"]) - sim.tick_delta
		t["time_left"] = left if left > TIME_EPSILON else 0.0
		if left <= TIME_EPSILON:
			due.append(t)
		else:
			keep.append(t)
	sim.telegraphs = keep
	for t in due:
		if sim.is_over:
			return
		if t.get("spent", false):
			continue
		if t.get("pattern") == "beam" or is_guardable_beam(sim, t):
			_try_beam_clash(sim, t, due)
		if not t.get("spent", false):
			_release_telegraph(sim, t)


static func is_guardable_beam(sim, tele: Dictionary) -> bool:
	return not tele.has("pattern") and tele.get("shape") == "line" and bool(sim.config.move(tele["move_id"]).get("beam_guardable", false))


static func _release_telegraph(sim, tele: Dictionary) -> void:
	if tele.has("pattern"):
		_resolve_attack_pattern(sim, tele)
	else:
		sim._resolve_signature(tele)


static func _resolve_attack_pattern(sim, tele: Dictionary) -> void:
	var caster = sim.units.get(String(tele["unit_id"]))
	if caster == null:
		return
	var kind: String = tele["pattern"]
	if kind != "bomb" and (not caster.is_on_field() or sim.is_incapacitated(caster) or caster.form_id != tele["form"]):
		return
	if kind == "combo" and caster.position.distance_to(tele["origin"]) > 18.0:
		return
	if tele.has("clash_id"):
		sim._emit("attack_pattern_resolved", tele.duplicate())
		return
	var profile: Dictionary = sim.config.attack_pattern(String(tele["form"]), String(tele["move_id"]))
	if tele.get("dash_trail", false):
		profile = {"kind": "thrust", "scale": float(profile["trail"]["scale"])}
	if not profile.is_empty():
		if kind == "beam":
			report_beam_dodges(sim, tele)
		AttackPatterns.strike(sim, caster, String(tele["move_id"]), profile, tele, int(bool(tele.get("partner", false))))


static func resolve_regular_pulse(sim, caster, move_id: String, shape: Dictionary) -> void:
	var profile: Dictionary = sim.config.attack_pattern(caster.form_id, move_id)
	if not profile.is_empty() and float(shape["length"]) > 0.0:
		AttackPatterns.strike(sim, caster, move_id, profile, shape)


static func report_beam_dodges(sim, lane: Dictionary) -> void:
	for target in sim.enemy_on_field_units(String(lane["side"])):
		if target.is_targetable():
			sim._unit_ai.note_beam_passed(sim, target, lane)


static func _beam_caster(sim, tele: Dictionary):
	var caster = sim.units.get(String(tele["unit_id"]))
	if caster == null or not caster.is_on_field() or sim.is_incapacitated(caster) or sim.is_clashing(caster.id):
		return null
	if tele.has("form") and caster.form_id != tele["form"]:
		return null
	if not tele.has("pattern") and caster.state != "channeling":
		return null
	return caster


static func _try_beam_clash(sim, first: Dictionary, due: Array) -> void:
	var caster = _beam_caster(sim, first)
	if caster == null:
		return
	var first_ultimate := not first.has("pattern")
	var adventure_clash: bool = not sim.config.section("adventure_ultimates").is_empty()
	for second in due + sim.telegraphs:
		var second_basic: bool = second.get("pattern") == "beam"
		if (not second_basic and ((first_ultimate and not adventure_clash) or not is_guardable_beam(sim, second))) \
				or second.get("spent", false) or sim.same_team(first["side"], second["side"]):
			continue
		if float(second["time_left"]) > AttackPatterns.BEAM_CLASH_WINDOW + TIME_EPSILON:
			continue
		var rival = _beam_caster(sim, second)
		if rival == null:
			continue
		var contact := AttackPatterns.beam_contact(first, second)
		if contact.x < 0.0 or contact.y < 0.0:
			continue
		_mark_beam_clash(sim, first, second, caster, rival, contact, first_ultimate or not second_basic)
		if first_ultimate:
			first["channel_length"] = first["length"]
		if not second_basic:
			second["channel_length"] = second["length"]
		first["length"] = contact.x
		second["length"] = contact.y
		first["spent"] = true
		second["spent"] = true
		sim.telegraphs.erase(second)
		_release_telegraph(sim, first)
		_release_telegraph(sim, second)
		return
	if not first_ultimate or adventure_clash:
		_try_guard_active_beam(sim, first, caster)


static func _try_guard_active_beam(sim, beam: Dictionary, caster) -> void:
	for effect in sim.ultimate_effects:
		if not bool(sim.config.move(effect["move_id"]).get("beam_guardable", false)) or sim.same_team(beam["side"], effect["side"]):
			continue
		var rival = sim.units.get(String(effect["owner_id"]))
		if rival == null or not rival.is_on_field() or rival.state != "channeling" or sim.is_incapacitated(rival):
			continue
		if UltimatePatterns.beam_guarded(effect) or sim.is_clashing(rival.id):
			continue
		var geometry: Dictionary = UltimatePatterns.beam_geometry(effect) if effect.has("track_angle") else effect
		var contact := AttackPatterns.beam_contact(beam, geometry)
		if contact.x < 0.0 or contact.y < 0.0:
			continue
		_mark_beam_clash(sim, beam, effect, caster, rival, contact, true)
		if not beam.has("pattern"):
			beam["channel_length"] = beam["length"]
		beam["length"] = contact.x
		effect["guard_length"] = contact.y
		effect["guard_until"] = float(effect["age"]) + float(beam["clash_hold"])
		return


static func _mark_beam_clash(sim, first: Dictionary, second: Dictionary, caster, rival, contact: Vector2, ultimate: bool) -> void:
	var point_a: Vector2 = first["origin"] + first["direction"] * contact.x
	var point_b: Vector2 = second["origin"] + second["direction"] * contact.y
	var point := (point_a + point_b) * 0.5
	var hold := AttackPatterns.BEAM_CLASH_HOLD
	var tuning: Dictionary = sim.config.section("adventure_ultimates")
	var gap: float = caster.position.distance_to(rival.position)
	var spread := float(tuning.get("beam_clash_gap", 0.0)) - gap
	var retreat := spread > 1.0 and gap > 1.0
	if retreat:
		hold = float(tuning.get("beam_clash_hold", hold))
	var recoil_seconds := hold * 0.72
	hold += AttackPatterns.BEAM_CLASH_EXTRA_SECONDS
	for unit in [caster, rival]:
		if unit.state != "channeling" and unit.current_move_id.is_empty():
			MoveResolution.begin_recovery(sim, unit, maxf(hold, unit.action_time_left))
	var event := {"move_id": first["move_id"], "reply_move_id": second["move_id"],
		"position": point, "direction": first["direction"], "hold": hold, "ultimate": ultimate,
		"caster_id": caster.id, "reply_id": rival.id, "unit_id": caster.id, "target_id": rival.id, "side": caster.side,
		"clash_id": "beam:" + String(first["id"]), "caster_position": caster.position, "reply_position": rival.position}
	event["strike_scales"] = [MeleeClash.clash_strike_scale(sim, caster, String(first["move_id"]), 0),
		MeleeClash.clash_strike_scale(sim, rival, String(second["move_id"]), int(second.get("pulse", 0)))]
	if retreat:
		var axis: Vector2 = caster.position.direction_to(rival.position)
		var room_a := _beam_retreat_room(sim, caster, -axis)
		var room_b := _beam_retreat_room(sim, rival, axis)
		var a := minf(room_a, maxf(spread * 0.5, spread - room_b))
		var b := minf(room_b, spread - a)
		sim.identity.push(sim, caster, rival, -axis, a, recoil_seconds, "beam_recoil")
		sim.identity.push(sim, rival, caster, axis, b, recoil_seconds, "beam_recoil")
		event["caster_position"] = caster.position - axis * a
		event["reply_position"] = rival.position + axis * b
	MeleeClash.start_battle_clash(sim, event, "beam")
	for lane in [first, second]:
		lane["clash_point"] = point
		lane["clash_hold"] = hold
		lane["clash_retreat"] = true
		lane["clash_id"] = event["clash_id"]


static func _beam_retreat_room(sim, unit, direction: Vector2) -> float:
	var pos: Vector2 = unit.position
	var radius: float = unit.radius
	var limits: Vector2 = sim.arena.size - Vector2.ONE * radius
	var x := INF if absf(direction.x) < TIME_EPSILON else ((limits.x if direction.x > 0.0 else radius) - pos.x) / direction.x
	var y := INF if absf(direction.y) < TIME_EPSILON else ((limits.y if direction.y > 0.0 else radius) - pos.y) / direction.y
	return maxf(0.0, minf(x, y))
