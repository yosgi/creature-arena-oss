extends SceneTree

const App := preload("res://scripts/app/app_main.gd")
const Bridge := preload("res://scripts/app/web_bridge.gd")
const Backends := preload("res://scripts/progress/storage_backends.gd")
const Content := preload("res://scripts/progress/content_index.gd")
const DexModel := preload("res://scripts/ui_kit/dex_model.gd")
const Pve := preload("res://scripts/progress/pve_rules.gd")
const Progress := preload("res://scripts/progress/progress_service.gd")
const Save := preload("res://scripts/progress/save_store.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", message)


func _run() -> void:
	var app := App.new()
	app.developer_mode = true
	var bridge := Bridge.new()
	var normal := Progress.new(Backends.BridgeBackend.new(bridge))
	normal.load_progress()
	normal.choose_starter("bulbasaur")
	var normal_save := bridge.local_get(Save.MAIN_KEY)
	app.bridge = bridge
	root.add_child(app)
	await process_frame
	var progress = app.progress
	_check(app.screen.find_child("DeveloperMode", true, false) != null, "the menu identifies developer mode")
	_check(not app.screen.friend_button.visible and not app.screen.saves_button.visible and app.cloud_save == null,
		"the sandbox does not connect rooms or offer player save management")
	_check(progress.content.developer_mode and progress.dex_counts()["unlocked"] == progress.content.forms.size(),
		"every Pokédex form is unlocked in the developer session")
	_check(progress.store.backend.kind() == "memory" and not progress.can_import() and not progress.can_export(),
		"developer progress is isolated from player saves")
	var official = Content.load_default()
	_check(not official.adventure_allows("rattata") and normal.dex_state("rattata") == "unseen",
		"ordinary progress still uses Adventure availability and discovery rules")
	var team := ["rattata", "sandshrew", "natu"]
	app.show_solo_hub()
	app.screen.show_team()
	var picker = app.screen.page
	_check(picker.entry_buttons.size() == progress.content.families.size(), "the developer team picker covers every route")
	for family in team:
		_check(picker.entry_buttons.has(family) and progress.is_family_unlocked(family),
			"the developer team picker includes %s" % family)
	_check(progress.set_team(team)["ok"] and progress.get_team() == team, "all routes are valid developer team picks")
	var begin: Dictionary = progress.begin_pve("normal")
	_check(begin["ok"] and begin["player_team"] == team, "single-player Adventure accepts the developer team")
	var expanded_opponents := false
	for seed in range(12):
		var next := Pve.pick(progress._encounters(), "normal", "solo", seed)
		if next.get("solo", {}).get("team", []).any(func(family): return not official.adventure_allows(family)):
			expanded_opponents = true
			break
	_check(expanded_opponents, "the developer opponent generator can draw from outside the official roster")
	if begin["ok"]:
		app._start_pve_battle(begin)
		if app.session != null and app.session.sim != null:
			var sim = app.session.sim
			var actual: Array = sim.teams["player"].map(func(uid): return sim.units[uid].creature_id)
			_check(actual == team, "the battle actually fields all three selected routes")
		else:
			_check(false, "the developer Adventure starts a battle")
	_check(bridge.local_get(Save.MAIN_KEY) == normal_save, "changing a developer team and starting a battle preserve the player save")
	app.show_pokedex_home()
	var dex = app.screen
	_check(dex.cells.size() == progress.content.forms.size(), "the developer dex renders the full catalog")
	_check(DexModel.new(normal).developer_tier("bulbasaur").is_empty(), "ordinary mode does not expose strength tiers")
	var sample: Dictionary = dex.model.developer_tier("bulbasaur")
	_check(sample.get("tier", "") in ["S", "A", "B", "C", "D"] and int(sample.get("matches", 0)) > 0,
		"the developer dex has measured tiers for released routes")
	dex.open_detail("bulbasaur")
	_check(dex.detail.find_child("DeveloperTier", true, false) != null, "the released form detail shows its tier")
	dex.open_detail("rattata")
	_check(dex.detail.find_child("DeveloperTier", true, false) == null and dex.detail.find_child("Stats", true, false) != null,
		"the catalog-only form remains usable and shows its stats without a tier")
	_check((dex.cells["rattata"]["state"] as Label).text == Loc.t("progress.dex.state.unlocked"),
		"the catalog-only tile shows its unlocked state rather than a tier")
	var unexpected := []
	for form in progress.content.forms:
		var form_id: String = form["id"]
		var ranked: bool = not dex.model.developer_tier(form_id).is_empty()
		if ranked != official.adventure_allows(official.family_of(form_id)):
			unexpected.append(form_id)
	_check(unexpected.is_empty(), "tier UI covers exactly the released routes: %s" % [unexpected])
	var tier_data: Dictionary = DexModel._read_json(DexModel.DEVELOPER_TIERS_PATH)
	var ranked_routes: Array = tier_data["results"].keys()
	var released_routes: Array = official.adventure_roster.duplicate()
	ranked_routes.sort()
	released_routes.sort()
	_check(ranked_routes == released_routes, "the benchmark contains only the released roster")
	app.start_training()
	_check(app.session.content.developer_mode and app.session.can_select_form("rattata"),
		"training still offers the full catalog and can share developer tiers")
	app.queue_free()
	await process_frame
	if failures == 0:
		print("PASS test_developer_mode")
	quit(1 if failures > 0 else 0)
