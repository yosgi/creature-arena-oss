extends RefCounted

# 战场几何（v3）：只有边界约束与出生点。固定障碍已移除（木桶不参与移动碰撞），
# 因此没有绕障寻路，视线恒为真。
const EPSILON := 0.01

var size: Vector2 = Vector2(480, 576)
var tile: int = 32
var spawns: Dictionary = {}          # side -> Vector2（1v1 的 spawns 与 2v2 的 spawns_2v2 合并，席位 id 不重叠）
var partner_spawn_offset: Vector2 = Vector2.ZERO
# 画面上方（B 队 / opponent）的席位：伙伴偏移旋转 180°。由 sim 按队伍设置；缺省只有 opponent。
# 涨潮时场地四边各缩进多少（gym_rules.gd）；平时恒为零。只收紧伙伴站的地方，子弹照样飞得过去。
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


# 伙伴入场点：主战出生点 + 偏移；上方队伍（opponent / B 队席位）偏移旋转 180°（与视角翻转对称）。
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


# 圆是否越界。
func is_blocked(p: Vector2, radius: float) -> bool:
	return p.x < radius or p.y < radius or p.x > size.x - radius or p.y > size.y - radius


# 夹回边界内（保留旧名，供调用方统一使用）。
func push_out(p: Vector2, radius: float) -> Vector2:
	return clamp_to_bounds(p, radius)


# 从 from 移向 to：只受边界约束。
func resolve_move(_from: Vector2, to: Vector2, radius: float) -> Vector2:
	return clamp_unit(to, radius)


# 无障碍：视线恒为真（保留接口供调用方使用）。
func has_line_of_sight(_a: Vector2, _b: Vector2, _margin: float = 0.0) -> bool:
	return true
