extends Control
# Used as main.tscn's root script ONLY in the isolated prologue web build.
# Same session surface as RemoteSession. All simulation stays in BattleRunner.
const BattleScreen = preload("res://scripts/app/battle_screen.gd")
const SpriteLibrary = preload("res://scripts/view/sprite_library.gd")
const BattleConfig = preload("res://scripts/battle/battle_config.gd")
const BattleSim = preload("res://scripts/battle/battle_sim.gd")
const Sfx = preload("res://scripts/audio/sfx_player.gd")
const Loc = preload("res://scripts/i18n/loc.gd")
const Serde = preload("res://scripts/net/serde.gd")

signal sim_changed
signal banner_changed(text)
var sim = null
var viewer_side := ""
var events: Array = []
var browser
var config
var screen
var sfx
var match_id := ""

# The referee omits locked evolution cards. Fill the action row with the
# remaining cards, leaving the signature slot and all hit targets aligned.
class JourneyHud extends "res://scripts/ui/battle_hud.gd":
	var evolution_locked := true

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
		var gap := super.get_hand_slot_rect(1).position.x - first.end.x
		var width := (row.size.x + gap) / count - gap
		row.position.x += mini(index, count - 1) * (width + gap)
		row.size.x = width
		return row

func _ready():
	Loc.set_locale("zh_CN")
	ThemeDB.fallback_font = Loc.font()
	theme = Theme.new()
	theme.default_font = Loc.font()
	config = BattleConfig.load_default().for_adventure()
	sfx = Sfx.new()
	add_child(sfx)
	browser = JavaScriptBridge.get_interface("window")
	browser.arenaBooted()

func _process(_delta):
	var raw: String = browser.arenaRead()
	if raw == "":
		return
	var packet = Serde.from_json(raw)
	if not packet is Dictionary:
		return
	if packet.has("mute"):
		sfx.set_muted(bool(packet.mute))
	if packet.has("stop"):
		if screen != null:
			screen.queue_free()
			screen = null
		sim = null
		events.clear()
		match_id = ""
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
	events.append_array(packet.events)
	if fresh:
		if screen != null:
			screen.queue_free()
		screen = BattleScreen.new()
		screen.hud_factory = func(): return JourneyHud.new()
		screen.sfx = sfx
		add_child(screen)
		screen.settings_requested.connect(func(): browser.arenaOptions())
		screen.setup(self, SpriteLibrary.new())
		browser.arenaMounted(match_id)
	screen.hud.evolution_locked = bool(packet.get("evolutionLocked", true))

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
