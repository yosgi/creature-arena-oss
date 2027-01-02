extends RefCounted

# Barrels in the arena: landing warning, drop, damage, break and their drawing.
# Follows sim.barrels when it exists and the barrel events otherwise.

const ArenaStage := preload("res://scripts/view/arena_stage.gd")
const AssetVfx := preload("res://scripts/view/asset_vfx.gd")

const BARREL_DROP_TIME := 0.28      # landing animation length
const BARREL_FLASH_TIME := 0.14
const BARREL_SPRITE_WAIST := 17.0             # widest row of the barrel, in pixels
const BARREL_FRAME_FLASH := 3

var _stage: ArenaStage


func _init(p_stage: ArenaStage) -> void:
	_stage = p_stage


func _barrel_entry(id: String, pos: Vector2) -> Dictionary:
	if not _stage._barrels.has(id):
		_stage._barrels[id] = {"pos": pos, "state": "warning", "time_left": 1.0, "sim_tl": -1.0, "warn": 1.0, "hp": 1, "max_hp": 1,
			"shown_hp": 1.0, "flash": 0.0, "land_t": -1.0, "wobble": 0.0, "seen": false}
	return _stage._barrels[id]


func on_barrel_warning(ev: Dictionary) -> void:
	var b := _barrel_entry(str(ev.get("barrel_id", "")), ArenaStage._vec(ev.get("position", Vector2.ZERO)))
	var land_in: float = float(ev.get("land_in", 1.0))
	b["warn"] = maxf(0.1, land_in)
	b["time_left"] = land_in
	b["state"] = "warning"


func on_barrel_landed(ev: Dictionary) -> void:
	var b := _barrel_entry(str(ev.get("barrel_id", "")), ArenaStage._vec(ev.get("position", Vector2.ZERO)))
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


func on_barrel_damaged(ev: Dictionary) -> void:
	var b: Dictionary = _stage._barrels.get(str(ev.get("barrel_id", "")), {})
	if b.is_empty():
		return
	b["hp"] = int(ev.get("hp", b["hp"]))
	b["max_hp"] = maxi(1, int(ev.get("max_hp", b["max_hp"])))
	b["flash"] = BARREL_FLASH_TIME
	b["wobble"] = 0.3
	var p := _stage.to_display(b["pos"]) + Vector2(0, -_stage._barrel_radius)
	_stage._fx.spawn_sparks(p, ArenaStage.WOOD.lightened(0.35), 6, 22.0, 0.25)
	if not _stage.is_low_effects():
		_stage._pfx.spawn_asset(p, 56.0, AssetVfx.frames("hit_spark"), 0.32, false, Color("ffe2a8"))
		_stage._fx.spawn_prim("debris", p, p, ArenaStage.WOOD, {"style": "rock", "n": 4, "life": 0.42})
	# Above the HP bar, so the number does not cover it.
	_stage._spawn_raw(str(int(ev.get("amount", 0))), p + Vector2(18, -50), Color("f3e2c0"), 26.0, 0.7)


func on_barrel_broken(ev: Dictionary) -> void:
	var id: String = str(ev.get("barrel_id", ""))
	var pos: Vector2 = ArenaStage._vec(ev.get("position", Vector2.ZERO))
	var b: Dictionary = _stage._barrels.get(id, {})
	if not b.is_empty():
		pos = b["pos"]
	_stage._barrels.erase(id)
	var p := _stage.to_display(pos)
	_stage._ground.impact(p, 1.3)
	_stage._fx.spawn_debris(p + Vector2(0, -_stage._barrel_radius), ArenaStage.WOOD, 12 if _stage.is_low_effects() else 16, 0.8)
	_stage._fx.spawn_ring(p, 8.0, 44.0, Color(0.95, 0.85, 0.6), 4.0, 0.4, 0.45)
	if not _stage.is_low_effects():
		_stage._ground_assets.spawn_asset(p, 124.0, AssetVfx.frames("hit_heavy"), 0.55, true, Color("f3d9a8"))
		_stage._fx.spawn_prim("debris", p + Vector2(0, -_stage._barrel_radius), p, Color("8a949c"), {"style": "rock", "n": 4, "life": 0.7})
		_stage._fx.spawn_prim("debris", p + Vector2(0, -2), p, ArenaStage.FAINT_DUST, {"style": "dust", "n": 10, "life": 0.6})
		if _stage._shake_t < ArenaStage.SHAKE_LIFE * 0.45:
			_stage._shake_t = ArenaStage.SHAKE_LIFE * 0.45
			_stage._shake_amp = ArenaStage.SHAKE_AMP * 0.4
	var side: String = str(ev.get("side", ""))
	if _stage._rel(side) == "self":
		var pct: int = roundi(float(ev.get("amount", 0.5)) * 100.0)
		_stage._spawn_key("battle.fx.barrel_ball", {"percent": pct}, p + Vector2(0, -_stage._barrel_radius * 3.0), Color("ff8f86"), 30.0, 1.6, "ball")


# The simulation is authoritative. The local copy keeps countdowns smooth between snapshots and holds animation state.
func sync_barrels(delta: float) -> void:
	var present: Dictionary = {}
	var list = _stage.sim.get("barrels")
	if list is Array:
		for item in list:
			if not (item is Dictionary):
				continue
			var bd: Dictionary = item
			var id: String = str(bd.get("id", ""))
			present[id] = true
			var b := _barrel_entry(id, ArenaStage._vec(bd.get("position", Vector2.ZERO)))
			b["seen"] = true
			b["pos"] = ArenaStage._vec(bd.get("position", b["pos"]))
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
	for id in _stage._barrels.keys():
		var b: Dictionary = _stage._barrels[id]
		if str(b["state"]) == "warning" and not present.has(id):
			b["time_left"] = float(b["time_left"]) - delta
		if str(b["state"]) == "warning" and not _stage._end_beat.is_empty():
			_stage._barrels.erase(id)   # the battle is decided: it will not land any more
			continue
		if bool(b["seen"]) and not present.has(id):
			# Already gone from the snapshot; barrel_broken may still arrive later in remote mode.
			_stage._barrels.erase(id)
			continue
		b["flash"] = maxf(0.0, float(b["flash"]) - delta)
		b["wobble"] = maxf(0.0, float(b["wobble"]) - delta)
		if float(b["land_t"]) >= 0.0:
			var before: float = float(b["land_t"])
			b["land_t"] = before + delta
			if before < BARREL_DROP_TIME and float(b["land_t"]) >= BARREL_DROP_TIME:
				_barrel_touchdown(_stage.to_display(b["pos"]))
		var ratio := float(b["hp"]) / float(maxi(1, int(b["max_hp"])))
		b["shown_hp"] = move_toward(float(b["shown_hp"]), ratio, delta * 2.5)


func _barrel_touchdown(p: Vector2) -> void:
	_stage._ground.impact(p, 1.3)
	_stage._fx.spawn_ring(p, 6.0, 44.0, Color(0.85, 0.75, 0.6), 4.0, 0.35, 0.45)
	if not _stage.is_low_effects():
		_stage._ground_assets.spawn_asset(p, 96.0, AssetVfx.frames("dust_land"), 0.55, true, ArenaStage.DUST_COLOR)
		_stage._fx.spawn_prim("debris", p + Vector2(0, -2), p, ArenaStage.FAINT_DUST, {"style": "dust", "n": 8, "life": 0.5})
	if _stage._shake_t < ArenaStage.SHAKE_LIFE * 0.4:
		_stage._shake_t = ArenaStage.SHAKE_LIFE * 0.4
		_stage._shake_amp = ArenaStage.SHAKE_AMP * 0.35


func draw_barrel_warning(ci: CanvasItem, b: Dictionary) -> void:
	var c := _stage.to_display(b["pos"])
	var warn: float = maxf(0.1, float(b["warn"]))
	var tl: float = clampf(float(b["time_left"]), 0.0, warn)
	var p := 1.0 - tl / warn
	var r := _stage._barrel_radius * 1.6
	# The shadow grows and darkens with the countdown.
	ci.draw_set_transform(c, 0.0, Vector2(1.0, 0.45))
	ci.draw_circle(Vector2.ZERO, r * (0.35 + 0.65 * p), Color(0, 0, 0, 0.18 + 0.3 * p))
	var blink := sin(_stage._time * TAU * lerpf(3.0, 10.0, p)) > 0.0
	ci.draw_arc(Vector2.ZERO, r + 6.0, 0.0, TAU, 32, Color(ArenaStage.BARREL_WARN, 0.9 if blink else 0.45), 3.0, true)
	var segs := 8
	var spin := _stage._time * 2.2
	for k in segs:
		var a0 := spin + TAU * float(k) / float(segs)
		ci.draw_arc(Vector2.ZERO, r + 14.0 - 8.0 * p, a0, a0 + TAU / float(segs) * 0.5, 6, Color(ArenaStage.BARREL_WARN, 0.7), 3.0, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# A pale barrel with a blinking yellow silhouette: clearly the landing spot, but not a barrel that has landed.
	var ghost := _barrel_sprite_rect(c)
	_draw_barrel_frame(ci, ghost, 0, Color(1.0, 0.92, 0.6, lerpf(0.16, 0.3, p)))
	_draw_barrel_frame(ci, ghost, BARREL_FRAME_FLASH, Color(ArenaStage.BARREL_WARN, 0.28 if blink else 0.1))


func draw_barrel(ci: CanvasItem, b: Dictionary) -> void:
	var c := _stage.to_display(b["pos"])
	var r := _stage._barrel_radius * 1.25
	var land_t: float = float(b["land_t"])
	var drop := 0.0
	var squash := 1.0
	if land_t >= 0.0 and land_t < BARREL_DROP_TIME:
		var k := land_t / BARREL_DROP_TIME
		drop = -(1.0 - k * k) * 220.0
	elif land_t >= BARREL_DROP_TIME and land_t < BARREL_DROP_TIME + 0.2:
		var k2 := (land_t - BARREL_DROP_TIME) / 0.2
		squash = 1.0 - 0.18 * sin(k2 * PI)
	var wob: float = sin(_stage._time * 50.0) * 2.5 * (float(b["wobble"]) / 0.3)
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
	_draw_barrel_frame(ci, body, ArenaStage.barrel_frame(ratio), Color.WHITE)
	var flash: float = float(b["flash"])
	if flash > 0.0:
		_draw_barrel_frame(ci, body, BARREL_FRAME_FLASH, Color(1, 1, 1, 0.85 * flash / BARREL_FLASH_TIME))
	# HP bar, once landed.
	if land_t >= BARREL_DROP_TIME:
		var bar := Rect2(base.x - 20.0, body.position.y - 10.0, 40.0, 5.0)
		ci.draw_rect(bar.grow(1.5), Color(0.04, 0.07, 0.09, 0.85))
		ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(b["shown_hp"]), bar.size.y)), Color(1, 0.95, 0.85, 0.85))
		ci.draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("e0a050"))


# The base rests on `base`. The width comes from _barrel_radius and gives about 2.2x pixels, close to the 2.5x of units.
# squash < 1 flattens and widens the barrel for the landing bounce.
func _barrel_sprite_rect(base: Vector2, squash: float = 1.0) -> Rect2:
	var s := (_stage._barrel_radius * 1.25 * 1.7 + 4.0) / BARREL_SPRITE_WAIST
	var sz := Vector2(ArenaStage.BARREL_SPRITE_SIZE.x * s * (2.0 - squash), ArenaStage.BARREL_SPRITE_SIZE.y * s * squash)
	return Rect2(base.x - sz.x * 0.5, base.y + 2.0 - sz.y, sz.x, sz.y)


func _draw_barrel_frame(ci: CanvasItem, rect: Rect2, frame: int, modulate_color: Color) -> void:
	var src := Rect2(Vector2(ArenaStage.BARREL_SPRITE_CELL * float(frame) + 1.0, 1.0), ArenaStage.BARREL_SPRITE_SIZE)
	ci.draw_texture_rect_region(ArenaStage.BARREL_SPRITE, rect, src, modulate_color)
