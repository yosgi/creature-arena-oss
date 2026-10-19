extends Control

# Portrait battle interface prototype. All costs and health values are mock data.
const BASE := Color("17232f")
const PANEL := Color("17212b")
const PANEL_EDGE := Color("526373")
const FIELD := Color("8e9fad")
const WHITE := Color("f4f7f5")
const MUTED := Color("c4ced5")
const ENERGY := Color("f4cb61")
const GREEN := Color("60df85")

var energy := 60
var current_pokemon := "PIKACHU"
var active_field := "NEUTRAL"
var feedback := "AI BATTLING  •  TAP A COMMAND"
var elapsed := 0.0
var player_texture: Texture2D
var opponent_texture: Texture2D
var button_rects: Dictionary = {}


func _ready() -> void:
	get_viewport().transparent_bg = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	player_texture = _read_sprite("res://assets/pokemon/pikachu/Walk-Anim.png")
	opponent_texture = _read_sprite("res://assets/pokemon/charmander/Walk-Anim.png")
	queue_redraw()


func _read_sprite(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


func _process(delta: float) -> void:
	elapsed += delta
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var point := Vector2.ZERO
	var pressed := false
	if event is InputEventMouseButton:
		pressed = event.pressed and event.button_index == MOUSE_BUTTON_LEFT
		point = event.position
	elif event is InputEventScreenTouch:
		pressed = event.pressed
		point = event.position
	if not pressed:
		return
	for action in button_rects:
		if button_rects[action].has_point(point):
			_activate(action)
			accept_event()
			return


func _activate(action: String) -> void:
	var cost := 25 if action == "SWAP" else 40
	if energy < cost:
		feedback = "NOT ENOUGH ENERGY"
		queue_redraw()
		return
	energy -= cost
	match action:
		"SWAP":
			current_pokemon = "SQUIRTLE" if current_pokemon == "PIKACHU" else "PIKACHU"
			player_texture = _read_sprite("res://assets/pokemon/squirtle/Walk-Anim.png" if current_pokemon == "SQUIRTLE" else "res://assets/pokemon/pikachu/Walk-Anim.png")
			feedback = "SWAPPED TO " + current_pokemon
		"GRASS":
			active_field = "GRASS"
			feedback = "GRASS FIELD ACTIVE"
		"WATER":
			active_field = "WATER"
			feedback = "WATER FIELD ACTIVE"
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	var scale_factor: float = minf(w / 720.0, h / 1280.0)
	var pad: float = 18.0 * scale_factor
	var top_height: float = 166.0 * scale_factor
	var bottom_height: float = 246.0 * scale_factor
	var field_top: float = top_height
	var field_bottom: float = h - bottom_height
	var font := ThemeDB.fallback_font
	button_rects.clear()

	draw_rect(Rect2(Vector2.ZERO, size), BASE)
	_draw_field(Rect2(0, field_top, w, field_bottom - field_top), scale_factor)
	_draw_hud(w, pad, top_height, scale_factor, font)
	_draw_commands(w, h, pad, bottom_height, scale_factor, font)


func _draw_field(area: Rect2, s: float) -> void:
	var w := area.size.x
	var top := area.position.y
	var height := area.size.y
	var tint := FIELD
	if active_field == "GRASS":
		tint = Color("819f8c")
	elif active_field == "WATER":
		tint = Color("6e9fb4")
	draw_rect(area, tint)
	# A subtle, deterministic pixel pattern keeps the arena legible beneath effects.
	for i in 170:
		var x: float = fposmod(float(i * 137 + 39), w)
		var y: float = top + fposmod(float(i * 223 + 67), height)
		var patch_size: float = (5.0 + float(i % 5) * 4.0) * s
		var patch_color := Color(1, 1, 1, 0.045) if i % 3 == 0 else Color(0.13, 0.22, 0.30, 0.045)
		draw_rect(Rect2(x, y, patch_size, patch_size), patch_color)
	var court := Color(1, 1, 1, 0.42)
	draw_line(Vector2(w * 0.08, top + height * 0.5), Vector2(w * 0.92, top + height * 0.5), court, 3 * s)
	draw_arc(Vector2(w * 0.5, top + height * 0.5), 114 * s, 0, TAU, 72, court, 4 * s, true)
	draw_arc(Vector2(w * 0.5, top + height * 0.22), 54 * s, 0, TAU, 48, court, 3 * s, true)
	draw_arc(Vector2(w * 0.5, top + height * 0.78), 54 * s, 0, TAU, 48, court, 3 * s, true)
	draw_rect(Rect2(w * 0.13, top + 24 * s, w * 0.74, height - 48 * s), Color(1, 1, 1, 0.20), false, 2 * s)
	_draw_unit(Vector2(w * 0.5, top + height * 0.22), opponent_texture, Color("ee9d5a"), "CHARMANDER", s)
	_draw_unit(Vector2(w * 0.5, top + height * 0.78), player_texture, Color("f3d15c"), current_pokemon, s)
	_draw_label(ThemeDB.fallback_font, "AUTO BATTLE", Vector2(w * 0.5, top + height * 0.50 + 28 * s), 20 * s, Color(1, 1, 1, 0.85), true)


func _draw_unit(center: Vector2, texture: Texture2D, fallback: Color, label: String, s: float) -> void:
	var pulse: float = sin(elapsed * 2.5) * 3.0 * s
	draw_arc(center + Vector2(0, 20 * s), 54 * s + pulse, 0, TAU, 48, Color(1, 1, 1, 0.8), 3 * s, true)
	draw_circle(center + Vector2(0, 21 * s), 39 * s, Color(0.12, 0.19, 0.24, 0.22))
	if texture:
		var frame_width: float = texture.get_width() / 4.0
		var frame_height: float = texture.get_height() / 8.0
		var source := Rect2(0, 0, frame_width, frame_height)
		var dest := Rect2(center.x - 46 * s, center.y - 60 * s, 92 * s, 115 * s)
		draw_texture_rect_region(texture, dest, source, Color.WHITE)
	else:
		draw_circle(center - Vector2(0, 8 * s), 26 * s, fallback)
		draw_circle(center - Vector2(8 * s, 14 * s), 3 * s, BASE)
		draw_circle(center + Vector2(8 * s, 14 * s), 3 * s, BASE)
	_draw_label(ThemeDB.fallback_font, label, center + Vector2(0, 83 * s), 22 * s, WHITE, true)


func _draw_hud(w: float, pad: float, top_height: float, s: float, font: Font) -> void:
	draw_rect(Rect2(0, 0, w, top_height), PANEL)
	draw_line(Vector2(0, top_height), Vector2(w, top_height), PANEL_EDGE, 3 * s)
	var card_width: float = (w - pad * 3.0) * 0.5
	_draw_status_card(Rect2(pad, 28 * s, card_width, 120 * s), current_pokemon, "YOU", 0.86, Color("f2d664"), s, font)
	_draw_status_card(Rect2(pad * 2 + card_width, 28 * s, card_width, 120 * s), "CHARMANDER", "RIVAL", 0.74, Color("ee965d"), s, font)
	var timer_rect := Rect2(w * 0.5 - 48 * s, top_height - 21 * s, 96 * s, 37 * s)
	draw_rect(timer_rect, BASE, true)
	draw_rect(timer_rect, PANEL_EDGE, false, 2 * s)
	_draw_label(font, "%02d:%02d" % [int(elapsed / 60.0), int(elapsed) % 60], timer_rect.position + Vector2(timer_rect.size.x * 0.5, 27 * s), 21 * s, WHITE, true)


func _draw_status_card(rect: Rect2, name: String, side: String, hp: float, accent: Color, s: float, font: Font) -> void:
	draw_rect(rect, Color("283641"))
	draw_rect(rect, PANEL_EDGE, false, 2 * s)
	draw_rect(Rect2(rect.position, Vector2(8 * s, rect.size.y)), accent)
	var x: float = rect.position.x + 18 * s
	var y: float = rect.position.y
	_draw_label(font, side, Vector2(x, y + 20 * s), 18 * s, accent)
	_draw_label(font, name, Vector2(x, y + 48 * s), 32 * s, WHITE)
	var bar := Rect2(x, y + 65 * s, rect.size.x - 36 * s, 19 * s)
	draw_rect(bar, Color("10191f"))
	draw_rect(Rect2(bar.position + Vector2(2 * s, 2 * s), Vector2((bar.size.x - 4 * s) * hp, bar.size.y - 4 * s)), GREEN)
	_draw_label(font, "HP  %d%%" % int(hp * 100), Vector2(x, y + 106 * s), 21 * s, WHITE)
	for i in 2:
		draw_circle(Vector2(rect.end.x - (42 - i * 19) * s, y + 101 * s), 6 * s, accent if i == 0 else MUTED)


func _draw_commands(w: float, h: float, pad: float, bottom_height: float, s: float, font: Font) -> void:
	var y: float = h - bottom_height
	draw_rect(Rect2(0, y, w, bottom_height), PANEL)
	draw_line(Vector2(0, y), Vector2(w, y), PANEL_EDGE, 3 * s)
	_draw_label(font, "TACTICAL ENERGY", Vector2(pad, y + 31 * s), 22 * s, WHITE)
	_draw_label(font, "%d / 100" % energy, Vector2(w - pad, y + 31 * s), 22 * s, ENERGY, false, true)
	var energy_bar := Rect2(pad, y + 43 * s, w - pad * 2, 19 * s)
	draw_rect(energy_bar, Color("10191f"))
	draw_rect(Rect2(energy_bar.position + Vector2(2 * s, 2 * s), Vector2((energy_bar.size.x - 4 * s) * energy / 100.0, energy_bar.size.y - 4 * s)), ENERGY)
	_draw_label(font, feedback, Vector2(pad, y + 91 * s), 21 * s, MUTED)
	var gap: float = 10 * s
	var button_width: float = (w - pad * 2 - gap * 2) / 3.0
	var button_y: float = y + 111 * s
	var button_height: float = 90 * s
	_draw_command(Rect2(pad, button_y, button_width, button_height), "SWAP", "25 ENERGY", Color("c4a5e5"), energy >= 25, s, font)
	button_rects["SWAP"] = Rect2(pad, button_y, button_width, button_height)
	_draw_command(Rect2(pad + button_width + gap, button_y, button_width, button_height), "GRASS", "40 ENERGY", Color("7ed39c"), energy >= 40, s, font)
	button_rects["GRASS"] = Rect2(pad + button_width + gap, button_y, button_width, button_height)
	_draw_command(Rect2(pad + (button_width + gap) * 2, button_y, button_width, button_height), "WATER", "40 ENERGY", Color("83c5df"), energy >= 40, s, font)
	button_rects["WATER"] = Rect2(pad + (button_width + gap) * 2, button_y, button_width, button_height)
	_draw_label(font, "FIELD: " + active_field + "  •  AUTO BATTLE", Vector2(w * 0.5, h - 18 * s), 19 * s, MUTED, true)


func _draw_command(rect: Rect2, title: String, cost: String, accent: Color, available: bool, s: float, font: Font) -> void:
	var alpha := 1.0 if available else 0.45
	draw_rect(rect, Color("2b3945"))
	draw_rect(rect, Color(accent, alpha), false, 3 * s)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 7 * s)), Color(accent, alpha))
	_draw_label(font, title, Vector2(rect.get_center().x, rect.position.y + 45 * s), 28 * s, Color(WHITE, alpha), true)
	_draw_label(font, cost, Vector2(rect.get_center().x, rect.position.y + 72 * s), 18 * s, Color(MUTED, alpha), true)


func _draw_label(font: Font, value: String, at: Vector2, font_size: float, color: Color, centered := false, right_aligned := false) -> void:
	var size_px: int = maxi(10, roundi(font_size))
	var x := at.x
	var text_width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	if centered:
		x -= text_width * 0.5
	elif right_aligned:
		x -= text_width
	draw_string(font, Vector2(x, at.y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)
