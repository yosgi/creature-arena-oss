# Architecture

The project has two parts that share one battle core.

| Part | Runs as | Code |
| --- | --- | --- |
| Auto-battler | Godot client (desktop or web export) and a headless Godot room server | `scripts/`, `scenes/`, `server/`, `data/` |
| Story adventure | Python server and a browser client in plain ES modules | `adventure/server/`, `adventure/web/`, `adventure/battle/` |

The battle core in `scripts/battle/` decides every battle in both parts. It is pure logic: no nodes,
scenes, input or network. The solo game, the room server, the adventure and the tests all run the
same code, so a rule is written once.

## Modules of the auto-battler

| Directory | Owns |
| --- | --- |
| `scripts/battle/` | Rules, unit AI and tactics AI. `battle_sim.gd` is the public entry point |
| `scripts/view/` | The arena: terrain, sprites, projectiles, effects. `arena_view.gd` is the entry point |
| `scripts/ui/` | The battle HUD. `battle_hud.gd` is the entry point |
| `scripts/ui_kit/` | Parts shared by menus: touch lists, role badges, Pokédex filtering |
| `scripts/app/` | Screens, sessions and the network client. `app_main.gd` is the root of `scenes/main.tscn` |
| `scripts/progress/` | Saves, eggs, solo challenges |
| `scripts/i18n/`, `scripts/audio/`, `scripts/net/` | Text lookup, sound and music, JSON encoding of messages |
| `server/` | HTTP and WebSocket server, rooms, co-op challenge, draining. `server_main.gd` starts it |

Dependencies point one way. The battle core knows nothing about its users. The view and the HUD read
battle state and never change it. A HUD reports a wish to play a card; the session decides what
happens with it.

## How a battle runs

1. `battle_config.gd` loads and merges the data files into one configuration.
   [Creatures and moves](creatures_and_moves.md) gives the order.
2. A session creates a `BattleSim` from the configuration, a seed and a description of the seats.
3. `BattleSim.advance` runs fixed steps at `sim.tick_rate`. One step updates statuses, cards,
   identities, the tactics AI, the unit AI, projectiles, warned areas and barrels, in that order,
   and then checks whether the battle is over.
4. Changes are reported as events. The view and the HUD drain them for one-shot feedback and read
   the current state for everything that lasts.

A battle depends only on its configuration, seeds, seats and the cards that were played at each tick.
All randomness comes from generators owned by the simulation, so the same inputs give the same battle.
Tests, resumed solo challenges and [local co-op lanes](coop.md) rely on this.

Two sessions share one interface, so the battle screen does not care which one it shows:

- `solo_session.gd` steps its own simulation.
- `remote_session.gd` holds a mirror that loads snapshots from the server and is never stepped.
  A local co-op lane is the exception.

## How a room works

The room server is one headless Godot process that keeps all rooms in memory.

1. `http_server.gd` and `http_router.gd` create or join a room over HTTP and return the seat's
   credentials.
2. The client opens a WebSocket (`ws_server.gd`) and sends `hello`. `ws_schema.gd` checks the shape of
   every message before a room sees it.
3. `room.gd` runs the room: seats, ready checks, countdown, pauses and rematches. `battle_runner.gd`
   steps the simulation and prepares events and snapshots for each seat.
4. The server decides everything. A client sends intents, such as playing a card, and gets one
   acknowledgement for each.

[Rooms and protocol](rooms_and_protocol.md) describes the messages.

## How the adventure works

One adventure room is a shared open world for one or two players.

- `adventure/server/rooms/room.py` owns the seats and the main loop. It advances the room and
  broadcasts views. Where people play, `rewind.py` beside it keeps copies of the game in memory, so that
  an error costs one action or a few seconds and not the room. `sending.py` sends each page its
  state without holding up anybody else. Once the server's own buffer for a page is full, states are left
  out and the page gets the newest one when there is room again. What is already in the buffers of the
  connection still arrives first, so on a line too weak for the battle the picture falls behind. Known
  limit, measured with states of 6 kB, 7 a second, without compression: 2 s behind at 35 kB/s, 6 s at
  20 kB/s and 9 s at 8 kB/s (median; at worst 4, 11 and 17 s). The connection stays, and the
  other players notice nothing.
- `adventure/server/field/wild.py` holds the world state (`Field`). It is assembled from modules for
  walking, wild partners, catching, signposts and so on. Clients request actions; they never send
  positions or claim a catch.
- `adventure/server/stories/` has one module per story, listed in `registry.py`. Shared code asks the
  registry, except for [a few older rules](../adventure/docs/episodes.md#what-the-interface-does-not-cover)
  that it calls directly.
- `adventure/web/` draws the world on a canvas. `game.js` connects to the server, `world.js` draws the
  map, `field.js` handles the field interface.

### Battles inside the adventure

`adventure/server/battle/bridge.py` starts `adventure/battle/referee.gd` as a headless Godot process
for each battle and talks to it in JSON lines over pipes. The referee uses the room server's battle
runner, so it applies the same rules and hides the same private events.

The browser shows the battle in a frame. That frame is a small Godot web export built by
`adventure/build_battle.sh`. Its main script, `adventure/battle/battle_client.gd`, feeds the snapshots
into the normal battle screen, HUD, arena and sound player.

Starting Godot takes most of the time before a battle, so the server keeps one spare referee process
ready. Restart the server after changing battle code, or set `PROLOGUE_SPARE=0` while developing.

### Two ways to run the adventure server

| Entry | Used for |
| --- | --- |
| `adventure/server/server.py` | Local play and LAN play. An aiohttp server with its own port |
| `adventure/server/worker.py` | Online play. The Godot room server starts it on the first adventure connection (`server/prologue_hub.gd`) and passes messages through pipes, so no further port is needed |

Both use the same room code. The worker needs only the Python standard library.

"Prologue" is the internal name of the adventure. It appears in environment variables, build
directories and the web path `/prologue/`.
