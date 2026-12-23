extends RefCounted

# Turns the events of an ultimate (charge, resolve, pulses, cancel and follow-up interactions) into one-shot effects.
# Lasting shapes are drawn by ultimate_painter.gd.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const UltimateFx := preload("res://scripts/view/ultimate_fx.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const NatureShapes := preload("res://scripts/view/nature_shapes.gd")

const ULTIMATE_PULSE_ACCENTS := {
	"canon_overheat": ["fox_sparks", 76.0, 0.67],
	"canon_power_gem": ["psychic_shards", 79.0, 0.60],
	"canon_sludge_wave": ["mud_fan", 79.0, 0.64],
	"johto_furret_hyper_voice": ["sound_rings", 76.0, 0.62],
	"johto_quagsire_earth_power": ["ground_split", 64.0, 0.53],
	"johto_tyranitar_stone_edge": ["ground_split", 73.0, 0.54],
	"johto_ho_oh_sacred_fire": ["fox_sparks", 82.0, 0.71],
}
const BIG_TEXT_LIFE := 1.0
# Family -> [shake on resolve, shake per pulse], times SHAKE_AMP. Healing and guarding flash without shaking.
const ULT_SHAKE := {"slam": [1.3, 0.7], "blast": [1.0, 0.45], "beam": [0.8, 0.3], "storm": [0.6, 0.25], "heal": [0.0, 0.0], "guard": [0.0, 0.0]}

var _stage: ArenaStage
var _ult_fx: UltimateFx


func _init(p_stage: ArenaStage, ult_fx: UltimateFx) -> void:
	_stage = p_stage
	_ult_fx = ult_fx


func on_ultimate_pattern_interrupted(ev: Dictionary) -> void:
	var caster = _stage._views.get(str(ev.get("unit_id", "")))
	if caster != null:
		var interrupted_move := str(ev.get("move_id", ""))
		_show_cast_break(caster, interrupted_move, _stage._body(caster))
		if interrupted_move == "johto_houndoom_inferno@houndoom":
			var axis := SpriteLibrary.dir_vector(caster.dir)
			var at: Vector2 = caster.position
			_stage._fx.spawn_signature_scene("inferno_snuffed", at, at + axis * 47.0, 28.0, 0.40, true)
		elif interrupted_move == "hoenn_vanishing_beam":
			var origin: Vector2 = _stage._body(caster)
			var facing := SpriteLibrary.dir_vector(caster.dir)
			_stage._fx.spawn_signature_scene("beam_glass_break", origin, origin + facing * 30.0, 35.0, 0.42, true)


func _cast_signature_scene(caster, target: Vector2, style: String, windup: float, id: String) -> void:
	var at: Vector2 = _stage._body(caster)
	var length: float = caster.position.distance_to(target)
	if style in ArenaStage.CURATED_SIGNATURE_SCENES and style != "pincer_toss":
		return
	if style in ["sky_bolt", "venom_splash", "surround", "eruption_columns", "sludge_crest", "heat_front", "stone_teeth",
			"earth_heave", "sacred_feather", "voice_pressure", "psychic_lift", "sunlight", "prism_pulse", "moon_edge", "crescent_dive"]:
		return # The ground warning defines where this attack will hit.
	if style in ["flare_charge", "flare_burst"]:
		var direction: Vector2 = caster.position.direction_to(target)
		var size := 22.0 if style == "flare_burst" else 32.0
		_stage._fx.spawn_signature_scene("flare_windup", caster.position, caster.position + direction * 40.0, size, windup, false, id)
		return
	if style == "electric_cannon":
		var direction: Vector2 = caster.position.direction_to(target)
		_stage._fx.spawn_signature_scene("electric_cannon", at, at + direction * 38.0, 36.0, windup, false, id)
		return
	if style in ["seismic_toss", "pincer_toss"]:
		var aim: Vector2 = caster.position.direction_to(target)
		_stage._fx.spawn_signature_scene("toss_charge", at, at + aim * 40.0, 35.0, windup, false, id)
	elif style == "cross_cut":
		var direction: Vector2 = caster.position.direction_to(target)
		if direction.is_zero_approx():
			direction = SpriteLibrary.dir_vector(caster.dir)
		_stage._fx.spawn_signature_scene(style, at, at + direction * 40.0, 32.0, windup, false, id)
	elif style in ["mew", "mewtwo"]:
		_stage._fx.spawn_signature_scene(style, target, target, 84.0, windup, false, id)
		_stage._fx.spawn_ring(caster.position, 17.0, 32.0, Color("bc9aeb"), 2.0, minf(0.55, windup), 0.42)
	else:
		var end: Vector2 = at + caster.position.direction_to(target) * minf(length, 45.0)
		_stage._fx.spawn_signature_scene(style, at, end, 36.0, windup, false, id)
		_stage._fx.spawn_ring(caster.position, 20.0, 36.0, _stage._move_color(str(caster.windup_move_id)), 3.0, minf(0.6, windup), 0.42)


func _resolve_signature_scene(style: String, move_id: String, caster, focus: Vector2, geometry: Dictionary, hits: Array) -> void:
	var from := _stage.to_display(ArenaStage._vec(geometry.get("origin", Vector2.ZERO)))
	var dir := _stage.dir_to_display(ArenaStage._vec(geometry.get("direction", Vector2.UP)))
	var col := _stage._move_color(move_id)
	var size := float(geometry.get("radius", 84.0))
	match style:
		"electric_cannon":
			var muzzle := _stage._beam_muzzle(caster, from, dir)
			_stage._fx.spawn_sparks(muzzle, Color("fff49d"), 11, 43.0, 0.28)
			_ult_fx.ult_kick(0.39, 0.0, col, true)
		"sweep_beam":
			if not geometry.get("clash_retreat", false):
				_stage._fx.spawn_sparks(_stage._beam_muzzle(caster, from, dir), col.lightened(0.45), 5, 24.0, 0.22)
		"fire":
			_stage._fx.spawn_signature_scene("fire", from - Vector2(0, ArenaStage.BODY_HEIGHT), focus - Vector2(0, 8.0), size, 0.46, true)
			_ult_fx.ult_hit_stop(hits)
			_ult_fx.ult_kick(0.51, 0.0, col, true)
		"water":
			var end := from + dir * float(geometry.get("length", 320.0))
			if geometry.has("clash_point"):
				end = _stage.to_display(ArenaStage._vec(geometry["clash_point"]))
			if caster != null:
				caster.signature_recoil = -dir * 12.0
			_stage._fx.spawn_signature_scene("water", from - Vector2(0, ArenaStage.BODY_HEIGHT), end - Vector2(0, ArenaStage.BODY_HEIGHT),
				float(geometry.get("width", 76.0)), float(geometry.get("clash_hold", 0.56)), true)
			_signature_water_hits(hits, dir, col)
			_ult_fx.ult_kick(0.48, 0.0, col, true)
		"sacred_feather":
			_stage._fx.spawn_signature_scene("phoenix_brand", focus, focus + dir, size, 0.59, true)
		"cross_cut":
			var center := focus - Vector2(0, ArenaStage.BODY_HEIGHT)
			_stage._fx.spawn_signature_scene(style, center, center + dir * 40.0, size * 1.38, 0.40, true)
			if not hits.is_empty():
				_stage._fx.spawn_sparks(center, Color("fff1d8"), 3, 11.0, 0.17)
			_ult_fx.ult_hit_stop(hits)
			_ult_fx.ult_kick(0.30 if not hits.is_empty() else 0.13, 0.0, col, true)
		"mew", "mewtwo":
			_stage._fx.spawn_sparks(focus, col.lightened(0.4), 5, 26.0, 0.26)
	_ult_fx.ult_note("resolve", str(_stage._move(move_id).get("ultimate_pattern", "")), style, 1)
	var title_at: Vector2 = caster.position + Vector2(0, 24) if style == "cross_cut" and caster != null else focus + Vector2(0, -60)
	_stage._spawn_key("battle.fx.move_shout", {"move": _stage._move_ref(move_id)}, title_at, col.lightened(0.35), 36.0)


func _pulse_signature_scene(style: String, move_id: String, ev: Dictionary, focus: Vector2) -> void:
	var col := _stage._move_color(move_id)
	var hits: Array = ev.get("hit_ids", [])
	var radius := float(ev.get("radius", 84.0))
	var dir := _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.UP)))
	var source: Array[Vector2] = []
	if ev.has("origin"):
		source.append(_stage.to_display(ArenaStage._vec(ev["origin"])))
	var scene_beat := int(ev.get("pulse", 0))
	match move_id:
		"hoenn_crescent_dive":
			if not hits.is_empty():
				_stage._fx.spawn_signature_scene("dive_impact", focus, focus + dir * 26.0, radius, 0.46, true)
				_stage._ground.landing(focus, radius * 0.88)
			return
		"hoenn_prism_bloom":
			_stage._fx.spawn_signature_scene("prism_pulse", focus, focus + dir * 25.0, radius, 0.47, true, "",
				Color("f2c9f9") if scene_beat == 0 else Color("b4e1fd"))
			return
		"hoenn_flood_break":
			_stage._fx.spawn_signature_scene("flood_break_surf", focus, focus + dir * 33.0, radius, 0.52, true, "",
				Color("97d9e2") if scene_beat < 2 else Color("e5fded"))
			_stage._ground.wake(focus - dir * radius * 0.73, focus, radius * 0.62)
			return
		"hoenn_eclipse_edge":
			var edge := dir if not dir.is_zero_approx() else Vector2.RIGHT
			_stage._fx.spawn_signature_scene("absol_moon_edge", focus - edge * radius * 0.71, focus + edge * radius * 0.77,
				radius * (0.53 if scene_beat == 0 else 0.83), 0.30 if scene_beat == 0 else 0.46, true)
			return
	if style in ArenaStage.CURATED_SIGNATURE_SCENES and style not in ["cloud_echo", "ground_whiteout", "whiteout", "rescue_wings"] and not hits.is_empty() and (
			style in ["boulder_roll", "leek_dive", "horn_charge", "pincer_toss"] or int(ev.get("pulse", 0)) >= 2):
		_stage._camera_signature_impact(focus, source)

	match style:
		"wishfall":
			var sites = ev.get("star_sites", [])
			if not sites.is_empty():
				for site in sites:
					var at := _stage.to_display(ArenaStage._vec(site))
					_stage._fx.spawn_signature_scene("wishfall_shard", at, at, float(ev["star_radius"]), 0.38, true)
			else:
				_stage._fx.spawn_signature_scene("wishfall_burst", focus, focus, radius, 0.62, true)
				_stage._ground.impact(focus, 0.85)
				if not hits.is_empty():
					_stage._camera_signature_impact(focus, source)
			return
		"cloud_echo":
			var radius_of_funnel := float(ev.get("funnel_radius", 37.0))
			for site in ev.get("funnel_centers", []):
				var ground := _stage.to_display(ArenaStage._vec(site))
				_stage._fx.spawn_signature_scene("cloud_echo", ground, ground + Vector2.UP * 18.0, radius_of_funnel, 0.47, true)
			for uid in ev.get("healed_ids", []):
				var healed = _stage._views.get(str(uid))
				if healed != null:
					_stage._fx.spawn_plus(_stage._body(healed), Color("c2ebac"), 3, 0.55)
			_ult_fx.ult_note("pulse", "healing", style, ev.get("funnel_centers", []).size())
			return
		"silver_wingbeat":
			_stage._fx.spawn_signature_scene(style, focus, focus + dir * 36.0, radius, 0.47, true)
		"boulder_roll":
			_stage._fx.spawn_debris(focus, Color("dda776"), 9, 0.48)
			_stage._fx.spawn_ring(focus, 7.0, radius * 1.55, Color("ffc994"), 4.0, 0.36)
			_stage._ground.landing(focus, radius * 1.32)
		"leek_dive", "horn_charge":
			var sharp := style == "horn_charge"
			var high := focus - Vector2(0, 11 if sharp else 21)
			_stage._fx.spawn_signature_scene("pierce_trail" if sharp else "steel_gust", high - dir * 26.0, high + dir * 41.0,
				radius * 1.4, 0.37, true, "", Color("ffe79d") if sharp else Color("c4ff9d"))
			_stage._fx.spawn_hit_arc(high, dir, radius * 1.08, 3.0, Color("ffffe9"), 0.29)
		"fire_glyph":
			var beat := int(ev.get("pulse", 0))
			_stage._fx.spawn_signature_scene("fire_glyph", focus, focus + Vector2.UP * 20.0, radius, 0.55, true,
				"", Color("ffc066") if beat < 2 else Color("fff6b1"))
			if beat == 2:
				_stage._ground.impact(focus, 1.25)
		"fire_bloom":
			var beat := int(ev.get("pulse", 0))
			_stage._fx.spawn_signature_scene("eruption_column", focus, focus - Vector2(0, radius * 1.35), radius * 0.80, 0.45, true, "", Color("ff794d"))
			_stage._fx.spawn_ring(focus, radius * 0.15, radius, Color("ffcb75"), 3.1, 0.39)
			if beat >= 2:
				_stage._ground.impact(focus, 1.05)
		"galloping_fire", "magma_pillars":
			if style == "galloping_fire":
				var final := int(ev.get("pulse", 0)) == 2
				_stage._fx.spawn_signature_scene("gallop_hooves", focus, focus + dir * 32.0, radius,
					0.51 if final else 0.31, true, "", Color("fff0b8") if final else Color("ffad62"))
				if final:
					_stage._ground.landing(focus, radius)
			else:
				_stage._fx.spawn_signature_scene("eruption_column", focus, focus + Vector2.UP * radius * 3.0,
					radius * 0.90, 0.58, true, "", Color("ff5132"))
				_stage._ground.fissure(focus, dir, radius)
		"rescue_wings":
			var closing := int(ev.get("pulse", 0)) == 1
			_stage._fx.spawn_signature_scene("rescue_wings_fold" if closing else "rescue_wings_open", focus, focus + dir, radius, 0.48, true)
		"ground_whiteout":
			var freezing_beat := int(ev.get("pulse", 0)) == 2
			_stage._fx.spawn_signature_scene("ground_whiteout_hit", focus, focus + dir, radius, 0.38, true, "",
				Color("e6fcff") if freezing_beat else Color("9bd7f7"))
		"whiteout":
			var beat := int(ev.get("pulse", 0))
			for i in 6:
				var landing := focus + NatureShapes.whiteout_site(radius, beat, i)
				_stage._fx.spawn_signature_scene("whiteout_icefall", landing, landing + Vector2.UP * 20.0, 16.0 + 2.0 * float(i % 3), 0.33, true)
			_stage._fx.spawn_ring(focus, radius * 0.91, radius, Color("e0f6ff"), 2.3, 0.28)
			if beat == int(_stage._move(move_id).get("pulse_count", 4)) - 1 and not hits.is_empty():
				_stage._camera_signature_impact(focus, source)
		"wing_lightning", "thunder_crown":
			var beat := int(ev.get("pulse", 0))
			var crown := style == "thunder_crown"
			_stage._fx.spawn_signature_scene("sky_bolt", focus, focus - Vector2(0, 118.0 + beat * 13.0),
				radius * (1.17 if beat == 2 else 0.84), 0.36 if beat == 2 else 0.27, true, "", Color("fff4a3") if crown else Color("f7f39d"))
			if crown:
				for sign_side in [-1.0, 1.0]:
					var tip := focus + Vector2(float(sign_side) * radius * 0.73, 0.0)
					_stage._fx.spawn_streak(focus - Vector2(0, 27), tip, Color("fff38e", 0.56), 0.29)
			_stage._fx.spawn_ring(focus, radius * 0.16, radius, Color("ffe188", 0.78), 2.1, 0.31)
		"ice_skater":
			var beat := int(ev.get("pulse", 0))
			var high := focus - Vector2(0, 12.0)
			var axis := dir.rotated(0.47 if beat % 2 else -0.47)
			_stage._fx.spawn_attack_sweep(high, axis, radius, 1.45, Color("a9e5ff") if beat < 2 else Color("e9fcff"), beat == 2, beat % 2 == 1)
			var scrape := axis.orthogonal() * (18.0 if beat < 2 else 29.0)
			_stage._fx.spawn_signature_scene("ice_skate_scratch", focus - scrape, focus + scrape, radius * 0.66,
				0.36 if beat < 2 else 0.49, true)
			_stage._fx.spawn_streak(high - dir * 32.0, high, Color("c7ebff", 0.68), 0.31)
		"paw_crescendo":
			var beat := int(ev.get("pulse", 0))
			var side := dir.orthogonal() * radius * 0.31
			var centers := [focus - side, focus + side] if beat == 2 else [focus + side * (-1.0 if beat == 0 else 1.0)]
			for point in centers:
				_stage._fx.spawn_signature_scene("hammer_fist", point, point + dir * 20.0, radius * 0.68, 0.37, true, "", Color("eabb85"))
			_stage._ground.impact(focus, 1.28 if beat == 2 else 0.68)
		"precipice_blade":
			_stage._fx.spawn_signature_scene("precipice_shatter", focus, focus + dir * 30.0, radius, 0.73, true)
			_stage._ground.fissure(focus, dir, radius * 1.08)
			_stage._ground.impact(focus, 1.4)
			if not hits.is_empty():
				_stage._camera_signature_impact(focus, source)
		"tidal_crest":
			_stage._fx.spawn_signature_scene("water_shear", focus, focus + dir * 33.0, 22.0, 0.34, true, "", Color("a3eafd"))
		"phoenix_crest":
			_stage._fx.spawn_signature_scene("flare_contact", focus, focus + dir * 23.0, 31.0, 0.36, true, "", Color("ff9d50"))
		"pincer_toss":
			_stage._fx.spawn_signature_scene("toss_impact", focus, focus + dir * 29.0, 52.0, 0.45, true)
			_stage._ground.landing(focus, 52.0)

		"sludge_crest", "heat_front":
			_stage._fx.spawn_signature_scene(style, focus, focus + dir * 30.0, 29.0, 0.38, true)
		"stone_teeth":
			_stage._fx.spawn_signature_scene(style, focus, focus + dir * 32.0, radius, 0.57, true)
			_stage._ground.fissure(focus, dir, radius)
			if not hits.is_empty():
				_stage._camera_signature_impact(focus, source)
		"sacred_feather":
			_stage._fx.spawn_signature_scene("phoenix_bloom", focus, focus + Vector2.UP, radius, 0.76, true)
			_stage._ground.impact(focus, 0.94)
			if not hits.is_empty():
				_stage._camera_signature_impact(focus, source)
		"earth_heave", "psychic_lift":
			if move_id in ["canon_earthquake@nidoking", "johto_quagsire_earth_power@quagsire"]:
				var scene := "mud_heave" if move_id.begins_with("johto_") else "rock_heave"
				_stage._fx.spawn_signature_scene(scene, focus, focus + dir * 32.0, radius, 0.59, true)
				_stage._ground.impact(focus, 0.84 if scene == "mud_heave" else 1.19)
				if not hits.is_empty():
					_stage._camera_signature_impact(focus, source)
				return
			if _stage._move(move_id).get("compression", false):
				var beat := int(ev.get("pulse", 0))
				match beat:
					0:
						_stage._fx.spawn_ring(focus, radius * 0.55, radius * 1.18, Color("a7f6ff"), 3.6, 0.39)
					1:
						_stage._fx.spawn_signature_scene("compression_fold", focus, focus, radius, 0.37, true)
					2:
						_stage._fx.spawn_signature_scene("psychic_lift", focus, focus, radius, 0.53, true, "", Color("f79f88"))
						_stage._fx.spawn_ring(focus, radius * 0.18, radius * 1.10, Color("ffcfad"), 4.5, 0.38)
						_stage._ground.impact(focus, 1.26)
						if not hits.is_empty():
							_stage._camera_signature_impact(focus, source)
				return
			_stage._fx.spawn_signature_scene(style, focus, focus + dir * 32.0, radius, 0.57, true)
			_stage._ground.impact(focus, 1.16)
			_stage._camera_signature_impact(focus, source)
		"voice_pressure":
			var actor = _stage._views.get(str(ev.get("unit_id", "")))
			var heading := SpriteLibrary.dir_vector(actor.dir) if actor != null else dir
			_stage._fx.spawn_signature_scene(style, focus, focus + heading * 35.0, radius, 0.34, true)
		"sunlight":
			var flower = _stage._views.get(str(ev.get("unit_id", "")))
			var petal: Vector2 = _stage._body(flower, 1.2) if flower != null else focus - Vector2(0, ArenaStage.BODY_HEIGHT)
			_stage._fx.spawn_signature_scene("sun_petal_wave", focus, petal, radius, 0.53, true)
			for target_id in hits:
				var target = _stage._views.get(str(target_id))
				if target != null:
					var contact := _stage._body(target)
					_stage._fx.spawn_hit_arc(contact, focus.direction_to(target.position), 21.0, 4.0, Color("ecff9a"), 0.22)
			return

		"eruption_columns":
			var first := int(ev.get("pulse", 0)) == 0
			var split := dir.orthogonal() * radius * 0.48
			for point in [focus - split, focus, focus + split]:
				var center_vent: bool = point == focus
				var size := radius * (0.82 if center_vent else 0.49) * (1.0 if first else 0.73)
				_stage._fx.spawn_signature_scene("eruption_column", point, point + Vector2.UP * size * 2.55, size, 0.52 if first else 0.35, true, "", col)
			_stage._ground.impact(focus, 1.10 if first else 0.59)
		"flare_charge":
			_stage._fx.spawn_signature_scene("flare_contact", focus, focus + dir * 55.0, radius, 0.41, true, "", col)
			_stage._camera_signature_impact(focus, source)
		"flare_burst":
			_stage._fx.spawn_signature_scene("flare_contact", focus, focus + dir * 30.0, radius * 2.15, 0.52, true, "", Color("ff7448"))
			_stage._fx.spawn_ring(focus, 6.0, radius * 2.4, Color("ffc373"), 4.0, 0.35)
			_stage._ground.impact(focus, 1.0)
			_stage._camera_signature_impact(focus, source)
		"needle_charge", "steel_dive":
			var at := focus - Vector2(0.0, ArenaStage.BODY_HEIGHT * 0.65)
			var scene := "cross_echo" if style == "needle_charge" else "steel_gust"
			_stage._fx.spawn_signature_scene(scene, at, at + dir * 62.0, radius * 1.55, 0.37, true, "", col)
			_stage._fx.spawn_sparks(at, col.lightened(0.6), 8, 33.0, 0.22)
			if not hits.is_empty():
				_stage._camera_signature_impact(focus, source)
		"tandem_fists":
			var second := int(ev.get("pulse", 0)) == 1
			var striker = _stage._views.get(str(ev.get("unit_id", "")))
			if second and striker != null:
				striker.on_attack_released(move_id)
			var at := focus - Vector2(0.0, ArenaStage.BODY_HEIGHT * (0.7 if second else 0.38))
			var axis := dir if second else (dir + dir.orthogonal() * 0.76).normalized()
			if not second and striker != null:
				var pouch: Vector2 = _stage._body(striker, 0.56) + axis * striker.radius * 0.33
				_stage._fx.spawn_signature_scene("pouch_jab", pouch, at, 21.0, 0.30, true)
			_stage._fx.spawn_signature_scene("tandem_fists", at - axis * 24.0, at + axis * 32.0,
				radius * (0.91 if second else 0.59), 0.46 if second else 0.29, true, "", Color("ffd481") if second else Color("a6e4ff"))
			if second and not hits.is_empty():
				_stage._ground.impact(focus, 0.9)
				_stage._camera_signature_impact(focus, source)
		"icicle_fall", "prism_crush", "shadow_implode", "hammer_fist", "boxing_line", "rage_rebound":
			var beat := int(ev.get("pulse", 0))
			if style == "rage_rebound" and hits.is_empty():
				_stage._fx.spawn_ring(focus, radius * 0.66, radius, ArenaStage.SHIELD_COLOR, 3.0, 0.28)
				return
			var life := 0.37 if style == "boxing_line" else 0.54
			_stage._fx.spawn_signature_scene(style, focus, focus + dir * (62.0 if beat % 2 == 0 else -62.0),
				radius, life, true, "", col)
			if not hits.is_empty() and (style in ["hammer_fist", "prism_crush", "shadow_implode", "rage_rebound"] or beat == 2):
				_stage._camera_signature_impact(focus, source)
		"seismic_line":
			_stage._fx.spawn_signature_scene("stone_teeth", focus, focus + dir * 27.0, radius, 0.48, true, "", col)
			_stage._ground.fissure(focus, dir, radius)
		"storm_line":
			var final_bolt := int(ev.get("pulse", 0)) == 3
			_stage._fx.spawn_signature_scene("sky_bolt", focus, focus - Vector2(0.0, 153.0 if final_bolt else 118.0),
				radius * (1.21 if final_bolt else 0.81), 0.34 if final_bolt else 0.23, true, "", col)
			if final_bolt:
				_stage._fx.spawn_ring(focus, 4.0, radius, Color("ffefa2"), 2.5, 0.27)
		"fire_line":
			_stage._fx.spawn_signature_scene("eruption_column", focus, focus - Vector2(0.0, radius * 2.45), radius, 0.47, true, "", col)
		"water_whirlpool":
			_stage._fx.spawn_signature_scene(style, focus, focus + dir * 31.0, radius, 0.42, true, "", col)
			for uid in hits:
				var pulled = _stage._views.get(str(uid))
				if pulled != null:
					var start: Vector2 = pulled.position
					_stage._fx.spawn_signature_scene("whirlpool_backwash", start, start.lerp(focus, 0.36), maxf(12.0, pulled.radius), 0.26, true)
		"sky_bolt", "venom_splash":
			_stage._fx.spawn_signature_scene(style, focus, focus + Vector2(0, -200), radius, 0.56, true, "", col)
			_stage._camera_signature_impact(focus, source)
		"roar":
			var actor = _stage._views.get(str(ev.get("unit_id", "")))
			var muzzle := _stage._beam_muzzle(actor, focus, dir)
			_stage._fx.spawn_signature_scene("roar", muzzle, muzzle + dir * float(ev["length"]), float(ev["width"]), 0.39, true, "", Color("b374d4"))
		"surround":
			_stage._fx.spawn_ring(focus, 13.0, radius * 0.60, Color("ffa9c7"), 3.0, 0.19, 0.76)
		"sweep_beam":
			var beam_style := str(_stage._move(move_id).get("beam_style"))
			if beam_style in ["water_jet", "water_cannon"]:
				_signature_water_hits(hits, dir, col)
			elif beam_style == "ice":
				var length := float(ev.get("length", 0.0))
				var feet := _stage.to_display(ArenaStage._vec(ev.get("origin", Vector2.ZERO)))
				_stage._fx.spawn_streak(feet, feet + dir * length, Color("b8efff", 0.5), 0.65)
				for i in 8:
					var shard := feet + dir * length * (float(i) + 0.5) / 8.0
					_stage._fx.spawn_ring(shard + dir.orthogonal() * sin(float(i) * 2.4) * 14.0,
						2.0, 8.0, Color("d7f9ff", 0.65), 1.3, 0.56)
		"seismic_toss":
			_stage._fx.spawn_signature_scene("toss_impact", focus, focus + dir * 35.0, 61.0, 0.46, true)
			_stage._ground.impact(focus, 1.35)
			_stage._camera_signature_impact(focus, source)
		"cross_cut":
			var heading := _stage.to_display(ArenaStage._vec(ev.get("origin", Vector2.ZERO))).direction_to(focus)
			var center := focus - Vector2(0, ArenaStage.BODY_HEIGHT * 0.7)
			_stage._fx.spawn_signature_scene("cross_echo", center, center + heading * 24.0, radius, 0.28, true)
		"vines":
			_stage._fx.spawn_signature_scene("vines", focus, focus + dir * radius, radius, 0.58, true)
			_stage._ground.impact(focus, radius / 42.0)
		"water":
			_signature_water_hits(hits, dir, col)
		"fire", "mew", "mewtwo":
			_stage._fx.spawn_signature_scene(style + "_impact", focus, focus + dir * radius, radius, 0.65, true)
			_stage._camera_signature_impact(focus, source)
	_ult_fx.ult_hit_stop(hits)
	var major := style in ["fire", "mewtwo"]
	if style not in ["cross_cut", "sweep_beam"]:
		_ult_fx.ult_kick((0.94 if major else 0.33) if not hits.is_empty() else 0.19, 0.25 if major and not hits.is_empty() else 0.0, col, false)
	var pattern := str(ev.get("pattern", ""))
	_ult_fx.ult_note("pulse", pattern, style, 1 if style != "water" or not hits.is_empty() else 0)


func _signature_water_hits(hits: Array, dir: Vector2, color: Color) -> void:
	for uid in hits:
		var target = _stage._views.get(str(uid))
		if target == null:
			continue
		var contact: Vector2 = _stage._body(target) - dir * target.radius * 0.82
		_stage._fx.spawn_hit_arc(contact, -dir, 21.0, 5.0, color.lightened(0.43), 0.25)
		_stage._fx.spawn_sparks(contact, color.lightened(0.5), 8, 32.0, 0.32)


func on_signature_telegraph(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	if id != "" and not _stage._tele.has(id):
		var data := ev.duplicate()
		data["id"] = id
		var w: float = float(ev.get("windup", 1.0))
		data["time_left"] = w
		_stage._tele[id] = {"data": data, "time_left": w, "sim_tl": w, "seen": false, "gone": false, "gone_t": 0.0}
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if v != null:
		var target: Vector2 = _stage.to_display(ArenaStage._vec(ev.get("center", ev.get("origin", Vector2.ZERO))))
		_stage._camera_signature_charge(v.position, target, float(ev.get("windup", 1.0)), id)
		v.on_signature_started(float(ev.get("windup", 1.0)), str(ev.get("move_id", "")))
		var move_id := str(ev.get("move_id", ""))
		var style := _ult_fx.signature_scene(move_id, v)
		if style != "":
			_cast_signature_scene(v, target, style, float(ev.get("windup", 1.0)), id)
			_ult_fx.ult_note("telegraph", str(_stage._move(move_id).get("ultimate_pattern", "")), style, 1)
			return
		var col := _stage._move_color(move_id)
		_stage._fx.spawn_beam(v.position, col, 0.5)
		# Cast phase of the move profile, slightly enlarged.
		var tctx := _stage._ctx(v, null, _stage.to_display(ArenaStage._vec(ev.get("center", ev.get("origin", Vector2.ZERO)))))
		tctx["k"] = 1.25
		tctx["suppress_ritual"] = true # The charge layer provides a single floor circle.
		tctx["windup"] = float(ev.get("windup", 1.0))
		_stage._play_phase(_stage.get_vfx_profile_id(str(ev.get("move_id", ""))), "cast", tctx)
		_ult_fx.ult_charge(v, str(ev.get("move_id", "")), float(ev.get("windup", 1.0)))


func on_signature_resolved(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	var move_id: String = str(ev.get("move_id", ""))
	var m := _stage._move(move_id)
	var visual_type := _stage._move_palette(m)
	var col := _stage._move_color(move_id)
	var pattern := str(m.get("ultimate_pattern", ""))
	var family := _ult_fx.ult_family(pattern)
	var hits: Array = ev.get("hit_ids", [])
	var caster = _stage._views.get(str(ev.get("unit_id", "")))
	var impact_entry: Dictionary = _stage._tele.get(id, {})
	var impact_data: Dictionary = ev.get("geometry", impact_entry.get("data", {}))
	if impact_data.has("clash_id"):
		_stage._tele.erase(id)
		_stage._fx.cancel_signature_charge(id)
		return
	var impact_at: Vector2 = _stage.to_display(ArenaStage._vec(impact_data["center"])) if impact_data.has("center") else (caster.position if caster != null else _stage.arena_size * 0.5)
	var source: Array[Vector2] = []
	if caster != null:
		source.append(caster.position)
	_stage._camera_signature_impact(impact_at, source)
	if caster != null:
		caster.on_attack_released(move_id)
		var recoil := int(ev.get("self_recoil", 0))
		if recoil > 0:
			_stage._spawn_raw("-%d" % recoil, _stage._body(caster, 2.2), Color("f0a06e"), 32.0)
	var scene := _ult_fx.signature_scene(move_id, caster, str(ev.get("form", "")))
	if scene != "":
		_stage._tele.erase(id)
		_stage._fx.cancel_signature_charge(id)
		_resolve_signature_scene(scene, move_id, caster, impact_at, impact_data, hits)
		return
	if bool(m.get("lane_strikes", false)):
		_stage._tele.erase(id)
		if caster != null:
			_stage._spawn_key("battle.fx.move_shout", {"move": _stage._move_ref(move_id)}, caster.position + Vector2(0, -40), col.lightened(0.35), 50.0, BIG_TEXT_LIFE)
		return
	if pattern == "quake":
		_stage._tele.erase(id)
		var at: Vector2 = caster.position if caster != null else _stage.arena_size * 0.5
		if str(m.get("type", "")) == "flying" or str(m.get("pulse_fx", "")) in ["skate", "ice_skater", "surf", "profile"]:
			_stage._fx.spawn_ring(at, 12.0, 48.0, col, 4.0, 0.45, 0.55)
		else:
			_stage._fx.spawn_prim("cracks", at, at, col, {"r": 36.0, "life": 0.55})
		# The quake itself deals no damage: a light jump here, and the weight goes to the three landings (ultimate_pulse).
		var takeoff := ["dust_land", "floor", 1.1, col.lerp(ArenaStage.DUST_COLOR, 0.5)]
		if str(m.get("pulse_fx", "")) in ["skate", "ice_skater"]:
			takeoff = ["circle_ice", "floor", 0.8, Color.WHITE]
		elif str(m.get("pulse_fx", "")) == "surf":
			takeoff = ["foozle_water", "floor", 0.8, Color.WHITE]
		var n0 := _ult_fx.ult_spawn([takeoff], at, at, 110.0, 0.5)
		_ult_fx.ult_kick(0.5, 0.0, ArenaStage.ULT_WHITE_FLASH, true)
		_ult_fx.ult_note("resolve", pattern, family, n0)
		_stage._spawn_key("battle.fx.move_shout", {"move": _stage._move_ref(move_id)}, at + Vector2(0, -40), col.lightened(0.35), 50.0, BIG_TEXT_LIFE)
		return
	var frames: Dictionary = _stage._pfx.get_frames(str(m.get("vfx", "")))
	var entry: Dictionary = _stage._tele.get(id, {})
	var focus := _stage.arena_size * 0.5
	var size := 150.0
	var line := {}
	if not entry.is_empty():
		var d: Dictionary = entry["data"]
		if str(d.get("shape", "circle")) == "line":
			var o := _stage.to_display(ArenaStage._vec(d.get("origin", Vector2.ZERO)))
			var dir := _stage.dir_to_display(ArenaStage._vec(d.get("direction", Vector2.UP)))
			var length: float = float(d.get("length", m.get("range", 200.0)))
			var width: float = float(d.get("width", 48.0))
			if str(m.get("pulse_fx", "")) == "sound":
				_spawn_sound_wave(o, o + dir * length, width, col)
			else:
				_stage._pfx.spawn_signature_line(o + Vector2(0, -ArenaStage.BODY_HEIGHT * 0.6), dir, length, width, col, frames)
			focus = o + dir * length * 0.5
			line = {"from": o + Vector2(0, -ArenaStage.BODY_HEIGHT * 0.6), "to": o + dir * length + Vector2(0, -ArenaStage.BODY_HEIGHT * 0.6),
				"end": o + dir * length, "width": width}
			size = clampf(width * 2.6, 110.0, 180.0)
		else:
			focus = _stage.to_display(ArenaStage._vec(d.get("center", Vector2.ZERO)))
			var radius: float = float(d.get("radius", 64.0))
			_stage._pfx.spawn_signature_circle(focus, radius, col, frames, 0.75, visual_type)
			size = clampf(radius * 1.8, 120.0, 220.0)
		_stage._tele.erase(id)
	else:
		if caster != null:
			focus = caster.position
		_stage._fx.spawn_ring(focus, 10.0, 90.0, col, 8.0, 0.5)
	_stage._pfx.spawn_elemental_impact(visual_type, focus, col, 2.1, 0.8)
	# Resolve impact at the landing point.
	var sctx := _stage._ctx(caster, null, focus)
	sctx["target"] = focus
	sctx["k"] = 1.6
	_stage._play_phase(_stage.get_vfx_profile_id(move_id), "impact", sctx)
	# Layered family art. Units that were hit pause, and the art freezes with them.
	var held := _ult_fx.ult_hit_stop(hits)
	_stage._pfx.spawn_hold = held
	_stage._ground_assets.spawn_hold = held
	var self_at: Vector2 = caster.position if caster != null else focus
	var feet: Vector2 = line.get("end", focus)
	var n := _ult_fx.ult_spawn(_ult_fx.ult_recipe(family, visual_type, col), feet, self_at, size, 0.62)
	if not line.is_empty() and str(m.get("pulse_fx", "")) != "sound" and not _stage.is_low_effects():
		n += _ult_fx.ult_beam(line, str(m.get("type", "normal")))
	_stage._pfx.spawn_hold = 0.0
	_stage._ground_assets.spawn_hold = 0.0
	_ult_fx.ult_note("resolve", pattern, family, n)
	_stage._spawn_key("battle.fx.move_shout", {"move": _stage._move_ref(move_id)}, focus + Vector2(0, -40), col.lightened(0.35), 50.0, BIG_TEXT_LIFE)
	# Healing ultimates have no power, so an empty hit list is not a miss.
	if hits.is_empty() and float(m.get("power", 1.0)) > 0.0:
		_stage._spawn_key("battle.fx.miss", {}, focus + Vector2(0, -6), Color("c3ccd2"), 30.0, BIG_TEXT_LIFE)
	var shake_k: float = float((ULT_SHAKE.get(family, ULT_SHAKE["blast"]) as Array)[0])
	_ult_fx.ult_kick(shake_k * (1.0 if not hits.is_empty() else 0.6), 1.0, _ult_fx.ult_flash_color(family, col), true)


# Arrives in the same frame as signature_resolved, which already played the layered impact.
# Only the mark of the mechanic itself is added here.
func on_ultimate_pattern_started(ev: Dictionary) -> void:
	var move_id := str(ev.get("move_id", ""))
	var pattern := str(ev.get("pattern", ""))
	var focus := _stage.to_display(ArenaStage._vec(ev.get("center", Vector2.ZERO)))
	var col := _stage._move_color(move_id)
	var caster = _stage._views.get(str(ev.get("unit_id", "")))
	var at: Vector2 = caster.position if caster != null else focus
	if _ult_fx.signature_scene(move_id, caster) != "":
		return
	match pattern:
		"status":
			_stage._fx.spawn_prim("lattice", focus, focus, col, {"r": 62.0, "life": 0.65})
		"healing":
			_stage._fx.spawn_plus(at, ArenaStage.HEAL_COLOR, 7, 0.85)
			_stage._fx.spawn_dome(at, 58.0, ArenaStage.HEAL_COLOR, 0.65)
		"rage":
			_stage._fx.spawn_prim("starburst", at, at, col, {"r": 55.0, "n": 9, "life": 0.65})
			if not _stage.is_low_effects():
				_ult_fx.ult_note("started", pattern, "blast", _ult_fx.ult_spawn([["pillar_fire", "stand", 1.0, Color.WHITE, "self"]], at, at, 120.0, 0.7))
		"counter":
			_stage._fx.spawn_dome(at, 68.0, ArenaStage.SHIELD_COLOR, 0.75)
		"orbit":
			_stage._fx.spawn_prim("orbit", at, focus, col, {"r": 48.0, "n": 4, "life": 0.95})
		"delayed", "orb":
			_stage._fx.spawn_prim("converge", focus, focus, col, {"r": 95.0 if pattern == "orb" else 72.0, "life": 0.9})
		"storm":
			_spawn_storm_shape(move_id, focus, 110.0, 0.8)
		"spikes":
			_stage._fx.spawn_prim("cracks", focus, focus, col, {"r": 75.0, "life": 0.8})
		"clones":
			_stage._fx.spawn_prim("afterimage", at, focus, col, {"n": 3, "r": 70.0, "life": 0.7})
		"slam", "quake":
			if pattern == "quake" and str(_stage._move(move_id).get("type", "")) == "flying":
				_stage._fx.spawn_prim("spiral", at, at, col, {"r": 35.0, "n": 2, "life": 0.55})
			else:
				_stage._fx.spawn_pillars(at, col, 0.65)
		"ring", "aura":
			_stage._fx.spawn_prim("spiral", at, focus, col, {"r": 65.0, "life": 0.7})
		"laser", "channel":
			_stage._fx.spawn_prim("converge", at, focus, col, {"r": 48.0, "life": 0.65})
		"dash", "ricochet":
			_stage._fx.spawn_prim("speedlines", at, focus, col, {"n": 7, "life": 0.55})
	_stage._fx.spawn_ring(at, 8.0, 52.0, col, 4.0, 0.45)


func _spawn_storm_shape(move_id: String, center: Vector2, radius: float, life: float) -> void:
	var move := _stage._move(move_id)
	if str(move.get("pulse_fx", "")) == "whirlpool":
		_stage._fx.spawn_prim("spiral", center, center, Color("8edbfa"), {"r": radius, "n": 4, "turns": 1.65, "life": life})
		_stage._fx.spawn_prim("arcs", center, center, Color("ccf4ff"), {"r": radius * 0.7, "n": 4, "life": life})
	elif str(move.get("pulse_fx", "")) == "sand":
		_stage._fx.spawn_prim("spiral", center, center, ArenaStage.DUST_COLOR, {"r": radius, "n": 3, "turns": 1.35, "life": life})
	elif str(move.get("pulse_fx", "")) == "profile":
		_stage._play_phase(_stage.get_vfx_profile_id(move_id), "impact", _stage._ctx(null, null, center))
	elif str(move.get("type", "")) == "flying":
		_stage._fx.spawn_prim("spiral", center, center, Color("d8f9e3"), {"r": radius, "n": 2, "turns": 1.8, "life": life})
	else:
		_stage._fx.spawn_prim("lattice", center, center, Color("9ee8ff"), {"r": radius, "life": life})


func _spawn_sound_wave(start: Vector2, end: Vector2, width: float, color: Color) -> void:
	_stage._fx.spawn_prim("arcs", start, end, color.lightened(0.35),
		{"n": 3, "scale": width / 70.0, "spread": 112.0, "life": 0.46})


# Later pulses. The warning came with the original telegraph and lasting areas are drawn from the snapshot.
# Shake and flash go through _ult_kick so that repeated pulses stay distinct.
func on_ultimate_pulse(ev: Dictionary) -> void:
	var move_id := str(ev.get("move_id", ""))
	var move := _stage._move(move_id)
	var visual_type := _stage._move_palette(move)
	var sound_wave := str(move.get("pulse_fx", "")) == "sound"
	var web_pulse := str(move.get("pulse_fx", "")) == "web"
	var profile_pulse := str(move.get("pulse_fx", "")) == "profile"
	var band := clampf(float(move.get("pulse_band_width", 0.0)), 0.0, 54.0)
	var col := _stage._move_color(move_id)
	var focus := _stage.to_display(ArenaStage._vec(ev.get("center", Vector2.ZERO)))
	var accent: Array = ULTIMATE_PULSE_ACCENTS.get(move_id, [])
	if not accent.is_empty():
		_stage._spawn_move_accent(accent, focus, _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.UP))), col)
	var pattern := str(ev.get("pattern", ""))
	var scene := _ult_fx.signature_scene(move_id, _stage._views.get(str(ev.get("unit_id", ""))), str(ev.get("form", "")))
	if scene != "":
		_pulse_signature_scene(scene, move_id, ev, focus)
		return
	if pattern == "healing" and int(move.get("heal_pulse_count", 0)) > 0:
		_stage._fx.spawn_ring(focus, 12.0, float(ev.get("radius", 90.0)), ArenaStage.HEAL_COLOR, 4.0, 0.63)
		_stage._play_phase(_stage.get_vfx_profile_id(move_id), "impact", _stage._ctx(null, null, focus))
		_ult_fx.ult_note("pulse", pattern, "heal", 0)
		return
	var skate := pattern == "quake" and str(move.get("pulse_fx", "")) == "skate"
	var surf := pattern == "quake" and str(move.get("pulse_fx", "")) == "surf"
	var air_hop := pattern == "quake" and str(move.get("type", "")) == "flying"
	var hits: Array = ev.get("hit_ids", [])
	var feet := focus
	var size := clampf(float(ev.get("radius", 70.0)) * 1.5, 90.0, 170.0)
	if bool(ev.get("line", false)):
		var direction := _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.UP)))
		var start := _stage.to_display(ArenaStage._vec(ev.get("origin", Vector2.ZERO)))
		feet = start + direction * float(ev.get("length", 100.0))
		size = clampf(float(ev.get("width", 48.0)) * 2.2, 90.0, 140.0)
		if pattern == "dash" or pattern == "ricochet":
			_stage._fx.spawn_streak(start, start + direction * float(ev.get("length", 100.0)), col, 0.48)
			_stage._fx.spawn_prim("speedlines", focus, start, col, {"n": 6, "life": 0.4})
		elif sound_wave:
			_spawn_sound_wave(start, feet, float(ev.get("width", 48.0)), col)
		elif profile_pulse:
			_stage._fx.spawn_streak(start, feet, col, 0.48)
			_stage._play_phase(_stage.get_vfx_profile_id(move_id), "impact", _stage._ctx(null, null, start.lerp(feet, 0.44)))
		else:
			_stage._pfx.spawn_signature_line(start, direction,
				float(ev.get("length", 100.0)), float(ev.get("width", 48.0)), col, {}, 0.48 if pattern == "channel" else 0.7)
	else:
		match pattern:
			"orb", "delayed":
				_stage._pfx.spawn_signature_circle(focus, float(ev.get("radius", 100.0)), col,
					_stage._pfx.get_frames(str(_stage._move(move_id).get("vfx", ""))), 0.7,
					visual_type)
				if profile_pulse:
					_stage._play_phase(_stage.get_vfx_profile_id(move_id), "impact", _stage._ctx(null, null, focus))
			"storm":
				_spawn_storm_shape(move_id, focus, float(ev.get("radius", 100.0)), 0.65)
			"spikes":
				if profile_pulse:
					_stage._play_phase(_stage.get_vfx_profile_id(move_id), "impact", _stage._ctx(null, null, focus))
				else:
					_stage._fx.spawn_prim("cracks", focus, focus, col, {"r": float(ev.get("radius", 38.0)), "life": 0.55})
					_stage._fx.spawn_pillars(focus, col, 0.4)
			"slam", "quake":
				if air_hop or skate or surf or profile_pulse:
					_stage._fx.spawn_ring(focus, 24.0, float(ev.get("radius", 100.0)), col, 5.0, 0.55)
					_stage._play_phase(_stage.get_vfx_profile_id(move_id), "impact", _stage._ctx(null, null, focus))
				else:
					_stage._fx.spawn_prim("cracks", focus, focus, col, {"r": float(ev.get("radius", 80.0)), "life": 0.6})
					_stage._fx.spawn_debris(focus, col, 7, 0.55)
					if pattern == "quake":
						_stage._fx.spawn_move_choreography("quake", focus, focus, col, 1.25, 0.42)
			"clones":
				_stage._fx.spawn_prim("afterimage", focus, focus, col, {"n": 3, "r": 46.0, "life": 0.5})
			"counter":
				_stage._fx.spawn_dome(focus, float(ev.get("radius", 80.0)), col, 0.6)
			"ring":
				var radius := float(ev.get("radius", 70.0))
				var inner := radius - band if band > 0.0 else radius * 0.7
				_stage._fx.spawn_ring(focus, inner, radius, col, 10.0 if band > 0.0 else 7.0, 0.48)
			"aura":
				var radius := float(ev.get("radius", 80.0))
				if web_pulse:
					_stage._fx.spawn_prim("lattice", focus, focus, Color("f2e2c1"), {"r": radius, "life": 0.55})
				elif profile_pulse:
					_stage._play_phase(_stage.get_vfx_profile_id(move_id), "impact", _stage._ctx(null, null, focus))
				else:
					_stage._fx.spawn_prim("spiral", focus, focus, col, {"r": radius, "life": 0.55})
			"orbit":
				_stage._fx.spawn_prim("orbit", focus, focus, col, {"r": 44.0, "n": 4, "life": 0.55})
			_:
				_stage._fx.spawn_ring(focus, 8.0, float(ev.get("radius", 70.0)), col, 5.0, 0.48)
	if pattern == "orbit":
		return
	# The counter's release is a burst in shield blue; a miss only flashes the shield.
	var family := "storm" if air_hop else _ult_fx.ult_family(pattern)
	if pattern == "counter" and not hits.is_empty():
		family = "blast"
		col = ArenaStage.SHIELD_COLOR
	var held := _ult_fx.ult_hit_stop(hits)
	_stage._pfx.spawn_hold = held
	_stage._ground_assets.spawn_hold = held
	var recipe := _ult_fx.ult_recipe(family, visual_type, col)
	if sound_wave or web_pulse or air_hop or band > 0.0:
		recipe = [["dust_land", "floor", 0.8, col]]
	elif skate:
		recipe = [["shards_ice", "body", 0.78, Color.WHITE], ["circle_ice", "floor", 0.72, Color.WHITE]]
	elif surf:
		recipe = [["foozle_water", "floor", 1.05, Color.WHITE]]
	var caster = _stage._views.get(str(ev.get("unit_id", "")))
	var n := _ult_fx.ult_spawn(recipe.slice(0, 2), feet, caster.position if caster != null else feet, size, 0.45)
	_stage._pfx.spawn_hold = 0.0
	_stage._ground_assets.spawn_hold = 0.0
	_ult_fx.ult_note("pulse", pattern, family, n)
	var shake_k: float = float((ULT_SHAKE.get(family, ULT_SHAKE["blast"]) as Array)[1])
	var flash_k := 0.0
	if pattern in ["slam", "quake", "orb", "delayed"] and not hits.is_empty():
		flash_k = 0.55
	_ult_fx.ult_kick(shake_k * (1.0 if not hits.is_empty() else 0.5), flash_k, ArenaStage.ULT_WHITE_FLASH, false)


func show_followon_interaction(event: Dictionary) -> void:
	var at := _stage.to_display(ArenaStage._vec(event["position"])) - Vector2(0, ArenaStage.BODY_HEIGHT)
	match event["type"]:
		"reflect_stance_hit":
			var left := int(event["charges"])
			_stage._fx.spawn_signature_scene("gem_mirror_fracture", at, at + Vector2.UP * 28.0,
				29.0 if left > 0 else 36.0, 0.29 if left > 0 else 0.49, true, "",
				Color("cfb2f0") if left > 0 else Color("f7e6fe"))
			if left == 0:
				_stage._fx.spawn_debris(at, Color("c9a4e4"), 6, 0.58)
		"chime_interrupted":
			var target = _stage._views.get(str(event["target_id"]))
			_show_cast_break(target, str(event["interrupted_move_id"]), at)
			_stage._fx.spawn_signature_scene("chime_cut_note", at, at + Vector2.UP * 15.0, 27.0, 0.42, true)
		"ribbon_shot_bent", "compression_shot_bent", "pressure_shot_bent":
			var old := _stage.dir_to_display(ArenaStage._vec(event["previous_direction"])).normalized()
			var direction := _stage.dir_to_display(ArenaStage._vec(event["direction"])).normalized()
			_stage._fx.spawn_streak(at - old * 28.0, at, Color("7cddf7"), 0.48)
			_stage._fx.spawn_streak(at, at + direction * 39.0, Color("e1fcff"), 0.54)
			_stage._fx.spawn_sparks(at, Color("b4f2ff") if event["type"] == "ribbon_shot_bent" else Color("e3b9fa"), 6, 26.0, 0.40)
		"plate_charged", "plate_counter_hit":
			var axis := _stage.dir_to_display(ArenaStage._vec(event["direction"])).normalized()
			_stage._fx.spawn_hit_arc(at, axis, 31.0, 6.0, Color("ffe18d"), 0.53, false)
			_stage._fx.spawn_debris(at + axis * 12.0, Color("ceb392"), 8, 0.62)
		"spore_rolled":
			var ground := _stage.to_display(ArenaStage._vec(event["position"]))
			var origin := _stage.to_display(ArenaStage._vec(event["origin"]))
			_stage._fx.spawn_streak(origin, ground, Color("d4dc83"), 0.48)
			_stage._fx.spawn_signature_scene("spore_roll_dust", origin, ground, 19.0, 0.45, true)
			_stage._ground.landing(ground, 17.0)
		"spore_planted":
			for site in event.get("sites", []):
				_stage._ground.landing(_stage.to_display(ArenaStage._vec(site)), 12.0)
		"spore_shot", "spore_stepped":
			var ground := _stage.to_display(ArenaStage._vec(event["position"]))
			var stepped: bool = event["type"] == "spore_stepped"
			_stage._fx.spawn_signature_scene("spore_crushed" if stepped else "spore_shattered", ground,
				ground + Vector2.UP * 15.0, 19.0 if stepped else 26.0, 0.42, true)
		"ridge_raised", "ridge_broken":
			var ground := _stage.to_display(ArenaStage._vec(event["position"]))
			_stage._fx.spawn_debris(ground, Color("d9865c"), 10, 0.68)
			_stage._ground.landing(ground, 34.0)
		"wave_split_at_barrel":
			var ground := _stage.to_display(ArenaStage._vec(event["position"]))
			var flow := _stage.dir_to_display(ArenaStage._vec(event["direction"])).normalized()
			_stage._fx.spawn_signature_scene("ocean_barrel_parting", ground, ground + flow * 30.0, 37.0, 0.63, true)
		"compression_pull":
			var axis := _stage.dir_to_display(ArenaStage._vec(event["direction"])).normalized()
			_stage._fx.spawn_streak(at - axis * 27.0, at + axis * 20.0, Color("ebc5ff"), 0.47)


func _show_cast_break(caster, move_id: String, at: Vector2) -> void:
	if caster != null:
		caster.on_attack_interrupted(move_id)
		at = _stage._body(caster)
	var tint := _stage._move_color(move_id).lightened(0.42)
	var facing := SpriteLibrary.dir_vector(caster.dir) if caster != null else Vector2.RIGHT
	var break_at := at + facing * 11.0
	var fragments := PackedVector2Array()
	for i in 7:
		var ray := Vector2.from_angle(float(i) * TAU / 7.0 + 0.36)
		fragments.append(break_at + ray * (10.0 + float(i % 2) * 5.0))
	_stage._fx.spawn_shards(fragments, break_at, tint, 0.61)
	_stage._fx.spawn_sparks(break_at, Color("fff2c9"), 10, 39.0, 0.49)
	_stage._fx.spawn_hit_arc(break_at, -facing, 28.0, 4.5, Color("e1faff"), 0.28, false)


func show_hoenn_interaction(event: Dictionary) -> void:
	var at := _stage.to_display(ArenaStage._vec(event["position"]))
	var body := at - Vector2(0, ArenaStage.BODY_HEIGHT)
	var type := str(event["type"])
	var direction := _stage.dir_to_display(ArenaStage._vec(event.get("direction", Vector2.RIGHT))).normalized()
	match type:
		"tether_snapped":
			var from := _stage.to_display(ArenaStage._vec(event["origin"])) - Vector2(0, ArenaStage.BODY_HEIGHT)
			var to := _stage.to_display(ArenaStage._vec(event["target"])) - Vector2(0, ArenaStage.BODY_HEIGHT)
			_stage._fx.spawn_streak(from, body.lerp(from, 0.22), Color("ac7fec"), 0.43)
			_stage._fx.spawn_streak(to, body.lerp(to, 0.22), Color("ac7fec"), 0.43)
			_stage._fx.spawn_sparks(body, Color("f7d4ff"), 5, 24.0, 0.34)
		"tether_retracted":
			var from := _stage.to_display(ArenaStage._vec(event["origin"])) - Vector2(0, ArenaStage.BODY_HEIGHT)
			_stage._fx.spawn_signature_scene("tether_reel", body, from, 17.0, 0.46, true)
		"dash_bent":
			var heading := _stage.dir_to_display(ArenaStage._vec(event["previous_direction"])).normalized()
			var from := _stage.to_display(ArenaStage._vec(event["origin"])) - Vector2(0, ArenaStage.BODY_HEIGHT)
			_stage._fx.spawn_hit_arc(body, (body - from).normalized(), 28.0, 5.0, Color("7bd9f5"), 0.36, false)
			_stage._fx.spawn_streak(from, body, Color("b4eafa"), 0.36)
			_stage._fx.spawn_streak(at - heading * 52.0, at, Color("9bafbb"), 0.58)
			_stage._fx.spawn_streak(at, at + direction * 56.0, Color("8ae6fc"), 0.65)
			_stage._fx.spawn_signature_scene("magnet_dash_redirect", at, at + direction * 33.0, 22.0, 0.36, true)
		"projectile_wind_bent":
			var heading := _stage.dir_to_display(ArenaStage._vec(event["previous_direction"])).normalized()
			_stage._fx.spawn_streak(body - heading * 21.0, body, Color("dfbd79"), 0.4)
			_stage._fx.spawn_streak(body, body + direction * 27.0, Color("ffe0a1"), 0.46)
			_stage._fx.spawn_signature_scene("crosswind_turn", body, body + direction * 32.0, 28.0, 0.44, true)
		"toss_clamped":
			_stage._fx.spawn_sparks(body, Color("ffda89"), 5, 22.0, 0.18)
		"toss_rescued":
			var across := direction.orthogonal()
			for side in [-1.0, 1.0]:
				_stage._fx.spawn_streak(body, body + across * (29.0 * side), Color("ffe29f"), 0.45)
			_stage._fx.spawn_sparks(body, Color("fff0c2"), 8, 32.0, 0.37)
			_stage._fx.spawn_signature_scene("jaw_unlock", body, body + direction * 24.0, 43.0, 0.37, true)


func show_sky_flight_ray(event: Dictionary) -> void:
	var caster = _stage._views.get(str(event["unit_id"]))
	var height: float = caster.head_height() * 0.86 if caster != null else ArenaStage.BODY_HEIGHT
	var origin := _stage.to_display(ArenaStage._vec(event["origin"])) - Vector2(0, height)
	if caster != null and event.has("caster_position"):
		var heading := _stage.dir_to_display(ArenaStage._vec(event["flight_heading"]))
		origin = _stage.to_display(ArenaStage._vec(event["caster_position"])) + _stage._sky_eye_offset(caster, heading)
	var end := _stage.to_display(ArenaStage._vec(event["end"])) - Vector2(0, height * 0.56)
	_stage._fx.spawn_signature_scene("sky_eye_wave", origin, end, float(event["width"]), 0.39, true)
	_stage._fx.spawn_ring(origin, 2.0, 13.0, Color("f5f8b0"), 2.3, 0.19)
	_stage._fx.spawn_sparks(origin, Color("f5f8b0"), 6, 22.0, 0.26)
	for target_id in event["hit_ids"]:
		var target = _stage._views.get(str(target_id))
		if target != null:
			_stage._fx.spawn_hit_arc(_stage._body(target), origin.direction_to(_stage._body(target)), 21.0, 3.7, Color("c9f5a4"), 0.29)


func on_signature_cancelled(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	_stage._fx.cancel_signature_charge(id)
	if id == _stage._camera_charge_id:
		_stage._camera_charge_left = 0.0
		_stage._camera_charge_id = ""
		_stage._camera_hold = 0.0
	var entry: Dictionary = _stage._tele.get(id, {})
	var pts := PackedVector2Array()
	var center := _stage.arena_size * 0.5
	if not entry.is_empty():
		var d: Dictionary = entry["data"]
		if str(d.get("shape", "circle")) == "line":
			var o := _stage.to_display(ArenaStage._vec(d.get("origin", Vector2.ZERO)))
			var dir := _stage.dir_to_display(ArenaStage._vec(d.get("direction", Vector2.UP)))
			var n := Vector2(-dir.y, dir.x)
			var length: float = float(d.get("length", 200.0))
			var hw: float = float(d.get("width", 48.0)) * 0.5
			for k in 9:
				var along := length * float(k) / 8.0
				pts.append(o + dir * along + n * hw)
				pts.append(o + dir * along - n * hw)
			center = o + dir * length * 0.5
		else:
			center = _stage.to_display(ArenaStage._vec(d.get("center", Vector2.ZERO)))
			var r: float = float(d.get("radius", 64.0))
			for k in 16:
				var a := TAU * float(k) / 16.0
				pts.append(center + Vector2(cos(a), sin(a)) * r)
		_stage._tele.erase(id)
		_stage._fx.spawn_shards(pts, center, Color("9aa4ab"), 0.65)
	var caster = _stage._views.get(str(ev.get("unit_id", "")))
	var at: Vector2 = _stage._body(caster, 3.0) if caster != null else center
	_stage._spawn_key("battle.fx.cancelled", {}, at, Color("c3ccd2"), 34.0, 1.1)
	if caster != null:
		_show_cast_break(caster, str(ev.get("move_id", entry.get("data", {}).get("move_id", ""))), _stage._body(caster))
