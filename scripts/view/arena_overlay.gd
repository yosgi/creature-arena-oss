extends RefCounted

# Screen-space text over the arena: floating numbers, status rows, countdowns and labels that avoid each other.
# Sizes are checked in physical pixels, so text stays readable on small phones.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const ArenaEnding := preload("res://scripts/view/arena_ending.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const NameTags := preload("res://scripts/view/name_tags.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")

const TEXT_RISE := 46.0             # rise distance in base pixels
const LABEL_GAP := 4.0              # minimum gap between labels, in screen pixels
const STATUS_ROW_MAX := 4           # icons per status row; the rest become +n

var _stage: ArenaStage
var _ending: ArenaEnding
var name_tags: NameTags


func _init(p_stage: ArenaStage, ending: ArenaEnding) -> void:
	_stage = p_stage
	_ending = ending
	name_tags = NameTags.new(p_stage)


func text_of(tx: Dictionary) -> String:
	if tx.has("ref"):
		return BattleText.resolve(tx["ref"])
	return str(tx.get("text", ""))


# Labels and floating text. Labels are collected first and then placed by priority: original spot, shifted up or down,
# then a short version. Optional ones (2v2 name tags, barrel countdowns) are dropped when nothing fits.
func draw_overlay() -> void:
	_stage._update_phys()
	var font: Font = Loc.font()
	var k := _stage.view_scale / 1.5    # text scales with the arena; 720 px wide is about 1.5
	var team_mode := TeamView.is_team_mode(_stage.sim)
	var specs: Array = []
	if not _stage._aim.is_empty():
		var aim_spec := _aim_label_spec(k)
		if not aim_spec.is_empty():
			specs.append(aim_spec)
	if not _stage.quiet_combat_text:
		# Above the caster: move name and countdown.
		for id in _stage._tele:
			var e: Dictionary = _stage._tele[id]
			if bool(e["gone"]):
				continue
			var d: Dictionary = e["data"]
			if d.has("pattern"):
				continue
			var v = _stage._views.get(str(d.get("unit_id", "")))
			if v == null or not v.visible:
				continue
			var rel := _stage._rel(str(d.get("side", "")))
			var tl: float = maxf(0.0, float(e["time_left"]))
			var bg := Color(0.55, 0.05, 0.05, 0.9)
			var fg := Color("ffe14d")
			if rel == "self":
				bg = Color(0.03, 0.2, 0.3, 0.9)
				fg = Color("e8fbff")
			elif rel == "mate":
				bg = Color(0.22, 0.1, 0.38, 0.9)
				fg = TeamView.MATE_TELEGRAPH_EDGE
			specs.append({"kind": "telegraph", "prio": 1 if rel == "enemy" else 2, "anchor": _stage._disp_to_screen(_stage._head_pos(v)),
				"text": "%s %.1f" % [_stage._move_name(str(d.get("move_id", ""))), tl], "short": "%.1f" % tl,
				"px": maxi(_stage._min_px(), roundi(26.0 * k)), "bg": bg, "fg": fg, "blink": rel == "enemy", "dirs": [0, -1, -2, 1]})
	# Countdown to an automatic ultimate. In 2v2 the other players' countdowns show seconds only.
	for side in TeamView.sides(_stage.sim):
		var uid := _stage._active_id(str(side))
		var left := _stage.get_auto_countdown(uid)
		if left < 0.0:
			continue
		var v2 = _stage._views.get(uid)
		if v2 == null or not v2.visible:
			continue
		var rel2 := _stage._rel(str(side))
		var enemy2 := rel2 == "enemy"
		var txt: String
		if left > 0.0:
			txt = BattleText.t("battle.fx.auto_countdown", {"seconds": "%.1f" % left})
		else:
			txt = BattleText.t("battle.fx.auto_ready")
		var short := ("%.1f" % left) if left > 0.0 else BattleText.t("battle.fx.auto_short")
		var col2: Color = ArenaStage.ENEMY_TELEGRAPH_EDGE if enemy2 else (TeamView.MATE_TELEGRAPH_EDGE if rel2 == "mate" else ArenaStage.GOLD)
		if TeamView.has_trainers(_stage.sim):
			col2 = _stage._side_color(str(side)).lightened(0.35)
		var bg2 := Color(0.45, 0.08, 0.05, 0.9) if enemy2 else (Color(0.22, 0.1, 0.38, 0.9) if rel2 == "mate" else Color(0.25, 0.18, 0.02, 0.9))
		specs.append({"kind": "auto", "prio": 3 if rel2 == "self" else 4, "anchor": _stage._disp_to_screen(_stage._head_pos(v2)),
			"text": short if (_stage.quiet_combat_text or (team_mode and rel2 != "self")) else txt, "short": short,
			"px": maxi(_stage._min_px(), roundi(22.0 * k)), "bg": bg2, "fg": col2, "blink": left <= 1.0, "dirs": [0, -1, -2, 1],
			"ring": clampf(left / maxf(0.1, _stage._auto_window), 0.0, 1.0), "ring_r": 15.0 * k + 4.0, "ring_k": k})
	# Barrel countdown.
	for id in _stage._barrels:
		var b: Dictionary = _stage._barrels[id]
		if str(b["state"]) != "warning":
			continue
		var bt := "%.1f" % maxf(0.0, float(b["time_left"]))
		specs.append({"kind": "barrel", "prio": 5, "anchor": _stage._disp_to_screen(_stage.to_display(b["pos"]) + Vector2(0, -112.0)), "text": bt, "short": "",
			"px": maxi(_stage._min_px(), roundi(22.0 * k)), "bg": Color(0.3, 0.22, 0.02, 0.9), "fg": ArenaStage.BARREL_WARN, "blink": true, "dirs": [0, -1, 1], "optional": true})
	# 2v2 player tags under active units. Known trainers have their own tags, below every other text.
	_draw_status_rows(font, k)   # first, because the tags keep clear of them
	name_tags.draw(font, k)
	if team_mode and not TeamView.has_trainers(_stage.sim):
		for side in TeamView.sides(_stage.sim):
			var v3 = _stage._views.get(_stage._active_id(str(side)))
			if v3 == null or not v3.visible or not v3.is_drawable() or v3.faint_time >= 0.0:
				continue
			var rel3 := _stage._rel(str(side))
			var rc := TeamView.relation_color(rel3)
			specs.append({"kind": "tag", "prio": 6, "anchor": _stage._disp_to_screen(v3.position + Vector2(0, 22.0)),
				"text": BattleText.resolve(TeamView.tag_ref(_stage.sim, _stage.viewer_side, str(side))), "short": "",
				"px": maxi(_stage._min_px(), roundi(20.0 * k)), "bg": Color(rc.darkened(0.6), 0.85), "fg": rc.lightened(0.35), "blink": false,
				"dirs": [0, 1, -1], "optional": true, "side": str(side)})
	_stage._labels = _layout_labels(font, specs)
	for lab in _stage._labels:
		_draw_label(font, lab)
	for tx in _stage._texts:
		var t: float = float(tx["t"])
		var life: float = float(tx["life"])
		var p := t / life
		var pop := 1.0 + 0.45 * maxf(0.0, 1.0 - t / 0.12)
		var size_px: int = maxi(_stage._min_px(), roundi(float(tx["size"]) * k * pop))
		var rise := TEXT_RISE * k * (1.0 - (1.0 - p) * (1.0 - p))
		var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
		if _stage.quiet_combat_text:
			a *= 0.78
		var raw: String = text_of(tx)
		var text := BattleText.shown(font, raw)
		var sp2 := _stage._disp_to_screen(tx["pos"]) - Vector2(0, rise)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		if team_mode:
			sp2 = _float_avoid(sp2, w, float(size_px))
		var icon: String = str(tx.get("icon", ""))
		var icon_w := float(size_px) * 1.1 if icon != "" else 0.0
		# Stay inside the arena so text at the top does not cover the HUD.
		var half_w := (w + icon_w) * 0.5
		if _stage.field_rect.size.x > half_w * 2.0:
			sp2.x = clampf(sp2.x, _stage.field_rect.position.x + half_w, _stage.field_rect.end.x - half_w)
		sp2.y = clampf(sp2.y, _stage.field_rect.position.y + float(size_px) * 1.2 + 4.0, _stage.field_rect.end.y - 2.0)
		var at2 := Vector2(sp2.x - (w + icon_w) * 0.5 + icon_w, sp2.y)
		var col: Color = tx["color"]
		if icon != "":
			_draw_reward_icon(Vector2(at2.x - icon_w * 0.55, sp2.y - float(size_px) * 0.35), float(size_px) * 0.45, icon, a)
		_stage._note_text(size_px)
		BattleText.draw_text(_stage._overlay, font, at2, text, size_px, Color(col, a), text != raw, maxi(4, size_px / 5), Color(0.05, 0.07, 0.1, a))
	_ending.draw_blow(font, k)
	_ending.draw_ko_banner(font, k)
	_ending.draw_story(font, k)
	_stage._timing.draw(font, k, name_tags.shown())
	_stage._comeback.draw_line(font, k)
	_stage._gym.overlay(_stage._overlay, font, k)


# One row per unit on the field: category icon, stacks above 1, whole seconds left. Laid out in screen pixels
# with a minimum text size; beyond STATUS_ROW_MAX the last cell shows +n.
func _draw_status_rows(font: Font, k: float) -> void:
	_stage._status_rows = []
	var px: int = maxi(_stage._min_px(), roundi(17.0 * k))
	var r: float = maxf(float(px) * 0.5, 7.5 * _stage.view_scale)
	var gap: float = 4.0 * maxf(1.0, k)
	var placed_rows: Array[Rect2] = []
	for uid in _stage._views:
		var v = _stage._views[uid]
		if not v.visible or not v.is_drawable() or v.faint_time >= 0.0 or v.statuses.is_empty():
			continue
		var a: float = v.current_alpha()
		if a <= 0.05:
			continue
		var entries: Array = VfxLibrary.status_entries(v.statuses, _stage._status_defs)
		var n: int = entries.size()
		var shown: int = n if n <= STATUS_ROW_MAX else STATUS_ROW_MAX - 1
		var items: Array = []
		var total := 0.0
		for i in shown:
			var e: Dictionary = entries[i]
			var secs: int = ceili(maxf(0.0, float(e["time_left"])))
			var txt := str(secs)
			var st: int = int(e["stacks"])
			if st > 1:
				txt = "×%d %s" % [st, txt]
			var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			var w := r * 2.0 + 2.0 + tw
			items.append({"e": e, "txt": txt, "w": w, "secs": secs})
			total += w + gap
		var more := n - shown
		var more_txt := "+%d" % more if more > 0 else ""
		if more > 0:
			total += font.get_string_size(more_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + gap
		total -= gap
		var anchor := _stage._disp_to_screen(v.status_row_anchor())
		var x := clampf(anchor.x - total * 0.5, _stage.field_rect.position.x + 2.0, maxf(_stage.field_rect.position.x + 2.0, _stage.field_rect.end.x - total - 2.0))
		var cy := clampf(anchor.y, _stage.field_rect.position.y + r + 2.0, _stage.field_rect.end.y - r - 2.0)
		# Move up a row when neighbouring units' rows overlap.
		for _try in 3:
			var probe := Rect2(x - 1.0, cy - r - 1.0, total + 3.0, r * 2.0 + 2.0)
			var hit := false
			for placed in placed_rows:
				if probe.intersects(placed):
					hit = true
					break
			if not hit:
				break
			cy -= r * 2.0 + 4.0
		placed_rows.append(Rect2(x - 1.0, cy - r - 1.0, total + 3.0, r * 2.0 + 2.0))
		var row_items: Array = []
		for it in items:
			var e2: Dictionary = it["e"]
			var ic := Vector2(x + r, cy)
			var cat: String = str(e2["category"])
			# A dark plate keeps numbers readable on any terrain. Partner rows get an outline in the partner colour.
			var plate := Rect2(x - 1.0, cy - r - 1.0, float(it["w"]) + 3.0, r * 2.0 + 2.0)
			_stage._overlay.draw_rect(plate, Color(0.04, 0.07, 0.09, 0.7 * a))
			if v.is_partner:
				_stage._overlay.draw_rect(plate, Color(_stage._partner_color(v.side), 0.9 * a), false, maxf(1.0, 1.5 * k))
			UnitView.draw_status_icon(_stage._overlay, ic, cat, r * 0.85, a, float(e2["time_left"]))
			var tcol: Color = UnitView.CATEGORY_COLORS.get(cat, Color.WHITE).lightened(0.35)
			_stage._note_text(px)
			BattleText.draw_text(_stage._overlay, font, Vector2(x + r * 2.0 + 2.0, cy + float(px) * 0.36), str(it["txt"]), px, Color(tcol, a), false, maxi(2, px / 6), Color(0.02, 0.03, 0.05, a))
			row_items.append({"id": str(e2["id"]), "category": cat, "stacks": int(e2["stacks"]), "seconds": int(it["secs"]),
				"rect": Rect2(x, cy - r, float(it["w"]), r * 2.0), "text": str(it["txt"])})
			x += float(it["w"]) + gap
		if more_txt != "":
			_stage._note_text(px)
			BattleText.draw_text(_stage._overlay, font, Vector2(x, cy + float(px) * 0.36), more_txt, px, Color(ArenaStage.MUTED_TEXT, a), false, maxi(2, px / 6), Color(0.02, 0.03, 0.05, a))
		_stage._status_rows.append({"unit_id": str(uid), "items": row_items, "more": more, "partner": bool(v.is_partner), "rect": placed_rows.back()})


# In crowded 2v2 fights text avoids placed labels by moving up, at most three times.
func _float_avoid(base: Vector2, w: float, px: float) -> Vector2:
	var p := base
	for _i in 3:
		var r := Rect2(p.x - w * 0.5, p.y - px, w, px * 1.2)
		var hit: Rect2 = Rect2()
		for lab in _stage._labels:
			if r.intersects(lab["rect"]):
				hit = lab["rect"]
				break
		if hit.size == Vector2.ZERO:
			return p
		p.y = hit.position.y - LABEL_GAP - 2.0
	return p


# Screen rectangle including the countdown ring, kept inside the arena.
func _label_rect(font: Font, spec: Dictionary, text: String, offset_steps: int) -> Rect2:
	var px: int = int(spec["px"])
	var shown_text := BattleText.shown(font, text)
	var w := font.get_string_size(shown_text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var h := float(px) * 1.45
	var extra_top := 0.0
	if spec.has("ring"):
		extra_top = float(spec["ring_r"]) * 2.0 + 14.0 * float(spec["ring_k"]) + 2.0
	var full_h := h + extra_top
	var c: Vector2 = spec["anchor"]
	c.y += float(offset_steps) * (full_h + LABEL_GAP)
	var half := w * 0.5 + h * 0.4
	if _stage.field_rect.size.x > half * 2.0:
		c.x = clampf(c.x, _stage.field_rect.position.x + half, _stage.field_rect.end.x - half)
	var top := c.y - h * 0.5 - extra_top
	if _stage.field_rect.size.y > full_h * 2.0:
		top = clampf(top, _stage.field_rect.position.y + 2.0, _stage.field_rect.end.y - full_h - 2.0)
	return Rect2(c.x - half, top, half * 2.0, full_h)


func _layout_labels(font: Font, specs: Array) -> Array:
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["prio"]) < int(b["prio"]))
	var placed: Array = []
	for item in specs:
		var spec: Dictionary = item
		var variants: Array[String] = [str(spec["text"])]
		var short: String = str(spec.get("short", ""))
		if short != "" and short != str(spec["text"]):
			variants.append(short)
		var done := false
		for text in variants:
			for d in spec["dirs"]:
				var r := _label_rect(font, spec, text, int(d))
				if not _label_hits(r, placed):
					var lab := spec.duplicate()
					lab["text"] = text
					lab["rect"] = r
					placed.append(lab)
					done = true
					break
			if done:
				break
		if not done and not bool(spec.get("optional", false)):
			# Required label: use the short version at the last candidate spot, even if it overlaps.
			var text2: String = variants[variants.size() - 1]
			var dirs: Array = spec["dirs"]
			var lab2 := spec.duplicate()
			lab2["text"] = text2
			lab2["rect"] = _label_rect(font, spec, text2, int(dirs[dirs.size() - 1]))
			placed.append(lab2)
	return placed


func _label_hits(r: Rect2, placed: Array) -> bool:
	for lab in placed:
		if r.grow(LABEL_GAP * 0.5).intersects((lab["rect"] as Rect2).grow(LABEL_GAP * 0.5)):
			return true
	return false


func _draw_label(font: Font, lab: Dictionary) -> void:
	var r: Rect2 = lab["rect"]
	var px: int = int(lab["px"])
	var h := float(px) * 1.45
	var pill := Rect2(r.position.x, r.end.y - h, r.size.x, h)
	if lab.has("ring"):
		var k: float = float(lab["ring_k"])
		var rr: float = float(lab["ring_r"])
		var ring_c := Vector2(pill.get_center().x, pill.position.y - rr - 14.0 * k + h * 0.5 - 2.0)
		ring_c.y = maxf(ring_c.y, r.position.y + rr + 2.0)
		_stage._overlay.draw_circle(ring_c, rr + 2.0, Color(0.05, 0.07, 0.1, 0.85))
		_stage._overlay.draw_arc(ring_c, rr, -PI * 0.5, -PI * 0.5 + TAU * float(lab["ring"]), 28, lab["fg"], maxf(2.0, 4.0 * k), false)
	_draw_pill_rect(font, pill, str(lab["text"]), px, lab["bg"], lab["fg"], bool(lab["blink"]))


func _draw_pill_rect(font: Font, r: Rect2, text: String, size_px: int, bg: Color, fg: Color, blink_edge: bool) -> void:
	var shown_text := BattleText.shown(font, text)
	var w := font.get_string_size(shown_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	_stage._overlay.draw_rect(r, bg)
	var edge := fg if (not blink_edge or int(_stage._time * 8.0) % 2 == 0) else Color(fg, 0.3)
	_stage._overlay.draw_rect(r, edge, false, maxf(1.5, float(size_px) * 0.1))
	_stage._note_text(size_px)
	BattleText.draw_text(_stage._overlay, font, Vector2(r.get_center().x - w * 0.5, r.get_center().y + float(size_px) * 0.36), shown_text, size_px, fg, shown_text != text)


# draw = a card with a plus sign, ball = a capture ball.
func _draw_reward_icon(c: Vector2, r: float, icon: String, a: float) -> void:
	if icon == "ball":
		_stage._overlay.draw_circle(c, r, Color(1, 1, 1, a))
		var top := PackedVector2Array()
		for k in 13:
			var ang := PI + PI * float(k) / 12.0
			top.append(c + Vector2(cos(ang), sin(ang)) * r)
		_stage._overlay.draw_colored_polygon(top, Color("e8463c", a))
		_stage._overlay.draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0.08, 0.08, 0.1, a), maxf(1.0, r * 0.2))
		_stage._overlay.draw_circle(c, r * 0.3, Color(0.08, 0.08, 0.1, a))
		_stage._overlay.draw_circle(c, r * 0.16, Color(1, 1, 1, a))
	else:
		var rect := Rect2(c - Vector2(r * 0.75, r), Vector2(r * 1.5, r * 2.0))
		_stage._overlay.draw_rect(rect, Color("8fd3ff", a))
		_stage._overlay.draw_rect(rect, Color(0.05, 0.07, 0.1, a), false, maxf(1.0, r * 0.15))
		_stage._overlay.draw_line(c - Vector2(r * 0.4, 0), c + Vector2(r * 0.4, 0), Color(0.05, 0.07, 0.1, a), maxf(1.0, r * 0.22))
		_stage._overlay.draw_line(c - Vector2(0, r * 0.4), c + Vector2(0, r * 0.4), Color(0.05, 0.07, 0.1, a), maxf(1.0, r * 0.22))


# Aim label per card kind, with the reason appended when the target is not legal.
func _aim_label_spec(k: float) -> Dictionary:
	var kind: String = str(_stage._aim.get("kind", ""))
	var valid := bool(_stage._aim.get("valid", true))
	var text := ""
	var at := Vector2.ZERO
	match kind:
		"swap":
			text = BattleText.t("battle.fx.aim_swap", {"name": _stage._unit_ref(str(_stage._aim.get("unit_id", "")))})
			var v = _stage._views.get(_stage._active_id(_stage.viewer_side))
			if v == null:
				return {}
			at = _stage._disp_to_screen(_stage._head_pos(v))
		"shield":
			var v2 = _stage._views.get(str(_stage._aim.get("unit_id", "")))
			if v2 == null:
				v2 = _stage._views.get(_stage._active_id(_stage.viewer_side))
			if v2 == null:
				return {}
			text = BattleText.t("battle.fx.aim_shield", {"card": BattleText.card_ref("shield", _stage._cfg), "name": _stage._unit_ref(str(v2.unit_id))})
			at = _stage._disp_to_screen(_stage._head_pos(v2))
		"partner":
			text = BattleText.t("battle.fx.aim_partner", {"name": _stage._unit_ref(str(_stage._aim.get("unit_id", "")))})
			at = _stage._disp_to_screen(_stage.to_display(_stage.partner_spawn_world(_stage.viewer_side)) + Vector2(0, -84.0))
		"evolve":
			var ve = _stage._views.get(_stage._active_id(_stage.viewer_side))
			if ve == null:
				return {}
			var u = _stage._unit(_stage._active_id(_stage.viewer_side))
			text = BattleText.t("battle.fx.aim_evolve", {"from": _stage._unit_ref(_stage._active_id(_stage.viewer_side)), "to": BattleText.next_form_ref(u, _stage._cfg)})
			at = _stage._disp_to_screen(_stage._head_pos(ve))
		"blocked":
			var vb = _stage._views.get(str(_stage._aim.get("unit_id", "")))
			if vb == null:
				return {}
			return {"kind": "aim", "prio": 0, "anchor": _stage._disp_to_screen(_stage._head_pos(vb)), "text": str(_stage._aim.get("reason_text", "")),
				"short": "", "px": maxi(_stage._min_px(), roundi(26.0 * k)), "bg": Color(0.5, 0.05, 0.05, 0.9), "fg": Color.WHITE, "blink": false, "dirs": [0, -1, 1, -2]}
		"signature":
			if _stage._aim_shape.is_empty() or not (_stage._aim.get("point") is Vector2):
				return {}
			text = BattleText.t("battle.fx.aim_signature", {"name": _stage._unit_ref(str(_stage._aim_shape.get("unit_id", ""))), "move": _stage._move_ref(str(_stage._aim_shape.get("move_id", "")))})
			at = _stage._disp_to_screen(_stage.to_display(_stage._aim["point"]) + Vector2(0, -56.0))
	if text == "":
		return {}
	if (kind == "swap" or kind == "partner") and str(_stage._aim.get("unit_id", "")) == "":
		# No candidate on the bench: say so instead of showing a placeholder name.
		text = BattleText.t("battle.chip.none_swap" if kind == "swap" else "battle.chip.none_partner")
		at = _stage._disp_to_screen(_stage.to_display(_stage.partner_spawn_world(_stage.viewer_side)) + Vector2(0, -84.0)) if kind == "partner" else at
		return {"kind": "aim", "prio": 0, "anchor": at, "text": text, "short": "", "px": maxi(_stage._min_px(), roundi(26.0 * k)),
			"bg": Color(0.5, 0.05, 0.05, 0.9), "fg": Color.WHITE, "blink": false, "dirs": [0, -1, 1, -2]}
	if not valid:
		var reason: String = str(_stage._aim.get("reason_text", ""))
		text = BattleText.t("battle.fx.aim_invalid", {"text": text, "reason": reason if reason != "" else BattleText.t("battle.fx.no_target")})
	var bg := Color(0.5, 0.05, 0.05, 0.9) if not valid else Color(0.08, 0.1, 0.14, 0.88)
	var fg := Color.WHITE if not valid else ArenaStage.AIM_COLOR
	return {"kind": "aim", "prio": 0, "anchor": at, "text": text, "short": "", "px": maxi(_stage._min_px(), roundi(26.0 * k)),
		"bg": bg, "fg": fg, "blink": false, "dirs": [0, -1, 1, -2]}
