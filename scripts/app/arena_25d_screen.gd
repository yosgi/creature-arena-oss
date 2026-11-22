extends Control

# Isolated 1v1 2.5D prototype. It runs the real BattleSim and card rules but
# does not touch the player's solo progress or online match.
const Arena25DView := preload("res://scripts/view/arena_25d_view.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const UiStyle := preload("res://scripts/app/ui_style.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

signal back_requested()
signal music_cue(kind: String)

var sim = null
var sprites = null
var sfx = null
var arena_view: SubViewportContainer
var title_label: Label
var subtitle_label: Label
var player_label: Label
var opponent_label: Label
var player_bar: ProgressBar
var opponent_bar: ProgressBar
var status_label: Label
var shield_button: Button
var signature_button: Button
var angle_button: Button
var restart_button: Button
var back_button: Button
var _refresh_left := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var background := ColorRect.new()
	background.color = UiStyle.BASE
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)
	var column := UiStyle.make_vbox(10)
	margin.add_child(column)
	var header := UiStyle.make_hbox(10)
	column.add_child(header)
	back_button = UiStyle.make_button("←", UiStyle.DIM, 27, 70)
	back_button.custom_minimum_size.x = 80
	back_button.pressed.connect(func() -> void: back_requested.emit())
	header.add_child(back_button)
	title_label = UiStyle.make_label("", 37, UiStyle.WHITE)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_child(title_label)
	angle_button = UiStyle.make_button("", UiStyle.GOLD, 24, 70)
	angle_button.custom_minimum_size.x = 190
	angle_button.pressed.connect(_on_angle_pressed)
	header.add_child(angle_button)
	subtitle_label = UiStyle.make_label("", 22, UiStyle.MUTED)
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(subtitle_label)
	var hp_row := UiStyle.make_hbox(18)
	column.add_child(hp_row)
	var player_info := UiStyle.make_vbox(4)
	player_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_row.add_child(player_info)
	player_label = UiStyle.make_label("", 24, UiStyle.PLAYER_ACCENT)
	player_info.add_child(player_label)
	player_bar = _health_bar(UiStyle.PLAYER_ACCENT)
	player_info.add_child(player_bar)
	var opponent_info := UiStyle.make_vbox(4)
	opponent_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_row.add_child(opponent_info)
	opponent_label = UiStyle.make_label("", 24, UiStyle.RIVAL_ACCENT)
	opponent_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	opponent_info.add_child(opponent_label)
	opponent_bar = _health_bar(UiStyle.RIVAL_ACCENT)
	opponent_info.add_child(opponent_bar)
	arena_view = Arena25DView.new()
	arena_view.name = "Arena25DView"
	arena_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arena_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(arena_view)
	status_label = UiStyle.make_label("", 23, UiStyle.GOLD)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.custom_minimum_size.y = 42
	column.add_child(status_label)
	var actions := UiStyle.make_hbox(12)
	column.add_child(actions)
	shield_button = UiStyle.make_button("", UiStyle.LINK_ACCENT, 28, 92)
	shield_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shield_button.pressed.connect(_on_shield_pressed)
	actions.add_child(shield_button)
	signature_button = UiStyle.make_button("", UiStyle.GOLD, 28, 92)
	signature_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	signature_button.pressed.connect(_on_signature_pressed)
	actions.add_child(signature_button)
	restart_button = UiStyle.make_button("", UiStyle.GREEN, 26, 70)
	restart_button.pressed.connect(_start_match)
	column.add_child(restart_button)
	_refresh_texts()
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)
	if sfx != null and "move_type_provider" in sfx and sfx.move_type_provider == Callable(self, "_move_type_of"):
		sfx.move_type_provider = Callable()
	if sprites != null:
		sprites.clear_cache()


func setup(p_sprites = null) -> void:
	sprites = p_sprites if p_sprites != null else SpriteLibrary.new()
	_start_match()


func _start_match() -> void:
	var config = BattleConfig.load_default()
	var match_data := {"mode": "1v1", "seats": [
		{"side": "player", "team": "A", "roster": ["charmander"], "start_stage": 3},
		{"side": "opponent", "team": "B", "roster": ["squirtle"], "start_stage": 3},
	]}
	sim = BattleSim.new(config, int(Time.get_ticks_msec()), {}, match_data)
	if sfx != null and "move_type_provider" in sfx:
		sfx.move_type_provider = Callable(self, "_move_type_of")
	for i in 24:
		sim.step()
	var me = sim.get_active_unit("player")
	if me != null:
		me.signature_charge = 1.0
	var enemy = sim.get_active_unit("opponent")
	if enemy != null:
		enemy.signature_charge = 1.0
	if arena_view != null:
		arena_view.setup(sim, sprites)
	sim.drain_events()
	status_label.text = Loc.t("arena25d.ready")
	_refresh_left = 0.0
	_refresh_hud()


func _move_type_of(move_id: String) -> String:
	return str(sim.config.move(move_id).get("type", "normal")) if sim != null else "normal"


func _process(delta: float) -> void:
	if sim == null:
		return
	if not sim.is_over:
		sim.advance(delta)
	for ev in sim.drain_events():
		if not ev is Dictionary:
			continue
		arena_view.handle_event(ev)
		if sfx != null:
			sfx.play_event(ev, "player")
		match str(ev.get("type", "")):
			"signature_telegraph":
				music_cue.emit("charge")
			"signature_resolved":
				music_cue.emit("impact")
			"signature_cancelled":
				music_cue.emit("cancel")
			"battle_ended":
				status_label.text = Loc.t("arena25d.win") if sim.winner == "player" else Loc.t("arena25d.draw") if sim.winner == "draw" else Loc.t("arena25d.lose")
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = 0.1
		_refresh_hud()


func _refresh_hud() -> void:
	if sim == null or player_bar == null:
		return
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	if me != null:
		player_label.text = "%s  %d/%d" % [BattleText.resolve(BattleText.unit_ref(me, sim.config.data)), me.hp, me.max_hp]
		player_bar.value = 100.0 * float(me.hp) / maxf(1.0, float(me.max_hp))
	if enemy != null:
		opponent_label.text = "%s  %d/%d" % [BattleText.resolve(BattleText.unit_ref(enemy, sim.config.data)), enemy.hp, enemy.max_hp]
		opponent_bar.value = 100.0 * float(enemy.hp) / maxf(1.0, float(enemy.max_hp))
	var sig: Dictionary = sim.rules.find_signature_card("player", me.id) if me != null else {}
	var ready := not sig.is_empty() and me != null and bool(sim.can_play_card("player", str(sig.get("card_id", "")), {"point": enemy.position if enemy != null else Vector2(240, 288)}).get("ok", false))
	signature_button.disabled = not ready or sim.is_over
	signature_button.text = Loc.t("arena25d.signature", {"pct": roundi(float(me.signature_charge) * 100.0) if me != null else 0})
	shield_button.disabled = sim.is_over or me == null or not bool(sim.can_play_card("player", "player_shield", {"unit_id": me.id}).get("ok", false))


func _on_shield_pressed() -> void:
	if sim == null or sim.is_over:
		return
	var me = sim.get_active_unit("player")
	if me != null and sim.play_card("player", "player_shield", {"unit_id": me.id}):
		status_label.text = Loc.t("arena25d.shield_used")
	else:
		status_label.text = Loc.t("arena25d.need_balls")
	_refresh_hud()


func _on_signature_pressed() -> void:
	if sim == null or sim.is_over:
		return
	var me = sim.get_active_unit("player")
	var enemy = sim.get_active_unit("opponent")
	if me == null or enemy == null:
		return
	var card: Dictionary = sim.rules.find_signature_card("player", me.id)
	if not card.is_empty() and sim.play_card("player", str(card["card_id"]), {"point": enemy.position}):
		status_label.text = Loc.t("arena25d.signature_used")
	_refresh_hud()


func _on_angle_pressed() -> void:
	arena_view.set_alt_angle(not arena_view.is_alt_angle())
	angle_button.text = Loc.t("arena25d.camera_front") if arena_view.is_alt_angle() else Loc.t("arena25d.camera_side")


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()


func _refresh_texts() -> void:
	if title_label == null:
		return
	title_label.text = Loc.t("arena25d.title")
	subtitle_label.text = Loc.t("arena25d.subtitle")
	angle_button.text = Loc.t("arena25d.camera_front") if arena_view.is_alt_angle() else Loc.t("arena25d.camera_side")
	shield_button.text = Loc.t("arena25d.shield")
	restart_button.text = Loc.t("arena25d.restart")
	back_button.tooltip_text = Loc.t("arena25d.back")
	if sim != null:
		_refresh_hud()


func _health_bar(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = 100.0
	bar.value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size.y = 18.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("30434b")
	bg.corner_radius_top_left = 5
	bg.corner_radius_top_right = 5
	bg.corner_radius_bottom_left = 5
	bg.corner_radius_bottom_right = 5
	bar.add_theme_stylebox_override("background", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.corner_radius_top_left = 5
	fill.corner_radius_top_right = 5
	fill.corner_radius_bottom_left = 5
	fill.corner_radius_bottom_right = 5
	bar.add_theme_stylebox_override("fill", fill)
	return bar
