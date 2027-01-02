extends "res://scripts/ui/hud_model.gd"

# Where everything on the battle HUD is: status cards, hand slots, target strip, drawer, result panel, and the conversion between
# screen and arena. Also holds the interaction state that several parts share.
# battle_hud.gd extends this class; the hud_*.gd modules hold a reference to it.

const BattleTicker := preload("res://scripts/ui/battle_ticker.gd")
const RoleBadge := preload("res://scripts/view/role_badge.gd")

signal feed_posted(ref: Dictionary, color: Color, priority: int)
signal tutorial_step_completed(bit: int)
signal ui_sound(ui_id: String)

const PAD := 18.0
const TOP_TIMER_W := 92.0
const TOP_TIMER_GAP := 14.0
const BOTTOM_H := 316.0       # resource row, cards and bottom safe area
const CARDS_TOP := 112.0
const RES_ROW_Y := 38.0       # centre of the resource row, from the top of the bottom band
const GEAR_SIZE := 64.0       # at the right end of the resource row, within reach of the thumb
const SIDE_W := 372.0         # column with the cards in a wide window
const SIDE_CARD_H := 196.0
const CARD_H := 180.0
const SIG_W := 164.0
const CARD_GAP := 10.0
const MINI_W := 136.0
const MINI_H := 52.0
const CHIP_W := 220.0
const CHIP_H := 118.0
const CHIP_W_SINGLE := 340.0  # wider when there is one target, to fit "current -> next form"
const MINI_CARD_H := 68.0     # compact 2v2 status card
const MINI_CARD_STEP := 74.0
const PANEL := Color("172c2d")
const PANEL_EDGE := Color("89764b")
const CARD := Color("27403d")
const CARD_DARK := Color("172d2e")
const BUTTON_BG := Color("20383a")
const GREEN := Color("60df85")
const RED := Color("ef6b5b")
const ORANGE := Color("f0a868")
const ALERT := Color("ff3b4e")
const PARTNER_COLOR := Color("7cf2c2")
const KIND_COLORS := {
	"swap": Color("c4a5e5"),
	"shield": Color("8fd3ff"),
	"partner": Color("7cf2c2"),
	"evolve": Color("ffb347"),
	"signature": Color("f4cb61"),
}

const FEEDBACK_SECONDS := 2.6
const RESULT_REASONS: Array[String] = ["knockout", "time_limit", "forfeit", "aborted", "driven_off"]
# After a knockout the arena gets this long for its ending before the result panel opens. The overlay already blocks input,
# and a tap skips straight to the panel. Other endings open the panel at once.
const RESULT_BEAT := {"victory": 2.4, "defeat": 2.2}   # the last blow, the fall and the cheer (arena_ending.gd) come first
const RESULT_INTRO := 0.28              # backdrop fades in while the panel bounces (victory) or drops slightly (defeat)

# The cards stand beside the arena when the window is wide enough. The adventure keeps them below it, because its frame has
# its own layout.
var side_cards := true
var _scale := 1.0
var _field_rect := Rect2()

var _clock := 0.0                       # animation clock in real time, independent of the simulation
var _feedback: Dictionary = {}          # translatable reference {"loc", "params"}; empty shows the default hint
var _feedback_until := -1.0
var _feed_side := ""                    # side a message about somebody else speaks of
var _feedback_priority := 0
var _feedback_last_ref: Dictionary = {}
var _feedback_last_at := -100.0
var _ball_flash_until := -1.0
var _shown_energy := 0.0                 # balls and progress as drawn: rises smoothly, never above the real value
# Per side; setup rebuilds these for every side in the simulation.
var _shown_hp: Dictionary = {"player": 1.0, "opponent": 1.0}
var _hit_flash_until: Dictionary = {"player": -1.0, "opponent": -1.0}
var _alert_until: Dictionary = {"player": -1.0, "opponent": -1.0}   # status card flashes after a rival's partner, evolution or automatic ultimate
var _status_strips: Dictionary = {}      # side -> {active: [items], partner: [items]} from the last frame
var _role_badges: Array = []            # badges drawn in the last frame: [{where, unit_id, role, center, r}]
var _info_open := false
var _armed_card: Dictionary = {}

# Card animations, keyed by card_id.
var _shake_start: Dictionary = {}
var _pending: Dictionary = {}           # card_id -> {until, pos}
var _flyback: Dictionary = {}           # card_id -> {from, t0}
var _drawn_at: Dictionary = {}          # card_id -> _clock, for the pop of a newly drawn card
var _recycling: Dictionary = {}         # card_id -> {card, rect, t0, sig, mini} while a recycled card vanishes
var _slot_cache: Dictionary = {}        # card_id -> {card, rect, sig, mini}: last known place, where a recycled card vanishes
var _sig_ready_at := -100.0
var _tip: Dictionary = {}               # {title(ref), body(ref), until, rect}

# Dragging.
var _press: Dictionary = {}             # {kind, index, card, start, pos, dragging, slot, mini}
var _hover_target: Dictionary = {}      # result of the last drop test

# Result overlay.
var _overlay_visible := false
var _result_reason := ""
var _result_time := 0.0
var _result_color := WHITE
var _result_mode := "solo"
var _result_team := ""                  # 2v2: win, lose or draw; empty in 1v1
var _result_at := -100.0                # _clock when the result panel starts to open; the arena ending plays before it
var _rematch_voted := false
var _button_press_until: Dictionary = {}
var _tutorial_steps := 7
var _battle_stats := {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
var _stats_seen := false
var _report_open := false
var _report_side := ""
var _skip_award_animation := false


# --- Arena coordinates (from ArenaView, or the same rules without one) ---

func _arena_size() -> Vector2:
	var a: Array = _cfg_section("arena").get("size", [480, 576])
	return Vector2(float(a[0]), float(a[1])) if a.size() >= 2 else Vector2(480, 576)


func _fallback_mapping() -> Array:
	var asz := _arena_size()
	var k: float = maxf(0.01, minf(_field_rect.size.x / asz.x, _field_rect.size.y / asz.y))
	var origin: Vector2 = _field_rect.position + (_field_rect.size - asz * k) * 0.5
	return [origin, k, asz]


func _arena_screen_rect() -> Rect2:
	if _arena_view != null:
		return _arena_view.get_arena_screen_rect()
	var m := _fallback_mapping()
	return Rect2(m[0], (m[2] as Vector2) * float(m[1]))


func _screen_to_world(p: Vector2) -> Vector2:
	if _arena_view != null:
		return _arena_view.screen_to_world(p)
	var m := _fallback_mapping()
	var d: Vector2 = (p - (m[0] as Vector2)) / float(m[1])
	return (m[2] as Vector2) - d if TeamView.viewer_flipped(sim, viewer_side) else d


func _world_to_screen(p: Vector2) -> Vector2:
	if _arena_view != null:
		return _arena_view.world_to_screen(p)
	var m := _fallback_mapping()
	var d: Vector2 = (m[2] as Vector2) - p if TeamView.viewer_flipped(sim, viewer_side) else p
	return (m[0] as Vector2) + d * float(m[1])


func _unit_screen_pos(unit_id: String) -> Vector2:
	if _arena_view != null:
		return _arena_view.get_unit_screen_position(unit_id)
	var u = _units().get(unit_id)
	return _world_to_screen(_vec(u.position)) if u != null else Vector2(-9999, -9999)


# --- Wide windows ---

func _wide() -> bool:
	return side_cards and size.x >= 1.2 * size.y


# Resource row, cards and ultimate: a band at the bottom, or a column on the right.
func get_hand_area() -> Rect2:
	if _wide():
		var top := BattleTicker.height_for(size)
		return Rect2(size.x - SIDE_W * _scale, top, SIDE_W * _scale, size.y - top)
	return Rect2(0.0, size.y - BOTTOM_H * _scale, size.x, BOTTOM_H * _scale)


func get_settings_button_rect() -> Rect2:
	var s: float = _scale
	var gs: float = GEAR_SIZE * s
	return Rect2(size.x - PAD * s - gs, get_hand_area().position.y + RES_ROW_Y * s - gs * 0.5, gs, gs)


# Width of the arena with its status bar.
func _main_w() -> float:
	return get_hand_area().position.x if _wide() else size.x


# Slot 4 is the ultimate.
func _side_slot(index: int) -> Rect2:
	var s := _scale
	var area := get_hand_area()
	var top := area.position.y + CARDS_TOP * s
	var gap := CARD_GAP * s
	var h := minf(SIDE_CARD_H * s, (area.end.y - PAD * s - top - gap * 4.0) / 5.0)
	return Rect2(area.position.x + PAD * s, top + (h + gap) * float(index), area.size.x - PAD * s * 2.0, h)


# --- Top: status cards and drawer ---

func _player_cards() -> Dictionary:
	var out: Dictionary = {}
	if sim == null:
		return out
	var s: float = _scale
	var pad: float = PAD * s
	if not _team_mode():
		var timer := _top_timer_rect()
		var left := Rect2(pad, timer.position.y, maxf(0.0, timer.position.x - TOP_TIMER_GAP * s - pad), 44.0 * s)
		var right_x := timer.end.x + TOP_TIMER_GAP * s
		var right := Rect2(right_x, timer.position.y, maxf(0.0, _main_w() - pad - right_x), 44.0 * s)
		out[viewer_side] = left
		out[_rival_side()] = right
		return out
	var sides: Array = [viewer_side] + _mates() + _enemies()
	var width: float = minf(340.0 * s, size.x - pad * 2.0)
	var y: float = _field_rect.position.y + 66.0 * s
	for i in sides.size():
		out[str(sides[i])] = Rect2(pad, y + float(i) * MINI_CARD_STEP * s, width, MINI_CARD_H * s)
	return out


# which: "you" or "rival", and in 2v2 also "mate", "foe1" (same as "rival") and "foe2". Empty rect when absent.
func get_status_card_rect(which: String) -> Rect2:
	if _team_mode():
		var side := ""
		match which:
			"you":
				side = viewer_side
			"mate":
				var m := _mates()
				side = str(m[0]) if not m.is_empty() else ""
			"rival", "foe1", "foe2":
				var e := _enemies()
				var i := 1 if which == "foe2" else 0
				side = str(e[i]) if e.size() > i else ""
		return get_player_card_rect(side)
	if which == "you":
		return get_player_card_rect(viewer_side)
	return get_player_card_rect(_rival_side())


# 1v1: the YOU or RIVAL card. 2v2: a compact card, own team on the left and rivals on the right.
func get_player_card_rect(side: String) -> Rect2:
	var cards := _player_cards()
	return cards.get(side, Rect2())


func _top_timer_rect() -> Rect2:
	var s: float = _scale
	var y := 8.0 * s + BattleTicker.height_for(size)
	return Rect2(_main_w() * 0.5 - TOP_TIMER_W * s * 0.5, y, TOP_TIMER_W * s, 38.0 * s)


# Right to left: [{unit_id, center}]
func _team_dot_centers(side: String, rect: Rect2) -> Array:
	var out: Array = []
	if sim == null:
		return out
	var s: float = _scale
	var ids: Array = _team_ids(side)
	var n: int = ids.size()
	var compact := _team_mode()
	var right_center := Vector2(rect.end.x - (13.0 if compact else 18.0) * s, rect.position.y + (15.0 if compact else 18.0) * s)
	var step: float = (21.0 if compact else 28.0) * s
	for i in n:
		out.append({"unit_id": str(ids[i]), "center": right_center - Vector2(float(n - 1 - i) * step, 0.0)})
	return out


# Nearest dot of a benched team member. bench_only keeps living ones that are not already partners.
func _nearest_team_dot(pos: Vector2, bench_only: bool) -> String:
	var best := ""
	var best_d := 30.0 * _scale
	for e in _team_dot_centers(viewer_side, get_status_card_rect("you")):
		var d: Dictionary = e
		var uid: String = str(d["unit_id"])
		var u = _units().get(uid)
		if u == null or uid == _active_id(viewer_side):
			continue
		if bench_only and (not u.is_alive() or str(u.state) != "benched" or bool(_ug(u, "is_partner", false))):
			continue
		var dist: float = pos.distance_to(d["center"])
		if dist <= best_d:
			best_d = dist
			best = uid
	return best


func _info_toggle_rect() -> Rect2:
	var x: float = _info_panel_rect().end.x - 52.0 * _scale if _info_open else 0.0
	return Rect2(x, _field_rect.position.y + 10.0 * _scale, 52.0 * _scale, 56.0 * _scale)


func _info_panel_rect() -> Rect2:
	var height: float = (140.0 + float(_all_sides().size()) * MINI_CARD_STEP) * _scale
	return Rect2(0.0, _field_rect.position.y + 4.0 * _scale, minf(374.0 * _scale, size.x * 0.78), minf(height, _field_rect.size.y - 8.0 * _scale))


func _team_ping_rects() -> Dictionary:
	var panel := _info_panel_rect()
	var s := _scale
	var y := _field_rect.position.y + (72.0 + float(_all_sides().size()) * MINI_CARD_STEP) * s
	var width := (panel.size.x - 30.0 * s) * 0.5
	return {"focus": Rect2(10.0 * s, y, width, 52.0 * s),
		"shield": Rect2(20.0 * s + width, y, width, 52.0 * s)}


# At the lower right of a portrait; nothing is drawn without a role.
func _draw_unit_badge(where: String, unit, c: Vector2, r: float, alpha: float = 1.0) -> void:
	if unit == null:
		return
	var role: String = str(_ug(unit, "role", ""))
	if role == "":
		return
	RoleBadge.draw(self, c, role, r, alpha)
	_role_badges.append({"where": where, "unit_id": str(unit.id), "role": role, "center": c, "r": r})


# --- Bottom: hand and target strip ---

func get_hand_slot_rect(index: int) -> Rect2:
	if _wide():
		return _side_slot(index)
	var s: float = _scale
	var y0: float = size.y - BOTTOM_H * s
	var avail: float = size.x - PAD * s * 2.0 - SIG_W * s - CARD_GAP * s * 4.0
	var cw: float = avail / 4.0
	return Rect2(PAD * s + (cw + CARD_GAP * s) * float(index), y0 + CARDS_TOP * s, cw, CARD_H * s)


func signature_slot_unlocked() -> bool:
	var u = _display_unit(viewer_side)
	return u != null and u.is_alive() and _unit_stage(u).x >= _unit_stage(u).y and _unit_signature_move(str(u.id)) != ""


func get_signature_slot_rect() -> Rect2:
	if _wide():
		return _side_slot(4)
	var s: float = _scale
	var y0: float = size.y - BOTTOM_H * s
	return Rect2(size.x - PAD * s - SIG_W * s, y0 + CARDS_TOP * s, SIG_W * s, CARD_H * s)


func _mini_rect(i: int) -> Rect2:
	var s: float = _scale
	var sig := get_signature_slot_rect()
	return Rect2(sig.end.x - MINI_W * s * float(i + 1) - 8.0 * s * float(i), sig.position.y - MINI_H * s - 8.0 * s, MINI_W * s, MINI_H * s)


# Cards that can be touched now: [{card, rect, mini, sig}]. The permanent swap card takes slot 0 and random cards start at
# slot 1. Without a permanent swap card random cards start at slot 0.
func _card_slots() -> Array:
	var out: Array = []
	var hand := _hand()
	var fixed := _has_fixed_swap(hand)
	var normal_i := 1 if fixed else 0
	var active_id := _active_id(viewer_side)
	var minis: Array = []
	var fixed_done := false
	for c in hand:
		var cd: Dictionary = c
		if str(cd["kind"]) == "signature":
			if str(cd.get("unit_id", "")) == active_id and signature_slot_unlocked():
				out.append({"card": cd, "rect": get_signature_slot_rect(), "mini": false, "sig": true})
		elif fixed and not fixed_done and _is_fixed_swap(cd):
			fixed_done = true
			out.append({"card": cd, "rect": get_hand_slot_rect(0), "mini": false, "sig": false, "fixed": true})
		elif normal_i < 4:
			out.append({"card": cd, "rect": get_hand_slot_rect(normal_i), "mini": false, "sig": false})
			normal_i += 1
	for i in minis.size():
		out.append({"card": minis[i], "rect": _mini_rect(i), "mini": true, "sig": true})
	return out


# On a tall screen the strip takes the resource row, right above the cards: in the arena it would lie on the creatures at its
# lower edge. In a wide window the cards are at the side, and the strip stays in the arena.
func _strip_top() -> float:
	if _wide():
		return _field_rect.end.y - (CHIP_H + 16.0) * _scale
	return get_hand_area().position.y + (CARDS_TOP - CHIP_H - 4.0) * _scale


# How far to the right the strip may go: on a tall screen up to the settings button, which works at any time.
func _strip_right() -> float:
	return _main_w() - PAD * _scale if _wide() else get_settings_button_rect().position.x - 10.0 * _scale


# [{unit_id, rect, legal, reason, label_ref, next_stage?}]
func _strip_chips(card: Dictionary) -> Array:
	var kind: String = str(card.get("kind", ""))
	var entries: Array = []
	for t in _card_targets(card):
		var e: Dictionary = t
		var u = _units().get(str(e["unit_id"]))
		if u == null:
			continue
		if kind == "swap" and not u.is_alive():
			continue
		entries.append(e)
	var out: Array = []
	var s: float = _scale
	var n := entries.size()
	if n == 0 or kind == "signature":
		return out
	var gap: float = 16.0 * s
	var cw: float = minf((CHIP_W_SINGLE if n == 1 else CHIP_W) * s, (_strip_right() - PAD * s - gap * float(n - 1)) / float(n))
	var total: float = cw * float(n) + gap * float(n - 1)
	var x0: float = minf((_main_w() - total) * 0.5, _strip_right() - total)
	var y: float = _strip_top()
	for i in n:
		var e: Dictionary = entries[i]
		var uid: String = str(e["unit_id"])
		var u = _units().get(uid)
		var reason: String = str(e.get("reason", ""))
		var legal := not BLOCKING_REASONS.has(reason)
		var label: Dictionary
		if not legal:
			label = _target_block_ref(card, uid, reason)
		else:
			match kind:
				"swap":
					label = BattleText.loc_ref("battle.chip.swap")
				"shield":
					label = BattleText.card_ref("shield", _cfg())
				"partner":
					label = _partner_profile_ref(uid)
					if label.is_empty():
						label = BattleText.loc_ref("battle.chip.partner")
				"evolve":
					label = BattleText.loc_ref("battle.chip.evolve", {"from": _unit_ref(uid), "to": BattleText.next_form_ref(u, _cfg(), int(e.get("next_stage", 0)))})
				_:
					label = {}
		var chip := {"unit_id": uid, "rect": Rect2(x0 + (cw + gap) * float(i), y, cw, CHIP_H * s), "legal": legal, "reason": reason, "label_ref": label}
		if e.has("next_stage"):
			chip["next_stage"] = int(e["next_stage"])
		out.append(chip)
	return out


# --- Result panel ---

# Compares winner_team with the viewer's team when present (in 2v2 the winner is itself a team); otherwise compares sides.
func _show_result(winner: String, reason: String, time_sec: float, winner_team: String = "", intro: bool = true) -> void:
	_overlay_visible = true
	_cancel_drag(false)
	_tip = {}
	var wt := winner_team
	if wt == "" and _team_mode():
		wt = winner
	var outcome := "draw"
	if wt != "":
		if wt != "draw" and wt == TeamView.team_of(sim, viewer_side):
			outcome = "victory"
		elif wt == "A" or wt == "B":
			outcome = "defeat"
	elif winner == viewer_side:
		outcome = "victory"
	elif winner != "" and winner != "draw" and _all_sides().has(winner):
		outcome = "defeat"
	# Aborted by the server; this is not a draw.
	if wt == "none" or reason == "aborted":
		outcome = "aborted"
	# Story battle: the opponent retreated, so nobody won.
	if reason == "driven_off":
		outcome = "driven_off"
	_result_title = outcome
	_result_color = GREEN if outcome == "victory" else (RED if outcome == "defeat" else GOLD)
	_result_team = ""
	if _team_mode() and not outcome in ["aborted", "driven_off"]:
		_result_team = {"victory": "win", "defeat": "lose"}.get(outcome, "draw")
	_result_reason = reason
	_result_time = time_sec
	_skip_award_animation = not intro
	if not intro:
		_result_at = _clock - RESULT_INTRO
	else:
		_result_at = _clock + (float(RESULT_BEAT.get(outcome, 0.0)) if reason == "knockout" else 0.0)


# 0 = the arena ending is still playing, 1 = the panel is in place and its buttons work.
func get_result_intro_progress() -> float:
	if not _overlay_visible:
		return 0.0
	return clampf((_clock - _result_at) / RESULT_INTRO, 0.0, 1.0)


func _award_panel_rect() -> Rect2:
	return Rect2(size.x * 0.5 - 330.0 * _scale, size.y * 0.5 - 480.0 * _scale, 660.0 * _scale, 960.0 * _scale)


func _report_panel_rect() -> Rect2:
	var counts := {}
	var count := 3
	for u in _units().values():
		var side := str(u.side)
		counts[side] = int(counts.get(side, 0)) + 1
		count = maxi(count, int(counts[side]))
	var height := (440.0 + 96.0 * mini(count, 6)) * _scale
	return Rect2(size.x * 0.5 - 330.0 * _scale, (size.y - height) * 0.5, 660.0 * _scale, height)


func get_result_details_rect() -> Rect2:
	if _report_open:
		return Rect2(_report_panel_rect().position + Vector2(16, 18) * _scale, Vector2(154, 68) * _scale)
	if not get_result_awards().is_empty():
		var panel := _award_panel_rect()
		return Rect2(panel.get_center().x - 150.0 * _scale, panel.position.y + 758.0 * _scale, 300.0 * _scale, 58.0 * _scale)
	return Rect2(size.x * 0.5 - 150.0 * _scale, size.y * 0.5 + 68.0 * _scale, 300.0 * _scale, 54.0 * _scale)


func _report_seat_rects() -> Dictionary:
	var out := {}
	var sides: Array = [viewer_side] + _mates() + _enemies()
	var panel := _report_panel_rect()
	var width: float = (panel.size.x - 40.0 * _scale) / maxf(1.0, sides.size())
	for i in sides.size():
		out[str(sides[i])] = Rect2(panel.position + Vector2(20.0 * _scale + i * width, 104.0 * _scale), Vector2(width - 6.0 * _scale, 70.0 * _scale))
	return out


func _result_button_rects() -> Dictionary:
	var s: float = _scale
	var w: float = size.x
	var h: float = size.y
	var bw: float = 250.0 * s
	var bh: float = 100.0 * s
	var gap: float = 24.0 * s
	var y: float = _report_panel_rect().end.y - 120.0 * s if _report_open else _award_panel_rect().end.y - 120.0 * s if not get_result_awards().is_empty() else h * 0.5 + 140.0 * s
	return {
		"rematch": Rect2(w * 0.5 - gap * 0.5 - bw, y, bw, bh),
		"exit": Rect2(w * 0.5 + gap * 0.5, y, bw, bh),
	}


func _result_button_label(id: String) -> String:
	if id == "rematch":
		if _result_mode == "duo" and _rematch_voted:
			return Loc.t("battle.result.waiting_all") if _team_mode() else Loc.t("battle.result.waiting")
		return Loc.t("battle.result.next_opponent") if _result_mode == "coop" else Loc.t("battle.result.rematch")
	return Loc.t("battle.result.leave") if _result_mode == "duo" else Loc.t("battle.result.menu")


# --- Dragging ---

func is_dragging() -> bool:
	return not _press.is_empty() and bool(_press.get("dragging", false))


func _cancel_drag(sound: bool = true) -> void:
	if not _press.is_empty():
		var card: Dictionary = _press["card"]
		if str(card.get("kind", "")) == "signature":
			_flyback[str(card["card_id"])] = {"from": _press["pos"], "t0": _clock}
		if sound and bool(_press.get("dragging", false)):
			ui_sound.emit("card_return")
	_press = {}
	_hover_target = {}
	_clear_preview()


func _clear_preview() -> void:
	_hover_target = {}
	if _arena_view != null:
		_arena_view.set_aim_preview({})


# --- Feedback line ---

func _feed(key: String, params: Dictionary, color: Color, seconds: float = FEEDBACK_SECONDS, priority: int = 1, force: bool = false) -> void:
	if key.contains(".rival_") or key.contains(".mate_"):
		params["who"] = TeamView.who_ref(sim, viewer_side, _feed_side)
	_set_feedback(BattleText.loc_ref(key, params), color, seconds, priority, force)


func _feed_ref(ref: Dictionary, color: Color, seconds: float = FEEDBACK_SECONDS, priority: int = 1, force: bool = false) -> void:
	_set_feedback(ref, color, seconds, priority, force)


# Priorities: 0 information, 1 normal, 2 important (rejected, fainted, evolved, result), 3 alert (rival ultimate, partner,
# evolution). A lower priority never replaces a higher one that is still visible, unless force is set.
# An empty ref restores the default hint.
func _set_feedback(ref: Dictionary, color: Color, seconds: float = FEEDBACK_SECONDS, priority: int = 1, force: bool = false) -> void:
	if not ref.is_empty():
		feed_posted.emit(ref, color, priority)
	if not force and priority < 2:
		if _team_mode() and priority == 0:
			return
		if ref == _feedback_last_ref and _clock - _feedback_last_at < 1.25:
			return
	if not force and _feedback_until > _clock:
		if priority < _feedback_priority:
			return
		# Routine events must remain readable instead of replacing each other
		# several times in one frame. Urgent alerts still replace immediately.
		if priority == 0 and _feedback_priority == 0 and _clock - _feedback_last_at < 0.9:
			return
	_feedback_last_ref = ref.duplicate(true)
	_feedback_last_at = _clock
	_feedback = ref
	_feedback_priority = priority
	_feedback_until = _clock + seconds if seconds > 0.0 else -1.0
