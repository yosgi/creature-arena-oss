extends RefCounted

# Compact game atlases: 47 spell animations and 10 Foozle animations. Raw source
# packs are deliberately not copied into the project.
const CATALOG := "res://assets/effects/layered/catalog.json"
const SHEETS := {
	"spell": "res://assets/effects/layered/spell_atlas.png",
	"foozle": "res://assets/effects/layered/foozle_atlas.png",
}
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
		_textures[sheet] = load(SHEETS.get(sheet, "")) as Texture2D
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


static func pick(profile_id: String, profile: Dictionary, phase: String) -> String:
	# These moves have their own timed silhouettes in EffectLayer; a generic atlas
	# circle on top would hide the direction or the individual damage pulses.
	if profile_id in ["surf", "rock_slide", "earthquake", "solar_beam", "hyper_beam",
			"blizzard", "psychic", "leech_seed", "petal_dance", "bubble_beam"] and phase in ["cast", "impact"]:
		return ""
	var type: String = str(profile.get("type", "normal"))
	var travel: Dictionary = profile.get("travel", {})
	var shape: String = str(travel.get("shape", "none"))
	var name := profile_id.to_lower()
	if phase == "beam":
		if (travel.get("beam", []) as Array).is_empty():
			return ""
		match type:
			"fire": return "beam_fire"
			"ice", "water": return "beam_ice"
			"poison": return "beam_toxic"
			_: return "beam_arcane"
	if phase == "travel":
		if shape == "none":
			return ""
		# Keep recognisable move silhouettes (leaf, lightning, needle, crescent)
		# from the existing profile renderer; generic orbs must not erase them.
		if shape in ["bolt", "leaf", "needle", "ring", "star", "fist", "crescent", "shard"]:
			return ""
		if "meteor" in name:
			return "meteor_ice" if type == "ice" else ("meteor_toxic" if type == "poison" else "meteor_fire")
		match type:
			"fire": return "foozle_fire_ball" if shape == "flame" else "orb_fire"
			"ice": return "orb_ice"
			"poison": return "orb_toxic"
			"ghost", "dark": return "orb_dark"
			"fairy": return "orb_holy"
			"psychic", "dragon": return "orb_arcane"
			"water": return "foozle_water"
			"rock", "ground": return "foozle_rocks"
			"flying": return "foozle_wind"
			"grass", "bug": return "orb_holy"
			"electric": return "orb_holy"
			_: return "orb_arcane"
	if phase == "cast":
		for item in profile.get("cast", []):
			if item is Dictionary and str(item.get("p", "")) == "pillar":
				match type:
					"fire": return "pillar_fire"
					"poison": return "pillar_toxic"
					"fairy", "grass": return "pillar_holy"
					_: return "pillar_arcane"
		if name.contains("teleport") or name.contains("phantom") or name.contains("shadow"):
			return "foozle_portal"
		if name.contains("heal") or name.contains("recover") or name.contains("wish"):
			return "circle_holy"
		if name.contains("protect") or name.contains("guard") or name.contains("shield"):
			return "shield_toxic" if type == "poison" else ("shield_holy" if type in ["fairy", "grass"] else ("shield_arcane" if type in ["psychic", "ghost"] else "shield_blue"))
		if name.contains("poison") or name.contains("toxic"):
			return "circle_toxic"
		if name.contains("sleep") or name.contains("hypno"):
			return "circle_dark"
		if name.contains("sleep") or name.contains("hypno") or type in ["psychic", "ghost", "dark"]:
			return "circle_dark" if type in ["ghost", "dark"] else "circle_arcane"
		match type:
			"fire": return "circle_fire"
			"ice", "water": return "circle_ice"
			"ground", "rock": return "foozle_rocks"
			"flying": return "foozle_wind"
			"electric": return "circle_arcane"
			"fairy", "grass": return "circle_holy"
			_: return "circle_arcane"
	if phase == "impact":
		var impacts: Array = profile.get("impact", [])
		if impacts.is_empty():
			return ""
		if name.contains("sleep") or name.contains("hypno"):
			return "cloud_curse"
		if name.contains("shard") or name.contains("shatter"):
			return "shards_toxic" if type == "poison" else ("shards_holy" if type in ["fairy", "grass"] else ("shards_ice" if type == "ice" else "shards_arcane"))
		if name.contains("poison_powder") or name.contains("toxic_spikes"):
			return "cloud_poison"
		if name.contains("teleport") or name.contains("transform") or name.contains("double_team"):
			return "vortex_arcane"
		if name.contains("ice_beam") or name.contains("blizzard"):
			return "burst_ice"
		if name.contains("speed") or name.contains("agility") or name.contains("dance") or name.contains("harden") or name.contains("boost"):
			return "circle_holy"
		if name.contains("sing") or name.contains("growl") or name.contains("leer") or name.contains("tail_whip"):
			return "circle_dark"
		if name.contains("earthquake") or name.contains("earth_power") or name.contains("fissure"):
			return "foozle_earth_spike"
		if name.contains("surf") or name.contains("hydro") or name.contains("waterfall"):
			return "foozle_water_geyser"
		if name.contains("protect") or name.contains("shield") or name.contains("guard"):
			return "shield_toxic" if type == "poison" else ("shield_holy" if type in ["fairy", "grass"] else ("shield_arcane" if type in ["psychic", "ghost"] else "shield_blue"))
		if name.contains("heal") or name.contains("recover") or name.contains("wish"):
			return "burst_holy"
		var outline_only := true
		for item in impacts:
			if item is Dictionary and str(item.get("p", "")) in ["slash", "starburst", "elemental", "bolt", "debris", "cracks", "crit_marker", "flash"]:
				outline_only = false
				break
		if outline_only:
			return "circle_holy" if type in ["fairy", "grass"] else ("circle_toxic" if type == "poison" else "circle_arcane")
		match type:
			"fire": return "foozle_molten_spear" if name.contains("flare") else ("foozle_explosion" if name.contains("blast") or name.contains("flame") else "burst_fire")
			"water": return "splash_water"
			"ice": return "shards_ice"
			"poison": return "burst_toxic"
			"ground", "rock": return "foozle_rocks"
			"flying": return "foozle_tornado"
			"psychic", "electric", "dragon": return "burst_arcane"
			"ghost", "dark": return "burst_dark"
			"fairy", "grass", "bug": return "burst_holy"
			_: return "foozle_explosion"
	if phase == "ground":
		if name.contains("earthquake") or name.contains("fissure") or type in ["ground", "rock"]:
			return "foozle_earth_spike"
		if type == "fire": return "vortex_fire"
		if type == "ice": return "vortex_ice"
		if type == "poison": return "cloud_poison"
		if type == "water": return "splash_water"
		if type == "flying": return "tornado_dust"
		if type in ["ghost", "dark"]: return "vortex_dark"
	return ""
