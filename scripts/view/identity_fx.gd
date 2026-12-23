extends RefCounted

# Visuals for creature traits: triggers (identity_proc), ground zones, knockback and blink. Owned by arena_view.
#
# A trigger plays the profile named by its vfx field. Without a profile it falls back to one shape per effect type.
# Zones follow sim.zones. When the simulation has no such field, zone_spawned / zone_expired drive a local countdown.
# Zones that hurt the viewer have a heavier outline, stronger fill and a dashed warning ring; low-effect mode only drops
# the decoration inside a zone, never the danger marking.
# Events are read defensively and every position goes through arena.to_display.

const UnitView := preload("res://scripts/view/unit_view.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

const BODY_HEIGHT := 22.0        # must match arena_view.BODY_HEIGHT

const ZONE_FADE := 0.3
const ZONE_SPAWN_FX := 0.45
const KNOCK_DEDUPE := 0.2        # a knockback event and its identity_proc fallback within this time draw one trail
const LOG_MAX := 64
const HAZARD_EDGE := Color("ffd23f")
const DEFAULT_ZONE_COLOR := Color("c4ced5")
const SHIELD_COLOR := Color("8fe3ff")
const HEAL_COLOR := Color("7dff9a")

var arena = null                  # arena_view, duck-typed
var type_colors: Dictionary = {}  # type -> colour
var zones: Dictionary = {}        # zone id -> {data, time_left, duration, fade, last_raw_left, from_sim}
var proc_log: Array = []          # [{rule_id, unit_id, family, vfx, profile, effects: [do], prims}]
var zone_draws: Array = []        # zones drawn in the last frame: [{id, center, radius, hostile, color, alpha, decor}]
var _knock_at: Dictionary = {}    # target id -> arena time


func _init(p_arena = null, p_type_colors: Dictionary = {}) -> void:
	arena = p_arena
	type_colors = p_type_colors


func clear() -> void:
	zones.clear()
	proc_log.clear()
	zone_draws.clear()
	_knock_at.clear()


# --- Helpers ---

static func vec(v) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2 and ((v as Array)[0] is float or (v as Array)[0] is int):
		return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary:
		var d: Dictionary = v
		if d.has("__v2"):
			var a: Array = d["__v2"]
			return Vector2(float(a[0]), float(a[1]))
		if d.has("x") and d.has("y"):
			return Vector2(float(d["x"]), float(d["y"]))
	return Vector2.ZERO


static func is_point(v) -> bool:
	if v is Vector2:
		return true
	if v is Array:
		var a: Array = v
		return a.size() == 2 and (a[0] is float or a[0] is int) and (a[1] is float or a[1] is int)
	if v is Dictionary:
		return (v as Dictionary).has("__v2") or ((v as Dictionary).has("x") and (v as Dictionary).has("y"))
	return false


# Accepts [{do, ...}] or plain names such as ["chain", ...]; returns [{do, ...}].
static func normalize_effects(raw) -> Array:
	var out: Array = []
	if raw is Array:
		for e in raw:
			if e is Dictionary:
				out.append(e)
			elif e is String or e is StringName:
				out.append({"do": str(e)})
	elif raw is String and str(raw) != "":
		out.append({"do": str(raw)})
	return out


func _views() -> Dictionary:
	return arena._views


func _view(uid: String):
	return _views().get(uid) if uid != "" else null


func _disp(world: Vector2) -> Vector2:
	return arena.to_display(world)


func _body(v) -> Vector2:
	return arena._body(v)


func _low() -> bool:
	return arena.is_low_effects()


func _fx():
	return arena.get_effect_layer()


func _type_color(t: String, fallback: Color = Color.WHITE) -> Color:
	return type_colors.get(t, fallback)


func _unit_type(uid: String) -> String:
	var u = arena._unit(uid)
	if u == null:
		return ""
	var t = u.get("type")
	return str(t) if t != null else ""


func _unit_family(uid: String) -> String:
	var u = arena._unit(uid)
	if u == null:
		return ""
	var c = u.get("creature_id")
	return str(c) if c != null else ""


# Target points at body height in display space. `to` may be a point, a unit id or an array of either;
# targets, hit_ids and chain_ids are read as well.
func _to_points(ev: Dictionary) -> Array:
	var out: Array = []
	var raw: Variant = ev.get("to", null)
	_collect_points(raw, out)
	for key in ["chain_ids", "targets", "hit_ids"]:
		if out.is_empty():
			_collect_points(ev.get(key, null), out)
	return out


func _collect_points(raw, out: Array) -> void:
	if raw == null:
		return
	if is_point(raw):
		out.append(_disp(vec(raw)) + Vector2(0, -BODY_HEIGHT))
	elif raw is String or raw is StringName:
		var v = _view(str(raw))
		if v != null:
			out.append(_body(v))
	elif raw is Array:
		for item in raw:
			if out.size() >= 6:
				break
			_collect_points(item, out)


# ---------------------------------------------------------------- identity_proc

func on_identity_proc(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = arena._ensure_view(uid)
	var tid: String = str(ev.get("target_id", ""))
	var tv = _view(tid)
	var family: String = str(ev.get("family", ""))
	if family == "":
		family = _unit_family(uid)
	var vfx_id: String = str(ev.get("vfx", ""))
	var effects := normalize_effects(ev.get("effects", []))
	var pos_disp: Vector2
	if ev.has("position") and ev.get("position") != null:
		pos_disp = _disp(vec(ev["position"])) + Vector2(0, -BODY_HEIGHT)
	elif tv != null:
		pos_disp = _body(tv)
	elif v != null:
		pos_disp = _body(v)
	else:
		pos_disp = arena.arena_size * 0.5
	var to_pts := _to_points(ev)
	var lib = arena.get_vfx_library()
	var pid: String = str(lib.identity_profile_id(family, vfx_id))
	var entry := {"rule_id": str(ev.get("rule_id", "")), "unit_id": uid, "family": family, "vfx": vfx_id, "profile": pid,
		"effects": [], "prims": []}
	for e in effects:
		(entry["effects"] as Array).append(str((e as Dictionary).get("do", "")))
	if entry["rule_id"] == "raikou_pressure_sense":
		pass # ArenaView shows the paw cue when the cooldown actually changes.
	elif pid != "":
		var point = null
		if tv == null:
			point = (to_pts[0] as Vector2) + Vector2(0, BODY_HEIGHT) if not to_pts.is_empty() else pos_disp + Vector2(0, BODY_HEIGHT)
		var ctx: Dictionary = arena._ctx(v, tv, point)
		var has_zone := effects.any(func(effect): return effect.get("do", "") == "zone")
		ctx["suppress_ritual"] = not has_zone and str(ev.get("trigger", "")) != "signature_hit"
		var n: int = arena._play_phase(pid, "cast", ctx)
		var targets: Array = to_pts if to_pts.size() > 1 else []
		if targets.is_empty():
			n += arena._play_phase(pid, "impact", ctx)
		else:
			# Chains play one impact per target.
			for p in targets.slice(0, 4):
				var c2: Dictionary = arena._ctx(v, null, (p as Vector2) + Vector2(0, BODY_HEIGHT))
				c2["suppress_ritual"] = ctx["suppress_ritual"]
				n += arena._play_phase(pid, "impact", c2)
		(entry["prims"] as Array).append("profile:%d" % n)
	else:
		for e in effects:
			var names := _fallback(e as Dictionary, ev, v, tv, pos_disp, to_pts)
			(entry["prims"] as Array).append_array(names)
		if effects.is_empty():
			_spawn("sparks", pos_disp, pos_disp, _proc_color(ev, uid, {}), {"n": 6, "reach": 26.0}, entry["prims"])
	if str(ev.get("rule_id", "")) == "leech_drain" and v != null and tv != null and not _low():
		_fx().spawn_move_choreography("drain", _body(v), _body(tv), Color("78df90"), 0.75, 0.55)
		(entry["prims"] as Array).append("drain")
	proc_log.append(entry)
	if proc_log.size() > LOG_MAX:
		proc_log.pop_front()


func _proc_color(ev: Dictionary, uid: String, e: Dictionary) -> Color:
	var t: String = str(e.get("type", ev.get("type", "")))
	if t == "":
		t = _unit_type(uid)
	return _type_color(t, Color.WHITE)


func _spawn(p_name: String, pos: Vector2, to: Vector2, col: Color, spec: Dictionary, names: Array) -> void:
	if _fx().spawn_prim(p_name, pos, to, col, spec, 1.0):
		names.append(p_name)


# Who receives an effect: self is the caster; ally and active_ally are the target or else the caster;
# anything else is the target or else the impact point.
func _recipient(e: Dictionary, v, tv, pos_disp: Vector2) -> Vector2:
	var to: String = str(e.get("to", ""))
	if to == "self" and v != null:
		return _body(v)
	if tv != null:
		return _body(tv)
	if (to == "ally" or to == "active_ally") and v != null:
		return _body(v)
	return pos_disp


func _fallback(e: Dictionary, ev: Dictionary, v, tv, pos_disp: Vector2, to_pts: Array) -> Array:
	var names: Array = []
	var uid: String = str(ev.get("unit_id", ""))
	var col := _proc_color(ev, uid, e)
	var low := _low()
	var caster: Vector2 = _body(v) if v != null else pos_disp
	var target: Vector2 = _body(tv) if tv != null else pos_disp
	var what: String = str(e.get("do", ""))
	match what:
		"chain":
			# The arc starts at the event position, usually the original target, and jumps from point to point.
			var from := pos_disp
			var hops: Array = to_pts.duplicate()
			if hops.is_empty():
				hops = [target] if target.distance_to(from) > 4.0 else [from + Vector2(48, -12)]
			for p in hops.slice(0, 4):
				_spawn("bolt", from, p, col, {"branches": 1, "w": 3.0, "life": 0.35}, names)
				if not low:
					_spawn("ring", p, p, col, {"r0": 4.0, "r1": 18.0, "w": 2.0, "life": 0.25}, names)
				from = p
		"knockback":
			var tid: String = str(ev.get("target_id", ""))
			if not _recently_knocked(tid):
				var dir: Vector2 = (target - caster).normalized() if target.distance_to(caster) > 1.0 else Vector2.UP
				var dist: float = clampf(float(e.get("distance", 50.0)), 20.0, 120.0)
				_fx().spawn_streak(target - dir * dist, target, col, 0.4)
				names.append("streak")
				if tv != null:
					tv.on_knockback(dir)
				_knock_at[tid] = arena._time
		"zone":
			var r: float = clampf(float(e.get("radius", 60.0)), 10.0, 240.0)
			var at: Vector2 = (to_pts[0] as Vector2) if not to_pts.is_empty() else (caster if str(e.get("at", "")) == "self" else pos_disp)
			var feet := at + Vector2(0, BODY_HEIGHT)
			_fx().spawn_ring(feet, r * 0.3, r, col, 4.0, 0.5, 0.45)
			names.append("ring")
		"shield":
			var at2 := _recipient(e, v, tv, pos_disp)
			_fx().spawn_dome(at2, 40.0, SHIELD_COLOR, 0.7)
			names.append("dome")
		"counter_add", "counter_set":
			var host = v if v != null else tv
			if host != null:
				host.counter_flash = 0.35
				var head: Vector2 = host.position + Vector2(0, -host.head_height() + 14.0)
				_spawn("ring", head, head, UnitView.counter_color(str(e.get("id", ""))), {"r0": 3.0, "r1": 12.0, "w": 2.0, "life": 0.3}, names)
				names.append("pip")
		"counter_consume":
			_spawn("starburst", caster, caster, col, {"n": 8, "r": 30.0}, names)
			if v != null:
				v.counter_flash = 0.35
		"self_dash", "blink":
			var dest: Vector2 = (to_pts[0] as Vector2) if not to_pts.is_empty() else caster
			var origin: Vector2 = pos_disp if dest.distance_to(caster) < 2.0 else caster
			if dest.distance_to(origin) < 2.0:
				var face: Vector2 = SpriteLibrary.dir_vector(v.dir) if v != null else Vector2.UP
				dest = origin + face * clampf(float(e.get("distance", 60.0)), 20.0, 160.0)
			_spawn("speedlines", origin, dest, col, {"n": 4, "len": 34.0}, names)
			if what == "blink":
				var land := dest + Vector2(0, BODY_HEIGHT)
				_fx().spawn_ring(land, 6.0, 30.0, col, 3.0, 0.35, 0.45)
				names.append("ring")
		"bonus_damage":
			var t: String = str(e.get("type", ""))
			if t == "":
				t = _unit_type(uid)
			var at3: Vector2 = target if str(e.get("to", "target")) != "area" else ((to_pts[0] as Vector2) if not to_pts.is_empty() else target)
			_fx().spawn_elemental_impact(t if t != "" else "normal", at3, col, 1.0, 0.5)
			names.append("elemental")
		"apply_status":
			var sid: String = str(e.get("status", ""))
			var cat := VfxLibrary.status_category(sid, arena._status_defs.get(sid, {}) if arena._status_defs.get(sid, {}) is Dictionary else {})
			var at4 := _recipient(e, v, tv, pos_disp)
			if str(e.get("to", "")).begins_with("area"):
				at4 = pos_disp
			_fx().spawn_ring(at4, 8.0, 34.0, UnitView.CATEGORY_COLORS.get(cat, col), 3.0, 0.35)
			names.append("ring")
		"grab":
			_spawn("converge", caster, caster, col, {"n": 8, "r": 40.0}, names)
			if tv != null:
				_fx().spawn_streak(target, caster.lerp(target, 0.35), col, 0.35)
				names.append("streak")
		"heal":
			var at5 := _recipient(e, v, tv, pos_disp)
			_fx().spawn_plus(at5, HEAL_COLOR, 5, 0.8)
			names.append("plus")
		"buff":
			var cat2 := VfxLibrary.status_category(str(e.get("status", "")))
			_fx().spawn_ring(caster, 8.0, 34.0, UnitView.CATEGORY_COLORS.get(cat2, col), 3.0, 0.35)
			names.append("ring")
			if not low:
				_spawn("sparks", caster, caster, UnitView.CATEGORY_COLORS.get(cat2, col), {"n": 6, "reach": 24.0}, names)
		"cooldown":
			_fx().spawn_ring(caster, 22.0, 6.0, Color(1, 1, 1, 0.9), 2.5, 0.3)
			names.append("ring")
		"temp_stance":
			_fx().spawn_dome(caster, 34.0, col.lerp(Color.WHITE, 0.3), 0.5)
			names.append("dome")
		"redirect":
			if tv != null:
				_fx().spawn_streak(target, caster, SHIELD_COLOR, 0.4)
				names.append("streak")
			_fx().spawn_ring(caster, 10.0, float(e.get("radius", 60.0)) * 0.6, SHIELD_COLOR, 2.5, 0.4, 0.45)
			names.append("ring")
		"reflect":
			_spawn("starburst", caster, caster, SHIELD_COLOR, {"n": 6, "r": 26.0}, names)
		_:
			_spawn("sparks", caster, caster, col, {"n": 6, "reach": 24.0}, names)
	return names


func _recently_knocked(tid: String) -> bool:
	return tid != "" and _knock_at.has(tid) and float(arena._time) - float(_knock_at[tid]) < KNOCK_DEDUPE


# Leaves an afterimage of the current frame at at_feet (display space), using the arena's swap ghosts.
func add_ghost(v, at_feet: Vector2) -> bool:
	if v == null or not v.is_drawable():
		return false
	var tex: Texture2D = v.current_texture()
	if tex == null:
		return false
	var rect: Rect2 = v.sprite_rect(tex, v.current_scale())
	rect.position += at_feet - v.position
	arena._ghosts.append({"tex": tex, "rect": rect, "t": 0.0, "color": Color.WHITE})
	return true


# ---------------------------------------------------------------- knockback / blink

func on_knockback(ev: Dictionary) -> void:
	var tid: String = str(ev.get("target_id", ev.get("unit_id", "")))
	var tv = _view(tid)
	if tv == null:
		return
	var src = _view(str(ev.get("source_id", ev.get("by_unit", ev.get("unit_id", "") if ev.has("target_id") else ""))))
	var to_feet: Vector2 = _disp(vec(ev["to"])) if is_point(ev.get("to")) else tv.target_position
	var from_feet: Vector2
	if is_point(ev.get("from")):
		from_feet = _disp(vec(ev["from"]))
	else:
		from_feet = tv.position
	var dir: Vector2 = to_feet - from_feet
	if dir.length_squared() < 1.0 and src != null:
		dir = (tv.position - src.position)
	dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector2.UP
	if from_feet.distance_to(to_feet) < 4.0:
		from_feet = to_feet - dir * clampf(float(ev.get("distance", 50.0)), 20.0, 120.0)
	var col: Color = _type_color(_unit_type(str(ev.get("source_id", ev.get("unit_id", "")))), Color("efe6d2"))
	tv.on_knockback(dir)
	if not _recently_knocked(tid):
		var lift := Vector2(0, -tv.body_height(BODY_HEIGHT))
		_fx().spawn_streak(from_feet + lift, to_feet + lift, col, 0.35)
		if not _low():
			_fx().spawn_sparks(to_feet + lift, col, 5, 18.0, 0.25)
	_knock_at[tid] = arena._time


func on_blink(ev: Dictionary) -> void:
	var uid: String = str(ev.get("unit_id", ""))
	var v = arena._ensure_view(uid)
	if v == null:
		return
	var from_feet: Vector2 = _disp(vec(ev["from"])) if is_point(ev.get("from")) else v.position
	var to_feet: Vector2 = _disp(vec(ev["to"])) if is_point(ev.get("to")) else v.target_position
	var col: Color = _type_color(_unit_type(uid), Color("c9a2ff"))
	add_ghost(v, from_feet)
	var lift := Vector2(0, -v.body_height(BODY_HEIGHT))
	if from_feet.distance_to(to_feet) > 2.0:
		_fx().spawn_prim("speedlines", from_feet + lift, to_feet + lift, col, {"n": 4, "len": 36.0}, 1.0)
		# Jump at once, so remote interpolation does not slide between the two points.
		if is_point(ev.get("to")):
			v.snap_to(to_feet)
	_fx().spawn_ring(to_feet, 6.0, 34.0, col, 3.0, 0.4, 0.45)
	_fx().spawn_ring(from_feet, 26.0, 6.0, Color(col, 0.75), 2.0, 0.24, 0.45)
	_fx().spawn_sparks(to_feet + lift, col.lightened(0.3), 4, 21.0, 0.19)


# --- Zones ---

# The zone fields are either in the event itself or in ev.zone.
func on_zone_spawned(ev: Dictionary) -> void:
	var z: Dictionary = ev.get("zone", ev) if ev.get("zone", ev) is Dictionary else ev
	var id: String = str(z.get("id", ev.get("zone_id", "")))
	if id == "":
		return
	var entry: Dictionary = zones.get(id, {})
	if entry.is_empty() or not bool(entry.get("from_sim", false)):
		var dur := float(z.get("duration", z.get("time_left", 3.0)))
		entry = {"data": z.duplicate(), "time_left": float(z.get("time_left", dur)), "duration": maxf(0.1, dur), "fade": -1.0,
			"last_raw_left": -1.0, "from_sim": false, "age": 0.0}
		zones[id] = entry
	entry["age"] = 0.0
	var center: Vector2 = _disp(vec(z.get("position", Vector2.ZERO)))
	var r: float = maxf(8.0, float(z.get("radius", 60.0)))
	var col := zone_color(z)
	_fx().spawn_ring(center, r * 0.25, r, col, 4.0 if is_hostile(z) else 3.0, ZONE_SPAWN_FX, 1.0)
	# The zone's own profile plays one cast at its centre.
	var vfx_id: String = str(z.get("vfx", ""))
	if vfx_id != "":
		var fam: String = str(z.get("family", ev.get("family", _unit_family(str(z.get("owner_id", ""))))))
		var pid: String = str(arena.get_vfx_library().identity_profile_id(fam, vfx_id))
		if pid != "":
			arena._play_phase(pid, "cast", arena._ctx(null, null, center))


func on_zone_expired(ev: Dictionary) -> void:
	var id: String = str(ev.get("zone_id", ev.get("id", "")))
	if ev.get("zone") is Dictionary and id == "":
		id = str((ev["zone"] as Dictionary).get("id", ""))
	var entry: Dictionary = zones.get(id, {})
	if entry.is_empty():
		return
	if float(entry["fade"]) < 0.0:
		entry["fade"] = 0.0
		var z: Dictionary = entry["data"]
		var center: Vector2 = _disp(vec(z.get("position", Vector2.ZERO)))
		var r: float = maxf(8.0, float(z.get("radius", 60.0)))
		if not _low():
			_fx().spawn_ring(center, r, r * 0.4, Color(zone_color(z), 0.7), 2.0, 0.3, 1.0)


# sim.zones is authoritative. Time left counts down locally between snapshots, and zones that vanish fade out.
func sync(delta: float, sim) -> void:
	var raw = sim.get("zones") if sim != null else null
	if raw is Array:
		var present := {}
		for item in raw:
			if not item is Dictionary:
				continue
			var z: Dictionary = item
			var id: String = str(z.get("id", ""))
			if id == "":
				continue
			present[id] = true
			var entry: Dictionary = zones.get(id, {})
			var left := float(z.get("time_left", 0.0))
			if entry.is_empty():
				var dur := float(z.get("duration", left))
				entry = {"data": z, "time_left": left, "duration": maxf(0.1, dur), "fade": -1.0, "last_raw_left": left, "from_sim": true, "age": ZONE_SPAWN_FX}
				zones[id] = entry
			else:
				entry["data"] = z
				entry["from_sim"] = true
				entry["fade"] = -1.0
				if not is_equal_approx(left, float(entry["last_raw_left"])):
					entry["time_left"] = left
					entry["last_raw_left"] = left
				else:
					entry["time_left"] = maxf(0.0, float(entry["time_left"]) - delta)
				entry["duration"] = maxf(float(entry["duration"]), maxf(0.1, float(z.get("duration", left))))
		for id in zones:
			var e: Dictionary = zones[id]
			if not present.has(id) and float(e["fade"]) < 0.0 and (bool(e["from_sim"]) or float(e["time_left"]) <= 0.0):
				e["fade"] = 0.0
			if not present.has(id) and not bool(e["from_sim"]):
				e["time_left"] = maxf(0.0, float(e["time_left"]) - delta)
	else:
		for id in zones:
			var e2: Dictionary = zones[id]
			e2["time_left"] = maxf(0.0, float(e2["time_left"]) - delta)
			if float(e2["time_left"]) <= 0.0 and float(e2["fade"]) < 0.0:
				e2["fade"] = 0.0
	var gone: Array = []
	for id in zones:
		var e3: Dictionary = zones[id]
		e3["age"] = float(e3.get("age", 0.0)) + delta
		if float(e3["fade"]) >= 0.0:
			e3["fade"] = float(e3["fade"]) + delta
			if float(e3["fade"]) >= ZONE_FADE:
				gone.append(id)
	for id in gone:
		zones.erase(id)


func active_zone_ids() -> Array:
	var out: Array = []
	for id in zones:
		if float((zones[id] as Dictionary)["fade"]) < 0.0:
			out.append(id)
	return out


# Hostile = cast by an enemy and aimed at the viewer's team. Falls back to `side` when the caster is unknown.
func is_hostile(z: Dictionary) -> bool:
	var side: String = str(z.get("side", ""))
	if side == "":
		var owner = arena._unit(str(z.get("owner_id", "")))
		if owner != null:
			side = str(owner.side)
	return arena._rel(side) == "enemy" and str(z.get("affects", "enemy")) == "enemy"


func zone_color(z: Dictionary) -> Color:
	var t: String = str(z.get("type", ""))
	if type_colors.has(t):
		return type_colors[t]
	var vfx_id: String = str(z.get("vfx", ""))
	if vfx_id != "":
		var lib = arena.get_vfx_library()
		var pid: String = str(lib.identity_profile_id(str(z.get("family", _unit_family(str(z.get("owner_id", ""))))), vfx_id))
		if pid != "" and type_colors.has(lib.profile_type(pid)):
			return type_colors[lib.profile_type(pid)]
	var ut := _unit_type(str(z.get("owner_id", "")))
	if type_colors.has(ut):
		return type_colors[ut]
	var side: String = str(z.get("side", ""))
	return arena._side_color(side) if side != "" else DEFAULT_ZONE_COLOR


# Below units and above ultimate warnings. Dangerous zones come last so they stay on top.
func draw_zones(ci: CanvasItem, now: float) -> void:
	zone_draws = []
	if zones.is_empty():
		return
	var low := _low()
	var crowded := low or zones.size() >= 3
	var order: Array = zones.keys()
	order.sort_custom(func(a, b) -> bool:
		var ha := is_hostile((zones[a] as Dictionary)["data"])
		var hb := is_hostile((zones[b] as Dictionary)["data"])
		if ha != hb:
			return hb
		return str(a) < str(b))
	for id in order:
		var e: Dictionary = zones[id]
		var z: Dictionary = e["data"]
		var center: Vector2 = _disp(vec(z.get("position", Vector2.ZERO)))
		var r: float = maxf(8.0, float(z.get("radius", 60.0)))
		var hostile := is_hostile(z)
		var col := zone_color(z)
		var a := 1.0
		if float(e["fade"]) >= 0.0:
			a = clampf(1.0 - float(e["fade"]) / ZONE_FADE, 0.0, 1.0)
		var grow: float = clampf(float(e.get("age", 1.0)) / 0.2, 0.0, 1.0)
		var rr := r * (0.6 + 0.4 * grow)
		var pulse := 0.5 + 0.5 * sin(now * (7.0 if hostile else 4.0) + float(str(id).hash() % 17))
		# Soft fill, slightly deeper inside.
		ci.draw_circle(center, rr, Color(col, (0.17 if hostile else 0.1) * a * (0.75 if crowded else 1.0)))
		if not crowded:
			ci.draw_circle(center, rr * 0.62, Color(col, (0.09 if hostile else 0.05) * a))
		# Pulsing rim.
		var rim_w := 3.6 if hostile else 2.2
		ci.draw_arc(center, rr, 0.0, TAU, 24 if crowded else 48, Color(col.lightened(0.15), (0.6 + 0.35 * pulse) * a), rim_w + pulse * (1.2 if hostile else 0.6), true)
		if hostile:
			# Danger: a rotating dashed ring outside.
			var segs := 8 if crowded else 12
			var spin := fmod(now * 1.6, TAU)
			for k in segs:
				var a0 := spin + TAU * float(k) / float(segs)
				ci.draw_arc(center, rr + 5.0, a0, a0 + TAU / float(segs) * 0.5, 3, Color(HAZARD_EDGE, 0.85 * a), 2.2, true)
		# Time left: an inner arc shrinking clockwise from the top.
		var frac := clampf(float(e["time_left"]) / maxf(0.1, float(e["duration"])), 0.0, 1.0)
		if frac > 0.0:
			ci.draw_arc(center, maxf(4.0, rr - 5.0), -PI * 0.5, -PI * 0.5 + TAU * frac, 18 if crowded else 32, Color(1, 1, 1, 0.45 * a), 1.6, false)
		var decor := not crowded
		if decor:
			# Decorative motes; skipped in low-effect mode.
			for k in 4:
				var ang := now * 0.8 + TAU * float(k) / 4.0
				var q := center + Vector2(cos(ang), sin(ang)) * rr * 0.55 + Vector2(0, -fmod(now * 12.0 + float(k) * 7.0, 14.0))
				ci.draw_circle(q, 2.2, Color(col.lightened(0.3), 0.55 * a))
		zone_draws.append({"id": str(id), "center": center, "radius": rr, "hostile": hostile, "color": col, "alpha": a, "decor": decor,
			"time_frac": frac})
