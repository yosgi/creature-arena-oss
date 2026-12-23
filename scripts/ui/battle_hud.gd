extends Control

# Portrait battle HUD, drawn by one Control. It reads the simulation and never changes it; plays leave as
# card_play_requested. The arena area lets input through to the view below.
#
# Dragging a card (reachable with one thumb; see docs/mobile_battle_ui.md):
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

signal feed_posted(ref: Dictionary, color: Color, priority: int)
signal card_play_requested(card_id: String, target: Dictionary)
signal restart_requested()
signal next_opponent_requested()
signal team_ping_requested(kind: String)
signal tutorial_step_completed(bit: int)
signal exit_requested()
signal layout_changed(field_rect: Rect2)
signal ui_sound(ui_id: String)
signal settings_requested()

const BattleText := preload("res://scripts/ui/battle_text.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const BattleTicker := preload("res://scripts/ui/battle_ticker.gd")
const RoleBadge := preload("res://scripts/view/role_badge.gd")

# Base canvas and band heights in logical pixels, multiplied by _scale.
const BASE_W := 720.0
const BASE_H := 1280.0
const PAD := 18.0
const PANEL_H := 0.0        # status card panel
const TOP_H := 62.0          # panel and field strip
const TOP_H_2V2 := 62.0      # four-player details live in a drawer
const TOP_TIMER_W := 92.0
const TOP_TIMER_GAP := 14.0
const BOTTOM_H := 316.0       # resource row, cards and bottom safe area
const RES_ROW_Y := 38.0       # centre of the resource row, from the top of the bottom band
const CARDS_TOP := 112.0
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
const GEAR_SIZE := 64.0       # at the right end of the resource row, within reach of the thumb
const MIN_FONT_PX := 10       # smallest text, in physical pixels

const BASE := Color("102225")
const PANEL := Color("172c2d")
const PANEL_EDGE := Color("89764b")
const CARD := Color("27403d")
const CARD_DARK := Color("172d2e")
const BUTTON_BG := Color("20383a")
const BAR_BG := Color("0c1b1f")
const BAND := Color("0d1c20")
const WHITE := Color("f7eed9")
const MUTED := Color("c9cbb9")
const DIM := Color("7d8b96")
const GOLD := Color("f2cf70")
const GREEN := Color("60df85")
const RED := Color("ef6b5b")
const ORANGE := Color("f0a868")
const ALERT := Color("ff3b4e")
const PLAYER_ACCENT := Color("f2d664")
const RIVAL_ACCENT := Color("ee965d")
const PARTNER_COLOR := Color("7cf2c2")
const BALL_RED := Color("e8463c")
const TERRAIN_COLORS := {
	"neutral": Color("c4ced5"),
	"grass": Color("7ed39c"),
	"water": Color("83c5df"),
}
const KIND_COLORS := {
	"swap": Color("c4a5e5"),
	"shield": Color("8fd3ff"),
	"partner": Color("7cf2c2"),
	"evolve": Color("ffb347"),
	"signature": Color("f4cb61"),
}

const FEEDBACK_SECONDS := 2.6
const SHAKE_SECONDS := 0.45
const FLYBACK_SECONDS := 0.22
const RECYCLE_SECONDS := 0.8
const PENDING_SECONDS := 1.5       # longest wait for the simulation or server to answer a play
const TIP_SECONDS := 2.6
const DRAG_THRESHOLD := 14.0       # base pixels; less than this is a tap
const UNIT_DROP_RADIUS := 110.0    # base pixels around an own unit that count as a hit
# A second press from another source, this soon and this close, is the same touch (see _accept_press).
const DEDUPE_MS := 350
const DEDUPE_DIST := 48.0

# Every reject reason. battle.short.<reason> is the text on the card, reject.<reason> the long one.
const REASONS: Array[String] = ["battle_over", "card_not_in_hand", "unknown_card", "insufficient_pokeballs", "invalid_target",
	"swap_in_progress", "no_bench", "same_terrain", "owner_not_active", "unit_busy", "signature_cooldown",
	"max_stage", "partner_active", "partner_cooldown", "swap_cooldown"]
# Reasons that stop a drop on a target. Others (not enough balls, busy) are temporary: the drop goes through and the
# authority decides. fainted comes from card_targets and is not a reject reason.
const BLOCKING_REASONS: Array[String] = ["max_stage", "partner_active", "partner_cooldown", "invalid_target", "no_bench",
	"battle_over", "card_not_in_hand", "unknown_card", "owner_not_active", "fainted"]
const RESULT_REASONS: Array[String] = ["knockout", "time_limit", "forfeit", "aborted", "driven_off"]
# After a knockout the arena gets this long for its ending before the result panel opens. The overlay already blocks input,
# and a tap skips straight to the panel. Other endings open the panel at once.
const RESULT_BEAT := {"victory": 0.75, "defeat": 0.6}
const BattleAwards := preload("res://scripts/ui/battle_awards.gd")
const RESULT_INTRO := 0.28              # backdrop fades in while the panel bounces (victory) or drops slightly (defeat)

var sim = null                # duck-typed BattleSim
var viewer_side := "player"

var _font: Font
var _scale := 1.0
var _phys := 1.0                        # local pixels to physical pixels
var _field_rect := Rect2()
var _last_emitted_rect := Rect2(-1.0, -1.0, -1.0, -1.0)
var _arena_view = null

var _clock := 0.0                       # animation clock in real time, independent of the simulation
# {top, top_sub, bottom, bottom_sub, caption}. The app passes the time left each frame; the battle waits meanwhile.
var _vs: Dictionary = {}
var _vs_left := 0.0
var _vs_total := 0.0
var _frame_cache: Dictionary = {}       # hand and card targets while _process or _draw runs ("hand", "targets:<card_id>")
var _frame_cache_on := false
var _feedback: Dictionary = {}          # translatable reference {"loc", "params"}; empty shows the default hint
var _feedback_until := -1.0
var _feedback_priority := 0
var _feedback_last_ref: Dictionary = {}
var _feedback_last_at := -100.0
var _shown_balls := 0.0
var _ball_flash_until := -1.0
# Per side; setup rebuilds these for every side in the simulation.
var _shown_hp: Dictionary = {"player": 1.0, "opponent": 1.0}
var _shown_hp_unit: Dictionary = {"player": "", "opponent": ""}
var _hit_flash_until: Dictionary = {"player": -1.0, "opponent": -1.0}
var _alert_until: Dictionary = {"player": -1.0, "opponent": -1.0}   # status card flashes after a rival's partner, evolution or automatic ultimate
var _last_active_id: Dictionary = {"player": "", "opponent": ""}
var _avatar_cache: Dictionary = {}       # "creature:stage" -> Texture2D or null
var _avatar_crop: Dictionary = {}        # "creature:stage" -> opaque area, or an empty rect when the pixels cannot be read
var _status_strips: Dictionary = {}      # side -> {active: [items], partner: [items]} from the last frame
var _role_badges: Array = []            # badges drawn in the last frame: [{where, unit_id, role, center, r}]
var _terrain_pulse_until := -1.0
var _banner := ""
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
var _last_press: Dictionary = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _last_release: Dictionary = {"kind": "", "ms": -100000, "pos": Vector2.ZERO}
var _ignored_kind := ""                 # press source being ignored as a duplicate, until it is released

# Result overlay.
var _overlay_visible := false
var _result_title := ""                 # victory / defeat / draw
var _result_reason := ""
var _result_time := 0.0
var _result_color := WHITE
var _result_mode := "solo"
var _result_team := ""                  # 2v2: win, lose or draw; empty in 1v1
var _result_at := -100.0                # _clock when the result panel starts to open; the arena ending plays before it
var _rematch_voted := false
var _button_press_until: Dictionary = {}
var _last_team_ping_at := -100.0
var _tutorial_steps := 7
var _tutorial_active := false
var _next_idle_hint_at := 9.0
var _idle_hint_until := -1.0
var _idle_hint_key := ""
var _battle_stats := {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
var _stats_seen := false
var _final_report: Dictionary = {}
var _report_open := false
var _report_side := ""
var _skip_award_animation := false

var _min_font_px := 9999
var _overflow_count := 0
var _ellipsis_count := 0
var _ellipsized: Array[String] = []     # texts shortened recently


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
	_shown_balls = float(_side_state(viewer_side).get("pokeballs", 0))
	if sim != null and bool(sim.is_over):
		# Joined a finished battle after a reconnect: no arena ending, the panel is simply there.
		_show_result(str(sim.winner), str(_sim_get("end_reason", "")), float(sim.elapsed), str(_sim_get("winner_team", "")), false)
	_update_layout()
	if is_inside_tree():
		layout_changed.emit(_field_rect)
	queue_redraw()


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


func handle_event(ev: Dictionary) -> void:
	var type: String = str(ev.get("type", ""))
	var side: String = str(ev.get("side", ""))
	var rel: String = _rel(side)
	var mine := rel == "self"
	var mate := rel == "mate"     # teammates get friendly wording, not the rival's
	_track_battle_stats(ev, type)
	match type:
		"battle_started":
			_final_report = {}
			_report_open = false
			_report_side = viewer_side
			_overlay_visible = false
			_set_feedback({}, MUTED, 0.0, 0, true)
		"card_played":
			_on_card_played(ev, rel)
		"card_rejected":
			if mine:
				_on_rejected(str(ev.get("card_id", "")), str(ev.get("reason", "")))
		"card_recycled":
			if mine:
				_on_recycled(ev)
		"card_drawn":
			if mine:
				var card: Dictionary = ev.get("card", {})
				var cid: String = str(card.get("card_id", ""))
				if cid != "" and not _is_fixed_swap(card):
					_drawn_at[cid] = _clock   # the permanent swap card never plays the draw animation
				if str(ev.get("reason", "")) != "start" and not card.is_empty():
					_feed("battle.feed.drew", {"card": _card_title_ref(card)}, MUTED, 1.6, 0)
		"pokeballs_changed":
			if mine and int(ev.get("delta", 0)) > 0:
				_ball_flash_until = _clock + 0.5
				if str(ev.get("reason", "")) == "damage_taken":
					_feed("battle.feed.ball_from_damage", {}, GOLD, 1.4, 0)
		"signature_ready":
			if mine:
				_sig_ready_at = _clock
				var uid: String = str(ev.get("unit_id", ""))
				_feed("battle.feed.sig_ready", {"move": _move_ref(_unit_signature_move(uid))}, GOLD, 2.2, 1)
		"signature_telegraph":
			var mref := _move_ref(str(ev.get("move_id", "")))
			if mine:
				_feed("battle.feed.sig_charging", {"name": _unit_ref(str(ev.get("unit_id", ""))), "move": mref}, GOLD, 2.0, 2)
			elif mate:
				_feed("battle.feed.mate_sig_charging", {"move": mref}, TeamView.MATE, 2.0, 1)
			else:
				_feed("battle.feed.rival_sig_charging", {"move": mref}, ALERT, maxf(1.6, float(ev.get("windup", 1.0)) + 0.4), 3)
		"signature_resolved":
			_on_signature_resolved(ev, rel)
		"signature_cancelled":
			var cref := _move_ref(_unit_signature_move(str(ev.get("unit_id", ""))))
			if mine:
				_feed("battle.feed.sig_interrupted", {"move": cref}, RED, FEEDBACK_SECONDS, 2, true)
			elif not mate:
				_feed("battle.feed.rival_sig_cancelled", {"move": cref}, GREEN, FEEDBACK_SECONDS, 2, true)
		"shield_applied":
			var red_pct: int = roundi(float(ev.get("reduction", 0.4)) * 100.0)
			if mine:
				_feed("battle.feed.shield_up", {"pct": red_pct, "seconds": roundi(float(ev.get("duration", 2.0)))}, KIND_COLORS["shield"], FEEDBACK_SECONDS, 1)
			elif not mate:
				_feed("battle.feed.rival_shield", {"name": _unit_ref(str(ev.get("unit_id", "")))}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"shield_expired":
			if mine and _side_of(str(ev.get("unit_id", ""))) == viewer_side:
				_feed("battle.feed.shield_faded", {}, MUTED, 1.2, 0)
		"unit_fainted":
			var unit_id: String = str(ev.get("unit_id", ""))
			if mine:
				_feed("battle.feed.fainted", {"name": _unit_ref(unit_id)}, RED, FEEDBACK_SECONDS, 2, true)
			elif mate:
				_feed("battle.feed.mate_fainted", {"name": _unit_ref(unit_id)}, TeamView.MATE, FEEDBACK_SECONDS, 1)
			else:
				_feed("battle.feed.rival_fainted", {"name": _unit_ref(unit_id)}, GREEN, FEEDBACK_SECONDS, 2, true)
		"unit_swapped":
			_on_unit_swapped(ev, rel)
		"partner_summoned":
			var pref := _unit_ref(str(ev.get("unit_id", "")))
			if mine:
				_feed("battle.feed.partner_in", {"name": pref}, PARTNER_COLOR, FEEDBACK_SECONDS, 1)
			elif mate:
				_feed("battle.feed.mate_partner_in", {"name": pref}, PARTNER_COLOR, FEEDBACK_SECONDS, 1)
			else:
				_feed("battle.feed.rival_partner_in", {"name": pref}, ALERT, FEEDBACK_SECONDS + 0.4, 3)
				_alert_until[side] = _clock + 1.6
		"partner_skill_used":
			var sref := _move_ref(str(ev.get("move_id", "")))
			if mine or mate:
				_feed("battle.feed.partner_skill", {"name": _unit_ref(str(ev.get("unit_id", ""))), "move": sref}, PARTNER_COLOR, FEEDBACK_SECONDS, 1 if mine else 0)
			else:
				_feed("battle.feed.rival_partner_skill", {"move": sref}, ALERT, FEEDBACK_SECONDS, 2)
		"partner_returned":
			var reason: String = str(ev.get("reason", ""))
			if reason == "timeout":
				if mine:
					_feed("battle.feed.partner_back", {"name": _unit_ref(str(ev.get("unit_id", "")))}, MUTED, 1.8, 1)
				elif not mate:
					_feed("battle.feed.rival_partner_back", {}, GREEN, 1.8, 1)
		"evolved":
			_on_evolved(ev, rel)
		"status_applied":
			if not bool(ev.get("refreshed", false)):
				var stref := BattleText.status_ref(str(ev.get("status", "")))
				var tname := _unit_ref(str(ev.get("unit_id", "")))
				var sdef: Dictionary = (_cfg_section("statuses").get(str(ev.get("status", "")), {}) as Dictionary)
				var importance := 2 if str(sdef.get("control", "")) != "" else 0
				if mine or mate:
					_feed("battle.feed.status", {"name": tname, "status": stref}, MUTED, 1.4, importance)
				else:
					_feed("battle.feed.rival_status", {"name": tname, "status": stref}, MUTED, 1.4, importance)
		"status_no_effect":
			# The target is immune to the status: say so, or the caster may think the move never fired.
			var iref := _move_ref(str(ev.get("move_id", "")))
			var iname := _unit_ref(str(ev.get("unit_id", "")))
			# Raise the priority of the player's own misses so card draws do not hide them.
			var ipri := 1 if _rel(_side_of(str(ev.get("source_id", "")))) == "self" else 0
			if mine or mate:
				_feed("battle.feed.status_no_effect", {"name": iname, "move": iref}, MUTED, 1.6, ipri)
			else:
				_feed("battle.feed.rival_status_no_effect", {"name": iname, "move": iref}, MUTED, 1.6, ipri)
		"skill_used":
			if str(ev.get("kind", "")) != "field":
				var kref := _move_ref(str(ev.get("move_id", "")))
				if mine or mate:
					_feed("battle.feed.skill", {"name": _unit_ref(str(ev.get("unit_id", ""))), "move": kref}, MUTED, 1.6, 0)
				else:
					_feed("battle.feed.rival_skill", {"name": _unit_ref(str(ev.get("unit_id", ""))), "move": kref}, RIVAL_ACCENT, 1.6, 0)
		"terrain_changed":
			_terrain_pulse_until = _clock + 0.8
			var tid: String = str(ev.get("terrain", ""))
			if tid != "" and tid != "neutral":
				var by_rel: String = _rel(str(ev.get("by_side", side)))
				var fref := BattleText.terrain_ref(tid, _cfg())
				if by_rel == "self":
					_feed("battle.feed.field_set", {"name": _unit_ref(str(ev.get("by_unit", ""))), "field": fref}, _terrain_color(tid), FEEDBACK_SECONDS, 1)
				elif by_rel == "mate":
					_feed("battle.feed.mate_field_set", {"field": fref}, _terrain_color(tid), FEEDBACK_SECONDS, 1)
				else:
					_feed("battle.feed.rival_field_set", {"field": fref}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"terrain_expired":
			var expired: String = str(ev.get("terrain", ""))
			_feed("battle.feed.field_expired", {"field": BattleText.terrain_ref(expired, _cfg())}, MUTED, FEEDBACK_SECONDS, 1)
			_terrain_pulse_until = _clock + 0.8
		"barrel_warning":
			_feed("battle.feed.barrel_incoming", {}, Color("ffd23f"), 1.6, 0)
		"barrel_broken":
			var pct: int = roundi(float(ev.get("amount", 0.5)) * 100.0)
			if mine:
				var key := "battle.feed.barrel_reward_ball"
				_feed(key, {"percent": pct}, GOLD, FEEDBACK_SECONDS, 1)
				_ball_flash_until = _clock + 0.5
			elif mate:
				_feed("battle.feed.mate_barrel", {}, TeamView.MATE, 1.8, 1)
		"protect_blocked":
			_feed("battle.feed.protected", {"name": _unit_ref(str(ev.get("unit_id", "")))}, KIND_COLORS["shield"], 1.4, 0)
		"damage":
			var target_side: String = _side_of(str(ev.get("target_id", "")))
			if target_side != "" and int(ev.get("amount", 1)) > 0 and not bool(ev.get("periodic", false)):
				_hit_flash_until[target_side] = _clock + 0.25
			var src_id: String = str(ev.get("source_id", ""))
			if bool(ev.get("critical", false)) and src_id != "":
				var src_rel := _rel(_side_of(src_id))
				if src_rel == "self" or src_rel == "mate":
					_feed("battle.feed.crit", {"name": _unit_ref(src_id)}, GOLD, 1.6, 1)
				elif src_rel == "enemy":
					_feed("battle.feed.rival_crit", {"name": _unit_ref(src_id)}, RIVAL_ACCENT, 1.6, 1)
			elif int(ev.get("amount", 1)) <= 0 and bool(ev.get("protected", ev.get("blocked", false))):
				_feed("battle.feed.protected", {"name": _unit_ref(str(ev.get("target_id", "")))}, KIND_COLORS["shield"], 1.4, 0)
		"battle_ended":
			if ev.get("battle_report") is Dictionary:
				_final_report = ev["battle_report"].duplicate(true)
			_show_result(str(ev.get("winner", "")), str(ev.get("reason", "")), float(ev.get("time", _sim_elapsed())), str(ev.get("winner_team", "")))
	queue_redraw()


func _track_battle_stats(ev: Dictionary, type: String) -> void:
	if type == "battle_started":
		_battle_stats = {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
		_stats_seen = true
	elif type == "damage" and _rel(_side_of(str(ev.get("source_id", "")))) == "self":
		_battle_stats["damage"] += maxi(0, int(ev.get("amount", 0)))
		_stats_seen = true
	elif type == "heal" and _rel(_side_of(str(ev.get("unit_id", "")))) == "self":
		_battle_stats["healing"] += maxi(0, int(ev.get("amount", 0)))
		_stats_seen = true
	elif type == "card_played" and str(ev.get("side", "")) == viewer_side and not bool(ev.get("auto", false)):
		_battle_stats["cards"] += 1
		_stats_seen = true
		var step: int = int({"shield": 1, "evolve": 2, "signature": 4}.get(str(ev.get("kind", "")), 0))
		if step != 0 and (_tutorial_steps & step) == 0:
			_tutorial_steps |= step
			tutorial_step_completed.emit(step)
	elif type == "evolved" and str(ev.get("side", "")) == viewer_side:
		_battle_stats["evolutions"] += 1
		_stats_seen = true


func get_result_report_text() -> String:
	var report := _authoritative_report()
	if report.has("available") and not bool(report.available):
		return Loc.t("battle.result.data_unavailable")
	if bool(report.get("available", false)):
		var totals := {"damage": 0, "healing": 0, "cards": 0, "evolutions": 0}
		for row in get_result_unit_rows(viewer_side):
			totals.damage += int(row.damage)
			totals.healing += int(row.healing)
		var seat: Dictionary = report.get("seats", {}).get(viewer_side, {})
		totals.cards = int(seat.get("cards", 0))
		totals.evolutions = int(seat.get("evolutions", 0))
		return Loc.t("battle.result.report", totals)
	if not _stats_seen:
		return ""
	return Loc.t("battle.result.report", _battle_stats)


func get_result_advice_text() -> String:
	var report := _authoritative_report()
	if report.has("available") and not bool(report.available):
		return ""
	if (not _stats_seen and not bool(report.get("available", false))) or _result_title != "defeat":
		return ""
	var stats: Dictionary = report.get("seats", {}).get(viewer_side, _battle_stats) if bool(report.get("available", false)) else _battle_stats
	if int(stats.get("cards", 0)) <= 1:
		return Loc.t("battle.result.tip.cards")
	if int(stats.get("evolutions", 0)) == 0:
		return Loc.t("battle.result.tip.evolve")
	return Loc.t("battle.result.tip.swap")


func _authoritative_report() -> Dictionary:
	if not _final_report.is_empty():
		return _final_report
	var report = _sim_get("battle_report")
	return report.summary() if report != null and report.has_method("summary") else {}


# Each evolution line retains one row; guest partners get their own row. This
# reads the current snapshot, not HUD event history, so reconnects are complete.
func get_result_unit_rows(side: String = "") -> Array:
	var report := _authoritative_report()
	if not bool(report.get("available", false)):
		return []
	var wanted := side if side != "" else viewer_side
	var rows: Array = []
	var counters: Dictionary = report.get("units", {})
	for uid in _units():
		var u = _units()[uid]
		if str(u.side) != wanted or not counters.has(str(uid)):
			continue
		var row: Dictionary = counters[str(uid)].duplicate()
		row["unit_id"] = str(uid)
		row["name"] = BattleText.resolve(_unit_ref(str(uid)))
		row["ultimate"] = Loc.t("battle.result.hit_casts", {"hits": int(row.get("hit_casts", 0)), "casts": int(row.get("attempts", 0))}) if int(row.get("attempts", 0)) > 0 else Loc.t("battle.result.no_offensive_casts", {"casts": int(row.get("casts", 0))})
		rows.append(row)
	return rows


# Award only the viewer's team; defeat uses "team standout", never a victory
# MVP label. Draw/aborted or incomplete data cannot fabricate an award.
func get_result_awards() -> Dictionary:
	if _result_title not in ["victory", "defeat"]:
		return {}
	var report := _authoritative_report()
	if not bool(report.get("available", false)):
		return {}
	var rows: Array = []
	var counters: Dictionary = report.get("units", {})
	for uid in counters:
		var u = _units().get(str(uid))
		if u == null or TeamView.team_of(sim, str(u.side)) != TeamView.team_of(sim, viewer_side):
			continue
		var row: Dictionary = counters[uid].duplicate()
		row["unit_id"] = str(uid)
		rows.append(row)
	return BattleAwards.select(rows)


func get_award_reveal_progress() -> float:
	return 1.0 if _skip_award_animation else clampf((_clock - _result_at - RESULT_INTRO - 0.08) / 0.55, 0.0, 1.0)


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


# --- Read-only access for tests and demos ---

func get_feedback_text() -> String:
	return BattleText.resolve(_feedback_ref())


func is_overlay_visible() -> bool:
	return _overlay_visible


# "title|reason"
func get_result_text() -> String:
	return "%s|%s" % [_result_title_text(), _result_reason_text()]


# Team result line in 2v2, "" in 1v1.
func get_result_team_text() -> String:
	if _result_team == "" or not _overlay_visible:
		return ""
	var alive := _alive_by_relation()
	return BattleText.t("battle.result.team_line", {"result": BattleText.loc_ref("battle.result.team_%s" % _result_team), "ours": alive.x, "theirs": alive.y})


func get_result_button_rect(id: String) -> Rect2:
	var rects := _result_button_rects()
	return rects.get(id, Rect2())


func get_result_button_label(id: String) -> String:
	return _result_button_label(id)


func is_dragging() -> bool:
	return not _press.is_empty() and bool(_press.get("dragging", false))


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
		var right := Rect2(right_x, timer.position.y, maxf(0.0, size.x - pad - right_x), 44.0 * s)
		out[viewer_side] = left
		out[_rival_side()] = right
		return out
	var sides: Array = [viewer_side] + _mates() + _enemies()
	var width: float = minf(340.0 * s, size.x - pad * 2.0)
	var y: float = _field_rect.position.y + 66.0 * s
	for i in sides.size():
		out[str(sides[i])] = Rect2(pad, y + float(i) * MINI_CARD_STEP * s, width, MINI_CARD_H * s)
	return out


func _top_timer_rect() -> Rect2:
	var s: float = _scale
	var y := 8.0 * s + BattleTicker.height_for(size)
	return Rect2(size.x * 0.5 - TOP_TIMER_W * s * 0.5, y, TOP_TIMER_W * s, 38.0 * s)


# (-1, -1) when the unit has no dot.
func get_team_dot_center(unit_id: String) -> Vector2:
	var cards := _player_cards()
	for side in cards:
		for e in _team_dot_centers(str(side), cards[side]):
			if str((e as Dictionary)["unit_id"]) == unit_id:
				return (e as Dictionary)["center"]
	return Vector2(-1, -1)


func signature_slot_unlocked() -> bool:
	var u = _display_unit(viewer_side)
	return u != null and u.is_alive() and _unit_stage(u).x >= _unit_stage(u).y and _unit_signature_move(str(u.id)) != ""


func get_signature_slot_rect() -> Rect2:
	var s: float = _scale
	var y0: float = size.y - BOTTOM_H * s
	return Rect2(size.x - PAD * s - SIG_W * s, y0 + CARDS_TOP * s, SIG_W * s, CARD_H * s)


func get_hand_slot_rect(index: int) -> Rect2:
	var s: float = _scale
	var y0: float = size.y - BOTTOM_H * s
	var avail: float = size.x - PAD * s * 2.0 - SIG_W * s - CARD_GAP * s * 4.0
	var cw: float = avail / 4.0
	return Rect2(PAD * s + (cw + CARD_GAP * s) * float(index), y0 + CARDS_TOP * s, cw, CARD_H * s)


func get_settings_button_rect() -> Rect2:
	var s: float = _scale
	var gs: float = GEAR_SIZE * s
	return Rect2(size.x - PAD * s - gs, _bottom_top() + RES_ROW_Y * s - gs * 0.5, gs, gs)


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
	var bottom: float = BOTTOM_H * s
	_field_rect = Rect2(0.0, top, w, maxf(0.0, h - top - bottom))
	if _field_rect != _last_emitted_rect:
		_last_emitted_rect = _field_rect
		if _arena_view != null:
			_arena_view.set_field_rect(_field_rect)
		layout_changed.emit(_field_rect)


# The support panel of a deciding battle starts here and leaves the resource row and settings button visible.
func get_bottom_free_top() -> float:
	return _bottom_top() + CARDS_TOP * _scale


func _bottom_top() -> float:
	return size.y - BOTTOM_H * _scale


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
	return point.y < _field_rect.position.y or point.y >= _field_rect.end.y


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
		var picked := _drop_target(armed, pos)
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
		_hover_target = _drop_target(_press["card"], pos)
		_update_preview()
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
		var drop := _drop_target(card, pos)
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
			_update_armed_preview()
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


func _update_armed_preview() -> void:
	if _arena_view == null:
		return
	if _armed_card.is_empty() or str(_armed_card.get("kind", "")) != "signature":
		_clear_preview()
		return
	var enemies := _enemies()
	var foe = _display_unit(str(enemies[0])) if not enemies.is_empty() else null
	var point := _vec(foe.position) if foe != null else Vector2(240, 288)
	_arena_view.set_aim_preview({"kind": "signature", "point": point,
		"unit_id": str(_armed_card.get("unit_id", "")), "move_id": str(_armed_card.get("move_id", "")), "valid": true})


# {legal, target, where, chip_unit, blocked_reason, blocked_ref}
func _drop_target(card: Dictionary, pos: Vector2) -> Dictionary:
	var kind: String = str(card["kind"])
	var out := {"legal": false, "target": {}, "where": "none"}
	if pos.y >= _bottom_top():
		out["where"] = "hand"
		return out
	match kind:
		"swap", "shield", "partner", "evolve":
			for chip in _strip_chips(card):
				var cd: Dictionary = chip
				if (cd["rect"] as Rect2).has_point(pos):
					if bool(cd["legal"]):
						return {"legal": true, "target": {"unit_id": str(cd["unit_id"])}, "where": "chip", "chip_unit": str(cd["unit_id"])}
					return {"legal": false, "target": {}, "where": "chip", "chip_unit": str(cd["unit_id"]), "blocked_reason": str(cd["reason"]), "blocked_ref": cd["label_ref"]}
			var unit_id := ""
			var you := get_status_card_rect("you")
			var mate_hit := _teammate_target_at(pos)
			if mate_hit != "" and not you.has_point(pos):
				if kind == "shield" and mate_hit == _active_id(str(_mates()[0])):
					return {"legal": true, "target": {"unit_id": mate_hit}, "where": "mate", "chip_unit": mate_hit}
				# Swap, evolve and partner cards only work on the player's own team.
				return {"legal": false, "target": {}, "where": "mate", "chip_unit": mate_hit, "blocked_reason": "not_yours",
					"blocked_ref": BattleText.loc_ref("battle.hint.not_yours")}
			if (not _team_mode() or _info_open) and you.has_point(pos):
				out["where"] = "status"
				match kind:
					"swap":
						unit_id = _nearest_team_dot(pos, true)
						if unit_id == "":
							unit_id = _swap_default()
					"partner":
						unit_id = _nearest_team_dot(pos, false)
						if unit_id == "":
							unit_id = _partner_default()
					_:
						unit_id = _active_id(viewer_side)
			elif _field_rect.has_point(pos) and kind != "partner":
				var act_id: String = _active_id(viewer_side)
				if act_id != "" and pos.distance_to(_unit_screen_pos(act_id)) <= UNIT_DROP_RADIUS * _scale:
					unit_id = _swap_default() if kind == "swap" else act_id
					out["where"] = "unit"
				else:
					out["where"] = "field"
			elif _field_rect.has_point(pos):
				out["where"] = "field"
			if unit_id != "":
				var check := _can_play(card, {"unit_id": unit_id})
				var reason: String = str(check.get("reason", ""))
				if BLOCKING_REASONS.has(reason):
					out["blocked_reason"] = reason
					out["blocked_ref"] = _target_block_ref(card, unit_id, reason)
					out["chip_unit"] = unit_id
				else:
					out["legal"] = true
					out["target"] = {"unit_id": unit_id}
		"signature":
			if _arena_screen_rect().has_point(pos):
				var world := _screen_to_world(pos)
				out["legal"] = true
				out["target"] = {"point": world}
				out["where"] = "field"
			elif _field_rect.has_point(pos):
				out["where"] = "field"
	return out


func _update_preview() -> void:
	if _arena_view == null or _press.is_empty():
		return
	var card: Dictionary = _press["card"]
	var kind: String = str(card["kind"])
	var drop := _hover_target
	var preview := {}
	match kind:
		"signature":
			if str(drop.get("where", "")) == "field" and bool(drop.get("legal", false)):
				var target: Dictionary = drop["target"]
				var check := _can_play(card, target)
				preview = {"kind": kind, "point": target["point"], "unit_id": str(card.get("unit_id", "")), "valid": bool(check.get("ok", false)),
					"move_id": str(card.get("move_id", "")), "reason_text": BattleText.resolve(_short_ref(str(check.get("reason", ""))))}
		"swap", "shield", "partner", "evolve":
			var where: String = str(drop.get("where", "none"))
			if where == "mate":
				if kind == "shield" and bool(drop.get("legal", false)):
					preview = {"kind": kind, "unit_id": str(drop.get("chip_unit", "")), "valid": true}
				else:
					preview = {"kind": "blocked", "unit_id": str(drop.get("chip_unit", "")), "valid": false, "reason_text": Loc.t("battle.hint.not_yours")}
			elif where != "hand":
				var target2: Dictionary = drop.get("target", {})
				var uid: String = str(target2.get("unit_id", drop.get("chip_unit", "")))
				if uid == "":
					match kind:
						"swap":
							uid = _swap_default()
						"partner":
							uid = _partner_default()
						_:
							uid = _active_id(viewer_side)
				var check2 := _can_play(card, {"unit_id": uid} if uid != "" else {})
				preview = {"kind": kind, "unit_id": uid, "valid": bool(check2.get("ok", false)), "reason_text": BattleText.resolve(_short_ref(str(check2.get("reason", ""))))}
	_arena_view.set_aim_preview(preview)


# 2v2: a teammate's status card or a unit of theirs on the field; "" when there is none.
func _teammate_target_at(pos: Vector2) -> String:
	if not _team_mode():
		return ""
	if _info_open:
		var cards := _player_cards()
		for side in _mates():
			var r: Rect2 = cards.get(side, Rect2())
			if r.has_point(pos):
				return _active_id(str(side))
	if not _field_rect.has_point(pos):
		return ""
	var own_id := _active_id(viewer_side)
	var own_d: float = pos.distance_to(_unit_screen_pos(own_id)) if own_id != "" else INF
	var best := ""
	var best_d := UNIT_DROP_RADIUS * _scale
	for side in _mates():
		for uid in [_active_id(str(side)), _partner_id(str(side))]:
			if str(uid) == "":
				continue
			var u = _units().get(str(uid))
			if u == null or not u.is_alive() or not bool(u.is_on_field()):
				continue
			var d: float = pos.distance_to(_unit_screen_pos(str(uid)))
			if d <= best_d and d < own_d:
				best_d = d
				best = str(uid)
	return best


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


# --- Event feedback ---

func _on_card_played(ev: Dictionary, rel: String) -> void:
	var cid: String = str(ev.get("card_id", ""))
	if rel == "self":
		_pending.erase(cid)
	var kind: String = str(ev.get("kind", ""))
	var target: Dictionary = ev.get("target", {})
	match kind:
		"swap":
			var in_ref := _unit_ref(str(target.get("unit_id", "")))
			if rel == "self":
				_feed("battle.feed.go", {"name": in_ref}, GREEN, FEEDBACK_SECONDS, 1)
			elif rel == "mate":
				_feed("battle.feed.mate_swapped", {"name": in_ref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
			else:
				_feed("battle.feed.rival_swapped", {"name": in_ref}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"shield":
			if rel == "enemy":
				_feed("battle.feed.rival_shield", {"name": _unit_ref(str(target.get("unit_id", _active_id(str(ev.get("side", ""))))))}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
		"signature":
			if bool(ev.get("auto", false)):
				var mref := _move_ref(_unit_signature_move(str(ev.get("unit_id", ""))))
				if rel == "self":
					_feed("battle.feed.auto_cast", {"move": mref}, GOLD, FEEDBACK_SECONDS, 2, true)
				elif rel == "mate":
					_feed("battle.feed.mate_auto_cast", {"move": mref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
				else:
					_feed("battle.feed.rival_auto_cast", {"move": mref}, ALERT, FEEDBACK_SECONDS, 3, true)
					_alert_until[str(ev.get("side", ""))] = _clock + 1.6
		_:
			pass   # partner_summoned or evolved follows with the specific text


func _on_rejected(card_id: String, reason: String) -> void:
	var p: Dictionary = _pending.get(card_id, {})
	_pending.erase(card_id)
	if not p.is_empty() and not card_id.begins_with("%s_" % viewer_side):
		_flyback[card_id] = {"from": p["pos"], "t0": _clock}
	_shake_start[card_id] = _clock
	_feed_ref(BattleText.reject_ref(reason), RED, FEEDBACK_SECONDS, 2, true)
	ui_sound.emit("card_reject")


func _on_recycled(ev: Dictionary) -> void:
	var cid: String = str(ev.get("card_id", ""))
	if str(_armed_card.get("card_id", "")) == cid:
		_armed_card = {}
	var cached: Dictionary = _slot_cache.get(cid, {})
	var def_id: String = str(ev.get("def_id", ""))
	var card: Dictionary = cached.get("card", {"card_id": cid, "def_id": def_id, "kind": def_id, "arg": "", "unit_id": "", "move_id": ""})
	if not cached.is_empty():
		_recycling[cid] = {"card": card, "rect": cached["rect"], "t0": _clock, "sig": bool(cached["sig"]), "mini": bool(cached["mini"])}
	_pending.erase(cid)
	_flyback.erase(cid)
	var pct: int = roundi(float(ev.get("refund", 0.0)) * 100.0)
	_feed("battle.feed.recycled", {"card": BattleText.card_ref(def_id if def_id != "" else str(card.get("def_id", "")), _cfg()), "percent": pct}, ORANGE, FEEDBACK_SECONDS, 1)


func _on_signature_resolved(ev: Dictionary, rel: String) -> void:
	if bool(ev.get("deferred_impact", false)):
		return
	var mref := _move_ref(str(ev.get("move_id", "")))
	var hits: Array = ev.get("hit_ids", [])
	var move := _move_def(str(ev.get("move_id", "")))
	if float(move.get("power", 1.0)) <= 0.0 or (str(move.get("ultimate_pattern", "")) == "rage" and hits.is_empty()):
		var friendly := rel in ["self", "mate"]
		_feed("battle.feed.support_sig" if friendly else "battle.feed.rival_support_sig", {"move": mref}, GREEN if friendly else RIVAL_ACCENT, FEEDBACK_SECONDS, 2, true)
		return
	if rel == "mate":
		_feed("battle.feed.mate_sig_miss" if hits.is_empty() else "battle.feed.mate_sig_hit", {"move": mref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
		return
	if rel == "self":
		if hits.is_empty():
			_feed("battle.feed.sig_miss", {"move": mref}, MUTED, FEEDBACK_SECONDS, 2, true)
		else:
			_feed("battle.feed.sig_hit", {"move": mref}, GREEN, FEEDBACK_SECONDS, 2, true)
	else:
		if hits.is_empty():
			_feed("battle.feed.dodged", {"move": mref}, GREEN, FEEDBACK_SECONDS, 2, true)
		else:
			_feed("battle.feed.rival_sig_hit", {"move": mref}, RED, FEEDBACK_SECONDS, 2, true)


func _on_unit_swapped(ev: Dictionary, rel: String) -> void:
	var in_ref := _unit_ref(str(ev.get("in_id", "")))
	var out_ref := _unit_ref(str(ev.get("out_id", "")))
	var forced: bool = bool(ev.get("forced", false))
	var mine := rel == "self"
	if rel == "mate":
		_feed("battle.feed.mate_swapped", {"name": in_ref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
		return
	if forced:
		if mine:
			_feed("battle.feed.forced_swap", {"out": out_ref, "in": in_ref}, WHITE, FEEDBACK_SECONDS, 2, true)
		else:
			_feed("battle.feed.rival_sent_out", {"name": in_ref}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)
	elif mine:
		_feed("battle.feed.go", {"name": in_ref}, GREEN, FEEDBACK_SECONDS, 1)
	else:
		_feed("battle.feed.rival_swapped", {"name": in_ref}, RIVAL_ACCENT, FEEDBACK_SECONDS, 1)


func _on_evolved(ev: Dictionary, rel: String) -> void:
	var mine := rel == "self"
	var uid: String = str(ev.get("unit_id", ""))
	var u = _units().get(uid)
	var stage: int = int(ev.get("stage", 2))
	var name_ref := BattleText.creature_ref(str(u.creature_id) if u != null else "", stage, _cfg())
	if str(ev.get("name_key", "")) != "":
		name_ref = BattleText.content_ref(str(ev["name_key"]), str(name_ref.get("fb", "")))
	if mine:
		_feed("battle.feed.evolved", {"name": name_ref, "stage": stage}, GOLD, FEEDBACK_SECONDS, 2, true)
	elif rel == "mate":
		_feed("battle.feed.mate_evolved", {"name": name_ref}, TeamView.MATE, FEEDBACK_SECONDS, 1)
	else:
		_feed("battle.feed.rival_evolved", {"name": name_ref, "stage": stage}, ALERT, FEEDBACK_SECONDS + 0.4, 3)
		_alert_until[str(ev.get("side", ""))] = _clock + 1.6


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


# Used by taps on the overlay.
func skip_result_intro() -> void:
	if _overlay_visible:
		_result_at = minf(_result_at, _clock - RESULT_INTRO)
		_skip_award_animation = true
		queue_redraw()


func _result_title_text() -> String:
	if _result_title == "":
		return ""
	return Loc.t("battle.result.%s" % _result_title)


func _result_reason_text() -> String:
	if _result_reason == "":
		return ""
	if RESULT_REASONS.has(_result_reason):
		return Loc.t("battle.result.reason.%s" % _result_reason)
	return ""   # never show an unknown code to the player


func _feed(key: String, params: Dictionary, color: Color, seconds: float = FEEDBACK_SECONDS, priority: int = 1, force: bool = false) -> void:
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


func get_ticker_hint() -> String:
	if is_dragging():
		return str(_drag_hint()[0])
	var guide := _tutorial_card()
	if not guide.is_empty():
		return Loc.t("battle.tutorial." + str(guide["kind"]))
	if _clock < _idle_hint_until:
		return Loc.t(_idle_hint_key)
	return ""

func _feedback_ref() -> Dictionary:
	if _feedback.is_empty():
		return BattleText.loc_ref("battle.feed.default")
	return _feedback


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
		var target: float = float(_side_state(viewer_side).get("pokeballs", 0))
		_shown_balls = move_toward(_shown_balls, target, (6.0 if target >= _shown_balls else 20.0) * delta)
		for side in _all_sides():
			_update_shown_hp(str(side), delta)
		_expire_card_anims()
		if _overlay_visible and not _press.is_empty():
			_cancel_drag(false)
		# The caster moves during a drag, so keep the preview up to date.
		if is_dragging():
			_hover_target = _drop_target(_press["card"], _press["pos"])
			_update_preview()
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


# --- Reading the simulation ---

func _sim_get(key: String, fallback = null):
	if sim == null:
		return fallback
	var v = sim.get(key)
	return v if v != null else fallback


func _cfg() -> Dictionary:
	if sim == null:
		return {}
	var c = sim.get("config")
	if c is Dictionary:
		return c
	if c is Object and "data" in c:
		var d = c.data
		if d is Dictionary:
			return d
	return {}


func _cfg_section(name: String) -> Dictionary:
	var d = _cfg().get(name, {})
	return d if d is Dictionary else {}


# In 2v2 the first enemy side.
func _rival_side() -> String:
	var e := _enemies()
	if not e.is_empty():
		return str(e[0])
	return "opponent" if viewer_side == "player" else "player"


func _all_sides() -> Array:
	return TeamView.sides(sim)


func _team_mode() -> bool:
	return sim != null and TeamView.is_team_mode(sim)


func _rel(side: String) -> String:
	return TeamView.relation(sim, viewer_side, side)


func _enemies() -> Array:
	return TeamView.enemy_sides(sim, viewer_side) if sim != null else []


func _mates() -> Array:
	return TeamView.teammates(sim, viewer_side) if sim != null else []


# (own team alive, enemy team alive)
func _alive_by_relation() -> Vector2i:
	var ours := 0
	var theirs := 0
	for side in _all_sides():
		var enemy := _rel(str(side)) == "enemy"
		for uid in _team_ids(str(side)):
			var u = _units().get(str(uid))
			if u != null and u.is_alive():
				if enemy:
					theirs += 1
				else:
					ours += 1
	return Vector2i(ours, theirs)


func _active_map() -> Dictionary:
	var a = _sim_get("active", {})
	return a if a is Dictionary else {}


func _active_id(side: String) -> String:
	return str(_active_map().get(side, ""))


func _partner_id(side: String) -> String:
	var p = _sim_get("partner", {})
	if p is Dictionary:
		return str((p as Dictionary).get(side, ""))
	return str(_side_state(side).get("partner_unit_id", ""))


func _units() -> Dictionary:
	var u = _sim_get("units", {})
	return u if u is Dictionary else {}


func _side_state(side: String) -> Dictionary:
	if sim == null or not sim.has_method("get_side_state"):
		return {}
	var d = sim.get_side_state(side)
	return d if d is Dictionary else {}


func _hand() -> Array:
	if sim == null or not sim.has_method("get_hand"):
		return []
	if _frame_cache_on and _frame_cache.has("hand"):
		return _frame_cache["hand"]
	var h = sim.get_hand(viewer_side)
	var out: Array = h if h is Array else []
	if _frame_cache_on:
		_frame_cache["hand"] = out
	return out


func _can_play(card: Dictionary, target: Dictionary) -> Dictionary:
	if sim == null or str(card.get("card_id", "")) == "":
		return {"ok": false, "reason": ""}
	var r = sim.can_play_card(viewer_side, str(card["card_id"]), target)
	return r if r is Dictionary else {"ok": false, "reason": ""}


func _cost_of(card: Dictionary) -> int:
	if sim != null and sim.has_method("get_card_cost") and str(card.get("card_id", "")) != "":
		return int(sim.get_card_cost(str(card["card_id"]), viewer_side))
	var def: Dictionary = _cfg_section("cards").get(str(card.get("def_id", "")), {})
	return int(def.get("cost", 0))


func _sim_elapsed() -> float:
	return float(_sim_get("elapsed", 0.0))


func _time_limit() -> float:
	return float(_cfg_section("sim").get("match_time_limit", 0.0))


func _terrain_color(id: String) -> Color:
	var c: Color = TERRAIN_COLORS.get(id, MUTED)
	return c


func _move_def(move_id: String) -> Dictionary:
	return BattleText.move_def(move_id, _cfg())


func _move_ref(move_id: String) -> Dictionary:
	return BattleText.move_ref(move_id, _cfg())


func _unit_ref(unit_id: String) -> Dictionary:
	if sim == null or unit_id == "":
		return BattleText.content_ref("", "---")
	var unit = _units().get(unit_id)
	if unit == null:
		return BattleText.content_ref("", unit_id)
	return BattleText.unit_ref(unit, _cfg())


func _ug(unit, key: String, fallback):
	if unit == null:
		return fallback
	var v = unit.get(key)
	return v if v != null else fallback


# (current stage, final stage)
func _unit_stage(unit) -> Vector2i:
	if unit == null:
		return Vector2i(1, 1)
	var st: int = maxi(1, int(_ug(unit, "evolution_stage", 1)))
	return Vector2i(st, maxi(st, int(_ug(unit, "max_evolution_stage", 1))))


func _unit_signature_move(unit_id: String) -> String:
	var unit = _units().get(unit_id)
	if unit == null:
		return ""
	var sm = unit.get("signature_move_id")
	if sm != null and str(sm) != "":
		return str(sm)
	var cr = _cfg_section("creatures").get(str(unit.creature_id), {})
	return str((cr as Dictionary).get("signature", "")) if cr is Dictionary else ""


func _unit_charge(unit) -> float:
	var c = unit.get("signature_charge")
	return clampf(float(c), 0.0, 1.0) if c != null else 0.0


func _charging_signature_move(unit, stage: Vector2i) -> String:
	if stage.x < stage.y:
		var creature: Dictionary = _cfg_section("creatures").get(str(unit.creature_id), {})
		var evolution: Dictionary = creature.get("evolution", {})
		for form in evolution.get("stages", []):
			if int(form.get("stage", 0)) == stage.y and str(form.get("signature", "")) != "":
				return str(form["signature"])
	return _unit_signature_move(str(unit.id))


func _signature_cycle_seconds(unit) -> float:
	var sig: Dictionary = _cfg_section("cards").get("signature", {"charge_seconds": 30.0})
	var stage := int(_ug(unit, "evolution_stage", 1))
	var speed := float(_ug(unit, "speed", 0.0))
	var move: Dictionary = _cfg_section("moves").get(_unit_signature_move(str(unit.id)), {})
	var secs := BattleConfig.signature_charge_seconds(sig, _cfg_section("combat"), stage, speed, move)
	return maxf(0.1, secs)


func _side_of(unit_id: String) -> String:
	var unit = _units().get(unit_id)
	return str(unit.side) if unit != null else ""


func _auto_window() -> float:
	return float((_cfg_section("cards").get("signature", {}) as Dictionary).get("manual_priority_window", 4.0))


func _auto_unlocked(unit_id: String) -> bool:
	var st := _unit_stage(_units().get(unit_id))
	return st.y > 1 and st.x >= st.y


# Seconds until the ultimate fires by itself, -1 when not applicable. The view's clock is continuous, so prefer it.
func _auto_left(unit_id: String) -> float:
	if not _auto_unlocked(unit_id) or _active_id(viewer_side) != unit_id:
		return -1.0
	if _arena_view != null and _arena_view.has_method("get_auto_countdown"):
		return float(_arena_view.get_auto_countdown(unit_id))
	var u = _units().get(unit_id)
	return maxf(0.0, _auto_window() - float(_ug(u, "signature_ready_time", 0.0)))


# Falls back to the last unit on the field while a swap is in progress.
func _display_unit(side: String):
	if sim == null:
		return null
	var unit = sim.get_active_unit(side)
	if unit != null:
		_last_active_id[side] = str(unit.id)
		return unit
	var last_id: String = str(_last_active_id.get(side, ""))
	if last_id == "":
		return null
	return _units().get(last_id)


func _swap_default() -> String:
	if sim == null:
		return ""
	if sim.has_method("get_swap_target"):
		return str(sim.get_swap_target(viewer_side))
	for unit in sim.get_bench_units(viewer_side):
		if unit != null and unit.is_alive():
			return str(unit.id)
	return ""


func _partner_default() -> String:
	if sim == null:
		return ""
	if sim.has_method("get_partner_targets"):
		var t = sim.get_partner_targets(viewer_side)
		if t is Array and not (t as Array).is_empty():
			return str((t as Array)[0])
	return ""


func _bench_units() -> Array:
	var out: Array = []
	if sim == null:
		return out
	for unit in sim.get_bench_units(viewer_side):
		if unit != null and unit.is_alive() and not bool(_ug(unit, "is_partner", false)):
			out.append(unit)
	return out


func _card_title_ref(card: Dictionary) -> Dictionary:
	if str(card.get("kind", "")) == "signature":
		return _move_ref(str(card.get("move_id", "")))
	return BattleText.card_ref(str(card.get("def_id", "")), _cfg())


# Partner cooldowns include the shortest time left.
func _short_ref(reason: String) -> Dictionary:
	if reason == "":
		return {}
	if reason == "partner_cooldown":
		return BattleText.loc_ref("battle.short.partner_cooldown", {"seconds": ceili(_min_partner_cooldown())})
	if reason == "swap_cooldown":
		return BattleText.loc_ref("battle.short.swap_cooldown", {"seconds": maxi(1, ceili(_swap_cooldown_left()))})
	if reason == "fainted":
		return BattleText.loc_ref("battle.chip.fainted")
	if REASONS.has(reason):
		return BattleText.loc_ref("battle.short.%s" % reason)
	return BattleText.loc_ref("battle.short.unavailable")


func _min_partner_cooldown() -> float:
	var best := 0.0
	for uid in _team_ids(viewer_side):
		var u = _units().get(uid)
		if u == null or not u.is_alive():
			continue
		var cd: float = float(_ug(u, "partner_cooldown", 0.0))
		if cd > 0.0 and (best <= 0.0 or cd < best):
			best = cd
	return best


func _team_ids(side: String) -> Array:
	var teams = _sim_get("teams", {})
	return (teams as Dictionary).get(side, []) if teams is Dictionary else []


# Playability is tested with a probe target: an opposing unit's position for ultimates, the default target otherwise.
func _card_info(card: Dictionary) -> Dictionary:
	var probe: Dictionary = {}
	var kind: String = str(card["kind"])
	if kind == "signature":
		var foe = sim.get_active_unit(_rival_side()) if sim != null else null
		var me = _units().get(str(card.get("unit_id", "")))
		var pt: Vector2 = Vector2(240, 288)
		if foe != null:
			pt = _vec(foe.position)
		elif me != null:
			pt = _vec(me.position)
		probe = {"point": pt}
	var check := _can_play(card, probe)
	var reason: String = str(check.get("reason", ""))
	var ok: bool = bool(check.get("ok", false))
	var status_ref: Dictionary = {}
	if kind == "signature" and _auto_unlocked(str(card.get("unit_id", ""))):
		var left := _auto_left(str(card.get("unit_id", "")))
		if left > 0.0:
			status_ref = BattleText.loc_ref("battle.card.auto_in", {"seconds": "%.1f" % left})
		elif left == 0.0:
			status_ref = BattleText.loc_ref("battle.card.auto")
	var short_ref := _short_ref(reason)
	if reason == "insufficient_pokeballs":
		var missing := maxi(1, _cost_of(card) - int(_side_state(viewer_side).get("pokeballs", 0)))
		short_ref = BattleText.loc_ref("battle.short.need_balls", {"count": missing})
	return {"ok": ok, "reason": reason, "short_ref": short_ref, "cost": _cost_of(card), "status_ref": status_ref}


func _target_block_ref(card: Dictionary, unit_id: String, reason: String) -> Dictionary:
	var u = _units().get(unit_id)
	if u != null and not u.is_alive():
		return BattleText.loc_ref("battle.chip.fainted")
	if u != null and bool(_ug(u, "is_partner", false)):
		return BattleText.loc_ref("battle.chip.assisting")
	if str(card["kind"]) == "partner":
		var cd: float = float(_ug(u, "partner_cooldown", 0.0))
		if cd > 0.0:
			return BattleText.loc_ref("battle.chip.cooldown", {"seconds": ceili(cd)})
	if reason == "max_stage":
		return BattleText.loc_ref("battle.chip.max")
	return _short_ref(reason)


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


# --- Coordinates (from ArenaView, or the same rules without one) ---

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


# --- Card slots ---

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


# The core names it "<side>_swap".
func _is_fixed_swap_id(card_id: String) -> bool:
	return card_id == "%s_swap" % viewer_side


func _is_fixed_swap(card: Dictionary) -> bool:
	return str(card.get("kind", "")) == "swap" and str(card.get("card_id", "")) == "%s_swap" % viewer_side


func _has_fixed_swap(hand: Array) -> bool:
	for c in hand:
		if _is_fixed_swap(c as Dictionary):
			return true
	return false


# Without the permanent swap card and ultimates.
func _random_hand_count() -> int:
	var st := _side_state(viewer_side)
	if st.has("random_hand_count"):
		return int(st["random_hand_count"])
	var n := 0
	for c in _hand():
		var cd: Dictionary = c
		if str(cd.get("kind", "")) != "signature" and not _is_fixed_swap(cd):
			n += 1
	return n


func _swap_cooldown_left() -> float:
	var st := _side_state(viewer_side)
	return float(st.get("swap_cooldown", st.get("swap_cooldown_left", 0.0)))


func _mini_rect(i: int) -> Rect2:
	var s: float = _scale
	var sig := get_signature_slot_rect()
	return Rect2(sig.end.x - MINI_W * s * float(i + 1) - 8.0 * s * float(i), sig.position.y - MINI_H * s - 8.0 * s, MINI_W * s, MINI_H * s)


# [{unit_id, creature_id, stage, ok, reason, next_stage?, move_id?}] from sim.card_targets.
# Without that method: swap lists living bench members, partner every non-active member, shield and evolve the active unit,
# signature its owner.
func _card_targets(card: Dictionary) -> Array:
	var cid: String = str(card.get("card_id", ""))
	var kind: String = str(card.get("kind", ""))
	var cache_key := "targets:" + cid
	if _frame_cache_on and cid != "" and _frame_cache.has(cache_key):
		return _frame_cache[cache_key]
	var out := _card_targets_uncached(card, cid, kind)
	if _frame_cache_on and cid != "":
		_frame_cache[cache_key] = out
	return out


func _card_targets_uncached(card: Dictionary, cid: String, kind: String) -> Array:
	if sim != null and cid != "" and sim.has_method("card_targets"):
		var t = sim.card_targets(viewer_side, cid)
		if t is Array:
			return t
	var units_list: Array = []
	match kind:
		"swap":
			units_list = _bench_units()
		"partner":
			for uid in _team_ids(viewer_side):
				if str(uid) == _active_id(viewer_side):
					continue
				var u = _units().get(str(uid))
				if u != null:
					units_list.append(u)
		"shield", "evolve":
			var a = sim.get_active_unit(viewer_side) if sim != null else null
			if a != null:
				units_list = [a]
		"signature":
			var o = _units().get(str(card.get("unit_id", "")))
			if o != null:
				units_list = [o]
	var out: Array = []
	for u in units_list:
		var uid: String = str(u.id)
		var check := {"ok": true, "reason": ""}
		if cid != "":
			check = _can_play(card, {"point": _vec(u.position)} if kind == "signature" else {"unit_id": uid})
		var st := _unit_stage(u)
		var e := {"unit_id": uid, "creature_id": str(u.creature_id), "stage": st.x, "ok": bool(check.get("ok", false)), "reason": str(check.get("reason", ""))}
		if kind == "evolve":
			e["next_stage"] = mini(st.x + 1, st.y)
		if kind == "signature":
			e["move_id"] = str(card.get("move_id", ""))
		out.append(e)
	return out


# Portraits on the card: bench members for swap and partner, the active unit for shield and evolve.
func _face_targets(card: Dictionary) -> Array:
	var kind: String = str(card.get("kind", ""))
	var out: Array = []
	for t in _card_targets(card):
		var e: Dictionary = t
		match kind:
			"swap", "partner":
				var u = _units().get(str(e["unit_id"]))
				if u != null and u.is_alive() and not BLOCKING_REASONS.has(str(e.get("reason", ""))):
					out.append(e)
			"shield", "evolve":
				out.append(e)
	return out


func _target_names_ref(card: Dictionary) -> Dictionary:
	var parts: Array = []
	for t in _face_targets(card):
		var uid := str((t as Dictionary)["unit_id"])
		var name := BattleText.resolve(_unit_ref(uid))
		if str(card.get("kind", "")) == "partner":
			var effect := _partner_profile_ref(uid)
			if not effect.is_empty():
				name += " · " + BattleText.resolve(effect)
		parts.append(name)
	if parts.is_empty():
		return BattleText.loc_ref("battle.tip.no_names")
	return {"content": "", "fb": Loc.t("battle.tip.list_sep").join(PackedStringArray(parts))}


# Names the outcome of dropping on this target.
func _target_text_ref(card: Dictionary, uid: String) -> Dictionary:
	match str(card.get("kind", "")):
		"swap":
			return BattleText.loc_ref("battle.hint.swap_to", {"name": _unit_ref(uid)})
		"partner":
			var effect := _partner_profile_desc_ref(uid)
			if not effect.is_empty():
				return BattleText.loc_ref("battle.hint.partner_profile_to", {"name": _unit_ref(uid), "effect": effect})
			return BattleText.loc_ref("battle.hint.partner_to", {"name": _unit_ref(uid)})
		"evolve":
			return BattleText.loc_ref("battle.hint.evolve_to", {"from": _unit_ref(uid), "to": BattleText.next_form_ref(_units().get(uid), _cfg())})
		"shield":
			return BattleText.loc_ref("battle.hint.shield_to", {"card": BattleText.card_ref("shield", _cfg()), "name": _unit_ref(uid)})
	return {}


func _partner_profile_ref(uid: String) -> Dictionary:
	var unit = _units().get(uid)
	if unit == null:
		return {}
	var support := _cfg_section("partner_support")
	var forms: Dictionary = support.get("forms", {})
	var profile_id := str(forms.get(str(_ug(unit, "form_id", "")), ""))
	return BattleText.loc_ref("partner.%s" % profile_id) if profile_id != "" else {}


func _partner_profile_desc_ref(uid: String) -> Dictionary:
	var profile := _partner_profile_ref(uid)
	if profile.is_empty():
		return {}
	return BattleText.loc_ref(str(profile["loc"]) + ".desc")


func _card_face_name_ref(card: Dictionary) -> Dictionary:
	if str(card.get("kind", "")) == "signature":
		return _move_ref(str(card.get("move_id", "")))
	return BattleText.card_short_ref(str(card.get("def_id", card.get("kind", ""))), _cfg())


func _card_effect_ref(card: Dictionary) -> Dictionary:
	var cards := _cfg_section("cards")
	match str(card.get("kind", "")):
		"swap":
			if _is_fixed_swap(card):
				return BattleText.loc_ref("battle.card.effect.swap_fixed", {"cost": _cost_of(card)})
			return BattleText.loc_ref("battle.card.effect.swap")
		"shield":
			var def: Dictionary = cards.get("shield", {})
			return BattleText.loc_ref("battle.card.effect.shield", {"pct": roundi(float(def.get("damage_reduction", 0.4)) * 100.0), "seconds": roundi(float(def.get("duration", 2.0)))})
		"partner":
			var pdef: Dictionary = cards.get("partner", {})
			return BattleText.loc_ref("battle.card.effect.partner", {"seconds": roundi(float(pdef.get("duration", 5.0)))})
		"evolve":
			return BattleText.loc_ref("battle.card.effect.evolve")
		"signature":
			var m := _move_def(str(card.get("move_id", "")))
			if str(m.get("ultimate_pattern", "")) == "healing":
				return BattleText.loc_ref("battle.card.effect.signature_healing")
			if str(m.get("ultimate_pattern", "")) == "rage":
				return BattleText.loc_ref("battle.card.effect.signature_rage")
			return BattleText.loc_ref("battle.card.effect.signature_line" if str(m.get("shape", "")) == "line" else "battle.card.effect.signature_circle")
	return {}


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
	var cw: float = minf((CHIP_W_SINGLE if n == 1 else CHIP_W) * s, (size.x - PAD * s * 2.0 - gap * float(n - 1)) / float(n))
	var total: float = cw * float(n) + gap * float(n - 1)
	var x0: float = (size.x - total) * 0.5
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


func _strip_top() -> float:
	return _field_rect.end.y - (CHIP_H + 16.0) * _scale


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
	_draw_top(w)
	if _team_mode():
		_draw_info_drawer()
	if _banner != "":
		_draw_banner(w)
	_draw_bottom(w, h)
	if not _armed_card.is_empty() and not is_dragging():
		var armed_rect := get_card_rect(str(_armed_card.get("card_id", "")))
		if armed_rect.size != Vector2.ZERO:
			draw_rect(armed_rect.grow(3.0 * _scale), KIND_COLORS.get(str(_armed_card.get("kind", "")), GOLD), false, 4.0 * _scale)
		for chip in _strip_chips(_armed_card):
			_draw_chip(chip, str(_armed_card.get("kind", "")), false)
	if is_dragging():
		_draw_drag_layer()
	if not _tip.is_empty():
		_draw_tip(w)
	if _overlay_visible:
		_draw_overlay(w, h)
	if _vs_left > 0.0:
		_draw_vs_intro(w, h)
		return
	if not (_overlay_visible and (_report_open or not get_result_awards().is_empty())):
		_draw_gear()


func _draw_top(w: float) -> void:
	var k: float = _scale
	var ticker_height := BattleTicker.height_for(size)
	var band := Rect2(0.0, ticker_height, w, _field_rect.position.y - ticker_height)
	draw_rect(band, BAND)
	draw_line(Vector2(0.0, band.end.y), Vector2(w, band.end.y), PANEL_EDGE, 2.0 * k)
	if _team_mode():
		var alive := _alive_by_relation()
		for group in 2:
			var count: int = alive.x if group == 0 else alive.y
			var x: float = 32.0 * k if group == 0 else w - 130.0 * k
			for i in mini(count, 6):
				_draw_ball(Vector2(x + float(i) * 19.0 * k, ticker_height + 27.0 * k), 7.0 * k, 1.0, false)
			if count > 6:
				_text(str(count), Vector2(x + 113.0 * k, ticker_height + 34.0 * k), 18.0 * k, WHITE, 0, 24.0 * k)
	else:
		var cards := _player_cards()
		for side in cards:
			var r: Rect2 = cards[side]
			var rel := _rel(str(side))
			var accent: Color = TeamView.relation_color(rel)
			var tag := BattleText.resolve(TeamView.tag_ref(sim, viewer_side, str(side)))
			_text(tag, Vector2(r.position.x + 6.0 * k, r.position.y + 25.0 * k), 20.0 * k, accent, 0, r.size.x * 0.45)
			for e in _team_dot_centers(str(side), r):
				if rel == "enemy":
					var unit = _units().get(str(e["unit_id"]))
					_draw_ball(e["center"], 8.5 * k, 1.0 if unit != null and unit.is_alive() else 0.0, false)
				else:
					_draw_team_dot(e, str(side), accent)
	var limit: float = _time_limit()
	var elapsed: float = _sim_elapsed()
	var remaining: float = maxf(0.0, limit - elapsed) if limit > 0.0 else elapsed
	var shown_sec: int = ceili(remaining) if limit > 0.0 else int(elapsed)
	var timer_rect := _top_timer_rect()
	draw_rect(timer_rect, BASE)
	draw_rect(timer_rect, PANEL_EDGE, false, 2.0 * k)
	_text("%02d:%02d" % [int(shown_sec / 60.0), shown_sec % 60], Vector2(timer_rect.get_center().x, timer_rect.end.y - 8.0 * k), 22.0 * k, GOLD if limit > 0.0 and remaining <= 30.0 else WHITE, 1, timer_rect.size.x - 6.0 * k)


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


func _draw_info_drawer() -> void:
	var s: float = _scale
	if _info_open:
		var panel := _info_panel_rect()
		draw_rect(panel, Color(0.04, 0.09, 0.11, 0.94))
		draw_rect(panel, PANEL_EDGE, false, 2.0 * s)
		var cards := _player_cards()
		for side in cards:
			_draw_compact_card(cards[side], str(side))
		for ping_kind in _team_ping_rects():
			var ping_rect: Rect2 = _team_ping_rects()[ping_kind]
			draw_rect(ping_rect, BUTTON_BG)
			draw_rect(ping_rect, TeamView.MATE, false, 2.0 * s)
			_text(Loc.t("battle.ping." + str(ping_kind)), Vector2(ping_rect.get_center().x, ping_rect.end.y - 14.0 * s), 22.0 * s, WHITE, 1, ping_rect.size.x - 8.0 * s)
	var button := _info_toggle_rect()
	if not _info_open:
		draw_rect(button, Color(0.04, 0.09, 0.11, 0.88))
		draw_rect(button, PANEL_EDGE, false, 2.0 * s)
	var cy := button.get_center()
	var dir := -1.0 if _info_open else 1.0
	var arrow := PackedVector2Array([cy + Vector2(-5.0 * dir, -10.0) * s, cy + Vector2(6.0 * dir, 0.0), cy + Vector2(-5.0 * dir, 10.0) * s])
	for i in 2:
		draw_line(arrow[i], arrow[i + 1], GOLD, 3.0 * s, true)


func _draw_status_card(rect: Rect2, side: String, label: String, accent: Color) -> void:
	var s: float = _scale
	draw_rect(rect, CARD)
	var hit: bool = _clock < float(_hit_flash_until.get(side, -1.0))
	var edge := RED if hit else PANEL_EDGE
	var alert: bool = _clock < float(_alert_until.get(side, -1.0))
	if alert and int(_clock * 8.0) % 2 == 0:
		edge = ALERT
	# The YOU card is a drop target too, so highlight it.
	if side == viewer_side and is_dragging():
		var kind: String = str((_press["card"] as Dictionary)["kind"])
		if kind != "signature":
			var over := str(_hover_target.get("where", "")) == "status"
			edge = KIND_COLORS.get(kind, WHITE) if not over else WHITE
	draw_rect(rect, edge, false, 2.0 * s if edge == PANEL_EDGE else 4.0 * s)
	draw_rect(Rect2(rect.position, Vector2(8.0 * s, rect.size.y)), accent)
	var x: float = rect.position.x + 20.0 * s
	var y: float = rect.position.y
	var inner_w: float = rect.size.x - 36.0 * s
	var dots := _team_dot_centers(side, rect)
	var dots_left: float = rect.end.x - 20.0 * s
	if not dots.is_empty():
		dots_left = ((dots[0] as Dictionary)["center"] as Vector2).x - 14.0 * s
	_text(label, Vector2(x, y + 24.0 * s), 21.0 * s, accent, 0, maxf(10.0, dots_left - x - 4.0 * s))
	for e in dots:
		_draw_team_dot(e, side, accent)

	var unit = _display_unit(side)
	var name_text := "---"
	var hp := 0
	var max_hp := 1
	if unit != null:
		name_text = BattleText.resolve(_unit_ref(str(unit.id)))
		hp = maxi(0, int(unit.hp))
		max_hp = maxi(1, int(unit.max_hp))
	# Status icons of the active unit, to the right of its name.
	var strips: Dictionary = {"active": [], "partner": []}
	var strip_w: float = 0.0
	if unit != null:
		strip_w = _draw_status_strip(rect.end.x - 12.0 * s, y + 47.0 * s, unit, inner_w * 0.5, Color(0, 0, 0, 0), strips["active"])
	_text(name_text, Vector2(x, y + 56.0 * s), 27.0 * s, WHITE, 0, inner_w - strip_w - 6.0 * s)

	var bar := Rect2(x, y + 66.0 * s, inner_w, 18.0 * s)
	draw_rect(bar, BAR_BG)
	var actual: float = float(hp) / float(max_hp)
	var shown: float = clampf(float(_shown_hp.get(side, actual)), 0.0, 1.0)
	var inner := Rect2(bar.position + Vector2(2.0, 2.0) * s, bar.size - Vector2(4.0, 4.0) * s)
	if shown > actual:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * shown, inner.size.y)), Color(WHITE, 0.55))
	var hp_color := GREEN
	if actual <= 0.2:
		hp_color = RED
	elif actual <= 0.5:
		hp_color = GOLD
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), inner.size.y)), hp_color)
	if unit != null and float(_ug(unit, "shield_time_left", 0.0)) > 0.0:
		draw_rect(bar.grow(2.0 * s), KIND_COLORS["shield"], false, 2.0 * s)
	# Bottom row: HP on the left, partner time on the right.
	var pid := _partner_id(side)
	var pu = _units().get(pid) if pid != "" else null
	var right_w := 0.0
	if pu != null:
		var ptxt := Loc.t("battle.hud.partner_time", {"seconds": ceili(float(_ug(pu, "partner_time_left", 0.0)))})
		right_w = _text(ptxt, Vector2(rect.end.x - 12.0 * s, y + 106.0 * s), 20.0 * s, PARTNER_COLOR, 2, inner_w * 0.55)
		# The partner's own statuses, outlined in the partner colour.
		right_w += _draw_status_strip(rect.end.x - 12.0 * s - right_w - 6.0 * s, y + 99.0 * s, pu, inner_w * 0.22, PARTNER_COLOR, strips["partner"]) + 6.0 * s
	_status_strips[side] = strips
	_text(Loc.t("battle.hud.hp", {"hp": hp, "max": max_hp}), Vector2(x, y + 106.0 * s), 21.0 * s, WHITE, 0, inner_w - right_w - 8.0 * s)


# 2v2 card: relation bar, portrait with player tag, name and stage stars, team dots, HP bar, and the ball count for others.
func _draw_compact_card(rect: Rect2, side: String) -> void:
	var s: float = _scale
	var rel := _rel(side)
	var accent := TeamView.relation_color(rel)
	draw_rect(rect, CARD)
	var edge := PANEL_EDGE
	if _clock < float(_hit_flash_until.get(side, -1.0)):
		edge = RED
	if _clock < float(_alert_until.get(side, -1.0)) and int(_clock * 8.0) % 2 == 0:
		edge = ALERT
	if is_dragging() and str((_press["card"] as Dictionary)["kind"]) != "signature":
		if rel == "self":
			edge = KIND_COLORS.get(str((_press["card"] as Dictionary)["kind"]), WHITE) if str(_hover_target.get("where", "")) != "status" else WHITE
		elif rel == "mate" and str(_hover_target.get("where", "")) == "mate" and rect.has_point(_press["pos"]):
			edge = RED
	draw_rect(rect, edge, false, 2.0 * s if edge == PANEL_EDGE else 4.0 * s)
	draw_rect(Rect2(rect.position, Vector2(6.0 * s, rect.size.y)), accent)
	var unit = _display_unit(side)
	var alive: bool = unit != null and unit.is_alive()
	var st := _unit_stage(unit)
	var av_r: float = 20.0 * s
	var av_c := Vector2(rect.position.x + 34.0 * s, rect.position.y + 25.0 * s)
	if unit != null:
		_draw_avatar(av_c, av_r, str(unit.creature_id), st.x, accent, not alive)
	else:
		draw_circle(av_c, av_r, BAR_BG)
	# The player tag overlaps the bottom of the portrait.
	var tag := BattleText.resolve(TeamView.tag_ref(sim, viewer_side, side))
	var tag_h: float = 22.0 * s
	var tag_w: float = 58.0 * s
	var tag_r := Rect2(av_c.x - tag_w * 0.5, rect.end.y - tag_h - 2.0 * s, tag_w, tag_h)
	draw_rect(tag_r, Color(accent.darkened(0.55), 0.95))
	draw_rect(tag_r, accent, false, 1.5 * s)
	_text(tag, Vector2(tag_r.get_center().x, tag_r.end.y - 5.0 * s), 20.0 * s, accent.lightened(0.4), 1, tag_w - 4.0 * s)
	var dots := _team_dot_centers(side, rect)
	var dots_left: float = rect.end.x - 12.0 * s
	if not dots.is_empty():
		dots_left = ((dots[0] as Dictionary)["center"] as Vector2).x - 12.0 * s
	for e in dots:
		_draw_team_dot(e, side, accent)
	var x: float = rect.position.x + 62.0 * s
	var name_text := BattleText.resolve(_unit_ref(str(unit.id))) if unit != null else "---"
	_text(name_text, Vector2(x, rect.position.y + 24.0 * s), 22.0 * s, WHITE if alive else MUTED, 0, maxf(10.0, dots_left - x - 6.0 * s))
	# Other players' ball counts are public.
	var res_w: float = 0.0
	if rel != "self":
		var balls: int = int(_side_state(side).get("pokeballs", 0))
		res_w = 50.0 * s
		var bc := Vector2(rect.end.x - res_w + 10.0 * s, rect.position.y + 48.0 * s)
		_draw_ball(bc, 8.0 * s, 1.0, false)
		_text(str(balls), Vector2(bc.x + 13.0 * s, bc.y + 7.0 * s), 20.0 * s, GOLD, 0, res_w - 26.0 * s)
	var hp := 0
	var max_hp := 1
	if unit != null:
		hp = maxi(0, int(unit.hp))
		max_hp = maxi(1, int(unit.max_hp))
	var bar := Rect2(x, rect.position.y + 36.0 * s, rect.end.x - x - res_w - 10.0 * s, 24.0 * s)
	draw_rect(bar, BAR_BG)
	var actual: float = float(hp) / float(max_hp)
	var shown: float = clampf(float(_shown_hp.get(side, actual)), 0.0, 1.0)
	var inner := Rect2(bar.position + Vector2(2.0, 2.0) * s, bar.size - Vector2(4.0, 4.0) * s)
	if shown > actual:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * shown, inner.size.y)), Color(WHITE, 0.45))
	# White numbers go on top, so darken the fill for contrast.
	var hp_color := GREEN if actual > 0.5 else (GOLD if actual > 0.2 else RED)
	var shielded := unit != null and float(_ug(unit, "shield_time_left", 0.0)) > 0.0
	if shielded:
		hp_color = KIND_COLORS["shield"]
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), inner.size.y)), hp_color.darkened(0.45))
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * minf(actual, shown), 3.0 * s)), hp_color)
	if shielded:
		draw_rect(bar.grow(2.0 * s), KIND_COLORS["shield"], false, 2.0 * s)
	_text_outlined(Loc.t("battle.hud.hp", {"hp": hp, "max": max_hp}), Vector2(bar.get_center().x, bar.end.y - 5.0 * s), 20.0 * s, WHITE, bar.size.x - 8.0 * s)


# Right-aligned status icons. A transparent ring marks the active unit; partners pass their colour.
# Statuses that do not fit are left out here, because the row over the unit's head shows them all.
# Drawn items are appended to `out`. Returns the width used.
func _draw_status_strip(right_x: float, cy: float, unit, max_w: float, ring: Color, out: Array) -> float:
	var raw = _ug(unit, "statuses", {})
	var sts := VfxLibrary.normalize_statuses(raw, _ug(unit, "status_stacks", null))
	if sts.is_empty():
		return 0.0
	var entries: Array = VfxLibrary.status_entries(sts, _cfg_section("statuses"))
	var s: float = _scale
	var r: float = 9.0 * s
	var px: int = maxi(_min_local_px(), roundi(18.0 * s))
	var gap: float = 5.0 * s
	var x: float = right_x
	var used := 0.0
	for e in entries:
		var ed: Dictionary = e
		var secs: int = ceili(maxf(0.0, float(ed["time_left"])))
		var st: int = int(ed["stacks"])
		var txt := ("×%d " % st if st > 1 else "") + str(secs)
		var tw: float = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var w: float = r * 2.0 + 2.0 * s + tw
		if used + w > max_w:
			break
		var left: float = x - w
		var ic := Vector2(left + r, cy)
		if ring.a > 0.0:
			draw_arc(ic, r + 2.5 * s, 0.0, TAU, 20, ring, 2.0 * s, true)
		UnitView.draw_status_icon(self, ic, str(ed["category"]), r, 1.0, float(ed["time_left"]))
		_note_px(px)
		var col: Color = UnitView.CATEGORY_COLORS.get(str(ed["category"]), WHITE)
		BattleText.draw_text(self, _font, Vector2(left + r * 2.0 + 2.0 * s, cy + float(px) * 0.36), txt, px, col.lightened(0.3))
		out.append({"id": str(ed["id"]), "category": str(ed["category"]), "stacks": st, "seconds": secs, "text": txt, "rect": Rect2(left, cy - r, w, r * 2.0)})
		used += w + gap
		x = left - gap
	return maxf(0.0, used - gap)


# Last frame of the 1v1 card: {active: [{id, category, stacks, seconds, text, rect}], partner: [...]}
func get_status_strip(side: String) -> Dictionary:
	return _status_strips.get(side, {"active": [], "partner": []})


# Badges drawn in the last frame: [{where, unit_id, role, center, r}]
func get_role_badges() -> Array:
	return _role_badges


# At the lower right of a portrait; nothing is drawn without a role.
func _draw_unit_badge(where: String, unit, c: Vector2, r: float, alpha: float = 1.0) -> void:
	if unit == null:
		return
	var role: String = str(_ug(unit, "role", ""))
	if role == "":
		return
	RoleBadge.draw(self, c, role, r, alpha)
	_role_badges.append({"where": where, "unit_id": str(unit.id), "role": role, "center": c, "r": r})


func _draw_stars(center_first: Vector2, stage: int, p_max: int, r: float) -> void:
	for i in p_max:
		var c := center_first + Vector2(float(i) * r * 2.4, 0.0)
		var pts := PackedVector2Array()
		for k in 10:
			var ang := -PI * 0.5 + PI * float(k) / 5.0
			var rad := r if k % 2 == 0 else r * 0.45
			pts.append(c + Vector2(cos(ang), sin(ang)) * rad)
		if i < stage:
			draw_colored_polygon(pts, GOLD)
		else:
			pts.append(pts[0])
			draw_polyline(pts, Color(DIM, 0.9), maxf(1.0, r * 0.18), true)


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


# On the field: solid with a white ring. Partner: partner colour with a time ring. Bench: grey, with a dark sector while
# recalled and cooling down. Fainted: hollow with a slash.
func _draw_team_dot(e: Dictionary, side: String, accent: Color) -> void:
	var s: float = _scale
	var uid: String = str(e["unit_id"])
	var center: Vector2 = e["center"]
	var unit = _units().get(uid)
	var alive: bool = unit != null and unit.is_alive()
	var r: float = (6.5 if _team_mode() else 8.5) * s
	if not alive:
		draw_arc(center, r, 0.0, TAU, 20, DIM, 2.0 * s, true)
		draw_line(center - Vector2(5.0, 5.0) * s, center + Vector2(5.0, 5.0) * s, DIM, 2.0 * s)
	elif uid == _active_id(side):
		draw_circle(center, r, accent)
		draw_arc(center, r + 2.5 * s, 0.0, TAU, 24, WHITE, 1.5 * s, true)
	elif bool(_ug(unit, "is_partner", false)) or uid == _partner_id(side):
		var total: float = float((_cfg_section("cards").get("partner", {}) as Dictionary).get("duration", 5.0))
		var frac: float = clampf(float(_ug(unit, "partner_time_left", 0.0)) / maxf(0.1, total), 0.0, 1.0)
		draw_circle(center, r + 4.0 * s, Color(PARTNER_COLOR, 0.2 + 0.1 * sin(_clock * 6.0)))
		draw_circle(center, r, PARTNER_COLOR)
		draw_arc(center, r + 3.0 * s, -PI * 0.5, -PI * 0.5 + TAU * frac, 24, WHITE, 2.0 * s, false)
	else:
		draw_circle(center, r, MUTED)
		var cd: float = float(_ug(unit, "partner_cooldown", 0.0))
		if cd > 0.0:
			var total_cd: float = maxf(0.1, float((_cfg_section("cards").get("partner", {}) as Dictionary).get("recall_cooldown", 18.0)))
			var frac2: float = clampf(cd / total_cd, 0.0, 1.0)
			var pts := PackedVector2Array([center])
			for k in 17:
				var ang := -PI * 0.5 + TAU * frac2 * float(k) / 16.0
				pts.append(center + Vector2(cos(ang), sin(ang)) * r)
			if frac2 > 0.02:
				draw_colored_polygon(pts, Color(0.1, 0.13, 0.16, 0.75))
		if side == viewer_side and is_dragging():
			var kind: String = str((_press["card"] as Dictionary)["kind"])
			if kind == "swap" or kind == "partner":
				draw_arc(center, r + 3.5 * s, 0.0, TAU, 24, KIND_COLORS[kind], 2.5 * s, true)


func _draw_banner(w: float) -> void:
	var s: float = _scale
	var r := Rect2(PAD * s, _field_rect.position.y + 8.0 * s, w - PAD * s * 2.0, 36.0 * s)
	draw_rect(r, Color(0.12, 0.09, 0.02, 0.92))
	draw_rect(r, GOLD, false, 2.0 * s)
	_text(_banner, Vector2(r.get_center().x, r.position.y + 25.0 * s), 21.0 * s, GOLD, 1, r.size.x - 16.0 * s)


func _draw_bottom(w: float, h: float) -> void:
	var s: float = _scale
	var pad: float = PAD * s
	var y0: float = _bottom_top()
	draw_rect(Rect2(0.0, y0, w, h - y0), PANEL)
	draw_line(Vector2(0.0, y0), Vector2(w, y0), PANEL_EDGE, 3.0 * s)

	# Resource row: balls (the next one fills as a sector), draw progress, hand count and settings.
	var st := _side_state(viewer_side)
	var balls: int = int(st.get("pokeballs", 0))
	var bmax: int = maxi(1, int((_cfg_section("resources").get("pokeballs", {}) as Dictionary).get("max", 5)))
	var bprog: float = clampf(float(st.get("pokeball_progress", 0.0)), 0.0, 1.0)
	var cy: float = y0 + RES_ROW_Y * s
	var r: float = 17.0 * s
	var flash: bool = _clock < _ball_flash_until
	for i in bmax:
		var c := Vector2(pad + r + float(i) * 40.0 * s, cy)
		if i < balls:
			_draw_ball(c, r, 1.0, flash and i == balls - 1)
		elif i == balls:
			_draw_ball(c, r, 0.0, false)
			if bprog > 0.0:
				draw_arc(c, r * 0.62, -PI * 0.5, -PI * 0.5 + TAU * bprog, 24, Color(GOLD, 0.9), r * 0.55, false)
		else:
			_draw_ball(c, r, 0.0, false)
	var bx: float = pad + float(bmax) * 40.0 * s
	_text("%d/%d" % [balls, bmax], Vector2(bx, cy + 9.0 * s), 24.0 * s, GOLD, 0, 60.0 * s)
	var gear := get_settings_button_rect()
	var terrain_id: String = str(_sim_get("terrain", "neutral"))
	var terrain_label := BattleText.t("battle.hud.field", {"field": BattleText.terrain_ref(terrain_id, _cfg())})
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
			_draw_empty_slot(rr, false, 0.0)
	var has_sig := false
	for e in slots:
		var d: Dictionary = e
		if bool(d["sig"]) and not bool(d["mini"]):
			has_sig = true
	if not has_sig and signature_slot_unlocked():
		_draw_signature_charging(get_signature_slot_rect())
	for e in slots:
		var d: Dictionary = e
		var card: Dictionary = d["card"]
		var cid: String = str(card["card_id"])
		var fixed: bool = str(card.get("kind", "")) != "signature"
		if _pending.has(cid) and not fixed:
			continue
		if is_dragging() and str((_press["card"] as Dictionary)["card_id"]) == cid:
			_draw_slot_hole(d["rect"])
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
			_draw_mini_card(rect, card)
		elif bool(d["sig"]):
			var u = _display_unit(viewer_side)
			if u != null and _unit_charge(u) < 1.0:
				_draw_signature_charging(rect)
			else:
				_draw_signature_card(rect, card, 1.0)
		else:
			# The permanent swap card only dims while its play is pending.
			_draw_card(rect, card, 0.6 if (fixed and _pending.has(cid)) else 1.0)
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


func _draw_empty_slot(r: Rect2, next: bool, prog: float) -> void:
	var s: float = _scale
	draw_rect(r, CARD_DARK)
	var col := Color(DIM, 0.6)
	var dash: float = 12.0 * s
	var x: float = r.position.x
	while x < r.end.x:
		var x1: float = minf(x + dash, r.end.x)
		draw_line(Vector2(x, r.position.y), Vector2(x1, r.position.y), col, 2.0 * s)
		draw_line(Vector2(x, r.end.y), Vector2(x1, r.end.y), col, 2.0 * s)
		x += dash * 2.0
	if next and prog > 0.0:
		# The next card fills from the bottom as it is drawn.
		var fh: float = r.size.y * prog
		draw_rect(Rect2(r.position.x, r.end.y - fh, r.size.x, fh), Color("8fd3ff", 0.12))
		_text("%d%%" % roundi(prog * 100.0), Vector2(r.get_center().x, r.get_center().y + 8.0 * s), 22.0 * s, Color(MUTED, 0.8), 1, r.size.x - 8.0 * s)


func _draw_slot_hole(r: Rect2) -> void:
	draw_rect(r, CARD_DARK)
	draw_rect(r, Color(DIM, 0.5), false, 2.0 * _scale)


func _card_accent(card: Dictionary) -> Color:
	var c: Color = KIND_COLORS.get(str(card["kind"]), MUTED)
	return c


# Rows on a base height of 180: cost and type icon, short name, one-line effect, target portraits.
# The last row shows the reason instead when the card cannot be played.
func _draw_card(rect: Rect2, card: Dictionary, alpha: float) -> void:
	var s: float = rect.size.y / CARD_H
	var info := _card_info(card)
	var ok: bool = bool(info["ok"])
	var accent := _card_accent(card)
	var a: float = alpha * (1.0 if ok else 0.55)
	var cid: String = str(card["card_id"])
	draw_rect(rect, Color(CARD, alpha))
	var edge := Color(accent, a)
	if _shake_start.has(cid):
		edge = RED
	draw_rect(rect, edge, false, 3.0 * s)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8.0 * s)), Color(accent, a))
	var fixed := str(card.get("kind", "")) != "signature"
	if fixed:
		# Permanent card: inner frame and a pin on the top bar.
		draw_rect(rect.grow(-6.0 * s), Color(accent, a * 0.6), false, 1.5 * s)
		draw_circle(Vector2(rect.get_center().x, rect.position.y + 4.0 * s), 4.0 * s, Color(WHITE, a))
	var icon_r: float = 15.0 * s
	_draw_cost(Vector2(rect.position.x + 16.0 * s, rect.position.y + 27.0 * s), int(info["cost"]), s, a, rect.size.x - 24.0 * s - icon_r * 2.0)
	_draw_glyph(str(card["kind"]), Vector2(rect.end.x - icon_r - 8.0 * s, rect.position.y + 28.0 * s), icon_r, Color(accent, a))
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 10.0 * s
	_text(BattleText.resolve(_card_face_name_ref(card)), Vector2(cx, rect.position.y + 66.0 * s), 24.0 * s, Color(WHITE, maxf(a, 0.7)), 1, mw)
	_text_box(BattleText.resolve(_card_effect_ref(card)), cx, rect.position.y + 72.0 * s, 50.0 * s, 20.0 * s, Color(PARTNER_COLOR if fixed else MUTED, maxf(a, 0.7)), mw)
	if not ok:
		var reason_text := BattleText.resolve(info["short_ref"])
		# "Need N more" does not fit in English on narrow screens. Use the short form; the tip still says how many are missing.
		if str(info["reason"]) == "insufficient_pokeballs" and not _fits_line(reason_text, mw):
			reason_text = BattleText.resolve(_short_ref("insufficient_pokeballs"))
		_text(reason_text, Vector2(cx, rect.position.y + 160.0 * s), 20.0 * s, RED if _shake_start.has(cid) else ORANGE, 1, mw)
	else:
		_draw_face_targets(Rect2(rect.position.x, rect.position.y + 124.0 * s, rect.size.x, 52.0 * s), card, s, a)


# At most two portraits; evolution shows current -> next form.
func _draw_face_targets(row: Rect2, card: Dictionary, s: float, a: float) -> void:
	var targets := _face_targets(card)
	if targets.is_empty():
		return
	var cy: float = row.get_center().y
	var cx: float = row.get_center().x
	var kind: String = str(card.get("kind", ""))
	var ring: Color = Color(_card_accent(card), a)
	if kind == "evolve":
		var e: Dictionary = targets[0]
		var r: float = 17.0 * s
		var st: int = int(e.get("stage", 1))
		var nxt: int = int(e.get("next_stage", st + 1))
		_draw_avatar(Vector2(cx - r - 9.0 * s, cy), r, str(e["creature_id"]), st, ring, false, a)
		BattleText.draw_arrow(self, Vector2(cx, cy), 14.0 * s, 20.0 * s, Color(WHITE, a))
		_draw_avatar(Vector2(cx + r + 9.0 * s, cy), r, str(e["creature_id"]), nxt, Color(GOLD, a), false, a)
		return
	var n: int = mini(2, targets.size())
	var r2: float = 19.0 * s
	var gap: float = 8.0 * s
	var total: float = r2 * 2.0 * float(n) + gap * float(n - 1)
	for i in n:
		var t: Dictionary = targets[i]
		var c := Vector2(cx - total * 0.5 + r2 + float(i) * (r2 * 2.0 + gap), cy)
		_draw_avatar(c, r2, str(t["creature_id"]), int(t.get("stage", 1)), ring, false, a)
		if kind == "swap" or kind == "partner":
			_draw_unit_badge("card_" + kind, _units().get(str(t.get("unit_id", ""))), c + Vector2(r2 * 0.74, r2 * 0.7), 7.0 * s, a)


# Cropped from the first idle frame facing down. Without a sprite library it is a dot in the placeholder colour.
func _draw_avatar(c: Vector2, r: float, creature_id: String, stage: int, ring: Color, dim: bool, alpha: float = 1.0) -> void:
	draw_circle(c, r, Color(0.07, 0.1, 0.13, alpha))
	var tex := _avatar_tex(creature_id, stage)
	var mod := Color(1, 1, 1, alpha * (0.4 if dim else 1.0))
	if tex != null:
		var src := _avatar_src(tex, "%s:%d" % [creature_id, stage])
		draw_texture_rect_region(tex, Rect2(c - Vector2(r, r) * 0.9, Vector2(r, r) * 1.8), src, mod)
	else:
		var cr: Dictionary = _cfg_section("creatures").get(creature_id, {})
		var col := Color.from_string(str(cr.get("placeholder_color", "c4ced5")), MUTED)
		draw_circle(c, r * 0.62, Color(col.darkened(0.5) if dim else col, alpha))
	draw_arc(c, r, 0.0, TAU, 28, ring, maxf(1.5, r * 0.12), true)


# Square around the opaque pixels, so small and large creatures both fill the circle. Without readable pixels it is the
# central 62% of the frame.
func _avatar_src(tex: Texture2D, key: String) -> Rect2:
	var ts: Vector2 = tex.get_size()
	var side_len: float = minf(ts.x, ts.y) * 0.62
	var fallback := Rect2((ts.x - side_len) * 0.5, (ts.y - side_len) * 0.5 - ts.y * 0.04, side_len, side_len)
	if _avatar_crop.has(key):
		var cached: Rect2 = _avatar_crop[key]
		return cached if cached.size.x > 0.0 else fallback
	var crop := Rect2()
	var img: Image = tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed():
			img.decompress()
		var used: Rect2i = img.get_used_rect()
		if used.size.x >= 4 and used.size.y >= 4:
			# Slightly larger than the longer side and moved up, because the head is the recognisable part.
			var side2: float = minf(maxf(float(used.size.x), float(used.size.y)) * 1.08, minf(ts.x, ts.y))
			var cx: float = float(used.position.x) + float(used.size.x) * 0.5
			var cy: float = float(used.position.y) + minf(float(used.size.y) * 0.5, side2 * 0.5)
			crop = Rect2(clampf(cx - side2 * 0.5, 0.0, ts.x - side2), clampf(cy - side2 * 0.5, 0.0, ts.y - side2), side2, side2)
	_avatar_crop[key] = crop
	return crop if crop.size.x > 0.0 else fallback


func _avatar_tex(creature_id: String, stage: int) -> Texture2D:
	var key := "%s:%d" % [creature_id, stage]
	if _avatar_cache.has(key):
		return _avatar_cache[key]
	var tex: Texture2D = null
	var lib = _arena_view.get("sprites") if _arena_view != null else null
	var cr: Dictionary = _cfg_section("creatures").get(creature_id, {})
	if lib != null and not cr.is_empty():
		var c2: Dictionary = cr
		var stages: Array = (cr.get("evolution", {}) as Dictionary).get("stages", [])
		if stage >= 2 and stage <= stages.size() and stages[stage - 1] is Dictionary:
			var sd: String = str((stages[stage - 1] as Dictionary).get("sprite_dir", ""))
			if sd != "":
				c2 = cr.duplicate()
				c2["sprite_dir"] = sd
		var sset = lib.get_for_creature(c2)
		if sset != null:
			var anim = sset.get_anim("idle")
			if anim != null:
				tex = anim.get_frame(0, 0.0, true)
	# Do not cache a miss while the sprite library is not available yet.
	if tex != null or _arena_view != null:
		_avatar_cache[key] = tex
	return tex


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


# Ready ultimate: owner, ready ring (a countdown ring once it fires by itself), move name, effect and status line.
func _draw_signature_card(rect: Rect2, card: Dictionary, alpha: float) -> void:
	var s: float = rect.size.y / CARD_H
	var info := _card_info(card)
	var ok: bool = bool(info["ok"])
	var status_ref: Dictionary = info["status_ref"]
	var auto_on: bool = not status_ref.is_empty()
	# Automatic casts are free, so a lack of balls does not dim the card.
	var lively: bool = ok or (auto_on and str(info["reason"]) == "insufficient_pokeballs")
	var a: float = alpha * (1.0 if lively else 0.6)
	var cid: String = str(card["card_id"])
	if lively:
		var pulse: float = 0.5 + 0.5 * sin(_clock * (10.0 if auto_on else 6.0))
		for k in 3:
			draw_rect(rect.grow((4.0 + 4.0 * float(k)) * s), Color(GOLD, (0.35 - 0.1 * float(k)) * (0.5 + 0.5 * pulse) * alpha), false, 3.0 * s)
		var fresh: float = clampf(1.0 - (_clock - _sig_ready_at) / 0.6, 0.0, 1.0)
		if fresh > 0.0:
			draw_rect(rect.grow(16.0 * s * fresh), Color(WHITE, 0.6 * fresh), false, 4.0 * s)
	draw_rect(rect, Color(Color("332c18"), alpha))
	draw_rect(rect, RED if _shake_start.has(cid) else Color(GOLD, a), false, 3.0 * s)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 8.0 * s)), Color(GOLD, a))
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 12.0 * s
	var cost_w := _draw_cost_right(Vector2(rect.end.x - 12.0 * s, rect.position.y + 26.0 * s), int(info["cost"]), s * 0.9, a)
	_text(BattleText.resolve(_unit_ref(str(card.get("unit_id", "")))), Vector2(rect.position.x + 10.0 * s, rect.position.y + 32.0 * s), 20.0 * s, Color(MUTED, maxf(a, 0.7)), 0, rect.size.x - 26.0 * s - cost_w)
	var rc := Vector2(cx, rect.position.y + 70.0 * s)
	var ring_r: float = 26.0 * s
	if auto_on:
		var left := _auto_left(str(card.get("unit_id", "")))
		var frac: float = clampf(left / maxf(0.1, _auto_window()), 0.0, 1.0)
		draw_arc(rc, ring_r, 0.0, TAU, 40, Color(GOLD, 0.35 * a), 6.0 * s, true)
		draw_arc(rc, ring_r, -PI * 0.5, -PI * 0.5 + TAU * frac, 40, Color(WHITE, a), 6.0 * s, false)
	else:
		draw_arc(rc, ring_r, 0.0, TAU, 40, Color(GOLD, a), 6.0 * s, true)
	_draw_glyph("signature", rc, 16.0 * s, Color(WHITE, a))
	_text(BattleText.resolve(_move_ref(str(card.get("move_id", "")))), Vector2(cx, rect.position.y + 124.0 * s), 22.0 * s, Color(GOLD.lightened(0.3), maxf(a, 0.75)), 1, mw)
	_text(BattleText.resolve(_card_effect_ref(card)), Vector2(cx, rect.position.y + 149.0 * s), 20.0 * s, Color(MUTED, maxf(a, 0.7)), 1, mw)
	if auto_on:
		var blink := int(_clock * 4.0) % 2 == 0
		_text(BattleText.resolve(status_ref), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, WHITE if blink else GOLD, 1, mw)
	elif ok:
		_text(Loc.t("battle.sig.ready"), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, GREEN, 1, mw)
	else:
		_text(BattleText.resolve(info["short_ref"]), Vector2(cx, rect.position.y + 174.0 * s), 20.0 * s, RED if _shake_start.has(cid) else ORANGE, 1, mw)


# The ultimate is still charging: active creature, move name, progress ring and seconds left.
func _draw_signature_charging(rect: Rect2) -> void:
	var s: float = rect.size.y / CARD_H
	draw_rect(rect, CARD_DARK)
	draw_rect(rect, Color(GOLD, 0.45), false, 2.0 * s)
	var u = _display_unit(viewer_side)
	if u == null:
		return
	var cx: float = rect.get_center().x
	var mw: float = rect.size.x - 12.0 * s
	_text(BattleText.resolve(_unit_ref(str(u.id))), Vector2(rect.position.x + 10.0 * s, rect.position.y + 32.0 * s), 20.0 * s, MUTED, 0, rect.size.x - 20.0 * s)
	var charge := _unit_charge(u)
	var rc := Vector2(cx, rect.position.y + 82.0 * s)
	draw_arc(rc, 34.0 * s, 0.0, TAU, 40, BAR_BG, 7.0 * s, true)
	if charge > 0.0:
		draw_arc(rc, 34.0 * s, -PI * 0.5, -PI * 0.5 + TAU * charge, 40, Color(GOLD, 0.85), 7.0 * s, false)
	var cd: float = float(_ug(u, "signature_cooldown", 0.0))
	var remaining := cd + (1.0 - charge) * _signature_cycle_seconds(u)
	var stage := _unit_stage(u)
	var locked := stage.x < stage.y
	var center_text := "%d%%" % roundi(charge * 100.0) if locked else Loc.t("battle.sig.seconds", {"seconds": ceili(remaining)})
	_text(center_text, Vector2(cx, rc.y + 8.0 * s), 23.0 * s, WHITE, 1, 60.0 * s)
	_text_box(BattleText.resolve(_move_ref(_charging_signature_move(u, stage))), cx, rect.position.y + 122.0 * s, 32.0 * s, 22.0 * s, Color(GOLD, 0.7), mw)
	_text(Loc.t("battle.sig.evolve" if locked else "battle.sig.cooldown"), Vector2(cx, rect.position.y + 171.0 * s), 20.0 * s, DIM.lightened(0.2), 1, mw)


# Ready ultimate of a benched creature; it cannot be played.
func _draw_mini_card(rect: Rect2, card: Dictionary) -> void:
	var s: float = _scale
	draw_rect(rect, Color("2a2618"))
	draw_rect(rect, Color(GOLD, 0.5), false, 2.0 * s)
	var cx: float = rect.get_center().x
	_text(BattleText.resolve(_move_ref(str(card.get("move_id", "")))), Vector2(cx, rect.position.y + 22.0 * s), 20.0 * s, Color(GOLD, 0.8), 1, rect.size.x - 10.0 * s)
	_text(Loc.t("battle.short.owner_not_active"), Vector2(cx, rect.position.y + 44.0 * s), 20.0 * s, ORANGE, 1, rect.size.x - 10.0 * s)


# One ball icon per cost, or "ball xN" when they do not fit.
func _draw_cost(left_center: Vector2, cost: int, s: float, a: float, max_w: float = 9999.0) -> void:
	if cost <= 0:
		return
	if float(cost) * 18.0 * s > max_w:
		_draw_ball(left_center, 8.0 * s, a, false)
		_text(Loc.t("battle.card.cost_n", {"n": cost}), Vector2(left_center.x + 11.0 * s, left_center.y + 7.0 * s), 18.0 * s, Color(WHITE, a), 0, max_w - 14.0 * s)
		return
	for i in cost:
		_draw_ball(left_center + Vector2(float(i) * 18.0 * s, 0.0), 8.0 * s, a, false)


# Returns the width used.
func _draw_cost_right(right_center: Vector2, cost: int, s: float, a: float) -> float:
	if cost <= 0:
		return 0.0
	for i in cost:
		_draw_ball(right_center - Vector2(float(i) * 18.0 * s, 0.0), 8.0 * s, a, false)
	return float(cost) * 18.0 * s


# fill is the opacity of a filled ball, 0 an empty slot.
func _draw_ball(c: Vector2, r: float, fill: float, flash: bool) -> void:
	if fill <= 0.0:
		draw_circle(c, r, BAR_BG)
		draw_arc(c, r, 0.0, TAU, 24, Color(DIM, 0.9), maxf(1.0, r * 0.12), true)
		return
	var a := fill
	var rr := r * (1.15 if flash else 1.0)
	draw_circle(c, rr, Color(WHITE, a))
	var top := PackedVector2Array()
	var n := 12
	for k in n + 1:
		var ang := PI + PI * float(k) / float(n)
		top.append(c + Vector2(cos(ang), sin(ang)) * rr)
	draw_colored_polygon(top, Color(BALL_RED, a))
	draw_line(c - Vector2(rr, 0), c + Vector2(rr, 0), Color(0.08, 0.08, 0.1, a), maxf(1.0, rr * 0.2))
	draw_circle(c, rr * 0.32, Color(0.08, 0.08, 0.1, a))
	draw_circle(c, rr * 0.18, Color(WHITE, a))
	if flash:
		draw_arc(c, rr + 3.0, 0.0, TAU, 24, GOLD, 2.0, true)


func _draw_glyph(kind: String, c: Vector2, r: float, col: Color) -> void:
	match kind:
		"swap":
			draw_arc(c, r * 0.8, PI * 1.1, PI * 1.9, 12, col, r * 0.2, true)
			draw_arc(c, r * 0.8, PI * 0.1, PI * 0.9, 12, col, r * 0.2, true)
			var t1 := c + Vector2(cos(PI * 1.9), sin(PI * 1.9)) * r * 0.8
			var t2 := c + Vector2(cos(PI * 0.9), sin(PI * 0.9)) * r * 0.8
			draw_colored_polygon(PackedVector2Array([t1 + Vector2(-r * 0.3, -r * 0.15), t1 + Vector2(r * 0.25, -r * 0.25), t1 + Vector2(0, r * 0.3)]), col)
			draw_colored_polygon(PackedVector2Array([t2 + Vector2(r * 0.3, r * 0.15), t2 + Vector2(-r * 0.25, r * 0.25), t2 + Vector2(0, -r * 0.3)]), col)
		"shield":
			var pts := PackedVector2Array([c + Vector2(-r * 0.8, -r * 0.8), c + Vector2(r * 0.8, -r * 0.8), c + Vector2(r * 0.8, 0.0), c + Vector2(0.0, r), c + Vector2(-r * 0.8, 0.0)])
			draw_colored_polygon(pts, Color(col, col.a * 0.35))
			pts.append(pts[0])
			draw_polyline(pts, col, r * 0.14, true)
		"partner":
			# Two heads side by side and a plus sign.
			draw_circle(c + Vector2(-r * 0.32, -r * 0.25), r * 0.36, Color(col, col.a * 0.45))
			draw_circle(c + Vector2(r * 0.25, -r * 0.3), r * 0.4, col)
			draw_arc(c + Vector2(r * 0.25, r * 0.75), r * 0.62, PI, TAU, 12, col, r * 0.2, true)
			draw_line(c + Vector2(-r * 0.95, r * 0.55), c + Vector2(-r * 0.45, r * 0.55), col, r * 0.16)
			draw_line(c + Vector2(-r * 0.7, r * 0.3), c + Vector2(-r * 0.7, r * 0.8), col, r * 0.16)
		"evolve":
			# Up arrow with a star.
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.95), c + Vector2(r * 0.6, -r * 0.25), c + Vector2(r * 0.22, -r * 0.25),
				c + Vector2(r * 0.22, r * 0.8), c + Vector2(-r * 0.22, r * 0.8), c + Vector2(-r * 0.22, -r * 0.25), c + Vector2(-r * 0.6, -r * 0.25)]), col)
			var star := PackedVector2Array()
			var sc := c + Vector2(r * 0.72, r * 0.45)
			for k in 10:
				var ang := -PI * 0.5 + PI * float(k) / 5.0
				star.append(sc + Vector2(cos(ang), sin(ang)) * (r * 0.32 if k % 2 == 0 else r * 0.14))
			draw_colored_polygon(star, Color(WHITE, col.a))
		"signature":
			var star2 := PackedVector2Array()
			for k in 10:
				var ang := -PI * 0.5 + PI * float(k) / 5.0
				var rad := r if k % 2 == 0 else r * 0.45
				star2.append(c + Vector2(cos(ang), sin(ang)) * rad)
			draw_colored_polygon(star2, col)


# Target strip, dragged card and crosshair. The card sits above the finger to keep the drop point visible, and shrinks over
# the arena so it does not hide the preview.
func _draw_drag_layer() -> void:
	var s: float = _scale
	var card: Dictionary = _press["card"]
	var kind: String = str(card["kind"])
	var pos: Vector2 = _press["pos"]
	var chips := _strip_chips(card) if kind != "signature" else []
	for chip in chips:
		_draw_chip(chip, kind, ((chip as Dictionary)["rect"] as Rect2).has_point(pos))
	if chips.is_empty() and (kind == "swap" or kind == "partner"):
		_draw_strip_notice(Loc.t("battle.chip.none_swap" if kind == "swap" else "battle.chip.none_partner"))
	var over_field: bool = _field_rect.has_point(pos)
	var k: float = 0.55 if over_field else 0.85
	var slot: Rect2 = _press["slot"]
	var sz: Vector2 = slot.size * k
	var side_sign: float = -1.0 if pos.x > size.x * 0.5 else 1.0
	var center := pos + Vector2(side_sign * (sz.x * 0.5 + 26.0 * s), -(sz.y * 0.5 + 26.0 * s))
	center.x = clampf(center.x, sz.x * 0.5 + 4.0 * s, size.x - sz.x * 0.5 - 4.0 * s)
	# Over the strip, lift the card above the portraits.
	if not chips.is_empty():
		var strip_top: float = _field_rect.end.y - (CHIP_H + 16.0) * s
		if pos.y >= strip_top - 8.0 * s and pos.y < _bottom_top():
			center.y = minf(center.y, strip_top - sz.y * 0.5 - 10.0 * s)
	var r := Rect2(center - sz * 0.5, sz)
	var legal: bool = bool(_hover_target.get("legal", false))
	var alpha: float = 0.85 if over_field else 1.0
	if kind == "signature":
		_draw_signature_card(r, card, alpha)
	else:
		_draw_card(r, card, alpha)
	var mark := WHITE if legal else Color(RED, 0.9)
	draw_rect(r.grow(3.0 * s), mark, false, 3.0 * s)
	draw_line(pos - Vector2(14.0 * s, 0), pos + Vector2(14.0 * s, 0), mark, 2.0 * s)
	draw_line(pos - Vector2(0, 14.0 * s), pos + Vector2(0, 14.0 * s), mark, 2.0 * s)
	draw_arc(pos, 8.0 * s, 0.0, TAU, 16, mark, 2.0 * s, true)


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


# One target: label or reason, portrait with name and stars, HP. Evolve cards show current -> next form.
func _draw_chip(chip: Dictionary, kind: String, hover: bool) -> void:
	var s: float = _scale
	var r: Rect2 = chip["rect"]
	var legal: bool = bool(chip["legal"])
	var accent: Color = KIND_COLORS.get(kind, MUTED)
	if not legal:
		accent = DIM
	var u = _units().get(str(chip["unit_id"]))
	if u == null:
		return
	draw_rect(r, Color(0.06, 0.09, 0.12, 0.92 if legal else 0.8))
	if hover:
		draw_rect(r, Color(accent if legal else RED, 0.25))
	draw_rect(r, (WHITE if legal else RED) if hover else accent, false, (5.0 if hover else 3.0) * s)
	var cx: float = r.get_center().x
	var label_col: Color = accent if legal else ORANGE
	_text(BattleText.resolve(chip["label_ref"]), Vector2(cx, r.position.y + 26.0 * s), 20.0 * s, label_col, 1, r.size.x - 12.0 * s)
	var st := _unit_stage(u)
	var av_r: float = 15.0 * s
	var av_c := Vector2(r.position.x + 12.0 * s + av_r, r.position.y + 52.0 * s)
	var name_x: float = av_c.x + av_r + 8.0 * s
	if kind == "evolve" and legal:
		var nxt: int = int(chip.get("next_stage", mini(st.x + 1, st.y)))
		_draw_avatar(av_c, av_r, str(u.creature_id), st.x, accent, false)
		var c2 := Vector2(av_c.x + av_r * 2.0 + 22.0 * s, av_c.y)
		BattleText.draw_arrow(self, Vector2((av_c.x + c2.x) * 0.5, av_c.y), 14.0 * s, 20.0 * s, WHITE)
		_draw_avatar(c2, av_r, str(u.creature_id), nxt, GOLD, false)
		name_x = c2.x + av_r + 8.0 * s
		_text(Loc.t("battle.chip.stage", {"from": st.x, "to": nxt}), Vector2(name_x, r.position.y + 60.0 * s), 20.0 * s, WHITE, 0, r.end.x - name_x - 8.0 * s)
	else:
		_draw_avatar(av_c, av_r, str(u.creature_id), st.x, accent if legal else DIM, not legal)
		var name_w: float = r.end.x - name_x - 8.0 * s
		_text(BattleText.resolve(_unit_ref(str(u.id))), Vector2(name_x, r.position.y + 60.0 * s), 24.0 * s, WHITE if legal else MUTED, 0, name_w)
	var ratio: float = float(u.hp) / float(maxi(1, int(u.max_hp)))
	var bar := Rect2(r.position.x + 14.0 * s, r.position.y + 76.0 * s, r.size.x - 28.0 * s, 12.0 * s)
	draw_rect(bar, BAR_BG)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(ratio, 0.0, 1.0), bar.size.y)), (GREEN if ratio > 0.5 else (GOLD if ratio > 0.2 else RED)) if legal else DIM)
	_text(Loc.t("battle.chip.hp", {"hp": int(u.hp), "max": int(u.max_hp)}), Vector2(cx, r.position.y + 110.0 * s), 20.0 * s, MUTED, 1, r.size.x - 12.0 * s)
	if not legal:
		# Unusable: a slash across the card.
		draw_line(r.position + Vector2(6.0, 6.0) * s, r.end - Vector2(6.0, 6.0) * s, Color(RED, 0.35), 3.0 * s)


# Shown in place of the strip when a swap or partner card has no target.
func _draw_strip_notice(text: String) -> void:
	var s: float = _scale
	var r := Rect2(PAD * s, _strip_top() + CHIP_H * s * 0.3, size.x - PAD * s * 2.0, CHIP_H * s * 0.5)
	draw_rect(r, Color(0.06, 0.09, 0.12, 0.9))
	draw_rect(r, Color(RED, 0.8), false, 3.0 * s)
	_text(text, Vector2(r.get_center().x, r.get_center().y + 8.0 * s), 22.0 * s, ORANGE, 1, r.size.x - 20.0 * s)


func _draw_tip(w: float) -> void:
	var s: float = _scale
	var anchor: Rect2 = _tip["rect"]
	var tw: float = minf(w - PAD * s * 2.0, 600.0 * s)
	var th: float = 104.0 * s
	var x: float = clampf(anchor.get_center().x - tw * 0.5, PAD * s, w - PAD * s - tw)
	var y: float = _bottom_top() - th - 12.0 * s
	var r := Rect2(x, y, tw, th)
	draw_rect(r, Color(0.05, 0.08, 0.11, 0.95))
	draw_rect(r, GOLD, false, 2.0 * s)
	_text(BattleText.resolve(_tip["title"]), Vector2(r.position.x + 14.0 * s, r.position.y + 30.0 * s), 23.0 * s, GOLD, 0, tw - 28.0 * s)
	_text_box(BattleText.resolve(_tip["body"]), r.position.x + 14.0 * s, r.position.y + 42.0 * s, 56.0 * s, 20.0 * s, WHITE, tw - 28.0 * s, 0)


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


func _draw_report_data(panel: Rect2) -> void:
	var s := _scale
	var cx := panel.get_center().x
	_text(Loc.t("battle.result.details"), Vector2(cx + 50.0 * s, panel.position.y + 62.0 * s), 32.0 * s, WHITE, 1, 380.0 * s)
	for side in _report_seat_rects():
		var r: Rect2 = _report_seat_rects()[side]
		var selected: bool = str(side) == _report_side
		draw_rect(r, BUTTON_BG)
		draw_rect(r, GOLD if selected else DIM, false, 2.0 * s)
		var relation := _rel(str(side))
		var key := "battle.result.seat_self" if relation == "self" else "battle.result.seat_mate" if relation == "mate" else "battle.result.seat_enemy"
		var enemies := _enemies()
		var label := Loc.t(key, {"n": enemies.find(str(side)) + 1})
		_text_box(label, r.get_center().x, r.position.y + 12.0 * s, 46.0 * s, 24.0 * s, GOLD if selected else WHITE, r.size.x - 10.0 * s)
	var left := panel.position.x
	for col in [["damage", 330.0], ["healing", 450.0], ["received", 570.0]]:
		_text(Loc.t("battle.result.column." + str(col[0])), Vector2(left + float(col[1]) * s, panel.position.y + 209.0 * s), 23.0 * s, MUTED, 1, 110.0 * s)
	var rows := get_result_unit_rows(_report_side)
	if rows.is_empty():
		_text_box(Loc.t("battle.result.data_unavailable"), cx, panel.position.y + 260.0 * s, 220.0 * s, 28.0 * s, MUTED, panel.size.x - 60.0 * s)
	for i in mini(rows.size(), 6):
		var row: Dictionary = rows[i]
		var y: float = panel.position.y + (252.0 + 96.0 * i) * s
		var u = _units().get(str(row.unit_id))
		if u != null:
			var st := _unit_stage(u)
			_draw_avatar(Vector2(left + 44.0 * s, y + 6.0 * s), 21.0 * s, str(u.creature_id), st.x, GOLD, false)
		_text(str(row.name), Vector2(left + 76.0 * s, y + 12.0 * s), 24.0 * s, WHITE, 0, 180.0 * s)
		for col in [["damage", 330.0], ["healing", 450.0], ["received", 570.0]]:
			_text(str(int(row.get(col[0], 0))), Vector2(left + float(col[1]) * s, y + 12.0 * s), 27.0 * s, WHITE, 1, 110.0 * s)
		_text(str(row.ultimate), Vector2(left + 76.0 * s, y + 47.0 * s), 22.0 * s, GOLD, 0, 540.0 * s)
		draw_line(Vector2(left + 22.0 * s, y + 65.0 * s), Vector2(panel.end.x - 22.0 * s, y + 65.0 * s), DIM, 1.0)
	_text_box(Loc.t("battle.result.data_note"), cx, panel.end.y - 186.0 * s, 58.0 * s, 21.0 * s, MUTED, panel.size.x - 44.0 * s)


func _draw_award_overview(panel: Rect2, intro: float) -> void:
	var s := _scale
	var cx := panel.get_center().x
	var victory := _result_title == "victory"
	var awards := get_result_awards()
	var uid := str(awards.get("mvp", ""))
	var u = _units().get(uid)
	if u == null:
		return
	_text(_result_title_text(), Vector2(cx, panel.position.y + 82.0 * s), 62.0 * s * (1.0 + 0.1 * (1.0 - intro)), _result_color, 1, panel.size.x - 36.0 * s)
	_text(_result_reason_text(), Vector2(cx, panel.position.y + 125.0 * s), 26.0 * s, WHITE, 1, panel.size.x - 40.0 * s)
	var seconds := maxi(0, int(_result_time))
	_text(Loc.t("battle.result.time", {"time": "%02d:%02d" % [seconds / 60, seconds % 60]}), Vector2(cx, panel.position.y + 164.0 * s), 23.0 * s, MUTED, 1, panel.size.x - 40.0 * s)
	_text(get_result_team_text(), Vector2(cx, panel.position.y + 185.0 * s), 24.0 * s, WHITE, 1, panel.size.x - 40.0 * s)
	var reveal := get_award_reveal_progress()
	var ease := 1.0 - pow(1.0 - reveal, 3.0)
	var center := Vector2(cx, panel.position.y + (342.0 + 12.0 * (1.0 - ease)) * s)
	var low: bool = _arena_view != null and _arena_view.has_method("is_low_effects") and bool(_arena_view.is_low_effects())
	var color := GOLD if victory else MUTED
	# Fixed geometry, no particle nodes or new texture sheets. Rays settle after
	# the reveal; low effects draws only the static halo.
	if victory and not low:
		var turn := 0.12 * minf(1.0, maxf(0.0, _clock - _result_at - RESULT_INTRO)) if not _skip_award_animation else 0.12
		for i in 8:
			var angle := TAU * float(i) / 8.0 + turn
			var points := PackedVector2Array([center + Vector2.RIGHT.rotated(angle - 0.05) * 82.0 * s,
				center + Vector2.RIGHT.rotated(angle - 0.12) * 124.0 * s,
				center + Vector2.RIGHT.rotated(angle + 0.12) * 124.0 * s,
				center + Vector2.RIGHT.rotated(angle + 0.05) * 82.0 * s])
			draw_colored_polygon(points, Color(GOLD, 0.11 * ease))
	draw_circle(center, (82.0 + 5.0 * ease) * s, Color(color, 0.08 * ease))
	draw_arc(center, 80.0 * s, 0, TAU, 40, Color(color, 0.65 * ease), 2.5 * s, true)
	_text(Loc.t("battle.result.mvp" if victory else "battle.result.standout"), Vector2(cx, panel.position.y + 228.0 * s), 30.0 * s, Color(color, maxf(0.2, ease)), 1, panel.size.x - 60.0 * s)
	var stage := _unit_stage(u)
	_draw_avatar(center, (52.0 + 18.0 * ease) * s, str(u.creature_id), stage.x, color, false, maxf(0.15, ease))
	if victory:
		var crown := PackedVector2Array([Vector2(-18, 0), Vector2(-23, -23), Vector2(-9, -13), Vector2(0, -30), Vector2(9, -13), Vector2(23, -23), Vector2(18, 0)])
		for i in crown.size(): crown[i] = center + (crown[i] + Vector2(0, -80)) * s
		draw_colored_polygon(crown, Color(GOLD, ease))
	_text(BattleText.resolve(_unit_ref(uid)), Vector2(cx, panel.position.y + 453.0 * s), 35.0 * s, Color(WHITE, maxf(0.2, ease)), 1, panel.size.x - 46.0 * s)
	var own := str(u.side) == viewer_side
	_text(Loc.t("battle.result.seat_self" if own else "battle.result.seat_mate"), Vector2(cx, panel.position.y + 484.0 * s), 22.0 * s, MUTED, 1, panel.size.x - 40.0 * s)
	var row: Dictionary = _authoritative_report().get("units", {}).get(uid, {})
	_text(Loc.t("battle.result.mvp_stats", {"damage": int(row.get("damage", 0)), "healing": int(row.get("healing", 0)), "taken": int(row.get("received", 0))}), Vector2(cx, panel.position.y + 520.0 * s), 24.0 * s, WHITE, 1, panel.size.x - 40.0 * s)
	var leaders: Dictionary = awards.get("leaders", {})
	var categories: Array = []
	for metric in BattleAwards.WEIGHTS:
		if leaders.has(metric): categories.append(metric)
	var chip_width := (panel.size.x - 40.0 * s) / maxf(1.0, categories.size())
	for i in categories.size():
		var metric: String = str(categories[i])
		var leader: Dictionary = leaders[metric]
		var chip := Rect2(panel.position.x + 20.0 * s + i * chip_width, panel.position.y + 548.0 * s, chip_width - 6.0 * s, 102.0 * s)
		draw_rect(chip, BUTTON_BG)
		draw_rect(chip, Color(color, 0.5), false, 1.5 * s)
		_text(Loc.t("battle.result.award." + metric), Vector2(chip.get_center().x, chip.position.y + 27.0 * s), 22.0 * s, color, 1, chip.size.x - 12.0 * s)
		_text(BattleText.resolve(_unit_ref(str(leader.unit_id))), Vector2(chip.get_center().x, chip.position.y + 59.0 * s), 22.0 * s, WHITE, 1, chip.size.x - 12.0 * s)
		_text(str(int(leader.amount)), Vector2(chip.get_center().x, chip.position.y + 88.0 * s), 23.0 * s, MUTED, 1, chip.size.x - 12.0 * s)
	_text_box(Loc.t("battle.result.mvp_basis"), cx, panel.position.y + 670.0 * s, 52.0 * s, 21.0 * s, MUTED, panel.size.x - 46.0 * s)
	# Keep the advice concise; the complete team totals are in Battle data.
	_text(get_result_advice_text(), Vector2(cx, panel.position.y + 741.0 * s), 22.0 * s, GOLD, 1, panel.size.x - 40.0 * s)


func _result_button_label(id: String) -> String:
	if id == "rematch":
		if _result_mode == "duo" and _rematch_voted:
			return Loc.t("battle.result.waiting_all") if _team_mode() else Loc.t("battle.result.waiting")
		return Loc.t("battle.result.next_opponent") if _result_mode == "coop" else Loc.t("battle.result.rematch")
	return Loc.t("battle.result.leave") if _result_mode == "duo" else Loc.t("battle.result.menu")


func _draw_overlay(w: float, h: float) -> void:
	var s: float = _scale
	var p := get_result_intro_progress()
	if p <= 0.0:
		return   # the arena ending is still playing; the overlay already blocks input
	var e := 1.0 - (1.0 - p) * (1.0 - p)
	var victory := _result_title == "victory"
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.04, 0.07, 0.10, 0.78 * e))
	var panel := _report_panel_rect() if _report_open else _award_panel_rect() if not get_result_awards().is_empty() else Rect2(w * 0.5 - 300.0 * s, h * 0.5 - 280.0 * s, 600.0 * s, 560.0 * s)
	# Victory grows from 0.86 and overshoots slightly. Other results drop in from above without a bounce.
	var sc := 1.0
	var drop := 0.0
	if p < 1.0:
		if victory:
			var c1 := 1.70158
			var q := p - 1.0
			sc = 0.86 + 0.14 * (1.0 + (c1 + 1.0) * q * q * q + c1 * q * q)
		else:
			sc = 0.97 + 0.03 * e
			drop = -26.0 * s * (1.0 - e)
	var pc := panel.get_center()
	draw_set_transform(pc * (1.0 - sc) + Vector2(0.0, drop), 0.0, Vector2(sc, sc))
	draw_rect(panel, PANEL)
	draw_rect(panel, _result_color, false, 4.0 * s)
	draw_rect(Rect2(panel.position, Vector2(panel.size.x, 10.0 * s)), _result_color)
	# Victory: a highlight sweeps the top bar once the panel is in place.
	var since := _clock - _result_at - RESULT_INTRO
	if victory and since >= 0.0 and since < 0.6:
		var sx: float = panel.position.x + panel.size.x * (since / 0.6)
		var sw := 70.0 * s
		var band := Rect2(maxf(panel.position.x, sx - sw * 0.5), panel.position.y, 0.0, 10.0 * s)
		band.end = Vector2(minf(panel.end.x, sx + sw * 0.5), panel.position.y + 10.0 * s)
		if band.size.x > 0.0:
			draw_rect(band, Color(1, 1, 1, 0.75 * (1.0 - since / 0.6)))
	if _report_open:
		_draw_report_data(panel)
	elif not get_result_awards().is_empty():
		_draw_award_overview(panel, e)
	else:
		var cx: float = w * 0.5
		var title_k := 1.0 + (0.22 * (1.0 - e) if victory else 0.0)
		_text(_result_title_text(), Vector2(cx, panel.position.y + 96.0 * s), 64.0 * s * title_k, _result_color, 1, panel.size.x - 40.0 * s)
		_text(_result_reason_text(), Vector2(cx, panel.position.y + 150.0 * s), 30.0 * s, WHITE, 1, panel.size.x - 40.0 * s)
		var t: int = int(_result_time)
		_text(Loc.t("battle.result.time", {"time": "%02d:%02d" % [int(t / 60.0), t % 60]}), Vector2(cx, panel.position.y + 194.0 * s), 24.0 * s, MUTED, 1, panel.size.x - 40.0 * s)
		# 2v2: team result and creatures left on both sides.
		var team_line := get_result_team_text()
		if team_line != "":
			_text(team_line, Vector2(cx, panel.position.y + 232.0 * s), 26.0 * s, _result_color.lightened(0.25), 1, panel.size.x - 40.0 * s)
		var report := get_result_report_text()
		if report != "":
			_text(report, Vector2(cx, panel.position.y + 282.0 * s), 24.0 * s, WHITE, 1, panel.size.x - 36.0 * s)
		var advice := get_result_advice_text()
		if advice != "":
			_text(advice, Vector2(cx, panel.position.y + 332.0 * s), 23.0 * s, GOLD, 1, panel.size.x - 36.0 * s)
	var details := get_result_details_rect()
	draw_rect(details, BUTTON_BG)
	draw_rect(details, GOLD, false, 2.0 * s)
	_text_box(Loc.t("battle.result.overview" if _report_open else "battle.result.details"), details.get_center().x, details.position.y + 9.0 * s, details.size.y - 14.0 * s, 24.0 * s, GOLD, details.size.x - 16.0 * s)
	var rects := _result_button_rects()
	for id in ["rematch", "exit"]:
		var r: Rect2 = rects[id]
		if _clock < float(_button_press_until.get(id, -1.0)):
			r = r.grow(-4.0 * s)
		var accent: Color = GOLD if id == "rematch" else MUTED
		var waiting: bool = id == "rematch" and _result_mode == "duo" and _rematch_voted
		draw_rect(r, BUTTON_BG)
		draw_rect(r, Color(accent, 0.5 if waiting else 1.0), false, 3.0 * s)
		draw_rect(Rect2(r.position, Vector2(r.size.x, 7.0 * s)), Color(accent, 0.5 if waiting else 1.0))
		var label := _result_button_label(id)
		var fs: float = 24.0 if waiting else 32.0
		var col := WHITE
		if waiting:
			col = Color(GOLD, 0.6 + 0.4 * sin(_clock * 4.0))
		_text_box(label, r.get_center().x, r.position.y + 18.0 * s, r.size.y - 26.0 * s, fs * s, col, r.size.x - 16.0 * s)
	draw_set_transform_matrix(Transform2D.IDENTITY)


# --- Text layout ---

func _min_local_px() -> int:
	return ceili(float(MIN_FONT_PX) / _phys - 0.001)


func _note_px(px: int) -> void:
	_min_font_px = mini(_min_font_px, roundi(float(px) * _phys))


# Whether one line fits without an ellipsis at the minimum size.
func _fits_line(value: String, max_width: float) -> bool:
	return _font.get_string_size(BattleText.shown(_font, value), HORIZONTAL_ALIGNMENT_LEFT, -1, _min_local_px()).x <= max_width


# align: 0 left, 1 centre, 2 right. Shrinks to fit max_width down to MIN_FONT_PX, then adds an ellipsis.
# Returns the width drawn.
func _text(value: String, at: Vector2, font_size: float, color: Color, align: int = 0, max_width: float = -1.0) -> float:
	return _text_impl(value, at, font_size, color, align, max_width, 0)


# Centred with a dark outline, for numbers on HP bars.
func _text_outlined(value: String, at: Vector2, font_size: float, color: Color, max_width: float) -> float:
	return _text_impl(value, at, font_size, color, 1, max_width, maxi(1, roundi(font_size * 0.1)))


func _text_impl(raw: String, at: Vector2, font_size: float, color: Color, align: int, max_width: float, outline: int) -> float:
	if raw == "":
		return 0.0
	# Fonts without the arrow glyph measure a placeholder, and draw_text adds a vector arrow.
	var value := BattleText.shown(_font, raw)
	var arrows := value != raw
	var floor_px := _min_local_px()
	var px: int = maxi(floor_px, roundi(font_size))
	var width: float = _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var shown := value
	if max_width > 0.0 and width > max_width:
		px = maxi(floor_px, int(floor(float(px) * max_width / width)))
		width = _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if width > max_width:
			shown = _ellipsize(value, px, max_width)
			width = _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			_note_ellipsis(value)
	if max_width > 0.0 and width > max_width + 0.5:
		_overflow_count += 1
	var x: float = at.x
	if align == 1:
		x -= width * 0.5
	elif align == 2:
		x -= width
	_note_px(px)
	BattleText.draw_text(self, _font, Vector2(x, at.y), shown, px, color, arrows, outline, Color(0.04, 0.06, 0.08, 0.9))
	return width


func _note_ellipsis(value: String) -> void:
	_ellipsis_count += 1
	if _ellipsized.size() < 16 and not _ellipsized.has(value):
		_ellipsized.append(value)


func _ellipsize(value: String, px: int, max_width: float) -> String:
	var n := value.length()
	while n > 1:
		n -= 1
		var cand := value.substr(0, n).strip_edges() + "…"
		if _font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
			return cand
	return "…"


# At most two lines within [top, top + box_h]: wrap first (at spaces, or per character in Chinese), then shrink, then add
# an ellipsis. align 1 centres on x, 0 starts at x.
func _text_box(raw: String, x: float, top: float, box_h: float, font_size: float, color: Color, max_width: float, align: int = 1) -> void:
	if raw == "":
		return
	var value := BattleText.shown(_font, raw)
	var arrows := value != raw
	var floor_px := _min_local_px()
	var px: int = maxi(floor_px, roundi(font_size))
	var lines: Array[String] = [value]
	if _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > max_width:
		lines = _wrap_two(value, px, max_width)
	# The box height also limits the size of two lines.
	var line_h_k := 1.15
	if lines.size() > 1:
		px = maxi(floor_px, mini(px, int(floor(box_h / (2.0 * line_h_k)))))
		lines = _wrap_two(value, px, max_width)
	var widest := 0.0
	for ln in lines:
		widest = maxf(widest, _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	while widest > max_width and px > floor_px:
		px -= 1
		lines = _wrap_two(value, px, max_width) if lines.size() > 1 else lines
		widest = 0.0
		for ln in lines:
			widest = maxf(widest, _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	var n := lines.size()
	var lh: float = float(px) * line_h_k
	var block_h: float = lh * float(n)
	var y0: float = top + (box_h - block_h) * 0.5 + float(px) * 0.9
	for i in n:
		var ln: String = lines[i]
		var wln := _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if wln > max_width:
			ln = _ellipsize(ln, px, max_width)
			wln = _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			_note_ellipsis(value)
		if wln > max_width + 0.5:
			_overflow_count += 1
		var lx: float = x - wln * 0.5 if align == 1 else x
		_note_px(px)
		BattleText.draw_text(self, _font, Vector2(lx, y0 + lh * float(i)), ln, px, color, arrows)


# Breaks at the space nearest the middle that lets the first line fit. Without spaces it fills the first line.
func _wrap_two(value: String, px: int, max_width: float) -> Array[String]:
	var out: Array[String] = []
	if _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
		out.append(value)
		return out
	var words := value.split(" ", false)
	if words.size() >= 2:
		var best_i := -1
		for i in range(1, words.size()):
			var first := " ".join(words.slice(0, i))
			if _font.get_string_size(first, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
				best_i = i
		if best_i < 0:
			best_i = 1
		out.append(" ".join(words.slice(0, best_i)))
		out.append(" ".join(words.slice(best_i)))
		return out
	var n := value.length()
	var cut := int(n / 2.0)
	for i in range(n - 1, 0, -1):
		if _font.get_string_size(value.substr(0, i), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
			cut = i
			break
	# Keep the lines balanced, so the second is not left with one or two characters.
	cut = maxi(cut, 1)
	if n - cut < cut and float(n - cut) < float(cut) * 0.5:
		cut = maxi(1, int((n + 1) / 2.0))
	out.append(value.substr(0, cut))
	out.append(value.substr(cut))
	return out
