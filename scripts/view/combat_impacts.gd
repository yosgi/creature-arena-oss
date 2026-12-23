extends RefCounted

# Feedback for ordinary attacks: hits, misses, dodges, clashes, attack patterns and damage numbers.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const UltimateFx := preload("res://scripts/view/ultimate_fx.gd")
const StatusFx := preload("res://scripts/view/status_fx.gd")
const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")

const MOVE_IMPACT_ACCENTS := {
	"adventure_binding_vine": ["roots_close", 33.0, 0.46],
	"slash@charizard": ["edge_glint", 32.0, 0.34],
	"canon_aqua_tail@blastoise": ["water_shear", 33.0, 0.46],
	"canon_aqua_tail@gyarados": ["water_shear", 37.0, 0.46],
	"canon_quick_attack@raichu": ["zigzag", 32.0, 0.40],
	"adventure_wandering_ember": ["fox_sparks", 29.0, 0.45],
	"canon_echoed_voice@wigglytuff": ["sound_rings", 33.0, 0.48],
	"canon_pay_day@persian": ["coin_scatter", 36.0, 0.48],
	"adventure_coin_rattle": ["coin_scatter", 25.0, 0.39],
	"canon_aqua_jet@golduck": ["water_shear", 29.0, 0.42],
	"adventure_stream_wedge": ["water_shear", 36.0, 0.48],
	"canon_extreme_speed@arcanine": ["zigzag", 37.0, 0.40],
	"canon_poison_jab@gengar": ["venom_fangs", 36.0, 0.50],
	"curated_lapras_ice_beam": ["ice_fan", 33.0, 0.56],
	"adventure_water_ribbon": ["water_shear", 39.0, 0.46],
	"canon_body_slam@snorlax": ["ground_split", 43.0, 0.53],
	"canon_dragon_claw@dragonite": ["three_claws", 45.0, 0.48],
	"adventure_gravity_crush": ["gravity_lock", 45.0, 0.56],
	"canon_psyshock": ["psychic_shards", 27.0, 0.43],
	"johto_meganium_petal_blizzard": ["petal_scatter", 37.0, 0.50],
	"johto_cyndaquil_swift": ["star_fall", 38.0, 0.47],
	"adventure_cinder_fan": ["fox_sparks", 32.0, 0.46],
	"adventure_tail_rake": ["water_shear", 43.0, 0.49],
	"johto_furret_knock_off": ["ground_split", 31.0, 0.46],
	"johto_furret_u_turn": ["zigzag", 29.0, 0.32],
	"johto_crobat_poison_fang": ["venom_fangs", 40.0, 0.48],
	"adventure_echo_probe": ["sound_rings", 30.0, 0.44],
	"adventure_chime_shell": ["sound_rings", 38.0, 0.53],
	"adventure_static_loop": ["electric_snap", 31.0, 0.45],
	"johto_quagsire_muddy_water": ["mud_fan", 35.0, 0.52],
	"adventure_sticky_bank": ["mud_fan", 42.0, 0.55],
	"johto_espeon_dazzling_gleam": ["star_fall", 41.0, 0.52],
	"adventure_sunspot": ["star_fall", 43.0, 0.55],
	"johto_umbreon_foul_play": ["night_edge", 42.0, 0.46],
	"johto_scizor_bullet_punch": ["metal_edge", 31.0, 0.37],
	"adventure_steel_reply": ["edge_glint", 37.0, 0.34],
	"adventure_shale_shrapnel": ["ground_split", 47.0, 0.54],
	"adventure_wind_break": ["wind_edge", 46.0, 0.52],
	"johto_ho_oh_air_cutter": ["wind_edge", 37.0, 0.44],
	"adventure_sunfeather": ["star_fall", 39.0, 0.48],
	"adventure_time_seed": ["clock_steps", 42.0, 0.60],
}
const BASIC_FX_INTERVAL := 0.075
const DUST_INTERVAL := 0.35         # minimum time between dust puffs in the same cell; shares a throttle table with ground marks

var _stage: ArenaStage
var _ult_fx: UltimateFx
var _status_fx: StatusFx


func _init(p_stage: ArenaStage, ult_fx: UltimateFx, status_fx: StatusFx) -> void:
	_stage = p_stage
	_ult_fx = ult_fx
	_status_fx = status_fx


func on_projectile_ended(ev: Dictionary) -> void:
	var body_k := _stage._body_vfx_scale(_stage._views.get(str(ev.get("owner_id", ""))))
	var pos: Vector2 = _stage.to_display(ArenaStage._vec(ev.get("position", Vector2.ZERO))) + Vector2(0, -ArenaStage.BODY_HEIGHT * body_k)
	var reason: String = str(ev.get("reason", "unit" if bool(ev.get("hit", false)) else "range"))
	var move_id := str(ev.get("move_id", ""))
	var col := _stage._move_color(move_id)
	if _stage._move(move_id).get("impact_fx") == "coin_scatter" and reason in ["unit", "barrel", "range", "bounds", "obstacle"]:
		var ground := _stage.to_display(ArenaStage._vec(ev["position"]))
		var axis := _stage.dir_to_display(ArenaStage._vec(ev.get("velocity", Vector2.RIGHT))).normalized()
		_stage._fx.spawn_signature_scene("coin_scatter", ground, ground + axis * 24.0, 32.0, 0.54, true)
		return
	if move_id == "adventure_ferry_wake" and reason in ["unit", "barrel", "range", "bounds", "obstacle", "clash"]:
		var ground := _stage.to_display(ArenaStage._vec(ev["position"]))
		var axis := _stage.dir_to_display(ArenaStage._vec(ev.get("velocity", Vector2.UP))).normalized()
		var half_width := float(ev.get("hit_radius", 42.0))
		_stage._fx.spawn_signature_scene("wake_break", ground, ground + axis * 25.0, half_width, 0.72, true)
		var trail_from := _stage.to_display(ArenaStage._vec(ev["trail_from"])) if ev.has("trail_from") else ground - axis * 35.0
		_stage._ground.wake(trail_from, ground, half_width)
		return
	match reason:
		"cut":
			_stage._fx.spawn_sparks(pos, col.lightened(0.48), 4, 24.0, 0.16)
		"clash", "returned", "split":
			pass
		"unit":
			if _stage._move(move_id).get("kind", "") == "signature":
				_stage._fx.spawn_sparks(pos, col, 9, (41.0 if not _stage.is_low_effects() else 31.0) * body_k, 0.32)
			else:
				_stage._fx.spawn_sparks(pos, col, 3, 17.0 * body_k, 0.15)
		"barrel":
			# Wood chips; barrel_damaged handles the barrel's own flash.
			_stage._fx.spawn_sparks(pos, ArenaStage.WOOD.lightened(0.3), 7, 24.0, 0.25)
		"obstacle", "bounds":
			_stage._fx.spawn_sparks(pos, Color(0.85, 0.8, 0.7), 6, 22.0, 0.25)
			_stage._ground.impact(pos + Vector2(0, ArenaStage.BODY_HEIGHT * 0.6), body_k)
		_:
			_stage._fx.spawn_sparks(pos, Color(col, 0.65), 2, 9.0, 0.13)


func show_special_evasion_move(ev: Dictionary) -> bool:
	var move_id := str(ev.get("move_id", ""))
	var water := move_id == "adventure_current_step"
	if not water and move_id != "adventure_hoenn_wing_crossing":
		return false
	var start := _stage.to_display(ArenaStage._vec(ev["from"]))
	var end := _stage.to_display(ArenaStage._vec(ev["to"]))
	var distance := start.distance_to(end)
	if distance > 2.0:
		var actor = _stage._views.get(str(ev["unit_id"]))
		var width: float = actor.radius * 0.83 if actor != null else 18.0
		var life := maxf(0.29, float(ev.get("duration", 0.11)) + 0.23)
		_stage._fx.spawn_signature_scene("water_sidestep" if water else "redwing_sidestep", start, end, width, life, true)
	return true


func show_skill_dodge_confirmation(ev: Dictionary) -> void:
	var mid := str(ev["move_id"])
	if mid not in ["adventure_current_step", "adventure_hoenn_wing_crossing", "adventure_prism_step", "adventure_shadow_slip"]:
		return
	var mark := _stage.to_display(ArenaStage._vec(ev["position"]))
	var direction := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
	if direction.is_zero_approx():
		direction = Vector2.RIGHT
	var landing := _stage.to_display(ArenaStage._vec(ev["landing"]))
	match mid:
		"adventure_prism_step":
			var height := Vector2(0.0, ArenaStage.BODY_HEIGHT)
			_stage._fx.spawn_signature_scene("prism_decoy", mark - height, mark + direction * 25.0 - height, 21.0, 0.33, true)
			_stage._fx.spawn_signature_scene("prism_spoons", landing - height, landing + direction * 16.0 - height, 21.0, 0.31, true)
		"adventure_shadow_slip":
			_stage._fx.spawn_signature_scene("shadow_gap", mark, mark + direction * 22.0, 22.0, 0.42, true)
			_stage._fx.spawn_signature_scene("shadow_rise", landing, landing + direction * 22.0, 22.0, 0.33, true)
		_:
			_stage._fx.spawn_signature_scene("water_dodge_trace" if mid == "adventure_current_step" else "redwing_gap",
				mark, mark + direction * 28.0, 22.0, 0.39, true)


func show_pattern_collision(ev: Dictionary) -> void:
	var kind := str(ev["type"])
	var ground := _stage.to_display(ArenaStage._vec(ev["position"]))
	var point := ground + Vector2(0, -ArenaStage.BODY_HEIGHT)
	var color := _stage._move_color(str(ev["move_id"]))
	if kind == "projectile_split":
		var heading := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
		if ev.get("move_id") == "adventure_wing_conductor":
			_stage._fx.spawn_signature_scene("electric_wing_split", point, point + heading * 30.0, 45.0, 0.32, true)
			return
		if ev.get("move_id") == "adventure_ferry_wake":
			_stage._fx.spawn_signature_scene("ferry_split", ground, ground + heading * 25.0, 34.0, 0.49, true)
			return
		_stage._fx.spawn_fan(point, heading, 0.65, 2, 23.0, color.lightened(0.45), 0.16)
		_stage._fx.spawn_sparks(point, color, 5, 21.0, 0.20)
		return
	if kind == "beam_clash":
		var hold := float(ev.get("hold", AttackPatterns.BEAM_CLASH_HOLD))
		var axis := _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.RIGHT)))
		var caster = _stage._views.get(str(ev.get("caster_id", "")))
		var reply = _stage._views.get(str(ev.get("reply_id", "")))
		if caster != null and reply != null:
			point = ground - Vector2(0, (caster.head_height() + reply.head_height()) * 0.38)
		var contact_life := minf(0.20, hold) if ev.has("clash_id") else hold
		_stage._fx.spawn_clash_contact(point, axis, color, _stage._move_color(str(ev["reply_move_id"])), contact_life, 1.9 if ev.has("caster_id") else 1.7, true)
		var endpoints: Array[Vector2] = []
		for key in ["caster_position", "reply_position"]:
			if ev.has(key):
				endpoints.append(_stage.to_display(ArenaStage._vec(ev[key])))
		_stage._camera_interaction(ground, 3, hold + 0.09, endpoints)
		if ev.has("caster_id") and ev.has("reply_id"):
			_stage._beam_locks.append({"event": ev.duplicate(), "start": _stage._time, "end": _stage._time + hold})
			for fighter in [caster, reply]:
				if fighter != null:
					fighter.hold_clash_pose(hold)
		return
	if kind == "projectile_deflected":
		var id := str(ev["projectile_id"])
		_stage._proj_track.erase(id)
		_stage._projectile_paths.erase(id)
		var heading := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
		var tint := _stage._side_color(str(ev.get("side", ""))).lightened(0.35)
		if ev.get("move_id") == "adventure_elastic_snap":
			_stage._fx.spawn_signature_scene("elastic_deflect", point, point + heading * 32.0, 23.0, 0.31, true, "", tint)
			return
		_stage._fx.spawn_hit_arc(point, heading, 29.0, 5.5, tint, 0.25, false)
		_stage._fx.spawn_streak(point, point + heading * 57.0, tint.lightened(0.30), 0.26)
		_stage._fx.spawn_sparks(point, tint, 8, 40.0, 0.23)
		return
	if kind == "projectile_ricochet":
		var direction := _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.RIGHT)))
		if ev.get("move_id") == "adventure_thunderbank":
			point += direction * 7.0
			_stage._fx.spawn_signature_scene("thunderbank_contact", point, point + direction * 40.0, 32.0, 0.43, true)
			return
		if ev.get("move_id") == "adventure_ricochet_icicle":
			_stage._fx.spawn_signature_scene("ice_wall_turn", point, point + direction * 28.0, 22.0, 0.37, true)
			return
		_stage._fx.spawn_sparks(point, color.lightened(0.6), 5, 23.0, 0.16)
		_stage._fx.spawn_streak(point, point + direction * 34.0, color.lightened(0.35), 0.21)
		return
	if ev.has("wind_projectile_id"):
		var direction := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
		var id := str(ev["wind_projectile_id"])
		_stage._wind_wall_dents[id] = {"flank": float(ev["wind_offset"]), "until": _stage._time + 0.22}
		_stage._fx.spawn_signature_scene("wind_shot_break", point, point + direction * 27.0, 22.0, 0.37, true)
		return
	var strong := bool(ev.get("heavy", false))
	var size := 1.25 if strong else 1.0
	_stage._fx.spawn_sparks(point, color.lightened(0.5), 7, 30.0 * size, 0.28)
	_stage._fx.spawn_ring(point, 3.0, 25.0 * size, Color.WHITE, 3.0 * size, 0.23)
	var reply := _stage._move_color(str(ev["reply_move_id"]))
	_stage._fx.spawn_ring(point, 7.0, 34.0 * size, color.lerp(reply, 0.5), 4.0, 0.30)


func on_attack_pattern_warning(ev: Dictionary) -> void:
	var id := str(ev["id"])
	if not _stage._tele.has(id):
		var life := float(ev["windup"])
		_stage._tele[id] = {"data": ev.duplicate(), "time_left": life, "sim_tl": life,
			"seen": false, "gone": false, "gone_t": 0.0}
	if ev.get("dash_trail", false) and ev.get("move_id") == "hoenn_leaf_dash":
		var at := _stage.to_display(ArenaStage._vec(ev["origin"]))
		var axis := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
		_stage._fx.spawn_signature_scene("leaf_trail_wait", at, at + axis * float(ev["length"]), float(ev["width"]), float(ev["windup"]), false, id)
	if ev.get("dash_trail", false) and ev.get("move_id") == "adventure_hoenn_shear_step":
		var actor = _stage._views.get(str(ev["unit_id"]))
		if actor != null:
			actor.shear_tint_left = 0.28
	if ev["pattern"] == "bomb":
		var owner = _stage._views.get(str(ev["unit_id"]))
		if owner != null:
			owner.on_attack_released(str(ev["move_id"]))


func show_followup_strike(ev: Dictionary) -> void:
	var owner = _stage._views.get(str(ev["unit_id"]))
	var move_id := str(ev["move_id"])
	if owner != null:
		owner.on_attack_released(move_id)
	var feet := _stage.to_display(ArenaStage._vec(ev["origin"]))
	var axis := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
	var from := feet - Vector2(0, ArenaStage.BODY_HEIGHT * _stage._body_vfx_scale(owner))
	var contact := _stage.to_display(ArenaStage._vec(ev["position"])) - Vector2(0, ArenaStage.BODY_HEIGHT)
	match str(ev["style"]):
		"pounce":
			_stage._fx.spawn_prim("speedlines", from - axis * 30.0, contact, Color("ffd68c"),
				{"n": 4, "len": 28.0, "life": 0.19}, 0.9)
			_stage._fx.spawn_hit_arc(contact, axis, 27.0, 4.0, Color("ffe5b6"), 0.23)
		"claw":
			var reach := float(_stage._attack_profile(str(ev["unit_id"]), move_id).get("reach", 96.0))
			_stage._fx.spawn_signature_scene("dragon_claw", from, from + axis * reach, reach, 0.47, true)
		"bite":
			if not bool(ev["hit"]):
				_stage._fx.spawn_signature_scene("jaw", contact, contact + axis * 20.0, 45.0, 0.30, true)
		"kick":
			var firm := bool(ev.get("hit", false))
			var heel := axis.rotated(-0.87)
			if owner != null:
				owner.play_return_kick(heel)
			_stage._fx.spawn_signature_scene("flame_heel" if firm else "flame_heel_air", contact - heel * 31.0, contact + heel * 24.0,
				26.0 if firm else 12.0, 0.41 if firm else 0.23, true)
			if firm:
				_stage._ground.impact(_stage.to_display(ArenaStage._vec(ev["position"])), 0.81)
		"flank_sting", "horn_shove", "pouch_reply", "rage_hook", "extra_jab":
			if ev["style"] == "rage_hook":
				if owner != null:
					owner.bear_paw_heat = 0.0
				_stage._fx.spawn_signature_scene("bear_charge_spent", from, contact, 27.0, 0.37, true)
				return
			if ev["style"] == "flank_sting" and move_id == "canon_poison_jab@beedrill":
				_stage._fx.spawn_signature_scene("bee_needle", from, contact, 16.0, 0.27, true, "", Color("f3a7f6"))
				return
			var pierce: bool = ev["style"] in ["flank_sting", "horn_shove"]
			var heavy: bool = ev["style"] in ["horn_shove", "rage_hook"]
			_stage._fx.spawn_signature_scene("pierce_trail" if pierce else "jab_trail", from, contact,
				36.0 if heavy else 23.0, 0.30 if heavy else 0.24, true, "", _stage._move_color(move_id).lightened(0.34))
		"throw_grip":
			if move_id == "adventure_horn_uppercut":
				_stage._fx.spawn_signature_scene("horn_lift", from, contact, 41.0, 0.32, true)
			elif move_id == "adventure_pincer_clamp":
				_stage._fx.spawn_signature_scene("pinsir_clamp", contact, contact + axis * 20.0, 43.0, 0.40, true)
			else:
				_stage._fx.spawn_hit_arc(contact, axis, 22.0, 4.5, Color("ffe09f"), 0.22)
				_stage._fx.spawn_hit_arc(contact, -axis, 22.0, 4.5, Color("ffb881"), 0.22)
		"throw_finish":
			var landing := _stage.to_display(ArenaStage._vec(ev["position"]))
			_stage._fx.spawn_streak(from, landing - Vector2(0, ArenaStage.BODY_HEIGHT * 0.5), Color("fff2c6"), 0.30)
			_stage._fx.spawn_signature_scene("toss_impact", landing, landing + axis * 24.0, 28.0, 0.42, true)
			_stage._ground.landing(landing, 32.0)


func show_attack_pattern(ev: Dictionary) -> void:
	var pattern := str(ev.get("pattern", ""))
	if pattern in ["breath", "shell_spin", "orbiting_blades"]:
		return
	_stage._tele.erase(str(ev.get("id", "")))
	var move_id := str(ev["move_id"])
	var col := _stage._move_color(move_id)
	var owner = _stage._views.get(str(ev["unit_id"]))
	if owner != null and (ev["pattern"] != "bomb" or ev.get("field") == "fire_vortex"):
		owner.on_attack_released(move_id)
	if ev.get("field") in ["fire_vortex", "sand_trap"]:
		return
	var feet := _stage.to_display(ArenaStage._vec(ev.get("origin", Vector2.ZERO)))
	var height := ArenaStage.BODY_HEIGHT * _stage._body_vfx_scale(owner)
	var origin := feet + Vector2(0.0, -height)
	var facing := _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.RIGHT)))
	var shape := str(ev.get("shape", "circle"))
	var reach := float(ev.get("length", 0.0))
	var impact_style := str(_stage._move(move_id).get("impact_fx", ""))
	match move_id:
		"adventure_cross_jabs", "adventure_alternating_jabs":
			var beat := int(ev.get("beat", 0))
			var heavy := bool(ev.get("finisher", false))
			var two_heights := move_id == "adventure_cross_jabs"
			var shoulder := facing.orthogonal() * (13.0 if beat % 2 == 0 else -13.0)
			var height_shift := Vector2(0, -13.0 if two_heights and beat >= 2 else 3.0)
			var start := origin + shoulder + height_shift
			var point := origin + facing * (reach * 0.91) + shoulder * 0.22 + height_shift
			_stage._fx.spawn_signature_scene("jab_beat", start, point, 24.0 if heavy else 14.0,
				0.26 if heavy else 0.20, true, "", Color("ffb979") if heavy else Color("fff0d2"))
			return
		"adventure_water_ribbon":
			var center := _stage.to_display(ArenaStage._vec(ev.get("center", ev["origin"])))
			var from: Vector2 = feet if ev.get("finisher", false) else center
			var to: Vector2 = center if ev.get("finisher", false) else feet
			_stage._fx.spawn_signature_scene("ribbon_backsplash" if ev.get("finisher", false) else "ribbon_wet_edge",
				from, to, 26.0, 0.31, true)
		"adventure_tidal_scissors":
			var heavy := bool(ev.get("finisher", false))
			var cross := -1.0 if heavy else 1.0
			var start := origin + facing.orthogonal() * (24.0 * cross)
			_stage._fx.spawn_signature_scene("tidal_scissor_blade", start, origin + facing * reach * 0.91,
				reach * (0.78 if heavy else 0.56), 0.40 if heavy else 0.23, true, "",
				Color("7adde8") if heavy else Color("b5f5fa"))
			return
		"canon_poison_jab@beedrill":
			var second := int(ev.get("beat", 0)) % 2 == 1
			var flank := facing.orthogonal() * (-12.0 if second else 12.0)
			var tint := Color("ffacd4") if second else Color("ddc3ff")
			_stage._fx.spawn_signature_scene("bee_needle", origin + flank, origin + facing * reach - flank * 0.23, 11.0, 0.19, true, "", tint)
			return
		"adventure_leek_riposte":
			var width := float(ev["half_angle"])
			_stage._fx.spawn_attack_sweep(origin, facing, reach, width, Color("c4f794"), false, true)
			_stage._fx.spawn_signature_scene("leek_edge", origin, origin + facing * reach, 15.0, 0.28, true)
			return
		"adventure_gravity_crush":
			_stage._fx.spawn_signature_scene("gravity_ring_uncoil", feet, feet + facing * 20.0, float(ev["radius"]), 0.43, true)
			return
		"adventure_elastic_snap":
			if owner != null:
				owner.stretch_elastic(facing)
			_stage._fx.spawn_signature_scene("elastic_whip", origin, origin + facing * reach * 0.92, 15.0, 0.34, true)
			return
		"johto_skarmory_steel_wing":
			_stage._fx.spawn_steel_wing(origin, facing, reach, float(ev["half_angle"]))
			return
		"johto_skarmory_body_press":
			_stage._fx.spawn_signature_scene("steel_chest_press", origin, origin + facing * reach, float(ev["width"]), 0.40, true)
			return
		"adventure_dread_seal":
			var at := _stage.to_display(ArenaStage._vec(ev["center"]))
			_stage._fx.spawn_signature_scene("dread_fold", at, at, float(ev["radius"]), 0.45, true)
			return
	if ev.get("dash_trail", false) and move_id == "hoenn_leaf_dash":
		_stage._fx.spawn_signature_scene("leaf_trail_rip", feet, feet + facing * reach, float(ev["width"]), 0.43, true)
		return
	if move_id == "adventure_hoenn_shear_step" and ev.get("dash_trail", false):
		_stage._fx.spawn_signature_scene("shear_open", feet, feet + facing * reach, float(ev["width"]), 0.38, true)
		return
	if move_id == "hoenn_crust_claw":
		_stage._fx.spawn_crust_sweep(origin, facing, reach, float(ev["half_angle"]))
		return
	if move_id == "adventure_gravity_crush":
		_stage._fx.spawn_signature_scene("gravity_release", feet, feet + facing, reach, 0.40, true)
		return
	if move_id == "johto_celebi_ancient_power" and pattern == "dart":
		_stage._fx.spawn_sparks(origin, Color("b0e9d8"), 5, 16.0, 0.22)
		return
	if ev.has("lob_spacing"):
		var radius := float(ev["radius"])
		for world_point in AttackPatterns.rock_lob_points(ev):
			var landing := _stage.to_display(world_point)
			_stage._fx.spawn_signature_scene("rock_lob_land", landing, landing + facing * 18.0, radius, 0.46, true)
		return
	match impact_style:
		"stone_barricade":
			_stage._fx.spawn_signature_scene("stone_barricade", feet, feet + facing * reach, reach, 0.40, true)
			return
		"paws_stomp":
			var paw := feet + facing * minf(17.0, reach * 0.34)
			_stage._fx.spawn_signature_scene("paws_stomp", paw, paw + facing * 24.0, reach, 0.48, true)
			_stage._ground.landing(paw, 23.0)
			return
		"downward_hammer":
			var target = _stage._views.get(str(owner.windup_target_id)) if owner != null else null
			var point := feet + facing * (reach * 0.63)
			if target != null and AttackPatterns.cone_depth({"origin": feet, "direction": facing, "length": reach,
					"half_angle": ev["half_angle"]}, target.position, target.radius) > 0.0:
				point = target.position
			_stage._fx.spawn_signature_scene("downward_hammer", point, point + facing * 26.0, 42.0, 0.39, true)
			_stage._ground.impact(point, 0.90)
			return
	if move_id == "hoenn_pressure_rain":
		_stage._fx.spawn_signature_scene("rain_band", feet, feet + facing * reach, float(ev["width"]), 0.49, true)
		return
	if shape == "rect":
		var width := float(ev["width"])
		_stage._fx.spawn_signature_scene("plate_sweep", feet, feet + facing * reach, width, 0.39, true)
		return
	if impact_style == "crush_jaw" and move_id in ["hoenn_jaw_sweep", "adventure_hoenn_jaw_grapple"]:
		var target = _stage._views.get(str(owner.windup_target_id)) if owner != null else null
		var contact := origin + facing * reach * 0.70
		var sweep := {"origin": feet, "direction": facing, "length": reach, "half_angle": ev["half_angle"]}
		if target != null and AttackPatterns.cone_depth(sweep, target.position, target.radius) > 0.0:
			contact = _stage._body(target)
		if move_id == "hoenn_jaw_sweep":
			_stage._fx.spawn_signature_scene("mawile_sweep", origin, contact, 43.0, 0.31, true)
		else:
			_stage._fx.spawn_signature_scene("mawile_bite", contact, contact + facing * 20.0, 43.0, 0.51, true)
		return
	if impact_style == "sky_talons":
		_stage._fx.spawn_signature_scene("sky_talons", origin, origin + facing * reach, float(ev["width"]), 0.49, true)
		return
	if impact_style == "fault_lock":
		_stage._ground.fissure(feet + facing * reach * 0.32, facing, reach * 0.72)
		return
	if move_id == "hoenn_spore_patch" and ev.get("spore_pop", false):
		return
	if pattern == "ribbon":
		var tip := feet + facing * reach
		var returning := bool(ev.get("finisher", false))
		_stage._fx.spawn_signature_scene("water_shear", tip if returning else feet, feet if returning else tip,
			34.0, 0.49 if returning else 0.42, true, "", Color("a4f7ff") if returning else Color("41ade7"))
		_stage._fx.spawn_streak(tip if returning else feet, feet if returning else tip, Color("d1fcff"), 0.30)
		return
	if pattern == "dart" and move_id == "johto_celebi_ancient_power":
		_stage._fx.spawn_streak(feet, feet + facing * reach, Color("bcfff1"), 0.37)
		_stage._fx.spawn_ring(feet, 7.0, 23.0, Color("a3efda"), 2.0, 0.3)
		return
	if impact_style in ["leek_edge", "rapid_cross", "tidal_scissor", "pincer_snap", "heavy_paw"]:
		var heavy := bool(ev.get("finisher", false)) or impact_style == "heavy_paw"
		var beat := int(ev.get("beat", 0))
		var edge := Color("b9f794") if impact_style == "leek_edge" else (Color("a9f4ff") if impact_style == "tidal_scissor" else col)
		var half := float(ev.get("half_angle", 0.82))
		if impact_style == "pincer_snap":
			for j in [-1.0, 1.0]:
				_stage._fx.spawn_hit_arc(origin + facing * reach * 0.71 + facing.orthogonal() * float(j) * 15.0, facing.rotated(float(j) * 0.57), 19.0, 3.2, edge.lightened(0.37), 0.24)
		else:
			_stage._fx.spawn_attack_sweep(origin, facing, reach, half if shape != "line" else 0.58, edge, heavy, beat % 2 == 1)
		if heavy:
			_stage._fx.spawn_sparks(origin + facing * reach * 0.72, edge.lightened(0.45), 7, 27.0, 0.26)
		return

	if move_id == "johto_steelix_iron_tail":
		_stage._fx.spawn_signature_scene("steelix_tail", origin, origin + facing * reach, reach, 0.43, true)
		return
	if impact_style == "head_rush":
		var heavy := bool(ev.get("finisher", false))
		var head := origin - Vector2(0.0, height * 0.44) + facing * 10.0
		_stage._fx.spawn_signature_scene("headbutt", head, head + facing * reach * (0.72 if heavy else 0.58),
			29.0 if heavy else 22.0, 0.27 if heavy else 0.21, true)
		return
	if impact_style == "short_throw":
		if move_id == "adventure_pincer_clamp":
			_stage._fx.spawn_signature_scene("pinsir_clamp", origin + facing * reach * 0.64,
				origin + facing * (reach * 0.64 + 19.0), 34.0, 0.19, true)
		else:
			_stage._fx.spawn_hit_arc(origin + facing * 26.0, facing, 19.0, 3.0, Color("ffe0a8"), 0.21)
		return
	if impact_style == "low_sweep":
		var heavy := bool(ev.get("finisher", false))
		var point := feet + facing * reach * 0.68
		_stage._fx.spawn_attack_sweep(feet - Vector2(0.0, 5.0), facing, reach, 0.81, col, heavy, heavy)
		if heavy:
			_stage._ground.impact(point, 0.72)
		return
	if impact_style in ["boxing_jab", "tandem_jab", "throw_fist", "needle_jab", "horn_drive", "steel_feathers", "plate_slam"] and pattern in AttackPatterns.CONTACT:
		var phase := int(ev.get("beat", 0))
		var heavy := bool(ev.get("finisher", false))
		var side := facing.orthogonal() * (9.0 if phase % 2 == 0 else -9.0) if pattern == "combo" else Vector2.ZERO
		var style := "jab_trail" if impact_style in ["boxing_jab", "tandem_jab", "throw_fist"] else "steel_gust" if impact_style == "steel_feathers" else "pierce_trail"
		var contact := origin + facing * reach + side
		_stage._fx.spawn_signature_scene(style, origin + side, contact, reach * (0.55 if heavy else 0.38), 0.28 if heavy else 0.19, true, "", col)
		return
	if pattern == "tail_wave":
		_stage._fx.spawn_signature_scene("tail_crash", feet, feet + facing * reach * float(ev["half_angle"]), reach, 0.52, true)
		_stage._ground.impact(feet + facing * reach * 0.68, reach / 82.0)
		return
	if pattern == "body_drop":
		var landing := _stage.to_display(ArenaStage._vec(ev["center"]))
		_stage._fx.spawn_signature_scene("body_impact", landing, landing + facing * 30.0, float(ev["radius"]), 0.46, true, "", Color("eeb984"))
		_stage._ground.landing(landing, float(ev["radius"]))
		_stage._camera_signature_impact(landing, [feet])
		return
	if pattern == "rebound_combo":
		var last := bool(ev.get("finisher", false))
		var across := facing.orthogonal() * (1.0 if int(ev.get("beat", 0)) % 2 == 0 else -1.0)
		_stage._fx.spawn_signature_scene("furret_footwork", feet - across * 17.0, feet + across * 22.0,
			22.0 if last else 13.0, 0.27 if last else 0.21, true, "",
			Color("ffd39e") if last else Color("ecdbad"))
		return
	if pattern == "copy_echo":
		var point := _stage.to_display(ArenaStage._vec(ev.get("center", ev["origin"])))
		_stage._fx.spawn_attack_sweep(origin, origin.direction_to(point - Vector2(0, height)), 49.0, 0.95, col, bool(ev.get("finisher", false)), int(ev.get("beat", 0)) % 2 == 1)
		return
	if move_id == "canon_dragon_claw@dragonite" and pattern == "cleave":
		_stage._fx.spawn_signature_scene("dragon_claw", origin, origin + facing * reach, reach, 0.49, true, "", Color("9a7bfc"))
		return
	if move_id == "johto_espeon_dazzling_gleam" and shape == "cone":
		var gem := _stage._beam_muzzle(owner, feet, facing)
		_stage._fx.spawn_signature_scene("espeon_gem_flash", gem, gem + facing * 17.0, 12.0, 0.23, true)
		_stage._fx.spawn_attack_sweep(feet - Vector2(0.0, height * 0.52), facing, reach,
			float(ev["half_angle"]), Color("ffc3ea"))
		return
	if move_id == "adventure_tail_rake":
		_stage._fx.spawn_signature_scene("water_dash", origin, origin + facing * reach, 45.0, 0.39, true)
	if ev["pattern"] == "beam":
		if ev.get("clash_retreat", false):
			return
		var hold := float(ev.get("clash_hold", 0.0))
		var tip := origin + facing * reach
		if hold > 0.0:
			tip = _stage.to_display(ArenaStage._vec(ev["clash_point"])) - Vector2(0, ArenaStage.BODY_HEIGHT)
		if hold <= 0.0 and move_id == "hoenn_wing_laser":
			origin = _stage._beam_muzzle(owner, feet, facing)
			tip = feet + facing * reach - Vector2(0, feet.y - origin.y)
			_stage._fx.spawn_signature_scene("latios_slice", origin, tip, float(ev["width"]), 0.24, true)
		elif hold <= 0.0 and move_id in ["johto_misdreavus_psybeam", "johto_suicune_aurora_beam"]:
			origin = _stage._beam_muzzle(owner, feet, facing)
			var ray := "phantom_ray" if move_id == "johto_misdreavus_psybeam" else "aurora_ray"
			_stage._fx.spawn_signature_scene(ray, origin, tip, float(ev["width"]), 0.40, true)
		elif hold <= 0.0 and move_id in ["canon_dragon_breath@gyarados", "canon_dragon_breath@dragonair", "johto_steelix_dragon_breath"]:
			origin = _stage._beam_muzzle(owner, feet, facing)
			tip = origin + facing * maxf(0.0, reach - (owner.radius * 0.32 if owner != null else 0.0))
			_stage._fx.spawn_signature_scene("dragon_breath", origin, tip, float(ev["width"]), 0.46, true, "", col)
		else:
			var zap := 0.26 if move_id == "curated_lapras_ice_beam" else 0.43
			_stage._fx.spawn_move_choreography("beam", origin, tip, col, float(ev["width"]) / 25.0, hold if hold > 0.0 else zap, hold > 0.0)
		_stage._fx.spawn_sparks(origin, col.lightened(0.5), 8, 36.0, 0.28)
	elif ev["pattern"] == "bomb":
		var center := _stage.to_display(ArenaStage._vec(ev["center"]))
		var radius := float(ev["radius"])
		if move_id == "adventure_time_seed":
			_stage._fx.spawn_signature_scene("time_seed_bloom", center, center, radius, 0.39, true)
			return
		_stage._fx.spawn_sparks(center + Vector2(0.0, -height * 0.5), col, 13, radius * 1.35, 0.36)
		_stage._fx.spawn_elemental_impact(str(_stage._move(move_id).get("type", "normal")), center, col, radius / 33.0, 0.37)
		_stage._ground.impact(center, radius / 40.0)
	elif shape == "line":
		_stage._fx.spawn_prim("speedlines", origin, origin + facing * reach, col.lightened(0.42),
			{"n": 5, "len": reach * 0.65, "life": 0.20}, 1.0)
		_stage._fx.spawn_streak(origin, origin + facing * reach, col, 0.28)
	elif shape == "circle":
		_stage._fx.spawn_attack_sweep(origin, facing, reach, 1.05, col)
		_stage._fx.spawn_attack_sweep(origin, -facing, reach, 1.05, col)
	else:
		var finisher := bool(ev.get("finisher", false))
		var beat := int(ev.get("beat", 0))
		_stage._fx.spawn_attack_sweep(origin, facing, reach, float(ev["half_angle"]), col, finisher, beat % 2 == 1)
		if finisher:
			var tip := origin + facing * reach * 0.76
			_stage._fx.spawn_sparks(tip, col.lightened(0.56), 5, 22.0, 0.21)


func show_whiff(v, at: Vector2, ev: Dictionary) -> void:
	var recovery := float(ev.get("recovery", 0.0))
	_stage._spawn_key("battle.fx.miss", {}, at + Vector2(0, -v.head_height()), Color("e3d8c8"), 29.0,
		clampf(recovery, 0.38, 0.70))
	if recovery > 0.0:
		v.recovery_cue_total = recovery
		v.recovery_cue_left = recovery


func show_melee_clash(ev: Dictionary) -> void:
	var first = _stage._views.get(str(ev.get("unit_id", "")))
	var reply = _stage._views.get(str(ev.get("target_id", "")))
	if first == null or reply == null:
		return
	var center := _stage.to_display(ArenaStage._vec(ev.get("position", Vector2.ZERO)))
	var axis := _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.RIGHT))).normalized()
	var impact: Vector2 = center - Vector2(0, (first.body_height() + reply.body_height()) * 0.5)
	var scale := (_stage._body_vfx_scale(first) + _stage._body_vfx_scale(reply)) * 0.5
	var gold := Color("fff0aa")
	var hold := float(ev.get("hold", 0.51))
	var beat := int(ev.get("beat", 1))
	var interval := float(ev.get("beat_seconds", 0.17))
	var first_color := _stage._move_color(str(ev.get("move_id", ""))).lightened(0.25)
	var reply_color := _stage._move_color(str(ev.get("reply_move_id", ""))).lightened(0.25)
	first.play_clash_strike(interval)
	reply.play_clash_strike(interval)
	var tilt := [0.55, -0.78, 0.10]
	var sweep := axis.rotated(float(tilt[clampi(beat - 1, 0, 2)]))
	var size := scale * (1.22 if beat == 3 else 1.0)
	if beat == 1:
		_stage._camera_interaction(center, 2, hold, [first.position, reply.position])
		_stage._spawn_key("battle.fx.clash", {}, impact - Vector2(0, 58.0 * scale), gold, 26.0)
	_stage._fx.spawn_hit_arc(impact, sweep, 31.0 * size, 4.5, first_color, interval, beat % 2 == 0)
	_stage._fx.spawn_hit_arc(impact, -sweep, 31.0 * size, 4.5, reply_color, interval, beat % 2 == 1)
	_stage._fx.spawn_clash_contact(impact, sweep, first_color, reply_color, interval, size * 1.12)


func clear_clash_presentation(ev: Dictionary) -> void:
	var clash_id := str(ev.get("clash_id", ""))
	_stage._beam_locks = _stage._beam_locks.filter(func(lock): return lock["event"].get("clash_id") != clash_id)
	for key in ["unit_id", "target_id"]:
		var actor = _stage._views.get(str(ev.get(key, "")))
		if actor != null:
			actor.clear_clash_pose()


func show_clash_result(ev: Dictionary) -> void:
	clear_clash_presentation(ev)
	var winner = _stage._views.get(str(ev["winner_id"]))
	var loser = _stage._views.get(str(ev["loser_id"]))
	if winner == null or loser == null:
		return
	var axis := _stage.dir_to_display(ArenaStage._vec(ev["finish_direction"]))
	var duration := float(ev.get("pose_seconds", 0.49))
	var color := _stage._move_color(str(ev["winner_move_id"])).lightened(0.38)
	var impact := _stage._body(loser)
	var won_beam: bool = ev.get("kind") == "beam"
	var point := _stage.to_display(ArenaStage._vec(ev["position"])) - Vector2(0, (winner.head_height() + loser.head_height()) * 0.38)
	if won_beam:
		var muzzle := _stage._beam_muzzle(winner, winner.position, axis)
		_stage._fx.spawn_signature_scene("clash_beam_break", muzzle, impact, 35.0, 0.42, true, "", color)
	else:
		_stage._fx.spawn_signature_scene("clash_blade_break", point, impact + axis * 14.0, 44.0, 0.32, true, "", color)
	_stage._fx.spawn_signature_scene("clash_victory", _stage._body(winner), winner.position, 23.0, duration, true)
	winner.on_clash_won(duration)
	loser.on_clash_lost(duration, axis)
	_stage._camera_interaction(loser.position, 4, 0.31, [winner.position, loser.position])


func on_damage(ev: Dictionary) -> void:
	if ev.get("move_id") == "hoenn_fault_heave" and int(ev.get("amount", 0)) > 0:
		var locked = _stage._views.get(str(ev.get("target_id", "")))
		if locked != null:
			var point: Vector2 = locked.position
			_stage._fx.spawn_signature_scene("fault_lock", point, point + Vector2.RIGHT * 20.0, 31.0, 0.68, true)
			_stage._ground.landing(point, 26.0)
	if ev.get("move_id") == "johto_misdreavus_psybeam" and int(ev.get("amount", 0)) > 0:
		var target = _stage._views.get(str(ev.get("target_id", "")))
		if target != null:
			var pose: Texture2D = target.current_texture()
			if pose != null:
				var axis := _stage.dir_to_display(ArenaStage._vec(ev.get("incoming", Vector2.RIGHT)))
				_stage._fx.spawn_spectral_echo(pose, target.posed_rect(pose, target.current_scale()), axis.orthogonal())
	if int(ev.get("amount", 0)) > 0:
		var braced = _stage._views.get(str(ev.get("target_id", "")))
		if braced != null and braced.shield_move_id == "adventure_den_brace":
			braced.bear_paw_heat = 2.1
	var stop := _start_hit_stop(ev)
	_stage._fx.spawn_hold = stop
	_stage._pfx.spawn_hold = stop
	_show_damage(ev)
	_stage._fx.spawn_hold = 0.0
	_stage._pfx.spawn_hold = 0.0


# Returns the time actually held: the longer of attacker and victim, after the limits in UnitView.
func _start_hit_stop(ev: Dictionary) -> float:
	if _stage.is_low_effects():
		return 0.0
	var v = _stage._views.get(str(ev.get("target_id", "")))
	if v == null:
		return 0.0
	if _stage._attack_profile(str(ev.get("source_id", "")), str(ev.get("move_id", ""))).get("kind") in UltimatePatterns.REGULAR_EFFECTS:
		return 0.0
	var t := ArenaStage.hit_stop_time(ev, str(_stage._move(str(ev.get("move_id", ""))).get("kind", "")))
	if t <= 0.0:
		return 0.0
	var held: float = v.hit_stop(t)
	var src = _stage._views.get(str(ev.get("source_id", "")))
	if src != null and src != v:
		held = maxf(held, src.hit_stop(t))
	return held


func _show_precise_move_impact(ev: Dictionary, victim, at: Vector2) -> void:
	var direction := _stage.dir_to_display(ArenaStage._vec(ev.get("incoming", Vector2.UP)))
	if direction.is_zero_approx():
		direction = Vector2.UP
	match str(ev["move_id"]):
		"hoenn_crust_claw":
			_stage._fx.spawn_signature_scene("crust_impact", at, at + direction * 19.0, 23.0, 0.34, true)
			_stage._ground.impact(victim.position, 0.72)
		"adventure_cinder_feathers":
			_stage._fx.spawn_signature_scene("cinder_split", at, at + direction * 17.0, 17.0, 0.32, true)
		"hoenn_wing_return":
			_stage._fx.spawn_hit_arc(at, direction, 22.0, 2.4, Color("ffb6cc"), 0.22)
		"johto_raikou_extreme_speed":
			_stage._fx.spawn_signature_scene("raikou_strike", at - direction * 20.0, at + direction * 25.0, 17.0, 0.28, true)
		"adventure_hoenn_shear_step":
			_stage._fx.spawn_hit_arc(at, direction, 22.0, 2.1, Color("a6faf1"), 0.21)
		"hoenn_wake_front":
			_stage._fx.spawn_signature_scene("deep_tide_break", victim.position, victim.position + direction * 21.0, 24.0, 0.36, true)
		"canon_water_pulse@blastoise":
			_stage._fx.spawn_signature_scene("pulse_fan_splash", at, at + direction * 21.0, 32.0, 0.36, true)
		"hoenn_flame_kick":
			var fighter = _stage._views.get(str(ev.get("source_id", "")))
			if fighter != null:
				fighter.return_kick_plant = UnitView.RETURN_KICK_TURN_TIME
			var foot: Vector2 = victim.position - direction * victim.radius * 0.85 - Vector2(0, 8)
			_stage._fx.spawn_signature_scene("flame_toe", foot - direction * 23.0, foot + direction * 17.0, 17.0, 0.25, true)
		"johto_skarmory_body_press":
			_stage._fx.spawn_signature_scene("steel_press_hit", at, at + direction * 22.0, 27.0, 0.30, true)
			_stage._ground.impact(victim.position, 0.68)
		"johto_skarmory_steel_wing":
			_stage._fx.spawn_hit_arc(at, direction, 25.0, 3.1, Color("e4fbff"), 0.21)


func _show_damage(ev: Dictionary) -> void:
	var target_id: String = str(ev.get("target_id", ""))
	var v = _stage._ensure_view(target_id)
	if v == null:
		return
	var amount: int = int(ev.get("amount", 0))
	var move_id: String = str(ev.get("move_id", ""))
	if bool(ev.get("periodic", false)):
		_stage._accumulate_periodic(ev, "damage")
		return
	var m := _stage._move(move_id)
	var element := str(m.get("type", "normal"))
	var col: Color = ArenaStage.TYPE_COLORS.get(element, Color.WHITE)
	var hit_pos: Vector2 = _stage._body(v)
	var kind: String = str(m.get("kind", ""))
	var source_id := str(ev.get("source_id", ""))
	var src = _stage._views.get(source_id)
	var pattern := str(_stage._attack_profile(source_id, move_id).get("kind", ""))
	if amount > 0 and (move_id in ["adventure_undertow_fang", "johto_feraligatr_crunch"] or m.get("impact_fx") == "fire_jaw"):
		var bite_axis: Vector2 = src.position.direction_to(v.position) if src != null else Vector2.UP
		var heavy_bite: bool = ev.get("followup_style") == "bite"
		var radius := 55.0 if heavy_bite else (48.0 if move_id == "adventure_undertow_fang" else 40.0)
		var entei := move_id == "johto_entei_fire_fang"
		var jaw := "entei_fire_jaw" if entei else ("undertow_jaw" if move_id == "adventure_undertow_fang" else "jaw")
		_stage._fx.spawn_signature_scene(jaw, hit_pos, hit_pos + bite_axis * 20.0,
			45.0 if entei else radius, 0.30 if entei or heavy_bite else 0.26, true)
		if m.get("impact_fx") == "fire_jaw":
			_stage._fx.spawn_sparks(hit_pos, Color("ff992f"), 7, 35.0, 0.29)
		if heavy_bite:
			_stage._fx.spawn_sparks(hit_pos, Color("fff4cf"), 7, 35.0, 0.19)
	var has_sweep := pattern in AttackPatterns.CONTACT
	if pattern in ["wave", "beam", "bomb"]:
		kind = "projectile"
	var contact := kind in AssetVfx.CONTACT_KINDS
	var compact_impact := kind in ArenaStage.BASIC_ATTACK_KINDS
	if src != null and not has_sweep and contact:
		src.on_attack_released(move_id)
	# Protect has its own visible barrier ripple, independent of hit decoration.
	if amount <= 0 and (bool(ev.get("protected", ev.get("blocked", false))) or v.protected):
		_status_fx.on_protect_blocked({"unit_id": target_id})
		return
	if move_id != "":
		var heavy := ArenaStage.is_heavy_hit(ev) or str(ev.get("followup_style", "")).ends_with("_clash_finish")
		v.on_damaged(heavy, v.position - src.position if src != null else Vector2.ZERO, compact_impact)
		# Pellets arriving together share decoration while each damage number is still drawn.
		var show_impact := not compact_impact or allow_basic_fx("hit:%s:%s:%s" % [source_id, target_id, move_id])
		var impact_style := str(m.get("impact_fx", ""))
		var wish_star := move_id == "hoenn_wish_scatter"
		var precise_impact := move_id in ["hoenn_crust_claw", "adventure_cinder_feathers", "hoenn_wing_return",
			"johto_raikou_extreme_speed", "adventure_hoenn_shear_step", "hoenn_wake_front", "canon_water_pulse@blastoise",
			"hoenn_flame_kick", "hoenn_flame_return", "johto_skarmory_steel_wing", "johto_skarmory_body_press",
			"adventure_elastic_snap", "adventure_volt_net", "adventure_flame_pounce", "adventure_dread_seal", "adventure_magnetic_marker"]
		if amount > 0 and precise_impact:
			_show_precise_move_impact(ev, v, hit_pos)
		if amount > 0 and wish_star:
			var axis := _stage.dir_to_display(ArenaStage._vec(ev.get("incoming", Vector2.UP)))
			_stage._fx.spawn_signature_scene("wish_star_break", hit_pos - axis * 7.0, hit_pos + axis * 18.0, 19.0, 0.29, true)
		var custom_impact := not impact_style.is_empty() or pattern == "tail_wave" or wish_star or precise_impact or move_id == "adventure_gravity_crush"
		if amount > 0 and show_impact and custom_impact:
			var axis: Vector2 = src.position.direction_to(v.position) if src != null else Vector2.UP
			match impact_style:
				"bullet_claw":
					_stage._fx.spawn_signature_scene("bullet_claw", hit_pos, hit_pos + axis * 40.0, 26.0, 0.21, true)
					_stage._fx.spawn_sparks(hit_pos, Color("fff1c8"), 7, 26.0, 0.18)
				"speed_hit", "wing_rush":
					_stage._fx.spawn_streak(hit_pos - axis * 30.0, hit_pos + axis * 28.0, Color("e3fffd"), 0.19)
					_stage._fx.spawn_hit_arc(hit_pos, axis, 27.0 if impact_style == "wing_rush" else 17.0, 4.0, Color("d1faf5"), 0.22)
				"needle_jab", "horn_drive", "horn_drill", "hook_fist":
					if not has_sweep:
						var style := "jab_trail" if impact_style == "hook_fist" else "pierce_trail"
						_stage._fx.spawn_signature_scene(style, hit_pos - axis * 31.0, hit_pos + axis * 13.0, 19.0, 0.21, true, "", col)
					_stage._fx.spawn_sparks(hit_pos, col.lightened(0.57), 5, 25.0, 0.20)
				"poison_splinter":
					_stage._fx.spawn_hit_arc(hit_pos, axis, 14.0, 3.0, col.lightened(0.51), 0.16)
				"bubble_burst":
					_stage._fx.spawn_ring(hit_pos, 5.0, 26.0, Color("cdf4ff"), 3.1, 0.28)
					_stage._fx.spawn_sparks(hit_pos, Color("a2e5f8"), 6, 32.0, 0.23)
				"water_jet_rush":
					_stage._fx.spawn_signature_scene("water_jet_rush", hit_pos - axis * 21.0, hit_pos + axis * 32.0, 39.0, 0.32, true)
				_:
					if pattern == "tail_wave":
						_stage._fx.spawn_sparks(hit_pos, Color("c6f7ff"), 10, 37.0, 0.31)
		if kind != "signature" and show_impact and not custom_impact:
			var recipe: Array = MOVE_IMPACT_ACCENTS.get(move_id, [])
			if amount > 0 and not recipe.is_empty():
				var axis := _stage.dir_to_display(ArenaStage._vec(ev.get("incoming", Vector2.ZERO))).normalized()
				if axis.is_zero_approx() and src != null:
					axis = (v.position - src.position).normalized()
				_stage._spawn_move_accent(recipe, hit_pos, axis, col)
			var pid := _stage.get_vfx_profile_id(move_id)
			var dctx := _stage._ctx(src if src != null else v, v)
			var body_k := _stage._body_vfx_scale(src)
			dctx["basic_attack"] = compact_impact
			dctx["k"] = (0.82 if heavy else 0.7) * body_k if compact_impact else _stage._regular_vfx_scale(move_id, src)
			var effects := _stage._play_phase(pid, "impact", dctx)
			if compact_impact:
				if effects == 0:
					_stage._fx.spawn_elemental_impact(element, hit_pos, col, float(dctx["k"]), ArenaStage.BASIC_HIT_FX_LIFE)
				if amount > 0:
					_basic_directional_impact(pid, m, src, v, hit_pos, col, body_k, contact)
	if bool(ev.get("shielded", v.shield_left > 0.0)) and amount > 0:
		var side := -_stage.dir_to_display(ArenaStage._vec(ev.get("incoming", Vector2.ZERO)))
		if side.is_zero_approx():
			side = v.position.direction_to(src.position) if src != null else -SpriteLibrary.dir_vector(v.dir)
		v.shield_hit_side = side if not side.is_zero_approx() else Vector2.UP
		v.shield_hit_left = 0.17
	var eff: float = float(ev.get("effectiveness", 1.0))
	var damage_color := _stage._damage_number_color(str(ev.get("source_id", "")), eff)
	var base: Vector2 = _stage._body(v, 2.2)
	var big := 1.25 if kind == "signature" else 1.0
	if str(ev.get("status", "")) in ["burn", "poisoned", "poison"] or (move_id == "" and str(ev.get("source_id", "")) == ""):
		# Damage over time uses small orange numbers.
		if _stage._show_tick_feedback(ev, "damage"):
			_stage._spawn_raw(str(amount), base, damage_color, 28.0)
		return
	var crit: bool = bool(ev.get("critical", false))
	if crit:
		# A critical adds a gold label and a star; the number keeps the colour of the attacker's team.
		if _ult_fx.signature_scene(move_id, src) != "cross_cut":
			_stage._fx.spawn_crit(hit_pos, ArenaStage.CRIT_COLOR, v.scale_shown)
		_stage._spawn_raw(str(amount), base, damage_color.lightened(0.12), 60.0 * big)
		_stage._spawn_key("battle.fx.crit", {}, base + Vector2(0, -30), Color("fff1a8"), 34.0, 1.1)
	elif eff > 1.01:
		_stage._spawn_raw(str(amount), base, damage_color, 54.0 * big)
	elif eff < 0.99:
		_stage._spawn_raw(str(amount), base, damage_color, 32.0 * big)
	else:
		_stage._spawn_raw(str(amount), base, damage_color, 42.0 * big)
	if not crit and eff > 1.01:
		_stage._spawn_key("battle.fx.super", {}, base + Vector2(0, -26 - (30 if crit else 0)), Color("ffe08a"), 28.0)
	elif not crit and eff < 0.99:
		_stage._spawn_key("battle.fx.resist", {}, base + Vector2(0, -20 - (30 if crit else 0)), Color("c3ccd2"), 22.0)
	# Terrain bonus note under the number.
	var tm: float = float(ev.get("terrain_multiplier", 1.0))
	if not crit and is_equal_approx(eff, 1.0) and tm > 1.01:
		_stage._spawn_key("battle.fx.field_up", {}, base + Vector2(0, 14), ArenaStage.TERRAIN_COLORS.get(_stage._sim_terrain(), Color.WHITE), 22.0)
	elif not crit and is_equal_approx(eff, 1.0) and tm < 0.99:
		_stage._spawn_key("battle.fx.field_down", {}, base + Vector2(0, 14), Color("c3ccd2"), 22.0)


func allow_basic_fx(key: String) -> bool:
	if _stage._time - float(_stage._basic_fx_times.get(key, -1.0)) < BASIC_FX_INTERVAL:
		return false
	if _stage._basic_fx_times.size() >= 128:
		_stage._basic_fx_times.clear()
	_stage._basic_fx_times[key] = _stage._time
	return true


func _basic_directional_impact(pid: String, move: Dictionary, src, v, pos: Vector2, col: Color,
		body_scale: float, contact: bool) -> void:
	if _stage.is_low_effects():
		return
	var incoming: Vector2 = (v.position - src.position).normalized() if src != null else Vector2.UP
	if incoming.is_zero_approx():
		incoming = Vector2.UP
	if contact:
		var force := clampf(float(move.get("power", 0.0)) / 18.0, 0.72, 1.18) * body_scale
		_stage._fx.spawn_hit_arc(pos, incoming, 21.0 * force, 3.6 + 3.0 * force, col, 0.19, int(_stage._time * 60.0) % 2 == 0)
		if is_dash_move(move, pid):
			dash_dust(v.position, incoming, _stage._body_vfx_scale(v), false)
	elif move.get("type", "") != "grass":
		_stage._fx.spawn_prim("speedlines", pos, pos + incoming * 14.0 * body_scale, col.lightened(0.24),
			{"n": 2, "len": 12.0, "life": 0.13}, body_scale)


# Dash moves, plus melee moves whose cast leaves afterimages. Speed boosts that deal no damage do not count.
func is_dash_move(m: Dictionary, pid: String) -> bool:
	var kind := str(m.get("kind", ""))
	if kind == "dash":
		return true
	if kind != "melee" or float(m.get("power", 0.0)) <= 0.0:
		return false
	for item in _stage.get_vfx_library().phase_specs(pid, "cast", false):
		if item is Dictionary and str(item.get("p", "")) == "afterimage":
			return true
	return false


# kick = push-off against the run direction; otherwise dust scatters on impact. One puff per cell per DUST_INTERVAL.
func dash_dust(feet: Vector2, run: Vector2, k: float, kick: bool) -> void:
	if _stage.is_low_effects():
		return
	var key := "dust:%d:%d" % [roundi(feet.x / 32.0), roundi(feet.y / 32.0)]
	if _stage._time - float(_stage._ground_asset_times.get(key, -10.0)) < DUST_INTERVAL:
		return
	if _stage._ground_asset_times.size() > 64:
		_stage._ground_asset_times.clear()
	_stage._ground_asset_times[key] = _stage._time
	_stage._ground_assets.spawn_dust(feet, run, 60.0 * k, ArenaStage.DUST_COLOR, kick, 0.42 if kick else 0.5)
