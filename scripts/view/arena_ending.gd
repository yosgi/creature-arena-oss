extends RefCounted

# The end of a battle: outcome, slow motion, victory hop and banner, plus the beats and lines of story battles
# (story_stand.gd), which may end without a winner.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")

const VICTORY_GOLD := Color("ffd76a")

const STORY_LEAVE := 4.2      # must match story_stand.LEAVE_TIME
const STORY_MIST := Color("cfe3ec")
const STORY_LAMP := Color("ffe27a")

var _stage: ArenaStage


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


# Slams in and fades within about a second, just as the HUD result panel covers it.
func draw_ko_banner(font: Font, k: float) -> void:
	if not bool(_stage._end_beat.get("ko", false)):
		return
	var t := float(_stage._end_beat["t"])
	if t >= 1.1:
		return
	var victory := str(_stage._end_beat["outcome"]) == "victory"
	var pop := 1.0 + 0.8 * maxf(0.0, 1.0 - t / 0.14)
	var a := 1.0 if t < 0.8 else 1.0 - (t - 0.8) / 0.3
	var px: int = maxi(_stage._min_px(), roundi((72.0 if victory else 56.0) * k * pop))
	var raw := BattleText.t("battle.fx.knockout")
	var text := BattleText.shown(font, raw)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var c := _stage._disp_to_screen(_stage.arena_size * 0.5)
	var band_h := float(px) * 1.25 / pop
	_stage._overlay.draw_rect(Rect2(_stage.field_rect.position.x, c.y - band_h * 0.5, _stage.field_rect.size.x, band_h), Color(0.04, 0.06, 0.09, (0.5 if victory else 0.4) * a))
	if victory:
		_stage._overlay.draw_rect(Rect2(_stage.field_rect.position.x, c.y - band_h * 0.5, _stage.field_rect.size.x, 3.0), Color(VICTORY_GOLD, 0.8 * a))
		_stage._overlay.draw_rect(Rect2(_stage.field_rect.position.x, c.y + band_h * 0.5 - 3.0, _stage.field_rect.size.x, 3.0), Color(VICTORY_GOLD, 0.8 * a))
	_stage._note_text(px)
	var col := ArenaStage.CRIT_COLOR if victory else ArenaStage.MUTED_TEXT
	BattleText.draw_text(_stage._overlay, font, Vector2(c.x - w * 0.5, c.y + float(px) * 0.36), text, px, Color(col, a), text != raw, maxi(4, px / 5), Color(0.05, 0.07, 0.1, a))


# Uses winner_team when present (in 2v2 the winner is also a team id). Aborted battles count as a draw.
func _end_outcome(ev: Dictionary) -> String:
	var wt := str(ev.get("winner_team", ""))
	var w := str(ev.get("winner", ""))
	if str(ev.get("reason", "")) == "aborted" or wt == "none" or wt == "draw" or w == "draw":
		return "draw"
	var mine := _stage._team_of(_stage.viewer_side)
	if wt != "":
		return "victory" if wt == mine else "defeat"
	if w == "":
		return "draw"
	if w == _stage.viewer_side or w == mine:
		return "victory"
	return "defeat"


# Everything here finishes within a second, because the HUD opens the result panel after RESULT_BEAT.
# Low-effect mode keeps the slow motion, K.O. banner, flash and rings, and drops atlas art and confetti.
func on_battle_ended(ev: Dictionary) -> void:
	_stage._beam_locks.clear()
	var outcome := _end_outcome(ev)
	_stage._end_beat = {"outcome": outcome, "t": 0.0, "winners": []}
	_stage._slowmo_t = 0.0
	# driven_off: the story opponent retreated on its own, so there is no victory to celebrate.
	if outcome == "draw" or str(ev.get("reason", "")) == "driven_off":
		return
	var low := _stage.is_low_effects()
	var victory := outcome == "victory"
	if str(ev.get("reason", "")) == "knockout":
		_stage._slowmo_t = ArenaStage.SLOWMO_LIFE
		_stage._end_beat["ko"] = true
	if not victory:
		return
	_stage._flash_t = ArenaStage.FLASH_LIFE
	_stage._flash_color = Color("fff1c4")
	_stage._shake_t = ArenaStage.SHAKE_LIFE * 0.5
	_stage._shake_amp = ArenaStage.SHAKE_AMP * 0.4
	var mine := _stage._team_of(_stage.viewer_side)
	for side in TeamView.sides(_stage.sim):
		if _stage._team_of(str(side)) != mine:
			continue
		var w = _stage._views.get(_stage._active_id(str(side)))
		if w == null or not w.is_drawable() or w.faint_time >= 0.0:
			continue
		(_stage._end_beat["winners"] as Array).append(w.unit_id)
		_stage._fx.spawn_ring(w.position, 8.0, 72.0, VICTORY_GOLD, 4.5, 0.6, 0.45)
		if low:
			continue
		_stage._ground_assets.spawn_asset(w.position, 100.0, AssetVfx.frames("circle_holy"), 0.95, false)
		_stage._pfx.spawn_asset(_stage._body(w, 1.4), 70.0, AssetVfx.frames("hit_crit"), 0.5, false, VICTORY_GOLD)
		for k in 2:
			var off := Vector2(-26.0 if k == 0 else 26.0, 0.0)
			_stage._fx.spawn_prim("debris", _stage._body(w, 1.8) + off, w.position, VICTORY_GOLD, {"style": "confetti", "n": 16, "life": 1.3, "delay": 0.08 * float(k)})


func on_story_beat(ev: Dictionary) -> void:
	var v = _stage._views.get(str(ev.get("unit_id", "")))
	if v == null:
		return
	var low := _stage.is_low_effects()
	match str(ev.get("phase", "")):
		"mend":
			# Water gathers from all sides and closes the wound.
			for n in 3:
				_stage._fx.spawn_ring(v.position, 84.0 - 14.0 * n, 10.0, Color("7fd4ff"), 4.0, 0.55 + 0.16 * n, 0.45)
			if not low:
				_stage._ground_assets.spawn_asset(v.position, 120.0, AssetVfx.frames("splash_water"), 0.7, false)
				_stage._fx.spawn_prim("converge", _stage._body(v), v.position, Color("b8ecff"), {"n": 12, "r": 60.0, "life": 0.7})
		"helper":
			# The lighthouse light comes first: flash, bolt and lamp ring, and only then the helper appears.
			_stage._flash_t = ArenaStage.FLASH_LIFE
			_stage._flash_color = STORY_LAMP
			_stage._shake_t = ArenaStage.SHAKE_LIFE * 0.5
			_stage._shake_amp = ArenaStage.SHAKE_AMP * 0.5
			for n in 3:
				_stage._fx.spawn_ring(v.position, 10.0, 70.0 + 34.0 * n, STORY_LAMP, 5.0, 0.55 + 0.2 * n, 0.45)
			_stage._fx.spawn_prim("bolt", _stage._body(v, 9.0), v.position, STORY_LAMP, {"life": 0.5, "w": 6.0})
			if not low:
				_stage._ground_assets.spawn_asset(v.position, 130.0, AssetVfx.frames("circle_holy"), 1.4, false)


func _story_leave_progress() -> float:
	var story: Variant = _stage.sim.get("story_view") if _stage.sim != null else null
	if not (story is Dictionary) or str((story as Dictionary).get("phase", "")) != "leave":
		return -1.0
	return clampf(float(story.get("t", 0.0)) / STORY_LEAVE, 0.0, 1.0)


# The opponent fades into the mist as it leaves; the helper keeps a ring of lamplight.
func sync_story() -> void:
	var story: Variant = _stage.sim.get("story_view") if _stage.sim != null else null
	if not (story is Dictionary) or (story as Dictionary).is_empty():
		return
	var foe = _stage._views.get(str(story.get("foe", "")))
	if foe != null:
		var p := _story_leave_progress()
		foe.veil = 1.0 if p < 0.0 else 1.0 - smoothstep(0.3, 0.9, p)


func draw_story(font: Font, k: float) -> void:
	var story: Variant = _stage.sim.get("story_view") if _stage.sim != null else null
	if not (story is Dictionary) or (story as Dictionary).is_empty():
		return
	var helper = _stage._views.get(str(story.get("helper", "")))
	if helper != null and helper.is_drawable():
		var glow := _stage._disp_to_screen(helper.position + Vector2(0.0, -helper.head_height() * 0.5))
		var beat := 0.5 + 0.5 * sin(_stage._time * 3.2)
		for n in 4:
			_stage._overlay.draw_circle(glow, (26.0 + 13.0 * n + 4.0 * beat) * _stage.view_scale, Color(STORY_LAMP, 0.05 + 0.015 * beat))
	var p := _story_leave_progress()
	if p >= 0.0:
		# Mist rolls in from the far edge.
		var bands := 18
		var reach: float = _stage.field_rect.size.y * (0.25 + 0.6 * smoothstep(0.0, 0.8, p))
		for n in bands:
			var part := float(n) / float(bands)
			var y := _stage.field_rect.position.y + reach * part
			_stage._overlay.draw_rect(Rect2(_stage.field_rect.position.x, y, _stage.field_rect.size.x, reach / float(bands) + 1.0),
				Color(STORY_MIST, 0.78 * smoothstep(0.0, 0.7, p) * (1.0 - part) * (1.0 - part * 0.5)))
	var key := str(story.get("line", ""))
	if key == "":
		return
	# Sits at the top edge, out of the fight, and moves to the lower half while the opponent retreats upwards.
	_stage.draw_battle_line(font, k, key, STORY_LAMP if helper != null else Color("bfe8ff"), 0.66 if p >= 0.0 else 0.0)


# Two hops, starting 0.3 s into the ending, 0.34 s each.
func victory_hop(t: float) -> float:
	var ht := t - 0.3
	if ht <= 0.0 or ht >= 0.68:
		return 0.0
	return 16.0 * sin(PI * fposmod(ht, 0.34) / 0.34)
