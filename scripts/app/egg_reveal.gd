extends Control

# Overlay shown after progress.hatch_egg has stored a hatch: the egg shakes and opens (ANIM_SECONDS, can be skipped), then the
# creature appears with its name, rarity, role and types. Everything fits a 720x1280 screen without scrolling.

const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EggUi := preload("res://scripts/app/egg_ui.gd")

signal closed()
signal team_requested()
signal dex_requested(form_id: String)
signal ui_sound(ui_id: String)

const ANIM_SECONDS := 2.4
const PANEL_WIDTH := 640.0

class CeremonyStage extends Control:
	var progress := 0.0
	var opened := false
	var tint := Color.WHITE

	func _draw() -> void:
		var c := size * 0.5
		var strength := (0.22 + 0.78 * progress) if not opened else 1.0
		for i in 8:
			var a := TAU * float(i) / 8.0 + progress * 0.4
			var inner := c + Vector2.from_angle(a) * (72.0 + 15.0 * progress)
			var outer := c + Vector2.from_angle(a) * (115.0 + 40.0 * progress)
			draw_line(inner, outer, Color(tint, strength * (0.12 if not opened else 0.32)), 3.0, true)
		for i in 12:
			var a := TAU * float(i) / 12.0 + 0.27
			var p := c + Vector2.from_angle(a) * (98.0 + 24.0 * sin(progress * 5.0 + float(i)))
			draw_circle(p, 2.0 + float(i % 3), Color(tint, strength * 0.45))
		draw_arc(c, 102.0, 0, TAU, 48, Color(tint, strength * 0.25), 2.0, true)

var progress = null
var icons = null
var tier := "common"
var result: Dictionary = {}
var elapsed := 0.0
var revealed := false
var egg_icon = null
var ceremony_stage: CeremonyStage
var wobble_label: Label
var skip_button: Button
var result_box: VBoxContainer
var title_label: Label
var name_label: Label
var buttons: Dictionary = {}


func setup(p_progress, p_icons, p_tier: String, p_result: Dictionary) -> void:
	progress = p_progress
	icons = p_icons
	tier = p_tier
	result = p_result


func _ready() -> void:
	name = "EggReveal"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := UiStyle.make_panel()
	panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	center.add_child(panel)
	var col := UiStyle.make_vbox(14)
	panel.add_child(col)
	title_label = UiStyle.make_label(Loc.t("progress.egg.reveal.title"), 40, UiStyle.GOLD)
	col.add_child(title_label)
	ceremony_stage = CeremonyStage.new()
	ceremony_stage.name = "CeremonyStage"
	ceremony_stage.custom_minimum_size = Vector2(300, 280)
	ceremony_stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ceremony_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ceremony_stage.tint = EggUi.tier_color(tier)
	col.add_child(ceremony_stage)
	egg_icon = EggUi.EggIcon.new(tier, Vector2(200, 250))
	# Stage is 300×280; the top-left offset centers the 200×250 egg.
	# Center anchors plus this offset pushed it to the right on phones.
	egg_icon.position = Vector2(50, 15)
	ceremony_stage.add_child(egg_icon)
	wobble_label = UiStyle.make_label(Loc.t("progress.egg.reveal.wobble"), 26, UiStyle.MUTED)
	col.add_child(wobble_label)
	skip_button = UiStyle.make_button(Loc.t("progress.egg.reveal.skip"), UiStyle.DIM, 28, 80)
	skip_button.name = "Skip"
	skip_button.pressed.connect(skip)
	col.add_child(skip_button)
	result_box = UiStyle.make_vbox(10)
	result_box.name = "Result"
	result_box.visible = false
	col.add_child(result_box)


func _process(delta: float) -> void:
	advance(delta)


# Tests call this directly.
func advance(delta: float) -> void:
	if revealed:
		return
	elapsed += delta
	var t: float = clampf(elapsed / ANIM_SECONDS, 0.0, 1.0)
	var intensity := 0.08 + 0.16 * t
	egg_icon.wobble = sin(elapsed * (11.0 + 9.0 * t)) * intensity * sin(PI * t)
	egg_icon.crack = clampf((t - 0.32) / 0.62, 0.0, 1.0)
	egg_icon.glow = t * t
	egg_icon.queue_redraw()
	ceremony_stage.progress = t
	ceremony_stage.queue_redraw()
	if elapsed >= ANIM_SECONDS:
		_reveal()


func skip() -> void:
	if revealed:
		return
	ui_sound.emit("ui_click")
	_reveal()


func _reveal() -> void:
	revealed = true
	ceremony_stage.visible = false
	wobble_label.visible = false
	skip_button.visible = false
	result_box.visible = true
	var fam: String = str(result.get("family_id", ""))
	var content = progress.content
	if bool(result.get("already", false)):
		result_box.add_child(UiStyle.make_label(Loc.t("progress.egg.reveal.already"), 26, UiStyle.MUTED))
	if fam == "":
		# Commemorative eggs add no battle strength.
		var memo = EggUi.EggIcon.new("commemorative", Vector2(140, 170))
		memo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		result_box.add_child(memo)
		result_box.add_child(UiStyle.make_label(EggUi.egg_label("commemorative"), 30, EggUi.tier_color("commemorative")))
		var memo_text := UiStyle.make_label(Loc.t("progress.egg.reveal.memorial"), 26, UiStyle.WHITE)
		memo_text.custom_minimum_size = Vector2(PANEL_WIDTH - 60.0, 0)
		result_box.add_child(memo_text)
		result_box.add_child(_button("Done", Loc.t("progress.egg.reveal.done"), UiStyle.GREEN, close))
		return
	var form_id: String = content.team_form(fam)
	var icon := TextureRect.new()
	icon.name = "Portrait"
	icon.custom_minimum_size = Vector2(160, 160)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	result_box.add_child(icon)
	if icons != null:
		icons.request(icon, str(content.form(form_id).get("sprite_dir", "")))
	name_label = UiStyle.make_label(Loc.t("progress.egg.reveal.got", {"name": content.family_name(fam)}), 34, EggUi.tier_color(tier))
	name_label.name = "Name"
	result_box.add_child(name_label)
	result_box.add_child(UiStyle.make_label(Loc.t("progress.dex.detail.rarity", {"tier": EggUi.tier_name(tier), "stars": EggUi.tier_stars(tier)}), 26, UiStyle.WHITE))
	var role: String = content.family_role(fam)
	if role != "":
		# Role badge and name, centred.
		var tag := UiStyle.make_role_tag(role, 26, UiStyle.WHITE, Loc.t("progress.dex.detail.role", {"role": Loc.role_name(role)}))
		tag.alignment = BoxContainer.ALIGNMENT_CENTER
		var rn := tag.get_node("RoleName") as Label
		rn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		rn.autowrap_mode = TextServer.AUTOWRAP_OFF
		result_box.add_child(tag)
	var f: Dictionary = content.form(form_id)
	var types: Array[String] = []
	for key in ["type", "secondary_type"]:
		var tv: String = str(f.get(key, ""))
		if tv != "":
			types.append(Loc.t("type." + tv))
	if not types.is_empty():
		result_box.add_child(UiStyle.make_label(Loc.t("progress.dex.detail.types", {"types": Loc.t("progress.type_sep").join(types)}), 24, UiStyle.MUTED))
	var row := UiStyle.make_hbox(12)
	result_box.add_child(row)
	row.add_child(_button("Team", Loc.t("progress.egg.reveal.team"), UiStyle.PLAYER_ACCENT, func() -> void:
		close()
		team_requested.emit()))
	row.add_child(_button("Dex", Loc.t("progress.egg.reveal.dex"), UiStyle.LINK_ACCENT, func() -> void:
		close()
		dex_requested.emit(form_id)))
	result_box.add_child(_button("Done", Loc.t("progress.egg.reveal.done"), UiStyle.GREEN, close))


func _button(id: String, text: String, accent: Color, action: Callable) -> Button:
	var b := UiStyle.make_button(text, accent, 28, 84)
	b.name = id
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void:
		ui_sound.emit("ui_click")
		action.call())
	buttons[id] = b
	return b


func close() -> void:
	closed.emit()
	queue_free()
