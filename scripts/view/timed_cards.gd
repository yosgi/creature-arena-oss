extends RefCounted

# Cards played at the right moment, on the field (scripts/battle/timed_press.gd). While a card is lit everything else goes
# dark: only the foe that strikes, the own creature and the way between them stay bright. The card itself is lit by the page
# (adventure/web/shared-hand.js), or by the hand below the field on a phone (adventure/battle/battle_client.gd).
# Played in time, its light flies to the creature and closes to a shield; the blow bursts on it.
# Drawn from the events alone, on the real clock, so slow motion and dropped snapshots do not disturb it. Texts are laid
# out when an event arrives; nothing is created while drawing.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const DimShader := preload("res://scripts/view/timed_dim.gdshader")

const CARDS := preload("res://scripts/battle/timed_press.gd").CARDS
const RESULT_LIFE := 1.5
const FADE := 0.16
const RECENT := 5              # snapshots that tell the time of the moment; older ones know nothing of a stall since
const WAIT := 1.2              # how long a played card waits for the referee
const SLOW := 0.25             # speed of the picture while a last blow waits
const HOLD := 0.09             # a perfect shield holds the own creature this long, in the picture alone
const DARK := 0.55
const SPOTS := 4
const FLY := 0.13              # the light of the card on its way to the creature
const INK := Color(0.03, 0.06, 0.1)
const LIGHT := Color("fff6d2")
const GOLD := Color("ffe27a")
const ICE := Color("a9efff")
const RED := Color("ff6f61")
const GREY := Color("dcdccf")

class Prompt extends RefCounted:
	var id := 0
	var unit_id := ""
	var foe := ""
	var kind := "guard"
	var due := 0.0          # in the time of the battle
	var moment := 0.0       # real seconds
	var opened := 0.0
	var guesses: Array[float] = []   # the moment by each of the last snapshots
	var told := -1.0        # time of the snapshot that gave the last one
	var good := 0.17
	var closed_at := -1.0   # taken back
	var played_at := -1.0   # the card was played on this device
	var grade := ""
	var done_at := -1.0
	var kept := 0           # damage the shield kept off
	var kept_at := -1.0
	var hurt := false       # the blow landed and nobody had played the card
	var both_at := -1.0
	var at := Vector2.ZERO  # last places on the screen
	var from := Vector2.ZERO
	var r := 40.0
	var word := TextLine.new()
	var more := TextLine.new()
	var box := Rect2()      # where both lines were drawn last

	func over() -> bool:
		return closed_at >= 0.0 or done_at >= 0.0 or hurt

var _stage: ArenaStage
var _prompts: Dictionary = {}   # side -> Prompt
var _keys: Dictionary = {}      # side -> {x, y, seat}: whose prompts to show, and where the hand of that player lies
var tandem: Dictionary = {}     # what the hand knows of the double ultimate: {on, first, left, busy}
var _pair: Array = []           # the two whose ultimates go together
var _pair_at := -INF
var _pair_word := TextLine.new()
var _dim: ColorRect
var _dim_mat: ShaderMaterial
var _warm := 2                  # frames drawn once at the start, so the first light finds its shader ready
var _dark := 0.0
var _spots := PackedVector4Array()
var quiet := false              # a sad day in the story: a good play is seen, but nothing blazes
var calm := false               # the player asked for less motion: no flicker, no shake, no flying lights


var _held := {}                 # creatures whose last blow waits for a press (timed_press.gd) -> how much of their leap is left
var _held_at := -1.0            # time of the battle that stands still meanwhile
var _held_until := 0.0          # in case the word that it goes on gets lost
var _pace := 1.0


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage
	_spots.resize(SPOTS)


# The dark lies over the creatures and below names and bars.
func make_dim() -> ColorRect:
	_dim = ColorRect.new()
	_dim.name = "TimedDim"
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim_mat = ShaderMaterial.new()
	_dim_mat.shader = DimShader
	_dim.material = _dim_mat
	return _dim


# Whose prompts this screen shows, from the page.
func set_keys(data: Dictionary) -> void:
	_keys = data


static func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0


# The page saw its player use the lit card: {side, prompt}. The dark lifts at once, the referee's answer follows.
func stop(ring: Dictionary) -> void:
	var p: Prompt = _prompts.get(str(ring.get("side", "")))
	if p != null and p.id == int(ring.get("prompt", -1)) and not p.over() and p.played_at < 0.0:
		p.played_at = _now()


# The open prompt of one side, for the hand on a phone: {card, share, hot}, or {}.
func lit(side: String) -> Dictionary:
	var p: Prompt = _prompts.get(side)
	var now := _now()
	if p == null or p.over() or p.played_at >= 0.0 or now > p.moment + p.good or not _keys.has(side):
		return {}
	return {"card": CARDS.get(p.kind, ""), "share": clampf((now - p.opened) / maxf(0.05, p.moment - p.opened), 0.0, 1.0), "hot": absf(now - p.moment) <= p.good}


# The field stands still for a moment before a creature falls: the picture slows down as if the blow took its time, and
# goes on at once when the battle does. Returns the speed of the picture.
func pace(delta: float) -> float:
	if not _held.is_empty() and (_stage.sim.elapsed > _held_at + 0.001 or _now() > _held_until):
		_held.clear()
	_pace = move_toward(_pace, SLOW, delta * 6.0) if not _held.is_empty() else move_toward(_pace, 1.0, delta * 12.0)
	return _pace


# A creature that waits for its last blow does not hang in the air: it comes down.
func settle_down(uid: String, height: float, delta: float) -> float:
	if not _held.has(uid):
		return height
	_held[uid] = maxf(0.0, float(_held[uid]) - delta * 8.0)
	return height * float(_held[uid])


func handle(ev: Dictionary) -> void:
	var type := str(ev["type"])
	if type == "timing_held":
		_held[str(ev.get("unit_id", ""))] = 1.0
		_held_at = float(ev.get("time", _stage.sim.elapsed))
		_held_until = _now() + 1.5
		return
	if type == "timing_together":
		for side in ev.get("sides", []):
			if _keys.has(str(side)) and _prompts.has(str(side)):
				_prompts[str(side)].both_at = _now()
		return
	if type == "tandem_started":
		_pair = ev.get("units", [])
		_pair_at = _now()
		_say(_pair_word, "tandem", 44.0)
		return
	if type == "damage":
		_struck(ev)
		return
	var side := str(ev.get("side", ""))
	if not _keys.has(side):
		return
	var p: Prompt = _prompts.get(side)
	if type == "timing_open":
		p = Prompt.new()
		_prompts[side] = p
		p.id = int(ev.get("prompt", 0))
		p.unit_id = str(ev.get("unit_id", ""))
		p.foe = str(ev.get("foe", ""))
		p.kind = str(ev.get("kind", "guard"))
		p.good = float(ev.get("good", 0.17))
		p.opened = _now()
		_aim(p, ev)
		return
	if p == null or p.id != int(ev.get("prompt", -1)):
		return
	match type:
		"timing_moved":
			_aim(p, ev)
		"timing_closed":
			if not p.hurt:
				p.closed_at = _now()
		"timing_result":
			_finish(p, ev)
		"timing_guarded":
			_guarded(p, int(ev.get("amount", 0)))


func _aim(p: Prompt, ev: Dictionary) -> void:
	p.due = float(ev.get("time", _stage.sim.elapsed)) + float(ev.get("left", 0.0))
	p.guesses.clear()
	p.told = -1.0
	_settle(p, _now())


# An event may be much older than the snapshot it came with, and several snapshots can arrive at once: the one that came
# through fastest tells the real time of the moment. Only the last few count: when the referee itself stood still for a
# while, the hit comes later as well. The page does the same for the card (adventure/web/game/timing.js).
func _settle(p: Prompt, now: float) -> void:
	if p.played_at >= 0.0 or p.closed_at >= 0.0 or p.told == _stage.sim.elapsed:
		return
	p.told = _stage.sim.elapsed
	p.guesses.append(now + p.due - p.told)
	if p.guesses.size() > RECENT:
		p.guesses.pop_front()
	p.moment = p.guesses.min()


# The blow landed. Whether nobody answered is known a moment later, when the time for it is over.
func _struck(ev: Dictionary) -> void:
	for side in _prompts:
		var p: Prompt = _prompts[side]
		if p.unit_id == str(ev.get("target_id", "")) and p.foe == str(ev.get("source_id", "")) and not p.over() and int(ev.get("amount", 0)) > 0 \
				and _now() > p.moment - p.good:
			p.kept_at = _now()


func _won(p: Prompt) -> bool:
	return p.grade == "good" or p.grade == "perfect"


func _say(line: TextLine, key: String, size: float, params := {}) -> void:
	var font: Font = Loc.font()
	line.clear()
	line.add_string(BattleText.shown(font, BattleText.t("battle.timing." + key, params)), font, maxi(_stage._min_px(), roundi(size * _stage.view_scale / 1.5)))


func _finish(p: Prompt, ev: Dictionary) -> void:
	p.grade = str(ev.get("grade", ""))
	p.done_at = _now()
	if p.grade == "late":
		if p.kept_at >= 0.0:
			_say(p.word, "missed", 30.0)
		return
	p.kept_at = -1.0
	_say(p.word, p.grade + ("_dodge" if p.kind == "dodge" and _won(p) else ""), 40.0 if p.grade == "perfect" else 32.0)
	if _won(p) and str(ev.get("reward", "")) != "":
		_say(p.more, "energy", 19.0)


# The shield really kept something off. An attack that missed gets no such word.
func _guarded(p: Prompt, amount: int) -> void:
	if amount <= 0 or p.done_at < 0.0 or p.kind == "dodge":
		return
	p.kept += amount
	p.kept_at = _now()
	_say(p.word, "blocked_perfect" if p.grade == "perfect" else "blocked", 40.0 if p.grade == "perfect" else 32.0)
	_say(p.more, "guarded", 19.0, {"n": p.kept})
	p.done_at = maxf(p.done_at, _now() - 0.35)   # leaves time to read it
	var v = _stage._views.get(p.unit_id)
	if v == null:
		return
	if p.grade == "perfect" and not quiet and not calm:
		v.hit_stop(HOLD)
	if not calm:
		var color := GOLD if p.grade == "perfect" else ICE
		_stage._fx.spawn_ring(v.position, 20.0, 110.0 if p.grade == "perfect" and not quiet else 70.0, color, 6.0, 0.34, 0.7)
		if not quiet:
			_stage._fx.spawn_sparks(v.position, color, 16 if p.grade == "perfect" else 9, 80.0, 0.45)


# Runs with every frame of the arena, before anything is drawn.
func update(delta: float) -> void:
	if _dim == null:
		return
	var now := _now()
	var wanted := 0.0
	var n := 0
	for side in _prompts:
		var p: Prompt = _prompts[side]
		_settle(p, now)
		if p.kept_at >= 0.0 and p.done_at < 0.0 and p.closed_at < 0.0 and p.played_at < 0.0 and now > p.moment + p.good:
			p.hurt = true
			p.done_at = now
			_say(p.word, "missed", 30.0)
		_place(p)
		if p.over() or p.played_at >= 0.0 or now > p.moment + 0.05:
			continue
		wanted = DARK
		for spot in [[p.at, p.r * 2.3], [p.from, p.r * 2.6]]:
			if n < SPOTS:
				_spots[n] = Vector4(spot[0].x, spot[0].y, spot[1], 0.0)
				n += 1
	if now - _pair_at < 0.45 and not quiet:
		wanted = DARK
		n = 0
		for uid in _pair:
			var v = _stage._views.get(str(uid))
			if v != null and n < SPOTS:
				var at := _stage._disp_to_screen(_stage._body(v))
				_spots[n] = Vector4(at.x, at.y, 110.0 * _stage.view_scale / 1.5, 0.0)
				n += 1
	_dark = move_toward(_dark, wanted, delta * (5.0 if wanted < _dark else 3.0) * DARK)
	_warm = maxi(0, _warm - 1)
	_dim.visible = _dark > 0.005 or _warm > 0
	if not _dim.visible:
		return
	_dim.position = _stage.field_rect.position
	_dim.size = _stage.field_rect.size
	if wanted > 0.0:
		for i in range(n, SPOTS):
			_spots[i] = Vector4.ZERO
		_dim_mat.set_shader_parameter("spots", _spots)
		_dim_mat.set_shader_parameter("field", Vector4(_dim.position.x, _dim.position.y, _dim.size.x, _dim.size.y))
	_dim_mat.set_shader_parameter("dark", _dark)


func _place(p: Prompt) -> void:
	var v = _stage._views.get(p.unit_id)
	if v != null:
		p.at = _stage._disp_to_screen(_stage._body(v))
		p.r = maxf(38.0 * _stage.view_scale / 1.5, _stage._disp_to_screen(Vector2(v.radius * 2.0, 0.0)).x - _stage._disp_to_screen(Vector2.ZERO).x)
	var foe = _stage._views.get(p.foe)
	if foe != null:
		p.from = _stage._disp_to_screen(_stage._body(foe))


func draw(_font: Font, k: float, _tags: Array = []) -> void:
	var now := _now()
	_draw_pair(k, now)
	if _prompts.is_empty():
		return
	for side in _prompts:
		_prompts[side].box = Rect2()
	for side in _prompts:
		var p: Prompt = _prompts[side]
		if p.done_at >= 0.0:
			if now - p.done_at < RESULT_LIFE:
				_draw_result(p, str(side), k, now)
		elif not p.over() and now < p.moment + 0.1:
			_draw_threat(p, k, now)


# The foe draws its strength together, and lights run from it to the creature it means.
func _draw_threat(p: Prompt, k: float, now: float) -> void:
	var ci := _stage._overlay
	var share := clampf((now - p.opened) / maxf(0.05, p.moment - p.opened), 0.0, 1.0)
	var near := clampf((share - 0.72) / 0.28, 0.0, 1.0)
	var a := minf(1.0, (now - p.opened) / 0.15) * (0.4 if p.played_at >= 0.0 else 1.0)
	var dot := 6.0 * k
	if calm:
		ci.draw_arc(p.from, p.r * 1.5, -PI * 0.5, -PI * 0.5 + TAU * share, 40, Color(RED, a), 6.0 * k, true)
		ci.draw_dashed_line(p.from, p.at, Color(RED, 0.7 * a), 4.0 * k, 14.0 * k)
		return
	var t := now - p.opened
	for i in 18:
		var u := fposmod(i * 0.618 + t * (1.0 + share), 1.0)
		var way := Vector2.from_angle(i * 2.4 + u * 3.0) * (1.0 - u) * p.r * (2.1 - 0.5 * near)
		_square(ci, p.from + way, dot * (1.6 if u > 0.6 else 1.0), Color(RED if i % 3 else Color.WHITE, u * a))
	var core := (8.0 + share * 22.0 + near * sin(t * 40.0) * 4.0) * k
	_square(ci, p.from, core, Color(RED, a))
	_square(ci, p.from, core * 0.5, Color(1, 1, 1, a))
	var gap := p.at - p.from
	var count := maxi(3, int(gap.length() / (24.0 * k)))
	for i in range(2, count):
		var u := fposmod(i + t * (4.0 + 6.0 * near), count) / count
		_square(ci, p.from + gap * u, 9.0 * k, Color(RED, (0.4 + 0.6 * near) * a))


static func _square(ci: CanvasItem, at: Vector2, size: float, color: Color) -> void:
	ci.draw_rect(Rect2((at - Vector2.ONE * size * 0.5).round(), Vector2.ONE * roundf(size)), color)


func _draw_result(p: Prompt, side: String, k: float, now: float) -> void:
	var t := now - p.done_at
	var won := _won(p)
	var color := (GOLD if p.grade == "perfect" else ICE) if won else GREY
	if won:
		var since := now - (p.played_at if p.played_at >= 0.0 else p.done_at)
		if since < FLY and not calm:
			var key: Dictionary = _keys.get(side, {})
			var field := _stage.field_rect
			var hand := field.position + field.size * Vector2(float(key.get("x", 0.5)), float(key.get("y", 1.0)))
			for i in 10:
				var v := clampf(since / FLY - i * 0.04, 0.0, 1.0)
				var at := hand.lerp(p.at, v) - Vector2(0.0, sin(v * PI) * 60.0 * k)
				_square(_stage._overlay, at, (15.0 - i) * k, Color(color if i % 2 else Color.WHITE, 1.0 - i / 10.0))
		if p.kind == "dodge":
			_draw_dodge(p, k, color, since, 1.0 - clampf((t - 0.5) / 0.3, 0.0, 1.0))
		else:
			_draw_shield(p, side, k, color, 1.0 if calm else clampf((since - 0.05) / 0.2, 0.0, 1.0), 1.0 - clampf((t - 0.85) / 0.3, 0.0, 1.0))
	var a := 1.0 - smoothstep(RESULT_LIFE - 0.35, RESULT_LIFE, t)
	if a <= 0.0 or p.word.get_size().x <= 0.0:
		return
	# Above the creature, or below it when the partner's words already stand there.
	var top := p.at - Vector2(0.0, p.r * 1.9 + 14.0 * k)
	p.box = _words(p, top)
	for other in _prompts:
		if str(other) != side and p.box.intersects(_prompts[other].box):
			top = _prompts[other].box.get_center()
			top.y = _prompts[other].box.end.y + p.word.get_size().y * 0.5 + 4.0 * k
			if top.y + p.box.size.y > _stage.field_rect.end.y:
				top.y = _prompts[other].box.position.y - p.box.size.y + p.word.get_size().y * 0.5 - 4.0 * k
			p.box = _words(p, top)
	_draw_line(p.word, _in_field(p.word, p.box.position.y, p.box.get_center().x), Color(color, a), k)
	if p.more.get_size().x > 0.0:
		_draw_line(p.more, _in_field(p.more, p.box.end.y - p.more.get_size().y, p.box.get_center().x), Color(LIGHT, a), k)


# The room both lines take around `top`, the middle of the first one, kept inside the field.
func _words(p: Prompt, top: Vector2) -> Rect2:
	var size := p.word.get_size()
	var more := p.more.get_size()
	if more.x > 0.0:
		size = Vector2(maxf(size.x, more.x), size.y * 0.9 + more.y)
	var field := _stage.field_rect
	return Rect2(Vector2(clampf(top.x - size.x * 0.5, field.position.x + 4.0, maxf(field.position.x + 4.0, field.end.x - size.x - 4.0)),
		clampf(top.y - p.word.get_size().y * 0.5, field.position.y + 2.0, maxf(field.position.y + 2.0, field.end.y - size.y))), size)


func _in_field(line: TextLine, y: float, middle: float) -> Vector2:
	return Vector2(clampf(middle - line.get_size().x * 0.5, _stage.field_rect.position.x + 4.0, maxf(_stage.field_rect.position.x + 4.0, _stage.field_rect.end.x - line.get_size().x - 4.0)), y)


# Two partners who can go together are joined by a dotted line, brighter while one waits. When both go, light runs from each
# to the middle and opens there in three rings, over the flash of the two ultimates themselves.
func _draw_pair(k: float, now: float) -> void:
	var ci := _stage._overlay
	var t := now - _pair_at
	if t < 1.3 and _pair.size() == 2:
		var ends := []
		for uid in _pair:
			var v = _stage._views.get(str(uid))
			if v == null:
				return
			ends.append(_stage._disp_to_screen(_stage._body(v)))
		var middle: Vector2 = (ends[0] + ends[1]) * 0.5
		var colors := [GOLD, ICE]
		var fade := 1.0 - smoothstep(0.9, 1.3, t)
		if calm:
			ci.draw_line(ends[0], ends[1], Color(GOLD, 0.7 * fade), 6.0 * k, true)
		elif not quiet:
			var run := clampf(t / 0.22, 0.0, 1.0)
			for i in 2:
				ci.draw_line(ends[i], ends[i].lerp(middle, run), Color(colors[i], 1.0 - smoothstep(0.25, 0.6, t)), 12.0 * k, true)
				for n in 6:   # a star of rays around each
					var way := Vector2.from_angle(n * PI / 3.0 + i * PI / 6.0 + t)
					ci.draw_line(ends[i] + way * 40.0 * k, ends[i] + way * (50.0 + 60.0 * run) * k, Color(colors[i], 1.0 - smoothstep(0.2, 0.5, t)), 6.0 * k, true)
			for i in 3:
				var u := clampf((t - 0.18 - i * 0.08) / 0.5, 0.0, 1.0)
				if u > 0.0 and u < 1.0:
					ci.draw_arc(middle, u * 260.0 * k, 0.0, TAU, 56, Color([GOLD, ICE, Color.WHITE][i], 1.0 - u), (18.0 * (1.0 - u) + 2.0) * k, true)
		var size := _pair_word.get_size()
		var field := _stage.field_rect
		var where := Vector2(clampf(middle.x - size.x * 0.5, field.position.x + 4.0, maxf(field.position.x + 4.0, field.end.x - size.x - 4.0)),
			clampf(minf(ends[0].y, ends[1].y) - 130.0 * k, field.position.y + 2.0, maxf(field.position.y + 2.0, field.end.y - size.y)))
		_draw_line(_pair_word, where, Color(GOLD, fade), k)
		return
	if not bool(tandem.get("on", false)) or bool(tandem.get("busy", false)) and str(tandem.get("first", "")) == "":
		return
	var own: Array = []
	for side in _stage.sim.sides:
		if _stage.sim.same_team(side, _stage.viewer_side) and _stage._views.has(str(_stage.sim.active.get(side, ""))):
			own.append(_stage._disp_to_screen(_stage._body(_stage._views[str(_stage.sim.active[side])])))
	if own.size() == 2:
		var waits: bool = str(tandem.get("first", "")) != ""
		var count := maxi(2, int((own[0] as Vector2).distance_to(own[1]) / (22.0 * k)))
		for i in range(1, count):
			var u := float(i) / count if calm else fposmod(i + now * (5.0 if waits else 1.5), count) / count
			_square(ci, (own[0] as Vector2).lerp(own[1], u), (9.0 if waits else 6.0) * k, Color(GOLD, 0.95 if waits else 0.6))


# The place the creature has just left: a ring that opens and streaks that run after it, away from the foe.
func _draw_dodge(p: Prompt, k: float, color: Color, since: float, a: float) -> void:
	if a <= 0.0:
		return
	var ci := _stage._overlay
	var u := 1.0 if calm else clampf(since / 0.3, 0.0, 1.0)
	ci.draw_arc(p.at, p.r * (0.7 + 0.6 * u), 0.0, TAU, 40, Color(color, a), 5.0 * k, true)
	var way := p.from.direction_to(p.at)
	for i in 5:
		var side := way.orthogonal() * (i - 2) * p.r * 0.38
		var from := p.at + side + way * p.r * (0.5 + 0.9 * u)
		ci.draw_line(from, from + way * p.r * (0.9 - 0.22 * absf(i - 2)) * u, Color(LIGHT if i % 2 else color, a), 6.0 * k, true)


# Six plates close around the creature. The second player's stand on their points and have a double rim, so colour is not
# the only difference.
func _draw_shield(p: Prompt, side: String, k: float, color: Color, closed: float, a: float) -> void:
	if a <= 0.0:
		return
	var ci := _stage._overlay
	var second := int(_keys.get(side, {}).get("seat", 1)) == 2
	var r := p.r * (1.75 if p.grade == "perfect" else 1.55)
	for i in 6:
		var u := clampf(closed * 1.8 - i * 0.13, 0.0, 1.0)
		if u <= 0.0:
			continue
		var turn := i * PI / 3.0 + (0.0 if second else PI / 6.0)
		var out := Vector2.from_angle(turn) * (1.0 - u) * 46.0 * k
		var one := p.at + out + Vector2.from_angle(turn - PI / 6.0) * r
		var two := p.at + out + Vector2.from_angle(turn + PI / 6.0) * r
		var inner := p.at + out + Vector2.from_angle(turn) * r * 0.2
		ci.draw_colored_polygon(PackedVector2Array([inner, one, two]), Color(color, 0.22 * u * a))
		ci.draw_line(one, two, Color(color, u * a), 5.0 * k, true)
		if second:
			ci.draw_line(p.at + (one - p.at) * 0.86, p.at + (two - p.at) * 0.86, Color(color, u * a), 2.5 * k, true)
	if p.both_at >= 0.0:
		ci.draw_arc(p.at, r * 1.15, 0.0, TAU, 40, Color(LIGHT, 0.6 * a), 3.0 * k, true)


func _draw_line(line: TextLine, where: Vector2, color: Color, k: float) -> void:
	line.draw_outline(_stage._overlay.get_canvas_item(), where, maxi(4, roundi(7.0 * k)), Color(INK, color.a))
	line.draw(_stage._overlay.get_canvas_item(), where, color)
