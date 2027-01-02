extends Control
# Used as main.tscn's root script ONLY in the isolated prologue web build.
# Same session surface as RemoteSession. All simulation stays in BattleRunner.
const BattleScreen = preload("res://scripts/app/battle_screen.gd")
const SpriteLibrary = preload("res://scripts/view/sprite_library.gd")
const BattleConfig = preload("res://scripts/battle/battle_config.gd")
const BattleSim = preload("res://scripts/battle/battle_sim.gd")
const Sfx = preload("res://scripts/audio/sfx_player.gd")
const MusicPlayer = preload("res://scripts/audio/music_player.gd")
const Loc = preload("res://scripts/i18n/loc.gd")
const Serde = preload("res://scripts/net/serde.gd")
const TeamView = preload("res://scripts/ui/team_view.gd")
const DrawnGlyphs = preload("res://scripts/i18n/drawn_glyphs.gd")

signal sim_changed
signal banner_changed(text)
var sim = null
var viewer_side := ""
var events: Array = []
var browser
var config
var screen
var sfx
var music
var match_id := ""

# The referee omits locked evolution cards. Fill the action row with the
# remaining cards, leaving the signature slot and all hit targets aligned.
class JourneyHud extends "res://scripts/ui/pad_battle_hud.gd":
	var evolution_locked := true
	var lit: Callable          # () -> {card, share, hot}: the card that is lit now (timed_cards.gd)
	var _was_lit := false
	var framed := ""           # the reserve that comes in next; the same rule as in the page (shared-hand.js)
	var chosen := false        # whether the player has picked one: then nobody else changes it
	var tell: Callable         # (unit_id): the player's choice, for the page
	var _told := 0             # number of the last word the referee knows
	var _picked_at := -INF
	var tandem := {}           # the double ultimate (scripts/battle/tandem.gd): {on, first: "me" | "friend" | "", left, busy}
	var page_hand := false     # the page draws the cards beside the field; then nothing of the hand belongs on it
	const PAGE_RESULT := 6.0   # seconds
	const TAB := 84.0          # a finger's room for each reserve, above the card of the switch

	func _init() -> void:
		super._init()
		charge_color = Color("3fc4f2")
		side_cards = false

	# The lit card on a phone: its rim fills until the moment, brackets close on it, and at the moment it is gold.
	func _draw() -> void:
		super._draw()
		_draw_tabs()
		_draw_tandem()
		var now: Dictionary = lit.call() if lit.is_valid() else {}
		if now.is_empty() or _overlay_visible:
			return
		var slot := lit_slot(str(now.card))
		if not slot.has_area():
			return
		var hand := get_hand_area()
		for box in [Rect2(hand.position, Vector2(hand.size.x, slot.position.y - hand.position.y)), Rect2(hand.position.x, slot.position.y, slot.position.x - hand.position.x, slot.size.y),
				Rect2(slot.end.x, slot.position.y, hand.end.x - slot.end.x, slot.size.y)]:
			if box.has_area():
				draw_rect(box, Color(0.024, 0.055, 0.078, 0.5))
		var color := Color("ffe27a") if now.hot else Color("fff6d2")
		var rim := slot.grow(5.0 * _scale)
		draw_rect(rim, Color("10262d"), false, 10.0 * _scale)
		var corners := [Vector2(rim.get_center().x, rim.position.y), Vector2(rim.end.x, rim.position.y), rim.end, Vector2(rim.position.x, rim.end.y), rim.position, Vector2(rim.get_center().x, rim.position.y)]
		var left: float = float(now.share) * 2.0 * (rim.size.x + rim.size.y)
		for i in 5:
			var side: Vector2 = corners[i + 1] - corners[i]
			var part := clampf(left / side.length(), 0.0, 1.0)
			if part > 0.0:
				draw_line(corners[i], corners[i] + side * part, color, (10.0 if now.hot else 7.0) * _scale)
			left -= side.length()

	func _process(delta: float) -> void:
		super._process(delta)
		var on: bool = lit.is_valid() and not (lit.call() as Dictionary).is_empty()
		if on or _was_lit:
			queue_redraw()
		_was_lit = on
		follow()

	# The page shows its own result once the referee lets go. The panel here only helps if that never comes.
	func _show_result(winner: String, reason: String, time_sec: float, winner_team: String = "", intro: bool = true) -> void:
		super._show_result(winner, reason, time_sec, winner_team, intro)
		_result_at = _clock + PAGE_RESULT

	func skip_result_intro() -> void:
		pass

	# Who can be framed, in the order of the team.
	func reserves() -> Array:
		if sim == null or _hand().filter(func(card): return card.kind == "swap").is_empty():
			return []
		return sim.get_bench_units(viewer_side).map(func(u): return str(u.id))

	func follow() -> void:
		var able := reserves()
		if framed in able:
			return
		var team: Array = sim.teams.get(viewer_side, []) if sim != null else []
		var from := team.find(framed if framed != "" else _active_id(viewer_side))
		var next := ""
		for i in team.size():
			var uid := str(team[(from + 1 + i) % team.size()])
			if uid in able:
				next = uid
				break
		if next == framed:
			return
		framed = next
		queue_redraw()
		if chosen and tell.is_valid():
			tell.call(next)

	func choose(uid: String) -> void:
		if not uid in reserves() or uid == framed and chosen:
			return
		framed = uid
		chosen = true
		_picked_at = _clock
		ui_sound.emit("ui_click")
		queue_redraw()
		if tell.is_valid():
			tell.call(uid)

	func step(by: int) -> void:
		var able := reserves()
		if able.size() > 1:
			choose(able[posmod(able.find(framed) + by, able.size())])

	# What the referee knows: after a reload, or when the choice was made in the hand of the page, before the phone was turned.
	func known(next: Dictionary) -> void:
		var n := int(next.get("n", 0))
		if n > _told and _clock - _picked_at > 1.5 and str(next.get("unit", "")) in reserves():
			framed = str(next.unit)
			chosen = true
			queue_redraw()
		_told = maxi(_told, n)

	# {unit_id: Rect2}: the reserves above the card of the switch, while there is a choice.
	func tabs() -> Dictionary:
		var able := reserves()
		var slot := lit_slot("swap")
		var out := {}
		if page_hand or able.size() < 2 or not slot.has_area() or _overlay_visible:
			return out
		var side := TAB * _scale
		for i in able.size():
			out[able[i]] = Rect2(Vector2(slot.position.x + i * (side + 6.0 * _scale), get_hand_area().position.y - side - 4.0 * _scale), Vector2.ONE * side)
		return out

	func _draw_tabs() -> void:
		var all := tabs()
		for uid in all:
			var box: Rect2 = all[uid]
			var u = _units().get(uid)
			var on: bool = uid == framed
			draw_rect(box, Color(0.06, 0.09, 0.12, 0.92 if on else 0.7))
			_draw_avatar(box.get_center() - Vector2(0.0, 6.0 * _scale), box.size.x * 0.32, str(u.creature_id), _unit_stage(u).x, Color("ffe27a") if on else Color("8fa4aa"), false)
			var bar := Rect2(box.position.x + 8.0 * _scale, box.end.y - 14.0 * _scale, box.size.x - 16.0 * _scale, 7.0 * _scale)
			draw_rect(bar, BAR_BG)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(float(u.hp) / maxf(1.0, float(u.max_hp)), 0.0, 1.0), bar.size.y)), GREEN if u.hp * 2 > u.max_hp else GOLD if u.hp * 5 > u.max_hp else RED)
			draw_rect(box, Color("ffe27a") if on else Color("57717a"), false, (5.0 if on else 2.0) * _scale)
			if on:   # not by colour alone: a point towards the card
				var tip := Vector2(box.get_center().x, box.end.y + 13.0 * _scale)
				draw_colored_polygon(PackedVector2Array([tip, tip - Vector2(12.0, 13.0) * _scale, tip + Vector2(12.0, -13.0) * _scale]), Color("ffe27a"))

	func _has_point(point: Vector2) -> bool:
		return super._has_point(point) or tabs().values().any(func(box): return box.has_point(point))

	func _on_pointer_down(kind: String, index: int, pos: Vector2) -> void:
		if _press.is_empty() and _tandem_on() and get_signature_slot_rect().has_point(pos):
			if _accept_press(kind, pos):
				_armed_card = {}   # an earlier tap may have picked it up to aim
				_clear_preview()
				_last_press = {"kind": kind, "ms": Time.get_ticks_msec(), "pos": pos}
				_press_tandem()
			_ignored_kind = kind
			return
		if _press.is_empty() and _armed_card.is_empty():
			var all := tabs()
			for uid in all:
				if all[uid].has_point(pos):
					if _accept_press(kind, pos):
						_last_press = {"kind": kind, "ms": Time.get_ticks_msec(), "pos": pos}
						choose(uid)
					_ignored_kind = kind
					return
		super._on_pointer_down(kind, index, pos)

	func _pad_play(slot: Dictionary) -> void:
		if str(slot["card"].get("kind", "")) != "swap":
			super._pad_play(slot)
			return
		_swap(slot["card"], (slot["rect"] as Rect2).get_center())

	func _tandem_on() -> bool:
		return not page_hand and bool(tandem.get("on", false)) and signature_slot_unlocked() and not _overlay_visible

	# Over the ultimate, charged or not: what to do now, and how long the first press still waits.
	func _draw_tandem() -> void:
		var first := str(tandem.get("first", ""))
		if not _tandem_on() or bool(tandem.get("busy", false)) and first != "me":   # a lit card comes first
			return
		var box := get_signature_slot_rect()
		var bar := Rect2(box.position.x, box.end.y - 46.0 * _scale, box.size.x, 46.0 * _scale)
		draw_rect(bar, Color("10262d"))
		if first != "":
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(float(tandem.get("left", 0.0)) / 0.9, 0.0, 1.0), bar.size.y)), Color("8a6a1c"))
		_text(BattleText.t("battle.tandem." + (first if first != "" else "on")), Vector2(box.get_center().x, bar.position.y + 31.0 * _scale), 22.0 * _scale, Color("fff6d2"), 1, box.size.x - 8.0 * _scale)
		draw_rect(box.grow(4.0 * _scale), Color("ffe27a"), false, (8.0 if first == "friend" else 5.0) * _scale)

	func _press_tandem() -> void:
		if str(tandem.get("first", "")) == "me":
			return
		var u = _display_unit(viewer_side)
		for card in sim.get_hand(viewer_side):
			if u != null and str(card["kind"]) == "signature" and str(card["unit_id"]) == str(u.id):
				ui_sound.emit("card_drop")
				card_play_requested.emit(str(card["card_id"]), {"point": _vec(u.position), "auto_aim": true})
				return

	func _swap(card: Dictionary, pos: Vector2) -> void:
		if _pending.has(str(card.get("card_id", ""))):
			return
		var target := {"unit_id": framed}
		if framed != "" and bool(_can_play(card, target).get("ok", false)):
			_request_card(card, target, pos)
		else:
			_show_card_tip(card)
			ui_sound.emit("card_reject")
		queue_redraw()

	# Left and right always choose who comes in; no hand of the adventure has more cards than keys.
	func pad_input(cmd: Dictionary) -> void:
		var nav := str(cmd.get("nav", ""))
		if not _overlay_visible and nav in ["left", "right"]:
			step(1 if nav == "right" else -1)
			cmd = cmd.duplicate()
			cmd.erase("nav")
		if bool(cmd.get("lb", false)) and _tandem_on():
			_press_tandem()
			return
		super.pad_input(cmd)

	func _card_face_name_ref(card: Dictionary) -> Dictionary:
		if str(card.get("kind", "")) == "swap" and framed != "":
			return BattleText.loc_ref("battle.hint.swap_to", {"name": _unit_ref(framed)})
		return super._card_face_name_ref(card)

	func _face_targets(card: Dictionary) -> Array:
		var out := super._face_targets(card)
		return out.filter(func(e): return str(e["unit_id"]) == framed) if str(card.get("kind", "")) == "swap" else out

	# One tap on the card of the switch brings in the framed one. The lit shield needs one tap even with a friend on the field, where a tap otherwise asks whom to protect.
	func _on_pointer_up(kind: String, index: int, pos: Vector2) -> void:
		var card: Dictionary = _press.get("card", {})
		var now: Dictionary = lit.call() if lit.is_valid() else {}
		var mine := {"unit_id": _active_id(viewer_side)}
		if not _press.get("dragging", true) and str(_press.get("kind", "")) == kind and int(_press.get("index", -1)) == index and kind != _ignored_kind \
				and str(card.get("kind", "")) == "swap":
			_last_release = {"kind": kind, "ms": Time.get_ticks_msec(), "pos": pos}
			_press = {}
			_swap(card, pos)
			return
		if _press.get("dragging", true) or str(_press.get("kind", "")) != kind or int(_press.get("index", -1)) != index or kind == _ignored_kind \
				or now.is_empty() or str(card.get("kind", "")) != "shield" or str(now.card) != "shield" or not bool(_can_play(card, mine).get("ok", false)):
			super._on_pointer_up(kind, index, pos)
			return
		_last_release = {"kind": kind, "ms": Time.get_ticks_msec(), "pos": pos}
		_press = {}
		_request_card(card, mine, pos)
		queue_redraw()

	func lit_slot(kind: String) -> Rect2:
		var slot := 0
		for card in _hand():
			if card.kind == "signature":
				continue
			if card.kind == kind:
				return get_hand_slot_rect(slot)
			slot += 1
		return Rect2()

	# Reserve balls for actual catches. The card row spends renewable energy, drawn as round drops of light.
	func _draw_ball(c: Vector2, r: float, fill: float, flash: bool) -> void:
		if c.y < get_hand_area().position.y or fill <= 0.0:
			super._draw_ball(c, r, fill, flash)
			return
		var radius := r * (1.15 if flash else 1.0)
		draw_circle(c, radius, Color(charge_color, fill))
		draw_circle(c - Vector2(radius, radius) * 0.3, radius * 0.3, Color(1, 1, 1, 0.8 * fill))
		draw_arc(c, radius, 0.0, TAU, 24, GOLD if flash else Color("d6f7ff", fill), maxf(1.0, r * 0.14), true)

	func _hand() -> Array:
		var cards := super._hand()
		if evolution_locked:
			cards = cards.filter(func(card): return card.kind != "evolve")
		if sim != null and sim.teams.get(viewer_side, []).size() == 1:
			return cards.filter(func(card): return card.kind not in ["partner", "swap"])
		return cards

	func get_hand_slot_rect(index: int) -> Rect2:
		var count := 0
		for card in _hand():
			if card.kind != "signature":
				count += 1
		count = clampi(count, 1, 4)
		var first := super.get_hand_slot_rect(0)
		var row := first.merge(super.get_hand_slot_rect(3))
		if not signature_slot_unlocked():
			row = row.merge(super.get_signature_slot_rect())
		var gap := super.get_hand_slot_rect(1).position.x - first.end.x
		var width := (row.size.x + gap) / count - gap
		row.position.x += mini(index, count - 1) * (width + gap)
		row.size.x = width
		return row

func _ready():
	browser = JavaScriptBridge.get_interface("window")
	Loc.set_locale(str(browser.arenaLocale()))
	ThemeDB.fallback_font = Loc.font()
	theme = Theme.new()
	theme.default_font = Loc.font()
	config = BattleConfig.load_default().for_adventure()
	sfx = Sfx.new()
	add_child(sfx)
	music = MusicPlayer.new()
	music.parent_controlled = true
	add_child(music)
	sfx.played.connect(func(id: String, _db: float):
		var priority := int(sfx._sound_def(id).get("priority", 1))
		if priority >= 3:
			music.battle_cue("charge")
		if browser.arenaSfx != null:
			browser.arenaSfx(priority))
	browser.arenaBooted()

func _process(_delta):
	var mix_raw = browser.arenaAudioRead()
	if mix_raw != null and str(mix_raw) != "":
		var mix = Serde.from_json(str(mix_raw))
		if mix is Dictionary:
			sfx.set_volume(float(mix.get("volume", 0.7)))
			sfx.unlocked = bool(mix.get("unlocked", false)) or sfx.unlocked
			sfx.set_muted(not bool(mix.get("enabled", false)))
			if bool(mix.get("unlocked", false)):
				music.unlock_from_parent()
			music.set_volume(float(mix.get("musicVolume", 0.25)))
			music.set_muted(not bool(mix.get("enabled", false)))
	# An old battle.html without a pad channel returns null, which must not be read as input.
	for _i in 16:
		var got = browser.arenaPadRead()
		if got == null or str(got) == "":
			break
		var cmd = Serde.from_json(str(got))
		if cmd is Dictionary and screen != null and screen.hud != null and screen.hud.has_method("pad_input"):
			screen.hud.pad_input(cmd)
	var raw: String = browser.arenaRead()
	if raw == "":
		return
	var packet = Serde.from_json(raw)
	if not packet is Dictionary:
		return
	if packet.has("mute"):
		sfx.set_muted(bool(packet.mute))
		music.set_muted(bool(packet.mute))
	if packet.has("stop"):
		music.stop()
		if screen != null:
			screen.queue_free()
			screen = null
		sim = null
		events.clear()
		match_id = ""
		return
	if packet.has("ring"):   # the page saw the lit card played: the dark lifts at once, the referee's answer follows
		if screen != null and packet.ring is Dictionary:
			screen.arena_view._timing.stop(packet.ring)
		return
	if not packet.has("state"):
		return
	var fresh := str(packet.id) != match_id
	if fresh:
		match_id = str(packet.id)
		viewer_side = str(packet.side)
		sim = BattleSim.new(config)
		sim.drain_events()
	sim.load_snapshot(packet.state)
	if packet.has("trainers"):
		TeamView.set_trainers(sim, packet.trainers)
		draw_missing_glyphs(packet.trainers)
	events.append_array(packet.events)
	if fresh:
		if screen != null:
			screen.queue_free()
		screen = BattleScreen.new()
		screen.hud_factory = func(): return JourneyHud.new()
		screen.sfx = sfx
		add_child(screen)
		screen.settings_requested.connect(func(): browser.arenaOptions())
		var opening_track := str(packet.get("battleMusic", "battle"))
		music.set_track(opening_track)
		screen.match_result.connect(func(result: String, fresh_result: bool):
			if fresh_result and result != "draw":
				music.play_result(result == "victory")
			else:
				music.stop())
		screen.setup(self, SpriteLibrary.new())
		screen.hud.lit = func() -> Dictionary: return screen.arena_view._timing.lit(viewer_side) if screen != null else {}
		screen.hud.tell = func(uid: String): browser.arenaNext(uid)
		browser.arenaMounted(match_id)
	screen.arena_view.get_terrain_renderer().laid = str(packet.state.get("laid", ""))
	screen.arena_view._timing.set_keys(packet.get("timing", {}))
	screen.arena_view._timing.calm = bool(packet.get("calm", false))
	screen.arena_view._timing.quiet = bool(packet.get("quiet", false))
	if packet.has("controls"):
		screen.hud.page_hand = bool(packet.get("pageHand", false))
		screen.hud.known(packet.controls.get("next", {}))
		screen.hud.tandem = packet.controls.get("tandem", {})
		screen.arena_view._timing.tandem = screen.hud.tandem
	screen.hud.evolution_locked = bool(packet.get("evolutionLocked", true))

# The font of the game has the characters of its own texts. A player's name may need others, so the page draws those.
func draw_missing_glyphs(trainers: Dictionary) -> void:
	for side in trainers:
		var missing := DrawnGlyphs.missing(TeamView.trainer_name(sim, str(side)))
		if missing != "" and browser.arenaGlyphs != null:
			DrawnGlyphs.add(Serde.from_json(str(browser.arenaGlyphs(missing, DrawnGlyphs.SIZE))))

func is_remote() -> bool:
	return true

func get_banner() -> String:
	return ""

func drain_events() -> Array:
	var out := events
	events = []
	return out

func play_card(card_id: String, target: Dictionary):
	browser.arenaCard(Serde.to_json({"card_id":card_id, "target":target}))

func rematch():
	browser.arenaContinue()

func leave():
	browser.arenaContinue()
