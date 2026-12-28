extends RefCounted

# The timed press on the field (scripts/battle/timed_press.gd): a ring in the player's colour closes on the player's own
# creature. When it meets the bright band around the creature the player presses the button shown beside it.
# Drawn from the events alone, on the real clock, so slow motion and dropped snapshots do not disturb it. Texts are laid
# out when an event arrives; nothing is created while drawing.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const SPREAD := 2.0            # size of the ring when a prompt opens, as a multiple of the band
const LEAD := 0.9
const RESULT_LIFE := 0.95
const FADE := 0.16
const RECENT := 5              # snapshots that tell the time of the moment; older ones know nothing of a stall since
const WAIT := 1.2              # how long a stopped ring waits for the referee
const HOLD := 0.06             # a perfect press holds the own creature this long, in the picture alone
const DASHES := 10             # the second seat of a couch has a broken ring, so colour is not the only difference
const LESSON := 3.2            # how long the first explanation stays
const FINGER := 48.0           # least size of a place to tap, in pixels of the page
const TRAIL := 0.4             # a finger lands where the button was seen this long ago: it follows the creature
const SPARKS := 7
const CALM := 0.4              # how much of the glow is left on a sad day
const INK := Color(0.03, 0.06, 0.1)
const LIGHT := Color("fff6d2")
const PERFECT := Color("ffe06a")

class Prompt extends RefCounted:
	var id := 0
	var unit_id := ""
	var guard := true
	var due := 0.0          # in the time of the battle
	var moment := 0.0       # real seconds
	var guesses: Array[float] = []   # the moment by each of the last snapshots
	var told := -1.0        # time of the snapshot that gave the last one
	var good := 0.17
	var perfect := 0.07
	var closed_at := -1.0   # taken back or missed: fades
	var grade := ""
	var done_at := -1.0
	var stopped_at := -1.0  # pressed on this device: the ring stands until the referee answers
	var press_r := 1.0      # size of the ring when it was stopped
	var both_at := -1.0     # both partners were in time
	var at := Vector2.ZERO  # last place of the creature on the screen
	var r := 40.0
	var word := TextLine.new()
	var gain := TextLine.new()
	var both := TextLine.new()
	var both_box := Rect2() # where the shared word was drawn last
	var guarded := TextLine.new()
	var kept := 0           # damage a guard kept off
	var lesson_until := -1.0
	var button := Rect2()   # where the button and the lesson were drawn last: both can be tapped
	var lesson := Rect2()
	var trail: Array = []   # [time, button] of the last moments
	var way := 0.0          # side of the creature the button is on; it stays there, so a finger finds it

var _stage: ArenaStage
var _prompts: Dictionary = {}   # side -> Prompt
var _keys: Dictionary = {}      # side -> {label, x, y}: whose prompts to show, the button, and where the hand lies
var _labels: Dictionary = {}    # side -> TextLine
var _lessons: Dictionary = {}   # side -> TextLine
var _px := 0
var quiet := false              # a sad day in the story: a good press is seen, but nothing blazes


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


# Whose prompts this screen shows, from the page: {side: {key, x, y}}.
func set_keys(data: Dictionary) -> void:
	if data.hash() == _keys.hash():
		return
	_keys = data.duplicate(true)
	_labels.clear()
	_lessons.clear()


static func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0


# The page saw the press of its player: {side, prompt, off}. The ring stops at once and says nothing yet.
func stop(ring: Dictionary) -> void:
	var p: Prompt = _prompts.get(str(ring.get("side", "")))
	if p == null or p.id != int(ring.get("prompt", -1)) or p.done_at >= 0.0 or p.closed_at >= 0.0 or p.stopped_at >= 0.0:
		return
	p.stopped_at = _now()
	p.press_r = _size(p, p.moment + float(ring.get("off", 0.0)))


func handle(ev: Dictionary) -> void:
	if str(ev["type"]) == "timing_together":
		_share(ev)
		return
	var side := str(ev.get("side", ""))
	if not _keys.has(side):
		return
	var type := str(ev["type"])
	var p: Prompt = _prompts.get(side)
	if type == "timing_open":
		if p == null:
			p = Prompt.new()
			_prompts[side] = p
		p.id = int(ev.get("prompt", 0))
		p.unit_id = str(ev.get("unit_id", ""))
		p.guard = str(ev.get("kind", "")) == "guard"
		p.good = float(ev.get("good", 0.17))
		p.perfect = float(ev.get("perfect", 0.07))
		p.closed_at = -1.0
		p.done_at = -1.0
		p.stopped_at = -1.0
		p.both_at = -1.0
		p.kept = 0
		p.guarded.clear()
		p.button = Rect2()
		p.trail.clear()
		p.lesson = Rect2()
		p.way = 0.0
		p.grade = ""
		_aim(p, ev)
		if bool(ev.get("first", false)):
			p.lesson_until = _now() + LESSON
		return
	if p == null or p.id != int(ev.get("prompt", -1)):
		return
	match type:
		"timing_moved":
			_aim(p, ev)
		"timing_closed":
			p.closed_at = _now()
		"timing_result":
			_finish(p, side, ev)
		"timing_guarded":
			_guarded(p, side, int(ev.get("amount", 0)))


func _aim(p: Prompt, ev: Dictionary) -> void:
	p.due = float(ev.get("time", _stage.sim.elapsed)) + float(ev.get("left", 0.0))
	p.guesses.clear()
	p.told = -1.0
	_settle(p, _now())


# An event may be much older than the snapshot it came with, and several snapshots can arrive at once: the one that came
# through fastest tells the real time of the moment. Only the last few count: when the referee itself stood still for a
# while, the hit comes later as well. The page does the same for the press (adventure/web/game/timing.js).
func _settle(p: Prompt, now: float) -> void:
	if p.stopped_at >= 0.0 or p.closed_at >= 0.0 or p.told == _stage.sim.elapsed:
		return
	p.told = _stage.sim.elapsed
	p.guesses.append(now + p.due - p.told)
	if p.guesses.size() > RECENT:
		p.guesses.pop_front()
	p.moment = p.guesses.min()


func _finish(p: Prompt, side: String, ev: Dictionary) -> void:
	p.grade = str(ev.get("grade", ""))
	p.done_at = _now()
	if p.stopped_at < 0.0:
		p.press_r = _size(p, p.done_at)
	var font: Font = Loc.font()
	var px := maxi(_stage._min_px(), roundi((36.0 if p.grade == "perfect" else 30.0) * _stage.view_scale / 1.5))
	var key := "battle.timing." + p.grade
	p.word.clear()
	p.word.add_string(BattleText.shown(font, BattleText.t(key)), font, px)
	p.gain.clear()
	var reward := str(ev.get("reward", ""))
	if reward != "":
		var amount := roundi(float(ev.get("amount", 0.0)) * 100.0)
		p.gain.add_string(BattleText.shown(font, BattleText.t("battle.timing.gain_ultimate" if reward == "ultimate" else "battle.timing.gain_energy", {"n": amount})), font, maxi(_stage._min_px(), roundi(px * 0.66)))
	if not (p.grade == "good" or p.grade == "perfect"):
		return
	var v = _stage._views.get(p.unit_id)
	if v == null:
		return
	if p.grade == "perfect" and not quiet:
		v.hit_stop(HOLD)
	_stage._fx.spawn_ring(v.position, 12.0, 60.0 if quiet else 96.0, PERFECT if p.grade == "perfect" else LIGHT, 4.0, 0.42, 0.5 * _glow())


# The guarded attack really hit, and hit softer. An attack that missed gets no such word.
func _guarded(p: Prompt, side: String, amount: int) -> void:
	if amount <= 0 or p.done_at < 0.0:
		return
	p.kept += amount
	var font: Font = Loc.font()
	var px := maxi(_stage._min_px(), roundi(20.0 * _stage.view_scale / 1.5))
	p.guarded.clear()
	p.guarded.add_string(BattleText.shown(font, BattleText.t("battle.timing.guarded", {"n": p.kept})), font, px)
	p.done_at = maxf(p.done_at, _now() - RESULT_LIFE * 0.3)   # leaves time to read it
	var v = _stage._views.get(p.unit_id)
	if v != null:
		_stage._fx.spawn_ring(v.position, 20.0, 74.0, TeamView.side_color(_stage.sim, _stage.viewer_side, side), 5.0, 0.34, 0.5)


# Both partners were in time shortly after each other: a small shared glow, worth nothing.
func _share(ev: Dictionary) -> void:
	var font: Font = Loc.font()
	var px := maxi(_stage._min_px(), roundi(24.0 * _stage.view_scale / 1.5))
	for side in ev.get("sides", []):
		var p: Prompt = _prompts.get(str(side))
		if p == null or not _keys.has(str(side)):
			continue
		p.both_at = _now()
		p.both.clear()
		p.both.add_string(BattleText.shown(font, BattleText.t("battle.timing.together")), font, px)
		var v = _stage._views.get(p.unit_id)
		if v != null:
			_stage._fx.spawn_ring(v.position, 16.0, 76.0 if quiet else 120.0, LIGHT, 4.0, 0.6, 0.45 * _glow())


func _glow() -> float:
	return CALM if quiet else 1.0


# Size of the closing ring as a multiple of the band.
func _size(p: Prompt, now: float) -> float:
	return clampf(1.0 + (SPREAD - 1.0) * (p.moment - now) / LEAD, 0.55, SPREAD)


# The place around something drawn where a finger counts: with a margin, and never smaller than a finger.
func _reach(box: Rect2) -> Rect2:
	var pixel := maxf(1.0, DisplayServer.screen_get_scale()) / _stage._phys   # one pixel of the page
	var more := (Vector2.ONE * FINGER * pixel - box.size).max(Vector2.ONE * 16.0 * pixel) * 0.5
	return box.grow_individual(more.x, more.y, more.x, more.y).intersection(_stage.field_rect)


# True when a tap at this point answers the viewer's own prompt: on the ring, on its button, or on the first lesson, which
# says "tap here". Never outside the field, where the cards are.
func tapped(point: Vector2) -> bool:
	var p: Prompt = _prompts.get(_stage.viewer_side)
	if p == null or p.closed_at >= 0.0 or p.done_at >= 0.0 or p.stopped_at >= 0.0 or not _stage.field_rect.has_point(point):
		return false
	for seen in p.trail:
		if _reach(seen[1]).has_point(point):
			return true
	return point.distance_to(p.at) <= p.r * SPREAD * 1.15 or (p.lesson.has_area() and _reach(p.lesson).has_point(point))


# tags: the name tags of this frame, which the shared word leaves readable.
func draw(font: Font, k: float, tags: Array = []) -> void:
	if _prompts.is_empty():
		return
	var now := _now()
	var waiting := []
	var px := maxi(_stage._min_px(), roundi(23.0 * k))
	if px != _px:
		_px = px
		_labels.clear()
		_lessons.clear()
	for side in _prompts:
		var p: Prompt = _prompts[side]
		var v = _stage._views.get(p.unit_id)
		if v != null:
			p.at = _stage._disp_to_screen(_stage._body(v))
			p.r = maxf(38.0 * k, _stage._disp_to_screen(Vector2(v.radius * 2.0, 0.0)).x - _stage._disp_to_screen(Vector2.ZERO).x)
		var color := TeamView.side_color(_stage.sim, _stage.viewer_side, str(side))
		p.lesson = Rect2()
		if p.lesson_until > now:
			_draw_lesson(str(side), color, font, k, minf(1.0, (p.lesson_until - now) / 0.3))
		if p.done_at >= 0.0:
			if now - p.done_at < RESULT_LIFE:
				_draw_result(p, str(side), color, k, (now - p.done_at) / RESULT_LIFE)
			continue
		_settle(p, now)
		var a := _seen(p, now)
		if a > 0.0 and v != null:
			_draw_prompt(p, str(side), color, k, now, a)
			waiting.append([p, str(side), color, a])
	# Two creatures may stand on one spot. No ring of the other lies over a button, and no button over the other.
	var taken: Array[Rect2] = []
	for row in waiting:
		_draw_button(row[0], row[1], row[2], font, k, _hot(row[0], now), row[3], taken)
		taken.append(row[0].button)
	_draw_shared(k, now, tags)


func _hot(p: Prompt, now: float) -> bool:
	return p.stopped_at < 0.0 and absf(now - p.moment) <= p.good


# "Together!" under the creatures: once when they stand close, and below their names.
func _draw_shared(k: float, now: float, tags: Array) -> void:
	var taken: Array[Rect2] = []
	for tag in tags:
		taken.append(tag.rect)
	var said := Rect2()
	for side in _prompts:
		var p: Prompt = _prompts[side]
		p.both_box = Rect2()
		if p.both_at < 0.0 or now - p.both_at >= RESULT_LIFE:
			continue
		var t := (now - p.both_at) / RESULT_LIFE
		var size: Vector2 = p.both.get_size()
		var want := Rect2(p.at + Vector2(0.0, p.r * 1.35) - size * 0.5, size)
		if said.has_area() and want.grow(size.x * 0.25).intersects(said):
			continue
		if not said.has_area():
			said = want
		var box := _beside(want, taken, 4.0 * k)
		taken.append(box)
		p.both_box = _draw_line(p.both, box.get_center(), Color(LIGHT, 1.0 - smoothstep(0.6, 1.0, t)), k)


# The place closest to box, above or below it and inside the field, that touches none of the taken ones.
func _beside(box: Rect2, taken: Array[Rect2], gap: float) -> Rect2:
	var field := _stage.field_rect
	box.position.x = clampf(box.position.x, field.position.x + 4.0, maxf(field.position.x + 4.0, field.end.x - box.size.x - 4.0))
	box.position.y = clampf(box.position.y, field.position.y + 2.0, field.end.y - box.size.y - 2.0)
	var best := box
	var least := INF
	var places: Array[float] = [box.position.y]
	for other in taken:
		places.append(other.end.y + gap)
		places.append(other.position.y - box.size.y - gap)
	for y in places:
		var there := Rect2(Vector2(box.position.x, y), box.size)
		var far := absf(y - box.position.y)
		if far < least and y >= field.position.y + 1.0 and there.end.y <= field.end.y - 1.0 \
				and not taken.any(func(other: Rect2): return there.grow(gap * 0.5).intersects(other)):
			best = there
			least = far
	return best


# How much of an unanswered ring is still to be seen, 0 when it is gone.
func _seen(p: Prompt, now: float) -> float:
	# A missed ring fades by itself, and the referee takes the prompt back a little later: that never makes it brighter.
	var a := 1.0 - (now - (p.moment + p.good if p.stopped_at < 0.0 else p.stopped_at + WAIT)) / FADE
	if p.closed_at >= 0.0:
		a = minf(a, 1.0 - (now - p.closed_at) / FADE)
	return clampf(a, 0.0, 1.0)


func _draw_prompt(p: Prompt, side: String, color: Color, k: float, now: float, a: float) -> void:
	var ci := _stage._overlay
	var stopped := p.stopped_at >= 0.0
	var hot := _hot(p, now)
	var w := maxf(3.0, 4.5 * k)
	# The band is as wide as the ring travels within the time that counts, but never so wide that it covers the
	# creature: a wider window then shows by the band lighting up earlier.
	var half := clampf(p.r * (SPREAD - 1.0) * p.good / LEAD, w, p.r * 0.24)
	ci.draw_arc(p.at, p.r, 0.0, TAU, 48, Color(LIGHT if hot else color, (0.62 if hot else 0.3) * a), half * 2.0, true)
	for edge in [p.r - half, p.r + half]:
		ci.draw_arc(p.at, edge, 0.0, TAU, 48, Color(INK, 0.75 * a), w * 0.7, true)
	ci.draw_arc(p.at, p.r, 0.0, TAU, 48, Color(INK, 0.6 * a), w * 1.5, true)
	ci.draw_arc(p.at, p.r, 0.0, TAU, 48, Color(LIGHT, a), w * 0.7, true)
	var r := p.r * (p.press_r if stopped else _size(p, now))
	var tint := LIGHT if stopped else color
	if _keys.size() > 1 and int(_keys[side].get("seat", 1)) == 2:
		for n in DASHES:
			var from := TAU * n / DASHES
			ci.draw_arc(p.at, r, from - 0.05, from + TAU / DASHES * 0.62 + 0.05, 7, Color(INK, 0.9 * a), w * 3.0, true)
			ci.draw_arc(p.at, r, from, from + TAU / DASHES * 0.62, 7, Color(tint, a), w * 1.9, true)
	else:
		ci.draw_arc(p.at, r, 0.0, TAU, 56, Color(INK, 0.9 * a), w * 3.0, true)
		ci.draw_arc(p.at, r, 0.0, TAU, 56, Color(tint, a), w * 1.9, true)
	# Four notches point inwards, so the movement reads even at a glance.
	for n in 4:
		var d := Vector2.from_angle(TAU * (n + 0.5) / 4.0)
		ci.draw_line(p.at + d * r, p.at + d * (r - 11.0 * k), Color(color.lightened(0.5), a), w * 1.1, true)


# The button of this player's device, beside the creature: over it are its health and its states. Always inside the field.
func _draw_button(p: Prompt, side: String, color: Color, font: Font, k: float, hot: bool, a: float, taken: Array[Rect2]) -> void:
	var line: TextLine = _labels.get(side)
	if line == null:
		line = TextLine.new()
		line.add_string(BattleText.shown(font, str(_keys[side].get("key", ""))), font, _px + 4)
		_labels[side] = line
	var ci := _stage._overlay
	var size := line.get_size()
	var h := size.y + 10.0 * k
	var wide := maxf(h, size.x + 20.0 * k)
	var field := _stage.field_rect
	# Two creatures often stand side by side: each button is on its player's side, so neither covers the other.
	var reach := p.r * 1.3 + wide * 0.6
	if p.way == 0.0:
		p.way = -1.0 if _keys.size() > 1 and float(_keys[side].get("x", 0.5)) < 0.5 else 1.0
		var end := p.at.x + p.way * (reach + wide * 0.6)
		if end > field.end.x or end < field.position.x:
			p.way = -p.way
	var c := p.at + Vector2(p.way * reach, -p.r * 0.55)
	# The page may show a title over the top of the field.
	c.y = maxf(c.y, field.position.y + field.size.y * 0.085 + h * 0.6)
	c.x = clampf(c.x, field.position.x + wide * 0.6, field.end.x - wide * 0.6)
	var press := 3.0 * k if hot else 0.0
	p.button = Rect2(c.x - wide * 0.5, c.y - h * 0.5, wide, h)
	if not taken.is_empty():
		p.button = _beside(p.button, taken, 12.0 * k)   # with its frame and its shadow
	var box := Rect2(p.button.position + Vector2(0.0, press), p.button.size)
	p.trail.append([_now(), p.button])
	while _now() - float(p.trail[0][0]) > TRAIL:
		p.trail.pop_front()
	ci.draw_rect(Rect2(box.position + Vector2(0.0, 5.0 * k - press), box.size).grow(2.5 * k), Color(INK, 0.9 * a))
	ci.draw_rect(box.grow(2.5 * k), Color(INK, 0.9 * a))
	ci.draw_rect(box, Color(LIGHT if hot else color, a))
	_stage._note_text(_px + 4)
	line.draw(ci.get_canvas_item(), box.get_center() - size * 0.5, Color(INK, a))


func _draw_result(p: Prompt, side: String, color: Color, k: float, t: float) -> void:
	var ci := _stage._overlay
	var won := p.grade == "good" or p.grade == "perfect"
	var a := 1.0 - smoothstep(0.7, 1.0, t)
	var w := maxf(3.0, 4.5 * k)
	if not won:
		# Too early or too late costs nothing, so it is only a grey ring that falls away.
		ci.draw_arc(p.at, p.r * p.press_r, 0.0, TAU, 48, Color(0.75, 0.8, 0.85, 0.6 * (1.0 - t)), w, true)
		_draw_line(p.word, p.at - Vector2(0.0, p.r * 1.5 + 16.0 * k * t), Color(0.86, 0.9, 0.94, a), k)
		return
	var gold := PERFECT if p.grade == "perfect" else LIGHT
	var burst := 1.0 - pow(1.0 - minf(1.0, t * 2.4), 3.0)
	if burst < 1.0:
		ci.draw_circle(p.at, p.r * (0.9 + 0.3 * burst), Color(gold, 0.4 * _glow() * (1.0 - burst)))
		ci.draw_arc(p.at, p.r * (1.0 + 1.1 * _glow() * burst), 0.0, TAU, 56, Color(gold, (1.0 - burst) * _glow()), w * (3.0 - 2.0 * burst), true)
	if p.grade == "perfect" and burst < 1.0 and not quiet:
		for n in 10:
			var d := Vector2.from_angle(TAU * n / 10.0 + 0.2)
			ci.draw_line(p.at + d * p.r * (1.1 + 0.7 * burst), p.at + d * p.r * (1.3 + 1.5 * burst), Color(PERFECT, 1.0 - burst), w, true)
	if p.gain.get_size().x > 0.0:
		_draw_sparks(p, side, color, k, t)
	var pop := 1.0 + 0.5 * maxf(0.0, 1.0 - t * 9.0)
	var top := p.at - Vector2(0.0, p.r * 1.75 + 22.0 * k * burst)
	_draw_line(p.word, top - Vector2(0.0, 8.0 * k * (pop - 1.0)), Color(gold, a), k)
	var below := p.word.get_size().y * 0.9
	for line: TextLine in [p.gain, p.guarded]:   # a guard can give both: neither hides the other
		if line.get_size().x > 0.0:
			_draw_line(line, top + Vector2(0.0, below), Color(color.lightened(0.45), a), k)
			below += line.get_size().y * 0.95


# The gain flies to the hand of this player, where the bar or the ball fills up.
func _draw_sparks(p: Prompt, side: String, color: Color, k: float, t: float) -> void:
	var ci := _stage._overlay
	var field := _stage.field_rect
	var to := field.position + field.size * Vector2(float(_keys[side].get("x", 0.5)), float(_keys[side].get("y", 1.0)))
	for n in SPARKS:
		var u := clampf((t - 0.03 * n) / 0.55, 0.0, 1.0)
		if u <= 0.0 or u >= 1.0:
			continue
		u = u * u * (3.0 - 2.0 * u)
		var bend := (to - p.at).orthogonal() * 0.22 * sin(PI * u) * (1.0 if n % 2 == 0 else -1.0)
		var c := p.at.lerp(to, u) + bend
		ci.draw_circle(c, 7.0 * k, Color(color, 0.45))
		ci.draw_circle(c, 3.6 * k, Color(LIGHT, 0.95))


func _draw_line(line: TextLine, at: Vector2, color: Color, k: float) -> Rect2:
	var size := line.get_size()
	if size.x <= 0.0:
		return Rect2()
	var field := _stage.field_rect
	var x := clampf(at.x - size.x * 0.5, field.position.x + 4.0, maxf(field.position.x + 4.0, field.end.x - size.x - 4.0))
	var where := Vector2(x, clampf(at.y - size.y * 0.5, field.position.y + 2.0, field.end.y - size.y))
	line.draw_outline(_stage._overlay.get_canvas_item(), where, maxi(4, roundi(7.0 * k)), Color(INK, color.a))
	line.draw(_stage._overlay.get_canvas_item(), where, color)
	return Rect2(where, size)


# One line that explains the ring, the first time only. In couch play each player has a half of the field.
func _draw_lesson(side: String, color: Color, font: Font, k: float, a: float) -> void:
	var field := _stage.field_rect
	var room := field.size.x * (0.47 if _keys.size() > 1 else 0.94)
	var line: TextLine = _lessons.get(side)
	if line == null:
		line = TextLine.new()
		var text := BattleText.shown(font, BattleText.t("battle.timing.lesson_tap" if bool(_keys[side].get("tap", false)) else "battle.timing.lesson", {"key": str(_keys[side].get("key", ""))}))
		var px := _px
		line.add_string(text, font, px)
		while line.get_size().x > room - 20.0 * k and px > 9:
			px -= 1
			line.clear()
			line.add_string(text, font, px)
		_lessons[side] = line
	var size := line.get_size() + Vector2(20.0, 12.0) * k
	var left := field.position.x + (field.size.x - size.x) * 0.5
	if _keys.size() > 1:
		left = field.position.x + field.size.x * (0.25 if float(_keys[side].get("x", 0.5)) < 0.5 else 0.75) - size.x * 0.5
	var box := Rect2(Vector2(left, field.end.y - size.y - 8.0 * k), size)
	_prompts[side].lesson = box
	_stage._overlay.draw_rect(box, Color(color.darkened(0.8), 0.92 * a))
	_stage._overlay.draw_rect(box, Color(color, a), false, maxf(1.5, 2.0 * k))
	line.draw(_stage._overlay.get_canvas_item(), box.get_center() - line.get_size() * 0.5, Color(LIGHT, a))
