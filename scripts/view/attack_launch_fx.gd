extends RefCounted

# The first half of an ordinary attack: windup start, dashes, and projectiles leaving, turning, being dodged or cut.
# Hits and misses are in combat_impacts.gd.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const CombatImpacts := preload("res://scripts/view/combat_impacts.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")

var _stage: ArenaStage
var _impacts: CombatImpacts


func _init(p_stage: ArenaStage, impacts: CombatImpacts) -> void:
	_stage = p_stage
	_impacts = impacts


func on_attack_started(ev: Dictionary) -> void:
	var v = _stage._ensure_view(str(ev.get("unit_id", "")))
	if v != null:
		var amid: String = str(ev.get("move_id", ""))
		var kind := str(_stage._move(amid).get("kind", "melee"))
		if kind == "signature":
			_stage._camera_punch(v.position, ArenaStage.CAMERA_PUSH_ZOOM, 0.42)
		var aim := _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.ZERO)))
		v.on_attack_started(amid, str(ev.get("target_id", "")), float(ev.get("windup", 0.4)), kind, aim)
		if amid == "adventure_ferry_wake":
			var foe = _stage._views.get(str(ev.get("target_id", "")))
			var axis: Vector2 = v.position.direction_to(foe.position) if foe != null else SpriteLibrary.dir_vector(v.dir)
			var launch: Vector2 = v.position + axis * v.radius
			_stage._fx.spawn_signature_scene("wake_gather", launch, launch + axis * 18.0, 42.0, float(ev["windup"]), false)
		var reason := String(ev.get("reason", ""))
		if reason in ["cut", "sidestep", "intercept", "strafe"]:
			_stage._spawn_key("battle.fx.exchange." + reason, {}, _stage._body(v, 1.75), _stage._move_color(amid).lightened(0.55), 28.0)
		elif bool(ev.get("counter", false)):
			_stage._spawn_key("battle.fx.counter", {}, _stage._body(v, 1.8), Color("fff0ae"), 29.0)
		if reason == "sidestep" and amid == "johto_suicune_aurora_beam":
			var reply_axis := SpriteLibrary.dir_vector(v.dir) if aim.is_zero_approx() else aim
			var muzzle := _stage._beam_muzzle(v, v.position, reply_axis)
			_stage._fx.spawn_signature_scene("aurora_reply", muzzle, muzzle + reply_axis * 28.0, 12.0, 0.24, true)
			var wake: Vector2 = v.position
			_stage._fx.spawn_streak(wake - reply_axis * 18.0, wake + reply_axis * 29.0, Color("a3eaff", 0.83), 0.21)
		var cast_ctx := _stage._ctx(v, _stage._views.get(str(ev.get("target_id", ""))))
		cast_ctx["k"] = _stage._regular_vfx_scale(amid, v)
		cast_ctx["basic_attack"] = kind in ArenaStage.BASIC_ATTACK_KINDS
		cast_ctx["windup"] = float(ev.get("windup", 0.68))
		_stage._play_phase(_stage.get_vfx_profile_id(amid), "cast", cast_ctx)
		var profile := _stage._attack_profile(str(v.unit_id), amid)
		if profile.get("kind") == "fan" and not aim.is_zero_approx():
			var spread := deg_to_rad(float(profile.get("spread", 0.0)))
			_stage._fx.spawn_fan(_stage._body(v), aim, spread, int(profile["count"]), 46.0,
				Color(_stage._move_color(amid), 0.54), minf(0.28, float(ev.get("windup", 0.28))))
		# A short guide precedes the launch dust.
		if _impacts.is_dash_move(_stage._move(amid), _stage.get_vfx_profile_id(amid)):
			var tv = _stage._views.get(str(ev.get("target_id", "")))
			var run: Vector2 = aim if aim != Vector2.ZERO else (tv.position - v.position if tv != null else SpriteLibrary.dir_vector(v.dir))
			var heading := run.normalized()
			_stage._fx.spawn_streak(v.position + heading * 8.0, v.position + heading * 42.0,
				Color(_stage._move_color(amid).lightened(0.22), 0.8), minf(0.25, float(ev.get("windup", 0.25))))


func on_dash_started(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	var feet := _stage.to_display(ArenaStage._vec(ev["position"]))
	var axis := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
	_impacts.dash_dust(feet, axis, _stage._body_vfx_scale(v), true)
	var dash_move := str(ev["move_id"])
	if dash_move == "adventure_hoenn_shear_step":
		_stage._fx.spawn_streak(feet, feet + axis * 41.0, Color("91f5ee", 0.86), 0.20)
	if dash_move == "adventure_flame_pounce":
		if v != null:
			v.flame_pounce_left = UnitView.FLAME_POUNCE_LIFT_TIME
		_stage._fx.spawn_signature_scene("pounce_takeoff", feet, feet + axis * 19.0, 23.0, 0.33, true)
	var dash_styles := {"johto_feraligatr_waterfall": "waterfall_rush", "canon_aqua_jet@golduck": "water_jet_rush"}
	if dash_styles.has(dash_move):
		_stage._fx.spawn_signature_scene(dash_styles[dash_move], feet - Vector2(0, 19), feet + axis * 60.0 - Vector2(0, 19), 47.0, 0.55, true)
	if dash_move == "adventure_undertow_fang":
		_stage._fx.spawn_signature_scene("undertow_open", feet - Vector2(0, ArenaStage.BODY_HEIGHT), feet + axis * 54.0 - Vector2(0, ArenaStage.BODY_HEIGHT),
			41.0, 0.28, true)
	if v != null and dash_move == "johto_feraligatr_waterfall":
		v.waterfall_left = 0.4
	if v != null and _stage._move(dash_move).get("impact_fx") == "horn_drill":
		v.horn_drill_left = 0.29
		v.horn_drill_heading = axis
	if v != null and dash_move == "adventure_wing_rush":
		v.wing_rush_left = 0.36
		v.wing_rush_heading = axis
		_stage._identity.add_ghost(v, feet)


func on_flame_pounce_landed(ev: Dictionary) -> void:
	var actor = _stage._views.get(str(ev["unit_id"]))
	if actor != null:
		actor.flame_pounce_left = 0.0
	var ground := _stage.to_display(ArenaStage._vec(ev["position"]))
	var axis := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
	var hit := bool(ev.get("hit", false))
	if hit:
		_stage._fx.spawn_signature_scene("pounce_land", ground, ground + axis * 23.0, 38.0, 0.47, true)
		_stage._ground.landing(ground, 38.0)
	else:
		_stage._fx.spawn_signature_scene("pounce_skid", ground, ground + axis * 23.0, 15.0, 0.34, true)


func on_projectile_returning(ev: Dictionary) -> void:
	var owner = _stage._views.get(str(ev.get("unit_id", "")))
	var at := _stage.to_display(ArenaStage._vec(ev["position"])) - Vector2(0, ArenaStage.BODY_HEIGHT * _stage._body_vfx_scale(owner))
	var axis := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
	_stage._fx.spawn_signature_scene("redwing_turn", at, at + axis * 18.0, 24.0, 0.28, true)


func on_projectile_dodged(ev: Dictionary) -> void:
	var from := _stage.to_display(ArenaStage._vec(ev["position"]))
	var direction := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if v != null:
		_stage._identity.add_ghost(v, from)
	var center := from - Vector2(0, ArenaStage.BODY_HEIGHT)
	_stage._fx.spawn_streak(center - direction * 21.0, center + direction * 18.0,
		Color(_stage._move_color(str(ev["move_id"])).lightened(0.4), 0.84), 0.17)


func on_dash_missed(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if ev.get("move_id") == "adventure_undertow_fang":
		var face := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
		var stop := _stage.to_display(ArenaStage._vec(ev["position"])) + face * 14.0 - Vector2(0, ArenaStage.BODY_HEIGHT)
		_stage._fx.spawn_signature_scene("undertow_jaw", stop, stop + face * 19.0, 36.0, 0.23, true)
	if v != null:
		var feet := _stage.to_display(ArenaStage._vec(ev.get("position", Vector2.ZERO)))
		var run := _stage.dir_to_display(ArenaStage._vec(ev.get("direction", Vector2.ZERO)))
		v.on_attack_released(str(ev.get("move_id", "")))
		_impacts.dash_dust(feet, run, _stage._body_vfx_scale(v), false)
		if ev.get("move_id") == "johto_raikou_extreme_speed":
			_stage._fx.spawn_signature_scene("raikou_brake", feet - run * 23.0, feet, 13.0, 0.31, true)
		_impacts.show_whiff(v, feet, ev)


func on_melee_missed(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if v != null:
		v.on_attack_released(str(ev.get("move_id", "")))
		_impacts.show_whiff(v, v.position, ev)


func on_projectile_launched(ev: Dictionary) -> void:
	if bool(ev.get("split_child", false)):
		return
	var move_id := str(ev.get("move_id", ""))
	var unit_id := str(ev.get("unit_id", ""))
	if move_id != "adventure_cinder_feathers" and _stage._move(move_id).get("kind", "") != "signature" \
			and not _impacts.allow_basic_fx("launch:%s:%s" % [unit_id, move_id]):
		return # The projectiles still render independently from the sim state.
	var from: Vector2 = _stage.to_display(ArenaStage._vec(ev.get("from", Vector2.ZERO)))
	var col := _stage._move_color(move_id)
	var owner = _stage._views.get(unit_id)
	if owner != null:
		owner.on_attack_released(move_id)
	var body_k := _stage._body_vfx_scale(owner)
	var launch: Vector2 = from + Vector2(0, -ArenaStage.BODY_HEIGHT * body_k)
	var aim: Vector2 = _stage.dir_to_display(ArenaStage._vec(ev.get("velocity", Vector2.UP))).normalized()
	if aim.length_squared() < 0.01:
		aim = Vector2.UP
	if move_id == "canon_water_pulse@blastoise":
		var at := _stage._beam_muzzle(owner, owner.position if owner != null else from, aim)
		var spread := float(owner.radius) * 0.69 if owner != null else 13.0
		_stage._fx.spawn_signature_scene("twin_pulse_muzzles", at, launch + aim * 16.0, spread, 0.33, true)
		if owner != null:
			owner.signature_recoil = -aim * 8.0
		return
	if move_id == "adventure_wandering_ember" and owner != null:
		var tail_axis: Vector2 = -SpriteLibrary.dir_vector(owner.dir)
		var spawn := launch
		var fan := tail_axis.cross(owner.position.direction_to(from))
		var tail: Vector2 = _stage._body(owner, 0.62) + tail_axis.rotated(fan * 0.78) * owner.radius * 0.88
		_stage._fx.spawn_signature_scene("foxfire_tail_spark", tail, spawn, 12.0, 0.29, true)
		return
	if move_id == "adventure_cinder_feathers":
		var wing := launch - aim * 12.0
		_stage._fx.spawn_signature_scene("cinder_release", wing, launch + aim * 13.0, 20.0, 0.23, true)
		return
	_stage._fx.spawn_prim("speedlines", launch - aim * 9.0 * body_k,
		launch + aim * 21.0 * body_k, col,
		{"n": 3 if not _stage.is_low_effects() else 2, "len": 18.0, "life": 0.18}, body_k)


func on_projectile_pierced(ev: Dictionary) -> void:
	var ground := _stage.to_display(ArenaStage._vec(ev["position"]))
	var axis := _stage.dir_to_display(ArenaStage._vec(ev["direction"])).normalized()
	if ev.get("move_id") != "hoenn_wing_return":
		_stage._fx.spawn_sparks(ground - Vector2(0, ArenaStage.BODY_HEIGHT * 0.5), Color("b9f3ff"), 5, 20.0, 0.25)
		_stage._ground.wake(ground - axis * 22.0, ground, 15.0)


func on_projectile_cut(ev: Dictionary) -> void:
	var ground := _stage.to_display(ArenaStage._vec(ev["position"]))
	var axis := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
	if ev.get("move_id") == "hoenn_wing_laser":
		var contact := ground - Vector2(0, ArenaStage.BODY_HEIGHT * 0.58)
		_stage._fx.spawn_signature_scene("latios_cut", contact, contact + axis * 15.0, 16.0, 0.29, true)
	elif ev.get("move_id") == "hoenn_crust_claw":
		var at := ground - Vector2(0, ArenaStage.BODY_HEIGHT * 0.63)
		_stage._fx.spawn_signature_scene("crust_shot_split", at, at + axis * 20.0, 18.0, 0.30, true)
	elif ev.get("move_id") == "adventure_stone_barricade":
		for cut in ev.get("cut_points", [ev["position"]]):
			var point := _stage.to_display(ArenaStage._vec(cut))
			_stage._fx.spawn_signature_scene("ridge_contact", point, point + axis * 20.0, 18.0, 0.43, true)
	else:
		_stage._fx.spawn_hit_arc(ground - Vector2(0, ArenaStage.BODY_HEIGHT), axis, 21.0, 5.0,
			_stage._move_color(str(ev["move_id"])).lightened(0.45), 0.16, false)
		_stage._camera_interaction(ground, 1)


func on_fox_flame_released(ev: Dictionary) -> void:
	var at := _stage.to_display(ArenaStage._vec(ev["position"])) - Vector2(0, ArenaStage.BODY_HEIGHT)
	_stage._fx.spawn_streak(at, at + _stage.dir_to_display(ArenaStage._vec(ev["direction"])) * 23.0, Color("ffc2f7"), 0.20)


func on_tide_arc_return(ev: Dictionary) -> void:
	var at := _stage.to_display(ArenaStage._vec(ev["position"])) - Vector2(0.0, ArenaStage.BODY_HEIGHT)
	var axis := _stage.dir_to_display(ArenaStage._vec(ev["direction"]))
	_stage._fx.spawn_signature_scene("water_shear", at, at - axis * 28.0, 25.0, 0.36, true)
