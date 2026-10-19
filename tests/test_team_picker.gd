extends SceneTree

const TeamPicker := preload("res://scripts/app/team_picker_screen.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleSim := preload("res://scripts/battle/battle_sim.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var picker := TeamPicker.new()
	picker.setup(SpriteLibrary.new(), ["pikachu", "squirtle", "bulbasaur"])
	root.add_child(picker)
	await process_frame
	if picker.entries.size() != 44 or picker.entry_buttons.size() != 44:
		printerr("team picker does not list 44 families")
		quit(1)
		return
	picker._select_species("vulpix")
	if picker.selected[0] != "vulpix":
		printerr("team picker failed to select Vulpix")
		quit(1)
		return
	var cfg = BattleConfig.load_default()
	var teams: Dictionary = cfg.section("teams")
	teams["player"] = picker.selected.duplicate()
	cfg.data["teams"] = teams
	var sim = BattleSim.new(cfg, 123)
	if sim.get_active_unit("player") == null or sim.get_active_unit("player").creature_id != "vulpix":
		printerr("selected team did not start battle")
		quit(1)
		return
	print("test_team_picker: OK (44 choices, selected team starts battle)")
	picker.queue_free()
	quit(0)
