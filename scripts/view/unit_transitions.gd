extends RefCounted

# Units entering and leaving through their ball, evolving and fainting, with the sound cues timed to these animations.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const RecoveryFx := preload("res://scripts/view/recovery_fx.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")

const SILHOUETTE_TINT := 12.0  # Red channel value that makes the unit shader draw a solid silhouette.
const RECALL_RED := Color("ff4136")

var _stage: ArenaStage
var _recovery: RecoveryFx


func _init(p_stage: ArenaStage, recovery: RecoveryFx) -> void:
	_stage = p_stage
	_recovery = recovery


func on_unit_fainted(ev: Dictionary) -> void:
	_recovery.flush_periodic_totals(true, str(ev.get("unit_id", "")))
	var v = _stage._ensure_view(str(ev.get("unit_id", "")))
	if v != null:
		v.start_faint()
		_stage._fx.spawn_ring(v.position, 10.0, 44.0, Color(0.8, 0.75, 0.7), 4.0, 0.5, 0.45)
		if not _stage.is_low_effects():
			# Dust when the body reaches the ground.
			_stage._fx.spawn_prim("debris", v.position + Vector2(0, -2), v.position, ArenaStage.FAINT_DUST,
				{"style": "dust", "n": 8, "life": 0.55, "delay": v.faint_landing_time()})


func on_swapped(ev: Dictionary) -> void:
	var side: String = str(ev.get("side", ""))
	var col := _stage._side_color(side)
	var out = _stage._views.get(str(ev.get("out_id", "")))
	if out != null and out.is_drawable() and out.faint_time < 0.0:
		# Recall: the silhouette shrinks into the ball behind its spawn point (drawn by _draw_recall_ghost).
		var tex: Texture2D = out.current_texture()
		if tex != null:
			_stage._ghosts.append({"tex": tex, "rect": out.posed_rect(tex, out.current_scale()), "t": 0.0, "color": col,
				"life": ArenaStage.RECALL_LIFE, "to": _stage._ball_point(out), "beam": not _stage.is_low_effects()})
		_stage._fx.spawn_ring(out.position, 6.0, 40.0, col, 3.5, 0.35, 0.45)
		_sfx_cue("view_ball_recall", out, ev)
		out.visible = false
		out.shield_left = 0.0
	# unit_spawned follows with the spawn point and plays the entrance; only make sure the view exists.
	_stage._ensure_view(str(ev.get("in_id", "")))


# The sprite appears only when the ball opens. Low-effect mode skips the throw and shows a ring instead.
func ball_enter_fx(v, ev: Dictionary = {}) -> void:
	var col := _stage._side_color(v.side)
	if _stage.is_low_effects():
		v.start_enter()
		_stage._fx.spawn_ring(v.position, 8.0, 46.0, col, 4.0, 0.45, 0.45)
		_sfx_cue("view_ball_open", v, ev)
		return
	v.start_enter(UnitView.ENTER_BALL_TIME)
	_stage._fx.spawn_ball_enter(v.position, _stage._ball_point(v), col, UnitView.ENTER_BALL_TIME, v.body_height(ArenaStage.BODY_HEIGHT))
	# Timed to the ball opening on the ground, not to the throw.
	_sfx_cue("view_ball_open", v, ev, UnitView.ENTER_BALL_TIME)


# delay runs on the view clock.
func _sfx_cue(type: String, v, src: Dictionary, delay: float = 0.0) -> void:
	var cue := {"type": type, "unit_id": str(v.unit_id), "side": str(v.side)}
	if src.has("time"):
		cue["time"] = float(src["time"]) + delay
	if delay <= 0.0:
		_stage.sfx_cue.emit(cue)
	else:
		_stage._cue_pending.append({"at": _stage._time + delay, "ev": cue})


func flush_sfx_cues() -> void:
	var due: Array[Dictionary] = []
	var keep: Array[Dictionary] = []
	for c in _stage._cue_pending:
		if float(c["at"]) <= _stage._time + 0.000001:
			due.append(c["ev"])
		else:
			keep.append(c)
	_stage._cue_pending = keep
	for cue in due:
		_stage.sfx_cue.emit(cue)


# The silhouette turns white, then red, and shrinks faster and faster towards the ball.
func draw_recall_ghost(ci: CanvasItem, g: Dictionary) -> void:
	var p: float = clampf(float(g["t"]) / float(g["life"]), 0.0, 1.0)
	var r: Rect2 = g["rect"]
	var to: Vector2 = g["to"]
	var pull := p * p
	var c := r.get_center().lerp(to, pull)
	var sc := maxf(0.04, 1.0 - 0.96 * pull)
	var sz := Vector2(r.size.x * sc * (1.0 - 0.25 * p), r.size.y * sc)
	var ball_a := minf(1.0, p * 6.0) * (1.0 - maxf(0.0, p - 0.85) / 0.15)
	# Partners keep a white silhouette: the marker needs red >= 8, which cannot express their mint colour.
	var partner := g.has("recall")
	var rc: Color = g.get("recall", RECALL_RED)
	if bool(g.get("beam", true)):
		var ba := sin(minf(1.0, p * 1.15) * PI) * 0.5 + 0.5 * (1.0 - p)
		ci.draw_line(to, c, Color(rc, 0.35 * ba), 2.0 + 8.0 * (1.0 - p))
		ci.draw_line(to, c, Color(1, 0.86, 0.82, 0.85 * ba) if not partner else Color(rc.lightened(0.6), 0.85 * ba), 2.0)
	# Silhouette marker (red >= 8). Going quickly to pure red hides any leftover sprite colour.
	var red := 0.0 if partner else minf(1.0, p * 5.0)
	var tint := Color(SILHOUETTE_TINT, lerpf(1.0, 0.28, red), lerpf(1.0, 0.25, red))
	ci.draw_texture_rect(g["tex"], Rect2(c - sz * 0.5, sz), false, Color(tint, 1.0 - maxf(0.0, p - 0.8) * 5.0))
	GlyphShapes.draw_ball(ci, to, 8.0, 0.0, ball_a, rc if partner else GlyphShapes.BALL_RED)
	if p > 0.75:
		var k := (p - 0.75) / 0.25
		ci.draw_circle(to, 5.0 + 9.0 * k, Color(1, 0.9, 0.88, 0.8 * (1.0 - k)))


func on_evolved(ev: Dictionary) -> void:
	var v = _stage._ensure_view(str(ev.get("unit_id", "")))
	if v == null or not v.visible or v.faint_time >= 0.0 or not _stage._end_beat.is_empty():
		return
	v.on_evolved()
	_sfx_cue("view_evolution_burst", v, ev)
