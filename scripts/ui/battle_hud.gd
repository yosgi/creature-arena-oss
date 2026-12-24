extends "res://scripts/ui/hud_layout.gd"

# Portrait battle HUD, drawn by one Control. It reads the simulation and never changes it; plays leave as
# card_play_requested. The arena area lets input through to the view below.
#
# Dragging a card (reachable with one thumb; see docs/ui_and_effects.md):
#   swap, partner   a bench creature in the target strip, or its dot on the YOU card
#   shield, evolve  the active creature in the target strip, the active unit itself, or the YOU card
#   signature       any point in the arena; the release point is the aim point
#   anywhere else   cancels, and the card flies back
# Targets come from sim.card_targets. A target that cannot be used stays visible with its reason.
# In 2v2 a shield may also go to a teammate's active unit; every other card is limited to the player's own team.
#
# Text is stored as key plus parameters and resolved while drawing, so a language change only needs a redraw.
# Sizes are checked in physical pixels: text wraps, then shrinks to MIN_FONT_PX, then gets an ellipsis.
#
# Slot 1 always holds the permanent swap card "<side>_swap": it is never hidden, dealt or recycled.
# The HUD plays no audio. It emits ui_sound: card_pick, card_drop, card_reject, card_return, ui_click.

const HudResult := preload("res://scripts/ui/hud_result.gd")
const HudCards := preload("res://scripts/ui/hud_cards.gd")
const HudStatusCards := preload("res://scripts/ui/hud_status_cards.gd")
const HudDrag := preload("res://scripts/ui/hud_drag.gd")
const HudEvents := preload("res://scripts/ui/hud_events.gd")

signal card_play_requested(card_id: String, target: Dictionary)
signal restart_requested()
signal next_opponent_requested()
signal team_ping_requested(kind: String)
signal exit_requested()
signal layout_changed(field_rect: Rect2)
signal settings_requested()

# Base canvas and band heights in logical pixels, multiplied by _scale.
const BASE_W := 720.0
const BASE_H := 1280.0
const TOP_H := 62.0          # panel and field strip
const TOP_H_2V2 := 62.0      # four-player details live in a drawer
const RES_ROW_Y := 38.0       # centre of the resource row, from the top of the bottom band
const GEAR_SIZE := 64.0       # at the right end of the resource row, within reach of the thumb
const SHAKE_SECONDS := 0.45
const FLYBACK_SECONDS := 0.22
const RECYCLE_SECONDS := 0.8
const PENDING_SECONDS := 1.5       # longest wait for the simulation or server to answer a play
const TIP_SECONDS := 2.6
const DRAG_THRESHOLD := 14.0       # base pixels; less than this is a tap
# A second press from another source, this soon and this close, is the same touch (see _accept_press).
const DEDUPE_MS := 350
const DEDUPE_DIST := 48.0

var _result: HudResult
var _cards: HudCards
var _status: HudStatusCards
var _drag_view: HudDrag
var _events: HudEvents

var _last_emitted_rect := Rect2(-1.0, -1.0, -1.0, -1.0)
# {top, top_sub, bottom, bottom_sub, caption}. The app passes the time left each frame; the battle waits meanwhile.
var _vs: Dictionary = {}
var _vs_left := 0.0
var _vs_total := 0.0
var _shown_balls := 0.0
var _shown_hp_unit: Dictionary = {"player": "", "opponent": ""}
var _banner := ""
var _last_press: Dictionary = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _last_release: Dictionary = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _ignored_kind := ""                 # press source being ignored as a duplicate, until it is released
var _last_team_ping_at := -100.0
var _tutorial_active := false
var _next_idle_hint_at := 9.0
var _idle_hint_until := -1.0
var _idle_hint_key := ""


func _init() -> void:
	_result = HudResult.new(self)
	_cards = HudCards.new(self)
	_status = HudStatusCards.new(self)
	_drag_view = HudDrag.new(self, _cards)
	_events = HudEvents.new(self, _result)


func _ready() -> void:
	_font = Loc.font()
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	# Anchors resolve against an empty rect under a Node2D parent, so follow the viewport size instead.
	var parent := get_parent()
	if parent is CanvasItem and not (parent is Control):
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		get_viewport().size_changed.connect(_fit_viewport)
		_fit_viewport()
	else:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_update_layout()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


# Text is resolved while drawing, so only a redraw is needed.
func _on_locale_changed(_code: String) -> void:
	_font = Loc.font()
	queue_redraw()


func _fit_viewport() -> void:
	var rect: Rect2 = get_viewport().get_visible_rect()
	position = rect.position
	size = rect.size


# --- Public API ---

func setup(battle_sim, p_viewer_side: String = "player") -> void:
	sim = battle_sim
	viewer_side = p_viewer_side if p_viewer_side != "" else "player"
	_overlay_visible = false
	_result_title = ""
	_final_report = {}
	_report_open = false
	_skip_award_animation = false
	_report_side = viewer_side
	_rematch_voted = false
	_feedback = {}
	_feedback_until = -1.0
	_feedback_priority = 0
	_feedback_last_ref = {}
	_feedback_last_at = -100.0
	_shake_start.clear()
	_pending.clear()
	_flyback.clear()
	_drawn_at.clear()
	_recycling.clear()
	_slot_cache.clear()
	_tip = {}
	_info_open = false
	_armed_card = {}
	_cancel_drag(false)
	_result_team = ""
	_next_idle_hint_at = _clock + 9.0
	_idle_hint_until = -1.0
	_idle_hint_key = ""
	_battle_stats = {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
	_stats_seen = false
	_avatar_cache.clear()
	_avatar_crop.clear()
	_status_strips.clear()
	_last_active_id = {}
	_alert_until = {}
	_shown_hp = {}
	_shown_hp_unit = {}
	_hit_flash_until = {}
	for side in _all_sides():
		_last_active_id[side] = str(_active_map().get(side, "")) if sim != null else ""
		_alert_until[side] = -1.0
		_shown_hp[side] = 1.0
		_shown_hp_unit[side] = ""
		_hit_flash_until[side] = -1.0
	_shown_energy = _energy()
	if sim != null and bool(sim.is_over):
		# Joined a finished battle after a reconnect: no arena ending, the panel is simply there.
		_show_result(str(sim.winner), str(_sim_get("end_reason", "")), float(sim.elapsed), str(_sim_get("winner_team", "")), false)
	_update_layout()
	if is_inside_tree():
		layout_changed.emit(_field_rect)
	queue_redraw()


# Balls and the progress of the next one.
func _energy() -> float:
	var st := _side_state(viewer_side)
	return float(st.get("pokeballs", 0)) + clampf(float(st.get("pokeball_progress", 0.0)), 0.0, 0.999)


# Used for coordinate conversion, unit positions and aim previews. HUD and ArenaView need the same parent and origin.
func set_arena_view(view) -> void:
	_arena_view = view
	if _arena_view != null and _field_rect.size.x > 0.0:
		_arena_view.set_field_rect(_field_rect)


func get_field_rect() -> Rect2:
	return _field_rect


# "solo": rematch and main menu. "duo": rematch vote and leave.
# Older callers pass ("REMATCH", "LEAVE" | "MENU"); LEAVE as the second argument means duo.
func set_result_actions(mode: String, exit_label: String = "") -> void:
	if mode in ["duo", "solo", "coop"]:
		_result_mode = mode
	else:
		_result_mode = "duo" if exit_label.to_upper() == "LEAVE" else "solo"
	_rematch_voted = false
	queue_redraw()


# The caller passes text that is already localised; "" clears the banner.
func set_status_banner(text: String) -> void:
	_banner = text
	queue_redraw()


# Hidden when info is empty or seconds <= 0. Later calls for the same battle only update the time left.
# Swallows all pointer input while visible, so no card can be played during the intro.
func set_vs_intro(info: Dictionary, seconds: float) -> void:
	if info.is_empty() or seconds <= 0.0:
		if _vs_left > 0.0:
			queue_redraw()
		_vs_left = 0.0
		return
	if _vs_left <= 0.0 or _vs != info:
		_vs_total = maxf(seconds, 0.01)
	_vs = info
	_vs_left = minf(seconds, _vs_total)
	queue_redraw()


func get_vs_intro_left() -> float:
	return _vs_left


func set_tutorial_steps(bits: int, enabled: bool = true) -> void:
	_tutorial_steps = clampi(bits, 0, 7)
	_tutorial_active = enabled
	queue_redraw()


func show_team_ping(kind: String) -> void:
	if kind in ["focus", "shield"]:
		_feed("battle.ping.received." + kind, {}, TeamView.MATE, 2.5, 2, true)
		queue_redraw()


func show_team_ping_sent(kind: String) -> void:
	if kind in ["focus", "shield"]:
		_feed("battle.ping.sent." + kind, {}, TeamView.MATE, 1.8, 1)
		queue_redraw()


# mate = a teammate supported me; otherwise this is feedback on the supporter's own action.
func show_support_feedback(key: String, params: Dictionary, mate: bool) -> void:
	_feed(key, params, TeamView.MATE if mate else GOLD, 2.5, 2, true)
	queue_redraw()


func show_reconnect_summary(info: Dictionary) -> void:
	var seconds := maxi(0, int(info.get("seconds", 0)))
	var clock_text := "%02d:%02d" % [seconds / 60, seconds % 60]
	if int(info.get("our_loss", -1)) >= 0:
		_feed("battle.reconnect.changes", {"time": clock_text, "ours": int(info.get("our_loss", 0)), "theirs": int(info.get("their_loss", 0))}, GOLD, 4.0, 2, true)
	else:
		_feed("battle.reconnect.current", {"time": clock_text}, GOLD, 4.0, 2, true)
	queue_redraw()


# Used by taps on the overlay.
func skip_result_intro() -> void:
	if _overlay_visible:
		_result_at = minf(_result_at, _clock - RESULT_INTRO)
		_skip_award_animation = true
		queue_redraw()


# The support panel of a deciding battle starts here and leaves the resource row and settings button visible.
func get_bottom_free_top() -> float:
	return get_hand_area().position.y + CARDS_TOP * _scale


func get_ticker_hint() -> String:
	if is_dragging():
		return str(_drag_hint()[0])
	var guide := _tutorial_card()
	if not guide.is_empty():
		return Loc.t("battle.tutorial." + str(guide["kind"]))
	if _clock < _idle_hint_until:
		return Loc.t(_idle_hint_key)
	return ""


# Expects settled events only; the HUD never predicts a result.
func handle_event(ev: Dictionary) -> void:
	_events.handle_event(ev)


# --- Layout ---

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_update_layout()
		queue_redraw()


func _update_layout() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	_scale = minf(w / BASE_W, h / BASE_H)
	var s: float = _scale
	var top: float = (TOP_H_2V2 if _team_mode() else TOP_H) * s + BattleTicker.height_for(size)
	var bottom: float = h if _wide() else get_hand_area().position.y
	_field_rect = Rect2(0.0, top, _main_w(), maxf(0.0, bottom - top))
	if _field_rect != _last_emitted_rect:
		_last_emitted_rect = _field_rect
		if _arena_view != null:
			_arena_view.set_field_rect(_field_rect)
		layout_changed.emit(_field_rect)


# Includes canvas stretching and parent scaling.
func _update_phys() -> void:
	if not is_inside_tree():
		_phys = 1.0
		return
	var xf: Transform2D = get_viewport().get_final_transform() * get_global_transform_with_canvas()
	_phys = maxf(0.05, xf.get_scale().x)


# False over the arena, so presses reach the view below. A drag in progress still arrives through GUI focus.
func _has_point(point: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return false
	if _overlay_visible:
		return true
	if (_team_mode() and (_info_toggle_rect().has_point(point) or (_info_open and _info_panel_rect().has_point(point)))) or not _armed_card.is_empty():
		return true
	return not _field_rect.has_point(point)


# --- Input ---

func _gui_input(event: InputEvent) -> void:
	if _vs_left > 0.0:
		if is_inside_tree():
			accept_event()
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.canceled:
			# Interrupted by a system gesture or a call: cancel the drag instead of playing the card.
			_cancel_drag()
		elif touch.pressed:
			_on_pointer_down("touch", touch.index, touch.position)
		else:
			_on_pointer_up("touch", touch.index, touch.position)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_on_pointer_move("touch", drag.index, drag.position)
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		if mouse.pressed:
			_on_pointer_down("mouse", 0, mouse.position)
		else:
			_on_pointer_up("mouse", 0, mouse.position)
	elif event is InputEventMouseMotion:
		_on_pointer_move("mouse", 0, (event as InputEventMouseMotion).position)
	else:
		return
	if is_inside_tree():
		accept_event()


# With emulate_mouse_from_touch one touch produces both touch and mouse events, in an order that depends on the platform;
# browsers may also add mouse events after touchend. Only one source is followed at a time. A press from the other source
# within DEDUPE_MS and DEDUPE_DIST of the last press or release is its shadow, and is ignored with everything after it.
func _accept_press(kind: String, pos: Vector2) -> bool:
	var now: int = Time.get_ticks_msec()
	var dist: float = DEDUPE_DIST * maxf(_scale, 0.25)
	for rec: Dictionary in [_last_press, _last_release]:
		if str(rec["kind"]) != "" and str(rec["kind"]) != kind and now - int(rec["ms"]) <= DEDUPE_MS \
				and pos.distance_to(rec["pos"]) <= dist:
			return false
	return true


func _on_pointer_down(kind: String, index: int, pos: Vector2) -> void:
	if not _press.is_empty():
		if str(_press["kind"]) != kind:
			_ignored_kind = kind   # following the other source, so ignore this whole press
		return
	if not _accept_press(kind, pos):
		_ignored_kind = kind
		return
	_ignored_kind = ""
	_last_press = {"kind": kind, "ms": Time.get_ticks_msec(), "pos": pos}
	# The settings button works at any time, also over the result overlay.
	if not (_overlay_visible and (_report_open or not get_result_awards().is_empty())) and get_settings_button_rect().grow(6.0 * _scale).has_point(pos):
		_button_press_until["gear"] = _clock + 0.14
		ui_sound.emit("ui_click")
		settings_requested.emit()
		queue_redraw()
		return
	if _overlay_visible:
		# Until the panel is in place a tap only skips the intro, so nobody hits a result button by accident.
		if get_result_intro_progress() < 1.0:
			skip_result_intro()
			return
		_press_result_button(pos)
		return
	if _team_mode() and _info_toggle_rect().has_point(pos):
		_info_open = not _info_open
		ui_sound.emit("ui_click")
		queue_redraw()
		return
	if _team_mode() and _info_open:
		for ping_kind in _team_ping_rects():
			if (_team_ping_rects()[ping_kind] as Rect2).has_point(pos):
				if _clock - _last_team_ping_at >= 4.0:
					_last_team_ping_at = _clock
					team_ping_requested.emit(str(ping_kind))
					ui_sound.emit("ui_click")
				queue_redraw()
				return
	if not _armed_card.is_empty() and not _card_rect_at(pos):
		var armed := _armed_card
		_armed_card = {}
		_clear_preview()
		var picked := _drag_view.drop_target(armed, pos)
		if bool(picked.get("legal", false)):
			_request_card(armed, picked["target"], pos)
		else:
			ui_sound.emit("card_return")
		queue_redraw()
		return
	_tip = {}
	for e in _card_slots():
		var d: Dictionary = e
		var rect: Rect2 = d["rect"]
		if rect.has_point(pos):
			_press = {"kind": kind, "index": index, "card": d["card"], "start": pos, "pos": pos, "dragging": false, "slot": rect, "mini": bool(d.get("mini", false))}
			queue_redraw()
			return
	# Empty ultimate slot: a tap explains how it charges.
	if signature_slot_unlocked() and get_signature_slot_rect().has_point(pos):
		ui_sound.emit("ui_click")
		_show_charge_tip()


func _on_pointer_move(kind: String, index: int, pos: Vector2) -> void:
	if _press.is_empty() or str(_press["kind"]) != kind or int(_press["index"]) != index:
		return
	_press["pos"] = pos
	if not bool(_press["dragging"]) and pos.distance_to(_press["start"]) > DRAG_THRESHOLD * _scale:
		if bool(_press["mini"]):
			return   # ultimates of benched creatures cannot be dragged
		_press["dragging"] = true
		ui_sound.emit("card_pick")
	if bool(_press["dragging"]):
		_hover_target = _drag_view.drop_target(_press["card"], pos)
		_drag_view.update_preview()
	queue_redraw()


func _on_pointer_up(kind: String, index: int, pos: Vector2) -> void:
	if kind == _ignored_kind and (_press.is_empty() or str(_press["kind"]) != kind):
		_ignored_kind = ""
		return
	if _press.is_empty() or str(_press["kind"]) != kind or int(_press["index"]) != index:
		return
	_last_release = {"kind": kind, "ms": Time.get_ticks_msec(), "pos": pos}
	var card: Dictionary = _press["card"]
	var cid: String = str(card["card_id"])
	if bool(_press["dragging"]):
		var drop := _drag_view.drop_target(card, pos)
		_press = {}
		_clear_preview()
		if bool(drop.get("legal", false)):
			_request_card(card, drop["target"], pos)
		else:
			_flyback[cid] = {"from": pos, "t0": _clock}
			var blocked: String = str(drop.get("blocked_reason", ""))
			if blocked != "":
				# Dropped on an unusable target: shake and show the reason.
				_shake_start[cid] = _clock
				_feed("battle.hint.blocked", {"reason": drop.get("blocked_ref", _short_ref(blocked))}, RED, FEEDBACK_SECONDS, 2, true)
				ui_sound.emit("card_reject")
			else:
				ui_sound.emit("card_return")
	else:
		_press = {}
		ui_sound.emit("ui_click")
		if str(card.get("kind", "")) == "evolve" or (str(card.get("kind", "")) == "shield" and not _team_mode()):
			var target_id := _active_id(viewer_side)
			if target_id != "" and bool(_can_play(card, {"unit_id": target_id}).get("ok", false)):
				_request_card(card, {"unit_id": target_id}, pos)
			else:
				_show_card_tip(card)
		else:
			_armed_card = {} if str(_armed_card.get("card_id", "")) == cid else card
			_drag_view.update_armed_preview()
			if _armed_card.is_empty():
				_show_card_tip(card)
	queue_redraw()


func _request_card(card: Dictionary, target: Dictionary, pos: Vector2) -> void:
	var cid: String = str(card["card_id"])
	_pending[cid] = {"until": _clock + PENDING_SECONDS, "pos": pos}
	_armed_card = {}
	_clear_preview()
	_idle_hint_until = -1.0
	_next_idle_hint_at = _clock + 12.0
	ui_sound.emit("card_drop")
	card_play_requested.emit(cid, target)
	if str(card.get("kind", "")) != "signature":
		_flyback.erase(cid)


func _card_rect_at(pos: Vector2) -> bool:
	for slot in _card_slots():
		if (slot["rect"] as Rect2).has_point(pos):
			return true
	return false


func _show_card_tip(card: Dictionary) -> void:
	var cost := _cost_of(card)
	var title := BattleText.loc_ref("battle.tip.title", {"name": _card_title_ref(card), "cost": cost})
	var body: Dictionary = {}
	match str(card["kind"]):
		"swap":
			if _is_fixed_swap(card):
				body = BattleText.loc_ref("battle.tip.swap_fixed", {"cost": cost, "names": _target_names_ref(card)})
			else:
				body = BattleText.loc_ref("battle.tip.swap", {"names": _target_names_ref(card)})
		"shield":
			var def: Dictionary = _cfg_section("cards").get("shield", {})
			body = BattleText.loc_ref("battle.tip.shield", {"pct": roundi(float(def.get("damage_reduction", 0.4)) * 100.0), "seconds": roundi(float(def.get("duration", 2.0)))})
		"partner":
			var pdef: Dictionary = _cfg_section("cards").get("partner", {})
			# A partner is weaker than an active unit, so the tip lists its limits.
			body = BattleText.loc_ref("battle.tip.partner", {"seconds": roundi(float(pdef.get("duration", 5.0))), "cooldown": roundi(float(pdef.get("recall_cooldown", 18.0))),
				"atk": roundi(float(pdef.get("attack_mult", 0.8)) * 100.0), "names": _target_names_ref(card)})
		"evolve":
			var u = _display_unit(viewer_side)
			var st := _unit_stage(u)
			if st.x >= st.y:
				body = BattleText.loc_ref("battle.tip.evolve_max", {"name": _unit_ref(str(u.id) if u != null else "")})
			else:
				body = BattleText.loc_ref("battle.tip.evolve", {"from": _unit_ref(str(u.id) if u != null else ""), "to": BattleText.next_form_ref(u, _cfg()), "stage": st.x + 1, "max": st.y})
		"signature":
			var m := _move_def(str(card.get("move_id", "")))
			var shape := "battle.tip.shape_line" if str(m.get("shape", "")) == "line" else "battle.tip.shape_circle"
			var params := {"name": _unit_ref(str(card.get("unit_id", ""))), "shape": BattleText.loc_ref(shape), "range": roundi(float(m.get("range", 0))), "windup": "%.1f" % float(m.get("windup", 1.0))}
			if _auto_unlocked(str(card.get("unit_id", ""))):
				params["auto"] = BattleText.loc_ref("battle.tip.auto_note", {"seconds": "%.0f" % _auto_window()})
			else:
				params["auto"] = ""
			body = BattleText.loc_ref("battle.tip.signature", params)
	var info := _card_info(card)
	if not bool(info["ok"]) and str(info["reason"]) != "":
		body = BattleText.loc_ref("battle.tip.with_reason", {"reason": info["short_ref"], "body": body})
	_tip = {"title": title, "body": body, "until": _clock + TIP_SECONDS, "rect": get_card_rect(str(card["card_id"]))}


func _show_charge_tip() -> void:
	var u = _display_unit(viewer_side)
	if u == null:
		return
	var stage := _unit_stage(u)
	var locked := stage.x < stage.y
	var move_id := _charging_signature_move(u, stage)
	var charge := _unit_charge(u)
	_tip = {"title": BattleText.loc_ref("battle.tip.charge_title", {"name": _unit_ref(str(u.id)), "move": _move_ref(move_id)}),
		"body": BattleText.loc_ref("battle.tip.charge_locked" if locked else "battle.tip.charge", {"pct": roundi(charge * 100.0)}),
		"until": _clock + TIP_SECONDS, "rect": get_signature_slot_rect()}


func _press_result_button(pos: Vector2) -> void:
	if get_result_details_rect().has_point(pos):
		_report_open = not _report_open
		ui_sound.emit("ui_click")
		queue_redraw()
		return
	if _report_open:
		for side in _report_seat_rects():
			if (_report_seat_rects()[side] as Rect2).has_point(pos):
				_report_side = str(side)
				ui_sound.emit("ui_click")
				queue_redraw()
				return
	var rects := _result_button_rects()
	if (rects["rematch"] as Rect2).has_point(pos):
		_button_press_until["rematch"] = _clock + 0.14
		if _result_mode == "coop":
			ui_sound.emit("ui_click")
			next_opponent_requested.emit()
			queue_redraw()
			return
		if _result_mode == "duo":
			if _rematch_voted:
				return
			_rematch_voted = true
		ui_sound.emit("ui_click")
		restart_requested.emit()
	elif (rects["exit"] as Rect2).has_point(pos):
		_button_press_until["exit"] = _clock + 0.14
		ui_sound.emit("ui_click")
		exit_requested.emit()
	queue_redraw()


# --- Per frame ---

func _process(delta: float) -> void:
	_begin_frame_cache()
	_process_frame(delta)
	_end_frame_cache()


# One frame asks for the hand and the card targets many times, and each request builds temporary arrays in the core.
# Cache them only while _process or _draw runs, when the core cannot change. Input and direct queries read live values.
func _begin_frame_cache() -> void:
	_frame_cache.clear()
	_frame_cache_on = true


func _end_frame_cache() -> void:
	_frame_cache_on = false
	_frame_cache.clear()


func _process_frame(delta: float) -> void:
	_clock += delta
	if _vs_left > 0.0:
		queue_redraw()
	if _clock >= _next_idle_hint_at and not _overlay_visible and _feedback_until < _clock:
		_idle_hint_key = ""
		var state := _side_state(viewer_side)
		if int(state.get("pokeballs", 0)) >= 4:
			_idle_hint_key = "battle.hint.balls_ready"
		else:
			var active = _display_unit(viewer_side)
			if active != null:
				var stage := _unit_stage(active)
				if stage.x == stage.y and _unit_charge(active) >= 0.8:
					_idle_hint_key = "battle.hint.ultimate_soon"
		_idle_hint_until = _clock + 2.8 if _idle_hint_key != "" else -1.0
		_next_idle_hint_at = _clock + 14.0
	if not _armed_card.is_empty() and get_card_rect(str(_armed_card.get("card_id", ""))).size == Vector2.ZERO:
		_armed_card = {}
	if _feedback_until > 0.0 and _clock >= _feedback_until:
		_feedback = {}
		_feedback_until = -1.0
		_feedback_priority = 0
	if not _tip.is_empty() and _clock >= float(_tip["until"]):
		_tip = {}
	if sim != null:
		_shown_energy = minf(_energy(), _shown_energy + 1.6 * delta)
		for side in _all_sides():
			_update_shown_hp(str(side), delta)
		_expire_card_anims()
		if _overlay_visible and not _press.is_empty():
			_cancel_drag(false)
		# The caster moves during a drag, so keep the preview up to date.
		if is_dragging():
			_hover_target = _drag_view.drop_target(_press["card"], _press["pos"])
			_drag_view.update_preview()
	queue_redraw()


func _expire_card_anims() -> void:
	var in_hand: Dictionary = {}
	for e in _card_slots():
		var d: Dictionary = e
		var cid: String = str((d["card"] as Dictionary)["card_id"])
		in_hand[cid] = true
		_slot_cache[cid] = {"card": d["card"], "rect": d["rect"], "sig": bool(d["sig"]), "mini": bool(d["mini"])}
	for cid in _slot_cache.keys():
		if not in_hand.has(cid):
			_slot_cache.erase(cid)
	for cid in _pending.keys():
		var p: Dictionary = _pending[cid]
		if not in_hand.has(cid):
			_pending.erase(cid)
		elif _clock >= float(p["until"]):
			_pending.erase(cid)
			if not cid.begins_with("%s_" % viewer_side):
				_flyback[cid] = {"from": p["pos"], "t0": _clock}
	for cid in _flyback.keys():
		if _clock - float((_flyback[cid] as Dictionary)["t0"]) > FLYBACK_SECONDS or not in_hand.has(cid):
			_flyback.erase(cid)
	for cid in _shake_start.keys():
		if _clock - float(_shake_start[cid]) > SHAKE_SECONDS:
			_shake_start.erase(cid)
	for cid in _drawn_at.keys():
		if _clock - float(_drawn_at[cid]) > 0.4:
			_drawn_at.erase(cid)
	for cid in _recycling.keys():
		if _clock - float((_recycling[cid] as Dictionary)["t0"]) > RECYCLE_SECONDS:
			_recycling.erase(cid)


func _update_shown_hp(side: String, delta: float) -> void:
	var unit = _display_unit(side)
	if unit == null:
		return
	var uid: String = str(unit.id)
	var ratio: float = float(unit.hp) / float(maxi(1, int(unit.max_hp)))
	if uid != str(_shown_hp_unit.get(side, "")):
		_shown_hp_unit[side] = uid
		_shown_hp[side] = ratio
		return
	var cur: float = float(_shown_hp.get(side, ratio))
	_shown_hp[side] = move_toward(cur, ratio, 1.2 * delta)


func _feedback_ref() -> Dictionary:
	if _feedback.is_empty():
		return BattleText.loc_ref("battle.feed.default")
	return _feedback


func _tutorial_card() -> Dictionary:
	if not _tutorial_active or _tutorial_steps == 7 or _overlay_visible:
		return {}
	for kind in ["shield", "evolve", "signature"]:
		var bit: int = {"shield": 1, "evolve": 2, "signature": 4}[kind]
		if (_tutorial_steps & bit) != 0:
			continue
		for slot in _card_slots():
			var card: Dictionary = slot["card"]
			if str(card.get("kind", "")) != kind or bool(slot.get("mini", false)):
				continue
			var active = _display_unit(viewer_side)
			if active == null:
				continue
			var target: Dictionary = {"unit_id": _active_id(viewer_side)} if kind != "signature" else {"point": _vec(active.position)}
			if bool(_can_play(card, target).get("ok", false)):
				return {"kind": kind, "rect": slot["rect"]}
	return {}


# --- Drawing ---

func _draw() -> void:
	_begin_frame_cache()
	_draw_frame()
	_end_frame_cache()


func _draw_frame() -> void:
	if _font == null:
		_font = Loc.font()
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	_update_phys()
	_role_badges = []
	_status.draw_top(_main_w())
	if _team_mode():
		_status.draw_info_drawer()
	if _banner != "":
		_draw_banner(_main_w())
	_draw_hand()
	if not _armed_card.is_empty() and not is_dragging():
		var armed_rect := get_card_rect(str(_armed_card.get("card_id", "")))
		if armed_rect.size != Vector2.ZERO:
			draw_rect(armed_rect.grow(3.0 * _scale), KIND_COLORS.get(str(_armed_card.get("kind", "")), GOLD), false, 4.0 * _scale)
		for chip in _strip_chips(_armed_card):
			_drag_view.draw_chip(chip, str(_armed_card.get("kind", "")), false)
	if is_dragging():
		_drag_view.draw_drag_layer()
	if not _tip.is_empty():
		_draw_tip(w)
	if _overlay_visible:
		_result.draw_overlay(w, h)
	if _vs_left > 0.0:
		_draw_vs_intro(w, h)
		return
	if not (_overlay_visible and (_report_open or not get_result_awards().is_empty())):
		_draw_gear()


func _draw_banner(w: float) -> void:
	var s: float = _scale
	var r := Rect2(PAD * s, _field_rect.position.y + 8.0 * s, w - PAD * s * 2.0, 36.0 * s)
	draw_rect(r, Color(0.12, 0.09, 0.02, 0.92))
	draw_rect(r, GOLD, false, 2.0 * s)
	_text(_banner, Vector2(r.get_center().x, r.position.y + 25.0 * s), 21.0 * s, GOLD, 1, r.size.x - 16.0 * s)


func _draw_hand() -> void:
	var s: float = _scale
	var pad: float = PAD * s
	var area := get_hand_area()
	var y0: float = area.position.y
	draw_rect(area, PANEL)
	draw_line(area.position, Vector2(area.position.x, area.end.y) if _wide() else Vector2(area.end.x, y0), PANEL_EDGE, 3.0 * s)

	# Resource row: balls (the next one fills from the bottom), draw progress, hand count and settings.
	var st := _side_state(viewer_side)
	var balls: int = int(st.get("pokeballs", 0))
	var bmax: int = maxi(1, int((_cfg_section("resources").get("pokeballs", {}) as Dictionary).get("max", 5)))
	var cy: float = y0 + RES_ROW_Y * s
	var r: float = 17.0 * s
	var flash: bool = _clock < _ball_flash_until
	for i in bmax:
		var c := Vector2(area.position.x + pad + r + float(i) * 40.0 * s, cy)
		_draw_ball_charge(c, r, clampf(_shown_energy - float(i), 0.0, 1.0), 1.0, flash and i == balls - 1)
	var bx: float = area.position.x + pad + float(bmax) * 40.0 * s
	_text("%d/%d" % [balls, bmax], Vector2(bx, cy + 9.0 * s), 24.0 * s, GOLD, 0, 60.0 * s)
	var gear := get_settings_button_rect()
	var terrain_id: String = str(_sim_get("terrain", "neutral"))
	var terrain_label := BattleText.t("battle.hud.field", {"field": BattleText.terrain_ref(terrain_id, _cfg())})
	if _wide():
		_text(terrain_label, Vector2(area.position.x + pad, cy + 50.0 * s), 20.0 * s, _terrain_color(terrain_id), 0, area.size.x - pad * 2.0)
	else:
		_text(terrain_label, Vector2(gear.position.x - 12.0 * s, cy + 8.0 * s), 20.0 * s, _terrain_color(terrain_id), 2, maxf(20.0 * s, gear.position.x - bx - 90.0 * s))

	var guide := _tutorial_card() if _clock >= _feedback_until else {}
	var slots := _card_slots()
	var used: Dictionary = {}
	for e in slots:
		var d: Dictionary = e
		if not bool(d["sig"]):
			used[(d["rect"] as Rect2).position.x] = true
	for i in 4:
		var rr := get_hand_slot_rect(i)
		if not used.has(rr.position.x):
			_cards.draw_empty_slot(rr, false, 0.0)
	var has_sig := false
	for e in slots:
		var d: Dictionary = e
		if bool(d["sig"]) and not bool(d["mini"]):
			has_sig = true
	if not has_sig and signature_slot_unlocked():
		_cards.draw_signature_charging(get_signature_slot_rect())
	for e in slots:
		var d: Dictionary = e
		var card: Dictionary = d["card"]
		var cid: String = str(card["card_id"])
		var fixed: bool = str(card.get("kind", "")) != "signature"
		if _pending.has(cid) and not fixed:
			continue
		if is_dragging() and str((_press["card"] as Dictionary)["card_id"]) == cid:
			_cards.draw_slot_hole(d["rect"])
			continue
		var rect: Rect2 = d["rect"]
		var fb: Dictionary = _flyback.get(cid, {})
		if not fb.is_empty():
			var k: float = clampf((_clock - float(fb["t0"])) / FLYBACK_SECONDS, 0.0, 1.0)
			var e2: float = 1.0 - (1.0 - k) * (1.0 - k)
			var from: Vector2 = fb["from"]
			rect.position = from.lerp(rect.get_center(), e2) - rect.size * 0.5
		if _drawn_at.has(cid):
			var kk: float = clampf((_clock - float(_drawn_at[cid])) / 0.25, 0.0, 1.0)
			rect = rect.grow(-(1.0 - kk) * rect.size.x * 0.2)
		if _shake_start.has(cid):
			var t: float = _clock - float(_shake_start[cid])
			rect.position.x += sin(t * 55.0) * 10.0 * s * maxf(0.0, 1.0 - t / SHAKE_SECONDS)
		if bool(d["mini"]):
			_cards.draw_mini_card(rect, card)
		elif bool(d["sig"]):
			var u = _display_unit(viewer_side)
			if u != null and _unit_charge(u) < 1.0:
				_cards.draw_signature_charging(rect)
			else:
				_cards.draw_signature_card(rect, card, 1.0)
		else:
			# The permanent swap card only dims while its play is pending.
			_cards.draw_card(rect, card, 0.6 if (fixed and _pending.has(cid)) else 1.0)
		if not guide.is_empty() and str(guide.get("kind", "")) == str(card.get("kind", "")):
			draw_rect(rect.grow(3.0 * s), Color(GOLD, 0.75 + 0.25 * sin(_clock * 4.0)), false, 4.0 * s)
	# Recycled cards shrink, turn grey and float away.
	for cid in _recycling:
		var rc: Dictionary = _recycling[cid]
		var k3: float = clampf((_clock - float(rc["t0"])) / RECYCLE_SECONDS, 0.0, 1.0)
		var r0: Rect2 = rc["rect"]
		var sz: Vector2 = r0.size * (1.0 - 0.5 * k3)
		var ctr: Vector2 = r0.get_center() + Vector2(0.0, -40.0 * s * k3)
		var rr2 := Rect2(ctr - sz * 0.5, sz)
		var a3: float = 1.0 - k3 * k3
		draw_rect(rr2, Color(CARD_DARK, a3))
		draw_rect(rr2, Color(DIM, a3), false, 3.0 * s)
		var cc: Vector2 = rr2.get_center()
		var arm: float = minf(sz.x, sz.y) * 0.25
		draw_arc(cc, arm, 0.0, TAU * 0.8, 20, Color(ORANGE, a3), 4.0 * s, true)
		draw_colored_polygon(PackedVector2Array([cc + Vector2(arm, -arm * 0.1), cc + Vector2(arm + 7.0 * s, -arm * 0.1 - 9.0 * s), cc + Vector2(arm - 8.0 * s, -arm * 0.1 - 6.0 * s)]), Color(ORANGE, a3))


func _draw_gear() -> void:
	var s: float = _scale
	var r := get_settings_button_rect()
	if _clock < float(_button_press_until.get("gear", -1.0)):
		r = r.grow(-3.0 * s)
	var c := r.get_center()
	var rad: float = r.size.x * 0.5
	draw_circle(c, rad, BUTTON_BG)
	draw_arc(c, rad, 0.0, TAU, 28, PANEL_EDGE, 2.0 * s, true)
	# Gear with eight teeth and a hole.
	var outer: float = rad * 0.62
	var inner: float = rad * 0.46
	var pts := PackedVector2Array()
	for k in 16:
		var ang := TAU * float(k) / 16.0
		var rr: float = outer if k % 2 == 0 else inner
		pts.append(c + Vector2(cos(ang - 0.12), sin(ang - 0.12)) * rr)
		pts.append(c + Vector2(cos(ang + 0.12), sin(ang + 0.12)) * rr)
	draw_colored_polygon(pts, MUTED)
	draw_circle(c, rad * 0.2, BUTTON_BG)


func _draw_tip(w: float) -> void:
	var s: float = _scale
	var anchor: Rect2 = _tip["rect"]
	var tw: float = minf(w - PAD * s * 2.0, 600.0 * s)
	var th: float = 104.0 * s
	var x: float = clampf(anchor.get_center().x - tw * 0.5, PAD * s, w - PAD * s - tw)
	var y: float = get_hand_area().position.y - th - 12.0 * s
	if _wide():
		x = _main_w() - tw - 12.0 * s
		y = clampf(anchor.get_center().y - th * 0.5, PAD * s, size.y - PAD * s - th)
	var r := Rect2(x, y, tw, th)
	draw_rect(r, Color(0.05, 0.08, 0.11, 0.95))
	draw_rect(r, GOLD, false, 2.0 * s)
	_text(BattleText.resolve(_tip["title"]), Vector2(r.position.x + 14.0 * s, r.position.y + 30.0 * s), 23.0 * s, GOLD, 0, tw - 28.0 * s)
	_text_box(BattleText.resolve(_tip["body"]), r.position.x + 14.0 * s, r.position.y + 42.0 * s, 56.0 * s, 20.0 * s, WHITE, tw - 28.0 * s, 0)


# [text, colour] for the feedback line while dragging.
func _drag_hint() -> Array:
	var card: Dictionary = _press["card"]
	var kind: String = str(card["kind"])
	var where: String = str(_hover_target.get("where", "none"))
	if where == "hand":
		return [Loc.t("battle.hint.cancel"), MUTED]
	if bool(_hover_target.get("legal", false)):
		var target: Dictionary = _hover_target.get("target", {})
		var check := _can_play(card, target)
		var tref: Dictionary = {}
		if kind == "signature":
			tref = BattleText.loc_ref("battle.hint.sig_release", {"name": _unit_ref(str(card.get("unit_id", ""))), "move": _move_ref(str(card.get("move_id", "")))})
		elif target.has("unit_id"):
			tref = _target_text_ref(card, str(target["unit_id"]))
		if not bool(check.get("ok", false)):
			if kind == "signature":
				tref = BattleText.loc_ref("battle.fx.aim_signature", {"name": _unit_ref(str(card.get("unit_id", ""))), "move": _move_ref(str(card.get("move_id", "")))})
			if not tref.is_empty():
				return [BattleText.t("battle.hint.target_try", {"target": tref, "reason": _short_ref(str(check.get("reason", "")))}), ORANGE]
			return [BattleText.t("battle.hint.try_anyway", {"reason": _short_ref(str(check.get("reason", "")))}), ORANGE]
		if tref.is_empty():
			return [Loc.t("battle.hint.play"), GREEN]
		return [BattleText.resolve(tref), GREEN]
	if str(_hover_target.get("blocked_reason", "")) != "":
		return [BattleText.t("battle.hint.blocked", {"reason": _hover_target.get("blocked_ref", {})}), RED]
	if kind == "signature":
		return [BattleText.t("battle.hint.sig_aim", {"name": _unit_ref(str(card.get("unit_id", ""))), "move": _move_ref(str(card.get("move_id", "")))}), GOLD]
	if (kind == "swap" or kind == "partner") and _strip_chips(card).is_empty():
		return [BattleText.t("battle.hint.blocked", {"reason": BattleText.loc_ref("battle.chip.none_swap" if kind == "swap" else "battle.chip.none_partner")}), RED]
	match kind:
		"swap":
			return [Loc.t("battle.hint.swap"), KIND_COLORS["swap"]]
		"shield":
			return [Loc.t("battle.hint.shield"), KIND_COLORS["shield"]]
		"partner":
			return [Loc.t("battle.hint.partner"), KIND_COLORS["partner"]]
		"evolve":
			return [Loc.t("battle.hint.evolve"), KIND_COLORS["evolve"]]
	return [Loc.t("battle.hint.aim"), GOLD]


# The rival's banner slides in from the right at the top, the player's from the left at the bottom, matching the arena.
# Everything fades out over the last 0.3 s.
func _draw_vs_intro(w: float, h: float) -> void:
	var shown := _vs_total - _vs_left
	var fade := clampf(_vs_left / 0.3, 0.0, 1.0)
	var slide := 1.0 - pow(1.0 - clampf(shown / 0.35, 0.0, 1.0), 3.0)
	draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.03, 0.05, 0.62 * fade))
	var s := _scale
	var band_h := minf(h * 0.2, 150.0 * s)
	var cy := h * 0.5
	var gap := maxf(46.0 * s, band_h * 0.42)
	var top := Rect2(lerpf(w, 0.0, slide), cy - gap - band_h, w, band_h)
	var bottom := Rect2(lerpf(-w, 0.0, slide), cy + gap, w, band_h)
	_draw_vs_band(top, str(_vs.get("top", "")), str(_vs.get("top_sub", "")), _rival_side(), TeamView.ENEMY, fade)
	_draw_vs_band(bottom, str(_vs.get("bottom", "")), str(_vs.get("bottom_sub", "")), viewer_side, TeamView.SELF, fade)
	var pop := clampf((shown - 0.25) / 0.2, 0.0, 1.0)
	if pop > 0.0:
		var vs_px := 64.0 * s * (1.0 + 0.35 * (1.0 - pop))
		_text_outlined("VS", Vector2(w * 0.5, cy + vs_px * 0.35), vs_px, Color(GOLD, pop * fade), w)
	var caption := str(_vs.get("caption", ""))
	if caption != "":
		_text(caption, Vector2(w * 0.5, top.position.y - 14.0 * s), 18.0 * s, Color(MUTED, fade), 1, w - 32.0 * s)


func _draw_vs_band(r: Rect2, title: String, sub: String, side: String, accent: Color, alpha: float) -> void:
	var s := _scale
	draw_rect(r, Color(0.06, 0.08, 0.11, 0.88 * alpha))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 3.0 * s)), Color(accent, alpha))
	draw_rect(Rect2(r.position + Vector2(0, r.size.y - 3.0 * s), Vector2(r.size.x, 3.0 * s)), Color(accent, alpha))
	var pad := 16.0 * s
	var ids: Array = _team_ids(side)
	var units := _units()
	var av_r := minf(r.size.y * 0.3, 30.0 * s)
	var name_w := r.size.x - pad * 2.0 - av_r * 2.3 * float(maxi(1, ids.size()))
	var title_px := minf(30.0 * s, r.size.y * 0.3)
	var sub_px := title_px * 0.55
	var base := r.position.y + r.size.y * 0.5 + (title_px * 0.35 if sub == "" else -sub_px * 0.2)
	_text(title, Vector2(r.position.x + pad, base), title_px, Color(accent.lerp(WHITE, 0.35), alpha), 0, name_w)
	if sub != "":
		_text(sub, Vector2(r.position.x + pad, base + sub_px * 1.5), sub_px, Color(MUTED, alpha), 0, name_w)
	var x := r.end.x - pad - av_r
	for i in range(ids.size() - 1, -1, -1):
		var u = units.get(str(ids[i]))
		if u == null:
			continue
		_draw_avatar(Vector2(x, r.position.y + r.size.y * 0.5), av_r, str(_ug(u, "creature_id", "")), int(_ug(u, "evolution_stage", 1)), Color(accent, alpha), false, alpha)
		x -= av_r * 2.3


# --- Read-only access for tests and demos ---

func get_feedback_text() -> String:
	return BattleText.resolve(_feedback_ref())


func is_overlay_visible() -> bool:
	return _overlay_visible


func get_result_button_rect(id: String) -> Rect2:
	var rects := _result_button_rects()
	return rects.get(id, Rect2())


func get_result_button_label(id: String) -> String:
	return _result_button_label(id)


# (-1, -1) when the unit has no dot.
func get_team_dot_center(unit_id: String) -> Vector2:
	var cards := _player_cards()
	for side in cards:
		for e in _team_dot_centers(str(side), cards[side]):
			if str((e as Dictionary)["unit_id"]) == unit_id:
				return (e as Dictionary)["center"]
	return Vector2(-1, -1)


func get_settings_button_rect() -> Rect2:
	var s: float = _scale
	var gs: float = GEAR_SIZE * s
	return Rect2(size.x - PAD * s - gs, get_hand_area().position.y + RES_ROW_Y * s - gs * 0.5, gs, gs)


# Empty rect when the card is not in the hand.
func get_card_rect(card_id: String) -> Rect2:
	for e in _card_slots():
		var d: Dictionary = e
		if str((d["card"] as Dictionary)["card_id"]) == card_id:
			return d["rect"]
	return Rect2()


# Target strip for a card kind: [{unit_id, rect, legal, reason, label}]
func get_drop_chips(kind: String) -> Array:
	var card: Dictionary = {}
	for c in _hand():
		if str((c as Dictionary)["kind"]) == kind:
			card = c
			break
	if card.is_empty():
		card = {"card_id": "", "def_id": kind, "kind": kind, "arg": "", "unit_id": "", "move_id": ""}
	var out: Array = []
	for chip in _strip_chips(card):
		var d: Dictionary = (chip as Dictionary).duplicate()
		d["label"] = BattleText.resolve(d["label_ref"])
		d.erase("label_ref")
		d["name"] = BattleText.resolve(_unit_ref(str(d["unit_id"])))
		if kind == "evolve":
			d["next_name"] = BattleText.resolve(BattleText.next_form_ref(_units().get(str(d["unit_id"])), _cfg(), int(d.get("next_stage", 0))))
		out.append(d)
	return out


# "" when nothing is being dragged.
func get_drag_hint_text() -> String:
	if not is_dragging():
		return ""
	return str(_drag_hint()[0])


# {name, effect, reason, cost, targets: [unit_id], owner, move}
func get_card_face(card_id: String) -> Dictionary:
	for c in _hand():
		var cd: Dictionary = c
		if str(cd["card_id"]) != card_id:
			continue
		var info := _card_info(cd)
		var out := {"name": BattleText.resolve(_card_face_name_ref(cd)), "effect": BattleText.resolve(_card_effect_ref(cd)),
			"reason": BattleText.resolve(info["short_ref"]) if not bool(info["ok"]) else "", "cost": int(info["cost"]), "targets": [], "owner": "", "move": ""}
		for t in _face_targets(cd):
			(out["targets"] as Array).append(str((t as Dictionary)["unit_id"]))
		if str(cd["kind"]) == "signature":
			out["owner"] = BattleText.resolve(_unit_ref(str(cd.get("unit_id", ""))))
			out["move"] = BattleText.resolve(_move_ref(str(cd.get("move_id", ""))))
		return out
	return {}


func get_card_state(card_id: String) -> Dictionary:
	for c in _hand():
		var cd: Dictionary = c
		if str(cd["card_id"]) == card_id:
			var info := _card_info(cd)
			var out := info.duplicate()
			out["reason_short"] = BattleText.resolve(info["short_ref"])
			out["status_text"] = BattleText.resolve(info["status_ref"]) if not (info["status_ref"] as Dictionary).is_empty() else ""
			out.erase("short_ref")
			out.erase("status_ref")
			return out
	return {}


func get_hand_count_text() -> String:
	var hand_max: int = maxi(1, int((_cfg_section("resources").get("draw", {}) as Dictionary).get("hand_max", 3)))
	return Loc.t("battle.hud.hand_count", {"n": _random_hand_count(), "max": hand_max})


func get_recycling_ids() -> Array:
	return _recycling.keys()


# Last frame of the 1v1 card: {active: [{id, category, stacks, seconds, text, rect}], partner: [...]}
func get_status_strip(side: String) -> Dictionary:
	return _status_strips.get(side, {"active": [], "partner": []})


# Badges drawn in the last frame: [{where, unit_id, role, center, r}]
func get_role_badges() -> Array:
	return _role_badges


# Smallest font size drawn since the last call, in physical pixels. Reading it resets it.
func take_min_font_px() -> int:
	var v := _min_font_px
	_min_font_px = 9999
	return v


# Texts wider than their space since the last call (should always be 0). Reading it resets it.
func take_overflow_count() -> int:
	var v := _overflow_count
	_overflow_count = 0
	return v


func take_ellipsis_count() -> int:
	var v := _ellipsis_count
	_ellipsis_count = 0
	return v


func take_ellipsized_texts() -> Array[String]:
	var v := _ellipsized.duplicate()
	_ellipsized.clear()
	return v


func get_result_report_text() -> String:
	return _result.get_result_report_text()


func get_result_advice_text() -> String:
	return _result.get_result_advice_text()


func get_award_reveal_progress() -> float:
	return _result.get_award_reveal_progress()


func get_result_text() -> String:
	return _result.get_result_text()


func get_result_team_text() -> String:
	return _result.get_result_team_text()
