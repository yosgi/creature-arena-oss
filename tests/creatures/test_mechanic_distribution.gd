extends SceneTree

# Keep authored combat effects available across several roster lines. Active
# partner skills and identity effects count alongside ordinary moves.
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const RosterCatalog := preload("res://scripts/battle/roster_catalog.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)

func has_pair(value: Variant, key: String, wanted: String) -> bool:
	if value is Dictionary:
		if String(value.get(key, "")) == wanted:
			return true
		for child in value.values():
			if has_pair(child, key, wanted):
				return true
	elif value is Array:
		for child in value:
			if has_pair(child, key, wanted):
				return true
	return false

func _initialize() -> void:
	var cfg = BattleConfig.load_default()
	var roster: Dictionary = RosterCatalog.load_default()
	var counts := {"rooted": 0, "shield": 0, "protect": 0, "slow": 0, "stun": 0, "blink": 0, "rage": 0, "cleanse": 0}
	var root_forms: Array[String] = []
	for form in roster["forms"]:
		var fid := String(form["id"])
		var family := String(form["family_id"])
		var stage := int(form["stage"])
		var creature: Dictionary = cfg.creature(family)
		var unit = BattleUnit.new()
		unit.setup(fid, "player", 0, family, creature)
		unit.apply_stage(creature, stage)
		var ids: Array = unit.move_ids.duplicate()
		ids.append(unit.signature_move_id)
		ids.append(unit.partner_skill_id)
		var identity: Dictionary = IdentityData.identity_of(family, stage)
		for kind in counts:
			var used := false
			for mid in ids:
				var move: Dictionary = cfg.move(String(mid))
				if String(move.get("kind", "")) == "signature" and stage < int(form.get("max_stage", stage)):
					continue
				if kind in ["rooted", "slow", "stun"] and has_pair(move, "status", String(kind)):
					used = true
				if kind == "slow" and String(move.get("ultimate_pattern", "")) == "status" and String(move.get("ultimate_target", "")) != "time_room":
					used = true
				if kind == "shield" and String(move.get("kind", "")) in ["shield", "guard"]:
					used = true
				if kind == "protect" and String(move.get("kind", "")) == "protect":
					used = true
				if kind == "rage" and String(move.get("ultimate_pattern", "")) == "rage":
					used = true
				if kind == "cleanse" and bool(move.get("clear_control_on_cast", false)):
					used = true
			if kind in ["rooted", "slow", "stun"] and has_pair(identity, "status", String(kind)):
				used = true
			if kind == "stun" and has_pair(identity, "do", "grab"):
				used = true
			if kind == "shield" and has_pair(identity, "do", "shield"):
				used = true
			if kind == "protect" and has_pair(identity, "status", "protect"):
				used = true
			if kind == "blink" and has_pair(identity, "do", "blink"):
				used = true
			if kind == "rage" and identity.has("counters") and (identity["counters"] as Dictionary).has("rage"):
				used = true
			if kind == "cleanse" and has_pair(cfg.partner_profile(fid), "kind", "clear_control"):
				used = true
			if used:
				counts[kind] += 1
				if kind == "rooted":
					root_forms.append(fid)
	var first_two_generations := (roster["forms"] as Array).filter(func(form: Dictionary) -> bool: return int(form["dex"]) <= 251)
	check(first_two_generations.size() == 251, "all forms in the first two generations remain present")
	check(counts["rooted"] >= 13, "root needs multiple themed users")
	check(counts["shield"] >= 46, "shield needs defender and support coverage")
	check(counts["protect"] >= 8, "brief protection needs defender coverage")
	check(counts["cleanse"] >= 14, "control and root need support counters")
	check(counts["slow"] >= 85 and counts["stun"] >= 20 and counts["blink"] >= 15 and counts["rage"] >= 5, "core effects remain available")
	for fid in ["caterpie", "parasect", "victreebel", "spinarak", "ariados", "sudowoodo", "shuckle"]:
		check(root_forms.has(fid), "%s can root" % fid)
	if failures == 0:
		print("PASS test_mechanic_distribution: ", counts)
	quit(failures)
