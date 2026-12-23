extends RefCounted

# Creature packs contributed by the community: data/community/<name>.json, listed in data/roster_expansions.json.
# Besides the sections every pack has (see roster_catalog.gd), a community pack also holds its own texts ("text") and combat
# identity ("identity"), so that one file describes a creature completely. docs/adding_creatures.md explains the format.

const INDEX := "res://data/roster_expansions.json"
# Folder name that marks a community pack, normally data/community/.
const FOLDER := "community"

# Tests point this to an index of their own; call the reload functions of Loc and IdentityData afterwards.
static var index_path := INDEX


# The listed community packs, in order. Files that cannot be read are skipped; roster_catalog.gd reports them.
static func read_all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var index: Variant = JSON.parse_string(FileAccess.get_file_as_string(index_path))
	if not index is Dictionary:
		return out
	for path in (index as Dictionary).get("packs", []):
		if str(path).get_base_dir().get_file() != FOLDER:
			continue
		var pack: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(path)))
		if not pack is Dictionary:
			continue
		# A section of the wrong type counts as missing, so that one broken pack cannot take the others down.
		for section in ["identity", "text"]:
			if not (pack as Dictionary).get(section, {}) is Dictionary:
				push_warning("%s: \"%s\" must be an object" % [path, section])
				(pack as Dictionary).erase(section)
		out.append(pack)
	return out
