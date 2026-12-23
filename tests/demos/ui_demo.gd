extends Node2D

# HUD demo: a mock sim, the real ArenaView and BattleHud, and scripted touch drags for screenshots:
#   godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 150 res://tests/demos/ui_demo.tscn [-- options]
# Options: --viewer=<seat> plays that seat; --locale=zh_CN|en; --viewport=720x1600 tries another
# aspect ratio; --mode=2v2; --scenario=cards or v5. Gestures are injected with
# Input.parse_input_event, so they also trigger emulate_mouse_from_touch as on a phone. The frame
# number is the time in seconds times 10.
#
# Default timeline: partner tip, partner dragged to a blocked and then a free bench unit, evolve on
# the YOU card, automatic signature, evolve at MAX, barrel, too few balls for a shield, settings,
# disconnect banner, result and rematch vote.
#
# --scenario=cards: tips and target names of every card, then a single and finally no bench unit.
#
# --scenario=v5: fixed swap card with its interval, HP across evolution, status rows, critical,
# Protect, and no bench left.
#
# --mode=2v2 (viewer a1 by default): partners of both teams, a shield over the teammate, telegraphs
# of both sides, a swap, evolutions, free fighting, and the team result.

const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const MockSim := preload("res://tests/support/ui_mock_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

# [start, end, from, to or [waypoints], release]; the drag pauses at every waypoint
const GESTURES_1V1: Array = [
	[0.4, 0.4, "card:partner", "card:partner", true],
	[1.0, 2.4, "card:partner", "chip:partner:1", true],
	[3.4, 4.4, "card:evolve", "you", true],
	[5.2, 6.2, "card:evolve", "chip:evolve:0", true],
	[10.4, 11.2, "card:shield", "self", true],
	[11.6, 11.6, "gear", "gear", true],
	[14.2, 14.2, "rematch", "rematch", true],
]
const GESTURES_CARDS: Array = [
	[0.3, 0.3, "card:swap", "card:swap", true],
	[1.2, 3.0, "card:swap", ["chip:swap:0", "chip:swap:1"], true],
	[3.6, 3.6, "card:evolve", "card:evolve", true],
	[4.4, 5.8, "card:evolve", ["chip:evolve:0"], true],
	[6.4, 7.8, "card:partner", ["chip:partner:0"], true],
	[8.4, 9.8, "card:signature", ["foe"], true],
	[10.4, 11.6, "card:swap", ["chip:swap:0"], true],
	[12.2, 13.2, "card:swap", ["field:0.5,0.6"], true],
	[13.6, 13.6, "card:shield", "card:shield", true],
]
const GESTURES_V5: Array = [
	[0.3, 0.3, "card:swap", "card:swap", true],
	[1.0, 2.2, "card:swap", ["chip:swap:0"], true],
	[3.4, 3.4, "card:evolve", "card:evolve", true],
	[4.4, 4.4, "card:partner", "card:partner", true],
	[6.0, 7.2, "card:swap", ["chip:swap:0"], true],
]
const GESTURES_2V2: Array = [
	[1.0, 2.6, "card:shield", ["mate_unit", "self"], true],
	[3.6, 5.0, "card:swap", ["chip:swap:0", "chip:swap:1"], true],
	[5.6, 5.6, "card:evolve", "card:evolve", true],
	[6.2, 7.4, "card:evolve", ["self"], true],
	[14.0, 14.0, "rematch", "rematch", true],
]

var sim = null
var frame: Control
var hud: Control
var view: Node2D
var viewer := "player"
var mode := "1v1"
var scenario := "default"
var gestures: Array = GESTURES_1V1
var t := 0.0
var _g_index := 0
var _active_gesture: Array = []
var _last_pos := Vector2.ZERO
var _done: Dictionary = {}


func _ready() -> void:
	var vp_size: Vector2 = get_viewport_rect().size
	var logical: Vector2 = _logical_size_arg(vp_size)
	Loc.set_locale("en")
	var viewer_arg := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--viewer="):
			viewer_arg = arg.trim_prefix("--viewer=")
		elif arg.begins_with("--locale="):
			Loc.set_locale(arg.trim_prefix("--locale="))
		elif arg.begins_with("--mode="):
			mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--scenario="):
			scenario = arg.trim_prefix("--scenario=")
	if mode == "2v2":
		viewer = viewer_arg if viewer_arg != "" else "a1"
		gestures = GESTURES_2V2
	else:
		viewer = viewer_arg if viewer_arg != "" else "player"
		gestures = GESTURES_CARDS if scenario == "cards" else (GESTURES_V5 if scenario == "v5" else GESTURES_1V1)
	var k: float = minf(vp_size.x / logical.x, vp_size.y / logical.y)
	frame = Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.size = logical
	frame.scale = Vector2(k, k)
	frame.position = (vp_size - logical * k) * 0.5
	add_child(frame)
	view = ArenaView.new()
	frame.add_child(view)
	hud = BattleHud.new()
	hud.card_play_requested.connect(_on_card_play_requested)
	hud.restart_requested.connect(func() -> void: print("[demo t=%.1f] restart_requested" % t))
	hud.exit_requested.connect(func() -> void: print("[demo t=%.1f] exit_requested" % t))
	hud.settings_requested.connect(func() -> void: print("[demo t=%.1f] settings_requested" % t))
	hud.ui_sound.connect(func(id: String) -> void: print("[demo t=%.1f] ui_sound %s" % [t, id]))
	frame.add_child(hud)
	print("[demo] logical size %s scale %.3f viewer %s locale %s mode %s scenario %s" % [str(logical), k, viewer, Loc.get_locale(), mode, scenario])
	_new_battle()


func _logical_size_arg(fallback: Vector2) -> Vector2:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--viewport="):
			var parts: PackedStringArray = arg.trim_prefix("--viewport=").split("x")
			if parts.size() == 2:
				return Vector2(float(parts[0]), float(parts[1]))
	return fallback


func _rival() -> String:
	return str(sim.enemy_sides(viewer)[0])


func _mate() -> String:
	var m: Array = sim.teammates(viewer)
	return str(m[0]) if not m.is_empty() else ""


func _new_battle() -> void:
	if mode == "2v2":
		sim = MockSim.new(7, 120.0, {}, MockSim.default_match_2v2())
		sim.auto_battle = true
		sim.partner_ai = true
		sim.damage_scale = 0.03
		sim.clear_hand(viewer)
		for def_id: String in ["shield", "swap", "evolve", "partner"]:
			sim.give_card(viewer, def_id)
	else:
		sim = MockSim.new(7, 120.0)
		sim.auto_battle = false  # units stay apart, so the arena is calm while checking the HUD
		sim.damage_scale = 0.05
		sim.clear_hand(viewer)
		if scenario == "cards":
			for def_id: String in ["swap", "evolve", "partner", "shield"]:
				sim.give_card(viewer, def_id)
			sim.grant_signature(str(sim.active[viewer]))
		elif scenario == "v5":
			# The swap card stays in slot 1; add three others
			for def_id: String in ["shield", "evolve", "partner"]:
				sim.give_card(viewer, def_id)
		else:
			for def_id: String in ["partner", "evolve", "evolve", "shield"]:
				sim.give_card(viewer, def_id)
			# The third member has just been a partner: its recall cooldown shows in the target bar
			var team: Array = sim.teams[viewer]
			(sim.units[str(team[2])]).partner_cooldown = 9.0
	sim.natural_resources = false
	sim.set_pokeballs(viewer, 5)
	sim.settle()
	view.setup(sim, SpriteLibrary.new())
	view.set_viewer_side(viewer)
	hud.setup(sim, viewer)
	hud.set_arena_view(view)
	hud.set_result_actions("duo")
	t = 0.0
	_g_index = 0


func _on_card_play_requested(card_id: String, target: Dictionary) -> void:
	print("[demo t=%.1f] card_play_requested %s %s" % [t, card_id, str(target)])
	sim.play_card(viewer, card_id, target)


func _process(delta: float) -> void:
	t += delta
	_run_timeline()
	_run_gestures()
	sim.advance(delta)
	for ev in sim.drain_events():
		var e: Dictionary = ev
		if str(e.get("type", "")) in ["card_played", "card_rejected", "card_recycled", "partner_summoned", "evolved", "barrel_broken", "battle_ended"]:
			print("[demo t=%.1f] event %s" % [t, str(e)])
		hud.handle_event(e)
		view.handle_event(e)
	if hud.is_dragging() and int(t * 10.0) % 3 == 0:
		print("[demo t=%.1f] hint: %s" % [t, hud.get_drag_hint_text()])


func _once(key: String, at: float, fn: Callable) -> void:
	if t >= at and not _done.has(key):
		_done[key] = true
		fn.call()


func _run_timeline() -> void:
	if mode == "2v2":
		_timeline_2v2()
		return
	if scenario == "cards":
		_timeline_cards()
		return
	if scenario == "v5":
		_timeline_v5()
		return
	_once("rival_partner", 2.8, func() -> void: sim._force_play(_rival(), "partner", {}))
	_once("rival_evolve", 3.1, func() -> void: sim._force_play(_rival(), "evolve", {}))
	_once("partner_skill", 3.3, func() -> void: sim.use_partner_skill(str(sim.partner[viewer])))
	_once("grant_sig", 4.6, func() -> void: sim.grant_signature(str(sim.active[viewer])))
	_once("barrel", 6.4, func() -> void: sim.spawn_barrel(Vector2(300, 300)))
	_once("barrel_hit", 7.8, func() -> void: sim._hit_any_barrel(viewer, 15))
	_once("barrel_break", 8.6, func() -> void: sim._hit_any_barrel(viewer, 999))
	_once("all_max", 9.6, _max_team)
	_once("no_balls", 10.2, func() -> void: sim.set_pokeballs(viewer, 0))
	_once("banner_on", 12.2, func() -> void: hud.set_status_banner(Loc.t("battle.result.waiting")))
	_once("banner_off", 13.2, func() -> void: hud.set_status_banner(""))
	_once("end", 13.4, func() -> void: sim.force_end(viewer, "knockout"))


func _timeline_cards() -> void:
	# Refill card and balls after each play, so the next gesture has something to drag
	_once("refill_swap", 3.1, func() -> void: _refill("swap"))
	_once("grant_sig", 8.2, func() -> void: _refill_signature())
	_once("refill_swap2", 10.1, func() -> void: _refill("swap"))
	_once("refill_swap3", 11.8, func() -> void: _refill("swap"))
	_once("no_reserve", 11.9, func() -> void: _faint_bench())


func _timeline_2v2() -> void:
	_once("mate_partner", 0.5, func() -> void: sim._force_play(_mate(), "partner", {}))
	_once("foe_partner", 0.6, func() -> void: sim._force_play(_rival(), "partner", {}))
	_once("refill_shield", 2.7, func() -> void: _refill("shield"))
	_once("evolve_me_max", 2.75, func() -> void: _max_active(viewer))
	_once("grant_me", 2.8, func() -> void: sim.grant_signature(str(sim.active[viewer])))
	_once("foe_sig", 2.85, func() -> void: sim._force_signature(_rival()))
	_once("mate_sig", 2.9, func() -> void: sim._force_signature(_mate()))
	_once("foe2_sig", 3.0, func() -> void: sim._force_signature(str(sim.enemy_sides(viewer)[1])))
	_once("refill_swap", 5.1, func() -> void: _refill("swap"))
	_once("mate_evolve", 8.0, func() -> void: sim._force_evolve(_mate()))
	_once("foe_evolve", 8.2, func() -> void: sim._force_evolve(_rival()))
	_once("end", 13.0, func() -> void: sim.force_end(sim.team_of(viewer), "knockout"))


func _timeline_v5() -> void:
	var foe := _rival()
	_once("settle1", 2.3, func() -> void: sim.settle())
	_once("balls", 5.8, func() -> void: sim.set_pokeballs(viewer, 5))
	_once("settle2", 7.4, func() -> void: sim.settle())
	_once("statuses", 7.6, func() -> void:
		var me: String = str(sim.active[viewer])
		sim.use_skill(me, "swords_dance")
		sim.use_skill(me, "swords_dance")
		sim.apply_status(me, "paralysis", 4.0, str(sim.active[foe]), "thunder_wave")
		var bench: Array = sim.get_partner_targets(viewer)
		if not bench.is_empty():
			sim.summon_partner(viewer, str(bench[0]))
			sim.settle()
			sim.apply_status(str(bench[0]), "speed_up", 4.0, str(bench[0]), "agility"))
	_once("crit", 8.4, func() -> void:
		sim.force_crit_next = true
		sim._apply_damage(sim.units[str(sim.active[viewer])], sim.units[str(sim.active[foe])], "thunder_shock", 0.08))
	_once("protect", 9.0, func() -> void: sim.use_skill(str(sim.active[foe]), "protect"))
	_once("blocked", 9.2, func() -> void: sim._apply_damage(sim.units[str(sim.active[viewer])], sim.units[str(sim.active[foe])], "thunder_shock", 0.08))
	_once("no_bench", 10.4, func() -> void: _faint_bench())
	_once("end", 13.6, func() -> void: sim.force_end(viewer, "knockout"))


func _refill_signature() -> void:
	sim.grant_signature(str(sim.active[viewer]))
	sim.set_pokeballs(viewer, 5)


func _refill(def_id: String) -> void:
	sim.give_card(viewer, def_id)
	sim.set_pokeballs(viewer, 5)


# Faints every benched unit but not the partner: the swap card stays, without a valid target.
func _faint_bench() -> void:
	for u in sim.get_bench_units(viewer):
		u.hp = 0
		u.state = "fainted"


func _max_active(side: String) -> void:
	var u = sim.get_active_unit(side)
	if u != null:
		while u.evolution_stage < u.max_evolution_stage:
			sim.evolve_unit(u.id)


# The whole team at the final stage: the mock recycles the evolve card.
func _max_team() -> void:
	for uid in sim.teams[viewer]:
		var u = sim.units[str(uid)]
		u.evolution_stage = u.max_evolution_stage


func _resolve(spec: String) -> Vector2:
	var ar: Rect2 = view.get_arena_screen_rect()
	if spec.begins_with("card:"):
		var def_id := spec.trim_prefix("card:")
		for c in sim.get_hand(viewer):
			# Use the active unit's signature card; a bench unit's small one cannot be dragged
			if str(c["def_id"]) == def_id and (def_id != "signature" or str(c["unit_id"]) == str(sim.active[viewer])):
				return hud.get_card_rect(str(c["card_id"])).get_center()
		return hud.get_hand_slot_rect(0).get_center()
	if spec.begins_with("chip:"):
		var parts := spec.split(":")
		var chips: Array = hud.get_drop_chips(parts[1])
		var idx := int(parts[2])
		if idx < chips.size():
			return (chips[idx]["rect"] as Rect2).get_center()
		return ar.get_center()
	if spec.begins_with("field:"):
		var parts2 := spec.trim_prefix("field:").split(",")
		return ar.position + ar.size * Vector2(float(parts2[0]), float(parts2[1]))
	match spec:
		"you":
			return hud.get_status_card_rect("you").get_center()
		"self":
			return view.get_unit_screen_position(str(sim.active[viewer]))
		"mate_unit":
			return view.get_unit_screen_position(str(sim.active[_mate()]))
		"foe":
			return view.get_unit_screen_position(str(sim.active[_rival()])) + Vector2(0, 20)
		"gear":
			return hud.get_settings_button_rect().get_center()
		"rematch":
			return hud.get_result_button_rect("rematch").get_center()
	return ar.get_center()


func _to_screen(local: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * (frame.get_transform() * local)


func _send_touch(local: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = pressed
	ev.position = _to_screen(local)
	Input.parse_input_event(ev)


func _send_drag(local: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = _to_screen(local)
	ev.relative = _to_screen(local) - _to_screen(_last_pos)
	Input.parse_input_event(ev)
	_last_pos = local


# Splits the time between the waypoints: 40% moving, 60% resting so the target's name is visible.
func _waypoint_pos(from: Vector2, points: Array, k: float) -> Vector2:
	var n := points.size()
	var seg: float = 1.0 / float(n)
	var idx: int = mini(n - 1, int(k / seg))
	var local: float = clampf((k - float(idx) * seg) / seg, 0.0, 1.0)
	var a: Vector2 = from if idx == 0 else _resolve(str(points[idx - 1]))
	var b: Vector2 = _resolve(str(points[idx]))
	var m: float = clampf(local / 0.4, 0.0, 1.0)
	return a.lerp(b, m * m * (3.0 - 2.0 * m))


func _run_gestures() -> void:
	if not _active_gesture.is_empty():
		var g: Array = _active_gesture
		var t0: float = g[0]
		var t1: float = g[1]
		var from: Vector2 = g[5]
		var k: float = clampf((t - t0) / maxf(0.01, t1 - t0), 0.0, 1.0)
		var p: Vector2
		var to: Vector2
		if g[3] is Array:
			var pts: Array = g[3]
			p = _waypoint_pos(from, pts, k)
			to = _resolve(str(pts[pts.size() - 1]))
		else:
			to = _resolve(str(g[3]))
			p = from.lerp(to, k * k * (3.0 - 2.0 * k))
			if str(g[3]) == "chip:partner:1":
				# Partner: first the bench unit on cooldown (red reason), then the available one
				var blocked := _resolve("chip:partner:1")
				var ok := _resolve("chip:partner:0")
				if k < 0.6:
					p = from.lerp(blocked, clampf(k / 0.35, 0.0, 1.0))
				else:
					p = blocked.lerp(ok, clampf((k - 0.6) / 0.3, 0.0, 1.0))
				to = ok
		if t >= t1:
			if bool(g[4]):
				_send_drag(to)
				_send_touch(to, false)
				print("[demo t=%.1f] release %s at %s" % [t, str(g[3]), str(to)])
			_active_gesture = []
		else:
			_send_drag(p)
		return
	if _g_index < gestures.size() and t >= float(gestures[_g_index][0]):
		var g2: Array = (gestures[_g_index] as Array).duplicate()
		_g_index += 1
		var from2 := _resolve(str(g2[2]))
		g2.append(from2)
		_last_pos = from2
		_send_touch(from2, true)
		print("[demo t=%.1f] press %s at %s" % [t, str(g2[2]), str(from2)])
		if float(g2[1]) <= float(g2[0]):
			_send_touch(from2, false)
		else:
			_active_gesture = g2


# While recording, the real mouse would interfere with the script, so accept only injected touches
# and their emulated mouse events (DEVICE_ID_EMULATION).
func _input(event: InputEvent) -> void:
	if event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION:
		get_viewport().set_input_as_handled()


func _draw() -> void:
	draw_rect(get_viewport_rect(), Color("05080b"))
