extends RefCounted

# Shapes of signature moves and lasting effects: rings, lanes, beams, eruptions and star or funnel sites. Pure functions, used
# for hits here and for drawing in the views, so both always agree.


static func ring_pulse_radius(pulse_index: int, band: float = 0.0) -> float:
	if band > 0.0:
		return 66.0 + float(pulse_index) * 32.0
	return 42.0 + float(pulse_index) * 24.0


static func lane_strike_count(move: Dictionary) -> int:
	return clampi(int(move.get("pulse_count", 3)), 1, 5)


static func lane_strike_center(origin: Vector2, direction: Vector2, length: float, index: int, count: int) -> Vector2:
	return origin + direction * length * ((float(index) + 0.5) / float(count))


static func lane_strike_radius(width: float) -> float:
	return clampf(width * 0.5, 30.0, 54.0)


static func breath_geometry(effect: Dictionary, bounds: Vector2) -> Dictionary:
	var axis := Vector2(effect["direction"])
	var mouth := (Vector2(effect["origin"]) + axis * float(effect["mouth_offset"])).clamp(Vector2.ZERO, bounds)
	var growth := smoothstep(0.0, float(effect["interval"]), float(effect["age"]))
	var length := float(effect["length"]) * lerpf(0.17, 1.0, growth)
	var segment := beam_segment(mouth, axis, length, 0.0, bounds)
	return {"shape": "cone", "origin": mouth, "center": mouth, "direction": axis,
		"length": segment["length"], "half_angle": effect["half_angle"]}


static func wave_shadowed(origin: Vector2, point: Vector2, covers: Array) -> bool:
	var axis := origin.direction_to(point)
	for cover: Dictionary in covers:
		var offset: Vector2 = Vector2(cover["center"]) - origin
		var along := offset.dot(axis)
		if along > 0.0 and along < origin.distance_to(point) and absf(offset.cross(axis)) < float(cover["radius"]) * 0.8:
			return true
	return false


static func spore_sites(center: Vector2, direction: Vector2, bounds: Vector2) -> PackedVector2Array:
	var margin := Vector2.ONE * 59.0
	var inner := center.clamp(margin, bounds - margin)
	var axis := direction.normalized() if not direction.is_zero_approx() else Vector2.UP
	var across := axis.orthogonal()
	return PackedVector2Array([inner, inner + axis * 34.0 + across * 32.0, inner + axis * 34.0 - across * 32.0,
		inner - axis * 30.0 + across * 34.0, inner - axis * 30.0 - across * 34.0])


static func tether_point(from: Vector2, to: Vector2, effect: Dictionary, t: float) -> Vector2:
	var tension := smoothstep(0.05, 0.88, float(effect["age"]) / float(effect["duration"]))
	return from.lerp(to, t) + from.direction_to(to).orthogonal() * sin(t * PI) * lerpf(19.0, 1.0, tension)


static func beam_geometry(effect: Dictionary) -> Dictionary:
	var origin := Vector2(effect["origin"])
	var direction := Vector2(effect["direction"])
	var length := float(effect["length"])
	if beam_guarded(effect):
		var contact := Vector2(effect["clash_point"]) - origin
		if contact.length_squared() > 0.001:
			direction = contact.normalized()
		length = contact.length()
	return {"shape": "line", "origin": origin, "direction": direction,
		"length": length, "width": float(effect["width"]), "guarded": beam_guarded(effect)}


static func beam_visible(effect: Dictionary, move: Dictionary) -> bool:
	var burst := float(move.get("beam_burst_seconds", 0.0))
	if burst <= 0.0 or beam_guarded(effect):
		return true
	return effect.has("last_beam_pulse") and float(effect["age"]) - float(effect["last_beam_pulse"]) <= burst


static func beam_paths(lane: Dictionary, move: Dictionary, arena_size: Vector2) -> Array[Dictionary]:
	# All rays are returned in simulation space, so the renderer and hits follow the same route.
	var origin := Vector2(lane["origin"])
	var dir := Vector2(lane["direction"])
	var length := float(lane["length"])
	var width := float(lane["width"])
	if bool(lane.get("guarded", false)):
		return [lane]
	var paths: Array[Dictionary] = []
	match String(move.get("beam_layout", "")):
		"twin":
			var offset := dir.orthogonal() * width * 0.25
			for start in [origin - offset, origin + offset]:
				paths.append(beam_segment(start, dir, length, width * 0.43, arena_size))
		"fan":
			for degrees in [-12.0, 0.0, 12.0]:
				paths.append(beam_segment(origin, dir.rotated(deg_to_rad(degrees)), length, width * 0.39, arena_size))
		"segmented":
			var length_in_arena := float(beam_segment(origin, dir, length, width, arena_size)["length"])
			for i in 3:
				var start := origin + dir * (length_in_arena * 0.36 * float(i))
				var ray := beam_segment(start, dir, length_in_arena * (0.28 if i == 2 else 0.25), width, arena_size)
				ray["hard_ends"] = true
				paths.append(ray)
		"bounce":
			var first := beam_segment(origin, dir, length, width, arena_size)
			paths.append(first)
			if float(first["length"]) < length - 1.0:
				var edge := origin + dir * float(first["length"])
				var reflected := dir
				if edge.x < 0.25 or edge.x > arena_size.x - 0.25:
					reflected.x = -reflected.x
				if edge.y < 0.25 or edge.y > arena_size.y - 0.25:
					reflected.y = -reflected.y
				var remaining := length - float(first["length"]) + float(move.get("beam_bounce_reach", 0.0))
				paths.append(beam_segment(edge, reflected, remaining, width, arena_size))
		_:
			paths.append(beam_segment(origin, dir, length, width, arena_size))
	return paths


static func beam_segment(origin: Vector2, direction: Vector2, length: float, width: float, bounds: Vector2) -> Dictionary:
	var x := INF if absf(direction.x) < 0.0001 else ((bounds.x if direction.x > 0.0 else 0.0) - origin.x) / direction.x
	var y := INF if absf(direction.y) < 0.0001 else ((bounds.y if direction.y > 0.0 else 0.0) - origin.y) / direction.y
	return {"shape": "line", "origin": origin, "direction": direction, "length": maxf(0.0, minf(length, minf(x, y))), "width": width}


static func beams_reach(sim, paths: Array[Dictionary], target_pos: Vector2, radius: float) -> bool:
	for path in paths:
		if bool(path.get("hard_ends", false)):
			var along := (target_pos - Vector2(path["origin"])).dot(Vector2(path["direction"]))
			if along < -radius or along > float(path["length"]) + radius:
				continue
		if float(path["length"]) > 0.01 and sim.telegraph_depth(path, target_pos, radius) > 0.0:
			return true
	return false


static func eruption_radius(index: int) -> float:
	return 38.0 if index == 0 else 32.0


static func eruption_site(effect: Dictionary, index: int, bounds: Vector2) -> Vector2:
	var center: Vector2 = effect["center"]
	if index == 0:
		return center
	var axis: Vector2 = Vector2(effect["direction"]).rotated(PI * 0.25 + float(index - 1) * PI * 0.5)
	return (center + axis * (float(effect["radius"]) * 0.52)).clamp(Vector2.ZERO, bounds)


static func wish_star_sites(center: Vector2, radius: float, star_radius: float) -> PackedVector2Array:
	var sites := PackedVector2Array([center])
	for i in 4:
		sites.append(center + Vector2.from_angle(float(i) * PI * 0.5) * (radius - star_radius))
	return sites


static func wind_funnel_sites(center: Vector2, radius: float, move: Dictionary, age: float) -> PackedVector2Array:
	var sites := PackedVector2Array()
	var count := int(move["wind_funnels"])
	for i in count:
		var angle := TAU * float(i) / float(count) + age * 1.10
		var offset := (radius - float(move["funnel_radius"])) * (0.85 + 0.13 * sin(age * 5.4 + float(i) * 1.7))
		sites.append(center + Vector2.from_angle(angle) * offset)
	return sites


static func inside_sites(sites: PackedVector2Array, point: Vector2, radius: float) -> bool:
	for site in sites:
		if site.distance_squared_to(point) <= radius * radius:
			return true
	return false


static func delayed_pulse_radius(move: Dictionary, radius: float, index: int) -> float:
	return maxf(20.0, radius + float(move.get("pulse_radius_growth", 0.0)) * index)


static func beam_guarded(effect: Dictionary) -> bool:
	return float(effect.get("guard_until", 0.0)) > float(effect.get("age", 0.0))


static func vec(v: Variant) -> Vector2:
	if v is Vector2: return v
	if v is Array and v.size() >= 2: return Vector2(float(v[0]), float(v[1]))
	if v is Dictionary: return Vector2(float(v.get("x", 0.0)), float(v.get("y", 0.0)))
	return Vector2.ZERO
