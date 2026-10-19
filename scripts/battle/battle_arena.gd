extends RefCounted

# 战场几何：边界、矩形障碍、出生点；提供移动碰撞、视线与绕行路点。
const EPSILON := 0.01
# 绕行路点相对障碍外扩的额外距离（像素），让单位绕开角落而不是贴边卡住。
const CORNER_MARGIN := 6.0

var size: Vector2 = Vector2(480, 576)
var tile: int = 32
var spawns: Dictionary = {}          # side -> Vector2
var obstacles: Array[Rect2] = []


func setup(arena_cfg: Dictionary) -> void:
	var s: Variant = arena_cfg.get("size", [480, 576])
	if s is Array and (s as Array).size() >= 2:
		size = Vector2(float(s[0]), float(s[1]))
	tile = int(arena_cfg.get("tile", 32))
	spawns.clear()
	var sp: Variant = arena_cfg.get("spawns", {})
	if sp is Dictionary:
		for side in (sp as Dictionary).keys():
			var v: Variant = (sp as Dictionary)[side]
			if v is Array and (v as Array).size() >= 2:
				spawns[String(side)] = Vector2(float(v[0]), float(v[1]))
	obstacles.clear()
	var obs: Variant = arena_cfg.get("obstacles", [])
	if obs is Array:
		for o in obs:
			if not o is Dictionary:
				continue
			var r: Variant = (o as Dictionary).get("rect", [])
			if r is Array and (r as Array).size() >= 4:
				obstacles.append(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])))


func spawn_point(side: String) -> Vector2:
	if spawns.has(side):
		return spawns[side]
	return size * 0.5


func clamp_to_bounds(p: Vector2, radius: float) -> Vector2:
	return Vector2(clampf(p.x, radius, maxf(radius, size.x - radius)), clampf(p.y, radius, maxf(radius, size.y - radius)))


func is_inside_obstacle(p: Vector2) -> bool:
	for r in obstacles:
		if r.has_point(p):
			return true
	return false


func _circle_overlaps_rect(p: Vector2, radius: float, r: Rect2) -> bool:
	var closest := Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
	return closest.distance_squared_to(p) < radius * radius


func _overlaps_any_obstacle(p: Vector2, radius: float) -> bool:
	for r in obstacles:
		if _circle_overlaps_rect(p, radius, r):
			return true
	return false


# 圆是否越界或与障碍重叠。
func is_blocked(p: Vector2, radius: float) -> bool:
	if p.x < radius or p.y < radius or p.x > size.x - radius or p.y > size.y - radius:
		return true
	return _overlaps_any_obstacle(p, radius)


# 把已重叠的圆推出障碍并夹回边界内。
func push_out(p: Vector2, radius: float) -> Vector2:
	var q := clamp_to_bounds(p, radius)
	for r in obstacles:
		if not _circle_overlaps_rect(q, radius, r):
			continue
		var closest := Vector2(clampf(q.x, r.position.x, r.end.x), clampf(q.y, r.position.y, r.end.y))
		var diff := q - closest
		if diff.length_squared() > 0.000001:
			q = closest + diff.normalized() * (radius + EPSILON)
		else:
			# 圆心在矩形内部：推向最近的一条边
			var left := q.x - r.position.x
			var right := r.end.x - q.x
			var top := q.y - r.position.y
			var bottom := r.end.y - q.y
			var m := minf(minf(left, right), minf(top, bottom))
			if m == left:
				q.x = r.position.x - radius - EPSILON
			elif m == right:
				q.x = r.end.x + radius + EPSILON
			elif m == top:
				q.y = r.position.y - radius - EPSILON
			else:
				q.y = r.end.y + radius + EPSILON
		q = clamp_to_bounds(q, radius)
	return q


# 从 from 移向 to：分轴推进实现沿障碍滑动，大位移拆成子步防止穿透。
func resolve_move(from: Vector2, to: Vector2, radius: float) -> Vector2:
	var p := push_out(from, radius)
	var delta := to - from
	var length := delta.length()
	if length < 0.000001:
		return p
	var steps := maxi(1, int(ceil(length / maxf(radius * 0.5, 1.0))))
	var step_v := delta / float(steps)
	for i in steps:
		var nx := clamp_to_bounds(Vector2(p.x + step_v.x, p.y), radius)
		if not _overlaps_any_obstacle(nx, radius):
			p = nx
		var ny := clamp_to_bounds(Vector2(p.x, p.y + step_v.y), radius)
		if not _overlaps_any_obstacle(ny, radius):
			p = ny
	return p


# 线段 a→b 进入矩形的参数 t（0..1），不相交返回 -1。擦边不算相交。
static func segment_enter_t(a: Vector2, b: Vector2, r: Rect2) -> float:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for axis in 2:
		var p0: float = a[axis]
		var dd: float = d[axis]
		var lo: float = r.position[axis]
		var hi: float = r.end[axis]
		if absf(dd) < 0.000001:
			if p0 <= lo or p0 >= hi:
				return -1.0
		else:
			var ta := (lo - p0) / dd
			var tb := (hi - p0) / dd
			if ta > tb:
				var tmp := ta
				ta = tb
				tb = tmp
			t0 = maxf(t0, ta)
			t1 = minf(t1, tb)
			if t0 >= t1:
				return -1.0
	return t0


# a、b 之间是否无障碍遮挡；margin 为把障碍外扩的距离（如投射物半径）。
func has_line_of_sight(a: Vector2, b: Vector2, margin: float = 0.0) -> bool:
	for r in obstacles:
		if segment_enter_t(a, b, r.grow(margin)) >= 0.0:
			return false
	return true


# 线段与矩形的最近距离（相交为 0）。
static func segment_rect_distance(a: Vector2, b: Vector2, r: Rect2) -> float:
	if r.has_point(a) or segment_enter_t(a, b, r) >= 0.0:
		return 0.0
	var corners: Array[Vector2] = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	var best := INF
	for i in 4:
		var c0: Vector2 = corners[i]
		var c1: Vector2 = corners[(i + 1) % 4]
		best = minf(best, c0.distance_to(Geometry2D.get_closest_point_to_segment(c0, a, b)))
		best = minf(best, a.distance_to(Geometry2D.get_closest_point_to_segment(a, c0, c1)))
		best = minf(best, b.distance_to(Geometry2D.get_closest_point_to_segment(b, c0, c1)))
	return best


# 半径为 radius 的圆沿 a→b 直线移动是否不碰任何障碍（留 0.5 像素容差）。
func is_path_clear(a: Vector2, b: Vector2, radius: float) -> bool:
	for r in obstacles:
		if segment_rect_distance(a, b, r) < radius - 0.5:
			return false
	return true


# 半径为 radius 的单位从 from 去 to 的下一个路点：直线畅通则返回 to；
# 否则在"起点 + 终点 + 各障碍外扩角点"组成的可见图上求最短路，返回路径上的下一个点。
# 每 tick 重算也稳定（沿最短路前进时最短路不变），两个单位互相接近时会汇合而不是绕圈。
func next_waypoint(from: Vector2, to: Vector2, radius: float) -> Vector2:
	if is_path_clear(from, to, radius):
		return to
	var nodes: Array[Vector2] = [from, to]
	for r in obstacles:
		var g := r.grow(radius + CORNER_MARGIN)
		for c0 in [g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y)]:
			var c := clamp_to_bounds(c0, radius)
			if c.distance_to(from) < 2.0 or _overlaps_any_obstacle(c, radius):
				continue
			nodes.append(c)
	var n := nodes.size()
	var dist: Array[float] = []
	var prev: Array[int] = []
	var done: Array[bool] = []
	for i in n:
		dist.append(INF)
		prev.append(-1)
		done.append(false)
	dist[0] = 0.0
	for _iter in n:
		var u := -1
		for i in n:
			if not done[i] and (u < 0 or dist[i] < dist[u]):
				u = i
		if u < 0 or dist[u] == INF:
			break
		done[u] = true
		if u == 1:
			break
		for v in n:
			if done[v] or v == u:
				continue
			var nd: float = dist[u] + nodes[u].distance_to(nodes[v])
			if nd < dist[v] and is_path_clear(nodes[u], nodes[v], radius):
				dist[v] = nd
				prev[v] = u
	if prev[1] < 0:
		# 不可达（理论上不会发生）：退回最近的角点
		var best := to
		var best_d := INF
		for i in range(2, n):
			var d := from.distance_to(nodes[i])
			if d < best_d:
				best_d = d
				best = nodes[i]
		return best
	var step_i := 1
	while prev[step_i] != 0:
		step_i = prev[step_i]
	return nodes[step_i]
