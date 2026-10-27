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
		["canon_tackle", "cast", ""], ["canon_tackle", "impact", ""],
		["canon_close_combat", "impact", ""], ["canon_take_down", "beam", ""],
		["canon_leer", "beam", ""], ["canon_sing", "impact", "vortex_dark"],
		["canon_feather_dance", "impact", "circle_dark"], ["canon_extreme_speed", "impact", ""],
		["canon_petal_blizzard", "impact", "burst_toxic"], ["canon_thunderbolt", "cast", "circle_holy"],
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
	# Callers that only know the profile id get the role recorded when the move resolved.
	AssetVfx.note_move("recover", cfg.move("canon_recover"))
	if AssetVfx.pick("recover", lib.profile("recover"), "impact") != "pillar_holy":
		push_error("Registered heal role is not used for profile-only lookups")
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
	for style in ["wave", "beam", "rocks", "storm", "psychic", "drain", "bubbles", "quake"]:
		layer.spawn_move_choreography(style, Vector2(20, 20), Vector2(90, 50), Color.WHITE)
	if layer.effect_count() != 11:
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
	print("Asset VFX: %d profiles, %d atlas animations used" % [lib.profile_ids().size(), used.size()])
	quit(0)
