extends RefCounted

# Effects for partners: entering, leaving, support and their own skill.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var _stage: ArenaStage


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


# Same throw as an active unit, in partner colours. partner_summoned and unit_spawned may both arrive,
# so repeats within 0.3 s are ignored.
func partner_enter_fx(v) -> void:
	var last: float = float(_stage._partner_fx_at.get(v.unit_id, -10.0))
	if _stage._time - last < 0.3:
		return
	_stage._partner_fx_at[v.unit_id] = _stage._time
	var col := _stage._partner_color(v.side)
	_stage._spawn_key("battle.fx.partner_in", {}, _stage._body(v, 4.0), col, 34.0, 1.2)
	if _stage.is_low_effects():
		v.start_enter()
		_stage._fx.spawn_ring(v.position, 6.0, 52.0, col, 4.5, 0.5, 0.45)
		return
	v.start_enter(UnitView.ENTER_BALL_TIME)
	_stage._ground_assets.spawn_asset(v.position, 56.0, AssetVfx.frames("dust_land"), 0.36, true, col)
	_stage._fx.spawn_ring(v.position, 46.0, 30.0, col, 3.0, UnitView.ENTER_BALL_TIME + 0.1, 0.45)
	_stage._fx.spawn_ball_enter(v.position, _stage._ball_point(v), col, UnitView.ENTER_BALL_TIME, v.body_height(ArenaStage.BODY_HEIGHT), 0.62, col)


func on_partner_summoned(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = _stage._ensure_view(uid)
	if v == null:
		return
	if ev.has("position"):
		v.snap_to(_stage.to_display(ArenaStage._vec(ev["position"])))
	v.visible = true
	v.partner_total = maxf(float(ev.get("duration", _stage._partner_duration)), 0.1)
	partner_enter_fx(v)


func on_partner_returned(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var reason: String = str(ev.get("reason", "timeout"))
	var v = _stage._views.get(uid)
	if v == null:
		return
	var col := _stage._partner_color(str(ev.get("side", v.side)))
	if reason == "fainted":
		return   # unit_fainted shows the collapse
	if reason == "promoted":
		# The last unit standing becomes the active one: it stays and gets a ring.
		_stage._fx.spawn_ring(v.position, 8.0, 50.0, _stage._side_color(v.side), 4.0, 0.45, 0.45)
		return
	if v.is_drawable() and v.faint_time < 0.0:
		# Same recall as an active unit, in partner colours.
		var tex: Texture2D = v.current_texture()
		if tex != null:
			_stage._ghosts.append({"tex": tex, "rect": v.posed_rect(tex, v.current_scale()), "t": 0.0, "color": col,
				"life": ArenaStage.RECALL_LIFE, "to": _stage._ball_point(v), "beam": not _stage.is_low_effects(), "recall": col})
		_stage._fx.spawn_ring(v.position, 30.0, 8.0, col, 4.0, 0.4, 0.45)
		_stage._spawn_key("battle.fx.partner_out", {}, _stage._body(v, 3.4), col, 28.0, 1.0)
	v.visible = false
	v.shield_left = 0.0


func on_partner_support(ev: Dictionary) -> void:
	var uid := str(ev.get("unit_id", ""))
	var v = _stage._views.get(uid)
	if v == null:
		return
	var profile_id := str(ev.get("profile_id", ""))
	var profile: Dictionary = (_stage._cfg.get("partner_support", {}) as Dictionary).get("profiles", {}).get(profile_id, {})
	var effects: Array = profile.get("effects", [])
	var col := _stage._partner_color(v.side)
	var show_heal := false
	var show_shield := false
	for raw in effects:
		if not raw is Dictionary:
			continue
		match str(raw.get("kind", "")):
			"terrain":
				col = ArenaStage.TERRAIN_COLORS.get(str(raw.get("terrain", "")), col)
			"heal":
				show_heal = true
				col = ArenaStage.HEAL_COLOR
			"shield":
				show_shield = true
				col = ArenaStage.SHIELD_COLOR
			"status":
				if str(raw.get("target", "")) == "enemy":
					col = Color("bd8bff")
	var tv = _stage._views.get(str(ev.get("target_id", "")))
	var pos: Vector2 = tv.position if tv != null else _stage.to_display(ArenaStage._vec(ev.get("position", v.position)))
	_stage._fx.spawn_ring(v.position, 8.0, 56.0, col, 4.0, 0.45, 0.5)
	if pos.distance_squared_to(v.position) > 64.0:
		_stage._fx.spawn_ring(pos, 6.0, 42.0, col, 3.0, 0.4, 0.5)
		if not _stage.is_low_effects():
			# Support link from the partner to each affected unit.
			_stage._fx.spawn_streak(_stage._body(v), pos + Vector2(0, -ArenaStage.BODY_HEIGHT), col, 0.35)
			_stage._pfx.spawn_asset(pos + Vector2(0, -ArenaStage.BODY_HEIGHT), 52.0, AssetVfx.frames("hit_spark"), 0.32, false, col.lightened(0.3))
	if show_heal:
		_stage._fx.spawn_plus(pos + Vector2(0, -ArenaStage.BODY_HEIGHT), ArenaStage.HEAL_COLOR, 6, 0.7)
	elif show_shield:
		_stage._fx.spawn_dome(pos + Vector2(0, -ArenaStage.BODY_HEIGHT), 38.0, ArenaStage.SHIELD_COLOR, 0.6)
	# Some partner skills have no partner.* name; show the move name instead of leaking the raw key.
	var support_key := "partner.%s" % profile_id
	_stage._spawn_ref(BattleText.loc_ref(support_key) if Loc.has_key(support_key) else BattleText.move_ref(profile_id, _stage._cfg), _stage._body(v, 4.0), col, 27.0, 1.0)


func on_partner_skill(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = _stage._views.get(uid)
	if v == null:
		return
	var move_id: String = str(ev.get("move_id", ""))
	var m := _stage._move(move_id)
	var kind: String = str(m.get("kind", ""))
	v.on_attack_started(move_id, str(ev.get("target_id", "")), float(m.get("windup", 0.3)), kind)
	var col := _stage._move_color(move_id)
	var pcol := _stage._partner_color(v.side)
	var body_k := _stage._body_vfx_scale(v)
	var tv = _stage._views.get(str(ev.get("target_id", "")))
	var from: Vector2 = v.position
	# position is the skill's target point, used when the target has no view.
	var to: Vector2 = from + SpriteLibrary.dir_vector(v.dir) * 120.0
	if tv != null:
		to = tv.position
	elif ev.has("position"):
		to = _stage.to_display(ArenaStage._vec(ev["position"]))
	match kind:
		"volley":
			var dir := to - from
			_stage._fx.spawn_fan(from + Vector2(0, -ArenaStage.BODY_HEIGHT), dir, deg_to_rad(float(m.get("spread_deg", 18.0))), int(m.get("count", 3)), minf(float(m.get("range", 200.0)), dir.length() + 20.0), col)
		"dash":
			_stage._fx.spawn_streak(from + Vector2(0, -ArenaStage.BODY_HEIGHT * 0.6), to + Vector2(0, -ArenaStage.BODY_HEIGHT * 0.6), col)
			_stage._fx.spawn_ring(to + Vector2(0, -ArenaStage.BODY_HEIGHT), 8.0 * body_k, 48.0 * body_k, col, 5.0, 0.4)
		"guard":
			if tv != null:
				_stage._fx.spawn_dome(_stage._body(tv), 44.0 * body_k, ArenaStage.SHIELD_COLOR, 0.9)
			_stage._fx.spawn_ring(from, 10.0 * body_k, 56.0 * body_k, UnitView.STATUS_COLORS["taunt"], 4.0, 0.5, 0.45)
		"heal":
			if tv != null:
				_stage._fx.spawn_plus(_stage._body(tv), ArenaStage.HEAL_COLOR, 8, 1.0)
				_stage._fx.spawn_ring(tv.position, 8.0 * body_k, 50.0 * body_k, ArenaStage.HEAL_COLOR, 4.0, 0.5, 0.45)
			_stage._fx.spawn_streak(from + Vector2(0, -ArenaStage.BODY_HEIGHT), to + Vector2(0, -ArenaStage.BODY_HEIGHT), ArenaStage.HEAL_COLOR, 0.35)
		_:
			_stage._fx.spawn_prim("speedlines", _stage._body(v), _stage._body(v) + (to - from).normalized() * 24.0 * body_k,
				col, {"n": 3, "len": 18.0, "life": 0.2}, body_k)
	if kind in ["volley", "dash"]:
		_stage._fx.spawn_prim("speedlines", _stage._body(v), _stage._body(v) + (to - from).normalized() * 24.0 * body_k,
			pcol, {"n": 2, "len": 16.0, "life": 0.18}, body_k)
	# Supportive skills play their impact at once; for attacks the damage event does it.
	var pctx := _stage._ctx(v, tv, null if tv != null else to)
	pctx["k"] = _stage._regular_vfx_scale(move_id, v)
	var ppid := _stage.get_vfx_profile_id(move_id)
	_stage._play_phase(ppid, "cast", pctx)
	if kind == "guard" or kind == "heal":
		_stage._play_phase(ppid, "impact", pctx)
	_stage._spawn_ref(_stage._move_ref(move_id), _stage._body(v, 4.2), pcol.lightened(0.2), 32.0, 1.3)
