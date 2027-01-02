extends "res://scripts/view/arena_stage.gd"

# Battlefield view: reads the battle state every frame to draw terrain, units, barrels, projectiles and warnings,
# and turns battle events into one-shot feedback. It never changes the simulation.
#
# This file is the public entry point. It owns the node tree, the frame order, the unit views and the event dispatch.
# arena_stage.gd holds the shared state, coordinates and helpers; each helper module below reacts to one group of events or
# draws one kind of thing.
#
# Node order, back to front (created before setup)
#   World          display-to-screen transform, camera and shake
#     Terrain, GroundFx, GroundAssets
#     Units        warnings, aim preview, shadows, barrels, sprites, shields, statuses, projectiles, HP bars
#     Effects      vector effects
#     PixelEffects nearest-filtered sprite effects
#   Overlay        screen-space text: damage numbers, move names, countdowns, aim labels
#   Flash          brief flash limited to the arena rectangle

const TerrainRenderer := preload("res://scripts/view/terrain_renderer.gd")
const GroundFx := preload("res://scripts/view/ground_fx.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const BodyShapes := preload("res://scripts/view/body_shapes.gd")
const EnergyShapes := preload("res://scripts/view/energy_shapes.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const IdentityFx := preload("res://scripts/view/identity_fx.gd")
const GymView := preload("res://scripts/view/gym_view.gd")
const UltimatePatterns := preload("res://scripts/battle/ultimate_patterns.gd")
const UnitTransitions := preload("res://scripts/view/unit_transitions.gd")
const AttackLaunchFx := preload("res://scripts/view/attack_launch_fx.gd")
const RecoveryFx := preload("res://scripts/view/recovery_fx.gd")
const ArenaBarrels := preload("res://scripts/view/arena_barrels.gd")
const ArenaPartnerFx := preload("res://scripts/view/arena_partner_fx.gd")
const ComebackFx := preload("res://scripts/view/comeback_fx.gd")
const TimedCards := preload("res://scripts/view/timed_cards.gd")
const ArenaEnding := preload("res://scripts/view/arena_ending.gd")
const UltimateFx := preload("res://scripts/view/ultimate_fx.gd")
const UltimateEvents := preload("res://scripts/view/ultimate_events.gd")
const TelegraphPainter := preload("res://scripts/view/telegraph_painter.gd")
const UltimatePainter := preload("res://scripts/view/ultimate_painter.gd")
const StatusFx := preload("res://scripts/view/status_fx.gd")
const CombatImpacts := preload("res://scripts/view/combat_impacts.gd")
const ProjectilePainter := preload("res://scripts/view/projectile_painter.gd")
const ArenaOverlay := preload("res://scripts/view/arena_overlay.gd")

const UnitSilhouette := preload("res://scripts/view/unit_silhouette.gdshader")

const MARGIN_COLOR := Color("0d151c")
const ALLY_COLOR := TeamView.SELF          # the viewer
const ENEMY_COLOR := TeamView.ENEMY        # enemy team
# Circle drawn under the caster when the terrain changes (layered atlas).
const TERRAIN_CIRCLES := {
	"grass": "circle_toxic", "water": "circle_ice", "electric": "circle_holy",
	"ice": "circle_ice", "lava": "circle_fire", "sand": "circle_holy",
}
const GHOST_LIFE := 0.4
const SPEED_TRAIL_LIFE := 0.20
const SPEED_TRAIL_MIN := 175.0
const SPEED_TRAIL_DISPLAY_MIN := 75.0
const SPEED_TRAIL_SAMPLE := 0.055
const SPEED_TRAIL_MAX := 18
const FLASH_ALPHA := 0.5
const CROWDED_DENSITY := 0.4        # 2v2 or five or more units on screen: low-effect outlines and fewer simultaneous effects
const SLOWMO_SCALE := 0.25          # starting time scale, easing back to 1
const END_DIM := Color(0.04, 0.06, 0.09, 0.38)   # the arena fades to this colour after a defeat

var _transitions: UnitTransitions
var _launches: AttackLaunchFx
var _recovery: RecoveryFx
var _barrel_view: ArenaBarrels
var _partner_fx: ArenaPartnerFx
var _ending: ArenaEnding
var _ult_fx: UltimateFx
var _ult_events: UltimateEvents
var _telegraphs: TelegraphPainter
var _ult_painter: UltimatePainter
var _status_fx: StatusFx
var _impacts: CombatImpacts
var _projectiles: ProjectilePainter
var _labels_view: ArenaOverlay

var tile_size := 32.0
var _effect_prewarm_queue: Array[String] = []
var _effect_prewarm_seen: Dictionary = {}
var _sprite_prewarm_queue: Array = []
var _sprite_trim_at := 0.0
var _world: Node2D
var _terrain: Node2D
var _units_layer: Node2D
var _flash_node: Node2D
var _order: Array = []              # draw order, reused between frames
var _speed_trails: Array[Dictionary] = []
var _last_speed_trail: Dictionary = {}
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
		_ult_fx = UltimateFx.new(self)
		_ult_events = UltimateEvents.new(self, _ult_fx)
		_telegraphs = TelegraphPainter.new(self)
		_ult_painter = UltimatePainter.new(self, _ult_fx, _telegraphs)
		_status_fx = StatusFx.new(self)
		_impacts = CombatImpacts.new(self, _ult_fx, _status_fx)
		_projectiles = ProjectilePainter.new(self)
		_barrel_view = ArenaBarrels.new(self)
		_partner_fx = ArenaPartnerFx.new(self)
		_ending = ArenaEnding.new(self)
		_comeback = ComebackFx.new(self)
		_timing = TimedCards.new(self)
		_labels_view = ArenaOverlay.new(self, _ending)
		_recovery = RecoveryFx.new(self)
		_transitions = UnitTransitions.new(self, _recovery)
		_launches = AttackLaunchFx.new(self, _impacts)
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
	_overlay.draw.connect(_labels_view.draw_overlay)
	add_child(_timing.make_dim())
	add_child(_overlay)
	_flash_node = Node2D.new()
	_flash_node.name = "Flash"
	_flash_node.draw.connect(_draw_flash)
	add_child(_flash_node)
	_cone.resize(14)


# --- Setup ---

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
	_ending.reset()
	_slowmo_t = 0.0
	_time = 0.0
	_sprite_trim_at = 0.0
	_sync_units(0.0)
	_sprite_prewarm_queue.clear()
	for v in _views.values():
		if v.visible:
			_queue_sprite_prewarm(v)
	_apply_layout()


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


func _setup_terrain() -> void:
	var current: String = _sim_terrain()
	_terrain.setup(arena_size, tile_size)
	_terrain.set_terrain(current, false)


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


# d <= 0 restores the automatic density; otherwise it is fixed at d, clamped to 0.3-1.0.
func set_effect_density(d: float) -> void:
	_density_override = clampf(d, 0.3, 1.0) if d > 0.0 else -1.0
	var dens := _density_override if _density_override > 0.0 else (CROWDED_DENSITY if sim != null and _crowded() else 1.0)
	_fx.density = dens
	_pfx.density = dens
	_ground_assets.density = dens


func get_effect_density() -> float:
	return _fx.density


# --- Coordinates ---

func world_to_screen(p: Vector2) -> Vector2:
	return view_origin + arena_size * view_scale * 0.5 + (to_display(p) - _camera_focus) * view_scale * _camera_zoom


func screen_to_world(p: Vector2) -> Vector2:
	return to_display(_camera_focus + (p - view_origin - arena_size * view_scale * 0.5 - _shake_offset()) / maxf(view_scale * _camera_zoom, 0.0001))


# Screen rectangle of the arena, without margins.
func get_arena_screen_rect() -> Rect2:
	return Rect2(view_origin, arena_size * view_scale)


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


# --- Aim preview ---

# {} clears the preview. Otherwise {kind, point (world), unit_id, valid}, with optional arg (terrain id) and move_id.
func set_aim_preview(preview: Dictionary) -> void:
	_aim = preview.duplicate()
	_aim_shape = {}
	if str(_aim.get("kind", "")) == "signature":
		_aim_shape = _telegraphs.compute_aim_shape(_aim)
	if _units_layer != null:
		_units_layer.queue_redraw()
		_overlay.queue_redraw()


func get_aim_preview() -> Dictionary:
	return _aim


# Ultimate aim area in world space; {} when no ultimate is being aimed.
func get_aim_shape() -> Dictionary:
	return _aim_shape


# --- Read-only access ---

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


# World position as drawn, including remote extrapolation; null for an unknown projectile.
func get_projectile_display_position(projectile_id: String):
	var projs = sim.get("projectiles") if sim != null else null
	if not (projs is Array):
		return null
	for p in projs:
		if p is Dictionary and str((p as Dictionary).get("id", "")) == projectile_id:
			return _projectiles.projectile_world_pos(p)
	return null


func get_telegraph_ids() -> Array:
	var out: Array = []
	for id in _tele:
		if not bool((_tele[id] as Dictionary)["gone"]):
			out.append(id)
	return out


func has_enemy_telegraph() -> bool:
	for id in _tele:
		if bool((_tele[id] as Dictionary)["gone"]):
			continue
		var d: Dictionary = (_tele[id] as Dictionary)["data"]
		if _is_enemy(str(d.get("side", ""))):
			return true
	return false


# [{text, size, color}]
func get_floating_text_entries() -> Array:
	var out: Array = []
	for tx in _texts:
		out.append({"text": _labels_view.text_of(tx), "size": float(tx["size"]), "color": tx["color"]})
	return out


# Resolved in the current language.
func get_floating_texts() -> Array[String]:
	var out: Array[String] = []
	for tx in _texts:
		out.append(_labels_view.text_of(tx))
	return out


func floating_text_count() -> int:
	return _texts.size()


# Labels drawn in the last frame: [{kind, prio, rect (screen), text}]
func get_overlay_labels() -> Array:
	var out: Array = []
	for lab in _labels:
		out.append({"kind": lab["kind"], "prio": lab["prio"], "rect": lab["rect"], "text": lab["text"], "side": str(lab.get("side", ""))})
	return out


# Rows drawn in the last frame: [{unit_id, items: [{id, category, stacks, seconds, rect}], more}]
func get_status_rows() -> Array:
	return _status_rows


# Trait counters drawn in the last frame: [{unit_id, pips: [{id, n, shown}]}]
func get_counter_pips() -> Array:
	return _counter_pips


# Zones drawn in the last frame: [{id, center, radius, hostile, color, alpha, decor, time_frac}]
func get_zone_draws() -> Array:
	return _identity.zone_draws


# Zones that are not fading out.
func get_zone_ids() -> Array:
	return _identity.active_zone_ids()


func get_flash_alpha() -> float:
	return FLASH_ALPHA * (_flash_t / FLASH_LIFE) if _flash_t > 0.0 else 0.0


# Smallest font size drawn since the last call, in physical pixels. Reading it resets it.
func take_min_text_px() -> int:
	var v := _min_text_px
	_min_text_px = 9999
	return v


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


func get_terrain_renderer() -> Node2D:
	return _terrain


func get_effect_layer() -> Node2D:
	return _fx


func get_pixel_effect_layer() -> Node2D:
	return _pfx


func get_identity_fx():
	return _identity


# Up to 64 entries: [{profile, phase, count}]
func get_vfx_log() -> Array:
	return _vfx_log


# Up to 32 entries: [{phase: telegraph / resolve / started / pulse, pattern, family, sprites}]
func get_ultimate_log() -> Array:
	return _ult_log


# [{rule_id, unit_id, family, vfx, profile, effects, prims}]
func get_identity_log() -> Array:
	return _identity.proc_log


# --- Events ---

# Plays one phase (cast, beam or impact) between two body centres in display space. Returns the number of primitives.
func play_vfx(profile_id: String, phase: String, from_disp: Vector2, to_disp: Vector2, k: float = 1.0) -> int:
	var ctx := {"caster": from_disp, "caster_feet": from_disp + Vector2(0, BODY_HEIGHT), "target": to_disp,
		"target_feet": to_disp + Vector2(0, BODY_HEIGHT), "point": to_disp, "k": k}
	return _play_phase(profile_id, phase, ctx)


func handle_event(ev: Dictionary) -> void:
	if sim == null:
		return
	var t: String = str(ev.get("type", ""))
	match t:
		"unit_spawned":
			_on_unit_spawned(ev)
		"story_beat":
			_ending.on_story_beat(ev)
		"gym_beat":
			_gym.on_beat(ev)
		"partner_summoned":
			_partner_fx.on_partner_summoned(ev)
		"partner_skill_used":
			_partner_fx.on_partner_skill(ev)
		"partner_support_triggered":
			_partner_fx.on_partner_support(ev)
		"partner_returned":
			_partner_fx.on_partner_returned(ev)
		"evolved":
			_transitions.on_evolved(ev)
			_comeback.on_changed(ev)
		"timing_open", "timing_moved", "timing_held", "timing_closed", "timing_result", "timing_guarded", "timing_together", "tandem_started":
			_timing.handle(ev)
		"comeback_started":
			_comeback.on_started(ev)
		"status_applied":
			_status_fx.on_status_applied(ev)
		"skill_used":
			_on_skill_used(ev)
		"barrel_warning":
			_barrel_view.on_barrel_warning(ev)
		"barrel_landed":
			_barrel_view.on_barrel_landed(ev)
		"barrel_damaged":
			_barrel_view.on_barrel_damaged(ev)
		"barrel_broken":
			_barrel_view.on_barrel_broken(ev)
		"attack_started":
			_launches.on_attack_started(ev)
		"dash_started":
			_launches.on_dash_started(ev)
		"flame_pounce_landed":
			_launches.on_flame_pounce_landed(ev)
		"defense_gain":
			_recovery.on_defense_gain(ev)
		"defense_transferred":
			_recovery.on_defense_transferred(ev)
		"skill_dodge_confirmed":
			_impacts.show_skill_dodge_confirmation(ev)
		"projectile_returning":
			_launches.on_projectile_returning(ev)
		"projectile_dodged":
			_launches.on_projectile_dodged(ev)
		"dash_missed":
			_launches.on_dash_missed(ev)
		"melee_missed":
			_launches.on_melee_missed(ev)
		"melee_clash", "melee_clash_beat":
			_impacts.show_melee_clash(ev)
		"battle_clash_resolved":
			_impacts.show_clash_result(ev)
		"battle_clash_cancelled":
			_impacts.clear_clash_presentation(ev)
		"projectile_launched":
			_launches.on_projectile_launched(ev)
		"projectile_ended":
			_impacts.on_projectile_ended(ev)
		"projectile_pierced":
			_launches.on_projectile_pierced(ev)
		"projectile_cut":
			_launches.on_projectile_cut(ev)
		"reflect_stance_hit", "chime_interrupted", "ribbon_shot_bent", "plate_charged", "plate_counter_hit", \
				"spore_rolled", "spore_shot", "spore_stepped", "spore_planted", "ridge_raised", "ridge_broken", "wave_split_at_barrel", \
				"compression_shot_bent", "compression_pull", "pressure_shot_bent":
			_ult_events.show_followon_interaction(ev)
		"projectile_clash", "beam_clash", "projectile_ricochet", "projectile_deflected", "projectile_split":
			_impacts.show_pattern_collision(ev)
		"attack_pattern_warning":
			_impacts.on_attack_pattern_warning(ev)
		"regular_effect_started":
			var owner = _views.get(str(ev["unit_id"]))
			if owner != null:
				owner.on_attack_released(str(ev["move_id"]))
		"attack_pattern_resolved":
			_impacts.show_attack_pattern(ev)
		"move_followup_strike":
			_impacts.show_followup_strike(ev)
		"dash_bent", "projectile_wind_bent", "tether_snapped", "tether_retracted", "toss_clamped", "toss_rescued":
			_ult_events.show_hoenn_interaction(ev)
		"fox_flame_released":
			_launches.on_fox_flame_released(ev)
		"attack_pattern_cancelled":
			_tele.erase(str(ev.get("id", "")))
		"damage":
			_impacts.on_damage(ev)
			_ending.note_damage(ev)
			_timing.handle(ev)
		"heal":
			_recovery.on_heal(ev)
		"unit_fainted":
			_transitions.on_unit_fainted(ev)
		"unit_swapped":
			_transitions.on_swapped(ev)
		"terrain_changed":
			_on_terrain_changed(ev)
		"terrain_expired":
			_terrain.set_terrain(_sim_terrain(), true)
		"card_played":
			_on_card_played(ev)
		"shield_applied":
			_recovery.on_shield_applied(ev)
		"shield_expired":
			_recovery.on_shield_expired(ev)
		"status_expired":
			_status_fx.on_status_expired(ev)
		"status_stacks_changed":
			_status_fx.on_status_stacks(ev)
		"protect_blocked":
			_status_fx.on_protect_blocked(ev)
		"status_no_effect":
			_status_fx.on_status_no_effect(ev)
		"tide_arc_return":
			_launches.on_tide_arc_return(ev)
		"sky_flight_ray":
			_ult_events.show_sky_flight_ray(ev)
		"signature_telegraph":
			_ult_events.on_signature_telegraph(ev)
		"signature_resolved":
			_ult_events.on_signature_resolved(ev)
		"ultimate_pulse":
			_ult_events.on_ultimate_pulse(ev)
		"ultimate_pattern_started":
			_ult_events.on_ultimate_pattern_started(ev)
		"ultimate_pattern_interrupted":
			_ult_events.on_ultimate_pattern_interrupted(ev)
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
			if ev.get("kind") != "fire_vortex" and not UltimateFx.quiet_signature_field(str(ev.get("move_id", ""))):
				var center := to_display(_vec(ev.get("center", Vector2.ZERO)))
				_fx.spawn_field_wave(center, TERRAIN_COLORS.get(str(ev.get("kind", "")), Color.WHITE), 0.5)
		"signature_cancelled":
			_ult_events.on_signature_cancelled(ev)
		"battle_ended":
			_recovery.flush_periodic_totals(true)
			_ending.on_battle_ended(ev)
		# ai_decision is for logs only and has no visual.
		"identity_proc":
			_on_identity_proc(ev)
		"zone_spawned":
			_identity.on_zone_spawned(ev)
		"zone_expired":
			_identity.on_zone_expired(ev)
		"knockback":
			if not _impacts.show_special_evasion_move(ev):
				_identity.on_knockback(ev)
		"blink":
			_identity.on_blink(ev)
		_:
			pass


func _on_unit_spawned(ev: Dictionary) -> void:
	var uid0: String = str(ev.get("unit_id", ""))
	var v = _ensure_view(uid0)
	if v != null:
		# A returning unit still has its old position cached in the view.
		if ev.has("position"):
			v.snap_to(to_display(_vec(ev["position"])))
		var u0 = _unit(uid0)
		if bool(ev.get("is_partner", false)) or (u0 != null and bool(_ug(u0, "is_partner", false))):
			_partner_fx.partner_enter_fx(v)
		else:
			_transitions.ball_enter_fx(v, ev)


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


func _on_terrain_changed(ev: Dictionary) -> void:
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


func _on_identity_proc(ev: Dictionary) -> void:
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


# --- Per frame ---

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
	ts *= _timing.pace(real)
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
	_timing.update(real)
	_ending.sync_story()
	_ending.tick()
	_comeback.process(delta)
	_gym.sync(delta)
	_recovery.flush_periodic_totals()
	if not _cue_pending.is_empty():
		_transitions.flush_sfx_cues()
	_ground.track(_views, _sim_terrain(), delta, is_low_effects())
	_terrain.ambient = not is_low_effects()
	if OS.has_feature("web") and _time >= _sprite_trim_at + 5.0 and sprites != null:
		_sprite_trim_at = _time
		var active_sprite_sets: Array = []
		for v in _views.values():
			if v.visible and v.sprites != null and not active_sprite_sets.has(v.sprites):
				active_sprite_sets.append(v.sprites)
		sprites.trim_inactive_animations(active_sprite_sets)
	# While the field stands still, nothing is continued between two snapshots.
	var moving := 0.0 if _comeback.active() else delta
	_telegraphs.sync_telegraphs(moving)
	_barrel_view.sync_barrels(delta)
	_identity.sync(delta, sim)
	_projectiles.track_projectiles(moving)
	_projectiles.sample_projectile_paths()
	_projectiles.sample_sky_wakes()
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


func _queue_all() -> void:
	queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()
		_units_layer.queue_redraw()
		_flash_node.queue_redraw()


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
		if v.creature_id != str(u.creature_id):
			v.change_family(u, _dress(v, u))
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
					v.hop_height = _ult_painter.toss_height(effect, str(uid))
					break
				if effect.get("pattern") == "quake" and str(effect.get("owner_id", "")) == str(uid):
					var interval := maxf(0.1, float(effect.get("interval", 0.9)))
					var phase := fposmod(float(effect.get("age", 0.0)), interval) / interval
					v.hop_height = 11.0 if bool(effect.get("continuous_travel", false)) else 30.0 * sin(PI * phase)
					break
		v.hop_height = _timing.settle_down(str(uid), v.hop_height, delta)
		if v.hop_height <= 0.0 and str(_end_beat.get("outcome", "")) == "victory" and (_end_beat["winners"] as Array).has(uid):
			v.hop_height = _ending.victory_hop(float(_end_beat["t"]))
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
	_comeback.draw_ground(ci)
	_ult_painter.draw_field_zones(ci)
	_ult_painter.draw_ultimate_zones(ci)
	_ult_painter.draw_recoiling_beams(ci)
	# Draw order, back to front. Ultimate warnings go under everything.
	for id in _tele:
		if not bool((_tele[id] as Dictionary)["gone"]):
			_telegraphs.draw_signature_telegraph(ci, _tele[id])
	# Barrel landing spots.
	for id in _barrels:
		if str((_barrels[id] as Dictionary)["state"]) == "warning":
			_barrel_view.draw_barrel_warning(ci, _barrels[id])
	# Trait zones from the snapshot.
	_identity.draw_zones(ci, _time)
	# Ground marks: windup ranges, aim lines, target marks, channel auras.
	for uid in _views:
		var v = _views[uid]
		if not v.visible or not v.is_drawable() or v.faint_time >= 0.0:
			continue
		if str(v.state) == "channeling":
			_telegraphs.draw_channel_aura(ci, v)
		var wp: float = v.windup_progress()
		if wp >= 0.0:
			_telegraphs.draw_attack_windup(ci, v, wp)
		elif v.target_id != "" and _views.has(v.target_id):
			var tv = _views[v.target_id]
			if tv.visible and tv.faint_time < 0.0:
				_telegraphs.draw_target_mark(ci, tv.position, _side_color(v.side), 0.55)
	# Aim preview.
	_telegraphs.draw_aim_preview(ci)
	# Shadows and team rings.
	var named := TeamView.has_trainers(sim)
	_order.clear()
	for uid in _views:
		var v = _views[uid]
		if v.visible and v.is_drawable():
			v.draw_ground(ci, _side_color(v.side), _partner_color(v.side),
				TeamView.mark(sim, viewer_side, str(v.side)) if named else -1)
			_order.append(v)
	# Barrels do not collide, so units may walk over them.
	for id in _barrels:
		if str((_barrels[id] as Dictionary)["state"]) == "landed":
			_barrel_view.draw_barrel(ci, _barrels[id])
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
			BodyShapes.draw_horn_drill(ci, _body(v) + v.horn_drill_heading * v.radius * 0.42, v.horn_drill_heading, _time)
		if v.wing_rush_left > 0.0:
			BodyShapes.draw_wing_rush(ci, _body(v), v.wing_rush_heading, v.radius + 18.0, _time, clampf(v.wing_rush_left * 5.0, 0.0, 1.0))
		var toss := UltimatePatterns.toss_for_unit(sim, str(v.unit_id)) if v.hop_height > 0.0 else {}
		var unit = _unit(str(v.unit_id))
		if unit != null and str(_ug(unit, "form_id", "")) == "entei":
			for counter in v.counters:
				if counter.get("id") == "temper":
					var axis := SpriteLibrary.dir_vector(v.dir)
					var paw: Vector2 = v.position + axis * v.radius * 0.57 + axis.orthogonal() * 7.0
					EnergyShapes.draw_entei_ember(ci, paw, _time)
		if v.bear_paw_heat > 0.0:
			var paw: Vector2 = _body(v, 0.65) + SpriteLibrary.dir_vector(v.dir) * v.radius * 0.64
			BodyShapes.draw_rage_knuckle(ci, paw, SpriteLibrary.dir_vector(v.dir), 0.51, _time)
		if v.shell_active:
			BodyShapes.draw_spinning_shell(ci, _body(v), v.scale_shown, _time, v.current_alpha())
		elif toss.is_empty():
			v.draw_sprite(ci, _time)
		else:
			_ult_painter.draw_toss_sprite(ci, v, toss)
	var fields: Variant = sim.get("field_zones")
	if fields is Array:
		for field in fields:
			if field is Dictionary and field.get("kind") == "fire_vortex":
				_ult_painter.draw_fire_vortex(ci, field, true)
	_ult_painter.draw_healing_auras(ci)
	_ult_painter.draw_ultimate_clones(ci)
	# Afterimages of units that left.
	for g in _ghosts:
		if g.has("to"):
			_transitions.draw_recall_ghost(ci, g)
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
		_status_fx.draw_status_fx(ci, v)
	# Projectiles.
	_projectiles.draw_projectiles(ci)
	# HP bars, badges, stage stars and trait counters.
	_counter_pips = []
	var bar_bounds := Rect2(Vector2.ZERO, arena_size)
	for v in _order:
		v.draw_hp_bar(ci, _side_color(v.side), _partner_color(v.side), bar_bounds)
		if not v.last_pips.is_empty():
			_counter_pips.append({"unit_id": str(v.unit_id), "pips": v.last_pips})


func _draw_shield_bubble(ci: CanvasItem, v) -> void:
	var fade := lerpf(0.50, 1.0, clampf(v.shield_left / 0.45, 0.0, 1.0))
	var a: float = v.current_alpha() * fade
	var c: Vector2 = _body(v)
	var r := maxf(v.radius + 13.0, 32.0 * v.scale_shown)
	if v.shield_move_id == "hoenn_compression_coat":
		var lock := 1.0 - smoothstep(1.51, 1.8, v.shield_left)
		EnergyShapes.draw_compression_shell(ci, c, r, lock, (1.0 - fade) * 0.42, v.shield_hit_side, v.shield_hit_left / 0.17, a)
		return
	ci.draw_circle(c, r, Color(SHIELD_COLOR, 0.08 * a))
	ci.draw_arc(c, r, 0.0, TAU, 40, Color(SHIELD_COLOR.darkened(0.56), 0.82 * a), 6.0, true)
	ci.draw_arc(c, r, 0.0, TAU, 40, Color(SHIELD_COLOR, 0.93 * a), 3.5, true)
	if v.shield_hit_left > 0.0:
		var angle: float = v.shield_hit_side.angle()
		var flash: float = v.shield_hit_left / 0.17
		ci.draw_arc(c, r, angle - 0.52, angle + 0.52, 12, Color("e4f5ff", a * flash), 6.0, true)
		ci.draw_arc(c, r + 4.0, angle - 0.34, angle + 0.34, 10, Color(SHIELD_COLOR, a * flash * 0.58), 2.0, true)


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
