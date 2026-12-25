# Story adventure

An open-world story for one or two players in the browser. You walk through towns and wild areas with
your partners, meet people, solve events and challenge gyms. The Godot battle core of this repository
decides all battles. The game is in English and Chinese; choose the language on the
title page or in the settings.

- [Playing](#playing), [Running it](#running-it), [Playing on one network](#playing-on-one-network)
- [Code](#code), [Testing](#testing)
- For contributors: [Writing an episode](docs/episodes.md), [the world and its plot](docs/STORY.md) (with
  spoilers), [ideas](../docs/ideas.md)

## Playing

Choose a mode on the title page:

| Mode | |
| --- | --- |
| 单人冒险, solo | A computer-controlled companion travels with you |
| 同屏双人, one screen | Two players on one computer with gamepads or one keyboard. Not offered on phones |
| 好友联机, online | Create a room and send the link or the code to a friend |

Each player picks a trainer and a first partner. Then you are in Tide Town, together or on separate ways.
Open the journal (手记) at any time: its first page says what to do next.

### Controls

| Action | Keyboard and mouse | Gamepad |
| --- | --- | --- |
| Walk | WASD, arrow keys, or click the ground | Left stick or D-pad |
| Main action: talk, enter, fish, battle, throw a ball | E or Space | A |
| Second action, such as a throw without a battle | F | X |
| Accept an invitation | Y | Y |
| Back | Esc | B |
| Sneak | Q | Hold LB |
| Change the ball | R | RB |
| Menu | L | Press the left stick |
| Bag, journal | B, J | In the menu, change pages with LB and RB |
| Show the keys | | Back |

The button at the lower right always shows the main action for the nearest person, thing or partner. On a
phone, use the stick on the screen and tap.

**One screen, one keyboard:**

| Action | Player 1 | Player 2 |
| --- | --- | --- |
| Walk | WASD | Arrow keys |
| A, B, X, Y | F, G, R, T | K, L, I, O |
| LB, RB | Q, E | U, P |
| Menu | Tab | Enter |

Both players share one picture while they are close together. It splits when they walk apart. In a battle,
A, B, X and Y play the cards, LB uses the signature move and Start retreats.

### Good to know

- **Catching.** Usually you battle first. A beaten partner stays down for a short time, and either
  trainer can throw. When your lead partner is several levels higher, you may throw without a battle; sneaking and
  coming from behind help then.
- **Growing.** Partners that fought get full experience, the others in the team a share. Badges raise the
  level limit. Partners evolve on their own when they reach the level. Friendly duels give no experience.
- **Team.** Six partners travel with you. The first three fight. Others wait in the box.
- **Travelling.** Read the stone signpost in the middle of each area once. After that you can jump to it from
  the map.
- **Temperament.** Partners show how they feel above their heads: friendly ones come closer, shy ones run,
  and an exclamation mark means that one is about to charge.
- **Weather and time.** Some partners and events appear only at night, in rain or at low tide.
- **Playing together.** Story progress, open roads and events are shared, and partners who join in the story
  join both players. Bag, partners, badges and journal belong to each player. Decisions of the story are made
  by holding the same button together. Food and tonics work for both on one map, a friend beside you can help
  to reel in a fish, and two fit on one mount.

### Saves

The server saves every few seconds and at important moments. Use 继续冒险 (continue) or 其他存档 (other saves)
in the same browser. The browser keeps the key to your seat, so clearing its data or changing the address
loses access. An invitation link never contains that key.

A battle that was running during a restart of the server is not saved. You are back on the map.

## Running it

You need Python 3.11 and Godot 4.7.2 with its web export templates. The [main README](../README.md)
explains how to install them, and the optional art package with the Pokémon sprites. Without it most
creatures are stand-ins, drawn by `adventure/tools/stand_ins.py`. Then, from the repository root:

```sh
python3 -m pip install -r adventure/requirements.txt
bash adventure/build_battle.sh
python3 adventure/server/server.py
```

Open <http://127.0.0.1:8867/>. Run `build_battle.sh` again after changes to battle code, sounds or creatures. The server says at its start when that is needed.

| Setting | Meaning |
| --- | --- |
| `--port` | Another port |
| `--lan [address]` | Local network mode, see below |
| `PROLOGUE_GODOT` | Path to Godot. Default: `godot` |
| `PROLOGUE_DATA` | Directory for saves and logs. Default: `build/prologue-saves/` |

### With the room server

The [room server](../docs/server_runbook.md) can host the story too. It starts `server/worker.py` when a
player connects and passes messages between them. This needs only the Python standard library.
`python3 server/package_web.py <directory>` writes the client as static pages; `PROLOGUE_WS_URL` sets the
address of the room server.

## Playing on one network

**Automatic.** When both players open the same page and their devices share a Wi-Fi with the computer that
runs `server/server.py`, the game tries a direct connection. A line under the room code tells you when it is
in use. If it fails, the game goes on through the server. It needs the `aiortc` module and one clear
network interface.

**Separate local rooms.** For a trusted network without internet:

```sh
python3 adventure/server/server.py --lan
```

On a Mac you can double-click [start_lan.command](start_lan.command) instead. Open
<http://127.0.0.1:8870/> on the host, create a room and let the other player scan the QR code.

- If the computer has several network addresses, name one: `--lan 192.168.1.20`.
- If the phone cannot connect, check the firewall and whether the Wi-Fi isolates its guests.
- Do not forward this port to the internet. The connection is not encrypted.
- These rooms end when the program stops.

## Code

`server/server.py` serves the local game and `server/worker.py` runs behind the room server. Both use
`server/rooms/room.py`.

| Path | Content |
| --- | --- |
| `server/rooms/` | Rooms, seats, reconnecting, saves |
| `server/transport/` | Web files, local network and direct connections |
| `server/world/` | Maps and places. `zones.py` has the tables; `regions.py` is the way in for other code |
| `server/field/` | Shared rules outdoors: walking, wild partners, catching, weather. `wild.py` holds the state and the order of each step |
| `server/activities/` | Shops, fishing, gyms, riding, town games, daily life |
| `server/battle/` | Starts battles and passes input to the referee |
| `server/creatures/` | Partners, growth, temperament |
| `server/stories/` | One module per story, listed in `registry.py` |
| `web/` | The browser client, plain ES modules |
| `battle/referee.gd`, `battle/battle_client.gd` | The referee process, and the battle view in the page |
| `data/` | Growth and economy, field skills, exported creature values |
| `tools/` | Balance reports, map checks, generators for original creatures |

Things to keep in mind:

- Never remove or reorder areas in `server/world/zones.py`. Only add new ones at the end of their table, because
  saves refer to them.
- After changing moves or creature values, run
  `godot --headless --path . -s adventure/tools/field_catalog.gd` from the repository root, then rebuild the
  battle view.
- The server decides everything. The browser sends wishes and draws the answer.
- [Architecture](../docs/architecture.md) follows a room and a battle through these modules.

Trainers are drawn by code. `web/trainer_art.js` holds the people with their hair, clothes and scarves.
`web/gear_art.js` draws hats and things they carry. Its `handAt` is the only table of hand positions, so arms
and tools stay together.

Growth groups and base experience come from [PokéAPI species data](https://github.com/PokeAPI/pokeapi/blob/master/data/v2/csv/pokemon_species.csv)
and its [table of base experience](https://github.com/PokeAPI/pokeapi/blob/master/data/v2/csv/pokemon.csv). See the
[asset inventory](../assets/ASSETS.md) and the [music sources](../assets/audio/music/SOURCES.md) for pictures and sound.

## Testing

```sh
tools/ci/test_adventure.sh                 # all Python tests
tools/ci/test_adventure.sh test_registry   # one module
python3 adventure/tools/walk_audit.py      # are there places where players get stuck?
```

The browser tests need Chrome and Node.js, and a running local game:

```sh
npm install --prefix build/prologue-check --no-save playwright-core@1.61.0 jsqr@1.4.0
export NODE_PATH=build/prologue-check/node_modules
node adventure/tests/wild_smoke.cjs http://127.0.0.1:8867/
node adventure/tests/wild_smoke.cjs http://127.0.0.1:8867/ --battle
node adventure/tests/gamepad_smoke.cjs http://127.0.0.1:8867/
node adventure/tests/controls_smoke.cjs http://127.0.0.1:8867
node adventure/tests/direct_smoke.cjs http://127.0.0.1:8867
node adventure/tests/lan_smoke.cjs http://127.0.0.1:8870    # with a server in --lan mode
```

`wild_smoke.cjs` also takes `--trip`, `--places`, `--life`, `--bag` and `--interiors`. Pictures go to
`build/prologue-check/`.
