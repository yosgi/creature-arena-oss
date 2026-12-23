extends "res://tests/support/creature_suite.gd"

# A creature described by one community pack: it must battle, hatch and show its texts without any other file. Uses the
# example of docs/adding_creatures.md, so the guide cannot go stale.

const CommunityPacks := preload("res://scripts/content/community_packs.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const EXAMPLE := "res://docs/examples/community/mossling.json"
const INDEX := "user://test_community_index.json"


func _initialize() -> void:
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CommunityPacks.INDEX))
	index["packs"].append(EXAMPLE)
	var file := FileAccess.open(INDEX, FileAccess.WRITE)
	file.store_string(JSON.stringify(index))
	file.close()
	CommunityPacks.index_path = INDEX
	IdentityData.reload()
	Loc.reload_tables()

	var cfg = BattleConfig.load_default()
	check(cfg.merge_issues.is_empty(), "the pack merges without issues %s" % [cfg.merge_issues])
	check(IdentityData.issues().is_empty(), "its identity loads %s" % [IdentityData.issues()])
	var content = ContentIndex.load_default()
	check(content.validate().is_empty(), "it can be obtained from an egg pool %s" % [content.validate()])
	check(content.form_for("mossling", 1) == "mossling", "the collection knows its form")
	for locale in Loc.LOCALES:
		Loc.set_locale(locale)
		for key in ["pokemon.mossling.stage1", "move.mossling_leaf_toss", "move.mossling_leaf_toss.desc"]:
			check(Loc.table(locale).has(key), "%s has %s" % [locale, key])

	var data: Dictionary = cfg.data.duplicate(true)
	data["teams"]["player"] = ["mossling", "pikachu", "squirtle"]
	data["teams"]["opponent"] = ["charmander", "pidgey", "geodude"]
	var sim = BattleSim.new(BattleConfig.from_dict(data), 7)
	var used := {}
	for i in 1800:
		sim.step()
		for event in sim.drain_events():
			for value in event.values():
				if str(value).begins_with("mossling_"):
					used[str(value)] = true
	check(not used.is_empty(), "it uses its moves in battle (%s)" % [used.keys()])

	CommunityPacks.index_path = CommunityPacks.INDEX
	DirAccess.remove_absolute(ProjectSettings.globalize_path(INDEX))
	finish("test_community_pack")
