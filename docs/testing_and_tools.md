# Testing and tools

Run all commands from the repository root. The [README](../README.md#developing) explains how to install
Godot, the Python modules and the optional art package.

## Tests

| Command | Runs |
| --- | --- |
| `tools/ci/run_tests.sh` | All Godot suites, as in CI |
| `tools/ci/run_tests.sh nonserver tests/view/test_view_arena.gd` | One suite. Use `server` for suites in `tests/server/` |
| `godot --headless --path . -s res://tests/run_all.gd` | All Godot suites one after another, without a shell |
| `tools/ci/test_adventure.sh [module ...]` | Python tests of the story adventure |
| `node adventure/tests/ceremony_test.mjs` | A test of a browser module |
| `python3 tools/ci/check_docs.py` | Links and file paths in Markdown |
| `python3 tools/cloudflare/test_package.py` | The web package builder |

Import the project once before the first run: `godot --headless --path . --import`.

Each suite is a script that ends with an exit code. A comment such as `# suite: needs-art` tells the
runners how to treat it. The first lines of `tools/ci/run_tests.sh` list these tags and all environment
variables, such as `TEST_JOBS` for the number of parallel processes.

Server suites use fixed ports. Never run two of them at once.

The runners give every suite an empty home folder, so your own saves stay as they are. A suite that you start
directly with `godot -s` uses your real `user://`. If it opens the main scene or the default save, it must keep
`tests/support/own_saves.gd`, as `tests/app/test_integration.gd` does.

| Directory | Tests |
| --- | --- |
| `tests/battle/` | The battle core and its balance limits |
| `tests/creatures/` | Data of creatures, moves and identities |
| `tests/progress/` | Saves, eggs, challenges |
| `tests/app/`, `tests/view/` | Screens, translations, arena and effects |
| `tests/server/` | The room server over real connections |
| `tests/support/`, `tests/demos/` | Helpers, and scenes for looking at |
| `adventure/tests/` | The story adventure. The `*_smoke.cjs` files play it in a real browser |

`.github/workflows/test.yml` runs the suites for every pull request. Godot tests that need the art
package are skipped unless the repository variable `ART_REPO_URL` is set. The story tests need no art.

## Balance

A win rate from simulated battles shows where to look. It does not prove that a creature is fun or fair
for people: both sides are played by the computer.

| Tool | Answers |
| --- | --- |
| `tools/balance/round_robin.py` | How does each family do against all others in 1v1? |
| `tools/balance/trace_line.gd` | Why does one family win or lose? |
| `tools/balance/probe.gd` | How do the default teams do over many seeds? |
| `tools/balance/pacing_probe.gd` | How long are battles, how often does anyone act? |
| `tools/balance/canon_stats.py` | How do our values compare with the original base stats? |
| `tools/ai_audit/` | Does the unit AI get stuck, miss or waste moves? See [its notes](../tools/ai_audit/README.md) |
| `adventure/tools/balance_report.py` | Experience, catch rates and money in the story. With `--battles` also win rates |

Change one value at a time and use many seeds. The effect of a multiplier is rarely even: a small step
can turn a hard battle into a hopeless one.

## Content

| Tool | Does |
| --- | --- |
| `tools/moves/build_moves.py` | Writes the canon moves. See [its notes](../tools/moves/README.md) |
| `tools/identity_audit.py` | Writes an overview of all identities to `build/identity_audit.md`, in Chinese |
| `adventure/tools/field_catalog.gd` | Exports creature values for the story. Run it after changing creatures or moves |
| `adventure/tools/verify_field_forms.gd` | Checks the story's forms against the battle data |
| `adventure/tools/walk_audit.py` | Walks and rides over every map to find places where players get stuck |
| `adventure/tools/art_gen/` | Draws the original creatures and writes their packs |
| `tools/vfx/`, `tools/audio/render_combat_cues.py` | Make effect images, effect profiles and project sounds |
| `tools/subset_cjk_font.py` | Rebuilds the font after new Chinese characters |
| `tools/install_art.py` | Installs the art package |
| `tools/move_gallery/` | Records moves for the web gallery. See [its notes](../tools/move_gallery/README.md) |

## Looking at the game

The scripts in `tests/demos/` open scenes with fixed content, for example the arena with
`godot --path . res://tests/demos/view_demo.tscn`. The first lines of each script explain its options.
`adventure/tools/terrain_shots.cjs` takes pictures of the story maps.

`adventure/tools/stage/stage.py` opens any scene of the story in a hidden browser, plays it from the
keyboard, photographs whole maps and joins the pictures of a scene into one sheet. Its head comment
lists the commands; `adventure/tools/stage/scenes/` holds the scenes. What a finished map has to look
like is in [map polish](../adventure/docs/map_polish.md).

## Packages

| Package | Command |
| --- | --- |
| Web client | `tools/cloudflare/build.sh`, see [Server operation](server_runbook.md#publishing-the-web-client) |
| Battle view of the story | `adventure/build_battle.sh` |
| Website | `python3 site/build.py`, see [its notes](../site/README.md) |
| macOS app with both parts | `tools/macos/build.sh`, see [its notes](../tools/macos/README.md) |
