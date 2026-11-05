extends RefCounted

# Presentation-only awards from effective HP counters. No RNG, combat rules,
# persistence or textures. Stable IDs break ties identically for both allies.
const WEIGHTS := {"damage": 0.5, "healing": 0.3, "received": 0.2}

static func select(rows: Array) -> Dictionary:
	var ordered := rows.duplicate()
	ordered.sort_custom(func(a, b): return str(a.unit_id) < str(b.unit_id))
	var totals := {"damage": 0, "healing": 0, "received": 0}
	for row in ordered:
		for metric in WEIGHTS:
			totals[metric] += maxi(0, int(row.get(metric, 0)))
	if totals.damage + totals.healing + totals.received <= 0:
		return {}
	var mvp := ""
	var best_score := -1.0
	var leaders := {}
	for metric in WEIGHTS:
		var best := 0
		for row in ordered:
			var value := maxi(0, int(row.get(metric, 0)))
			if value > best:
				best = value
				leaders[metric] = {"unit_id": str(row.unit_id), "amount": value}
	for row in ordered:
		var score := 0.0
		for metric in WEIGHTS:
			if int(totals[metric]) > 0:
				score += float(WEIGHTS[metric]) * float(maxi(0, int(row.get(metric, 0)))) / float(totals[metric])
		if score > best_score + 0.000001:
			best_score = score
			mvp = str(row.unit_id)
	return {"mvp": mvp, "score": best_score, "leaders": leaders}
