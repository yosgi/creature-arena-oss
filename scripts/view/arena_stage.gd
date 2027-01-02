extends Node2D

# Shared ground of the battlefield view: node layers, battle data lookups, coordinates, colours, effect composition, floating
# text and the camera. arena_view.gd extends this class; its helper modules hold a reference to it.
# Nothing here handles events or draws, and nothing here changes the simulation.
#
# Coordinates
#   World    simulation space: origin at the top left, the player side at the bottom.
#   Display  space inside the World node. Equal to world space, or arena_size - world when the viewer's team is B,
#            so the viewer's team is always at the bottom. Only positions and facings are flipped, never the node,
#            because sprites, HP bars and text must stay upright.
#   Screen   local space of this node, shared with the HUD: view_origin + display * view_scale (before camera and shake).

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")

signal sfx_cue(ev: Dictionary)

const MATE_COLOR := TeamView.MATE          # 2v2 teammate
const ALLY_TELEGRAPH := Color("4fc3f7")
const ALLY_TELEGRAPH_EDGE := Color("e8fbff")
const ENEMY_TELEGRAPH := Color("ff1e3c")
const ENEMY_TELEGRAPH_EDGE := Color("ffd23f")
const AIM_COLOR := Color("ffe14d")
const SHIELD_COLOR := Color("8fe3ff")
const HEAL_COLOR := Color("7dff9a")
const ALLY_DAMAGE_COLOR := Color("79e6ff")
const ENEMY_DAMAGE_COLOR := Color("ff756b")
const NEUTRAL_DAMAGE_COLOR := Color("d7dfe5")
const GOLD := Color("f4cb61")
const WOOD := Color("a8743f")
const BARREL_WARN := Color("ffd23f")
# Horizontal strip made by tools/vfx/gen_barrel_sprite.py: intact, cracked, badly cracked, white hit silhouette.
const BARREL_SPRITE := preload("res://assets/props/barrel.png")
const BARREL_SPRITE_SIZE := Vector2(19, 25)   # one frame in pixels, outline included
const BARREL_SPRITE_CELL := 21.0              # includes a 1 px transparent border so nearest sampling never bleeds between cells
const TYPE_COLORS := {
	"normal": Color("efe6d2"),
	"fire": Color("ff8a3d"),
	"water": Color("4aa8ff"),
	"grass": Color("6cd36c"),
	"electric": Color("ffe14d"),
	"sand": Color("d9bc84"),
	"bug": Color("a8e04f"),
	"poison": Color("be67df"),
	"ground": Color("c79a63"),
	"rock": Color("b5aa8a"),
	"fighting": Color("f2795d"),
	"psychic": Color("ff7dc7"),
	"ghost": Color("a58beb"),
	"fairy": Color("ffb6df"),
	"flying": Color("a8c8ff"),
	"ice": Color("9ee8ff"),
	"dragon": Color("8b7bff"),
	"dark": Color("8e7a9e"),
	"steel": Color("b8c4cc"),
}
const TERRAIN_COLORS := {
	"neutral": Color("e0c08f"),
	"grass": Color("8fe36a"),
	"water": Color("7fd6ff"),
	"electric": Color("ffe14d"),
	"ice": Color("9ee8ff"),
	"lava": Color("ff7040"),
	"sand": Color("e6c88a"),
	"mudflat": Color("9c8a70"),
	"rock": Color("b5aa8a"),
	"mist": Color("d3a6ff"),
	"time_room": Color("88d6ba"),
}
const BASIC_ATTACK_KINDS := ["melee", "dash", "projectile", "volley"]
const BASIC_HIT_FX_LIFE := 0.22
const HEAVY_HIT_HP_RATIO := 0.18  # share of max HP one hit must take (or be critical) to play the hurt animation
const BODY_HEIGHT := 22.0           # body centre above the feet; anchors effects and numbers
const TEXT_LIFE := 0.95
const MAX_TEXTS := 24
const PERIODIC_FEEDBACK_INTERVAL := 0.7
const RECALL_LIFE := 0.42           # recalled unit: red silhouette pulled back into the ball
const RECALL_REACH := 74.0          # distance behind the spawn point where the ball is thrown from and recalled to, in base pixels
const FAINT_DUST := Color("b9ad98")
const MIN_TEXT_PX := 10             # smallest on-screen text, in physical pixels
const EXTRAPOLATE_MAX := 0.35       # limit on remote projectile extrapolation, so a late snapshot does not send shots flying off
const SHAKE_LIFE := 0.35
const SHAKE_AMP := 9.0              # base pixels, scaled by view_scale / 1.5
const CAMERA_PUSH_ZOOM := 1.105
const CAMERA_SIGNATURE_CHARGE_ZOOM := 1.14
const CAMERA_SIGNATURE_IMPACT_ZOOM := 1.18
const CAMERA_RETURN_SPEED := 7.5
const FLASH_LIFE := 0.16
const LOW_DENSITY := 0.45           # at or below this density only the key outlines in profile.low are drawn
const CRIT_COLOR := Color("ffb22e")
const MUTED_TEXT := Color("c4ced5")
const HIT_STOP_MIN := 0.05          # seconds; the upper limit is UnitView.HIT_STOP_MAX
const DUST_COLOR := Color("f3ead8")  # vector dust puffs; the atlas dust is almost invisible on brown ground once flattened
const ULT_SHAKE_MAX := 1.3          # pulses take the larger strength instead of adding up
const ULT_WHITE_FLASH := Color("fffaf0")
const ULT_HEAL_FLASH := Color("ffe9a3")
const ULT_GUARD_FLASH := Color("c4ecff")
const SLOWMO_LIFE := 1.1            # real seconds of slow motion after the final blow

const CURATED_SIGNATURE_SCENES := [
	"silver_wingbeat", "boulder_roll", "leek_dive", "fire_bloom", "fire_glyph", "galloping_fire", "pincer_toss",
	"tidal_crest", "whiteout", "ground_whiteout", "rescue_wings", "wing_lightning", "phoenix_crest", "ice_skater", "horn_charge",
	"paw_crescendo", "thunder_crown", "magma_pillars", "precipice_blade", "dragon_ascent", "cloud_echo", "wishfall",
]

# Eye landmarks in Rayquaza's eight directional Attack hit frames (176 × 144).
const SKY_FLIGHT_EYES := [
	Vector2(88, 83), Vector2(119, 78), Vector2(109, 45), Vector2(103, 25),
	Vector2(87, 26), Vector2(65, 25), Vector2(65, 46), Vector2(52, 78),
]

var sim = null
var quiet_combat_text := false
var sprites = null                  # SpriteLibrary
var field_rect := Rect2(0, 166, 720, 868)
var arena_size := Vector2(480, 576)
var view_scale := 1.0
var view_origin := Vector2.ZERO
var viewer_side := "player"
var remote_mode := false

var _flip := false
var _cfg: Dictionary = {}
var _moves: Dictionary = {}
var _creatures: Dictionary = {}
var _auto_window := 4.0            # cards.signature.manual_priority_window
var _partner_duration := 8.0
var _barrel_radius := 16.0
# id -> {pos (world), state, time_left, sim_tl, warn, hp, max_hp, shown_hp, flash, land_t, wobble, seen}
var _barrels: Dictionary = {}
var _partner_fx_at: Dictionary = {}   # unit_id -> _time; partner_summoned and unit_spawned may both arrive for one entrance
var _end_beat: Dictionary = {}        # battle_ended sequence: {outcome: victory / defeat / draw, t: real seconds, winners: [unit_id], ko, blow: the last damage event}
var _slowmo_t := 0.0                  # real seconds of slow motion left
var _time := 0.0
var _ground: Node2D
var _fx: Node2D
var _pfx: Node2D
var _ground_assets: Node2D
var _ground_asset_times: Dictionary = {}
var _basic_fx_times: Dictionary = {}
var _overlay: Node2D
var _views: Dictionary = {}         # unit_id -> UnitView
var _ghosts: Array[Dictionary] = []
var _wind_wall_dents: Dictionary = {}
var _texts: Array[Dictionary] = []
var _cue_pending: Array[Dictionary] = []   # delayed sound cues in insertion order: {at (_time), ev}
var _last_periodic_feedback: Dictionary = {} # legacy tick feedback gate
var _periodic_totals: Dictionary = {} # unit/type/source relation -> one bounded display window
var _cone := PackedVector2Array()
# id -> {data (world), time_left, sim_tl, seen, gone, gone_t}. An entry that leaves the simulation stays hidden for
# one second, because a remote snapshot can arrive before its signature_resolved event.
var _tele: Dictionary = {}
# Remote projectile extrapolation: id -> {pos (world, last snapshot), age}
var _proj_track: Dictionary = {}
var _projectile_paths: Dictionary = {}
var _sky_wakes: Dictionary = {}
var _aim: Dictionary = {}
var _aim_shape: Dictionary = {}     # last computed ultimate area, in world space
var _shake_t := 0.0
var _shake_amp := 0.0
var _camera_zoom := 1.0
var _camera_focus := Vector2.ZERO
var _camera_hold := 0.0
var _camera_target_zoom := 1.0
var _camera_target_focus := Vector2.ZERO
var _camera_charge_left := 0.0
var _camera_charge_total := 0.0
var _camera_charge_from := Vector2.ZERO
var _camera_charge_to := Vector2.ZERO
var _camera_charge_id := ""
var _camera_impact_left := 0.0
var _interaction_camera_until := 0.0
var _interaction_camera_level := 0
var _beam_locks: Array[Dictionary] = []
var _flash_t := 0.0
var _flash_color := Color.WHITE
var _ult_shake_until := -10.0       # when the last ultimate shake or flash ends; spaces out repeated pulses
var _ult_flash_until := -10.0
var _ult_log: Array = []            # recent layered ultimate effects: [{phase, pattern, family, sprites}]
var _min_text_px := 9999
var _phys := 1.0                    # overlay-local pixels to physical pixels
var _rel_cache: Dictionary = {}     # side -> self / mate / enemy; cleared by setup and by viewer changes
var _density_override := -1.0       # below 0 = automatic, otherwise a fixed density
var _labels: Array = []             # labels drawn in the last frame: [{rect, text, prio, kind}]
var _vfx = null                     # VfxLibrary
var _status_defs: Dictionary = {}   # config.statuses
var _profile_cache: Dictionary = {} # move_id -> profile id
var _aura_rec: Dictionary = {}      # unit_id -> {status_id: aura id}, recorded when a status is applied
var _status_rows: Array = []        # rows drawn in the last frame: [{unit_id, items: [{id, category, stacks, seconds, rect}]}]
var _vfx_log: Array = []            # recent effect phases: [{profile, phase, count}]
var _comeback = null                # evolution in the middle of an adventure battle
var _timing = null                  # cards played at the right moment, in an adventure battle
var _gym = null                     # arena art for gym leader battles
var _identity = null                # trait effects: triggers, zones, knockback, blink


# --- Coordinates ---

# The flip is its own inverse, so this also converts display to world.
func to_display(p: Vector2) -> Vector2:
	return arena_size - p if _flip else p


func dir_to_display(v: Vector2) -> Vector2:
	return -v if _flip else v


func _disp_to_screen(p: Vector2) -> Vector2:
	return view_origin + p * view_scale


# World position: the side's spawn plus arena.partner_spawn_offset (negated for team B).
# In 2v2 it falls back to the active unit's position when arena.spawns_2v2 is missing.
func partner_spawn_world(side: String) -> Vector2:
	var arena: Dictionary = _cfg.get("arena", {})
	var off: Array = arena.get("partner_spawn_offset", [56, 0])
	var o := Vector2(float(off[0]), float(off[1])) * (1.0 if _team_of(side) == "A" else -1.0)
	var spawns: Dictionary = arena.get("spawns_2v2", {}) if TeamView.is_team_mode(sim) else arena.get("spawns", {})
	if spawns.has(side):
		var sp: Array = spawns[side]
		return Vector2(float(sp[0]), float(sp[1])) + o
	var act = _unit(_active_id(side))
	if act != null:
		return _vec(act.position) + o
	return Vector2(240, 470) + o


# Same area the battle resolves. A circle is centred on the target point, pulled in to `range`.
# A line starts at the caster and is `range` long. fallback_dir is used when the target is on the caster.
static func signature_area(caster_pos: Vector2, point: Vector2, move: Dictionary, fallback_dir: Vector2 = Vector2.UP) -> Dictionary:
	var shape: String = str(move.get("shape", "circle"))
	var rng: float = float(move.get("range", 200.0))
	var to := point - caster_pos
	var dir := to.normalized() if to.length() > 0.001 else fallback_dir.normalized()
	var out := {"shape": shape, "origin": caster_pos, "direction": dir, "range": rng}
	if shape == "line":
		out["length"] = rng
		out["width"] = float(move.get("width", 48.0))
		out["center"] = caster_pos + dir * rng * 0.5
		out["radius"] = 0.0
	else:
		out["center"] = point if to.length() <= rng else caster_pos + dir * rng
		out["radius"] = float(move.get("radius", 64.0))
		out["length"] = 0.0
		out["width"] = 0.0
	return out


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


# --- Battle data ---

static func _ug(u, key: String, fallback):
	var v = u.get(key)
	return v if v != null else fallback


func _unit(unit_id: String):
	if sim == null:
		return null
	var units = sim.get("units")
	if units is Dictionary:
		return (units as Dictionary).get(unit_id)
	return null


# Above 2/3 HP intact, above 1/3 cracked, otherwise badly cracked.
static func barrel_frame(ratio: float) -> int:
	if ratio > 0.67:
		return 0
	return 1 if ratio > 0.34 else 2


func _active_id(side: String) -> String:
	if sim == null or side == "":
		return ""
	var act = sim.get("active")
	if act is Dictionary:
		return str((act as Dictionary).get(side, ""))
	return ""


func _ensure_view(unit_id: String):
	if unit_id == "":
		return null
	if _views.has(unit_id):
		return _views[unit_id]
	var u = _unit(unit_id)
	if u == null:
		return null
	var v := UnitView.new()
	v.sprite_library = sprites
	v.status_defs = _status_defs
	v.init_from_unit(u, _dress(v, u), _flip, arena_size, _team_of(str(u.side)))
	v.remote = remote_mode
	_views[unit_id] = v
	return v


# Gives the view the pictures of the unit's family and returns the base ones.
func _dress(v, u):
	var creature: Dictionary = _creatures.get(str(u.creature_id), {})
	# Register evolution sources without decoding all future forms at spawn.
	v.stage_sprite_dirs.clear()
	v.placeholder_color = Color.from_string(str(creature.get("placeholder_color", "")), SpriteLibrary.DEFAULT_COLOR)
	var stages: Array = (creature.get("evolution", {}) as Dictionary).get("stages", [])
	for st in stages:
		if st is Dictionary and str((st as Dictionary).get("sprite_dir", "")) != "":
			v.stage_sprite_dirs[int((st as Dictionary).get("stage", 1))] = str((st as Dictionary)["sprite_dir"])
	return sprites.get_for_creature(creature)


func _move(move_id: String) -> Dictionary:
	var m = _moves.get(move_id)
	if m is Dictionary:
		return m
	# Form variants (<id>@<form>) fall back to the base move.
	var base := VfxLibrary.base_move_id(move_id)
	var b = _moves.get(base) if base != move_id else null
	return b if b is Dictionary else {}


func _attack_profile(uid: String, move_id: String) -> Dictionary:
	var unit = _unit(uid)
	if unit == null:
		return {}
	var profiles: Dictionary = _cfg.get("attack_patterns", {})
	return profiles.get(str(_ug(unit, "form_id", "")), {}).get(move_id, {})


func _move_color(move_id: String) -> Color:
	var m := _move(move_id)
	var element_color: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	return Color.from_string(str(m.get("vfx_color", "")), element_color)


func _move_palette(move: Dictionary) -> String:
	return str(move.get("vfx_palette_type", move.get("type", "normal")))


func _move_ref(move_id: String) -> Dictionary:
	return BattleText.move_ref(move_id, _cfg)


func _move_name(move_id: String) -> String:
	return BattleText.resolve(_move_ref(move_id))


func _unit_ref(unit_id: String) -> Dictionary:
	return BattleText.unit_ref(_unit(unit_id), _cfg)


func _sim_terrain() -> String:
	if sim == null:
		return "neutral"
	var t = sim.get("terrain")
	return str(t) if t != null else "neutral"


# Seconds left in the manual window before an ultimate fires by itself. 0 = waiting for a legal target, -1 = not applicable.
func get_auto_countdown(unit_id: String) -> float:
	var u = _unit(unit_id)
	var v = _views.get(unit_id)
	if u == null or v == null or not _end_beat.is_empty():
		return -1.0
	if _active_id(str(u.side)) != unit_id or not bool(u.is_on_field()) or str(u.state) == "channeling" or str(u.state) == "entering":
		return -1.0
	if v.evolution_stage < v.max_stage:
		return -1.0
	if v.signature_charge < 0.999 or v.signature_cooldown > 0.0:
		return -1.0
	return maxf(0.0, _auto_window - v.sig_ready_t)


# --- Sides and colours ---

func _team_of(side: String) -> String:
	return TeamView.team_of(sim, side)


# self, mate or enemy as seen by the viewer; "" for neutral.
func _rel(side: String) -> String:
	if side == "":
		return ""
	if not _rel_cache.has(side):
		_rel_cache[side] = TeamView.relation(sim, viewer_side, side)
	return str(_rel_cache[side])


func _is_enemy(side: String) -> bool:
	return _rel(side) == "enemy"


func _side_color(side: String) -> Color:
	if TeamView.has_trainers(sim):
		return TeamView.side_color(sim, viewer_side, side)
	return TeamView.relation_color(_rel(side))


func _partner_color(side: String) -> Color:
	if TeamView.has_trainers(sim):
		return TeamView.side_color(sim, viewer_side, side).lightened(0.25)
	return TeamView.partner_color(_rel(side))


func _telegraph_colors(side: String) -> Array[Color]:
	if TeamView.has_trainers(sim) and TeamView.mark(sim, viewer_side, side) != TeamView.MARK_ENEMY:
		var own := _side_color(side)
		return [own, own.lightened(0.6)]
	match _rel(side):
		"self":
			return [ALLY_TELEGRAPH, ALLY_TELEGRAPH_EDGE]
		"mate":
			return [MATE_COLOR, TeamView.MATE_TELEGRAPH_EDGE]
	return [ENEMY_TELEGRAPH, ENEMY_TELEGRAPH_EDGE]


func _damage_number_color(source_id: String, effectiveness: float) -> Color:
	var source = _views.get(source_id)
	if source == null:
		source = _unit(source_id)
	var side: String = str(source.side) if source != null else ""
	var base: Color = NEUTRAL_DAMAGE_COLOR
	if side != "":
		base = ENEMY_DAMAGE_COLOR if _is_enemy(side) else ALLY_DAMAGE_COLOR
	if effectiveness > 1.01:
		return base.lightened(0.22)
	if effectiveness < 0.99:
		return base.darkened(0.24)
	return base


static func _projectile_shape(configured: String, type: String) -> String:
	if configured != "orb":
		return configured
	match type:
		"fire", "dragon": return "flame"
		"water": return "droplet"
		"grass": return "leaf"
		"electric": return "bolt"
		"ice", "steel": return "shard"
		"rock": return "rock"
		"ground": return "clod"
		"flying", "psychic", "dark": return "crescent"
		"ghost": return "wisp"
		"bug", "poison": return "needle"
		_: return "star"


# --- Body anchors ---

# Body centre and label anchors, in display space.
func _body(v, mult: float = 1.0) -> Vector2:
	return v.position + Vector2(0, -v.body_height(BODY_HEIGHT) * mult)


func _head_pos(v) -> Vector2:
	var extra: float = float(v.head_height()) - UnitView.HEAD_H
	if not v.statuses.is_empty():
		extra += 8.0      # clears the status row
	return v.position + Vector2(0, -104.0 - extra)


func _body_vfx_scale(v) -> float:
	return clampf(float(v.scale_shown), 0.75, 1.45) if v != null else 1.0


func _beam_muzzle(caster, feet: Vector2, axis: Vector2) -> Vector2:
	var height := BODY_HEIGHT
	var forward := 0.0
	if caster != null:
		height = caster.head_height() * 0.76
		forward = caster.radius * 0.32
	return feet - Vector2(0, height) + axis * forward


func _sky_eye_offset(actor, heading: Vector2) -> Vector2:
	var fallback: Vector2 = heading * actor.radius * 0.62 - Vector2(0, actor.head_height() * 0.86)
	var source = actor.appearance_sprites if actor.appearance_sprites != null else actor.sprites
	if source == null or source.sprite_dir.get_file() != "rayquaza":
		return fallback
	var attack = source.get_anim("attack")
	if attack == null or attack.frame_size != Vector2i(176, 144):
		return fallback
	var direction := SpriteLibrary.dir_index(heading)
	var tex: Texture2D = attack.get_frame(direction, attack.impact_time(), false)
	if tex == null:
		return fallback
	var rect: Rect2 = actor.posed_rect(tex, actor.current_scale())
	var eye: Vector2 = SKY_FLIGHT_EYES[direction]
	return rect.position - actor.position + (eye / Vector2(attack.frame_size)) * rect.size


# A little behind and to one side of the unit's spawn point: balls are thrown from here and recalled to here.
func _ball_point(v) -> Vector2:
	var dy := 1.0 if v.position.y >= arena_size.y * 0.5 else -1.0
	return v.position + Vector2(-0.3 * dy, dy) * RECALL_REACH


# --- Effect density ---

func is_low_effects() -> bool:
	var d: float = _density_override if _density_override > 0.0 else _fx.density
	return d <= LOW_DENSITY + 0.001


func _crowded() -> bool:
	if TeamView.is_team_mode(sim):
		return true
	var n := 0
	for uid in _views:
		var v = _views[uid]
		if v.visible and v.is_drawable() and v.faint_time < 0.0:
			n += 1
	return n >= 5


# --- Move effects ---

func get_vfx_library():
	if _vfx == null:
		_vfx = VfxLibrary.new()
	return _vfx


# Falls back to the move name, kind and type when the move has no vfx_profile.
func get_vfx_profile_id(move_id: String) -> String:
	if _profile_cache.has(move_id):
		return str(_profile_cache[move_id])
	var move := _move(move_id)
	var pid: String = str(get_vfx_library().resolve_id(move_id, move))
	_profile_cache[move_id] = pid
	AssetVfx.note_move(pid, move)
	return pid


func _regular_vfx_scale(move_id: String, caster_v = null) -> float:
	var m := _move(move_id)
	if str(m.get("kind", "")) == "signature":
		return 1.0
	var body_k := _body_vfx_scale(caster_v)
	if is_low_effects():
		return minf(1.45, 1.1 * body_k)
	if str(m.get("kind", "")) in ["heal", "status", "field", "protect", "guard"] or float(m.get("power", 0.0)) >= 16.0:
		return minf(1.9, 1.45 * body_k)
	return minf(1.9, 1.28 * body_k)


func _ctx(caster_v, target_v, point = null) -> Dictionary:
	var ctx: Dictionary = {"k": 1.0}
	var c: Vector2 = arena_size * 0.5
	if caster_v != null:
		ctx["caster"] = _body(caster_v)
		ctx["caster_feet"] = caster_v.position
		c = caster_v.position
	if target_v != null:
		ctx["target"] = _body(target_v)
		ctx["target_feet"] = target_v.position
	elif point is Vector2:
		ctx["target"] = (point as Vector2) + Vector2(0, -BODY_HEIGHT)
		ctx["target_feet"] = point
	else:
		var fwd: Vector2 = c + (SpriteLibrary.dir_vector(caster_v.dir) * 80.0 if caster_v != null else Vector2.ZERO)
		ctx["target"] = fwd + Vector2(0, -BODY_HEIGHT)
		ctx["target_feet"] = fwd
	if not ctx.has("caster"):
		ctx["caster"] = ctx["target"]
		ctx["caster_feet"] = ctx["target_feet"]
	ctx["point"] = point if point is Vector2 else ctx["target_feet"]
	return ctx


func _anchor(key: String, ctx: Dictionary) -> Vector2:
	match key:
		"caster":
			return ctx["caster"]
		"caster_feet":
			return ctx["caster_feet"]
		"target_feet":
			return ctx["target_feet"]
		"point":
			return ctx["point"]
	return ctx["target"]


func _spec_color(v: Variant, base: Color) -> Color:
	var s := str(v) if v != null else "type"
	if s == "" or s == "type":
		return base
	if s == "white":
		return Color.WHITE
	return Color.from_string(s, base)


# Plays one profile phase (cast, beam or impact) and returns the number of primitives. Low-effect mode uses profile.low.
func _play_phase(pid: String, phase: String, ctx: Dictionary) -> int:
	if pid == "":
		return 0
	var lib = get_vfx_library()
	var specs: Array = lib.phase_specs(pid, phase, is_low_effects())
	var profile: Dictionary = lib.profile(pid)
	if specs.is_empty() and phase != "impact":
		return 0
	var type: String = lib.profile_type(pid)
	var base_col: Color = TYPE_COLORS.get(type, Color.WHITE)
	var k: float = float(ctx.get("k", 1.0))
	var basic_attack := bool(ctx.get("basic_attack", false))
	var suppress_ritual := basic_attack or bool(ctx.get("suppress_ritual", false))
	var compact_impact := phase == "impact" and basic_attack
	var default_at := "caster" if phase == "cast" else "target"
	var n := 0
	for item in specs:
		if not (item is Dictionary):
			continue
		var spec: Dictionary = item
		var pname: String = str(spec.get("p", ""))
		if pname == "afterimage":
			pname = "speedlines"
		if basic_attack and pname in ["ring", "glyph", "pillar", "dome"]:
			continue
		if compact_impact and pname in ["flash", "starburst"]:
			continue
		var anchor := str(spec.get("at", default_at))
		if suppress_ritual and anchor.ends_with("_feet") and pname in ["ring", "glyph", "pillar", "lattice"]:
			continue
		var at := _anchor(anchor, ctx)
		var pos := at
		# Casts point at the target; impacts carry on along the caster-to-target direction.
		var tgt: Vector2 = ctx["target"]
		var cst: Vector2 = ctx["caster"]
		var to: Vector2 = tgt if at.distance_to(tgt) > 1.0 else at + (tgt - cst)
		if str(spec.get("from", "")) == "caster":
			pos = ctx["caster"]
			to = at
		if compact_impact or (pname == "elemental" and not spec.has("element")):
			spec = spec.duplicate()
			if compact_impact:
				spec["life"] = minf(float(spec.get("life", BASIC_HIT_FX_LIFE)), BASIC_HIT_FX_LIFE)
				if spec.has("n"):
					spec["n"] = mini(int(spec["n"]), 4)
			if pname == "elemental" and not spec.has("element"):
				spec["element"] = type
		var col := _spec_color(spec.get("color"), base_col)
		var layer: Node2D = _pfx if pname == "pillar" else _fx
		if layer.spawn_prim(pname, pos, to, col, spec, k):
			n += 1
			if compact_impact and n >= 2:
				break
	if phase == "beam" and not is_low_effects():
		var beam_id: String = AssetVfx.pick(pid, profile, "beam")
		if beam_id != "":
			_pfx.spawn_asset_beam(ctx["caster"], ctx["target"], 20.0 * k, AssetVfx.frames(beam_id))
			n += 1
	if phase in ["cast", "impact"] and not compact_impact:
		_play_move_choreography(pid, phase, ctx, base_col, k)
		var asset_id: String = AssetVfx.pick(pid, profile, phase)
		if asset_id != "" and not (suppress_ritual and asset_id.begins_with("circle_")) \
				and (not is_low_effects() or phase == "impact"):
			var asset: Dictionary = AssetVfx.frames(asset_id)
			if not asset.is_empty():
				var place: Vector2 = ctx["caster"] if phase == "cast" else ctx["target"]
				var size: float = (54.0 if phase == "cast" else 72.0) * k
				# Uncoloured hit art is white and takes the type colour; coloured art keeps its own.
				var tint := Color.WHITE
				if AssetVfx.is_tintable(asset_id):
					tint = base_col
				if asset_id.begins_with("circle_"):
					var feet: Vector2 = ctx["caster_feet"] if phase == "cast" else ctx["target_feet"]
					_ground_assets.spawn_asset(feet, size, asset, 0.45, true, tint)
				elif asset_id == "hit_heavy":
					# The heavy-hit art is a top-down ground ring: lay it under the feet and add a spark on the body.
					_ground_assets.spawn_asset(ctx["target_feet"], size * 1.15, asset, 0.5, true, tint)
					var spark: Dictionary = AssetVfx.frames("hit_spark")
					if not spark.is_empty():
						_pfx.spawn_asset(place.lerp(ctx["caster"], 0.16), size * 0.6, spark,
							0.30, false, Color(tint, 0.82))
				else:
					if AssetVfx.is_tintable(asset_id):
						size *= 0.68
						place = place.lerp(ctx["caster"], 0.16)
						tint.a = 0.82
					_pfx.spawn_asset(place, size, asset, 0.48 if phase == "cast" else 0.42, false, tint)
				n += 1
		if phase == "impact" and not is_low_effects():
			var ground_id: String = AssetVfx.pick(pid, profile, "ground")
			if ground_id != "":
				var feet: Vector2 = ctx["target_feet"]
				var key := "%s:%d:%d" % [pid, roundi(feet.x / 32.0), roundi(feet.y / 32.0)]
				if _time - float(_ground_asset_times.get(key, -10.0)) >= 0.35:
					if _ground_asset_times.size() > 64:
						_ground_asset_times.clear()
					_ground_asset_times[key] = _time
					_ground_assets.spawn_asset(feet, 86.0 * k, AssetVfx.frames(ground_id), 0.9, true)
	_vfx_log.append({"profile": pid, "phase": phase, "count": n})
	if _vfx_log.size() > 64:
		_vfx_log.pop_front()
	return n


func _play_move_choreography(pid: String, phase: String, ctx: Dictionary, col: Color, scale: float) -> void:
	var style := ""
	if phase == "cast":
		match pid:
			"surf": style = "wave"
			"rock_slide": style = "rocks"
			"bubble_beam": style = "bubbles"
			"petal_dance": style = "storm"
	elif phase == "impact":
		match pid:
			"solar_beam", "hyper_beam": style = "beam"
			"blizzard", "icy_wind", "ice_signature": style = "storm"
			"psychic": style = "psychic"
			"leech_seed": style = "drain"
			"earthquake": style = "quake"
	if style == "" or (is_low_effects() and style in ["storm", "bubbles"]):
		return
	var origin: Vector2 = ctx["caster"]
	var target: Vector2 = ctx["target"]
	if style in ["storm", "rocks", "quake"]:
		target = ctx["point"]
	var duration := 0.68 if style in ["wave", "rocks", "bubbles", "beam"] else 0.55
	if phase == "cast" and style in ["wave", "rocks", "bubbles"]:
		duration = maxf(0.45, float(ctx.get("windup", duration)))
	if style == "storm":
		duration = 1.0
	_fx.spawn_move_choreography(style, origin, target, col, scale, duration)


func _spawn_move_accent(recipe: Array, point: Vector2, axis: Vector2, tint: Color) -> void:
	_fx.spawn_signature_scene(recipe[0], point, point + axis * 22.0, recipe[1], recipe[2], true, "", tint)


# --- Hits ---

static func is_heavy_hit(ev: Dictionary) -> bool:
	var amount: int = int(ev.get("amount", 0))
	if amount <= 0 or String(ev.get("move_id", "")) == "":
		return false
	return bool(ev.get("critical", false)) or float(amount) / float(maxi(1, int(ev.get("max_hp", 1)))) >= HEAVY_HIT_HP_RATIO


# Hit-stop in seconds, scaled between HIT_STOP_MIN and HIT_STOP_MAX by the share of max HP lost.
# Light hits, periodic damage and damage without a move return 0.
static func hit_stop_time(ev: Dictionary, kind: String) -> float:
	var amount: int = int(ev.get("amount", 0))
	if amount <= 0 or bool(ev.get("periodic", false)) or str(ev.get("move_id", "")) == "":
		return 0.0
	if str(ev.get("status", "")) in ["burn", "poisoned", "poison"]:
		return 0.0
	var sig := kind == "signature"
	if not sig and not is_heavy_hit(ev):
		return 0.0
	var ratio := float(amount) / float(maxi(1, int(ev.get("max_hp", 1))))
	var t := lerpf(HIT_STOP_MIN, UnitView.HIT_STOP_MAX, clampf((ratio - HEAVY_HIT_HP_RATIO) / 0.3, 0.0, 1.0))
	if sig or bool(ev.get("critical", false)):
		t = maxf(t, 0.065)
	return minf(t, UnitView.HIT_STOP_MAX)


# Accumulate the actual HP changes, rather than showing one tick and silently
# discarding the remaining ticks. At most two categories per source relation/unit.
func _accumulate_periodic(ev: Dictionary, kind: String) -> void:
	var uid := str(ev.get("unit_id", "")) if kind == "heal" else str(ev.get("target_id", ""))
	var amount := maxi(0, int(ev.get("amount", 0)))
	if amount == 0 or not _views.has(uid):
		return
	var source := str(ev.get("source_id", ""))
	var source_unit = _unit(source)
	var key := uid + ":" + kind + ":" + _rel(str(source_unit.side) if source_unit != null else "")
	if not _periodic_totals.has(key):
		_periodic_totals[key] = {"unit_id": uid, "source_id": source, "kind": kind, "amount": 0, "at": _time}
	_periodic_totals[key]["amount"] += amount


func _show_tick_feedback(ev: Dictionary, kind: String) -> bool:
	if not bool(ev.get("periodic", false)):
		return true
	var unit_id := str(ev.get("unit_id", ev.get("target_id", "")))
	var key := unit_id + ":" + kind
	var at := float(ev.get("time", _time))
	var last := float(_last_periodic_feedback.get(key, -1000.0))
	if at >= last and at - last < PERIODIC_FEEDBACK_INTERVAL:
		return false
	_last_periodic_feedback[key] = at
	return true


# --- Status auras ---

# profile.aura wins. Without a record (after a snapshot), _aura_of infers the aura from the status.
func _record_aura(unit_id: String, sid: String, move_id: String) -> void:
	if move_id == "":
		var previous: Dictionary = _aura_rec.get(unit_id, {})
		previous.erase(sid)
		return
	if not _aura_rec.has(unit_id):
		_aura_rec[unit_id] = {}
	(_aura_rec[unit_id] as Dictionary)[sid] = _source_aura(sid, move_id)


func _source_aura(sid: String, move_id: String) -> String:
	if sid == "haste" and str(_move(move_id).get("ultimate_pattern", "")) == "rage":
		return "rage"
	return str(get_vfx_library().profile_aura(get_vfx_profile_id(move_id)))


func _aura_of(unit_id: String, sid: String) -> String:
	var rec: Dictionary = _aura_rec.get(unit_id, {})
	var aura := str(rec.get(sid, ""))
	if not rec.has(sid):
		# status_sources keeps the move that caused the status, so a rebuilt view can restore that move's own aura.
		var v = _views.get(unit_id)
		if v != null and v.status_sources.has(sid):
			var src: Variant = v.status_sources[sid]
			var mid: String = str((src as Dictionary).get("move_id", "")) if src is Dictionary else ""
			if mid != "":
				aura = _source_aura(sid, mid)
	var dv: Variant = _status_defs.get(sid)
	return str(get_vfx_library().aura_for_status(sid, dv as Dictionary if dv is Dictionary else {}, aura))


func _status_cat(sid: String) -> String:
	var dv: Variant = _status_defs.get(sid)
	return VfxLibrary.status_category(sid, dv as Dictionary if dv is Dictionary else {})


# --- Floating text ---

# Raw text needs no translation; keys and refs resolve while drawing. icon is "draw", "ball" or "".
func _spawn_raw(text: String, display_pos: Vector2, color: Color, size: float, life: float = TEXT_LIFE, icon: String = "") -> void:
	_push_text({"text": text}, display_pos, color, size, life, icon)


func _spawn_key(key: String, params: Dictionary, display_pos: Vector2, color: Color, size: float, life: float = TEXT_LIFE, icon: String = "") -> void:
	_push_text({"ref": BattleText.loc_ref(key, params)}, display_pos, color, size, life, icon)


func _spawn_ref(ref: Dictionary, display_pos: Vector2, color: Color, size: float, life: float = TEXT_LIFE, icon: String = "") -> void:
	_push_text({"ref": ref}, display_pos, color, size, life, icon)


func _push_text(entry: Dictionary, display_pos: Vector2, color: Color, size: float, life: float, icon: String) -> void:
	if quiet_combat_text and entry.has("ref"):
		return
	# Halve the floating text when crowded.
	var cap: int = 12 if _crowded() else (MAX_TEXTS if _fx.density >= 0.999 else maxi(8, roundi(float(MAX_TEXTS) * _fx.density * 0.8)))
	# Continuous healing and statuses repeat the same text; keep one per unit for a short time.
	if entry.has("ref") or (entry.has("text") and str(entry["text"]).begins_with("+")):
		for old in _texts:
			if float(old.get("t", 1.0)) < 0.45 and old.get("ref", {}) == entry.get("ref", {}) and old.get("text", "") == entry.get("text", "") \
					and (old.get("anchor", old["pos"]) as Vector2).distance_to(display_pos) < 42.0:
				return
	var ref: Dictionary = entry.get("ref", {})
	var key := str(ref.get("loc", ""))
	var major := size >= 48.0 or key in ["battle.fx.protected", "battle.fx.crit"]
	entry["priority"] = int(entry.get("priority", 2 if major else 1))
	while _texts.size() >= cap:
		var victim := 0
		for i in range(1, _texts.size()):
			if int(_texts[i].get("priority", 1)) < int(_texts[victim].get("priority", 1)):
				victim = i
		if int(entry.priority) < int(_texts[victim].get("priority", 1)):
			return
		_texts.remove_at(victim)
	# Several hits can land on one target in the same instant; stack their numbers.
	var nearby := 0
	for old in _texts:
		if float(old.get("t", 1.0)) < 0.3 and (old.get("anchor", old["pos"]) as Vector2).distance_to(display_pos) < 18.0:
			nearby += 1
	entry["anchor"] = display_pos
	entry["pos"] = display_pos + Vector2(float(nearby % 3) * 42.0, -float(nearby % 3) * 34.0)
	entry["t"] = 0.0
	entry["color"] = color
	entry["size"] = minf(24.0, size * 0.76) if quiet_combat_text else size
	entry["life"] = life
	entry["icon"] = icon
	_texts.append(entry)


# One hint line at height `at` (0 = top edge, 1 = bottom). Shared by story battles and gym rules.
func draw_battle_line(font: Font, k: float, key: String, col: Color, at: float) -> void:
	draw_battle_text(font, k, BattleText.t(key), col, at)


func draw_battle_text(font: Font, k: float, raw: String, col: Color, at: float) -> void:
	var text := BattleText.shown(font, raw)
	var px: int = maxi(_min_px(), roundi(30.0 * k))
	var room: float = field_rect.size.x * 0.92
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if w > room - px:
		px = maxi(12, floori(float(px) * (room - px) / w))
		w = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var line_y := field_rect.size.y * at if at > 0.0 else float(px) * 1.35
	var c := Vector2(field_rect.get_center().x, field_rect.position.y + line_y)
	var plate := Rect2(c.x - w * 0.5 - px * 0.7, c.y - px * 0.95, w + px * 1.4, px * 1.9)
	_overlay.draw_rect(plate, Color(0.03, 0.07, 0.12, 0.82))
	_overlay.draw_rect(plate, Color(col, 0.85), false, maxf(1.5, 2.0 * k))
	_note_text(px)
	BattleText.draw_text(_overlay, font, Vector2(c.x - w * 0.5, c.y + float(px) * 0.36), text, px, col, text != raw, maxi(3, px / 7), Color(0.02, 0.04, 0.07))


# The minimum is in physical pixels, after canvas stretching and parent scaling.
func _min_px() -> int:
	return ceili(float(MIN_TEXT_PX) / _phys - 0.001)


func _note_text(px: int) -> void:
	_min_text_px = mini(_min_text_px, roundi(float(px) * _phys))


func _update_phys() -> void:
	if not is_inside_tree():
		_phys = 1.0
		return
	var xf: Transform2D = get_viewport().get_final_transform() * _overlay.get_global_transform_with_canvas()
	_phys = maxf(0.05, xf.get_scale().x)


# --- Camera ---

# The chosen zoom must leave room for both endpoints, the hit point, and the
# sprite height above each foot position inside the same portrait-safe frame.
func _frame_camera(wanted: Vector2, zoom: float, points: Array[Vector2]) -> void:
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	bounds = bounds.grow_individual(54.0, 82.0, 54.0, 32.0).intersection(Rect2(Vector2.ZERO, arena_size))
	var fit := arena_size / bounds.size.max(Vector2.ONE)
	_camera_target_zoom = clampf(zoom, 1.0, maxf(1.0, minf(fit.x, fit.y)))
	var half := arena_size / (2.0 * _camera_target_zoom)
	var low := half.max(bounds.end - half)
	var high := (arena_size - half).min(bounds.position + half)
	_camera_target_focus = wanted.clamp(low.min(high), high.max(low))


func _camera_punch(at: Vector2, zoom: float, seconds: float, fighters: Array[Vector2] = []) -> void:
	if is_low_effects() or _time < _interaction_camera_until:
		return
	var center := arena_size * 0.5
	var points: Array[Vector2] = [at]
	points.append_array(fighters)
	_frame_camera(center + (at - center).limit_length(150.0) * 0.15, zoom, points)
	_camera_hold = maxf(_camera_hold, seconds)


# A stronger exchange takes precedence while an earlier focus is held.
func _camera_interaction(at: Vector2, level: int, hold: float = 0.0, fighters: Array[Vector2] = []) -> void:
	if is_low_effects() or not _end_beat.is_empty():
		return
	if _time < _interaction_camera_until and level <= _interaction_camera_level:
		return
	_interaction_camera_level = level
	var seconds := maxf(hold, 0.14 + 0.045 * level)
	_interaction_camera_until = _time + seconds
	var center := arena_size * 0.5
	var points: Array[Vector2] = [at]
	points.append_array(fighters)
	_frame_camera(center + (at - center).limit_length(125.0) * (0.20 + 0.10 * level), 1.025 + 0.021 * level, points)
	_camera_hold = seconds
	if level >= 2 and _shake_t < SHAKE_LIFE * 0.26:
		_shake_t = SHAKE_LIFE * 0.26
		_shake_amp = SHAKE_AMP * (0.15 + 0.07 * level)


func _camera_signature_charge(from: Vector2, to: Vector2, windup: float, id: String = "") -> void:
	if is_low_effects():
		return
	_camera_charge_total = maxf(windup, 0.15)
	_camera_charge_left = _camera_charge_total
	_camera_charge_from = from
	_camera_charge_to = to
	_camera_charge_id = id
	_camera_impact_left = 0.0
	_camera_hold = maxf(_camera_hold, _camera_charge_total)
	if _time >= _interaction_camera_until:
		var center := arena_size * 0.5
		_frame_camera(center + (from - center).limit_length(150.0) * 0.15, CAMERA_SIGNATURE_CHARGE_ZOOM, [from, to])


func _camera_signature_impact(at: Vector2, fighters: Array[Vector2] = []) -> void:
	_camera_charge_left = 0.0
	_camera_charge_id = ""
	if is_low_effects():
		return
	_camera_impact_left = 0.34
	_camera_punch(at, CAMERA_SIGNATURE_IMPACT_ZOOM, 0.26, fighters)


func _tick_camera(real_delta: float) -> void:
	if _camera_charge_left > 0.0:
		_camera_charge_left = maxf(0.0, _camera_charge_left - real_delta)
		var progress := 1.0 - _camera_charge_left / _camera_charge_total
		var focus := _camera_charge_from.lerp(_camera_charge_to, smoothstep(0.0, 1.0, progress))
		if _time >= _interaction_camera_until:
			var center := arena_size * 0.5
			_frame_camera(center + (focus - center).limit_length(150.0) * 0.15, CAMERA_SIGNATURE_CHARGE_ZOOM, [_camera_charge_from, _camera_charge_to])
			_camera_hold = maxf(_camera_hold, _camera_charge_left)
	_camera_impact_left = maxf(0.0, _camera_impact_left - real_delta)
	_camera_hold = maxf(0.0, _camera_hold - real_delta)
	if _camera_hold <= 0.0:
		_camera_target_zoom = 1.0
		_camera_target_focus = arena_size * 0.5
	var smoothing := 1.0 - exp(-CAMERA_RETURN_SPEED * real_delta)
	_camera_zoom = lerpf(_camera_zoom, _camera_target_zoom, smoothing)
	_camera_focus = _camera_focus.lerp(_camera_target_focus, smoothing)


func get_shake_strength() -> float:
	return _shake_amp * (_shake_t / SHAKE_LIFE) if _shake_t > 0.0 else 0.0


func _shake_offset() -> Vector2:
	if _shake_t <= 0.0:
		return Vector2.ZERO
	var k := _shake_t / SHAKE_LIFE
	var amp := _shake_amp * k * view_scale / 1.5
	return Vector2(sin(_time * 91.0) * amp, cos(_time * 67.0) * amp * 0.7)
