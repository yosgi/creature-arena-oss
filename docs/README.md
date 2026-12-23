# Documentation

These pages describe the project as it is now. Data files hold the numbers; the pages name the file
instead of repeating its values. When a page and the code disagree, trust the code and fix the page.

To play, start with the [project README](../README.md). For the controls of the story adventure, see
the [adventure guide](../adventure/README.md).

## Start here

| Page | Read it to |
| --- | --- |
| [Architecture](architecture.md) | Find your way around both parts, and follow a battle or a room from input to picture |
| [Contributing](../CONTRIBUTING.md) | Join in: ideas, art, text and code |
| [Code style](code_style.md) | Write code and comments that fit in |
| [Testing and tools](testing_and_tools.md) | Run the tests, simulate balance, build packages |
| [Website](../site/README.md) | Write an update, change a page, publish the site |

## Auto-battler

| Page | Covers |
| --- | --- |
| [Battle rules](battle_rules.md) | Cards, damage, statuses, terrain, the end of a battle, and the public interface of the battle core |
| [Identities](identities.md) | Roles, stances and the special rules of each evolution line, and how to write one |
| [Creatures and moves](creatures_and_moves.md) | Data files, merge order and sources |
| [Adding a creature](adding_creatures.md) | A new creature with its moves in one data file |
| [Progression](progression.md) | Eggs, solo challenges, saves and cloud backup |
| [Screens and effects](ui_and_effects.md) | Battle HUD, arena view, move effects and gamepad |
| [Localization and audio](localization_and_audio.md) | Text tables, fonts, sound effects and music |

## Online play

| Page | Covers |
| --- | --- |
| [Rooms and protocol](rooms_and_protocol.md) | Room states, HTTP and WebSocket messages, reconnecting |
| [Two-player challenge](coop.md) | The two parallel battles, the decider, local lanes and rewards |
| [Server operation](server_runbook.md) | Starting, configuring, proxying, draining and monitoring the room server |

## Story adventure

| Page | Covers |
| --- | --- |
| [Adventure guide](../adventure/README.md) | Playing, running, saves and the code layout |
| [Writing an episode](../adventure/docs/episodes.md) | Adding a story, with a complete example |
| [World and plot](../adventure/docs/STORY.md) | Source material for writers, in Chinese with an English summary. It links to the page of each region |
| [Ideas](ideas.md) | What nobody has built yet, for contributors to pick up |

## Assets

[Asset licences](../ASSET_LICENSES.md) and the [asset inventory](../assets/ASSETS.md) record who made
what and on which terms. `art/` holds contact sheets of the original creatures, written by the
generators in `adventure/tools/art_gen/`.
