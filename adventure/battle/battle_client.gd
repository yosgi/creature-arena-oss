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

	func _init() -> void:
		super._init()
		charge_color = Color("3fc4f2")
		side_cards = false

	# The lit card on a phone: its rim fills until the moment, brackets close on it, and at the moment it is gold.
	func _draw() -> void:
		super._draw()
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

	# The lit shield needs one tap even with a friend on the field, where a tap otherwise asks whom to protect.
	func _on_pointer_up(kind: String, index: int, pos: Vector2) -> void:
		var card: Dictionary = _press.get("card", {})
		var now: Dictionary = lit.call() if lit.is_valid() else {}
		var mine := {"unit_id": _active_id(viewer_side)}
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
		browser.arenaMounted(match_id)
	screen.arena_view._timing.set_keys(packet.get("timing", {}))
	screen.arena_view._timing.calm = bool(packet.get("calm", false))
	screen.arena_view._timing.quiet = bool(packet.get("quiet", false))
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
