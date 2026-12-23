extends RefCounted

# Ranks teams of three unlocked families, in order, against three known opponents: first by the number of type advantages,
# then by total base stats, then by how good the matchups are. Works on data only and shows nothing.

const TEAM_SIZE := 3
const ORDERS := [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
const BASE_STATS_PATH := "res://data/base_stat_totals.json"

static var _base_totals: Dictionary = {}


static func ranked_teams(content, unlocked: Array, enemies: Array, config, enemy_stage: int = 1) -> Array:
	if enemies.size() != TEAM_SIZE:
		return []
	if _base_totals.is_empty():
		var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(BASE_STATS_PATH))
		if doc is Dictionary:
			_base_totals = doc.get("totals", {})
	var opponents: Array[Dictionary] = []
	for enemy in enemies:
		var stages: Array = content.forms_of_family(str(enemy))
		var form_id: String = content.form_for(str(enemy), clampi(enemy_stage, 1, maxi(1, stages.size())))
		opponents.append(content.form(form_id))
	var eligible: Array = content.adventure_families_from(unlocked)
	eligible.sort()
	var pool: Array[Dictionary] = []
	for raw in eligible:
		var family := str(raw)
		var form_id: String = content.team_form(family)
		var form: Dictionary = content.form(form_id)
		if form.is_empty() or (not pool.is_empty() and pool.back()["family"] == family):
			continue
		var matches: Array[Vector2i] = []
		for foe in opponents:
			matches.append(_matchup(form, foe, config))
		pool.append({"family": family, "stats": int(_base_totals.get(form_id, 0)), "matches": matches})

	# One best assignment per group of three. If the roster only has three
	# members, offer all six orders so the player can still change the lead.
	var order_keys: Array[Vector4i] = []
	var teams: Array = []
	for a in range(pool.size() - 2):
		for b in range(a + 1, pool.size() - 1):
			for c in range(b + 1, pool.size()):
				var group := [pool[a], pool[b], pool[c]]
				var stats: int = pool[a]["stats"] + pool[b]["stats"] + pool[c]["stats"]
				var best := Vector2i(-1, 0)
				var best_order: Array = []
				for order in ORDERS:
					var match_score: Vector2i = group[order[0]]["matches"][0] + group[order[1]]["matches"][1] + group[order[2]]["matches"][2]
					if pool.size() == TEAM_SIZE:
						_add_ranked_team(teams, order_keys, group, order, stats, match_score)
					if match_score.x > best.x or (match_score.x == best.x and match_score.y > best.y):
						best = match_score
						best_order = order
				if pool.size() > TEAM_SIZE:
					_add_ranked_team(teams, order_keys, group, best_order, stats, best)
	order_keys.sort()
	return order_keys.map(func(key: Vector4i) -> Array: return teams[key.w])


static func _add_ranked_team(teams: Array, order_keys: Array[Vector4i], group: Array, order: Array, stats: int, score: Vector2i) -> void:
	# Native vector sorting compares each component in order.
	order_keys.append(Vector4i(-score.x, -stats, -score.y, teams.size()))
	teams.append([group[order[0]]["family"], group[order[1]]["family"], group[order[2]]["family"]])


static func _matchup(own: Dictionary, foe: Dictionary, config) -> Vector2i:
	if foe.is_empty():
		return Vector2i.ZERO
	var attack := 0.0
	var danger := 0.0
	for type in _types(own):
		attack = maxf(attack, config.type_damage_multiplier(type, str(foe.get("type", "")), str(foe.get("secondary_type", ""))))
	for type in _types(foe):
		danger = maxf(danger, config.type_damage_multiplier(type, str(own.get("type", "")), str(own.get("secondary_type", ""))))
	var quality := (80 if danger <= 1.0 else 0) + roundi((attack - danger) * 100.0)
	return Vector2i(int(attack > 1.0), quality)


static func _types(form: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key in ["type", "secondary_type"]:
		var value := str(form.get(key, ""))
		if value != "" and not result.has(value):
			result.append(value)
	return result
