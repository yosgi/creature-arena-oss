extends RefCounted

# A partner evolves in the middle of a battle (scripts/battle/comeback.gd). The field goes dark and stands still, light
# gathers around the partner while it refuses to give up, then a flash shows its new form. The simulation waits
# meanwhile, so this runs on the clock of the view from the event alone.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")

const FADE := 0.22
const RAYS := 12
const LINE_LINGERS := 0.9   # the last line stays readable a little after the battle goes on
const DARK := Color(0.02, 0.04, 0.1)
const LIGHT := Color("fff3c4")

var _stage: ArenaStage
var _unit_id := ""
var _t := 0.0
var _seconds := 0.0
var _change := 0.0
var _color := Color.WHITE
var _line := ""
var _ray := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _ray_colors := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


# True while the field stands still, so positions must not be continued between snapshots.
func active() -> bool:
	return _unit_id != "" and _t < _seconds


func on_started(ev: Dictionary) -> void:
	var v = _stage._ensure_view(str(ev.get("unit_id", "")))
	if v == null:
		return
	_unit_id = str(ev["unit_id"])
	_t = 0.0
	_seconds = float(ev.get("seconds", 1.5))
	_change = float(ev.get("change", 0.8))
	var side := str(ev.get("side", ""))
	_color = TeamView.side_color(_stage.sim, _stage.viewer_side, side)
	var name := BattleText.unit_ref(_unit(), _stage.sim.config.data)
	var trainer := TeamView.trainer_name(_stage.sim, side)
	_line = BattleText.t("battle.comeback.refuse", {"name": name}) if trainer == "" \
		else BattleText.t("battle.comeback.refuse_who", {"who": BattleText.content_ref("", trainer), "name": name})
	_stage._transitions._sfx_cue("view_comeback", v, {})
	for n in 3:
		_stage._fx.spawn_ring(v.position, 96.0 - 18.0 * n, 14.0, _color, 4.0, 0.45 + 0.16 * n, 0.5)
	if not _stage.is_low_effects():
		_stage._fx.spawn_prim("converge", _stage._body(v), v.position, LIGHT, {"n": 18, "r": 84.0, "life": _change})


# Called with the "evolved" event, which arrives with the new form in the snapshot.
func on_changed(ev: Dictionary) -> void:
	if str(ev.get("unit_id", "")) != _unit_id:
		return
	var v = _stage._views.get(_unit_id)
	if v == null:
		return
	_t = maxf(_t, _change)
	_line = BattleText.t("battle.comeback.evolved", {"name": BattleText.unit_ref(_unit(), _stage.sim.config.data)})
	_stage._flash_t = ArenaStage.FLASH_LIFE
	_stage._flash_color = LIGHT
	_stage._shake_t = ArenaStage.SHAKE_LIFE * 0.6
	_stage._shake_amp = ArenaStage.SHAKE_AMP * 0.5
	for n in 3:
		_stage._fx.spawn_ring(v.position, 12.0, 80.0 + 34.0 * n, _color if n % 2 == 0 else LIGHT, 5.0, 0.4 + 0.14 * n, 0.45)
	if not _stage.is_low_effects():
		_stage._fx.spawn_prim("starburst", _stage._body(v), v.position, LIGHT, {"life": 0.5})


func _unit():
	return _stage.sim.units.get(_unit_id)


func process(delta: float) -> void:
	if _unit_id == "":
		return
	_t += delta
	var v = _stage._views.get(_unit_id)
	if v != null:
		# The outline flickers faster and faster until it is all light; the new form appears out of it.
		var p := clampf(_t / _change, 0.0, 1.0)
		var beat := 0.5 + 0.5 * sin(TAU * (2.0 * p + 5.0 * p * p))
		v.radiance = maxf(beat * p, smoothstep(0.85, 1.0, p)) if _t < _change else 1.0 - smoothstep(_change + 0.05, _change + 0.35, _t)
	if _t >= _seconds + LINE_LINGERS:
		if v != null:
			v.radiance = 0.0
		_unit_id = ""


# Darkness and rays on the floor, below every creature.
func draw_ground(ci: CanvasItem) -> void:
	if not active():
		return
	var v = _stage._views.get(_unit_id)
	if v == null:
		return
	var a := minf(smoothstep(0.0, FADE, _t), 1.0 - smoothstep(_seconds - FADE, _seconds, _t))
	ci.draw_rect(Rect2(Vector2.ZERO, _stage.arena_size), Color(DARK, 0.62 * a))
	var reach := lerpf(60.0, 190.0, smoothstep(0.0, _change, _t))
	ci.draw_set_transform(v.position, _t * 0.7, Vector2(1.0, 0.5))
	for n in RAYS:
		var mid := TAU * float(n) / float(RAYS)
		_ray[1] = Vector2.from_angle(mid - 0.09) * reach
		_ray[2] = Vector2.from_angle(mid + 0.09) * reach
		_ray_colors[0] = Color(LIGHT, 0.5 * a)
		_ray_colors[1] = Color(_color, 0.0)
		_ray_colors[2] = _ray_colors[1]
		ci.draw_polygon(_ray, _ray_colors)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func draw_line(font: Font, k: float) -> void:
	if _unit_id == "" or _line == "":
		return
	var v = _stage._views.get(_unit_id)
	if v == null:
		return
	# Away from the partner, so that the line never covers it.
	var low: bool = _stage._disp_to_screen(v.position).y > _stage.field_rect.get_center().y
	_stage.draw_battle_text(font, k, _line, LIGHT, 0.24 if low else 0.76)
