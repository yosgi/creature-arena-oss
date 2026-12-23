extends RefCounted

# Arena geometry: borders and spawn points. There are no fixed obstacles and barrels do not block movement, so there is
# no pathfinding and line of sight is always clear.
const EPSILON := 0.01

var size: Vector2 = Vector2(480, 576)
var tile: int = 32
var spawns: Dictionary = {}  # side -> Vector2; holds both `spawns` (1v1) and `spawns_2v2`, whose side ids do not overlap
var partner_spawn_offset: Vector2 = Vector2.ZERO
# How far the tide pushes in each edge (gym_rules.gd), normally zero. It limits where units stand, not projectiles.
var inset: Vector2 = Vector2.ZERO
var flipped_sides: Dictionary = {"opponent": true}


func setup(arena_cfg: Dictionary) -> void:
	var s: Variant = arena_cfg.get("size", [480, 576])
	if s is Array and (s as Array).size() >= 2:
		size = Vector2(float(s[0]), float(s[1]))
	tile = int(arena_cfg.get("tile", 32))
	spawns.clear()
	for key in ["spawns", "spawns_2v2"]:
		var sp: Variant = arena_cfg.get(key, {})
		if sp is Dictionary:
			for side in (sp as Dictionary).keys():
				var v: Variant = (sp as Dictionary)[side]
				if v is Array and (v as Array).size() >= 2 and not spawns.has(String(side)):
					spawns[String(side)] = Vector2(float(v[0]), float(v[1]))
	var off: Variant = arena_cfg.get("partner_spawn_offset", [0, 0])
	if off is Array and (off as Array).size() >= 2:
		partner_spawn_offset = Vector2(float(off[0]), float(off[1]))


func spawn_point(side: String) -> Vector2:
	if spawns.has(side):
		return spawns[side]
	return size * 0.5


# Partner spawn: the side's spawn point + offset, rotated 180 degrees for the team at the top (sides flipped by the sim).
func partner_spawn_point(side: String) -> Vector2:
	var off := -partner_spawn_offset if bool(flipped_sides.get(side, false)) else partner_spawn_offset
	return spawn_point(side) + off


func set_side_flipped(side: String, flipped: bool) -> void:
	flipped_sides[side] = flipped


func clamp_to_bounds(p: Vector2, radius: float) -> Vector2:
	if inset != Vector2.ZERO:
		var low := inset + Vector2(radius, radius)
		return p.clamp(low, (size - low).max(low))
	return Vector2(clampf(p.x, radius, maxf(radius, size.x - radius)), clampf(p.y, radius, maxf(radius, size.y - radius)))


func clamp_unit(p: Vector2, radius: float, padding: float = 0.0) -> Vector2:
	return clamp_to_bounds(p, radius * 2.0 + padding)


func is_unit_blocked(p: Vector2, radius: float) -> bool:
	return not is_inside(p, radius * 2.0) or (inset != Vector2.ZERO and clamp_unit(p, radius) != p)


func is_inside(p: Vector2, margin: float = 0.0) -> bool:
	return p.x >= margin and p.y >= margin and p.x <= size.x - margin and p.y <= size.y - margin


# Whether the circle crosses the border.
func is_blocked(p: Vector2, radius: float) -> bool:
	return p.x < radius or p.y < radius or p.x > size.x - radius or p.y > size.y - radius


# Clamps back inside the border.
func push_out(p: Vector2, radius: float) -> Vector2:
	return clamp_to_bounds(p, radius)


# Moves from `from` to `to`, limited only by the border.
func resolve_move(_from: Vector2, to: Vector2, radius: float) -> Vector2:
	return clamp_unit(to, radius)


# Always clear; kept so that callers need not know there are no obstacles.
func has_line_of_sight(_a: Vector2, _b: Vector2, _margin: float = 0.0) -> bool:
	return true
