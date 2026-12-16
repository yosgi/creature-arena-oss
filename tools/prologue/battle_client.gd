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

	# Reserve balls for actual catches. The card row spends renewable energy.
	func _draw_ball(c: Vector2, r: float, fill: float, flash: bool) -> void:
		if c.y < _bottom_top():
			super._draw_ball(c, r, fill, flash)
			return
		var edge := Color("bdf6ff") if fill > 0 else Color("55848f")
		var radius := r * (1.12 if flash else 1.0)
		var shape := PackedVector2Array([c + Vector2.UP * radius, c + Vector2.RIGHT * radius,
				c + Vector2.DOWN * radius, c + Vector2.LEFT * radius])
		draw_colored_polygon(shape, Color("3187ce") if fill > 0 else BAR_BG)
		if fill > 0:
			draw_colored_polygon(PackedVector2Array([shape[0], shape[1], c, shape[3]]), Color("74e1ff"))
		shape.append(shape[0])
		draw_polyline(shape, GOLD if flash else edge, maxf(1.0, r * 0.14), true)

	func _hand() -> Array:
		var cards := super._hand()
		if evolution_locked:
			cards = cards.filter(func(card): return card.kind != "evolve")
		if sim != null and sim.teams.get(viewer_side, []).size() == 1:
			return cards.filter(func(card): return card.kind not in ["partner", "swap"])
		return cards

	# 同屏双人。目标取默认（换人、召唤取推荐的队员，绝招瞄准对面主战）。
	# 每张牌对应一个手柄键，按一下直接出牌：手牌从左到右 A、B、X、Y，绝招固定 LB；超过四张时左右键换一组。
	const PAD_FACE := ["a", "b", "x", "y"]
	const PAD_LABEL := ["A", "B", "X", "Y"]
	var pad_page := 0
	var pad_color := Color("ffe27a")
	var pad_hint := ""
	var pad_flash_rect := Rect2()
	var pad_flash_until := 0

	func _pad_slots() -> Array:
		var slots := _card_slots().filter(func(slot): return not bool(slot.get("mini", false)) and not bool(slot.get("sig", false)))
		slots.sort_custom(func(p, q): return (p["rect"] as Rect2).position.x < (q["rect"] as Rect2).position.x)
		return slots

	func _pad_signature() -> Dictionary:
		for slot in _card_slots():
			if bool(slot.get("sig", false)) and not bool(slot.get("mini", false)):
				return slot
		return {}

	func _pad_play(slot: Dictionary) -> void:
		var card: Dictionary = slot["card"]
		if _pending.has(str(card.get("card_id", ""))):
			return
		var target := _pad_target(card)
		pad_flash_rect = slot["rect"]
		pad_flash_until = Time.get_ticks_msec() + 220
		if not target.is_empty() and bool(_can_play(card, target).get("ok", false)):
			_request_card(card, target, (slot["rect"] as Rect2).get_center())
		else:
			_show_card_tip(card)
			ui_sound.emit("card_reject")

	func _pad_pages(count: int) -> int:
		return maxi(1, int(ceil(float(count) / PAD_FACE.size())))

	func _pad_target(card: Dictionary) -> Dictionary:
		match str(card.get("kind", "")):
			"swap":
				return {"unit_id": _swap_default()}
			"partner":
				return {"unit_id": _partner_default()}
			"signature":
				var foe = _display_unit(_rival_side())
				var own = _display_unit(viewer_side)
				var aim = foe if foe != null else own
				return {"point": _vec(aim.position)} if aim != null else {}
		return {"unit_id": _active_id(viewer_side)}

	func pad_input(cmd: Dictionary) -> void:
		if cmd.has("color"):
			pad_color = Color(str(cmd.color))
		if cmd.has("hint"):
			pad_hint = str(cmd.hint)
			queue_redraw()
		if _overlay_visible:
			var rects := _result_button_rects()
			# 和点按一样：结算面板入场动画没播完时，先跳过动画，不直接离开。
			if not bool(cmd.get("a", false)):
				return
			if get_result_intro_progress() < 1.0:
				skip_result_intro()
			else:
				_press_result_button((rects["exit"] as Rect2).get_center())
			return
		if bool(cmd.get("lb", false)):
			var sig := _pad_signature()
			if not sig.is_empty():
				_pad_play(sig)
		var slots := _pad_slots()
		var pages := _pad_pages(slots.size())
		pad_page = clampi(pad_page, 0, pages - 1)
		var nav := str(cmd.get("nav", ""))
		if pages > 1 and (nav == "left" or nav == "right"):
			pad_page = (pad_page + (1 if nav == "right" else pages - 1)) % pages
			ui_sound.emit("ui_click")
		for k in PAD_FACE.size():
			var index: int = pad_page * PAD_FACE.size() + k
			if bool(cmd.get(PAD_FACE[k], false)) and index < slots.size():
				_pad_play(slots[index])
		queue_redraw()

	func _draw() -> void:
		super._draw()
		if pad_hint == "":
			return
		var view := get_viewport_rect().size
		# 战场画布常被缩到半屏，字要比普通说明大一号才看得清。
		var px := maxf(22.0, 26.0 * _scale)
		if _overlay_visible:
			if get_result_intro_progress() >= 1.0:
				_pad_hint_line("A 继续", Vector2(view.x * 0.5, view.y - px * 1.2), px)
			return
		var slots := _pad_slots()
		var sig := _pad_signature()
		var badges: Array = []
		var pages := _pad_pages(slots.size())
		var page := clampi(pad_page, 0, pages - 1)
		for k in PAD_FACE.size():
			var index: int = page * PAD_FACE.size() + k
			if index < slots.size():
				badges.append([slots[index]["rect"], PAD_LABEL[k]])
		if not sig.is_empty():
			badges.append([sig["rect"], "LB"])
		if badges.is_empty():
			return
		var top := INF
		for b in badges:
			top = minf(top, (b[0] as Rect2).position.y)
		# 绝招还没进手牌时，提示里不写「LB 绝招」，和牌面角标保持一致。
		var text := pad_hint if not sig.is_empty() else pad_hint.replace(" · LB 绝招", "")
		_pad_hint_line(text + (" · 左右 换一组" if pages > 1 else ""), Vector2(view.x * 0.5, top - 10.0 * _scale), px)
		# 牌面左上角挂键位；刚按下的那张闪一下边框。
		var r := maxf(13.0, 17.0 * _scale)
		for b in badges:
			var rect: Rect2 = b[0]
			var label: String = b[1]
			var rw := r * (1.6 if label.length() > 1 else 1.0)
			var box := Rect2(rect.position + Vector2(r * 0.2, r * 0.2), Vector2(rw * 2.0, r * 2.0))
			draw_rect(box, pad_color)
			draw_rect(box, Color(0.05, 0.1, 0.14, 0.9), false, maxf(1.5, 2.0 * _scale))
			_text(label, box.get_center() + Vector2(0, r * 0.38), r * 1.1, Color(0.12, 0.08, 0.02), 1)
		if Time.get_ticks_msec() < pad_flash_until:
			draw_rect(pad_flash_rect.grow(5.0 * _scale), pad_color, false, maxf(2.0, 5.0 * _scale))
			queue_redraw()

	# 手柄提示条：深色圆角底，文字用 1P 金 / 2P 蓝。baseline 是文字基线的中心点。
	func _pad_hint_line(text: String, baseline: Vector2, px: float) -> void:
		var view_w := get_viewport_rect().size.x
		var w := minf(view_w - 16.0, _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x + px * 1.6)
		var box := Rect2(baseline.x - w * 0.5, baseline.y - px * 1.15, w, px * 1.6)
		draw_rect(box, Color(0.07, 0.17, 0.25, 0.95))
		_text(text, baseline, px, pad_color.lightened(0.35), 1, w - px)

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
	# 旧的 battle.html 没有手柄通道时返回 null，不能当成有输入一直读下去。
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
