extends Control

# Arena view demo: a mock sim drives ArenaView between placeholder panels, with drag previews:
#   godot --path . res://tests/demos/view_demo.tscn
#   godot --path . --write-movie <dir>/f.png --fixed-fps 10 --quit-after 150 res://tests/demos/view_demo.tscn [-- options]
# Options: --viewer=opponent turns the view; --remote feeds a snapshot only every 0.1 s, to check
# interpolation; --placeholders; --no-terrain-atlas; --locale=zh_CN|en; --mode=2v2 (viewer a1, or
# b1) shows team colours, labels and a card held over the teammate at 10.0. The mock repeats every
# 20 s: partners, barrel, evolution, shield, signatures, automatic signature, terrain and swaps. Aim
# previews: partner at 0.3, evolve at 5.6, signature at 13.0.
#   --scenario=v5 plays one effect at a time: Agility, Swords Dance twice, Focus Energy, a critical,
#   Thunder Wave, Thunderbolt, Protect, Recover, evolution, sleep and stun, then reduced effects.

const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const MockSim := preload("res://tests/support/view_mock_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const BASE := Color("17232f")
const PANEL := Color("17212b")
const PANEL_EDGE := Color("526373")
const WHITE := Color("f4f7f5")
const MUTED := Color("c4ced5")
const SNAPSHOT_INTERVAL := 0.1

var sim = null
var view: Node2D = null
var sprites = null
var viewer := "player"
var mode := "1v1"
var remote := false
var scenario := "default"
var _field := Rect2()
var _scale := 1.0
var _t := 0.0
var _snap_acc := 0.0
var _mirror = null  # remote mode: the snapshot mirror that the view reads


# Minimal mirror that copies only what the view reads; a real client uses BattleSim.load_snapshot
class Mirror extends RefCounted:
	var config = null
	var units: Dictionary = {}
	var teams: Dictionary = {}
	var active: Dictionary = {}
	var partner: Dictionary = {}
	var barrels: Array = []
	var terrain := "neutral"
	var terrain_time_left := 0.0
	var projectiles: Array = []
	var telegraphs: Array = []
	var tick := 0
	var mode := "1v1"
	var sides: Array = []

	func copy_from(src) -> void:
		config = src.config
		mode = src.mode
		sides = src.sides
		units = src.units  # unit objects are shared, and the view's interpolation makes that look like arriving snapshots
		teams = src.teams
		active = src.active.duplicate()
		partner = src.partner.duplicate()
		barrels = src.barrels.duplicate(true)
		terrain = src.terrain
		terrain_time_left = src.terrain_time_left
		projectiles = src.projectiles.duplicate(true)
		telegraphs = src.telegraphs.duplicate(true)
		tick = src.tick


func _ready() -> void:
	get_viewport().transparent_bg = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var args := OS.get_cmdline_user_args()
	Loc.set_locale("en")
	var viewer_arg := ""
	for a in args:
		if a.begins_with("--viewer="):
			viewer_arg = a.trim_prefix("--viewer=")
		elif a.begins_with("--locale="):
			Loc.set_locale(a.trim_prefix("--locale="))
		elif a.begins_with("--mode="):
			mode = a.trim_prefix("--mode=")
		elif a.begins_with("--scenario="):
			scenario = a.trim_prefix("--scenario=")
	remote = args.has("--remote")
	sprites = SpriteLibrary.new()
	sprites.force_placeholders = args.has("--placeholders")
	if mode == "2v2":
		viewer = viewer_arg if viewer_arg != "" else "a1"
		sim = MockSim.new(1, 0.0, {}, MockSim.default_match_2v2())
	else:
		viewer = viewer_arg if viewer_arg != "" else "player"
		sim = MockSim.new()
	if scenario == "v5":
		sim.scripted = false
		sim.auto_battle = false
		sim.barrels_enabled = false
		sim.natural_resources = false
		sim.partner_ai = false
		sim.crit_enabled = false
		sim.settle()
		# Move both closer, so that status rows stay clear of the arena's edge
		sim.get_active_unit(sim.other_side(viewer)).position = Vector2(240, 230)
		sim.get_active_unit(viewer).position = Vector2(240, 430)
	view = ArenaView.new()
	view.name = "ArenaView"
	add_child(view)
	if args.has("--no-terrain-atlas"):
		view.get_terrain_renderer().use_atlas = false
	if remote:
		_mirror = Mirror.new()
		_mirror.copy_from(sim)
		view.setup(_mirror, sprites)
	else:
		view.setup(sim, sprites)
	view.set_viewer_side(viewer)
	view.set_remote_mode(remote)
	resized.connect(_layout)
	_layout()
	_dispatch()


func _layout() -> void:
	_scale = minf(size.x / 720.0, size.y / 1280.0)
	var top := 206.0 * _scale
	var bottom := 316.0 * _scale
	_field = Rect2(0, top, size.x, size.y - top - bottom)
	view.set_field_rect(_field)
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	if scenario == "v5":
		_run_v5(delta)
	sim.advance(delta)
	if remote:
		_snap_acc += delta
		if _snap_acc >= SNAPSHOT_INTERVAL:
			_snap_acc = 0.0
			_mirror.copy_from(sim)
	_dispatch()
	_update_aim()
	queue_redraw()


func _dispatch() -> void:
	for ev in sim.drain_events():
		view.handle_event(ev)


func _own_active():
	return sim.get_active_unit(viewer)


func _foe_active():
	return sim.get_active_unit(sim.other_side(viewer))


var _v5_done: Dictionary = {}


func _v5_once(key: String, at: float, fn: Callable) -> void:
	if _t >= at and not _v5_done.has(key):
		_v5_done[key] = true
		fn.call()


# Calls the mock's moves and statuses directly; the view only consumes events.
func _run_v5(_delta: float) -> void:
	var me: String = str(sim.active[viewer])
	var foe_side: String = sim.other_side(viewer)
	var foe: String = str(sim.active[foe_side])
	_v5_once("agility", 0.5, func() -> void: sim.use_skill(me, "agility"))
	_v5_once("sd1", 1.5, func() -> void: sim.use_skill(me, "swords_dance"))
	_v5_once("sd2", 2.2, func() -> void: sim.use_skill(me, "swords_dance"))
	_v5_once("focus", 3.0, func() -> void: sim.use_skill(me, "focus_energy"))
	_v5_once("crit", 4.0, func() -> void: _v5_shoot(me, foe, "thunder_shock", true))
	_v5_once("twave", 5.5, func() -> void: sim.use_skill(foe, "thunder_wave"))
	_v5_once("tbolt", 7.0, func() -> void:
		sim.units[me].statuses.erase("paralysis")
		sim.settle()
		sim._force_signature(viewer))
	_v5_once("protect", 9.0, func() -> void: sim.use_skill(foe, "protect"))
	_v5_once("blocked", 9.2, func() -> void: _v5_shoot(me, foe, "thunder_shock", false))
	_v5_once("recover", 10.5, func() -> void:
		sim.units[me].hp = int(sim.units[me].max_hp * 0.45)
		sim.use_skill(me, "recover"))
	_v5_once("evolve", 11.5, func() -> void: sim.evolve_unit(foe))
	_v5_once("partner", 12.2, func() -> void:
		var bench: Array = sim.get_partner_targets(foe_side)
		if not bench.is_empty():
			sim.summon_partner(foe_side, str(bench[0]))
			sim.settle())
	_v5_once("sleep", 12.6, func() -> void:
		sim.apply_status(foe, "sleep", 2.5, me)
		var pid: String = str(sim.partner.get(foe_side, ""))
		if pid != "":
			sim.apply_status(pid, "stun", 1.6, me))
	_v5_once("low", 13.4, func() -> void: view.set_effect_density(0.3))
	_v5_once("sd_low", 13.5, func() -> void: sim.use_skill(foe, "swords_dance"))
	# Move back and forth during the speed boost, to show lasting ghosts
	var u = sim.units[me]
	if _t >= 0.6 and _t < 3.6:
		u.position = Vector2(240.0 + 110.0 * sin((_t - 0.6) * 2.6), 440.0)
		u.facing = Vector2(cos((_t - 0.6) * 2.6), 0.0)
		u.state = "seeking"
	elif _t >= 3.6 and _t < 3.8:
		u.state = "idle"


# Fires an untracked projectile through the mock's own flight and hit code.
func _v5_shoot(src_id: String, dst_id: String, move_id: String, crit: bool) -> void:
	var src = sim.units[src_id]
	var dst = sim.units[dst_id]
	sim.force_crit_next = crit
	var m: Dictionary = sim.config.move(move_id)
	sim._emit({"type": "attack_started", "unit_id": src_id, "target_id": dst_id, "move_id": move_id, "windup": 0.2})
	sim._launch(src, (dst.position - src.position).normalized(), move_id, m, dst_id)


# Shows drag previews with set_aim_preview for the viewer's active unit; the mock plays the cards.
func _update_aim() -> void:
	if scenario == "v5":
		return
	var cyc := fmod(_t, 20.0)
	var me = _own_active()
	var foe = _foe_active()
	if me == null or foe == null:
		view.set_aim_preview({})
		return
	if cyc >= 0.3 and cyc < 0.9:
		var bench: Array = sim.get_partner_targets(viewer)
		view.set_aim_preview({"kind": "partner", "unit_id": str(bench[0]) if not bench.is_empty() else "", "valid": true})
	elif cyc >= 5.6 and cyc < 6.3:
		view.set_aim_preview({"kind": "evolve", "unit_id": me.id, "valid": true})
	elif mode == "2v2" and cyc >= 10.0 and cyc < 10.8:
		# A card held over the teammate: not a target (red frame and reason)
		var mate_u = sim.get_active_unit(str(sim.teammates(viewer)[0]))
		if mate_u != null:
			view.set_aim_preview({"kind": "blocked", "unit_id": mate_u.id, "valid": false, "reason_text": Loc.t("battle.hint.not_yours")})
	elif cyc >= 13.0 and cyc < 14.4:
		var k := (cyc - 13.0) / 1.4
		var far: Vector2 = me.position + (foe.position - me.position).normalized() * 380.0 + Vector2(-60, 0)
		var pt: Vector2 = far.lerp(foe.position, clampf(k * 1.6 - 0.3, 0.0, 1.0))
		var ok: bool = k > 0.5
		view.set_aim_preview({"kind": "signature", "point": pt, "unit_id": me.id, "valid": ok, "reason_text": "" if ok else Loc.t("battle.short.insufficient_pokeballs")})
	else:
		view.set_aim_preview({})


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BASE)
	var font := Loc.font()
	var s := _scale
	draw_rect(Rect2(0, 0, size.x, _field.position.y), PANEL)
	draw_line(Vector2(0, _field.position.y), Vector2(size.x, _field.position.y), PANEL_EDGE, 3 * s)
	var y2 := _field.end.y
	draw_rect(Rect2(0, y2, size.x, size.y - y2), PANEL)
	draw_line(Vector2(0, y2), Vector2(size.x, y2), PANEL_EDGE, 3 * s)
	var fs := maxi(20, roundi(26 * s))
	draw_string(font, Vector2(18 * s, 60 * s), "VIEW DEMO %s  %s  %.1fs  %s  %s" % ["v5" if scenario == "v5" else "v3", mode, sim.elapsed, viewer.to_upper(), Loc.get_locale()], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, WHITE)
	if scenario == "v5":
		draw_string(font, Vector2(18 * s, y2 + 110 * s), "LOW FX" if view.is_low_effects() else "FULL FX", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(20, roundi(22 * s)), MUTED)
	var mode := "PLACEHOLDER" if sprites.force_placeholders else "ASSETS"
	draw_string(font, Vector2(18 * s, 110 * s), "%s  |  %s%s" % [Loc.t("battle.hud.field", {"field": sim.terrain}), mode, "  |  REMOTE" if remote else ""], HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(20, roundi(22 * s)), MUTED)
	draw_string(font, Vector2(18 * s, y2 + 60 * s), "MOCK SIM v3 - NO HUD", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(20, roundi(22 * s)), MUTED)
