extends RefCounted

# Status effects on units: feedback when one is applied, stacks, is blocked or ends, and the lasting visuals around the body.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const EnergyShapes := preload("res://scripts/view/energy_shapes.gd")
const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")
const NatureShapes := preload("res://scripts/view/nature_shapes.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")

const SKARMORY_ARMOR_MOVES := ["johto_skarmory_steel_wing", "johto_skarmory_body_press", "adventure_feather_barricade"]
const MOVE_STATUS_ACCENTS := {
	"canon_nasty_plot": ["gravity_lock", 33.0, 0.65],
	"canon_sing@wigglytuff": ["sound_rings", 45.0, 0.70],
	"canon_howl@arcanine": ["sound_rings", 58.0, 0.66],
	"adventure_warning_bark": ["sound_rings", 39.0, 0.52],
	"canon_thunder_wave@magneton": ["electric_snap", 36.0, 0.57],
	"canon_hypnosis@gengar": ["gravity_lock", 44.0, 0.68],
	"canon_calm_mind": ["psychic_shards", 36.0, 0.62],
	"adventure_aroma_sweep": ["petal_scatter", 39.0, 0.59],
	"johto_quagsire_amnesia": ["water_shear", 33.0, 0.61],
}
# Persistent status sprites around the body: [offset from body centre, edge length, opacity], both scaled by body size.
# The art fills about half of each 64 px cell, so these sizes stay clear of the face and the HP bar 64 px above the feet.
const STATUS_SPRITE_SLOTS := {
	"status_stun": [Vector2(0, -27), 40.0, 0.9],      # stars over the head
	"status_sleep": [Vector2(20, -26), 34.0, 0.85],   # top right
	"status_burn": [Vector2(15, 6), 32.0, 0.85],      # flame at the right hip
	"status_poison": [Vector2(17, -8), 32.0, 0.8],    # bubbles on the right
}
const STATUS_SPRITE_ONESHOT := 60.0     # edge length of the one-shot sprite shown when a status lands
const PROTECT_COLOR := Color("a8ffe0")

var _stage: ArenaStage

var _status_drawn: Dictionary = {}  # reused by _draw_status_fx to avoid allocating a dictionary per unit per frame


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


func on_status_applied(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var sid: String = str(ev.get("status", ""))
	var status_move := str(ev.get("move_id", ev.get("source_move_id", "")))
	_stage._record_aura(uid, sid, status_move)
	var v = _stage._views.get(uid)
	if v == null or not v.visible:
		return
	if status_move == "hoenn_wake_front" and sid == "slow":
		_stage._fx.spawn_signature_scene("deep_tide_slow", v.position, v.position, v.radius + 5.0, 0.52, true)
		return
	if status_move == "adventure_volt_net" and sid == "rooted":
		if not bool(ev.get("refreshed", false)):
			var source = _stage._views.get(str(ev.get("source_id", "")))
			v.root_mesh_axis = v.position.direction_to(source.position) if source != null else Vector2.LEFT
			if v.root_mesh_axis.is_zero_approx():
				v.root_mesh_axis = Vector2.LEFT
			v.root_close_left = 0.25
		return
	if _show_status_move(ev, v, sid, status_move):
		return
	if bool(ev.get("refreshed", false)):
		return
	var cat := _stage._status_cat(sid)
	var col: Color = UnitView.CATEGORY_COLORS.get(cat, Color.WHITE)
	var c: Vector2 = _stage._body(v)
	if status_move == "adventure_belly_block" or (status_move == "hoenn_compression_coat" and sid == "defense_up_1"):
		return
	if status_move == "canon_aqua_ring@vaporeon":
		v.aqua_ring_pulse = UnitView.AQUA_RING_PULSE_TIME
		return
	if status_move == "johto_umbreon_mean_look":
		var caster = _stage._views.get(str(ev.get("source_id", "")))
		if caster != null:
			var head: Vector2 = caster.position - Vector2(0.0, caster.head_height() * 0.68)
			_stage._fx.spawn_signature_scene("mean_look_flash", head, v.position, v.radius + 13.0, 0.36, true)
		return
	var accent: Array = MOVE_STATUS_ACCENTS.get(status_move, [])
	if not accent.is_empty():
		var source = _stage._views.get(str(ev.get("source_id", "")))
		var axis: Vector2 = source.position.direction_to(v.position) if source != null and source != v else SpriteLibrary.dir_vector(v.dir)
		_stage._spawn_move_accent(accent, c, axis, _stage._move_color(status_move))
	if cat not in ["rooted", "stun"]:
		_stage._fx.spawn_ring(c, 8.0, 36.0, col, 3.0, 0.35)
	# Burn, poison, sleep and stun play one atlas animation when applied, even in low-effect mode.
	var sprite := _status_sprite_oneshot(v, cat)
	# The application burst uses the same colors and shapes as the active status.
	match cat:
		"paralysis":
			_stage._fx.spawn_prim("lattice", c, c, col, {"r": 30.0 * v.scale_shown, "life": 0.6})
		"sleep":
			if not sprite:
				_stage._fx.spawn_prim("glyph", c + Vector2(10, -20), c, col, {"g": "zzz", "size": 14.0, "life": 0.9})
		"stun":
			if not sprite:
				_stage._fx.spawn_prim("stars", v.position - Vector2(0, v.head_height() + 8.0), c, col,
					{"n": 3, "r": 13.0, "life": 0.36})
		"freeze":
			var points := PackedVector2Array()
			for k in 5:
				points.append(c + Vector2.RIGHT.rotated(TAU * float(k) / 5.0) * 20.0 * v.scale_shown)
			_stage._fx.spawn_shards(points, c, col, 0.43)
		"rooted":
			v.root_close_left = 0.25
		"protect":
			_stage._fx.spawn_prim("barrier", c, c, col, {"r": 42.0 * v.scale_shown, "life": 0.5})
		"attack_up":
			_stage._fx.spawn_prim("glyph", c + Vector2(0, -24), c, col, {"g": "sword", "size": 13.0, "life": 0.8})
		"crit_up":
			_stage._fx.spawn_prim("glyph", c + Vector2(0, -24), c, col, {"g": "crit", "size": 13.0, "life": 0.8})
	var stacks: int = int(ev.get("stacks", 1))
	var ref := BattleText.status_ref(sid)
	if stacks > 1:
		ref = BattleText.loc_ref("battle.fx.status_stacks", {"status": ref, "stacks": stacks})
	var control := cat in ["sleep", "stun", "freeze", "paralysis", "rooted", "protect"]
	_stage._push_text({"ref": ref, "priority": 2 if control else 1}, v.position + Vector2(-16, -v.body_height(ArenaStage.BODY_HEIGHT) * 2.6), col, 28.0 if control else 24.0, 1.0, "")


# Plays once near the persistent icon at about twice its size. Returns false when the atlas has no row for it.
func _status_sprite_oneshot(v, cat: String) -> bool:
	var sprite_id: String = str(VfxLibrary.CATEGORY_SPRITE.get(cat, ""))
	var frames: Dictionary = AssetVfx.frames(sprite_id) if sprite_id != "" else {}
	if frames.is_empty():
		return false
	var sc: float = v.scale_shown
	var slot: Array = STATUS_SPRITE_SLOTS.get(sprite_id, [Vector2.ZERO, 32.0, 1.0])
	# Pulled slightly towards the body so the status reads clearly without covering the sprite.
	var pos: Vector2 = _stage._body(v) + (slot[0] as Vector2) * 0.8 * sc
	var life := clampf(float((frames["regions"] as Array).size()) / float(frames["fps"]), 0.6, 1.1)
	_stage._pfx.spawn_asset(pos, STATUS_SPRITE_ONESHOT * sc, frames, life, false, Color(1, 1, 1, 0.85))
	return true


# Older cores report a blocked hit as damage 0 with `protected` set.
func on_protect_blocked(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", ev.get("target_id", ""))))
	if v == null or not v.is_drawable():
		return
	var c: Vector2 = _stage._body(v)
	if ev.get("protect_move_id", v.status_sources.get("protect", {}).get("move_id", "")) == "adventure_belly_block":
		var incoming := -_stage.dir_to_display(ArenaStage._vec(ev.get("incoming", Vector2.ZERO)))
		if incoming.is_zero_approx():
			var source = _stage._views.get(str(ev.get("source_id", "")))
			incoming = v.position.direction_to(source.position) if source != null else SpriteLibrary.dir_vector(v.dir)
		v.belly_push = incoming
		v.belly_hit = UnitView.BELLY_HIT_TIME
		var belly: Vector2 = c + incoming * v.radius * 0.50
		_stage._fx.spawn_signature_scene("belly_rebound", belly, belly + incoming * 22.0, v.radius + 6.0, 0.35, true)
	else:
		_stage._fx.spawn_prim("barrier", c, c, PROTECT_COLOR, {"r": 40.0 * v.scale_shown, "life": 0.35})
		_stage._fx.spawn_ring(c, 30.0 * v.scale_shown, 52.0 * v.scale_shown, Color.WHITE, 3.0, 0.3)
	_stage._spawn_key("battle.fx.protected", {}, _stage._body(v, 2.6), PROTECT_COLOR, 30.0, 0.9)


# The target's type is immune to the status.
func on_status_no_effect(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if v == null or not v.is_drawable():
		return
	_stage._spawn_key("battle.fx.no_effect", {}, _stage._body(v, 2.6), Color("c3ccd2"), 26.0, 1.0)


func _show_status_move(ev: Dictionary, v, status: String, move_id: String) -> bool:
	if SKARMORY_ARMOR_MOVES.has(move_id) and status.begins_with("defense_up"):
		return true
	if move_id == "adventure_elastic_snap" and status in ["defense_up_1", "defense_down_1"]:
		return true
	if move_id == "adventure_magnetic_marker" and status == "mark":
		if not bool(ev.get("refreshed", false)):
			_stage._fx.spawn_signature_scene("magnetic_lock", _stage._body(v), v.position, v.radius + 8.0, 0.42, true)
		return true
	if move_id == "johto_togepi_safeguard" and status == "crit_guard":
		if not ev.get("refreshed", false):
			var source = _stage._views.get(str(ev.get("source_id", "")))
			var at := _stage._body(v, 0.74)
			var start := _stage._body(source, 1.06) if source != null else at + Vector2.UP * 20.0
			_stage._fx.spawn_signature_scene("safeguard_shell", start, at, v.radius + 8.0, 0.50, true)
		return true
	if move_id == "adventure_dread_seal" and status == "attack_down_1":
		return true
	return false


func on_status_stacks(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if v == null or not v.visible:
		return
	var sid: String = str(ev.get("status", ""))
	if _show_status_move(ev, v, sid, str(ev.get("move_id", ""))):
		return
	var col: Color = UnitView.CATEGORY_COLORS.get(_stage._status_cat(sid), Color.WHITE)
	_stage._fx.spawn_ring(_stage._body(v), 10.0, 30.0, col, 3.0, 0.3)
	_stage._spawn_key("battle.fx.status_stacks", {"status": BattleText.status_ref(sid), "stacks": int(ev.get("stacks", 1))}, _stage._body(v, 2.6), col, 24.0, 0.9)


func on_status_expired(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var sid: String = str(ev.get("status", ""))
	var rec: Dictionary = _stage._aura_rec.get(uid, {})
	rec.erase(sid)
	var v = _stage._views.get(uid)
	if v != null and v.is_drawable() and ev.get("reason", "") in ["expired", "replaced"]:
		if sid == "rooted" and ev.get("move_id") == "adventure_volt_net":
			_stage._fx.spawn_signature_scene("volt_net_fray", v.position, v.position, v.radius + 11.0, 0.34, true)
		elif sid == "mark" and ev.get("move_id") == "adventure_magnetic_marker":
			_stage._fx.spawn_signature_scene("magnetic_release", _stage._body(v), v.position, v.radius + 8.0, 0.29, true)
	if v != null and v.is_drawable() and _stage._status_cat(sid) == "protect" and ev.get("move_id", "") != "adventure_belly_block":
		# The barrier breaks into hexagonal shards.
		var c: Vector2 = _stage._body(v)
		var pts := PackedVector2Array()
		for k in 6:
			var a := TAU * float(k) / 6.0
			pts.append(c + Vector2(cos(a), sin(a)) * 40.0 * v.scale_shown)
		_stage._fx.spawn_shards(pts, c, PROTECT_COLOR, 0.5)


func draw_status_fx(ci: CanvasItem, v) -> void:
	if v.statuses.is_empty() or v.faint_time >= 0.0:
		return
	var a: float = v.current_alpha()
	var c: Vector2 = _stage._body(v)
	var sc: float = v.scale_shown
	var low := _stage.is_low_effects()
	if v.statuses.has("rooted") and v.status_sources.get("rooted", {}).get("move_id") == "adventure_volt_net":
		EnergyShapes.draw_volt_mesh(ci, v.position, v.radius + 11.0, _stage._time,
			1.0 - clampf(v.root_close_left / 0.25, 0.0, 1.0), v.root_mesh_axis)
	if v.statuses.has("attack_down_1") and v.status_sources.get("attack_down_1", {}).get("move_id") == "adventure_dread_seal":
		EnergyShapes.draw_dread_mark(ci, c - Vector2(0, 11.0 * sc), _stage._time, a)
	if v.statuses.has("mirror_wall"):
		EnergyShapes.draw_mirror_wall(ci, c, SpriteLibrary.dir_vector(v.dir), v.radius + 19.0)
	var drawn := _status_drawn
	drawn.clear()
	for sid in v.statuses:
		var aura := _stage._aura_of(str(v.unit_id), str(sid))
		if aura == "" or drawn.has(aura):
			continue
		if aura == "slow" and v.statuses.has("rooted"):
			continue
		drawn[aura] = true
		var col: Color = UnitView.CATEGORY_COLORS.get(_stage._status_cat(str(sid)), Color.WHITE)
		var status_move := str(v.status_sources.get(sid, {}).get("move_id", ""))
		match aura:
			"blades":
				for k in (2 if low else 3):
					var ang := _stage._time * 4.0 + TAU * float(k) / (2.0 if low else 3.0)
					var q := c + Vector2(cos(ang) * 30.0 * sc, sin(ang) * 13.0 * sc)
					GlyphShapes.draw_orbit_item(ci, "blade", q, ang + PI * 0.5, 8.0 * sc, Color(col.lightened(0.2), 0.95 * a))
				var pulse := 0.5 + 0.5 * sin(_stage._time * 5.0)
				GlyphShapes.draw_glyph(ci, "sword", c + Vector2(22.0 * sc, -22.0 * sc), 7.0 + pulse, Color(col, a))
			"focus":
				var pulse2 := 0.5 + 0.5 * sin(_stage._time * 6.0)
				ci.draw_circle(c + Vector2(0, -8.0 * sc), (14.0 + 4.0 * pulse2) * sc, Color(col, 0.16 * a))
				if not low:
					for k in 4:
						var ang2 := TAU * float(k) / 4.0 + PI * 0.25
						var d2 := Vector2(cos(ang2), sin(ang2))
						var ph2 := fmod(_stage._time * 1.6 + float(k) * 0.25, 1.0)
						var o2 := c + Vector2(0, -8.0 * sc) + d2 * (34.0 - 22.0 * ph2) * sc
						ci.draw_line(o2, o2 + d2 * 7.0 * sc, Color(col.lightened(0.3), ph2 * a), 2.0)
				GlyphShapes.draw_glyph(ci, "crit", c + Vector2(-22.0 * sc, -22.0 * sc), 7.0 + 1.5 * pulse2, Color(col, a))
			"guard_up":
				var sw := fmod(_stage._time * 2.0, TAU)
				ci.draw_arc(c, 28.0 * sc, sw, sw + 1.0, 10, Color(col, 0.75 * a), 3.0, true)
				ci.draw_arc(c, 28.0 * sc, sw + PI, sw + PI + 1.0, 10, Color(col, 0.75 * a), 3.0, true)
			"static":
				for side in [-1.0, 1.0]:
					var x: float = side * (v.radius + 8.0)
					var bob := sin(_stage._time * 5.0 + side) * 3.5 * sc
					GlyphShapes.draw_glyph(ci, "bolt", c + Vector2(x, bob), 12.0 * sc, Color(col, a))
			"zzz":
				var bob := sin(_stage._time * 2.6) * 3.0 * sc
				GlyphShapes.draw_glyph(ci, "zzz", c + Vector2(v.radius + 10.0, -12.0 * sc + bob), 13.0 * sc, Color(col.lightened(0.3), a))
			"stars":
				for k in 3:
					var ang5 := _stage._time * 4.0 + TAU * float(k) / 3.0
					var q5: Vector2 = v.position - Vector2(0, v.head_height() + 6.0) + Vector2(cos(ang5) * (v.radius + 5.0), sin(ang5) * 6.0 * sc)
					GlyphShapes.draw_starburst(ci, q5, 7.5 * sc, 5, Color(col.lightened(0.2), a), 0.45)
			"ice":
				_draw_status_ice(ci, v, Color(col, a), low)
			"barrier":
				var fade := lerpf(0.50, 1.0, clampf(v.status_left(str(sid)) / 0.38, 0.0, 1.0))
				if status_move == "adventure_belly_block":
					var axis := SpriteLibrary.dir_vector(v.dir)
					var belly: Vector2 = c + axis * v.radius * 0.42
					ci.draw_arc(belly, v.radius * 0.82, axis.angle() - 0.91, axis.angle() + 0.91, 15, Color("ffc98a", 0.53 * a * fade), 2.7, true)
				else:
					var r6 := maxf(v.radius + 12.0, 33.0 * sc)
					GlyphShapes.draw_barrier(ci, c, r6, PROTECT_COLOR, a * fade, _stage._time, false)
			"guard_plates":
				for side in [-1.0, 1.0]:
					var offset: float = side * (v.radius + 11.0)
					var shield: Vector2 = c + Vector2(offset, -4.0)
					var edge := PackedVector2Array([shield + Vector2(-8, -9) * sc, shield + Vector2(8, -9) * sc,
						shield + Vector2(7, 5) * sc, shield + Vector2(0, 11) * sc, shield + Vector2(-7, 5) * sc])
					ci.draw_colored_polygon(edge, Color(col.darkened(0.45), 0.80 * a))
					edge.append(edge[0])
					ci.draw_polyline(edge, Color(col, a), 2.8, true)
			"phase":
				var ellipse: float = v.radius + 8.0
				ci.draw_arc(c, ellipse, _stage._time * 0.85, _stage._time * 0.85 + 1.02, 12, Color(col, 0.8 * a), 3.0, true)
				ci.draw_arc(c, ellipse, _stage._time * 0.85 + PI, _stage._time * 0.85 + PI + 1.02, 12, Color(col, 0.8 * a), 3.0, true)
			"heal_block":
				UnitView.draw_status_icon(ci, c + Vector2(v.radius + 11.0, -8.0), "heal_block", 8.0 * sc, a)
			"rage":
				_draw_status_flare(ci, v, Color("ff5363", a), true, low)
			"regen":
				if status_move == "canon_aqua_ring@vaporeon":
					NatureShapes.draw_aqua_ring(ci, c + Vector2(0.0, 5.0), v.radius + 14.0, _stage._time, v.aqua_ring_pulse / UnitView.AQUA_RING_PULSE_TIME, a)
					continue
				var ph3 := fmod(_stage._time * 1.2, 1.0)
				var p3 := Vector2(v.position.x + 14.0 * sc, v.position.y - (20.0 + ph3 * 30.0) * sc)
				var hc := Color(ArenaStage.HEAL_COLOR, (1.0 - ph3) * a)
				ci.draw_line(p3 - Vector2(4, 0), p3 + Vector2(4, 0), hc, 2.5)
				ci.draw_line(p3 - Vector2(0, 4), p3 + Vector2(0, 4), hc, 2.5)
			"flames":
				_draw_status_flare(ci, v, Color(col, a), false, low)
			"bubbles":
				for k in (2 if low else 3):
					var ph := fmod(_stage._time * 0.85 + float(k) / 3.0, 1.0)
					var side := 1.0 if k == 1 else -1.0
					var q := c + Vector2(side * (v.radius + 8.0), (18.0 - ph * 33.0) * sc)
					var r := (4.5 + float(k % 2) * 2.8) * sc
					ci.draw_circle(q, r, Color(col.darkened(0.45), 0.72 * a))
					ci.draw_arc(q, r, 0.0, TAU, 13, Color(col.lightened(0.28), 0.88 * a), 2.2, true)
			"slow", "snare":
				if status_move == "johto_umbreon_mean_look":
					var fade := clampf(v.status_left(str(sid)) / 0.32, 0.0, 1.0)
					EnergyShapes.draw_mean_look_mark(ci, v.position, v.radius + 8.0, a * fade)
				else:
					_draw_movement_status(ci, v, aura == "snare", Color(col, a))
			"debuff":
				var phase := fmod(_stage._time * 1.2, 1.0)
				var mote: Vector2 = v.position + Vector2(-18, -38 + phase * 24.0) * sc
				ci.draw_circle(mote, 2.5 * sc, Color(col, 0.65 * (1.0 - phase) * a))
			"mark":
				if status_move == "adventure_magnetic_marker":
					EnergyShapes.draw_magnetic_mark(ci, c, v.radius + 7.0, _stage._time, a)
					continue
				var rr := 26.0 * sc + sin(_stage._time * 5.0) * 2.0
				var spin := _stage._time * 1.5
				for k in 4:
					var ang8 := spin + PI * 0.5 * float(k)
					ci.draw_arc(c, rr, ang8 - 0.35, ang8 + 0.35, 6, Color(UnitView.STATUS_COLORS["mark"], 0.9 * a), 2.5, true)
			"taunt":
				var pulse9 := 0.5 + 0.5 * sin(_stage._time * 8.0)
				ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.42))
				ci.draw_arc(Vector2.ZERO, v.radius + 14.0 + pulse9 * 6.0, 0.0, TAU, 32, Color(UnitView.STATUS_COLORS["taunt"], 0.85 * a), 4.0, true)
				ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_movement_status(ci: CanvasItem, v, rooted: bool, col: Color) -> void:
	var radius: float = v.radius + 12.0
	if rooted:
		var root_move := str((v.status_sources.get("rooted", {}) as Dictionary).get("move_id", ""))
		if root_move == "adventure_volt_net":
			return
		if root_move == "adventure_binding_vine":
			NatureShapes.draw_binding_vines(ci, v.position, radius, 1.0 - clampf(v.root_close_left / 0.25, 0.0, 1.0))
			return
		radius += 14.0 * pow(v.root_close_left / 0.25, 2.0)
		# Four anchored clamps sit outside the faction ring.
		for side in [-1.0, 1.0]:
			for depth in [-1.0, 1.0]:
				var corner: Vector2 = v.position + Vector2(side * radius, depth * radius * 0.39)
				var clamp_shape := PackedVector2Array([corner - Vector2(side * 9.0, 0), corner,
					corner - Vector2(0, depth * 7.0), corner - Vector2(side * 3.0, depth * 13.0)])
				ci.draw_polyline(clamp_shape, Color(col.darkened(0.62), col.a), 6.0, true)
				ci.draw_polyline(clamp_shape, col, 3.3, true)
		return
	ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.45))
	for k in 3:
		var start := _stage._time * 1.3 + TAU * float(k) / 3.0
		ci.draw_arc(Vector2.ZERO, radius, start, start + 1.18, 12, Color(col.darkened(0.55), col.a), 8.0, true)
		ci.draw_arc(Vector2.ZERO, radius, start, start + 1.18, 12, col, 4.5, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_status_ice(ci: CanvasItem, v, col: Color, low: bool) -> void:
	var sc: float = v.scale_shown
	for side in [-1.0, 1.0]:
		var foot: Vector2 = v.position + Vector2(side * (v.radius + 4.0), 1.0)
		var shard := PackedVector2Array([foot + Vector2(-8, 2) * sc, foot + Vector2(-6, -18) * sc,
			foot + Vector2(side * 5.0, -34.0) * sc, foot + Vector2(8, -14) * sc, foot + Vector2(8, 2) * sc])
		ci.draw_colored_polygon(shard, Color(col.darkened(0.25), 0.68 * col.a))
		shard.append(shard[0])
		ci.draw_polyline(shard, Color(col.lightened(0.3), col.a), 2.8, true)
		if not low:
			ci.draw_line(foot + Vector2(side * 5.0, -32.0) * sc, foot, Color(col, 0.75 * col.a), 2.0, true)


func _draw_status_flare(ci: CanvasItem, v, col: Color, rage: bool, low: bool) -> void:
	var sc: float = v.scale_shown
	var radius: float = v.radius + (15.0 if rage else 5.0)
	for side in [-1.0, 1.0]:
		var foot: Vector2 = v.position + Vector2(side * radius, 4.0 if rage else -3.0)
		var height := (35.0 if rage else 20.0) + sin(_stage._time * 6.5 + side * 1.2) * (5.0 if rage else 3.0)
		var plume := PackedVector2Array([foot + Vector2(-side * 7.0, 0.0) * sc, foot + Vector2(-side * 7.0, -height * 0.55) * sc,
			foot + Vector2(-side * 2.0, -height * 0.43) * sc, foot + Vector2(-side * 1.0, -height) * sc,
			foot + Vector2(side * 9.0, -height * 0.44) * sc, foot + Vector2(side * 6.0, 2.0) * sc])
		ci.draw_colored_polygon(plume, Color(col, 0.90 * col.a))
		if not low:
			ci.draw_line(foot, foot + Vector2(side * 3.0, -height * 0.42) * sc, Color(col.lightened(0.52), 0.92 * col.a), 2.8, true)
