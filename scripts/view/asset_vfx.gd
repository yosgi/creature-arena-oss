extends RefCounted

# Compact game atlases: 47 spell animations, 10 Foozle animations, neutral hits and
# status loops. Raw source packs are deliberately not copied into the project.
const CATALOG := "res://assets/effects/layered/catalog.json"
const SHEETS := {
	"spell": "res://assets/effects/layered/spell_atlas.png",
	"foozle": "res://assets/effects/layered/foozle_atlas.png",
	# Neutral white hit sprites (greyscale, from SpritePilot and Cooked FX), tinted
	# per type at draw time. Rows missing from the catalog fall back to vector arcs.
	"hits": "res://assets/effects/layered/hit_atlas.png",
	# Looping status icons (burn, poison, sleep, stun, buff, debuff) from Cooked FX,
	# drawn small around a unit while the status lasts and large once when applied.
	"status": "res://assets/effects/layered/status_atlas.png",
}
# The colour atlases have nothing neutral, so body blows of these types use the
# white hit family (spark / slash / heavy) multiplied by the type colour.
const NEUTRAL_TYPES := ["normal", "fighting", "steel"]
const NEUTRAL_HITS := ["hit_spark", "hit_slash", "hit_heavy"]
const HEAVY_POWER := 16.0
static var _catalog: Dictionary = {}
static var _textures: Dictionary = {}
static var _frames: Dictionary = {}


static func frames(id: String) -> Dictionary:
	if _frames.has(id):
		return _frames[id]
	if _catalog.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
		_catalog = parsed.get("effects", {}) if parsed is Dictionary else {}
	var entry: Dictionary = _catalog.get(id, {})
	if entry.is_empty():
		return {}
	var sheet: String = entry.get("sheet", "")
	if not _textures.has(sheet):
		var path: String = SHEETS.get(sheet, "")
		_textures[sheet] = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
	var tex: Texture2D = _textures[sheet]
	if tex == null:
		return {}
	var cell: int = int(entry.get("cell", 32))
	var regions: Array[Rect2] = []
	for col in int(entry.get("frames", 1)):
		regions.append(Rect2(col * cell, int(entry.get("row", 0)) * cell, cell, cell))
	var result := {"tex": tex, "regions": regions, "fps": float(entry.get("fps", 12)), "loop": bool(entry.get("loop", false))}
	_frames[id] = result
	return result


# Profile id -> what the move does on the field, recorded by ArenaView when it
# resolves a move. Names alone misread moves (Petal Blizzard is not ice, Feather
# Dance is a debuff), so role and type decide the atlas layer.
static var _roles: Dictionary = {}
const CONTACT_KINDS := ["melee", "dash"]
const SUPPORT_KINDS := ["status", "heal", "guard", "protect", "field"]
# The source pack's "toxic" rows are green and "holy" rows are gold, so they
# carry grass and electric; purple "arcane" rows carry poison like the type colour.
const PALETTE := {
	"fire": "fire", "water": "ice", "ice": "ice", "grass": "toxic", "bug": "toxic",
	"poison": "arcane", "psychic": "arcane", "dragon": "arcane", "ghost": "dark",
	"dark": "dark", "electric": "holy", "fairy": "holy",
}


static func note_move(profile_id: String, move: Dictionary) -> void:
	if profile_id == "" or move.is_empty():
		return
	var info := _info(move)
	# Moves sharing a profile with different roles fall back to the plain hit rules,
	# so the picture never depends on which form loaded first.
	if _roles.has(profile_id) and _roles[profile_id]["role"] != info["role"]:
		info = {"role": "ranged", "status": "", "signature": true}
	elif _roles.has(profile_id):
		# Same role: a strike, heavy or signature flag from any user sticks, independent of load order.
		for flag in ["strike", "heavy", "signature"]:
			info[flag] = bool(info.get(flag, false)) or bool(_roles[profile_id].get(flag, false))
	_roles[profile_id] = info


static func _info(move: Dictionary) -> Dictionary:
	var kind := str(move.get("kind", ""))
	var role := "contact" if kind in CONTACT_KINDS else "ranged"
	# Heal ultimates (Soft-Boiled) are zero-power signatures sharing a heal profile.
	if kind == "heal" or (int(move.get("power", 0)) <= 0 and str(move.get("sfx", "")) == "heal"):
		role = "heal"
	elif kind in ["guard", "protect"]:
		role = "guard"
	elif kind == "field":
		role = "field"
	elif kind == "status":
		var target := str(move.get("target", move.get("status_target", "")))
		role = "buff" if target in ["self", "ally", "active_ally"] else "debuff"
	# Strikes are body blows (contact moves and signatures); heavy ones get the big hit sprite.
	var strike: bool = role == "contact" or (kind == "signature" and int(move.get("power", 0)) > 0)
	var heavy: bool = kind == "signature" or float(move.get("power", 0.0)) >= HEAVY_POWER
	return {"role": role, "status": str(move.get("status", "")), "strike": strike, "heavy": heavy,
		"signature": kind == "signature"}


static func _tinted(prefix: String, type: String, neutral: String = "") -> String:
	var tone: String = PALETTE.get(type, "")
	if tone == "":
		return neutral
	var id := "%s_%s" % [prefix, tone]
	if prefix == "shield" and tone in ["ice", "fire", "dark"]:
		id = "shield_blue" if tone != "dark" else "shield_arcane"
	return id if _has(id) else neutral


# Neutral hit sprites are white and take the type colour as a draw tint.
static func is_tintable(id: String) -> bool:
	return id in NEUTRAL_HITS


static func _neutral_hit(impacts: Array, heavy: bool) -> String:
	var id := "hit_heavy" if heavy else "hit_spark"
	if not heavy:
		for item in impacts:
			if item is Dictionary and str(item.get("p", "")) == "slash":
				id = "hit_slash"
				break
	if _has(id):
		return id
	return "hit_spark" if _has("hit_spark") else ""


static func _has(id: String) -> bool:
	if _catalog.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
		_catalog = parsed.get("effects", {}) if parsed is Dictionary else {}
	return _catalog.has(id)


static func pick(profile_id: String, profile: Dictionary, phase: String, move: Dictionary = {}) -> String:
	# These moves have their own timed silhouettes in EffectLayer; a generic atlas
	# circle on top would hide the direction or the individual damage pulses.
	if profile_id in ["surf", "rock_slide", "earthquake", "solar_beam", "hyper_beam",
			"blizzard", "psychic", "leech_seed", "petal_dance", "bubble_beam"] and phase in ["cast", "impact"]:
		return ""
	var name := profile_id.to_lower()
	# Profiles never resolved from a move (tests, identity bursts) count as ranged hits.
	var info: Dictionary = _info(move) if not move.is_empty() else _roles.get(profile_id, {"role": "ranged", "status": ""})
	var role: String = info["role"]
	var status: String = info["status"] if info["status"] != "" else _debuff_hint(name)
	var damaging := role in ["contact", "ranged"]
	# Self buffs already draw their own arrows, afterimages or circles from the
	# move profile. A second full-size atlas circle hides the creature and pose.
	if role == "buff" and phase in ["cast", "impact"] and not name.contains("transform") \
			and not (profile.get(phase, []) as Array).is_empty():
		return ""
	var type: String = str(profile.get("type", "normal"))
	var travel: Dictionary = profile.get("travel", {})
	var shape: String = str(travel.get("shape", "none"))
	if phase == "beam":
		# Status rays and dash streaks keep their drawn line; a sprite laser reads as damage.
		if role != "ranged" or (travel.get("beam", []) as Array).is_empty():
			return ""
		match type:
			"fire": return "beam_fire"
			"ice", "water": return "beam_ice"
			"grass", "bug": return "beam_toxic"
			"poison", "psychic", "dragon", "ghost", "dark": return "beam_arcane"
			_: return ""
	if phase == "travel":
		if shape == "none":
			return ""
		# Keep recognisable move silhouettes (leaf, lightning, needle, crescent)
		# from the existing profile renderer; generic orbs must not erase them.
		if shape in ["bolt", "leaf", "needle", "ring", "star", "fist", "crescent", "shard"]:
			return ""
		if "meteor" in name:
			return "meteor_ice" if type == "ice" else ("meteor_toxic" if type in ["grass", "bug"] else "meteor_fire")
		match type:
			"fire": return "foozle_fire_ball" if shape == "flame" else "orb_fire"
			"water": return "foozle_water"
			"rock", "ground": return "foozle_rocks"
			"flying": return "foozle_wind"
		return _tinted("orb", type)
	if phase == "cast":
		if role == "guard":
			return ""
		if role == "heal":
			return "circle_holy"
		# Ordinary ranged attacks fire without a spell circle, pillar or portal: those read as
		# ultimates. Ground and flying keep their small debris / gust puff.
		if role == "ranged" and not bool(info.get("signature", true)):
			return "foozle_rocks" if type in ["ground", "rock"] else ("foozle_wind" if type == "flying" else "")
		for item in profile.get("cast", []):
			if item is Dictionary and str(item.get("p", "")) == "pillar":
				return _tinted("pillar", type)
		if role == "contact":
			# No spell circle before a tackle; only gusts and loose rocks fit a body blow.
			return "foozle_wind" if type == "flying" else ("foozle_rocks" if type in ["ground", "rock"] else "")
		if name.contains("teleport") or name.contains("phantom") or name.contains("shadow"):
			return "foozle_portal"
		if role == "debuff" and status == "sleep":
			return "circle_dark"
		match type:
			"ground", "rock": return "foozle_rocks"
			"flying": return "foozle_wind"
		return _tinted("circle", type, "circle_holy" if role == "buff" else ("circle_dark" if role == "debuff" else ""))
	if phase == "impact":
		if name.contains("transform"):
			return "vortex_arcane"
		if role == "heal":
			return "pillar_holy"
		if role == "guard":
			return _tinted("shield", type, "shield_blue")
		if role == "field":
			return _tinted("circle", type, "circle_holy")
		if role == "buff":
			return _tinted("circle", type, "circle_holy")
		if role == "debuff":
			if type in ["ground", "rock"]:
				return "foozle_rocks"
			match status:
				"sleep": return "vortex_dark"
				"paralysis": return "shards_holy"
				"poisoned", "toxic": return "cloud_curse"
				"burn": return "burst_fire"
			return "circle_dark"
		var impacts: Array = profile.get("impact", [])
		if impacts.is_empty():
			return ""
		if name.contains("earthquake") or name.contains("earth_power") or name.contains("fissure"):
			return "foozle_earth_spike"
		if name.contains("surf") or name.contains("hydro") or name.contains("waterfall"):
			return "foozle_water_geyser"
		if profile_id in ["ice_beam", "blizzard"]:
			return "burst_ice"
		if type in NEUTRAL_TYPES and bool(info.get("strike", false)):
			return _neutral_hit(impacts, bool(info.get("heavy", false)))
		var outline_only := true
		for item in impacts:
			if item is Dictionary and str(item.get("p", "")) in ["slash", "starburst", "elemental", "bolt", "debris", "cracks", "crit_marker", "flash"]:
				outline_only = false
				break
		if outline_only:
			return _tinted("circle", type)
		match type:
			"fire": return "foozle_molten_spear" if name.contains("flare") else ("foozle_explosion" if name.contains("blast") or name.contains("flamethrower") or name.contains("overheat") else "burst_fire")
			"water": return "splash_water"
			"ice": return "shards_ice"
			"poison", "psychic", "dragon": return "burst_arcane"
			"ground", "rock": return "foozle_rocks"
			"flying": return "foozle_tornado"
			"electric": return "shards_holy"
			"ghost", "dark": return "burst_dark"
			"grass", "bug": return "burst_toxic"
			"fairy": return "shards_arcane"
		# Ranged normal, fighting and steel hits keep their slashes and starbursts.
		return ""
	if phase == "ground":
		# Residue marks where damage landed; buffs and heals leave nothing under the user.
		if not damaging and not (role == "debuff" and type in ["ground", "rock", "poison"]):
			return ""
		if name.contains("earthquake") or name.contains("fissure") or type in ["ground", "rock"]:
			return "foozle_earth_spike"
		match type:
			"fire": return "vortex_fire"
			"ice": return "vortex_ice"
			"poison": return "cloud_curse"
			"water": return "splash_water"
			"flying": return "tornado_dust"
			"ghost", "dark": return "vortex_dark"
	return ""


static func _debuff_hint(name: String) -> String:
	if name.contains("sleep") or name.contains("hypno") or name.contains("sing") or name == "spore":
		return "sleep"
	if name.contains("stun") or name.contains("thunder_wave") or name.contains("glare"):
		return "paralysis"
	if name.contains("poison") or name.contains("toxic"):
		return "poisoned"
	return ""
