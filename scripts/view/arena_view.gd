extends Node2D

# Battlefield view: reads the battle state every frame to draw terrain, units, barrels, projectiles and warnings,
# and turns battle events into one-shot feedback. It never changes the simulation.
#
# Coordinates
#   World    simulation space: origin at the top left, the player side at the bottom.
#   Display  space inside the World node. Equal to world space, or arena_size - world when the viewer's team is B,
#            so the viewer's team is always at the bottom. Only positions and facings are flipped, never the node,
#            because sprites, HP bars and text must stay upright.
#   Screen   local space of this node, shared with the HUD: view_origin + display * view_scale (before camera and shake).
#
# Node order, back to front (created before setup)
#   World          display-to-screen transform, camera and shake
#     Terrain, GroundFx, GroundAssets
#     Units        warnings, aim preview, shadows, barrels, sprites, shields, statuses, projectiles, HP bars
#     Effects      vector effects
#     PixelEffects nearest-filtered sprite effects
#   Overlay        screen-space text: damage numbers, move names, countdowns, aim labels
#   Flash          brief flash limited to the arena rectangle

const AttackPatterns := preload("res://scripts/battle/attack_patterns.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const TerrainRenderer := preload("res://scripts/view/terrain_renderer.gd")
const GroundFx := preload("res://scripts/view/ground_fx.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const IdentityFx := preload("res://scripts/view/identity_fx.gd")
const GymView := preload("res://scripts/view/gym_view.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const UnitSilhouette := preload("res://scripts/view/unit_silhouette.gdshader")
const SILHOUETTE_TINT := 12.0  # Red channel value that makes the unit shader draw a solid silhouette.

signal sfx_cue(ev: Dictionary)

const MARGIN_COLOR := Color("0d151c")
const ALLY_COLOR := TeamView.SELF          # the viewer
const MATE_COLOR := TeamView.MATE          # 2v2 teammate
const ENEMY_COLOR := TeamView.ENEMY        # enemy team
const ALLY_TELEGRAPH := Color("4fc3f7")
const ALLY_TELEGRAPH_EDGE := Color("e8fbff")
const ENEMY_TELEGRAPH := Color("ff1e3c")
const ENEMY_TELEGRAPH_EDGE := Color("ffd23f")
const INVALID_COLOR := Color("ff3b30")
const AIM_COLOR := Color("ffe14d")
const SHIELD_COLOR := Color("8fe3ff")
const PARTNER_ALLY := TeamView.PARTNER_TEAM     # outline and badge of allied partners
const PARTNER_ENEMY := TeamView.PARTNER_ENEMY   # enemy partners
const HEAL_COLOR := Color("7dff9a")
const ALLY_DAMAGE_COLOR := Color("79e6ff")
const ENEMY_DAMAGE_COLOR := Color("ff756b")
const NEUTRAL_DAMAGE_COLOR := Color("d7dfe5")
const GOLD := Color("f4cb61")
const WOOD := Color("a8743f")
const BARREL_WARN := Color("ffd23f")
const BARREL_DROP_TIME := 0.28      # landing animation length
const BARREL_FLASH_TIME := 0.14
# Horizontal strip made by tools/vfx/gen_barrel_sprite.py: intact, cracked, badly cracked, white hit silhouette.
const BARREL_SPRITE := preload("res://assets/props/barrel.png")
const BARREL_SPRITE_SIZE := Vector2(19, 25)   # one frame in pixels, outline included
const BARREL_SPRITE_CELL := 21.0              # includes a 1 px transparent border so nearest sampling never bleeds between cells
const BARREL_SPRITE_WAIST := 17.0             # widest row of the barrel, in pixels
const BARREL_FRAME_FLASH := 3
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
# Circle drawn under the caster when the terrain changes (layered atlas).
const TERRAIN_CIRCLES := {
	"grass": "circle_toxic", "water": "circle_ice", "electric": "circle_holy",
	"ice": "circle_ice", "lava": "circle_fire", "sand": "circle_holy",
}
const BASIC_ATTACK_KINDS := ["melee", "dash", "projectile", "volley"]
const SKARMORY_ARMOR_MOVES := ["johto_skarmory_steel_wing", "johto_skarmory_body_press", "adventure_feather_barricade"]
const MOVE_IMPACT_ACCENTS := {
	"adventure_binding_vine": ["roots_close", 33.0, 0.46],
	"slash@charizard": ["edge_glint", 32.0, 0.34],
	"canon_aqua_tail@blastoise": ["water_shear", 33.0, 0.46],
	"canon_aqua_tail@gyarados": ["water_shear", 37.0, 0.46],
	"canon_quick_attack@raichu": ["zigzag", 32.0, 0.40],
	"adventure_wandering_ember": ["fox_sparks", 29.0, 0.45],
	"canon_echoed_voice@wigglytuff": ["sound_rings", 33.0, 0.48],
	"canon_pay_day@persian": ["coin_scatter", 36.0, 0.48],
	"adventure_coin_rattle": ["coin_scatter", 25.0, 0.39],
	"canon_aqua_jet@golduck": ["water_shear", 29.0, 0.42],
	"adventure_stream_wedge": ["water_shear", 36.0, 0.48],
	"canon_extreme_speed@arcanine": ["zigzag", 37.0, 0.40],
	"canon_poison_jab@gengar": ["venom_fangs", 36.0, 0.50],
	"curated_lapras_ice_beam": ["ice_fan", 33.0, 0.56],
	"adventure_water_ribbon": ["water_shear", 39.0, 0.46],
	"canon_body_slam@snorlax": ["ground_split", 43.0, 0.53],
	"canon_dragon_claw@dragonite": ["three_claws", 45.0, 0.48],
	"adventure_gravity_crush": ["gravity_lock", 45.0, 0.56],
	"canon_psyshock": ["psychic_shards", 27.0, 0.43],
	"johto_meganium_petal_blizzard": ["petal_scatter", 37.0, 0.50],
	"johto_cyndaquil_swift": ["star_fall", 38.0, 0.47],
	"adventure_cinder_fan": ["fox_sparks", 32.0, 0.46],
	"adventure_tail_rake": ["water_shear", 43.0, 0.49],
	"johto_furret_knock_off": ["ground_split", 31.0, 0.46],
	"johto_furret_u_turn": ["zigzag", 29.0, 0.32],
	"johto_crobat_poison_fang": ["venom_fangs", 40.0, 0.48],
	"adventure_echo_probe": ["sound_rings", 30.0, 0.44],
	"adventure_chime_shell": ["sound_rings", 38.0, 0.53],
	"adventure_static_loop": ["electric_snap", 31.0, 0.45],
	"johto_quagsire_muddy_water": ["mud_fan", 35.0, 0.52],
	"adventure_sticky_bank": ["mud_fan", 42.0, 0.55],
	"johto_espeon_dazzling_gleam": ["star_fall", 41.0, 0.52],
	"adventure_sunspot": ["star_fall", 43.0, 0.55],
	"johto_umbreon_foul_play": ["night_edge", 42.0, 0.46],
	"johto_scizor_bullet_punch": ["metal_edge", 31.0, 0.37],
	"adventure_steel_reply": ["edge_glint", 37.0, 0.34],
	"adventure_shale_shrapnel": ["ground_split", 47.0, 0.54],
	"adventure_wind_break": ["wind_edge", 46.0, 0.52],
	"johto_ho_oh_air_cutter": ["wind_edge", 37.0, 0.44],
	"adventure_sunfeather": ["star_fall", 39.0, 0.48],
	"adventure_time_seed": ["clock_steps", 42.0, 0.60],
}
const MOVE_STATUS_ACCENTS := {
	"canon_nasty_plot": ["gravity_lock", 33.0, 0.65],
	"canon_sing@wigglytuff": ["sound_rings", 45.0, 0.70],
	"canon_howl@arcanine": ["sound_rings", 58.0, 0.66],
	"adventure_warning_bark": ["sound_rings", 39.0, 0.52],
	"canon_thunder_wave@magneton": ["electric_snap", 36.0, 0.57],
	"canon_hypnosis@gengar": ["gravity_lock", 44.0, 0.68],
	"canon_calm_mind": ["psychic_shards", 36.0, 0.62],
	"adventure_aroma_sweep": ["petal_scatter", 39.0, 0.59],
	"johto_quagsire_amnesia": ["water_shear", 33.0, 0.61],
}
const ULTIMATE_PULSE_ACCENTS := {
	"canon_overheat": ["fox_sparks", 76.0, 0.67],
	"canon_power_gem": ["psychic_shards", 79.0, 0.60],
	"canon_sludge_wave": ["mud_fan", 79.0, 0.64],
	"johto_furret_hyper_voice": ["sound_rings", 76.0, 0.62],
	"johto_quagsire_earth_power": ["ground_split", 64.0, 0.53],
	"johto_tyranitar_stone_edge": ["ground_split", 73.0, 0.54],
	"johto_ho_oh_sacred_fire": ["fox_sparks", 82.0, 0.71],
}
const BASIC_FX_INTERVAL := 0.075
const BASIC_HIT_FX_LIFE := 0.22
const HEAVY_HIT_HP_RATIO := 0.18  # share of max HP one hit must take (or be critical) to play the hurt animation
const BODY_HEIGHT := 22.0           # body centre above the feet; anchors effects and numbers
const TEXT_LIFE := 0.95
const TEXT_RISE := 46.0             # rise distance in base pixels
const MAX_TEXTS := 24
const PERIODIC_FEEDBACK_INTERVAL := 0.7
const GHOST_LIFE := 0.4
const SPEED_TRAIL_LIFE := 0.20
const SPEED_TRAIL_MIN := 175.0
const SPEED_TRAIL_DISPLAY_MIN := 75.0
const SPEED_TRAIL_SAMPLE := 0.055
const SPEED_TRAIL_MAX := 18
const PROJECTILE_PATH_POINTS := 6
const PROJECTILE_PATH_MAX_STEP := 48.0
const RECALL_LIFE := 0.42           # recalled unit: red silhouette pulled back into the ball
const RECALL_RED := Color("ff4136")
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
const FLASH_ALPHA := 0.5
# Persistent status sprites around the body: [offset from body centre, edge length, opacity], both scaled by body size.
# The art fills about half of each 64 px cell, so these sizes stay clear of the face and the HP bar 64 px above the feet.
const STATUS_SPRITE_SLOTS := {
	"status_stun": [Vector2(0, -27), 40.0, 0.9],      # stars over the head
	"status_sleep": [Vector2(20, -26), 34.0, 0.85],   # top right
	"status_burn": [Vector2(15, 6), 32.0, 0.85],      # flame at the right hip
	"status_poison": [Vector2(17, -8), 32.0, 0.8],    # bubbles on the right
}
const STATUS_SPRITE_ONESHOT := 60.0     # edge length of the one-shot sprite shown when a status lands
const BIG_TEXT_LIFE := 1.0
const CROWDED_DENSITY := 0.4        # 2v2 or five or more units on screen: low-effect outlines and fewer simultaneous effects
const LABEL_GAP := 4.0              # minimum gap between labels, in screen pixels
const LOW_DENSITY := 0.45           # at or below this density only the key outlines in profile.low are drawn
const CRIT_COLOR := Color("ffb22e")
const PROTECT_COLOR := Color("a8ffe0")
const STATUS_ROW_MAX := 4           # icons per status row; the rest become +n
const MUTED_TEXT := Color("c4ced5")
const HIT_STOP_MIN := 0.05          # seconds; the upper limit is UnitView.HIT_STOP_MAX
const DUST_COLOR := Color("f3ead8")  # vector dust puffs; the atlas dust is almost invisible on brown ground once flattened
const DUST_INTERVAL := 0.35         # minimum time between dust puffs in the same cell; shares a throttle table with ground marks
# Ultimate pattern -> effect family. Patterns not listed here use "blast".
const ULT_FAMILY := {
	"slam": "slam", "quake": "slam", "spikes": "slam",
	"laser": "beam", "channel": "beam",
	"storm": "storm", "aura": "storm",
	"healing": "heal", "counter": "guard",
}
# Family -> [shake on resolve, shake per pulse], times SHAKE_AMP. Healing and guarding flash without shaking.
const ULT_SHAKE := {"slam": [1.3, 0.7], "blast": [1.0, 0.45], "beam": [0.8, 0.3], "storm": [0.6, 0.25], "heal": [0.0, 0.0], "guard": [0.0, 0.0]}
const ULT_SHAKE_MAX := 1.3          # pulses take the larger strength instead of adding up
const ULT_SHAKE_REST := 0.12        # quiet time after a shake ends, so pulses do not blur together
const ULT_FLASH_REST := 0.3         # same rule for white flashes
const ULT_HIT_STOP := 0.07          # still subject to the per-hit and per-chain limits in UnitView
const ULT_WHITE_FLASH := Color("fffaf0")
const ULT_HEAL_FLASH := Color("ffe9a3")
const ULT_GUARD_FLASH := Color("c4ecff")
const SLOWMO_LIFE := 0.55           # real seconds of slow motion after the final blow
const SLOWMO_SCALE := 0.35          # starting time scale, easing back to 1
const VICTORY_GOLD := Color("ffd76a")
const END_DIM := Color(0.04, 0.06, 0.09, 0.38)   # the arena fades to this colour after a defeat

var sim = null
var quiet_combat_text := false
var sprites = null                  # SpriteLibrary
var field_rect := Rect2(0, 166, 720, 868)
var arena_size := Vector2(480, 576)
var tile_size := 32.0
var view_scale := 1.0
var view_origin := Vector2.ZERO
var viewer_side := "player"
var remote_mode := false

var _flip := false
var _cfg: Dictionary = {}
var _moves: Dictionary = {}
var _creatures: Dictionary = {}
var _effect_prewarm_queue: Array[String] = []
var _effect_prewarm_seen: Dictionary = {}
var _sprite_prewarm_queue: Array = []
var _auto_window := 4.0            # cards.signature.manual_priority_window
var _partner_duration := 8.0
var _barrel_radius := 16.0
# id -> {pos (world), state, time_left, sim_tl, warn, hp, max_hp, shown_hp, flash, land_t, wobble, seen}
var _barrels: Dictionary = {}
var _partner_fx_at: Dictionary = {}   # unit_id -> _time; partner_summoned and unit_spawned may both arrive for one entrance
var _end_beat: Dictionary = {}        # battle_ended sequence: {outcome: victory / defeat / draw, t: real seconds, winners: [unit_id], ko}
var _slowmo_t := 0.0                  # real seconds of slow motion left
var _time := 0.0
var _sprite_trim_at := 0.0
var _world: Node2D
var _terrain: Node2D
var _ground: Node2D
var _units_layer: Node2D
var _fx: Node2D
var _pfx: Node2D
var _ground_assets: Node2D
var _ground_asset_times: Dictionary = {}
var _basic_fx_times: Dictionary = {}
var _overlay: Node2D
var _flash_node: Node2D
var _views: Dictionary = {}         # unit_id -> UnitView
var _order: Array = []              # draw order, reused between frames
var _ghosts: Array[Dictionary] = []
var _speed_trails: Array[Dictionary] = []
var _wind_wall_dents: Dictionary = {}
var _last_speed_trail: Dictionary = {}
var _texts: Array[Dictionary] = []
var _cue_pending: Array[Dictionary] = []   # delayed sound cues in insertion order: {at (_time), ev}
var _last_periodic_feedback: Dictionary = {} # legacy tick feedback gate
var _periodic_totals: Dictionary = {} # unit/type/source relation -> one bounded display window
var _cone := PackedVector2Array()
var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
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
var _status_drawn: Dictionary = {}  # reused by _draw_status_fx to avoid allocating a dictionary per unit per frame
var _status_rows: Array = []        # rows drawn in the last frame: [{unit_id, items: [{id, category, stacks, seconds, rect}]}]
var _vfx_log: Array = []            # recent effect phases: [{profile, phase, count}]
var _gym = null                     # arena art for gym leader battles
var _identity = null                # trait effects: triggers, zones, knockback, blink
var _counter_pips: Array = []       # trait counters drawn in the last frame: [{unit_id, pips: [{id, n, shown}]}]


func _init() -> void:
	_ensure_nodes()


func _ready() -> void:
	_ensure_nodes()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


# Text is resolved while drawing, so a language change only needs a redraw.
func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)


func _on_locale_changed(_code: String) -> void:
	_queue_all()


func _ensure_nodes() -> void:
	if _identity == null:
		_identity = IdentityFx.new(self, TYPE_COLORS)
		_gym = GymView.new(self)
	if _world != null:
		return
	_world = Node2D.new()
	_world.name = "World"
	add_child(_world)
	_terrain = TerrainRenderer.new()
	_terrain.name = "Terrain"
	_world.add_child(_terrain)
	_ground = GroundFx.new()
	_ground.name = "GroundFx"
	_world.add_child(_ground)
	_ground_assets = EffectLayer.new()
	_ground_assets.name = "GroundAssets"
	_ground_assets.pixel = true
	_world.add_child(_ground_assets)
	_units_layer = Node2D.new()
	_units_layer.name = "Units"
	_units_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# The unit shader keeps only the texture alpha where modulate red is at least 8; other drawing is unchanged.
	var sil := ShaderMaterial.new()
	sil.shader = UnitSilhouette
	_units_layer.material = sil
	_units_layer.draw.connect(_draw_units)
	_world.add_child(_units_layer)
	_fx = EffectLayer.new()
	_fx.name = "Effects"
	_world.add_child(_fx)
	_pfx = EffectLayer.new()
	_pfx.name = "PixelEffects"
	_pfx.pixel = true
	_world.add_child(_pfx)
	_overlay = Node2D.new()
	_overlay.name = "Overlay"
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_flash_node = Node2D.new()
	_flash_node.name = "Flash"
	_flash_node.draw.connect(_draw_flash)
	add_child(_flash_node)
	_cone.resize(14)


# --- Public API ---

func setup(p_sim, p_sprites) -> void:
	_ensure_nodes()
	sim = p_sim
	sprites = p_sprites if p_sprites != null else SpriteLibrary.new()
	_cfg = _config_dict()
	_wind_wall_dents.clear()
	_moves = _cfg.get("moves", {})
	_creatures = _cfg.get("creatures", {})
	var arena: Dictionary = _cfg.get("arena", {})
	var size_arr: Array = arena.get("size", [480, 576])
	if size_arr.size() >= 2:
		arena_size = Vector2(float(size_arr[0]), float(size_arr[1]))
	tile_size = float(arena.get("tile", 32))
	var cards: Dictionary = _cfg.get("cards", {})
	_auto_window = float((cards.get("signature", {}) as Dictionary).get("manual_priority_window", 4.0))
	_barrel_radius = float((_cfg.get("barrels", {}) as Dictionary).get("radius", 16.0))
	_partner_duration = float((cards.get("partner", {}) as Dictionary).get("duration", 5.0))
	if _vfx == null:
		_vfx = VfxLibrary.new()
	var sd: Variant = _cfg.get("statuses", {})
	_status_defs = sd if sd is Dictionary else {}
	_profile_cache.clear()
	_aura_rec.clear()
	_vfx_log.clear()
	_identity.clear()
	_counter_pips = []
	_rel_cache.clear()
	_flip = TeamView.viewer_flipped(sim, viewer_side)
	_setup_terrain()
	_ground.clear()
	_fx.arena_rect = Rect2(Vector2.ZERO, arena_size)
	_fx.clear()
	_fx.clear_cache()
	_pfx.arena_rect = Rect2(Vector2.ZERO, arena_size)
	_pfx.clear()
	_pfx.clear_cache()
	_ground_assets.clear()
	_ground_asset_times.clear()
	_basic_fx_times.clear()
	_queue_match_effects()
	_views.clear()
	_ghosts.clear()
	_speed_trails.clear()
	_last_speed_trail.clear()
	_texts.clear()
	_cue_pending.clear()
	_last_periodic_feedback.clear()
	_periodic_totals.clear()
	_tele.clear()
	_proj_track.clear()
	_projectile_paths.clear()
	_sky_wakes.clear()
	_barrels.clear()
	_partner_fx_at.clear()
	_aim = {}
	_aim_shape = {}
	_shake_t = 0.0
	_camera_zoom = 1.0
	_camera_focus = arena_size * 0.5
	_camera_target_zoom = 1.0
	_camera_target_focus = _camera_focus
	_camera_hold = 0.0
	_camera_charge_left = 0.0
	_camera_charge_id = ""
	_camera_impact_left = 0.0
	_interaction_camera_until = 0.0
	_interaction_camera_level = 0
	_beam_locks.clear()
	_flash_t = 0.0
	_ult_shake_until = -10.0
	_ult_flash_until = -10.0
	_ult_log.clear()
	_end_beat = {}
	_slowmo_t = 0.0
	_time = 0.0
	_sprite_trim_at = 0.0
	_sync_units(0.0)
	_sprite_prewarm_queue.clear()
	for v in _views.values():
		if v.visible:
			_queue_sprite_prewarm(v)
	_apply_layout()


func set_field_rect(rect: Rect2) -> void:
	field_rect = rect
	_apply_layout()


# Team B viewers (opponent in 1v1, b1 and b2 in 2v2) see the arena rotated by 180 degrees.
# May be called before setup: the team is guessed from the side name and corrected by setup.
func set_viewer_side(side: String) -> void:
	viewer_side = side if side != "" else "player"
	_rel_cache.clear()
	var want := TeamView.viewer_flipped(sim, viewer_side)
	if want == _flip:
		return
	_flip = want
	_setup_terrain()
	_ground.clear()
	# Convert what is already on screen to the new display space.
	for uid in _views:
		var v = _views[uid]
		v.flip = _flip
		v.snap_to(arena_size - v.position)
		v.dir = (int(v.dir) + 4) % 8
	_ghosts.clear()
	_speed_trails.clear()
	_last_speed_trail.clear()
	_projectile_paths.clear()
	_sky_wakes.clear()
	_texts.clear()
	_fx.clear()
	_pfx.clear()
	_ground_assets.clear()
	_ground_asset_times.clear()
	_basic_fx_times.clear()
	_queue_all()


func is_flipped() -> bool:
	return _flip


# Remote mode: units ease towards snapshot positions and projectiles are extrapolated by velocity.
func set_remote_mode(on: bool) -> void:
	remote_mode = on
	for uid in _views:
		_views[uid].remote = on
	_proj_track.clear()


func world_to_screen(p: Vector2) -> Vector2:
	return view_origin + arena_size * view_scale * 0.5 + (to_display(p) - _camera_focus) * view_scale * _camera_zoom


func screen_to_world(p: Vector2) -> Vector2:
	return to_display(_camera_focus + (p - view_origin - arena_size * view_scale * 0.5 - _shake_offset()) / maxf(view_scale * _camera_zoom, 0.0001))


# The flip is its own inverse, so this also converts display to world.
func to_display(p: Vector2) -> Vector2:
	return arena_size - p if _flip else p


func dir_to_display(v: Vector2) -> Vector2:
	return -v if _flip else v


# Screen rectangle of the arena, without margins.
func get_arena_screen_rect() -> Rect2:
	return Rect2(view_origin, arena_size * view_scale)


# {} clears the preview. Otherwise {kind, point (world), unit_id, valid}, with optional arg (terrain id) and move_id.
func set_aim_preview(preview: Dictionary) -> void:
	_aim = preview.duplicate()
	_aim_shape = {}
	if str(_aim.get("kind", "")) == "signature":
		_aim_shape = _compute_aim_shape(_aim)
	if _units_layer != null:
		_units_layer.queue_redraw()
		_overlay.queue_redraw()


func get_aim_preview() -> Dictionary:
	return _aim


# Ultimate aim area in world space; {} when no ultimate is being aimed.
func get_aim_shape() -> Dictionary:
	return _aim_shape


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


func get_unit_view(unit_id: String):
	return _views.get(unit_id)


# World position as drawn, including remote interpolation.
func get_unit_display_position(unit_id: String) -> Vector2:
	var v = _views.get(unit_id)
	if v == null:
		var u = _unit(unit_id)
		return _vec(u.position) if u != null else Vector2.ZERO
	return to_display(v.position)


# Screen position of the feet; the HUD uses it to pick drag targets.
func get_unit_screen_position(unit_id: String) -> Vector2:
	return world_to_screen(get_unit_display_position(unit_id))


func get_barrel_ids() -> Array:
	return _barrels.keys()


# {state, time_left, hp, max_hp, pos}, or {} for an unknown barrel.
func get_barrel_state(barrel_id: String) -> Dictionary:
	var b: Dictionary = _barrels.get(barrel_id, {})
	if b.is_empty():
		return {}
	return {"state": b["state"], "time_left": b["time_left"], "hp": b["hp"], "max_hp": b["max_hp"], "pos": b["pos"]}


# null for an unknown barrel.
func get_barrel_screen_position(barrel_id: String):
	var b: Dictionary = _barrels.get(barrel_id, {})
	if b.is_empty():
		return null
	return world_to_screen(b["pos"])


# Seconds left in the manual window before an ultimate fires by itself. 0 = waiting for a legal target, -1 = not applicable.
func get_auto_countdown(unit_id: String) -> float:
	var u = _unit(unit_id)
	var v = _views.get(unit_id)
	if u == null or v == null:
		return -1.0
	if _active_id(str(u.side)) != unit_id or not bool(u.is_on_field()) or str(u.state) == "channeling" or str(u.state) == "entering":
		return -1.0
	if v.evolution_stage < v.max_stage:
		return -1.0
	if v.signature_charge < 0.999 or v.signature_cooldown > 0.0:
		return -1.0
	return maxf(0.0, _auto_window - v.sig_ready_t)


# World position as drawn, including remote extrapolation; null for an unknown projectile.
func get_projectile_display_position(projectile_id: String):
	var projs = sim.get("projectiles") if sim != null else null
	if not (projs is Array):
		return null
	for p in projs:
		if p is Dictionary and str((p as Dictionary).get("id", "")) == projectile_id:
			return _projectile_world_pos(p)
	return null


# d <= 0 restores the automatic density; otherwise it is fixed at d, clamped to 0.3-1.0.
func set_effect_density(d: float) -> void:
	_density_override = clampf(d, 0.3, 1.0) if d > 0.0 else -1.0
	var dens := _density_override if _density_override > 0.0 else (CROWDED_DENSITY if sim != null and _crowded() else 1.0)
	_fx.density = dens
	_pfx.density = dens
	_ground_assets.density = dens


func get_effect_density() -> float:
	return _fx.density


func is_low_effects() -> bool:
	var d: float = _density_override if _density_override > 0.0 else _fx.density
	return d <= LOW_DENSITY + 0.001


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


# Plays one phase (cast, beam or impact) between two body centres in display space. Returns the number of primitives.
func play_vfx(profile_id: String, phase: String, from_disp: Vector2, to_disp: Vector2, k: float = 1.0) -> int:
	var ctx := {"caster": from_disp, "caster_feet": from_disp + Vector2(0, BODY_HEIGHT), "target": to_disp,
		"target_feet": to_disp + Vector2(0, BODY_HEIGHT), "point": to_disp, "k": k}
	return _play_phase(profile_id, phase, ctx)


# Up to 64 entries: [{profile, phase, count}]
func get_vfx_log() -> Array:
	return _vfx_log


# Up to 32 entries: [{phase: telegraph / resolve / started / pulse, pattern, family, sprites}]
func get_ultimate_log() -> Array:
	return _ult_log


# Rows drawn in the last frame: [{unit_id, items: [{id, category, stacks, seconds, rect}], more}]
func get_status_rows() -> Array:
	return _status_rows


# [{rule_id, unit_id, family, vfx, profile, effects, prims}]
func get_identity_log() -> Array:
	return _identity.proc_log


# Zones drawn in the last frame: [{id, center, radius, hostile, color, alpha, decor, time_frac}]
func get_zone_draws() -> Array:
	return _identity.zone_draws


# Zones that are not fading out.
func get_zone_ids() -> Array:
	return _identity.active_zone_ids()


# Trait counters drawn in the last frame: [{unit_id, pips: [{id, n, shown}]}]
func get_counter_pips() -> Array:
	return _counter_pips


func get_identity_fx():
	return _identity


# [{text, size, color}]
func get_floating_text_entries() -> Array:
	var out: Array = []
	for tx in _texts:
		out.append({"text": _text_of(tx), "size": float(tx["size"]), "color": tx["color"]})
	return out


func _crowded() -> bool:
	if TeamView.is_team_mode(sim):
		return true
	var n := 0
	for uid in _views:
		var v = _views[uid]
		if v.visible and v.is_drawable() and v.faint_time < 0.0:
			n += 1
	return n >= 5


func get_terrain_renderer() -> Node2D:
	return _terrain


func get_effect_layer() -> Node2D:
	return _fx


func get_pixel_effect_layer() -> Node2D:
	return _pfx


func floating_text_count() -> int:
	return _texts.size()


func get_telegraph_ids() -> Array:
	var out: Array = []
	for id in _tele:
		if not bool((_tele[id] as Dictionary)["gone"]):
			out.append(id)
	return out


func get_shake_strength() -> float:
	return _shake_amp * (_shake_t / SHAKE_LIFE) if _shake_t > 0.0 else 0.0


func get_flash_alpha() -> float:
	return FLASH_ALPHA * (_flash_t / FLASH_LIFE) if _flash_t > 0.0 else 0.0


# Smallest font size drawn since the last call, in physical pixels. Reading it resets it.
func take_min_text_px() -> int:
	var v := _min_text_px
	_min_text_px = 9999
	return v


func handle_event(ev: Dictionary) -> void:
	if sim == null:
		return
	var t: String = str(ev.get("type", ""))
	match t:
		"unit_spawned":
			var uid0: String = str(ev.get("unit_id", ""))
			var v = _ensure_view(uid0)
			if v != null:
				# A returning unit still has its old position cached in the view.
				if ev.has("position"):
					v.snap_to(to_display(_vec(ev["position"])))
				var u0 = _unit(uid0)
				if bool(ev.get("is_partner", false)) or (u0 != null and bool(_ug(u0, "is_partner", false))):
					_partner_enter_fx(v)
				else:
					_ball_enter_fx(v, ev)
		"story_beat":
			_on_story_beat(ev)
		"gym_beat":
			_gym.on_beat(ev)
		"partner_summoned":
			_on_partner_summoned(ev)
		"partner_skill_used":
			_on_partner_skill(ev)
		"partner_support_triggered":
			_on_partner_support(ev)
		"partner_returned":
			_on_partner_returned(ev)
		"evolved":
			_on_evolved(ev)
		"status_applied":
			_on_status_applied(ev)
		"skill_used":
			_on_skill_used(ev)
		"barrel_warning":
			_on_barrel_warning(ev)
		"barrel_landed":
			_on_barrel_landed(ev)
		"barrel_damaged":
			_on_barrel_damaged(ev)
		"barrel_broken":
			_on_barrel_broken(ev)
		"attack_started":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				var amid: String = str(ev.get("move_id", ""))
				var kind := str(_move(amid).get("kind", "melee"))
				if kind == "signature":
					_camera_punch(v.position, CAMERA_PUSH_ZOOM, 0.42)
				var aim := dir_to_display(_vec(ev.get("direction", Vector2.ZERO)))
				v.on_attack_started(amid, str(ev.get("target_id", "")), float(ev.get("windup", 0.4)), kind, aim)
				if amid == "adventure_ferry_wake":
					var foe = _views.get(str(ev.get("target_id", "")))
					var axis: Vector2 = v.position.direction_to(foe.position) if foe != null else SpriteLibrary.dir_vector(v.dir)
					var launch: Vector2 = v.position + axis * v.radius
					_fx.spawn_signature_scene("wake_gather", launch, launch + axis * 18.0, 42.0, float(ev["windup"]), false)
				var reason := String(ev.get("reason", ""))
				if reason in ["cut", "sidestep", "intercept", "strafe"]:
					_spawn_key("battle.fx.exchange." + reason, {}, _body(v, 1.75), _move_color(amid).lightened(0.55), 28.0)
				elif bool(ev.get("counter", false)):
					_spawn_key("battle.fx.counter", {}, _body(v, 1.8), Color("fff0ae"), 29.0)
				if reason == "sidestep" and amid == "johto_suicune_aurora_beam":
					var reply_axis := SpriteLibrary.dir_vector(v.dir) if aim.is_zero_approx() else aim
					var muzzle := _beam_muzzle(v, v.position, reply_axis)
					_fx.spawn_signature_scene("aurora_reply", muzzle, muzzle + reply_axis * 28.0, 12.0, 0.24, true)
					var wake: Vector2 = v.position
					_fx.spawn_streak(wake - reply_axis * 18.0, wake + reply_axis * 29.0, Color("a3eaff", 0.83), 0.21)
				var cast_ctx := _ctx(v, _views.get(str(ev.get("target_id", ""))))
				cast_ctx["k"] = _regular_vfx_scale(amid, v)
				cast_ctx["basic_attack"] = kind in BASIC_ATTACK_KINDS
				cast_ctx["windup"] = float(ev.get("windup", 0.68))
				_play_phase(get_vfx_profile_id(amid), "cast", cast_ctx)
				var profile := _attack_profile(str(v.unit_id), amid)
				if profile.get("kind") == "fan" and not aim.is_zero_approx():
					var spread := deg_to_rad(float(profile.get("spread", 0.0)))
					_fx.spawn_fan(_body(v), aim, spread, int(profile["count"]), 46.0,
						Color(_move_color(amid), 0.54), minf(0.28, float(ev.get("windup", 0.28))))
				# A short guide precedes the launch dust.
				if _is_dash_move(_move(amid), get_vfx_profile_id(amid)):
					var tv = _views.get(str(ev.get("target_id", "")))
					var run: Vector2 = aim if aim != Vector2.ZERO else (tv.position - v.position if tv != null else SpriteLibrary.dir_vector(v.dir))
					var heading := run.normalized()
					_fx.spawn_streak(v.position + heading * 8.0, v.position + heading * 42.0,
						Color(_move_color(amid).lightened(0.22), 0.8), minf(0.25, float(ev.get("windup", 0.25))))
		"dash_started":
			var v = _views.get(str(ev.get("unit_id", "")))
			var feet := to_display(_vec(ev["position"]))
			var axis := dir_to_display(_vec(ev["direction"]))
			_dash_dust(feet, axis, _body_vfx_scale(v), true)
			var dash_move := str(ev["move_id"])
			if dash_move == "adventure_hoenn_shear_step":
				_fx.spawn_streak(feet, feet + axis * 41.0, Color("91f5ee", 0.86), 0.20)
			if dash_move == "adventure_flame_pounce":
				if v != null:
					v.flame_pounce_left = UnitView.FLAME_POUNCE_LIFT_TIME
				_fx.spawn_signature_scene("pounce_takeoff", feet, feet + axis * 19.0, 23.0, 0.33, true)
			var dash_styles := {"johto_feraligatr_waterfall": "waterfall_rush", "canon_aqua_jet@golduck": "water_jet_rush"}
			if dash_styles.has(dash_move):
				_fx.spawn_signature_scene(dash_styles[dash_move], feet - Vector2(0, 19), feet + axis * 60.0 - Vector2(0, 19), 47.0, 0.55, true)
			if dash_move == "adventure_undertow_fang":
				_fx.spawn_signature_scene("undertow_open", feet - Vector2(0, BODY_HEIGHT), feet + axis * 54.0 - Vector2(0, BODY_HEIGHT),
					41.0, 0.28, true)
			if v != null and dash_move == "johto_feraligatr_waterfall":
				v.waterfall_left = 0.4
			if v != null and _move(dash_move).get("impact_fx") == "horn_drill":
				v.horn_drill_left = 0.29
				v.horn_drill_heading = axis
			if v != null and dash_move == "adventure_wing_rush":
				v.wing_rush_left = 0.36
				v.wing_rush_heading = axis
				_identity.add_ghost(v, feet)
		"flame_pounce_landed":
			var actor = _views.get(str(ev["unit_id"]))
			if actor != null:
				actor.flame_pounce_left = 0.0
			var ground := to_display(_vec(ev["position"]))
			var axis := dir_to_display(_vec(ev["direction"]))
			var hit := bool(ev.get("hit", false))
			if hit:
				_fx.spawn_signature_scene("pounce_land", ground, ground + axis * 23.0, 38.0, 0.47, true)
				_ground.landing(ground, 38.0)
			else:
				_fx.spawn_signature_scene("pounce_skid", ground, ground + axis * 23.0, 15.0, 0.34, true)
		"defense_gain":
			var bird = _views.get(str(ev["unit_id"]))
			if bird != null:
				var center := _body(bird)
				var axis := SpriteLibrary.dir_vector(bird.dir)
				var stage := int(ev.get("stages", 0))
				var scene: String = ["steel_armor_refresh", "steel_one_plate", "steel_two_plates"][clampi(stage, 0, 2)]
				_fx.spawn_signature_scene(scene, center, center + axis * 18.0,
					bird.radius + 6.0, 0.48 if stage > 0 else 0.20, true)
		"defense_transferred":
			var source = _views.get(str(ev["unit_id"]))
			var victim = _views.get(str(ev["target_id"]))
			if source != null and victim != null:
				var start := _body(victim, 0.65)
				var end := _body(source, 0.65)
				_fx.spawn_signature_scene("elastic_defense_draw", start, end, 17.0, 0.57, true)
		"skill_dodge_confirmed":
			_show_skill_dodge_confirmation(ev)
		"projectile_returning":
			var owner = _views.get(str(ev.get("unit_id", "")))
			var at := to_display(_vec(ev["position"])) - Vector2(0, BODY_HEIGHT * _body_vfx_scale(owner))
			var axis := dir_to_display(_vec(ev["direction"]))
			_fx.spawn_signature_scene("redwing_turn", at, at + axis * 18.0, 24.0, 0.28, true)
		"projectile_dodged":
			var from := to_display(_vec(ev["position"]))
			var direction := dir_to_display(_vec(ev["direction"]))
			var v = _views.get(str(ev.get("unit_id", "")))
			if v != null:
				_identity.add_ghost(v, from)
			var center := from - Vector2(0, BODY_HEIGHT)
			_fx.spawn_streak(center - direction * 21.0, center + direction * 18.0,
				Color(_move_color(str(ev["move_id"])).lightened(0.4), 0.84), 0.17)
		"dash_missed":
			var v = _views.get(str(ev.get("unit_id", "")))
			if ev.get("move_id") == "adventure_undertow_fang":
				var face := dir_to_display(_vec(ev["direction"]))
				var stop := to_display(_vec(ev["position"])) + face * 14.0 - Vector2(0, BODY_HEIGHT)
				_fx.spawn_signature_scene("undertow_jaw", stop, stop + face * 19.0, 36.0, 0.23, true)
			if v != null:
				var feet := to_display(_vec(ev.get("position", Vector2.ZERO)))
				var run := dir_to_display(_vec(ev.get("direction", Vector2.ZERO)))
				v.on_attack_released(str(ev.get("move_id", "")))
				_dash_dust(feet, run, _body_vfx_scale(v), false)
				if ev.get("move_id") == "johto_raikou_extreme_speed":
					_fx.spawn_signature_scene("raikou_brake", feet - run * 23.0, feet, 13.0, 0.31, true)
				_show_whiff(v, feet, ev)
		"melee_missed":
			var v = _views.get(str(ev.get("unit_id", "")))
			if v != null:
				v.on_attack_released(str(ev.get("move_id", "")))
				_show_whiff(v, v.position, ev)
		"melee_clash", "melee_clash_beat":
			_show_melee_clash(ev)
		"battle_clash_resolved":
			_show_clash_result(ev)
		"battle_clash_cancelled":
			_clear_clash_presentation(ev)
		"projectile_launched":
			if bool(ev.get("split_child", false)):
				return
			var move_id := str(ev.get("move_id", ""))
			var unit_id := str(ev.get("unit_id", ""))
			if move_id != "adventure_cinder_feathers" and _move(move_id).get("kind", "") != "signature" \
					and not _allow_basic_fx("launch:%s:%s" % [unit_id, move_id]):
				return # The projectiles still render independently from the sim state.
			var from: Vector2 = to_display(_vec(ev.get("from", Vector2.ZERO)))
			var col := _move_color(move_id)
			var owner = _views.get(unit_id)
			if owner != null:
				owner.on_attack_released(move_id)
			var body_k := _body_vfx_scale(owner)
			var launch: Vector2 = from + Vector2(0, -BODY_HEIGHT * body_k)
			var aim: Vector2 = dir_to_display(_vec(ev.get("velocity", Vector2.UP))).normalized()
			if aim.length_squared() < 0.01:
				aim = Vector2.UP
			if move_id == "canon_water_pulse@blastoise":
				var at := _beam_muzzle(owner, owner.position if owner != null else from, aim)
				var spread := float(owner.radius) * 0.69 if owner != null else 13.0
				_fx.spawn_signature_scene("twin_pulse_muzzles", at, launch + aim * 16.0, spread, 0.33, true)
				if owner != null:
					owner.signature_recoil = -aim * 8.0
				return
			if move_id == "adventure_wandering_ember" and owner != null:
				var tail_axis: Vector2 = -SpriteLibrary.dir_vector(owner.dir)
				var spawn := launch
				var fan := tail_axis.cross(owner.position.direction_to(from))
				var tail: Vector2 = _body(owner, 0.62) + tail_axis.rotated(fan * 0.78) * owner.radius * 0.88
				_fx.spawn_signature_scene("foxfire_tail_spark", tail, spawn, 12.0, 0.29, true)
				return
			if move_id == "adventure_cinder_feathers":
				var wing := launch - aim * 12.0
				_fx.spawn_signature_scene("cinder_release", wing, launch + aim * 13.0, 20.0, 0.23, true)
				return
			_fx.spawn_prim("speedlines", launch - aim * 9.0 * body_k,
				launch + aim * 21.0 * body_k, col,
				{"n": 3 if not is_low_effects() else 2, "len": 18.0, "life": 0.18}, body_k)
		"projectile_ended":
			_on_projectile_ended(ev)
		"projectile_pierced":
			var ground := to_display(_vec(ev["position"]))
			var axis := dir_to_display(_vec(ev["direction"])).normalized()
			if ev.get("move_id") != "hoenn_wing_return":
				_fx.spawn_sparks(ground - Vector2(0, BODY_HEIGHT * 0.5), Color("b9f3ff"), 5, 20.0, 0.25)
				_ground.wake(ground - axis * 22.0, ground, 15.0)
		"projectile_cut":
			var ground := to_display(_vec(ev["position"]))
			var axis := dir_to_display(_vec(ev["direction"]))
			if ev.get("move_id") == "hoenn_wing_laser":
				var contact := ground - Vector2(0, BODY_HEIGHT * 0.58)
				_fx.spawn_signature_scene("latios_cut", contact, contact + axis * 15.0, 16.0, 0.29, true)
			elif ev.get("move_id") == "hoenn_crust_claw":
				var at := ground - Vector2(0, BODY_HEIGHT * 0.63)
				_fx.spawn_signature_scene("crust_shot_split", at, at + axis * 20.0, 18.0, 0.30, true)
			elif ev.get("move_id") == "adventure_stone_barricade":
				for cut in ev.get("cut_points", [ev["position"]]):
					var point := to_display(_vec(cut))
					_fx.spawn_signature_scene("ridge_contact", point, point + axis * 20.0, 18.0, 0.43, true)
			else:
				_fx.spawn_hit_arc(ground - Vector2(0, BODY_HEIGHT), axis, 21.0, 5.0,
					_move_color(str(ev["move_id"])).lightened(0.45), 0.16, false)
				_camera_interaction(ground, 1)
		"reflect_stance_hit", "chime_interrupted", "ribbon_shot_bent", "plate_charged", "plate_counter_hit", \
				"spore_rolled", "spore_shot", "spore_stepped", "spore_planted", "ridge_raised", "ridge_broken", "wave_split_at_barrel", \
				"compression_shot_bent", "compression_pull", "pressure_shot_bent":
			_show_followon_interaction(ev)
		"projectile_clash", "beam_clash", "projectile_ricochet", "projectile_deflected", "projectile_split":
			_show_pattern_collision(ev)
		"attack_pattern_warning":
			_on_attack_pattern_warning(ev)
		"regular_effect_started":
			var owner = _views.get(str(ev["unit_id"]))
			if owner != null:
				owner.on_attack_released(str(ev["move_id"]))
		"attack_pattern_resolved":
			_show_attack_pattern(ev)
		"move_followup_strike":
			_show_followup_strike(ev)
		"dash_bent", "projectile_wind_bent", "tether_snapped", "tether_retracted", "toss_clamped", "toss_rescued":
			_show_hoenn_interaction(ev)
		"fox_flame_released":
			var at := to_display(_vec(ev["position"])) - Vector2(0, BODY_HEIGHT)
			_fx.spawn_streak(at, at + dir_to_display(_vec(ev["direction"])) * 23.0, Color("ffc2f7"), 0.20)
		"attack_pattern_cancelled":
			_tele.erase(str(ev.get("id", "")))
		"damage":
			_on_damage(ev)
		"heal":
			var v = _views.get(str(ev.get("unit_id", "")))
			if v != null and int(ev.get("amount", 0)) > 0:
				var healing_move := str(ev.get("move_id", ""))
				if healing_move == "canon_aqua_ring@vaporeon":
					v.aqua_ring_pulse = UnitView.AQUA_RING_PULSE_TIME
				elif healing_move == "canon_life_dew":
					var foot: Vector2 = v.position
					_fx.spawn_signature_scene("life_dew", foot, foot + Vector2.UP * 16.0, maxf(21.0, v.radius + 8.0), 0.66, true)
				elif healing_move == "hoenn_wish_fall":
					var foot: Vector2 = v.position
					_fx.spawn_signature_scene("wish_heal", foot, foot + Vector2.UP * v.head_height(), v.radius + 8.0, 0.58, true)
				elif healing_move == "johto_meganium_synthesis@meganium":
					var flower = _views.get(str(ev.get("source_id", "")))
					var petal: Vector2 = _body(flower, 1.2) if flower != null else _body(v, 1.2)
					_fx.spawn_signature_scene("sun_petal_heal", petal, _body(v, 0.67), v.radius, 0.44, true)
				elif healing_move == "johto_ho_oh_sacred_fire@ho-oh":
					var foot: Vector2 = v.position
					_fx.spawn_signature_scene("phoenix_heal", foot, foot + Vector2.UP * (v.head_height() + 14.0), v.radius + 14.0, 0.68, true)
					_fx.spawn_ring(foot, v.radius * 0.31, v.radius + 16.0, Color("fce5a4", 0.79), 2.3, 0.33)
				elif healing_move == "hoenn_rescue_radius":
					var sender = _views.get(str(ev.get("source_id", "")))
					var received: Vector2 = _body(v, 0.82)
					var sent: Vector2 = _body(sender, 1.12) if sender != null else received + Vector2.UP * 21.0
					_fx.spawn_signature_scene("rescue_feather", sent, received, v.radius + 10.0, 0.55, true)
				if bool(ev.get("periodic", false)):
					_accumulate_periodic(ev, "heal")
				else:
					_spawn_raw("+%d" % int(ev.get("amount", 0)), v.position + Vector2(14, -BODY_HEIGHT * 2.0), HEAL_COLOR, 34.0)
					if healing_move not in ["canon_life_dew", "canon_aqua_ring@vaporeon", "hoenn_wish_fall", "hoenn_rescue_radius", "johto_ho_oh_sacred_fire@ho-oh"]:
						_fx.spawn_plus(_body(v), HEAL_COLOR, 5, 0.8)

		"unit_fainted":
			_flush_periodic_totals(true, str(ev.get("unit_id", "")))
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.start_faint()
				_fx.spawn_ring(v.position, 10.0, 44.0, Color(0.8, 0.75, 0.7), 4.0, 0.5, 0.45)
				if not is_low_effects():
					# Dust when the body reaches the ground.
					_fx.spawn_prim("debris", v.position + Vector2(0, -2), v.position, FAINT_DUST,
						{"style": "dust", "n": 8, "life": 0.55, "delay": v.faint_landing_time()})
		"unit_swapped":
			_on_swapped(ev)
		"terrain_changed":
			var terrain: String = str(ev.get("terrain", "neutral"))
			var origin := arena_size * 0.5
			# The wave spreads from the caster, or from that side's active unit when by_unit is missing.
			var src_id: String = str(ev.get("by_unit", ""))
			if src_id == "" or not _views.has(src_id):
				src_id = _active_id(str(ev.get("by_side", "")))
			if src_id != "" and _views.has(src_id):
				origin = (_views[src_id]).position
			# The terrain layer draws the wave front together with the tiles it uncovers; this only marks the cast point.
			_terrain.set_terrain(terrain, true, origin)
			_terrain_burst(origin, terrain)
			if terrain != "neutral":
				_spawn_ref(BattleText.terrain_ref(terrain, _cfg), origin + Vector2(0, -BODY_HEIGHT * 3.6), TERRAIN_COLORS.get(terrain, Color.WHITE), 32.0, 1.3)
		"terrain_expired":
			_terrain.set_terrain(_sim_terrain(), true)
		"card_played":
			_on_card_played(ev)
		"shield_applied":
			var v = _ensure_view(str(ev.get("unit_id", "")))
			if v != null:
				v.shield_left = float(ev.get("duration", 2.0))
				v.shield_move_id = str(ev.get("move_id", ""))
				if v.shield_move_id == "hoenn_prism_ward":
					var recipient := _body(v)
					_fx.spawn_signature_scene("prism_planes", recipient, recipient, v.radius + 13.0, 0.50, true)
				elif v.shield_move_id not in ["canon_life_dew", "hoenn_compression_coat"]:
					var c: Vector2 = _body(v)
					_fx.spawn_ring(c, 10.0, 46.0, SHIELD_COLOR, 5.0, 0.4)
		"shield_expired":
			var v = _views.get(str(ev.get("unit_id", "")))
			if v != null and v.is_drawable():
				v.shield_left = 0.0
				v.shield_move_id = ""
				var broken := bool(ev.get("broken", false))
				if ev.get("move_id") == "hoenn_compression_coat":
					var body := _body(v)
					var size := maxf(v.radius + 11.0, 31.0 * v.scale_shown)
					_fx.spawn_signature_scene("shell_release", body, body, size, 0.24 if broken else 0.37, true)
				elif broken:
					_fx.spawn_prim("debris", _body(v), v.position, SHIELD_COLOR.lightened(0.45),
						{"style": "ice", "n": 7, "r": 38.0, "life": 0.28})
		"status_expired":
			_on_status_expired(ev)
		"status_stacks_changed":
			_on_status_stacks(ev)
		"protect_blocked":
			_on_protect_blocked(ev)
		"status_no_effect":
			_on_status_no_effect(ev)
		"tide_arc_return":
			var at := to_display(_vec(ev["position"])) - Vector2(0.0, BODY_HEIGHT)
			var axis := dir_to_display(_vec(ev["direction"]))
			_fx.spawn_signature_scene("water_shear", at, at - axis * 28.0, 25.0, 0.36, true)
		"sky_flight_ray":
			_show_sky_flight_ray(ev)
		"signature_telegraph":
			_on_signature_telegraph(ev)
		"signature_resolved":
			_on_signature_resolved(ev)
		"ultimate_pulse":
			_on_ultimate_pulse(ev)
		"ultimate_pattern_started":
			_on_ultimate_pattern_started(ev)
		"ultimate_pattern_interrupted":
			var caster = _views.get(str(ev.get("unit_id", "")))
			if caster != null:
				var interrupted_move := str(ev.get("move_id", ""))
				_show_cast_break(caster, interrupted_move, _body(caster))
				if interrupted_move == "johto_houndoom_inferno@houndoom":
					var axis := SpriteLibrary.dir_vector(caster.dir)
					var at: Vector2 = caster.position
					_fx.spawn_signature_scene("inferno_snuffed", at, at + axis * 47.0, 28.0, 0.40, true)
				elif interrupted_move == "hoenn_vanishing_beam":
					var origin: Vector2 = _body(caster)
					var facing := SpriteLibrary.dir_vector(caster.dir)
					_fx.spawn_signature_scene("beam_glass_break", origin, origin + facing * 30.0, 35.0, 0.42, true)
		"field_chain":
			var from := to_display(_vec(ev.get("from", Vector2.ZERO)))
			var to := to_display(_vec(ev.get("to", Vector2.ZERO)))
			_fx.spawn_ring(from, 4.0, 24.0, TERRAIN_COLORS["electric"], 3.0, 0.25)
			_fx.spawn_ring(to, 4.0, 24.0, TERRAIN_COLORS["electric"], 3.0, 0.25)
		"clone_intercept":
			var clone_view = _views.get(str(ev.get("unit_id", "")))
			if clone_view != null:
				_fx.spawn_ring(clone_view.position, 8.0, 54.0, Color("a9e4ff"), 4.0, 0.4)
		"field_zone_started":
			if ev.get("kind") != "fire_vortex" and not _quiet_signature_field(str(ev.get("move_id", ""))):
				var center := to_display(_vec(ev.get("center", Vector2.ZERO)))
				_fx.spawn_field_wave(center, TERRAIN_COLORS.get(str(ev.get("kind", "")), Color.WHITE), 0.5)
		"signature_cancelled":
			_on_signature_cancelled(ev)
		"battle_ended":
			_flush_periodic_totals(true)
			_on_battle_ended(ev)
		# ai_decision is for logs only and has no visual.
		"identity_proc":
			if ev.get("rule_id") == "chain_volley":
				var foe = _views.get(str(ev.get("target_id", "")))
				if foe != null and foe.status_sources.get("mark", {}).get("move_id") == "adventure_magnetic_marker":
					var center := _body(foe)
					_fx.spawn_signature_scene("magnetic_discharge", center, center, foe.radius + 6.0, 0.24, true)
				else:
					_identity.on_identity_proc(ev)
			else:
				_identity.on_identity_proc(ev)
			if ev.get("rule_id") == "raikou_pressure_sense" and float(ev.get("cooldown_reduced", 0.0)) > 0.0:
				var actor = _views.get(str(ev["unit_id"]))
				if actor != null:
					var paws: Vector2 = actor.position + SpriteLibrary.dir_vector(actor.dir) * actor.radius * 0.70
					_fx.spawn_signature_scene("raikou_ready_paws", paws, paws + Vector2.UP * 17.0, 17.0, 0.36, true)
			if ev.get("rule_id") in ["crobat_venoshock_bonus", "river_predator_bite"]:
				var foe = _views.get(str(ev.get("target_id", "")))
				if foe != null:
					var at := _body(foe, 0.68)
					if ev["rule_id"] == "crobat_venoshock_bonus":
						_fx.spawn_signature_scene("toxin_reaction", at, at + Vector2.UP * 20.0, foe.radius + 11.0, 0.42, true)
					else:
						_fx.spawn_signature_scene("crunch_armor", at, at + Vector2.UP * 15.0, foe.radius + 6.0, 0.32, true)
			if ev.get("rule_id") == "entei_tantrum_payback":
				var caster = _views.get(str(ev["unit_id"]))
				var foe = _views.get(str(ev["target_id"]))
				if caster != null and foe != null:
					var axis: Vector2 = caster.position.direction_to(foe.position)
					_fx.spawn_signature_scene("entei_payback", caster.position, foe.position, 40.0, 0.55, true)
					_ground.fissure(foe.position, axis, 46.0)
					_ground.impact(foe.position, 1.14)
		"zone_spawned":
			_identity.on_zone_spawned(ev)
		"zone_expired":
			_identity.on_zone_expired(ev)
		"knockback":
			if not _show_special_evasion_move(ev):
				_identity.on_knockback(ev)
		"blink":
			_identity.on_blink(ev)
		_:
			pass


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


func _flush_periodic_totals(force: bool = false, only_unit: String = "") -> void:
	for key in _periodic_totals.keys():
		var item: Dictionary = _periodic_totals[key]
		if only_unit != "" and str(item.unit_id) != only_unit:
			continue
		if not force and _time - float(item.at) < PERIODIC_FEEDBACK_INTERVAL:
			continue
		_periodic_totals.erase(key)
		var v = _views.get(str(item.unit_id))
		if v == null:
			continue
		var healing := str(item.kind) == "heal"
		var col: Color = HEAL_COLOR if healing else _damage_number_color(str(item.source_id), 1.0)
		var text := ("+" if healing else "") + str(int(item.amount))
		_push_text({"text": text, "priority": 0, "periodic": true}, _body(v, 2.2) + Vector2(18 if healing else -18, 0), col, 28.0, 0.85, "")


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


# The circle art is already drawn in perspective, so it is not flattened.
func _terrain_burst(origin: Vector2, terrain: String) -> void:
	var col: Color = TERRAIN_COLORS.get(terrain, Color.WHITE)
	_fx.spawn_ring(origin, 8.0, 64.0, col, 4.5, 0.45, 0.45)
	if is_low_effects():
		return
	var circle: String = TERRAIN_CIRCLES.get(terrain, "")
	if circle != "":
		_ground_assets.spawn_asset(origin, 104.0, AssetVfx.frames(circle), 0.75, false)
	_fx.spawn_sparks(origin + Vector2(0, -BODY_HEIGHT), col, 10, 44.0, 0.4)


# --- Effect composition ---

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


# --- Data access ---

func _config_dict() -> Dictionary:
	if sim == null:
		return {}
	var c = sim.get("config")
	if c is Dictionary:
		return c
	if c is Object and "data" in c:
		var d = c.data
		if d is Dictionary:
			return d
	return {}


func _sim_terrain() -> String:
	if sim == null:
		return "neutral"
	var t = sim.get("terrain")
	return str(t) if t != null else "neutral"


func _active_id(side: String) -> String:
	if sim == null or side == "":
		return ""
	var act = sim.get("active")
	if act is Dictionary:
		return str((act as Dictionary).get(side, ""))
	return ""


static func _vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary and (v as Dictionary).has("__v2"):
		var a: Array = (v as Dictionary)["__v2"]
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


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
	return TeamView.relation_color(_rel(side))


func _partner_color(side: String) -> Color:
	return TeamView.partner_color(_rel(side))


func _team_of(side: String) -> String:
	return TeamView.team_of(sim, side)


static func _ug(u, key: String, fallback):
	var v = u.get(key)
	return v if v != null else fallback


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


func _queue_match_effects() -> void:
	_effect_prewarm_queue.clear()
	_effect_prewarm_seen.clear()
	var units = sim.get("units") if sim != null else null
	if not (units is Dictionary):
		return
	var ordered_ids: Array = []
	var active = sim.get("active")
	if active is Dictionary:
		for uid in active.values():
			if not ordered_ids.has(uid):
				ordered_ids.append(uid)
	# Mobile browsers can evict the entire tab under texture pressure. Prepare the
	# on-field moves first; reserve moves load when those Pokémon actually appear.
	if not OS.has_feature("web") or ordered_ids.is_empty():
		for uid in units:
			if not ordered_ids.has(uid):
				ordered_ids.append(uid)
	for uid in ordered_ids:
		var u = units.get(uid)
		if u == null:
			continue
		var creature: Dictionary = _creatures.get(str(u.creature_id), {})
		var move_ids: Array = []
		move_ids.append_array(creature.get("moves", []))
		move_ids.append(creature.get("signature", ""))
		move_ids.append(creature.get("partner_skill", ""))
		for stage in (creature.get("evolution", {}) as Dictionary).get("stages", []):
			if not stage is Dictionary:
				continue
			move_ids.append_array((stage.get("move_overrides", {}) as Dictionary).values())
			move_ids.append(stage.get("signature", ""))
			move_ids.append(stage.get("partner_skill", ""))
		for move_id in move_ids:
			if str(move_id) == "":
				continue
			var path := str(_move(str(move_id)).get("vfx", ""))
			if path != "" and not _effect_prewarm_seen.has(path):
				_effect_prewarm_seen[path] = true
				_effect_prewarm_queue.append(path)
			var pid: String = get_vfx_profile_id(str(move_id))
			var profile: Dictionary = get_vfx_library().profile(pid)
			for phase in ["cast", "travel", "beam", "impact", "ground"]:
				var asset_id: String = AssetVfx.pick(pid, profile, phase)
				var asset_key := "asset:" + asset_id
				if asset_id != "" and not _effect_prewarm_seen.has(asset_key):
					_effect_prewarm_seen[asset_key] = true
					_effect_prewarm_queue.append(asset_key)
	# All status rows share one texture, so warming any row is enough.
	if not _effect_prewarm_seen.has("asset:status_stun"):
		_effect_prewarm_seen["asset:status_stun"] = true
		_effect_prewarm_queue.append("asset:status_stun")


func _prewarm_effects() -> void:
	# At most two per frame, so that loading textures does not itself cause a long frame.
	for i in mini(2, _effect_prewarm_queue.size()):
		var path: String = _effect_prewarm_queue.pop_front()
		if path.begins_with("asset:"):
			AssetVfx.frames(path.trim_prefix("asset:"))
		elif path.begins_with("res://assets/effects/particles/"):
			_fx.get_particle_texture(path)
		else:
			_fx.get_frames(path)
			_pfx.get_frames(path)
	if not _sprite_prewarm_queue.is_empty():
		var next: Dictionary = _sprite_prewarm_queue.pop_front()
		next["sprites"].get_anim(str(next["anim"]))


func _queue_sprite_prewarm(v) -> void:
	if v.sprites == null:
		return
	_sprite_prewarm_queue.append({"sprites": v.sprites, "anim": "attack"})
	_sprite_prewarm_queue.append({"sprites": v.sprites, "anim": "walk"})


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


func _unit(unit_id: String):
	if sim == null:
		return null
	var units = sim.get("units")
	if units is Dictionary:
		return (units as Dictionary).get(unit_id)
	return null


func _ensure_view(unit_id: String):
	if unit_id == "":
		return null
	if _views.has(unit_id):
		return _views[unit_id]
	var u = _unit(unit_id)
	if u == null:
		return null
	var v := UnitView.new()
	var creature: Dictionary = _creatures.get(str(u.creature_id), {})
	# Register evolution sources without decoding all future forms at spawn.
	v.sprite_library = sprites
	v.placeholder_color = Color.from_string(str(creature.get("placeholder_color", "")), SpriteLibrary.DEFAULT_COLOR)
	var stages: Array = (creature.get("evolution", {}) as Dictionary).get("stages", [])
	for st in stages:
		if st is Dictionary and str((st as Dictionary).get("sprite_dir", "")) != "":
			v.stage_sprite_dirs[int((st as Dictionary).get("stage", 1))] = str((st as Dictionary)["sprite_dir"])
	v.status_defs = _status_defs
	v.init_from_unit(u, sprites.get_for_creature(creature), _flip, arena_size, _team_of(str(u.side)))
	v.remote = remote_mode
	_views[unit_id] = v
	return v


func _setup_terrain() -> void:
	var current: String = _sim_terrain()
	_terrain.setup(arena_size, tile_size)
	_terrain.set_terrain(current, false)


# --- Layout and per-frame update ---

func _apply_layout() -> void:
	var sx := field_rect.size.x / maxf(arena_size.x, 1.0)
	var sy := field_rect.size.y / maxf(arena_size.y, 1.0)
	view_scale = maxf(0.01, minf(sx, sy))
	view_origin = field_rect.position + (field_rect.size - arena_size * view_scale) * 0.5
	_apply_world_transform()
	_queue_all()


func _apply_world_transform() -> void:
	if _world == null:
		return
	var off := _shake_offset()
	_world.position = view_origin + arena_size * view_scale * 0.5 - _camera_focus * view_scale * _camera_zoom + off
	_world.scale = Vector2.ONE * view_scale * _camera_zoom
	_overlay.position = off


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


func _shake_offset() -> Vector2:
	if _shake_t <= 0.0:
		return Vector2.ZERO
	var k := _shake_t / SHAKE_LIFE
	var amp := _shake_amp * k * view_scale / 1.5
	return Vector2(sin(_time * 91.0) * amp, cos(_time * 67.0) * amp * 0.7)


func _queue_all() -> void:
	queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()
		_units_layer.queue_redraw()
		_flash_node.queue_redraw()


func _process(delta: float) -> void:
	if sim == null:
		return
	if not _effect_prewarm_queue.is_empty() or not _sprite_prewarm_queue.is_empty():
		_prewarm_effects()
	# Slow motion applies to units, text and effect layers. Flash, shake and the ending run on real time.
	var real := delta
	if not _end_beat.is_empty():
		_end_beat["t"] = float(_end_beat["t"]) + real
	var ts := get_time_scale()
	if _slowmo_t > 0.0:
		_slowmo_t = maxf(0.0, _slowmo_t - real)
	delta *= ts
	_fx.time_scale = ts
	_pfx.time_scale = ts
	_ground_assets.time_scale = ts
	_time += delta
	for i in range(_speed_trails.size() - 1, -1, -1):
		_speed_trails[i]["t"] = float(_speed_trails[i]["t"]) + delta
		if float(_speed_trails[i]["t"]) >= SPEED_TRAIL_LIFE:
			_speed_trails.remove_at(i)
	_sync_units(delta)
	_sync_story()
	_gym.sync(delta)
	_flush_periodic_totals()
	if not _cue_pending.is_empty():
		_flush_sfx_cues()
	_ground.track(_views, _sim_terrain(), delta, is_low_effects())
	_terrain.ambient = not is_low_effects()
	if OS.has_feature("web") and _time >= _sprite_trim_at + 5.0 and sprites != null:
		_sprite_trim_at = _time
		var active_sprite_sets: Array = []
		for v in _views.values():
			if v.visible and v.sprites != null and not active_sprite_sets.has(v.sprites):
				active_sprite_sets.append(v.sprites)
		sprites.trim_inactive_animations(active_sprite_sets)
	_sync_telegraphs(delta)
	_sync_barrels(delta)
	_identity.sync(delta, sim)
	_track_projectiles(delta)
	_sample_projectile_paths()
	_sample_sky_wakes()
	var dens := _density_override if _density_override > 0.0 else (CROWDED_DENSITY if _crowded() else 1.0)
	_fx.density = dens
	_pfx.density = dens
	_ground_assets.density = dens
	# Fallback for a missed terrain event.
	var t := _sim_terrain()
	if t != _terrain.get_terrain():
		_terrain.set_terrain(t, true)
	var i := 0
	while i < _ghosts.size():
		var g: Dictionary = _ghosts[i]
		g["t"] = float(g["t"]) + delta
		if float(g["t"]) >= float(g.get("life", GHOST_LIFE)):
			_ghosts.remove_at(i)
		else:
			i += 1
	i = 0
	while i < _texts.size():
		var tx: Dictionary = _texts[i]
		tx["t"] = float(tx["t"]) + delta
		if float(tx["t"]) >= float(tx["life"]):
			_texts.remove_at(i)
		else:
			i += 1
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - real)
	_tick_camera(real)
	_apply_world_transform()
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - real)
	_flash_node.queue_redraw()
	_units_layer.queue_redraw()
	_overlay.queue_redraw()


func _sync_units(delta: float) -> void:
	var units = sim.get("units")
	if not (units is Dictionary):
		return
	var effects: Variant = sim.get("ultimate_effects")
	var attack_poses := {}
	if effects is Array:
		for effect in effects:
			if effect is Dictionary and effect.get("pattern") == "sky_flight":
				attack_poses[effect["owner_id"]] = true
	for uid in units:
		var u = units[uid]
		var on_field: bool = u.is_on_field()
		var v = _views.get(uid)
		if v == null:
			if not on_field:
				continue
			v = _ensure_view(str(uid))
			if v == null:
				continue
		var was_visible: bool = v.visible
		var before_pos: Vector2 = v.position
		v.update(delta, u, on_field and attack_poses.has(uid))
		if on_field and was_visible and v.faint_time < 0.0 and _is_fast_movement(u):
			_sample_speed_trail(str(uid), v, before_pos, delta)
			var dash_move := str(_ug(u, "current_move_id", ""))
			var travel := before_pos.distance_to(v.position)
			if travel >= 3.0 and travel <= maxf(36.0, 690.0 * delta):
				match dash_move:
					"johto_raikou_extreme_speed":
						_fx.spawn_signature_scene("raikou_ground_surge", before_pos, v.position, 11.0, 0.23, true)
					"adventure_flame_pounce":
						_fx.spawn_signature_scene("pounce_trail", before_pos, v.position, 17.0, 0.36, true)
		v.horn_drill_left = maxf(0.0, v.horn_drill_left - delta) if v.state == "attacking" else 0.0
		v.wing_rush_left = maxf(0.0, v.wing_rush_left - delta)
		if v.state != "attacking":
			v.wing_rush_left = 0.0
		v.hop_height = 0.0
		v.body_drop_press = 0.0
		if v.flame_pounce_left > 0.0 and v.state == "attacking":
			var phase: float = 1.0 - v.flame_pounce_left / UnitView.FLAME_POUNCE_LIFT_TIME
			v.hop_height = 20.0 * sin(PI * phase)
		v.action_scale = 1.0
		v.waterfall_left = maxf(0.0, v.waterfall_left - delta)
		if v.waterfall_left > 0.0:
			v.hop_height = 33.0 * sin(PI * (1.0 - v.waterfall_left / 0.4))
		var appearance: Dictionary = u.identity_state.get("appearance", {}) if "identity_state" in u else {}
		var disguised: bool = v.appearance_sprites != null
		var disguise := str(appearance.get("sprite", ""))
		v.appearance_sprites = sprites.get_sprite_set(disguise, Color.WHITE) if not disguise.is_empty() else null
		if on_field and was_visible and disguised != (v.appearance_sprites != null):
			var center := _body(v, 0.70)
			_fx.spawn_signature_scene("ditto_disguise", center, center, v.radius, 0.36, true,
				"", Color("eaa8ee") if disguised else Color("d5b9ff"))
		v.breath_active = false
		v.shell_active = false
		if effects is Array:
			for effect in effects:
				if not effect is Dictionary:
					continue
				if effect.get("pattern") == "breath" and effect.get("owner_id") == uid and v.state == "recovering":
					v.breath_active = true
				if effect.get("pattern") == "shell_spin" and effect.get("owner_id") == uid and v.state == "recovering":
					v.shell_active = true
				if _move(str(effect.get("move_id", ""))).get("pulse_fx") == "psychic_lift" and not sim.same_team(v.side, str(effect["side"])):
					if Vector2(u.position).distance_to(_vec(effect["center"])) <= float(effect["radius"]) + float(u.radius):
						var ratio := float(effect["age"]) / float(effect["duration"])
						var lift := smoothstep(0.04, 0.55, ratio) * (1.0 - smoothstep(0.83, 1.0, ratio))
						v.hop_height = maxf(v.hop_height, 40.0 * lift)
				if effect.get("pattern") == "body_drop" and effect.get("owner_id") == uid:
					var age := float(effect["age"])
					v.action_scale = 1.0 + 0.56 * smoothstep(0.0, 0.22, age) * (1.0 - smoothstep(0.79, 0.98, age))
					var flight := clampf((age - 0.22) / 0.55, 0.0, 1.0)
					v.hop_height = 94.0 * sin(PI * flight)
					if age >= 0.77 and v.hop_height <= 1.0:
						v.body_drop_press = (1.0 - smoothstep(0.77, 0.95, age)) * 0.20
					break
				if effect.get("pattern") == "toss" and str(uid) in [str(effect.get("owner_id", "")), str(effect.get("grabbed_id", ""))]:
					v.hop_height = _toss_height(effect, str(uid))
					break
				if effect.get("pattern") == "quake" and str(effect.get("owner_id", "")) == str(uid):
					var interval := maxf(0.1, float(effect.get("interval", 0.9)))
					var phase := fposmod(float(effect.get("age", 0.0)), interval) / interval
					v.hop_height = 11.0 if bool(effect.get("continuous_travel", false)) else 30.0 * sin(PI * phase)
					break
		if v.hop_height <= 0.0 and str(_end_beat.get("outcome", "")) == "victory" and (_end_beat["winners"] as Array).has(uid):
			v.hop_height = _victory_hop(float(_end_beat["t"]))
		v.visible = on_field or (v.faint_time >= 0.0 and v.alive_view)
		if on_field and not was_visible:
			_queue_sprite_prewarm(v)


func _is_fast_movement(u) -> bool:
	var velocity := _vec(_ug(u, "velocity", Vector2.ZERO))
	if velocity.length_squared() < SPEED_TRAIL_MIN * SPEED_TRAIL_MIN:
		return false
	var identity: Dictionary = _ug(u, "identity_state", {})
	var displacement: Dictionary = identity.get("motion", {})
	if not displacement.is_empty():
		return displacement.get("kind", "") == "self_dash" and float(displacement.get("t", 0.0)) > 0.0
	return str(_ug(u, "state", "")) == "attacking" and str(_move(str(_ug(u, "current_move_id", ""))).get("kind", "")) == "dash"


func _sample_speed_trail(uid: String, v, before_pos: Vector2, delta: float) -> void:
	if delta <= 0.0 or is_low_effects() or v.enter_hold > 0.0 or v.enter_timer > 0.0:
		return
	var distance: float = before_pos.distance_to(v.position)
	# A late network snapshot or swap must never leave a streak across the arena.
	if distance < SPEED_TRAIL_DISPLAY_MIN * delta or distance > maxf(36.0, 600.0 * delta):
		return
	if _time - float(_last_speed_trail.get(uid, -10.0)) < SPEED_TRAIL_SAMPLE:
		return
	var tex: Texture2D = v.current_texture()
	if tex == null:
		return
	var rect: Rect2 = v.posed_rect(tex, v.current_scale())
	rect.position += before_pos - v.position
	_speed_trails.append({"tex": tex, "rect": rect, "t": 0.0, "color": Color.WHITE.lerp(_side_color(v.side), 0.45)})
	if _speed_trails.size() > SPEED_TRAIL_MAX:
		_speed_trails.remove_at(0)
	_last_speed_trail[uid] = _time


# The simulation is authoritative. The local copy keeps countdowns smooth between snapshots and still has the area
# when the resolve event arrives.
func _sync_telegraphs(delta: float) -> void:
	var present: Dictionary = {}
	var tgs = sim.get("telegraphs")
	if tgs is Array:
		for t in tgs:
			if not (t is Dictionary):
				continue
			var td: Dictionary = t
			var id: String = str(td.get("id", ""))
			present[id] = true
			var tl: float = float(td.get("time_left", 0.0))
			if not _tele.has(id):
				_tele[id] = {"data": td.duplicate(), "time_left": tl, "sim_tl": tl, "seen": true, "gone": false, "gone_t": 0.0}
				continue
			var e: Dictionary = _tele[id]
			e["seen"] = true
			e["gone"] = false
			if not is_equal_approx(tl, float(e["sim_tl"])):
				e["sim_tl"] = tl
				e["time_left"] = tl
				e["data"] = td.duplicate()
			else:
				e["time_left"] = float(e["time_left"]) - delta
	for id in _tele.keys():
		var e: Dictionary = _tele[id]
		if present.has(id):
			continue
		e["time_left"] = float(e["time_left"]) - delta
		if bool(e["seen"]):
			e["gone"] = true
			e["gone_t"] = float(e["gone_t"]) + delta
			if float(e["gone_t"]) > 1.0:
				_tele.erase(id)
		elif float(e["time_left"]) < -0.4:
			_tele.erase(id)


func _track_projectiles(delta: float) -> void:
	if not remote_mode:
		return
	var projs = sim.get("projectiles")
	var present: Dictionary = {}
	if projs is Array:
		for p in projs:
			if not (p is Dictionary):
				continue
			var pd: Dictionary = p
			var id: String = str(pd.get("id", ""))
			present[id] = true
			var pos: Vector2 = _vec(pd.get("position", Vector2.ZERO))
			var tr: Dictionary = _proj_track.get(id, {})
			if tr.is_empty() or not (tr["pos"] as Vector2).is_equal_approx(pos):
				_proj_track[id] = {"pos": pos, "age": 0.0}
			else:
				tr["age"] = float(tr["age"]) + delta
	for id in _proj_track.keys():
		if not present.has(id):
			_proj_track.erase(id)


func _projectile_world_pos(pd: Dictionary) -> Vector2:
	var pos: Vector2 = _vec(pd.get("position", Vector2.ZERO))
	if not remote_mode or (pd.get("pattern") == "fox_fire" and float(pd.get("age", 0.0)) < 0.14):
		return pos
	var tr: Dictionary = _proj_track.get(str(pd.get("id", "")), {})
	if tr.is_empty():
		return pos
	var vel: Vector2 = _vec(pd.get("velocity", Vector2.ZERO))
	var age: float = minf(float(tr["age"]), EXTRAPOLATE_MAX)
	var step := vel * age
	if pd.has("travel_left"):
		var left: float = maxf(0.0, float(pd["travel_left"]))
		if step.length() > left:
			step = step.normalized() * left
	return pos + step


func _sample_sky_wakes() -> void:
	var active := {}
	var effects: Variant = sim.get("ultimate_effects")
	if effects is Array:
		for effect: Dictionary in effects:
			if effect["pattern"] != "sky_flight":
				continue
			var uid := str(effect["owner_id"])
			var actor = _views.get(uid)
			if actor == null or not actor.visible:
				continue
			active[uid] = true
			var points: PackedVector2Array = _sky_wakes.get(uid, PackedVector2Array())
			var point := _body(actor)
			if not points.is_empty() and point.distance_to(points[-1]) > 65.0:
				points.clear()
			if points.is_empty() or point.distance_to(points[-1]) >= 9.0:
				points.append(point)
				if points.size() > 17:
					points.remove_at(0)
			_sky_wakes[uid] = points
	for uid in _sky_wakes.keys():
		if not active.has(uid):
			_sky_wakes.erase(uid)


func _sample_projectile_paths() -> void:
	var low := is_low_effects()
	var projs = sim.get("projectiles")
	var present := {}
	if projs is Array:
		for projectile in projs:
			if not (projectile is Dictionary):
				continue
			var pd: Dictionary = projectile
			if low and not str(pd.get("pattern", "")) in ["homing", "curve", "return", "ricochet"] and not pd.get("split_child", false) and not pd.get("split_center", false):
				continue
			var id: String = str(pd.get("id", ""))
			if id == "":
				continue
			present[id] = true
			var pos: Vector2 = to_display(_projectile_world_pos(pd))
			var path: Array = _projectile_paths.get(id, [])
			if path.is_empty() or pos.distance_to(path.back()) > PROJECTILE_PATH_MAX_STEP:
				path = [pos]
			elif pos.distance_to(path.back()) >= 2.0:
				path.append(pos)
				if path.size() > PROJECTILE_PATH_POINTS:
					path.remove_at(0)
			_projectile_paths[id] = path
	for id in _projectile_paths.keys():
		if not present.has(id):
			_projectile_paths.erase(id)


# --- Combat events ---

func _on_projectile_ended(ev: Dictionary) -> void:
	var body_k := _body_vfx_scale(_views.get(str(ev.get("owner_id", ""))))
	var pos: Vector2 = to_display(_vec(ev.get("position", Vector2.ZERO))) + Vector2(0, -BODY_HEIGHT * body_k)
	var reason: String = str(ev.get("reason", "unit" if bool(ev.get("hit", false)) else "range"))
	var move_id := str(ev.get("move_id", ""))
	var col := _move_color(move_id)
	if _move(move_id).get("impact_fx") == "coin_scatter" and reason in ["unit", "barrel", "range", "bounds", "obstacle"]:
		var ground := to_display(_vec(ev["position"]))
		var axis := dir_to_display(_vec(ev.get("velocity", Vector2.RIGHT))).normalized()
		_fx.spawn_signature_scene("coin_scatter", ground, ground + axis * 24.0, 32.0, 0.54, true)
		return
	if move_id == "adventure_ferry_wake" and reason in ["unit", "barrel", "range", "bounds", "obstacle", "clash"]:
		var ground := to_display(_vec(ev["position"]))
		var axis := dir_to_display(_vec(ev.get("velocity", Vector2.UP))).normalized()
		var half_width := float(ev.get("hit_radius", 42.0))
		_fx.spawn_signature_scene("wake_break", ground, ground + axis * 25.0, half_width, 0.72, true)
		var trail_from := to_display(_vec(ev["trail_from"])) if ev.has("trail_from") else ground - axis * 35.0
		_ground.wake(trail_from, ground, half_width)
		return
	match reason:
		"cut":
			_fx.spawn_sparks(pos, col.lightened(0.48), 4, 24.0, 0.16)
		"clash", "returned", "split":
			pass
		"unit":
			if _move(move_id).get("kind", "") == "signature":
				_fx.spawn_sparks(pos, col, 9, (41.0 if not is_low_effects() else 31.0) * body_k, 0.32)
			else:
				_fx.spawn_sparks(pos, col, 3, 17.0 * body_k, 0.15)
		"barrel":
			# Wood chips; barrel_damaged handles the barrel's own flash.
			_fx.spawn_sparks(pos, WOOD.lightened(0.3), 7, 24.0, 0.25)
		"obstacle", "bounds":
			_fx.spawn_sparks(pos, Color(0.85, 0.8, 0.7), 6, 22.0, 0.25)
			_ground.impact(pos + Vector2(0, BODY_HEIGHT * 0.6), body_k)
		_:
			_fx.spawn_sparks(pos, Color(col, 0.65), 2, 9.0, 0.13)


func _show_special_evasion_move(ev: Dictionary) -> bool:
	var move_id := str(ev.get("move_id", ""))
	var water := move_id == "adventure_current_step"
	if not water and move_id != "adventure_hoenn_wing_crossing":
		return false
	var start := to_display(_vec(ev["from"]))
	var end := to_display(_vec(ev["to"]))
	var distance := start.distance_to(end)
	if distance > 2.0:
		var actor = _views.get(str(ev["unit_id"]))
		var width: float = actor.radius * 0.83 if actor != null else 18.0
		var life := maxf(0.29, float(ev.get("duration", 0.11)) + 0.23)
		_fx.spawn_signature_scene("water_sidestep" if water else "redwing_sidestep", start, end, width, life, true)
	return true


func _show_skill_dodge_confirmation(ev: Dictionary) -> void:
	var mid := str(ev["move_id"])
	if mid not in ["adventure_current_step", "adventure_hoenn_wing_crossing", "adventure_prism_step", "adventure_shadow_slip"]:
		return
	var mark := to_display(_vec(ev["position"]))
	var direction := dir_to_display(_vec(ev["direction"]))
	if direction.is_zero_approx():
		direction = Vector2.RIGHT
	var landing := to_display(_vec(ev["landing"]))
	match mid:
		"adventure_prism_step":
			var height := Vector2(0.0, BODY_HEIGHT)
			_fx.spawn_signature_scene("prism_decoy", mark - height, mark + direction * 25.0 - height, 21.0, 0.33, true)
			_fx.spawn_signature_scene("prism_spoons", landing - height, landing + direction * 16.0 - height, 21.0, 0.31, true)
		"adventure_shadow_slip":
			_fx.spawn_signature_scene("shadow_gap", mark, mark + direction * 22.0, 22.0, 0.42, true)
			_fx.spawn_signature_scene("shadow_rise", landing, landing + direction * 22.0, 22.0, 0.33, true)
		_:
			_fx.spawn_signature_scene("water_dodge_trace" if mid == "adventure_current_step" else "redwing_gap",
				mark, mark + direction * 28.0, 22.0, 0.39, true)


func _show_pattern_collision(ev: Dictionary) -> void:
	var kind := str(ev["type"])
	var ground := to_display(_vec(ev["position"]))
	var point := ground + Vector2(0, -BODY_HEIGHT)
	var color := _move_color(str(ev["move_id"]))
	if kind == "projectile_split":
		var heading := dir_to_display(_vec(ev["direction"]))
		if ev.get("move_id") == "adventure_wing_conductor":
			_fx.spawn_signature_scene("electric_wing_split", point, point + heading * 30.0, 45.0, 0.32, true)
			return
		if ev.get("move_id") == "adventure_ferry_wake":
			_fx.spawn_signature_scene("ferry_split", ground, ground + heading * 25.0, 34.0, 0.49, true)
			return
		_fx.spawn_fan(point, heading, 0.65, 2, 23.0, color.lightened(0.45), 0.16)
		_fx.spawn_sparks(point, color, 5, 21.0, 0.20)
		return
	if kind == "beam_clash":
		var hold := float(ev.get("hold", AttackPatterns.BEAM_CLASH_HOLD))
		var axis := dir_to_display(_vec(ev.get("direction", Vector2.RIGHT)))
		var caster = _views.get(str(ev.get("caster_id", "")))
		var reply = _views.get(str(ev.get("reply_id", "")))
		if caster != null and reply != null:
			point = ground - Vector2(0, (caster.head_height() + reply.head_height()) * 0.38)
		var contact_life := minf(0.20, hold) if ev.has("clash_id") else hold
		_fx.spawn_clash_contact(point, axis, color, _move_color(str(ev["reply_move_id"])), contact_life, 1.9 if ev.has("caster_id") else 1.7, true)
		var endpoints: Array[Vector2] = []
		for key in ["caster_position", "reply_position"]:
			if ev.has(key):
				endpoints.append(to_display(_vec(ev[key])))
		_camera_interaction(ground, 3, hold + 0.09, endpoints)
		if ev.has("caster_id") and ev.has("reply_id"):
			_beam_locks.append({"event": ev.duplicate(), "start": _time, "end": _time + hold})
			for fighter in [caster, reply]:
				if fighter != null:
					fighter.hold_clash_pose(hold)
		return
	if kind == "projectile_deflected":
		var id := str(ev["projectile_id"])
		_proj_track.erase(id)
		_projectile_paths.erase(id)
		var heading := dir_to_display(_vec(ev["direction"]))
		var tint := _side_color(str(ev.get("side", ""))).lightened(0.35)
		if ev.get("move_id") == "adventure_elastic_snap":
			_fx.spawn_signature_scene("elastic_deflect", point, point + heading * 32.0, 23.0, 0.31, true, "", tint)
			return
		_fx.spawn_hit_arc(point, heading, 29.0, 5.5, tint, 0.25, false)
		_fx.spawn_streak(point, point + heading * 57.0, tint.lightened(0.30), 0.26)
		_fx.spawn_sparks(point, tint, 8, 40.0, 0.23)
		return
	if kind == "projectile_ricochet":
		var direction := dir_to_display(_vec(ev.get("direction", Vector2.RIGHT)))
		if ev.get("move_id") == "adventure_thunderbank":
			point += direction * 7.0
			_fx.spawn_signature_scene("thunderbank_contact", point, point + direction * 40.0, 32.0, 0.43, true)
			return
		if ev.get("move_id") == "adventure_ricochet_icicle":
			_fx.spawn_signature_scene("ice_wall_turn", point, point + direction * 28.0, 22.0, 0.37, true)
			return
		_fx.spawn_sparks(point, color.lightened(0.6), 5, 23.0, 0.16)
		_fx.spawn_streak(point, point + direction * 34.0, color.lightened(0.35), 0.21)
		return
	if ev.has("wind_projectile_id"):
		var direction := dir_to_display(_vec(ev["direction"]))
		var id := str(ev["wind_projectile_id"])
		_wind_wall_dents[id] = {"flank": float(ev["wind_offset"]), "until": _time + 0.22}
		_fx.spawn_signature_scene("wind_shot_break", point, point + direction * 27.0, 22.0, 0.37, true)
		return
	var strong := bool(ev.get("heavy", false))
	var size := 1.25 if strong else 1.0
	_fx.spawn_sparks(point, color.lightened(0.5), 7, 30.0 * size, 0.28)
	_fx.spawn_ring(point, 3.0, 25.0 * size, Color.WHITE, 3.0 * size, 0.23)
	var reply := _move_color(str(ev["reply_move_id"]))
	_fx.spawn_ring(point, 7.0, 34.0 * size, color.lerp(reply, 0.5), 4.0, 0.30)


func _on_attack_pattern_warning(ev: Dictionary) -> void:
	var id := str(ev["id"])
	if not _tele.has(id):
		var life := float(ev["windup"])
		_tele[id] = {"data": ev.duplicate(), "time_left": life, "sim_tl": life,
			"seen": false, "gone": false, "gone_t": 0.0}
	if ev.get("dash_trail", false) and ev.get("move_id") == "hoenn_leaf_dash":
		var at := to_display(_vec(ev["origin"]))
		var axis := dir_to_display(_vec(ev["direction"]))
		_fx.spawn_signature_scene("leaf_trail_wait", at, at + axis * float(ev["length"]), float(ev["width"]), float(ev["windup"]), false, id)
	if ev.get("dash_trail", false) and ev.get("move_id") == "adventure_hoenn_shear_step":
		var actor = _views.get(str(ev["unit_id"]))
		if actor != null:
			actor.shear_tint_left = 0.28
	if ev["pattern"] == "bomb":
		var owner = _views.get(str(ev["unit_id"]))
		if owner != null:
			owner.on_attack_released(str(ev["move_id"]))


func _show_followup_strike(ev: Dictionary) -> void:
	var owner = _views.get(str(ev["unit_id"]))
	var move_id := str(ev["move_id"])
	if owner != null:
		owner.on_attack_released(move_id)
	var feet := to_display(_vec(ev["origin"]))
	var axis := dir_to_display(_vec(ev["direction"]))
	var from := feet - Vector2(0, BODY_HEIGHT * _body_vfx_scale(owner))
	var contact := to_display(_vec(ev["position"])) - Vector2(0, BODY_HEIGHT)
	match str(ev["style"]):
		"pounce":
			_fx.spawn_prim("speedlines", from - axis * 30.0, contact, Color("ffd68c"),
				{"n": 4, "len": 28.0, "life": 0.19}, 0.9)
			_fx.spawn_hit_arc(contact, axis, 27.0, 4.0, Color("ffe5b6"), 0.23)
		"claw":
			var reach := float(_attack_profile(str(ev["unit_id"]), move_id).get("reach", 96.0))
			_fx.spawn_signature_scene("dragon_claw", from, from + axis * reach, reach, 0.47, true)
		"bite":
			if not bool(ev["hit"]):
				_fx.spawn_signature_scene("jaw", contact, contact + axis * 20.0, 45.0, 0.30, true)
		"kick":
			var firm := bool(ev.get("hit", false))
			var heel := axis.rotated(-0.87)
			if owner != null:
				owner.play_return_kick(heel)
			_fx.spawn_signature_scene("flame_heel" if firm else "flame_heel_air", contact - heel * 31.0, contact + heel * 24.0,
				26.0 if firm else 12.0, 0.41 if firm else 0.23, true)
			if firm:
				_ground.impact(to_display(_vec(ev["position"])), 0.81)
		"flank_sting", "horn_shove", "pouch_reply", "rage_hook", "extra_jab":
			if ev["style"] == "rage_hook":
				if owner != null:
					owner.bear_paw_heat = 0.0
				_fx.spawn_signature_scene("bear_charge_spent", from, contact, 27.0, 0.37, true)
				return
			if ev["style"] == "flank_sting" and move_id == "canon_poison_jab@beedrill":
				_fx.spawn_signature_scene("bee_needle", from, contact, 16.0, 0.27, true, "", Color("f3a7f6"))
				return
			var pierce: bool = ev["style"] in ["flank_sting", "horn_shove"]
			var heavy: bool = ev["style"] in ["horn_shove", "rage_hook"]
			_fx.spawn_signature_scene("pierce_trail" if pierce else "jab_trail", from, contact,
				36.0 if heavy else 23.0, 0.30 if heavy else 0.24, true, "", _move_color(move_id).lightened(0.34))
		"throw_grip":
			if move_id == "adventure_horn_uppercut":
				_fx.spawn_signature_scene("horn_lift", from, contact, 41.0, 0.32, true)
			elif move_id == "adventure_pincer_clamp":
				_fx.spawn_signature_scene("pinsir_clamp", contact, contact + axis * 20.0, 43.0, 0.40, true)
			else:
				_fx.spawn_hit_arc(contact, axis, 22.0, 4.5, Color("ffe09f"), 0.22)
				_fx.spawn_hit_arc(contact, -axis, 22.0, 4.5, Color("ffb881"), 0.22)
		"throw_finish":
			var landing := to_display(_vec(ev["position"]))
			_fx.spawn_streak(from, landing - Vector2(0, BODY_HEIGHT * 0.5), Color("fff2c6"), 0.30)
			_fx.spawn_signature_scene("toss_impact", landing, landing + axis * 24.0, 28.0, 0.42, true)
			_ground.landing(landing, 32.0)


func _show_attack_pattern(ev: Dictionary) -> void:
	var pattern := str(ev.get("pattern", ""))
	if pattern in ["breath", "shell_spin", "orbiting_blades"]:
		return
	_tele.erase(str(ev.get("id", "")))
	var move_id := str(ev["move_id"])
	var col := _move_color(move_id)
	var owner = _views.get(str(ev["unit_id"]))
	if owner != null and (ev["pattern"] != "bomb" or ev.get("field") == "fire_vortex"):
		owner.on_attack_released(move_id)
	if ev.get("field") in ["fire_vortex", "sand_trap"]:
		return
	var feet := to_display(_vec(ev.get("origin", Vector2.ZERO)))
	var height := BODY_HEIGHT * _body_vfx_scale(owner)
	var origin := feet + Vector2(0.0, -height)
	var facing := dir_to_display(_vec(ev.get("direction", Vector2.RIGHT)))
	var shape := str(ev.get("shape", "circle"))
	var reach := float(ev.get("length", 0.0))
	var impact_style := str(_move(move_id).get("impact_fx", ""))
	match move_id:
		"adventure_cross_jabs", "adventure_alternating_jabs":
			var beat := int(ev.get("beat", 0))
			var heavy := bool(ev.get("finisher", false))
			var two_heights := move_id == "adventure_cross_jabs"
			var shoulder := facing.orthogonal() * (13.0 if beat % 2 == 0 else -13.0)
			var height_shift := Vector2(0, -13.0 if two_heights and beat >= 2 else 3.0)
			var start := origin + shoulder + height_shift
			var point := origin + facing * (reach * 0.91) + shoulder * 0.22 + height_shift
			_fx.spawn_signature_scene("jab_beat", start, point, 24.0 if heavy else 14.0,
				0.26 if heavy else 0.20, true, "", Color("ffb979") if heavy else Color("fff0d2"))
			return
		"adventure_water_ribbon":
			var center := to_display(_vec(ev.get("center", ev["origin"])))
			var from: Vector2 = feet if ev.get("finisher", false) else center
			var to: Vector2 = center if ev.get("finisher", false) else feet
			_fx.spawn_signature_scene("ribbon_backsplash" if ev.get("finisher", false) else "ribbon_wet_edge",
				from, to, 26.0, 0.31, true)
		"adventure_tidal_scissors":
			var heavy := bool(ev.get("finisher", false))
			var cross := -1.0 if heavy else 1.0
			var start := origin + facing.orthogonal() * (24.0 * cross)
			_fx.spawn_signature_scene("tidal_scissor_blade", start, origin + facing * reach * 0.91,
				reach * (0.78 if heavy else 0.56), 0.40 if heavy else 0.23, true, "",
				Color("7adde8") if heavy else Color("b5f5fa"))
			return
		"canon_poison_jab@beedrill":
			var second := int(ev.get("beat", 0)) % 2 == 1
			var flank := facing.orthogonal() * (-12.0 if second else 12.0)
			var tint := Color("ffacd4") if second else Color("ddc3ff")
			_fx.spawn_signature_scene("bee_needle", origin + flank, origin + facing * reach - flank * 0.23, 11.0, 0.19, true, "", tint)
			return
		"adventure_leek_riposte":
			var width := float(ev["half_angle"])
			_fx.spawn_attack_sweep(origin, facing, reach, width, Color("c4f794"), false, true)
			_fx.spawn_signature_scene("leek_edge", origin, origin + facing * reach, 15.0, 0.28, true)
			return
		"adventure_gravity_crush":
			_fx.spawn_signature_scene("gravity_ring_uncoil", feet, feet + facing * 20.0, float(ev["radius"]), 0.43, true)
			return
		"adventure_elastic_snap":
			if owner != null:
				owner.stretch_elastic(facing)
			_fx.spawn_signature_scene("elastic_whip", origin, origin + facing * reach * 0.92, 15.0, 0.34, true)
			return
		"johto_skarmory_steel_wing":
			_fx.spawn_steel_wing(origin, facing, reach, float(ev["half_angle"]))
			return
		"johto_skarmory_body_press":
			_fx.spawn_signature_scene("steel_chest_press", origin, origin + facing * reach, float(ev["width"]), 0.40, true)
			return
		"adventure_dread_seal":
			var at := to_display(_vec(ev["center"]))
			_fx.spawn_signature_scene("dread_fold", at, at, float(ev["radius"]), 0.45, true)
			return
	if ev.get("dash_trail", false) and move_id == "hoenn_leaf_dash":
		_fx.spawn_signature_scene("leaf_trail_rip", feet, feet + facing * reach, float(ev["width"]), 0.43, true)
		return
	if move_id == "adventure_hoenn_shear_step" and ev.get("dash_trail", false):
		_fx.spawn_signature_scene("shear_open", feet, feet + facing * reach, float(ev["width"]), 0.38, true)
		return
	if move_id == "hoenn_crust_claw":
		_fx.spawn_crust_sweep(origin, facing, reach, float(ev["half_angle"]))
		return
	if move_id == "adventure_gravity_crush":
		_fx.spawn_signature_scene("gravity_release", feet, feet + facing, reach, 0.40, true)
		return
	if move_id == "johto_celebi_ancient_power" and pattern == "dart":
		_fx.spawn_sparks(origin, Color("b0e9d8"), 5, 16.0, 0.22)
		return
	if ev.has("lob_spacing"):
		var radius := float(ev["radius"])
		for world_point in AttackPatterns.rock_lob_points(ev):
			var landing := to_display(world_point)
			_fx.spawn_signature_scene("rock_lob_land", landing, landing + facing * 18.0, radius, 0.46, true)
		return
	match impact_style:
		"stone_barricade":
			_fx.spawn_signature_scene("stone_barricade", feet, feet + facing * reach, reach, 0.40, true)
			return
		"paws_stomp":
			var paw := feet + facing * minf(17.0, reach * 0.34)
			_fx.spawn_signature_scene("paws_stomp", paw, paw + facing * 24.0, reach, 0.48, true)
			_ground.landing(paw, 23.0)
			return
		"downward_hammer":
			var target = _views.get(str(owner.windup_target_id)) if owner != null else null
			var point := feet + facing * (reach * 0.63)
			if target != null and AttackPatterns.cone_depth({"origin": feet, "direction": facing, "length": reach,
					"half_angle": ev["half_angle"]}, target.position, target.radius) > 0.0:
				point = target.position
			_fx.spawn_signature_scene("downward_hammer", point, point + facing * 26.0, 42.0, 0.39, true)
			_ground.impact(point, 0.90)
			return
	if move_id == "hoenn_pressure_rain":
		_fx.spawn_signature_scene("rain_band", feet, feet + facing * reach, float(ev["width"]), 0.49, true)
		return
	if shape == "rect":
		var width := float(ev["width"])
		_fx.spawn_signature_scene("plate_sweep", feet, feet + facing * reach, width, 0.39, true)
		return
	if impact_style == "crush_jaw" and move_id in ["hoenn_jaw_sweep", "adventure_hoenn_jaw_grapple"]:
		var target = _views.get(str(owner.windup_target_id)) if owner != null else null
		var contact := origin + facing * reach * 0.70
		var sweep := {"origin": feet, "direction": facing, "length": reach, "half_angle": ev["half_angle"]}
		if target != null and AttackPatterns.cone_depth(sweep, target.position, target.radius) > 0.0:
			contact = _body(target)
		if move_id == "hoenn_jaw_sweep":
			_fx.spawn_signature_scene("mawile_sweep", origin, contact, 43.0, 0.31, true)
		else:
			_fx.spawn_signature_scene("mawile_bite", contact, contact + facing * 20.0, 43.0, 0.51, true)
		return
	if impact_style == "sky_talons":
		_fx.spawn_signature_scene("sky_talons", origin, origin + facing * reach, float(ev["width"]), 0.49, true)
		return
	if impact_style == "fault_lock":
		_ground.fissure(feet + facing * reach * 0.32, facing, reach * 0.72)
		return
	if move_id == "hoenn_spore_patch" and ev.get("spore_pop", false):
		return
	if pattern == "ribbon":
		var tip := feet + facing * reach
		var returning := bool(ev.get("finisher", false))
		_fx.spawn_signature_scene("water_shear", tip if returning else feet, feet if returning else tip,
			34.0, 0.49 if returning else 0.42, true, "", Color("a4f7ff") if returning else Color("41ade7"))
		_fx.spawn_streak(tip if returning else feet, feet if returning else tip, Color("d1fcff"), 0.30)
		return
	if pattern == "dart" and move_id == "johto_celebi_ancient_power":
		_fx.spawn_streak(feet, feet + facing * reach, Color("bcfff1"), 0.37)
		_fx.spawn_ring(feet, 7.0, 23.0, Color("a3efda"), 2.0, 0.3)
		return
	if impact_style in ["leek_edge", "rapid_cross", "tidal_scissor", "pincer_snap", "heavy_paw"]:
		var heavy := bool(ev.get("finisher", false)) or impact_style == "heavy_paw"
		var beat := int(ev.get("beat", 0))
		var edge := Color("b9f794") if impact_style == "leek_edge" else (Color("a9f4ff") if impact_style == "tidal_scissor" else col)
		var half := float(ev.get("half_angle", 0.82))
		if impact_style == "pincer_snap":
			for j in [-1.0, 1.0]:
				_fx.spawn_hit_arc(origin + facing * reach * 0.71 + facing.orthogonal() * float(j) * 15.0, facing.rotated(float(j) * 0.57), 19.0, 3.2, edge.lightened(0.37), 0.24)
		else:
			_fx.spawn_attack_sweep(origin, facing, reach, half if shape != "line" else 0.58, edge, heavy, beat % 2 == 1)
		if heavy:
			_fx.spawn_sparks(origin + facing * reach * 0.72, edge.lightened(0.45), 7, 27.0, 0.26)
		return

	if move_id == "johto_steelix_iron_tail":
		_fx.spawn_signature_scene("steelix_tail", origin, origin + facing * reach, reach, 0.43, true)
		return
	if impact_style == "head_rush":
		var heavy := bool(ev.get("finisher", false))
		var head := origin - Vector2(0.0, height * 0.44) + facing * 10.0
		_fx.spawn_signature_scene("headbutt", head, head + facing * reach * (0.72 if heavy else 0.58),
			29.0 if heavy else 22.0, 0.27 if heavy else 0.21, true)
		return
	if impact_style == "short_throw":
		if move_id == "adventure_pincer_clamp":
			_fx.spawn_signature_scene("pinsir_clamp", origin + facing * reach * 0.64,
				origin + facing * (reach * 0.64 + 19.0), 34.0, 0.19, true)
		else:
			_fx.spawn_hit_arc(origin + facing * 26.0, facing, 19.0, 3.0, Color("ffe0a8"), 0.21)
		return
	if impact_style == "low_sweep":
		var heavy := bool(ev.get("finisher", false))
		var point := feet + facing * reach * 0.68
		_fx.spawn_attack_sweep(feet - Vector2(0.0, 5.0), facing, reach, 0.81, col, heavy, heavy)
		if heavy:
			_ground.impact(point, 0.72)
		return
	if impact_style in ["boxing_jab", "tandem_jab", "throw_fist", "needle_jab", "horn_drive", "steel_feathers", "plate_slam"] and pattern in AttackPatterns.CONTACT:
		var phase := int(ev.get("beat", 0))
		var heavy := bool(ev.get("finisher", false))
		var side := facing.orthogonal() * (9.0 if phase % 2 == 0 else -9.0) if pattern == "combo" else Vector2.ZERO
		var style := "jab_trail" if impact_style in ["boxing_jab", "tandem_jab", "throw_fist"] else "steel_gust" if impact_style == "steel_feathers" else "pierce_trail"
		var contact := origin + facing * reach + side
		_fx.spawn_signature_scene(style, origin + side, contact, reach * (0.55 if heavy else 0.38), 0.28 if heavy else 0.19, true, "", col)
		return
	if pattern == "tail_wave":
		_fx.spawn_signature_scene("tail_crash", feet, feet + facing * reach * float(ev["half_angle"]), reach, 0.52, true)
		_ground.impact(feet + facing * reach * 0.68, reach / 82.0)
		return
	if pattern == "body_drop":
		var landing := to_display(_vec(ev["center"]))
		_fx.spawn_signature_scene("body_impact", landing, landing + facing * 30.0, float(ev["radius"]), 0.46, true, "", Color("eeb984"))
		_ground.landing(landing, float(ev["radius"]))
		_camera_signature_impact(landing, [feet])
		return
	if pattern == "rebound_combo":
		var last := bool(ev.get("finisher", false))
		var across := facing.orthogonal() * (1.0 if int(ev.get("beat", 0)) % 2 == 0 else -1.0)
		_fx.spawn_signature_scene("furret_footwork", feet - across * 17.0, feet + across * 22.0,
			22.0 if last else 13.0, 0.27 if last else 0.21, true, "",
			Color("ffd39e") if last else Color("ecdbad"))
		return
	if pattern == "copy_echo":
		var point := to_display(_vec(ev.get("center", ev["origin"])))
		_fx.spawn_attack_sweep(origin, origin.direction_to(point - Vector2(0, height)), 49.0, 0.95, col, bool(ev.get("finisher", false)), int(ev.get("beat", 0)) % 2 == 1)
		return
	if move_id == "canon_dragon_claw@dragonite" and pattern == "cleave":
		_fx.spawn_signature_scene("dragon_claw", origin, origin + facing * reach, reach, 0.49, true, "", Color("9a7bfc"))
		return
	if move_id == "johto_espeon_dazzling_gleam" and shape == "cone":
		var gem := _beam_muzzle(owner, feet, facing)
		_fx.spawn_signature_scene("espeon_gem_flash", gem, gem + facing * 17.0, 12.0, 0.23, true)
		_fx.spawn_attack_sweep(feet - Vector2(0.0, height * 0.52), facing, reach,
			float(ev["half_angle"]), Color("ffc3ea"))
		return
	if move_id == "adventure_tail_rake":
		_fx.spawn_signature_scene("water_dash", origin, origin + facing * reach, 45.0, 0.39, true)
	if ev["pattern"] == "beam":
		if ev.get("clash_retreat", false):
			return
		var hold := float(ev.get("clash_hold", 0.0))
		var tip := origin + facing * reach
		if hold > 0.0:
			tip = to_display(_vec(ev["clash_point"])) - Vector2(0, BODY_HEIGHT)
		if hold <= 0.0 and move_id == "hoenn_wing_laser":
			origin = _beam_muzzle(owner, feet, facing)
			tip = feet + facing * reach - Vector2(0, feet.y - origin.y)
			_fx.spawn_signature_scene("latios_slice", origin, tip, float(ev["width"]), 0.24, true)
		elif hold <= 0.0 and move_id in ["johto_misdreavus_psybeam", "johto_suicune_aurora_beam"]:
			origin = _beam_muzzle(owner, feet, facing)
			var ray := "phantom_ray" if move_id == "johto_misdreavus_psybeam" else "aurora_ray"
			_fx.spawn_signature_scene(ray, origin, tip, float(ev["width"]), 0.40, true)
		elif hold <= 0.0 and move_id in ["canon_dragon_breath@gyarados", "canon_dragon_breath@dragonair", "johto_steelix_dragon_breath"]:
			origin = _beam_muzzle(owner, feet, facing)
			tip = origin + facing * maxf(0.0, reach - (owner.radius * 0.32 if owner != null else 0.0))
			_fx.spawn_signature_scene("dragon_breath", origin, tip, float(ev["width"]), 0.46, true, "", col)
		else:
			var zap := 0.26 if move_id == "curated_lapras_ice_beam" else 0.43
			_fx.spawn_move_choreography("beam", origin, tip, col, float(ev["width"]) / 25.0, hold if hold > 0.0 else zap, hold > 0.0)
		_fx.spawn_sparks(origin, col.lightened(0.5), 8, 36.0, 0.28)
	elif ev["pattern"] == "bomb":
		var center := to_display(_vec(ev["center"]))
		var radius := float(ev["radius"])
		if move_id == "adventure_time_seed":
			_fx.spawn_signature_scene("time_seed_bloom", center, center, radius, 0.39, true)
			return
		_fx.spawn_sparks(center + Vector2(0.0, -height * 0.5), col, 13, radius * 1.35, 0.36)
		_fx.spawn_elemental_impact(str(_move(move_id).get("type", "normal")), center, col, radius / 33.0, 0.37)
		_ground.impact(center, radius / 40.0)
	elif shape == "line":
		_fx.spawn_prim("speedlines", origin, origin + facing * reach, col.lightened(0.42),
			{"n": 5, "len": reach * 0.65, "life": 0.20}, 1.0)
		_fx.spawn_streak(origin, origin + facing * reach, col, 0.28)
	elif shape == "circle":
		_fx.spawn_attack_sweep(origin, facing, reach, 1.05, col)
		_fx.spawn_attack_sweep(origin, -facing, reach, 1.05, col)
	else:
		var finisher := bool(ev.get("finisher", false))
		var beat := int(ev.get("beat", 0))
		_fx.spawn_attack_sweep(origin, facing, reach, float(ev["half_angle"]), col, finisher, beat % 2 == 1)
		if finisher:
			var tip := origin + facing * reach * 0.76
			_fx.spawn_sparks(tip, col.lightened(0.56), 5, 22.0, 0.21)


func _show_whiff(v, at: Vector2, ev: Dictionary) -> void:
	var recovery := float(ev.get("recovery", 0.0))
	_spawn_key("battle.fx.miss", {}, at + Vector2(0, -v.head_height()), Color("e3d8c8"), 29.0,
		clampf(recovery, 0.38, 0.70))
	if recovery > 0.0:
		v.recovery_cue_total = recovery
		v.recovery_cue_left = recovery


static func is_heavy_hit(ev: Dictionary) -> bool:
	var amount: int = int(ev.get("amount", 0))
	if amount <= 0 or String(ev.get("move_id", "")) == "":
		return false
	return bool(ev.get("critical", false)) or float(amount) / float(maxi(1, int(ev.get("max_hp", 1)))) >= HEAVY_HIT_HP_RATIO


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


func _show_melee_clash(ev: Dictionary) -> void:
	var first = _views.get(str(ev.get("unit_id", "")))
	var reply = _views.get(str(ev.get("target_id", "")))
	if first == null or reply == null:
		return
	var center := to_display(_vec(ev.get("position", Vector2.ZERO)))
	var axis := dir_to_display(_vec(ev.get("direction", Vector2.RIGHT))).normalized()
	var impact: Vector2 = center - Vector2(0, (first.body_height() + reply.body_height()) * 0.5)
	var scale := (_body_vfx_scale(first) + _body_vfx_scale(reply)) * 0.5
	var gold := Color("fff0aa")
	var hold := float(ev.get("hold", 0.51))
	var beat := int(ev.get("beat", 1))
	var interval := float(ev.get("beat_seconds", 0.17))
	var first_color := _move_color(str(ev.get("move_id", ""))).lightened(0.25)
	var reply_color := _move_color(str(ev.get("reply_move_id", ""))).lightened(0.25)
	first.play_clash_strike(interval)
	reply.play_clash_strike(interval)
	var tilt := [0.55, -0.78, 0.10]
	var sweep := axis.rotated(float(tilt[clampi(beat - 1, 0, 2)]))
	var size := scale * (1.22 if beat == 3 else 1.0)
	if beat == 1:
		_camera_interaction(center, 2, hold, [first.position, reply.position])
		_spawn_key("battle.fx.clash", {}, impact - Vector2(0, 58.0 * scale), gold, 26.0)
	_fx.spawn_hit_arc(impact, sweep, 31.0 * size, 4.5, first_color, interval, beat % 2 == 0)
	_fx.spawn_hit_arc(impact, -sweep, 31.0 * size, 4.5, reply_color, interval, beat % 2 == 1)
	_fx.spawn_clash_contact(impact, sweep, first_color, reply_color, interval, size * 1.12)


func _clear_clash_presentation(ev: Dictionary) -> void:
	var clash_id := str(ev.get("clash_id", ""))
	_beam_locks = _beam_locks.filter(func(lock): return lock["event"].get("clash_id") != clash_id)
	for key in ["unit_id", "target_id"]:
		var actor = _views.get(str(ev.get(key, "")))
		if actor != null:
			actor.clear_clash_pose()


func _show_clash_result(ev: Dictionary) -> void:
	_clear_clash_presentation(ev)
	var winner = _views.get(str(ev["winner_id"]))
	var loser = _views.get(str(ev["loser_id"]))
	if winner == null or loser == null:
		return
	var axis := dir_to_display(_vec(ev["finish_direction"]))
	var duration := float(ev.get("pose_seconds", 0.49))
	var color := _move_color(str(ev["winner_move_id"])).lightened(0.38)
	var impact := _body(loser)
	var won_beam: bool = ev.get("kind") == "beam"
	var point := to_display(_vec(ev["position"])) - Vector2(0, (winner.head_height() + loser.head_height()) * 0.38)
	if won_beam:
		var muzzle := _beam_muzzle(winner, winner.position, axis)
		_fx.spawn_signature_scene("clash_beam_break", muzzle, impact, 35.0, 0.42, true, "", color)
	else:
		_fx.spawn_signature_scene("clash_blade_break", point, impact + axis * 14.0, 44.0, 0.32, true, "", color)
	_fx.spawn_signature_scene("clash_victory", _body(winner), winner.position, 23.0, duration, true)
	winner.on_clash_won(duration)
	loser.on_clash_lost(duration, axis)
	_camera_interaction(loser.position, 4, 0.31, [winner.position, loser.position])


func _on_damage(ev: Dictionary) -> void:
	if ev.get("move_id") == "hoenn_fault_heave" and int(ev.get("amount", 0)) > 0:
		var locked = _views.get(str(ev.get("target_id", "")))
		if locked != null:
			var point: Vector2 = locked.position
			_fx.spawn_signature_scene("fault_lock", point, point + Vector2.RIGHT * 20.0, 31.0, 0.68, true)
			_ground.landing(point, 26.0)
	if ev.get("move_id") == "johto_misdreavus_psybeam" and int(ev.get("amount", 0)) > 0:
		var target = _views.get(str(ev.get("target_id", "")))
		if target != null:
			var pose: Texture2D = target.current_texture()
			if pose != null:
				var axis := dir_to_display(_vec(ev.get("incoming", Vector2.RIGHT)))
				_fx.spawn_spectral_echo(pose, target.posed_rect(pose, target.current_scale()), axis.orthogonal())
	if int(ev.get("amount", 0)) > 0:
		var braced = _views.get(str(ev.get("target_id", "")))
		if braced != null and braced.shield_move_id == "adventure_den_brace":
			braced.bear_paw_heat = 2.1
	var stop := _start_hit_stop(ev)
	_fx.spawn_hold = stop
	_pfx.spawn_hold = stop
	_show_damage(ev)
	_fx.spawn_hold = 0.0
	_pfx.spawn_hold = 0.0


# Returns the time actually held: the longer of attacker and victim, after the limits in UnitView.
func _start_hit_stop(ev: Dictionary) -> float:
	if is_low_effects():
		return 0.0
	var v = _views.get(str(ev.get("target_id", "")))
	if v == null:
		return 0.0
	if _attack_profile(str(ev.get("source_id", "")), str(ev.get("move_id", ""))).get("kind") in UltimatePatterns.REGULAR_EFFECTS:
		return 0.0
	var t := hit_stop_time(ev, str(_move(str(ev.get("move_id", ""))).get("kind", "")))
	if t <= 0.0:
		return 0.0
	var held: float = v.hit_stop(t)
	var src = _views.get(str(ev.get("source_id", "")))
	if src != null and src != v:
		held = maxf(held, src.hit_stop(t))
	return held


func _show_precise_move_impact(ev: Dictionary, victim, at: Vector2) -> void:
	var direction := dir_to_display(_vec(ev.get("incoming", Vector2.UP)))
	if direction.is_zero_approx():
		direction = Vector2.UP
	match str(ev["move_id"]):
		"hoenn_crust_claw":
			_fx.spawn_signature_scene("crust_impact", at, at + direction * 19.0, 23.0, 0.34, true)
			_ground.impact(victim.position, 0.72)
		"adventure_cinder_feathers":
			_fx.spawn_signature_scene("cinder_split", at, at + direction * 17.0, 17.0, 0.32, true)
		"hoenn_wing_return":
			_fx.spawn_hit_arc(at, direction, 22.0, 2.4, Color("ffb6cc"), 0.22)
		"johto_raikou_extreme_speed":
			_fx.spawn_signature_scene("raikou_strike", at - direction * 20.0, at + direction * 25.0, 17.0, 0.28, true)
		"adventure_hoenn_shear_step":
			_fx.spawn_hit_arc(at, direction, 22.0, 2.1, Color("a6faf1"), 0.21)
		"hoenn_wake_front":
			_fx.spawn_signature_scene("deep_tide_break", victim.position, victim.position + direction * 21.0, 24.0, 0.36, true)
		"canon_water_pulse@blastoise":
			_fx.spawn_signature_scene("pulse_fan_splash", at, at + direction * 21.0, 32.0, 0.36, true)
		"hoenn_flame_kick":
			var fighter = _views.get(str(ev.get("source_id", "")))
			if fighter != null:
				fighter.return_kick_plant = UnitView.RETURN_KICK_TURN_TIME
			var foot: Vector2 = victim.position - direction * victim.radius * 0.85 - Vector2(0, 8)
			_fx.spawn_signature_scene("flame_toe", foot - direction * 23.0, foot + direction * 17.0, 17.0, 0.25, true)
		"johto_skarmory_body_press":
			_fx.spawn_signature_scene("steel_press_hit", at, at + direction * 22.0, 27.0, 0.30, true)
			_ground.impact(victim.position, 0.68)
		"johto_skarmory_steel_wing":
			_fx.spawn_hit_arc(at, direction, 25.0, 3.1, Color("e4fbff"), 0.21)


func _show_damage(ev: Dictionary) -> void:
	var target_id: String = str(ev.get("target_id", ""))
	var v = _ensure_view(target_id)
	if v == null:
		return
	var amount: int = int(ev.get("amount", 0))
	var move_id: String = str(ev.get("move_id", ""))
	if bool(ev.get("periodic", false)):
		_accumulate_periodic(ev, "damage")
		return
	var m := _move(move_id)
	var element := str(m.get("type", "normal"))
	var col: Color = TYPE_COLORS.get(element, Color.WHITE)
	var hit_pos: Vector2 = _body(v)
	var kind: String = str(m.get("kind", ""))
	var source_id := str(ev.get("source_id", ""))
	var src = _views.get(source_id)
	var pattern := str(_attack_profile(source_id, move_id).get("kind", ""))
	if amount > 0 and (move_id in ["adventure_undertow_fang", "johto_feraligatr_crunch"] or m.get("impact_fx") == "fire_jaw"):
		var bite_axis: Vector2 = src.position.direction_to(v.position) if src != null else Vector2.UP
		var heavy_bite: bool = ev.get("followup_style") == "bite"
		var radius := 55.0 if heavy_bite else (48.0 if move_id == "adventure_undertow_fang" else 40.0)
		var entei := move_id == "johto_entei_fire_fang"
		var jaw := "entei_fire_jaw" if entei else ("undertow_jaw" if move_id == "adventure_undertow_fang" else "jaw")
		_fx.spawn_signature_scene(jaw, hit_pos, hit_pos + bite_axis * 20.0,
			45.0 if entei else radius, 0.30 if entei or heavy_bite else 0.26, true)
		if m.get("impact_fx") == "fire_jaw":
			_fx.spawn_sparks(hit_pos, Color("ff992f"), 7, 35.0, 0.29)
		if heavy_bite:
			_fx.spawn_sparks(hit_pos, Color("fff4cf"), 7, 35.0, 0.19)
	var has_sweep := pattern in AttackPatterns.CONTACT
	if pattern in ["wave", "beam", "bomb"]:
		kind = "projectile"
	var contact := kind in AssetVfx.CONTACT_KINDS
	var compact_impact := kind in BASIC_ATTACK_KINDS
	if src != null and not has_sweep and contact:
		src.on_attack_released(move_id)
	# Protect has its own visible barrier ripple, independent of hit decoration.
	if amount <= 0 and (bool(ev.get("protected", ev.get("blocked", false))) or v.protected):
		_on_protect_blocked({"unit_id": target_id})
		return
	if move_id != "":
		var heavy := is_heavy_hit(ev) or str(ev.get("followup_style", "")).ends_with("_clash_finish")
		v.on_damaged(heavy, v.position - src.position if src != null else Vector2.ZERO, compact_impact)
		# Pellets arriving together share decoration while each damage number is still drawn.
		var show_impact := not compact_impact or _allow_basic_fx("hit:%s:%s:%s" % [source_id, target_id, move_id])
		var impact_style := str(m.get("impact_fx", ""))
		var wish_star := move_id == "hoenn_wish_scatter"
		var precise_impact := move_id in ["hoenn_crust_claw", "adventure_cinder_feathers", "hoenn_wing_return",
			"johto_raikou_extreme_speed", "adventure_hoenn_shear_step", "hoenn_wake_front", "canon_water_pulse@blastoise",
			"hoenn_flame_kick", "hoenn_flame_return", "johto_skarmory_steel_wing", "johto_skarmory_body_press",
			"adventure_elastic_snap", "adventure_volt_net", "adventure_flame_pounce", "adventure_dread_seal", "adventure_magnetic_marker"]
		if amount > 0 and precise_impact:
			_show_precise_move_impact(ev, v, hit_pos)
		if amount > 0 and wish_star:
			var axis := dir_to_display(_vec(ev.get("incoming", Vector2.UP)))
			_fx.spawn_signature_scene("wish_star_break", hit_pos - axis * 7.0, hit_pos + axis * 18.0, 19.0, 0.29, true)
		var custom_impact := not impact_style.is_empty() or pattern == "tail_wave" or wish_star or precise_impact or move_id == "adventure_gravity_crush"
		if amount > 0 and show_impact and custom_impact:
			var axis: Vector2 = src.position.direction_to(v.position) if src != null else Vector2.UP
			match impact_style:
				"bullet_claw":
					_fx.spawn_signature_scene("bullet_claw", hit_pos, hit_pos + axis * 40.0, 26.0, 0.21, true)
					_fx.spawn_sparks(hit_pos, Color("fff1c8"), 7, 26.0, 0.18)
				"speed_hit", "wing_rush":
					_fx.spawn_streak(hit_pos - axis * 30.0, hit_pos + axis * 28.0, Color("e3fffd"), 0.19)
					_fx.spawn_hit_arc(hit_pos, axis, 27.0 if impact_style == "wing_rush" else 17.0, 4.0, Color("d1faf5"), 0.22)
				"needle_jab", "horn_drive", "horn_drill", "hook_fist":
					if not has_sweep:
						var style := "jab_trail" if impact_style == "hook_fist" else "pierce_trail"
						_fx.spawn_signature_scene(style, hit_pos - axis * 31.0, hit_pos + axis * 13.0, 19.0, 0.21, true, "", col)
					_fx.spawn_sparks(hit_pos, col.lightened(0.57), 5, 25.0, 0.20)
				"poison_splinter":
					_fx.spawn_hit_arc(hit_pos, axis, 14.0, 3.0, col.lightened(0.51), 0.16)
				"bubble_burst":
					_fx.spawn_ring(hit_pos, 5.0, 26.0, Color("cdf4ff"), 3.1, 0.28)
					_fx.spawn_sparks(hit_pos, Color("a2e5f8"), 6, 32.0, 0.23)
				"water_jet_rush":
					_fx.spawn_signature_scene("water_jet_rush", hit_pos - axis * 21.0, hit_pos + axis * 32.0, 39.0, 0.32, true)
				_:
					if pattern == "tail_wave":
						_fx.spawn_sparks(hit_pos, Color("c6f7ff"), 10, 37.0, 0.31)
		if kind != "signature" and show_impact and not custom_impact:
			var recipe: Array = MOVE_IMPACT_ACCENTS.get(move_id, [])
			if amount > 0 and not recipe.is_empty():
				var axis := dir_to_display(_vec(ev.get("incoming", Vector2.ZERO))).normalized()
				if axis.is_zero_approx() and src != null:
					axis = (v.position - src.position).normalized()
				_spawn_move_accent(recipe, hit_pos, axis, col)
			var pid := get_vfx_profile_id(move_id)
			var dctx := _ctx(src if src != null else v, v)
			var body_k := _body_vfx_scale(src)
			dctx["basic_attack"] = compact_impact
			dctx["k"] = (0.82 if heavy else 0.7) * body_k if compact_impact else _regular_vfx_scale(move_id, src)
			var effects := _play_phase(pid, "impact", dctx)
			if compact_impact:
				if effects == 0:
					_fx.spawn_elemental_impact(element, hit_pos, col, float(dctx["k"]), BASIC_HIT_FX_LIFE)
				if amount > 0:
					_basic_directional_impact(pid, m, src, v, hit_pos, col, body_k, contact)
	if bool(ev.get("shielded", v.shield_left > 0.0)) and amount > 0:
		var side := -dir_to_display(_vec(ev.get("incoming", Vector2.ZERO)))
		if side.is_zero_approx():
			side = v.position.direction_to(src.position) if src != null else -SpriteLibrary.dir_vector(v.dir)
		v.shield_hit_side = side if not side.is_zero_approx() else Vector2.UP
		v.shield_hit_left = 0.17
	var eff: float = float(ev.get("effectiveness", 1.0))
	var damage_color := _damage_number_color(str(ev.get("source_id", "")), eff)
	var base: Vector2 = _body(v, 2.2)
	var big := 1.25 if kind == "signature" else 1.0
	if str(ev.get("status", "")) in ["burn", "poisoned", "poison"] or (move_id == "" and str(ev.get("source_id", "")) == ""):
		# Damage over time uses small orange numbers.
		if _show_tick_feedback(ev, "damage"):
			_spawn_raw(str(amount), base, damage_color, 28.0)
		return
	var crit: bool = bool(ev.get("critical", false))
	if crit:
		# A critical adds a gold label and a star; the number keeps the colour of the attacker's team.
		if _signature_scene(move_id, src) != "cross_cut":
			_fx.spawn_crit(hit_pos, CRIT_COLOR, v.scale_shown)
		_spawn_raw(str(amount), base, damage_color.lightened(0.12), 60.0 * big)
		_spawn_key("battle.fx.crit", {}, base + Vector2(0, -30), Color("fff1a8"), 34.0, 1.1)
	elif eff > 1.01:
		_spawn_raw(str(amount), base, damage_color, 54.0 * big)
	elif eff < 0.99:
		_spawn_raw(str(amount), base, damage_color, 32.0 * big)
	else:
		_spawn_raw(str(amount), base, damage_color, 42.0 * big)
	if not crit and eff > 1.01:
		_spawn_key("battle.fx.super", {}, base + Vector2(0, -26 - (30 if crit else 0)), Color("ffe08a"), 28.0)
	elif not crit and eff < 0.99:
		_spawn_key("battle.fx.resist", {}, base + Vector2(0, -20 - (30 if crit else 0)), Color("c3ccd2"), 22.0)
	# Terrain bonus note under the number.
	var tm: float = float(ev.get("terrain_multiplier", 1.0))
	if not crit and is_equal_approx(eff, 1.0) and tm > 1.01:
		_spawn_key("battle.fx.field_up", {}, base + Vector2(0, 14), TERRAIN_COLORS.get(_sim_terrain(), Color.WHITE), 22.0)
	elif not crit and is_equal_approx(eff, 1.0) and tm < 0.99:
		_spawn_key("battle.fx.field_down", {}, base + Vector2(0, 14), Color("c3ccd2"), 22.0)


func _allow_basic_fx(key: String) -> bool:
	if _time - float(_basic_fx_times.get(key, -1.0)) < BASIC_FX_INTERVAL:
		return false
	if _basic_fx_times.size() >= 128:
		_basic_fx_times.clear()
	_basic_fx_times[key] = _time
	return true


func _basic_directional_impact(pid: String, move: Dictionary, src, v, pos: Vector2, col: Color,
		body_scale: float, contact: bool) -> void:
	if is_low_effects():
		return
	var incoming: Vector2 = (v.position - src.position).normalized() if src != null else Vector2.UP
	if incoming.is_zero_approx():
		incoming = Vector2.UP
	if contact:
		var force := clampf(float(move.get("power", 0.0)) / 18.0, 0.72, 1.18) * body_scale
		_fx.spawn_hit_arc(pos, incoming, 21.0 * force, 3.6 + 3.0 * force, col, 0.19, int(_time * 60.0) % 2 == 0)
		if _is_dash_move(move, pid):
			_dash_dust(v.position, incoming, _body_vfx_scale(v), false)
	elif move.get("type", "") != "grass":
		_fx.spawn_prim("speedlines", pos, pos + incoming * 14.0 * body_scale, col.lightened(0.24),
			{"n": 2, "len": 12.0, "life": 0.13}, body_scale)


# Dash moves, plus melee moves whose cast leaves afterimages. Speed boosts that deal no damage do not count.
func _is_dash_move(m: Dictionary, pid: String) -> bool:
	var kind := str(m.get("kind", ""))
	if kind == "dash":
		return true
	if kind != "melee" or float(m.get("power", 0.0)) <= 0.0:
		return false
	for item in get_vfx_library().phase_specs(pid, "cast", false):
		if item is Dictionary and str(item.get("p", "")) == "afterimage":
			return true
	return false


# kick = push-off against the run direction; otherwise dust scatters on impact. One puff per cell per DUST_INTERVAL.
func _dash_dust(feet: Vector2, run: Vector2, k: float, kick: bool) -> void:
	if is_low_effects():
		return
	var key := "dust:%d:%d" % [roundi(feet.x / 32.0), roundi(feet.y / 32.0)]
	if _time - float(_ground_asset_times.get(key, -10.0)) < DUST_INTERVAL:
		return
	if _ground_asset_times.size() > 64:
		_ground_asset_times.clear()
	_ground_asset_times[key] = _time
	_ground_assets.spawn_dust(feet, run, 60.0 * k, DUST_COLOR, kick, 0.42 if kick else 0.5)


func _on_swapped(ev: Dictionary) -> void:
	var side: String = str(ev.get("side", ""))
	var col := _side_color(side)
	var out = _views.get(str(ev.get("out_id", "")))
	if out != null and out.is_drawable() and out.faint_time < 0.0:
		# Recall: the silhouette shrinks into the ball behind its spawn point (drawn by _draw_recall_ghost).
		var tex: Texture2D = out.current_texture()
		if tex != null:
			_ghosts.append({"tex": tex, "rect": out.posed_rect(tex, out.current_scale()), "t": 0.0, "color": col,
				"life": RECALL_LIFE, "to": _ball_point(out), "beam": not is_low_effects()})
		_fx.spawn_ring(out.position, 6.0, 40.0, col, 3.5, 0.35, 0.45)
		_sfx_cue("view_ball_recall", out, ev)
		out.visible = false
		out.shield_left = 0.0
	# unit_spawned follows with the spawn point and plays the entrance; only make sure the view exists.
	_ensure_view(str(ev.get("in_id", "")))


func _on_card_played(ev: Dictionary) -> void:
	var kind: String = str(ev.get("kind", ""))
	var side: String = str(ev.get("side", ""))
	if kind == "signature" and bool(ev.get("auto", false)):
		# The telegraph that follows is the same as for a manual cast; only mark this one as automatic.
		var caster = _views.get(str(ev.get("unit_id", "")))
		if caster == null:
			caster = _views.get(_active_id(side))
		if caster != null:
			_spawn_key("battle.fx.auto_cast", {}, _body(caster, 4.2), GOLD, 32.0, 1.2)
		return
	if kind != "shield":
		return   # the other cards have their own follow-up events
	var actor = _views.get(_active_id(side))
	if actor == null:
		return
	_spawn_ref(BattleText.card_ref(str(ev.get("def_id", "shield")), _cfg), _body(actor, 3.4), SHIELD_COLOR, 30.0, 1.2)


const CURATED_SIGNATURE_SCENES := [
	"silver_wingbeat", "boulder_roll", "leek_dive", "fire_bloom", "fire_glyph", "galloping_fire", "pincer_toss",
	"tidal_crest", "whiteout", "ground_whiteout", "rescue_wings", "wing_lightning", "phoenix_crest", "ice_skater", "horn_charge",
	"paw_crescendo", "thunder_crown", "magma_pillars", "precipice_blade", "dragon_ascent", "cloud_echo", "wishfall",
]


func _signature_scene(move_id: String, caster, form: String = "") -> String:
	match move_id:
		"hoenn_prism_bloom": return "prism_pulse"
		"hoenn_eclipse_edge": return "moon_edge"
		"hoenn_crescent_dive": return "crescent_dive"
	var pulse_fx := str(_move(move_id).get("pulse_fx", ""))
	if pulse_fx in CURATED_SIGNATURE_SCENES or pulse_fx in ["sky_bolt", "electric_cannon", "surround", "venom_splash", "roar", "eruption_columns", "flare_charge", "flare_burst",
			"sludge_crest", "heat_front", "stone_teeth", "earth_heave", "sacred_feather", "voice_pressure", "psychic_lift", "sunlight",
			"needle_charge", "steel_dive", "rage_rebound", "prism_crush", "hammer_fist", "icicle_fall", "tandem_fists",
			"boxing_line", "seismic_line", "storm_line", "water_whirlpool", "fire_line", "shadow_implode"]:
		return pulse_fx
	if _move(move_id).has("beam_style"):
		return "sweep_beam"
	match VfxLibrary.base_move_id(move_id, _move(move_id)):
		"blast_burn":
			return "fire"
		"hydro_cannon", "canon_hydro_cannon":
			return "water"
		"frenzy_plant":
			return "vines"
		"johto_scizor_x_scissor":
			return "cross_cut"
		"adventure_seismic_toss":
			return "seismic_toss"
		"canon_future_sight":
			if form.is_empty() and caster != null:
				var unit = _unit(str(caster.unit_id))
				form = str(_ug(unit, "form_id", "")) if unit != null else ""
			if form in ["mew", "mewtwo"]:
				return form
	return ""


func _cast_signature_scene(caster, target: Vector2, style: String, windup: float, id: String) -> void:
	var at: Vector2 = _body(caster)
	var length: float = caster.position.distance_to(target)
	if style in CURATED_SIGNATURE_SCENES and style != "pincer_toss":
		return
	if style in ["sky_bolt", "venom_splash", "surround", "eruption_columns", "sludge_crest", "heat_front", "stone_teeth",
			"earth_heave", "sacred_feather", "voice_pressure", "psychic_lift", "sunlight", "prism_pulse", "moon_edge", "crescent_dive"]:
		return # The ground warning defines where this attack will hit.
	if style in ["flare_charge", "flare_burst"]:
		var direction: Vector2 = caster.position.direction_to(target)
		var size := 22.0 if style == "flare_burst" else 32.0
		_fx.spawn_signature_scene("flare_windup", caster.position, caster.position + direction * 40.0, size, windup, false, id)
		return
	if style == "electric_cannon":
		var direction: Vector2 = caster.position.direction_to(target)
		_fx.spawn_signature_scene("electric_cannon", at, at + direction * 38.0, 36.0, windup, false, id)
		return
	if style in ["seismic_toss", "pincer_toss"]:
		var aim: Vector2 = caster.position.direction_to(target)
		_fx.spawn_signature_scene("toss_charge", at, at + aim * 40.0, 35.0, windup, false, id)
	elif style == "cross_cut":
		var direction: Vector2 = caster.position.direction_to(target)
		if direction.is_zero_approx():
			direction = SpriteLibrary.dir_vector(caster.dir)
		_fx.spawn_signature_scene(style, at, at + direction * 40.0, 32.0, windup, false, id)
	elif style in ["mew", "mewtwo"]:
		_fx.spawn_signature_scene(style, target, target, 84.0, windup, false, id)
		_fx.spawn_ring(caster.position, 17.0, 32.0, Color("bc9aeb"), 2.0, minf(0.55, windup), 0.42)
	else:
		var end: Vector2 = at + caster.position.direction_to(target) * minf(length, 45.0)
		_fx.spawn_signature_scene(style, at, end, 36.0, windup, false, id)
		_fx.spawn_ring(caster.position, 20.0, 36.0, _move_color(str(caster.windup_move_id)), 3.0, minf(0.6, windup), 0.42)


func _resolve_signature_scene(style: String, move_id: String, caster, focus: Vector2, geometry: Dictionary, hits: Array) -> void:
	var from := to_display(_vec(geometry.get("origin", Vector2.ZERO)))
	var dir := dir_to_display(_vec(geometry.get("direction", Vector2.UP)))
	var col := _move_color(move_id)
	var size := float(geometry.get("radius", 84.0))
	match style:
		"electric_cannon":
			var muzzle := _beam_muzzle(caster, from, dir)
			_fx.spawn_sparks(muzzle, Color("fff49d"), 11, 43.0, 0.28)
			_ult_kick(0.39, 0.0, col, true)
		"sweep_beam":
			if not geometry.get("clash_retreat", false):
				_fx.spawn_sparks(_beam_muzzle(caster, from, dir), col.lightened(0.45), 5, 24.0, 0.22)
		"fire":
			_fx.spawn_signature_scene("fire", from - Vector2(0, BODY_HEIGHT), focus - Vector2(0, 8.0), size, 0.46, true)
			_ult_hit_stop(hits)
			_ult_kick(0.51, 0.0, col, true)
		"water":
			var end := from + dir * float(geometry.get("length", 320.0))
			if geometry.has("clash_point"):
				end = to_display(_vec(geometry["clash_point"]))
			if caster != null:
				caster.signature_recoil = -dir * 12.0
			_fx.spawn_signature_scene("water", from - Vector2(0, BODY_HEIGHT), end - Vector2(0, BODY_HEIGHT),
				float(geometry.get("width", 76.0)), float(geometry.get("clash_hold", 0.56)), true)
			_signature_water_hits(hits, dir, col)
			_ult_kick(0.48, 0.0, col, true)
		"sacred_feather":
			_fx.spawn_signature_scene("phoenix_brand", focus, focus + dir, size, 0.59, true)
		"cross_cut":
			var center := focus - Vector2(0, BODY_HEIGHT)
			_fx.spawn_signature_scene(style, center, center + dir * 40.0, size * 1.38, 0.40, true)
			if not hits.is_empty():
				_fx.spawn_sparks(center, Color("fff1d8"), 3, 11.0, 0.17)
			_ult_hit_stop(hits)
			_ult_kick(0.30 if not hits.is_empty() else 0.13, 0.0, col, true)
		"mew", "mewtwo":
			_fx.spawn_sparks(focus, col.lightened(0.4), 5, 26.0, 0.26)
	_ult_note("resolve", str(_move(move_id).get("ultimate_pattern", "")), style, 1)
	var title_at: Vector2 = caster.position + Vector2(0, 24) if style == "cross_cut" and caster != null else focus + Vector2(0, -60)
	_spawn_key("battle.fx.move_shout", {"move": _move_ref(move_id)}, title_at, col.lightened(0.35), 36.0)


func _pulse_signature_scene(style: String, move_id: String, ev: Dictionary, focus: Vector2) -> void:
	var col := _move_color(move_id)
	var hits: Array = ev.get("hit_ids", [])
	var radius := float(ev.get("radius", 84.0))
	var dir := dir_to_display(_vec(ev.get("direction", Vector2.UP)))
	var source: Array[Vector2] = []
	if ev.has("origin"):
		source.append(to_display(_vec(ev["origin"])))
	var scene_beat := int(ev.get("pulse", 0))
	match move_id:
		"hoenn_crescent_dive":
			if not hits.is_empty():
				_fx.spawn_signature_scene("dive_impact", focus, focus + dir * 26.0, radius, 0.46, true)
				_ground.landing(focus, radius * 0.88)
			return
		"hoenn_prism_bloom":
			_fx.spawn_signature_scene("prism_pulse", focus, focus + dir * 25.0, radius, 0.47, true, "",
				Color("f2c9f9") if scene_beat == 0 else Color("b4e1fd"))
			return
		"hoenn_flood_break":
			_fx.spawn_signature_scene("flood_break_surf", focus, focus + dir * 33.0, radius, 0.52, true, "",
				Color("97d9e2") if scene_beat < 2 else Color("e5fded"))
			_ground.wake(focus - dir * radius * 0.73, focus, radius * 0.62)
			return
		"hoenn_eclipse_edge":
			var edge := dir if not dir.is_zero_approx() else Vector2.RIGHT
			_fx.spawn_signature_scene("absol_moon_edge", focus - edge * radius * 0.71, focus + edge * radius * 0.77,
				radius * (0.53 if scene_beat == 0 else 0.83), 0.30 if scene_beat == 0 else 0.46, true)
			return
	if style in CURATED_SIGNATURE_SCENES and style not in ["cloud_echo", "ground_whiteout", "whiteout", "rescue_wings"] and not hits.is_empty() and (
			style in ["boulder_roll", "leek_dive", "horn_charge", "pincer_toss"] or int(ev.get("pulse", 0)) >= 2):
		_camera_signature_impact(focus, source)

	match style:
		"wishfall":
			var sites = ev.get("star_sites", [])
			if not sites.is_empty():
				for site in sites:
					var at := to_display(_vec(site))
					_fx.spawn_signature_scene("wishfall_shard", at, at, float(ev["star_radius"]), 0.38, true)
			else:
				_fx.spawn_signature_scene("wishfall_burst", focus, focus, radius, 0.62, true)
				_ground.impact(focus, 0.85)
				if not hits.is_empty():
					_camera_signature_impact(focus, source)
			return
		"cloud_echo":
			var radius_of_funnel := float(ev.get("funnel_radius", 37.0))
			for site in ev.get("funnel_centers", []):
				var ground := to_display(_vec(site))
				_fx.spawn_signature_scene("cloud_echo", ground, ground + Vector2.UP * 18.0, radius_of_funnel, 0.47, true)
			for uid in ev.get("healed_ids", []):
				var healed = _views.get(str(uid))
				if healed != null:
					_fx.spawn_plus(_body(healed), Color("c2ebac"), 3, 0.55)
			_ult_note("pulse", "healing", style, ev.get("funnel_centers", []).size())
			return
		"silver_wingbeat":
			_fx.spawn_signature_scene(style, focus, focus + dir * 36.0, radius, 0.47, true)
		"boulder_roll":
			_fx.spawn_debris(focus, Color("dda776"), 9, 0.48)
			_fx.spawn_ring(focus, 7.0, radius * 1.55, Color("ffc994"), 4.0, 0.36)
			_ground.landing(focus, radius * 1.32)
		"leek_dive", "horn_charge":
			var sharp := style == "horn_charge"
			var high := focus - Vector2(0, 11 if sharp else 21)
			_fx.spawn_signature_scene("pierce_trail" if sharp else "steel_gust", high - dir * 26.0, high + dir * 41.0,
				radius * 1.4, 0.37, true, "", Color("ffe79d") if sharp else Color("c4ff9d"))
			_fx.spawn_hit_arc(high, dir, radius * 1.08, 3.0, Color("ffffe9"), 0.29)
		"fire_glyph":
			var beat := int(ev.get("pulse", 0))
			_fx.spawn_signature_scene("fire_glyph", focus, focus + Vector2.UP * 20.0, radius, 0.55, true,
				"", Color("ffc066") if beat < 2 else Color("fff6b1"))
			if beat == 2:
				_ground.impact(focus, 1.25)
		"fire_bloom":
			var beat := int(ev.get("pulse", 0))
			_fx.spawn_signature_scene("eruption_column", focus, focus - Vector2(0, radius * 1.35), radius * 0.80, 0.45, true, "", Color("ff794d"))
			_fx.spawn_ring(focus, radius * 0.15, radius, Color("ffcb75"), 3.1, 0.39)
			if beat >= 2:
				_ground.impact(focus, 1.05)
		"galloping_fire", "magma_pillars":
			if style == "galloping_fire":
				var final := int(ev.get("pulse", 0)) == 2
				_fx.spawn_signature_scene("gallop_hooves", focus, focus + dir * 32.0, radius,
					0.51 if final else 0.31, true, "", Color("fff0b8") if final else Color("ffad62"))
				if final:
					_ground.landing(focus, radius)
			else:
				_fx.spawn_signature_scene("eruption_column", focus, focus + Vector2.UP * radius * 3.0,
					radius * 0.90, 0.58, true, "", Color("ff5132"))
				_ground.fissure(focus, dir, radius)
		"rescue_wings":
			var closing := int(ev.get("pulse", 0)) == 1
			_fx.spawn_signature_scene("rescue_wings_fold" if closing else "rescue_wings_open", focus, focus + dir, radius, 0.48, true)
		"ground_whiteout":
			var freezing_beat := int(ev.get("pulse", 0)) == 2
			_fx.spawn_signature_scene("ground_whiteout_hit", focus, focus + dir, radius, 0.38, true, "",
				Color("e6fcff") if freezing_beat else Color("9bd7f7"))
		"whiteout":
			var beat := int(ev.get("pulse", 0))
			for i in 6:
				var landing := focus + EffectLayer.whiteout_site(radius, beat, i)
				_fx.spawn_signature_scene("whiteout_icefall", landing, landing + Vector2.UP * 20.0, 16.0 + 2.0 * float(i % 3), 0.33, true)
			_fx.spawn_ring(focus, radius * 0.91, radius, Color("e0f6ff"), 2.3, 0.28)
			if beat == int(_move(move_id).get("pulse_count", 4)) - 1 and not hits.is_empty():
				_camera_signature_impact(focus, source)
		"wing_lightning", "thunder_crown":
			var beat := int(ev.get("pulse", 0))
			var crown := style == "thunder_crown"
			_fx.spawn_signature_scene("sky_bolt", focus, focus - Vector2(0, 118.0 + beat * 13.0),
				radius * (1.17 if beat == 2 else 0.84), 0.36 if beat == 2 else 0.27, true, "", Color("fff4a3") if crown else Color("f7f39d"))
			if crown:
				for sign_side in [-1.0, 1.0]:
					var tip := focus + Vector2(float(sign_side) * radius * 0.73, 0.0)
					_fx.spawn_streak(focus - Vector2(0, 27), tip, Color("fff38e", 0.56), 0.29)
			_fx.spawn_ring(focus, radius * 0.16, radius, Color("ffe188", 0.78), 2.1, 0.31)
		"ice_skater":
			var beat := int(ev.get("pulse", 0))
			var high := focus - Vector2(0, 12.0)
			var axis := dir.rotated(0.47 if beat % 2 else -0.47)
			_fx.spawn_attack_sweep(high, axis, radius, 1.45, Color("a9e5ff") if beat < 2 else Color("e9fcff"), beat == 2, beat % 2 == 1)
			var scrape := axis.orthogonal() * (18.0 if beat < 2 else 29.0)
			_fx.spawn_signature_scene("ice_skate_scratch", focus - scrape, focus + scrape, radius * 0.66,
				0.36 if beat < 2 else 0.49, true)
			_fx.spawn_streak(high - dir * 32.0, high, Color("c7ebff", 0.68), 0.31)
		"paw_crescendo":
			var beat := int(ev.get("pulse", 0))
			var side := dir.orthogonal() * radius * 0.31
			var centers := [focus - side, focus + side] if beat == 2 else [focus + side * (-1.0 if beat == 0 else 1.0)]
			for point in centers:
				_fx.spawn_signature_scene("hammer_fist", point, point + dir * 20.0, radius * 0.68, 0.37, true, "", Color("eabb85"))
			_ground.impact(focus, 1.28 if beat == 2 else 0.68)
		"precipice_blade":
			_fx.spawn_signature_scene("precipice_shatter", focus, focus + dir * 30.0, radius, 0.73, true)
			_ground.fissure(focus, dir, radius * 1.08)
			_ground.impact(focus, 1.4)
			if not hits.is_empty():
				_camera_signature_impact(focus, source)
		"tidal_crest":
			_fx.spawn_signature_scene("water_shear", focus, focus + dir * 33.0, 22.0, 0.34, true, "", Color("a3eafd"))
		"phoenix_crest":
			_fx.spawn_signature_scene("flare_contact", focus, focus + dir * 23.0, 31.0, 0.36, true, "", Color("ff9d50"))
		"pincer_toss":
			_fx.spawn_signature_scene("toss_impact", focus, focus + dir * 29.0, 52.0, 0.45, true)
			_ground.landing(focus, 52.0)

		"sludge_crest", "heat_front":
			_fx.spawn_signature_scene(style, focus, focus + dir * 30.0, 29.0, 0.38, true)
		"stone_teeth":
			_fx.spawn_signature_scene(style, focus, focus + dir * 32.0, radius, 0.57, true)
			_ground.fissure(focus, dir, radius)
			if not hits.is_empty():
				_camera_signature_impact(focus, source)
		"sacred_feather":
			_fx.spawn_signature_scene("phoenix_bloom", focus, focus + Vector2.UP, radius, 0.76, true)
			_ground.impact(focus, 0.94)
			if not hits.is_empty():
				_camera_signature_impact(focus, source)
		"earth_heave", "psychic_lift":
			if move_id in ["canon_earthquake@nidoking", "johto_quagsire_earth_power@quagsire"]:
				var scene := "mud_heave" if move_id.begins_with("johto_") else "rock_heave"
				_fx.spawn_signature_scene(scene, focus, focus + dir * 32.0, radius, 0.59, true)
				_ground.impact(focus, 0.84 if scene == "mud_heave" else 1.19)
				if not hits.is_empty():
					_camera_signature_impact(focus, source)
				return
			if _move(move_id).get("compression", false):
				var beat := int(ev.get("pulse", 0))
				match beat:
					0:
						_fx.spawn_ring(focus, radius * 0.55, radius * 1.18, Color("a7f6ff"), 3.6, 0.39)
					1:
						_fx.spawn_signature_scene("compression_fold", focus, focus, radius, 0.37, true)
					2:
						_fx.spawn_signature_scene("psychic_lift", focus, focus, radius, 0.53, true, "", Color("f79f88"))
						_fx.spawn_ring(focus, radius * 0.18, radius * 1.10, Color("ffcfad"), 4.5, 0.38)
						_ground.impact(focus, 1.26)
						if not hits.is_empty():
							_camera_signature_impact(focus, source)
				return
			_fx.spawn_signature_scene(style, focus, focus + dir * 32.0, radius, 0.57, true)
			_ground.impact(focus, 1.16)
			_camera_signature_impact(focus, source)
		"voice_pressure":
			var actor = _views.get(str(ev.get("unit_id", "")))
			var heading := SpriteLibrary.dir_vector(actor.dir) if actor != null else dir
			_fx.spawn_signature_scene(style, focus, focus + heading * 35.0, radius, 0.34, true)
		"sunlight":
			var flower = _views.get(str(ev.get("unit_id", "")))
			var petal: Vector2 = _body(flower, 1.2) if flower != null else focus - Vector2(0, BODY_HEIGHT)
			_fx.spawn_signature_scene("sun_petal_wave", focus, petal, radius, 0.53, true)
			for target_id in hits:
				var target = _views.get(str(target_id))
				if target != null:
					var contact := _body(target)
					_fx.spawn_hit_arc(contact, focus.direction_to(target.position), 21.0, 4.0, Color("ecff9a"), 0.22)
			return

		"eruption_columns":
			var first := int(ev.get("pulse", 0)) == 0
			var split := dir.orthogonal() * radius * 0.48
			for point in [focus - split, focus, focus + split]:
				var center_vent: bool = point == focus
				var size := radius * (0.82 if center_vent else 0.49) * (1.0 if first else 0.73)
				_fx.spawn_signature_scene("eruption_column", point, point + Vector2.UP * size * 2.55, size, 0.52 if first else 0.35, true, "", col)
			_ground.impact(focus, 1.10 if first else 0.59)
		"flare_charge":
			_fx.spawn_signature_scene("flare_contact", focus, focus + dir * 55.0, radius, 0.41, true, "", col)
			_camera_signature_impact(focus, source)
		"flare_burst":
			_fx.spawn_signature_scene("flare_contact", focus, focus + dir * 30.0, radius * 2.15, 0.52, true, "", Color("ff7448"))
			_fx.spawn_ring(focus, 6.0, radius * 2.4, Color("ffc373"), 4.0, 0.35)
			_ground.impact(focus, 1.0)
			_camera_signature_impact(focus, source)
		"needle_charge", "steel_dive":
			var at := focus - Vector2(0.0, BODY_HEIGHT * 0.65)
			var scene := "cross_echo" if style == "needle_charge" else "steel_gust"
			_fx.spawn_signature_scene(scene, at, at + dir * 62.0, radius * 1.55, 0.37, true, "", col)
			_fx.spawn_sparks(at, col.lightened(0.6), 8, 33.0, 0.22)
			if not hits.is_empty():
				_camera_signature_impact(focus, source)
		"tandem_fists":
			var second := int(ev.get("pulse", 0)) == 1
			var striker = _views.get(str(ev.get("unit_id", "")))
			if second and striker != null:
				striker.on_attack_released(move_id)
			var at := focus - Vector2(0.0, BODY_HEIGHT * (0.7 if second else 0.38))
			var axis := dir if second else (dir + dir.orthogonal() * 0.76).normalized()
			if not second and striker != null:
				var pouch: Vector2 = _body(striker, 0.56) + axis * striker.radius * 0.33
				_fx.spawn_signature_scene("pouch_jab", pouch, at, 21.0, 0.30, true)
			_fx.spawn_signature_scene("tandem_fists", at - axis * 24.0, at + axis * 32.0,
				radius * (0.91 if second else 0.59), 0.46 if second else 0.29, true, "", Color("ffd481") if second else Color("a6e4ff"))
			if second and not hits.is_empty():
				_ground.impact(focus, 0.9)
				_camera_signature_impact(focus, source)
		"icicle_fall", "prism_crush", "shadow_implode", "hammer_fist", "boxing_line", "rage_rebound":
			var beat := int(ev.get("pulse", 0))
			if style == "rage_rebound" and hits.is_empty():
				_fx.spawn_ring(focus, radius * 0.66, radius, SHIELD_COLOR, 3.0, 0.28)
				return
			var life := 0.37 if style == "boxing_line" else 0.54
			_fx.spawn_signature_scene(style, focus, focus + dir * (62.0 if beat % 2 == 0 else -62.0),
				radius, life, true, "", col)
			if not hits.is_empty() and (style in ["hammer_fist", "prism_crush", "shadow_implode", "rage_rebound"] or beat == 2):
				_camera_signature_impact(focus, source)
		"seismic_line":
			_fx.spawn_signature_scene("stone_teeth", focus, focus + dir * 27.0, radius, 0.48, true, "", col)
			_ground.fissure(focus, dir, radius)
		"storm_line":
			var final_bolt := int(ev.get("pulse", 0)) == 3
			_fx.spawn_signature_scene("sky_bolt", focus, focus - Vector2(0.0, 153.0 if final_bolt else 118.0),
				radius * (1.21 if final_bolt else 0.81), 0.34 if final_bolt else 0.23, true, "", col)
			if final_bolt:
				_fx.spawn_ring(focus, 4.0, radius, Color("ffefa2"), 2.5, 0.27)
		"fire_line":
			_fx.spawn_signature_scene("eruption_column", focus, focus - Vector2(0.0, radius * 2.45), radius, 0.47, true, "", col)
		"water_whirlpool":
			_fx.spawn_signature_scene(style, focus, focus + dir * 31.0, radius, 0.42, true, "", col)
			for uid in hits:
				var pulled = _views.get(str(uid))
				if pulled != null:
					var start: Vector2 = pulled.position
					_fx.spawn_signature_scene("whirlpool_backwash", start, start.lerp(focus, 0.36), maxf(12.0, pulled.radius), 0.26, true)
		"sky_bolt", "venom_splash":
			_fx.spawn_signature_scene(style, focus, focus + Vector2(0, -200), radius, 0.56, true, "", col)
			_camera_signature_impact(focus, source)
		"roar":
			var actor = _views.get(str(ev.get("unit_id", "")))
			var muzzle := _beam_muzzle(actor, focus, dir)
			_fx.spawn_signature_scene("roar", muzzle, muzzle + dir * float(ev["length"]), float(ev["width"]), 0.39, true, "", Color("b374d4"))
		"surround":
			_fx.spawn_ring(focus, 13.0, radius * 0.60, Color("ffa9c7"), 3.0, 0.19, 0.76)
		"sweep_beam":
			var beam_style := str(_move(move_id).get("beam_style"))
			if beam_style in ["water_jet", "water_cannon"]:
				_signature_water_hits(hits, dir, col)
			elif beam_style == "ice":
				var length := float(ev.get("length", 0.0))
				var feet := to_display(_vec(ev.get("origin", Vector2.ZERO)))
				_fx.spawn_streak(feet, feet + dir * length, Color("b8efff", 0.5), 0.65)
				for i in 8:
					var shard := feet + dir * length * (float(i) + 0.5) / 8.0
					_fx.spawn_ring(shard + dir.orthogonal() * sin(float(i) * 2.4) * 14.0,
						2.0, 8.0, Color("d7f9ff", 0.65), 1.3, 0.56)
		"seismic_toss":
			_fx.spawn_signature_scene("toss_impact", focus, focus + dir * 35.0, 61.0, 0.46, true)
			_ground.impact(focus, 1.35)
			_camera_signature_impact(focus, source)
		"cross_cut":
			var heading := to_display(_vec(ev.get("origin", Vector2.ZERO))).direction_to(focus)
			var center := focus - Vector2(0, BODY_HEIGHT * 0.7)
			_fx.spawn_signature_scene("cross_echo", center, center + heading * 24.0, radius, 0.28, true)
		"vines":
			_fx.spawn_signature_scene("vines", focus, focus + dir * radius, radius, 0.58, true)
			_ground.impact(focus, radius / 42.0)
		"water":
			_signature_water_hits(hits, dir, col)
		"fire", "mew", "mewtwo":
			_fx.spawn_signature_scene(style + "_impact", focus, focus + dir * radius, radius, 0.65, true)
			_camera_signature_impact(focus, source)
	_ult_hit_stop(hits)
	var major := style in ["fire", "mewtwo"]
	if style not in ["cross_cut", "sweep_beam"]:
		_ult_kick((0.94 if major else 0.33) if not hits.is_empty() else 0.19, 0.25 if major and not hits.is_empty() else 0.0, col, false)
	var pattern := str(ev.get("pattern", ""))
	_ult_note("pulse", pattern, style, 1 if style != "water" or not hits.is_empty() else 0)


func _signature_water_hits(hits: Array, dir: Vector2, color: Color) -> void:
	for uid in hits:
		var target = _views.get(str(uid))
		if target == null:
			continue
		var contact: Vector2 = _body(target) - dir * target.radius * 0.82
		_fx.spawn_hit_arc(contact, -dir, 21.0, 5.0, color.lightened(0.43), 0.25)
		_fx.spawn_sparks(contact, color.lightened(0.5), 8, 32.0, 0.32)


func _on_signature_telegraph(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	if id != "" and not _tele.has(id):
		var data := ev.duplicate()
		data["id"] = id
		var w: float = float(ev.get("windup", 1.0))
		data["time_left"] = w
		_tele[id] = {"data": data, "time_left": w, "sim_tl": w, "seen": false, "gone": false, "gone_t": 0.0}
	var v = _views.get(str(ev.get("unit_id", "")))
	if v != null:
		var target: Vector2 = to_display(_vec(ev.get("center", ev.get("origin", Vector2.ZERO))))
		_camera_signature_charge(v.position, target, float(ev.get("windup", 1.0)), id)
		v.on_signature_started(float(ev.get("windup", 1.0)), str(ev.get("move_id", "")))
		var move_id := str(ev.get("move_id", ""))
		var style := _signature_scene(move_id, v)
		if style != "":
			_cast_signature_scene(v, target, style, float(ev.get("windup", 1.0)), id)
			_ult_note("telegraph", str(_move(move_id).get("ultimate_pattern", "")), style, 1)
			return
		var col := _move_color(move_id)
		_fx.spawn_beam(v.position, col, 0.5)
		# Cast phase of the move profile, slightly enlarged.
		var tctx := _ctx(v, null, to_display(_vec(ev.get("center", ev.get("origin", Vector2.ZERO)))))
		tctx["k"] = 1.25
		tctx["suppress_ritual"] = true # The charge layer provides a single floor circle.
		tctx["windup"] = float(ev.get("windup", 1.0))
		_play_phase(get_vfx_profile_id(str(ev.get("move_id", ""))), "cast", tctx)
		_ult_charge(v, str(ev.get("move_id", "")), float(ev.get("windup", 1.0)))


func _on_signature_resolved(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	var move_id: String = str(ev.get("move_id", ""))
	var m := _move(move_id)
	var visual_type := _move_palette(m)
	var col := _move_color(move_id)
	var pattern := str(m.get("ultimate_pattern", ""))
	var family := _ult_family(pattern)
	var hits: Array = ev.get("hit_ids", [])
	var caster = _views.get(str(ev.get("unit_id", "")))
	var impact_entry: Dictionary = _tele.get(id, {})
	var impact_data: Dictionary = ev.get("geometry", impact_entry.get("data", {}))
	if impact_data.has("clash_id"):
		_tele.erase(id)
		_fx.cancel_signature_charge(id)
		return
	var impact_at: Vector2 = to_display(_vec(impact_data["center"])) if impact_data.has("center") else (caster.position if caster != null else arena_size * 0.5)
	var source: Array[Vector2] = []
	if caster != null:
		source.append(caster.position)
	_camera_signature_impact(impact_at, source)
	if caster != null:
		caster.on_attack_released(move_id)
		var recoil := int(ev.get("self_recoil", 0))
		if recoil > 0:
			_spawn_raw("-%d" % recoil, _body(caster, 2.2), Color("f0a06e"), 32.0)
	var scene := _signature_scene(move_id, caster, str(ev.get("form", "")))
	if scene != "":
		_tele.erase(id)
		_fx.cancel_signature_charge(id)
		_resolve_signature_scene(scene, move_id, caster, impact_at, impact_data, hits)
		return
	if bool(m.get("lane_strikes", false)):
		_tele.erase(id)
		if caster != null:
			_spawn_key("battle.fx.move_shout", {"move": _move_ref(move_id)}, caster.position + Vector2(0, -40), col.lightened(0.35), 50.0, BIG_TEXT_LIFE)
		return
	if pattern == "quake":
		_tele.erase(id)
		var at: Vector2 = caster.position if caster != null else arena_size * 0.5
		if str(m.get("type", "")) == "flying" or str(m.get("pulse_fx", "")) in ["skate", "ice_skater", "surf", "profile"]:
			_fx.spawn_ring(at, 12.0, 48.0, col, 4.0, 0.45, 0.55)
		else:
			_fx.spawn_prim("cracks", at, at, col, {"r": 36.0, "life": 0.55})
		# The quake itself deals no damage: a light jump here, and the weight goes to the three landings (ultimate_pulse).
		var takeoff := ["dust_land", "floor", 1.1, col.lerp(DUST_COLOR, 0.5)]
		if str(m.get("pulse_fx", "")) in ["skate", "ice_skater"]:
			takeoff = ["circle_ice", "floor", 0.8, Color.WHITE]
		elif str(m.get("pulse_fx", "")) == "surf":
			takeoff = ["foozle_water", "floor", 0.8, Color.WHITE]
		var n0 := _ult_spawn([takeoff], at, at, 110.0, 0.5)
		_ult_kick(0.5, 0.0, ULT_WHITE_FLASH, true)
		_ult_note("resolve", pattern, family, n0)
		_spawn_key("battle.fx.move_shout", {"move": _move_ref(move_id)}, at + Vector2(0, -40), col.lightened(0.35), 50.0, BIG_TEXT_LIFE)
		return
	var frames: Dictionary = _pfx.get_frames(str(m.get("vfx", "")))
	var entry: Dictionary = _tele.get(id, {})
	var focus := arena_size * 0.5
	var size := 150.0
	var line := {}
	if not entry.is_empty():
		var d: Dictionary = entry["data"]
		if str(d.get("shape", "circle")) == "line":
			var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
			var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
			var length: float = float(d.get("length", m.get("range", 200.0)))
			var width: float = float(d.get("width", 48.0))
			if str(m.get("pulse_fx", "")) == "sound":
				_spawn_sound_wave(o, o + dir * length, width, col)
			else:
				_pfx.spawn_signature_line(o + Vector2(0, -BODY_HEIGHT * 0.6), dir, length, width, col, frames)
			focus = o + dir * length * 0.5
			line = {"from": o + Vector2(0, -BODY_HEIGHT * 0.6), "to": o + dir * length + Vector2(0, -BODY_HEIGHT * 0.6),
				"end": o + dir * length, "width": width}
			size = clampf(width * 2.6, 110.0, 180.0)
		else:
			focus = to_display(_vec(d.get("center", Vector2.ZERO)))
			var radius: float = float(d.get("radius", 64.0))
			_pfx.spawn_signature_circle(focus, radius, col, frames, 0.75, visual_type)
			size = clampf(radius * 1.8, 120.0, 220.0)
		_tele.erase(id)
	else:
		if caster != null:
			focus = caster.position
		_fx.spawn_ring(focus, 10.0, 90.0, col, 8.0, 0.5)
	_pfx.spawn_elemental_impact(visual_type, focus, col, 2.1, 0.8)
	# Resolve impact at the landing point.
	var sctx := _ctx(caster, null, focus)
	sctx["target"] = focus
	sctx["k"] = 1.6
	_play_phase(get_vfx_profile_id(move_id), "impact", sctx)
	# Layered family art. Units that were hit pause, and the art freezes with them.
	var held := _ult_hit_stop(hits)
	_pfx.spawn_hold = held
	_ground_assets.spawn_hold = held
	var self_at: Vector2 = caster.position if caster != null else focus
	var feet: Vector2 = line.get("end", focus)
	var n := _ult_spawn(_ult_recipe(family, visual_type, col), feet, self_at, size, 0.62)
	if not line.is_empty() and str(m.get("pulse_fx", "")) != "sound" and not is_low_effects():
		n += _ult_beam(line, str(m.get("type", "normal")))
	_pfx.spawn_hold = 0.0
	_ground_assets.spawn_hold = 0.0
	_ult_note("resolve", pattern, family, n)
	_spawn_key("battle.fx.move_shout", {"move": _move_ref(move_id)}, focus + Vector2(0, -40), col.lightened(0.35), 50.0, BIG_TEXT_LIFE)
	# Healing ultimates have no power, so an empty hit list is not a miss.
	if hits.is_empty() and float(m.get("power", 1.0)) > 0.0:
		_spawn_key("battle.fx.miss", {}, focus + Vector2(0, -6), Color("c3ccd2"), 30.0, BIG_TEXT_LIFE)
	var shake_k: float = float((ULT_SHAKE.get(family, ULT_SHAKE["blast"]) as Array)[0])
	_ult_kick(shake_k * (1.0 if not hits.is_empty() else 0.6), 1.0, _ult_flash_color(family, col), true)


# Arrives in the same frame as signature_resolved, which already played the layered impact.
# Only the mark of the mechanic itself is added here.
func _on_ultimate_pattern_started(ev: Dictionary) -> void:
	var move_id := str(ev.get("move_id", ""))
	var pattern := str(ev.get("pattern", ""))
	var focus := to_display(_vec(ev.get("center", Vector2.ZERO)))
	var col := _move_color(move_id)
	var caster = _views.get(str(ev.get("unit_id", "")))
	var at: Vector2 = caster.position if caster != null else focus
	if _signature_scene(move_id, caster) != "":
		return
	match pattern:
		"status":
			_fx.spawn_prim("lattice", focus, focus, col, {"r": 62.0, "life": 0.65})
		"healing":
			_fx.spawn_plus(at, HEAL_COLOR, 7, 0.85)
			_fx.spawn_dome(at, 58.0, HEAL_COLOR, 0.65)
		"rage":
			_fx.spawn_prim("starburst", at, at, col, {"r": 55.0, "n": 9, "life": 0.65})
			if not is_low_effects():
				_ult_note("started", pattern, "blast", _ult_spawn([["pillar_fire", "stand", 1.0, Color.WHITE, "self"]], at, at, 120.0, 0.7))
		"counter":
			_fx.spawn_dome(at, 68.0, SHIELD_COLOR, 0.75)
		"orbit":
			_fx.spawn_prim("orbit", at, focus, col, {"r": 48.0, "n": 4, "life": 0.95})
		"delayed", "orb":
			_fx.spawn_prim("converge", focus, focus, col, {"r": 95.0 if pattern == "orb" else 72.0, "life": 0.9})
		"storm":
			_spawn_storm_shape(move_id, focus, 110.0, 0.8)
		"spikes":
			_fx.spawn_prim("cracks", focus, focus, col, {"r": 75.0, "life": 0.8})
		"clones":
			_fx.spawn_prim("afterimage", at, focus, col, {"n": 3, "r": 70.0, "life": 0.7})
		"slam", "quake":
			if pattern == "quake" and str(_move(move_id).get("type", "")) == "flying":
				_fx.spawn_prim("spiral", at, at, col, {"r": 35.0, "n": 2, "life": 0.55})
			else:
				_fx.spawn_pillars(at, col, 0.65)
		"ring", "aura":
			_fx.spawn_prim("spiral", at, focus, col, {"r": 65.0, "life": 0.7})
		"laser", "channel":
			_fx.spawn_prim("converge", at, focus, col, {"r": 48.0, "life": 0.65})
		"dash", "ricochet":
			_fx.spawn_prim("speedlines", at, focus, col, {"n": 7, "life": 0.55})
	_fx.spawn_ring(at, 8.0, 52.0, col, 4.0, 0.45)


func _spawn_storm_shape(move_id: String, center: Vector2, radius: float, life: float) -> void:
	var move := _move(move_id)
	if str(move.get("pulse_fx", "")) == "whirlpool":
		_fx.spawn_prim("spiral", center, center, Color("8edbfa"), {"r": radius, "n": 4, "turns": 1.65, "life": life})
		_fx.spawn_prim("arcs", center, center, Color("ccf4ff"), {"r": radius * 0.7, "n": 4, "life": life})
	elif str(move.get("pulse_fx", "")) == "sand":
		_fx.spawn_prim("spiral", center, center, DUST_COLOR, {"r": radius, "n": 3, "turns": 1.35, "life": life})
	elif str(move.get("pulse_fx", "")) == "profile":
		_play_phase(get_vfx_profile_id(move_id), "impact", _ctx(null, null, center))
	elif str(move.get("type", "")) == "flying":
		_fx.spawn_prim("spiral", center, center, Color("d8f9e3"), {"r": radius, "n": 2, "turns": 1.8, "life": life})
	else:
		_fx.spawn_prim("lattice", center, center, Color("9ee8ff"), {"r": radius, "life": life})


func _spawn_sound_wave(start: Vector2, end: Vector2, width: float, color: Color) -> void:
	_fx.spawn_prim("arcs", start, end, color.lightened(0.35),
		{"n": 3, "scale": width / 70.0, "spread": 112.0, "life": 0.46})


# Later pulses. The warning came with the original telegraph and lasting areas are drawn from the snapshot.
# Shake and flash go through _ult_kick so that repeated pulses stay distinct.
func _on_ultimate_pulse(ev: Dictionary) -> void:
	var move_id := str(ev.get("move_id", ""))
	var move := _move(move_id)
	var visual_type := _move_palette(move)
	var sound_wave := str(move.get("pulse_fx", "")) == "sound"
	var web_pulse := str(move.get("pulse_fx", "")) == "web"
	var profile_pulse := str(move.get("pulse_fx", "")) == "profile"
	var band := clampf(float(move.get("pulse_band_width", 0.0)), 0.0, 54.0)
	var col := _move_color(move_id)
	var focus := to_display(_vec(ev.get("center", Vector2.ZERO)))
	var accent: Array = ULTIMATE_PULSE_ACCENTS.get(move_id, [])
	if not accent.is_empty():
		_spawn_move_accent(accent, focus, dir_to_display(_vec(ev.get("direction", Vector2.UP))), col)
	var pattern := str(ev.get("pattern", ""))
	var scene := _signature_scene(move_id, _views.get(str(ev.get("unit_id", ""))), str(ev.get("form", "")))
	if scene != "":
		_pulse_signature_scene(scene, move_id, ev, focus)
		return
	if pattern == "healing" and int(move.get("heal_pulse_count", 0)) > 0:
		_fx.spawn_ring(focus, 12.0, float(ev.get("radius", 90.0)), HEAL_COLOR, 4.0, 0.63)
		_play_phase(get_vfx_profile_id(move_id), "impact", _ctx(null, null, focus))
		_ult_note("pulse", pattern, "heal", 0)
		return
	var skate := pattern == "quake" and str(move.get("pulse_fx", "")) == "skate"
	var surf := pattern == "quake" and str(move.get("pulse_fx", "")) == "surf"
	var air_hop := pattern == "quake" and str(move.get("type", "")) == "flying"
	var hits: Array = ev.get("hit_ids", [])
	var feet := focus
	var size := clampf(float(ev.get("radius", 70.0)) * 1.5, 90.0, 170.0)
	if bool(ev.get("line", false)):
		var direction := dir_to_display(_vec(ev.get("direction", Vector2.UP)))
		var start := to_display(_vec(ev.get("origin", Vector2.ZERO)))
		feet = start + direction * float(ev.get("length", 100.0))
		size = clampf(float(ev.get("width", 48.0)) * 2.2, 90.0, 140.0)
		if pattern == "dash" or pattern == "ricochet":
			_fx.spawn_streak(start, start + direction * float(ev.get("length", 100.0)), col, 0.48)
			_fx.spawn_prim("speedlines", focus, start, col, {"n": 6, "life": 0.4})
		elif sound_wave:
			_spawn_sound_wave(start, feet, float(ev.get("width", 48.0)), col)
		elif profile_pulse:
			_fx.spawn_streak(start, feet, col, 0.48)
			_play_phase(get_vfx_profile_id(move_id), "impact", _ctx(null, null, start.lerp(feet, 0.44)))
		else:
			_pfx.spawn_signature_line(start, direction,
				float(ev.get("length", 100.0)), float(ev.get("width", 48.0)), col, {}, 0.48 if pattern == "channel" else 0.7)
	else:
		match pattern:
			"orb", "delayed":
				_pfx.spawn_signature_circle(focus, float(ev.get("radius", 100.0)), col,
					_pfx.get_frames(str(_move(move_id).get("vfx", ""))), 0.7,
					visual_type)
				if profile_pulse:
					_play_phase(get_vfx_profile_id(move_id), "impact", _ctx(null, null, focus))
			"storm":
				_spawn_storm_shape(move_id, focus, float(ev.get("radius", 100.0)), 0.65)
			"spikes":
				if profile_pulse:
					_play_phase(get_vfx_profile_id(move_id), "impact", _ctx(null, null, focus))
				else:
					_fx.spawn_prim("cracks", focus, focus, col, {"r": float(ev.get("radius", 38.0)), "life": 0.55})
					_fx.spawn_pillars(focus, col, 0.4)
			"slam", "quake":
				if air_hop or skate or surf or profile_pulse:
					_fx.spawn_ring(focus, 24.0, float(ev.get("radius", 100.0)), col, 5.0, 0.55)
					_play_phase(get_vfx_profile_id(move_id), "impact", _ctx(null, null, focus))
				else:
					_fx.spawn_prim("cracks", focus, focus, col, {"r": float(ev.get("radius", 80.0)), "life": 0.6})
					_fx.spawn_debris(focus, col, 7, 0.55)
					if pattern == "quake":
						_fx.spawn_move_choreography("quake", focus, focus, col, 1.25, 0.42)
			"clones":
				_fx.spawn_prim("afterimage", focus, focus, col, {"n": 3, "r": 46.0, "life": 0.5})
			"counter":
				_fx.spawn_dome(focus, float(ev.get("radius", 80.0)), col, 0.6)
			"ring":
				var radius := float(ev.get("radius", 70.0))
				var inner := radius - band if band > 0.0 else radius * 0.7
				_fx.spawn_ring(focus, inner, radius, col, 10.0 if band > 0.0 else 7.0, 0.48)
			"aura":
				var radius := float(ev.get("radius", 80.0))
				if web_pulse:
					_fx.spawn_prim("lattice", focus, focus, Color("f2e2c1"), {"r": radius, "life": 0.55})
				elif profile_pulse:
					_play_phase(get_vfx_profile_id(move_id), "impact", _ctx(null, null, focus))
				else:
					_fx.spawn_prim("spiral", focus, focus, col, {"r": radius, "life": 0.55})
			"orbit":
				_fx.spawn_prim("orbit", focus, focus, col, {"r": 44.0, "n": 4, "life": 0.55})
			_:
				_fx.spawn_ring(focus, 8.0, float(ev.get("radius", 70.0)), col, 5.0, 0.48)
	if pattern == "orbit":
		return
	# The counter's release is a burst in shield blue; a miss only flashes the shield.
	var family := "storm" if air_hop else _ult_family(pattern)
	if pattern == "counter" and not hits.is_empty():
		family = "blast"
		col = SHIELD_COLOR
	var held := _ult_hit_stop(hits)
	_pfx.spawn_hold = held
	_ground_assets.spawn_hold = held
	var recipe := _ult_recipe(family, visual_type, col)
	if sound_wave or web_pulse or air_hop or band > 0.0:
		recipe = [["dust_land", "floor", 0.8, col]]
	elif skate:
		recipe = [["shards_ice", "body", 0.78, Color.WHITE], ["circle_ice", "floor", 0.72, Color.WHITE]]
	elif surf:
		recipe = [["foozle_water", "floor", 1.05, Color.WHITE]]
	var caster = _views.get(str(ev.get("unit_id", "")))
	var n := _ult_spawn(recipe.slice(0, 2), feet, caster.position if caster != null else feet, size, 0.45)
	_pfx.spawn_hold = 0.0
	_ground_assets.spawn_hold = 0.0
	_ult_note("pulse", pattern, family, n)
	var shake_k: float = float((ULT_SHAKE.get(family, ULT_SHAKE["blast"]) as Array)[1])
	var flash_k := 0.0
	if pattern in ["slam", "quake", "orb", "delayed"] and not hits.is_empty():
		flash_k = 0.55
	_ult_kick(shake_k * (1.0 if not hits.is_empty() else 0.5), flash_k, ULT_WHITE_FLASH, false)


# --- Layered ultimates ---

func _ult_family(pattern: String) -> String:
	return str(ULT_FAMILY.get(pattern, "blast"))


func _ult_flash_color(family: String, col: Color) -> Color:
	match family:
		"heal":
			return ULT_HEAL_FLASH
		"guard":
			return ULT_GUARD_FLASH
	return ULT_WHITE_FLASH.lerp(col, 0.18)


# Art list per family and type, most important first: [id, mode, size factor, tint, anchor?].
# Mode: floor = flattened under the feet on the ground layer, stand = grows up from the feet, body = body centre.
# The anchor defaults to the landing point; "self" is the caster's feet.
# Coloured atlases are tinted white. White hit art takes the type colour and covers types without a matching atlas.
func _ult_recipe(family: String, type: String, col: Color) -> Array:
	var tone: String = AssetVfx.PALETTE.get(type, "")
	var earthy := type in ["ground", "rock"]
	var w := Color.WHITE
	var out: Array = []
	match family:
		"slam":
			out.append(["hit_heavy", "floor", 1.35, col])
			if earthy:
				out.append(["foozle_earth_spike", "stand", 0.95, w])
			elif tone != "":
				out.append(["burst_" + tone, "body", 0.8, w])
			else:
				out.append(["hit_crit", "body", 0.75, col])
			out.append(["dust_land", "floor", 1.0, col.lerp(DUST_COLOR, 0.5)])
		"beam":
			if tone in ["holy", "arcane", "fire", "toxic"]:
				out.append(["pillar_" + tone, "stand", 1.05, w])
			elif tone != "":
				out.append(["burst_" + tone, "body", 0.9, w])
			else:
				out.append(["hit_crit", "body", 0.85, col])
			out.append(["hit_heavy", "floor", 1.1, col])
		"storm":
			if tone in ["ice", "fire", "arcane", "dark"]:
				out.append(["vortex_" + tone, "floor", 1.45, w])
			elif type == "flying":
				out.append(["foozle_tornado", "stand", 1.1, w])
			else:
				out.append(["tornado_wind", "stand", 0.95, col.lightened(0.25)])
			if tone != "":
				out.append(["circle_" + tone, "floor", 1.2, w])
			else:
				out.append(["dust_land", "floor", 1.1, col])
		"heal":
			out.append(["pillar_holy", "stand", 1.15, w, "self"])
			out.append(["burst_holy", "body", 0.8, w, "self"])
			out.append(["circle_holy", "floor", 1.2, w, "self"])
		"guard":
			var shield := "shield_blue"
			if tone in ["arcane", "holy", "toxic"]:
				shield = "shield_" + tone
			out.append([shield, "body", 0.85, w, "self"])
			out.append(["hit_heavy", "floor", 1.15, SHIELD_COLOR])
			out.append(["circle_ice", "floor", 1.0, w, "self"])
		_:
			if tone != "":
				# Not foozle_explosion: fire blasts already play it in the profile impact, and two copies enlarge its dark opening disc.
				out.append(["burst_" + tone, "body", 1.0, w])
			elif earthy:
				out.append(["foozle_rocks", "stand", 0.9, w])
			else:
				out.append(["hit_crit", "body", 0.9, col])
			out.append(["hit_heavy", "floor", 1.2, col])
			if tone in ["ice", "arcane", "holy", "toxic"]:
				out.append(["shards_" + tone, "body", 0.75, w])
	return out


# Returns the number of sprites created. Low-effect mode creates only the first usable one.
func _ult_spawn(recipe: Array, at: Vector2, self_at: Vector2, size: float, life: float) -> int:
	var n := 0
	for item in recipe:
		var piece: Array = item
		var frames: Dictionary = AssetVfx.frames(str(piece[0]))
		if frames.is_empty():
			continue
		var feet: Vector2 = self_at if piece.size() > 4 and str(piece[4]) == "self" else at
		var s: float = size * float(piece[2])
		# Limit the magnification: a 32 px sprite stretched to the full radius turns into blocks. Flattened art may go wider.
		var cell: float = (frames["regions"] as Array)[0].size.x
		s = minf(s, maxf(128.0, cell * 2.6) * (1.4 if str(piece[1]) == "floor" else 1.0))
		var tint: Color = piece[3]
		match str(piece[1]):
			"floor":
				_ground_assets.spawn_asset(feet, s, frames, life + 0.15, true, tint)
			"stand":
				_pfx.spawn_asset(feet - Vector2(0, s * 0.42), s, frames, life, false, tint)
			_:
				_pfx.spawn_asset(feet - Vector2(0, BODY_HEIGHT * 1.2), s, frames, life, false, tint)
		n += 1
		if is_low_effects():
			break
	return n


# Strip of coloured art along a beam; only fire, ice, violet and poison have one. Returns the number of sprites.
func _ult_beam(line: Dictionary, type: String) -> int:
	var tone: String = AssetVfx.PALETTE.get(type, "")
	if tone == "dark":
		tone = "arcane"
	var frames: Dictionary = AssetVfx.frames("beam_" + tone) if tone != "" else {}
	if frames.is_empty():
		return 0
	_pfx.spawn_asset_beam(line["from"], line["to"], clampf(float(line["width"]) * 0.9, 30.0, 64.0), frames, 0.5)
	return 1


# Charge-up for the whole windup. Low-effect mode keeps only the circle under the feet.
func _ult_charge(v, move_id: String, windup: float) -> void:
	var type := _move_palette(_move(move_id))
	var col := _move_color(move_id)
	var tone: String = AssetVfx.PALETTE.get(type, "")
	var bk := _body_vfx_scale(v)
	var ring: Array = ["circle_" + (tone if tone != "" else "holy"), "floor", 1.0, Color.WHITE]
	var n := _ult_spawn([ring], v.position, v.position, 104.0 * bk, maxf(0.3, windup))
	if not is_low_effects():
		var pillar: Dictionary = AssetVfx.frames("pillar_" + tone) if tone != "" else {}
		if not pillar.is_empty():
			var ps := 96.0 * bk
			_pfx.spawn_asset(v.position - Vector2(0, ps * 0.42), ps, pillar, minf(maxf(0.4, windup), 0.8))
			n += 1
		else:
			_fx.spawn_pillars(v.position, col, minf(maxf(0.4, windup), 0.9))
		_fx.spawn_prim("converge", _body(v), _body(v), col.lightened(0.2), {"r": 86.0 * bk, "n": 12, "life": maxf(0.3, windup)})
	_ult_note("telegraph", str(_move(move_id).get("ultimate_pattern", "")), "", n)


# Pauses only the units this pulse hit and returns the time held. Low-effect mode never pauses.
func _ult_hit_stop(hits: Array) -> float:
	if is_low_effects():
		return 0.0
	var held := 0.0
	for uid in hits:
		var v = _views.get(str(uid))
		if v != null and v.is_drawable():
			held = maxf(held, v.hit_stop(ULT_HIT_STOP))
	return held


# Takes the larger strength instead of adding up. Pulses must wait ULT_SHAKE_REST / ULT_FLASH_REST after the last
# one ended; force skips that wait for the single resolve of each cast. Low-effect mode neither shakes nor flashes.
func _ult_kick(shake_k: float, flash_k: float, flash_col: Color, force: bool) -> void:
	if is_low_effects():
		return
	if shake_k > 0.0 and (force or _time >= _ult_shake_until + ULT_SHAKE_REST):
		var amp := SHAKE_AMP * minf(shake_k, ULT_SHAKE_MAX)
		var life := SHAKE_LIFE * clampf(0.4 + 0.5 * shake_k, 0.5, 1.0)
		if amp * life / SHAKE_LIFE > get_shake_strength():
			_shake_t = life
			_shake_amp = amp
			_ult_shake_until = _time + life
	if flash_k > 0.0 and (force or _time >= _ult_flash_until + ULT_FLASH_REST):
		var ft := FLASH_LIFE * clampf(flash_k, 0.0, 1.0)
		if ft > _flash_t:
			_flash_t = ft
			_flash_color = flash_col
			_ult_flash_until = _time + ft


func _ult_note(phase: String, pattern: String, family: String, sprites: int) -> void:
	_ult_log.append({"phase": phase, "pattern": pattern, "family": family, "sprites": sprites})
	if _ult_log.size() > 32:
		_ult_log.pop_front()


static func _quiet_signature_field(move_id: String) -> bool:
	return move_id.get_slice("@", 0) in ["blast_burn", "hydro_cannon", "canon_hydro_cannon", "frenzy_plant", "canon_future_sight"]


func _show_followon_interaction(event: Dictionary) -> void:
	var at := to_display(_vec(event["position"])) - Vector2(0, BODY_HEIGHT)
	match event["type"]:
		"reflect_stance_hit":
			var left := int(event["charges"])
			_fx.spawn_signature_scene("gem_mirror_fracture", at, at + Vector2.UP * 28.0,
				29.0 if left > 0 else 36.0, 0.29 if left > 0 else 0.49, true, "",
				Color("cfb2f0") if left > 0 else Color("f7e6fe"))
			if left == 0:
				_fx.spawn_debris(at, Color("c9a4e4"), 6, 0.58)
		"chime_interrupted":
			var target = _views.get(str(event["target_id"]))
			_show_cast_break(target, str(event["interrupted_move_id"]), at)
			_fx.spawn_signature_scene("chime_cut_note", at, at + Vector2.UP * 15.0, 27.0, 0.42, true)
		"ribbon_shot_bent", "compression_shot_bent", "pressure_shot_bent":
			var old := dir_to_display(_vec(event["previous_direction"])).normalized()
			var direction := dir_to_display(_vec(event["direction"])).normalized()
			_fx.spawn_streak(at - old * 28.0, at, Color("7cddf7"), 0.48)
			_fx.spawn_streak(at, at + direction * 39.0, Color("e1fcff"), 0.54)
			_fx.spawn_sparks(at, Color("b4f2ff") if event["type"] == "ribbon_shot_bent" else Color("e3b9fa"), 6, 26.0, 0.40)
		"plate_charged", "plate_counter_hit":
			var axis := dir_to_display(_vec(event["direction"])).normalized()
			_fx.spawn_hit_arc(at, axis, 31.0, 6.0, Color("ffe18d"), 0.53, false)
			_fx.spawn_debris(at + axis * 12.0, Color("ceb392"), 8, 0.62)
		"spore_rolled":
			var ground := to_display(_vec(event["position"]))
			var origin := to_display(_vec(event["origin"]))
			_fx.spawn_streak(origin, ground, Color("d4dc83"), 0.48)
			_fx.spawn_signature_scene("spore_roll_dust", origin, ground, 19.0, 0.45, true)
			_ground.landing(ground, 17.0)
		"spore_planted":
			for site in event.get("sites", []):
				_ground.landing(to_display(_vec(site)), 12.0)
		"spore_shot", "spore_stepped":
			var ground := to_display(_vec(event["position"]))
			var stepped: bool = event["type"] == "spore_stepped"
			_fx.spawn_signature_scene("spore_crushed" if stepped else "spore_shattered", ground,
				ground + Vector2.UP * 15.0, 19.0 if stepped else 26.0, 0.42, true)
		"ridge_raised", "ridge_broken":
			var ground := to_display(_vec(event["position"]))
			_fx.spawn_debris(ground, Color("d9865c"), 10, 0.68)
			_ground.landing(ground, 34.0)
		"wave_split_at_barrel":
			var ground := to_display(_vec(event["position"]))
			var flow := dir_to_display(_vec(event["direction"])).normalized()
			_fx.spawn_signature_scene("ocean_barrel_parting", ground, ground + flow * 30.0, 37.0, 0.63, true)
		"compression_pull":
			var axis := dir_to_display(_vec(event["direction"])).normalized()
			_fx.spawn_streak(at - axis * 27.0, at + axis * 20.0, Color("ebc5ff"), 0.47)


func _show_cast_break(caster, move_id: String, at: Vector2) -> void:
	if caster != null:
		caster.on_attack_interrupted(move_id)
		at = _body(caster)
	var tint := _move_color(move_id).lightened(0.42)
	var facing := SpriteLibrary.dir_vector(caster.dir) if caster != null else Vector2.RIGHT
	var break_at := at + facing * 11.0
	var fragments := PackedVector2Array()
	for i in 7:
		var ray := Vector2.from_angle(float(i) * TAU / 7.0 + 0.36)
		fragments.append(break_at + ray * (10.0 + float(i % 2) * 5.0))
	_fx.spawn_shards(fragments, break_at, tint, 0.61)
	_fx.spawn_sparks(break_at, Color("fff2c9"), 10, 39.0, 0.49)
	_fx.spawn_hit_arc(break_at, -facing, 28.0, 4.5, Color("e1faff"), 0.28, false)


func _show_hoenn_interaction(event: Dictionary) -> void:
	var at := to_display(_vec(event["position"]))
	var body := at - Vector2(0, BODY_HEIGHT)
	var type := str(event["type"])
	var direction := dir_to_display(_vec(event.get("direction", Vector2.RIGHT))).normalized()
	match type:
		"tether_snapped":
			var from := to_display(_vec(event["origin"])) - Vector2(0, BODY_HEIGHT)
			var to := to_display(_vec(event["target"])) - Vector2(0, BODY_HEIGHT)
			_fx.spawn_streak(from, body.lerp(from, 0.22), Color("ac7fec"), 0.43)
			_fx.spawn_streak(to, body.lerp(to, 0.22), Color("ac7fec"), 0.43)
			_fx.spawn_sparks(body, Color("f7d4ff"), 5, 24.0, 0.34)
		"tether_retracted":
			var from := to_display(_vec(event["origin"])) - Vector2(0, BODY_HEIGHT)
			_fx.spawn_signature_scene("tether_reel", body, from, 17.0, 0.46, true)
		"dash_bent":
			var heading := dir_to_display(_vec(event["previous_direction"])).normalized()
			var from := to_display(_vec(event["origin"])) - Vector2(0, BODY_HEIGHT)
			_fx.spawn_hit_arc(body, (body - from).normalized(), 28.0, 5.0, Color("7bd9f5"), 0.36, false)
			_fx.spawn_streak(from, body, Color("b4eafa"), 0.36)
			_fx.spawn_streak(at - heading * 52.0, at, Color("9bafbb"), 0.58)
			_fx.spawn_streak(at, at + direction * 56.0, Color("8ae6fc"), 0.65)
			_fx.spawn_signature_scene("magnet_dash_redirect", at, at + direction * 33.0, 22.0, 0.36, true)
		"projectile_wind_bent":
			var heading := dir_to_display(_vec(event["previous_direction"])).normalized()
			_fx.spawn_streak(body - heading * 21.0, body, Color("dfbd79"), 0.4)
			_fx.spawn_streak(body, body + direction * 27.0, Color("ffe0a1"), 0.46)
			_fx.spawn_signature_scene("crosswind_turn", body, body + direction * 32.0, 28.0, 0.44, true)
		"toss_clamped":
			_fx.spawn_sparks(body, Color("ffda89"), 5, 22.0, 0.18)
		"toss_rescued":
			var across := direction.orthogonal()
			for side in [-1.0, 1.0]:
				_fx.spawn_streak(body, body + across * (29.0 * side), Color("ffe29f"), 0.45)
			_fx.spawn_sparks(body, Color("fff0c2"), 8, 32.0, 0.37)
			_fx.spawn_signature_scene("jaw_unlock", body, body + direction * 24.0, 43.0, 0.37, true)


func _draw_crosswind(ci: CanvasItem, center: Vector2, radius: float, axis: Vector2, opacity: float) -> void:
	ci.draw_circle(center, radius, Color("b2865c", 0.22 * opacity))
	var side := axis.orthogonal()
	for lane in (9 if is_low_effects() else 17):
		var across := (fposmod(float(lane) * 0.618, 1.0) * 1.8 - 0.9) * radius
		var half := sqrt(maxf(0.0, radius * radius - across * across))
		var slide := fposmod(_time * 1.33 + float(lane) * 0.279, 1.0)
		var tail := lerpf(-half, half, slide)
		var head := minf(half, tail + 11.0 + float(lane % 4) * 3.0)
		var fade := sin(slide * PI) * opacity
		var lane_center := center + side * across
		var root := lane_center + axis * tail
		var end := lane_center + axis * head
		ci.draw_polyline(PackedVector2Array([root, root.lerp(end, 0.58) + side * sin(slide * PI) * 3.3, end]),
			Color("f6d495", 0.74 * fade), 1.8, true)


func _draw_field_zones(ci: CanvasItem) -> void:
	var source: Variant = sim.get("field_zones")
	if not source is Array:
		return
	for field in source:
		if not field is Dictionary:
			continue
		var kind := str(field.get("kind", ""))
		var center := to_display(_vec(field.get("center", Vector2.ZERO)))
		var radius := float(field.get("radius", 100.0))
		var duration := maxf(0.1, float(field.get("duration", 7.0)))
		var fraction := clampf(float(field.get("time_left", 0.0)) / duration, 0.0, 1.0)
		var col: Color = TERRAIN_COLORS.get(kind, Color.WHITE)
		if kind == "ember_pool":
			EffectLayer.draw_ember_pool(ci, center, radius, duration * (1.0 - fraction), minf(1.0, fraction * 5.0))
			continue
		if kind == "fire_vortex":
			_draw_fire_vortex(ci, field, false)
			continue
		if kind == "mudflat":
			var opacity := minf(1.0, fraction * 5.0)
			ci.draw_circle(center, radius, Color("665843", 0.44 * opacity))
			ci.draw_arc(center, radius, 0.0, TAU, 40, Color(col, 0.60 * opacity), 2.5, true)
			for i in (8 if is_low_effects() else 16):
				var angle := float(i) * 2.40
				var bubble := center + Vector2.from_angle(angle) * radius * sqrt(fposmod(i * 0.63, 1.0)) * 0.84
				var pulse := fposmod(_time * 0.55 + i * 0.71, 1.0)
				ci.draw_arc(bubble, 2.0 + pulse * 7.0, 0.0, TAU, 12, Color("c9b998", 0.36 * (1.0 - pulse) * opacity), 1.5, true)
			continue
		if kind == "sand_trap":
			var owner = _views.get(str(field.get("follow_id", "")))
			if owner != null and owner.visible:
				center = owner.position
			var opacity := minf(1.0, fraction * 6.0)
			if field.has("crosswind_axis"):
				_draw_crosswind(ci, center, radius, dir_to_display(_vec(field["crosswind_axis"])).normalized(), opacity)
				continue
			ci.draw_circle(center, radius, Color("a27852", 0.28 * opacity))
			ci.draw_arc(center, radius, 0.0, TAU, 54, Color("d5b182", 0.47 * opacity), 2.8, true)
			for grain in (28 if is_low_effects() else 65):
				var distance := sqrt(fposmod(float(grain) * 0.618, 1.0)) * radius * 0.96
				var angle := float(grain) * 2.399 + _time * lerpf(1.3, 0.42, distance / radius)
				var grain_at := center + Vector2.from_angle(angle) * distance
				var grain_tint := Color("f7d894", (0.32 + 0.10 * (grain % 4)) * opacity)
				var scrape := Vector2.from_angle(angle).orthogonal()
				ci.draw_line(grain_at - scrape * (1.7 + grain % 3), grain_at, grain_tint, 1.4, true)
			continue
		if _quiet_signature_field(str(field.get("move_id", ""))):
			ci.draw_circle(center, radius, Color(col, 0.045 * fraction))
			for segment in 12:
				var angle := TAU * float(segment) / 12.0
				ci.draw_arc(center, radius, angle, angle + 0.18, 5, Color(col, 0.32 * fraction), 1.5, true)
			continue
		ci.draw_circle(center, radius, Color(col, (0.055 if kind == "time_room" else 0.11) * fraction))
		ci.draw_arc(center, radius, 0.0, TAU, 48, Color(col, 0.65 * fraction), 3.0)
		if kind == "time_room":
			var dial := Color(col.lightened(0.25), 0.75 * fraction)
			var hand_count := 12
			for i in hand_count:
				var direction := Vector2.UP.rotated(TAU * float(i) / float(hand_count))
				ci.draw_line(center + direction * radius * 0.84, center + direction * radius * 0.94, dial, 2.0)
			var interval := float(_move(str(field.get("move_id", ""))).get("field_tick_interval", 0.0))
			if interval > 0.0:
				var step := int(field.get("pulse_index", 0))
				var next := clampf(1.0 - float(field.get("pulse_left", interval)) / interval, 0.0, 1.0)
				var hand := Vector2.UP.rotated((float(step) + smoothstep(0.45, 1.0, next)) * TAU / 12.0)
				var flash := (1.0 - smoothstep(0.0, 0.42, next)) * fraction if step > 0 else 0.0
				var lit := Vector2.UP.rotated(float(step) * TAU / float(hand_count))
				ci.draw_line(center + lit * radius * 0.81, center + lit * radius * 0.97, Color("d4fff0", flash * 0.94), 5.0, true)
				ci.draw_line(center, center + hand * radius * 0.82, dial, 3.1, true)
				var slow_hand := Vector2.UP.rotated((float(step) + next) * TAU / 30.0)
				ci.draw_line(center, center + slow_hand * radius * 0.47, Color("d3adce", 0.69 * fraction), 4.0, true)
				ci.draw_circle(center, 3.0, dial)
			else:
				ci.draw_line(center, center + Vector2.UP.rotated(-_time * 1.8) * radius * 0.6, dial, 3.0)
				ci.draw_line(center, center + Vector2.UP.rotated(-_time * 0.47) * radius * 0.38, dial, 4.0)
		elif kind == "electric" or kind == "ice" or kind == "lava":
			for i in 8:
				var angle := TAU * float(i) / 8.0 + _time * (0.5 if kind == "electric" else 0.15)
				var p := center + Vector2.RIGHT.rotated(angle) * radius * 0.68
				ci.draw_circle(p, 3.0, Color(col, 0.7 * fraction))


func _draw_fire_vortex(ci: CanvasItem, field: Dictionary, front: bool) -> void:
	var center := to_display(_vec(field["center"]))
	var actor = _views.get(str(field.get("follow_id", "")))
	if actor != null and actor.visible:
		center = actor.position
	var left := float(field["time_left"])
	var age := float(field["duration"]) - left
	var alpha := smoothstep(0.0, 0.13, age) * minf(1.0, left / 0.22)
	EffectLayer.draw_fire_vortex(ci, center, float(field["radius"]), age, alpha, front)


func _draw_healing_auras(ci: CanvasItem) -> void:
	var source: Variant = sim.get("ultimate_effects")
	if not source is Array:
		return
	for effect in source:
		if not effect is Dictionary or str(effect.get("pattern", "")) != "healing":
			continue
		var view = _views.get(str(effect.get("owner_id", "")))
		if view != null and view.visible:
			var radius := float(effect.get("radius", 90.0))
			ci.draw_circle(view.position, radius, Color(HEAL_COLOR, 0.06))
			ci.draw_arc(view.position, radius, 0.0, TAU, 48, Color(HEAL_COLOR, 0.55), 2.0)


func _draw_ultimate_clones(ci: CanvasItem) -> void:
	var source: Variant = sim.get("ultimate_effects")
	if not source is Array:
		return
	for effect in source:
		if not effect is Dictionary:
			continue
		var tandem: bool = _move(str(effect["move_id"])).get("pulse_fx") == "tandem_fists"
		if not tandem and str(effect.get("pattern", "")) not in ["clones", "copy_echo"]:
			continue
		var v = _views.get(str(effect.get("owner_id", "")))
		if v == null or not v.visible or not v.is_drawable():
			continue
		var age := float(effect.get("age", 0.0))
		if tandem:
			var phase := age / float(effect["interval"])
			if phase < 1.28:
				# The front-facing attack cell includes the child's visible head in the pouch.
				var pouch: Vector2 = v.position - Vector2(0, BODY_HEIGHT * 0.38)
				var focus := to_display(_vec(effect["center"]))
				var axis := pouch.direction_to(focus)
				var launch := smoothstep(0.22, 0.94, phase)
				var at := pouch.lerp(focus - Vector2(0.0, 13.0), launch * 0.82)
				at += axis.orthogonal() * sin(PI * launch) * 25.0 - Vector2(0.0, sin(PI * launch) * 16.0)
				var alpha := smoothstep(0.04, 0.27, phase) * (1.0 - smoothstep(1.02, 1.28, phase))
				# Loaded at run time: the sprite is part of the optional art package.
				var tex_path := "res://assets/pokemon/kangaskhan/Attack-Anim.png"
				var tex: Texture2D = load(tex_path) if ResourceLoader.exists(tex_path) else null
				if tex != null:
					ci.draw_texture_rect_region(tex, Rect2(at - Vector2(9, 7.5), Vector2(18, 15)), Rect2(33, 41, 6, 5), Color(1.0, 1.0, 1.0, alpha))
				if launch > 0.24:
					ci.draw_line(at, at - axis * 15.0, Color("c9efff", alpha * 0.7), 2.0, true)
			continue
		if effect["pattern"] == "copy_echo":
			var path := str(effect.get("echo_sprite", ""))
			if path != "":
				var echo = sprites.get_sprite_set(path, Color.WHITE)
				var animation = echo.get_anim("attack")
				if animation != null:
					var beat := fposmod(age, float(effect["interval"])) / float(effect["interval"])
					var offset := to_display(_vec(effect["origin"])).lerp(to_display(_vec(effect["center"])), sin(PI * beat) * 0.50)
					var frame: Texture2D = animation.get_frame(v.dir, animation.impact_time() * beat, false)
					if frame != null:
						var image_rect: Rect2 = v.sprite_rect(frame, v.current_scale() * 0.90, echo)
						image_rect.position += offset - v.position
						ci.draw_texture_rect(frame, image_rect, false, Color(0.88, 0.80, 1.0, 0.78 * (1.0 - smoothstep(0.46, 0.60, age))))
			continue
		if bool(effect.get("surround", false)):
			var beat := fposmod(age, float(effect["interval"])) / float(effect["interval"])
			var strike := smoothstep(0.56, 1.0, beat)
			if int(effect["pulse"]) > 0:
				strike = maxf(strike, 1.0 - smoothstep(0.0, 0.23, beat))
			var center := to_display(_vec(effect["center"]))
			var animation = v.sprites.get_anim("attack") if v.sprites != null else null
			if animation == null:
				continue
			var alpha := minf(1.0, age / 0.08) * (1.0 - smoothstep(1.29, 1.50, age))
			var pulse := int(effect["pulse"]) - (1 if beat < 0.3 else 0)
			var attacker := posmod(pulse * 5, 6)
			for i in 6:
				var direction := Vector2.from_angle(TAU * float(i) / 6.0 + 0.26)
				var lunge := strike if i == attacker else 0.0
				var radius := float(effect["radius"]) * lerpf(1.20, 0.58, lunge)
				var at := center + direction * radius
				if lunge > 0.53:
					var near := at.lerp(center, 0.56)
					ci.draw_line(at - Vector2(0, 15), near - Vector2(0, 15), Color("ffe0ec", alpha * lunge * 0.82), 3.2, true)
				var frame: Texture2D = animation.get_frame(SpriteLibrary.dir_index(-direction), animation.impact_time() * lunge, false)
				if frame != null:
					var image_rect: Rect2 = v.sprite_rect(frame, v.current_scale() * 0.75)
					image_rect.position += at - v.position
					ci.draw_texture_rect(frame, image_rect, false, Color(1.0, 0.79, 0.93, (0.57 + lunge * 0.43) * alpha))
			continue
		var tex: Texture2D = v.current_texture()
		if tex == null:
			continue
		for i in 3:
			var angle := TAU * float(i) / 3.0 + age * 0.8
			var offset := Vector2.RIGHT.rotated(angle) * 60.0
			var rect: Rect2 = v.posed_rect(tex, v.current_scale() * 0.88)
			rect.position += offset
			ci.draw_texture_rect(tex, rect, false, Color(0.75, 0.95, 1.0, 0.48))


func _beam_muzzle(caster, feet: Vector2, axis: Vector2) -> Vector2:
	var height := BODY_HEIGHT
	var forward := 0.0
	if caster != null:
		height = caster.head_height() * 0.76
		forward = caster.radius * 0.32
	return feet - Vector2(0, height) + axis * forward


func _draw_sweeping_beam(ci: CanvasItem, effect: Dictionary, move_id: String, color: Color) -> void:
	if effect.get("clash_retreat", false) and UltimatePatterns.beam_guarded(effect):
		return
	var move := _move(move_id)
	var paths := UltimatePatterns.beam_paths(UltimatePatterns.beam_geometry(effect), move, arena_size)
	if not UltimatePatterns.beam_visible(effect, move):
		var left := float(effect["next_pulse"]) - float(effect["age"])
		if move_id == "johto_ampharos_zap_cannon" and left < 0.34:
			var lamp = _views.get(str(effect["owner_id"]))
			if lamp != null and lamp.visible:
				var tail: Vector2 = _body(lamp, 0.57) - SpriteLibrary.dir_vector(lamp.dir) * lamp.radius * 0.74
				var charge := 1.0 - clampf(left / 0.34, 0.0, 1.0)
				ci.draw_circle(tail, 4.8 + charge * 5.5, Color("fed676", 0.71 + charge * 0.27))
		if move_id == "hoenn_vanishing_beam" and int(effect["pulse"]) < int(move["pulse_count"]) and left <= 0.23:
			for lane in paths:
				var lane_from := to_display(_vec(lane["origin"]))
				var heading := dir_to_display(_vec(lane["direction"]))
				var lane_len := float(lane["length"])
				var opacity := lerpf(0.27, 0.66, 1.0 - clampf(left / 0.23, 0.0, 1.0))
				_draw_lane_outline(ci, lane_from, heading, lane_len, float(lane["width"]), Color("bbecff", opacity))
		return
	var caster = _views.get(str(effect["owner_id"]))
	var altitude := BODY_HEIGHT
	for i in paths.size():
		var ray := paths[i]
		var feet := to_display(_vec(ray["origin"]))
		var axis := dir_to_display(_vec(ray["direction"]))
		var length := float(ray["length"])
		var width := float(ray["width"])
		var reflected: bool = i > 0 and move.get("beam_layout") == "bounce"
		var detached: bool = i > 0 and (reflected or move.get("beam_layout") == "segmented")
		var muzzle := feet - Vector2(0, altitude) if detached else _beam_muzzle(caster, feet, axis)
		var forehead := move_id == "canon_hydro_pump" and caster != null and not detached
		if forehead:
			muzzle = feet - Vector2(0, caster.head_height() * 0.91) + axis * caster.radius * 0.43
			ci.draw_circle(muzzle, 4.2, Color("fff1be", 0.91))
		altitude = feet.y - muzzle.y
		var tip := feet + axis * length - Vector2(0, altitude)
		_fill_rect_dir(ci, feet, axis, length, width, Color(color, 0.16 if forehead else 0.10))
		var beam_color := color
		if reflected and move_id == "johto_lugia_aeroblast":
			beam_color = Color("a0efd6")
		EffectLayer.draw_tracking_stream(ci, muzzle, tip, width * (0.50 if forehead else 1.0),
			-_time if reflected else _time, beam_color, String(move["beam_style"]))
		if reflected:
			ci.draw_arc(muzzle, 14.0 + 4.0 * sin(_time * 14.0), axis.angle() - 1.61, axis.angle() + 1.61,
				22, Color(beam_color.lightened(0.60), 0.77), 3.6, true)


func _draw_recoiling_beams(ci: CanvasItem) -> void:
	for i in range(_beam_locks.size() - 1, -1, -1):
		if float(_beam_locks[i]["end"]) <= _time:
			_beam_locks.remove_at(i)
			continue
		var ev: Dictionary = _beam_locks[i]["event"]
		var a = _views.get(str(ev["caster_id"]))
		var b = _views.get(str(ev["reply_id"]))
		if a == null or b == null or not a.visible or not b.visible:
			continue
		var point := to_display(_vec(ev["position"]))
		var drift := sin((_time - float(_beam_locks[i]["start"])) * TAU * 0.9) * 10.0
		var struggle: Vector2 = a.position.direction_to(b.position) * drift
		var contact := point + struggle - Vector2(0.0, (a.head_height() + b.head_height()) * 0.38)
		var ids := [String(ev["move_id"]), String(ev["reply_move_id"])]
		var fighters := [a, b]
		for side in 2:
			var actor = fighters[side]
			var axis: Vector2 = actor.position.direction_to(point)
			var mid: String = ids[side]
			var muzzle := _beam_muzzle(actor, actor.position, axis)
			var move := _move(mid)
			var style := String(move.get("beam_style", "energy"))
			var color := _move_color(mid)
			if move.get("beam_layout") == "twin":
				var gap := axis.orthogonal() * 13.0
				EffectLayer.draw_tracking_stream(ci, muzzle + gap, contact, 26.0, _time, color, style)
				EffectLayer.draw_tracking_stream(ci, muzzle - gap, contact, 26.0, _time, color, style)
			else:
				EffectLayer.draw_tracking_stream(ci, muzzle, contact, 36.0, _time, color, style)
		if ev.has("clash_id"):
			EffectLayer.draw_beam_struggle(ci, contact, a.position.direction_to(b.position), drift, _time)


func _toss_height(effect: Dictionary, uid: String) -> float:
	var progress := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	var has_rescue := bool(_move(str(effect["move_id"])).get("ally_can_break_grab", false))
	var rise := smoothstep(0.45, 0.68, progress) if has_rescue else smoothstep(0.18, 0.57, progress)
	var drop := 1.0 - smoothstep(0.72 if has_rescue else 0.66, 1.0, progress)
	var height := 78.0 if uid == str(effect["owner_id"]) else 96.0
	return rise * drop * height


func _draw_toss_sprite(ci: CanvasItem, view, effect: Dictionary) -> void:
	var p := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	var has_rescue := bool(_move(str(effect["move_id"])).get("ally_can_break_grab", false))
	if _move(str(effect["move_id"])).get("pulse_fx") == "pincer_toss":
		view.draw_sprite(ci, _time)
		return
	var angle := TAU * smoothstep(0.56 if has_rescue else 0.36, 0.91 if has_rescue else 0.88, p)
	var pivot: Vector2 = (_body(view) + to_display(Vector2(effect["center"]))) * 0.5 - Vector2(0, view.hop_height)
	ci.draw_set_transform(pivot - pivot.rotated(angle), angle)
	view.draw_sprite(ci, _time)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_toss_motion(ci: CanvasItem, effect: Dictionary) -> void:
	var caster = _views.get(str(effect["owner_id"]))
	var grabbed = _views.get(str(effect["grabbed_id"]))
	if caster == null or grabbed == null or not caster.visible or not grabbed.visible:
		return
	var p := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	if effect.get("rescued", false):
		return
	var has_rescue := bool(_move(str(effect["move_id"])).get("ally_can_break_grab", false))
	if has_rescue and p < 0.8:
		_draw_grab_jaw(ci, grabbed, dir_to_display(_vec(effect["direction"])), p)
	if _move(str(effect["move_id"])).get("pulse_fx") == "pincer_toss":
		var held: Vector2 = _body(grabbed) - Vector2(0, grabbed.hop_height)
		var grip: Vector2 = dir_to_display(_vec(effect["direction"]))
		EffectLayer.draw_pinsir_hold(ci, held, grip, 54.0, p)
		return
	var arc_start := 0.56 if has_rescue else 0.22
	if p < arc_start or p > 0.94:
		return
	var center: Vector2 = (_body(caster) + _body(grabbed)) * 0.5 - Vector2(0, (caster.hop_height + grabbed.hop_height) * 0.5)
	var fade := smoothstep(arc_start, 0.73 if has_rescue else 0.44, p) * (1.0 - smoothstep(0.77 if has_rescue else 0.72, 0.95, p))
	var angle := p * TAU * 2.0
	ci.draw_arc(center, 37.0, angle, angle + PI * 0.87, 24, Color("ee9a5f", fade * 0.68), 4.0, true)
	ci.draw_arc(center, 30.0, angle + 0.35, angle + PI * 0.73, 18, Color("ffe3ae", fade * 0.85), 2.0, true)


func _draw_grab_jaw(ci: CanvasItem, grabbed, heading: Vector2, progress: float) -> void:
	var body: Vector2 = _body(grabbed) - Vector2(0, grabbed.hop_height)
	EffectLayer.draw_mawile_jaw(ci, body, heading, 45.0, smoothstep(0.0, 0.18, progress), 1.0 - smoothstep(0.66, 0.80, progress))


func _draw_shadow_tether(ci: CanvasItem, effect: Dictionary) -> void:
	if effect.get("cut", false):
		return
	var caster = _views.get(str(effect["owner_id"]))
	var target = _views.get(str(effect["target_id"]))
	if caster == null or target == null or not caster.visible or not target.visible:
		return
	var from: Vector2 = _body(caster)
	var to: Vector2 = _body(target)
	var normal := from.direction_to(to).orthogonal()
	var rope := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0
		rope.append(UltimatePatterns.tether_point(from, to, effect, t))
	ci.draw_polyline(rope, Color("442459", 0.9), 5.0, true)
	ci.draw_polyline(rope, Color("d8a9fa", 0.92), 2.0, true)
	for i in [3, 6, 9]:
		var at := rope[i]
		ci.draw_line(at - normal * 3.0, at + normal * 3.0, Color("f7dbff", 0.8), 1.5, true)


func _draw_flame_breath(ci: CanvasItem, effect: Dictionary) -> void:
	var caster = _views.get(str(effect["owner_id"]))
	if caster == null or not caster.breath_active:
		return
	var cone := UltimatePatterns.breath_geometry(effect, arena_size)
	var feet := to_display(_vec(cone["origin"]))
	var axis := dir_to_display(_vec(cone["direction"]))
	var length := float(cone["length"])
	var half := float(cone["half_angle"])
	var muzzle := feet - Vector2(0, caster.head_height() * 0.68)
	var fade := 1.0 - smoothstep(float(effect["duration"]) - 0.10, float(effect["duration"]), float(effect["age"]))
	_fill_cone(ci, feet, axis.angle(), half, length, Color("ff9b4a", fade * 0.17))
	match str(effect.get("move_id", "")):
		"adventure_ember_breath":
			EffectLayer.draw_ground_flame_fan(ci, feet + axis * 8.0, axis, length, half, _time, fade)
		"adventure_kiln_breath":
			EffectLayer.draw_flame_breath(ci, muzzle + axis * caster.radius * 0.39, axis, length, half, _time, fade, true)
		_:
			EffectLayer.draw_flame_breath(ci, muzzle, axis, length, half, _time, fade)


func _draw_reaction_object(ci: CanvasItem, effect: Dictionary) -> void:
	if effect.get("spent", false):
		return
	var phase := clampf(float(effect["age"]) / float(effect["duration"]), 0.0, 1.0)
	if effect["pattern"] == UltimatePatterns.REPRISAL:
		var owner = _views.get(str(effect["owner_id"]))
		if owner != null and owner.visible and effect.get("charged", false):
			var axis := SpriteLibrary.dir_vector(owner.dir)
			var at := _body(owner) + axis * 11.0
			ci.draw_arc(at, 17.0, axis.angle() - 0.82, axis.angle() + 0.82, 12, Color("ffd583", 0.76), 3.0, true)
		return
	var at := to_display(_vec(effect["center"]))
	if effect["pattern"] == UltimatePatterns.SPORE:
		var fall := smoothstep(0.0, 0.20, float(effect["age"]))
		var seed_index := float(effect.get("seed", 0))
		var breath := 0.5 + 0.5 * sin(_time * 7.0 + seed_index)
		var bulge := 1.0 + breath * 2.0
		var fade := 1.0 - smoothstep(0.86, 1.0, phase)
		ci.draw_circle(at, float(effect["radius"]), Color("7c9b4e", 0.24 * fade * fall))
		ci.draw_arc(at, float(effect["radius"]), 0.0, TAU, 24, Color("d8eb85", 0.60 * fade * fall), 1.5, true)
		at.y -= (1.0 - fall) * (18.0 + seed_index * 4.0)
		ci.draw_circle(at + Vector2(0, -6), 10.0 + bulge, Color("474c32"))
		for i in 5:
			var seed := at + Vector2.from_angle(float(i) * 2.4) * (bulge + 3.0) - Vector2(0, 7)
			ci.draw_circle(seed, 3.6, Color("bdd583"))
			ci.draw_circle(seed - Vector2(1.1, 1.0), 1.2, Color("eff5b4"))
		return
	var rise := smoothstep(0.0, 0.22, float(effect["age"]))
	var fade := 1.0 - smoothstep(0.82, 1.0, phase)
	for i in range(-2, 3):
		var p := at + Vector2(float(i) * 7.0, float(abs(i)) * 2.0)
		var h := (31.0 - absf(float(i)) * 6.0) * rise
		var slab := PackedVector2Array([p + Vector2(-9, 3), p + Vector2(-5, -h), p + Vector2(4, -h - 3.0), p + Vector2(8, -2)])
		ci.draw_colored_polygon(slab, Color("5d3730", 0.9 * fade))
		ci.draw_line(slab[1], slab[2], Color("f89458", fade), 2.0, true)


func _draw_reflect_stance(ci: CanvasItem, effect: Dictionary) -> void:
	var owner = _views.get(str(effect["owner_id"]))
	if owner == null or not owner.visible or int(effect["charges"]) <= 0:
		return
	var profile := _attack_profile(str(effect["owner_id"]), str(effect["move_id"]))
	var radius: float = owner.radius + float(profile.get("reach", 65.0))
	var axis := dir_to_display(_vec(effect["direction"])).normalized()
	var center: Vector2 = _body(owner)
	var amber := float(effect["age"]) < float(effect["ready_at"])
	var fade := clampf((float(effect["duration"]) - float(effect["age"])) * 7.0, 0.0, 1.0)
	var tint := Color("f6db9d") if amber else Color("d7afff")
	var rim := PackedVector2Array()
	var half := deg_to_rad(float(profile.get("arc", 140.0)) * 0.5)
	for i in 9:
		rim.append(center + axis.rotated(lerpf(-half, half, float(i) / 8.0)) * radius)
	for i in range(1, rim.size()):
		ci.draw_colored_polygon(PackedVector2Array([center, rim[i - 1], rim[i]]), Color(tint, 0.07 * fade))
	ci.draw_polyline(rim, Color("4e355f", 0.76 * fade), 7.0, true)
	ci.draw_polyline(rim, Color(tint, 0.9 * fade), 2.4, true)
	if int(effect["charges"]) == 1:
		var tip := rim[4]
		var tangent := axis.orthogonal()
		var crack := PackedVector2Array([tip + tangent * 12.0, tip - axis * 12.0 + tangent * 3.0,
			tip - axis * 6.0 - tangent * 2.0, tip - axis * 24.0 - tangent * 13.0])
		ci.draw_polyline(crack, Color("fff2db", fade * 0.93), 2.6, true)


# Eye landmarks in Rayquaza's eight directional Attack hit frames (176 × 144).
const SKY_FLIGHT_EYES := [
	Vector2(88, 83), Vector2(119, 78), Vector2(109, 45), Vector2(103, 25),
	Vector2(87, 26), Vector2(65, 25), Vector2(65, 46), Vector2(52, 78),
]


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


func _show_sky_flight_ray(event: Dictionary) -> void:
	var caster = _views.get(str(event["unit_id"]))
	var height: float = caster.head_height() * 0.86 if caster != null else BODY_HEIGHT
	var origin := to_display(_vec(event["origin"])) - Vector2(0, height)
	if caster != null and event.has("caster_position"):
		var heading := dir_to_display(_vec(event["flight_heading"]))
		origin = to_display(_vec(event["caster_position"])) + _sky_eye_offset(caster, heading)
	var end := to_display(_vec(event["end"])) - Vector2(0, height * 0.56)
	_fx.spawn_signature_scene("sky_eye_wave", origin, end, float(event["width"]), 0.39, true)
	_fx.spawn_ring(origin, 2.0, 13.0, Color("f5f8b0"), 2.3, 0.19)
	_fx.spawn_sparks(origin, Color("f5f8b0"), 6, 22.0, 0.26)
	for target_id in event["hit_ids"]:
		var target = _views.get(str(target_id))
		if target != null:
			_fx.spawn_hit_arc(_body(target), origin.direction_to(_body(target)), 21.0, 3.7, Color("c9f5a4"), 0.29)


func _draw_sky_flight(ci: CanvasItem, effect: Dictionary) -> void:
	var uid := str(effect["owner_id"])
	var actor = _views.get(uid)
	if actor == null or not actor.visible:
		return
	var points: PackedVector2Array = _sky_wakes.get(uid, PackedVector2Array())
	for i in range(1, points.size()):
		var opacity := float(i) / float(points.size() - 1)
		var side := points[i - 1].direction_to(points[i]).orthogonal()
		var swerve := sin(_time * 12.0 - float(i) * 0.55) * 9.0
		ci.draw_line(points[i - 1], points[i], Color("207d60", 0.24 + opacity * 0.49), 2.0 + opacity * 12.0, true)
		ci.draw_line(points[i - 1] + side * swerve, points[i] + side * swerve, Color("8ff2a7", opacity * 0.76), 2.0 + opacity * 3.8, true)
		if i % 3 == 0:
			ci.draw_circle(points[i] - side * swerve, 1.9 + opacity * 2.0, Color("eefb99", opacity * 0.79), true)
	if effect.has("flight_aim"):
		var heading := dir_to_display(_vec(effect["direction"]))
		var origin: Vector2 = actor.position + heading * actor.radius * 0.62
		var height: float = actor.head_height() * 0.86
		var aim := to_display(_vec(effect["flight_aim"]))
		var tip := origin + origin.direction_to(aim) * minf(origin.distance_to(aim), float(_move(str(effect["move_id"]))["flight_ray_range"]))
		var strength := 1.0 - clampf((float(effect["next_pulse"]) - float(effect["age"])) / 0.19, 0.0, 1.0)
		var eye: Vector2 = actor.position + _sky_eye_offset(actor, SpriteLibrary.dir_vector(actor.dir))
		ci.draw_line(eye, tip - Vector2(0, height * 0.56), Color("d4f58c", 0.22 + strength * 0.34), 1.7, true)
		ci.draw_circle(eye, 3.5 + strength * 4.0, Color("fbffbd", 0.92), true)


func _draw_ultimate_zones(ci: CanvasItem) -> void:
	var source: Variant = sim.get("ultimate_effects")
	if not source is Array:
		return
	for effect in source:
		if not effect is Dictionary or effect.has("clash_id"):
			continue
		var pattern := str(effect.get("pattern", ""))
		if pattern in [UltimatePatterns.SPORE, UltimatePatterns.RIDGE, UltimatePatterns.REPRISAL]:
			_draw_reaction_object(ci, effect)
			continue
		if pattern == UltimatePatterns.REFLECT_STANCE:
			_draw_reflect_stance(ci, effect)
			continue
		if pattern == UltimatePatterns.TETHER:
			_draw_shadow_tether(ci, effect)
			continue
		if pattern == "sky_flight":
			_draw_sky_flight(ci, effect)
			continue
		if effect.has("charge_front"):
			var actor = _views.get(str(effect["owner_id"]))
			if actor != null and actor.visible:
				var start := to_display(_vec(effect["origin"]))
				var end := to_display(_vec(effect["dash_destination"]))
				var style := str(_move(str(effect["move_id"])).get("pulse_fx", ""))
				var heading := start.direction_to(end)
				if style == "boulder_roll":
					EffectLayer.draw_boulder_roll(ci, actor.position, heading, float(effect["width"]), float(effect["age"]))
				elif style in ["leek_dive", "horn_charge"]:
					EffectLayer.draw_charge_edge(ci, actor.position - Vector2(0, 12), heading, float(effect["width"]),
						Color("a7ec78") if style == "leek_dive" else Color("e2a556"), style == "horn_charge")
				elif effect.has("flight_offset"):
					var offset := dir_to_display(_vec(effect["flight_offset"]))
					var travel := clampf(float(effect["age"]) / maxf(float(effect["duration"]), 0.01), 0.0, 1.0)
					var tangent := (end - start + offset * PI * cos(travel * PI)).normalized()
					EffectLayer.draw_crescent_dive(ci, actor.position, tangent, end, float(effect["width"]) * 0.5, travel)
				elif style == "flare_charge":
					EffectLayer.draw_flare_charge(ci, start, actor.position, end, float(effect["width"]), _time)
				else:
					EffectLayer.draw_committed_charge(ci, start, actor.position, end, float(effect["width"]), style == "steel_dive")
			continue
		if bool(effect.get("eruption", false)):
			var first := int(effect["pulse"])
			for index in range(first, mini(first + 2, 5)):
				var site := to_display(UltimatePatterns.eruption_site(effect, index, arena_size))
				var radius := UltimatePatterns.eruption_radius(index)
				var alpha := 0.66 if index == first else 0.28
				ci.draw_circle(site, radius, Color("ce5829", alpha * 0.28))
				ci.draw_arc(site, radius, 0.0, TAU, 26, Color("ff9a49", alpha), 2.0, true)
			continue
		if pattern == "quake" and _move(str(effect["move_id"])).get("pulse_fx") == "steel_ram":
			var caster = _views.get(str(effect["owner_id"]))
			if caster != null and caster.visible:
				var origin := to_display(_vec(effect["origin"]))
				var direction := dir_to_display(_vec(effect["direction"]))
				var tail: Vector2 = caster.position - direction * minf(56.0, origin.distance_to(caster.position))
				var side: Vector2 = direction.orthogonal() * caster.radius * 0.72
				for sign_side in [-1.0, 1.0]:
					var offset: Vector2 = side * sign_side
					ci.draw_line(tail + offset, caster.position + offset, Color("8d6851", 0.7), 6.0, true)
					for section in 3:
						var at: Vector2 = caster.position - direction * (19.0 * section) + offset
						if (at - origin).dot(direction) > 0.0:
							ci.draw_line(at, at - direction * 9.0 + Vector2.UP * (7.0 + 4.0 * section),
								Color("b8c6c0", 0.64 - 0.13 * section), 3.0, true)
					for i in 4:
						var phase := fposmod(_time * 3.1 + i * 0.27, 1.0)
						var dust: Vector2 = caster.position.lerp(tail, phase) + offset
						ci.draw_circle(dust, 4.0 + phase * 5.0, Color("e5b58c", 0.55 * (1.0 - phase)), true)
			continue
		if pattern == "breath":
			_draw_flame_breath(ci, effect)
			continue
		if pattern in ["shell_spin", "orbiting_blades"]:
			var owner = _views.get(str(effect["owner_id"]))
			if owner != null and owner.visible:
				if _attack_profile(str(effect["owner_id"]), str(effect["move_id"])).get("wind_coil", false):
					var axis := SpriteLibrary.dir_vector(owner.dir)
					EffectLayer.draw_wind_coil(ci, owner.position, axis, float(effect["length"]), float(effect["age"]), float(effect["duration"]))
				else:
					EffectLayer.draw_combat_orbit(ci, owner.position, float(effect["length"]), float(effect["age"]), pattern == "shell_spin")
			continue
		if pattern == "tail_wave":
			if int(effect["pulse"]) == 0:
				EffectLayer.draw_tail_windup(ci, to_display(_vec(effect["origin"])), dir_to_display(_vec(effect["direction"])),
					float(effect["length"]), float(effect["half_angle"]), float(effect["age"]) / float(effect["interval"]))
			continue
		if pattern == "toss":
			_draw_toss_motion(ci, effect)
			continue
		if not ["delayed", "orb", "storm", "aura", "laser", "channel", "spikes", "ring", "counter", "healing"].has(pattern):
			continue
		var move_id := str(effect.get("move_id", ""))
		var move := _move(move_id)
		if move_id == "canon_rage_fist@primeape" and int(effect.get("stored_damage", 0)) > 0:
			var ape = _views.get(str(effect["owner_id"]))
			if ape != null and ape.visible:
				var force := clampf(float(effect["stored_damage"]) / 90.0, 0.12, 1.0)
				var direction := SpriteLibrary.dir_vector(ape.dir)
				EffectLayer.draw_rage_knuckle(ci, _body(ape, 0.64) + direction * 12.0, direction, force, _time)
		var band := clampf(float(move.get("pulse_band_width", 0.0)), 0.0, 54.0)
		var c := to_display(_vec(effect.get("center", Vector2.ZERO)))
		if not effect.has("wave_front") and band <= 0.0 and ["aura", "ring", "counter", "healing"].has(pattern) and _views.has(str(effect.get("owner_id", ""))):
			c = _views[str(effect.get("owner_id", ""))].position
		var col := _move_color(move_id)
		var age := float(effect.get("age", 0.0))
		var duration := maxf(0.1, float(effect.get("duration", 1.0)))
		var pulse := 0.6 + 0.4 * sin(_time * 8.0)
		var style := _signature_scene(move_id, _views.get(str(effect.get("owner_id", ""))))
		var effect_radius := float(effect["radius"])
		var pulse_index := int(effect["pulse"])
		if style == "rescue_wings":
			var approach := 1.0 - clampf((float(effect["next_pulse"]) - age) / float(effect["interval"]), 0.0, 1.0)
			var spread := lerpf(0.69, 0.84, approach) if pulse_index == 0 else lerpf(0.11, 0.94, approach)
			EffectLayer.draw_rescue_wings(ci, c, effect_radius, spread, 0.53 + approach * 0.19)
			continue
		if style == "ground_whiteout":
			EffectLayer.draw_ground_whiteout(ci, c, effect_radius, age, 0.74)
			continue
		if style == "whiteout":
			if pulse_index < int(move["pulse_count"]):
				var next_radius := UltimatePatterns.delayed_pulse_radius(move, effect_radius, pulse_index)
				var phase := 1.0 - clampf((float(effect["next_pulse"]) - age) / float(effect["interval"]), 0.0, 1.0)
				if pulse_index > 0:
					ci.draw_arc(c, next_radius, 0.0, TAU, 48, Color("d5f4ff", 0.37 + 0.41 * phase), 2.5, true)
				EffectLayer.draw_whiteout_shower(ci, c, next_radius, pulse_index, lerpf(0.21, 1.0, phase) if pulse_index == 0 else phase)
			continue
		if pattern == "healing":
			if move.has("wind_funnels"):
				var sites := UltimatePatterns.wind_funnel_sites(_vec(effect["center"]), float(effect["radius"]), move, age)
				var flyer = _views.get(str(effect["owner_id"]))
				var shift: Vector2 = flyer.position - to_display(_vec(effect["center"])) if flyer != null else Vector2.ZERO
				var glow := 0.5 + 0.5 * cos((float(effect["next_pulse"]) - age) * TAU / float(effect["interval"]))
				for i in sites.size():
					EffectLayer.draw_cloud_funnel(ci, to_display(sites[i]) + shift, float(move["funnel_radius"]), age + float(i) * 0.19, glow)
				continue
			if style != "sunlight":
				continue
		if style == "wishfall":
			if pulse_index >= int(move["pulse_count"]):
				continue
			var phase := 1.0 - clampf((float(effect["next_pulse"]) - age) / float(effect["interval"]), 0.0, 1.0)
			_draw_wishfall_warning(ci, _vec(effect["center"]), float(effect["radius"]), move, pulse_index,
				lerpf(0.45, 1.0, phase) if pulse_index == 0 else phase)
			continue
		if style == "precipice_blade":
			EffectLayer.draw_precipice_blade(ci, c, float(effect["radius"]), clampf(age / duration, 0.0, 1.0))
			continue
		if effect.has("wave_front") and style == "tidal_crest":
			var covers: Array = []
			for cover: Dictionary in effect.get("wave_covers", []):
				covers.append({"center": to_display(_vec(cover["center"])), "radius": cover["radius"]})
			EffectLayer.draw_tidal_crest(ci, c, float(effect["wave_front"]), float(move["wave_depth"]), age, covers)
		elif effect.has("wave_front"):
			EffectLayer.draw_expanding_crest(ci, c, float(effect["wave_front"]), float(move["wave_depth"]), age, style == "sludge_crest")
		elif style in ["thunder_crown", "paw_crescendo", "fire_bloom", "fire_glyph"]:
			var next_radius := UltimatePatterns.delayed_pulse_radius(move, float(effect["radius"]), int(effect["pulse"]))
			var phase := fposmod(age, float(effect["interval"])) / float(effect["interval"])
			ci.draw_circle(c, next_radius, Color(col, 0.09 + phase * 0.09))
			ci.draw_arc(c, next_radius, 0.0, TAU, 38, Color(col.lightened(0.52), 0.28 + 0.45 * phase), 2.1, true)
			if style == "fire_glyph" and int(effect["pulse"]) == 0:
				EffectLayer.draw_fire_blast_glyph(ci, c, next_radius, phase, Color("ff8e4d"), phase * 0.37)
		elif style == "water_whirlpool":
			EffectLayer.draw_whirlpool(ci, c, float(effect["radius"]), age, 0.81)
		elif style in ["prism_crush", "shadow_implode", "icicle_fall", "hammer_fist", "tandem_fists"]:
			var phase := fposmod(age, float(effect["interval"])) / float(effect["interval"])
			var radius := float(effect["radius"])
			ci.draw_circle(c, radius, Color(col, 0.08 + 0.10 * phase))
			ci.draw_arc(c, radius, 0.0, TAU, 40, Color(col.lightened(0.42), 0.68), 2.0, true)
			ci.draw_arc(c, radius * lerpf(1.0, 0.13, phase), 0.0, TAU, 36, Color(col, 0.29), 1.5, true)
		elif move.get("compression", false):
			var beat := clampi(int(effect["pulse"]), 0, 2)
			var radius := UltimatePatterns.delayed_pulse_radius(move, float(effect["radius"]), beat)
			var phase := fposmod(age, float(effect["interval"])) / float(effect["interval"])
			EffectLayer.draw_compression(ci, c, radius, phase, beat)
		elif style in ["earth_heave", "sacred_feather", "psychic_lift", "sunlight"]:
			var phase := fposmod(age, float(effect["interval"])) / float(effect["interval"]) if style == "sunlight" else clampf(age / duration, 0.0, 1.0)
			EffectLayer.draw_delayed_impact(ci, style, c, float(effect["radius"]), phase)
		elif style == "voice_pressure":
			var actor = _views.get(str(effect["owner_id"]))
			if actor != null:
				var heading := SpriteLibrary.dir_vector(actor.dir)
				var mouth := _beam_muzzle(actor, c, heading)
				var breath := fposmod(age, float(effect["interval"])) / float(effect["interval"])
				ci.draw_arc(mouth, lerpf(3.0, 13.0, breath), heading.angle() - 1.0, heading.angle() + 1.0, 11,
					Color("ffe5a4", 0.34 + 0.61 * breath), 3.4, true)
		elif style == "sweep_beam":
			_draw_sweeping_beam(ci, effect, move_id, col)
		elif bool(move.get("lane_strikes", false)):
			_draw_lane_strike_markers(ci, effect, move, col, int(effect.get("pulse", 0)))
		elif style == "water":
			var origin := to_display(_vec(effect["origin"]))
			var axis := dir_to_display(_vec(effect["direction"]))
			var width := float(effect["width"])
			var guarded := UltimatePatterns.beam_guarded(effect)
			var length := float(effect["guard_length"]) if guarded else float(effect["length"])
			var end := to_display(_vec(effect["clash_point"])) if guarded else origin + axis * length
			_fill_rect_dir(ci, origin, axis, length, width, Color(col, 0.12))
			EffectLayer.draw_pressure_stream(ci, origin - Vector2(0, BODY_HEIGHT),
				end - Vector2(0, BODY_HEIGHT), width, _time, 0.8)
		elif style in ["fire", "mew", "mewtwo"]:
			var radius := 125.0 if style == "fire" else 105.0
			ci.draw_circle(c, radius, Color(col, 0.07))
			ci.draw_arc(c, radius, 0.0, TAU, 44, Color(col.lightened(0.2), 0.58), 2.0, true)
			if style != "fire":
				EffectLayer.draw_psychic_focus(ci, c, radius, style == "mewtwo", clampf(age / duration, 0.0, 1.0), _time)
		elif ["laser", "channel"].has(pattern):
			var origin := to_display(_vec(effect.get("origin", Vector2.ZERO)))
			var direction := dir_to_display(_vec(effect.get("direction", Vector2.UP)))
			var alpha := 0.10 if str(_move(move_id).get("pulse_fx", "")) == "sound" else 0.35
			ci.draw_line(origin, origin + direction * float(effect.get("length", 180.0)), Color(col, alpha * pulse), float(effect.get("width", 48.0)))
		else:
			var radius := float(effect.get("radius", 80.0))
			if ["delayed", "orb"].has(pattern):
				radius = 105.0 if pattern == "delayed" else 125.0
			elif pattern == "ring":
				radius = UltimatePatterns.ring_pulse_radius(int(effect.get("pulse", 0)), band)
			if band > 0.0:
				ci.draw_arc(c, radius - band * 0.5, 0.0, TAU, 40, Color(col, 0.18), band)
			else:
				ci.draw_circle(c, radius, Color(col, 0.08 + 0.1 * age / duration))
			ci.draw_arc(c, radius, 0.0, TAU, 40, Color(col, 0.4 + 0.35 * pulse), 3.0)


func _on_signature_cancelled(ev: Dictionary) -> void:
	var id: String = str(ev.get("telegraph_id", ""))
	_fx.cancel_signature_charge(id)
	if id == _camera_charge_id:
		_camera_charge_left = 0.0
		_camera_charge_id = ""
		_camera_hold = 0.0
	var entry: Dictionary = _tele.get(id, {})
	var pts := PackedVector2Array()
	var center := arena_size * 0.5
	if not entry.is_empty():
		var d: Dictionary = entry["data"]
		if str(d.get("shape", "circle")) == "line":
			var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
			var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
			var n := Vector2(-dir.y, dir.x)
			var length: float = float(d.get("length", 200.0))
			var hw: float = float(d.get("width", 48.0)) * 0.5
			for k in 9:
				var along := length * float(k) / 8.0
				pts.append(o + dir * along + n * hw)
				pts.append(o + dir * along - n * hw)
			center = o + dir * length * 0.5
		else:
			center = to_display(_vec(d.get("center", Vector2.ZERO)))
			var r: float = float(d.get("radius", 64.0))
			for k in 16:
				var a := TAU * float(k) / 16.0
				pts.append(center + Vector2(cos(a), sin(a)) * r)
		_tele.erase(id)
		_fx.spawn_shards(pts, center, Color("9aa4ab"), 0.65)
	var caster = _views.get(str(ev.get("unit_id", "")))
	var at: Vector2 = _body(caster, 3.0) if caster != null else center
	_spawn_key("battle.fx.cancelled", {}, at, Color("c3ccd2"), 34.0, 1.1)
	if caster != null:
		_show_cast_break(caster, str(ev.get("move_id", entry.get("data", {}).get("move_id", ""))), _body(caster))


# --- Battle ending ---

# Below 1 during the final slow motion.
func get_time_scale() -> float:
	if _slowmo_t <= 0.0:
		return 1.0
	var p := 1.0 - _slowmo_t / SLOWMO_LIFE
	return lerpf(SLOWMO_SCALE, 1.0, p * p)


func get_end_outcome() -> String:
	return str(_end_beat.get("outcome", ""))


func get_end_beat() -> Dictionary:
	return _end_beat.duplicate()


# Slams in and fades within about a second, just as the HUD result panel covers it.
func _draw_ko_banner(font: Font, k: float) -> void:
	if not bool(_end_beat.get("ko", false)):
		return
	var t := float(_end_beat["t"])
	if t >= 1.1:
		return
	var victory := str(_end_beat["outcome"]) == "victory"
	var pop := 1.0 + 0.8 * maxf(0.0, 1.0 - t / 0.14)
	var a := 1.0 if t < 0.8 else 1.0 - (t - 0.8) / 0.3
	var px: int = maxi(_min_px(), roundi((72.0 if victory else 56.0) * k * pop))
	var raw := BattleText.t("battle.fx.knockout")
	var text := BattleText.shown(font, raw)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var c := _disp_to_screen(arena_size * 0.5)
	var band_h := float(px) * 1.25 / pop
	_overlay.draw_rect(Rect2(field_rect.position.x, c.y - band_h * 0.5, field_rect.size.x, band_h), Color(0.04, 0.06, 0.09, (0.5 if victory else 0.4) * a))
	if victory:
		_overlay.draw_rect(Rect2(field_rect.position.x, c.y - band_h * 0.5, field_rect.size.x, 3.0), Color(VICTORY_GOLD, 0.8 * a))
		_overlay.draw_rect(Rect2(field_rect.position.x, c.y + band_h * 0.5 - 3.0, field_rect.size.x, 3.0), Color(VICTORY_GOLD, 0.8 * a))
	_note_text(px)
	var col := CRIT_COLOR if victory else MUTED_TEXT
	BattleText.draw_text(_overlay, font, Vector2(c.x - w * 0.5, c.y + float(px) * 0.36), text, px, Color(col, a), text != raw, maxi(4, px / 5), Color(0.05, 0.07, 0.1, a))


# Uses winner_team when present (in 2v2 the winner is also a team id). Aborted battles count as a draw.
func _end_outcome(ev: Dictionary) -> String:
	var wt := str(ev.get("winner_team", ""))
	var w := str(ev.get("winner", ""))
	if str(ev.get("reason", "")) == "aborted" or wt == "none" or wt == "draw" or w == "draw":
		return "draw"
	var mine := _team_of(viewer_side)
	if wt != "":
		return "victory" if wt == mine else "defeat"
	if w == "":
		return "draw"
	if w == viewer_side or w == mine:
		return "victory"
	return "defeat"


# Everything here finishes within a second, because the HUD opens the result panel after RESULT_BEAT.
# Low-effect mode keeps the slow motion, K.O. banner, flash and rings, and drops atlas art and confetti.
func _on_battle_ended(ev: Dictionary) -> void:
	_beam_locks.clear()
	var outcome := _end_outcome(ev)
	_end_beat = {"outcome": outcome, "t": 0.0, "winners": []}
	_slowmo_t = 0.0
	# driven_off: the story opponent retreated on its own, so there is no victory to celebrate.
	if outcome == "draw" or str(ev.get("reason", "")) == "driven_off":
		return
	var low := is_low_effects()
	var victory := outcome == "victory"
	if str(ev.get("reason", "")) == "knockout":
		_slowmo_t = SLOWMO_LIFE
		_end_beat["ko"] = true
	if not victory:
		return
	_flash_t = FLASH_LIFE
	_flash_color = Color("fff1c4")
	_shake_t = SHAKE_LIFE * 0.5
	_shake_amp = SHAKE_AMP * 0.4
	var mine := _team_of(viewer_side)
	for side in TeamView.sides(sim):
		if _team_of(str(side)) != mine:
			continue
		var w = _views.get(_active_id(str(side)))
		if w == null or not w.is_drawable() or w.faint_time >= 0.0:
			continue
		(_end_beat["winners"] as Array).append(w.unit_id)
		_fx.spawn_ring(w.position, 8.0, 72.0, VICTORY_GOLD, 4.5, 0.6, 0.45)
		if low:
			continue
		_ground_assets.spawn_asset(w.position, 100.0, AssetVfx.frames("circle_holy"), 0.95, false)
		_pfx.spawn_asset(_body(w, 1.4), 70.0, AssetVfx.frames("hit_crit"), 0.5, false, VICTORY_GOLD)
		for k in 2:
			var off := Vector2(-26.0 if k == 0 else 26.0, 0.0)
			_fx.spawn_prim("debris", _body(w, 1.8) + off, w.position, VICTORY_GOLD, {"style": "confetti", "n": 16, "life": 1.3, "delay": 0.08 * float(k)})


# --- Story battles (story_stand.gd); story_view is empty in normal battles ---

const STORY_LEAVE := 4.2      # must match story_stand.LEAVE_TIME
const STORY_MIST := Color("cfe3ec")
const STORY_LAMP := Color("ffe27a")


func _on_story_beat(ev: Dictionary) -> void:
	var v = _views.get(str(ev.get("unit_id", "")))
	if v == null:
		return
	var low := is_low_effects()
	match str(ev.get("phase", "")):
		"mend":
			# Water gathers from all sides and closes the wound.
			for n in 3:
				_fx.spawn_ring(v.position, 84.0 - 14.0 * n, 10.0, Color("7fd4ff"), 4.0, 0.55 + 0.16 * n, 0.45)
			if not low:
				_ground_assets.spawn_asset(v.position, 120.0, AssetVfx.frames("splash_water"), 0.7, false)
				_fx.spawn_prim("converge", _body(v), v.position, Color("b8ecff"), {"n": 12, "r": 60.0, "life": 0.7})
		"helper":
			# The lighthouse light comes first: flash, bolt and lamp ring, and only then the helper appears.
			_flash_t = FLASH_LIFE
			_flash_color = STORY_LAMP
			_shake_t = SHAKE_LIFE * 0.5
			_shake_amp = SHAKE_AMP * 0.5
			for n in 3:
				_fx.spawn_ring(v.position, 10.0, 70.0 + 34.0 * n, STORY_LAMP, 5.0, 0.55 + 0.2 * n, 0.45)
			_fx.spawn_prim("bolt", _body(v, 9.0), v.position, STORY_LAMP, {"life": 0.5, "w": 6.0})
			if not low:
				_ground_assets.spawn_asset(v.position, 130.0, AssetVfx.frames("circle_holy"), 1.4, false)


func _story_leave_progress() -> float:
	var story: Variant = sim.get("story_view") if sim != null else null
	if not (story is Dictionary) or str((story as Dictionary).get("phase", "")) != "leave":
		return -1.0
	return clampf(float(story.get("t", 0.0)) / STORY_LEAVE, 0.0, 1.0)


# The opponent fades into the mist as it leaves; the helper keeps a ring of lamplight.
func _sync_story() -> void:
	var story: Variant = sim.get("story_view") if sim != null else null
	if not (story is Dictionary) or (story as Dictionary).is_empty():
		return
	var foe = _views.get(str(story.get("foe", "")))
	if foe != null:
		var p := _story_leave_progress()
		foe.veil = 1.0 if p < 0.0 else 1.0 - smoothstep(0.3, 0.9, p)


func _draw_story(font: Font, k: float) -> void:
	var story: Variant = sim.get("story_view") if sim != null else null
	if not (story is Dictionary) or (story as Dictionary).is_empty():
		return
	var helper = _views.get(str(story.get("helper", "")))
	if helper != null and helper.is_drawable():
		var glow := _disp_to_screen(helper.position + Vector2(0.0, -helper.head_height() * 0.5))
		var beat := 0.5 + 0.5 * sin(_time * 3.2)
		for n in 4:
			_overlay.draw_circle(glow, (26.0 + 13.0 * n + 4.0 * beat) * view_scale, Color(STORY_LAMP, 0.05 + 0.015 * beat))
	var p := _story_leave_progress()
	if p >= 0.0:
		# Mist rolls in from the far edge.
		var bands := 18
		var reach: float = field_rect.size.y * (0.25 + 0.6 * smoothstep(0.0, 0.8, p))
		for n in bands:
			var part := float(n) / float(bands)
			var y := field_rect.position.y + reach * part
			_overlay.draw_rect(Rect2(field_rect.position.x, y, field_rect.size.x, reach / float(bands) + 1.0),
				Color(STORY_MIST, 0.78 * smoothstep(0.0, 0.7, p) * (1.0 - part) * (1.0 - part * 0.5)))
	var key := str(story.get("line", ""))
	if key == "":
		return
	# Sits at the top edge, out of the fight, and moves to the lower half while the opponent retreats upwards.
	draw_battle_line(font, k, key, STORY_LAMP if helper != null else Color("bfe8ff"), 0.66 if p >= 0.0 else 0.0)


# One hint line at height `at` (0 = top edge, 1 = bottom). Shared by story battles and gym rules.
func draw_battle_line(font: Font, k: float, key: String, col: Color, at: float) -> void:
	var raw := BattleText.t(key)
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


# Two hops, starting 0.3 s into the ending, 0.34 s each.
func _victory_hop(t: float) -> float:
	var ht := t - 0.3
	if ht <= 0.0 or ht >= 0.68:
		return 0.0
	return 16.0 * sin(PI * fposmod(ht, 0.34) / 0.34)


# --- Entering and leaving through the ball ---

# A little behind and to one side of the unit's spawn point: balls are thrown from here and recalled to here.
func _ball_point(v) -> Vector2:
	var dy := 1.0 if v.position.y >= arena_size.y * 0.5 else -1.0
	return v.position + Vector2(-0.3 * dy, dy) * RECALL_REACH


# The sprite appears only when the ball opens. Low-effect mode skips the throw and shows a ring instead.
func _ball_enter_fx(v, ev: Dictionary = {}) -> void:
	var col := _side_color(v.side)
	if is_low_effects():
		v.start_enter()
		_fx.spawn_ring(v.position, 8.0, 46.0, col, 4.0, 0.45, 0.45)
		_sfx_cue("view_ball_open", v, ev)
		return
	v.start_enter(UnitView.ENTER_BALL_TIME)
	_fx.spawn_ball_enter(v.position, _ball_point(v), col, UnitView.ENTER_BALL_TIME, v.body_height(BODY_HEIGHT))
	# Timed to the ball opening on the ground, not to the throw.
	_sfx_cue("view_ball_open", v, ev, UnitView.ENTER_BALL_TIME)


# delay runs on the view clock.
func _sfx_cue(type: String, v, src: Dictionary, delay: float = 0.0) -> void:
	var cue := {"type": type, "unit_id": str(v.unit_id), "side": str(v.side)}
	if src.has("time"):
		cue["time"] = float(src["time"]) + delay
	if delay <= 0.0:
		sfx_cue.emit(cue)
	else:
		_cue_pending.append({"at": _time + delay, "ev": cue})


func _flush_sfx_cues() -> void:
	var due: Array[Dictionary] = []
	var keep: Array[Dictionary] = []
	for c in _cue_pending:
		if float(c["at"]) <= _time + 0.000001:
			due.append(c["ev"])
		else:
			keep.append(c)
	_cue_pending = keep
	for cue in due:
		sfx_cue.emit(cue)


# The silhouette turns white, then red, and shrinks faster and faster towards the ball.
func _draw_recall_ghost(ci: CanvasItem, g: Dictionary) -> void:
	var p: float = clampf(float(g["t"]) / float(g["life"]), 0.0, 1.0)
	var r: Rect2 = g["rect"]
	var to: Vector2 = g["to"]
	var pull := p * p
	var c := r.get_center().lerp(to, pull)
	var sc := maxf(0.04, 1.0 - 0.96 * pull)
	var sz := Vector2(r.size.x * sc * (1.0 - 0.25 * p), r.size.y * sc)
	var ball_a := minf(1.0, p * 6.0) * (1.0 - maxf(0.0, p - 0.85) / 0.15)
	# Partners keep a white silhouette: the marker needs red >= 8, which cannot express their mint colour.
	var partner := g.has("recall")
	var rc: Color = g.get("recall", RECALL_RED)
	if bool(g.get("beam", true)):
		var ba := sin(minf(1.0, p * 1.15) * PI) * 0.5 + 0.5 * (1.0 - p)
		ci.draw_line(to, c, Color(rc, 0.35 * ba), 2.0 + 8.0 * (1.0 - p))
		ci.draw_line(to, c, Color(1, 0.86, 0.82, 0.85 * ba) if not partner else Color(rc.lightened(0.6), 0.85 * ba), 2.0)
	# Silhouette marker (red >= 8). Going quickly to pure red hides any leftover sprite colour.
	var red := 0.0 if partner else minf(1.0, p * 5.0)
	var tint := Color(SILHOUETTE_TINT, lerpf(1.0, 0.28, red), lerpf(1.0, 0.25, red))
	ci.draw_texture_rect(g["tex"], Rect2(c - sz * 0.5, sz), false, Color(tint, 1.0 - maxf(0.0, p - 0.8) * 5.0))
	EffectLayer.draw_ball(ci, to, 8.0, 0.0, ball_a, rc if partner else EffectLayer.BALL_RED)
	if p > 0.75:
		var k := (p - 0.75) / 0.25
		ci.draw_circle(to, 5.0 + 9.0 * k, Color(1, 0.9, 0.88, 0.8 * (1.0 - k)))


# --- Partner events ---

# Same throw as an active unit, in partner colours. partner_summoned and unit_spawned may both arrive,
# so repeats within 0.3 s are ignored.
func _partner_enter_fx(v) -> void:
	var last: float = float(_partner_fx_at.get(v.unit_id, -10.0))
	if _time - last < 0.3:
		return
	_partner_fx_at[v.unit_id] = _time
	var col := _partner_color(v.side)
	_spawn_key("battle.fx.partner_in", {}, _body(v, 4.0), col, 34.0, 1.2)
	if is_low_effects():
		v.start_enter()
		_fx.spawn_ring(v.position, 6.0, 52.0, col, 4.5, 0.5, 0.45)
		return
	v.start_enter(UnitView.ENTER_BALL_TIME)
	_ground_assets.spawn_asset(v.position, 56.0, AssetVfx.frames("dust_land"), 0.36, true, col)
	_fx.spawn_ring(v.position, 46.0, 30.0, col, 3.0, UnitView.ENTER_BALL_TIME + 0.1, 0.45)
	_fx.spawn_ball_enter(v.position, _ball_point(v), col, UnitView.ENTER_BALL_TIME, v.body_height(BODY_HEIGHT), 0.62, col)


func _on_partner_summoned(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = _ensure_view(uid)
	if v == null:
		return
	if ev.has("position"):
		v.snap_to(to_display(_vec(ev["position"])))
	v.visible = true
	v.partner_total = maxf(float(ev.get("duration", _partner_duration)), 0.1)
	_partner_enter_fx(v)


func _on_partner_returned(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var reason: String = str(ev.get("reason", "timeout"))
	var v = _views.get(uid)
	if v == null:
		return
	var col := _partner_color(str(ev.get("side", v.side)))
	if reason == "fainted":
		return   # unit_fainted shows the collapse
	if reason == "promoted":
		# The last unit standing becomes the active one: it stays and gets a ring.
		_fx.spawn_ring(v.position, 8.0, 50.0, _side_color(v.side), 4.0, 0.45, 0.45)
		return
	if v.is_drawable() and v.faint_time < 0.0:
		# Same recall as an active unit, in partner colours.
		var tex: Texture2D = v.current_texture()
		if tex != null:
			_ghosts.append({"tex": tex, "rect": v.posed_rect(tex, v.current_scale()), "t": 0.0, "color": col,
				"life": RECALL_LIFE, "to": _ball_point(v), "beam": not is_low_effects(), "recall": col})
		_fx.spawn_ring(v.position, 30.0, 8.0, col, 4.0, 0.4, 0.45)
		_spawn_key("battle.fx.partner_out", {}, _body(v, 3.4), col, 28.0, 1.0)
	v.visible = false
	v.shield_left = 0.0


func _on_partner_support(ev: Dictionary) -> void:
	var uid := str(ev.get("unit_id", ""))
	var v = _views.get(uid)
	if v == null:
		return
	var profile_id := str(ev.get("profile_id", ""))
	var profile: Dictionary = (_cfg.get("partner_support", {}) as Dictionary).get("profiles", {}).get(profile_id, {})
	var effects: Array = profile.get("effects", [])
	var col := _partner_color(v.side)
	var show_heal := false
	var show_shield := false
	for raw in effects:
		if not raw is Dictionary:
			continue
		match str(raw.get("kind", "")):
			"terrain":
				col = TERRAIN_COLORS.get(str(raw.get("terrain", "")), col)
			"heal":
				show_heal = true
				col = HEAL_COLOR
			"shield":
				show_shield = true
				col = SHIELD_COLOR
			"status":
				if str(raw.get("target", "")) == "enemy":
					col = Color("bd8bff")
	var tv = _views.get(str(ev.get("target_id", "")))
	var pos: Vector2 = tv.position if tv != null else to_display(_vec(ev.get("position", v.position)))
	_fx.spawn_ring(v.position, 8.0, 56.0, col, 4.0, 0.45, 0.5)
	if pos.distance_squared_to(v.position) > 64.0:
		_fx.spawn_ring(pos, 6.0, 42.0, col, 3.0, 0.4, 0.5)
		if not is_low_effects():
			# Support link from the partner to each affected unit.
			_fx.spawn_streak(_body(v), pos + Vector2(0, -BODY_HEIGHT), col, 0.35)
			_pfx.spawn_asset(pos + Vector2(0, -BODY_HEIGHT), 52.0, AssetVfx.frames("hit_spark"), 0.32, false, col.lightened(0.3))
	if show_heal:
		_fx.spawn_plus(pos + Vector2(0, -BODY_HEIGHT), HEAL_COLOR, 6, 0.7)
	elif show_shield:
		_fx.spawn_dome(pos + Vector2(0, -BODY_HEIGHT), 38.0, SHIELD_COLOR, 0.6)
	# Some partner skills have no partner.* name; show the move name instead of leaking the raw key.
	var support_key := "partner.%s" % profile_id
	_spawn_ref(BattleText.loc_ref(support_key) if Loc.has_key(support_key) else BattleText.move_ref(profile_id, _cfg), _body(v, 4.0), col, 27.0, 1.0)


func _on_partner_skill(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = _views.get(uid)
	if v == null:
		return
	var move_id: String = str(ev.get("move_id", ""))
	var m := _move(move_id)
	var kind: String = str(m.get("kind", ""))
	v.on_attack_started(move_id, str(ev.get("target_id", "")), float(m.get("windup", 0.3)), kind)
	var col := _move_color(move_id)
	var pcol := _partner_color(v.side)
	var body_k := _body_vfx_scale(v)
	var tv = _views.get(str(ev.get("target_id", "")))
	var from: Vector2 = v.position
	# position is the skill's target point, used when the target has no view.
	var to: Vector2 = from + SpriteLibrary.dir_vector(v.dir) * 120.0
	if tv != null:
		to = tv.position
	elif ev.has("position"):
		to = to_display(_vec(ev["position"]))
	match kind:
		"volley":
			var dir := to - from
			_fx.spawn_fan(from + Vector2(0, -BODY_HEIGHT), dir, deg_to_rad(float(m.get("spread_deg", 18.0))), int(m.get("count", 3)), minf(float(m.get("range", 200.0)), dir.length() + 20.0), col)
		"dash":
			_fx.spawn_streak(from + Vector2(0, -BODY_HEIGHT * 0.6), to + Vector2(0, -BODY_HEIGHT * 0.6), col)
			_fx.spawn_ring(to + Vector2(0, -BODY_HEIGHT), 8.0 * body_k, 48.0 * body_k, col, 5.0, 0.4)
		"guard":
			if tv != null:
				_fx.spawn_dome(_body(tv), 44.0 * body_k, SHIELD_COLOR, 0.9)
			_fx.spawn_ring(from, 10.0 * body_k, 56.0 * body_k, UnitView.STATUS_COLORS["taunt"], 4.0, 0.5, 0.45)
		"heal":
			if tv != null:
				_fx.spawn_plus(_body(tv), HEAL_COLOR, 8, 1.0)
				_fx.spawn_ring(tv.position, 8.0 * body_k, 50.0 * body_k, HEAL_COLOR, 4.0, 0.5, 0.45)
			_fx.spawn_streak(from + Vector2(0, -BODY_HEIGHT), to + Vector2(0, -BODY_HEIGHT), HEAL_COLOR, 0.35)
		_:
			_fx.spawn_prim("speedlines", _body(v), _body(v) + (to - from).normalized() * 24.0 * body_k,
				col, {"n": 3, "len": 18.0, "life": 0.2}, body_k)
	if kind in ["volley", "dash"]:
		_fx.spawn_prim("speedlines", _body(v), _body(v) + (to - from).normalized() * 24.0 * body_k,
			pcol, {"n": 2, "len": 16.0, "life": 0.18}, body_k)
	# Supportive skills play their impact at once; for attacks the damage event does it.
	var pctx := _ctx(v, tv, null if tv != null else to)
	pctx["k"] = _regular_vfx_scale(move_id, v)
	var ppid := get_vfx_profile_id(move_id)
	_play_phase(ppid, "cast", pctx)
	if kind == "guard" or kind == "heal":
		_play_phase(ppid, "impact", pctx)
	_spawn_ref(_move_ref(move_id), _body(v, 4.2), pcol.lightened(0.2), 32.0, 1.3)


# --- Evolution, statuses and skills ---

func _on_evolved(ev: Dictionary) -> void:
	var v = _ensure_view(str(ev.get("unit_id", "")))
	if v == null or not v.visible or v.faint_time >= 0.0 or not _end_beat.is_empty():
		return
	v.on_evolved()
	_sfx_cue("view_evolution_burst", v, ev)


func _on_status_applied(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var sid: String = str(ev.get("status", ""))
	var status_move := str(ev.get("move_id", ev.get("source_move_id", "")))
	_record_aura(uid, sid, status_move)
	var v = _views.get(uid)
	if v == null or not v.visible:
		return
	if status_move == "hoenn_wake_front" and sid == "slow":
		_fx.spawn_signature_scene("deep_tide_slow", v.position, v.position, v.radius + 5.0, 0.52, true)
		return
	if status_move == "adventure_volt_net" and sid == "rooted":
		if not bool(ev.get("refreshed", false)):
			var source = _views.get(str(ev.get("source_id", "")))
			v.root_mesh_axis = v.position.direction_to(source.position) if source != null else Vector2.LEFT
			if v.root_mesh_axis.is_zero_approx():
				v.root_mesh_axis = Vector2.LEFT
			v.root_close_left = 0.25
		return
	if _show_status_move(ev, v, sid, status_move):
		return
	if bool(ev.get("refreshed", false)):
		return
	var cat := _status_cat(sid)
	var col: Color = UnitView.CATEGORY_COLORS.get(cat, Color.WHITE)
	var c: Vector2 = _body(v)
	if status_move == "adventure_belly_block" or (status_move == "hoenn_compression_coat" and sid == "defense_up_1"):
		return
	if status_move == "canon_aqua_ring@vaporeon":
		v.aqua_ring_pulse = UnitView.AQUA_RING_PULSE_TIME
		return
	if status_move == "johto_umbreon_mean_look":
		var caster = _views.get(str(ev.get("source_id", "")))
		if caster != null:
			var head: Vector2 = caster.position - Vector2(0.0, caster.head_height() * 0.68)
			_fx.spawn_signature_scene("mean_look_flash", head, v.position, v.radius + 13.0, 0.36, true)
		return
	var accent: Array = MOVE_STATUS_ACCENTS.get(status_move, [])
	if not accent.is_empty():
		var source = _views.get(str(ev.get("source_id", "")))
		var axis: Vector2 = source.position.direction_to(v.position) if source != null and source != v else SpriteLibrary.dir_vector(v.dir)
		_spawn_move_accent(accent, c, axis, _move_color(status_move))
	if cat not in ["rooted", "stun"]:
		_fx.spawn_ring(c, 8.0, 36.0, col, 3.0, 0.35)
	# Burn, poison, sleep and stun play one atlas animation when applied, even in low-effect mode.
	var sprite := _status_sprite_oneshot(v, cat)
	# The application burst uses the same colors and shapes as the active status.
	match cat:
		"paralysis":
			_fx.spawn_prim("lattice", c, c, col, {"r": 30.0 * v.scale_shown, "life": 0.6})
		"sleep":
			if not sprite:
				_fx.spawn_prim("glyph", c + Vector2(10, -20), c, col, {"g": "zzz", "size": 14.0, "life": 0.9})
		"stun":
			if not sprite:
				_fx.spawn_prim("stars", v.position - Vector2(0, v.head_height() + 8.0), c, col,
					{"n": 3, "r": 13.0, "life": 0.36})
		"freeze":
			var points := PackedVector2Array()
			for k in 5:
				points.append(c + Vector2.RIGHT.rotated(TAU * float(k) / 5.0) * 20.0 * v.scale_shown)
			_fx.spawn_shards(points, c, col, 0.43)
		"rooted":
			v.root_close_left = 0.25
		"protect":
			_fx.spawn_prim("barrier", c, c, col, {"r": 42.0 * v.scale_shown, "life": 0.5})
		"attack_up":
			_fx.spawn_prim("glyph", c + Vector2(0, -24), c, col, {"g": "sword", "size": 13.0, "life": 0.8})
		"crit_up":
			_fx.spawn_prim("glyph", c + Vector2(0, -24), c, col, {"g": "crit", "size": 13.0, "life": 0.8})
	var stacks: int = int(ev.get("stacks", 1))
	var ref := BattleText.status_ref(sid)
	if stacks > 1:
		ref = BattleText.loc_ref("battle.fx.status_stacks", {"status": ref, "stacks": stacks})
	var control := cat in ["sleep", "stun", "freeze", "paralysis", "rooted", "protect"]
	_push_text({"ref": ref, "priority": 2 if control else 1}, v.position + Vector2(-16, -v.body_height(BODY_HEIGHT) * 2.6), col, 28.0 if control else 24.0, 1.0, "")


# Plays once near the persistent icon at about twice its size. Returns false when the atlas has no row for it.
func _status_sprite_oneshot(v, cat: String) -> bool:
	var sprite_id: String = str(VfxLibrary.CATEGORY_SPRITE.get(cat, ""))
	var frames: Dictionary = AssetVfx.frames(sprite_id) if sprite_id != "" else {}
	if frames.is_empty():
		return false
	var sc: float = v.scale_shown
	var slot: Array = STATUS_SPRITE_SLOTS.get(sprite_id, [Vector2.ZERO, 32.0, 1.0])
	# Pulled slightly towards the body so the status reads clearly without covering the sprite.
	var pos: Vector2 = _body(v) + (slot[0] as Vector2) * 0.8 * sc
	var life := clampf(float((frames["regions"] as Array).size()) / float(frames["fps"]), 0.6, 1.1)
	_pfx.spawn_asset(pos, STATUS_SPRITE_ONESHOT * sc, frames, life, false, Color(1, 1, 1, 0.85))
	return true


# Older cores report a blocked hit as damage 0 with `protected` set.
func _on_protect_blocked(ev: Dictionary) -> void:
	var v = _views.get(str(ev.get("unit_id", ev.get("target_id", ""))))
	if v == null or not v.is_drawable():
		return
	var c: Vector2 = _body(v)
	if ev.get("protect_move_id", v.status_sources.get("protect", {}).get("move_id", "")) == "adventure_belly_block":
		var incoming := -dir_to_display(_vec(ev.get("incoming", Vector2.ZERO)))
		if incoming.is_zero_approx():
			var source = _views.get(str(ev.get("source_id", "")))
			incoming = v.position.direction_to(source.position) if source != null else SpriteLibrary.dir_vector(v.dir)
		v.belly_push = incoming
		v.belly_hit = UnitView.BELLY_HIT_TIME
		var belly: Vector2 = c + incoming * v.radius * 0.50
		_fx.spawn_signature_scene("belly_rebound", belly, belly + incoming * 22.0, v.radius + 6.0, 0.35, true)
	else:
		_fx.spawn_prim("barrier", c, c, PROTECT_COLOR, {"r": 40.0 * v.scale_shown, "life": 0.35})
		_fx.spawn_ring(c, 30.0 * v.scale_shown, 52.0 * v.scale_shown, Color.WHITE, 3.0, 0.3)
	_spawn_key("battle.fx.protected", {}, _body(v, 2.6), PROTECT_COLOR, 30.0, 0.9)


# The target's type is immune to the status.
func _on_status_no_effect(ev: Dictionary) -> void:
	var v = _views.get(str(ev.get("unit_id", "")))
	if v == null or not v.is_drawable():
		return
	_spawn_key("battle.fx.no_effect", {}, _body(v, 2.6), Color("c3ccd2"), 26.0, 1.0)


func _show_status_move(ev: Dictionary, v, status: String, move_id: String) -> bool:
	if SKARMORY_ARMOR_MOVES.has(move_id) and status.begins_with("defense_up"):
		return true
	if move_id == "adventure_elastic_snap" and status in ["defense_up_1", "defense_down_1"]:
		return true
	if move_id == "adventure_magnetic_marker" and status == "mark":
		if not bool(ev.get("refreshed", false)):
			_fx.spawn_signature_scene("magnetic_lock", _body(v), v.position, v.radius + 8.0, 0.42, true)
		return true
	if move_id == "johto_togepi_safeguard" and status == "crit_guard":
		if not ev.get("refreshed", false):
			var source = _views.get(str(ev.get("source_id", "")))
			var at := _body(v, 0.74)
			var start := _body(source, 1.06) if source != null else at + Vector2.UP * 20.0
			_fx.spawn_signature_scene("safeguard_shell", start, at, v.radius + 8.0, 0.50, true)
		return true
	if move_id == "adventure_dread_seal" and status == "attack_down_1":
		return true
	return false


func _on_status_stacks(ev: Dictionary) -> void:
	var v = _views.get(str(ev.get("unit_id", "")))
	if v == null or not v.visible:
		return
	var sid: String = str(ev.get("status", ""))
	if _show_status_move(ev, v, sid, str(ev.get("move_id", ""))):
		return
	var col: Color = UnitView.CATEGORY_COLORS.get(_status_cat(sid), Color.WHITE)
	_fx.spawn_ring(_body(v), 10.0, 30.0, col, 3.0, 0.3)
	_spawn_key("battle.fx.status_stacks", {"status": BattleText.status_ref(sid), "stacks": int(ev.get("stacks", 1))}, _body(v, 2.6), col, 24.0, 0.9)


func _on_status_expired(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var sid: String = str(ev.get("status", ""))
	var rec: Dictionary = _aura_rec.get(uid, {})
	rec.erase(sid)
	var v = _views.get(uid)
	if v != null and v.is_drawable() and ev.get("reason", "") in ["expired", "replaced"]:
		if sid == "rooted" and ev.get("move_id") == "adventure_volt_net":
			_fx.spawn_signature_scene("volt_net_fray", v.position, v.position, v.radius + 11.0, 0.34, true)
		elif sid == "mark" and ev.get("move_id") == "adventure_magnetic_marker":
			_fx.spawn_signature_scene("magnetic_release", _body(v), v.position, v.radius + 8.0, 0.29, true)
	if v != null and v.is_drawable() and _status_cat(sid) == "protect" and ev.get("move_id", "") != "adventure_belly_block":
		# The barrier breaks into hexagonal shards.
		var c: Vector2 = _body(v)
		var pts := PackedVector2Array()
		for k in 6:
			var a := TAU * float(k) / 6.0
			pts.append(c + Vector2(cos(a), sin(a)) * 40.0 * v.scale_shown)
		_fx.spawn_shards(pts, c, PROTECT_COLOR, 0.5)


func _spawn_move_accent(recipe: Array, point: Vector2, axis: Vector2, tint: Color) -> void:
	_fx.spawn_signature_scene(recipe[0], point, point + axis * 22.0, recipe[1], recipe[2], true, "", tint)


func _on_skill_used(ev: Dictionary) -> void:
	var v = _views.get(str(ev.get("unit_id", "")))
	if v == null:
		return
	var move_id: String = str(ev.get("move_id", ""))
	var col := _move_color(move_id)
	var kind: String = str(ev.get("kind", _move(move_id).get("kind", "")))
	if move_id == "adventure_belly_block":
		v.belly_windup = float(_move(move_id).get("windup", 0.3))
		v.motion.cancel()
	elif str(_ug(_unit(str(v.unit_id)), "form_id", "")) == "snorlax" and move_id in ["canon_defense_curl", "defense_curl"]:
		v.brace_left = 0.58
	elif kind not in ["melee", "projectile", "volley", "dash", "signature"]:
		v.on_attack_started(move_id, str(ev.get("target_id", "")), float(ev.get("windup", _move(move_id).get("windup", 0.3))), kind)
	if move_id in ["adventure_belly_block", "canon_life_dew", "canon_aqua_ring@vaporeon", "johto_umbreon_mean_look"]:
		_spawn_ref(_move_ref(move_id), _body(v, 3.8), col.lightened(0.3), 28.0, 1.1)
		return
	var body_k := _body_vfx_scale(v)
	if kind == "signature":
		_fx.spawn_ring(v.position, 8.0, 52.0, col, 4.0, 0.45, 0.45)
	elif kind == "field":
		_fx.spawn_ring(v.position, 8.0 * body_k, 48.0 * body_k, col, 3.0, 0.4, 0.45)
	elif kind in ["guard", "protect"]:
		_fx.spawn_dome(_body(v), 30.0 * body_k, col, 0.4)
	if kind == "dash" or str(_move(move_id).get("type", "")) in ["ground", "rock"]:
		_ground.impact(v.position, body_k)
	var tv = _views.get(str(ev.get("target_id", "")))
	# Attacks are left out because attack_started already played their cast.
	if not (kind in ["melee", "projectile", "volley", "dash", "signature"]):
		var pid := get_vfx_profile_id(move_id)
		var sctx := _ctx(v, tv if tv != null else v)
		sctx["k"] = _regular_vfx_scale(move_id, v)
		sctx["suppress_ritual"] = kind != "field" and not get_vfx_library().profile(pid).has("aura")
		_play_phase(pid, "cast", sctx)
		if tv != null and tv != v:
			_play_phase(pid, "beam", sctx)
		_play_phase(pid, "impact", sctx)
	if kind == "heal":
		_fx.spawn_plus(_body(tv if tv != null else v), HEAL_COLOR, 8, 1.0)
	_spawn_ref(_move_ref(move_id), _body(v, 3.8), col.lightened(0.3), 28.0, 1.1)


# --- Barrels ---

func _barrel_entry(id: String, pos: Vector2) -> Dictionary:
	if not _barrels.has(id):
		_barrels[id] = {"pos": pos, "state": "warning", "time_left": 1.0, "sim_tl": -1.0, "warn": 1.0, "hp": 1, "max_hp": 1,
			"shown_hp": 1.0, "flash": 0.0, "land_t": -1.0, "wobble": 0.0, "seen": false}
	return _barrels[id]


func _on_barrel_warning(ev: Dictionary) -> void:
	var b := _barrel_entry(str(ev.get("barrel_id", "")), _vec(ev.get("position", Vector2.ZERO)))
	var land_in: float = float(ev.get("land_in", 1.0))
	b["warn"] = maxf(0.1, land_in)
	b["time_left"] = land_in
	b["state"] = "warning"


func _on_barrel_landed(ev: Dictionary) -> void:
	var b := _barrel_entry(str(ev.get("barrel_id", "")), _vec(ev.get("position", Vector2.ZERO)))
	_land_local(b, int(ev.get("hp", b["max_hp"])))


func _land_local(b: Dictionary, hp: int) -> void:
	if str(b["state"]) == "landed":
		return
	b["state"] = "landed"
	b["time_left"] = 0.0
	b["land_t"] = 0.0
	b["hp"] = hp
	b["max_hp"] = maxi(int(b["max_hp"]), hp)
	b["shown_hp"] = 1.0


func _on_barrel_damaged(ev: Dictionary) -> void:
	var b: Dictionary = _barrels.get(str(ev.get("barrel_id", "")), {})
	if b.is_empty():
		return
	b["hp"] = int(ev.get("hp", b["hp"]))
	b["max_hp"] = maxi(1, int(ev.get("max_hp", b["max_hp"])))
	b["flash"] = BARREL_FLASH_TIME
	b["wobble"] = 0.3
	var p := to_display(b["pos"]) + Vector2(0, -_barrel_radius)
	_fx.spawn_sparks(p, WOOD.lightened(0.35), 6, 22.0, 0.25)
	if not is_low_effects():
		_pfx.spawn_asset(p, 56.0, AssetVfx.frames("hit_spark"), 0.32, false, Color("ffe2a8"))
		_fx.spawn_prim("debris", p, p, WOOD, {"style": "rock", "n": 4, "life": 0.42})
	# Above the HP bar, so the number does not cover it.
	_spawn_raw(str(int(ev.get("amount", 0))), p + Vector2(18, -50), Color("f3e2c0"), 26.0, 0.7)


func _on_barrel_broken(ev: Dictionary) -> void:
	var id: String = str(ev.get("barrel_id", ""))
	var pos: Vector2 = _vec(ev.get("position", Vector2.ZERO))
	var b: Dictionary = _barrels.get(id, {})
	if not b.is_empty():
		pos = b["pos"]
	_barrels.erase(id)
	var p := to_display(pos)
	_ground.impact(p, 1.3)
	_fx.spawn_debris(p + Vector2(0, -_barrel_radius), WOOD, 12 if is_low_effects() else 16, 0.8)
	_fx.spawn_ring(p, 8.0, 44.0, Color(0.95, 0.85, 0.6), 4.0, 0.4, 0.45)
	if not is_low_effects():
		_ground_assets.spawn_asset(p, 124.0, AssetVfx.frames("hit_heavy"), 0.55, true, Color("f3d9a8"))
		_fx.spawn_prim("debris", p + Vector2(0, -_barrel_radius), p, Color("8a949c"), {"style": "rock", "n": 4, "life": 0.7})
		_fx.spawn_prim("debris", p + Vector2(0, -2), p, FAINT_DUST, {"style": "dust", "n": 10, "life": 0.6})
		if _shake_t < SHAKE_LIFE * 0.45:
			_shake_t = SHAKE_LIFE * 0.45
			_shake_amp = SHAKE_AMP * 0.4
	var side: String = str(ev.get("side", ""))
	if _rel(side) == "self":
		var pct: int = roundi(float(ev.get("amount", 0.5)) * 100.0)
		_spawn_key("battle.fx.barrel_ball", {"percent": pct}, p + Vector2(0, -_barrel_radius * 3.0), Color("ff8f86"), 30.0, 1.6, "ball")


# The simulation is authoritative. The local copy keeps countdowns smooth between snapshots and holds animation state.
func _sync_barrels(delta: float) -> void:
	var present: Dictionary = {}
	var list = sim.get("barrels")
	if list is Array:
		for item in list:
			if not (item is Dictionary):
				continue
			var bd: Dictionary = item
			var id: String = str(bd.get("id", ""))
			present[id] = true
			var b := _barrel_entry(id, _vec(bd.get("position", Vector2.ZERO)))
			b["seen"] = true
			b["pos"] = _vec(bd.get("position", b["pos"]))
			b["max_hp"] = maxi(1, int(bd.get("max_hp", b["max_hp"])))
			b["hp"] = int(bd.get("hp", b["hp"]))
			var st: String = str(bd.get("state", "landed"))
			if st == "warning":
				var tl: float = float(bd.get("time_left", 0.0))
				if not is_equal_approx(tl, float(b["sim_tl"])):
					b["sim_tl"] = tl
					b["time_left"] = tl
					b["warn"] = maxf(float(b["warn"]), tl)
				else:
					b["time_left"] = float(b["time_left"]) - delta
			else:
				_land_local(b, int(b["hp"]))
	for id in _barrels.keys():
		var b: Dictionary = _barrels[id]
		if str(b["state"]) == "warning" and not present.has(id):
			b["time_left"] = float(b["time_left"]) - delta
		if bool(b["seen"]) and not present.has(id):
			# Already gone from the snapshot; barrel_broken may still arrive later in remote mode.
			_barrels.erase(id)
			continue
		b["flash"] = maxf(0.0, float(b["flash"]) - delta)
		b["wobble"] = maxf(0.0, float(b["wobble"]) - delta)
		if float(b["land_t"]) >= 0.0:
			var before: float = float(b["land_t"])
			b["land_t"] = before + delta
			if before < BARREL_DROP_TIME and float(b["land_t"]) >= BARREL_DROP_TIME:
				_barrel_touchdown(to_display(b["pos"]))
		var ratio := float(b["hp"]) / float(maxi(1, int(b["max_hp"])))
		b["shown_hp"] = move_toward(float(b["shown_hp"]), ratio, delta * 2.5)


func _barrel_touchdown(p: Vector2) -> void:
	_ground.impact(p, 1.3)
	_fx.spawn_ring(p, 6.0, 44.0, Color(0.85, 0.75, 0.6), 4.0, 0.35, 0.45)
	if not is_low_effects():
		_ground_assets.spawn_asset(p, 96.0, AssetVfx.frames("dust_land"), 0.55, true, DUST_COLOR)
		_fx.spawn_prim("debris", p + Vector2(0, -2), p, FAINT_DUST, {"style": "dust", "n": 8, "life": 0.5})
	if _shake_t < SHAKE_LIFE * 0.4:
		_shake_t = SHAKE_LIFE * 0.4
		_shake_amp = SHAKE_AMP * 0.35


func _draw_barrel_warning(ci: CanvasItem, b: Dictionary) -> void:
	var c := to_display(b["pos"])
	var warn: float = maxf(0.1, float(b["warn"]))
	var tl: float = clampf(float(b["time_left"]), 0.0, warn)
	var p := 1.0 - tl / warn
	var r := _barrel_radius * 1.6
	# The shadow grows and darkens with the countdown.
	ci.draw_set_transform(c, 0.0, Vector2(1.0, 0.45))
	ci.draw_circle(Vector2.ZERO, r * (0.35 + 0.65 * p), Color(0, 0, 0, 0.18 + 0.3 * p))
	var blink := sin(_time * TAU * lerpf(3.0, 10.0, p)) > 0.0
	ci.draw_arc(Vector2.ZERO, r + 6.0, 0.0, TAU, 32, Color(BARREL_WARN, 0.9 if blink else 0.45), 3.0, true)
	var segs := 8
	var spin := _time * 2.2
	for k in segs:
		var a0 := spin + TAU * float(k) / float(segs)
		ci.draw_arc(Vector2.ZERO, r + 14.0 - 8.0 * p, a0, a0 + TAU / float(segs) * 0.5, 6, Color(BARREL_WARN, 0.7), 3.0, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# A pale barrel with a blinking yellow silhouette: clearly the landing spot, but not a barrel that has landed.
	var ghost := _barrel_sprite_rect(c)
	_draw_barrel_frame(ci, ghost, 0, Color(1.0, 0.92, 0.6, lerpf(0.16, 0.3, p)))
	_draw_barrel_frame(ci, ghost, BARREL_FRAME_FLASH, Color(BARREL_WARN, 0.28 if blink else 0.1))


func _draw_barrel(ci: CanvasItem, b: Dictionary) -> void:
	var c := to_display(b["pos"])
	var r := _barrel_radius * 1.25
	var land_t: float = float(b["land_t"])
	var drop := 0.0
	var squash := 1.0
	if land_t >= 0.0 and land_t < BARREL_DROP_TIME:
		var k := land_t / BARREL_DROP_TIME
		drop = -(1.0 - k * k) * 220.0
	elif land_t >= BARREL_DROP_TIME and land_t < BARREL_DROP_TIME + 0.2:
		var k2 := (land_t - BARREL_DROP_TIME) / 0.2
		squash = 1.0 - 0.18 * sin(k2 * PI)
	var wob: float = sin(_time * 50.0) * 2.5 * (float(b["wobble"]) / 0.3)
	# The shadow grows as the barrel falls.
	var fall_k := 1.0 if drop > -1.0 else clampf(land_t / BARREL_DROP_TIME, 0.0, 1.0)
	ci.draw_set_transform(c, 0.0, Vector2(1.0, 0.42))
	ci.draw_circle(Vector2.ZERO, r * (0.5 + 0.5 * fall_k), Color(0, 0, 0, 0.2 + 0.15 * fall_k))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	var base := c + Vector2(wob, drop)
	var body := _barrel_sprite_rect(base, squash)
	var w := body.size.x
	var ratio := float(b["hp"]) / float(maxi(1, int(b["max_hp"])))
	# Fall lines above the barrel fade near the ground.
	if drop < -1.0:
		var sl := minf(60.0, -drop * 0.5)
		for sx in [-0.3, 0.3]:
			var lx: float = base.x + w * float(sx)
			ci.draw_line(Vector2(lx, body.position.y - 6.0 - sl), Vector2(lx, body.position.y - 6.0), Color(1, 0.95, 0.85, 0.55 * (sl / 60.0)), 2.0)
	_draw_barrel_frame(ci, body, barrel_frame(ratio), Color.WHITE)
	var flash: float = float(b["flash"])
	if flash > 0.0:
		_draw_barrel_frame(ci, body, BARREL_FRAME_FLASH, Color(1, 1, 1, 0.85 * flash / BARREL_FLASH_TIME))
	# HP bar, once landed.
	if land_t >= BARREL_DROP_TIME:
		var bar := Rect2(base.x - 20.0, body.position.y - 10.0, 40.0, 5.0)
		ci.draw_rect(bar.grow(1.5), Color(0.04, 0.07, 0.09, 0.85))
		ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(b["shown_hp"]), bar.size.y)), Color(1, 0.95, 0.85, 0.85))
		ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("e0a050"))


# Above 2/3 HP intact, above 1/3 cracked, otherwise badly cracked.
static func barrel_frame(ratio: float) -> int:
	if ratio > 0.67:
		return 0
	return 1 if ratio > 0.34 else 2


# The base rests on `base`. The width comes from _barrel_radius and gives about 2.2x pixels, close to the 2.5x of units.
# squash < 1 flattens and widens the barrel for the landing bounce.
func _barrel_sprite_rect(base: Vector2, squash: float = 1.0) -> Rect2:
	var s := (_barrel_radius * 1.25 * 1.7 + 4.0) / BARREL_SPRITE_WAIST
	var sz := Vector2(BARREL_SPRITE_SIZE.x * s * (2.0 - squash), BARREL_SPRITE_SIZE.y * s * squash)
	return Rect2(base.x - sz.x * 0.5, base.y + 2.0 - sz.y, sz.x, sz.y)


func _draw_barrel_frame(ci: CanvasItem, rect: Rect2, frame: int, modulate_color: Color) -> void:
	var src := Rect2(Vector2(BARREL_SPRITE_CELL * float(frame) + 1.0, 1.0), BARREL_SPRITE_SIZE)
	ci.draw_texture_rect_region(BARREL_SPRITE, rect, src, modulate_color)


func _draw_status_fx(ci: CanvasItem, v) -> void:
	if v.statuses.is_empty() or v.faint_time >= 0.0:
		return
	var a: float = v.current_alpha()
	var c: Vector2 = _body(v)
	var sc: float = v.scale_shown
	var low := is_low_effects()
	if v.statuses.has("rooted") and v.status_sources.get("rooted", {}).get("move_id") == "adventure_volt_net":
		EffectLayer.draw_volt_mesh(ci, v.position, v.radius + 11.0, _time,
			1.0 - clampf(v.root_close_left / 0.25, 0.0, 1.0), v.root_mesh_axis)
	if v.statuses.has("attack_down_1") and v.status_sources.get("attack_down_1", {}).get("move_id") == "adventure_dread_seal":
		EffectLayer.draw_dread_mark(ci, c - Vector2(0, 11.0 * sc), _time, a)
	if v.statuses.has("mirror_wall"):
		EffectLayer.draw_mirror_wall(ci, c, SpriteLibrary.dir_vector(v.dir), v.radius + 19.0)
	var drawn := _status_drawn
	drawn.clear()
	for sid in v.statuses:
		var aura := _aura_of(str(v.unit_id), str(sid))
		if aura == "" or drawn.has(aura):
			continue
		if aura == "slow" and v.statuses.has("rooted"):
			continue
		drawn[aura] = true
		var col: Color = UnitView.CATEGORY_COLORS.get(_status_cat(str(sid)), Color.WHITE)
		var status_move := str(v.status_sources.get(sid, {}).get("move_id", ""))
		match aura:
			"blades":
				for k in (2 if low else 3):
					var ang := _time * 4.0 + TAU * float(k) / (2.0 if low else 3.0)
					var q := c + Vector2(cos(ang) * 30.0 * sc, sin(ang) * 13.0 * sc)
					EffectLayer.draw_orbit_item(ci, "blade", q, ang + PI * 0.5, 8.0 * sc, Color(col.lightened(0.2), 0.95 * a))
				var pulse := 0.5 + 0.5 * sin(_time * 5.0)
				EffectLayer.draw_glyph(ci, "sword", c + Vector2(22.0 * sc, -22.0 * sc), 7.0 + pulse, Color(col, a))
			"focus":
				var pulse2 := 0.5 + 0.5 * sin(_time * 6.0)
				ci.draw_circle(c + Vector2(0, -8.0 * sc), (14.0 + 4.0 * pulse2) * sc, Color(col, 0.16 * a))
				if not low:
					for k in 4:
						var ang2 := TAU * float(k) / 4.0 + PI * 0.25
						var d2 := Vector2(cos(ang2), sin(ang2))
						var ph2 := fmod(_time * 1.6 + float(k) * 0.25, 1.0)
						var o2 := c + Vector2(0, -8.0 * sc) + d2 * (34.0 - 22.0 * ph2) * sc
						ci.draw_line(o2, o2 + d2 * 7.0 * sc, Color(col.lightened(0.3), ph2 * a), 2.0)
				EffectLayer.draw_glyph(ci, "crit", c + Vector2(-22.0 * sc, -22.0 * sc), 7.0 + 1.5 * pulse2, Color(col, a))
			"guard_up":
				var sw := fmod(_time * 2.0, TAU)
				ci.draw_arc(c, 28.0 * sc, sw, sw + 1.0, 10, Color(col, 0.75 * a), 3.0, true)
				ci.draw_arc(c, 28.0 * sc, sw + PI, sw + PI + 1.0, 10, Color(col, 0.75 * a), 3.0, true)
			"static":
				for side in [-1.0, 1.0]:
					var x: float = side * (v.radius + 8.0)
					var bob := sin(_time * 5.0 + side) * 3.5 * sc
					EffectLayer.draw_glyph(ci, "bolt", c + Vector2(x, bob), 12.0 * sc, Color(col, a))
			"zzz":
				var bob := sin(_time * 2.6) * 3.0 * sc
				EffectLayer.draw_glyph(ci, "zzz", c + Vector2(v.radius + 10.0, -12.0 * sc + bob), 13.0 * sc, Color(col.lightened(0.3), a))
			"stars":
				for k in 3:
					var ang5 := _time * 4.0 + TAU * float(k) / 3.0
					var q5: Vector2 = v.position - Vector2(0, v.head_height() + 6.0) + Vector2(cos(ang5) * (v.radius + 5.0), sin(ang5) * 6.0 * sc)
					EffectLayer._draw_starburst_static(ci, q5, 7.5 * sc, 5, Color(col.lightened(0.2), a), 0.45)
			"ice":
				_draw_status_ice(ci, v, Color(col, a), low)
			"barrier":
				var fade := lerpf(0.50, 1.0, clampf(v.status_left(str(sid)) / 0.38, 0.0, 1.0))
				if status_move == "adventure_belly_block":
					var axis := SpriteLibrary.dir_vector(v.dir)
					var belly: Vector2 = c + axis * v.radius * 0.42
					ci.draw_arc(belly, v.radius * 0.82, axis.angle() - 0.91, axis.angle() + 0.91, 15, Color("ffc98a", 0.53 * a * fade), 2.7, true)
				else:
					var r6 := maxf(v.radius + 12.0, 33.0 * sc)
					EffectLayer._draw_barrier(ci, c, r6, PROTECT_COLOR, a * fade, _time, false)
			"guard_plates":
				for side in [-1.0, 1.0]:
					var offset: float = side * (v.radius + 11.0)
					var shield: Vector2 = c + Vector2(offset, -4.0)
					var edge := PackedVector2Array([shield + Vector2(-8, -9) * sc, shield + Vector2(8, -9) * sc,
						shield + Vector2(7, 5) * sc, shield + Vector2(0, 11) * sc, shield + Vector2(-7, 5) * sc])
					ci.draw_colored_polygon(edge, Color(col.darkened(0.45), 0.80 * a))
					edge.append(edge[0])
					ci.draw_polyline(edge, Color(col, a), 2.8, true)
			"phase":
				var ellipse: float = v.radius + 8.0
				ci.draw_arc(c, ellipse, _time * 0.85, _time * 0.85 + 1.02, 12, Color(col, 0.8 * a), 3.0, true)
				ci.draw_arc(c, ellipse, _time * 0.85 + PI, _time * 0.85 + PI + 1.02, 12, Color(col, 0.8 * a), 3.0, true)
			"heal_block":
				UnitView.draw_status_icon(ci, c + Vector2(v.radius + 11.0, -8.0), "heal_block", 8.0 * sc, a)
			"rage":
				_draw_status_flare(ci, v, Color("ff5363", a), true, low)
			"regen":
				if status_move == "canon_aqua_ring@vaporeon":
					EffectLayer.draw_aqua_ring(ci, c + Vector2(0.0, 5.0), v.radius + 14.0, _time, v.aqua_ring_pulse / UnitView.AQUA_RING_PULSE_TIME, a)
					continue
				var ph3 := fmod(_time * 1.2, 1.0)
				var p3 := Vector2(v.position.x + 14.0 * sc, v.position.y - (20.0 + ph3 * 30.0) * sc)
				var hc := Color(HEAL_COLOR, (1.0 - ph3) * a)
				ci.draw_line(p3 - Vector2(4, 0), p3 + Vector2(4, 0), hc, 2.5)
				ci.draw_line(p3 - Vector2(0, 4), p3 + Vector2(0, 4), hc, 2.5)
			"flames":
				_draw_status_flare(ci, v, Color(col, a), false, low)
			"bubbles":
				for k in (2 if low else 3):
					var ph := fmod(_time * 0.85 + float(k) / 3.0, 1.0)
					var side := 1.0 if k == 1 else -1.0
					var q := c + Vector2(side * (v.radius + 8.0), (18.0 - ph * 33.0) * sc)
					var r := (4.5 + float(k % 2) * 2.8) * sc
					ci.draw_circle(q, r, Color(col.darkened(0.45), 0.72 * a))
					ci.draw_arc(q, r, 0.0, TAU, 13, Color(col.lightened(0.28), 0.88 * a), 2.2, true)
			"slow", "snare":
				if status_move == "johto_umbreon_mean_look":
					var fade := clampf(v.status_left(str(sid)) / 0.32, 0.0, 1.0)
					EffectLayer.draw_mean_look_mark(ci, v.position, v.radius + 8.0, a * fade)
				else:
					_draw_movement_status(ci, v, aura == "snare", Color(col, a))
			"debuff":
				var phase := fmod(_time * 1.2, 1.0)
				var mote: Vector2 = v.position + Vector2(-18, -38 + phase * 24.0) * sc
				ci.draw_circle(mote, 2.5 * sc, Color(col, 0.65 * (1.0 - phase) * a))
			"mark":
				if status_move == "adventure_magnetic_marker":
					EffectLayer.draw_magnetic_mark(ci, c, v.radius + 7.0, _time, a)
					continue
				var rr := 26.0 * sc + sin(_time * 5.0) * 2.0
				var spin := _time * 1.5
				for k in 4:
					var ang8 := spin + PI * 0.5 * float(k)
					ci.draw_arc(c, rr, ang8 - 0.35, ang8 + 0.35, 6, Color(UnitView.STATUS_COLORS["mark"], 0.9 * a), 2.5, true)
			"taunt":
				var pulse9 := 0.5 + 0.5 * sin(_time * 8.0)
				ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.42))
				ci.draw_arc(Vector2.ZERO, v.radius + 14.0 + pulse9 * 6.0, 0.0, TAU, 32, Color(UnitView.STATUS_COLORS["taunt"], 0.85 * a), 4.0, true)
				ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_movement_status(ci: CanvasItem, v, rooted: bool, col: Color) -> void:
	var radius: float = v.radius + 12.0
	if rooted:
		var root_move := str((v.status_sources.get("rooted", {}) as Dictionary).get("move_id", ""))
		if root_move == "adventure_volt_net":
			return
		if root_move == "adventure_binding_vine":
			EffectLayer.draw_binding_vines(ci, v.position, radius, 1.0 - clampf(v.root_close_left / 0.25, 0.0, 1.0))
			return
		radius += 14.0 * pow(v.root_close_left / 0.25, 2.0)
		# Four anchored clamps sit outside the faction ring.
		for side in [-1.0, 1.0]:
			for depth in [-1.0, 1.0]:
				var corner: Vector2 = v.position + Vector2(side * radius, depth * radius * 0.39)
				var clamp_shape := PackedVector2Array([corner - Vector2(side * 9.0, 0), corner,
					corner - Vector2(0, depth * 7.0), corner - Vector2(side * 3.0, depth * 13.0)])
				ci.draw_polyline(clamp_shape, Color(col.darkened(0.62), col.a), 6.0, true)
				ci.draw_polyline(clamp_shape, col, 3.3, true)
		return
	ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.45))
	for k in 3:
		var start := _time * 1.3 + TAU * float(k) / 3.0
		ci.draw_arc(Vector2.ZERO, radius, start, start + 1.18, 12, Color(col.darkened(0.55), col.a), 8.0, true)
		ci.draw_arc(Vector2.ZERO, radius, start, start + 1.18, 12, col, 4.5, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_status_ice(ci: CanvasItem, v, col: Color, low: bool) -> void:
	var sc: float = v.scale_shown
	for side in [-1.0, 1.0]:
		var foot: Vector2 = v.position + Vector2(side * (v.radius + 4.0), 1.0)
		var shard := PackedVector2Array([foot + Vector2(-8, 2) * sc, foot + Vector2(-6, -18) * sc,
			foot + Vector2(side * 5.0, -34.0) * sc, foot + Vector2(8, -14) * sc, foot + Vector2(8, 2) * sc])
		ci.draw_colored_polygon(shard, Color(col.darkened(0.25), 0.68 * col.a))
		shard.append(shard[0])
		ci.draw_polyline(shard, Color(col.lightened(0.3), col.a), 2.8, true)
		if not low:
			ci.draw_line(foot + Vector2(side * 5.0, -32.0) * sc, foot, Color(col, 0.75 * col.a), 2.0, true)


func _draw_status_flare(ci: CanvasItem, v, col: Color, rage: bool, low: bool) -> void:
	var sc: float = v.scale_shown
	var radius: float = v.radius + (15.0 if rage else 5.0)
	for side in [-1.0, 1.0]:
		var foot: Vector2 = v.position + Vector2(side * radius, 4.0 if rage else -3.0)
		var height := (35.0 if rage else 20.0) + sin(_time * 6.5 + side * 1.2) * (5.0 if rage else 3.0)
		var plume := PackedVector2Array([foot + Vector2(-side * 7.0, 0.0) * sc, foot + Vector2(-side * 7.0, -height * 0.55) * sc,
			foot + Vector2(-side * 2.0, -height * 0.43) * sc, foot + Vector2(-side * 1.0, -height) * sc,
			foot + Vector2(side * 9.0, -height * 0.44) * sc, foot + Vector2(side * 6.0, 2.0) * sc])
		ci.draw_colored_polygon(plume, Color(col, 0.90 * col.a))
		if not low:
			ci.draw_line(foot, foot + Vector2(side * 3.0, -height * 0.42) * sc, Color(col.lightened(0.52), 0.92 * col.a), 2.8, true)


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


# Resolved in the current language.
func get_floating_texts() -> Array[String]:
	var out: Array[String] = []
	for tx in _texts:
		out.append(_text_of(tx))
	return out


func _text_of(tx: Dictionary) -> String:
	if tx.has("ref"):
		return BattleText.resolve(tx["ref"])
	return str(tx.get("text", ""))


# --- Drawing ---

func _draw() -> void:
	draw_rect(field_rect, MARGIN_COLOR)
	var ar := get_arena_screen_rect()
	draw_rect(Rect2(ar.position + Vector2(0, 6), ar.size), Color(0, 0, 0, 0.35))


func _draw_units() -> void:
	if sim == null:
		return
	var ci := _units_layer
	_gym.ground(ci)
	_draw_field_zones(ci)
	_draw_ultimate_zones(ci)
	_draw_recoiling_beams(ci)
	# Draw order, back to front. Ultimate warnings go under everything.
	for id in _tele:
		if not bool((_tele[id] as Dictionary)["gone"]):
			_draw_signature_telegraph(ci, _tele[id])
	# Barrel landing spots.
	for id in _barrels:
		if str((_barrels[id] as Dictionary)["state"]) == "warning":
			_draw_barrel_warning(ci, _barrels[id])
	# Trait zones from the snapshot.
	_identity.draw_zones(ci, _time)
	# Ground marks: windup ranges, aim lines, target marks, channel auras.
	for uid in _views:
		var v = _views[uid]
		if not v.visible or not v.is_drawable() or v.faint_time >= 0.0:
			continue
		if str(v.state) == "channeling":
			_draw_channel_aura(ci, v)
		var wp: float = v.windup_progress()
		if wp >= 0.0:
			_draw_attack_windup(ci, v, wp)
		elif v.target_id != "" and _views.has(v.target_id):
			var tv = _views[v.target_id]
			if tv.visible and tv.faint_time < 0.0:
				_draw_target_mark(ci, tv.position, _side_color(v.side), 0.55)
	# Aim preview.
	_draw_aim_preview(ci)
	# Shadows and team rings.
	_order.clear()
	for uid in _views:
		var v = _views[uid]
		if v.visible and v.is_drawable():
			v.draw_ground(ci, _side_color(v.side), _partner_color(v.side))
			_order.append(v)
	# Barrels do not collide, so units may walk over them.
	for id in _barrels:
		if str((_barrels[id] as Dictionary)["state"]) == "landed":
			_draw_barrel(ci, _barrels[id])
	# High-speed movement leaves a brief copy of the actual creature pose behind it.
	# Draw it below live units so the combatants and their HP remain legible.
	if not is_low_effects():
		for trail in _speed_trails:
			var fade: float = pow(1.0 - float(trail["t"]) / SPEED_TRAIL_LIFE, 1.5)
			ci.draw_texture_rect(trail["tex"], trail["rect"], false, Color(trail["color"], 0.42 * fade))
	# Sprites sorted by y. Insertion sort: few units and no allocation.
	for a in range(1, _order.size()):
		var item = _order[a]
		var b := a - 1
		while b >= 0 and (_order[b]).position.y > item.position.y:
			_order[b + 1] = _order[b]
			b -= 1
		_order[b + 1] = item
	for v in _order:
		if v.horn_drill_left > 0.0:
			EffectLayer.draw_horn_drill(ci, _body(v) + v.horn_drill_heading * v.radius * 0.42, v.horn_drill_heading, _time)
		if v.wing_rush_left > 0.0:
			EffectLayer.draw_wing_rush(ci, _body(v), v.wing_rush_heading, v.radius + 18.0, _time, clampf(v.wing_rush_left * 5.0, 0.0, 1.0))
		var toss := UltimatePatterns.toss_for_unit(sim, str(v.unit_id)) if v.hop_height > 0.0 else {}
		var unit = _unit(str(v.unit_id))
		if unit != null and str(_ug(unit, "form_id", "")) == "entei":
			for counter in v.counters:
				if counter.get("id") == "temper":
					var axis := SpriteLibrary.dir_vector(v.dir)
					var paw: Vector2 = v.position + axis * v.radius * 0.57 + axis.orthogonal() * 7.0
					EffectLayer.draw_entei_ember(ci, paw, _time)
		if v.bear_paw_heat > 0.0:
			var paw: Vector2 = _body(v, 0.65) + SpriteLibrary.dir_vector(v.dir) * v.radius * 0.64
			EffectLayer.draw_rage_knuckle(ci, paw, SpriteLibrary.dir_vector(v.dir), 0.51, _time)
		if v.shell_active:
			EffectLayer.draw_spinning_shell(ci, _body(v), v.scale_shown, _time, v.current_alpha())
		elif toss.is_empty():
			v.draw_sprite(ci, _time)
		else:
			_draw_toss_sprite(ci, v, toss)
	var fields: Variant = sim.get("field_zones")
	if fields is Array:
		for field in fields:
			if field is Dictionary and field.get("kind") == "fire_vortex":
				_draw_fire_vortex(ci, field, true)
	_draw_healing_auras(ci)
	_draw_ultimate_clones(ci)
	# Afterimages of units that left.
	for g in _ghosts:
		if g.has("to"):
			_draw_recall_ghost(ci, g)
			continue
		var p: float = float(g["t"]) / GHOST_LIFE
		var r: Rect2 = g["rect"]
		var sc := 1.0 - p * 0.8
		var c := r.get_center()
		var sz := Vector2(r.size.x * sc, r.size.y * (1.0 + p * 0.3) * sc)
		ci.draw_texture_rect(g["tex"], Rect2(c - sz * 0.5 + Vector2(0, -p * 30.0), sz), false, Color(4, 4, 4, 1.0 - p))
	# Shields and persistent statuses.
	for v in _order:
		if v.shield_left > 0.0 and v.faint_time < 0.0:
			_draw_shield_bubble(ci, v)
		if v.recovery_cue_left > 0.0 and v.faint_time < 0.0 and v.state in ["recovering", "attacking"]:
			var width: float = minf(28.0, v.radius * 1.4)
			var left: Vector2 = v.position + Vector2(-width * 0.5, 10.0)
			ci.draw_line(left, left + Vector2.RIGHT * width, Color("4e372c"), 4.0, true)
			ci.draw_line(left, left + Vector2.RIGHT * width * v.recovery_cue_left / v.recovery_cue_total, Color("ffe6b8"), 2.0, true)
		_draw_status_fx(ci, v)
	# Projectiles.
	_draw_projectiles(ci)
	# HP bars, badges, stage stars and trait counters.
	_counter_pips = []
	var bar_bounds := Rect2(Vector2.ZERO, arena_size)
	for v in _order:
		v.draw_hp_bar(ci, _side_color(v.side), _partner_color(v.side), bar_bounds)
		if not v.last_pips.is_empty():
			_counter_pips.append({"unit_id": str(v.unit_id), "pips": v.last_pips})


func _telegraph_colors(side: String) -> Array[Color]:
	match _rel(side):
		"self":
			return [ALLY_TELEGRAPH, ALLY_TELEGRAPH_EDGE]
		"mate":
			return [MATE_COLOR, TeamView.MATE_TELEGRAPH_EDGE]
	return [ENEMY_TELEGRAPH, ENEMY_TELEGRAPH_EDGE]


# The fill deepens during the windup, an outer edge closes in as a countdown, and the border blinks faster near the end.
# Enemy warnings add rotating dashes and lines that flow forwards.
func _draw_signature_telegraph(ci: CanvasItem, entry: Dictionary) -> void:
	var d: Dictionary = entry["data"]
	var windup: float = maxf(0.05, float(d.get("windup", 1.0)))
	var tl: float = clampf(float(entry["time_left"]), 0.0, windup)
	var progress := 1.0 - tl / windup
	var cols := _telegraph_colors(str(d.get("side", "")))
	var base: Color = cols[0]
	var edge: Color = cols[1]
	var enemy := _is_enemy(str(d.get("side", "")))
	if d.has("pattern"):
		_draw_pattern_warning(ci, d, edge, progress)
		return
	var blink_hz := lerpf(3.0, 12.0, progress)
	var blink := sin(_time * TAU * blink_hz) > 0.0
	var edge_col := edge if blink else base
	var move := _move(str(d.get("move_id", "")))
	match str(move.get("pulse_fx", "")):
		"rescue_wings":
			var actor = _views.get(str(d.get("unit_id", "")))
			var feet: Vector2 = actor.position if actor != null else to_display(_vec(d["center"]))
			EffectLayer.draw_rescue_wings(ci, feet, float(d["radius"]), lerpf(0.3, 0.85, progress), 0.43 + progress * 0.29)
			return
		"ground_whiteout":
			EffectLayer.draw_ground_whiteout(ci, to_display(_vec(d["center"])), float(d["radius"]), _time, 0.28 + progress * 0.42)
			return
		"whiteout":
			EffectLayer.draw_whiteout_shower(ci, to_display(_vec(d["center"])), float(d["radius"]), 0, progress * 0.21)
			return
	if move.get("beam_style") == "wind":
		var from := to_display(_vec(d.get("origin", Vector2.ZERO)))
		var axis := dir_to_display(_vec(d.get("direction", Vector2.UP)))
		var actor = _views.get(str(d.get("unit_id", "")))
		EffectLayer.draw_wind_intake(ci, _beam_muzzle(actor, from, axis), axis, progress, _time)
	if move.get("pulse_fx") == "wishfall":
		_draw_wishfall_warning(ci, _vec(d["center"]), float(d["radius"]), move, 0, progress * 0.45)
		return
	if move.get("pulse_fx") == "cloud_echo":
		var center := _vec(d.get("center", Vector2.ZERO))
		var radius := float(d.get("radius", 89.0))
		for site in UltimatePatterns.wind_funnel_sites(center, radius, move, 0.0):
			var ground := to_display(site)
			ci.draw_arc(ground, float(move["funnel_radius"]) * (0.57 + progress * 0.42),
				progress * PI, progress * PI + PI * 1.5, 22, Color("d2f7ea", 0.28 + 0.52 * progress), 2.1, true)
		return
	if move.get("pulse_fx") == "dragon_ascent":
		var actor = _views.get(str(d.get("unit_id", "")))
		if actor != null:
			var at := _body(actor)
			ci.draw_arc(at, 22.0 + 15.0 * progress, -2.9, -0.19, 25, Color("e2ec8b", 0.75), 3.1, true)
			ci.draw_arc(at - Vector2(0, 9), 16.0 + 9.0 * progress, 0.1, PI - 0.1, 22, Color("78f7b0", progress), 2.2, true)
		return
	if bool(move.get("lane_strikes", false)):
		_draw_lane_strike_markers(ci, d, move, edge_col)
		return
	if str(d.get("shape", "circle")) == "line":
		var o := to_display(_vec(d.get("origin", Vector2.ZERO)))
		var dir := dir_to_display(_vec(d.get("direction", Vector2.UP)))
		var n := Vector2(-dir.y, dir.x)
		var length: float = float(d.get("length", 200.0))
		var w: float = float(d.get("width", 48.0))
		if enemy:
			_fill_rect_dir(ci, o, dir, length, w, Color(0.1, 0.0, 0.02, 0.28))
		_fill_rect_dir(ci, o, dir, length, w, Color(base, (0.34 if enemy else 0.2) + 0.08 * progress))
		_fill_rect_dir(ci, o, dir, length * progress, w, Color(base, 0.4 if enemy else 0.32))
		# The closing edge starts 1.7 times as wide as the area.
		var ww := w * (1.0 + 0.7 * (1.0 - progress))
		for s in [-1.0, 1.0]:
			ci.draw_line(o + n * ww * 0.5 * s, o + dir * length + n * ww * 0.5 * s, Color(base, 0.55), 2.0)
			ci.draw_line(o + n * w * 0.5 * s, o + dir * length + n * w * 0.5 * s, edge_col, 4.0)
		ci.draw_line(o + dir * length + n * w * 0.5, o + dir * length - n * w * 0.5, edge_col, 4.0)
		if enemy:
			# Short bright lines advance in the attack direction.
			var spacing := 46.0
			var off := fmod(_time * 140.0, spacing)
			var k := 0
			while k * spacing + off < length - 10.0:
				var c := o + dir * (float(k) * spacing + off)
				ci.draw_line(c - dir * 8.0, c + dir * 4.0, Color(edge, 0.75), 3.0, true)
				k += 1
	else:
		var c := to_display(_vec(d.get("center", Vector2.ZERO)))
		var r: float = float(d.get("radius", 64.0))
		if enemy:
			ci.draw_circle(c, r, Color(0.1, 0.0, 0.02, 0.28))
		ci.draw_circle(c, r, Color(base, (0.34 if enemy else 0.2) + 0.08 * progress))
		ci.draw_circle(c, r * progress, Color(base, 0.4 if enemy else 0.3))
		ci.draw_arc(c, r * (1.0 + 0.6 * (1.0 - progress)), 0.0, TAU, 48, Color(base, 0.6), 3.0, true)
		ci.draw_arc(c, r, 0.0, TAU, 48, edge_col, 4.0, true)
		if enemy:
			var segs := 12
			var spin := _time * 1.6
			for k in segs:
				var a0 := spin + TAU * float(k) / float(segs)
				ci.draw_arc(c, r + 9.0, a0, a0 + TAU / float(segs) * 0.5, 6, Color(edge, 0.9), 3.0, true)
			# Exclamation mark.
			ci.draw_line(c + Vector2(0, -14), c + Vector2(0, 4), Color(edge, 0.9), 5.0)
			ci.draw_circle(c + Vector2(0, 11), 3.0, Color(edge, 0.9))
		# Line from the caster to the area.
		var caster = _views.get(str(d.get("unit_id", "")))
		if caster != null:
			ci.draw_dashed_line(caster.position, c, Color(base, 0.6), 2.0, 8.0)


func _draw_wishfall_warning(ci: CanvasItem, center: Vector2, radius: float, move: Dictionary, beat: int, phase: float) -> void:
	if beat == 0:
		var size := float(move["wish_star_radius"])
		var sites := UltimatePatterns.wish_star_sites(center, radius, size)
		for i in sites.size():
			var delay := float(i % 3) * 0.13
			var progress := clampf((phase - delay) / (1.0 - delay), 0.0, 1.0)
			EffectLayer.draw_wishfall_site(ci, to_display(sites[i]), size, progress, false)
	else:
		var size := UltimatePatterns.delayed_pulse_radius(move, radius, beat)
		EffectLayer.draw_wishfall_site(ci, to_display(center), size, phase, true)


static func _draw_lane_outline(ci: CanvasItem, origin: Vector2, axis: Vector2, length: float, width: float, color: Color) -> void:
	var side := axis.orthogonal() * width * 0.5
	var tip := origin + axis * length
	ci.draw_polyline(PackedVector2Array([origin - side, tip - side, tip + side, origin + side, origin - side]), color, 1.7, true)


func _draw_pattern_warning(ci: CanvasItem, data: Dictionary, col: Color, progress: float) -> void:
	var origin := to_display(_vec(data["origin"]))
	var facing := dir_to_display(_vec(data.get("direction", Vector2.RIGHT)))
	if data.get("move_id") == "adventure_hoenn_shear_step" and data.get("dash_trail", false):
		EffectLayer.draw_shear_warning(ci, origin, facing, float(data["length"]), float(data["width"]), progress)
		return
	if data.get("move_id") == "adventure_dread_seal":
		EffectLayer.draw_dread_warning(ci, to_display(_vec(data["center"])), float(data["radius"]), progress)
		return
	if data.get("move_id") == "adventure_time_seed":
		EffectLayer.draw_time_seed(ci, origin, to_display(_vec(data["center"])), float(data["radius"]), progress)
		return
	if data.get("move_id") == "johto_celebi_ancient_power" and data.get("pattern") == "dart":
		EffectLayer.draw_time_echo_lane(ci, origin, facing, float(data["length"]), progress)
		return
	if data.get("move_id") == "hoenn_pressure_rain":
		var length := float(data["length"])
		var width := float(data["width"])
		var intensity := lerpf(0.14, 0.82, smoothstep(0.43, 1.0, progress))
		_fill_rect_dir(ci, origin, facing, length, width, Color("348eaf", 0.21 * intensity))
		_draw_lane_outline(ci, origin, facing, length, width, Color(col, intensity))
		return
	if data.has("lob_spacing"):
		var radius := float(data["radius"])
		var points := AttackPatterns.rock_lob_points(data)
		for i in points.size():
			var landing := to_display(points[i])
			EffectLayer.draw_lob_stone(ci, origin, landing, radius, progress, i)
		return
	if data.get("move_id") == "hoenn_spore_patch" and not data.get("spore_pop", false):
		var sites := UltimatePatterns.spore_sites(_vec(data["center"]), _vec(data.get("direction")), arena_size)
		for i in sites.size():
			var point := to_display(sites[i])
			ci.draw_circle(point, 12.0, Color("a3ca60", 0.20 + 0.16 * progress))
			ci.draw_arc(point, 13.0, 0.0, TAU, 16, Color("cfe996", 0.73), 1.5, true)
			var seed := origin.lerp(point, progress) + Vector2(0.0, -sin(PI * progress) * (39.0 + float(i) * 7.0))
			ci.draw_circle(seed, 3.6, Color("e3fc9e"), true)
		return
	if data.get("spore_pop", false):
		return
	var converted := data.duplicate()
	converted["origin"] = origin
	converted["direction"] = facing
	if data.has("center"):
		converted["center"] = to_display(_vec(data["center"]))
	if data.get("pattern") == "ribbon" and data.get("finisher", false):
		var length := float(data["length"])
		var width := float(data["width"])
		_fill_rect_dir(ci, origin, facing, length, width, Color("30bfd0", 0.28))
		for track in [-1.0, 1.0]:
			var film := PackedVector2Array()
			for i in range(13):
				var along := float(i) / 12.0
				var ripple := sin(along * TAU * 2.0 + progress * TAU * 1.5) * 3.6
				film.append(origin + facing * length * along + facing.orthogonal() * (width * 0.36 * track + ripple))
			ci.draw_polyline(film, Color("9bfaff", 0.78), 2.0, true)
		return
	_draw_pattern_shape(ci, converted, col, progress)


func _draw_pattern_shape(ci: CanvasItem, data: Dictionary, col: Color, progress: float) -> void:
	var origin: Vector2 = data["origin"]
	var facing: Vector2 = data["direction"] if data.has("direction") else Vector2.RIGHT
	var reach := float(data.get("length", 0.0))
	match str(data["shape"]):
		"rect":
			var width := float(data["width"])
			var side := facing.orthogonal() * width * 0.5
			var fore := facing * reach
			_fill_rect_dir(ci, origin, facing, reach, width, Color(col, 0.13 + 0.18 * progress))
			ci.draw_polyline(PackedVector2Array([origin - side, origin + side, origin + fore + side,
				origin + fore - side, origin - side]), Color(col.lightened(0.25), 0.81), 2.0, true)
			var line_at := origin + side * lerpf(-1.0, 1.0, progress)
			ci.draw_line(line_at, line_at + fore, Color(col.lightened(0.57), 0.85), 2.5, true)
		"line":
			var width := float(data["width"])
			_fill_rect_dir(ci, origin, facing, reach, width, Color(col, 0.16 + 0.24 * progress))
			_fill_rect_dir(ci, origin, facing, reach * progress, width * 0.48, Color(col, 0.38))
			var side := facing.orthogonal() * width * 0.5
			ci.draw_line(origin + side, origin + side + facing * reach, Color(col, 0.85), 2.0, true)
			ci.draw_line(origin - side, origin - side + facing * reach, Color(col, 0.85), 2.0, true)
		"cone":
			var half := float(data["half_angle"])
			_fill_cone(ci, origin, facing.angle(), half, reach, Color(col, 0.14 + progress * 0.19))
			ci.draw_arc(origin, reach, facing.angle() - half, facing.angle() + half, 22, Color(col, 0.82), 2.5, true)
		_:
			var center: Vector2 = data["center"]
			var radius := float(data["radius"])
			ci.draw_circle(center, radius, Color(col, 0.08 + 0.15 * progress))
			# Open boundary marks show the damage area without forming a spell circle.
			for segment in 8:
				var angle := TAU * float(segment) / 8.0
				ci.draw_arc(center, radius, angle, angle + 0.43, 6, Color(col, 0.5 + 0.32 * progress), 2.0, true)
			if data.get("field") == "fire_vortex":
				EffectLayer.draw_fire_vortex(ci, center, radius * lerpf(1.16, 0.96, progress), _time, 0.46 * progress, false)
				return
			if data.get("pattern", "") == "bomb":
				var falling := center + Vector2(0.0, -75.0 * (1.0 - progress))
				ci.draw_line(falling + Vector2(0.0, -20.0), falling, Color(col, 0.84), 4.0, true)
				ci.draw_circle(falling, 4.5, col.lightened(0.45))


func _draw_lane_strike_markers(ci: CanvasItem, shape: Dictionary, move: Dictionary, col: Color, first: int = 0) -> void:
	var origin := to_display(_vec(shape.get("origin", Vector2.ZERO)))
	var dir := dir_to_display(_vec(shape.get("direction", Vector2.UP)))
	var length := float(shape.get("length", 200.0))
	var radius := UltimatePatterns.lane_strike_radius(float(shape.get("width", 48.0)))
	var count := UltimatePatterns.lane_strike_count(move)
	for i in range(first, count):
		var point := UltimatePatterns.lane_strike_center(origin, dir, length, i, count)
		ci.draw_circle(point, radius, Color(col, 0.14))
		ci.draw_arc(point, radius, 0.0, TAU, 24, Color(col, 0.75 if i == first else 0.45), 2.0)


func _fill_rect_dir(ci: CanvasItem, o: Vector2, dir: Vector2, length: float, width: float, col: Color) -> void:
	if length <= 0.5:
		return
	var n := Vector2(-dir.y, dir.x) * width * 0.5
	_quad[0] = o + n
	_quad[1] = o + dir * length + n
	_quad[2] = o + dir * length - n
	_quad[3] = o - n
	ci.draw_colored_polygon(_quad, col)


func _draw_channel_aura(ci: CanvasItem, v) -> void:
	var m := _move(_channel_move(str(v.unit_id)))
	var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var pulse := 0.5 + 0.5 * sin(_time * 14.0)
	ci.draw_set_transform(v.position, 0.0, Vector2(1.0, 0.45))
	ci.draw_arc(Vector2.ZERO, v.radius + 10.0 + pulse * 6.0, 0.0, TAU, 32, Color(col, 0.9), 4.0, true)
	ci.draw_circle(Vector2.ZERO, v.radius + 6.0, Color(col, 0.18 + 0.12 * pulse))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# Rising energy lines.
	for k in 4:
		var ph := fmod(_time * 1.8 + float(k) * 0.25, 1.0)
		var x: float = v.position.x + (float(k) - 1.5) * 10.0
		var y0: float = v.position.y - ph * 56.0
		ci.draw_line(Vector2(x, y0), Vector2(x, y0 - 10.0), Color(col.lightened(0.3), 1.0 - ph), 3.0)


func _channel_move(unit_id: String) -> String:
	for id in _tele:
		var d: Dictionary = (_tele[id] as Dictionary)["data"]
		if not d.has("pattern") and str(d.get("unit_id", "")) == unit_id:
			return str(d.get("move_id", ""))
	var u = _unit(unit_id)
	if u != null:
		var sm = u.get("signature_move_id")
		if sm != null:
			return str(sm)
	return ""


func _draw_shield_bubble(ci: CanvasItem, v) -> void:
	var fade := lerpf(0.50, 1.0, clampf(v.shield_left / 0.45, 0.0, 1.0))
	var a: float = v.current_alpha() * fade
	var c: Vector2 = _body(v)
	var r := maxf(v.radius + 13.0, 32.0 * v.scale_shown)
	if v.shield_move_id == "hoenn_compression_coat":
		var lock := 1.0 - smoothstep(1.51, 1.8, v.shield_left)
		EffectLayer.draw_compression_shell(ci, c, r, lock, (1.0 - fade) * 0.42, v.shield_hit_side, v.shield_hit_left / 0.17, a)
		return
	ci.draw_circle(c, r, Color(SHIELD_COLOR, 0.08 * a))
	ci.draw_arc(c, r, 0.0, TAU, 40, Color(SHIELD_COLOR.darkened(0.56), 0.82 * a), 6.0, true)
	ci.draw_arc(c, r, 0.0, TAU, 40, Color(SHIELD_COLOR, 0.93 * a), 3.5, true)
	if v.shield_hit_left > 0.0:
		var angle: float = v.shield_hit_side.angle()
		var flash: float = v.shield_hit_left / 0.17
		ci.draw_arc(c, r, angle - 0.52, angle + 0.52, 12, Color("e4f5ff", a * flash), 6.0, true)
		ci.draw_arc(c, r + 4.0, angle - 0.34, angle + 0.34, 10, Color(SHIELD_COLOR, a * flash * 0.58), 2.0, true)


func _compute_aim_shape(preview: Dictionary) -> Dictionary:
	if not (preview.get("point") is Vector2):
		return {}
	var uid: String = str(preview.get("unit_id", ""))
	var u = _unit(uid)
	if u == null:
		return {}
	var move_id: String = str(preview.get("move_id", ""))
	if move_id == "":
		var sm = u.get("signature_move_id")
		move_id = str(sm) if sm != null else ""
	if move_id == "":
		var cr: Dictionary = _creatures.get(str(u.creature_id), {})
		move_id = str(cr.get("signature", ""))
	var m := _move(move_id)
	if m.is_empty():
		return {}
	var shape := signature_area(_vec(u.position), preview["point"], m, _vec(u.facing))
	shape["move_id"] = move_id
	shape["unit_id"] = uid
	return shape


func _draw_aim_preview(ci: CanvasItem) -> void:
	if _aim.is_empty():
		return
	var kind: String = str(_aim.get("kind", ""))
	var valid := bool(_aim.get("valid", true))
	match kind:
		"signature":
			_aim_shape = _compute_aim_shape(_aim)   # the caster moves, so recompute every frame
			if _aim_shape.is_empty():
				return
			var col: Color = AIM_COLOR if valid else INVALID_COLOR
			var origin := to_display(_aim_shape["origin"])
			var dir := dir_to_display(_aim_shape["direction"])
			var aim_pt := to_display(_aim["point"])
			# Dashed range ring.
			var rng: float = float(_aim_shape["range"])
			var dashes := 36
			var bounds := Rect2(Vector2.ZERO, arena_size).grow(-2.0)
			for k in dashes:
				if k % 2 == 0:
					var a0 := TAU * float(k) / float(dashes)
					var a1 := a0 + TAU / float(dashes)
					# Only dashes inside the arena, because the World layer does not clip.
					if bounds.has_point(origin + Vector2(cos(a0), sin(a0)) * rng) and bounds.has_point(origin + Vector2(cos(a1), sin(a1)) * rng):
						ci.draw_arc(origin, rng, a0, a1, 4, Color(col, 0.45), 2.0, true)
			if str(_aim_shape["shape"]) == "line":
				var length: float = float(_aim_shape["length"])
				var w: float = float(_aim_shape["width"])
				var n := Vector2(-dir.y, dir.x)
				_fill_rect_dir(ci, origin, dir, length, w, Color(col, 0.26))
				for s in [-1.0, 1.0]:
					ci.draw_line(origin + n * w * 0.5 * s, origin + dir * length + n * w * 0.5 * s, Color(col, 0.95), 4.0)
				ci.draw_line(origin + dir * length + n * w * 0.5, origin + dir * length - n * w * 0.5, Color(col, 0.95), 4.0)
			else:
				var c := to_display(_aim_shape["center"])
				var r: float = float(_aim_shape["radius"])
				ci.draw_circle(c, r, Color(col, 0.26))
				ci.draw_arc(c, r, 0.0, TAU, 48, Color(col, 0.95), 4.0, true)
				ci.draw_dashed_line(origin, c, Color(col, 0.7), 2.0, 8.0)
			_draw_reticle(ci, aim_pt + Vector2(0, BODY_HEIGHT * 0.6), col, 0.5)
		"partner":
			# Partner entry point.
			var colp: Color = PARTNER_ALLY if valid else INVALID_COLOR
			var at := to_display(partner_spawn_world(viewer_side))
			var pulse := 0.5 + 0.5 * sin(_time * 6.0)
			ci.draw_set_transform(at, 0.0, Vector2(1.0, 0.45))
			ci.draw_circle(Vector2.ZERO, 30.0, Color(colp, 0.16 + 0.1 * pulse))
			for k in 10:
				var a0 := _time * 2.0 + TAU * float(k) / 10.0
				ci.draw_arc(Vector2.ZERO, 34.0, a0, a0 + TAU / 20.0, 6, Color(colp, 0.95), 4.0, true)
			ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		"evolve":
			var cole: Color = GOLD if valid else INVALID_COLOR
			var ve = _views.get(_active_id(viewer_side))
			if ve == null or not ve.visible:
				return
			var ce: Vector2 = _body(ve)
			ci.draw_circle(ce, 42.0, Color(cole, 0.16))
			ci.draw_arc(ce, 42.0, 0.0, TAU, 40, Color(cole, 0.95), 4.0, true)
			for k in 3:
				var ph := fmod(_time * 1.5 + float(k) / 3.0, 1.0)
				var yy2: float = ce.y + 24.0 - ph * 56.0
				var xx: float = ce.x + (float(k) - 1.0) * 18.0
				ci.draw_polyline(PackedVector2Array([Vector2(xx - 7.0, yy2 + 5.0), Vector2(xx, yy2 - 3.0), Vector2(xx + 7.0, yy2 + 5.0)]), Color(cole, 1.0 - ph), 3.5)
			_draw_target_mark(ci, ve.position, cole, 0.95)
		"blocked":
			# Red frame on units that cannot be targeted (2v2 teammates).
			var vb = _views.get(str(_aim.get("unit_id", "")))
			if vb != null and vb.visible:
				ci.draw_circle(_body(vb), 38.0, Color(INVALID_COLOR, 0.16))
				_draw_target_mark(ci, vb.position, INVALID_COLOR, 0.95)
		"swap", "shield":
			var col2: Color = (Color("c4a5e5") if kind == "swap" else SHIELD_COLOR) if valid else INVALID_COLOR
			var target_id: String = str(_aim.get("unit_id", ""))
			if kind == "swap" or not _views.has(target_id):
				target_id = _active_id(viewer_side)
			var v = _views.get(target_id)
			if v == null or not v.visible:
				return
			var c2: Vector2 = _body(v)
			var spin := _time * 3.0
			ci.draw_circle(c2, 40.0, Color(col2, 0.18))
			for k in 2:
				var a := spin + PI * float(k)
				ci.draw_arc(c2, 40.0, a, a + PI * 0.7, 12, Color(col2, 0.95), 5.0, true)
				var tip := c2 + Vector2(cos(a + PI * 0.7), sin(a + PI * 0.7)) * 40.0
				ci.draw_circle(tip, 5.0, Color(col2, 0.95))
			_draw_target_mark(ci, v.position, col2, 0.95)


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


func _draw_attack_windup(ci: CanvasItem, v, progress: float) -> void:
	var m: Dictionary = _move(str(v.windup_move_id))
	var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
	var kind := str(m.get("kind", ""))
	var tv = _views.get(v.windup_target_id)
	var origin: Vector2 = v.position
	var profile := _attack_profile(v.unit_id, str(v.windup_move_id))
	var pattern := str(profile.get("kind", ""))
	if kind == "dash" and v.windup_direction != Vector2.ZERO:
		var aim: Vector2 = v.windup_direction.normalized()
		var limit: Vector2 = Vector2.ONE * v.radius
		var tip: Vector2 = (origin + aim * float(profile.get("distance", m.get("dash_distance", m.get("range", 100.0))))).clamp(limit, arena_size - limit)
		var start := origin.move_toward(tip, v.radius)
		var side := aim.orthogonal() * 7.0
		ci.draw_line(start, tip, Color(col, 0.3), 3.0, true)
		ci.draw_line(start, start.lerp(tip, progress), Color(col.lightened(0.3), 0.92), 5.0, true)
		ci.draw_colored_polygon(PackedVector2Array([tip, tip - aim * 13.0 + side, tip - aim * 13.0 - side]), Color(col.lightened(0.3), 0.8))
		return
	var target: Vector2 = tv.position if tv != null else origin + SpriteLibrary.dir_vector(v.dir) * 80.0
	if tv == null and _barrels.has(str(v.windup_target_id)):
		# The target may be a barrel.
		target = to_display((_barrels[str(v.windup_target_id)] as Dictionary)["pos"])
	var dirv := target - origin
	if dirv.length_squared() < 1.0:
		dirv = SpriteLibrary.dir_vector(v.dir)
	dirv = dirv.normalized()
	var rng := AttackPatterns.reach(profile, m) if not m.is_empty() else 44.0
	if pattern in AttackPatterns.CONTACT or pattern == "beam":
		var facing: Vector2 = v.windup_direction if v.windup_direction != Vector2.ZERO else dirv
		var shape := AttackPatterns.area(origin, facing, v.radius, m, profile)
		shape["pattern"] = pattern
		# The delayed beam gets its complete lane warning once the charge finishes.
		if pattern == "beam":
			ci.draw_line(origin + facing * v.radius, origin + facing * rng * progress, Color(col, 0.75), 2.5, true)
		else:
			_draw_pattern_shape(ci, shape, col, progress)
			if v.windup_move_id == "adventure_gravity_crush":
				EffectLayer.draw_gravity_charge(ci, _body(v), float(shape["length"]), progress)
			if v.windup_move_id == "johto_ursaring_hammer_arm":
				var shoulder: Vector2 = _body(v) + facing * 10.0
				EffectLayer.draw_hammer_fist(ci, shoulder - Vector2(0.0, 21.0 * smoothstep(0.15, 0.65, progress)),
					facing, 18.0, 0.68 * smoothstep(0.05, 0.32, progress))
			if v.windup_move_id == "johto_entei_stomping_tantrum":
				var paw: Vector2 = v.position + facing * 14.0
				EffectLayer.draw_stomp_paw(ci, paw - Vector2(0.0, 26.0 * smoothstep(0.12, 0.76, progress)), facing,
					14.0, 0.65 * smoothstep(0.12, 0.60, progress))
			if v.windup_move_id == "adventure_pincer_clamp":
				var jaw: Vector2 = _body(v) + facing * float(shape["length"]) * 0.58
				EffectLayer.draw_pinsir_pincers(ci, jaw, facing, 35.0, 0.2 * progress, 0.75 * progress)
			if v.windup_move_id == "hoenn_jaw_sweep":
				var body := _body(v)
				var jaw_axis := facing.rotated(lerpf(-1.12, 0.0, smoothstep(0.06, 1.0, progress)))
				var jaw: Vector2 = body + jaw_axis * float(shape["length"]) * 0.69
				EffectLayer.draw_mawile_jaw(ci, jaw, jaw_axis, 35.0, smoothstep(0.71, 1.0, progress),
					smoothstep(0.16, 0.62, progress) * 0.86, -0.42 * (1.0 - progress))
		return
	if profile.has("parallel_spacing"):
		var width := float(profile["parallel_spacing"]) * (int(profile["count"]) - 1) + 2.0 * float(profile["hit_radius"])
		var muzzle: Vector2 = origin + dirv * v.radius
		_fill_rect_dir(ci, muzzle, dirv, rng, width, Color(col, 0.11 + 0.14 * progress))
		var edge := dirv.orthogonal() * width * 0.5
		var face := muzzle + dirv * (10.0 + 20.0 * progress)
		ci.draw_line(face - edge, face + edge, Color("e5eef8", 0.53 + 0.39 * progress), 3.0, true)
		return
	if pattern in ["fan", "stagger"] and float(profile.get("spread", 0.0)) > 0.0:
		var half := deg_to_rad(float(profile["spread"]) * 0.5)
		_fill_cone(ci, origin, dirv.angle(), half, rng, Color(col, 0.08 + progress * 0.10))
		for angle in [-half, 0.0, half]:
			var ray := dirv.rotated(angle)
			ci.draw_dashed_line(origin + ray * v.radius, origin + ray * rng, Color(col, 0.3 + progress * 0.34), 2.0, 9.0)
		return
	if str(m.get("kind", "melee")) == "melee" and pattern != "wave":
		# Melee: a cone whose inner part fills up during the windup.
		var reach: float = rng + v.radius
		var half := deg_to_rad(42.0)
		var base_ang := dirv.angle()
		_fill_cone(ci, origin, base_ang, half, reach, Color(col, 0.16 + 0.12 * progress))
		_fill_cone(ci, origin, base_ang, half, reach * progress, Color(col, 0.30))
		ci.draw_arc(origin, reach, base_ang - half, base_ang + half, 12, Color(col, 0.85), 2.5, true)
	else:
		# Ranged, non-homing: a line to the target position at launch.
		var start: Vector2 = origin + dirv * (v.radius + 4.0)
		var end := target
		var w := 2.0 + 2.0 * progress
		ci.draw_dashed_line(start, end, Color(col, 0.45 + 0.45 * progress), w, 8.0)
		ci.draw_arc(origin, rng, dirv.angle() - 0.35, dirv.angle() + 0.35, 10, Color(col, 0.35), 2.0, true)
		_draw_target_mark(ci, target, col, 0.45 + 0.4 * progress)


func _fill_cone(ci: CanvasItem, origin: Vector2, base_ang: float, half: float, reach: float, col: Color) -> void:
	if reach <= 1.0:
		return
	var n := _cone.size()
	_cone[0] = origin
	for k in range(1, n):
		var a := base_ang - half + 2.0 * half * float(k - 1) / float(n - 2)
		_cone[k] = origin + Vector2(cos(a), sin(a)) * reach
	ci.draw_colored_polygon(_cone, col)


func _draw_reticle(ci: CanvasItem, pos: Vector2, col: Color, progress: float) -> void:
	var r := 30.0 - 10.0 * progress
	var spin := _time * 3.0
	var c := pos + Vector2(0, -BODY_HEIGHT * 0.6)
	for k in 4:
		var a := spin + float(k) * PI * 0.5
		ci.draw_arc(c, r, a - 0.4, a + 0.4, 6, Color(col, 0.9), 3.0, true)
	ci.draw_circle(c, 3.0, Color(col, 0.9))


# Four corner brackets that breathe slightly.
func _draw_target_mark(ci: CanvasItem, pos: Vector2, col: Color, alpha: float) -> void:
	var c := pos + Vector2(0, -BODY_HEIGHT * 0.8)
	var h := 30.0 + sin(_time * 5.0) * 2.0
	var l := 9.0
	var cc := Color(col, alpha)
	for k in 4:
		var sx := -1.0 if k % 2 == 0 else 1.0
		var sy := -1.0 if k < 2 else 1.0
		var corner: Vector2 = c + Vector2(h * sx, h * sy)
		ci.draw_line(corner, corner - Vector2(l * sx, 0), cc, 3.0)
		ci.draw_line(corner, corner - Vector2(0, l * sy), cc, 3.0)


func _draw_projectiles(ci: CanvasItem) -> void:
	for id in _wind_wall_dents.keys():
		if float(_wind_wall_dents[id]["until"]) <= _time:
			_wind_wall_dents.erase(id)
	var projs = sim.get("projectiles")
	if not (projs is Array):
		return
	var low := is_low_effects()
	for p in projs:
		if not (p is Dictionary):
			continue
		var pd: Dictionary = p
		var owner = _views.get(str(pd.get("owner_id", "")))
		var body_k := _body_vfx_scale(owner)
		var pos: Vector2 = to_display(_projectile_world_pos(pd)) + Vector2(0, -BODY_HEIGHT * body_k)
		var vel: Vector2 = dir_to_display(_vec(pd.get("velocity", Vector2.RIGHT)))
		var mid: String = str(pd.get("move_id", ""))
		var m := _move(mid)
		var col: Color = TYPE_COLORS.get(str(m.get("type", "normal")), Color.WHITE)
		# Shape and trail come from profile.travel, or from the type.
		var profile_id: String = get_vfx_profile_id(mid)
		var travel: Dictionary = get_vfx_library().travel(profile_id)
		var recipe := str(pd.get("shape", ""))
		var shape := _projectile_shape(str(travel.get("shape", "orb")) if recipe.is_empty() else recipe, str(m.get("type", "normal")))
		var trail: String = str(travel.get("trail", "line"))
		var weight := int(pd.get("weight", 1))
		var pattern := str(pd.get("pattern", ""))
		var branch := bool(pd.get("split_child", false))
		var primary := bool(pd.get("split_center", false))
		var water_flank: bool = pd.get("followup_style") == "water_flank"
		var traced := pattern in ["homing", "curve", "return", "ricochet", "fox_fire"] or branch or primary or water_flank
		var reflected := bool(pd.get("deflected", false))
		if primary:
			col = col.lightened(0.43)
		var edge := _side_color(str(pd.get("side", ""))) if reflected else col
		if reflected:
			col = edge.lightened(0.30)
		var size_k: float = float(travel.get("size", 1.0)) * (1.14 if low else 1.26) * body_k * (1.0 + 0.22 * (weight - 1))
		if pattern == "wave":
			size_k *= 1.17
		elif branch or water_flank:
			size_k *= 0.66
		elif primary:
			size_k *= 1.12
		var dir := vel.normalized() if vel.length_squared() > 1.0 else Vector2.RIGHT
		if recipe in ["wish_star", "wish_star_core"]:
			EffectLayer.draw_wish_star(ci, pos, dir, float(pd["age"]), recipe == "wish_star_core", edge if reflected else Color("ffd587"))
			continue
		if mid == "adventure_wing_conductor":
			var tint := edge if reflected else (Color("bce8ff") if branch else Color("ffd479"))
			EffectLayer.draw_thunderbank(ci, pos, dir, 0.76 if branch else 1.02, tint, branch)
			continue
		if mid == "adventure_thunderbank":
			var returning := int(pd.get("bounces", 0)) == 0
			var tint := edge if reflected else (Color("95dcff") if returning else Color("ffd169"))
			EffectLayer.draw_thunderbank(ci, pos, dir, minf(size_k, 1.65), tint, returning)
			continue
		if mid == "canon_psyshock" and pd.get("form") == "mew":
			EffectLayer.draw_mew_psychic_shot(ci, pos, dir, branch, float(pd["age"]),
				edge if reflected else Color("f2a9e8"))
			continue
		if recipe.begins_with("rolling_rock_"):
			EffectLayer.draw_scatter_stone(ci, pos + Vector2(0, BODY_HEIGHT * body_k), dir,
				recipe == "rolling_rock_core", float(pd["age"]), edge if reflected else Color("e4cda7"))
			continue
		if recipe.begins_with("jolteon_volt_"):
			var beat := int(recipe.trim_prefix("jolteon_volt_"))
			var alt := Color("ffe898") if beat % 2 == 0 else Color("f9f4d2")
			EffectLayer.draw_volt_thread(ci, pos + Vector2(0, (float(beat % 2) - 0.5) * 5.0), dir,
				float(pd["age"]) + beat * 0.12, edge if reflected else alt)
			continue
		if recipe == "cinder_wisp":
			EffectLayer.draw_cinder_wisp(ci, pos, dir, float(pd["age"]), edge if reflected else Color("aa71e9"))
			continue
		if pd.get("followup_style") == "time_echo":
			ci.draw_line(pos - dir * 28.0, pos, Color("9ae0cb", 0.54), 4.0, true)
			_draw_travel_shape(ci, "clod", pos, dir, Color("a3e4d0"), size_k * 0.78, _time)
			continue
		if pd.has("chime_beat"):
			var beat := int(pd["chime_beat"])
			var tint: Color = [Color("e3f7f6"), Color("b3e5ff"), Color("fff0bb")][beat]
			var head := pos + Vector2(-2.0, 4.0) * size_k
			ci.draw_line(pos - dir * 22.0 * size_k, pos, Color(tint, 0.45), 2.0, true)
			ci.draw_circle(head, (3.2 + beat * 0.5) * size_k, tint)
			ci.draw_line(head + Vector2(3.0, 0.0) * size_k, head + Vector2(3.0, -12.0) * size_k, tint, 2.0, true)
			ci.draw_line(head + Vector2(3.0, -12.0) * size_k, head + Vector2(8.0, -9.0) * size_k, tint, 2.0, true)
			continue
		if mid == "adventure_volt_net":
			EffectLayer.draw_volt_thread(ci, pos, dir, float(pd["age"]), edge if reflected else Color("ffdb77"))
			continue
		if recipe.begins_with("hex_"):
			var cast_side := -1.0 if recipe == "hex_flank_l" else (1.0 if recipe == "hex_flank_r" else 0.0)
			EffectLayer.draw_hex_wisp(ci, pos, dir, float(pd["age"]), cast_side, edge if reflected else Color("bd85ec"))
			continue
		if mid == "canon_water_pulse@blastoise":
			EffectLayer.draw_compressed_pulse(ci, pos, dir, float(pd["age"]), edge if reflected else Color("79dafa"))
			continue
		if mid == "adventure_magnetic_marker":
			EffectLayer.draw_magnetic_shot(ci, pos, dir, _projectile_paths.get(str(pd["id"]), []), BODY_HEIGHT * body_k,
				edge if reflected else Color("93ded8"))
			continue
		if mid == "hoenn_wing_return":
			var returning := bool(pd.get("return_pass", false))
			var tint := edge if reflected else (Color("ffc6d5") if returning else Color("ed557a"))
			var trace: Array = _projectile_paths.get(str(pd["id"]), [])
			for j in range(1, trace.size()):
				var alpha := float(j) / float(trace.size() - 1)
				var altitude := Vector2(0, -BODY_HEIGHT * body_k)
				ci.draw_line(Vector2(trace[j - 1]) + altitude, Vector2(trace[j]) + altitude, Color(tint, 0.16 + 0.45 * alpha), 2.4 + alpha * 1.6, true)
			EffectLayer.draw_redwing_blade(ci, pos, dir, returning, tint)
			continue
		if recipe == "cinder_quill":
			EffectLayer.draw_cinder_quill(ci, pos, dir, float(pd["age"]), edge if reflected else Color("f2813a"))
			continue
		if mid == "hoenn_wake_front":
			EffectLayer.draw_deep_tide(ci, pos + Vector2(0, BODY_HEIGHT * body_k), dir, float(pd["hit_radius"]), float(pd["age"]))
			continue
		if mid == "hoenn_tide_arc":
			var returning := bool(pd.get("return_pass", false))
			var rim := Color("d2fff8") if returning else Color("9ceaff")
			var wake := Color("63ead0") if returning else Color("2c73c5")
			var arc_width := 26.0 if returning else 22.0
			var flank := dir.orthogonal()
			var crest := PackedVector2Array()
			for index in 9:
				var cross := (float(index) - 4.0) / 4.0
				crest.append(pos + flank * cross * arc_width + dir * (1.0 - cross * cross) * 11.0)
			ci.draw_polyline(crest, wake, 8.0, true)
			ci.draw_polyline(crest, rim, 2.9, true)
			ci.draw_line(pos - dir * (46.0 if returning else 27.0), pos, Color(wake, 0.62), 4.0, true)
			if returning:
				for offset in [-1.0, 1.0]:
					var bubble := pos - dir * 16.0 + flank * float(offset) * 15.0
					ci.draw_circle(bubble, 2.9, Color("e5fff6", 0.85))
			continue
		var seed_offset := float(str(pd.get("id", "")).hash() % 7) * 0.05
		if recipe == "steel_wall_feather":
			EffectLayer.draw_wall_feather(ci, pos, dir, _time + float(str(pd["id"]).hash() % 7) * 0.05)
			continue
		if recipe == "wind_wall":
			var hit: Dictionary = _wind_wall_dents.get(str(pd["id"]), {})
			var dent := clampf((float(hit.get("until", _time)) - _time) / 0.22, 0.0, 1.0)
			EffectLayer.draw_wind_wall(ci, pos + Vector2(0, BODY_HEIGHT * body_k), dir, float(pd["hit_radius"]), _time,
				edge if reflected else Color("b5e7e6"), float(hit.get("flank", 0.0)), dent)
			continue
		if recipe == "coin":
			var coin_radius := 14.5 if mid == "canon_pay_day@persian" else 7.4
			ci.draw_line(pos - dir * coin_radius * 1.55, pos, Color(edge if reflected else Color("f4c660"), 0.48), 3.0, true)
			EffectLayer.draw_coin(ci, pos, coin_radius, float(pd.get("age", 0.0)) * 22.0 + 0.2, 1.0)
			if reflected:
				ci.draw_arc(pos, coin_radius + 1.7, 0.0, TAU, 16, Color(edge, 0.81), 1.7, true)
			continue
		if recipe == "vine_coil":
			ci.draw_line(pos - dir * 25.0, pos, Color("72ad50", 0.85), 4.5, true)
			for j in 3:
				var leaf := pos - dir * (float(j) * 7.3) + dir.orthogonal() * sin(_time * 21.0 + j * 2.0) * 5.2
				EffectLayer.draw_orbit_item(ci, "leaf", leaf, dir.angle() + j * 0.59, 9.3 - j * 1.0, Color("b4ea73"))
			continue
		# Keep the projectile's silhouette readable. A universal glow and atlas orb
		# made unrelated moves look like the same coloured ball.
		ci.draw_set_transform(pos + Vector2(0, BODY_HEIGHT), 0.0, Vector2(1.0, 0.4))
		ci.draw_circle(Vector2.ZERO, 6.0 * size_k, Color(0, 0, 0, 0.18))
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		var path: Array = _projectile_paths.get(str(pd.get("id", "")), [])
		var show_path := (reflected or traced or (not low and trail != "none")) and path.size() > 1
		if show_path:
			for j in range(1, path.size()):
				var fade: float = float(j) / float(path.size() - 1)
				var opacity := (0.22 + 0.58 * fade) if traced else (0.12 + 0.36 * fade)
				ci.draw_line(path[j - 1] + Vector2(0, -BODY_HEIGHT * body_k),
					path[j] + Vector2(0, -BODY_HEIGHT * body_k), Color(edge, opacity),
					(1.5 + 3.3 * fade) * size_k, true)
		# The recorded arc replaces only the generic straight line; bubbles, leaves,
		# smoke and other move-specific particles keep their own silhouette.
		if not show_path or (not traced and trail != "line"):
			_draw_trail(ci, trail if not low and not reflected else "line", pos, dir, edge, size_k, _time + seed_offset)
		if reflected:
			var side := dir.orthogonal() * 6.0 * size_k
			var tail := pos - dir * 15.0 * size_k
			ci.draw_polyline(PackedVector2Array([tail + side, pos, tail - side]), edge, 4.0 * size_k, true)
		if recipe == "leaf" and mid == "razor_leaf@venusaur":
			EffectLayer.draw_orbit_item(ci, "leaf", pos, dir.angle() + float(pd.get("age", 0.0)) * 21.0, 11.0 * size_k, Color("b9ea63"))
			continue
		if recipe == "cannon_orb":
			var r := 13.0 * size_k
			ci.draw_line(pos - dir * (r * 2.8), pos, Color("ffbc4e", 0.62), r, true)
			ci.draw_circle(pos, r, Color("ffb32c", 0.42), true)
			ci.draw_circle(pos, r * 0.60, Color("fff49c"), true)
			ci.draw_circle(pos, r * 0.31, Color("fffddb"), true)
			for i in 4:
				var axis := Vector2.from_angle(float(i) * PI * 0.5 + _time * 17.0)
				ci.draw_polyline(PackedVector2Array([pos + axis * r * 0.56, pos + axis * r + axis.orthogonal() * 5.0, pos + axis * r * 1.42]), Color("ffe67c"), 2.0, true)
			continue
		if shape == "water_wall":
			var rise := smoothstep(0.0, 0.25, float(pd.get("age", 0.0)))
			var lift := lerpf(0.53, 1.22, rise) if not branch else lerpf(0.38, 0.81, rise)
			EffectLayer.draw_water_wall(ci, pos + Vector2(0, BODY_HEIGHT * body_k), dir, float(pd.get("hit_radius", 42.0)),
				_time, 0.84 if branch else 0.97, lift)
		elif shape == "fox_flame":
			var staged := float(pd.get("hold_seconds", 0.0)) > 0.14
			var waiting := staged and float(pd["age"]) < float(pd["hold_seconds"])
			var tint := (Color("ffc7ff") if staged else Color("ef83ff")) if not reflected else edge
			var glow := 0.21 + 0.20 * smoothstep(0.14, float(pd["hold_seconds"]), float(pd["age"])) if waiting else 0.30
			ci.draw_circle(pos, 12.0, Color(tint, glow))
			EffectLayer.ci_flame(ci, pos + Vector2(0, 6), Vector2(0.22 * sin(_time * 11.0 + seed_offset), -1).normalized(),
				17.0 if waiting else 21.0, 0.94)
		else:
			_draw_travel_shape(ci, shape, pos, dir, col.lerp(edge, 0.78), size_k, _time + seed_offset)
		if reflected or primary:
			ci.draw_circle(pos, 2.5 * size_k, col.lightened(0.4))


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


# pos is the centre of the projectile, dir its flight direction, both in display space.
func _draw_travel_shape(ci: CanvasItem, shape: String, pos: Vector2, dir: Vector2, col: Color, k: float, t: float) -> void:
	var n := Vector2(-dir.y, dir.x)
	var s := 9.0 * k
	match shape:
		"pollen":
			for i in 5:
				var dust := pos - dir * float(i) * s * 0.50 + n * sin(t * 14.0 + i * 2.1) * s * 0.52
				ci.draw_circle(dust, (3.0 - 0.31 * i) * k, Color("eaf6a4", 0.92 - 0.12 * i), true)
		"frost_blade":
			var blade := PackedVector2Array([pos - n * s * 1.35, pos + dir * s * 0.92, pos + n * s * 1.35, pos + dir * s * 0.26])
			ci.draw_colored_polygon(blade, Color("66bbdf", 0.85))
			ci.draw_polyline(PackedVector2Array([blade[0], blade[1], blade[2]]), Color("e2faff", 0.95), 2.4 * k, true)

		"ribbon":
			var ribbon := PackedVector2Array()
			for i in 9:
				var progress := float(i) / 8.0
				ribbon.append(pos - dir * progress * s * 4.2 + n * sin(progress * TAU - t * 14.0) * progress * s * 0.67)
			ci.draw_polyline(ribbon, Color(col, 0.68), 5.2 * k, true)
			ci.draw_polyline(ribbon, Color("ddfbff", 0.87), 1.9 * k, true)
			ci.draw_circle(pos, 3.5 * k, Color("e8ffff"), true)
		"feather":
			var feather := PackedVector2Array([pos + dir * s * 1.8, pos + n * s * 0.46,
				pos - dir * s * 1.33 + n * s * 0.42, pos - dir * s * 1.49, pos - n * s * 0.31])
			ci.draw_colored_polygon(feather, col.lightened(0.38))
			ci.draw_line(pos - dir * s * 1.05, pos + dir * s * 1.8, Color("f1fbff"), 1.7 * k, true)
		"bolt":
			var pts := PackedVector2Array()
			for j in 6:
				var q := float(j) / 5.0
				var jit := (5.0 if j % 2 == 0 else -5.0) * k * (1.0 if int(t * 24.0) % 2 == 0 else -1.0)
				pts.append(pos + dir * (s * 1.6 - q * s * 3.2) + n * (0.0 if j == 0 or j == 5 else jit))
			ci.draw_polyline(pts, Color(col.lightened(0.4), 1.0), 4.0 * k)
			ci.draw_polyline(pts, Color.WHITE, 1.5 * k)
		"ring":
			var rr := s * (0.9 + 0.25 * sin(t * 18.0))
			ci.draw_arc(pos, rr, 0.0, TAU, 20, col.lightened(0.3), 3.5 * k, true)
			ci.draw_arc(pos, rr * 0.55, 0.0, TAU, 16, Color(1, 1, 1, 0.8), 2.0 * k, true)
		"star":
			EffectLayer._draw_starburst_static(ci, pos, s * 1.2, 5, col.lightened(0.3), 0.45)
			ci.draw_circle(pos, s * 0.3, Color.WHITE)
		"needle":
			ci.draw_line(pos - dir * s * 1.4, pos + dir * s * 1.4, col.lightened(0.3), 3.0 * k)
			ci.draw_line(pos + dir * s * 0.6, pos + dir * s * 1.4, Color.WHITE, 2.0 * k)
		"rock", "clod":
			var rot := t * 9.0
			var poly := PackedVector2Array()
			for j in 5:
				var a := rot + TAU * float(j) / 5.0
				poly.append(pos + Vector2(cos(a), sin(a)) * s * (0.8 + 0.25 * float(j % 2)))
			ci.draw_colored_polygon(poly, col.darkened(0.15) if shape == "rock" else Color("8a6a45"))
			poly.append(poly[0])
			ci.draw_polyline(poly, col.lightened(0.3), 1.5 * k)
		"wisp":
			ci.draw_circle(pos, s * 0.9, Color(col.darkened(0.4), 0.9))
			var sp := t * 8.0
			ci.draw_arc(pos, s * 1.2, sp, sp + PI * 1.2, 12, col.lightened(0.3), 2.5 * k, true)
			ci.draw_circle(pos + n * s * 0.3, s * 0.25, Color.WHITE)
		"crescent":
			var base := dir.angle()
			ci.draw_arc(pos, s * 1.2, base - 1.2, base + 1.2, 12, col.lightened(0.35), 4.0 * k, true)
			ci.draw_arc(pos - dir * s * 0.3, s * 1.0, base - 1.0, base + 1.0, 10, Color(1, 1, 1, 0.7), 1.5 * k, true)
		"shard":
			ci.draw_colored_polygon(PackedVector2Array([pos + dir * s * 1.5, pos + n * s * 0.5, pos - dir * s * 0.9, pos - n * s * 0.5]), col.lightened(0.3))
			ci.draw_line(pos - dir * s * 0.6, pos + dir * s * 1.2, Color.WHITE, 1.5 * k)
		"fist":
			ci.draw_rect(Rect2(pos - Vector2(s, s) * 0.7, Vector2(s, s) * 1.4), col)
			ci.draw_rect(Rect2(pos - Vector2(s, s) * 0.7, Vector2(s, s) * 1.4), Color.WHITE, false, 1.5 * k)
		"blob":
			ci.draw_circle(pos, s * 0.95, col.darkened(0.1))
			ci.draw_circle(pos + Vector2(-s * 0.3, -s * 0.3), s * 0.3, Color(1, 1, 1, 0.7))
		"flame":
			var flick := 1.0 + 0.15 * sin(t * 30.0)
			ci.draw_colored_polygon(PackedVector2Array([pos + dir * s * 1.1, pos + n * s * 0.75, pos - dir * s * 1.6 * flick, pos - n * s * 0.75]), col)
			ci.draw_circle(pos + dir * s * 0.2, s * 0.45, Color(1, 0.95, 0.7))
		"droplet":
			ci.draw_circle(pos, s * 0.8, col.lightened(0.15))
			ci.draw_colored_polygon(PackedVector2Array([pos - dir * s * 1.6, pos + n * s * 0.7, pos - n * s * 0.7]), col.lightened(0.15))
			ci.draw_circle(pos + dir * s * 0.2 - n * s * 0.25, s * 0.22, Color.WHITE)
		"leaf":
			var spin := t * 14.0
			var d2 := Vector2(cos(spin), sin(spin))
			EffectLayer.draw_orbit_item(ci, "leaf", pos, spin, s * 1.1, col)
			ci.draw_line(pos - d2 * s, pos + d2 * s, col.darkened(0.3), 1.0)
		_:
			ci.draw_circle(pos, 7.0 * k, col)
			ci.draw_circle(pos, 3.0 * k, Color.WHITE)


func _draw_trail(ci: CanvasItem, trail: String, pos: Vector2, dir: Vector2, col: Color, k: float, t: float) -> void:
	var back := -dir
	var n := Vector2(-dir.y, dir.x)
	match trail:
		"none":
			return
		"sparks":
			for j in 3:
				var q := pos + back * (10.0 + 9.0 * float(j)) * k
				var jit := n * (5.0 if (j + int(t * 20.0)) % 2 == 0 else -5.0) * k
				ci.draw_line(q, q + back * 7.0 * k + jit, Color(col.lightened(0.5), 0.8 - 0.2 * float(j)), 2.0)
		"smoke", "dust":
			for j in 3:
				var q2 := pos + back * (12.0 + 10.0 * float(j)) * k + n * sin(t * 8.0 + float(j)) * 3.0
				var gc := Color(0.4, 0.4, 0.4, 0.35 - 0.1 * float(j)) if trail == "smoke" else Color(0.75, 0.62, 0.45, 0.4 - 0.1 * float(j))
				ci.draw_circle(q2, (5.0 + 2.0 * float(j)) * k, gc)
		"bubbles":
			for j in 3:
				var q3 := pos + back * (12.0 + 9.0 * float(j)) * k + n * sin(t * 6.0 + float(j) * 2.0) * 4.0
				ci.draw_arc(q3, (2.5 + float(j)) * k, 0.0, TAU, 10, Color(col.lightened(0.4), 0.7 - 0.15 * float(j)), 1.5, true)
		"leaves":
			for j in 2:
				var q4 := pos + back * (14.0 + 12.0 * float(j)) * k
				EffectLayer.draw_orbit_item(ci, "leaf", q4, t * 10.0 + float(j), 4.0 * k, Color(col, 0.6 - 0.2 * float(j)))
		"ghost":
			for j in 3:
				ci.draw_circle(pos + back * (10.0 + 9.0 * float(j)) * k, (8.0 - 2.0 * float(j)) * k, Color(col, 0.25 - 0.06 * float(j)))
		"sparkle":
			for j in 3:
				var q5 := pos + back * (12.0 + 10.0 * float(j)) * k + n * (4.0 if j % 2 == 0 else -4.0) * k
				EffectLayer._draw_starburst_static(ci, q5, 3.5 * k, 4, Color(1, 1, 1, 0.8 - 0.2 * float(j)), 0.4)
		"wind":
			for j in 2:
				var q6 := pos + back * (10.0 + 12.0 * float(j)) * k
				ci.draw_arc(q6, 6.0 * k, dir.angle() + PI * 0.6, dir.angle() + PI * 1.4, 8, Color(col.lightened(0.4), 0.6 - 0.2 * float(j)), 2.0, true)
		"spiral":
			var sp := t * 12.0
			for j in 4:
				var q7 := pos + back * (8.0 + 7.0 * float(j)) * k + n * sin(sp + float(j)) * 6.0 * k
				ci.draw_circle(q7, 2.5 * k, Color(col.lightened(0.3), 0.7 - 0.15 * float(j)))
		_:
			ci.draw_line(pos, pos + back * 26.0 * k, Color(col, 0.35), 8.0 * k)
			ci.draw_line(pos, pos + back * 14.0 * k, Color(col.lightened(0.4), 0.6), 4.0 * k)


func _disp_to_screen(p: Vector2) -> Vector2:
	return view_origin + p * view_scale


# Labels and floating text. Labels are collected first and then placed by priority: original spot, shifted up or down,
# then a short version. Optional ones (2v2 name tags, barrel countdowns) are dropped when nothing fits.
func _draw_overlay() -> void:
	_update_phys()
	var font: Font = Loc.font()
	var k := view_scale / 1.5    # text scales with the arena; 720 px wide is about 1.5
	var team_mode := TeamView.is_team_mode(sim)
	var specs: Array = []
	if not _aim.is_empty():
		var aim_spec := _aim_label_spec(k)
		if not aim_spec.is_empty():
			specs.append(aim_spec)
	if not quiet_combat_text:
		# Above the caster: move name and countdown.
		for id in _tele:
			var e: Dictionary = _tele[id]
			if bool(e["gone"]):
				continue
			var d: Dictionary = e["data"]
			if d.has("pattern"):
				continue
			var v = _views.get(str(d.get("unit_id", "")))
			if v == null or not v.visible:
				continue
			var rel := _rel(str(d.get("side", "")))
			var tl: float = maxf(0.0, float(e["time_left"]))
			var bg := Color(0.55, 0.05, 0.05, 0.9)
			var fg := Color("ffe14d")
			if rel == "self":
				bg = Color(0.03, 0.2, 0.3, 0.9)
				fg = Color("e8fbff")
			elif rel == "mate":
				bg = Color(0.22, 0.1, 0.38, 0.9)
				fg = TeamView.MATE_TELEGRAPH_EDGE
			specs.append({"kind": "telegraph", "prio": 1 if rel == "enemy" else 2, "anchor": _disp_to_screen(_head_pos(v)),
				"text": "%s %.1f" % [_move_name(str(d.get("move_id", ""))), tl], "short": "%.1f" % tl,
				"px": maxi(_min_px(), roundi(26.0 * k)), "bg": bg, "fg": fg, "blink": rel == "enemy", "dirs": [0, -1, -2, 1]})
	# Countdown to an automatic ultimate. In 2v2 the other players' countdowns show seconds only.
	for side in TeamView.sides(sim):
		var uid := _active_id(str(side))
		var left := get_auto_countdown(uid)
		if left < 0.0:
			continue
		var v2 = _views.get(uid)
		if v2 == null or not v2.visible:
			continue
		var rel2 := _rel(str(side))
		var enemy2 := rel2 == "enemy"
		var txt: String
		if left > 0.0:
			txt = BattleText.t("battle.fx.auto_countdown", {"seconds": "%.1f" % left})
		else:
			txt = BattleText.t("battle.fx.auto_ready")
		var short := ("%.1f" % left) if left > 0.0 else BattleText.t("battle.fx.auto_short")
		var col2: Color = ENEMY_TELEGRAPH_EDGE if enemy2 else (TeamView.MATE_TELEGRAPH_EDGE if rel2 == "mate" else GOLD)
		var bg2 := Color(0.45, 0.08, 0.05, 0.9) if enemy2 else (Color(0.22, 0.1, 0.38, 0.9) if rel2 == "mate" else Color(0.25, 0.18, 0.02, 0.9))
		specs.append({"kind": "auto", "prio": 3 if rel2 == "self" else 4, "anchor": _disp_to_screen(_head_pos(v2)),
			"text": short if (quiet_combat_text or (team_mode and rel2 != "self")) else txt, "short": short,
			"px": maxi(_min_px(), roundi(22.0 * k)), "bg": bg2, "fg": col2, "blink": left <= 1.0, "dirs": [0, -1, -2, 1],
			"ring": clampf(left / maxf(0.1, _auto_window), 0.0, 1.0), "ring_r": 15.0 * k + 4.0, "ring_k": k})
	# Barrel countdown.
	for id in _barrels:
		var b: Dictionary = _barrels[id]
		if str(b["state"]) != "warning":
			continue
		var bt := "%.1f" % maxf(0.0, float(b["time_left"]))
		specs.append({"kind": "barrel", "prio": 5, "anchor": _disp_to_screen(to_display(b["pos"]) + Vector2(0, -112.0)), "text": bt, "short": "",
			"px": maxi(_min_px(), roundi(22.0 * k)), "bg": Color(0.3, 0.22, 0.02, 0.9), "fg": BARREL_WARN, "blink": true, "dirs": [0, -1, 1], "optional": true})
	# 2v2 player tags under active units.
	if team_mode:
		for side in TeamView.sides(sim):
			var v3 = _views.get(_active_id(str(side)))
			if v3 == null or not v3.visible or not v3.is_drawable() or v3.faint_time >= 0.0:
				continue
			var rel3 := _rel(str(side))
			var rc := TeamView.relation_color(rel3)
			specs.append({"kind": "tag", "prio": 6, "anchor": _disp_to_screen(v3.position + Vector2(0, 22.0)),
				"text": BattleText.resolve(TeamView.tag_ref(sim, viewer_side, str(side))), "short": "",
				"px": maxi(_min_px(), roundi(20.0 * k)), "bg": Color(rc.darkened(0.6), 0.85), "fg": rc.lightened(0.35), "blink": false,
				"dirs": [0, 1, -1], "optional": true, "side": str(side)})
	_draw_status_rows(font, k)
	_labels = _layout_labels(font, specs)
	for lab in _labels:
		_draw_label(font, lab)
	for tx in _texts:
		var t: float = float(tx["t"])
		var life: float = float(tx["life"])
		var p := t / life
		var pop := 1.0 + 0.45 * maxf(0.0, 1.0 - t / 0.12)
		var size_px: int = maxi(_min_px(), roundi(float(tx["size"]) * k * pop))
		var rise := TEXT_RISE * k * (1.0 - (1.0 - p) * (1.0 - p))
		var a := 1.0 if p < 0.6 else 1.0 - (p - 0.6) / 0.4
		if quiet_combat_text:
			a *= 0.78
		var raw: String = _text_of(tx)
		var text := BattleText.shown(font, raw)
		var sp2 := _disp_to_screen(tx["pos"]) - Vector2(0, rise)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		if team_mode:
			sp2 = _float_avoid(sp2, w, float(size_px))
		var icon: String = str(tx.get("icon", ""))
		var icon_w := float(size_px) * 1.1 if icon != "" else 0.0
		# Stay inside the arena so text at the top does not cover the HUD.
		var half_w := (w + icon_w) * 0.5
		if field_rect.size.x > half_w * 2.0:
			sp2.x = clampf(sp2.x, field_rect.position.x + half_w, field_rect.end.x - half_w)
		sp2.y = clampf(sp2.y, field_rect.position.y + float(size_px) * 1.2 + 4.0, field_rect.end.y - 2.0)
		var at2 := Vector2(sp2.x - (w + icon_w) * 0.5 + icon_w, sp2.y)
		var col: Color = tx["color"]
		if icon != "":
			_draw_reward_icon(Vector2(at2.x - icon_w * 0.55, sp2.y - float(size_px) * 0.35), float(size_px) * 0.45, icon, a)
		_note_text(size_px)
		BattleText.draw_text(_overlay, font, at2, text, size_px, Color(col, a), text != raw, maxi(4, size_px / 5), Color(0.05, 0.07, 0.1, a))
	_draw_ko_banner(font, k)
	_draw_story(font, k)
	_gym.overlay(_overlay, font, k)


# One row per unit on the field: category icon, stacks above 1, whole seconds left. Laid out in screen pixels
# with a minimum text size; beyond STATUS_ROW_MAX the last cell shows +n.
func _draw_status_rows(font: Font, k: float) -> void:
	_status_rows = []
	var px: int = maxi(_min_px(), roundi(17.0 * k))
	var r: float = maxf(float(px) * 0.5, 7.5 * view_scale)
	var gap: float = 4.0 * maxf(1.0, k)
	var placed_rows: Array[Rect2] = []
	for uid in _views:
		var v = _views[uid]
		if not v.visible or not v.is_drawable() or v.faint_time >= 0.0 or v.statuses.is_empty():
			continue
		var a: float = v.current_alpha()
		if a <= 0.05:
			continue
		var entries: Array = VfxLibrary.status_entries(v.statuses, _status_defs)
		var n: int = entries.size()
		var shown: int = n if n <= STATUS_ROW_MAX else STATUS_ROW_MAX - 1
		var items: Array = []
		var total := 0.0
		for i in shown:
			var e: Dictionary = entries[i]
			var secs: int = ceili(maxf(0.0, float(e["time_left"])))
			var txt := str(secs)
			var st: int = int(e["stacks"])
			if st > 1:
				txt = "×%d %s" % [st, txt]
			var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			var w := r * 2.0 + 2.0 + tw
			items.append({"e": e, "txt": txt, "w": w, "secs": secs})
			total += w + gap
		var more := n - shown
		var more_txt := "+%d" % more if more > 0 else ""
		if more > 0:
			total += font.get_string_size(more_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + gap
		total -= gap
		var anchor := _disp_to_screen(v.status_row_anchor())
		var x := clampf(anchor.x - total * 0.5, field_rect.position.x + 2.0, maxf(field_rect.position.x + 2.0, field_rect.end.x - total - 2.0))
		var cy := clampf(anchor.y, field_rect.position.y + r + 2.0, field_rect.end.y - r - 2.0)
		# Move up a row when neighbouring units' rows overlap.
		for _try in 3:
			var probe := Rect2(x - 1.0, cy - r - 1.0, total + 3.0, r * 2.0 + 2.0)
			var hit := false
			for placed in placed_rows:
				if probe.intersects(placed):
					hit = true
					break
			if not hit:
				break
			cy -= r * 2.0 + 4.0
		placed_rows.append(Rect2(x - 1.0, cy - r - 1.0, total + 3.0, r * 2.0 + 2.0))
		var row_items: Array = []
		for it in items:
			var e2: Dictionary = it["e"]
			var ic := Vector2(x + r, cy)
			var cat: String = str(e2["category"])
			# A dark plate keeps numbers readable on any terrain. Partner rows get an outline in the partner colour.
			var plate := Rect2(x - 1.0, cy - r - 1.0, float(it["w"]) + 3.0, r * 2.0 + 2.0)
			_overlay.draw_rect(plate, Color(0.04, 0.07, 0.09, 0.7 * a))
			if v.is_partner:
				_overlay.draw_rect(plate, Color(_partner_color(v.side), 0.9 * a), false, maxf(1.0, 1.5 * k))
			UnitView.draw_status_icon(_overlay, ic, cat, r * 0.85, a, float(e2["time_left"]))
			var tcol: Color = UnitView.CATEGORY_COLORS.get(cat, Color.WHITE).lightened(0.35)
			_note_text(px)
			BattleText.draw_text(_overlay, font, Vector2(x + r * 2.0 + 2.0, cy + float(px) * 0.36), str(it["txt"]), px, Color(tcol, a), false, maxi(2, px / 6), Color(0.02, 0.03, 0.05, a))
			row_items.append({"id": str(e2["id"]), "category": cat, "stacks": int(e2["stacks"]), "seconds": int(it["secs"]),
				"rect": Rect2(x, cy - r, float(it["w"]), r * 2.0), "text": str(it["txt"])})
			x += float(it["w"]) + gap
		if more_txt != "":
			_note_text(px)
			BattleText.draw_text(_overlay, font, Vector2(x, cy + float(px) * 0.36), more_txt, px, Color(MUTED_TEXT, a), false, maxi(2, px / 6), Color(0.02, 0.03, 0.05, a))
		_status_rows.append({"unit_id": str(uid), "items": row_items, "more": more, "partner": bool(v.is_partner)})


# In crowded 2v2 fights text avoids placed labels by moving up, at most three times.
func _float_avoid(base: Vector2, w: float, px: float) -> Vector2:
	var p := base
	for _i in 3:
		var r := Rect2(p.x - w * 0.5, p.y - px, w, px * 1.2)
		var hit: Rect2 = Rect2()
		for lab in _labels:
			if r.intersects(lab["rect"]):
				hit = lab["rect"]
				break
		if hit.size == Vector2.ZERO:
			return p
		p.y = hit.position.y - LABEL_GAP - 2.0
	return p


# Labels drawn in the last frame: [{kind, prio, rect (screen), text}]
func get_overlay_labels() -> Array:
	var out: Array = []
	for lab in _labels:
		out.append({"kind": lab["kind"], "prio": lab["prio"], "rect": lab["rect"], "text": lab["text"], "side": str(lab.get("side", ""))})
	return out


# Screen rectangle including the countdown ring, kept inside the arena.
func _label_rect(font: Font, spec: Dictionary, text: String, offset_steps: int) -> Rect2:
	var px: int = int(spec["px"])
	var shown_text := BattleText.shown(font, text)
	var w := font.get_string_size(shown_text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var h := float(px) * 1.45
	var extra_top := 0.0
	if spec.has("ring"):
		extra_top = float(spec["ring_r"]) * 2.0 + 14.0 * float(spec["ring_k"]) + 2.0
	var full_h := h + extra_top
	var c: Vector2 = spec["anchor"]
	c.y += float(offset_steps) * (full_h + LABEL_GAP)
	var half := w * 0.5 + h * 0.4
	if field_rect.size.x > half * 2.0:
		c.x = clampf(c.x, field_rect.position.x + half, field_rect.end.x - half)
	var top := c.y - h * 0.5 - extra_top
	if field_rect.size.y > full_h * 2.0:
		top = clampf(top, field_rect.position.y + 2.0, field_rect.end.y - full_h - 2.0)
	return Rect2(c.x - half, top, half * 2.0, full_h)


func _layout_labels(font: Font, specs: Array) -> Array:
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["prio"]) < int(b["prio"]))
	var placed: Array = []
	for item in specs:
		var spec: Dictionary = item
		var variants: Array[String] = [str(spec["text"])]
		var short: String = str(spec.get("short", ""))
		if short != "" and short != str(spec["text"]):
			variants.append(short)
		var done := false
		for text in variants:
			for d in spec["dirs"]:
				var r := _label_rect(font, spec, text, int(d))
				if not _label_hits(r, placed):
					var lab := spec.duplicate()
					lab["text"] = text
					lab["rect"] = r
					placed.append(lab)
					done = true
					break
			if done:
				break
		if not done and not bool(spec.get("optional", false)):
			# Required label: use the short version at the last candidate spot, even if it overlaps.
			var text2: String = variants[variants.size() - 1]
			var dirs: Array = spec["dirs"]
			var lab2 := spec.duplicate()
			lab2["text"] = text2
			lab2["rect"] = _label_rect(font, spec, text2, int(dirs[dirs.size() - 1]))
			placed.append(lab2)
	return placed


func _label_hits(r: Rect2, placed: Array) -> bool:
	for lab in placed:
		if r.grow(LABEL_GAP * 0.5).intersects((lab["rect"] as Rect2).grow(LABEL_GAP * 0.5)):
			return true
	return false


func _draw_label(font: Font, lab: Dictionary) -> void:
	var r: Rect2 = lab["rect"]
	var px: int = int(lab["px"])
	var h := float(px) * 1.45
	var pill := Rect2(r.position.x, r.end.y - h, r.size.x, h)
	if lab.has("ring"):
		var k: float = float(lab["ring_k"])
		var rr: float = float(lab["ring_r"])
		var ring_c := Vector2(pill.get_center().x, pill.position.y - rr - 14.0 * k + h * 0.5 - 2.0)
		ring_c.y = maxf(ring_c.y, r.position.y + rr + 2.0)
		_overlay.draw_circle(ring_c, rr + 2.0, Color(0.05, 0.07, 0.1, 0.85))
		_overlay.draw_arc(ring_c, rr, -PI * 0.5, -PI * 0.5 + TAU * float(lab["ring"]), 28, lab["fg"], maxf(2.0, 4.0 * k), false)
	_draw_pill_rect(font, pill, str(lab["text"]), px, lab["bg"], lab["fg"], bool(lab["blink"]))


func _draw_pill_rect(font: Font, r: Rect2, text: String, size_px: int, bg: Color, fg: Color, blink_edge: bool) -> void:
	var shown_text := BattleText.shown(font, text)
	var w := font.get_string_size(shown_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	_overlay.draw_rect(r, bg)
	var edge := fg if (not blink_edge or int(_time * 8.0) % 2 == 0) else Color(fg, 0.3)
	_overlay.draw_rect(r, edge, false, maxf(1.5, float(size_px) * 0.1))
	_note_text(size_px)
	BattleText.draw_text(_overlay, font, Vector2(r.get_center().x - w * 0.5, r.get_center().y + float(size_px) * 0.36), shown_text, size_px, fg, shown_text != text)


# draw = a card with a plus sign, ball = a capture ball.
func _draw_reward_icon(c: Vector2, r: float, icon: String, a: float) -> void:
	if icon == "ball":
		_overlay.draw_circle(c, r, Color(1, 1, 1, a))
		var top := PackedVector2Array()
		for k in 13:
			var ang := PI + PI * float(k) / 12.0
			top.append(c + Vector2(cos(ang), sin(ang)) * r)
		_overlay.draw_colored_polygon(top, Color("e8463c", a))
		_overlay.draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0.08, 0.08, 0.1, a), maxf(1.0, r * 0.2))
		_overlay.draw_circle(c, r * 0.3, Color(0.08, 0.08, 0.1, a))
		_overlay.draw_circle(c, r * 0.16, Color(1, 1, 1, a))
	else:
		var rect := Rect2(c - Vector2(r * 0.75, r), Vector2(r * 1.5, r * 2.0))
		_overlay.draw_rect(rect, Color("8fd3ff", a))
		_overlay.draw_rect(rect, Color(0.05, 0.07, 0.1, a), false, maxf(1.0, r * 0.15))
		_overlay.draw_line(c - Vector2(r * 0.4, 0), c + Vector2(r * 0.4, 0), Color(0.05, 0.07, 0.1, a), maxf(1.0, r * 0.22))
		_overlay.draw_line(c - Vector2(0, r * 0.4), c + Vector2(0, r * 0.4), Color(0.05, 0.07, 0.1, a), maxf(1.0, r * 0.22))


# Aim label per card kind, with the reason appended when the target is not legal.
func _aim_label_spec(k: float) -> Dictionary:
	var kind: String = str(_aim.get("kind", ""))
	var valid := bool(_aim.get("valid", true))
	var text := ""
	var at := Vector2.ZERO
	match kind:
		"swap":
			text = BattleText.t("battle.fx.aim_swap", {"name": _unit_ref(str(_aim.get("unit_id", "")))})
			var v = _views.get(_active_id(viewer_side))
			if v == null:
				return {}
			at = _disp_to_screen(_head_pos(v))
		"shield":
			var v2 = _views.get(str(_aim.get("unit_id", "")))
			if v2 == null:
				v2 = _views.get(_active_id(viewer_side))
			if v2 == null:
				return {}
			text = BattleText.t("battle.fx.aim_shield", {"card": BattleText.card_ref("shield", _cfg), "name": _unit_ref(str(v2.unit_id))})
			at = _disp_to_screen(_head_pos(v2))
		"partner":
			text = BattleText.t("battle.fx.aim_partner", {"name": _unit_ref(str(_aim.get("unit_id", "")))})
			at = _disp_to_screen(to_display(partner_spawn_world(viewer_side)) + Vector2(0, -84.0))
		"evolve":
			var ve = _views.get(_active_id(viewer_side))
			if ve == null:
				return {}
			var u = _unit(_active_id(viewer_side))
			text = BattleText.t("battle.fx.aim_evolve", {"from": _unit_ref(_active_id(viewer_side)), "to": BattleText.next_form_ref(u, _cfg)})
			at = _disp_to_screen(_head_pos(ve))
		"blocked":
			var vb = _views.get(str(_aim.get("unit_id", "")))
			if vb == null:
				return {}
			return {"kind": "aim", "prio": 0, "anchor": _disp_to_screen(_head_pos(vb)), "text": str(_aim.get("reason_text", "")),
				"short": "", "px": maxi(_min_px(), roundi(26.0 * k)), "bg": Color(0.5, 0.05, 0.05, 0.9), "fg": Color.WHITE, "blink": false, "dirs": [0, -1, 1, -2]}
		"signature":
			if _aim_shape.is_empty() or not (_aim.get("point") is Vector2):
				return {}
			text = BattleText.t("battle.fx.aim_signature", {"name": _unit_ref(str(_aim_shape.get("unit_id", ""))), "move": _move_ref(str(_aim_shape.get("move_id", "")))})
			at = _disp_to_screen(to_display(_aim["point"]) + Vector2(0, -56.0))
	if text == "":
		return {}
	if (kind == "swap" or kind == "partner") and str(_aim.get("unit_id", "")) == "":
		# No candidate on the bench: say so instead of showing a placeholder name.
		text = BattleText.t("battle.chip.none_swap" if kind == "swap" else "battle.chip.none_partner")
		at = _disp_to_screen(to_display(partner_spawn_world(viewer_side)) + Vector2(0, -84.0)) if kind == "partner" else at
		return {"kind": "aim", "prio": 0, "anchor": at, "text": text, "short": "", "px": maxi(_min_px(), roundi(26.0 * k)),
			"bg": Color(0.5, 0.05, 0.05, 0.9), "fg": Color.WHITE, "blink": false, "dirs": [0, -1, 1, -2]}
	if not valid:
		var reason: String = str(_aim.get("reason_text", ""))
		text = BattleText.t("battle.fx.aim_invalid", {"text": text, "reason": reason if reason != "" else BattleText.t("battle.fx.no_target")})
	var bg := Color(0.5, 0.05, 0.05, 0.9) if not valid else Color(0.08, 0.1, 0.14, 0.88)
	var fg := Color.WHITE if not valid else AIM_COLOR
	return {"kind": "aim", "prio": 0, "anchor": at, "text": text, "short": "", "px": maxi(_min_px(), roundi(26.0 * k)),
		"bg": bg, "fg": fg, "blink": false, "dirs": [0, -1, 1, -2]}


func _note_text(px: int) -> void:
	_min_text_px = mini(_min_text_px, roundi(float(px) * _phys))


# The minimum is in physical pixels, after canvas stretching and parent scaling.
func _min_px() -> int:
	return ceili(float(MIN_TEXT_PX) / _phys - 0.001)


func _update_phys() -> void:
	if not is_inside_tree():
		_phys = 1.0
		return
	var xf: Transform2D = get_viewport().get_final_transform() * _overlay.get_global_transform_with_canvas()
	_phys = maxf(0.05, xf.get_scale().x)


func _draw_flash() -> void:
	if (_camera_charge_left > 0.0 or _camera_impact_left > 0.0) and not is_low_effects():
		var ar := get_arena_screen_rect()
		var bar_height := maxf(5.0, 9.0 * view_scale)
		var strength := 0.42 if _camera_charge_left > 0.0 else 0.55 * minf(_camera_impact_left / 0.12, 1.0)
		_flash_node.draw_rect(Rect2(ar.position, Vector2(ar.size.x, bar_height)), Color(0.025, 0.035, 0.07, strength))
		_flash_node.draw_rect(Rect2(Vector2(ar.position.x, ar.end.y - bar_height), Vector2(ar.size.x, bar_height)), Color(0.025, 0.035, 0.07, strength))
	# The arena border pulses red during an enemy ultimate warning.
	if has_enemy_telegraph():
		var pulse := 0.5 + 0.5 * sin(_time * 14.0)
		var ar := get_arena_screen_rect()
		var wpx := maxf(3.0, 6.0 * view_scale / 1.5)
		_flash_node.draw_rect(ar.grow(-wpx * 0.5), Color(ENEMY_TELEGRAPH, 0.35 + 0.5 * pulse), false, wpx)
	if str(_end_beat.get("outcome", "")) == "defeat":
		var dk := clampf(float(_end_beat["t"]) / 0.8, 0.0, 1.0)
		_flash_node.draw_rect(field_rect, Color(END_DIM, END_DIM.a * dk * (2.0 - dk)))
	if _flash_t <= 0.0:
		return
	var a := get_flash_alpha()
	_flash_node.draw_rect(field_rect, Color(_flash_color, a))


func has_enemy_telegraph() -> bool:
	for id in _tele:
		if bool((_tele[id] as Dictionary)["gone"]):
			continue
		var d: Dictionary = (_tele[id] as Dictionary)["data"]
		if _is_enemy(str(d.get("side", ""))):
			return true
	return false
