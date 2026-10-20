extends SceneTree

# 编队界面：44 条进化线的阶段 1 形态；接入进度服务时只允许已解锁进化线（未解锁按钮禁用并写出解锁关卡），
# 首通解锁后可选；所选队伍能直接开战（1v1 match）。无进度服务时为旧版预览（全部可选，兼容旧调用方）。
# 运行：godot --headless --path . -s res://tests/test_team_picker.gd

const TeamPicker := preload("res://scripts/app/team_picker_screen.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const ProgressService := preload("res://scripts/progress/progress_service.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const SoloSession := preload("res://scripts/app/solo_session.gd")

class WonSim extends RefCounted:
	var is_over := true
	var winner_team := "A"


var failures: Array[String] = []
var checks := 0


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# 旧版预览（app_main 旧入口仍可调用 setup(sprites, team)）
	var preview := TeamPicker.new()
	preview.setup(SpriteLibrary.new(), ["pikachu", "squirtle", "bulbasaur"])
	root.add_child(preview)
	await process_frame
	_check(preview.entries.size() == 44 and preview.entry_buttons.size() == 44, "picker lists 44 families")
	preview._select_species("vulpix")
	_check(preview.selected[0] == "vulpix", "preview mode: any family selectable")
	preview.queue_free()

	# 接入进度：只有起始 3 条可选
	var svc = ProgressService.new(Backends.MemoryBackend.new())
	svc.accepted_sim_scripts.append(WonSim)
	svc.load_progress()
	var picker := TeamPicker.new()
	picker.setup(null, [], svc)
	root.add_child(picker)
	await process_frame
	_check(picker.selected == svc.get_team(), "progress mode starts from the saved team")
	var enabled := 0
	for fam in picker.entry_buttons:
		if not (picker.entry_buttons[fam] as Button).disabled:
			enabled += 1
	_check(enabled == 3, "only 3 starter lines enabled (%d)" % enabled)
	picker._select_species("vulpix")
	_check(not picker.selected.has("vulpix"), "locked Vulpix cannot join")
	var confirmed: Array = []
	picker.team_confirmed.connect(func(team: Array) -> void: confirmed.append(team))
	# 首通 stage_12 前置太远：直接按链路通关到 stage_12
	for sid in ["stage_01", "stage_02", "stage_03", "stage_04", "stage_05", "stage_06", "stage_07", "stage_08", "stage_09", "stage_10", "stage_12"]:
		var b: Dictionary = svc.begin_stage(sid)
		var won := WonSim.new()
		svc.bind_battle(str(b["battle_id"]), won)
		svc.settle(sid, str(b["battle_id"]), won)
	picker.refresh_texts()
	_check(not (picker.entry_buttons["vulpix"] as Button).disabled, "Vulpix enabled after its stage is cleared")
	picker._select_species("vulpix")
	_check(picker.selected[0] == "vulpix", "unlocked Vulpix selected")
	(picker.find_child("Save", true, false) as Button).pressed.emit()
	_check(confirmed.size() == 1 and (confirmed[0] as Array)[0] == "vulpix", "team_confirmed emits the chosen team")
	_check(bool(svc.set_team(confirmed[0])["ok"]), "chosen team accepted by progress")

	# 所选队伍能开战（match 构造 1v1）
	var solo = SoloSession.new(BattleConfig.load_default())
	solo.setup_practice(confirmed[0])
	solo.fixed_seed = 3
	solo.start()
	_check(solo.sim != null and solo.sim.get_active_unit("player") != null and solo.sim.get_active_unit("player").creature_id == "vulpix", "selected team starts a battle")
	picker.queue_free()
	await process_frame
	if failures.is_empty():
		print("test_team_picker: OK (%d checks)" % checks)
		quit(0)
	else:
		print("test_team_picker: %d FAILED of %d checks" % [failures.size(), checks])
		quit(1)
