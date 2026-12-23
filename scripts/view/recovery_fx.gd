extends RefCounted

# Healing, shields and defence gains, plus the summed numbers of periodic healing and damage.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")

var _stage: ArenaStage


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


func on_defense_gain(ev: Dictionary) -> void:
	var bird = _stage._views.get(str(ev["unit_id"]))
	if bird != null:
		var center := _stage._body(bird)
		var axis := SpriteLibrary.dir_vector(bird.dir)
		var stage := int(ev.get("stages", 0))
		var scene: String = ["steel_armor_refresh", "steel_one_plate", "steel_two_plates"][clampi(stage, 0, 2)]
		_stage._fx.spawn_signature_scene(scene, center, center + axis * 18.0,
			bird.radius + 6.0, 0.48 if stage > 0 else 0.20, true)


func on_defense_transferred(ev: Dictionary) -> void:
	var source = _stage._views.get(str(ev["unit_id"]))
	var victim = _stage._views.get(str(ev["target_id"]))
	if source != null and victim != null:
		var start := _stage._body(victim, 0.65)
		var end := _stage._body(source, 0.65)
		_stage._fx.spawn_signature_scene("elastic_defense_draw", start, end, 17.0, 0.57, true)


func on_heal(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if v != null and int(ev.get("amount", 0)) > 0:
		var healing_move := str(ev.get("move_id", ""))
		if healing_move == "canon_aqua_ring@vaporeon":
			v.aqua_ring_pulse = UnitView.AQUA_RING_PULSE_TIME
		elif healing_move == "canon_life_dew":
			var foot: Vector2 = v.position
			_stage._fx.spawn_signature_scene("life_dew", foot, foot + Vector2.UP * 16.0, maxf(21.0, v.radius + 8.0), 0.66, true)
		elif healing_move == "hoenn_wish_fall":
			var foot: Vector2 = v.position
			_stage._fx.spawn_signature_scene("wish_heal", foot, foot + Vector2.UP * v.head_height(), v.radius + 8.0, 0.58, true)
		elif healing_move == "johto_meganium_synthesis@meganium":
			var flower = _stage._views.get(str(ev.get("source_id", "")))
			var petal: Vector2 = _stage._body(flower, 1.2) if flower != null else _stage._body(v, 1.2)
			_stage._fx.spawn_signature_scene("sun_petal_heal", petal, _stage._body(v, 0.67), v.radius, 0.44, true)
		elif healing_move == "johto_ho_oh_sacred_fire@ho-oh":
			var foot: Vector2 = v.position
			_stage._fx.spawn_signature_scene("phoenix_heal", foot, foot + Vector2.UP * (v.head_height() + 14.0), v.radius + 14.0, 0.68, true)
			_stage._fx.spawn_ring(foot, v.radius * 0.31, v.radius + 16.0, Color("fce5a4", 0.79), 2.3, 0.33)
		elif healing_move == "hoenn_rescue_radius":
			var sender = _stage._views.get(str(ev.get("source_id", "")))
			var received: Vector2 = _stage._body(v, 0.82)
			var sent: Vector2 = _stage._body(sender, 1.12) if sender != null else received + Vector2.UP * 21.0
			_stage._fx.spawn_signature_scene("rescue_feather", sent, received, v.radius + 10.0, 0.55, true)
		if bool(ev.get("periodic", false)):
			_stage._accumulate_periodic(ev, "heal")
		else:
			_stage._spawn_raw("+%d" % int(ev.get("amount", 0)), v.position + Vector2(14, -ArenaStage.BODY_HEIGHT * 2.0), ArenaStage.HEAL_COLOR, 34.0)
			if healing_move not in ["canon_life_dew", "canon_aqua_ring@vaporeon", "hoenn_wish_fall", "hoenn_rescue_radius", "johto_ho_oh_sacred_fire@ho-oh"]:
				_stage._fx.spawn_plus(_stage._body(v), ArenaStage.HEAL_COLOR, 5, 0.8)


func on_shield_applied(ev: Dictionary) -> void:
	var v = _stage._ensure_view(str(ev.get("unit_id", "")))
	if v != null:
		v.shield_left = float(ev.get("duration", 2.0))
		v.shield_move_id = str(ev.get("move_id", ""))
		if v.shield_move_id == "hoenn_prism_ward":
			var recipient := _stage._body(v)
			_stage._fx.spawn_signature_scene("prism_planes", recipient, recipient, v.radius + 13.0, 0.50, true)
		elif v.shield_move_id not in ["canon_life_dew", "hoenn_compression_coat"]:
			var c: Vector2 = _stage._body(v)
			_stage._fx.spawn_ring(c, 10.0, 46.0, ArenaStage.SHIELD_COLOR, 5.0, 0.4)


func on_shield_expired(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if v != null and v.is_drawable():
		v.shield_left = 0.0
		v.shield_move_id = ""
		var broken := bool(ev.get("broken", false))
		if ev.get("move_id") == "hoenn_compression_coat":
			var body := _stage._body(v)
			var size := maxf(v.radius + 11.0, 31.0 * v.scale_shown)
			_stage._fx.spawn_signature_scene("shell_release", body, body, size, 0.24 if broken else 0.37, true)
		elif broken:
			_stage._fx.spawn_prim("debris", _stage._body(v), v.position, ArenaStage.SHIELD_COLOR.lightened(0.45),
				{"style": "ice", "n": 7, "r": 38.0, "life": 0.28})


func flush_periodic_totals(force: bool = false, only_unit: String = "") -> void:
	for key in _stage._periodic_totals.keys():
		var item: Dictionary = _stage._periodic_totals[key]
		if only_unit != "" and str(item.unit_id) != only_unit:
			continue
		if not force and _stage._time - float(item.at) < ArenaStage.PERIODIC_FEEDBACK_INTERVAL:
			continue
		_stage._periodic_totals.erase(key)
		var v = _stage._views.get(str(item.unit_id))
		if v == null:
			continue
		var healing := str(item.kind) == "heal"
		var col: Color = ArenaStage.HEAL_COLOR if healing else _stage._damage_number_color(str(item.source_id), 1.0)
		var text := ("+" if healing else "") + str(int(item.amount))
		_stage._push_text({"text": text, "priority": 0, "periodic": true}, _stage._body(v, 2.2) + Vector2(18 if healing else -18, 0), col, 28.0, 0.85, "")
