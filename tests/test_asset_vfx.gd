extends SceneTree

const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")


func _initialize() -> void:
	var lib = VfxLibrary.new()
	var used: Dictionary = {}
	for id in lib.profile_ids():
		var profile: Dictionary = lib.profile(str(id))
		for phase in ["cast", "travel", "impact", "ground"]:
			var name: String = AssetVfx.pick(str(id), profile, phase)
			if name == "":
				continue
			var frame_set: Dictionary = AssetVfx.frames(name)
			if frame_set.is_empty() or (frame_set["regions"] as Array).is_empty():
				push_error("Missing VFX frames: %s / %s => %s" % [id, phase, name])
				quit(1)
				return
			var tex: Texture2D = frame_set["tex"]
			for region in frame_set["regions"]:
				if region.end.x > tex.get_width() or region.end.y > tex.get_height():
					push_error("VFX frame outside atlas: " + name)
					quit(1)
					return
			used[name] = true
	if AssetVfx.pick("earthquake", lib.profile("earthquake"), "impact") != "":
		push_error("Earthquake's timed pulse must remain visible")
		quit(1)
		return
	if AssetVfx.pick("razor_leaf", lib.profile("razor_leaf"), "travel") != "":
		push_error("Razor Leaf must retain its distinct leaf silhouette")
		quit(1)
		return
	# Role and type decide the layer, not substrings of the move name.
	var cfg = BattleConfig.load_default()
	var expected := [
		["canon_tackle", "cast", ""], ["canon_tackle", "impact", "hit_spark"],
		["canon_close_combat", "impact", "hit_heavy"], ["canon_take_down", "beam", ""],
		["canon_leer", "beam", ""], ["canon_sing", "impact", "vortex_dark"],
		["canon_feather_dance", "impact", "circle_dark"], ["canon_extreme_speed", "impact", "hit_heavy"],
		["canon_petal_blizzard", "impact", "burst_toxic"], ["canon_thunderbolt", "cast", ""],
		["canon_ember", "cast", ""], ["canon_water_gun", "cast", ""], ["canon_shadow_ball", "cast", ""],
		["canon_mud_shot", "cast", "foozle_rocks"], ["canon_thunder", "cast", "circle_holy"], ["canon_sleep_powder", "cast", "circle_dark"],
		["canon_thunderbolt", "impact", "shards_holy"], ["canon_thunderbolt", "beam", ""],
		["canon_sludge_bomb", "travel", "orb_arcane"], ["canon_energy_ball", "travel", "orb_toxic"],
		["canon_acid_armor", "ground", ""], ["canon_withdraw", "ground", ""],
		["canon_protect", "cast", ""], ["canon_protect", "impact", "shield_blue"],
		["canon_stun_spore", "impact", "shards_holy"], ["canon_string_shot", "impact", "circle_dark"],
		["canon_sand_tomb", "impact", "foozle_rocks"], ["curated_soft_boiled", "impact", "pillar_holy"],
	]
	for row in expected:
		var move: Dictionary = cfg.move(str(row[0]))
		var pid: String = lib.resolve_id(str(row[0]), move)
		var got: String = AssetVfx.pick(pid, lib.profile(pid), str(row[1]), move)
		if got != str(row[2]):
			push_error("%s %s => %s, expected %s" % [row[0], row[1], got, row[2]])
			quit(1)
			return
	var self_buff := {"kind": "status", "target": "self", "type": "psychic"}
	if AssetVfx.pick("agility", lib.profile("agility"), "cast", self_buff) != "" or \
			AssetVfx.pick("agility", lib.profile("agility"), "impact", self_buff) != "":
		push_error("A self buff's profile shapes must remain visible without a second atlas circle")
		quit(1)
		return
	# The arena asks by profile id only: a basic move noted on its own profile casts without a circle,
	# and a profile shared with an ultimate keeps the circle whichever move was noted last.
	AssetVfx.note_move("thunderbolt", cfg.move("canon_thunderbolt"))
	if AssetVfx.pick("thunderbolt", lib.profile("thunderbolt"), "cast") != "":
		push_error("Profile-only lookup of a basic ranged move still casts a circle")
		quit(1)
		return
	AssetVfx.note_move("thunderbolt", {"kind": "signature", "power": 40, "type": "electric"})
	AssetVfx.note_move("thunderbolt", cfg.move("canon_thunderbolt"))
	if AssetVfx.pick("thunderbolt", lib.profile("thunderbolt"), "cast") != "circle_holy":
		push_error("A profile shared with an ultimate lost its circle to load order")
		quit(1)
		return
	AssetVfx._roles.erase("thunderbolt")
	# Callers that only know the profile id get the role recorded when the move resolved.
	AssetVfx.note_move("recover", cfg.move("canon_recover"))
	if AssetVfx.pick("recover", lib.profile("recover"), "impact") != "pillar_holy":
		push_error("Registered heal role is not used for profile-only lookups")
		quit(1)
		return
	# Neutral hit family ships in the hits atlas. With its rows removed, normal / fighting /
	# steel contact hits fall back to vector arcs; with them, they are picked by strike size.
	var shipped := {}
	for id in AssetVfx.NEUTRAL_HITS:
		if not AssetVfx._has(id) or AssetVfx.frames(id).is_empty():
			push_error("Neutral hit sprite missing from the hits atlas: " + id)
			quit(1)
			return
		shipped[id] = AssetVfx._catalog[id]
		AssetVfx._catalog.erase(id)
	var neutral_rows := [
		["canon_tackle", "hit_spark"], ["canon_metal_claw", "hit_slash"], ["canon_take_down", "hit_heavy"],
		["canon_close_combat", "hit_heavy"], ["canon_flash_cannon", ""], ["canon_thunderbolt", "shards_holy"],
	]
	for row in neutral_rows:
		var nmove: Dictionary = cfg.move(str(row[0]))
		var npid: String = lib.resolve_id(str(row[0]), nmove)
		var absent: String = AssetVfx.pick(npid, lib.profile(npid), "impact", nmove)
		if absent != ("shards_holy" if str(row[0]) == "canon_thunderbolt" else ""):
			push_error("%s without neutral sprites => %s" % [row[0], absent])
			quit(1)
			return
	var fake := {"sheet": "spell", "cell": 32, "row": 9, "frames": 8, "fps": 14, "loop": false}
	for id in AssetVfx.NEUTRAL_HITS:
		AssetVfx._catalog[id] = shipped[id]
	for row in neutral_rows:
		var nmove: Dictionary = cfg.move(str(row[0]))
		var npid: String = lib.resolve_id(str(row[0]), nmove)
		var got_n: String = AssetVfx.pick(npid, lib.profile(npid), "impact", nmove)
		if got_n != str(row[1]):
			push_error("%s with neutral sprites => %s, expected %s" % [row[0], got_n, row[1]])
			quit(1)
			return
	if AssetVfx.pick("tackle", lib.profile("tackle"), "cast", cfg.move("canon_tackle")) != "":
		push_error("Neutral hit sprites must not appear on the cast")
		quit(1)
		return
	# A missing heavy sprite falls back to the plain spark.
	AssetVfx._catalog.erase("hit_heavy")
	var td_move: Dictionary = cfg.move("canon_take_down")
	if AssetVfx.pick("take_down", lib.profile("take_down"), "impact", td_move) != "hit_spark":
		push_error("Missing hit_heavy must fall back to hit_spark")
		quit(1)
		return
	AssetVfx._catalog["hit_heavy"] = fake
	# The arena plays the injected sprite tinted with the move type colour.
	AssetVfx.note_move("tackle", cfg.move("canon_tackle"))
	var tint_arena = ArenaView.new()
	root.add_child(tint_arena)
	tint_arena.play_vfx("tackle", "impact", Vector2(40, 70), Vector2(120, 90))
	var tinted := false
	for e in tint_arena.get_pixel_effect_layer()._effects:
		if int(e["kind"]) == EffectLayer.Kind.ASSET and \
				(e["color"] as Color).is_equal_approx(Color(ArenaView.TYPE_COLORS["normal"], 0.82)) and \
				float(e["size"]) < 60.0:
			tinted = true
	tint_arena.queue_free()
	if not tinted:
		push_error("Neutral hit sprite was not tinted with the type colour")
		quit(1)
		return
	for id in AssetVfx.NEUTRAL_HITS:
		AssetVfx._catalog.erase(id)
		AssetVfx._frames.erase(id)
	if AssetVfx.pick("tackle", lib.profile("tackle"), "impact", cfg.move("canon_tackle")) != "":
		push_error("Removing neutral sprites must restore the vector fallback")
		quit(1)
		return
	for key in ["foozle_earth_spike", "foozle_explosion", "foozle_fire_ball", "foozle_molten_spear",
		"foozle_portal", "foozle_rocks", "foozle_tornado", "foozle_water", "foozle_water_geyser", "foozle_wind"]:
		if not used.has(key):
			push_error("Foozle animation is not mapped: " + key)
			quit(1)
			return
	var layer = EffectLayer.new()
	root.add_child(layer)
	layer.spawn_asset(Vector2(40, 40), 72.0, AssetVfx.frames("burst_fire"), 0.45)
	layer.spawn_asset_beam(Vector2(10, 10), Vector2(110, 30), 20.0, AssetVfx.frames("beam_fire"))
	layer.spawn_asset(Vector2(50, 70), 86.0, AssetVfx.frames("cloud_poison"), 0.9, true)
	if layer.effect_count() != 3:
		push_error("Layered asset effects did not spawn")
		quit(1)
		return
	# Default tint keeps the old untinted draw; an explicit tint is stored for the draw call.
	var orange := Color(1.0, 0.55, 0.2, 0.9)
	layer.spawn_asset(Vector2(60, 40), 48.0, AssetVfx.frames("burst_fire"), 0.4, false, orange)
	layer.spawn_asset_beam(Vector2(10, 60), Vector2(90, 60), 16.0, AssetVfx.frames("beam_fire"), 0.4, orange)
	var tints: Array = []
	for e in layer._effects:
		tints.append(e["color"])
	if tints[0] != Color.WHITE or tints[1] != Color.WHITE or tints[3] != orange or tints[4] != orange:
		push_error("Asset tint not stored: %s" % str(tints))
		quit(1)
		return
	layer.spawn_hit_arc(Vector2(70, 70), Vector2(1, 0.3), 30.0, 12.0, Color("f2795d"))
	if not layer.has_kind(EffectLayer.Kind.HIT_ARC):
		push_error("Hit arc fallback did not spawn")
		quit(1)
		return
	for style in ["wave", "beam", "rocks", "storm", "psychic", "drain", "bubbles", "quake"]:
		layer.spawn_move_choreography(style, Vector2(20, 20), Vector2(90, 50), Color.WHITE)
	if layer.effect_count() != 14:
		push_error("Move choreography effects did not spawn")
		quit(1)
		return
	layer.clear()
	layer.queue_free()
	var arena = ArenaView.new()
	root.add_child(arena)
	var choreography := {
		"surf": ["cast", EffectLayer.Kind.MOVE_WAVE],
		"rock_slide": ["cast", EffectLayer.Kind.MOVE_ROCKS],
		"bubble_beam": ["cast", EffectLayer.Kind.MOVE_BUBBLES],
		"petal_dance": ["cast", EffectLayer.Kind.MOVE_STORM],
		"solar_beam": ["impact", EffectLayer.Kind.MOVE_BEAM],
		"hyper_beam": ["impact", EffectLayer.Kind.MOVE_BEAM],
		"blizzard": ["impact", EffectLayer.Kind.MOVE_STORM],
		"icy_wind": ["impact", EffectLayer.Kind.MOVE_STORM],
		"ice_signature": ["impact", EffectLayer.Kind.MOVE_STORM],
		"psychic": ["impact", EffectLayer.Kind.MOVE_PSYCHIC],
		"leech_seed": ["impact", EffectLayer.Kind.MOVE_DRAIN],
		"earthquake": ["impact", EffectLayer.Kind.MOVE_QUAKE],
	}
	for move_id in choreography:
		arena.get_effect_layer().clear()
		var spec: Array = choreography[move_id]
		arena.play_vfx(move_id, str(spec[0]), Vector2(40, 70), Vector2(180, 120))
		if not arena.get_effect_layer().has_kind(int(spec[1])):
			push_error("Missing move choreography: " + move_id)
			quit(1)
			return
	arena.queue_free()
	if not _check_status_atlas(lib):
		quit(1)
		return
	print("Asset VFX: %d profiles, %d atlas animations used" % [lib.profile_ids().size(), used.size()])
	quit(0)


# Status loops: every row sits inside the status atlas, and every status category
# either names a loaded row or keeps a vector aura the arena already draws.
func _check_status_atlas(lib) -> bool:
	if not AssetVfx.SHEETS.has("status"):
		push_error("Status atlas sheet is not registered")
		return false
	var rows := 0
	for id in AssetVfx._catalog:
		if not str(id).begins_with("status_"):
			continue
		var fs: Dictionary = AssetVfx.frames(str(id))
		if fs.is_empty() or (fs["regions"] as Array).is_empty() or not bool(fs["loop"]):
			push_error("Status row did not load as a loop: " + str(id))
			return false
		var tex: Texture2D = fs["tex"]
		for region in fs["regions"]:
			if region.position.x < 0 or region.position.y < 0 or region.end.x > tex.get_width() or region.end.y > tex.get_height():
				push_error("Status frame outside atlas: %s %s" % [id, region])
				return false
		rows += 1
	if rows != 6:
		push_error("Expected 6 status rows, found %d" % rows)
		return false
	var vector_auras := ["afterimage", "blades", "focus", "guard_up", "slow", "snare", "debuff", "static", "zzz", "stars",
		"ice", "barrier", "guard_plates", "phase", "heal_block", "regen", "flames", "bubbles", "mark", "taunt"]
	var auras: Array = VfxLibrary.AURA_BY_CATEGORY.values()
	auras.append_array(lib.status_auras.values())
	for aura in auras:
		var sprite: String = str(VfxLibrary.AURA_SPRITE.get(aura, ""))
		if sprite == "" and not str(aura) in vector_auras:
			push_error("Aura has neither a sprite nor a vector drawing: " + str(aura))
			return false
		if sprite != "" and AssetVfx.frames(sprite).is_empty():
			push_error("Aura sprite missing from the catalog: %s -> %s" % [aura, sprite])
			return false
	for cat in VfxLibrary.CATEGORY_ORDER:
		var one_shot: String = str(VfxLibrary.CATEGORY_SPRITE.get(cat, ""))
		if one_shot != "" and AssetVfx.frames(one_shot).is_empty():
			push_error("Category sprite missing from the catalog: %s -> %s" % [cat, one_shot])
			return false
		if one_shot == "" and cat != "other" and not str(VfxLibrary.AURA_BY_CATEGORY.get(cat, "")) in vector_auras:
			push_error("Category has no status picture: " + cat)
			return false
	var expected := {"burn": "status_burn", "poisoned": "status_poison", "toxic": "status_poison", "seeded": "status_poison",
		"sleep": "status_sleep", "paralysis": "", "stun": "status_stun", "freeze": "", "attack_up": "status_buff",
		"defense_up": "status_buff", "speed_up": "status_buff", "slow": "status_debuff", "attack_down": "status_debuff",
		"defense_down": "status_debuff", "protect": "", "mark": "", "taunt": "", "regen": "", "crit_up": ""}
	var vector_only := ["burn", "poisoned", "toxic", "seeded", "sleep", "stun"]
	for sid in expected:
		var expected_aura := "" if sid in vector_only else str(expected[sid])
		var got: String = str(VfxLibrary.CATEGORY_SPRITE.get(VfxLibrary.status_category(str(sid)), ""))
		var aura_got: String = str(VfxLibrary.AURA_SPRITE.get(lib.aura_for_status(str(sid), {}), ""))
		if got != str(expected[sid]) or aura_got != expected_aura:
			push_error("%s => apply %s / aura %s, expected %s / %s" % [sid, got, aura_got, expected[sid], expected_aura])
			return false
	return true
