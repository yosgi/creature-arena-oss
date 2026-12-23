extends SceneTree

# 依次以子进程运行全部 headless 测试，任一失败则以非零退出。
# await 之后的脚本错误会让子进程停在主循环而不退出：用 --quit-after 兜底，
# 并扫描输出中的脚本/引擎错误，出现即判失败。
const MAX_FRAMES := "8000"
const ERROR_MARKERS := ["SCRIPT ERROR", "ERROR:", "Parse Error"]
# 被 --quit-after 截断的子进程也以 0 退出，所以必须看到套件自己打印的通过标记
const PASS_MARKERS := ["PASS", ": OK ("]
const TESTS := [
	"res://tests/battle/test_battle_core.gd",
	"res://tests/battle/test_battle_cards.gd",
	"res://tests/battle/test_battle_v3.gd",
	"res://tests/battle/test_battle_2v2.gd",
	"res://tests/battle/test_coop_boss_2v1.gd",
	"res://tests/battle/test_battle_v5.gd",
	"res://tests/battle/test_ultimate_patterns.gd",
	"res://tests/view/test_combat_feel.gd",
	"res://tests/view/test_combat_expression.gd",
	"res://tests/battle/test_combat_choices.gd",
	"res://tests/view/test_combat_readability.gd",
	"res://tests/view/test_battle_report.gd",
	"res://tests/view/test_battle_awards.gd",
	"res://tests/battle/test_positioning_pressure.gd",
	"res://tests/battle/test_ai_foundations.gd",
	"res://tests/battle/test_ai_engagement.gd",
	"res://tests/battle/test_movement_planning.gd",
	"res://tests/creatures/test_identity_core.gd",
	"res://tests/creatures/test_identity_data.gd",
	"res://tests/creatures/test_identity_a_ref.gd",
	"res://tests/creatures/test_identity_a.gd",
	"res://tests/creatures/test_identity_b.gd",
	"res://tests/creatures/test_identity_c.gd",
	"res://tests/creatures/test_identity_d.gd",
	"res://tests/creatures/test_identity_e1.gd",
	"res://tests/creatures/test_identity_e2.gd",
	"res://tests/creatures/test_identity_e3.gd",
	"res://tests/creatures/test_identity_e4.gd",
	"res://tests/progress/test_pve_rules.gd",
	"res://tests/view/test_view_sprites.gd",
	"res://tests/view/test_view_arena.gd",
	"res://tests/view/test_ui_hud.gd",
	"res://tests/view/test_mobile_battle_hud.gd",
	"res://tests/view/test_ui_identity.gd",
	"res://tests/app/test_app_net.gd",
	"res://tests/app/test_app_sessions.gd",
	"res://tests/app/test_app_coop.gd",
	"res://tests/app/test_prebattle_ui.gd",
	"res://tests/app/test_app_settings.gd",
	"res://tests/app/test_i18n_tables.gd",
	"res://tests/app/test_i18n_lint.gd",
	"res://tests/app/test_menu_story.gd",
	"res://tests/view/test_audio_sfx.gd",
	"res://tests/view/test_music_recovery.gd",
	"res://tests/progress/test_progress_save.gd",
	"res://tests/progress/test_progress_interleave.gd",
	"res://tests/progress/test_progress_content.gd",
	"res://tests/progress/test_progress_service.gd",
	"res://tests/progress/test_eggs.gd",
	"res://tests/app/test_eggs_ui.gd",
	"res://tests/app/test_progress_ui.gd",
	"res://tests/app/test_team_picker.gd",
	"res://tests/app/test_touch_list.gd",
	"res://tests/app/test_touch_screens.gd",
	"res://tests/app/test_pokedex.gd",
	"res://tests/creatures/test_roster_100.gd",
	"res://tests/creatures/test_johto_chikorita.gd",
	"res://tests/creatures/test_johto_cyndaquil.gd",
	"res://tests/creatures/test_johto_totodile.gd",
	"res://tests/creatures/test_johto_sentret.gd",
	"res://tests/creatures/test_johto_hoothoot.gd",
	"res://tests/creatures/test_johto_ledyba.gd",
	"res://tests/creatures/test_johto_spinarak.gd",
	"res://tests/creatures/test_johto_crobat.gd",
	"res://tests/creatures/test_johto_chinchou.gd",
	"res://tests/creatures/test_johto_pichu.gd",
	"res://tests/creatures/test_johto_cleffa.gd",
	"res://tests/creatures/test_johto_igglybuff.gd",
	"res://tests/creatures/test_johto_togepi.gd",
	"res://tests/creatures/test_johto_natu.gd",
	"res://tests/creatures/test_johto_mareep.gd",
	"res://tests/creatures/test_johto_bellossom.gd",
	"res://tests/creatures/test_johto_marill.gd",
	"res://tests/creatures/test_johto_sudowoodo.gd",
	"res://tests/creatures/test_johto_politoed.gd",
	"res://tests/creatures/test_johto_hoppip.gd",
	"res://tests/creatures/test_johto_aipom.gd",
	"res://tests/creatures/test_johto_sunkern.gd",
	"res://tests/creatures/test_johto_yanma.gd",
	"res://tests/creatures/test_johto_wooper.gd",
	"res://tests/creatures/test_johto_espeon.gd",
	"res://tests/creatures/test_johto_umbreon.gd",
	"res://tests/creatures/test_johto_murkrow.gd",
	"res://tests/creatures/test_johto_slowking.gd",
	"res://tests/creatures/test_johto_misdreavus.gd",
	"res://tests/creatures/test_johto_unown.gd",
	"res://tests/creatures/test_johto_wobbuffet.gd",
	"res://tests/creatures/test_johto_girafarig.gd",
	"res://tests/creatures/test_johto_pineco.gd",
	"res://tests/creatures/test_johto_dunsparce.gd",
	"res://tests/creatures/test_johto_gligar.gd",
	"res://tests/creatures/test_johto_steelix.gd",
	"res://tests/creatures/test_johto_snubbull.gd",
	"res://tests/creatures/test_johto_qwilfish.gd",
	"res://tests/creatures/test_johto_scizor.gd",
	"res://tests/creatures/test_johto_shuckle.gd",
	"res://tests/creatures/test_johto_heracross.gd",
	"res://tests/creatures/test_johto_sneasel.gd",
	"res://tests/creatures/test_johto_teddiursa.gd",
	"res://tests/creatures/test_johto_slugma.gd",
	"res://tests/creatures/test_johto_swinub.gd",
	"res://tests/creatures/test_johto_corsola.gd",
	"res://tests/creatures/test_johto_remoraid.gd",
	"res://tests/creatures/test_johto_delibird.gd",
	"res://tests/creatures/test_johto_mantine.gd",
	"res://tests/creatures/test_johto_skarmory.gd",
	"res://tests/creatures/test_johto_houndour.gd",
	"res://tests/creatures/test_johto_kingdra.gd",
	"res://tests/creatures/test_johto_phanpy.gd",
	"res://tests/creatures/test_johto_porygon2.gd",
	"res://tests/creatures/test_johto_stantler.gd",
	"res://tests/creatures/test_johto_smeargle.gd",
	"res://tests/creatures/test_johto_hitmontop.gd",
	"res://tests/creatures/test_johto_smoochum.gd",
	"res://tests/creatures/test_johto_elekid.gd",
	"res://tests/creatures/test_johto_magby.gd",
	"res://tests/creatures/test_johto_miltank.gd",
	"res://tests/creatures/test_johto_blissey.gd",
	"res://tests/creatures/test_johto_raikou.gd",
	"res://tests/creatures/test_johto_entei.gd",
	"res://tests/creatures/test_johto_suicune.gd",
	"res://tests/creatures/test_johto_larvitar.gd",
	"res://tests/creatures/test_johto_lugia.gd",
	"res://tests/creatures/test_johto_ho_oh.gd",
	"res://tests/creatures/test_johto_celebi.gd",
	"res://tests/creatures/test_johto_roster_audit.gd",
	"res://tests/creatures/test_hoenn_first_wave.gd",
	"res://tests/creatures/test_hoenn_popular_routes.gd",
	"res://tests/creatures/test_hoenn_interactions.gd",
	"res://tests/creatures/test_moves_canon.gd",
	"res://tests/server/test_server_rooms.gd",
	"res://tests/server/test_server_real_core.gd",
	"res://tests/server/test_server_abuse.gd",
	"res://tests/server/test_server_v3.gd",
	"res://tests/server/test_server_coop.gd",
	"res://tests/server/test_coop_duels.gd",
	"res://tests/app/test_integration.gd",
]


func _init() -> void:
	var failed: Array[String] = []
	var project_dir := ProjectSettings.globalize_path("res://")
	for test_path in TESTS:
		if not FileAccess.file_exists(test_path):
			printerr("MISSING ", test_path)
			failed.append(test_path)
			continue
		var output: Array = []
		var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", project_dir, "--quit-after", MAX_FRAMES, "-s", test_path], output, true)
		var has_error := false
		var has_pass := false
		for chunk in output:
			print(chunk)
			for marker in ERROR_MARKERS:
				if str(chunk).contains(marker):
					has_error = true
			for marker in PASS_MARKERS:
				if str(chunk).contains(marker):
					has_pass = true
		var note := " (errors in output)" if has_error else (" (no pass marker)" if not has_pass else "")
		print("%s -> exit %d%s" % [test_path, code, note])
		if code != 0 or has_error or not has_pass:
			failed.append(test_path)
	if failed.is_empty():
		print("ALL TESTS PASSED (%d suites)" % TESTS.size())
		quit(0)
	else:
		printerr("FAILED: ", ", ".join(failed))
		quit(1)
