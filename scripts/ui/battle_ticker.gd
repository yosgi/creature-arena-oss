extends Control

# One-line battle log at the top of the screen. Queues short messages by priority, drops old ones and scrolls long ones.
# Shows the current hint while there is nothing to report, or when the hint is urgent.

const BattleText := preload("res://scripts/ui/battle_text.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")

const BAR_HEIGHT := 34.0
const MAX_PENDING := 5
const MAX_AGE := 5.0
const QUIET := Color("bdcdce")

var _line: Label
var _pending: Array[Dictionary] = []
var _current: Dictionary = {}
var _clock := 0.0
var _shown_for := 0.0
var _message := ""
var _scroll := 0.0
var _measured_locale := ""
var _hint := ""
var _urgent_hint := false


static func height_for(screen: Vector2) -> float:
	return BAR_HEIGHT * minf(screen.x / 720.0, screen.y / 1280.0)


func _ready() -> void:
	name = "BattleTicker"
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	_line = Label.new()
	_line.mouse_filter = MOUSE_FILTER_IGNORE
	_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_line.add_theme_font_override("font", Loc.font())
	add_child(_line)


func fit(screen: Vector2) -> void:
	size = Vector2(screen.x, height_for(screen))
	_line.add_theme_font_size_override("font_size", maxi(14, roundi(size.y * 0.61)))
	_measured_locale = ""
	queue_redraw()


func clear() -> void:
	_pending.clear()
	_current.clear()
	_message = ""
	_scroll = 0.0
	_hint = ""
	_urgent_hint = false
	_line.text = ""


func set_hint(text: String, urgent: bool) -> void:
	_hint = text
	_urgent_hint = urgent


func post(ref: Dictionary, color: Color, priority: int) -> void:
	if ref.is_empty() or ref == _current.get("ref"):
		return
	for item in _pending:
		if ref == item["ref"]:
			return
	var entry := {"ref": ref, "color": color, "priority": priority, "at": _clock}
	var at := _pending.size()
	while at > 0 and priority > int(_pending[at - 1]["priority"]):
		at -= 1
	_pending.insert(at, entry)
	if _pending.size() > MAX_PENDING:
		_pending.pop_back()


func handle_combat_event(ev: Dictionary, sim, viewer: String) -> void:
	var kind := str(ev.get("type", ""))
	if kind == "battle_clash_resolved":
		var champion = sim.units.get(str(ev.get("winner_id", "")))
		if champion != null:
			var battle_cfg: Dictionary = sim.config.data if sim.config is Object else sim.config
			var clash := "beam" if ev.get("kind") == "beam" else "melee"
			post(BattleText.loc_ref("battle.ticker." + clash + "_clash_won",
				{"name": BattleText.unit_ref(champion, battle_cfg)}), Color("ffe2a6"), 5)
		return
	if kind in ["beam_clash", "melee_clash", "projectile_clash", "projectile_deflected", "projectile_cut", "projectile_dodged"]:
		post(BattleText.loc_ref("battle.ticker." + kind), Color("e9d79f"), 2 if kind in ["projectile_cut", "projectile_dodged"] else 3)
		return
	if kind not in ["attack_started", "skill_used", "signature_telegraph", "status_applied", "dash_missed", "melee_missed", "shield_expired"]:
		return
	var cfg: Dictionary = sim.config.data if sim.config is Object else sim.config
	var unit = sim.units.get(str(ev.get("unit_id", "")))
	var who := BattleText.unit_ref(unit, cfg)
	var move_id := str(ev.get("move_id", ""))
	var move := BattleText.move_ref(move_id, cfg)
	var action_priority := 3 if move_id.begins_with("adventure_") else 1
	var tint := QUIET
	if unit != null:
		tint = QUIET.lerp(TeamView.relation_color(TeamView.relation(sim, viewer, str(unit.side))), 0.42)
	match kind:
		"attack_started":
			var move_kind := str(BattleText.move_def(move_id, cfg).get("kind", ""))
			if move_kind in ["melee", "projectile", "volley", "dash"]:
				post(BattleText.loc_ref("battle.ticker.action", {"name": who, "move": move}), tint, action_priority)
		"skill_used", "signature_telegraph":
			post(BattleText.loc_ref("battle.ticker.action", {"name": who, "move": move}), tint, action_priority if kind == "skill_used" else 4)
		"status_applied":
			if not bool(ev.get("refreshed", false)):
				var status := str(ev.get("status", ""))
				var status_def: Dictionary = (cfg.get("statuses", {}) as Dictionary).get(status, {})
				post(BattleText.loc_ref("battle.ticker.action", {"name": who, "move": BattleText.status_ref(status)}), tint,
					3 if str(status_def.get("control", "")) != "" else 2)
		"shield_expired":
			if bool(ev.get("broken", false)):
				post(BattleText.loc_ref("battle.ticker.action", {"name": who, "move": BattleText.loc_ref("battle.ticker.shield_broken")}), tint, 2)
		"dash_missed", "melee_missed":
			post(BattleText.loc_ref("battle.ticker.action", {"name": who, "move": BattleText.loc_ref("battle.fx.miss")}), tint, 1)


func _process(delta: float) -> void:
	_clock += delta
	_shown_for += delta
	for i in range(_pending.size() - 1, -1, -1):
		if _clock - float(_pending[i]["at"]) > MAX_AGE:
			_pending.remove_at(i)

	var pad := maxf(7.0, size.y * 0.48)
	var scroll_speed := maxf(45.0, size.y * 2.6)
	var urgent := not _pending.is_empty() and int(_pending[0]["priority"]) > int(_current.get("priority", 0)) and int(_pending[0]["priority"]) >= 2
	var advance := _current.is_empty() and not _pending.is_empty()
	if advance or _shown_for >= 1.45 + _scroll / scroll_speed or (urgent and _shown_for >= 0.65):
		_current = _pending.pop_front() if not _pending.is_empty() else {}
		_shown_for = 0.0
		_measured_locale = ""
	if _measured_locale != Loc.get_locale():
		_measured_locale = Loc.get_locale()
		_message = BattleText.resolve(_current.get("ref", {}))
		var font := _line.get_theme_font("font")
		var px := _line.get_theme_font_size("font_size")
		_scroll = maxf(0.0, font.get_string_size(_message, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x - size.x + 2.0 * pad)

	var show_hint := _urgent_hint or _current.is_empty()
	_line.text = _hint if show_hint else _message
	var color: Color = QUIET if show_hint else _current["color"]
	var shift := 0.0
	if not show_hint:
		shift = 12.0 * (1.0 - clampf(_shown_for / 0.18, 0.0, 1.0)) - minf(_scroll, maxf(0.0, _shown_for - 0.60) * scroll_speed)
	_line.position = Vector2(pad + shift, 0)
	_line.size = Vector2(maxf(0.0, size.x - 2.0 * pad), size.y)
	_line.modulate = Color(QUIET.lerp(color, 0.66), 0.86 if not show_hint or _urgent_hint else 0.64)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("13282a"))
	draw_line(Vector2(0, size.y - 1.0), Vector2(size.x, size.y - 1.0), Color("304546"))
