extends RefCounted

# View state of one unit: animation choice and timing, hit and evolution effects, windup hints and HP bar easing.
# Not a node; the unit layer of arena_view calls the draw_* functions.
#
# position and dir are in display space: team B viewers see the arena rotated by 180 degrees (see arena_view.gd).
# In remote mode the position eases towards the snapshot. Size changes are anchored at the feet.
# Status icons with text are drawn by arena_view in screen space, to keep them readable on phones.
#
# Hit-stop freezes only the view clock (animation, flash, shake, squash). Position, facing, windup and fainting follow
# the simulation. One hit holds for at most HIT_STOP_MAX and a chain for at most HIT_STOP_CHAIN; a new chain starts only
# after HIT_STOP_RECOVER, so rapid hits never add up to a long freeze.

const TeamView := preload("res://scripts/ui/team_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")
const RoleBadge := preload("res://scripts/view/role_badge.gd")
const CombatMotion := preload("res://scripts/view/combat_motion.gd")

const SPRITE_SCALE := 2.5        # source pixels to world units; slightly larger than terrain (2x) to stay readable on phones
const OVERSIZE_THRESHOLD := 130.0
const OVERSIZE_SCALE := 0.80
const HURT_TIME := 0.32
const FLASH_TIME := 0.10
const BASIC_FLASH_TIME := 0.07
const SHAKE_TIME := 0.22
const ENTER_TIME := 0.45
const ENTER_BALL_TIME := 0.2      # ball flight; sprite and HP bar stay hidden, and the bounce that follows (0.45 s) nearly fits the 0.6 s entering state
const FAINT_DIM := Color(0.5, 0.5, 0.56)   # approximates desaturation by modulation, since the compatibility renderer has no shader here
const FAINT_FADE_TIME := 0.7
const FAINT_HOLD_TIME := 0.25
const HP_BAR_W := 44.0
const HP_BAR_H := 6.0
const WALK_STATES := ["seeking", "approaching", "retreating"]
const WALK_ANIM_RATE := 0.84
const IDLE_ANIM_RATE := 0.9
const REMOTE_RATE := 14.0        # 1/s; position += (target - position) * (1 - e^(-rate * dt))
const REMOTE_SNAP_DIST := 96.0   # beyond this distance jump to the target (spawn points, teleports)
const REMOTE_TURN_MARGIN := 0.14  # about 8 degrees past an octant border, so snapshots do not flip the facing back and forth
const REMOTE_TURN_HOLD := 0.09    # short hold after a turn; large turns still react at once
const EVOLUTION_CUE_TIME := 0.28
const STAGE_SCALE_STEP := 0.06   # growth per evolution stage when the snapshot has no visual_scale
const SCALE_TRANSITION := 0.45   # seconds
const SCALE_BUMP := 0.12         # brief extra growth during the transition
const HEAD_H := 64.0             # HP bar height above the feet at scale 1
const GOLD := Color("f4cb61")
const STATUS_ORDER: Array[String] = ["taunt", "mark", "burn", "poisoned", "slow", "atk_up", "def_up", "regen"]
const STATUS_COLORS := {
	"atk_up": Color("ff6b5e"),
	"def_up": Color("4fa3ff"),
	"slow": Color("a88bff"),
	"regen": Color("6cd36c"),
	"burn": Color("ff8a3d"),
	"poisoned": Color("be67df"),
	"mark": Color("ff3b5c"),
	"taunt": Color("ffd23f"),
}
# Status icon colours by category; STATUS_COLORS covers older status ids.
const CATEGORY_COLORS := {
	"attack_up": Color("ff6b5e"), "defense_up": Color("4fa3ff"), "speed_up": Color("4fe0ff"), "crit_up": Color("ffcf5a"),
	"speed_down": Color("a88bff"), "attack_down": Color("c98a7e"), "defense_down": Color("7e98c9"),
	"paralysis": Color("ffe14d"), "sleep": Color("a6a5ff"), "stun": Color("ffb347"), "rooted": Color("9cdb76"), "protect": Color("a8ffe0"),
	"freeze": Color("a7eaff"), "guard": Color("f1ce82"), "phasing": Color("c2d3ea"),
	"heal_block": Color("fc7890"), "action_down": Color("bab4dc"),
	"heal": Color("6cd36c"), "burn": Color("ff8a3d"), "poison": Color("be67df"), "mark": Color("ff3b5c"), "taunt": Color("ffd23f"),
	"other": Color("c4ced5"),
}
const AILMENT_TINTS := {
	"burn": Color(1.13, 0.83, 0.69),
	"poison": Color(1.07, 0.76, 1.14),
	"phasing": Color(0.72, 0.83, 1.02, 0.74),
}
const ROLE_COLORS := RoleBadge.LEGACY_COLORS   # for callers that still use the older roles; see RoleBadge.COLORS
const ROLE_BADGE_R := 8.5       # world units, about 6 physical pixels on a phone
const COUNTER_PIPS_MAX := 5      # pips drawn per trait counter
const BELLY_HIT_TIME := 0.29
const AQUA_RING_PULSE_TIME := 0.28
const SQUASH_TIME := 0.22        # squash and rebound after a knockback
const HIT_STOP_MAX := 0.08       # seconds per hit
const HIT_STOP_CHAIN := 0.1      # seconds for a chain of hits
const HIT_STOP_RECOVER := 0.2    # seconds without hit-stop before a new chain starts

var unit_id := ""
var side := ""
var ailment_tint := Color.WHITE
var team := ""                   # "A" (bottom of the world) or "B" (top); in 1v1 player = A, opponent = B
var creature_id := ""
var sprites = null               # SpriteLibrary.SpriteSet
var appearance_sprites = null
var action_scale := 1.0
var body_drop_press := 0.0
var bear_paw_heat := 0.0
var waterfall_left := 0.0
var position := Vector2.ZERO
var hop_height := 0.0              # Visual lift above the ground marker during Earthquake.
var radius := 18.0
var dir := 0
var state := ""
var target_id := ""
var anim_name := "idle"
var anim_time := 0.0
var anim_rate := 1.0
var hurt_timer := 0.0
var flash_timer := 0.0
var _soft_hit_flash := false
var shake_timer := 0.0
var enter_timer := 0.0
var enter_hold := 0.0            # above 0 while the ball is in flight: sprite hidden, enter_timer paused
var knock := Vector2.ZERO      # display offset: thrown back by the last blow
var stay_down := false          # beaten by the last blow: the body lies there until the battle is left
var faint_time := -1.0           # 0 or more while the faint animation plays
var hp_ratio := 1.0
var veil := 1.0                 # 1 = normal; story battles fade a leaving unit into the mist (set by ArenaView from sim.story_view)
var hp_shown := 1.0              # eased HP ratio
var hp_lag := 1.0                # white trail that drops after a hit
var visible := true
# Attack windup.
var signature_recoil := Vector2.ZERO
var belly_windup := 0.0
var belly_hit := 0.0
var belly_push := Vector2.ZERO
var aqua_ring_pulse := 0.0
var root_close_left := 0.0
var root_mesh_axis := Vector2.LEFT
var wing_rush_left := 0.0
var horn_drill_left := 0.0
var horn_drill_heading := Vector2.RIGHT
var wing_rush_heading := Vector2.RIGHT
var shield_hit_left := 0.0
var shield_hit_side := Vector2.UP
var recovery_cue_left := 0.0
var recovery_cue_total := 0.0
var _clash_pose_left := 0.0
var _clash_strike_left := 0.0
var _clash_strike_seconds := 0.17
var clash_victory_left := 0.0
var shear_tint_left := 0.0
const FLAME_POUNCE_LIFT_TIME := 0.235
const ELASTIC_RECOIL_TIME := 0.32
const RETURN_KICK_TURN_TIME := 0.21
var return_kick_plant := 0.0
var flame_pounce_left := 0.0
var elastic_recoil_left := 0.0
var _elastic_axis := Vector2.RIGHT
var _clash_victory_seconds := 0.49
var windup_total := 0.0
var windup_t := -1.0             # below 0 = no windup
var windup_move_id := ""
var windup_direction := Vector2.ZERO
var windup_target_id := ""
var alive_view := true           # false once the faint fade has finished
var flip := false                # display space rotated by 180 degrees
var arena_size := Vector2(480, 576)
var remote := false
var target_position := Vector2.ZERO   # simulation position in display space
var _remote_turn_hold := 0.0
var shield_left := 0.0
var shield_move_id := ""
var signature_charge := 0.0
var role := ""
var is_partner := false
var partner_left := 0.0
var partner_total := 8.0
var evolution_stage := 1
var max_stage := 1
var statuses: Dictionary = {}    # status id -> {time_left, stacks}, normalised from the snapshot every frame
var status_defs: Dictionary = {} # config.statuses, set by arena_view; used to infer categories
var status_sources: Dictionary = {}  # {id: {source_id, move_id}} from a local core; selects auras per move
var signature_cooldown := 0.0
var sig_ready_t := 0.0           # seconds since the ultimate became ready; advances locally between snapshots
var _sig_ready_sim := -1.0
var evolution_cue := 0.0
var radiance := 0.0             # 0..1, how far the sprite is lost in light (comeback_fx.gd)
var stage_sprites: Dictionary = {}   # stage -> SpriteSet
var stage_sprite_dirs: Dictionary = {} # stage -> sprite_dir; decoded only when the stage is reached
var sprite_library = null
var placeholder_color := Color("c4ced5")
var base_sprites = null
# Body size and control.
var visual_scale := 1.0          # target size from the snapshot
var scale_shown := 1.0           # size as drawn
var breath_active := false
var hold_attack_pose := false
var shell_active := false
var brace_left := 0.0
var _scale_from := 1.0
var _scale_t := -1.0             # 0 or more during a size transition
var _has_visual_scale := false
var control := ""                # paralysis, sleep, stun or ""
var protected := false
# Trait state; missing snapshot fields use defaults.
var stance := ""
var counters: Array = []         # [{id, n}] for counters above 0, sorted by id
var counter_flash := 0.0         # flash when a counter changes
var squash_t := 0.0              # knockback: stretched sideways and flattened, then rebounds
var hit_stop_left := 0.0         # above 0 while the view clock is frozen
var _hit_stop_chain := 0.0       # hit-stop used by the current chain
var _hit_stop_rest := 0.0        # time since the last hit-stop ended
var _squash_dir := Vector2.RIGHT
var last_pips: Array = []        # counters drawn by the last draw_hp_bar
var motion = CombatMotion.new()


static func _g(u, key: String, fallback):
	var v = u.get(key)
	return v if v != null else fallback


# An evolution may lead into another family (Eevee), which has pictures of its own for every stage.
func change_family(u, sprite_set) -> void:
	creature_id = str(u.creature_id)
	stage_sprites.clear()
	base_sprites = sprite_set
	sprites = sprite_set
	evolution_stage = 0   # read the stage again


func to_display(p: Vector2) -> Vector2:
	return arena_size - p if flip else p


func init_from_unit(u, sprite_set, p_flip: bool = false, p_arena_size: Vector2 = Vector2(480, 576), p_team: String = "") -> void:
	unit_id = str(u.id)
	side = str(u.side)
	team = p_team if p_team != "" else ("B" if side == "opponent" or side.begins_with("b") else "A")
	creature_id = str(u.creature_id)
	sprites = sprite_set
	base_sprites = sprite_set
	flip = p_flip
	arena_size = p_arena_size
	position = to_display(_vec(u.position))
	target_position = position
	radius = float(u.radius)
	var f: Vector2 = _vec(u.facing)
	if flip:
		f = -f
	var own_up := (team == "A") != flip
	dir = SpriteLibrary.dir_index(f) if f.length_squared() > 0.0001 else (4 if own_up else 0)
	state = str(u.state)
	hp_ratio = _ratio(u)
	hp_shown = hp_ratio
	hp_lag = hp_ratio
	anim_name = _anim_for_state(state)
	if state == "entering":
		enter_timer = ENTER_TIME
	if state == "fainted":
		# Already fainted when first seen, so skip the animation.
		alive_view = false
	_read_v3(u, 0.0)
	_read_v5(u, 0.0, true)
	motion.clock = float(absi(unit_id.hash()) % 1000) * TAU / 1000.0


func _ratio(u) -> float:
	var mx: float = maxf(1.0, float(u.max_hp))
	return clampf(float(u.hp) / mx, 0.0, 1.0)


func _anim_for_state(s: String) -> String:
	if s == "attacking" or s == "channeling":
		return "attack"
	if s == "hurt":
		return "hurt"
	if s == "fainted":
		return "faint"
	if WALK_STATES.has(s):
		return "walk"
	return "idle"


func _set_anim(n: String, restart: bool = false) -> void:
	if n != anim_name or restart:
		anim_name = n
		anim_time = 0.0
		anim_rate = 1.0


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


# Used for spawns and swaps.
func snap_to(display_pos: Vector2) -> void:
	position = display_pos
	target_position = display_pos
	motion.cancel()


func update(delta: float, u, keep_attack_pose := false) -> void:
	hold_attack_pose = keep_attack_pose
	target_position = to_display(_vec(u.position)) + knock
	if remote and position.distance_to(target_position) <= REMOTE_SNAP_DIST:
		position += (target_position - position) * (1.0 - exp(-REMOTE_RATE * delta))
	else:
		position = target_position
	var f: Vector2 = _vec(u.facing)
	if f.length_squared() > 0.0001:
		var display_facing: Vector2 = -f if flip else f
		if remote:
			_remote_turn_hold = maxf(0.0, _remote_turn_hold - delta)
			var desired := SpriteLibrary.dir_index(display_facing)
			var turning_angle := absf(SpriteLibrary.dir_vector(dir).angle_to(display_facing))
			var fast_turn := str(u.state) == "attacking" or str(u.state) == "channeling" or turning_angle >= PI * 0.5
			if fast_turn or (desired != dir and _remote_turn_hold <= 0.0 and turning_angle >= PI * 0.125 + REMOTE_TURN_MARGIN):
				dir = desired
				_remote_turn_hold = 0.0 if fast_turn else REMOTE_TURN_HOLD
		else:
			dir = SpriteLibrary.dir_index(display_facing)
			_remote_turn_hold = 0.0
	var sl = u.get("shield_time_left")
	shield_left = float(sl) if sl != null else 0.0
	var shield_source = u.get("shield_move_id")
	shield_move_id = str(shield_source) if shield_left > 0.0 and shield_source != null else ""
	var sc = u.get("signature_charge")
	signature_charge = float(sc) if sc != null else 0.0
	hp_ratio = _ratio(u)
	target_id = str(u.target_id)
	_read_v3(u, delta)
	_read_v5(u, delta, false)
	# vd is the view-clock step, 0 during hit-stop.
	var vd := tick_hit_stop(delta)
	brace_left = maxf(0.0, brace_left - vd)
	evolution_cue = maxf(0.0, evolution_cue - delta)
	counter_flash = maxf(0.0, counter_flash - delta)
	squash_t = maxf(0.0, squash_t - vd)
	var s: String = str(u.state)
	if s != state:
		_on_state_changed(state, s)
		state = s
	_clash_pose_left = maxf(0.0, _clash_pose_left - delta) if state in ["attacking", "channeling", "recovering", "idle"] else 0.0
	_clash_strike_left = maxf(0.0, _clash_strike_left - delta)
	clash_victory_left = maxf(0.0, clash_victory_left - delta)
	shear_tint_left = maxf(0.0, shear_tint_left - delta)
	flame_pounce_left = maxf(0.0, flame_pounce_left - delta)
	bear_paw_heat = maxf(0.0, bear_paw_heat - delta)
	return_kick_plant = maxf(0.0, return_kick_plant - delta) if state == "recovering" else 0.0
	elastic_recoil_left = maxf(0.0, elastic_recoil_left - vd)
	signature_recoil = signature_recoil.move_toward(Vector2.ZERO, delta * 62.0)
	belly_windup = maxf(0.0, belly_windup - delta)
	belly_hit = maxf(0.0, belly_hit - delta)
	aqua_ring_pulse = maxf(0.0, aqua_ring_pulse - delta)
	root_close_left = maxf(0.0, root_close_left - delta)
	shield_hit_left = maxf(0.0, shield_hit_left - delta)
	recovery_cue_left = maxf(0.0, recovery_cue_left - delta)
	hurt_timer = maxf(0.0, hurt_timer - vd)
	flash_timer = maxf(0.0, flash_timer - vd)
	shake_timer = maxf(0.0, shake_timer - vd)
	if enter_hold > 0.0 and state != "entering":
		enter_hold = 0.0   # the snapshot has already left "entering" and the unit can be hit, so show it at once
	if enter_hold > 0.0:
		enter_hold = maxf(0.0, enter_hold - delta)
	else:
		enter_timer = maxf(0.0, enter_timer - delta)
	if windup_t >= 0.0:
		windup_t += delta
		if windup_t > windup_total + 0.08 or (state != "attacking" and windup_t > 0.05):
			windup_t = -1.0
	motion.advance(delta, vd, state, control, SpriteLibrary.dir_vector(dir))
	# Priority: faint, then a brief hurt override, then the state.
	var want := _anim_for_state(state)
	if brace_left > 0.0 and state == "attacking":
		want = "idle"
	if state == "fainted":
		want = "faint"
	elif is_belly_braced() and state in ["attacking", "recovering", "idle"]:
		want = "idle"
	elif hold_attack_pose:
		want = "attack"
	elif hurt_timer > 0.0 and state != "attacking":
		want = "hurt"
	elif _clash_pose_left > 0.0 or _clash_strike_left > 0.0 or clash_victory_left > 0.0 \
			or (motion.recovering() and motion.kind != "signature"):
		want = "attack" # Finish the existing return frames while position keeps updating.
	_set_anim(want)
	var ctrl_rate := 1.0
	if control == "sleep":
		ctrl_rate = 0.0          # asleep: the animation stands still
	elif control == "paralysis":
		ctrl_rate = 0.45
	elif control in ["stun", "freeze"]:
		ctrl_rate = 0.2
	anim_time += vd * anim_rate * ctrl_rate * (WALK_ANIM_RATE * float(motion.profile.walk_rate) if anim_name == "walk" else (IDLE_ANIM_RATE if anim_name == "idle" else 1.0))
	if faint_time >= 0.0:
		faint_time += delta
		if not stay_down and faint_time > _faint_total() + FAINT_HOLD_TIME + FAINT_FADE_TIME:
			alive_view = false
	# The bar follows quickly and the white trail drops later.
	hp_shown = move_toward(hp_shown, hp_ratio, delta * 2.5)
	if hp_lag < hp_shown:
		hp_lag = hp_shown
	elif hurt_timer <= 0.0:
		hp_lag = move_toward(hp_lag, hp_shown, delta * 0.8)


# Duck-typed: fields the core does not provide use defaults.
func _read_v3(u, delta: float) -> void:
	role = str(_g(u, "role", ""))
	is_partner = bool(_g(u, "is_partner", false))
	partner_left = float(_g(u, "partner_time_left", 0.0))
	if is_partner and partner_left > partner_total:
		partner_total = partner_left
	var st = _g(u, "evolution_stage", 1)
	var stage := maxi(1, int(st))
	max_stage = maxi(stage, int(_g(u, "max_evolution_stage", 1)))
	if stage != evolution_stage:
		evolution_stage = stage
		var alt = stage_sprites.get(stage)
		if alt == null and sprite_library != null and stage_sprite_dirs.has(stage):
			var loaded = sprite_library.get_sprite_set(str(stage_sprite_dirs[stage]), placeholder_color)
			if loaded != null and not loaded.is_placeholder:
				alt = loaded
				stage_sprites[stage] = loaded
		sprites = alt if alt != null else base_sprites
	statuses = VfxLibrary.normalize_statuses(_g(u, "statuses", {}), _g(u, "status_stacks", null))
	var srcs = _g(u, "status_sources", {})
	status_sources = srcs if srcs is Dictionary else {}
	signature_cooldown = float(_g(u, "signature_cooldown", 0.0))
	stance = str(_g(u, "stance", ""))
	_read_counters(_g(u, "identity_state", {}))
	var srt: float = float(_g(u, "signature_ready_time", 0.0))
	if signature_charge < 0.999:
		sig_ready_t = 0.0
		_sig_ready_sim = -1.0
	elif not is_equal_approx(srt, _sig_ready_sim):
		_sig_ready_sim = srt
		sig_ready_t = srt
	elif srt > 0.0:
		# Advances between snapshots, but not before the simulation has started counting (srt == 0).
		sig_ready_t += delta


# identity_state.counters is {id: {n, t}} or {id: n}. Only counters above 0 are kept; an increase flashes briefly.
func _read_counters(state: Variant) -> void:
	var out: Array = []
	if state is Dictionary:
		var raw: Variant = (state as Dictionary).get("counters", {})
		if raw is Dictionary:
			var ids: Array = (raw as Dictionary).keys()
			ids.sort()
			for cid in ids:
				var v: Variant = (raw as Dictionary)[cid]
				var n := 0
				if v is Dictionary:
					n = int((v as Dictionary).get("n", 0))
				elif v is int or v is float:
					n = int(v)
				if n > 0:
					out.append({"id": str(cid), "n": n})
	if _counter_total(out) > _counter_total(counters):
		counter_flash = 0.35
	counters = out


static func _counter_total(list: Array) -> int:
	var n := 0
	for e in list:
		n += int((e as Dictionary)["n"])
	return n


func on_knockback(dir_disp: Vector2) -> void:
	squash_t = SQUASH_TIME
	if dir_disp.length_squared() > 0.0001:
		_squash_dir = dir_disp.normalized()


func _read_v5(u, delta: float, first: bool) -> void:
	var r_v = u.get("radius")
	if r_v != null:
		radius = float(r_v)
	var form := str(_g(u, "form_id", creature_id))
	motion.configure(form if form != "" else creature_id, radius, str(_g(u, "type", "")), str(_g(u, "secondary_type", "")))
	var vs_v = u.get("visual_scale")
	var want := 1.0 + STAGE_SCALE_STEP * float(evolution_stage - 1)
	_has_visual_scale = vs_v != null
	if vs_v != null and float(vs_v) > 0.0:
		want = float(vs_v)
	if first:
		visual_scale = want
		scale_shown = want
		_scale_t = -1.0
	elif not is_equal_approx(want, visual_scale):
		_scale_from = scale_shown
		visual_scale = want
		_scale_t = 0.0
	if _scale_t >= 0.0:
		_scale_t += delta
		var k := clampf(_scale_t / SCALE_TRANSITION, 0.0, 1.0)
		var eased := 1.0 - (1.0 - k) * (1.0 - k)
		scale_shown = lerpf(_scale_from, visual_scale, eased) * (1.0 + SCALE_BUMP * sin(k * PI))
		if k >= 1.0:
			_scale_t = -1.0
			scale_shown = visual_scale
	control = ""
	protected = false
	var ailment := ""
	for sid in statuses:
		var dv: Variant = status_defs.get(sid)
		var cat := VfxLibrary.status_category(str(sid), dv as Dictionary if dv is Dictionary else {})
		if VfxLibrary.is_control(cat) and (control == "" or cat == "freeze"):
			control = cat
		elif cat == "protect":
			protected = true
		if cat == "phasing" or (ailment != "phasing" and cat == "poison") or (ailment == "" and cat == "burn"):
			ailment = cat
	ailment_tint = AILMENT_TINTS.get(ailment, Color.WHITE)


func is_scaling() -> bool:
	return _scale_t >= 0.0


# Body centre and head height above the feet, scaled with the body.
func body_height(base: float = 22.0) -> float:
	return base * scale_shown


func _oversize_factor(src) -> float:
	var silhouette: Vector3 = src.arena_silhouette
	var extent: float = maxf(silhouette.x * src.arena_width_scale, silhouette.y)
	# Measure the resting and walking artwork at the target scale, so pose and
	# evolution interpolation cannot make the shrink toggle from frame to frame.
	return OVERSIZE_SCALE if extent * src.arena_draw_scale * SPRITE_SCALE * visual_scale > OVERSIZE_THRESHOLD else 1.0


func head_height() -> float:
	if sprites == null:
		return HEAD_H * maxf(1.0, scale_shown)
	var factor := _oversize_factor(sprites)
	var height: float = sprites.arena_standing_height
	if factor < 1.0:
		height = sprites.arena_silhouette.z
	if height > 0.0:
		return height * sprites.arena_draw_scale * factor * SPRITE_SCALE * scale_shown + 9.0
	return HEAD_H * maxf(1.0, scale_shown)


func status_left(sid: String) -> float:
	var e: Variant = statuses.get(sid)
	return float((e as Dictionary).get("time_left", 0.0)) if e is Dictionary else 0.0


func status_stacks(sid: String) -> int:
	var e: Variant = statuses.get(sid)
	return int((e as Dictionary).get("stacks", 1)) if e is Dictionary else 0


func on_evolved() -> void:
	evolution_cue = EVOLUTION_CUE_TIME


func _on_state_changed(old: String, s: String) -> void:
	if old in ["attacking", "channeling"] and s not in ["attacking", "channeling"]:
		if s == "hurt" or control in ["sleep", "stun", "freeze"]:
			motion.cancel()
		else:
			motion.release()
	if s == "entering":
		enter_timer = ENTER_TIME
		alive_view = true
		faint_time = -1.0
	elif s == "fainted":
		start_faint()
		shield_left = 0.0
	elif old == "fainted":
		faint_time = -1.0
		alive_view = true


# When the body touches the ground during the faint animation.
func faint_landing_time() -> float:
	return clampf(_faint_total() * 0.6, 0.12, 0.45)


func _faint_total() -> float:
	if sprites == null:
		return 0.6
	var a = sprites.get_anim("faint")
	return a.total_time if a != null else 0.6


func start_faint() -> void:
	if faint_time < 0.0:
		motion.cancel()
		faint_time = 0.0
		evolution_cue = 0.0
		_set_anim("faint", true)
		windup_t = -1.0


# ball > 0 hides the unit for that many seconds while the ball flies.
func start_enter(ball: float = 0.0) -> void:
	motion.cancel()
	enter_timer = ENTER_TIME
	enter_hold = maxf(0.0, ball)
	stay_down = false
	knock = Vector2.ZERO
	alive_view = true
	faint_time = -1.0
	evolution_cue = 0.0


func on_attack_started(move_id: String, p_target_id: String, windup: float, kind: String = "melee", direction: Vector2 = Vector2.ZERO) -> void:
	windup_move_id = move_id
	windup_direction = direction
	windup_target_id = p_target_id
	windup_total = maxf(0.05, windup)
	windup_t = 0.0
	motion.start(move_id, kind, windup, direction if direction != Vector2.ZERO else SpriteLibrary.dir_vector(dir))
	_set_anim("attack", true)
	# Stretch the attack animation over the windup plus a short recovery.
	var a = sprites.get_anim("attack") if sprites != null else null
	if a != null and a.total_time > 0.0:
		anim_rate = clampf(a.total_time / (windup_total + 0.15), 0.5, 2.0)


# Ultimates have no frames of their own, so they use the attack animation stretched over the warning.
# Channelled moves hold the last frame until the simulation leaves "channeling".
func on_signature_started(windup: float, move_id: String = "") -> void:
	motion.start(move_id, "signature", windup, SpriteLibrary.dir_vector(dir))
	_set_anim("attack", true)
	var a = sprites.get_anim("attack") if sprites != null else null
	if a != null and a.total_time > 0.0:
		anim_rate = clampf(a.total_time / maxf(0.15, windup), 0.45, 2.0)


func on_attack_released(move_id: String) -> void:
	motion.release(move_id)


func play_return_kick(axis: Vector2) -> void:
	return_kick_plant = 0.0
	motion.start("hoenn_flame_return", "melee", 0.06, axis)
	motion.release("hoenn_flame_return")
	_set_anim("attack", true)


func stretch_elastic(axis: Vector2) -> void:
	_elastic_axis = axis
	elastic_recoil_left = ELASTIC_RECOIL_TIME


func on_attack_interrupted(move_id: String) -> void:
	if move_id.is_empty() or faint_time >= 0.0 or (windup_move_id != move_id and motion.move_id != move_id):
		return
	windup_t = -1.0
	windup_move_id = ""
	belly_windup = 0.0
	motion.cancel()
	_set_anim("hurt", true)


func hold_clash_pose(seconds: float) -> void:
	windup_t = -1.0
	_clash_pose_left = seconds
	_set_anim("attack")


func play_clash_strike(seconds: float) -> void:
	motion.cancel()
	_clash_strike_seconds = seconds
	_clash_strike_left = seconds
	hold_clash_pose(seconds)


func clear_clash_pose() -> void:
	_clash_pose_left = 0.0
	_clash_strike_left = 0.0


func on_clash_won(seconds: float) -> void:
	clear_clash_pose()
	motion.cancel()
	_clash_victory_seconds = seconds
	clash_victory_left = seconds
	_set_anim("attack", true)


func on_clash_lost(seconds: float, direction: Vector2) -> void:
	clear_clash_pose()
	clash_victory_left = 0.0
	hold_attack_pose = false
	on_damaged(true, direction)
	hurt_timer = maxf(hurt_timer, seconds)


func on_damaged(heavy: bool = false, away: Vector2 = Vector2.ZERO, soften_flash: bool = false) -> void:
	# A normal hit during a special hit's flash must not cut it short.
	if not soften_flash or flash_timer <= 0.0 or _soft_hit_flash:
		_soft_hit_flash = soften_flash
		flash_timer = BASIC_FLASH_TIME if soften_flash else FLASH_TIME
	if heavy:
		motion.hit(away)
		hurt_timer = HURT_TIME
		shake_timer = SHAKE_TIME
		if state != "fainted" and state != "attacking":
			_set_anim("hurt", true)
	else:
		motion.graze(away)


# Asks for hit-stop and returns the time actually left after the per-hit and per-chain limits (may be 0).
func hit_stop(duration: float) -> float:
	var want := clampf(duration, 0.0, HIT_STOP_MAX)
	var add := clampf(want - hit_stop_left, 0.0, maxf(0.0, HIT_STOP_CHAIN - _hit_stop_chain))
	hit_stop_left += add
	_hit_stop_chain += add
	return hit_stop_left


# Returns how far the view clock moves this frame: 0 while frozen, the remainder on the frame that unfreezes.
func tick_hit_stop(delta: float) -> float:
	if hit_stop_left > 0.0:
		var used := minf(delta, hit_stop_left)
		hit_stop_left -= used
		_hit_stop_rest = 0.0
		return delta - used
	_hit_stop_rest += delta
	if _hit_stop_rest >= HIT_STOP_RECOVER:
		_hit_stop_chain = 0.0
	return delta


func windup_progress() -> float:
	if windup_t < 0.0:
		return -1.0
	return clampf(windup_t / windup_total, 0.0, 1.0)


func is_drawable() -> bool:
	return alive_view and visible


# May be null.
func current_texture() -> Texture2D:
	var source = appearance_sprites if appearance_sprites != null else sprites
	if source == null:
		return null
	if breath_active or (hold_attack_pose and faint_time < 0.0):
		var attack = source.get_anim("attack")
		if attack != null:
			return attack.get_frame(dir, attack.impact_time(), false)
	var a = source.get_anim(anim_name)
	if a == null:
		return null
	var looping: bool = a.loop
	if anim_name == "attack" and a.name == "attack" and (_clash_pose_left > 0.0 or clash_victory_left > 0.0 or (motion.phase != "" and motion.kind != "signature")):
		return a.get_frame(dir, _attack_frame_time(a), false)
	return a.get_frame(dir, anim_time, looping)


func _attack_frame_time(anim) -> float:
	var hit: float = anim.impact_time()
	if clash_victory_left > 0.0:
		return hit
	if _clash_strike_left > 0.0:
		var beat := 1.0 - _clash_strike_left / _clash_strike_seconds
		if beat < 0.20:
			return lerpf(hit * 0.30, hit, beat / 0.20)
		return lerpf(hit, anim.total_time * 0.97, smoothstep(0.43, 1.0, beat))
	if _clash_pose_left > 0.0:
		return hit
	if motion.phase == "prepare":
		var p: float = motion.progress()
		var rush: float = anim.frame_start(anim.rush_frame) if anim.rush_frame >= 0 else hit * 0.25
		return lerpf(0.0, rush, p / 0.65) if p < 0.65 else lerpf(rush, hit, (p - 0.65) / 0.35)
	if motion.phase == "active":
		return hit
	var p: float = motion.recovery_progress()
	var back: float = anim.frame_start(anim.return_frame) if anim.return_frame >= 0 else lerpf(hit, anim.total_time, 0.5)
	back = maxf(hit, back) # Partial/old metadata must never rewind the attack on release.
	return lerpf(hit, back, p / 0.45) if p < 0.45 else lerpf(back, anim.total_time, (p - 0.45) / 0.55)


func sprite_rect(tex: Texture2D, extra_scale: float = 1.0, sprite_set = null) -> Rect2:
	var src = sprite_set
	if src == null:
		src = appearance_sprites if appearance_sprites != null else sprites
	var foot: Vector2 = src.foot_offset if src != null else Vector2(0, 4)
	var draw_scale := Vector2.ONE * SPRITE_SCALE * extra_scale
	if src != null:
		draw_scale *= Vector2(src.arena_width_scale, 1.0) * float(src.arena_draw_scale) * _oversize_factor(src)
	var size := tex.get_size() * draw_scale
	var center := position - foot * draw_scale - Vector2(0, hop_height)
	return Rect2(center - size * 0.5, size)


func is_belly_braced() -> bool:
	return belly_windup > 0.0 or belly_hit > 0.0 or status_sources.get("protect", {}).get("move_id", "") == "adventure_belly_block"


func posed_rect(tex: Texture2D, extra_scale: float = 1.0) -> Rect2:
	var rect := sprite_rect(tex, extra_scale)
	if faint_time < 0.0:
		rect = motion.apply(rect, position - Vector2(0, hop_height))
		rect.position += signature_recoil
		if body_drop_press > 0.0:
			var shape := rect.size * Vector2(body_drop_press * 0.81, -body_drop_press)
			rect.size += shape
			rect.position -= shape * Vector2(0.5, 1.0)
		if state == "attacking" and motion.phase == "prepare" and windup_move_id == "adventure_flame_pounce" and flame_pounce_left <= 0.0:
			var squeeze := rect.size.y * 0.20 * smoothstep(0.0, 0.75, motion.progress())
			rect.size.y -= squeeze
			rect.position.y += squeeze
		if return_kick_plant > 0.0:
			var turn := sin(PI * (1.0 - return_kick_plant / RETURN_KICK_TURN_TIME))
			var knee := rect.size.y * turn * 0.13
			rect.position.y += knee
			rect.size.y -= knee
			rect.position += SpriteLibrary.dir_vector(dir).orthogonal() * turn * 6.0
		if elastic_recoil_left > 0.0:
			var phase := 1.0 - elastic_recoil_left / ELASTIC_RECOIL_TIME
			var pull := 1.0 - smoothstep(0.10, 0.77, phase)
			var extra := rect.size * Vector2(0.53 * absf(_elastic_axis.x), 0.38 * absf(_elastic_axis.y)) * pull
			rect.size += extra
			rect.position += _elastic_axis * (14.0 * pull) - extra * 0.5
		if _clash_strike_left > 0.0:
			var strike := 1.0 - _clash_strike_left / _clash_strike_seconds
			rect.position += SpriteLibrary.dir_vector(dir) * (4.0 * sin(PI * strike))
		if clash_victory_left > 0.0:
			var phase := 1.0 - clash_victory_left / _clash_victory_seconds
			var lift := sin(PI * phase) * 8.0
			var rise := rect.size.y * 0.08 * sin(PI * phase)
			rect.size.y += rise
			rect.position.y -= rise + lift
		if shield_move_id == "hoenn_compression_coat" and shield_left > 0.0:
			var stance := (1.0 - smoothstep(1.49, 1.8, shield_left)) * smoothstep(0.0, 0.17, shield_left)
			var shrink := rect.size * Vector2(0.12, 0.10) * stance
			rect.size -= shrink
			rect.position += shrink * Vector2(0.5, 1.0)
		if is_belly_braced():
			var phase := 1.0 - belly_hit / BELLY_HIT_TIME
			var squeeze := (1.0 - smoothstep(0.0, 0.45, phase)) - 0.32 * sin(PI * smoothstep(0.32, 0.87, phase))
			var width_before := rect.size.x
			rect.size.x *= 1.12 - 0.24 * squeeze
			rect.position.x += (width_before - rect.size.x) * 0.5
			rect.position -= belly_push * (5.0 * squeeze)
			var height_before := rect.size.y
			rect.size.y *= 0.96 - 0.09 * squeeze
			rect.position.y += height_before - rect.size.y
		if state == "channeling" and motion.phase == "prepare" and windup_move_id.get_slice("@", 0) in ["hydro_cannon", "canon_hydro_cannon"]:
			rect.position.y += 5.0 * smoothstep(0.0, 0.55, motion.progress())
	return rect


# Fades in while entering and out after fainting.
func current_alpha() -> float:
	var a := veil
	if enter_hold > 0.0:
		return 0.0
	if enter_timer > 0.0:
		var p := 1.0 - enter_timer / ENTER_TIME
		a *= p
		if int(enter_timer * 20.0) % 2 == 0:
			a *= 0.45
	if faint_time >= 0.0 and not stay_down:
		var fade_start := _faint_total() + FAINT_HOLD_TIME
		if faint_time > fade_start:
			a *= clampf(1.0 - (faint_time - fade_start) / FAINT_FADE_TIME, 0.0, 1.0)
	return a


func current_scale() -> float:
	var base := scale_shown * action_scale
	if brace_left > 0.0:
		base *= 1.0 + 0.21 * sin(PI * (1.0 - brace_left / 0.58))
	if enter_timer > 0.0:
		var p := 1.0 - enter_timer / ENTER_TIME
		# Slight rebound.
		return base * (0.4 + 0.6 * p + sin(p * PI) * 0.12)
	return base


func shake_offset(now: float) -> Vector2:
	if control == "paralysis" and int(now * 14.0) % 5 == 0:
		return Vector2(sin(now * 120.0) * 2.0, 0.0)   # paralysis: occasional twitch
	if control == "stun":
		return Vector2(sin(now * 9.0) * 2.5, 0.0)       # stun: sways from side to side
	if shake_timer <= 0.0:
		return Vector2.ZERO
	var k := shake_timer / SHAKE_TIME
	return Vector2(sin(now * 75.0) * 3.0 * k, 0.0)


# --- Drawing ---

# Shadow and team ring, flattened by the transform. With a mark of team_view.gd the ring also shows by its shape whose
# creature this is; -1 draws the plain ring.
func draw_ground(ci: CanvasItem, side_color: Color, partner_color: Color = Color("7cf2c2"), mark: int = -1) -> void:
	var a := current_alpha()
	if a <= 0.01:
		return
	var r := radius * 1.05
	ci.draw_set_transform(position, 0.0, Vector2(1.0, 0.42))
	ci.draw_circle(Vector2.ZERO, r * motion.shadow_scale * clampf(1.0 - hop_height / 250.0, 0.72, 1.0), Color(0, 0, 0, 0.32 * a))
	if faint_time < 0.0:
		if is_partner:
			# Partners get a glow and rotating dashed rings, unlike the solid ring of an active unit.
			ci.draw_circle(Vector2.ZERO, r + 8.0, Color(partner_color, 0.16 * a))
			var segs := 10
			var spin := fmod(float(Time.get_ticks_msec()) * 0.0012, TAU)
			for k in segs:
				var a0 := spin + TAU * float(k) / float(segs)
				ci.draw_arc(Vector2.ZERO, r + 3.0, a0, a0 + TAU / float(segs) * 0.55, 6, Color(partner_color, 0.95 * a), 3.5, true)
			ci.draw_arc(Vector2.ZERO, r + 8.0, 0.0, TAU, 32, Color(side_color, 0.45 * a), 2.0, true)
		elif mark >= 0:
			_draw_owner_ring(ci, r + 4.0, side_color, mark, a)
		else:
			ci.draw_arc(Vector2.ZERO, r + 2.0, 0.0, TAU, 32, Color(side_color, 0.9 * a), 3.0, true)
			ci.draw_arc(Vector2.ZERO, r + 5.0, 0.0, TAU, 32, Color(side_color, 0.28 * a), 2.0, true)
		if max_stage > 1 and evolution_stage >= max_stage:
			# Final stage: a permanent thin gold ring.
			ci.draw_arc(Vector2.ZERO, r + 11.0, 0.0, TAU, 40, Color(GOLD, 0.55 * a), 2.0, true)
		if evolution_cue > 0.0:
			var fade := evolution_cue / EVOLUTION_CUE_TIME
			ci.draw_arc(Vector2.ZERO, r + lerpf(14.0, 6.0, fade), 0.0, TAU, 32, Color(GOLD, 0.55 * fade * a), 2.0, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


# A player's creature stands in a solid ring with the player's mark in front of it, an opponent in a broken ring with
# spikes pointing outwards.
func _draw_owner_ring(ci: CanvasItem, r: float, color: Color, mark: int, a: float) -> void:
	var dark := Color(0.03, 0.05, 0.07, 0.6 * a)
	if mark == TeamView.MARK_ENEMY:
		for k in 4:
			var mid := PI * 0.25 + PI * 0.5 * float(k)
			ci.draw_arc(Vector2.ZERO, r, mid - 0.6, mid + 0.6, 10, dark, 7.0, true)
			ci.draw_arc(Vector2.ZERO, r, mid - 0.6, mid + 0.6, 10, Color(color, 0.95 * a), 4.0, true)
			var out := Vector2.RIGHT.rotated(mid)
			var side := out.orthogonal() * 7.0
			ci.draw_line(out * r - side, out * (r + 13.0), Color(color, 0.95 * a), 4.0, true)
			ci.draw_line(out * r + side, out * (r + 13.0), Color(color, 0.95 * a), 4.0, true)
		return
	ci.draw_circle(Vector2.ZERO, r, Color(color, 0.16 * a))
	ci.draw_arc(Vector2.ZERO, r, 0.0, TAU, 36, dark, 8.0, true)
	ci.draw_arc(Vector2.ZERO, r, 0.0, TAU, 36, Color(color, a), 5.0, true)


func draw_sprite(ci: CanvasItem, now: float) -> void:
	var tex := current_texture()
	var a := current_alpha()
	if tex == null or a <= 0.01:
		return
	var r := _squashed(posed_rect(tex, current_scale()))
	r.position += shake_offset(now)
	var mod := Color(ailment_tint, a * ailment_tint.a)
	match control:
		"paralysis":
			mod = Color(1.11, 1.07, 0.68, mod.a)
		"sleep":
			mod = Color(0.62, 0.66, 0.9, mod.a)
		"stun":
			mod = Color(1.1, 0.95, 0.75, mod.a)
		"freeze":
			mod = Color(0.65, 0.9, 1.22, mod.a)
	if faint_time >= 0.0:
		# Darken and fade as the unit falls, and stay grey until it disappears.
		var dim := clampf(faint_time / (_faint_total() + FAINT_HOLD_TIME * 0.5), 0.0, 1.0)
		mod = Color(Color.WHITE.lerp(FAINT_DIM, dim * (2.0 - dim)), a)
	if (flash_timer > 0.0 and not _soft_hit_flash) or enter_timer > ENTER_TIME * 0.5:
		# The compatibility renderer clamps modulation above 1, which turns the sprite almost white.
		mod = Color(4.0, 4.0, 4.0, a)
	elif radiance > 0.0 and faint_time < 0.0:
		var light := 1.0 + 3.0 * radiance
		mod = Color(light, light, light, a)
	elif flash_timer > 0.0:
		var brightness := 1.0 + 0.3 * flash_timer / BASIC_FLASH_TIME
		mod *= Color(brightness, brightness, brightness, 1.0)
	elif evolution_cue > 0.0 and faint_time < 0.0:
		mod *= Color(1.12, 1.06, 1.0).lerp(Color.WHITE, 1.0 - evolution_cue / EVOLUTION_CUE_TIME)
	elif shear_tint_left > 0.0 and faint_time < 0.0:
		mod *= Color.WHITE.lerp(Color(0.56, 1.30, 1.54), clampf(shear_tint_left / 0.22, 0.0, 1.0))
	ci.draw_texture_rect(tex, r, false, mod)


# Knockback: stretch along the push and flatten with the feet fixed, then rebound.
func _squashed(r: Rect2) -> Rect2:
	if squash_t <= 0.0:
		return r
	var k := squash_t / SQUASH_TIME
	var sx := 1.0 + 0.22 * k * absf(_squash_dir.x) + 0.08 * k
	var sy := 1.0 - 0.18 * k
	var foot := Vector2(r.get_center().x, r.end.y)
	r = Rect2(foot.x - r.size.x * sx * 0.5, foot.y - r.size.y * sy, r.size.x * sx, r.size.y * sy)
	r.position += _squash_dir * 3.0 * k
	return r


func draw_hp_bar(ci: CanvasItem, side_color: Color, partner_color: Color = Color("7cf2c2"), bounds: Rect2 = Rect2()) -> void:
	if faint_time >= 0.0 or enter_hold > 0.0 or enter_timer > ENTER_TIME * 0.6:
		last_pips = []
		return
	var a := current_alpha()
	var top := position.y - head_height()
	var x := position.x
	if bounds.has_area():
		var half_width := HP_BAR_W * 0.5
		x = clampf(x, bounds.position.x + half_width + 4.0, bounds.end.x - half_width - (24.0 if is_partner else 4.0))
		top = clampf(top, bounds.position.y + 9.0, bounds.end.y - HP_BAR_H - 6.0)
	var bar := Rect2(x - HP_BAR_W * 0.5, top, HP_BAR_W, HP_BAR_H)
	ci.draw_rect(bar.grow(2.0), Color(0.04, 0.07, 0.09, 0.85 * a))
	ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_lag, bar.size.y)), Color(1, 0.95, 0.85, 0.85 * a))
	var fill_color := Color("8fd3ff") if shield_left > 0.0 else hp_color(hp_shown)
	ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp_shown, bar.size.y)), Color(fill_color, a))
	if shield_left > 0.0:
		ci.draw_rect(bar.grow(1.0), Color("b9edff", 0.9 * a), false, 1.0)
	# Team colour mark.
	ci.draw_rect(Rect2(bar.position + Vector2(-2.0, -5.0), Vector2(10.0, 3.0)), Color(partner_color if is_partner else side_color, a))
	if is_partner:
		_draw_partner_badge(ci, Vector2(bar.end.x + 11.0, top + HP_BAR_H * 0.5), partner_color, a)
	last_pips = draw_counter_pips(ci, Vector2(x, bar.end.y + 6.5), a)


# One row of diamonds per trait counter, at most COUNTER_PIPS_MAX; a white edge on the last one means there are more.
# Returns what was drawn: [{id, n, shown}].
func draw_counter_pips(ci: CanvasItem, center: Vector2, a: float) -> Array:
	var drawn: Array = []
	if counters.is_empty():
		return drawn
	var r := 2.6
	var step := 7.0
	var y := center.y
	var flash := counter_flash / 0.35 if counter_flash > 0.0 else 0.0
	for e in counters.slice(0, 2):
		var n: int = int((e as Dictionary)["n"])
		var shown: int = mini(n, COUNTER_PIPS_MAX)
		var col := counter_color(str((e as Dictionary)["id"]))
		var x0 := center.x - step * float(shown - 1) * 0.5
		var plate := Rect2(x0 - r - 2.5, y - r - 2.0, step * float(shown - 1) + r * 2.0 + 5.0, r * 2.0 + 4.0)
		ci.draw_rect(plate, Color(0.04, 0.07, 0.09, 0.8 * a))
		for i in shown:
			var c := Vector2(x0 + step * float(i), y)
			var rr := r * (1.0 + 0.35 * flash)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -rr * 1.2), c + Vector2(rr, 0), c + Vector2(0, rr * 1.2), c + Vector2(-rr, 0)]), Color(col.lerp(Color.WHITE, 0.5 * flash), a))
			if i == shown - 1 and n > COUNTER_PIPS_MAX:
				ci.draw_arc(c, rr + 1.6, 0.0, TAU, 10, Color(1, 1, 1, a), 1.0, true)
		drawn.append({"id": str((e as Dictionary)["id"]), "n": n, "shown": shown})
		y += r * 2.0 + 5.0
	return drawn


# Stable per counter id, so a counter has the same colour on every unit.
static func counter_color(counter_id: String) -> Color:
	const PALETTE: Array[Color] = [Color("ffd23f"), Color("7fe7ff"), Color("ff7ab8"), Color("9dff7a"), Color("c9a2ff")]
	return PALETTE[absi(counter_id.hash()) % PALETTE.size()]


# Two dots for "a pair"; the outer ring shows the time left.
func _draw_partner_badge(ci: CanvasItem, c: Vector2, col: Color, a: float) -> void:
	var r := 7.0
	ci.draw_circle(c, r + 4.0, Color(0.04, 0.07, 0.09, 0.85 * a))
	var frac := clampf(partner_left / maxf(0.1, partner_total), 0.0, 1.0)
	ci.draw_arc(c, r + 2.5, -PI * 0.5, -PI * 0.5 + TAU * frac, 24, Color(col, a), 3.0, false)
	var dia := PackedVector2Array([c + Vector2(0, -r * 0.8), c + Vector2(r * 0.8, 0), c + Vector2(0, r * 0.8), c + Vector2(-r * 0.8, 0)])
	ci.draw_colored_polygon(dia, Color(col, a))
	ci.draw_circle(c + Vector2(-2.2, 0), 1.6, Color(0.04, 0.07, 0.09, a))
	ci.draw_circle(c + Vector2(2.2, 0), 1.6, Color(0.04, 0.07, 0.09, a))


# Display-space anchor above the stage stars. arena_view lays out the icons there in screen space.
func status_row_anchor() -> Vector2:
	return Vector2(position.x, position.y - head_height() - (26.0 if max_stage > 1 else 13.0))


# Blinks during the last second. cat may also be an older status id.
static func draw_status_icon(ci: CanvasItem, c: Vector2, cat: String, r: float, a: float, left: float = 9.0) -> void:
	if not CATEGORY_COLORS.has(cat):
		cat = VfxLibrary.status_category(cat)
	var col: Color = CATEGORY_COLORS.get(cat, CATEGORY_COLORS["other"])
	if left < 1.0 and int(float(Time.get_ticks_msec()) / 120.0) % 2 == 0:
		a *= 0.45
	ci.draw_circle(c, r + 1.5, Color(0.04, 0.07, 0.09, 0.85 * a))
	ci.draw_circle(c, r, Color(col, a))
	var w := Color(1, 1, 1, a)
	var ink := Color(0.1, 0.08, 0.02, a)
	var lw := maxf(1.2, r * 0.28)
	match cat:
		"attack_up":
			GlyphShapes.draw_glyph(ci, "sword", c, r * 0.72, w)
		"defense_up", "guard":
			var sh := PackedVector2Array([c + Vector2(-r * 0.5, -r * 0.5), c + Vector2(r * 0.5, -r * 0.5), c + Vector2(r * 0.5, 0.0), c + Vector2(0, r * 0.6), c + Vector2(-r * 0.5, 0.0), c + Vector2(-r * 0.5, -r * 0.5)])
			ci.draw_polyline(sh, w, lw)
		"speed_up", "speed_down":
			ci.draw_arc(c, r * 0.48, -PI, PI, 12, w, lw, true)
			ci.draw_line(c, c + Vector2(r * 0.26, -r * 0.23), w, lw, true)
		"crit_up":
			GlyphShapes.draw_glyph(ci, "crit", c, r * 0.72, ink)
		"attack_down", "defense_down", "action_down":
			ci.draw_line(c - Vector2(r * 0.48, 0), c + Vector2(r * 0.48, 0), w, lw, true)
		"paralysis":
			GlyphShapes.draw_glyph(ci, "bolt", c, r * 0.65, ink)
		"sleep":
			GlyphShapes.draw_glyph(ci, "zzz", c, r * 0.6, w)
		"stun":
			GlyphShapes.draw_starburst(ci, c, r * 0.7, 5, ink, 0.45)
		"freeze":
			for i in 3:
				var axis := Vector2.RIGHT.rotated(float(i) * PI / 3.0) * r * 0.65
				ci.draw_line(c - axis, c + axis, ink, lw, true)
		"rooted":
			ci.draw_arc(c, r * 0.52, 0.0, TAU, 12, w, lw, true)
			ci.draw_line(c + Vector2(-r * 0.7, r * 0.5), c + Vector2(r * 0.7, -r * 0.5), ink, lw)
		"protect":
			GlyphShapes.draw_lattice_shape(ci, c, r * 0.6, Color(0.05, 0.2, 0.3, a), maxf(1.0, lw * 0.7))
		"phasing":
			ci.draw_arc(c, r * 0.55, 0.3, 2.7, 8, ink, lw, true)
			ci.draw_arc(c, r * 0.55, 3.4, 5.8, 8, ink, lw, true)
		"heal_block":
			ci.draw_line(c - Vector2(r * 0.5, 0), c + Vector2(r * 0.5, 0), w, lw)
			ci.draw_line(c - Vector2(0, r * 0.5), c + Vector2(0, r * 0.5), w, lw)
			ci.draw_line(c + Vector2(-r * 0.7, r * 0.7), c + Vector2(r * 0.7, -r * 0.7), ink, lw)
		"heal":
			ci.draw_line(c + Vector2(-r * 0.55, 0), c + Vector2(r * 0.55, 0), w, lw * 1.2)
			ci.draw_line(c + Vector2(0, -r * 0.55), c + Vector2(0, r * 0.55), w, lw * 1.2)
		"burn":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.7), c + Vector2(r * 0.45, r * 0.15), c + Vector2(0, r * 0.6), c + Vector2(-r * 0.45, r * 0.15)]), w)
		"poison":
			ci.draw_circle(c + Vector2(-r * 0.25, r * 0.12), r * 0.23, w)
			ci.draw_circle(c + Vector2(r * 0.24, -r * 0.28), r * 0.16, w)
		"mark":
			ci.draw_arc(c, r * 0.5, 0.0, TAU, 12, w, lw, true)
			ci.draw_line(c + Vector2(-r * 0.8, 0), c + Vector2(-r * 0.25, 0), w, lw)
			ci.draw_line(c + Vector2(r * 0.25, 0), c + Vector2(r * 0.8, 0), w, lw)
		"taunt":
			ci.draw_line(c + Vector2(0, -r * 0.6), c + Vector2(0, r * 0.15), ink, lw * 1.2)
			ci.draw_circle(c + Vector2(0, r * 0.45), lw * 0.6, ink)
		_:
			ci.draw_circle(c, r * 0.3, w)


# Role shapes and colours live in role_badge.gd.
static func draw_role_badge(ci: CanvasItem, c: Vector2, p_role: String, r: float, a: float) -> void:
	RoleBadge.draw(ci, c, p_role, r, a)


# Solid stars for reached stages, hollow ones for the rest.
static func draw_stage_stars(ci: CanvasItem, center: Vector2, stage: int, p_max: int, r: float, a: float) -> void:
	var n := maxi(1, p_max)
	var step := r * 2.4
	var x0 := center.x - step * float(n - 1) * 0.5
	for i in n:
		var c := Vector2(x0 + step * float(i), center.y)
		var pts := PackedVector2Array()
		for k in 10:
			var ang := -PI * 0.5 + PI * float(k) / 5.0
			var rad := r if k % 2 == 0 else r * 0.45
			pts.append(c + Vector2(cos(ang), sin(ang)) * rad)
		if i < stage:
			ci.draw_colored_polygon(pts, Color(GOLD, a))
			pts.append(pts[0])
			ci.draw_polyline(pts, Color(0.25, 0.15, 0.0, a), 1.0, true)
		else:
			pts.append(pts[0])
			ci.draw_polyline(pts, Color(0.75, 0.75, 0.75, 0.7 * a), 1.2, true)


static func hp_color(r: float) -> Color:
	if r > 0.5:
		return Color("60df85")
	if r > 0.22:
		return Color("f4cb61")
	return Color("f0584d")
