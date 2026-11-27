extends SceneTree

const Training := preload("res://scripts/app/training_session.gd")
const Config := preload("res://scripts/battle/battle_config.gd")
const Interactions := preload("res://tools/move_gallery/hoenn_interactions.gd")
const Arena := preload("res://scripts/view/arena_view.gd")
const Sprites := preload("res://scripts/view/sprite_library.gd")
const Attacks := preload("res://scripts/battle/attack_patterns.gd")
const UnitAI := preload("res://scripts/battle/unit_ai.gd")
const Followups := preload("res://scripts/battle/move_followups.gd")
const Ultimate := preload("res://scripts/battle/ultimate_patterns.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const FRAME := Vector2i(440, 530)
const FRAME_STRIDE := 2
const INCOMING_SHOT := "johto_celebi_ancient_power"

var output: String

var training: Training
var view
var layers: Array
var sim
var caster
var target
var rows: Array = []
var failed: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].is_absolute_path():
		push_error("Pass an absolute output directory after --")
		quit(1)
		return
	output = args[0]
	var preview := Array(args.slice(1))
	var training_preview: bool = "--training-preview" in preview
	preview.erase("--training-preview")
	var interactions_only := "--hoenn-interactions" in preview
	preview.erase("--hoenn-interactions")
	var move_filter := PackedStringArray()
	for arg: String in preview.duplicate():
		if arg.begins_with("--moves="):
			move_filter = arg.trim_prefix("--moves=").split(",", false)
			preview.erase(arg)
	var regular_only := "--regular" in preview
	var ultimates_only := "--ultimates" in preview
	if regular_only and ultimates_only:
		push_error("Use either --regular or --ultimates")
		quit(1)
		return
	preview.erase("--regular")
	preview.erase("--ultimates")
	if training_preview and preview.is_empty():
		push_error("List the final forms to include in the training preview")
		quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		push_error("Cannot create output directory " + output)
		quit(1)
		return
	root.size = FRAME
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	Loc.set_locale("zh_CN")
	training = Training.new(Config.load_default())
	training.fixed_seed = 212
	training.start()
	var sprites := Sprites.new()
	view = Arena.new()
	root.add_child(view)
	var bg := ColorRect.new()
	bg.color = Color("111e21")
	bg.size = Vector2(FRAME)
	bg.z_index = -100
	root.add_child(bg)
	for entry in training.content.forms:
		var id := String(entry["id"])
		if int(entry["stage"]) != int(entry["max_stage"]) or not training.can_select_form(id) \
				or (not training_preview and not training.content.adventure_allows(training.content.family_of(id))) \
				or (not preview.is_empty() and id not in preview):
			continue
		training.set_fighter("player", id)
		var unit = training.sim.get_active_unit("player")
		if interactions_only:
			var demo: Dictionary = Interactions.MOVES.get(id, {})
			if not demo.is_empty() and (move_filter.is_empty() or demo["move"] in move_filter):
				for scenario in ["", "counter"]:
					await _record(entry, sprites, demo["move"], demo["kind"], demo["slot"], scenario, true)
			continue
		if not regular_only and (move_filter.is_empty() or unit.signature_move_id in move_filter):
			await _record(entry, sprites, unit.signature_move_id, "ultimate", -1)
		if not ultimates_only:
			var basic_found := false
			for slot in unit.move_ids.size():
				var mid: String = unit.move_ids[slot]
				var damaging := float(training.config.move(mid).get("power", 0.0)) > 0.0
				var kind := "skill"
				if not basic_found and damaging:
					kind = "basic"
					basic_found = true
				elif slot == 2 and mid.begins_with("adventure_"):
					kind = "adventure"
				if move_filter.is_empty() or mid in move_filter:
					await _record(entry, sprites, mid, kind, slot)
	for id in preview:
		if not rows.any(func(row: Dictionary) -> bool: return row["id"] == id):
			failed.append("form not captured: " + String(id))
	var file := FileAccess.open(output.path_join("render-manifest.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"rows": rows, "failed": failed}, "\t"))
	file.close()
	print("Captured ", rows.size(), " cases; failed: ", failed)
	training.dispose()
	quit(0 if failed.is_empty() and not rows.is_empty() else 1)


func _record(entry: Dictionary, sprites, mid: String, kind: String, slot: int, scenario := "", interaction := false) -> void:
	var row := await _capture(entry, sprites, mid, kind, slot, scenario, interaction)
	if row.is_empty():
		failed.append("%s/%s/%s" % [entry["id"], mid, scenario])
	else:
		rows.append(row)
		print("%03d %s %s [%s] %d images %s" % [row["dex"], row["id"], row["move"], row["pattern"], row["frames"], row["events"]])


func _capture(entry: Dictionary, sprites, mid: String, kind: String, slot: int, scenario: String, interaction: bool) -> Dictionary:
	var id := String(entry["id"])
	var ultimate := kind == "ultimate"
	var move: Dictionary = training.config.move(mid)
	if mid.is_empty() or move.is_empty():
		return {}
	var reactive := "" if interaction else _reaction(move)
	var demo = Interactions.new(mid, scenario) if interaction else null
	var normal_opponent := "celebi" if reactive != "" else ("blastoise" if id == "lapras" else "lapras")
	training.set_fighter("opponent", demo.opponent_form() if demo != null else normal_opponent)
	training.rematch()
	sim = demo.match_for(training.sim, training.config) if demo != null else training.sim
	caster = sim.get_active_unit("player" if sim.mode == "1v1" else "a1")
	target = sim.get_active_unit("opponent" if sim.mode == "1v1" else "b1")
	var profile: Dictionary = sim.config.attack_pattern(id, mid)
	var pattern := String(move.get("ultimate_pattern", "")) if ultimate else String(profile.get("kind", move.get("kind", "")))
	if pattern == "healing" or move.get("kind") == "heal" or move.has("pulse_ally_heal_pct"):
		# The restorative animation needs missing HP, while still using training damage protection.
		caster.hp = int(caster.max_hp * 0.60)
	_stage_fighters(mid, move, ultimate, reactive)
	if demo != null:
		demo.stage(sim, caster, target)
	var tuning: Dictionary = sim.config.section("adventure_followups").get(id, {})
	var guard_counter: bool = tuning.get("guard_source") == mid
	var show_followup: bool = (tuning.get("source") == mid or guard_counter) and tuning.get("style") in [
		"flank_sting", "horn_shove", "pouch_reply", "rage_hook", "grip_throw", "extra_jab"]
	if show_followup:
		var distance: float = caster.radius + target.radius + (39.0 if tuning["style"] == "rage_hook" else 19.0)
		target.position = caster.position + caster.facing * distance
	caster.state = "idle"
	target.state = "idle"
	sprites.clear_cache()
	view.quiet_combat_text = true
	view.setup(sim, sprites)
	view.set_viewer_side(caster.side)
	view.set_field_rect(Rect2(0, 0, FRAME.x, FRAME.y))
	view.set_effect_density(0.73)
	view.set_process(false)
	layers = [view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer(), view.get("_ground_assets")]
	for layer in layers:
		layer.set_process(false)
	sim.drain_events()
	if profile.get("time_echo", false):
		Ultimate.add_field(sim, "time_room", caster, caster.position.lerp(target.position, 0.30), 106.0, 5.3)
	var case_id := mid if scenario.is_empty() else "%s--%s" % [mid, scenario]
	var case_dir := output.path_join(id).path_join(case_id)
	if DirAccess.make_dir_recursive_absolute(case_dir) != OK:
		return {}
	var frame := 0
	if not await _photo(case_dir, frame):
		return {}

	if ultimate:
		var point: Vector2 = caster.position if move.get("ultimate_target", "") in ["self_buff", "time_room"] or pattern == "healing" or move.get("ultimate_target") == "self_area" else target.position
		if move.has("field_cooldown_shift"):
			point = caster.position.lerp(target.position, 0.5)
		sim.start_signature(caster, mid, point)
	elif not _start_regular(mid, move, reactive):
		return {}
	var events := {}
	for event in _dispatch():
		var type: String = event["type"]
		events[type] = int(events.get(type, 0)) + 1
	var impact_tick := -1
	var last_pulse := -1
	var effect_seconds := maxf(float(profile.get("field_duration", 0.0)), float(profile.get("spore_duration", 0.0)))
	var persistent_demo := mid in ["canon_aqua_ring@vaporeon", "johto_umbreon_mean_look"]
	if persistent_demo:
		effect_seconds = maxf(effect_seconds, float(move.get("duration", 0.0)))
	var signature_seconds := maxf(float(move.get("rapid_attack_seconds", 0.0)), float(move.get("flight_seconds", 0.0)))
	var activity := maxf(6.8, signature_seconds + 0.95) if ultimate else maxf(3.4, effect_seconds + 1.1)
	var max_ticks := int(ceil((float(move.get("windup", 0.0)) + activity) / sim.tick_delta))
	var quiet_ticks := int(ceil(0.84 / sim.tick_delta))
	var frame_stride := FRAME_STRIDE if ultimate else 1
	var last_event := 0
	var copied_attack := false
	var demo_started := false
	var mirror_shots := 0
	var mirror_next := 0.0
	var mark_state := 0
	var seal := ""
	if profile.has("marked_count"):
		for candidate in caster.move_ids:
			if sim.config.move(candidate).get("status") == profile["mark_status"]:
				seal = candidate
				break
	var show_mark := not seal.is_empty()
	if show_mark:
		max_ticks = maxi(max_ticks, int(ceil(5.5 / sim.tick_delta)))
	var vortex_start: Vector2 = target.position
	var vortex_side: Vector2 = caster.position.direction_to(target.position).orthogonal()
	var sand_start: Vector2 = caster.position
	for step in range(1, max_ticks + 1):
		sim.tick += 1
		sim.elapsed += sim.tick_delta
		sim._tick_terrain()
		if ultimate and move.get("beam_style") == "ice" and impact_tick > 0:
			var age: float = (step - impact_tick) * sim.tick_delta
			target.position = vortex_start + vortex_side * (94.0 * smoothstep(0.12, 1.18, age))
		if profile.get("field") == "fire_vortex" and not sim.field_zones.is_empty():
			var age := float(profile["field_duration"]) - float(sim.field_zones[0]["time_left"])
			var drift := smoothstep(0.10, 1.35, age)
			target.position = vortex_start + vortex_side * (62.0 * drift)
		if profile.get("field_follows_caster", false) and not sim.field_zones.is_empty():
			var age := float(profile["field_duration"]) - float(sim.field_zones[0]["time_left"])
			caster.position = sand_start + vortex_side * (114.0 * smoothstep(0.25, 3.6, age))
		if demo != null:
			demo.tick(sim, caster, target)
		if mid == "adventure_hoenn_air_coil" and not sim.ultimate_effects.is_empty():
			var age: float = float(sim.ultimate_effects[0]["age"])
			caster.position = sand_start + caster.facing * (29.0 * smoothstep(0.25, 1.56, age))
		Ultimate.tick(sim)
		sim._tick_shields()
		sim._tick_statuses()
		sim.identity.tick(sim, sim.tick_delta)
		sim._tick_appearance(caster)
		if bool(move.get("copy_appearance", false)) and not copied_attack and caster.current_move_id.is_empty() \
				and step * sim.tick_delta >= float(move["windup"]) + 0.63:
			var basic := "adventure_elastic_snap"
			copied_attack = _start_regular(basic, sim.config.move(basic), "")
		if show_followup and not guard_counter and not demo_started and caster.current_move_id.is_empty() and step * sim.tick_delta >= float(move["windup"]) + 0.37:
			var reply := String(tuning["move"])
			if tuning["style"] == "pouch_reply":
				sim._unit_ai._start_skill(sim, caster, "adventure_pouch_guard", caster.id, caster.position, false)
			else:
				if tuning["style"] == "rage_hook":
					sim.apply_hit(target, caster, INCOMING_SHOT)
				_start_regular(reply, sim.config.move(reply), "")
			demo_started = true
		if (not ultimate and not caster.current_move_id.is_empty()) or (impact_tick > 0 and caster.has_status("mirror_transform")):
			sim._unit_ai.update(sim, caster, sim.tick_delta)
		elif reactive != "" and move.has("defense_followup") and not sim.identity.is_displaced(caster):
			sim._unit_ai._try_defense_followup(sim, caster, sim.tick_delta, true)
		if show_followup and tuning["style"] == "pouch_reply" and sim.is_protected(caster) and not events.has("protect_blocked"):
			sim.apply_hit(target, caster, INCOMING_SHOT)
		if show_mark and caster.current_move_id.is_empty() and sim.projectiles.is_empty():
			if mark_state == 0 and sim.elapsed >= 1.60:
				if _start_regular(seal, sim.config.move(seal), ""):
					mark_state = 1
			elif mark_state == 1 and target.has_status(String(profile["mark_status"])):
				if _start_regular(mid, move, ""):
					mark_state = 2
		Followups.tick(sim, caster)
		sim._tick_bubble_bursts()
		sim._update_projectiles()
		sim._update_telegraphs()
		sim._update_velocities()
		for event in _dispatch():
			var type: String = event["type"]
			events[type] = int(events.get(type, 0)) + 1
			if demo != null:
				demo.observe(event, events)
			if type == "signature_resolved" and event.get("move_id") == mid:
				impact_tick = step
			elif type in ["ultimate_pulse", "sky_flight_ray"] and event.get("move_id") == mid:
				last_pulse = step
			if type in ["attack_started", "attack_pattern_resolved", "damage", "heal", "blink", "knockback", "protect_blocked",
					"projectile_cut", "projectile_dodged", "projectile_ricochet", "projectile_launched", "projectile_ended",
					"status_applied", "terrain_changed", "move_followup_strike", "tether_snapped", "tether_retracted",
					"toss_rescued", "projectile_wind_bent", "dash_bent", "reflect_stance_hit", "chime_interrupted",
					"ribbon_shot_bent", "plate_charged", "plate_counter_hit", "spore_rolled", "spore_shot", "spore_stepped", "wave_split_at_barrel",
					"wave_cover_saved", "ridge_raised", "ridge_broken", "compression_shot_bent", "compression_pull"]:
				last_event = step
		if step == impact_tick and pattern == "counter":
			sim.apply_hit(target, caster, String(target.move_ids[0]))
			_dispatch()
		if move.get("status") == "mirror_wall" and caster.has_status("mirror_wall") and mirror_shots < 3 and sim.elapsed >= mirror_next:
			var shot: Dictionary = sim.config.move(INCOMING_SHOT)
			sim._launch_projectile(target, caster.position, Vector2.ZERO, caster.id, INCOMING_SHOT, shot)
			mirror_shots += 1
			mirror_next = sim.elapsed + 0.34
		_update_view()
		if step % frame_stride == 0:
			frame += 1
			if not await _photo(case_dir, frame):
				return {}
		var last_ultimate_beat := maxi(impact_tick, last_pulse)
		if demo != null:
			last_ultimate_beat = maxi(last_ultimate_beat, last_event)
		if ultimate and impact_tick > 0 and sim.ultimate_effects.is_empty() \
				and (not move.has("field_tick_interval") or sim.field_zones.is_empty()) \
				and step - last_ultimate_beat > quiet_ticks:
			break
		if not ultimate and not persistent_demo and caster.current_move_id.is_empty() and sim.telegraphs.is_empty() and sim.ultimate_effects.is_empty() \
				and sim.projectiles.is_empty() and sim.bubble_bursts.is_empty() and step - last_event > quiet_ticks \
				and (not show_mark or mark_state == 2) \
				and (not bool(move.get("copy_appearance", false)) or (copied_attack and not caster.identity_state.has("appearance"))) \
				and (not profile.has("field") or sim.field_zones.is_empty()):
			break
	if (ultimate and impact_tick == -1) or not _shows_reaction(reactive, events) \
			or (show_followup and not events.has("move_followup_strike")) or (show_mark and mark_state != 2):
		return {}
	if mid == "adventure_stone_barricade" and not events.has("projectile_cut"):
		printerr("Stone Barricade did not catch the staged shots: ", events)
		return {}
	if mid in ["canon_aqua_ring@vaporeon", "canon_life_dew"] and not events.has("heal"):
		printerr("Restoration demo did not restore HP: ", mid, " ", events)
		return {}
	if mid == "hoenn_skybreak" and int(events.get("sky_flight_ray", 0)) != 9:
		return {}
	if mid == "hoenn_tide_arc" and (int(events.get("tide_arc_return", 0)) != 1 or int(events.get("damage", 0)) != 2):
		return {}
	if demo != null and not demo.validate(events):
		printerr("Interaction demo did not resolve: ", mid, "/", scenario, " ", events)
		return {}
	var name_zh: String = training.content.form_name(id)
	var move_zh := Loc.move_name(mid)
	Loc.set_locale("en")
	var name_en: String = training.content.form_name(id)
	var move_en := Loc.move_name(mid)
	Loc.set_locale("zh_CN")
	var row := {"id": id, "dex": int(entry["dex"]), "name": name_zh, "english": name_en, "move": move_zh,
		"move_en": move_en, "move_id": mid, "kind": kind, "slot": slot, "pattern": pattern, "events": events, "frames": frame + 1,
		"frame_seconds": sim.tick_delta * float(frame_stride)}
	if demo != null:
		row["case_id"] = case_id
		row["scenario"] = scenario
		row["example"] = demo.label()
	return row


func _reaction(move: Dictionary) -> String:
	if move.has("evade_distance"):
		return "evade"
	if move.get("kind") == "protect":
		return "protect"
	if move.get("kind") == "melee" and move.has("defense_followup"):
		return "cut"
	return ""


func _stage_fighters(mid: String, move: Dictionary, ultimate: bool, reactive: String) -> void:
	var direction := Vector2(0.32, -0.95).normalized()
	var distance := clampf(float(move.get("range", 150.0)) * 0.71, 86.0, 186.0)
	caster.position = Vector2(193, 403)
	if ultimate:
		if float(move.get("pulse_damage_scale", 0.0)) > 0.0 and move.get("ultimate_target") == "ally":
			distance = float(move["radius"]) * 0.70
		if move.get("ultimate_pattern") in ["clones", "aura", "counter", "ring", "orbit"]:
			distance = minf(distance, 89.0)
		if move.get("ultimate_pattern") == "toss":
			distance = minf(distance, float(move["range"]) * 0.76)
		if move.has("rapid_attack_seconds"):
			distance = caster.radius + target.radius + 23.0
		if move.get("pulse_fx") == "tandem_fists":
			direction = Vector2(0.91, -0.42).normalized()
		if caster.form_id == "venusaur":
			distance = float(move.get("range", 250.0)) * 0.80
			direction = Vector2(0.42, -0.91).normalized()
		elif caster.form_id == "lugia":
			caster.position = Vector2(264, 340)
			direction = Vector2(0.96, -0.28).normalized()
	else:
		var profile: Dictionary = sim.config.attack_pattern(caster.form_id, mid)
		var reach := Attacks.reach(profile, move)
		var bodies: float = caster.radius + target.radius
		if mid == "adventure_ferry_wake":
			caster.position = Vector2(sim.arena.size.x - 238.0, 355.0)
			distance = minf(reach * 0.85, 154.0)
			direction = Vector2(1.0, -0.10).normalized()
		if mid == "adventure_feather_barricade":
			distance = 86.0
		match String(profile.get("kind", move.get("kind", ""))):
			"melee", "cleave", "spin", "thrust", "combo":
				distance = bodies + clampf(reach * 0.48, 9.0, 34.0)
			"dash":
				distance = bodies + minf(float(profile.get("distance", reach)), reach) * 0.72
			"shell_spin", "orbiting_blades", "tail_wave":
				distance = bodies + reach * 0.53
			"bomb":
				if profile.get("field_follows_caster", false):
					distance = float(profile["radius"]) * 0.91
			"fan":
				var count := int(profile.get("count", 1))
				if count % 2 == 0:
					var inner_angle := deg_to_rad(float(profile.get("spread", 0.0))) / (2.0 * float(count - 1))
					distance = minf(distance, target.radius * 0.87 / maxf(0.01, sin(inner_angle)))
			"ricochet":
				if profile.get("bank_shot", false):
					caster.position = Vector2(sim.arena.size.x - 63.0, 370.0)
					direction = Vector2.UP
					distance = 124.0
				else:
					caster.position = Vector2(sim.arena.size.x - 132.0, 370.0)
					direction = Vector2(0.84, -0.54).normalized()
					distance = 118.0
	if mid == "hoenn_plate_backhand":
		direction = Vector2(0.1, -0.99).normalized()
	if mid == "hoenn_skybreak":
		caster.position = Vector2(154, 401)
		distance = 122.0
	if bool(move.get("copy_appearance", false)):
		distance = caster.radius + target.radius + 25.0
	if reactive != "":
		var windup := float(move["windup"])
		var shot: Dictionary = sim.config.move(INCOMING_SHOT)
		var after_windup := 0.078 if reactive == "cut" else 0.11
		if reactive == "evade" and not bool(move.get("evade_blink", false)):
			after_windup += float(move.get("evade_slide_seconds", UnitAI.SKILL_EVADE_SLIDE))
		distance = caster.radius + target.radius + float(shot["projectile_speed"]) * (windup + after_windup)
	target.position = sim.arena.clamp_to_bounds(caster.position + direction * distance, target.radius)
	caster.facing = caster.position.direction_to(target.position)
	target.facing = -caster.facing


func _start_regular(mid: String, move: Dictionary, reactive: String) -> bool:
	var ai = sim._unit_ai
	for candidate in caster.move_cooldowns:
		if candidate != mid and candidate != move.get("defense_followup", ""):
			caster.move_cooldowns[candidate] = 30.0
	caster.target_id = target.id
	if reactive != "":
		var shot: Dictionary = sim.config.move(INCOMING_SHOT)
		sim._launch_projectile(target, caster.position, Vector2.ZERO, caster.id, INCOMING_SHOT, shot)
		match reactive:
			"evade":
				ai._try_skill_evasion(sim, caster)
			"cut":
				ai._try_cut_projectiles(sim, caster)
			"protect":
				ai._try_protect(sim, caster)
	elif move.get("kind") in ["heal", "status", "field", "guard"]:
		var recipient = target if move.get("kind") == "status" and sim.status_target_type(move) == "enemy" else caster
		ai._start_skill(sim, caster, mid, recipient.id, recipient.position, false)
	else:
		ai._start_attack(sim, caster, ai._target_info(sim, target.id), mid)
	if mid == "adventure_stone_barricade":
		var shot: Dictionary = sim.config.move(INCOMING_SHOT)
		for offset in [-15.0, 17.0]:
			var side: Vector2 = caster.facing.orthogonal() * offset
			sim._launch_projectile(target, caster.position + side, Vector2.ZERO, caster.id, INCOMING_SHOT, shot,
				0.0, 1.0, 3.0, "", {"speed": 118.0, "weight": 1}, target.position + side)
	caster.action_cooldown = 30.0
	return caster.current_move_id == mid


func _shows_reaction(reactive: String, events: Dictionary) -> bool:
	match reactive:
		"evade":
			return events.has("projectile_dodged") and (events.has("blink") or events.has("knockback"))
		"cut":
			return events.has("projectile_cut") or events.has("projectile_deflected")
		"protect":
			return events.has("protect_blocked")
	return true


func _dispatch() -> Array:
	var events: Array = sim.drain_events()
	for event in events:
		view.handle_event(event)
	return events


func _update_view() -> void:
	for layer in layers:
		layer._process(sim.tick_delta)
	view._process(sim.tick_delta)


func _photo(case_dir: String, frame: int) -> bool:
	await process_frame
	RenderingServer.force_draw(false)
	var pic := root.get_texture().get_image()
	if pic == null or pic.is_empty():
		push_error("No image for " + case_dir)
		return false
	var result := pic.save_png(case_dir.path_join("%03d.png" % frame))
	if result != OK:
		push_error("Unable to save frame in " + case_dir)
	return result == OK
