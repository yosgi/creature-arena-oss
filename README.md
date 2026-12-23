# Creature Arena

English | [简体中文](README.zh-CN.md)

Creature Arena (in-game title: *Pokémon Rumblefield*) is a fan-made game with two connected parts:

- **Auto-battler.** A Godot 4.7 arena game. Creatures move and fight on their own; you steer the battle with swaps, shields, partner calls, evolution and ultimates. Play solo against the AI, 1v1 or 2v2 with friends, or a two-player challenge.
- **Story adventure.** An open-world adventure for the browser. Explore towns and wild areas, catch partners, solve events and challenge gyms, alone with an AI companion, on one screen with two controllers, or over the network. Its Python server runs the Godot battle core headless as the referee, and the page embeds the Godot web export for the battle view.

> **Unofficial, non-commercial fan project.** It is not affiliated with, endorsed by or licensed by Nintendo, Creatures Inc., GAME FREAK inc., The Pokémon Company or CHUNSOFT. Pokémon names, characters and trademarks belong to their owners. No permission from any rights holder is claimed.

Most code comments, design documents and story text are in Chinese. The auto-battler can be played in English or Chinese; the story adventure is in Chinese.

## Setup

You need [Godot 4.7.2](https://godotengine.org/). The story adventure also needs Python 3.11, the matching Godot web export templates, and Node.js 22 for some tests.

1. **Install the optional art package.** The Pokémon sprites are not in this repository. The art repository has no public address yet, so the URL is a placeholder:

   ```sh
   python3 tools/install_art.py /path/to/creature-arena-assets
   python3 tools/install_art.py https://example.com/OWNER/creature-arena-assets.git
   ```

   Without it the auto-battler uses placeholder figures. The story adventure does not start without it.

2. **Import the project once.**

   ```sh
   godot --headless --path . --import
   ```

## Run

**Auto-battler, solo**

```sh
godot --path .
```

**Auto-battler with friends.** Export the web client and start the room server, then open `http://localhost:8080/` in two browsers:

```sh
mkdir -p build/web
godot --headless --path . --export-release "Web (Cloudflare Pages)" build/web/index.html
godot --headless --path . -s res://server/server_main.gd -- --web-root=build/web
```

**Story adventure**

```sh
python3 -m pip install -r adventure/requirements.txt
bash adventure/build_battle.sh
python3 adventure/server/server.py
```

Then open `http://127.0.0.1:8867/`. See the [adventure guide](adventure/README.md) for controls and LAN play.

**macOS app.** `bash tools/macos/build.sh` wraps both parts into one local app. See [its notes](tools/macos/README.md).

### Service addresses

Nothing points at a hosted service. To use your own:

| Setting | Used for | Default |
| --- | --- | --- |
| `api_base_url` in `data/client_config.json` | Room server used by the game client | Empty: same origin on the web, `http://localhost:8080` on desktop |
| `site_url` in `data/client_config.json` | Pages the desktop app opens in a browser | `http://localhost:8080` |
| `PROLOGUE_WS_URL` | Room address written into the static adventure build | `ws://localhost:8081/ws` |
| `ADVENTURE_SITE` | Online adventure address in the macOS app | `http://127.0.0.1:8080/prologue/` |

[The server reference](docs/server_runbook.md) lists the server options.

## Test

Install the art package and import the project first. Without it, both runners skip the suites that check real sprites. They read the same `# suite:` comments, described in `tools/ci/run_tests.sh`.

```sh
godot --headless --path . -s res://tests/run_all.gd    # one after another, needs only Godot
tools/ci/run_tests.sh                                  # what CI runs, in parallel
tools/ci/test_adventure.sh             # story adventure
node adventure/tests/ceremony_test.mjs
python3 tools/cloudflare/test_package.py               # web packaging
```

## Layout

| Path | Content |
| --- | --- |
| `scripts/battle/` | Battle core: rules, unit AI, tactics. Shared by client and server |
| `scripts/view/`, `scripts/ui/`, `scripts/app/` | Arena rendering, battle HUD, menus and network client |
| `scripts/progress/` | Saves, egg hatching, random opponents |
| `server/` | Headless room server |
| `data/` | Balance values, rosters, moves, translations |
| `tests/` | Headless Godot tests |
| `adventure/` | Story adventure: Python server, `web/` client, `art_gen/` creature generators |
| `tools/cloudflare/` | Static web packaging and the Move Gallery page |
| `tools/macos/` | macOS wrapper |
| `assets/`, `asset_library/` | Game assets and the original CC0 packs |
| `docs/` | Design and protocol documents |

Good starting points are the [battle contract](docs/battle_contract.md), the [network protocol](docs/net_protocol.md) and the [open-world design](docs/open_world_adventure.md).

## Licences

- Code: [MIT](LICENSE).
- Art, audio and fonts are **not** covered by MIT. See [ASSET_LICENSES.md](ASSET_LICENSES.md) and the [asset inventory](assets/ASSETS.md).
- Some sounds are by leohpaz, used under CC BY 4.0.
