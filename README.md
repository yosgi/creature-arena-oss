# Creature Arena

English | [简体中文](README.zh-CN.md)

Creature Arena (in-game title: *Pokémon Rumblefield*) is a fan-made game with two connected parts:

- **Auto-battler.** Your creatures move and fight on their own. You decide when to swap, shield, call a
  partner, evolve or use an ultimate. Play solo, 1v1 against a friend, or a challenge for two. In English
  and Chinese.
- **Story adventure.** An open world in the browser. Explore towns and wild areas, catch partners, help
  people and challenge gyms: alone with a companion, with two players on one screen, or online. In English
  and Chinese.

> **Unofficial, non-commercial fan project.** It is not affiliated with, endorsed by or licensed by Nintendo, Creatures Inc., GAME FREAK inc., The Pokémon Company or CHUNSOFT. Pokémon names, characters and trademarks belong to their owners. No permission from any rights holder is claimed.

## Play

**On a Mac**, download the app from the [releases](https://github.com/yosgi/creature-arena-oss/releases). It needs macOS 13 or
later. macOS blocks it the first time, because it is not registered with Apple: try to open it once, then
choose Open Anyway under System Settings, Privacy & Security.

**In a browser**, the [website](https://yosgi.github.io/creature-arena-oss/en/play/) has the auto-battler for one player.

There is no public server for online play yet. To change the game, or to play the story on another system,
start it from this repository:

1. Download this repository and install [Godot 4.7.2](https://godotengine.org/).
2. **Install the optional art package.** The Pokémon sprites are not in this repository:

   ```sh
   python3 tools/install_art.py https://github.com/yosgi/creature-arena-oss-assets.git
   ```

   Without it both parts work, but simple stand-ins take the place of most creatures.

3. Import the project once: `godot --headless --path . --import`

**Auto-battler, solo:**

```sh
godot --path .
```

Choose **How to play** in the menu for a short introduction.

**Story adventure.** This also needs Python 3.11 and the web export templates of Godot 4.7.2:

```sh
python3 -m pip install -r adventure/requirements.txt
bash adventure/build_battle.sh
python3 adventure/server/server.py
```

Open <http://127.0.0.1:8867/>. The [adventure guide](adventure/README.md) explains the controls and how to
play with a friend.

**Auto-battler with a friend.** Export the web client, start the room server and open
<http://localhost:8080/> in two browsers:

```sh
mkdir -p build/web
godot --headless --path . --export-release "Web (Cloudflare Pages)" build/web/index.html
godot --headless --path . -s res://server/server_main.gd -- --web-root=build/web
```

**On a Mac,** `bash tools/macos/build.sh` builds one app with both parts. See [its notes](tools/macos/README.md).

## Join in

This world is built by its fans. You can suggest an episode, a creature or a move without writing code:
[Contributing](CONTRIBUTING.md) explains how.

## Developing

The [documentation index](docs/README.md) lists all pages. Good places to start:

- [Architecture](docs/architecture.md): how the parts fit together
- [Writing an episode](adventure/docs/episodes.md): add a story to the adventure
- [Adding a creature](docs/adding_creatures.md): one data file, no game code
- [Ideas](docs/ideas.md): things nobody has built yet

Code comments and reference pages are in English. The story texts and the pages for writers are in Chinese.

| Path | Content |
| --- | --- |
| `scripts/battle/` | Battle core: rules, unit AI, tactics. Shared by client, server and story |
| `scripts/view/`, `scripts/ui/`, `scripts/app/` | Arena, battle HUD, menus and network client |
| `scripts/progress/` | Saves, eggs, random opponents |
| `server/` | Room server |
| `data/` | Balance values, creatures, moves, translations |
| `adventure/` | Story adventure: Python server, browser client, tests and tools |
| `tests/` | Godot tests |
| `tools/` | Balance, content, packaging and CI tools |
| `assets/`, `asset_library/` | Game assets and the original CC0 packs |
| `docs/` | Reference pages |
| `site/` | [Website](site/README.md): update log, Pokédex and characters, built from the game |

### Tests

```sh
tools/ci/run_tests.sh             # Godot tests, as in CI
tools/ci/test_adventure.sh        # story adventure
python3 tools/ci/check_docs.py    # links and paths in the documentation
```

Tests that need real sprites are skipped when the art package is not installed. See
[Testing and tools](docs/testing_and_tools.md).

### Service addresses

Nothing points at a hosted service. To use your own:

| Setting | Used for | Default |
| --- | --- | --- |
| `api_base_url` in `data/client_config.json` | Room server used by the game client | Empty: same origin on the web, `http://localhost:8080` on desktop |
| `site_url` in `data/client_config.json` | Pages the desktop app opens in a browser | `http://localhost:8080` |
| `PROLOGUE_WS_URL` | Room address written into the static adventure build | `ws://localhost:8081/ws` |
| `ADVENTURE_SITE` | Online adventure address in the macOS app | `http://127.0.0.1:8080/prologue/` |

[Server operation](docs/server_runbook.md) explains the server options.

## Licences

- Code, data and text: [MIT](LICENSE).
- Original art and audio: [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). Fonts and third-party files
  have their own terms. See [ASSET_LICENSES.md](ASSET_LICENSES.md) and the
  [asset inventory](assets/ASSETS.md).
- Some sounds are by leohpaz, used under CC BY 4.0.
