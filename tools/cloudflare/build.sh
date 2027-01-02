#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
source_ref="${1:-HEAD}"
source_commit="$(git -C "$repo_root" rev-parse "$source_ref")"
notes_commit="$(git -C "$repo_root" log -1 --format=%H "$source_commit" -- tools/cloudflare/release_notes.json)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/creature-arena-pages.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$work_dir/source" "$work_dir/source/build/web"
# Export only the committed tree. Local official reference sprites and in-progress edits cannot enter the web package.
git -C "$repo_root" archive "$source_commit" | tar -xf - -C "$work_dir/source"
# The optional art package is git-ignored, so copy the installed species into the staged tree.
cp -R "$repo_root/assets/pokemon/." "$work_dir/source/assets/pokemon/"
godot --headless --editor --quit --path "$work_dir/source" > "$work_dir/import.log" 2>&1 || {
  cat "$work_dir/import.log" >&2
  exit 1
}
godot --headless --path "$work_dir/source" --export-release "Web (Cloudflare Pages)" "$work_dir/source/build/web/index.html" > "$work_dir/export.log" 2>&1 || {
  cat "$work_dir/export.log" >&2
  exit 1
}
ARENA_SOURCE_COMMIT="$source_commit" ARENA_RELEASE_NOTES_COMMIT="$notes_commit" \
  python3 "$work_dir/source/tools/cloudflare/package.py" "$work_dir/source/build/web" "$repo_root/build/cloudflare"

# Build the story adventure from the same archive as the room server and main client.
(
  cd "$work_dir/source"
  # Every test module except those that need aiohttp, which this machine lacks (test_deploy_deps.py).
  (cd adventure && PYTHONPATH=server:tests:tools python3 -m unittest test_battle_start test_battle_bar test_battle_sizes test_growth test_prologue test_talk test_couch_talk test_warmup test_tide_story test_ranch_story test_lake_story test_lake_hut test_lake_walks test_lake_folk test_lake_apart test_lake_carp test_lake_presses test_lake_played test_lake_second_round test_little_one test_map_starfall_lake test_solo test_direct test_wild test_life test_fishing test_encounter test_journey test_temperament test_trail test_couch test_signs test_comfort test_skills test_zones test_saves test_progression test_chapter1_species test_chapter1_world test_chapter2_species test_chapter2_world test_maple_gym test_chapter3_species test_chapter3_world test_chapter4_species test_chapter4_world test_chapter5_species test_chapter5_world test_party test_spread test_deploy_deps test_result_growth test_release test_after_battle_together test_journal_way test_ranch_dusk test_meadow_picture test_one_picture test_shared_play test_shop test_layout test_action_button test_split_view test_couch_core test_arena_build test_coop_boss test_build_id test_terrain_art test_story_audio test_battle_intro test_spare test_wild_join test_ai_ally test_modes test_people test_shared_hand test_speakers test_titles test_town_shared test_weather test_walk_corner test_map_detail test_mounts test_steeds test_swimmers test_ranch_life test_fog_story test_bay_story test_valley_story test_villagers_apart test_web_names test_school_story test_north_story test_maple_town test_gyms test_translation test_stand_ins test_eggs test_egg_edges test_eggs_view test_shores test_last_blow test_left_alone test_labels test_small_screen test_picture test_shared_looks test_couch_sides test_rewind test_keycaps test_rooms test_lit_by test_place_texts test_on_top test_shop_button test_daylight test_wind test_shift test_hush test_imports test_doorways test_start_sheets test_firelight test_arrival test_battle_trainers test_bond test_bond_view test_choices test_comeback test_costumes test_exits test_faces test_friend_first test_homes test_match_close test_menu_pages test_pad_order test_pair_play test_records test_registry test_room_clock test_sending test_served_files test_sprite_bakery test_sprout test_story_order test_story_partners test_timing test_together test_together_talk test_unread_talks test_story_for_both test_out_of_the_way test_companion_news test_advice test_long_talks test_gestures test_placing test_map_windmill_meadow test_meadow_story test_meadow_edges test_meadow_view test_meadow_presses test_face_marks test_presses test_map_ranch test_ranch_letter test_ranch_eggs test_ranch_lines test_ranch_flock test_ranch_acts test_panel_clock test_wind_after test_ranch_presses test_give_way test_page_names test_shown_is_done test_rod test_map_tide_town test_tide_folk test_tide_grill test_tide_letters test_tide_view test_tide_presses test_bay_brigade test_bay_director test_bay_ends test_bay_folk test_bay_ground test_bay_presses test_bay_works test_fog_apart test_fog_dream test_fog_woods_folk test_fog_woods_left test_fog_woods_map_presses test_fog_woods_presses test_map_fog_woods test_map_shipwreck_bay test_reveal test_roadworks test_waits test_grove test_journal_words test_scenery test_somebody test_staging test_staging_far test_big_ones test_fog_weezing_presses test_lake_third_round test_carried_over test_map_mist_pines test_mist_pines_presses test_pines_seek test_map_red_rock_valley test_red_rock_valley_presses test_map_north_wind test_north_eggs test_north_presses test_maple_eggs test_maple_folk test_maple_presses test_maple_story test_maple_old_saves test_decided_alone test_beside test_story_goes_on test_beside_settles test_loading_places test_first_playtest test_next_up) 2>&1 | tee "$work_dir/tests.log"
  # The server only logs a page that it could not make; see tools/ci/test_adventure.sh.
  if grep -q "Sending to seat [01] failed" "$work_dir/tests.log"; then exit 1; fi
  node adventure/tests/ceremony_test.mjs
  bash adventure/build_battle.sh
  # Stamp the client with the same commit id that the server reports (see build_id.py).
  ARENA_SOURCE_COMMIT="$source_commit" python3 adventure/server/package_web.py "$repo_root/build/cloudflare"
)
