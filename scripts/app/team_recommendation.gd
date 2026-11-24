extends RefCounted

# Assign one distinct unlocked family to each opponent, using the same dual-type
# chart as combat. An advantage on attack and avoiding a weakness both count.
static func recommend(content, unlocked: Array, enemies: Array, config, current: Array = []) -> Array:
	if enemies.size() != 3:
		return []
	var states: Dictionary = {0: {"score": 0, "team": ["", "", ""]}}
	for raw in unlocked:
		var family := str(raw)
		var own: Dictionary = content.form(content.team_form(family))
		if own.is_empty():
			continue
		var next_states := states.duplicate(true)
		for mask in states:
			var prior: Dictionary = states[mask]
			for slot in 3:
				var bit := 1 << slot
				if int(mask) & bit:
					continue
				var foe: Dictionary = content.form(content.team_form(str(enemies[slot])))
				var score := matchup_score(own, foe, config)
				if slot < current.size() and family == str(current[slot]):
					score += 1
				var new_mask: int = int(mask) | bit
				var total: int = int(prior["score"]) + score
				if not next_states.has(new_mask) or total > int(next_states[new_mask]["score"]):
					var team: Array = (prior["team"] as Array).duplicate()
					team[slot] = family
					next_states[new_mask] = {"score": total, "team": team}
		states = next_states
	return (states[7]["team"] as Array).duplicate() if states.has(7) else []


static func matchup_score(own: Dictionary, foe: Dictionary, config) -> int:
	if foe.is_empty():
		return 0
	var own_types := _types(own)
	var foe_types := _types(foe)
	var attack := 0.0
	var danger := 0.0
	for type in own_types:
		attack = maxf(attack, config.type_multiplier(type, str(foe.get("type", "")), str(foe.get("secondary_type", ""))))
	for type in foe_types:
		danger = maxf(danger, config.type_multiplier(type, str(own.get("type", "")), str(own.get("secondary_type", ""))))
	var score := 0
	# First maximize the number of opponent slots with a favorable or safe match.
	if attack > 1.0 or danger <= 1.0:
		score += 1000
	if attack > 1.0:
		score += 100
	if danger <= 1.0:
		score += 80
	score += roundi(attack * 10.0) - roundi(danger * 10.0)
	return score


static func _types(form: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for key in ["type", "secondary_type"]:
		var value := str(form.get(key, ""))
		if value != "" and not result.has(value):
			result.append(value)
	return result
