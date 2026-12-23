extends SceneTree

# Takes screenshots of roles and identities; needs a display:
#   godot --path . -s res://tests/demos/identity_ui_demo.gd -- --out=<dir> [--locale=zh_CN|en]
# Dex list and details, team page, and an arena with role badges, counters and zones, at the 360x640
# window of the project. Missing design texts get samples in memory, only to check the layout.

const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
const TeamPicker := preload("res://scripts/app/team_picker_screen.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const UiMock := preload("res://tests/support/ui_mock_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")


class FakeProgress extends RefCounted:
	var content = null
	var unlocked: Dictionary = {}

	func dex_state(fid: String) -> String:
		if not content.has_form(fid):
			return "unseen"
		if unlocked.has(content.family_of(fid)):
			return "unlocked"
		return "seen" if int(content.form(fid).get("dex", 0)) % 3 == 0 else "unseen"

	func dex_counts() -> Dictionary:
		var counts := {"unseen": 0, "seen": 0, "unlocked": 0}
		for f in content.forms:
			var st := dex_state(str((f as Dictionary)["id"]))
			counts[st] = int(counts[st]) + 1
		return counts

	func is_family_unlocked(fam: String) -> bool:
		return unlocked.has(fam)

	func is_family_known(fam: String) -> bool:
		return unlocked.has(fam)

	func family_display_name(fam: String) -> String:
		return content.family_name(fam)

	func get_team() -> Array:
		return ["pikachu", "squirtle", "bulbasaur"]


var out_dir := "user://identity_shots"
var locale := "zh_CN"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--locale="):
			locale = a.substr(9)
	DirAccess.make_dir_recursive_absolute(out_dir)
	Loc.set_locale(locale)
	_sample_design()
	ThemeDB.fallback_font = Loc.font()
	_run.call_deferred()


func _sample_design() -> void:
	var samples := {
		"playstyle": ["Plants seed marks with ranged shots, then cashes them in with a charged area attack.", "远程射击种下种子标记，再用蓄力范围攻击兑现。"],
		"strength": ["Safe pressure from range; marked targets take extra damage.", "远距离安全压制；被标记的目标受到额外伤害。"],
		"weakness": ["Slow wind-up; fragile when a Speedster gets close.", "前摇较慢；被敏捷型贴身时很脆。"],
		"counter": ["Step out of the warning area and dive during its charge.", "离开预警区，趁蓄力空档切入。"],
		"evolve": ["Marks last longer and the charged blast covers a wider area.", "标记持续更久，蓄力爆发范围更大。"],
	}
	for field in samples:
		var key := "identity.ivysaur.%s" % field
		if not Loc.has_key(key):
			(Loc.table("en") as Dictionary)[key] = samples[field][0]
			(Loc.table("zh_CN") as Dictionary)[key] = samples[field][1]


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _frames(6)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	print("shot ", path, " ", img.get_size())


func _run() -> void:
	var content = ContentIndex.load_default()
	var p := FakeProgress.new()
	p.content = content
	for fam in ["bulbasaur", "pikachu", "weedle", "squirtle", "charmander", "clefairy", "machop"]:
		p.unlocked[fam] = true
	var dex: Control = PokedexScreen.new()
	dex.setup(p)
	root.add_child(dex)
	await _shot("dex_list")
	dex.set_filter("role", "speedster")
	await _shot("dex_filter_speedster")
	dex.clear_filters()
	dex.open_detail("ivysaur", false)
	await _shot("dex_detail_ivysaur")
	await _frames(2)
	dex.detail_scroll.scroll_vertical = 520
	await _shot("dex_detail_ivysaur_scrolled")
	dex.open_detail("raichu", false)
	await _shot("dex_detail_raichu")
	dex.open_detail("kakuna", false)
	await _frames(4)
	dex.detail_scroll.scroll_vertical = 100000
	await _shot("dex_detail_kakuna_evolve")
	dex.queue_free()
	await _frames(2)
	var picker: Control = TeamPicker.new()
	picker.setup(null, ["pikachu", "squirtle", "bulbasaur"], p)
	root.add_child(picker)
	await _shot("team_picker")
	picker.queue_free()
	await _frames(2)
	# Arena: five role badges, counters, friendly and hostile zones
	var sim = UiMock.new()
	sim.drain_events()
	var roles := ["attacker", "defender", "supporter"]
	var opp_roles := ["speedster", "all_rounder", "ranged"]
	for i in 3:
		if sim.units.has("player_%d" % i):
			sim.units["player_%d" % i].role = roles[i]
		if sim.units.has("opponent_%d" % i):
			sim.units["opponent_%d" % i].role = opp_roles[i]
	sim.units["player_0"].identity_state = {"counters": {"static": {"n": 3, "t": 1.0}}}
	sim.units["opponent_0"].identity_state = {"counters": {"momentum": {"n": 7, "t": 1.0}}}
	sim.zones = [
		{"id": "z1", "owner_id": "opponent_0", "side": "opponent", "position": sim.units["player_0"].position + Vector2(10, -20), "radius": 70.0,
			"time_left": 2.5, "duration": 4.0, "affects": "enemy", "vfx": "", "type": "poison"},
		{"id": "z2", "owner_id": "player_0", "side": "player", "position": sim.units["player_0"].position + Vector2(-120, 60), "radius": 55.0,
			"time_left": 3.0, "duration": 3.0, "affects": "ally", "vfx": "", "type": "fairy"},
	]
	var view: Node2D = ArenaView.new()
	root.add_child(view)
	var hud: Control = BattleHud.new()
	root.add_child(hud)
	await _frames(1)
	view.setup(sim, null)
	hud.setup(sim, "player")
	hud.set_arena_view(view)
	await _frames(20)
	view.handle_event({"type": "identity_proc", "unit_id": "player_0", "side": "player", "family": "pikachu", "effects": [{"do": "chain"}],
		"target_id": "opponent_0", "position": sim.units["opponent_0"].position, "to": [sim.units["opponent_0"].position + Vector2(80, 20)], "vfx": "", "sfx": ""})
	await _shot("arena_identity")
	quit(0)
