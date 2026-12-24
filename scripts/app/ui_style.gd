extends RefCounted

# Shared look of all screens outside the battle, in the colours of battle_hud.gd.
# Sizes are for 720x1280 and shrink to half on 360x640: body text at least 26, button text 34, buttons 110 high.

const Loc := preload("res://scripts/i18n/loc.gd")
const RoleBadgeControl := preload("res://scripts/ui_kit/role_badge_control.gd")

const BASE := Color("102225")
const PANEL := Color("172c2d")
const PANEL_EDGE := Color("89764b")
const BUTTON_BG := Color("20383a")
const BUTTON_PRESSED := Color("14292b")
const BAND := Color("0d1c20")
const WHITE := Color("f7eed9")
const MUTED := Color("c9cbb9")
const DIM := Color("7d8b96")
const GOLD := Color("f2cf70")
const GREEN := Color("60df85")
const RED := Color("ef6b5b")
const PLAYER_ACCENT := Color("f2d664")
const RIVAL_ACCENT := Color("ee965d")
const LINK_ACCENT := Color("83c5df")

const BUTTON_HEIGHT := 116.0
const CONTENT_WIDTH := 600.0
const FANTASY_PANEL := preload("res://assets/ui/kenney_fantasy/panel-border.png")
const FANTASY_CARD := preload("res://assets/ui/kenney_fantasy/card-border.png")

class BorderedSurface extends StyleBox:
	var base: StyleBoxFlat
	var border: StyleBoxTexture
	var raised := false
	var pressed := false
	func _draw(canvas: RID, rect: Rect2) -> void:
		base.draw(canvas, rect)
		if raised and rect.size.y > 16.0:
			var inset: float = minf(12.0, rect.size.x * 0.1)
			RenderingServer.canvas_item_add_rect(canvas, Rect2(rect.position + Vector2(inset, 4), Vector2(rect.size.x - inset * 2.0, 2)), Color(1, 0.95, 0.76, 0.18 if pressed else 0.32))
			RenderingServer.canvas_item_add_rect(canvas, Rect2(rect.position + Vector2(inset, rect.size.y - 6), Vector2(rect.size.x - inset * 2.0, 2)), Color(0.01, 0.04, 0.04, 0.48))
		border.draw(canvas, rect)


static func _fantasy(base: StyleBoxFlat, tint: Color, card: bool = false, raised: bool = false, pressed: bool = false) -> StyleBox:
	var edge := StyleBoxTexture.new()
	edge.texture = FANTASY_CARD if card else FANTASY_PANEL
	edge.modulate_color = tint
	edge.draw_center = false
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		edge.set_texture_margin(side, 10.0)
	var surface := BorderedSurface.new()
	surface.base = base
	surface.border = edge
	surface.raised = raised
	surface.pressed = pressed
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		surface.set_content_margin(side, base.get_margin(side))
	return surface


static func make_label(text: String, font_size: int, color: Color = WHITE, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_override("font", Loc.font())
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func _box(bg: Color, edge: Color, accent: Color, border: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = edge
	sb.set_border_width_all(border)
	if accent.a > 0.0:
		sb.border_color = accent
	sb.set_corner_radius_all(16)
	sb.shadow_color = Color(0, 0, 0, 0.22)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0, 3)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	return sb


# Raised dark buttons with a gold edge.
static func make_button(text: String, accent: Color, font_size: int = 36, height: float = BUTTON_HEIGHT) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.focus_mode = Control.FOCUS_NONE
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_override("font", Loc.font())
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", WHITE)
	b.add_theme_color_override("font_hover_color", WHITE)
	b.add_theme_color_override("font_pressed_color", accent)
	b.add_theme_color_override("font_disabled_color", Color(DIM, 0.8))
	b.add_theme_stylebox_override("normal", _fantasy(_box(BUTTON_BG, PANEL_EDGE, accent, 3), Color(accent, 0.8), false, true))
	b.add_theme_stylebox_override("hover", _fantasy(_box(BUTTON_BG.lightened(0.08), PANEL_EDGE, accent, 3), accent, false, true))
	b.add_theme_stylebox_override("pressed", _fantasy(_box(BUTTON_PRESSED, PANEL_EDGE, accent, 3), Color(accent, 0.9), false, true, true))
	b.add_theme_stylebox_override("disabled", _fantasy(_box(Color(BUTTON_BG, 0.5), Color(PANEL_EDGE, 0.5), Color(accent, 0.35), 3), Color(accent, 0.3)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.button_down.connect(func() -> void:
		if is_instance_valid(b):
			b.self_modulate = Color(0.84, 0.9, 0.88))
	b.button_up.connect(func() -> void:
		if is_instance_valid(b):
			b.self_modulate = Color.WHITE)
	return b


# Pokémon portraits remain accessible Buttons, but look like spaced gallery items.
static func make_pokemon_tile(text: String, font_size: int, height: float) -> Button:
	var b := make_button(text, PLAYER_ACCENT, font_size, height)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(BAND, 0.28 if state == "normal" else 0.42)
		if state == "disabled":
			sb.bg_color.a = 0.13
		sb.set_corner_radius_all(14)
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		sb.content_margin_top = 10
		sb.content_margin_bottom = 10
		b.add_theme_stylebox_override(state, _fantasy(sb, Color(PANEL_EDGE, 0.78 if state != "disabled" else 0.35), true))
	return b


static func make_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := _box(PANEL, PANEL_EDGE, Color(0, 0, 0, 0), 2)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	p.add_theme_stylebox_override("panel", _fantasy(sb, Color(PANEL_EDGE, 0.8)))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func make_vbox(separation: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v


static func make_hbox(separation: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", separation)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


# Leaves the safe areas free and scrolls when the content is too long.
static func make_screen_column(root: Control, separation: int) -> VBoxContainer:
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = BASE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 24)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 36)
	root.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.name = "ScreenScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var col := make_vbox(separation)
	fit_column(root, center, col, 860.0)
	center.add_child(col)
	return col


# Badge plus name. An empty text uses Loc.role_name(role); an empty role gives an empty box.
static func make_role_tag(role: String, font_size: int, color: Color = MUTED, text: String = "") -> HBoxContainer:
	var h := make_hbox(8)
	h.name = "RoleTag"
	if role == "":
		return h
	var badge := RoleBadgeControl.new(role, float(font_size) * 0.6)
	badge.name = "RoleBadge"
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(badge)
	var l := make_label(text if text != "" else Loc.role_name(role), font_size, color, HORIZONTAL_ALIGNMENT_LEFT)
	l.name = "RoleName"
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	return h


# --- Computer windows ---

# app_main widens the canvas in a landscape window, so its height stays 1280 and its width grows.
const WIDE_WIDTH := 1100.0
const WIDE_CONTENT := 1560.0


static func is_wide(area: Vector2) -> bool:
	return area.x >= WIDE_WIDTH and area.x > area.y


# Side margins that keep the content of a very wide window within reach of the eyes.
static func center_content(root: Control, margin: MarginContainer, narrow: int = 24, widest: float = WIDE_CONTENT) -> void:
	var fit := func() -> void:
		var side := maxi(narrow, int((root.size.x - widest) * 0.5)) if is_wide(root.size) else narrow
		margin.add_theme_constant_override("margin_left", side)
		margin.add_theme_constant_override("margin_right", side)
	root.resized.connect(fit)
	fit.call()


# As many columns as fit, at least the number for a phone.
static func fit_columns(root: Control, area: Control, grid: GridContainer, cell_width: float, fewest: int) -> void:
	var fit := func() -> void:
		var gap := float(grid.get_theme_constant("h_separation"))
		var room := area.size.x - 16.0
		grid.columns = maxi(fewest, int((room + gap) / (cell_width + gap))) if is_wide(root.size) else fewest
	area.resized.connect(fit)
	fit.call()


# A column in the middle of the screen. In a wide window it gets this width and is centred vertically too.
static func fit_column(root: Control, center: CenterContainer, col: Control, wide_width: float) -> void:
	var fit := func() -> void:
		var wide := is_wide(root.size)
		col.custom_minimum_size.x = wide_width if wide else CONTENT_WIDTH
		center.size_flags_vertical = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_FILL
	root.resized.connect(fit)
	fit.call()


# Two halves: one below the other on a phone, side by side in a wide window.
static func make_halves(root: Control, separation: int) -> BoxContainer:
	var box := BoxContainer.new()
	box.name = "Halves"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", separation)
	var fit := func() -> void: box.vertical = not is_wide(root.size)
	root.resized.connect(fit)
	fit.call()
	return box
