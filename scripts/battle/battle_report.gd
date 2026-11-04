extends RefCounted

# Public, bounded counters, not an event journal. Updated only by authoritative
# simulation events. Survives JSON snapshots/reconnects and never touches RNG.
const METRICS := ["damage", "healing", "received", "received_healing", "periodic_damage", "signature_damage", "casts", "attempts", "hit_casts", "cancelled"]
const MAX_TRACKED_CASTS := 64
var available := true
var rows: Dictionary = {}
var seats: Dictionary = {}
var casts: Dictionary = {}

func setup(units: Dictionary, sides: Array) -> void:
	rows.clear()
	seats.clear()
	casts.clear()
	available = true
	for uid in units:
		var row := {}
		for metric in METRICS:
			row[metric] = 0
		rows[str(uid)] = row
	for side in sides:
		seats[str(side)] = {"cards": 0, "evolutions": 0}

func record(type: String, ev: Dictionary, config) -> void:
	var src := str(ev.get("source_id", ""))
	var uid := str(ev.get("unit_id", ""))
	var side := str(ev.get("side", ""))
	var amount := maxi(0, int(ev.get("amount", 0)))
	match type:
		"damage":
			_add(str(ev.get("target_id", "")), "received", amount)
			_add(src, "damage", amount)
			if bool(ev.get("periodic", false)):
				_add(src, "periodic_damage", amount)
			var mid := str(ev.get("move_id", ""))
			if str(config.move(mid).get("kind", "")) == "signature":
				_add(src, "signature_damage", amount)
				var cast: Dictionary = casts.get(str(ev.get("signature_cast_id", "")), {})
				if amount > 0 and str(cast.get("unit_id", "")) == src and str(cast.get("move_id", "")) == mid and bool(cast.get("offensive", false)) and not bool(cast.get("hit", false)):
					cast["hit"] = true
					_add(src, "hit_casts", 1)
		"heal":
			_add(src, "healing", amount) # Unknown/terrain sources are not credited to the recipient.
			_add(uid, "received_healing", amount)
		"signature_telegraph":
			_add(uid, "casts", 1)
			var move := str(ev.get("move_id", ""))
			var mv: Dictionary = config.move(move)
			var offensive := float(mv.get("power", 0.0)) > 0.0 and str(mv.get("ultimate_pattern", "")) not in ["healing", "rage"]
			if offensive:
				_add(uid, "attempts", 1)
			while casts.size() >= MAX_TRACKED_CASTS:
				casts.erase(casts.keys()[0])
			casts[str(ev.get("telegraph_id", ""))] = {"unit_id": uid, "move_id": move, "offensive": offensive, "hit": false}
		"signature_cancelled":
			_add(uid, "cancelled", 1)
		"card_played":
			if seats.has(side) and not bool(ev.get("auto", false)):
				seats[side]["cards"] += 1
		"evolved":
			if seats.has(side):
				seats[side]["evolutions"] += 1

func _add(uid: String, metric: String, amount: int) -> void:
	if rows.has(uid):
		rows[uid][metric] += amount

func summary() -> Dictionary:
	return {"available": available, "units": rows, "seats": seats}

func snapshot() -> Dictionary:
	return {"available": available, "units": rows.duplicate(true), "seats": seats.duplicate(true), "casts": casts.duplicate(true)}

func restore(value: Variant, units: Dictionary, sides: Array) -> void:
	setup(units, sides)
	available = value is Dictionary and bool(value.get("available", false))
	if not available:
		return
	var source: Dictionary = value.get("units", {}) if value.get("units", {}) is Dictionary else {}
	for uid in rows:
		var row: Variant = source.get(uid, {})
		if row is Dictionary:
			for metric in METRICS:
				rows[uid][metric] = maxi(0, int(row.get(metric, 0)))
			rows[uid]["hit_casts"] = mini(rows[uid]["hit_casts"], rows[uid]["attempts"])
	var saved_seats: Variant = value.get("seats", {})
	if saved_seats is Dictionary:
		for side in seats:
			var seat: Variant = saved_seats.get(side, {})
			if seat is Dictionary:
				for key in ["cards", "evolutions"]:
					seats[side][key] = maxi(0, int(seat.get(key, 0)))
	var saved_casts: Variant = value.get("casts", {})
	if saved_casts is Dictionary:
		for id in saved_casts:
			if casts.size() >= MAX_TRACKED_CASTS:
				break
			var cast: Variant = saved_casts[id]
			if cast is Dictionary and rows.has(str(cast.get("unit_id", ""))):
				casts[str(id)] = {"unit_id": str(cast.unit_id), "move_id": str(cast.get("move_id", "")), "offensive": bool(cast.get("offensive", false)), "hit": bool(cast.get("hit", false))}
