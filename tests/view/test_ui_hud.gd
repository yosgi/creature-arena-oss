extends SceneTree

# The mobile battle HUD. Input goes through SubViewport.push_input and the real GUI routing, over a
# real ArenaView. Covers layout; dragging every kind of card to legal and illegal targets; tap tips;
# both perspectives; touch with emulated mouse; refusals; signature cards; event texts; results;
# pass- through; sounds; language switching; the fixed swap card; status rows; and 2v2 seats and
# results. At 360x640 text must be at least 10 physical pixels high in both languages without
# overflowing, and no error or warning may appear.

const BattleTicker := preload("res://scripts/ui/battle_ticker.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const MockSim := preload("res://tests/support/ui_mock_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


var _failures: Array[String] = []
var _checks := 0
var _requests: Array = []
var _sounds: Array = []
var _settings := 0
var _restarts := 0
var _exits := 0
var _layouts: Array = []
var _below_clicks := 0
var _apply_to_sim := true
var logger := CaptureLogger.new()

# Current test scene
var vp: SubViewport
var hud: Control
var view: Node2D
var sim


func _initialize() -> void:
	OS.add_logger(logger)
	# Content keys may be incomplete, so silence that warning; _test_battle_keys checks battle.*
	Loc.warn_missing = false
	Loc.set_locale("en")
	_run.call_deferred()


func _run() -> void:
	_test_battle_keys()
	_test_layout_sizes()
	await _test_drag_each_kind()
	await _test_partner_chip_reasons()
	await _test_illegal_and_cancel()
	await _test_opponent_flip()
	await _test_touch_mouse_dedupe()
	await _test_rejection()
	await _test_auto_signature_card()
	await _test_recycle()
	await _test_overlay_and_passthrough()
	_test_event_feedback()
	await _test_sound_and_settings()
	await _test_locale_switch()
	await _test_font_floor("en")
	await _test_font_floor("zh_CN")
	await _test_card_faces("en")
	await _test_card_faces("zh_CN")
	await _test_swap_target_names("en")
	await _test_swap_target_names("zh_CN")
	await _test_evolve_partner_signature_names("en")
	await _test_evolve_partner_signature_names("zh_CN")
	await _test_2v2_layout("a1", "en")
	await _test_2v2_layout("b2", "zh_CN")
	await _test_2v2_layout("a2", "zh_CN")
	await _test_2v2_flip()
	await _test_2v2_own_targets_only()
	_test_2v2_feed_and_result()
	await _test_v5_fixed_swap("en")
	await _test_v5_fixed_swap("zh_CN")
	await _test_v5_tips("en")
	await _test_v5_tips("zh_CN")
	await _test_v5_status_strip()
	await _test_v5_font_floor("en")
	await _test_v5_font_floor("zh_CN")
	await _test_v5_frame_cache()
	Loc.set_locale("en")
	OS.remove_logger(logger)
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if _failures.is_empty():
		print("test_ui_hud: ALL %d CHECKS PASSED" % _checks)
		quit(0)
	else:
		for f in _failures:
			printerr("FAIL: ", f)
		printerr("test_ui_hud: %d / %d checks failed" % [_failures.size(), _checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)


func _cfg() -> Dictionary:
	return sim.config.data


func _uname(uid: String) -> Dictionary:
	return BattleText.unit_ref(sim.units[uid], _cfg())


func _mname(move_id: String) -> Dictionary:
	return BattleText.move_ref(move_id, _cfg())


# --- Scene setup

func _setup_scene(sz: Vector2i, viewer: String, p_match: Dictionary = {}) -> void:
	vp = SubViewport.new()
	vp.size = sz
	vp.gui_disable_input = false
	root.add_child(vp)
	# A control below stands in for the arena view, to check click-through
	var below := Control.new()
	below.mouse_filter = Control.MOUSE_FILTER_STOP
	below.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	below.gui_input.connect(_on_below_input)
	vp.add_child(below)
	view = ArenaView.new()
	vp.add_child(view)
	hud = BattleHud.new()
	hud.layout_changed.connect(func(r: Rect2) -> void: _layouts.append(r))
	vp.add_child(hud)
	await process_frame
	sim = MockSim.new(1, 0.0, {}, p_match)
	sim.drain_events()
	view.setup(sim, null)
	view.set_viewer_side(viewer)
	hud.setup(sim, viewer)
	hud.set_arena_view(view)
	hud.card_play_requested.connect(_on_request)
	hud.restart_requested.connect(func() -> void: _restarts += 1)
	hud.exit_requested.connect(func() -> void: _exits += 1)
	hud.ui_sound.connect(func(id: String) -> void: _sounds.append(id))
	hud.settings_requested.connect(func() -> void: _settings += 1)
	_requests.clear()
	_sounds.clear()
	_settings = 0
	await process_frame


func _teardown() -> void:
	vp.queue_free()
	await process_frame


func _on_request(card_id: String, target: Dictionary) -> void:
	_requests.append([card_id, target])
	if _apply_to_sim:
		sim.play_card(hud.viewer_side, card_id, target)
		_dispatch()


func _dispatch() -> void:
	for ev in sim.drain_events():
		hud.handle_event(ev)
		view.handle_event(ev)


func _on_below_input(ev: InputEvent) -> void:
	if (ev is InputEventMouseButton and ev.pressed) or (ev is InputEventScreenTouch and ev.pressed):
		_below_clicks += 1


# Clears the duplicate-touch record: steps follow so fast that they would look like one touch.
func _settle() -> void:
	hud.set("_last_press", {"kind": "", "ms": -100000, "pos": Vector2.ZERO})
	hud.set("_last_release", {"kind": "", "ms": -100000, "pos": Vector2.ZERO})
	hud.set("_ignored_kind", "")
	await process_frame


# Opens a card's tip. Tapping swap, partner or signature selects a target first and shows the tip on
# the second tap. Shield and evolve act at once in solo, so empty the balls first: a tap on an
# unplayable card only shows the tip.
func _tap_for_tip(cid: String) -> void:
	var side: String = hud.viewer_side
	var kind := ""
	for c in sim.get_hand(side):
		if str((c as Dictionary)["card_id"]) == cid:
			kind = str((c as Dictionary)["kind"])
	var center: Vector2 = hud.get_card_rect(cid).get_center()
	if kind == "evolve" or kind == "shield":
		var balls := int(sim.get_side_state(side)["pokeballs"])
		sim.set_pokeballs(side, 0)
		_dispatch()
		await process_frame
		await _tap(center)
		sim.set_pokeballs(side, balls)
		_dispatch()
	else:
		await _tap(center)
		await _tap(center)


func _card_id(def_id: String) -> String:
	for c in sim.get_hand(hud.viewer_side):
		if str(c["def_id"]) == def_id:
			return str(c["card_id"])
	return ""


func _give(def_id: String) -> String:
	var c: Dictionary = sim.give_card(hud.viewer_side, def_id)
	_dispatch()
	return str(c["card_id"])


func _chip(kind: String, unit_id: String) -> Dictionary:
	for c in hud.get_drop_chips(kind):
		if str((c as Dictionary)["unit_id"]) == unit_id:
			return c
	return {}


# --- Input helpers

func _touch(pos: Vector2, pressed: bool, idx: int = 0) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.pressed = pressed
	ev.position = pos
	vp.push_input(ev, true)


func _touch_move(pos: Vector2, rel: Vector2, idx: int = 0) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = pos
	ev.relative = rel
	vp.push_input(ev, true)


func _mouse(pos: Vector2, pressed: bool, device: int = 0) -> void:
	var ev := InputEventMouseButton.new()
	ev.device = device
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	vp.push_input(ev, true)


func _mouse_move(pos: Vector2, rel: Vector2, device: int = 0) -> void:
	var ev := InputEventMouseMotion.new()
	ev.device = device
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	vp.push_input(ev, true)


# Drag: press, 6 moves, release. mode is "touch" or "mouse".
func _drag(from: Vector2, to: Vector2, mode: String) -> void:
	await _settle()
	if mode == "touch":
		_touch(from, true)
	else:
		_mouse(from, true)
	var prev := from
	for i in range(1, 7):
		var p := from.lerp(to, float(i) / 6.0)
		if mode == "touch":
			_touch_move(p, p - prev)
		else:
			_mouse_move(p, p - prev)
		prev = p
	await process_frame
	if mode == "touch":
		_touch(to, false)
	else:
		_mouse(to, false)
	await process_frame


func _tap(pos: Vector2) -> void:
	await _settle()
	_touch(pos, true)
	_touch(pos, false)
	await process_frame


# --- battle.* key coverage

func _test_battle_keys() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/battle.json"))
	_check(data is Dictionary, "battle.json parses")
	if not (data is Dictionary):
		return
	var en: Dictionary = (data as Dictionary).get("en", {})
	var zh: Dictionary = (data as Dictionary).get("zh_CN", {})
	_check(not en.is_empty() and en.keys().size() == zh.keys().size(), "battle.json en/zh_CN same size (%d / %d)" % [en.size(), zh.size()])
	var re_ph := RegEx.new()
	re_ph.compile("\\{([a-z_]+)\\}")
	for k in en:
		_check(str(k).begins_with("battle."), "battle.json key prefix: %s" % k)
		_check(zh.has(k), "zh_CN has %s" % k)
		_check(str(en[k]).strip_edges() != "" and str(zh.get(k, "")).strip_edges() != "", "non-empty text: %s" % k)
		var p_en: Array = []
		var p_zh: Array = []
		for m in re_ph.search_all(str(en[k])):
			p_en.append(m.get_string(1))
		for m in re_ph.search_all(str(zh.get(k, ""))):
			p_zh.append(m.get_string(1))
		p_en.sort()
		p_zh.sort()
		_check(p_en == p_zh, "placeholders match for %s: %s vs %s" % [k, p_en, p_zh])
	for k in zh:
		_check(en.has(k), "en has %s" % k)
	# Every character of both languages has a glyph; BattleText.draw_text draws a missing arrow
	# itself
	var font: Font = Loc.font()
	var missing := ""
	for loc_table: Dictionary in [en, zh]:
		for k in loc_table:
			var text: String = str(loc_table[k])
			for i in text.length():
				var ch := text.unicode_at(i)
				if ch == 0x2192 and BattleText.arrow_fallback(font):
					continue
				if ch > 32 and not font.has_char(ch) and not missing.contains(String.chr(ch)):
					missing += String.chr(ch)
	_check(missing == "", "font has glyphs for all battle.json text (missing: %s)" % missing)
	_check(font.has_char(BattleText.ARROW_SUB.unicode_at(0)), "arrow placeholder glyph present")
	if BattleText.arrow_fallback(font):
		print("test_ui_hud: note - font subset lacks U+2192, arrows drawn as vectors")
	# Literal battle.* keys in the code plus the families built at runtime
	var used: Dictionary = {}
	var re_key := RegEx.new()
	re_key.compile("\"(battle\\.[a-z0-9_.]+)\"")
	var files: Array[String] = ["res://scripts/ui/battle_hud.gd", "res://scripts/ui/battle_text.gd", "res://scripts/ui/team_view.gd"]
	for f in DirAccess.get_files_at("res://scripts/view"):
		if f.ends_with(".gd"):
			files.append("res://scripts/view/" + f)
	for path in files:
		var src := FileAccess.get_file_as_string(path)
		for m in re_key.search_all(src):
			var key: String = m.get_string(1)
			if not key.ends_with("."):
				used[key] = path
	for r in BattleHud.REASONS:
		used["battle.short.%s" % r] = "REASONS"
	used["battle.short.unavailable"] = "REASONS"
	for t in ["victory", "defeat", "draw"]:
		used["battle.result.%s" % t] = "result"
	for t in ["win", "lose", "draw"]:
		used["battle.result.team_%s" % t] = "team result"
	for def_id in ["swap", "shield", "partner", "evolve", "signature"]:
		used["battle.card.short.%s" % def_id] = "card face"
	for kind in ["swap", "partner"]:
		used["battle.chip.none_%s" % kind] = "empty strip"
	for r in BattleHud.RESULT_REASONS:
		used["battle.result.reason.%s" % r] = "result"
	_check(used.size() > 80, "found battle.* keys in code (%d)" % used.size())
	for key in used:
		_check(en.has(key) and zh.has(key), "battle key %s (used in %s) present in both languages" % [key, used[key]])
	# Every refusal reason of the contract has a short card text
	for r in ["battle_over", "card_not_in_hand", "insufficient_pokeballs", "invalid_target", "swap_in_progress", "no_bench",
			"same_terrain", "owner_not_active", "unit_busy", "signature_cooldown", "unknown_card", "max_stage", "partner_active", "partner_cooldown"]:
		_check(BattleHud.REASONS.has(r), "HUD covers reject reason %s" % r)


# --- Layout

func _test_layout_sizes() -> void:
	for sz in [Vector2(720, 1280), Vector2(720, 1600), Vector2(720, 1100), Vector2(360, 640), Vector2(1280, 720)]:
		var h: Control = BattleHud.new()
		h.size = sz
		h.setup(MockSim.new())
		h.call("_update_layout")
		var field: Rect2 = h.get_field_rect()
		var tag := "%dx%d" % [int(sz.x), int(sz.y)]
		var s: float = minf(sz.x / 720.0, sz.y / 1280.0)
		_check(field.size.x > 0.0 and field.size.y > 0.0, tag + " field rect non-empty")
		# The header holds only the timer and team dots
		_check(is_equal_approx(field.position.y, BattleHud.TOP_H * s + BattleTicker.height_for(h.size)), tag + " field starts below the ticker and top band")
		_check(field.end.y <= sz.y, tag + " field inside screen")
		var rects: Array[Rect2] = [h.get_signature_slot_rect()]
		for i in 4:
			rects.append(h.get_hand_slot_rect(i))
		for i in rects.size():
			var r: Rect2 = rects[i]
			_check(r.size.y >= 170.0 * s - 0.01, tag + " card slot %d tall enough" % i)
			_check(r.size.x >= 100.0 * s, tag + " card slot %d wide enough (%.1f)" % [i, r.size.x])
			# Below the arena on a phone, beside it in a wide window.
			_check(not r.intersects(field) and Rect2(Vector2.ZERO, sz).encloses(r), tag + " card slot %d on screen clear of field" % i)
			for j in range(i + 1, rects.size()):
				_check(not r.intersects(rects[j]), tag + " slots %d/%d no overlap" % [i, j])
		# Settings gear: right end of the resource row, in thumb reach, clear of the arena and the
		# cards
		var gear: Rect2 = h.get_settings_button_rect()
		_check(h.get_hand_area().encloses(gear) and not gear.intersects(field), tag + " gear in card area (%s)" % gear)
		_check(gear.position.x > sz.x * 0.7, tag + " gear at right edge (thumb reach)")
		_check(gear.size.x >= 60.0 * s, tag + " gear big enough")
		for r in rects:
			_check(not gear.intersects(r), tag + " gear does not overlap cards")
		var bottom_pad: float = sz.y - h.get_signature_slot_rect().end.y
		_check(bottom_pad >= 16.0 * s, tag + " cards keep bottom safe margin")
		if sz == Vector2(720, 1280):
			_check(field.size.y >= 1280.0 * 0.55, "720x1280 field >= 55% height")
		h.free()


# --- Dragging every card kind

func _test_drag_each_kind() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	_check(hud.size == Vector2(720, 1280), "hud fills viewport (got %s)" % str(hud.size))
	_check(not _layouts.is_empty(), "layout_changed emitted")
	_check(view.field_rect == hud.get_field_rect(), "set_arena_view syncs field rect")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	var cid := _give("swap")
	await process_frame

	# swap: a bench portrait in the target bar just above the hand
	var chips: Array = hud.get_drop_chips("swap")
	_check(chips.size() == 2 and str(chips[0]["unit_id"]) == "player_1" and str(chips[1]["unit_id"]) == "player_2", "swap chips list alive bench (got %s)" % str(chips))
	var chip_rect: Rect2 = chips[0]["rect"]
	var gear: Rect2 = hud.get_settings_button_rect()
	for chip in chips:
		var place: Rect2 = chip["rect"]
		_check(place.position.y >= hud.get_field_rect().end.y - 12.0 and place.end.y <= hud.get_card_rect(cid).position.y and not place.intersects(gear), "swap chips lie between the arena and the cards, off the creatures and the settings button (%s)" % place)
	await _drag(hud.get_card_rect(cid).get_center(), chip_rect.get_center(), "touch")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": "player_1"}], "swap to chip -> unit_id player_1 (got %s)" % str(_requests))
	_check(view.get_aim_preview().is_empty(), "preview cleared after drop")

	# swap: near the own unit in the arena picks the default bench unit
	sim.settle()
	cid = _give("swap")
	await process_frame
	_requests.clear()
	var act_screen: Vector2 = view.get_unit_screen_position(str(sim.active["player"]))
	await _drag(hud.get_card_rect(cid).get_center(), act_screen + Vector2(20, -30), "mouse")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": "player_0"}], "swap onto own active -> default bench (got %s)" % str(_requests))
	sim.settle()

	# shield: the own unit or the YOU card
	cid = _give("shield")
	await process_frame
	_requests.clear()
	act_screen = view.get_unit_screen_position(str(sim.active["player"]))
	await _drag(hud.get_card_rect(cid).get_center(), act_screen, "touch")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": str(sim.active["player"])}], "shield onto own active (got %s)" % str(_requests))
	cid = _give("shield")
	sim.set_pokeballs("player", 5)
	_dispatch()
	await process_frame
	_requests.clear()
	await _drag(hud.get_card_rect(cid).get_center(), hud.get_status_card_rect("you").get_center(), "mouse")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": str(sim.active["player"])}], "shield onto YOU card (got %s)" % str(_requests))

	# partner: the bar lists the bench. player_2 is on recall cooldown and shows its seconds; the
	# other can be summoned
	var bench_ok: String = "player_1" if str(sim.active["player"]) != "player_1" else "player_0"
	sim.units["player_2"].partner_cooldown = 7.2
	sim.set_pokeballs("player", 5)
	cid = _give("partner")
	await process_frame
	var pchips: Array = hud.get_drop_chips("partner")
	_check(pchips.size() == 2, "partner chips = non-active teammates (got %d)" % pchips.size())
	var cool: Dictionary = _chip("partner", "player_2")
	_check(not cool.is_empty() and not bool(cool["legal"]) and str(cool["label"]) == Loc.t("battle.chip.cooldown", {"seconds": 8}), "cooldown chip blocked with seconds (got %s)" % str(cool))
	var okc: Dictionary = _chip("partner", bench_ok)
	_check(not okc.is_empty() and bool(okc["legal"]) and str(okc["label"]) == Loc.t("battle.chip.partner"), "callable chip legal (got %s)" % str(okc))
	_requests.clear()
	_sounds.clear()
	await _drag(hud.get_card_rect(cid).get_center(), (cool["rect"] as Rect2).get_center(), "touch")
	_check(_requests.is_empty(), "partner onto cooldown chip emits nothing (got %s)" % str(_requests))
	_check((hud.get("_shake_start") as Dictionary).has(cid), "blocked partner drop shakes card")
	_check(hud.get_feedback_text() == Loc.t("battle.hint.blocked", {"reason": Loc.t("battle.chip.cooldown", {"seconds": 8})}), "blocked partner drop explains cooldown (got %s)" % hud.get_feedback_text())
	_check(_sounds.has("card_pick") and _sounds.has("card_reject"), "blocked partner drop sounds (got %s)" % str(_sounds))
	_check(hud.get_card_rect(cid).size.x > 0.0, "partner card still in hand after blocked drop")
	await _drag(hud.get_card_rect(cid).get_center(), (okc["rect"] as Rect2).get_center(), "mouse")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": bench_ok}], "partner onto callable chip (got %s)" % str(_requests))
	_check(str(sim.partner["player"]) == bench_ok, "mock summoned partner from HUD request")
	# With a partner out, no target accepts a second partner card, nor do the dots of the YOU card
	sim.settle()
	cid = _give("partner")
	await process_frame
	for c in hud.get_drop_chips("partner"):
		_check(not bool((c as Dictionary)["legal"]), "partner active -> chip %s blocked (%s)" % [c["unit_id"], c["label"]])
	var assisting: Dictionary = _chip("partner", bench_ok)
	_check(str(assisting.get("label", "")) == Loc.t("battle.chip.assisting"), "assisting chip label (got %s)" % str(assisting))
	_requests.clear()
	await _drag(hud.get_card_rect(cid).get_center(), hud.get_team_dot_center("player_2"), "touch")
	_check(_requests.is_empty(), "partner onto YOU dot while partner active emits nothing")
	# After the cooldown, drag player_2's dot on the YOU card
	sim._return_partner("player", "timeout")
	sim.units["player_2"].partner_cooldown = 0.0
	sim.set_pokeballs("player", 5)
	_dispatch()
	await process_frame
	await _drag(hud.get_card_rect(cid).get_center(), hud.get_team_dot_center("player_2"), "mouse")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": "player_2"}], "partner onto YOU team dot (got %s)" % str(_requests))
	sim.settle()

	# evolve: the own active unit (a three-stage Squirtle) or the YOU card; at the final stage MAX
	# refuses
	sim._voluntary_swap("player", "player_1")
	sim.settle()
	_dispatch()
	await process_frame
	var active_id: String = str(sim.active["player"])
	_check(active_id == "player_1" and int(sim.units[active_id].max_evolution_stage) == 3, "evolve test uses a 3-stage active")
	sim.set_pokeballs("player", 5)
	cid = _give("evolve")
	await process_frame
	var echip: Dictionary = _chip("evolve", active_id)
	_check(bool(echip.get("legal", false)) and str(echip.get("label", "")) == BattleText.t("battle.chip.evolve", {"from": _uname(active_id), "to": BattleText.creature_ref("squirtle", 2, _cfg())}), "evolve chip shows current -> next form (got %s)" % str(echip))
	_check(str(echip.get("next_name", "")) == BattleText.resolve(BattleText.creature_ref("squirtle", 2, _cfg())) and int(echip.get("next_stage", 0)) == 2, "evolve chip next form name (got %s)" % str(echip))
	_requests.clear()
	await _drag(hud.get_card_rect(cid).get_center(), view.get_unit_screen_position(active_id), "touch")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": active_id}], "evolve onto own active (got %s)" % str(_requests))
	_check(int(sim.units[active_id].evolution_stage) == 2, "mock evolved from HUD request")
	sim.set_pokeballs("player", 5)
	cid = _give("evolve")
	await process_frame
	_requests.clear()
	await _drag(hud.get_card_rect(cid).get_center(), hud.get_status_card_rect("you").get_center(), "mouse")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": active_id}], "evolve onto YOU card (got %s)" % str(_requests))
	sim.set_pokeballs("player", 5)
	cid = _give("evolve")
	await process_frame
	var st: Dictionary = hud.get_card_state(cid)
	_check(str(st.get("reason", "")) == "max_stage" and str(st.get("reason_short", "")) == Loc.t("battle.short.max_stage"), "evolve card shows MAX (got %s)" % str(st))
	echip = _chip("evolve", active_id)
	_check(not bool(echip.get("legal", true)) and str(echip.get("label", "")) == Loc.t("battle.chip.max"), "evolve chip blocked at MAX (got %s)" % str(echip))
	_requests.clear()
	_sounds.clear()
	await _drag(hud.get_card_rect(cid).get_center(), (echip["rect"] as Rect2).get_center(), "touch")
	_check(_requests.is_empty() and _sounds.has("card_reject"), "evolve at MAX onto chip blocked (got %s %s)" % [str(_requests), str(_sounds)])
	await _drag(hud.get_card_rect(cid).get_center(), hud.get_status_card_rect("you").get_center(), "mouse")
	await _drag(hud.get_card_rect(cid).get_center(), view.get_unit_screen_position(active_id), "touch")
	_check(_requests.is_empty(), "evolve at MAX onto YOU / unit blocked (got %s)" % str(_requests))
	# evolve far from the own unit is refused
	sim.units[active_id].evolution_stage = 1
	var ar: Rect2 = view.get_arena_screen_rect()
	await _drag(hud.get_card_rect(cid).get_center(), ar.position + Vector2(30, 30), "touch")
	_check(_requests.is_empty(), "evolve onto empty field emits nothing")
	sim.units[active_id].evolution_stage = 3

	# signature: any arena point, with a preview while dragging
	sim.set_pokeballs("player", 5)
	sim.settle()
	_requests.clear()
	var sig: Dictionary = sim.grant_signature(active_id)
	_dispatch()
	await process_frame
	cid = str(sig["card_id"])
	_check(hud.get_card_rect(cid) == hud.get_signature_slot_rect(), "active signature card sits in signature slot")
	var sp := ar.position + ar.size * Vector2(0.62, 0.3)
	await _settle()
	_mouse(hud.get_card_rect(cid).get_center(), true)
	_mouse_move(sp + Vector2(0, 40), sp + Vector2(0, 40) - hud.get_card_rect(cid).get_center())
	_mouse_move(sp, Vector2(0, -40))
	await process_frame
	_check(hud.is_dragging(), "signature drag in progress")
	var pv: Dictionary = view.get_aim_preview()
	_check(str(pv.get("kind", "")) == "signature" and str(pv.get("unit_id", "")) == active_id and bool(pv.get("valid", false)), "signature drag shows valid preview (got %s)" % str(pv))
	_check(not view.get_aim_shape().is_empty(), "signature preview shape computed")
	var aimed_world: Vector2 = view.screen_to_world(sp)
	_mouse(sp, false)
	await process_frame
	_check(_requests.size() == 1 and str(_requests[0][0]) == cid, "signature emits once (got %s)" % str(_requests))
	if _requests.size() == 1:
		var tgt2: Dictionary = _requests[0][1]
		_check((tgt2.get("point", Vector2(-1, -1)) as Vector2).distance_to(aimed_world) < 0.01, "signature target point (got %s)" % str(tgt2))
	_check(not sim.telegraphs.is_empty(), "mock started telegraph from HUD request")
	await _teardown()


# --- Target strip: unavailable bench members and reasons

func _test_partner_chip_reasons() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	_give("partner")
	sim.units["player_2"].partner_cooldown = 3.4
	sim.units["player_1"].hp = 0
	sim.units["player_1"].state = "fainted"
	await process_frame
	for loc: String in ["en", "zh_CN"]:
		Loc.set_locale(loc)
		var fainted: Dictionary = _chip("partner", "player_1")
		var cool: Dictionary = _chip("partner", "player_2")
		_check(not bool(fainted.get("legal", true)) and str(fainted.get("label", "")) == Loc.t("battle.chip.fainted"), "%s: fainted chip (got %s)" % [loc, str(fainted)])
		_check(not bool(cool.get("legal", true)) and str(cool.get("label", "")) == Loc.t("battle.chip.cooldown", {"seconds": 4}), "%s: cooldown chip (got %s)" % [loc, str(cool)])
		_check(str(cool.get("reason", "")) == "partner_cooldown", "%s: cooldown chip reason id" % loc)
		var cid := _card_id("partner")
		var st: Dictionary = hud.get_card_state(cid)
		_check(str(st.get("reason", "")) == "partner_cooldown" and str(st.get("reason_short", "")) == Loc.t("battle.short.partner_cooldown", {"seconds": 4}), "%s: partner card face shows cooldown (got %s)" % [loc, str(st)])
		# The drag layer draws the bar and its reasons without errors
		await _settle()
		_touch(hud.get_card_rect(cid).get_center(), true)
		_touch_move((cool["rect"] as Rect2).get_center(), Vector2(0, -200))
		await process_frame
		_check(hud.is_dragging() and str((hud.get("_hover_target") as Dictionary).get("blocked_reason", "")) == "partner_cooldown", "%s: hovering blocked chip" % loc)
		_touch((cool["rect"] as Rect2).get_center(), false)
		await process_frame
		_check(_requests.is_empty(), "%s: blocked chip no request" % loc)
	Loc.set_locale("en")
	await _teardown()


# --- Invalid drops, cancelling and taps

func _test_illegal_and_cancel() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	_give("shield")
	_give("swap")
	await process_frame
	var ar: Rect2 = view.get_arena_screen_rect()
	var cid := _card_id("shield")
	var slot: Rect2 = hud.get_card_rect(cid)
	# A shield far from the own unit is refused
	_sounds.clear()
	await _drag(slot.get_center(), ar.position + Vector2(20, 20), "touch")
	_check(_requests.is_empty(), "shield on empty field emits nothing")
	_check(not hud.is_dragging(), "drag ended")
	_check((hud.get("_flyback") as Dictionary).has(cid), "card flies back after illegal drop")
	_check(view.get_aim_preview().is_empty(), "preview cleared after illegal drop")
	_check(_sounds == ["card_pick", "card_return"], "illegal drop sounds (got %s)" % str(_sounds))
	for i in 20:
		await process_frame
	hud.call("_process", 0.5)
	_check(hud.get_card_rect(cid) == slot, "card back in its slot")
	# Back into the hand cancels
	await _drag(slot.get_center(), slot.get_center() + Vector2(150, -20), "mouse")
	_check(_requests.is_empty(), "drag back into hand area emits nothing")
	# A swap card on empty ground is refused
	await _drag(hud.get_card_rect(_card_id("swap")).get_center(), ar.position + Vector2(ar.size.x * 0.5, 30), "touch")
	_check(_requests.is_empty(), "swap on empty field emits nothing")
	# A tap on shield or evolve acts on the own unit; when unaffordable it only shows the tip
	sim.set_pokeballs("player", 0)
	_dispatch()
	_sounds.clear()
	await _tap(slot.get_center())
	_check(_requests.is_empty(), "tap on unplayable shield does not play")
	var tip: Dictionary = hud.get("_tip")
	_check(not tip.is_empty() and BattleText.resolve(tip["title"]).begins_with(BattleText.resolve(BattleText.card_ref("shield", _cfg()))), "tap shows card tip (got %s)" % str(tip))
	_check(_sounds == ["ui_click"], "tap plays ui_click (got %s)" % str(_sounds))
	sim.set_pokeballs("player", 5)
	_dispatch()
	_sounds.clear()
	await _tap(slot.get_center())
	_check(_requests == [[cid, {"unit_id": str(sim.active["player"])}]], "tap plays shield on own active (got %s)" % str(_requests))
	_check(_sounds == ["ui_click", "card_drop"], "tap-to-play sounds (got %s)" % str(_sounds))
	await _teardown()


# --- Opponent perspective

func _test_opponent_flip() -> void:
	await _setup_scene(Vector2i(720, 1280), "opponent")
	sim.clear_hand("opponent")
	sim.set_pokeballs("opponent", 5)
	# The signature slot only exists for a final-stage active.
	var own = sim.units["opponent_0"]
	own.evolution_stage = own.max_evolution_stage
	var sig: Dictionary = sim.grant_signature("opponent_0")
	_give("partner")
	_give("evolve")
	await process_frame
	_check(hud.get_card_rect(str(sig["card_id"])) == hud.get_signature_slot_rect(), "opponent viewer: own signature in slot")
	var ar: Rect2 = view.get_arena_screen_rect()
	var own_screen: Vector2 = view.get_unit_screen_position("opponent_0")
	_check(own_screen.y > ar.get_center().y, "opponent viewer: own unit shown in lower half (%s)" % own_screen)
	var sp := ar.position + ar.size * Vector2(0.25, 0.2)
	await _drag(hud.get_card_rect(str(sig["card_id"])).get_center(), sp, "touch")
	_check(_requests.size() == 1, "opponent signature emits once (got %d)" % _requests.size())
	if _requests.size() == 1:
		var pt: Vector2 = (_requests[0][1] as Dictionary).get("point", Vector2(-1, -1))
		var expect: Vector2 = Vector2(480, 576) - (sp - ar.position) / view.view_scale
		_check(pt.distance_to(expect) < 0.01, "opponent: flipped world point %s expect %s" % [pt, expect])
		_check(pt.x > 240.0 and pt.y > 288.0, "opponent: upper-left screen maps to world lower-right")
	own.evolution_stage = 1
	# The partner bar lists the opponent's own team
	var chips: Array = hud.get_drop_chips("partner")
	_check(chips.size() == 2 and str(chips[0]["unit_id"]) == "opponent_1" and str(chips[1]["unit_id"]) == "opponent_2", "opponent: partner chips list own team (got %s)" % str(chips))
	_requests.clear()
	await _drag(hud.get_card_rect(_card_id("partner")).get_center(), (chips[1]["rect"] as Rect2).get_center(), "mouse")
	_check(_requests.size() == 1 and (_requests[0][1] as Dictionary) == {"unit_id": "opponent_2"}, "opponent: partner target (got %s)" % str(_requests))
	# The own partner is in the lower half
	sim.settle()
	_dispatch()
	await process_frame
	_check(view.get_unit_screen_position("opponent_2").y > ar.get_center().y, "opponent: own partner in lower half")
	# Drag evolve onto the YOU card
	_requests.clear()
	sim.set_pokeballs("opponent", 5)
	await _drag(hud.get_card_rect(_card_id("evolve")).get_center(), hud.get_status_card_rect("you").get_center(), "touch")
	_check(_requests.size() == 1 and (_requests[0][1] as Dictionary) == {"unit_id": str(sim.active["opponent"])}, "opponent: evolve onto YOU card (got %s)" % str(_requests))
	await _teardown()


# --- Touch with emulated mouse

func _test_touch_mouse_dedupe() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	var ar: Rect2 = view.get_arena_screen_rect()
	for order: String in ["touch_first", "mouse_first"]:
		sim.clear_hand("player")
		sim.set_pokeballs("player", 5)
		sim.settle()
		var active_id: String = str(sim.active["player"])
		sim.units[active_id].state = "idle"
		sim.units[active_id].evolution_stage = sim.units[active_id].max_evolution_stage
		var c: Dictionary = sim.grant_signature(active_id)
		_dispatch()
		await process_frame
		_requests.clear()
		await _settle()
		var from: Vector2 = hud.get_card_rect(str(c["card_id"])).get_center()
		var to := ar.get_center()
		if order == "touch_first":
			_touch(from, true)
			_mouse(from, true, -1)
		else:
			_mouse(from, true, -1)
			_touch(from, true)
		var prev := from
		for i in range(1, 6):
			var p := from.lerp(to, float(i) / 5.0)
			if order == "touch_first":
				_touch_move(p, p - prev)
				_mouse_move(p, p - prev, -1)
			else:
				_mouse_move(p, p - prev, -1)
				_touch_move(p, p - prev)
			prev = p
		await process_frame
		if order == "touch_first":
			_touch(to, false)
			_mouse(to, false, -1)
		else:
			_mouse(to, false, -1)
			_touch(to, false)
		await process_frame
		_check(_requests.size() == 1, "%s: touch + emulated mouse plays once (got %d)" % [order, _requests.size()])
		_check(not hud.is_dragging(), "%s: no lingering drag" % order)
		# End the signature so the next round can create one
		sim.telegraphs.clear()
		sim.units[active_id].state = "idle"
	# A second real drag right after it works too, elsewhere
	sim.set_pokeballs("player", 5)
	var c2: Dictionary = sim.give_card("player", "shield")
	_dispatch()
	await process_frame
	_requests.clear()
	_touch(hud.get_card_rect(str(c2["card_id"])).get_center(), true)
	var to2: Vector2 = view.get_unit_screen_position(str(sim.active["player"]))
	_touch_move(to2, Vector2(0, -100))
	await process_frame
	_touch(to2, false)
	await process_frame
	_check(_requests.size() == 1, "next real drag works (got %d)" % _requests.size())
	await _teardown()


# --- Rejections

func _test_rejection() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 0)
	var cid := _give("shield")
	await process_frame
	var st: Dictionary = hud.get_card_state(cid)
	# The card says how many balls are missing
	_check(not bool(st.get("ok", true)) and str(st.get("reason_short", "")) == Loc.t("battle.short.need_balls", {"count": 1}), "card shows how many balls are missing (got %s)" % str(st))
	_sounds.clear()
	await _drag(hud.get_card_rect(cid).get_center(), view.get_unit_screen_position("player_0"), "mouse")
	# A legal drop still sends the request, because the server decides. The refusal shakes the card,
	# shows a text and returns it
	_check(_requests.size() == 1, "low-ball drop still requests (authority decides)")
	var expect := BattleText.resolve(BattleText.reject_ref("insufficient_pokeballs"))
	_check(hud.get_feedback_text() == expect, "rejection feedback (got %s, expect %s)" % [hud.get_feedback_text(), expect])
	_check((hud.get("_shake_start") as Dictionary).has(cid), "rejected card shakes")
	_check(not (hud.get("_pending") as Dictionary).has(cid), "rejected card no longer pending")
	_check(hud.get_card_rect(cid).size.x > 0.0, "rejected card still in hand")
	_check(_sounds == ["card_pick", "card_drop", "card_reject"], "rejection sounds (got %s)" % str(_sounds))
	# An unknown reason from the network falls back to a generic text, never a raw key
	hud.handle_event({"type": "card_rejected", "side": "player", "card_id": cid, "reason": "weird_reason"})
	_check(not hud.get_feedback_text().begins_with("reject."), "unknown reason not shown as raw key (%s)" % hud.get_feedback_text())
	# Remote: when no ack arrives, the pending card returns after a timeout
	_apply_to_sim = false
	sim.set_pokeballs("player", 5)
	await _drag(hud.get_card_rect(cid).get_center(), view.get_unit_screen_position("player_0"), "touch")
	_check((hud.get("_pending") as Dictionary).has(cid), "card pending while waiting for result")
	hud.call("_process", 2.0)
	_check(not (hud.get("_pending") as Dictionary).has(cid), "pending times out")
	_apply_to_sim = true
	await _teardown()


# --- Automatic signature card states

func _test_auto_signature_card() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 0)
	var sig: Dictionary = sim.grant_signature("player_0")
	_dispatch()
	await process_frame
	var cid: String = str(sig["card_id"])
	var st: Dictionary = hud.get_card_state(cid)
	_check(str(st.get("status_text", "x")) == "", "stage 1: no auto status (got %s)" % str(st))
	sim.evolve_unit("player_0")
	_dispatch()
	sim.units["player_0"].signature_ready_time = 1.0
	await process_frame
	await process_frame
	st = hud.get_card_state(cid)
	var window: float = float(sim.config.card("signature").get("manual_priority_window", 4.0))
	var left: float = view.get_auto_countdown("player_0")
	_check(left > 0.0 and left <= window - 0.9, "view countdown after ready time 1.0 (%.2f)" % left)
	_check(str(st.get("status_text", "")) == Loc.t("battle.card.auto_in", {"seconds": "%.1f" % left}), "max stage: card shows auto countdown (got %s)" % str(st))
	sim.units["player_0"].signature_ready_time = window + 0.5
	await process_frame
	await process_frame
	st = hud.get_card_state(cid)
	_check(str(st.get("status_text", "")) == Loc.t("battle.card.auto"), "after window: card shows AUTO (got %s)" % str(st))
	# Automatic release texts for both sides
	hud.handle_event({"type": "card_played", "side": "player", "card_id": cid, "def_id": "signature", "kind": "signature", "arg": "", "unit_id": "player_0", "target": {"point": Vector2(240, 200)}, "cost": 0, "auto": true})
	_check(hud.get_feedback_text() == BattleText.t("battle.feed.auto_cast", {"move": _mname(str(sim.units["player_0"].signature_move_id))}), "own auto cast feedback (got %s)" % hud.get_feedback_text())
	hud.handle_event({"type": "card_played", "side": "opponent", "card_id": "opponent_c9", "def_id": "signature", "kind": "signature", "arg": "", "unit_id": "opponent_0", "target": {"point": Vector2(240, 400)}, "cost": 0, "auto": true})
	_check(hud.get_feedback_text() == BattleText.t("battle.feed.rival_auto_cast", {"who": Loc.t("battle.who.rival"), "move": _mname("flamethrower")}), "rival auto cast alert (got %s)" % hud.get_feedback_text())
	_check(float((hud.get("_alert_until") as Dictionary)["opponent"]) > float(hud.get("_clock")), "rival auto cast flashes rival status card")
	await _teardown()


# --- Recycling

func _test_recycle() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	var cid := _give("evolve")
	_give("shield")
	await process_frame
	await process_frame
	for uid in sim.teams["player"]:
		sim.units[uid].evolution_stage = sim.units[uid].max_evolution_stage
	sim.advance(1.0 / 30.0)
	var saw_recycle := false
	for ev in sim.drain_events():
		if str(ev["type"]) == "card_recycled":
			saw_recycle = true
		hud.handle_event(ev)
		view.handle_event(ev)
	_check(saw_recycle, "mock recycled the dead evolve card")
	_check(hud.get_recycling_ids().has(cid), "recycled card plays vanish animation")
	_check(hud.get_card_rect(cid).size.x == 0.0, "recycled card left the hand")
	_check(hud.get_feedback_text() == BattleText.t("battle.feed.recycled", {"card": BattleText.card_ref("evolve", _cfg()), "percent": 50}), "recycle feedback (got %s)" % hud.get_feedback_text())
	await process_frame
	hud.call("_process", 1.0)
	_check(hud.get_recycling_ids().is_empty(), "recycle animation ends")
	# The opponent's recycle event, without card_id and def_id, does not affect the own hand
	hud.handle_event({"type": "card_recycled", "side": "opponent", "reason": "no_bench", "refund": 0.5})
	_check(hud.get_recycling_ids().is_empty(), "rival recycle ignored")
	await _teardown()


# --- Overlays, banners and click-through

func _test_overlay_and_passthrough() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	var field: Rect2 = hud.get_field_rect()
	hud.set_status_banner("Opponent disconnected 24s")
	await process_frame
	_below_clicks = 0
	await _settle()
	_mouse(field.get_center(), true)
	_mouse(field.get_center(), false)
	await _settle()
	_touch(field.get_center() + Vector2(40, 60), true)
	_touch(field.get_center() + Vector2(40, 60), false)
	_check(_below_clicks >= 2, "field clicks pass through to node below (got %d)" % _below_clicks)
	_check(not hud.call("_has_point", field.get_center()), "_has_point false in field")
	_check(hud.call("_has_point", hud.get_hand_slot_rect(0).get_center()), "_has_point true on hand")
	_check(hud.get("_banner") == "Opponent disconnected 24s", "status banner shown as given (localized by caller)")
	hud.set_status_banner("")
	_below_clicks = 0
	await _settle()
	_mouse(hud.get_hand_slot_rect(1).get_center(), true)
	_mouse(hud.get_hand_slot_rect(1).get_center(), false)
	_check(_below_clicks == 0, "hand click not leaked below")

	# Solo: play again and main menu
	hud.handle_event({"type": "battle_ended", "time": 95.0, "winner": "player", "reason": "knockout"})
	_check(hud.is_overlay_visible(), "overlay visible after battle_ended")
	# After a knockout the panel waits for the arena's end beat; a tap before it only skips and
	# presses nothing
	_check(hud.get_result_intro_progress() < 1.0, "knockout result waits for the arena end beat")
	_restarts = 0
	await _settle()
	var rr0: Rect2 = hud.get_result_button_rect("rematch")
	_mouse(rr0.get_center(), true)
	_mouse(rr0.get_center(), false)
	_check(_restarts == 0 and is_equal_approx(hud.get_result_intro_progress(), 1.0), "tap during the end beat skips to the panel without pressing REMATCH")
	_check(hud.get_result_text() == "%s|%s" % [Loc.t("battle.result.victory"), Loc.t("battle.result.reason.knockout")], "result text (got %s)" % hud.get_result_text())
	_check(hud.get_result_button_label("rematch") == Loc.t("battle.result.rematch") and hud.get_result_button_label("exit") == Loc.t("battle.result.menu"), "solo labels")
	_requests.clear()
	_below_clicks = 0
	await _settle()
	_mouse(field.get_center(), true)
	_mouse(field.get_center(), false)
	_check(_below_clicks == 0, "overlay blocks field passthrough")
	_restarts = 0
	_exits = 0
	await _settle()
	var rr: Rect2 = hud.get_result_button_rect("rematch")
	_touch(rr.get_center(), true)
	_mouse(rr.get_center(), true, -1)
	_touch(rr.get_center(), false)
	_mouse(rr.get_center(), false, -1)
	_check(_restarts == 1, "REMATCH emits restart_requested once (got %d)" % _restarts)
	await _settle()
	var er: Rect2 = hud.get_result_button_rect("exit")
	_mouse(er.get_center(), true)
	_mouse(er.get_center(), false)
	_check(_exits == 1, "MENU emits exit_requested (got %d)" % _exits)
	_check(not rr.intersects(er), "result buttons do not overlap")
	# The gear still works above the result
	_settings = 0
	await _tap(hud.get_settings_button_rect().get_center())
	_check(_settings == 1, "gear works on result overlay (got %d)" % _settings)

	# Duo: vote for a rematch, or leave
	hud.setup(sim, "player")
	_check(not hud.is_overlay_visible(), "setup() hides overlay")
	hud.set_result_actions("duo")
	hud.handle_event({"type": "battle_ended", "time": 50.0, "winner": "opponent", "reason": "forfeit"})
	hud.skip_result_intro()
	_check(hud.get_result_text() == "%s|%s" % [Loc.t("battle.result.defeat"), Loc.t("battle.result.reason.forfeit")], "duo defeat text (got %s)" % hud.get_result_text())
	_check(hud.get_result_button_label("exit") == Loc.t("battle.result.leave"), "duo labels")
	_restarts = 0
	_exits = 0
	await _settle()
	_mouse(rr.get_center(), true)
	_mouse(rr.get_center(), false)
	_check(_restarts == 1 and hud.get_result_button_label("rematch") == Loc.t("battle.result.waiting"), "duo rematch votes and waits")
	await _settle()
	_mouse(rr.get_center(), true)
	_mouse(rr.get_center(), false)
	_check(_restarts == 1, "duo rematch vote only once (got %d)" % _restarts)
	await _settle()
	_touch(er.get_center(), true)
	_touch(er.get_center(), false)
	_check(_exits == 1, "LEAVE emits exit_requested")
	hud.set_result_actions("REMATCH", "LEAVE")
	_check(hud.get_result_button_label("exit") == Loc.t("battle.result.leave"), "legacy set_result_actions form -> duo")
	hud.set_result_actions("REMATCH", "MENU")
	_check(hud.get_result_button_label("exit") == Loc.t("battle.result.menu"), "legacy set_result_actions form -> solo")

	_layouts.clear()
	vp.size = Vector2i(720, 1600)
	await process_frame
	_check(not _layouts.is_empty(), "layout_changed emitted on resize")
	if not _layouts.is_empty():
		var r: Rect2 = _layouts[_layouts.size() - 1]
		_check(is_equal_approx(r.end.y, 1600.0 - 316.0), "resized field rect bottom (got %s)" % str(r))
		_check(view.field_rect == r, "arena view follows layout")
	await _teardown()


# --- Event text

func _test_event_feedback() -> void:
	var h: Control = BattleHud.new()
	h.size = Vector2(720, 1280)
	sim = MockSim.new()
	h.setup(sim, "player")
	var cfg := _cfg()
	_check(h.get_feedback_text() == Loc.t("battle.feed.default"), "default feedback")
	var feed := func(ev: Dictionary) -> String:
		h.handle_event(ev)
		return h.get_feedback_text()
	var reset := func() -> void:
		h.set("_feedback_until", -1.0)
	var T := func(key: String, params: Dictionary = {}) -> String:
		return BattleText.t(key, params)
	_check(feed.call({"type": "signature_telegraph", "telegraph_id": "t1", "unit_id": "opponent_1", "side": "opponent", "move_id": "solar_beam", "windup": 1.4}) == T.call("battle.feed.rival_sig_charging", {"who": Loc.t("battle.who.rival"), "move": _mname("solar_beam")}), "rival telegraph text")
	_check(int(h.get("_feedback_priority")) == 3, "rival telegraph is an alert")
	# Low-priority texts do not replace the warning of an opponent's signature
	_check(feed.call({"type": "card_drawn", "side": "player", "card": {"card_id": "player_c9", "def_id": "shield", "kind": "shield", "arg": "", "unit_id": "", "move_id": ""}, "reason": "natural"}) == T.call("battle.feed.rival_sig_charging", {"who": Loc.t("battle.who.rival"), "move": _mname("solar_beam")}), "card_drawn does not override alert")
	_check(feed.call({"type": "barrel_warning", "barrel_id": "b1", "position": Vector2(100, 100), "land_in": 1.0}) == T.call("battle.feed.rival_sig_charging", {"who": Loc.t("battle.who.rival"), "move": _mname("solar_beam")}), "barrel warning does not override alert")
	_check(feed.call({"type": "signature_resolved", "telegraph_id": "t1", "unit_id": "opponent_1", "side": "opponent", "move_id": "solar_beam", "hit_ids": []}) == T.call("battle.feed.dodged", {"move": _mname("solar_beam")}), "rival miss -> dodged")
	_check(feed.call({"type": "signature_resolved", "telegraph_id": "t2", "unit_id": "player_0", "side": "player", "move_id": "thunderbolt", "hit_ids": ["opponent_0"]}) == T.call("battle.feed.sig_hit", {"move": _mname("thunderbolt")}), "own hit text")
	_check(feed.call({"type": "signature_cancelled", "telegraph_id": "t3", "unit_id": "player_0", "side": "player", "reason": "fainted"}) == T.call("battle.feed.sig_interrupted", {"move": _mname("thunderbolt")}), "own cancel text")
	_check(feed.call({"type": "signature_cancelled", "telegraph_id": "t4", "unit_id": "opponent_0", "side": "opponent", "reason": "swapped"}) == T.call("battle.feed.rival_sig_cancelled", {"who": Loc.t("battle.who.rival"), "move": _mname("flamethrower")}), "rival cancel text")
	reset.call()
	_check(feed.call({"type": "shield_applied", "unit_id": "player_0", "side": "player", "duration": 2.0, "reduction": 0.4}) == T.call("battle.feed.shield_up", {"pct": 40, "seconds": 2}), "own shield text")
	_check(feed.call({"type": "card_played", "side": "player", "card_id": "player_c3", "def_id": "swap", "kind": "swap", "arg": "", "unit_id": "", "target": {"unit_id": "player_1"}, "cost": 1}) == T.call("battle.feed.go", {"name": _uname("player_1")}), "own swap card")
	_check(feed.call({"type": "card_played", "side": "opponent", "card_id": "opponent_c4", "def_id": "shield", "kind": "shield", "arg": "", "unit_id": "", "target": {"unit_id": "opponent_0"}, "cost": 1}) == T.call("battle.feed.rival_shield", {"who": Loc.t("battle.who.rival"), "name": _uname("opponent_0")}), "rival shield card")
	_check(feed.call({"type": "signature_ready", "side": "player", "unit_id": "player_0", "card": {}}) == T.call("battle.feed.sig_ready", {"move": _mname("thunderbolt")}), "signature ready text")
	reset.call()
	_check(feed.call({"type": "card_drawn", "side": "player", "card": {"card_id": "player_c9", "def_id": "partner", "kind": "partner", "arg": "", "unit_id": "", "move_id": ""}, "reason": "hit"}) == T.call("battle.feed.drew", {"card": BattleText.card_ref("partner", cfg)}), "card drawn text")
	var last: String = h.get_feedback_text()
	_check(feed.call({"type": "card_drawn", "side": "opponent", "card": {}, "reason": "hit"}) == last, "rival draw ignored")
	reset.call()
	_check(feed.call({"type": "pokeballs_changed", "side": "player", "pokeballs": 3, "delta": 1, "reason": "damage_taken"}) == T.call("battle.feed.ball_from_damage"), "pokeball from damage text")
	_check(feed.call({"type": "card_rejected", "side": "player", "card_id": "player_c1", "reason": "partner_cooldown"}) == BattleText.resolve(BattleText.reject_ref("partner_cooldown")), "rejected partner cooldown text")
	last = h.get_feedback_text()
	_check(feed.call({"type": "card_rejected", "side": "opponent", "card_id": "opponent_c1", "reason": "unit_busy"}) == last, "rival rejection ignored")
	_check(feed.call({"type": "unit_fainted", "unit_id": "player_1", "side": "player"}) == T.call("battle.feed.fainted", {"name": _uname("player_1")}), "faint text")
	_check(feed.call({"type": "unit_swapped", "side": "player", "out_id": "player_1", "in_id": "player_0", "forced": true}) == T.call("battle.feed.forced_swap", {"out": _uname("player_1"), "in": _uname("player_0")}), "forced swap text")
	# Normal priority does not replace an important text still on screen
	_check(feed.call({"type": "terrain_expired", "terrain": "grass"}) == T.call("battle.feed.forced_swap", {"out": _uname("player_1"), "in": _uname("player_0")}), "lower priority waits")
	reset.call()
	_check(feed.call({"type": "terrain_expired", "terrain": "grass"}) == T.call("battle.feed.field_expired", {"field": BattleText.terrain_ref("grass", cfg)}), "terrain expired text")
	# Partners
	reset.call()
	_check(feed.call({"type": "partner_summoned", "side": "player", "unit_id": "player_2", "duration": 8.0}) == T.call("battle.feed.partner_in", {"name": _uname("player_2")}), "own partner in")
	_check(feed.call({"type": "partner_summoned", "side": "opponent", "unit_id": "opponent_1", "duration": 8.0}) == T.call("battle.feed.rival_partner_in", {"who": Loc.t("battle.who.rival"), "name": _uname("opponent_1")}), "rival partner in (alert)")
	_check(int(h.get("_feedback_priority")) == 3, "rival partner is an alert")
	_check(float((h.get("_alert_until") as Dictionary)["opponent"]) > float(h.get("_clock")), "rival partner flashes status card")
	reset.call()
	_check(feed.call({"type": "partner_skill_used", "side": "player", "unit_id": "player_2", "move_id": "heal_pulse", "target_id": "player_0", "position": Vector2(200, 400)}) == T.call("battle.feed.partner_skill", {"name": _uname("player_2"), "move": _mname("heal_pulse")}), "own partner skill")
	_check(feed.call({"type": "partner_skill_used", "side": "opponent", "unit_id": "opponent_1", "move_id": "shell_guard", "target_id": "opponent_0", "position": Vector2(200, 100)}) == T.call("battle.feed.rival_partner_skill", {"who": Loc.t("battle.who.rival"), "move": _mname("shell_guard")}), "rival partner skill")
	reset.call()
	_check(feed.call({"type": "partner_returned", "side": "player", "unit_id": "player_2", "reason": "timeout"}) == T.call("battle.feed.partner_back", {"name": _uname("player_2")}), "own partner back")
	reset.call()
	_check(feed.call({"type": "partner_returned", "side": "opponent", "unit_id": "opponent_1", "reason": "timeout"}) == T.call("battle.feed.rival_partner_back", {"who": Loc.t("battle.who.rival")}), "rival partner back")
	# Evolution
	reset.call()
	_check(feed.call({"type": "evolved", "side": "player", "unit_id": "player_1", "stage": 2, "max_stage": 3, "name_key": "pokemon.squirtle.stage2", "auto_signature_unlocked": false, "max_hp": 230, "hp": 200}) == T.call("battle.feed.evolved", {"name": BattleText.content_ref("pokemon.squirtle.stage2", "Squirtle"), "stage": 2}), "own evolved")
	_check(feed.call({"type": "evolved", "side": "player", "unit_id": "player_0", "stage": 2, "max_stage": 2, "name_key": "pokemon.pikachu.stage2", "auto_signature_unlocked": true, "max_hp": 212, "hp": 200}) == T.call("battle.feed.evolved", {"name": BattleText.content_ref("pokemon.pikachu.stage2", "Pikachu"), "stage": 2}), "own evolved without redundant auto-unlock text")
	_check(feed.call({"type": "evolved", "side": "opponent", "unit_id": "opponent_0", "stage": 2, "max_stage": 3, "name_key": "pokemon.charmander.stage2", "auto_signature_unlocked": false, "max_hp": 218, "hp": 200}) == T.call("battle.feed.rival_evolved", {"who": Loc.t("battle.who.rival"), "name": BattleText.content_ref("pokemon.charmander.stage2", "Charmander"), "stage": 2}), "rival evolved (alert)")
	_check(int(h.get("_feedback_priority")) == 3, "rival evolve is an alert")
	# Statuses, skills and field moves
	reset.call()
	_check(feed.call({"type": "status_applied", "unit_id": "player_0", "side": "player", "status": "burn", "duration": 4.0, "source_id": "opponent_0"}) == T.call("battle.feed.status", {"name": _uname("player_0"), "status": BattleText.status_ref("burn")}), "status applied")
	reset.call()
	_check(feed.call({"type": "skill_used", "unit_id": "opponent_2", "side": "opponent", "move_id": "synthesis", "kind": "heal", "target_id": "opponent_2"}) == T.call("battle.feed.rival_skill", {"who": Loc.t("battle.who.rival"), "name": _uname("opponent_2"), "move": _mname("synthesis")}), "rival skill used")
	reset.call()
	_check(feed.call({"type": "terrain_changed", "terrain": "grass", "duration": 15.0, "by_side": "player", "by_unit": "player_2"}) == T.call("battle.feed.field_set", {"name": _uname("player_2"), "field": BattleText.terrain_ref("grass", cfg)}), "own field skill")
	reset.call()
	_check(feed.call({"type": "terrain_changed", "terrain": "grass", "duration": 15.0, "by_side": "opponent", "by_unit": "opponent_2"}) == T.call("battle.feed.rival_field_set", {"who": Loc.t("battle.who.rival"), "field": BattleText.terrain_ref("grass", cfg)}), "rival field skill")
	_check(feed.call({"type": "status_expired", "unit_id": "player_0", "side": "player", "status": "burn"}) == T.call("battle.feed.rival_field_set", {"who": Loc.t("battle.who.rival"), "field": BattleText.terrain_ref("grass", cfg)}), "status expired silent")
	# Barrels
	reset.call()
	_check(feed.call({"type": "barrel_warning", "barrel_id": "b1", "position": Vector2(100, 100), "land_in": 1.0}) == T.call("battle.feed.barrel_incoming"), "barrel incoming")
	reset.call()
	# The reward always reads as poké balls, even for an old draw reward; an opponent's break is not
	# reported
	_check(feed.call({"type": "barrel_broken", "barrel_id": "b1", "position": Vector2(100, 100), "side": "player", "reward_kind": "draw", "amount": 0.5}) == T.call("battle.feed.barrel_reward_ball", {"percent": 50}), "barrel reward is always ball progress")
	reset.call()
	_check(feed.call({"type": "barrel_broken", "barrel_id": "b2", "position": Vector2(100, 100), "side": "player", "reward_kind": "pokeball", "amount": 0.5}) == T.call("battle.feed.barrel_reward_ball", {"percent": 50}), "barrel reward ball")
	reset.call()
	var before_rival_barrel: String = h.get_feedback_text()
	_check(feed.call({"type": "barrel_broken", "barrel_id": "b3", "position": Vector2(100, 100), "side": "opponent", "reward_kind": "pokeball", "amount": 0.5}) == before_rival_barrel, "rival barrel stays out of own feedback")
	reset.call()
	_check(feed.call({"type": "card_recycled", "side": "player", "card_id": "player_c40", "def_id": "partner", "reason": "no_bench", "refund": 0.5}) == T.call("battle.feed.recycled", {"card": BattleText.card_ref("partner", cfg), "percent": 50}), "card recycled text")
	h.call("_process", 5.0)
	_check(h.get_feedback_text() == Loc.t("battle.feed.default"), "feedback reverts to default (got %s)" % h.get_feedback_text())
	# The opponent sees YOU and RIVAL the other way round
	h.setup(sim, "opponent")
	_check(feed.call({"type": "signature_telegraph", "telegraph_id": "t5", "unit_id": "player_0", "side": "player", "move_id": "thunderbolt", "windup": 1.1}) == T.call("battle.feed.rival_sig_charging", {"who": Loc.t("battle.who.rival"), "move": _mname("thunderbolt")}), "opponent viewer sees player as rival")
	h.handle_event({"type": "battle_ended", "time": 50.0, "winner": "opponent", "reason": "knockout"})
	_check(h.get_result_text() == "%s|%s" % [Loc.t("battle.result.victory"), Loc.t("battle.result.reason.knockout")], "opponent viewer wins (got %s)" % h.get_result_text())
	h.handle_event({"type": "battle_ended", "time": 180.0, "winner": "draw", "reason": "time_limit"})
	_check(h.get_result_text() == "%s|%s" % [Loc.t("battle.result.draw"), Loc.t("battle.result.reason.time_limit")], "draw/time up result (got %s)" % h.get_result_text())
	h.free()


# --- ui_sound / settings_requested

func _test_sound_and_settings() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	var cid := _give("shield")
	await process_frame
	# A legal play: card_pick, then card_drop
	_sounds.clear()
	await _drag(hud.get_card_rect(cid).get_center(), view.get_unit_screen_position("player_0"), "touch")
	_check(_sounds == ["card_pick", "card_drop"], "legal drop sounds (got %s)" % str(_sounds))
	# Touch plus emulated mouse sends settings_requested once with ui_click, plays no card and does
	# not pass through
	_sounds.clear()
	_settings = 0
	_requests.clear()
	_below_clicks = 0
	await _settle()
	var g: Vector2 = hud.get_settings_button_rect().get_center()
	_touch(g, true)
	_mouse(g, true, -1)
	_touch(g, false)
	_mouse(g, false, -1)
	await process_frame
	_check(_settings == 1, "settings_requested once (got %d)" % _settings)
	_check(_sounds == ["ui_click"], "gear click sound (got %s)" % str(_sounds))
	_check(_requests.is_empty() and _below_clicks == 0, "gear does not play or leak")
	_check(not hud.get_field_rect().intersects(hud.get_settings_button_rect()), "gear outside the field")
	# Tapping an empty signature slot: ui_click and an explanation of the charge
	_sounds.clear()
	var active = sim.units[str(sim.active["player"])]
	active.evolution_stage = active.max_evolution_stage
	await _tap(hud.get_signature_slot_rect().get_center())
	_check(_sounds == ["ui_click"] and not (hud.get("_tip") as Dictionary).is_empty(), "charge tip tap (got %s)" % str(_sounds))
	await _teardown()


# --- Language switching

func _test_locale_switch() -> void:
	Loc.set_locale("en")
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 3)
	_give("partner")
	_give("shield")
	sim.grant_signature("player_0")
	_dispatch()
	hud.handle_event({"type": "unit_fainted", "unit_id": "opponent_1", "side": "opponent"})
	await process_frame
	var hand_before: Array = sim.get_hand("player")
	var rects_before: Array = []
	for c in hand_before:
		rects_before.append(hud.get_card_rect(str(c["card_id"])))
	var hp_before: int = int(sim.units["player_0"].hp)
	var fb_en: String = hud.get_feedback_text()
	_check(fb_en == BattleText.t("battle.feed.rival_fainted", {"who": Loc.t("battle.who.rival"), "name": _uname("opponent_1")}), "en feedback (got %s)" % fb_en)
	# Switching language while dragging keeps the drag, translates the hint and still plays on
	# release
	var cid := _card_id("partner")
	await _settle()
	_touch(hud.get_card_rect(cid).get_center(), true)
	var chip: Dictionary = _chip("partner", "player_1")
	_touch_move((chip["rect"] as Rect2).get_center(), Vector2(0, -150))
	await process_frame
	_check(hud.is_dragging(), "dragging before switch")
	var hint_en: String = str(hud.call("_drag_hint")[0])
	Loc.set_locale("zh_CN")
	await process_frame
	_check(hud.is_dragging(), "still dragging after switch")
	var hint_zh: String = str(hud.call("_drag_hint")[0])
	_check(hint_zh == BattleText.t("battle.hint.partner_to", {"name": _uname("player_1")}) and hint_zh != hint_en, "drag hint names partner and switched language (%s -> %s)" % [hint_en, hint_zh])
	_check(hud.get_feedback_text() == BattleText.t("battle.feed.rival_fainted", {"who": Loc.t("battle.who.rival"), "name": _uname("opponent_1")}) and hud.get_feedback_text() != fb_en, "feedback re-rendered in zh_CN (%s)" % hud.get_feedback_text())
	_check(str(_chip("partner", "player_1").get("label", "")) == Loc.t("battle.chip.partner"), "chip label in zh_CN")
	_check(int(sim.units["player_0"].hp) == hp_before, "HP unchanged by locale switch")
	var hand_after: Array = sim.get_hand("player")
	_check(hand_after == hand_before, "hand unchanged by locale switch")
	for i in hand_after.size():
		_check(hud.get_card_rect(str(hand_after[i]["card_id"])) == rects_before[i] or str(hand_after[i]["card_id"]) == cid, "card %d keeps slot" % i)
	hud.set("_feedback_until", -1.0)
	_touch((chip["rect"] as Rect2).get_center(), false)
	await process_frame
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": "player_1"}], "release after switch still plays (got %s)" % str(_requests))
	_check(hud.get_feedback_text() == BattleText.t("battle.feed.partner_in", {"name": _uname("player_1")}), "new feedback in zh_CN (%s)" % hud.get_feedback_text())
	# The result text follows the language
	hud.handle_event({"type": "battle_ended", "time": 50.0, "winner": "player", "reason": "knockout"})
	var zh_result: String = hud.get_result_text()
	Loc.set_locale("en")
	_check(hud.get_result_text() != zh_result and hud.get_result_text() == "%s|%s" % [Loc.t("battle.result.victory"), Loc.t("battle.result.reason.knockout")], "result overlay switches back to en")
	await _teardown()


# --- Minimum text size at 360x640 in both languages

func _test_font_floor(locale: String) -> void:
	Loc.set_locale(locale)
	var tag := "360x640 %s" % locale
	await _setup_scene(Vector2i(360, 640), "player")
	# Header height at a width of 360 (scale 0.5)
	_check(is_equal_approx(hud.get_field_rect().position.y, BattleHud.TOP_H * 0.5 + BattleTicker.height_for(hud.size)), tag + " field top")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 1)
	for def_id: String in ["partner", "evolve", "swap", "shield"]:
		sim.give_card("player", def_id)
	sim.units["player_2"].partner_cooldown = 9.0
	sim.evolve_unit("player_0")
	sim.grant_signature("player_0")
	sim.grant_signature("player_1")  # a bench unit's small signature card
	sim.summon_partner("opponent", "opponent_1")
	sim.spawn_barrel(Vector2(240, 300))
	sim.apply_status("player_0", "burn", 5.0)
	sim.apply_status("opponent_0", "mark", 5.0)
	_dispatch()
	hud.handle_event({"type": "signature_telegraph", "telegraph_id": "t9", "unit_id": "opponent_0", "side": "opponent", "move_id": "flamethrower", "windup": 1.1})
	hud.handle_event({"type": "evolved", "side": "opponent", "unit_id": "opponent_0", "stage": 2, "max_stage": 3, "name_key": "pokemon.charmander.stage2", "auto_signature_unlocked": false, "max_hp": 218, "hp": 200})
	hud.set_status_banner(Loc.t("battle.feed.rival_partner_in", {"who": Loc.t("battle.who.rival"), "name": "Charmeleon"}))
	view.handle_event({"type": "damage", "source_id": "opponent_0", "target_id": "player_0", "move_id": "ember", "amount": 12, "effectiveness": 2.0, "terrain_multiplier": 1.5})
	view.handle_event({"type": "barrel_broken", "barrel_id": "bx", "position": Vector2(200, 300), "side": "player", "reward_kind": "pokeball", "amount": 0.5})
	view.handle_event({"type": "evolved", "side": "player", "unit_id": "player_0", "stage": 2, "max_stage": 2, "name_key": "pokemon.pikachu.stage2", "auto_signature_unlocked": true, "max_hp": 212, "hp": 200})
	for i in 3:
		await process_frame
	hud.call("_process", 0.5)  # let the pop-in end, which draws cards smaller for a moment
	hud.take_min_font_px()
	hud.take_overflow_count()
	hud.take_ellipsis_count()
	hud.take_ellipsized_texts()
	view.take_min_text_px()
	await process_frame
	await process_frame
	var hud_min: int = hud.take_min_font_px()
	_check(hud_min >= 10 and hud_min < 9999, tag + " HUD text >= 10px (min %d)" % hud_min)
	_check(hud.take_overflow_count() == 0, tag + " HUD text never overflows")
	var ell: int = hud.take_ellipsis_count()
	_check(ell == 0, tag + " static HUD needs no ellipsis (got %d: %s)" % [ell, str(hud.take_ellipsized_texts())])
	# While dragging: target bar with a cooldown reason, plus the dragged card
	await _settle()
	var cid := _card_id("partner")
	var from: Vector2 = hud.get_card_rect(cid).get_center()
	_touch(from, true)
	_touch_move(from + Vector2(0, -120), Vector2(0, -120))
	await process_frame
	await process_frame
	var drag_min: int = hud.take_min_font_px()
	_check(hud.is_dragging() and drag_min >= 10, tag + " drag layer text >= 10px (min %d)" % drag_min)
	_check(hud.take_overflow_count() == 0, tag + " drag layer never overflows")
	var chips: Array = hud.get_drop_chips("partner")
	_check(chips.size() == 2 and (chips[0]["rect"] as Rect2).size.y >= 50.0, tag + " partner chip >= 50px tall (thumb target)")
	_touch(from + Vector2(0, -120), false)
	await _settle()
	# A tap tip, one of the longest texts
	await _tap(hud.get_card_rect(_card_id("partner")).get_center())
	await process_frame
	var tip_min: int = hud.take_min_font_px()
	_check(tip_min >= 10, tag + " tip text >= 10px (min %d)" % tip_min)
	_check(hud.take_overflow_count() == 0, tag + " tip never overflows")
	var view_min: int = view.take_min_text_px()
	_check(view_min >= 10, tag + " arena overlay text >= 10px (min %d)" % view_min)
	# Recycle animation and result overlay
	hud.handle_event({"type": "card_recycled", "side": "player", "card_id": _card_id("swap"), "def_id": "swap", "reason": "no_bench", "refund": 0.5})
	hud.handle_event({"type": "battle_ended", "time": 50.0, "winner": "player", "reason": "knockout"})
	hud.set_result_actions("duo")
	await process_frame
	await process_frame
	var ov_min: int = hud.take_min_font_px()
	_check(ov_min >= 10, tag + " overlay text >= 10px (min %d)" % ov_min)
	_check(hud.take_overflow_count() == 0, tag + " overlay never overflows")
	await _teardown()
	Loc.set_locale("en")


# --- Card faces and target names

func _take_metrics() -> void:
	hud.take_min_font_px()
	hud.take_overflow_count()
	hud.take_ellipsis_count()
	hud.take_ellipsized_texts()


func _aim_label() -> String:
	for lab in view.get_overlay_labels():
		if str((lab as Dictionary)["kind"]) == "aim":
			return str((lab as Dictionary)["text"])
	return ""


func _test_card_faces(locale: String) -> void:
	Loc.set_locale(locale)
	var tag := "card faces 360x640 %s" % locale
	await _setup_scene(Vector2i(360, 640), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	var ids: Dictionary = {}
	for def_id: String in ["swap", "shield", "partner", "evolve"]:
		ids[def_id] = _give(def_id)
	var sig: Dictionary = sim.grant_signature("player_0")
	_dispatch()
	await process_frame
	await process_frame
	hud.call("_process", 0.5)
	_take_metrics()
	await process_frame
	await process_frame
	var cards: Dictionary = _cfg()["cards"]
	var expect_effect := {
		"swap": Loc.t("battle.card.effect.swap_fixed", {"cost": int(cards["swap"]["cost"])}),  # the fixed swap card
		"shield": Loc.t("battle.card.effect.shield", {"pct": roundi(float(cards["shield"]["damage_reduction"]) * 100.0), "seconds": roundi(float(cards["shield"]["duration"]))}),
		"partner": Loc.t("battle.card.effect.partner", {"seconds": roundi(float(cards["partner"]["duration"]))}),
		"evolve": Loc.t("battle.card.effect.evolve"),
	}
	var expect_targets := {"swap": ["player_1", "player_2"], "partner": ["player_1", "player_2"], "shield": ["player_0"], "evolve": ["player_0"]}
	for def_id: String in ids:
		var f: Dictionary = hud.get_card_face(str(ids[def_id]))
		_check(str(f.get("name", "")) == Loc.t("battle.card.short.%s" % def_id), "%s: %s short name (%s)" % [tag, def_id, str(f)])
		_check(str(f.get("name", "")) != str(cards[def_id].get("display_name", "")), "%s: %s not the abstract config label" % [tag, def_id])
		_check(str(f.get("effect", "")) == str(expect_effect[def_id]), "%s: %s one-line effect (%s)" % [tag, def_id, f.get("effect", "")])
		_check(int(f.get("cost", -1)) == int(cards[def_id]["cost"]), "%s: %s cost balls" % [tag, def_id])
		_check(str(f.get("reason", "x")) == "", "%s: %s playable (no reason)" % [tag, def_id])
		_check(f.get("targets", []) == expect_targets[def_id], "%s: %s target avatars %s" % [tag, def_id, str(f.get("targets", []))])
	var sf: Dictionary = hud.get_card_face(str(sig["card_id"]))
	var move_id: String = str(sig["move_id"])
	var shape_key := "battle.card.effect.signature_line" if str(_cfg()["moves"][move_id].get("shape", "")) == "line" else "battle.card.effect.signature_circle"
	_check(str(sf.get("owner", "")) == BattleText.resolve(_uname("player_0")) and str(sf.get("move", "")) == BattleText.resolve(_mname(move_id)), "%s: signature shows owner + move (%s)" % [tag, str(sf)])
	_check(str(sf.get("effect", "")) == Loc.t(shape_key), "%s: signature effect line" % tag)
	var hud_min: int = hud.take_min_font_px()
	_check(hud_min >= 10 and hud_min < 9999, "%s: text >= 10px (min %d)" % [tag, hud_min])
	_check(hud.take_overflow_count() == 0, "%s: no overflow" % tag)
	var ell: int = hud.take_ellipsis_count()
	_check(ell == 0, "%s: card faces need no ellipsis (%d: %s)" % [tag, ell, str(hud.take_ellipsized_texts())])
	# Unplayable: the target line shows the reason
	sim.set_pokeballs("player", 0)
	_dispatch()
	await process_frame
	# The reason names the missing balls; a swap costs 1
	var swap_cost: int = int(_cfg()["cards"]["swap"].get("cost", 1))
	_check(str(hud.get_card_face(str(ids["swap"])).get("reason", "")) == Loc.t("battle.short.need_balls", {"count": swap_cost}), "%s: unplayable card shows reason (%s)" % [tag, str(hud.get_card_face(str(ids["swap"])).get("reason", ""))])
	await _teardown()
	Loc.set_locale("en")


func _test_swap_target_names(locale: String) -> void:
	Loc.set_locale(locale)
	var tag := "swap names %s" % locale
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	var cid := _give("swap")
	await process_frame
	var n1 := BattleText.resolve(_uname("player_1"))
	var n2 := BattleText.resolve(_uname("player_2"))
	# Two bench units: the bar shows both portraits and names, and the card names neither
	var chips: Array = hud.get_drop_chips("swap")
	_check(chips.size() == 2 and str(chips[0]["name"]) == n1 and str(chips[1]["name"]) == n2, "%s: two reserve chips with names (%s)" % [tag, str(chips)])
	_check(hud.get_card_face(cid)["targets"] == ["player_1", "player_2"], "%s: card face shows both reserve avatars" % tag)
	_check(not str(hud.get_card_face(cid)["name"]).contains(n1) and not str(hud.get_card_face(cid)["effect"]).contains(n1), "%s: card face does not pre-name one target" % tag)
	await _tap_for_tip(cid)
	var tip_body := BattleText.resolve((hud.get("_tip") as Dictionary).get("body", {}))
	_check(tip_body.contains(n1) and tip_body.contains(n2), "%s: tip lists both reserves (%s)" % [tag, tip_body])
	await _settle()
	var from: Vector2 = hud.get_card_rect(cid).get_center()
	_touch(from, true)
	var c0: Vector2 = (chips[0]["rect"] as Rect2).get_center()
	var c1: Vector2 = (chips[1]["rect"] as Rect2).get_center()
	_touch_move(c0, c0 - from)
	await process_frame
	await process_frame
	_check(hud.get_drag_hint_text() == BattleText.t("battle.hint.swap_to", {"name": _uname("player_1")}), "%s: hover first reserve -> swap in name (%s)" % [tag, hud.get_drag_hint_text()])
	_check(str(view.get_aim_preview().get("unit_id", "")) == "player_1", "%s: preview follows hovered reserve" % tag)
	_check(_aim_label() == BattleText.t("battle.fx.aim_swap", {"name": _uname("player_1")}), "%s: field label names first reserve (%s)" % [tag, _aim_label()])
	_touch_move(c1, c1 - c0)
	await process_frame
	await process_frame
	_check(hud.get_drag_hint_text() == BattleText.t("battle.hint.swap_to", {"name": _uname("player_2")}), "%s: hover second reserve -> its name (%s)" % [tag, hud.get_drag_hint_text()])
	_check(_aim_label() == BattleText.t("battle.fx.aim_swap", {"name": _uname("player_2")}), "%s: field label names second reserve (%s)" % [tag, _aim_label()])
	_touch(c1, false)
	await process_frame
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": "player_2"}], "%s: release on second reserve (got %s)" % [tag, str(_requests)])
	# One bench unit left; skip the minimum swap interval so swap_cooldown does not interfere
	sim.settle()
	sim.set("_last_swap", {})
	_requests.clear()
	sim.units["player_0"].hp = 0
	sim.units["player_0"].state = "fainted"
	cid = _give("swap")
	await process_frame
	chips = hud.get_drop_chips("swap")
	_check(chips.size() == 1 and str(chips[0]["unit_id"]) == "player_1" and str(chips[0]["name"]) == n1, "%s: one reserve left -> one chip (%s)" % [tag, str(chips)])
	_check(hud.get_card_face(cid)["targets"] == ["player_1"], "%s: card face shows the only reserve" % tag)
	await _settle()
	from = hud.get_card_rect(cid).get_center()
	_touch(from, true)
	c0 = (chips[0]["rect"] as Rect2).get_center()
	_touch_move(c0, c0 - from)
	await process_frame
	_check(hud.get_drag_hint_text() == BattleText.t("battle.hint.swap_to", {"name": _uname("player_1")}), "%s: only reserve named (%s)" % [tag, hud.get_drag_hint_text()])
	_touch_move(from, from - c0)
	_touch(from, false)
	await process_frame
	_check(_requests.is_empty(), "%s: dragged back -> cancelled" % tag)
	# No bench: the card shows the reason, and so does the bar while dragging
	sim.units["player_1"].hp = 0
	sim.units["player_1"].state = "fainted"
	await process_frame
	var st: Dictionary = hud.get_card_state(cid)
	_check(str(st.get("reason", "")) == "no_bench" and str(hud.get_card_face(cid).get("reason", "")) == Loc.t("battle.short.no_bench"), "%s: no reserve reason on card (%s)" % [tag, str(st)])
	_check(hud.get_drop_chips("swap").is_empty() and (hud.get_card_face(cid)["targets"] as Array).is_empty(), "%s: no chips / avatars without reserves" % tag)
	await _settle()
	var field_pt: Vector2 = view.get_arena_screen_rect().get_center()
	_touch(from, true)
	_touch_move(field_pt, field_pt - from)
	await process_frame
	await process_frame
	_check(hud.get_drag_hint_text() == BattleText.t("battle.hint.blocked", {"reason": BattleText.loc_ref("battle.chip.none_swap")}), "%s: drag explains no reserve (%s)" % [tag, hud.get_drag_hint_text()])
	_touch(field_pt, false)
	await process_frame
	_check(_requests.is_empty(), "%s: no reserve -> no request" % tag)
	await _teardown()
	Loc.set_locale("en")


func _test_evolve_partner_signature_names(locale: String) -> void:
	Loc.set_locale(locale)
	var tag := "names %s" % locale
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	# Evolve: the active unit and its next form
	var cid := _give("evolve")
	await process_frame
	var next_ref := BattleText.creature_ref("pikachu", 2, _cfg())
	var chips: Array = hud.get_drop_chips("evolve")
	_check(chips.size() == 1 and str(chips[0]["next_name"]) == BattleText.resolve(next_ref) and int(chips[0]["next_stage"]) == 2, "%s: evolve chip next form (%s)" % [tag, str(chips)])
	var evo_text := BattleText.t("battle.chip.evolve", {"from": _uname("player_0"), "to": next_ref})
	_check(str(chips[0]["label"]) == evo_text and evo_text.contains(BattleText.ARROW) and evo_text.contains(BattleText.resolve(_uname("player_0"))) and evo_text.contains(BattleText.resolve(next_ref)), "%s: evolve label 'current -> next' (%s)" % [tag, chips[0]["label"]])
	if locale == "zh_CN":
		_check(evo_text == "皮丘 → 皮卡丘", "zh evolve label reads 皮丘 → 皮卡丘 (%s)" % evo_text)
	await _tap_for_tip(cid)
	var tip_body := BattleText.resolve((hud.get("_tip") as Dictionary).get("body", {}))
	_check(tip_body.contains(BattleText.resolve(next_ref)), "%s: evolve tip names next form (%s)" % [tag, tip_body])
	await _settle()
	var from: Vector2 = hud.get_card_rect(cid).get_center()
	var c0: Vector2 = (chips[0]["rect"] as Rect2).get_center()
	_touch(from, true)
	_touch_move(c0, c0 - from)
	await process_frame
	await process_frame
	_check(hud.get_drag_hint_text() == BattleText.t("battle.hint.evolve_to", {"from": _uname("player_0"), "to": next_ref}), "%s: evolve drag hint (%s)" % [tag, hud.get_drag_hint_text()])
	_check(_aim_label() == BattleText.t("battle.fx.aim_evolve", {"from": _uname("player_0"), "to": next_ref}), "%s: evolve field label (%s)" % [tag, _aim_label()])
	_touch(c0, false)
	await process_frame
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": "player_0"}], "%s: evolve request" % tag)
	# Partner: "Summon: name"
	sim.settle()
	_requests.clear()
	sim.set_pokeballs("player", 5)
	cid = _give("partner")
	await process_frame
	chips = hud.get_drop_chips("partner")
	await _settle()
	from = hud.get_card_rect(cid).get_center()
	c0 = (chips[0]["rect"] as Rect2).get_center()
	_touch(from, true)
	_touch_move(c0, c0 - from)
	await process_frame
	await process_frame
	var pu: String = str(chips[0]["unit_id"])
	_check(hud.get_drag_hint_text() == BattleText.t("battle.hint.partner_to", {"name": _uname(pu)}), "%s: partner drag hint names target (%s)" % [tag, hud.get_drag_hint_text()])
	_check(_aim_label() == BattleText.t("battle.fx.aim_partner", {"name": _uname(pu)}), "%s: partner field label (%s)" % [tag, _aim_label()])
	_touch(c0, false)
	await process_frame
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": pu}], "%s: partner request" % tag)
	# Signature: owner and move
	sim.settle()
	_requests.clear()
	sim.set_pokeballs("player", 5)
	var sig: Dictionary = sim.grant_signature(str(sim.active["player"]))
	_dispatch()
	await process_frame
	var owner: String = str(sig["unit_id"])
	var mv: String = str(sig["move_id"])
	await _settle()
	from = hud.get_card_rect(str(sig["card_id"])).get_center()
	var pt: Vector2 = view.world_to_screen(sim.units["opponent_0"].position)
	_touch(from, true)
	_touch_move(pt, pt - from)
	await process_frame
	await process_frame
	_check(hud.get_drag_hint_text() == BattleText.t("battle.hint.sig_release", {"name": _uname(owner), "move": _mname(mv)}), "%s: signature hint names owner + move (%s)" % [tag, hud.get_drag_hint_text()])
	_check(_aim_label() == BattleText.t("battle.fx.aim_signature", {"name": _uname(owner), "move": _mname(mv)}), "%s: signature field label (%s)" % [tag, _aim_label()])
	_touch(pt, false)
	await process_frame
	_check(_requests.size() == 1 and str(_requests[0][0]) == str(sig["card_id"]), "%s: signature request" % tag)
	await _teardown()
	Loc.set_locale("en")


# --- 2v2

func _test_2v2_layout(viewer: String, locale: String) -> void:
	Loc.set_locale(locale)
	var tag := "2v2 %s %s 360x640" % [viewer, locale]
	await _setup_scene(Vector2i(360, 640), viewer, MockSim.default_match_2v2())
	# The 2v2 header is one row (timer and remaining units); seat details open from the left edge
	_check(is_equal_approx(hud.get_field_rect().position.y, BattleHud.TOP_H_2V2 * 0.5 + BattleTicker.height_for(hud.size)), tag + ": one-row scoreboard and ticker (field top %.1f)" % hud.get_field_rect().position.y)
	var mate: String = str(sim.teammates(viewer)[0])
	var foes: Array = sim.enemy_sides(viewer)
	sim.summon_partner(mate, str(sim.teams[mate][1]))
	sim.summon_partner(str(foes[0]), str(sim.teams[foes[0]][2]))
	sim.evolve_unit(str(sim.active[foes[1]]))
	sim.evolve_unit(str(sim.active[viewer]))
	sim.apply_status(str(sim.active[viewer]), "burn", 5.0)
	sim.units[str(sim.active[mate])].hp = 40
	_dispatch()
	await process_frame
	hud.call("_process", 0.5)
	_take_metrics()
	await process_frame
	await process_frame
	var field_top: float = hud.get_field_rect().position.y
	var rects: Dictionary = {}
	for which: String in ["you", "mate", "foe1", "foe2"]:
		var r: Rect2 = hud.get_status_card_rect(which)
		rects[which] = r
		_check(r.size.x > 100.0 and r.size.y >= 30.0, "%s: %s card size %s" % [tag, which, r])
		_check(r.position.x >= 0.0 and r.end.x <= 360.0 and r.position.y >= field_top and r.end.y <= hud.get_field_rect().end.y, "%s: %s card inside the left info drawer %s" % [tag, which, r])
	for a: String in rects:
		for b: String in rects:
			if a < b:
				_check(not (rects[a] as Rect2).intersects(rects[b]), "%s: %s / %s cards do not overlap" % [tag, a, b])
	_check(rects["you"] == hud.get_player_card_rect(viewer) and rects["mate"] == hud.get_player_card_rect(mate), tag + ": you / mate cards map to seats")
	_check(rects["foe1"] == hud.get_player_card_rect(str(foes[0])) and rects["foe2"] == hud.get_player_card_rect(str(foes[1])), tag + ": foe cards map to enemy seats")
	# The seat cards form one column: self, teammate, opponent 1, opponent 2
	_check((rects["you"] as Rect2).position.y < (rects["mate"] as Rect2).position.y and (rects["mate"] as Rect2).position.y < (rects["foe1"] as Rect2).position.y
		and (rects["foe1"] as Rect2).position.y < (rects["foe2"] as Rect2).position.y, tag + ": drawer lists own team first, then enemies")
	for side: String in sim.sides:
		var card: Rect2 = hud.get_player_card_rect(side)
		for uid in sim.teams[side]:
			_check(card.has_point(hud.get_team_dot_center(str(uid))), "%s: %s dot inside its card" % [tag, uid])
	var hud_min: int = hud.take_min_font_px()
	_check(hud_min >= 10 and hud_min < 9999, "%s: text >= 10px (min %d)" % [tag, hud_min])
	_check(hud.take_overflow_count() == 0, tag + ": no overflow")
	var ell: int = hud.take_ellipsis_count()
	_check(ell == 0, "%s: no ellipsis (%d: %s)" % [tag, ell, str(hud.take_ellipsized_texts())])
	await _teardown()
	Loc.set_locale("en")


func _test_2v2_flip() -> void:
	for viewer: String in ["a1", "b1"]:
		var tag := "2v2 flip %s" % viewer
		await _setup_scene(Vector2i(720, 1280), viewer, MockSim.default_match_2v2())
		_check(view.is_flipped() == viewer.begins_with("b"), tag + ": flipped iff B team")
		var ar: Rect2 = view.get_arena_screen_rect()
		for side: String in sim.sides:
			var y: float = view.get_unit_screen_position(str(sim.active[side])).y
			var mine: bool = sim.team_of(side) == sim.team_of(viewer)
			_check((y > ar.get_center().y) == mine, "%s: %s in %s half" % [tag, side, "lower" if mine else "upper"])
		sim.clear_hand(viewer)
		sim.set_pokeballs(viewer, 5)
		var own = sim.units[str(sim.active[viewer])]
		own.evolution_stage = own.max_evolution_stage
		var sig: Dictionary = sim.grant_signature(str(own.id))
		_dispatch()
		await process_frame
		var sp := ar.position + ar.size * Vector2(0.25, 0.2)
		await _drag(hud.get_card_rect(str(sig["card_id"])).get_center(), sp, "touch")
		_check(_requests.size() == 1, tag + ": signature emits once")
		if _requests.size() == 1:
			var pt: Vector2 = (_requests[0][1] as Dictionary).get("point", Vector2(-1, -1))
			_check(pt.distance_to(view.screen_to_world(sp)) < 0.01, tag + ": aim point uses flipped mapping")
			_check((pt.y < 288.0) == (viewer == "a1"), "%s: upper screen = enemy side of the world (%s)" % [tag, pt])
		await _teardown()


func _test_2v2_own_targets_only() -> void:
	var tag := "2v2 targets"
	await _setup_scene(Vector2i(720, 1280), "a1", MockSim.default_match_2v2())
	sim.clear_hand("a1")
	sim.set_pokeballs("a1", 5)
	var cid := _give("shield")
	await process_frame
	var mate_uid: String = str(sim.active["a2"])
	var mate_pos: Vector2 = view.get_unit_screen_position(mate_uid)
	var own_pos: Vector2 = view.get_unit_screen_position(str(sim.active["a1"]))
	_check(mate_pos.distance_to(own_pos) > 150.0, tag + ": own and mate units apart on screen")
	# In 2v2 a shield may protect the teammate's active unit at the player's cost; swap, evolve and
	# partner stay with the own team. Evolve over a teammate is refused with a reason and marked red
	var ecid := _give("evolve")
	await process_frame
	await _settle()
	var from: Vector2 = hud.get_card_rect(ecid).get_center()
	_touch(from, true)
	_touch_move(mate_pos, mate_pos - from)
	await process_frame
	await process_frame
	var blocked_text := BattleText.t("battle.hint.blocked", {"reason": BattleText.loc_ref("battle.hint.not_yours")})
	_check(hud.get_drag_hint_text() == blocked_text, "%s: evolve hovering mate unit explains (%s)" % [tag, hud.get_drag_hint_text()])
	var pv: Dictionary = view.get_aim_preview()
	_check(str(pv.get("kind", "")) == "blocked" and str(pv.get("unit_id", "")) == mate_uid and not bool(pv.get("valid", true)), "%s: mate unit marked invalid on field for evolve (%s)" % [tag, str(pv)])
	_check(_aim_label() == Loc.t("battle.hint.not_yours"), "%s: field label gives the reason (%s)" % [tag, _aim_label()])
	_sounds.clear()
	_touch(mate_pos, false)
	await process_frame
	_check(_requests.is_empty(), tag + ": evolve onto mate unit emits nothing")
	_check(hud.get_feedback_text() == blocked_text and _sounds.has("card_reject"), "%s: blocked feedback + sound (%s %s)" % [tag, hud.get_feedback_text(), str(_sounds)])
	# A shield over the teammate is legal, and the drop targets that unit
	await _settle()
	from = hud.get_card_rect(cid).get_center()
	_touch(from, true)
	_touch_move(mate_pos, mate_pos - from)
	await process_frame
	await process_frame
	pv = view.get_aim_preview()
	_check(str(pv.get("kind", "")) == "shield" and str(pv.get("unit_id", "")) == mate_uid and bool(pv.get("valid", false)), "%s: shield preview on mate active is valid (%s)" % [tag, str(pv)])
	_touch(mate_pos, false)
	await process_frame
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": mate_uid}], "%s: shield onto mate active (got %s)" % [tag, str(_requests)])
	_requests.clear()
	sim.set_pokeballs("a1", 5)
	sim.settle()
	cid = _give("shield")  # the mock removes a played card, so deal a new one
	_dispatch()
	await process_frame
	# The own unit works as usual
	await _drag(hud.get_card_rect(cid).get_center(), own_pos, "touch")
	_check(_requests.size() == 1 and _requests[0] == [cid, {"unit_id": str(sim.active["a1"])}], "%s: shield onto own unit (got %s)" % [tag, str(_requests)])
	# The bar lists only the own bench
	var scid := _give("swap")
	await process_frame
	var ids: Array = hud.get_drop_chips("swap").map(func(c: Dictionary) -> String: return str(c["unit_id"]))
	_check(ids == ["a1_1", "a1_2"], "%s: swap chips are own reserves only (%s)" % [tag, str(ids)])
	_check(hud.get_card_face(scid)["targets"] == ["a1_1", "a1_2"], tag + ": swap face avatars are own reserves")
	# One partner per team: after the teammate's summon no own target accepts a partner
	sim.summon_partner("a2", "a2_1")
	_dispatch()
	var pcid := _give("partner")
	await process_frame
	var pchips: Array = hud.get_drop_chips("partner")
	_check(pchips.size() == 2, tag + ": partner chips list own team")
	for c in pchips:
		_check(not bool((c as Dictionary)["legal"]) and str((c as Dictionary)["reason"]) == "partner_active", "%s: team partner active -> %s blocked (%s)" % [tag, c["unit_id"], c["label"]])
	_check(str(hud.get_card_state(pcid).get("reason", "")) == "partner_active", tag + ": partner card shows partner_active")
	await _teardown()


func _test_2v2_feed_and_result() -> void:
	var h: Control = BattleHud.new()
	h.size = Vector2(720, 1280)
	sim = MockSim.new(1, 0.0, {}, MockSim.default_match_2v2())
	h.setup(sim, "a1")
	var feed := func(ev: Dictionary) -> String:
		h.set("_feedback_until", -1.0)
		h.handle_event(ev)
		return h.get_feedback_text()
	_check(feed.call({"type": "partner_summoned", "side": "a2", "unit_id": "a2_1", "duration": 8.0}) == BattleText.t("battle.feed.mate_partner_in", {"who": Loc.t("battle.who.mate"), "name": _uname("a2_1")}), "2v2: mate partner text")
	_check(feed.call({"type": "partner_summoned", "side": "b1", "unit_id": "b1_1", "duration": 8.0}) == BattleText.t("battle.feed.rival_partner_in", {"who": Loc.t("battle.who.rival"), "name": _uname("b1_1")}) and int(h.get("_feedback_priority")) == 3, "2v2: enemy partner alert")
	_check(float((h.get("_alert_until") as Dictionary).get("b1", -1.0)) > float(h.get("_clock")), "2v2: enemy card flashes")
	_check(feed.call({"type": "signature_telegraph", "telegraph_id": "t1", "unit_id": "a2_0", "side": "a2", "move_id": "flamethrower", "windup": 1.2}) == BattleText.t("battle.feed.mate_sig_charging", {"who": Loc.t("battle.who.mate"), "move": _mname("flamethrower")}), "2v2: mate telegraph is not an alert")
	_check(feed.call({"type": "signature_telegraph", "telegraph_id": "t2", "unit_id": "b2_0", "side": "b2", "move_id": "solar_beam", "windup": 1.2}) == BattleText.t("battle.feed.rival_sig_charging", {"who": Loc.t("battle.who.rival"), "move": _mname("solar_beam")}), "2v2: enemy telegraph alert")
	_check(feed.call({"type": "unit_fainted", "unit_id": "a2_0", "side": "a2"}) == BattleText.t("battle.feed.mate_fainted", {"who": Loc.t("battle.who.mate"), "name": _uname("a2_0")}), "2v2: mate fainted")
	_check(feed.call({"type": "card_played", "side": "a2", "card_id": "a2_c3", "def_id": "swap", "kind": "swap", "arg": "", "unit_id": "", "target": {"unit_id": "a2_1"}, "cost": 1}) == BattleText.t("battle.feed.mate_swapped", {"who": Loc.t("battle.who.mate"), "name": _uname("a2_1")}), "2v2: mate swap")
	_check(feed.call({"type": "evolved", "side": "a2", "unit_id": "a2_0", "stage": 2, "max_stage": 3, "name_key": "pokemon.charmander.stage2", "auto_signature_unlocked": false, "max_hp": 218, "hp": 200}) == BattleText.t("battle.feed.mate_evolved", {"who": Loc.t("battle.who.mate"), "name": BattleText.content_ref("pokemon.charmander.stage2", "Charmander")}), "2v2: mate evolved")
	_check(feed.call({"type": "barrel_broken", "barrel_id": "b1", "position": Vector2(100, 100), "side": "a2", "reward_kind": "draw", "amount": 0.5}) == BattleText.t("battle.feed.mate_barrel", {"who": Loc.t("battle.who.mate")}), "2v2: mate barrel")
	# Results follow winner_team and the viewer's team
	var ended := {"type": "battle_ended", "time": 61.0, "winner": "A", "winner_team": "A", "reason": "knockout"}
	h.set_result_actions("duo")
	h.handle_event(ended)
	_check(h.get_result_text() == "%s|%s" % [Loc.t("battle.result.victory"), Loc.t("battle.result.reason.knockout")], "2v2 a1: team A wins -> victory (%s)" % h.get_result_text())
	_check(h.get_result_team_text() == BattleText.t("battle.result.team_line", {"result": BattleText.loc_ref("battle.result.team_win"), "ours": 6, "theirs": 6}), "2v2 a1: team result line (%s)" % h.get_result_team_text())
	h.set("_rematch_voted", true)
	_check(h.get_result_button_label("rematch") == Loc.t("battle.result.waiting_all"), "2v2: rematch vote waits for all players")
	for viewer: String in ["a2", "b1", "b2"]:
		h.setup(sim, viewer)
		h.handle_event(ended)
		var won: bool = viewer.begins_with("a")
		_check(h.get_result_text().begins_with(Loc.t("battle.result.victory" if won else "battle.result.defeat")), "2v2 %s: %s (%s)" % [viewer, "victory" if won else "defeat", h.get_result_text()])
		_check(h.get_result_team_text().contains(Loc.t("battle.result.team_win" if won else "battle.result.team_lose")), "2v2 %s: team result" % viewer)
	h.setup(sim, "b2")
	h.handle_event({"type": "battle_ended", "time": 180.0, "winner": "draw", "winner_team": "draw", "reason": "time_limit"})
	_check(h.get_result_text().begins_with(Loc.t("battle.result.draw")) and h.get_result_team_text().contains(Loc.t("battle.result.team_draw")), "2v2: draw")
	h.setup(sim, "b2")
	h.handle_event({"type": "battle_ended", "time": 50.0, "winner": "B", "reason": "forfeit"})
	_check(h.get_result_text().begins_with(Loc.t("battle.result.victory")), "2v2: winner without winner_team still read as team (%s)" % h.get_result_text())
	# 1v1 events carry winner_team too; the result is the same, without a team line
	var s1 = MockSim.new()
	h.setup(s1, "opponent")
	h.handle_event({"type": "battle_ended", "time": 50.0, "winner": "player", "winner_team": "A", "reason": "knockout"})
	_check(h.get_result_text().begins_with(Loc.t("battle.result.defeat")) and h.get_result_team_text() == "", "1v1 opponent: defeat, no team line")
	h.setup(s1, "player")
	h.handle_event({"type": "battle_ended", "time": 50.0, "winner": "player", "winner_team": "A", "reason": "knockout"})
	_check(h.get_result_text().begins_with(Loc.t("battle.result.victory")), "1v1 player: victory")
	# The YOU card ends left of the timer
	_check(h.get_status_card_rect("you") == Rect2(18, 8 + BattleTicker.height_for(h.size), 282, 44), "1v1: YOU card sits below the ticker (%s)" % h.get_status_card_rect("you"))
	h.free()


# --- Persistent swap card, hand count, help and status bar

func _swap_rect_is_slot0() -> bool:
	return hud.get_card_rect("player_swap") == hud.get_hand_slot_rect(0)


func _test_v5_fixed_swap(locale: String) -> void:
	Loc.set_locale(locale)
	var tag := "v5 swap %s" % locale
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")  # keeps the fixed swap card
	sim.set_pokeballs("player", 5)
	var hand: Array = sim.get_hand("player")
	_check(hand.size() == 1 and str(hand[0]["card_id"]) == "player_swap", "%s: fixed swap is the first card (%s)" % [tag, str(hand)])
	var ids: Array = []
	for def_id: String in ["shield", "partner", "evolve"]:
		ids.append(_give(def_id))
	var dup := _give("swap")
	await process_frame
	_check(dup == "player_swap" and sim.get_hand("player").size() == 4, "%s: no second swap instance" % tag)
	_check(_swap_rect_is_slot0(), "%s: swap locked in slot 1" % tag)
	for i in 3:
		_check(hud.get_card_rect(str(ids[i])) == hud.get_hand_slot_rect(i + 1), "%s: random card %d in slot %d" % [tag, i, i + 2])
	_check(hud.get_hand_count_text() == Loc.t("battle.hud.hand_count", {"n": 3, "max": 3}), "%s: resource row hand 3/3 (%s)" % [tag, hud.get_hand_count_text()])
	_check(int(sim.get_side_state("player")["hand_count"]) == 4, "%s: protocol hand_count still counts the swap instance" % tag)
	var face: Dictionary = hud.get_card_face("player_swap")
	_check(str(face["effect"]) == Loc.t("battle.card.effect.swap_fixed", {"cost": 1}), "%s: fixed swap face says permanent + cost (%s)" % [tag, face["effect"]])
	_check(face["targets"] == ["player_1", "player_2"] and str(face["reason"]) == "", "%s: swap face shows reserves" % tag)
	# Tip: fixed card, cost and names to swap in
	await _tap_for_tip("player_swap")
	var body := BattleText.resolve((hud.get("_tip") as Dictionary).get("body", {}))
	_check(body == BattleText.t("battle.tip.swap_fixed", {"cost": 1, "names": {"content": "", "fb": BattleText.resolve(_uname("player_1")) + Loc.t("battle.tip.list_sep") + BattleText.resolve(_uname("player_2"))}}), "%s: tip explains fixed swap (%s)" % [tag, body])
	# First swap: still slot 1 with the same id, no animation, costs 1 ball
	_requests.clear()
	await _drag(hud.get_card_rect("player_swap").get_center(), (_chip("swap", "player_1")["rect"] as Rect2).get_center(), "touch")
	await process_frame
	_check(_requests.size() == 1 and _requests[0] == ["player_swap", {"unit_id": "player_1"}], "%s: first swap requested (%s)" % [tag, str(_requests)])
	_check(str(sim.active["player"]) == "player_1", "%s: first swap applied" % tag)
	_check(_swap_rect_is_slot0() and str(sim.get_hand("player")[0]["card_id"]) == "player_swap", "%s: after swap still slot 1, same id" % tag)
	_check(not (hud.get("_flyback") as Dictionary).has("player_swap") and not (hud.get("_drawn_at") as Dictionary).has("player_swap") and not (hud.get("_pending") as Dictionary).has("player_swap"), "%s: no vanish / redraw / fly-back animation" % tag)
	_check(int(sim.get_side_state("player")["pokeballs"]) == 4, "%s: one ball paid" % tag)
	# Swapping again at once: greyed out with the remaining seconds
	sim.settle()
	_dispatch()
	await process_frame
	var st: Dictionary = hud.get_card_state("player_swap")
	_check(str(st.get("reason", "")) == "swap_cooldown", "%s: second swap blocked by swap_cooldown (%s)" % [tag, str(st)])
	_check(str(hud.get_card_face("player_swap")["reason"]) == Loc.t("battle.short.swap_cooldown", {"seconds": 3}), "%s: greyed with cooldown seconds (%s)" % [tag, hud.get_card_face("player_swap")["reason"]])
	_check(_swap_rect_is_slot0(), "%s: greyed swap stays in slot 1" % tag)
	# A second swap after the interval
	for i in 100:
		sim.advance(1.0 / 30.0)
	_dispatch()
	sim.settle()
	await process_frame
	_check(str(hud.get_card_state("player_swap").get("reason", "x")) == "", "%s: swap usable again after interval" % tag)
	_requests.clear()
	await _drag(hud.get_card_rect("player_swap").get_center(), (_chip("swap", "player_2")["rect"] as Rect2).get_center(), "touch")
	await process_frame
	_check(_requests.size() == 1 and _requests[0] == ["player_swap", {"unit_id": "player_2"}] and str(sim.active["player"]) == "player_2", "%s: second swap (%s)" % [tag, str(_requests)])
	_check(_swap_rect_is_slot0() and int(sim.get_side_state("player")["pokeballs"]) == 3, "%s: still slot 1 after two swaps, two balls paid" % tag)
	# With the whole bench fainted it is greyed out with a reason, not removed
	sim.settle()
	for uid in ["player_0", "player_1"]:
		sim.units[uid].hp = 0
		sim.units[uid].state = "fainted"
	for i in 3:
		sim.advance(1.0 / 30.0)
	_dispatch()
	await process_frame
	_check(_swap_rect_is_slot0() and str(hud.get_card_face("player_swap")["reason"]) == Loc.t("battle.short.no_bench"), "%s: no reserve -> greyed with reason, not removed" % tag)
	_check(not hud.get_recycling_ids().has("player_swap"), "%s: fixed swap never recycled" % tag)
	await _teardown()
	Loc.set_locale("en")


func _test_v5_tips(locale: String) -> void:
	Loc.set_locale(locale)
	var tag := "v5 tips %s" % locale
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	var evo := _give("evolve")
	var par := _give("partner")
	await process_frame
	_check(str(hud.get_card_face(evo)["effect"]) == Loc.t("battle.card.effect.evolve"), "%s: evolve face effect" % tag)
	await _tap_for_tip(evo)
	var body := BattleText.resolve((hud.get("_tip") as Dictionary).get("body", {}))
	var hp_note := "已损 HP 保留" if locale == "zh_CN" else "damage taken is kept"
	_check(body.contains(hp_note), "%s: evolve tip explains HP rule (%s)" % [tag, body])
	await _tap_for_tip(par)
	var pbody := BattleText.resolve((hud.get("_tip") as Dictionary).get("body", {}))
	var pdef: Dictionary = _cfg()["cards"]["partner"]
	# The tip lists duration, damage multiplier and recall cooldown, and nothing about drawing
	_check(pbody.contains(str(roundi(float(pdef["duration"])))) and pbody.contains("%d%%" % roundi(float(pdef["attack_mult"]) * 100.0)) and pbody.contains(str(roundi(float(pdef["recall_cooldown"])))), "%s: partner tip shows new duration / nerfs (%s)" % [tag, pbody])
	_check(int(roundi(float(pdef["duration"]))) == 5, "%s: mock partner duration 5s" % tag)
	_check(str(hud.get_card_face(par)["effect"]) == Loc.t("battle.card.effect.partner", {"seconds": 5}), "%s: partner face uses new duration" % tag)
	await _teardown()
	Loc.set_locale("en")


func _test_v5_status_strip() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.apply_status("player_0", "attack_up", 6.0, "player_0", "swords_dance")
	sim.apply_status("player_0", "attack_up", 6.0, "player_0", "swords_dance")
	sim.apply_status("player_0", "paralysis", 3.0, "opponent_0", "thunder_wave")
	sim.summon_partner("player", "player_2")
	sim.settle()
	sim.apply_status("player_2", "speed_up", 4.0, "player_2", "agility")
	sim.apply_status("opponent_0", "protect", 1.5, "opponent_0", "protect")
	_dispatch()
	await process_frame
	await process_frame
	# The partner is hidden while its ball flies (UnitView.ENTER_BALL_TIME) and has no status row
	# yet, so wait for the row instead of a fixed number of frames
	for _i in 120:
		if view.get_status_rows().any(func(r: Variant) -> bool: return str((r as Dictionary)["unit_id"]) == "player_2"):
			break
		await process_frame
	# The arena draws status rows above each unit (arena_view.get_status_rows); the HUD strip stays
	# empty
	_check((hud.get_status_strip("player").get("active", []) as Array).is_empty(), "status strip: HUD header no longer draws statuses")
	var rows: Dictionary = {}
	for r in view.get_status_rows():
		rows[str((r as Dictionary)["unit_id"])] = r
	var active: Array = (rows.get("player_0", {}) as Dictionary).get("items", [])
	var cats: Array = []
	var atk: Dictionary = {}
	for it in active:
		cats.append(str((it as Dictionary)["category"]))
		if str((it as Dictionary)["id"]) == "attack_up":
			atk = it
	_check(cats.has("paralysis") and cats.has("attack_up"), "status row: active shows control + buff (%s)" % str(active))
	_check(cats.find("paralysis") < cats.find("attack_up"), "status row: control listed first")
	_check(int(atk.get("stacks", 0)) == 2 and str(atk.get("text", "")) == "×2 %d" % int(atk.get("seconds", -1)) and int(atk.get("seconds", 0)) == 6, "status row: stacks and whole seconds (%s)" % str(atk))
	var partner_row: Dictionary = rows.get("player_2", {})
	var partner: Array = partner_row.get("items", [])
	_check(bool(partner_row.get("partner", false)) and partner.size() == 1 and str((partner[0] as Dictionary)["category"]) == "speed_up", "status row: partner has its own row (%s)" % str(partner_row))
	var rival: Array = (rows.get("opponent_0", {}) as Dictionary).get("items", [])
	_check(rival.size() == 1 and str((rival[0] as Dictionary)["category"]) == "protect", "status row: rival protect shown (%s)" % str(rival))
	await _teardown()


# Within a frame (_process and _draw) the HUD reads the hand once per scope and probes each card's
# targets once. Queries outside a frame are live.
func _test_v5_frame_cache() -> void:
	await _setup_scene(Vector2i(720, 1280), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	var ids := {}
	for def_id: String in ["shield", "partner", "evolve"]:
		ids[def_id] = _give(def_id)
	_dispatch()
	await process_frame
	await process_frame
	var n_cards: int = (sim.get_hand("player") as Array).size()
	sim.call_counts["get_hand"] = 0
	sim.call_counts["card_targets"] = 0
	var frames := 6
	for i in frames:
		await process_frame
	var hand_calls: int = int(sim.call_counts["get_hand"])
	var target_calls: int = int(sim.call_counts["card_targets"])
	print("  hud frame cache: %d frames, get_hand %d, card_targets %d (%d cards)" % [frames, hand_calls, target_calls, n_cards])
	# At most twice per frame, for _process and _draw, plus one frame of slack
	_check(hand_calls > 0 and hand_calls <= 2 * (frames + 1), "frame cache: get_hand at most twice per frame (%d over %d frames)" % [hand_calls, frames])
	_check(target_calls <= n_cards * (frames + 1), "frame cache: card_targets at most once per card per frame (%d over %d frames, %d cards)" % [target_calls, frames, n_cards])
	# The same while dragging a partner card
	var from: Vector2 = hud.get_card_rect(str(ids["partner"])).get_center()
	var to: Vector2 = hud.get_field_rect().get_center()
	await _settle()
	_touch(from, true)
	var prev := from
	for i in range(1, 7):
		var p := from.lerp(to, float(i) / 6.0)
		_touch_move(p, p - prev)
		prev = p
	await process_frame
	_check(hud.is_dragging(), "frame cache: partner card is being dragged")
	sim.call_counts["get_hand"] = 0
	sim.call_counts["card_targets"] = 0
	for i in frames:
		await process_frame
	var drag_hand: int = int(sim.call_counts["get_hand"])
	var drag_targets: int = int(sim.call_counts["card_targets"])
	print("  hud frame cache while dragging: get_hand %d, card_targets %d" % [drag_hand, drag_targets])
	# Per frame: _draw probes each card once and _process the dragged one
	_check(drag_hand <= 2 * (frames + 1) and drag_targets <= (n_cards + 1) * (frames + 1), "frame cache: dragging keeps one fetch per card per scope (hand %d, targets %d)" % [drag_hand, drag_targets])
	_touch(from, false)
	await process_frame
	# Outside a frame a new card is visible at once, so the cache does not outlive _process and
	# _draw
	var cid := _give("shield")
	_check(not hud.get_card_state(cid).is_empty(), "frame cache: queries outside a frame see the live hand")
	await _teardown()


# At 360x640 in both languages the swap reason, hand count, status rows and critical text stay
# readable.
func _test_v5_font_floor(locale: String) -> void:
	Loc.set_locale(locale)
	var tag := "v5 360x640 %s" % locale
	await _setup_scene(Vector2i(360, 640), "player")
	sim.clear_hand("player")
	sim.set_pokeballs("player", 5)
	for def_id: String in ["shield", "partner", "evolve"]:
		_give(def_id)
	sim.play_card("player", "player_swap", {"unit_id": "player_1"})
	sim.settle()
	sim.evolve_unit("player_1")
	sim.apply_status("player_1", "attack_up", 6.0, "player_1", "swords_dance")
	sim.apply_status("player_1", "attack_up", 6.0, "player_1", "swords_dance")
	sim.apply_status("player_1", "crit_up", 9.0, "player_1", "focus_energy")
	sim.apply_status("player_1", "paralysis", 3.0, "opponent_0", "thunder_wave")
	sim.summon_partner("player", "player_2")
	sim.settle()
	sim.apply_status("player_2", "speed_up", 4.0, "player_2", "agility")
	sim.apply_status("opponent_0", "protect", 1.5, "opponent_0", "protect")
	sim.force_crit_next = true
	sim._apply_damage(sim.units["player_1"], sim.units["opponent_0"], "thunder_shock", 0.1)
	_dispatch()
	for i in 3:
		await process_frame
	hud.call("_process", 0.5)
	# Units have no status row while their ball flies, so advance the view past the entrance first
	view.call("_process", 0.8)
	_take_metrics()
	view.take_min_text_px()
	await process_frame
	await process_frame
	_check(str(hud.get_card_state("player_swap").get("reason", "")) == "swap_cooldown", tag + " swap shows cooldown reason")
	var hud_min: int = hud.take_min_font_px()
	_check(hud_min >= 10 and hud_min < 9999, tag + " HUD text >= 10px (min %d)" % hud_min)
	_check(hud.take_overflow_count() == 0, tag + " HUD never overflows")
	var ell: int = hud.take_ellipsis_count()
	_check(ell == 0, tag + " no ellipsis (got %d: %s)" % [ell, str(hud.take_ellipsized_texts())])
	# The arena draws the status row above the unit
	var drew_row := false
	for r in view.get_status_rows():
		if str((r as Dictionary)["unit_id"]) == str(sim.active["player"]) and not ((r as Dictionary)["items"] as Array).is_empty():
			drew_row = true
	_check(drew_row, tag + " active status row drawn above the unit")
	var view_min: int = view.take_min_text_px()
	_check(view_min >= 10 and view_min < 9999, tag + " arena overlay (status rows, crit) >= 10px (min %d)" % view_min)
	await _teardown()
	Loc.set_locale("en")
