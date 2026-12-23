extends RefCounted

# Name tags under the creatures while the trainers are known (team_view.gd): whose creature it is, in the colour and
# with the mark of that player. Tags are never dropped; when two would overlap, one moves aside. They also stay off the
# rows of status icons and seconds, such as a raised shield.
# Text is laid out only when it changes, because the overlay is drawn every frame.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const INTRO_SECONDS := 5.0     # a creature that just came in is introduced with its own name as well
const GAP := 3.0

class Tag extends RefCounted:
	var unit_id := ""
	var side := ""
	var mark := 0
	var color := Color.WHITE
	var plate := Color.BLACK
	var born := 0.0
	var long := false
	var above := false
	var px := 0
	var name := ""
	var form := ""   # family and stage
	var line := TextLine.new()
	var width := 0.0
	var rect := Rect2()

var _stage: ArenaStage
var _tags: Dictionary = {}         # unit id -> Tag
var _order: Array[Tag] = []        # visible tags, from top to bottom
var _sim = null
var _locale := ""
var _mark := PackedVector2Array()


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


# Tags of the last frame, for tests and for text that avoids them.
func shown() -> Array[Tag]:
	return _order


func draw(font: Font, k: float) -> void:
	_order.clear()
	if not TeamView.has_trainers(_stage.sim):
		return
	if _sim != _stage.sim or _locale != Loc.get_locale():
		_sim = _stage.sim
		_locale = Loc.get_locale()
		_tags.clear()
	var px := maxi(_stage._min_px(), roundi(19.0 * k))
	for uid in _stage._views:
		var v = _stage._views[uid]
		if not v.visible or not v.is_drawable() or v.faint_time >= 0.0:
			if _tags.has(uid):
				_tags.erase(uid)
			continue
		var tag: Tag = _tags.get(uid)
		if tag == null:
			tag = Tag.new()
			tag.unit_id = str(uid)
			tag.side = str(v.side)
			tag.born = _stage._time
			tag.above = _stage._is_enemy(tag.side)
			_tags[uid] = tag
		_fit(tag, font, px, _stage._time - tag.born < INTRO_SECONDS, "%s/%d" % [v.creature_id, v.evolution_stage])
		# Opponents come from above and wear their tag over the health bar, so that tags do not cover the creatures
		# when both sides meet.
		if tag.above:
			_place(tag, _stage._disp_to_screen(Vector2(v.position.x, v.position.y - v.head_height() - 9.0)) - Vector2(0.0, float(px) * 1.4))
		else:
			_place(tag, _stage._disp_to_screen(v.position + Vector2(0.0, 20.0 + v.radius * 0.45)))
	_separate()
	for tag in _order:
		_draw(tag)


func _fit(tag: Tag, font: Font, px: int, long: bool, form: String) -> void:
	var name := TeamView.trainer_name(_sim, tag.side)
	if tag.px == px and tag.long == long and tag.form == form and tag.name == name:
		return
	tag.px = px
	tag.long = long
	tag.form = form
	tag.name = name
	tag.mark = TeamView.mark(_sim, _stage.viewer_side, tag.side)
	tag.color = TeamView.side_color(_sim, _stage.viewer_side, tag.side)
	tag.plate = Color(tag.color.darkened(0.78), 0.86)
	var creature := BattleText.resolve(_stage._unit_ref(tag.unit_id))
	var text := name
	if name == "":
		text = creature
	elif long:
		text = "%s · %s" % [name, creature]
	tag.line.clear()
	tag.line.add_string(BattleText.shown(font, text), font, px)
	tag.width = tag.line.get_size().x + float(px) * 1.75


func _place(tag: Tag, at: Vector2) -> void:
	var h := float(tag.px) * 1.4
	var field := _stage.field_rect
	var x := at.x - tag.width * 0.5
	var y := at.y
	if field.size.x > tag.width:
		x = clampf(x, field.position.x + 2.0, field.end.x - tag.width - 2.0)
	if field.size.y > h * 4.0:
		y = clampf(y, field.position.y + 2.0, field.end.y - h - 2.0)
	tag.rect = Rect2(x, y, tag.width, h)
	for _try in 8:
		var row := _covered_row(tag.rect)
		if row.size.y <= 0.0:
			break
		# Away from the creature; at the top of the field there is only room below the row.
		var up := row.position.y - h - GAP
		tag.rect.position.y = up if tag.above and up >= field.position.y + 2.0 else row.end.y + GAP
	y = tag.rect.position.y
	var i := _order.size()
	while i > 0 and _order[i - 1].rect.position.y > y:
		i -= 1
	_order.insert(i, tag)


func _covered_row(rect: Rect2) -> Rect2:
	for row in _stage._status_rows:
		if rect.intersects(row["rect"]):
			return row["rect"]
	return Rect2()


func _separate() -> void:
	for i in range(1, _order.size()):
		var tag := _order[i]
		for _try in 8:
			var from := tag.rect.position.y
			for j in i:
				if tag.rect.grow(GAP * 0.5).intersects(_order[j].rect):
					tag.rect.position.y = _order[j].rect.end.y + GAP
			var row := _covered_row(tag.rect)
			if row.size.y > 0.0:
				tag.rect.position.y = row.end.y + GAP
			if tag.rect.position.y == from:
				break
	# Pushed out at the bottom: line up from there upwards.
	var bottom := _stage.field_rect.end.y - 2.0
	for i in range(_order.size() - 1, -1, -1):
		var rect := _order[i].rect
		if rect.end.y <= bottom or _stage.field_rect.size.y < rect.size.y * 4.0:
			break
		_order[i].rect.position.y = bottom - rect.size.y
		bottom = _order[i].rect.position.y - GAP


func _draw(tag: Tag) -> void:
	var ci := _stage._overlay
	var r := tag.rect
	ci.draw_rect(r, tag.plate)
	ci.draw_rect(r, tag.color, false, maxf(1.5, float(tag.px) * 0.09))
	var h := r.size.y
	draw_mark(ci, Vector2(r.position.x + h * 0.5, r.get_center().y), h * 0.3, tag.mark, tag.color)
	_stage._note_text(tag.px)
	var size := tag.line.get_size()
	tag.line.draw(ci.get_canvas_item(), Vector2(r.position.x + float(tag.px) * 1.3, r.get_center().y - size.y * 0.5), tag.color.lightened(0.45))


# Triangle, diamond or cross, see team_view.gd.
func draw_mark(ci: CanvasItem, c: Vector2, r: float, mark: int, color: Color) -> void:
	match mark:
		TeamView.MARK_FIRST:
			_mark.resize(3)
			_mark[0] = c + Vector2(0.0, -r)
			_mark[1] = c + Vector2(r, r * 0.8)
			_mark[2] = c + Vector2(-r, r * 0.8)
			ci.draw_colored_polygon(_mark, color)
		TeamView.MARK_SECOND:
			_mark.resize(4)
			_mark[0] = c + Vector2(0.0, -r * 1.15)
			_mark[1] = c + Vector2(r * 1.15, 0.0)
			_mark[2] = c + Vector2(0.0, r * 1.15)
			_mark[3] = c + Vector2(-r * 1.15, 0.0)
			ci.draw_colored_polygon(_mark, color)
		_:
			var w := maxf(2.0, r * 0.45)
			ci.draw_line(c + Vector2(-r, -r) * 0.75, c + Vector2(r, r) * 0.75, color, w, true)
			ci.draw_line(c + Vector2(r, -r) * 0.75, c + Vector2(-r, r) * 0.75, color, w, true)
