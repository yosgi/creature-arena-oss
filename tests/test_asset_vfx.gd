extends SceneTree

const AssetVfx := preload("res://scripts/view/asset_vfx.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")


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
	if AssetVfx.pick("earthquake", lib.profile("earthquake"), "impact") != "foozle_earth_spike":
		push_error("Earthquake lost its earth spike impact")
		quit(1)
		return
	if AssetVfx.pick("razor_leaf", lib.profile("razor_leaf"), "travel") != "":
		push_error("Razor Leaf must retain its distinct leaf silhouette")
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
	layer.clear()
	layer.queue_free()
	var arena = ArenaView.new()
	root.add_child(arena)
	arena.queue_free()
	print("Asset VFX: %d profiles, %d atlas animations used" % [lib.profile_ids().size(), used.size()])
	quit(0)
