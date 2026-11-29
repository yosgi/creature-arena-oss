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
const PRESSURE_WAVE := "adventure_gravity_crush"
const FIRE_FANG := "johto_entei_fire_fang"
const STOMP := "johto_entei_stomping_tantrum"
const CURRENT_STEP := "adventure_current_step"
const WING_STEP := "adventure_hoenn_wing_crossing"
const SHEAR_STEP := "adventure_hoenn_shear_step"
const WIND_WALL := "adventure_wind_break"
const CRUST_CLAW := "hoenn_crust_claw"
const EXTREME_SPEED := "johto_raikou_extreme_speed"
const ELASTIC_SNAP := "adventure_elastic_snap"
const VOLT_NET := "adventure_volt_net"
const FLAME_KICK := "hoenn_flame_kick"
const FLAME_POUNCE := "adventure_flame_pounce"
const MAGNETIC_MARKER := "adventure_magnetic_marker"
const STANDARD_EXAMPLES := {
	ELASTIC_SNAP: {"name": "反弹轻弹", "english": "Reflect a light shot"},
	VOLT_NET: {"name": "走出扇面", "english": "Dodge the fan"},
	FLAME_KICK: {"name": "第一脚踢空", "english": "First kick misses"},
	FLAME_POUNCE: {"name": "扑空落地", "english": "Land after a miss"},
}
const LEGENDARY_EXAMPLES := {
	CURRENT_STEP: {"name": "被定身拦住", "english": "Root stops the slide"},
	WING_STEP: {"name": "被定身拦住", "english": "Root stops the sidestep"},
	SHEAR_STEP: {"name": "走出切痕", "english": "Step out of the cut"},
	WIND_WALL: {"name": "撞散轻弹", "english": "Break a light shot"},
}

const BOOSTED_SHOWCASES := {
	"johto_feraligatr_crunch": ["slow", "river_predator_bite"],
	"johto_crobat_venoshock@crobat": ["toxic", "crobat_venoshock_bonus"],
}
const VANISHING_BEAM := "hoenn_vanishing_beam"

var output: String
var low_effects := false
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
	low_effects = "--low-effects" in preview
	preview.erase("--low-effects")
	var primary_only: bool = low_effects or "--primary-only" in preview
	preview.erase("--primary-only")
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
	root.size = Vector2i(390, 470) if low_effects else FRAME
	root.content_scale_size = FRAME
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
			if not primary_only and BOOSTED_SHOWCASES.has(unit.signature_move_id):
				await _record(entry, sprites, unit.signature_move_id, "ultimate", -1, "boosted")
			if not primary_only and unit.signature_move_id == VANISHING_BEAM:
				await _record(entry, sprites, unit.signature_move_id, "ultimate", -1, "interrupted")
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
					if not primary_only:
						if mid == PRESSURE_WAVE or LEGENDARY_EXAMPLES.has(mid) or STANDARD_EXAMPLES.has(mid):
							await _record(entry, sprites, mid, kind, slot, "counter")
						if mid == FLAME_KICK:
							await _record(entry, sprites, mid, kind, slot, "followup-dodge")
						if BOOSTED_SHOWCASES.has(mid):
							await _record(entry, sprites, mid, kind, slot, "boosted")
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
	if mid in ["adventure_time_seed", "johto_celebi_ancient_power", "hoenn_compression_coat", "hoenn_rescue_radius", "adventure_wing_conductor",
			SHEAR_STEP, "hoenn_wake_front", VOLT_NET, MAGNETIC_MARKER, "canon_water_pulse@blastoise", FLAME_POUNCE, FLAME_KICK]:
		normal_opponent = "sableye"
	elif mid == EXTREME_SPEED:
		normal_opponent = "ursaring"
	training.set_fighter("opponent", demo.opponent_form() if demo != null else normal_opponent)
	training.rematch()
	sim = demo.match_for(training.sim, training.config) if demo != null else training.sim
	caster = sim.get_active_unit("player" if sim.mode == "1v1" else "a1")
	target = sim.get_active_unit("opponent" if sim.mode == "1v1" else "b1")
	var profile: Dictionary = sim.config.attack_pattern(id, mid)
	var pressure_counter := mid == PRESSURE_WAVE and scenario == "counter"
	var legend_alternate := LEGENDARY_EXAMPLES.has(mid) and scenario == "counter"
	var standard_alternate := STANDARD_EXAMPLES.has(mid) and scenario == "counter"
	var dodge_second_kick := mid == FLAME_KICK and scenario == "followup-dodge"
	var boosted: Array = BOOSTED_SHOWCASES.get(mid, []) if scenario == "boosted" else []
	var interrupt_beam := mid == VANISHING_BEAM and scenario == "interrupted"
	var stopped_evasion := legend_alternate and mid in [CURRENT_STEP, WING_STEP]
	var stomp_demo := mid == STOMP
	var pattern := String(move.get("ultimate_pattern", "")) if ultimate else String(profile.get("kind", move.get("kind", "")))
	if pattern == "healing" or move.get("kind") == "heal" or move.has("pulse_ally_heal_pct"):
		# The restorative animation needs missing HP, while still using training damage protection.
		caster.hp = int(caster.max_hp * 0.60)
	_stage_fighters(mid, move, ultimate, reactive)
	if pressure_counter or stomp_demo:
		target.position = caster.position + caster.facing * (212.0 if stomp_demo else 145.0)
	if standard_alternate and mid == ELASTIC_SNAP:
		target.position = caster.position + caster.facing * 147.0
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
	view.set_effect_density(0.39 if low_effects else 0.73)
	view.set_process(false)
	layers = [view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer(), view.get("_ground_assets")]
	for layer in layers:
		layer.set_process(false)
	sim.drain_events()
	if not boosted.is_empty():
		sim.apply_status(target, boosted[0], 3.0, caster.id)
		_dispatch()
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
	elif stomp_demo:
		if not _start_regular(FIRE_FANG, sim.config.move(FIRE_FANG), ""):
			return {}
	else:
		if mid == EXTREME_SPEED:
			caster.move_cooldowns[mid] = 0.82
			var ai = sim._unit_ai
			ai._start_attack(sim, target, ai._target_info(sim, caster.id), "johto_ursaring_hammer_arm")
		if not _start_regular(mid, move, reactive):
			return {}
	if stopped_evasion:
		var point: Vector2 = caster.position
		var seed := "adventure_time_seed"
		sim.queue_attack_pattern(target, seed, {"shape": "circle", "center": point, "origin": target.position,
			"direction": target.facing, "radius": 38.0}, sim.config.attack_pattern(target.form_id, seed), 0.04)
	if standard_alternate and mid == ELASTIC_SNAP:
		var muzzle: Vector2 = caster.position + caster.facing * 88.0
		sim._launch_projectile(target, caster.position, Vector2.ZERO, caster.id, INCOMING_SHOT, sim.config.move(INCOMING_SHOT),
			0.0, 1.0, 4.0, "", {"kind": "dart", "speed": 156.0, "weight": 1}, muzzle)
	if mid == CRUST_CLAW:
		sim._launch_projectile(target, caster.position, Vector2.ZERO, caster.id, INCOMING_SHOT, sim.config.move(INCOMING_SHOT),
			0.0, 1.0, 4.0, "", {"kind": "dart", "speed": 105.0, "weight": 1}, target.position)
	if pressure_counter:
		var muzzle: Vector2 = caster.position + caster.facing * 88.0
		var shot: Dictionary = sim.config.move(INCOMING_SHOT)
		sim._launch_projectile(target, caster.position, Vector2.ZERO, caster.id, INCOMING_SHOT, shot, 0.0, 1.0,
			3.0, "", {"kind": "dart", "speed": 135.0, "weight": 1}, muzzle)
	var events := {}
	for event in _dispatch():
		var type: String = event["type"]
		events[type] = int(events.get(type, 0)) + 1
		if event.get("rule_id") == "raikou_pressure_sense" and float(event.get("cooldown_reduced", 0.0)) > 0.0:
			events["raikou_reset"] = 1
	var impact_tick := -1
	var last_pulse := -1
	var effect_seconds := maxf(float(profile.get("field_duration", 0.0)), float(profile.get("spore_duration", 0.0)))
	var persistent_demo := mid in ["canon_aqua_ring@vaporeon", "johto_umbreon_mean_look", "hoenn_compression_coat"]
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
		if standard_alternate and (mid == VOLT_NET and events.has("projectile_launched")
				or mid in [FLAME_KICK, FLAME_POUNCE] and events.has("dash_started")):
			var landing: Vector2 = sim.arena.clamp_unit(vortex_start + vortex_side * 122.0, target.radius)
			target.position = target.position.move_toward(landing, 570.0 * sim.tick_delta)
		if dodge_second_kick and events.has("first_kick_hit"):
			var safe: Vector2 = sim.arena.clamp_unit(vortex_start - vortex_side * 181.0, target.radius)
			target.position = target.position.move_toward(safe, 760.0 * sim.tick_delta)
		if mid == SHEAR_STEP:
			_stage_shear_target(legend_alternate)
		if mid == WIND_WALL and legend_alternate and not demo_started and sim.elapsed >= 0.18:
			var side: Vector2 = caster.facing.orthogonal() * 15.0
			sim._launch_projectile(target, caster.position + side, Vector2.ZERO, caster.id, INCOMING_SHOT, sim.config.move(INCOMING_SHOT),
				0.0, 1.0, 4.0, "", {"kind": "dart", "speed": 189.0, "weight": 1}, target.position + side)
			demo_started = true
		if ultimate and move.get("beam_style") in ["ice", "sapphire"] and impact_tick > 0:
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
		if interrupt_beam and events.has("ultimate_pulse") and not events.has("ultimate_pattern_interrupted"):
			sim.apply_status(caster, "stun", 0.52, target.id)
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
		if mid == "hoenn_compression_coat" and caster.has_shield() and not demo_started and sim.elapsed >= float(move["windup"]) + 0.40:
			var shot: Dictionary = sim.config.move(INCOMING_SHOT)
			sim._launch_projectile(target, caster.position, Vector2.ZERO, caster.id, INCOMING_SHOT, shot)
			demo_started = true
		if stomp_demo and not demo_started and caster.counter("temper") > 0:
			var gap: float = caster.radius + target.radius + 7.0
			var point: Vector2 = sim.arena.clamp_unit(caster.position + caster.facing * gap, target.radius)
			target.position = target.position.move_toward(point, 290.0 * sim.tick_delta)
			if sim.elapsed >= 1.16 and target.position.distance_squared_to(point) < 12.0:
				demo_started = _start_regular(mid, move, "")
		Followups.tick(sim, caster)
		sim._tick_bubble_bursts()
		sim._update_projectiles()
		sim._update_telegraphs()
		sim._update_velocities()
		for event in _dispatch():
			var type: String = event["type"]
			events[type] = int(events.get(type, 0)) + 1
			if type == "identity_proc" and event.get("rule_id") == "entei_tantrum_payback":
				events["entei_tantrum_payback"] = 1
			if type == "identity_proc" and not boosted.is_empty() and event.get("rule_id") == boosted[1]:
				events["boosted_hit"] = 1
			if type == "projectile_clash" and event.has("wind_projectile_id"):
				events["wind_contact"] = 1
			if type == "attack_pattern_resolved" and event.get("dash_trail", false):
				events["shear_release"] = 1
			if type == "damage" and event.get("move_id") == SHEAR_STEP and events.has("shear_release"):
				events["shear_hit"] = 1
			if type == "attack_started" and event.get("reason") == "sidestep":
				events["evade_reply"] = 1
			if type == "status_applied" and event.get("move_id") == mid:
				var status := str(event.get("status", ""))
				events["applied:" + status] = 1
			if type == "status_expired" and event.get("move_id") == mid:
				events["expired:" + str(event.get("status", ""))] = 1
				if mid in [VOLT_NET, MAGNETIC_MARKER]:
					last_event = step
			if dodge_second_kick and type == "damage" and event.get("move_id") == FLAME_KICK and int(event.get("amount", 0)) > 0:
				events["first_kick_hit"] = 1
			if type == "move_followup_strike" and event.get("style") == "kick":
				events["landed_kick_followup" if event.get("hit", false) else "dodged_kick_followup"] = 1
			if type == "flame_pounce_landed":
				events["pounce_hit"] = bool(event["hit"])
			if type == "projectile_launched" and event.get("move_id") == "johto_misdreavus_hex":
				var key := "marked_wisps" if mark_state == 2 else "normal_wisps"
				events[key] = int(events.get(key, 0)) + 1
			if type == "damage" and bool(event.get("shielded", false)):
				events["shielded_damage"] = int(events.get("shielded_damage", 0)) + 1
			if demo != null:
				demo.observe(event, events)
			if type == "signature_resolved" and event.get("move_id") == mid:
				impact_tick = step
			elif type in ["ultimate_pulse", "sky_flight_ray"] and event.get("move_id") == mid:
				last_pulse = step
			if type in ["attack_started", "attack_pattern_resolved", "damage", "heal", "blink", "knockback", "protect_blocked",
					"projectile_cut", "projectile_dodged", "projectile_ricochet", "projectile_launched", "projectile_ended",
					"status_applied", "terrain_changed", "move_followup_strike", "tether_snapped", "tether_retracted", "ultimate_pattern_interrupted",
					"toss_rescued", "projectile_wind_bent", "dash_bent", "reflect_stance_hit", "chime_interrupted",
					"ribbon_shot_bent", "plate_charged", "plate_counter_hit", "spore_rolled", "spore_shot", "spore_stepped", "wave_split_at_barrel",
					"wave_cover_saved", "ridge_raised", "ridge_broken", "compression_shot_bent", "compression_pull", "pressure_shot_bent", "dash_missed",
					"skill_dodge_confirmed", "projectile_returning", "projectile_clash", "projectile_pierced", "flame_pounce_landed", "defense_transferred", "projectile_deflected"]:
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
				and (mid != VOLT_NET or standard_alternate or events.has("expired:rooted")) \
				and (mid != MAGNETIC_MARKER or events.has("expired:mark")) \
				and (not bool(move.get("copy_appearance", false)) or (copied_attack and not caster.identity_state.has("appearance"))) \
				and (not profile.has("field") or sim.field_zones.is_empty()):
			break
	if (ultimate and impact_tick == -1) or (not stopped_evasion and not _shows_reaction(reactive, events)) \
			or (show_followup and not events.has("move_followup_strike")) or (show_mark and mark_state != 2):
		return {}
	if mid in ["adventure_stone_barricade", "hoenn_wing_laser"] and not events.has("projectile_cut"):
		printerr("No interception in ", mid, ": ", events)
		return {}
	if mid == "hoenn_pressure_rain" and (events.get("attack_pattern_resolved", 0) != 3 or not events.has("damage")):
		printerr("Rain bands did not complete: ", events)
		return {}
	if mid in ["hoenn_wish_fall", "hoenn_rescue_radius"] and (events.get("ultimate_pulse", 0) != 2 or not events.has("heal")):
		printerr("Healing pulses did not complete for ", mid, ": ", events)
		return {}
	if not boosted.is_empty() and not events.has("boosted_hit"):
		printerr("The set-up hit did not trigger ", boosted[1], ": ", events)
		return {}
	if interrupt_beam and (events.get("ultimate_pulse", 0) != 1 or not events.has("ultimate_pattern_interrupted")):
		printerr("The first beam must fire before the remaining pulses are interrupted: ", events)
		return {}
	if dodge_second_kick and (not events.has("first_kick_hit") or not events.has("dodged_kick_followup") or events.get("damage") != 1):
		printerr("The first kick must hit and the follow-up must miss: ", events)
		return {}
	if not dodge_second_kick and not _validate_standard_scene(mid, standard_alternate, events):
		printerr("Standard move demonstration did not reach the intended result: ", mid, "/", scenario, " ", events)
		return {}
	if not _validate_legendary_scene(mid, legend_alternate, events):
		printerr("Legendary demonstration did not reach the intended result: ", mid, "/", scenario, " ", events)
		return {}
	if mid == PRESSURE_WAVE and (events.has("damage") == pressure_counter or events.has("pressure_shot_bent") != pressure_counter):
		printerr("Pressure wave demonstration did not show the intended outcome: ", scenario, " ", events)
		return {}
	if stomp_demo and (not events.has("dash_missed") or not events.has("entei_tantrum_payback")):
		printerr("Fire Fang miss did not empower Stomping Tantrum: ", events)
		return {}
	if mid == "adventure_wing_conductor" and events.get("projectile_split", 0) != 1:
		printerr("Wing Conductor did not split before contact: ", events)
		return {}
	if mid == "johto_ho_oh_sacred_fire@ho-oh" and not events.has("heal"):
		printerr("Sacred Fire did not restore HP: ", events)
		return {}
	if mid == "hoenn_compression_coat" and (not events.has("shielded_damage") or not events.has("shield_expired")):
		printerr("Compression Coat demonstration did not land a guarded hit and expire: ", events)
		return {}
	if mid == "adventure_moltres_will_o_wisp" and (events.get("projectile_launched", 0) != 3 or not target.has_status("burn")):
		printerr("Will-O-Wisp demonstration did not launch all three flames and inflict burn: ", events)
		return {}
	if mid == "adventure_thunderbank" and (events.get("projectile_ricochet", 0) != 1 or not events.has("damage")):
		printerr("Thunderbank demonstration did not rebound and hit: ", events)
		return {}
	if mid == "johto_celebi_ancient_power" and events.get("projectile_launched", 0) != 2:
		printerr("Ancient Power demonstration did not replay: ", events)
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
	if not scenario.is_empty() or demo != null:
		row["case_id"] = case_id
		row["scenario"] = scenario
		if legend_alternate:
			row["example"] = LEGENDARY_EXAMPLES[mid]
		elif standard_alternate:
			row["example"] = STANDARD_EXAMPLES[mid]
		elif dodge_second_kick:
			row["example"] = {"name": "躲开第二脚", "english": "Dodge the second kick"}
		elif not boosted.is_empty():
			row["example"] = {"name": "中毒后追加伤害", "english": "Bonus on a poisoned target"} if boosted[0] == "toxic" else {
				"name": "减速后追加咬伤", "english": "Bonus on a slowed target"}
		elif interrupt_beam:
			row["example"] = {"name": "首束之后被打断", "english": "Interrupted after the first beam"}
		else:
			row["example"] = {"name": "拨偏轻弹", "english": "Bend a light shot"} if pressure_counter else demo.label()
	return row


func _stage_shear_target(alternate: bool) -> void:
	for lane: Dictionary in sim.telegraphs:
		if lane.get("move_id") != SHEAR_STEP or not lane.get("dash_trail", false):
			continue
		var heading: Vector2 = lane["direction"]
		var exit := 61.0 if alternate and float(lane["time_left"]) < 0.26 else 0.0
		var goal: Vector2 = lane["origin"] + heading * float(lane["length"]) * 0.83 + heading.orthogonal() * exit
		target.position = target.position.move_toward(goal, 420.0 * sim.tick_delta)
		return


func _validate_standard_scene(move_id: String, alternate: bool, events: Dictionary) -> bool:
	match move_id:
		ELASTIC_SNAP:
			return events.has("projectile_deflected") if alternate else events.has("defense_transferred")
		VOLT_NET:
			if alternate:
				return not events.has("applied:rooted") and not events.has("damage") and events.get("projectile_launched", 0) == 3
			return events.has("applied:rooted") and events.has("expired:rooted")
		FLAME_POUNCE:
			return events.has("flame_pounce_landed") and bool(events["pounce_hit"]) != alternate
		FLAME_KICK:
			if alternate:
				return events.has("dash_missed") and not events.has("move_followup_strike") and not events.has("damage")
			return events.has("landed_kick_followup")
		MAGNETIC_MARKER:
			return events.has("applied:mark") and events.has("expired:mark")
		"johto_skarmory_steel_wing":
			return events.has("applied:defense_up_1")
		"johto_skarmory_body_press":
			return events.has("applied:defense_up_2")
		"adventure_dread_seal":
			return events.has("applied:attack_down_1")
		"johto_misdreavus_hex":
			return events.get("normal_wisps", 0) == 2 and events.get("marked_wisps", 0) == 4
		"canon_water_pulse@blastoise":
			return events.get("projectile_launched", 0) == 1 and events.has("damage")
	return true


func _validate_legendary_scene(move_id: String, alternate: bool, events: Dictionary) -> bool:
	match move_id:
		CURRENT_STEP, WING_STEP:
			if alternate:
				return not events.has("skill_dodge_confirmed") and not events.has("evade_reply") and events.has("damage")
			return events.has("skill_dodge_confirmed") and events.has("evade_reply")
		SHEAR_STEP:
			return events.has("shear_release") and events.has("shear_hit") == (not alternate)
		WIND_WALL:
			return events.has("wind_contact") == alternate
		CRUST_CLAW:
			return events.has("projectile_cut") and events.has("damage")
		EXTREME_SPEED:
			return events.has("raikou_reset") and events.has("damage")
		"hoenn_wing_return":
			return events.get("projectile_returning", 0) == 1
		"adventure_cinder_feathers":
			return events.get("projectile_launched", 0) == 3
		"hoenn_wake_front":
			return events.has("damage") and events.has("status_applied")
	return true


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
	if mid == "johto_ho_oh_sacred_fire@ho-oh":
		distance = float(move["radius"]) * 0.66
	elif mid == "hoenn_wish_scatter":
		distance = 55.0
	elif mid == "adventure_wing_conductor":
		distance = 164.0
	elif mid == WIND_WALL:
		distance = 155.0
	elif mid == EXTREME_SPEED:
		distance = 93.0
	elif mid in ["hoenn_wake_front", "canon_water_pulse@blastoise"]:
		distance = 154.0
	if mid in ["hoenn_wake_front", WIND_WALL, "hoenn_wing_return", SHEAR_STEP, CRUST_CLAW, "adventure_cinder_feathers"]:
		caster.position = Vector2(167.0, 369.0)
		direction = Vector2(0.86, -0.51).normalized()
	if mid in [ELASTIC_SNAP, VOLT_NET, FLAME_KICK, FLAME_POUNCE, MAGNETIC_MARKER, "canon_water_pulse@blastoise",
			"johto_skarmory_steel_wing", "johto_skarmory_body_press", "adventure_dread_seal", "johto_misdreavus_hex"]:
		direction = Vector2(0.86, -0.51).normalized()
		caster.position = Vector2(163, 370)
	if mid == "johto_celebi_ancient_power":
		direction = Vector2(0.89, -0.46).normalized()
		caster.position = Vector2(165, 377)
	if mid == "hoenn_wish_fall":
		distance = 60.0
	elif mid == "hoenn_vanishing_beam":
		distance = 173.0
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
	if mid == "hoenn_wing_laser":
		var shot: Dictionary = sim.config.move(INCOMING_SHOT)
		sim._launch_projectile(target, caster.position, Vector2.ZERO, caster.id, INCOMING_SHOT, shot,
			0.0, 1.0, 3.0, "", {"speed": 112.0, "weight": 1}, target.position)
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
