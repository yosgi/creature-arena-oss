extends SceneTree

# Writes the numbers of the in-game Pokédex to build/site/dex.json for the website. They come from
# DexModel, so the website and the game cannot disagree. Names and descriptions are not included:
# the site reads them from data/i18n.
#
#     godot --headless --path . -s res://site/export/dex.gd

const ContentIndex := preload("res://scripts/progress/content_index.gd")
const DexModel := preload("res://scripts/ui_kit/dex_model.gd")
const OUTPUT := "res://build/site/dex.json"

var model


func _initialize() -> void:
	var content = ContentIndex.load_default()
	var problems: Array = content.load_errors
	if not problems.is_empty():
		_fail("content errors: %s" % [problems])
		return
	model = DexModel.new(null, null, null, {"content": content, "forms": content.form_by_id.keys()})
	var forms: Array[Dictionary] = []
	for form in content.forms:
		forms.append(_form(form))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		_fail("cannot write %s" % OUTPUT)
		return
	file.store_string(JSON.stringify({"forms": forms, "type_chart": model.config().section("type_chart")}))
	file.close()
	print("Wrote %d creatures to %s" % [forms.size(), OUTPUT])
	quit()


func _fail(reason: String) -> void:
	printerr("dex export: " + reason)
	quit(1)


func _form(form: Dictionary) -> Dictionary:
	var id := str(form["id"])
	var family: String = model.content.family_of(id)
	var battle: Dictionary = model.form_battle(id)
	var out := {
		"id": id,
		"dex": int(form["dex"]),
		"types": [str(form["type"])],
		"family": family,
		"name_key": "pokemon.%s.stage%d" % [form["family_id"], int(form["stage"])],
		"line": model.content.forms_of_family(family),
		"released": model.content.adventure_allows(family),
		"role": battle["role"],
		"stance": battle["stance"],
		"stats": {},
		"moves": [],
	}
	if str(form.get("secondary_type", "")) != "":
		out["types"].append(str(form["secondary_type"]))
	for stat in DexModel.STATS:
		out["stats"][stat] = battle[stat]
	for move_id in battle["moves"]:
		out["moves"].append(_move("move", move_id, battle))
	for slot in ["adventure_move", "signature", "partner_skill"]:
		if battle[slot] != "":
			out["moves"].append(_move(slot.get_slice("_", 0), battle[slot], battle))
	return out


# The same facts as the detail page of the game shows under a move.
func _move(slot: String, move_id: String, battle: Dictionary) -> Dictionary:
	var tuned: bool = slot != "partner" and battle["adventure_move"] != ""
	var move: Dictionary = model.move_def(move_id, tuned)
	var out := {"slot": slot, "id": move_id, "base": model.base_move_id(move_id), "tuned": tuned}
	for key in ["type", "kind", "power", "count", "heal_pct", "shield_reduction", "terrain", "range"]:
		if move.get(key) and str(move[key]) != "0":
			out[key] = move[key]
	if move.has("shield_reduction"):
		out["seconds"] = move.get("duration", 0.0)
	var status := str(move.get("status", ""))
	if status != "" and not move.get("copy_appearance", false):
		out["status"] = status
		out["status_seconds"] = move.get("duration", model.config().status_def(status).get("duration", 0.0))
		out["status_target"] = str(move.get("status_target", ""))
	if slot == "signature":
		out["cooldown"] = battle["signature_cooldown"]
	elif slot != "partner" and float(move.get("cooldown", 0.0)) > 0.0:
		out["cooldown"] = model.config().move_cooldown_seconds(move, battle["move_speed"])
	return out
